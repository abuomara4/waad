-- 0215: social insurance for GCC nationals (owner's go-ahead 2026-12-08, from the system review).
-- A GCC national working in the Kingdom is insured under the extension of insurance protection at his own country's rates
-- (GOSI's GCC guide; the rates differ by country and change, e.g. Oman's job-security branch in 2026). Waad states no rate:
-- HR enters the employee's and the employer's percentage from GOSI's monthly bill. Left empty, the employee is treated as before
-- (2% occupational hazards paid by the employer, nothing deducted). The base stays basic + housing within the 1,500–45,000 limits.
alter table public.employees add column if not exists gcc_emp_pct numeric(5,2) check (gcc_emp_pct is null or gcc_emp_pct between 0 and 30);
alter table public.employees add column if not exists gcc_er_pct numeric(5,2) check (gcc_er_pct is null or gcc_er_pct between 0 and 30);

create or replace function public.gosi_emp_for(e public.employees, p_basic numeric, p_housing numeric, p_new boolean, p_as_of date) returns numeric
language sql stable set search_path = public as $$
  select case when not e.is_saudi and e.gcc_emp_pct is not null then round(public.gosi_base(p_basic, p_housing) * e.gcc_emp_pct / 100, 2)
              else public.gosi_employee(e.is_saudi, p_basic, p_housing, p_new, p_as_of) end
$$;
create or replace function public.gosi_er_for(e public.employees, p_basic numeric, p_housing numeric, p_new boolean, p_as_of date) returns numeric
language sql stable set search_path = public as $$
  select case when not e.is_saudi and e.gcc_er_pct is not null then round(public.gosi_base(p_basic, p_housing) * e.gcc_er_pct / 100, 2)
              else public.gosi_employer(e.is_saudi, p_basic, p_housing, p_new, p_as_of) end
$$;
revoke all on function public.gosi_emp_for(public.employees, numeric, numeric, boolean, date) from public, anon, authenticated;
revoke all on function public.gosi_er_for(public.employees, numeric, numeric, boolean, date) from public, anon, authenticated;

-- the payroll line takes the GCC rates when set (body from 0179, only the two social-insurance calls changed)
create or replace function public.payroll_line_recalc(p_run uuid, p_emp uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; e public.employees; ms date; me date; ab numeric; l public.payroll_lines; g numeric; gp numeric; sk record; adv_sched numeric; room numeric;
        am record; deduct_late boolean; cap numeric; pen record; take numeric; pen_total numeric := 0; wm record; pp record; vps date; vpe date;
        pms date; pme date; pr public.payroll_runs; arr numeric := 0; arr_days int := 0; wp record; gnew boolean; ge numeric := 0; gr numeric := 0;
        la record; lroom numeric; ltot numeric := 0;
begin
  select * into r from public.payroll_runs where id = p_run;
  select * into e from public.employees where id = p_emp;
  select * into l from public.payroll_lines where run_id = p_run and employee_id = p_emp;
  select att_deduct_late into deduct_late from public.companies where id = r.company_id;
  ms := make_date(r.year, r.month, 1); me := (ms + interval '1 month - 1 day')::date;
  select * into pp from public.payroll_period(r.company_id, r.year, r.month);
  vps := pp.ps;                                                    -- attendance / leave period of this payroll
  vpe := case when e.end_date between ms and me then me else least(pp.pe, me) end;   -- a leaver's last payroll runs to the last day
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
  select * into sk from public.sick_deduction(p_emp, vps, vpe, g / 30);
  select * into am from public.att_month(p_emp, vps, vpe);
  update public.payroll_lines set
    basic = wm.basic, housing = wm.housing, transport = wm.transport, allowances = wm.allowances, gross = gp, paid_days = wm.days,
    arrears = arr, arrears_days = arr_days,
    gosi = ge, employer_gosi = gr,
    absence_days = ab, absence = round(g / 30 * ab, 2),
    sick_days = sk.days, sick_deduction = sk.amount,
    att_absent_days = am.absent_days, att_absence = round(g / 30 * am.absent_days, 2),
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
  update public.payroll_lines set penalty_fine = pen_total where run_id = p_run and employee_id = p_emp;
  select coalesce(sum(d.amount),0) into adv_sched from public.advance_deductions d join public.requests q on q.id = d.request_id
   where d.run_id = p_run and q.employee_id = p_emp;
  room := greatest(0, round(gp * 0.5, 2) - l.gosi - l.deductions - l.damages - pen_total);
  update public.payroll_lines set advance = least(adv_sched, round(gp * 0.10, 2), room) where run_id = p_run and employee_id = p_emp;
  if adv_sched > least(adv_sched, round(gp * 0.10, 2), room) then
    with x as (select d.request_id, d.amount, sum(d.amount) over (order by d.request_id) running from public.advance_deductions d
               join public.requests q on q.id = d.request_id where d.run_id = p_run and q.employee_id = p_emp)
    update public.advance_deductions ad set amount = greatest(0, least(x.amount, least(adv_sched, round(gp * 0.10, 2), room) - (x.running - x.amount)))
      from x where ad.run_id = p_run and ad.request_id = x.request_id;
    delete from public.advance_deductions where run_id = p_run and amount <= 0;
  end if;
  -- Art. 109: the wage of leave days up to the end of this payroll's period that was already paid before the leave is taken back here
  -- (it is the same wage paid early, not a deduction, so the Art. 92/93 caps do not apply); never below a zero net — the rest waits
  if r.status <> 'draft' then ltot := coalesce(l.leave_paid, 0);   -- an approved payroll keeps what it took
  else
    delete from public.leave_advance_takes t using public.leave_advances a where t.run_id = p_run and a.id = t.advance_id and a.employee_id = p_emp;
    select gross + arrears + overtime + bonus - gosi - absence - att_absence - late_deduction - sick_deduction - deductions - penalty_fine - damages - advance
      into lroom from public.payroll_lines where run_id = p_run and employee_id = p_emp;
    lroom := greatest(0, lroom);
    for la in select a.id, (case when a.to_date <= vpe then a.amount else least(a.amount, round(a.daily * (vpe - a.from_date + 1), 2)) end) - public.leave_advance_taken(a.id) due
                from public.leave_advances a where a.employee_id = p_emp and a.status = 'paid' and a.from_date <= vpe order by a.from_date, a.created_at loop
      exit when lroom <= 0;
      take := least(la.due, lroom);
      if take > 0 then insert into public.leave_advance_takes(run_id, advance_id, amount) values (p_run, la.id, take); lroom := lroom - take; ltot := ltot + take; end if;
    end loop;
  end if;
  update public.payroll_lines set leave_paid = ltot,
    net = gross + arrears + overtime + bonus - gosi - absence - att_absence - late_deduction - sick_deduction - deductions - penalty_fine - damages - advance - ltot
   where run_id = p_run and employee_id = p_emp;
end $$;
