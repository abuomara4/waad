-- 0170 periodic management reports (owner's request): weekly, monthly, quarterly, half-yearly, yearly and any period on request,
-- each against the previous period and, from a month up, the same period last year. Read only by the notify job (service role).

-- report filters (interactive report): a branch for sales / purchases / money, a department for HR — GUCs set by my_report only
create or replace function public.rb_ok(p_branch uuid) returns boolean language sql stable set search_path = public as $$
  select coalesce(nullif(current_setting('waad.rb', true), ''), '') = '' or p_branch = nullif(current_setting('waad.rb', true), '')::uuid $$;
create or replace function public.rd_ok(p_emp uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(nullif(current_setting('waad.rd', true), ''), '') = '' or exists(select 1 from public.employees e where e.id = p_emp and e.department_id = nullif(current_setting('waad.rd', true), '')::uuid) $$;
revoke all on function public.rb_ok(uuid), public.rd_ok(uuid) from public, anon;
grant execute on function public.rb_ok(uuid), public.rd_ok(uuid) to authenticated;

-- the headline numbers of any period [p_a, p_b)
create or replace function public.period_stats(p_company uuid, p_a date, p_b date) returns jsonb
language sql stable security definer set search_path = public as $$
  with w as (select p_a a, p_b b, public.riyadh_today() t)
  select jsonb_build_object(
    'from', (select a from w), 'to', (select b - 1 from w),
    'sales_n', (select count(*) from public.sales_invoices s, w where public.rb_ok(s.branch_id) and s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= w.a and s.date < w.b),
    'sales', (select coalesce(sum(s.total), 0) from public.sales_invoices s, w where public.rb_ok(s.branch_id) and s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= w.a and s.date < w.b),
    'collected', (select coalesce(sum(p.amount), 0) from public.payments p, w where public.rb_ok(p.branch_id) and p.company_id = p_company and p.direction = 'in' and p.date >= w.a and p.date < w.b),
    'paid_out', (select coalesce(sum(p.amount), 0) from public.payments p, w where public.rb_ok(p.branch_id) and p.company_id = p_company and p.direction = 'out' and p.date >= w.a and p.date < w.b),
    'cash', (select coalesce(sum(l.debit - l.credit), 0) from public.journal_lines l where l.company_id = p_company and (l.account_code like '111%' or l.account_code like '112%')),
    'overdue_n', (select count(*) from public.sales_invoices s, w where public.rb_ok(s.branch_id) and s.company_id = p_company and s.status = 'posted' and s.due_date < w.t and s.total - public.paid_on(s.id) > 0.005),
    'overdue', (select coalesce(sum(s.total - public.paid_on(s.id)), 0) from public.sales_invoices s, w where public.rb_ok(s.branch_id) and s.company_id = p_company and s.status = 'posted' and s.due_date < w.t and s.total - public.paid_on(s.id) > 0.005),
    'late', (select count(*) from public.attendance a, w where public.rd_ok(a.employee_id) and a.company_id = p_company and a.day >= w.a and a.day < w.b and a.late_min > 0),
    'present_days', (select count(*) from public.attendance a, w where public.rd_ok(a.employee_id) and a.company_id = p_company and a.day >= w.a and a.day < w.b and a.check_in is not null),
    'on_leave', (select count(distinct q.employee_id) from public.requests q, w where public.rd_ok(q.employee_id) and q.company_id = p_company and q.kind = 'leave' and q.status = 'approved' and q.from_date < w.b and q.to_date >= w.a),
    'joined', (select count(*) from public.employees e, w where public.rd_ok(e.id) and e.company_id = p_company and e.hire_date >= w.a and e.hire_date < w.b),
    'left', (select count(*) from public.employees e, w where public.rd_ok(e.id) and e.company_id = p_company and e.end_date >= w.a and e.end_date < w.b),
    'pending', (select count(*) from public.requests q where public.rd_ok(q.employee_id) and q.company_id = p_company and q.status = 'pending'),
    'contracts_due', (select count(*) from public.agreements g, w where g.company_id = p_company and g.status = 'active' and g.end_date is not null and g.end_date <= w.t + greatest(g.notice_days, 7)),
    'expiring', (select count(*) from public.employee_documents d join public.employees e on e.id = d.employee_id, w
                 where e.company_id = p_company and e.end_date is null and d.expiry_date between w.t and w.t + 30)
  )
$$;

-- the report data of any period (generalised from 0168's weekly digest)
create or replace function public.owner_report(p_company uuid, p_kind text, p_from date, p_to date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a date := p_from; b date := p_to + 1; pa date; t date := public.riyadh_today(); r jsonb := '{}'; m0 date := date_trunc('month', t)::date;
        st interval; nn int; s0 date; sk text;
begin
  if p_kind not in ('week','month','quarter','half','year','custom') or p_from is null or p_to is null or p_to < p_from or p_to - p_from > 1100 then raise exception 'فترة غير صحيحة' using errcode = '22023'; end if;
  perform set_config('waad.pr_sys', 'on', true);
  -- the previous period of the same length, and the trend: periods of the same kind going back
  st := case p_kind when 'week' then interval '7 days' when 'month' then interval '1 month' when 'quarter' then interval '3 months' when 'half' then interval '6 months' when 'year' then interval '1 year' end;
  pa := case when st is null then a - (b - a) else (a - st)::date end;
  sk := case when p_kind <> 'custom' then p_kind when b - a > 62 then 'month' else 'week' end;
  nn := case sk when 'week' then 8 when 'month' then 12 when 'quarter' then 8 when 'half' then 6 else 5 end;
  st := case sk when 'week' then interval '7 days' when 'month' then interval '1 month' when 'quarter' then interval '3 months' when 'half' then interval '6 months' else interval '1 year' end;
  s0 := case when p_kind = 'custom' then (date_trunc(case sk when 'week' then 'week' else 'month' end, p_to) - st * (nn - 1))::date else (a - st * (nn - 1))::date end;
  r := jsonb_build_object('kind', p_kind, 'step', sk, 'cur', public.period_stats(p_company, a, b), 'prev', public.period_stats(p_company, pa, a),
    'ly', case when p_kind in ('month','quarter','half','year') or (p_kind = 'custom' and b - a > 27) then public.period_stats(p_company, (a - interval '1 year')::date, (b - interval '1 year')::date) end,
    'modules', to_jsonb(array(select x from unnest(array['hr','finance','sales','purch','stock','proj']) x where public.module_on(p_company, x))));
  if public.module_on(p_company, 'finance') then
    r := r || jsonb_build_object('fin', jsonb_build_object(
      'rev', (select coalesce(sum(l.credit - l.debit), 0) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'rev' and e.source <> 'closing' and e.date >= a and e.date < b),
      'exp', (select coalesce(sum(l.debit - l.credit), 0) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'exp' and e.source <> 'closing' and e.date >= a and e.date < b),
      'rev_prev', (select coalesce(sum(l.credit - l.debit), 0) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'rev' and e.source <> 'closing' and e.date >= pa and e.date < a),
      'exp_prev', (select coalesce(sum(l.debit - l.credit), 0) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'exp' and e.source <> 'closing' and e.date >= pa and e.date < a),
      'receivable', (select coalesce(sum(s.total - public.paid_on(s.id)), 0) from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and s.total - public.paid_on(s.id) > 0.005),
      'payable_7', (select coalesce(sum(x.total - public.paid_on(x.id)), 0) from public.purchase_bills x where x.company_id = p_company and x.status = 'posted' and x.due_date < t + 7 and x.total - public.paid_on(x.id) > 0.005),
      'top_expense', (select jsonb_build_object('name', ac.name, 'amount', sum(l.debit - l.credit)) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'exp' and e.source <> 'closing' and e.date >= a and e.date < b group by ac.name order by sum(l.debit - l.credit) desc limit 1),
      'low_week', (select (public.pr_cashflow(p_company, 13)->>'first_low_week')::int)));
  end if;
  if public.module_on(p_company, 'sales') then
    r := r || jsonb_build_object('sales', jsonb_build_object(
      'top_customer', (select jsonb_build_object('name', p.name, 'amount', sum(s.total)) from public.sales_invoices s join public.parties p on p.id = s.party_id
                        where s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= a and s.date < b and p.name <> 'عميل نقدي' group by p.name order by sum(s.total) desc limit 1),
      'top_item', (select jsonb_build_object('name', i.name, 'qty', sum(l.qty), 'amount', sum(l.amount)) from public.sales_invoice_lines l join public.sales_invoices s on s.id = l.invoice_id join public.items i on i.id = l.item_id
                    where s.company_id = p_company and s.status = 'posted' and s.date >= a and s.date < b group by i.name order by sum(l.amount) desc limit 1),
      'new_customers', (select count(*) from public.parties where company_id = p_company and kind = 'customer' and created_at >= a and created_at < b),
      'quotes', (select count(*) from public.sales_orders where company_id = p_company and kind = 'quote' and date >= a and date < b),
      'quotes_won', (select count(*) from public.sales_orders where company_id = p_company and kind = 'quote' and status in ('accepted','converted') and date >= a and date < b),
      'pipeline', (select coalesce(sum(value), 0) from public.crm_leads where company_id = p_company and stage not in ('won','lost')),
      'leads_new', (select count(*) from public.crm_leads where company_id = p_company and created_at >= a and created_at < b),
      'stopped', (select count(*) from public.pr_buying(p_company) x where x.risk = 'high')));
  end if;
  if public.module_on(p_company, 'stock') or public.module_on(p_company, 'purch') then
    r := r || jsonb_build_object('stock', jsonb_build_object(
      'purchases', (select coalesce(sum(x.total), 0) from public.purchase_bills x where public.rb_ok(x.branch_id) and x.company_id = p_company and x.status = 'posted' and x.date >= a and x.date < b),
      'purchases_prev', (select coalesce(sum(x.total), 0) from public.purchase_bills x where public.rb_ok(x.branch_id) and x.company_id = p_company and x.status = 'posted' and x.date >= pa and x.date < a),
      'running_out', (select coalesce(jsonb_agg(jsonb_build_object('name', s.name, 'days', s.days_left) order by s.days_left), '[]') from (select * from public.pr_stock(p_company) x where x.days_left is not null and x.days_left <= 14 limit 5) s),
      'running_out_n', (select count(*) from public.pr_stock(p_company) x where x.days_left is not null and x.days_left <= 14),
      'slow_value', (select coalesce(sum(x.value), 0) from public.pr_stock(p_company) x where x.slow),
      'stock_value', (select coalesce(sum(x.value), 0) from public.pr_stock(p_company) x),
      'late_po', (select count(*) from public.purchase_orders o where o.company_id = p_company and o.status = 'open' and o.expected_date < t
                    and not exists(select 1 from public.goods_receipts g where g.order_id = o.id and g.status = 'posted'))));
  end if;
  if public.module_on(p_company, 'hr') then
    r := r || jsonb_build_object('hr', jsonb_build_object(
      'staff', (select count(*) from public.employees where public.rd_ok(id) and company_id = p_company and (end_date is null or end_date >= t)),
      'saudi', (select count(*) from public.employees where public.rd_ok(id) and company_id = p_company and is_saudi and (end_date is null or end_date >= t)),
      'absent_prev_month', (select coalesce(sum(pl.absence_days), 0) from public.payroll_lines pl join public.payroll_runs pr on pr.id = pl.run_id
                             where pr.company_id = p_company and make_date(pr.year, pr.month, 1) = (m0 - interval '1 month')::date),
      'payroll', (select jsonb_build_object('status', pr.status, 'net', (select sum(net) from public.payroll_lines where run_id = pr.id)) from public.payroll_runs pr
                   where pr.company_id = p_company and pr.year = extract(year from t) and pr.month = extract(month from t)),
      'attrition_high', (select count(*) from public.pr_attrition(p_company) x where x.score >= 50),
      'openings', (select count(*) from public.job_openings where company_id = p_company and status = 'open'),
      'probation_ending', (select count(*) from public.employees e where e.company_id = p_company and e.end_date is null and e.probation_end between t and t + 30),
      'expat', public.expat_digest(p_company)));   -- defined in 0169
  end if;
  if public.module_on(p_company, 'proj') then
    r := r || jsonb_build_object('proj', jsonb_build_object(
      'active', (select count(*) from public.projects where company_id = p_company and status = 'active'),
      'late', (select count(*) from public.pr_projects(p_company) x where coalesce(x.late_days, 0) > 0),
      'over', (select count(*) from public.pr_projects(p_company) x where coalesce(x.over_pct, 0) > 0),
      'hours', (select coalesce(sum(hours), 0) from public.timesheets where company_id = p_company and work_date >= a and work_date < b),
      'hours_prev', (select coalesce(sum(hours), 0) from public.timesheets where company_id = p_company and work_date >= pa and work_date < a)));
  end if;
  -- dashboard data: eight weeks of trends, receivables by age, the week's top lists, staff by department
  r := r || jsonb_build_object('series', (select jsonb_agg(jsonb_build_object('w', w,
      'sales', (select coalesce(sum(s.total), 0) from public.sales_invoices s where public.rb_ok(s.branch_id) and s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= w and s.date < we),
      'collected', (select coalesce(sum(amount), 0) from public.payments where public.rb_ok(branch_id) and company_id = p_company and direction = 'in' and date >= w and date < we),
      'paid_out', (select coalesce(sum(amount), 0) from public.payments where public.rb_ok(branch_id) and company_id = p_company and direction = 'out' and date >= w and date < we),
      'rev', (select coalesce(sum(l.credit - l.debit), 0) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'rev' and e.source <> 'closing' and e.date >= w and e.date < we),
      'exp', (select coalesce(sum(l.debit - l.credit), 0) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'exp' and e.source <> 'closing' and e.date >= w and e.date < we),
      'purchases', (select coalesce(sum(x.total), 0) from public.purchase_bills x where public.rb_ok(x.branch_id) and x.company_id = p_company and x.status = 'posted' and x.date >= w and x.date < we),
      'present', (select count(*) from public.attendance where public.rd_ok(employee_id) and company_id = p_company and day >= w and day < we and check_in is not null),
      'late', (select count(*) from public.attendance where public.rd_ok(employee_id) and company_id = p_company and day >= w and day < we and late_min > 0),
      'hours', (select coalesce(sum(hours), 0) from public.timesheets where company_id = p_company and work_date >= w and work_date < we)) order by w)
      from (select (s0 + st * k)::date w, (s0 + st * (k + 1))::date we from generate_series(0, nn - 1) k) ws),
    'aging', (select jsonb_build_object('current', coalesce(sum(rem) filter (where dd <= 0), 0), 'd30', coalesce(sum(rem) filter (where dd between 1 and 30), 0),
                 'd60', coalesce(sum(rem) filter (where dd between 31 and 60), 0), 'd90', coalesce(sum(rem) filter (where dd between 61 and 90), 0), 'over90', coalesce(sum(rem) filter (where dd > 90), 0))
              from (select s.total - public.paid_on(s.id) rem, t - s.due_date dd from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and s.total - public.paid_on(s.id) > 0.005) q),
    'top_customers', (select coalesce(jsonb_agg(x), '[]') from (select p.name, sum(s.total) amount from public.sales_invoices s join public.parties p on p.id = s.party_id
                        where public.rb_ok(s.branch_id) and s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= a and s.date < b group by p.name order by 2 desc limit 5) x),
    'top_items', (select coalesce(jsonb_agg(x), '[]') from (select i.name, sum(l.qty) qty, sum(l.amount) amount from public.sales_invoice_lines l join public.sales_invoices s on s.id = l.invoice_id join public.items i on i.id = l.item_id
                    where s.company_id = p_company and s.status = 'posted' and s.date >= a and s.date < b group by i.name order by 3 desc limit 5) x),
    'expenses', (select coalesce(jsonb_agg(x), '[]') from (select ac.name, sum(l.debit - l.credit) amount from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
                   where l.company_id = p_company and ac.type = 'exp' and e.source <> 'closing' and e.date >= a and e.date < b group by ac.name having sum(l.debit - l.credit) > 0 order by 2 desc limit 6) x),
    'pipeline_stages', (select coalesce(jsonb_agg(x), '[]') from (select stage, count(*) n, coalesce(sum(value), 0) amount from public.crm_leads where company_id = p_company and stage not in ('won','lost') group by stage) x),
    'depts', (select coalesce(jsonb_agg(x), '[]') from (select coalesce(d.name, 'بدون قسم') name, count(*) n, count(*) filter (where e.is_saudi) saudi from public.employees e left join public.departments d on d.id = e.department_id
                where e.company_id = p_company and (e.end_date is null or e.end_date >= t) group by 1 order by 2 desc limit 8) x),
    'projects', (select coalesce(jsonb_agg(x), '[]') from (select pr.name, (public.project_progress(pr.id)->>'actual')::numeric actual, (public.project_progress(pr.id)->>'planned')::numeric planned
                   from public.projects pr where pr.company_id = p_company and pr.status = 'active' order by pr.due_date nulls last limit 6) x));
  r := r || jsonb_build_object('x', public.owner_report_x(p_company, a, b), 'd', public.owner_report_d(p_company, a, b, pa));   -- attention items, extra figures, detail tables
  return r || jsonb_build_object('alerts', public.predict_digest(p_company));
end $$;

-- the expiry forecast reads the batches itself (expiry_list checks the signed-in user, and the notify job has none)
create or replace function public.pr_expiry(p_company uuid) returns table(item_id uuid, code text, name text, batch text, expiry date, qty numeric, per_day numeric, unsold numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare d date := public.riyadh_today();
begin
  if not public.pr_g_stock(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  with x as (select b.item_id, b.batch, b.expiry, b.qty from public.stock_batches b where b.company_id = p_company and b.qty > 0.0005 and b.expiry is not null and b.expiry between d and d + 365),
       u as (select m.item_id, coalesce(-sum(m.qty), 0) / 90.0 pd from public.stock_moves m where m.company_id = p_company and m.source = 'sale' and m.date > d - 90 group by m.item_id)
  select i.id, i.code, i.name, x.batch, x.expiry, x.qty, round(coalesce(u.pd, 0), 3), round(greatest(x.qty - coalesce(u.pd, 0) * (x.expiry - d), 0), 2)
    from x join public.items i on i.id = x.item_id left join u on u.item_id = x.item_id
   where x.qty - coalesce(u.pd, 0) * (x.expiry - d) > 0 order by x.expiry;
end $$;

-- people booked above 100% in the next 4 weeks (null when the caller may not read the project plan)
create or replace function public.pr_overload_n(p_company uuid) returns int
language plpgsql stable security definer set search_path = public as $$
begin
  return (select count(distinct employee_id) from public.resource_load(p_company, 4) z where z.alloc > 100);
exception when others then return null;
end $$;
revoke all on function public.pr_overload_n(uuid) from public, anon, authenticated;

-- what each department page needs: action items (counts and a few names) and extra figures for the period [p_a, p_b)
create or replace function public.owner_report_x(p_company uuid, p_a date, p_b date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare t date := public.riyadh_today(); co public.companies; r jsonb := '{}'; live int;
begin
  perform set_config('waad.pr_sys', 'on', true);
  select * into co from public.companies where id = p_company;
  select count(*) into live from public.employees where company_id = p_company and (end_date is null or end_date >= t);
  if public.module_on(p_company, 'hr') then
    r := r || jsonb_build_object('hr', jsonb_build_object(
      -- not showing up: attendance on, not exempt, no punch in the last 5 days, not on leave / remote / abroad
      'absent', case when co.att_enabled then (select coalesce(jsonb_agg(e.full_name order by e.full_name), '[]') from public.employees e
                  where e.company_id = p_company and (e.end_date is null or e.end_date >= t) and not e.att_exempt and e.hire_date <= t - 5
                    and not exists(select 1 from public.attendance a where a.employee_id = e.id and a.day > t - 5)
                    and not exists(select 1 from public.requests q where q.employee_id = e.id and q.status = 'approved' and q.kind in ('leave','remote') and q.from_date <= t and q.to_date >= t - 4)
                    and not exists(select 1 from public.exit_visas v where v.employee_id = e.id and v.status = 'issued' and v.returned_on is null and v.travel_on <= t)) end,
      'iqama_60', (select count(*) from public.employee_documents d join public.employees e on e.id = d.employee_id where e.company_id = p_company and e.end_date is null and d.doc_type in ('iqama','work_permit') and d.expiry_date <= t + 60),
      'passport_60', (select count(*) from public.employee_documents d join public.employees e on e.id = d.employee_id where e.company_id = p_company and e.end_date is null and d.doc_type = 'passport' and d.expiry_date <= t + 60),
      'id_60', (select count(*) from public.employee_documents d join public.employees e on e.id = d.employee_id where e.company_id = p_company and e.end_date is null and d.doc_type in ('national_id','health','driving') and d.expiry_date <= t + 60),
      'contracts_60', (select count(*) from public.contracts c join public.employees e on e.id = c.employee_id where c.company_id = p_company and c.status = 'active' and e.end_date is null and c.end_date between t and t + 60),
      'on_leave', (select coalesce(jsonb_agg(distinct e.full_name), '[]') from public.requests q join public.employees e on e.id = q.employee_id where q.company_id = p_company and q.kind = 'leave' and q.status = 'approved' and t between q.from_date and q.to_date),
      'back_7', (select count(*) from public.requests q where q.company_id = p_company and q.kind = 'leave' and q.status = 'approved' and q.to_date between t and t + 7),
      'late_return', (select count(*) from public.exit_visas v where v.company_id = p_company and v.status = 'issued' and v.returned_on is null and v.return_on < t),
      'pending_by_kind', (select coalesce(jsonb_object_agg(kind, n), '{}') from (select kind, count(*) n from public.requests where company_id = p_company and status = 'pending' group by kind) q),
      'penalties_open', (select count(*) from public.penalties where company_id = p_company and status = 'open'),
      'courses_late', (select count(*) from public.course_assignments ca where ca.company_id = p_company and ca.due_on < t and not exists(select 1 from public.course_attempts x where x.course_id = ca.course_id and x.employee_id = ca.employee_id and x.passed)),
      'payroll', (select jsonb_build_object('month', pr.year || '-' || lpad(pr.month::text, 2, '0'), 'status', pr.status, 'n', count(pl.*), 'gross', sum(pl.gross), 'net', sum(pl.net), 'gosi', sum(pl.employer_gosi))
                   from public.payroll_runs pr join public.payroll_lines pl on pl.run_id = pr.id where pr.company_id = p_company and pr.id = (select id from public.payroll_runs where company_id = p_company order by year desc, month desc limit 1)
                   group by pr.year, pr.month, pr.status),
      'turnover_12m', case when live > 0 then round(100.0 * (select count(*) from public.employees where company_id = p_company and end_date between t - 365 and t) / live, 1) end,
      'candidates', (select count(*) from public.candidates c join public.job_openings o on o.id = c.opening_id where c.company_id = p_company and o.status = 'open' and c.stage not in ('hired','rejected'))));
  end if;
  if public.module_on(p_company, 'finance') then
    r := r || jsonb_build_object('fin', jsonb_build_object(
      'bills_overdue', (select jsonb_build_object('n', count(*), 'amount', coalesce(sum(x.total - public.paid_on(x.id)), 0)) from public.purchase_bills x where x.company_id = p_company and x.status = 'posted' and x.due_date < t and x.total - public.paid_on(x.id) > 0.005),
      'cheques_7', (select count(*) from public.cheques where company_id = p_company and status = 'open' and due_date <= t + 7),
      'bank_open', (select count(*) from public.bank_lines where company_id = p_company and status = 'open'),
      'drafts', (select count(*) from public.journal_drafts where company_id = p_company and status = 'pending'),
      'loans_15', (select count(*) from public.facility_instalments where company_id = p_company and paid_on is null and due <= t + 15),
      'vat', (select jsonb_build_object('due_by', y->'vat'->>'due_by', 'expected', y->'vat'->>'expected') from (select public.pr_year_end(p_company) y) q),
      'cash_accounts', (select coalesce(jsonb_agg(jsonb_build_object('name', a.name, 'balance', b.bal) order by b.bal desc), '[]') from public.accounts a
                         join lateral (select coalesce(sum(l.debit - l.credit), 0) bal from public.journal_lines l where l.company_id = p_company and l.account_code = a.code) b on true
                        where a.company_id = p_company and not a.is_header and (a.code in ('1110','1120') or a.parent_code in ('1110','1120')) and b.bal <> 0)));
  end if;
  if public.module_on(p_company, 'sales') then
    r := r || jsonb_build_object('sales', jsonb_build_object(
      'quotes_7', (select jsonb_build_object('n', count(*), 'amount', coalesce(sum(total), 0)) from public.sales_orders where company_id = p_company and kind = 'quote' and status = 'open' and valid_until between t and t + 7),
      'quotes_open', (select coalesce(sum(total), 0) from public.sales_orders where company_id = p_company and kind = 'quote' and status = 'open' and valid_until >= t),
      'tickets', (select count(*) from public.service_tickets where company_id = p_company and status in ('new','open','waiting')),
      'contracts_due', (select count(*) from public.agreements g where g.company_id = p_company and g.direction = 'sale' and g.status = 'active' and g.end_date is not null and g.end_date <= t + greatest(g.notice_days, 7)),
      'returns', (select coalesce(sum(n.total), 0) from public.credit_notes n where n.company_id = p_company and n.kind = 'sales' and n.date >= p_a and n.date < p_b),
      'pos', (select coalesce(sum(s.total), 0) from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and s.pos_shift_id is not null and s.date >= p_a and s.date < p_b)));
  end if;
  if public.module_on(p_company, 'purch') then
    r := r || jsonb_build_object('purch', jsonb_build_object(
      'po_open', (select jsonb_build_object('n', count(*), 'amount', coalesce(sum(total), 0)) from public.purchase_orders where company_id = p_company and status = 'open'),
      'requests', (select count(*) from public.requests where company_id = p_company and kind = 'purchase' and status = 'pending'),
      'top_suppliers', (select coalesce(jsonb_agg(x), '[]') from (select p.name, sum(x.total) amount from public.purchase_bills x join public.parties p on p.id = x.party_id
                         where x.company_id = p_company and x.status = 'posted' and x.date >= p_a and x.date < p_b group by p.name order by 2 desc limit 5) x),
      'suppliers_late', (select coalesce(jsonb_agg(jsonb_build_object('name', s.name, 'pct', s.late_pct)), '[]') from (select * from public.pr_suppliers(p_company) z where z.late_pct >= 30 limit 5) s)));
  end if;
  if public.module_on(p_company, 'stock') then
    r := r || jsonb_build_object('stock', jsonb_build_object(
      'expiring', (select count(*) from public.pr_expiry(p_company)),
      'counts_open', (select count(*) from public.stock_counts where company_id = p_company and status = 'draft'),
      'by_wh', (select coalesce(jsonb_agg(jsonb_build_object('name', w.name, 'value', v.val) order by v.val desc), '[]') from public.warehouses w
                 join lateral (select coalesce(sum(m.qty * coalesce((public.stock_state(m.item_id)).avg_cost, 0)), 0) val from public.stock_moves m where m.warehouse_id = w.id) v on true
                where w.company_id = p_company and v.val > 0)));
  end if;
  if public.module_on(p_company, 'proj') then
    r := r || jsonb_build_object('proj', jsonb_build_object(
      'late', (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'days', x.late_days)), '[]') from public.pr_projects(p_company) x where coalesce(x.late_days, 0) > 0),
      'over', (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'pct', x.over_pct)), '[]') from public.pr_projects(p_company) x where coalesce(x.over_pct, 0) > 0),
      'timesheets', (select count(*) from public.timesheets where company_id = p_company and status = 'submitted'),
      'milestones_7', (select count(*) from public.project_milestones m join public.projects p on p.id = m.project_id where p.company_id = p_company and p.status = 'active' and m.end_date between t and t + 7 and coalesce(m.progress, 0) < 100),
      'overload', public.pr_overload_n(p_company)));
  end if;
  return r;
end $$;
revoke all on function public.owner_report_x(uuid, date, date) from public, anon, authenticated;

-- the detail tables behind each department page (a few rows each, the largest first)
create or replace function public.owner_report_d(p_company uuid, p_a date, p_b date, p_pa date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare t date := public.riyadh_today(); r jsonb := '{}';
begin
  perform set_config('waad.pr_sys', 'on', true);
  if public.module_on(p_company, 'hr') then
    r := r || jsonb_build_object('hr', jsonb_build_object(
      'leave', (select coalesce(jsonb_agg(x order by x->>'to'), '[]') from (select jsonb_build_object('id', e.id, 'name', e.full_name, 'type', coalesce(lt.name_ar, q.sub), 'type_en', coalesce(lt.name_en, q.sub), 'from', q.from_date, 'to', q.to_date, 'days', q.days) x
                 from public.requests q join public.employees e on e.id = q.employee_id left join public.leave_types lt on lt.code = q.sub
                where q.company_id = p_company and q.kind = 'leave' and q.status = 'approved' and q.to_date >= t and q.from_date <= t + 14 order by q.to_date limit 10) z),
      'joined', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'name', e.full_name, 'job', e.job_title, 'date', e.hire_date) order by e.hire_date), '[]') from public.employees e where e.company_id = p_company and e.hire_date >= p_a and e.hire_date < p_b),
      'left', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'name', e.full_name, 'job', e.job_title, 'date', e.end_date, 'reason', e.end_reason) order by e.end_date), '[]') from public.employees e where e.company_id = p_company and e.end_date >= p_a and e.end_date < p_b),
      'docs', (select coalesce(jsonb_agg(x order by x->>'expiry'), '[]') from (select jsonb_build_object('id', e.id, 'name', e.full_name, 'type', d.doc_type, 'expiry', d.expiry_date, 'days', d.expiry_date - t) x
                from public.employee_documents d join public.employees e on e.id = d.employee_id where e.company_id = p_company and e.end_date is null and d.expiry_date <= t + 60 order by d.expiry_date limit 12) z),
      'pending', (select coalesce(jsonb_agg(x order by x->>'at'), '[]') from (select jsonb_build_object('id', e.id, 'name', e.full_name, 'kind', q.kind, 'at', q.created_at::date, 'days', t - q.created_at::date) x
                   from public.requests q join public.employees e on e.id = q.employee_id where q.company_id = p_company and q.status = 'pending' order by q.created_at limit 10) z)));
  end if;
  if public.module_on(p_company, 'finance') or public.module_on(p_company, 'sales') then
    r := r || jsonb_build_object('fin', jsonb_build_object(
      'overdue', (select coalesce(jsonb_agg(x order by (x->>'rem')::numeric desc), '[]') from (select jsonb_build_object('pid', p.id, 'party', p.name, 'no', s.no, 'due', s.due_date, 'days', t - s.due_date, 'rem', s.total - public.paid_on(s.id)) x
                   from public.sales_invoices s join public.parties p on p.id = s.party_id where s.company_id = p_company and s.status = 'posted' and s.due_date < t and s.total - public.paid_on(s.id) > 0.005
                   order by s.total - public.paid_on(s.id) desc limit 10) z),
      'bills_due', (select coalesce(jsonb_agg(x order by x->>'due'), '[]') from (select jsonb_build_object('party', p.name, 'no', coalesce(b.supplier_ref, b.no), 'due', b.due_date, 'rem', b.total - public.paid_on(b.id)) x
                     from public.purchase_bills b join public.parties p on p.id = b.party_id where b.company_id = p_company and b.status = 'posted' and b.due_date <= t + 14 and b.total - public.paid_on(b.id) > 0.005
                     order by b.due_date limit 10) z),
      'expenses', (select coalesce(jsonb_agg(x order by (x->>'cur')::numeric desc), '[]') from (select jsonb_build_object('name', ac.name, 'cur', sum(l.debit - l.credit) filter (where e.date >= p_a and e.date < p_b), 'prev', sum(l.debit - l.credit) filter (where e.date >= p_pa and e.date < p_a)) x
                    from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
                   where l.company_id = p_company and ac.type = 'exp' and e.source <> 'closing' and e.date >= p_pa and e.date < p_b group by ac.name
                   having coalesce(sum(l.debit - l.credit) filter (where e.date >= p_a and e.date < p_b), 0) <> 0 order by sum(l.debit - l.credit) filter (where e.date >= p_a and e.date < p_b) desc nulls last limit 8) z)));
  end if;
  if public.module_on(p_company, 'sales') then
    r := r || jsonb_build_object('sales', jsonb_build_object(
      'customers', (select coalesce(jsonb_agg(x order by (x->>'cur')::numeric desc), '[]') from (select jsonb_build_object('pid', p.id, 'name', p.name, 'cur', coalesce(sum(s.total) filter (where s.date >= p_a and s.date < p_b), 0), 'prev', coalesce(sum(s.total) filter (where s.date >= p_pa and s.date < p_a), 0), 'n', count(*) filter (where s.date >= p_a and s.date < p_b)) x
                     from public.sales_invoices s join public.parties p on p.id = s.party_id where s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= p_pa and s.date < p_b
                     group by p.id, p.name having coalesce(sum(s.total) filter (where s.date >= p_a and s.date < p_b), 0) > 0 order by sum(s.total) filter (where s.date >= p_a and s.date < p_b) desc nulls last limit 8) z),
      'items', (select coalesce(jsonb_agg(x order by (x->>'amount')::numeric desc), '[]') from (select jsonb_build_object('name', i.name, 'qty', sum(l.qty), 'amount', sum(l.amount)) x from public.sales_invoice_lines l join public.sales_invoices s on s.id = l.invoice_id join public.items i on i.id = l.item_id
                 where s.company_id = p_company and s.status = 'posted' and s.date >= p_a and s.date < p_b group by i.name order by sum(l.amount) desc limit 8) z),
      'reps', (select coalesce(jsonb_agg(x order by (x->>'amount')::numeric desc), '[]') from (select jsonb_build_object('name', e.full_name, 'amount', sum(s.subtotal), 'n', count(*)) x from public.sales_invoices s join public.employees e on e.id = s.sales_rep_id
                where s.company_id = p_company and s.status = 'posted' and s.date >= p_a and s.date < p_b group by e.full_name order by sum(s.subtotal) desc limit 8) z),
      'quotes', (select coalesce(jsonb_agg(x order by x->>'until'), '[]') from (select jsonb_build_object('pid', p.id, 'party', p.name, 'no', o.no, 'until', o.valid_until, 'total', o.total) x from public.sales_orders o join public.parties p on p.id = o.party_id
                  where o.company_id = p_company and o.kind = 'quote' and o.status = 'open' and o.valid_until between t and t + 14 order by o.valid_until limit 8) z)));
  end if;
  if public.module_on(p_company, 'purch') then
    r := r || jsonb_build_object('purch', jsonb_build_object(
      'po', (select coalesce(jsonb_agg(x order by x->>'expected' nulls last), '[]') from (select jsonb_build_object('no', o.no, 'party', p.name, 'date', o.date, 'expected', o.expected_date, 'total', o.total, 'late', o.expected_date < t) x
              from public.purchase_orders o join public.parties p on p.id = o.party_id where o.company_id = p_company and o.status = 'open' order by o.expected_date nulls last limit 10) z),
      'suppliers', (select coalesce(jsonb_agg(x order by (x->>'cur')::numeric desc), '[]') from (select jsonb_build_object('name', p.name, 'cur', coalesce(sum(b.total) filter (where b.date >= p_a and b.date < p_b), 0), 'prev', coalesce(sum(b.total) filter (where b.date >= p_pa and b.date < p_a), 0)) x
                     from public.purchase_bills b join public.parties p on p.id = b.party_id where b.company_id = p_company and b.status = 'posted' and b.date >= p_pa and b.date < p_b
                     group by p.name having coalesce(sum(b.total) filter (where b.date >= p_a and b.date < p_b), 0) > 0 order by sum(b.total) filter (where b.date >= p_a and b.date < p_b) desc nulls last limit 8) z)));
  end if;
  if public.module_on(p_company, 'stock') then
    r := r || jsonb_build_object('stock', jsonb_build_object(
      'running', (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'qty', x.on_hand, 'per_day', x.per_day, 'days', x.days_left, 'unit', x.unit) order by x.days_left), '[]') from (select * from public.pr_stock(p_company) z where z.days_left is not null and z.days_left <= 30 order by z.days_left limit 10) x),
      'slow', (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'qty', x.on_hand, 'value', x.value, 'last', x.last_sale) order by x.value desc), '[]') from (select * from public.pr_stock(p_company) z where z.slow order by z.value desc limit 8) x),
      'expiring', (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'batch', x.batch, 'expiry', x.expiry, 'qty', x.qty, 'unsold', x.unsold) order by x.expiry), '[]') from (select * from public.pr_expiry(p_company) limit 8) x)));
  end if;
  if public.module_on(p_company, 'proj') then
    r := r || jsonb_build_object('proj', jsonb_build_object(
      'list', (select coalesce(jsonb_agg(jsonb_build_object('id', x.project_id, 'name', x.name, 'actual', x.actual, 'due', x.due_date, 'finish', x.finish, 'late', x.late_days, 'eac', x.eac, 'budget', x.budget, 'over', x.over_pct) order by x.due_date nulls last), '[]') from public.pr_projects(p_company) x)));
  end if;
  return r;
