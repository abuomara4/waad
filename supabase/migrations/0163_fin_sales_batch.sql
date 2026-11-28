-- 0163 finance and sales batch (owner's list of free features): cheque printing, budget scenarios, customer satisfaction (CSAT),
-- subscription billing, an appointment booking link, a sales forecast and delivery with proof of delivery.

-- ---------------- 8. cheque printing: one layout per company (positions in mm on the bank's cheque), printed cheques are marked ----------------
alter table public.companies add column if not exists cheque_layout jsonb;
alter table public.cheques add column if not exists payee_name text check (payee_name is null or length(payee_name) <= 150),
  add column if not exists printed_at timestamptz, add column if not exists printed_by uuid;
create or replace function public.cheque_layout_set(p_company uuid, p_layout jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'purch');
  if p_layout is not null and jsonb_typeof(p_layout) <> 'object' then raise exception 'تخطيط غير صحيح' using errcode = '22023'; end if;
  update public.companies set cheque_layout = p_layout where id = p_company;
end $$;
create or replace function public.cheque_printed(p_id uuid, p_payee text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.cheques;
begin
  select * into c from public.cheques where id = p_id;
  if not found then raise exception 'الشيك غير موجود' using errcode = 'P0002'; end if;
  perform public.require_fin(c.company_id, 'purch');
  if c.direction <> 'out' then raise exception 'تُطبع الشيكات الصادرة فقط' using errcode = '22023'; end if;
  if c.status = 'cancelled' then raise exception 'الشيك ملغى' using errcode = '22023'; end if;
  update public.cheques set printed_at = now(), printed_by = (select auth.uid()), payee_name = coalesce(nullif(btrim(coalesce(p_payee, '')), ''), payee_name) where id = p_id;
end $$;

-- ---------------- 9. budget scenarios: alternatives to the budget (from the budget or last year's actual ± %), compared with the actual ----------------
create table if not exists public.budget_scenarios (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  year int not null check (year between 2000 and 2100),
  name text not null check (length(btrim(name)) between 2 and 80),
  note text check (note is null or length(note) <= 500),
  created_at timestamptz not null default now(),
  unique (company_id, year, name)
);
create table if not exists public.budget_scenario_lines (
  scenario_id uuid not null references public.budget_scenarios(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  account_code text not null,
  months numeric(14,2)[] not null check (array_length(months, 1) = 12),
  primary key (scenario_id, account_code)
);
create index if not exists budget_scenario_lines_co on public.budget_scenario_lines(company_id);
alter table public.budget_scenarios enable row level security;
alter table public.budget_scenario_lines enable row level security;
revoke all on public.budget_scenarios, public.budget_scenario_lines from anon;
grant select on public.budget_scenarios, public.budget_scenario_lines to authenticated;
drop policy if exists bsc_read on public.budget_scenarios;
create policy bsc_read on public.budget_scenarios for select using (public.fin_can(company_id, 'reports') or public.fin_can(company_id, 'coa'));
drop policy if exists bscl_read on public.budget_scenario_lines;
create policy bscl_read on public.budget_scenario_lines for select using (public.fin_can(company_id, 'reports') or public.fin_can(company_id, 'coa'));

-- p_from: 'budget' (this year's budget, all cost centres) or 'actual' (last year's actual by month); p_pct adds or removes a %
create or replace function public.scenario_create(p_company uuid, p_year int, p_name text, p_from text, p_pct numeric) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid; f numeric := 1 + coalesce(p_pct, 0) / 100;
begin
  perform public.require_fin(p_company, 'coa');
  if p_from not in ('budget','actual','empty') then raise exception 'المصدر غير صحيح' using errcode = '22023'; end if;
  if coalesce(p_pct, 0) < -100 or coalesce(p_pct, 0) > 1000 then raise exception 'النسبة غير منطقية' using errcode = '22023'; end if;
  insert into public.budget_scenarios(company_id, year, name) values (p_company, p_year, btrim(p_name)) returning id into v;
  if p_from = 'budget' then
    insert into public.budget_scenario_lines(scenario_id, company_id, account_code, months)
      select v, p_company, b.account_code, array(select round(sum(b2.months[i]) * f, 2) from generate_series(1, 12) i, public.budgets b2 where b2.company_id = p_company and b2.year = p_year and b2.account_code = b.account_code group by i order by i)
        from public.budgets b where b.company_id = p_company and b.year = p_year group by b.account_code;
  elsif p_from = 'actual' then
    insert into public.budget_scenario_lines(scenario_id, company_id, account_code, months)
      select v, p_company, a.code, array(select round(coalesce((select sum(case when a.type = 'rev' then l.credit - l.debit else l.debit - l.credit end) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
                where l.company_id = p_company and l.account_code = a.code and e.date >= make_date(p_year - 1, i, 1) and e.date < (make_date(p_year - 1, i, 1) + interval '1 month') and e.source <> 'closing'), 0) * f, 2) from generate_series(1, 12) i order by i)
        from public.accounts a where a.company_id = p_company and a.type in ('rev','exp') and not a.is_header
         and exists(select 1 from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where l.company_id = p_company and l.account_code = a.code and extract(year from e.date) = p_year - 1);
  end if;
  return v;
end $$;
create or replace function public.scenario_line_set(p_scenario uuid, p_account text, p_months numeric[]) returns void
language plpgsql security definer set search_path = public as $$
declare s public.budget_scenarios;
begin
  select * into s from public.budget_scenarios where id = p_scenario;
  if not found then raise exception 'السيناريو غير موجود' using errcode = 'P0002'; end if;
  perform public.require_fin(s.company_id, 'coa');
  if not exists(select 1 from public.accounts where company_id = s.company_id and code = p_account and type in ('rev','exp') and not is_header) then raise exception 'الحساب غير موجود' using errcode = 'P0002'; end if;
  if p_months is null or array_length(p_months, 1) <> 12 then raise exception 'اكتب 12 شهرا' using errcode = '22023'; end if;
  insert into public.budget_scenario_lines(scenario_id, company_id, account_code, months) values (p_scenario, s.company_id, p_account, p_months)
    on conflict (scenario_id, account_code) do update set months = excluded.months;
end $$;
create or replace function public.scenario_delete(p_scenario uuid) returns void
language plpgsql security definer set search_path = public as $$
declare s public.budget_scenarios;
begin
  select * into s from public.budget_scenarios where id = p_scenario;
  if not found then return; end if;
  perform public.require_fin(s.company_id, 'coa');
  delete from public.budget_scenarios where id = p_scenario;
end $$;
-- per revenue/expense account: the budget, every scenario of the year and the actual so far (yearly totals)
create or replace function public.scenario_compare(p_company uuid, p_year int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.fin_can(p_company, 'reports') or public.fin_can(p_company, 'coa')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'scenarios', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by created_at) from public.budget_scenarios where company_id = p_company and year = p_year), '[]'),
    'rows', coalesce((select jsonb_agg(x order by x->>'code') from (
      select jsonb_build_object('code', a.code, 'name', a.name, 'type', a.type,
        'budget', coalesce((select sum(m) from public.budgets b, unnest(b.months) m where b.company_id = p_company and b.year = p_year and b.account_code = a.code), 0),
        'actual', coalesce((select sum(case when a.type = 'rev' then l.credit - l.debit else l.debit - l.credit end) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
                   where l.company_id = p_company and l.account_code = a.code and extract(year from e.date) = p_year and e.source <> 'closing'), 0),
        'sc', coalesce((select jsonb_object_agg(sl.scenario_id, (select sum(m) from unnest(sl.months) m)) from public.budget_scenario_lines sl join public.budget_scenarios s on s.id = sl.scenario_id
                   where s.company_id = p_company and s.year = p_year and sl.account_code = a.code), '{}')) x
        from public.accounts a where a.company_id = p_company and a.type in ('rev','exp') and not a.is_header
         and (exists(select 1 from public.budgets b where b.company_id = p_company and b.year = p_year and b.account_code = a.code)
           or exists(select 1 from public.budget_scenario_lines sl join public.budget_scenarios s on s.id = sl.scenario_id where s.company_id = p_company and s.year = p_year and sl.account_code = a.code))) q), '[]'));
end $$;

-- ---------------- 10. customer satisfaction (CSAT): a private link per invoice / ticket / delivery, answered once without signing in ----------------
create table if not exists public.csat_requests (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  token text not null unique check (token ~ '^[0-9a-f]{64}$'),
  party_id uuid references public.parties(id) on delete set null,
  ref_kind text not null check (ref_kind in ('invoice','ticket','delivery','visit','other')),
  ref_id uuid, ref_label text check (ref_label is null or length(ref_label) <= 120),
  score int check (score between 1 and 5), comment text check (comment is null or length(comment) <= 1000),
  answered_at timestamptz, created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists csat_co on public.csat_requests(company_id, created_at);
create index if not exists csat_party on public.csat_requests(party_id);
alter table public.csat_requests enable row level security;
revoke all on public.csat_requests from anon;
grant select on public.csat_requests to authenticated;
drop policy if exists csat_read on public.csat_requests;
create policy csat_read on public.csat_requests for select using (public.fin_can(company_id, 'sales'));
create or replace function public.csat_link(p_company uuid, p_kind text, p_ref uuid, p_label text, p_party uuid) returns text
language plpgsql security definer set search_path = public as $$
declare t text;
begin
  perform public.require_fin(p_company, 'sales');
  if p_party is not null and not exists(select 1 from public.parties where id = p_party and company_id = p_company) then raise exception 'العميل غير موجود' using errcode = 'P0002'; end if;
  select token into t from public.csat_requests where company_id = p_company and ref_kind = p_kind and ref_id is not distinct from p_ref and p_ref is not null and answered_at is null limit 1;
  if t is not null then return t; end if;
  t := encode(gen_random_bytes(32), 'hex');
  insert into public.csat_requests(company_id, token, party_id, ref_kind, ref_id, ref_label) values (p_company, t, p_party, p_kind, p_ref, nullif(btrim(coalesce(p_label, '')), ''));
  return t;
end $$;
create or replace function public.csat_view(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r public.csat_requests; c public.companies;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then return null; end if;
  select * into r from public.csat_requests where token = p_token; if not found then return null; end if;
  select * into c from public.companies where id = r.company_id;
  return jsonb_build_object('company', c.name, 'logo', c.logo, 'ref', r.ref_label, 'kind', r.ref_kind, 'answered', r.answered_at is not null, 'expired', r.created_at < now() - interval '60 days');
end $$;
create or replace function public.csat_answer(p_token text, p_score int, p_comment text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.csat_requests;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then raise exception 'رابط غير صحيح'; end if;
  select * into r from public.csat_requests where token = p_token for update;
  if not found then raise exception 'رابط غير صحيح'; end if;
  if r.answered_at is not null then raise exception 'شكرا، وصلنا تقييمك من قبل'; end if;
  if r.created_at < now() - interval '60 days' then raise exception 'انتهت صلاحية الرابط'; end if;
  if p_score is null or p_score not between 1 and 5 then raise exception 'اختر تقييما من 1 إلى 5'; end if;
  update public.csat_requests set score = p_score, comment = nullif(left(btrim(coalesce(p_comment, '')), 1000), ''), answered_at = now() where id = r.id;
end $$;
create or replace function public.csat_summary(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'sales');
  return (select jsonb_build_object('sent', count(*), 'answered', count(answered_at), 'avg', round(avg(score), 2),
      'csat', case when count(score) > 0 then round(100.0 * count(*) filter (where score >= 4) / count(score), 1) end,
      'dist', jsonb_build_array(count(*) filter (where score = 1), count(*) filter (where score = 2), count(*) filter (where score = 3), count(*) filter (where score = 4), count(*) filter (where score = 5)))
    from public.csat_requests where company_id = p_company and created_at::date between p_from and p_to);
end $$;

-- ---------------- 11. subscription billing: plans and customer subscriptions, each issuing through a recurring invoice; MRR and churn ----------------
create table if not exists public.sub_plans (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 80),
  item_id uuid not null references public.items(id),
  price numeric(14,2) not null check (price >= 0),
  every_months int not null default 1 check (every_months in (1, 3, 6, 12)),
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create index if not exists sub_plans_co on public.sub_plans(company_id);
create index if not exists sub_plans_item on public.sub_plans(item_id);
create table if not exists public.customer_subscriptions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  party_id uuid not null references public.parties(id) on delete cascade,
  plan_id uuid not null references public.sub_plans(id),
  qty numeric(10,2) not null default 1 check (qty > 0),
  price numeric(14,2) not null check (price >= 0),
  start_date date not null,
  status text not null default 'active' check (status in ('active','paused','cancelled')),
  cancelled_on date, cancel_reason text check (cancel_reason is null or length(cancel_reason) <= 300),
  recurring_id uuid references public.recurring_invoices(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists csubs_co on public.customer_subscriptions(company_id, status);
create index if not exists csubs_party on public.customer_subscriptions(party_id);
create index if not exists csubs_plan on public.customer_subscriptions(plan_id);
create index if not exists csubs_rec on public.customer_subscriptions(recurring_id);
alter table public.sub_plans enable row level security;
alter table public.customer_subscriptions enable row level security;
revoke all on public.sub_plans, public.customer_subscriptions from anon;
grant select on public.sub_plans, public.customer_subscriptions to authenticated;
drop policy if exists subp_read on public.sub_plans;
create policy subp_read on public.sub_plans for select using (public.fin_can(company_id, 'sales'));
drop policy if exists csub_read on public.customer_subscriptions;
create policy csub_read on public.customer_subscriptions for select using (public.fin_can(company_id, 'sales'));
create or replace function public.sub_plan_save(p_company uuid, p_id uuid, p_name text, p_item uuid, p_price numeric, p_every int, p_active boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := p_id;
begin
  perform public.require_fin(p_company, 'sales');
  if not exists(select 1 from public.items where id = p_item and company_id = p_company) then raise exception 'الصنف غير موجود' using errcode = 'P0002'; end if;
  if v is null then insert into public.sub_plans(company_id, name, item_id, price, every_months, active) values (p_company, btrim(p_name), p_item, p_price, coalesce(p_every, 1), coalesce(p_active, true)) returning id into v;
  else update public.sub_plans set name = btrim(p_name), item_id = p_item, price = p_price, every_months = coalesce(p_every, 1), active = coalesce(p_active, true) where id = v and company_id = p_company;
    if not found then raise exception 'الباقة غير موجودة' using errcode = 'P0002'; end if; end if;
  return v;
end $$;
create or replace function public.csub_start(p_company uuid, p_party uuid, p_plan uuid, p_qty numeric, p_start date) returns uuid
language plpgsql security definer set search_path = public as $$
declare p public.sub_plans; rid uuid; v uuid; q numeric := coalesce(p_qty, 1);
begin
  perform public.require_fin(p_company, 'sales');
  select * into p from public.sub_plans where id = p_plan and company_id = p_company and active;
  if not found then raise exception 'الباقة غير موجودة' using errcode = 'P0002'; end if;
  if not exists(select 1 from public.parties where id = p_party and company_id = p_company and kind = 'customer') then raise exception 'العميل غير موجود' using errcode = 'P0002'; end if;
  if p_start is null then raise exception 'حدد تاريخ البداية' using errcode = '22023'; end if;
  insert into public.recurring_invoices(company_id, party_id, title, lines, every_months, next_date)
    values (p_company, p_party, left('اشتراك ' || p.name, 120), jsonb_build_array(jsonb_build_object('item', p.item_id, 'qty', q, 'price', p.price)), p.every_months, p_start) returning id into rid;
  insert into public.customer_subscriptions(company_id, party_id, plan_id, qty, price, start_date, recurring_id) values (p_company, p_party, p_plan, q, p.price, p_start, rid) returning id into v;
  return v;
end $$;
create or replace function public.csub_status(p_id uuid, p_status text, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare s public.customer_subscriptions;
begin
  select * into s from public.customer_subscriptions where id = p_id for update;
  if not found then raise exception 'الاشتراك غير موجود' using errcode = 'P0002'; end if;
  perform public.require_fin(s.company_id, 'sales');
  if s.status = 'cancelled' then raise exception 'الاشتراك ملغى' using errcode = '22023'; end if;
  if p_status not in ('active','paused','cancelled') then raise exception 'حالة غير صحيحة' using errcode = '22023'; end if;
  if p_status = 'cancelled' and length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب الإلغاء' using errcode = '22023'; end if;
  update public.customer_subscriptions set status = p_status, cancelled_on = case when p_status = 'cancelled' then public.riyadh_today() end,
    cancel_reason = case when p_status = 'cancelled' then left(btrim(p_reason), 300) end where id = p_id;
  update public.recurring_invoices set active = (p_status = 'active') where id = s.recurring_id;
end $$;
-- monthly recurring revenue = Σ active price × qty ÷ months of the period; churn = cancelled in the last 30 days ÷ active 30 days ago
create or replace function public.csub_metrics(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d date := public.riyadh_today(); mrr numeric; act int; lost int; base int; lost_mrr numeric;
begin
  perform public.require_fin(p_company, 'sales');
  select coalesce(sum(s.price * s.qty / p.every_months), 0), count(*) into mrr, act from public.customer_subscriptions s join public.sub_plans p on p.id = s.plan_id where s.company_id = p_company and s.status = 'active';
  select count(*), coalesce(sum(s.price * s.qty / p.every_months), 0) into lost, lost_mrr from public.customer_subscriptions s join public.sub_plans p on p.id = s.plan_id where s.company_id = p_company and s.status = 'cancelled' and s.cancelled_on > d - 30;
  select count(*) into base from public.customer_subscriptions where company_id = p_company and start_date <= d - 30 and (status <> 'cancelled' or cancelled_on > d - 30);
  return jsonb_build_object('mrr', round(mrr, 2), 'arr', round(mrr * 12, 2), 'active', act, 'paused', (select count(*) from public.customer_subscriptions where company_id = p_company and status = 'paused'),
    'churned_30', lost, 'churned_mrr_30', round(lost_mrr, 2), 'churn_pct', case when base > 0 then round(100.0 * lost / base, 1) end,
    'new_30', (select count(*) from public.customer_subscriptions where company_id = p_company and start_date > d - 30));
end $$;

-- ---------------- 12. appointment booking link: a public page with free times; bookings land in the company ----------------
create table if not exists public.booking_pages (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  token text not null unique check (token ~ '^[0-9a-f]{32}$'),
  title text not null check (length(btrim(title)) between 2 and 120),
  note text check (note is null or length(note) <= 500),
  minutes int not null default 30 check (minutes between 10 and 240),
  days int[] not null default '{0,1,2,3,4}',          -- 0 = Sunday … 6 = Saturday
  from_time time not null default '09:00', to_time time not null default '17:00',
  per_slot int not null default 1 check (per_slot between 1 and 20),
  ahead_days int not null default 30 check (ahead_days between 1 and 120),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  check (from_time < to_time)
);
create index if not exists booking_pages_co on public.booking_pages(company_id);
create table if not exists public.bookings (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  page_id uuid not null references public.booking_pages(id) on delete cascade,
  start_at timestamp not null,                         -- Riyadh time
  name text not null check (length(btrim(name)) between 3 and 120),
  phone text not null check (phone ~ '^[0-9+ ]{8,20}$'),
  email text check (email is null or email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  note text check (note is null or length(note) <= 500),
  status text not null default 'booked' check (status in ('booked','done','cancelled','noshow')),
  created_at timestamptz not null default now()
);
create index if not exists bookings_page on public.bookings(page_id, start_at);
create index if not exists bookings_co on public.bookings(company_id, start_at);
create table if not exists public.booking_hits (ip text not null, at timestamptz not null default now());
create index if not exists booking_hits_ip on public.booking_hits(ip, at);
alter table public.booking_pages enable row level security;
alter table public.bookings enable row level security;
alter table public.booking_hits enable row level security;
revoke all on public.booking_pages, public.bookings, public.booking_hits from anon;
revoke all on public.booking_hits from authenticated;
grant select on public.booking_pages, public.bookings to authenticated;
drop policy if exists bkp_read on public.booking_pages;
create policy bkp_read on public.booking_pages for select using (public.fin_can(company_id, 'sales'));
drop policy if exists bk_read on public.bookings;
create policy bk_read on public.bookings for select using (public.fin_can(company_id, 'sales'));
create or replace function public.booking_page_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := p_id; ds int[];
begin
  perform public.require_fin(p_company, 'sales');
  ds := array(select distinct x::int from jsonb_array_elements_text(coalesce(p->'days', '[0,1,2,3,4]')) x where x ~ '^[0-6]$' order by 1);
  if cardinality(ds) = 0 then raise exception 'اختر يوما واحدا على الأقل' using errcode = '22023'; end if;
  if v is null then
    insert into public.booking_pages(company_id, token, title, note, minutes, days, from_time, to_time, per_slot, ahead_days, active)
      values (p_company, encode(gen_random_bytes(16), 'hex'), btrim(p->>'title'), nullif(btrim(coalesce(p->>'note', '')), ''), coalesce((p->>'minutes')::int, 30), ds,
              coalesce((p->>'from')::time, '09:00'), coalesce((p->>'to')::time, '17:00'), coalesce((p->>'per_slot')::int, 1), coalesce((p->>'ahead')::int, 30), coalesce((p->>'active')::boolean, true)) returning id into v;
  else
    update public.booking_pages set title = btrim(p->>'title'), note = nullif(btrim(coalesce(p->>'note', '')), ''), minutes = coalesce((p->>'minutes')::int, 30), days = ds,
      from_time = coalesce((p->>'from')::time, '09:00'), to_time = coalesce((p->>'to')::time, '17:00'), per_slot = coalesce((p->>'per_slot')::int, 1), ahead_days = coalesce((p->>'ahead')::int, 30),
      active = coalesce((p->>'active')::boolean, true) where id = v and company_id = p_company;
    if not found then raise exception 'صفحة الحجز غير موجودة' using errcode = 'P0002'; end if;
  end if;
  return v;
end $$;
-- the free start times of one page for a day (Riyadh time), already-taken and past times removed
create or replace function public.booking_free(p_page uuid, p_day date) returns setof time
language sql stable security definer set search_path = public as $$
  select t::time from public.booking_pages bp, generate_series(p_day + bp.from_time, p_day + bp.to_time - make_interval(mins => bp.minutes), make_interval(mins => bp.minutes)) t
   where bp.id = p_page and bp.active and extract(dow from p_day)::int = any(bp.days) and p_day between public.riyadh_today() and public.riyadh_today() + bp.ahead_days
     and t > (now() at time zone 'Asia/Riyadh')
     and (select count(*) from public.bookings b where b.page_id = bp.id and b.start_at = t and b.status <> 'cancelled') < bp.per_slot
   order by 1
$$;
create or replace function public.booking_view(p_token text, p_day date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare bp public.booking_pages; c public.companies;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{32}$' then return null; end if;
  select * into bp from public.booking_pages where token = p_token and active; if not found then return null; end if;
  select * into c from public.companies where id = bp.company_id;
  return jsonb_build_object('company', c.name, 'logo', c.logo, 'title', bp.title, 'note', bp.note, 'minutes', bp.minutes, 'days', bp.days, 'ahead', bp.ahead_days, 'today', public.riyadh_today(),
    'free', coalesce((select jsonb_agg(to_char(t, 'HH24:MI')) from public.booking_free(bp.id, coalesce(p_day, public.riyadh_today())) t), '[]'));
end $$;
create or replace function public.booking_make(p_token text, p_day date, p_time text, p_name text, p_phone text, p_email text, p_note text) returns text
language plpgsql volatile security definer set search_path = public as $$
declare hdr text := nullif(current_setting('request.headers', true), ''); v_ip text; bp public.booking_pages; st timestamp;
begin
  begin v_ip := nullif(trim(coalesce(hdr::json ->> 'cf-connecting-ip', hdr::json ->> 'x-real-ip', split_part(hdr::json ->> 'x-forwarded-for', ',', 1))), ''); exception when others then v_ip := null; end;
  v_ip := coalesce(v_ip, 'unknown');
  if (select count(*) from public.booking_hits where ip = v_ip and at > now() - interval '1 hour') >= 5
     or (select count(*) from public.booking_hits where at > now() - interval '1 minute') >= 60 then raise exception 'محاولات كثيرة — حاول لاحقا'; end if;
  delete from public.booking_hits where at < now() - interval '1 day';
  insert into public.booking_hits(ip) values (v_ip);
  if p_token is null or p_token !~ '^[0-9a-f]{32}$' then raise exception 'رابط غير صحيح'; end if;
  select * into bp from public.booking_pages where token = p_token and active for update; if not found then raise exception 'رابط غير صحيح'; end if;
  if p_time !~ '^\d{2}:\d{2}$' then raise exception 'اختر الوقت'; end if;
  st := p_day + p_time::time;
  if not exists(select 1 from public.booking_free(bp.id, p_day) t where t = p_time::time) then raise exception 'هذا الوقت لم يعد متاحا، اختر وقتا آخر'; end if;
  if length(btrim(coalesce(p_name, ''))) < 3 then raise exception 'اكتب اسمك'; end if;
  if coalesce(p_phone, '') !~ '^[0-9+ ]{8,20}$' then raise exception 'اكتب رقم جوال صحيحا'; end if;
  insert into public.bookings(company_id, page_id, start_at, name, phone, email, note) values (bp.company_id, bp.id, st, btrim(p_name), btrim(p_phone), nullif(btrim(coalesce(p_email, '')), ''), nullif(left(btrim(coalesce(p_note, '')), 500), ''));
  return to_char(st, 'YYYY-MM-DD HH24:MI');
end $$;
create or replace function public.booking_status(p_id uuid, p_status text) returns void
language plpgsql security definer set search_path = public as $$
declare b public.bookings;
begin
  select * into b from public.bookings where id = p_id;
  if not found then raise exception 'الحجز غير موجود' using errcode = 'P0002'; end if;
  perform public.require_fin(b.company_id, 'sales');
  if p_status not in ('booked','done','cancelled','noshow') then raise exception 'حالة غير صحيحة' using errcode = '22023'; end if;
  update public.bookings set status = p_status where id = p_id;
end $$;

-- ---------------- 13. sales forecast: last 12 months' net sales + a straight-line trend + the weighted CRM pipeline by expected close ----------------
-- pure: least-squares line through the values, extended p_ahead steps (never below zero)
create or replace function public.forecast_linear(p_vals numeric[], p_ahead int) returns numeric[]
language plpgsql immutable set search_path = public as $$
declare n int := coalesce(array_length(p_vals, 1), 0); sx numeric := 0; sy numeric := 0; sxy numeric := 0; sxx numeric := 0; a numeric; b numeric; out numeric[] := '{}'; i int;
begin
  if n = 0 then return array_fill(0::numeric, array[p_ahead]); end if;
  for i in 1..n loop sx := sx + i; sy := sy + p_vals[i]; sxy := sxy + i * p_vals[i]; sxx := sxx + i * i; end loop;
  b := case when n * sxx - sx * sx = 0 then 0 else (n * sxy - sx * sy) / (n * sxx - sx * sx) end; a := (sy - b * sx) / n;
  for i in 1..p_ahead loop out := out || greatest(round(a + b * (n + i), 2), 0); end loop;
  return out;
end $$;
create or replace function public.sales_forecast(p_company uuid, p_ahead int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m0 date := date_trunc('month', public.riyadh_today())::date; hist numeric[]; k int := least(greatest(coalesce(p_ahead, 3), 1), 12);
begin
  perform public.require_fin(p_company, 'sales');
  hist := array(select coalesce((select sum(s.subtotal) from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= g and s.date < g + interval '1 month'), 0)
                     - coalesce((select sum(n.subtotal) from public.credit_notes n where n.company_id = p_company and n.kind = 'sales' and n.date >= g and n.date < g + interval '1 month'), 0)
                  from generate_series(m0 - interval '12 months', m0 - interval '1 month', interval '1 month') g order by g);
  return jsonb_build_object(
    'history', (select jsonb_agg(jsonb_build_object('month', to_char(m0 - make_interval(months => 12 - i + 1), 'YYYY-MM'), 'sales', hist[i])) from generate_series(1, 12) i),
    'this_month', coalesce((select sum(s.subtotal) from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= m0), 0),
    'forecast', (select jsonb_agg(jsonb_build_object('month', to_char(m0 + make_interval(months => i - 1), 'YYYY-MM'), 'trend', f[i],
        'pipeline', coalesce((select sum(l.value * coalesce(l.probability, 0) / 100.0) from public.crm_leads l where l.company_id = p_company and l.stage not in ('won','lost')
                        and l.expected_close >= m0 + make_interval(months => i - 1) and l.expected_close < m0 + make_interval(months => i)), 0)))
      from (select public.forecast_linear(hist, k) f) x, generate_series(1, k) i),
    'pipeline_open', coalesce((select sum(value) from public.crm_leads where company_id = p_company and stage not in ('won','lost')), 0),
    'pipeline_late', coalesce((select sum(value) from public.crm_leads where company_id = p_company and stage not in ('won','lost') and expected_close < m0), 0));
end $$;

-- ---------------- 14. delivery management: a driver per delivery note, status, and proof (receiver name, signature, photo, location) ----------------
alter table public.delivery_notes add column if not exists driver_id uuid references public.employees(id) on delete set null,
  add column if not exists dstatus text not null default 'pending' check (dstatus in ('pending','out','delivered','failed')),
  add column if not exists proof_name text check (proof_name is null or length(proof_name) <= 120),
  add column if not exists proof_sign text check (proof_sign is null or (proof_sign ~ '^data:image/(png|jpeg);base64,' and length(proof_sign) <= 300000)),
  add column if not exists proof_photo text check (proof_photo is null or (proof_photo ~ '^data:image/(png|jpeg|webp);base64,' and length(proof_photo) <= 900000)),
  add column if not exists proof_lat numeric(9,6), add column if not exists proof_lng numeric(9,6),
  add column if not exists delivered_at timestamptz, add column if not exists fail_reason text check (fail_reason is null or length(fail_reason) <= 300);
create index if not exists delivery_notes_driver on public.delivery_notes(driver_id);
create or replace function public.delivery_assign(p_note uuid, p_driver uuid) returns void
language plpgsql security definer set search_path = public as $$
declare n public.delivery_notes;
begin
  select * into n from public.delivery_notes where id = p_note;
  if not found then raise exception 'إذن التسليم غير موجود' using errcode = 'P0002'; end if;
  if not (public.fin_can(n.company_id, 'sales') or public.fin_can(n.company_id, 'stock')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if n.status = 'void' then raise exception 'إذن التسليم ملغى' using errcode = '22023'; end if;
  if p_driver is not null and not exists(select 1 from public.employees where id = p_driver and company_id = n.company_id and (end_date is null or end_date >= current_date)) then raise exception 'الموظف غير موجود' using errcode = 'P0002'; end if;
  update public.delivery_notes set driver_id = p_driver, dstatus = case when dstatus = 'delivered' then dstatus else 'out' end where id = p_note;
end $$;
-- the driver (or sales / stock) records the result at the door
create or replace function public.delivery_proof(p_note uuid, p_ok boolean, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare n public.delivery_notes;
begin
  select * into n from public.delivery_notes where id = p_note for update;
  if not found then raise exception 'إذن التسليم غير موجود' using errcode = 'P0002'; end if;
  if not (public.fin_can(n.company_id, 'sales') or public.fin_can(n.company_id, 'stock') or coalesce(n.driver_id = public.my_employee(n.company_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if n.status = 'void' then raise exception 'إذن التسليم ملغى' using errcode = '22023'; end if;
  if n.dstatus = 'delivered' then raise exception 'سُجّل التسليم من قبل' using errcode = '22023'; end if;
  if p_ok then
    if length(btrim(coalesce(p->>'name', ''))) < 2 then raise exception 'اكتب اسم المستلم' using errcode = '22023'; end if;
    if nullif(p->>'sign', '') is null and nullif(p->>'photo', '') is null then raise exception 'أضف توقيع المستلم أو صورة التسليم' using errcode = '22023'; end if;
    update public.delivery_notes set dstatus = 'delivered', proof_name = left(btrim(p->>'name'), 120), received_by = coalesce(received_by, left(btrim(p->>'name'), 120)),
      proof_sign = nullif(p->>'sign', ''), proof_photo = nullif(p->>'photo', ''), proof_lat = nullif(p->>'lat', '')::numeric, proof_lng = nullif(p->>'lng', '')::numeric, delivered_at = now(), fail_reason = null where id = p_note;
  else
    if length(btrim(coalesce(p->>'reason', ''))) < 3 then raise exception 'اكتب سبب تعذر التسليم' using errcode = '22023'; end if;
    update public.delivery_notes set dstatus = 'failed', fail_reason = left(btrim(p->>'reason'), 300), proof_lat = nullif(p->>'lat', '')::numeric, proof_lng = nullif(p->>'lng', '')::numeric where id = p_note;
  end if;
end $$;
-- a driver's list: only his notes, with what he needs at the door (customer, phone, address, items)
create or replace function public.my_deliveries(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  me := public.my_employee(p_company);
  return coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'no', n.no, 'date', n.date, 'status', n.dstatus, 'customer', p.name, 'phone', p.phone, 'address', p.city, 'fail', n.fail_reason, 'delivered_at', n.delivered_at,
      'lines', coalesce((select jsonb_agg(jsonb_build_object('item', coalesce(i.name, ''), 'qty', l.qty) order by l.id) from public.delivery_note_lines l left join public.items i on i.id = l.item_id where l.note_id = n.id), '[]')) order by n.date desc, n.no desc)
    from public.delivery_notes n join public.parties p on p.id = n.party_id
   where n.company_id = p_company and me is not null and n.driver_id = me and n.status <> 'void' and (n.dstatus <> 'delivered' or n.delivered_at > now() - interval '7 days')), '[]');
end $$;

-- ---------------- grants ----------------
revoke all on function public.cheque_layout_set(uuid, jsonb), public.cheque_printed(uuid, text), public.scenario_create(uuid, int, text, text, numeric), public.scenario_line_set(uuid, text, numeric[]),
  public.scenario_delete(uuid), public.scenario_compare(uuid, int), public.csat_link(uuid, text, uuid, text, uuid), public.csat_summary(uuid, date, date),
  public.sub_plan_save(uuid, uuid, text, uuid, numeric, int, boolean), public.csub_start(uuid, uuid, uuid, numeric, date), public.csub_status(uuid, text, text), public.csub_metrics(uuid),
  public.booking_page_save(uuid, uuid, jsonb), public.booking_status(uuid, text), public.sales_forecast(uuid, int), public.delivery_assign(uuid, uuid), public.delivery_proof(uuid, boolean, jsonb), public.my_deliveries(uuid),
  public.csat_view(text), public.csat_answer(text, int, text), public.booking_view(text, date), public.booking_make(text, date, text, text, text, text, text), public.booking_free(uuid, date) from public, anon;
grant execute on function public.cheque_layout_set(uuid, jsonb), public.cheque_printed(uuid, text), public.scenario_create(uuid, int, text, text, numeric), public.scenario_line_set(uuid, text, numeric[]),
  public.scenario_delete(uuid), public.scenario_compare(uuid, int), public.csat_link(uuid, text, uuid, text, uuid), public.csat_summary(uuid, date, date),
  public.sub_plan_save(uuid, uuid, text, uuid, numeric, int, boolean), public.csub_start(uuid, uuid, uuid, numeric, date), public.csub_status(uuid, text, text), public.csub_metrics(uuid),
  public.booking_page_save(uuid, uuid, jsonb), public.booking_status(uuid, text), public.sales_forecast(uuid, int), public.delivery_assign(uuid, uuid), public.delivery_proof(uuid, boolean, jsonb), public.my_deliveries(uuid) to authenticated;
grant execute on function public.csat_view(text), public.csat_answer(text, int, text), public.booking_view(text, date), public.booking_make(text, date, text, text, text, text, text) to anon, authenticated;
revoke all on function public.booking_free(uuid, date) from authenticated;
revoke all on function public.forecast_linear(numeric[], int) from public, anon;
grant execute on function public.forecast_linear(numeric[], int) to authenticated;
notify pgrst, 'reload schema';
