-- 0347 reports that lead to a decision (owner, 2026-12-24): the target beside each figure, what moved profit and sales, what problems cost
-- in riyals, how complete the data is, tasks given from the report and followed up in the next one, the manager's comment, who opened his
-- report, alerts on a limit the owner sets, and the SWOT analysis (in the system and in the reports).
-- All of it travels in one key of the report («rv»), each part tagged with its section, and is picked with the sections of the recipient.

-- ================= 1. targets: the dashboards' measures without a signed-in user =================
-- The two functions below are made FROM the ones the dashboards use, so a target reads the same figure in both places; only the
-- caller's own permission and branch tests are taken out. Internal: nobody may call them (the report picks by section afterwards).
do $p$
declare s text;
begin
  s := pg_get_functiondef('public.dash_metric(uuid, text, date, date, uuid, uuid)'::regprocedure);
  s := replace(s, 'FUNCTION public.dash_metric(', 'FUNCTION public.dash_metric_sys(');
  s := replace(s, '  if not public.is_member(p_company) then raise exception ''غير مصرح'' using errcode = ''42501''; end if;', '');
  s := regexp_replace(s, '\n  if p_metric (in|=) [^\n]* then return null; end if;', '', 'g');
  s := regexp_replace(s, 'public\.branch_ok\([a-z_.]+, [a-z_.]+\)', 'true', 'g');
  s := regexp_replace(s, 'public\.emp_branch_ok\(p_company, [a-z_.]+\)', 'true', 'g');
  s := replace(s, 'public.branch_scope(p_company)', 'null::uuid[]');
  if s ~ '(is_member|has_role|fin_can|branch_ok|branch_scope)' then raise exception '0347: dash_metric changed'; end if;
  execute s;
  s := pg_get_functiondef('public.kpi_actual(uuid, text, date, date, uuid, uuid)'::regprocedure);
  s := replace(s, 'FUNCTION public.kpi_actual(', 'FUNCTION public.kpi_actual_sys(');
  s := replace(s, 'public.branch_scope(p_company)', 'null::uuid[]');
  s := regexp_replace(s, '\n    if not \(coalesce\(public\.has_role[^\n]*', '', 'g');
  s := regexp_replace(s, '\n    if not coalesce\(public\.pay_read_ok[^\n]*', '', 'g');
  s := replace(s, 'public.dash_metric(', 'public.dash_metric_sys(');
  s := replace(s, 'public.wps_index(', 'public.wps_index_sys(');
  if s ~ '(is_member|has_role|fin_can|pay_read_ok|branch_scope)' then raise exception '0347: kpi_actual changed'; end if;
  execute replace(pg_get_functiondef('public.wps_index(uuid, integer)'::regprocedure), 'FUNCTION public.wps_index(', 'FUNCTION public.wps_index_sys(');
  execute regexp_replace(pg_get_functiondef('public.wps_index_sys(uuid, integer)'::regprocedure), '\n  if not public\.pay_read_ok[^\n]*', '');
  if pg_get_functiondef('public.wps_index_sys(uuid, integer)'::regprocedure) ~ 'pay_read_ok' then raise exception '0347: wps_index changed'; end if;
  execute s;
end $p$;
revoke all on function public.dash_metric_sys(uuid, text, date, date, uuid, uuid), public.kpi_actual_sys(uuid, text, date, date, uuid, uuid), public.wps_index_sys(uuid, integer) from public, anon, authenticated;

-- the department a measure belongs to
create or replace function public.metric_section(p text) returns text language sql immutable set search_path = public as $$
  select case when p in ('d_sales','d_net_sales','d_gross_margin','sales_growth','top_customer') then 'sales'
              when p in ('d_profit','d_collections','d_expenses','d_receivables','d_payables','d_cash','d_overdue','overdue_ar','overdue_ap','cash_months','net_margin','payroll_ratio') then 'fin'
              when p in ('d_payroll','d_new_hires','d_headcount','d_saudization','d_wps_on_time','turnover','saudization','absence','docs_expired','safety_incidents') then 'hr'
              when p = 'd_purchases' then 'purch' when p in ('d_stock_value','d_low_stock','slow_stock') then 'stock' when p in ('d_open_tickets','tickets_open') then 'cs'
              when p = 'qc_reject' then 'mfg' when p = 'it_overdue' then 'it' when p in ('contracts_expiring','legal_claims') then 'legal'
              when p in ('findings_overdue','risk_actions_late','resolutions_late','capa_late') then 'grc' else 'exec' end $$;
-- measures that add up through a period: compared with the part of the target the days gone by should have brought
create or replace function public.metric_flows(p text) returns boolean language sql immutable set search_path = public as $$
  select p in ('d_sales','d_net_sales','d_profit','d_collections','d_expenses','d_purchases','d_payroll','d_new_hires') $$;
revoke all on function public.metric_section(text), public.metric_flows(text) from public, anon, authenticated;

