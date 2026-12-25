-- 0356: work in the field, three parts that extend what is there:
--  A. the field sales representative (0143 reps, 0308 customer addresses): a visit plan, «زيارات اليوم» with check-in / check-out, a sales
--     order during the visit (also offline: one entry point, field_op, that takes each device entry once) and the manager's board;
--  B. the technicians' schedule (0191 / 0310 field_jobs): skills, visit length, a board with warnings and suggestions;
--  C. delivery trips (0039 / 0163 / 0331 delivery notes, 0097 vehicles): stops, load by weight and volume, proof per stop, closing.
-- No outside map or routing service: distances are straight lines. A position is taken only when the representative presses
-- check-in or check-out, and is deleted after the company's days (30 by default).

-- ================= shared helpers =================
create or replace function public.geo_m(a_lat numeric, a_lng numeric, b_lat numeric, b_lng numeric) returns int language sql immutable set search_path = public as $$
  select case when a_lat is null or a_lng is null or b_lat is null or b_lng is null then null
    else round(2 * 6371000 * asin(least(1, sqrt(power(sin(radians(b_lat - a_lat) / 2), 2) + cos(radians(a_lat)) * cos(radians(b_lat)) * power(sin(radians(b_lng - a_lng) / 2), 2)))))::int end $$;
-- why somebody cannot be sent out on a day: 'ended' (left), 'leave' (approved leave or marked absent, the kind is never said), 'off' (rest day or holiday)
create or replace function public.emp_away(p_emp uuid, p_day date) returns text language plpgsql stable security definer set search_path = public as $$
declare e public.employees; r public.shift_roster; s public.shifts;
begin
  select * into e from public.employees where id = p_emp;
  if not found or (e.end_date is not null and e.end_date < p_day) or e.hire_date > p_day then return 'ended'; end if;
  if exists(select 1 from public.requests q where q.employee_id = p_emp and q.kind = 'leave' and q.status = 'approved' and p_day between q.from_date and q.to_date)
     or exists(select 1 from public.absence_marks a where a.employee_id = p_emp and a.day = p_day) then return 'leave'; end if;
  if exists(select 1 from public.holidays h where h.company_id = e.company_id and h.day = p_day and (h.branch_ids is null or cardinality(h.branch_ids) = 0 or e.branch_id = any(h.branch_ids))) then return 'off'; end if;
  select * into r from public.shift_roster where employee_id = p_emp and day = p_day;
  if found then return case when r.off then 'off' end; end if;
  s := public.employee_shift(p_emp);
  if s.id is not null and not (extract(dow from p_day)::int = any(s.work_days)) then return 'off'; end if;
  return null;
end $$;
revoke all on function public.geo_m(numeric, numeric, numeric, numeric), public.emp_away(uuid, date) from public, anon, authenticated;

-- ================= A. field sales =================
create table if not exists public.field_settings (
  company_id uuid primary key references public.companies(id) on delete cascade,
  loc_on boolean not null default true,                                      -- take the position at check-in and check-out
  keep_days int not null default 30 check (keep_days between 1 and 365),     -- then it is deleted
  near_m int not null default 300 check (near_m between 50 and 5000),        -- farther than this from the customer's point is shown as far
  start_lat numeric(9,6) check (start_lat between -90 and 90), start_lng numeric(9,6) check (start_lng between -180 and 180),   -- where delivery trips start
  updated_by uuid, updated_at timestamptz not null default now(),
  check ((start_lat is null) = (start_lng is null)));
create table if not exists public.field_plans (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade, party_id uuid not null references public.parties(id) on delete cascade,
  weekdays int[] not null check (cardinality(weekdays) between 1 and 7 and weekdays <@ array[0,1,2,3,4,5,6]),   -- 0 = Sunday
  every_weeks int not null default 1 check (every_weeks between 1 and 8), start_on date not null, seq int not null default 1,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), unique (employee_id, party_id));
create table if not exists public.field_visits (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade, party_id uuid not null references public.parties(id) on delete cascade,
  day date not null, seq int not null default 1, source text not null default 'plan' check (source in ('plan','next','manager','rep')),
  status text not null default 'planned' check (status in ('planned','in','done','skipped','cancelled')),
  in_at timestamptz, in_lat numeric(9,6), in_lng numeric(9,6), in_acc int, in_m int, in_offline boolean not null default false,
  out_at timestamptz, out_lat numeric(9,6), out_lng numeric(9,6), out_m int, out_offline boolean not null default false,
  loc_deleted_at timestamptz,                                                -- the positions were removed by the retention sweep
  result text check (result in ('order','no_need','absent','closed','collected','follow','complaint','other')),
  note text check (note is null or length(note) <= 1000), next_on date,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), unique (employee_id, party_id, day));
-- each entry a device sends has its own id: the same entry sent twice is taken once
create table if not exists public.field_ops (
  company_id uuid not null references public.companies(id) on delete cascade, client_id text not null check (client_id ~ '^[A-Za-z0-9-]{8,64}$'),
  employee_id uuid not null references public.employees(id) on delete cascade, kind text not null, at timestamptz not null, result jsonb, received_at timestamptz not null default now(),
  primary key (company_id, client_id));
create index if not exists field_plans_co on public.field_plans(company_id, employee_id);
create index if not exists field_plans_party on public.field_plans(party_id);
create index if not exists field_visits_co on public.field_visits(company_id, day);
create index if not exists field_visits_party on public.field_visits(party_id);
create index if not exists field_visits_loc on public.field_visits(company_id, in_at) where in_lat is not null or out_lat is not null;
create index if not exists field_ops_emp on public.field_ops(employee_id);
create index if not exists field_ops_at on public.field_ops(received_at);
alter table public.sales_orders add column if not exists field_visit_id uuid references public.field_visits(id) on delete set null;
create index if not exists sales_orders_field_visit on public.sales_orders(field_visit_id) where field_visit_id is not null;

-- ================= B. technicians =================
create table if not exists public.tech_skills (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 80), active boolean not null default true, created_at timestamptz not null default now(), unique (company_id, name));
create table if not exists public.tech_emp_skills (
  company_id uuid not null references public.companies(id) on delete cascade, employee_id uuid not null references public.employees(id) on delete cascade,
  skill_id uuid not null references public.tech_skills(id) on delete cascade, valid_until date, set_by uuid default auth.uid(), set_at timestamptz not null default now(),
  primary key (employee_id, skill_id));
create index if not exists tech_emp_skills_co on public.tech_emp_skills(company_id);
create index if not exists tech_emp_skills_skill on public.tech_emp_skills(skill_id);
alter table public.field_jobs add column if not exists skill_id uuid references public.tech_skills(id) on delete set null;
alter table public.field_jobs add column if not exists dur_min int not null default 60 check (dur_min between 15 and 1440);
create index if not exists field_jobs_skill on public.field_jobs(skill_id) where skill_id is not null;

-- ================= C. delivery trips =================
alter table public.items add column if not exists weight_kg numeric(12,4) check (weight_kg is null or weight_kg >= 0);
alter table public.items add column if not exists volume_m3 numeric(12,6) check (volume_m3 is null or volume_m3 >= 0);
alter table public.vehicles add column if not exists max_kg numeric(10,2) check (max_kg is null or max_kg > 0);
alter table public.vehicles add column if not exists max_m3 numeric(10,3) check (max_m3 is null or max_m3 > 0);
create table if not exists public.delivery_trips (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade, no text not null,
  date date not null, vehicle_id uuid references public.vehicles(id) on delete set null, driver_id uuid references public.employees(id) on delete set null,
  branch_id uuid references public.branches(id) on delete set null,
  status text not null default 'draft' check (status in ('draft','out','closed','cancelled')),
  note text check (note is null or length(note) <= 500), over_note text check (over_note is null or length(over_note) <= 300), cancel_reason text check (cancel_reason is null or length(cancel_reason) <= 300),
  start_km int check (start_km is null or start_km >= 0), end_km int check (end_km is null or end_km >= 0), started_at timestamptz, closed_at timestamptz, closed_by_name text, close_note text check (close_note is null or length(close_note) <= 500),
  summary jsonb, created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, no), check (end_km is null or start_km is null or end_km >= start_km));
create table if not exists public.delivery_trip_stops (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade,
  trip_id uuid not null references public.delivery_trips(id) on delete cascade, note_id uuid not null references public.delivery_notes(id) on delete cascade, seq int not null,
  status text not null default 'pending' check (status in ('pending','delivered','partly','refused','undone')), live boolean not null default true,   -- live = the note belongs to this trip
  reason text check (reason is null or length(reason) <= 300), done_at timestamptz, first_note_no text, back jsonb not null default '[]');   -- back: what returns with the vehicle [{item, name, unit, qty}]
create index if not exists delivery_trips_co on public.delivery_trips(company_id, date desc);
create index if not exists delivery_trips_vehicle on public.delivery_trips(vehicle_id, date);
create index if not exists delivery_trips_driver on public.delivery_trips(driver_id, date);
create index if not exists delivery_trips_branch on public.delivery_trips(branch_id);
create index if not exists delivery_trip_stops_trip on public.delivery_trip_stops(trip_id, seq);
create index if not exists delivery_trip_stops_co on public.delivery_trip_stops(company_id);
create index if not exists delivery_trip_stops_note on public.delivery_trip_stops(note_id);
create unique index if not exists delivery_trip_stops_live on public.delivery_trip_stops(note_id) where live;

-- ================= who reads what =================
do $$ declare t text; begin
  foreach t in array array['field_settings','field_plans','field_visits','field_ops','tech_skills','tech_emp_skills','delivery_trips','delivery_trip_stops'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
  end loop;
  foreach t in array array['field_settings','delivery_trips'] loop
    execute format('drop trigger if exists audit_%s on public.%I', t, t);
    execute format('create trigger audit_%s after insert or update or delete on public.%I for each row execute function public.audit_trigger()', t, t);
  end loop;
end $$;
drop policy if exists field_settings_r on public.field_settings;
create policy field_settings_r on public.field_settings for select using (company_id in (select public.perm_cos('sales')) or company_id in (select public.perm_cos('stock')) or company_id in (select public.role_cos(array['owner','admin'])));
drop policy if exists field_plans_r on public.field_plans;
create policy field_plans_r on public.field_plans for select using (employee_id in (select public.my_emp_ids())
  or (company_id in (select public.perm_cos('sales')) and company_id not in (select public.rep_own_cos()) and (company_id in (select public.unscoped_cos()) or public.emp_branch_ok(company_id, employee_id))));
-- the visits carry positions: directly only the representative himself and the owner / admin; the sales managers read through field_board
drop policy if exists field_visits_r on public.field_visits;
create policy field_visits_r on public.field_visits for select using (employee_id in (select public.my_emp_ids()) or company_id in (select public.role_cos(array['owner','admin'])));
drop policy if exists field_ops_r on public.field_ops;
create policy field_ops_r on public.field_ops for select using (employee_id in (select public.my_emp_ids()));
drop policy if exists tech_skills_r on public.tech_skills;
create policy tech_skills_r on public.tech_skills for select using (company_id in (select public.perm_cos('sales')));
drop policy if exists tech_emp_skills_r on public.tech_emp_skills;
create policy tech_emp_skills_r on public.tech_emp_skills for select using (employee_id in (select public.my_emp_ids())
  or (company_id in (select public.perm_cos('sales')) and (company_id in (select public.unscoped_cos()) or public.emp_branch_ok(company_id, employee_id))));
drop policy if exists delivery_trips_r on public.delivery_trips;
create policy delivery_trips_r on public.delivery_trips for select using (driver_id in (select public.my_emp_ids())
  or ((company_id in (select public.perm_cos('sales')) or company_id in (select public.perm_cos('stock'))) and company_id not in (select public.rep_own_cos())
      and (company_id in (select public.unscoped_cos()) or branch_id in (select public.scoped_branch_ids()))));
drop policy if exists delivery_trip_stops_r on public.delivery_trip_stops;
create policy delivery_trip_stops_r on public.delivery_trip_stops for select using (trip_id in (select t.id from public.delivery_trips t));

-- ================= A. field sales: settings and permissions =================
create or replace function public.field_cfg(p_company uuid) returns public.field_settings language plpgsql stable security definer set search_path = public as $$
declare s public.field_settings;
begin
  select * into s from public.field_settings where company_id = p_company;
  if not found then s.company_id := p_company; s.loc_on := true; s.keep_days := 30; s.near_m := 300; end if;
  return s;
end $$;
-- the sales manager: the sales permission, and not a representative limited to his own customers (0310 rep_own)
create or replace function public.field_mgr(p_company uuid) returns void language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'sales');
  if p_company in (select public.rep_own_cos()) then raise exception 'خطة الزيارات لمدير المبيعات' using errcode = '42501'; end if;
