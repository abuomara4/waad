-- 0168 the owner's weekly digest (owner's request): an analysis of every department for the week against the week before,
-- for the bilingual weekly e-mail. Read only by the notify job (service role).
create or replace function public.owner_digest(p_company uuid, p_from date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a date := p_from; b date := p_from + 7; pa date := p_from - 7; t date := public.riyadh_today(); r jsonb := '{}'; m0 date := date_trunc('month', t)::date;
begin
  perform set_config('waad.pr_sys', 'on', true);
  r := jsonb_build_object('cur', public.weekly_report(p_company, a), 'prev', public.weekly_report(p_company, pa),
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
      'purchases', (select coalesce(sum(x.total), 0) from public.purchase_bills x where x.company_id = p_company and x.status = 'posted' and x.date >= a and x.date < b),
      'purchases_prev', (select coalesce(sum(x.total), 0) from public.purchase_bills x where x.company_id = p_company and x.status = 'posted' and x.date >= pa and x.date < a),
      'running_out', (select coalesce(jsonb_agg(jsonb_build_object('name', s.name, 'days', s.days_left) order by s.days_left), '[]') from (select * from public.pr_stock(p_company) x where x.days_left is not null and x.days_left <= 14 limit 5) s),
      'running_out_n', (select count(*) from public.pr_stock(p_company) x where x.days_left is not null and x.days_left <= 14),
      'slow_value', (select coalesce(sum(x.value), 0) from public.pr_stock(p_company) x where x.slow),
      'stock_value', (select coalesce(sum(x.value), 0) from public.pr_stock(p_company) x),
      'late_po', (select count(*) from public.purchase_orders o where o.company_id = p_company and o.status = 'open' and o.expected_date < t
                    and not exists(select 1 from public.goods_receipts g where g.order_id = o.id and g.status = 'posted'))));
  end if;
  if public.module_on(p_company, 'hr') then
    r := r || jsonb_build_object('hr', jsonb_build_object(
      'staff', (select count(*) from public.employees where company_id = p_company and (end_date is null or end_date >= t)),
      'saudi', (select count(*) from public.employees where company_id = p_company and is_saudi and (end_date is null or end_date >= t)),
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
      'sales', (select coalesce(sum(s.total), 0) from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= w and s.date < w + 7),
      'collected', (select coalesce(sum(amount), 0) from public.payments where company_id = p_company and direction = 'in' and date >= w and date < w + 7),
      'paid_out', (select coalesce(sum(amount), 0) from public.payments where company_id = p_company and direction = 'out' and date >= w and date < w + 7),
      'rev', (select coalesce(sum(l.credit - l.debit), 0) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'rev' and e.source <> 'closing' and e.date >= w and e.date < w + 7),
      'exp', (select coalesce(sum(l.debit - l.credit), 0) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'exp' and e.source <> 'closing' and e.date >= w and e.date < w + 7),
      'purchases', (select coalesce(sum(x.total), 0) from public.purchase_bills x where x.company_id = p_company and x.status = 'posted' and x.date >= w and x.date < w + 7),
      'present', (select count(*) from public.attendance where company_id = p_company and day >= w and day < w + 7 and check_in is not null),
      'late', (select count(*) from public.attendance where company_id = p_company and day >= w and day < w + 7 and late_min > 0),
      'hours', (select coalesce(sum(hours), 0) from public.timesheets where company_id = p_company and work_date >= w and work_date < w + 7)) order by w)
      from (select (a - 49 + 7 * k) w from generate_series(0, 7) k) ws),
    'aging', (select jsonb_build_object('current', coalesce(sum(rem) filter (where dd <= 0), 0), 'd30', coalesce(sum(rem) filter (where dd between 1 and 30), 0),
                 'd60', coalesce(sum(rem) filter (where dd between 31 and 60), 0), 'd90', coalesce(sum(rem) filter (where dd between 61 and 90), 0), 'over90', coalesce(sum(rem) filter (where dd > 90), 0))
              from (select s.total - public.paid_on(s.id) rem, t - s.due_date dd from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and s.total - public.paid_on(s.id) > 0.005) q),
    'top_customers', (select coalesce(jsonb_agg(x), '[]') from (select p.name, sum(s.total) amount from public.sales_invoices s join public.parties p on p.id = s.party_id
                        where s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= a and s.date < b group by p.name order by 2 desc limit 5) x),
    'top_items', (select coalesce(jsonb_agg(x), '[]') from (select i.name, sum(l.qty) qty, sum(l.amount) amount from public.sales_invoice_lines l join public.sales_invoices s on s.id = l.invoice_id join public.items i on i.id = l.item_id
                    where s.company_id = p_company and s.status = 'posted' and s.date >= a and s.date < b group by i.name order by 3 desc limit 5) x),
    'expenses', (select coalesce(jsonb_agg(x), '[]') from (select ac.name, sum(l.debit - l.credit) amount from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
                   where l.company_id = p_company and ac.type = 'exp' and e.source <> 'closing' and e.date >= a and e.date < b group by ac.name having sum(l.debit - l.credit) > 0 order by 2 desc limit 6) x),
    'pipeline_stages', (select coalesce(jsonb_agg(x), '[]') from (select stage, count(*) n, coalesce(sum(value), 0) amount from public.crm_leads where company_id = p_company and stage not in ('won','lost') group by stage) x),
    'depts', (select coalesce(jsonb_agg(x), '[]') from (select coalesce(d.name, 'بدون قسم') name, count(*) n, count(*) filter (where e.is_saudi) saudi from public.employees e left join public.departments d on d.id = e.department_id
                where e.company_id = p_company and (e.end_date is null or e.end_date >= t) group by 1 order by 2 desc limit 8) x),
    'projects', (select coalesce(jsonb_agg(x), '[]') from (select pr.name, (public.project_progress(pr.id)->>'actual')::numeric actual, (public.project_progress(pr.id)->>'planned')::numeric planned
                   from public.projects pr where pr.company_id = p_company and pr.status = 'active' order by pr.due_date nulls last limit 6) x));
  return r || jsonb_build_object('alerts', public.predict_digest(p_company));
