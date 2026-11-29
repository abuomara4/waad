-- 0172 plans by employees (owner's decision, reviewed with the pricing skill): three published plans and «مؤسسات» by quote.
-- Monthly price includes VAT and a number of employees; each extra employee adds a fixed amount up to the plan's limit;
-- a year paid up front = 10 months. Most companies should land on «ريادة»: management reports by e-mail, the interactive
-- report, forecasts, branches and company groups, the API and webhooks are in «ريادة» and «مؤسسات» only. A trial, a company
-- with no plan and a plan with no tier keep everything (nothing existing breaks).

alter table public.platform_plans add column if not exists tier text check (tier is null or tier in ('asas','numow','riyada','enterprise')),
  add column if not exists included_employees int check (included_employees is null or included_employees between 1 and 100000),
  add column if not exists extra_price numeric(10,2) check (extra_price is null or extra_price >= 0);

-- the published plans (prices include VAT, per month)
insert into public.platform_plans(name, price, period_days, modules, max_employees, tier, included_employees, extra_price, active) values
  ('أساس', 499, 30, array['hr','finance'], 25, 'asas', 10, 12, true),
  ('نمو', 999, 30, array['hr','finance','sales','purch','stock'], 75, 'numow', 25, 10, true),
  ('ريادة', 1499, 30, array['hr','finance','sales','purch','stock','proj'], 300, 'riyada', 75, 8, true),
  ('مؤسسات', 0, 30, array['hr','finance','sales','purch','stock','proj'], null, 'enterprise', null, null, true)
on conflict (name) do update set price = excluded.price, period_days = excluded.period_days, modules = excluded.modules, max_employees = excluded.max_employees,
  tier = excluded.tier, included_employees = excluded.included_employees, extra_price = excluded.extra_price, active = true;

-- pure: the monthly (or yearly = 10 months) price of a plan for a number of employees
create or replace function public.plan_quote(p_price numeric, p_included int, p_extra numeric, p_employees int, p_yearly boolean default false) returns numeric
language sql immutable set search_path = public as $$
  select round((coalesce(p_price, 0) + greatest(0, coalesce(p_employees, 0) - coalesce(p_included, 0)) * coalesce(p_extra, 0)) * case when p_yearly then 10 else 1 end, 2)
$$;

-- «ريادة» features: trial, no plan, a plan without a tier, riyada and enterprise
create or replace function public.premium_on(p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select case when s.status = 'trial' or s.plan_id is null then true else coalesce(pl.tier in ('riyada','enterprise') or pl.tier is null, true) end
                     from public.company_subscriptions s left join public.platform_plans pl on pl.id = s.plan_id where s.company_id = p_company), true)
$$;

-- the company's own plan, for the app (members only)
create or replace function public.my_plan(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.company_subscriptions; pl public.platform_plans; n int;
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into s from public.company_subscriptions where company_id = p_company;
  if s.plan_id is not null then select * into pl from public.platform_plans where id = s.plan_id; end if;
  select count(*) into n from public.employees where company_id = p_company and (end_date is null or end_date >= public.riyadh_today());
  return jsonb_build_object('premium', public.premium_on(p_company), 'tier', pl.tier, 'name', pl.name, 'included', pl.included_employees, 'extra', pl.extra_price,
    'max', coalesce(s.max_employees, pl.max_employees), 'employees', n,
    'monthly', case when pl.id is not null and pl.tier <> 'enterprise' then public.plan_quote(pl.price, pl.included_employees, pl.extra_price, n) end);
end $$;

-- «ريادة»-only things refused at the source, whatever calls them
create or replace function public.premium_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare n jsonb := to_jsonb(new); o jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) else '{}' end; c uuid;
begin
  if tg_table_name = 'companies' then
    if n->>'group_id' is null or n->>'group_id' is not distinct from o->>'group_id' then return new; end if;
    c := (n->>'id')::uuid;
  else
    if tg_table_name = 'report_recipients' and not coalesce((n->>'active')::boolean, false) then return new; end if;
    c := (n->>'company_id')::uuid;
  end if;
  if not public.premium_on(c) then raise exception 'هذه الميزة في باقة «ريادة»' using errcode = '42501'; end if;
  return new;
end $$;
drop trigger if exists premium_guard on public.branches;
create trigger premium_guard before insert on public.branches for each row execute function public.premium_guard();
drop trigger if exists premium_guard on public.api_keys;
create trigger premium_guard before insert on public.api_keys for each row execute function public.premium_guard();
drop trigger if exists premium_guard on public.webhook_endpoints;
create trigger premium_guard before insert on public.webhook_endpoints for each row execute function public.premium_guard();
drop trigger if exists premium_guard on public.report_recipients;
create trigger premium_guard before insert or update on public.report_recipients for each row execute function public.premium_guard();
drop trigger if exists premium_guard on public.companies;
create trigger premium_guard before update of group_id on public.companies for each row execute function public.premium_guard();

