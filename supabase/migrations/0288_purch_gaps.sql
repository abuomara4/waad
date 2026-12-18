-- 0288 — purchasing department review (gaps/ops «المشتريات», all free items):
--  1. supplier bank account (IBAN) change control: a change is held until a second authorised person approves it; payments to the
--     supplier stop meanwhile (and for a company-set number of days after it); the supplier (e-mail on record) and finance (bell) are told;
--     the full history is kept and never deleted
--  2. supplier registration and qualification: a public link (like the RFQ link) where a supplier registers with its documents; review,
--     checklist and approval before dealing; each supplier's private portal (documents, IBAN change request, PO confirmation)
--  3. tenders: technical and financial envelopes (prices sealed in the database until the financial opening), weighted criteria, an
--     evaluation committee that scores, split award of different lines to several suppliers, award minutes
--  4. framework agreements: value cap, quantity and price enforced on every order of that supplier and item in the period, alerts on use
--  5. purchase order change orders with versions (snapshots), re-approval when the value rises
--  6. approval matrix by spend category, cost centre (budget owner) and department, in steps, on top of the amount limit
--  7. employees' self-service catalogue at agreement prices: the approved request becomes purchase orders without an RFQ
--  8. local content and supplier classification (SME, local/foreign, local content %), local spend report (an internal estimate)
--  9. supplier risk and block list (blocked/suspended suppliers cannot get orders or RFQs), document expiry monitoring
-- 10. annual purchasing plan against the budget; several approved requests consolidated into one RFQ
-- 11. lead time, minimum order and pack per item per supplier, preferred supplier, EOQ and the order-by date
-- 12. expediting: promised date per line, supplier confirmation, late and due-soon lines
-- 13. return to supplier document (RTS): out of stock from the QC rejection, supplier RMA number, credit note or replacement
-- 14. spend analysis by category (UNSPSC code optional), negotiated savings and supplier concentration

/* =====================================================================================================================
   0. settings, spend categories, new columns
   ===================================================================================================================== */
create table if not exists public.purch_settings (
  company_id uuid primary key references public.companies(id) on delete cascade,
  qual_required boolean not null default false,          -- a new supplier is «pending» (no orders) until qualified
  iban_hold_days int not null default 0 check (iban_hold_days between 0 and 30),   -- payments wait this long after an approved IBAN change
  catalog_auto_po boolean not null default true,         -- an approved catalogue request becomes purchase orders at once
  pa_alert_pct int not null default 80 check (pa_alert_pct between 1 and 100),
  pa_alert_days int not null default 30 check (pa_alert_days between 0 and 365),
  eoq_order_cost numeric(14,2) check (eoq_order_cost is null or eoq_order_cost >= 0),     -- cost of placing one order (riyals)
  eoq_hold_pct numeric(6,2) not null default 20 check (eoq_hold_pct > 0 and eoq_hold_pct <= 100),   -- yearly holding cost, % of price
  expedite_days int not null default 3 check (expedite_days between 0 and 60),
  doc_alert_days int not null default 30 check (doc_alert_days between 0 and 365),
  risk_late_n int not null default 3 check (risk_late_n between 1 and 50),
  reg_docs text[] not null default array['cr','vat','iban']::text[],
  updated_by uuid, updated_at timestamptz
);
alter table public.purch_settings enable row level security;
create policy purch_settings_read on public.purch_settings for select using (company_id in (select public.perm_cos('purch')));
grant select on public.purch_settings to authenticated;

-- the company's settings, defaults when none were saved (internal)
create or replace function public.purch_cfg(p_company uuid) returns public.purch_settings
language plpgsql stable security definer set search_path = public as $$
declare s public.purch_settings;
begin
  select * into s from public.purch_settings where company_id = p_company;
  if not found then s.company_id := p_company; s.qual_required := false; s.iban_hold_days := 0; s.catalog_auto_po := true; s.pa_alert_pct := 80;
    s.pa_alert_days := 30; s.eoq_hold_pct := 20; s.expedite_days := 3; s.doc_alert_days := 30; s.risk_late_n := 3; s.reg_docs := array['cr','vat','iban']; end if;
  return s;
end $$;
revoke all on function public.purch_cfg(uuid) from public, anon, authenticated;

