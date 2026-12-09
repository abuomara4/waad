-- 0229: group consolidation across currencies (owner's request 2026-12-09, Waad for large companies). A company of the group may keep
-- its books in another currency (`companies.book_currency`); the group reports in its presentation currency
-- (`company_groups.pres_currency`, SAR by default). Translation follows IAS 21 ¶39: assets and liabilities at the closing rate of the
-- report date, income and expenses at the period's average rate (¶40 allows an average when rates do not move much), equity at the
-- company's historical rate, and the difference goes to equity as the foreign-currency translation reserve (¶41). Rates are the
-- group's own figures (`group_fx_rates`, presentation units per 1 unit of the book currency); Waad never invents a rate and refuses a
-- report when one is missing. Eliminations (0142/0199/0200) stay as computed: between companies with different currencies they are
-- reviewed by hand (the screen says so). The original statements are kept as *_local and wrapped.

alter table public.companies add column if not exists book_currency text not null default 'SAR' check (book_currency ~ '^[A-Z]{3}$');
alter table public.companies add column if not exists fx_equity_rate numeric(18,8) check (fx_equity_rate is null or fx_equity_rate > 0);
alter table public.company_groups add column if not exists pres_currency text not null default 'SAR' check (pres_currency ~ '^[A-Z]{3}$');

create table if not exists public.group_fx_rates (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.company_groups(id) on delete cascade,
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  as_of date not null,
  closing numeric(18,8) not null check (closing > 0),
  average numeric(18,8) not null check (average > 0),
  source text check (length(source) <= 200),
  created_at timestamptz not null default now(),
  unique (group_id, currency, as_of)
);
create index if not exists group_fx_rates_g on public.group_fx_rates(group_id, currency, as_of);
alter table public.group_fx_rates enable row level security;
-- read and written by the group's owner (the one who may see the group reports); checked once per query on the set of his groups
create or replace function public.my_group_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select g.id from public.company_groups g where g.owner = (select auth.uid())
$$;
revoke all on function public.my_group_ids() from public, anon;
grant execute on function public.my_group_ids() to authenticated;
create policy group_fx_rates_all on public.group_fx_rates for all using (group_id in (select public.my_group_ids())) with check (group_id in (select public.my_group_ids()));
grant select, insert, update, delete on public.group_fx_rates to authenticated;

-- the group owner sets a company's book currency and its historical equity rate, and the group's presentation currency
create or replace function public.group_currency_set(p_company uuid, p_currency text, p_equity_rate numeric default null) returns void
language plpgsql security definer set search_path = public as $$
declare g uuid;
begin
  select group_id into g from public.companies where id = p_company;
  if g is null then raise exception 'المنشأة ليست في مجموعة'; end if;
  perform public.group_need(g);
  if upper(coalesce(p_currency, '')) !~ '^[A-Z]{3}$' then raise exception 'رمز العملة ثلاثة أحرف لاتينية مثل SAR أو AED'; end if;
  if p_equity_rate is not null and p_equity_rate <= 0 then raise exception 'سعر الصرف يجب أن يكون أكبر من صفر'; end if;
  update public.companies set book_currency = upper(p_currency), fx_equity_rate = p_equity_rate where id = p_company;
end $$;
create or replace function public.group_pres_set(p_group uuid, p_currency text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.group_need(p_group);
  if upper(coalesce(p_currency, '')) !~ '^[A-Z]{3}$' then raise exception 'رمز العملة ثلاثة أحرف لاتينية مثل SAR أو AED'; end if;
  update public.company_groups set pres_currency = upper(p_currency) where id = p_group;
end $$;

-- the factor for each company of the group: {company_id: rate}; kind = closing | average | equity
create or replace function public.group_fx_map(p_group uuid, p_as_of date, p_kind text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare pres text; c record; r numeric; out jsonb := '{}';
begin
  select pres_currency into pres from public.company_groups where id = p_group;
  for c in select id, name, book_currency, fx_equity_rate from public.companies where group_id = p_group loop
    if c.book_currency = pres then r := 1;
    elsif p_kind = 'equity' then
      r := c.fx_equity_rate;
      if r is null then raise exception 'أدخل سعر الصرف التاريخي لحقوق ملكية «%» (%)', c.name, c.book_currency; end if;
    else
      select case when p_kind = 'closing' then x.closing else x.average end into r from public.group_fx_rates x
       where x.group_id = p_group and x.currency = c.book_currency and x.as_of <= p_as_of order by x.as_of desc limit 1;
      if r is null then raise exception 'أدخل سعري الإقفال والمتوسط لعملة % حتى تاريخ %', c.book_currency, p_as_of; end if;
    end if;
    out := out || jsonb_build_object(c.id::text, r);
  end loop;
  return out;
end $$;
-- translate a {company: amount} object with a factor map
create or replace function public.group_fx_apply(p_byc jsonb, p_fx jsonb) returns jsonb
language sql immutable set search_path = public as $$
  select coalesce(jsonb_object_agg(k, round(v::numeric * coalesce((p_fx->>k)::numeric, 1), 2)), '{}'::jsonb) from jsonb_each_text(coalesce(p_byc, '{}')) as e(k, v)
$$;
create or replace function public.group_fx_sum(p_byc jsonb) returns numeric
language sql immutable set search_path = public as $$
  select coalesce(sum(v::numeric), 0) from jsonb_each_text(coalesce(p_byc, '{}')) as e(k, v)
$$;

alter function public.group_income_statement(uuid, date, date) rename to group_is_local;
alter function public.group_balance_sheet(uuid, date) rename to group_bs_local;
alter function public.group_trial_balance(uuid, date) rename to group_tb_local;
alter function public.group_summary(uuid, date, date) rename to group_summary_local;

create function public.group_income_statement(p_group uuid, p_from date, p_to date)
returns table(section text, code text, name text, amount numeric, by_company jsonb, elim numeric)
language plpgsql stable security definer set search_path = public as $$
declare fx jsonb;
begin
  perform public.group_need(p_group);
  fx := public.group_fx_map(p_group, p_to, 'average');
  return query select l.section, l.code, l.name, public.group_fx_sum(public.group_fx_apply(l.by_company, fx)) + coalesce(l.elim, 0), public.group_fx_apply(l.by_company, fx), l.elim
    from public.group_is_local(p_group, p_from, p_to) l order by 1 desc, 2;
end $$;

create function public.group_balance_sheet(p_group uuid, p_as_of date)
returns table(section text, code text, name text, amount numeric, by_company jsonb, elim numeric)
language plpgsql stable security definer set search_path = public as $$
declare fc jsonb; fa jsonb; fe jsonb;
begin
  perform public.group_need(p_group);
  fc := public.group_fx_map(p_group, p_as_of, 'closing'); fa := public.group_fx_map(p_group, p_as_of, 'average'); fe := public.group_fx_map(p_group, p_as_of, 'equity');
  return query
  with l as (select * from public.group_bs_local(p_group, p_as_of)),
  t as (select l.section, l.code, l.name, l.elim,
               public.group_fx_apply(l.by_company, case when l.section in ('asset','liab') then fc when l.code is null then fa else fe end) byc
          from l where l.code is distinct from 'IC'),
  cta as (select k, sum(case when t.section = 'asset' then v::numeric else -v::numeric end) d
            from t cross join lateral jsonb_each_text(t.byc) as e(k, v) group by k)
  select t.section, t.code, t.name, public.group_fx_sum(t.byc) + coalesce(t.elim, 0), t.byc, t.elim from t
  union all
  select l.section, l.code, l.name, l.amount, l.by_company, l.elim from l where l.code = 'IC'
  union all
  select 'equity', 'CTA', 'احتياطي فروق ترجمة العملات الأجنبية', round(sum(cta.d), 2), jsonb_object_agg(cta.k, round(cta.d, 2)), 0::numeric
    from cta having abs(sum(cta.d)) >= 0.005
  order by 1, 2 nulls last;
end $$;

create function public.group_trial_balance(p_group uuid, p_as_of date)
returns table(code text, name text, debit numeric, credit numeric, by_company jsonb, elim numeric)
language plpgsql stable security definer set search_path = public as $$
declare fc jsonb; fa jsonb; fe jsonb;
begin
  perform public.group_need(p_group);
  fc := public.group_fx_map(p_group, p_as_of, 'closing'); fa := public.group_fx_map(p_group, p_as_of, 'average'); fe := public.group_fx_map(p_group, p_as_of, 'equity');
  return query
  with l as (select * from public.group_tb_local(p_group, p_as_of)),
  t as (select l.code, l.name, l.elim, public.group_fx_apply(l.by_company, case a.type when 'asset' then fc when 'liab' then fc when 'equity' then fe else fa end) byc
          from l left join public.group_accounts(p_group) a on a.code = l.code where l.code <> 'IC'),
  d as (select k, sum(v::numeric) s from t cross join lateral jsonb_each_text(t.byc) as e(k, v) group by k)
  select t.code, t.name, greatest(public.group_fx_sum(t.byc) + coalesce(t.elim, 0), 0), greatest(-(public.group_fx_sum(t.byc) + coalesce(t.elim, 0)), 0), t.byc, t.elim from t
  union all
  select l.code, l.name, l.debit, l.credit, l.by_company, l.elim from l where l.code = 'IC'
  union all
  select 'CTA', 'احتياطي فروق ترجمة العملات الأجنبية', greatest(-sum(d.s), 0), greatest(sum(d.s), 0), jsonb_object_agg(d.k, round(-d.s, 2)), 0::numeric
    from d having abs(sum(d.s)) >= 0.005
  order by 1;
end $$;

create function public.group_summary(p_group uuid, p_from date, p_to date)
returns table(company_id uuid, name text, sales numeric, sales_n bigint, collected numeric, purchases numeric, payroll numeric,
              headcount bigint, revenue numeric, expense numeric, profit numeric, cash numeric)
language plpgsql stable security definer set search_path = public as $$
declare fa jsonb; fc jsonb;
begin
  perform public.group_need(p_group);
  fa := public.group_fx_map(p_group, p_to, 'average'); fc := public.group_fx_map(p_group, p_to, 'closing');
  return query select s.company_id, s.name, round(s.sales * (fa->>s.company_id::text)::numeric, 2), s.sales_n, round(s.collected * (fa->>s.company_id::text)::numeric, 2),
    round(s.purchases * (fa->>s.company_id::text)::numeric, 2), round(s.payroll * (fa->>s.company_id::text)::numeric, 2), s.headcount,
    round(s.revenue * (fa->>s.company_id::text)::numeric, 2), round(s.expense * (fa->>s.company_id::text)::numeric, 2), round(s.profit * (fa->>s.company_id::text)::numeric, 2),
    round(s.cash * (fc->>s.company_id::text)::numeric, 2)
    from public.group_summary_local(p_group, p_from, p_to) s;
end $$;

-- the group's currencies for the screen: presentation currency, each company's book currency and equity rate, the rates entered
create or replace function public.group_fx_info(p_group uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.group_need(p_group);
  return jsonb_build_object('pres', (select pres_currency from public.company_groups where id = p_group),
    'companies', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'currency', c.book_currency, 'equity_rate', c.fx_equity_rate) order by c.created_at)
       from public.companies c where c.group_id = p_group), '[]'),
    'rates', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'currency', r.currency, 'as_of', r.as_of, 'closing', r.closing, 'average', r.average, 'source', r.source) order by r.as_of desc, r.currency)
       from public.group_fx_rates r where r.group_id = p_group), '[]'));
end $$;

revoke all on function public.group_income_statement(uuid, date, date), public.group_balance_sheet(uuid, date), public.group_trial_balance(uuid, date),
  public.group_summary(uuid, date, date), public.group_currency_set(uuid, text, numeric), public.group_pres_set(uuid, text), public.group_fx_info(uuid) from public, anon;
grant execute on function public.group_income_statement(uuid, date, date), public.group_balance_sheet(uuid, date), public.group_trial_balance(uuid, date),
  public.group_summary(uuid, date, date), public.group_currency_set(uuid, text, numeric), public.group_pres_set(uuid, text), public.group_fx_info(uuid) to authenticated;
revoke all on function public.group_is_local(uuid, date, date), public.group_bs_local(uuid, date), public.group_tb_local(uuid, date), public.group_summary_local(uuid, date, date),
  public.group_fx_map(uuid, date, text), public.group_fx_apply(jsonb, jsonb), public.group_fx_sum(jsonb) from public, anon, authenticated;
notify pgrst, 'reload schema';
