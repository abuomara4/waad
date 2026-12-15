-- 0267: review round 2, HR and payroll (2026-12-15).

-- ---------- 1. policies checked once per query again (0219) ----------
-- 0260 recreated emp_read as has_role(company_id, …) OR id = my_employee(company_id): two definer functions per row. With 5,000
-- employees an ordinary employee's «select count(*) from employees» took 1.8–7 s. The same meaning as sets (0219 rules):
--   has_role(c, r) → c IN (SELECT role_cos(r)); x = my_employee(c) → x IN (SELECT my_emp_ids()).
-- Three more policies of 0260 / 0090 had the same per-row shape (my_employee(c) = x, x <> my_employee(c), x = (SELECT my_employee(c))).
-- x <> my_employee(c) → x NOT IN (SELECT my_emp_ids()): in tg_read it sits next to «x IN my_report_ids()», which is empty when the
-- user has no employee record, so the NULL case of the old form changes nothing.
alter policy emp_read on public.employees using (
  (company_id in (select public.role_cos(array['owner','admin','hr','finance']))) or (id in (select public.my_emp_ids())));
alter policy tg_read on public.talent_grid using (((company_id in (select public.unscoped_cos())) or public.emp_branch_ok(company_id, employee_id))
  and ((company_id in (select public.role_cos(array['owner','admin','hr']))) or (company_id in (select public.perm_cos('hr_emp')))
       or (employee_id in (select public.my_report_ids()) and employee_id not in (select public.my_emp_ids()))));
alter policy swaps_read on public.shift_swaps using ((from_emp in (select public.my_emp_ids())) or (to_emp in (select public.my_emp_ids()))
  or (company_id in (select public.role_cos(array['owner','admin','hr']))) or (from_emp in (select public.my_report_ids())) or (to_emp in (select public.my_report_ids())));
alter policy cm_read on public.commissions using ((company_id in (select public.role_cos(array['owner','admin','finance','hr'])))
  or (company_id in (select public.perm_cos('sales'))) or (employee_id in (select public.my_emp_ids())));

-- ---------- 2. payroll preparation speed (5,000 employees) ----------
-- payroll_prepare spent most of its time in two helpers called once per employee: att_month (absent days, late and overtime minutes)
-- and wage_month (the month's wage by day). As SQL functions with their own search_path they were planned again on every call, and
-- att_month called is_workday (and through it employee_shift) for every day of the period. Same results, now:
--   * att_month is PL/pgSQL (plans kept), reads the employee's shift ONCE (is_workday's fallback is the same for every day) and the
--     roster in the same query;
--   * wage_month is PL/pgSQL and reads the salary history and allowances once, then looks them up per day.
-- Checked on 5,008 employees (two months of attendance, leave, allowances, mid-month raises): both give row-for-row the same results
-- as before; payroll_prepare for 5,000 employees: 14.6 s → about 4 s on the test machine (each line ~0.8 ms). 0271 splits the
-- preparation into calls of 600 lines, so a call stays well under the 8 s request limit of signed-in users.
create or replace function public.att_month(p_emp uuid, p_ms date, p_me date)
 returns table(absent_days integer, late_min integer, ot_min integer)
 language plpgsql stable security definer set search_path to 'public' as $function$
declare e public.employees; c public.companies; s public.shifts; n int := 0;
begin
  select * into e from public.employees x where x.id = p_emp;
  select * into c from public.companies x where x.id = e.company_id;
  if c.att_enabled and not e.att_exempt then
    s := public.employee_shift(p_emp);                    -- is_workday's fallback, the same for every day of the call
    select count(*)::int into n
      from generate_series(greatest(p_ms, e.hire_date, coalesce(c.att_start, p_me + 1)),
                           least(p_me, coalesce(e.end_date, p_me), public.riyadh_today() - 1), interval '1 day') g
      left join public.shift_roster r on r.employee_id = p_emp and r.day = g::date
     where case when r.employee_id is not null then not r.off and r.shift_id is not null                -- is_workday (0035)
                else s.id is not null and extract(dow from g::date)::int = any(s.work_days) end
       and not exists(select 1 from public.holidays h where h.company_id = e.company_id and h.day = g::date)
       and not exists(select 1 from public.attendance a where a.employee_id = p_emp and a.day = g::date)
       and not exists(select 1 from public.requests q where q.employee_id = p_emp and q.kind = 'leave' and q.status = 'approved' and g::date between q.from_date and q.to_date);
  end if;
  return query select n,
    (select coalesce(sum(a.late_min), 0)::int from public.attendance a where a.employee_id = p_emp and a.day between p_ms and p_me),
    (select coalesce(sum(a.ot_min), 0)::int from public.attendance a where a.employee_id = p_emp and a.day between p_ms and p_me);
end $function$;

create or replace function public.wage_month(p_emp uuid, p_ms date, p_me date)
 returns table(days integer, basic numeric, housing numeric, transport numeric, allowances numeric, rate_basic numeric, rate_housing numeric, rate_gross numeric)
 language plpgsql stable set search_path to 'public' as $function$
begin
  return query
  with e as (select * from public.employees x where x.id = p_emp),
  -- slot 30 also covers the 31st, so someone who joins on the 31st is paid one day
  s0 as (select k, least(p_ms + (k - 1), p_me) d from generate_series(1, 30) k),
  s as (select s0.k, case when s0.k = 30 and s0.d < p_me and not exists(select 1 from e where e.hire_date <= s0.d) then p_me else s0.d end d from s0),
  hist as (select x.effective_on, x.created_at, x.id, x.basic, x.housing, x.transport from public.salary_history x
            where x.employee_id = p_emp and x.wage_change and x.effective_on <= p_me),
  alw as (select a.amount, a.start_on, a.end_on from public.employee_allowances a
           where a.employee_id = p_emp and a.start_on <= p_me and (a.end_on is null or a.end_on >= least(p_ms, p_me))),
  w as (select s.k, coalesce(h.basic, e.basic) b, coalesce(h.housing, e.housing) hs, coalesce(h.transport, e.transport) t,
               (select coalesce(sum(a.amount), 0) from alw a where a.start_on <= s.d and (a.end_on is null or a.end_on >= s.d)) a   -- emp_allow
          from s cross join e
          left join lateral (select x.basic, x.housing, x.transport from hist x where x.effective_on <= s.d
                              order by x.effective_on desc, x.created_at desc, x.id desc limit 1) h on true
         where e.hire_date <= s.d and (e.end_date is null or e.end_date >= s.d)),
  l as (select * from w order by k desc limit 1)
  select count(*)::int, round(coalesce(sum(w.b), 0) / 30, 2), round(coalesce(sum(w.hs), 0) / 30, 2), round(coalesce(sum(w.t), 0) / 30, 2), round(coalesce(sum(w.a), 0) / 30, 2),
         coalesce((select l.b from l), (select e.basic from e)), coalesce((select l.hs from l), (select e.housing from e)),
         coalesce((select l.b + l.hs + l.t + l.a from l), (select e.basic + e.housing + e.transport from e) + public.emp_allow(p_emp, p_me))
    from w;
end $function$;

