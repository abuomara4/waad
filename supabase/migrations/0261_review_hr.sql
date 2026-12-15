-- 0261: the medium HR and payroll findings of the full review (2026-12-15).
--
-- 1. Attendance of a day inside an approved payroll's period (payroll_runs.att_from..att_to, 0029) could still be edited (att_set 0214,
--    the device import 0118 through it, an approved forgotten-punch request 0030 punch_apply, OT approval / conversion by calendar month
--    only, offline punches 0173/0194). The next payroll starts at att_to + 1, so the change was never paid or deducted. Such a day (up to
--    the approval day) is now locked for that employee; a difference is settled in the open payroll (bonus or fine).
-- 2. Unpaid leave approved after its month's payroll was approved was never deducted (0215 payroll_line_recalc counts only the current
--    period). The next draft now deducts the approved unpaid-leave days that fall in the employee's earlier approved periods and were not
--    deducted there, shown separately (payroll_lines.absence_prev_days).
-- 3. A deduction for unpaid leave / absence (wage / 30 x calendar days) could exceed the month's wage (31 days: net -180 on 5,400).
--    The amounts are now capped by what the payroll pays (absence_amount). Whether a month is always 30 days or its real length is the
--    owner's decision (left as is: a full February still deducts 28/30).
-- 4. HR (or an admin) could change their own pay, hire date, opening leave balance or end of service straight through the API, and the
--    owner's pay: now only the owner does that; the approved flows (salary review, approved request) are unchanged.
-- 5. A holder of the delegated «hr_pay_prep» (0214) could set his own bonus / overtime in the payroll: refused, as att_set does for
--    «hr_att_edit».
-- 7. The leave pay at the end of service (Art. 111) and the leave provision subtracted pending and future leave requests: they now
--    count only approved leave taken up to the date.
-- 8. Offline punches (0173 clock_offline, 0194 kiosk_punch_at) took a device time up to 48 hours back. The window is now per company
--    (default 12 hours, at most 48), and the server time each offline punch arrived is kept so HR sees the delay.
-- (6. Art. 85 thresholds by days / 365: an owner decision, Art. 10 counts periods by the Hijri calendar; not changed here.)

-- ---------- 1. locked attendance days ----------
create or replace function public.att_day_locked(p_emp uuid, p_day date) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id
                 where l.employee_id = p_emp and r.status <> 'draft'
                   and p_day between coalesce(r.att_from, make_date(r.year, r.month, 1))
                                 and least(coalesce(r.att_to, (make_date(r.year, r.month, 1) + interval '1 month - 1 day')::date),
                                           coalesce((r.approved_at at time zone 'Asia/Riyadh')::date, 'infinity'::date)))
$$;
-- (days of the period after the approval day were never counted, so correcting them changes no pay and keeps the record true)
revoke all on function public.att_day_locked(uuid, date) from public, anon, authenticated;

create or replace function public.att_lock_check(p_emp uuid, p_day date) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if public.att_day_locked(p_emp, p_day) then
    raise exception 'يوم % ضمن فترة مسير معتمد ومقفلة — تُسوّى الفروقات في المسير المفتوح بمكافأة أو حسم', p_day using errcode = '22023'; end if;
end $$;
revoke all on function public.att_lock_check(uuid, date) from public, anon, authenticated;

