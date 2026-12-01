-- 0176: batch two of prescriptive analytics (owner's plan): a range for cash instead of one figure (Monte Carlo, run in the app),
-- and how accurate the forecasts have been (a backtest on the company's own past months).
--  1. forecast_trend: the same least-squares trend as forecast_linear, without the floor at zero — profit can be a loss.
--     pr_year_end (0167) used forecast_linear, which turned every forecast monthly loss into 0 and overstated the year-end profit
--     of a company losing money; it is redefined here with forecast_trend (nothing else changes).
--  2. pr_cash_risk: what the simulation needs — every open customer invoice, each customer's past delays (days after the due
--     date, as pr_customers_pay counts them), all customers' delays (for a customer with no history yet), and the other spending
--     of the last 90 days in 13 weekly buckets (they add up to the forecast's 90-day figure).
--  3. pr_backtest (pure) and pr_accuracy: for each of the last 6 complete months, the forecast that the same method would have
--     made from the 12 months before it, against what happened (sales and profit); and for invoices paid in the last 180 days, the
--     payment date the collections forecast would have expected (from that customer's invoices paid before the due date) against
--     the real one.

create or replace function public.forecast_trend(p_vals numeric[], p_ahead int) returns numeric[]
language plpgsql immutable set search_path = public as $$
declare n int := coalesce(array_length(p_vals, 1), 0); sx numeric := 0; sy numeric := 0; sxy numeric := 0; sxx numeric := 0; a numeric; b numeric; out numeric[] := '{}'; i int;
begin
  if n = 0 then return array_fill(0::numeric, array[p_ahead]); end if;
  for i in 1..n loop sx := sx + i; sy := sy + p_vals[i]; sxy := sxy + i * p_vals[i]; sxx := sxx + i * i; end loop;
  b := case when n * sxx - sx * sx = 0 then 0 else (n * sxy - sx * sy) / (n * sxx - sx * sx) end; a := (sy - b * sx) / n;
  for i in 1..p_ahead loop out := out || round(a + b * (n + i), 2); end loop;
  return out;
end $$;
revoke all on function public.forecast_trend(numeric[], int) from public, anon;
grant execute on function public.forecast_trend(numeric[], int) to authenticated;

-- pr_year_end of 0167 with forecast_trend for the monthly profit (a loss stays a loss); every other line unchanged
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
  fc := public.forecast_trend(hist, 12 - m + 1);
  frac := (d - date_trunc('month', d)::date + 1)::numeric / extract(day from (date_trunc('month', d) + interval '1 month - 1 day'));
  q0 := date_trunc('quarter', d)::date; qe := (q0 + interval '3 months - 1 day')::date;
  select coalesce(sum(credit - debit), 0) into vo from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where l.company_id = p_company and l.account_code = '2200' and e.date between q0 and d;
  select coalesce(sum(debit - credit), 0) into vi from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where l.company_id = p_company and l.account_code = '1400' and e.date between q0 and d;
  return jsonb_build_object('ytd', round(ytd, 2), 'rest', round(coalesce((select sum(x) from unnest(fc) x), 0) - coalesce(fc[1], 0) * frac, 2),
    'year_end', round(ytd + coalesce((select sum(x) from unnest(fc) x), 0) - coalesce(fc[1], 0) * frac, 2), 'history', to_jsonb(hist),
    'vat', jsonb_build_object('from', q0, 'to', qe, 'due_by', (qe + interval '1 month')::date, 'output', round(vo, 2), 'input', round(vi, 2), 'so_far', round(vo - vi, 2),
       'expected', round((vo - vi) / greatest((d - q0 + 1)::numeric / (qe - q0 + 1), 0.05), 2)));
end $$;

-- what the cash simulation draws from (see the header). Same invoices and the same filter as pr_customers_pay.
create or replace function public.pr_cash_risk(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d date := public.riyadh_today();
begin
  if not public.pr_g_fin(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (
    with inv as (select i.id, i.party_id, i.no, i.due_date, i.total - public.paid_on(i.id) rem,
                        (select max(p.date) from public.payments p where p.invoice_id = i.id) last_pay
                   from public.sales_invoices i where i.company_id = p_company and i.status = 'posted' and not i.is_opening and i.date > d - 730 and public.branch_ok(p_company, i.branch_id)),
         paid as (select party_id, greatest(last_pay - due_date, 0) late from inv where rem <= 0.009 and last_pay is not null)
    select jsonb_build_object(
      'today', d,
      'open', coalesce((select jsonb_agg(jsonb_build_object('no', no, 'party', party_id, 'due', due_date, 'rem', round(rem, 2)) order by due_date, no) from inv where rem > 0.009), '[]'),
      'delays', coalesce((select jsonb_object_agg(party_id, ds) from (select party_id, jsonb_agg(late order by late) ds from paid group by party_id) q), '{}'),
      'all', coalesce((select jsonb_agg(late order by late) from paid), '[]'),
      'other', (select jsonb_agg(round(coalesce((select sum(amount) from public.payments where company_id = p_company and direction = 'out' and bill_id is null
                                                    and date > greatest(d - 7 * (w + 1), d - 90) and date <= d - 7 * w), 0), 2) order by w) from generate_series(0, 12) w)));
end $$;
revoke all on function public.pr_cash_risk(uuid) from public, anon;
grant execute on function public.pr_cash_risk(uuid) to authenticated;

-- pure: for each of the last p_k points of a series, the trend forecast from the (up to 12) points before it — at least 3 needed
create or replace function public.pr_backtest(p_vals numeric[], p_k int, p_signed boolean) returns jsonb
language plpgsql immutable set search_path = public as $$
declare n int := coalesce(array_length(p_vals, 1), 0); out jsonb := '[]'; t int; s int;
begin
  for t in greatest(n - p_k + 1, 4)..n loop
    s := greatest(1, t - 12);
    out := out || jsonb_build_object('i', t, 'actual', p_vals[t],
      'predicted', (case when p_signed then public.forecast_trend(p_vals[s:t - 1], 1) else public.forecast_linear(p_vals[s:t - 1], 1) end)[1]);
  end loop;
  return out;
end $$;
revoke all on function public.pr_backtest(numeric[], int, boolean) from public, anon;
grant execute on function public.pr_backtest(numeric[], int, boolean) to authenticated;

create or replace function public.pr_accuracy(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d date := public.riyadh_today(); months date[]; rev numeric[]; prof numeric[]; first_m date; k int;
begin
  if not public.pr_g_fin(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  -- 18 complete months, starting no earlier than the company's first entry (months before it would be zeros, not history)
  first_m := (select date_trunc('month', min(e.date))::date from public.journal_entries e where e.company_id = p_company and e.source <> 'closing');
  months := array(select g::date from generate_series(greatest(date_trunc('month', d) - interval '18 months', coalesce(first_m, date_trunc('month', d))), date_trunc('month', d) - interval '1 month', interval '1 month') g order by g);
  rev := array(select coalesce((select sum(l.credit - l.debit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                  where l.company_id = p_company and a.type = 'rev' and e.source <> 'closing' and e.date >= m and e.date < m + interval '1 month'), 0) from unnest(months) m);
  prof := array(select coalesce((select sum(case when a.type = 'rev' then l.credit - l.debit else l.debit - l.credit end * case when a.type = 'rev' then 1 else -1 end)
                   from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                  where l.company_id = p_company and a.type in ('rev','exp') and e.source <> 'closing' and e.date >= m and e.date < m + interval '1 month'), 0) from unnest(months) m);
  k := coalesce(array_length(months, 1), 0);
  return jsonb_build_object(
    'months', to_jsonb(array(select to_char(m, 'YYYY-MM') from unnest(months) m)),
    'sales', public.pr_backtest(rev, 6, false), 'profit', public.pr_backtest(prof, 6, true),
    'collections', coalesce((
      with inv as (select i.id, i.no, i.party_id, i.due_date, i.total - public.paid_on(i.id) rem,
                          (select max(p.date) from public.payments p where p.invoice_id = i.id) last_pay
                     from public.sales_invoices i where i.company_id = p_company and i.status = 'posted' and not i.is_opening and i.date > d - 910 and public.branch_ok(p_company, i.branch_id)),
           paid as (select * from inv where rem <= 0.009 and last_pay is not null)
      select jsonb_agg(jsonb_build_object('no', x.no, 'due', x.due_date, 'actual', x.last_pay, 'predicted', x.due_date + x.late, 'err', x.last_pay - (x.due_date + x.late)) order by x.last_pay)
        from (select p.no, p.due_date, p.last_pay,
                     coalesce(round((select avg(greatest(q.last_pay - q.due_date, 0)) from paid q where q.party_id = p.party_id and q.id <> p.id and q.last_pay < p.due_date))::int, 0) late
                from paid p where p.last_pay > d - 180) x), '[]'));
end $$;
revoke all on function public.pr_accuracy(uuid) from public, anon;
grant execute on function public.pr_accuracy(uuid) to authenticated;
