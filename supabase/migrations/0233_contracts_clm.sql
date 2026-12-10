-- 0233: contracts, second stage (owner's request 2026-12-10, after comparing with Oracle Enterprise Contracts and SAP Enterprise
-- Contract Management), built on the existing contracts (0133 agreements):
-- * a clause library kept by the legal team (approved clauses only are used; mandatory clauses join every contract of that kind;
--   locked clauses cannot be edited inside a contract);
-- * the contract's life: drafting → legal review (a legal request the legal team answers) → approved → signed (then active);
-- * obligations and deliverables on each contract (ours or theirs, due date, repeating every n months), with alerts;
-- * for the legal team: fees of outside lawyers per case against a budget, and IAS 37 provisions for cases: a provision is booked only
--   when the outflow is probable (IAS 37 ¶14, «more likely than not» ¶23); a possible one is disclosed, not booked (¶86).

create table if not exists public.contract_clauses (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(btrim(title)) between 2 and 150),
  category text not null default 'general' check (category in ('general','payment','liability','confidentiality','termination','disputes','delivery','warranty','other')),
  body text not null check (length(btrim(body)) between 5 and 8000),
  applies_to text check (applies_to is null or applies_to in ('service','maintenance','lease','supply','subscription','consulting','other')),
  mandatory boolean not null default false,
  locked boolean not null default false,
  status text not null default 'draft' check (status in ('draft','approved','retired')),
  version int not null default 1,
  approved_by_name text, approved_at timestamptz,
  created_at timestamptz not null default now()
);
alter table public.agreements add column if not exists lifecycle text check (lifecycle is null or lifecycle in ('draft','legal_review','approved','signed'));
alter table public.agreements add column if not exists legal_request_id uuid references public.legal_requests(id) on delete set null;
alter table public.agreements add column if not exists legal_note text check (legal_note is null or length(legal_note) <= 2000);
alter table public.agreements add column if not exists signed_on date;
alter table public.agreements add column if not exists their_signatory text check (their_signatory is null or length(their_signatory) <= 150);
alter table public.agreements add column if not exists our_signatory text check (our_signatory is null or length(our_signatory) <= 150);
create table if not exists public.agreement_clauses (
  id uuid primary key default gen_random_uuid(),
  agreement_id uuid not null references public.agreements(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  clause_id uuid references public.contract_clauses(id) on delete set null,
  title text not null, body text not null check (length(body) <= 8000),
  locked boolean not null default false,
  sort int not null default 0
);
create table if not exists public.agreement_obligations (
  id uuid primary key default gen_random_uuid(),
  agreement_id uuid not null references public.agreements(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(btrim(title)) between 2 and 200),
  side text not null default 'us' check (side in ('us','them')),
  due date not null,
  every_months int check (every_months is null or every_months between 1 and 24),
  owner_name text check (length(owner_name) <= 150),
  status text not null default 'open' check (status in ('open','done','missed')),
  done_on date, note text check (length(note) <= 1000),
  created_at timestamptz not null default now()
);
alter table public.legal_cases add column if not exists likelihood text check (likelihood is null or likelihood in ('probable','possible','remote'));
alter table public.legal_cases add column if not exists provision numeric(16,2) not null default 0 check (provision >= 0);
alter table public.legal_cases add column if not exists fee_budget numeric(14,2) check (fee_budget is null or fee_budget >= 0);
create table if not exists public.legal_case_fees (
  id uuid primary key default gen_random_uuid(),
  case_id uuid not null references public.legal_cases(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  date date not null default current_date,
  amount numeric(14,2) not null check (amount > 0),
  description text check (length(description) <= 300),
  invoice_no text check (length(invoice_no) <= 60),
  created_at timestamptz not null default now()
);
create index if not exists contract_clauses_co on public.contract_clauses(company_id, status);
create index if not exists agreement_clauses_ag on public.agreement_clauses(agreement_id);
create index if not exists agreement_clauses_co on public.agreement_clauses(company_id);
create index if not exists agreement_clauses_cl on public.agreement_clauses(clause_id);
create index if not exists agreement_obligations_ag on public.agreement_obligations(agreement_id);
create index if not exists agreement_obligations_co on public.agreement_obligations(company_id, status, due);
create index if not exists agreements_legal_req on public.agreements(legal_request_id);
create index if not exists legal_case_fees_case on public.legal_case_fees(case_id);
create index if not exists legal_case_fees_co on public.legal_case_fees(company_id);

alter table public.contract_clauses enable row level security;
alter table public.agreement_clauses enable row level security;
alter table public.agreement_obligations enable row level security;
alter table public.legal_case_fees enable row level security;
-- the library: everyone who writes contracts reads it; the legal team keeps it
create policy contract_clauses_read on public.contract_clauses for select using (company_id in (select public.my_cos()));
create policy contract_clauses_write on public.contract_clauses for all using (company_id in (select public.legal_cos())) with check (company_id in (select public.legal_cos()));
-- a contract's clauses and obligations follow the contract's own rule (sales or purchasing); the legal team reads contracts under review
create policy agreement_clauses_all on public.agreement_clauses for all using (agreement_id in (select a.id from public.agreements a)) with check (agreement_id in (select a.id from public.agreements a));
create policy agreement_clauses_legal on public.agreement_clauses for select using (company_id in (select public.legal_cos()));
create policy agreement_obligations_all on public.agreement_obligations for all using (agreement_id in (select a.id from public.agreements a)) with check (agreement_id in (select a.id from public.agreements a));
create policy agreements_legal on public.agreements for select using (lifecycle is not null and company_id in (select public.legal_cos()));
create policy legal_case_fees_all on public.legal_case_fees for all using (company_id in (select public.legal_cos())) with check (company_id in (select public.legal_cos()));
grant select, insert, update, delete on public.contract_clauses, public.agreement_clauses, public.agreement_obligations, public.legal_case_fees to authenticated;

create or replace function public.clm_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name in ('agreement_clauses','agreement_obligations') then
    if not exists(select 1 from public.agreements a where a.id = new.agreement_id and a.company_id = new.company_id) then raise exception 'العقد ليس في منشأتك'; end if;
    if tg_table_name = 'agreement_clauses' then
      if tg_op = 'UPDATE' then if old.locked and new.body is distinct from old.body then raise exception 'هذا البند مقفل لا يُعدّل في العقد'; end if; end if;
    else
      if new.status = 'done' and new.done_on is null then new.done_on := public.riyadh_today(); end if;
    end if;
  elsif tg_table_name = 'legal_case_fees' then
    if not exists(select 1 from public.legal_cases c where c.id = new.case_id and c.company_id = new.company_id) then raise exception 'القضية ليست في منشأتك'; end if;
  elsif tg_table_name = 'contract_clauses' then
    if tg_op = 'UPDATE' and old.status = 'approved' and (new.body is distinct from old.body or new.title is distinct from old.title) then
      new.status := 'draft'; new.version := old.version + 1; new.approved_by_name := null; new.approved_at := null;   -- an edited clause needs approval again
    end if;
  end if;
  return new;
end $$;
drop trigger if exists clm_guard on public.agreement_clauses;
create trigger clm_guard before insert or update on public.agreement_clauses for each row execute function public.clm_guard();
drop trigger if exists clm_guard on public.agreement_obligations;
create trigger clm_guard before insert or update on public.agreement_obligations for each row execute function public.clm_guard();
drop trigger if exists clm_guard on public.legal_case_fees;
create trigger clm_guard before insert or update on public.legal_case_fees for each row execute function public.clm_guard();
drop trigger if exists clm_guard on public.contract_clauses;
create trigger clm_guard before update on public.contract_clauses for each row execute function public.clm_guard();
-- a repeating obligation done → the next one
create or replace function public.obligation_next() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'done' and old.status <> 'done' and new.every_months is not null then
    insert into public.agreement_obligations(agreement_id, company_id, title, side, due, every_months, owner_name)
    values (new.agreement_id, new.company_id, new.title, new.side, (new.due + make_interval(months => new.every_months))::date, new.every_months, new.owner_name);
  end if;
  return null;
end $$;
drop trigger if exists obligation_next on public.agreement_obligations;
create trigger obligation_next after update of status on public.agreement_obligations for each row execute function public.obligation_next();

create or replace function public.clause_approve(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c public.contract_clauses;
begin
  select * into c from public.contract_clauses where id = p_id;
  if not found or c.company_id not in (select public.legal_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.contract_clauses set status = 'approved', approved_by_name = public.signer_name(c.company_id), approved_at = now() where id = p_id;
end $$;

-- put approved clauses into a contract (mandatory clauses of its kind always join); only while drafting
create or replace function public.agreement_clauses_set(p_agreement uuid, p_clauses uuid[]) returns int
language plpgsql security definer set search_path = public as $$
declare a public.agreements; n int;
begin
  select * into a from public.agreements where id = p_agreement;
  if not found or not public.fin_can(a.company_id, case when a.direction = 'sale' then 'sales' else 'purch' end) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(a.lifecycle, 'draft') not in ('draft') then raise exception 'لا تُغيّر بنود عقد بعد إرساله للمراجعة'; end if;
  delete from public.agreement_clauses where agreement_id = a.id and clause_id is not null and not (clause_id = any(coalesce(p_clauses, '{}')))
    and clause_id not in (select id from public.contract_clauses where company_id = a.company_id and mandatory and status = 'approved' and (applies_to is null or applies_to = a.kind));
  insert into public.agreement_clauses(agreement_id, company_id, clause_id, title, body, locked, sort)
  select a.id, a.company_id, c.id, c.title, c.body, c.locked, row_number() over (order by c.category, c.title)
    from public.contract_clauses c
   where c.company_id = a.company_id and c.status = 'approved'
     and (c.id = any(coalesce(p_clauses, '{}')) or (c.mandatory and (c.applies_to is null or c.applies_to = a.kind)))
     and not exists(select 1 from public.agreement_clauses x where x.agreement_id = a.id and x.clause_id = c.id);
  update public.agreements set lifecycle = coalesce(lifecycle, 'draft') where id = a.id;
  select count(*) into n from public.agreement_clauses where agreement_id = a.id;
  return n;
end $$;

-- send for legal review: a legal request the legal team answers; then the legal team approves or returns it
create or replace function public.agreement_review(p_agreement uuid, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare a public.agreements; rid uuid; pn text;
begin
  select * into a from public.agreements where id = p_agreement;
  if not found or not public.fin_can(a.company_id, case when a.direction = 'sale' then 'sales' else 'purch' end) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(a.lifecycle, 'draft') <> 'draft' then raise exception 'العقد مُرسل للمراجعة من قبل'; end if;
  select name into pn from public.parties where id = a.party_id;
  insert into public.legal_requests(company_id, no, requester, requester_name, kind, subject, body)
  values (a.company_id, public.next_doc_no(a.company_id, 'LR'), (select auth.uid()), public.signer_name(a.company_id), 'contract_review',
          left('مراجعة عقد ' || a.no || ': ' || a.title, 200),
          left(concat_ws(E'\n', 'الطرف: ' || coalesce(pn, ''), 'القيمة: ' || a.value, 'المدة: ' || a.start_date || coalesce(' – ' || a.end_date, ''), nullif(btrim(coalesce(p_note, '')), '')), 4000))
  returning id into rid;
  update public.agreements set lifecycle = 'legal_review', legal_request_id = rid, legal_note = null where id = a.id;
  return rid;
end $$;
create or replace function public.agreement_legal_decide(p_agreement uuid, p_ok boolean, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare a public.agreements;
begin
  select * into a from public.agreements where id = p_agreement;
  if not found or a.company_id not in (select public.legal_cos()) then raise exception 'للشؤون القانونية فقط' using errcode = '42501'; end if;
  if a.lifecycle <> 'legal_review' then raise exception 'العقد ليس قيد المراجعة القانونية'; end if;
  if not p_ok and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب الملاحظات المطلوب تعديلها'; end if;
  update public.agreements set lifecycle = case when p_ok then 'approved' else 'draft' end, legal_note = nullif(btrim(coalesce(p_note, '')), '') where id = a.id;
  if a.legal_request_id is not null then
    update public.legal_requests set status = 'answered', answered_at = coalesce(answered_at, now()), assignee_name = coalesce(assignee_name, public.signer_name(a.company_id)),
           answer = coalesce(nullif(btrim(coalesce(p_note, '')), ''), case when p_ok then 'معتمد قانونيا' else answer end) where id = a.legal_request_id;
  end if;
end $$;
create or replace function public.agreement_signed(p_agreement uuid, p_on date, p_ours text, p_theirs text) returns void
language plpgsql security definer set search_path = public as $$
declare a public.agreements;
begin
  select * into a from public.agreements where id = p_agreement;
  if not found or not public.fin_can(a.company_id, case when a.direction = 'sale' then 'sales' else 'purch' end) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if a.lifecycle <> 'approved' then raise exception 'يُوقّع العقد بعد اعتماده قانونيا'; end if;
  update public.agreements set lifecycle = 'signed', signed_on = coalesce(p_on, public.riyadh_today()), our_signatory = nullif(btrim(coalesce(p_ours, '')), ''),
         their_signatory = nullif(btrim(coalesce(p_theirs, '')), ''), status = case when status = 'draft' then 'active' else status end where id = a.id;
end $$;

-- obligations due within 14 days or overdue, for the bell and the legal page
create or replace function public.obligations_due(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'agreement', a.id, 'no', a.no, 'title', o.title, 'side', o.side, 'due', o.due, 'late', o.due < public.riyadh_today()) order by o.due), '[]')
    from public.agreement_obligations o join public.agreements a on a.id = o.agreement_id
   where o.company_id = p_company and o.status = 'open' and o.due <= public.riyadh_today() + 14
     and (public.fin_can(p_company, case when a.direction = 'sale' then 'sales' else 'purch' end) or p_company in (select public.legal_cos()))
$$;

alter table public.journal_entries drop constraint if exists journal_entries_source_check;
alter table public.journal_entries add constraint journal_entries_source_check check (source in ('manual','reversal','sales','purchase','receipt','payment',
  'stock','payroll','payroll_pay','advance','expense','opening','sales_return','purchase_return','asset','depreciation','cheque','closing','petty','trip','vehicle',
  'prepaid','bank','loan','guarantee','zakat','project','pos','production','landed','deferred','wht','fx','allocation','loyalty','leave_prov','lease','giftcard',
  'contract','ecl','inv_wd','legal'));

-- IAS 37: book (or reverse) the provision of a case; only a probable outflow is booked
create or replace function public.ensure_legal_accounts(p_company uuid) returns void language sql security definer set search_path = public as $$
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header) values
    (p_company, '2660', 'مخصص القضايا والمطالبات', 'Provision for legal claims', 'liab', '2000', false),
    (p_company, '5970', 'مصروف مخصص القضايا', 'Legal claims provision expense', 'exp', '5000', false)
  on conflict do nothing;
$$;
create or replace function public.legal_provision_set(p_case uuid, p_likelihood text, p_amount numeric, p_date date default null) returns numeric
language plpgsql security definer set search_path = public as $$
declare c public.legal_cases; target numeric; delta numeric;
begin
  select * into c from public.legal_cases where id = p_case for update;
  if not found or c.company_id not in (select public.legal_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not public.has_role(c.company_id, array['owner','admin','finance','accountant']) then raise exception 'قيد المخصص للمالية أو المالك' using errcode = '42501'; end if;
  if p_likelihood not in ('probable','possible','remote') then raise exception 'اختر احتمال الخسارة'; end if;
  target := case when p_likelihood = 'probable' then round(coalesce(p_amount, 0), 2) else 0 end;
  if target < 0 then raise exception 'المبلغ لا يكون سالبا'; end if;
  delta := target - c.provision;
  if delta <> 0 then
    perform public.ensure_legal_accounts(c.company_id);
    perform public.post_journal(c.company_id, coalesce(p_date, public.riyadh_today()), 'مخصص قضية ' || c.no || ': ' || c.title, 'legal', c.id,
      case when delta > 0 then jsonb_build_array(jsonb_build_object('a', '5970', 'd', delta, 'c', 0), jsonb_build_object('a', '2660', 'd', 0, 'c', delta))
           else jsonb_build_array(jsonb_build_object('a', '2660', 'd', -delta, 'c', 0), jsonb_build_object('a', '5970', 'd', 0, 'c', -delta)) end);
  end if;
  update public.legal_cases set likelihood = p_likelihood, provision = target where id = c.id;
  return delta;
end $$;

revoke all on function public.clause_approve(uuid), public.agreement_clauses_set(uuid, uuid[]), public.agreement_review(uuid, text), public.agreement_legal_decide(uuid, boolean, text),
  public.agreement_signed(uuid, date, text, text), public.obligations_due(uuid), public.legal_provision_set(uuid, text, numeric, date) from public, anon;
grant execute on function public.clause_approve(uuid), public.agreement_clauses_set(uuid, uuid[]), public.agreement_review(uuid, text), public.agreement_legal_decide(uuid, boolean, text),
  public.agreement_signed(uuid, date, text, text), public.obligations_due(uuid), public.legal_provision_set(uuid, text, numeric, date) to authenticated;
revoke all on function public.clm_guard(), public.obligation_next(), public.ensure_legal_accounts(uuid) from public, anon, authenticated;
notify pgrst, 'reload schema';
