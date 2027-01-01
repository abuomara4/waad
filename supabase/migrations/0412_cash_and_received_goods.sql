-- 0412: figures that differed from one screen to another.
-- 1) «النقد والبنك» on the dashboards counted accounts 1110 and 1120 alone, while the financial statements and the ratios count everything under 1100: a second
-- bank account or a cash custody was missing from the first. One list now, for the screens that show cash.
create or replace function public.cash_codes(p_company uuid) returns text[]
language sql stable security definer set search_path = public as $$
  with a as (select code from public.accounts where company_id = p_company and parent_code = '1100')
  select coalesce(array_agg(x.code order by x.code), '{1110,1120}') from public.accounts x where x.company_id = p_company and not x.is_header and (x.parent_code = '1100' or x.parent_code in (select code from a))
$$;
revoke all on function public.cash_codes(uuid) from public, anon, authenticated;
do $$
declare f text; co text; a text; b text; n int; want int; d text; o oid;
begin
  foreach f in array array['dash_metric:1:l.account_code in (''1110'',''1120''):p_company', 'dash_metric_sys:1:l.account_code in (''1110'',''1120''):p_company',
    'kri_metric:1:l.account_code in (''1110'',''1120''):p_company', 'company_analytics:1:l.account_code in (''1110'',''1120''):p_company', 'group_summary_local:1:l.account_code in (''1110'',''1120''):c.id',
    'pr_cashflow:2:(a.code in (''1110'',''1120'') or a.parent_code in (''1110'',''1120'')):p_company', 'owner_report_x:1:(a.code in (''1110'',''1120'') or a.parent_code in (''1110'',''1120'')):p_company'] loop
    want := split_part(f, ':', 2)::int; a := split_part(f, ':', 3); co := split_part(f, ':', 4);
    select p.oid into strict o from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = split_part(f, ':', 1); d := pg_get_functiondef(o);
    b := case when a like 'l.%' then 'l.account_code' else 'a.code' end || ' = any((select public.cash_codes(' || co || '))::text[])';
    n := (length(d) - length(replace(d, a, ''))) / length(a);
    if n = 0 and position(b in d) > 0 then continue; end if;
    if n <> want then raise exception '0412: % is not as expected (%)', split_part(f, ':', 1), n; end if;
    d := replace(d, a, b);
    if f like 'company_analytics:%' then d := replace(d, 'public.an_balance(p_company, array[''1110'',''1120''], ', 'public.an_balance(p_company, public.cash_codes(p_company), '); end if;
    execute d;
  end loop;
end $$;
-- 2) goods received and not yet invoiced (2150) are owed but are no supplier's invoice: the statements add them to payables, the ratios and the aging do not.
-- The ratios now say how much it is, so the two can be matched.
do $$
declare d text := pg_get_functiondef('public.fin_ratios(uuid, date, date)'::regprocedure);
  a text := '''receivables'', ar, ''payables'', ap,';
  b text := '''receivables'', ar, ''payables'', ap, ''grni'', (select coalesce(sum(g.credit - g.debit), 0) from public.jl_rows(p_company) g join public.journal_entries ge on ge.id = g.entry_id where g.company_id = p_company and g.account_code = ''2150'' and ge.date <= p_to),';
begin
  if position('''grni''' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception '0412: fin_ratios is not as expected'; end if;
  execute replace(d, a, b);
end $$;
-- 3) the yearly stock turnover of the supply-chain dashboard averaged two balances and counted sales alone; the stock figures average every month's end and
-- count returns and material used. The dashboard now uses the second way: one period, one figure.
do $$
declare d text := pg_get_functiondef('public.scm_dashboard(uuid, date, date)'::regprocedure);
  a text := '''turns'', case when v0 + v1 > 0 then round(cogs / ((v0 + v1) / 2) * 365.0 / (p_to - p_from + 1), 2) end,';
  b text := '''turns'', (with pt as (select distinct z.pd from (select p_from - 1 pd union all select p_to union all select (date_trunc(''month'', g) + interval ''1 month - 1 day'')::date from generate_series(p_from, p_to, interval ''1 month'') g) z where z.pd <= p_to and z.pd >= p_from - 1),
      mv as materialized (select sm.date, sm.source, sm.qty, sm.value from public.stock_moves sm where sm.company_id = p_company and sm.warehouse_id = any(whs) and sm.date <= p_to)
      select case when avg(q.b) > 0 then round(coalesce((select -sum(u.value) from mv u where u.date >= p_from and (u.source in (''sale'',''return'') or (u.source = ''production'' and u.qty < 0))), 0) / avg(q.b) * 365.0 / (p_to - p_from + 1), 2) end
        from (select (select coalesce(sum(m.value), 0) from mv m where m.date <= pt.pd) b from pt) q),';
begin
  if position('mv as materialized (select sm.date' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception '0412: scm_dashboard is not as expected'; end if;
  execute replace(d, a, b);
end $$;
-- 4) a recurring invoice whose lines carry no price issued an invoice of 0.00
do $$
declare d text := pg_get_functiondef('public.recurring_issue(uuid)'::regprocedure); a text := '  if r.next_date > public.riyadh_today() then raise exception ''لم يحن موعدها بعد''; end if;';
begin
  if position('from jsonb_array_elements(r.lines) x), 0) <= 0' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception '0412: recurring_issue is not as expected'; end if;
  execute replace(d, a, a || '
  if coalesce((select sum(coalesce((x->>''qty'')::numeric, 0) * coalesce((x->>''price'')::numeric, 0)) from jsonb_array_elements(r.lines) x), 0) <= 0 then raise exception ''الفاتورة المتكررة بلا سعر: افتحها واكتب سعر البنود أولا'' using errcode = ''22023''; end if;');
end $$;
