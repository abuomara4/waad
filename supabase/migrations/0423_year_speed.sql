-- 0423: what a full year of 5,000 people (and ten companies beside them) showed on 2027-01-02. The server stops a call at 8 seconds.
-- att_sheet joined the attendance of EVERY company to one company's people (3.3 million rows for one day): the company and the days are now in the join.
-- absence_report asked day by day, person by person (12 s): one pass for the whole company, same rules, same answer.
do $$ declare d text; n int; begin
  d := pg_get_functiondef('public.att_sheet(uuid,date,date,uuid)'::regprocedure);
  if d not like '%a.company_id = p_company and a.day between p_from and p_to%' then
    n := (length(d) - length(replace(d, 'left join public.attendance a on a.employee_id = e.id and a.day = dd.d', ''))) / length('left join public.attendance a on a.employee_id = e.id and a.day = dd.d');
    if n <> 1 then raise exception '0423: att_sheet changed (%)', n; end if;
    execute replace(d, 'left join public.attendance a on a.employee_id = e.id and a.day = dd.d', 'left join public.attendance a on a.employee_id = e.id and a.day = dd.d and a.company_id = p_company and a.day between p_from and p_to');
  end if;
  d := pg_get_functiondef('public.team_today(uuid,boolean)'::regprocedure);
  if d not like '%a.company_id = p_company and a.day = d%' then
    if strpos(d, 'left join public.attendance a on a.employee_id = e.id and a.day = d') = 0 then raise exception '0423: team_today changed'; end if;
    execute replace(d, 'left join public.attendance a on a.employee_id = e.id and a.day = d', 'left join public.attendance a on a.employee_id = e.id and a.company_id = p_company and a.day = d');
  end if;
  d := pg_get_functiondef('public.report_cost(uuid,date,date)'::regprocedure);
  if d not like '%a.day = ex.d and a.company_id = p_company%' then
    if strpos(d, 'left join public.attendance a on a.employee_id = ex.id and a.day = ex.d') = 0 then raise exception '0423: report_cost changed'; end if;
    execute replace(d, 'left join public.attendance a on a.employee_id = ex.id and a.day = ex.d', 'left join public.attendance a on a.employee_id = ex.id and a.day = ex.d and a.company_id = p_company and a.day >= p_a and a.day < p_b');
  end if;
end $$;

-- the absences of a company's people in their contract year: total, longest run and the run still going (absence_count and absent_dates, for everybody at once)
create or replace function public.absence_rows(p_company uuid, p_as_of date) returns table(emp uuid, cf date, ct date, tot int, mx int, now_streak int)
  language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare c public.companies; cal text; lo date;