create or replace function public.report_goals(p_company uuid, p_last date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
-- p_last = the last day reported; a monthly target is read from the first of its month to that day
declare k public.kpi_lib; pf date; pe date; v numeric; el numeric; want numeric; st text; r jsonb := '[]'; rb uuid := nullif(current_setting('waad.rb', true), '')::uuid; rd uuid := nullif(current_setting('waad.rd', true), '')::uuid; dash boolean;
begin
  for k in select * from public.kpi_lib x where x.company_id = p_company and x.active
            and (rb is null or x.branch_id = rb) and (rd is null or x.dept_id = rd) order by x.perspective, x.name limit 60 loop
    dash := k.metric = any(public.kpi_dash_metrics()); pf := null; pe := null; el := 1;
    begin
      if dash then
        select x.from_date, x.end_date into pf, pe from public.kpi_period(p_company, coalesce(k.period, 'month'), p_last) x;
        v := public.kpi_actual_sys(p_company, k.metric, pf, least(pe, p_last), k.branch_id, k.dept_id);
        if public.metric_flows(k.metric) then el := (least(pe, p_last) - pf + 1)::numeric / (pe - pf + 1); end if;
      elsif k.metric = 'manual' then v := k.last_value; else v := public.kri_metric(p_company, k.metric); end if;
    exception when others then v := null; end;
    continue when v is null;
    want := k.target * el;
    st := case when k.direction = 'below' then case when v <= want then 'ok' when v <= greatest(want * 1.1, coalesce(k.warn, 0) * el) then 'near' else 'off' end
               else case when v >= want then 'ok' when v >= least(want * 0.9, coalesce(k.warn, k.target) * el) then 'near' else 'off' end end;
    r := r || jsonb_build_object('sec', public.metric_section(k.metric), 'id', k.id, 'name', k.name, 'metric', k.metric, 'unit', k.unit, 'dir', k.direction, 'target', k.target, 'actual', round(v, 2),
      'pct', case when k.target > 0 then round(100 * v / k.target) end, 'elapsed', case when dash and public.metric_flows(k.metric) then round(100 * el) end, 'st', st, 'period', case when dash then coalesce(k.period, 'month') end,
      'm', dash and k.metric not in ('d_new_hires','d_headcount','d_saudization','d_overdue','d_low_stock','d_open_tickets','d_gross_margin','d_wps_on_time') or k.metric in ('overdue_ar','overdue_ap','legal_claims'),
      'p', k.metric in ('d_saudization','d_gross_margin','d_wps_on_time','turnover','saudization','top_customer','sales_growth','net_margin','payroll_ratio','absence','qc_reject'),
      'branch', (select b.name from public.branches b where b.id = k.branch_id), 'dept', (select d.name from public.departments d where d.id = k.dept_id));
  end loop;
  return r;
end $$;
revoke all on function public.report_goals(uuid, date) from public, anon, authenticated;

-- ================= 2. what moved profit and sales against the period before =================
create or replace function public.report_why(p_company uuid, p_a date, p_b date, p_pa date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb := '{}'; x record; n0 int; n1 int; s0 numeric; s1 numeric; rows jsonb; tot numeric; shown numeric;
begin
  if public.module_on(p_company, 'finance') then
    -- each account's effect on profit: more revenue or less expense raises it
    with m as (select ac.code, ac.name, ac.type, sum(l.credit - l.debit) filter (where e.date >= p_a) c, sum(l.credit - l.debit) filter (where e.date < p_a) p
                 from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
                where l.company_id = p_company and ac.type in ('rev','exp') and e.source <> 'closing' and e.date >= p_pa and e.date < p_b group by 1, 2, 3),
    d as (select code, name, type, coalesce(c, 0) c, coalesce(p, 0) p, coalesce(c, 0) - coalesce(p, 0) d from m),
    t as (select * from d where abs(d) >= 1 order by abs(d) desc, code limit 6)
    select (select coalesce(jsonb_agg(jsonb_build_object('name', t.name, 'exp', t.type = 'exp', 'd', round(t.d, 2), 'cur', abs(round(t.c, 2)), 'prev', abs(round(t.p, 2))) order by abs(t.d) desc, t.code), '[]') from t),
           coalesce(sum(c), 0) c, coalesce(sum(p), 0) p, (select coalesce(sum(t.d), 0) from t) sh into rows, s1, s0, shown from d;
    if s0 <> 0 and jsonb_array_length(rows) > 0 then
      r := r || jsonb_build_object('fin', jsonb_build_object('cur', round(s1, 2), 'prev', round(s0, 2), 'd', round(s1 - s0, 2), 'rows', rows, 'other', round(s1 - s0 - shown, 2)));
    end if;
  end if;
  if public.module_on(p_company, 'sales') then
    select count(*) filter (where s.date >= p_a), count(*) filter (where s.date < p_a), coalesce(sum(s.total) filter (where s.date >= p_a), 0), coalesce(sum(s.total) filter (where s.date < p_a), 0) into n1, n0, s1, s0
      from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= p_pa and s.date < p_b and public.rb_ok(s.branch_id);
    if n0 > 0 and n1 > 0 and abs(s1 - s0) >= 1 then
      select coalesce(jsonb_agg(jsonb_build_object('name', z.name, 'pid', z.id, 'd', round(z.d, 2), 'cur', round(z.c, 2), 'prev', round(z.p, 2)) order by abs(z.d) desc, z.name), '[]') into rows from (
        select p.id, p.name, coalesce(sum(s.total) filter (where s.date >= p_a), 0) c, coalesce(sum(s.total) filter (where s.date < p_a), 0) p,
               coalesce(sum(s.total) filter (where s.date >= p_a), 0) - coalesce(sum(s.total) filter (where s.date < p_a), 0) d
          from public.sales_invoices s join public.parties p on p.id = s.party_id
         where s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= p_pa and s.date < p_b and public.rb_ok(s.branch_id)
         group by 1, 2 order by abs(coalesce(sum(s.total) filter (where s.date >= p_a), 0) - coalesce(sum(s.total) filter (where s.date < p_a), 0)) desc limit 5) z where abs(z.d) >= 1;
      -- the number of invoices at the old average, then the change of the average: the two add up to the difference
      r := r || jsonb_build_object('sales', jsonb_build_object('cur', round(s1, 2), 'prev', round(s0, 2), 'd', round(s1 - s0, 2), 'n', n1, 'n_prev', n0,
        'by_n', round((n1 - n0) * s0 / n0, 2), 'by_avg', round(s1 - s0 - round((n1 - n0) * s0 / n0, 2), 2), 'rows', rows));
    end if;
  end if;
  return r;
end $$;
revoke all on function public.report_why(uuid, date, date, date) from public, anon, authenticated;

-- ================= 3. what the problems cost, in riyals =================
create or replace function public.report_cost(p_company uuid, p_a date, p_b date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare t date := public.riyadh_today(); co public.companies; r jsonb := '[]'; v numeric; n numeric; w numeric; whole boolean := coalesce(nullif(current_setting('waad.rb', true), ''), '') = '' and coalesce(nullif(current_setting('waad.rd', true), ''), '') = ''; wage text;
begin
  select * into co from public.companies where id = p_company;
  if public.module_on(p_company, 'hr') then
    v := 0; n := 0;
    if p_b - p_a <= 31 then
      -- a company that hardly records attendance proves nobody absent (as in absence_watch): only the days HR recorded count then
      if co.att_enabled and (select count(distinct a.employee_id) from public.attendance a where a.company_id = p_company and a.day >= p_b - 14 and a.day < p_b) * 10
           < 3 * (select count(*) from public.employees x where x.company_id = p_company and not x.att_exempt and x.hire_date < p_b and (x.end_date is null or x.end_date >= p_b - 1)) then co.att_enabled := false; end if;
      with em as (select e.id, e.branch_id, e.hire_date, e.end_date, e.att_exempt, case when e.pay_basis = 'daily' and coalesce(e.daily_rate, 0) > 0 then e.daily_rate else (e.basic + e.housing + e.transport) / 30.0 end dw
                    from public.employees e where e.company_id = p_company and e.hire_date < p_b and (e.end_date is null or e.end_date >= p_a) and public.rb_ok(e.branch_id) and public.rd_ok(e.id)),
      hol as (select h.day, h.branch_ids from public.holidays h where h.company_id = p_company and h.day >= p_a and h.day < p_b),
      cal as (select g::date d from generate_series(greatest(p_a, coalesce(co.att_start, p_b)), least(p_b, t) - 1, interval '1 day') g where co.att_enabled),
      ex as (select em.id, cal.d, em.dw from em cross join lateral public.employee_shift(em.id) sh join cal on cal.d >= em.hire_date and (em.end_date is null or cal.d <= em.end_date)
               left join public.shift_roster ro on ro.employee_id = em.id and ro.day = cal.d
              where not em.att_exempt and case when ro.employee_id is not null then not ro.off and ro.shift_id is not null else sh.id is not null and extract(dow from cal.d)::int = any(sh.work_days) end
                and not exists(select 1 from hol where hol.day = cal.d and (hol.branch_ids is null or em.branch_id = any(hol.branch_ids)))),
      ab as (select ex.id, ex.d, ex.dw from ex left join public.attendance a on a.employee_id = ex.id and a.day = ex.d
              where a.id is null and not exists(select 1 from public.requests q where q.employee_id = ex.id and q.kind in ('leave','remote') and q.status = 'approved' and ex.d between q.from_date and q.to_date)
                and not exists(select 1 from public.absence_marks m where m.employee_id = ex.id and m.day = ex.d and m.kind = 'excused')
             union select em.id, m.day, em.dw from public.absence_marks m join em on em.id = m.employee_id where m.company_id = p_company and m.kind = 'absent' and m.day >= p_a and m.day < p_b)
      select coalesce(sum(dw), 0), count(*) into v, n from ab;
    else   -- a quarter and more: the days the payroll of those months counted
      select coalesce(sum((l.absence_days + l.att_absent_days) * (l.basic + l.housing + l.transport) / 30.0), 0), coalesce(sum(l.absence_days + l.att_absent_days), 0) into v, n
        from public.payroll_lines l join public.payroll_runs pr on pr.id = l.run_id join public.employees e on e.id = l.employee_id
       where pr.company_id = p_company and pr.status <> 'draft' and make_date(pr.year, pr.month, 1) >= date_trunc('month', p_a)::date and make_date(pr.year, pr.month, 1) < p_b and public.rb_ok(e.branch_id) and public.rd_ok(e.id);
    end if;
    if n > 0 and v >= 1 then r := r || jsonb_build_object('sec', 'hr', 'ar', 'أجر أيام الغياب', 'en', 'Pay of the absent days', 'v', round(v, 2), 'n', round(n, 1), 'nar', 'يوم غياب', 'nen', 'absent days', 'url', '#/att',
      'har', 'الأيام × (الأساسي + السكن + النقل) ÷ 30', 'hen', 'days × (basic + housing + transport) ÷ 30'); end if;
    select coalesce(sum(a.late_min / 60.0 * (e.basic + e.housing + e.transport) / 240.0), 0), coalesce(sum(a.late_min), 0) / 60.0 into v, n
      from public.attendance a join public.employees e on e.id = a.employee_id where a.company_id = p_company and a.day >= p_a and a.day < p_b and a.late_min > 0 and public.rb_ok(e.branch_id) and public.rd_ok(e.id);
    if v >= 1 then r := r || jsonb_build_object('sec', 'hr', 'ar', 'وقت التأخر', 'en', 'Late arrival time', 'v', round(v, 2), 'n', round(n, 1), 'nar', 'ساعة', 'nen', 'hours', 'url', '#/att', 'har', 'الساعات × الأجر ÷ 240 ساعة في الشهر', 'hen', 'hours × pay ÷ 240 hours a month'); end if;
    select coalesce(sum(l.overtime), 0), coalesce(sum(l.overtime_hours + l.att_ot_hours), 0) into v, n
      from public.payroll_lines l join public.payroll_runs pr on pr.id = l.run_id join public.employees e on e.id = l.employee_id
     where pr.company_id = p_company and pr.status <> 'draft' and make_date(pr.year, pr.month, 1) >= p_a and make_date(pr.year, pr.month, 1) < p_b and public.rb_ok(e.branch_id) and public.rd_ok(e.id);
    if v >= 1 then r := r || jsonb_build_object('sec', 'hr', 'ar', 'العمل الإضافي', 'en', 'Overtime', 'v', round(v, 2), 'n', round(n, 1), 'nar', 'ساعة', 'nen', 'hours', 'url', '#/payroll', 'har', 'من مسيرات الرواتب', 'hen', 'from the payroll runs'); end if;
  end if;
  if public.module_on(p_company, 'finance') or public.module_on(p_company, 'sales') then
    select coalesce(sum(s.total - public.paid_on(s.id)), 0), count(*), coalesce(sum(s.total - public.paid_on(s.id)) filter (where s.due_date < t - 90), 0) into v, n, w
      from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and s.due_date < t and public.rb_ok(s.branch_id) and s.total - public.paid_on(s.id) > 0.005;
    if v >= 1 then r := r || jsonb_build_object('sec', 'fin', 'ar', 'أموال متأخرة عند العملاء', 'en', 'Money late with customers', 'v', round(v, 2), 'n', n, 'nar', 'فاتورة', 'nen', 'invoices', 'url', '#/dunning', 'har', 'المتبقي من الفواتير التي مضى استحقاقها', 'hen', 'what is left of invoices past due'); end if;
    if w >= 1 then r := r || jsonb_build_object('sec', 'fin', 'ar', 'منها أكثر من 90 يوما', 'en', 'Of it, over 90 days', 'v', round(w, 2), 'sub', true, 'url', '#/dunning', 'har', 'تحصيله أصعب كلما تأخر', 'hen', 'harder to collect the longer it waits'); end if;
  end if;
  if public.module_on(p_company, 'stock') then
    select coalesce(sum(x.value), 0), count(*) into v, n from public.pr_stock_raw(p_company) x where x.slow and x.value > 0;
    if v >= 1 then r := r || jsonb_build_object('sec', 'stock', 'ar', 'أموال مجمدة في مخزون راكد', 'en', 'Money tied up in slow stock', 'v', round(v, 2), 'n', n, 'nar', 'صنف', 'nen', 'items', 'url', '#/predict/stock', 'har', 'لم يُبع منه شيء منذ 90 يوما أو يكفي أكثر من سنة', 'hen', 'nothing sold for 90 days, or enough for over a year'); end if;
  end if;
  if whole and public.module_on(p_company, 'purch') then
    select coalesce(sum(o.total), 0), count(*) into v, n from public.purchase_orders o where o.company_id = p_company and o.status = 'open' and o.expected_date < t;
    if v >= 1 then r := r || jsonb_build_object('sec', 'purch', 'ar', 'طلبيات لم تصل في موعدها', 'en', 'Orders not arrived on time', 'v', round(v, 2), 'n', n, 'nar', 'أمر شراء', 'nen', 'orders', 'url', '#/porders', 'har', 'قيمة أوامر الشراء المفتوحة بعد موعد وصولها', 'hen', 'open purchase orders past their expected date'); end if;
  end if;
  if whole and public.module_on(p_company, 'proj') then
    select coalesce(sum(x.eac - x.budget), 0), count(*) into v, n from public.pr_projects_raw(p_company) x where x.budget > 0 and x.eac > x.budget;
    if v >= 1 then r := r || jsonb_build_object('sec', 'proj', 'ar', 'تجاوز متوقع لميزانيات المشاريع', 'en', 'Expected project overruns', 'v', round(v, 2), 'n', n, 'nar', 'مشروع', 'nen', 'projects', 'url', '#/predict/projects', 'har', 'التكلفة المتوقعة ناقص الميزانية', 'hen', 'expected cost minus budget'); end if;
  end if;
  return r;
end $$;
revoke all on function public.report_cost(uuid, date, date) from public, anon, authenticated;

-- ================= 4. how complete the data is =================
-- a department is asked about only when it normally records: the silence is measured against its own rhythm of the last 90 days
create or replace function public.report_fill(p_company uuid, p_last date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb := '[]'; x record; gap int; n int; m int; whole boolean := coalesce(nullif(current_setting('waad.rb', true), ''), '') = '' and coalesce(nullif(current_setting('waad.rd', true), ''), '') = '';
begin
  if not whole then return r; end if;
  for x in
    with d as (
      select 'sales' s, 'sales' md, 'فواتير البيع' ar, 'Sales invoices' en, '#/sales' url, date dd from public.sales_invoices where company_id = p_company and status <> 'void' and not is_opening and date > p_last - 90 and date <= p_last
      union all select 'fin', 'finance', 'سندات القبض والصرف', 'Receipts and payments', '#/payments', date from public.payments where company_id = p_company and date > p_last - 90 and date <= p_last
      union all select 'purch', 'purch', 'المشتريات', 'Purchases', '#/purchases', date from public.purchase_bills where company_id = p_company and status <> 'void' and not is_opening and date > p_last - 90 and date <= p_last
      union all select 'purch', 'purch', 'المشتريات', 'Purchases', '#/purchases', date from public.purchase_orders where company_id = p_company and status <> 'cancelled' and date > p_last - 90 and date <= p_last
      union all select 'stock', 'stock', 'حركات المخزون', 'Stock movements', '#/items', date from public.stock_moves where company_id = p_company and date > p_last - 90 and date <= p_last
      union all select 'hr', 'hr', 'الحضور', 'Attendance', '#/att', day from public.attendance where company_id = p_company and day > p_last - 90 and day <= p_last
      union all select 'proj', 'proj', 'ساعات المشاريع', 'Project hours', '#/projects', work_date from public.timesheets where company_id = p_company and work_date > p_last - 90 and work_date <= p_last
      union all select 'cs', 'sales', 'تذاكر العملاء', 'Customer tickets', '#/tickets', (created_at at time zone 'Asia/Riyadh')::date from public.service_tickets where company_id = p_company and created_at > (p_last - 90)::timestamptz)
    select s, md, ar, en, url, count(distinct dd) days, min(dd) first, max(dd) last from d where dd <= p_last group by 1, 2, 3, 4, 5 having count(distinct dd) >= 6 loop
    continue when not public.module_on(p_company, x.md);
    gap := p_last - x.last;
    n := greatest(5, ceil(3.0 * (x.last - x.first + 1) / x.days)::int);   -- three times its usual gap, five days at least (a weekend and a holiday are not silence)
    r := r || jsonb_build_object('sec', x.s, 'ar', x.ar, 'en', x.en, 'url', x.url, 'last', x.last, 'days', gap, 'ok', gap <= n, 'k', 'last');
  end loop;
  if public.module_on(p_company, 'hr') then
    select count(*) filter (where e.department_id is null or coalesce(e.national_id, '') = '' or coalesce(e.basic, 0) <= 0), count(*) into n, m from public.employees e where e.company_id = p_company and e.hire_date <= p_last and (e.end_date is null or e.end_date >= p_last);
    if m > 0 then r := r || jsonb_build_object('sec', 'hr', 'ar', 'ملفات الموظفين (القسم والهوية والراتب)', 'en', 'Staff files (department, ID, pay)', 'url', '#/employees', 'n', n, 'of', m, 'ok', n = 0, 'k', 'miss'); end if;
  end if;
  if public.module_on(p_company, 'stock') then
    select count(*) filter (where coalesce(i.reorder_level, 0) <= 0), count(*) into n, m from public.items i where i.company_id = p_company and i.type = 'stock' and i.active;
    if m >= 5 then r := r || jsonb_build_object('sec', 'stock', 'ar', 'أصناف بلا حد إعادة طلب', 'en', 'Items without a reorder level', 'url', '#/items', 'n', n, 'of', m, 'ok', n * 5 <= m, 'k', 'miss'); end if;
  end if;
  if public.module_on(p_company, 'finance') then
    select count(*) filter (where b.day < p_last - 30), count(*) into n, m from public.bank_lines b where b.company_id = p_company and b.status = 'open';
    if exists(select 1 from public.bank_lines b where b.company_id = p_company) then r := r || jsonb_build_object('sec', 'fin', 'ar', 'حركات بنكية لم تُطابق منذ أكثر من شهر', 'en', 'Bank lines not matched for over a month', 'url', '#/bankmatch', 'n', n, 'ok', n = 0, 'k', 'open'); end if;
  end if;
  return r;
end $$;
revoke all on function public.report_fill(uuid, date) from public, anon, authenticated;

-- ================= 5. a task from the report: an executive directive (0324) that remembers the figure it came from =================
alter table public.exec_directives add column if not exists rpt jsonb check (rpt is null or (jsonb_typeof(rpt) = 'object' and length(rpt::text) <= 1500));
create index if not exists exec_directives_rpt on public.exec_directives(company_id) where rpt is not null;
create or replace function public.report_task(p_company uuid, p jsonb, p_rpt jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid; s text := p_rpt->>'sec';
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if s is null or not (s = any(array['exec','forecast']) or public.sections_ok(p_company, array[s])) then raise exception 'اختيار غير صحيح' using errcode = '22023'; end if;
  v := public.dir_issue(p_company, p || jsonb_build_object('conf', 'normal'));   -- its own rules: who issues, whom, the deadline
  update public.exec_directives set rpt = jsonb_build_object('sec', s, 'about', left(coalesce(p_rpt->>'about', ''), 200), 'kind', left(coalesce(p_rpt->>'kind', ''), 10), 'from', left(coalesce(p_rpt->>'from', ''), 10), 'to', left(coalesce(p_rpt->>'to', ''), 10))
   where id = v and company_id = p_company;
  return v;
end $$;
revoke all on function public.report_task(uuid, jsonb, jsonb) from public, anon;
grant execute on function public.report_task(uuid, jsonb, jsonb) to authenticated;
-- open tasks, and those finished since the period began
create or replace function public.report_tasks(p_company uuid, p_a date) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('sec', x.rpt->>'sec', 'id', x.id, 'no', x.no, 'subject', x.subject, 'about', x.rpt->>'about', 'to', coalesce(e.full_name, d.name), 'due', x.due_on, 'status', x.status,
      'late', x.status in ('open','accepted') and x.due_on < public.riyadh_today(), 'done', (x.done_at at time zone 'Asia/Riyadh')::date) order by (x.status in ('open','accepted') and x.due_on < public.riyadh_today()) desc, x.status in ('done','closed'), x.due_on, x.no), '[]')
    from (select * from public.exec_directives z where z.company_id = p_company and z.rpt is not null and z.conf = 'normal' and (z.status in ('open','accepted') or (z.status in ('done','closed') and z.done_at >= p_a::timestamp at time zone 'Asia/Riyadh')) order by z.due_on limit 60) x
    left join public.employees e on e.id = x.to_emp left join public.departments d on d.id = x.to_dept $$;
revoke all on function public.report_tasks(uuid, date) from public, anon, authenticated;

-- ================= 6. the manager's comment on his department's figures =================
create table if not exists public.report_notes (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  section text not null check (length(section) <= 50),
  kind text not null check (kind in ('day','week','month','quarter','half','year')),
  from_date date not null,
  body text check (body is null or length(body) <= 1500),      -- null = taken back
  by_user uuid default auth.uid(), by_name text check (length(by_name) <= 150),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (company_id, section, kind, from_date)
);
alter table public.report_notes enable row level security;     -- read and written through the functions below
revoke all on public.report_notes from public, anon, authenticated;
-- the sections I comment on: those whose report the owner sends me (the whole company's, not one branch's); the owner and admins all of them
create or replace function public.report_note_secs(p_company uuid) returns text[]
language sql stable security definer set search_path = public as $$
  select case when not coalesce(public.is_member(p_company), false) then '{}'::text[]
              when coalesce(public.has_role(p_company, array['owner','admin']), false) then public.report_section_keys() || coalesce((select array_agg('d:' || o.id) from public.own_depts(p_company) o), '{}')
              else coalesce((select r.sections from public.report_recipients r where r.company_id = p_company and r.user_id = (select auth.uid()) and r.active and r.branch_id is null and r.dept_id is null), '{}') end $$;
create or replace function public.report_note_save(p_company uuid, p_section text, p_kind text, p_from date, p_body text) returns void
language plpgsql security definer set search_path = public as $$
declare a date; nm text; b text := nullif(btrim(coalesce(p_body, '')), '');
begin
  if not coalesce(p_section = any(public.report_note_secs(p_company)), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_kind is null or p_kind not in ('day','week','month','quarter','half','year') or p_from is null or p_from > public.riyadh_today() then raise exception 'فترة غير صحيحة' using errcode = '22023'; end if;
  if length(b) > 1500 then raise exception 'التعليق حتى 1500 حرف' using errcode = '22023'; end if;
  select coalesce(e.full_name, u.email::text) into nm from auth.users u left join public.members m on m.user_id = u.id and m.company_id = p_company left join public.employees e on e.id = m.employee_id where u.id = (select auth.uid());
  insert into public.report_notes(company_id, section, kind, from_date, body, by_user, by_name) values (p_company, p_section, p_kind, p_from, b, (select auth.uid()), left(nm, 150))
  on conflict (company_id, section, kind, from_date) do update set body = excluded.body, by_user = excluded.by_user, by_name = excluded.by_name, updated_at = now();
end $$;
create or replace function public.report_notes_of(p_company uuid, p_kind text, p_a date) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('sec', section, 'body', body, 'by', by_name, 'at', (updated_at at time zone 'Asia/Riyadh')::date) order by section), '[]')
    from public.report_notes where company_id = p_company and kind = p_kind and from_date = p_a and body is not null $$;
revoke all on function public.report_notes_of(uuid, text, date) from public, anon, authenticated;
revoke all on function public.report_note_secs(uuid), public.report_note_save(uuid, text, text, date, text) from public, anon;
grant execute on function public.report_note_secs(uuid), public.report_note_save(uuid, text, text, date, text) to authenticated;
-- the reminder: from two days before a month (quarter, half, year) ends, so the comment is in the report when it leaves at midnight
create or replace function public.report_note_waits() returns table(company_id uuid, user_id uuid, kind text, from_date date, end_date date, sections text[])
language sql stable security definer set search_path = public as $$
  with t as (select public.riyadh_today() d),
  p as (select c.id, v.kind, (public.report_periods_fy(t.d + 3, coalesce(c.fy_end_month, 12))) x, v.kind k, t.d from public.companies c cross join t cross join (values ('month'),('quarter'),('half'),('year')) v(kind)
         where t.d >= (date_trunc('month', t.d) + interval '1 month - 3 days')::date),
  q as (select p.id, p.k, p.d, (p.x).kind xk, (p.x).from_date f, (p.x).to_date e from p)
  select q.id, r.user_id, q.k, q.f, q.e, r.sections from q join public.report_recipients r on r.company_id = q.id and r.active and q.k = any(r.kinds) and r.branch_id is null and r.dept_id is null and not 'exec' = any(r.sections)
    join public.members m on m.company_id = q.id and m.user_id = r.user_id and public.member_live(m.employee_id, m.role)
   where q.xk = q.k and q.e >= q.d and not exists(select 1 from public.report_notes n where n.company_id = q.id and n.kind = q.k and n.from_date = q.f and n.section = any(r.sections) and n.body is not null) $$;
revoke all on function public.report_note_waits() from public, anon, authenticated;
create or replace function public.report_note_bell(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('kind', w.kind, 'from', w.from_date, 'to', w.end_date, 'sec', w.sections[1])), '[]') from public.report_note_waits() w
   where w.company_id = p_company and w.user_id = (select auth.uid()) and coalesce(public.is_member(p_company), false) $$;
revoke all on function public.report_note_bell(uuid) from public, anon;
grant execute on function public.report_note_bell(uuid) to authenticated;

-- ================= 7. who opened his report =================
-- the recipient's own copy counts his openings (views, last_view_at of 0333, until now for outside links only)
create or replace function public.report_opened(p_company uuid, p_kind text, p_from date) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.report_copies c set views = views + 1, last_view_at = now()
   where c.company_id = p_company and c.user_id = (select auth.uid()) and c.kind = p_kind and c.from_date = p_from and c.status = 'sent' and (c.last_view_at is null or c.last_view_at < now() - interval '10 minutes');
end $$;
revoke all on function public.report_opened(uuid, text, date) from public, anon;
grant execute on function public.report_opened(uuid, text, date) to authenticated;
-- the last three months: each recipient's reports sent, opened, and the last time
create or replace function public.report_opens(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(x order by (x->>'opened')::numeric / (x->>'sent')::numeric, x->>'name'), '[]') from (
    select jsonb_build_object('user_id', c.user_id, 'name', max(c.name), 'sent', count(*), 'opened', count(*) filter (where c.views > 0), 'last', max(c.last_view_at)) x
      from public.report_copies c where c.company_id = p_company and c.to_kind = 'member' and c.status = 'sent' and c.sent_at > now() - interval '90 days' group by c.user_id) z);
