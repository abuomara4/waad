-- 0319 «غير موجودة» — HR, part A (2026-12-23). Eleven capabilities the review found missing:
--   1. dated copies of the org structure and restructuring drafts compared with the structure in force before they are applied
--   2. payslips to the employees' e-mail from the company's own mailbox (the screen opens a ready message per employee; this logs who was sent)
--   3. payroll timing for 5,000 employees (supabase/tests/load/payroll_load.sh — not part of run.sh)
--   4. housing given in kind in the GOSI contribution base: a company setting «للتحقق» (no official figure verified), off until the company enters it
--   5. a wage-protection compliance index over the months (paid by the company's pay day)
--   6. in-device signs at the punch (stale or round location, a face missing or several faces) shown with the other attendance signs
--   7. one monthly attendance report by branch and department
--   8. every employee's leave balance on a chosen day
--   9. employee referrals with a bonus after a waiting period
--  10. onboarding progress by department and by party; tasks closed by issuing custody, a login or a system access
--  11. the performance cycle as one sequence (set-up → self → manager → calibration → raise)

/* ============================ 1. org structure copies and restructuring drafts ============================ */
create table if not exists public.org_plans (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('snapshot', 'draft')),
  name text not null check (length(btrim(name)) between 2 and 120),
  as_of date not null,
  rows jsonb not null default '[]' check (jsonb_typeof(rows) = 'array'),
  vacancies jsonb not null default '[]' check (jsonb_typeof(vacancies) = 'array'),
  status text not null default 'open' check (status in ('open', 'applied', 'archived')),
  note text check (note is null or length(note) <= 1000),
  created_by uuid default auth.uid(), created_name text, created_at timestamptz not null default now(),
  applied_by uuid, applied_at timestamptz, base_id uuid references public.org_plans(id) on delete set null
);
create index if not exists org_plans_co on public.org_plans(company_id, kind, as_of desc);
create index if not exists org_plans_base_id_fk on public.org_plans(base_id);
alter table public.org_plans enable row level security;
revoke all on public.org_plans from anon, authenticated;
grant select on public.org_plans to authenticated;
-- the whole company's structure with salaries: owner/admin/HR who see every branch
drop policy if exists org_plans_r on public.org_plans;
create policy org_plans_r on public.org_plans for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) and company_id in (select public.unscoped_cos()));

create or replace function public.org_ok(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, array['owner','admin','hr']), false) and p_company in (select public.unscoped_cos())
$$;
-- four eyes (as iban_change_decide 0288): who made or explained something does not approve it himself; the owner alone may,
-- and only when no other live member holds one of p_roles (a one-manager company). Used by 0319–0321.
create or replace function public.sole_owner_ok(p_company uuid, p_roles text[]) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, array['owner']), false) and not exists(
    select 1 from public.members m where m.company_id = p_company and m.user_id is distinct from (select auth.uid()) and coalesce(public.member_live(m.employee_id, m.role), false)
       and (m.role = any(p_roles) or coalesce(m.extra_roles && p_roles, false)))
$$;
-- the structure in force: one row per employee on the job, monthly cost = basic + housing + transport + current allowances
create or replace function public.org_rows(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'no', e.emp_no, 'name', e.full_name, 'mgr', e.manager_id, 'dept', e.department_id, 'branch', e.branch_id,
      'title', coalesce(e.job_title, ''), 'cost', round(e.basic + e.housing + e.transport + coalesce(a.amt, 0), 2)) order by e.emp_no), '[]'::jsonb)
    from public.employees e
    left join lateral (select sum(x.amount) amt from public.employee_allowances x where x.employee_id = e.id and x.start_on <= public.riyadh_today()
                         and (x.end_on is null or x.end_on >= public.riyadh_today())) a on true
   where e.company_id = p_company and e.hire_date <= public.riyadh_today() and (e.end_date is null or e.end_date >= public.riyadh_today())