begin
  select * into c from public.companies x where x.id = p_company; cal := coalesce(c.contract_calendar, 'g');
  lo := p_as_of - 400;
  return query
  with em as materialized (
    select x.id, x.hire_date, x.end_date, x.att_exempt, x.branch_id, case when y.a > p_as_of then y.b else y.a end cf, case when y.a > p_as_of then y.k - 1 else y.k end k, sh.id sid, sh.work_days wd
      from public.employees x
      cross join lateral (select z.k, public.cal_add_years(x.hire_date, z.k, cal) a, public.cal_add_years(x.hire_date, greatest(z.k - 1, 0), cal) b from (select floor(public.service_years(x.hire_date, p_as_of, cal))::int k) z) y
      left join lateral public.employee_shift(x.id) sh on true
     where x.company_id = p_company and x.hire_date <= p_as_of and (x.end_date is null or x.end_date >= p_as_of)),
  en as materialized (select em.*, public.cal_add_years(em.hire_date, em.k + 1, cal) - 1 ct from em),
  cd as materialized (
    select en.id, en.branch_id, g::date d from en
      cross join lateral generate_series(greatest(en.cf, en.hire_date, c.att_start), least(en.ct, p_as_of, coalesce(en.end_date, p_as_of), public.riyadh_today() - 1), interval '1 day') g
      left join public.shift_roster r on r.company_id = p_company and r.day >= lo and r.employee_id = en.id and r.day = g::date
     where c.att_enabled and c.att_start is not null and not en.att_exempt
       and case when r.employee_id is not null then not r.off and r.shift_id is not null else en.sid is not null and extract(dow from g::date)::int = any(en.wd) end),
  nt as materialized (
    select cd.* from cd left join public.attendance a on a.company_id = p_company and a.day >= lo and a.day <= p_as_of and a.employee_id = cd.id and a.day = cd.d where a.id is null),
  ab as materialized (
    select nt.id, nt.d from nt
     where not exists(select 1 from public.holidays h where h.company_id = p_company and h.day = nt.d and (h.branch_ids is null or nt.branch_id = any(h.branch_ids)))
       and not exists(select 1 from public.requests q where q.employee_id = nt.id and q.kind in ('leave','remote','trip') and q.status = 'approved' and nt.d between q.from_date and q.to_date)
       and not exists(select 1 from public.absence_marks m where m.employee_id = nt.id and m.day = nt.d and m.kind = 'excused')
    union
    select m.employee_id, m.day from public.absence_marks m join en on en.id = m.employee_id where m.company_id = p_company and m.kind = 'absent' and m.day between en.cf and least(en.ct, p_as_of)),
  ln as (select ab.id, ab.d, lag(ab.d) over (partition by ab.id order by ab.d) p from ab),
  br as (select ln.id, ln.d, case when ln.p is not null and ln.d - ln.p <= 3
                 and not exists(select 1 from public.attendance a where a.employee_id = ln.id and a.day > ln.p and a.day < ln.d)
                 and not exists(select 1 from public.requests q where q.employee_id = ln.id and q.kind in ('leave','trip') and q.status = 'approved' and q.from_date < ln.d and q.to_date > ln.p) then 0 else 1 end b from ln),
  rn as (select br.id, br.d, sum(br.b) over (partition by br.id order by br.d) g from br),
  st as (select rn.id, rn.g, count(*)::int n, max(rn.d) l from rn group by 1, 2),
  ag as (select st.id, sum(st.n)::int tot, max(st.n) mx, max(st.l) l, (array_agg(st.n order by st.g desc))[1] cur from st group by 1)
  select en.id, en.cf, en.ct, ag.tot, ag.mx,
         case when p_as_of - ag.l <= 4 and not exists(select 1 from public.attendance a where a.employee_id = en.id and a.day > ag.l) then ag.cur else 0 end
    from ag join en on en.id = ag.id;
end $$;
revoke all on function public.absence_rows(uuid, date) from public, anon, authenticated;

create or replace function public.absence_report(p_company uuid, p_as_of date default null) returns jsonb
  language plpgsql stable security definer set search_path = public as $$
declare d date := coalesce(p_as_of, public.riyadh_today());
begin
  if not coalesce((public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_att') or public.fin_can(p_company, 'hr_disc')), false) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('from', r.cf, 'to', r.ct, 'total', r.tot, 'streak_max', r.mx, 'streak_now', r.now_streak, 'warned_total', w.wt, 'warned_streak', w.ws,
      'level', case when (r.tot > 30 and w.wt is not null) or (r.mx > 15 and w.ws is not null) then 'art80'
                    when r.tot > 30 or r.mx > 15 then 'art80_no_warning'
                    when (r.tot >= 20 and w.wt is null) or (r.mx >= 10 and w.ws is null) then 'warn_due'
                    when w.wt is not null or w.ws is not null then 'warned'
                    when r.tot >= 15 or r.mx >= 7 then 'watch' else 'ok' end,
      'emp', e.id, 'name', e.full_name, 'emp_no', e.emp_no, 'dept', dp.name) order by e.emp_no)
    from public.absence_rows(p_company, d) r join public.employees e on e.id = r.emp left join public.departments dp on dp.id = e.department_id
    left join lateral (select max(w.days) filter (where w.kind = 'total') wt, max(w.days) filter (where w.kind = 'streak') ws from public.absence_warnings w where w.employee_id = e.id and w.contract_year = r.cf) w on true
   where (p_company in (select public.unscoped_cos()) or coalesce((p_company, e.id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_), false))), '[]'::jsonb);
end $$;

