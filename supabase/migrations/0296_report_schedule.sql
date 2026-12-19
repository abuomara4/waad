-- 0296: report delivery times (owner 2026-12-19: «اليومية تصل 12 ليلا، والأسبوعي 12 ليلا من صباح يوم الأحد … ماعدا التقارير
-- اللي يطلبها هو ترسله وقت ما يبي»). Riyadh time (Asia/Riyadh, UTC+3, no daylight saving).
-- 1. report_periods(at): pure — which report periods have just ended at a moment, on the Riyadh calendar: daily at 00:00 for the
--    day that ended; weekly at 00:00 at the start of Sunday for Sunday–Saturday; monthly at 00:00 on the 1st; quarterly on
--    1 Jan/Apr/Jul/Oct; half-yearly on 1 Jan/Jul; yearly on 1 Jan. The notify job runs every 10 minutes (GitHub cron is UTC:
--    Riyadh 00:00 = 21:00 UTC the day before) and may start late, so the period comes from the Riyadh date of the run, never the
--    UTC date, and each one stays due for a few days (a job that was down catches up) — sent once: reports_sent / the
--    recipient's `sent` hold the start of the last period sent per kind (unchanged from 0170/0171).
--    Before: daily from 08:00, quarterly from the 2nd day, half-yearly from the 2nd, yearly from the 3rd.
-- 2. reports_due reads report_periods(now()); day_report counts the attendance of the day reported (it counted «today», which at
--    midnight is the new day with no one in yet).
-- 3. The team's weekly health check (0292) starts its week on Sunday like the reports (was the ISO Monday).
-- 4. Reports a user schedules himself («تقاريري المخصصة», 0156) keep his frequency and now his hour too: report_defs.send_hour
--    (0–23 Riyadh, default 0 = midnight as before); report_def_due is pure and sends once per period from that hour on (a late
--    job still sends it within a day; never twice in one week/month).

create or replace function public.riyadh_week_start(p_day date) returns date language sql immutable set search_path = public as $$
  select p_day - extract(dow from p_day)::int   -- the Saudi work week starts on Sunday
$$;
revoke all on function public.riyadh_week_start(date) from public, anon, authenticated;

create or replace function public.report_periods(p_at timestamptz default now()) returns table(kind text, from_date date, to_date date, due boolean)
language sql stable set search_path = public as $$
  with d as (select (p_at at time zone 'Asia/Riyadh')::date t),
  b as (select t, public.riyadh_week_start(t) ws, date_trunc('month', t)::date ms, date_trunc('quarter', t)::date qs,
               make_date(extract(year from t)::int, case when extract(month from t) <= 6 then 1 else 7 end, 1) hs,
               make_date(extract(year from t)::int, 1, 1) ys from d)
  select k.* from b, lateral (values
    ('day', b.t - 1, b.t - 1, true),                                                   -- every night at 00:00, the day that ended
    ('week', b.ws - 7, b.ws - 1, b.t - b.ws <= 1),                                     -- Sunday 00:00, Sunday–Saturday before (catch-up: Monday)
    ('month', (b.ms - interval '1 month')::date, b.ms - 1, b.t - b.ms <= 2),          -- the 1st at 00:00 (catch-up: to the 3rd)
    ('quarter', (b.qs - interval '3 months')::date, b.qs - 1, b.t - b.qs <= 4),       -- 1 Jan/Apr/Jul/Oct (catch-up: 4 days)
    ('half', (b.hs - interval '6 months')::date, b.hs - 1, b.t - b.hs <= 4),          -- 1 Jan/Jul
    ('year', (b.ys - interval '1 year')::date, b.ys - 1, b.t - b.ys <= 4)) k(kind, from_date, to_date, due)   -- 1 Jan
$$;
revoke all on function public.report_periods(timestamptz) from public, anon, authenticated;