end $$;
revoke all on function public.owner_report_d(uuid, date, date, date) from public, anon, authenticated;

-- the weekly digest stays as a thin wrapper
create or replace function public.owner_digest(p_company uuid, p_from date) returns jsonb
language sql security definer set search_path = public as $$ select public.owner_report(p_company, 'week', p_from, p_from + 6) $$;

-- which periodic reports the owner receives, the last one sent of each, and reports asked for on demand
alter table public.companies add column if not exists reports jsonb not null default '{"week":true,"month":true,"quarter":true,"half":true,"year":true}',
  add column if not exists reports_sent jsonb not null default '{}';
create table if not exists public.report_requests (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('week','month','quarter','half','year','custom')),
  from_date date not null, to_date date not null check (to_date >= from_date and to_date - from_date <= 1100),
  requested_by uuid default auth.uid(), status text not null default 'pending' check (status in ('pending','sent','failed')),
  created_at timestamptz not null default now(), sent_at timestamptz
);
create index if not exists report_requests_co on public.report_requests(company_id, status);
alter table public.report_requests enable row level security;
revoke all on public.report_requests from anon;
grant select on public.report_requests to authenticated;
drop policy if exists rr_read on public.report_requests;
create policy rr_read on public.report_requests for select using (public.has_role(company_id, array['owner','admin']));