create or replace function public.purch_settings_set(p_company uuid, p_doc jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare s public.purch_settings := public.purch_cfg(p_company); mgr boolean := public.has_role(p_company, array['owner','admin','finance']);
begin
  if not (mgr or public.fin_can(p_company, 'purch')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  -- the controls themselves (qualification, the payment hold) are the managers' (owner/admin/finance)
  if not mgr and (p_doc ? 'qual_required' or p_doc ? 'iban_hold_days') then raise exception 'هذا الإعداد للمالك أو الإدارة أو المالية' using errcode = '42501'; end if;
  if p_doc ? 'qual_required' then s.qual_required := coalesce((p_doc->>'qual_required')::boolean, false); end if;
  if p_doc ? 'iban_hold_days' then s.iban_hold_days := coalesce(nullif(p_doc->>'iban_hold_days', '')::int, 0); end if;
  if p_doc ? 'catalog_auto_po' then s.catalog_auto_po := coalesce((p_doc->>'catalog_auto_po')::boolean, true); end if;
  if p_doc ? 'pa_alert_pct' then s.pa_alert_pct := coalesce(nullif(p_doc->>'pa_alert_pct', '')::int, 80); end if;
  if p_doc ? 'pa_alert_days' then s.pa_alert_days := coalesce(nullif(p_doc->>'pa_alert_days', '')::int, 30); end if;
  if p_doc ? 'eoq_order_cost' then s.eoq_order_cost := nullif(p_doc->>'eoq_order_cost', '')::numeric; end if;
  if p_doc ? 'eoq_hold_pct' then s.eoq_hold_pct := coalesce(nullif(p_doc->>'eoq_hold_pct', '')::numeric, 20); end if;
  if p_doc ? 'expedite_days' then s.expedite_days := coalesce(nullif(p_doc->>'expedite_days', '')::int, 3); end if;
  if p_doc ? 'doc_alert_days' then s.doc_alert_days := coalesce(nullif(p_doc->>'doc_alert_days', '')::int, 30); end if;
  if p_doc ? 'risk_late_n' then s.risk_late_n := coalesce(nullif(p_doc->>'risk_late_n', '')::int, 3); end if;
  if p_doc ? 'reg_docs' then
    s.reg_docs := coalesce((select array_agg(distinct x) from jsonb_array_elements_text(p_doc->'reg_docs') x
                             where x in ('cr','vat','iban','zakat','gosi','saudization','chamber','iso','lc','other')), '{}');
  end if;
  insert into public.purch_settings values (s.*)
  on conflict (company_id) do update set qual_required = excluded.qual_required, iban_hold_days = excluded.iban_hold_days, catalog_auto_po = excluded.catalog_auto_po,
    pa_alert_pct = excluded.pa_alert_pct, pa_alert_days = excluded.pa_alert_days, eoq_order_cost = excluded.eoq_order_cost, eoq_hold_pct = excluded.eoq_hold_pct,
    expedite_days = excluded.expedite_days, doc_alert_days = excluded.doc_alert_days, risk_late_n = excluded.risk_late_n, reg_docs = excluded.reg_docs,
    updated_by = auth.uid(), updated_at = now();
end $$;
revoke all on function public.purch_settings_set(uuid, jsonb) from public, anon;
grant execute on function public.purch_settings_set(uuid, jsonb) to authenticated;

-- spend categories (optionally with a UNSPSC code) — used by items, suppliers, purchase orders, the approval matrix and the spend analysis
create table if not exists public.spend_categories (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 80),
  name_en text check (name_en is null or length(name_en) <= 80),
  unspsc text check (unspsc is null or unspsc ~ '^[0-9]{2}([0-9]{2}){0,3}$'),
  capex boolean not null default false,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (company_id, name)
);
create index if not exists spend_categories_co on public.spend_categories(company_id);
alter table public.spend_categories enable row level security;
create policy spend_cat_read on public.spend_categories for select using (company_id in (select public.perm_cos('purch')) or company_id in (select public.perm_cos('items'))
  or company_id in (select public.role_cos(array['owner','admin','finance','accountant'])));
create policy spend_cat_write on public.spend_categories for all using (company_id in (select public.perm_cos('purch'))) with check (company_id in (select public.perm_cos('purch')));
grant select, insert, update, delete on public.spend_categories to authenticated;

alter table public.items add column if not exists spend_cat_id uuid references public.spend_categories(id) on delete set null;
alter table public.items add column if not exists catalog boolean not null default false;
create index if not exists items_spend_cat on public.items(spend_cat_id) where spend_cat_id is not null;

-- suppliers: qualification / block status, classification and local content
alter table public.parties add column if not exists sup_status text not null default 'approved';
alter table public.parties drop constraint if exists parties_sup_status_check;
alter table public.parties add constraint parties_sup_status_check check (sup_status in ('pending','approved','suspended','blocked'));
alter table public.parties add column if not exists sup_status_reason text check (sup_status_reason is null or length(sup_status_reason) <= 500);
alter table public.parties add column if not exists sup_status_until date;
alter table public.parties add column if not exists sup_status_at timestamptz;
alter table public.parties add column if not exists sup_status_by uuid;
alter table public.parties add column if not exists size_class text check (size_class is null or size_class in ('micro','small','medium','large'));
alter table public.parties add column if not exists local_content_pct numeric(5,2) check (local_content_pct is null or local_content_pct between 0 and 100);
alter table public.parties add column if not exists lc_cert_expiry date;
alter table public.parties add column if not exists spend_cat_id uuid references public.spend_categories(id) on delete set null;
alter table public.parties add column if not exists bank_name text check (bank_name is null or length(bank_name) <= 120);

-- purchase orders: category, revision, supplier confirmation, the framework agreement it releases from
alter table public.purchase_orders add column if not exists spend_cat_id uuid references public.spend_categories(id) on delete set null;
alter table public.purchase_orders add column if not exists revision int not null default 0;
alter table public.purchase_orders add column if not exists agreement_id uuid references public.purchase_agreements(id) on delete set null;
alter table public.purchase_orders add column if not exists sup_confirmed_at timestamptz;
alter table public.purchase_orders add column if not exists sup_confirm_ref text check (sup_confirm_ref is null or length(sup_confirm_ref) <= 120);
alter table public.purchase_orders add column if not exists sup_confirm_src text check (sup_confirm_src is null or sup_confirm_src in ('staff','portal'));
alter table public.purchase_order_lines add column if not exists promised_date date;
create index if not exists purchase_orders_agreement on public.purchase_orders(agreement_id) where agreement_id is not null;

-- cost centres: the budget owner (approval matrix)
alter table public.cost_centers add column if not exists owner_user uuid references auth.users(id) on delete set null;

/* =====================================================================================================================
   1. supplier files (documents and certificates, from staff or from the supplier's own link)
   ===================================================================================================================== */
create table if not exists public.supplier_applications (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text,
  name text not null check (length(btrim(name)) between 3 and 160),
  name_en text check (name_en is null or length(name_en) <= 160),
  cr_no text check (cr_no is null or cr_no ~ '^[0-9]{10}$'),
  vat_no text check (vat_no is null or vat_no ~ '^3[0-9]{13}3$'),
  country text not null default 'SA' check (country ~ '^[A-Z]{2}$'),
  city text check (city is null or length(city) <= 80),
  address text check (address is null or length(address) <= 300),
  contact_name text check (contact_name is null or length(contact_name) <= 120),
  phone text check (phone is null or length(phone) <= 20),
  email text check (email is null or (email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' and length(email) <= 200)),
  iban text, bank_name text check (bank_name is null or length(bank_name) <= 120),
  activity text check (activity is null or length(activity) <= 500),
  size_class text check (size_class is null or size_class in ('micro','small','medium','large')),
  local_content_pct numeric(5,2) check (local_content_pct is null or local_content_pct between 0 and 100),
  status text not null default 'submitted' check (status in ('submitted','review','approved','rejected')),
  checklist jsonb not null default '{}',
  score int check (score is null or score between 0 and 100),
  review_note text check (review_note is null or length(review_note) <= 1000),
  party_id uuid references public.parties(id) on delete set null,
  decided_by uuid, decided_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists supplier_applications_co on public.supplier_applications(company_id, created_at desc);
alter table public.supplier_applications enable row level security;
create policy sup_app_read on public.supplier_applications for select using (company_id in (select public.perm_cos('purch')));
grant select on public.supplier_applications to authenticated;

create table if not exists public.supplier_files (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  party_id uuid references public.parties(id) on delete cascade,
  application_id uuid references public.supplier_applications(id) on delete cascade,
  quote_id uuid references public.rfq_quotes(id) on delete cascade,
  kind text not null check (kind in ('cr','vat','iban','zakat','gosi','saudization','chamber','iso','lc','tender','other')),
  doc_no text check (doc_no is null or length(doc_no) <= 60),
  expiry date,
  file_name text check (file_name is null or length(file_name) <= 160),
  mime text check (mime is null or length(mime) <= 120),
  data text check (data is null or length(data) <= 7100000),
  size int, path text,
  source text not null default 'staff' check (source in ('staff','portal')),
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  check (party_id is not null or application_id is not null)
);
create index if not exists supplier_files_party on public.supplier_files(party_id) where party_id is not null;
create index if not exists supplier_files_app on public.supplier_files(application_id) where application_id is not null;
create index if not exists supplier_files_quote on public.supplier_files(quote_id) where quote_id is not null;
create index if not exists supplier_files_co on public.supplier_files(company_id);
create index if not exists supplier_files_exp on public.supplier_files(company_id, expiry) where expiry is not null;
create unique index if not exists supplier_files_path on public.supplier_files(path) where path is not null;
create index if not exists supplier_files_to_move on public.supplier_files(id) where data is not null;
alter table public.supplier_files enable row level security;
create policy sup_files_read on public.supplier_files for select using (company_id in (select public.perm_cos('purch')));
create policy sup_files_add on public.supplier_files for insert with check (company_id in (select public.perm_cos('purch')) and source = 'staff'
  and (party_id is null or exists(select 1 from public.parties p where p.id = party_id and p.company_id = supplier_files.company_id and p.kind = 'supplier'))
  and (application_id is null or exists(select 1 from public.supplier_applications a where a.id = application_id and a.company_id = supplier_files.company_id))
  and quote_id is null);
create policy sup_files_del on public.supplier_files for delete using (company_id in (select public.perm_cos('purch')));
create policy sup_files_upd on public.supplier_files for update using (company_id in (select public.perm_cos('purch'))) with check (company_id in (select public.perm_cos('purch')));
grant select, insert, delete on public.supplier_files to authenticated;
grant update (doc_no, expiry) on public.supplier_files to authenticated;

-- the attachment pipeline (0198/0258/0270): Storage move, real size, the company allowance, the bin
drop trigger if exists zz_file_path_guard on public.supplier_files;
create trigger zz_file_path_guard before insert or update of path on public.supplier_files for each row execute function public.file_path_guard();
drop trigger if exists aa_file_size on public.supplier_files;
create trigger aa_file_size before insert or update of data, size, path on public.supplier_files for each row execute function public.file_size_guard();
drop trigger if exists files_quota on public.supplier_files;
create trigger files_quota before insert or update of data on public.supplier_files for each row execute function public.files_quota_guard();
drop trigger if exists file_trash on public.supplier_files;
create trigger file_trash after delete on public.supplier_files for each row when (old.path is not null) execute function public.file_trash_add();

create or replace function public.file_tables() returns text[] language sql immutable as $$
  select array['agreement_files','archive_docs','candidate_files','company_document_files','contract_files','custody_files','document_files',
               'project_docs','purchase_bill_files','request_attachments','supplier_inbox_files','travel_files','vehicle_files','mail_applications','gov_docs','law_firm_files',
               'supplier_files']
$$;
create or replace function public.company_files_bytes(p_company uuid) returns bigint language sql stable security definer set search_path = public as $$
  select coalesce(sum(size), 0)::bigint from (select company_id, size from public.request_attachments union all select company_id, size from public.travel_files union all select company_id, size from public.candidate_files union all select company_id, size from public.contract_files union all select company_id, size from public.document_files union all select company_id, size from public.custody_files union all select company_id, size from public.company_document_files union all select company_id, size from public.vehicle_files union all select company_id, size from public.purchase_bill_files union all select company_id, size from public.supplier_inbox_files union all select company_id, size from public.agreement_files union all select company_id, size from public.archive_docs union all select company_id, size from public.project_docs
    union all select company_id, size from public.gov_docs
    union all select company_id, size from public.law_firm_files
    union all select company_id, size from public.supplier_files
    -- GRC audit evidence (0287) is kept inline as base64 (max 5 MB): count its decoded size
    union all select company_id, length(data)::bigint * 3 / 4 from public.audit_evidence where data is not null
    union all select company_id, size from public.mail_applications where data is not null or path is not null) f where f.company_id = p_company
$$;

-- a file sent through a supplier's link (internal: the portal functions check the link first)
create or replace function public.sup_file_add(p_company uuid, p_party uuid, p_app uuid, p_quote uuid, f jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare id uuid; k text := coalesce(nullif(f->>'kind', ''), 'other'); mm text := lower(coalesce(f->>'mime', ''));
begin
  if k not in ('cr','vat','iban','zakat','gosi','saudization','chamber','iso','lc','tender','other') then raise exception 'نوع المستند غير صالح'; end if;
  if f->>'data' is not null and (length(f->>'data') > 7000000 or mm not in ('application/pdf','image/jpeg','image/png','image/webp')) then
    raise exception 'المستند PDF أو صورة، حتى 5 ميجابايت'; end if;
  if nullif(f->>'expiry', '') is not null and (f->>'expiry')::date < public.riyadh_today() then raise exception 'المستند منتهي الصلاحية'; end if;
  insert into public.supplier_files(company_id, party_id, application_id, quote_id, kind, doc_no, expiry, file_name, mime, data, source, created_by)
  values (p_company, p_party, p_app, p_quote, k, left(nullif(btrim(coalesce(f->>'no', '')), ''), 60), nullif(f->>'expiry', '')::date,
          left(coalesce(nullif(btrim(coalesce(f->>'name', '')), ''), k), 160), nullif(mm, ''), f->>'data', 'portal', null)
  returning supplier_files.id into id;
  return id;
end $$;
revoke all on function public.sup_file_add(uuid, uuid, uuid, uuid, jsonb) from public, anon, authenticated;

-- the link e-mails (0238): the supplier's IBAN notices, the registration result and the supplier's portal link join the kinds already allowed
do $$
declare k text[];
begin
  select coalesce(array_agg(distinct m[1]), '{}') into k from pg_constraint c, regexp_matches(pg_get_constraintdef(c.oid), '''([a-z_]+)''', 'g') m
   where c.conrelid = 'public.mail_outbox'::regclass and c.conname = 'mail_outbox_kind_check';
  k := array(select distinct x from unnest(k || array['supiban','supapp','supportal']) x order by 1);
  alter table public.mail_outbox drop constraint if exists mail_outbox_kind_check;
  execute format('alter table public.mail_outbox add constraint mail_outbox_kind_check check (kind = any (%L::text[]))', k);
end $$;

/* =====================================================================================================================
   2. IBAN change control
   ===================================================================================================================== */
-- ISO 13616 check (mod 97): Saudi IBANs are SA + 22 digits; others 15–34 characters
create or replace function public.iban_valid(p_iban text) returns boolean language plpgsql immutable set search_path = public as $$
declare s text; r int := 0; c text; d text; i int;
begin
  if p_iban is null then return false; end if;
  s := upper(regexp_replace(p_iban, '\s', '', 'g'));
  if s !~ '^[A-Z]{2}[0-9]{2}[A-Z0-9]{11,30}$' then return false; end if;
  if left(s, 2) = 'SA' and s !~ '^SA[0-9]{22}$' then return false; end if;
  s := substr(s, 5) || left(s, 4);
  for i in 1 .. length(s) loop
    c := substr(s, i, 1);
    d := case when c ~ '[A-Z]' then (ascii(c) - 55)::text else c end;
    r := ((r::text || d)::numeric % 97)::int;
  end loop;
  return r = 1;
end $$;
revoke all on function public.iban_valid(text) from public, anon;
grant execute on function public.iban_valid(text) to authenticated;
create or replace function public.iban_mask(p_iban text) returns text language sql immutable set search_path = public as $$
  select case when p_iban is null then null else left(p_iban, 4) || repeat('•', greatest(length(p_iban) - 8, 0)) || right(p_iban, 4) end
$$;
revoke all on function public.iban_mask(text) from public, anon;
grant execute on function public.iban_mask(text) to authenticated;

create table if not exists public.party_iban_changes (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  party_id uuid not null references public.parties(id) on delete cascade,
  old_iban text, new_iban text,
  bank_name text check (bank_name is null or length(bank_name) <= 120),
  reason text check (reason is null or length(reason) <= 500),
  source text not null check (source in ('staff','portal','import','initial','registration')),
  file_id uuid references public.supplier_files(id) on delete set null,
  status text not null check (status in ('pending','approved','rejected','cancelled','initial')),
  requested_by uuid, requested_at timestamptz not null default now(),
  decided_by uuid, decided_at timestamptz,
  decide_note text check (decide_note is null or length(decide_note) <= 500),
  notified_to text
);
create index if not exists party_iban_changes_party on public.party_iban_changes(party_id, requested_at desc);
create index if not exists party_iban_changes_pending on public.party_iban_changes(company_id) where status = 'pending';
create unique index if not exists party_iban_one_pending on public.party_iban_changes(party_id) where status = 'pending';
alter table public.party_iban_changes enable row level security;
create policy iban_changes_read on public.party_iban_changes for select using (company_id in (select public.perm_cos('purch'))
  or company_id in (select public.role_cos(array['owner','admin','finance'])));
grant select on public.party_iban_changes to authenticated;
-- the history is evidence: no one deletes or rewrites it (the decision goes through iban_change_decide)
create or replace function public.iban_history_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if public.purging() then return coalesce(new, old); end if;
  if tg_op = 'DELETE' then raise exception 'سجل تغييرات الحساب البنكي لا يُحذف'; end if;
  if (new.party_id, new.old_iban, new.new_iban, new.source, new.requested_by, new.requested_at) is distinct from (old.party_id, old.old_iban, old.new_iban, old.source, old.requested_by, old.requested_at)
     or old.status <> 'pending' then raise exception 'سجل تغييرات الحساب البنكي لا يُعدَّل'; end if;
  return new;
end $$;
revoke all on function public.iban_history_guard() from public, anon, authenticated;
drop trigger if exists iban_history_guard on public.party_iban_changes;
create trigger iban_history_guard before update or delete on public.party_iban_changes for each row execute function public.iban_history_guard();
drop trigger if exists audit_party_iban_changes on public.party_iban_changes;
create trigger audit_party_iban_changes after insert or update on public.party_iban_changes for each row execute function public.audit_trigger();

-- open a change (internal): cancels a pending one, keeps the current account, tells the supplier at the address on record
create or replace function public.iban_change_open(p_party uuid, p_new text, p_source text, p_reason text, p_bank text, p_file uuid, p_notify text) returns uuid
language plpgsql security definer set search_path = public as $$
declare p public.parties; v text := nullif(upper(regexp_replace(coalesce(p_new, ''), '\s', '', 'g')), ''); cid uuid; em text;
begin
  select * into p from public.parties where id = p_party;
  if not found then raise exception 'المورد غير موجود'; end if;
  if v is not null and not public.iban_valid(v) then raise exception 'الآيبان غير صحيح (تحقق من الأرقام)'; end if;
  if v is not distinct from p.iban then raise exception 'الآيبان الجديد مطابق للحالي'; end if;
  update public.party_iban_changes set status = 'cancelled', decided_at = now(), decide_note = 'استُبدل بطلب أحدث' where party_id = p_party and status = 'pending';
  em := nullif(btrim(coalesce(p_notify, p.email, '')), '');
  insert into public.party_iban_changes(company_id, party_id, old_iban, new_iban, bank_name, reason, source, file_id, status, requested_by, notified_to)
  values (p.company_id, p.id, p.iban, v, left(nullif(btrim(coalesce(p_bank, '')), ''), 120), left(nullif(btrim(coalesce(p_reason, '')), ''), 500), p_source, p_file, 'pending', auth.uid(), em)
  returning id into cid;
  if em is not null then
    insert into public.mail_outbox(company_id, kind, to_email, ref_id, payload)
    values (p.company_id, 'supiban', em, cid, jsonb_build_object('stage', 'requested', 'company', (select name from public.companies where id = p.company_id),
            'supplier', p.name, 'old', public.iban_mask(p.iban), 'new', public.iban_mask(v)));
  end if;
  return cid;
end $$;
revoke all on function public.iban_change_open(uuid, text, text, text, text, uuid, text) from public, anon, authenticated;

-- every edit of a supplier's IBAN (the card, an import, the API) becomes a pending change; the account stays as it was until approved
create or replace function public.parties_iban_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare v text := nullif(upper(regexp_replace(coalesce(new.iban, ''), '\s', '', 'g')), ''); o text := nullif(upper(regexp_replace(coalesce(old.iban, ''), '\s', '', 'g')), '');
begin
  if old.kind <> 'supplier' or v is not distinct from o then return new; end if;
  if coalesce(current_setting('waad.iban_ok', true), '') = new.id::text then new.iban := v; return new; end if;
  perform public.iban_change_open(new.id, v, case when current_setting('waad.import', true) = '1' then 'import' else 'staff' end, null, null, null, old.email);
  new.iban := old.iban;
  return new;
end $$;
revoke all on function public.parties_iban_guard() from public, anon, authenticated;
drop trigger if exists parties_iban_guard on public.parties;
create trigger parties_iban_guard before update of iban on public.parties for each row execute function public.parties_iban_guard();

-- a new supplier: its first account goes in the history; a company that qualifies suppliers starts it «pending»
create or replace function public.parties_sup_new() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.kind <> 'supplier' then return new; end if;
  if tg_op = 'INSERT' and tg_when = 'BEFORE' then
    new.iban := nullif(upper(regexp_replace(coalesce(new.iban, ''), '\s', '', 'g')), '');
    if coalesce(current_setting('waad.sup_app', true), '') <> '1' then
      new.sup_status := case when (public.purch_cfg(new.company_id)).qual_required then 'pending' else 'approved' end; end if;
    return new;
  end if;
  if new.iban is not null then
    insert into public.party_iban_changes(company_id, party_id, old_iban, new_iban, bank_name, source, status, requested_by, decided_by, decided_at)
    values (new.company_id, new.id, null, new.iban, new.bank_name, case when current_setting('waad.sup_app', true) = '1' then 'registration' else 'initial' end, 'initial', auth.uid(), auth.uid(), now());
  end if;
  return null;
end $$;
revoke all on function public.parties_sup_new() from public, anon, authenticated;
drop trigger if exists parties_sup_new on public.parties;
create trigger parties_sup_new before insert on public.parties for each row execute function public.parties_sup_new();
drop trigger if exists parties_sup_new_after on public.parties;
create trigger parties_sup_new_after after insert on public.parties for each row execute function public.parties_sup_new();

-- request a change from the supplier card (with a reason and the bank's letter)
create or replace function public.iban_change_request(p_party uuid, p_iban text, p_reason text, p_bank text default null, p_file uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare p public.parties;
begin
  select * into p from public.parties where id = p_party and kind = 'supplier';
  if not found or not public.fin_can(p.company_id, 'purch') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب التغيير ومصدره (خطاب البنك أو المورد)'; end if;
  if p_file is not null and not exists(select 1 from public.supplier_files where id = p_file and party_id = p.id) then raise exception 'المرفق غير موجود'; end if;
  return public.iban_change_open(p.id, p_iban, 'staff', p_reason, p_bank, p_file, p.email);
end $$;
revoke all on function public.iban_change_request(uuid, text, text, text, uuid) from public, anon;
grant execute on function public.iban_change_request(uuid, text, text, text, uuid) to authenticated;

-- the second person: owner / admin / finance, never the one who asked (the owner alone only when no other manager exists)
create or replace function public.iban_change_decide(p_change uuid, p_ok boolean, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare c public.party_iban_changes; p public.parties; em text;
begin
  select * into c from public.party_iban_changes where id = p_change for update;
  if not found or not public.has_role(c.company_id, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if c.status <> 'pending' then raise exception 'الطلب ليس بانتظار الاعتماد'; end if;
  if c.requested_by = auth.uid() and not (public.has_role(c.company_id, array['owner']) and not exists(
      select 1 from public.members m where m.company_id = c.company_id and m.user_id <> auth.uid() and public.member_live(m.employee_id, m.role)
         and (m.role in ('owner','admin','finance') or m.extra_roles && array['owner','admin','finance']))) then
    raise exception 'لا تعتمد تغييرا طلبته بنفسك؛ يعتمده شخص ثانٍ'; end if;
  if not p_ok and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  select * into p from public.parties where id = c.party_id for update;
  if p_ok then
    perform set_config('waad.iban_ok', p.id::text, true);
    update public.parties set iban = c.new_iban, bank_name = coalesce(c.bank_name, bank_name) where id = p.id;
    perform set_config('waad.iban_ok', '', true);
  end if;
  update public.party_iban_changes set status = case when p_ok then 'approved' else 'rejected' end, decided_by = auth.uid(), decided_at = now(),
    decide_note = nullif(btrim(coalesce(p_note, '')), '') where id = c.id;
  em := coalesce(c.notified_to, p.email);
  if em is not null then
    insert into public.mail_outbox(company_id, kind, to_email, ref_id, payload)
    values (c.company_id, 'supiban', em, c.id, jsonb_build_object('stage', case when p_ok then 'approved' else 'rejected' end,
            'company', (select name from public.companies where id = c.company_id), 'supplier', p.name, 'old', public.iban_mask(c.old_iban), 'new', public.iban_mask(c.new_iban)));
  end if;
end $$;
revoke all on function public.iban_change_decide(uuid, boolean, text) from public, anon;
grant execute on function public.iban_change_decide(uuid, boolean, text) to authenticated;

create or replace function public.iban_change_cancel(p_change uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c public.party_iban_changes;
begin
  select * into c from public.party_iban_changes where id = p_change for update;
  if not found or not (public.fin_can(c.company_id, 'purch') or public.has_role(c.company_id, array['owner','admin','finance'])) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if c.status <> 'pending' then raise exception 'الطلب ليس بانتظار الاعتماد'; end if;
  update public.party_iban_changes set status = 'cancelled', decided_by = auth.uid(), decided_at = now(), decide_note = 'أُلغي الطلب' where id = c.id;
end $$;
revoke all on function public.iban_change_cancel(uuid) from public, anon;
grant execute on function public.iban_change_cancel(uuid) to authenticated;

-- why a supplier cannot be paid now (null = it can)
create or replace function public.party_pay_hold(p_party uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare d int; t timestamptz;
begin
  if exists(select 1 from public.party_iban_changes where party_id = p_party and status = 'pending') then
    return 'تغيير الحساب البنكي للمورد بانتظار الاعتماد، ولا تُصرف له دفعات حتى يُعتمد'; end if;
  select (public.purch_cfg(p.company_id)).iban_hold_days into d from public.parties p where p.id = p_party;
  if coalesce(d, 0) > 0 then
    select max(decided_at) into t from public.party_iban_changes where party_id = p_party and status = 'approved';
    if t is not null and t + make_interval(days => d) > now() then
      return 'تغيّر الحساب البنكي للمورد مؤخرا؛ تُصرف دفعاته بعد ' || to_char((t + make_interval(days => d)) at time zone 'Asia/Riyadh', 'YYYY-MM-DD HH24:MI'); end if;
  end if;
  return null;
end $$;
revoke all on function public.party_pay_hold(uuid) from public, anon, authenticated;

create or replace function public.payments_iban_hold() returns trigger language plpgsql security definer set search_path = public as $$
declare h text; pid uuid;
begin
  if tg_table_name = 'payments' then
    if new.direction <> 'out' or new.party_id is null then return new; end if;
    h := public.party_pay_hold(new.party_id);
    if h is not null then raise exception '%', h; end if;
  else
    for pid in select distinct b.party_id from jsonb_array_elements(coalesce(new.items, '[]')) x join public.purchase_bills b on b.id = (x->>'bill')::uuid loop
      h := public.party_pay_hold(pid);
      if h is not null then raise exception '% — %', h, (select name from public.parties where id = pid); end if;
    end loop;
  end if;
  return new;
end $$;
revoke all on function public.payments_iban_hold() from public, anon, authenticated;
drop trigger if exists payments_iban_hold on public.payments;
create trigger payments_iban_hold before insert on public.payments for each row execute function public.payments_iban_hold();
drop trigger if exists payment_batches_iban_hold on public.payment_batches;
create trigger payment_batches_iban_hold before insert on public.payment_batches for each row execute function public.payments_iban_hold();

/* =====================================================================================================================
   3. supplier status (qualification, suspension, block list) and its log
   ===================================================================================================================== */
create table if not exists public.supplier_status_log (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  party_id uuid not null references public.parties(id) on delete cascade,
  old_status text, new_status text not null, reason text, until date,
  by_user uuid default auth.uid(), at timestamptz not null default now()
);
create index if not exists supplier_status_log_party on public.supplier_status_log(party_id, at desc);
create index if not exists supplier_status_log_co on public.supplier_status_log(company_id);
alter table public.supplier_status_log enable row level security;
create policy sup_status_log_read on public.supplier_status_log for select using (company_id in (select public.perm_cos('purch')));
grant select on public.supplier_status_log to authenticated;

-- status changes only through supplier_status_set (or an approved registration)
create or replace function public.parties_sup_status_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if coalesce(current_setting('waad.sup_status', true), '') = '1' then return new; end if;
  if (new.sup_status, new.sup_status_reason, new.sup_status_until) is distinct from (old.sup_status, old.sup_status_reason, old.sup_status_until) then
    raise exception 'حالة المورد تتغير من «تأهيل الموردين» فقط'; end if;
  return new;
end $$;
revoke all on function public.parties_sup_status_guard() from public, anon, authenticated;
drop trigger if exists parties_sup_status_guard on public.parties;
create trigger parties_sup_status_guard before update of sup_status, sup_status_reason, sup_status_until on public.parties for each row execute function public.parties_sup_status_guard();

create or replace function public.supplier_status_set(p_party uuid, p_status text, p_reason text default null, p_until date default null) returns void
language plpgsql security definer set search_path = public as $$
declare p public.parties; mgr boolean;
begin
  select * into p from public.parties where id = p_party and kind = 'supplier' for update;
  if not found or not public.fin_can(p.company_id, 'purch') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  mgr := public.has_role(p.company_id, array['owner','admin','finance']);
  if p_status not in ('pending','approved','suspended','blocked') then raise exception 'حالة غير صالحة'; end if;
  if p_status in ('suspended','blocked') and length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب الإيقاف أو الحظر'; end if;
  -- lifting a block is the managers' (owner/admin/finance), not the buyer's
  if p.sup_status = 'blocked' and p_status <> 'blocked' and not mgr then raise exception 'رفع الحظر عن مورد للمالك أو الإدارة أو المالية' using errcode = '42501'; end if;
  if p_until is not null and p_until < public.riyadh_today() then raise exception 'تاريخ انتهاء الإيقاف في المستقبل'; end if;
  perform set_config('waad.sup_status', '1', true);
  update public.parties set sup_status = p_status, sup_status_reason = nullif(btrim(coalesce(p_reason, '')), ''), sup_status_until = case when p_status = 'suspended' then p_until end,
    sup_status_at = now(), sup_status_by = auth.uid() where id = p.id;
  perform set_config('waad.sup_status', '', true);
  insert into public.supplier_status_log(company_id, party_id, old_status, new_status, reason, until) values (p.company_id, p.id, p.sup_status, p_status, nullif(btrim(coalesce(p_reason, '')), ''), p_until);
end $$;
revoke all on function public.supplier_status_set(uuid, text, text, date) from public, anon;
grant execute on function public.supplier_status_set(uuid, text, text, date) to authenticated;

-- a supplier that may not get orders now: the reason, else null (a suspension ends by itself on its date)
create or replace function public.sup_block_reason(p_party uuid) returns text
language sql stable security definer set search_path = public as $$
  select case when p.kind <> 'supplier' then null
    when p.sup_status = 'blocked' then 'المورد محظور: ' || coalesce(p.sup_status_reason, '')
    when p.sup_status = 'suspended' and (p.sup_status_until is null or p.sup_status_until >= public.riyadh_today()) then 'المورد موقوف مؤقتا: ' || coalesce(p.sup_status_reason, '')
    when p.sup_status = 'pending' and (public.purch_cfg(p.company_id)).qual_required then 'المورد لم يُؤهَّل بعد؛ اعتمده من «تأهيل الموردين» أولا'
    else null end
  from public.parties p where p.id = p_party
$$;
revoke all on function public.sup_block_reason(uuid) from public, anon, authenticated;

create or replace function public.sup_block_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare r text;
begin
  if tg_table_name = 'purchase_orders' and tg_op = 'UPDATE' and new.party_id is not distinct from old.party_id then return new; end if;
  if tg_table_name = 'rfq_quotes' and tg_op = 'UPDATE' then return new; end if;
  r := public.sup_block_reason(new.party_id);
  if r is not null then raise exception '%', r; end if;
  return new;
end $$;
revoke all on function public.sup_block_guard() from public, anon, authenticated;
drop trigger if exists purchase_orders_sup_block on public.purchase_orders;
create trigger purchase_orders_sup_block before insert or update of party_id on public.purchase_orders for each row execute function public.sup_block_guard();
drop trigger if exists rfq_invites_sup_block on public.rfq_invites;
create trigger rfq_invites_sup_block before insert on public.rfq_invites for each row execute function public.sup_block_guard();
drop trigger if exists rfq_quotes_sup_block on public.rfq_quotes;
create trigger rfq_quotes_sup_block before insert on public.rfq_quotes for each row execute function public.sup_block_guard();

-- the supplier's classification (purchasing): size, local content and its certificate, category, bank name
create or replace function public.supplier_class_set(p_party uuid, p_doc jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare p public.parties; cat uuid := nullif(p_doc->>'spend_cat', '')::uuid;
begin
  select * into p from public.parties where id = p_party and kind = 'supplier';
  if not found or not public.fin_can(p.company_id, 'purch') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if cat is not null and not exists(select 1 from public.spend_categories where id = cat and company_id = p.company_id) then raise exception 'الفئة غير موجودة'; end if;
  update public.parties set size_class = nullif(p_doc->>'size_class', ''), local_content_pct = nullif(p_doc->>'lc_pct', '')::numeric,
    lc_cert_expiry = nullif(p_doc->>'lc_expiry', '')::date, spend_cat_id = cat, bank_name = left(nullif(btrim(coalesce(p_doc->>'bank', '')), ''), 120) where id = p.id;
end $$;
revoke all on function public.supplier_class_set(uuid, jsonb) from public, anon;
grant execute on function public.supplier_class_set(uuid, jsonb) to authenticated;

/* =====================================================================================================================
   4. registration link (public) and the supplier's own portal
   ===================================================================================================================== */
create table if not exists public.supplier_reg_links (
  company_id uuid primary key references public.companies(id) on delete cascade,
  token text not null unique default (replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '')),
  active boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.supplier_reg_links enable row level security;
revoke all on public.supplier_reg_links from public, anon, authenticated;   -- the link is handed out by supplier_reg_link only
create table if not exists public.supplier_portals (
  party_id uuid primary key references public.parties(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  token text not null unique default (replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '')),
  created_at timestamptz not null default now(), seen_at timestamptz
);
create index if not exists supplier_portals_co on public.supplier_portals(company_id);
alter table public.supplier_portals enable row level security;
revoke all on public.supplier_portals from public, anon, authenticated;
create table if not exists public.supplier_portal_hits (ip text not null, at timestamptz not null default now());
create index if not exists supplier_portal_hits_ip on public.supplier_portal_hits(ip, at);
alter table public.supplier_portal_hits enable row level security;
revoke all on public.supplier_portal_hits from public, anon, authenticated;

-- (internal) at most n hits an hour from one address on the public supplier pages
create or replace function public.sup_throttle(p_n int) returns void
language plpgsql security definer set search_path = public as $$
declare hdr text := nullif(current_setting('request.headers', true), ''); v_ip text;
begin
  begin v_ip := nullif(trim(coalesce(hdr::json ->> 'cf-connecting-ip', hdr::json ->> 'x-real-ip', split_part(hdr::json ->> 'x-forwarded-for', ',', 1))), ''); exception when others then v_ip := null; end;
  v_ip := coalesce(v_ip, 'unknown');
  if (select count(*) from public.supplier_portal_hits where ip = v_ip and at > now() - interval '1 hour') >= p_n then raise exception 'طلبات كثيرة من هذا الجهاز، حاول بعد ساعة'; end if;
  delete from public.supplier_portal_hits where at < now() - interval '1 day';
  insert into public.supplier_portal_hits(ip) values (v_ip);
end $$;
revoke all on function public.sup_throttle(int) from public, anon, authenticated;

create or replace function public.supplier_reg_link(p_company uuid, p_new boolean default false, p_active boolean default true) returns text
language plpgsql security definer set search_path = public as $$
declare t text;
begin
  if not public.fin_can(p_company, 'purch') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.supplier_reg_links(company_id) values (p_company) on conflict (company_id) do nothing;
  if p_new then update public.supplier_reg_links set token = (replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '')), created_at = now() where company_id = p_company; end if;
  update public.supplier_reg_links set active = coalesce(p_active, true) where company_id = p_company returning token into t;
  return t;
end $$;
revoke all on function public.supplier_reg_link(uuid, boolean, boolean) from public, anon;
grant execute on function public.supplier_reg_link(uuid, boolean, boolean) to authenticated;

create or replace function public.supplier_reg_view(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare l public.supplier_reg_links; c public.companies;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then raise exception 'الرابط غير صالح'; end if;
  select * into l from public.supplier_reg_links where token = p_token and active;
  if not found or not public.module_on(l.company_id, 'purch') then raise exception 'الرابط غير صالح'; end if;
  select * into c from public.companies where id = l.company_id;
  return jsonb_build_object('company', c.name, 'company_en', c.name_en, 'logo', c.logo, 'docs', to_jsonb((public.purch_cfg(c.id)).reg_docs),
    'cats', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'name_en', name_en) order by name), '[]') from public.spend_categories where company_id = c.id and active));
end $$;
revoke all on function public.supplier_reg_view(text) from public;
grant execute on function public.supplier_reg_view(text) to anon, authenticated;

-- a supplier registers: its data and documents wait for purchasing's review (no account is made)
create or replace function public.supplier_reg_submit(p_token text, p_doc jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare l public.supplier_reg_links; aid uuid; f jsonb; need text[]; have text[]; ib text := nullif(upper(regexp_replace(coalesce(p_doc->>'iban', ''), '\s', '', 'g')), '');
  ph text := regexp_replace(coalesce(p_doc->>'phone', ''), '[\s-]', '', 'g'); cr text := nullif(btrim(coalesce(p_doc->>'cr_no', '')), ''); co text := upper(coalesce(nullif(p_doc->>'country', ''), 'SA'));
  no text;
begin
  perform public.sup_throttle(5);
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then raise exception 'الرابط غير صالح'; end if;
  select * into l from public.supplier_reg_links where token = p_token and active;
  if not found or not public.module_on(l.company_id, 'purch') then raise exception 'الرابط غير صالح'; end if;
  if (select count(*) from public.supplier_applications where company_id = l.company_id and created_at > now() - interval '1 day') >= 100 then raise exception 'طلبات كثيرة الآن، حاول غدا'; end if;
  if length(btrim(coalesce(p_doc->>'name', ''))) < 3 then raise exception 'اكتب اسم المنشأة'; end if;
  if co = 'SA' and (cr is null or cr !~ '^[0-9]{10}$') then raise exception 'السجل التجاري 10 أرقام'; end if;
  if nullif(p_doc->>'vat_no', '') is not null and p_doc->>'vat_no' !~ '^3[0-9]{13}3$' then raise exception 'الرقم الضريبي 15 رقما يبدأ وينتهي بـ 3'; end if;
  if ph !~ '^(05[0-9]{8}|\+?[0-9]{8,15})$' then raise exception 'رقم الجوال غير صحيح'; end if;
  if coalesce(p_doc->>'email', '') !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'البريد الإلكتروني غير صحيح'; end if;
  if ib is not null and not public.iban_valid(ib) then raise exception 'الآيبان غير صحيح (تحقق من الأرقام)'; end if;
  if cr is not null and exists(select 1 from public.supplier_applications where company_id = l.company_id and cr_no = cr and status in ('submitted','review')) then
    raise exception 'وصل طلب بهذا السجل التجاري وهو قيد المراجعة'; end if;
  if jsonb_array_length(coalesce(p_doc->'files', '[]')) > 8 then raise exception 'حتى 8 مستندات'; end if;
  need := (public.purch_cfg(l.company_id)).reg_docs;
  select coalesce(array_agg(distinct x->>'kind'), '{}') into have from jsonb_array_elements(coalesce(p_doc->'files', '[]')) x where x->>'data' is not null;
  if exists(select 1 from unnest(need) k where not (k = any(have)) and not (k = 'vat' and nullif(p_doc->>'vat_no', '') is null) and not (k = 'iban' and ib is null)) then
    raise exception 'أرفق المستندات المطلوبة: %', array_to_string(need, '، '); end if;
  no := public.next_doc_no(l.company_id, 'SREG');
  insert into public.supplier_applications(company_id, no, name, name_en, cr_no, vat_no, country, city, address, contact_name, phone, email, iban, bank_name, activity, size_class, local_content_pct)
  values (l.company_id, no, left(btrim(p_doc->>'name'), 160), left(nullif(btrim(coalesce(p_doc->>'name_en', '')), ''), 160), cr, nullif(p_doc->>'vat_no', ''),
          case when co ~ '^[A-Z]{2}$' then co else 'SA' end, left(nullif(btrim(coalesce(p_doc->>'city', '')), ''), 80), left(nullif(btrim(coalesce(p_doc->>'address', '')), ''), 300),
          left(nullif(btrim(coalesce(p_doc->>'contact', '')), ''), 120), left(ph, 20), lower(btrim(p_doc->>'email')), ib, left(nullif(btrim(coalesce(p_doc->>'bank', '')), ''), 120),
          left(nullif(btrim(coalesce(p_doc->>'activity', '')), ''), 500), nullif(p_doc->>'size_class', ''), nullif(p_doc->>'lc_pct', '')::numeric)
  returning id into aid;
  for f in select * from jsonb_array_elements(coalesce(p_doc->'files', '[]')) loop
    perform public.sup_file_add(l.company_id, null, aid, null, f);
  end loop;
  return no;
end $$;
revoke all on function public.supplier_reg_submit(text, jsonb) from public;
grant execute on function public.supplier_reg_submit(text, jsonb) to anon, authenticated;

-- review: start it, then approve (a supplier card is made, qualified) or reject with a reason; the applicant is e-mailed the result
create or replace function public.supplier_app_decide(p_app uuid, p_decision text, p_note text default null, p_checklist jsonb default null, p_score int default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare a public.supplier_applications; pid uuid;
begin
  select * into a from public.supplier_applications where id = p_app for update;
  if not found or not public.fin_can(a.company_id, 'purch') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if a.status in ('approved','rejected') then raise exception 'بُتّ في الطلب من قبل'; end if;
  if p_decision not in ('review','approved','rejected') then raise exception 'قرار غير صالح'; end if;
  if p_decision = 'rejected' and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  if p_score is not null and p_score not between 0 and 100 then raise exception 'الدرجة من 0 إلى 100'; end if;
  if p_decision = 'approved' then
    if a.cr_no is not null and exists(select 1 from public.parties where company_id = a.company_id and kind = 'supplier' and cr_no = a.cr_no) then
      raise exception 'يوجد مورد بهذا السجل التجاري'; end if;
    perform set_config('waad.sup_app', '1', true);
    insert into public.parties(company_id, kind, name, name_en, cr_no, vat_no, country, city, phone, email, contact_name, iban, bank_name, size_class, local_content_pct, note, sup_status, sup_status_at, sup_status_by)
    values (a.company_id, 'supplier', a.name, a.name_en, a.cr_no, a.vat_no, a.country, a.city, a.phone, a.email, a.contact_name, a.iban, a.bank_name, a.size_class, a.local_content_pct,
            left(concat_ws(' — ', a.activity, a.address), 500), 'approved', now(), auth.uid())
    returning id into pid;
    perform set_config('waad.sup_app', '', true);
    update public.supplier_files set party_id = pid where application_id = a.id;
    insert into public.supplier_status_log(company_id, party_id, old_status, new_status, reason) values (a.company_id, pid, null, 'approved', 'اعتماد طلب التسجيل ' || coalesce(a.no, ''));
  end if;
  update public.supplier_applications set status = p_decision, review_note = coalesce(nullif(btrim(coalesce(p_note, '')), ''), review_note), checklist = coalesce(p_checklist, checklist),
    score = coalesce(p_score, score), party_id = coalesce(pid, party_id), decided_by = case when p_decision <> 'review' then auth.uid() end,
    decided_at = case when p_decision <> 'review' then now() end where id = a.id;
  if p_decision <> 'review' and a.email is not null then
    insert into public.mail_outbox(company_id, kind, to_email, ref_id, payload)
    values (a.company_id, 'supapp', a.email, a.id, jsonb_build_object('decision', p_decision, 'company', (select name from public.companies where id = a.company_id),
            'name', a.name, 'no', a.no, 'note', case when p_decision = 'rejected' then btrim(p_note) end));
  end if;
  return pid;
end $$;
revoke all on function public.supplier_app_decide(uuid, text, text, jsonb, int) from public, anon;
grant execute on function public.supplier_app_decide(uuid, text, text, jsonb, int) to authenticated;

-- the supplier's private link (documents, IBAN change, purchase order confirmations); optionally e-mailed
create or replace function public.supplier_portal_link(p_party uuid, p_new boolean default false, p_mail boolean default false) returns text
language plpgsql security definer set search_path = public as $$
declare p public.parties; t text;
begin
  select * into p from public.parties where id = p_party and kind = 'supplier';
  if not found or not public.fin_can(p.company_id, 'purch') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.supplier_portals(party_id, company_id) values (p.id, p.company_id) on conflict (party_id) do nothing;
  if p_new then update public.supplier_portals set token = (replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '')), created_at = now() where party_id = p.id; end if;
  select token into t from public.supplier_portals where party_id = p.id;
  if p_mail then
    if p.email is null then raise exception 'أضف بريد المورد أولا'; end if;
    insert into public.mail_outbox(company_id, kind, to_email, ref_id, payload)
    values (p.company_id, 'supportal', p.email, p.id, jsonb_build_object('token', t, 'company', (select name from public.companies where id = p.company_id), 'name', p.name));
  end if;
  return t;
end $$;
revoke all on function public.supplier_portal_link(uuid, boolean, boolean) from public, anon;
grant execute on function public.supplier_portal_link(uuid, boolean, boolean) to authenticated;

create or replace function public.sup_portal_party(p_token text) returns public.parties
language plpgsql security definer set search_path = public as $$
declare s public.supplier_portals; p public.parties;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then raise exception 'الرابط غير صالح'; end if;
  select * into s from public.supplier_portals where token = p_token;
  if not found then raise exception 'الرابط غير صالح'; end if;
  select * into p from public.parties where id = s.party_id;
  if not found or p.active = false or p.sup_status = 'blocked' or not public.module_on(p.company_id, 'purch') then raise exception 'الرابط غير صالح'; end if;
  update public.supplier_portals set seen_at = now() where party_id = p.id;
  return p;
end $$;
revoke all on function public.sup_portal_party(text) from public, anon, authenticated;

create or replace function public.supplier_portal_view(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare p public.parties; c public.companies;
begin
  perform public.sup_throttle(120);
  p := public.sup_portal_party(p_token);
  select * into c from public.companies where id = p.company_id;
  return jsonb_build_object('company', c.name, 'company_en', c.name_en, 'logo', c.logo,
    'supplier', jsonb_build_object('name', p.name, 'cr', p.cr_no, 'vat', p.vat_no, 'email', p.email, 'phone', p.phone, 'status', p.sup_status, 'iban', public.iban_mask(p.iban), 'bank', p.bank_name),
    'iban_pending', (select jsonb_build_object('new', public.iban_mask(new_iban), 'at', requested_at) from public.party_iban_changes where party_id = p.id and status = 'pending'),
    'docs', (select coalesce(jsonb_agg(jsonb_build_object('kind', kind, 'no', doc_no, 'expiry', expiry, 'name', file_name, 'at', created_at) order by created_at desc), '[]')
               from public.supplier_files where party_id = p.id and quote_id is null),
    'orders', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'no', o.no, 'date', o.date, 'expected', o.expected_date, 'total', o.total, 'confirmed', o.sup_confirmed_at, 'ref', o.sup_confirm_ref,
                 'revision', o.revision,
                 'lines', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'desc', coalesce(i.name, l.description, l.account_code), 'qty', l.qty, 'received', l.received, 'price', l.unit_price, 'promised', l.promised_date) order by l.id), '[]')
                             from public.purchase_order_lines l left join public.items i on i.id = l.item_id where l.order_id = o.id)) order by o.date desc), '[]')
               from public.purchase_orders o where o.party_id = p.id and o.status = 'open' and o.appr is distinct from 'pending' and o.appr is distinct from 'rejected'));
end $$;
revoke all on function public.supplier_portal_view(text) from public;
grant execute on function public.supplier_portal_view(text) to anon, authenticated;

-- what a supplier does from its link: add a document, ask to change its bank account (held for the company's approval), confirm an order
create or replace function public.supplier_portal_act(p_token text, p_action text, p_doc jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare p public.parties; o public.purchase_orders; fid uuid; l jsonb; cid uuid;
begin
  perform public.sup_throttle(40);
  p := public.sup_portal_party(p_token);
  if p_action = 'doc' then
    if (select count(*) from public.supplier_files where party_id = p.id and source = 'portal' and created_at > now() - interval '1 day') >= 20 then raise exception 'مستندات كثيرة اليوم، حاول غدا'; end if;
    if p_doc->>'data' is null then raise exception 'أرفق الملف'; end if;
    fid := public.sup_file_add(p.company_id, p.id, null, null, p_doc);
    return jsonb_build_object('file', fid);
  elsif p_action = 'iban' then
    if length(btrim(coalesce(p_doc->>'reason', ''))) < 3 then raise exception 'اكتب سبب التغيير'; end if;
    if p_doc->'file' is null or p_doc->'file'->>'data' is null then raise exception 'أرفق شهادة الآيبان أو خطاب البنك باسم المنشأة'; end if;
    fid := public.sup_file_add(p.company_id, p.id, null, null, jsonb_set(p_doc->'file', '{kind}', '"iban"'));
    cid := public.iban_change_open(p.id, p_doc->>'iban', 'portal', p_doc->>'reason', p_doc->>'bank', fid, p.email);
    return jsonb_build_object('change', cid);
  elsif p_action = 'confirm' then
    select * into o from public.purchase_orders where id = nullif(p_doc->>'order', '')::uuid and party_id = p.id and status = 'open' for update;
    if not found then raise exception 'الأمر غير موجود'; end if;
    for l in select * from jsonb_array_elements(coalesce(p_doc->'lines', '[]')) loop
      if nullif(l->>'promised', '') is not null and (l->>'promised')::date < o.date then raise exception 'موعد التوريد بعد تاريخ الأمر'; end if;
      update public.purchase_order_lines set promised_date = nullif(l->>'promised', '')::date where id = (l->>'line')::bigint and order_id = o.id;
    end loop;
    perform set_config('waad.appr', '1', true);   -- the supplier's confirmation is not an edit of the order
    update public.purchase_orders set sup_confirmed_at = now(), sup_confirm_ref = left(nullif(btrim(coalesce(p_doc->>'ref', '')), ''), 120), sup_confirm_src = 'portal' where id = o.id;
    perform set_config('waad.appr', '', true);
    return jsonb_build_object('ok', true);
  end if;
  raise exception 'إجراء غير معروف';
end $$;
revoke all on function public.supplier_portal_act(text, text, jsonb) from public;
grant execute on function public.supplier_portal_act(text, text, jsonb) to anon, authenticated;

/* =====================================================================================================================
   5. tenders: two envelopes, weighted criteria, committee scores, split award, minutes
   ===================================================================================================================== */
alter table public.rfqs add column if not exists mode text not null default 'simple';
alter table public.rfqs drop constraint if exists rfqs_mode_check;
alter table public.rfqs add constraint rfqs_mode_check check (mode in ('simple','tender'));
alter table public.rfqs add column if not exists t_stage text not null default 'open';
alter table public.rfqs drop constraint if exists rfqs_t_stage_check;
alter table public.rfqs add constraint rfqs_t_stage_check check (t_stage in ('open','technical','financial','done'));
alter table public.rfqs add column if not exists tech_weight numeric(5,2) not null default 70 check (tech_weight between 0 and 100);
alter table public.rfqs add column if not exists tech_pass numeric(5,2) not null default 60 check (tech_pass between 0 and 100);
alter table public.rfqs add column if not exists tech_closed_at timestamptz;
alter table public.rfqs add column if not exists fin_opened_at timestamptz;
alter table public.rfqs add column if not exists fin_opened_by uuid;
alter table public.rfq_quotes add column if not exists tech_proposal text check (tech_proposal is null or length(tech_proposal) <= 5000);
alter table public.rfq_quotes add column if not exists tech_score numeric(6,2);
alter table public.rfq_quotes add column if not exists fin_score numeric(6,2);
alter table public.rfq_quotes add column if not exists final_score numeric(6,2);
alter table public.rfq_quotes add column if not exists tech_ok boolean;
alter table public.rfq_quotes add column if not exists sealed boolean not null default false;

create table if not exists public.rfq_criteria (
  id uuid primary key default gen_random_uuid(),
  rfq_id uuid not null references public.rfqs(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 120),
  weight numeric(6,2) not null check (weight > 0 and weight <= 100),
  sort int not null default 0
);
create index if not exists rfq_criteria_rfq on public.rfq_criteria(rfq_id);
create index if not exists rfq_criteria_co on public.rfq_criteria(company_id);
create table if not exists public.rfq_committee (
  rfq_id uuid not null references public.rfqs(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'member' check (role in ('chair','member')),
  primary key (rfq_id, user_id)
);
create index if not exists rfq_committee_user on public.rfq_committee(user_id);
create index if not exists rfq_committee_co on public.rfq_committee(company_id);
create table if not exists public.rfq_tech_scores (
  rfq_id uuid not null references public.rfqs(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  quote_id uuid not null references public.rfq_quotes(id) on delete cascade,
  criterion_id uuid not null references public.rfq_criteria(id) on delete cascade,
  user_id uuid not null,
  score numeric(5,2) not null check (score between 0 and 100),
  note text check (note is null or length(note) <= 500),
  at timestamptz not null default now(),
  primary key (quote_id, criterion_id, user_id)
);
create index if not exists rfq_tech_scores_rfq on public.rfq_tech_scores(rfq_id);
create index if not exists rfq_tech_scores_co on public.rfq_tech_scores(company_id);
-- the financial envelope: prices and totals of a tender's quotes, out of everyone's reach until the opening
create table if not exists public.rfq_sealed (
  quote_id uuid not null references public.rfq_quotes(id) on delete cascade,
  line_id uuid not null references public.rfq_lines(id) on delete cascade,
  unit_price numeric(14,2) not null, vat_rate numeric(5,2) not null,
  primary key (quote_id, line_id)
);
create table if not exists public.rfq_sealed_tot (
  quote_id uuid primary key references public.rfq_quotes(id) on delete cascade,
  subtotal numeric(16,2) not null, vat numeric(16,2) not null, total numeric(16,2) not null
);
create table if not exists public.rfq_awards (
  id bigint generated always as identity primary key,
  rfq_id uuid not null references public.rfqs(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  line_id uuid not null references public.rfq_lines(id) on delete cascade,
  quote_id uuid not null references public.rfq_quotes(id) on delete cascade,
  qty numeric(14,3) not null check (qty > 0),
  unit_price numeric(14,2) not null, vat_rate numeric(5,2) not null,
  avg_quoted numeric(14,2), po_id uuid references public.purchase_orders(id) on delete set null
);
create index if not exists rfq_awards_rfq on public.rfq_awards(rfq_id);
create index if not exists rfq_awards_co on public.rfq_awards(company_id);
create index if not exists rfq_awards_po on public.rfq_awards(po_id);
create table if not exists public.rfq_minutes (
  rfq_id uuid primary key references public.rfqs(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  body jsonb not null, note text check (note is null or length(note) <= 2000),
  made_by uuid, made_at timestamptz not null default now()
);
create index if not exists rfq_minutes_co on public.rfq_minutes(company_id);
-- several approved purchase requests consolidated into one RFQ
create table if not exists public.rfq_requests (
  rfq_id uuid not null references public.rfqs(id) on delete cascade,
  request_id uuid not null references public.requests(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  primary key (rfq_id, request_id)
);
create index if not exists rfq_requests_req on public.rfq_requests(request_id);
create index if not exists rfq_requests_co on public.rfq_requests(company_id);

-- the committee: the rfqs where I sit
create or replace function public.my_tender_ids() returns setof uuid language sql stable security definer set search_path = public as $$
  select rfq_id from public.rfq_committee where user_id = (select auth.uid()) and public.aal_ok()
$$;
revoke all on function public.my_tender_ids() from public, anon;
grant execute on function public.my_tender_ids() to authenticated;
alter table public.rfq_criteria enable row level security;
create policy rfq_criteria_read on public.rfq_criteria for select using (company_id in (select public.perm_cos('purch')) or rfq_id in (select public.my_tender_ids()));
alter table public.rfq_committee enable row level security;
create policy rfq_committee_read on public.rfq_committee for select using (company_id in (select public.perm_cos('purch')) or rfq_id in (select public.my_tender_ids()));
alter table public.rfq_tech_scores enable row level security;
create policy rfq_scores_read on public.rfq_tech_scores for select using (company_id in (select public.perm_cos('purch')) or user_id = (select auth.uid()));
alter table public.rfq_sealed enable row level security;
alter table public.rfq_sealed_tot enable row level security;
revoke all on public.rfq_sealed, public.rfq_sealed_tot from public, anon, authenticated;
alter table public.rfq_awards enable row level security;
create policy rfq_awards_read on public.rfq_awards for select using (company_id in (select public.perm_cos('purch')));
alter table public.rfq_minutes enable row level security;
create policy rfq_minutes_read on public.rfq_minutes for select using (company_id in (select public.perm_cos('purch')) or rfq_id in (select public.my_tender_ids()));
alter table public.rfq_requests enable row level security;
create policy rfq_requests_read on public.rfq_requests for select using (company_id in (select public.perm_cos('purch')));
grant select on public.rfq_criteria, public.rfq_committee, public.rfq_tech_scores, public.rfq_awards, public.rfq_minutes, public.rfq_requests to authenticated;

-- a tender's quote lines go into the sealed envelope (the RFQ functions and the supplier's link stay as they are)
create or replace function public.rfq_seal_lines() returns trigger language plpgsql security definer set search_path = public as $$
declare r public.rfqs;
begin
  select x.* into r from public.rfqs x join public.rfq_quotes q on q.rfq_id = x.id where q.id = new.quote_id;
  if r.mode = 'tender' and r.fin_opened_at is null and coalesce(current_setting('waad.unseal', true), '') <> '1' then
    insert into public.rfq_sealed(quote_id, line_id, unit_price, vat_rate) values (new.quote_id, new.line_id, new.unit_price, new.vat_rate)
    on conflict (quote_id, line_id) do update set unit_price = excluded.unit_price, vat_rate = excluded.vat_rate;
    return null;
  end if;
  return new;
end $$;
revoke all on function public.rfq_seal_lines() from public, anon, authenticated;
drop trigger if exists rfq_seal_lines on public.rfq_quote_lines;
create trigger rfq_seal_lines before insert on public.rfq_quote_lines for each row execute function public.rfq_seal_lines();

create or replace function public.rfq_seal_quotes() returns trigger language plpgsql security definer set search_path = public as $$
declare r public.rfqs;
begin
  select * into r from public.rfqs where id = new.rfq_id;
  if r.mode <> 'tender' or coalesce(current_setting('waad.tender', true), '') = '1' then return new; end if;
  -- after the closing no quote is added or changed
  if r.t_stage <> 'open' then raise exception 'أُغلق استقبال العروض في هذه المناقصة'; end if;
  if tg_op = 'UPDATE' and r.fin_opened_at is null and (new.subtotal, new.vat, new.total) is distinct from (0::numeric, 0::numeric, 0::numeric) then
    insert into public.rfq_sealed_tot(quote_id, subtotal, vat, total) values (new.id, new.subtotal, new.vat, new.total)
    on conflict (quote_id) do update set subtotal = excluded.subtotal, vat = excluded.vat, total = excluded.total;
    new.subtotal := 0; new.vat := 0; new.total := 0; new.sealed := true;
  end if;
  return new;
end $$;
revoke all on function public.rfq_seal_quotes() from public, anon, authenticated;
drop trigger if exists rfq_seal_quotes on public.rfq_quotes;
create trigger rfq_seal_quotes before insert or update on public.rfq_quotes for each row execute function public.rfq_seal_quotes();

-- a tender is awarded through its minutes (split award), not by the one-quote award
create or replace function public.rfq_award_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'awarded' and old.status <> 'awarded' and new.mode = 'tender' and coalesce(current_setting('waad.tender', true), '') <> '1' then
    raise exception 'المناقصة تُرسى من «الترسية ومحضرها» بعد التقييم الفني وفتح المظاريف المالية'; end if;
  if new.mode is distinct from old.mode and exists(select 1 from public.rfq_quotes where rfq_id = new.id) then raise exception 'وصلت عروض؛ لا يتغير نوع الطلب'; end if;
  return new;
end $$;
revoke all on function public.rfq_award_guard() from public, anon, authenticated;
drop trigger if exists rfq_award_guard on public.rfqs;
create trigger rfq_award_guard before update on public.rfqs for each row execute function public.rfq_award_guard();

-- set a tender up: weights, pass mark, criteria (weights total 100) and the committee (company users)
create or replace function public.tender_setup(p_rfq uuid, p_doc jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare r public.rfqs; c jsonb; m jsonb; tw numeric; tp numeric; s numeric; i int := 0; md text := coalesce(nullif(p_doc->>'mode', ''), 'tender');
begin
  select * into r from public.rfqs where id = p_rfq for update;
  if not found or not public.fin_can(r.company_id, 'purch') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'open' or r.t_stage <> 'open' then raise exception 'لا يُعدَّل إعداد المناقصة بعد إغلاق استقبال العروض'; end if;
  if md not in ('simple','tender') then raise exception 'نوع غير صالح'; end if;
  update public.rfqs set mode = md where id = r.id;
  if md = 'simple' then delete from public.rfq_criteria where rfq_id = r.id; delete from public.rfq_committee where rfq_id = r.id; return; end if;
  tw := coalesce(nullif(p_doc->>'tech_weight', '')::numeric, 70); tp := coalesce(nullif(p_doc->>'tech_pass', '')::numeric, 60);
  if tw not between 0 and 100 or tp not between 0 and 100 then raise exception 'الأوزان من 0 إلى 100'; end if;
  if jsonb_array_length(coalesce(p_doc->'criteria', '[]')) = 0 then raise exception 'أضف معيار تقييم فني واحدا على الأقل'; end if;
  select coalesce(sum((x->>'weight')::numeric), 0) into s from jsonb_array_elements(p_doc->'criteria') x;
  if abs(s - 100) > 0.01 then raise exception 'مجموع أوزان المعايير 100%% (الآن %)', s; end if;
  if jsonb_array_length(coalesce(p_doc->'committee', '[]')) = 0 then raise exception 'أضف أعضاء لجنة التقييم'; end if;
  update public.rfqs set tech_weight = tw, tech_pass = tp where id = r.id;
  delete from public.rfq_criteria where rfq_id = r.id;
  for c in select * from jsonb_array_elements(p_doc->'criteria') loop
    i := i + 1;
    insert into public.rfq_criteria(rfq_id, company_id, name, weight, sort) values (r.id, r.company_id, left(btrim(c->>'name'), 120), (c->>'weight')::numeric, i);
  end loop;
  delete from public.rfq_committee where rfq_id = r.id;
  for m in select * from jsonb_array_elements(p_doc->'committee') loop
    if not exists(select 1 from public.members x where x.company_id = r.company_id and x.user_id = (m->>'user')::uuid and public.member_live(x.employee_id, x.role)) then
      raise exception 'عضو اللجنة ليس من مستخدمي المنشأة'; end if;
    insert into public.rfq_committee(rfq_id, company_id, user_id, role) values (r.id, r.company_id, (m->>'user')::uuid, case when m->>'role' = 'chair' then 'chair' else 'member' end)
    on conflict (rfq_id, user_id) do update set role = excluded.role;
  end loop;
  if (select count(*) from public.rfq_committee where rfq_id = r.id and role = 'chair') <> 1 then raise exception 'اختر رئيسا واحدا للجنة'; end if;
end $$;
revoke all on function public.tender_setup(uuid, jsonb) from public, anon;
grant execute on function public.tender_setup(uuid, jsonb) to authenticated;

-- the people who can be chosen for a committee (purchasing sees the company's users)
create or replace function public.tender_people(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.fin_can(p_company, 'purch') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('user', m.user_id, 'name', coalesce(e.full_name, u.email), 'role', m.role) order by coalesce(e.full_name, u.email)), '[]')
    from public.members m left join public.employees e on e.id = m.employee_id left join auth.users u on u.id = m.user_id
    where m.company_id = p_company and public.member_live(m.employee_id, m.role));
end $$;
revoke all on function public.tender_people(uuid) from public, anon;
grant execute on function public.tender_people(uuid) to authenticated;

-- close the receipt of offers: the technical evaluation starts
create or replace function public.tender_close(p_rfq uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r public.rfqs;
begin
  select * into r from public.rfqs where id = p_rfq for update;
  if not found or not public.fin_can(r.company_id, 'purch') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.mode <> 'tender' or r.status <> 'open' or r.t_stage <> 'open' then raise exception 'المناقصة ليست في مرحلة استقبال العروض'; end if;
  if not exists(select 1 from public.rfq_criteria where rfq_id = r.id) or not exists(select 1 from public.rfq_committee where rfq_id = r.id) then raise exception 'أكمل إعداد المناقصة (المعايير واللجنة)'; end if;
  if not exists(select 1 from public.rfq_quotes where rfq_id = r.id) then raise exception 'لم يصل أي عرض'; end if;
  update public.rfqs set t_stage = 'technical' where id = r.id;
end $$;
revoke all on function public.tender_close(uuid) from public, anon;
grant execute on function public.tender_close(uuid) to authenticated;

-- what a committee member sees: the offers' technical side only (never prices before the financial opening)
create or replace function public.tender_sheet(p_rfq uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r public.rfqs; mem text;
begin
  select * into r from public.rfqs where id = p_rfq;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select role into mem from public.rfq_committee where rfq_id = r.id and user_id = auth.uid();
  if mem is null and not public.fin_can(r.company_id, 'purch') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not public.aal_ok() then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('id', r.id, 'no', r.no, 'title', r.title, 'stage', r.t_stage, 'tech_weight', r.tech_weight, 'tech_pass', r.tech_pass, 'my_role', mem, 'status', r.status,
    'lines', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'desc', coalesce(i.name, l.description, l.account_code), 'qty', l.qty) order by l.id), '[]')
                from public.rfq_lines l left join public.items i on i.id = l.item_id where l.rfq_id = r.id),
    'criteria', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'weight', weight) order by sort), '[]') from public.rfq_criteria where rfq_id = r.id),
    'committee', (select coalesce(jsonb_agg(jsonb_build_object('user', c.user_id, 'role', c.role, 'name', coalesce(e.full_name, u.email),
                    'done', (select count(*) from public.rfq_tech_scores s where s.rfq_id = r.id and s.user_id = c.user_id))), '[]')
                  from public.rfq_committee c left join public.members m on m.company_id = r.company_id and m.user_id = c.user_id
                  left join public.employees e on e.id = m.employee_id left join auth.users u on u.id = c.user_id where c.rfq_id = r.id),
    'quotes', (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'supplier', p.name, 'delivery_days', q.delivery_days, 'valid_until', q.valid_until, 'terms', q.terms,
                 'proposal', q.tech_proposal, 'tech_score', q.tech_score, 'tech_ok', q.tech_ok, 'fin_score', q.fin_score, 'final_score', q.final_score,
                 'total', case when r.fin_opened_at is not null and q.tech_ok then q.total end,
                 'files', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'name', f.file_name)), '[]') from public.supplier_files f where f.quote_id = q.id),
                 'mine', (select coalesce(jsonb_object_agg(s.criterion_id, s.score), '{}') from public.rfq_tech_scores s where s.quote_id = q.id and s.user_id = auth.uid())) order by p.name), '[]')
               from public.rfq_quotes q join public.parties p on p.id = q.party_id where q.rfq_id = r.id));