create or replace function public.reports_due() returns table(request_id uuid, company_id uuid, name text, email text, kind text, from_date date, to_date date, recipient_id uuid, sections text[])
language sql stable security definer set search_path = public as $$
  with p as (select r.kind, r.from_date a, r.to_date b, r.due ok from public.report_periods(now()) r),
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
revoke all on function public.reports_due() from public, anon, authenticated;
grant execute on function public.reports_due() to service_role;
create or replace function public.day_report(p_company uuid, p_day date) returns jsonb
language plpgsql security definer set search_path = public as $$
-- 0296: t = the day reported, for its attendance (the report arrives at 00:00, when «today» has just begun)
declare t date := p_day; co record; r jsonb; h boolean := public.module_on(p_company, 'hr'); al jsonb;
begin
  perform set_config('waad.pr_sys', 'on', true);
  select * into co from public.companies where id = p_company;
  r := jsonb_build_object('kind', 'day', 'day', p_day, 'today', public.riyadh_today(), 'modules', to_jsonb(array(select x from unnest(array['hr','finance','sales','purch','stock','proj']) x where public.module_on(p_company, x))),
    'y', public.period_stats(p_company, p_day, p_day + 1),
    'y_prev', public.period_stats(p_company, p_day - 7, p_day - 6),   -- the same weekday last week
    'pending_by_kind', (select coalesce(jsonb_object_agg(kind, n), '{}') from (select kind, count(*) n from public.requests where company_id = p_company and status = 'pending' group by kind) x),
    'pending', (select count(*) from public.requests where company_id = p_company and status = 'pending'));
  if h and co.att_enabled then
    r := r || jsonb_build_object('att', (select jsonb_build_object(
      'expected', count(*) filter (where not lv),
      'present', count(*) filter (where pin),
      'late', count(*) filter (where lt),
      'on_leave', count(*) filter (where lv),
      'missing', count(*) filter (where not pin and not lv)
    ) from (select e.full_name nm,
                   exists(select 1 from public.attendance a where a.employee_id = e.id and a.day = t) pin,
                   exists(select 1 from public.attendance a where a.employee_id = e.id and a.day = t and a.late_min > 0) lt,
                   exists(select 1 from public.requests q where q.employee_id = e.id and q.status = 'approved' and q.kind in ('leave','remote') and t between q.from_date and q.to_date) lv
              from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= t) and e.hire_date <= t and not e.att_exempt) z));
    r := jsonb_set(r, '{att,missing_names}', coalesce((select jsonb_agg(nm) from (select e.full_name nm from public.employees e
          where e.company_id = p_company and (e.end_date is null or e.end_date >= t) and e.hire_date <= t and not e.att_exempt
            and not exists(select 1 from public.attendance a where a.employee_id = e.id and a.day = t)
            and not exists(select 1 from public.requests q where q.employee_id = e.id and q.status = 'approved' and q.kind in ('leave','remote') and t between q.from_date and q.to_date)
          order by e.full_name limit 10) x), '[]'));
  end if;
  begin
    al := public.pr_alerts_for(p_company, public.module_on(p_company, 'finance'), h, public.module_on(p_company, 'sales'), public.module_on(p_company, 'stock'), public.module_on(p_company, 'proj'));
  exception when others then al := '[]'; end;
  return r || jsonb_build_object('alerts', (select coalesce(jsonb_agg(a), '[]') from (select a from jsonb_array_elements(coalesce(al, '[]')) a
                                   order by case a->>'lvl' when 'bad' then 0 when 'warn' then 1 else 2 end limit 3) x));
end $$;


