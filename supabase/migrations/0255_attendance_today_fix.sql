-- 0255: one count of «late today» and «not clocked in» everywhere (the 2026-12-14 trial found the HR dashboard and Rasheed saying
-- 0 late while the attendance board said 4).
-- 1. hr_dashboard: «late» = anyone whose check-in today is late (late_min > 0), as the attendance board counts it; att_sheet calls a
--    record «late» only after its check-out, so people still at work were never counted. The rest of the function is unchanged (0221).
-- 2. att_recalc: a check-in after the shift has ended no longer counts hours of lateness beyond the shift itself (the trial: 19:43 on
--    an 08:00–16:00 shift gave «11 h 44 min late»); the whole shift is the most that can be missed, the same as a day of absence.
--    The rest is unchanged (0035).
CREATE OR REPLACE FUNCTION public.hr_dashboard(p_company uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare td date := public.riyadh_today(); r jsonb := '{}'; m date; hc int; j int; l int; avg_hc numeric := 0; leavers12 int := 0; nm int := 0; months jsonb := '[]';
begin
  if not public.has_role(p_company, array['owner','admin','hr','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  -- people
  select jsonb_build_object('active', count(*), 'saudi', count(*) filter (where is_saudi), 'female', count(*) filter (where gender = 'f'),
           'probation', count(*) filter (where probation_end >= td), 'avg_wage', round(coalesce(avg(basic + housing + transport), 0), 2))
    into r from public.employees where company_id = p_company and hire_date <= td and (end_date is null or end_date >= td);
  r := r || jsonb_build_object('by_dept', coalesce((select jsonb_agg(jsonb_build_object('name', coalesce(d.name, '—'), 'name_en', d.name_en, 'n', x.n) order by x.n desc)
           from (select department_id, count(*) n from public.employees where company_id = p_company and hire_date <= td and (end_date is null or end_date >= td) group by 1) x
           left join public.departments d on d.id = x.department_id), '[]'));
  -- 12 months: joiners, leavers, headcount at month end
  for i in reverse 11..0 loop
    m := (date_trunc('month', td) - make_interval(months => i))::date;
    select count(*) filter (where hire_date between m and (m + interval '1 month - 1 day')::date),
           count(*) filter (where end_date between m and (m + interval '1 month - 1 day')::date),
           count(*) filter (where hire_date <= (m + interval '1 month - 1 day')::date and (end_date is null or end_date > (m + interval '1 month - 1 day')::date))
      into j, l, hc from public.employees where company_id = p_company;
    months := months || jsonb_build_object('m', to_char(m, 'YYYY-MM'), 'joins', j, 'leaves', l, 'hc', hc);
    if hc > 0 or l > 0 then avg_hc := avg_hc + hc; nm := nm + 1; end if; leavers12 := leavers12 + l;
  end loop;
  r := r || jsonb_build_object('months', months, 'turnover', case when avg_hc > 0 then round(leavers12 / (avg_hc / nm) * 100, 1) else 0 end, 'turnover_months', nm);
  -- today's attendance
  r := r || jsonb_build_object('today', (select jsonb_build_object('expected', count(*) filter (where s.status <> 'off' and s.status <> 'holiday' and s.status <> 'leave' and s.status <> 'na'),
           'present', count(*) filter (where s.status in ('present','late','open','nocheckout')), 'late', count(*) filter (where coalesce(s.late_min, 0) > 0),
           'leave', count(*) filter (where s.status = 'leave'))
         from public.att_sheet(p_company, td, td) s));
  -- requests waiting
  r := r || jsonb_build_object('pending', coalesce((select jsonb_object_agg(kind, n) from (select kind, count(*) n from public.requests where company_id = p_company and status = 'pending' group by 1) x), '{}'));
  -- payroll cost of the last 6 payrolls
  r := r || jsonb_build_object('payroll', coalesce((select jsonb_agg(x order by x->>'p') from (
           select jsonb_build_object('p', pr.year || '-' || lpad(pr.month::text, 2, '0'), 'status', pr.status,
                  'gross', sum(pl.gross + pl.arrears + pl.overtime + pl.bonus), 'net', sum(pl.net), 'employer_gosi', sum(pl.employer_gosi), 'n', count(*)) x
             from public.payroll_runs pr join public.payroll_lines pl on pl.run_id = pr.id
            where pr.company_id = p_company group by pr.id order by pr.year desc, pr.month desc limit 6) q), '[]'));
  -- what needs attention
  r := r || jsonb_build_object(
    'docs30', case when public.has_role(p_company, array['owner','admin','hr']) then (select count(*) from public.doc_alerts(p_company, 30) a where a.level in ('expired','d30')) end,
    'leave_high', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'name', e.full_name, 'name_en', e.full_name_en, 'days', b.balance) order by b.balance desc)
        from public.employees e cross join lateral (select round(x.accrued - x.taken, 2) balance from public.annual_leave_raw(e, td) x) b
       where e.company_id = p_company and (e.end_date is null or e.end_date >= td) and b.balance > 30), '[]'),
    'ot_near_cap', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'name', e.full_name, 'name_en', e.full_name_en, 'hours', round(h, 1)) order by h desc)
        from public.employees e
        left join (select a.employee_id, sum(a.ot_min) am from public.attendance a where a.company_id = p_company
                     and a.day >= make_date(extract(year from td)::int, 1, 1) and a.day < make_date(extract(year from td)::int + 1, 1, 1) group by 1) oa on oa.employee_id = e.id
        left join (select l.employee_id, sum(l.overtime_hours) ph from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id
                    where r.company_id = p_company and r.year = extract(year from td)::int group by 1) op on op.employee_id = e.id
        cross join lateral (select coalesce(oa.am, 0) / 60.0 + coalesce(op.ph, 0) h) x
       where e.company_id = p_company and (e.end_date is null or e.end_date >= td) and x.h >= 600), '[]'),
    'comp_expiring', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'name', e.full_name, 'name_en', e.full_name_en, 'hours', b.balance_hours, 'use_by', c.use_by))
        from public.employees e
        join (select cc.employee_id, sum(cc.hours) earned, min(cc.use_by) filter (where cc.use_by >= td) use_by from public.comp_credits cc
               join public.employees ce on ce.id = cc.employee_id where ce.company_id = p_company group by 1) c on c.employee_id = e.id
        cross join lateral (select c.earned - coalesce((select sum(q.days) * 8 from public.requests q where q.employee_id = e.id and q.kind = 'leave'
                 and q.sub = 'comp' and q.status in ('pending','approved')), 0) balance_hours) b
       where e.company_id = p_company and (e.end_date is null or e.end_date >= td) and b.balance_hours > 0 and c.use_by <= td + 14), '[]'),
    'clearance_open', (select count(*) from public.employees e where e.company_id = p_company and e.end_date between td - 90 and td + 30
        and ((select count(*) from public.clearance_marks k where k.employee_id = e.id) < 4 or exists(select 1 from public.custody_items ci where ci.employee_id = e.id and ci.status = 'held'))),
    'policies_unacked', (select count(*) from public.policies p cross join public.employees e
        where p.company_id = p_company and p.active and e.company_id = p_company and (e.end_date is null or e.end_date >= td)
          and not exists(select 1 from public.policy_acks a where a.policy_id = p.id and a.employee_id = e.id)));
  return r;