-- forecasts: the gates also need «ريادة» (the alert wrappers catch the refusal, so bells and the job just see no alerts)
create or replace function public.pr_g_fin(p uuid) returns boolean language sql stable security definer set search_path = public as $$ select public.premium_on(p) and (public.pr_sys() or coalesce(public.fin_can(p, 'reports'), false)) $$;
create or replace function public.pr_g_hr(p uuid) returns boolean language sql stable security definer set search_path = public as $$ select public.premium_on(p) and (public.pr_sys() or coalesce(public.has_role(p, array['owner','admin','hr']), false)) $$;
create or replace function public.pr_g_sales(p uuid) returns boolean language sql stable security definer set search_path = public as $$ select public.premium_on(p) and (public.pr_sys() or coalesce(public.fin_can(p, 'sales'), false)) $$;
create or replace function public.pr_g_stock(p uuid) returns boolean language sql stable security definer set search_path = public as $$ select public.premium_on(p) and (public.pr_sys() or coalesce(public.fin_can(p, 'stock') or public.fin_can(p, 'purch'), false)) $$;
create or replace function public.pr_g_proj(p uuid) returns boolean language sql stable security definer set search_path = public as $$ select public.premium_on(p) and (public.pr_sys() or coalesce(public.fin_can(p, 'proj') or public.has_role(p, array['owner','admin']), false)) $$;

