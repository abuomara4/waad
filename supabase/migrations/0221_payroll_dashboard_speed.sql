-- 0221: payroll preparation and the HR dashboard at 5,000 employees (load test 2026-12-09), same results, less work.
-- payroll_prepare: every line and advance instalment is inserted in one statement each, the table's statistics refreshed, then each
--   line calculated (the old loop inserted and searched a growing table row by row: first preparation 24 s → 9.7 s).
-- hr_dashboard: the caller's role is checked once at the top, so the lists no longer call per-employee functions that re-check it:
--   leave balances read annual_leave_raw directly, overtime and comp-time hours are summed for everyone in one query each
--   (5.5 s → 0.6 s; identical output, compared by hash on the load-test company and by tests).
CREATE OR REPLACE FUNCTION public.payroll_prepare(p_company uuid, p_year integer, p_month integer, p_pay_date date DEFAULT NULL::date)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare rid uuid; ms date := make_date(p_year, p_month, 1); me date := (make_date(p_year, p_month, 1) + interval '1 month - 1 day')::date; e record; ps date; pe date;
begin
  if not (public.has_role(p_company, array['hr','admin','owner']) or public.fin_can(p_company, 'hr_pay_prep')) then
    raise exception 'غير مصرح: إعداد المسير للموارد البشرية أو لمن فوّضه مديرها' using errcode = '42501'; end if;
  select id into rid from public.payroll_runs where company_id = p_company and year = p_year and month = p_month;
  if rid is null then
    insert into public.payroll_runs(company_id, year, month, pay_date) values (p_company, p_year, p_month, p_pay_date) returning id into rid;
  elsif (select status from public.payroll_runs where id = rid) <> 'draft' then
    raise exception 'المسير معتمد ولا يمكن تعديله';
  end if;
  select x.ps, least(x.pe, me) into ps, pe from public.payroll_period(p_company, p_year, p_month) x;
  update public.payroll_runs set att_from = ps, att_to = pe where id = rid;   -- shown on the draft; recomputed on every preparation
  delete from public.payroll_lines pl where pl.run_id = rid and not exists(
    select 1 from public.employees x where x.id = pl.employee_id and x.hire_date <= pe and (x.end_date is null or x.end_date >= ms) and x.pay_basis = 'monthly');
  -- every line and every advance instalment first, in one statement each (5,000 employees: a growing table searched row by row
  -- before its statistics existed made the first preparation more than twice as slow), then each line is calculated
  insert into public.payroll_lines(run_id, employee_id, basic, housing, transport, gross, net)
  select rid, x.id, 0, 0, 0, 0, 0 from public.employees x
   where x.company_id = p_company and x.hire_date <= pe and (x.end_date is null or x.end_date >= ms) and x.pay_basis = 'monthly'
  on conflict do nothing;
  insert into public.advance_deductions(run_id, request_id, amount)
  select rid, q.id, least(public.advance_remaining(q.id), round(q.amount / greatest(coalesce((q.payload->>'inst')::int,1),1), 2))
    from public.requests q join public.employees x on x.id = q.employee_id
   where x.company_id = p_company and x.hire_date <= pe and (x.end_date is null or x.end_date >= ms) and x.pay_basis = 'monthly'
     and q.kind = 'advance' and q.status = 'approved' and public.advance_remaining(q.id) > 0
     and not exists(select 1 from public.advance_deductions d where d.run_id = rid and d.request_id = q.id)
  on conflict do nothing;
  analyze public.payroll_lines;
  for e in select id from public.employees where company_id = p_company and hire_date <= pe and (end_date is null or end_date >= ms) and pay_basis = 'monthly' loop
    perform public.payroll_line_recalc(rid, e.id);
  end loop;
  update public.payroll_runs set prepared_by = (select auth.uid()), prepared_at = now(), prepared_name = public.signer_name(p_company) where id = rid;
  return rid;
end $function$;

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
           'present', count(*) filter (where s.status in ('present','late','open','nocheckout')), 'late', count(*) filter (where s.status = 'late'),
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
notify pgrst, 'reload schema';