end $$;
revoke all on function public.report_opens(uuid) from public, anon;
grant execute on function public.report_opens(uuid) to authenticated;

-- ================= 8. an alert when a figure passes the limit the owner sets =================
create table if not exists public.metric_alerts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  metric text not null, op text not null check (op in ('below','above')), lim numeric(16,2) not null,
  branch_id uuid references public.branches(id) on delete set null,
  users uuid[] not null default '{}',                          -- who is told beside the owner
  active boolean not null default true,
  last_value numeric(16,2), last_at timestamptz, hit_at timestamptz,   -- hit_at: since when the limit is passed; null = within it
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists metric_alerts_co on public.metric_alerts(company_id) where active;
create index if not exists metric_alerts_branch_fk on public.metric_alerts(branch_id);
alter table public.metric_alerts enable row level security; revoke all on public.metric_alerts from public, anon, authenticated;
create or replace function public.metric_alert_keys() returns text[] language sql immutable set search_path = public as $$
  select public.kpi_dash_metrics() || array['overdue_ar','overdue_ap','cash_months','net_margin','payroll_ratio','top_customer','sales_growth','turnover','absence','docs_expired','contracts_expiring','tickets_open','it_overdue','qc_reject','slow_stock','legal_claims'] $$;
create or replace function public.metric_alert_value(p_company uuid, p_metric text, p_branch uuid) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare t date := public.riyadh_today();
begin   -- a figure that adds up is read from the first of the month; the others as they stand now
  if p_metric = any(public.kpi_dash_metrics()) then return public.kpi_actual_sys(p_company, p_metric, date_trunc('month', t)::date, t, p_branch, null); end if;
  return public.kri_metric(p_company, p_metric);