-- management reports by e-mail and the interactive report: «ريادة» only
create or replace function public.my_report(p_company uuid, p_kind text, p_from date, p_to date, p_branch uuid default null, p_dept uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare secs text[] := public.report_sections(p_company); r jsonb;
begin
  if cardinality(secs) = 0 then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not public.premium_on(p_company) then raise exception 'التقرير التفاعلي في باقة «ريادة»' using errcode = '42501'; end if;
  if public.branch_scope(p_company) is not null then raise exception 'التقرير التفاعلي لمن يرى كل الفروع' using errcode = '42501'; end if;
  if p_branch is not null and not exists(select 1 from public.branches where id = p_branch and company_id = p_company) then raise exception 'فرع غير صحيح' using errcode = '22023'; end if;
  if p_dept is not null and not exists(select 1 from public.departments where id = p_dept and company_id = p_company) then raise exception 'قسم غير صحيح' using errcode = '22023'; end if;
  if p_from > public.riyadh_today() then raise exception 'الفترة لم تبدأ بعد' using errcode = '22023'; end if;
  perform set_config('waad.rb', coalesce(p_branch::text, ''), true);
  perform set_config('waad.rd', coalesce(p_dept::text, ''), true);
  r := public.owner_report(p_company, p_kind, p_from, least(p_to, public.riyadh_today()));
  perform set_config('waad.rb', '', true); perform set_config('waad.rd', '', true); perform set_config('waad.pr_sys', '', true);
  return public.report_pick(r || jsonb_build_object('filters', jsonb_build_object('branch', p_branch, 'dept', p_dept)), secs);
end $$;

create or replace function public.reports_due() returns table(request_id uuid, company_id uuid, name text, email text, kind text, from_date date, to_date date, recipient_id uuid, sections text[])
language sql stable security definer set search_path = public as $$
  with d as (select public.riyadh_today() t, extract(hour from now() at time zone 'Asia/Riyadh')::int h),
  p as (select k.kind, k.a, k.b, k.ok from d, lateral (values
      ('day', d.t - 1, d.t - 1, d.h >= 8),   -- the morning report, from 8:00 Riyadh time
      ('week', (d.t - extract(dow from d.t)::int - 7), (d.t - extract(dow from d.t)::int - 1), extract(dow from d.t) in (0, 1)),
      ('month', (date_trunc('month', d.t) - interval '1 month')::date, (date_trunc('month', d.t) - interval '1 day')::date, extract(day from d.t) between 1 and 3),
      ('quarter', (date_trunc('quarter', d.t) - interval '3 months')::date, (date_trunc('quarter', d.t) - interval '1 day')::date, d.t - date_trunc('quarter', d.t)::date between 1 and 5),
      ('half', (make_date(extract(year from d.t)::int, case when extract(month from d.t) <= 6 then 1 else 7 end, 1) - interval '6 months')::date,
               (make_date(extract(year from d.t)::int, case when extract(month from d.t) <= 6 then 1 else 7 end, 1) - interval '1 day')::date,
               extract(month from d.t) in (1, 7) and extract(day from d.t) between 2 and 6),
      ('year', make_date(extract(year from d.t)::int - 1, 1, 1), make_date(extract(year from d.t)::int - 1, 12, 31), extract(month from d.t) = 1 and extract(day from d.t) between 3 and 7)) k(kind, a, b, ok)),
  live as (select c.id, c.name, c.reports, c.reports_sent,
                  (select u.email::text from public.members mm join auth.users u on u.id = mm.user_id where mm.company_id = c.id and mm.role = 'owner' limit 1) email
             from public.companies c join public.company_subscriptions s on s.company_id = c.id where s.status in ('trial','active') and public.premium_on(c.id))
  select null::uuid, live.id, live.name, live.email, p.kind, p.a, p.b, null::uuid, null::text[] from live, p
   where p.ok and coalesce((live.reports->>p.kind)::boolean, p.kind <> 'day') and live.reports_sent->>p.kind is distinct from p.a::text
  union all
  select null::uuid, live.id, live.name,
         coalesce(nullif(case when u.email ~* '@(staff|admin)\.waad\.app$' then null else u.email::text end, ''), nullif(e.email, '')),
         p.kind, p.a, p.b, r.id, r.sections
    from public.report_recipients r join live on live.id = r.company_id join p on p.ok and p.kind = any(r.kinds)
    join public.members m on m.company_id = r.company_id and m.user_id = r.user_id
    join auth.users u on u.id = r.user_id left join public.employees e on e.id = m.employee_id
   where r.active and cardinality(r.sections) > 0 and public.member_live(m.employee_id, m.role) and r.sent->>p.kind is distinct from p.a::text
  union all
  select r.id, live.id, live.name, live.email, r.kind, r.from_date, r.to_date, null::uuid, null::text[] from public.report_requests r join live on live.id = r.company_id where r.status = 'pending'
  limit 500
$$;
-- the admin site saves a plan's tier, included employees and price per extra employee too (keeps its platform_need line)
create or replace function public.platform_save_plan(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; m text[] := case when jsonb_typeof(p->'modules') = 'array' then array(select jsonb_array_elements_text(p->'modules')) else array['hr','finance','sales','purch','stock','proj'] end;
        tr text := nullif(p->>'tier', '');
begin perform public.platform_need('billing');
  perform public.platform_guard();
  if nullif(trim(p->>'name'), '') is null then raise exception 'اكتب اسم الباقة'; end if;
  if coalesce(cardinality(m), 0) = 0 then raise exception 'اختر قسماً واحداً على الأقل'; end if;
  if tr is not null and tr not in ('asas','numow','riyada','enterprise') then raise exception 'مستوى الباقة غير صحيح'; end if;
  if v is null then
    insert into public.platform_plans(name, price, period_days, modules, max_users, max_employees, active, tier, included_employees, extra_price)
    values (trim(p->>'name'), coalesce((p->>'price')::numeric, 0), coalesce((p->>'period_days')::int, 30), m, nullif(p->>'max_users', '')::int,
            nullif(p->>'max_employees', '')::int, coalesce((p->>'active')::boolean, true), tr, nullif(p->>'included_employees', '')::int, nullif(p->>'extra_price', '')::numeric)
    returning id into v;
  else
    update public.platform_plans set name = trim(p->>'name'), price = coalesce((p->>'price')::numeric, 0), period_days = coalesce((p->>'period_days')::int, 30),
      modules = m, max_users = nullif(p->>'max_users', '')::int, max_employees = nullif(p->>'max_employees', '')::int, active = coalesce((p->>'active')::boolean, true),
      tier = tr, included_employees = nullif(p->>'included_employees', '')::int, extra_price = nullif(p->>'extra_price', '')::numeric where id = v;
  end if;
  return v;
exception when unique_violation then raise exception 'اسم الباقة مستخدم مسبقاً';
end $$;


revoke all on function public.premium_guard() from public, anon, authenticated;
revoke all on function public.premium_on(uuid) from public, anon, authenticated;
revoke all on function public.my_plan(uuid) from public, anon;
grant execute on function public.my_plan(uuid) to authenticated;
revoke all on function public.plan_quote(numeric, int, numeric, int, boolean) from public, anon;
grant execute on function public.plan_quote(numeric, int, numeric, int, boolean) to authenticated;
revoke all on function public.reports_due() from public, anon, authenticated;
grant execute on function public.reports_due() to service_role;
notify pgrst, 'reload schema';
