-- 0258: the database side of the external security review (2026-12-15, findings verified against the code).

-- 1. WAD-14 attachment paths. `path` (0198) is where a row's file sits in the private bucket. It was an ordinary column: a member could
--    write another company's path into a row of their own, then get a signed link to that file, or delete the row and have the sweep
--    delete it. Now only the move itself (file_move_done) writes it, always the row's own <company>/<table>/<id>, and the trash queues
--    only a row's own path. The files function checks the same shape before signing.
create or replace function public.file_path_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if coalesce(current_setting('waad.file_move', true), '') = '1' then return new; end if;
  if tg_op = 'INSERT' then new.path := null; else new.path := old.path; end if;
  return new;
end $$;
revoke all on function public.file_path_guard() from public, anon, authenticated;
do $$
declare t text;
begin
  foreach t in array public.file_tables() loop
    if to_regclass('public.' || t) is null then continue; end if;
    execute format('drop trigger if exists zz_file_path_guard on public.%I', t);
    execute format('create trigger zz_file_path_guard before insert or update of path on public.%I for each row execute function public.file_path_guard()', t);
  end loop;
end $$;
create or replace function public.file_move_done(p_table text, p_id uuid, p_path text) returns boolean
language plpgsql security definer set search_path = public as $$
declare n int; co uuid;
begin
  if not p_table = any(public.file_tables()) then raise exception 'bad table'; end if;
  execute format('select company_id from public.%I where id = $1', p_table) into co using p_id;
  if co is null or p_path is distinct from (co::text || '/' || p_table || '/' || p_id::text) then raise exception 'bad path'; end if;
  perform set_config('waad.file_move', '1', true);
  execute format('update public.%I set path = $1, data = null where id = $2 and path is null and data is not null', p_table) using p_path, p_id;
  get diagnostics n = row_count;
  perform set_config('waad.file_move', '', true);
  return n = 1;
end $$;
revoke all on function public.file_move_done(text, uuid, text) from public, anon, authenticated;
grant execute on function public.file_move_done(text, uuid, text) to service_role;
create or replace function public.file_trash_add() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if old.path = old.company_id::text || '/' || tg_table_name || '/' || old.id::text then
    insert into public.file_trash(path) values (old.path) on conflict do nothing;
  end if;
  return old;
end $$;
revoke all on function public.file_trash_add() from public, anon, authenticated;

-- 2. WAD-13 agreements: the approval cycle (0233/0237) moves only through its own functions. Changed straight through the API, the
--    cycle columns were writable (a sales user could mark a contract approved or signed, skip legal review, or reopen a signed one), and
--    the clauses could be edited after approval. This check runs as the caller (security invoker): direct API calls run as
--    «authenticated», the cycle functions as their owner, so only the latter may move the cycle.
create or replace function public.agreements_cycle_lock() returns trigger language plpgsql set search_path = public as $$
declare lc text; terms boolean;
begin
  if current_user not in ('authenticated', 'anon') then return coalesce(new, old); end if;
  if tg_table_name = 'agreements' then
    if tg_op = 'INSERT' then
      new.lifecycle := case when new.lifecycle is null then null else 'draft' end; new.legal_request_id := null; new.legal_note := null;
      new.signed_on := null; new.our_signatory := null; new.their_signatory := null; return new;
    end if;
    new.lifecycle := old.lifecycle; new.legal_request_id := old.legal_request_id; new.legal_note := old.legal_note;
    new.signed_on := old.signed_on; new.our_signatory := old.our_signatory; new.their_signatory := old.their_signatory;
    terms := (new.title, new.value, new.start_date, new.end_date, new.party_id, new.direction, new.kind, new.billing)
             is distinct from (old.title, old.value, old.start_date, old.end_date, old.party_id, old.direction, old.kind, old.billing);
    if terms and old.lifecycle = 'signed' then raise exception 'العقد موقّع ولا تُعدّل شروطه؛ أضف ملحقا أو عقدا جديدا'; end if;
    if terms and old.lifecycle = 'legal_review' then raise exception 'العقد قيد المراجعة القانونية؛ انتظر قرارها ثم عدّله'; end if;
    if terms and old.lifecycle = 'approved' then new.lifecycle := 'draft'; end if;   -- an edited contract needs legal approval again
    return new;
  end if;
  -- agreement_clauses: only while the contract is a draft (the clause functions check the same)
  select a.lifecycle into lc from public.agreements a where a.id = coalesce(new.agreement_id, old.agreement_id);
  if coalesce(lc, 'draft') <> 'draft' then raise exception 'بنود العقد لا تُعدّل بعد إرساله للمراجعة أو اعتماده أو توقيعه'; end if;
  return coalesce(new, old);
end $$;
revoke all on function public.agreements_cycle_lock() from public, anon, authenticated;
drop trigger if exists zz_agreements_cycle_lock on public.agreements;
create trigger zz_agreements_cycle_lock before insert or update on public.agreements for each row execute function public.agreements_cycle_lock();
drop trigger if exists zz_agreements_cycle_lock on public.agreement_clauses;
create trigger zz_agreements_cycle_lock before insert or update or delete on public.agreement_clauses for each row execute function public.agreements_cycle_lock();

