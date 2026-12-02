-- 0183 — Waad's own platform (all-in-one roadmap, batch 6).
--  1. Trial guidance e-mails: on day 3, 7 and 10 of a trial the notify job e-mails the owner one useful next step, picked from what
--     the company has not done yet (no employees → add them; no staff signed in → send the company code; no payroll → prepare one…).
--     Only yes/no flags leave the database for this, never names or figures; each step is sent once (company_subscriptions.nurture).
--  2. «نشاط المنشآت» in the admin site: per company only counts and dates (last sign-in, active users in 7 / 30 days, employees,
--     records created in 30 days, days left) and a churn-risk mark — never the company's records themselves (owner's rule: the
--     platform sees subscription metadata, not company data).
alter table public.company_subscriptions add column if not exists nurture jsonb not null default '{}';

create or replace function public.trial_nurture_due() returns table(company_id uuid, name text, email text, step text, has_emps boolean, staff_in boolean, has_payroll boolean, has_sales boolean, ends date, code text)
language sql stable security definer set search_path = public as $$
  with t as (
    select s.company_id, c.name, c.code, s.trial_ends, s.nurture, (public.riyadh_today() - (s.welcomed_at at time zone 'Asia/Riyadh')::date) as age
      from public.company_subscriptions s join public.companies c on c.id = s.company_id
     where s.status = 'trial' and s.welcomed_at is not null and (s.trial_ends is null or s.trial_ends > public.riyadh_today()))
  select t.company_id, t.name,
    (select u.email::text from public.members m join auth.users u on u.id = m.user_id where m.company_id = t.company_id and m.role = 'owner' limit 1),
    st.step,
    exists(select 1 from public.employees e where e.company_id = t.company_id),
    exists(select 1 from public.members m join auth.users u on u.id = m.user_id where m.company_id = t.company_id and m.role = 'employee' and u.last_sign_in_at is not null),
    exists(select 1 from public.payroll_runs r where r.company_id = t.company_id),
    exists(select 1 from public.sales_invoices i where i.company_id = t.company_id),
    t.trial_ends, t.code
  from t cross join lateral (select x.step from (values ('d3', 3), ('d7', 7), ('d10', 10)) x(step, day)
                              where t.age >= x.day and not (t.nurture ? x.step) order by x.day desc limit 1) st
  limit 50
$$;
create or replace function public.trial_nurture_mark(p_company uuid, p_step text) returns void language sql security definer set search_path = public as $$
  -- the step and every earlier one count as sent (a company that joined late gets only the latest tip)
  update public.company_subscriptions set nurture = nurture || (select jsonb_object_agg(s, now()) from unnest(array['d3','d7','d10']) s
    where array_position(array['d3','d7','d10'], s) <= array_position(array['d3','d7','d10'], p_step)) where company_id = p_company
$$;
revoke all on function public.trial_nurture_due(), public.trial_nurture_mark(uuid, text) from public, anon, authenticated;

create or replace function public.platform_activity() returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_guard();
  return coalesce((select jsonb_agg(x order by x->>'risk' desc, x->>'last_in' nulls first) from (
    select jsonb_build_object('id', c.id, 'name', c.name, 'status', s.status, 'ends', case when s.status = 'trial' then s.trial_ends else s.sub_ends end,
      'created', c.created_at::date, 'last_in', a.last_in::date, 'active7', a.a7, 'active30', a.a30, 'users', a.users,
      'employees', (select count(*) from public.employees e where e.company_id = c.id and (e.end_date is null or e.end_date >= public.riyadh_today())),
      'records30', (select count(*) from public.requests r where r.company_id = c.id and r.created_at > now() - interval '30 days')
                 + (select count(*) from public.sales_invoices i where i.company_id = c.id and i.created_at > now() - interval '30 days')
                 + (select count(*) from public.purchase_bills b where b.company_id = c.id and b.created_at > now() - interval '30 days')
                 + (select count(*) from public.journal_entries j where j.company_id = c.id and j.created_at > now() - interval '30 days')
                 + (select count(*) from public.attendance t where t.company_id = c.id and t.day > public.riyadh_today() - 30),
      -- churn risk 0–3: nobody signed in for 14 days, fewer than 2 active users in 30 days, ends within 7 days
      'risk', (case when a.last_in is null or a.last_in < now() - interval '14 days' then 1 else 0 end)
            + (case when coalesce(a.a30, 0) < 2 then 1 else 0 end)
            + (case when (case when s.status = 'trial' then s.trial_ends else s.sub_ends end) between public.riyadh_today() and public.riyadh_today() + 7 then 1 else 0 end)) x
    from public.companies c join public.company_subscriptions s on s.company_id = c.id
    left join lateral (select max(u.last_sign_in_at) last_in, count(*) filter (where u.last_sign_in_at > now() - interval '7 days') a7,
                              count(*) filter (where u.last_sign_in_at > now() - interval '30 days') a30, count(*) users
                         from public.members m join auth.users u on u.id = m.user_id where m.company_id = c.id) a on true
    where s.status in ('trial','active','pending')) q), '[]');
end $$;
revoke all on function public.platform_activity() from public, anon;
grant execute on function public.platform_activity() to authenticated;
notify pgrst, 'reload schema';