create or replace function public.health_rows() returns setof jsonb
language sql stable security definer set search_path = public as $$
  with ps as (select * from public.platform_settings where id), td as (select public.riyadh_today() d),
  base as (
    select c.id, c.name, c.created_at::date created, s.status, s.plan, s.modules, public.sub_phase(s) phase, public.sub_live_until(s) lu,
           case when s.status = 'active' then public.sub_yearly(c.id) else false end yearly,
           a.users, a.a7, a.a30, a.last_in,
           array_remove(array[
             case when exists(select 1 from public.requests q where q.company_id = c.id and q.created_at > now() - interval '30 days')
                    or exists(select 1 from public.attendance t where t.company_id = c.id and t.day > (select d from td) - 30)
                    or exists(select 1 from public.payroll_runs r where r.company_id = c.id and r.approved_at > now() - interval '30 days') then 'hr' end,
             case when exists(select 1 from public.journal_entries j where j.company_id = c.id and j.created_at > now() - interval '30 days') then 'finance' end,
             case when exists(select 1 from public.sales_invoices i where i.company_id = c.id and i.created_at > now() - interval '30 days') then 'sales' end,
             case when exists(select 1 from public.purchase_bills b where b.company_id = c.id and b.created_at > now() - interval '30 days') then 'purch' end,
             case when exists(select 1 from public.stock_moves m where m.company_id = c.id and m.created_at > now() - interval '30 days') then 'stock' end,
             case when exists(select 1 from public.projects p where p.company_id = c.id and p.created_at > now() - interval '30 days') then 'proj' end], null) used,
           (select max(r.approved_at)::date from public.payroll_runs r where r.company_id = c.id and r.status in ('approved','paid')) last_payroll,
           (select max(i.created_at)::date from public.sales_invoices i where i.company_id = c.id) last_invoice,
           (select count(*) from public.support_tickets k where k.company_id = c.id and k.status = 'open')::int open_tickets,
           exists(select 1 from public.employees e where e.company_id = c.id) has_emp,
           exists(select 1 from public.employees e where e.company_id = c.id and e.iban is not null) has_iban,
           s.payroll_proven_on is not null or exists(select 1 from public.payroll_runs r where r.company_id = c.id and r.status in ('approved','paid')) has_payroll,
           (select max(t.done_on) from public.platform_touches t where t.company_id = c.id and t.kind = 'review') last_review,
           (select max(t.done_on) from public.platform_touches t where t.company_id = c.id and t.kind = 'onboarding') last_onboarding,
           (select max(t.done_on) from public.platform_touches t where t.company_id = c.id) last_touch,
           (select f.score from public.waad_feedback f where f.company_id = c.id and f.kind = 'pulse' order by f.created_at desc limit 1) last_score,
           (select h.score from public.platform_health_snap h where h.company_id = c.id and h.week < public.riyadh_week_start((select d from td)) order by h.week desc limit 1) prev_score
      from public.companies c join public.company_subscriptions s on s.company_id = c.id
      left join lateral (select max(u.last_sign_in_at) last_in, count(*) filter (where u.last_sign_in_at > now() - interval '7 days') a7,
                                count(*) filter (where u.last_sign_in_at > now() - interval '30 days') a30, count(*) users
                           from public.members m join auth.users u on u.id = m.user_id where m.company_id = c.id) a on true
     where s.status in ('trial','active') and c.sandbox_of is null),
  scored as (
    select b.*, public.health_score(b.users::int, b.a7::int, ((select d from td) - b.last_in::date)::int, cardinality(b.modules),
             cardinality(array(select unnest(b.used) intersect select unnest(b.modules))),
             1 + case when 'sales' = any(b.modules) then 1 else 0 end,
             (case when b.last_payroll > (select d from td) - 45 then 1 else 0 end) + (case when 'sales' = any(b.modules) and b.last_invoice > (select d from td) - 45 then 1 else 0 end),
             b.has_emp and b.has_iban and b.has_payroll, b.open_tickets) score
      from base b)
  select jsonb_build_object('id', x.id, 'name', x.name, 'status', x.status, 'plan', x.plan, 'phase', x.phase, 'ends', x.lu,
           'days', x.lu - (select d from td), 'yearly', x.yearly, 'created', x.created, 'users', x.users, 'active7', x.a7, 'active30', x.a30,
           'last_in', x.last_in::date, 'modules', to_jsonb(x.modules), 'used', to_jsonb(x.used), 'last_payroll', x.last_payroll, 'last_invoice', x.last_invoice,
           'open_tickets', x.open_tickets, 'setup', jsonb_build_object('employees', x.has_emp, 'iban', x.has_iban, 'payroll', x.has_payroll),
           'onboarding_due', not (x.has_emp and x.has_iban and x.has_payroll) and x.created <= (select d from td) - (select onboarding_days from ps) and x.last_onboarding is null,
           'review_due', x.yearly and x.lu - (select d from td) between 0 and (select review_days from ps) and (x.last_review is null or x.last_review < x.lu - (select review_days from ps) - 30),
           'last_review', x.last_review, 'last_touch', x.last_touch, 'last_score', x.last_score,
           'score', x.score, 'prev_score', x.prev_score, 'drop', x.prev_score is not null and x.prev_score - x.score >= 20)
    from scored x
