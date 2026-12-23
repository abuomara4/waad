-- 0322 «غير موجودة» — HR, part B (2026-12-23). Eleven capabilities the review found missing:
--   1. long-term incentives and employee share plans: plans, grants, vesting schedules, leavers, exercise / settlement
--   2. a course calendar with room, capacity, self-enrolment, a waiting list and attendance per day
--   3. the wage a profession needs under the localization decisions: the company's own table, entered from the official decision
--      (decision number, date and an official link required, «للتحقق» until a second person checks it), a check on hiring, contracts
--      and offers, and a list of Saudis under the figure with the cost of raising them. No figure is seeded here (owner's rule:
--      never invent a legal figure). It is a COUNTING condition for the localization percentage, not a minimum wage: the law sets none.
--   4. government transactions register (agency, kind, agent, status, due date, documents needed)
--   5. requests from the departments to the government-relations team, followed to the end
--   6. government violations on the establishment: amount, objection, decision, payment (paid ones go to gov_fees as «fine»)
--   7. the agent's phone screen: today's tasks and the documents each needs
--   8. maintenance reports from workers' housing residents
--   9. housing inspection rounds and their minutes (the checklist is the company's own; official requirements are entered from
--      their source, nothing is seeded)
--  10. catering and transport between the housing and the sites (routes, buses, riders, meal plans and meals served)
--  11. a risk assessment per activity / site (hazards, likelihood × severity, controls, residual risk, review date)
-- Rules kept (review of 0319–0321): four eyes through sole_owner_ok (0319), branch scope in every list of staff or money,
-- set-style policies, NULL-safe permission tests.

/* ============================ shared helpers ============================ */
-- HR (owner/admin/hr) or a delegate holding the permission
create or replace function public.hnb_can(p_company uuid, p_perm text) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.hr4_can(p_company, p_perm), false)
$$;
-- a row that carries a branch: the caller sees every branch, or this one is in his scope (no branch = company level, unscoped only)
create or replace function public.hnb_branch_ok(p_company uuid, p_branch uuid) returns boolean language sql stable security definer set search_path = public as $$
  select p_company in (select public.unscoped_cos()) or (p_branch is not null and coalesce(public.branch_ok(p_company, p_branch), false))
$$;
create or replace function public.hnb_txt(p text, p_max int) returns text language sql immutable set search_path = public as $$
  select nullif(left(btrim(coalesce(p, '')), p_max), '')
$$;

/* ============================ 1. long-term incentives and share plans ============================ */
create table if not exists public.lti_plans (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 120),
  kind text not null check (kind in ('cash', 'shares', 'rsu', 'options', 'phantom')),
  unit_value numeric(14,4) not null default 1 check (unit_value >= 0),          -- value of one unit (a share's fair value, 1 for a cash plan)
  pool numeric(16,2) check (pool is null or pool > 0),                          -- units the plan may grant in all
  vest_months int not null check (vest_months between 1 and 120),
  cliff_months int not null default 0 check (cliff_months between 0 and 120),
  every_months int not null default 12 check (every_months in (1, 3, 6, 12)),
  leaver text not null default 'keep_vested' check (leaver in ('lose_all', 'keep_vested', 'pro_rata')),
  condition text check (condition is null or length(condition) <= 2000),        -- performance condition, in words
  note text check (note is null or length(note) <= 2000),
  status text not null default 'draft' check (status in ('draft', 'approved', 'closed')),
  created_by uuid default auth.uid(), created_name text, created_at timestamptz not null default now(),
  approved_by uuid, approved_name text, approved_at timestamptz,
  check (cliff_months <= vest_months)
);
create index if not exists lti_plans_co on public.lti_plans(company_id);
create table if not exists public.lti_grants (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  plan_id uuid not null references public.lti_plans(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  grant_date date not null,
  units numeric(16,2) not null check (units > 0),
  price numeric(14,4) not null default 0 check (price >= 0),                    -- options: the exercise price
  status text not null default 'proposed' check (status in ('proposed', 'approved', 'rejected', 'ended')),
  end_on date, end_units numeric(16,2), end_note text check (end_note is null or length(end_note) <= 500),
  note text check (note is null or length(note) <= 1000),
  created_by uuid default auth.uid(), created_name text, created_at timestamptz not null default now(),
  approved_by uuid, approved_name text, approved_at timestamptz
);
create index if not exists lti_grants_co on public.lti_grants(company_id);
create index if not exists lti_grants_plan on public.lti_grants(plan_id);
create index if not exists lti_grants_emp on public.lti_grants(employee_id);
create table if not exists public.lti_moves (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  grant_id uuid not null references public.lti_grants(id) on delete cascade,
  kind text not null check (kind in ('exercise', 'settle')),
  on_date date not null, units numeric(16,2) not null check (units > 0), amount numeric(14,2) not null default 0 check (amount >= 0),
  ref text check (ref is null or length(ref) <= 120),
  created_by uuid default auth.uid(), created_name text, created_at timestamptz not null default now()
);
create index if not exists lti_moves_grant on public.lti_moves(grant_id);
create index if not exists lti_moves_co on public.lti_moves(company_id);
alter table public.lti_plans enable row level security;
alter table public.lti_grants enable row level security;
alter table public.lti_moves enable row level security;
revoke all on public.lti_plans, public.lti_grants, public.lti_moves from anon, authenticated;
grant select on public.lti_plans, public.lti_grants, public.lti_moves to authenticated;
drop policy if exists lti_plans_r on public.lti_plans;
create policy lti_plans_r on public.lti_plans for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_pay'))
  or id in (select g.plan_id from public.lti_grants g where g.employee_id in (select public.my_emp_ids())));
