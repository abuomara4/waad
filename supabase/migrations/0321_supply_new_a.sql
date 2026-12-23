-- 0321: supply chain — the «غير موجودة» list, group A (planning, purchasing to order, imports, transfer requests, count approval).
-- Nothing here states a law, a customs rule or a rate: every limit is a company setting, and Waad claims no link with any authority
-- (customs, SABER, ports): it keeps the shipment's papers and dates, the user deals with the authority.
--   1. Seasons (Ramadan, the two Eids, school, the company's own): dated windows per year; the history of each item inside the
--      windows of a kind against its normal days gives its season index; next month's figure = the normal daily rate × each day's index.
--   2. Forecast accuracy: the month's figure is kept before the month starts (forecast_snaps, by the planner or the daily job), then
--      compared with what really went out: weighted error, bias, and whether the planner's own figures did better than the calculated.
--   3. Safety stock from the variability of demand and of the supplier's lead time at the service level chosen per value class;
--      reorder level = demand over the lead time + safety stock, written to the items by a person with the reason kept.
--   4. Master production schedule (MPS): an approved plan per month of the made items; released as planned production orders,
--      so material planning (mrp_plan) works from the approved plan.
--   5. Monthly sales and operations planning (S&OP): the month's figures (demand, revenue, production, purchases, stock) kept
--      in a version signed by sales, operations and finance, then approved by the owner or admin. Printable.
--   6. Distribution planning: what each branch warehouse needs for its cover days against what the central warehouse can spare
--      (shared out in proportion when short), turned into transfer requests.
--   7. Purchasing to a sales order: a purchase line keeps the sales line it was bought for; drop shipping: the supplier delivers to
--      the customer, Waad records the receipt and the delivery together (stock in and reserved for that order, out at invoicing).
--   8. Shipment files (container, bill of lading, ports, dates) holding several purchase orders, clearance stages and papers,
--      Incoterms 2020 on purchase and sales orders, goods in transit that are already the company's, optional month-end entry.
--   9. Transfer requests from a branch, approved by the sending side (never by the requester), which makes the transfer.
--  10. Count differences above the company's limits need an approval by a manager who did not count before they are posted.
-- Existing companies keep what they had: every new rule is a setting that starts off.

create or replace function public.c09_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i] in src) = 0 then raise exception '0321: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    src := replace(src, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.c09_patch(regprocedure, text[]) from public, anon, authenticated;

-- ================= 0. the settings of this group =================
create table public.scm_settings (
  company_id uuid primary key references public.companies(id) on delete cascade,
  trq_required boolean not null default false,                 -- transfers only through an approved request (owner/admin excepted)
  count_appr_amt numeric(14,2) not null default 0 check (count_appr_amt >= 0),    -- 0 = off: total of the differences (both ways)
  count_appr_line numeric(14,2) not null default 0 check (count_appr_line >= 0),  -- 0 = off: one item's difference
  ss_a numeric(5,2) not null default 98, ss_b numeric(5,2) not null default 95, ss_c numeric(5,2) not null default 90,
  ss_lead_days int not null default 14 check (ss_lead_days between 1 and 365),
  dist_cover_days int not null default 30 check (dist_cover_days between 1 and 365),
  updated_by uuid, updated_at timestamptz not null default now(),
  check (ss_a in (80,85,90,95,97.5,98,99,99.5,99.9) and ss_b in (80,85,90,95,97.5,98,99,99.5,99.9) and ss_c in (80,85,90,95,97.5,98,99,99.5,99.9))
);
create or replace function public.scm_cfg(p_company uuid) returns public.scm_settings
language plpgsql stable security definer set search_path = public as $$
declare s public.scm_settings;
begin
  select * into s from public.scm_settings where company_id = p_company;
  if not found then
    s.company_id := p_company; s.trq_required := false; s.count_appr_amt := 0; s.count_appr_line := 0; s.ss_a := 98; s.ss_b := 95; s.ss_c := 90; s.ss_lead_days := 14; s.dist_cover_days := 30; end if;
  return s;