$$;
revoke all on function public.health_rows() from public, anon, authenticated;
-- the team's weekly health check (0292): weeks start on Sunday, like the reports
create or replace function public.health_snapshot() returns jsonb
language plpgsql security definer set search_path = public as $$
declare wk date := public.riyadh_week_start(public.riyadh_today()); n int; dr int;
begin
  create temp table if not exists _hs(company_id uuid, score int, active7 int, prev int) on commit drop;
  insert into _hs select (r->>'id')::uuid, (r->>'score')::int, (r->>'active7')::int, (r->>'prev_score')::int from public.health_rows() r
   where not exists(select 1 from public.platform_health_snap h where h.company_id = (r->>'id')::uuid and h.week = wk);
  insert into public.platform_health_snap(company_id, week, score, active7) select company_id, wk, score, active7 from _hs on conflict do nothing;
  get diagnostics n = row_count;
  select count(*) into dr from _hs where prev is not null and prev - score >= 20;
  drop table if exists _hs;
  return jsonb_build_object('inserted', n, 'dropped', dr);
end $$;
revoke all on function public.health_snapshot() from public, anon, authenticated;

-- ---------- reports a user schedules himself: his frequency and his hour ----------
alter table public.report_defs add column if not exists send_hour smallint not null default 0 check (send_hour between 0 and 23);

-- pure: is a weekly (Sunday) / monthly (1st) report due at p_at, sent from p_hour o'clock Riyadh time, last sent on p_last (a Riyadh
-- date)? Due from that hour for one day (a late job still sends it), once per period.
create or replace function public.report_def_due(p_schedule text, p_hour int, p_last date, p_at timestamptz default now()) returns boolean
language sql stable set search_path = public as $$
  with n as (select (p_at at time zone 'Asia/Riyadh') ts),
  s as (select n.ts, case p_schedule when 'weekly' then public.riyadh_week_start(n.ts::date)
                                     when 'monthly' then date_trunc('month', n.ts)::date end ps from n)
  select coalesce(s.ps is not null
     and s.ts >= s.ps + make_interval(hours => coalesce(p_hour, 0))
     and s.ts < s.ps + make_interval(hours => coalesce(p_hour, 0)) + interval '1 day'
     and (p_last is null or p_last < s.ps), false)
    from s
$$;
revoke all on function public.report_def_due(text, int, date, timestamptz) from public, anon, authenticated;

create or replace function public.report_schedules_due() returns table(id uuid, company text, name text, email text)
language sql stable security definer set search_path = public, auth as $$
  select d.id, c.name, d.name, u.email from public.report_defs d join public.companies c on c.id = d.company_id join auth.users u on u.id = d.created_by
   where d.schedule <> 'none' and u.email !~* '@(staff|admin)\.waad\.app$' and public.report_def_due(d.schedule, d.send_hour, d.last_sent, now())
     and exists(select 1 from public.members m where m.company_id = d.company_id and m.user_id = d.created_by)
$$;
revoke all on function public.report_schedules_due() from public, anon, authenticated;
grant execute on function public.report_schedules_due() to service_role;

notify pgrst, 'reload schema';