end $$;
-- who sees positions and distances: the owner and admin, the company's named sales managers, the direct manager, and the representative himself
create or replace function public.field_loc_ok(p_company uuid, p_emp uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, array['owner','admin']), false) or coalesce(p_emp = public.my_employee(p_company), false)
    or exists(select 1 from public.sales_settings s where s.company_id = p_company and (select auth.uid()) = any(s.rep_managers))
    or exists(select 1 from public.employees e where e.id = p_emp and e.company_id = p_company and e.manager_id = public.my_employee(p_company)) $$;
revoke all on function public.field_cfg(uuid), public.field_mgr(uuid), public.field_loc_ok(uuid, uuid) from public, anon, authenticated;

create or replace function public.field_settings_get(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return to_jsonb(public.field_cfg(p_company)) - 'updated_by' - 'updated_at';
end $$;
create or replace function public.field_settings_set(p_company uuid, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare s public.field_settings := public.field_cfg(p_company);
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'إعدادات العمل الميداني للمالك أو مدير النظام' using errcode = '42501'; end if;
  if coalesce((p->>'keep_days')::int, s.keep_days) not between 1 and 365 then raise exception 'مدة حفظ المواقع بين يوم و365 يوما'; end if;
  if coalesce((p->>'near_m')::int, s.near_m) not between 50 and 5000 then raise exception 'المسافة المقبولة بين 50 و5000 متر'; end if;
  if (nullif(p->>'start_lat', '') is null) <> (nullif(p->>'start_lng', '') is null) then raise exception 'اكتب خط العرض وخط الطول معا'; end if;
  if nullif(p->>'start_lat', '') is not null and ((p->>'start_lat')::numeric not between -90 and 90 or (p->>'start_lng')::numeric not between -180 and 180) then raise exception 'الإحداثيات غير صحيحة'; end if;
  insert into public.field_settings(company_id, loc_on, keep_days, near_m, start_lat, start_lng, updated_by, updated_at)
  values (p_company, coalesce((p->>'loc_on')::boolean, s.loc_on), coalesce((p->>'keep_days')::int, s.keep_days), coalesce((p->>'near_m')::int, s.near_m),
          case when p ? 'start_lat' then nullif(p->>'start_lat', '')::numeric else s.start_lat end, case when p ? 'start_lng' then nullif(p->>'start_lng', '')::numeric else s.start_lng end, (select auth.uid()), now())
  on conflict (company_id) do update set loc_on = excluded.loc_on, keep_days = excluded.keep_days, near_m = excluded.near_m, start_lat = excluded.start_lat, start_lng = excluded.start_lng, updated_by = excluded.updated_by, updated_at = now();
end $$;

-- the customer's saved point: the default delivery address that has coordinates, else any active address with coordinates
create or replace function public.party_point(p_party uuid) returns table(lat numeric, lng numeric, address text, contact text, phone text) language sql stable security definer set search_path = public as $$
  select a.lat, a.lng, nullif(concat_ws('، ', nullif(concat_ws(' ', a.bld_no, a.street), ''), a.district, a.city), ''), a.contact, a.phone
    from public.party_addresses a where a.party_id = p_party and a.active order by (a.lat is not null) desc, a.is_default desc, a.created_at limit 1 $$;
revoke all on function public.party_point(uuid) from public, anon, authenticated;

-- the visits a plan gives on a day (Sunday starts the week); never twice, and never for a customer or employee who is stopped
create or replace function public.field_gen(p_company uuid, p_emp uuid, p_day date) returns int language plpgsql security definer set search_path = public as $$
declare n int;
begin
  insert into public.field_visits(company_id, employee_id, party_id, day, seq, source)
  select f.company_id, f.employee_id, f.party_id, p_day, f.seq, 'plan' from public.field_plans f join public.parties p on p.id = f.party_id join public.employees e on e.id = f.employee_id
   where f.company_id = p_company and (p_emp is null or f.employee_id = p_emp) and extract(dow from p_day)::int = any(f.weekdays) and f.start_on <= p_day and p.active and (e.end_date is null or e.end_date >= p_day)
     and mod((p_day - date '2023-01-01') / 7 - (f.start_on - date '2023-01-01') / 7, f.every_weeks) = 0
  on conflict (employee_id, party_id, day) do nothing;
  get diagnostics n = row_count; return n;
end $$;
revoke all on function public.field_gen(uuid, uuid, date) from public, anon, authenticated;

-- a representative's whole plan, in order: [{party, days:[0..6], every, start}]
create or replace function public.field_plan_save(p_company uuid, p_emp uuid, p_rows jsonb) returns int language plpgsql security definer set search_path = public as $$
declare r jsonb; i int := 0; ds int[]; pid uuid; keep uuid[] := '{}'; td date := public.riyadh_today();
begin
  perform public.field_mgr(p_company);
  if not exists(select 1 from public.employees where id = p_emp and company_id = p_company and (end_date is null or end_date >= td)) or not coalesce(public.emp_branch_ok(p_company, p_emp), false) then raise exception 'الموظف غير موجود'; end if;
  if jsonb_typeof(coalesce(p_rows, '[]')) <> 'array' or jsonb_array_length(coalesce(p_rows, '[]')) > 500 then raise exception 'الخطة حتى 500 عميل'; end if;
  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]')) loop
    i := i + 1; pid := nullif(r->>'party', '')::uuid;
    if not exists(select 1 from public.parties where id = pid and company_id = p_company and kind = 'customer') then raise exception 'العميل غير موجود'; end if;
    if pid = any(keep) then raise exception 'العميل مكرر في الخطة'; end if;
    ds := array(select distinct x::int from jsonb_array_elements_text(case when jsonb_typeof(r->'days') = 'array' then r->'days' else '[]' end) x order by 1);
    if cardinality(ds) = 0 or not ds <@ array[0,1,2,3,4,5,6] then raise exception 'اختر أيام الزيارة لكل عميل'; end if;
    if coalesce((r->>'every')::int, 1) not between 1 and 8 then raise exception 'التكرار من كل أسبوع إلى كل 8 أسابيع'; end if;
    keep := keep || pid;
    insert into public.field_plans(company_id, employee_id, party_id, weekdays, every_weeks, start_on, seq) values (p_company, p_emp, pid, ds, coalesce((r->>'every')::int, 1), coalesce(nullif(r->>'start', '')::date, td), i)
    on conflict (employee_id, party_id) do update set weekdays = excluded.weekdays, every_weeks = excluded.every_weeks, start_on = coalesce(nullif(r->>'start', '')::date, field_plans.start_on), seq = excluded.seq;
  end loop;
  delete from public.field_plans where company_id = p_company and employee_id = p_emp and not (party_id = any(keep));
  -- today's and the coming visits that nobody touched follow the new plan
  delete from public.field_visits where company_id = p_company and employee_id = p_emp and day >= td and status = 'planned' and source = 'plan';
  perform public.field_gen(p_company, p_emp, td);
  return i;
end $$;

-- the manager puts one visit on a day (or moves one that has not started), and cancels one with a reason
create or replace function public.field_visit_set(p_company uuid, p_visit uuid, p_emp uuid, p_party uuid, p_day date) returns uuid language plpgsql security definer set search_path = public as $$
declare v public.field_visits; id_ uuid;
begin
  perform public.field_mgr(p_company);
  if p_day is null or p_day < public.riyadh_today() or p_day > public.riyadh_today() + 365 then raise exception 'اختر يوما من اليوم فصاعدا'; end if;
  if not exists(select 1 from public.employees where id = p_emp and company_id = p_company and (end_date is null or end_date >= p_day)) or not coalesce(public.emp_branch_ok(p_company, p_emp), false) then raise exception 'الموظف غير موجود'; end if;
  if p_visit is not null then
    select * into v from public.field_visits where id = p_visit and company_id = p_company for update;
    if not found or not coalesce(public.emp_branch_ok(p_company, v.employee_id), false) then raise exception 'الزيارة غير موجودة'; end if;
    if v.status <> 'planned' then raise exception 'لا تُنقل زيارة بدأت أو انتهت'; end if;
    if exists(select 1 from public.field_visits where employee_id = p_emp and party_id = v.party_id and day = p_day and id <> v.id) then raise exception 'للعميل زيارة أخرى في هذا اليوم مع المندوب نفسه'; end if;
    update public.field_visits set employee_id = p_emp, day = p_day, source = 'manager', seq = coalesce((select max(seq) + 1 from public.field_visits where employee_id = p_emp and day = p_day and id <> v.id), 1) where id = v.id;
    return v.id;
  end if;
  if not exists(select 1 from public.parties where id = p_party and company_id = p_company and kind = 'customer' and active) then raise exception 'العميل غير موجود'; end if;
  insert into public.field_visits(company_id, employee_id, party_id, day, source, seq) values (p_company, p_emp, p_party, p_day, 'manager', coalesce((select max(seq) + 1 from public.field_visits where employee_id = p_emp and day = p_day), 1))
  on conflict (employee_id, party_id, day) do update set status = 'planned', source = 'manager' where field_visits.status = 'cancelled' returning id into id_;
  if id_ is null then raise exception 'للعميل زيارة أخرى في هذا اليوم مع المندوب نفسه'; end if;
  return id_;
end $$;
create or replace function public.field_visit_cancel(p_visit uuid, p_reason text) returns void language plpgsql security definer set search_path = public as $$
declare v public.field_visits;
begin
  select * into v from public.field_visits where id = p_visit for update;
  if not found then raise exception 'الزيارة غير موجودة' using errcode = '42501'; end if;
  perform public.field_mgr(v.company_id);
  if not coalesce(public.emp_branch_ok(v.company_id, v.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if v.status <> 'planned' then raise exception 'لا تُلغى زيارة بدأت أو انتهت'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  update public.field_visits set status = 'cancelled', note = left(btrim(p_reason), 1000) where id = p_visit;
end $$;
-- the order of a day's visits (the representative for himself, or the sales manager)
create or replace function public.field_seq(p_company uuid, p_emp uuid, p_day date, p_ids uuid[]) returns void language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(p_emp = public.my_employee(p_company), false) then
    perform public.field_mgr(p_company);
    if not coalesce(public.emp_branch_ok(p_company, p_emp), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  end if;
  update public.field_visits v set seq = x.n from unnest(p_ids) with ordinality x(id, n) where v.id = x.id and v.company_id = p_company and v.employee_id = p_emp and v.day = p_day;
end $$;
-- the customer's point from where the representative stands (audited with the address)
create or replace function public.field_point_set(p_company uuid, p_party uuid, p_lat numeric, p_lng numeric) returns void language plpgsql security definer set search_path = public as $$
declare a uuid; me uuid := public.my_employee(p_company); p public.parties;
begin
  perform public.require_fin(p_company, 'sales');
  select * into p from public.parties where id = p_party and company_id = p_company and kind = 'customer';
  if not found then raise exception 'العميل غير موجود'; end if;
  if p_company in (select public.rep_own_cos()) and not coalesce(p.sales_rep_id = me, false) then raise exception 'العميل ليس من عملائك' using errcode = '42501'; end if;
  if p_lat is null or p_lng is null or p_lat not between -90 and 90 or p_lng not between -180 and 180 then raise exception 'الموقع غير صحيح'; end if;
  select id into a from public.party_addresses where party_id = p_party and active order by (lat is not null) desc, is_default desc, created_at limit 1 for update;
  if a is null then insert into public.party_addresses(company_id, party_id, kind, label, is_default, city, lat, lng) values (p_company, p_party, 'customer', 'موقع العميل', true, left(p.city, 80), round(p_lat, 6), round(p_lng, 6));
  else update public.party_addresses set lat = round(p_lat, 6), lng = round(p_lng, 6) where id = a; end if;
end $$;

-- what the menu shows: does this person have visits to make, or a delivery trip out
create or replace function public.field_me(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); td date := public.riyadh_today();
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if me is null then return '{"rep":false,"trips":0}'; end if;
  return jsonb_build_object('rep', exists(select 1 from public.field_plans where employee_id = me) or exists(select 1 from public.field_visits where employee_id = me and day >= td - 7),
    'trips', (select count(*) from public.delivery_trips where driver_id = me and (status = 'out' or (status = 'draft' and date >= td))));
end $$;

-- everything the representative's phone needs for a day, kept on the phone for work without a connection
create or replace function public.field_day(p_company uuid, p_day date) returns jsonb language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); td date := public.riyadh_today(); d date := coalesce(p_day, public.riyadh_today()); s public.field_settings := public.field_cfg(p_company); co boolean; ps uuid[]; pl jsonb;
begin
  if me is null or not coalesce(public.is_member(p_company), false) then raise exception 'حسابك غير مربوط بسجل موظف' using errcode = '42501'; end if;
  if d < td - 60 or d > td + 30 then raise exception 'اختر يوما قريبا'; end if;
  if d between td and td + 6 and not coalesce(public.co_readonly(p_company), false) then perform public.field_gen(p_company, me, d); end if;
  co := coalesce(public.fin_can(p_company, 'sales'), false);
  ps := array(select v.party_id from public.field_visits v where v.employee_id = me and v.day = d
              union select f.party_id from public.field_plans f where f.employee_id = me
              union (select p.id from public.parties p where p.company_id = p_company and p.kind = 'customer' and p.active and p.sales_rep_id = me order by p.name limit 500));
  -- each customer's price list in force today, chosen as list_price() does
  select coalesce(jsonb_object_agg(x.party, x.list), '{}') into pl from (
    select p.id party, (select l.id from public.price_lists l where l.active and l.company_id = p_company and (l.valid_from is null or l.valid_from <= td) and (l.valid_to is null or l.valid_to >= td)
       and (l.id = p.price_list_id or l.seasonal or l.is_default) order by (l.id = p.price_list_id) desc, l.seasonal desc, l.priority desc limit 1) list from public.parties p where co and p.id = any(ps)) x where x.list is not null;
  return jsonb_build_object('at', now(), 'day', d, 'today', td, 'me', me, 'can_order', co, 'can_point', co, 'loc_on', s.loc_on, 'keep_days', s.keep_days, 'near_m', s.near_m, 'away', public.emp_away(me, d), 'dec', public.price_dec(p_company),
    'visits', coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'party', v.party_id, 'seq', v.seq, 'status', v.status, 'source', v.source, 'in_at', v.in_at, 'in_lat', v.in_lat, 'in_lng', v.in_lng, 'in_m', v.in_m, 'in_offline', v.in_offline, 'out_at', v.out_at, 'out_m', v.out_m,
        'loc_deleted', v.loc_deleted_at is not null, 'result', v.result, 'note', v.note, 'next_on', v.next_on,
        'orders', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'no', o.no, 'total', o.total, 'status', o.status, 'appr', o.price_appr) order by o.no) from public.sales_orders o where o.field_visit_id = v.id), '[]')) order by v.seq, v.created_at)
      from public.field_visits v where v.employee_id = me and v.day = d and v.status <> 'cancelled'), '[]'),
    'customers', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'phone', coalesce(a.phone, p.phone), 'city', p.city, 'address', a.address, 'contact', a.contact, 'lat', a.lat, 'lng', a.lng, 'list', pl->>p.id::text,
        'limit', case when co then public.credit_eff_limit(p.id) end, 'balance', case when co then round(public.party_balance(p.id), 2) end,
        'last', (select jsonb_build_object('day', l.day, 'result', l.result, 'note', l.note) from public.field_visits l where l.party_id = p.id and l.status = 'done' and l.day < d order by l.day desc limit 1)) order by p.name)
      from public.parties p left join lateral public.party_point(p.id) a on true where p.id = any(ps)), '[]'),
    'items', case when co then coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'code', i.code, 'name', i.name, 'unit', i.unit, 'price', i.sale_price, 'vat', i.vat_rate, 'bc', i.barcode) order by i.code)
      from (select * from public.items where company_id = p_company and active and not internal_use order by code limit 3000) i), '[]') else '[]' end,
    'lists', case when co then coalesce((select jsonb_object_agg(l.id, jsonb_build_object('pct', l.discount_pct, 'rules', coalesce((select jsonb_agg(jsonb_build_array(r.item_id, r.min_qty, r.price, r.discount_pct) order by r.min_qty desc) from public.price_list_rules r where r.list_id = l.id), '[]')))
      from public.price_lists l where l.id::text in (select value from jsonb_each_text(pl))), '{}') else '{}' end);