end $$;
revoke all on function public.tender_sheet(uuid) from public, anon;
grant execute on function public.tender_sheet(uuid) to authenticated;

-- a member scores every criterion of one offer (0–100), during the technical stage
create or replace function public.tender_score(p_quote uuid, p_scores jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare q public.rfq_quotes; r public.rfqs; x jsonb;
begin
  select * into q from public.rfq_quotes where id = p_quote;
  select * into r from public.rfqs where id = q.rfq_id for update;
  if not found or not exists(select 1 from public.rfq_committee where rfq_id = r.id and user_id = auth.uid()) or not public.aal_ok() then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.t_stage <> 'technical' then raise exception 'التقييم الفني ليس مفتوحا'; end if;
  if (select count(*) from public.rfq_criteria c where c.rfq_id = r.id and not exists(select 1 from jsonb_array_elements(p_scores) y where y->>'criterion' = c.id::text and nullif(y->>'score', '') is not null)) > 0 then
    raise exception 'قيّم كل المعايير'; end if;
  for x in select * from jsonb_array_elements(p_scores) loop
    if not exists(select 1 from public.rfq_criteria where id = (x->>'criterion')::uuid and rfq_id = r.id) then raise exception 'معيار غير موجود'; end if;
    if (x->>'score')::numeric not between 0 and 100 then raise exception 'الدرجة من 0 إلى 100'; end if;
    insert into public.rfq_tech_scores(rfq_id, company_id, quote_id, criterion_id, user_id, score, note)
    values (r.id, r.company_id, q.id, (x->>'criterion')::uuid, auth.uid(), round((x->>'score')::numeric, 2), left(nullif(btrim(coalesce(x->>'note', '')), ''), 500))
    on conflict (quote_id, criterion_id, user_id) do update set score = excluded.score, note = excluded.note, at = now();
  end loop;
end $$;
revoke all on function public.tender_score(uuid, jsonb) from public, anon;
grant execute on function public.tender_score(uuid, jsonb) to authenticated;

-- the chair (or purchasing) closes the technical evaluation: every member scored every offer; technical score = average of members' weighted scores
create or replace function public.tender_close_tech(p_rfq uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.rfqs; nq int; nc int; nm int; ns int;
begin
  select * into r from public.rfqs where id = p_rfq for update;
  if not found or not (public.fin_can(r.company_id, 'purch') or exists(select 1 from public.rfq_committee where rfq_id = r.id and user_id = auth.uid() and role = 'chair' and public.aal_ok())) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.t_stage <> 'technical' then raise exception 'التقييم الفني ليس مفتوحا'; end if;
  select count(*) into nq from public.rfq_quotes where rfq_id = r.id;
  select count(*) into nc from public.rfq_criteria where rfq_id = r.id;
  select count(*) into nm from public.rfq_committee where rfq_id = r.id;
  select count(*) into ns from public.rfq_tech_scores s where s.rfq_id = r.id and s.user_id in (select user_id from public.rfq_committee where rfq_id = r.id);
  if ns < nq * nc * nm then raise exception 'لم يكمل كل أعضاء اللجنة التقييم (% من %)', ns, nq * nc * nm; end if;
  perform set_config('waad.tender', '1', true);
  update public.rfq_quotes q set tech_score = x.sc, tech_ok = x.sc >= r.tech_pass
    from (select s.quote_id, round(sum(s.score * c.weight) / sum(c.weight), 2) sc from public.rfq_tech_scores s join public.rfq_criteria c on c.id = s.criterion_id
           where s.rfq_id = r.id and s.user_id in (select user_id from public.rfq_committee where rfq_id = r.id) group by s.quote_id) x
   where q.id = x.quote_id and q.rfq_id = r.id;
  perform set_config('waad.tender', '', true);
  update public.rfqs set tech_closed_at = now() where id = r.id;
  return (select jsonb_agg(jsonb_build_object('quote', id, 'tech', tech_score, 'ok', tech_ok)) from public.rfq_quotes where rfq_id = r.id);
end $$;
revoke all on function public.tender_close_tech(uuid) from public, anon;
grant execute on function public.tender_close_tech(uuid) to authenticated;

-- the financial opening (purchasing): only the envelopes of offers that passed; financial score = lowest total / total × 100;
-- final = technical × weight + financial × (100 − weight)
create or replace function public.tender_open_fin(p_rfq uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.rfqs; q record; mn numeric;
begin
  select * into r from public.rfqs where id = p_rfq for update;
  if not found or not public.fin_can(r.company_id, 'purch') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.t_stage <> 'technical' or r.tech_closed_at is null then raise exception 'أغلق التقييم الفني أولا'; end if;
  if not exists(select 1 from public.rfq_quotes where rfq_id = r.id and tech_ok) then raise exception 'لم يجتز أي عرض الحد الأدنى الفني'; end if;
  update public.rfqs set fin_opened_at = now(), fin_opened_by = auth.uid(), t_stage = 'financial' where id = r.id;
  perform set_config('waad.unseal', '1', true); perform set_config('waad.tender', '1', true);
  for q in select x.* from public.rfq_quotes x where x.rfq_id = r.id and x.tech_ok loop
    delete from public.rfq_quote_lines where quote_id = q.id;
    insert into public.rfq_quote_lines(quote_id, line_id, unit_price, vat_rate) select quote_id, line_id, unit_price, vat_rate from public.rfq_sealed where quote_id = q.id;
    update public.rfq_quotes x set subtotal = t.subtotal, vat = t.vat, total = t.total, sealed = false from public.rfq_sealed_tot t where t.quote_id = x.id and x.id = q.id;
  end loop;
  select min(total) into mn from public.rfq_quotes where rfq_id = r.id and tech_ok and total > 0;
  update public.rfq_quotes set fin_score = case when total > 0 then round(mn / total * 100, 2) end,
    final_score = round(coalesce(tech_score, 0) * r.tech_weight / 100 + coalesce(case when total > 0 then mn / total * 100 end, 0) * (100 - r.tech_weight) / 100, 2)
   where rfq_id = r.id and tech_ok;
  perform set_config('waad.unseal', '', true); perform set_config('waad.tender', '', true);
  -- the failed bidders' envelopes stay sealed (returned unopened)
  return (select jsonb_agg(jsonb_build_object('quote', id, 'tech', tech_score, 'fin', fin_score, 'final', final_score, 'total', total) order by final_score desc nulls last) from public.rfq_quotes where rfq_id = r.id);
end $$;
revoke all on function public.tender_open_fin(uuid) from public, anon;
grant execute on function public.tender_open_fin(uuid) to authenticated;

-- award lines to one or several suppliers (simple RFQ while open, tender after the financial opening): one purchase order per supplier,
-- award records with the average quoted price (savings) and the minutes
create or replace function public.rfq_award_split(p_rfq uuid, p_awards jsonb, p_note text default null, p_expected date default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.rfqs; a jsonb; l public.rfq_lines; q public.rfq_quotes; ql public.rfq_quote_lines; qid uuid; po uuid; pos jsonb := '[]'; first_po uuid; qty numeric; avgp numeric;
  req uuid; n int := 0;
begin
  select * into r from public.rfqs where id = p_rfq for update;
  if not found or not public.fin_can(r.company_id, 'purch') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'open' then raise exception 'الطلب ليس مفتوحاً'; end if;
  if r.mode = 'tender' and r.t_stage <> 'financial' then raise exception 'تُرسى المناقصة بعد فتح المظاريف المالية'; end if;
  if jsonb_array_length(coalesce(p_awards, '[]')) = 0 then raise exception 'اختر العرض الفائز لبند واحد على الأقل'; end if;
  if r.mode = 'tender' and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب مبررات الترسية في المحضر'; end if;
  create temp table if not exists _aw(line_id uuid, quote_id uuid, qty numeric, price numeric, vat numeric, avgp numeric) on commit drop;
  delete from _aw where true;
  for a in select * from jsonb_array_elements(p_awards) loop
    select * into l from public.rfq_lines where id = (a->>'line')::uuid and rfq_id = r.id;
    if not found then raise exception 'بند غير موجود'; end if;
    select * into q from public.rfq_quotes where id = (a->>'quote')::uuid and rfq_id = r.id;
    if not found then raise exception 'عرض غير موجود'; end if;
    if r.mode = 'tender' and not coalesce(q.tech_ok, false) then raise exception 'العرض لم يجتز التقييم الفني'; end if;
    select * into ql from public.rfq_quote_lines where quote_id = q.id and line_id = l.id;
    if not found then raise exception 'لا يوجد سعر لهذا البند في العرض'; end if;
    if exists(select 1 from _aw where line_id = l.id) then raise exception 'البند الواحد يُرسى على عرض واحد'; end if;
    qty := coalesce(nullif(a->>'qty', '')::numeric, l.qty);
    if qty <= 0 or qty > l.qty then raise exception 'كمية الترسية بين صفر وكمية البند'; end if;
    select round(avg(x.unit_price), 2) into avgp from public.rfq_quote_lines x join public.rfq_quotes y on y.id = x.quote_id where x.line_id = l.id and y.rfq_id = r.id;
    insert into _aw values (l.id, q.id, qty, ql.unit_price, ql.vat_rate, avgp);
  end loop;
  req := r.request_id;
  for qid in select distinct quote_id from _aw loop
    select * into q from public.rfq_quotes where id = qid;
    po := public.po_save(r.company_id, jsonb_build_object('party', q.party_id, 'date', current_date,
      'expected', coalesce(p_expected, case when q.delivery_days is not null then current_date + q.delivery_days end), 'request', req,
      'note', case when r.mode = 'tender' then 'من المناقصة ' else 'من طلب عروض الأسعار ' end || r.no, 'terms', q.terms,
      'lines', (select jsonb_agg(jsonb_build_object('item', rl.item_id, 'account', rl.account_code, 'desc', rl.description, 'qty', w.qty, 'price', w.price, 'vat', w.vat) order by rl.id)
                  from _aw w join public.rfq_lines rl on rl.id = w.line_id where w.quote_id = qid)));
    req := null;   -- a request is linked to one order only
    insert into public.rfq_awards(rfq_id, company_id, line_id, quote_id, qty, unit_price, vat_rate, avg_quoted, po_id)
    select r.id, r.company_id, w.line_id, w.quote_id, w.qty, w.price, w.vat, w.avgp, po from _aw w where w.quote_id = qid;
    pos := pos || jsonb_build_array(jsonb_build_object('po', po, 'no', (select no from public.purchase_orders where id = po), 'supplier', (select name from public.parties where id = q.party_id)));
    first_po := coalesce(first_po, po); n := n + 1;
  end loop;
  perform set_config('waad.tender', '1', true);
  update public.rfqs set status = 'awarded', t_stage = case when mode = 'tender' then 'done' else t_stage end, po_id = first_po,
    awarded_quote = case when n = 1 then (select quote_id from _aw limit 1) end where id = r.id;
  perform set_config('waad.tender', '', true);
  insert into public.rfq_minutes(rfq_id, company_id, body, note, made_by)
  values (r.id, r.company_id, jsonb_build_object('no', r.no, 'title', r.title, 'mode', r.mode, 'date', public.riyadh_today(), 'tech_weight', r.tech_weight, 'tech_pass', r.tech_pass,
      'criteria', (select coalesce(jsonb_agg(jsonb_build_object('name', name, 'weight', weight) order by sort), '[]') from public.rfq_criteria where rfq_id = r.id),
      'committee', (select coalesce(jsonb_agg(jsonb_build_object('name', coalesce(e.full_name, u.email), 'role', c.role)), '[]') from public.rfq_committee c
                      left join public.members m on m.company_id = r.company_id and m.user_id = c.user_id left join public.employees e on e.id = m.employee_id left join auth.users u on u.id = c.user_id where c.rfq_id = r.id),
      'quotes', (select coalesce(jsonb_agg(jsonb_build_object('supplier', p.name, 'total', case when x.sealed then null else x.total end, 'tech', x.tech_score, 'tech_ok', x.tech_ok, 'fin', x.fin_score, 'final', x.final_score, 'delivery_days', x.delivery_days)
                   order by x.final_score desc nulls last, x.total), '[]') from public.rfq_quotes x join public.parties p on p.id = x.party_id where x.rfq_id = r.id),
      'awards', (select jsonb_agg(jsonb_build_object('line', coalesce(i.name, rl.description, rl.account_code), 'qty', w.qty, 'price', w.price, 'avg', w.avgp,
                   'supplier', (select p.name from public.rfq_quotes y join public.parties p on p.id = y.party_id where y.id = w.quote_id))) from _aw w join public.rfq_lines rl on rl.id = w.line_id left join public.items i on i.id = rl.item_id),
      'orders', pos), nullif(btrim(coalesce(p_note, '')), ''), auth.uid())
  on conflict (rfq_id) do update set body = excluded.body, note = excluded.note, made_by = excluded.made_by, made_at = now();
  return pos;
end $$;
revoke all on function public.rfq_award_split(uuid, jsonb, text, date) from public, anon;
grant execute on function public.rfq_award_split(uuid, jsonb, text, date) to authenticated;

-- the one-quote award (0052): a tender is awarded through its minutes
create or replace function public.rfq_award(p_quote uuid, p_expected date default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare q public.rfq_quotes; r public.rfqs; po uuid;
begin
  select * into q from public.rfq_quotes where id = p_quote;
  if not found then raise exception 'العرض غير موجود'; end if;
  select * into r from public.rfqs where id = q.rfq_id for update;
  perform public.require_fin(r.company_id, 'purch');
  if r.status <> 'open' then raise exception 'الطلب ليس مفتوحاً'; end if;
  if r.mode = 'tender' then raise exception 'المناقصة تُرسى من «الترسية ومحضرها» بعد التقييم الفني وفتح المظاريف المالية'; end if;
  po := public.po_save(r.company_id, jsonb_build_object('party', q.party_id, 'date', current_date,
    'expected', coalesce(p_expected, case when q.delivery_days is not null then current_date + q.delivery_days end),
    'request', r.request_id, 'note', 'من طلب عروض الأسعار ' || r.no, 'terms', q.terms,
    'lines', (select jsonb_agg(jsonb_build_object('item', l.item_id, 'account', l.account_code, 'desc', l.description, 'qty', l.qty,
                                                'price', ql.unit_price, 'vat', ql.vat_rate) order by l.id)
                from public.rfq_lines l join public.rfq_quote_lines ql on ql.line_id = l.id and ql.quote_id = q.id)));
  update public.rfqs set status = 'awarded', awarded_quote = q.id, po_id = po where id = r.id;
  insert into public.rfq_awards(rfq_id, company_id, line_id, quote_id, qty, unit_price, vat_rate, avg_quoted, po_id)
  select r.id, r.company_id, l.id, q.id, l.qty, ql.unit_price, ql.vat_rate,
         (select round(avg(x.unit_price), 2) from public.rfq_quote_lines x join public.rfq_quotes y on y.id = x.quote_id where x.line_id = l.id and y.rfq_id = r.id), po
    from public.rfq_lines l join public.rfq_quote_lines ql on ql.line_id = l.id and ql.quote_id = q.id where l.rfq_id = r.id;
  return po;
end $$;
revoke all on function public.rfq_award(uuid, date) from public, anon;
grant execute on function public.rfq_award(uuid, date) to authenticated;

-- the supplier's technical proposal (text and files) through its RFQ link
create or replace function public.rfq_portal_tech(p_token text, p_doc jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare v public.rfq_invites; r public.rfqs; q public.rfq_quotes; f jsonb;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then raise exception 'الرابط غير صالح'; end if;
  select * into v from public.rfq_invites where token = p_token;
  if not found then raise exception 'الرابط غير صالح'; end if;
  select * into r from public.rfqs where id = v.rfq_id;
  if r.mode <> 'tender' then raise exception 'هذا الطلب ليس مناقصة'; end if;
  if r.status <> 'open' or r.t_stage <> 'open' or (r.reply_by is not null and r.reply_by < public.riyadh_today()) then raise exception 'انتهى موعد الرد على هذا الطلب'; end if;
  select * into q from public.rfq_quotes where rfq_id = r.id and party_id = v.party_id;
  if not found then raise exception 'أرسل العرض المالي أولا ثم العرض الفني'; end if;
  if jsonb_array_length(coalesce(p_doc->'files', '[]')) > 5 then raise exception 'حتى 5 ملفات'; end if;
  if (select count(*) from public.supplier_files where quote_id = q.id) + jsonb_array_length(coalesce(p_doc->'files', '[]')) > 10 then raise exception 'حتى 10 ملفات للعرض'; end if;
  update public.rfq_quotes set tech_proposal = left(nullif(btrim(coalesce(p_doc->>'proposal', '')), ''), 5000) where id = q.id;
  for f in select * from jsonb_array_elements(coalesce(p_doc->'files', '[]')) loop
    insert into public.supplier_files(company_id, party_id, quote_id, kind, file_name, mime, data, source, created_by)
    select r.company_id, v.party_id, q.id, 'tender', left(coalesce(nullif(btrim(coalesce(f->>'name', '')), ''), 'proposal'), 160), lower(f->>'mime'), f->>'data', 'portal', null
     where f->>'data' is not null and length(f->>'data') <= 7000000 and lower(coalesce(f->>'mime', '')) in ('application/pdf','image/jpeg','image/png','image/webp');
  end loop;
end $$;
revoke all on function public.rfq_portal_tech(text, jsonb) from public;
grant execute on function public.rfq_portal_tech(text, jsonb) to anon, authenticated;

-- the RFQ link page (0180), now also for tenders: the supplier sees its own sealed prices and its technical proposal
create or replace function public.rfq_portal_view(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v public.rfq_invites; r public.rfqs; c public.companies; q public.rfq_quotes;
begin
  if p_token !~ '^[0-9a-f]{64}$' then raise exception 'الرابط غير صالح'; end if;
  select * into v from public.rfq_invites where token = p_token;
  if not found then raise exception 'الرابط غير صالح'; end if;
  select * into r from public.rfqs where id = v.rfq_id;
  select * into c from public.companies where id = v.company_id;
  update public.rfq_invites set viewed_at = coalesce(viewed_at, now()) where id = v.id;
  select * into q from public.rfq_quotes where rfq_id = r.id and party_id = v.party_id;
  return jsonb_build_object('company', c.name, 'company_en', c.name_en, 'logo', c.logo, 'no', r.no, 'title', r.title, 'date', r.date, 'reply_by', r.reply_by, 'note', r.note,
    'open', r.status = 'open' and r.t_stage = 'open' and (r.reply_by is null or r.reply_by >= public.riyadh_today()), 'status', r.status, 'tender', r.mode = 'tender',
    'criteria', case when r.mode = 'tender' then (select coalesce(jsonb_agg(jsonb_build_object('name', name, 'weight', weight) order by sort), '[]') from public.rfq_criteria where rfq_id = r.id) end,
    'supplier', (select name from public.parties where id = v.party_id), 'answered_at', v.answered_at,
    'lines', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'desc', coalesce(i.name, l.description, ''), 'code', i.code, 'unit', i.unit, 'qty', l.qty,
        'price', coalesce(ql.unit_price, sl.unit_price), 'vat', coalesce(ql.vat_rate, sl.vat_rate)) order by l.id), '[]')
      from public.rfq_lines l left join public.items i on i.id = l.item_id left join public.rfq_quote_lines ql on ql.line_id = l.id and ql.quote_id = q.id
      left join public.rfq_sealed sl on sl.line_id = l.id and sl.quote_id = q.id where l.rfq_id = r.id),
    'quote', case when q.id is null then null else jsonb_build_object('delivery_days', q.delivery_days, 'valid_until', q.valid_until, 'terms', q.terms, 'note', q.note,
      'total', coalesce((select total from public.rfq_sealed_tot where quote_id = q.id), q.total), 'proposal', q.tech_proposal,
      'files', (select count(*) from public.supplier_files where quote_id = q.id)) end);
end $$;
revoke all on function public.rfq_portal_view(text) from public;
grant execute on function public.rfq_portal_view(text) to anon, authenticated;

-- consolidate several approved purchase requests (any departments) into one RFQ: lines of the same item or account are added up
create or replace function public.rfq_from_requests(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare rid uuid; rq uuid; lines jsonb;
begin
  perform public.require_fin(p_company, 'purch');
  if jsonb_array_length(coalesce(p_doc->'requests', '[]')) < 1 then raise exception 'اختر طلبات الشراء'; end if;
  for rq in select (x #>> '{}')::uuid from jsonb_array_elements(p_doc->'requests') x loop
    if not exists(select 1 from public.requests where id = rq and company_id = p_company and kind = 'purchase' and status = 'approved') then raise exception 'طلب الشراء غير معتمد'; end if;
    if exists(select 1 from public.purchase_orders where request_id = rq and status <> 'cancelled') then raise exception 'صدر أمر شراء لأحد الطلبات'; end if;
    if exists(select 1 from public.rfq_requests x join public.rfqs r on r.id = x.rfq_id where x.request_id = rq and r.status <> 'cancelled') then raise exception 'أحد الطلبات في طلب عروض آخر'; end if;
  end loop;
  -- same item / account (and description for accounts) added up
  select jsonb_agg(jsonb_build_object('item', it, 'account', acc, 'desc', d, 'qty', q)) into lines from (
    select nullif(x->>'item', '') it, nullif(x->>'account', '') acc, case when nullif(x->>'item', '') is null then nullif(btrim(x->>'desc'), '') end d, sum((x->>'qty')::numeric) q
      from jsonb_array_elements(coalesce(p_doc->'lines', '[]')) x group by 1, 2, 3) s;
  rid := public.rfq_save(p_company, jsonb_build_object('title', p_doc->>'title', 'reply_by', p_doc->>'reply_by', 'note', p_doc->>'note', 'lines', coalesce(lines, '[]')));
  insert into public.rfq_requests(rfq_id, request_id, company_id) select rid, (x #>> '{}')::uuid, p_company from jsonb_array_elements(p_doc->'requests') x on conflict do nothing;
  return rid;
end $$;
revoke all on function public.rfq_from_requests(uuid, jsonb) from public, anon;
grant execute on function public.rfq_from_requests(uuid, jsonb) to authenticated;

/* =====================================================================================================================
   6. framework agreements: value cap, quantity and price enforced, alerts
   ===================================================================================================================== */
alter table public.purchase_agreements add column if not exists max_value numeric(16,2) check (max_value is null or max_value > 0);
alter table public.purchase_agreements add column if not exists enforce boolean not null default true;
alter table public.purchase_agreements add column if not exists alert_pct int check (alert_pct is null or alert_pct between 1 and 100);

-- the live agreement of a supplier for an item on a date (internal)
create or replace function public.pa_live(p_party uuid, p_item uuid, p_date date) returns table(agreement_id uuid, price numeric, qty numeric, max_value numeric, enforce boolean, start_date date, end_date date)
language sql stable security definer set search_path = public as $$
  select a.id, l.price, l.qty, a.max_value, a.enforce, a.start_date, a.end_date from public.purchase_agreements a join public.purchase_agreement_lines l on l.agreement_id = a.id
   where a.party_id = p_party and l.item_id = p_item and a.status = 'active' and p_date between a.start_date and a.end_date order by a.end_date limit 1
$$;
revoke all on function public.pa_live(uuid, uuid, date) from public, anon, authenticated;

-- every order line of an agreement's supplier and item in its period: never above the agreed price, the agreed quantity or the agreement's value
create or replace function public.po_lines_pa_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare o public.purchase_orders; a record; used numeric; usedv numeric; nm text;
begin
  if new.item_id is null then return new; end if;
  select * into o from public.purchase_orders where id = new.order_id;
  select * into a from public.pa_live(o.party_id, new.item_id, o.date);
  if a.agreement_id is null or not a.enforce then return new; end if;
  select name into nm from public.items where id = new.item_id;
  if new.unit_price > a.price + 0.005 then raise exception 'سعر «%» أعلى من سعر الاتفاقية الإطارية (%)', nm, a.price; end if;
  if a.qty is not null then
    select coalesce(sum(l.qty), 0) into used from public.purchase_order_lines l join public.purchase_orders x on x.id = l.order_id
     where x.party_id = o.party_id and x.company_id = o.company_id and x.status <> 'cancelled' and l.item_id = new.item_id and x.date between a.start_date and a.end_date
       and l.id is distinct from new.id;
    if used + new.qty > a.qty + 0.0005 then raise exception 'تجاوز الكمية المتفق عليها من «%» في الاتفاقية الإطارية (المتبقي %)', nm, greatest(a.qty - used, 0); end if;
  end if;
  if a.max_value is not null then
    select coalesce(sum(l.amount), 0) into usedv from public.purchase_order_lines l join public.purchase_orders x on x.id = l.order_id
     where x.party_id = o.party_id and x.company_id = o.company_id and x.status <> 'cancelled' and x.date between a.start_date and a.end_date and l.id is distinct from new.id
       and l.item_id in (select item_id from public.purchase_agreement_lines where agreement_id = a.agreement_id);
    if usedv + new.amount > a.max_value + 0.005 then raise exception 'تجاوز قيمة الاتفاقية الإطارية (المتبقي %)', greatest(a.max_value - usedv, 0); end if;
  end if;
  return new;
end $$;
revoke all on function public.po_lines_pa_guard() from public, anon, authenticated;
drop trigger if exists po_lines_pa_guard on public.purchase_order_lines;
create trigger po_lines_pa_guard before insert or update of qty, unit_price, item_id on public.purchase_order_lines for each row execute function public.po_lines_pa_guard();

-- agreements with what was ordered (quantity and value), and how much is used (0187 + 0288)
create or replace function public.pa_status(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.purch_settings := public.purch_cfg(p_company);
begin
  if not public.fin_can(p_company, 'purch') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(z order by z->>'end' desc) from (
    select jsonb_build_object('agreement', a.id, 'no', a.no, 'title', a.title, 'party', a.party_id, 'start', a.start_date, 'end', a.end_date, 'status', a.status,
      'live', a.status = 'active' and public.riyadh_today() between a.start_date and a.end_date, 'max_value', a.max_value, 'enforce', a.enforce,
      'alert_pct', coalesce(a.alert_pct, s.pa_alert_pct), 'days_left', a.end_date - public.riyadh_today(),
      'value', (select coalesce(sum(pl.amount), 0) from public.purchase_order_lines pl join public.purchase_orders o on o.id = pl.order_id
                 where o.company_id = a.company_id and o.party_id = a.party_id and o.status <> 'cancelled' and o.date between a.start_date and a.end_date
                   and pl.item_id in (select item_id from public.purchase_agreement_lines where agreement_id = a.id)),
      'lines', (select coalesce(jsonb_agg(jsonb_build_object('item', l.item_id, 'price', l.price, 'qty', l.qty,
          'ordered', coalesce((select sum(pl.qty) from public.purchase_order_lines pl join public.purchase_orders o on o.id = pl.order_id
                                where o.company_id = a.company_id and o.party_id = a.party_id and o.status <> 'cancelled' and pl.item_id = l.item_id
                                  and o.date between a.start_date and a.end_date), 0)) order by l.id), '[]') from public.purchase_agreement_lines l where l.agreement_id = a.id)) z
    from public.purchase_agreements a where a.company_id = p_company) y), '[]');
end $$;

-- the bell: live agreements past their alert share (quantity or value) or ending within the company's days
create or replace function public.pa_alerts(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.purch_settings := public.purch_cfg(p_company);
begin
  if not public.fin_can(p_company, 'purch') then return '[]'; end if;
  return coalesce((select jsonb_agg(x) from (
    select jsonb_build_object('agreement', a->>'agreement', 'no', a->>'no', 'title', a->>'title', 'days_left', (a->>'days_left')::int,
             'pct', greatest(case when (a->>'max_value') is not null then round((a->>'value')::numeric / (a->>'max_value')::numeric * 100) end,
                             (select max(round((l->>'ordered')::numeric / (l->>'qty')::numeric * 100)) from jsonb_array_elements(a->'lines') l where (l->>'qty')::numeric > 0))) x, a
      from jsonb_array_elements(public.pa_status(p_company)) a where (a->>'live')::boolean) y
    where (x->>'days_left')::int <= s.pa_alert_days or coalesce((x->>'pct')::numeric, 0) >= (y.a->>'alert_pct')::numeric), '[]');
end $$;
revoke all on function public.pa_alerts(uuid) from public, anon;
grant execute on function public.pa_alerts(uuid) to authenticated;

create or replace function public.pa_terms_set(p_agreement uuid, p_max numeric, p_enforce boolean, p_alert int) returns void
language plpgsql security definer set search_path = public as $$
declare a public.purchase_agreements;
begin
  select * into a from public.purchase_agreements where id = p_agreement;
  if not found or not public.fin_can(a.company_id, 'purch') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_max is not null and p_max <= 0 then raise exception 'القيمة القصوى أكبر من صفر'; end if;
  update public.purchase_agreements set max_value = p_max, enforce = coalesce(p_enforce, true), alert_pct = p_alert where id = a.id;
end $$;
revoke all on function public.pa_terms_set(uuid, numeric, boolean, int) from public, anon;
grant execute on function public.pa_terms_set(uuid, numeric, boolean, int) to authenticated;

-- the order form (0122 + 0288): a release order keeps its agreement; the spend category may be chosen
create or replace function public.po_save_wh(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare oid uuid; c uuid; m uuid; ag uuid := nullif(p_doc->>'agreement', '')::uuid; cat uuid := nullif(p_doc->>'spend_cat', '')::uuid;
begin
  perform public.wh_use(p_company, p_doc->>'warehouse');
  c := public.cc_use(p_company, p_doc->>'cost_center');
  m := public.ms_use(p_company, c, nullif(p_doc->>'milestone', '')::uuid);
  if ag is not null and not exists(select 1 from public.purchase_agreements where id = ag and company_id = p_company and party_id = (p_doc->>'party')::uuid and status = 'active') then
    raise exception 'الاتفاقية الإطارية لا تخص هذا المورد'; end if;
  if cat is not null and not exists(select 1 from public.spend_categories where id = cat and company_id = p_company) then raise exception 'الفئة غير موجودة'; end if;
  oid := public.po_save(p_company, p_doc);
  update public.purchase_orders set cost_center_id = c, milestone_id = m, agreement_id = coalesce(ag, agreement_id), spend_cat_id = coalesce(cat, spend_cat_id) where id = oid;
  return oid;
end $$;

/* =====================================================================================================================
   7. purchase order change orders and versions
   ===================================================================================================================== */
create table if not exists public.po_versions (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.purchase_orders(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  revision int not null,
  snapshot jsonb not null,
  reason text not null,
  total_before numeric(16,2), total_after numeric(16,2),
  made_by uuid default auth.uid(), made_at timestamptz not null default now(),
  unique (order_id, revision)
);
create index if not exists po_versions_co on public.po_versions(company_id);
alter table public.po_versions enable row level security;
create policy po_versions_read on public.po_versions for select using (company_id in (select public.perm_cos('purch')) or company_id in (select public.perm_cos('stock')));
grant select on public.po_versions to authenticated;

-- a change order on an open order (also after approval, confirmation or partial receipt): the previous version is kept, the revision goes up,
-- quantities never below what was received or billed, a billed line keeps its price, a rise in value goes back for approval (purchase_appr_trg)
create or replace function public.po_change(p_order uuid, p_doc jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare o public.purchase_orders; l jsonb; ol public.purchase_order_lines; snap jsonb; q numeric; pr numeric; vr numeric; amt numeric; it public.items; acc text; rev int;
  rsn text := btrim(coalesce(p_doc->>'reason', '')); ex date := nullif(p_doc->>'expected', '')::date; tb numeric;
begin
  select * into o from public.purchase_orders where id = p_order for update;
  if not found then raise exception 'الأمر غير موجود'; end if;
  perform public.require_fin(o.company_id, 'purch');
  if not public.branch_ok(o.company_id, o.branch_id) then raise exception 'الأمر غير موجود'; end if;
  if o.status <> 'open' then raise exception 'لا يُعدَّل إلا الأمر المفتوح'; end if;
  if length(rsn) < 3 then raise exception 'اكتب سبب التعديل'; end if;
  if ex is not null and ex < o.date then raise exception 'تاريخ التوريد المتوقع بعد تاريخ الأمر'; end if;
  tb := o.total;
  snap := to_jsonb(o) - 'created_at' || jsonb_build_object('lines', (select coalesce(jsonb_agg(to_jsonb(x) order by x.id), '[]') from public.purchase_order_lines x where x.order_id = o.id));
  rev := o.revision + 1;
  insert into public.po_versions(order_id, company_id, revision, snapshot, reason, total_before) values (o.id, o.company_id, o.revision, snap, left(rsn, 500), tb);
  for l in select * from jsonb_array_elements(coalesce(p_doc->'lines', '[]')) loop
    if nullif(l->>'id', '') is not null then
      select * into ol from public.purchase_order_lines where id = (l->>'id')::bigint and order_id = o.id for update;
      if not found then raise exception 'بند غير موجود في الأمر'; end if;
      q := coalesce(nullif(l->>'qty', '')::numeric, ol.qty); pr := coalesce(round(nullif(l->>'price', '')::numeric, 2), ol.unit_price);
      if q = 0 then
        if ol.received > 0 or ol.billed > 0 then raise exception 'لا يُحذف بند بدأ استلامه أو فوترته'; end if;
        delete from public.purchase_order_lines where id = ol.id;
        continue;
      end if;
      if q < greatest(ol.received, ol.billed) then raise exception 'الكمية لا تقل عن المستلم أو المفوتر (%)', greatest(ol.received, ol.billed); end if;
      if ol.billed > 0 and pr <> ol.unit_price then raise exception 'لا يتغير سعر بند فُوتر'; end if;
      if pr < 0 then raise exception 'أدخل السعر'; end if;
      amt := round(q * pr, 2);
      update public.purchase_order_lines set qty = q, unit_price = pr, amount = amt, vat = round(amt * vat_rate / 100, 2),
        promised_date = case when l ? 'promised' then nullif(l->>'promised', '')::date else promised_date end where id = ol.id;
    else
      q := (l->>'qty')::numeric; pr := round((l->>'price')::numeric, 2); vr := coalesce((l->>'vat')::numeric, 15);
      if q is null or q <= 0 then raise exception 'الكمية أكبر من صفر'; end if;
      if pr is null or pr < 0 then raise exception 'أدخل السعر'; end if;
      if vr not in (0, 15) then raise exception 'نسبة الضريبة 15%% أو 0%%'; end if;
      amt := round(q * pr, 2);
      if nullif(l->>'item', '') is not null then
        select * into it from public.items where id = (l->>'item')::uuid and company_id = o.company_id;
        if not found then raise exception 'صنف غير موجود'; end if;
        insert into public.purchase_order_lines(order_id, item_id, description, qty, unit_price, vat_rate, amount, vat, promised_date)
        values (o.id, it.id, nullif(trim(l->>'desc'), ''), q, pr, vr, amt, round(amt * vr / 100, 2), nullif(l->>'promised', '')::date);
      else
        acc := l->>'account';
        if not exists(select 1 from public.accounts where company_id = o.company_id and code = acc and not is_header and type in ('exp','asset')
                      and acc not in ('1100','1110','1120','1200','1300','1400') and coalesce(parent_code, '') <> '1100') then raise exception 'اختر صنفاً أو حساب مصروف صالحاً'; end if;
        insert into public.purchase_order_lines(order_id, account_code, description, qty, unit_price, vat_rate, amount, vat, promised_date)
        values (o.id, acc, nullif(trim(l->>'desc'), ''), q, pr, vr, amt, round(amt * vr / 100, 2), nullif(l->>'promised', '')::date);
      end if;
    end if;
  end loop;
  if not exists(select 1 from public.purchase_order_lines where order_id = o.id) then raise exception 'أضف بنداً واحداً على الأقل'; end if;
  update public.purchase_orders set subtotal = x.s, vat = x.v, total = x.s + x.v, revision = rev, updated_at = now(),
    expected_date = coalesce(ex, expected_date), terms = case when p_doc ? 'terms' then nullif(btrim(p_doc->>'terms'), '') else terms end,
    sup_confirmed_at = null, sup_confirm_ref = null, sup_confirm_src = null
    from (select coalesce(sum(amount), 0) s, coalesce(sum(vat), 0) v from public.purchase_order_lines where order_id = o.id) x where id = o.id;
  update public.po_versions set total_after = (select total from public.purchase_orders where id = o.id) where order_id = o.id and revision = o.revision;
  return rev;
end $$;
revoke all on function public.po_change(uuid, jsonb) from public, anon;
grant execute on function public.po_change(uuid, jsonb) to authenticated;

-- the supplier's confirmation recorded by staff (phone, e-mail, a signed copy), with promised dates per line
create or replace function public.po_confirm(p_order uuid, p_ref text, p_lines jsonb default '[]') returns void
language plpgsql security definer set search_path = public as $$
declare o public.purchase_orders; l jsonb;
begin
  select * into o from public.purchase_orders where id = p_order for update;
  if not found then raise exception 'الأمر غير موجود'; end if;
  perform public.require_fin(o.company_id, 'purch');
  if o.status <> 'open' then raise exception 'الأمر ليس مفتوحاً'; end if;
  for l in select * from jsonb_array_elements(coalesce(p_lines, '[]')) loop
    if nullif(l->>'promised', '') is not null and (l->>'promised')::date < o.date then raise exception 'موعد التوريد بعد تاريخ الأمر'; end if;
    update public.purchase_order_lines set promised_date = nullif(l->>'promised', '')::date where id = (l->>'line')::bigint and order_id = o.id;
  end loop;
  perform set_config('waad.appr', '1', true);
  update public.purchase_orders set sup_confirmed_at = now(), sup_confirm_ref = left(nullif(btrim(coalesce(p_ref, '')), ''), 120), sup_confirm_src = 'staff' where id = o.id;
  perform set_config('waad.appr', '', true);
end $$;
revoke all on function public.po_confirm(uuid, text, jsonb) from public, anon;
grant execute on function public.po_confirm(uuid, text, jsonb) to authenticated;

-- expediting: open lines due (promised date, else the order's expected date) within n days or late
create or replace function public.po_expedite(p_company uuid, p_days int default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d int := coalesce(p_days, (public.purch_cfg(p_company)).expedite_days); sc uuid[] := public.branch_scope(p_company);
begin
  if not (public.fin_can(p_company, 'purch') or public.fin_can(p_company, 'stock')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('order', o.id, 'no', o.no, 'party', o.party_id, 'supplier', p.name, 'phone', p.phone, 'email', p.email, 'line', l.id,
      'desc', coalesce(i.name, l.description, l.account_code), 'qty', l.qty, 'received', l.received, 'due', coalesce(l.promised_date, o.expected_date),
      'promised', l.promised_date is not null, 'confirmed', o.sup_confirmed_at, 'late', coalesce(l.promised_date, o.expected_date) < public.riyadh_today(),
      'days', coalesce(l.promised_date, o.expected_date) - public.riyadh_today()) order by coalesce(l.promised_date, o.expected_date), o.no)
    from public.purchase_order_lines l join public.purchase_orders o on o.id = l.order_id join public.parties p on p.id = o.party_id left join public.items i on i.id = l.item_id
    where o.company_id = p_company and o.status = 'open' and l.item_id is not null and l.received < l.qty and coalesce(o.appr, 'approved') = 'approved'
      and coalesce(l.promised_date, o.expected_date) is not null and coalesce(l.promised_date, o.expected_date) <= public.riyadh_today() + d
      and (sc is null or coalesce(o.branch_id = any(sc), false))), '[]');
end $$;
revoke all on function public.po_expedite(uuid, int) from public, anon;
grant execute on function public.po_expedite(uuid, int) to authenticated;

/* =====================================================================================================================
   8. approval matrix: spend category, cost centre (its budget owner), department, amount → approval steps
   ===================================================================================================================== */
create table if not exists public.purch_appr_rules (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  spend_cat_id uuid references public.spend_categories(id) on delete cascade,
  cost_center_id uuid references public.cost_centers(id) on delete cascade,
  department_id uuid references public.departments(id) on delete cascade,
  min_amount numeric(16,2) not null default 0 check (min_amount >= 0),
  approver text not null check (approver in ('user','role','cc_owner','dept_head')),
  approver_user uuid references auth.users(id) on delete cascade,
  approver_role text check (approver_role is null or approver_role in ('owner','admin','finance')),
  label text check (label is null or length(label) <= 80),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  check ((approver = 'user') = (approver_user is not null)), check ((approver = 'role') = (approver_role is not null))
);
create index if not exists purch_appr_rules_co on public.purch_appr_rules(company_id);
alter table public.purch_appr_rules enable row level security;
create policy purch_appr_rules_read on public.purch_appr_rules for select using (company_id in (select public.perm_cos('purch')) or company_id in (select public.role_cos(array['owner','admin','finance'])));
grant select on public.purch_appr_rules to authenticated;

create table if not exists public.po_appr_steps (
  id bigint generated always as identity primary key,
  order_id uuid not null references public.purchase_orders(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  step int not null,
  rule_id uuid references public.purch_appr_rules(id) on delete set null,
  label text not null,
  approver_user uuid, approver_role text,
  done_by uuid, done_at timestamptz, ok boolean, note text
);
create index if not exists po_appr_steps_order on public.po_appr_steps(order_id, step);
create index if not exists po_appr_steps_user on public.po_appr_steps(approver_user) where done_at is null;
create index if not exists po_appr_steps_co on public.po_appr_steps(company_id);
alter table public.po_appr_steps enable row level security;
create policy po_appr_steps_read on public.po_appr_steps for select using (company_id in (select public.perm_cos('purch')) or company_id in (select public.role_cos(array['owner','admin','finance']))
  or approver_user = (select auth.uid()));
grant select on public.po_appr_steps to authenticated;

-- rules: owner / admin / finance
create or replace function public.purch_appr_rule_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare rid uuid := nullif(p_doc->>'id', '')::uuid; ap text := p_doc->>'approver'; cat uuid := nullif(p_doc->>'spend_cat', '')::uuid; cc uuid := nullif(p_doc->>'cost_center', '')::uuid;
  dp uuid := nullif(p_doc->>'department', '')::uuid; u uuid := nullif(p_doc->>'user', '')::uuid; rl text := nullif(p_doc->>'role', '');
begin
  if not public.has_role(p_company, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if ap not in ('user','role','cc_owner','dept_head') then raise exception 'اختر المعتمد'; end if;
  if cat is null and cc is null and dp is null then raise exception 'اختر فئة الإنفاق أو مركز التكلفة أو القسم'; end if;
  if cat is not null and not exists(select 1 from public.spend_categories where id = cat and company_id = p_company) then raise exception 'الفئة غير موجودة'; end if;
  if cc is not null and not exists(select 1 from public.cost_centers where id = cc and company_id = p_company) then raise exception 'مركز التكلفة غير موجود'; end if;
  if dp is not null and not exists(select 1 from public.departments where id = dp and company_id = p_company) then raise exception 'القسم غير موجود'; end if;
  if ap = 'user' and not exists(select 1 from public.members where company_id = p_company and user_id = u) then raise exception 'المعتمد ليس من مستخدمي المنشأة'; end if;
  if ap = 'role' and rl not in ('owner','admin','finance') then raise exception 'اختر الدور'; end if;
  if rid is null then
    insert into public.purch_appr_rules(company_id, spend_cat_id, cost_center_id, department_id, min_amount, approver, approver_user, approver_role, label)
    values (p_company, cat, cc, dp, coalesce(nullif(p_doc->>'min', '')::numeric, 0), ap, case when ap = 'user' then u end, case when ap = 'role' then rl end, left(nullif(btrim(coalesce(p_doc->>'label', '')), ''), 80))
    returning id into rid;
  else
    update public.purch_appr_rules set spend_cat_id = cat, cost_center_id = cc, department_id = dp, min_amount = coalesce(nullif(p_doc->>'min', '')::numeric, 0), approver = ap,
      approver_user = case when ap = 'user' then u end, approver_role = case when ap = 'role' then rl end, label = left(nullif(btrim(coalesce(p_doc->>'label', '')), ''), 80),
      active = coalesce((p_doc->>'active')::boolean, true) where id = rid and company_id = p_company;
    if not found then raise exception 'القاعدة غير موجودة'; end if;
  end if;
  return rid;
end $$;
revoke all on function public.purch_appr_rule_save(uuid, jsonb) from public, anon;
grant execute on function public.purch_appr_rule_save(uuid, jsonb) to authenticated;
create or replace function public.purch_appr_rule_del(p_rule uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.purch_appr_rules where id = p_rule;
  if c is null or not public.has_role(c, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  delete from public.purch_appr_rules where id = p_rule;
end $$;
revoke all on function public.purch_appr_rule_del(uuid) from public, anon;
grant execute on function public.purch_appr_rule_del(uuid) to authenticated;
create or replace function public.cc_owner_set(p_cc uuid, p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.cost_centers where id = p_cc;
  if c is null or not public.has_role(c, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_user is not null and not exists(select 1 from public.members where company_id = c and user_id = p_user) then raise exception 'المستخدم ليس من المنشأة'; end if;
  update public.cost_centers set owner_user = p_user where id = p_cc;
end $$;
revoke all on function public.cc_owner_set(uuid, uuid) from public, anon;
grant execute on function public.cc_owner_set(uuid, uuid) to authenticated;

-- (internal) the department of an order: its request's employee
create or replace function public.po_dept(p_request uuid) returns uuid language sql stable security definer set search_path = public as $$
  select e.department_id from public.requests r join public.employees e on e.id = r.employee_id where r.id = p_request
$$;
revoke all on function public.po_dept(uuid) from public, anon, authenticated;
-- (internal) the category of an order: chosen, else its first item's, else the supplier's
create or replace function public.po_cat(p_order uuid, p_party uuid, p_cat uuid) returns uuid language sql stable security definer set search_path = public as $$
  select coalesce(p_cat, (select i.spend_cat_id from public.purchase_order_lines l join public.items i on i.id = l.item_id where l.order_id = p_order and i.spend_cat_id is not null order by l.id limit 1),
                  (select spend_cat_id from public.parties where id = p_party))
$$;
revoke all on function public.po_cat(uuid, uuid, uuid) from public, anon, authenticated;
-- (internal) the matching rules of an order
create or replace function public.po_rules(o public.purchase_orders) returns setof public.purch_appr_rules language sql stable security definer set search_path = public as $$
  select r.* from public.purch_appr_rules r where r.company_id = o.company_id and r.active and o.total >= r.min_amount
     and (r.spend_cat_id is null or r.spend_cat_id = o.spend_cat_id) and (r.cost_center_id is null or r.cost_center_id = o.cost_center_id)
     and (r.department_id is null or r.department_id = public.po_dept(o.request_id))
   order by r.min_amount, r.created_at
$$;
revoke all on function public.po_rules(public.purchase_orders) from public, anon, authenticated;

-- the amount limit (0180/0269) and, for orders, the matrix (0288)
create or replace function public.purchase_appr_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare lim numeric; po public.purchase_orders; sd int; others numeric := 0; nr int := 0; chg boolean := false;
begin
  if tg_op = 'UPDATE' and current_setting('waad.appr', true) = '1' then return new; end if;   -- the decision itself
  if tg_table_name = 'purchase_orders' then
    select po_approve_above, po_split_days into lim, sd from public.companies where id = new.company_id;
    if lim is not null and new.total <= lim and sd is not null and new.status <> 'cancelled' then
      select coalesce(sum(o.total), 0) into others from public.purchase_orders o
       where o.company_id = new.company_id and o.party_id = new.party_id and o.id <> new.id and o.status <> 'cancelled' and o.appr is null
         and abs(extract(epoch from o.created_at - coalesce(new.created_at, now()))) < sd * 86400;
    end if;
    if new.status <> 'cancelled' then
      new.spend_cat_id := public.po_cat(new.id, new.party_id, new.spend_cat_id);
      if tg_op = 'UPDATE' then select count(*) into nr from public.po_rules(new);   -- the order's lines exist only after the insert
        chg := old.appr = 'pending' and (new.cost_center_id, new.spend_cat_id) is distinct from (old.cost_center_id, old.spend_cat_id); end if;
    end if;
  else
    select bill_approve_above into lim from public.companies where id = new.company_id;
    if coalesce(new.is_opening, false) then lim := null; end if;
    if new.order_id is not null then select * into po from public.purchase_orders where id = new.order_id;
      if po.appr = 'approved' and new.total <= po.total + 0.01 then lim := null; end if; end if;   -- billed within an approved order
  end if;
  if (lim is null or new.total + others <= lim) and nr = 0 then new.appr := null; new.appr_by := null; new.appr_at := null;
  elsif tg_op = 'INSERT' or new.total > old.total or new.party_id is distinct from old.party_id or old.appr is null or old.appr = 'rejected'
     or chg then
    new.appr := 'pending'; new.appr_by := null; new.appr_at := null;
  end if;
  return new;
end $$;
drop trigger if exists purchase_orders_appr on public.purchase_orders;
create trigger purchase_orders_appr before insert or update of total, party_id, cost_center_id, spend_cat_id on public.purchase_orders for each row execute function public.purchase_appr_trg();

-- the steps of a pending order: the amount limit (owner/admin/finance) first, then each matching rule's approver (one person once)
create or replace function public.po_steps_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare r public.purch_appr_rules; n int := 0; lim numeric; u uuid; rl text; lb text; seen uuid[] := '{}';
begin
  if current_setting('waad.appr', true) = '1' then return null; end if;
  if new.appr is distinct from 'pending' then
    if tg_op = 'UPDATE' and old.appr = 'pending' then delete from public.po_appr_steps where order_id = new.id and done_at is null; end if;
    return null;
  end if;
  if tg_op = 'UPDATE' and old.appr = 'pending' and (new.total, new.party_id, new.cost_center_id, new.spend_cat_id, new.request_id) is not distinct from (old.total, old.party_id, old.cost_center_id, old.spend_cat_id, old.request_id) then
    return null; end if;
  delete from public.po_appr_steps where order_id = new.id;
  if not exists(select 1 from public.po_rules(new)) then return null; end if;   -- the amount limit alone: owner/admin/finance as before
  select po_approve_above into lim from public.companies where id = new.company_id;
  if lim is not null and new.total > lim then
    n := n + 1; insert into public.po_appr_steps(order_id, company_id, step, label, approver_role) values (new.id, new.company_id, n, 'حد الاعتماد بالمبلغ', 'finance');
  end if;
  for r in select * from public.po_rules(new) loop
    u := null; rl := null; lb := r.label;
    if r.approver = 'user' then u := r.approver_user;
    elsif r.approver = 'role' then rl := r.approver_role;
    elsif r.approver = 'cc_owner' then select owner_user into u from public.cost_centers where id = new.cost_center_id; lb := coalesce(lb, 'مالك ميزانية مركز التكلفة');
    else select m.user_id into u from public.departments d join public.members m on m.company_id = d.company_id and m.employee_id = d.head_id
           where d.id = coalesce(r.department_id, public.po_dept(new.request_id)) limit 1; lb := coalesce(lb, 'مدير القسم'); end if;
    if u is null and rl is null then rl := 'finance'; end if;   -- no budget owner / head on record: finance approves
    continue when u is not null and (u = any(seen) or u = new.created_by);
    if u is not null then seen := seen || u; end if;
    n := n + 1;
    insert into public.po_appr_steps(order_id, company_id, step, rule_id, label, approver_user, approver_role)
    values (new.id, new.company_id, n, r.id, coalesce(lb, case rl when 'owner' then 'المالك' when 'admin' then 'الإدارة' when 'finance' then 'المالية' else 'معتمد' end), u, rl);
  end loop;
  if n = 0 then insert into public.po_appr_steps(order_id, company_id, step, label, approver_role) values (new.id, new.company_id, 1, 'المالية', 'finance'); end if;
  return null;
end $$;
revoke all on function public.po_steps_trg() from public, anon, authenticated;
drop trigger if exists po_steps_trg on public.purchase_orders;
create trigger po_steps_trg after insert or update on public.purchase_orders for each row execute function public.po_steps_trg();

-- can this user act on a step (internal)
create or replace function public.po_step_mine(s public.po_appr_steps) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.aal_ok() and ((s.approver_user is not null and s.approver_user = auth.uid() and exists(select 1 from public.members m where m.company_id = s.company_id and m.user_id = auth.uid() and public.member_live(m.employee_id, m.role)))
     or (coalesce(s.approver_role, '') = 'finance' and public.has_role(s.company_id, array['owner','admin','finance']))
     or (coalesce(s.approver_role, '') in ('owner','admin') and public.has_role(s.company_id, array['owner', s.approver_role]))), false)
$$;
revoke all on function public.po_step_mine(public.po_appr_steps) from public, anon, authenticated;

create or replace function public.purchase_decide(p_kind text, p_id uuid, p_ok boolean, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare cid uuid; mk uuid; ed uuid; st text; br uuid; s public.po_appr_steps;
begin
  if p_kind = 'po' then select company_id, created_by, updated_by, appr, branch_id into cid, mk, ed, st, br from public.purchase_orders where id = p_id for update;
  elsif p_kind = 'bill' then select company_id, created_by, appr, branch_id into cid, mk, st, br from public.purchase_bills where id = p_id for update;
  else raise exception 'نوع غير معروف'; end if;
  if p_kind = 'po' then select * into s from public.po_appr_steps where order_id = p_id and done_at is null order by step limit 1; end if;
  if cid is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if s.id is not null then
    -- the matrix (0288): the current step's approver
    if not public.po_step_mine(s) then raise exception 'غير مصرح: الخطوة الحالية لغيرك' using errcode = '42501'; end if;
    if s.approver_user is null and not public.branch_ok(cid, br) then raise exception 'المستند غير موجود'; end if;
    if exists(select 1 from public.po_appr_steps where order_id = p_id and done_by = auth.uid()) then raise exception 'اعتمدت خطوة سابقة من هذا الأمر'; end if;
  else
    if not public.has_role(cid, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
    if not public.branch_ok(cid, br) then raise exception 'المستند غير موجود'; end if;
  end if;
  if mk = auth.uid() and not public.has_role(cid, array['owner']) then raise exception 'لا تعتمد مستندا أنشأته بنفسك'; end if;
  if ed = auth.uid() and not public.has_role(cid, array['owner']) then raise exception 'لا تعتمد مستندا عدّلته بنفسك'; end if;
  if st is distinct from 'pending' then raise exception 'المستند ليس بانتظار الاعتماد'; end if;
  if not p_ok and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  if s.id is not null then
    update public.po_appr_steps set done_by = auth.uid(), done_at = now(), ok = p_ok, note = nullif(btrim(coalesce(p_note, '')), '') where id = s.id;
    if p_ok and exists(select 1 from public.po_appr_steps where order_id = p_id and done_at is null) then return; end if;   -- the next step waits
  end if;
  perform set_config('waad.appr', '1', true);
  if p_kind = 'po' then update public.purchase_orders set appr = case when p_ok then 'approved' else 'rejected' end, appr_by = auth.uid(), appr_at = now(), appr_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id;
  else update public.purchase_bills set appr = case when p_ok then 'approved' else 'rejected' end, appr_by = auth.uid(), appr_at = now(), appr_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id; end if;
  perform set_config('waad.appr', '', true);
end $$;
revoke all on function public.purchase_decide(text, uuid, boolean, text) from public, anon;
grant execute on function public.purchase_decide(text, uuid, boolean, text) to authenticated;

-- what waits for me: orders whose current step is mine (any user: a department head, a budget owner), and for owner/admin/finance
-- the amount-limit orders and bills as before
create or replace function public.purchase_approvals(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare fin boolean := public.has_role(p_company, array['owner','admin','finance']);
begin
  if not exists(select 1 from public.members where company_id = p_company and user_id = auth.uid()) then return '[]'; end if;
  return coalesce((select jsonb_agg(x order by x->>'date') from (
    select jsonb_build_object('kind', 'po', 'id', o.id, 'no', o.no, 'date', o.date, 'party', p.name, 'total', o.total, 'mine', o.created_by = auth.uid(),
        'step', s.label, 'steps', (select count(*) from public.po_appr_steps z where z.order_id = o.id), 'at', s.step, 'cat', (select name from public.spend_categories where id = o.spend_cat_id)) x
      from public.purchase_orders o join public.parties p on p.id = o.party_id
      left join lateral (select * from public.po_appr_steps z where z.order_id = o.id and z.done_at is null order by z.step limit 1) s on true
     where o.company_id = p_company and o.appr = 'pending' and o.status <> 'cancelled'
       and case when s.id is null then fin and (p_company IN (SELECT public.unscoped_cos()) OR public.branch_ok(p_company, o.branch_id))
                else public.po_step_mine(s) and (s.approver_user is not null or p_company IN (SELECT public.unscoped_cos()) OR public.branch_ok(p_company, o.branch_id)) end
    union all
    select jsonb_build_object('kind', 'bill', 'id', b.id, 'no', b.no, 'date', b.date, 'party', p.name, 'total', b.total, 'mine', b.created_by = auth.uid())
      from public.purchase_bills b join public.parties p on p.id = b.party_id where fin and b.company_id = p_company and b.appr = 'pending' and b.status = 'posted' and (p_company IN (SELECT public.unscoped_cos()) OR public.branch_ok(p_company, b.branch_id))) s), '[]');
end $$;

/* =====================================================================================================================
   9. lead time, minimum order, pack and preferred supplier per item; EOQ and the order-by date
   ===================================================================================================================== */
create table if not exists public.item_suppliers (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  item_id uuid not null references public.items(id) on delete cascade,
  party_id uuid not null references public.parties(id) on delete cascade,
  lead_days int check (lead_days is null or lead_days between 0 and 365),
  moq numeric(14,3) check (moq is null or moq > 0),
  pack_qty numeric(14,3) check (pack_qty is null or pack_qty > 0),
  price numeric(14,2) check (price is null or price >= 0),
  supplier_code text check (supplier_code is null or length(supplier_code) <= 60),
  preferred boolean not null default false,
  created_at timestamptz not null default now(),
  unique (item_id, party_id)
);
create unique index if not exists item_suppliers_pref on public.item_suppliers(item_id) where preferred;
create index if not exists item_suppliers_co on public.item_suppliers(company_id);
create index if not exists item_suppliers_party on public.item_suppliers(party_id);
alter table public.item_suppliers enable row level security;
create policy item_sup_read on public.item_suppliers for select using (company_id in (select public.perm_cos('purch')) or company_id in (select public.perm_cos('stock')));
create policy item_sup_write on public.item_suppliers for all using (company_id in (select public.perm_cos('purch')))
  with check (company_id in (select public.perm_cos('purch')) and exists(select 1 from public.items i where i.id = item_id and i.company_id = item_suppliers.company_id)
    and exists(select 1 from public.parties p where p.id = party_id and p.company_id = item_suppliers.company_id and p.kind = 'supplier'));
grant select, insert, update, delete on public.item_suppliers to authenticated;
-- one preferred supplier per item: choosing a new one clears the old
create or replace function public.item_suppliers_pref() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.preferred then update public.item_suppliers set preferred = false where item_id = new.item_id and id <> new.id and preferred; end if;
  return new;
end $$;
revoke all on function public.item_suppliers_pref() from public, anon, authenticated;
drop trigger if exists item_suppliers_pref on public.item_suppliers;
create trigger item_suppliers_pref before insert or update of preferred on public.item_suppliers for each row execute function public.item_suppliers_pref();

-- economic order quantity: √(2 × yearly demand × cost per order ÷ yearly holding cost per unit)
create or replace function public.eoq(p_demand numeric, p_order_cost numeric, p_hold numeric) returns numeric language sql immutable set search_path = public as $$
  select case when coalesce(p_demand, 0) <= 0 or coalesce(p_order_cost, 0) <= 0 or coalesce(p_hold, 0) <= 0 then null else round(sqrt(2 * p_demand * p_order_cost / p_hold), 3) end
$$;
revoke all on function public.eoq(numeric, numeric, numeric) from public, anon;
grant execute on function public.eoq(numeric, numeric, numeric) to authenticated;
-- a quantity rounded up to the minimum order and the pack
create or replace function public.order_round(p_qty numeric, p_moq numeric, p_pack numeric) returns numeric language sql immutable set search_path = public as $$
  select case when p_qty is null then null else
    case when coalesce(p_pack, 0) > 0 then ceil(greatest(p_qty, coalesce(p_moq, 0)) / p_pack) * p_pack else greatest(p_qty, coalesce(p_moq, 0)) end end
$$;
revoke all on function public.order_round(numeric, numeric, numeric) from public, anon;
grant execute on function public.order_round(numeric, numeric, numeric) to authenticated;

-- the reorder plan: daily use over 90 days, lead time (set, else measured from past orders), reorder point = daily × lead + reorder level
-- (safety stock), the date to order by, and the quantity (EOQ, else the item's reorder quantity) rounded up to MOQ and pack
create or replace function public.reorder_plan(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare wh uuid[] := public.stock_wh_scope(p_company); sc uuid[] := public.branch_scope(p_company); s public.purch_settings := public.purch_cfg(p_company); td date := public.riyadh_today();
begin
  if not (public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'purch')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(z order by (z->>'order_by') nulls last, z->>'code') from (
    select jsonb_build_object('item', i.id, 'code', i.code, 'name', i.name, 'unit', i.unit, 'on_hand', x.oh, 'on_order', x.oo, 'daily', x.daily, 'reorder_level', i.reorder_level,
      'supplier', x.sup, 'lead', x.lead, 'lead_src', x.lead_src, 'moq', x.moq, 'pack', x.pack, 'price', x.price, 'rop', x.rop, 'eoq', x.eoq,
      'order_by', case when x.daily > 0 then td + floor((x.oh + x.oo - x.rop) / x.daily)::int when x.oh + x.oo <= i.reorder_level then td end,
      'qty', public.order_round(greatest(coalesce(x.eoq, 0), coalesce(i.reorder_qty, 0), x.rop - x.oh - x.oo, case when x.oh + x.oo <= x.rop then 1 else 0 end), x.moq, x.pack),
      'status', case when x.oh + x.oo <= x.rop then 'now' when x.daily > 0 and td + floor((x.oh + x.oo - x.rop) / x.daily)::int <= td + 7 then 'soon' else 'ok' end) z
    from public.items i
    cross join lateral (
      select oh, oo, daily, sup, lead, lead_src, moq, pack, price, round(daily * coalesce(lead, 0) + coalesce(i.reorder_level, 0), 3) rop,
             public.eoq(daily * 365, s.eoq_order_cost, coalesce(price, i.purchase_price) * s.eoq_hold_pct / 100) eoq
      from (select
        coalesce((select sum(m.qty) from public.stock_moves m where m.item_id = i.id and (wh is null or coalesce(m.warehouse_id = any(wh), false))), 0) oh,
        coalesce((select sum(l.qty - l.received) from public.purchase_order_lines l join public.purchase_orders o on o.id = l.order_id
                   where l.item_id = i.id and o.status = 'open' and (sc is null or coalesce(o.branch_id = any(sc), false))), 0) oo,
        round(coalesce((select -sum(m.qty) from public.stock_moves m where m.item_id = i.id and m.qty < 0 and m.source not in ('transfer','void','count')
                          and m.date > td - 90 and (wh is null or coalesce(m.warehouse_id = any(wh), false))), 0) / 90.0, 3) daily,
        coalesce(ps.party_id, ls.party_id) sup, coalesce(ps.lead_days, ls.lead_days, act.lead) lead,
        case when coalesce(ps.lead_days, ls.lead_days) is not null then 'set' when act.lead is not null then 'measured' end lead_src,
        coalesce(ps.moq, ls.moq) moq, coalesce(ps.pack_qty, ls.pack_qty) pack, coalesce(ps.price, ls.price, lp.price) price
        from (select 1) one
        left join lateral (select * from public.item_suppliers q where q.item_id = i.id and q.preferred) ps on true
        left join lateral (select q.* from public.item_suppliers q where q.item_id = i.id order by q.price nulls last limit 1) ls on ps.id is null
        left join lateral (select round(avg(g.date - o.date))::int lead from public.goods_receipts g join public.purchase_orders o on o.id = g.order_id join public.goods_receipt_lines gl on gl.receipt_id = g.id
                            where gl.item_id = i.id and g.status <> 'void' and g.date > td - 365 and o.party_id = coalesce((select party_id from public.item_suppliers q where q.item_id = i.id and q.preferred), o.party_id)) act on true
        left join lateral (select bl.unit_price price from public.purchase_bill_lines bl join public.purchase_bills b on b.id = bl.bill_id where bl.item_id = i.id and b.status = 'posted' order by b.date desc limit 1) lp on true
      ) base) x
    where i.company_id = p_company and i.type = 'stock' and coalesce(i.active, true) and (coalesce(i.reorder_level, 0) > 0 or x.daily > 0)) y), '[]');
end $$;
revoke all on function public.reorder_plan(uuid) from public, anon;
grant execute on function public.reorder_plan(uuid) to authenticated;

/* =====================================================================================================================
   10. employees' catalogue at agreement prices
   ===================================================================================================================== */
-- what an employee who may request purchases can pick: catalogue items with a live agreement (the lowest agreed price)
create or replace function public.catalog_items(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare e uuid := public.my_employee(p_company);
begin
  if not (public.fin_can(p_company, 'purch') or (e is not null and public.purchase_allowed(p_company, e))) or not public.module_on(p_company, 'purch') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('item', i.id, 'code', i.code, 'name', i.name, 'name_en', i.name_en, 'unit', i.unit, 'cat', c.name, 'price', a.price,
      'party', a.party_id, 'supplier', (select name from public.parties where id = a.party_id), 'agreement', a.agreement, 'vat', coalesce(i.vat_rate, 15)) order by c.name nulls last, i.name)
    from public.items i left join public.spend_categories c on c.id = i.spend_cat_id
    join lateral (select l.price, ag.party_id, ag.id agreement from public.purchase_agreement_lines l join public.purchase_agreements ag on ag.id = l.agreement_id
                   join public.parties p on p.id = ag.party_id
                  where l.item_id = i.id and ag.status = 'active' and public.riyadh_today() between ag.start_date and ag.end_date and p.active is not false and public.sup_block_reason(p.id) is null
                  order by l.price limit 1) a on true
    where i.company_id = p_company and i.catalog and coalesce(i.active, true)), '[]');
end $$;
revoke all on function public.catalog_items(uuid) from public, anon;
grant execute on function public.catalog_items(uuid) to authenticated;

create or replace function public.catalog_set(p_item uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.items where id = p_item;
  if c is null or not public.fin_can(c, 'purch') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.items set catalog = coalesce(p_on, false) where id = p_item;
end $$;
revoke all on function public.catalog_set(uuid, boolean) from public, anon;
grant execute on function public.catalog_set(uuid, boolean) to authenticated;

-- a purchase request (0041) may carry catalogue items: their price, name and supplier come from the live agreement
create or replace function public.purchase_request_check() returns trigger
language plpgsql security definer set search_path = public as $$
declare l jsonb; ls jsonb := '[]'; tot numeric := 0; q numeric; p numeric; d text; ci jsonb; cat jsonb; allcat boolean := true;
begin
  if new.kind <> 'purchase' then return new; end if;
  if not public.purchase_allowed(new.company_id, new.employee_id) then
    raise exception 'طلب الشراء متاح لمدراء الأقسام ومن تحددهم المنشأة' using errcode = '42501'; end if;
  if jsonb_typeof(new.payload->'lines') <> 'array' or jsonb_array_length(new.payload->'lines') = 0 then raise exception 'أضف بنداً واحداً على الأقل'; end if;
  if jsonb_array_length(new.payload->'lines') > 30 then raise exception 'حتى 30 بنداً في الطلب'; end if;
  for l in select * from jsonb_array_elements(new.payload->'lines') loop
    q := nullif(l->>'qty', '')::numeric;
    if q is null or q <= 0 then raise exception 'الكمية أكبر من صفر'; end if;
    if nullif(l->>'item', '') is not null then
      if cat is null then cat := coalesce((select jsonb_object_agg(x->>'item', x) from jsonb_array_elements(public.catalog_items_x(new.company_id)) x), '{}'); end if;
      ci := cat->(l->>'item');
      if ci is null then raise exception 'الصنف ليس في كتالوج الشراء أو لا توجد له اتفاقية سارية'; end if;
      p := (ci->>'price')::numeric; d := ci->>'name';
      ls := ls || jsonb_build_object('desc', left(d, 200), 'qty', q, 'price', round(p, 2), 'item', ci->>'item', 'party', ci->>'party', 'agreement', ci->>'agreement', 'vat', ci->'vat');
    else
      allcat := false;
      d := trim(coalesce(l->>'desc', '')); p := coalesce(nullif(l->>'price', '')::numeric, 0);
      if length(d) < 2 then raise exception 'اكتب وصف البند'; end if;
      if p < 0 then raise exception 'السعر التقديري لا يكون سالباً'; end if;
      ls := ls || jsonb_build_object('desc', left(d, 200), 'qty', q, 'price', round(p, 2));
    end if;
    tot := tot + round(q * round(p, 2), 2);
  end loop;
  if new.from_date is not null and new.from_date < current_date then raise exception 'تاريخ الحاجة لا يكون قبل اليوم'; end if;
  new.payload := jsonb_build_object('lines', ls) || case when allcat then '{"catalog":true}'::jsonb else '{}'::jsonb end;
  new.amount := tot; new.to_date := new.from_date;
  return new;
end $$;
revoke all on function public.purchase_request_check() from public, anon, authenticated;
-- the catalogue without the caller check (internal: the request trigger runs as the employee)
create or replace function public.catalog_items_x(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('item', i.id, 'name', i.name, 'price', a.price, 'party', a.party_id, 'agreement', a.agreement, 'vat', coalesce(i.vat_rate, 15))), '[]')
    from public.items i
    join lateral (select l.price, ag.party_id, ag.id agreement from public.purchase_agreement_lines l join public.purchase_agreements ag on ag.id = l.agreement_id
                   join public.parties p on p.id = ag.party_id
                  where l.item_id = i.id and ag.status = 'active' and public.riyadh_today() between ag.start_date and ag.end_date and p.active is not false and public.sup_block_reason(p.id) is null
                  order by l.price limit 1) a on true
   where i.company_id = p_company and i.catalog and coalesce(i.active, true)
$$;
revoke all on function public.catalog_items_x(uuid) from public, anon, authenticated;

-- (internal) an approved catalogue request → one purchase order per supplier at the agreed prices, without an RFQ
create or replace function public.catalog_make_po(p_request uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.requests; pty uuid; oid uuid; out jsonb := '[]'; ag uuid;
begin
  select * into r from public.requests where id = p_request for update;
  if not found or r.kind <> 'purchase' or r.status <> 'approved' or not coalesce((r.payload->>'catalog')::boolean, false) then raise exception 'ليس طلب كتالوج معتمدا'; end if;
  if exists(select 1 from public.purchase_orders where request_id = r.id and status <> 'cancelled') then raise exception 'صدر أمر شراء لهذا الطلب من قبل'; end if;
  for pty in select distinct (x->>'party')::uuid from jsonb_array_elements(r.payload->'lines') x loop
    select (x->>'agreement')::uuid into ag from jsonb_array_elements(r.payload->'lines') x where (x->>'party')::uuid = pty limit 1;
    insert into public.purchase_orders(company_id, no, date, expected_date, party_id, request_id, note, agreement_id, created_by, branch_id)
    values (r.company_id, public.next_doc_no(r.company_id, 'PO'), current_date, case when r.from_date >= current_date then r.from_date end, pty, r.id,
            'من كتالوج الشراء — طلب الموظف', ag, null, (select m.branch_id from public.members m join public.employees e on e.id = m.employee_id where e.id = r.employee_id and m.company_id = r.company_id limit 1))
    returning id into oid;
    perform public.po_fill_lines(oid, r.company_id, (select jsonb_agg(jsonb_build_object('item', x->>'item', 'qty', x->'qty', 'price', x->'price', 'vat', coalesce(x->'vat', '15')))
                                                       from jsonb_array_elements(r.payload->'lines') x where (x->>'party')::uuid = pty));
    out := out || jsonb_build_array(oid);
  end loop;
  return out;
end $$;
revoke all on function public.catalog_make_po(uuid) from public, anon, authenticated;
-- purchasing turns an approved catalogue request into orders (when the company does not do it automatically)
create or replace function public.catalog_po(p_request uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.requests where id = p_request;
  if c is null or not public.fin_can(c, 'purch') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return public.catalog_make_po(p_request);
end $$;
revoke all on function public.catalog_po(uuid) from public, anon;
grant execute on function public.catalog_po(uuid) to authenticated;
create or replace function public.requests_catalog_po() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.kind = 'purchase' and new.status = 'approved' and old.status is distinct from 'approved' and coalesce((new.payload->>'catalog')::boolean, false)
     and (public.purch_cfg(new.company_id)).catalog_auto_po and public.module_on(new.company_id, 'purch') then
    begin
      perform public.catalog_make_po(new.id);
    exception when others then
      raise warning 'catalog PO for request %: %', new.id, sqlerrm;   -- the request stays approved; purchasing issues the orders by hand
    end;
  end if;
  return null;
end $$;
revoke all on function public.requests_catalog_po() from public, anon, authenticated;
drop trigger if exists requests_catalog_po on public.requests;
create trigger requests_catalog_po after update of status on public.requests for each row execute function public.requests_catalog_po();

-- the approved purchase requests (0040), now with catalogue requests, their orders and the RFQ they joined
drop function if exists public.purchase_requests(uuid);
create or replace function public.purchase_requests(p_company uuid)
returns table(id uuid, created_at timestamptz, needed_by date, employee text, employee_en text, dept text, amount numeric, lines jsonb, note text, po_id uuid, po_no text,
              catalog boolean, pos jsonb, rfq_id uuid, rfq_no text)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'purch');
  return query
  select r.id, r.created_at, r.from_date, e.full_name, e.full_name_en, dp.name, r.amount, r.payload->'lines', r.note, po.id, po.no,
         coalesce((r.payload->>'catalog')::boolean, false),
         (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'no', x.no) order by x.no), '[]') from public.purchase_orders x where x.request_id = r.id and x.status <> 'cancelled'),
         rq.id, rq.no
  from public.requests r join public.employees e on e.id = r.employee_id
  left join public.departments dp on dp.id = e.department_id
  left join lateral (select x.id, x.no from public.purchase_orders x where x.request_id = r.id and x.status <> 'cancelled' order by x.no limit 1) po on true
  left join lateral (select f.id, f.no from public.rfq_requests k join public.rfqs f on f.id = k.rfq_id where k.request_id = r.id and f.status <> 'cancelled' limit 1) rq on true
  where r.company_id = p_company and r.kind = 'purchase' and r.status = 'approved'
  order by (po.id is null and rq.id is null) desc, r.created_at desc;
end $$;
revoke all on function public.purchase_requests(uuid) from public, anon;
grant execute on function public.purchase_requests(uuid) to authenticated;

/* =====================================================================================================================
   11. annual purchasing plan against the budget
   ===================================================================================================================== */
create table if not exists public.purch_plans (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  year int not null check (year between 2000 and 2100),
  title text not null check (length(btrim(title)) between 3 and 120),
  status text not null default 'draft' check (status in ('draft','approved')),
  note text check (note is null or length(note) <= 1000),
  approved_by uuid, approved_at timestamptz,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists purch_plans_co on public.purch_plans(company_id, year);
create table if not exists public.purch_plan_lines (
  id uuid primary key default gen_random_uuid(),
  plan_id uuid not null references public.purch_plans(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  item_id uuid references public.items(id) on delete set null,
  account_code text,
  description text check (description is null or length(description) <= 200),
  spend_cat_id uuid references public.spend_categories(id) on delete set null,
  cost_center_id uuid references public.cost_centers(id) on delete set null,
  department_id uuid references public.departments(id) on delete set null,
  quarter int not null default 1 check (quarter between 1 and 4),
  qty numeric(14,3) not null check (qty > 0),
  unit_price numeric(14,2) not null check (unit_price >= 0),
  amount numeric(16,2) generated always as (round(qty * unit_price, 2)) stored,
  check (item_id is not null or account_code is not null)
);
create index if not exists purch_plan_lines_plan on public.purch_plan_lines(plan_id);
create index if not exists purch_plan_lines_co on public.purch_plan_lines(company_id);
alter table public.purch_plans enable row level security;
alter table public.purch_plan_lines enable row level security;
create policy purch_plans_read on public.purch_plans for select using (company_id in (select public.perm_cos('purch')) or company_id in (select public.role_cos(array['owner','admin','finance'])));
create policy purch_plan_lines_read on public.purch_plan_lines for select using (company_id in (select public.perm_cos('purch')) or company_id in (select public.role_cos(array['owner','admin','finance'])));
grant select on public.purch_plans, public.purch_plan_lines to authenticated;

create or replace function public.purch_plan_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare pid uuid := nullif(p_doc->>'id', '')::uuid; pl public.purch_plans; l jsonb;
begin
  perform public.require_fin(p_company, 'purch');
  if pid is null then
    insert into public.purch_plans(company_id, year, title, note) values (p_company, (p_doc->>'year')::int, btrim(p_doc->>'title'), nullif(btrim(coalesce(p_doc->>'note', '')), '')) returning id into pid;
  else
    select * into pl from public.purch_plans where id = pid and company_id = p_company for update;
    if not found then raise exception 'الخطة غير موجودة'; end if;
    if pl.status <> 'draft' then raise exception 'الخطة المعتمدة لا تُعدَّل؛ أعدها مسودة أولا'; end if;
    update public.purch_plans set year = (p_doc->>'year')::int, title = btrim(p_doc->>'title'), note = nullif(btrim(coalesce(p_doc->>'note', '')), '') where id = pid;
    delete from public.purch_plan_lines where plan_id = pid;
  end if;
  for l in select * from jsonb_array_elements(coalesce(p_doc->'lines', '[]')) loop
    if nullif(l->>'item', '') is null and not exists(select 1 from public.accounts where company_id = p_company and code = l->>'account' and not is_header and type in ('exp','asset')) then
      raise exception 'اختر صنفا أو حساب مصروف لكل بند'; end if;
    if nullif(l->>'item', '') is not null and not exists(select 1 from public.items where id = (l->>'item')::uuid and company_id = p_company) then raise exception 'صنف غير موجود'; end if;
    if nullif(l->>'cost_center', '') is not null and not exists(select 1 from public.cost_centers where id = (l->>'cost_center')::uuid and company_id = p_company) then raise exception 'مركز التكلفة غير موجود'; end if;
    if nullif(l->>'spend_cat', '') is not null and not exists(select 1 from public.spend_categories where id = (l->>'spend_cat')::uuid and company_id = p_company) then raise exception 'الفئة غير موجودة'; end if;
    if nullif(l->>'department', '') is not null and not exists(select 1 from public.departments where id = (l->>'department')::uuid and company_id = p_company) then raise exception 'القسم غير موجود'; end if;
    insert into public.purch_plan_lines(plan_id, company_id, item_id, account_code, description, spend_cat_id, cost_center_id, department_id, quarter, qty, unit_price)
    values (pid, p_company, nullif(l->>'item', '')::uuid, case when nullif(l->>'item', '') is null then l->>'account' end, left(nullif(btrim(coalesce(l->>'desc', '')), ''), 200),
            nullif(l->>'spend_cat', '')::uuid, nullif(l->>'cost_center', '')::uuid, nullif(l->>'department', '')::uuid, coalesce(nullif(l->>'quarter', '')::int, 1),
            (l->>'qty')::numeric, round(coalesce(nullif(l->>'price', '')::numeric, 0), 2));
  end loop;
  return pid;
end $$;
revoke all on function public.purch_plan_save(uuid, jsonb) from public, anon;
grant execute on function public.purch_plan_save(uuid, jsonb) to authenticated;

-- the plan against the year's budget (account × cost centre; an item line counts on its purchase account) and what was ordered so far
create or replace function public.purch_plan_vs(p_plan uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare pl public.purch_plans;
begin
  select * into pl from public.purch_plans where id = p_plan;
  if not found or not (public.fin_can(pl.company_id, 'purch') or public.has_role(pl.company_id, array['owner','admin','finance'])) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('account', g.acc, 'cost_center', g.cc, 'planned', g.planned,
      'budget', (select sum((select coalesce(sum(m), 0) from unnest(b.months) m)) from public.budgets b where b.company_id = pl.company_id and b.year = pl.year and b.account_code = g.acc
                   and b.cost_center_id is not distinct from g.cc),
      'ordered', (select coalesce(sum(l.amount), 0) from public.purchase_order_lines l join public.purchase_orders o on o.id = l.order_id
                   where o.company_id = pl.company_id and o.status <> 'cancelled' and extract(year from o.date) = pl.year
                     and coalesce(l.account_code, case when (select type from public.items where id = l.item_id) = 'stock' then '1300' else '5100' end) = g.acc
                     and o.cost_center_id is not distinct from g.cc)) order by g.acc), '[]')
    from (select coalesce(pll.account_code, case when i.type = 'stock' then '1300' else '5100' end) acc, pll.cost_center_id cc, sum(pll.amount) planned
            from public.purch_plan_lines pll left join public.items i on i.id = pll.item_id where pll.plan_id = pl.id group by 1, 2) g);
end $$;
revoke all on function public.purch_plan_vs(uuid) from public, anon;
grant execute on function public.purch_plan_vs(uuid) to authenticated;

-- approval (owner/admin/finance): lines above their budget need a note; back to draft to change it
create or replace function public.purch_plan_decide(p_plan uuid, p_approve boolean, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare pl public.purch_plans; over int;
begin
  select * into pl from public.purch_plans where id = p_plan for update;
  if not found or not public.has_role(pl.company_id, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_approve then
    if pl.status = 'approved' then raise exception 'الخطة معتمدة'; end if;
    if not exists(select 1 from public.purch_plan_lines where plan_id = pl.id) then raise exception 'أضف بنود الخطة'; end if;
    select count(*) into over from jsonb_array_elements(public.purch_plan_vs(pl.id)) x where (x->>'budget') is not null and (x->>'planned')::numeric > (x->>'budget')::numeric;
    if over > 0 and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'بنود تتجاوز الميزانية (%)؛ اكتب مبرر الاعتماد', over; end if;
    update public.purch_plans set status = 'approved', approved_by = auth.uid(), approved_at = now(), note = coalesce(nullif(btrim(coalesce(p_note, '')), ''), note) where id = pl.id;
  else
    update public.purch_plans set status = 'draft', approved_by = null, approved_at = null where id = pl.id;
  end if;
end $$;
revoke all on function public.purch_plan_decide(uuid, boolean, text) from public, anon;
grant execute on function public.purch_plan_decide(uuid, boolean, text) to authenticated;

/* =====================================================================================================================
   12. return to supplier (RTS)
   ===================================================================================================================== */
create table if not exists public.supplier_returns (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  order_id uuid not null references public.purchase_orders(id),
  party_id uuid not null references public.parties(id),
  receipt_id uuid references public.goods_receipts(id),
  qc_id uuid references public.qc_inspections(id),
  bill_id uuid references public.purchase_bills(id),
  warehouse_id uuid references public.warehouses(id),
  date date not null default current_date,
  reason text not null check (length(btrim(reason)) between 3 and 500),
  outcome text not null check (outcome in ('credit','replace','repair')),
  rma_no text check (rma_no is null or length(rma_no) <= 60),
  status text not null default 'draft' check (status in ('draft','shipped','closed','cancelled')),
  credit_note_id uuid references public.credit_notes(id),
  value numeric(16,2) not null default 0,
  close_note text check (close_note is null or length(close_note) <= 500),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  shipped_by uuid, shipped_at timestamptz, closed_at timestamptz
);
create index if not exists supplier_returns_co on public.supplier_returns(company_id, date desc);
create index if not exists supplier_returns_order on public.supplier_returns(order_id);
create table if not exists public.supplier_return_lines (
  id bigint generated always as identity primary key,
  return_id uuid not null references public.supplier_returns(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  order_line bigint not null references public.purchase_order_lines(id),
  item_id uuid not null references public.items(id),
  qty numeric(14,3) not null check (qty > 0),
  unit_cost numeric(14,4) not null default 0
);
create index if not exists supplier_return_lines_r on public.supplier_return_lines(return_id);
create index if not exists supplier_return_lines_co on public.supplier_return_lines(company_id);
alter table public.supplier_returns enable row level security;
alter table public.supplier_return_lines enable row level security;
create policy sup_returns_read on public.supplier_returns for select using (company_id in (select public.perm_cos('purch')) or company_id in (select public.perm_cos('stock')));
create policy sup_return_lines_read on public.supplier_return_lines for select using (company_id in (select public.perm_cos('purch')) or company_id in (select public.perm_cos('stock')));
grant select on public.supplier_returns, public.supplier_return_lines to authenticated;
drop trigger if exists audit_supplier_returns on public.supplier_returns;
create trigger audit_supplier_returns after insert or update on public.supplier_returns for each row execute function public.audit_trigger();

-- prepare a return (purchasing or stores): lines of the order, never more than received and not already returned
create or replace function public.rts_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.purchase_orders; rid uuid := nullif(p_doc->>'id', '')::uuid; r public.supplier_returns; l jsonb; ol public.purchase_order_lines; q numeric; done numeric;
  qc uuid := nullif(p_doc->>'qc', '')::uuid; g uuid := nullif(p_doc->>'receipt', '')::uuid; oc text := coalesce(nullif(p_doc->>'outcome', ''), 'replace');
begin
  if not (public.fin_can(p_company, 'purch') or public.fin_can(p_company, 'stock')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into o from public.purchase_orders where id = (p_doc->>'order')::uuid and company_id = p_company;
  if not found or not public.branch_ok(p_company, o.branch_id) then raise exception 'أمر الشراء غير موجود'; end if;
  if g is not null and not exists(select 1 from public.goods_receipts where id = g and order_id = o.id and status <> 'void') then raise exception 'الاستلام لا يخص هذا الأمر'; end if;
  if qc is not null and not exists(select 1 from public.qc_inspections where id = qc and company_id = p_company) then raise exception 'الفحص غير موجود'; end if;
  if oc not in ('credit','replace','repair') then raise exception 'اختر المعالجة'; end if;
  if rid is null then
    insert into public.supplier_returns(company_id, no, order_id, party_id, receipt_id, qc_id, warehouse_id, date, reason, outcome, rma_no)
    values (p_company, public.next_doc_no(p_company, 'RTS'), o.id, o.party_id, g, qc,
            coalesce(nullif(p_doc->>'warehouse', '')::uuid, (select warehouse_id from public.goods_receipts where id = g), o.warehouse_id),
            coalesce(nullif(p_doc->>'date', '')::date, current_date), btrim(coalesce(p_doc->>'reason', '')), oc, left(nullif(btrim(coalesce(p_doc->>'rma', '')), ''), 60))
    returning id into rid;
  else
    select * into r from public.supplier_returns where id = rid and company_id = p_company for update;
    if not found or r.status <> 'draft' then raise exception 'لا يُعدَّل إلا المرتجع المسودة'; end if;
    update public.supplier_returns set reason = btrim(coalesce(p_doc->>'reason', '')), outcome = oc, rma_no = left(nullif(btrim(coalesce(p_doc->>'rma', '')), ''), 60), qc_id = qc, receipt_id = g where id = rid;
    delete from public.supplier_return_lines where return_id = rid;
  end if;
  for l in select * from jsonb_array_elements(coalesce(p_doc->'lines', '[]')) loop
    q := nullif(l->>'qty', '')::numeric; continue when q is null or q = 0;
    if q < 0 then raise exception 'الكمية لا تكون سالبة'; end if;
    select * into ol from public.purchase_order_lines where id = (l->>'line')::bigint and order_id = o.id;
    if not found or ol.item_id is null then raise exception 'بند غير موجود في الأمر'; end if;
    select coalesce(sum(x.qty), 0) into done from public.supplier_return_lines x join public.supplier_returns y on y.id = x.return_id
     where x.order_line = ol.id and y.status = 'draft' and y.id <> rid;
    if q > ol.received - done then raise exception 'كمية الإرجاع أكبر من المستلم (%)', ol.received - done; end if;
    insert into public.supplier_return_lines(return_id, company_id, order_line, item_id, qty, unit_cost) values (rid, p_company, ol.id, ol.item_id, q, ol.unit_price);
  end loop;
  if not exists(select 1 from public.supplier_return_lines where return_id = rid) then raise exception 'أدخل كمية مرتجعة لبند واحد على الأقل'; end if;
  update public.supplier_returns set value = (select coalesce(sum(round(qty * unit_cost, 2)), 0) from public.supplier_return_lines where return_id = rid) where id = rid;
  return rid;
end $$;
revoke all on function public.rts_save(uuid, jsonb) from public, anon;
grant execute on function public.rts_save(uuid, jsonb) to authenticated;

-- ship it (the supplier's RMA number is required): a credit outcome on billed goods issues the purchase credit note (stock and payable);
-- otherwise the goods leave stock at their order price against goods-received-not-invoiced and the order's received quantity drops,
-- so the replacement is received again on the same order
create or replace function public.rts_ship(p_id uuid, p_rma text default null, p_bill uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.supplier_returns; x record; tot numeric := 0; cn uuid; ls jsonb := '[]'; bl bigint; it public.items; rma text;
begin
  select * into r from public.supplier_returns where id = p_id for update;
  if not found or not (public.fin_can(r.company_id, 'purch') or public.fin_can(r.company_id, 'stock')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'draft' then raise exception 'المرتجع ليس مسودة'; end if;
  rma := coalesce(nullif(btrim(coalesce(p_rma, '')), ''), r.rma_no);
  if rma is null then raise exception 'اكتب رقم موافقة المورد على الإرجاع'; end if;
  if r.outcome = 'credit' and p_bill is not null then
    if not exists(select 1 from public.purchase_bills where id = p_bill and order_id = r.order_id and status = 'posted') then raise exception 'فاتورة المورد لا تخص هذا الأمر'; end if;
    for x in select * from public.supplier_return_lines where return_id = r.id loop
      select id into bl from public.purchase_bill_lines where bill_id = p_bill and order_line = x.order_line limit 1;
      if bl is null then raise exception 'البند غير موجود في فاتورة المورد'; end if;
      ls := ls || jsonb_build_object('line', bl, 'qty', x.qty);
    end loop;
    cn := public.post_credit_note_cc(r.company_id, jsonb_build_object('kind', 'purchase', 'doc', p_bill, 'date', current_date, 'reason', 'مرتجع للمورد ' || r.no || ' — ' || r.reason, 'lines', ls));
    update public.supplier_returns set status = 'shipped', rma_no = rma, bill_id = p_bill, credit_note_id = cn, shipped_by = auth.uid(), shipped_at = now() where id = r.id;
    return cn;
  end if;
  for x in select l.*, ol.received, ol.billed from public.supplier_return_lines l join public.purchase_order_lines ol on ol.id = l.order_line where l.return_id = r.id loop
    if x.qty > x.received then raise exception 'كمية الإرجاع أكبر من المستلم'; end if;
    if r.outcome = 'credit' and x.received - x.qty < x.billed then raise exception 'فُوترت هذه الكمية؛ اختر فاتورة المورد ليصدر إشعار دائن'; end if;
    select * into it from public.items where id = x.item_id;
    if it.type = 'stock' then
      insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note)
      values (r.company_id, x.item_id, r.warehouse_id, current_date, -x.qty, -round(x.qty * x.unit_cost, 2), 'purchase', r.id, 'مرتجع للمورد ' || r.no);
      tot := tot + round(x.qty * x.unit_cost, 2);
    end if;
    update public.purchase_order_lines set received = received - x.qty where id = x.order_line;
  end loop;
  if tot > 0 then
    perform public.ensure_grni(r.company_id);
    perform public.post_journal(r.company_id, current_date, 'مرتجع للمورد ' || r.no, 'purchase_return', r.id,
      jsonb_build_array(jsonb_build_object('a','2150','d',tot), jsonb_build_object('a','1300','c',tot)));
  end if;
  update public.supplier_returns set status = 'shipped', rma_no = rma, shipped_by = auth.uid(), shipped_at = now() where id = r.id;
  return null;
end $$;
revoke all on function public.rts_ship(uuid, text, uuid) from public, anon;
grant execute on function public.rts_ship(uuid, text, uuid) to authenticated;

create or replace function public.rts_close(p_id uuid, p_status text, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare r public.supplier_returns;
begin
  select * into r from public.supplier_returns where id = p_id for update;
  if not found or not (public.fin_can(r.company_id, 'purch') or public.fin_can(r.company_id, 'stock')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_status = 'cancelled' then
    if r.status <> 'draft' then raise exception 'يُلغى المرتجع المسودة فقط'; end if;
  elsif p_status = 'closed' then
    if r.status <> 'shipped' then raise exception 'يُغلق المرتجع بعد شحنه'; end if;
  else raise exception 'حالة غير صالحة'; end if;
  update public.supplier_returns set status = p_status, closed_at = now(), close_note = nullif(btrim(coalesce(p_note, '')), '') where id = r.id;
end $$;
revoke all on function public.rts_close(uuid, text, text) from public, anon;
grant execute on function public.rts_close(uuid, text, text) to authenticated;

/* =====================================================================================================================
   13. supplier risk, local content, spend analysis
   ===================================================================================================================== */
-- per supplier (12 months): status, expired / expiring documents, late deliveries, QC rejections, share of spend, single-source items
create or replace function public.supplier_risk(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.purch_settings := public.purch_cfg(p_company); td date := public.riyadh_today(); tot numeric;
begin
  if not public.fin_can(p_company, 'purch') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select coalesce(sum(subtotal), 0) into tot from public.purchase_bills where company_id = p_company and status = 'posted' and date > td - 365;
  return coalesce((select jsonb_agg(z order by (z->>'score')::int desc, z->>'name') from (
    select jsonb_build_object('party', p.id, 'name', p.name, 'status', p.sup_status, 'reason', p.sup_status_reason, 'until', p.sup_status_until,
      'expired', x.expired, 'expiring', x.expiring, 'late', x.late, 'rejected_pct', x.rej, 'share', x.share, 'single', x.single, 'iban_pending', x.ibanp, 'no_iban', p.iban is null,
      'score', least(100, (case when p.sup_status in ('blocked','suspended') then 40 else 0 end) + x.expired * 15 + x.expiring * 5
                + case when x.late >= s.risk_late_n then 20 else x.late * 5 end + least(coalesce(x.rej, 0), 30) + case when x.share >= 40 then 15 when x.share >= 25 then 8 else 0 end
                + least(x.single * 5, 20) + case when x.ibanp then 10 else 0 end)) z
    from public.parties p cross join lateral (select
      (select count(*) from public.supplier_files f where f.party_id = p.id and f.expiry < td)::int expired,
      (select count(*) from public.supplier_files f where f.party_id = p.id and f.expiry between td and td + s.doc_alert_days)::int
        + case when p.lc_cert_expiry between td and td + s.doc_alert_days then 1 else 0 end expiring,
      (select count(*) from public.purchase_orders o where o.party_id = p.id and o.expected_date is not null and o.date > td - 365 and o.status <> 'cancelled'
          and coalesce((select min(g.date) from public.goods_receipts g where g.order_id = o.id and g.status <> 'void'), case when o.status = 'open' then td end) > o.expected_date)::int late,
      (select round(sum(q.qty_rejected) / nullif(sum(q.qty_checked), 0) * 100, 1) from public.qc_inspections q where q.party_id = p.id and q.created_at > now() - interval '365 days') rej,
      case when tot > 0 then round((select coalesce(sum(b.subtotal), 0) from public.purchase_bills b where b.party_id = p.id and b.status = 'posted' and b.date > td - 365) / tot * 100, 1) else 0 end share,
      (select count(*) from (select bl.item_id from public.purchase_bill_lines bl join public.purchase_bills b on b.id = bl.bill_id
          where b.company_id = p_company and b.status = 'posted' and b.date > td - 365 and bl.item_id is not null group by bl.item_id
          having count(distinct b.party_id) = 1 and min(b.party_id::text) = p.id::text) one)::int single,
      exists(select 1 from public.party_iban_changes c where c.party_id = p.id and c.status = 'pending') ibanp) x
    where p.company_id = p_company and p.kind = 'supplier' and p.active is not false) y), '[]');
end $$;
revoke all on function public.supplier_risk(uuid) from public, anon;
grant execute on function public.supplier_risk(uuid) to authenticated;

-- supplier documents (and local content certificates) expired or ending within the company's days — for the bell
create or replace function public.supplier_docs_due(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d int := (public.purch_cfg(p_company)).doc_alert_days; td date := public.riyadh_today();
begin
  if not public.fin_can(p_company, 'purch') then return '[]'; end if;
  return coalesce((select jsonb_agg(x order by x->>'expiry') from (
    select jsonb_build_object('party', p.id, 'name', p.name, 'kind', f.kind, 'no', f.doc_no, 'expiry', f.expiry) x from public.supplier_files f join public.parties p on p.id = f.party_id
     where f.company_id = p_company and f.expiry <= td + d and p.active is not false and p.sup_status <> 'blocked'
       and not exists(select 1 from public.supplier_files g where g.party_id = f.party_id and g.kind = f.kind and g.expiry > f.expiry)
    union all
    select jsonb_build_object('party', p.id, 'name', p.name, 'kind', 'lc', 'no', null, 'expiry', p.lc_cert_expiry) from public.parties p
     where p.company_id = p_company and p.kind = 'supplier' and p.lc_cert_expiry <= td + d and p.active is not false) s), '[]');
end $$;
revoke all on function public.supplier_docs_due(uuid) from public, anon;
grant execute on function public.supplier_docs_due(uuid) to authenticated;

-- spend analysis (posted supplier bills, before VAT): by category, local vs foreign, SME, weighted local content (an internal estimate,
-- not the official method of the Local Content and Government Procurement Authority), negotiated savings and concentration
create or replace function public.spend_analysis(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc uuid[] := public.branch_scope(p_company); out jsonb;
begin
  if not (public.fin_can(p_company, 'purch') or public.has_role(p_company, array['owner','admin','finance'])) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  with sp as (
    select b.party_id party, coalesce(i.spend_cat_id, o.spend_cat_id, p.spend_cat_id) cat, bl.amount, coalesce(p.country, 'SA') country, p.size_class, p.local_content_pct lc
      from public.purchase_bill_lines bl join public.purchase_bills b on b.id = bl.bill_id join public.parties p on p.id = b.party_id
      left join public.items i on i.id = bl.item_id left join public.purchase_orders o on o.id = b.order_id
     where b.company_id = p_company and b.status = 'posted' and b.date between p_from and p_to and not coalesce(b.is_opening, false)
       and (sc is null or coalesce(b.branch_id = any(sc), false))),
  t as (select coalesce(sum(amount), 0) tot from sp),
  bp as (select party, sum(amount) a from sp group by party)
  select jsonb_build_object('total', t.tot,
    'by_cat', (select coalesce(jsonb_agg(jsonb_build_object('cat', x.cat, 'name', c.name, 'name_en', c.name_en, 'unspsc', c.unspsc, 'amount', x.a, 'pct', case when t.tot > 0 then round(x.a / t.tot * 100, 1) end,
                 'suppliers', x.n) order by x.a desc), '[]')
                 from (select cat, sum(amount) a, count(distinct party) n from sp group by cat) x left join public.spend_categories c on c.id = x.cat),
    'top', (select coalesce(jsonb_agg(jsonb_build_object('party', x.party, 'name', p.name, 'amount', x.a, 'pct', case when t.tot > 0 then round(x.a / t.tot * 100, 1) end) order by x.a desc), '[]')
              from (select * from bp order by a desc limit 10) x join public.parties p on p.id = x.party),
    'hhi', (select round(coalesce(sum(power(a / nullif(t.tot, 0) * 100, 2)), 0)) from bp),
    'suppliers', (select count(*) from bp),
    'local', (select coalesce(sum(amount), 0) from sp where country = 'SA'),
    'sme', (select coalesce(sum(amount), 0) from sp where size_class in ('micro','small','medium')),
    'lc_weighted', (select case when sum(amount) filter (where lc is not null) > 0 then round(sum(amount * lc / 100) filter (where lc is not null) / sum(amount) filter (where lc is not null) * 100, 1) end from sp),
    'lc_known', (select coalesce(sum(amount), 0) from sp where lc is not null),
    -- savings: an award below the average quote of its line; a price below the same item's previous order price
    'rfq_savings', (select coalesce(sum(round((a.avg_quoted - a.unit_price) * a.qty, 2)), 0) from public.rfq_awards a join public.purchase_orders o on o.id = a.po_id
                     where a.company_id = p_company and o.status <> 'cancelled' and o.date between p_from and p_to and a.avg_quoted is not null),
    'price_change', (select coalesce(sum(round((pv.prev - l.unit_price) * l.qty, 2)), 0) from public.purchase_order_lines l join public.purchase_orders o on o.id = l.order_id
                      cross join lateral (select l2.unit_price prev from public.purchase_order_lines l2 join public.purchase_orders o2 on o2.id = l2.order_id
                                           where o2.company_id = o.company_id and l2.item_id = l.item_id and o2.status <> 'cancelled' and (o2.date, o2.no) < (o.date, o.no) order by o2.date desc, o2.no desc limit 1) pv
                     where o.company_id = p_company and o.status <> 'cancelled' and o.date between p_from and p_to and l.item_id is not null))
  into out from t;
  return out;
end $$;
revoke all on function public.spend_analysis(uuid, date, date) from public, anon;
grant execute on function public.spend_analysis(uuid, date, date) to authenticated;

-- committee members open the technical files of their tender's offers
create or replace function public.my_tender_quote_ids() returns setof uuid language sql stable security definer set search_path = public as $$
  select q.id from public.rfq_quotes q join public.rfq_committee c on c.rfq_id = q.rfq_id where c.user_id = (select auth.uid()) and public.aal_ok()
$$;
revoke all on function public.my_tender_quote_ids() from public, anon;
grant execute on function public.my_tender_quote_ids() to authenticated;
drop policy if exists sup_files_read on public.supplier_files;
create policy sup_files_read on public.supplier_files for select using (company_id in (select public.perm_cos('purch')) or quote_id in (select public.my_tender_quote_ids()));

/* =====================================================================================================================
   14. the bell for purchasing in one call
   ===================================================================================================================== */
create or replace function public.purch_alerts(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare purch boolean := public.fin_can(p_company, 'purch'); fin boolean := public.has_role(p_company, array['owner','admin','finance']);
begin
  if not exists(select 1 from public.members where company_id = p_company and user_id = auth.uid()) then return '{}'; end if;
  return jsonb_build_object(
    'iban', case when fin or purch then (select count(*) from public.party_iban_changes where company_id = p_company and status = 'pending') end,
    'apps', case when purch then (select count(*) from public.supplier_applications where company_id = p_company and status in ('submitted','review')) end,
    'docs', case when purch then jsonb_array_length(public.supplier_docs_due(p_company)) end,
    'pa', case when purch then jsonb_array_length(public.pa_alerts(p_company)) end,
    'late', case when purch then (select count(*) from jsonb_array_elements(public.po_expedite(p_company, null)) x where (x->>'late')::boolean) end,
    'tender', (select count(*) from public.rfq_committee c join public.rfqs r on r.id = c.rfq_id where c.user_id = auth.uid() and r.company_id = p_company and r.t_stage = 'technical'
                and (select count(*) from public.rfq_tech_scores s where s.rfq_id = r.id and s.user_id = auth.uid())
                    < (select count(*) from public.rfq_quotes q where q.rfq_id = r.id) * (select count(*) from public.rfq_criteria k where k.rfq_id = r.id)),
    'steps', case when not fin then jsonb_array_length(public.purchase_approvals(p_company)) end);
end $$;
revoke all on function public.purch_alerts(uuid) from public, anon;
grant execute on function public.purch_alerts(uuid) to authenticated;

-- grants for the functions above that are internal-only by default
revoke all on function public.pa_status(uuid) from public, anon;
grant execute on function public.pa_status(uuid) to authenticated;
revoke all on function public.po_save_wh(uuid, jsonb) from public, anon;
grant execute on function public.po_save_wh(uuid, jsonb) to authenticated;
revoke all on function public.purchase_approvals(uuid) from public, anon;
grant execute on function public.purchase_approvals(uuid) to authenticated;
revoke all on function public.file_tables() from public, anon;
revoke all on function public.company_files_bytes(uuid) from public, anon, authenticated;
revoke all on function public.purchase_appr_trg() from public, anon, authenticated;