end $$;
create or replace function public.scm_settings_get(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return to_jsonb(public.scm_cfg(p_company)) - 'updated_by';
end $$;
create or replace function public.scm_settings_set(p_company uuid, p_doc jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare s public.scm_settings;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','finance']), false) then raise exception 'هذا الإعداد للمالك أو الإدارة أو المالية' using errcode = '42501'; end if;
  insert into public.scm_settings(company_id) values (p_company) on conflict do nothing;
  select * into s from public.scm_settings where company_id = p_company for update;
  update public.scm_settings set
    trq_required = coalesce((p_doc->>'trq_required')::boolean, s.trq_required),
    count_appr_amt = coalesce(nullif(p_doc->>'count_appr_amt', '')::numeric, s.count_appr_amt), count_appr_line = coalesce(nullif(p_doc->>'count_appr_line', '')::numeric, s.count_appr_line),
    ss_a = coalesce(nullif(p_doc->>'ss_a', '')::numeric, s.ss_a), ss_b = coalesce(nullif(p_doc->>'ss_b', '')::numeric, s.ss_b), ss_c = coalesce(nullif(p_doc->>'ss_c', '')::numeric, s.ss_c),
    ss_lead_days = coalesce(nullif(p_doc->>'ss_lead_days', '')::int, s.ss_lead_days), dist_cover_days = coalesce(nullif(p_doc->>'dist_cover_days', '')::int, s.dist_cover_days),
    updated_by = (select auth.uid()), updated_at = now()
   where company_id = p_company;
exception when check_violation then raise exception 'قيمة غير صحيحة في الإعدادات: راجع النسب والحدود';
end $$;

-- the months of demand of the stock items (sold less returned, and what production consumed), as demand_forecast counts it
create or replace function public.scm_demand(p_company uuid, p_from date, p_to date, p_wh uuid[]) returns table(item_id uuid, date date, q numeric)
language sql stable security definer set search_path = public as $$
  select m.item_id, m.date, -sum(m.qty) from public.stock_moves m
   where m.company_id = p_company and m.date between p_from and p_to and (m.source in ('sale','return') or (m.source = 'production' and m.qty < 0))
     and (p_wh is null or coalesce(m.warehouse_id = any(p_wh), false))
   group by 1, 2
$$;
create or replace function public.scm_reader(p_company uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not (coalesce(public.fin_can(p_company, 'stock'), false) or coalesce(public.fin_can(p_company, 'purch'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
end $$;

-- ================= 1. seasons =================
create table public.supply_seasons (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('ramadan','eid_fitr','eid_adha','school','national','custom')),
  name text not null check (length(btrim(name)) between 2 and 120),
  starts date not null, ends date not null, check (ends >= starts and ends - starts <= 120),
  factor numeric(6,2) check (factor is null or factor between -95 and 500),   -- the planner's expected change in % when the item has no history in such a season
  src text not null default 'manual' check (src in ('manual','umalqura')),
  active boolean not null default true,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index supply_seasons_co on public.supply_seasons(company_id, starts);
create or replace function public.season_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare sid uuid := nullif(p_doc->>'id', '')::uuid; a date := nullif(p_doc->>'starts', '')::date; b date := nullif(p_doc->>'ends', '')::date;
begin
  perform public.scm_reader(p_company);
  if a is null or b is null or b < a then raise exception 'تاريخ النهاية بعد تاريخ البداية'; end if;
  if b - a > 120 then raise exception 'الموسم لا يزيد على 120 يوما'; end if;
  if sid is null then
    insert into public.supply_seasons(company_id, kind, name, starts, ends, factor, src) values (p_company, coalesce(p_doc->>'kind', 'custom'), btrim(p_doc->>'name'), a, b, nullif(p_doc->>'factor', '')::numeric,
      case when p_doc->>'src' = 'umalqura' then 'umalqura' else 'manual' end) returning id into sid;
  else
    update public.supply_seasons set kind = coalesce(p_doc->>'kind', kind), name = btrim(coalesce(p_doc->>'name', name)), starts = a, ends = b, factor = nullif(p_doc->>'factor', '')::numeric,
      active = coalesce((p_doc->>'active')::boolean, active) where id = sid and company_id = p_company;
    if not found then raise exception 'الموسم غير موجود'; end if;
  end if;
  return sid;
exception when check_violation then raise exception 'راجع نوع الموسم واسمه ونسبة التغيير (من −95%% إلى 500%%)';
end $$;
-- the dated windows the browser worked out from the Umm al-Qura calendar: one per kind and start, never twice
create or replace function public.season_bulk(p_company uuid, p_rows jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare r jsonb; n int := 0;
begin
  perform public.scm_reader(p_company);
  if jsonb_array_length(coalesce(p_rows, '[]')) > 60 then raise exception 'حد أقصى 60 موسما في المرة'; end if;
  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]')) loop
    continue when exists(select 1 from public.supply_seasons where company_id = p_company and kind = r->>'kind' and abs(starts - (r->>'starts')::date) <= 5);
    perform public.season_save(p_company, r || '{"src":"umalqura"}'); n := n + 1;
  end loop;
  return n;
end $$;

-- the season forecast of a month: per item the normal daily rate (days outside every season) and an index per kind of season
-- (its days' rate ÷ the normal rate, from at least 7 days of history in that kind), else the planner's % for that season, else 1
create or replace function public.season_forecast(p_company uuid, p_month date default null, p_hist int default 24) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m0 date := date_trunc('month', public.riyadh_today())::date; tm date := date_trunc('month', coalesce(p_month, (m0 + interval '1 month')::date))::date; k int := least(greatest(coalesce(p_hist, 24), 6), 36);
  h0 date; h1 date := m0 - 1; wh uuid[] := public.stock_wh_scope(p_company);
begin
  perform public.scm_reader(p_company);
  if tm < m0 or tm > (m0 + interval '12 months')::date then raise exception 'الشهر من الحالي حتى 12 شهرا قادما'; end if;
  h0 := (m0 - make_interval(months => k))::date;
  return jsonb_build_object('month', to_char(tm, 'YYYY-MM'), 'from', h0, 'to', h1,
    'seasons', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'kind', s.kind, 'name', s.name, 'starts', s.starts, 'ends', s.ends, 'factor', s.factor) order by s.starts) from public.supply_seasons s
                          where s.company_id = p_company and s.active and s.ends >= tm and s.starts < (tm + interval '1 month')::date), '[]'),
    'rows', coalesce((
   with sz as materialized (select kind, starts, ends, factor from public.supply_seasons where company_id = p_company and active),
   dk as materialized (select g::date d, (select s.kind from sz s where g::date between s.starts and s.ends order by s.starts limit 1) kind from generate_series(h0, h1, interval '1 day') g),
   u as materialized (select * from public.scm_demand(p_company, h0, h1, wh)),
   f as (select u.item_id, min(u.date) f from u where u.q > 0 group by 1),
   -- per item and kind of day (null = normal): its demand and the number of such days since its first sale
   ik as (select f.item_id, dk.kind, count(*) nd, coalesce(sum(u.q), 0) q from f join dk on dk.d >= f.f left join u on u.item_id = f.item_id and u.date = dk.d group by 1, 2),
   b as (select item_id, case when nd > 0 then greatest(q, 0) / nd end base, nd from ik where kind is null),
   ix as (select ik.item_id, ik.kind, ik.nd, case when ik.nd >= 7 and b.base > 0 then round(greatest(ik.q, 0) / ik.nd / b.base, 3) end idx from ik join b on b.item_id = ik.item_id where ik.kind is not null),
   td as (select g::date d, (select s.kind from sz s where g::date between s.starts and s.ends order by s.starts limit 1) kind,
                 (select s.factor from sz s where g::date between s.starts and s.ends order by s.starts limit 1) factor from generate_series(tm, (tm + interval '1 month' - interval '1 day')::date, interval '1 day') g),
   fc as (select b.item_id, b.base, count(td.d) days,
            sum(b.base * coalesce((select ix.idx from ix where ix.item_id = b.item_id and ix.kind = td.kind), case when td.factor is not null then 1 + td.factor / 100 end, 1)) q,
            count(td.d) filter (where td.kind is not null) sdays from b cross join td group by b.item_id, b.base)
   select jsonb_agg(jsonb_build_object('item', i.id, 'code', i.code, 'name', i.name, 'unit', i.unit, 'base', round(fc.base, 3), 'flat', round(fc.base * fc.days, 2), 'season', round(fc.q, 2), 'sdays', fc.sdays,
      'idx', (select jsonb_object_agg(ix.kind, ix.idx) from ix where ix.item_id = i.id and ix.idx is not null), 'plan', dp.qty, 'reason', dp.reason) order by fc.q - fc.base * fc.days desc, i.code)
     from fc join public.items i on i.id = fc.item_id left join public.demand_plans dp on dp.item_id = i.id and dp.month = tm
    where i.type = 'stock' and i.active and fc.base is not null), '[]'),
    -- the whole company per kind of season: how much its days sell against normal days
    'kinds', coalesce((
   with sz as materialized (select kind, starts, ends from public.supply_seasons where company_id = p_company and active),
   dk as (select g::date d, (select s.kind from sz s where g::date between s.starts and s.ends order by s.starts limit 1) kind from generate_series(h0, h1, interval '1 day') g),
   u as (select date, sum(q) q from public.scm_demand(p_company, h0, h1, wh) group by 1),
   x as (select dk.kind, count(*) nd, coalesce(sum(u.q), 0) q from dk left join u on u.date = dk.d where dk.d >= (select min(date) from u where q > 0) group by 1)
   select jsonb_object_agg(a.kind, jsonb_build_object('days', a.nd, 'idx', case when n.q > 0 and a.nd >= 7 then round((a.q / a.nd) / (n.q / n.nd), 3) end))
     from x a, x n where a.kind is not null and n.kind is null and n.nd > 0), '{}'));
end $$;
-- the season figures chosen become the planner's figures of that month (demand_plans, reason kept)
create or replace function public.season_apply(p_company uuid, p_month date, p_rows jsonb, p_reason text) returns int
language plpgsql security definer set search_path = public as $$
declare r jsonb; n int := 0;
begin
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب التعديل'; end if;
  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]')) loop
    perform public.demand_plan_set(p_company, (r->>'item')::uuid, p_month, round((r->>'qty')::numeric, 3), p_reason); n := n + 1;
  end loop;
  return n;
end $$;

-- ================= 2. forecast accuracy =================
create table public.forecast_snaps (
  company_id uuid not null references public.companies(id) on delete cascade, item_id uuid not null references public.items(id) on delete cascade,
  month date not null check (extract(day from month) = 1), qty numeric(14,3) not null, calc numeric(14,3), method text, manual boolean not null default false,
  auto boolean not null default false, by_name text, taken_at timestamptz not null default now(), primary key (item_id, month)
);
create index forecast_snaps_co on public.forecast_snaps(company_id, month);
create table public.forecast_runs (company_id uuid not null references public.companies(id) on delete cascade, month date not null, n int not null default 0, at timestamptz not null default now(), primary key (company_id, month));
-- the company-wide forecast of this month and the next, as demand_forecast works it out over 12 months
create or replace function public.fc_calc(p_company uuid) returns table(item_id uuid, f_this numeric, f_next numeric, method text, man_this numeric, man_next numeric)
language sql stable security definer set search_path = public as $$
  with m as (select date_trunc('month', public.riyadh_today())::date m0),
  u as (select d.item_id, date_trunc('month', d.date)::date mo, sum(d.q) q from m, public.scm_demand(p_company, (m.m0 - interval '12 months')::date, m.m0 - 1, null) d group by 1, 2),
  s as (select i.id, array(select greatest(coalesce(u.q, 0), 0) from m, generate_series(m.m0 - interval '12 months', m.m0 - interval '1 month', interval '1 month') g left join u on u.item_id = i.id and u.mo = g::date order by g) v
          from public.items i where i.company_id = p_company and i.type = 'stock' and i.active and exists(select 1 from u where u.item_id = i.id)),
  t as (select s.id, s.v[coalesce((select min(ix) from unnest(s.v) with ordinality z(x, ix) where x > 0), 1):] vv from s),
  p as (select t.*, public.forecast_pick(t.vv) pk from t)
  select p.id, coalesce(public.forecast_by(p.vv, p.pk->>'method', 1), public.forecast_by(p.vv, 'linear', 1)), coalesce(public.forecast_by(p.vv, p.pk->>'method', 2), public.forecast_by(p.vv, 'linear', 2)), p.pk->>'method',
    (select dp.qty from public.demand_plans dp, m where dp.item_id = p.id and dp.month = m.m0), (select dp.qty from public.demand_plans dp, m where dp.item_id = p.id and dp.month = (m.m0 + interval '1 month')::date)
  from p
$$;
-- keep the figures: this month once (it has started), next month again until it starts (the planner's latest figure counts)
create or replace function public.fc_freeze_co(p_company uuid, p_auto boolean, p_by text) returns int
language plpgsql security definer set search_path = public as $$
declare m0 date := date_trunc('month', public.riyadh_today())::date; n int := 0; c int;
begin
  insert into public.forecast_snaps(company_id, item_id, month, qty, calc, method, manual, auto, by_name)
  select p_company, f.item_id, m0, coalesce(f.man_this, f.f_this), f.f_this, f.method, f.man_this is not null, p_auto, p_by from public.fc_calc(p_company) f where f.f_this is not null
  on conflict (item_id, month) do nothing;
  get diagnostics c = row_count; n := n + c;
  insert into public.forecast_snaps(company_id, item_id, month, qty, calc, method, manual, auto, by_name)
  select p_company, f.item_id, (m0 + interval '1 month')::date, coalesce(f.man_next, f.f_next), f.f_next, f.method, f.man_next is not null, p_auto, p_by from public.fc_calc(p_company) f where f.f_next is not null
  on conflict (item_id, month) do update set qty = excluded.qty, calc = excluded.calc, method = excluded.method, manual = excluded.manual, auto = excluded.auto, by_name = excluded.by_name, taken_at = now()
   where not p_auto or forecast_snaps.auto;   -- the daily job never overwrites what a planner kept
  get diagnostics c = row_count; n := n + c;
  insert into public.forecast_runs(company_id, month, n) values (p_company, m0, n) on conflict (company_id, month) do update set n = forecast_runs.n + excluded.n, at = now();
  return n;
end $$;
create or replace function public.forecast_freeze(p_company uuid) returns int
language plpgsql security definer set search_path = public as $$
begin
  perform public.scm_reader(p_company); perform public.need_all_branches(p_company);
  return public.fc_freeze_co(p_company, false, public.signer_name(p_company));
end $$;
-- the 10-minute notify job: once a month per company with stock items; one company's failure does not stop the others
create or replace function public.supply_daily() returns jsonb
language plpgsql security definer set search_path = public as $$
declare c uuid; m0 date := date_trunc('month', public.riyadh_today())::date; n int := 0; k int := 0; bad int := 0;
begin
  for c in select distinct i.company_id from public.items i where i.type = 'stock' and i.active
             and not exists(select 1 from public.forecast_runs r where r.company_id = i.company_id and r.month = m0) loop
    begin n := n + public.fc_freeze_co(c, true, null); k := k + 1;
    exception when others then bad := bad + 1;
    end;
  end loop;
  return jsonb_build_object('companies', k, 'kept', n, 'failed', bad);
end $$;
-- kept figure against what really went out, per item and month; WAPE = Σ|actual − forecast| ÷ Σ actual, bias = Σ(forecast − actual) ÷ Σ actual
create or replace function public.forecast_accuracy(p_company uuid, p_months int default 6) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m0 date := date_trunc('month', public.riyadh_today())::date; k int := least(greatest(coalesce(p_months, 6), 1), 24); a date;
begin
  perform public.scm_reader(p_company); perform public.need_all_branches(p_company);
  a := (m0 - make_interval(months => k))::date;
  return (with s as (select * from public.forecast_snaps where company_id = p_company and month >= a and month < m0),
   u as (select d.item_id, date_trunc('month', d.date)::date mo, sum(d.q) q from public.scm_demand(p_company, a, m0 - 1, null) d group by 1, 2),
   r as (select s.item_id, s.month, s.qty f, s.calc, s.manual, s.method, greatest(coalesce(u.q, 0), 0) act from s left join u on u.item_id = s.item_id and u.mo = s.month),
   pm as (select month, sum(act) act, sum(f) f, sum(abs(act - f)) e, sum(abs(act - coalesce(calc, f))) ec, count(*) n from r group by 1),
   pi as (select r.item_id, sum(act) act, sum(f) f, sum(abs(act - f)) e, count(*) n, bool_or(manual) man from r group by 1)
   select jsonb_build_object('from', to_char(a, 'YYYY-MM'),
     'total', (select jsonb_build_object('act', sum(act), 'fc', sum(f), 'wape', case when sum(act) > 0 then round(100 * sum(abs(act - f)) / sum(act), 1) end, 'bias', case when sum(act) > 0 then round(100 * sum(f - act) / sum(act), 1) end,
                 'wape_calc', case when sum(act) > 0 then round(100 * sum(abs(act - coalesce(calc, f))) / sum(act), 1) end, 'manual', count(*) filter (where manual), 'n', count(*)) from r),
     'months', coalesce((select jsonb_agg(jsonb_build_object('month', to_char(month, 'YYYY-MM'), 'act', act, 'fc', f, 'n', n, 'wape', case when act > 0 then round(100 * e / act, 1) end, 'wape_calc', case when act > 0 then round(100 * ec / act, 1) end, 'bias', case when act > 0 then round(100 * (f - act) / act, 1) end) order by month) from pm), '[]'),
     'items', coalesce((select jsonb_agg(jsonb_build_object('item', i.id, 'code', i.code, 'name', i.name, 'unit', i.unit, 'act', pi.act, 'fc', pi.f, 'n', pi.n, 'manual', pi.man, 'wape', case when pi.act > 0 then round(100 * pi.e / pi.act, 1) end,
                 'bias', case when pi.act > 0 then round(100 * (pi.f - pi.act) / pi.act, 1) end) order by pi.e desc, i.code) from pi join public.items i on i.id = pi.item_id), '[]'),
     'kept', (select jsonb_build_object('this', count(*) filter (where month = m0), 'next', count(*) filter (where month = (m0 + interval '1 month')::date), 'at', max(taken_at)) from public.forecast_snaps where company_id = p_company and month >= m0)));
end $$;

-- ================= 3. safety stock =================
alter table public.items add column if not exists safety_stock numeric(14,3) check (safety_stock is null or safety_stock >= 0);
create table public.reorder_changes (
  id bigint generated always as identity primary key, company_id uuid not null references public.companies(id) on delete cascade, item_id uuid not null references public.items(id) on delete cascade,
  old_level numeric(14,3), new_level numeric(14,3), safety numeric(14,3), lead_days numeric(8,2), service numeric(5,2), reason text not null check (length(btrim(reason)) between 3 and 300),
  by_user uuid default auth.uid(), by_name text, at timestamptz not null default now()
);
create index reorder_changes_co on public.reorder_changes(company_id, at desc);
create index reorder_changes_item on public.reorder_changes(item_id);
-- z of the standard normal distribution for the service levels offered (pure)
create or replace function public.svc_z(p_level numeric) returns numeric language sql immutable set search_path = public as $$
  select case p_level when 80 then 0.8416 when 85 then 1.0364 when 90 then 1.2816 when 95 then 1.6449 when 97.5 then 1.9600 when 98 then 2.0537 when 99 then 2.3263 when 99.5 then 2.5758 when 99.9 then 3.0902 end
$$;
-- safety stock = z × √(L × σd² + d² × σL²), days of 30.4 to a month; the same formula as SCM.safety in app/src/supplypure.js (pure)
create or replace function public.ss_calc(p_z numeric, p_avg_m numeric, p_sd_m numeric, p_lead numeric, p_lead_sd numeric) returns numeric language sql immutable set search_path = public as $$
  select ceil(round(p_z * sqrt(greatest(p_lead, 0) * power(coalesce(p_sd_m, 0), 2) / 30.4 + power(coalesce(p_avg_m, 0) / 30.4, 2) * power(coalesce(p_lead_sd, 0), 2)), 6))
$$;
create or replace function public.safety_calc(p_company uuid, p_months int default 12, p_levels jsonb default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m0 date := date_trunc('month', public.riyadh_today())::date; k int := least(greatest(coalesce(p_months, 12), 3), 36); st public.scm_settings := public.scm_cfg(p_company);
  lv jsonb := jsonb_build_object('A', st.ss_a, 'B', st.ss_b, 'C', st.ss_c, 'N', st.ss_c) || coalesce(p_levels, '{}'); cls jsonb; kx text;
begin
  perform public.scm_reader(p_company); perform public.need_all_branches(p_company);   -- the company's whole stock and sales
  for kx in select jsonb_object_keys(lv) loop if public.svc_z((lv->>kx)::numeric) is null then raise exception 'مستوى الخدمة غير متاح: %', lv->>kx; end if; end loop;
  cls := coalesce((select jsonb_object_agg(r->>'item', r->>'abc') from jsonb_array_elements(public.stock_classes(p_company, k)->'rows') r), '{}');
  return jsonb_build_object('levels', lv, 'months', k, 'default_lead', st.ss_lead_days, 'rows', coalesce((
   with u as (select d.item_id, date_trunc('month', d.date)::date mo, sum(d.q) q from public.scm_demand(p_company, (m0 - make_interval(months => k))::date, m0 - 1, null) d group by 1, 2),
   s as (select i.id, i.code, i.name, i.unit, i.reorder_level, i.safety_stock,
           array(select greatest(coalesce(u.q, 0), 0) from generate_series(m0 - make_interval(months => k), m0 - interval '1 month', interval '1 month') g left join u on u.item_id = i.id and u.mo = g::date order by g) v
           from public.items i where i.company_id = p_company and i.type = 'stock' and i.active and exists(select 1 from u where u.item_id = i.id)),
   t as (select s.*, s.v[coalesce((select min(ix) from unnest(s.v) with ordinality z(x, ix) where x > 0), 1):] vv from s),
   d as (select t.*, (select avg(x) from unnest(t.vv) x) am, (select stddev_pop(x) from unnest(t.vv) x) sm from t),
   -- the supplier's lead time: the preferred supplier's, else what the receipts took (order date → first receipt), else the company's default
   lsup as (select distinct on (item_id) item_id, lead_days from public.item_suppliers where company_id = p_company and lead_days is not null order by item_id, preferred desc, lead_days),
   obs as (select l.item_id, (min(g.date) - o.date)::numeric days from public.purchase_order_lines l join public.purchase_orders o on o.id = l.order_id join public.goods_receipt_lines gl on gl.order_line = l.id join public.goods_receipts g on g.id = gl.receipt_id
             where o.company_id = p_company and g.status <> 'void' and o.date >= m0 - interval '18 months' group by l.id, l.item_id, o.date),
   lo as (select item_id, avg(days) ad, stddev_pop(days) sd, count(*) n from obs group by 1),
   z as (select d.*, coalesce(cls->>d.id::text, 'N') abc, lsup.lead_days ls, lo.ad, lo.sd, lo.n from d left join lsup on lsup.item_id = d.id left join lo on lo.item_id = d.id),
   w as (select z.*, (lv->>z.abc)::numeric lvl, coalesce(z.ls::numeric, round(z.ad, 1), st.ss_lead_days) lt, case when z.ls is null and z.ad is not null then 'history' when z.ls is not null then 'supplier' else 'default' end lsrc,
           case when coalesce(z.n, 0) >= 3 then round(z.sd, 2) else 0 end lsd from z),
   r as (select w.*, public.ss_calc(public.svc_z(w.lvl), w.am, w.sm, w.lt, w.lsd) ss from w)
   select jsonb_agg(jsonb_build_object('item', id, 'code', code, 'name', name, 'unit', unit, 'abc', abc, 'level', lvl, 'z', public.svc_z(lvl), 'avg', round(am, 2), 'sd', round(sm, 2), 'cv', case when am > 0 then round(100 * sm / am, 1) end,
      'lead', lt, 'lead_sd', lsd, 'lead_src', lsrc, 'lead_n', coalesce(n, 0), 'ss', ss, 'rop', ceil(round(am / 30.4 * lt + ss, 6)), 'cur_rop', reorder_level, 'cur_ss', safety_stock) order by abc, code) from r), '[]'));
end $$;
create or replace function public.safety_apply(p_company uuid, p_rows jsonb, p_reason text) returns int
language plpgsql security definer set search_path = public as $$
declare r jsonb; it public.items; n int := 0; nm text := public.signer_name(p_company);
begin
  perform public.require_fin(p_company, 'stock'); perform public.need_all_branches(p_company);
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب التعديل'; end if;
  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]')) loop
    select * into it from public.items where id = (r->>'item')::uuid and company_id = p_company and type = 'stock' for update;
    if not found then raise exception 'الصنف غير موجود أو ليس مخزنياً'; end if;
    if coalesce((r->>'reorder')::numeric, -1) < 0 or coalesce((r->>'safety')::numeric, -1) < 0 then raise exception 'الكميات لا تكون سالبة'; end if;
    if (r->>'safety')::numeric > (r->>'reorder')::numeric then raise exception 'مخزون الأمان لا يزيد على حد إعادة الطلب في «%»', it.name; end if;
    insert into public.reorder_changes(company_id, item_id, old_level, new_level, safety, lead_days, service, reason, by_name)
    values (p_company, it.id, it.reorder_level, (r->>'reorder')::numeric, (r->>'safety')::numeric, nullif(r->>'lead', '')::numeric, nullif(r->>'level', '')::numeric, btrim(p_reason), nm);
    update public.items set reorder_level = (r->>'reorder')::numeric, safety_stock = (r->>'safety')::numeric where id = it.id;
    n := n + 1;
  end loop;
  return n;
end $$;

-- ================= 4. master production schedule =================
create table public.mps_plans (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade, no text not null,
  title text not null check (length(btrim(title)) between 2 and 160), from_month date not null check (extract(day from from_month) = 1), months int not null check (months between 1 and 12),
  status text not null default 'draft' check (status in ('draft','submitted','approved','released','closed','rejected','cancelled')),
  note text check (length(note) <= 1000), decide_note text check (length(decide_note) <= 500),
  created_by uuid default auth.uid(), created_by_name text, created_at timestamptz not null default now(),
  approved_by uuid, approved_by_name text, approved_at timestamptz, released_at timestamptz, unique (company_id, no)
);
create table public.mps_lines (
  id bigint generated always as identity primary key, plan_id uuid not null references public.mps_plans(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade,
  item_id uuid not null references public.items(id), month date not null check (extract(day from month) = 1), qty numeric(14,3) not null check (qty > 0),
  mo_id uuid references public.production_orders(id) on delete set null, unique (plan_id, item_id, month)
);
create index mps_plans_co on public.mps_plans(company_id, from_month desc);
create index mps_lines_plan on public.mps_lines(plan_id);
create index mps_lines_co on public.mps_lines(company_id);
create index mps_lines_item on public.mps_lines(item_id);
create index mps_lines_mo on public.mps_lines(mo_id);
-- the suggestion per made item and month: the month's demand (the planner's figure, else the forecast), the open orders in the
-- first month, less what is on hand above its safety stock and what is already planned or in production
create or replace function public.mps_suggest(p_company uuid, p_from date, p_months int default 3) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a date := date_trunc('month', coalesce(p_from, public.riyadh_today()))::date; k int := least(greatest(coalesce(p_months, 3), 1), 12); fc jsonb;
begin
  perform public.scm_reader(p_company); perform public.need_all_branches(p_company);   -- the company's whole stock and sales
  fc := coalesce((select jsonb_object_agg(f.item_id, coalesce(f.man_next, f.f_next)) from public.fc_calc(p_company) f), '{}');
  return coalesce((
   with it as (select i.id, i.code, i.name, i.unit, coalesce(i.safety_stock, 0) ss from public.items i join public.boms b on b.company_id = i.company_id and b.item_id = i.id where i.company_id = p_company and i.active),
   oh as (select m.item_id, sum(m.qty) q from public.stock_moves m where m.company_id = p_company and m.item_id in (select id from it) group by 1),
   so as (select l.item_id, sum(l.qty - l.delivered) q from public.sales_order_lines l join public.sales_orders o on o.id = l.order_id where o.company_id = p_company and o.kind = 'order' and o.status = 'open' and l.qty > l.delivered group by 1),
   mo as (select p.item_id, sum(p.qty) q from public.production_orders p where p.company_id = p_company and p.status in ('planned','open','in_progress') group by 1),
   mm as (select g::date mo, row_number() over (order by g) n from generate_series(a, a + make_interval(months => k - 1), interval '1 month') g),
   d as (select it.*, mm.mo, mm.n, coalesce((select dp.qty from public.demand_plans dp where dp.item_id = it.id and dp.month = mm.mo), (fc->>it.id::text)::numeric, 0) dem from it cross join mm),
   r as (select d.*, d.dem + case when d.n = 1 then coalesce(so.q, 0) else 0 end need, coalesce(oh.q, 0) - d.ss + coalesce(mo.q, 0) avail from d left join so on so.item_id = d.id left join oh on oh.item_id = d.id left join mo on mo.item_id = d.id),
   c as (select r.*, sum(r.need) over (partition by r.id order by r.n) cum from r)
   select jsonb_agg(jsonb_build_object('item', id, 'code', code, 'name', name, 'unit', unit, 'month', to_char(mo, 'YYYY-MM'), 'demand', dem, 'need', need, 'avail', avail,
      'qty', greatest(ceil(least(need, cum - avail)), 0)) order by code, mo) from c), '[]');
end $$;
create or replace function public.mps_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare pid uuid := nullif(p_doc->>'id', '')::uuid; p public.mps_plans; a date := date_trunc('month', nullif(p_doc->>'from', '')::date)::date; k int := coalesce(nullif(p_doc->>'months', '')::int, 1); l jsonb; m date;
begin
  perform public.require_fin(p_company, 'stock'); perform public.need_all_branches(p_company);
  if a is null then raise exception 'اختر الشهر الأول'; end if;
  if a < date_trunc('month', public.riyadh_today()) then raise exception 'الخطة تبدأ من الشهر الحالي أو بعده'; end if;
  if pid is null then
    insert into public.mps_plans(company_id, no, title, from_month, months, note, created_by_name) values (p_company, public.next_doc_no(p_company, 'MPS'), btrim(coalesce(p_doc->>'title', '')), a, k, nullif(btrim(p_doc->>'note'), ''), public.signer_name(p_company)) returning id into pid;
  else
    select * into p from public.mps_plans where id = pid and company_id = p_company for update;
    if not found then raise exception 'الخطة غير موجودة'; end if;
    if p.status not in ('draft','rejected') then raise exception 'تُعدَّل الخطة وهي مسودة'; end if;
    update public.mps_plans set title = btrim(coalesce(p_doc->>'title', title)), from_month = a, months = k, note = nullif(btrim(p_doc->>'note'), ''), status = 'draft' where id = pid;
    delete from public.mps_lines where plan_id = pid;
  end if;
  for l in select * from jsonb_array_elements(coalesce(p_doc->'lines', '[]')) loop
    continue when coalesce(nullif(l->>'qty', '')::numeric, 0) <= 0;
    m := date_trunc('month', (l->>'month' || case when length(l->>'month') = 7 then '-01' else '' end)::date)::date;
    if m < a or m >= a + make_interval(months => k) then raise exception 'شهر خارج مدة الخطة'; end if;
    if not exists(select 1 from public.boms b join public.items i on i.id = b.item_id where b.item_id = (l->>'item')::uuid and b.company_id = p_company and i.active) then raise exception 'الخطة للأصناف المصنّعة (لها مكوّنات) فقط'; end if;
    insert into public.mps_lines(plan_id, company_id, item_id, month, qty) values (pid, p_company, (l->>'item')::uuid, m, (l->>'qty')::numeric)
      on conflict (plan_id, item_id, month) do update set qty = mps_lines.qty + excluded.qty;
  end loop;
  return pid;
exception when check_violation then raise exception 'راجع عنوان الخطة ومدتها (1 إلى 12 شهرا) والكميات';
end $$;
-- submit → approve (owner/admin, or a stock manager who did not prepare it) → release (planned production orders) → close
create or replace function public.mps_act(p_id uuid, p_action text, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare p public.mps_plans; l public.mps_lines; n int := 0; mo uuid; w uuid;
begin
  select * into p from public.mps_plans where id = p_id for update;
  if not found or not coalesce(public.fin_can(p.company_id, 'stock'), false) then raise exception 'الخطة غير موجودة' using errcode = '42501'; end if;
  perform public.need_all_branches(p.company_id);
  if p_action = 'submit' then
    if p.status not in ('draft','rejected') then raise exception 'الخطة ليست مسودة'; end if;
    if not exists(select 1 from public.mps_lines where plan_id = p.id) then raise exception 'أضف كمية لصنف واحد على الأقل'; end if;
    update public.mps_plans set status = 'submitted' where id = p.id;
  elsif p_action in ('approve','reject') then
    if p.status <> 'submitted' then raise exception 'الخطة ليست بانتظار الاعتماد'; end if;
    if not coalesce(public.has_role(p.company_id, array['owner','admin']), false) and not (coalesce(public.has_role(p.company_id, array['finance']), false) or coalesce(public.fin_can(p.company_id, 'stockadj'), false)) then raise exception 'يعتمد الخطة المالك أو الإدارة أو مسؤول المخزون' using errcode = '42501'; end if;
    if p.created_by = (select auth.uid()) and not coalesce(public.has_role(p.company_id, array['owner']), false) then raise exception 'يعتمد الخطة شخص غير من أعدّها'; end if;
    if p_action = 'reject' and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
    update public.mps_plans set status = case when p_action = 'approve' then 'approved' else 'rejected' end, approved_by = (select auth.uid()), approved_by_name = public.signer_name(p.company_id), approved_at = now(), decide_note = nullif(btrim(coalesce(p_note, '')), '') where id = p.id;
  elsif p_action = 'release' then
    if p.status <> 'approved' then raise exception 'تُطلق الخطة بعد اعتمادها'; end if;
    for l in select * from public.mps_lines where plan_id = p.id and mo_id is null order by month, id loop
      mo := public.mo_save(p.company_id, jsonb_build_object('item', l.item_id, 'qty', l.qty, 'date', greatest(l.month, public.riyadh_today()), 'planned', true, 'note', p.no || ' · ' || to_char(l.month, 'YYYY-MM')));
      update public.mps_lines set mo_id = mo where id = l.id; n := n + 1;
    end loop;
    update public.mps_plans set status = 'released', released_at = now() where id = p.id;
  elsif p_action = 'close' then
    if p.status not in ('released','approved') then raise exception 'تُقفل الخطة المعتمدة أو المطلقة'; end if;
    update public.mps_plans set status = 'closed' where id = p.id;
  elsif p_action = 'cancel' then
    if p.status not in ('draft','submitted','rejected') then raise exception 'لا تُلغى خطة معتمدة: أقفلها'; end if;
    update public.mps_plans set status = 'cancelled', decide_note = nullif(btrim(coalesce(p_note, '')), '') where id = p.id;
  else raise exception 'إجراء غير معروف'; end if;
  return jsonb_build_object('orders', n);
end $$;
-- the plan against what was really made: per line its production order and the quantity done
create or replace function public.mps_view(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p public.mps_plans;
begin
  select * into p from public.mps_plans where id = p_id;
  if not found or not (coalesce(public.fin_can(p.company_id, 'stock'), false) or coalesce(public.fin_can(p.company_id, 'purch'), false)) then raise exception 'الخطة غير موجودة' using errcode = '42501'; end if;
  return to_jsonb(p) || jsonb_build_object('lines', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'item', l.item_id, 'code', i.code, 'name', i.name, 'unit', i.unit, 'month', to_char(l.month, 'YYYY-MM'), 'qty', l.qty,
      'mo', l.mo_id, 'mo_no', o.no, 'mo_status', o.status, 'done', case when o.status in ('done','closed') then o.qty else 0 end) order by l.month, i.code)
    from public.mps_lines l join public.items i on i.id = l.item_id left join public.production_orders o on o.id = l.mo_id where l.plan_id = p.id), '[]'));
end $$;

-- ================= 5. sales and operations planning =================
create table public.sop_cycles (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade, no text not null,
  month date not null check (extract(day from month) = 1), status text not null default 'draft' check (status in ('draft','approved','cancelled')),
  figures jsonb not null default '{}', figures_at timestamptz, meeting_on date, attendees text check (length(attendees) <= 1000),
  demand_note text check (length(demand_note) <= 2000), supply_note text check (length(supply_note) <= 2000), finance_note text check (length(finance_note) <= 2000), decisions text check (length(decisions) <= 4000),
  signs jsonb not null default '{}',   -- {sales|ops|finance: {by, name, at}}
  created_by uuid default auth.uid(), created_by_name text, created_at timestamptz not null default now(),
  approved_by uuid, approved_by_name text, approved_at timestamptz, unique (company_id, no)
);
create unique index sop_cycles_month on public.sop_cycles(company_id, month) where status <> 'cancelled';
-- the month's figures per item category: the forecast (with the planner's figures), its value at the sale price, the approved
-- production plan, open purchases due that month, and the stock on hand now
create or replace function public.sop_figures(p_company uuid, p_month date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m0 date := date_trunc('month', public.riyadh_today())::date; m date := date_trunc('month', p_month)::date;
begin
  perform public.scm_reader(p_company); perform public.need_all_branches(p_company);
  if m not in (m0, (m0 + interval '1 month')::date) then raise exception 'دورة التخطيط للشهر الحالي أو القادم'; end if;
  return (with f as (select f.item_id, case when m = m0 then coalesce(f.man_this, f.f_this) else coalesce(f.man_next, f.f_next) end q from public.fc_calc(p_company) f),
   i as (select id, coalesce(nullif(btrim(category), ''), '—') cat, coalesce(sale_price, 0) price from public.items where company_id = p_company and type = 'stock' and active),
   st as (select item_id, sum(qty) q, sum(value) v from public.stock_moves where company_id = p_company group by 1),
   mp as (select l.item_id, sum(l.qty) q from public.mps_lines l join public.mps_plans p on p.id = l.plan_id where p.company_id = p_company and p.status in ('approved','released') and l.month = m group by 1),
   po as (select l.item_id, sum((l.qty - l.received) * l.unit_price) v from public.purchase_order_lines l join public.purchase_orders o on o.id = l.order_id where o.company_id = p_company and o.status = 'open' and l.item_id is not null and l.qty > l.received
            and coalesce(l.promised_date, o.expected_date, o.date) < (m + interval '1 month')::date group by 1),
   r as (select i.cat, sum(coalesce(f.q, 0)) dq, sum(coalesce(f.q, 0) * i.price) dv, sum(coalesce(mp.q, 0)) pq, sum(coalesce(po.v, 0)) pv, sum(coalesce(st.q, 0)) sq, sum(coalesce(st.v, 0)) sv
           from i left join f on f.item_id = i.id left join st on st.item_id = i.id left join mp on mp.item_id = i.id left join po on po.item_id = i.id group by 1)
   select jsonb_build_object('month', to_char(m, 'YYYY-MM'), 'cats', coalesce(jsonb_agg(jsonb_build_object('cat', cat, 'demand_qty', round(dq, 2), 'revenue', round(dv, 2), 'production_qty', round(pq, 2), 'purchases', round(pv, 2), 'stock_qty', round(sq, 2), 'stock_value', round(sv, 2)) order by dv desc), '[]'),
     'total', jsonb_build_object('demand_qty', round(sum(dq), 2), 'revenue', round(sum(dv), 2), 'production_qty', round(sum(pq), 2), 'purchases', round(sum(pv), 2), 'stock_qty', round(sum(sq), 2), 'stock_value', round(sum(sv), 2))) from r);
end $$;
create or replace function public.sop_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare sid uuid := nullif(p_doc->>'id', '')::uuid; s public.sop_cycles; m date := date_trunc('month', nullif(p_doc->>'month', '')::date)::date;
begin
  perform public.scm_reader(p_company); perform public.need_all_branches(p_company);
  if sid is null then
    if m is null then raise exception 'اختر الشهر'; end if;
    if exists(select 1 from public.sop_cycles where company_id = p_company and month = m and status <> 'cancelled') then raise exception 'لهذا الشهر دورة تخطيط من قبل'; end if;
    insert into public.sop_cycles(company_id, no, month, figures, figures_at, created_by_name) values (p_company, public.next_doc_no(p_company, 'SOP'), m, public.sop_figures(p_company, m), now(), public.signer_name(p_company)) returning id into sid;
  end if;
  select * into s from public.sop_cycles where id = sid and company_id = p_company for update;
  if not found then raise exception 'الدورة غير موجودة'; end if;
  if s.status <> 'draft' then raise exception 'الدورة معتمدة أو ملغاة'; end if;
  update public.sop_cycles set meeting_on = nullif(p_doc->>'meeting_on', '')::date, attendees = nullif(btrim(coalesce(p_doc->>'attendees', '')), ''), demand_note = nullif(btrim(coalesce(p_doc->>'demand_note', '')), ''),
    supply_note = nullif(btrim(coalesce(p_doc->>'supply_note', '')), ''), finance_note = nullif(btrim(coalesce(p_doc->>'finance_note', '')), ''), decisions = nullif(btrim(coalesce(p_doc->>'decisions', '')), ''),
    -- new figures void the signatures given on the old ones
    figures = case when (p_doc->>'refresh')::boolean then public.sop_figures(p_company, s.month) else figures end, figures_at = case when (p_doc->>'refresh')::boolean then now() else figures_at end,
    signs = case when (p_doc->>'refresh')::boolean then '{}' else signs end
   where id = sid;
  return sid;
exception when check_violation then raise exception 'النص أطول من المسموح';
end $$;
-- sales, operations and finance each sign the version, three different people; the owner or admin approves it once the three signed,
-- and is none of them (the owner alone may sign and approve only in a one-manager company, as sole_owner_ok 0319)
create or replace function public.sop_act(p_id uuid, p_action text) returns void
language plpgsql security definer set search_path = public as $$
declare s public.sop_cycles; ok boolean; me uuid := (select auth.uid());
  signed_other boolean; alone boolean;
begin
  select * into s from public.sop_cycles where id = p_id for update;
  if not found or not coalesce(public.is_member(s.company_id), false) then raise exception 'الدورة غير موجودة' using errcode = '42501'; end if;
  if s.status <> 'draft' then raise exception 'الدورة معتمدة أو ملغاة'; end if;
  if p_action in ('sales','ops','finance') then
    ok := case p_action when 'sales' then coalesce(public.fin_can(s.company_id, 'sales'), false) when 'ops' then coalesce(public.fin_can(s.company_id, 'stock'), false) or coalesce(public.fin_can(s.company_id, 'purch'), false) else coalesce(public.has_role(s.company_id, array['owner','admin','finance']), false) end;
    if not coalesce(ok, false) then raise exception 'التوقيع لمسؤول هذا الجانب' using errcode = '42501'; end if;
    select exists(select 1 from jsonb_each(s.signs) x where x.key <> p_action and x.value->>'by' = me::text) into signed_other;
    alone := public.sole_owner_ok(s.company_id, array['owner','admin','finance']);
    if signed_other and not alone then raise exception 'وقّعت جانبا آخر من هذه الدورة: يوقّع كل جانب شخص مختلف'; end if;
    update public.sop_cycles set signs = signs || jsonb_build_object(p_action, jsonb_build_object('by', (select auth.uid()), 'name', public.signer_name(s.company_id), 'at', now())) where id = s.id;
  elsif p_action = 'approve' then
    if not coalesce(public.has_role(s.company_id, array['owner','admin']), false) then raise exception 'يعتمد الخطة المالك أو الإدارة' using errcode = '42501'; end if;
    if not (s.signs ? 'sales' and s.signs ? 'ops' and s.signs ? 'finance') then raise exception 'تُعتمد بعد توقيع المبيعات والعمليات والمالية'; end if;
    if exists(select 1 from jsonb_each(s.signs) x where x.value->>'by' = me::text) and not public.sole_owner_ok(s.company_id, array['owner','admin','finance']) then
      raise exception 'يعتمد الخطة شخص غير من وقّعها'; end if;
    update public.sop_cycles set status = 'approved', approved_by = (select auth.uid()), approved_by_name = public.signer_name(s.company_id), approved_at = now() where id = s.id;
  elsif p_action = 'cancel' then
    if not (coalesce(public.has_role(s.company_id, array['owner','admin']), false) or coalesce(s.created_by = (select auth.uid()), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
    update public.sop_cycles set status = 'cancelled' where id = s.id;
  else raise exception 'إجراء غير معروف'; end if;
end $$;

-- ================= 9. transfer requests (before the distribution plan that writes them) =================
create table public.transfer_requests (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade, no text not null,
  from_wh uuid not null references public.warehouses(id), to_wh uuid not null references public.warehouses(id), need_by date, check (from_wh <> to_wh),
  status text not null default 'submitted' check (status in ('submitted','approved','rejected','cancelled')),
  source text not null default 'branch' check (source in ('branch','plan')), note text check (length(note) <= 500),
  requested_by uuid default auth.uid(), requested_by_name text, created_at timestamptz not null default now(),
  decided_by uuid, decided_by_name text, decided_at timestamptz, decide_note text check (length(decide_note) <= 500), transfer_id uuid references public.stock_transfers(id), unique (company_id, no)
);
create table public.transfer_request_lines (
  id bigint generated always as identity primary key, request_id uuid not null references public.transfer_requests(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade,
  item_id uuid not null references public.items(id), qty numeric(14,3) not null check (qty > 0), approved_qty numeric(14,3) check (approved_qty >= 0)
);
create index transfer_requests_co on public.transfer_requests(company_id, status);
create index transfer_requests_from on public.transfer_requests(from_wh);
create index transfer_requests_to on public.transfer_requests(to_wh);
create index transfer_requests_tr on public.transfer_requests(transfer_id);
create index transfer_request_lines_r on public.transfer_request_lines(request_id);
create index transfer_request_lines_co on public.transfer_request_lines(company_id);
create index transfer_request_lines_item on public.transfer_request_lines(item_id);
create or replace function public.trq_new(p_company uuid, p_from uuid, p_to uuid, p_lines jsonb, p_need date, p_note text, p_src text) returns uuid
language plpgsql security definer set search_path = public as $$
declare rid uuid; l jsonb; q numeric;
begin
  if p_from is null or p_to is null or p_from = p_to then raise exception 'اختر مستودعين مختلفين'; end if;
  if (select count(*) from public.warehouses where id in (p_from, p_to) and company_id = p_company and active and not is_transit) <> 2 then raise exception 'المستودع غير موجود أو موقوف'; end if;
  if p_need is not null and p_need < public.riyadh_today() then raise exception 'تاريخ الحاجة لا يكون في الماضي'; end if;
  if jsonb_array_length(coalesce(p_lines, '[]')) = 0 then raise exception 'أضف بنداً واحداً على الأقل'; end if;
  insert into public.transfer_requests(company_id, no, from_wh, to_wh, need_by, note, source, requested_by_name) values (p_company, public.next_doc_no(p_company, 'TRQ'), p_from, p_to, p_need, nullif(btrim(coalesce(p_note, '')), ''), p_src, public.signer_name(p_company)) returning id into rid;
  for l in select * from jsonb_array_elements(p_lines) loop
    q := nullif(l->>'qty', '')::numeric;
    if q is null or q <= 0 then raise exception 'الكمية أكبر من صفر'; end if;
    if not exists(select 1 from public.items where id = (l->>'item')::uuid and company_id = p_company and type = 'stock') then raise exception 'الصنف غير موجود أو ليس مخزنياً'; end if;
    insert into public.transfer_request_lines(request_id, company_id, item_id, qty) values (rid, p_company, (l->>'item')::uuid, q);
  end loop;
  return rid;
end $$;
-- a branch asks for goods: it works on the receiving warehouse
create or replace function public.trq_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'stock');
  if not coalesce(public.wh_ok(nullif(p_doc->>'to', '')::uuid), false) then raise exception 'يطلب التحويل من يعمل على المستودع المستقبِل' using errcode = '42501'; end if;
  return public.trq_new(p_company, nullif(p_doc->>'from', '')::uuid, nullif(p_doc->>'to', '')::uuid, p_doc->'lines', nullif(p_doc->>'need_by', '')::date, p_doc->>'note', 'branch');
end $$;
-- the sending side approves (all or part) and the transfer is made at once, or rejects with a reason; never the requester
create or replace function public.trq_decide(p_id uuid, p_action text, p_doc jsonb default '{}') returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.transfer_requests; l public.transfer_request_lines; q numeric; ln jsonb := '[]'; tid uuid;
begin
  select * into r from public.transfer_requests where id = p_id for update;
  if not found or not coalesce(public.fin_can(r.company_id, 'stock'), false) or not coalesce(public.wh_ok(r.from_wh), false) then raise exception 'الطلب غير موجود' using errcode = '42501'; end if;
  if r.status <> 'submitted' then raise exception 'الطلب ليس بانتظار الاعتماد'; end if;
  if r.requested_by = (select auth.uid()) and not coalesce(public.has_role(r.company_id, array['owner']), false) then raise exception 'يعتمد الطلب شخص غير من طلبه'; end if;
  if p_action = 'reject' then
    if length(btrim(coalesce(p_doc->>'note', ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
    update public.transfer_requests set status = 'rejected', decided_by = (select auth.uid()), decided_by_name = public.signer_name(r.company_id), decided_at = now(), decide_note = btrim(p_doc->>'note') where id = r.id;
    return null;
  elsif p_action <> 'approve' then raise exception 'إجراء غير معروف'; end if;
  for l in select * from public.transfer_request_lines where request_id = r.id order by id loop
    q := coalesce((select nullif(x->>'qty', '')::numeric from jsonb_array_elements(coalesce(p_doc->'lines', '[]')) x where (x->>'line')::bigint = l.id), l.qty);
    if q < 0 or q > l.qty then raise exception 'الكمية المعتمدة بين صفر والمطلوب'; end if;
    update public.transfer_request_lines set approved_qty = q where id = l.id;
    if q > 0 then ln := ln || jsonb_build_array(jsonb_build_object('item', l.item_id, 'qty', q)); end if;
  end loop;
  if jsonb_array_length(ln) = 0 then raise exception 'اعتمد كمية لصنف واحد على الأقل، أو ارفض الطلب'; end if;
  perform set_config('waad.trq', r.id::text, true);
  tid := public.stock_transfer(r.company_id, jsonb_build_object('from', r.from_wh, 'to', r.to_wh, 'date', current_date, 'lines', ln, 'note', 'طلب ' || r.no || coalesce(' · ' || nullif(btrim(p_doc->>'note'), ''), ''),
    'expected', r.need_by, 'carrier', p_doc->>'carrier'));
  perform set_config('waad.trq', '', true);
  update public.transfer_requests set status = 'approved', decided_by = (select auth.uid()), decided_by_name = public.signer_name(r.company_id), decided_at = now(), decide_note = nullif(btrim(coalesce(p_doc->>'note', '')), ''), transfer_id = tid where id = r.id;
  return tid;
end $$;
create or replace function public.trq_cancel(p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.transfer_requests;
begin
  select * into r from public.transfer_requests where id = p_id for update;
  if not found or not coalesce(public.fin_can(r.company_id, 'stock'), false) or not (coalesce(public.wh_ok(r.to_wh), false) or coalesce(public.wh_ok(r.from_wh), false)) then raise exception 'الطلب غير موجود' using errcode = '42501'; end if;
  if r.status <> 'submitted' then raise exception 'الطلب ليس بانتظار الاعتماد'; end if;
  if r.requested_by is distinct from (select auth.uid()) and not coalesce(public.has_role(r.company_id, array['owner','admin']), false) then raise exception 'يلغي الطلب من طلبه'; end if;
  update public.transfer_requests set status = 'cancelled', decide_note = left(nullif(btrim(coalesce(p_reason, '')), ''), 500), decided_at = now() where id = r.id;
end $$;
-- the company may allow transfers only through an approved request (the owner and admin excepted)
select public.c09_patch('public.stock_transfer(uuid,jsonb)', array[
  'if fw is null or tw is null or fw = tw then raise exception ''اختر مستودعين مختلفين''; end if;',
  'if fw is null or tw is null or fw = tw then raise exception ''اختر مستودعين مختلفين''; end if;
  if (public.scm_cfg(p_company)).trq_required and coalesce(current_setting(''waad.trq'', true), '''') = '''' and not coalesce(public.has_role(p_company, array[''owner'',''admin'']), false) then
    raise exception ''التحويل بين المستودعات بطلب تحويل معتمد (إعدادات المنشأة)''; end if;']);

-- ================= 6. distribution planning =================
-- per branch warehouse and item: its daily demand over the last days, what it has, what is on the way to it and already asked for;
-- the need for its cover days against what the central warehouse can spare (free stock less its own safety stock), shared in proportion
create or replace function public.dist_plan(p_company uuid, p_central uuid, p_cover int default null, p_hist int default 90) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare cv int := coalesce(p_cover, (public.scm_cfg(p_company)).dist_cover_days); h int := least(greatest(coalesce(p_hist, 90), 14), 365); d1 date := public.riyadh_today(); wh uuid[] := public.stock_wh_scope(p_company);
begin
  perform public.scm_reader(p_company);
  if cv not between 1 and 365 then raise exception 'أيام التغطية من 1 إلى 365'; end if;
  if not exists(select 1 from public.warehouses where id = p_central and company_id = p_company and active and not is_transit) then raise exception 'اختر المستودع المركزي'; end if;
  return coalesce((
   with dw as (select w.id, w.code, w.name from public.warehouses w where w.company_id = p_company and w.active and not w.is_transit and w.consignee_id is null and w.id <> p_central and (wh is null or w.id = any(wh))),
   dem as (select m.warehouse_id, m.item_id, -sum(m.qty) q from public.stock_moves m where m.company_id = p_company and m.warehouse_id in (select id from dw) and m.source in ('sale','return') and m.date >= d1 - h and m.date < d1 group by 1, 2),
   oh as (select m.warehouse_id, m.item_id, sum(m.qty) q from public.stock_moves m where m.company_id = p_company and m.warehouse_id in (select id from dw) group by 1, 2),
   tr as (select t.to_wh, p.item_id, sum(p.qty - p.received - p.lost - p.back) q from public.stock_transfer_parcels p join public.stock_transfers t on t.id = p.transfer_id where t.company_id = p_company and t.status = 'transit' group by 1, 2),
   rq as (select r.to_wh, l.item_id, sum(l.qty) q from public.transfer_request_lines l join public.transfer_requests r on r.id = l.request_id where r.company_id = p_company and r.status = 'submitted' group by 1, 2),
   n as (select dw.id wid, dw.code, dw.name wname, i.id item, i.code icode, i.name iname, i.unit, coalesce(i.safety_stock, 0) ss, greatest(coalesce(dem.q, 0), 0) / h ad, coalesce(oh.q, 0) oh, coalesce(tr.q, 0) tq, coalesce(rq.q, 0) rq
           from dem join dw on dw.id = dem.warehouse_id join public.items i on i.id = dem.item_id and i.type = 'stock' and i.active
           left join oh on oh.warehouse_id = dem.warehouse_id and oh.item_id = dem.item_id left join tr on tr.to_wh = dem.warehouse_id and tr.item_id = dem.item_id left join rq on rq.to_wh = dem.warehouse_id and rq.item_id = dem.item_id
          where dem.q > 0),
   g as (select n.*, ceil(round(n.ad * cv, 6)) target, greatest(ceil(round(n.ad * cv - n.oh - n.tq - n.rq, 6)), 0) need from n),
   c as (select g.*, sum(g.need) over (partition by g.item) tneed, greatest(public.wh_free(g.item, p_central) - g.ss, 0) cfree from g)
   select jsonb_agg(jsonb_build_object('wh', wid, 'wh_code', code, 'wh_name', wname, 'item', item, 'code', icode, 'name', iname, 'unit', unit, 'per_day', round(ad, 3), 'on_hand', oh, 'transit', tq, 'requested', rq, 'target', target, 'need', need,
      'central', cfree, 'suggest', case when tneed <= cfree then need else floor(need * cfree / nullif(tneed, 0)) end) order by code, icode) from c where need > 0), '[]');
end $$;
-- the plan's lines become one transfer request per receiving warehouse, approved at the central warehouse as any other request
create or replace function public.dist_make(p_company uuid, p_central uuid, p_rows jsonb, p_note text default null) returns int
language plpgsql security definer set search_path = public as $$
declare w uuid; n int := 0;
begin
  perform public.require_fin(p_company, 'stock');
  for w in select distinct (x->>'to')::uuid from jsonb_array_elements(coalesce(p_rows, '[]')) x where (x->>'qty')::numeric > 0 loop
    if not coalesce(public.wh_ok(w), false) and not coalesce(public.wh_ok(p_central), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
    perform public.trq_new(p_company, p_central, w, (select jsonb_agg(jsonb_build_object('item', x->>'item', 'qty', x->>'qty')) from jsonb_array_elements(p_rows) x where (x->>'to')::uuid = w and (x->>'qty')::numeric > 0),
      null, coalesce(nullif(btrim(coalesce(p_note, '')), ''), 'خطة التوزيع'), 'plan');
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'لا توجد كميات للتحويل'; end if;
  return n;
end $$;

-- ================= 10. count differences above a limit need an approval =================
alter table public.stock_counts add column if not exists appr_by uuid, add column if not exists appr_by_name text, add column if not exists appr_at timestamptz, add column if not exists appr_note text check (length(appr_note) <= 500),
  add column if not exists appr_hash text, add column if not exists appr_value numeric(14,2);
-- the differences at the cost they would be posted at (an estimate: the posting takes the cost of that moment)
create or replace function public.count_diff(p_id uuid) returns table(line_id bigint, item_id uuid, diff numeric, value numeric)
language sql stable security definer set search_path = public as $$
  select l.id, l.item_id, l.counted - l.system_qty, round(abs(l.counted - l.system_qty) * public.stock_unit_cost(l.item_id, c.warehouse_id), 2)
    from public.stock_count_lines l join public.stock_counts c on c.id = l.count_id where l.count_id = p_id and l.counted is not null and l.system_qty is not null and l.counted <> l.system_qty
$$;
create or replace function public.count_hash(p_id uuid) returns text language sql stable security definer set search_path = public as $$
  select md5(coalesce(string_agg(id || ':' || coalesce(counted::text, '-') || ':' || coalesce(system_qty::text, '-'), ',' order by id), '')) from public.stock_count_lines where count_id = p_id
$$;
create or replace function public.count_variance(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c public.stock_counts; st public.scm_settings; tot numeric; mx numeric;
begin
  select * into c from public.stock_counts where id = p_id;
  if not found or not coalesce(public.fin_can(c.company_id, 'stockadj'), false) or not coalesce(public.wh_ok(c.warehouse_id), false) then raise exception 'الجرد غير موجود' using errcode = '42501'; end if;
  if c.blind and c.status = 'draft' then raise exception 'تظهر الفروقات بعد تسليم ورقة العد'; end if;
  st := public.scm_cfg(c.company_id);
  select coalesce(sum(value), 0), coalesce(max(value), 0) into tot, mx from public.count_diff(p_id);
  return jsonb_build_object('total', tot, 'max_line', mx, 'limit_total', st.count_appr_amt, 'limit_line', st.count_appr_line,
    'needs', (st.count_appr_amt > 0 and tot > st.count_appr_amt) or (st.count_appr_line > 0 and mx > st.count_appr_line),
    'approved', c.appr_at is not null and c.appr_hash = public.count_hash(p_id), 'appr_by', c.appr_by_name, 'appr_at', c.appr_at, 'appr_note', c.appr_note, 'stale', c.appr_at is not null and c.appr_hash <> public.count_hash(p_id),
    'lines', coalesce((select jsonb_agg(jsonb_build_object('line', d.line_id, 'item', d.item_id, 'code', i.code, 'name', i.name, 'unit', i.unit, 'diff', d.diff, 'value', d.value) order by d.value desc) from public.count_diff(p_id) d join public.items i on i.id = d.item_id), '[]'));
end $$;
-- the approver: owner, admin or finance, never one who counted or opened the count (the owner excepted); a change to the count voids it
create or replace function public.count_approve(p_id uuid, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.stock_counts;
begin
  select * into c from public.stock_counts where id = p_id for update;
  if not found or not coalesce(public.has_role(c.company_id, array['owner','admin','finance']), false) or not coalesce(public.wh_ok(c.warehouse_id), false) then raise exception 'يعتمد فروقات الجرد المالك أو الإدارة أو المالية' using errcode = '42501'; end if;
  if c.status not in ('draft','counted') then raise exception 'الجرد مرحّل أو ملغى'; end if;
  if c.blind and c.status = 'draft' then raise exception 'تُعتمد الفروقات بعد تسليم ورقة العد'; end if;
  if not coalesce(public.has_role(c.company_id, array['owner']), false) and ((select auth.uid()) = any(c.counted_by) or (select auth.uid()) = any(c.counters) or c.created_by = (select auth.uid())) then
    raise exception 'يعتمد الفروقات شخص لم يفتح الجرد ولم يشارك في العد'; end if;
  if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب ملاحظة الاعتماد (سبب الفروقات)'; end if;
  update public.stock_counts set appr_by = (select auth.uid()), appr_by_name = public.signer_name(c.company_id), appr_at = now(), appr_note = left(btrim(p_note), 500), appr_hash = public.count_hash(p_id),
    appr_value = (select coalesce(sum(value), 0) from public.count_diff(p_id)) where id = p_id;
end $$;
create or replace function public.count_appr_check(p_id uuid) returns void
language plpgsql stable security definer set search_path = public as $$
declare v jsonb := public.count_variance(p_id);
begin
  if (v->>'needs')::boolean and not (v->>'approved')::boolean then
    raise exception 'فروقات الجرد (% ريال) فوق الحد الذي حددته المنشأة: تحتاج اعتماد المالك أو الإدارة أو المالية قبل الترحيل', v->>'total'; end if;
end $$;
select public.c09_patch('public.count_post(uuid)', array[
  'perform pg_advisory_xact_lock(hashtext(''stock:'' || c.warehouse_id::text));', 'perform public.count_appr_check(p_id);
  perform pg_advisory_xact_lock(hashtext(''stock:'' || c.warehouse_id::text));']);

-- ================= 7. purchasing to a sales order, drop shipping =================
alter table public.purchase_order_lines add column if not exists so_line_id bigint references public.sales_order_lines(id) on delete set null;
alter table public.purchase_orders add column if not exists sales_order_id uuid references public.sales_orders(id) on delete set null,
  add column if not exists dropship boolean not null default false, add column if not exists ship_to jsonb,
  add column if not exists incoterm text check (incoterm in ('EXW','FCA','CPT','CIP','DAP','DPU','DDP','FAS','FOB','CFR','CIF')), add column if not exists incoterm_place text check (length(incoterm_place) <= 120);
alter table public.sales_orders add column if not exists incoterm text check (incoterm in ('EXW','FCA','CPT','CIP','DAP','DPU','DDP','FAS','FOB','CFR','CIF')), add column if not exists incoterm_place text check (length(incoterm_place) <= 120);
create index if not exists purchase_order_lines_so_line on public.purchase_order_lines(so_line_id) where so_line_id is not null;
create index if not exists purchase_orders_so on public.purchase_orders(sales_order_id) where sales_order_id is not null;
-- a purchase line bought for a sales line: same company, same item
create or replace function public.pol_so_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.so_line_id is not null and not exists(select 1 from public.sales_order_lines sl join public.sales_orders so on so.id = sl.order_id join public.purchase_orders po on po.id = new.order_id
      where sl.id = new.so_line_id and so.company_id = po.company_id and so.kind = 'order' and sl.item_id is not distinct from new.item_id) then
    raise exception 'بند أمر البيع لا يطابق بند الشراء'; end if;
  return new;
end $$;
create trigger pol_so_guard before insert or update of so_line_id on public.purchase_order_lines for each row execute function public.pol_so_guard();
create or replace function public.po_so_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.sales_order_id is not null and not exists(select 1 from public.sales_orders where id = new.sales_order_id and company_id = new.company_id and kind = 'order') then raise exception 'أمر البيع لا يخص المنشأة'; end if;
  return new;
end $$;
create trigger po_so_guard before insert or update of sales_order_id on public.purchase_orders for each row execute function public.po_so_guard();
-- editing the order's lines keeps each item's link to its sales line
select public.c09_patch('public.po_fill_lines(uuid,uuid,jsonb)', array[
  'declare l jsonb;', 'declare sol jsonb; l jsonb;',
  'delete from public.purchase_order_lines where order_id = p_id;', 'select jsonb_object_agg(item_id::text, so_line_id) into sol from public.purchase_order_lines where order_id = p_id and so_line_id is not null;
  delete from public.purchase_order_lines where order_id = p_id;',
  'insert into public.purchase_order_lines(order_id, item_id, description, qty, unit_price, vat_rate, amount, vat, fx_price, fx_amount)
      values (p_id, it.id, nullif(trim(l->>''desc''), ''''), q, f.unit, vr, f.amount, vt, f.fxp, f.fxa);',
  'insert into public.purchase_order_lines(order_id, item_id, description, qty, unit_price, vat_rate, amount, vat, fx_price, fx_amount, so_line_id)
      values (p_id, it.id, nullif(trim(l->>''desc''), ''''), q, f.unit, vr, f.amount, vt, f.fxp, f.fxa, coalesce(nullif(l->>''so_line'', '''')::bigint, (sol->>it.id::text)::bigint));']);

-- open sales lines still short: ordered − delivered − what open purchase lines bought for them − free stock in the order's warehouse
create or replace function public.so_buy_list(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc uuid[] := public.branch_scope(p_company);
begin
  if not coalesce(public.fin_can(p_company, 'purch'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((
   with l as (select sl.id, sl.order_id, sl.item_id, sl.qty - sl.delivered open_q, so.no, so.date, so.party_id, so.warehouse_id, so.branch_id
                from public.sales_order_lines sl join public.sales_orders so on so.id = sl.order_id
               where so.company_id = p_company and so.kind = 'order' and so.status = 'open' and sl.item_id is not null and sl.qty > sl.delivered and (sc is null or coalesce(so.branch_id = any(sc), false))),
   pg as (select pl.so_line_id, sum(pl.qty - pl.received) q from public.purchase_order_lines pl join public.purchase_orders po on po.id = pl.order_id where po.company_id = p_company and po.status = 'open' and pl.so_line_id in (select id from l) group by 1)
   select jsonb_agg(jsonb_build_object('line', l.id, 'order', l.order_id, 'no', l.no, 'date', l.date, 'customer', p.name, 'item', i.id, 'code', i.code, 'name', i.name, 'unit', i.unit, 'type', i.type, 'open', l.open_q, 'pegged', coalesce(pg.q, 0),
      'free', case when i.type = 'stock' then greatest(public.wh_qty(i.id, coalesce(l.warehouse_id, public.wh_default(p_company))), 0) end,
      'supplier', (select s.party_id from public.item_suppliers s where s.item_id = i.id order by s.preferred desc, s.lead_days nulls last limit 1),
      'price', coalesce((select s.price from public.item_suppliers s where s.item_id = i.id order by s.preferred desc, s.lead_days nulls last limit 1), i.purchase_price)) order by l.date, l.no)
     from l join public.items i on i.id = l.item_id left join public.parties p on p.id = l.party_id left join pg on pg.so_line_id = l.id where l.open_q - coalesce(pg.q, 0) > 0), '[]');
end $$;
-- a purchase order for a sales order's lines; dropship = the supplier delivers to the customer's address on the sales order
create or replace function public.so_purchase(p_order uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare so public.sales_orders; l jsonb; sl public.sales_order_lines; q numeric; pg numeric; ln jsonb := '[]'; pid uuid; ds boolean := coalesce((p_doc->>'dropship')::boolean, false); addr jsonb;
begin
  select * into so from public.sales_orders where id = p_order and kind = 'order';
  if not found or not coalesce(public.fin_can(so.company_id, 'purch'), false) or not (so.branch_id is null or coalesce(public.branch_ok(so.company_id, so.branch_id), false)) then raise exception 'أمر البيع غير موجود' using errcode = '42501'; end if;
  if so.status <> 'open' then raise exception 'أمر البيع ليس مفتوحاً'; end if;
  for l in select * from jsonb_array_elements(coalesce(p_doc->'lines', '[]')) loop
    q := nullif(l->>'qty', '')::numeric; continue when coalesce(q, 0) <= 0;
    select * into sl from public.sales_order_lines where id = (l->>'line')::bigint and order_id = so.id;
    if not found or sl.item_id is null then raise exception 'بند غير موجود في أمر البيع'; end if;
    select coalesce(sum(pl.qty - pl.received), 0) into pg from public.purchase_order_lines pl join public.purchase_orders po on po.id = pl.order_id where pl.so_line_id = sl.id and po.status = 'open';
    if q > sl.qty - sl.delivered - pg + 0.0005 then raise exception 'المتبقي للشراء لهذا البند % فقط', sl.qty - sl.delivered - pg; end if;
    ln := ln || jsonb_build_array(jsonb_build_object('item', sl.item_id, 'qty', q, 'price', coalesce(nullif(l->>'price', '')::numeric, 0), 'vat', coalesce(nullif(l->>'vat', '')::numeric, 15), 'so_line', sl.id, 'desc', sl.description));
  end loop;
  if jsonb_array_length(ln) = 0 then raise exception 'أدخل كمية لبند واحد على الأقل'; end if;
  if ds then
    addr := coalesce(so.address, case when so.address_id is not null then public.address_snap(so.address_id) end,
      (select public.address_snap(a.id) from public.party_addresses a where a.party_id = so.party_id and a.active order by a.is_default desc limit 1));
    if addr is null then raise exception 'للشحن المباشر: سجّل عنوان توصيل للعميل في أمر البيع أولا'; end if;
  end if;
  pid := public.po_save_wh(so.company_id, jsonb_build_object('party', p_doc->>'supplier', 'warehouse', so.warehouse_id, 'expected', p_doc->>'expected', 'currency', p_doc->>'currency', 'fx_rate', p_doc->>'fx_rate',
    'note', case when ds then 'شحن مباشر للعميل — أمر البيع ' else 'للأمر ' end || so.no || coalesce(' · ' || nullif(btrim(p_doc->>'note'), ''), ''), 'lines', ln));
  update public.purchase_orders set sales_order_id = so.id, dropship = ds, ship_to = case when ds then addr end, branch_id = coalesce(branch_id, so.branch_id),
    incoterm = coalesce(nullif(p_doc->>'incoterm', ''), incoterm) where id = pid;
  return pid;
end $$;
-- the supplier delivered to the customer: the receipt and the delivery are written together (the goods sit, reserved for the
-- order, in its warehouse until the invoice takes them out, as every delivery before its invoice)
create or replace function public.dropship_deliver(p_po uuid, p_doc jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare o public.purchase_orders; l jsonb; pl public.purchase_order_lines; gl jsonb := '[]'; dl jsonb := '[]'; gid uuid; nid uuid; d date := coalesce(nullif(p_doc->>'date', '')::date, current_date);
begin
  select * into o from public.purchase_orders where id = p_po;
  if not found or not coalesce(public.fin_can(o.company_id, 'purch'), false) then raise exception 'الأمر غير موجود' using errcode = '42501'; end if;
  if not o.dropship or o.sales_order_id is null then raise exception 'الأمر ليس شحنا مباشرا لأمر بيع'; end if;
  for l in select * from jsonb_array_elements(coalesce(p_doc->'lines', '[]')) loop
    continue when coalesce(nullif(l->>'qty', '')::numeric, 0) <= 0;
    select * into pl from public.purchase_order_lines where id = (l->>'line')::bigint and order_id = o.id;
    if not found or pl.so_line_id is null then raise exception 'بند غير مرتبط بأمر البيع'; end if;
    gl := gl || jsonb_build_array(jsonb_build_object('line', pl.id, 'qty', l->>'qty', 'batch', l->>'batch', 'expiry', l->>'expiry'));
    dl := dl || jsonb_build_array(jsonb_build_object('line', pl.so_line_id, 'qty', l->>'qty'));
  end loop;
  if jsonb_array_length(gl) = 0 then raise exception 'أدخل الكمية التي سلّمها المورد'; end if;
  gid := public.grn_post(o.id, jsonb_build_object('date', d, 'supplier_doc', p_doc->>'supplier_doc', 'note', 'شحن مباشر: سلّمه المورد للعميل', 'lines', gl));
  nid := public.delivery_post(o.sales_order_id, jsonb_build_object('date', d, 'received_by', p_doc->>'received_by', 'note', 'سلّمه المورد مباشرة — أمر الشراء ' || o.no, 'lines', dl));
  update public.delivery_notes set dstatus = 'delivered', delivered_at = now(), proof_name = nullif(btrim(coalesce(p_doc->>'received_by', '')), ''), address = coalesce(address, o.ship_to) where id = nid;
  return jsonb_build_object('receipt', gid, 'delivery', nid);
end $$;
-- the purchase lines bought for a sales order, and the sales order of a purchase order
create or replace function public.so_links(p_kind text, p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c uuid; br uuid;
begin
  if p_kind = 'so' then select company_id, branch_id into c, br from public.sales_orders where id = p_id;
  else select company_id, branch_id into c, br from public.purchase_orders where id = p_id; end if;
  if c is null or not (coalesce(public.fin_can(c, 'purch'), false) or coalesce(public.fin_can(c, 'sales'), false) or coalesce(public.fin_can(c, 'stock'), false)) or not (br is null or coalesce(public.branch_ok(c, br), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('po', po.id, 'po_no', po.no, 'po_status', po.status, 'dropship', po.dropship, 'so', so.id, 'so_no', so.no, 'item', i.name, 'code', i.code, 'qty', pl.qty, 'received', pl.received, 'so_line', sl.id, 'so_qty', sl.qty, 'delivered', sl.delivered,
      'supplier', case when coalesce(public.fin_can(c, 'purch'), false) then sp.name end) order by po.date, po.no)
    from public.purchase_order_lines pl join public.purchase_orders po on po.id = pl.order_id join public.sales_order_lines sl on sl.id = pl.so_line_id join public.sales_orders so on so.id = sl.order_id join public.items i on i.id = pl.item_id left join public.parties sp on sp.id = po.party_id
   where ((p_kind = 'so' and so.id = p_id) or (p_kind = 'po' and po.id = p_id))
     and (po.branch_id is null or coalesce(public.branch_ok(c, po.branch_id), false)) and (so.branch_id is null or coalesce(public.branch_ok(c, so.branch_id), false))), '[]');
end $$;
-- Incoterms 2020 on a purchase or sales order (the ICC's eleven rules; what each means for costs and risk is the contract's)
create or replace function public.incoterm_set(p_kind text, p_id uuid, p_code text, p_place text) returns void
language plpgsql security definer set search_path = public as $$
declare c uuid; st text; br uuid;
begin
  if p_kind = 'po' then select company_id, status, branch_id into c, st, br from public.purchase_orders where id = p_id;
  elsif p_kind = 'so' then select company_id, status, branch_id into c, st, br from public.sales_orders where id = p_id;
  else raise exception 'نوع غير معروف'; end if;
  if c is null or not coalesce(public.fin_can(c, case p_kind when 'po' then 'purch' else 'sales' end), false) or not (br is null or coalesce(public.branch_ok(c, br), false)) then raise exception 'المستند غير موجود' using errcode = '42501'; end if;
  if st = 'cancelled' then raise exception 'المستند ملغى'; end if;
  if nullif(p_code, '') is not null and p_code not in ('EXW','FCA','CPT','CIP','DAP','DPU','DDP','FAS','FOB','CFR','CIF') then raise exception 'شرط التسليم غير معروف'; end if;
  if p_kind = 'po' then update public.purchase_orders set incoterm = nullif(p_code, ''), incoterm_place = left(nullif(btrim(coalesce(p_place, '')), ''), 120) where id = p_id;
  else update public.sales_orders set incoterm = nullif(p_code, ''), incoterm_place = left(nullif(btrim(coalesce(p_place, '')), ''), 120) where id = p_id; end if;
end $$;

-- ================= 8. shipments, clearance, goods in transit =================
create table public.shipments (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade, no text not null,
  party_id uuid references public.parties(id), mode text not null default 'sea' check (mode in ('sea','air','land')),
  incoterm text check (incoterm in ('EXW','FCA','CPT','CIP','DAP','DPU','DDP','FAS','FOB','CFR','CIF')), incoterm_place text check (length(incoterm_place) <= 120),
  own_at text not null default 'ship' check (own_at in ('ship','arrival','delivery')),   -- when the goods become the company's (the contract's term)
  containers text check (length(containers) <= 500), bl_no text check (length(bl_no) <= 80), carrier text check (length(carrier) <= 160), vessel text check (length(vessel) <= 160),
  port_from text check (length(port_from) <= 120), port_to text check (length(port_to) <= 120), forwarder text check (length(forwarder) <= 160), broker text check (length(broker) <= 160),
  decl_no text check (length(decl_no) <= 60), etd date, eta date, atd date, ata date, delivered_on date,
  status text not null default 'booked' check (status in ('booked','shipped','arrived','docs','declared','inspection','duties','released','delivered','closed','cancelled')),
  note text check (length(note) <= 1000), branch_id uuid references public.branches(id),
  created_by uuid default auth.uid(), created_by_name text, created_at timestamptz not null default now(), unique (company_id, no)
);
create table public.shipment_lines (
  id bigint generated always as identity primary key, shipment_id uuid not null references public.shipments(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade,
  po_line_id bigint not null references public.purchase_order_lines(id), qty numeric(14,3) not null check (qty > 0), unique (shipment_id, po_line_id)
);
create table public.shipment_events (
  id bigint generated always as identity primary key, shipment_id uuid not null references public.shipments(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade,
  stage text not null, date date not null, note text check (length(note) <= 500), by_user uuid default auth.uid(), by_name text, at timestamptz not null default now()
);
create table public.shipment_docs (
  id bigint generated always as identity primary key, shipment_id uuid not null references public.shipments(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('ci','pl','bl','coo','saber','ins','decl','other')), label text check (length(label) <= 120), required boolean not null default true,
  state text not null default 'missing' check (state in ('missing','received','submitted','na')), ref_no text check (length(ref_no) <= 80), issued_on date, expiry date, note text check (length(note) <= 300),
  updated_by_name text, updated_at timestamptz not null default now()
);
create table public.transit_posts (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade, date date not null, value numeric(14,2) not null,
  entry_id uuid, reverse_id uuid, by_user uuid default auth.uid(), by_name text, at timestamptz not null default now(), unique (company_id, date)
);
create index shipments_co on public.shipments(company_id, status);
create index shipments_party on public.shipments(party_id);
create index shipments_branch on public.shipments(branch_id);
create index shipment_lines_s on public.shipment_lines(shipment_id);
create index shipment_lines_co on public.shipment_lines(company_id);
create index shipment_lines_pol on public.shipment_lines(po_line_id);
create index shipment_events_s on public.shipment_events(shipment_id);
create index shipment_events_co on public.shipment_events(company_id);
create index shipment_docs_s on public.shipment_docs(shipment_id);
create index shipment_docs_co on public.shipment_docs(company_id);
create index transit_posts_co on public.transit_posts(company_id);
create or replace function public.ship_stage_n(p_stage text) returns int language sql immutable set search_path = public as $$
  select array_position(array['booked','shipped','arrived','docs','declared','inspection','duties','released','delivered','closed'], p_stage)
$$;
-- the shipment and its lines (open purchase lines of its supplier's orders); the usual papers are listed at creation, each can be marked «not needed»
create or replace function public.shipment_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare sid uuid := nullif(p_doc->>'id', '')::uuid; s public.shipments; l jsonb; pl record; q numeric; ic text := nullif(p_doc->>'incoterm', ''); k text;
begin
  perform public.require_fin(p_company, 'purch');
  if ic is not null and ic not in ('EXW','FCA','CPT','CIP','DAP','DPU','DDP','FAS','FOB','CFR','CIF') then raise exception 'شرط التسليم غير معروف'; end if;
  if nullif(p_doc->>'eta', '')::date < nullif(p_doc->>'etd', '')::date then raise exception 'موعد الوصول بعد موعد الشحن'; end if;
  if sid is null then
    insert into public.shipments(company_id, no, party_id, created_by_name, branch_id) values (p_company, public.next_doc_no(p_company, 'SHP'), nullif(p_doc->>'party', '')::uuid, public.signer_name(p_company),
      (select b from unnest(public.branch_scope(p_company)) b limit 1)) returning id into sid;
    foreach k in array array['ci','pl','bl','coo','saber','ins','decl'] loop
      insert into public.shipment_docs(shipment_id, company_id, kind, required) values (sid, p_company, k, k not in ('saber','ins'));
    end loop;
  end if;
  select * into s from public.shipments where id = sid and company_id = p_company for update;
  if not found or not (s.branch_id is null or coalesce(public.branch_ok(p_company, s.branch_id), false)) then raise exception 'ملف الشحنة غير موجود'; end if;
  if s.status in ('closed','cancelled') then raise exception 'ملف الشحنة مقفل'; end if;
  if nullif(p_doc->>'party', '') is not null and not exists(select 1 from public.parties where id = (p_doc->>'party')::uuid and company_id = p_company and kind = 'supplier') then raise exception 'اختر المورد'; end if;
  update public.shipments set party_id = nullif(p_doc->>'party', '')::uuid, mode = coalesce(nullif(p_doc->>'mode', ''), mode), incoterm = ic, incoterm_place = nullif(btrim(coalesce(p_doc->>'incoterm_place', '')), ''),
    own_at = coalesce(nullif(p_doc->>'own_at', ''), own_at), containers = nullif(btrim(coalesce(p_doc->>'containers', '')), ''), bl_no = nullif(btrim(coalesce(p_doc->>'bl_no', '')), ''), carrier = nullif(btrim(coalesce(p_doc->>'carrier', '')), ''),
    vessel = nullif(btrim(coalesce(p_doc->>'vessel', '')), ''), port_from = nullif(btrim(coalesce(p_doc->>'port_from', '')), ''), port_to = nullif(btrim(coalesce(p_doc->>'port_to', '')), ''),
    forwarder = nullif(btrim(coalesce(p_doc->>'forwarder', '')), ''), broker = nullif(btrim(coalesce(p_doc->>'broker', '')), ''), decl_no = nullif(btrim(coalesce(p_doc->>'decl_no', '')), ''),
    etd = nullif(p_doc->>'etd', '')::date, eta = nullif(p_doc->>'eta', '')::date, note = nullif(btrim(coalesce(p_doc->>'note', '')), '') where id = sid;
  if p_doc ? 'lines' then
    if s.status not in ('booked','shipped') and exists(select 1 from public.shipment_lines where shipment_id = sid) then raise exception 'تُعدَّل بنود الشحنة قبل وصولها'; end if;
    delete from public.shipment_lines where shipment_id = sid;
    for l in select * from jsonb_array_elements(p_doc->'lines') loop
      q := nullif(l->>'qty', '')::numeric; continue when coalesce(q, 0) <= 0;
      select pol.*, po.company_id co, po.party_id pt, po.status pst into pl from public.purchase_order_lines pol join public.purchase_orders po on po.id = pol.order_id where pol.id = (l->>'line')::bigint;
      if not found or pl.co <> p_company or pl.item_id is null then raise exception 'بند الشراء غير موجود'; end if;
      if pl.pst <> 'open' then raise exception 'أمر الشراء ليس مفتوحاً'; end if;
      if nullif(p_doc->>'party', '') is not null and pl.pt <> (p_doc->>'party')::uuid then raise exception 'أوامر الشحنة لمورد واحد'; end if;
      if q > pl.qty - pl.received + 0.0005 then raise exception 'الكمية أكبر من المتبقي للاستلام في أمر الشراء'; end if;
      insert into public.shipment_lines(shipment_id, company_id, po_line_id, qty) values (sid, p_company, pl.id, q);
    end loop;
  end if;
  return sid;
exception when check_violation then raise exception 'راجع حقول الشحنة (الطول والقيم)';
end $$;
-- a clearance step with its date (forward only; arrival and departure dates follow); «delivered» needs the receipt posted first
create or replace function public.shipment_step(p_id uuid, p_stage text, p_date date, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare s public.shipments; d date := coalesce(p_date, public.riyadh_today());
begin
  select * into s from public.shipments where id = p_id for update;
  if not found or not coalesce(public.fin_can(s.company_id, 'purch'), false) or not (s.branch_id is null or coalesce(public.branch_ok(s.company_id, s.branch_id), false)) then raise exception 'ملف الشحنة غير موجود' using errcode = '42501'; end if;
  if s.status in ('closed','cancelled') then raise exception 'ملف الشحنة مقفل'; end if;
  if p_stage = 'cancel' then
    if s.status not in ('booked') then raise exception 'تُلغى الشحنة قبل شحنها فقط'; end if;
    update public.shipments set status = 'cancelled' where id = s.id;
    insert into public.shipment_events(shipment_id, company_id, stage, date, note, by_name) values (s.id, s.company_id, 'cancelled', d, left(nullif(btrim(coalesce(p_note, '')), ''), 500), public.signer_name(s.company_id));
    return;
  end if;
  if public.ship_stage_n(p_stage) is null then raise exception 'مرحلة غير معروفة'; end if;
  if public.ship_stage_n(p_stage) <= public.ship_stage_n(s.status) then raise exception 'المراحل تتقدم ولا تعود'; end if;
  if d > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if p_stage = 'delivered' and exists(select 1 from public.shipment_lines sl join public.purchase_order_lines pl on pl.id = sl.po_line_id where sl.shipment_id = s.id and pl.received < pl.qty and pl.received < sl.qty) then
    raise exception 'سجّل استلام البضاعة في المستودع (استلام البضاعة) قبل إقفال وصول الشحنة'; end if;
  update public.shipments set status = p_stage, atd = case when p_stage = 'shipped' or (atd is null and public.ship_stage_n(p_stage) >= 2) then coalesce(atd, d) else atd end,
    ata = case when public.ship_stage_n(p_stage) >= 3 and ata is null then d else ata end, delivered_on = case when p_stage = 'delivered' then d else delivered_on end where id = s.id;
  insert into public.shipment_events(shipment_id, company_id, stage, date, note, by_name) values (s.id, s.company_id, p_stage, d, left(nullif(btrim(coalesce(p_note, '')), ''), 500), public.signer_name(s.company_id));
end $$;
create or replace function public.shipment_doc_set(p_doc_id bigint, p_doc jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare x public.shipment_docs; s public.shipments;
begin
  select * into x from public.shipment_docs where id = p_doc_id;
  select * into s from public.shipments where id = x.shipment_id;
  if not found or not coalesce(public.fin_can(s.company_id, 'purch'), false) or not (s.branch_id is null or coalesce(public.branch_ok(s.company_id, s.branch_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.shipment_docs set state = coalesce(nullif(p_doc->>'state', ''), state), ref_no = nullif(btrim(coalesce(p_doc->>'ref_no', '')), ''), issued_on = nullif(p_doc->>'issued_on', '')::date, expiry = nullif(p_doc->>'expiry', '')::date,
    note = nullif(btrim(coalesce(p_doc->>'note', '')), ''), required = coalesce((p_doc->>'required')::boolean, required), updated_by_name = public.signer_name(s.company_id), updated_at = now() where id = x.id;
exception when check_violation then raise exception 'راجع حالة المستند وطول الحقول';
end $$;
create or replace function public.shipment_doc_add(p_ship uuid, p_label text) returns bigint
language plpgsql security definer set search_path = public as $$
declare s public.shipments; i bigint;
begin
  select * into s from public.shipments where id = p_ship;
  if not found or not coalesce(public.fin_can(s.company_id, 'purch'), false) or not (s.branch_id is null or coalesce(public.branch_ok(s.company_id, s.branch_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(btrim(coalesce(p_label, ''))) < 2 then raise exception 'اكتب اسم المستند'; end if;
  insert into public.shipment_docs(shipment_id, company_id, kind, label) values (s.id, s.company_id, 'other', left(btrim(p_label), 120)) returning id into i;
  return i;
end $$;
-- goods on the way that are already the company's: shipped (or arrived, by the shipment's term) and not yet received, at the order's price in riyals
create or replace function public.transit_goods(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not (coalesce(public.fin_can(p_company, 'purch'), false) or coalesce(public.fin_can(p_company, 'stock'), false) or coalesce(public.fin_can(p_company, 'je'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('shipment', s.id, 'no', s.no, 'status', s.status, 'own_at', s.own_at, 'eta', s.eta, 'atd', s.atd, 'ata', s.ata, 'supplier', p.name, 'po', po.no, 'po_id', po.id, 'item', i.id, 'code', i.code, 'name', i.name, 'unit', i.unit,
      'qty', least(sl.qty, pl.qty - pl.received), 'value', round(least(sl.qty, pl.qty - pl.received) * pl.unit_price, 2),
      'ours', (s.own_at = 'ship' and public.ship_stage_n(s.status) >= 2) or (s.own_at = 'arrival' and public.ship_stage_n(s.status) >= 3)) order by s.eta nulls last, s.no)
    from public.shipments s join public.shipment_lines sl on sl.shipment_id = s.id join public.purchase_order_lines pl on pl.id = sl.po_line_id join public.purchase_orders po on po.id = pl.order_id join public.items i on i.id = pl.item_id left join public.parties p on p.id = s.party_id
   where s.company_id = p_company and s.status in ('shipped','arrived','docs','declared','inspection','duties','released') and pl.qty > pl.received and (s.branch_id is null or coalesce(public.branch_ok(s.company_id, s.branch_id), false))), '[]');
end $$;
-- optional month-end entry: Dr 1305 goods in transit / Cr 2150 received not billed for the goods already the company's, reversed the next day
-- (the receipt books the stock as usual; a bill before the goods arrive already sits in 2150, so the pair stays right either way)
create or replace function public.transit_post(p_company uuid, p_date date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v numeric; je uuid; rv uuid; d date := coalesce(p_date, public.riyadh_today()); tid uuid := gen_random_uuid();
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','finance']), false) and not coalesce(public.fin_can(p_company, 'je'), false) then raise exception 'القيد للمالية' using errcode = '42501'; end if;
  perform public.need_all_branches(p_company);
  if d > public.riyadh_today() or d < public.riyadh_today() - 40 then raise exception 'تاريخ القيد خلال آخر 40 يوما'; end if;
  if exists(select 1 from public.transit_posts where company_id = p_company and date = d) then raise exception 'سُجّل قيد البضاعة في الطريق لهذا التاريخ'; end if;
  select coalesce(sum((x->>'value')::numeric), 0) into v from jsonb_array_elements(public.transit_goods(p_company)) x where (x->>'ours')::boolean;
  if v <= 0 then raise exception 'لا توجد بضاعة في الطريق مملوكة للمنشأة'; end if;
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header) values (p_company, '1305', 'بضاعة في الطريق', 'Goods in transit', 'asset', '1000', false) on conflict do nothing;
  perform public.ensure_grni(p_company);
  je := public.post_journal(p_company, d, 'بضاعة في الطريق مملوكة للمنشأة', 'stock', tid, jsonb_build_array(jsonb_build_object('a','1305','d',v), jsonb_build_object('a','2150','c',v)));
  rv := public.post_journal(p_company, d + 1, 'عكس قيد البضاعة في الطريق', 'stock', tid, jsonb_build_array(jsonb_build_object('a','2150','d',v), jsonb_build_object('a','1305','c',v)));
  insert into public.transit_posts(id, company_id, date, value, entry_id, reverse_id, by_name) values (tid, p_company, d, v, je, rv, public.signer_name(p_company));
  return jsonb_build_object('value', v, 'entry', je, 'reverse', rv);
end $$;
create or replace function public.shipment_view(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.shipments;
begin
  select * into s from public.shipments where id = p_id;
  if not found or not (coalesce(public.fin_can(s.company_id, 'purch'), false) or coalesce(public.fin_can(s.company_id, 'stock'), false)) or not (s.branch_id is null or coalesce(public.branch_ok(s.company_id, s.branch_id), false)) then raise exception 'ملف الشحنة غير موجود' using errcode = '42501'; end if;
  return to_jsonb(s) || jsonb_build_object('supplier', (select name from public.parties where id = s.party_id),
    'lines', coalesce((select jsonb_agg(jsonb_build_object('id', sl.id, 'line', pl.id, 'po', po.id, 'po_no', po.no, 'item', i.id, 'code', i.code, 'name', i.name, 'unit', i.unit, 'qty', sl.qty, 'ordered', pl.qty, 'received', pl.received,
       'value', case when coalesce(public.fin_can(s.company_id, 'purch'), false) then round(sl.qty * pl.unit_price, 2) end) order by po.no, pl.id)
      from public.shipment_lines sl join public.purchase_order_lines pl on pl.id = sl.po_line_id join public.purchase_orders po on po.id = pl.order_id join public.items i on i.id = pl.item_id where sl.shipment_id = s.id), '[]'),
    'events', coalesce((select jsonb_agg(to_jsonb(e) - 'by_user' order by e.at) from public.shipment_events e where e.shipment_id = s.id), '[]'),
    'docs', coalesce((select jsonb_agg(to_jsonb(x) order by x.id) from public.shipment_docs x where x.shipment_id = s.id), '[]'));
end $$;
-- the shipment's files: the archive's store (0286/0316) linked to the shipment, read by purchasing
do $$
declare d text;
begin
  select pg_get_constraintdef(oid) into d from pg_constraint where conrelid = 'public.archive_docs'::regclass and conname = 'archive_docs_doc_kind_check';
  if position('''shipment''' in d) = 0 then
    alter table public.archive_docs drop constraint archive_docs_doc_kind_check;
    execute 'alter table public.archive_docs add constraint archive_docs_doc_kind_check ' || replace(d, '(doc_kind = ANY (ARRAY[', '(doc_kind = ANY (ARRAY[''shipment''::text, ');
  end if;
  if position('''shipment''' in (select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.archive_docs'::regclass and conname = 'archive_docs_doc_kind_check')) = 0 then raise exception '0321: archive_docs kinds changed'; end if;
end $$;
select public.c09_patch('public.archive_doc_link_guard()', array[
  'when ''journal'' then', 'when ''shipment'' then exists(select 1 from public.shipments x where x.id = new.doc_id and x.company_id = new.company_id) and new.section = ''purch''
    when ''journal'' then']);

-- ================= 11. rules, change log, the read-only guard, grants =================
do $$
declare t text; r text;
begin
  for t, r in values
    ('scm_settings','company_id in (select public.my_cos())'),
    ('supply_seasons','company_id in (select public.perm_cos(''stock'')) or company_id in (select public.perm_cos(''purch''))'),
    ('forecast_snaps','company_id in (select public.perm_cos(''stock'')) or company_id in (select public.perm_cos(''purch''))'), ('forecast_runs',''),
    ('reorder_changes','company_id in (select public.perm_cos(''stock'')) or company_id in (select public.perm_cos(''purch''))'),
    ('mps_plans','company_id in (select public.perm_cos(''stock'')) or company_id in (select public.perm_cos(''purch''))'), ('mps_lines','plan_id in (select p.id from public.mps_plans p)'),
    ('sop_cycles','company_id in (select public.perm_cos(''stock'')) or company_id in (select public.perm_cos(''purch'')) or company_id in (select public.perm_cos(''sales'')) or company_id in (select public.role_cos(array[''owner'',''admin'',''finance'']))'),
    ('transfer_requests','company_id in (select public.perm_cos(''stock'')) and (from_wh in (select w.id from public.warehouses w) or to_wh in (select w.id from public.warehouses w))'),
    ('transfer_request_lines','request_id in (select x.id from public.transfer_requests x)'),
    ('shipments','(company_id in (select public.perm_cos(''purch'')) or company_id in (select public.perm_cos(''stock''))) and (company_id in (select public.unscoped_cos()) or branch_id is null or branch_id in (select public.scoped_branch_ids()))'),
    ('shipment_lines','shipment_id in (select s.id from public.shipments s)'), ('shipment_events','shipment_id in (select s.id from public.shipments s)'), ('shipment_docs','shipment_id in (select s.id from public.shipments s)'),
    ('transit_posts','company_id in (select public.role_cos(array[''owner'',''admin'',''finance''])) or company_id in (select public.perm_cos(''je''))') loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    if r <> '' then
      execute format('create policy %I on public.%I for select using (%s)', t || '_r', t, r);
      execute format('grant select on public.%I to authenticated', t); end if;
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
    if t not in ('forecast_snaps','forecast_runs','shipment_events') then
      execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t); end if;
  end loop;
end $$;
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('scm_settings_get','scm_settings_set','season_save','season_bulk','season_forecast','season_apply','forecast_freeze','forecast_accuracy',
      'safety_calc','safety_apply','mps_suggest','mps_save','mps_act','mps_view','sop_figures','sop_save','sop_act','trq_save','trq_decide','trq_cancel','dist_plan','dist_make','count_variance','count_approve',
      'so_buy_list','so_purchase','dropship_deliver','so_links','incoterm_set','shipment_save','shipment_step','shipment_doc_set','shipment_doc_add','transit_goods','transit_post','shipment_view') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('scm_cfg','scm_demand','scm_reader','fc_calc','fc_freeze_co','supply_daily','svc_z','ss_calc','trq_new','count_diff','count_hash','count_appr_check',
      'pol_so_guard','po_so_guard','ship_stage_n') loop
    execute format('revoke all on function %s from public, anon, authenticated', f); end loop;
end $$;
drop function public.c09_patch(regprocedure, text[]);
notify pgrst, 'reload schema';