-- ---------- 3. an approved payroll never changes (WAD-44, all paths) ----------
-- 0260 locked the run only in payroll_set_line / payroll_prepare. payroll_recalc_emp (allowance_save, salary_change, the penalty and
-- salary-review flows) reached payroll_line_recalc, which read the run without a lock: a recalculation running while payroll_approve
-- posted the entry changed the approved lines (net 61,793.74 against 59,793.74 in the entry). Now:
--   * payroll_line_recalc locks the run (waits for an approval in progress) and does nothing to a run that is no longer a draft;
--   * a trigger on payroll_lines and the three tables that feed a line (advance instalments, penalty deductions, leave pay taken
--     back) refuses any change while its run is not a draft. Its row lock (FOR KEY SHARE) conflicts with the approval's FOR UPDATE, so
--     a change and an approval never interleave: one waits for the other, and a change after the approval is refused.
create or replace function public.payroll_child_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare rid uuid := case when tg_op = 'DELETE' then old.run_id else new.run_id end; st text;
begin
  -- a row removed by a cascade (its penalty, request, advance, employee or company deleted, e.g. platform_company_purge) goes with it
  if tg_op = 'DELETE' and pg_trigger_depth() > 1 then return old; end if;
  select r.status into st from public.payroll_runs r where r.id = rid for key share;
  if found and st <> 'draft' then
    raise exception 'المسير معتمد ولا يمكن تعديله' using errcode = '55000'; end if;
  if tg_op = 'UPDATE' and old.run_id is distinct from new.run_id then
    select r.status into st from public.payroll_runs r where r.id = old.run_id for key share;
    if found and st <> 'draft' then raise exception 'المسير معتمد ولا يمكن تعديله' using errcode = '55000'; end if;
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
revoke all on function public.payroll_child_guard() from public, anon, authenticated;
drop trigger if exists payroll_lines_locked on public.payroll_lines;
create trigger payroll_lines_locked before insert or update or delete on public.payroll_lines for each row execute function public.payroll_child_guard();
drop trigger if exists advance_deductions_locked on public.advance_deductions;
create trigger advance_deductions_locked before insert or update or delete on public.advance_deductions for each row execute function public.payroll_child_guard();
drop trigger if exists penalty_deductions_locked on public.penalty_deductions;
create trigger penalty_deductions_locked before insert or update or delete on public.penalty_deductions for each row execute function public.payroll_child_guard();
drop trigger if exists leave_advance_takes_locked on public.leave_advance_takes;
create trigger leave_advance_takes_locked before insert or update or delete on public.leave_advance_takes for each row execute function public.payroll_child_guard();

