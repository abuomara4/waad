-- 0202 — the public status page shows the last 90 days. The uptime job (notify.yml, every 10 minutes) already checks the website, the
-- system, the admin site, Supabase's API and the database; it now records each run here (which services were down, nothing else).
-- A run that could not reach the database is kept by the job and written on its next run, marked with the database down.
create table if not exists public.uptime_checks (
  at timestamptz primary key,
  down text[] not null default '{}' check (down <@ array['site','app','admin','api','db'])
);
alter table public.uptime_checks enable row level security;
revoke all on public.uptime_checks from public, anon, authenticated;

-- per day (Riyadh) and service: checks run and checks that found it working; anonymous (the status page)
create or replace function public.uptime_history(p_days int default 90) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('d', d, 'n', n, 'site', site, 'app', app, 'admin', adm, 'api', api, 'db', db) order by d), '[]') from (
    select (u.at at time zone 'Asia/Riyadh')::date d, count(*) n,
           count(*) filter (where not 'site' = any(u.down)) site, count(*) filter (where not 'app' = any(u.down)) app,
           count(*) filter (where not 'admin' = any(u.down)) adm, count(*) filter (where not 'api' = any(u.down)) api,
           count(*) filter (where not 'db' = any(u.down)) db
      from public.uptime_checks u where u.at >= now() - make_interval(days => least(greatest(coalesce(p_days, 90), 1), 120))
     group by 1) x
$$;
-- the job's insert (service role through the database secret) and the clean-up of rows older than 120 days
create or replace function public.uptime_record(p_at timestamptz, p_down text[]) returns void
language sql security definer set search_path = public as $$
  insert into public.uptime_checks(at, down) values (p_at, coalesce(p_down, '{}')) on conflict (at) do nothing;
  delete from public.uptime_checks where at < now() - interval '120 days';
$$;
revoke all on function public.uptime_history(int), public.uptime_record(timestamptz, text[]) from public, anon, authenticated;
grant execute on function public.uptime_history(int) to anon, authenticated;
grant execute on function public.uptime_record(timestamptz, text[]) to service_role;
notify pgrst, 'reload schema';