end $$;

-- one entry from the representative's phone, sent now or later: p_client is its own id, so a second sending changes nothing
--  add {id, party} · in {visit, party, lat, lng, acc} · out {visit, party, result, note, next_on, lat, lng} · skip {visit, party, note}
--  order {visit, party, note, lines:[{item, qty, disc, seen}]} (seen = the price shown on the phone) · stop {stop, result, …} (a delivery trip)
create or replace function public.field_op(p_company uuid, p_client text, p_kind text, p_at timestamptz, p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); s public.field_settings; o public.field_ops; v public.field_visits; d date; pt record; late boolean; loc boolean; la numeric; lo numeric; m int; r jsonb; l jsonb; it public.items;
  lines jsonb := '[]'; q numeric; pr numeric; dc numeric; sid uuid; so public.sales_orders; cs jsonb; nd date; n int; a public.attendance;
begin
  if me is null or not coalesce(public.is_member(p_company), false) then raise exception 'حسابك غير مربوط بسجل موظف' using errcode = '42501'; end if;
  if p_client is null or p_client !~ '^[A-Za-z0-9-]{8,64}$' then raise exception 'معرّف العملية غير صحيح'; end if;
  if coalesce(p_kind, '') not in ('add','in','out','skip','order','stop') then raise exception 'عملية غير معروفة'; end if;
  if p_at is null or p_at > now() + interval '5 minutes' or p_at < now() - interval '7 days' then raise exception 'وقت العملية غير صحيح: يُقبل ما سُجّل خلال 7 أيام، وتأكد من ساعة الجوال'; end if;
  insert into public.field_ops(company_id, client_id, employee_id, kind, at) values (p_company, p_client, me, p_kind, p_at) on conflict (company_id, client_id) do nothing;
  if not found then
    select * into o from public.field_ops where company_id = p_company and client_id = p_client;
    if o.employee_id is distinct from me then raise exception 'غير مصرح' using errcode = '42501'; end if;
    return coalesce(o.result, '{}') || '{"duplicate":true}';
  end if;
  p_at := least(p_at, now()); d := (p_at at time zone 'Asia/Riyadh')::date; late := now() - p_at > interval '3 minutes'; s := public.field_cfg(p_company);
  if p_kind = 'stop' then
    r := public.trip_stop_done((p->>'stop')::uuid, p->>'result', p - 'stop' - 'result');
    update public.field_ops set result = r where company_id = p_company and client_id = p_client; return r;
  end if;
  if p_kind = 'add' then
    -- a customer outside the day's plan: one of his own, one in his plan, or any customer when he has the sales permission without the «own customers» limit
    if not exists(select 1 from public.parties c where c.id = (p->>'party')::uuid and c.company_id = p_company and c.kind = 'customer' and c.active
         and (c.sales_rep_id = me or exists(select 1 from public.field_plans f where f.employee_id = me and f.party_id = c.id)
              or (coalesce(public.fin_can(p_company, 'sales'), false) and p_company not in (select public.rep_own_cos())))) then raise exception 'العميل غير موجود أو ليس من عملائك'; end if;
    insert into public.field_visits(id, company_id, employee_id, party_id, day, source, seq) values (coalesce(nullif(p->>'id', '')::uuid, gen_random_uuid()), p_company, me, (p->>'party')::uuid, d, 'rep',
        coalesce((select max(seq) + 1 from public.field_visits where employee_id = me and day = d), 1))
    on conflict (employee_id, party_id, day) do update set status = case when field_visits.status = 'cancelled' then 'planned' else field_visits.status end returning * into v;
    r := jsonb_build_object('visit', v.id);
    update public.field_ops set result = r where company_id = p_company and client_id = p_client; return r;
  end if;
  -- the visit by its id, or the same customer on the same day (a visit added on the phone may have been planned meanwhile)
  select * into v from public.field_visits x where x.company_id = p_company and x.employee_id = me and (x.id = nullif(p->>'visit', '')::uuid or (x.party_id = nullif(p->>'party', '')::uuid and x.day = d)) order by (x.id = nullif(p->>'visit', '')::uuid) desc nulls last limit 1 for update;
  if not found then raise exception 'الزيارة غير موجودة في خطتك (ربما نقلها المدير أو ألغاها)'; end if;
  if v.day <> d then raise exception 'الزيارة ليوم آخر'; end if;
  if v.status = 'cancelled' then raise exception 'ألغى المدير هذه الزيارة'; end if;
  -- the position is kept only when the company keeps positions and he is working: not on leave and not signed out for the day
  la := nullif(p->>'lat', '')::numeric; lo := nullif(p->>'lng', '')::numeric;
  if la is null or lo is null or la not between -90 and 90 or lo not between -180 and 180 then la := null; lo := null; end if;
  select * into a from public.attendance where employee_id = me and day = d;
  loc := s.loc_on and la is not null and public.emp_away(me, d) is distinct from 'leave' and (a.id is null or a.check_out is null or a.check_out >= p_at);
  if loc then select * into pt from public.party_point(v.party_id); m := public.geo_m(la, lo, pt.lat, pt.lng); else la := null; lo := null; end if;
  if p_kind = 'in' then
    if v.status <> 'planned' then raise exception 'سُجّلت هذه الزيارة من قبل'; end if;
    select count(*) into n from public.field_visits x where x.employee_id = me and x.day = d and x.status = 'in';
    if n > 0 then raise exception 'سجّل الخروج من الزيارة المفتوحة أولا'; end if;
    update public.field_visits set status = 'in', in_at = p_at, in_lat = round(la, 6), in_lng = round(lo, 6), in_acc = case when loc then least(greatest(round(coalesce(nullif(p->>'acc', '')::numeric, 0)), 0), 999999)::int end, in_m = m, in_offline = late where id = v.id;
    r := jsonb_build_object('visit', v.id, 'm', m, 'loc', loc);
  elsif p_kind = 'out' then
    if v.status <> 'in' then raise exception 'سجّل الوصول أولا'; end if;
    if p_at < v.in_at then raise exception 'وقت الخروج قبل وقت الوصول'; end if;
    if coalesce(p->>'result', '') not in ('order','no_need','absent','closed','collected','follow','complaint','other') then raise exception 'اختر نتيجة الزيارة'; end if;
    if p->>'result' in ('other','complaint') and length(btrim(coalesce(p->>'note', ''))) < 3 then raise exception 'اكتب ما حدث في الملاحظة'; end if;
    nd := nullif(p->>'next_on', '')::date;
    if nd is not null and (nd <= d or nd > d + 365) then raise exception 'الزيارة القادمة بعد يوم الزيارة وخلال سنة'; end if;
    update public.field_visits set status = 'done', out_at = p_at, out_lat = round(la, 6), out_lng = round(lo, 6), out_m = m, out_offline = late, result = p->>'result', note = nullif(left(btrim(coalesce(p->>'note', '')), 1000), ''), next_on = nd where id = v.id;
    if nd is not null then
      insert into public.field_visits(company_id, employee_id, party_id, day, source, seq) values (p_company, me, v.party_id, nd, 'next', coalesce((select max(seq) + 1 from public.field_visits where employee_id = me and day = nd), 1)) on conflict (employee_id, party_id, day) do nothing;
    end if;
    r := jsonb_build_object('visit', v.id, 'm', m, 'loc', loc);
  elsif p_kind = 'skip' then
    if v.status <> 'planned' then raise exception 'سُجّلت هذه الزيارة من قبل'; end if;
    if length(btrim(coalesce(p->>'note', ''))) < 3 then raise exception 'اكتب السبب'; end if;
    update public.field_visits set status = 'skipped', note = left(btrim(p->>'note'), 1000) where id = v.id;
    r := jsonb_build_object('visit', v.id);
  else   -- order: the permission, the prices and the credit limit are checked here, whatever the phone showed
    if v.status not in ('in','done') then raise exception 'سجّل الوصول أولا'; end if;
    perform public.require_fin(p_company, 'sales');
    if jsonb_typeof(coalesce(p->'lines', 'null')) <> 'array' or jsonb_array_length(p->'lines') not between 1 and 200 then raise exception 'أضف صنفا واحدا على الأقل'; end if;
    for l in select * from jsonb_array_elements(p->'lines') loop
      select * into it from public.items where id = nullif(l->>'item', '')::uuid and company_id = p_company;
      if not found or not it.active then raise exception 'صنف في الطلب لم يعد متاحا للبيع: %', coalesce(it.name, l->>'name', ''); end if;
      q := nullif(l->>'qty', '')::numeric; dc := coalesce(nullif(l->>'disc', '')::numeric, 0);
      if q is null or q <= 0 then raise exception 'الكمية أكبر من صفر'; end if;
      pr := public.list_price(v.party_id, it.id, q);
      if nullif(l->>'seen', '') is null or abs((l->>'seen')::numeric - pr) > 0.00005 then
        raise exception 'تغيّر سعر «%» من % إلى %: راجع الطلب مع العميل وأعد إرساله', it.name, coalesce(l->>'seen', '—'), trim_scale(pr); end if;
      lines := lines || jsonb_build_object('item', it.id, 'qty', q, 'price', pr, 'disc', dc, 'vat', it.vat_rate);
    end loop;
    begin
      sid := public.sales_doc_save(p_company, jsonb_build_object('kind', 'order', 'party', v.party_id, 'date', least(d, current_date), 'note', left(btrim(coalesce(p->>'note', '')), 500), 'lines', lines));
      update public.sales_orders set field_visit_id = v.id, sales_rep_id = coalesce(sales_rep_id, me) where id = sid;
      set constraints all immediate;   -- the approval policy answers now, not when the request ends
      set constraints all deferred;
    exception when others then
      if sqlerrm = 'WAAD_APPR' then raise exception 'هذا الطلب يحتاج اعتمادا حسب سياسة المنشأة: سجّله من «أوامر البيع» ليُرفع للاعتماد'; end if;
      raise;
    end;
    select * into so from public.sales_orders where id = sid; cs := public.credit_status(p_company, v.party_id);
    r := jsonb_build_object('visit', v.id, 'order', so.id, 'no', so.no, 'total', so.total, 'appr', so.price_appr, 'over', coalesce((cs->>'over')::boolean, false) or coalesce((cs->>'held')::boolean, false));
  end if;
  update public.field_ops set result = r where company_id = p_company and client_id = p_client;
  return r;