exception when others then return null;
end $$;
create or replace function public.metric_alert_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid; m text := p->>'metric'; b uuid := nullif(p->>'branch_id', '')::uuid; us uuid[]; val numeric; l numeric := nullif(p->>'lim', '')::numeric; o text := p->>'op'; act boolean := coalesce((p->>'active')::boolean, true);
begin
  perform public.require_role(p_company, array['owner','admin']);
  if m is null or not m = any(public.metric_alert_keys()) then raise exception 'مقياس غير معروف' using errcode = '22023'; end if;
  if l is null then raise exception 'اكتب الحد' using errcode = '22023'; end if;
  if o is null or o not in ('below','above') then raise exception 'اختيار غير صحيح' using errcode = '22023'; end if;
  if b is not null and (not m = any(public.kpi_dash_metrics()) or not exists(select 1 from public.branches where id = b and company_id = p_company)) then raise exception 'فرع غير صحيح' using errcode = '22023'; end if;
  us := array(select distinct x::uuid from jsonb_array_elements_text(coalesce(p->'users', '[]')) x);
  if cardinality(us) > 20 or exists(select 1 from unnest(us) u where not exists(select 1 from public.members mm where mm.company_id = p_company and mm.user_id = u)) then raise exception 'المستخدم ليس من المنشأة' using errcode = '22023'; end if;
  if p_id is null and (select count(*) from public.metric_alerts where company_id = p_company and active) >= 30 then raise exception 'حتى 30 تنبيها لكل منشأة' using errcode = '22023'; end if;
  val := public.metric_alert_value(p_company, m, b);
  if p_id is null then
    insert into public.metric_alerts(company_id, metric, op, lim, branch_id, users, active) values (p_company, m, o, l, b, us, act) returning id into v;
  else
    update public.metric_alerts set metric = m, op = o, lim = l, branch_id = b, users = us, active = act, hit_at = null where id = p_id and company_id = p_company returning id into v;
    if v is null then raise exception 'التنبيه غير موجود' using errcode = 'P0002'; end if;
  end if;
  update public.metric_alerts set last_value = round(val, 2), last_at = now(), hit_at = case when act and val is not null and case o when 'below' then val < l else val > l end then now() end where id = v and company_id = p_company;
  return v;