end $$;
-- the notify job and the forecast alerts run with no signed-in user: project costs (project_pnl checks the user) are skipped then,
-- and the project forecast keeps its finish dates
create or replace function public.pr_pnl_safe(p_company uuid) returns table(project_id uuid, eac numeric, cost_budget numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  if public.pr_sys() and not coalesce(public.proj_can(p_company), false) then return; end if;
  return query select x.project_id, x.eac, x.cost_budget from public.project_pnl(p_company) x;
end $$;
revoke all on function public.pr_pnl_safe(uuid) from public, anon, authenticated;
create or replace function public.pr_projects(p_company uuid) returns table(project_id uuid, name text, start_date date, due_date date, actual numeric, finish date, late_days int, eac numeric, budget numeric, over_pct numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare d date := public.riyadh_today();
begin
  if not public.pr_g_proj(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  with p as (select pr.id, pr.name, pr.start_date, pr.due_date, (public.project_progress(pr.id)->>'actual')::numeric act from public.projects pr where pr.company_id = p_company and pr.status = 'active'),
       f as (select p.*, case when p.act > 0 and p.start_date is not null and d > p.start_date then p.start_date + ceil((d - p.start_date) * 100.0 / p.act)::int end fin from p)
  select f.id, f.name, f.start_date, f.due_date, f.act, f.fin, case when f.fin is not null and f.due_date is not null then greatest(f.fin - f.due_date, 0) end,
         round(pl.eac, 2), pl.cost_budget, case when pl.cost_budget > 0 and pl.eac is not null then round(100 * (pl.eac - pl.cost_budget) / pl.cost_budget, 1) end
    from f left join public.pr_pnl_safe(p_company) pl on pl.project_id = f.id order by 7 desc nulls last, 10 desc nulls last;
end $$;

revoke all on function public.owner_digest(uuid, date) from public, anon, authenticated;
grant execute on function public.owner_digest(uuid, date) to service_role;
notify pgrst, 'reload schema';