-- Nitaqat's weeks (26 of them) built the year's rules again for every employee in every week: 8 s and the call was stopped. Now once a week.
create or replace function public.hr4_nit_on(p_company uuid, p_day date) returns table(saudi_w numeric, total numeric) language sql stable security definer set search_path = public as $$
  with c as materialized (select z.nit_rules, z.nit_other_sponsor, public.hr4_nit_rule(z.nit_rules, p_day) r from public.companies z where z.id = p_company),
  g as materialized (select e.is_saudi, e.nit_cat, e.basic + e.housing wage, count(*) n from public.employees e, c   -- people alike in what the weight looks at are weighed once
    where e.company_id = p_company and e.hire_date <= p_day and (e.end_date is null or e.end_date >= p_day)
      and (e.is_saudi or c.nit_other_sponsor or coalesce(e.sponsorship, '') not in ('other', 'ajeer', 'family')) group by 1, 2, 3)
  select coalesce(sum(public.hr4_nit_w(g.is_saudi, g.wage, g.nit_cat, c.r) * g.n), 0), coalesce(sum(public.hr4_nit_t(g.nit_cat, c.nit_rules) * g.n), 0) from g, c
$$;
do $$ declare d text; a text := 'public.hr4_nit_rule(c.nit_rules, public.riyadh_today())'; begin
  d := pg_get_functiondef('public.nit_now(uuid)'::regprocedure);
  if strpos(d, a) > 0 then execute replace(d, a, '(select public.hr4_nit_rule(z.nit_rules, public.riyadh_today()) from public.companies z where z.id = p_company)'); end if;
end $$;

-- The interactive report (7.5 s): late time read the attendance of every company's people; the days with attendance were counted from 319,207 rows instead of
-- asked for day by day; and the Nitaqat rules were built again for every employee.
do $$ declare d text; a text; b text; f text; begin
  d := pg_get_functiondef('public.report_cost(uuid,date,date)'::regprocedure);
  a := 'from public.attendance a join public.employees e on e.id = a.employee_id where a.company_id = p_company and a.day >= p_a';
  b := 'from public.attendance a join public.employees e on e.id = a.employee_id and e.company_id = p_company where a.company_id = p_company and a.day >= p_a';
  if strpos(d, b) = 0 then if strpos(d, a) = 0 then raise exception '0423: report_cost late time changed'; end if; execute replace(d, a, b); end if;
  d := pg_get_functiondef('public.report_fill(uuid,date)'::regprocedure);
  a := 'day from public.attendance where company_id = p_company and day > p_last - 90 and day <= p_last';
  b := 'g::date from generate_series(p_last - 89, p_last, interval ''1 day'') g where exists(select 1 from public.attendance z where z.company_id = p_company and z.day = g::date)';
  if strpos(d, b) = 0 then if strpos(d, a) = 0 then raise exception '0423: report_fill changed'; end if; execute replace(d, a, b); end if;
  foreach f in array array['owner_report', 'dash_metric', 'dash_metric_sys'] loop
    select pg_get_functiondef(p.oid) into strict d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = f;
    a := 'public.hr4_nit_rule(c.nit_rules, t)';
    if strpos(d, a) > 0 then execute replace(d, a, '(select public.hr4_nit_rule(z.nit_rules, t) from public.companies z where z.id = p_company)'); end if;
  end loop;
end $$;
-- Long reports may take longer than the 8 seconds of an ordinary call: PostgREST reads a function's own statement_timeout (docs.postgrest.org, «Function Settings»).
do $$ declare r record; begin
  for r in select p.oid::regprocedure s from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.proname in
    ('my_report', 'absence_report', 'att_sheet', 'att_month_report', 'att_suspects', 'hr_dashboard', 'leave_provision_preview', 'eos_provision_preview', 'eos_liability', 'payroll_gaps', 'payroll_variance', 'payroll_twice',
     'nitaqat_series', 'emp_cost_report', 'pay_budget_report', 'company_analytics', 'safety_calc', 'year_review', 'leave_balances_at', 'scm_dashboard') loop
    execute format('alter function %s set statement_timeout = ''30s''', r.s);
  end loop;
end $$;
