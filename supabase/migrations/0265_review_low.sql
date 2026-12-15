-- 0265: the low findings of the full review (2026-12-15) in finance, purchasing, projects and the platform.
-- (Labor Law calculators, eos_calc / eos_for_employee and the website CSP are in 0266.)

-- 1. Partial returns credited more VAT than the invoice carried: post_credit_note (0003) rounded each note's line on its own, so three
--    returns of 1 on a line of 3 × 0.10 (0.30 + 0.05 VAT) credited 0.30 + 0.06. Each note now takes its share of the line's posted
--    amount, VAT and cost, never more than what is left of them, and the note that returns the last of the line's quantity takes exactly
--    what is left: the notes of a line add up to the line. The source document is locked so two notes at the same moment queue.
create or replace function public.post_credit_note(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  k text := p_doc->>'kind'; did uuid := (p_doc->>'doc')::uuid; d date := coalesce((p_doc->>'date')::date, current_date);
  rsn text := trim(coalesce(p_doc->>'reason','')); nid uuid; no text; l jsonb; q numeric; used numeric; u_amt numeric; u_vat numeric; u_cst numeric;
  src record; ddate date; pid uuid; st text; amt numeric; vt numeric; cst numeric; it public.items; ss record;
  sub numeric := 0; v_vat numeric := 0; cogs numeric := 0; acc jsonb := '{}'; lines jsonb := '[]'; a text; stock_out numeric := 0;
begin
  perform public.require_fin(p_company, 'void');
  if k not in ('sales','purchase') then raise exception 'نوع الإشعار غير صالح'; end if;
  if length(rsn) < 3 then raise exception 'اكتب سبب الإشعار'; end if;
  if k = 'sales' then select date, party_id, status into ddate, pid, st from public.sales_invoices where id = did and company_id = p_company for update;
  else select date, party_id, status into ddate, pid, st from public.purchase_bills where id = did and company_id = p_company for update; end if;
  if ddate is null then raise exception 'المستند غير موجود'; end if;
  if st <> 'posted' then raise exception 'المستند ملغى'; end if;
  if d < ddate then raise exception 'التاريخ قبل تاريخ الفاتورة'; end if;
  if d > current_date then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if jsonb_array_length(coalesce(p_doc->'lines','[]')) = 0 then raise exception 'أدخل كمية مرتجع لبند واحد على الأقل'; end if;
  no := public.next_doc_no(p_company, case k when 'sales' then 'CN' else 'DN' end);
  insert into public.credit_notes(company_id, no, kind, doc_id, party_id, date, reason, subtotal, vat, total)
  values (p_company, no, k, did, pid, d, rsn, 0, 0, 0) returning id into nid;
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
    if q > src.qty - used then raise exception 'كمية المرتجع أكبر من المتاح (%)', src.qty - used; end if;
    if q = src.qty - used then
      -- the last of the line: exactly what is left
      amt := greatest(src.amount - u_amt, 0); vt := greatest(src.vat - u_vat, 0); cst := greatest(src.cost - u_cst, 0);
    else
      amt := least(round(src.amount * q / src.qty, 2), greatest(src.amount - u_amt, 0));
      vt := least(round(amt * src.vat_rate / 100, 2), greatest(src.vat - u_vat, 0));
      cst := least(round(src.cost / src.qty * q, 2), greatest(src.cost - u_cst, 0));
    end if;
    if src.item_id is not null then select * into it from public.items where id = src.item_id; end if;
    if k = 'sales' then
      a := case when it.type = 'service' then '4200' else '4100' end;
      if it.type = 'stock' then
        insert into public.stock_moves(company_id, item_id, date, qty, value, source, source_id, note) values (p_company, it.id, d, q, cst, 'return', nid, rsn);
        cogs := cogs + cst;
      else cst := 0; end if;
    else
      cst := 0;
      if src.item_id is null then a := src.account_code;
      elsif it.type = 'stock' then
        a := '1300';
        select * into ss from public.stock_state(it.id);
        if ss.qty < q then raise exception 'الكمية المتوفرة من «%» % فقط', it.name, ss.qty; end if;
        insert into public.stock_moves(company_id, item_id, date, qty, value, source, source_id, note) values (p_company, it.id, d, -q, -amt, 'return', nid, rsn);
      else a := '5500'; end if;
    end if;
    insert into public.credit_note_lines(note_id, src_line, item_id, account_code, qty, unit_price, vat_rate, amount, vat, cost)
    values (nid, src.id, src.item_id, src.account_code, q, src.unit_price, src.vat_rate, amt, vt, cst);
    acc := jsonb_set(acc, array[a], to_jsonb(coalesce((acc->>a)::numeric,0) + amt));
    sub := sub + amt; v_vat := v_vat + vt;
    it := null;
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

-- 2. A back-dated invoice went to ZATCA with IssueDate = the date typed on the invoice, IssueTime = the moment it was saved, and the
--    chain's current counter (ICV): a document "issued" days ago that follows today's documents in the chain. The e-invoice now carries
--    the moment it was really issued (the saving time, Riyadh) as IssueDate + IssueTime, so dates follow the chain, and when the
--    invoice's own date differs it goes as the supply date (KSA-5, cac:Delivery/cbc:ActualDeliveryDate, already built by zatca.ts).
--    Nothing is refused: entering yesterday's sale stays possible. A credit note keeps only its issue moment (it already names its
--    invoice). The books, the VAT return and the printed invoice keep the invoice's own date.
create or replace function public.zatca_doc_data(p_doc uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare z public.zatca_docs; c public.companies; p public.parties; no text; d date; t timestamptz; ref text; rsn text; lines jsonb; idate date;
begin
  select * into z from public.zatca_docs where doc_id = p_doc;
  if not found then return null; end if;
  select * into c from public.companies where id = z.company_id;
  if z.kind = 'credit' then
    select n.no, n.date, n.created_at, n.reason, (select s.no from public.sales_invoices s where s.id = n.doc_id), n.party_id into no, d, t, rsn, ref, p.id
      from public.credit_notes n where n.id = p_doc;
    select coalesce(jsonb_agg(jsonb_build_object('name', coalesce(i.name, 'بند'), 'qty', l.qty, 'price', l.unit_price, 'rate', l.vat_rate,
      'amount', l.amount, 'vat', l.vat, 'exemptCode', i.vat_exempt_code, 'exemptReason', i.vat_exempt_reason) order by l.id), '[]') into lines
      from public.credit_note_lines l left join public.items i on i.id = l.item_id where l.note_id = p_doc;
  else
    select s.no, s.date, s.created_at, s.reason, (select r.no from public.sales_invoices r where r.id = s.ref_id), s.party_id into no, d, t, rsn, ref, p.id
      from public.sales_invoices s where s.id = p_doc;
    select coalesce(jsonb_agg(jsonb_build_object('name', coalesce(i.name, 'بند'), 'qty', l.qty, 'price', l.unit_price, 'rate', l.vat_rate,
      'amount', l.amount, 'vat', l.vat, 'exemptCode', i.vat_exempt_code, 'exemptReason', i.vat_exempt_reason) order by l.id), '[]') into lines
      from public.sales_invoice_lines l left join public.items i on i.id = l.item_id where l.invoice_id = p_doc;
  end if;
  select * into p from public.parties where id = p.id;
  idate := (t at time zone 'Asia/Riyadh')::date;
  return jsonb_build_object('kind', z.kind, 'type', z.inv_type, 'no', no, 'uuid', z.doc_id, 'icv', z.icv,
    'issueDate', idate, 'issueTime', to_char(t at time zone 'Asia/Riyadh', 'HH24:MI:SS'),
    'supplyDate', case when z.kind <> 'credit' and d is distinct from idate then d end, 'refNo', ref, 'reason', rsn,
    'seller', jsonb_build_object('name', c.name, 'vat', c.vat_no, 'cr', coalesce((select nullif(b.cr_sub, '') from public.branches b where b.id = z.unit), c.cr_no), 'street', c.street, 'building', c.bld_no, 'district', c.district,
      'city', c.city, 'postal', c.postal_code, 'addNo', c.add_no),
    'buyer', case when z.inv_type = 'standard' or nullif(trim(p.vat_no), '') is not null then jsonb_build_object('name', p.name, 'vat', nullif(trim(p.vat_no), ''),
      'cr', p.cr_no, 'street', p.street, 'building', p.bld_no, 'district', p.district, 'city', p.city, 'postal', p.postal_code, 'addNo', p.add_no) end,
    'lines', lines);
end $$;
revoke all on function public.zatca_doc_data(uuid) from public, anon, authenticated;
grant execute on function public.zatca_doc_data(uuid) to service_role;

-- 3. Purchase orders split under the approval limit (two orders of 920 to one supplier on one day under a limit of 1,000) needed no
--    approval. An OPTIONAL check, off unless the owner turns it on (companies.po_split_days, set with purchase_limits_set): when the
--    orders to the same supplier that did not go through approval (appr null, not cancelled), dated within that many days of the new
--    order, plus the new order, exceed the limit, the new order waits for approval like a large one. Waiting on the owner's
--    confirmation of the window (and whether to count by supplier only, as here, or by requester too).
alter table public.companies add column if not exists po_split_days int check (po_split_days is null or po_split_days between 1 and 31);

create or replace function public.purchase_appr_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare lim numeric; po public.purchase_orders; sd int; others numeric := 0;
begin
  if tg_op = 'UPDATE' and current_setting('waad.appr', true) = '1' then return new; end if;   -- the decision itself
  if tg_table_name = 'purchase_orders' then
    select po_approve_above, po_split_days into lim, sd from public.companies where id = new.company_id;
    if lim is not null and new.total <= lim and sd is not null and new.status <> 'cancelled' then
      select coalesce(sum(o.total), 0) into others from public.purchase_orders o
       where o.company_id = new.company_id and o.party_id = new.party_id and o.id <> new.id and o.status <> 'cancelled' and o.appr is null
         and abs(o.date - new.date) < sd;
    end if;
  else
    select bill_approve_above into lim from public.companies where id = new.company_id;
    if coalesce(new.is_opening, false) then lim := null; end if;
    if new.order_id is not null then select * into po from public.purchase_orders where id = new.order_id;
      if po.appr = 'approved' and new.total <= po.total + 0.01 then lim := null; end if; end if;   -- billed within an approved order
  end if;
  if lim is null or new.total + others <= lim then new.appr := null; new.appr_by := null; new.appr_at := null;
  elsif tg_op = 'INSERT' or new.total > old.total or new.party_id is distinct from old.party_id or old.appr is null or old.appr = 'rejected' then
    new.appr := 'pending'; new.appr_by := null; new.appr_at := null;
  end if;
  return new;
end $$;
revoke all on function public.purchase_appr_trg() from public, anon, authenticated;

drop function if exists public.purchase_limits_set(uuid, numeric, numeric);
-- p_split_days: null = unchanged, 0 = off, 1..31 = the window in days
create or replace function public.purchase_limits_set(p_company uuid, p_po numeric, p_bill numeric, p_split_days int default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(p_po, 0) < 0 or coalesce(p_bill, 0) < 0 then raise exception 'قيمة غير صحيحة'; end if;
  if p_split_days is not null and p_split_days not between 0 and 31 then raise exception 'مدة تجميع أوامر المورد من 1 إلى 31 يوما (0 = بلا تجميع)'; end if;
  update public.companies set po_approve_above = p_po, bill_approve_above = p_bill,
    po_split_days = case when p_split_days is null then po_split_days else nullif(p_split_days, 0) end where id = p_company;
end $$;
revoke all on function public.purchase_limits_set(uuid, numeric, numeric, int) from public, anon;
grant execute on function public.purchase_limits_set(uuid, numeric, numeric, int) to authenticated;

-- 4. purchase_decide (0263) checked the role but not the document's branch, while the approvals list (purchase_approvals) shows only
--    the member's branches: a finance member limited to some branches could approve another branch's order knowing its id. (owner,
--    admin and finance are unlimited by 0138's branch_scope today, so this guards a future narrower approver and keeps both in step.)
create or replace function public.purchase_decide(p_kind text, p_id uuid, p_ok boolean, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare cid uuid; mk uuid; st text; br uuid;
begin
  if p_kind = 'po' then select company_id, created_by, appr, branch_id into cid, mk, st, br from public.purchase_orders where id = p_id for update;
  elsif p_kind = 'bill' then select company_id, created_by, appr, branch_id into cid, mk, st, br from public.purchase_bills where id = p_id for update;
  else raise exception 'نوع غير معروف'; end if;
  if cid is null or not public.has_role(cid, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not public.branch_ok(cid, br) then raise exception 'المستند غير موجود'; end if;
  if mk = auth.uid() and not public.has_role(cid, array['owner']) then raise exception 'لا تعتمد مستندا أنشأته بنفسك'; end if;
  if st is distinct from 'pending' then raise exception 'المستند ليس بانتظار الاعتماد'; end if;
  if not p_ok and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  perform set_config('waad.appr', '1', true);
  if p_kind = 'po' then update public.purchase_orders set appr = case when p_ok then 'approved' else 'rejected' end, appr_by = auth.uid(), appr_at = now(), appr_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id;
  else update public.purchase_bills set appr = case when p_ok then 'approved' else 'rejected' end, appr_by = auth.uid(), appr_at = now(), appr_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id; end if;
  perform set_config('waad.appr', '', true);
end $$;
revoke all on function public.purchase_decide(text, uuid, boolean, text) from public, anon;
grant execute on function public.purchase_decide(text, uuid, boolean, text) to authenticated;

-- 5. A down payment had no ceiling: an extra zero (100,000 on a contract of 50,000) issued a tax invoice that only a credit note
--    could undo. claim_figures (0263, unchanged otherwise) now refuses a down payment that would make the open down payments exceed
--    the contract value (projects.contract_value, before VAT like the claim's amount). Projects without a contract value are not checked.
CREATE OR REPLACE FUNCTION public.claim_figures(p_project uuid, p_kind text, p_lines jsonb, p_advance numeric, p_except uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p public.projects; g numeric := 0; pg numeric; ao numeric; bad text; vr numeric;
begin
  select * into p from public.projects where id = p_project;
  select case when nullif(btrim(coalesce(vat_no, '')), '') is null then 0 else 15 end into vr from public.companies where id = p.company_id;
  if p_kind <> 'advance' then
    if exists(select 1 from jsonb_array_elements(coalesce(p_lines, '[]')) l group by l->>'boq' having count(*) > 1) then raise exception 'البند مكرر في المستخلص؛ اذكر كل بند مرة واحدة بكميته المنفذة حتى تاريخه'; end if;
    if exists(select 1 from jsonb_array_elements(coalesce(p_lines, '[]')) l where coalesce((l->>'qty')::numeric, -1) < 0) then raise exception 'الكمية المنفذة لا تكون سالبة'; end if;
    if exists(select 1 from jsonb_array_elements(coalesce(p_lines, '[]')) l where not exists(select 1 from public.project_boq b where b.id = (l->>'boq')::uuid and b.project_id = p_project)) then
      raise exception 'بند ليس من بنود عقد هذا المشروع'; end if;
    select b.description into bad from jsonb_array_elements(coalesce(p_lines, '[]')) l join public.project_boq b on b.id = (l->>'boq')::uuid and b.project_id = p_project
     where (l->>'qty')::numeric > b.qty + 0.0005 limit 1;
    if bad is not null then raise exception 'الكمية المنفذة أكبر من كمية العقد في البند: %', bad; end if;
    select coalesce(sum(round((l->>'qty')::numeric * b.rate, 2)), 0) into g from jsonb_array_elements(coalesce(p_lines, '[]')) l
      join public.project_boq b on b.id = (l->>'boq')::uuid and b.project_id = p_project;
  end if;
  select coalesce(sum(this_gross - credited_gross) filter (where kind <> 'advance'), 0),
         coalesce(sum(this_gross - credited_gross) filter (where kind = 'advance'), 0) - coalesce(sum(advance_recovery - credited_recovery), 0)
    into pg, ao from public.project_claims where project_id = p_project and status = 'approved' and id is distinct from p_except;
  if p_kind = 'advance' and coalesce(p.contract_value, 0) > 0 and ao + round(coalesce(p_advance, 0), 2) > p.contract_value + 0.004 then
    raise exception 'الدفعة المقدمة (%) مع الدفعات المقدمة غير المستردة (%) تتجاوز قيمة العقد (%)', round(coalesce(p_advance, 0), 2), ao, p.contract_value;
  end if;
  return public.claim_calc(jsonb_build_object('kind', p_kind, 'gross_to_date', g, 'previous_gross', pg, 'advance', p_advance, 'adv_open', ao,
           'recovery_pct', p.advance_recovery_pct, 'retention_pct', p.retention_pct, 'retention_base', p.retention_base, 'vat_rate', coalesce(vr, 15)))
         || jsonb_build_object('gross_to_date', g, 'previous_gross', pg, 'adv_open', ao);
end $function$;
revoke all on function public.claim_figures(uuid, text, jsonb, numeric, uuid) from public, anon, authenticated;

-- 6. pr_pos_hours (0167) summed the till sales of every branch for a member limited to some branches (0138); the sales_invoices
--    policies show him only his branches. The same branch rule as pr_reps (0264): the scope is read once per call, the nightly run
--    (pr_sys) sees every branch.
create or replace function public.pr_pos_hours(p_company uuid) returns table(dow int, hour int, invoices int, sales numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare sc uuid[];
begin
  if not public.pr_g_sales(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  sc := case when public.pr_sys() then null else public.branch_scope(p_company) end;
  return query select extract(dow from s.created_at at time zone 'Asia/Riyadh')::int, extract(hour from s.created_at at time zone 'Asia/Riyadh')::int, count(*)::int, round(sum(s.total), 2)
    from public.sales_invoices s where s.company_id = p_company and s.pos_shift_id is not null and s.status = 'posted' and s.created_at > now() - interval '90 days'
     and (sc is null or coalesce(s.branch_id = any(sc), false))
   group by 1, 2 order by 1, 2;
end $$;
revoke all on function public.pr_pos_hours(uuid) from public, anon;
grant execute on function public.pr_pos_hours(uuid) to authenticated;

-- 7. assistant_miss_add (0264) took any number of rows from any member (300 calls in 3 seconds in the review): a script could fill the
--    free database. Each person adds at most 50 questions a day and a company keeps at most 3,000 (90 days); past either, the question
--    is skipped quietly (Rasheed's answer is not affected). Who asked is still not kept with the question: the count sits in a separate
--    table under a hash of the account, never shown, cleared after a day.
create table if not exists public.assistant_miss_hits (
  h text not null,
  at timestamptz not null default now()
);
create index if not exists assistant_miss_hits_h on public.assistant_miss_hits(h, at);
alter table public.assistant_miss_hits enable row level security;
revoke all on public.assistant_miss_hits from public, anon, authenticated;

create or replace function public.assistant_miss_add(p_company uuid, p_q text) returns void
language plpgsql security definer set search_path = public as $$
declare v_h text;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(trim(coalesce(p_q, ''))) < 2 then return; end if;
  v_h := md5('assistant_miss:' || coalesce((select auth.uid())::text, ''));
  perform pg_advisory_xact_lock(hashtext(v_h));
  if (select count(*) from public.assistant_miss_hits where assistant_miss_hits.h = v_h and at > now() - interval '1 day') >= 50 then return; end if;
  if (select count(*) from public.assistant_misses where company_id = p_company and at > now() - interval '90 days') >= 3000 then return; end if;
  delete from public.assistant_miss_hits where at < now() - interval '1 day';
  insert into public.assistant_miss_hits(h) values (v_h);
  insert into public.assistant_misses(company_id, q) values (p_company, left(public.assistant_mask(regexp_replace(trim(p_q), '\s+', ' ', 'g')), 300));
  delete from public.assistant_misses where company_id = p_company and at < now() - interval '90 days';
end $$;
revoke all on function public.assistant_miss_add(uuid, text) from public, anon;
grant execute on function public.assistant_miss_add(uuid, text) to authenticated;

-- 8. law_firm_apply (0243, anon) stopped for everyone once 200 applications were open: 200 scripted applications closed the door until
--    the team cleared them. The door now closes for a day only: at most 30 new applications in 24 hours across the site (a flood blocks
--    one day, real firms apply the next), with a storage ceiling of 1,000 open ones. The same e-mail, mobile number or commercial
--    registration as an open application is refused like the same licence. (A per-device limit, as careers_apply has, needs the
--    caller's address; the review asked for the counts only.)
create or replace function public.law_firm_apply(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare t text := btrim(coalesce(p->>'firm_type', '')); arr text[]; langs text[]; ph text := regexp_replace(coalesce(p->>'phone', ''), '[\s-]', '', 'g');
        sa text := upper(replace(btrim(coalesce(p->>'short_address', '')), ' ', '')); mu text := nullif(btrim(coalesce(p->>'map_url', '')), ''); wb text := nullif(btrim(coalesce(p->>'website', '')), '');
        ph9 text;
begin
  if coalesce((p->'consents'->>'licence')::boolean, false) is not true or coalesce((p->'consents'->>'confidential')::boolean, false) is not true
     or coalesce((p->'consents'->>'accurate')::boolean, false) is not true or coalesce((p->'consents'->>'verify')::boolean, false) is not true then
    raise exception 'وافق على الإقرارات الأربعة لإرسال الطلب'; end if;
  if t not in ('individual','professional_company','foreign') then raise exception 'اختر نوع المكتب'; end if;
  if t = 'professional_company' and length(btrim(coalesce(p->>'cr_no', ''))) < 5 then raise exception 'اكتب رقم سجل الشركة المهنية'; end if;
  if length(btrim(coalesce(p->>'name', ''))) < 3 then raise exception 'اكتب اسم المكتب'; end if;
  if btrim(coalesce(p->>'license_no', '')) !~ '^[0-9A-Za-z/ -]{3,40}$' then raise exception 'رقم ترخيص المكتب غير صحيح'; end if;
  if btrim(coalesce(p->>'applicant_license', '')) !~ '^[0-9A-Za-z/ -]{3,40}$' then raise exception 'رقم رخصة المحاماة غير صحيح'; end if;
  if coalesce(p->>'applicant_role', '') not in ('owner','partner','manager','lawyer') then raise exception 'اختر صفتك في المكتب'; end if;
  if length(btrim(coalesce(p->>'contact', ''))) < 5 then raise exception 'اكتب اسمك الكامل'; end if;
  if coalesce(p->>'email', '') !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'البريد الإلكتروني غير صحيح'; end if;
  if ph !~ '^(05[0-9]{8}|\+?9665[0-9]{8})$' then raise exception 'رقم الجوال بصيغة 05XXXXXXXX'; end if;
  if length(btrim(coalesce(p->>'city', ''))) < 2 then raise exception 'اختر المدينة'; end if;
  if length(btrim(coalesce(p->>'address', ''))) < 5 then raise exception 'اكتب عنوان المكتب (الحي والشارع)'; end if;
  if sa <> '' and sa !~ '^[A-Z]{4}[0-9]{4}$' then raise exception 'العنوان الوطني المختصر 4 حروف ثم 4 أرقام، مثل RRRD2929'; end if;
  if mu is not null and mu !~* '^https://[^\s]{6,290}$' then raise exception 'رابط الخرائط يبدأ بـ https://'; end if;
  if wb is not null and wb !~* '^(https?://)?[a-z0-9-]+(\.[a-z0-9-]+)+(/[^\s]*)?$' then raise exception 'الموقع الإلكتروني غير صحيح'; end if;
  if coalesce((p->>'lawyers_count')::int, 0) < 1 then raise exception 'اكتب عدد المحامين المرخصين في المكتب'; end if;
  arr := array(select left(btrim(x), 60) from jsonb_array_elements_text(coalesce(p->'specialties', '[]')) x where btrim(x) <> '' limit 15);
  if coalesce(array_length(arr, 1), 0) = 0 then raise exception 'اختر تخصصا واحدا على الأقل'; end if;
  langs := array(select left(btrim(x), 30) from jsonb_array_elements_text(coalesce(p->'languages', '[]')) x where btrim(x) <> '' limit 8);
  perform pg_advisory_xact_lock(hashtext('law_firm_apply'));   -- the counts below are read one application at a time
  if (select count(*) from public.law_firm_applications where status = 'new') >= 1000 then raise exception 'استقبال الطلبات متوقف مؤقتا، تواصل معنا'; end if;
  if (select count(*) from public.law_firm_applications where created_at > now() - interval '24 hours') >= 30 then
    raise exception 'وصلنا عدد كبير من الطلبات اليوم، أرسل طلبك غدا أو تواصل معنا'; end if;
  if exists(select 1 from public.law_firm_applications where status = 'new' and lower(btrim(license_no)) = lower(btrim(p->>'license_no'))) then raise exception 'وصلنا طلب بهذا الترخيص، سنتواصل معكم'; end if;
  ph9 := right(ph, 9);
  if exists(select 1 from public.law_firm_applications a where a.status = 'new'
             and (lower(a.email) = lower(btrim(p->>'email')) or right(regexp_replace(a.phone, '[^0-9]', '', 'g'), 9) = ph9
                  or (nullif(btrim(coalesce(p->>'cr_no', '')), '') is not null and lower(btrim(a.cr_no)) = lower(btrim(p->>'cr_no'))))) then
    raise exception 'وصلنا طلب بهذا البريد أو الجوال أو السجل، سنتواصل معكم'; end if;
  insert into public.law_firm_applications(name, license_no, city, specialties, contact_name, email, phone, note, firm_type, cr_no, address, founded_year, lawyers_count,
    languages, website, applicant_role, applicant_license, consents, short_address, map_url)
  values (btrim(p->>'name'), btrim(p->>'license_no'), btrim(p->>'city'), arr, btrim(p->>'contact'), btrim(p->>'email'), ph, nullif(btrim(coalesce(p->>'note', '')), ''),
    t, nullif(btrim(coalesce(p->>'cr_no', '')), ''), btrim(p->>'address'), nullif(p->>'founded_year', '')::int, (p->>'lawyers_count')::int,
    langs, wb, p->>'applicant_role', btrim(p->>'applicant_license'),
    jsonb_build_object('licence', true, 'confidential', true, 'accurate', true, 'verify', true, 'at', now()), nullif(sa, ''), mu);
end $$;
revoke all on function public.law_firm_apply(jsonb) from public;
grant execute on function public.law_firm_apply(jsonb) to anon, authenticated;
create index if not exists law_firm_applications_created on public.law_firm_applications(created_at);

-- 9. TRUNCATE skips row triggers and RLS, and Supabase's default grants gave anon / authenticated TRUNCATE on every public table,
--    audit_log included (append-only by a row trigger only). No API path truncates today; this closes it in depth: TRUNCATE is
--    revoked from anon and authenticated on every public table and for tables created later, and every append-only table (the ones
--    guarded by block_change, cn_guard or zatca_docs_guard) refuses TRUNCATE with a statement trigger. The company purge deletes rows
--    (it never truncates), so it is not affected; the backup's acl.tsv lists select/insert/update/delete only.
revoke truncate on all tables in schema public from anon, authenticated;
alter default privileges in schema public revoke truncate on tables from anon, authenticated;

create or replace function public.block_truncate() returns trigger language plpgsql set search_path = public as $$
begin
  raise exception '% records are append-only and cannot be truncated', tg_table_name using errcode = '42501';
end $$;
revoke all on function public.block_truncate() from public, anon, authenticated;

do $$
declare r record;
begin
  for r in select distinct c.relname from pg_trigger g join pg_class c on c.oid = g.tgrelid join pg_namespace n on n.oid = c.relnamespace
            join pg_proc f on f.oid = g.tgfoid
           where n.nspname = 'public' and not g.tgisinternal and f.proname in ('block_change', 'cn_guard', 'zatca_docs_guard') and c.relkind = 'r' loop
    continue when exists(select 1 from pg_trigger g join pg_class c on c.oid = g.tgrelid join pg_namespace n on n.oid = c.relnamespace
                          where n.nspname = 'public' and c.relname = r.relname and g.tgname = r.relname || '_no_truncate');
    execute format('create trigger %I before truncate on public.%I for each statement execute function public.block_truncate()', r.relname || '_no_truncate', r.relname);
  end loop;
end $$;

notify pgrst, 'reload schema';