drop policy if exists lti_grants_r on public.lti_grants;
create policy lti_grants_r on public.lti_grants for select using (employee_id in (select public.my_emp_ids())
  or ((company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_pay')))
      and (company_id in (select public.unscoped_cos()) or employee_id in (select public.scoped_emp_ids()))));
drop policy if exists lti_moves_r on public.lti_moves;
create policy lti_moves_r on public.lti_moves for select using (grant_id in (select g.id from public.lti_grants g));   -- the grant's own rule

-- units vested on a day: nothing before the cliff, then the months served counted in whole steps, all at the end of the period
create or replace function public.lti_vest_at(p_units numeric, p_grant date, p_vest int, p_cliff int, p_every int, p_day date, p_whole boolean) returns numeric
language sql immutable set search_path = public as $$
  select case when p_day is null or p_day < p_grant then 0::numeric else (
    select case when mo < p_cliff then 0::numeric when mo >= p_vest then p_units
                when p_whole then floor(p_units * ((mo / p_every) * p_every) / p_vest)
                else round(p_units * ((mo / p_every) * p_every) / p_vest, 2) end
      from (select (extract(year from age(p_day, p_grant)) * 12 + extract(month from age(p_day, p_grant)))::int mo) m) end
$$;
-- a grant's vested units on a day (an ended grant keeps what was fixed when it ended)
create or replace function public.lti_vested(p_grant uuid, p_day date) returns numeric language sql stable security definer set search_path = public as $$
  select case when g.status = 'ended' and p_day >= g.end_on then coalesce(g.end_units, 0)
              when g.status in ('approved', 'ended') then public.lti_vest_at(g.units, g.grant_date, p.vest_months, p.cliff_months, p.every_months, p_day, p.kind <> 'cash' and p.kind <> 'phantom')
              else 0 end
    from public.lti_grants g join public.lti_plans p on p.id = g.plan_id where g.id = p_grant
$$;

create or replace function public.lti_plan_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; r public.lti_plans;
begin
  if not public.hnb_can(p_company, 'hr_pay') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.need_all_branches(p_company);   -- a plan is company-wide
  if coalesce(p->>'kind', '') not in ('cash', 'shares', 'rsu', 'options', 'phantom') then raise exception 'نوع الخطة غير صحيح'; end if;
  if coalesce(p->>'vest_months', '') !~ '^[0-9]{1,3}$' or coalesce(nullif(p->>'cliff_months', ''), '0') !~ '^[0-9]{1,3}$' then raise exception 'مدة الاستحقاق بالأشهر'; end if;
  if v is not null then
    select * into r from public.lti_plans where id = v and company_id = p_company for update;
    if r.id is null then raise exception 'الخطة غير موجودة'; end if;
    if r.status <> 'draft' then raise exception 'تُعدَّل الخطة قبل اعتمادها فقط'; end if;
    update public.lti_plans set name = btrim(p->>'name'), kind = p->>'kind', unit_value = coalesce(nullif(p->>'unit_value', '')::numeric, 1), pool = nullif(p->>'pool', '')::numeric,
      vest_months = (p->>'vest_months')::int, cliff_months = coalesce(nullif(p->>'cliff_months', '')::int, 0), every_months = coalesce(nullif(p->>'every_months', '')::int, 12),
      leaver = coalesce(nullif(p->>'leaver', ''), 'keep_vested'), condition = public.hnb_txt(p->>'condition', 2000), note = public.hnb_txt(p->>'note', 2000) where id = v;
    return v;
  end if;
  insert into public.lti_plans(company_id, name, kind, unit_value, pool, vest_months, cliff_months, every_months, leaver, condition, note, created_name)
  values (p_company, btrim(p->>'name'), p->>'kind', coalesce(nullif(p->>'unit_value', '')::numeric, 1), nullif(p->>'pool', '')::numeric, (p->>'vest_months')::int,
          coalesce(nullif(p->>'cliff_months', '')::int, 0), coalesce(nullif(p->>'every_months', '')::int, 12), coalesce(nullif(p->>'leaver', ''), 'keep_vested'),
          public.hnb_txt(p->>'condition', 2000), public.hnb_txt(p->>'note', 2000), public.signer_name(p_company))
  returning id into v;
  return v;
end $$;
-- approve (owner/admin, four eyes) or close a plan (no new grants; existing ones keep vesting)
create or replace function public.lti_plan_act(p_id uuid, p_act text) returns void language plpgsql security definer set search_path = public as $$
declare r public.lti_plans;
begin
  select * into r from public.lti_plans where id = p_id for update;
  if r.id is null or not coalesce(public.has_role(r.company_id, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.need_all_branches(r.company_id);
  if p_act = 'approve' then
    if r.status <> 'draft' then raise exception 'الخطة معتمدة أو مغلقة'; end if;
    if r.created_by is not distinct from (select auth.uid()) and not public.sole_owner_ok(r.company_id, array['owner','admin']) then raise exception 'يعتمد الخطة شخص غير من أعدّها'; end if;
    update public.lti_plans set status = 'approved', approved_by = (select auth.uid()), approved_name = public.signer_name(r.company_id), approved_at = now() where id = p_id;
  elsif p_act = 'close' then
    if r.status <> 'approved' then raise exception 'تُغلق الخطة المعتمدة فقط'; end if;
    update public.lti_plans set status = 'closed' where id = p_id;
  else raise exception 'إجراء غير معروف'; end if;
end $$;
create or replace function public.lti_grant_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare pl public.lti_plans; v uuid; em uuid := nullif(p->>'employee_id', '')::uuid; u numeric; used numeric;
begin
  if not public.hnb_can(p_company, 'hr_pay') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  -- the plan row is locked: two grants at the same time cannot both pass the pool check
  select * into pl from public.lti_plans where id = nullif(p->>'plan_id', '')::uuid and company_id = p_company for update;
  if pl.id is null then raise exception 'الخطة غير موجودة'; end if;
  if pl.status <> 'approved' then raise exception 'تُمنح الحصص من خطة معتمدة فقط'; end if;
  if em is null or not coalesce(public.hr4_emp_ok(p_company, em), false) then raise exception 'الموظف غير موجود أو خارج فروعك'; end if;
  if exists(select 1 from public.employees where id = em and end_date is not null and end_date < public.riyadh_today()) then raise exception 'انتهت خدمة الموظف'; end if;
  if coalesce(p->>'units', '') !~ '^[0-9]{1,12}(\.[0-9]{1,2})?$' or (p->>'units')::numeric <= 0 then raise exception 'عدد الوحدات رقم موجب'; end if;
  if coalesce(p->>'grant_date', '') = '' then raise exception 'تاريخ المنح مطلوب'; end if;
  u := (p->>'units')::numeric;
  -- live grants count in full, an ended grant only for the units it kept (the forfeited ones return to the pool); rejected/void never
  select coalesce(sum(case when status = 'ended' then coalesce(end_units, 0) else units end), 0) into used from public.lti_grants where plan_id = pl.id and status in ('proposed', 'approved', 'ended');
  if pl.pool is not null and used + u > pl.pool then raise exception 'يتجاوز رصيد الخطة: المتبقي %', pl.pool - used; end if;
  insert into public.lti_grants(company_id, plan_id, employee_id, grant_date, units, price, note, created_name)
  values (p_company, pl.id, em, (p->>'grant_date')::date, u, coalesce(nullif(p->>'price', '')::numeric, 0), public.hnb_txt(p->>'note', 1000), public.signer_name(p_company))
  returning id into v;
  return v;
end $$;
-- approve / reject a proposed grant: owner/admin, never who proposed it nor the grantee himself
create or replace function public.lti_grant_decide(p_id uuid, p_ok boolean) returns void language plpgsql security definer set search_path = public as $$
declare g public.lti_grants;
begin
  select * into g from public.lti_grants where id = p_id for update;
  if g.id is null or not coalesce(public.has_role(g.company_id, array['owner','admin']), false) or not coalesce(public.hr4_emp_ok(g.company_id, g.employee_id), false) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if g.status <> 'proposed' then raise exception 'قُرّرت الحصة من قبل'; end if;
  if g.employee_id = coalesce(public.my_employee(g.company_id), '00000000-0000-0000-0000-000000000000'::uuid) then raise exception 'لا يعتمد أحد حصته بنفسه'; end if;
  if g.created_by is not distinct from (select auth.uid()) and not public.sole_owner_ok(g.company_id, array['owner','admin']) then raise exception 'يعتمد الحصة شخص غير من اقترحها'; end if;
  update public.lti_grants set status = case when p_ok then 'approved' else 'rejected' end, approved_by = (select auth.uid()), approved_name = public.signer_name(g.company_id), approved_at = now() where id = p_id;
end $$;
-- the employee leaves (or the grant is stopped): what he keeps follows the plan's leaver rule, fixed now
create or replace function public.lti_grant_end(p_id uuid, p_on date, p_note text) returns numeric language plpgsql security definer set search_path = public as $$
declare g public.lti_grants; pl public.lti_plans; k numeric; mo int; done numeric;
begin
  select * into g from public.lti_grants where id = p_id for update;
  if g.id is null or not public.hnb_can(g.company_id, 'hr_pay') or not coalesce(public.hr4_emp_ok(g.company_id, g.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if g.status <> 'approved' then raise exception 'تُنهى الحصة المعتمدة فقط'; end if;
  if p_on is null or p_on < g.grant_date then raise exception 'تاريخ الانتهاء قبل المنح'; end if;
  select * into pl from public.lti_plans where id = g.plan_id;
  select coalesce(sum(units), 0) into done from public.lti_moves where grant_id = p_id;
  mo := (extract(year from age(p_on, g.grant_date)) * 12 + extract(month from age(p_on, g.grant_date)))::int;
  k := case pl.leaver when 'lose_all' then 0
         when 'keep_vested' then public.lti_vest_at(g.units, g.grant_date, pl.vest_months, pl.cliff_months, pl.every_months, p_on, pl.kind not in ('cash', 'phantom'))
         else case when pl.kind in ('cash', 'phantom') then round(g.units * least(mo, pl.vest_months) / pl.vest_months, 2) else floor(g.units * least(mo, pl.vest_months) / pl.vest_months) end end;
  k := greatest(k, done);   -- what was already exercised or paid stays
  update public.lti_grants set status = 'ended', end_on = p_on, end_units = k, end_note = public.hnb_txt(p_note, 500) where id = p_id;
  return k;
end $$;
-- an exercise (options) or a settlement (shares delivered / cash paid) out of the vested units
create or replace function public.lti_move_add(p_grant uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare g public.lti_grants; pl public.lti_plans; v uuid; u numeric; done numeric; d date := coalesce(nullif(p->>'on_date', '')::date, public.riyadh_today());
begin
  select * into g from public.lti_grants where id = p_grant for update;
  if g.id is null or not public.hnb_can(g.company_id, 'hr_pay') or not coalesce(public.hr4_emp_ok(g.company_id, g.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if g.employee_id = coalesce(public.my_employee(g.company_id), '00000000-0000-0000-0000-000000000000'::uuid) then raise exception 'لا يسجّل أحد صرف حصته بنفسه'; end if;
  select * into pl from public.lti_plans where id = g.plan_id;
  if coalesce(p->>'kind', '') not in ('exercise', 'settle') or (p->>'kind' = 'exercise' and pl.kind <> 'options') then raise exception 'الممارسة لخطط الخيارات فقط'; end if;
  if coalesce(p->>'units', '') !~ '^[0-9]{1,12}(\.[0-9]{1,2})?$' or (p->>'units')::numeric <= 0 then raise exception 'عدد الوحدات رقم موجب'; end if;
  u := (p->>'units')::numeric;
  select coalesce(sum(units), 0) into done from public.lti_moves where grant_id = p_grant;
  if u + done > public.lti_vested(p_grant, d) then raise exception 'أكثر من المستحق: المتاح %', public.lti_vested(p_grant, d) - done; end if;
  insert into public.lti_moves(company_id, grant_id, kind, on_date, units, amount, ref, created_name)
  values (g.company_id, p_grant, p->>'kind', d, u, coalesce(nullif(p->>'amount', '')::numeric, case when p->>'kind' = 'exercise' then round(u * g.price, 2) else round(u * pl.unit_value, 2) end),
          public.hnb_txt(p->>'ref', 120), public.signer_name(g.company_id))
  returning id into v;
  return v;
end $$;
-- the register on a day: every grant the caller may see, vested / unvested / used, value at the plan's unit value (options: the gain over the price)
create or replace function public.lti_register(p_company uuid, p_day date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d date := coalesce(p_day, public.riyadh_today());
begin
  if not public.hnb_can(p_company, 'hr_pay') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(x order by x->>'name', x->>'plan') from (
    select jsonb_build_object('id', g.id, 'plan_id', p.id, 'plan', p.name, 'kind', p.kind, 'emp', e.id, 'no', e.emp_no, 'name', e.full_name, 'branch', e.branch_id,
      'grant_date', g.grant_date, 'units', g.units, 'price', g.price, 'status', g.status, 'vested', v.vested, 'used', coalesce(m.used, 0),
      'unvested', case when g.status = 'approved' then g.units - v.vested else 0 end,
      'value', round(v.vested * case when p.kind = 'options' then greatest(p.unit_value - g.price, 0) else p.unit_value end, 2),
      'unvested_value', round(case when g.status = 'approved' then g.units - v.vested else 0 end * case when p.kind = 'options' then greatest(p.unit_value - g.price, 0) else p.unit_value end, 2),
      'leaver', g.status = 'approved' and e.end_date is not null and e.end_date <= d, 'end_date', e.end_date, 'end_on', g.end_on, 'created_name', g.created_name, 'approved_name', g.approved_name) x
      from public.lti_grants g join public.lti_plans p on p.id = g.plan_id join public.employees e on e.id = g.employee_id
      left join lateral (select coalesce(public.lti_vested(g.id, d), 0) vested) v on true
      left join lateral (select sum(mv.units) used from public.lti_moves mv where mv.grant_id = g.id and mv.on_date <= d) m on true
     where g.company_id = p_company and g.status <> 'rejected' and (p_company in (select public.unscoped_cos()) or coalesce(public.emp_branch_ok(p_company, e.id), false))) z), '[]'::jsonb);
end $$;
-- the employee's own grants with the plan's terms (the schedule is drawn on the screen from the same terms)
create or replace function public.my_lti(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'plan', p.name, 'kind', p.kind, 'unit_value', p.unit_value, 'vest_months', p.vest_months, 'cliff_months', p.cliff_months,
      'every_months', p.every_months, 'leaver', p.leaver, 'condition', p.condition, 'grant_date', g.grant_date, 'units', g.units, 'price', g.price, 'status', g.status, 'end_on', g.end_on,
      'vested', coalesce(public.lti_vested(g.id, public.riyadh_today()), 0), 'used', (select coalesce(sum(units), 0) from public.lti_moves where grant_id = g.id)) order by g.grant_date), '[]'::jsonb)
    from public.lti_grants g join public.lti_plans p on p.id = g.plan_id
   where g.company_id = p_company and g.employee_id = public.my_employee(p_company) and g.status in ('approved', 'ended')
$$;

/* ============================ 2. course calendar: room, capacity, enrolment, waiting list, attendance ============================ */
alter table public.trainings add column if not exists room text check (room is null or length(room) <= 120);
alter table public.trainings add column if not exists capacity int check (capacity is null or capacity between 1 and 5000);
alter table public.trainings add column if not exists self_enroll boolean not null default false;
alter table public.trainings add column if not exists enroll_until date;
alter table public.trainings add column if not exists start_time time;
alter table public.trainings add column if not exists end_time time;
alter table public.trainings add column if not exists min_attend int not null default 80 check (min_attend between 0 and 100);   -- the company's own pass mark
alter table public.trainings add column if not exists branch_id uuid references public.branches(id) on delete set null;
create index if not exists trainings_branch_id_fk on public.trainings(branch_id);
create table if not exists public.train_bookings (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  training_id uuid not null references public.trainings(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  status text not null check (status in ('seat', 'wait', 'out', 'refused')),
  at timestamptz not null default now(), changed_at timestamptz, by_name text
);
create unique index if not exists train_bookings_live on public.train_bookings(training_id, employee_id) where status in ('seat', 'wait');
create index if not exists train_bookings_co on public.train_bookings(company_id);
create index if not exists train_bookings_emp on public.train_bookings(employee_id);
create table if not exists public.train_marks (
  company_id uuid not null references public.companies(id) on delete cascade,
  training_id uuid not null references public.trainings(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  day date not null, present boolean not null, by_name text, at timestamptz not null default now(),
  primary key (training_id, employee_id, day)
);
create index if not exists train_marks_co on public.train_marks(company_id);
create index if not exists train_marks_emp on public.train_marks(employee_id);
alter table public.train_bookings enable row level security;
alter table public.train_marks enable row level security;
revoke all on public.train_bookings, public.train_marks from anon, authenticated;
grant select on public.train_bookings, public.train_marks to authenticated;
drop policy if exists train_bookings_r on public.train_bookings;
create policy train_bookings_r on public.train_bookings for select using (employee_id in (select public.my_emp_ids())
  or ((company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_train')))
      and (company_id in (select public.unscoped_cos()) or employee_id in (select public.scoped_emp_ids()))));
drop policy if exists train_marks_r on public.train_marks;
create policy train_marks_r on public.train_marks for select using (employee_id in (select public.my_emp_ids())
  or ((company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_train')))
      and (company_id in (select public.unscoped_cos()) or employee_id in (select public.scoped_emp_ids()))));

-- a withdrawal is kept as a status (never a deleted row): the attendee who withdrew holds no seat and earns nothing from the course
alter table public.training_attendees drop constraint if exists training_attendees_status_check;
alter table public.training_attendees add constraint training_attendees_status_check check (status in ('enrolled','completed','no_show','withdrawn'));
create or replace function public.train_used(p_training uuid) returns int language sql stable security definer set search_path = public as $$
  select count(*)::int from public.training_attendees where training_id = p_training and status not in ('no_show', 'withdrawn')
$$;
-- the earlier training functions (0297) leave the withdrawn out like those who did not attend
do $p$
declare f regprocedure; src text;
begin
  foreach f in array array['public.training_feedback(uuid, int, int, text)'::regprocedure, 'public.training_cost_report(uuid, int)'::regprocedure] loop
    src := pg_get_functiondef(f);
    if position('status <> ''no_show''' in src) = 0 then raise exception '0322: text not found in %', f; end if;
    execute replace(src, 'status <> ''no_show''', 'status not in (''no_show'', ''withdrawn'')');
  end loop;
  src := pg_get_functiondef('public.training_scores_set(uuid, uuid, numeric, numeric)'::regprocedure);
  if position('where training_id = p_training and employee_id = p_emp)' in src) = 0 then raise exception '0322: text not found in training_scores_set'; end if;
  execute replace(src, 'where training_id = p_training and employee_id = p_emp)', 'where training_id = p_training and employee_id = p_emp and status <> ''withdrawn'')');
end $p$;
-- the calendar between two days: HR (or a training delegate) sees every course, an employee the open ones of his branch and his own
create or replace function public.train_cal(p_company uuid, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare hr boolean := public.hnb_can(p_company, 'hr_train'); me uuid := public.my_employee(p_company); mb uuid;
begin
  if not (hr or me is not null) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 400 then raise exception 'الفترة حتى 400 يوم'; end if;
  select branch_id into mb from public.employees where id = me;
  return coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'title', t.title, 'title_en', t.title_en, 'provider', t.provider, 'location', t.location, 'room', t.room,
      'start', t.start_date, 'end', coalesce(t.end_date, t.start_date), 'from_t', t.start_time, 'to_t', t.end_time, 'hours', t.hours, 'capacity', t.capacity,
      'used', public.train_used(t.id), 'waiting', (select count(*) from public.train_bookings b where b.training_id = t.id and b.status = 'wait'),
      'self', t.self_enroll, 'until', t.enroll_until, 'branch', t.branch_id, 'cost', case when hr then t.cost end,
      'mine', (select a.status from public.training_attendees a where a.training_id = t.id and a.employee_id = me and a.status <> 'withdrawn'),
      'wait_pos', (select count(*) + 1 from public.train_bookings w, public.train_bookings b where b.training_id = t.id and b.employee_id = me and b.status = 'wait'
                     and w.training_id = t.id and w.status = 'wait' and w.at < b.at),
      'waiting_me', exists(select 1 from public.train_bookings b where b.training_id = t.id and b.employee_id = me and b.status = 'wait')) order by t.start_date, t.start_time)
    from public.trainings t
   where t.company_id = p_company and t.start_date <= p_to and coalesce(t.end_date, t.start_date) >= p_from
     and (hr or exists(select 1 from public.training_attendees a where a.training_id = t.id and a.employee_id = me)
          or (t.self_enroll and (t.branch_id is null or t.branch_id = mb)))), '[]'::jsonb);
end $$;
-- the employee books a seat himself; a full course puts him on the waiting list (first come, first served)
create or replace function public.train_enroll(p_training uuid) returns text language plpgsql security definer set search_path = public as $$
declare t public.trainings; me uuid; mb uuid;
begin
  select * into t from public.trainings where id = p_training for update;   -- one booking at a time per course: the capacity holds
  if t.id is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  me := public.my_employee(t.company_id);
  if me is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select branch_id into mb from public.employees where id = me and (end_date is null or end_date >= public.riyadh_today());
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not t.self_enroll or (t.branch_id is not null and t.branch_id is distinct from mb) then raise exception 'التسجيل في هذه الدورة عن طريق الموارد البشرية'; end if;
  if t.start_date <= public.riyadh_today() or (t.enroll_until is not null and t.enroll_until < public.riyadh_today()) then raise exception 'أُغلق التسجيل في الدورة'; end if;
  if exists(select 1 from public.training_attendees where training_id = p_training and employee_id = me and status <> 'withdrawn') then raise exception 'أنت مسجل في الدورة'; end if;
  if exists(select 1 from public.train_bookings where training_id = p_training and employee_id = me and status = 'wait') then raise exception 'أنت في قائمة الانتظار'; end if;
  if t.capacity is null or public.train_used(p_training) < t.capacity then
    insert into public.training_attendees(training_id, employee_id, company_id) values (p_training, me, t.company_id)
      on conflict (training_id, employee_id) do update set status = 'enrolled' where training_attendees.status = 'withdrawn';   -- back after a withdrawal
    insert into public.train_bookings(company_id, training_id, employee_id, status, by_name) values (t.company_id, p_training, me, 'seat', public.signer_name(t.company_id));
    return 'seat';
  end if;
  insert into public.train_bookings(company_id, training_id, employee_id, status, by_name) values (t.company_id, p_training, me, 'wait', public.signer_name(t.company_id));
  return 'wait';
end $$;
-- the first on the waiting list takes a freed seat
create or replace function public.train_promote(p_training uuid) returns uuid language plpgsql security definer set search_path = public as $$
declare t public.trainings; b public.train_bookings;
begin
  select * into t from public.trainings where id = p_training;
  if t.capacity is not null and public.train_used(p_training) >= t.capacity then return null; end if;
  select * into b from public.train_bookings where training_id = p_training and status = 'wait' order by at limit 1 for update;
  if b.id is null then return null; end if;
  update public.train_bookings set status = 'seat', changed_at = now() where id = b.id;
  insert into public.training_attendees(training_id, employee_id, company_id) values (p_training, b.employee_id, t.company_id)
    on conflict (training_id, employee_id) do update set status = 'enrolled' where training_attendees.status = 'withdrawn';
  return b.employee_id;
end $$;
-- the employee withdraws before the course starts; the next on the waiting list takes the seat
create or replace function public.train_withdraw(p_training uuid) returns void language plpgsql security definer set search_path = public as $$
declare t public.trainings; me uuid;
begin
  select * into t from public.trainings where id = p_training for update;
  if t.id is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  me := public.my_employee(t.company_id);
  if me is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t.start_date <= public.riyadh_today() then raise exception 'بدأت الدورة: تواصل مع الموارد البشرية'; end if;
  if not exists(select 1 from public.train_bookings where training_id = p_training and employee_id = me and status in ('seat', 'wait'))
     and not exists(select 1 from public.training_attendees where training_id = p_training and employee_id = me and status <> 'withdrawn') then raise exception 'لست مسجلا في الدورة'; end if;
  update public.training_attendees set status = 'withdrawn' where training_id = p_training and employee_id = me and status = 'enrolled';   -- kept, never deleted
  update public.train_bookings set status = 'out', changed_at = now() where training_id = p_training and employee_id = me and status in ('seat', 'wait');
  if not exists(select 1 from public.train_bookings where training_id = p_training and employee_id = me and status = 'out') then
    insert into public.train_bookings(company_id, training_id, employee_id, status, by_name, changed_at) values (t.company_id, p_training, me, 'out', public.signer_name(t.company_id), now()); end if;
  perform public.train_promote(p_training);
end $$;
-- HR on the waiting list: give the seat now (over the capacity if HR decides so) or refuse
create or replace function public.train_wait_act(p_training uuid, p_emp uuid, p_act text) returns void language plpgsql security definer set search_path = public as $$
declare t public.trainings;
begin
  select * into t from public.trainings where id = p_training for update;
  if t.id is null or not public.hnb_can(t.company_id, 'hr_train') or not coalesce(public.hr4_emp_ok(t.company_id, p_emp), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.train_bookings where training_id = p_training and employee_id = p_emp and status = 'wait') then raise exception 'ليس في قائمة الانتظار'; end if;
  if p_act = 'seat' then
    update public.train_bookings set status = 'seat', changed_at = now(), by_name = public.signer_name(t.company_id) where training_id = p_training and employee_id = p_emp and status = 'wait';
    insert into public.training_attendees(training_id, employee_id, company_id) values (p_training, p_emp, t.company_id)
      on conflict (training_id, employee_id) do update set status = 'enrolled' where training_attendees.status = 'withdrawn';
  elsif p_act = 'refuse' then
    update public.train_bookings set status = 'refused', changed_at = now(), by_name = public.signer_name(t.company_id) where training_id = p_training and employee_id = p_emp and status = 'wait';
  else raise exception 'إجراء غير معروف'; end if;
end $$;
-- attendance of one day of the course
create or replace function public.train_mark(p_training uuid, p_day date, p_present uuid[], p_absent uuid[]) returns int language plpgsql security definer set search_path = public as $$
declare t public.trainings; e uuid; n int := 0; nm text;
begin
  select * into t from public.trainings where id = p_training;
  if t.id is null or not public.hnb_can(t.company_id, 'hr_train') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_day is null or p_day < t.start_date or p_day > coalesce(t.end_date, t.start_date) or p_day > public.riyadh_today() then raise exception 'اليوم خارج أيام الدورة أو في المستقبل'; end if;
  nm := public.signer_name(t.company_id);
  foreach e in array coalesce(p_present, '{}') || coalesce(p_absent, '{}') loop
    if not exists(select 1 from public.training_attendees where training_id = p_training and employee_id = e and status <> 'withdrawn') or not coalesce(public.hr4_emp_ok(t.company_id, e), false) then
      raise exception 'الموظف ليس من المسجلين في الدورة'; end if;
    insert into public.train_marks(company_id, training_id, employee_id, day, present, by_name) values (t.company_id, p_training, e, p_day, e = any(coalesce(p_present, '{}')), nm)
    on conflict (training_id, employee_id, day) do update set present = excluded.present, by_name = excluded.by_name, at = now();
    n := n + 1;
  end loop;
  return n;
end $$;
-- close the course: who attended the course's pass mark of the marked days completes it, the others did not attend
create or replace function public.train_close(p_training uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare t public.trainings; days int; c int := 0; ns int := 0;
begin
  select * into t from public.trainings where id = p_training for update;
  if t.id is null or not public.hnb_can(t.company_id, 'hr_train') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.need_all_branches(t.company_id);   -- closes every attendee's record
  select count(distinct day) into days from public.train_marks where training_id = p_training;
  if days = 0 then raise exception 'سجّل الحضور ليوم واحد على الأقل'; end if;
  with pct as (select a.employee_id, coalesce((select count(*) filter (where m.present) from public.train_marks m where m.training_id = p_training and m.employee_id = a.employee_id), 0) * 100.0 / days p
                 from public.training_attendees a where a.training_id = p_training and a.status = 'enrolled'),
       up as (update public.training_attendees a set status = case when pct.p >= t.min_attend then 'completed' else 'no_show' end
                from pct where a.training_id = p_training and a.employee_id = pct.employee_id returning a.status)
  select count(*) filter (where status = 'completed'), count(*) filter (where status = 'no_show') into c, ns from up;
  return jsonb_build_object('days', days, 'completed', c, 'no_show', ns);
end $$;

/* ============================ 3. the wage a profession needs under the localization decisions ============================ */
create table if not exists public.prof_wage_rules (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  profession text not null check (length(btrim(profession)) between 2 and 150),
  occ_code text check (occ_code is null or length(occ_code) <= 20),                -- the Saudi classification of occupations code, as in the decision
  titles text[] not null default '{}' check (cardinality(titles) <= 60),           -- the company's job titles that belong to this profession
  min_wage numeric(12,2) not null check (min_wage > 0),
  wage_basis text not null default 'gosi' check (wage_basis in ('gosi', 'gross')), -- what the decision compares: the GOSI wage (basic + housing) or the whole wage
  loc_pct numeric(5,2) check (loc_pct is null or loc_pct between 0 and 100),
  min_staff int check (min_staff is null or min_staff >= 0),                       -- the percentage applies from this many workers in the profession
  from_date date not null, until_date date,
  decision_no text not null check (length(btrim(decision_no)) between 1 and 60), decision_date date,
  source_url text not null check (source_url ~ '^https://[^ ]{4,}$' and length(source_url) <= 400),
  note text check (note is null or length(note) <= 1000),
  status text not null default 'active' check (status in ('active', 'retired')),
  created_by uuid default auth.uid(), created_name text, created_at timestamptz not null default now(),
  verified_by uuid, verified_name text, verified_at timestamptz,
  check (until_date is null or until_date >= from_date)
);
create index if not exists prof_wage_rules_co on public.prof_wage_rules(company_id);
alter table public.prof_wage_rules enable row level security;
revoke all on public.prof_wage_rules from anon, authenticated;
grant select on public.prof_wage_rules to authenticated;
drop policy if exists prof_wage_rules_r on public.prof_wage_rules;
create policy prof_wage_rules_r on public.prof_wage_rules for select using (company_id in (select public.role_cos(array['owner','admin','hr']))
  or company_id in (select public.perm_cos('hr_emp')) or company_id in (select public.perm_cos('hr_recruit')) or company_id in (select public.perm_cos('hr_pay')));

create or replace function public.prof_rule_of(p_company uuid, p_title text, p_day date) returns public.prof_wage_rules language sql stable security definer set search_path = public as $$
  select r.* from public.prof_wage_rules r
   where r.company_id = p_company and r.status = 'active' and r.from_date <= p_day and (r.until_date is null or r.until_date >= p_day)
     and (lower(btrim(p_title)) = lower(btrim(r.profession)) or lower(btrim(p_title)) in (select lower(btrim(x)) from unnest(r.titles) x))
   order by r.from_date desc limit 1
$$;
create or replace function public.prof_rule_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; ts text[];
begin
  if not public.hnb_can(p_company, 'hr_emp') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(p->>'min_wage', '') !~ '^[0-9]{1,7}(\.[0-9]{1,2})?$' or (p->>'min_wage')::numeric <= 0 then raise exception 'الأجر رقم موجب'; end if;
  if coalesce(p->>'source_url', '') !~ '^https://[^ ]{4,}$' or length(p->>'source_url') > 400 then raise exception 'رابط المصدر الرسمي مطلوب ويبدأ بـ https://'; end if;
  if public.hnb_txt(p->>'decision_no', 60) is null then raise exception 'رقم القرار مطلوب'; end if;
  select coalesce(array_agg(distinct btrim(x)) filter (where length(btrim(x)) >= 2), '{}') into ts from jsonb_array_elements_text(coalesce(p->'titles', '[]')) x;
  if v is null then
    insert into public.prof_wage_rules(company_id, profession, occ_code, titles, min_wage, wage_basis, loc_pct, min_staff, from_date, until_date, decision_no, decision_date, source_url, note, created_name)
    values (p_company, btrim(p->>'profession'), public.hnb_txt(p->>'occ_code', 20), ts, (p->>'min_wage')::numeric, coalesce(nullif(p->>'wage_basis', ''), 'gosi'), nullif(p->>'loc_pct', '')::numeric,
            nullif(p->>'min_staff', '')::int, (p->>'from_date')::date, nullif(p->>'until_date', '')::date, btrim(p->>'decision_no'), nullif(p->>'decision_date', '')::date, p->>'source_url',
            public.hnb_txt(p->>'note', 1000), public.signer_name(p_company))
    returning id into v;
  else
    -- a change needs a fresh check by a second person
    update public.prof_wage_rules set profession = btrim(p->>'profession'), occ_code = public.hnb_txt(p->>'occ_code', 20), titles = ts, min_wage = (p->>'min_wage')::numeric,
      wage_basis = coalesce(nullif(p->>'wage_basis', ''), 'gosi'), loc_pct = nullif(p->>'loc_pct', '')::numeric, min_staff = nullif(p->>'min_staff', '')::int, from_date = (p->>'from_date')::date,
      until_date = nullif(p->>'until_date', '')::date, decision_no = btrim(p->>'decision_no'), decision_date = nullif(p->>'decision_date', '')::date, source_url = p->>'source_url',
      note = public.hnb_txt(p->>'note', 1000), created_by = (select auth.uid()), created_name = public.signer_name(p_company), verified_by = null, verified_name = null, verified_at = null
     where id = v and company_id = p_company and status = 'active';
    if not found then raise exception 'القاعدة غير موجودة'; end if;
  end if;
  return v;
end $$;
-- checked against the official decision by someone other than who entered it (the owner alone in a one-manager company)
create or replace function public.prof_rule_act(p_id uuid, p_act text) returns void language plpgsql security definer set search_path = public as $$
declare r public.prof_wage_rules;
begin
  select * into r from public.prof_wage_rules where id = p_id for update;
  if r.id is null or not public.hnb_can(r.company_id, 'hr_emp') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_act = 'verify' then
    if r.created_by is not distinct from (select auth.uid()) and not public.sole_owner_ok(r.company_id, array['owner','admin','hr']) then raise exception 'يتحقق من القاعدة شخص غير من أدخلها'; end if;
    update public.prof_wage_rules set verified_by = (select auth.uid()), verified_name = public.signer_name(r.company_id), verified_at = now() where id = p_id;
  elsif p_act = 'retire' then update public.prof_wage_rules set status = 'retired' where id = p_id;
  else raise exception 'إجراء غير معروف'; end if;
end $$;
-- the check on hiring, a contract or an offer: is the wage under the figure the profession needs (counted for Saudis only)
create or replace function public.prof_wage_check(p_company uuid, p_title text, p_basic numeric, p_housing numeric, p_total numeric, p_saudi boolean) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r public.prof_wage_rules; w numeric;
begin
  if not (public.hnb_can(p_company, 'hr_emp') or public.hnb_can(p_company, 'hr_recruit') or public.hnb_can(p_company, 'hr_pay')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  r := public.prof_rule_of(p_company, coalesce(p_title, ''), public.riyadh_today());
  if r.id is null then return jsonb_build_object('found', false); end if;
  w := case when r.wage_basis = 'gosi' then coalesce(p_basic, 0) + coalesce(p_housing, 0) else coalesce(p_total, coalesce(p_basic, 0) + coalesce(p_housing, 0)) end;
  return jsonb_build_object('found', true, 'id', r.id, 'profession', r.profession, 'floor', r.min_wage, 'basis', r.wage_basis, 'wage', w, 'applies', coalesce(p_saudi, false),
    'below', coalesce(p_saudi, false) and w < r.min_wage, 'gap', greatest(r.min_wage - w, 0), 'verified', r.verified_at is not null, 'decision_no', r.decision_no, 'source_url', r.source_url, 'pct', r.loc_pct);
end $$;
-- Saudis on the job under their profession's figure, with the cost of raising them, and each profession's count against its percentage
create or replace function public.prof_wage_report(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today();
begin
  if not public.hnb_can(p_company, 'hr_pay') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (with emp as (
      select e.id, e.emp_no, e.full_name, e.job_title, e.is_saudi, e.branch_id, e.basic, e.housing, e.transport, r.id rid, r.profession, r.min_wage, r.wage_basis, r.loc_pct, r.min_staff,
             r.verified_at is not null verified,
             case when r.wage_basis = 'gosi' then e.basic + e.housing else e.basic + e.housing + e.transport + coalesce((select sum(x.amount) from public.employee_allowances x where x.employee_id = e.id
                    and x.start_on <= td and (x.end_on is null or x.end_on >= td)), 0) end wage
        from public.employees e cross join lateral (select * from public.prof_rule_of(p_company, coalesce(e.job_title, ''), td)) r
       where e.company_id = p_company and e.hire_date <= td and (e.end_date is null or e.end_date >= td) and r.id is not null
         and (p_company in (select public.unscoped_cos()) or coalesce(public.emp_branch_ok(p_company, e.id), false)))
    select jsonb_build_object(
      'below', coalesce((select jsonb_agg(jsonb_build_object('emp', id, 'no', emp_no, 'name', full_name, 'title', job_title, 'profession', profession, 'wage', wage, 'floor', min_wage,
          'gap', min_wage - wage, 'yearly', round((min_wage - wage) * 12, 2), 'verified', verified, 'branch', branch_id) order by profession, full_name) from emp where is_saudi and wage < min_wage), '[]'::jsonb),
      'professions', coalesce((select jsonb_agg(jsonb_build_object('id', rid, 'profession', profession, 'total', n, 'saudis', s, 'counted', c, 'pct', loc_pct, 'min_staff', min_staff,
          'now_pct', case when n > 0 then round(c * 100.0 / n, 1) end, 'verified', verified) order by profession)
        from (select rid, profession, loc_pct, min_staff, bool_and(verified) verified, count(*) n, count(*) filter (where is_saudi) s, count(*) filter (where is_saudi and wage >= min_wage) c
                from emp group by rid, profession, loc_pct, min_staff) g), '[]'::jsonb),
      'unmatched', coalesce((select jsonb_agg(jsonb_build_object('title', t, 'n', n) order by n desc) from (
          select e.job_title t, count(*) n from public.employees e where e.company_id = p_company and e.hire_date <= td and (e.end_date is null or e.end_date >= td) and coalesce(btrim(e.job_title), '') <> ''
             and (p_company in (select public.unscoped_cos()) or coalesce(public.emp_branch_ok(p_company, e.id), false))
             and (public.prof_rule_of(p_company, e.job_title, td)).id is null group by e.job_title order by count(*) desc limit 100) u), '[]'::jsonb)));
end $$;

/* ============================ 4–7. government relations: transactions, requests, violations, the agent's screen ============================ */
create table if not exists public.ga_agents (
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  active boolean not null default true, since date not null default public.riyadh_today(),
  primary key (company_id, employee_id)
);
create index if not exists ga_agents_emp on public.ga_agents(employee_id);
create table if not exists public.ga_txns (
  id uuid primary key default gen_random_uuid(),
  seq bigint generated always as identity,
  company_id uuid not null references public.companies(id) on delete cascade,
  agency text not null check (length(btrim(agency)) between 2 and 80),
  kind text not null check (length(btrim(kind)) between 2 and 120),
  employee_id uuid references public.employees(id) on delete set null,          -- the employee the transaction is about, if any
  branch_id uuid references public.branches(id) on delete set null,
  dept_id uuid references public.departments(id) on delete set null,            -- the requesting department
  requester_emp uuid references public.employees(id) on delete set null, requested_by uuid default auth.uid(), requester_name text,
  agent_id uuid references public.employees(id) on delete set null,
  status text not null default 'requested' check (status in ('requested', 'assigned', 'in_progress', 'waiting_docs', 'done', 'refused', 'cancelled')),
  urgent boolean not null default false, due_on date,
  docs jsonb not null default '[]' check (jsonb_typeof(docs) = 'array' and jsonb_array_length(docs) <= 30),
  ref_no text check (ref_no is null or length(ref_no) <= 60),
  details text check (details is null or length(details) <= 2000),
  result text check (result is null or length(result) <= 2000),
  fee_id uuid references public.gov_fees(id) on delete set null,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), done_at timestamptz
);
create index if not exists ga_txns_co on public.ga_txns(company_id, status);
create index if not exists ga_txns_agent on public.ga_txns(agent_id);
create index if not exists ga_txns_req on public.ga_txns(requester_emp);
create index if not exists ga_txns_emp on public.ga_txns(employee_id);
create index if not exists ga_txns_branch_id_fk on public.ga_txns(branch_id);
create index if not exists ga_txns_dept_id_fk on public.ga_txns(dept_id);
create index if not exists ga_txns_fee_id_fk on public.ga_txns(fee_id);
create table if not exists public.ga_log (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  txn_id uuid not null references public.ga_txns(id) on delete cascade,
  at timestamptz not null default now(), by_name text, status text not null, note text check (note is null or length(note) <= 1000)
);
create index if not exists ga_log_txn on public.ga_log(txn_id);
create index if not exists ga_log_co on public.ga_log(company_id);
create table if not exists public.ga_violations (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  agency text not null check (length(btrim(agency)) between 2 and 80),
  viol_no text check (viol_no is null or length(viol_no) <= 60),
  viol_date date not null,
  about text not null check (length(btrim(about)) between 3 and 2000),
  amount numeric(12,2) not null check (amount >= 0),
  employee_id uuid references public.employees(id) on delete set null,
  branch_id uuid references public.branches(id) on delete set null,
  object_by date,                                                               -- the last day to object, as the agency's notice says
  status text not null default 'open' check (status in ('open', 'objected', 'cancelled', 'upheld', 'paid', 'void')),
  objection text check (objection is null or length(objection) <= 2000), objected_on date,
  decision text check (decision is null or length(decision) <= 1000), decided_on date,
  paid_on date, fee_id uuid references public.gov_fees(id) on delete set null,
  created_by uuid default auth.uid(), created_name text, created_at timestamptz not null default now(), void_note text
);
create index if not exists ga_violations_co on public.ga_violations(company_id, status);
create index if not exists ga_violations_emp on public.ga_violations(employee_id);
create index if not exists ga_violations_branch_id_fk on public.ga_violations(branch_id);
create index if not exists ga_violations_fee_id_fk on public.ga_violations(fee_id);
alter table public.ga_agents enable row level security;
alter table public.ga_txns enable row level security;
alter table public.ga_log enable row level security;
alter table public.ga_violations enable row level security;
revoke all on public.ga_agents, public.ga_txns, public.ga_log, public.ga_violations from anon, authenticated;
grant select on public.ga_agents, public.ga_txns, public.ga_log, public.ga_violations to authenticated;
drop policy if exists ga_agents_r on public.ga_agents;
create policy ga_agents_r on public.ga_agents for select using (employee_id in (select public.my_emp_ids())
  or company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp')));
drop policy if exists ga_txns_r on public.ga_txns;
create policy ga_txns_r on public.ga_txns for select using (agent_id in (select public.my_emp_ids()) or requester_emp in (select public.my_emp_ids())
  or ((company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp')))
      and (company_id in (select public.unscoped_cos()) or branch_id in (select public.scoped_branch_ids()))));
drop policy if exists ga_log_r on public.ga_log;
create policy ga_log_r on public.ga_log for select using (txn_id in (select x.id from public.ga_txns x));   -- the transaction's own rule
drop policy if exists ga_violations_r on public.ga_violations;
create policy ga_violations_r on public.ga_violations for select using ((company_id in (select public.role_cos(array['owner','admin','hr','finance'])) or company_id in (select public.perm_cos('hr_emp')))
  and (company_id in (select public.unscoped_cos()) or branch_id in (select public.scoped_branch_ids())));

create or replace function public.ga_is_agent(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.ga_agents a where a.company_id = p_company and a.active and a.employee_id = public.my_employee(p_company))
$$;
create or replace function public.ga_note(p_txn uuid, p_status text, p_note text) returns void language sql security definer set search_path = public as $$
  insert into public.ga_log(company_id, txn_id, by_name, status, note) select t.company_id, t.id, public.signer_name(t.company_id), p_status, public.hnb_txt(p_note, 1000) from public.ga_txns t where t.id = p_txn
$$;
-- the government-relations team (company-wide)
create or replace function public.ga_agents_set(p_company uuid, p_emps uuid[]) returns int language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not public.hnb_can(p_company, 'hr_emp') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.need_all_branches(p_company);
  if (select count(*) from public.employees where company_id = p_company and id = any(coalesce(p_emps, '{}')) and (end_date is null or end_date >= public.riyadh_today())) <> cardinality(coalesce(p_emps, '{}')) then
    raise exception 'المعقّب موظف على رأس العمل في المنشأة'; end if;
  update public.ga_agents set active = false where company_id = p_company and active and not (employee_id = any(coalesce(p_emps, '{}')));
  insert into public.ga_agents(company_id, employee_id) select p_company, x from unnest(coalesce(p_emps, '{}')) x
  on conflict (company_id, employee_id) do update set active = true, since = case when public.ga_agents.active then public.ga_agents.since else public.riyadh_today() end;
  select count(*) into n from public.ga_agents where company_id = p_company and active;
  return n;
end $$;
-- a request: from any employee (about himself, one of his direct reports or the department) or recorded by HR directly
create or replace function public.ga_request(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare hr boolean := public.hnb_can(p_company, 'hr_emp'); me uuid := public.my_employee(p_company); em uuid := nullif(p->>'employee_id', '')::uuid; v uuid; br uuid; dp uuid;
begin
  if not (hr or me is not null) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if em is not null and not ((hr and coalesce(public.hr4_emp_ok(p_company, em), false)) or em = me or coalesce(public.hr4_is_mgr(p_company, em), false)) then
    raise exception 'تطلب لنفسك أو لمن يتبعك مباشرة'; end if;
  if public.hnb_txt(p->>'agency', 80) is null or length(public.hnb_txt(p->>'agency', 80)) < 2 or public.hnb_txt(p->>'kind', 120) is null or length(public.hnb_txt(p->>'kind', 120)) < 2 then
    raise exception 'الجهة ونوع المعاملة مطلوبان'; end if;
  select branch_id, department_id into br, dp from public.employees where id = coalesce(em, me);
  if hr and nullif(p->>'branch_id', '') is not null then br := (p->>'branch_id')::uuid; end if;
  if br is not null and not exists(select 1 from public.branches where id = br and company_id = p_company) then raise exception 'الفرع غير موجود'; end if;
  if hr and not public.hnb_branch_ok(p_company, br) then raise exception 'خارج فروعك' using errcode = '42501'; end if;
  if nullif(p->>'dept_id', '') is not null and not exists(select 1 from public.departments where id = (p->>'dept_id')::uuid and company_id = p_company) then raise exception 'الإدارة غير موجودة'; end if;
  insert into public.ga_txns(company_id, agency, kind, employee_id, branch_id, dept_id, requester_emp, requester_name, urgent, due_on, details)
  values (p_company, public.hnb_txt(p->>'agency', 80), public.hnb_txt(p->>'kind', 120), em, br, coalesce(nullif(p->>'dept_id', '')::uuid, (select department_id from public.employees where id = me), dp),
          me, public.signer_name(p_company), coalesce((p->>'urgent')::boolean, false), nullif(p->>'due_on', '')::date, public.hnb_txt(p->>'details', 2000))
  returning id into v;
  perform public.ga_note(v, 'requested', null);
  return v;
end $$;
-- HR assigns the agent, the due date and the documents needed
create or replace function public.ga_assign(p_id uuid, p_agent uuid, p_due date, p_docs jsonb) returns void language plpgsql security definer set search_path = public as $$
declare t public.ga_txns; d jsonb;
begin
  select * into t from public.ga_txns where id = p_id for update;
  if t.id is null or not public.hnb_can(t.company_id, 'hr_emp') or not public.hnb_branch_ok(t.company_id, t.branch_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t.status in ('done', 'refused', 'cancelled') then raise exception 'أُغلقت المعاملة'; end if;
  if not exists(select 1 from public.ga_agents where company_id = t.company_id and employee_id = p_agent and active) then raise exception 'اختر معقّبا من فريق الشؤون الحكومية'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('t', left(btrim(x->>'t'), 120), 'ok', coalesce((x->>'ok')::boolean, false))), '[]') into d
    from jsonb_array_elements(case when jsonb_typeof(coalesce(p_docs, '[]')) = 'array' then coalesce(p_docs, '[]') else '[]' end) x where length(btrim(coalesce(x->>'t', ''))) >= 2;
  if jsonb_array_length(d) > 30 then raise exception 'المستندات حتى 30'; end if;
  update public.ga_txns set agent_id = p_agent, due_on = coalesce(p_due, due_on), docs = d, status = case when status = 'requested' then 'assigned' else status end, updated_at = now() where id = p_id;
  perform public.ga_note(p_id, 'assigned', (select full_name from public.employees where id = p_agent));
end $$;
-- a step: the assigned agent or HR moves the transaction, ticks documents, records the reference; the requester may cancel before it is assigned
create or replace function public.ga_step(p_id uuid, p_status text, p_note text, p_docs jsonb, p_ref text) returns void language plpgsql security definer set search_path = public as $$
declare t public.ga_txns; hr boolean; ag boolean; rq boolean;
begin
  select * into t from public.ga_txns where id = p_id for update;
  if t.id is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  hr := public.hnb_can(t.company_id, 'hr_emp') and public.hnb_branch_ok(t.company_id, t.branch_id);
  ag := t.agent_id is not null and t.agent_id = coalesce(public.my_employee(t.company_id), '00000000-0000-0000-0000-000000000000'::uuid);
  rq := t.requester_emp is not null and t.requester_emp = coalesce(public.my_employee(t.company_id), '00000000-0000-0000-0000-000000000000'::uuid);
  if not (hr or ag or (rq and p_status = 'cancelled' and t.status = 'requested')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t.status in ('done', 'refused', 'cancelled') then raise exception 'أُغلقت المعاملة'; end if;
  if p_status not in ('in_progress', 'waiting_docs', 'done', 'refused', 'cancelled') then raise exception 'حالة غير صحيحة'; end if;
  if p_status = 'cancelled' and not (hr or rq) then raise exception 'يلغي المعاملة طالبها أو الموارد البشرية'; end if;
  if p_status in ('done', 'refused') and public.hnb_txt(p_note, 2000) is null then raise exception 'اكتب النتيجة'; end if;
  update public.ga_txns set status = p_status, updated_at = now(), ref_no = coalesce(public.hnb_txt(p_ref, 60), ref_no),
    docs = case when jsonb_typeof(p_docs) = 'array' then (select coalesce(jsonb_agg(jsonb_build_object('t', d->>'t', 'ok', coalesce((select (x->>'ok')::boolean from jsonb_array_elements(p_docs) x where x->>'t' = d->>'t' limit 1), (d->>'ok')::boolean))), '[]')
                                                         from jsonb_array_elements(t.docs) d) else docs end,
    result = case when p_status in ('done', 'refused', 'cancelled') then coalesce(public.hnb_txt(p_note, 2000), result) else result end,
    done_at = case when p_status in ('done', 'refused', 'cancelled') then now() end where id = p_id;
  perform public.ga_note(p_id, p_status, p_note);
end $$;
-- the fee paid for the transaction goes to the government fees (finance posts it from there)
create or replace function public.ga_fee(p_id uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare t public.ga_txns; v uuid;
begin
  select * into t from public.ga_txns where id = p_id for update;
  if t.id is null or not public.hnb_can(t.company_id, 'hr_emp') or not public.hnb_branch_ok(t.company_id, t.branch_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t.fee_id is not null then raise exception 'سُجّلت رسوم المعاملة'; end if;
  if coalesce(p->>'kind', '') not in ('iqama','work_permit','exit_reentry','transfer','visa','other') then raise exception 'نوع الرسوم غير صحيح'; end if;
  if coalesce(p->>'amount', '') !~ '^[0-9]{1,9}(\.[0-9]{1,2})?$' or (p->>'amount')::numeric <= 0 then raise exception 'المبلغ رقم موجب'; end if;
  insert into public.gov_fees(company_id, employee_id, kind, amount, paid_on, ref_no, note, created_name)
  values (t.company_id, t.employee_id, p->>'kind', (p->>'amount')::numeric, coalesce(nullif(p->>'paid_on', '')::date, public.riyadh_today()), coalesce(public.hnb_txt(p->>'ref', 60), t.ref_no),
          left(t.agency || ' — ' || t.kind, 300), public.signer_name(t.company_id))
  returning id into v;
  update public.ga_txns set fee_id = v, updated_at = now() where id = p_id;
  perform public.ga_note(p_id, 'fee', (p->>'amount') || ' SAR');
  return v;
end $$;
-- the team's board: by status, late, by agent and by agency, and the violations waiting (HR, within the caller's branches)
create or replace function public.ga_board(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today();
begin
  if not public.hnb_can(p_company, 'hr_emp') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (with t as (select * from public.ga_txns x where x.company_id = p_company and public.hnb_branch_ok(p_company, x.branch_id)),
               v as (select * from public.ga_violations x where x.company_id = p_company and public.hnb_branch_ok(p_company, x.branch_id))
    select jsonb_build_object(
      'status', coalesce((select jsonb_object_agg(status, n) from (select status, count(*) n from t group by status) s), '{}'::jsonb),
      'open', (select count(*) from t where status not in ('done', 'refused', 'cancelled')),
      'late', (select count(*) from t where status not in ('done', 'refused', 'cancelled') and due_on < td),
      'unassigned', (select count(*) from t where status = 'requested'),
      'done_month', (select count(*) from t where status = 'done' and done_at >= date_trunc('month', td)),
      'agents', coalesce((select jsonb_agg(jsonb_build_object('emp', a.employee_id, 'name', e.full_name, 'active', a.active,
          'open', (select count(*) from t where t.agent_id = a.employee_id and t.status not in ('done', 'refused', 'cancelled')),
          'late', (select count(*) from t where t.agent_id = a.employee_id and t.status not in ('done', 'refused', 'cancelled') and t.due_on < td),
          'done_month', (select count(*) from t where t.agent_id = a.employee_id and t.status = 'done' and t.done_at >= date_trunc('month', td))) order by e.full_name)
        from public.ga_agents a join public.employees e on e.id = a.employee_id where a.company_id = p_company and a.active), '[]'::jsonb),
      'agencies', coalesce((select jsonb_agg(jsonb_build_object('agency', agency, 'n', n, 'open', o) order by n desc) from (select agency, count(*) n, count(*) filter (where status not in ('done', 'refused', 'cancelled')) o from t group by agency) g), '[]'::jsonb),
      'viol_open', (select count(*) from v where status in ('open', 'objected', 'upheld')),
      'viol_amount', (select coalesce(sum(amount), 0) from v where status in ('open', 'objected', 'upheld')),
      'viol_deadline', (select count(*) from v where status = 'open' and object_by between td and td + 7),
      'viol_paid_year', (select coalesce(sum(amount), 0) from v where status = 'paid' and paid_on >= date_trunc('year', td))));
end $$;
-- the agent's day: his open transactions, late first, with the documents each still needs
create or replace function public.my_ga_tasks(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company);
begin
  if me is null or not public.ga_is_agent(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'seq', t.seq, 'agency', t.agency, 'kind', t.kind, 'status', t.status, 'urgent', t.urgent, 'due_on', t.due_on,
      'docs', t.docs, 'ref_no', t.ref_no, 'details', t.details, 'emp_name', e.full_name, 'emp_no', e.emp_no, 'requester', t.requester_name)
      order by (t.due_on is null), t.due_on, t.urgent desc, t.created_at)
    from public.ga_txns t left join public.employees e on e.id = t.employee_id
   where t.company_id = p_company and t.agent_id = me and t.status not in ('done', 'refused', 'cancelled')), '[]'::jsonb);
end $$;
-- violations: record, object, the agency's decision, payment (to the government fees as a fine), void a mistaken entry (four eyes)
create or replace function public.ga_viol_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; em uuid := nullif(p->>'employee_id', '')::uuid; br uuid := nullif(p->>'branch_id', '')::uuid;
begin
  if not public.hnb_can(p_company, 'hr_emp') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if em is not null and not coalesce(public.hr4_emp_ok(p_company, em), false) then raise exception 'الموظف غير موجود أو خارج فروعك'; end if;
  if br is null and em is not null then select branch_id into br from public.employees where id = em; end if;
  if br is not null and not exists(select 1 from public.branches where id = br and company_id = p_company) then raise exception 'الفرع غير موجود'; end if;
  if not public.hnb_branch_ok(p_company, br) then raise exception 'خارج فروعك' using errcode = '42501'; end if;
  if coalesce(p->>'amount', '') !~ '^[0-9]{1,9}(\.[0-9]{1,2})?$' then raise exception 'المبلغ رقم'; end if;
  if v is null then
    insert into public.ga_violations(company_id, agency, viol_no, viol_date, about, amount, employee_id, branch_id, object_by, created_name)
    values (p_company, btrim(p->>'agency'), public.hnb_txt(p->>'viol_no', 60), (p->>'viol_date')::date, btrim(p->>'about'), (p->>'amount')::numeric, em, br, nullif(p->>'object_by', '')::date, public.signer_name(p_company))
    returning id into v;
  else
    update public.ga_violations set agency = btrim(p->>'agency'), viol_no = public.hnb_txt(p->>'viol_no', 60), viol_date = (p->>'viol_date')::date, about = btrim(p->>'about'), amount = (p->>'amount')::numeric,
      employee_id = em, branch_id = br, object_by = nullif(p->>'object_by', '')::date
     where id = v and company_id = p_company and status = 'open' and public.hnb_branch_ok(company_id, branch_id);
    if not found then raise exception 'تُعدَّل المخالفة المفتوحة فقط'; end if;
  end if;
  return v;
end $$;
create or replace function public.ga_viol_act(p_id uuid, p_act text, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare r public.ga_violations; f uuid;
begin
  select * into r from public.ga_violations where id = p_id for update;
  if r.id is null or not public.hnb_can(r.company_id, 'hr_emp') or not public.hnb_branch_ok(r.company_id, r.branch_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_act = 'object' then
    if r.status <> 'open' then raise exception 'يُعترض على المخالفة المفتوحة'; end if;
    if public.hnb_txt(p->>'text', 2000) is null then raise exception 'نص الاعتراض مطلوب'; end if;
    update public.ga_violations set status = 'objected', objection = public.hnb_txt(p->>'text', 2000), objected_on = coalesce(nullif(p->>'on', '')::date, public.riyadh_today()) where id = p_id;
  elsif p_act in ('cancelled', 'upheld') then
    if r.status <> 'objected' then raise exception 'قرار الجهة بعد الاعتراض'; end if;
    update public.ga_violations set status = p_act, decision = public.hnb_txt(p->>'text', 1000), decided_on = coalesce(nullif(p->>'on', '')::date, public.riyadh_today()),
      amount = case when p_act = 'upheld' and coalesce(p->>'amount', '') ~ '^[0-9]{1,9}(\.[0-9]{1,2})?$' then (p->>'amount')::numeric else amount end where id = p_id;
  elsif p_act = 'pay' then
    if r.status not in ('open', 'upheld') then raise exception 'تُسدد المخالفة المفتوحة أو المؤيدة بعد الاعتراض'; end if;
    if r.amount > 0 then
      insert into public.gov_fees(company_id, employee_id, kind, amount, paid_on, ref_no, note, created_name)
      values (r.company_id, r.employee_id, 'fine', r.amount, coalesce(nullif(p->>'on', '')::date, public.riyadh_today()), coalesce(public.hnb_txt(p->>'ref', 60), r.viol_no),
              left(r.agency || ' — ' || r.about, 300), public.signer_name(r.company_id))
      returning id into f;
    end if;
    update public.ga_violations set status = 'paid', paid_on = coalesce(nullif(p->>'on', '')::date, public.riyadh_today()), fee_id = f where id = p_id;
  elsif p_act = 'void' then
    if r.status not in ('open', 'objected') then raise exception 'تُلغى المخالفة المسجلة خطأ قبل السداد'; end if;
    if not coalesce(public.has_role(r.company_id, array['owner','admin']), false) then raise exception 'يلغي القيد المالك أو مدير النظام' using errcode = '42501'; end if;
    if r.created_by is not distinct from (select auth.uid()) and not public.sole_owner_ok(r.company_id, array['owner','admin']) then raise exception 'يلغي القيد شخص غير من سجّله'; end if;
    if public.hnb_txt(p->>'text', 500) is null then raise exception 'اكتب سبب الإلغاء'; end if;
    update public.ga_violations set status = 'void', void_note = public.hnb_txt(p->>'text', 500) where id = p_id;
  else raise exception 'إجراء غير معروف'; end if;
end $$;

/* ============================ 8–10. workers' housing: maintenance reports, inspections, transport and catering ============================ */
create table if not exists public.housing_tickets (
  id uuid primary key default gen_random_uuid(),
  seq bigint generated always as identity,
  company_id uuid not null references public.companies(id) on delete cascade,
  unit_id uuid not null references public.housing_units(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  room text check (room is null or length(room) <= 40),
  cat text not null check (cat in ('ac', 'electric', 'plumbing', 'water', 'pest', 'furniture', 'cleaning', 'other')),
  about text not null check (length(btrim(about)) between 3 and 1000),
  urgent boolean not null default false,
  status text not null default 'open' check (status in ('open', 'assigned', 'done', 'closed', 'rejected')),
  assignee text check (assignee is null or length(assignee) <= 120), due_on date,
  done_note text check (done_note is null or length(done_note) <= 1000), rating int check (rating is null or rating between 1 and 5),
  created_at timestamptz not null default now(), assigned_at timestamptz, done_at timestamptz, closed_at timestamptz, by_name text
);
create index if not exists housing_tickets_co on public.housing_tickets(company_id, status);
create index if not exists housing_tickets_unit on public.housing_tickets(unit_id);
create index if not exists housing_tickets_emp on public.housing_tickets(employee_id);
create table if not exists public.housing_insp_tpl (
  company_id uuid primary key references public.companies(id) on delete cascade,
  items jsonb not null default '[]' check (jsonb_typeof(items) = 'array' and jsonb_array_length(items) <= 80),
  source text check (source is null or length(source) <= 500),                   -- where the company's checklist comes from (an official requirement's link, or «internal»)
  updated_at timestamptz not null default now(), updated_name text
);
create table if not exists public.housing_inspections (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  unit_id uuid not null references public.housing_units(id) on delete cascade,
  insp_on date not null, inspector text check (inspector is null or length(inspector) <= 120),
  results jsonb not null default '[]' check (jsonb_typeof(results) = 'array' and jsonb_array_length(results) <= 80),
  occupants int not null default 0, beds int not null default 0,
  findings text check (findings is null or length(findings) <= 3000),
  actions jsonb not null default '[]' check (jsonb_typeof(actions) = 'array' and jsonb_array_length(actions) <= 50),
  status text not null default 'draft' check (status in ('draft', 'final')),
  created_by uuid default auth.uid(), created_name text, created_at timestamptz not null default now(), final_at timestamptz, final_name text
);
create index if not exists housing_inspections_co on public.housing_inspections(company_id, insp_on desc);
create index if not exists housing_inspections_unit on public.housing_inspections(unit_id);
create table if not exists public.camp_routes (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 80),
  unit_id uuid references public.housing_units(id) on delete set null,
  project_id uuid references public.projects(id) on delete set null,
  dest text check (dest is null or length(dest) <= 200),
  vehicle_id uuid references public.vehicles(id) on delete set null,
  driver_id uuid references public.employees(id) on delete set null,
  seats int not null check (seats between 1 and 200),
  go_time time, back_time time, active boolean not null default true,
  note text check (note is null or length(note) <= 500), created_at timestamptz not null default now()
);
create index if not exists camp_routes_co on public.camp_routes(company_id);
create index if not exists camp_routes_unit_id_fk on public.camp_routes(unit_id);
create index if not exists camp_routes_project_id_fk on public.camp_routes(project_id);
create index if not exists camp_routes_vehicle_id_fk on public.camp_routes(vehicle_id);
create index if not exists camp_routes_driver_id_fk on public.camp_routes(driver_id);
create table if not exists public.camp_riders (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  route_id uuid not null references public.camp_routes(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  from_date date not null default public.riyadh_today(), to_date date,
  check (to_date is null or to_date >= from_date - 1)                           -- from_date − 1: added and taken off the same day
);
create unique index if not exists camp_riders_live on public.camp_riders(employee_id) where to_date is null;
create index if not exists camp_riders_route on public.camp_riders(route_id);
create index if not exists camp_riders_co on public.camp_riders(company_id);
create table if not exists public.camp_meal_plans (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 80),
  unit_id uuid references public.housing_units(id) on delete set null,
  project_id uuid references public.projects(id) on delete set null,
  provider text check (provider is null or length(provider) <= 120),
  meals text[] not null default '{l}' check (meals <@ array['b','l','d'] and cardinality(meals) between 1 and 3),
  price numeric(10,2) not null default 0 check (price >= 0),                    -- per meal
  persons int not null default 0 check (persons between 0 and 20000),           -- planned eaters per meal
  from_date date not null, to_date date, active boolean not null default true,
  check (to_date is null or to_date >= from_date)
);
create index if not exists camp_meal_plans_co on public.camp_meal_plans(company_id);
create index if not exists camp_meal_plans_unit_id_fk on public.camp_meal_plans(unit_id);
create index if not exists camp_meal_plans_project_id_fk on public.camp_meal_plans(project_id);
create table if not exists public.camp_meal_days (
  company_id uuid not null references public.companies(id) on delete cascade,
  plan_id uuid not null references public.camp_meal_plans(id) on delete cascade,
  day date not null, served int not null check (served between 0 and 100000),
  note text check (note is null or length(note) <= 300), by_name text, at timestamptz not null default now(),
  primary key (plan_id, day)
);
create index if not exists camp_meal_days_co on public.camp_meal_days(company_id);
alter table public.housing_tickets enable row level security;
alter table public.housing_insp_tpl enable row level security;
alter table public.housing_inspections enable row level security;
alter table public.camp_routes enable row level security;
alter table public.camp_riders enable row level security;
alter table public.camp_meal_plans enable row level security;
alter table public.camp_meal_days enable row level security;
revoke all on public.housing_tickets, public.housing_insp_tpl, public.housing_inspections, public.camp_routes, public.camp_riders, public.camp_meal_plans, public.camp_meal_days from anon, authenticated;
grant select on public.housing_tickets, public.housing_insp_tpl, public.housing_inspections, public.camp_routes, public.camp_riders, public.camp_meal_plans, public.camp_meal_days to authenticated;
drop policy if exists housing_tickets_r on public.housing_tickets;
create policy housing_tickets_r on public.housing_tickets for select using (employee_id in (select public.my_emp_ids())
  or ((company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp')))
      and (company_id in (select public.unscoped_cos()) or employee_id in (select public.scoped_emp_ids()))));
drop policy if exists housing_insp_tpl_r on public.housing_insp_tpl;
create policy housing_insp_tpl_r on public.housing_insp_tpl for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp')));
drop policy if exists housing_inspections_r on public.housing_inspections;
create policy housing_inspections_r on public.housing_inspections for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp')));
drop policy if exists camp_routes_r on public.camp_routes;
create policy camp_routes_r on public.camp_routes for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp'))
  or id in (select r.route_id from public.camp_riders r where r.employee_id in (select public.my_emp_ids())) or driver_id in (select public.my_emp_ids()));
drop policy if exists camp_riders_r on public.camp_riders;
create policy camp_riders_r on public.camp_riders for select using (employee_id in (select public.my_emp_ids())
  or ((company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp')))
      and (company_id in (select public.unscoped_cos()) or employee_id in (select public.scoped_emp_ids()))));
drop policy if exists camp_meal_plans_r on public.camp_meal_plans;
create policy camp_meal_plans_r on public.camp_meal_plans for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp')));
drop policy if exists camp_meal_days_r on public.camp_meal_days;
create policy camp_meal_days_r on public.camp_meal_days for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp')));

-- the resident's place today
create or replace function public.hnb_my_unit(p_company uuid) returns uuid language sql stable security definer set search_path = public as $$
  select a.unit_id from public.housing_assignments a where a.company_id = p_company and a.employee_id = public.my_employee(p_company)
     and a.from_date <= public.riyadh_today() and (a.to_date is null or a.to_date >= public.riyadh_today()) order by a.from_date desc limit 1
$$;
-- the worker's own page: his housing, his reports, his bus and the meals where he lives
create or replace function public.my_housing(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); u uuid;
begin
  if me is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  u := public.hnb_my_unit(p_company);
  return jsonb_build_object(
    'unit', (select jsonb_build_object('id', h.id, 'name', h.name, 'location', h.location) from public.housing_units h where h.id = u),
    'tickets', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'seq', t.seq, 'cat', t.cat, 'about', t.about, 'room', t.room, 'status', t.status, 'urgent', t.urgent,
        'assignee', t.assignee, 'due_on', t.due_on, 'done_note', t.done_note, 'rating', t.rating, 'created_at', t.created_at) order by t.created_at desc)
      from (select * from public.housing_tickets where company_id = p_company and employee_id = me order by created_at desc limit 30) t), '[]'::jsonb),
    'ride', (select jsonb_build_object('route', r.name, 'dest', coalesce(r.dest, p.name), 'go', r.go_time, 'back', r.back_time, 'plate', v.plate, 'driver', d.full_name)
       from public.camp_riders x join public.camp_routes r on r.id = x.route_id left join public.projects p on p.id = r.project_id left join public.vehicles v on v.id = r.vehicle_id
       left join public.employees d on d.id = r.driver_id where x.employee_id = me and x.to_date is null and r.active limit 1),
    'meals', coalesce((select jsonb_agg(jsonb_build_object('name', m.name, 'provider', m.provider, 'meals', m.meals)) from public.camp_meal_plans m
       where m.company_id = p_company and m.active and m.unit_id = u and m.from_date <= public.riyadh_today() and (m.to_date is null or m.to_date >= public.riyadh_today())), '[]'::jsonb));
end $$;
create or replace function public.housing_ticket_open(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); u uuid; v uuid;
begin
  if me is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  u := public.hnb_my_unit(p_company);
  if u is null then raise exception 'لست مسكّنا في سكن المنشأة'; end if;
  if coalesce(p->>'cat', '') not in ('ac', 'electric', 'plumbing', 'water', 'pest', 'furniture', 'cleaning', 'other') then raise exception 'نوع البلاغ غير صحيح'; end if;
  if length(btrim(coalesce(p->>'about', ''))) < 3 then raise exception 'صف المشكلة'; end if;
  if (select count(*) from public.housing_tickets where employee_id = me and status in ('open', 'assigned')) >= 10 then raise exception 'لديك عشرة بلاغات مفتوحة'; end if;
  insert into public.housing_tickets(company_id, unit_id, employee_id, room, cat, about, urgent, by_name)
  values (p_company, u, me, public.hnb_txt(p->>'room', 40), p->>'cat', left(btrim(p->>'about'), 1000), coalesce((p->>'urgent')::boolean, false), public.signer_name(p_company))
  returning id into v;
  return v;
end $$;
-- HR: assign / done / reject; the resident: close with a rating, or reopen what was not fixed
create or replace function public.housing_ticket_act(p_id uuid, p_act text, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare t public.housing_tickets; hr boolean; mine boolean;
begin
  select * into t from public.housing_tickets where id = p_id for update;
  if t.id is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  hr := public.hnb_can(t.company_id, 'hr_emp') and coalesce(public.hr4_emp_ok(t.company_id, t.employee_id), false);
  mine := t.employee_id = coalesce(public.my_employee(t.company_id), '00000000-0000-0000-0000-000000000000'::uuid);
  if p_act in ('assign', 'done', 'reject') then
    if not hr then raise exception 'غير مصرح' using errcode = '42501'; end if;
    if t.status not in ('open', 'assigned') then raise exception 'أُغلق البلاغ'; end if;
    if p_act = 'assign' then
      if public.hnb_txt(p->>'assignee', 120) is null then raise exception 'من ينفذ الإصلاح؟'; end if;
      update public.housing_tickets set status = 'assigned', assignee = public.hnb_txt(p->>'assignee', 120), due_on = nullif(p->>'due_on', '')::date, assigned_at = now() where id = p_id;
    else
      if public.hnb_txt(p->>'note', 1000) is null then raise exception 'اكتب ما تم'; end if;
      update public.housing_tickets set status = case when p_act = 'done' then 'done' else 'rejected' end, done_note = public.hnb_txt(p->>'note', 1000), done_at = now() where id = p_id;
    end if;
  elsif p_act in ('close', 'reopen') then
    if not mine then raise exception 'غير مصرح' using errcode = '42501'; end if;
    if t.status <> 'done' then raise exception 'يُغلق البلاغ بعد إصلاحه'; end if;
    if p_act = 'close' then
      if coalesce(p->>'rating', '') !~ '^[1-5]$' then raise exception 'التقييم من 1 إلى 5'; end if;
      update public.housing_tickets set status = 'closed', rating = (p->>'rating')::int, closed_at = now() where id = p_id;
    else
      update public.housing_tickets set status = 'open', done_note = coalesce(done_note, '') || ' ⟲ ' || coalesce(public.hnb_txt(p->>'note', 300), ''), done_at = null where id = p_id;
    end if;
  else raise exception 'إجراء غير معروف'; end if;
end $$;
-- the company's inspection checklist (no official requirement is written here: the company enters it from its source)
create or replace function public.housing_insp_tpl_set(p_company uuid, p_items jsonb, p_source text) returns int language plpgsql security definer set search_path = public as $$
declare its jsonb;
begin
  if not public.hnb_can(p_company, 'hr_emp') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select coalesce(jsonb_agg(to_jsonb(left(btrim(x), 200))), '[]') into its from jsonb_array_elements_text(case when jsonb_typeof(coalesce(p_items, '[]')) = 'array' then coalesce(p_items, '[]') else '[]' end) x
   where length(btrim(x)) >= 3;
  if jsonb_array_length(its) > 80 then raise exception 'البنود حتى 80'; end if;
  insert into public.housing_insp_tpl(company_id, items, source, updated_name) values (p_company, its, public.hnb_txt(p_source, 500), public.signer_name(p_company))
  on conflict (company_id) do update set items = excluded.items, source = excluded.source, updated_at = now(), updated_name = excluded.updated_name;
  return jsonb_array_length(its);
end $$;
create or replace function public.housing_insp_start(p_company uuid, p_unit uuid, p_on date) returns uuid language plpgsql security definer set search_path = public as $$
declare h public.housing_units; v uuid; its jsonb; d date := coalesce(p_on, public.riyadh_today());
begin
  if not public.hnb_can(p_company, 'hr_emp') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into h from public.housing_units where id = p_unit and company_id = p_company;
  if h.id is null then raise exception 'السكن غير موجود'; end if;
  select items into its from public.housing_insp_tpl where company_id = p_company;
  if coalesce(jsonb_array_length(its), 0) = 0 then raise exception 'أضف بنود قائمة التفتيش أولا'; end if;
  insert into public.housing_inspections(company_id, unit_id, insp_on, inspector, results, occupants, beds, created_name)
  values (p_company, p_unit, d, public.signer_name(p_company), (select jsonb_agg(jsonb_build_object('t', x, 'ok', null, 'note', null)) from jsonb_array_elements_text(its) x),
          (select count(*) from public.housing_assignments a where a.unit_id = p_unit and a.from_date <= d and (a.to_date is null or a.to_date >= d)), h.beds, public.signer_name(p_company))
  returning id into v;
  return v;
end $$;
create or replace function public.housing_insp_save(p_id uuid, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare r public.housing_inspections; res jsonb; act jsonb;
begin
  select * into r from public.housing_inspections where id = p_id for update;
  if r.id is null or not public.hnb_can(r.company_id, 'hr_emp') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'draft' then raise exception 'المحضر معتمد ولا يُعدّل'; end if;
  -- the items stay those of the checklist; only the answer and the note change
  select coalesce(jsonb_agg(jsonb_build_object('t', o->>'t', 'ok', case when n->>'ok' in ('true', 'false') then (n->>'ok')::boolean end, 'note', left(nullif(btrim(coalesce(n->>'note', '')), ''), 300)) order by i), '[]')
    into res from jsonb_array_elements(r.results) with ordinality o(o, i) left join lateral (select coalesce(p->'results', '[]')->(i::int - 1) n) z on true;
  select coalesce(jsonb_agg(jsonb_build_object('t', left(btrim(a->>'t'), 300), 'who', left(coalesce(a->>'who', ''), 120), 'due', nullif(a->>'due', ''), 'done', coalesce((a->>'done')::boolean, false))), '[]')
    into act from jsonb_array_elements(case when jsonb_typeof(coalesce(p->'actions', '[]')) = 'array' then coalesce(p->'actions', '[]') else '[]' end) a where length(btrim(coalesce(a->>'t', ''))) >= 3;
  if jsonb_array_length(act) > 50 then raise exception 'الإجراءات حتى 50'; end if;
  update public.housing_inspections set results = res, actions = act, findings = public.hnb_txt(p->>'findings', 3000), inspector = coalesce(public.hnb_txt(p->>'inspector', 120), inspector) where id = p_id;
end $$;
create or replace function public.housing_insp_final(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare r public.housing_inspections;
begin
  select * into r from public.housing_inspections where id = p_id for update;
  if r.id is null or not public.hnb_can(r.company_id, 'hr_emp') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'draft' then raise exception 'اعتُمد المحضر'; end if;
  if exists(select 1 from jsonb_array_elements(r.results) x where x->'ok' is null or jsonb_typeof(x->'ok') = 'null') then raise exception 'أجب عن كل بنود القائمة'; end if;
  if exists(select 1 from jsonb_array_elements(r.results) x where (x->>'ok')::boolean is false) and jsonb_array_length(r.actions) = 0 then raise exception 'لكل ملاحظة إجراء تصحيحي'; end if;
  update public.housing_inspections set status = 'final', final_at = now(), final_name = public.signer_name(r.company_id) where id = p_id;
end $$;
create or replace function public.housing_insp_action(p_id uuid, p_n int, p_done boolean) returns void language plpgsql security definer set search_path = public as $$
declare r public.housing_inspections;
begin
  select * into r from public.housing_inspections where id = p_id for update;
  if r.id is null or not public.hnb_can(r.company_id, 'hr_emp') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_n is null or p_n < 0 or p_n >= jsonb_array_length(r.actions) then raise exception 'الإجراء غير موجود'; end if;
  update public.housing_inspections set actions = jsonb_set(actions, array[p_n::text, 'done'], to_jsonb(coalesce(p_done, false))) where id = p_id;
end $$;
-- one line per housing: beds, occupants, last inspection, failed items, open actions and reports
create or replace function public.housing_overview(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today();
begin
  if not public.hnb_can(p_company, 'hr_emp') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', h.id, 'name', h.name, 'location', h.location, 'beds', h.beds,
      'occupants', (select count(*) from public.housing_assignments a where a.unit_id = h.id and a.from_date <= td and (a.to_date is null or a.to_date >= td)),
      'last', (select jsonb_build_object('id', i.id, 'on', i.insp_on, 'status', i.status, 'items', jsonb_array_length(i.results),
                 'fails', (select count(*) from jsonb_array_elements(i.results) x where (x->>'ok')::boolean is false),
                 'open_actions', (select count(*) from jsonb_array_elements(i.actions) x where not coalesce((x->>'done')::boolean, false)))
                 from public.housing_inspections i where i.unit_id = h.id order by i.insp_on desc, i.created_at desc limit 1),
      'tickets', (select count(*) from public.housing_tickets t where t.unit_id = h.id and t.status in ('open', 'assigned'))) order by h.name)
    from public.housing_units h where h.company_id = p_company and h.active), '[]'::jsonb);
end $$;
create or replace function public.camp_route_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; u uuid := nullif(p->>'unit_id', '')::uuid; pj uuid := nullif(p->>'project_id', '')::uuid; vh uuid := nullif(p->>'vehicle_id', '')::uuid; dr uuid := nullif(p->>'driver_id', '')::uuid;
begin
  if not public.hnb_can(p_company, 'hr_emp') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if (u is not null and not exists(select 1 from public.housing_units where id = u and company_id = p_company)) or (pj is not null and not exists(select 1 from public.projects where id = pj and company_id = p_company))
     or (vh is not null and not exists(select 1 from public.vehicles where id = vh and company_id = p_company)) or (dr is not null and not coalesce(public.hr4_emp_ok(p_company, dr), false)) then
    raise exception 'بيانات المسار غير صحيحة'; end if;
  if coalesce(p->>'seats', '') !~ '^[0-9]{1,3}$' then raise exception 'عدد المقاعد'; end if;
  if v is null then
    insert into public.camp_routes(company_id, name, unit_id, project_id, dest, vehicle_id, driver_id, seats, go_time, back_time, note)
    values (p_company, btrim(p->>'name'), u, pj, public.hnb_txt(p->>'dest', 200), vh, dr, (p->>'seats')::int, nullif(p->>'go_time', '')::time, nullif(p->>'back_time', '')::time, public.hnb_txt(p->>'note', 500))
    returning id into v;
  else
    if (p->>'seats')::int < (select count(*) from public.camp_riders where route_id = v and to_date is null) then raise exception 'المقاعد أقل من الركاب الحاليين'; end if;
    update public.camp_routes set name = btrim(p->>'name'), unit_id = u, project_id = pj, dest = public.hnb_txt(p->>'dest', 200), vehicle_id = vh, driver_id = dr, seats = (p->>'seats')::int,
      go_time = nullif(p->>'go_time', '')::time, back_time = nullif(p->>'back_time', '')::time, note = public.hnb_txt(p->>'note', 500), active = coalesce((p->>'active')::boolean, true)
     where id = v and company_id = p_company;
    if not found then raise exception 'المسار غير موجود'; end if;
  end if;
  return v;
end $$;
-- the riders of a route: one route per worker at a time, never more than the seats
create or replace function public.camp_riders_set(p_route uuid, p_emps uuid[]) returns int language plpgsql security definer set search_path = public as $$
declare r public.camp_routes; e uuid; td date := public.riyadh_today();
begin
  select * into r from public.camp_routes where id = p_route for update;
  if r.id is null or not public.hnb_can(r.company_id, 'hr_emp') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if cardinality(coalesce(p_emps, '{}')) > r.seats then raise exception 'الركاب أكثر من المقاعد (%)', r.seats; end if;
  foreach e in array coalesce(p_emps, '{}') loop
    if not coalesce(public.hr4_emp_ok(r.company_id, e), false) then raise exception 'الموظف غير موجود أو خارج فروعك'; end if;
  end loop;
  -- only riders the caller may see are taken off (another branch's riders stay)
  update public.camp_riders x set to_date = greatest(x.from_date - 1, td - 1) where x.route_id = p_route and x.to_date is null and not (x.employee_id = any(coalesce(p_emps, '{}')))
     and coalesce(public.hr4_emp_ok(r.company_id, x.employee_id), false);
  update public.camp_riders x set to_date = greatest(x.from_date - 1, td - 1) where x.route_id <> p_route and x.to_date is null and x.employee_id = any(coalesce(p_emps, '{}'));
  insert into public.camp_riders(company_id, route_id, employee_id) select r.company_id, p_route, x from unnest(coalesce(p_emps, '{}')) x
   where not exists(select 1 from public.camp_riders c where c.route_id = p_route and c.employee_id = x and c.to_date is null);
  if (select count(*) from public.camp_riders where route_id = p_route and to_date is null) > r.seats then raise exception 'الركاب أكثر من المقاعد (%)', r.seats; end if;
  return (select count(*)::int from public.camp_riders where route_id = p_route and to_date is null);
end $$;
create or replace function public.camp_meal_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; u uuid := nullif(p->>'unit_id', '')::uuid; pj uuid := nullif(p->>'project_id', '')::uuid; ms text[];
begin
  if not public.hnb_can(p_company, 'hr_emp') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if (u is not null and not exists(select 1 from public.housing_units where id = u and company_id = p_company)) or (pj is not null and not exists(select 1 from public.projects where id = pj and company_id = p_company)) then
    raise exception 'السكن أو المشروع غير موجود'; end if;
  select coalesce(array_agg(distinct x), '{}') into ms from jsonb_array_elements_text(coalesce(p->'meals', '[]')) x where x in ('b', 'l', 'd');
  if cardinality(ms) = 0 then raise exception 'اختر وجبة واحدة على الأقل'; end if;
  if coalesce(p->>'price', '') !~ '^[0-9]{1,7}(\.[0-9]{1,2})?$' or coalesce(nullif(p->>'persons', ''), '0') !~ '^[0-9]{1,5}$' then raise exception 'السعر وعدد الأشخاص أرقام'; end if;
  if v is null then
    insert into public.camp_meal_plans(company_id, name, unit_id, project_id, provider, meals, price, persons, from_date, to_date)
    values (p_company, btrim(p->>'name'), u, pj, public.hnb_txt(p->>'provider', 120), ms, (p->>'price')::numeric, coalesce(nullif(p->>'persons', '')::int, 0), (p->>'from_date')::date, nullif(p->>'to_date', '')::date)
    returning id into v;
  else
    update public.camp_meal_plans set name = btrim(p->>'name'), unit_id = u, project_id = pj, provider = public.hnb_txt(p->>'provider', 120), meals = ms, price = (p->>'price')::numeric,
      persons = coalesce(nullif(p->>'persons', '')::int, 0), from_date = (p->>'from_date')::date, to_date = nullif(p->>'to_date', '')::date, active = coalesce((p->>'active')::boolean, true)
     where id = v and company_id = p_company;
    if not found then raise exception 'الخطة غير موجودة'; end if;
  end if;
  return v;
end $$;
create or replace function public.camp_meal_count(p_plan uuid, p_day date, p_served int, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare m public.camp_meal_plans;
begin
  select * into m from public.camp_meal_plans where id = p_plan;
  if m.id is null or not public.hnb_can(m.company_id, 'hr_emp') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_day is null or p_day < m.from_date or (m.to_date is not null and p_day > m.to_date) or p_day > public.riyadh_today() then raise exception 'اليوم خارج مدة الخطة أو في المستقبل'; end if;
  if p_served is null or p_served < 0 or p_served > 100000 then raise exception 'عدد الوجبات'; end if;
  insert into public.camp_meal_days(company_id, plan_id, day, served, note, by_name) values (m.company_id, p_plan, p_day, p_served, public.hnb_txt(p_note, 300), public.signer_name(m.company_id))
  on conflict (plan_id, day) do update set served = excluded.served, note = excluded.note, by_name = excluded.by_name, at = now();
end $$;
-- the month: seats used per route and the meals served and their cost, per plan and per project (company-wide money: every branch)
create or replace function public.camp_month(p_company uuid, p_month date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare m0 date := date_trunc('month', coalesce(p_month, public.riyadh_today()))::date; m1 date; td date := public.riyadh_today();
begin
  if not public.hnb_can(p_company, 'hr_emp') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.need_all_branches(p_company);
  m1 := (m0 + interval '1 month - 1 day')::date;
  return jsonb_build_object('month', m0,
    'routes', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'name', r.name, 'seats', r.seats, 'active', r.active, 'go', r.go_time, 'back', r.back_time, 'dest', coalesce(r.dest, p.name),
        'unit', h.name, 'plate', v.plate, 'driver', d.full_name, 'riders', (select count(*) from public.camp_riders x where x.route_id = r.id and x.to_date is null)) order by r.name)
      from public.camp_routes r left join public.housing_units h on h.id = r.unit_id left join public.projects p on p.id = r.project_id left join public.vehicles v on v.id = r.vehicle_id
      left join public.employees d on d.id = r.driver_id where r.company_id = p_company), '[]'::jsonb),
    'meals', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'name', m.name, 'provider', m.provider, 'meals', m.meals, 'price', m.price, 'persons', m.persons, 'unit', h.name, 'project', p.name,
        'project_id', m.project_id, 'active', m.active, 'from', m.from_date, 'to', m.to_date,
        'days', (select count(*) from generate_series(greatest(m0, m.from_date), least(m1, coalesce(m.to_date, m1), td), interval '1 day') g),
        'planned', m.persons * cardinality(m.meals) * (select count(*) from generate_series(greatest(m0, m.from_date), least(m1, coalesce(m.to_date, m1)), interval '1 day') g),
        'served', (select coalesce(sum(x.served), 0) from public.camp_meal_days x where x.plan_id = m.id and x.day between m0 and m1),
        'counted_days', (select count(*) from public.camp_meal_days x where x.plan_id = m.id and x.day between m0 and m1),
        'cost', round(m.price * (select coalesce(sum(x.served), 0) from public.camp_meal_days x where x.plan_id = m.id and x.day between m0 and m1), 2)) order by m.name)
      from public.camp_meal_plans m left join public.housing_units h on h.id = m.unit_id left join public.projects p on p.id = m.project_id
     where m.company_id = p_company and m.from_date <= m1 and (m.to_date is null or m.to_date >= m0)), '[]'::jsonb));
end $$;

/* ============================ 11. risk assessment per activity / site ============================ */
create table if not exists public.hse_assess (
  id uuid primary key default gen_random_uuid(),
  seq bigint generated always as identity,
  company_id uuid not null references public.companies(id) on delete cascade,
  activity text not null check (length(btrim(activity)) between 2 and 200),
  site text check (site is null or length(site) <= 200),
  project_id uuid references public.projects(id) on delete set null,
  branch_id uuid references public.branches(id) on delete set null,
  dept_id uuid references public.departments(id) on delete set null,
  assessed_on date not null, review_on date,
  team text check (team is null or length(team) <= 500),
  hazards jsonb not null default '[]' check (jsonb_typeof(hazards) = 'array' and jsonb_array_length(hazards) <= 100),
  status text not null default 'draft' check (status in ('draft', 'submitted', 'approved', 'returned', 'archived')),
  prev_id uuid references public.hse_assess(id) on delete set null,
  note text check (note is null or length(note) <= 2000), return_note text,
  created_by uuid default auth.uid(), created_name text, created_at timestamptz not null default now(), submitted_by uuid, submitted_at timestamptz,
  approved_by uuid, approved_name text, approved_at timestamptz
);
create index if not exists hse_assess_co on public.hse_assess(company_id, status);
create index if not exists hse_assess_project_id_fk on public.hse_assess(project_id);
create index if not exists hse_assess_branch_id_fk on public.hse_assess(branch_id);
create index if not exists hse_assess_dept_id_fk on public.hse_assess(dept_id);
create index if not exists hse_assess_prev_id_fk on public.hse_assess(prev_id);
alter table public.hse_assess enable row level security;
revoke all on public.hse_assess from anon, authenticated;
grant select on public.hse_assess to authenticated;
drop policy if exists hse_assess_r on public.hse_assess;
create policy hse_assess_r on public.hse_assess for select using (((company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp')))
      and (company_id in (select public.unscoped_cos()) or branch_id in (select public.scoped_branch_ids())))
  or (project_id is not null and project_id in (select p.id from public.projects p)));
-- the safety role (as the work permits, 0317) or the project's office / manager for a project's activity
create or replace function public.hse_can(p_company uuid, p_project uuid) returns boolean language sql stable security definer set search_path = public as $$
  select public.hnb_can(p_company, 'hr_emp')
      or (p_project is not null and exists(select 1 from public.projects p where p.id = p_project and p.company_id = p_company
            and (coalesce(public.proj_can(p.company_id), false) or coalesce(public.proj_mgr(p.id), false))))
$$;
-- the score of a hazard line: likelihood × severity, the residual one when entered
create or replace function public.hse_score(h jsonb, p_res boolean) returns int language sql immutable set search_path = public as $$
  select case when p_res and coalesce(h->>'l2', '') ~ '^[1-5]$' and coalesce(h->>'s2', '') ~ '^[1-5]$' then (h->>'l2')::int * (h->>'s2')::int
              when coalesce(h->>'l', '') ~ '^[1-5]$' and coalesce(h->>'s', '') ~ '^[1-5]$' then (h->>'l')::int * (h->>'s')::int else 0 end
$$;
create or replace function public.hse_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; r public.hse_assess; pj uuid := nullif(p->>'project_id', '')::uuid; br uuid := nullif(p->>'branch_id', '')::uuid; hz jsonb; x jsonb;
begin
  if not public.hse_can(p_company, pj) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if pj is not null and not exists(select 1 from public.projects where id = pj and company_id = p_company) then raise exception 'المشروع غير موجود'; end if;
  if br is not null and not exists(select 1 from public.branches where id = br and company_id = p_company) then raise exception 'الفرع غير موجود'; end if;
  if pj is null and not public.hnb_branch_ok(p_company, br) then raise exception 'اختر فرعا من فروعك' using errcode = '42501'; end if;
  if nullif(p->>'dept_id', '') is not null and not exists(select 1 from public.departments where id = (p->>'dept_id')::uuid and company_id = p_company) then raise exception 'القسم غير موجود'; end if;
  if jsonb_typeof(coalesce(p->'hazards', '[]')) <> 'array' or jsonb_array_length(coalesce(p->'hazards', '[]')) > 100 then raise exception 'المخاطر حتى 100'; end if;
  for x in select * from jsonb_array_elements(coalesce(p->'hazards', '[]')) loop
    if length(btrim(coalesce(x->>'hazard', ''))) < 2 or coalesce(x->>'l', '') !~ '^[1-5]$' or coalesce(x->>'s', '') !~ '^[1-5]$'
       or coalesce(nullif(x->>'l2', ''), '1') !~ '^[1-5]$' or coalesce(nullif(x->>'s2', ''), '1') !~ '^[1-5]$' then raise exception 'كل خطر: وصفه، والاحتمال والشدة من 1 إلى 5'; end if;
  end loop;
  select coalesce(jsonb_agg(jsonb_build_object('hazard', left(btrim(hz0->>'hazard'), 300), 'who', left(coalesce(hz0->>'who', ''), 200), 'l', (hz0->>'l')::int, 's', (hz0->>'s')::int,
      'controls', left(coalesce(hz0->>'controls', ''), 1000), 'more', left(coalesce(hz0->>'more', ''), 1000), 'l2', nullif(hz0->>'l2', '')::int, 's2', nullif(hz0->>'s2', '')::int,
      'owner', left(coalesce(hz0->>'owner', ''), 120), 'due', nullif(hz0->>'due', ''), 'done', coalesce((hz0->>'done')::boolean, false)) order by i), '[]')
    into hz from jsonb_array_elements(coalesce(p->'hazards', '[]')) with ordinality z(hz0, i);
  if v is null then
    insert into public.hse_assess(company_id, activity, site, project_id, branch_id, dept_id, assessed_on, review_on, team, hazards, note, created_name)
    values (p_company, btrim(p->>'activity'), public.hnb_txt(p->>'site', 200), pj, br, nullif(p->>'dept_id', '')::uuid, coalesce(nullif(p->>'assessed_on', '')::date, public.riyadh_today()),
            nullif(p->>'review_on', '')::date, public.hnb_txt(p->>'team', 500), hz, public.hnb_txt(p->>'note', 2000), public.signer_name(p_company))
    returning id into v;
  else
    select * into r from public.hse_assess where id = v and company_id = p_company for update;
    if r.id is null or not public.hse_can(p_company, r.project_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
    if r.status not in ('draft', 'returned') then raise exception 'يُعدّل التقييم قبل رفعه للاعتماد'; end if;
    update public.hse_assess set activity = btrim(p->>'activity'), site = public.hnb_txt(p->>'site', 200), project_id = pj, branch_id = br, dept_id = nullif(p->>'dept_id', '')::uuid,
      assessed_on = coalesce(nullif(p->>'assessed_on', '')::date, assessed_on), review_on = nullif(p->>'review_on', '')::date, team = public.hnb_txt(p->>'team', 500), hazards = hz,
      note = public.hnb_txt(p->>'note', 2000), status = 'draft' where id = v;
  end if;
  return v;
end $$;
-- submit → approve / return. Never approved by who prepared or submitted it; never with a critical risk left (score ≥ 15 after controls)
create or replace function public.hse_act(p_id uuid, p_act text, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare r public.hse_assess;
begin
  select * into r from public.hse_assess where id = p_id for update;
  if r.id is null or not public.hse_can(r.company_id, r.project_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_act = 'submit' then
    if r.status not in ('draft', 'returned') then raise exception 'رُفع التقييم من قبل'; end if;
    if jsonb_array_length(r.hazards) = 0 then raise exception 'أضف خطرا واحدا على الأقل'; end if;
    update public.hse_assess set status = 'submitted', submitted_by = (select auth.uid()), submitted_at = now() where id = p_id;
  elsif p_act in ('approve', 'return') then
    if r.status <> 'submitted' then raise exception 'يُعتمد التقييم المرفوع فقط'; end if;
    if ((r.created_by is not distinct from (select auth.uid())) or (r.submitted_by is not distinct from (select auth.uid()))) and not public.sole_owner_ok(r.company_id, array['owner','admin','hr']) then
      raise exception 'يعتمد التقييم شخص غير من أعدّه'; end if;
    if p_act = 'approve' then
      if exists(select 1 from jsonb_array_elements(r.hazards) h where public.hse_score(h, true) >= 15) then raise exception 'لا يُعتمد تقييم فيه خطر متبقٍ حرج: أضف ضوابط تخفضه'; end if;
      update public.hse_assess set status = 'approved', approved_by = (select auth.uid()), approved_name = public.signer_name(r.company_id), approved_at = now() where id = p_id;
      if r.prev_id is not null then update public.hse_assess set status = 'archived' where id = r.prev_id and status = 'approved'; end if;
    else
      if public.hnb_txt(p_note, 1000) is null then raise exception 'اكتب سبب الإعادة'; end if;
      update public.hse_assess set status = 'returned', return_note = public.hnb_txt(p_note, 1000) where id = p_id;
    end if;
  else raise exception 'إجراء غير معروف'; end if;
end $$;
-- tick an extra control as done (on an approved assessment)
create or replace function public.hse_done(p_id uuid, p_n int, p_done boolean) returns void language plpgsql security definer set search_path = public as $$
declare r public.hse_assess;
begin
  select * into r from public.hse_assess where id = p_id for update;
  if r.id is null or not public.hse_can(r.company_id, r.project_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'approved' then raise exception 'على التقييم المعتمد'; end if;
  if p_n is null or p_n < 0 or p_n >= jsonb_array_length(r.hazards) then raise exception 'الخطر غير موجود'; end if;
  update public.hse_assess set hazards = jsonb_set(hazards, array[p_n::text, 'done'], to_jsonb(coalesce(p_done, false))) where id = p_id;
end $$;
-- a review: a new draft from an approved assessment (the old one is archived when the new one is approved)
create or replace function public.hse_review(p_id uuid) returns uuid language plpgsql security definer set search_path = public as $$
declare r public.hse_assess; v uuid;
begin
  select * into r from public.hse_assess where id = p_id;
  if r.id is null or not public.hse_can(r.company_id, r.project_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'approved' then raise exception 'يُراجع التقييم المعتمد'; end if;
  if exists(select 1 from public.hse_assess where prev_id = p_id and status in ('draft', 'submitted', 'returned')) then raise exception 'توجد مراجعة مفتوحة لهذا التقييم'; end if;
  insert into public.hse_assess(company_id, activity, site, project_id, branch_id, dept_id, assessed_on, review_on, team, hazards, prev_id, note, created_name)
  values (r.company_id, r.activity, r.site, r.project_id, r.branch_id, r.dept_id, public.riyadh_today(), null, r.team, r.hazards, p_id, r.note, public.signer_name(r.company_id))
  returning id into v;
  return v;
end $$;

/* ============================ guards, audit and grants ============================ */
do $$
declare t text;
begin
  foreach t in array array['lti_plans','lti_grants','lti_moves','train_bookings','train_marks','prof_wage_rules','ga_agents','ga_txns','ga_log','ga_violations',
    'housing_tickets','housing_insp_tpl','housing_inspections','camp_routes','camp_riders','camp_meal_plans','camp_meal_days','hse_assess'] loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
    execute format('drop trigger if exists %I on public.%I', 'audit_' || t, t);
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t);
  end loop;
end $$;

-- inner steps: closed to callers
revoke all on function public.hnb_can(uuid, text), public.hnb_branch_ok(uuid, uuid), public.hnb_txt(text, int), public.lti_vest_at(numeric, date, int, int, int, date, boolean),
  public.lti_vested(uuid, date), public.train_used(uuid), public.train_promote(uuid), public.prof_rule_of(uuid, text, date), public.ga_is_agent(uuid), public.ga_note(uuid, text, text),
  public.hnb_my_unit(uuid), public.hse_can(uuid, uuid), public.hse_score(jsonb, boolean) from public, anon, authenticated;
-- callable by signed-in users: each one checks its caller
revoke all on function public.lti_plan_save(uuid, jsonb), public.lti_plan_act(uuid, text), public.lti_grant_save(uuid, jsonb), public.lti_grant_decide(uuid, boolean),
  public.lti_grant_end(uuid, date, text), public.lti_move_add(uuid, jsonb), public.lti_register(uuid, date), public.my_lti(uuid),
  public.train_cal(uuid, date, date), public.train_enroll(uuid), public.train_withdraw(uuid), public.train_wait_act(uuid, uuid, text), public.train_mark(uuid, date, uuid[], uuid[]), public.train_close(uuid),
  public.prof_rule_save(uuid, jsonb), public.prof_rule_act(uuid, text), public.prof_wage_check(uuid, text, numeric, numeric, numeric, boolean), public.prof_wage_report(uuid),
  public.ga_agents_set(uuid, uuid[]), public.ga_request(uuid, jsonb), public.ga_assign(uuid, uuid, date, jsonb), public.ga_step(uuid, text, text, jsonb, text), public.ga_fee(uuid, jsonb),
  public.ga_board(uuid), public.my_ga_tasks(uuid), public.ga_viol_save(uuid, jsonb), public.ga_viol_act(uuid, text, jsonb),
  public.my_housing(uuid), public.housing_ticket_open(uuid, jsonb), public.housing_ticket_act(uuid, text, jsonb), public.housing_insp_tpl_set(uuid, jsonb, text), public.housing_insp_start(uuid, uuid, date),
  public.housing_insp_save(uuid, jsonb), public.housing_insp_final(uuid), public.housing_insp_action(uuid, int, boolean), public.housing_overview(uuid),
  public.camp_route_save(uuid, jsonb), public.camp_riders_set(uuid, uuid[]), public.camp_meal_save(uuid, jsonb), public.camp_meal_count(uuid, date, int, text), public.camp_month(uuid, date),
  public.hse_save(uuid, jsonb), public.hse_act(uuid, text, text), public.hse_done(uuid, int, boolean), public.hse_review(uuid) from public, anon;
grant execute on function public.lti_plan_save(uuid, jsonb), public.lti_plan_act(uuid, text), public.lti_grant_save(uuid, jsonb), public.lti_grant_decide(uuid, boolean),
  public.lti_grant_end(uuid, date, text), public.lti_move_add(uuid, jsonb), public.lti_register(uuid, date), public.my_lti(uuid),
  public.train_cal(uuid, date, date), public.train_enroll(uuid), public.train_withdraw(uuid), public.train_wait_act(uuid, uuid, text), public.train_mark(uuid, date, uuid[], uuid[]), public.train_close(uuid),
  public.prof_rule_save(uuid, jsonb), public.prof_rule_act(uuid, text), public.prof_wage_check(uuid, text, numeric, numeric, numeric, boolean), public.prof_wage_report(uuid),
  public.ga_agents_set(uuid, uuid[]), public.ga_request(uuid, jsonb), public.ga_assign(uuid, uuid, date, jsonb), public.ga_step(uuid, text, text, jsonb, text), public.ga_fee(uuid, jsonb),
  public.ga_board(uuid), public.my_ga_tasks(uuid), public.ga_viol_save(uuid, jsonb), public.ga_viol_act(uuid, text, jsonb),
  public.my_housing(uuid), public.housing_ticket_open(uuid, jsonb), public.housing_ticket_act(uuid, text, jsonb), public.housing_insp_tpl_set(uuid, jsonb, text), public.housing_insp_start(uuid, uuid, date),
  public.housing_insp_save(uuid, jsonb), public.housing_insp_final(uuid), public.housing_insp_action(uuid, int, boolean), public.housing_overview(uuid),
  public.camp_route_save(uuid, jsonb), public.camp_riders_set(uuid, uuid[]), public.camp_meal_save(uuid, jsonb), public.camp_meal_count(uuid, date, int, text), public.camp_month(uuid, date),
  public.hse_save(uuid, jsonb), public.hse_act(uuid, text, text), public.hse_done(uuid, int, boolean), public.hse_review(uuid) to authenticated;
notify pgrst, 'reload schema';
