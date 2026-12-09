-- 0227: «الحوكمة ومجلس الإدارة» (owner's request 2026-12-09, Waad for large companies): the board, its committees and the general
-- assembly with their members, meetings (agenda, attendance, quorum, minutes), resolutions with who carries them out and by when
-- (follow-up and overdue alerts), and the delegation-of-authority matrix (who approves what up to which amount). Waad states no
-- legal quorum or notice period: the company records its own. Access: owner/admin or the governance team (the board secretary).

create table if not exists public.gov_team (
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null,
  added_by uuid, added_at timestamptz not null default now(),
  primary key (company_id, user_id)
);
create table if not exists public.gov_bodies (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 120),
  kind text not null default 'board' check (kind in ('board','committee','assembly','management','other')),
  mandate text check (length(mandate) <= 2000),
  term_from date, term_to date,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists public.gov_members (
  id uuid primary key default gen_random_uuid(),
  body_id uuid not null references public.gov_bodies(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 150),
  role text not null default 'member' check (role in ('chair','vice_chair','member','independent','secretary','observer')),
  employee_id uuid references public.employees(id) on delete set null,
  since date, until date,
  created_at timestamptz not null default now()
);
create table if not exists public.gov_meetings (
  id uuid primary key default gen_random_uuid(),
  body_id uuid not null references public.gov_bodies(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  at timestamptz not null,
  place text check (length(place) <= 200),
  agenda text check (length(agenda) <= 6000),
  attendees text check (length(attendees) <= 2000),
  quorum_met boolean,
  minutes text check (length(minutes) <= 20000),
  status text not null default 'planned' check (status in ('planned','held','cancelled')),
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
create table if not exists public.gov_resolutions (
  id uuid primary key default gen_random_uuid(),
  meeting_id uuid not null references public.gov_meetings(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  text text not null check (length(btrim(text)) between 3 and 4000),
  votes_for int check (votes_for >= 0), votes_against int check (votes_against >= 0), votes_abstain int check (votes_abstain >= 0),
  owner_name text check (length(owner_name) <= 150),
  owner_emp uuid references public.employees(id) on delete set null,
  due date,
  status text not null default 'open' check (status in ('open','in_progress','done','cancelled')),
  done_on date,
  followup text check (length(followup) <= 4000),
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
create table if not exists public.doa_rules (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  area text not null check (length(btrim(area)) between 2 and 120),
  action text not null check (length(btrim(action)) between 2 and 200),
  limit_from numeric(16,2) check (limit_from is null or limit_from >= 0),
  limit_to numeric(16,2) check (limit_to is null or limit_to >= 0),
  approver text not null check (length(btrim(approver)) between 2 and 150),
  second_approver text check (length(second_approver) <= 150),
  notes text check (length(notes) <= 1000),
  sort int not null default 0,
  created_at timestamptz not null default now(),
  check (limit_to is null or limit_from is null or limit_to >= limit_from)
);
create index if not exists gov_bodies_co on public.gov_bodies(company_id);
create index if not exists gov_members_body on public.gov_members(body_id);
create index if not exists gov_members_co on public.gov_members(company_id);
create index if not exists gov_members_emp on public.gov_members(employee_id);
create index if not exists gov_meetings_body on public.gov_meetings(body_id);
create index if not exists gov_meetings_co on public.gov_meetings(company_id, at);
create index if not exists gov_resolutions_meeting on public.gov_resolutions(meeting_id);
create index if not exists gov_resolutions_co on public.gov_resolutions(company_id, status);
create index if not exists gov_resolutions_emp on public.gov_resolutions(owner_emp);
create index if not exists doa_rules_co on public.doa_rules(company_id, sort);

create or replace function public.gov_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m
   where m.user_id = (select auth.uid()) and public.is_member(m.company_id)
     and (public.has_role(m.company_id, array['owner','admin']) or exists(select 1 from public.gov_team t where t.company_id = m.company_id and t.user_id = m.user_id))
$$;
revoke all on function public.gov_cos() from public, anon;
grant execute on function public.gov_cos() to authenticated;

alter table public.gov_team enable row level security;
alter table public.gov_bodies enable row level security;
alter table public.gov_members enable row level security;
alter table public.gov_meetings enable row level security;
alter table public.gov_resolutions enable row level security;
alter table public.doa_rules enable row level security;
create policy gov_team_read on public.gov_team for select using (company_id in (select public.my_cos()));
create policy gov_bodies_all on public.gov_bodies for all using (company_id in (select public.gov_cos())) with check (company_id in (select public.gov_cos()));
create policy gov_members_all on public.gov_members for all using (company_id in (select public.gov_cos())) with check (company_id in (select public.gov_cos()));
create policy gov_meetings_all on public.gov_meetings for all using (company_id in (select public.gov_cos())) with check (company_id in (select public.gov_cos()));
create policy gov_resolutions_all on public.gov_resolutions for all using (company_id in (select public.gov_cos())) with check (company_id in (select public.gov_cos()));
-- the person a resolution is assigned to sees it (to know what is expected and by when)
create policy gov_resolutions_mine on public.gov_resolutions for select using (owner_emp in (select public.my_emp_ids()));
-- the delegation-of-authority matrix is read by every member of the company (who approves what), written by the governance team
create policy doa_read on public.doa_rules for select using (company_id in (select public.my_cos()));
create policy doa_write on public.doa_rules for all using (company_id in (select public.gov_cos())) with check (company_id in (select public.gov_cos()));
grant select on public.gov_team to authenticated;
grant select, insert, update, delete on public.gov_bodies, public.gov_members, public.gov_meetings, public.gov_resolutions, public.doa_rules to authenticated;

-- numbers and links: a meeting MT-NNNN of a body of the same company; a resolution RS-NNNN of a meeting of the same company
create or replace function public.gov_meetings_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.gov_bodies b where b.id = new.body_id and b.company_id = new.company_id) then raise exception 'المجلس أو اللجنة ليس في منشأتك'; end if;
  if tg_op = 'INSERT' and (new.no is null or btrim(new.no) = '') then new.no := public.next_doc_no(new.company_id, 'MT'); end if;
  return new;
end $$;
drop trigger if exists gov_meetings_guard on public.gov_meetings;
create trigger gov_meetings_guard before insert or update on public.gov_meetings for each row execute function public.gov_meetings_guard();
create or replace function public.gov_resolutions_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.gov_meetings m where m.id = new.meeting_id and m.company_id = new.company_id) then raise exception 'الاجتماع ليس في منشأتك'; end if;
  if new.owner_emp is not null and not exists(select 1 from public.employees e where e.id = new.owner_emp and e.company_id = new.company_id) then raise exception 'الموظف ليس في منشأتك'; end if;
  if tg_op = 'INSERT' and (new.no is null or btrim(new.no) = '') then new.no := public.next_doc_no(new.company_id, 'RS'); end if;
  if new.status = 'done' and new.done_on is null then new.done_on := public.riyadh_today(); end if;
  return new;
end $$;
drop trigger if exists gov_resolutions_guard on public.gov_resolutions;
create trigger gov_resolutions_guard before insert or update on public.gov_resolutions for each row execute function public.gov_resolutions_guard();
create or replace function public.gov_members_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.gov_bodies b where b.id = new.body_id and b.company_id = new.company_id) then raise exception 'المجلس أو اللجنة ليس في منشأتك'; end if;
  if new.employee_id is not null and not exists(select 1 from public.employees e where e.id = new.employee_id and e.company_id = new.company_id) then raise exception 'الموظف ليس في منشأتك'; end if;
  return new;
end $$;
drop trigger if exists gov_members_guard on public.gov_members;
create trigger gov_members_guard before insert or update on public.gov_members for each row execute function public.gov_members_guard();
-- the person responsible for a resolution reports progress on it (status and follow-up only)
create or replace function public.gov_resolution_progress(p_id uuid, p_status text, p_followup text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.gov_resolutions;
begin
  select * into r from public.gov_resolutions where id = p_id;
  if not found or not (r.company_id in (select public.gov_cos()) or r.owner_emp in (select public.my_emp_ids())) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_status not in ('open','in_progress','done') then raise exception 'حالة غير صحيحة'; end if;
  update public.gov_resolutions set status = p_status, followup = coalesce(nullif(btrim(coalesce(p_followup, '')), ''), followup) where id = p_id;
end $$;

create or replace function public.gov_team_set(p_company uuid, p_user uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if not exists(select 1 from public.members where company_id = p_company and user_id = p_user) then raise exception 'المستخدم ليس في منشأتك'; end if;
  if p_on then insert into public.gov_team(company_id, user_id, added_by) values (p_company, p_user, (select auth.uid())) on conflict do nothing;
  else delete from public.gov_team where company_id = p_company and user_id = p_user; end if;
end $$;

create or replace function public.gov_alerts(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today();
begin
  if p_company not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'meetings', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'no', m.no, 'body', b.name, 'at', m.at, 'place', m.place) order by m.at)
        from public.gov_meetings m join public.gov_bodies b on b.id = m.body_id
       where m.company_id = p_company and m.status = 'planned' and m.at >= now() - interval '1 day' and m.at < now() + interval '30 days'), '[]'),
    'minutes_missing', (select count(*) from public.gov_meetings where company_id = p_company and status = 'held' and coalesce(btrim(minutes), '') = ''),
    'open', (select count(*) from public.gov_resolutions where company_id = p_company and status in ('open','in_progress')),
    'overdue', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'no', r.no, 'text', left(r.text, 120), 'owner', r.owner_name, 'due', r.due) order by r.due)
        from public.gov_resolutions r where r.company_id = p_company and r.status in ('open','in_progress') and r.due < td), '[]'),
    'due_soon', (select count(*) from public.gov_resolutions where company_id = p_company and status in ('open','in_progress') and due between td and td + 14),
    'terms_ending', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'term_to', b.term_to))
        from public.gov_bodies b where b.company_id = p_company and b.active and b.term_to between td - 30 and td + 90), '[]'));
end $$;
revoke all on function public.gov_team_set(uuid, uuid, boolean), public.gov_alerts(uuid), public.gov_resolution_progress(uuid, text, text) from public, anon;
grant execute on function public.gov_team_set(uuid, uuid, boolean), public.gov_alerts(uuid), public.gov_resolution_progress(uuid, text, text) to authenticated;
revoke all on function public.gov_meetings_guard(), public.gov_resolutions_guard(), public.gov_members_guard() from public, anon, authenticated;
notify pgrst, 'reload schema';
