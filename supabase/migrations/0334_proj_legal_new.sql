-- 0334: «غير موجودة» list, projects + legal (chunk c22).
-- Projects: the project's own work calendar (days off, extra working days, site shifts); resource booking by skill and role
-- (tentative → confirmed) with an availability search and a capacity plan; open commitments (purchase orders and subcontracts
-- not yet billed) against the budget; budget versions (original, each revision, the change order that moved it); extension-of-time
-- and cost claims with their notices and evidence; technical submittals with the consultant's codes and revisions; inspection
-- and test plans with inspection requests; R&D ideas by stage and research grants with their tranches, reports and conditions.
-- Legal: outside-counsel fee terms and invoice review line by line before payment; the legal knowledge library.
-- Not here: the ethical wall (already built in 0307: `confidential` cases/matters limited to `legal_access`, restrictive policies);
-- PMO requests, stage gates, status reports, baselines and schedule files (another batch, 0326).
-- Every rule of the contract (notice periods, fee rates, grant conditions) is the company's own entry: Waad states no legal period.

-- ================= 0. helpers =================
-- the companies where the caller runs the project office (a set, computed once per query: 0219)
create or replace function public.pl_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m where m.user_id = (select auth.uid()) and coalesce(public.proj_can(m.company_id), false)
$$;
revoke all on function public.pl_cos() from public, anon;
grant execute on function public.pl_cos() to authenticated;
-- the project office or this project's manager
create or replace function public.pl_ok(p_project uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.projects p where p.id = p_project and (coalesce(public.proj_can(p.company_id), false) or coalesce(public.proj_mgr(p.id), false)))
$$;
-- a project open for new entries (not closed, not cancelled) the caller may work on
create or replace function public.pl_open(p_project uuid) returns public.projects language plpgsql stable security definer set search_path = public as $$
declare p public.projects;
begin
  select * into p from public.projects where id = p_project;
  if not found or not public.pl_ok(p.id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p.closed_at is not null or p.status = 'cancelled' then raise exception 'المشروع مغلق أو ملغى'; end if;
  return p;
end $$;
-- the caller may approve what he did not write himself, unless he is the only one who could (owner alone: 0319)
create or replace function public.pl_not_self(p_company uuid, p_by uuid) returns boolean language sql stable security definer set search_path = public as $$
  select p_by is distinct from (select auth.uid()) or coalesce(public.sole_owner_ok(p_company, array['owner','admin','finance','hr']), false)
$$;
revoke all on function public.pl_ok(uuid), public.pl_open(uuid), public.pl_not_self(uuid, uuid) from public, anon, authenticated;

-- ================= 1. the project's work calendar =================
create table if not exists public.project_cal_days (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  day date not null,
  kind text not null check (kind in ('off','work','normal')),   -- normal = back to the project's weekdays (rows are never deleted)
  note text check (note is null or length(note) <= 200),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (project_id, day)
);
create table if not exists public.project_shifts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 80),
  start_time time not null, end_time time not null,
  days int[] not null check (cardinality(days) between 1 and 7 and days <@ '{0,1,2,3,4,5,6}'),
  crew int check (crew is null or crew between 1 and 100000),
  note text check (note is null or length(note) <= 300),
  active boolean not null default true,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists project_cal_days_co on public.project_cal_days(company_id);
create index if not exists project_shifts_project on public.project_shifts(project_id);
create index if not exists project_shifts_co on public.project_shifts(company_id);

