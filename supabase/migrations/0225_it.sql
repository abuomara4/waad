-- 0225: «تقنية المعلومات» (owner's request 2026-12-09, Waad for large companies): the IT team (named by the owner or the system
-- admin), company devices, software and subscriptions with their seats, each employee's access to outside systems with periodic
-- reviews, and an internal helpdesk any employee can use. Rules check sets once per query (0219): it_cos() = the user's companies
-- where he is owner/admin or on the IT team. Response targets by priority are the company's own figures (urgent 4 h, high 1 day,
-- normal 3 days, low 5 days by default), not a legal rule.

create table if not exists public.it_team (
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null,
  added_by uuid, added_at timestamptz not null default now(),
  primary key (company_id, user_id)
);
create table if not exists public.it_assets (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  tag text not null check (length(btrim(tag)) between 1 and 40),
  kind text not null default 'laptop' check (kind in ('laptop','desktop','phone','tablet','monitor','printer','server','network','storage','other')),
  brand text check (length(brand) <= 60), model text check (length(model) <= 80), serial text check (length(serial) <= 80),
  purchased_on date, cost numeric(14,2) check (cost is null or cost >= 0), warranty_until date,
  status text not null default 'in_stock' check (status in ('in_stock','assigned','repair','retired','lost')),
  employee_id uuid references public.employees(id) on delete set null,
  assigned_on date, location text check (length(location) <= 120), notes text check (length(notes) <= 1000),
  created_at timestamptz not null default now(),
  unique (company_id, tag)
);
create index if not exists it_assets_emp on public.it_assets(employee_id);
create table if not exists public.it_software (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 120),
  vendor text check (length(vendor) <= 120),
  kind text not null default 'subscription' check (kind in ('subscription','perpetual','free','domain','cloud')),
  seats int check (seats is null or seats >= 0),
  cost numeric(14,2) check (cost is null or cost >= 0),
  billing text not null default 'yearly' check (billing in ('monthly','yearly','once')),
  renews_on date, auto_renew boolean not null default true,
  owner_emp uuid references public.employees(id) on delete set null,
  notes text check (length(notes) <= 1000), active boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists public.it_software_users (
  software_id uuid not null references public.it_software(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  since date not null default current_date,
  primary key (software_id, employee_id)
);
create index if not exists it_software_users_emp on public.it_software_users(employee_id);
create table if not exists public.it_access (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  system text not null check (length(btrim(system)) between 2 and 120),
  level text check (length(level) <= 80),
  granted_on date not null default current_date, granted_by text check (length(granted_by) <= 120),
  revoked_on date, revoked_by text check (length(revoked_by) <= 120),
  reviewed_on date, reviewed_by text check (length(reviewed_by) <= 120),
  notes text check (length(notes) <= 500),
  created_at timestamptz not null default now()
);
create index if not exists it_access_emp on public.it_access(employee_id);
create index if not exists it_access_co on public.it_access(company_id) where revoked_on is null;
create table if not exists public.it_tickets (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  requester uuid not null default auth.uid(),
  requester_name text,
  employee_id uuid references public.employees(id) on delete set null,
  category text not null check (category in ('hardware','software','access','network','email','printer','other')),
  priority text not null default 'normal' check (priority in ('low','normal','high','urgent')),
  subject text not null check (length(btrim(subject)) between 3 and 200),
  body text check (length(body) <= 4000),
  asset_id uuid references public.it_assets(id) on delete set null,
  status text not null default 'open' check (status in ('open','in_progress','waiting','resolved','closed')),
  assignee uuid, assignee_name text,
  due_at timestamptz not null,
  resolved_at timestamptz, resolution text check (length(resolution) <= 2000),
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
create index if not exists it_tickets_co on public.it_tickets(company_id, status);
create index if not exists it_tickets_req on public.it_tickets(requester);
create table if not exists public.it_ticket_notes (
  id uuid primary key default gen_random_uuid(),
  ticket_id uuid not null references public.it_tickets(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  by_user uuid not null default auth.uid(), by_name text,
  body text not null check (length(btrim(body)) between 1 and 2000),
  at timestamptz not null default now()
);
create index if not exists it_ticket_notes_t on public.it_ticket_notes(ticket_id);

create index if not exists it_software_co on public.it_software(company_id);
create index if not exists it_software_users_co on public.it_software_users(company_id);
create index if not exists it_access_company on public.it_access(company_id);
create index if not exists it_ticket_notes_co on public.it_ticket_notes(company_id);
create index if not exists it_software_owner on public.it_software(owner_emp);
create index if not exists it_tickets_asset on public.it_tickets(asset_id);

-- who is on the IT side: owner / system admin, or a member the owner put on the IT team
create or replace function public.it_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m
   where m.user_id = (select auth.uid()) and public.is_member(m.company_id)
     and (public.has_role(m.company_id, array['owner','admin']) or exists(select 1 from public.it_team t where t.company_id = m.company_id and t.user_id = m.user_id))
$$;
revoke all on function public.it_cos() from public, anon;
grant execute on function public.it_cos() to authenticated;

alter table public.it_team enable row level security;
alter table public.it_assets enable row level security;
alter table public.it_software enable row level security;
alter table public.it_software_users enable row level security;
alter table public.it_access enable row level security;
alter table public.it_tickets enable row level security;
alter table public.it_ticket_notes enable row level security;

create policy it_team_read on public.it_team for select using (company_id in (select public.my_cos()));
create policy it_assets_all on public.it_assets for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_assets_mine on public.it_assets for select using (employee_id in (select public.my_emp_ids()));
create policy it_software_all on public.it_software for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_software_users_all on public.it_software_users for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_access_all on public.it_access for all using (company_id in (select public.it_cos())) with check (company_id in (select public.it_cos()));
create policy it_access_mine on public.it_access for select using (employee_id in (select public.my_emp_ids()));
create policy it_tickets_team on public.it_tickets for select using (company_id in (select public.it_cos()));
create policy it_tickets_mine on public.it_tickets for select using (requester = (select auth.uid()));
create policy it_notes_read on public.it_ticket_notes for select using (exists(select 1 from public.it_tickets t where t.id = ticket_id));
grant select on public.it_team, public.it_tickets, public.it_ticket_notes to authenticated;
grant select, insert, update, delete on public.it_assets, public.it_software, public.it_software_users, public.it_access to authenticated;

-- the IT team: set by the owner or the system admin
create or replace function public.it_team_set(p_company uuid, p_user uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if not exists(select 1 from public.members where company_id = p_company and user_id = p_user) then raise exception 'المستخدم ليس في منشأتك'; end if;
  if p_on then insert into public.it_team(company_id, user_id, added_by) values (p_company, p_user, (select auth.uid())) on conflict do nothing;
  else delete from public.it_team where company_id = p_company and user_id = p_user; end if;
end $$;

-- a ticket from any member of the company; the number IT-NNNN, the response target from the priority
create or replace function public.it_ticket_open(p_company uuid, p_category text, p_priority text, p_subject text, p_body text, p_asset uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare id uuid;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_asset is not null and not exists(select 1 from public.it_assets a where a.id = p_asset and a.company_id = p_company) then raise exception 'الجهاز ليس في منشأتك'; end if;
  insert into public.it_tickets(company_id, no, requester, requester_name, employee_id, category, priority, subject, body, asset_id, due_at)
  values (p_company, public.next_doc_no(p_company, 'IT'), (select auth.uid()), public.signer_name(p_company), public.my_employee(p_company), p_category, coalesce(p_priority, 'normal'),
          btrim(p_subject), nullif(btrim(coalesce(p_body, '')), ''), p_asset,
          now() + case coalesce(p_priority, 'normal') when 'urgent' then interval '4 hours' when 'high' then interval '1 day' when 'low' then interval '5 days' else interval '3 days' end)
  returning it_tickets.id into id;
  return id;
end $$;

-- the IT team moves a ticket; the requester may close his own or reopen it with a note
create or replace function public.it_ticket_update(p_id uuid, p_status text, p_assignee uuid default null, p_resolution text default null) returns void
language plpgsql security definer set search_path = public as $$
declare t public.it_tickets; team boolean;
begin
  select * into t from public.it_tickets where id = p_id;
  if not found then raise exception 'غير موجود'; end if;
  team := t.company_id in (select public.it_cos());
  if not team and not (t.requester = (select auth.uid()) and p_status in ('closed','open')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_assignee is not null and not exists(select 1 from public.members m where m.company_id = t.company_id and m.user_id = p_assignee) then raise exception 'المكلّف ليس في منشأتك'; end if;
  update public.it_tickets set status = p_status,
         assignee = case when team and p_assignee is not null then p_assignee else assignee end,
         assignee_name = case when team and p_assignee is not null then (select coalesce(e.full_name, u.email) from public.members m join auth.users u on u.id = m.user_id left join public.employees e on e.id = m.employee_id where m.company_id = t.company_id and m.user_id = p_assignee) else assignee_name end,
         resolved_at = case when p_status in ('resolved','closed') then coalesce(resolved_at, now()) else null end,
         resolution = coalesce(nullif(btrim(coalesce(p_resolution, '')), ''), resolution)
   where id = p_id;
end $$;

create or replace function public.it_ticket_note(p_id uuid, p_body text) returns void
language plpgsql security definer set search_path = public as $$
declare t public.it_tickets;
begin
  select * into t from public.it_tickets where id = p_id;
  if not found or not (t.company_id in (select public.it_cos()) or t.requester = (select auth.uid())) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.it_ticket_notes(ticket_id, company_id, by_name, body) values (p_id, t.company_id, public.signer_name(t.company_id), btrim(p_body));
end $$;

-- what needs the IT team's attention (counts and short lists, for the IT page and the bell)
create or replace function public.it_alerts(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today();
begin
  if p_company not in (select public.it_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'tickets_open', (select count(*) from public.it_tickets where company_id = p_company and status in ('open','in_progress','waiting')),
    'tickets_late', (select count(*) from public.it_tickets where company_id = p_company and status in ('open','in_progress','waiting') and due_at < now()),
    'renewals', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'renews_on', s.renews_on, 'cost', s.cost) order by s.renews_on)
        from public.it_software s where s.company_id = p_company and s.active and s.renews_on between td - 30 and td + 30), '[]'),
    'seats_over', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'seats', s.seats, 'used', u.n))
        from public.it_software s join (select software_id, count(*) n from public.it_software_users where company_id = p_company group by 1) u on u.software_id = s.id
       where s.company_id = p_company and s.active and s.seats is not null and u.n > s.seats), '[]'),
    'leavers_access', coalesce((select jsonb_agg(jsonb_build_object('access', a.id, 'employee', e.id, 'name', e.full_name, 'system', a.system, 'ended', e.end_date))
        from public.it_access a join public.employees e on e.id = a.employee_id
       where a.company_id = p_company and a.revoked_on is null and e.end_date is not null and e.end_date < td), '[]'),
    'leavers_assets', coalesce((select jsonb_agg(jsonb_build_object('asset', a.id, 'tag', a.tag, 'employee', e.id, 'name', e.full_name, 'ended', e.end_date))
        from public.it_assets a join public.employees e on e.id = a.employee_id
       where a.company_id = p_company and a.status = 'assigned' and e.end_date is not null and e.end_date < td), '[]'),
    'review_due', (select count(*) from public.it_access a where a.company_id = p_company and a.revoked_on is null and coalesce(a.reviewed_on, a.granted_on) < td - 90),
    'warranty', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'tag', a.tag, 'until', a.warranty_until) order by a.warranty_until)
        from public.it_assets a where a.company_id = p_company and a.status <> 'retired' and a.warranty_until between td and td + 30), '[]'));
end $$;
revoke all on function public.it_team_set(uuid, uuid, boolean), public.it_ticket_open(uuid, text, text, text, text, uuid), public.it_ticket_update(uuid, text, uuid, text),
  public.it_ticket_note(uuid, text), public.it_alerts(uuid) from public, anon;
grant execute on function public.it_team_set(uuid, uuid, boolean), public.it_ticket_open(uuid, text, text, text, text, uuid), public.it_ticket_update(uuid, text, uuid, text),
  public.it_ticket_note(uuid, text), public.it_alerts(uuid) to authenticated;

-- the company's data export and deletion include the new tables (company_export_data reads every table with company_id by itself)
notify pgrst, 'reload schema';
