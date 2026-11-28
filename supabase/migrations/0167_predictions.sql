-- 0167 forecasts and predictions (owner's list of 32): statistical estimates computed from each company's own data, inside the database.
-- Nothing is sent outside; every figure is an estimate for planning, shown with how it was computed.

-- the gates let the system itself through (the alert wrappers and the notify job set waad.pr_sys for their own transaction only)
create or replace function public.pr_sys() returns boolean language sql stable set search_path = public as $$ select coalesce(current_setting('waad.pr_sys', true), '') = 'on' $$;
create or replace function public.pr_g_fin(p uuid) returns boolean language sql stable security definer set search_path = public as $$ select public.pr_sys() or coalesce(public.fin_can(p, 'reports'), false) $$;
create or replace function public.pr_g_hr(p uuid) returns boolean language sql stable security definer set search_path = public as $$ select public.pr_sys() or coalesce(public.has_role(p, array['owner','admin','hr']), false) $$;
create or replace function public.pr_g_sales(p uuid) returns boolean language sql stable security definer set search_path = public as $$ select public.pr_sys() or coalesce(public.fin_can(p, 'sales'), false) $$;
create or replace function public.pr_g_stock(p uuid) returns boolean language sql stable security definer set search_path = public as $$ select public.pr_sys() or coalesce(public.fin_can(p, 'stock') or public.fin_can(p, 'purch'), false) $$;
create or replace function public.pr_g_proj(p uuid) returns boolean language sql stable security definer set search_path = public as $$ select public.pr_sys() or coalesce(public.fin_can(p, 'proj') or public.has_role(p, array['owner','admin']), false) $$;

-- pure: median of an array (null when empty)
create or replace function public.pr_median(v numeric[]) returns numeric language sql immutable set search_path = public as $$
  select percentile_cont(0.5) within group (order by x)::numeric from unnest(v) x $$;

-- ================= FINANCE =================
-- 3 + 4. each customer's payment habit: average days paid after the due date, expected date of each open invoice, a risk score 0–100
create or replace function public.pr_customers_pay(p_company uuid) returns table(party_id uuid, name text, paid_n int, avg_late numeric, late30_pct numeric, open_amount numeric, overdue numeric,
  expected jsonb, sales_90 numeric, sales_prev_90 numeric, risk int, reasons jsonb)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare d date := public.riyadh_today();
begin
  if not (public.pr_g_fin(p_company) or public.pr_g_sales(p_company)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  with inv as (select i.id, i.party_id, i.no, i.due_date, i.date, i.total, i.total - public.paid_on(i.id) rem,
                      (select max(p.date) from public.payments p where p.invoice_id = i.id) last_pay
                 from public.sales_invoices i where i.company_id = p_company and i.status = 'posted' and not i.is_opening and i.date > d - 730 and public.branch_ok(p_company, i.branch_id)),
       hist as (select party_id, count(*) n, avg(greatest(last_pay - due_date, 0)) late, 100.0 * count(*) filter (where last_pay - due_date > 30) / count(*) l30
                  from inv where rem <= 0.009 and last_pay is not null group by party_id),
       cur as (select party_id, sum(rem) filter (where rem > 0.009) op, sum(rem) filter (where rem > 0.009 and due_date < d) od,
                      jsonb_agg(jsonb_build_object('no', no, 'due', due_date, 'rem', round(rem, 2)) order by due_date) filter (where rem > 0.009) docs,
                      sum(total) filter (where date > d - 90) s90, sum(total) filter (where date between d - 180 and d - 91) s180 from inv group by party_id)
  select p.id, p.name, coalesce(h.n, 0)::int, round(coalesce(h.late, 0), 1), round(coalesce(h.l30, 0), 1), round(coalesce(c.op, 0), 2), round(coalesce(c.od, 0), 2),
         coalesce((select jsonb_agg(x || jsonb_build_object('expected', ((x->>'due')::date + round(coalesce(h.late, 0))::int))) from jsonb_array_elements(c.docs) x), '[]'),
         round(coalesce(c.s90, 0), 2), round(coalesce(c.s180, 0), 2),
         least(100, (coalesce(h.l30, 0) * 0.4 + case when coalesce(c.op, 0) > 0 then 40.0 * coalesce(c.od, 0) / c.op else 0 end
                     + case when coalesce(c.s180, 0) > 0 and coalesce(c.s90, 0) < c.s180 * 0.5 then 20 else 0 end
                     + case when coalesce(h.late, 0) > 60 then 20 when coalesce(h.late, 0) > 30 then 10 else 0 end))::int,
         to_jsonb(array_remove(array[case when coalesce(h.l30, 0) >= 30 then 'late30' end, case when coalesce(c.od, 0) > 0 then 'overdue' end,
                                    case when coalesce(c.s180, 0) > 0 and coalesce(c.s90, 0) < c.s180 * 0.5 then 'buying_less' end], null))
    from public.parties p left join hist h on h.party_id = p.id left join cur c on c.party_id = p.id
   where p.company_id = p_company and p.kind = 'customer' and (h.n is not null or c.op is not null)
   order by 12 desc, 6 desc;
end $$;

-- 1 + 2. thirteen weeks of cash: opening = cash and banks; in = open invoices at their expected date; out = bills at due date, payroll
-- (last approved net, monthly), loan instalments, VAT due, the usual other spending (average of the last 90 days); recurring invoices count as income
create or replace function public.pr_cashflow(p_company uuid, p_weeks int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d date := public.riyadh_today(); k int := least(greatest(coalesce(p_weeks, 13), 4), 26); exps jsonb; bal numeric; pay numeric; payday int; other numeric; w jsonb := '[]'; i int;
        ws date; we date; cin numeric; cout numeric; low int; vat_due numeric;
begin
  if not public.pr_g_fin(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  bal := coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                     where l.company_id = p_company and (a.code in ('1110','1120') or a.parent_code in ('1110','1120'))), 0);
  select coalesce(sum(pl.net), 0), coalesce(max(extract(day from r.pay_date))::int, 27) into pay, payday from public.payroll_lines pl join public.payroll_runs r on r.id = pl.run_id
   where r.company_id = p_company and r.id = (select id from public.payroll_runs where company_id = p_company and status in ('approved','paid') order by year desc, month desc limit 1);
  if pay = 0 then pay := coalesce((select sum(basic + housing + transport) from public.employees where company_id = p_company and (end_date is null or end_date >= d)), 0); end if;
  other := coalesce((select sum(amount) from public.payments where company_id = p_company and direction = 'out' and bill_id is null and date > d - 90), 0) / 13.0;
  vat_due := greatest(coalesce((select sum(credit - debit) from public.journal_lines where company_id = p_company and account_code = '2200'), 0)
                    - coalesce((select sum(debit - credit) from public.journal_lines where company_id = p_company and account_code = '1400'), 0), 0);
  select coalesce(jsonb_agg(x), '[]') into exps from public.pr_customers_pay(p_company) c, jsonb_array_elements(c.expected) x;
  for i in 0..k - 1 loop
    ws := d + i * 7; we := ws + 6;
    cin := coalesce((select sum((x->>'rem')::numeric) from jsonb_array_elements(exps) x where greatest((x->>'expected')::date, d) between ws and we), 0)
         + coalesce((select sum((select sum((l->>'qty')::numeric * (l->>'price')::numeric) from jsonb_array_elements(r.lines) l) * 1.15) from public.recurring_invoices r
                      where r.company_id = p_company and r.active and r.next_date between ws and we), 0);
    cout := coalesce((select sum(b.total - public.paid_on(b.id)) from public.purchase_bills b where b.company_id = p_company and b.status = 'posted' and b.total - public.paid_on(b.id) > 0.009
                       and greatest(b.due_date, d) between ws and we), 0)
          + coalesce((select sum(principal + profit) from public.facility_instalments where company_id = p_company and paid_on is null and greatest(due, d) between ws and we), 0)
          + case when exists(select 1 from generate_series(ws, we, interval '1 day') g where extract(day from g)::int = least(payday, extract(day from (date_trunc('month', g) + interval '1 month - 1 day'))::int)) then pay else 0 end
          + case when exists(select 1 from generate_series(ws, we, interval '1 day') g where extract(day from g) = 28 and extract(month from g)::int % 3 = 1) then vat_due else 0 end
          + other;
    bal := bal + cin - cout;
    w := w || jsonb_build_object('week', ws, 'in', round(cin, 2), 'out', round(cout, 2), 'balance', round(bal, 2), 'low', bal < pay);
  end loop;
  select min((x->>'i')::int) into low from (select jsonb_build_object('i', n, 'b', e) x from jsonb_array_elements(w) with ordinality t(e, n) where (e->>'low')::boolean) q;
  return jsonb_build_object('weeks', w, 'payroll', round(pay, 2), 'other_weekly', round(other, 2), 'vat_due', round(vat_due, 2), 'first_low_week', low,
    'opening', round(coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                     where l.company_id = p_company and (a.code in ('1110','1120') or a.parent_code in ('1110','1120'))), 0), 2));
