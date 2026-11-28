-- 0165 office and system batch (owner's list of free features): meeting-room booking, a visitor log, data retention rules,
-- and a field-level change history read from the existing audit log.

-- ---------------- 19. meeting rooms: rooms, bookings without overlaps, cancelled by the booker or HR / admin ----------------
create table if not exists public.rooms (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 80),
  capacity int check (capacity is null or capacity between 1 and 500),
  location text check (location is null or length(location) <= 120),
  features text check (features is null or length(features) <= 300),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (company_id, name)
);
create table if not exists public.room_bookings (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  room_id uuid not null references public.rooms(id) on delete cascade,
  title text not null check (length(btrim(title)) between 2 and 120),
  starts_at timestamp not null, ends_at timestamp not null,             -- Riyadh time
  employee_id uuid references public.employees(id) on delete set null,
  attendees int check (attendees is null or attendees between 1 and 500),
  status text not null default 'booked' check (status in ('booked','cancelled')),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  check (ends_at > starts_at and ends_at - starts_at <= interval '12 hours')
);
create index if not exists room_bookings_room on public.room_bookings(room_id, starts_at);
create index if not exists room_bookings_co on public.room_bookings(company_id, starts_at);
create index if not exists room_bookings_emp on public.room_bookings(employee_id);
alter table public.rooms enable row level security;
alter table public.room_bookings enable row level security;
revoke all on public.rooms, public.room_bookings from anon;
grant select on public.rooms, public.room_bookings to authenticated;
drop policy if exists rooms_read on public.rooms;
create policy rooms_read on public.rooms for select using (public.is_member(company_id));
drop policy if exists rb_read on public.room_bookings;
create policy rb_read on public.room_bookings for select using (public.is_member(company_id));
create or replace function public.room_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := p_id;
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if v is null then insert into public.rooms(company_id, name, capacity, location, features, active) values (p_company, btrim(p->>'name'), nullif(p->>'capacity', '')::int, nullif(btrim(coalesce(p->>'location', '')), ''), nullif(btrim(coalesce(p->>'features', '')), ''), coalesce((p->>'active')::boolean, true)) returning id into v;
  else update public.rooms set name = btrim(p->>'name'), capacity = nullif(p->>'capacity', '')::int, location = nullif(btrim(coalesce(p->>'location', '')), ''), features = nullif(btrim(coalesce(p->>'features', '')), ''), active = coalesce((p->>'active')::boolean, true)
       where id = v and company_id = p_company;
    if not found then raise exception 'القاعة غير موجودة' using errcode = 'P0002'; end if; end if;
  return v;