end $$;
create or replace function public.metric_alert_list(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(to_jsonb(a) - 'company_id' - 'created_by' || jsonb_build_object('branch', (select b.name from public.branches b where b.id = a.branch_id)) order by a.active desc, a.hit_at desc nulls last, a.created_at), '[]') from public.metric_alerts a where a.company_id = p_company);
end $$;
-- every run of the notify job: each limit is read again at most once an hour; it speaks once when passed, and again only after going back within it
create or replace function public.metric_alert_scan() returns int
language plpgsql security definer set search_path = public as $$
declare a record; v numeric; h boolean; n int := 0;
begin
  for a in select x.* from public.metric_alerts x join public.company_subscriptions s on s.company_id = x.company_id where x.active and s.status in ('trial','active') and (x.last_at is null or x.last_at < now() - interval '50 minutes') order by x.last_at nulls first limit 300 loop
    v := public.metric_alert_value(a.company_id, a.metric, a.branch_id);
    h := v is not null and case a.op when 'below' then v < a.lim else v > a.lim end;
    update public.metric_alerts set last_value = coalesce(round(v, 2), last_value), last_at = now(), hit_at = case when v is null then hit_at when h then coalesce(hit_at, now()) end where id = a.id and company_id = a.company_id;
    if h and a.hit_at is null then n := n + 1; end if;
  end loop;
  return n;
end $$;
create or replace function public.metric_alert_bell(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'metric', a.metric, 'op', a.op, 'lim', a.lim, 'v', a.last_value, 'at', a.hit_at, 'branch', (select b.name from public.branches b where b.id = a.branch_id)) order by a.hit_at desc), '[]')
    from public.metric_alerts a where a.company_id = p_company and a.active and a.hit_at is not null and coalesce(public.is_member(p_company), false)
     and (coalesce(public.has_role(p_company, array['owner','admin']), false) or (select auth.uid()) = any(a.users)) $$;
create or replace function public.metric_ar(p text) returns text language sql immutable set search_path = public as $$
  select coalesce(('{"d_sales":"المبيعات","d_net_sales":"صافي المبيعات","d_profit":"صافي الربح","d_collections":"المحصّل","d_expenses":"المصروفات","d_purchases":"المشتريات","d_payroll":"تكلفة الرواتب","d_new_hires":"موظفون جدد","d_headcount":"عدد الموظفين","d_saudization":"نسبة نطاقات","d_receivables":"المستحق على العملاء","d_payables":"المستحق للموردين","d_cash":"رصيد الصندوق والبنك","d_overdue":"فواتير متأخرة","d_stock_value":"قيمة المخزون","d_low_stock":"أصناف تحت حد الطلب","d_open_tickets":"تذاكر مفتوحة","d_gross_margin":"هامش الربح المجمل","d_wps_on_time":"الرواتب في موعدها","overdue_ar":"متأخرات العملاء","overdue_ap":"متأخرات الموردين","cash_months":"أشهر تغطيها السيولة","net_margin":"هامش صافي الربح","payroll_ratio":"الرواتب من الإيرادات","top_customer":"حصة أكبر عميل","sales_growth":"نمو المبيعات","turnover":"معدل الدوران","absence":"نسبة الغياب","docs_expired":"مستندات منتهية","contracts_expiring":"عقود تنتهي قريبا","tickets_open":"تذاكر مفتوحة","it_overdue":"تذاكر تقنية متأخرة","qc_reject":"نسبة رفض الجودة","slow_stock":"أصناف راكدة","legal_claims":"مطالبات قضائية"}'::jsonb)->>p, p) $$;
create or replace function public.report_push_due() returns table(user_id uuid, key text, title text, body text, url text)
language sql stable security definer set search_path = public as $$
  with ev as (
    select w.u, 'lim:' || a.id || ':' || extract(epoch from a.hit_at)::bigint k, 'تجاوز حد: ' || public.metric_ar(a.metric) t,
           'الآن ' || trim(to_char(a.last_value, 'FM999,999,999,990.##'), '.') || ' والحد ' || trim(to_char(a.lim, 'FM999,999,999,990.##'), '.') b, '#/limits' l
      from public.metric_alerts a cross join lateral (select m.user_id u from public.members m where m.company_id = a.company_id and public.member_live(m.employee_id, m.role) and (m.role = 'owner' or m.user_id = any(a.users))) w
     where a.active and a.hit_at > now() - interval '2 days'
    union all
    select w.user_id, 'rnote:' || w.company_id || ':' || w.kind || ':' || w.from_date, 'اكتب تعليقك على تقرير قسمك', 'سطران يشرحان أرقام الفترة قبل أن يصل التقرير للإدارة', '#/report?k=' || w.kind || '&f=' || w.from_date || '&t=' || w.end_date from public.report_note_waits() w)
  select distinct on (ev.u, ev.k) ev.u, ev.k, ev.t, ev.b, ev.l from ev join public.push_receivers p on p.user_id = ev.u where not exists(select 1 from public.push_sent x where x.user_id = ev.u and x.key = ev.k) $$;
revoke all on function public.metric_alert_value(uuid, text, uuid), public.metric_alert_scan(), public.report_push_due(), public.metric_ar(text), public.metric_alert_keys() from public, anon, authenticated;
grant execute on function public.metric_alert_scan(), public.report_push_due() to service_role;
revoke all on function public.metric_alert_save(uuid, uuid, jsonb), public.metric_alert_list(uuid), public.metric_alert_bell(uuid) from public, anon;
grant execute on function public.metric_alert_save(uuid, uuid, jsonb), public.metric_alert_list(uuid), public.metric_alert_bell(uuid) to authenticated;

