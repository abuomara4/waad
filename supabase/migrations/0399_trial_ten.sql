-- 0399: what the trial of ten companies found.
-- 1) Branches compared: the returns were with VAT beside a net without it, so the two could not be read together, and a branch with returns but no
-- invoice in the period was left out. «returns_net» and «net_after» are without VAT, like «net»; «returns» stays with VAT, like «total».
create or replace function public.branch_sales_compare(p_company uuid, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare sc uuid[] := public.branch_scope(p_company);
begin
  if not (public.has_role(p_company, array['owner','admin','finance']) or public.fin_can(p_company, 'dash')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_to < p_from or p_to - p_from > 400 then raise exception 'المدة حتى 400 يوم'; end if;
  return jsonb_build_object('branches', coalesce((
      with z as (select i.branch_id b, count(*) n, sum(i.subtotal + i.adv_net) net, sum(i.total + i.adv_net + i.adv_vat) tot, count(*) filter (where i.pos_shift_id is not null) pos from public.sales_invoices i
                  where i.company_id = p_company and i.status = 'posted' and not i.is_opening and not i.no_rev and i.date between p_from and p_to and (sc is null or i.branch_id = any(sc)) group by 1),
           r as (select i.branch_id b, sum(public.cn_rev(n.id, n.doc_id, n.total, true)) v, sum(public.cn_rev(n.id, n.doc_id, n.subtotal)) nv from public.credit_notes n join public.sales_invoices i on i.id = n.doc_id
                  where n.company_id = p_company and n.kind = 'sales' and n.date between p_from and p_to and (sc is null or i.branch_id = any(sc)) group by 1),
           k as (select b from z union select b from r where v <> 0)
      select jsonb_agg(jsonb_build_object('branch_id', k.b, 'name', coalesce(br.name, 'بلا فرع'), 'name_en', br.name_en, 'n', coalesce(z.n, 0), 'net', coalesce(z.net, 0), 'total', coalesce(z.tot, 0),
               'avg', case when z.n > 0 then round(z.tot / z.n, 2) end, 'pos', coalesce(z.pos, 0), 'returns', coalesce(r.v, 0), 'returns_net', coalesce(r.nv, 0), 'net_after', coalesce(z.net, 0) - coalesce(r.nv, 0)) order by coalesce(z.tot, 0) desc)
        from k left join z on z.b is not distinct from k.b left join r on r.b is not distinct from k.b left join public.branches br on br.id = k.b), '[]'),
    'hours', coalesce((select jsonb_agg(jsonb_build_object('branch_id', h.b, 'dow', h.dow, 'hour', h.hr, 'n', h.n, 'total', h.t)) from (
        select i.branch_id b, extract(dow from i.created_at at time zone 'Asia/Riyadh')::int dow, extract(hour from i.created_at at time zone 'Asia/Riyadh')::int hr, count(*) n, sum(i.total + i.adv_net + i.adv_vat) t
          from public.sales_invoices i where i.company_id = p_company and i.status = 'posted' and not i.is_opening and not i.no_rev and i.date between p_from and p_to and (sc is null or i.branch_id = any(sc)) group by 1, 2, 3) h), '[]'));
end $$;
revoke all on function public.branch_sales_compare(uuid, date, date) from public, anon;
grant execute on function public.branch_sales_compare(uuid, date, date) to authenticated;
-- 2) Screens that came near or over the 8 s limit in the company of 802 people (leaves carried over, the leave forecast, the retroactive pay scan, flexible
-- week, punches from a device). The figures are the same: only what was asked again for every person is now asked once.
create or replace function pg_temp.p99(p_fn text, p_old text, p_new text, p_n int default 1) returns void language plpgsql as $$
declare d text; o oid;
begin
  select oid into strict o from pg_proc where pronamespace = 'public'::regnamespace and proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_new in d) > 0 then return; end if;                              -- applied before
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> p_n then raise exception '0399: % does not hold % times: %', p_fn, p_n, left(p_old, 140); end if;
  execute replace(d, p_old, p_new);
