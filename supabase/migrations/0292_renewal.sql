-- 0292 — Renewal (founder review 2026-12-19, section 1): what makes a subscriber renew for a second year.
--  R1  early reminders before a yearly subscription ends (60, 30, 14, 7 and 1 days by default): the bell for the owner and admins,
--      and the notify job's e-mail (renew_notices_due / renew_notice_sent); the old 3-day reminder stays for trials and monthly plans.
--  R2  a soft landing when a trial or a subscription ends: a grace period (14 days by default) with full access, then READ-ONLY:
--      everything can still be viewed, exported and printed, and employees still see their payslips and documents. Nothing is
--      hidden or deleted; only a platform admin locks a company completely (status 'suspended'). In read-only module_on stays open
--      (every read works, through RLS and through any function, whatever its volatility) and 0294's write guard refuses every
--      change a member of the company makes. The owner may switch the period's end to «closed» (the earlier behaviour) in the admin site.
--  R3  «حصاد السنة»: the year in numbers from the company's own data (year_review), with an hours-saved ESTIMATE whose minutes per
--      item the owner can change (value_hours); offered in the bell and by e-mail 45 days before a yearly renewal, and on demand.
--  R4  customer health score and the renewals list in the admin site (platform_health): counts, dates and yes/no only — never a
--      company record — plus a weekly snapshot so the team sees a drop in use (health_snapshot).
--  R6  the subscriber's own opinion of Waad (waad_feedback): a short score every 90 days for the owner and admins, and «why didn't
--      you renew?» after the end; read by the Waad team in the admin site.
--  R7  the annual review call and R9 the onboarding follow-up: the admin site shows who is due, the team records each call
--      (platform_touches). R10 customer suggestions to Waad with one vote per company (waad_ideas, waad_idea_votes).
-- Every period and weight here is a platform setting marked «للتحقق» in the admin site: a business choice of the owner, not a rule.
-- No row is ever deleted by these functions; tables are reached only through the functions below (RLS on, no grants).

/* ---------- platform settings ---------- */
alter table public.platform_settings
  add column if not exists renew_days int[] not null default '{60,30,14,7,1}'
    check (cardinality(renew_days) between 1 and 8 and 0 < all(renew_days) and 365 >= all(renew_days)),
  add column if not exists grace_days int not null default 14 check (grace_days between 0 and 60),
  add column if not exists after_grace text not null default 'readonly' check (after_grace in ('readonly','closed')),
  add column if not exists value_report_days int not null default 45 check (value_report_days between 0 and 120),
  add column if not exists feedback_days int not null default 90 check (feedback_days between 30 and 365),
  add column if not exists onboarding_days int not null default 14 check (onboarding_days between 3 and 60),
  add column if not exists review_days int not null default 60 check (review_days between 14 and 120),
  -- minutes saved per item, an estimate shown as one (the owner of each company can change his own)
  add column if not exists value_factors jsonb not null default
    '{"payslips":6,"wps_files":30,"requests":8,"attendance":0.5,"invoices":4,"einvoices":2,"bills":4,"journals":5}'::jsonb;

-- a training copy (0293) is never billed, reminded or scored on its own: the column is added here so R1 / R4 can leave it out
alter table public.companies add column if not exists sandbox_of uuid references public.companies(id) on delete set null;

/* ---------- R2: the phase of a company's access ---------- */
-- the last fully live day: the subscription's end, or the trial's (with the «pay after the first payroll» extension, 0212/0213)
create or replace function public.sub_live_until(s public.company_subscriptions) returns date
language sql stable set search_path = public as $$
  select case s.status when 'active' then s.sub_ends when 'trial' then public.trial_live_until(s.trial_ends, s.payroll_proven_on) end