end $$;

-- the manager's board: each representative's planned and done visits with the orders taken during them; positions only for who may see them
create or replace function public.field_board(p_company uuid, p_from date, p_to date, p_emp uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare td date := public.riyadh_today(); s public.field_settings := public.field_cfg(p_company); r jsonb;
begin
  perform public.field_mgr(p_company);
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 92 then raise exception 'الفترة حتى 3 أشهر'; end if;
  if td between p_from and p_to and not coalesce(public.co_readonly(p_company), false) then perform public.field_gen(p_company, null, td); end if;
  with v as (select x.*, public.field_loc_ok(p_company, x.employee_id) lk from public.field_visits x where x.company_id = p_company and x.day between p_from and p_to and (p_emp is null or x.employee_id = p_emp) and x.status <> 'cancelled'
               and coalesce(public.emp_branch_ok(p_company, x.employee_id), false)),
    o as (select so.field_visit_id vid, count(*) n, sum(so.total) total from public.sales_orders so where so.field_visit_id in (select id from v) and so.status <> 'cancelled' group by 1),
    e as (select v.employee_id, count(*) filter (where v.source <> 'rep') planned, count(*) filter (where v.source <> 'rep' and v.status = 'done') planned_done, count(*) filter (where v.source = 'rep' and v.status = 'done') extra,
            count(*) filter (where v.status = 'skipped') skipped, count(*) filter (where v.status in ('planned','in') and v.day < td) missed, count(*) filter (where v.status = 'done') done,
            round(avg(extract(epoch from v.out_at - v.in_at) / 60) filter (where v.status = 'done'))::int mins, count(*) filter (where v.lk and v.in_m > s.near_m) far, coalesce(sum(o.n), 0) orders, coalesce(sum(o.total), 0) total from v left join o on o.vid = v.id group by 1)
  select jsonb_build_object('today', td, 'near_m', s.near_m, 'keep_days', s.keep_days,
    'reps', coalesce((select jsonb_agg(to_jsonb(e) || jsonb_build_object('name', em.full_name, 'away', case when p_from = p_to then public.emp_away(em.id, p_from) end) order by em.full_name) from e join public.employees em on em.id = e.employee_id), '[]'),
    'plans', coalesce((select jsonb_agg(jsonb_build_object('emp', em.id, 'name', em.full_name, 'n', k.n) order by em.full_name) from (select employee_id, count(*) n from public.field_plans where company_id = p_company group by 1) k join public.employees em on em.id = k.employee_id where coalesce(public.emp_branch_ok(p_company, em.id), false)), '[]'),
    'visits', coalesce((select jsonb_agg(z.j order by z.day, z.name, z.seq) from (select v.day, em.full_name name, v.seq, jsonb_build_object('id', v.id, 'emp', v.employee_id, 'rep', em.full_name, 'party', v.party_id, 'customer', p.name, 'day', v.day, 'seq', v.seq, 'source', v.source, 'status', v.status, 'in_at', v.in_at, 'out_at', v.out_at,
        'offline', v.in_offline or v.out_offline, 'result', v.result, 'note', v.note, 'next_on', v.next_on, 'orders', coalesce(o.n, 0), 'total', coalesce(o.total, 0), 'loc', v.lk, 'in_m', case when v.lk then v.in_m end, 'in_lat', case when v.lk then v.in_lat end, 'in_lng', case when v.lk then v.in_lng end,
        'lat', a.lat, 'lng', a.lng) j
      from v join public.employees em on em.id = v.employee_id join public.parties p on p.id = v.party_id left join o on o.vid = v.id left join lateral public.party_point(v.party_id) a on true order by v.day desc, em.full_name, v.seq limit 1000) z), '[]')) into r;
  return r;
end $$;
create or replace function public.field_plan_get(p_company uuid, p_emp uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.field_mgr(p_company);
  if not coalesce(public.emp_branch_ok(p_company, p_emp), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('party', f.party_id, 'name', p.name, 'days', to_jsonb(f.weekdays), 'every', f.every_weeks, 'start', f.start_on, 'lat', a.lat, 'lng', a.lng) order by f.seq)
    from public.field_plans f join public.parties p on p.id = f.party_id left join lateral public.party_point(f.party_id) a on true where f.company_id = p_company and f.employee_id = p_emp), '[]');
end $$;

-- the sweep (the notify job): today's visits of every company, and the positions past their days
create or replace function public.field_sweep() returns jsonb language plpgsql security definer set search_path = public as $$
declare c uuid; g int := 0; n int;
begin
  for c in select distinct company_id from public.field_plans loop g := g + public.field_gen(c, null, public.riyadh_today()); end loop;
  update public.field_visits v set in_lat = null, in_lng = null, in_acc = null, in_m = null, out_lat = null, out_lng = null, out_m = null, loc_deleted_at = now()
   where (v.in_lat is not null or v.out_lat is not null) and v.in_at < now() - make_interval(days => coalesce((select s.keep_days from public.field_settings s where s.company_id = v.company_id), 30));
  get diagnostics n = row_count;
  delete from public.field_ops where received_at < now() - interval '60 days';   -- a device entry is accepted for 7 days only
  return jsonb_build_object('visits', g, 'positions', n);
end $$;
revoke all on function public.field_sweep() from public, anon, authenticated;

-- ================= B. technicians: skills, board, warnings, suggestions =================
create or replace function public.tech_skill_save(p_company uuid, p_id uuid, p_name text, p_active boolean) returns uuid language plpgsql security definer set search_path = public as $$
declare id_ uuid := p_id;
begin
  perform public.field_mgr(p_company);
  if length(btrim(coalesce(p_name, ''))) not between 2 and 80 then raise exception 'اكتب اسم المهارة'; end if;
  if exists(select 1 from public.tech_skills where company_id = p_company and name = btrim(p_name) and id is distinct from p_id) then raise exception 'المهارة مسجلة من قبل'; end if;
  if id_ is null then insert into public.tech_skills(company_id, name) values (p_company, btrim(p_name)) returning id into id_;
  else update public.tech_skills set name = btrim(p_name), active = coalesce(p_active, active) where id = id_ and company_id = p_company; if not found then raise exception 'المهارة غير موجودة'; end if; end if;
  return id_;