-- ================= 9. SWOT =================
create table if not exists public.swot_items (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  section text not null default 'exec' check (length(section) <= 50),       -- exec = the whole company, else a department
  quad text not null check (quad in ('s','w','o','t','so','wo','st','wt')),  -- the four quadrants, and the strategies built on two of them
  body text not null check (length(btrim(body)) between 3 and 300), body_en text check (length(body_en) <= 300),
  weight int not null default 2 check (weight between 1 and 3),
  auto_key text check (length(auto_key) <= 40), as_of date not null default public.riyadh_today(),
  status text not null default 'active' check (status in ('active','archived','hidden')),   -- hidden = a suggestion turned down
  directive_id uuid references public.exec_directives(id) on delete set null,
  by_user uuid default auth.uid(), by_name text check (length(by_name) <= 150),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists swot_items_co on public.swot_items(company_id, status);
create unique index if not exists swot_items_auto on public.swot_items(company_id, auto_key) where auto_key is not null and status in ('active','hidden');
create index if not exists swot_items_directive_fk on public.swot_items(directive_id);
alter table public.swot_items enable row level security; revoke all on public.swot_items from public, anon, authenticated;

-- points Waad reads in the company's own figures: suggestions with the figure in them, never facts about the market
create or replace function public.swot_suggest(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb := '[]'; t date := public.riyadh_today(); v numeric; w numeric; n int; tg jsonb; x record; f boolean := public.module_on(p_company, 'finance'); s boolean := public.module_on(p_company, 'sales'); h boolean := public.module_on(p_company, 'hr'); k boolean := public.module_on(p_company, 'stock'); staff int; m text;
begin
  select coalesce(kpi_targets, '{}') into tg from public.companies where id = p_company;
  m := '#,###,##0';
  if s then
    v := public.kri_metric(p_company, 'sales_growth');
    if v >= 10 then r := r || jsonb_build_object('key', 'growth', 'quad', 's', 'sec', 'sales', 'ar', format('المبيعات نمت %s%% عن نفس الفترة من العام الماضي (آخر 90 يوما)', round(v)), 'en', format('Sales grew %s%% on the same 90 days last year', round(v)), 'url', '#/dash/sales');
    elsif v <= -10 then r := r || jsonb_build_object('key', 'drop', 'quad', 'w', 'sec', 'sales', 'ar', format('المبيعات نزلت %s%% عن نفس الفترة من العام الماضي (آخر 90 يوما)', round(-v)), 'en', format('Sales fell %s%% on the same 90 days last year', round(-v)), 'url', '#/dash/sales'); end if;
    select count(distinct party_id) into n from public.sales_invoices where company_id = p_company and status = 'posted' and date > t - 365;
    v := public.kri_metric(p_company, 'top_customer'); w := coalesce((tg->>'top_customer')::numeric, 30);
    if n >= 3 and v > w then r := r || jsonb_build_object('key', 'top_customer', 'quad', 't', 'sec', 'sales', 'ar', format('الاعتماد على عميل واحد: %s%% من مبيعات السنة', round(v)), 'en', format('One customer brings %s%% of the year''s sales', round(v)), 'url', '#/dash/sales');
    elsif n >= 10 and v <= w / 2 then r := r || jsonb_build_object('key', 'spread', 'quad', 's', 'sec', 'sales', 'ar', format('قاعدة عملاء متنوعة: أكبر عميل %s%% فقط من المبيعات', round(v)), 'en', format('A spread customer base: the largest is only %s%% of sales', round(v)), 'url', '#/dash/sales'); end if;
    select count(*), coalesce(sum(total), 0) into n, v from public.sales_orders where company_id = p_company and kind = 'quote' and status = 'open' and (valid_until is null or valid_until >= t);
    if n > 0 then r := r || jsonb_build_object('key', 'quotes', 'quad', 'o', 'sec', 'sales', 'ar', format('عروض أسعار مفتوحة: %s بقيمة %s ريال', n, trim(to_char(v, 'FM999,999,999,990'))), 'en', format('%s open quotes worth SAR %s', n, trim(to_char(v, 'FM999,999,999,990'))), 'url', '#/quotes'); end if;
    select count(*), coalesce(sum(value), 0) into n, v from public.crm_leads where company_id = p_company and stage not in ('won','lost');
    if n > 0 and v > 0 then r := r || jsonb_build_object('key', 'pipeline', 'quad', 'o', 'sec', 'sales', 'ar', format('فرص بيع قائمة: %s بقيمة %s ريال', n, trim(to_char(v, 'FM999,999,999,990'))), 'en', format('%s open deals worth SAR %s', n, trim(to_char(v, 'FM999,999,999,990'))), 'url', '#/crm'); end if;
    select i.name, sum(l.amount) filter (where si.date > t - 90) c, sum(l.amount) filter (where si.date <= t - 90) p into x from public.sales_invoice_lines l join public.sales_invoices si on si.id = l.invoice_id join public.items i on i.id = l.item_id
      where si.company_id = p_company and si.status = 'posted' and si.date > t - 180 group by i.name having coalesce(sum(l.amount) filter (where si.date <= t - 90), 0) > 0 and sum(l.amount) filter (where si.date > t - 90) >= 1.2 * sum(l.amount) filter (where si.date <= t - 90)
      order by sum(l.amount) filter (where si.date > t - 90) - sum(l.amount) filter (where si.date <= t - 90) desc limit 1;
    if x.name is not null then r := r || jsonb_build_object('key', 'rising', 'quad', 'o', 'sec', 'sales', 'ar', format('طلب متزايد على «%s»: زاد %s%% في آخر 90 يوما', left(x.name, 80), round(100 * (x.c - x.p) / x.p)), 'en', format('Growing demand for «%s»: up %s%% in 90 days', left(x.name, 80), round(100 * (x.c - x.p) / x.p)), 'url', '#/dash/sales'); end if;
    begin select count(*) into n from public.pr_buying_raw(p_company) b where b.risk = 'high'; exception when others then n := 0; end;
    if n > 0 then r := r || jsonb_build_object('key', 'stopped', 'quad', 't', 'sec', 'sales', 'ar', format('عملاء توقفوا عن الشراء المعتاد: %s', n), 'en', format('%s customers stopped their usual buying', n), 'url', '#/predict/sales'); end if;
  end if;
  if f then
    v := public.kri_metric(p_company, 'net_margin');
    if v >= 10 then r := r || jsonb_build_object('key', 'margin', 'quad', 's', 'sec', 'fin', 'ar', format('هامش صافي ربح %s%% في آخر 12 شهرا', round(v, 1)), 'en', format('A net margin of %s%% over 12 months', round(v, 1)), 'url', '#/dash/finance');
    elsif v < 0 then r := r || jsonb_build_object('key', 'loss', 'quad', 'w', 'sec', 'fin', 'ar', format('المصروفات أعلى من الإيرادات في آخر 12 شهرا (%s%%)', round(v, 1)), 'en', format('Expenses above revenue over 12 months (%s%%)', round(v, 1)), 'url', '#/dash/finance'); end if;
    v := public.kri_metric(p_company, 'cash_months');
    if v >= 4 then r := r || jsonb_build_object('key', 'cash_good', 'quad', 's', 'sec', 'fin', 'ar', format('السيولة تغطي %s أشهر من المدفوعات', round(v, 1)), 'en', format('Cash covers %s months of payments', round(v, 1)), 'url', '#/predict/finance');
    elsif v < 1.5 then r := r || jsonb_build_object('key', 'cash_low', 'quad', 't', 'sec', 'fin', 'ar', format('السيولة تغطي %s شهر فقط من المدفوعات', round(greatest(v, 0), 1)), 'en', format('Cash covers only %s months of payments', round(greatest(v, 0), 1)), 'url', '#/predict/finance'); end if;
    v := public.kri_metric(p_company, 'overdue_ar'); w := public.kpi_actual_sys(p_company, 'd_receivables', t, t, null, null);
    if w > 0 and v > w * 0.25 then r := r || jsonb_build_object('key', 'overdue', 'quad', 'w', 'sec', 'fin', 'ar', format('%s%% من مستحقات العملاء متأخرة عن موعدها', least(round(100 * v / w), 100)), 'en', format('%s%% of receivables are past due', least(round(100 * v / w), 100)), 'url', '#/dunning');
    elsif w > 0 and v <= w * 0.05 then r := r || jsonb_build_object('key', 'collect', 'quad', 's', 'sec', 'fin', 'ar', 'تحصيل منتظم: المتأخر على العملاء لا يتجاوز 5%', 'en', 'Steady collection: under 5% of receivables are late', 'url', '#/dunning'); end if;
    v := public.kri_metric(p_company, 'payroll_ratio'); w := coalesce((tg->>'payroll_ratio')::numeric, 40);
    if v > w then r := r || jsonb_build_object('key', 'payroll', 'quad', 'w', 'sec', 'fin', 'ar', format('الرواتب %s%% من الإيرادات، والحد الذي وضعته المنشأة %s%%', round(v), round(w)), 'en', format('Payroll takes %s%% of revenue against the company''s limit of %s%%', round(v), round(w)), 'url', '#/dash/finance'); end if;
  end if;
  if public.module_on(p_company, 'purch') then
    select p.name, 100 * sum(b.subtotal) / nullif((select sum(z.subtotal) from public.purchase_bills z where z.company_id = p_company and z.status = 'posted' and z.date > t - 365), 0) sh into x
      from public.purchase_bills b join public.parties p on p.id = b.party_id where b.company_id = p_company and b.status = 'posted' and b.date > t - 365 group by p.name order by sum(b.subtotal) desc limit 1;
    if x.sh > 50 and (select count(distinct party_id) from public.purchase_bills where company_id = p_company and status = 'posted' and date > t - 365) >= 2 then
      r := r || jsonb_build_object('key', 'supplier', 'quad', 't', 'sec', 'purch', 'ar', format('الاعتماد على مورد واحد: %s%% من المشتريات من «%s»', round(x.sh), left(x.name, 80)), 'en', format('One supplier, «%s», provides %s%% of purchases', left(x.name, 80), round(x.sh)), 'url', '#/dash/supply'); end if;
  end if;
  if k then
    select coalesce(sum(z.value), 0), coalesce(sum(z.value) filter (where z.slow), 0) into v, w from public.pr_stock_raw(p_company) z;
    if v > 0 and w >= 0.2 * v then r := r || jsonb_build_object('key', 'slow', 'quad', 'w', 'sec', 'stock', 'ar', format('%s%% من قيمة المخزون راكدة', round(100 * w / v)), 'en', format('%s%% of the stock value is slow-moving', round(100 * w / v)), 'url', '#/predict/stock'); end if;
  end if;
  if h then
    select count(*) into staff from public.employees where company_id = p_company and hire_date <= t and (end_date is null or end_date > t);
    v := public.kri_metric(p_company, 'turnover'); w := coalesce((tg->>'turnover')::numeric, 10);
    if staff >= 5 and v > w then r := r || jsonb_build_object('key', 'turnover', 'quad', 'w', 'sec', 'hr', 'ar', format('دوران الموظفين %s%% في السنة', round(v)), 'en', format('Staff turnover of %s%% a year', round(v)), 'url', '#/dash/hr');
    elsif staff >= 10 and v <= w / 2 then r := r || jsonb_build_object('key', 'stable', 'quad', 's', 'sec', 'hr', 'ar', format('فريق مستقر: الدوران %s%% في السنة', round(v)), 'en', format('A stable team: %s%% turnover a year', round(v)), 'url', '#/dash/hr'); end if;
    n := public.kri_metric(p_company, 'docs_expired');
    if n > 0 then r := r || jsonb_build_object('key', 'docs', 'quad', 'w', 'sec', 'hr', 'ar', format('مستندات منتهية لم تُجدد: %s', n), 'en', format('%s expired documents not renewed', n), 'url', '#/docs'); end if;
  end if;
  select count(*) into n from public.agreements where company_id = p_company and status = 'active' and direction = 'sale' and end_date between t and t + 60;
  if n > 0 then r := r || jsonb_build_object('key', 'contracts', 'quad', 't', 'sec', 'legal', 'ar', format('عقود عملاء تنتهي خلال 60 يوما: %s', n), 'en', format('%s customer contracts end within 60 days', n), 'url', '#/agreements'); end if;
  v := public.kri_metric(p_company, 'legal_claims');
  if v > 0 then r := r || jsonb_build_object('key', 'claims', 'quad', 't', 'sec', 'legal', 'ar', format('مطالبات قضائية على المنشأة بقيمة %s ريال', trim(to_char(v, 'FM999,999,999,990'))), 'en', format('Legal claims against the company of SAR %s', trim(to_char(v, 'FM999,999,999,990'))), 'url', '#/legal'); end if;
  return r;
end $$;
revoke all on function public.swot_suggest(uuid) from public, anon, authenticated;

create or replace function public.swot_board(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare secs text[] := public.report_note_secs(p_company); full_ boolean := coalesce(public.has_role(p_company, array['owner','admin']), false);
begin
  if cardinality(secs) = 0 then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('manage', full_, 'sections', to_jsonb(secs),
    'items', (select coalesce(jsonb_agg(to_jsonb(i) - 'company_id' - 'by_user' || jsonb_build_object('mine', full_ or i.by_user = (select auth.uid()), 'task', (select jsonb_build_object('status', d.status, 'due', d.due_on, 'no', d.no) from public.exec_directives d where d.id = i.directive_id)) order by i.weight desc, i.created_at), '[]')
                from public.swot_items i where i.company_id = p_company and i.status = 'active' and (full_ or i.section = any(secs))),
    'suggest', (select coalesce(jsonb_agg(z), '[]') from jsonb_array_elements(public.swot_suggest(p_company)) z where (full_ or z->>'sec' = any(secs))
                 and not exists(select 1 from public.swot_items i where i.company_id = p_company and i.auto_key = z->>'key' and i.status in ('active','hidden') and (i.status = 'active' or i.updated_at > now() - interval '90 days'))));
end $$;
create or replace function public.swot_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid; full_ boolean := coalesce(public.has_role(p_company, array['owner','admin']), false); s text := coalesce(nullif(p->>'section', ''), 'exec'); q text := p->>'quad'; st text := coalesce(nullif(p->>'status', ''), 'active'); nm text; k text := nullif(p->>'auto_key', ''); sg jsonb; dr uuid := nullif(p->>'directive_id', '')::uuid;
begin
  if not coalesce(s = any(public.report_note_secs(p_company)), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if q is null or q not in ('s','w','o','t','so','wo','st','wt') or st not in ('active','archived','hidden') then raise exception 'اختيار غير صحيح' using errcode = '22023'; end if;
  if length(btrim(coalesce(p->>'body', ''))) not between 3 and 300 then raise exception 'اكتب النقطة في 300 حرف أو أقل' using errcode = '22023'; end if;
  if dr is not null and not exists(select 1 from public.exec_directives where id = dr and company_id = p_company and rpt is not null) then raise exception 'المهمة غير موجودة' using errcode = 'P0002'; end if;
  select coalesce(e.full_name, u.email::text) into nm from auth.users u left join public.members m on m.user_id = u.id and m.company_id = p_company left join public.employees e on e.id = m.employee_id where u.id = (select auth.uid());
  if p_id is null then
    if (select count(*) from public.swot_items where company_id = p_company and status = 'active') >= 200 then raise exception 'حتى 200 نقطة. أرشف القديم أولا' using errcode = '22023'; end if;
    -- a suggestion taken or turned down: turned down before and gone stale, its old row gives way
    if k is not null then update public.swot_items set status = 'archived', updated_at = now() where company_id = p_company and auto_key = k and status = 'hidden'; end if;
    insert into public.swot_items(company_id, section, quad, body, body_en, weight, auto_key, status, directive_id, by_name)
    values (p_company, s, q, btrim(p->>'body'), nullif(btrim(coalesce(p->>'body_en', '')), ''), coalesce(nullif(p->>'weight', '')::int, 2), k, st, dr, left(nm, 150)) returning id into v;
  else
    update public.swot_items i set section = s, quad = q, body_en = case when btrim(p->>'body') = i.body then i.body_en else nullif(btrim(coalesce(p->>'body_en', '')), '') end, body = btrim(p->>'body'), weight = coalesce(nullif(p->>'weight', '')::int, i.weight), status = st, directive_id = coalesce(dr, i.directive_id), updated_at = now()
     where i.id = p_id and i.company_id = p_company and (full_ or i.by_user = (select auth.uid())) returning i.id into v;
    if v is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  end if;
  return v;
end $$;
revoke all on function public.swot_board(uuid), public.swot_save(uuid, uuid, jsonb) from public, anon;
grant execute on function public.swot_board(uuid), public.swot_save(uuid, uuid, jsonb) to authenticated;
-- the reports' page: what the company approved, and beside it what its figures suggest (marked as a suggestion)
create or replace function public.report_swot(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce((select jsonb_agg(jsonb_build_object('sec', i.section, 'quad', i.quad, 'ar', i.body, 'en', coalesce(i.body_en, i.body), 'w', i.weight) order by i.weight desc, i.created_at) from public.swot_items i where i.company_id = p_company and i.status = 'active'), '[]')
      || coalesce((select jsonb_agg(jsonb_build_object('sec', z->>'sec', 'quad', z->>'quad', 'ar', z->>'ar', 'en', z->>'en', 'w', 1, 'auto', true)) from jsonb_array_elements(public.swot_suggest(p_company)) z
                    where not exists(select 1 from public.swot_items i where i.company_id = p_company and i.auto_key = z->>'key' and i.status in ('active','hidden'))), '[]') $$;
revoke all on function public.report_swot(uuid) from public, anon, authenticated;

-- ================= 9b. a marketing department answers for its campaigns and the customers they bring; attendance is HR's and has no place in it (owner 2026-12-24) =================
create or replace function public.is_marketing(p_name text, p_name_en text) returns boolean language sql immutable set search_path = public as $$
  select coalesce(p_name, '') ~ '(تسويق|الدعاية|الإعلان)' or coalesce(p_name_en, '') ~* 'marketing' $$;
create or replace function public.marketing_figs(p_company uuid, p_a date, p_b date, p_pa date, p_pb date) returns jsonb
language sql stable security definer set search_path = public as $$
  with l as (select count(*) filter (where d >= p_a and d < p_b) n, count(*) filter (where d >= p_pa and d < p_pb) np, count(*) filter (where stage = 'won' and c >= p_a and c < p_b) w, count(*) filter (where stage = 'won' and c >= p_pa and c < p_pb) wp,
                    count(*) filter (where stage = 'new' and d < public.riyadh_today() - 3) o, max(public.riyadh_today() - d) filter (where stage = 'new' and d < public.riyadh_today() - 3) oo
               from (select stage, (created_at at time zone 'Asia/Riyadh')::date d, (closed_at at time zone 'Asia/Riyadh')::date c from public.crm_leads where company_id = p_company) z),
  m as (select count(*) n, coalesce(sum(spent), 0) s, count(*) filter (where budget > 0 and spent > budget) ov, count(*) filter (where end_date < public.riyadh_today()) en, max(public.riyadh_today() - end_date) filter (where end_date < public.riyadh_today()) eno,
               (select count(*) from public.crm_leads x where x.company_id = p_company and x.campaign_id in (select id from public.marketing_campaigns where company_id = p_company and status = 'active')) lc
          from public.marketing_campaigns where company_id = p_company and status = 'active')
  select public.rpt_sec(array[public.rpt_k('عملاء محتملون جدد', 'New leads', '#/crm', l.n, l.np), public.rpt_k('تحولوا إلى عملاء', 'Became customers', '#/crm', l.w, l.wp), public.rpt_k('حملات نشطة', 'Active campaigns', '#/marketing', m.n), public.rpt_k('صُرف على الحملات النشطة', 'Spent on active campaigns', '#/marketing', m.s, null, true)]
      || case when m.lc > 0 and m.s > 0 then array[public.rpt_k('تكلفة العميل المحتمل', 'Cost per lead', '#/marketing', round(m.s / m.lc, 2), null, true)] else '{}'::jsonb[] end,
    array[public.rpt_t(2, 'حملات تجاوزت ميزانيتها', 'Campaigns over their budget', '#/marketing', m.ov), public.rpt_t(1, 'حملات انتهى موعدها ولم تُغلق', 'Campaigns past their end date, still open', '#/marketing', m.en, m.eno), public.rpt_t(2, 'عملاء محتملون لم يتواصل معهم أحد منذ أكثر من 3 أيام', 'Leads nobody contacted for over 3 days', '#/crm', l.o, l.oo)])
    -- each campaign and advertisement running in the period: its channel, budget, spending and what it brought (as on the campaigns screen)
    || jsonb_build_object('camps', (select coalesce(jsonb_agg(jsonb_build_object('id', z.id, 'name', z.name, 'ch', z.channel,
          'ar', ('{"social":"وسائل التواصل","google":"إعلانات جوجل","email":"البريد الإلكتروني","sms":"رسائل نصية","event":"فعالية/معرض","print":"مطبوعات","referral":"توصيات","influencer":"مؤثرون","other":"أخرى"}'::jsonb)->>z.channel,
          'en', ('{"social":"Social media","google":"Google ads","email":"E-mail","sms":"SMS","event":"Event / exhibition","print":"Print","referral":"Referrals","influencer":"Influencers","other":"Other"}'::jsonb)->>z.channel,
          'budget', z.budget, 'spent', z.spent, 'end', z.end_date, 'leads', z.lc, 'won', z.wc, 'rev', z.rv, 'cpl', case when z.lc > 0 and z.spent > 0 then round(z.spent / z.lc, 2) end) order by z.spent desc, z.name), '[]')
      from (select c.id, c.name, c.channel, c.budget, c.spent, c.end_date, count(x.id) lc, count(x.id) filter (where x.stage = 'won') wc, coalesce(sum(x.value) filter (where x.stage = 'won'), 0) rv
              from public.marketing_campaigns c left join public.crm_leads x on x.campaign_id = c.id and x.company_id = p_company
             where c.company_id = p_company and (c.status = 'active' or (c.status in ('done','paused') and c.start_date < p_b and c.end_date >= p_a))
             group by c.id order by c.spent desc, c.name limit 12) z)) from l, m $$;
create or replace function public.own_dept_trend(p_company uuid, p_day date) returns jsonb
language sql stable security definer set search_path = public as $$
  with od as (select id, public.is_marketing(name, name_en) mk, public.module_on(p_company, 'sales') and coalesce(nullif(current_setting('waad.rb', true), ''), '') = '' lv from public.own_depts(p_company)),
  a as (select e.department_id d, h.day, count(*) n, count(*) filter (where h.late_min > 0) l from public.attendance h join public.employees e on e.id = h.employee_id join od on od.id = e.department_id and not od.mk
         where h.company_id = p_company and h.day between p_day - 13 and p_day and public.rb_ok(e.branch_id) and public.rd_ok(e.id) group by 1, 2),
  g as (select d, jsonb_object_agg(day, n) n, jsonb_object_agg(day, l) l from a group by 1),
  c as (select coalesce(jsonb_object_agg(d, n), '{}') v from (select (created_at at time zone 'Asia/Riyadh')::date d, count(*) n from public.crm_leads where company_id = p_company and created_at >= (p_day - 14)::timestamptz group by 1) z where d between p_day - 13 and p_day),
  w as (select coalesce(jsonb_object_agg(d, n), '{}') v from (select (closed_at at time zone 'Asia/Riyadh')::date d, count(*) n from public.crm_leads where company_id = p_company and stage = 'won' and closed_at >= (p_day - 14)::timestamptz group by 1) z where d between p_day - 13 and p_day)
  select coalesce((select jsonb_object_agg('d:' || d, jsonb_build_array(public.rpt_s('الحاضرون', 'Present', false, public.rpt_fill(p_day - 13, n)), public.rpt_s('المتأخرون', 'Late', false, public.rpt_fill(p_day - 13, l)))) from g), '{}')
      || coalesce((select jsonb_object_agg('d:' || od.id, jsonb_build_array(public.rpt_s('عملاء محتملون جدد', 'New leads', false, public.rpt_fill(p_day - 13, c.v)), public.rpt_s('تحولوا إلى عملاء', 'Became customers', false, public.rpt_fill(p_day - 13, w.v)))) from od, c, w where od.mk and od.lv), '{}') $$;
revoke all on function public.is_marketing(text, text), public.marketing_figs(uuid, date, date, date, date), public.own_dept_trend(uuid, date) from public, anon, authenticated;

-- its manager's report carries no absence list either: that stays with HR, and with him in the bell
create or replace function public.absence_pick(p_rows jsonb, secs text[]) returns jsonb language sql immutable set search_path = public as $$
  select case when secs is null or cardinality(secs) = 0 or 'exec' = any(secs) or 'hr' = any(secs) then coalesce(p_rows, '[]') else
    (select coalesce(jsonb_agg(x order by o), '[]') from jsonb_array_elements(coalesce(p_rows, '[]')) with ordinality q(x, o) where 'd:' || (x->>'dept_id') = any(secs) and not public.is_marketing(x->>'dept', null)) end $$;
revoke all on function public.absence_pick(jsonb, text[]) from public, anon, authenticated;

-- ================= 10. into the reports =================
create or replace function public.report_value(p_company uuid, p_kind text, p_a date, p_b date, p_pa date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
-- one part that fails never costs the reader his report: it is left out and logged
declare r jsonb := '{}'; k text := case when p_kind = 'custom' and p_b - p_a = 1 then 'day' else p_kind end; l date := least(p_b - 1, public.riyadh_today()); whole boolean := coalesce(nullif(current_setting('waad.rb', true), ''), '') = '' and coalesce(nullif(current_setting('waad.rd', true), ''), '') = '';
begin
  begin r := r || jsonb_build_object('goals', public.report_goals(p_company, l)); exception when others then raise warning 'report goals: %', sqlstate; end;
  if k <> 'day' then begin r := r || jsonb_build_object('why', public.report_why(p_company, p_a, p_b, p_pa)); exception when others then raise warning 'report why: %', sqlstate; end; end if;
  begin r := r || jsonb_build_object('cost', public.report_cost(p_company, p_a, p_b)); exception when others then raise warning 'report cost: %', sqlstate; end;
  begin r := r || jsonb_build_object('fill', public.report_fill(p_company, l)); exception when others then raise warning 'report fill: %', sqlstate; end;
  if whole then
    r := r || jsonb_build_object('tasks', public.report_tasks(p_company, p_a), 'notes', public.report_notes_of(p_company, k, p_a));
    if k in ('month','quarter','half','year') then begin r := r || jsonb_build_object('swot', public.report_swot(p_company)); exception when others then raise warning 'report swot: %', sqlstate; end; end if;
  end if;
  return r;
end $$;
-- a recipient's part: «why» is keyed by section, the lists are tagged with theirs
create or replace function public.report_value_pick(p jsonb, secs text[]) returns jsonb language sql immutable set search_path = public as $$
  select case when p is null then null when secs is null or cardinality(secs) = 0 or 'exec' = any(secs) then p else
    (select coalesce(jsonb_object_agg(e.key, case when e.key = 'why' then (select coalesce(jsonb_object_agg(w.key, w.value), '{}') from jsonb_each(e.value) w where w.key = any(secs))
        else (select coalesce(jsonb_agg(z order by o), '[]') from jsonb_array_elements(e.value) with ordinality q(z, o) where z->>'sec' = any(secs)) end), '{}') from jsonb_each(p) e) end $$;
revoke all on function public.report_value(uuid, text, date, date, date), public.report_value_pick(jsonb, text[]) from public, anon, authenticated;

create or replace function public.fn_swap(p_fn regprocedure, p_old text, p_new text) returns void language plpgsql set search_path = public as $$
declare s text := pg_get_functiondef(p_fn);
begin
  if (length(s) - length(replace(s, p_old, ''))) / length(p_old) <> 1 then raise exception '0347: text not found once in %: %', p_fn, left(p_old, 90); end if;
  execute replace(s, p_old, p_new);
end $$;
revoke all on function public.fn_swap(regprocedure, text, text) from public, anon, authenticated;
do $p$
declare k text;
begin
  -- «lead»: the figure that speaks for the department in the table of all departments (none = its attendance)
  perform public.fn_swap('public.own_dept_figs(uuid, date, date, date, date, jsonb)', '    r := r || jsonb_build_object(''d:'' || d.id, public.rpt_sec(k, w) || jsonb_build_object(', '    if public.is_marketing(d.name, d.name_en) then
      if whole and public.module_on(p_company, ''sales'') then
        r := r || jsonb_build_object(''d:'' || d.id, (select jsonb_build_object(''camps'', m->''camps'', ''k'', m->''k'', ''t'', (m->''t'') || (public.rpt_sec(k[1:1], array[public.rpt_t(2, ''توجيهات متأخرة'', ''Directives overdue'', ''#/directives'', y.dr, y.dro)])->''t''), ''lead'', 0, ''ar'', d.name, ''en'', coalesce(d.name_en, d.name)) from (select public.marketing_figs(p_company, p_a, p_b, p_pa, p_pb) m) z));
      end if;
      continue;
    end if;
    r := r || jsonb_build_object(''d:'' || d.id, public.rpt_sec(k, w) || jsonb_build_object(');
  perform public.fn_swap('public.day_report(uuid, date)', '  begin
    al := public.pr_alerts_for(', '  r := r || jsonb_build_object(''rv'', public.report_value(p_company, ''day'', p_day, p_day + 1, p_day - 7));
  begin
    al := public.pr_alerts_for(');
  perform public.fn_swap('public.owner_report(uuid, text, date, date)', '  r := r || jsonb_build_object(''x'', public.owner_report_x(p_company, a, b)', '  r := r || jsonb_build_object(''rv'', public.report_value(p_company, p_kind, a, b, pa));
  r := r || jsonb_build_object(''x'', public.owner_report_x(p_company, a, b)');
  perform public.fn_swap('public.report_day_pick(jsonb, text[])', '  return jsonb_strip_nulls(r);', '  if d ? ''rv'' then r := r || jsonb_build_object(''rv'', public.report_value_pick(d->''rv'', secs)); end if;
  return jsonb_strip_nulls(r);');
  perform public.fn_swap('public.report_pick(jsonb, text[])', '  return o || jsonb_build_object(''sections'', to_jsonb(secs));', '  if r ? ''rv'' then o := o || jsonb_build_object(''rv'', public.report_value_pick(r->''rv'', secs)); end if;
  return o || jsonb_build_object(''sections'', to_jsonb(secs));');
  -- someone outside the company never gets the internal part: targets, tasks, comments, the analysis
  select oid::regprocedure::text into k from pg_proc where proname = 'report_copy_make' and pronamespace = 'public'::regnamespace;
  perform public.fn_swap(k::regprocedure, 'd := d - ''df'' - ''absence'' - ''trend'';', 'd := d - ''df'' - ''absence'' - ''trend'' - ''rv'';');
end $p$;
drop function public.fn_swap(regprocedure, text, text);

-- a read-only company (0294) keeps its limits read; the owner's own writes are guarded
do $ro$
declare a text[] := public.ro_exempt(); t text;
begin
  if not 'metric_alerts' = any(a) then a := array_append(a, 'metric_alerts'); end if;
  execute format('create or replace function public.ro_exempt() returns text[] language sql immutable set search_path = public as %L', 'select ' || quote_literal(a::text) || '::text[]');
  foreach t in array array['report_notes', 'swot_items'] loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
  end loop;
end $ro$;
revoke all on function public.ro_exempt() from public, anon, authenticated;

notify pgrst, 'reload schema';