$$;
-- live | grace | readonly | closed | pending | locked  (locked = suspended by a platform admin, the only full lock)
create or replace function public.sub_phase(s public.company_subscriptions) returns text
language sql stable set search_path = public as $$
  select case when s.status = 'pending' then 'pending' when s.status not in ('trial','active') then 'locked'
              when public.sub_live_until(s) is null or public.sub_live_until(s) >= public.riyadh_today() then 'live'
              when public.riyadh_today() <= public.sub_live_until(s) + coalesce(ps.grace_days, 14) then 'grace'
              when coalesce(ps.after_grace, 'readonly') = 'closed' then 'closed'
              else 'readonly' end
    from (select 1) one left join public.platform_settings ps on ps.id
$$;
revoke all on function public.sub_live_until(public.company_subscriptions), public.sub_phase(public.company_subscriptions) from public, anon, authenticated;

-- the gate every module check uses (0050 → 0212): open while live, in grace and read-only (writes are stopped by 0294's ro_guard)
create or replace function public.module_on(p_company uuid, p_module text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select p_module = any(s.modules) and public.sub_phase(s) in ('live','grace','readonly')
     from public.company_subscriptions s where s.company_id = p_company), true)
$$;

/* ---------- R1: a yearly subscription ---------- */
-- yearly = the latest payment covers 180 days or more; a subscription the team set without a payment row counts as yearly
create or replace function public.sub_yearly(p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select coalesce(p.days, s.sub_ends - p.paid_on) >= 180
                     from public.platform_payments p join public.company_subscriptions s on s.company_id = p.company_id
                    where p.company_id = p_company order by p.paid_on desc, p.created_at desc limit 1), true)
$$;
-- the reminder stage reached: the smallest reminder day not below the days left (null when none applies)
create or replace function public.renew_stage(p_days int, p_stages int[]) returns int
language sql immutable set search_path = public as $$
  select case when p_days is null or p_days < 0 then null else (select min(x) from unnest(p_stages) x where x >= p_days) end
$$;
revoke all on function public.sub_yearly(uuid) from public, anon, authenticated;
revoke all on function public.renew_stage(int, int[]) from public, anon;