create or replace function public.reports_set(p_company uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare k text; v jsonb := '{}';
begin
  perform public.require_role(p_company, array['owner','admin']);
  foreach k in array array['week','month','quarter','half','year'] loop v := v || jsonb_build_object(k, coalesce((p->>k)::boolean, false)); end loop;
  update public.companies set reports = v, weekly_report = (v->>'week')::boolean, monthly_report = (v->>'month')::boolean where id = p_company;
end $$;
-- a report for any period, now: the job e-mails it to the owner within minutes (5 a day per company)
create or replace function public.report_request(p_company uuid, p_kind text, p_from date, p_to date) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  perform public.require_role(p_company, array['owner','admin']);
  if p_kind not in ('week','month','quarter','half','year','custom') or p_from is null or p_to is null or p_to < p_from then raise exception 'فترة غير صحيحة' using errcode = '22023'; end if;
  if p_to - p_from > 1100 then raise exception 'الفترة حتى 3 سنوات' using errcode = '22023'; end if;
  if p_from > public.riyadh_today() then raise exception 'الفترة لم تبدأ بعد' using errcode = '22023'; end if;
  if (select count(*) from public.report_requests where company_id = p_company and created_at > now() - interval '1 day') >= 5 then raise exception 'حتى 5 تقارير في اليوم' using errcode = '22023'; end if;
  insert into public.report_requests(company_id, kind, from_date, to_date) values (p_company, p_kind, p_from, least(p_to, public.riyadh_today())) returning id into v;
  return v;
end $$;
-- the old one-button request asks for last week
create or replace function public.weekly_report_now(p_company uuid) returns void
language plpgsql security definer set search_path = public as $$
declare wk date := public.riyadh_today() - extract(dow from public.riyadh_today())::int - 7;
begin perform public.report_request(p_company, 'week', wk, wk + 6); end $$;

-- what is due now: each periodic report once, early in the following period; plus every pending request
create or replace function public.reports_due() returns table(request_id uuid, company_id uuid, name text, email text, kind text, from_date date, to_date date)
language sql stable security definer set search_path = public as $$
  with d as (select public.riyadh_today() t),
  p as (select k.kind, k.a, k.b, k.ok from d, lateral (values
      ('week', (d.t - extract(dow from d.t)::int - 7), (d.t - extract(dow from d.t)::int - 1), extract(dow from d.t) in (0, 1)),
      ('month', (date_trunc('month', d.t) - interval '1 month')::date, (date_trunc('month', d.t) - interval '1 day')::date, extract(day from d.t) between 1 and 3),
      ('quarter', (date_trunc('quarter', d.t) - interval '3 months')::date, (date_trunc('quarter', d.t) - interval '1 day')::date, d.t - date_trunc('quarter', d.t)::date between 1 and 5),
      ('half', (make_date(extract(year from d.t)::int, case when extract(month from d.t) <= 6 then 1 else 7 end, 1) - interval '6 months')::date,
               (make_date(extract(year from d.t)::int, case when extract(month from d.t) <= 6 then 1 else 7 end, 1) - interval '1 day')::date,
               extract(month from d.t) in (1, 7) and extract(day from d.t) between 2 and 6),
      ('year', make_date(extract(year from d.t)::int - 1, 1, 1), make_date(extract(year from d.t)::int - 1, 12, 31), extract(month from d.t) = 1 and extract(day from d.t) between 3 and 7)) k(kind, a, b, ok)),
  own as (select c.id, c.name, (select u.email from public.members mm join auth.users u on u.id = mm.user_id where mm.company_id = c.id and mm.role = 'owner' limit 1) email, c.reports, c.reports_sent
            from public.companies c join public.company_subscriptions s on s.company_id = c.id where s.status in ('trial','active'))
  select null::uuid, own.id, own.name, own.email, p.kind, p.a, p.b from own, p
   where p.ok and coalesce((own.reports->>p.kind)::boolean, true) and own.reports_sent->>p.kind is distinct from p.a::text
  union all
  select r.id, own.id, own.name, own.email, r.kind, r.from_date, r.to_date from public.report_requests r join own on own.id = r.company_id where r.status = 'pending'
  limit 300
$$;
create or replace function public.reports_mark(p_company uuid, p_kind text, p_from date, p_request uuid, p_ok boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_request is not null then update public.report_requests set status = case when p_ok then 'sent' else 'failed' end, sent_at = now() where id = p_request;
  elsif p_ok then update public.companies set reports_sent = reports_sent || jsonb_build_object(p_kind, p_from::text) where id = p_company; end if;
end $$;

revoke all on function public.period_stats(uuid, date, date), public.owner_report(uuid, text, date, date), public.reports_due(), public.reports_mark(uuid, text, date, uuid, boolean) from public, anon, authenticated;
grant execute on function public.owner_report(uuid, text, date, date), public.reports_due(), public.reports_mark(uuid, text, date, uuid, boolean) to service_role;
revoke all on function public.reports_set(uuid, jsonb), public.report_request(uuid, text, date, date), public.weekly_report_now(uuid) from public, anon;
grant execute on function public.reports_set(uuid, jsonb), public.report_request(uuid, text, date, date), public.weekly_report_now(uuid) to authenticated;
notify pgrst, 'reload schema';