end $$;

-- 5. profit to the end of the year: actual months + a trend of the monthly profit for the rest; 6. VAT due for the current quarter
create or replace function public.pr_year_end(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d date := public.riyadh_today(); y int := extract(year from d)::int; m int := extract(month from d)::int; hist numeric[]; ytd numeric; fc numeric[]; q0 date; qe date; vo numeric; vi numeric; frac numeric;
begin
  if not public.pr_g_fin(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  hist := array(select coalesce((select sum(case when a.type = 'rev' then l.credit - l.debit else l.debit - l.credit end * case when a.type = 'rev' then 1 else -1 end)
                   from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                  where l.company_id = p_company and a.type in ('rev','exp') and e.source <> 'closing' and e.date >= g and e.date < g + interval '1 month'), 0)
                from generate_series(date_trunc('month', d) - interval '12 months', date_trunc('month', d) - interval '1 month', interval '1 month') g order by g);
  ytd := coalesce((select sum(case when a.type = 'rev' then l.credit - l.debit else l.debit - l.credit end * case when a.type = 'rev' then 1 else -1 end)
                   from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                  where l.company_id = p_company and a.type in ('rev','exp') and e.source <> 'closing' and e.date >= make_date(y, 1, 1) and e.date <= d), 0);
  fc := public.forecast_linear(hist, 12 - m + 1);
  frac := (d - date_trunc('month', d)::date + 1)::numeric / extract(day from (date_trunc('month', d) + interval '1 month - 1 day'));
  q0 := date_trunc('quarter', d)::date; qe := (q0 + interval '3 months - 1 day')::date;
  select coalesce(sum(credit - debit), 0) into vo from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where l.company_id = p_company and l.account_code = '2200' and e.date between q0 and d;
  select coalesce(sum(debit - credit), 0) into vi from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where l.company_id = p_company and l.account_code = '1400' and e.date between q0 and d;
  return jsonb_build_object('ytd', round(ytd, 2), 'rest', round(coalesce((select sum(x) from unnest(fc) x), 0) - coalesce(fc[1], 0) * frac, 2),
    'year_end', round(ytd + coalesce((select sum(x) from unnest(fc) x), 0) - coalesce(fc[1], 0) * frac, 2), 'history', to_jsonb(hist),
    'vat', jsonb_build_object('from', q0, 'to', qe, 'due_by', (qe + interval '1 month')::date, 'output', round(vo, 2), 'input', round(vi, 2), 'so_far', round(vo - vi, 2),
       'expected', round((vo - vi) / greatest((d - q0 + 1)::numeric / (qe - q0 + 1), 0.05), 2)));
end $$;

-- 7. unusual spending: an expense line far above what that account usually takes (mean + 3 standard deviations, at least 8 earlier lines)
create or replace function public.pr_expense_outliers(p_company uuid, p_days int) returns table(date date, account_code text, account text, amount numeric, usual numeric, times numeric, memo text, entry_id uuid)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare d date := public.riyadh_today();
begin
  if not public.pr_g_fin(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  with ln as (select l.account_code, e.date, l.debit amt, coalesce(l.memo, e.memo) memo, e.id eid from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
                join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
               where l.company_id = p_company and a.type = 'exp' and l.debit > 0 and e.source not in ('closing','reversal','payroll','depreciation') and e.date > d - 400),
       st as (select account_code, avg(amt) mu, stddev_samp(amt) sd, count(*) n from ln where date <= d - coalesce(p_days, 30) group by account_code)
  select ln.date, ln.account_code, a.name, ln.amt, round(st.mu, 2), round(ln.amt / nullif(st.mu, 0), 1), ln.memo, ln.eid
    from ln join st on st.account_code = ln.account_code join public.accounts a on a.company_id = p_company and a.code = ln.account_code
   where ln.date > d - coalesce(p_days, 30) and st.n >= 8 and ln.amt > st.mu + 3 * coalesce(st.sd, 0) and ln.amt > st.mu * 2
   order by ln.amt / nullif(st.mu, 0) desc limit 50;
end $$;

-- ================= HR =================
-- 8. who may leave: points from signals already in Waad (no raise in 2 years, a low last review, more absence than the company, short service,
--    a resignation already sent); an indicator for a conversation, never a decision about the employee
create or replace function public.pr_attrition(p_company uuid) returns table(employee_id uuid, name text, department text, months int, score int, factors jsonb)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare d date := public.riyadh_today(); avg_abs numeric;
begin
  if not public.pr_g_hr(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select coalesce(avg(x), 0) into avg_abs from (select sum(pl.absence_days) x from public.payroll_lines pl join public.payroll_runs r on r.id = pl.run_id
     where r.company_id = p_company and make_date(r.year, r.month, 1) > d - 100 group by pl.employee_id) q;
  return query
  with e as (select e.id, e.full_name, e.department_id, e.hire_date, (d - e.hire_date) / 30 mon,
                    (select max(h.effective_on) from public.salary_history h where h.employee_id = e.id and h.gross > coalesce(h.prev_gross, 0)) last_raise,
                    (select r.overall from public.reviews r where r.employee_id = e.id and r.overall is not null order by r.created_at desc limit 1) last_rev,
                    coalesce((select sum(pl.absence_days) from public.payroll_lines pl join public.payroll_runs r on r.id = pl.run_id where pl.employee_id = e.id and make_date(r.year, r.month, 1) > d - 100), 0) abs90,
                    exists(select 1 from public.requests q where q.employee_id = e.id and q.kind = 'resign' and q.status = 'pending') resign,
                    (select g.performance * 10 + g.potential from public.talent_grid g where g.employee_id = e.id order by g.period desc limit 1) grid
               from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= d) and public.emp_branch_ok(p_company, e.id))
  select e.id, e.full_name, dp.name, e.mon::int,
         least(100, (case when e.resign then 60 else 0 end) + (case when coalesce(e.last_raise, e.hire_date) < d - 730 then 20 else 0 end)
                  + (case when e.last_rev is not null and e.last_rev < 3 then 15 else 0 end) + (case when e.abs90 > greatest(avg_abs * 2, 2) then 15 else 0 end)
                  + (case when e.mon < 12 then 10 when e.mon < 36 then 5 else 0 end) + (case when e.grid in (32, 33, 23) then 10 else 0 end))::int,
         to_jsonb(array_remove(array[case when e.resign then 'resign' end, case when coalesce(e.last_raise, e.hire_date) < d - 730 then 'no_raise' end,
              case when e.last_rev is not null and e.last_rev < 3 then 'low_review' end, case when e.abs90 > greatest(avg_abs * 2, 2) then 'absence' end,
              case when e.mon < 12 then 'new' end, case when e.grid in (32, 33, 23) then 'high_potential' end], null))
    from e left join public.departments dp on dp.id = e.department_id order by 5 desc, 2;
end $$;

-- 9. payroll next year: today's monthly cost × 12 + raises approved but not applied + planned hires from the approved workforce plan
create or replace function public.pr_payroll_next(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d date := public.riyadh_today(); y int := extract(year from d)::int + 1; gross numeric; gosi numeric; raises numeric; hires numeric; heads int; n int;
begin
  if not (public.pr_g_hr(p_company) or public.pr_g_fin(p_company)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select count(*) into n from public.employees where company_id = p_company and (end_date is null or end_date > make_date(y, 1, 1));
  gross := coalesce((select sum(pl.gross) from public.payroll_lines pl join public.employees e on e.id = pl.employee_id where (e.end_date is null or e.end_date > make_date(y, 1, 1))
                      and pl.run_id = (select id from public.payroll_runs where company_id = p_company order by year desc, month desc limit 1)), 0);
  if gross = 0 then gross := coalesce((select sum(basic + housing + transport) from public.employees where company_id = p_company and (end_date is null or end_date > make_date(y, 1, 1))), 0); end if;
  gosi := coalesce((select sum(pl.employer_gosi) from public.payroll_lines pl where pl.run_id = (select id from public.payroll_runs where company_id = p_company order by year desc, month desc limit 1)), 0);
  raises := coalesce((select sum(l.new_basic - l.cur_basic) from public.salary_review_lines l join public.salary_reviews r on r.id = l.review_id where r.company_id = p_company and r.status = 'approved'), 0);
  select coalesce(sum(h.monthly_cost * h.positions * (13 - coalesce(h.start_month, 1))), 0), coalesce(sum(h.positions), 0) into hires, heads
    from public.headcount_plans h where h.company_id = p_company and h.year = y and h.status in ('approved','hr_ok');
  return jsonb_build_object('year', y, 'employees', n, 'monthly_gross', round(gross, 2), 'monthly_employer_gosi', round(gosi, 2), 'base', round((gross + gosi) * 12, 2),
    'raises', round(raises * 12, 2), 'hires', round(hires, 2), 'hires_n', heads, 'total', round((gross + gosi + raises) * 12 + hires, 2),
    'eos_note', 'مخصص نهاية الخدمة يزيد تقريبا بنصف أجر شهر لكل سنة في أول 5 سنوات وأجر شهر بعدها (المادة 84)');
end $$;

-- 10. absence and sick leave by month: last two years per department → the coming three months (same month last years)
create or replace function public.pr_absence(p_company uuid) returns table(department text, month int, last_year numeric, two_years numeric, expected numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare d date := public.riyadh_today();
begin
  if not public.pr_g_hr(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  with ab as (select coalesce(dp.name, 'بدون قسم') dn, x.yr, x.mo, sum(x.n) n from (
                select pl.employee_id, r.year yr, r.month mo, pl.absence_days n from public.payroll_lines pl join public.payroll_runs r on r.id = pl.run_id
                 where r.company_id = p_company and r.year >= extract(year from d)::int - 2 and pl.absence_days > 0
                union all
                select q.employee_id, extract(year from g)::int, extract(month from g)::int, 1 from public.requests q, generate_series(q.from_date, q.to_date, interval '1 day') g
                 where q.company_id = p_company and q.kind = 'leave' and q.sub = 'sick' and q.status = 'approved' and q.from_date > d - 800) x
                join public.employees e on e.id = x.employee_id left join public.departments dp on dp.id = e.department_id group by 1, 2, 3),
       mm as (select extract(month from (d + make_interval(months => i)))::int mo, extract(year from (d + make_interval(months => i)))::int ty from generate_series(1, 3) i),
       dn as (select distinct dn from ab)
  select dn.dn, mm.mo, coalesce((select n from ab where ab.dn = dn.dn and ab.mo = mm.mo and ab.yr = mm.ty - 1), 0), coalesce((select n from ab where ab.dn = dn.dn and ab.mo = mm.mo and ab.yr = mm.ty - 2), 0),
         round((coalesce((select n from ab where ab.dn = dn.dn and ab.mo = mm.mo and ab.yr = mm.ty - 1), 0)
              + coalesce((select n from ab where ab.dn = dn.dn and ab.mo = mm.mo and ab.yr = mm.ty - 2), (select n from ab where ab.dn = dn.dn and ab.mo = mm.mo and ab.yr = mm.ty - 1), 0)) / 2.0, 1)
    from dn cross join mm order by 1, mm.ty, mm.mo;
end $$;

-- 11. overtime: hours used this month projected to the month end by the pace so far, against each budget
create or replace function public.pr_overtime(p_company uuid) returns table(department_id uuid, department text, budget numeric, used numeric, projected numeric, over boolean)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare d date := public.riyadh_today(); m0 date := date_trunc('month', d)::date; f numeric;
begin
  if not (public.pr_g_hr(p_company) or public.fin_can(p_company, 'hr_att')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  f := extract(day from (m0 + interval '1 month - 1 day'))::numeric / greatest(d - m0 + 1, 1);
  return query select s.department_id, s.department, s.budget, s.used, round(s.used * f, 1), s.used * f > s.budget from public.ot_budget_status(p_company, m0) s;
end $$;

-- 13. annual leave balance at the end of the year (accrual from the current balance)
create or replace function public.pr_leave_build(p_company uuid) returns table(employee_id uuid, name text, balance numeric, year_end numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare d date := public.riyadh_today(); ye date := make_date(extract(year from d)::int, 12, 31);
begin
  if not public.pr_g_hr(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query select e.id, e.full_name, round(coalesce(b.balance, 0), 1), round(coalesce(b2.balance, 0), 1)
    from public.employees e left join lateral public.annual_leave_balance(e.id, d) b on true left join lateral public.annual_leave_balance(e.id, ye) b2 on true
   where e.company_id = p_company and (e.end_date is null or e.end_date >= d) and public.emp_branch_ok(p_company, e.id) order by 4 desc;
end $$;

-- 14. time to hire: days from opening to hiring in the past, and the expected date for each open opening
create or replace function public.pr_hiring(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare avg_all numeric;
begin
  if not public.pr_g_hr(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select avg(e.hire_date - o.created_at::date) into avg_all from public.candidates c join public.job_openings o on o.id = c.opening_id join public.employees e on e.id = c.employee_id
   where c.company_id = p_company and c.stage = 'hired' and e.hire_date >= o.created_at::date;
  return jsonb_build_object('avg_days', round(avg_all), 'by_department', coalesce((select jsonb_agg(jsonb_build_object('department', coalesce(dp.name, 'بدون قسم'), 'days', round(x.days), 'n', x.n)) from (
      select o.department_id, avg(e.hire_date - o.created_at::date) days, count(*) n from public.candidates c join public.job_openings o on o.id = c.opening_id join public.employees e on e.id = c.employee_id
       where c.company_id = p_company and c.stage = 'hired' and e.hire_date >= o.created_at::date group by o.department_id) x left join public.departments dp on dp.id = x.department_id), '[]'),
    'open', coalesce((select jsonb_agg(jsonb_build_object('title', o.title, 'opened', o.created_at::date, 'candidates', (select count(*) from public.candidates c where c.opening_id = o.id),
        'expected', (o.created_at::date + round(coalesce((select avg(e.hire_date - o2.created_at::date) from public.candidates c join public.job_openings o2 on o2.id = c.opening_id join public.employees e on e.id = c.employee_id
                     where c.company_id = p_company and c.stage = 'hired' and o2.department_id is not distinct from o.department_id and e.hire_date >= o2.created_at::date), avg_all, 45))::int)) order by o.created_at)
      from public.job_openings o where o.company_id = p_company and o.status = 'open'), '[]'));
end $$;

-- 15. promotion readiness: last review, competency gaps against the job, talent grid, courses passed, years of service
create or replace function public.pr_promotion(p_company uuid) returns table(employee_id uuid, name text, job text, score int, review numeric, gaps int, grid text, courses int, years numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare d date := public.riyadh_today();
begin
  if not public.pr_g_hr(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  with e as (select e.id, e.full_name, e.job_title, round((d - e.hire_date) / 365.0, 1) yrs,
                    (select r.overall from public.reviews r where r.employee_id = e.id and r.overall is not null order by r.created_at desc limit 1) rev,
                    (select count(*) from public.jd_competencies j left join public.employee_competencies c on c.employee_id = e.id and c.competency_id = j.competency_id
                      where j.jd_id = e.jd_id and coalesce(c.level, 0) < j.level)::int gaps,
                    (select g.performance || '-' || g.potential from public.talent_grid g where g.employee_id = e.id order by g.period desc limit 1) grid,
                    (select count(distinct a.course_id) from public.course_attempts a where a.employee_id = e.id and a.passed)::int crs
               from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= d) and public.emp_branch_ok(p_company, e.id))
  select e.id, e.full_name, e.job_title,
         least(100, coalesce((e.rev - 1) * 12.5, 15) + case when e.gaps = 0 then 20 else greatest(0, 20 - e.gaps * 5) end
                  + case e.grid when '3-3' then 20 when '2-3' then 15 when '3-2' then 15 when '2-2' then 8 else 0 end + least(e.crs * 5, 10) + least(e.yrs * 3, 10))::int,
         e.rev, e.gaps, e.grid, e.crs, e.yrs
    from e order by 4 desc, 2;
end $$;

-- ================= SALES =================
-- 16 + 17. buying rhythm: median days between a customer's invoices → next expected purchase, and «buying stopped» when it is twice overdue
create or replace function public.pr_buying(p_company uuid) returns table(party_id uuid, name text, invoices int, every_days numeric, last_date date, next_date date, late_days int, risk text, avg_amount numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare d date := public.riyadh_today();
begin
  if not public.pr_g_sales(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  with s as (select i.party_id, i.date, i.total, lag(i.date) over (partition by i.party_id order by i.date) prev from public.sales_invoices i
              where i.company_id = p_company and i.status = 'posted' and not i.is_opening and i.date > d - 730 and public.branch_ok(p_company, i.branch_id)),
       g as (select party_id, count(*) n, max(date) last, public.pr_median(array_agg((date - prev)::numeric) filter (where prev is not null and date > prev)) gap, avg(total) am from s group by party_id having count(*) >= 3)
  select p.id, p.name, g.n::int, round(g.gap), g.last, (g.last + round(g.gap)::int), greatest(d - (g.last + round(g.gap)::int), 0),
         case when d > g.last + round(g.gap * 2)::int then 'high' when d > g.last + round(g.gap * 1.3)::int then 'medium' else 'low' end, round(g.am, 2)
    from g join public.parties p on p.id = g.party_id where p.name <> 'عميل نقدي' and g.gap is not null order by 7 desc, 6;
end $$;

-- 18. suggestions: items bought by customers who share items with this customer, that this customer never bought
create or replace function public.pr_suggest(p_company uuid, p_party uuid) returns table(item_id uuid, code text, name text, buyers int)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  if not public.pr_g_sales(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  with b as (select distinct i.party_id, l.item_id from public.sales_invoices i join public.sales_invoice_lines l on l.invoice_id = i.id
              where i.company_id = p_company and i.status = 'posted' and i.date > public.riyadh_today() - 730),
       mine as (select item_id from b where party_id = p_party),
       peers as (select b.party_id from b where b.item_id in (select item_id from mine) and b.party_id <> p_party group by b.party_id)
  select it.id, it.code, it.name, count(distinct b.party_id)::int from b join peers on peers.party_id = b.party_id join public.items it on it.id = b.item_id
   where b.item_id not in (select item_id from mine) and it.active group by it.id, it.code, it.name order by 4 desc, 3 limit 5;
end $$;

-- 19. how often opportunities like this one were won: by source and by owner (smoothed toward the company rate)
create or replace function public.pr_leads(p_company uuid) returns table(lead_id uuid, title text, stage text, value numeric, entered int, learned int, source_rate numeric, owner_rate numeric, closed_n int)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare base numeric; tot int;
begin
  if not public.pr_g_sales(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select coalesce(avg(case when stage = 'won' then 1.0 else 0 end), 0.3), count(*) into base, tot from public.crm_leads where company_id = p_company and stage in ('won','lost');
  return query
  with st as (select source, sum(case when stage = 'won' then 1 else 0 end) w, count(*) n from public.crm_leads where company_id = p_company and stage in ('won','lost') group by source),
       ow as (select owner_id, sum(case when stage = 'won' then 1 else 0 end) w, count(*) n from public.crm_leads where company_id = p_company and stage in ('won','lost') group by owner_id)
  select l.id, l.title, l.stage, l.value, l.probability,
         round(100 * ((coalesce(st.w, 0) + base * 5) / (coalesce(st.n, 0) + 5) + (coalesce(ow.w, 0) + base * 5) / (coalesce(ow.n, 0) + 5)) / 2)::int,
         round(100 * (coalesce(st.w, 0) + base * 5) / (coalesce(st.n, 0) + 5), 1), round(100 * (coalesce(ow.w, 0) + base * 5) / (coalesce(ow.n, 0) + 5), 1), tot
    from public.crm_leads l left join st on st.source = l.source left join ow on ow.owner_id is not distinct from l.owner_id
   where l.company_id = p_company and l.stage not in ('won','lost') order by l.value desc nulls last;
end $$;

-- 20. reps: this month's net sales so far → the month end at the same pace, against the target
create or replace function public.pr_reps(p_company uuid) returns table(employee_id uuid, name text, so_far numeric, projected numeric, target numeric, reach numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare d date := public.riyadh_today(); m0 date := date_trunc('month', d)::date; f numeric;
begin
  if not public.pr_g_sales(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  f := extract(day from (m0 + interval '1 month - 1 day'))::numeric / greatest(d - m0 + 1, 1);
  return query select e.id, e.full_name, round(public.rep_net_sales(p_company, e.id, m0, d), 2), round(public.rep_net_sales(p_company, e.id, m0, d) * f, 2), t.amount,
         case when t.amount > 0 then round(100 * public.rep_net_sales(p_company, e.id, m0, d) * f / t.amount, 1) end
    from public.employees e left join public.sales_targets t on t.employee_id = e.id and t.month = m0
   where e.company_id = p_company and (t.amount is not null or exists(select 1 from public.sales_invoices s where s.sales_rep_id = e.id and s.date >= m0)) order by 4 desc;
end $$;

-- 21. the till by weekday and hour (last 90 days): invoices and sales, for planning cashier shifts
create or replace function public.pr_pos_hours(p_company uuid) returns table(dow int, hour int, invoices int, sales numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  if not public.pr_g_sales(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query select extract(dow from s.created_at at time zone 'Asia/Riyadh')::int, extract(hour from s.created_at at time zone 'Asia/Riyadh')::int, count(*)::int, round(sum(s.total), 2)
    from public.sales_invoices s where s.company_id = p_company and s.pos_shift_id is not null and s.status = 'posted' and s.created_at > now() - interval '90 days' group by 1, 2 order by 1, 2;
end $$;

-- ================= STOCK & PURCHASING =================
-- 22 + 23. each stock item: daily use (last 90 days) → the day it runs out; slow movers (no sale in 90 days, or stock for more than a year)
create or replace function public.pr_stock(p_company uuid) returns table(item_id uuid, code text, name text, unit text, on_hand numeric, per_day numeric, runs_out date, days_left int, last_sale date, slow boolean, value numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare d date := public.riyadh_today();
begin
  if not public.pr_g_stock(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  with s as (select i.id, i.code, i.name, i.unit, (public.stock_state(i.id)).qty oh, (public.stock_state(i.id)).value val,
                    coalesce((select -sum(m.qty) from public.stock_moves m where m.item_id = i.id and m.source in ('sale','return','production') and m.qty < 0 and m.date > d - 90), 0) / 90.0 pd,
                    (select max(m.date) from public.stock_moves m where m.item_id = i.id and m.source = 'sale') ls
               from public.items i where i.company_id = p_company and i.type = 'stock' and i.active)
  select s.id, s.code, s.name, s.unit, s.oh, round(s.pd, 3), case when s.pd > 0 and s.oh > 0 then d + floor(s.oh / s.pd)::int end, case when s.pd > 0 then floor(greatest(s.oh, 0) / s.pd)::int end,
         s.ls, s.oh > 0 and (s.ls is null or s.ls < d - 90 or (s.pd > 0 and s.oh / s.pd > 365)), round(coalesce(s.val, 0), 2)
    from s where s.oh > 0 or s.pd > 0 order by 8 nulls last, 2;
end $$;

-- 24. suppliers' delays: receipt date against the order's expected date (or the supplier's usual lead time) → expected arrival of open orders
create or replace function public.pr_suppliers(p_company uuid) returns table(party_id uuid, name text, orders int, lead_days numeric, late_days numeric, late_pct numeric, open_orders jsonb)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  if not public.pr_g_stock(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  with r as (select o.party_id, o.id, o.date, o.expected_date, min(g.date) got from public.purchase_orders o join public.goods_receipts g on g.order_id = o.id and g.status = 'posted'
              where o.company_id = p_company and o.date > public.riyadh_today() - 730 group by o.party_id, o.id, o.date, o.expected_date),
       a as (select party_id, count(*) n, avg(got - date) lead, avg(greatest(got - expected_date, 0)) filter (where expected_date is not null) late,
                    100.0 * count(*) filter (where expected_date is not null and got > expected_date) / nullif(count(*) filter (where expected_date is not null), 0) lp from r group by party_id)
  select p.id, p.name, a.n::int, round(a.lead, 1), round(coalesce(a.late, 0), 1), round(coalesce(a.lp, 0), 1),
         coalesce((select jsonb_agg(jsonb_build_object('no', o.no, 'date', o.date, 'expected', o.expected_date, 'likely', coalesce(o.expected_date + round(coalesce(a.late, 0))::int, o.date + round(a.lead)::int)) order by o.date)
                     from public.purchase_orders o where o.party_id = p.id and o.status = 'open' and not exists(select 1 from public.goods_receipts g where g.order_id = o.id and g.status = 'posted')), '[]')
    from a join public.parties p on p.id = a.party_id order by 6 desc, 2;
end $$;

-- 25. purchase prices: the trend of each item's unit price over its bills (% change per 90 days)
create or replace function public.pr_prices(p_company uuid) returns table(item_id uuid, code text, name text, bills int, first_price numeric, last_price numeric, change_90 numeric, next_price numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  if not public.pr_g_stock(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  with l as (select bl.item_id, b.date, bl.unit_price up from public.purchase_bill_lines bl join public.purchase_bills b on b.id = bl.bill_id
              where b.company_id = p_company and b.status = 'posted' and b.date > public.riyadh_today() - 730 and bl.unit_price > 0),
       f as (select item_id, count(*) n, regr_slope(up::float8, (extract(epoch from date::timestamp) / 86400)::float8)::numeric sl, avg(up) mu,
                    (array_agg(up order by date))[1] fp, (array_agg(up order by date desc))[1] lp from l group by item_id having count(*) >= 3)
  select i.id, i.code, i.name, f.n::int, round(f.fp, 2), round(f.lp, 2), round(100 * f.sl * 90 / nullif(f.mu, 0), 1), round(greatest(f.lp + f.sl * 90, 0), 2)
    from f join public.items i on i.id = f.item_id order by 7 desc nulls last;
end $$;

-- 26. batches that will not sell before they expire at the current pace
create or replace function public.pr_expiry(p_company uuid) returns table(item_id uuid, code text, name text, batch text, expiry date, qty numeric, per_day numeric, unsold numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare d date := public.riyadh_today();
begin
  if not public.pr_g_stock(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  with x as (select e.item_id, e.batch, e.expiry, e.qty from public.expiry_list(p_company, 365) e where e.qty > 0 and e.expiry >= d),
       u as (select m.item_id, coalesce(-sum(m.qty), 0) / 90.0 pd from public.stock_moves m where m.company_id = p_company and m.source = 'sale' and m.date > d - 90 group by m.item_id)
  select i.id, i.code, i.name, x.batch, x.expiry, x.qty, round(coalesce(u.pd, 0), 3), round(greatest(x.qty - coalesce(u.pd, 0) * (x.expiry - d), 0), 2)
    from x join public.items i on i.id = x.item_id left join u on u.item_id = x.item_id
   where x.qty - coalesce(u.pd, 0) * (x.expiry - d) > 0 order by x.expiry;
end $$;

-- ================= PROJECTS & OPERATIONS =================
-- 27 + 28. each active project: finish date at the actual pace of progress, and the cost at completion against the budget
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
    from f left join public.project_pnl(p_company) pl on pl.project_id = f.id order by 7 desc nulls last, 10 desc nulls last;
end $$;

-- 29. breakdowns: average days between repairs for each vehicle / maintenance plan → the next likely repair
create or replace function public.pr_breakdowns(p_company uuid) returns table(kind text, id uuid, name text, repairs int, every_days numeric, last_date date, next_date date, cost numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  if not (public.maint_can(p_company) or public.has_role(p_company, array['owner','admin','hr','finance'])) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  with v as (select vehicle_id, day, amount, lag(day) over (partition by vehicle_id order by day) pv from public.vehicle_logs where company_id = p_company and kind = 'repair'),
       vg as (select vehicle_id, count(*) n, avg(day - pv) filter (where pv is not null) gap, max(day) last, sum(amount) amt from v group by vehicle_id having count(*) >= 2),
       m as (select plan_id, done_on, cost, lag(done_on) over (partition by plan_id order by done_on) pv from public.maint_logs where company_id = p_company and cost > 0),
       mg as (select plan_id, count(*) n, avg(done_on - pv) filter (where pv is not null) gap, max(done_on) last, sum(cost) amt from m group by plan_id having count(*) >= 2)
  select 'vehicle', ve.id, concat_ws(' ', ve.plate, ve.make, ve.model), vg.n::int, round(vg.gap), vg.last, vg.last + round(vg.gap)::int, vg.amt from vg join public.vehicles ve on ve.id = vg.vehicle_id
  union all
  select 'plan', mp.id, mp.title, mg.n::int, round(mg.gap), mg.last, mg.last + round(mg.gap)::int, mg.amt from mg join public.maint_plans mp on mp.id = mg.plan_id
  order by 7;
end $$;

-- 30. weeks ahead where someone is booked above 100% on projects
create or replace function public.pr_overload(p_company uuid) returns table(employee_id uuid, name text, week date, alloc int)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  if not public.pr_g_proj(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query select r.employee_id, e.full_name, r.week, r.alloc from public.resource_load(p_company, 8) r join public.employees e on e.id = r.employee_id where r.alloc > 100 order by r.week, r.alloc desc;
end $$;

-- ================= 31 + 32. the alerts: what each role should see now (bell, phone, the owner's weekly e-mail) =================
create or replace function public.pr_alerts_for(p_company uuid, p_fin boolean, p_hr boolean, p_sales boolean, p_stock boolean, p_proj boolean) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a jsonb := '[]'; cf jsonb; n int; x record;
begin
  if p_fin then begin
    cf := public.pr_cashflow_raw(p_company);
    if (cf->>'first_low_week') is not null then a := a || jsonb_build_object('k', 'cash', 'lvl', 'bad', 'url', '#/predict/finance', 'ar', 'السيولة: الرصيد المتوقع أقل من الرواتب بعد ' || cf->>'first_low_week' || ' أسبوع', 'en', 'Cash: the expected balance falls below payroll in week ' || (cf->>'first_low_week')); end if;
    select count(*) into n from public.pr_expense_outliers_raw(p_company, 14);
    if n > 0 then a := a || jsonb_build_object('k', 'spend', 'lvl', 'wait', 'url', '#/predict/finance', 'ar', 'مصروفات غير معتادة آخر أسبوعين: ' || n, 'en', 'Unusual expenses in the last two weeks: ' || n); end if;
  exception when others then null; end; end if;
  if p_hr then begin
    select count(*) into n from public.pr_attrition_raw(p_company) where score >= 50;
    if n > 0 then a := a || jsonb_build_object('k', 'attrition', 'lvl', 'wait', 'url', '#/predict/hr', 'ar', 'موظفون مؤشر تركهم للعمل مرتفع: ' || n, 'en', 'Employees with a high leaving indicator: ' || n); end if;
  exception when others then null; end; end if;
  if p_sales then begin
    select count(*) into n from public.pr_buying_raw(p_company) where risk = 'high';
    if n > 0 then a := a || jsonb_build_object('k', 'churn', 'lvl', 'wait', 'url', '#/predict/sales', 'ar', 'عملاء توقفوا عن الشراء على غير عادتهم: ' || n, 'en', 'Customers who stopped buying unusually: ' || n); end if;
  exception when others then null; end; end if;
  if p_stock then begin
    select count(*) into n from public.pr_stock_raw(p_company) where days_left is not null and days_left <= 14;
    if n > 0 then a := a || jsonb_build_object('k', 'stockout', 'lvl', 'bad', 'url', '#/predict/stock', 'ar', 'أصناف تنفد خلال أسبوعين: ' || n, 'en', 'Items running out within two weeks: ' || n); end if;
    select count(*) into n from public.pr_expiry_raw(p_company) where expiry <= public.riyadh_today() + 60;
    if n > 0 then a := a || jsonb_build_object('k', 'expiry', 'lvl', 'wait', 'url', '#/predict/stock', 'ar', 'دفعات لن تُباع قبل انتهاء صلاحيتها: ' || n, 'en', 'Batches that will not sell before expiry: ' || n); end if;
  exception when others then null; end; end if;
  if p_proj then begin
    select count(*) into n from public.pr_projects_raw(p_company) where coalesce(late_days, 0) > 7 or coalesce(over_pct, 0) > 10;
    if n > 0 then a := a || jsonb_build_object('k', 'projects', 'lvl', 'wait', 'url', '#/predict/projects', 'ar', 'مشاريع متوقع تأخرها أو تجاوز ميزانيتها: ' || n, 'en', 'Projects likely to be late or over budget: ' || n); end if;
  exception when others then null; end; end if;
  return a;
end $$;
-- the same calculations without the caller check, for the alerts and the notify job (never granted to signed-in users)
create or replace function public.pr_cashflow_raw(p uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin perform set_config('waad.pr_sys', 'on', true); return public.pr_cashflow(p, 13); end $$;
create or replace function public.pr_expense_outliers_raw(p uuid, dd int) returns table(date date, account_code text, account text, amount numeric, usual numeric, times numeric, memo text, entry_id uuid)
language plpgsql stable security definer set search_path = public as $$ begin perform set_config('waad.pr_sys', 'on', true); return query select * from public.pr_expense_outliers(p, dd); end $$;
create or replace function public.pr_attrition_raw(p uuid) returns table(employee_id uuid, name text, department text, months int, score int, factors jsonb)
language plpgsql stable security definer set search_path = public as $$ begin perform set_config('waad.pr_sys', 'on', true); return query select * from public.pr_attrition(p); end $$;
create or replace function public.pr_buying_raw(p uuid) returns table(party_id uuid, name text, invoices int, every_days numeric, last_date date, next_date date, late_days int, risk text, avg_amount numeric)
language plpgsql stable security definer set search_path = public as $$ begin perform set_config('waad.pr_sys', 'on', true); return query select * from public.pr_buying(p); end $$;
create or replace function public.pr_stock_raw(p uuid) returns table(item_id uuid, code text, name text, unit text, on_hand numeric, per_day numeric, runs_out date, days_left int, last_sale date, slow boolean, value numeric)
language plpgsql stable security definer set search_path = public as $$ begin perform set_config('waad.pr_sys', 'on', true); return query select * from public.pr_stock(p); end $$;
create or replace function public.pr_expiry_raw(p uuid) returns table(item_id uuid, code text, name text, batch text, expiry date, qty numeric, per_day numeric, unsold numeric)
language plpgsql stable security definer set search_path = public as $$ begin perform set_config('waad.pr_sys', 'on', true); return query select * from public.pr_expiry(p); end $$;
create or replace function public.pr_projects_raw(p uuid) returns table(project_id uuid, name text, start_date date, due_date date, actual numeric, finish date, late_days int, eac numeric, budget numeric, over_pct numeric)
language plpgsql stable security definer set search_path = public as $$ begin perform set_config('waad.pr_sys', 'on', true); return query select * from public.pr_projects(p); end $$;

-- the signed-in user's own alerts (bell): only the parts this person may see
create or replace function public.pr_alerts(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare f boolean; h boolean; s boolean; st boolean; pj boolean; m boolean := public.module_on(p_company, 'finance');
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  f := coalesce(public.fin_can(p_company, 'reports'), false) and m; h := coalesce(public.has_role(p_company, array['owner','admin','hr']), false) and public.module_on(p_company, 'hr');
  s := coalesce(public.fin_can(p_company, 'sales'), false) and public.module_on(p_company, 'sales'); st := coalesce(public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'purch'), false) and public.module_on(p_company, 'stock');
  pj := coalesce(public.fin_can(p_company, 'proj') or public.has_role(p_company, array['owner','admin']), false) and public.module_on(p_company, 'proj');
  if not (f or h or s or st or pj) then return '[]'; end if;
  perform set_config('waad.pr_sys', 'on', true);
  return public.pr_alerts_for(p_company, f, h, s, st, pj);
end $$;

-- phone notifications (notify job): the owner and admins get each alert once a week
create or replace function public.predict_push_due() returns table(user_id uuid, key text, title text, body text, url text)
language plpgsql security definer set search_path = public, auth as $$
declare c record; x jsonb; wk text := to_char(public.riyadh_today(), 'IYYY-IW');
begin
  perform set_config('waad.pr_sys', 'on', true);
  for c in select co.id, co.name from public.companies co where exists(select 1 from public.push_subscriptions ps join public.members m on m.user_id = ps.user_id where m.company_id = co.id and m.role in ('owner','admin')) loop
    for x in select * from jsonb_array_elements(public.pr_alerts_for(c.id, public.module_on(c.id, 'finance'), public.module_on(c.id, 'hr'), public.module_on(c.id, 'sales'), public.module_on(c.id, 'stock'), public.module_on(c.id, 'proj'))) loop
      return query select m.user_id, 'pr:' || (x->>'k') || ':' || c.id || ':' || wk, c.name || ' — ' || 'تنبيه تنبؤي', x->>'ar', x->>'url'
        from public.members m where m.company_id = c.id and m.role in ('owner','admin') and public.member_live(m.employee_id, m.role)
         and exists(select 1 from public.push_subscriptions ps where ps.user_id = m.user_id)
         and not exists(select 1 from public.push_sent s where s.user_id = m.user_id and s.key = 'pr:' || (x->>'k') || ':' || c.id || ':' || wk);
    end loop;
  end loop;
end $$;
-- the owner's weekly e-mail adds the alerts (weekly_report stays as it is; the job asks this separately)
create or replace function public.predict_digest(p_company uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform set_config('waad.pr_sys', 'on', true);
  return public.pr_alerts_for(p_company, public.module_on(p_company, 'finance'), public.module_on(p_company, 'hr'), public.module_on(p_company, 'sales'), public.module_on(p_company, 'stock'), public.module_on(p_company, 'proj'));
end $$;

-- ================= grants =================
do $g$ declare f text; begin
  foreach f in array array['pr_customers_pay(uuid)','pr_cashflow(uuid, int)','pr_year_end(uuid)','pr_expense_outliers(uuid, int)','pr_attrition(uuid)','pr_payroll_next(uuid)','pr_absence(uuid)',
    'pr_overtime(uuid)','pr_leave_build(uuid)','pr_hiring(uuid)','pr_promotion(uuid)','pr_buying(uuid)','pr_suggest(uuid, uuid)','pr_leads(uuid)','pr_reps(uuid)','pr_pos_hours(uuid)',
    'pr_stock(uuid)','pr_suppliers(uuid)','pr_prices(uuid)','pr_expiry(uuid)','pr_projects(uuid)','pr_breakdowns(uuid)','pr_overload(uuid)','pr_alerts(uuid)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon'; execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
  foreach f in array array['pr_alerts_for(uuid, boolean, boolean, boolean, boolean, boolean)','pr_cashflow_raw(uuid)','pr_expense_outliers_raw(uuid, int)','pr_attrition_raw(uuid)','pr_buying_raw(uuid)',
    'pr_stock_raw(uuid)','pr_expiry_raw(uuid)','pr_projects_raw(uuid)','predict_push_due()','predict_digest(uuid)','pr_g_fin(uuid)','pr_g_hr(uuid)','pr_g_sales(uuid)','pr_g_stock(uuid)','pr_g_proj(uuid)','pr_sys()','pr_median(numeric[])'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated';
  end loop;
end $g$;
notify pgrst, 'reload schema';