/* ---------- R3: the year in numbers ---------- */
create table if not exists public.company_renewal (
  company_id uuid primary key references public.companies(id) on delete cascade,
  value_factors jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
alter table public.company_renewal enable row level security;
revoke all on public.company_renewal from anon, authenticated;

-- counts only, from the company's own records in [p_from, p_to]
create or replace function public.year_review_core(p_company uuid, p_from date, p_to date) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('from', p_from, 'to', p_to, 'plan', s.plan, 'modules', to_jsonb(s.modules),
    'employees', (select count(*) from public.employees e where e.company_id = p_company and e.hire_date <= p_to and (e.end_date is null or e.end_date >= p_to)),
    'joined', (select count(*) from public.employees e where e.company_id = p_company and e.hire_date between p_from and p_to),
    'payroll_runs', (select count(*) from public.payroll_runs r where r.company_id = p_company and r.status in ('approved','paid') and r.approved_at::date between p_from and p_to),
    'payslips', (select count(*) from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id
                  where r.company_id = p_company and r.status in ('approved','paid') and r.approved_at::date between p_from and p_to),
    'wps_files', (select count(*) from public.access_log a where a.company_id = p_company and a.kind = 'bank_file' and a.at::date between p_from and p_to),
    'leaves', (select count(*) from public.requests q where q.company_id = p_company and q.kind = 'leave' and q.status = 'approved' and q.decided_at::date between p_from and p_to),
    'requests', (select count(*) from public.requests q where q.company_id = p_company and q.status in ('approved','rejected') and q.decided_at::date between p_from and p_to),
    'attendance', (select count(*) from public.attendance a where a.company_id = p_company and a.day between p_from and p_to),
    'self_users', (select count(*) from public.members m join auth.users u on u.id = m.user_id
                    where m.company_id = p_company and m.role = 'employee' and u.last_sign_in_at::date between p_from and p_to),
    'invoices', (select count(*) from public.sales_invoices i where i.company_id = p_company and i.status = 'posted' and i.created_at::date between p_from and p_to),
    'einvoices', (select count(*) from public.zatca_docs z where z.company_id = p_company and z.status in ('reported','cleared','warning') and z.created_at::date between p_from and p_to),
    'bills', (select count(*) from public.purchase_bills b where b.company_id = p_company and b.status = 'posted' and b.created_at::date between p_from and p_to),
    'journals', (select count(*) from public.journal_entries j where j.company_id = p_company and j.created_at::date between p_from and p_to),
    'docs_tracked', (select count(*) from public.employee_documents d join public.employees e on e.id = d.employee_id
                      where e.company_id = p_company and d.expiry_date between p_from and p_to + 90))
  from public.company_subscriptions s where s.company_id = p_company
$$;
-- the estimate: Σ count × minutes per item ÷ 60, one decimal (only keys that have a factor count)
create or replace function public.value_hours(p_counts jsonb, p_factors jsonb) returns numeric
language sql immutable set search_path = public as $$
  select round(coalesce(sum(case when jsonb_typeof(p_counts->k) = 'number' and jsonb_typeof(p_factors->k) = 'number'
                                 then (p_counts->>k)::numeric * (p_factors->>k)::numeric end), 0) / 60, 1)
    from jsonb_object_keys(coalesce(p_factors, '{}'::jsonb)) k
$$;
create or replace function public.renewal_factors(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce((select value_factors from public.platform_settings where id), '{}'::jsonb)
      || coalesce((select value_factors from public.company_renewal where company_id = p_company), '{}'::jsonb)
$$;
revoke all on function public.year_review_core(uuid, date, date), public.renewal_factors(uuid) from public, anon, authenticated;
revoke all on function public.value_hours(jsonb, jsonb) from public, anon;

-- the owner's (and admins') page: the numbers, the estimate and its method
create or replace function public.year_review(p_company uuid, p_from date default null, p_to date default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare t date := coalesce(p_to, public.riyadh_today()); f date; c jsonb; fx jsonb;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  f := coalesce(p_from, t - 365);
  if f > t or t - f > 1100 then raise exception 'invalid period' using errcode = '22023'; end if;
  c := public.year_review_core(p_company, f, t); fx := public.renewal_factors(p_company);
  return c || jsonb_build_object('factors', fx, 'hours', public.value_hours(c, fx), 'company', (select name from public.companies where id = p_company),
    'since', (select created_at::date from public.companies where id = p_company));
end $$;
-- the owner changes the minutes per item (0–240 each, known keys only); null resets to Waad's defaults
create or replace function public.renewal_factors_set(p_company uuid, p_factors jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare k text; v jsonb := '{}'::jsonb; d jsonb := (select value_factors from public.platform_settings where id);
begin
  if not coalesce(public.has_role(p_company, array['owner']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  for k in select jsonb_object_keys(coalesce(p_factors, '{}'::jsonb)) loop
    if not d ? k or jsonb_typeof(p_factors->k) <> 'number' or (p_factors->>k)::numeric not between 0 and 240 then raise exception 'invalid factor %', k using errcode = '22023'; end if;
    v := v || jsonb_build_object(k, (p_factors->>k)::numeric);
  end loop;
  insert into public.company_renewal(company_id, value_factors) values (p_company, v)
  on conflict (company_id) do update set value_factors = excluded.value_factors, updated_at = now() where company_renewal.company_id = excluded.company_id;
  return public.renewal_factors(p_company);
end $$;
revoke all on function public.year_review(uuid, date, date), public.renewal_factors_set(uuid, jsonb) from public, anon;
grant execute on function public.year_review(uuid, date, date), public.renewal_factors_set(uuid, jsonb) to authenticated;

/* ---------- R6: the subscriber's own opinion of Waad ---------- */
create table if not exists public.waad_feedback (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid references auth.users(id) on delete set null,
  role text,
  kind text not null check (kind in ('pulse','churn','skip')),
  score int check (score between 0 and 10),
  reasons text[] not null default '{}' check (reasons <@ array['price','not_used','missing','hard','support','moved','closed','other']),
  comment text check (length(comment) <= 1000),
  ends date,                                   -- the end date a «why not renew» answer is about
  created_at timestamptz not null default now(),
  check (kind <> 'pulse' or score is not null)
);
create index if not exists waad_feedback_co on public.waad_feedback(company_id, created_at desc);
alter table public.waad_feedback enable row level security;
revoke all on public.waad_feedback from anon, authenticated;

/* ---------- R10: suggestions to Waad ---------- */
create table if not exists public.waad_ideas (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid references auth.users(id) on delete set null,
  title text not null check (length(btrim(title)) between 5 and 120),
  body text check (length(body) <= 2000),
  status text not null default 'new' check (status in ('new','planned','doing','done','declined')),
  shown boolean not null default false,        -- the team put it on the board every subscriber sees (its own wording, no company details)
  public_title text check (length(public_title) <= 120),
  reply text check (length(reply) <= 1000),
  done_at timestamptz, done_mailed_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists waad_ideas_co on public.waad_ideas(company_id, created_at desc);
create table if not exists public.waad_idea_votes (
  idea_id uuid not null references public.waad_ideas(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  on_ boolean not null default true,           -- a vote taken back is switched off, never deleted
  at timestamptz not null default now(),
  primary key (idea_id, company_id)
);
create index if not exists waad_idea_votes_co on public.waad_idea_votes(company_id);
alter table public.waad_ideas enable row level security;
alter table public.waad_idea_votes enable row level security;
revoke all on public.waad_ideas, public.waad_idea_votes from anon, authenticated;

/* ---------- R7 / R9: the Waad team's calls ---------- */
create table if not exists public.platform_touches (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('review','onboarding','renewal','other')),
  note text check (length(note) <= 2000),
  next_step text check (length(next_step) <= 300),
  next_on date,
  done_on date not null default ((now() at time zone 'Asia/Riyadh')::date),
  by_user uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists platform_touches_co on public.platform_touches(company_id, done_on desc);
alter table public.platform_touches enable row level security;
revoke all on public.platform_touches from anon, authenticated;

/* ---------- R1/R2/R6/R10: what the signed-in member's app needs ---------- */
-- every member: the phase (the menus stay, writes stop when read-only); the owner and admins: reminders and prompts
create or replace function public.my_renewal(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.company_subscriptions; ps public.platform_settings; lu date; d int; r jsonb; me uuid := (select auth.uid()); yr boolean;
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into s from public.company_subscriptions where company_id = p_company;
  select * into ps from public.platform_settings where id;
  if s.company_id is null then return jsonb_build_object('phase', 'live'); end if;
  lu := public.sub_live_until(s);
  r := jsonb_build_object('phase', public.sub_phase(s), 'live_until', lu, 'grace_until', lu + coalesce(ps.grace_days, 14),
                          'after_grace', coalesce(ps.after_grace, 'readonly'), 'grace_days', coalesce(ps.grace_days, 14));
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then return r; end if;
  d := lu - public.riyadh_today(); yr := s.status = 'active' and public.sub_yearly(p_company);
  return r || jsonb_build_object('status', s.status, 'days', d, 'yearly', yr,
    'stage', case when yr then public.renew_stage(d, ps.renew_days) end, 'renew_days', to_jsonb(ps.renew_days),
    'value_due', yr and d between 0 and coalesce(ps.value_report_days, 45),
    'feedback_due', public.sub_phase(s) = 'live' and (select created_at from public.companies where id = p_company) < now() - interval '30 days'
       and not exists(select 1 from public.waad_feedback f where f.company_id = p_company and f.user_id = me
                       and ((f.kind = 'pulse' and f.created_at > now() - make_interval(days => coalesce(ps.feedback_days, 90)))
                         or (f.kind = 'skip' and f.created_at > now() - interval '14 days'))),
    'churn_ask', public.sub_phase(s) in ('grace','readonly','closed')
       and not exists(select 1 from public.waad_feedback f where f.company_id = p_company and f.kind = 'churn' and f.ends is not distinct from lu)
       and not exists(select 1 from public.waad_feedback f where f.company_id = p_company and f.user_id = me and f.kind = 'skip' and f.created_at > now() - interval '3 days'),
    'ideas_done', (select count(*) from public.waad_ideas i where i.company_id = p_company and i.status = 'done' and i.done_at > now() - interval '30 days'));
end $$;
revoke all on function public.my_renewal(uuid) from public, anon;
grant execute on function public.my_renewal(uuid) to authenticated;

create or replace function public.waad_feedback_send(p_company uuid, p_kind text, p_score int default null, p_reasons text[] default '{}', p_comment text default null) returns void
language plpgsql security definer set search_path = public as $$
declare s public.company_subscriptions;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_kind not in ('pulse','churn','skip') then raise exception 'invalid kind' using errcode = '22023'; end if;
  if (select count(*) from public.waad_feedback where company_id = p_company and user_id = (select auth.uid()) and created_at > now() - interval '1 day') >= 5 then
    raise exception 'rate limit' using errcode = '22023'; end if;
  select * into s from public.company_subscriptions where company_id = p_company;
  insert into public.waad_feedback(company_id, user_id, role, kind, score, reasons, comment, ends)
  values (p_company, (select auth.uid()), (select m.role from public.members m where m.company_id = p_company and m.user_id = (select auth.uid()) limit 1),
          p_kind, case when p_kind = 'skip' then null else p_score end, coalesce(p_reasons, '{}'), nullif(btrim(coalesce(p_comment, '')), ''),
          case when p_kind = 'churn' then public.sub_live_until(s) end);
end $$;
revoke all on function public.waad_feedback_send(uuid, text, int, text[], text) from public, anon;
grant execute on function public.waad_feedback_send(uuid, text, int, text[], text) to authenticated;

-- the board: ideas the team published, and the company's own (with its full text and the team's reply)
create or replace function public.waad_ideas_list(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr','finance']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(x order by (x->>'votes')::int desc, x->>'created_at' desc) from (
    select jsonb_build_object('id', i.id, 'mine', i.company_id = p_company, 'status', i.status, 'reply', i.reply, 'done_at', i.done_at, 'created_at', i.created_at,
      'title', case when i.company_id = p_company then i.title else coalesce(i.public_title, i.title) end,
      'body', case when i.company_id = p_company then i.body end, 'shown', i.shown,
      'votes', (select count(*) from public.waad_idea_votes v where v.idea_id = i.id and v.on_),
      'voted', exists(select 1 from public.waad_idea_votes v where v.idea_id = i.id and v.company_id = p_company and v.on_)) x
    from public.waad_ideas i where i.shown or i.company_id = p_company) q), '[]'::jsonb);
end $$;
create or replace function public.waad_idea_add(p_company uuid, p_title text, p_body text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare i uuid;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr','finance']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if (select count(*) from public.waad_ideas where company_id = p_company and created_at > now() - interval '1 day') >= 10 then raise exception 'rate limit' using errcode = '22023'; end if;
  insert into public.waad_ideas(company_id, user_id, title, body) values (p_company, (select auth.uid()), btrim(p_title), nullif(btrim(coalesce(p_body, '')), '')) returning id into i;
  insert into public.waad_idea_votes(idea_id, company_id) values (i, p_company);
  return i;
end $$;
create or replace function public.waad_idea_vote(p_company uuid, p_idea uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr','finance']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.waad_ideas where id = p_idea and (shown or company_id = p_company)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.waad_idea_votes(idea_id, company_id, on_) values (p_idea, p_company, coalesce(p_on, true))
  on conflict (idea_id, company_id) do update set on_ = excluded.on_, at = now() where waad_idea_votes.on_ is distinct from excluded.on_;
end $$;
revoke all on function public.waad_ideas_list(uuid), public.waad_idea_add(uuid, text, text), public.waad_idea_vote(uuid, uuid, boolean) from public, anon;
grant execute on function public.waad_ideas_list(uuid), public.waad_idea_add(uuid, text, text), public.waad_idea_vote(uuid, uuid, boolean) to authenticated;

/* ---------- R4: the health score (pure) ---------- */
-- 0–100: activity 40 (weekly active share 25: half the users weekly = full; last sign-in 15), adoption 30 (plan modules used in
-- 30 days), monthly habits 20 (a payroll, and an invoice when sales is in the plan, within 45 days), start & support 10
-- (basic setup done 5; no open ticket 5, one 3). Weights are the team's working choice, shown in the admin site («للتحقق»).
create or replace function public.health_score(p_users int, p_active7 int, p_days_since_in int, p_mods_plan int, p_mods_used int,
                                               p_habits_expected int, p_habits_done int, p_onboarded boolean, p_open_tickets int) returns int
language sql immutable set search_path = public as $$
  select least(100, greatest(0, round(
      (case when coalesce(p_users, 0) > 0 then 25 * least(1, 2.0 * coalesce(p_active7, 0) / p_users) else 0 end)
    + (case when p_days_since_in is null then 0 when p_days_since_in <= 7 then 15 when p_days_since_in <= 14 then 8 when p_days_since_in <= 30 then 3 else 0 end)
    + (case when coalesce(p_mods_plan, 0) > 0 then 30 * least(1, 1.0 * coalesce(p_mods_used, 0) / p_mods_plan) else 0 end)
    + (case when coalesce(p_habits_expected, 0) > 0 then 20 * least(1, 1.0 * coalesce(p_habits_done, 0) / p_habits_expected) else 0 end)
    + (case when p_onboarded then 5 else 0 end)
    + (case when coalesce(p_open_tickets, 0) = 0 then 5 when p_open_tickets = 1 then 3 else 0 end))))::int
$$;
revoke all on function public.health_score(int, int, int, int, int, int, int, boolean, int) from public, anon;

create table if not exists public.platform_health_snap (
  company_id uuid not null references public.companies(id) on delete cascade,
  week date not null,
  score int not null check (score between 0 and 100),
  active7 int not null default 0,
  primary key (company_id, week)
);
alter table public.platform_health_snap enable row level security;
revoke all on public.platform_health_snap from anon, authenticated;

-- one row per company the team follows: counts, dates and yes/no only (never a company record)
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
           (select h.score from public.platform_health_snap h where h.company_id = c.id and h.week < date_trunc('week', (select d from td))::date order by h.week desc limit 1) prev_score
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

create or replace function public.platform_health() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_guard();
  return coalesce((select jsonb_agg(r order by (r->>'score')::int, r->>'name') from public.health_rows() r), '[]'::jsonb);
end $$;
revoke all on function public.platform_health() from public, anon;
grant execute on function public.platform_health() to authenticated;

-- the notify job, every run: this week's snapshot once per company; how many fell by 20 points or more since the last one
create or replace function public.health_snapshot() returns jsonb
language plpgsql security definer set search_path = public as $$
declare wk date := date_trunc('week', public.riyadh_today())::date; n int; dr int;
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

/* ---------- R7 / R9: the team records a call ---------- */
create or replace function public.platform_touch_add(p_company uuid, p_kind text, p_note text default null, p_next text default null, p_next_on date default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare i uuid;
begin
  perform public.platform_need('subs');
  if not exists(select 1 from public.companies where id = p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.platform_touches(company_id, kind, note, next_step, next_on) values (p_company, p_kind, nullif(btrim(coalesce(p_note, '')), ''), nullif(btrim(coalesce(p_next, '')), ''), p_next_on)
  returning id into i;
  return i;
end $$;
create or replace function public.platform_touches_of(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_guard();
  return coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'kind', t.kind, 'note', t.note, 'next_step', t.next_step, 'next_on', t.next_on, 'done_on', t.done_on,
           'by', coalesce(a.username, '—')) order by t.done_on desc, t.created_at desc)
    from public.platform_touches t left join public.platform_admins a on a.user_id = t.by_user where t.company_id = p_company), '[]'::jsonb);
end $$;
revoke all on function public.platform_touch_add(uuid, text, text, text, date), public.platform_touches_of(uuid) from public, anon;
grant execute on function public.platform_touch_add(uuid, text, text, text, date), public.platform_touches_of(uuid) to authenticated;

/* ---------- R6 / R10 in the admin site ---------- */
create or replace function public.platform_feedback() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_guard();
  return coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'company_id', f.company_id, 'company', c.name, 'role', f.role, 'kind', f.kind, 'score', f.score,
           'reasons', to_jsonb(f.reasons), 'comment', f.comment, 'ends', f.ends, 'at', f.created_at) order by f.created_at desc)
    from public.waad_feedback f join public.companies c on c.id = f.company_id where f.kind <> 'skip' and f.created_at > now() - interval '400 days'), '[]'::jsonb);
end $$;
create or replace function public.platform_ideas() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_guard();
  return coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'company_id', i.company_id, 'company', c.name, 'title', i.title, 'body', i.body, 'status', i.status,
           'shown', i.shown, 'public_title', i.public_title, 'reply', i.reply, 'done_at', i.done_at, 'created_at', i.created_at,
           'votes', (select count(*) from public.waad_idea_votes v where v.idea_id = i.id and v.on_)) order by i.created_at desc)
    from public.waad_ideas i join public.companies c on c.id = i.company_id), '[]'::jsonb);