end $$;
-- one technician's skills: [{skill, until}]; an empty list removes them all
create or replace function public.tech_skills_set(p_company uuid, p_emp uuid, p_rows jsonb) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.field_mgr(p_company);
  if not exists(select 1 from public.employees where id = p_emp and company_id = p_company) or not coalesce(public.emp_branch_ok(p_company, p_emp), false) then raise exception 'الموظف غير موجود'; end if;
  if exists(select 1 from jsonb_array_elements(coalesce(p_rows, '[]')) x where not exists(select 1 from public.tech_skills k where k.id = (x->>'skill')::uuid and k.company_id = p_company)) then raise exception 'المهارة غير موجودة'; end if;
  delete from public.tech_emp_skills where employee_id = p_emp and company_id = p_company;
  insert into public.tech_emp_skills(company_id, employee_id, skill_id, valid_until) select distinct on (x->>'skill') p_company, p_emp, (x->>'skill')::uuid, nullif(x->>'until', '')::date from jsonb_array_elements(coalesce(p_rows, '[]')) x;
end $$;

-- the visit form (0191) also saves the skill it needs and its length, when it sends them
do $b$ declare src text := pg_get_functiondef('public.field_job_save(uuid, uuid, jsonb)'::regprocedure); a text := '  return jid;'; begin
  if position('p ? ''skill''' in src) = 0 then
    if position(a in src) = 0 then raise exception '0356: text not found in field_job_save'; end if;
    execute replace(src, a, $q$  if p ? 'skill' or p ? 'dur' then   -- 0356
    if nullif(p->>'skill', '') is not null and not exists(select 1 from public.tech_skills where id = (p->>'skill')::uuid and company_id = p_company) then raise exception 'المهارة غير موجودة'; end if;
    if coalesce(nullif(p->>'dur', '')::int, 60) not between 15 and 1440 then raise exception 'مدة الزيارة بين 15 دقيقة و24 ساعة'; end if;
    update public.field_jobs set skill_id = case when p ? 'skill' then nullif(p->>'skill', '')::uuid else skill_id end, dur_min = coalesce(nullif(p->>'dur', '')::int, dur_min) where id = jid;
  end if;
  return jid;$q$);
  end if;
end $b$;

-- what is wrong with giving this visit to this person at this time: busy, away, off, no_skill, ended (a list; empty = nothing)
create or replace function public.fj_warn(p_job uuid, p_emp uuid, p_at timestamptz, p_dur int, p_skill uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare w jsonb := '[]'; x record; aw text; d date := (p_at at time zone 'Asia/Riyadh')::date;
begin
  for x in select j.no, j.scheduled_at, j.dur_min from public.field_jobs j where j.assigned_to = p_emp and j.id is distinct from p_job and j.status in ('scheduled','on_way','started')
      and j.scheduled_at < p_at + make_interval(mins => p_dur) and j.scheduled_at + make_interval(mins => j.dur_min) > p_at order by j.scheduled_at limit 5 loop
    w := w || jsonb_build_object('k', 'busy', 'no', x.no, 'at', x.scheduled_at, 'dur', x.dur_min); end loop;
  aw := public.emp_away(p_emp, d); if aw is not null then w := w || jsonb_build_object('k', aw); end if;
  if p_skill is not null and not exists(select 1 from public.tech_emp_skills s where s.employee_id = p_emp and s.skill_id = p_skill and (s.valid_until is null or s.valid_until >= d)) then
    w := w || jsonb_build_object('k', case when exists(select 1 from public.tech_emp_skills s where s.employee_id = p_emp and s.skill_id = p_skill) then 'expired' else 'no_skill' end, 'name', (select name from public.tech_skills where id = p_skill)); end if;
  return w;
end $$;
revoke all on function public.fj_warn(uuid, uuid, timestamptz, int, uuid) from public, anon, authenticated;

-- give a visit its technician, time, length and skill. With warnings nothing is saved until p_force says it was read
create or replace function public.fj_assign(p_job uuid, p jsonb, p_force boolean) returns jsonb language plpgsql security definer set search_path = public as $$
declare j public.field_jobs; emp uuid; at_ timestamptz; dur int; sk uuid; w jsonb := '[]';
begin
  select * into j from public.field_jobs where id = p_job for update;
  if not found then raise exception 'الزيارة غير موجودة' using errcode = '42501'; end if;
  perform public.field_mgr(j.company_id);
  if j.status in ('done','failed','cancelled') then raise exception 'المهمة منتهية'; end if;
  emp := case when p ? 'emp' then nullif(p->>'emp', '')::uuid else j.assigned_to end; at_ := coalesce(nullif(p->>'at', '')::timestamptz, j.scheduled_at);
  dur := coalesce(nullif(p->>'dur', '')::int, j.dur_min); sk := case when p ? 'skill' then nullif(p->>'skill', '')::uuid else j.skill_id end;
  if dur not between 15 and 1440 then raise exception 'مدة الزيارة بين 15 دقيقة و24 ساعة'; end if;
  if sk is not null and not exists(select 1 from public.tech_skills where id = sk and company_id = j.company_id) then raise exception 'المهارة غير موجودة'; end if;
  if j.status = 'started' and emp is distinct from j.assigned_to then raise exception 'بدأ الفني العمل: لا تُنقل الزيارة'; end if;
  if emp is not null then
    if not exists(select 1 from public.employees where id = emp and company_id = j.company_id) or not coalesce(public.emp_branch_ok(j.company_id, emp), false) then raise exception 'الموظف غير موجود'; end if;
    perform pg_advisory_xact_lock(hashtextextended('fj:' || emp::text, 0));   -- two dispatchers at once: the second sees the first's visit
    w := public.fj_warn(j.id, emp, at_, dur, sk);
    if exists(select 1 from jsonb_array_elements(w) x where x->>'k' = 'ended') then raise exception 'الموظف ليس على رأس العمل في هذا اليوم'; end if;
    if jsonb_array_length(w) > 0 and not coalesce(p_force, false) then return jsonb_build_object('saved', false, 'warnings', w); end if;
  end if;
  update public.field_jobs set assigned_to = emp, scheduled_at = at_, dur_min = dur, skill_id = sk, status = case when emp is distinct from j.assigned_to and status = 'on_way' then 'scheduled' else status end where id = p_job;
  return jsonb_build_object('saved', true, 'warnings', w);
end $$;

-- who suits a visit: has the skill, is free at the time, carries less that day, and has the nearest other visit that day
create or replace function public.fj_suggest(p_job uuid, p_at timestamptz, p_dur int, p_skill uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare j public.field_jobs; at_ timestamptz; d date; dur int; la numeric; lo numeric;
begin
  select * into j from public.field_jobs where id = p_job;
  if not found then raise exception 'الزيارة غير موجودة' using errcode = '42501'; end if;
  perform public.field_mgr(j.company_id);
  at_ := coalesce(p_at, j.scheduled_at); d := (at_ at time zone 'Asia/Riyadh')::date; dur := least(greatest(coalesce(p_dur, j.dur_min), 15), 1440);
  la := coalesce(j.lat, (select lat from public.party_addresses where id = j.address_id)); lo := coalesce(j.lng, (select lng from public.party_addresses where id = j.address_id));
  return coalesce((select jsonb_agg(to_jsonb(z) - 'bad' order by z.bad, z.mins, z.m nulls last, z.name) from (
    select t.id emp, t.full_name name, t.w warnings, t.mins, t.n, t.m, (select count(*) * 1000 from jsonb_array_elements(t.w)) bad from (
      select e.id, e.full_name, public.fj_warn(j.id, e.id, at_, dur, p_skill) w, k.mins, k.n, k.m from public.employees e
        left join lateral (select coalesce(sum(x.dur_min), 0)::int mins, count(*)::int n, min(public.geo_m(la, lo, coalesce(x.lat, a.lat), coalesce(x.lng, a.lng))) m from public.field_jobs x left join public.party_addresses a on a.id = x.address_id
           where x.assigned_to = e.id and x.id <> j.id and x.status <> 'cancelled' and (x.scheduled_at at time zone 'Asia/Riyadh')::date = d) k on true
       where e.company_id = j.company_id and coalesce(public.emp_branch_ok(j.company_id, e.id), false) and (e.end_date is null or e.end_date >= d)
         and (exists(select 1 from public.tech_emp_skills s where s.employee_id = e.id) or exists(select 1 from public.field_jobs y where y.assigned_to = e.id and y.scheduled_at > now() - interval '120 days'))) t
     order by bad, t.mins, t.m nulls last limit 8) z), '[]');
end $$;

create or replace function public.fj_board(p_company uuid, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare b jsonb;
begin
  perform public.field_mgr(p_company);
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 31 then raise exception 'الفترة حتى شهر'; end if;
  with js as (select j.* from public.field_jobs j where j.company_id = p_company and j.status <> 'cancelled' and ((j.scheduled_at at time zone 'Asia/Riyadh')::date between p_from and p_to or (j.assigned_to is null and j.status = 'scheduled'))
                and (j.assigned_to is null or coalesce(public.emp_branch_ok(p_company, j.assigned_to), false))),
    ts as (select e.id, e.full_name from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= p_from) and coalesce(public.emp_branch_ok(p_company, e.id), false)
             and (exists(select 1 from public.tech_emp_skills s where s.employee_id = e.id) or e.id in (select assigned_to from js) or exists(select 1 from public.field_jobs y where y.assigned_to = e.id and y.scheduled_at > now() - interval '60 days')))
  select jsonb_build_object('today', public.riyadh_today(),
    'skills', coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'name', k.name, 'active', k.active) order by k.name) from public.tech_skills k where k.company_id = p_company), '[]'),
    'techs', coalesce((select jsonb_agg(jsonb_build_object('id', ts.id, 'name', ts.full_name, 'skills', coalesce((select jsonb_agg(jsonb_build_object('skill', s.skill_id, 'until', s.valid_until)) from public.tech_emp_skills s where s.employee_id = ts.id), '[]'),
        'away', coalesce((select jsonb_object_agg(g.d, public.emp_away(ts.id, g.d::date)) from (select to_char(x, 'YYYY-MM-DD') d from generate_series(p_from, p_to, interval '1 day') x) g where public.emp_away(ts.id, g.d::date) is not null), '{}')) order by ts.full_name) from ts), '[]'),
    'jobs', coalesce((select jsonb_agg(jsonb_build_object('id', j.id, 'no', j.no, 'title', j.title, 'party', p.name, 'address', j.address, 'at', j.scheduled_at, 'day', (j.scheduled_at at time zone 'Asia/Riyadh')::date, 'dur', j.dur_min, 'skill', j.skill_id, 'emp', j.assigned_to, 'status', j.status,
        'lat', coalesce(j.lat, a.lat), 'lng', coalesce(j.lng, a.lng), 'warnings', case when j.assigned_to is not null and j.status in ('scheduled','on_way') then public.fj_warn(j.id, j.assigned_to, j.scheduled_at, j.dur_min, j.skill_id) else '[]' end) order by j.scheduled_at)
      from (select * from js order by scheduled_at limit 600) j left join public.parties p on p.id = j.party_id left join public.party_addresses a on a.id = j.address_id), '[]')) into b;
  return b;
