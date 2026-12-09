-- 0220: the heavy HR reads at 5,000 employees (load test 2026-12-09), same results, less work per employee.
-- 1. emp_branch_ok answers «no branch limit» first: most companies have none, so one lookup instead of three per employee
--    (29 functions call it once per employee). Same truth value: the three conditions are OR-ed.
create or replace function public.emp_branch_ok(p_company uuid, p_emp uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.branch_scope(p_company) is null
      or coalesce(p_emp = public.my_employee(p_company), false)
      or public.branch_ok(p_company, (select e.branch_id from public.employees e where e.id = p_emp and e.company_id = p_company))
$$;

-- 2. att_sheet: the shift lookup joined to every employee-day was never read in the result (4.4 s → 0.3 s for one day of 5,000);
--    the branch check is hoisted for companies without branch limits.
CREATE OR REPLACE FUNCTION public.att_sheet(p_company uuid, p_from date, p_to date, p_emp uuid DEFAULT NULL::uuid)
 RETURNS TABLE(employee_id uuid, day date, status text, leave_sub text, att_id uuid, check_in timestamp with time zone, check_out timestamp with time zone, late_min integer, early_min integer, worked_min integer, extra_min integer, ot_min integer, source text, note text, permit_min integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c public.companies; me uuid := public.my_employee(p_company); hr boolean := (public.has_role(p_company, array['owner','admin','hr','finance']) or public.fin_can(p_company, 'hr_att')); td date := public.riyadh_today();
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_to < p_from or p_to - p_from > 62 then raise exception 'الفترة من يوم إلى 62 يوماً'; end if;
  select * into c from public.companies where id = p_company;
  return query
  with emps as (
    select e.* from public.employees e where e.company_id = p_company and not e.att_exempt
      and (p_emp is null or e.id = p_emp)
      and (hr or e.id = me or e.manager_id = me) and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id))),
  days as (select g::date d from generate_series(p_from, least(p_to, td), interval '1 day') g)
  select e.id, dd.d,
    case
      when a.id is not null then case when a.check_out is null then case when dd.d >= td - 1 and a.check_in > now() - interval '20 hours' then 'open' else 'nocheckout' end
                                       when a.late_min > 0 then 'late' else 'present' end
      when dd.d < e.hire_date or (e.end_date is not null and dd.d > e.end_date) then 'na'
      when h.day is not null then 'holiday'
      when lv.sub is not null then 'leave'
      when not public.is_workday(e.id, dd.d) then 'off'
      when not c.att_enabled or c.att_start is null or dd.d < c.att_start then 'na'
      when dd.d = td then 'pending'
      else 'absent' end,
    lv.sub, a.id, a.check_in, a.check_out, a.late_min, a.early_min, a.worked_min, a.extra_min, a.ot_min, a.source, a.note, a.permit_min
  from emps e cross join days dd
  left join public.attendance a on a.employee_id = e.id and a.day = dd.d
  left join public.holidays h on h.company_id = p_company and h.day = dd.d
  left join lateral (select q.sub from public.requests q where q.employee_id = e.id and q.kind = 'leave' and q.status = 'approved'
                     and dd.d between q.from_date and q.to_date limit 1) lv on true
  where dd.d >= e.hire_date - 0 or a.id is not null
  order by e.emp_no, dd.d;
end $function$

;

