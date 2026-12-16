-- 0275: sales returns go through approval (owner's decision 2026-12-16, segregation of duties as in SAP / Oracle): a sales
-- representative may RAISE a credit note (a return or a price reduction on an invoice) but it is issued only after a manager approves
-- it, and he never approves his own. Until now a sales user without «void» could not issue credit notes at all.
--   * cn_request(company, doc) — the representative's call: his sales access and the invoice's branch are checked, then the note is
--     sent to the approval engine (0228/0231) through the internal call cn_rep_post. It ALWAYS waits for approval, whatever the
--     company's rules say: nothing is posted, no stock moves and no ZATCA document is made while it waits (appr_submit tries it inside
--     a rolled-back block).
--   * Approvers: the company's credit-note rule when one applies to the amount (and branch); otherwise one step «اعتماد المرتجع» for
--     finance, admin and every member holding «void» (the owner may act on any step, as the engine already allows). The maker never
--     approves (the owner only when he made it himself, as before).
--   * After approval the maker (or owner/admin) issues it with appr_execute: cn_rep_post runs again, re-checks his access, and
--     post_credit_note posts it exactly as today, with the invoice's remaining quantities and VAT checked again (0265/0268).
--   * Holders of «void» (finance, admin, owner…) keep issuing directly under the rules they configured (post_credit_note_cc).
--   * A credit note is matched to the branch of its invoice (or bill) for branch-specific approval rules.
-- Also (owner's decision 2026-12-16): depreciation is posted once a month at month end as part of the close. dep_month_open tells the
-- reports and dashboards whether to say that this month's depreciation is not in the month-to-date figures yet.

-- ======================================================================================================================
-- 1. post_credit_note (0268) unchanged except the permission: the representative's path is marked by cn_rep_post for this transaction
create or replace function public.post_credit_note(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  k text := p_doc->>'kind'; did uuid := (p_doc->>'doc')::uuid; d date := coalesce((p_doc->>'date')::date, current_date);
  rsn text := trim(coalesce(p_doc->>'reason','')); nid uuid; no text; l jsonb; q numeric; used numeric; u_amt numeric; u_vat numeric; u_cst numeric;
  src record; ddate date; pid uuid; st text; amt numeric; vt numeric; cst numeric; it public.items; ss record;
  sub numeric := 0; v_vat numeric := 0; cogs numeric := 0; acc jsonb := '{}'; lines jsonb := '[]'; a text;
  mine jsonb := '{}'; m jsonb; prep jsonb := '[]'; i int; r numeric; va numeric[]; ix int[]; am numeric[]; lo numeric[]; hi numeric[]; x jsonb;
begin
  -- a sales representative's return runs here only inside cn_rep_post (0275): it checked his sales access and the invoice's branch and
  -- marked this transaction; the approval gate then holds the note until a manager approves it. Everyone else needs «void» as before.
  if not (k = 'sales' and coalesce(current_setting('waad.cn_rep', true), '') = txid_current()::text) then
    perform public.require_fin(p_company, 'void');
  end if;
  if k not in ('sales','purchase') then raise exception 'نوع الإشعار غير صالح'; end if;
  if length(rsn) < 3 then raise exception 'اكتب سبب الإشعار'; end if;
  if k = 'sales' then select date, party_id, status into ddate, pid, st from public.sales_invoices where id = did and company_id = p_company for update;
  else select date, party_id, status into ddate, pid, st from public.purchase_bills where id = did and company_id = p_company for update; end if;
  if ddate is null then raise exception 'المستند غير موجود'; end if;
  if st <> 'posted' then raise exception 'المستند ملغى'; end if;
  if d < ddate then raise exception 'التاريخ قبل تاريخ الفاتورة'; end if;
  if d > current_date then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if jsonb_array_length(coalesce(p_doc->'lines','[]')) = 0 then raise exception 'أدخل كمية مرتجع لبند واحد على الأقل'; end if;
  -- pass 1: each line's share, bounds for its VAT (what this note took of the same line before counts as used)
  for l in select * from jsonb_array_elements(p_doc->'lines') loop
    q := (l->>'qty')::numeric;
    if q is null or q <= 0 then raise exception 'الكمية أكبر من صفر'; end if;
    if k = 'sales' then
      select id, item_id, null::text account_code, qty, unit_price, vat_rate, amount, vat, cost into src from public.sales_invoice_lines where id = (l->>'line')::bigint and invoice_id = did;
    else
      select id, item_id, account_code, qty, unit_price, vat_rate, amount, vat, 0::numeric cost into src from public.purchase_bill_lines where id = (l->>'line')::bigint and bill_id = did;
    end if;
    if not found then raise exception 'بند غير موجود في الفاتورة'; end if;
    select coalesce(sum(cl.qty),0), coalesce(sum(cl.amount),0), coalesce(sum(cl.vat),0), coalesce(sum(cl.cost),0) into used, u_amt, u_vat, u_cst
      from public.credit_note_lines cl join public.credit_notes n on n.id = cl.note_id where n.doc_id = did and cl.src_line = src.id;
    m := coalesce(mine->(src.id::text), '{"q":0,"a":0,"v":0,"c":0}');
    used := used + (m->>'q')::numeric; u_amt := u_amt + (m->>'a')::numeric; u_vat := u_vat + (m->>'v')::numeric; u_cst := u_cst + (m->>'c')::numeric;
    if q > src.qty - used then raise exception 'كمية المرتجع أكبر من المتاح (%)', src.qty - used; end if;
    r := greatest(src.vat - u_vat, 0);
    if q = src.qty - used then
      -- the last of the line: exactly what is left
      amt := greatest(src.amount - u_amt, 0); vt := r; cst := greatest(src.cost - u_cst, 0);
      x := jsonb_build_object('lo', vt, 'hi', vt);
    else
      amt := least(round(src.amount * q / src.qty, 2), greatest(src.amount - u_amt, 0));
      vt := least(round(amt * src.vat_rate / 100, 2), r);
      cst := least(round(src.cost / src.qty * q, 2), greatest(src.cost - u_cst, 0));
      x := jsonb_build_object('lo', least(floor(amt * src.vat_rate) / 100, r), 'hi', least(ceil(amt * src.vat_rate) / 100, r));
    end if;
    prep := prep || jsonb_build_array(x || jsonb_build_object('src', src.id, 'item', src.item_id, 'acc', src.account_code, 'qty', q, 'price', src.unit_price,
      'rate', src.vat_rate, 'amt', amt, 'vt', vt, 'cst', cst));
    mine := jsonb_set(mine, array[src.id::text], jsonb_build_object('q', (m->>'q')::numeric + q, 'a', (m->>'a')::numeric + amt, 'v', (m->>'v')::numeric + vt, 'c', (m->>'c')::numeric + cst));
  end loop;
  -- pass 2 (sales): the note's VAT per rate at document level, within each line's bounds
  if k = 'sales' then
    for r in select distinct (e->>'rate')::numeric from jsonb_array_elements(prep) e where (e->>'rate')::numeric > 0 loop
      select array_agg((o - 1)::int order by o), array_agg((e->>'amt')::numeric order by o), array_agg((e->>'lo')::numeric order by o), array_agg((e->>'hi')::numeric order by o)
        into ix, am, lo, hi from jsonb_array_elements(prep) with ordinality t(e, o) where (e->>'rate')::numeric = r;
      va := public.vat_alloc(am, r, lo, hi);
      for i in 1 .. array_length(ix, 1) loop prep := jsonb_set(prep, array[ix[i]::text, 'vt'], to_jsonb(va[i])); end loop;
    end loop;
  end if;
  no := public.next_doc_no(p_company, case k when 'sales' then 'CN' else 'DN' end);
  insert into public.credit_notes(company_id, no, kind, doc_id, party_id, date, reason, subtotal, vat, total)
  values (p_company, no, k, did, pid, d, rsn, 0, 0, 0) returning id into nid;
  for x in select * from jsonb_array_elements(prep) loop
    q := (x->>'qty')::numeric; amt := (x->>'amt')::numeric; vt := (x->>'vt')::numeric; cst := (x->>'cst')::numeric; it := null;
    if x->>'item' is not null then select * into it from public.items where id = (x->>'item')::uuid; end if;
    if k = 'sales' then
      a := case when it.type = 'service' then '4200' else '4100' end;
      if it.type = 'stock' then
        insert into public.stock_moves(company_id, item_id, date, qty, value, source, source_id, note) values (p_company, it.id, d, q, cst, 'return', nid, rsn);
        cogs := cogs + cst;
      else cst := 0; end if;
    else
      cst := 0;
      if x->>'item' is null then a := x->>'acc';
      elsif it.type = 'stock' then
        a := '1300';
        select * into ss from public.stock_state(it.id);
        if ss.qty < q then raise exception 'الكمية المتوفرة من «%» % فقط', it.name, ss.qty; end if;
        insert into public.stock_moves(company_id, item_id, date, qty, value, source, source_id, note) values (p_company, it.id, d, -q, -amt, 'return', nid, rsn);
      else a := '5500'; end if;
    end if;
    insert into public.credit_note_lines(note_id, src_line, item_id, account_code, qty, unit_price, vat_rate, amount, vat, cost)
    values (nid, (x->>'src')::bigint, (x->>'item')::uuid, x->>'acc', q, (x->>'price')::numeric, (x->>'rate')::numeric, amt, vt, cst);
    acc := jsonb_set(acc, array[a], to_jsonb(coalesce((acc->>a)::numeric,0) + amt));
    sub := sub + amt; v_vat := v_vat + vt;
  end loop;
  update public.credit_notes set subtotal = sub, vat = v_vat, total = sub + v_vat where id = nid;
  if k = 'sales' then
    for a in select jsonb_object_keys(acc) loop lines := lines || jsonb_build_array(jsonb_build_object('a',a,'d',(acc->>a)::numeric)); end loop;
    lines := lines || jsonb_build_array(jsonb_build_object('a','2200','d',v_vat), jsonb_build_object('a','1200','c',sub + v_vat),
                                       jsonb_build_object('a','1300','d',cogs), jsonb_build_object('a','5100','c',cogs));
    perform public.post_journal(p_company, d, 'إشعار دائن ' || no, 'sales_return', nid, lines);
  else
    lines := jsonb_build_array(jsonb_build_object('a','2100','d',sub + v_vat), jsonb_build_object('a','1400','c',v_vat));
    for a in select jsonb_object_keys(acc) loop lines := lines || jsonb_build_array(jsonb_build_object('a',a,'c',(acc->>a)::numeric)); end loop;
    perform public.post_journal(p_company, d, 'مرتجع مشتريات ' || no, 'purchase_return', nid, lines);
  end if;
  return nid;
end $$;
revoke all on function public.post_credit_note(uuid, jsonb) from public, anon;
grant execute on function public.post_credit_note(uuid, jsonb) to authenticated;
-- ======================================================================================================================
-- 2. the representative's call, kept in the request and run again at issue (internal: only appr_submit / appr_execute run it)
create or replace function public.cn_rep_post(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare br uuid; st text;
begin
  perform public.require_fin(p_company, 'sales');
  if coalesce(p_doc->>'kind', 'sales') <> 'sales' then raise exception 'طلب المرتجع لفواتير المبيعات فقط'; end if;
  select s.branch_id, s.status into br, st from public.sales_invoices s where s.id = nullif(p_doc->>'doc', '')::uuid and s.company_id = p_company;
  if st is null then raise exception 'الفاتورة غير موجودة'; end if;
  if not public.branch_ok(p_company, br) then raise exception 'غير مصرح: الفاتورة في فرع خارج فروعك' using errcode = '42501'; end if;
  perform set_config('waad.cn_rep', txid_current()::text, true);
  return public.post_credit_note_cc(p_company, p_doc || jsonb_build_object('kind', 'sales'));
end $$;
revoke all on function public.cn_rep_post(uuid, jsonb) from public, anon, authenticated;

create or replace function public.appr_call_sql(p_rpc text) returns text language sql immutable set search_path = public as $$
  select case p_rpc
    when 'sales_doc_save_wh' then 'select public.sales_doc_save_wh($1, $2->''p_doc'')::text'
    when 'record_payment' then 'select public.record_payment($1, $2->''p_doc'')::text'
    when 'record_payment_fx' then 'select public.record_payment_fx($1, $2->''p_doc'')::text'
    when 'post_credit_note_cc' then 'select public.post_credit_note_cc($1, $2->''p_doc'')::text'
    when 'cn_rep_post' then 'select public.cn_rep_post($1, $2->''p_doc'')::text'
    when 'post_manual_journal' then 'select public.post_manual_journal($1, ($2->>''p_date'')::date, $2->>''p_memo'', $2->''p_lines'')::text'
    when 'po_save_wh' then 'select public.po_save_wh($1, $2->''p_doc'')::text'
    when 'po_bill' then 'select public.po_bill($1, $2->''p_doc'')::text'
    when 'pos_sale_pts' then 'select public.pos_sale_held($1, ''pos_sale_pts'', $2)::text'
    when 'pos_sale_gift' then 'select public.pos_sale_held($1, ''pos_sale_gift'', $2)::text'
  end
$$;
revoke all on function public.appr_call_sql(text) from public, anon, authenticated;

-- a credit note takes the branch of its invoice (sales) or bill (purchase), so a branch's credit-note rule applies to it (0231 left it null)
create or replace function public.appr_doc_of(p_table text, p_id uuid, out doc_type text, out amount numeric, out company_id uuid, out branch_id uuid)
language plpgsql stable security definer set search_path = public as $$
begin
  if p_table = 'sales_invoices' then
    select case when s.doc_type = 'invoice' then 'sales_invoice' end,
           case when s.pos_shift_id is null then s.total else s.total - public.paid_on(s.id) end, s.company_id, s.branch_id
      into doc_type, amount, company_id, branch_id
      from public.sales_invoices s where s.id = p_id and not coalesce(s.is_opening, false)
       and (s.pos_shift_id is null or s.total - public.paid_on(s.id) > 0.005);
  elsif p_table = 'sales_orders' then
    select case s.kind when 'order' then 'sales_order' else 'quote' end, s.total, s.company_id, s.branch_id into doc_type, amount, company_id, branch_id from public.sales_orders s where s.id = p_id;
  elsif p_table = 'credit_notes' then
    select 'credit_note', c.total, c.company_id,
           case when c.kind = 'sales' then (select s.branch_id from public.sales_invoices s where s.id = c.doc_id)
                else (select b.branch_id from public.purchase_bills b where b.id = c.doc_id) end
      into doc_type, amount, company_id, branch_id from public.credit_notes c where c.id = p_id;
  elsif p_table = 'payments' then
    select 'payment_out', p.amount, p.company_id, p.branch_id into doc_type, amount, company_id, branch_id from public.payments p where p.id = p_id and p.direction = 'out' and p.batch_id is null;
  elsif p_table = 'journal_entries' then
    select 'journal', (select coalesce(sum(l.debit), 0) from public.journal_lines l where l.entry_id = j.id), j.company_id, null::uuid into doc_type, amount, company_id, branch_id
      from public.journal_entries j where j.id = p_id and j.source = 'manual';
  elsif p_table = 'purchase_orders' then
    select 'purchase_order', o.total, o.company_id, o.branch_id into doc_type, amount, company_id, branch_id from public.purchase_orders o where o.id = p_id;
  elsif p_table = 'purchase_bills' then
    select 'purchase_bill', b.total, b.company_id, b.branch_id into doc_type, amount, company_id, branch_id from public.purchase_bills b where b.id = p_id and not coalesce(b.is_opening, false);
  end if;
end $$;
revoke all on function public.appr_doc_of(text, uuid) from public, anon, authenticated;

-- the gate (0231) also holds a representative's note when the company has no rule, or no rule for its amount
create or replace function public.appr_gate() returns trigger language plpgsql security definer set search_path = public as $$
declare d record; rq uuid; r public.appr_rules; rep boolean;
begin
  if (select auth.uid()) is null then return null; end if;
  rep := tg_table_name = 'credit_notes' and coalesce(current_setting('waad.cn_rep', true), '') = txid_current()::text;
  if not rep and not exists(select 1 from public.appr_rules x where x.company_id = new.company_id and x.active) then return null; end if;
  if tg_op = 'UPDATE' and coalesce((to_jsonb(new)->>tg_argv[0])::numeric, 0) <= coalesce((to_jsonb(old)->>tg_argv[0])::numeric, 0) then return null; end if;
  select * into d from public.appr_doc_of(tg_table_name, new.id);
  if d.doc_type is null then return null; end if;
  r := public.appr_rule_for(d.company_id, d.doc_type, d.amount, d.branch_id);
  if r.id is null and not rep then return null; end if;
  if exists(select 1 from public.appr_requests q where q.company_id = d.company_id and q.doc_id = new.id and q.status = 'done' and q.amount + 0.01 >= d.amount) then return null; end if;
  rq := nullif(current_setting('waad.appr_req', true), '')::uuid;
  if rq is not null and exists(select 1 from public.appr_requests q where q.id = rq and q.company_id = d.company_id and q.doc_type = d.doc_type and q.status = 'approved' and q.amount + 0.01 >= d.amount) then
    update public.appr_requests set status = 'done', doc_id = new.id, done_at = now() where id = rq;
    return null;
  end if;
  raise exception 'WAAD_APPR' using detail = jsonb_build_object('type', d.doc_type, 'amount', d.amount, 'branch', d.branch_id)::text, hint = 'يحتاج هذا المستند اعتمادا قبل إصداره';
end $$;
revoke all on function public.appr_gate() from public, anon, authenticated;

-- the default approvers of a representative's return: finance, admin and every member holding «void» (the maker left out); members
-- limited to other branches are left out of the named list
create or replace function public.appr_cn_steps(p_company uuid, p_maker uuid, p_branch uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_array(jsonb_build_object('roles', jsonb_build_array('finance', 'admin'),
    'users', coalesce((select jsonb_agg(m.user_id::text order by m.user_id) from public.members m
       where m.company_id = p_company and m.user_id <> p_maker and m.role not in ('owner')
         and (m.branches is null or cardinality(m.branches) = 0 or p_branch = any(m.branches))
         and public.perm_direct(p_company, m.user_id, 'void')), '[]'::jsonb),
    'mode', 'any', 'label', 'اعتماد المرتجع'))
$$;
revoke all on function public.appr_cn_steps(uuid, uuid, uuid) from public, anon, authenticated;

-- appr_submit (0231) with the default steps above for a representative's return that no rule covers
create or replace function public.appr_submit(p_company uuid, p_rpc text, p_args jsonb, p_title text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare q text := public.appr_call_sql(p_rpc); m text; det text; d jsonb; r public.appr_rules; id uuid; no text; dup public.appr_requests; st jsonb;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if q is null then raise exception 'هذا المستند يتجاوز حد الاعتماد، أنشئه من شاشته المعتادة ليُرسل للاعتماد'; end if;
  begin
    execute q using p_company, p_args;
    set constraints all immediate;
    raise exception 'WAAD_PROBE_OK';
  exception when others then
    get stacked diagnostics m = message_text, det = pg_exception_detail;
  end;
  set constraints all deferred;
  if m = 'WAAD_PROBE_OK' then raise exception 'هذا المستند لا يحتاج اعتمادا، احفظه مباشرة'; end if;
  if m is distinct from 'WAAD_APPR' then raise exception '%', m; end if;
  d := det::jsonb;
  r := public.appr_rule_for(p_company, d->>'type', (d->>'amount')::numeric, nullif(d->>'branch', '')::uuid);
  select * into dup from public.appr_requests where company_id = p_company and maker = (select auth.uid()) and rpc = p_rpc and args = p_args and status in ('pending','approved') limit 1;
  if found then return jsonb_build_object('id', dup.id, 'no', dup.no, 'type', dup.doc_type, 'amount', dup.amount, 'again', true); end if;
  if r.id is not null then st := public.appr_expand(p_company, (select auth.uid()), r.steps);
  elsif p_rpc = 'cn_rep_post' then st := public.appr_cn_steps(p_company, (select auth.uid()), nullif(d->>'branch', '')::uuid);
  else raise exception 'هذا المستند لا يحتاج اعتمادا، احفظه مباشرة'; end if;
  no := public.next_doc_no(p_company, 'AP');
  insert into public.appr_requests(company_id, no, doc_type, amount, title, rpc, args, maker, maker_name, steps, branch_id, escalate_hours)
  values (p_company, no, d->>'type', (d->>'amount')::numeric, nullif(btrim(coalesce(p_title, '')), ''), p_rpc, p_args, (select auth.uid()), public.signer_name(p_company),
          st, nullif(d->>'branch', '')::uuid, r.escalate_hours)
  returning appr_requests.id into id;
  return jsonb_build_object('id', id, 'no', no, 'type', d->>'type', 'amount', (d->>'amount')::numeric);
end $$;
revoke all on function public.appr_submit(uuid, text, jsonb, text) from public, anon;
grant execute on function public.appr_submit(uuid, text, jsonb, text) to authenticated;

-- the representative sends the return for approval (the title tells the approver what it is)
create or replace function public.cn_request(p_company uuid, p_doc jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare ino text; pn text; n int; br uuid;
begin
  perform public.require_fin(p_company, 'sales');
  select s.no, p.name, s.branch_id into ino, pn, br from public.sales_invoices s left join public.parties p on p.id = s.party_id
   where s.id = nullif(p_doc->>'doc', '')::uuid and s.company_id = p_company;
  if ino is null then raise exception 'الفاتورة غير موجودة'; end if;
  if not public.branch_ok(p_company, br) then raise exception 'غير مصرح: الفاتورة في فرع خارج فروعك' using errcode = '42501'; end if;
  n := jsonb_array_length(coalesce(p_doc->'lines', '[]'));
  return public.appr_submit(p_company, 'cn_rep_post', jsonb_build_object('p_doc', p_doc || jsonb_build_object('kind', 'sales')),
    left('طلب مرتجع على الفاتورة ' || ino || ' — ' || coalesce(pn, '') || ' — ' || n || ' بند — ' || coalesce(nullif(btrim(p_doc->>'reason'), ''), ''), 300));
end $$;
revoke all on function public.cn_request(uuid, jsonb) from public, anon;
grant execute on function public.cn_request(uuid, jsonb) to authenticated;

-- ======================================================================================================================
-- 3. depreciation is posted at month end (owner's decision): is the current month's depreciation still to come in a period ending
--    this month or later? True when the company has an active asset with something left to depreciate and this month's run is not posted.
create or replace function public.dep_month_open(p_company uuid, p_to date) returns boolean
language sql stable security definer set search_path = public as $$
  with m as (select date_trunc('month', public.riyadh_today())::date m0)
  select public.is_member(p_company) and p_to >= m.m0
     and not exists(select 1 from public.asset_depreciation d where d.company_id = p_company and d.period = m.m0)
     and exists(select 1 from public.fixed_assets a where a.company_id = p_company and a.status = 'active'
                   and a.acquire_date <= (m.m0 + interval '1 month' - interval '1 day')::date
                   and a.cost - a.salvage > coalesce((select sum(x.amount) from public.asset_depreciation x where x.asset_id = a.id), 0) + 0.005)
  from m
$$;
revoke all on function public.dep_month_open(uuid, date) from public, anon;
grant execute on function public.dep_month_open(uuid, date) to authenticated;

notify pgrst, 'reload schema';