end $$;
create or replace function public.room_book(p_room uuid, p_title text, p_from timestamp, p_to timestamp, p_attendees int) returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.rooms; v uuid; me uuid;
begin
  select * into r from public.rooms where id = p_room and active for update;
  if not found or not public.is_member(r.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  me := public.my_employee(r.company_id);
  if p_from is null or p_to is null or p_to <= p_from then raise exception 'وقت النهاية بعد وقت البداية' using errcode = '22023'; end if;
  if p_to - p_from > interval '12 hours' then raise exception 'الحجز حتى 12 ساعة' using errcode = '22023'; end if;
  if p_from < (now() at time zone 'Asia/Riyadh') - interval '15 minutes' then raise exception 'لا يُحجز وقت مضى' using errcode = '22023'; end if;
  if r.capacity is not null and coalesce(p_attendees, 1) > r.capacity then raise exception 'عدد الحضور أكبر من سعة القاعة (%)', r.capacity using errcode = '22023'; end if;
  if exists(select 1 from public.room_bookings b where b.room_id = p_room and b.status = 'booked' and b.starts_at < p_to and b.ends_at > p_from) then raise exception 'القاعة محجوزة في هذا الوقت' using errcode = '23P01'; end if;
  insert into public.room_bookings(company_id, room_id, title, starts_at, ends_at, employee_id, attendees) values (r.company_id, p_room, btrim(p_title), p_from, p_to, me, p_attendees) returning id into v;
  return v;
end $$;
create or replace function public.room_cancel(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare b public.room_bookings;
begin
  select * into b from public.room_bookings where id = p_id for update;
  if not found then raise exception 'الحجز غير موجود' using errcode = 'P0002'; end if;
  if not (public.has_role(b.company_id, array['owner','admin','hr']) or b.created_by = (select auth.uid())) then raise exception 'يلغي الحجز صاحبه أو الموارد البشرية' using errcode = '42501'; end if;
  update public.room_bookings set status = 'cancelled' where id = p_id;
end $$;

-- ---------------- 20. visitor log: expected visitors registered by their host, checked in and out at reception ----------------
create table if not exists public.visitors (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 3 and 120),
  phone text check (phone is null or phone ~ '^[0-9+ ]{8,20}$'),
  from_org text check (from_org is null or length(from_org) <= 120),
  id_last4 text check (id_last4 is null or id_last4 ~ '^[0-9]{4}$'),      -- only the last 4 digits of the ID are kept
  purpose text check (purpose is null or length(purpose) <= 300),
  host_id uuid references public.employees(id) on delete set null,
  expected_at timestamp,
  checked_in_at timestamptz, checked_out_at timestamptz,
  badge text check (badge is null or length(badge) <= 20),
  status text not null default 'expected' check (status in ('expected','in','out','cancelled')),
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists visitors_co on public.visitors(company_id, created_at);
create index if not exists visitors_host on public.visitors(host_id);
alter table public.visitors enable row level security;
revoke all on public.visitors from anon;
grant select on public.visitors to authenticated;
create or replace function public.visitor_desk(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_cdocs'), false) $$;
drop policy if exists vis_read on public.visitors;
create policy vis_read on public.visitors for select using (public.visitor_desk(company_id) or coalesce(host_id = public.my_employee(company_id), false) or created_by = (select auth.uid()));
create or replace function public.visitor_register(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid; me uuid := public.my_employee(p_company); host uuid := coalesce(nullif(p->>'host', '')::uuid, me); walk boolean := coalesce((p->>'walk_in')::boolean, false);
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not public.visitor_desk(p_company) and (me is null or host is distinct from me or walk) then raise exception 'تسجّل زائرك أنت فقط، والاستقبال يسجّل الحضور' using errcode = '42501'; end if;
  if host is not null and not exists(select 1 from public.employees where id = host and company_id = p_company) then raise exception 'الموظف المضيف غير موجود' using errcode = 'P0002'; end if;
  if nullif(p->>'id_last4', '') is not null and p->>'id_last4' !~ '^[0-9]{4}$' then raise exception 'آخر 4 أرقام من الهوية فقط' using errcode = '22023'; end if;
  insert into public.visitors(company_id, name, phone, from_org, id_last4, purpose, host_id, expected_at, checked_in_at, badge, status)
    values (p_company, btrim(p->>'name'), nullif(btrim(coalesce(p->>'phone', '')), ''), nullif(btrim(coalesce(p->>'org', '')), ''), nullif(p->>'id_last4', ''), nullif(btrim(coalesce(p->>'purpose', '')), ''), host,
            nullif(p->>'expected', '')::timestamp, case when walk then now() end, case when walk then nullif(btrim(coalesce(p->>'badge', '')), '') end, case when walk then 'in' else 'expected' end) returning id into v;
  return v;
end $$;
create or replace function public.visitor_move(p_id uuid, p_to text, p_badge text) returns void
language plpgsql security definer set search_path = public as $$
declare x public.visitors;
begin
  select * into x from public.visitors where id = p_id for update;
  if not found then raise exception 'الزائر غير موجود' using errcode = 'P0002'; end if;
  if p_to = 'cancelled' then
    if not (public.visitor_desk(x.company_id) or x.created_by = (select auth.uid())) then raise exception 'غير مصرح' using errcode = '42501'; end if;
    if x.status <> 'expected' then raise exception 'يُلغى الزائر المتوقع فقط' using errcode = '22023'; end if;
  else
    if not public.visitor_desk(x.company_id) then raise exception 'يسجّل الحضور والانصراف الاستقبال أو الموارد البشرية' using errcode = '42501'; end if;
    if p_to = 'in' and x.status <> 'expected' then raise exception 'سُجّل حضوره من قبل' using errcode = '22023'; end if;
    if p_to = 'out' and x.status <> 'in' then raise exception 'لم يُسجّل حضوره' using errcode = '22023'; end if;
    if p_to not in ('in','out') then raise exception 'حالة غير صحيحة' using errcode = '22023'; end if;
  end if;
  update public.visitors set status = p_to, checked_in_at = case when p_to = 'in' then now() else checked_in_at end, checked_out_at = case when p_to = 'out' then now() else checked_out_at end,
    badge = case when p_to = 'in' then nullif(btrim(coalesce(p_badge, '')), '') else badge end where id = p_id;
end $$;

-- ---------------- 22. data retention: how long operational personal data is kept; older rows are removed daily ----------------
-- legal and financial records (invoices, journals, payroll, employee files) are never touched here
alter table public.companies add column if not exists retention jsonb not null default '{}';
create or replace function public.retention_set(p_company uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare k text; v jsonb := '{}';
begin
  perform public.require_role(p_company, array['owner','admin']);
  foreach k in array array['visitors','room_bookings','bookings','csat','candidates'] loop
    if nullif(p->>k, '') is not null then
      if (p->>k)::int < 30 or (p->>k)::int > 3650 then raise exception 'مدة الحفظ بين 30 و3650 يوما' using errcode = '22023'; end if;
      v := v || jsonb_build_object(k, (p->>k)::int); end if;
  end loop;
  update public.companies set retention = v where id = p_company;
end $$;
-- counts (p_delete = false) or removes (true) what is older than each rule
create or replace function public.retention_apply(p_company uuid, p_delete boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r jsonb; d int; n int; out jsonb := '{}';
begin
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
  return out;
end $$;
create or replace function public.retention_preview(p_company uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner','admin']);
  return public.retention_apply(p_company, false);
end $$;
create or replace function public.retention_run(p_company uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner','admin']);
  return public.retention_apply(p_company, true);
end $$;
-- the daily job (service role): every company with rules
create or replace function public.retention_run_all() returns int
language plpgsql security definer set search_path = public as $$
declare c uuid; n int := 0;
begin
  for c in select id from public.companies where retention <> '{}'::jsonb loop perform public.retention_apply(c, true); n := n + 1; end loop;
  return n;
end $$;

-- ---------------- 23. field-level change history: every changed field from the audit log, with who and when ----------------
create or replace function public.field_changes(p_company uuid, p_from date, p_to date, p_entity text, p_entity_id text) returns table(at timestamptz, actor text, action text, entity text, entity_id text, label text, field text, old_value text, new_value text)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  perform public.require_role(p_company, array['owner','admin']);
  return query
  select a.at, coalesce((select coalesce(e.full_name, u.email) from auth.users u left join public.members m on m.user_id = u.id and m.company_id = p_company left join public.employees e on e.id = m.employee_id where u.id = a.actor limit 1), '—'),
         a.action, a.entity, a.entity_id,
         coalesce(a.data->'new'->>'full_name', a.data->'new'->>'name', a.data->'new'->>'no', a.data->'new'->>'code', a.data->>'full_name', a.data->>'name', a.data->>'no'),
         k.key, left(a.data->'old'->>k.key, 300), left(a.data->'new'->>k.key, 300)
    from public.audit_log a
    cross join lateral (select key from jsonb_object_keys(coalesce(a.data->'new', '{}'::jsonb)) key
                         where a.action = 'update' and (a.data->'old'->key) is distinct from (a.data->'new'->key)
                           and key not in ('updated_at','created_at','last_seen_at','last_sign_in_at') and key !~ '(token|hash|secret|password|_key$|^data$|^logo$|signature)') k
   where a.company_id = p_company and a.at >= p_from and a.at < p_to + 1
     and (p_entity is null or a.entity = p_entity) and (p_entity_id is null or a.entity_id = p_entity_id)
  union all
  select a.at, coalesce((select coalesce(e.full_name, u.email) from auth.users u left join public.members m on m.user_id = u.id and m.company_id = p_company left join public.employees e on e.id = m.employee_id where u.id = a.actor limit 1), '—'),
         a.action, a.entity, a.entity_id, coalesce(a.data->>'full_name', a.data->>'name', a.data->>'no', a.data->>'code'), null, null, null
    from public.audit_log a
   where a.company_id = p_company and a.action in ('insert','delete') and a.at >= p_from and a.at < p_to + 1
     and (p_entity is null or a.entity = p_entity) and (p_entity_id is null or a.entity_id = p_entity_id)
   order by 1 desc limit 1000;
end $$;

-- ---------------- grants ----------------
revoke all on function public.room_save(uuid, uuid, jsonb), public.room_book(uuid, text, timestamp, timestamp, int), public.room_cancel(uuid),
  public.visitor_register(uuid, jsonb), public.visitor_move(uuid, text, text), public.retention_set(uuid, jsonb), public.retention_preview(uuid), public.retention_run(uuid),
  public.field_changes(uuid, date, date, text, text) from public, anon;
grant execute on function public.room_save(uuid, uuid, jsonb), public.room_book(uuid, text, timestamp, timestamp, int), public.room_cancel(uuid),
  public.visitor_register(uuid, jsonb), public.visitor_move(uuid, text, text), public.retention_set(uuid, jsonb), public.retention_preview(uuid), public.retention_run(uuid),
  public.field_changes(uuid, date, date, text, text) to authenticated;
revoke all on function public.retention_apply(uuid, boolean), public.retention_run_all() from public, anon, authenticated;
grant execute on function public.retention_run_all() to service_role;
revoke all on function public.visitor_desk(uuid) from public, anon;
grant execute on function public.visitor_desk(uuid) to authenticated;   -- used by the visitors policy
-- the audit log records rooms and visitors like the other company tables
drop trigger if exists audit_rooms on public.rooms;
create trigger audit_rooms after insert or update or delete on public.rooms for each row execute function public.audit_trigger();
notify pgrst, 'reload schema';
