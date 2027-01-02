-- 0421: what the owner's review file found missing on six screens (2 January 2027).

-- ================= 1. an invoice or a supplier bill kept as a draft =================
-- until now an unfinished one lived on the device only (a week, one of each); a draft is no document: no number, no entry, no stock, no VAT
create table if not exists public.doc_drafts (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade, kind text not null check (kind in ('sales', 'purchases')),
  party_id uuid references public.parties(id) on delete set null, total numeric(14,2), note text check (length(note) <= 200), doc jsonb not null check (jsonb_typeof(doc) = 'object' and length(doc::text) <= 300000),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create index if not exists doc_drafts_co on public.doc_drafts(company_id, kind, updated_at desc);
create index if not exists doc_drafts_party_fk on public.doc_drafts(party_id);
alter table public.doc_drafts enable row level security;
revoke all on public.doc_drafts from anon, authenticated;
grant select on public.doc_drafts to authenticated;
-- its writer, and who runs the books of the whole company
drop policy if exists doc_drafts_read on public.doc_drafts;
create policy doc_drafts_read on public.doc_drafts for select using (
  ((kind = 'sales' and company_id in (select public.perm_cos('sales'))) or (kind = 'purchases' and company_id in (select public.perm_cos('purch'))))
  and (created_by = (select auth.uid()) or (company_id in (select public.role_cos(array['owner','admin','finance'])) and company_id in (select public.unscoped_cos()))));
drop policy if exists person_open on public.doc_drafts;
create policy person_open on public.doc_drafts as restrictive for all to authenticated using (company_id is null or ((select public.aal_ok()) and company_id not in (select public.shut_cos())))
  with check (company_id is null or ((select public.aal_ok()) and company_id not in (select public.shut_cos())));
drop trigger if exists a0_ro_guard on public.doc_drafts;
create trigger a0_ro_guard before insert or update or delete on public.doc_drafts for each row execute function public.ro_guard();

create or replace function public.doc_draft_mine(p_id uuid) returns public.doc_drafts language plpgsql security definer set search_path = public as $$
declare x public.doc_drafts;
begin
  select * into x from public.doc_drafts where id = p_id for update;
  if x.id is null then raise exception 'المسودة غير موجودة: ربما رُحّلت أو حُذفت' using errcode = 'P0002'; end if;
  perform public.require_fin(x.company_id, case x.kind when 'sales' then 'sales' else 'purch' end);
  if not (coalesce(x.created_by = (select auth.uid()), false) or (coalesce(public.has_role(x.company_id, array['owner','admin','finance']), false) and public.branch_scope(x.company_id) is null)) then
    raise exception 'المسودة لمن كتبها أو للإدارة المالية' using errcode = '42501'; end if;
  return x;
end $$;
revoke all on function public.doc_draft_mine(uuid) from public, anon, authenticated;

create or replace function public.doc_draft_save(p_company uuid, p_kind text, p_id uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare x public.doc_drafts; v uuid; pty uuid := nullif(p->>'party', '')::uuid; tot numeric := round(nullif(p->>'total', '')::numeric, 2);
begin
  if p_kind is null or p_kind not in ('sales', 'purchases') then raise exception 'نوع المسودة غير معروف' using errcode = '22023'; end if;
  perform public.require_fin(p_company, case p_kind when 'sales' then 'sales' else 'purch' end);
  if jsonb_typeof(p->'doc') is distinct from 'object' or length((p->'doc')::text) > 300000 then raise exception 'المسودة فارغة أو كبيرة جدا'; end if;
  if pty is not null and not exists(select 1 from public.parties where id = pty and company_id = p_company and kind = case p_kind when 'sales' then 'customer' else 'supplier' end) then raise exception 'الطرف غير صالح'; end if;
  if p_id is not null then
    x := public.doc_draft_mine(p_id);
    if x.company_id <> p_company or x.kind <> p_kind then raise exception 'المسودة غير موجودة' using errcode = 'P0002'; end if;
    update public.doc_drafts set party_id = pty, total = tot, note = left(nullif(btrim(p->>'note'), ''), 200), doc = p->'doc', updated_at = now() where id = x.id;
    return x.id;
  end if;
  if (select count(*) from public.doc_drafts where company_id = p_company and created_by = (select auth.uid())) >= 200 then raise exception 'وصلت الحد الأعلى للمسودات: رحّل بعضها أو احذفه'; end if;
  insert into public.doc_drafts(company_id, kind, party_id, total, note, doc) values (p_company, p_kind, pty, tot, left(nullif(btrim(p->>'note'), ''), 200), p->'doc') returning id into v;
  return v;
end $$;
create or replace function public.doc_draft_drop(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare x public.doc_drafts;
begin
  x := public.doc_draft_mine(p_id);
  delete from public.doc_drafts where id = x.id;
end $$;

-- posted from its draft: the draft goes in the same step, so it is never posted twice
create or replace function public.doc_draft_post(p_id uuid, p_doc jsonb, p_tax jsonb default null) returns uuid language plpgsql security definer set search_path = public as $$
declare x public.doc_drafts; v uuid;
begin
  x := public.doc_draft_mine(p_id);
  if x.kind = 'sales' then v := case when p_tax is null then public.post_sales_invoice_sn(x.company_id, p_doc) else public.post_sales_invoice_tax(x.company_id, p_doc, p_tax) end;
  else v := public.post_purchase_bill_wh(x.company_id, p_doc); end if;
  delete from public.doc_drafts where id = x.id;
  return v;
end $$;

-- a manual entry left unfinished: it may be out of balance while it is a draft; sending it for approval, and posting, check it in full as before
create or replace function public.jd_check_part(p_company uuid, p_lines jsonb) returns void language plpgsql stable security definer set search_path = public as $$
declare sc uuid[];
begin
  if jsonb_typeof(p_lines) is distinct from 'array' or jsonb_array_length(p_lines) > 500 then raise exception 'أسطر القيد غير صحيحة'; end if;
  if exists(select 1 from jsonb_array_elements(p_lines) x where nullif(x->>'a', '') is not null and not exists(select 1 from public.accounts a where a.company_id = p_company and a.code = x->>'a' and not a.is_header)) then
    raise exception 'حساب غير موجود أو رئيسي في القيد'; end if;
  if exists(select 1 from jsonb_array_elements(p_lines) x where nullif(x->>'br', '') is not null and not exists(select 1 from public.branches b where b.id = (x->>'br')::uuid and b.company_id = p_company)) then
    raise exception 'الفرع لا يخص هذه المنشأة'; end if;
  sc := case when (select auth.uid()) is null then null else public.branch_scope(p_company) end;
  if sc is not null and exists(select 1 from jsonb_array_elements(p_lines) x where nullif(x->>'br', '') is not null and not coalesce((x->>'br')::uuid = any(sc), false)) then
    raise exception 'اختر لكل سطر فرعا من فروعك' using errcode = '42501'; end if;
end $$;
revoke all on function public.jd_check_part(uuid, jsonb) from public, anon, authenticated;
do $do$ declare d text; a text := 'perform public.jd_check(p_company, p_doc->''lines'');'; begin
  select pg_get_functiondef(p.oid) into strict d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'jd_save';
  if position('jd_check_part' in d) = 0 then
    if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception '0421: jd_save has changed'; end if;
    execute replace(d, a, 'if not p_submit and coalesce((p_doc->>''open'')::boolean, false) and nullif(p_doc->>''recur'', '''') is null then perform public.jd_check_part(p_company, p_doc->''lines''); else ' || a || ' end if;'); end if;
end $do$;
-- who may post entries finishes his own draft and posts it in one step
create or replace function public.jd_post(p_id uuid, p_date date, p_memo text, p_lines jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare j public.journal_drafts; v uuid;
begin
  select * into j from public.journal_drafts where id = p_id for update;
  if j.id is null then raise exception 'المسودة غير موجودة: ربما رُحّلت أو حُذفت' using errcode = 'P0002'; end if;
  perform public.require_fin(j.company_id, 'jepost');
  if not coalesce(j.created_by = (select auth.uid()), false) or j.status <> 'draft' then raise exception 'تُرحّل مسودتك أنت فقط، وغيرها بالاعتماد' using errcode = '42501'; end if;
  perform public.branches_scope_need(array(select (zl->>'br')::uuid from jsonb_array_elements(case when jsonb_typeof(p_lines) = 'array' then p_lines else '[]' end) zl where nullif(zl->>'br', '') is not null));   -- his branches may have changed since he wrote it
  v := public.post_manual_journal(j.company_id, p_date, p_memo, p_lines);
  delete from public.journal_drafts where id = j.id;
  return v;
end $$;

-- ================= 2. what a saved copy holds and the company no longer does =================
-- the owner opens the copy he downloaded; only the ids leave his device. What is brought back comes from the company's own log (trash_restore), never from
-- the file: a file can be changed by hand, and a changed row must not enter the books
create or replace function public.copy_check(p_company uuid, p_table text, p_ids text[]) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare gone text[];
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if public.branch_scope(p_company) is not null then raise exception 'سلة المحذوفات لمن يرى كل الفروع' using errcode = '42501'; end if;
  if coalesce(cardinality(p_ids), 0) > 5000 then raise exception 'خمسة آلاف سجل في المرة على الأكثر'; end if;
  if not coalesce(public.trash_ok_table(p_table), false) then return null; end if;
  -- the company's own rows only: an id of another company says no more than one that never was
  execute format('select coalesce(array_agg(i), ''{}'') from unnest($1) i where not exists(select 1 from public.%I x where x.id::text = i and x.company_id = $2)', p_table) into gone using p_ids, p_company;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', g.i, 'audit', a.id, 'at', a.at, 'by', case when a.id is not null then public.user_label(p_company, a.actor) end)), '[]') from unnest(gone) g(i)
    left join lateral (select l.id, l.at, l.actor from public.audit_log l where l.company_id = p_company and l.entity = p_table and l.entity_id = g.i and l.action = 'delete' and l.actor is not null
      and not exists(select 1 from public.trash_restores r where r.audit_id = l.id) order by l.at desc limit 1) a on true);
end $$;

-- ================= 3. an expected visit is put right =================
create or replace function public.visitor_edit(p_id uuid, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare x public.visitors; desk boolean; host uuid; br uuid; nm text := btrim(coalesce(p->>'name', '')); kd text := coalesce(nullif(p->>'kind', ''), 'business'); fresh boolean;
begin
  select * into x from public.visitors where id = p_id for update;
  if not found or not coalesce(public.visitor_mine(x), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if x.status <> 'expected' then raise exception 'تُعدّل الزيارة قبل وصول الزائر فقط'; end if;
  desk := coalesce(public.visitor_desk(x.company_id), false);
  host := case when desk then nullif(p->>'host', '')::uuid else x.host_id end;
  br := case when p ? 'branch' then nullif(p->>'branch', '')::uuid else x.branch_id end;
  if length(nm) < 3 then raise exception 'اكتب اسم الزائر'; end if;
  if host is distinct from x.host_id and host is not null and not exists(select 1 from public.employees where id = host and company_id = x.company_id) then raise exception 'الموظف المضيف غير موجود' using errcode = 'P0002'; end if;
  if nullif(p->>'id_last4', '') is not null and p->>'id_last4' !~ '^[0-9]{4}$' then raise exception 'آخر 4 أرقام من الهوية فقط' using errcode = '22023'; end if;
  if kd not in ('business','contractor','delivery','other') then raise exception 'نوع الزيارة غير معروف'; end if;
  if br is null then br := (select branch_id from public.employees where id = host); end if;
  if br is distinct from x.branch_id and br is not null and not (exists(select 1 from public.branches where id = br and company_id = x.company_id) and (coalesce(public.branch_ok(x.company_id, br), false) or not desk)) then raise exception 'الفرع غير متاح'; end if;
  -- another person is another visit: what was signed and checked was for the first one
  fresh := nm is distinct from x.name or nullif(p->>'id_last4', '') is distinct from x.id_last4 or nullif(btrim(coalesce(p->>'org', '')), '') is distinct from x.from_org;
  if x.ack_at is not null and (nm is distinct from x.name or nullif(p->>'id_last4', '') is distinct from x.id_last4) then raise exception 'وقّع الزائر الإقرار باسمه: ألغ الزيارة وسجّل زيارة جديدة'; end if;
  update public.visitors set name = nm, phone = nullif(btrim(coalesce(p->>'phone', '')), ''), from_org = nullif(btrim(coalesce(p->>'org', '')), ''), id_last4 = nullif(p->>'id_last4', ''),
    purpose = nullif(btrim(coalesce(p->>'purpose', '')), ''), host_id = host, expected_at = nullif(p->>'expected', '')::timestamp, kind = kd, branch_id = br,
    permit_ok_by = case when fresh or kd <> 'contractor' then null else permit_ok_by end, permit_ok_at = case when fresh or kd <> 'contractor' then null else permit_ok_at end where id = x.id;
end $$;

-- ================= 4. the supplier's file =================
create or replace function public.supplier_360(p_company uuid, p_party uuid) returns jsonb language plpgsql stable security definer set search_path = public set timezone = 'Asia/Riyadh' as $$
declare p public.parties; td date := public.riyadh_today(); y0 date := date_trunc('year', public.riyadh_today())::date; sc uuid[]; r jsonb; s record;
begin
  perform public.require_fin(p_company, 'purch');
  select * into p from public.parties where id = p_party and company_id = p_company and kind = 'supplier';
  if not found then raise exception 'المورد غير موجود' using errcode = 'P0002'; end if;
  sc := public.branch_scope(p_company);
  select x.* into s from public.supplier_scorecard(p_company) x where x.party_id = p_party;
  with b as materialized (select b.id, b.no, b.supplier_ref, b.date, b.due_date, b.total, b.subtotal, b.is_opening, b.order_id, greatest(b.total - public.paid_on(b.id), 0) rem from public.purchase_bills b
      where b.company_id = p_company and b.party_id = p_party and b.status = 'posted' and (sc is null or b.branch_id = any(sc))),
   y as materialized (select y.id, y.no, y.date, y.amount, y.bill_id, y.ref_no, y.void_of from public.payments y where y.company_id = p_company and y.party_id = p_party and y.direction = 'out' and (sc is null or y.branch_id = any(sc))),
   o as materialized (select o.id, o.no, o.date, o.expected_date, o.total, o.status from public.purchase_orders o where o.company_id = p_company and o.party_id = p_party and o.status not in ('cancelled', 'billed', 'closed') and (sc is null or o.branch_id = any(sc)))
  select jsonb_build_object(
    'party', jsonb_build_object('id', p.id, 'name', p.name, 'name_en', p.name_en, 'vat_no', p.vat_no, 'cr_no', p.cr_no, 'phone', p.phone, 'email', p.email, 'city', p.city, 'country', p.country, 'contact', p.contact_name,
      'terms_days', p.terms_days, 'active', p.active, 'status', p.sup_status, 'status_reason', p.sup_status_reason, 'sister', p.group_company_id is not null, 'has_iban', p.iban is not null),
    'balance', case when sc is null then public.party_balance(p_party) end,
    'open', coalesce((select sum(rem) from b), 0), 'overdue', coalesce((select sum(rem) from b where due_date < td), 0),
    'aging', jsonb_build_object('current', coalesce((select sum(rem) from b where due_date >= td), 0), 'd30', coalesce((select sum(rem) from b where due_date < td and due_date >= td - 30), 0),
      'd60', coalesce((select sum(rem) from b where due_date < td - 30 and due_date >= td - 60), 0), 'd90', coalesce((select sum(rem) from b where due_date < td - 60 and due_date >= td - 90), 0),
      'over90', coalesce((select sum(rem) from b where due_date < td - 90), 0)),
    'buy_ytd', coalesce((select sum(subtotal) from b where not is_opening and date >= y0), 0), 'buy_all', coalesce((select sum(subtotal) from b where not is_opening), 0),
    'bills_n', (select count(*) from b where not is_opening), 'last_bill', (select max(date) from b where not is_opening),
    'pay_days', (select round(sum((y.date - b.date) * y.amount) / nullif(sum(y.amount), 0)) from y join b on b.id = y.bill_id where y.void_of is null and not exists(select 1 from y v where v.void_of = y.id)),
    'returns', coalesce((select sum(n.total) from public.credit_notes n join b on b.id = n.doc_id where n.company_id = p_company and n.party_id = p_party and n.kind = 'purchase'), 0),
    'trend', (select jsonb_agg(jsonb_build_object('month', to_char(m, 'YYYY-MM'), 'v', coalesce((select sum(subtotal) from b where not is_opening and date >= m::date and date < (m + interval '1 month')::date), 0)) order by m)
      from generate_series(date_trunc('month', td::timestamp) - interval '11 months', date_trunc('month', td::timestamp), interval '1 month') m),
    'bills', coalesce((select jsonb_agg(to_jsonb(z) order by z.date desc, z.no desc) from (select id, no, supplier_ref, date, due_date, total, rem from b order by date desc, no desc limit 15) z), '[]'),
    'payments', coalesce((select jsonb_agg(to_jsonb(z) order by z.date desc, z.no desc) from (select y.id, y.no, y.date, y.amount, y.ref_no, b.no bill_no from y left join b on b.id = y.bill_id order by y.date desc, y.no desc limit 15) z), '[]'),
    'orders', coalesce((select jsonb_agg(to_jsonb(z) order by z.date desc, z.no desc) from (select * from o order by date desc, no desc limit 15) z), '[]'),
    'orders_late', (select count(*) from o where expected_date < td),
    'agreements', coalesce((select jsonb_agg(jsonb_build_object('no', a.no, 'title', a.title, 'end_date', a.end_date, 'value', a.value) order by a.end_date nulls last) from public.agreements a
      where a.company_id = p_company and a.party_id = p_party and a.direction = 'purchase' and a.status = 'active'), '[]'),
    'cheques', coalesce((select jsonb_agg(jsonb_build_object('no', c.cheque_no, 'bank', c.bank, 'amount', c.amount, 'due_date', c.due_date) order by c.due_date) from public.cheques c
      where c.company_id = p_company and c.party_id = p_party and c.direction = 'out' and c.status = 'open'), '[]'),
    'score', case when s.party_id is not null then jsonb_build_object('ratings', s.ratings, 'overall', s.overall, 'quality', s.quality, 'delivery', s.delivery, 'price', s.price, 'service', s.service, 'orders', s.orders, 'on_time', s.on_time_pct, 'quotes', s.quotes, 'awards', s.awards) end) into r;
  return r;
end $$;

-- ================= 5. how a voucher was paid, and its reference =================
alter table public.payments add column if not exists method text, add column if not exists ref_no text;
do $$ begin
  if not exists(select 1 from pg_constraint where conname = 'payments_method_check') then alter table public.payments add constraint payments_method_check check (method in ('transfer', 'cash', 'card', 'cheque', 'sadad', 'other')); end if;
  if not exists(select 1 from pg_constraint where conname = 'payments_ref_no_check') then alter table public.payments add constraint payments_ref_no_check check (length(ref_no) between 1 and 80); end if;
end $$;
-- neither moves money nor changes an entry: they may be completed later, by whoever records such vouchers
create or replace function public.payment_ref_set(p_ids uuid[], p_method text, p_ref text) returns int language plpgsql security definer set search_path = public as $$
declare x public.payments; n int := 0; r text := nullif(btrim(regexp_replace(coalesce(p_ref, ''), '[[:cntrl:]]+', ' ', 'g')), ''); m text := nullif(p_method, '');
begin
  if m is not null and m not in ('transfer', 'cash', 'card', 'cheque', 'sadad', 'other') then raise exception 'طريقة الدفع غير معروفة' using errcode = '22023'; end if;
  if length(r) > 80 then raise exception 'المرجع 80 حرفا على الأكثر'; end if;
  if coalesce(cardinality(p_ids), 0) > 500 then raise exception 'سندات كثيرة في مرة واحدة'; end if;
  for x in select * from public.payments where id = any(p_ids) order by id for update loop
    if not (public.fin_can(x.company_id, case x.direction when 'in' then 'sales' else 'purch' end) or (x.direction = 'out' and public.fin_can(x.company_id, 'sales') and exists(select 1 from public.parties q where q.id = x.party_id and q.kind = 'customer')))
      or not public.branch_ok(x.company_id, x.branch_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
    update public.payments set method = m, ref_no = r where id = x.id; n := n + 1;
  end loop;
  if n = 0 then raise exception 'السند غير موجود' using errcode = 'P0002'; end if;
  return n;
end $$;
-- the voucher and its reference in one step: both are saved or neither is
create or replace function public.record_payment_ref(p_company uuid, p_doc jsonb, p_method text, p_ref text) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  v := public.record_payment(p_company, p_doc);
  if nullif(p_method, '') is not null or nullif(btrim(p_ref), '') is not null then perform public.payment_ref_set(array[v], p_method, p_ref); end if;
  return v;
end $$;
create or replace function public.payment_allocate_ref(p_company uuid, p_doc jsonb, p_method text, p_ref text) returns jsonb language plpgsql security definer set search_path = public as $$
declare v jsonb;
begin
  v := public.payment_allocate(p_company, p_doc);
  if nullif(p_method, '') is not null or nullif(btrim(p_ref), '') is not null then perform public.payment_ref_set(array(select (x->>'payment')::uuid from jsonb_array_elements(v) x), p_method, p_ref); end if;
  return v;
end $$;

-- ================= 6. the proof of a subscriber's payment (Waad's own admin site) =================
-- kept when the payment is deleted: it then belongs to the deleted payment's record
create table if not exists public.platform_payment_files (
  id uuid primary key default gen_random_uuid(), payment_id uuid not null, for_company uuid, file_name text not null check (length(file_name) between 1 and 200), mime text not null check (mime in ('application/pdf', 'image/jpeg', 'image/png', 'image/webp')),
  data text not null check (length(data) between 20 and 4200000), created_by uuid default auth.uid(), created_at timestamptz not null default now());
create index if not exists platform_payment_files_p on public.platform_payment_files(payment_id);
alter table public.platform_payment_files enable row level security;
revoke all on public.platform_payment_files from anon, authenticated;
drop trigger if exists a0_view_guard on public.platform_payment_files; create trigger a0_view_guard before insert or update or delete on public.platform_payment_files for each row execute function public.view_guard();
drop trigger if exists ab_file_type on public.platform_payment_files; create trigger ab_file_type before insert or update of file_name, mime, data on public.platform_payment_files for each row execute function public.file_type_guard('file_name', 'mime', 'data');

-- p_payment null = the payment this person has just recorded for the company
create or replace function public.platform_payment_file_add(p_payment uuid, p_company uuid, p_name text, p_mime text, p_data text) returns uuid language plpgsql security definer set search_path = public as $$
declare y public.platform_payments; v uuid;
begin
  perform public.platform_need('billing'); perform public.platform_guard();
  if p_payment is not null then select * into y from public.platform_payments where id = p_payment;
  else select * into y from public.platform_payments where company_id = p_company and created_by = (select auth.uid()) and created_at > now() - interval '5 minutes' order by created_at desc limit 1; end if;
  if y.id is null then raise exception 'الدفعة غير موجودة'; end if;
  if coalesce(lower(p_mime), '') !~ '^(application/pdf|image/(jpeg|png|webp))$' then raise exception 'المرفق صورة أو PDF فقط'; end if;
  if nullif(p_data, '') is null then raise exception 'اختر الملف'; end if;
  if length(p_data) > 4200000 then raise exception 'حجم الملف أكبر من 3 ميجابايت'; end if;
  if (select count(*) from public.platform_payment_files where payment_id = y.id) >= 5 then raise exception 'خمسة مرفقات للدفعة على الأكثر'; end if;
  insert into public.platform_payment_files(payment_id, for_company, file_name, mime, data) values (y.id, y.company_id, left(coalesce(nullif(btrim(p_name), ''), 'payment'), 200), lower(p_mime), p_data) returning id into v;
  return v;
end $$;
create or replace function public.platform_payment_files_of(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_need('billing'); perform public.platform_guard();
  return (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'payment', f.payment_id, 'name', f.file_name, 'at', f.created_at) order by f.created_at), '[]') from public.platform_payment_files f where f.for_company = p_company);
end $$;
create or replace function public.platform_payment_file_get(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_need('billing'); perform public.platform_guard();
  return (select jsonb_build_object('name', f.file_name, 'mime', f.mime, 'data', f.data) from public.platform_payment_files f where f.id = p_id);
end $$;
create or replace function public.platform_payment_file_drop(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.platform_need('billing'); perform public.platform_guard();
  delete from public.platform_payment_files where id = p_id;
end $$;

do $$ declare f text; begin
  foreach f in array array['doc_draft_save(uuid, text, uuid, jsonb)', 'doc_draft_drop(uuid)', 'doc_draft_post(uuid, jsonb, jsonb)', 'jd_post(uuid, date, text, jsonb)', 'copy_check(uuid, text, text[])', 'visitor_edit(uuid, jsonb)', 'supplier_360(uuid, uuid)', 'payment_ref_set(uuid[], text, text)',
    'record_payment_ref(uuid, jsonb, text, text)', 'payment_allocate_ref(uuid, jsonb, text, text)', 'platform_payment_file_add(uuid, uuid, text, text, text)', 'platform_payment_files_of(uuid)', 'platform_payment_file_get(uuid)', 'platform_payment_file_drop(uuid)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon'; execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;
notify pgrst, 'reload schema';