create or replace function public.att_set(p_company uuid, p_emp uuid, p_day date, p_in time, p_out time, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare e public.employees; s public.shifts; ti timestamptz; tout timestamptz; rid uuid;
begin
  if not (public.has_role(p_company, array['owner','admin','hr']) or (public.fin_can(p_company, 'hr_att_edit') and p_emp is distinct from public.my_employee(p_company))) then raise exception 'غير مصرح' using errcode = '42501'; end if;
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

create or replace function public.att_approve_ot(p_id uuid, p_minutes int) returns void
language plpgsql security definer set search_path = public as $$
declare a public.attendance;
begin
  select * into a from public.attendance where id = p_id;
  if not found then raise exception 'السجل غير موجود'; end if;
  if not (public.has_role(a.company_id, array['owner','admin','hr']) or (public.fin_can(a.company_id, 'hr_att_edit') and a.employee_id is distinct from public.my_employee(a.company_id))) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_minutes < 0 or p_minutes + a.ot_comp_min > a.extra_min then raise exception 'الإضافي المعتمد بين 0 و% دقيقة', a.extra_min - a.ot_comp_min; end if;
  if exists(select 1 from public.payroll_runs r where r.company_id = a.company_id and r.status <> 'draft'
            and make_date(r.year, r.month, 1) <= a.day and a.day < make_date(r.year, r.month, 1) + interval '1 month') then
    raise exception 'مسير هذا الشهر معتمد — لا يمكن تعديل الإضافي'; end if;
  perform public.att_lock_check(a.employee_id, a.day);                          -- 0261: the payroll's own period (cutoff day)
  perform public.ot_cap_check(a.employee_id, extract(year from a.day)::int, (p_minutes - a.ot_min) / 60.0);
  update public.attendance set ot_min = p_minutes, updated_by = auth.uid(), updated_at = now() where id = p_id;
end $$;

create or replace function public.att_ot_to_comp(p_att uuid, p_minutes integer, p_rate numeric, p_consent boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare a public.attendance;
begin
  select * into a from public.attendance where id = p_att for update;
  if not found then raise exception 'السجل غير موجود'; end if;
  if not (public.has_role(a.company_id, array['owner','admin','hr']) or (public.fin_can(a.company_id, 'hr_att_edit') and a.employee_id is distinct from public.my_employee(a.company_id))) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_minutes is null or p_minutes <= 0 or p_minutes > a.ot_min then raise exception 'الدقائق المحوّلة من الإضافي المعتمد (حتى % دقيقة)', a.ot_min; end if;
  if exists(select 1 from public.payroll_runs r where r.company_id = a.company_id and r.status <> 'draft'
            and make_date(r.year, r.month, 1) <= a.day and a.day < make_date(r.year, r.month, 1) + interval '1 month') then
    raise exception 'مسير هذا الشهر معتمد — لا يمكن تعديل الإضافي'; end if;
  perform public.att_lock_check(a.employee_id, a.day);                          -- 0261
  update public.attendance set ot_min = ot_min - p_minutes, ot_comp_min = ot_comp_min + p_minutes where id = p_att;
  return public.comp_credit(a.employee_id, round(p_minutes / 60.0, 2), p_rate, a.day, p_consent, 'تحويل إضافي يوم ' || a.day, p_att);
end $$;

create or replace function public.punch_apply(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r public.requests; a public.attendance; s public.shifts; ti timestamptz; tout timestamptz; aid uuid; why text;
begin
  select * into r from public.requests where id = p_id;
  perform public.att_lock_check(r.employee_id, r.from_date);                    -- 0261: the approval fails with the reason
  select * into a from public.attendance where employee_id = r.employee_id and day = r.from_date;
  ti := case when r.payload->>'in' is not null then public.riyadh_ts(r.from_date, (r.payload->>'in')::time) else a.check_in end;
  if ti is null then raise exception 'لا يوجد وقت حضور لهذا اليوم'; end if;
  if r.payload->>'out' is not null then
    tout := public.riyadh_ts(r.from_date, (r.payload->>'out')::time);
    if tout <= ti then tout := tout + interval '1 day'; end if;      -- a night shift ends the next day
  else tout := a.check_out; end if;
  if tout is not null and tout <= ti then raise exception 'وقت الانصراف قبل وقت الحضور'; end if;
  why := 'نسيان بصمة — طلب معتمد';
  if a.id is null then
    s := public.employee_shift_on(r.employee_id, r.from_date);
    insert into public.attendance(company_id, employee_id, day, shift_id, check_in, check_out, source, note)
    values (r.company_id, r.employee_id, r.from_date, s.id, ti, tout, 'request', why) returning id into aid;
  else
    update public.attendance set check_in = ti, check_out = tout, source = 'request', note = why, updated_at = now() where id = a.id;
    aid := a.id;
  end if;
  perform public.att_recalc(aid);
end $$;
revoke all on function public.punch_apply(uuid) from public, anon, authenticated;

-- ---------- 2 + 3. unpaid leave from closed periods, deductions capped by the wage ----------
alter table public.payroll_lines add column if not exists absence_prev_days numeric(6,2) not null default 0;

-- wage / 30 x days, never more than what is left to deduct (p_room): a pure function (tests below)
create or replace function public.absence_amount(p_rate numeric, p_days numeric, p_room numeric) returns numeric
language sql immutable set search_path = public as $$
  select greatest(0, least(greatest(coalesce(p_room, 0), 0), round(coalesce(p_rate, 0) / 30 * coalesce(p_days, 0), 2)))
$$;
revoke all on function public.absence_amount(numeric, numeric, numeric) from public, anon, authenticated;

-- approved unpaid-leave days inside the employee's approved payroll periods before p_before, less what those payrolls deducted
create or replace function public.unpaid_leave_undeducted(p_emp uuid, p_before date) returns numeric
language sql stable security definer set search_path = public as $$
  with e as (select * from public.employees where id = p_emp),
  closed as (
    select coalesce(r.att_from, make_date(r.year, r.month, 1)) f,
           coalesce(r.att_to, (make_date(r.year, r.month, 1) + interval '1 month - 1 day')::date) t,
           l.absence_days + l.absence_prev_days done
      from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id
     where l.employee_id = p_emp and r.status <> 'draft' and make_date(r.year, r.month, 1) < p_before)
  select greatest(0,
    coalesce((select sum(greatest(0, least(q.to_date, c.t, coalesce(e.end_date, c.t)) - greatest(q.from_date, c.f, e.hire_date) + 1))
                from closed c cross join e join public.requests q on q.employee_id = e.id
               where q.kind = 'leave' and q.sub = 'unpaid' and q.status = 'approved' and q.from_date <= c.t and q.to_date >= c.f), 0)
    - coalesce((select sum(done) from closed), 0))
$$;
revoke all on function public.unpaid_leave_undeducted(uuid, date) from public, anon, authenticated;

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
  -- 0261: unpaid leave approved after an earlier payroll was approved (an approved run keeps what it took)
  if r.status = 'draft' then prev := public.unpaid_leave_undeducted(p_emp, ms); else prev := coalesce(l.absence_prev_days, 0); end if;
  select * into sk from public.sick_deduction(p_emp, vps, vpe, g / 30);
  select * into am from public.att_month(p_emp, vps, vpe);
  -- 0261: a deduction for days not worked never takes more than the wage this payroll pays
  ab_amt := public.absence_amount(g, ab, gp);
  prev_amt := public.absence_amount(g, prev, gp + arr - ab_amt);
  if g > 0 and prev_amt < round(g / 30 * prev, 2) then prev := round(prev_amt / (g / 30), 2); end if;   -- the rest waits for the next payroll
  att_amt := public.absence_amount(g, am.absent_days, gp + arr - ab_amt - prev_amt);
  update public.payroll_lines set
    basic = wm.basic, housing = wm.housing, transport = wm.transport, allowances = wm.allowances, gross = gp, paid_days = wm.days,
    arrears = arr, arrears_days = arr_days,
    gosi = ge, employer_gosi = gr,
    absence_days = ab, absence_prev_days = prev, absence = ab_amt + prev_amt,
    sick_days = sk.days, sick_deduction = sk.amount,
    att_absent_days = am.absent_days, att_absence = att_amt,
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
end $function$;

-- ---------- 4. own pay and the owner's pay ----------
-- set by the approved flows (a salary review approved by the owner, a request approved along its route) for the rest of the transaction
create or replace function public.pay_guard_ok(p_company uuid, p_emp uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select (select auth.uid()) is null                                                  -- server jobs
      or coalesce(current_setting('role', true), 'none') not in ('authenticated', 'anon')  -- the database owner / service role, not an app user
      or coalesce(current_setting('waad.pay_flow', true), '') = '1'
      or public.has_role(p_company, array['owner'])
      or not exists(select 1 from public.members m where m.company_id = p_company and m.employee_id = p_emp
                      and (m.user_id = (select auth.uid()) or m.role = 'owner' or 'owner' = any(coalesce(m.extra_roles, '{}'))))
$$;
revoke all on function public.pay_guard_ok(uuid, uuid) from public, anon, authenticated;

create or replace function public.employees_pay_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (new.basic, new.housing, new.transport, new.hire_date, new.leave_open_days, new.leave_open_date, new.pay_basis, new.daily_rate,
      new.gosi_new, new.gcc_emp_pct, new.gcc_er_pct, new.grade_id, new.end_date, new.end_reason)
     is not distinct from
     (old.basic, old.housing, old.transport, old.hire_date, old.leave_open_days, old.leave_open_date, old.pay_basis, old.daily_rate,
      old.gosi_new, old.gcc_emp_pct, old.gcc_er_pct, old.grade_id, old.end_date, old.end_reason) then return new; end if;
  if not public.pay_guard_ok(new.company_id, new.id) then
    raise exception 'أجرك وتاريخ مباشرتك ورصيد إجازتك ونهاية خدمتك، وأجر المالك، يعدّلها المالك فقط' using errcode = '42501'; end if;
  return new;
end $$;
revoke all on function public.employees_pay_guard() from public, anon, authenticated;
create trigger employees_pay_guard before update on public.employees for each row execute function public.employees_pay_guard();

create or replace function public.allowances_pay_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare x public.employee_allowances := coalesce(new, old);
begin
  if not public.pay_guard_ok(x.company_id, x.employee_id) then
    raise exception 'أجرك وتاريخ مباشرتك ورصيد إجازتك ونهاية خدمتك، وأجر المالك، يعدّلها المالك فقط' using errcode = '42501'; end if;
  return coalesce(new, old);
end $$;
revoke all on function public.allowances_pay_guard() from public, anon, authenticated;
create trigger allowances_pay_guard before insert or update or delete on public.employee_allowances for each row execute function public.allowances_pay_guard();

-- the approved flows keep working for everyone (unchanged otherwise)
CREATE OR REPLACE FUNCTION public.review_apply(p_review uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.salary_reviews; l record; n int := 0;
begin
  select * into r from public.salary_reviews where id = p_review for update;
  if not found then raise exception 'المراجعة غير موجودة' using errcode = 'P0002'; end if;
  perform public.require_role(r.company_id, array['owner','admin','hr']);
  if r.status <> 'approved' then raise exception 'تُطبّق المراجعة بعد اعتمادها' using errcode = '22023'; end if;
  if r.effective_on > current_date then raise exception 'تُطبّق الزيادات في تاريخ سريانها أو بعده' using errcode = '22023'; end if;
  perform set_config('waad.pay_flow', '1', true);                              -- approved by the owner (0261)
  for l in select sl.*, e.basic from public.salary_review_lines sl join public.employees e on e.id = sl.employee_id
            where sl.review_id = p_review and sl.new_basic > sl.cur_basic and (e.end_date is null or e.end_date >= current_date) loop
    perform set_config('waad.sal_on', greatest(r.effective_on, (select hire_date from public.employees where id = l.employee_id))::text, true);
    perform set_config('waad.sal_reason', 'مراجعة الرواتب السنوية ' || r.year || ' (' || l.pct || '%)', true);
    update public.employees set basic = l.new_basic where id = l.employee_id;
    perform public.payroll_recalc_emp(l.employee_id);
    n := n + 1;
  end loop;
  perform set_config('waad.sal_on', '', true); perform set_config('waad.sal_reason', '', true); perform set_config('waad.pay_flow', '', true);
  update public.salary_reviews set status = 'applied', applied_at = now() where id = p_review;
  return n;
end $function$;

CREATE OR REPLACE FUNCTION public.decide_request(p_id uuid, p_approve boolean, p_note text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.requests; cur text; nxt int;
begin
  select * into r from public.requests where id = p_id for update;
  if not found then raise exception 'الطلب غير موجود'; end if;
  if r.status <> 'pending' then raise exception 'الطلب ليس بانتظار قرار'; end if;
  cur := r.route[r.step + 1];
  if not public.can_act(r, cur) then raise exception 'غير مصرح لك باعتماد هذه المرحلة (%)', public.step_label(cur) using errcode = '42501'; end if;
  if not p_approve then
    if coalesce(length(trim(p_note)),0) < 3 then raise exception 'اكتب سبب الرفض'; end if;
    update public.requests set status = 'rejected', decided_at = now(), step_at = now() where id = p_id;
    insert into public.request_actions(request_id, actor, actor_step, action, note) values (p_id, auth.uid(), cur, 'rejected', trim(p_note));
    return 'rejected';
  end if;
  insert into public.request_actions(request_id, actor, actor_step, action, note) values (p_id, auth.uid(), cur, 'approved', nullif(trim(p_note),''));
  nxt := r.step + 1;
  -- the same person holding the next step(s) approves once
  while nxt < cardinality(r.route) and public.can_act(r, r.route[nxt + 1]) loop
    insert into public.request_actions(request_id, actor, actor_step, action, note)
    values (p_id, auth.uid(), r.route[nxt + 1], 'approved', 'اعتماد تلقائي: المعتمد نفسه في المرحلة السابقة');
    nxt := nxt + 1;
  end loop;
  if nxt >= cardinality(r.route) then
    update public.requests set step = nxt, status = 'approved', decided_at = now(), step_at = now() where id = p_id;
    perform set_config('waad.pay_flow', '1', true);                            -- a request approved along its route (0261)
    perform public.on_request_approved(p_id);
    perform set_config('waad.pay_flow', '', true);
    return 'approved';
  end if;
  update public.requests set step = nxt, step_at = now() where id = p_id;
  return 'next:' || r.route[nxt + 1];
end $function$;

-- ---------- 5. the payroll-preparation delegate and his own line ----------
create or replace function public.payroll_set_line(p_run uuid, p_emp uuid, p_ot_hours numeric, p_bonus numeric, p_fines numeric, p_damages numeric default 0)
returns void language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; g numeric; l public.payroll_lines;
begin
  select * into r from public.payroll_runs where id = p_run for update;
  if not (public.has_role(r.company_id, array['hr','admin','owner'])
          or (public.fin_can(r.company_id, 'hr_pay_prep') and p_emp is distinct from public.my_employee(r.company_id))) then   -- never his own line (0261)
    raise exception 'غير مصرح' using errcode = '42501'; end if;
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

-- ---------- 7. unused leave at a date: approved leave taken up to that date ----------
create or replace function public.annual_leave_unused(p_emp uuid, p_as_of date) returns numeric
language sql stable security definer set search_path = public as $$
  select round(x.accrued - coalesce((
           select sum(case when q.to_date <= p_as_of then q.days
                           else round(q.days * (p_as_of - q.from_date + 1)::numeric / greatest(q.to_date - q.from_date + 1, 1), 2) end)
             from public.requests q
            where q.employee_id = e.id and q.kind = 'leave' and q.sub = 'annual' and q.status = 'approved' and q.from_date <= p_as_of
              and (e.leave_open_date is null or q.from_date > e.leave_open_date)), 0), 2)
    from public.employees e, public.annual_leave_raw(e, p_as_of) x where e.id = p_emp
$$;
revoke all on function public.annual_leave_unused(uuid, date) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.eos_for_employee(p_emp uuid, p_end date, p_reason text, p_contract_end date DEFAULT NULL::date)
 RETURNS TABLE(wage numeric, service_days integer, excluded_days integer, years numeric, full_award numeric, fraction numeric, award numeric, leave_days numeric, leave_pay numeric, compensation numeric, total numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare e public.employees; w numeric; ex int := 0; sd int; y numeric; fa numeric; f numeric; lb numeric; comp numeric := 0; r record;
begin
  select * into e from public.employees where id = p_emp;
  if not found then raise exception 'الموظف غير موجود'; end if;
  perform public.require_role(e.company_id, array['owner','admin','hr','finance']);
  if p_end < e.hire_date then raise exception 'نهاية الخدمة قبل بدايتها'; end if;
  if public.eos_fraction(p_reason, 0) is null then raise exception 'سبب انتهاء خدمة غير معروف: %', p_reason; end if;
  w := public.gross_wage(e);                       -- Art. 84: last wage
  for r in select from_date, least(to_date, p_end) t from public.requests where employee_id = p_emp and kind = 'leave' and sub = 'unpaid' and status = 'approved' and from_date <= p_end loop
    ex := ex + greatest(0, (r.t - r.from_date + 1) - 20);      -- Art. 116: suspended beyond 20 days
  end loop;
  sd := (p_end - e.hire_date + 1) - ex;
  y := sd / 365.0;
  fa := case when y <= 5 then w / 2 * y else w / 2 * 5 + w * (y - 5) end;
  f := public.eos_fraction(p_reason, y);
  lb := greatest(0, public.annual_leave_unused(p_emp, p_end));   -- Art. 111: the days not used by the end (0261: pending / later requests do not count)
  if p_reason = 'noreason' then                                  -- Art. 77
    comp := case when p_contract_end is null then greatest(w / 30 * 15 * y, w * 2)
                 else greatest(w / 30 * greatest(p_contract_end - p_end, 0), w * 2) end;
  end if;
  return query select w, sd, ex, round(y, 4), round(fa, 2), round(f, 4), round(fa * f, 2), coalesce(lb, 0), round(w / 30 * coalesce(lb, 0), 2),
                      round(comp, 2), round(fa * f, 2) + round(w / 30 * coalesce(lb, 0), 2) + round(comp, 2);
end $function$;

CREATE OR REPLACE FUNCTION public.leave_provision_preview(p_company uuid, p_as_of date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare rows jsonb; tot numeric; booked numeric;
begin
  if not (public.has_role(p_company, array['owner','admin','finance']) or public.fin_can(p_company, 'je')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('emp', x.id, 'name', x.full_name, 'days', x.days, 'daily', x.daily, 'amount', round(x.days * x.daily, 2)) order by x.full_name), '[]'), coalesce(sum(round(x.days * x.daily, 2)), 0)
    into rows, tot
    from (select e.id, e.full_name, greatest(coalesce(public.annual_leave_unused(e.id, p_as_of), 0), 0) days, round((e.basic + e.housing + e.transport) / 30, 2) daily   -- 0261
            from public.employees e where e.company_id = p_company and e.hire_date <= p_as_of and (e.end_date is null or e.end_date >= p_as_of)) x;
  booked := coalesce(public.account_balance(p_company, '2510', p_as_of), 0);
  return jsonb_build_object('rows', rows, 'total', tot, 'booked', -booked, 'adjust', tot + booked);
end $function$;

-- ---------- 8. offline punches: a shorter window per company, and the time they reached the server ----------
alter table public.companies add column att_offline_hours int not null default 12 check (att_offline_hours between 1 and 48);
alter table public.attendance add column if not exists in_recv_at timestamptz, add column if not exists out_recv_at timestamptz;

create or replace function public.att_offline_hours_set(p_company uuid, p_hours int) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if p_hours is null or p_hours < 1 or p_hours > 48 then raise exception 'مدة التسجيل دون اتصال بين ساعة و48 ساعة'; end if;
  update public.companies set att_offline_hours = p_hours where id = p_company;
end $$;
revoke all on function public.att_offline_hours_set(uuid, int) from public, anon;
grant execute on function public.att_offline_hours_set(uuid, int) to authenticated;

CREATE OR REPLACE FUNCTION public.clock_offline(p_company uuid, p_at timestamp with time zone, p_lat numeric DEFAULT NULL::numeric, p_lng numeric DEFAULT NULL::numeric, p_acc numeric DEFAULT NULL::numeric, p_photo text DEFAULT NULL::text, p_device text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare me uuid := public.my_employee(p_company); c public.companies; e public.employees; a public.attendance; s public.shifts;
        site uuid; d date; rid uuid;
begin
  if me is null then raise exception 'حسابك غير مربوط بسجل موظف' using errcode = '42501'; end if;
  select * into c from public.companies where id = p_company;
  if not c.att_enabled then raise exception 'تسجيل الحضور غير مفعّل في منشأتك'; end if;
  if not c.att_offline then raise exception 'التسجيل دون اتصال غير مفعّل في منشأتك'; end if;
  if p_at is null or p_at > now() + interval '2 minutes' then raise exception 'وقت التسجيل غير صحيح'; end if;
  if p_at < now() - make_interval(hours => c.att_offline_hours) then
    raise exception 'مضى على التسجيل دون اتصال أكثر من % ساعة — اطلب تعديل البصمة', c.att_offline_hours; end if;   -- 0261: per company
  d := (p_at at time zone 'Asia/Riyadh')::date;
  perform public.att_lock_check(me, d);                                         -- 0261
  select * into e from public.employees where id = me;
  if e.att_exempt then raise exception 'أنت معفى من تسجيل الحضور'; end if;
  if e.end_date is not null and e.end_date < d then raise exception 'انتهت خدمتك'; end if;
  perform public.att_identity_check(e, p_device, p_photo);   -- per-employee selfie / own device (0173)
  if c.att_geofence and not e.att_any_place and not public.remote_on(me, d) and exists(select 1 from public.work_sites where company_id = p_company) then
    if p_lat is null or p_lng is null then raise exception 'فعّل خدمة الموقع في جوالك ثم أعد المحاولة'; end if;
    select id into site from public.work_sites w where w.company_id = p_company and (e.work_site_id is null or w.id = e.work_site_id) and public.geo_dist_m(w.lat, w.lng, p_lat, p_lng) <= w.radius_m + coalesce(p_acc, 150) / 2
     order by public.geo_dist_m(w.lat, w.lng, p_lat, p_lng) limit 1;
    if site is null then raise exception 'كنت خارج نطاق مواقع العمل وقت التسجيل'; end if;
  end if;
  if exists(select 1 from public.attendance where employee_id = me and (check_in > p_at or check_out > p_at)) then raise exception 'يوجد تسجيل أحدث من هذا الوقت'; end if;
  select * into a from public.attendance where employee_id = me and check_out is null and check_in > p_at - interval '20 hours' and check_in < p_at order by check_in desc limit 1;
  if found then
    if p_at < a.check_in + interval '1 minute' then raise exception 'سجّلت حضورك قبل لحظات'; end if;
    update public.attendance set check_out = p_at, out_lat = p_lat, out_lng = p_lng, out_acc = p_acc, out_site = site, out_offline = true, out_recv_at = now(), out_photo = case when e.att_selfie then p_photo end, updated_by = auth.uid(), updated_at = now() where id = a.id;
    perform public.att_recalc(a.id);
    select * into a from public.attendance where id = a.id;
    return jsonb_build_object('action', 'out', 'at', a.check_out, 'offline', true);
  end if;
  if exists(select 1 from public.attendance where employee_id = me and day = d) then raise exception 'سجّلت الحضور والانصراف لهذا اليوم'; end if;
  s := public.employee_shift_on(me, d);
  insert into public.attendance(company_id, employee_id, day, shift_id, check_in, in_lat, in_lng, in_acc, in_site, in_offline, in_recv_at, in_photo)
  values (p_company, me, d, s.id, p_at, p_lat, p_lng, p_acc, site, true, now(), case when e.att_selfie then p_photo end) returning id into rid;
  perform public.att_recalc(rid);
  select * into a from public.attendance where id = rid;
  return jsonb_build_object('action', 'in', 'at', a.check_in, 'late_min', a.late_min, 'offline', true);
end $function$;

CREATE OR REPLACE FUNCTION public.kiosk_punch_at(p_token text, p_emp_no text, p_pin text, p_photo text, p_at timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare k public.att_kiosks; c public.companies; e public.employees; a public.attendance; s public.shifts; t timestamptz := coalesce(p_at, now()); d date := (coalesce(p_at, now()) at time zone 'Asia/Riyadh')::date; rid uuid; no text := btrim(coalesce(p_emp_no, ''));
begin
  if coalesce(p_token, '') !~ '^[0-9a-f]{64}$' then raise exception 'الكشك غير متاح'; end if;
  select * into k from public.att_kiosks where token = p_token and active;
  if not found then raise exception 'الكشك غير متاح'; end if;
  select * into c from public.companies where id = k.company_id;
  if not c.att_enabled then raise exception 'تسجيل الحضور غير مفعّل في المنشأة'; end if;
  if p_at is not null then   -- a punch kept on the tablet while it had no connection (0194), same rules as «حضوري» offline (0173)
    if not c.att_offline then raise exception 'التسجيل دون اتصال غير مفعّل في المنشأة'; end if;
    if p_at > now() + interval '2 minutes' then raise exception 'وقت التسجيل غير صحيح'; end if;
    if p_at < now() - make_interval(hours => c.att_offline_hours) then
      raise exception 'مضى على التسجيل دون اتصال أكثر من % ساعة', c.att_offline_hours; end if;   -- 0261: per company
  end if;
  -- the whole kiosk pauses after 30 wrong tries in 15 minutes (someone walking through employee numbers)
  if (select count(*) from public.kiosk_fails where kiosk_id = k.id and at > now() - interval '15 minutes') >= 30 then raise exception 'محاولات خاطئة كثيرة، حاول بعد ربع ساعة'; end if;
  if (select count(*) from public.kiosk_fails where kiosk_id = k.id and emp_no = no and at > now() - interval '15 minutes') >= 5 then
    raise exception 'محاولات كثيرة لهذا الرقم — حاول بعد ربع ساعة'; end if;
  select * into e from public.employees where company_id = k.company_id and lower(emp_no::text) = lower(no) and (end_date is null or end_date >= d) limit 1;
  if not found or not exists(select 1 from public.kiosk_pins kp where kp.employee_id = e.id and kp.hash = encode(sha256(convert_to(e.id::text || ':' || coalesce(p_pin, ''), 'UTF8')), 'hex')) then
    delete from public.kiosk_fails where at < now() - interval '1 day';
    insert into public.kiosk_fails(kiosk_id, emp_no) values (k.id, no);
    return jsonb_build_object('ok', false, 'msg', 'الرقم أو الرمز غير صحيح');   -- the same answer whether the number exists or not
  end if;
  if e.att_exempt then raise exception 'معفى من تسجيل الحضور'; end if;
  if e.att_selfie and (p_photo is null or length(p_photo) < 200) then raise exception 'التقط صورتك أولا'; end if;
  if p_photo is not null and length(p_photo) > 200000 then raise exception 'الصورة كبيرة'; end if;
  if p_at is not null then perform public.att_lock_check(e.id, d); end if;     -- 0261
  select * into a from public.attendance where employee_id = e.id and check_out is null and check_in > t - interval '20 hours' and check_in <= t order by check_in desc limit 1;
  if found then
    if t < a.check_in + interval '1 minute' then raise exception 'سجّلت حضورك قبل لحظات'; end if;
    update public.attendance set check_out = t, out_site = k.site_id, out_photo = case when e.att_selfie then p_photo end,
      out_offline = out_offline or p_at is not null, out_recv_at = case when p_at is not null then now() else out_recv_at end, updated_at = now() where id = a.id;
    perform public.att_recalc(a.id);
    select * into a from public.attendance where id = a.id;
    return jsonb_build_object('ok', true, 'action', 'out', 'name', e.full_name, 'at', a.check_out, 'worked_min', a.worked_min);
  end if;
  if exists(select 1 from public.attendance where employee_id = e.id and (check_in > t or check_out > t)) then raise exception 'يوجد تسجيل أحدث من هذا الوقت'; end if;
  if exists(select 1 from public.attendance where employee_id = e.id and day = d) then raise exception 'سجّلت الحضور والانصراف لهذا اليوم'; end if;
  s := public.employee_shift_on(e.id, d);
  insert into public.attendance(company_id, employee_id, day, shift_id, check_in, in_site, in_photo, in_offline, in_recv_at)
  values (k.company_id, e.id, d, s.id, t, k.site_id, case when e.att_selfie then p_photo end, p_at is not null, case when p_at is not null then now() end) returning id into rid;
  perform public.att_recalc(rid);
  select * into a from public.attendance where id = rid;
  return jsonb_build_object('ok', true, 'action', 'in', 'name', e.full_name, 'at', a.check_in, 'late_min', a.late_min);
end $function$;

notify pgrst, 'reload schema';
