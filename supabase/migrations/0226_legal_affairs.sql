-- 0226: «الشؤون القانونية» (owner's request 2026-12-09, Waad for large companies): the legal team (named by the owner or the
-- system admin), cases with their hearings, powers of attorney with their expiry, and legal requests (consultations, contract
-- reviews, notices) any member can raise. Waad states no legal deadline (appeal or objection periods): every date is the user's.
-- Rules check sets once per query (0219): legal_cos() = the user's companies where he is owner/admin or on the legal team.

create table if not exists public.legal_team (
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null,
  added_by uuid, added_at timestamptz not null default now(),
  primary key (company_id, user_id)
);
create table if not exists public.legal_cases (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  title text not null check (length(btrim(title)) between 3 and 200),
  kind text not null default 'commercial' check (kind in ('labor','commercial','administrative','execution','criminal','real_estate','other')),
  our_role text not null default 'defendant' check (our_role in ('plaintiff','defendant','other')),
  opponent text check (length(opponent) <= 200),
  court text check (length(court) <= 200),
  case_no text check (length(case_no) <= 80),
  filed_on date,
  claim_amount numeric(16,2) check (claim_amount is null or claim_amount >= 0),
  lawyer text check (length(lawyer) <= 150),
  fees numeric(14,2) check (fees is null or fees >= 0),
  employee_id uuid references public.employees(id) on delete set null,
  party_id uuid references public.parties(id) on delete set null,
  status text not null default 'open' check (status in ('open','judgment','appeal','execution','settled','closed')),
  outcome text check (length(outcome) <= 2000),
  judgment_amount numeric(16,2) check (judgment_amount is null or judgment_amount >= 0),
  closed_on date,
  notes text check (length(notes) <= 4000),
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
create table if not exists public.legal_hearings (
  id uuid primary key default gen_random_uuid(),
  case_id uuid not null references public.legal_cases(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  at timestamptz not null,
  place text check (length(place) <= 200),
  attendee text check (length(attendee) <= 150),
  notes text check (length(notes) <= 2000),
  result text check (length(result) <= 2000),
  created_at timestamptz not null default now()
);
create table if not exists public.legal_poas (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text check (length(no) <= 80),
  agent text not null check (length(btrim(agent)) between 2 and 150),
  agent_id_no text check (length(agent_id_no) <= 30),
  scope text not null check (length(btrim(scope)) between 2 and 2000),
  issued_on date, expires_on date,
  status text not null default 'active' check (status in ('active','revoked','expired')),
  revoked_on date,
  notes text check (length(notes) <= 1000),
  created_at timestamptz not null default now()
);
create table if not exists public.legal_requests (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  requester uuid not null default auth.uid(), requester_name text,
  kind text not null default 'consultation' check (kind in ('consultation','contract_review','notice','dispute','other')),
  subject text not null check (length(btrim(subject)) between 3 and 200),
  body text check (length(body) <= 4000),
  needed_by date,
  status text not null default 'open' check (status in ('open','in_progress','answered','closed')),
  assignee_name text,
  answer text check (length(answer) <= 6000),
  answered_at timestamptz,
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
create index if not exists legal_cases_co on public.legal_cases(company_id, status);
create index if not exists legal_cases_emp on public.legal_cases(employee_id);
create index if not exists legal_cases_party on public.legal_cases(party_id);
create index if not exists legal_hearings_case on public.legal_hearings(case_id);
create index if not exists legal_hearings_co on public.legal_hearings(company_id, at);
create index if not exists legal_poas_co on public.legal_poas(company_id);
create index if not exists legal_requests_co on public.legal_requests(company_id, status);
create index if not exists legal_requests_req on public.legal_requests(requester);

create or replace function public.legal_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m
   where m.user_id = (select auth.uid()) and public.is_member(m.company_id)
     and (public.has_role(m.company_id, array['owner','admin']) or exists(select 1 from public.legal_team t where t.company_id = m.company_id and t.user_id = m.user_id))
$$;
revoke all on function public.legal_cos() from public, anon;
grant execute on function public.legal_cos() to authenticated;

alter table public.legal_team enable row level security;
alter table public.legal_cases enable row level security;
alter table public.legal_hearings enable row level security;
alter table public.legal_poas enable row level security;
alter table public.legal_requests enable row level security;
create policy legal_team_read on public.legal_team for select using (company_id in (select public.my_cos()));
create policy legal_cases_all on public.legal_cases for all using (company_id in (select public.legal_cos())) with check (company_id in (select public.legal_cos()));
create policy legal_hearings_all on public.legal_hearings for all using (company_id in (select public.legal_cos())) with check (company_id in (select public.legal_cos()));
create policy legal_poas_all on public.legal_poas for all using (company_id in (select public.legal_cos())) with check (company_id in (select public.legal_cos()));
create policy legal_requests_team on public.legal_requests for select using (company_id in (select public.legal_cos()));
create policy legal_requests_mine on public.legal_requests for select using (requester = (select auth.uid()));
grant select on public.legal_team, public.legal_requests to authenticated;
grant select, insert, update, delete on public.legal_cases, public.legal_hearings, public.legal_poas to authenticated;

-- case numbers LC-NNNN on insert (the screen does not type them)
create or replace function public.legal_cases_no() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.no is null or btrim(new.no) = '' then new.no := public.next_doc_no(new.company_id, 'LC'); end if;
  return new;
end $$;
drop trigger if exists legal_cases_no on public.legal_cases;
create trigger legal_cases_no before insert on public.legal_cases for each row execute function public.legal_cases_no();
-- the opponent picked from customers/suppliers and the employee in a labour case must be of the same company
drop trigger if exists party_company_guard on public.legal_cases;
create trigger party_company_guard before insert or update of party_id, company_id on public.legal_cases for each row execute function public.party_company_guard();
create or replace function public.legal_cases_emp_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.employee_id is not null and not exists(select 1 from public.employees e where e.id = new.employee_id and e.company_id = new.company_id) then raise exception 'الموظف ليس في منشأتك'; end if;
  return new;
end $$;
drop trigger if exists legal_cases_emp_guard on public.legal_cases;
create trigger legal_cases_emp_guard before insert or update of employee_id, company_id on public.legal_cases for each row execute function public.legal_cases_emp_guard();
-- a hearing belongs to a case of the same company
create or replace function public.legal_hearings_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.legal_cases c where c.id = new.case_id and c.company_id = new.company_id) then raise exception 'القضية ليست في منشأتك'; end if;
  return new;
end $$;
drop trigger if exists legal_hearings_guard on public.legal_hearings;
create trigger legal_hearings_guard before insert or update on public.legal_hearings for each row execute function public.legal_hearings_guard();

create or replace function public.legal_team_set(p_company uuid, p_user uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if not exists(select 1 from public.members where company_id = p_company and user_id = p_user) then raise exception 'المستخدم ليس في منشأتك'; end if;
  if p_on then insert into public.legal_team(company_id, user_id, added_by) values (p_company, p_user, (select auth.uid())) on conflict do nothing;
  else delete from public.legal_team where company_id = p_company and user_id = p_user; end if;
end $$;

-- a legal request from any member (LR-NNNN); the legal team answers it
create or replace function public.legal_request_open(p_company uuid, p_kind text, p_subject text, p_body text, p_needed_by date default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare id uuid;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.legal_requests(company_id, no, requester, requester_name, kind, subject, body, needed_by)
  values (p_company, public.next_doc_no(p_company, 'LR'), (select auth.uid()), public.signer_name(p_company), coalesce(p_kind, 'consultation'), btrim(p_subject), nullif(btrim(coalesce(p_body, '')), ''), p_needed_by)
  returning legal_requests.id into id;
  return id;
end $$;
create or replace function public.legal_request_answer(p_id uuid, p_status text, p_answer text default null) returns void
language plpgsql security definer set search_path = public as $$
declare r public.legal_requests;
begin
  select * into r from public.legal_requests where id = p_id;
  if not found then raise exception 'غير موجود'; end if;
  if r.company_id not in (select public.legal_cos()) and not (r.requester = (select auth.uid()) and p_status = 'closed') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.legal_requests set status = p_status,
         answer = case when r.company_id in (select public.legal_cos()) then coalesce(nullif(btrim(coalesce(p_answer, '')), ''), answer) else answer end,
         answered_at = case when p_status = 'answered' then coalesce(answered_at, now()) else answered_at end,
         assignee_name = case when r.company_id in (select public.legal_cos()) then coalesce(assignee_name, public.signer_name(r.company_id)) else assignee_name end
   where id = p_id;
end $$;

-- what needs the legal team's attention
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
    'requests_late', (select count(*) from public.legal_requests where company_id = p_company and status in ('open','in_progress') and needed_by < td));
end $$;
revoke all on function public.legal_team_set(uuid, uuid, boolean), public.legal_request_open(uuid, text, text, text, date), public.legal_request_answer(uuid, text, text),
  public.legal_alerts(uuid) from public, anon;
grant execute on function public.legal_team_set(uuid, uuid, boolean), public.legal_request_open(uuid, text, text, text, date), public.legal_request_answer(uuid, text, text),
  public.legal_alerts(uuid) to authenticated;
revoke all on function public.legal_cases_no(), public.legal_hearings_guard(), public.legal_cases_emp_guard() from public, anon, authenticated;
notify pgrst, 'reload schema';