end $$;
create or replace function public.platform_idea_set(p_id uuid, p_status text, p_shown boolean, p_public_title text default null, p_reply text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.platform_need('support');
  update public.waad_ideas set status = p_status, shown = coalesce(p_shown, false), public_title = nullif(btrim(coalesce(p_public_title, '')), ''),
         reply = nullif(btrim(coalesce(p_reply, '')), ''), updated_at = now(),
         done_at = case when p_status = 'done' then coalesce(done_at, now()) end
   where id = p_id;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
end $$;
revoke all on function public.platform_feedback(), public.platform_ideas(), public.platform_idea_set(uuid, text, boolean, text, text) from public, anon;
grant execute on function public.platform_feedback(), public.platform_ideas(), public.platform_idea_set(uuid, text, boolean, text, text) to authenticated;

/* ---------- the renewal settings in the admin site ---------- */
create or replace function public.platform_renewal_settings() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_guard();
  return (select jsonb_build_object('renew_days', to_jsonb(renew_days), 'grace_days', grace_days, 'after_grace', after_grace, 'value_report_days', value_report_days,
    'feedback_days', feedback_days, 'onboarding_days', onboarding_days, 'review_days', review_days, 'value_factors', value_factors) from public.platform_settings where id);
end $$;
create or replace function public.platform_renewal_settings_set(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare d jsonb := (select value_factors from public.platform_settings where id); k text;
begin
  perform public.platform_need('settings');
  if p ? 'value_factors' then
    for k in select jsonb_object_keys(p->'value_factors') loop
      if not d ? k or jsonb_typeof(p->'value_factors'->k) <> 'number' or (p->'value_factors'->>k)::numeric not between 0 and 240 then raise exception 'invalid factor %', k using errcode = '22023'; end if;
    end loop;
  end if;
  update public.platform_settings set
    renew_days = case when p ? 'renew_days' then array(select distinct x::int from jsonb_array_elements_text(p->'renew_days') x order by 1 desc) else renew_days end,
    grace_days = coalesce((p->>'grace_days')::int, grace_days), after_grace = coalesce(p->>'after_grace', after_grace),
    value_report_days = coalesce((p->>'value_report_days')::int, value_report_days), feedback_days = coalesce((p->>'feedback_days')::int, feedback_days),
    onboarding_days = coalesce((p->>'onboarding_days')::int, onboarding_days), review_days = coalesce((p->>'review_days')::int, review_days),
    value_factors = case when p ? 'value_factors' then d || (p->'value_factors') else value_factors end, updated_at = now()
   where id;
  return public.platform_renewal_settings();
end $$;
revoke all on function public.platform_renewal_settings(), public.platform_renewal_settings_set(jsonb) from public, anon;
grant execute on function public.platform_renewal_settings(), public.platform_renewal_settings_set(jsonb) to authenticated;

/* ---------- the notify job (service only) ---------- */
create table if not exists public.renewal_notices (
  company_id uuid not null references public.companies(id) on delete cascade,
  ends date not null,
  kind text not null check (kind in ('renew','value','grace','readonly')),
  stage int not null,
  sent_at timestamptz not null default now(),
  primary key (company_id, ends, kind, stage)
);
alter table public.renewal_notices enable row level security;
revoke all on public.renewal_notices from anon, authenticated;
-- e-mails due now: renew (R1 stages, yearly), value (R3, yearly, value_report_days before), grace / readonly (R2, trials too)
create or replace function public.renew_notices_due() returns jsonb
language sql stable security definer set search_path = public as $$
  with ps as (select * from public.platform_settings where id),
  x as (select c.id, c.name, s.status, public.sub_live_until(s) lu, public.sub_phase(s) ph,
               (select u.email from public.members m join auth.users u on u.id = m.user_id where m.company_id = c.id and m.role = 'owner' limit 1) email,
               s.status = 'active' and public.sub_yearly(c.id) yearly
          from public.companies c join public.company_subscriptions s on s.company_id = c.id where s.status in ('trial','active') and c.sandbox_of is null),
  due as (
    select x.*, 'renew' kind, public.renew_stage(x.lu - public.riyadh_today(), (select renew_days from ps)) stage from x where x.yearly and x.ph = 'live' and x.lu is not null
    union all select x.*, 'value', (select value_report_days from ps) from x where x.yearly and x.ph = 'live' and x.lu - public.riyadh_today() between 0 and (select value_report_days from ps)
    union all select x.*, 'grace', 0 from x where x.ph = 'grace'
    union all select x.*, 'readonly', 0 from x where x.ph = 'readonly')
  select coalesce(jsonb_agg(jsonb_build_object('company_id', d.id, 'name', d.name, 'email', d.email, 'status', d.status, 'ends', d.lu, 'days', d.lu - public.riyadh_today(),
           'kind', d.kind, 'stage', d.stage, 'grace_until', d.lu + (select grace_days from ps), 'after_grace', (select after_grace from ps),
           'facts', case when d.kind = 'value' then public.year_review_core(d.id, public.riyadh_today() - 365, public.riyadh_today()) end)), '[]'::jsonb)
    from due d
   where d.stage is not null and d.email is not null
     and not exists(select 1 from public.renewal_notices n where n.company_id = d.id and n.ends = d.lu and n.kind = d.kind and n.stage = d.stage)
     -- one renewal e-mail per run and company: a later stage already sent covers the earlier ones
     and not (d.kind = 'renew' and exists(select 1 from public.renewal_notices n where n.company_id = d.id and n.ends = d.lu and n.kind = 'renew' and n.stage < d.stage))
$$;
create or replace function public.renew_notice_sent(p_company uuid, p_ends date, p_kind text, p_stage int) returns void
language sql security definer set search_path = public as $$
  insert into public.renewal_notices(company_id, ends, kind, stage) values (p_company, p_ends, p_kind, p_stage) on conflict do nothing
$$;
-- R10: tell the person who suggested an idea that it was built
create or replace function public.idea_done_due() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'title', i.title, 'reply', i.reply, 'company', c.name, 'email', u.email)), '[]'::jsonb)
    from public.waad_ideas i join public.companies c on c.id = i.company_id left join auth.users u on u.id = i.user_id
   where i.status = 'done' and i.done_mailed_at is null and u.email is not null and u.email !~* '@staff\.'
$$;
create or replace function public.idea_done_mark(p_id uuid) returns void
language sql security definer set search_path = public as $$
  update public.waad_ideas set done_mailed_at = now() where id = p_id and done_mailed_at is null
$$;
revoke all on function public.renew_notices_due(), public.renew_notice_sent(uuid, date, text, int), public.idea_done_due(), public.idea_done_mark(uuid) from public, anon, authenticated;
notify pgrst, 'reload schema';