-- 3. WAD-15 mailboxes: the saved app password stays only while the mailbox (address, server, user name) stays the same. Changing any of
--    them without typing the password again would have sent the old password to the new server.
create or replace function public.recruit_mailbox_set(p_company uuid, p_email text, p_host text, p_username text, p_password text) returns void
language plpgsql security definer set search_path = public as $$
declare had boolean;
begin
  if not public.recruit_can(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_email is null or btrim(p_email) !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'البريد الإلكتروني غير صحيح'; end if;
  if lower(btrim(coalesce(p_host, ''))) ~ '(outlook|office365|hotmail|live)\.com$' then raise exception 'بريد مايكروسوفت لا يقبل كلمات مرور التطبيقات للقراءة، ولا يمكن ربطه بهذه الطريقة'; end if;
  had := exists(select 1 from public.recruit_mailbox_secrets where company_id = p_company);
  if not had and length(coalesce(p_password, '')) < 4 then raise exception 'أدخل كلمة مرور التطبيق'; end if;
  if had and length(coalesce(p_password, '')) < 4 and exists(select 1 from public.recruit_mailboxes m where m.company_id = p_company and (m.host is distinct from lower(btrim(p_host))
       or m.username is distinct from btrim(coalesce(nullif(btrim(p_username), ''), p_email)) or m.email is distinct from lower(btrim(p_email)))) then
    raise exception 'أدخل كلمة مرور التطبيق من جديد عند تغيير البريد أو الخادم أو اسم المستخدم'; end if;
  insert into public.recruit_mailboxes(company_id, email, host, username, enabled, since, last_status, last_check_at, updated_by, updated_at)
  values (p_company, lower(btrim(p_email)), lower(btrim(p_host)), btrim(coalesce(nullif(btrim(p_username), ''), p_email)), true, public.riyadh_today() - 7, null, null, (select auth.uid()), now())
  on conflict (company_id) do update set email = excluded.email, host = excluded.host, username = excluded.username, enabled = true,
    last_status = null, last_check_at = null, updated_by = excluded.updated_by, updated_at = now();
  if length(coalesce(p_password, '')) >= 4 then
    insert into public.recruit_mailbox_secrets(company_id, secret) values (p_company, regexp_replace(p_password, '\s', '', 'g'))
    on conflict (company_id) do update set secret = excluded.secret;
  end if;
end $$;
create or replace function public.support_mailbox_set(p_company uuid, p_email text, p_host text, p_username text, p_password text) returns void
language plpgsql security definer set search_path = public as $$
declare had boolean;
begin
  if not public.fin_can(p_company, 'sales') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_email is null or btrim(p_email) !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'البريد الإلكتروني غير صحيح'; end if;
  if lower(btrim(coalesce(p_host, ''))) ~ '(outlook|office365|hotmail|live)\.com$' then raise exception 'بريد مايكروسوفت لا يقبل كلمات مرور التطبيقات للقراءة، ولا يمكن ربطه بهذه الطريقة'; end if;
  had := exists(select 1 from public.support_mailbox_secrets where company_id = p_company);
  if not had and length(coalesce(p_password, '')) < 4 then raise exception 'أدخل كلمة مرور التطبيق'; end if;
  if had and length(coalesce(p_password, '')) < 4 and exists(select 1 from public.support_mailboxes m where m.company_id = p_company and (m.host is distinct from lower(btrim(p_host))
       or m.username is distinct from btrim(coalesce(nullif(btrim(p_username), ''), p_email)) or m.email is distinct from lower(btrim(p_email)))) then
    raise exception 'أدخل كلمة مرور التطبيق من جديد عند تغيير البريد أو الخادم أو اسم المستخدم'; end if;
  insert into public.support_mailboxes(company_id, email, host, username, enabled, since, last_status, last_check_at, updated_by, updated_at)
  values (p_company, lower(btrim(p_email)), lower(btrim(p_host)), btrim(coalesce(nullif(btrim(p_username), ''), p_email)), true, public.riyadh_today() - 2, null, null, (select auth.uid()), now())
  on conflict (company_id) do update set email = excluded.email, host = excluded.host, username = excluded.username, enabled = true, last_status = null, last_check_at = null, updated_by = excluded.updated_by, updated_at = now();
  if length(coalesce(p_password, '')) >= 4 then
    insert into public.support_mailbox_secrets(company_id, secret) values (p_company, regexp_replace(p_password, '\s', '', 'g')) on conflict (company_id) do update set secret = excluded.secret;
  end if;
end $$;

-- 4. WAD-32 payments: the invoice or bill is locked before what is left on it is read, and money out of a cash or bank account waits
--    for the other payments from that account, so two at once cannot overpay a document or take the account below zero. Unchanged otherwise.
create or replace function public.record_payment(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  dir text := p_doc->>'direction'; pid uuid := (p_doc->>'party')::uuid; amt numeric := round((p_doc->>'amount')::numeric, 2);
  d date := coalesce((p_doc->>'date')::date, current_date); acc text := coalesce(p_doc->>'account','1120');
  inv uuid := nullif(p_doc->>'invoice','')::uuid; bil uuid := nullif(p_doc->>'bill','')::uuid;
  tot numeric; ddate date; dparty uuid; pid2 uuid; no text;
begin
  perform public.require_fin(p_company, case dir when 'in' then 'sales' else 'purch' end);
  if dir not in ('in','out') then raise exception 'نوع السند غير صالح'; end if;
  if amt is null or amt <= 0 then raise exception 'أدخل مبلغاً أكبر من صفر'; end if;
  if d > current_date then raise exception 'تاريخ السند لا يكون في المستقبل'; end if;
  if acc not in (select code from public.accounts where company_id = p_company and parent_code = '1100' and not is_header) then raise exception 'اختر الصندوق أو البنك'; end if;
  if not exists(select 1 from public.parties where id = pid and company_id = p_company and kind = case dir when 'in' then 'customer' else 'supplier' end) then
    raise exception 'الطرف غير صالح'; end if;
  if dir = 'in' and bil is not null or dir = 'out' and inv is not null then raise exception 'المستند لا يطابق نوع السند'; end if;
  if coalesce(inv, bil) is not null then
    if inv is not null then select total, date, party_id into tot, ddate, dparty from public.sales_invoices where id = inv and company_id = p_company and status = 'posted' for update;
    else select total, date, party_id into tot, ddate, dparty from public.purchase_bills where id = bil and company_id = p_company and status = 'posted' for update; end if;
    if tot is null then raise exception 'المستند غير موجود أو ملغى'; end if;
    if dparty <> pid then raise exception 'المستند لا يخص هذا الطرف'; end if;
    if d < ddate then raise exception 'تاريخ السند قبل تاريخ الفاتورة'; end if;
    if amt > tot - public.paid_on(coalesce(inv,bil)) + 0.001 then raise exception 'المبلغ أكبر من المتبقي (%)', tot - public.paid_on(coalesce(inv,bil)); end if;
  end if;
  if dir = 'out' then perform pg_advisory_xact_lock(hashtext('cash:' || p_company::text || ':' || acc)); end if;
  if dir = 'out' and amt > public.account_balance(p_company, acc, d) then raise exception 'الرصيد المتاح %', public.account_balance(p_company, acc, d); end if;
  no := public.next_doc_no(p_company, case dir when 'in' then 'RV' else 'PV' end);
  insert into public.payments(company_id, no, direction, party_id, invoice_id, bill_id, date, amount, account_code, note)
  values (p_company, no, dir, pid, inv, bil, d, amt, acc, p_doc->>'note') returning id into pid2;
  perform public.post_journal(p_company, d, case dir when 'in' then 'سند قبض ' else 'سند صرف ' end || no, case dir when 'in' then 'receipt' else 'payment' end, pid2,
    case dir when 'in' then jsonb_build_array(jsonb_build_object('a',acc,'d',amt), jsonb_build_object('a','1200','c',amt))
             else jsonb_build_array(jsonb_build_object('a','2100','d',amt), jsonb_build_object('a',acc,'c',amt)) end);
  return pid2;
end $$;
create or replace function public.record_payment_fx(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare dir text := p_doc->>'direction'; doc uuid := coalesce(nullif(p_doc->>'invoice',''), nullif(p_doc->>'bill',''))::uuid;
  d date := coalesce(nullif(p_doc->>'date','')::date, current_date); acc text := coalesce(p_doc->>'account','1120');
  fa numeric := round((p_doc->>'fx_amount')::numeric, 2); r numeric := (p_doc->>'fx_rate')::numeric;
  tot numeric; fxt numeric; cur text; ddate date; pid uuid; rem numeric; fxrem numeric; settle numeric; cash numeric; diff numeric; no text; payid uuid; lines jsonb;
begin
  if dir not in ('in','out') then raise exception 'نوع السند غير صالح'; end if;
  perform public.require_fin(p_company, case dir when 'in' then 'sales' else 'purch' end);
  perform public.ensure_fin2_accounts(p_company);
  if dir = 'in' then select total, fx_total, currency, date, party_id into tot, fxt, cur, ddate, pid from public.sales_invoices where id = doc and company_id = p_company and status = 'posted' for update;
  else select total, fx_total, currency, date, party_id into tot, fxt, cur, ddate, pid from public.purchase_bills where id = doc and company_id = p_company and status = 'posted' for update; end if;
  if tot is null then raise exception 'المستند غير موجود أو ملغى'; end if;
  if cur is null then raise exception 'المستند بالريال — استخدم سند القبض أو الصرف العادي'; end if;
  if coalesce(fa, 0) <= 0 then raise exception 'أدخل المبلغ بالعملة'; end if;
  if coalesce(r, 0) <= 0 then raise exception 'أدخل سعر صرف أكبر من صفر'; end if;
  if d > current_date or d < ddate then raise exception 'تاريخ السند غير صحيح'; end if;
  if acc not in (select code from public.accounts where company_id = p_company and parent_code = '1100' and not is_header) then raise exception 'اختر الصندوق أو البنك'; end if;
  rem := tot - public.paid_on(doc);
  fxrem := round(fxt * rem / tot, 2);
  if fa > fxrem + 0.004 then raise exception 'المبلغ أكبر من المتبقي (% %)', fxrem, cur; end if;
  settle := case when fa >= fxrem - 0.004 then rem else round(fa * tot / fxt, 2) end;
  cash := round(fa * r, 2); diff := cash - settle;
  if dir = 'out' then perform pg_advisory_xact_lock(hashtext('cash:' || p_company::text || ':' || acc)); end if;
  if dir = 'out' and cash > public.account_balance(p_company, acc, d) then raise exception 'الرصيد المتاح %', public.account_balance(p_company, acc, d); end if;
  no := public.next_doc_no(p_company, case dir when 'in' then 'RV' else 'PV' end);
  insert into public.payments(company_id, no, direction, party_id, invoice_id, bill_id, date, amount, account_code, note, currency, fx_amount, fx_rate)
  values (p_company, no, dir, pid, case dir when 'in' then doc end, case dir when 'out' then doc end, d, settle, acc, p_doc->>'note', cur, fa, r) returning id into payid;
  if dir = 'in' then
    lines := jsonb_build_array(jsonb_build_object('a', acc, 'd', cash), jsonb_build_object('a','1200','c', settle));
    if diff > 0 then lines := lines || jsonb_build_array(jsonb_build_object('a','4950','c', diff));
    elsif diff < 0 then lines := lines || jsonb_build_array(jsonb_build_object('a','5950','d', -diff)); end if;
  else
    lines := jsonb_build_array(jsonb_build_object('a','2100','d', settle), jsonb_build_object('a', acc, 'c', cash));
    if diff > 0 then lines := lines || jsonb_build_array(jsonb_build_object('a','5950','d', diff));
    elsif diff < 0 then lines := lines || jsonb_build_array(jsonb_build_object('a','4950','c', -diff)); end if;
  end if;
  perform public.post_journal(p_company, d, case dir when 'in' then 'سند قبض ' else 'سند صرف ' end || no || ' — ' || fa || ' ' || cur || ' × ' || r,
    case dir when 'in' then 'receipt' else 'payment' end, payid, lines);
  return payid;
end $$;

-- 5. WAD-09 branches in the warehouse: someone limited to branches (0136/0138) works only in their branches' warehouses. The warehouses
--    themselves were already limited; the bins, bin moves, pick lists, transfers and the functions that change them were not.
--    Policies are set checks (0219): «warehouse_id in (select id from warehouses)» — that list is itself limited by the warehouses' policy.
create or replace function public.wh_ok(p_wh uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select public.branch_ok(w.company_id, w.branch_id) from public.warehouses w where w.id = p_wh), false)
$$;
revoke all on function public.wh_ok(uuid) from public, anon, authenticated;
drop policy if exists branch_scope on public.stock_bins;
create policy branch_scope on public.stock_bins as restrictive for all using (warehouse_id in (select id from public.warehouses)) with check (warehouse_id in (select id from public.warehouses));
drop policy if exists branch_scope on public.bin_moves;
create policy branch_scope on public.bin_moves as restrictive for all using (warehouse_id in (select id from public.warehouses)) with check (warehouse_id in (select id from public.warehouses));
drop policy if exists branch_scope on public.pick_lists;
create policy branch_scope on public.pick_lists as restrictive for all using (warehouse_id in (select id from public.warehouses)) with check (warehouse_id in (select id from public.warehouses));
drop policy if exists branch_scope on public.pick_lines;
create policy branch_scope on public.pick_lines as restrictive for all using (pick_id in (select id from public.pick_lists)) with check (pick_id in (select id from public.pick_lists));
drop policy if exists branch_scope on public.stock_transfers;
create policy branch_scope on public.stock_transfers as restrictive for all using (from_wh in (select id from public.warehouses) or to_wh in (select id from public.warehouses))
  with check (from_wh in (select id from public.warehouses));
create or replace function public.bin_move(p_company uuid, p_wh uuid, p_item uuid, p_from uuid, p_to uuid, p_qty numeric, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare onh numeric; placed numeric;
begin
  if not public.fin_can(p_company, 'stock') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.warehouses where id = p_wh and company_id = p_company) or not public.wh_ok(p_wh) then raise exception 'المستودع غير موجود'; end if;
  if not exists(select 1 from public.items where id = p_item and company_id = p_company and type = 'stock') then raise exception 'اختر صنفا مخزنيا'; end if;
  if coalesce(p_qty, 0) <= 0 then raise exception 'الكمية يجب أن تكون أكبر من صفر'; end if;
  if p_from is null and p_to is null or p_from = p_to then raise exception 'اختر موقعا مختلفا'; end if;
  if (p_from is not null and not exists(select 1 from public.stock_bins where id = p_from and warehouse_id = p_wh))
     or (p_to is not null and not exists(select 1 from public.stock_bins where id = p_to and warehouse_id = p_wh and active)) then raise exception 'الموقع ليس في هذا المستودع'; end if;
  if p_from is not null then
    if public.bin_qty(p_from, p_item) < p_qty then raise exception 'الكمية في الموقع لا تكفي (المتاح %)', public.bin_qty(p_from, p_item); end if;
  else
    select coalesce(sum(qty), 0) into onh from public.stock_moves where warehouse_id = p_wh and item_id = p_item;
    select coalesce(sum(case when to_bin is not null then qty else 0 end) - sum(case when from_bin is not null then qty else 0 end), 0) into placed from public.bin_moves where warehouse_id = p_wh and item_id = p_item;
    if onh - placed < p_qty then raise exception 'الكمية غير المخزّنة في موقع لا تكفي (المتاح %)', greatest(onh - placed, 0); end if;
  end if;
  insert into public.bin_moves(company_id, warehouse_id, item_id, from_bin, to_bin, qty, kind, note)
  values (p_company, p_wh, p_item, p_from, p_to, p_qty, case when p_from is null then 'put' when p_to is null then 'adjust' else 'move' end, nullif(btrim(coalesce(p_note, '')), ''));
end $$;
create or replace function public.pick_create(p_company uuid, p_order uuid, p_wh uuid, p_lines jsonb default null, p_assigned uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.sales_orders; wh uuid; pid uuid; l jsonb; n int := 0;
begin
  if not (public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'sales')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_order is not null then
    select * into o from public.sales_orders where id = p_order and company_id = p_company and kind = 'order';
    if not found then raise exception 'أمر البيع غير موجود'; end if;
    if o.status <> 'open' then raise exception 'أمر البيع ليس مفتوحا'; end if;
  end if;
  wh := coalesce(p_wh, o.warehouse_id, public.wh_default(p_company));
  if not exists(select 1 from public.warehouses where id = wh and company_id = p_company) or not public.wh_ok(wh) then raise exception 'المستودع غير موجود'; end if;
  if p_assigned is not null and not exists(select 1 from public.employees where id = p_assigned and company_id = p_company) then raise exception 'الموظف غير موجود'; end if;
  insert into public.pick_lists(company_id, no, warehouse_id, order_id, party_id, assigned_to)
  values (p_company, public.next_doc_no(p_company, 'PK'), wh, p_order, o.party_id, p_assigned) returning id into pid;
  if p_order is not null then
    insert into public.pick_lines(pick_id, company_id, item_id, qty, bin_id)
    select pid, p_company, l.item_id, sum(l.qty - l.delivered), public.bin_best(wh, l.item_id) from public.sales_order_lines l join public.items i on i.id = l.item_id
     where l.order_id = p_order and i.type = 'stock' and l.qty > l.delivered group by l.item_id;
    get diagnostics n = row_count;
  else
    for l in select * from jsonb_array_elements(coalesce(p_lines, '[]')) loop
      if coalesce((l->>'qty')::numeric, 0) <= 0 then continue; end if;
      if not exists(select 1 from public.items where id = (l->>'item')::uuid and company_id = p_company and type = 'stock') then raise exception 'اختر صنفا مخزنيا'; end if;
      insert into public.pick_lines(pick_id, company_id, item_id, qty, bin_id) values (pid, p_company, (l->>'item')::uuid, (l->>'qty')::numeric, public.bin_best(wh, (l->>'item')::uuid));
      n := n + 1;
    end loop;
  end if;
  if n = 0 then raise exception 'لا أصناف مخزنية بانتظار التجهيز'; end if;
  return pid;
end $$;
create or replace function public.pick_confirm(p_pick uuid, p_lines jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare p public.pick_lists; l jsonb; ln public.pick_lines; q numeric; b uuid;
begin
  select * into p from public.pick_lists where id = p_pick for update;   -- one confirmation per list
  if not found or not public.fin_can(p.company_id, 'stock') or not public.wh_ok(p.warehouse_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p.status <> 'open' then raise exception 'القائمة ليست مفتوحة'; end if;
  -- lists of the same warehouse confirm one after another, so two of them cannot both take the last units of a bin
  perform pg_advisory_xact_lock(hashtext('bins:' || p.warehouse_id::text));
  for l in select * from jsonb_array_elements(coalesce(p_lines, '[]')) loop
    select * into ln from public.pick_lines where id = (l->>'line')::bigint and pick_id = p_pick;
    if not found then raise exception 'سطر غير موجود'; end if;
    q := coalesce((l->>'picked')::numeric, 0); b := coalesce(nullif(l->>'bin', '')::uuid, ln.bin_id);
    if q < 0 or q > ln.qty then raise exception 'الكمية المجهّزة بين صفر والمطلوب'; end if;
    if b is not null and not exists(select 1 from public.stock_bins where id = b and warehouse_id = p.warehouse_id) then raise exception 'الموقع ليس في هذا المستودع'; end if;
    if q > 0 and b is not null then
      if public.bin_qty(b, ln.item_id) < q then raise exception 'الكمية في الموقع % لا تكفي', (select code from public.stock_bins where id = b); end if;
      insert into public.bin_moves(company_id, warehouse_id, item_id, from_bin, to_bin, qty, kind, pick_id) values (p.company_id, p.warehouse_id, ln.item_id, b, null, q, 'pick', p_pick);
    end if;
    update public.pick_lines set picked = q, bin_id = b where id = ln.id;
  end loop;
  if not exists(select 1 from public.pick_lines where pick_id = p_pick and picked > 0) then raise exception 'لم يُجهّز شيء'; end if;
  update public.pick_lists set status = 'picked', picked_at = now() where id = p_pick;
end $$;
create or replace function public.pick_pack(p_pick uuid, p_boxes int, p_weight numeric, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare p public.pick_lists;
begin
  select * into p from public.pick_lists where id = p_pick;
  if not found or not public.fin_can(p.company_id, 'stock') or not public.wh_ok(p.warehouse_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p.status <> 'picked' then raise exception 'جهّز الأصناف أولا'; end if;
  if coalesce(p_boxes, 0) < 1 then raise exception 'عدد الصناديق'; end if;
  update public.pick_lists set status = 'packed', boxes = p_boxes, weight_kg = p_weight, note = coalesce(nullif(btrim(coalesce(p_note, '')), ''), note), packed_at = now() where id = p_pick;
end $$;
create or replace function public.pick_status(p_pick uuid, p_status text) returns void
language plpgsql security definer set search_path = public as $$
declare p public.pick_lists;
begin
  select * into p from public.pick_lists where id = p_pick;
  if not found or not public.fin_can(p.company_id, 'stock') or not public.wh_ok(p.warehouse_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_status = 'done' and p.status <> 'packed' then raise exception 'غلّف الطلب أولا'; end if;
  if p_status = 'cancelled' and p.status not in ('open') then raise exception 'تُلغى القائمة قبل التجهيز فقط'; end if;
  if p_status not in ('done','cancelled') then raise exception 'حالة غير صحيحة'; end if;
  update public.pick_lists set status = p_status, done_at = case when p_status = 'done' then now() end where id = p_pick;
end $$;
create or replace function public.stock_transfer(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare fw uuid := (p_doc->>'from')::uuid; tw uuid := (p_doc->>'to')::uuid; d date := coalesce((p_doc->>'date')::date, current_date);
  tid uuid; l jsonb; it public.items; q numeric; st record; v numeric; r record; take numeric; left_q numeric;
begin
  perform public.require_fin(p_company, 'stock');
  if fw is null or tw is null or fw = tw then raise exception 'اختر مستودعين مختلفين'; end if;
  if (select count(*) from public.warehouses where id in (fw, tw) and company_id = p_company and active) <> 2 then raise exception 'المستودع غير موجود أو موقوف'; end if;
  if not public.wh_ok(fw) then raise exception 'المستودع غير موجود أو موقوف'; end if;   -- from one of the user's own branches
  if d > current_date then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if jsonb_array_length(coalesce(p_doc->'lines', '[]')) = 0 then raise exception 'أضف بنداً واحداً على الأقل'; end if;
  insert into public.stock_transfers(company_id, no, date, from_wh, to_wh, note)
  values (p_company, public.next_doc_no(p_company, 'TRF'), d, fw, tw, nullif(trim(p_doc->>'note'), '')) returning id into tid;
  for l in select * from jsonb_array_elements(p_doc->'lines') loop
    q := (l->>'qty')::numeric;
    if q is null or q <= 0 then raise exception 'الكمية أكبر من صفر'; end if;
    select * into it from public.items where id = (l->>'item')::uuid and company_id = p_company and type = 'stock';
    if not found then raise exception 'الصنف غير موجود أو ليس مخزنياً'; end if;
    select * into st from public.stock_state(it.id);
    insert into public.stock_transfer_lines(transfer_id, item_id, qty) values (tid, it.id, q);
    if it.track_expiry then
      -- move batch by batch (earliest expiry first) so the batches arrive intact
      left_q := q;
      for r in select * from public.stock_batches where item_id = it.id and warehouse_id = fw and qty > 0 order by expiry nulls last, id loop
        exit when left_q <= 0;
        take := least(r.qty, left_q); v := round(take * st.avg_cost, 2);
        insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, batch, expiry, note) values (p_company, it.id, fw, d, -take, -v, 'transfer', tid, r.batch, r.expiry, 'تحويل');
        insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, batch, expiry, note) values (p_company, it.id, tw, d, take, v, 'transfer', tid, r.batch, r.expiry, 'تحويل');
        left_q := left_q - take;
      end loop;
      if left_q > 0 then
        v := round(left_q * st.avg_cost, 2);
        insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note) values (p_company, it.id, fw, d, -left_q, -v, 'transfer', tid, 'تحويل');
        insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note) values (p_company, it.id, tw, d, left_q, v, 'transfer', tid, 'تحويل');
      end if;
    else
      v := round(q * st.avg_cost, 2);
      insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note) values (p_company, it.id, fw, d, -q, -v, 'transfer', tid, 'تحويل');
      insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note) values (p_company, it.id, tw, d, q, v, 'transfer', tid, 'تحويل');
    end if;
  end loop;
  return tid;
end $$;

-- 6. WAD-10 dashboard figures: collections, payments out and stock value count only the viewer's branches, like sales and purchases
--    already did (someone limited to branches no longer sees the whole company's totals). Unchanged otherwise (0190).
create or replace function public.dash_metric(p_company uuid, p_metric text, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare f date := coalesce(p_from, date_trunc('month', current_date)::date); t date := coalesce(p_to, current_date); v numeric; r jsonb;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t < f or t - f > 1100 then raise exception 'الفترة غير صحيحة'; end if;
  if p_metric in ('sales','sales_by_month','top_customers','top_items','receivables','overdue') and not public.fin_can(p_company, 'sales') then return null; end if;
  if p_metric in ('purchases','payables') and not public.fin_can(p_company, 'purch') then return null; end if;
  if p_metric in ('collections','payments_out','cash','expenses') and not public.fin_can(p_company, 'je') then return null; end if;
  if p_metric in ('headcount','headcount_by_dept','on_leave_today','new_hires') and not (public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_emp')) then return null; end if;
  if p_metric in ('stock_value','low_stock') and not public.fin_can(p_company, 'stock') then return null; end if;
  if p_metric = 'open_tickets' and not public.fin_can(p_company, 'sales') then return null; end if;
  case p_metric
  when 'sales' then select coalesce(sum(subtotal), 0) into v from public.sales_invoices where company_id = p_company and status <> 'void' and date between f and t and public.branch_ok(company_id, branch_id);
  when 'purchases' then select coalesce(sum(subtotal), 0) into v from public.purchase_bills where company_id = p_company and status <> 'void' and date between f and t and public.branch_ok(company_id, branch_id);
  when 'collections' then select coalesce(sum(amount), 0) into v from public.payments where company_id = p_company and direction = 'in' and date between f and t and public.branch_ok(company_id, branch_id);
  when 'payments_out' then select coalesce(sum(amount), 0) into v from public.payments where company_id = p_company and direction = 'out' and date between f and t and public.branch_ok(company_id, branch_id);
  when 'receivables' then select coalesce(sum(l.debit - l.credit), 0) into v from public.journal_lines l join public.journal_entries j on j.id = l.entry_id where j.company_id = p_company and l.account_code = '1200';
  when 'payables' then select coalesce(sum(l.credit - l.debit), 0) into v from public.journal_lines l join public.journal_entries j on j.id = l.entry_id where j.company_id = p_company and l.account_code = '2100';
  when 'cash' then select coalesce(sum(l.debit - l.credit), 0) into v from public.journal_lines l join public.journal_entries j on j.id = l.entry_id where j.company_id = p_company and l.account_code in ('1110','1120');
  when 'expenses' then select coalesce(sum(l.debit - l.credit), 0) into v from public.journal_lines l join public.journal_entries j on j.id = l.entry_id where j.company_id = p_company and l.account_code like '5%' and j.date between f and t;
  when 'overdue' then select count(*) into v from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and s.due_date < current_date and s.total > coalesce((select sum(y.amount) from public.payments y where y.invoice_id = s.id), 0) and public.branch_ok(s.company_id, s.branch_id);
  when 'headcount' then select count(*) into v from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= current_date) and public.emp_branch_ok(p_company, e.id);
  when 'new_hires' then select count(*) into v from public.employees e where e.company_id = p_company and e.hire_date between f and t and public.emp_branch_ok(p_company, e.id);
  when 'on_leave_today' then select count(distinct q.employee_id) into v from public.requests q where q.company_id = p_company and q.kind = 'leave' and q.status = 'approved' and current_date between q.from_date and q.to_date and public.emp_branch_ok(p_company, q.employee_id);
  when 'stock_value' then select coalesce(sum(m.value), 0) into v from public.stock_moves m where m.company_id = p_company and (m.warehouse_id is null and public.branch_scope(p_company) is null
    or m.warehouse_id in (select w.id from public.warehouses w where w.company_id = p_company and public.branch_ok(w.company_id, w.branch_id)));   -- one set, not a call per row
  when 'low_stock' then select count(*) into v from public.items i where i.company_id = p_company and i.type = 'stock' and i.active and i.reorder_level > 0 and (public.stock_state(i.id)).qty <= i.reorder_level;
  when 'open_tickets' then select count(*) into v from public.service_tickets where company_id = p_company and status not in ('resolved','closed');
  when 'sales_by_month' then
    select coalesce(jsonb_agg(jsonb_build_object('label', m, 'value', s) order by m), '[]') into r from (
      select to_char(date, 'YYYY-MM') m, sum(subtotal) s from public.sales_invoices
       where company_id = p_company and status <> 'void' and date between f and t and public.branch_ok(company_id, branch_id) group by 1) x;
  when 'top_customers' then
    select coalesce(jsonb_agg(jsonb_build_object('label', n, 'value', s) order by s desc), '[]') into r from (
      select p.name n, sum(i.subtotal) s from public.sales_invoices i join public.parties p on p.id = i.party_id
       where i.company_id = p_company and i.status <> 'void' and i.date between f and t and public.branch_ok(i.company_id, i.branch_id) group by 1 order by 2 desc limit 8) x;
  when 'top_items' then
    select coalesce(jsonb_agg(jsonb_build_object('label', n, 'value', s) order by s desc), '[]') into r from (
      select it.name n, sum(l.amount) s from public.sales_invoice_lines l join public.sales_invoices i on i.id = l.invoice_id join public.items it on it.id = l.item_id
       where i.company_id = p_company and i.status <> 'void' and i.date between f and t and public.branch_ok(i.company_id, i.branch_id) group by 1 order by 2 desc limit 8) x;
  when 'headcount_by_dept' then
    select coalesce(jsonb_agg(jsonb_build_object('label', n, 'value', c) order by c desc), '[]') into r from (
      select coalesce(d.name, '—') n, count(*) c from public.employees e left join public.departments d on d.id = e.department_id
       where e.company_id = p_company and (e.end_date is null or e.end_date >= current_date) and public.emp_branch_ok(p_company, e.id) group by 1) x;
  else raise exception 'مقياس غير معروف: %', p_metric;
  end case;
  return case when r is not null then jsonb_build_object('rows', r) else jsonb_build_object('value', v) end;
end $$;

-- 7. WAD-12 two-step verification (0049/0201) for the people who reach company data outside the member roles: law-firm users, the
--    governance team, board members voting or answering evaluations, and outside auditors. aal_ok() is true for anyone without a verified
--    second factor (unless the company requires one), so nobody without two-step verification is affected. Auditors are matched only to a
--    confirmed e-mail address.
create or replace function public.my_firm_user() returns public.law_firm_users
language sql stable security definer set search_path = public as $$
  select u.* from public.law_firm_users u join public.law_firms f on f.id = u.firm_id where u.user_id = (select auth.uid()) and u.active and f.active and public.aal_ok()
$$;
create or replace function public.gov_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m
   where m.user_id = (select auth.uid()) and public.is_member(m.company_id) and public.tier_ok(m.company_id, 'enterprise')
     and (public.has_role(m.company_id, array['owner','admin']) or (public.aal_ok() and exists(select 1 from public.gov_team t where t.company_id = m.company_id and t.user_id = m.user_id)))
$$;
create or replace function public.gov_vote_cast(p_res uuid, p_vote text, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare mid uuid;
begin
  select m.id into mid from public.gov_members m join public.gov_resolutions r on r.body_id = m.body_id
   where r.id = p_res and m.user_id = (select auth.uid()) and (m.until is null or m.until >= public.riyadh_today()) limit 1;
  if mid is null or not public.aal_ok() then raise exception 'لست عضوا في هذا المجلس أو اللجنة' using errcode = '42501'; end if;
  perform public.gov_vote_member(mid, p_res, p_vote, p_note);
end $$;
create or replace function public.gov_eval_answer(p_eval uuid, p_scores jsonb, p_comment text) returns void
language plpgsql security definer set search_path = public as $$
declare mid uuid;
begin
  select m.id into mid from public.gov_members m join public.gov_evaluations e on e.body_id = m.body_id where e.id = p_eval and m.user_id = (select auth.uid())
     and (m.until is null or m.until >= public.riyadh_today()) and m.role not in ('secretary', 'observer') limit 1;   -- WAD-38: current voting members only
  if mid is null or not public.aal_ok() then raise exception 'لست عضوا في هذا المجلس أو اللجنة' using errcode = '42501'; end if;
  perform public.gov_eval_member(mid, p_eval, p_scores, p_comment);
end $$;
-- 8. WAD-38 board evaluations: only current voting members answer (as for votes); a former member, secretary or observer cannot.
create or replace function public.gov_eval_member(p_member uuid, p_eval uuid, p_scores jsonb, p_comment text) returns void
language plpgsql security definer set search_path = public as $$
declare ev public.gov_evaluations; m public.gov_members; s jsonb;
begin
  select * into ev from public.gov_evaluations where id = p_eval;
  if not found or ev.status <> 'open' then raise exception 'التقييم غير مفتوح'; end if;
  select * into m from public.gov_members where id = p_member and body_id = ev.body_id
     and (until is null or until >= public.riyadh_today()) and role not in ('secretary', 'observer');   -- WAD-38, as voting does
  if not found then raise exception 'لست عضوا في هذا المجلس أو اللجنة' using errcode = '42501'; end if;
  if jsonb_typeof(p_scores) <> 'array' or jsonb_array_length(p_scores) <> jsonb_array_length(ev.questions) then raise exception 'أجب عن كل الأسئلة'; end if;
  for s in select * from jsonb_array_elements(p_scores) loop
    if jsonb_typeof(s) <> 'number' or (s::text)::int not between 1 and 5 then raise exception 'كل إجابة من 1 إلى 5'; end if;
  end loop;
  insert into public.gov_eval_answers(evaluation_id, company_id, member_id, scores, comment) values (ev.id, ev.company_id, m.id, p_scores, nullif(btrim(coalesce(p_comment, '')), ''))
  on conflict (evaluation_id, member_id) do update set scores = excluded.scores, comment = excluded.comment, at = now();
end $$;
create or replace function public.my_audit_access() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'company', c.name, 'auditor', a.auditor, 'from', a.from_date, 'to', a.to_date, 'expires', a.expires_on) order by c.name), '[]')
    from public.audit_access a join public.companies c on c.id = a.company_id
   where a.active and a.expires_on >= public.riyadh_today() and lower(a.email) = lower(coalesce((select auth.jwt()->>'email'), '')) and coalesce((select auth.jwt()->>'email'), '') <> ''
     and exists(select 1 from auth.users u where u.id = (select auth.uid()) and u.email_confirmed_at is not null) and public.aal_ok() $$;
create or replace function public.auditor_read(p_access uuid, p_what text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.audit_access; r jsonb;
begin
  select * into a from public.audit_access where id = p_access and active and expires_on >= public.riyadh_today()
     and lower(email) = lower(coalesce((select auth.jwt()->>'email'), '')) and coalesce((select auth.jwt()->>'email'), '') <> ''
     and exists(select 1 from auth.users u where u.id = (select auth.uid()) and u.email_confirmed_at is not null) and public.aal_ok();
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_what not in ('tb', 'journal', 'sales', 'purchases', 'payments', 'assets') then raise exception 'تقرير غير معروف'; end if;
  insert into public.audit_access_log(company_id, access_id, what) values (a.company_id, a.id, p_what);
  if p_what = 'tb' then
    select coalesce(jsonb_agg(jsonb_build_object('code', x.code, 'name', x.name, 'opening', x.op, 'debit', x.dr, 'credit', x.cr, 'closing', x.op + x.dr - x.cr) order by x.code), '[]') into r from (
      select ac.code, ac.name, coalesce(sum(l.debit - l.credit) filter (where e.date < a.from_date), 0) op,
             coalesce(sum(l.debit) filter (where e.date between a.from_date and a.to_date), 0) dr, coalesce(sum(l.credit) filter (where e.date between a.from_date and a.to_date), 0) cr
        from public.accounts ac left join public.journal_lines l on l.company_id = ac.company_id and l.account_code = ac.code
        left join public.journal_entries e on e.id = l.entry_id and e.date <= a.to_date
       where ac.company_id = a.company_id and not ac.is_header group by ac.code, ac.name) x where x.op <> 0 or x.dr <> 0 or x.cr <> 0;
  elsif p_what = 'journal' then
    select coalesce(jsonb_agg(jsonb_build_object('no', e.no, 'date', e.date, 'memo', e.memo, 'source', e.source, 'account', l.account_code, 'debit', l.debit, 'credit', l.credit) order by e.date, e.no, l.id), '[]') into r
      from (select * from public.journal_lines l0 where l0.company_id = a.company_id and exists(select 1 from public.journal_entries e0 where e0.id = l0.entry_id and e0.date between a.from_date and a.to_date) limit 50000) l
      join public.journal_entries e on e.id = l.entry_id;
  elsif p_what = 'sales' then
    select coalesce(jsonb_agg(jsonb_build_object('no', i.no, 'date', i.date, 'customer', p.name, 'subtotal', i.subtotal, 'vat', i.vat, 'total', i.total, 'status', i.status) order by i.date, i.no), '[]') into r
      from public.sales_invoices i join public.parties p on p.id = i.party_id where i.company_id = a.company_id and i.date between a.from_date and a.to_date;
  elsif p_what = 'purchases' then
    select coalesce(jsonb_agg(jsonb_build_object('no', b.no, 'ref', b.supplier_ref, 'date', b.date, 'supplier', p.name, 'subtotal', b.subtotal, 'vat', b.vat, 'total', b.total, 'status', b.status) order by b.date, b.no), '[]') into r
      from public.purchase_bills b join public.parties p on p.id = b.party_id where b.company_id = a.company_id and b.date between a.from_date and a.to_date;
  elsif p_what = 'payments' then
    select coalesce(jsonb_agg(jsonb_build_object('no', y.no, 'date', y.date, 'direction', y.direction, 'party', p.name, 'amount', y.amount, 'account', y.account_code, 'note', y.note) order by y.date, y.no), '[]') into r
      from public.payments y left join public.parties p on p.id = y.party_id where y.company_id = a.company_id and y.date between a.from_date and a.to_date;
  else
    select coalesce(jsonb_agg(jsonb_build_object('code', f.code, 'name', f.name, 'category', f.category, 'acquired', f.acquire_date, 'cost', f.cost, 'salvage', f.salvage, 'life_months', f.life_months,
      'status', f.status, 'disposed_on', f.disposed_on, 'disposal_amount', f.disposal_amount) order by f.code), '[]') into r
      from public.fixed_assets f where f.company_id = a.company_id and f.acquire_date <= a.to_date;
  end if;
  return jsonb_build_object('company', (select name from public.companies where id = a.company_id), 'from', a.from_date, 'to', a.to_date, 'rows', r);
end $$;
-- 9. WAD-33 salary reviews: a proposal cannot land after the review was approved (it waits for the approval's lock).
create or replace function public.review_propose(p_review uuid, p_emp uuid, p_pct numeric, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.salary_reviews; me uuid; l public.salary_review_lines;
begin
  select * into r from public.salary_reviews where id = p_review for share;   -- waits for an approval in progress, then reads its status
  if not found then raise exception 'المراجعة غير موجودة' using errcode = 'P0002'; end if;
  me := public.my_employee(r.company_id);
  if not (public.has_role(r.company_id, array['owner','admin','hr']) or (me is not null and me <> p_emp and exists(select 1 from public.employees where id = p_emp and manager_id = me))) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'open' then raise exception 'المراجعة مغلقة للاقتراحات' using errcode = '22023'; end if;
  if coalesce(p_pct, -1) < 0 or p_pct > 100 then raise exception 'النسبة بين 0 و100' using errcode = '22023'; end if;
  select * into l from public.salary_review_lines where review_id = p_review and employee_id = p_emp;
  if not found then raise exception 'الموظف ليس في هذه المراجعة' using errcode = 'P0002'; end if;
  update public.salary_review_lines set pct = round(p_pct, 2), new_basic = round(l.cur_basic * (1 + p_pct / 100), 2), reason = nullif(btrim(coalesce(p_reason, '')), ''),
    proposed_by = (select auth.uid()), proposed_at = now() where review_id = p_review and employee_id = p_emp;
end $$;
-- 10. WAD-39 the owner's export approval serves one export only, also when two exports start at the same moment.
create or replace function public.platform_company_export(p_company uuid, p_reason text, p_files boolean default false) returns jsonb
language plpgsql security definer set search_path = public, auth as $$
declare c public.companies; d jsonb; a public.export_requests;
begin
  perform public.platform_need('export');
  perform public.platform_guard();
  select * into c from public.companies where id = p_company;
  if c.id is null then raise exception 'المنشأة غير موجودة'; end if;
  a := public.export_request_live(p_company);
  if a.id is null then raise exception 'لا توجد موافقة سارية من مالك المنشأة: اطلبها أولا، وتصلح لتصدير واحد خلال 48 ساعة'; end if;
  if (select count(*) from public.company_exports_log where by_user = auth.uid() and at > now() - interval '1 hour') >= 5 then
    raise exception 'حاولت التصدير كثيراً — انتظر ساعة ثم أعد المحاولة'; end if;
  update public.export_requests set status = 'used', used_at = now() where id = a.id and status = 'approved';
  if not found then raise exception 'استُخدمت موافقة المالك لتصدير آخر؛ اطلب موافقة جديدة'; end if;   -- one export per approval, even two at once
  insert into public.company_exports_log(company_ref, company_name, by_user, by_email, reason, with_files)
  values (c.id, c.name, auth.uid(), (select email from auth.users where id = auth.uid()),
          a.reason || ' · ' || coalesce(nullif(btrim(coalesce(p_reason, '')), ''), 'وافق المالك') || ' (' || coalesce(a.decided_name, '') || ')', coalesce(p_files, false));
  d := public.company_export_data(p_company, coalesce(p_files, false));
  insert into public.audit_log(company_id, actor, action, entity, entity_id, data)
  values (p_company, auth.uid(), 'export', 'company', p_company::text, jsonb_build_object('files', p_files, 'by', 'waad', 'reason', a.reason, 'approval', a.id, 'tables', d->'n_tables', 'rows', d->'n_rows'));
  perform public.access_add(p_company, auth.uid(), 'فريق وعد', 'export', null, p_company::text, left(a.reason, 150));
  return (d - 'n_tables' - 'n_rows') || jsonb_build_object('company_name', c.name, 'company_code', c.code);
end $$;
-- 11. WAD-34 a contract's signing link after it expires: no contract text unless it was signed, and then only the text that was signed.
create or replace function public.agreement_sign_view(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.agreement_signatures; c public.companies;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then return null; end if;
  select * into s from public.agreement_signatures where token = p_token and side = 'them'; if not found or s.status = 'cancelled' then return null; end if;
  select * into c from public.companies where id = s.company_id;
  -- an expired link that was never signed shows no contract; a signed one shows the text only while it is the text that was signed
  if s.status <> 'signed' and s.expires_at < now() then return jsonb_build_object('company', c.name, 'logo', c.logo, 'expired', true, 'signed', false); end if;
  if s.status = 'signed' and s.text_hash <> public.agreement_hash(s.agreement_id) then
    return jsonb_build_object('company', c.name, 'logo', c.logo, 'hash', s.text_hash, 'name', s.signer_name, 'signed', true, 'signed_at', s.signed_at, 'changed', true); end if;
  return jsonb_build_object('company', c.name, 'logo', c.logo, 'text', public.agreement_text(s.agreement_id), 'hash', s.text_hash, 'name', s.signer_name,
    'signed', s.status = 'signed', 'signed_at', s.signed_at, 'expired', s.expires_at < now(), 'changed', s.status = 'pending' and s.text_hash <> public.agreement_hash(s.agreement_id));
end $$;
notify pgrst, 'reload schema';