create or replace function public.project_cal_set(p_project uuid, p_from date, p_to date, p_kind text, p_note text default null) returns int
language plpgsql security definer set search_path = public as $$
declare p public.projects; n int;
begin
  p := public.pl_open(p_project);
  if p_kind not in ('off','work','normal') then raise exception 'نوع اليوم غير معروف'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 366 then raise exception 'حدد الفترة (سنة على الأكثر)'; end if;
  if length(coalesce(p_note, '')) > 200 then raise exception 'الملاحظة 200 حرف على الأكثر'; end if;
  insert into public.project_cal_days(company_id, project_id, day, kind, note)
  select p.company_id, p.id, d::date, p_kind, nullif(btrim(coalesce(p_note, '')), '') from generate_series(p_from, p_to, interval '1 day') d
  on conflict (project_id, day) do update set kind = excluded.kind, note = excluded.note, created_by = (select auth.uid()), created_at = now();
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function public.project_shift_save(p_project uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare pr public.projects; v uuid := nullif(p->>'id', '')::uuid; ds int[];
begin
  pr := public.pl_open(p_project);
  select coalesce(array_agg(distinct x::int order by x::int), '{}') into ds from jsonb_array_elements_text(coalesce(p->'days', '[]')) x;
  if cardinality(ds) = 0 then raise exception 'اختر أيام الوردية'; end if;
  if nullif(p->>'start_time', '') is null or nullif(p->>'end_time', '') is null then raise exception 'حدد بداية الوردية ونهايتها'; end if;
  if v is null then
    insert into public.project_shifts(company_id, project_id, name, start_time, end_time, days, crew, note)
    values (pr.company_id, pr.id, btrim(coalesce(p->>'name', '')), (p->>'start_time')::time, (p->>'end_time')::time, ds, nullif(p->>'crew', '')::int, nullif(btrim(coalesce(p->>'note', '')), ''))
    returning id into v;
  else
    update public.project_shifts set name = btrim(coalesce(p->>'name', '')), start_time = (p->>'start_time')::time, end_time = (p->>'end_time')::time, days = ds,
      crew = nullif(p->>'crew', '')::int, note = nullif(btrim(coalesce(p->>'note', '')), ''), active = coalesce((p->>'active')::boolean, active)
     where id = v and project_id = pr.id;
    if not found then raise exception 'الوردية غير موجودة'; end if;
  end if;
  return v;
end $$;

-- the calendar the schedule counts with: the project's weekdays, the company-wide holidays and the project's own days off,
-- less the extra working days set on the project (a holiday worked on site counts as a working day)
create or replace function public.project_cal(p_project uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p public.projects; t date := least(p_to, p_from + 3660);
begin
  select * into p from public.projects where id = p_project;
  if not found or not public.pl_ok(p.id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('days', coalesce(to_jsonb(p.work_days), '[]'::jsonb),
    'off', coalesce((select jsonb_agg(d order by d) from (
        select h.day d from public.holidays h where h.company_id = p.company_id and h.day between p_from and t and cardinality(coalesce(h.branch_ids, '{}')) = 0
          and not exists(select 1 from public.project_cal_days c where c.project_id = p.id and c.day = h.day and c.kind in ('work','normal'))
        union select c.day from public.project_cal_days c where c.project_id = p.id and c.kind = 'off' and c.day between p_from and t) z), '[]'),
    'on', coalesce((select jsonb_agg(c.day order by c.day) from public.project_cal_days c where c.project_id = p.id and c.kind = 'work' and c.day between p_from and t), '[]'),
    'marks', coalesce((select jsonb_agg(jsonb_build_object('day', c.day, 'kind', c.kind, 'note', c.note) order by c.day) from public.project_cal_days c
        where c.project_id = p.id and c.kind <> 'normal' and c.day between p_from and t), '[]'),
    'holidays', coalesce((select jsonb_agg(jsonb_build_object('day', h.day, 'name', h.name) order by h.day) from public.holidays h
        where h.company_id = p.company_id and h.day between p_from and t and cardinality(coalesce(h.branch_ids, '{}')) = 0), '[]'),
    'shifts', coalesce((select jsonb_agg(to_jsonb(s) - 'company_id' order by s.start_time) from public.project_shifts s where s.project_id = p.id), '[]'));
end $$;

alter table public.project_cal_days enable row level security;
alter table public.project_shifts enable row level security;
drop policy if exists project_cal_days_r on public.project_cal_days;
create policy project_cal_days_r on public.project_cal_days for select using (project_id in (select p.id from public.projects p));
drop policy if exists project_shifts_r on public.project_shifts;
create policy project_shifts_r on public.project_shifts for select using (project_id in (select p.id from public.projects p));

-- ================= 2. resource booking by skill and role, capacity =================
create table if not exists public.resource_bookings (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  employee_id uuid references public.employees(id) on delete set null,   -- empty = a need by role/skill the resource office fills
  role text check (role is null or length(role) <= 80),
  competency_id uuid references public.competencies(id) on delete set null,
  min_level int check (min_level is null or min_level between 1 and 5),
  from_date date not null, to_date date not null,
  pct int not null default 100 check (pct between 1 and 100),
  status text not null default 'tentative' check (status in ('tentative','confirmed','cancelled')),
  note text check (note is null or length(note) <= 300),
  requested_by uuid default auth.uid(), requested_name text,
  decided_by uuid, decided_name text, decided_at timestamptz, decision_note text check (decision_note is null or length(decision_note) <= 300),
  created_at timestamptz not null default now(),
  check (to_date >= from_date and to_date - from_date <= 1095),
  check (employee_id is not null or role is not null or competency_id is not null)
);
create index if not exists resource_bookings_co on public.resource_bookings(company_id, from_date);
create index if not exists resource_bookings_project on public.resource_bookings(project_id);
create index if not exists resource_bookings_emp on public.resource_bookings(employee_id);
create index if not exists resource_bookings_comp on public.resource_bookings(competency_id);

-- an employee the caller may book: same company, in the caller's branches when he is limited to some
create or replace function public.pl_emp_ok(p_company uuid, p_emp uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.employees e where e.id = p_emp and e.company_id = p_company and (e.end_date is null or e.end_date >= public.riyadh_today())
    and (p_company in (select public.unscoped_cos()) or e.id in (select public.scoped_emp_ids())))
$$;
revoke all on function public.pl_emp_ok(uuid, uuid) from public, anon, authenticated;

-- the highest confirmed load of an employee on any day of a period, other bookings and the project teams' allocations counted
create or replace function public.pl_load(p_emp uuid, p_from date, p_to date, p_skip uuid) returns int language sql stable security definer set search_path = public as $$
  -- the load is a sum of intervals, so its highest point is on the first day or on a day where something starts or ends
  with bk as (select b.project_id, b.from_date, b.to_date, b.pct from public.resource_bookings b
               where b.employee_id = p_emp and b.status = 'confirmed' and b.id is distinct from p_skip and b.from_date <= p_to and b.to_date >= p_from),
       tm as (select m.project_id, coalesce(p.start_date, '-infinity'::date) s, coalesce(p.due_date, 'infinity'::date) e, m.alloc from public.project_members m
               join public.projects p on p.id = m.project_id and p.status = 'active'
              where m.employee_id = p_emp and m.alloc is not null and coalesce(p.start_date, '-infinity'::date) <= p_to and coalesce(p.due_date, 'infinity'::date) >= p_from),
       ds as (select p_from d union select from_date from bk where from_date > p_from union select to_date + 1 from bk where to_date < p_to
              union select s from tm where s > p_from and s <= p_to)
  select coalesce(max(coalesce((select sum(pct) from bk where ds.d between bk.from_date and bk.to_date), 0)
    + coalesce((select sum(alloc) from tm where ds.d between tm.s and tm.e and not exists(select 1 from bk where bk.project_id = tm.project_id and ds.d between bk.from_date and bk.to_date)), 0)), 0)::int
    from ds
$$;
revoke all on function public.pl_load(uuid, date, date, uuid) from public, anon, authenticated;

create or replace function public.booking_save(p_project uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare pr public.projects; v uuid := nullif(p->>'id', '')::uuid; b public.resource_bookings; e uuid := nullif(p->>'employee_id', '')::uuid;
        cp uuid := nullif(p->>'competency_id', '')::uuid; f date := nullif(p->>'from_date', '')::date; t date := nullif(p->>'to_date', '')::date;
begin
  pr := public.pl_open(p_project);
  if f is null or t is null or t < f then raise exception 'حدد الفترة (النهاية بعد البداية)'; end if;
  if t - f > 1095 then raise exception 'الحجز ثلاث سنوات على الأكثر'; end if;
  if e is not null and not public.pl_emp_ok(pr.company_id, e) then raise exception 'الموظف لا يخص المنشأة أو خارج فروعك'; end if;
  if cp is not null and not exists(select 1 from public.competencies where id = cp and company_id = pr.company_id) then raise exception 'المهارة لا تخص المنشأة'; end if;
  if e is null and cp is null and length(btrim(coalesce(p->>'role', ''))) < 2 then raise exception 'حدد الموظف أو الدور أو المهارة'; end if;
  if v is null then
    insert into public.resource_bookings(company_id, project_id, employee_id, role, competency_id, min_level, from_date, to_date, pct, note, requested_name)
    values (pr.company_id, pr.id, e, nullif(btrim(coalesce(p->>'role', '')), ''), cp, nullif(p->>'min_level', '')::int, f, t, coalesce(nullif(p->>'pct', '')::int, 100),
            nullif(btrim(coalesce(p->>'note', '')), ''), public.ptw_who(pr.company_id))
    returning id into v;
  else
    select * into b from public.resource_bookings where id = v and project_id = pr.id for update;
    if not found then raise exception 'الحجز غير موجود'; end if;
    if b.status <> 'tentative' then raise exception 'يُعدَّل الحجز وهو مبدئي فقط'; end if;
    update public.resource_bookings set employee_id = e, role = nullif(btrim(coalesce(p->>'role', '')), ''), competency_id = cp, min_level = nullif(p->>'min_level', '')::int,
      from_date = f, to_date = t, pct = coalesce(nullif(p->>'pct', '')::int, 100), note = nullif(btrim(coalesce(p->>'note', '')), '')
     where id = b.id and company_id = b.company_id;
  end if;
  return v;
end $$;

-- confirm (resource office, not the one who asked unless he is the only one) or cancel (the project side or the office)
create or replace function public.booking_act(p_id uuid, p_act text, p_note text default null) returns text
language plpgsql security definer set search_path = public as $$
declare b public.resource_bookings; ld int;
begin
  select * into b from public.resource_bookings where id = p_id for update;
  if not found or not public.pl_ok(b.project_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if b.status <> 'tentative' and not (p_act = 'cancel' and b.status = 'confirmed') then raise exception 'لا يمكن هذا الإجراء في حالة الحجز الحالية'; end if;
  if p_act = 'confirm' then
    if not coalesce(public.proj_can(b.company_id), false) then raise exception 'يثبّت الحجز مكتب المشاريع' using errcode = '42501'; end if;
    if not public.pl_not_self(b.company_id, b.requested_by) then raise exception 'لا يثبّت طالب الحجز حجزه'; end if;
    if b.employee_id is null then raise exception 'اختر الموظف قبل التثبيت'; end if;
    if not public.pl_emp_ok(b.company_id, b.employee_id) then raise exception 'الموظف خارج فروعك أو انتهت خدمته'; end if;
    ld := public.pl_load(b.employee_id, b.from_date, b.to_date, b.id);
    if ld + b.pct > 100 then raise exception 'يتجاوز الموظف 100%% في بعض أيام الفترة (المحجوز له %%%)', ld; end if;
    update public.resource_bookings set status = 'confirmed', decided_by = (select auth.uid()), decided_name = public.ptw_who(b.company_id), decided_at = now(),
      decision_note = left(nullif(btrim(coalesce(p_note, '')), ''), 300) where id = b.id and company_id = b.company_id;
    return 'confirmed';
  elsif p_act = 'cancel' then
    update public.resource_bookings set status = 'cancelled', decided_by = (select auth.uid()), decided_name = public.ptw_who(b.company_id), decided_at = now(),
      decision_note = left(nullif(btrim(coalesce(p_note, '')), ''), 300) where id = b.id and company_id = b.company_id;
    return 'cancelled';
  end if;
  raise exception 'إجراء غير معروف';
end $$;

-- who has the skill and is free in a period: level, confirmed load (bookings + team allocations), tentative bookings, approved leave days
create or replace function public.resource_find(p_company uuid, p jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare f date := nullif(p->>'from', '')::date; t date := nullif(p->>'to', '')::date; cp uuid := nullif(p->>'competency_id', '')::uuid;
        lv int := coalesce(nullif(p->>'min_level', '')::int, 1); need int := coalesce(nullif(p->>'pct', '')::int, 100); q text := btrim(coalesce(p->>'q', ''));
begin
  if not coalesce(public.proj_can(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if f is null or t is null or t < f or t - f > 366 then raise exception 'حدد الفترة (سنة على الأكثر)'; end if;
  return coalesce((select jsonb_agg(x order by (x->>'free')::int desc, x->>'name') from (
    select jsonb_build_object('id', e.id, 'no', e.emp_no, 'name', e.full_name, 'title', e.job_title,
        'level', (select ec.level from public.employee_competencies ec where ec.employee_id = e.id and ec.competency_id = cp),
        'load', ld.v, 'free', greatest(0, 100 - ld.v),
        'tentative', coalesce((select sum(b.pct) from public.resource_bookings b where b.employee_id = e.id and b.status = 'tentative' and b.from_date <= t and b.to_date >= f), 0),
        'leave_days', coalesce((select sum(least(coalesce(r.to_date, r.from_date), t) - greatest(r.from_date, f) + 1) from public.requests r where r.employee_id = e.id and r.kind = 'leave'
            and r.status in ('approved','pending') and r.from_date <= t and coalesce(r.to_date, r.from_date) >= f), 0),
        'fits', ld.v + need <= 100) x
      from public.employees e cross join lateral (select public.pl_load(e.id, f, t, null) v) ld
     where e.company_id = p_company and e.hire_date <= t and (e.end_date is null or e.end_date >= f)
       and (p_company in (select public.unscoped_cos()) or e.id in (select public.scoped_emp_ids()))
       and (cp is null or exists(select 1 from public.employee_competencies ec where ec.employee_id = e.id and ec.competency_id = cp and ec.level >= lv))
       and (q = '' or e.full_name ilike '%' || q || '%' or coalesce(e.job_title, '') ilike '%' || q || '%')
     limit 300) z), '[]');
end $$;

-- capacity per week: demand (bookings, by skill or role) against the people who have that skill, for the weeks ahead
create or replace function public.resource_capacity(p_company uuid, p_from date, p_weeks int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare w0 date := date_trunc('week', coalesce(p_from, public.riyadh_today()))::date; n int := least(greatest(coalesce(p_weeks, 8), 1), 26);
begin
  if not coalesce(public.proj_can(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('weeks', (select jsonb_agg((w0 + 7 * g)::text order by g) from generate_series(0, n - 1) g),
    'rows', coalesce((select jsonb_agg(r order by r->>'name') from (
      select jsonb_build_object('key', k.key, 'name', k.name,
          'supply', case when k.cid is null then null else (select count(*) from public.employee_competencies ec join public.employees e on e.id = ec.employee_id
              where ec.competency_id = k.cid and (e.end_date is null or e.end_date >= w0) and (p_company in (select public.unscoped_cos()) or e.id in (select public.scoped_emp_ids()))) end,
          'cells', (select jsonb_agg(jsonb_build_object(
              'confirmed', round(coalesce((select sum(b.pct) from public.resource_bookings b where b.company_id = p_company and b.status = 'confirmed' and coalesce(b.competency_id::text, 'r:' || lower(btrim(b.role))) = k.key
                  and b.from_date <= w0 + 7 * g + 6 and b.to_date >= w0 + 7 * g and (b.employee_id is null or p_company in (select public.unscoped_cos()) or b.employee_id in (select public.scoped_emp_ids()))), 0) / 100.0, 2),
              'tentative', round(coalesce((select sum(b.pct) from public.resource_bookings b where b.company_id = p_company and b.status = 'tentative' and coalesce(b.competency_id::text, 'r:' || lower(btrim(b.role))) = k.key
                  and b.from_date <= w0 + 7 * g + 6 and b.to_date >= w0 + 7 * g and (b.employee_id is null or p_company in (select public.unscoped_cos()) or b.employee_id in (select public.scoped_emp_ids()))), 0) / 100.0, 2)) order by g)
            from generate_series(0, n - 1) g)) r
        from (select distinct coalesce(b.competency_id::text, 'r:' || lower(btrim(b.role))) key, b.competency_id cid,
                coalesce((select c.name from public.competencies c where c.id = b.competency_id), btrim(b.role)) name
                from public.resource_bookings b where b.company_id = p_company and b.status <> 'cancelled' and (b.competency_id is not null or b.role is not null)
                 and b.to_date >= w0 and b.from_date <= w0 + 7 * n) k) z), '[]'));
end $$;

alter table public.resource_bookings enable row level security;
drop policy if exists resource_bookings_r on public.resource_bookings;
create policy resource_bookings_r on public.resource_bookings for select using (project_id in (select p.id from public.projects p) or employee_id in (select public.my_emp_ids()));

-- ================= 3. open commitments against the budget =================
-- open purchase orders charged to the project's cost centre (ordered, not yet billed, before VAT) and the subcontracts' value
-- not yet certified; pending-approval orders are shown apart and not counted
create or replace function public.project_commitments(p_project uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p public.projects; bv jsonb;
begin
  select * into p from public.projects where id = p_project;
  if not found or not public.pl_ok(p.id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  bv := public.project_budget_vs(p.id);
  return (with po as (
      select o.id, o.no, o.date, o.appr, (select name from public.parties where id = o.party_id) party,
             case when l.item_id is not null then 'material' else public.proj_cost_type(p.company_id, l.account_code) end ty,
             round((l.qty - l.billed) * l.unit_price, 2) amt
        from public.purchase_orders o join public.purchase_order_lines l on l.order_id = o.id
       where o.company_id = p.company_id and p.cost_center_id is not null and o.cost_center_id = p.cost_center_id and o.status = 'open' and l.billed < l.qty),
    sc as (
      select s.id, s.no, (select name from public.parties where id = s.party_id) party, s.value,
             coalesce((select max(c.work_to_date) from public.subcontract_claims c where c.subcontract_id = s.id and c.status = 'approved'), 0) cert
        from public.subcontracts s where s.project_id = p.id and s.status = 'active'),
    com as (select ty, sum(amt) amt from po where coalesce(appr, 'approved') = 'approved' group by ty
            union all select 'subcontract', sum(greatest(value - cert, 0)) from sc having count(*) > 0),
    tys as (select x->>'type' ty, (x->>'budget')::numeric bud, (x->>'actual')::numeric act from jsonb_array_elements(bv->'types') x),
    alltys as (select ty from tys union select ty from com)
    select jsonb_build_object('budget', coalesce(nullif((bv->>'budget')::numeric, 0), p.cost_budget, 0), 'actual', (bv->>'actual')::numeric,
      'committed', coalesce((select sum(amt) from com), 0),
      'pending', coalesce((select sum(amt) from po where appr = 'pending'), 0),
      'types', coalesce((select jsonb_agg(jsonb_build_object('type', a.ty, 'budget', coalesce(t.bud, 0), 'actual', coalesce(t.act, 0),
          'committed', coalesce((select sum(amt) from com where com.ty = a.ty), 0)) order by a.ty) from alltys a left join tys t on t.ty = a.ty), '[]'),
      'orders', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'no', no, 'date', date, 'party', party, 'pending', coalesce(appr = 'pending', false), 'amount', amt) order by date, no)
          from (select id, no, date, party, appr, sum(amt) amt from po group by 1, 2, 3, 4, 5) z), '[]'),
      'subs', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'no', no, 'party', party, 'value', value, 'certified', cert, 'open', greatest(value - cert, 0)) order by no) from sc), '[]')));
end $$;

-- ================= 4. budget versions =================
create table if not exists public.project_budget_versions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  version int not null check (version >= 1),
  kind text not null check (kind in ('original','revised')),
  total numeric(14,2),
  lines jsonb not null default '[]' check (jsonb_typeof(lines) = 'array'),
  reason text check (reason is null or length(reason) <= 500),
  co_id uuid references public.project_change_orders(id) on delete set null,
  made_by uuid default auth.uid(), made_name text,
  created_at timestamptz not null default now(),
  unique (project_id, version)
);
create index if not exists project_budget_versions_co on public.project_budget_versions(company_id);
create index if not exists project_budget_versions_co_id on public.project_budget_versions(co_id);

create or replace function public.pbv_keep(p_project uuid, p_reason text, p_co uuid) returns int language plpgsql security definer set search_path = public as $$
declare p public.projects; v int;
begin
  select * into p from public.projects where id = p_project;
  perform pg_advisory_xact_lock(hashtext('pbv:' || p_project::text));
  select coalesce(max(version), 0) + 1 into v from public.project_budget_versions where project_id = p.id;
  insert into public.project_budget_versions(company_id, project_id, version, kind, total, lines, reason, co_id, made_name)
  values (p.company_id, p.id, v, case when v = 1 then 'original' else 'revised' end, p.cost_budget,
    coalesce((select jsonb_agg(jsonb_build_object('type', l.cost_type, 'name', l.name, 'amount', l.amount) order by l.sort) from public.project_budget_lines l where l.project_id = p.id), '[]'),
    left(nullif(btrim(coalesce(p_reason, '')), ''), 500), p_co, case when (select auth.uid()) is null then null else public.ptw_who(p.company_id) end);
  return v;
end $$;
-- every change of the cost budget keeps a version (the edit form, a change order, a budget set without reason)
create or replace function public.pbv_trg() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if coalesce(current_setting('waad.pbv', true), '') = new.id::text then return null; end if;
  if (tg_op = 'INSERT' and new.cost_budget is not null) or (tg_op = 'UPDATE' and new.cost_budget is distinct from old.cost_budget) then
    perform public.pbv_keep(new.id, case when tg_op = 'UPDATE' and exists(select 1 from public.project_versions v where v.project_id = new.id and v.at = now() and v.co_id is not null)
        then 'أمر تغيير' end,
      (select v.co_id from public.project_versions v where v.project_id = new.id and v.at = now() and v.co_id is not null order by v.id desc limit 1));
  end if;
  return null;
end $$;
drop trigger if exists zz_pbv on public.projects;
create trigger zz_pbv after insert or update of cost_budget on public.projects for each row execute function public.pbv_trg();

-- a revision of the budget lines with its reason (required once there is a version)
create or replace function public.project_budget_revise(p_project uuid, p_lines jsonb, p_reason text, p_map jsonb default null) returns int
language plpgsql security definer set search_path = public as $$
declare v int;
begin
  if not public.pl_ok(p_project) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if exists(select 1 from public.project_budget_versions where project_id = p_project) and length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'اكتب سبب تعديل الموازنة'; end if;
  perform set_config('waad.pbv', p_project::text, true);
  perform public.project_budget_set(p_project, p_lines, p_map);
  perform set_config('waad.pbv', '', true);
  v := public.pbv_keep(p_project, coalesce(nullif(btrim(coalesce(p_reason, '')), ''), 'الموازنة الأصلية'), null);
  return v;
end $$;

-- what is there today becomes version 1 (said so on it)
insert into public.project_budget_versions(company_id, project_id, version, kind, total, lines, reason, made_name)
select p.company_id, p.id, 1, 'original', p.cost_budget,
  coalesce((select jsonb_agg(jsonb_build_object('type', l.cost_type, 'name', l.name, 'amount', l.amount) order by l.sort) from public.project_budget_lines l where l.project_id = p.id), '[]'),
  'الموازنة القائمة عند تفعيل نسخ الموازنة', null
  from public.projects p where (p.cost_budget is not null or exists(select 1 from public.project_budget_lines l where l.project_id = p.id))
   and not exists(select 1 from public.project_budget_versions v where v.project_id = p.id);

alter table public.project_budget_versions enable row level security;
drop policy if exists project_budget_versions_r on public.project_budget_versions;
create policy project_budget_versions_r on public.project_budget_versions for select using (project_id in (select p.id from public.projects p));

-- ================= 5. extension-of-time and cost claims =================
create table if not exists public.project_eot_claims (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  no text not null,
  title text not null check (length(btrim(title)) between 3 and 200),
  kind text not null default 'time' check (kind in ('time','cost','both')),
  cause text not null default 'other' check (cause in ('client','consultant','design_change','late_access','late_payment','late_approval','force_majeure','authority','other')),
  basis text check (basis is null or length(basis) <= 300),            -- the contract clause as the company reads it
  description text check (description is null or length(description) <= 4000),
  event_from date not null, event_to date,
  aware_on date not null,                                              -- when the company became aware of the event
  notice_days int check (notice_days is null or notice_days between 1 and 365),   -- the contract's notice period, entered by the company
  notice_on date, submitted_on date,
  days_claimed int not null default 0 check (days_claimed between 0 and 3650),
  amount_claimed numeric(14,2) not null default 0 check (amount_claimed >= 0),
  status text not null default 'draft' check (status in ('draft','notified','submitted','approved','partial','rejected','withdrawn')),
  days_granted int check (days_granted is null or days_granted >= 0), amount_granted numeric(14,2) check (amount_granted is null or amount_granted >= 0),
  decided_on date, decision_ref text check (decision_ref is null or length(decision_ref) <= 120), decision_note text check (decision_note is null or length(decision_note) <= 2000),
  recorded_by uuid, recorded_name text,
  co_id uuid references public.project_change_orders(id) on delete set null,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  check (event_to is null or event_to >= event_from),
  unique (company_id, no)
);
create table if not exists public.project_eot_events (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  claim_id uuid not null references public.project_eot_claims(id) on delete cascade,
  at date not null,
  kind text not null check (kind in ('notice','letter','response','evidence','meeting','note')),
  note text not null check (length(btrim(note)) between 2 and 2000),
  doc_id uuid references public.project_docs(id) on delete set null,
  by_name text, created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists project_eot_claims_project on public.project_eot_claims(project_id);
create index if not exists project_eot_claims_co_id on public.project_eot_claims(co_id);
create index if not exists project_eot_events_claim on public.project_eot_events(claim_id);
create index if not exists project_eot_events_co on public.project_eot_events(company_id);
create index if not exists project_eot_events_doc on public.project_eot_events(doc_id);

create or replace function public.eot_save(p_project uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare pr public.projects; v uuid := nullif(p->>'id', '')::uuid; c public.project_eot_claims;
begin
  pr := public.pl_open(p_project);
  if nullif(p->>'event_from', '') is null or nullif(p->>'aware_on', '') is null then raise exception 'حدد تاريخ الحدث وتاريخ العلم به'; end if;
  if (p->>'aware_on')::date < (p->>'event_from')::date then raise exception 'تاريخ العلم بالحدث لا يسبق بدايته'; end if;
  if v is null then
    insert into public.project_eot_claims(company_id, project_id, no, title, kind, cause, basis, description, event_from, event_to, aware_on, notice_days, days_claimed, amount_claimed)
    values (pr.company_id, pr.id, public.next_doc_no(pr.company_id, 'EOT'), btrim(coalesce(p->>'title', '')), coalesce(nullif(p->>'kind', ''), 'time'), coalesce(nullif(p->>'cause', ''), 'other'),
      nullif(btrim(coalesce(p->>'basis', '')), ''), nullif(btrim(coalesce(p->>'description', '')), ''), (p->>'event_from')::date, nullif(p->>'event_to', '')::date, (p->>'aware_on')::date,
      nullif(p->>'notice_days', '')::int, coalesce(nullif(p->>'days_claimed', '')::int, 0), coalesce(nullif(p->>'amount_claimed', '')::numeric, 0))
    returning id into v;
  else
    select * into c from public.project_eot_claims where id = v and project_id = pr.id for update;
    if not found then raise exception 'المطالبة غير موجودة'; end if;
    if c.status not in ('draft','notified') then raise exception 'لا تُعدَّل المطالبة بعد تقديمها'; end if;
    update public.project_eot_claims set title = btrim(coalesce(p->>'title', '')), kind = coalesce(nullif(p->>'kind', ''), kind), cause = coalesce(nullif(p->>'cause', ''), cause),
      basis = nullif(btrim(coalesce(p->>'basis', '')), ''), description = nullif(btrim(coalesce(p->>'description', '')), ''), event_from = (p->>'event_from')::date,
      event_to = nullif(p->>'event_to', '')::date, aware_on = (p->>'aware_on')::date, notice_days = nullif(p->>'notice_days', '')::int,
      days_claimed = coalesce(nullif(p->>'days_claimed', '')::int, 0), amount_claimed = coalesce(nullif(p->>'amount_claimed', '')::numeric, 0)
     where id = c.id and company_id = c.company_id;
  end if;
  return v;
end $$;

create or replace function public.eot_event_add(p_claim uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare c public.project_eot_claims; v uuid; d uuid := nullif(p->>'doc_id', '')::uuid;
begin
  select * into c from public.project_eot_claims where id = p_claim;
  if not found or not public.pl_ok(c.project_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if d is not null and not exists(select 1 from public.project_docs where id = d and project_id = c.project_id) then raise exception 'المستند لا يخص المشروع'; end if;
  insert into public.project_eot_events(company_id, claim_id, at, kind, note, doc_id, by_name)
  values (c.company_id, c.id, coalesce(nullif(p->>'at', '')::date, public.riyadh_today()), coalesce(nullif(p->>'kind', ''), 'note'), btrim(coalesce(p->>'note', '')), d, public.ptw_who(c.company_id))
  returning id into v;
  return v;
end $$;

-- notify → submit → the client's decision as received (approved / partial / rejected), or withdraw; an approved extension becomes a draft change order
create or replace function public.eot_act(p_id uuid, p_act text, p jsonb default '{}') returns text
language plpgsql security definer set search_path = public as $$
declare c public.project_eot_claims; dg int; ag numeric; st text; co uuid;
begin
  select * into c from public.project_eot_claims where id = p_id for update;
  if not found or not public.pl_ok(c.project_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_act = 'notify' then
    if c.status <> 'draft' then raise exception 'أُرسل الإشعار من قبل'; end if;
    update public.project_eot_claims set status = 'notified', notice_on = coalesce(nullif(p->>'on', '')::date, public.riyadh_today()) where id = c.id and company_id = c.company_id;
    insert into public.project_eot_events(company_id, claim_id, at, kind, note, by_name) values (c.company_id, c.id, coalesce(nullif(p->>'on', '')::date, public.riyadh_today()), 'notice',
      coalesce(nullif(btrim(coalesce(p->>'note', '')), ''), 'إشعار بالحدث'), public.ptw_who(c.company_id));
    return 'notified';
  elsif p_act = 'submit' then
    if c.status not in ('draft','notified') then raise exception 'قُدمت المطالبة من قبل'; end if;
    if c.days_claimed = 0 and c.amount_claimed = 0 then raise exception 'أدخل الأيام أو المبلغ المطالب به'; end if;
    update public.project_eot_claims set status = 'submitted', submitted_on = coalesce(nullif(p->>'on', '')::date, public.riyadh_today()), notice_on = coalesce(notice_on, nullif(p->>'on', '')::date, public.riyadh_today())
     where id = c.id and company_id = c.company_id;
    return 'submitted';
  elsif p_act = 'decide' then
    if c.status <> 'submitted' then raise exception 'يُسجَّل القرار على مطالبة مقدمة'; end if;
    dg := coalesce(nullif(p->>'days', '')::int, 0); ag := coalesce(nullif(p->>'amount', '')::numeric, 0);
    if dg < 0 or ag < 0 or dg > c.days_claimed or ag > c.amount_claimed then raise exception 'الممنوح لا يتجاوز المطالب به'; end if;
    st := case when dg = 0 and ag = 0 then 'rejected' when dg = c.days_claimed and ag = c.amount_claimed then 'approved' else 'partial' end;
    update public.project_eot_claims set status = st, days_granted = dg, amount_granted = ag, decided_on = coalesce(nullif(p->>'on', '')::date, public.riyadh_today()),
      decision_ref = left(nullif(btrim(coalesce(p->>'ref', '')), ''), 120), decision_note = left(nullif(btrim(coalesce(p->>'note', '')), ''), 2000),
      recorded_by = (select auth.uid()), recorded_name = public.ptw_who(c.company_id) where id = c.id and company_id = c.company_id;
    return st;
  elsif p_act = 'withdraw' then
    if c.status in ('approved','partial','rejected','withdrawn') then raise exception 'لا تُسحب مطالبة بُت فيها'; end if;
    update public.project_eot_claims set status = 'withdrawn', decision_note = left(nullif(btrim(coalesce(p->>'note', '')), ''), 2000) where id = c.id and company_id = c.company_id;
    return 'withdrawn';
  elsif p_act = 'to_co' then
    if c.status not in ('approved','partial') then raise exception 'يُنشأ أمر التغيير من مطالبة مقبولة'; end if;
    if c.co_id is not null then raise exception 'أُنشئ أمر التغيير من قبل'; end if;
    perform public.pl_open(c.project_id);
    insert into public.project_change_orders(company_id, project_id, no, date, title, reason, value_delta, days_delta, cost_delta, items)
    values (c.company_id, c.project_id, public.next_doc_no(c.company_id, 'CO'), public.riyadh_today(), left(c.title, 200), left('من المطالبة ' || c.no || coalesce(' · ' || c.decision_ref, ''), 1000),
      coalesce(c.amount_granted, 0), coalesce(c.days_granted, 0), 0, '[]') returning id into co;
    update public.project_eot_claims set co_id = co where id = c.id and company_id = c.company_id;
    return co::text;
  end if;
  raise exception 'إجراء غير معروف';
end $$;

alter table public.project_eot_claims enable row level security;
alter table public.project_eot_events enable row level security;
drop policy if exists project_eot_claims_r on public.project_eot_claims;
create policy project_eot_claims_r on public.project_eot_claims for select using (project_id in (select p.id from public.projects p));
drop policy if exists project_eot_events_r on public.project_eot_events;
create policy project_eot_events_r on public.project_eot_events for select using (claim_id in (select c.id from public.project_eot_claims c));

-- ================= 6. technical submittals (shop drawings, materials, method statements) =================
create table if not exists public.project_submittals (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  no text not null, rev int not null default 0 check (rev between 0 and 99),
  prev_id uuid references public.project_submittals(id) on delete set null,
  kind text not null default 'shop_drawing' check (kind in ('shop_drawing','material','method','sample','calc','other')),
  title text not null check (length(btrim(title)) between 3 and 200),
  spec_ref text check (spec_ref is null or length(spec_ref) <= 120),
  discipline text check (discipline is null or length(discipline) <= 80),
  consultant text check (consultant is null or length(consultant) <= 150),
  doc_id uuid references public.project_docs(id) on delete set null,
  status text not null default 'draft' check (status in ('draft','submitted','approved','approved_noted','revise','rejected','superseded')),
  submitted_on date, due_on date, replied_on date,
  reply_by text check (reply_by is null or length(reply_by) <= 150), reply_note text check (reply_note is null or length(reply_note) <= 2000),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, no, rev)
);
create index if not exists project_submittals_project on public.project_submittals(project_id);
create index if not exists project_submittals_prev on public.project_submittals(prev_id);
create index if not exists project_submittals_doc on public.project_submittals(doc_id);

create or replace function public.submittal_save(p_project uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare pr public.projects; v uuid := nullif(p->>'id', '')::uuid; s public.project_submittals; d uuid := nullif(p->>'doc_id', '')::uuid;
begin
  pr := public.pl_open(p_project);
  if d is not null and not exists(select 1 from public.project_docs where id = d and project_id = pr.id) then raise exception 'المستند لا يخص المشروع'; end if;
  if v is null then
    insert into public.project_submittals(company_id, project_id, no, kind, title, spec_ref, discipline, consultant, doc_id)
    values (pr.company_id, pr.id, public.next_doc_no(pr.company_id, 'SUB'), coalesce(nullif(p->>'kind', ''), 'shop_drawing'), btrim(coalesce(p->>'title', '')),
      nullif(btrim(coalesce(p->>'spec_ref', '')), ''), nullif(btrim(coalesce(p->>'discipline', '')), ''), nullif(btrim(coalesce(p->>'consultant', '')), ''), d)
    returning id into v;
  else
    select * into s from public.project_submittals where id = v and project_id = pr.id for update;
    if not found then raise exception 'الاعتماد غير موجود'; end if;
    if s.status <> 'draft' then raise exception 'يُعدَّل الاعتماد وهو مسودة فقط'; end if;
    update public.project_submittals set kind = coalesce(nullif(p->>'kind', ''), kind), title = btrim(coalesce(p->>'title', '')), spec_ref = nullif(btrim(coalesce(p->>'spec_ref', '')), ''),
      discipline = nullif(btrim(coalesce(p->>'discipline', '')), ''), consultant = nullif(btrim(coalesce(p->>'consultant', '')), ''), doc_id = d where id = s.id and company_id = s.company_id;
  end if;
  return v;
end $$;

-- submit to the consultant (with the reply date the contract gives), record his code, or resubmit as the next revision
create or replace function public.submittal_act(p_id uuid, p_act text, p jsonb default '{}') returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.project_submittals; v uuid; d uuid := nullif(p->>'doc_id', '')::uuid;
begin
  select * into s from public.project_submittals where id = p_id for update;
  if not found or not public.pl_ok(s.project_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_act = 'submit' then
    if s.status <> 'draft' then raise exception 'قُدم الاعتماد من قبل'; end if;
    update public.project_submittals set status = 'submitted', submitted_on = coalesce(nullif(p->>'on', '')::date, public.riyadh_today()), due_on = nullif(p->>'due_on', '')::date
     where id = s.id and company_id = s.company_id;
    return s.id;
  elsif p_act = 'reply' then
    if s.status <> 'submitted' then raise exception 'يُسجَّل الرد على اعتماد مقدم'; end if;
    if coalesce(p->>'code', '') not in ('approved','approved_noted','revise','rejected') then raise exception 'اختر رد الاستشاري'; end if;
    if p->>'code' in ('approved_noted','revise','rejected') and length(btrim(coalesce(p->>'note', ''))) < 3 then raise exception 'اكتب ملاحظات الاستشاري'; end if;
    update public.project_submittals set status = p->>'code', replied_on = coalesce(nullif(p->>'on', '')::date, public.riyadh_today()),
      reply_by = left(nullif(btrim(coalesce(p->>'by', '')), ''), 150), reply_note = left(nullif(btrim(coalesce(p->>'note', '')), ''), 2000) where id = s.id and company_id = s.company_id;
    return s.id;
  elsif p_act = 'resubmit' then
    if s.status not in ('approved_noted','revise','rejected') then raise exception 'يُعاد تقديم ما رُد بملاحظات أو للتعديل أو رُفض'; end if;
    perform public.pl_open(s.project_id);
    if d is not null and not exists(select 1 from public.project_docs where id = d and project_id = s.project_id) then raise exception 'المستند لا يخص المشروع'; end if;
    update public.project_submittals set status = 'superseded' where id = s.id and company_id = s.company_id;
    insert into public.project_submittals(company_id, project_id, no, rev, prev_id, kind, title, spec_ref, discipline, consultant, doc_id)
    values (s.company_id, s.project_id, s.no, s.rev + 1, s.id, s.kind, s.title, s.spec_ref, s.discipline, s.consultant, coalesce(d, s.doc_id)) returning id into v;
    return v;
  end if;
  raise exception 'إجراء غير معروف';
end $$;

alter table public.project_submittals enable row level security;
drop policy if exists project_submittals_r on public.project_submittals;
create policy project_submittals_r on public.project_submittals for select using (project_id in (select p.id from public.projects p));

-- ================= 7. inspection and test plans, inspection requests =================
create table if not exists public.project_itps (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  title text not null check (length(btrim(title)) between 3 and 200),
  activity text check (activity is null or length(activity) <= 200),
  points jsonb not null default '[]' check (jsonb_typeof(points) = 'array'),   -- [{check, point: hold|witness|review, by, criteria}]
  status text not null default 'draft' check (status in ('draft','approved','retired')),
  approved_by uuid, approved_name text, approved_at timestamptz,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create table if not exists public.project_inspections (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  no text not null,
  itp_id uuid references public.project_itps(id) on delete set null,
  point_idx int,
  activity text not null check (length(btrim(activity)) between 2 and 200),
  location text check (location is null or length(location) <= 200),
  point text not null default 'witness' check (point in ('hold','witness','review')),
  requested_for timestamptz not null,
  requested_name text,
  status text not null default 'requested' check (status in ('requested','passed','passed_noted','failed','cancelled')),
  inspector text check (inspector is null or length(inspector) <= 150),
  result_note text check (result_note is null or length(result_note) <= 2000),
  inspected_at timestamptz,
  reinspect_of uuid references public.project_inspections(id) on delete set null,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, no)
);
create index if not exists project_itps_project on public.project_itps(project_id);
create index if not exists project_itps_co on public.project_itps(company_id);
create index if not exists project_inspections_project on public.project_inspections(project_id);
create index if not exists project_inspections_itp on public.project_inspections(itp_id);
create index if not exists project_inspections_re on public.project_inspections(reinspect_of);

create or replace function public.itp_save(p_project uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare pr public.projects; v uuid := nullif(p->>'id', '')::uuid; t public.project_itps; pts jsonb;
begin
  pr := public.pl_open(p_project);
  select coalesce(jsonb_agg(jsonb_build_object('check', btrim(x->>'check'), 'point', coalesce(nullif(x->>'point', ''), 'witness'), 'by', left(btrim(coalesce(x->>'by', '')), 100),
      'criteria', left(btrim(coalesce(x->>'criteria', '')), 300)) order by o), '[]') into pts
    from jsonb_array_elements(coalesce(p->'points', '[]')) with ordinality j(x, o) where length(btrim(coalesce(x->>'check', ''))) >= 2;
  if jsonb_array_length(pts) = 0 then raise exception 'أضف نقطة فحص واحدة على الأقل'; end if;
  if jsonb_array_length(pts) > 40 or exists(select 1 from jsonb_array_elements(pts) x where x->>'point' not in ('hold','witness','review') or length(x->>'check') > 200) then
    raise exception 'نقاط الفحص: 40 على الأكثر، كل نقطة 200 حرف، ونوعها توقف أو شهود أو مراجعة'; end if;
  if v is null then
    insert into public.project_itps(company_id, project_id, title, activity, points) values (pr.company_id, pr.id, btrim(coalesce(p->>'title', '')), nullif(btrim(coalesce(p->>'activity', '')), ''), pts)
    returning id into v;
  else
    select * into t from public.project_itps where id = v and project_id = pr.id for update;
    if not found then raise exception 'الخطة غير موجودة'; end if;
    if t.status <> 'draft' then raise exception 'تُعدَّل الخطة وهي مسودة فقط'; end if;
    update public.project_itps set title = btrim(coalesce(p->>'title', '')), activity = nullif(btrim(coalesce(p->>'activity', '')), ''), points = pts where id = t.id and company_id = t.company_id;
  end if;
  return v;
end $$;

create or replace function public.itp_act(p_id uuid, p_act text) returns text
language plpgsql security definer set search_path = public as $$
declare t public.project_itps;
begin
  select * into t from public.project_itps where id = p_id for update;
  if not found or not public.pl_ok(t.project_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_act = 'approve' then
    if t.status <> 'draft' then raise exception 'اعتُمدت الخطة من قبل'; end if;
    if not public.pl_not_self(t.company_id, t.created_by) then raise exception 'لا يعتمد كاتب الخطة خطته'; end if;
    update public.project_itps set status = 'approved', approved_by = (select auth.uid()), approved_name = public.ptw_who(t.company_id), approved_at = now() where id = t.id and company_id = t.company_id;
    return 'approved';
  elsif p_act = 'retire' then
    if t.status = 'retired' then raise exception 'الخطة موقوفة'; end if;
    update public.project_itps set status = 'retired' where id = t.id and company_id = t.company_id;
    return 'retired';
  end if;
  raise exception 'إجراء غير معروف';
end $$;

create or replace function public.inspection_request(p_project uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare pr public.projects; v uuid; t public.project_itps; ix int := nullif(p->>'point_idx', '')::int; act text := btrim(coalesce(p->>'activity', '')); pt text := coalesce(nullif(p->>'point', ''), 'witness');
begin
  pr := public.pl_open(p_project);
  if nullif(p->>'itp_id', '') is not null then
    select * into t from public.project_itps where id = (p->>'itp_id')::uuid and project_id = pr.id;
    if not found then raise exception 'الخطة لا تخص المشروع'; end if;
    if t.status <> 'approved' then raise exception 'يُطلب الفحص من خطة معتمدة'; end if;
    if ix is null or ix < 0 or ix >= jsonb_array_length(t.points) then raise exception 'اختر نقطة الفحص من الخطة'; end if;
    act := coalesce(nullif(act, ''), t.points->ix->>'check'); pt := t.points->ix->>'point';
  end if;
  if length(act) < 2 then raise exception 'اكتب العمل المطلوب فحصه'; end if;
  if nullif(p->>'requested_for', '') is null then raise exception 'حدد موعد الفحص'; end if;
  insert into public.project_inspections(company_id, project_id, no, itp_id, point_idx, activity, location, point, requested_for, requested_name)
  values (pr.company_id, pr.id, public.next_doc_no(pr.company_id, 'IR'), t.id, case when t.id is null then null else ix end, left(act, 200), nullif(btrim(coalesce(p->>'location', '')), ''), pt,
    (p->>'requested_for')::timestamptz, public.ptw_who(pr.company_id)) returning id into v;
  return v;
end $$;

-- record the result as the inspector gave it; a failed inspection is followed by a new request (re-inspection)
create or replace function public.inspection_act(p_id uuid, p_act text, p jsonb default '{}') returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.project_inspections; v uuid;
begin
  select * into r from public.project_inspections where id = p_id for update;
  if not found or not public.pl_ok(r.project_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_act = 'result' then
    if r.status <> 'requested' then raise exception 'سُجلت نتيجة الفحص من قبل'; end if;
    if coalesce(p->>'result', '') not in ('passed','passed_noted','failed') then raise exception 'اختر النتيجة'; end if;
    if p->>'result' <> 'passed' and length(btrim(coalesce(p->>'note', ''))) < 3 then raise exception 'اكتب الملاحظات'; end if;
    if length(btrim(coalesce(p->>'inspector', ''))) < 2 then raise exception 'اكتب اسم من قام بالفحص'; end if;
    update public.project_inspections set status = p->>'result', inspector = left(btrim(p->>'inspector'), 150), result_note = left(nullif(btrim(coalesce(p->>'note', '')), ''), 2000),
      inspected_at = coalesce(nullif(p->>'at', '')::timestamptz, now()) where id = r.id and company_id = r.company_id;
    return r.id;
  elsif p_act = 'cancel' then
    if r.status <> 'requested' then raise exception 'يُلغى الطلب قبل الفحص فقط'; end if;
    update public.project_inspections set status = 'cancelled', result_note = left(nullif(btrim(coalesce(p->>'note', '')), ''), 2000) where id = r.id and company_id = r.company_id;
    return r.id;
  elsif p_act = 'reinspect' then
    if r.status <> 'failed' then raise exception 'يُعاد فحص ما لم يُقبل'; end if;
    if exists(select 1 from public.project_inspections where reinspect_of = r.id and status <> 'cancelled') then raise exception 'طُلب إعادة الفحص من قبل'; end if;
    perform public.pl_open(r.project_id);
    if nullif(p->>'requested_for', '') is null then raise exception 'حدد موعد إعادة الفحص'; end if;
    insert into public.project_inspections(company_id, project_id, no, itp_id, point_idx, activity, location, point, requested_for, requested_name, reinspect_of)
    values (r.company_id, r.project_id, public.next_doc_no(r.company_id, 'IR'), r.itp_id, r.point_idx, r.activity, r.location, r.point, (p->>'requested_for')::timestamptz, public.ptw_who(r.company_id), r.id)
    returning id into v;
    return v;
  end if;
  raise exception 'إجراء غير معروف';
end $$;

alter table public.project_itps enable row level security;
alter table public.project_inspections enable row level security;
drop policy if exists project_itps_r on public.project_itps;
create policy project_itps_r on public.project_itps for select using (project_id in (select p.id from public.projects p));
drop policy if exists project_inspections_r on public.project_inspections;
create policy project_inspections_r on public.project_inspections for select using (project_id in (select p.id from public.projects p));

-- ================= 8. R&D ideas by stage =================
create table if not exists public.rd_ideas (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  title text not null check (length(btrim(title)) between 3 and 200),
  problem text check (problem is null or length(problem) <= 2000),
  idea text not null check (length(btrim(idea)) between 10 and 4000),
  benefit text check (benefit is null or length(benefit) <= 1000),
  submitted_by uuid default auth.uid(), submitted_emp uuid references public.employees(id) on delete set null, submitted_name text,
  stage text not null default 'idea' check (stage in ('idea','study','prototype','launch','on_hold','rejected')),
  score int check (score is null or score between 0 and 100),
  owner_emp uuid references public.employees(id) on delete set null,
  project_id uuid references public.projects(id) on delete set null,
  decision_note text check (decision_note is null or length(decision_note) <= 1000),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (company_id, no)
);
create table if not exists public.rd_idea_steps (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  idea_id uuid not null references public.rd_ideas(id) on delete cascade,
  from_stage text, to_stage text not null, note text check (note is null or length(note) <= 1000),
  by_uid uuid default auth.uid(), by_name text, at timestamptz not null default now()
);
create index if not exists rd_ideas_co on public.rd_ideas(company_id, stage);
create index if not exists rd_ideas_emp on public.rd_ideas(submitted_emp);
create index if not exists rd_ideas_owner on public.rd_ideas(owner_emp);
create index if not exists rd_ideas_project on public.rd_ideas(project_id);
create index if not exists rd_idea_steps_idea on public.rd_idea_steps(idea_id);
create index if not exists rd_idea_steps_co on public.rd_idea_steps(company_id);

-- every member of a company with the projects module may put forward an idea
create or replace function public.rd_idea_submit(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not coalesce(public.module_on(p_company, 'proj'), false) then raise exception 'هذا القسم غير مشمول في باقة منشأتك' using errcode = '42501'; end if;
  if (select count(*) from public.rd_ideas where company_id = p_company and submitted_by = (select auth.uid()) and created_at > now() - interval '1 day') >= 10 then
    raise exception 'عشر أفكار في اليوم على الأكثر'; end if;
  insert into public.rd_ideas(company_id, no, title, problem, idea, benefit, submitted_emp, submitted_name)
  values (p_company, public.next_doc_no(p_company, 'IDEA'), btrim(coalesce(p->>'title', '')), nullif(btrim(coalesce(p->>'problem', '')), ''), btrim(coalesce(p->>'idea', '')),
    nullif(btrim(coalesce(p->>'benefit', '')), ''), public.my_employee(p_company), public.ptw_who(p_company)) returning id into v;
  insert into public.rd_idea_steps(company_id, idea_id, to_stage, by_name) values (p_company, v, 'idea', public.ptw_who(p_company));
  return v;
end $$;

-- the R&D office (project office) moves an idea between stages; the one who put it forward does not judge it (unless he is alone)
create or replace function public.rd_idea_move(p_id uuid, p jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare i public.rd_ideas; st text := coalesce(nullif(p->>'stage', ''), ''); pj uuid := nullif(p->>'project_id', '')::uuid; ow uuid := nullif(p->>'owner_emp', '')::uuid;
begin
  select * into i from public.rd_ideas where id = p_id for update;
  if not found or not coalesce(public.proj_can(i.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not public.pl_not_self(i.company_id, i.submitted_by) then raise exception 'لا يقيّم صاحب الفكرة فكرته'; end if;
  if st not in ('idea','study','prototype','launch','on_hold','rejected') then raise exception 'المرحلة غير معروفة'; end if;
  if st in ('rejected','on_hold') and length(btrim(coalesce(p->>'note', ''))) < 3 then raise exception 'اكتب السبب'; end if;
  if pj is not null and not exists(select 1 from public.projects where id = pj and company_id = i.company_id) then raise exception 'المشروع لا يخص المنشأة'; end if;
  if ow is not null and not exists(select 1 from public.employees where id = ow and company_id = i.company_id) then raise exception 'الموظف لا يخص المنشأة'; end if;
  update public.rd_ideas set stage = st, score = coalesce(nullif(p->>'score', '')::int, score), project_id = coalesce(pj, project_id), owner_emp = coalesce(ow, owner_emp),
    decision_note = coalesce(left(nullif(btrim(coalesce(p->>'note', '')), ''), 1000), decision_note), updated_at = now() where id = i.id and company_id = i.company_id;
  if st <> i.stage or nullif(btrim(coalesce(p->>'note', '')), '') is not null then
    insert into public.rd_idea_steps(company_id, idea_id, from_stage, to_stage, note, by_name) values (i.company_id, i.id, i.stage, st, left(nullif(btrim(coalesce(p->>'note', '')), ''), 1000), public.ptw_who(i.company_id));
  end if;
  return st;
end $$;

alter table public.rd_ideas enable row level security;
alter table public.rd_idea_steps enable row level security;
drop policy if exists rd_ideas_r on public.rd_ideas;
create policy rd_ideas_r on public.rd_ideas for select using (company_id in (select public.pl_cos()) or submitted_by = (select auth.uid()) or owner_emp in (select public.my_emp_ids()));
drop policy if exists rd_idea_steps_r on public.rd_idea_steps;
create policy rd_idea_steps_r on public.rd_idea_steps for select using (idea_id in (select i.id from public.rd_ideas i));

-- ================= 9. research grants: tranches, reports, conditions =================
create table if not exists public.rd_grants (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  funder text not null check (length(btrim(funder)) between 2 and 200),
  program text check (program is null or length(program) <= 200),
  ref text check (ref is null or length(ref) <= 100),
  title text not null check (length(btrim(title)) between 3 and 200),
  project_id uuid references public.projects(id) on delete set null,
  amount numeric(14,2) not null check (amount > 0),
  start_on date, end_on date,
  conditions text check (conditions is null or length(conditions) <= 4000),
  status text not null default 'applied' check (status in ('applied','awarded','active','closed','rejected','returned')),
  note text check (note is null or length(note) <= 1000),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  check (end_on is null or start_on is null or end_on >= start_on),
  unique (company_id, no)
);
create table if not exists public.rd_grant_items (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  grant_id uuid not null references public.rd_grants(id) on delete cascade,
  kind text not null check (kind in ('tranche','report','condition')),
  title text not null check (length(btrim(title)) between 2 and 200),
  due_on date,
  amount numeric(14,2) check (amount is null or amount > 0),
  status text not null default 'pending' check (status in ('pending','done','missed','waived')),
  done_on date, ref text check (ref is null or length(ref) <= 100), note text check (note is null or length(note) <= 1000),
  done_by_name text,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  check (kind <> 'tranche' or amount is not null)
);
create index if not exists rd_grants_co on public.rd_grants(company_id);
create index if not exists rd_grants_project on public.rd_grants(project_id);
create index if not exists rd_grant_items_grant on public.rd_grant_items(grant_id);
create index if not exists rd_grant_items_co on public.rd_grant_items(company_id, due_on);

create or replace function public.rd_grant_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; pj uuid := nullif(p->>'project_id', '')::uuid;
begin
  if not coalesce(public.proj_can(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if pj is not null and not exists(select 1 from public.projects where id = pj and company_id = p_company) then raise exception 'المشروع لا يخص المنشأة'; end if;
  if v is null then
    insert into public.rd_grants(company_id, no, funder, program, ref, title, project_id, amount, start_on, end_on, conditions, status, note)
    values (p_company, public.next_doc_no(p_company, 'GR'), btrim(coalesce(p->>'funder', '')), nullif(btrim(coalesce(p->>'program', '')), ''), nullif(btrim(coalesce(p->>'ref', '')), ''),
      btrim(coalesce(p->>'title', '')), pj, (p->>'amount')::numeric, nullif(p->>'start_on', '')::date, nullif(p->>'end_on', '')::date, nullif(btrim(coalesce(p->>'conditions', '')), ''),
      coalesce(nullif(p->>'status', ''), 'applied'), nullif(btrim(coalesce(p->>'note', '')), '')) returning id into v;
  else
    update public.rd_grants set funder = btrim(coalesce(p->>'funder', '')), program = nullif(btrim(coalesce(p->>'program', '')), ''), ref = nullif(btrim(coalesce(p->>'ref', '')), ''),
      title = btrim(coalesce(p->>'title', '')), project_id = pj, amount = (p->>'amount')::numeric, start_on = nullif(p->>'start_on', '')::date, end_on = nullif(p->>'end_on', '')::date,
      conditions = nullif(btrim(coalesce(p->>'conditions', '')), ''), status = coalesce(nullif(p->>'status', ''), status), note = nullif(btrim(coalesce(p->>'note', '')), '')
     where id = v and company_id = p_company;
    if not found then raise exception 'المنحة غير موجودة'; end if;
  end if;
  if (select coalesce(sum(amount), 0) from public.rd_grant_items where grant_id = v and kind = 'tranche' and status <> 'waived') > (p->>'amount')::numeric then
    raise exception 'دفعات المنحة أكبر من مبلغها'; end if;
  return v;
end $$;

create or replace function public.rd_grant_item_save(p_grant uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare g public.rd_grants; v uuid := nullif(p->>'id', '')::uuid; it public.rd_grant_items;
begin
  select * into g from public.rd_grants where id = p_grant;
  if not found or not coalesce(public.proj_can(g.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if v is null then
    insert into public.rd_grant_items(company_id, grant_id, kind, title, due_on, amount, note)
    values (g.company_id, g.id, coalesce(nullif(p->>'kind', ''), 'report'), btrim(coalesce(p->>'title', '')), nullif(p->>'due_on', '')::date, nullif(p->>'amount', '')::numeric,
      nullif(btrim(coalesce(p->>'note', '')), '')) returning id into v;
  else
    select * into it from public.rd_grant_items where id = v and grant_id = g.id for update;
    if not found then raise exception 'البند غير موجود'; end if;
    if it.status <> 'pending' then raise exception 'يُعدَّل البند قبل إنجازه فقط'; end if;
    update public.rd_grant_items set title = btrim(coalesce(p->>'title', '')), due_on = nullif(p->>'due_on', '')::date, amount = nullif(p->>'amount', '')::numeric,
      note = nullif(btrim(coalesce(p->>'note', '')), '') where id = it.id and company_id = it.company_id;
  end if;
  if (select coalesce(sum(amount), 0) from public.rd_grant_items where grant_id = g.id and kind = 'tranche' and status <> 'waived') > g.amount then raise exception 'دفعات المنحة أكبر من مبلغها'; end if;
  return v;
end $$;

create or replace function public.rd_grant_item_set(p_id uuid, p_status text, p jsonb default '{}') returns text
language plpgsql security definer set search_path = public as $$
declare it public.rd_grant_items;
begin
  select * into it from public.rd_grant_items where id = p_id for update;
  if not found or not coalesce(public.proj_can(it.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_status not in ('done','missed','waived','pending') then raise exception 'الحالة غير معروفة'; end if;
  if p_status in ('missed','waived') and length(btrim(coalesce(p->>'note', ''))) < 3 then raise exception 'اكتب السبب'; end if;
  update public.rd_grant_items set status = p_status, done_on = case when p_status = 'done' then coalesce(nullif(p->>'on', '')::date, public.riyadh_today()) end,
    ref = case when p_status = 'done' then left(nullif(btrim(coalesce(p->>'ref', '')), ''), 100) else ref end,
    note = coalesce(left(nullif(btrim(coalesce(p->>'note', '')), ''), 1000), note), done_by_name = public.ptw_who(it.company_id) where id = it.id and company_id = it.company_id;
  return p_status;
end $$;

-- the grant's position: received, spent on its project (the books on the project's cost centre within the grant period), what is left, what is due
create or replace function public.rd_grant_status(p_grant uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare g public.rd_grants; cc uuid; sp numeric := 0; rc numeric;
begin
  select * into g from public.rd_grants where id = p_grant;
  if not found or not coalesce(public.proj_can(g.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select cost_center_id into cc from public.projects where id = g.project_id;
  if cc is not null then
    select coalesce(sum(l.debit - l.credit), 0) into sp from public.journal_lines l join public.journal_entries j on j.id = l.entry_id
      join public.accounts a on a.company_id = l.company_id and a.code = l.account_code and a.type = 'exp'
     where l.company_id = g.company_id and l.cost_center_id = cc and j.date between coalesce(g.start_on, '-infinity'::date) and coalesce(g.end_on, 'infinity'::date);
  end if;
  select coalesce(sum(amount), 0) into rc from public.rd_grant_items where grant_id = g.id and kind = 'tranche' and status = 'done';
  return jsonb_build_object('amount', g.amount, 'received', rc, 'spent', round(sp, 2), 'unspent', round(rc - sp, 2), 'project_linked', cc is not null,
    'expected', (select coalesce(sum(amount), 0) from public.rd_grant_items where grant_id = g.id and kind = 'tranche' and status = 'pending'),
    'overdue', (select count(*) from public.rd_grant_items where grant_id = g.id and status = 'pending' and due_on < public.riyadh_today()),
    'due_soon', (select count(*) from public.rd_grant_items where grant_id = g.id and status = 'pending' and due_on between public.riyadh_today() and public.riyadh_today() + 30));
end $$;

alter table public.rd_grants enable row level security;
alter table public.rd_grant_items enable row level security;
drop policy if exists rd_grants_r on public.rd_grants;
create policy rd_grants_r on public.rd_grants for select using (company_id in (select public.pl_cos()));
drop policy if exists rd_grant_items_r on public.rd_grant_items;
create policy rd_grant_items_r on public.rd_grant_items for select using (company_id in (select public.pl_cos()));

-- ================= 10. outside counsel: fee terms and invoice review =================
-- the caller is the only legal-team member who could check (or the owner alone when no team is named)
create or replace function public.lg_alone(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select case when exists(select 1 from public.legal_team t join public.members m on m.company_id = t.company_id and m.user_id = t.user_id where t.company_id = p_company)
    then not exists(select 1 from public.legal_team t join public.members m on m.company_id = t.company_id and m.user_id = t.user_id
                     where t.company_id = p_company and t.user_id <> (select auth.uid()) and coalesce(public.member_live(m.employee_id, m.role), false))
    else coalesce(public.sole_owner_ok(p_company, array['owner','admin']), false) end
$$;
revoke all on function public.lg_alone(uuid) from public, anon, authenticated;

create table if not exists public.legal_fee_terms (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  firm text not null check (length(btrim(firm)) between 2 and 150),
  case_id uuid references public.legal_cases(id) on delete set null,
  matter_id uuid references public.legal_matters(id) on delete set null,
  basis text not null default 'hourly' check (basis in ('hourly','fixed','capped')),
  rates jsonb not null default '[]' check (jsonb_typeof(rates) = 'array'),   -- [{role, rate}] per hour, before VAT
  fixed_amount numeric(14,2) check (fixed_amount is null or fixed_amount > 0),
  cap_amount numeric(14,2) check (cap_amount is null or cap_amount > 0),
  expenses_rule text check (expenses_rule is null or length(expenses_rule) <= 1000),
  valid_from date, valid_to date,
  status text not null default 'draft' check (status in ('draft','approved','ended')),
  approved_by uuid, approved_name text, approved_at timestamptz,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  check (valid_to is null or valid_from is null or valid_to >= valid_from),
  check (case_id is null or matter_id is null)
);
create table if not exists public.legal_invoices (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  firm text not null check (length(btrim(firm)) between 2 and 150),
  terms_id uuid references public.legal_fee_terms(id) on delete set null,
  case_id uuid references public.legal_cases(id) on delete set null,
  matter_id uuid references public.legal_matters(id) on delete set null,
  invoice_no text check (invoice_no is null or length(invoice_no) <= 60),
  invoice_date date not null,
  claimed numeric(14,2) not null default 0, expected numeric(14,2),
  flags text[] not null default '{}',
  status text not null default 'review' check (status in ('review','approved','partial','disputed','rejected')),
  approved_amount numeric(14,2),
  review_note text check (review_note is null or length(review_note) <= 2000),
  entered_by uuid default auth.uid(), entered_name text,
  decided_by uuid, decided_name text, decided_at timestamptz,
  time_id uuid references public.legal_time(id) on delete set null,
  created_at timestamptz not null default now(),
  check ((case_id is null) <> (matter_id is null)),
  unique (company_id, no)
);
create table if not exists public.legal_invoice_lines (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  invoice_id uuid not null references public.legal_invoices(id) on delete cascade,
  sort int not null default 0,
  kind text not null default 'time' check (kind in ('time','fixed','expense')),
  worked_on date, person text check (person is null or length(person) <= 150), role text check (role is null or length(role) <= 80),
  description text check (description is null or length(description) <= 500),
  hours numeric(6,2) check (hours is null or (hours > 0 and hours <= 24)), rate numeric(12,2) check (rate is null or rate >= 0),
  amount numeric(14,2) not null check (amount >= 0),
  agreed_rate numeric(12,2), expected numeric(14,2), flags text[] not null default '{}',
  decision text not null default 'pending' check (decision in ('pending','accept','reduce','reject')),
  approved numeric(14,2) check (approved is null or approved >= 0), note text check (note is null or length(note) <= 300)
);
create index if not exists legal_fee_terms_co on public.legal_fee_terms(company_id);
create index if not exists legal_fee_terms_case on public.legal_fee_terms(case_id);
create index if not exists legal_fee_terms_matter on public.legal_fee_terms(matter_id);
create index if not exists legal_invoices_co on public.legal_invoices(company_id, invoice_date);
create index if not exists legal_invoices_terms on public.legal_invoices(terms_id);
create index if not exists legal_invoices_case on public.legal_invoices(case_id);
create index if not exists legal_invoices_matter on public.legal_invoices(matter_id);
create index if not exists legal_invoices_time on public.legal_invoices(time_id);
create index if not exists legal_invoice_lines_inv on public.legal_invoice_lines(invoice_id);
create index if not exists legal_invoice_lines_co on public.legal_invoice_lines(company_id);

create or replace function public.legal_terms_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; t public.legal_fee_terms; rs jsonb; cs uuid := nullif(p->>'case_id', '')::uuid; mt uuid := nullif(p->>'matter_id', '')::uuid; bs text := coalesce(nullif(p->>'basis', ''), 'hourly');
begin
  if p_company not in (select public.legal_dept_cos()) then raise exception 'للشؤون القانونية فقط' using errcode = '42501'; end if;
  if cs in (select public.legal_hidden_ids()) or mt in (select public.legal_hidden_ids()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if cs is not null and not exists(select 1 from public.legal_cases where id = cs and company_id = p_company) then raise exception 'القضية لا تخص المنشأة'; end if;
  if mt is not null and not exists(select 1 from public.legal_matters where id = mt and company_id = p_company) then raise exception 'المسألة لا تخص المنشأة'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('role', btrim(x->>'role'), 'rate', round((x->>'rate')::numeric, 2)) order by o), '[]') into rs
    from jsonb_array_elements(coalesce(p->'rates', '[]')) with ordinality j(x, o) where length(btrim(coalesce(x->>'role', ''))) >= 2 and nullif(x->>'rate', '') is not null;
  if jsonb_array_length(rs) > 20 or exists(select 1 from jsonb_array_elements(rs) x where (x->>'rate')::numeric < 0 or length(x->>'role') > 80) then raise exception 'الأسعار: 20 دورا على الأكثر وأسعار موجبة'; end if;
  if bs = 'hourly' and jsonb_array_length(rs) = 0 then raise exception 'أدخل سعر الساعة لكل دور'; end if;
  if bs = 'fixed' and nullif(p->>'fixed_amount', '') is null then raise exception 'أدخل الأتعاب الثابتة'; end if;
  if bs = 'capped' and (nullif(p->>'cap_amount', '') is null or jsonb_array_length(rs) = 0) then raise exception 'أدخل السقف وسعر الساعة لكل دور'; end if;
  if v is null then
    insert into public.legal_fee_terms(company_id, firm, case_id, matter_id, basis, rates, fixed_amount, cap_amount, expenses_rule, valid_from, valid_to)
    values (p_company, btrim(coalesce(p->>'firm', '')), cs, mt, bs, rs, nullif(p->>'fixed_amount', '')::numeric, nullif(p->>'cap_amount', '')::numeric,
      nullif(btrim(coalesce(p->>'expenses_rule', '')), ''), nullif(p->>'valid_from', '')::date, nullif(p->>'valid_to', '')::date) returning id into v;
  else
    select * into t from public.legal_fee_terms where id = v and company_id = p_company for update;
    -- behind the wall: a confidential file's terms are not even found (nor moved out from behind it)
    if not found or t.case_id in (select public.legal_hidden_ids()) or t.matter_id in (select public.legal_hidden_ids()) then raise exception 'الاتفاق غير موجود'; end if;
    if t.status <> 'draft' then raise exception 'يُعدَّل الاتفاق وهو مسودة؛ أنهِ المعتمد وأدخل اتفاقا جديدا'; end if;
    update public.legal_fee_terms set firm = btrim(coalesce(p->>'firm', '')), case_id = cs, matter_id = mt, basis = bs, rates = rs, fixed_amount = nullif(p->>'fixed_amount', '')::numeric,
      cap_amount = nullif(p->>'cap_amount', '')::numeric, expenses_rule = nullif(btrim(coalesce(p->>'expenses_rule', '')), ''), valid_from = nullif(p->>'valid_from', '')::date,
      valid_to = nullif(p->>'valid_to', '')::date where id = t.id and company_id = t.company_id;
  end if;
  return v;
end $$;

create or replace function public.legal_terms_act(p_id uuid, p_act text) returns text
language plpgsql security definer set search_path = public as $$
declare t public.legal_fee_terms;
begin
  select * into t from public.legal_fee_terms where id = p_id for update;
  if not found or t.company_id not in (select public.legal_dept_cos()) or t.case_id in (select public.legal_hidden_ids()) or t.matter_id in (select public.legal_hidden_ids()) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_act = 'approve' then
    if t.status <> 'draft' then raise exception 'اعتُمد الاتفاق من قبل'; end if;
    if t.created_by = (select auth.uid()) and not public.lg_alone(t.company_id) then raise exception 'يعتمد الاتفاق عضو آخر في الفريق القانوني'; end if;
    update public.legal_fee_terms set status = 'approved', approved_by = (select auth.uid()), approved_name = public.ptw_who(t.company_id), approved_at = now() where id = t.id and company_id = t.company_id;
    return 'approved';
  elsif p_act = 'end' then
    if t.status = 'ended' then raise exception 'انتهى الاتفاق'; end if;
    update public.legal_fee_terms set status = 'ended' where id = t.id and company_id = t.company_id;
    return 'ended';
  end if;
  raise exception 'إجراء غير معروف';
end $$;

-- checks every line against the approved terms (same rules as LGF.check in app/src/pl22pure.js)
create or replace function public.lg_inv_check(p_inv uuid) returns void language plpgsql security definer set search_path = public as $$
declare i public.legal_invoices; t public.legal_fee_terms; l record; ar numeric; fl text[]; f text[] := '{}'; ev numeric; tot numeric; prior numeric;
begin
  select * into i from public.legal_invoices where id = p_inv;
  select * into t from public.legal_fee_terms where id = i.terms_id;
  for l in select * from public.legal_invoice_lines where invoice_id = i.id order by sort loop
    fl := '{}'; ar := null; ev := l.amount;
    if l.hours is not null and l.rate is not null and abs(round(l.hours * l.rate, 2) - l.amount) > 0.01 then fl := fl || 'math'::text; end if;
    if t.id is not null and l.kind = 'time' then
      select (x->>'rate')::numeric into ar from jsonb_array_elements(t.rates) x where lower(btrim(x->>'role')) = lower(btrim(coalesce(l.role, ''))) limit 1;
      if t.basis = 'fixed' then fl := fl || 'fixed_basis'::text; ev := 0;
      elsif ar is null then fl := fl || 'no_rate'::text; ev := 0;
      else
        ev := round(coalesce(l.hours, 0) * ar, 2);
        if coalesce(l.rate, 0) > ar then fl := fl || 'rate_above'::text; end if;
        if l.hours is null then fl := fl || 'no_hours'::text; end if;
      end if;
    end if;
    if t.id is not null and l.worked_on is not null and (l.worked_on < coalesce(t.valid_from, l.worked_on) or l.worked_on > coalesce(t.valid_to, l.worked_on)) then fl := fl || 'out_of_period'::text; end if;
    if exists(select 1 from public.legal_invoice_lines o join public.legal_invoices oi on oi.id = o.invoice_id
               where oi.company_id = i.company_id and oi.firm = i.firm and o.id <> l.id and oi.status <> 'rejected' and o.decision <> 'reject'
                 and o.worked_on is not distinct from l.worked_on and lower(coalesce(o.person, '')) = lower(coalesce(l.person, '')) and o.amount = l.amount
                 and lower(btrim(coalesce(o.description, ''))) = lower(btrim(coalesce(l.description, '')))) then fl := fl || 'duplicate'::text; end if;
    update public.legal_invoice_lines set agreed_rate = ar, expected = ev, flags = fl where id = l.id and invoice_id = i.id;
  end loop;
  select coalesce(sum(amount), 0), coalesce(sum(expected), 0) into tot, ev from public.legal_invoice_lines where invoice_id = i.id;
  if t.id is null then f := f || 'no_terms'::text;
  else
    select coalesce(sum(coalesce(x.approved_amount, 0)), 0) into prior from public.legal_invoices x where x.terms_id = t.id and x.id <> i.id and x.status in ('approved','partial');
    if t.basis = 'fixed' then
      ev := greatest(t.fixed_amount - prior, 0) + coalesce((select sum(amount) from public.legal_invoice_lines where invoice_id = i.id and kind = 'expense'), 0);
      if tot - coalesce((select sum(amount) from public.legal_invoice_lines where invoice_id = i.id and kind = 'expense'), 0) > greatest(t.fixed_amount - prior, 0) + 0.005 then f := f || 'over_fixed'::text; end if;
    end if;
    if t.basis = 'capped' and prior + tot > t.cap_amount + 0.005 then f := f || 'over_cap'::text; ev := least(ev, greatest(t.cap_amount - prior, 0)); end if;
    if t.status <> 'approved' then f := f || 'terms_not_approved'::text; end if;
  end if;
  if exists(select 1 from public.legal_invoice_lines where invoice_id = i.id and cardinality(flags) > 0) then f := f || 'line_flags'::text; end if;
  update public.legal_invoices set claimed = tot, expected = ev, flags = f where id = i.id and company_id = i.company_id;
end $$;
revoke all on function public.lg_inv_check(uuid) from public, anon, authenticated;

create or replace function public.legal_invoice_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; i public.legal_invoices; t public.legal_fee_terms; cs uuid := nullif(p->>'case_id', '')::uuid; mt uuid := nullif(p->>'matter_id', '')::uuid; x jsonb; n int := 0;
begin
  if p_company not in (select public.legal_dept_cos()) then raise exception 'للشؤون القانونية فقط' using errcode = '42501'; end if;
  if nullif(p->>'terms_id', '') is not null then
    select * into t from public.legal_fee_terms where id = (p->>'terms_id')::uuid and company_id = p_company;
    if not found or t.case_id in (select public.legal_hidden_ids()) or t.matter_id in (select public.legal_hidden_ids()) then raise exception 'الاتفاق لا يخص المنشأة'; end if;
    cs := coalesce(cs, t.case_id); mt := coalesce(mt, t.matter_id);
  end if;
  if (cs is null) = (mt is null) then raise exception 'اربط الفاتورة بقضية أو بمسألة واحدة'; end if;
  if cs in (select public.legal_hidden_ids()) or mt in (select public.legal_hidden_ids()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if cs is not null and not exists(select 1 from public.legal_cases where id = cs and company_id = p_company) then raise exception 'القضية لا تخص المنشأة'; end if;
  if mt is not null and not exists(select 1 from public.legal_matters where id = mt and company_id = p_company) then raise exception 'المسألة لا تخص المنشأة'; end if;
  if v is null and (jsonb_typeof(coalesce(p->'lines', '[]')) <> 'array' or jsonb_array_length(coalesce(p->'lines', '[]')) = 0 or jsonb_array_length(p->'lines') > 300) then raise exception 'أدخل بنود الفاتورة (300 على الأكثر)'; end if;
  if nullif(p->>'invoice_date', '') is null then raise exception 'أدخل تاريخ الفاتورة'; end if;
  if v is null then
    insert into public.legal_invoices(company_id, no, firm, terms_id, case_id, matter_id, invoice_no, invoice_date, entered_name)
    values (p_company, public.next_doc_no(p_company, 'LI'), coalesce(nullif(btrim(coalesce(p->>'firm', '')), ''), t.firm), t.id, cs, mt, nullif(btrim(coalesce(p->>'invoice_no', '')), ''),
      (p->>'invoice_date')::date, public.ptw_who(p_company)) returning id into v;
  else
    select * into i from public.legal_invoices where id = v and company_id = p_company for update;
    if not found or i.case_id in (select public.legal_hidden_ids()) or i.matter_id in (select public.legal_hidden_ids()) then raise exception 'الفاتورة غير موجودة'; end if;
    if i.status not in ('review','disputed') then raise exception 'لا تُعدَّل فاتورة بُت فيها'; end if;
    -- the header only: lines are kept as the firm billed them (a wrong entry is rejected with its reason and entered again)
    update public.legal_invoices set firm = coalesce(nullif(btrim(coalesce(p->>'firm', '')), ''), t.firm, firm), terms_id = t.id, case_id = cs, matter_id = mt,
      invoice_no = nullif(btrim(coalesce(p->>'invoice_no', '')), ''), invoice_date = (p->>'invoice_date')::date, status = 'review' where id = i.id and company_id = i.company_id;
    perform public.lg_inv_check(v);
    return v;
  end if;
  for x in select * from jsonb_array_elements(p->'lines') loop
    n := n + 1;
    insert into public.legal_invoice_lines(company_id, invoice_id, sort, kind, worked_on, person, role, description, hours, rate, amount)
    values (p_company, v, n, coalesce(nullif(x->>'kind', ''), 'time'), nullif(x->>'worked_on', '')::date, nullif(btrim(coalesce(x->>'person', '')), ''), nullif(btrim(coalesce(x->>'role', '')), ''),
      nullif(btrim(coalesce(x->>'description', '')), ''), nullif(x->>'hours', '')::numeric, nullif(x->>'rate', '')::numeric,
      coalesce(nullif(x->>'amount', '')::numeric, round(nullif(x->>'hours', '')::numeric * nullif(x->>'rate', '')::numeric, 2), 0));
  end loop;
  perform public.lg_inv_check(v);
  return v;
end $$;

-- the review: a decision per line (accept / reduce to an amount / reject), by someone other than who entered the invoice;
-- an accepted amount is recorded as external legal spend on the case or matter (legal_time); paying it is a supplier bill in purchasing
create or replace function public.legal_invoice_decide(p_id uuid, p_lines jsonb, p_note text default null, p_dispute boolean default false) returns text
language plpgsql security definer set search_path = public as $$
declare i public.legal_invoices; x jsonb; l public.legal_invoice_lines; ap numeric; st text; tid uuid;
begin
  select * into i from public.legal_invoices where id = p_id for update;
  if not found or i.company_id not in (select public.legal_dept_cos()) or i.case_id in (select public.legal_hidden_ids()) or i.matter_id in (select public.legal_hidden_ids()) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if i.status not in ('review','disputed') then raise exception 'بُت في الفاتورة من قبل'; end if;
  if i.entered_by = (select auth.uid()) and not public.lg_alone(i.company_id) then raise exception 'يراجع الفاتورة عضو آخر غير من أدخلها'; end if;
  if p_dispute then
    if length(btrim(coalesce(p_note, ''))) < 5 then raise exception 'اكتب ما يُعترض عليه'; end if;
    update public.legal_invoices set status = 'disputed', review_note = left(btrim(p_note), 2000), decided_by = (select auth.uid()), decided_name = public.ptw_who(i.company_id), decided_at = now()
     where id = i.id and company_id = i.company_id;
    return 'disputed';
  end if;
  for x in select * from jsonb_array_elements(coalesce(p_lines, '[]')) loop
    select * into l from public.legal_invoice_lines where id = (x->>'id')::uuid and invoice_id = i.id for update;
    if not found then raise exception 'بند غير موجود'; end if;
    if coalesce(x->>'decision', '') not in ('accept','reduce','reject') then raise exception 'اختر قرار كل بند'; end if;
    ap := case x->>'decision' when 'accept' then l.amount when 'reject' then 0 else round(nullif(x->>'approved', '')::numeric, 2) end;
    if ap is null or ap < 0 or ap > l.amount then raise exception 'المبلغ المعتمد للبند بين صفر ومبلغه'; end if;
    if x->>'decision' <> 'accept' and length(btrim(coalesce(x->>'note', ''))) < 3 then raise exception 'اكتب سبب التخفيض أو الرفض'; end if;
    update public.legal_invoice_lines set decision = x->>'decision', approved = ap, note = left(nullif(btrim(coalesce(x->>'note', '')), ''), 300) where id = l.id and invoice_id = i.id;
  end loop;
  if exists(select 1 from public.legal_invoice_lines where invoice_id = i.id and decision = 'pending') then raise exception 'قرّر في كل بنود الفاتورة'; end if;
  select coalesce(sum(approved), 0) into ap from public.legal_invoice_lines where invoice_id = i.id;
  st := case when ap = 0 then 'rejected' when not exists(select 1 from public.legal_invoice_lines where invoice_id = i.id and decision <> 'accept') then 'approved' else 'partial' end;
  if st <> 'rejected' then
    insert into public.legal_time(company_id, matter_id, case_id, kind, worked_on, firm, amount, invoice_no, description)
    values (i.company_id, i.matter_id, i.case_id, 'external', i.invoice_date, i.firm, ap, coalesce(i.invoice_no, i.no), left('فاتورة ' || i.no || ' بعد المراجعة', 500)) returning id into tid;
  end if;
  update public.legal_invoices set status = st, approved_amount = ap, review_note = left(nullif(btrim(coalesce(p_note, '')), ''), 2000), decided_by = (select auth.uid()),
    decided_name = public.ptw_who(i.company_id), decided_at = now(), time_id = tid where id = i.id and company_id = i.company_id;
  return st;
end $$;

alter table public.legal_fee_terms enable row level security;
alter table public.legal_invoices enable row level security;
alter table public.legal_invoice_lines enable row level security;
drop policy if exists legal_fee_terms_r on public.legal_fee_terms;
create policy legal_fee_terms_r on public.legal_fee_terms for select using (company_id in (select public.legal_dept_read_cos()));
drop policy if exists legal_invoices_r on public.legal_invoices;
create policy legal_invoices_r on public.legal_invoices for select using (company_id in (select public.legal_dept_read_cos()));
drop policy if exists legal_invoice_lines_r on public.legal_invoice_lines;
create policy legal_invoice_lines_r on public.legal_invoice_lines for select using (invoice_id in (select i.id from public.legal_invoices i));

-- ================= 11. the legal knowledge library =================
create table if not exists public.legal_kb (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  title text not null check (length(btrim(title)) between 3 and 200),
  kind text not null default 'opinion' check (kind in ('opinion','memo','judgment','precedent','circular','checklist','other')),
  area text not null default 'other' check (area in ('labor','commercial','contracts','corporate','real_estate','ip','regulatory','litigation','tax','other')),
  summary text check (summary is null or length(summary) <= 2000),
  body text check (body is null or length(body) <= 40000),
  tags text[] not null default '{}' check (cardinality(tags) <= 20),
  source text check (source is null or length(source) <= 300),       -- court / authority / file reference as the team wrote it
  decided_on date,
  case_id uuid references public.legal_cases(id) on delete set null,
  matter_id uuid references public.legal_matters(id) on delete set null,
  request_id uuid references public.legal_requests(id) on delete set null,
  status text not null default 'draft' check (status in ('draft','published','superseded','withdrawn')),
  superseded_by uuid references public.legal_kb(id) on delete set null,
  review_on date,                                                     -- when the team re-checks it still holds
  author_uid uuid default auth.uid(), author_name text,
  published_by_name text, published_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (company_id, no)
);
create index if not exists legal_kb_co on public.legal_kb(company_id, status);
create index if not exists legal_kb_case on public.legal_kb(case_id);
create index if not exists legal_kb_matter on public.legal_kb(matter_id);
create index if not exists legal_kb_request on public.legal_kb(request_id);
create index if not exists legal_kb_sup on public.legal_kb(superseded_by);

create or replace function public.legal_kb_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; k public.legal_kb; cs uuid := nullif(p->>'case_id', '')::uuid; mt uuid := nullif(p->>'matter_id', '')::uuid; tg text[];
begin
  if p_company not in (select public.legal_dept_cos()) then raise exception 'للشؤون القانونية فقط' using errcode = '42501'; end if;
  if cs in (select public.legal_hidden_ids()) or mt in (select public.legal_hidden_ids()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if cs is not null and not exists(select 1 from public.legal_cases where id = cs and company_id = p_company) then raise exception 'القضية لا تخص المنشأة'; end if;
  if mt is not null and not exists(select 1 from public.legal_matters where id = mt and company_id = p_company) then raise exception 'المسألة لا تخص المنشأة'; end if;
  select coalesce(array_agg(distinct left(btrim(x), 40)), '{}') into tg from jsonb_array_elements_text(coalesce(p->'tags', '[]')) x where btrim(x) <> '';
  if cardinality(tg) > 20 then raise exception 'الوسوم 20 على الأكثر'; end if;
  if length(btrim(coalesce(p->>'summary', ''))) < 10 and length(btrim(coalesce(p->>'body', ''))) < 10 then raise exception 'اكتب الخلاصة أو النص'; end if;
  if v is null then
    insert into public.legal_kb(company_id, no, title, kind, area, summary, body, tags, source, decided_on, case_id, matter_id, review_on, author_name)
    values (p_company, public.next_doc_no(p_company, 'KB'), btrim(coalesce(p->>'title', '')), coalesce(nullif(p->>'kind', ''), 'opinion'), coalesce(nullif(p->>'area', ''), 'other'),
      nullif(btrim(coalesce(p->>'summary', '')), ''), nullif(btrim(coalesce(p->>'body', '')), ''), tg, nullif(btrim(coalesce(p->>'source', '')), ''), nullif(p->>'decided_on', '')::date,
      cs, mt, nullif(p->>'review_on', '')::date, public.ptw_who(p_company)) returning id into v;
  else
    select * into k from public.legal_kb where id = v and company_id = p_company for update;
    if not found or k.case_id in (select public.legal_hidden_ids()) or k.matter_id in (select public.legal_hidden_ids()) then raise exception 'المادة غير موجودة'; end if;
    if k.status <> 'draft' then raise exception 'تُعدَّل المادة وهي مسودة؛ أعدها مسودة أولا'; end if;
    update public.legal_kb set title = btrim(coalesce(p->>'title', '')), kind = coalesce(nullif(p->>'kind', ''), kind), area = coalesce(nullif(p->>'area', ''), area),
      summary = nullif(btrim(coalesce(p->>'summary', '')), ''), body = nullif(btrim(coalesce(p->>'body', '')), ''), tags = tg, source = nullif(btrim(coalesce(p->>'source', '')), ''),
      decided_on = nullif(p->>'decided_on', '')::date, case_id = cs, matter_id = mt, review_on = nullif(p->>'review_on', '')::date, updated_at = now() where id = k.id and company_id = k.company_id;
  end if;
  return v;
end $$;

-- publish (another member of the team reviews it), back to draft, supersede by a newer entry, or withdraw
create or replace function public.legal_kb_act(p_id uuid, p_act text, p_other uuid default null) returns text
language plpgsql security definer set search_path = public as $$
declare k public.legal_kb;
begin
  select * into k from public.legal_kb where id = p_id for update;
  if not found or k.company_id not in (select public.legal_dept_cos()) or k.case_id in (select public.legal_hidden_ids()) or k.matter_id in (select public.legal_hidden_ids()) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_act = 'publish' then
    if k.status <> 'draft' then raise exception 'تُنشر المسودة فقط'; end if;
    if k.author_uid = (select auth.uid()) and not public.lg_alone(k.company_id) then raise exception 'ينشر المادة عضو آخر بعد مراجعتها'; end if;
    update public.legal_kb set status = 'published', published_by_name = public.ptw_who(k.company_id), published_at = now(), updated_at = now() where id = k.id and company_id = k.company_id;
  elsif p_act = 'redraft' then
    if k.status <> 'published' then raise exception 'تُعاد المادة المنشورة إلى مسودة فقط'; end if;
    update public.legal_kb set status = 'draft', updated_at = now() where id = k.id and company_id = k.company_id;
  elsif p_act = 'supersede' then
    if k.status <> 'published' then raise exception 'تُستبدل المادة المنشورة فقط'; end if;
    if p_other is null or p_other = k.id or not exists(select 1 from public.legal_kb o where o.id = p_other and o.company_id = k.company_id and o.status = 'published'
        and (o.case_id is null or o.case_id not in (select public.legal_hidden_ids())) and (o.matter_id is null or o.matter_id not in (select public.legal_hidden_ids()))) then raise exception 'اختر المادة المنشورة التي تحل محلها'; end if;
    update public.legal_kb set status = 'superseded', superseded_by = p_other, updated_at = now() where id = k.id and company_id = k.company_id;
  elsif p_act = 'withdraw' then
    if k.status in ('withdrawn') then raise exception 'سُحبت المادة'; end if;
    update public.legal_kb set status = 'withdrawn', updated_at = now() where id = k.id and company_id = k.company_id;
  else
    raise exception 'إجراء غير معروف';
  end if;
  return p_act;
end $$;

-- an answered legal request becomes a draft in the library (the requester's name is not copied)
create or replace function public.legal_kb_from_request(p_request uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.legal_requests; v uuid;
begin
  select * into r from public.legal_requests where id = p_request;
  if not found or r.company_id not in (select public.legal_dept_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status not in ('answered','closed') or length(btrim(coalesce(r.answer, ''))) < 10 then raise exception 'يُنقل الطلب المجاب فقط'; end if;
  if exists(select 1 from public.legal_kb where request_id = r.id and status <> 'withdrawn') then raise exception 'نُقل هذا الطلب إلى المكتبة من قبل'; end if;
  insert into public.legal_kb(company_id, no, title, kind, area, summary, body, request_id, author_name)
  values (r.company_id, public.next_doc_no(r.company_id, 'KB'), left(r.subject, 200), 'opinion', case r.kind when 'contract_review' then 'contracts' else 'other' end,
    left(r.answer, 2000), left(coalesce(r.body || E'\n\n', '') || r.answer, 40000), r.id, public.ptw_who(r.company_id)) returning id into v;
  return v;
end $$;

-- search: every word of the query in the title, summary, text, tags or source (published first, then drafts for the team)
create or replace function public.legal_kb_search(p_company uuid, p_q text, p_kind text default null, p_area text default null, p_all boolean default false) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ws text[];
begin
  if p_company not in (select public.legal_dept_read_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select coalesce(array_agg(w), '{}') into ws from regexp_split_to_table(lower(btrim(coalesce(p_q, ''))), '\s+') w where length(w) >= 2;
  return coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'no', k.no, 'title', k.title, 'kind', k.kind, 'area', k.area, 'summary', left(coalesce(k.summary, k.body), 300),
      'tags', k.tags, 'source', k.source, 'decided_on', k.decided_on, 'status', k.status, 'review_on', k.review_on,
      'hits', (select count(*) from unnest(ws) w where lower(k.title) like '%' || w || '%')) order by k.status <> 'published', k.updated_at desc)
    from public.legal_kb k
   where k.company_id = p_company and (k.case_id is null or k.case_id not in (select public.legal_hidden_ids())) and (k.matter_id is null or k.matter_id not in (select public.legal_hidden_ids()))
     and (p_all or k.status in ('published','draft')) and (p_kind is null or k.kind = p_kind) and (p_area is null or k.area = p_area)
     and not exists(select 1 from unnest(ws) w where position(w in lower(k.title || ' ' || coalesce(k.summary, '') || ' ' || coalesce(k.body, '') || ' ' || array_to_string(k.tags, ' ') || ' ' || coalesce(k.source, ''))) = 0)
   limit 200), '[]');
end $$;

alter table public.legal_kb enable row level security;
drop policy if exists legal_kb_r on public.legal_kb;
create policy legal_kb_r on public.legal_kb for select using (company_id in (select public.legal_dept_read_cos()));

-- the ethical wall of 0307 narrows the new legal tables too: a confidential case or matter is seen only by the people on its list
do $$
declare t text; q text := '(case_id is null or case_id not in (select public.legal_hidden_ids())) and (matter_id is null or matter_id not in (select public.legal_hidden_ids()))';
begin
  foreach t in array array['legal_fee_terms','legal_invoices','legal_kb'] loop
    execute format('drop policy if exists %I on public.%I', t || '_wall', t);
    execute format('create policy %I on public.%I as restrictive for all using (%s) with check (%s)', t || '_wall', t, q, q);
  end loop;
end $$;

-- ================= 12. grants, read-only guard, change log =================
revoke all on public.project_cal_days, public.project_shifts, public.resource_bookings, public.project_budget_versions, public.project_eot_claims, public.project_eot_events,
  public.project_submittals, public.project_itps, public.project_inspections, public.rd_ideas, public.rd_idea_steps, public.rd_grants, public.rd_grant_items,
  public.legal_fee_terms, public.legal_invoices, public.legal_invoice_lines, public.legal_kb from anon, authenticated;
grant select on public.project_cal_days, public.project_shifts, public.resource_bookings, public.project_budget_versions, public.project_eot_claims, public.project_eot_events,
  public.project_submittals, public.project_itps, public.project_inspections, public.rd_ideas, public.rd_idea_steps, public.rd_grants, public.rd_grant_items,
  public.legal_fee_terms, public.legal_invoices, public.legal_invoice_lines, public.legal_kb to authenticated;

do $$
declare t text;
begin
  foreach t in array array['project_cal_days','project_shifts','resource_bookings','project_budget_versions','project_eot_claims','project_eot_events','project_submittals',
    'project_itps','project_inspections','rd_ideas','rd_idea_steps','rd_grants','rd_grant_items','legal_fee_terms','legal_invoices','legal_invoice_lines','legal_kb'] loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
    execute format('drop trigger if exists %I on public.%I', 'audit_' || t, t);
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t);
  end loop;
end $$;
-- the legal records are kept (closed or withdrawn, never deleted), like cases and matters (0307)
drop trigger if exists ab_legal_no_delete on public.legal_invoices;
create trigger ab_legal_no_delete before delete on public.legal_invoices for each row execute function public.legal_no_delete();
drop trigger if exists ab_legal_no_delete on public.legal_kb;
create trigger ab_legal_no_delete before delete on public.legal_kb for each row execute function public.legal_no_delete();

revoke all on function public.project_cal_set(uuid, date, date, text, text), public.project_shift_save(uuid, jsonb), public.project_cal(uuid, date, date),
  public.booking_save(uuid, jsonb), public.booking_act(uuid, text, text), public.resource_find(uuid, jsonb), public.resource_capacity(uuid, date, int),
  public.project_commitments(uuid), public.project_budget_revise(uuid, jsonb, text, jsonb),
  public.eot_save(uuid, jsonb), public.eot_event_add(uuid, jsonb), public.eot_act(uuid, text, jsonb),
  public.submittal_save(uuid, jsonb), public.submittal_act(uuid, text, jsonb), public.itp_save(uuid, jsonb), public.itp_act(uuid, text),
  public.inspection_request(uuid, jsonb), public.inspection_act(uuid, text, jsonb),
  public.rd_idea_submit(uuid, jsonb), public.rd_idea_move(uuid, jsonb), public.rd_grant_save(uuid, jsonb), public.rd_grant_item_save(uuid, jsonb),
  public.rd_grant_item_set(uuid, text, jsonb), public.rd_grant_status(uuid),
  public.legal_terms_save(uuid, jsonb), public.legal_terms_act(uuid, text), public.legal_invoice_save(uuid, jsonb), public.legal_invoice_decide(uuid, jsonb, text, boolean),
  public.legal_kb_save(uuid, jsonb), public.legal_kb_act(uuid, text, uuid), public.legal_kb_from_request(uuid), public.legal_kb_search(uuid, text, text, text, boolean) from public, anon;
grant execute on function public.project_cal_set(uuid, date, date, text, text), public.project_shift_save(uuid, jsonb), public.project_cal(uuid, date, date),
  public.booking_save(uuid, jsonb), public.booking_act(uuid, text, text), public.resource_find(uuid, jsonb), public.resource_capacity(uuid, date, int),
  public.project_commitments(uuid), public.project_budget_revise(uuid, jsonb, text, jsonb),
  public.eot_save(uuid, jsonb), public.eot_event_add(uuid, jsonb), public.eot_act(uuid, text, jsonb),
  public.submittal_save(uuid, jsonb), public.submittal_act(uuid, text, jsonb), public.itp_save(uuid, jsonb), public.itp_act(uuid, text),
  public.inspection_request(uuid, jsonb), public.inspection_act(uuid, text, jsonb),
  public.rd_idea_submit(uuid, jsonb), public.rd_idea_move(uuid, jsonb), public.rd_grant_save(uuid, jsonb), public.rd_grant_item_save(uuid, jsonb),
  public.rd_grant_item_set(uuid, text, jsonb), public.rd_grant_status(uuid),
  public.legal_terms_save(uuid, jsonb), public.legal_terms_act(uuid, text), public.legal_invoice_save(uuid, jsonb), public.legal_invoice_decide(uuid, jsonb, text, boolean),
  public.legal_kb_save(uuid, jsonb), public.legal_kb_act(uuid, text, uuid), public.legal_kb_from_request(uuid), public.legal_kb_search(uuid, text, text, text, boolean) to authenticated;
revoke all on function public.pbv_keep(uuid, text, uuid), public.pbv_trg() from public, anon, authenticated;
notify pgrst, 'reload schema';
