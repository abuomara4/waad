-- 0207 — four gaps found in the 2026-12-05 review (owner's go-ahead: «ابدأ بالأربعة»):
--  1. barcode and price labels: client only (inventory screen), nothing stored here.
--  2. gift cards and customer credit: a card is a prepaid balance kept as a liability (2190) until it is used. Selling a card is not a
--     sale: no VAT and no invoice; the VAT is on the sales invoice when the card pays for goods (treatment of face-value vouchers in
--     ZATCA's VAT guidelines — the company's accountant confirms it for its own case). The point of sale takes a card as part of the
--     payment (pos_sale_gift), like loyalty points (0157).
--  3. workplace safety: injuries, near misses and occupational illness, with the corrective action, days lost and the dates the
--     employer was told and the report to GOSI was made (Waad records the date; the report is made on GOSI's own site), and personal
--     protective equipment handed to each employee. Owner/admin/HR (or hr_emp), per branch.
--  4. internal audit and the risk register: audit engagements, their findings with an owner and a due date, and the company's risks
--     scored likelihood × impact (1–5 each). Owner and system admin only.

-- ================= 2. gift cards =================
alter table public.journal_entries drop constraint if exists journal_entries_source_check;
alter table public.journal_entries add constraint journal_entries_source_check check (source in ('manual','reversal','sales','purchase','receipt','payment',
  'stock','payroll','payroll_pay','advance','expense','opening','sales_return','purchase_return','asset','depreciation','cheque','closing','petty','trip','vehicle',
  'prepaid','bank','loan','guarantee','zakat','project','pos','production','landed','deferred','wht','fx','allocation','loyalty','leave_prov','lease','giftcard'));

create table if not exists public.gift_cards (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  code text not null check (code ~ '^[A-Z0-9-]{4,24}$'),
  kind text not null default 'gift' check (kind in ('gift', 'credit')),          -- gift card sold / a customer's credit balance
  party_id uuid references public.parties(id) on delete set null,
  amount numeric(14,2) not null check (amount > 0),
  source text not null check (source in ('1110', '1120', '5976')),               -- paid in cash, to the bank, or given free (marketing/compensation)
  expires_on date,
  active boolean not null default true,
  note text check (length(note) <= 300),
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid(),
  unique (company_id, code));
create table if not exists public.gift_card_moves (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  card_id uuid not null references public.gift_cards(id) on delete cascade,
  kind text not null check (kind in ('issue', 'redeem')),
  amount numeric(14,2) not null check (amount <> 0),                             -- + issued, − used
  invoice_id uuid references public.sales_invoices(id) on delete set null,
  at timestamptz not null default now(),
  by uuid default auth.uid());
create index if not exists gift_cards_company_id_fk on public.gift_cards(company_id);
create index if not exists gift_cards_party_id_fk on public.gift_cards(party_id);
create index if not exists gift_card_moves_card_id_fk on public.gift_card_moves(card_id);
create index if not exists gift_card_moves_company_id_fk on public.gift_card_moves(company_id);
create index if not exists gift_card_moves_invoice_id_fk on public.gift_card_moves(invoice_id);
alter table public.gift_cards enable row level security;
alter table public.gift_card_moves enable row level security;
revoke all on public.gift_cards, public.gift_card_moves from anon, authenticated;
grant select on public.gift_cards, public.gift_card_moves to authenticated;
drop policy if exists gc_read on public.gift_cards;
create policy gc_read on public.gift_cards for select using (public.fin_can(company_id, 'sales'));
drop policy if exists gcm_read on public.gift_card_moves;
create policy gcm_read on public.gift_card_moves for select using (public.fin_can(company_id, 'sales'));

-- the balance left on a card (internal)
create or replace function public.gift_card_left(p_card uuid) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sum(amount), 0) from public.gift_card_moves where card_id = p_card $$;
revoke all on function public.gift_card_left(uuid) from public, anon, authenticated;

-- issue a card: cash or bank in, or free (an expense); the balance waits in 2190 until it is used
create or replace function public.gift_card_issue(p_company uuid, p_kind text, p_amount numeric, p_source text, p_party uuid default null, p_expires date default null, p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare cid uuid; cd text; a numeric := round(coalesce(p_amount, 0), 2);
begin
  if not coalesce(public.fin_can(p_company, 'sales'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if a <= 0 then raise exception 'المبلغ يجب أن يكون أكبر من صفر'; end if;
  if coalesce(p_kind, '') not in ('gift', 'credit') or coalesce(p_source, '') not in ('1110', '1120', '5976') then raise exception 'بيانات البطاقة غير صحيحة'; end if;
  if p_party is not null and not exists(select 1 from public.parties where id = p_party and company_id = p_company) then raise exception 'العميل غير موجود'; end if;
  if p_expires is not null and p_expires < current_date then raise exception 'تاريخ الانتهاء مضى'; end if;
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header)
    values (p_company, '2190', 'بطاقات الهدايا وأرصدة العملاء المسبقة', 'Gift cards and customer prepaid credit', 'liab', '2000', false) on conflict do nothing;
  if p_source = '5976' then insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header)
    values (p_company, '5976', 'بطاقات هدايا مجانية', 'Free gift cards', 'exp', '5000', false) on conflict do nothing; end if;
  loop
    cd := 'GC-' || upper(substr(md5(gen_random_uuid()::text), 1, 8));
    exit when not exists(select 1 from public.gift_cards where company_id = p_company and code = cd);
  end loop;
  insert into public.gift_cards(company_id, code, kind, party_id, amount, source, expires_on, note)
    values (p_company, cd, p_kind, p_party, a, p_source, p_expires, nullif(left(btrim(coalesce(p_note, '')), 300), '')) returning id into cid;
  insert into public.gift_card_moves(company_id, card_id, kind, amount) values (p_company, cid, 'issue', a);
  perform public.post_journal(p_company, current_date, case p_kind when 'gift' then 'بطاقة هدية ' else 'رصيد عميل ' end || cd, 'giftcard', cid,
    jsonb_build_array(jsonb_build_object('a', p_source, 'd', a), jsonb_build_object('a', '2190', 'c', a)));
  return jsonb_build_object('id', cid, 'code', cd, 'amount', a);
end $$;

-- what a card holds, by its code (the cashier checks it before taking it)
create or replace function public.gift_card_check(p_company uuid, p_code text) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare g public.gift_cards;
begin
  if not coalesce(public.fin_can(p_company, 'sales'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into g from public.gift_cards where company_id = p_company and code = upper(btrim(coalesce(p_code, '')));
  if not found then raise exception 'رمز البطاقة غير صحيح'; end if;
  return jsonb_build_object('id', g.id, 'code', g.code, 'kind', g.kind, 'balance', public.gift_card_left(g.id), 'expires_on', g.expires_on,
    'usable', g.active and (g.expires_on is null or g.expires_on >= current_date));
end $$;

-- stop or restart a card (its balance stays a liability; the accountant decides what to do with it)
create or replace function public.gift_card_active(p_card uuid, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
declare co uuid;
begin
  select company_id into co from public.gift_cards where id = p_card;
  if co is null or not coalesce(public.fin_can(co, 'sales'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.gift_cards set active = coalesce(p_on, false) where id = p_card;
end $$;

-- a card pays part or all of a posted invoice (internal): a receipt from 2190 against the customer's balance
create or replace function public.gift_card_redeem(p_company uuid, p_invoice uuid, p_code text, p_amount numeric) returns numeric
language plpgsql security definer set search_path = public as $$
declare g public.gift_cards; i public.sales_invoices; a numeric := round(coalesce(p_amount, 0), 2); left_ numeric; no text; pid uuid;
begin
  if a <= 0 then return 0; end if;
  select * into g from public.gift_cards where company_id = p_company and code = upper(btrim(coalesce(p_code, ''))) for update;
  if not found then raise exception 'رمز البطاقة غير صحيح'; end if;
  if not g.active then raise exception 'البطاقة موقوفة'; end if;
  if g.expires_on is not null and g.expires_on < current_date then raise exception 'انتهت صلاحية البطاقة'; end if;
  left_ := public.gift_card_left(g.id);
  if a > left_ + 0.001 then raise exception 'رصيد البطاقة %', left_; end if;
  select * into i from public.sales_invoices where id = p_invoice and company_id = p_company and status = 'posted';
  if not found then raise exception 'الفاتورة غير موجودة'; end if;
  if a > i.total - public.paid_on(i.id) + 0.001 then raise exception 'مبلغ البطاقة أكبر من المتبقي'; end if;
  no := public.next_doc_no(p_company, 'RV');
  insert into public.payments(company_id, no, direction, party_id, invoice_id, date, amount, account_code, note)
    values (p_company, no, 'in', i.party_id, i.id, current_date, a, '2190', 'بطاقة ' || g.code) returning id into pid;
  perform public.post_journal(p_company, current_date, 'دفع ببطاقة ' || g.code || ' ' || no, 'giftcard', pid,
    jsonb_build_array(jsonb_build_object('a', '2190', 'd', a), jsonb_build_object('a', '1200', 'c', a)));
  insert into public.gift_card_moves(company_id, card_id, kind, amount, invoice_id) values (p_company, g.id, 'redeem', -a, i.id);
  return left_ - a;
end $$;
revoke all on function public.gift_card_redeem(uuid, uuid, text, numeric) from public, anon, authenticated;

-- the point of sale with a card in the payment (points and the rest as before)
create or replace function public.pos_sale_gift(p_company uuid, p_shift uuid, p_doc jsonb, p_cash numeric, p_card numeric, p_cheque jsonb, p_gift_code text, p_gift numeric)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r jsonb; iid uuid; left_ numeric;
begin
  if not coalesce(public.fin_can(p_company, 'sales'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  r := public.pos_sale_pts(p_company, p_shift, p_doc, p_cash, p_card, p_cheque);
  iid := (r->>'invoice')::uuid;
  left_ := public.gift_card_redeem(p_company, iid, p_gift_code, p_gift);
  return r || jsonb_build_object('gift_left', left_);
end $$;
revoke all on function public.gift_card_issue(uuid, text, numeric, text, uuid, date, text), public.gift_card_check(uuid, text), public.gift_card_active(uuid, boolean),
  public.pos_sale_gift(uuid, uuid, jsonb, numeric, numeric, jsonb, text, numeric) from public, anon;
grant execute on function public.gift_card_issue(uuid, text, numeric, text, uuid, date, text), public.gift_card_check(uuid, text), public.gift_card_active(uuid, boolean),
  public.pos_sale_gift(uuid, uuid, jsonb, numeric, numeric, jsonb, text, numeric) to authenticated;

-- ================= 3. workplace safety =================
create table if not exists public.safety_incidents (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid references public.employees(id) on delete cascade,             -- empty for a near miss or damage with nobody hurt
  occurred_on date not null,
  place text check (length(place) <= 200),
  kind text not null check (kind in ('injury', 'near_miss', 'illness', 'damage')),
  severity text not null default 'first_aid' check (severity in ('first_aid', 'medical', 'lost_time', 'serious')),
  description text not null check (length(description) between 3 and 2000),
  cause text check (length(cause) <= 1000),
  action text check (length(action) <= 1000),
  action_owner text check (length(action_owner) <= 100),
  action_due date,
  days_lost int not null default 0 check (days_lost >= 0),
  told_employer_on date,
  gosi_reported_on date,
  status text not null default 'open' check (status in ('open', 'closed')),
  closed_on date,
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid());
create table if not exists public.ppe_issues (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  item text not null check (length(item) between 1 and 100),
  qty int not null default 1 check (qty > 0),
  size text check (length(size) <= 20),
  issued_on date not null default current_date,
  replace_on date,
  returned_on date,
  note text check (length(note) <= 300),
  created_at timestamptz not null default now());
create index if not exists safety_incidents_company_id_fk on public.safety_incidents(company_id);
create index if not exists safety_incidents_employee_id_fk on public.safety_incidents(employee_id);
create index if not exists ppe_issues_company_id_fk on public.ppe_issues(company_id);
create index if not exists ppe_issues_employee_id_fk on public.ppe_issues(employee_id);
alter table public.safety_incidents enable row level security;
alter table public.ppe_issues enable row level security;
drop policy if exists si_rw on public.safety_incidents;
create policy si_rw on public.safety_incidents for all
  using ((employee_id is null or public.emp_branch_ok(company_id, employee_id)) and (public.has_role(company_id, array['owner','admin','hr']) or public.fin_can(company_id, 'hr_emp')))
  with check ((employee_id is null or (public.emp_branch_ok(company_id, employee_id) and exists(select 1 from public.employees e where e.id = employee_id and e.company_id = safety_incidents.company_id)))
    and (public.has_role(company_id, array['owner','admin','hr']) or public.fin_can(company_id, 'hr_emp')));
drop policy if exists ppe_rw on public.ppe_issues;
create policy ppe_rw on public.ppe_issues for all
  using (public.emp_branch_ok(company_id, employee_id) and (public.has_role(company_id, array['owner','admin','hr']) or public.fin_can(company_id, 'hr_emp')))
  with check (public.emp_branch_ok(company_id, employee_id) and exists(select 1 from public.employees e where e.id = employee_id and e.company_id = ppe_issues.company_id)
    and (public.has_role(company_id, array['owner','admin','hr']) or public.fin_can(company_id, 'hr_emp')));
revoke all on public.safety_incidents, public.ppe_issues from anon;
grant select, insert, update, delete on public.safety_incidents, public.ppe_issues to authenticated;

-- ================= 4. internal audit and risks =================
create table if not exists public.risks (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(title) between 2 and 200),
  category text not null default 'operational' check (category in ('strategic', 'financial', 'operational', 'compliance', 'it', 'people', 'safety', 'reputation')),
  description text check (length(description) <= 2000),
  likelihood int not null check (likelihood between 1 and 5),
  impact int not null check (impact between 1 and 5),
  owner text check (length(owner) <= 100),
  controls text check (length(controls) <= 2000),
  treatment text not null default 'reduce' check (treatment in ('reduce', 'accept', 'transfer', 'avoid')),
  action text check (length(action) <= 2000),
  due date,
  review_on date,
  status text not null default 'open' check (status in ('open', 'closed')),
  created_at timestamptz not null default now());
create table if not exists public.audit_engagements (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(title) between 2 and 200),
  area text check (length(area) <= 100),
  scope text check (length(scope) <= 2000),
  auditor text check (length(auditor) <= 100),
  planned_on date,
  status text not null default 'planned' check (status in ('planned', 'fieldwork', 'reported', 'closed')),
  conclusion text check (length(conclusion) <= 2000),
  created_at timestamptz not null default now());
create table if not exists public.audit_findings (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  engagement_id uuid not null references public.audit_engagements(id) on delete cascade,
  risk_id uuid references public.risks(id) on delete set null,
  title text not null check (length(title) between 2 and 200),
  detail text check (length(detail) <= 2000),
  rating text not null default 'medium' check (rating in ('high', 'medium', 'low')),
  recommendation text check (length(recommendation) <= 2000),
  owner text check (length(owner) <= 100),
  response text check (length(response) <= 2000),
  due date,
  status text not null default 'open' check (status in ('open', 'in_progress', 'closed')),
  closed_on date,
  created_at timestamptz not null default now());
create index if not exists risks_company_id_fk on public.risks(company_id);
create index if not exists audit_engagements_company_id_fk on public.audit_engagements(company_id);
create index if not exists audit_findings_company_id_fk on public.audit_findings(company_id);
create index if not exists audit_findings_engagement_id_fk on public.audit_findings(engagement_id);
create index if not exists audit_findings_risk_id_fk on public.audit_findings(risk_id);
alter table public.risks enable row level security;
alter table public.audit_engagements enable row level security;
alter table public.audit_findings enable row level security;
drop policy if exists risk_rw on public.risks;
create policy risk_rw on public.risks for all using (public.has_role(company_id, array['owner','admin'])) with check (public.has_role(company_id, array['owner','admin']));
drop policy if exists aue_rw on public.audit_engagements;
create policy aue_rw on public.audit_engagements for all using (public.has_role(company_id, array['owner','admin'])) with check (public.has_role(company_id, array['owner','admin']));
drop policy if exists auf_rw on public.audit_findings;
create policy auf_rw on public.audit_findings for all using (public.has_role(company_id, array['owner','admin']))
  with check (public.has_role(company_id, array['owner','admin'])
    and exists(select 1 from public.audit_engagements a where a.id = engagement_id and a.company_id = audit_findings.company_id)
    and (risk_id is null or exists(select 1 from public.risks r where r.id = risk_id and r.company_id = audit_findings.company_id)));
revoke all on public.risks, public.audit_engagements, public.audit_findings from anon;
grant select, insert, update, delete on public.risks, public.audit_engagements, public.audit_findings to authenticated;
notify pgrst, 'reload schema';