end $function$;
;

create or replace function public.att_recalc(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare a public.attendance; s public.shifts; ss timestamptz; se timestamptz; workday boolean; late int := 0; early int := 0; worked int := 0; extra int := 0;
        pm int := 0; cov_l int := 0; cov_e int := 0; c public.companies; rmd boolean; nlen interval;
begin
  select * into a from public.attendance where id = p_id;
  select * into s from public.shifts where id = a.shift_id;
  workday := s.id is not null and public.is_workday(a.employee_id, a.day)
             and not exists(select 1 from public.holidays h where h.company_id = a.company_id and h.day = a.day);
  if s.id is not null then
    ss := public.riyadh_ts(a.day, s.start_time);
    se := public.riyadh_ts(a.day + case when s.end_time <= s.start_time then 1 else 0 end, s.end_time);
    -- Art. 98: in Ramadan, Muslim workers follow the shift's Ramadan time (or the company's Ramadan start + hours)
    select * into c from public.companies where id = a.company_id;
    select a.day between c.ramadan_from and c.ramadan_to and e.is_muslim into rmd from public.employees e where e.id = a.employee_id;
    if coalesce(rmd, false) then
      if s.ramadan_start is not null then
        ss := public.riyadh_ts(a.day, s.ramadan_start);
        se := public.riyadh_ts(a.day + case when s.ramadan_end <= s.ramadan_start then 1 else 0 end, s.ramadan_end);
      else
        nlen := se - ss;
        ss := public.riyadh_ts(a.day, coalesce(c.ramadan_start, s.start_time));
        se := ss + least(nlen, make_interval(mins => round(c.ramadan_hours * 60)::int + s.break_min));
      end if;
    end if;
  end if;
  if a.check_out is not null then worked := floor(extract(epoch from a.check_out - a.check_in) / 60); end if;
  if workday then
    if a.check_in > ss + make_interval(mins => s.grace_min) then late := least(ceil(extract(epoch from a.check_in - ss) / 60), ceil(extract(epoch from se - ss) / 60))::int; end if;
    if a.check_out is not null and a.check_out < se then early := ceil(extract(epoch from se - a.check_out) / 60); end if;
    if a.check_out is not null and a.check_out > se then extra := floor(extract(epoch from a.check_out - greatest(se, a.check_in)) / 60); end if;
    select coalesce(sum(round(coalesce((r.payload->>'hours')::numeric, 0) * 60)), 0)::int into pm
      from public.requests r where r.employee_id = a.employee_id and r.kind = 'permit' and r.status = 'approved' and r.from_date = a.day;
    cov_l := least(late, pm); cov_e := least(early, pm - cov_l);
    if worked > 300 then worked := worked - s.break_min; end if;   -- Art. 101: the break (due after 5 hours) is not working time
  else
    extra := worked;
  end if;
  update public.attendance set sched_start = case when workday then ss end, sched_end = case when workday then se end,
    late_min = late - cov_l, early_min = early - cov_e, permit_min = cov_l + cov_e, worked_min = worked, extra_min = extra, ot_min = least(ot_min, extra)
   where id = p_id;
end $$;

notify pgrst, 'reload schema';
