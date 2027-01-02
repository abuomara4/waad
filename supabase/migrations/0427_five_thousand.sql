-- 0427: the six reports that took more than three seconds in a company of 5,000 people with a full year (2 January 2027). Each gives the same
-- answer as before (compared line by line in ten companies); only the way to it changed: one look at a table instead of one for each employee.

-- the shift of every employee of a company: the same choice as employee_shift() (his own, his department's, the default), in one look
create or replace function public.co_shifts(p_company uuid) returns table(emp uuid, sid uuid, wd int[]) language sql stable security definer set search_path = public as $$
  select e.id, s.id, s.work_days from public.employees e left join public.departments d on d.id = e.department_id
    left join lateral (select x.id, x.work_days from public.shifts x where x.company_id = e.company_id and (x.id = e.shift_id or x.id = d.shift_id or x.is_default)
                        order by coalesce(x.id = e.shift_id, false) desc, coalesce(x.id = d.shift_id, false) desc limit 1) s on true
   where e.company_id = p_company $$;
revoke all on function public.co_shifts(uuid) from public, anon, authenticated;

-- att_month() of every employee of a company at once
create or replace function public.att_month_rows(p_company uuid, p_ms date, p_me date)
 returns table(emp uuid, absent_days int, late_min int, ot_min int, present bigint, noout bigint, early bigint, worked bigint)
 language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare c public.companies; td date := public.riyadh_today();
begin
  select * into c from public.companies x where x.id = p_company;
  return query
  with ww as materialized (select wl.employee_id e, coalesce(wl.pay_from, w.week_start) f, coalesce(wl.pay_to, w.week_end) t from public.wage_weeks w join public.wage_week_lines wl on wl.week_id = w.id
         where w.company_id = p_company and w.status <> 'draft' and wl.gross > 0 and coalesce(wl.pay_from, w.week_start) <= p_me and coalesce(wl.pay_to, w.week_end) >= p_ms),
  em as materialized (select x.id, x.branch_id, greatest(p_ms, x.hire_date, coalesce(c.att_start, p_me + 1)) f, least(p_me, coalesce(x.end_date, p_me), td - 1) t, sh.sid, sh.wd
         from public.employees x left join public.co_shifts(p_company) sh on sh.emp = x.id where x.company_id = p_company and c.att_enabled and not x.att_exempt),
  ds as materialized (select (p_ms + k)::date d, extract(dow from p_ms + k)::int w from generate_series(0, p_me - p_ms) k),
  cd as materialized (select em.id, em.branch_id, ds.d from ds join em on ds.d between em.f and em.t
         left join public.shift_roster r on r.company_id = p_company and r.day between p_ms and p_me and r.employee_id = em.id and r.day = ds.d
        where case when r.employee_id is not null then not r.off and r.shift_id is not null else em.sid is not null and ds.w = any(em.wd) end),
  nt as materialized (select cd.* from cd left join public.attendance a on a.company_id = p_company and a.day between p_ms and p_me and a.employee_id = cd.id and a.day = cd.d where a.id is null),
  ab as (select nt.id, count(*)::int n from nt
          where not exists(select 1 from public.holidays h where h.company_id = p_company and h.day = nt.d and (h.branch_ids is null or nt.branch_id = any(h.branch_ids)))
            and not exists(select 1 from ww where ww.e = nt.id and nt.d between ww.f and ww.t)
            and not exists(select 1 from public.requests q where q.employee_id = nt.id and q.kind in ('leave','trip') and q.status = 'approved' and nt.d between q.from_date and q.to_date)
          group by 1),
  tt as (select a.employee_id e, coalesce(sum(a.late_min) filter (where not z.pw), 0)::int lm, coalesce(sum(a.ot_min) filter (where not z.pw), 0)::int om, count(*) filter (where a.check_in is not null) pr,
                count(*) filter (where a.check_out is null and a.day < td) nt, sum(coalesce(a.early_min, 0)) er, sum(coalesce(a.worked_min, 0)) wk
           from public.attendance a cross join lateral (select exists(select 1 from ww where ww.e = a.employee_id and a.day between ww.f and ww.t) pw) z
          where a.company_id = p_company and a.day between p_ms and p_me group by 1)
  select x.id, coalesce(ab.n, 0), coalesce(tt.lm, 0), coalesce(tt.om, 0), coalesce(tt.pr, 0), coalesce(tt.nt, 0), coalesce(tt.er, 0)::bigint, coalesce(tt.wk, 0)::bigint
    from public.employees x left join ab on ab.id = x.id left join tt on tt.e = x.id where x.company_id = p_company;
end $$;
revoke all on function public.att_month_rows(uuid, date, date) from public, anon, authenticated;

create or replace function public.leave_provision_preview(p_company uuid, p_as_of date) returns jsonb
 language plpgsql stable security definer set search_path = public set statement_timeout = '30s' as $$
declare rows jsonb; tot numeric; booked numeric; sc uuid[];
begin
  perform public.fp_need(p_company, array['pay']);   -- 0358
  if not (public.has_role(p_company, array['owner','admin','finance']) or public.fin_can(p_company, 'je')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  sc := public.jl_scope(p_company);
  -- annual_leave_unused() of everyone: the leave taken is read once for the company
  select coalesce(jsonb_agg(jsonb_build_object('emp', x.id, 'name', x.full_name, 'days', x.days, 'daily', x.daily, 'amount', round(x.days * x.daily, 2)) order by x.full_name, x.id), '[]'), coalesce(sum(round(x.days * x.daily, 2)), 0)
    into rows, tot
    from (with tk as materialized (select q.employee_id e, sum(case when q.to_date <= p_as_of then q.days else round(q.days * (p_as_of - q.from_date + 1)::numeric / greatest(q.to_date - q.from_date + 1, 1), 2) end) d
                 from public.requests q join public.employees z on z.id = q.employee_id and z.company_id = p_company
                where q.kind = 'leave' and q.sub = 'annual' and q.status = 'approved' and q.from_date <= p_as_of and (z.leave_open_date is null or q.from_date > z.leave_open_date) group by 1)
          select e.id, e.full_name, greatest(coalesce(round(r.accrued - coalesce(tk.d, 0), 2), 0), 0) days, round((e.basic + e.housing + e.transport) / 30, 2) daily   -- 0261
            from public.employees e cross join lateral public.annual_leave_raw(e, p_as_of) r left join tk on tk.e = e.id where e.company_id = p_company and e.hire_date <= p_as_of and (e.end_date is null or e.end_date >= p_as_of)
             and (sc is null or coalesce(e.branch_id = any(sc), false)) offset 0) x;
  select coalesce(sum(l.debit - l.credit), 0) into booked from public.jl_rows(p_company) l join public.journal_entries j on j.id = l.entry_id
   where l.account_code = '2510' and j.date <= p_as_of;
  return jsonb_build_object('rows', rows, 'total', tot, 'booked', -booked, 'adjust', tot + booked);
end $$;

do $$
declare d text; f text; x text[];
begin
  foreach x slice 1 in array array[
    -- the service of a person is worked out once, and the unpaid leave only for who has one
    ['public.eos_liability(uuid,date,jsonb)', $q$    from (select e.id, e.full_name, e.emp_no, e.hire_date, e.birth_date, d.name dept, public.gross_wage(e) w,
                 public.service_years(coalesce(e.service_from, e.hire_date), p_as_of - public.unpaid_leave_excluded(e.id, p_as_of), cal) y,
                 case when public.service_years(coalesce(e.service_from, e.hire_date), p_as_of - public.unpaid_leave_excluded(e.id, p_as_of), cal) <= 5
                      then public.gross_wage(e) / 2 * public.service_years(coalesce(e.service_from, e.hire_date), p_as_of - public.unpaid_leave_excluded(e.id, p_as_of), cal)
                      else public.gross_wage(e) / 2 * 5 + public.gross_wage(e) * (public.service_years(coalesce(e.service_from, e.hire_date), p_as_of - public.unpaid_leave_excluded(e.id, p_as_of), cal) - 5) end fa
            from public.employees e left join public.departments d on d.id = e.department_id$q$,
     $q$    from (select z.*, case when z.y <= 5 then z.w / 2 * z.y else z.w / 2 * 5 + z.w * (z.y - 5) end fa from (
          select e.id, e.full_name, e.emp_no, e.hire_date, e.birth_date, d.name dept, public.gross_wage(e) w,
                 public.service_years(coalesce(e.service_from, e.hire_date), p_as_of - case when e.id in (select q.employee_id from public.requests q where q.company_id = p_company and q.kind = 'leave' and q.sub = 'unpaid' and q.status = 'approved' and q.from_date <= p_as_of)
                                                                                            then public.unpaid_leave_excluded(e.id, p_as_of) else 0 end, cal) y
            from public.employees e left join public.departments d on d.id = e.department_id$q$],
    ['public.eos_liability(uuid,date,jsonb)', 'and (sc is null or coalesce(e.branch_id = any(sc), false))) x;', 'and (sc is null or coalesce(e.branch_id = any(sc), false)) offset 0) z offset 0) x;'],
    -- each year of a plain record is a sum, not a query
    ['public.leave_year_buckets(uuid,date)', $q$    a1 := case when plain then public.annual_leave_accrued(e.hire_date, least(t, p_as_of), cal) when e.leave_open_date is not null and least(t, p_as_of) < e.leave_open_date then 0
               else (select x.accrued from public.annual_leave_raw(e, least(t, p_as_of)) x) end;$q$,
     $q$    if od is not null and least(t, p_as_of) < od then a1 := 0;
    elsif plain then a1 := public.annual_leave_accrued(h, least(t, p_as_of), cal); if od is not null then a1 := oq + greatest(0, a1 - ao); end if;
    else select x.accrued into a1 from public.annual_leave_raw(e, least(t, p_as_of)) x; end if;$q$],
    ['public.leave_year_buckets(uuid,date)', 'plain boolean;', 'plain boolean; h date; od date; oq numeric; ao numeric;'],
    ['public.leave_year_buckets(uuid,date)', '  plain := e.leave_open_date is null and e.service_from is null', $q$  h := e.hire_date; od := e.leave_open_date; oq := e.leave_open_days; if od is not null then ao := public.annual_leave_accrued(h, od, cal); end if;
  plain := e.service_from is null$q$],
    ['public.leave_year_buckets(uuid,date)', 'select x.taken into tk from public.annual_leave_raw(e, p_as_of) x;',
     $q$select coalesce(sum(r.days), 0) into tk from public.requests r where r.employee_id = p_emp and r.kind = 'leave' and r.sub = 'annual' and r.status in ('pending','approved') and (od is null or r.from_date > od);$q$],
    ['public.leave_year_buckets(uuid,date)', 'f := public.cal_add_years(e.hire_date, k, cal);', 'f := case when k = 0 then h else t + 1 end;'],
    ['public.leave_year_buckets(uuid,date)', 't := public.cal_add_years(e.hire_date, k + 1, cal) - 1;', 't := public.cal_add_years(h, k + 1, cal) - 1;'],
    -- the month's figures of all employees in one look
    ['public.att_month_report(uuid,date)', $q$    left join lateral (select count(*) filter (where x.check_in is not null) present, count(*) filter (where x.check_out is null and x.day < td) noout,
                              sum(coalesce(x.early_min, 0)) early, sum(coalesce(x.worked_min, 0)) worked
                         from public.attendance x where x.employee_id = e.id and x.day between ms and me) a on true$q$, $q$    left join public.att_month_rows(p_company, ms, me) m on m.emp = e.id$q$],
    ['public.att_month_report(uuid,date)', $q$    left join lateral (select * from public.att_month(e.id, ms, me)) m on true
$q$, ''],
    ['public.att_month_report(uuid,date)', 'coalesce(a.present, 0)', 'coalesce(m.present, 0)'], ['public.att_month_report(uuid,date)', 'coalesce(a.noout, 0)', 'coalesce(m.noout, 0)'],
    ['public.att_month_report(uuid,date)', 'coalesce(a.early, 0)', 'coalesce(m.early, 0)'], ['public.att_month_report(uuid,date)', 'coalesce(a.worked, 0)', 'coalesce(m.worked, 0)'],
    -- who has a line in a month is known once; the wage of a month is worked out only for who has none
    ['public.payroll_twice(uuid,integer,integer,integer)', '  out_ as (
', $q$  had as materialized (select distinct x.employee_id e, make_date(y_.year, y_.month, 1) ms from public.payroll_lines x join public.payroll_runs y_ on y_.id = x.run_id where x.employee_id in (select z.id from public.employees z where z.company_id = p_company)),
  sk as materialized (select tk.e, tk.day from tk where tk.kn = 'sick' and tk.p > 0 group by 1, 2 having count(distinct tk.run_id) > 1),
  out_ as (
$q$],
    ['public.payroll_twice(uuid,integer,integer,integer)', $q$exists(select 1 from tk o where o.e = x.e and o.kn = 'sick' and o.day = x.day and o.run_id <> x.run_id and o.p > 0)$q$, '(x.e, x.day) in (select sk.e, sk.day from sk)'],
    ['public.payroll_twice(uuid,integer,integer,integer)', $q$not exists(select 1 from public.payroll_lines a join public.payroll_runs ar on ar.id = a.run_id where a.employee_id = b.employee_id and make_date(ar.year, ar.month, 1) = (b.ms - interval '1 month')::date)$q$,
     $q$not exists(select 1 from had where had.e = b.employee_id and had.ms = (b.ms - interval '1 month')::date)$q$],
    ['public.payroll_twice(uuid,integer,integer,integer)', $q$from r join public.employees e on e.company_id = p_company and e.pay_basis = 'monthly'$q$, $q$from (select r.y, r.m, r.ms, e.id from r join public.employees e on e.company_id = p_company and e.pay_basis = 'monthly'$q$],
    ['public.payroll_twice(uuid,integer,integer,integer)', $q$ and (e.end_date is null or e.end_date >= r.ms) cross join lateral public.wage_month(e.id, r.ms, (r.ms + interval '1 month - 1 day')::date) k
       where (p_parts <= 1 or abs(hashtext(e.id::text)::bigint) % p_parts = p_part) and k.days > 0 and not exists(select 1 from public.payroll_lines x join public.payroll_runs y_ on y_.id = x.run_id where x.employee_id = e.id and y_.year = r.y and y_.month = r.m) and not public.fs_covers(e.id, r.ms)
         and (p_company in (select public.unscoped_cos()) or (p_company, e.id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_))$q$,
     $q$ and (e.end_date is null or e.end_date >= r.ms)
       where (p_parts <= 1 or abs(hashtext(e.id::text)::bigint) % p_parts = p_part) and not exists(select 1 from had where had.e = e.id and had.ms = r.ms)
         and (p_company in (select public.unscoped_cos()) or (p_company, e.id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_)) offset 0) q_ cross join lateral public.wage_month(q_.id, q_.ms, (q_.ms + interval '1 month - 1 day')::date) k
       where k.days > 0 and not public.fs_covers(q_.id, q_.ms)$q$],
    ['public.payroll_twice(uuid,integer,integer,integer)', $q$select e.id, r.y, r.m, 'missed', k.days, k.basic + k.housing + k.transport + k.allowances from (select$q$, $q$select q_.id, q_.y, q_.m, 'missed', k.days, k.basic + k.housing + k.transport + k.allowances from (select$q$],
    -- only the days between two attended days are looked at, instead of every day of the year for every employee; the shifts in one look
    ['public.absence_rows(uuid,date)', 'left join lateral public.employee_shift(x.id) sh on true', 'left join public.co_shifts(p_company) sh on sh.emp = x.id'],
    ['public.absence_rows(uuid,date)', 'sh.id sid, sh.work_days wd', 'sh.sid, sh.wd'],
    ['public.absence_rows(uuid,date)', $q$    select en.id, en.branch_id, g::date d from en
      cross join lateral generate_series(greatest(en.cf, en.hire_date, c.att_start), least(en.ct, p_as_of, coalesce(en.end_date, p_as_of), public.riyadh_today() - 1), interval '1 day') g
      left join public.shift_roster r on r.company_id = p_company and r.day >= lo and r.employee_id = en.id and r.day = g::date
     where c.att_enabled and c.att_start is not null and not en.att_exempt
       and case when r.employee_id is not null then not r.off and r.shift_id is not null else en.sid is not null and extract(dow from g::date)::int = any(en.wd) end),
  nt as materialized (
    select cd.* from cd left join public.attendance a on a.company_id = p_company and a.day >= lo and a.day <= p_as_of and a.employee_id = cd.id and a.day = cd.d where a.id is null),$q$,
     $q$    select z.* from (select en.*, greatest(en.cf, en.hire_date, c.att_start) f0, least(en.ct, p_as_of, coalesce(en.end_date, p_as_of), public.riyadh_today() - 1) t0 from en
      where c.att_enabled and c.att_start is not null and not en.att_exempt) z where z.f0 <= z.t0),
  gp as materialized (
    select cd.id, g_.a, g_.b from cd cross join lateral (
      select coalesce(lag(y.day) over (order by y.day) + 1, cd.f0) a, y.day - 1 b from (select a.day from public.attendance a where a.employee_id = cd.id and a.day between cd.f0 and cd.t0 union all select cd.t0 + 1) y) g_ where g_.a <= g_.b),
  nt as materialized (
    select cd.id, cd.branch_id, k.d from gp join cd on cd.id = gp.id cross join lateral (select gp.a + n d from generate_series(0, gp.b - gp.a) n) k
      left join public.shift_roster r on r.company_id = p_company and r.day >= lo and r.employee_id = cd.id and r.day = k.d
     where case when r.employee_id is not null then not r.off and r.shift_id is not null else cd.sid is not null and extract(dow from k.d)::int = any(cd.wd) end),$q$]] loop
    -- the changes of one function are put in together
    if x[1] is distinct from f then if f is not null then execute d; end if; f := x[1]; d := pg_get_functiondef(f::regprocedure); end if;
    if strpos(d, x[2]) = 0 then raise exception '0427: % · %', f, left(x[2], 80); end if;
    d := replace(d, x[2], x[3]);
  end loop;
  execute d;
end $$;
notify pgrst, 'reload schema';