end $$;

-- ================= C. delivery trips =================
-- who prepares trips: the sales or stock permission (dlv_mgr), never a representative limited to his own customers, inside his branches
create or replace function public.trip_mgr(p_company uuid) returns void language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.dlv_mgr(p_company), false) or p_company in (select public.rep_own_cos()) then raise exception 'رحلات التوصيل لمن يملك صلاحية المبيعات أو المخزون' using errcode = '42501'; end if;
end $$;
create or replace function public.trip_get(p_trip uuid, p_lock boolean) returns public.delivery_trips language plpgsql security definer set search_path = public as $$
declare t public.delivery_trips;
begin
  if p_lock then select * into t from public.delivery_trips where id = p_trip for update; else select * into t from public.delivery_trips where id = p_trip; end if;
  if not found then raise exception 'الرحلة غير موجودة' using errcode = '42501'; end if;
  perform public.trip_mgr(t.company_id);
  if not coalesce(public.branch_ok(t.company_id, t.branch_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return t;
end $$;
create or replace function public.trip_note_ok(n public.delivery_notes) returns boolean language sql stable security definer set search_path = public as $$
  select (n.warehouse_id is null or coalesce(public.wh_ok(n.warehouse_id), false)) and coalesce(public.branch_ok(n.company_id, (select o.branch_id from public.sales_orders o where o.id = n.order_id)), false) $$;
revoke all on function public.trip_mgr(uuid), public.trip_get(uuid, boolean), public.trip_note_ok(public.delivery_notes) from public, anon, authenticated;

create or replace function public.trip_item_dims(p_company uuid, p_item uuid, p_kg numeric, p_m3 numeric) returns void language plpgsql security definer set search_path = public as $$
begin
  if not (coalesce(public.fin_can(p_company, 'items'), false) or coalesce(public.fin_can(p_company, 'stock'), false)) then raise exception 'وزن الصنف وحجمه لمن يملك صلاحية المخزون أو الأصناف' using errcode = '42501'; end if;
  if p_kg < 0 or p_m3 < 0 or p_kg > 9999999 or p_m3 > 99999 then raise exception 'الوزن والحجم لا يكونان سالبين'; end if;
  update public.items set weight_kg = round(p_kg, 4), volume_m3 = round(p_m3, 6) where id = p_item and company_id = p_company;
  if not found then raise exception 'صنف غير موجود'; end if;
end $$;
create or replace function public.trip_vehicle_cap(p_company uuid, p_vehicle uuid, p_kg numeric, p_m3 numeric) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.trip_mgr(p_company);
  if p_kg <= 0 or p_m3 <= 0 or p_kg > 99999999 or p_m3 > 9999999 then raise exception 'السعة أكبر من صفر'; end if;
  update public.vehicles set max_kg = round(p_kg, 2), max_m3 = round(p_m3, 3) where id = p_vehicle and company_id = p_company;
  if not found then raise exception 'المركبة غير موجودة'; end if;
end $$;

-- what can go on a trip: delivery notes that have not been handed over and are on no other trip, and open orders with goods left to deliver;
-- with them the vehicles, their capacity and whose papers have expired
create or replace function public.trip_ready(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today();
begin
  perform public.trip_mgr(p_company);
  return jsonb_build_object('today', td,
    'notes', coalesce((select jsonb_agg(z.j order by z.date, z.no) from (select n.date, n.no, jsonb_build_object('id', n.id, 'no', n.no, 'date', n.date, 'customer', p.name, 'address', coalesce(nullif(n.address->>'text', ''), p.city), 'lat', n.address->'lat', 'lng', n.address->'lng', 'dstatus', n.dstatus, 'fail', n.fail_reason, 'order', o.no, 'promised', o.promised_on, 'cod', n.cod_amount) j
        from public.delivery_notes n join public.parties p on p.id = n.party_id join public.sales_orders o on o.id = n.order_id
       where n.company_id = p_company and n.status = 'posted' and n.dstatus in ('pending','failed') and n.date > td - 180 and public.trip_note_ok(n) and not exists(select 1 from public.delivery_trip_stops s where s.note_id = n.id and s.live) order by n.date, n.no limit 300) z), '[]'),
    'orders', coalesce((select jsonb_agg(z.j order by z.due nulls last, z.no) from (select o.promised_on due, o.no, jsonb_build_object('id', o.id, 'no', o.no, 'date', o.date, 'customer', p.name, 'address', coalesce(nullif(o.address->>'text', ''), p.city), 'promised', o.promised_on, 'left', k.n) j
        from public.sales_orders o join public.parties p on p.id = o.party_id join lateral (select count(*) n from public.sales_order_lines l join public.items i on i.id = l.item_id where l.order_id = o.id and i.type = 'stock' and l.qty > l.delivered) k on k.n > 0
       where o.company_id = p_company and o.kind = 'order' and o.status = 'open' and coalesce(o.price_appr, 'approved') = 'approved' and o.date > td - 180 and coalesce(public.branch_ok(o.company_id, o.branch_id), false) and (o.warehouse_id is null or coalesce(public.wh_ok(o.warehouse_id), false)) order by o.promised_on nulls last, o.no limit 300) z), '[]'),
    'vehicles', coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'plate', v.plate, 'name', concat_ws(' ', v.make, v.model), 'driver', v.driver_id, 'max_kg', v.max_kg, 'max_m3', v.max_m3, 'km', v.odometer) order by v.plate) from public.vehicles v where v.company_id = p_company and v.active), '[]'));
end $$;

