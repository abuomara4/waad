-- 0175: prescriptive analytics (owner's request, from the predictive & prescriptive analytics lecture: «what should we do?»).
-- The forecasts of 0167 stay as they are; this adds what the app needs to recommend actions and to test «what if»:
--  1. pr_cashflow (redefined from 0169, every figure unchanged) also returns each week's parts — customers' collections, recurring
--     invoices, supplier bills, loan instalments, payroll, VAT, iqama renewals, other spending — and the documents behind the
--     collections and the bills of the 13 weeks, so a scenario can move one of them and a recommendation can name them;
--  2. pr_profit_base: the last 12 complete months of sales, cost of goods sold (5100, as in the income statement) and the other
--     expenses, for break-even and target-profit questions.
-- The calculations on top of these (what if, goal seek, recommendations) are pure functions in the app (app/src/whatif.js) with tests.

create or replace function public.pr_cashflow(p_company uuid, p_weeks int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d date := public.riyadh_today(); k int := least(greatest(coalesce(p_weeks, 13), 4), 26); exps jsonb; bal numeric; pay numeric; payday int; other numeric; w jsonb := '[]'; i int;
        ws date; we date; cin numeric; cout numeric; low int; vat_due numeric; ren jsonb;
        p_ar numeric; p_rec numeric; p_bills numeric; p_loans numeric; p_pay numeric; p_vat numeric; p_ren numeric; bills jsonb;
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
  ren := public.expat_renewals_raw(p_company)->'by_month';
  -- each expected collection keeps its customer (name, risk) so a recommendation can name who to call
  select coalesce(jsonb_agg(x || jsonb_build_object('name', c.name, 'risk', c.risk, 'late', c.avg_late)), '[]') into exps
    from public.pr_customers_pay(p_company) c, jsonb_array_elements(c.expected) x;
  for i in 0..k - 1 loop
    ws := d + i * 7; we := ws + 6;
    p_ar := coalesce((select sum((x->>'rem')::numeric) from jsonb_array_elements(exps) x where greatest((x->>'expected')::date, d) between ws and we), 0);
    p_rec := coalesce((select sum((select sum((l->>'qty')::numeric * (l->>'price')::numeric) from jsonb_array_elements(r.lines) l) * 1.15) from public.recurring_invoices r
                      where r.company_id = p_company and r.active and r.next_date between ws and we), 0);
    p_bills := coalesce((select sum(b.total - public.paid_on(b.id)) from public.purchase_bills b where b.company_id = p_company and b.status = 'posted' and b.total - public.paid_on(b.id) > 0.009
                       and greatest(b.due_date, d) between ws and we), 0);
    p_loans := coalesce((select sum(principal + profit) from public.facility_instalments where company_id = p_company and paid_on is null and greatest(due, d) between ws and we), 0);
    p_pay := case when exists(select 1 from generate_series(ws, we, interval '1 day') g where extract(day from g)::int = least(payday, extract(day from (date_trunc('month', g) + interval '1 month - 1 day'))::int)) then pay else 0 end;
    p_vat := case when exists(select 1 from generate_series(ws, we, interval '1 day') g where extract(day from g) = 28 and extract(month from g)::int % 3 = 1) then vat_due else 0 end;
    p_ren := coalesce((select sum((x->>'amount')::numeric) from jsonb_array_elements(ren) x where (x->>'month')::date between ws and we
                       or ((x->>'month')::date < d and i = 0)), 0);
    cin := p_ar + p_rec;
    cout := p_bills + p_loans + p_pay + p_vat + p_ren + other;
    bal := bal + cin - cout;
    w := w || jsonb_build_object('week', ws, 'in', round(cin, 2), 'out', round(cout, 2), 'balance', round(bal, 2), 'low', bal < pay,
      'parts', jsonb_build_object('ar', round(p_ar, 2), 'rec', round(p_rec, 2), 'bills', round(p_bills, 2), 'loans', round(p_loans, 2), 'pay', round(p_pay, 2),
                                  'vat', round(p_vat, 2), 'ren', round(p_ren, 2), 'other', round(other, 2)));
  end loop;
  select min((x->>'i')::int) into low from (select jsonb_build_object('i', n, 'b', e) x from jsonb_array_elements(w) with ordinality t(e, n) where (e->>'low')::boolean) q;
  -- the supplier bills that fall in the period (for «ask to defer» recommendations and the «delay payments» scenario)
  select coalesce(jsonb_agg(jsonb_build_object('no', b.no, 'name', p.name, 'due', greatest(b.due_date, d), 'rem', round(b.total - public.paid_on(b.id), 2)) order by greatest(b.due_date, d)), '[]') into bills
    from public.purchase_bills b join public.parties p on p.id = b.party_id
   where b.company_id = p_company and b.status = 'posted' and b.total - public.paid_on(b.id) > 0.009 and greatest(b.due_date, d) <= d + k * 7 - 1;
  return jsonb_build_object('weeks', w, 'payroll', round(pay, 2), 'other_weekly', round(other, 2), 'vat_due', round(vat_due, 2), 'first_low_week', low,
    'opening', round(coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                     where l.company_id = p_company and (a.code in ('1110','1120') or a.parent_code in ('1110','1120'))), 0), 2),
    'collections', (select coalesce(jsonb_agg(jsonb_build_object('no', x->>'no', 'name', x->>'name', 'risk', (x->>'risk')::int, 'rem', (x->>'rem')::numeric,
                       'expected', greatest((x->>'expected')::date, d), 'due', (x->>'due')::date) order by greatest((x->>'expected')::date, d)), '[]')
                      from jsonb_array_elements(exps) x where greatest((x->>'expected')::date, d) <= d + k * 7 - 1),
    'bills', bills);
end $$;

-- the last 12 complete months, by month: sales (revenue accounts), cost of goods sold (5100) and the other expenses
-- (closing entries left out, as in pr_year_end). Break-even and target sales are worked out from these in the app.
create or replace function public.pr_profit_base(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d date := public.riyadh_today();
begin
  if not public.pr_g_fin(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (select jsonb_build_object('months', coalesce(jsonb_agg(jsonb_build_object('month', to_char(g, 'YYYY-MM'), 'rev', round(m.rev, 2), 'cogs', round(m.cogs, 2), 'opex', round(m.opex, 2)) order by g), '[]'))
    from generate_series(date_trunc('month', d) - interval '12 months', date_trunc('month', d) - interval '1 month', interval '1 month') g
    cross join lateral (select coalesce(sum(case when a.type = 'rev' then l.credit - l.debit end), 0) rev,
                               coalesce(sum(case when a.type = 'exp' and a.code = '5100' then l.debit - l.credit end), 0) cogs,
                               coalesce(sum(case when a.type = 'exp' and a.code <> '5100' then l.debit - l.credit end), 0) opex
                          from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                         where l.company_id = p_company and a.type in ('rev','exp') and e.source <> 'closing' and e.date >= g and e.date < g + interval '1 month') m);
end $$;
revoke all on function public.pr_profit_base(uuid) from public, anon;
grant execute on function public.pr_profit_base(uuid) to authenticated;