end $$;
-- the years of a leave balance: with no opening balance, earlier service or company policy the accrued days are the law's alone (Art. 109)
select pg_temp.p99('leave_year_buckets', 'cum numeric := 0; tk numeric;', 'cum numeric := 0; tk numeric; plain boolean;');
select pg_temp.p99('leave_year_buckets', 'select x.taken into tk from public.annual_leave_raw(e, p_as_of) x;', 'plain := e.leave_open_date is null and e.service_from is null and (public.emp_leave_policy(e)).id is null;
  select x.taken into tk from public.annual_leave_raw(e, p_as_of) x;');
select pg_temp.p99('leave_year_buckets', 'a1 := case when e.leave_open_date', 'a1 := case when plain then public.annual_leave_accrued(e.hire_date, least(t, p_as_of), cal) when e.leave_open_date');
-- the forecast: who may read it was settled at the top, not again for every person
select pg_temp.p99('pr_leave_build', 'round(coalesce(b.balance, 0), 1), round(coalesce(b2.balance, 0), 1)', 'round(coalesce(round(b.accrued - b.taken, 2), 0), 1), round(coalesce(round(b2.accrued - b2.taken, 2), 0), 1)');
select pg_temp.p99('pr_leave_build', 'public.annual_leave_balance(e.id, d) b', 'public.annual_leave_raw(e, d) b');
select pg_temp.p99('pr_leave_build', 'public.annual_leave_balance(e.id, ye) b2', 'public.annual_leave_raw(e, ye) b2');
select pg_temp.p99('att_import_punches', 'and public.emp_branch_ok(p_company, e.id)', 'and (p_company IN (SELECT public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id))', 2);
-- the retroactive pay scan, one month at a time: the screen asks for the months one after another, so a big company never meets the limit
drop function if exists public.retro_scan(uuid, int, boolean);
create or replace function public.retro_scan(p_company uuid, p_months int default 12, p_all boolean default false, p_on date default null) returns int language plpgsql security definer set search_path = public as $$
declare x record; d record; n int := 0; prev record; amt numeric; since date;
begin
  perform public.fp_need(p_company, array['pay']);   -- 0358
  if not coalesce(public.pay_prep_ok(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  since := (date_trunc('month', public.riyadh_today()) - make_interval(months => greatest(1, least(coalesce(p_months, 12), 36))))::date;
  delete from public.pay_retro_items i where i.company_id = p_company and i.status = 'pending' and (p_on is null or make_date(i.year, i.month, 1) = date_trunc('month', p_on)::date or make_date(i.year, i.month, 1) < since) and (p_company IN (SELECT public.unscoped_cos()) OR coalesce((p_company, i.employee_id) IN (SELECT s_.company_id, s_.employee_id FROM public.scoped_emps() s_), false));
  for x in select l.run_id, l.employee_id, r.year, r.month from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id
            where r.company_id = p_company and r.status <> 'draft' and make_date(r.year, r.month, 1) >= since and (p_on is null or make_date(r.year, r.month, 1) = date_trunc('month', p_on)::date)
              and (p_company IN (SELECT public.unscoped_cos()) OR coalesce((p_company, l.employee_id) IN (SELECT s_.company_id, s_.employee_id FROM public.scoped_emps() s_), false))
              and (coalesce(p_all, false)
                   or exists(select 1 from public.salary_history h where h.employee_id = l.employee_id and h.created_at > r.approved_at
                               and h.effective_on <= (make_date(r.year, r.month, 1) + interval '1 month - 1 day')::date)
                   or exists(select 1 from public.employee_allowances a where a.employee_id = l.employee_id and a.created_at > r.approved_at
                               and a.start_on <= (make_date(r.year, r.month, 1) + interval '1 month - 1 day')::date))
            order by r.year, r.month loop
    select * into d from public.retro_line_delta(x.run_id, x.employee_id);
    select coalesce(sum(i.d_basic), 0) b, coalesce(sum(i.d_housing), 0) h, coalesce(sum(i.d_other), 0) o, coalesce(sum(i.d_overtime), 0) t,
           coalesce(sum(i.gosi), 0) g, coalesce(sum(i.gosi_er), 0) gr
      into prev from public.pay_retro_items i where i.source_run = x.run_id and i.employee_id = x.employee_id and i.status = 'approved';
    amt := (d.d_basic - prev.b) + (d.d_housing - prev.h) + (d.d_other - prev.o) + (d.d_overtime - prev.t);
    if abs(amt) >= 0.05 then
      insert into public.pay_retro_items(company_id, employee_id, source_run, year, month, d_basic, d_housing, d_other, d_overtime, amount, gosi, gosi_er)
      values (p_company, x.employee_id, x.run_id, x.year, x.month, d.d_basic - prev.b, d.d_housing - prev.h, d.d_other - prev.o, d.d_overtime - prev.t,
              round(amt, 2), greatest(0, d.gosi - prev.g), greatest(0, d.gosi_er - prev.gr));
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;
revoke all on function public.retro_scan(uuid, int, boolean, date) from public, anon;
grant execute on function public.retro_scan(uuid, int, boolean, date) to authenticated;
create or replace function public.flex_week(p_company uuid, p_week_start date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_all boolean; v_me uuid := public.my_employee(p_company);
begin
  if not coalesce((public.has_role(p_company, array['owner','admin','hr','manager']) or public.fin_can(p_company, 'hr_att')), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  v_all := coalesce(public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_att'), false);
  return coalesce((select jsonb_agg(z order by z->>'emp_no') from (
    select jsonb_build_object('emp', e.id, 'name', e.full_name, 'emp_no', e.emp_no, 'shift', s.name, 'std', s.std,
             'worked', coalesce((select sum(a.worked_min) from public.attendance a where a.employee_id = e.id and a.day between p_week_start and p_week_start + 6), 0),
             'required', coalesce(s.req_min, public.span_min(s.start_time, s.end_time) - s.break_min) *
                         (select count(*) from generate_series(p_week_start, p_week_start + 6, interval '1 day') g where public.is_workday(e.id, g::date)
                            and not public.hol_emp(e.id, g::date)
                            and not exists(select 1 from public.requests q where q.employee_id = e.id and q.kind in ('leave','trip') and q.status = 'approved' and g::date between q.from_date and q.to_date)),
             'days', (select count(*) from public.attendance a where a.employee_id = e.id and a.day between p_week_start and p_week_start + 6)) z
      from public.employees e cross join lateral (select * from public.employee_shift_on(e.id, p_week_start)) s
     where e.company_id = p_company and (e.end_date is null or e.end_date >= p_week_start) and e.hire_date <= p_week_start + 6
       and (s.flex or s.std = 'w') and (p_company IN (SELECT public.unscoped_cos()) OR coalesce((p_company, e.id) IN (SELECT s_.company_id, s_.employee_id FROM public.scoped_emps() s_), false))
       and (v_all or e.manager_id = v_me)) q), '[]'::jsonb);
end $$;
revoke all on function public.flex_week(uuid, date) from public, anon;
grant execute on function public.flex_week(uuid, date) to authenticated;
notify pgrst, 'reload schema';
-- 3) The first call of the app (app_start) asks my_team, which asked «who am I» again for every employee: over 2 s, and 8 s on a busy day, for the owner of
-- 802 people. Asked once now.
select pg_temp.p99('my_team', 'public.my_employee(p_company)', '(select public.my_employee(p_company))', 2);
select pg_temp.p99('my_team', 'and public.is_member(p_company)', 'and (select public.is_member(p_company))');
-- 4) Leaves carried over: one answer built at once instead of a list copied again for every person
create or replace function public.leave_carry_report(p_company uuid, p_as_of date default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d date := coalesce(p_as_of, public.riyadh_today());
begin
  if not coalesce((public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_emp')), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('emp', z.id, 'name', z.full_name, 'emp_no', z.emp_no, 'years', z.s,
               'plan', (select jsonb_agg(jsonb_build_object('from', p.from_date, 'to', p.to_date, 'status', p.status) order by p.from_date) from public.leave_plans p
                         where p.employee_id = z.id and p.status <> 'cancelled' and p.to_date >= d)) order by z.emp_no)
      from (select x.id, x.full_name, x.emp_no, public.leave_carry_status(x.id, d) s from public.employees x
             where x.company_id = p_company and x.hire_date <= d - 365 and (x.end_date is null or x.end_date >= d)
               and (p_company IN (SELECT public.unscoped_cos()) OR coalesce((p_company, x.id) IN (SELECT s_.company_id, s_.employee_id FROM public.scoped_emps() s_), false)) offset 0) z
     where jsonb_array_length(z.s) > 0), '[]'::jsonb);
end $$;
-- 5) Conflicting duties: only who holds some permission is asked about the eight pairs, not every plain employee
select pg_temp.p99('sod_conflicts', 'from public.members m left join auth.users u on u.id = m.user_id left join public.employees e on e.id = m.employee_id',
 'from (select k.* from public.members k where k.company_id = p_company and (k.role in (''hr'', ''finance'') or cardinality(coalesce(k.extra_roles, ''{}'')) > 0 or exists(select 1 from public.member_perms x where x.company_id = p_company and x.user_id = k.user_id)
        or exists(select 1 from public.finance_permissions f where f.company_id = p_company and f.role = k.role)) offset 0) m left join auth.users u on u.id = m.user_id left join public.employees e on e.id = m.employee_id');
-- 6) Stock turnover: the moves are added up once for all items, not read again six times for every item
select pg_temp.p99('stock_turnover', $o$           (select -sum(m.value) from mv m where m.item_id = i.id and m.date >= p_from and (m.source in ('sale','return') or (m.source = 'production' and m.qty < 0))) used,
           (select -sum(m.qty) from mv m where m.item_id = i.id and m.date >= p_from and (m.source in ('sale','return') or (m.source = 'production' and m.qty < 0))) uq,
           (select sum(m.value * (select count(*) from unnest(pts) d where d >= m.date)) / cardinality(pts) from mv m where m.item_id = i.id) av,
           (select sum(m.qty) from mv m where m.item_id = i.id) oh, (select sum(m.value) from mv m where m.item_id = i.id) ov
           from public.items i where i.company_id = p_company and i.type = 'stock' and exists(select 1 from mv m where m.item_id = i.id))$o$, $n$           g.used, g.uq, g.av, g.oh, g.ov
           from public.items i join (select m.item_id, -sum(m.value) filter (where m.date >= p_from and (m.source in ('sale','return') or (m.source = 'production' and m.qty < 0))) used,
                  -sum(m.qty) filter (where m.date >= p_from and (m.source in ('sale','return') or (m.source = 'production' and m.qty < 0))) uq,
                  sum(m.value * (select count(*) from unnest(pts) d where d >= m.date)) / cardinality(pts) av, sum(m.qty) oh, sum(m.value) ov from mv m group by m.item_id) g on g.item_id = i.id
           where i.company_id = p_company and i.type = 'stock')$n$);