-- 3. doc_alerts: the same hoisted branch check (the home page and the compliance page call it).
CREATE OR REPLACE FUNCTION public.doc_alerts(p_company uuid, p_within integer DEFAULT 90)
 RETURNS TABLE(employee_id uuid, kind text, ref_id uuid, label text, ref_no text, due date, days_left integer, level text, note text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare td date := (now() at time zone 'Asia/Riyadh')::date;
begin
  if not (public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_emp')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  with act as (select * from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= td) and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id))),
  docs as (
    select d.employee_id, 'doc'::text kind, d.id ref_id, d.doc_type label, d.doc_no ref_no, d.expiry_date due, null::text note
    from public.employee_documents d join act on act.id = d.employee_id
    where d.expiry_date is not null and d.expiry_date <= td + p_within
      and not exists(select 1 from public.employee_documents n where n.employee_id = d.employee_id and n.doc_type = d.doc_type and n.doc_type <> 'other'
                     and n.expiry_date > d.expiry_date)),
  con as (
    select c.employee_id, 'contract'::text kind, c.id ref_id, 'contract'::text label, null::text ref_no, c.end_date due,
      case when not act.is_saudi then 'م37: إذا استمر العمل بعد انتهائه عُدّ متجدداً لمدة مماثلة'
           when (c.renewal_no >= 3 or c.end_date >= c.first_start + interval '4 years' - interval '1 day') then 'م55/2: الاستمرار بعده يحوّله إلى غير محدد المدة'
           when c.renewal_clause then 'يتجدد تلقائياً للمدة المتفق عليها — م55/2'
           else 'م55/1: الاستمرار بعده يجعله غير محدد المدة' end note
    from public.contracts c join act on act.id = c.employee_id
    where c.status = 'active' and c.contract_type = 'fixed' and c.end_date <= td + p_within),
  miss as (
    select act.id employee_id, 'missing'::text kind, null::uuid ref_id, t.k label, null::text ref_no, null::date due, null::text note
    from act cross join (values ('iqama'), ('work_permit')) t(k)
    where not act.is_saudi and not exists(select 1 from public.employee_documents d where d.employee_id = act.id and d.doc_type = t.k)
    union all
    select act.id, 'missing'::text, null::uuid, 'contract'::text, null::text, null::date, null::text from act
    where not exists(select 1 from public.contracts c where c.employee_id = act.id and c.status = 'active')),
  -- statutory dates HR must act on: the end of probation (Reg. Art. 19: extended by holidays and sick days)
  prob as (
    select act.id employee_id, 'probation'::text kind, null::uuid ref_id, 'probation'::text label, null::text ref_no, pe.d due,
           'م53: قرّر التثبيت أو الإنهاء قبل نهايتها'::text note
    from act cross join lateral (select public.probation_effective_end(act.id) d) pe
    where act.probation_end is not null and pe.d between td and td + p_within),
  -- five years of service: annual leave becomes 30 days (Art. 109) and end-of-service a full month per year after (Art. 84)
  svc as (
    select act.id employee_id, 'service5'::text kind, null::uuid ref_id, 'service5'::text label, null::text ref_no, (act.hire_date + interval '5 years')::date due,
           'م109: تصبح الإجازة السنوية 30 يوماً — م84: أجر شهر عن كل سنة بعد الخمس'::text note
    from act where (act.hire_date + interval '5 years')::date between td and td + p_within)
  select x.employee_id, x.kind, x.ref_id, x.label, x.ref_no, x.due, (x.due - td)::int,
    case when x.due is null then 'missing' when x.due < td then 'expired' when x.due <= td + 30 then 'd30' when x.due <= td + 60 then 'd60' else 'd90' end,
    x.note
  from (select * from docs union all select * from con union all select * from miss union all select * from prob union all select * from svc) x
  order by x.due nulls last, x.employee_id;
end $function$;

-- 4. payroll lines: the rule checked each line with can_see_payline (a definer function per row). The same conditions as sets of
--    run ids, read by definer helpers (payroll_runs' own rule reads payroll_lines, so the rule cannot read payroll_runs directly).
--    Branch-limited managers keep the exact per-line check.
create or replace function public.pay_runs_all() returns setof uuid language sql stable security definer set search_path = public as $$
  select r.id from public.payroll_runs r
   where (r.company_id in (select public.role_cos(array['owner','admin','hr','finance'])) or r.company_id in (select public.perm_cos('hr_pay')))
     and r.company_id in (select public.unscoped_cos())
$$;
create or replace function public.pay_runs_scoped() returns setof uuid language sql stable security definer set search_path = public as $$
  select r.id from public.payroll_runs r
   where (r.company_id in (select public.role_cos(array['owner','admin','hr','finance'])) or r.company_id in (select public.perm_cos('hr_pay')))
     and r.company_id not in (select public.unscoped_cos())
$$;
create or replace function public.pay_runs_issued() returns setof uuid language sql stable security definer set search_path = public as $$
  select r.id from public.payroll_runs r where r.status <> 'draft' and r.company_id in (select m.company_id from public.members m where m.user_id = (select auth.uid()))
$$;
revoke all on function public.pay_runs_all(), public.pay_runs_scoped(), public.pay_runs_issued() from public, anon;
grant execute on function public.pay_runs_all(), public.pay_runs_scoped(), public.pay_runs_issued() to authenticated;
drop policy if exists pl_read on public.payroll_lines;
create policy pl_read on public.payroll_lines for select using (
  run_id in (select public.pay_runs_all())
  or (run_id in (select public.pay_runs_scoped()) and public.can_see_payline(run_id, employee_id))
  or (employee_id in (select public.my_emp_ids()) and run_id in (select public.pay_runs_issued())));
notify pgrst, 'reload schema';