create or replace function public.trip_save(p_company uuid, p_id uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare t public.delivery_trips; id_ uuid := p_id; td date := public.riyadh_today(); d date := coalesce(nullif(p->>'date', '')::date, public.riyadh_today()); veh uuid := nullif(p->>'vehicle', '')::uuid; dr uuid := nullif(p->>'driver', '')::uuid; sc uuid[]; br uuid := nullif(p->>'branch', '')::uuid;
begin
  perform public.trip_mgr(p_company);
  if d < td - 7 or d > td + 90 then raise exception 'تاريخ الرحلة قريب من اليوم'; end if;
  if veh is not null and not exists(select 1 from public.vehicles where id = veh and company_id = p_company and active) then raise exception 'المركبة غير موجودة'; end if;
  if dr is not null and not exists(select 1 from public.employees where id = dr and company_id = p_company and (end_date is null or end_date >= d)) then raise exception 'الموظف غير موجود'; end if;
  sc := public.branch_scope(p_company);
  if br is null and sc is not null then br := sc[1]; end if;
  if br is not null and (not exists(select 1 from public.branches where id = br and company_id = p_company) or not coalesce(public.branch_ok(p_company, br), false)) then raise exception 'الفرع غير موجود'; end if;
  if id_ is null then
    insert into public.delivery_trips(company_id, no, date, vehicle_id, driver_id, branch_id, note) values (p_company, public.next_doc_no(p_company, 'DT'), d, veh, dr, br, nullif(left(btrim(coalesce(p->>'note', '')), 500), '')) returning id into id_;
  else
    t := public.trip_get(id_, true);
    if t.company_id <> p_company then raise exception 'غير مصرح' using errcode = '42501'; end if;
    if t.status <> 'draft' then raise exception 'خرجت الرحلة: لا تُعدَّل بياناتها'; end if;
    update public.delivery_trips set date = d, vehicle_id = veh, driver_id = dr, branch_id = coalesce(br, branch_id), note = nullif(left(btrim(coalesce(p->>'note', '')), 500), '') where id = id_;
  end if;
  return id_;
end $$;

-- add stops: delivery notes as they are; an order first gets its delivery note for all that is left of it (delivery_post: the stock,
-- price and credit checks stay as they are)
create or replace function public.trip_add(p_trip uuid, p_notes uuid[], p_orders uuid[]) returns int language plpgsql security definer set search_path = public as $$
declare t public.delivery_trips := public.trip_get(p_trip, true); x uuid; n public.delivery_notes; o public.sales_orders; ids uuid[] := coalesce(p_notes, '{}'); k int := 0; ls jsonb;
begin
  if t.status <> 'draft' then raise exception 'خرجت الرحلة: لا تُضاف لها محطات'; end if;
  foreach x in array coalesce(p_orders, '{}') loop
    select * into o from public.sales_orders where id = x and company_id = t.company_id and kind = 'order';
    if not found or not coalesce(public.branch_ok(o.company_id, o.branch_id), false) then raise exception 'الأمر غير موجود'; end if;
    if exists(select 1 from public.sales_order_lines l join public.items i on i.id = l.item_id where l.order_id = x and l.qty > l.delivered and i.track_serial) then
      raise exception 'في الأمر % صنف بأرقام تسلسلية: أصدر إشعار تسليمه من صفحة الأمر واختر أرقامه، ثم أضف الإشعار إلى الرحلة', o.no; end if;
    select jsonb_agg(jsonb_build_object('line', l.id, 'qty', l.qty - l.delivered) order by l.id) into ls from public.sales_order_lines l join public.items i on i.id = l.item_id where l.order_id = x and l.qty > l.delivered and i.type = 'stock';
    ids := ids || public.delivery_post(x, jsonb_build_object('lines', coalesce(ls, '[]')));
  end loop;
  foreach x in array ids loop
    select * into n from public.delivery_notes where id = x and company_id = t.company_id for update;
    if not found or not public.trip_note_ok(n) then raise exception 'إذن التسليم غير موجود'; end if;
    if n.status = 'void' or n.dstatus not in ('pending','failed') then raise exception 'إذن التسليم % خرج أو سُلّم من قبل', n.no; end if;
    if exists(select 1 from public.delivery_trip_stops s where s.note_id = x and s.live) then raise exception 'إذن التسليم % في رحلة أخرى', n.no; end if;
    insert into public.delivery_trip_stops(company_id, trip_id, note_id, seq, first_note_no) values (t.company_id, t.id, x, coalesce((select max(seq) from public.delivery_trip_stops where trip_id = t.id), 0) + 1, n.no); k := k + 1;
  end loop;
  if (select count(*) from public.delivery_trip_stops where trip_id = t.id) > 100 then raise exception 'الرحلة حتى 100 محطة'; end if;
  return k;
end $$;
create or replace function public.trip_remove(p_stop uuid) returns void language plpgsql security definer set search_path = public as $$
declare s public.delivery_trip_stops; t public.delivery_trips;
begin
  select * into s from public.delivery_trip_stops where id = p_stop;
  if not found then raise exception 'المحطة غير موجودة' using errcode = '42501'; end if;
  t := public.trip_get(s.trip_id, true);
  if t.status <> 'draft' then raise exception 'خرجت الرحلة: سجّل نتيجة المحطة بدل حذفها'; end if;
  delete from public.delivery_trip_stops where id = p_stop;
end $$;
-- the stop order: the dispatcher, or the driver once the trip is out
create or replace function public.trip_order(p_trip uuid, p_ids uuid[]) returns void language plpgsql security definer set search_path = public as $$
declare t public.delivery_trips;
begin
  select * into t from public.delivery_trips where id = p_trip for update;
  if not found then raise exception 'الرحلة غير موجودة' using errcode = '42501'; end if;
  if not coalesce(t.status = 'out' and t.driver_id = public.my_employee(t.company_id), false) then perform public.trip_get(p_trip, false); end if;
  if t.status not in ('draft','out') then raise exception 'الرحلة مقفلة'; end if;
  update public.delivery_trip_stops s set seq = x.n from unnest(p_ids) with ordinality x(id, n) where s.id = x.id and s.trip_id = p_trip;
end $$;

-- the load of a trip: weight and volume of every line whose item carries them, and how many items do not
create or replace function public.trip_load(p_trip uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('kg', round(coalesce(sum(l.qty * i.weight_kg), 0), 2), 'm3', round(coalesce(sum(l.qty * i.volume_m3), 0), 3), 'no_kg', count(distinct i.id) filter (where i.weight_kg is null), 'no_m3', count(distinct i.id) filter (where i.volume_m3 is null))
    from public.delivery_trip_stops s join public.delivery_note_lines l on l.note_id = s.note_id join public.items i on i.id = l.item_id where s.trip_id = p_trip $$;
-- what to look at before leaving
create or replace function public.trip_warn(p_trip uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare t public.delivery_trips; v public.vehicles; w jsonb := '[]'; ld jsonb := public.trip_load(p_trip); x text; aw text;
begin
  select * into t from public.delivery_trips where id = p_trip;
  if t.vehicle_id is not null then
    select * into v from public.vehicles where id = t.vehicle_id;
    if v.max_kg is not null and (ld->>'kg')::numeric > v.max_kg then w := w || jsonb_build_object('k', 'over_kg', 'a', ld->'kg', 'b', v.max_kg); end if;
    if v.max_m3 is not null and (ld->>'m3')::numeric > v.max_m3 then w := w || jsonb_build_object('k', 'over_m3', 'a', ld->'m3', 'b', v.max_m3); end if;
    if v.max_kg is not null and (ld->>'no_kg')::int > 0 then w := w || jsonb_build_object('k', 'no_kg', 'a', ld->'no_kg'); end if;
    if v.istimara_expiry < t.date then w := w || '{"k":"istimara"}'::jsonb; end if;
    if v.insurance_expiry < t.date then w := w || '{"k":"insurance"}'::jsonb; end if;
    if v.inspection_expiry < t.date then w := w || '{"k":"inspection"}'::jsonb; end if;
    for x in select no from public.delivery_trips where vehicle_id = t.vehicle_id and date = t.date and id <> t.id and status in ('draft','out') union all
             select no from public.fleet_trips f where f.vehicle_id = t.vehicle_id and f.status in ('assigned','started') and t.date between (f.depart_at at time zone 'Asia/Riyadh')::date and (coalesce(f.return_at, f.depart_at) at time zone 'Asia/Riyadh')::date limit 3 loop
      w := w || jsonb_build_object('k', 'vehicle_busy', 'a', x); end loop;
  end if;
  if t.driver_id is not null then
    aw := public.emp_away(t.driver_id, t.date); if aw is not null then w := w || jsonb_build_object('k', 'driver_' || aw); end if;
    for x in select no from public.delivery_trips where driver_id = t.driver_id and date = t.date and id <> t.id and status in ('draft','out') limit 3 loop w := w || jsonb_build_object('k', 'driver_busy', 'a', x); end loop;
  end if;
  return w;
end $$;
revoke all on function public.trip_load(uuid), public.trip_warn(uuid) from public, anon, authenticated;

create or replace function public.trip_start(p_trip uuid, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare t public.delivery_trips := public.trip_get(p_trip, true); w jsonb;
begin
  if t.status <> 'draft' then raise exception 'خرجت الرحلة من قبل'; end if;
  if t.vehicle_id is null or t.driver_id is null then raise exception 'اختر المركبة والسائق أولا'; end if;
  if not exists(select 1 from public.delivery_trip_stops where trip_id = t.id) then raise exception 'أضف محطة واحدة على الأقل'; end if;
  if exists(select 1 from public.delivery_trip_stops s join public.delivery_notes n on n.id = s.note_id where s.trip_id = t.id and (n.status = 'void' or n.dstatus not in ('pending','failed'))) then raise exception 'في الرحلة إذن أُلغي أو خرج أو سُلّم: احذفه منها'; end if;
  w := public.trip_warn(t.id);
  if exists(select 1 from jsonb_array_elements(w) x where x->>'k' = 'driver_ended') then raise exception 'السائق ليس على رأس العمل في هذا اليوم'; end if;
  if exists(select 1 from jsonb_array_elements(w) x where x->>'k' in ('over_kg','over_m3')) and length(btrim(coalesce(p->>'over_note', ''))) < 5 then raise exception 'الحمولة أكبر من سعة المركبة: خفف الحمولة أو اكتب سبب الخروج بها'; end if;
  update public.delivery_trips set status = 'out', started_at = now(), start_km = nullif(p->>'km', '')::int, over_note = nullif(left(btrim(coalesce(p->>'over_note', '')), 300), '') where id = t.id;
  update public.delivery_notes n set driver_id = t.driver_id, dstatus = 'out', fail_reason = null from public.delivery_trip_stops s where s.trip_id = t.id and n.id = s.note_id;
end $$;
create or replace function public.trip_cancel(p_trip uuid, p_reason text) returns void language plpgsql security definer set search_path = public as $$
declare t public.delivery_trips := public.trip_get(p_trip, true);
begin
  if t.status <> 'draft' then raise exception 'خرجت الرحلة: أقفلها بدل إلغائها'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  update public.delivery_trip_stops set live = false where trip_id = t.id;
  update public.delivery_trips set status = 'cancelled', cancel_reason = left(btrim(p_reason), 300) where id = t.id;
end $$;

-- part of a delivery was taken: the note is replaced by one with what the customer kept (delivery notes are never edited), the rest goes
-- back to the order's «left to deliver». No stock or ledger entry: a delivery note has none, the invoice does. Returns the new note.
create or replace function public.dn_partial(p_note uuid, p_lines jsonb, p_reason text) returns uuid language plpgsql security definer set search_path = public as $$
declare n public.delivery_notes; l record; q numeric; nid uuid; full_v numeric := 0; kept_v numeric := 0;
begin
  select * into n from public.delivery_notes where id = p_note for update;
  insert into public.delivery_notes(company_id, no, order_id, party_id, date, note, warehouse_id, driver_id, dstatus, address_id)
  values (n.company_id, public.next_doc_no(n.company_id, 'DN'), n.order_id, n.party_id, n.date, left(concat_ws(' · ', n.note, 'بدل ' || n.no || ' (تسليم جزئي)'), 500), n.warehouse_id, n.driver_id, 'out', n.address_id) returning id into nid;
  for l in select x.*, i.name, i.track_serial, ol.net_price * (1 + ol.vat_rate / 100) up from public.delivery_note_lines x join public.items i on i.id = x.item_id join public.sales_order_lines ol on ol.id = x.order_line where x.note_id = p_note order by x.id loop
    q := coalesce((select nullif(j->>'qty', '')::numeric from jsonb_array_elements(p_lines) j where (j->>'line')::bigint = l.id limit 1), l.qty);
    if q < 0 or q > l.qty then raise exception 'الكمية المسلّمة من «%» بين صفر و%', l.name, trim_scale(l.qty); end if;
    if l.track_serial and q <> 0 and q <> l.qty then raise exception '«%» بأرقام تسلسلية: سلّم كميته كاملة أو أعدها كاملة', l.name; end if;
    full_v := full_v + l.qty * l.up; kept_v := kept_v + q * l.up;
    if q > 0 then
      insert into public.delivery_note_lines(note_id, order_line, item_id, qty) values (nid, l.order_line, l.item_id, q);
      if l.track_serial then update public.item_serials set out_id = nid where out_kind = 'delivery' and out_id = p_note and item_id = l.item_id; end if;
    end if;
  end loop;
  -- the old note's quantities leave the order, the new one's take their place
  update public.sales_order_lines ol set delivered = ol.delivered - x.qty + coalesce(y.qty, 0)
    from (select order_line, sum(qty) qty from public.delivery_note_lines where note_id = p_note group by 1) x left join (select order_line, sum(qty) qty from public.delivery_note_lines where note_id = nid group by 1) y on y.order_line = x.order_line where ol.id = x.order_line;
  update public.delivery_notes set cod_amount = case when n.cod_amount is null then null when full_v > 0 then round(n.cod_amount * kept_v / full_v, 2) else n.cod_amount end where id = nid;
  update public.delivery_trip_stops set note_id = nid where note_id = p_note and live;   -- first, so the cancelled note no longer touches its stop
  update public.delivery_notes set status = 'void', void_reason = left('تسليم جزئي، بدله إشعار آخر: ' || p_reason, 300), cod_amount = null where id = p_note;
  return nid;
end $$;
revoke all on function public.dn_partial(uuid, jsonb, text) from public, anon, authenticated;

-- the result of one stop, from the driver's phone or the dispatcher: delivered {name, sign|photo} · partly {name, sign|photo, reason, lines:[{line, qty}]} · refused {reason}
create or replace function public.trip_stop_done(p_stop uuid, p_result text, p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare s public.delivery_trip_stops; t public.delivery_trips; bk jsonb; res text := p_result; nid uuid; tot numeric; ret numeric;
begin
  select * into s from public.delivery_trip_stops where id = p_stop for update;
  if not found then raise exception 'المحطة غير موجودة' using errcode = '42501'; end if;
  select * into t from public.delivery_trips where id = s.trip_id;
  if not coalesce(t.driver_id = public.my_employee(t.company_id), false) then perform public.trip_get(t.id, false); end if;
  if t.status <> 'out' then raise exception 'الرحلة لم تخرج أو أُقفلت'; end if;
  if s.status <> 'pending' then raise exception 'سُجّلت نتيجة هذه المحطة من قبل'; end if;
  if coalesce(res, '') not in ('delivered','partly','refused') then raise exception 'اختر النتيجة'; end if;
  select jsonb_agg(jsonb_build_object('item', l.item_id, 'name', i.name, 'unit', i.unit, 'qty', case when res = 'refused' then l.qty else l.qty - coalesce((select nullif(j->>'qty', '')::numeric from jsonb_array_elements(coalesce(p->'lines', '[]')) j where (j->>'line')::bigint = l.id limit 1), l.qty) end) order by l.id), sum(l.qty)
    into bk, tot from public.delivery_note_lines l join public.items i on i.id = l.item_id where l.note_id = s.note_id;
  bk := coalesce((select jsonb_agg(x) from jsonb_array_elements(bk) x where (x->>'qty')::numeric <> 0), '[]'); select coalesce(sum((x->>'qty')::numeric), 0) into ret from jsonb_array_elements(bk) x;
  if res = 'partly' then
    if ret = 0 then res := 'delivered';
    elsif ret >= tot then raise exception 'لم يستلم العميل شيئا: سجّلها «رفض الاستلام»';
    elsif length(btrim(coalesce(p->>'reason', ''))) < 3 then raise exception 'اكتب سبب إرجاع الباقي'; end if;
  end if;
  if res = 'delivered' then bk := '[]'; end if;
  nid := s.note_id;
  if res = 'partly' then nid := public.dn_partial(s.note_id, p->'lines', btrim(p->>'reason')); end if;
  update public.delivery_trip_stops set status = res, reason = case when res <> 'delivered' then left(btrim(coalesce(p->>'reason', '')), 300) end, done_at = now(), back = bk where id = s.id;
  perform public.delivery_proof(nid, res <> 'refused', p - 'lines');   -- the name with a signature or a photo, or the reason (0163)
  return jsonb_build_object('stop', s.id, 'status', res, 'note', nid, 'cod', (select cod_amount from public.delivery_notes where id = nid));
end $$;
-- a note of a trip that is out, finished from «توصيلاتي» or its own page, or cancelled: the stop says the same
create or replace function public.trip_note_sync() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'void' and old.status <> 'void' then
    delete from public.delivery_trip_stops s using public.delivery_trips t where s.note_id = new.id and t.id = s.trip_id and t.status = 'draft';
    update public.delivery_trip_stops set status = 'undone', live = false, reason = 'أُلغي إشعار التسليم', done_at = now() where note_id = new.id and live and status = 'pending';
  elsif new.dstatus in ('delivered','failed') and new.dstatus is distinct from old.dstatus then
    update public.delivery_trip_stops s set status = case new.dstatus when 'delivered' then 'delivered' else 'refused' end, reason = case when new.dstatus = 'failed' then left(new.fail_reason, 300) end, done_at = now(),
      back = case when new.dstatus = 'failed' then coalesce((select jsonb_agg(jsonb_build_object('item', l.item_id, 'name', i.name, 'unit', i.unit, 'qty', l.qty) order by l.id) from public.delivery_note_lines l join public.items i on i.id = l.item_id where l.note_id = new.id), '[]') else '[]' end
     where s.note_id = new.id and s.live and s.status = 'pending' and exists(select 1 from public.delivery_trips t where t.id = s.trip_id and t.status = 'out');
  end if;
  return null;
end $$;
drop trigger if exists trip_note_sync on public.delivery_notes;
create trigger trip_note_sync after update of status, dstatus on public.delivery_notes for each row execute function public.trip_note_sync();

-- the trip with its stops and lines, for the dispatcher and for its driver
create or replace function public.trip_view(p_trip uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare t public.delivery_trips; drv boolean; s public.field_settings;
begin
  select * into t from public.delivery_trips where id = p_trip;
  if not found then raise exception 'الرحلة غير موجودة' using errcode = '42501'; end if;
  drv := coalesce(t.driver_id = public.my_employee(t.company_id), false);
  if not drv then perform public.trip_get(p_trip, false); end if;
  s := public.field_cfg(t.company_id);
  return to_jsonb(t) - 'created_by' || jsonb_build_object('is_driver', drv, 'driver', (select full_name from public.employees where id = t.driver_id), 'driver_phone', (select phone from public.employees where id = t.driver_id),
    'vehicle', (select jsonb_build_object('plate', v.plate, 'name', concat_ws(' ', v.make, v.model), 'max_kg', v.max_kg, 'max_m3', v.max_m3) from public.vehicles v where v.id = t.vehicle_id),
    'load', public.trip_load(t.id), 'warnings', case when t.status in ('draft','out') then public.trip_warn(t.id) else '[]' end, 'start_lat', s.start_lat, 'start_lng', s.start_lng,
    'stops', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'seq', x.seq, 'status', x.status, 'reason', x.reason, 'done_at', x.done_at, 'back', x.back, 'note_id', n.id, 'note', n.no, 'first_note', x.first_note_no, 'customer', p.name, 'phone', coalesce(n.address->>'phone', p.phone), 'contact', n.address->>'contact',
        'address', coalesce(nullif(n.address->>'text', ''), p.city), 'anote', n.address->>'note', 'lat', n.address->'lat', 'lng', n.address->'lng', 'cod', n.cod_amount, 'cod_collected', n.cod_collected, 'cod_method', n.cod_method, 'proof_name', n.proof_name,
        'lines', coalesce((select jsonb_agg(jsonb_build_object('line', l.id, 'item', l.item_id, 'code', i.code, 'name', i.name, 'unit', i.unit, 'qty', l.qty, 'serial', i.track_serial, 'kg', round(l.qty * i.weight_kg, 3), 'm3', round(l.qty * i.volume_m3, 4)) order by l.id) from public.delivery_note_lines l join public.items i on i.id = l.item_id where l.note_id = n.id), '[]')) order by x.seq, x.id)
      from public.delivery_trip_stops x join public.delivery_notes n on n.id = x.note_id join public.parties p on p.id = n.party_id where x.trip_id = t.id), '[]'));
end $$;
create or replace function public.trips_list(p_company uuid, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.trip_mgr(p_company);
  return coalesce((select jsonb_agg(z.j order by z.date desc, z.no desc) from (select t.date, t.no, jsonb_build_object('id', t.id, 'no', t.no, 'date', t.date, 'status', t.status, 'driver', e.full_name, 'plate', v.plate, 'stops', k.n, 'done', k.d, 'part', k.pt, 'refused', k.r) j
    from public.delivery_trips t left join public.employees e on e.id = t.driver_id left join public.vehicles v on v.id = t.vehicle_id
    left join lateral (select count(*) n, count(*) filter (where s.status = 'delivered') d, count(*) filter (where s.status = 'partly') pt, count(*) filter (where s.status in ('refused','undone')) r from public.delivery_trip_stops s where s.trip_id = t.id) k on true
    where t.company_id = p_company and (t.date between coalesce(p_from, '-infinity') and coalesce(p_to, 'infinity') or t.status = 'out') and coalesce(public.branch_ok(p_company, t.branch_id), false) order by t.date desc, t.no desc limit 500) z), '[]');
end $$;
create or replace function public.my_delivery_trips(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company);
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if me is null then return '[]'; end if;
  return coalesce((select jsonb_agg(public.trip_view(t.id) order by (t.status = 'out') desc, t.date) from public.delivery_trips t where t.company_id = p_company and t.driver_id = me and (t.status = 'out' or (t.status = 'draft' and t.date between public.riyadh_today() and public.riyadh_today() + 7))), '[]');
end $$;

-- closing: every stop has its result (or the dispatcher says the rest was not reached), what came back is received, and for each refused
-- delivery: try again another day (the note goes back to «ready») or cancel its note. The summary stays with the trip.
create or replace function public.trip_close(p_trip uuid, p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare t public.delivery_trips := public.trip_get(p_trip, true); s record; km int := nullif(p->>'km', '')::int; sm jsonb; n int;
begin
  if t.status <> 'out' then raise exception 'الرحلة لم تخرج أو أُقفلت'; end if;
  select count(*) into n from public.delivery_trip_stops where trip_id = t.id and status = 'pending';
  if n > 0 and not coalesce((p->>'undone_ok')::boolean, false) then raise exception 'بقيت % محطات بلا نتيجة: سجّلها أو أكّد أنها لم تُوزّع', n; end if;
  if km is not null and t.start_km is not null and km < t.start_km then raise exception 'عداد العودة أقل من عداد الخروج'; end if;
  if exists(select 1 from public.delivery_trip_stops where trip_id = t.id and status in ('pending','partly','refused')) and not coalesce((p->>'back_ok')::boolean, false) then raise exception 'أكّد استلام البضاعة الراجعة مع المركبة'; end if;
  update public.delivery_trip_stops x set status = 'undone', done_at = now(), back = coalesce((select jsonb_agg(jsonb_build_object('item', l.item_id, 'name', i.name, 'unit', i.unit, 'qty', l.qty) order by l.id) from public.delivery_note_lines l join public.items i on i.id = l.item_id where l.note_id = x.note_id), '[]')
   where x.trip_id = t.id and x.status = 'pending';
  for s in select x.*, d.status dn_status from public.delivery_trip_stops x join public.delivery_notes d on d.id = x.note_id where x.trip_id = t.id and x.live and x.status in ('refused','undone') order by x.seq loop
    update public.delivery_trip_stops set live = false where id = s.id;
    if s.dn_status <> 'void' then
      if s.status = 'refused' and p->'refused'->>s.id::text = 'void' then perform public.delivery_void(s.note_id, 'رفض الاستلام في الرحلة ' || t.no || ': ' || coalesce(s.reason, ''));
      else update public.delivery_notes set dstatus = 'pending', driver_id = null where id = s.note_id; end if;
    end if;
  end loop;
  select jsonb_build_object('stops', count(*), 'delivered', count(*) filter (where x.status = 'delivered'), 'partly', count(*) filter (where x.status = 'partly'), 'refused', count(*) filter (where x.status = 'refused'), 'undone', count(*) filter (where x.status = 'undone'),
      'cod', coalesce(sum(d.cod_collected), 0), 'cod_due', coalesce(sum(d.cod_amount) filter (where x.status in ('delivered','partly')), 0), 'km', km - t.start_km, 'minutes', round(extract(epoch from now() - t.started_at) / 60)::int) into sm
    from public.delivery_trip_stops x join public.delivery_notes d on d.id = x.note_id where x.trip_id = t.id;
  sm := sm || jsonb_build_object('back', coalesce((select jsonb_agg(jsonb_build_object('name', z.name, 'unit', z.unit, 'qty', z.qty) order by z.name) from (select b->>'item' item, max(b->>'name') name, max(b->>'unit') unit, sum((b->>'qty')::numeric) qty from public.delivery_trip_stops x, jsonb_array_elements(x.back) b where x.trip_id = t.id group by 1) z), '[]'));
  update public.delivery_trips set status = 'closed', closed_at = now(), closed_by_name = public.signer_name(t.company_id), end_km = km, close_note = nullif(left(btrim(coalesce(p->>'note', '')), 500), ''), summary = sm where id = t.id;
  if km is not null then update public.vehicles set odometer = greatest(coalesce(odometer, 0), km) where id = t.vehicle_id and company_id = t.company_id; end if;
  return sm;
end $$;

-- every function above is for signed-in people only; each checks its own permission
do $$ declare f text; begin
  foreach f in array array['field_settings_get(uuid)','field_settings_set(uuid, jsonb)','field_plan_save(uuid, uuid, jsonb)','field_visit_set(uuid, uuid, uuid, uuid, date)','field_visit_cancel(uuid, text)','field_seq(uuid, uuid, date, uuid[])','field_point_set(uuid, uuid, numeric, numeric)',
      'field_me(uuid)','field_day(uuid, date)','field_op(uuid, text, text, timestamptz, jsonb)','field_board(uuid, date, date, uuid)','field_plan_get(uuid, uuid)','tech_skill_save(uuid, uuid, text, boolean)','tech_skills_set(uuid, uuid, jsonb)','fj_assign(uuid, jsonb, boolean)','fj_suggest(uuid, timestamptz, int, uuid)','fj_board(uuid, date, date)',
      'trip_item_dims(uuid, uuid, numeric, numeric)','trip_vehicle_cap(uuid, uuid, numeric, numeric)','trip_ready(uuid)','trip_save(uuid, uuid, jsonb)','trip_add(uuid, uuid[], uuid[])','trip_remove(uuid)','trip_order(uuid, uuid[])','trip_start(uuid, jsonb)','trip_cancel(uuid, text)','trip_stop_done(uuid, text, jsonb)','trip_view(uuid)','trips_list(uuid, date, date)','my_delivery_trips(uuid)','trip_close(uuid, jsonb)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon'; execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;
revoke all on function public.trip_note_sync() from public, anon, authenticated;
