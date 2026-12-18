-- 0291: «الشؤون القانونية», the gaps of the department review (General Counsel's list, 2026-12-18), built on 0226 / 0233 / 0237 / 0241:
--  1. documents of a case, a legal request, a matter, a power of attorney, an entity, an IP right, a notice, an obligation, a hold or
--     an execution: one file table in Waad's private store (`legal_files`, the same rules as every file: moved to Storage, counted in the
--     company's allowance, versions by title);
--  2. non-litigation matters (transactions, incorporations, licences, internal investigations…) with tasks, owners, hours and costs;
--  3. one compliance / legal calendar: periodic obligations (owner, repeat, staged reminders, proof of completion) together with the
--     hearings, powers of attorney, contract obligations, company documents, IP renewals, notices and matter tasks already in Waad;
--  4. the legal entities register: capital, shareholders / partners and their shares, managers and signatories with their limits,
--     beneficial owners, the articles and their amendments. Waad states no legal requirement for the beneficial-owner register (the
--     Companies Law and its regulations, Ministry of Commerce — to verify): the fields are a record the company keeps;
--  5. the intellectual property register (trademarks, patents, designs, copyright, domains) with renewal reminders;
--  6. legal hold: records of named employees, customers / suppliers, a case or a matter (optionally within dates) cannot be deleted
--     while the hold is active, the automatic retention runs pause, and the custodians named get a preservation notice to acknowledge;
--  7. a conflict-of-interest check of a counterparty against customers, suppliers, related parties, past cases, the entities'
--     shareholders and managers, and staff;
--  8. self-service templates: the legal team writes and approves NDA / notice / authorisation templates with fields; any member fills
--     the fields and prints; a changed text goes to legal review as a legal request (a locked template cannot be changed);
--  9. contract versions during negotiation (ours / theirs), comments, and the deviation of each clause from the approved library text
--     (the text comparison itself is app/src/legaldiff.js, a pure function with tests);
-- 10. the register of formal notices in and out (date, method, proof, the response date the user sets, the response);
-- 11. legal spend and exposure for the board and the audit committee;
-- 12. enforcement and collection: execution requests of a case, partial collections posted as customer receipts, write-off through
--     the existing bad-debt write-off;
-- 13. labour cases: the employee's defence file and the amicable-settlement stage (every step and date is the user's; the stages of
--     the Ministry's amicable settlement are to verify on the official source);
-- 14. powers of attorney linked to the cases / contracts / matters they are used in; a revoked or expired one cannot be used and an
--     open case relying on one is flagged.
-- Waad states no legal deadline (appeal / objection / response periods): every date is entered by the user.
-- Rules check sets once per query (0219): legal_dept_cos() = the user's companies where he is owner/admin or on the legal team and the
-- plan has the legal department («ريادة» and above, 0242).

/* ================= links: every row of this migration points only inside its own company ================= */
create or replace function public.legal_link_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare j jsonb := to_jsonb(new); co uuid := new.company_id;
begin
  if j ? 'party_id' and j->>'party_id' is not null and not exists(select 1 from public.parties where id = (j->>'party_id')::uuid and company_id = co) then raise exception 'الطرف ليس في منشأتك'; end if;
  if j ? 'employee_id' and j->>'employee_id' is not null and not exists(select 1 from public.employees where id = (j->>'employee_id')::uuid and company_id = co) then raise exception 'الموظف ليس في منشأتك'; end if;
  if j ? 'case_id' and j->>'case_id' is not null and not exists(select 1 from public.legal_cases where id = (j->>'case_id')::uuid and company_id = co) then raise exception 'القضية ليست في منشأتك'; end if;
  if j ? 'matter_id' and j->>'matter_id' is not null and not exists(select 1 from public.legal_matters where id = (j->>'matter_id')::uuid and company_id = co) then raise exception 'المسألة ليست في منشأتك'; end if;
  if j ? 'agreement_id' and j->>'agreement_id' is not null and not exists(select 1 from public.agreements where id = (j->>'agreement_id')::uuid and company_id = co) then raise exception 'العقد ليس في منشأتك'; end if;
  if j ? 'entity_id' and j->>'entity_id' is not null and not exists(select 1 from public.legal_entities where id = (j->>'entity_id')::uuid and company_id = co) then raise exception 'الكيان ليس في منشأتك'; end if;
  if j ? 'poa_id' and j->>'poa_id' is not null and not exists(select 1 from public.legal_poas where id = (j->>'poa_id')::uuid and company_id = co) then raise exception 'الوكالة ليست في منشأتك'; end if;
  if j ? 'execution_id' and j->>'execution_id' is not null and not exists(select 1 from public.legal_executions where id = (j->>'execution_id')::uuid and company_id = co) then raise exception 'طلب التنفيذ ليس في منشأتك'; end if;
  if j ? 'owner_user' and j->>'owner_user' is not null and not exists(select 1 from public.members where user_id = (j->>'owner_user')::uuid and company_id = co) then raise exception 'المستخدم ليس في منشأتك'; end if;
  if j ? 'assignee_user' and j->>'assignee_user' is not null and not exists(select 1 from public.members where user_id = (j->>'assignee_user')::uuid and company_id = co) then raise exception 'المستخدم ليس في منشأتك'; end if;
  return new;
end $$;
revoke all on function public.legal_link_guard() from public, anon, authenticated;

/* ================= 2. matters (before the files, which may belong to one) ================= */
create table if not exists public.legal_matters (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  title text not null check (length(btrim(title)) between 3 and 200),
  kind text not null default 'other' check (kind in ('transaction','incorporation','licensing','investigation','restructuring','regulatory','ip','employment','real_estate','other')),
  status text not null default 'open' check (status in ('open','on_hold','closed')),
  priority text not null default 'normal' check (priority in ('low','normal','high')),
  description text check (length(description) <= 4000),
  owner_user uuid, lead_lawyer text check (length(lead_lawyer) <= 150), firm text check (length(firm) <= 150),
  budget numeric(14,2) check (budget is null or budget >= 0),
  opened_on date not null default current_date, target_on date, closed_on date,
  outcome text check (length(outcome) <= 2000),
  employee_id uuid references public.employees(id) on delete set null,
  party_id uuid references public.parties(id) on delete set null,
  counterparty text check (length(counterparty) <= 200),
  conflict_checked_at timestamptz, conflict_hits int,
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
create table if not exists public.legal_matter_tasks (
  id uuid primary key default gen_random_uuid(),
  matter_id uuid not null references public.legal_matters(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(btrim(title)) between 2 and 200),
  assignee_user uuid, assignee_name text check (length(assignee_name) <= 150),
  due_on date,
  status text not null default 'open' check (status in ('open','done','cancelled')),
  done_on date, sort int not null default 0,
  created_at timestamptz not null default now()
);
-- hours and costs on a matter or a case (internal time, or an outside firm's invoice)
create table if not exists public.legal_time (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  matter_id uuid references public.legal_matters(id) on delete cascade,
  case_id uuid references public.legal_cases(id) on delete cascade,
  kind text not null default 'internal' check (kind in ('internal','external')),
  worked_on date not null default current_date,
  person text check (length(person) <= 150),
  firm text check (length(firm) <= 150),
  hours numeric(6,2) check (hours is null or (hours > 0 and hours <= 24)),
  amount numeric(14,2) check (amount is null or amount >= 0),
  invoice_no text check (length(invoice_no) <= 60),
  description text check (length(description) <= 500),
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  check ((matter_id is null) <> (case_id is null)),
  check (hours is not null or amount is not null)
);
create index if not exists legal_matters_co on public.legal_matters(company_id, status);
create index if not exists legal_matters_emp on public.legal_matters(employee_id);
create index if not exists legal_matters_party on public.legal_matters(party_id);
create index if not exists legal_matter_tasks_m on public.legal_matter_tasks(matter_id);
create index if not exists legal_matter_tasks_co on public.legal_matter_tasks(company_id, status, due_on);
create index if not exists legal_time_co on public.legal_time(company_id, worked_on);
create index if not exists legal_time_m on public.legal_time(matter_id);
create index if not exists legal_time_c on public.legal_time(case_id);

create or replace function public.legal_matters_no() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' and (new.no is null or btrim(new.no) = '') then new.no := public.next_doc_no(new.company_id, 'MAT'); end if;
  if new.status = 'closed' and new.closed_on is null then new.closed_on := public.riyadh_today(); end if;
  if new.status <> 'closed' then new.closed_on := null; end if;
  return new;
end $$;
drop trigger if exists legal_matters_no on public.legal_matters;
create trigger legal_matters_no before insert or update on public.legal_matters for each row execute function public.legal_matters_no();
create or replace function public.legal_task_done() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'done' and new.done_on is null then new.done_on := public.riyadh_today(); end if;
  if new.status <> 'done' then new.done_on := null; end if;
  return new;
end $$;
drop trigger if exists legal_task_done on public.legal_matter_tasks;
create trigger legal_task_done before insert or update on public.legal_matter_tasks for each row execute function public.legal_task_done();
revoke all on function public.legal_matters_no(), public.legal_task_done() from public, anon, authenticated;

/* ================= 4. legal entities ================= */
create table if not exists public.legal_entities (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  is_self boolean not null default false,
  name text not null check (length(btrim(name)) between 2 and 200),
  name_en text check (length(name_en) <= 200),
  legal_form text not null default 'llc' check (legal_form in ('llc','sole_llc','closed_jsc','listed_jsc','simple_jsc','sole','partnership','foreign_branch','nonprofit','other')),
  cr_no text check (length(cr_no) <= 30), unified_no text check (length(unified_no) <= 30),
  cr_issued_on date, cr_expires_on date, incorporated_on date,
  capital numeric(18,2) check (capital is null or capital >= 0),
  paid_capital numeric(18,2) check (paid_capital is null or paid_capital >= 0),
  shares_count bigint check (shares_count is null or shares_count > 0),
  country text not null default 'SA' check (length(country) between 2 and 60),
  address text check (length(address) <= 300),
  status text not null default 'active' check (status in ('active','dormant','liquidating','dissolved')),
  notes text check (length(notes) <= 2000),
  created_at timestamptz not null default now(),
  check (paid_capital is null or capital is null or paid_capital <= capital)
);
create unique index if not exists legal_entities_self on public.legal_entities(company_id) where is_self;
create table if not exists public.legal_entity_people (
  id uuid primary key default gen_random_uuid(),
  entity_id uuid not null references public.legal_entities(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  role text not null check (role in ('shareholder','partner','manager','director','chair','ceo','signatory','beneficial_owner','secretary','auditor')),
  name text not null check (length(btrim(name)) between 2 and 200),
  id_no text check (length(id_no) <= 40),
  nationality text check (length(nationality) <= 60),
  share_pct numeric(7,4) check (share_pct is null or (share_pct > 0 and share_pct <= 100)),
  shares bigint check (shares is null or shares > 0),
  authority text check (length(authority) <= 1000),
  limit_amount numeric(18,2) check (limit_amount is null or limit_amount >= 0),
  from_on date, to_on date,
  notes text check (length(notes) <= 1000),
  created_at timestamptz not null default now(),
  check (to_on is null or from_on is null or to_on >= from_on)
);
create table if not exists public.legal_entity_events (
  id uuid primary key default gen_random_uuid(),
  entity_id uuid not null references public.legal_entities(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null default 'other' check (kind in ('incorporation','articles_amendment','capital_change','share_transfer','manager_change','name_change','address_change','branch_opened','branch_closed','dissolution','other')),
  on_date date not null,
  title text not null check (length(btrim(title)) between 2 and 200),
  description text check (length(description) <= 4000),
  resolution_ref text check (length(resolution_ref) <= 100),
  created_at timestamptz not null default now()
);
create index if not exists legal_entities_co on public.legal_entities(company_id);
create index if not exists legal_entity_people_e on public.legal_entity_people(entity_id);
create index if not exists legal_entity_people_co on public.legal_entity_people(company_id);
create index if not exists legal_entity_events_e on public.legal_entity_events(entity_id, on_date);
create index if not exists legal_entity_events_co on public.legal_entity_events(company_id);
-- shareholders / partners of one entity hold at most 100% at any one time (those still holding: no end date, or one in the future)
create or replace function public.legal_entity_shares_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare tot numeric;
begin
  if not exists(select 1 from public.legal_entities where id = new.entity_id and company_id = new.company_id) then raise exception 'الكيان ليس في منشأتك'; end if;
  if new.role in ('shareholder','partner') and new.share_pct is not null and (new.to_on is null or new.to_on >= public.riyadh_today()) then
    select coalesce(sum(share_pct), 0) into tot from public.legal_entity_people
     where entity_id = new.entity_id and role in ('shareholder','partner') and id <> new.id and (to_on is null or to_on >= public.riyadh_today());
    if tot + new.share_pct > 100.00005 then raise exception 'مجموع حصص الشركاء يتجاوز 100٪ (المسجل %٪)', round(tot, 4); end if;
  end if;
  return new;
end $$;
drop trigger if exists legal_entity_shares_guard on public.legal_entity_people;
create trigger legal_entity_shares_guard before insert or update on public.legal_entity_people for each row execute function public.legal_entity_shares_guard();
revoke all on function public.legal_entity_shares_guard() from public, anon, authenticated;

/* ================= 5. intellectual property ================= */
create table if not exists public.legal_ip (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null default 'trademark' check (kind in ('trademark','patent','design','copyright','domain','trade_secret','other')),
  title text not null check (length(btrim(title)) between 2 and 200),
  entity_id uuid references public.legal_entities(id) on delete set null,
  owner_name text check (length(owner_name) <= 200),
  filing_no text check (length(filing_no) <= 60), reg_no text check (length(reg_no) <= 60),
  classes text check (length(classes) <= 200),
  country text not null default 'SA' check (length(country) between 2 and 60),
  authority text check (length(authority) <= 150),
  filed_on date, registered_on date, expires_on date,
  remind_days int not null default 90 check (remind_days between 0 and 730),
  status text not null default 'filed' check (status in ('draft','filed','published','registered','opposed','expired','abandoned','rejected')),
  opposition text check (length(opposition) <= 2000),
  agent text check (length(agent) <= 150),
  notes text check (length(notes) <= 2000),
  created_at timestamptz not null default now()
);
create index if not exists legal_ip_co on public.legal_ip(company_id, expires_on);
create index if not exists legal_ip_ent on public.legal_ip(entity_id);

/* ================= 3. compliance calendar: periodic obligations ================= */
create table if not exists public.legal_obligations (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(btrim(title)) between 3 and 200),
  category text not null default 'other' check (category in ('license','filing','trademark','registration','tax','labor','commercial','municipal','other')),
  authority text check (length(authority) <= 150),
  entity_id uuid references public.legal_entities(id) on delete set null,
  ref_no text check (length(ref_no) <= 80),
  owner_user uuid, owner_name text check (length(owner_name) <= 150),
  due_on date not null,
  every_months int check (every_months is null or every_months between 1 and 60),
  remind_days int[] not null default '{30,7,1}',
  status text not null default 'open' check (status in ('open','done','skipped')),
  done_on date, done_note text check (length(done_note) <= 1000), done_by_name text,
  notes text check (length(notes) <= 1000),
  created_at timestamptz not null default now()
);
create index if not exists legal_obligations_co on public.legal_obligations(company_id, status, due_on);
create index if not exists legal_obligations_ent on public.legal_obligations(entity_id);
create or replace function public.legal_obligations_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if coalesce(cardinality(new.remind_days), 0) > 6 or exists(select 1 from unnest(coalesce(new.remind_days, '{}')) d where d is null or d < 0 or d > 365) then
    raise exception 'أيام التذكير بين 0 و365 يوما، ستة تذكيرات على الأكثر'; end if;
  new.remind_days := array(select distinct d from unnest(new.remind_days) d order by d desc);
  if tg_op = 'INSERT' then new.status := 'open'; new.done_on := null; new.done_note := null; new.done_by_name := null; end if;   -- closed only through legal_obligation_done (proof)
  if tg_op = 'UPDATE' and coalesce(current_setting('waad.legal_ob', true), '') <> '1' then
    if old.status <> 'open' then raise exception 'الالتزام مغلق'; end if;
    if new.status <> old.status then raise exception 'سجّل الإنجاز من زر «تم» مع الدليل'; end if;
  end if;
  return new;
end $$;
drop trigger if exists legal_obligations_guard on public.legal_obligations;
create trigger legal_obligations_guard before insert or update on public.legal_obligations for each row execute function public.legal_obligations_guard();
revoke all on function public.legal_obligations_guard() from public, anon, authenticated;

/* ================= 10. formal notices in and out ================= */
create table if not exists public.legal_notices (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  direction text not null default 'out' check (direction in ('in','out')),
  subject text not null check (length(btrim(subject)) between 3 and 200),
  counterparty text check (length(counterparty) <= 200),
  party_id uuid references public.parties(id) on delete set null,
  employee_id uuid references public.employees(id) on delete set null,
  agreement_id uuid references public.agreements(id) on delete set null,
  case_id uuid references public.legal_cases(id) on delete set null,
  matter_id uuid references public.legal_matters(id) on delete set null,
  notice_date date not null,
  method text not null default 'registered_mail' check (method in ('najiz','registered_mail','courier','email','hand','notary','other')),
  proof_ref text check (length(proof_ref) <= 150),
  body text check (length(body) <= 8000),
  response_due date,
  responded_on date, response text check (length(response) <= 4000),
  status text not null default 'open' check (status in ('open','responded','closed')),
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
create index if not exists legal_notices_co on public.legal_notices(company_id, status);
create index if not exists legal_notices_party on public.legal_notices(party_id);
create index if not exists legal_notices_emp on public.legal_notices(employee_id);
create index if not exists legal_notices_ag on public.legal_notices(agreement_id);
create index if not exists legal_notices_case on public.legal_notices(case_id);
create index if not exists legal_notices_m on public.legal_notices(matter_id);
create or replace function public.legal_notices_no() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' and (new.no is null or btrim(new.no) = '') then new.no := public.next_doc_no(new.company_id, 'LN'); end if;
  if new.status = 'responded' and new.responded_on is null then new.responded_on := public.riyadh_today(); end if;
  return new;
end $$;
drop trigger if exists legal_notices_no on public.legal_notices;
create trigger legal_notices_no before insert or update on public.legal_notices for each row execute function public.legal_notices_no();
revoke all on function public.legal_notices_no() from public, anon, authenticated;

/* ================= 12. enforcement and collection ================= */
create table if not exists public.legal_executions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  case_id uuid not null references public.legal_cases(id) on delete cascade,
  no text not null,
  exec_no text check (length(exec_no) <= 80),
  court text check (length(court) <= 200),
  filed_on date,
  amount_due numeric(16,2) not null check (amount_due > 0),
  status text not null default 'filed' check (status in ('filed','in_progress','partially_collected','collected','closed','failed')),
  closed_on date,
  notes text check (length(notes) <= 2000),
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
create table if not exists public.legal_collections (
  id uuid primary key default gen_random_uuid(),
  execution_id uuid not null references public.legal_executions(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null default 'collection' check (kind in ('collection','writeoff')),
  received_on date not null,
  amount numeric(16,2) not null check (amount > 0),
  ref text check (length(ref) <= 100),
  payment_id uuid references public.payments(id) on delete set null,
  invoice_id uuid references public.sales_invoices(id) on delete set null,
  note text check (length(note) <= 500),
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists legal_executions_co on public.legal_executions(company_id, status);
create index if not exists legal_executions_case on public.legal_executions(case_id);
create index if not exists legal_collections_ex on public.legal_collections(execution_id);
create index if not exists legal_collections_co on public.legal_collections(company_id);
create index if not exists legal_collections_pay on public.legal_collections(payment_id);
create index if not exists legal_collections_inv on public.legal_collections(invoice_id);
create or replace function public.legal_executions_no() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' and (new.no is null or btrim(new.no) = '') then new.no := public.next_doc_no(new.company_id, 'EXE'); end if;
  if new.status in ('collected','closed','failed') and new.closed_on is null then new.closed_on := public.riyadh_today(); end if;
  return new;
end $$;
drop trigger if exists legal_executions_no on public.legal_executions;
create trigger legal_executions_no before insert or update on public.legal_executions for each row execute function public.legal_executions_no();
revoke all on function public.legal_executions_no() from public, anon, authenticated;

/* ================= 14. powers of attorney: where each is used ================= */
create table if not exists public.legal_poa_uses (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  poa_id uuid not null references public.legal_poas(id) on delete cascade,
  case_id uuid references public.legal_cases(id) on delete cascade,
  agreement_id uuid references public.agreements(id) on delete cascade,
  matter_id uuid references public.legal_matters(id) on delete cascade,
  used_on date not null default current_date,
  note text check (length(note) <= 300),
  created_at timestamptz not null default now(),
  check (num_nonnulls(case_id, agreement_id, matter_id) = 1)
);
create index if not exists legal_poa_uses_co on public.legal_poa_uses(company_id);
create index if not exists legal_poa_uses_poa on public.legal_poa_uses(poa_id);
create index if not exists legal_poa_uses_case on public.legal_poa_uses(case_id);
create index if not exists legal_poa_uses_ag on public.legal_poa_uses(agreement_id);
create index if not exists legal_poa_uses_m on public.legal_poa_uses(matter_id);
create or replace function public.legal_poa_use_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare p public.legal_poas;
begin
  select * into p from public.legal_poas where id = new.poa_id and company_id = new.company_id;
  if not found then raise exception 'الوكالة ليست في منشأتك'; end if;
  if p.status <> 'active' then raise exception 'الوكالة ملغاة أو منتهية ولا تُستخدم'; end if;
  if p.expires_on is not null and p.expires_on < new.used_on then raise exception 'الوكالة منتهية في %', p.expires_on; end if;
  if p.issued_on is not null and p.issued_on > new.used_on then raise exception 'تاريخ الاستخدام قبل إصدار الوكالة'; end if;
  return new;
end $$;
drop trigger if exists legal_poa_use_guard on public.legal_poa_uses;
create trigger legal_poa_use_guard before insert or update on public.legal_poa_uses for each row execute function public.legal_poa_use_guard();
revoke all on function public.legal_poa_use_guard() from public, anon, authenticated;

/* ================= 13. labour cases and the result of every case ================= */
alter table public.legal_cases add column if not exists result text check (result is null or result in ('won','lost','partial','settled','withdrawn','dismissed'));
alter table public.legal_cases add column if not exists amicable_ref text check (amicable_ref is null or length(amicable_ref) <= 80);
alter table public.legal_cases add column if not exists amicable_filed_on date;
alter table public.legal_cases add column if not exists amicable_result text check (amicable_result is null or amicable_result in ('pending','settled','not_settled','referred','withdrawn'));
alter table public.legal_cases add column if not exists amicable_closed_on date;
alter table public.legal_cases add column if not exists amicable_notes text check (amicable_notes is null or length(amicable_notes) <= 2000);
alter table public.legal_cases add column if not exists conflict_checked_at timestamptz;
alter table public.legal_cases add column if not exists conflict_hits int;
-- a case settled or closed records its day (the average duration in the report needs it)
create or replace function public.legal_cases_close() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status in ('settled','closed') and new.closed_on is null then new.closed_on := public.riyadh_today(); end if;
  if new.status not in ('settled','closed') then new.closed_on := null; end if;
  return new;
end $$;
drop trigger if exists legal_cases_close on public.legal_cases;
create trigger legal_cases_close before insert or update of status, closed_on on public.legal_cases for each row execute function public.legal_cases_close();
revoke all on function public.legal_cases_close() from public, anon, authenticated;

/* ================= 6. legal hold ================= */
create table if not exists public.legal_holds (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  title text not null check (length(btrim(title)) between 3 and 200),
  reason text check (length(reason) <= 2000),
  custodian_note text check (length(custodian_note) <= 2000),
  case_id uuid references public.legal_cases(id) on delete set null,
  matter_id uuid references public.legal_matters(id) on delete set null,
  employee_ids uuid[] not null default '{}',
  party_ids uuid[] not null default '{}',
  date_from date, date_to date,
  pause_retention boolean not null default true,
  status text not null default 'active' check (status in ('active','released')),
  issued_by_name text, issued_at timestamptz not null default now(),
  released_at timestamptz, released_by_name text, release_note text check (length(release_note) <= 1000),
  unique (company_id, no),
  check (date_to is null or date_from is null or date_to >= date_from)
);
create table if not exists public.legal_hold_notices (
  id uuid primary key default gen_random_uuid(),
  hold_id uuid not null references public.legal_holds(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  title text not null, instructions text,
  notified_at timestamptz not null default now(),
  acknowledged_at timestamptz,
  released_at timestamptz,
  unique (hold_id, employee_id)
);
create index if not exists legal_holds_co on public.legal_holds(company_id, status);
create index if not exists legal_holds_case on public.legal_holds(case_id);
create index if not exists legal_holds_m on public.legal_holds(matter_id);
create index if not exists legal_hold_notices_co on public.legal_hold_notices(company_id);
create index if not exists legal_hold_notices_emp on public.legal_hold_notices(employee_id);

/* ================= 1. documents ================= */
create table if not exists public.legal_files (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  parent_kind text not null check (parent_kind in ('case','request','matter','poa','entity','ip','notice','obligation','hold','execution')),
  parent_id uuid not null,
  doc_type text not null default 'other' check (doc_type in ('pleading','memo','judgment','poa','evidence','contract','correspondence','certificate','articles','proof','other')),
  title text not null check (length(btrim(title)) between 2 and 200),
  version int not null default 1,
  note text check (length(note) <= 500),
  file_name text not null check (length(file_name) between 1 and 200),
  mime text check (length(mime) <= 120),
  data text check (data is null or length(data) <= 21000000),
  size int, path text,
  author text check (length(author) <= 150),
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists legal_files_co on public.legal_files(company_id);
create index if not exists legal_files_parent on public.legal_files(parent_kind, parent_id, created_at);
create unique index if not exists legal_files_path on public.legal_files(path) where path is not null;
create index if not exists legal_files_to_move on public.legal_files(id) where data is not null;
-- the parent must be of the same company; a legal request's requester may add files to his own open request; versions by title
create or replace function public.legal_files_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare ok boolean; r public.legal_requests;
begin
  if new.parent_kind = 'request' then
    select * into r from public.legal_requests where id = new.parent_id and company_id = new.company_id;
    if not found then raise exception 'الطلب ليس في منشأتك'; end if;
    if r.status = 'closed' then raise exception 'الطلب مغلق'; end if;
    if new.company_id not in (select public.legal_dept_cos()) and r.requester is distinct from (select auth.uid()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  else
    execute format('select exists(select 1 from public.%I where id = $1 and company_id = $2)',
      case new.parent_kind when 'case' then 'legal_cases' when 'matter' then 'legal_matters' when 'poa' then 'legal_poas' when 'entity' then 'legal_entities'
        when 'ip' then 'legal_ip' when 'notice' then 'legal_notices' when 'obligation' then 'legal_obligations' when 'hold' then 'legal_holds' else 'legal_executions' end)
      into ok using new.parent_id, new.company_id;
    if not ok then raise exception 'السجل ليس في منشأتك'; end if;
  end if;
  new.title := btrim(new.title);
  select coalesce(max(version), 0) + 1 into new.version from public.legal_files where parent_kind = new.parent_kind and parent_id = new.parent_id and lower(title) = lower(new.title);
  new.created_by := auth.uid(); new.created_at := now();
  new.author := coalesce(public.signer_name(new.company_id), new.author);
  if (select count(*) from public.legal_files where company_id = new.company_id and created_by = auth.uid() and created_at > now() - interval '1 hour') >= 60 then raise exception 'ملفات كثيرة، حاول لاحقا'; end if;
  return new;
end $$;
drop trigger if exists ab_legal_files_guard on public.legal_files;   -- after aa_file_size (name order), before files_quota
create trigger ab_legal_files_guard before insert on public.legal_files for each row execute function public.legal_files_guard();
revoke all on function public.legal_files_guard() from public, anon, authenticated;

/* ================= 8. self-service templates ================= */
create table if not exists public.legal_templates (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(btrim(title)) between 3 and 150),
  kind text not null default 'other' check (kind in ('nda','notice','authorization','letter','undertaking','agreement','other')),
  description text check (length(description) <= 500),
  body text not null check (length(btrim(body)) between 20 and 20000),
  fields jsonb not null default '[]' check (jsonb_typeof(fields) = 'array' and jsonb_array_length(fields) <= 30),
  locked boolean not null default true,
  status text not null default 'draft' check (status in ('draft','approved','retired')),
  version int not null default 1,
  approved_by_name text, approved_at timestamptz,
  created_at timestamptz not null default now()
);
create table if not exists public.legal_docs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  template_id uuid references public.legal_templates(id) on delete set null,
  template_version int,
  title text not null,
  requester uuid not null default auth.uid(), requester_name text,
  vals jsonb not null default '{}',
  body text not null check (length(body) <= 40000),
  changed boolean not null default false,
  status text not null default 'ready' check (status in ('ready','review','approved','rejected')),
  legal_request_id uuid references public.legal_requests(id) on delete set null,
  review_note text check (length(review_note) <= 2000),
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
create index if not exists legal_templates_co on public.legal_templates(company_id, status);
create index if not exists legal_docs_co on public.legal_docs(company_id, status);
create index if not exists legal_docs_req on public.legal_docs(requester);
create index if not exists legal_docs_tpl on public.legal_docs(template_id);
create index if not exists legal_docs_lr on public.legal_docs(legal_request_id);
-- fields: [{"k":"party","l":"اسم الطرف","req":true,"type":"text|date|number|long"}]; keys are latin letters, digits and _
create or replace function public.legal_templates_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare f jsonb;
begin
  for f in select * from jsonb_array_elements(new.fields) loop
    if jsonb_typeof(f) <> 'object' or coalesce(f->>'k', '') !~ '^[a-z][a-z0-9_]{0,29}$' or length(btrim(coalesce(f->>'l', ''))) not between 1 and 100
       or coalesce(f->>'type', 'text') not in ('text','date','number','long') then raise exception 'حقل غير صالح في القالب: %', coalesce(f->>'k', '?'); end if;
  end loop;
  if (select count(distinct x->>'k') from jsonb_array_elements(new.fields) x) <> jsonb_array_length(new.fields) then raise exception 'اسم الحقل مكرر في القالب'; end if;
  if tg_op = 'UPDATE' and old.status = 'approved' and (new.body is distinct from old.body or new.fields is distinct from old.fields or new.title is distinct from old.title or new.locked is distinct from old.locked) then
    new.status := 'draft'; new.version := old.version + 1; new.approved_by_name := null; new.approved_at := null;   -- an edited template needs approval again
  end if;
  if tg_op = 'INSERT' then new.status := 'draft'; new.version := 1; new.approved_by_name := null; new.approved_at := null; end if;
  if tg_op = 'UPDATE' and new.status = 'approved' and old.status <> 'approved' and coalesce(current_setting('waad.legal_tpl', true), '') <> '1' then
    raise exception 'يُعتمد القالب من زر «اعتماد»'; end if;
  return new;
end $$;
drop trigger if exists legal_templates_guard on public.legal_templates;
create trigger legal_templates_guard before insert or update on public.legal_templates for each row execute function public.legal_templates_guard();
revoke all on function public.legal_templates_guard() from public, anon, authenticated;

/* ================= 9. contract versions and comments ================= */
create table if not exists public.agreement_versions (
  id uuid primary key default gen_random_uuid(),
  agreement_id uuid not null references public.agreements(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  version int not null,
  source text not null default 'ours' check (source in ('ours','theirs')),
  body text not null check (length(body) between 1 and 200000),
  hash text not null,
  note text check (length(note) <= 500),
  author_name text,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  unique (agreement_id, version)
);
create table if not exists public.agreement_comments (
  id uuid primary key default gen_random_uuid(),
  agreement_id uuid not null references public.agreements(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  version_id uuid references public.agreement_versions(id) on delete cascade,
  side text not null default 'ours' check (side in ('ours','theirs')),
  clause_ref text check (length(clause_ref) <= 100),
  body text not null check (length(btrim(body)) between 2 and 4000),
  author_name text,
  resolved boolean not null default false,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists agreement_versions_ag on public.agreement_versions(agreement_id, version);
create index if not exists agreement_versions_co on public.agreement_versions(company_id);
create index if not exists agreement_comments_ag on public.agreement_comments(agreement_id, created_at);
create index if not exists agreement_comments_co on public.agreement_comments(company_id);
create index if not exists agreement_comments_v on public.agreement_comments(version_id);

/* ================= RLS ================= */
alter table public.legal_matters enable row level security;
alter table public.legal_matter_tasks enable row level security;
alter table public.legal_time enable row level security;
alter table public.legal_entities enable row level security;
alter table public.legal_entity_people enable row level security;
alter table public.legal_entity_events enable row level security;
alter table public.legal_ip enable row level security;
alter table public.legal_obligations enable row level security;
alter table public.legal_notices enable row level security;
alter table public.legal_executions enable row level security;
alter table public.legal_collections enable row level security;
alter table public.legal_poa_uses enable row level security;
alter table public.legal_holds enable row level security;
alter table public.legal_hold_notices enable row level security;
alter table public.legal_files enable row level security;
alter table public.legal_templates enable row level security;
alter table public.legal_docs enable row level security;
alter table public.agreement_versions enable row level security;
alter table public.agreement_comments enable row level security;
do $$
declare t text;
begin
  foreach t in array array['legal_matters','legal_matter_tasks','legal_time','legal_entities','legal_entity_people','legal_entity_events','legal_ip','legal_obligations','legal_notices','legal_poa_uses'] loop
    execute format('drop policy if exists %I on public.%I', t || '_all', t);
    execute format('create policy %I on public.%I for all using (company_id in (select public.legal_dept_cos())) with check (company_id in (select public.legal_dept_cos()))', t || '_all', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
  end loop;
end $$;
-- executions: the team writes them; collections are recorded only by legal_collection_add (receipts in the books)
create policy legal_executions_all on public.legal_executions for all using (company_id in (select public.legal_dept_cos())) with check (company_id in (select public.legal_dept_cos()));
create policy legal_collections_read on public.legal_collections for select using (company_id in (select public.legal_dept_cos()));
grant select, insert, update, delete on public.legal_executions to authenticated;
grant select on public.legal_collections to authenticated;
-- holds: read by the team, written only through legal_hold_issue / legal_hold_release; a custodian reads his own notice
create policy legal_holds_read on public.legal_holds for select using (company_id in (select public.legal_dept_cos()));
create policy legal_hold_notices_team on public.legal_hold_notices for select using (company_id in (select public.legal_dept_cos()));
create policy legal_hold_notices_mine on public.legal_hold_notices for select using (employee_id in (select public.my_emp_ids()));
grant select on public.legal_holds, public.legal_hold_notices to authenticated;
-- files: the team; the requester of a legal request for that request only
create policy legal_files_read on public.legal_files for select using (company_id in (select public.legal_dept_cos())
  or (parent_kind = 'request' and parent_id in (select r.id from public.legal_requests r where r.requester = (select auth.uid()))));
create policy legal_files_add on public.legal_files for insert with check (company_id in (select public.legal_dept_cos())
  or (parent_kind = 'request' and parent_id in (select r.id from public.legal_requests r where r.requester = (select auth.uid()))));
create policy legal_files_del on public.legal_files for delete using (company_id in (select public.legal_dept_cos()));
grant select, insert, delete on public.legal_files to authenticated;
-- templates: the team keeps them; every member of a company with the department reads the approved ones
create policy legal_templates_team on public.legal_templates for all using (company_id in (select public.legal_dept_cos())) with check (company_id in (select public.legal_dept_cos()));
create policy legal_templates_use on public.legal_templates for select using (status = 'approved' and company_id in (select public.tier_cos('riyada')));
grant select, insert, update, delete on public.legal_templates to authenticated;
create policy legal_docs_team on public.legal_docs for select using (company_id in (select public.legal_dept_cos()));
create policy legal_docs_mine on public.legal_docs for select using (requester = (select auth.uid()));
grant select on public.legal_docs to authenticated;
-- versions and comments follow the contract (sales / purchasing) or the legal team; written only through the functions below
create policy agreement_versions_read on public.agreement_versions for select using (agreement_id in (select a.id from public.agreements a) or company_id in (select public.legal_cos()));
create policy agreement_comments_read on public.agreement_comments for select using (agreement_id in (select a.id from public.agreements a) or company_id in (select public.legal_cos()));
grant select on public.agreement_versions, public.agreement_comments to authenticated;

/* ================= link guards ================= */
do $$
declare t text;
begin
  foreach t in array array['legal_matters','legal_matter_tasks','legal_time','legal_ip','legal_obligations','legal_notices','legal_executions','legal_collections','legal_poa_uses','legal_holds','legal_hold_notices','legal_entity_events'] loop
    execute format('drop trigger if exists legal_link_guard on public.%I', t);
    execute format('create trigger legal_link_guard before insert or update on public.%I for each row execute function public.legal_link_guard()', t);
  end loop;
end $$;

/* ================= the file store (0198 / 0241 / 0258 / 0270) knows legal_files ================= */
-- 0291: the lists of 0289 (latest) plus legal_files. NOTE for the merge: 0290 (customer service) may add its own file table here too.
create or replace function public.file_tables() returns text[] language sql immutable as $$
  select array['agreement_files','archive_docs','candidate_files','company_document_files','contract_files','custody_files','document_files',
               'project_docs','purchase_bill_files','request_attachments','supplier_inbox_files','travel_files','vehicle_files','mail_applications','gov_docs','law_firm_files',
               'supplier_files','it_files',
               'legal_files']
$$;
create or replace function public.company_files_bytes(p_company uuid) returns bigint language sql stable security definer set search_path = public as $$
  select coalesce(sum(size), 0)::bigint from (select company_id, size from public.request_attachments union all select company_id, size from public.travel_files union all select company_id, size from public.candidate_files union all select company_id, size from public.contract_files union all select company_id, size from public.document_files union all select company_id, size from public.custody_files union all select company_id, size from public.company_document_files union all select company_id, size from public.vehicle_files union all select company_id, size from public.purchase_bill_files union all select company_id, size from public.supplier_inbox_files union all select company_id, size from public.agreement_files union all select company_id, size from public.archive_docs union all select company_id, size from public.project_docs
    union all select company_id, size from public.gov_docs
    union all select company_id, size from public.law_firm_files
    union all select company_id, size from public.supplier_files
    union all select company_id, size from public.it_files   -- IT ticket and register attachments (0289)
    union all select company_id, size from public.legal_files   -- documents of the legal registers (0291)
    -- GRC audit evidence (0287) is kept inline as base64 (max 5 MB): count its decoded size
    union all select company_id, length(data)::bigint * 3 / 4 from public.audit_evidence where data is not null
    union all select company_id, size from public.mail_applications where data is not null or path is not null) f where f.company_id = p_company
$$;
create or replace function public.file_max_bytes(p_table text) returns bigint language sql immutable set search_path = public as $$
  select case p_table when 'candidate_files' then 3145728 when 'mail_applications' then 3145728
                      when 'gov_docs' then 15728640 when 'law_firm_files' then 15728640 when 'legal_files' then 15728640 else 5242880 end::bigint
$$;
revoke all on function public.file_max_bytes(text) from public, anon, authenticated;
drop trigger if exists aa_file_size on public.legal_files;
create trigger aa_file_size before insert or update of data, size, path on public.legal_files for each row execute function public.file_size_guard();
drop trigger if exists files_quota on public.legal_files;
create trigger files_quota before insert or update of data on public.legal_files for each row execute function public.files_quota_guard();
drop trigger if exists zz_file_path_guard on public.legal_files;
create trigger zz_file_path_guard before insert or update of path on public.legal_files for each row execute function public.file_path_guard();
drop trigger if exists file_trash on public.legal_files;
create trigger file_trash after delete on public.legal_files for each row when (old.path is not null) execute function public.file_trash_add();

/* ================= 6. legal hold: the guard on deletions ================= */
create or replace function public.legal_hold_on(p_company uuid, p_kind text, p_id uuid, p_at timestamptz) returns text
language sql stable security definer set search_path = public as $$
  select h.no || ' · ' || h.title from public.legal_holds h
   where h.company_id = p_company and h.status = 'active' and p_id is not null
     and ((p_kind = 'emp' and p_id = any(h.employee_ids)) or (p_kind = 'party' and p_id = any(h.party_ids))
          or (p_kind = 'case' and h.case_id = p_id) or (p_kind = 'matter' and h.matter_id = p_id))
     and (p_at is null or p_kind in ('case','matter') or ((h.date_from is null or p_at >= h.date_from::timestamptz) and (h.date_to is null or p_at < (h.date_to + 1)::timestamptz)))
   order by h.issued_at limit 1
$$;
-- tg_argv[0] = how the row reaches what is held: a column (emp / party / case / matter), or through its parent row
create or replace function public.legal_hold_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare j jsonb := to_jsonb(old); how text := tg_argv[0]; col text := tg_argv[1]; at timestamptz; v uuid; kind text := how; h text;
begin
  if not exists(select 1 from public.companies where id = old.company_id) then return old; end if;   -- the whole company is being deleted
  if not exists(select 1 from public.legal_holds where company_id = old.company_id and status = 'active') then return old; end if;
  at := case when col = 'id' then null else nullif(j->>'created_at', '')::timestamptz end;
  if how = 'emp_doc' then select employee_id into v from public.employee_documents where id = (j->>'document_id')::uuid; kind := 'emp';
  elsif how = 'emp_contract' then select employee_id into v from public.contracts where id = (j->>'contract_id')::uuid; kind := 'emp';
  elsif how = 'emp_request' then select employee_id into v from public.requests where id = (j->>'request_id')::uuid; kind := 'emp';
  elsif how = 'party_agreement' then select party_id into v from public.agreements where id = (j->>'agreement_id')::uuid; kind := 'party';
  elsif how = 'legal_parent' then
    v := (j->>'parent_id')::uuid; kind := case j->>'parent_kind' when 'case' then 'case' when 'matter' then 'matter' else null end;
    if j->>'parent_kind' = 'execution' then select case_id into v from public.legal_executions where id = v; kind := 'case'; end if;
    if kind is null then return old; end if;
    at := null;
  else v := nullif(j->>col, '')::uuid;
  end if;
  h := public.legal_hold_on(old.company_id, kind, v, at);
  if h is not null then raise exception 'هذا السجل محفوظ بحجز قانوني (%) ولا يُحذف حتى ترفعه الشؤون القانونية', h using errcode = 'P0001'; end if;
  return old;
end $$;
revoke all on function public.legal_hold_on(uuid, text, uuid, timestamptz), public.legal_hold_guard() from public, anon, authenticated;
do $$
declare r record;
begin
  for r in select * from (values ('employees','emp','id'), ('employee_documents','emp','employee_id'), ('document_files','emp_doc','document_id'),
      ('contracts','emp','employee_id'), ('contract_files','emp_contract','contract_id'), ('requests','emp','employee_id'), ('request_attachments','emp_request','request_id'),
      ('penalties','emp','employee_id'), ('archive_docs','emp','employee_id'), ('parties','party','id'), ('agreements','party','party_id'),
      ('agreement_files','party_agreement','agreement_id'), ('sales_invoices','party','party_id'), ('purchase_bills','party','party_id'),
      ('legal_cases','case','id'), ('legal_hearings','case','case_id'), ('legal_case_fees','case','case_id'), ('legal_matters','matter','id'),
      ('legal_notices','case','case_id'), ('legal_files','legal_parent','parent_id')) x(tbl, how, col) loop
    if to_regclass('public.' || r.tbl) is null then continue; end if;
    execute format('drop trigger if exists legal_hold_guard on public.%I', r.tbl);
    execute format('create trigger legal_hold_guard before delete on public.%I for each row execute function public.legal_hold_guard(%L, %L)', r.tbl, r.how, r.col);
  end loop;
end $$;
-- archived documents of a held customer / supplier too
drop trigger if exists legal_hold_guard_party on public.archive_docs;
create trigger legal_hold_guard_party before delete on public.archive_docs for each row execute function public.legal_hold_guard('party', 'party_id');

-- the automatic retention runs (0165 / 0186) pause while a hold asks for it
create or replace function public.legal_hold_pauses(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.legal_holds where company_id = p_company and status = 'active' and pause_retention)
$$;
revoke all on function public.legal_hold_pauses(uuid) from public, anon, authenticated;
create or replace function public.retention_apply(p_company uuid, p_delete boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r jsonb; d int; n int; out jsonb := '{}';
begin
  if p_delete and public.legal_hold_pauses(p_company) then return jsonb_build_object('held', true); end if;   -- 0291: legal hold
  select retention into r from public.companies where id = p_company;
  d := nullif(r->>'visitors', '')::int;
  if d is not null then
    if p_delete then delete from public.visitors where company_id = p_company and coalesce(checked_out_at, created_at) < now() - make_interval(days => d) and status in ('out','cancelled','expected'); get diagnostics n = row_count;
    else select count(*) into n from public.visitors where company_id = p_company and coalesce(checked_out_at, created_at) < now() - make_interval(days => d) and status in ('out','cancelled','expected'); end if;
    out := out || jsonb_build_object('visitors', n); end if;
  d := nullif(r->>'room_bookings', '')::int;
  if d is not null then
    if p_delete then delete from public.room_bookings where company_id = p_company and ends_at < (now() at time zone 'Asia/Riyadh') - make_interval(days => d); get diagnostics n = row_count;
    else select count(*) into n from public.room_bookings where company_id = p_company and ends_at < (now() at time zone 'Asia/Riyadh') - make_interval(days => d); end if;
    out := out || jsonb_build_object('room_bookings', n); end if;
  d := nullif(r->>'bookings', '')::int;
  if d is not null then
    if p_delete then delete from public.bookings where company_id = p_company and start_at < (now() at time zone 'Asia/Riyadh') - make_interval(days => d); get diagnostics n = row_count;
    else select count(*) into n from public.bookings where company_id = p_company and start_at < (now() at time zone 'Asia/Riyadh') - make_interval(days => d); end if;
    out := out || jsonb_build_object('bookings', n); end if;
  d := nullif(r->>'csat', '')::int;
  if d is not null then
    if p_delete then delete from public.csat_requests where company_id = p_company and created_at < now() - make_interval(days => d); get diagnostics n = row_count;
    else select count(*) into n from public.csat_requests where company_id = p_company and created_at < now() - make_interval(days => d); end if;
    out := out || jsonb_build_object('csat', n); end if;
  d := nullif(r->>'candidates', '')::int;   -- applicants who were not hired; a hired candidate is linked to the employee file and kept
  if d is not null then
    if p_delete then delete from public.candidates where company_id = p_company and stage = 'rejected' and created_at < now() - make_interval(days => d); get diagnostics n = row_count;
    else select count(*) into n from public.candidates where company_id = p_company and stage = 'rejected' and created_at < now() - make_interval(days => d); end if;
    out := out || jsonb_build_object('candidates', n); end if;
  d := nullif(r->>'candidates_idle', '')::int;
  if d is not null then
    if p_delete then delete from public.candidates x where x.company_id = p_company and x.stage in ('applied','screening') and x.employee_id is null and x.created_at < now() - make_interval(days => d)
        and not exists(select 1 from public.job_openings o where o.id = x.opening_id and o.status = 'open'); get diagnostics n = row_count;
    else select count(*) into n from public.candidates x where x.company_id = p_company and x.stage in ('applied','screening') and x.employee_id is null and x.created_at < now() - make_interval(days => d)
        and not exists(select 1 from public.job_openings o where o.id = x.opening_id and o.status = 'open'); end if;
    out := out || jsonb_build_object('candidates_idle', n); end if;
  d := nullif(r->>'mail_apps', '')::int;
  if d is not null then
    if p_delete then delete from public.mail_applications where company_id = p_company and status <> 'assigned' and created_at < now() - make_interval(days => d); get diagnostics n = row_count;
    else select count(*) into n from public.mail_applications where company_id = p_company and status <> 'assigned' and created_at < now() - make_interval(days => d); end if;
    out := out || jsonb_build_object('mail_apps', n); end if;
  if public.legal_hold_pauses(p_company) then out := out || jsonb_build_object('held', true); end if;
  return out;
end $$;
revoke all on function public.retention_apply(uuid, boolean) from public, anon, authenticated;

create or replace function public.legal_hold_issue(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare hid uuid; emps uuid[]; pts uuid[]; cus uuid[]; e uuid; t text := btrim(coalesce(p->>'title', ''));
begin
  if p_company not in (select public.legal_dept_cos()) then raise exception 'للشؤون القانونية فقط' using errcode = '42501'; end if;
  if length(t) < 3 then raise exception 'اكتب عنوان الحجز'; end if;
  emps := coalesce((select array_agg(distinct x::uuid) from jsonb_array_elements_text(coalesce(p->'employees', '[]')) x), '{}');
  pts := coalesce((select array_agg(distinct x::uuid) from jsonb_array_elements_text(coalesce(p->'parties', '[]')) x), '{}');
  cus := coalesce((select array_agg(distinct x::uuid) from jsonb_array_elements_text(coalesce(p->'custodians', '[]')) x), '{}');
  if exists(select 1 from unnest(emps || cus) x where not exists(select 1 from public.employees where id = x and company_id = p_company)) then raise exception 'الموظف ليس في منشأتك'; end if;
  if exists(select 1 from unnest(pts) x where not exists(select 1 from public.parties where id = x and company_id = p_company)) then raise exception 'الطرف ليس في منشأتك'; end if;
  if cardinality(emps) + cardinality(pts) = 0 and nullif(p->>'case', '') is null and nullif(p->>'matter', '') is null then raise exception 'اختر ما يشمله الحجز: موظفين أو أطرافا أو قضية أو مسألة'; end if;
  insert into public.legal_holds(company_id, no, title, reason, custodian_note, case_id, matter_id, employee_ids, party_ids, date_from, date_to, pause_retention, issued_by_name)
  values (p_company, public.next_doc_no(p_company, 'HOLD'), left(t, 200), left(nullif(btrim(coalesce(p->>'reason', '')), ''), 2000), left(nullif(btrim(coalesce(p->>'note', '')), ''), 2000),
          nullif(p->>'case', '')::uuid, nullif(p->>'matter', '')::uuid, emps, pts, nullif(p->>'from', '')::date, nullif(p->>'to', '')::date,
          coalesce((p->>'pause_retention')::boolean, true), public.signer_name(p_company))
  returning id into hid;
  foreach e in array cus loop
    insert into public.legal_hold_notices(hold_id, company_id, employee_id, title, instructions)
    values (hid, p_company, e, left(t, 200), left(nullif(btrim(coalesce(p->>'note', '')), ''), 2000)) on conflict do nothing;
  end loop;
  return hid;
end $$;
create or replace function public.legal_hold_release(p_hold uuid, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare h public.legal_holds;
begin
  select * into h from public.legal_holds where id = p_hold;
  if not found or h.company_id not in (select public.legal_dept_cos()) then raise exception 'للشؤون القانونية فقط' using errcode = '42501'; end if;
  if h.status <> 'active' then raise exception 'الحجز مرفوع من قبل'; end if;
  if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب رفع الحجز'; end if;
  update public.legal_holds set status = 'released', released_at = now(), released_by_name = public.signer_name(h.company_id), release_note = left(btrim(p_note), 1000) where id = h.id;
  update public.legal_hold_notices set released_at = now() where hold_id = h.id and released_at is null;
end $$;
-- the custodian confirms he read the preservation notice
create or replace function public.legal_hold_ack(p_notice uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.legal_hold_notices set acknowledged_at = coalesce(acknowledged_at, now())
   where id = p_notice and employee_id in (select public.my_emp_ids());
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
end $$;

/* ================= 3. obligations: done with proof, next one when it repeats; the calendar ================= */
create or replace function public.legal_obligation_done(p_id uuid, p_note text, p_on date default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.legal_obligations; nid uuid;
begin
  select * into o from public.legal_obligations where id = p_id for update;
  if not found or o.company_id not in (select public.legal_dept_cos()) then raise exception 'للشؤون القانونية فقط' using errcode = '42501'; end if;
  if o.status <> 'open' then raise exception 'الالتزام مغلق'; end if;
  if length(btrim(coalesce(p_note, ''))) < 3 and not exists(select 1 from public.legal_files where parent_kind = 'obligation' and parent_id = o.id) then
    raise exception 'أرفق دليل الإنجاز أو اكتب رقم الإيصال أو المرجع'; end if;
  perform set_config('waad.legal_ob', '1', true);
  update public.legal_obligations set status = 'done', done_on = coalesce(p_on, public.riyadh_today()), done_note = nullif(left(btrim(coalesce(p_note, '')), 1000), ''),
         done_by_name = public.signer_name(o.company_id) where id = o.id;
  perform set_config('waad.legal_ob', '', true);
  if o.every_months is not null then
    insert into public.legal_obligations(company_id, title, category, authority, entity_id, ref_no, owner_user, owner_name, due_on, every_months, remind_days, notes)
    values (o.company_id, o.title, o.category, o.authority, o.entity_id, o.ref_no, o.owner_user, o.owner_name, (o.due_on + make_interval(months => o.every_months))::date, o.every_months, o.remind_days, o.notes)
    returning id into nid;
  end if;
  return nid;
end $$;
create or replace function public.legal_obligation_skip(p_id uuid, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare o public.legal_obligations;
begin
  select * into o from public.legal_obligations where id = p_id;
  if not found or o.company_id not in (select public.legal_dept_cos()) then raise exception 'للشؤون القانونية فقط' using errcode = '42501'; end if;
  if o.status <> 'open' then raise exception 'الالتزام مغلق'; end if;
  if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب عدم الحاجة'; end if;
  perform set_config('waad.legal_ob', '1', true);
  update public.legal_obligations set status = 'skipped', done_on = public.riyadh_today(), done_note = left(btrim(p_note), 1000), done_by_name = public.signer_name(o.company_id) where id = o.id;
  perform set_config('waad.legal_ob', '', true);
end $$;
-- every dated legal item of the company between two dates (all dates are the users' own)
create or replace function public.legal_calendar(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today();
begin
  if p_company not in (select public.legal_dept_cos()) then raise exception 'للشؤون القانونية فقط' using errcode = '42501'; end if;
  if p_to < p_from or p_to - p_from > 800 then raise exception 'الفترة طويلة'; end if;
  return coalesce((select jsonb_agg(x order by x->>'date', x->>'kind') from (
    select jsonb_build_object('kind', 'obligation', 'id', o.id, 'date', o.due_on, 'title', o.title, 'sub', o.authority, 'owner', o.owner_name, 'repeat', o.every_months, 'late', o.due_on < td, 'done', false) x
      from public.legal_obligations o where o.company_id = p_company and o.status = 'open' and o.due_on <= p_to and (o.due_on >= p_from or o.due_on < td)
    union all
    select jsonb_build_object('kind', 'hearing', 'id', c.id, 'date', (h.at at time zone 'Asia/Riyadh')::date, 'at', h.at, 'title', c.no || ' · ' || c.title, 'sub', h.place, 'late', false, 'done', h.result is not null)
      from public.legal_hearings h join public.legal_cases c on c.id = h.case_id where h.company_id = p_company and (h.at at time zone 'Asia/Riyadh')::date between p_from and p_to
    union all
    select jsonb_build_object('kind', 'poa', 'id', p.id, 'date', p.expires_on, 'title', p.agent, 'sub', p.no, 'late', p.expires_on < td, 'done', false)
      from public.legal_poas p where p.company_id = p_company and p.status = 'active' and p.expires_on between p_from and p_to
    union all
    select jsonb_build_object('kind', 'ip', 'id', i.id, 'date', i.expires_on, 'title', i.title, 'sub', coalesce(i.reg_no, i.filing_no), 'late', i.expires_on < td, 'done', false)
      from public.legal_ip i where i.company_id = p_company and i.status not in ('abandoned','rejected','expired') and i.expires_on between p_from and p_to
    union all
    select jsonb_build_object('kind', 'notice', 'id', n.id, 'date', n.response_due, 'title', n.no || ' · ' || n.subject, 'sub', n.counterparty, 'late', n.response_due < td, 'done', false)
      from public.legal_notices n where n.company_id = p_company and n.status = 'open' and n.response_due between p_from and p_to
    union all
    select jsonb_build_object('kind', 'task', 'id', m.id, 'date', t.due_on, 'title', t.title, 'sub', m.no || ' · ' || m.title, 'owner', t.assignee_name, 'late', t.due_on < td, 'done', false)
      from public.legal_matter_tasks t join public.legal_matters m on m.id = t.matter_id where t.company_id = p_company and t.status = 'open' and t.due_on between p_from and p_to
    union all
    select jsonb_build_object('kind', 'contract', 'id', a.id, 'date', o.due, 'title', o.title, 'sub', a.no || ' · ' || a.title, 'late', o.due < td, 'done', false)
      from public.agreement_obligations o join public.agreements a on a.id = o.agreement_id where o.company_id = p_company and o.status = 'open' and o.due between p_from and p_to
    union all
    select jsonb_build_object('kind', 'company_doc', 'id', d.id, 'date', d.expiry_date, 'title', coalesce(d.title, d.doc_type), 'sub', d.doc_no, 'doc_type', d.doc_type, 'late', d.expiry_date < td, 'done', false)
      from public.company_documents d where d.company_id = p_company and d.expiry_date between p_from and p_to
    union all
    select jsonb_build_object('kind', 'entity', 'id', e.id, 'date', e.cr_expires_on, 'title', e.name, 'sub', e.cr_no, 'late', e.cr_expires_on < td, 'done', false)
      from public.legal_entities e where e.company_id = p_company and e.status = 'active' and e.cr_expires_on between p_from and p_to
  ) s), '[]');
end $$;

/* ================= 7. conflict-of-interest check ================= */
-- a name reduced for comparison: Arabic letter forms, «ال» / company words, punctuation and spaces removed
create or replace function public.legal_norm(p text) returns text language sql immutable set search_path = public as $$
  -- the Arabic letters are written as code points (U&'' / \u) so these technical strings are not taken for screen text
  select regexp_replace(
           regexp_replace(
             translate(lower(coalesce(p, '')), U&'\0623\0625\0622\0671\0649\0629\0624\0626\0640', U&'\0627\0627\0627\0627\064A\0647\0648\064A'),
             '(^|\s)(\u0634\u0631\u0643\u0647|\u0645\u0648\u0633\u0633\u0647|\u0645\u0635\u0646\u0639|\u0645\u0643\u062A\u0628|\u0630\.?\u0645\.?\u0645|\u0627\u0644\u0645\u062D\u062F\u0648\u062F\u0647|\u0645\u062D\u062F\u0648\u062F\u0647|\u0627\u0644\u0642\u0627\u0628\u0636\u0647|co|company|ltd|llc|inc|est|the)(?=\s|$)', ' ', 'g'),
           '(^|\s)\u0627\u0644|[^a-z0-9\u0621-\u064A\u0660-\u0669]', '', 'g')
$$;
create or replace function public.legal_conflict_check(p_company uuid, p_name text, p_id_no text default null, p_for uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare n text := public.legal_norm(p_name); idn text := nullif(regexp_replace(coalesce(p_id_no, ''), '\D', '', 'g'), ''); res jsonb; k int;
begin
  if p_company not in (select public.legal_dept_cos()) then raise exception 'للشؤون القانونية فقط' using errcode = '42501'; end if;
  if length(n) < 3 and idn is null then raise exception 'اكتب اسم الطرف (3 أحرف على الأقل) أو رقمه'; end if;
  with hits as (
    select 'party' src, p.id, p.name label, case when p.related_party then 'related' else p.kind end detail, case when p.related_party then 3 else 2 end sev
      from public.parties p where p.company_id = p_company
       and ((length(n) >= 3 and (public.legal_norm(p.name) = n or (length(n) >= 5 and (public.legal_norm(p.name) like '%' || n || '%' or n like '%' || public.legal_norm(p.name) || '%') and length(public.legal_norm(p.name)) >= 5)))
            or (idn is not null and (p.cr_no = idn or p.vat_no = idn)))
    union all
    select 'case', c.id, c.no || ' · ' || c.title, c.our_role || ':' || c.status, case when c.status in ('settled','closed') then 1 else 2 end
      from public.legal_cases c where c.company_id = p_company and c.id is distinct from p_for and length(n) >= 3 and c.opponent is not null
       and (public.legal_norm(c.opponent) = n or (length(n) >= 5 and public.legal_norm(c.opponent) like '%' || n || '%'))
    union all
    select 'matter', m.id, m.no || ' · ' || m.title, m.status, 1
      from public.legal_matters m where m.company_id = p_company and m.id is distinct from p_for and length(n) >= 3 and m.counterparty is not null
       and (public.legal_norm(m.counterparty) = n or (length(n) >= 5 and public.legal_norm(m.counterparty) like '%' || n || '%'))
    union all
    select 'entity_person', ep.id, ep.name || ' · ' || e.name, ep.role, 3
      from public.legal_entity_people ep join public.legal_entities e on e.id = ep.entity_id
     where ep.company_id = p_company and (ep.to_on is null or ep.to_on >= public.riyadh_today())
       and ((length(n) >= 3 and public.legal_norm(ep.name) = n) or (idn is not null and regexp_replace(coalesce(ep.id_no, ''), '\D', '', 'g') = idn))
    union all
    select 'entity', e.id, e.name, e.legal_form, 3
      from public.legal_entities e where e.company_id = p_company and not e.is_self
       and ((length(n) >= 3 and public.legal_norm(e.name) = n) or (idn is not null and (e.cr_no = idn or e.unified_no = idn)))
    union all
    select 'employee', x.id, x.full_name, case when x.end_date is null then 'current' else 'former' end, 2
      from public.employees x where x.company_id = p_company
       and ((length(n) >= 3 and public.legal_norm(x.full_name) = n) or (idn is not null and x.national_id = idn))
  )
  select coalesce(jsonb_agg(jsonb_build_object('src', src, 'id', id, 'label', label, 'detail', detail, 'severity', sev) order by sev desc, src), '[]'), count(*) into res, k from (select * from hits limit 50) h;
  if p_for is not null then
    update public.legal_cases set conflict_checked_at = now(), conflict_hits = k where id = p_for and company_id = p_company;
    update public.legal_matters set conflict_checked_at = now(), conflict_hits = k where id = p_for and company_id = p_company;
  end if;
  return res;
end $$;

/* ================= 8. templates: approve, generate, review ================= */
create or replace function public.legal_template_approve(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare t public.legal_templates;
begin
  select * into t from public.legal_templates where id = p_id;
  if not found or t.company_id not in (select public.legal_dept_cos()) then raise exception 'للشؤون القانونية فقط' using errcode = '42501'; end if;
  perform set_config('waad.legal_tpl', '1', true);
  update public.legal_templates set status = 'approved', approved_by_name = public.signer_name(t.company_id), approved_at = now() where id = t.id;
  perform set_config('waad.legal_tpl', '', true);
end $$;
-- the template's text with each {{key}} replaced by the value typed (pure; tests)
create or replace function public.legal_render(p_body text, p_fields jsonb, p_vals jsonb) returns text language plpgsql immutable set search_path = public as $$
declare f jsonb; out text := p_body; v text;
begin
  for f in select * from jsonb_array_elements(coalesce(p_fields, '[]')) loop
    v := btrim(coalesce(p_vals->>(f->>'k'), ''));
    if v = '' and coalesce((f->>'req')::boolean, false) then raise exception 'اكتب «%»', f->>'l'; end if;
    if length(v) > 2000 then raise exception '«%» طويل', f->>'l'; end if;
    if v <> '' and f->>'type' = 'date' and v !~ '^\d{4}-\d{2}-\d{2}$' then raise exception '«%» تاريخ غير صالح', f->>'l'; end if;
    if v <> '' and f->>'type' = 'number' and v !~ '^-?\d+(\.\d+)?$' then raise exception '«%» رقم غير صالح', f->>'l'; end if;
    out := replace(out, '{{' || (f->>'k') || '}}', v);
  end loop;
  return out;
end $$;
create or replace function public.legal_doc_generate(p_template uuid, p_vals jsonb, p_body text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare t public.legal_templates; base text; body text; ch boolean; did uuid; rid uuid; no text;
begin
  select * into t from public.legal_templates where id = p_template;
  if not found or t.status <> 'approved' or not public.is_member(t.company_id) or not public.tier_ok(t.company_id, 'riyada') then raise exception 'القالب غير متاح' using errcode = '42501'; end if;
  if (select count(*) from public.legal_docs where company_id = t.company_id and requester = (select auth.uid()) and created_at > now() - interval '1 hour') >= 30 then raise exception 'مستندات كثيرة، حاول لاحقا'; end if;
  base := public.legal_render(t.body, t.fields, coalesce(p_vals, '{}'));
  body := coalesce(nullif(btrim(coalesce(p_body, '')), ''), base);
  ch := regexp_replace(body, '\s+', ' ', 'g') <> regexp_replace(base, '\s+', ' ', 'g');
  if ch and t.locked then raise exception 'نص هذا القالب مقفل: عبّئ الحقول فقط، ولأي تعديل اطلب مراجعة قانونية'; end if;
  if length(body) > 40000 then raise exception 'النص طويل'; end if;
  no := public.next_doc_no(t.company_id, 'LD');
  if ch then
    insert into public.legal_requests(company_id, no, requester, requester_name, kind, subject, body)
    values (t.company_id, public.next_doc_no(t.company_id, 'LR'), (select auth.uid()), public.signer_name(t.company_id), 'contract_review',
            left('مراجعة مستند معدّل ' || no || ': ' || t.title, 200), left('عُدّل نص القالب «' || t.title || '» (الإصدار ' || t.version || '). راجع المستند ' || no || ' في «المستندات الجاهزة».', 4000))
    returning id into rid;
  end if;
  insert into public.legal_docs(company_id, no, template_id, template_version, title, requester, requester_name, vals, body, changed, status, legal_request_id)
  values (t.company_id, no, t.id, t.version, t.title, (select auth.uid()), public.signer_name(t.company_id), coalesce(p_vals, '{}'), body, ch, case when ch then 'review' else 'ready' end, rid)
  returning id into did;
  return jsonb_build_object('id', did, 'no', no, 'status', case when ch then 'review' else 'ready' end);
end $$;
create or replace function public.legal_doc_decide(p_doc uuid, p_ok boolean, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare d public.legal_docs;
begin
  select * into d from public.legal_docs where id = p_doc;
  if not found or d.company_id not in (select public.legal_dept_cos()) then raise exception 'للشؤون القانونية فقط' using errcode = '42501'; end if;
  if d.status <> 'review' then raise exception 'المستند ليس قيد المراجعة'; end if;
  if not p_ok and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  update public.legal_docs set status = case when p_ok then 'approved' else 'rejected' end, review_note = nullif(left(btrim(coalesce(p_note, '')), 2000), '') where id = d.id;
  if d.legal_request_id is not null then
    update public.legal_requests set status = 'answered', answered_at = coalesce(answered_at, now()), assignee_name = coalesce(assignee_name, public.signer_name(d.company_id)),
           answer = coalesce(nullif(btrim(coalesce(p_note, '')), ''), case when p_ok then 'اعتُمد المستند المعدّل' else 'رُفض المستند المعدّل' end) where id = d.legal_request_id;
  end if;
end $$;

/* ================= 9. contract versions, comments and deviation from the library ================= */
create or replace function public.agreement_neg_can(a public.agreements) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.fin_can(a.company_id, case when a.direction = 'sale' then 'sales' else 'purch' end), false) or a.company_id in (select public.legal_cos())
$$;
revoke all on function public.agreement_neg_can(public.agreements) from public, anon, authenticated;
create or replace function public.agreement_version_save(p_agreement uuid, p_source text, p_body text default null, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.agreements; b text; v int; vid uuid;
begin
  select * into a from public.agreements where id = p_agreement for update;
  if not found or not public.agreement_neg_can(a) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if a.lifecycle = 'signed' then raise exception 'العقد موقّع: لا نسخ تفاوض بعده'; end if;
  if p_source not in ('ours','theirs') then raise exception 'مصدر النسخة غير صالح'; end if;
  b := nullif(btrim(coalesce(p_body, '')), '');
  if b is null and p_source = 'ours' then b := public.agreement_text(a.id); end if;   -- our current text, as it would be signed
  if b is null then raise exception 'الصق نص نسخة الطرف الآخر'; end if;
  if length(b) > 200000 then raise exception 'النص طويل'; end if;
  select coalesce(max(version), 0) + 1 into v from public.agreement_versions where agreement_id = a.id;
  insert into public.agreement_versions(agreement_id, company_id, version, source, body, hash, note, author_name)
  values (a.id, a.company_id, v, p_source, b, encode(sha256(convert_to(b, 'UTF8')), 'hex'), nullif(left(btrim(coalesce(p_note, '')), 500), ''), public.signer_name(a.company_id))
  returning id into vid;
  return jsonb_build_object('id', vid, 'version', v);
end $$;
create or replace function public.agreement_comment_add(p_agreement uuid, p_version uuid, p_side text, p_clause text, p_body text) returns uuid
language plpgsql security definer set search_path = public as $$
declare a public.agreements; cid uuid;
begin
  select * into a from public.agreements where id = p_agreement;
  if not found or not public.agreement_neg_can(a) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_version is not null and not exists(select 1 from public.agreement_versions where id = p_version and agreement_id = a.id) then raise exception 'النسخة ليست من هذا العقد'; end if;
  if coalesce(p_side, '') not in ('ours','theirs') then raise exception 'اختر صاحب التعليق'; end if;
  if length(btrim(coalesce(p_body, ''))) < 2 then raise exception 'اكتب التعليق'; end if;
  insert into public.agreement_comments(agreement_id, company_id, version_id, side, clause_ref, body, author_name)
  values (a.id, a.company_id, p_version, p_side, nullif(left(btrim(coalesce(p_clause, '')), 100), ''), left(btrim(p_body), 4000), public.signer_name(a.company_id)) returning id into cid;
  return cid;
end $$;
create or replace function public.agreement_comment_resolve(p_comment uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
declare a public.agreements;
begin
  select g.* into a from public.agreements g join public.agreement_comments c on c.agreement_id = g.id where c.id = p_comment;
  if not found or not public.agreement_neg_can(a) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.agreement_comments set resolved = coalesce(p_on, true) where id = p_comment;
end $$;
-- each clause of the contract against the library text it came from (approved, current version)
create or replace function public.agreement_deviation(p_agreement uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a public.agreements;
begin
  select * into a from public.agreements where id = p_agreement;
  if not found or not public.agreement_neg_can(a) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'title', x.title, 'clause', x.clause_id, 'body', x.body, 'library', l.body, 'library_status', l.status, 'library_version', l.version,
      'state', case when x.clause_id is null then 'custom' when l.id is null then 'removed' when regexp_replace(x.body, '\s+', ' ', 'g') = regexp_replace(l.body, '\s+', ' ', 'g') then 'standard' else 'changed' end) order by x.sort, x.title)
    from public.agreement_clauses x left join public.contract_clauses l on l.id = x.clause_id where x.agreement_id = a.id), '[]');
end $$;

/* ================= 12. collections and write-off ================= */
create or replace function public.legal_collection_add(p_execution uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare x public.legal_executions; c public.legal_cases; amt numeric := round(coalesce((p->>'amount')::numeric, 0), 2); d date := coalesce(nullif(p->>'date', '')::date, public.riyadh_today());
        got numeric; pay uuid; cid uuid; inv uuid := nullif(p->>'invoice', '')::uuid;
begin
  select * into x from public.legal_executions where id = p_execution for update;
  if not found or x.company_id not in (select public.legal_dept_cos()) then raise exception 'للشؤون القانونية فقط' using errcode = '42501'; end if;
  if x.status in ('closed','failed','collected') then raise exception 'طلب التنفيذ مغلق'; end if;
  if amt <= 0 then raise exception 'أدخل مبلغا أكبر من صفر'; end if;
  if d > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  select coalesce(sum(amount), 0) into got from public.legal_collections where execution_id = x.id and kind = 'collection';
  if got + amt > x.amount_due + 0.001 then raise exception 'المبلغ أكبر من المتبقي (%)', x.amount_due - got; end if;
  select * into c from public.legal_cases where id = x.case_id;
  if coalesce((p->>'post')::boolean, false) then   -- a receipt in the books (sales permission: the receipt's own rules apply)
    if c.party_id is null or not exists(select 1 from public.parties where id = c.party_id and kind = 'customer') then raise exception 'القيد في الذمم يحتاج قضية مربوطة بعميل'; end if;
    pay := public.record_payment(x.company_id, jsonb_build_object('direction', 'in', 'party', c.party_id, 'amount', amt, 'date', d, 'account', coalesce(nullif(p->>'account', ''), '1120'),
                                 'invoice', inv, 'note', left('تحصيل تنفيذ ' || x.no || ' للقضية ' || c.no, 300)));
  end if;
  insert into public.legal_collections(execution_id, company_id, kind, received_on, amount, ref, payment_id, invoice_id, note)
  values (x.id, x.company_id, 'collection', d, amt, nullif(left(btrim(coalesce(p->>'ref', '')), 100), ''), pay, case when pay is not null then inv end, nullif(left(btrim(coalesce(p->>'note', '')), 500), ''))
  returning id into cid;
  update public.legal_executions set status = case when got + amt >= x.amount_due - 0.001 then 'collected' else 'partially_collected' end where id = x.id;
  return cid;
end $$;
-- what cannot be collected: the invoice's remaining balance is written off (0208 bad_debt_writeoff: its own permission and entry)
create or replace function public.legal_execution_writeoff(p_execution uuid, p_invoice uuid, p_reason text) returns uuid
language plpgsql security definer set search_path = public as $$
declare x public.legal_executions; c public.legal_cases; i public.sales_invoices; rem numeric; pay uuid; cid uuid;
begin
  select * into x from public.legal_executions where id = p_execution for update;
  if not found or x.company_id not in (select public.legal_dept_cos()) then raise exception 'للشؤون القانونية فقط' using errcode = '42501'; end if;
  select * into c from public.legal_cases where id = x.case_id;
  select * into i from public.sales_invoices where id = p_invoice and company_id = x.company_id;
  if not found or c.party_id is null or i.party_id is distinct from c.party_id then raise exception 'الفاتورة ليست لعميل هذه القضية'; end if;
  rem := round(i.total - public.paid_on(i.id), 2);
  pay := public.bad_debt_writeoff(x.company_id, i.id, p_reason);
  insert into public.legal_collections(execution_id, company_id, kind, received_on, amount, payment_id, invoice_id, note)
  values (x.id, x.company_id, 'writeoff', public.riyadh_today(), rem, pay, i.id, left(btrim(p_reason), 500)) returning id into cid;
  return cid;
end $$;

/* ================= 13. the labour case defence file ================= */
create or replace function public.legal_labor_file(p_case uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c public.legal_cases; e public.employees; hr boolean; eos jsonb; pens jsonb; ctr jsonb; pay jsonb; r record;
begin
  select * into c from public.legal_cases where id = p_case;
  if not found or c.company_id not in (select public.legal_dept_cos()) then raise exception 'للشؤون القانونية فقط' using errcode = '42501'; end if;
  if c.employee_id is null then raise exception 'القضية غير مربوطة بموظف'; end if;
  select * into e from public.employees where id = c.employee_id;
  if not (c.company_id in (select public.unscoped_cos()) or public.emp_branch_ok(c.company_id, e.id)) then raise exception 'الموظف خارج فروعك' using errcode = '42501'; end if;
  hr := public.has_role(c.company_id, array['owner','admin','hr']);   -- wages and end-of-service figures stay with HR (departments apart)
  pens := coalesce((select jsonb_agg(jsonb_build_object('code', p.code, 'name', v.title, 'occurred_on', p.occurred_on, 'step', p.step, 'action', p.action, 'status', p.status,
            'inv_on', p.inv_on, 'inv_mode', p.inv_mode, 'decided_on', p.decided_on, 'notified_on', p.notified_on, 'defense', p.emp_defense is not null,
            'griev_on', p.griev_on, 'griev_result', p.griev_result) order by p.occurred_on)
     from public.penalties p left join public.violation_types v on v.code = p.code where p.employee_id = e.id), '[]');
  ctr := coalesce((select jsonb_agg(jsonb_build_object('type', k.contract_type, 'start', k.start_date, 'end', k.end_date, 'status', k.status, 'renewal_no', k.renewal_no) order by k.start_date)
     from public.contracts k where k.employee_id = e.id), '[]');
  if hr then
    if e.end_date is not null and e.end_reason is not null and public.eos_fraction(e.end_reason, 0) is not null then
      begin
        select to_jsonb(x) into eos from public.eos_for_employee(e.id, e.end_date, e.end_reason) x;
      exception when others then eos := jsonb_build_object('error', sqlerrm);
      end;
    end if;
    pay := coalesce((select jsonb_agg(jsonb_build_object('year', u.year, 'month', u.month, 'status', u.status, 'gross', l.gross, 'net', l.net, 'paid_at', u.paid_at) order by u.year desc, u.month desc)
       from (select l.*, row_number() over (order by u2.year desc, u2.month desc) rn from public.payroll_lines l join public.payroll_runs u2 on u2.id = l.run_id
              where l.employee_id = e.id and u2.status <> 'draft') l join public.payroll_runs u on u.id = l.run_id where l.rn <= 12), '[]');
  end if;
  return jsonb_build_object('employee', jsonb_build_object('id', e.id, 'name', e.full_name, 'emp_no', e.emp_no, 'job', e.job_title, 'hire_date', e.hire_date, 'end_date', e.end_date, 'end_reason', e.end_reason, 'saudi', e.is_saudi),
    'case', jsonb_build_object('no', c.no, 'title', c.title, 'claim', c.claim_amount, 'amicable_ref', c.amicable_ref, 'amicable_filed_on', c.amicable_filed_on, 'amicable_result', c.amicable_result, 'amicable_closed_on', c.amicable_closed_on),
    'contracts', ctr, 'penalties', pens, 'hr', hr, 'eos', eos, 'payroll', coalesce(pay, '[]'),
    'notices', coalesce((select jsonb_agg(jsonb_build_object('no', n.no, 'direction', n.direction, 'subject', n.subject, 'date', n.notice_date, 'method', n.method) order by n.notice_date)
        from public.legal_notices n where n.company_id = c.company_id and (n.employee_id = e.id or n.case_id = c.id)), '[]'));
end $$;

/* ================= 11. legal spend and exposure ================= */
create or replace function public.legal_report(p_company uuid, p_year int default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if p_company not in (select public.legal_dept_cos()) then raise exception 'للشؤون القانونية فقط' using errcode = '42501'; end if;
  return jsonb_build_object(
    'year', p_year,
    'spend_total', (select coalesce(sum(a), 0) from (select f.amount a, f.date d from public.legal_case_fees f where f.company_id = p_company
                      union all select t.amount, t.worked_on from public.legal_time t where t.company_id = p_company and t.amount is not null) s where p_year is null or extract(year from d) = p_year),
    'by_lawyer', coalesce((select jsonb_agg(jsonb_build_object('name', k, 'amount', a) order by a desc) from (
        select coalesce(nullif(btrim(w), ''), '—') k, sum(a) a from (
          select c.lawyer w, f.amount a, f.date d from public.legal_case_fees f join public.legal_cases c on c.id = f.case_id where f.company_id = p_company
          union all select coalesce(t.firm, t.person), t.amount, t.worked_on from public.legal_time t where t.company_id = p_company and t.amount is not null) s
         where p_year is null or extract(year from d) = p_year group by 1) z), '[]'),
    'by_kind', coalesce((select jsonb_agg(jsonb_build_object('kind', k, 'amount', a) order by a desc) from (
        select c.kind k, sum(f.amount) a from public.legal_case_fees f join public.legal_cases c on c.id = f.case_id where f.company_id = p_company and (p_year is null or extract(year from f.date) = p_year) group by 1
        union all select 'matter:' || m.kind, sum(t.amount) from public.legal_time t join public.legal_matters m on m.id = t.matter_id where t.company_id = p_company and t.amount is not null and (p_year is null or extract(year from t.worked_on) = p_year) group by m.kind) z), '[]'),
    'by_year', coalesce((select jsonb_agg(jsonb_build_object('year', y, 'amount', a, 'opened', (select count(*) from public.legal_cases c where c.company_id = p_company and extract(year from coalesce(c.filed_on, c.created_at::date)) = y),
                                 'closed', (select count(*) from public.legal_cases c where c.company_id = p_company and extract(year from c.closed_on) = y)) order by y desc) from (
        select extract(year from d)::int y, sum(a) a from (select f.amount a, f.date d from public.legal_case_fees f where f.company_id = p_company
          union all select t.amount, t.worked_on from public.legal_time t where t.company_id = p_company and t.amount is not null) s group by 1) z), '[]'),
    'hours', (select coalesce(sum(hours), 0) from public.legal_time where company_id = p_company and (p_year is null or extract(year from worked_on) = p_year)),
    'claims_against', (select coalesce(sum(claim_amount), 0) from public.legal_cases where company_id = p_company and status not in ('settled','closed') and our_role = 'defendant'),
    'claims_for', (select coalesce(sum(claim_amount), 0) from public.legal_cases where company_id = p_company and status not in ('settled','closed') and our_role = 'plaintiff'),
    'provisions', (select coalesce(sum(provision), 0) from public.legal_cases where company_id = p_company),
    'possible', (select coalesce(sum(claim_amount), 0) from public.legal_cases where company_id = p_company and status not in ('settled','closed') and likelihood = 'possible'),
    'open_cases', (select count(*) from public.legal_cases where company_id = p_company and status not in ('settled','closed')),
    'results', coalesce((select jsonb_object_agg(result, n) from (select result, count(*) n from public.legal_cases where company_id = p_company and result is not null
        and (p_year is null or extract(year from closed_on) = p_year) group by result) z), '{}'),
    'avg_days', (select round(avg(closed_on - coalesce(filed_on, created_at::date))) from public.legal_cases where company_id = p_company and closed_on is not null
        and (p_year is null or extract(year from closed_on) = p_year)),
    'collected', (select coalesce(sum(l.amount), 0) from public.legal_collections l where l.company_id = p_company and l.kind = 'collection' and (p_year is null or extract(year from l.received_on) = p_year)),
    'written_off', (select coalesce(sum(l.amount), 0) from public.legal_collections l where l.company_id = p_company and l.kind = 'writeoff' and (p_year is null or extract(year from l.received_on) = p_year)),
    'executions_open', (select coalesce(sum(x.amount_due - coalesce((select sum(l.amount) from public.legal_collections l where l.execution_id = x.id and l.kind = 'collection'), 0)), 0)
        from public.legal_executions x where x.company_id = p_company and x.status not in ('collected','closed','failed')),
    'matters_open', (select count(*) from public.legal_matters where company_id = p_company and status <> 'closed'),
    'over_budget', coalesce((select jsonb_agg(jsonb_build_object('no', c.no, 'title', c.title, 'budget', c.fee_budget, 'spent', s)) from (
        select c.*, (select sum(amount) from public.legal_case_fees f where f.case_id = c.id) s from public.legal_cases c where c.company_id = p_company and c.fee_budget is not null) c where s > c.fee_budget), '[]'));
end $$;

/* ================= the team's alerts, with everything new ================= */
create or replace function public.legal_alerts(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today();
begin
  if p_company not in (select public.legal_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'cases_open', (select count(*) from public.legal_cases where company_id = p_company and status not in ('settled','closed')),
    'exposure', (select coalesce(sum(claim_amount), 0) from public.legal_cases where company_id = p_company and status not in ('settled','closed') and our_role = 'defendant'),
    'hearings', coalesce((select jsonb_agg(jsonb_build_object('id', h.id, 'case', c.id, 'no', c.no, 'title', c.title, 'at', h.at, 'place', h.place) order by h.at)
        from public.legal_hearings h join public.legal_cases c on c.id = h.case_id
       where h.company_id = p_company and h.at >= now() - interval '1 day' and h.at < now() + interval '14 days'), '[]'),
    'poa_expiring', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'agent', p.agent, 'expires_on', p.expires_on) order by p.expires_on)
        from public.legal_poas p where p.company_id = p_company and p.status = 'active' and p.expires_on is not null and p.expires_on <= td + 30), '[]'),
    'requests_open', (select count(*) from public.legal_requests where company_id = p_company and status in ('open','in_progress')),
    'requests_late', (select count(*) from public.legal_requests where company_id = p_company and status in ('open','in_progress') and needed_by < td),
    -- 0291: obligations inside their own reminder window (the largest reminder day), the nearest reminder reached
    'obligations', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'title', o.title, 'due', o.due_on, 'owner', o.owner_name, 'late', o.due_on < td,
          'stage', (select min(d) from unnest(o.remind_days) d where o.due_on - td <= d)) order by o.due_on)
        from public.legal_obligations o where o.company_id = p_company and o.status = 'open' and o.due_on - td <= coalesce((select max(d) from unnest(o.remind_days) d), 0)), '[]'),
    'ip_renewals', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'title', i.title, 'expires_on', i.expires_on, 'late', i.expires_on < td) order by i.expires_on)
        from public.legal_ip i where i.company_id = p_company and i.status not in ('abandoned','rejected','expired') and i.expires_on is not null and i.expires_on <= td + i.remind_days), '[]'),
    'notices_due', coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'no', n.no, 'subject', n.subject, 'due', n.response_due, 'late', n.response_due < td) order by n.response_due)
        from public.legal_notices n where n.company_id = p_company and n.status = 'open' and n.response_due is not null and n.response_due <= td + 7), '[]'),
    'tasks_late', (select count(*) from public.legal_matter_tasks where company_id = p_company and status = 'open' and due_on < td),
    'poa_bad_use', coalesce((select jsonb_agg(distinct jsonb_build_object('case', c.id, 'no', c.no, 'title', c.title, 'agent', p.agent))
        from public.legal_poa_uses u join public.legal_poas p on p.id = u.poa_id join public.legal_cases c on c.id = u.case_id
       where u.company_id = p_company and c.status not in ('settled','closed') and (p.status <> 'active' or p.expires_on < td)), '[]'),
    'holds_active', (select count(*) from public.legal_holds where company_id = p_company and status = 'active'),
    'holds_unack', (select count(*) from public.legal_hold_notices n join public.legal_holds h on h.id = n.hold_id where n.company_id = p_company and h.status = 'active' and n.acknowledged_at is null),
    'docs_review', (select count(*) from public.legal_docs where company_id = p_company and status = 'review'));
end $$;

revoke all on function public.legal_hold_issue(uuid, jsonb), public.legal_hold_release(uuid, text), public.legal_hold_ack(uuid),
  public.legal_obligation_done(uuid, text, date), public.legal_obligation_skip(uuid, text), public.legal_calendar(uuid, date, date),
  public.legal_conflict_check(uuid, text, text, uuid), public.legal_template_approve(uuid), public.legal_doc_generate(uuid, jsonb, text), public.legal_doc_decide(uuid, boolean, text),
  public.agreement_version_save(uuid, text, text, text), public.agreement_comment_add(uuid, uuid, text, text, text), public.agreement_comment_resolve(uuid, boolean), public.agreement_deviation(uuid),
  public.legal_collection_add(uuid, jsonb), public.legal_execution_writeoff(uuid, uuid, text), public.legal_labor_file(uuid), public.legal_report(uuid, int), public.legal_alerts(uuid) from public, anon;
grant execute on function public.legal_hold_issue(uuid, jsonb), public.legal_hold_release(uuid, text), public.legal_hold_ack(uuid),
  public.legal_obligation_done(uuid, text, date), public.legal_obligation_skip(uuid, text), public.legal_calendar(uuid, date, date),
  public.legal_conflict_check(uuid, text, text, uuid), public.legal_template_approve(uuid), public.legal_doc_generate(uuid, jsonb, text), public.legal_doc_decide(uuid, boolean, text),
  public.agreement_version_save(uuid, text, text, text), public.agreement_comment_add(uuid, uuid, text, text, text), public.agreement_comment_resolve(uuid, boolean), public.agreement_deviation(uuid),
  public.legal_collection_add(uuid, jsonb), public.legal_execution_writeoff(uuid, uuid, text), public.legal_labor_file(uuid), public.legal_report(uuid, int), public.legal_alerts(uuid) to authenticated;
revoke all on function public.legal_norm(text), public.legal_render(text, jsonb, jsonb) from public, anon;
grant execute on function public.legal_norm(text), public.legal_render(text, jsonb, jsonb) to authenticated;
notify pgrst, 'reload schema';