-- ---------- 4. the pay guard cannot be side-stepped through members.employee_id (WAD-56) ----------
-- pay_guard_ok (0261) knows «my record» and «the owner's record» from members.employee_id, which an admin may write: unlinking his own
-- row (or the owner's), changing the pay, then linking again went through. Only the owner may now change the employee link of his own
-- row, of an owner's row, or of the editor's own row; everything else of 0005 is unchanged.
create or replace function public.members_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare cid uuid := coalesce(new.company_id, old.company_id);
begin
  if auth.uid() is null then return coalesce(new, old); end if;                 -- internal / service calls
  if not public.has_role(cid, array['owner','admin']) then return coalesce(new, old); end if;  -- others are limited by RLS
  if tg_op = 'INSERT' and new.role = 'owner' and exists(select 1 from public.members where company_id = cid)
     and not public.has_role(cid, array['owner']) then
    raise exception 'فقط المالك يمنح صلاحية المالك' using errcode = '42501'; end if;
  if tg_op = 'UPDATE' and (new.role = 'owner') <> (old.role = 'owner') and not public.has_role(cid, array['owner']) then
    raise exception 'فقط المالك يغيّر صلاحية المالك' using errcode = '42501'; end if;
  if tg_op = 'DELETE' and old.role = 'owner' and not public.has_role(cid, array['owner']) then
    raise exception 'فقط المالك يحذف مالكاً' using errcode = '42501'; end if;
  -- 0267: the link to the employee record of oneself or of an owner is the owner's to change (it decides whose pay is protected, 0261)
  if tg_op = 'UPDATE' and new.employee_id is distinct from old.employee_id and not public.has_role(cid, array['owner'])
     and (old.user_id = auth.uid() or old.role = 'owner' or 'owner' = any(coalesce(old.extra_roles, '{}'))) then
    raise exception 'ربط حسابك أو حساب المالك بسجل الموظف يغيّره المالك فقط' using errcode = '42501'; end if;
  if tg_op in ('INSERT', 'UPDATE') and new.employee_id is not null and new.employee_id is distinct from old.employee_id
     and not public.has_role(cid, array['owner'])
     and exists(select 1 from public.members m where m.company_id = cid and m.employee_id = new.employee_id
                  and m.user_id is distinct from new.user_id
                  and (m.role = 'owner' or 'owner' = any(coalesce(m.extra_roles, '{}')) or m.user_id = auth.uid())) then
    raise exception 'ربط حسابك أو حساب المالك بسجل الموظف يغيّره المالك فقط' using errcode = '42501'; end if;
  if old.role = 'owner' and (tg_op = 'DELETE' or new.role <> 'owner')
     and not exists(select 1 from public.members where company_id = cid and role = 'owner' and user_id <> old.user_id) then
    raise exception 'لا بد أن يبقى للمنشأة مالك واحد على الأقل'; end if;
  return coalesce(new, old);
end $$;

-- ---------- 5. HR and admins do not edit their own payroll line or attendance (owner's rule of 0261) ----------
-- 0261 refused this to the delegates (hr_pay_prep, hr_att_edit) only; a bonus, overtime hours or a corrected attendance day is pay
-- too. The owner keeps editing everyone; HR's own corrections go through a request someone else approves (forgotten punch).
create or replace function public.not_own_pay(p_company uuid, p_emp uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if p_emp is not null and p_emp = public.my_employee(p_company) and not public.has_role(p_company, array['owner']) then
    raise exception 'سجلك أنت يعدّله المالك أو يُعتمد بطلب يوافق عليه غيرك' using errcode = '42501'; end if;
end $$;
revoke all on function public.not_own_pay(uuid, uuid) from public, anon, authenticated;

create or replace function public.payroll_set_line(p_run uuid, p_emp uuid, p_ot_hours numeric, p_bonus numeric, p_fines numeric, p_damages numeric default 0)
returns void language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; g numeric; l public.payroll_lines;
begin
  select * into r from public.payroll_runs where id = p_run for update;
  if not (public.has_role(r.company_id, array['hr','admin','owner']) or public.fin_can(r.company_id, 'hr_pay_prep')) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.not_own_pay(r.company_id, p_emp);                              -- 0267: nobody but the owner sets his own line
  if r.status <> 'draft' then raise exception 'المسير معتمد ولا يمكن تعديله'; end if;
  select gross into g from public.payroll_lines where run_id = p_run and employee_id = p_emp;
  if not found then raise exception 'الموظف غير موجود في المسير'; end if;
  if coalesce(p_fines,0) > round(g / 30 * 5, 2) then raise exception 'الغرامات لا تزيد على أجر 5 أيام في الشهر (%) — م70', round(g / 30 * 5, 2); end if;
  if coalesce(p_damages,0) > round(g / 30 * 5, 2) then raise exception 'اقتطاع التلفيات لا يزيد على أجر 5 أيام في الشهر (%) — م91', round(g / 30 * 5, 2); end if;
  if coalesce(p_ot_hours,0) < 0 or coalesce(p_bonus,0) < 0 or coalesce(p_fines,0) < 0 or coalesce(p_damages,0) < 0 then raise exception 'القيم لا تكون سالبة'; end if;
  select * into l from public.payroll_lines where run_id = p_run and employee_id = p_emp;
  if l.gosi + coalesce(p_fines,0) + coalesce(p_damages,0) > round(g * 0.5, 2) then
    raise exception 'مجموع الحسميات لا يتجاوز نصف الأجر — م93'; end if;
  perform public.ot_cap_check(p_emp, r.year, coalesce(p_ot_hours,0) - l.overtime_hours);
  update public.payroll_lines set overtime_hours = coalesce(p_ot_hours,0), bonus = coalesce(p_bonus,0), deductions = coalesce(p_fines,0), damages = coalesce(p_damages,0)
   where run_id = p_run and employee_id = p_emp;
  perform public.payroll_line_recalc(p_run, p_emp);
end $$;

create or replace function public.att_set(p_company uuid, p_emp uuid, p_day date, p_in time, p_out time, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare e public.employees; s public.shifts; ti timestamptz; tout timestamptz; rid uuid;
begin
  if not (public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_att_edit')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.not_own_pay(p_company, p_emp);                                 -- 0267 (0261 did it for the delegate only)
  select * into e from public.employees where id = p_emp and company_id = p_company;
  if not found then raise exception 'الموظف غير موجود في المنشأة'; end if;
  if length(trim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب التعديل'; end if;
  if p_day > public.riyadh_today() then raise exception 'لا يمكن تسجيل حضور ليوم لم يأتِ بعد'; end if;
  perform public.att_lock_check(p_emp, p_day);                                  -- 0261
  if p_in is null then delete from public.attendance where employee_id = p_emp and day = p_day; return; end if;
  ti := public.riyadh_ts(p_day, p_in);
  if p_out is not null then tout := public.riyadh_ts(p_day + case when p_out <= p_in then 1 else 0 end, p_out); end if;
  if tout is not null and tout > now() then raise exception 'وقت الانصراف في المستقبل'; end if;
  select id into rid from public.attendance where employee_id = p_emp and day = p_day;
  if rid is null then
    s := public.employee_shift_on(p_emp, p_day);
    insert into public.attendance(company_id, employee_id, day, shift_id, check_in, check_out, source, note)
    values (p_company, p_emp, p_day, s.id, ti, tout, 'hr', trim(p_note)) returning id into rid;
  else
    update public.attendance set check_in = ti, check_out = tout, source = 'hr', note = trim(p_note), updated_by = auth.uid(), updated_at = now() where id = rid;
  end if;
  perform public.att_recalc(rid);
end $$;

-- ---------- 6. overtime of a day is checked against the payroll's own period only (cutoff day) ----------
-- att_approve_ot / att_ot_to_comp / ot_preapproved_apply also refused any day of the CALENDAR month of an approved payroll. With a
-- cutoff day (0029) the last days of a month belong to next month's (draft) payroll, so their overtime could never be approved
-- (Art. 107). The payroll's own period (att_day_locked, 0261) is the only check now.
create or replace function public.att_approve_ot(p_id uuid, p_minutes int) returns void
language plpgsql security definer set search_path = public as $$
declare a public.attendance;
begin
  select * into a from public.attendance where id = p_id for update;
  if not found then raise exception 'السجل غير موجود'; end if;
  if not (public.has_role(a.company_id, array['owner','admin','hr']) or public.fin_can(a.company_id, 'hr_att_edit')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.not_own_pay(a.company_id, a.employee_id);                      -- 0267
  if p_minutes < 0 or p_minutes + a.ot_comp_min > a.extra_min then raise exception 'الإضافي المعتمد بين 0 و% دقيقة', a.extra_min - a.ot_comp_min; end if;
  perform public.att_lock_check(a.employee_id, a.day);                          -- the payroll's own period (cutoff day)
  perform public.ot_cap_check(a.employee_id, extract(year from a.day)::int, (p_minutes - a.ot_min) / 60.0);
  update public.attendance set ot_min = p_minutes, updated_by = auth.uid(), updated_at = now() where id = p_id;
end $$;

create or replace function public.att_ot_to_comp(p_att uuid, p_minutes integer, p_rate numeric, p_consent boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare a public.attendance;
begin
  select * into a from public.attendance where id = p_att for update;
  if not found then raise exception 'السجل غير موجود'; end if;
  if not (public.has_role(a.company_id, array['owner','admin','hr']) or public.fin_can(a.company_id, 'hr_att_edit')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.not_own_pay(a.company_id, a.employee_id);                      -- 0267
  if p_minutes is null or p_minutes <= 0 or p_minutes > a.ot_min then raise exception 'الدقائق المحوّلة من الإضافي المعتمد (حتى % دقيقة)', a.ot_min; end if;
  perform public.att_lock_check(a.employee_id, a.day);
  update public.attendance set ot_min = ot_min - p_minutes, ot_comp_min = ot_comp_min + p_minutes where id = p_att;
  return public.comp_credit(a.employee_id, round(p_minutes / 60.0, 2), p_rate, a.day, p_consent, 'تحويل إضافي يوم ' || a.day, p_att);
end $$;

create or replace function public.ot_preapproved_apply(p_emp uuid, p_day date) returns void
language plpgsql security definer set search_path = public as $$
declare a public.attendance; v int;
begin
  select * into a from public.attendance where employee_id = p_emp and day = p_day;
  if not found then return; end if;
  if public.att_day_locked(p_emp, p_day) then return; end if;                   -- 0267: the payroll's own period
  v := least(greatest(a.extra_min - a.ot_comp_min, 0), public.ot_preapproved_min(p_emp, p_day));
  if v > a.ot_min then update public.attendance set ot_min = v where id = a.id; end if;
end $$;

-- ---------- 7. days of a period after its payroll was calculated are counted in the next payroll ----------
-- att_month counts absences up to yesterday; a payroll approved before the end of its period (no cutoff, approved on the 25th) kept
-- att_to = the month's end, so the next payroll started after it and the last days' absences and overtime were never counted, and
-- their overtime could not be approved. Each line now records the last attendance day it counted (att_through, = the period's end
-- or yesterday when it was calculated). The next payroll counts attendance (absence, late, overtime) from the day after, and only the
-- counted days are locked (att_day_locked). Leave (unpaid, sick) keeps the payroll's whole period, as before.
alter table public.payroll_lines add column if not exists att_through date;

create or replace function public.att_day_locked(p_emp uuid, p_day date) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id
                 where l.employee_id = p_emp and r.status <> 'draft'
                   and p_day between coalesce(r.att_from, make_date(r.year, r.month, 1))
                                 and least(coalesce(r.att_to, (make_date(r.year, r.month, 1) + interval '1 month - 1 day')::date),
                                           coalesce(l.att_through, (r.approved_at at time zone 'Asia/Riyadh')::date, 'infinity'::date)))
$$;
revoke all on function public.att_day_locked(uuid, date) from public, anon, authenticated;

-- ---------- 8. sick leave approved after its payroll (Art. 117) ----------
-- Art. 117 (site/kb/labor_law.json): full wage for the first 30 days, three quarters for the next 60, none for the following 30
-- within one year. sick_deduction counts the days of the current period only, so a medical report approved after its period's payroll
-- was approved was never deducted (WAD-54 fixed this for unpaid leave only). The next draft now deducts what the approved payrolls
-- should have deducted for sick leave in their periods (at each period's own daily rate) less what they did deduct, shown separately
-- (payroll_lines.sick_prev_days / sick_prev, included in sick_deduction) and capped by what the payroll pays.
alter table public.payroll_lines add column if not exists sick_prev_days numeric(6,2) not null default 0,
  add column if not exists sick_prev numeric(12,2) not null default 0;

create or replace function public.sick_undeducted(p_emp uuid, p_before date) returns table(days numeric, amount numeric)
language plpgsql stable security definer set search_path = public as $$
declare c record; sd record; od numeric := 0; oa numeric := 0; dd numeric := 0; da numeric := 0; w record;
begin
  for c in select r.year, r.month, coalesce(r.att_from, make_date(r.year, r.month, 1)) f,
                  coalesce(r.att_to, (make_date(r.year, r.month, 1) + interval '1 month - 1 day')::date) t,
                  l.sick_days + l.sick_prev_days done_days, l.sick_deduction done_amt
             from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id
            where l.employee_id = p_emp and r.status <> 'draft' and make_date(r.year, r.month, 1) < p_before loop
    dd := dd + c.done_days; da := da + c.done_amt;
    if exists(select 1 from public.requests q where q.employee_id = p_emp and q.kind = 'leave' and q.sub = 'sick' and q.status = 'approved'
                and q.to_date >= c.f - 120 and q.from_date <= c.t) then              -- the 30/60/30 split reaches back at most 120 days
      select * into w from public.wage_month(p_emp, make_date(c.year, c.month, 1), (make_date(c.year, c.month, 1) + interval '1 month - 1 day')::date);
      select * into sd from public.sick_deduction(p_emp, c.f, c.t, w.rate_gross / 30);
      od := od + sd.days; oa := oa + sd.amount;
    end if;
  end loop;
  return query select greatest(0, od - dd), greatest(0, oa - da);
end $$;
revoke all on function public.sick_undeducted(uuid, date) from public, anon, authenticated;

-- ---------- 9. a full month of unpaid leave, and a net that would be negative (owner's decisions 2026-12-15) ----------
-- (b) A whole payroll period on unpaid leave (Art. 116) deducts the whole wage of the month whatever its length (a full February is
--     no wage, not 28/30 of it). A part of a month keeps wage / 30 per day (0261 absence_amount).
-- (c) The net is never below zero. When the deductions are more than what is paid (e.g. the employee's GOSI share in a month without
--     wage: the GOSI amounts stay as computed), the net is 0 and the rest (carry_out) is recovered in the next payroll as its own line
--     «مستحق من الشهر السابق» (carry_in), once: what is still due = carried out by approved payrolls − recovered by approved payrolls
--     − waived. Recovery keeps within the half-wage limit with the other deductions (Art. 93); the rest waits. HR (or the owner) may
--     waive it (payroll_carry_waive, Dr 5200 / Cr 1500). In the entry the shortfall is a receivable from the employee (Dr 1500) and
--     its recovery reduces it (Cr 1500).
alter table public.payroll_lines add column if not exists carry_in numeric(12,2) not null default 0,
  add column if not exists carry_out numeric(12,2) not null default 0;

create table if not exists public.payroll_carry_waivers (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  amount numeric(12,2) not null check (amount > 0),
  note text not null,
  entry_id uuid,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now());
create index if not exists payroll_carry_waivers_emp on public.payroll_carry_waivers(employee_id);
create index if not exists payroll_carry_waivers_co on public.payroll_carry_waivers(company_id);
alter table public.payroll_carry_waivers enable row level security;
create policy carry_waivers_read on public.payroll_carry_waivers for select using (
  (company_id in (select public.role_cos(array['owner','admin','hr','finance']))) or (employee_id in (select public.my_emp_ids())));
revoke insert, update, delete, truncate on public.payroll_carry_waivers from anon, authenticated;

-- what the employee still owes from payrolls approved before p_before
create or replace function public.payroll_carry_due(p_emp uuid, p_before date) returns numeric
language sql stable security definer set search_path = public as $$
  select greatest(0,
    coalesce((select sum(l.carry_out - l.carry_in) from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id
               where l.employee_id = p_emp and r.status <> 'draft' and make_date(r.year, r.month, 1) < p_before), 0)
    - coalesce((select sum(w.amount) from public.payroll_carry_waivers w where w.employee_id = p_emp), 0))
$$;
revoke all on function public.payroll_carry_due(uuid, date) from public, anon, authenticated;

create or replace function public.payroll_carry_waive(p_emp uuid, p_note text) returns numeric
language plpgsql security definer set search_path = public as $$
declare e public.employees; amt numeric; wid uuid; je uuid;
begin
  select * into e from public.employees where id = p_emp for update;
  if not found then raise exception 'الموظف غير موجود'; end if;
  perform public.require_role(e.company_id, array['owner','admin','hr']);
  perform public.not_own_pay(e.company_id, p_emp);
  if length(trim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الإعفاء'; end if;
  amt := public.payroll_carry_due(p_emp, 'infinity'::date);
  if amt <= 0 then raise exception 'لا يوجد مستحق على الموظف من مسير سابق'; end if;
  insert into public.payroll_carry_waivers(company_id, employee_id, amount, note) values (e.company_id, p_emp, amt, trim(p_note)) returning id into wid;
  je := public.post_journal(e.company_id, public.riyadh_today(), 'إعفاء موظف من مستحق مسير سابق: ' || e.full_name, 'payroll', wid,
          jsonb_build_array(jsonb_build_object('a','5200','d',amt), jsonb_build_object('a','1500','c',amt)));
  update public.payroll_carry_waivers set entry_id = je where id = wid;
  perform public.payroll_recalc_emp(p_emp);
  return amt;
end $$;
revoke all on function public.payroll_carry_waive(uuid, text) from public, anon;
grant execute on function public.payroll_carry_waive(uuid, text) to authenticated;

-- the line calculation with 3, 7, 8 and 9 (0261's otherwise unchanged)
CREATE OR REPLACE FUNCTION public.payroll_line_recalc(p_run uuid, p_emp uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.payroll_runs; e public.employees; ms date; me date; ab numeric; l public.payroll_lines; g numeric; gp numeric; sk record; adv_sched numeric; room numeric;
        am record; deduct_late boolean; cap numeric; pen record; take numeric; pen_total numeric := 0; wm record; pp record; vps date; vpe date;
        pms date; pme date; pr public.payroll_runs; arr numeric := 0; arr_days int := 0; wp record; gnew boolean; ge numeric := 0; gr numeric := 0;
        la record; lroom numeric; ltot numeric := 0;
        prev numeric := 0; ab_amt numeric; prev_amt numeric; att_amt numeric;
        vas date; vae date; prev_thr date; sp record; sp_days numeric := 0; sp_amt numeric := 0; full_days int; base numeric; due numeric; cin numeric := 0; cout numeric := 0;
begin
  select * into r from public.payroll_runs where id = p_run for update;         -- 0267: waits for an approval in progress
  if not found or r.status <> 'draft' then return; end if;                      -- an approved payroll keeps its figures
  select * into e from public.employees where id = p_emp;
  select * into l from public.payroll_lines where run_id = p_run and employee_id = p_emp;
  if not found then return; end if;
  select att_deduct_late into deduct_late from public.companies where id = r.company_id;
  ms := make_date(r.year, r.month, 1); me := (ms + interval '1 month - 1 day')::date;
  select * into pp from public.payroll_period(r.company_id, r.year, r.month);
  vps := pp.ps;                                                    -- attendance / leave period of this payroll
  vpe := case when e.end_date between ms and me then me else least(pp.pe, me) end;   -- a leaver's last payroll runs to the last day
  -- 0267: attendance from the day after the last day an approved payroll counted for him, up to yesterday
  select max(coalesce(x.att_through, least(coalesce(xr.att_to, (make_date(xr.year, xr.month, 1) + interval '1 month - 1 day')::date),
                                          (xr.approved_at at time zone 'Asia/Riyadh')::date)))
    into prev_thr from public.payroll_lines x join public.payroll_runs xr on xr.id = x.run_id
   where x.employee_id = p_emp and xr.status <> 'draft' and make_date(xr.year, xr.month, 1) < ms;
  vas := case when prev_thr is not null and prev_thr + 1 < vps then prev_thr + 1 else vps end;
  vae := least(vpe, public.riyadh_today() - 1);
  select * into wm from public.wage_month(p_emp, ms, me);
  g := wm.rate_gross;                                              -- daily rates: the wage in force on the last day worked
  gp := wm.basic + wm.housing + wm.transport + wm.allowances;     -- what is earned this month (Art. 2: allowances are wage)
  -- previous month's days of someone who was not in last month's (closed) payroll: a joiner after the cutoff
  pms := (ms - interval '1 month')::date; pme := ms - 1;
  select * into pr from public.payroll_runs where company_id = r.company_id and year = extract(year from pms)::int and month = extract(month from pms)::int;
  if e.hire_date between pms and pme and pr.id is not null and pr.status <> 'draft'
     and not exists(select 1 from public.payroll_lines x where x.run_id = pr.id and x.employee_id = p_emp) then
    select * into wp from public.wage_month(p_emp, pms, pme);
    arr := wp.basic + wp.housing + wp.transport + wp.allowances; arr_days := wp.days;
  end if;
  -- GOSI by the days worked in the month (since Feb 2022), plus the previous month's days paid as dues
  gnew := public.gosi_is_new(e.gosi_new, e.hire_date);
  ge := round(public.gosi_emp_for(e, wm.rate_basic, wm.rate_housing, gnew, me) * wm.days / 30.0, 2);
  gr := round(public.gosi_er_for(e, wm.rate_basic, wm.rate_housing, gnew, me) * wm.days / 30.0, 2);
  if arr_days > 0 then
    ge := ge + round(public.gosi_emp_for(e, wp.rate_basic, wp.rate_housing, gnew, pme) * arr_days / 30.0, 2);
    gr := gr + round(public.gosi_er_for(e, wp.rate_basic, wp.rate_housing, gnew, pme) * arr_days / 30.0, 2);
  end if;
  select coalesce(sum(greatest(0, least(to_date, vpe, coalesce(e.end_date, vpe)) - greatest(from_date, vps, e.hire_date) + 1)), 0) into ab
  from public.requests where employee_id = p_emp and kind = 'leave' and sub = 'unpaid' and status = 'approved' and from_date <= vpe and to_date >= vps;
  full_days := least(vpe, coalesce(e.end_date, vpe)) - greatest(vps, e.hire_date) + 1;
  -- 0261: unpaid leave approved after an earlier payroll was approved
  prev := public.unpaid_leave_undeducted(p_emp, ms);
  select * into sk from public.sick_deduction(p_emp, vps, vpe, g / 30);
  select * into am from public.att_month(p_emp, vas, vae);
  -- 0261: a deduction for days not worked never takes more than the wage this payroll pays
  -- 0267 (b): the whole period on unpaid leave = the whole wage of the month, whatever its length
  ab_amt := case when ab > 0 and ab >= full_days then greatest(gp, 0) else public.absence_amount(g, ab, gp) end;
  prev_amt := public.absence_amount(g, prev, gp + arr - ab_amt);
  if g > 0 and prev_amt < round(g / 30 * prev, 2) then prev := round(prev_amt / (g / 30), 2); end if;   -- the rest waits for the next payroll
  att_amt := public.absence_amount(g, am.absent_days, gp + arr - ab_amt - prev_amt);
  -- 0267 (8): sick days of earlier approved periods not deducted there, within what is left of the wage
  select * into sp from public.sick_undeducted(p_emp, ms);
  if sp.amount > 0 then
    sp_amt := least(sp.amount, greatest(0, gp + arr - ab_amt - prev_amt - att_amt - sk.amount));
    sp_days := case when sp_amt = sp.amount then sp.days else round(sp.days * sp_amt / sp.amount, 2) end;
  end if;
  update public.payroll_lines set
    basic = wm.basic, housing = wm.housing, transport = wm.transport, allowances = wm.allowances, gross = gp, paid_days = wm.days,
    arrears = arr, arrears_days = arr_days,
    gosi = ge, employer_gosi = gr,
    absence_days = ab, absence_prev_days = prev, absence = ab_amt + prev_amt,
    sick_days = sk.days, sick_prev_days = sp_days, sick_prev = sp_amt, sick_deduction = sk.amount + sp_amt,
    att_absent_days = am.absent_days, att_absence = att_amt, att_through = vae,
    late_min = am.late_min, late_deduction = case when deduct_late then round(g / 30 / 8 / 60 * am.late_min, 2) else 0 end,
    att_ot_hours = round(am.ot_min / 60.0, 2),
    overtime = round((g / 30 / 8 + 0.5 * wm.rate_basic / 30 / 8) * (l.overtime_hours + round(am.ot_min / 60.0, 2)), 2)  -- Art. 107
  where run_id = p_run and employee_id = p_emp;
  select * into l from public.payroll_lines where run_id = p_run and employee_id = p_emp;
  gp := gp + arr;                                                  -- the caps below apply to all the wage due in this payroll
  delete from public.penalty_deductions d using public.penalties p where d.run_id = p_run and p.id = d.penalty_id and p.employee_id = p_emp;
  cap := greatest(0, least(round(g / 30 * 5, 2) - l.deductions, round(gp * 0.5, 2) - l.gosi - l.deductions - l.damages));
  for pen in select p.id, p.fine - coalesce((select sum(x.amount) from public.penalty_deductions x join public.payroll_runs rr on rr.id = x.run_id
                                                 where x.penalty_id = p.id and rr.status = 'approved'), 0) due
               from public.penalties p where p.employee_id = p_emp and p.status = 'applied' and p.fine > 0 and p.notified_on <= me
               order by p.notified_on, p.created_at loop
    exit when cap <= 0;
    take := least(pen.due, cap);
    if take > 0 then insert into public.penalty_deductions(run_id, penalty_id, amount) values (p_run, pen.id, take); cap := cap - take; pen_total := pen_total + take; end if;
  end loop;
  select coalesce(sum(d.amount),0) into adv_sched from public.advance_deductions d join public.requests q on q.id = d.request_id
   where d.run_id = p_run and q.employee_id = p_emp;
  room := greatest(0, round(gp * 0.5, 2) - l.gosi - l.deductions - l.damages - pen_total);
  if adv_sched > least(adv_sched, round(gp * 0.10, 2), room) then
    with x as (select d.request_id, d.amount, sum(d.amount) over (order by d.request_id) running from public.advance_deductions d
               join public.requests q on q.id = d.request_id where d.run_id = p_run and q.employee_id = p_emp)
    update public.advance_deductions ad set amount = greatest(0, least(x.amount, least(adv_sched, round(gp * 0.10, 2), room) - (x.running - x.amount)))
      from x where ad.run_id = p_run and ad.request_id = x.request_id;
    delete from public.advance_deductions where run_id = p_run and amount <= 0;
  end if;
  update public.payroll_lines set penalty_fine = pen_total, advance = least(adv_sched, round(gp * 0.10, 2), room)
   where run_id = p_run and employee_id = p_emp returning * into l;
  -- Art. 109: the wage of leave days up to the end of this payroll's period that was already paid before the leave is taken back here
  -- (it is the same wage paid early, not a deduction, so the Art. 92/93 caps do not apply); never below a zero net — the rest waits
  delete from public.leave_advance_takes t using public.leave_advances a where t.run_id = p_run and a.id = t.advance_id and a.employee_id = p_emp;
  base := l.gross + l.arrears + l.overtime + l.bonus - l.gosi - l.absence - l.att_absence - l.late_deduction - l.sick_deduction - l.deductions
          - l.penalty_fine - l.damages - l.advance;
  lroom := greatest(0, base);
  for la in select a.id, (case when a.to_date <= vpe then a.amount else least(a.amount, round(a.daily * (vpe - a.from_date + 1), 2)) end) - public.leave_advance_taken(a.id) due
              from public.leave_advances a where a.employee_id = p_emp and a.status = 'paid' and a.from_date <= vpe order by a.from_date, a.created_at loop
    exit when lroom <= 0;
    take := least(la.due, lroom);
    if take > 0 then insert into public.leave_advance_takes(run_id, advance_id, amount) values (p_run, la.id, take); lroom := lroom - take; ltot := ltot + take; end if;
  end loop;
  base := base - ltot;
  -- 0267 (c): never a negative net; a shortfall is carried to the next payroll, an earlier one is recovered within the Art. 93 half
  if base < 0 then cout := -base; base := 0;
  else
    due := public.payroll_carry_due(p_emp, ms);
    if due > 0 then
      cin := least(due, base, greatest(0, round(gp * 0.5, 2) - l.gosi - l.deductions - l.damages - l.penalty_fine - l.advance));
      base := base - cin;
    end if;
  end if;
  update public.payroll_lines set leave_paid = ltot, carry_in = cin, carry_out = cout, net = base
   where run_id = p_run and employee_id = p_emp;
end $function$;

-- the run's draft lines of an employee, each re-read under the run's lock (payroll_line_recalc skips a run approved meanwhile)
create or replace function public.payroll_recalc_emp(p_emp uuid) returns void
language plpgsql security definer set search_path = public as $$
declare x record;
begin
  for x in select l.run_id from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id
            where r.status = 'draft' and l.employee_id = p_emp order by r.year, r.month loop
    perform public.payroll_line_recalc(x.run_id, p_emp);
  end loop;
end $$;
revoke all on function public.payroll_recalc_emp(uuid) from public, anon, authenticated;

-- the entry of an approved payroll with 9 (c): a shortfall is a receivable from the employee (Dr 1500), a recovery reduces it (Cr 1500)
create or replace function public.payroll_approve(p_run uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; t record; me date; je uuid; pp record; exl jsonb;
begin
  select * into r from public.payroll_runs where id = p_run for update;
  perform public.require_role(r.company_id, array['owner','finance']);
  if r.status <> 'draft' then raise exception 'المسير معتمد مسبقاً'; end if;
  select coalesce(sum(gross + arrears + overtime + bonus - absence - att_absence - late_deduction - sick_deduction - damages),0) ex, coalesce(sum(gosi),0) g, coalesce(sum(employer_gosi),0) eg,
         coalesce(sum(advance + leave_paid + carry_in),0) adv, coalesce(sum(carry_out),0) co, coalesce(sum(net),0) n, coalesce(sum(deductions + penalty_fine),0) fines, count(*) c
    into t from public.payroll_lines where run_id = p_run;
  if t.c = 0 then raise exception 'المسير فارغ'; end if;
  insert into public.accounts(company_id, code, name, type, parent_code, is_header)
  values (r.company_id, '2450', 'غرامات العاملين — لصالح العمال (م73)', 'liab', '2000', false) on conflict do nothing;
  -- salary and employer-GOSI expense split by each employee's cost center
  select coalesce(jsonb_agg(x), '[]'::jsonb) into exl from (
    select jsonb_build_object('a','5200','d', sum(l.gross + l.arrears + l.overtime + l.bonus - l.absence - l.att_absence - l.late_deduction - l.sick_deduction - l.damages), 'cc', e.cost_center_id) x
      from public.payroll_lines l join public.employees e on e.id = l.employee_id where l.run_id = p_run group by e.cost_center_id
    union all
    select jsonb_build_object('a','5210','d', sum(l.employer_gosi), 'cc', e.cost_center_id)
      from public.payroll_lines l join public.employees e on e.id = l.employee_id where l.run_id = p_run group by e.cost_center_id) q;
  me := (make_date(r.year, r.month, 1) + interval '1 month - 1 day')::date;
  je := public.post_journal(r.company_id, me, 'استحقاق رواتب ' || lpad(r.month::text,2,'0') || '/' || r.year, 'payroll', r.id,
    exl || jsonb_build_array(jsonb_build_object('a','1500','d',t.co), jsonb_build_object('a','2400','c',t.g + t.eg), jsonb_build_object('a','1500','c',t.adv),
                      jsonb_build_object('a','2450','c',t.fines), jsonb_build_object('a','2300','c',t.n)));
  select * into pp from public.payroll_period(r.company_id, r.year, r.month);
  update public.payroll_runs set status = 'approved', approved_by = auth.uid(), approved_at = now(), att_from = pp.ps, att_to = least(pp.pe, me) where id = p_run;
  return je;
end $$;

-- ---------- 10. the calendar of employment contracts (owner's decision 2026-12-15; WAD-58, WAD-79, WAD-89) ----------
-- Art. 10 (site/kb/labor_law.json): «تحسب جميع المدد والمواعيد المنصوص عليها في هذا النظام بالتقويم الهجري، ما لم ينص في عقد العمل أو
-- لائحة تنظيم العمل على خلاف ذلك». The company chooses its contracts' calendar once in the settings: Gregorian (default; Waad's
-- contract texts now say all periods are counted in it) or Hijri (Umm al-Qura). Service is counted in real calendar years: completed
-- years from the start date, then the part of the current year in proportion to its days (Art. 84: «بنسبة ما قضاه منها»), instead of
-- days / 365. The last day of service is included (service through 31 Dec 2025 from 1 Jan 2016 = exactly 10 years). Used for the
-- Art. 84/85 award (eos_calc, eos_for_employee), the five years of Art. 109 (annual_entitlement, annual_leave_accrued) and the
-- service a leave type requires (submit_request).
alter table public.companies add column if not exists contract_calendar text not null default 'g' check (contract_calendar in ('g', 'h'));

-- Umm al-Qura month starts 1356–1500 AH (14 Mar 1937 – 2077), from the ICU «islamic-umalqura» calendar (the official Saudi calendar
-- tables): month lengths in order from 1 Muharram 1356 = 1937-03-14, «0» = 30 days, «9» = 29 days.
create table if not exists public.hijri_months (hy int not null, hm int not null check (hm between 1 and 12), g_start date not null unique,
  days int not null check (days in (29, 30)), primary key (hy, hm));
alter table public.hijri_months enable row level security;
revoke all on public.hijri_months from public, anon, authenticated;
insert into public.hijri_months(hy, hm, g_start, days)
select 1356 + (i - 1) / 12, 1 + (i - 1) % 12, date '1937-03-14' + coalesce(sum(len) over (order by i rows between unbounded preceding and 1 preceding), 0)::int, len
  from (select i, case substr(s, i, 1) when '0' then 30 else 29 end len
          from (select '909090909000990909909000909090990900900909099900900090909909090090099090909090090909090909090900909099090900009909909090009090990909009009099090909000990909090900909009099090909000909909090900099090990900090909099090090090909909090090090909909090009090990990009009099909009000909990900900909090909090909009090990909009009099099000900909909900900090990990090009099099009009090909090909009090909099009009009909909000909090990900900909099090900900909909090900090990909090090090990990090090099099090090009990909009009099090909009090090990909090009099099090000909909909000900990990900900909099090900090990099090090900909909090900090909909900009090990990009009099099009009009909090909000990909909000909090990900900909099090900090909909090090099090909090090909090909090900099909909000090990999000090099099900090090909909090090090990909090090900909909090090090990909009009099099000900909909900900900990909090900909090990900090909099090090090909909090090099090909090090909090909090090099090990090009909909090009090990909000909099090900900909909090900909090909090900909009909090900090990990900090099099090009090909909009009090990909009009090990909009000990990090090099099090090090909909090090090909909009090090990909090009099099090000909909909000900990990900900909099090900909090099090900909009909090900090909909900090090990990090009099909009009009909090909009090909909009009090990900900909099090900900909909090090909009909090900900990909900900099099090900090909909900009090990909009009099090909009090909090909090090909099090000909909909000900990990900090909099090090090909909090090090909909090090090990909090009099090909009009909099009009090909900909009090909909000909090999000900909909900900090990990090090909090909090090909090990090900909099090900'::text s) x, generate_series(1, length(x.s)) i) y
on conflict do nothing;

create or replace function public.cal_add_years(p_date date, p_years int, p_cal text) returns date
language plpgsql stable security definer set search_path = public as $$
declare h public.hijri_months; t public.hijri_months; d int;
begin
  if coalesce(p_cal, 'g') <> 'h' then return (p_date + make_interval(years => p_years))::date; end if;   -- 29 Feb → 28 Feb
  select * into h from public.hijri_months where g_start <= p_date order by g_start desc limit 1;
  d := p_date - h.g_start + 1;
  if h.hy is null or d > h.days then raise exception 'التاريخ % خارج نطاق التقويم الهجري المتاح', p_date; end if;
  select * into t from public.hijri_months where hy = h.hy + p_years and hm = h.hm;
  if not found then raise exception 'التاريخ خارج نطاق التقويم الهجري المتاح'; end if;
  return t.g_start + least(d, t.days) - 1;                                       -- the 30th of a 29-day month → its last day
end $$;
revoke all on function public.cal_add_years(date, int, text) from public, anon;
grant execute on function public.cal_add_years(date, int, text) to authenticated;

-- years of service from p_start to p_end inclusive, in calendar years of p_cal ('g' / 'h')
create or replace function public.service_years(p_start date, p_end date, p_cal text) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare x date := p_end + 1; y int; a date; b date;
begin
  if p_start is null or p_end is null or x <= p_start then return 0; end if;
  y := greatest(0, floor((x - p_start) / case when p_cal = 'h' then 354.37 else 365.25 end)::int - 1);
  while public.cal_add_years(p_start, y + 1, p_cal) <= x loop y := y + 1; end loop;
  a := public.cal_add_years(p_start, y, p_cal); b := public.cal_add_years(p_start, y + 1, p_cal);
  return y + (x - a)::numeric / (b - a);
end $$;
revoke all on function public.service_years(date, date, text) from public, anon;
grant execute on function public.service_years(date, date, text) to authenticated;

create or replace function public.contract_calendar_set(p_company uuid, p_cal text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner','admin']);
  if p_cal is null or p_cal not in ('g', 'h') then raise exception 'اختر التقويم الميلادي أو الهجري'; end if;
  update public.companies set contract_calendar = p_cal where id = p_company;
end $$;
revoke all on function public.contract_calendar_set(uuid, text) from public, anon;
grant execute on function public.contract_calendar_set(uuid, text) to authenticated;

drop function if exists public.eos_calc(numeric, date, date, text, numeric);
create or replace function public.eos_calc(p_wage numeric, p_start date, p_end date, p_reason text, p_unused_leave numeric default 0, p_cal text default 'g')
returns table(years numeric, full_award numeric, fraction numeric, award numeric, leave_pay numeric, total numeric)
language plpgsql stable set search_path = public as $$
declare y numeric; f numeric; fa numeric;
begin
  if p_end < p_start then raise exception 'نهاية الخدمة قبل بدايتها'; end if;
  f := public.eos_fraction(p_reason, 0);
  if f is null then raise exception 'سبب انتهاء خدمة غير معروف: %', p_reason; end if;
  y := public.service_years(p_start, p_end, coalesce(p_cal, 'g'));              -- 0267: calendar years (Art. 10), not days / 365
  fa := case when y <= 5 then p_wage / 2 * y else p_wage / 2 * 5 + p_wage * (y - 5) end;
  f := public.eos_fraction(p_reason, y);
  return query select round(y, 4), round(fa, 2), round(f, 4), round(fa * f, 0), round(p_wage / 30 * coalesce(p_unused_leave,0), 0),
                      round(fa * f, 0) + round(p_wage / 30 * coalesce(p_unused_leave,0), 0);
end $$;
revoke all on function public.eos_calc(numeric, date, date, text, numeric, text) from public, anon;
grant execute on function public.eos_calc(numeric, date, date, text, numeric, text) to authenticated;

-- Art. 116 (site/kb/labor_law.json): «ويعد عقد العمل موقوفًا خلال مدة الإجازة فيما زاد على عشرين يومًا». Owner's decision (2026-12-15):
-- back-to-back unpaid-leave requests are ONE leave for the twenty days: the next request starts the day after the previous one ends, or
-- only rest days / official holidays of the employee's work calendar lie between them (his roster, else his shift's work days; with no
-- shift at all, Friday is the rest day, Art. 104(1)). Only leave days are counted, never the rest days between. Days after p_end do not count.
create or replace function public.unpaid_leave_excluded(p_emp uuid, p_end date) returns int
language plpgsql stable security definer set search_path = public as $$
declare e public.employees; s public.shifts; r record; bs date; be date; days int := 0; ex int := 0; d date; gap_work boolean;
begin
  select * into e from public.employees where id = p_emp;
  s := public.employee_shift(p_emp);
  for r in select from_date f, least(to_date, p_end) t from public.requests
            where employee_id = p_emp and kind = 'leave' and sub = 'unpaid' and status = 'approved' and from_date <= p_end order by from_date, to_date loop
    if be is not null then
      gap_work := false; d := be + 1;
      while d < r.f and not gap_work loop
        gap_work := not exists(select 1 from public.holidays h where h.company_id = e.company_id and h.day = d)
          and case when s.id is null and not exists(select 1 from public.shift_roster x where x.employee_id = p_emp and x.day = d)
                   then extract(dow from d)::int <> 5 else public.is_workday(p_emp, d) end;
        d := d + 1;
      end loop;
      if gap_work then ex := ex + greatest(0, days - 20); be := null; days := 0; end if;
    end if;
    if be is null then bs := r.f; be := r.t; days := r.t - r.f + 1;
    elsif r.t > be then days := days + (r.t - greatest(r.f, be + 1) + 1); be := r.t; end if;
  end loop;
  if be is not null then ex := ex + greatest(0, days - 20); end if;
  return ex;
end $$;
revoke all on function public.unpaid_leave_excluded(uuid, date) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.eos_for_employee(p_emp uuid, p_end date, p_reason text, p_contract_end date DEFAULT NULL::date)
 RETURNS TABLE(wage numeric, service_days integer, excluded_days integer, years numeric, full_award numeric, fraction numeric, award numeric, leave_days numeric, leave_pay numeric, compensation numeric, total numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare e public.employees; w numeric; ex int := 0; sd int; y numeric; fa numeric; f numeric; lb numeric; comp numeric := 0; r record; cal text;
begin
  select * into e from public.employees where id = p_emp;
  if not found then raise exception 'الموظف غير موجود'; end if;
  perform public.require_role(e.company_id, array['owner','admin','hr','finance']);
  if p_end < e.hire_date then raise exception 'نهاية الخدمة قبل بدايتها'; end if;
  if public.eos_fraction(p_reason, 0) is null then raise exception 'سبب انتهاء خدمة غير معروف: %', p_reason; end if;
  select contract_calendar into cal from public.companies where id = e.company_id;
  w := public.gross_wage(e);                       -- Art. 84: last wage
  ex := public.unpaid_leave_excluded(p_emp, p_end);              -- Art. 116: suspended beyond 20 days of one leave (back-to-back requests merged)
  sd := (p_end - e.hire_date + 1) - ex;
  y := public.service_years(e.hire_date, p_end - ex, cal);      -- 0267: calendar years (Art. 10); suspended days shorten the service
  fa := case when y <= 5 then w / 2 * y else w / 2 * 5 + w * (y - 5) end;
  f := public.eos_fraction(p_reason, y);
  lb := greatest(0, public.annual_leave_unused(p_emp, p_end));   -- Art. 111
  if p_reason = 'noreason' then                                  -- Art. 77
    comp := case when p_contract_end is null then greatest(w / 30 * 15 * y, w * 2)
                 else greatest(w / 30 * greatest(p_contract_end - p_end, 0), w * 2) end;
  end if;
  return query select w, sd, ex, round(y, 4), round(fa, 2), round(f, 4), round(fa * f, 2), coalesce(lb, 0), round(w / 30 * coalesce(lb, 0), 2),
                      round(comp, 2), round(fa * f, 2) + round(w / 30 * coalesce(lb, 0), 2) + round(comp, 2);
end $function$;

-- Art. 109: 21 days a year, 30 once the worker has completed five years (the fifth anniversary in the company's calendar)
create or replace function public.annual_entitlement(p_hire date, p_as_of date, p_cal text) returns int
language sql stable security definer set search_path = public as $$
  select case when p_as_of >= public.cal_add_years(p_hire, 5, coalesce(p_cal, 'g')) then 30 else 21 end
$$;
create or replace function public.annual_entitlement(p_hire date, p_as_of date) returns int
language sql stable security definer set search_path = public as $$ select public.annual_entitlement(p_hire, p_as_of, 'g') $$;
create or replace function public.annual_leave_accrued(p_hire date, p_as_of date, p_cal text) returns numeric
language sql stable security definer set search_path = public as $$
  -- the days up to the fifth anniversary accrue 21 a year, the days after it 30 (1,826 days before, whatever the leap years)
  select case when p_as_of < p_hire then 0 else
    round(least(p_as_of - p_hire + 1, public.cal_add_years(p_hire, 5, coalesce(p_cal, 'g')) - p_hire) * 21 / 365.0
        + greatest(p_as_of - p_hire + 1 - (public.cal_add_years(p_hire, 5, coalesce(p_cal, 'g')) - p_hire), 0) * 30 / 365.0, 2) end
$$;
create or replace function public.annual_leave_accrued(p_hire date, p_as_of date) returns numeric
language sql stable security definer set search_path = public as $$ select public.annual_leave_accrued(p_hire, p_as_of, 'g') $$;
revoke all on function public.annual_entitlement(date, date, text), public.annual_leave_accrued(date, date, text) from public, anon;
grant execute on function public.annual_entitlement(date, date, text), public.annual_leave_accrued(date, date, text) to authenticated;
CREATE OR REPLACE FUNCTION public.annual_leave_raw(e employees, p_as_of date)
 RETURNS TABLE(accrued numeric, taken numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with c as (select contract_calendar cal from public.companies where id = e.company_id)
  select case when e.leave_open_date is null then public.annual_leave_accrued(e.hire_date, p_as_of, (select cal from c))
              else e.leave_open_days + greatest(0, public.annual_leave_accrued(e.hire_date, p_as_of, (select cal from c))
                                                   - public.annual_leave_accrued(e.hire_date, e.leave_open_date, (select cal from c))) end,
         (select coalesce(sum(r.days), 0) from public.requests r where r.employee_id = e.id and r.kind = 'leave' and r.sub = 'annual'
             and r.status in ('pending','approved') and (e.leave_open_date is null or r.from_date > e.leave_open_date))::numeric
$function$;

-- ---------- 11. two requests at the same moment (F8) and the service a leave type requires ----------
-- submit_request read the employee without a lock, so two leave requests for the same days sent together (two taps, two devices)
-- both passed the overlap and balance checks. The employee's row is now locked first: his requests are submitted one at a time.
-- The service a leave type requires (min_service_years, e.g. Art. 114 Hajj) is counted in the company's calendar (10 above).
-- Only these two lines of the current definition (0151) change; the patch refuses to run if they are not found.
do $$
declare src text := pg_get_functiondef('public.submit_request(uuid, text, text, date, date, numeric, jsonb, text)'::regprocedure); n text;
begin
  n := replace(src, 'select * into e from public.employees where id = me;',
                    'select * into e from public.employees where id = me for update;   -- 0267: one submission at a time per employee');
  if n = src then raise exception '0267: submit_request lock line not found'; end if;
  src := n;
  n := replace(src, '(current_date - e.hire_date) / 365.0 < lt.min_service_years',
                    'public.service_years(e.hire_date, current_date, (select contract_calendar from public.companies where id = p_company)) < lt.min_service_years');
  if n = src then raise exception '0267: submit_request service line not found'; end if;
  execute n;
end $$;

-- ---------- 12. offline punches: 48 hours by default (owner's decision 2026-12-15) ----------
-- 0261 set 12 hours (1–48 per company). The owner chose 48 by default; companies may shorten it. No company has changed it yet
-- (every live company is the owner's own test), so those still on the old default move to 48.
alter table public.companies alter column att_offline_hours set default 48;
update public.companies set att_offline_hours = 48 where att_offline_hours = 12;

-- ---------- 13. «nobody but the owner sets their own figure» on every other path (follows 5) ----------
-- Every function that writes a pay or attendance figure for a chosen employee now refuses the caller's own record unless he is the owner:
-- the weekly wage of a daily worker (wage_week_set_line), compensatory-leave hours (comp_credit), the shift roster that decides workdays
-- and absences (roster_assign / roster_clear), the decision on a penalty or its grievance (pen_decide / pen_grievance_decide), leave pay
-- paid in advance (leave_advance_create / leave_advance_pay); approving the month's sales commissions leaves the approver's own for the
-- owner. Requests, shift swaps and approvals already exclude one's own (can_act_self, swap_can_decide). Computed batches (payroll_prepare,
-- wage_week_prepare, commission_calc, payroll_ot_fill from approved requests) set no figure by hand and are unchanged.
-- Each is patched in place (one line added to its current definition); the patch stops the migration if its anchor is not found.
do $$
declare x record; src text; n text;
begin
  for x in select * from (values
    ('wage_week_set_line', $a$if w.status <> 'draft' then raise exception 'مسير الأسبوع معتمد ولا يمكن تعديله'; end if;$a$,
       $b$ perform public.not_own_pay(w.company_id, p_emp);   -- 0267$b$),
    ('comp_credit', $a$perform public.require_role(e.company_id, array['owner','admin','hr']);$a$,
       $b$ perform public.not_own_pay(e.company_id, p_emp);   -- 0267$b$),
    ('roster_assign', $a$perform public.require_role(p_company, array['owner','admin','hr']);$a$,
       $b$ perform public.not_own_pay(p_company, x) from unnest(p_emps) x;   -- 0267$b$),
    ('roster_clear', $a$perform public.require_role(p_company, array['owner','admin','hr']);$a$,
       $b$ perform public.not_own_pay(p_company, x) from unnest(p_emps) x;   -- 0267$b$),
    ('pen_decide', $a$perform public.require_role(p.company_id, array['owner','admin','hr']);$a$,
       $b$ perform public.not_own_pay(p.company_id, p.employee_id);   -- 0267$b$),
    ('pen_grievance_decide', $a$perform public.require_role(p.company_id, array['owner','admin','hr']);$a$,
       $b$ perform public.not_own_pay(p.company_id, p.employee_id);   -- 0267$b$),
    ('leave_advance_create', $a$if q.kind <> 'leave' or q.sub <> 'annual' then$a$, null),
    ('leave_advance_pay', $a$perform public.require_role(a.company_id, array['owner','finance']);$a$,
       $b$ perform public.not_own_pay(a.company_id, a.employee_id);   -- 0267$b$),
    ('commission_approve', $a$and status = 'calculated' and amount > 0;$a$, null)) v(f, anchor, extra) loop
    src := pg_get_functiondef(('public.' || x.f)::regproc);
    if x.f = 'leave_advance_create' then
      n := replace(src, x.anchor, 'perform public.not_own_pay(q.company_id, q.employee_id);   -- 0267' || chr(10) || '  ' || x.anchor);
    elsif x.f = 'commission_approve' then
      n := replace(src, x.anchor, 'and status = ''calculated'' and amount > 0'
                   || ' and (public.has_role(p_company, array[''owner'']) or employee_id is distinct from public.my_employee(p_company));   -- 0267: one''s own commission is the owner''s to approve');
    else
      n := replace(src, x.anchor, x.anchor || x.extra);
    end if;
    if n = src then raise exception '0267: anchor not found in %', x.f; end if;
    execute n;
  end loop;
end $$;

notify pgrst, 'reload schema';