$$;
create or replace function public.org_plan_current(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.org_ok(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return public.org_rows(p_company);
end $$;
-- a dated copy of the structure as it is today
create or replace function public.org_plan_take(p_company uuid, p_name text) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  if not public.org_ok(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.org_plans(company_id, kind, name, as_of, rows, created_name)
  values (p_company, 'snapshot', coalesce(nullif(btrim(p_name), ''), 'نسخة الهيكل ' || public.riyadh_today()), public.riyadh_today(), public.org_rows(p_company), public.signer_name(p_company))
  returning id into v;
  return v;
end $$;
-- a restructuring draft: starts from the structure in force (or from a saved copy)
create or replace function public.org_plan_draft(p_company uuid, p_name text, p_from uuid default null) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid; src public.org_plans;
begin
  if not public.org_ok(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_from is not null then
    select * into src from public.org_plans where id = p_from and company_id = p_company;
    if src.id is null then raise exception 'النسخة غير موجودة'; end if;
  end if;
  insert into public.org_plans(company_id, kind, name, as_of, rows, vacancies, created_name, base_id)
  values (p_company, 'draft', coalesce(nullif(btrim(p_name), ''), 'مسودة إعادة هيكلة'), public.riyadh_today(), coalesce(src.rows, public.org_rows(p_company)), coalesce(src.vacancies, '[]'),
          public.signer_name(p_company), p_from)
  returning id into v;
  return v;
end $$;
-- save a draft: each row keeps its employee and may change manager, department, title, monthly cost, or be marked as leaving the structure
create or replace function public.org_plan_save(p_id uuid, p_rows jsonb, p_vac jsonb, p_name text) returns void language plpgsql security definer set search_path = public as $$
declare d public.org_plans; r jsonb; ids uuid[]; cur uuid; n int; outs uuid[];
begin
  select * into d from public.org_plans where id = p_id for update;
  if d.id is null or not public.org_ok(d.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if d.kind <> 'draft' or d.status <> 'open' then raise exception 'تُعدَّل المسودة المفتوحة فقط'; end if;
  if jsonb_typeof(coalesce(p_rows, 'null')) <> 'array' or jsonb_array_length(p_rows) > 20000 then raise exception 'صفوف الهيكل غير صحيحة'; end if;
  if jsonb_typeof(coalesce(p_vac, '[]')) <> 'array' or jsonb_array_length(coalesce(p_vac, '[]')) > 500 then raise exception 'الشواغر حتى 500'; end if;
  select array_agg((x->>'id')::uuid), array_agg((x->>'id')::uuid) filter (where coalesce((x->>'out')::boolean, false)) into ids, outs from jsonb_array_elements(p_rows) x;
  ids := coalesce(ids, '{}'); outs := coalesce(outs, '{}');
  if (select count(*) from public.employees where company_id = d.company_id and id = any(ids)) <> cardinality(ids) then raise exception 'في المسودة موظف ليس من المنشأة'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    if nullif(r->>'mgr', '') is not null and (not ((r->>'mgr')::uuid = any(ids)) or (r->>'mgr')::uuid = any(outs)) then
      raise exception 'المدير المباشر لـ% ليس في الهيكل الجديد', r->>'name'; end if;
    if nullif(r->>'dept', '') is not null and not exists(select 1 from public.departments where id = (r->>'dept')::uuid and company_id = d.company_id) then raise exception 'القسم غير موجود'; end if;
    if coalesce(r->>'cost', '0') !~ '^[0-9]{1,9}(\.[0-9]{1,2})?$' then raise exception 'التكلفة الشهرية رقم موجب'; end if;
    if length(coalesce(r->>'title', '')) > 150 then raise exception 'المسمى حتى 150 حرفا'; end if;
    -- no circle: walk up the managers inside the draft
    cur := nullif(r->>'mgr', '')::uuid; n := 0;
    while cur is not null and n < 500 loop
      if cur = (r->>'id')::uuid then raise exception 'تسلسل دائري عند %', r->>'name'; end if;
      select nullif(x->>'mgr', '')::uuid into cur from jsonb_array_elements(p_rows) x where (x->>'id')::uuid = cur limit 1;
      n := n + 1;
    end loop;
  end loop;
  for r in select * from jsonb_array_elements(coalesce(p_vac, '[]')) loop
    if length(btrim(coalesce(r->>'title', ''))) < 2 or coalesce(r->>'n', '1') !~ '^[0-9]{1,3}$' or coalesce(r->>'cost', '0') !~ '^[0-9]{1,9}(\.[0-9]{1,2})?$'
       or (nullif(r->>'dept', '') is not null and not exists(select 1 from public.departments where id = (r->>'dept')::uuid and company_id = d.company_id)) then
      raise exception 'شاغر غير مكتمل: %', coalesce(r->>'title', ''); end if;
  end loop;
  update public.org_plans set rows = p_rows, vacancies = coalesce(p_vac, '[]'), name = coalesce(nullif(btrim(p_name), ''), name) where id = p_id;
end $$;
-- apply a draft (owner/admin): a copy of the structure in force is kept first, then manager, department and title change.
-- Salaries are not changed here (they go through the salary review); leaving staff and vacancies are listed, never acted on.
create or replace function public.org_plan_apply(p_id uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare d public.org_plans; snap uuid; r jsonb; e public.employees; n int := 0; outs int := 0; nm text;
begin
  select * into d from public.org_plans where id = p_id for update;
  if d.id is null or not public.org_ok(d.company_id) or not coalesce(public.has_role(d.company_id, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if d.kind <> 'draft' or d.status <> 'open' then raise exception 'طُبّقت المسودة أو أُغلقت'; end if;
  -- four eyes: the draft is applied by someone other than who prepared it (the owner alone only in a one-manager company)
  if d.created_by is not distinct from (select auth.uid()) and not public.sole_owner_ok(d.company_id, array['owner','admin']) then
    raise exception 'يطبّق المسودة شخص غير من أعدّها'; end if;
  -- a manager named in the draft must still be on the job today (the draft may have been saved before he left)
  select q->>'name' into nm from jsonb_array_elements(d.rows) q
   where nullif(q->>'mgr', '') is not null
     and exists(select 1 from public.employees x where x.id = (q->>'id')::uuid and x.company_id = d.company_id and (x.end_date is null or x.end_date >= public.riyadh_today()))
     and not exists(select 1 from public.employees m where m.id = (q->>'mgr')::uuid and m.company_id = d.company_id and (m.end_date is null or m.end_date >= public.riyadh_today()))
   limit 1;
  if nm is not null then raise exception 'المدير المباشر لـ% لم يعد على رأس العمل: عدّل المسودة', nm; end if;
  snap := public.org_plan_take(d.company_id, 'قبل تطبيق: ' || d.name);
  -- two passes so that swapping two managers never looks like a circle half-way
  for r in select * from jsonb_array_elements(d.rows) loop
    select * into e from public.employees where id = (r->>'id')::uuid and company_id = d.company_id and (end_date is null or end_date >= public.riyadh_today());
    if e.id is not null and e.manager_id is distinct from nullif(r->>'mgr', '')::uuid then update public.employees set manager_id = null where id = e.id; end if;
  end loop;
  for r in select * from jsonb_array_elements(d.rows) loop
    select * into e from public.employees where id = (r->>'id')::uuid and company_id = d.company_id and (end_date is null or end_date >= public.riyadh_today());
    if e.id is null then continue; end if;
    if coalesce((r->>'out')::boolean, false) then outs := outs + 1; end if;
    if e.manager_id is distinct from nullif(r->>'mgr', '')::uuid or e.department_id is distinct from nullif(r->>'dept', '')::uuid
       or coalesce(e.job_title, '') is distinct from coalesce(r->>'title', '') then
      update public.employees set manager_id = nullif(r->>'mgr', '')::uuid, department_id = nullif(r->>'dept', '')::uuid,
             job_title = coalesce(nullif(btrim(r->>'title'), ''), job_title) where id = e.id;
      n := n + 1;
    end if;
  end loop;
  update public.org_plans set status = 'applied', applied_by = (select auth.uid()), applied_at = now() where id = p_id;
  return jsonb_build_object('changed', n, 'leaving', outs, 'vacancies', jsonb_array_length(d.vacancies), 'snapshot', snap);
end $$;
create or replace function public.org_plan_archive(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare d public.org_plans;
begin
  select * into d from public.org_plans where id = p_id;
  if d.id is null or not public.org_ok(d.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if d.status = 'applied' then raise exception 'المسودة المطبقة تبقى للمرجع'; end if;
  update public.org_plans set status = 'archived' where id = p_id;
end $$;

/* ============================ 2. payslips sent from the company's mailbox ============================ */
create table if not exists public.payslip_sends (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  run_id uuid not null references public.payroll_runs(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  sent_at timestamptz not null default now(), sent_by uuid default auth.uid(),
  unique (run_id, employee_id)
);
create index if not exists payslip_sends_co on public.payslip_sends(company_id);
create index if not exists payslip_sends_emp on public.payslip_sends(employee_id);
alter table public.payslip_sends enable row level security;
revoke all on public.payslip_sends from anon, authenticated;
grant select on public.payslip_sends to authenticated;
drop policy if exists payslip_sends_r on public.payslip_sends;
create policy payslip_sends_r on public.payslip_sends for select using ((company_id in (select public.role_cos(array['owner','admin','hr','finance'])) or company_id in (select public.perm_cos('hr_pay')))
  and (company_id in (select public.unscoped_cos()) or public.emp_branch_ok(company_id, employee_id)));

-- the approved run's lines with each employee's e-mail and whether the payslip went out
create or replace function public.payslip_mail_list(p_run uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r public.payroll_runs;
begin
  select * into r from public.payroll_runs where id = p_run;
  if r.id is null or not public.pay_read_ok(r.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status not in ('approved', 'paid') then raise exception 'تُرسل القسائم بعد اعتماد المسير'; end if;
  return jsonb_build_object('year', r.year, 'month', r.month, 'rows', coalesce((select jsonb_agg(jsonb_build_object('emp', e.id, 'no', e.emp_no, 'name', e.full_name, 'email', nullif(btrim(e.email), ''),
      'gross', l.gross, 'net', l.net, 'sent_at', s.sent_at) order by e.emp_no)
    from public.payroll_lines l join public.employees e on e.id = l.employee_id
    left join public.payslip_sends s on s.run_id = l.run_id and s.employee_id = l.employee_id
   where l.run_id = p_run and (r.company_id in (select public.unscoped_cos()) or public.emp_branch_ok(r.company_id, e.id))), '[]'::jsonb));
end $$;
create or replace function public.payslip_mail_mark(p_run uuid, p_emps uuid[]) returns int language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; n int;
begin
  select * into r from public.payroll_runs where id = p_run;
  if r.id is null or not public.pay_read_ok(r.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status not in ('approved', 'paid') then raise exception 'تُرسل القسائم بعد اعتماد المسير'; end if;
  if cardinality(coalesce(p_emps, '{}')) > 20000 then raise exception 'عدد كبير'; end if;
  insert into public.payslip_sends(company_id, run_id, employee_id)
  select r.company_id, p_run, l.employee_id from public.payroll_lines l
   where l.run_id = p_run and l.employee_id = any(p_emps) and (r.company_id in (select public.unscoped_cos()) or public.emp_branch_ok(r.company_id, l.employee_id))
  on conflict (run_id, employee_id) do update set sent_at = now(), sent_by = (select auth.uid());
  get diagnostics n = row_count;
  return n;
end $$;

/* ============================ 4. housing in kind in the GOSI base (company setting «للتحقق») ============================ */
alter table public.employees add column if not exists housing_in_kind boolean not null default false;
alter table public.employees add column if not exists housing_in_kind_since date;   -- the day it was switched on (the GOSI report shows the base change)
alter table public.companies add column if not exists gosi_inkind_months numeric(4,2) check (gosi_inkind_months is null or gosi_inkind_months between 0 and 12);
-- the housing part of the base: for an employee housed in kind, the months of basic wage a year the company entered after checking
-- with GOSI (basic × months ÷ 12), never less than a cash housing allowance he also has. No figure is set by Waad: empty = cash only.
create or replace function public.gosi_housing_for(e public.employees, p_basic numeric, p_housing numeric) returns numeric
language sql stable security definer set search_path = public as $$
  select case when e.housing_in_kind and c.gosi_inkind_months is not null
              then greatest(coalesce(p_housing, 0), round(coalesce(p_basic, 0) * c.gosi_inkind_months / 12, 2)) else p_housing end
    from (select (select gosi_inkind_months from public.companies where id = e.company_id) gosi_inkind_months) c
$$;
create or replace function public.gosi_emp_for(e public.employees, p_basic numeric, p_housing numeric, p_new boolean, p_as_of date) returns numeric
language sql stable set search_path = public as $$
  select case when not e.is_saudi and e.gcc_emp_pct is not null then round(public.gosi_base(p_basic, public.gosi_housing_for(e, p_basic, p_housing)) * e.gcc_emp_pct / 100, 2)
              else public.gosi_employee(e.is_saudi, p_basic, public.gosi_housing_for(e, p_basic, p_housing), p_new, p_as_of) end
$$;
create or replace function public.gosi_er_for(e public.employees, p_basic numeric, p_housing numeric, p_new boolean, p_as_of date) returns numeric
language sql stable set search_path = public as $$
  select case when not e.is_saudi and e.gcc_er_pct is not null then round(public.gosi_base(p_basic, public.gosi_housing_for(e, p_basic, p_housing)) * e.gcc_er_pct / 100, 2)
              else public.gosi_employer(e.is_saudi, p_basic, public.gosi_housing_for(e, p_basic, p_housing), p_new, p_as_of) end
$$;
create or replace function public.gosi_inkind_set(p_company uuid, p_months numeric) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if p_months is not null and (p_months < 0 or p_months > 12) then raise exception 'عدد الأشهر من 0 إلى 12'; end if;
  update public.companies set gosi_inkind_months = p_months where id = p_company;
end $$;
create or replace function public.housing_inkind_set(p_company uuid, p_emp uuid, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
begin
  if not (coalesce(public.has_role(p_company, array['owner','admin','hr']), false) or coalesce(public.fin_can(p_company, 'hr_pay_prep'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.employees where id = p_emp and company_id = p_company) or not coalesce(public.emp_branch_ok(p_company, p_emp), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.employees set housing_in_kind = coalesce(p_on, false),
         housing_in_kind_since = case when not coalesce(p_on, false) then null when housing_in_kind then housing_in_kind_since else public.riyadh_today() end
   where id = p_emp and company_id = p_company;
end $$;
-- the GOSI report (last 0138) on the same base as the deductions: an employee housed in kind shows the in-kind housing part, and the
-- month it was switched on shows as a base change to declare (the previous month's base stays the cash one)
CREATE OR REPLACE FUNCTION public.gosi_report(p_run uuid)
 RETURNS TABLE(employee_id uuid, is_saudi boolean, new_regime boolean, base numeric, employee_share numeric, employer_share numeric, prev_base numeric, status text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.payroll_runs; ms date; me date; pms date; pme date; pr uuid;
begin
  select * into r from public.payroll_runs where id = p_run;
  if not found then raise exception 'المسير غير موجود'; end if;
  if not (coalesce(public.has_role(r.company_id, array['owner','admin','hr','finance']), false) or coalesce(public.fin_can(r.company_id, 'hr_pay'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  ms := make_date(r.year, r.month, 1); me := (ms + interval '1 month - 1 day')::date;
  pms := (ms - interval '1 month')::date; pme := ms - 1;
  select id into pr from public.payroll_runs where company_id = r.company_id and year = extract(year from pms)::int and month = extract(month from pms)::int;
  return query
  select l.employee_id, e.is_saudi, public.gosi_is_new(e.gosi_new, e.hire_date),
         public.gosi_base(w.rate_basic, public.gosi_housing_for(e, w.rate_basic, w.rate_housing)), l.gosi, l.employer_gosi,
         case when pr is not null and exists(select 1 from public.payroll_lines x where x.run_id = pr and x.employee_id = l.employee_id)
              then (select public.gosi_base(p.rate_basic, case when e.housing_in_kind and coalesce(e.housing_in_kind_since < ms, true)
                                                               then public.gosi_housing_for(e, p.rate_basic, p.rate_housing) else p.rate_housing end)
                      from public.wage_month(l.employee_id, pms, pme) p) end,
         case when e.end_date between ms and me then 'left'
              when e.hire_date between ms and me or (pr is not null and not exists(select 1 from public.payroll_lines x where x.run_id = pr and x.employee_id = l.employee_id)) then 'new'
              else '' end
    from public.payroll_lines l join public.employees e on e.id = l.employee_id
    cross join lateral (select * from public.wage_month(l.employee_id, ms, me)) w
   where l.run_id = p_run and public.emp_branch_ok(r.company_id, l.employee_id)
   order by e.emp_no;
end $function$;
create or replace function public.housing_inkind_list(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.pay_read_ok(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('months', (select gosi_inkind_months from public.companies where id = p_company),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('emp', e.id, 'no', e.emp_no, 'name', e.full_name, 'saudi', e.is_saudi, 'basic', e.basic, 'housing', e.housing, 'on', e.housing_in_kind,
        'base_now', public.gosi_base(e.basic, e.housing), 'base_inkind', public.gosi_base(e.basic, public.gosi_housing_for(e, e.basic, e.housing))) order by e.housing_in_kind desc, e.emp_no)
      from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= public.riyadh_today())
        and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id))), '[]'::jsonb));
end $$;

/* ============================ 5. wage-protection compliance over the months ============================ */
-- each month's payroll against its due day (the company's pay day, the month's last day when none — Art. 90, as wages_late 0305):
-- paid on time, paid late (days), approved and not paid, none; plus how many lines carried an IBAN (the wage file needs it).
-- A member limited to some branches counts only the lines of those branches' employees (as payslip_mail_list).
create or replace function public.wps_index(p_company uuid, p_months int default 12) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare k int := least(greatest(coalesce(p_months, 12), 3), 36); rows jsonb; td date := public.riyadh_today();
begin
  if not public.pay_read_ok(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select coalesce(jsonb_agg(x order by x->>'ym' desc), '[]'::jsonb) into rows from (
    select jsonb_build_object('ym', to_char(m.d, 'YYYY-MM'), 'due', du.due, 'run', r.id, 'status', coalesce(r.status, 'none'), 'paid_on', (r.paid_at at time zone 'Asia/Riyadh')::date,
      'late_days', case when r.paid_at is not null then greatest(0, (r.paid_at at time zone 'Asia/Riyadh')::date - du.due) when du.due < td then td - du.due end,
      'state', case when r.paid_at is not null and (r.paid_at at time zone 'Asia/Riyadh')::date <= du.due then 'on_time' when r.paid_at is not null then 'late'
                    when du.due >= td then 'not_due' else 'unpaid' end,
      'lines', coalesce(l.n, 0), 'iban', coalesce(l.iban, 0), 'net', coalesce(l.net, 0)) x
      from public.companies c
      cross join lateral (select (date_trunc('month', td) - make_interval(months => g))::date d from generate_series(0, k - 1) g) m
      cross join lateral (select least((m.d + interval '1 month - 1 day')::date, m.d + coalesce(c.pay_day, 31) - 1) due) du
      left join public.payroll_runs r on r.company_id = c.id and r.year = extract(year from m.d) and r.month = extract(month from m.d)
      left join lateral (select count(*) n, count(*) filter (where e.iban is not null and e.iban ~ '^SA[0-9]{22}$') iban, sum(pl.net) net
                           from public.payroll_lines pl join public.employees e on e.id = pl.employee_id
                          where pl.run_id = r.id and (c.id in (select public.unscoped_cos()) or public.emp_branch_ok(c.id, e.id))) l on true
     where c.id = p_company and m.d >= date_trunc('month', c.created_at)::date) y(x);
  return jsonb_build_object('rows', rows,
    'due', (select count(*) from jsonb_array_elements(rows) z where z->>'state' in ('on_time', 'late', 'unpaid')),
    'on_time', (select count(*) from jsonb_array_elements(rows) z where z->>'state' = 'on_time'),
    'late', (select count(*) from jsonb_array_elements(rows) z where z->>'state' = 'late'),
    'unpaid', (select count(*) from jsonb_array_elements(rows) z where z->>'state' = 'unpaid'),
    'lines', (select coalesce(sum((z->>'lines')::int), 0) from jsonb_array_elements(rows) z), 'iban', (select coalesce(sum((z->>'iban')::int), 0) from jsonb_array_elements(rows) z),
    'pay_day', (select pay_day from public.companies where id = p_company));
end $$;

/* ============================ 6. in-device signs at the punch ============================ */
create table if not exists public.att_device_flags (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  day date not null, action text not null check (action in ('in', 'out')),
  flags text[] not null check (cardinality(flags) between 1 and 8 and flags <@ array['stale_fix','round_coords','perfect_acc','speed','no_face','many_faces']::text[]),
  at timestamptz not null default now(),
  unique (employee_id, day, action)
);
create index if not exists att_device_flags_co on public.att_device_flags(company_id, day);
alter table public.att_device_flags enable row level security;
revoke all on public.att_device_flags from anon, authenticated;
grant select on public.att_device_flags to authenticated;
drop policy if exists att_device_flags_r on public.att_device_flags;
create policy att_device_flags_r on public.att_device_flags for select using ((company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_att')))
  and (company_id in (select public.unscoped_cos()) or public.emp_branch_ok(company_id, employee_id)));
-- the employee's own device reports what it saw at this punch (the latest punch of today decides in or out)
create or replace function public.att_flags_put(p_company uuid, p_flags text[]) returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); a public.attendance; act text;
begin
  if me is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  p_flags := array(select distinct f from unnest(coalesce(p_flags, '{}')) f where f = any(array['stale_fix','round_coords','perfect_acc','speed','no_face','many_faces']));
  if cardinality(p_flags) = 0 then return; end if;
  select * into a from public.attendance where employee_id = me and day >= public.riyadh_today() - 1 order by coalesce(check_out, check_in) desc limit 1;
  if a.id is null or coalesce(a.check_out, a.check_in) < now() - interval '10 minutes' then return; end if;   -- only right after a punch
  act := case when a.check_out is null then 'in' else 'out' end;
  insert into public.att_device_flags(company_id, employee_id, day, action, flags) values (p_company, me, a.day, act, p_flags)
  on conflict (employee_id, day, action) do update set flags = excluded.flags, at = now();
end $$;
-- 0305's review list plus the device's own signs
create or replace function public.att_suspects(p_company uuid, p_from date, p_to date) returns table(emp uuid, day date, kind text, detail text) language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.hr4_can(p_company, 'hr_att'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 92 then raise exception 'الفترة حتى 3 أشهر'; end if;
  return query
  with p as (
    select a.employee_id e, a.day d, v.t, v.la, v.ln, v.ac, v.ph from public.attendance a
      cross join lateral (values (a.check_in, a.in_lat, a.in_lng, a.in_acc, a.in_photo), (a.check_out, a.out_lat, a.out_lng, a.out_acc, a.out_photo)) v(t, la, ln, ac, ph)
     where a.company_id = p_company and a.day between p_from and p_to and v.t is not null and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, a.employee_id))),
  same as (select p.e, p.la, p.ln, count(distinct p.d) n, max(p.d) d from p where p.la is not null group by p.e, p.la, p.ln having count(distinct p.d) >= 5),
  pic as (select p.e, md5(p.ph) h, count(*) n, max(p.d) d from p where p.ph is not null group by p.e, md5(p.ph) having count(*) > 1),
  mv as (select p.e, p.d, p.t, p.la, p.ln, lag(p.t) over w pt, lag(p.la) over w pla, lag(p.ln) over w pln from p where p.la is not null window w as (partition by p.e order by p.t))
  select same.e, same.d, 'same_point', same.n || ' أيام' from same
  union all select pic.e, pic.d, 'same_photo', pic.n || ' مرات' from pic
  union all select distinct p.e, p.d, 'no_accuracy', null::text from p where p.la is not null and coalesce(p.ac, 0) <= 0
  union all select distinct a.e, a.d, 'together', (select x.full_name from public.employees x where x.id = b.e) from p a join p b on b.d = a.d and b.e <> a.e and b.la = a.la and b.ln = a.ln and abs(extract(epoch from a.t - b.t)) <= 120 where a.la is not null
  union all select mv.e, mv.d, 'jump', round((public.geo_km(mv.pla, mv.pln, mv.la, mv.ln))::numeric, 0) || ' كم' from mv
     where mv.pt is not null and public.geo_km(mv.pla, mv.pln, mv.la, mv.ln) > 50 and public.geo_km(mv.pla, mv.pln, mv.la, mv.ln) / greatest(extract(epoch from mv.t - mv.pt) / 3600.0, 0.02) > 900
  union all select f.employee_id, f.day, 'dev_' || x.k, case f.action when 'in' then 'حضور' else 'انصراف' end from public.att_device_flags f cross join lateral unnest(f.flags) x(k)
     where f.company_id = p_company and f.day between p_from and p_to and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, f.employee_id));
end $$;

/* ============================ 7. monthly attendance report by branch and department ============================ */
create or replace function public.att_month_report(p_company uuid, p_month date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare ms date := date_trunc('month', p_month)::date; me date; td date := public.riyadh_today();
begin
  if not (coalesce(public.hr4_can(p_company, 'hr_att'), false) or coalesce(public.has_role(p_company, array['finance']), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_month is null or ms > td then raise exception 'اختر شهرا ماضيا أو الشهر الحالي'; end if;
  me := least((ms + interval '1 month - 1 day')::date, td);
  return jsonb_build_object('from', ms, 'to', me, 'rows', coalesce((select jsonb_agg(jsonb_build_object('emp', e.id, 'no', e.emp_no, 'name', e.full_name,
      'branch', b.name, 'dept', d.name, 'present', coalesce(a.present, 0), 'noout', coalesce(a.noout, 0), 'absent', coalesce(m.absent_days, 0),
      'leave', coalesce(lv.days, 0), 'late_min', coalesce(m.late_min, 0), 'early_min', coalesce(a.early, 0), 'ot_min', coalesce(m.ot_min, 0), 'worked_min', coalesce(a.worked, 0)) order by b.name nulls last, d.name nulls last, e.emp_no)
    from public.employees e
    left join public.branches b on b.id = e.branch_id
    left join public.departments d on d.id = e.department_id
    left join lateral (select count(*) filter (where x.check_in is not null) present, count(*) filter (where x.check_out is null and x.day < td) noout,
                              sum(coalesce(x.early_min, 0)) early, sum(coalesce(x.worked_min, 0)) worked
                         from public.attendance x where x.employee_id = e.id and x.day between ms and me) a on true
    left join lateral (select sum(least(q.to_date, me) - greatest(q.from_date, ms) + 1) days from public.requests q
                        where q.employee_id = e.id and q.kind = 'leave' and q.status = 'approved' and q.from_date <= me and q.to_date >= ms) lv on true
    left join lateral (select * from public.att_month(e.id, ms, me)) m on true
   where e.company_id = p_company and not e.att_exempt and e.hire_date <= me and (e.end_date is null or e.end_date >= ms)
     and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id))), '[]'::jsonb));
end $$;

/* ============================ 8. every employee's leave balance on a day ============================ */
create or replace function public.leave_balances_at(p_company uuid, p_as_of date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d date := coalesce(p_as_of, public.riyadh_today());
begin
  if not (coalesce(public.hr4_can(p_company, 'hr_att'), false) or coalesce(public.pay_read_ok(p_company), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if d > public.riyadh_today() + 366 then raise exception 'التاريخ بعيد جدا'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('emp', e.id, 'no', e.emp_no, 'name', e.full_name, 'branch', b.name, 'dept', d2.name, 'hire', e.hire_date,
      'accrued', round(x.accrued, 2), 'balance', u.bal, 'taken', round(x.accrued - u.bal, 2),
      'booked', (select coalesce(sum(q.days), 0) from public.requests q where q.employee_id = e.id and q.kind = 'leave' and q.sub = 'annual' and q.status in ('pending', 'approved') and q.from_date > d),
      'daily', round((e.basic + e.housing + e.transport) / 30, 2)) order by e.emp_no)
    from public.employees e
    left join public.branches b on b.id = e.branch_id
    left join public.departments d2 on d2.id = e.department_id
    cross join lateral public.annual_leave_raw(e, d) x
    -- annual_leave_unused (0261) inline, so the accrual is worked out once per employee (5,000 employees: 6.6 s → see payroll_load.sh)
    cross join lateral (select round(x.accrued - coalesce((select sum(case when q.to_date <= d then q.days
                               else round(q.days * (d - q.from_date + 1)::numeric / greatest(q.to_date - q.from_date + 1, 1), 2) end)
                          from public.requests q where q.employee_id = e.id and q.kind = 'leave' and q.sub = 'annual' and q.status = 'approved' and q.from_date <= d
                           and (e.leave_open_date is null or q.from_date > e.leave_open_date)), 0), 2) bal) u
   where e.company_id = p_company and e.hire_date <= d and (e.end_date is null or e.end_date >= d)
     and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id))), '[]'::jsonb);
end $$;

/* ============================ 9. employee referrals with a bonus ============================ */
alter table public.companies add column if not exists referral_cfg jsonb not null default '{}' check (jsonb_typeof(referral_cfg) = 'object');
create table if not exists public.job_referrals (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  opening_id uuid not null references public.job_openings(id) on delete cascade,
  referrer_id uuid not null references public.employees(id) on delete cascade,
  candidate_id uuid references public.candidates(id) on delete set null,
  full_name text not null check (length(btrim(full_name)) between 3 and 150),
  phone text check (phone is null or phone ~ '^\+?[0-9]{8,15}$'),
  email text check (email is null or (length(email) <= 150 and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$')),
  relation text check (relation is null or length(relation) <= 100),
  note text check (note is null or length(note) <= 1000),
  status text not null default 'submitted' check (status in ('submitted', 'in_process', 'hired', 'rejected', 'withdrawn')),
  bonus numeric(12,2) check (bonus is null or bonus >= 0),
  bonus_status text not null default 'none' check (bonus_status in ('none', 'waiting', 'paid', 'void')),
  bonus_due_on date, paid_on date, paid_ref text check (paid_ref is null or length(paid_ref) <= 120), paid_by uuid,
  void_note text check (void_note is null or length(void_note) <= 300),
  created_at timestamptz not null default now()
);
create index if not exists job_referrals_co on public.job_referrals(company_id, status);
create index if not exists job_referrals_ref on public.job_referrals(referrer_id);
create index if not exists job_referrals_cand on public.job_referrals(candidate_id);
create index if not exists job_referrals_opening_id_fk on public.job_referrals(opening_id);
alter table public.job_referrals enable row level security;
revoke all on public.job_referrals from anon, authenticated;
grant select on public.job_referrals to authenticated;
drop policy if exists job_referrals_r on public.job_referrals;
create policy job_referrals_r on public.job_referrals for select using (referrer_id in (select public.my_emp_ids())
  or company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_recruit')));

-- {on, bonus, wait_days (after the hire; probation is 90 days, Art. 53), note}
create or replace function public.referral_cfg_set(p_company uuid, p jsonb) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if coalesce(p->>'bonus', '0') !~ '^[0-9]{1,7}(\.[0-9]{1,2})?$' or coalesce(p->>'wait_days', '90') !~ '^[0-9]{1,3}$' or length(coalesce(p->>'note', '')) > 1000 then
    raise exception 'إعدادات الترشيح غير صحيحة'; end if;
  update public.companies set referral_cfg = jsonb_build_object('on', coalesce((p->>'on')::boolean, false), 'bonus', coalesce((p->>'bonus')::numeric, 0),
    'wait_days', coalesce((p->>'wait_days')::int, 90), 'note', nullif(btrim(coalesce(p->>'note', '')), '')) where id = p_company;
end $$;
-- what an employee may refer to: the open jobs, with the programme's terms
create or replace function public.referral_openings(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); cfg jsonb;
begin
  if me is null and not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select referral_cfg into cfg from public.companies where id = p_company;
  return jsonb_build_object('cfg', cfg, 'openings', case when coalesce((cfg->>'on')::boolean, false) then coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'title', o.title, 'dept', d.name) order by o.created_at desc)
    from public.job_openings o left join public.departments d on d.id = o.department_id where o.company_id = p_company and o.status = 'open'), '[]'::jsonb) else '[]'::jsonb end);
end $$;
-- an employee refers someone: the person joins the opening's candidates (source «ترشيح موظف»)
create or replace function public.referral_submit(p_company uuid, p_opening uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); cfg jsonb; o public.job_openings; cid uuid; rid uuid; ph text; em text;
begin
  if me is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select referral_cfg into cfg from public.companies where id = p_company;
  if not coalesce((cfg->>'on')::boolean, false) then raise exception 'برنامج الترشيح غير مفعّل في المنشأة'; end if;
  select * into o from public.job_openings where id = p_opening and company_id = p_company;
  if o.id is null or o.status <> 'open' then raise exception 'الوظيفة غير متاحة'; end if;
  ph := nullif(regexp_replace(coalesce(p->>'phone', ''), '[\s-]', '', 'g'), ''); em := nullif(lower(btrim(coalesce(p->>'email', ''))), '');
  if ph is null and em is null then raise exception 'أدخل جوال المرشح أو بريده'; end if;
  if length(btrim(coalesce(p->>'name', ''))) < 3 then raise exception 'اسم المرشح ثلاثة أحرف على الأقل'; end if;
  if exists(select 1 from public.candidates c where c.opening_id = p_opening and ((ph is not null and regexp_replace(coalesce(c.phone, ''), '[\s-]', '', 'g') = ph) or (em is not null and lower(c.email) = em))) then
    raise exception 'هذا المرشح متقدم لهذه الوظيفة من قبل'; end if;
  if (select count(*) from public.job_referrals where referrer_id = me and created_at > now() - interval '1 day') >= 10 then raise exception 'عشرة ترشيحات في اليوم حدا أعلى'; end if;
  insert into public.candidates(company_id, opening_id, full_name, email, phone, gender, notes, source)
  values (p_company, p_opening, btrim(p->>'name'), em, ph, case when p->>'gender' = 'f' then 'f' else 'm' end,
          left('ترشيح من موظف' || coalesce(': ' || nullif(btrim(p->>'note'), ''), ''), 1000), 'referral') returning id into cid;
  insert into public.job_referrals(company_id, opening_id, referrer_id, candidate_id, full_name, phone, email, relation, note, bonus)
  values (p_company, p_opening, me, cid, btrim(p->>'name'), ph, em, nullif(btrim(coalesce(p->>'relation', '')), ''), nullif(btrim(coalesce(p->>'note', '')), ''), nullif((cfg->>'bonus')::numeric, 0))
  returning id into rid;
  return rid;
end $$;
-- the referral follows its candidate: in process, hired (the bonus waits out the period), rejected
create or replace function public.referral_cand_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare w int; hd date;
begin
  if new.stage is not distinct from old.stage and new.employee_id is not distinct from old.employee_id then return null; end if;
  if new.stage = 'hired' then
    select coalesce((referral_cfg->>'wait_days')::int, 90) into w from public.companies where id = new.company_id;
    select hire_date into hd from public.employees where id = new.employee_id;
    update public.job_referrals set status = 'hired', bonus_status = case when coalesce(bonus, 0) > 0 then 'waiting' else 'none' end,
      bonus_due_on = coalesce(hd, public.riyadh_today()) + w where candidate_id = new.id and status in ('submitted', 'in_process');
  elsif new.stage = 'rejected' then
    update public.job_referrals set status = 'rejected' where candidate_id = new.id and status in ('submitted', 'in_process');
  else
    update public.job_referrals set status = 'in_process' where candidate_id = new.id and status = 'submitted' and new.stage <> 'applied';
  end if;
  return null;
end $$;
drop trigger if exists referral_cand on public.candidates;
create trigger referral_cand after update of stage, employee_id on public.candidates for each row execute function public.referral_cand_trg();
-- HR's list with whether each bonus is due (the period passed and the hire is still on the job)
create or replace function public.referral_list(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.hr4_can(p_company, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(to_jsonb(r) || jsonb_build_object('referrer', e.full_name, 'referrer_no', e.emp_no, 'opening', o.title, 'stage', c.stage,
      'due', r.bonus_status = 'waiting' and r.bonus_due_on <= public.riyadh_today() and h.id is not null and (h.end_date is null or h.end_date >= r.bonus_due_on),
      'left_early', r.bonus_status = 'waiting' and h.end_date is not null and h.end_date < r.bonus_due_on) order by r.created_at desc)
    from public.job_referrals r join public.employees e on e.id = r.referrer_id join public.job_openings o on o.id = r.opening_id
    left join public.candidates c on c.id = r.candidate_id left join public.employees h on h.id = c.employee_id
   where r.company_id = p_company), '[]'::jsonb);
end $$;
create or replace function public.referral_pay(p_id uuid, p_ref text) returns void language plpgsql security definer set search_path = public as $$
declare r public.job_referrals; h public.employees;
begin
  select * into r from public.job_referrals where id = p_id for update;
  if r.id is null or not coalesce(public.has_role(r.company_id, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(r.referrer_id = public.my_employee(r.company_id), false) then raise exception 'لا تعتمد مكافأة ترشيحك' using errcode = '42501'; end if;
  if r.bonus_status <> 'waiting' then raise exception 'لا توجد مكافأة منتظرة'; end if;
  select e.* into h from public.candidates c join public.employees e on e.id = c.employee_id where c.id = r.candidate_id;
  if r.bonus_due_on > public.riyadh_today() then raise exception 'لم تنته المدة بعد (حتى %)', r.bonus_due_on; end if;
  if h.id is null or (h.end_date is not null and h.end_date < r.bonus_due_on) then raise exception 'المرشح لم يكمل المدة على رأس العمل'; end if;
  update public.job_referrals set bonus_status = 'paid', paid_on = public.riyadh_today(), paid_ref = nullif(btrim(coalesce(p_ref, '')), ''), paid_by = (select auth.uid()) where id = p_id;
end $$;
create or replace function public.referral_void(p_id uuid, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare r public.job_referrals;
begin
  select * into r from public.job_referrals where id = p_id for update;
  if r.id is null or not coalesce(public.has_role(r.company_id, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.bonus_status = 'paid' then raise exception 'صُرفت المكافأة'; end if;
  if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  update public.job_referrals set bonus_status = 'void', void_note = btrim(p_note) where id = p_id;
end $$;

/* ============================ 10. onboarding: progress by department and tasks closed by what they wait for ============================ */
alter table public.onboard_tasks add column if not exists link text check (link is null or link in ('custody', 'account', 'it_access'));
create index if not exists onboard_tasks_link on public.onboard_tasks(employee_id) where link is not null and status = 'open';
-- 0305's onboard_run, now carrying the task's link from the template (anything else is dropped, never an error at hire time)
create or replace function public.onboard_run(p_emp uuid, p_template uuid) returns int language plpgsql security definer set search_path = public as $$
declare e public.employees; t public.onboard_templates; ow jsonb; x jsonb; n int := 0;
begin
  select * into e from public.employees where id = p_emp;
  if exists(select 1 from public.onboard_tasks where employee_id = p_emp) then return -1; end if;
  if p_template is not null then select * into t from public.onboard_templates where id = p_template and company_id = e.company_id;
  else select * into t from public.onboard_templates y where y.company_id = e.company_id and y.active
         and (y.jd_id is null or y.jd_id = e.jd_id) and (y.department_id is null or y.department_id = e.department_id) and (y.branch_id is null or y.branch_id = e.branch_id)
       order by (y.jd_id is not null)::int * 4 + (y.department_id is not null)::int * 2 + (y.branch_id is not null)::int desc, y.created_at limit 1; end if;
  if t.id is null then return 0; end if;
  select onboard_owners into ow from public.companies where id = e.company_id;
  for x in select * from jsonb_array_elements(t.tasks) loop
    n := n + 1;
    insert into public.onboard_tasks(company_id, employee_id, template_id, title, role, assignee_emp, due_on, note, sort, link)
    values (e.company_id, p_emp, t.id, left(btrim(x->>'t'), 200), x->>'role',
      case x->>'role' when 'manager' then e.manager_id when 'buddy' then e.buddy_id when 'employee' then e.id
                      when 'hr' then null else nullif(ow->>(x->>'role'), '')::uuid end,
      e.hire_date + coalesce((x->>'days')::int, 0), public.hr4_txt(x->>'note', 500), n,
      case when x->>'link' in ('custody', 'account', 'it_access') then x->>'link' end);
  end loop;
  return n;
end $$;
create or replace function public.onboard_link_done(p_emp uuid, p_link text, p_note text) returns void language sql security definer set search_path = public as $$
  update public.onboard_tasks set status = 'done', done_at = now(), done_by = (select auth.uid()), note = coalesce(note, p_note)
   where employee_id = p_emp and link = p_link and status = 'open'
$$;
create or replace function public.onboard_link_trg() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'custody_items' then perform public.onboard_link_done(new.employee_id, 'custody', 'أُغلقت تلقائيا: سُلّمت عهدة ' || new.name);
  elsif tg_table_name = 'it_access' then perform public.onboard_link_done(new.employee_id, 'it_access', 'أُغلقت تلقائيا: صلاحية ' || new.system);
  elsif tg_table_name = 'members' and new.employee_id is not null and (tg_op = 'INSERT' or new.employee_id is distinct from old.employee_id) then
    perform public.onboard_link_done(new.employee_id, 'account', 'أُغلقت تلقائيا: أُنشئ حساب الدخول');
  end if;
  return null;
end $$;
drop trigger if exists onboard_link on public.custody_items;
create trigger onboard_link after insert on public.custody_items for each row execute function public.onboard_link_trg();
drop trigger if exists onboard_link on public.it_access;
create trigger onboard_link after insert on public.it_access for each row execute function public.onboard_link_trg();
drop trigger if exists onboard_link on public.members;
create trigger onboard_link after insert or update of employee_id on public.members for each row execute function public.onboard_link_trg();
-- HR ties an existing task to what closes it (and closes it at once if that already happened)
create or replace function public.onboard_task_link_set(p_task uuid, p_link text) returns void language plpgsql security definer set search_path = public as $$
declare t public.onboard_tasks;
begin
  select * into t from public.onboard_tasks where id = p_task for update;
  if t.id is null or not coalesce(public.has_role(t.company_id, array['owner','admin','hr']), false) or not coalesce(public.hr4_emp_ok(t.company_id, t.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_link is not null and p_link not in ('custody', 'account', 'it_access') then raise exception 'الربط غير صحيح'; end if;
  update public.onboard_tasks set link = p_link where id = p_task;
  if t.status = 'open' and ((p_link = 'custody' and exists(select 1 from public.custody_items where employee_id = t.employee_id and status = 'held'))
     or (p_link = 'it_access' and exists(select 1 from public.it_access where employee_id = t.employee_id and revoked_on is null))
     or (p_link = 'account' and exists(select 1 from public.members where employee_id = t.employee_id))) then
    perform public.onboard_link_done(t.employee_id, p_link, 'أُغلقت تلقائيا: كان منجزا');
  end if;
end $$;
-- the new hires' progress by department, by party and by link
create or replace function public.onboard_progress(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today();
begin
  if not coalesce(public.hr4_can(p_company, 'hr_emp'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (with t as (select x.*, e.department_id dep from public.onboard_tasks x join public.employees e on e.id = x.employee_id
                      where x.company_id = p_company and (e.end_date is null or e.end_date >= td) and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id))),
          s as (select t.*, (t.status <> 'open') fin, (t.status = 'open' and t.due_on < td) lt from t)
    select jsonb_build_object(
      'depts', coalesce((select jsonb_agg(jsonb_build_object('dept', d.name, 'hires', g.hires, 'total', g.total, 'done', g.done, 'late', g.late, 'complete', g.complete,
                 'pct', case when g.total > 0 then round(g.done * 100.0 / g.total) else 0 end) order by d.name nulls last)
               from (select dep, count(distinct employee_id) hires, count(*) total, count(*) filter (where fin) done, count(*) filter (where lt) late,
                            (select count(*) from (select employee_id from s s2 where s2.dep is not distinct from s.dep group by employee_id having bool_and(fin)) z) complete
                       from s group by dep) g left join public.departments d on d.id = g.dep), '[]'::jsonb),
      'roles', coalesce((select jsonb_agg(jsonb_build_object('role', role, 'total', n, 'done', dn, 'late', lt) order by role) from (select role, count(*) n, count(*) filter (where fin) dn, count(*) filter (where lt) lt from s group by role) z), '[]'::jsonb),
      'links', coalesce((select jsonb_agg(jsonb_build_object('link', link, 'total', n, 'done', dn) order by link) from (select link, count(*) n, count(*) filter (where fin) dn from s where link is not null group by link) z), '[]'::jsonb),
      'late', coalesce((select jsonb_agg(jsonb_build_object('task', s.id, 'emp', s.employee_id, 'name', e.full_name, 'title', s.title, 'role', s.role, 'due', s.due_on) order by s.due_on)
               from s join public.employees e on e.id = s.employee_id where s.lt), '[]'::jsonb)));
end $$;

/* ============================ 11. the performance cycle as one sequence ============================ */
create or replace function public.perf_cycle_progress(p_cycle uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare c public.review_cycles;
begin
  select * into c from public.review_cycles where id = p_cycle;
  if c.id is null or not (coalesce(public.has_role(c.company_id, array['owner','admin','hr']), false) or coalesce(public.fin_can(c.company_id, 'hr_disc'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('cycle', to_jsonb(c),
    'total', (select count(*) from public.reviews where cycle_id = p_cycle),
    'no_reviewer', (select count(*) from public.reviews where cycle_id = p_cycle and reviewer_id is null),
    'self_done', (select count(*) from public.reviews where cycle_id = p_cycle and self_at is not null),
    'submitted', (select count(*) from public.reviews where cycle_id = p_cycle and status in ('submitted', 'approved')),
    'approved', (select count(*) from public.reviews where cycle_id = p_cycle and status = 'approved'),
    'acked', (select count(*) from public.reviews where cycle_id = p_cycle and ack_at is not null),
    'calibrated', (select count(*) from public.reviews where cycle_id = p_cycle and cal_at is not null),
    'cal_sessions', (select count(*) from public.calibration_sessions where cycle_id = p_cycle),
    'cal_locked', (select count(*) from public.calibration_sessions where cycle_id = p_cycle and status = 'locked'),
    'scale_set', (select perf_scale is not null from public.companies where id = c.company_id),
    'matrix_set', exists(select 1 from public.merit_matrix where company_id = c.company_id),
    'salary_reviews', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'title', s.title, 'status', s.status) order by s.created_at desc)
        from public.salary_reviews s where s.company_id = c.company_id and s.year between extract(year from c.period_start)::int and extract(year from c.period_end)::int + 1), '[]'::jsonb));
end $$;

/* ============================ guards, audit and grants ============================ */
do $$
declare t text;
begin
  foreach t in array array['org_plans','payslip_sends','att_device_flags','job_referrals'] loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
    execute format('drop trigger if exists %I on public.%I', 'audit_' || t, t);
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t);
  end loop;
end $$;

revoke all on function public.org_ok(uuid), public.sole_owner_ok(uuid, text[]), public.org_rows(uuid), public.gosi_housing_for(public.employees, numeric, numeric), public.referral_cand_trg(),
  public.onboard_link_done(uuid, text, text), public.onboard_link_trg(), public.onboard_run(uuid, uuid) from public, anon, authenticated;
revoke all on function public.org_plan_current(uuid), public.org_plan_take(uuid, text), public.org_plan_draft(uuid, text, uuid), public.org_plan_save(uuid, jsonb, jsonb, text),
  public.org_plan_apply(uuid), public.org_plan_archive(uuid), public.payslip_mail_list(uuid), public.payslip_mail_mark(uuid, uuid[]), public.gosi_inkind_set(uuid, numeric),
  public.housing_inkind_set(uuid, uuid, boolean), public.housing_inkind_list(uuid), public.wps_index(uuid, int), public.att_flags_put(uuid, text[]), public.att_month_report(uuid, date),
  public.leave_balances_at(uuid, date), public.referral_cfg_set(uuid, jsonb), public.referral_openings(uuid), public.referral_submit(uuid, uuid, jsonb), public.referral_list(uuid),
  public.referral_pay(uuid, text), public.referral_void(uuid, text), public.onboard_task_link_set(uuid, text), public.onboard_progress(uuid), public.perf_cycle_progress(uuid) from public, anon;
grant execute on function public.org_plan_current(uuid), public.org_plan_take(uuid, text), public.org_plan_draft(uuid, text, uuid), public.org_plan_save(uuid, jsonb, jsonb, text),
  public.org_plan_apply(uuid), public.org_plan_archive(uuid), public.payslip_mail_list(uuid), public.payslip_mail_mark(uuid, uuid[]), public.gosi_inkind_set(uuid, numeric),
  public.housing_inkind_set(uuid, uuid, boolean), public.housing_inkind_list(uuid), public.wps_index(uuid, int), public.att_flags_put(uuid, text[]), public.att_month_report(uuid, date),
  public.leave_balances_at(uuid, date), public.referral_cfg_set(uuid, jsonb), public.referral_openings(uuid), public.referral_submit(uuid, uuid, jsonb), public.referral_list(uuid),
  public.referral_pay(uuid, text), public.referral_void(uuid, text), public.onboard_task_link_set(uuid, text), public.onboard_progress(uuid), public.perf_cycle_progress(uuid) to authenticated;
notify pgrst, 'reload schema';
