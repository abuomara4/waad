-- 0249 — how much of the translation service's monthly allowance is used (owner's request 2026-12-13: «سجل تنبيه لي اذا كان
-- راح اوصل للحد في موقع الادارة»). The «translate» function adds the characters it sends each month (Microsoft counts every
-- character sent; the free F0 tier allows 2,000,000 a month: https://azure.microsoft.com/pricing/details/cognitive-services/translator/).
-- The admin site shows the month's use and warns from 80%. Counts only: no message text, no company.

create table if not exists public.tr_usage (
  month date primary key,          -- first day of the month (UTC)
  chars bigint not null default 0 check (chars >= 0),
  calls int not null default 0 check (calls >= 0),
  updated_at timestamptz not null default now()
);
alter table public.tr_usage enable row level security;
revoke all on public.tr_usage from public, anon, authenticated;

-- the monthly allowance the warning measures against (the platform admin changes it when the plan changes)
alter table public.platform_settings add column if not exists tr_monthly_chars bigint not null default 2000000 check (tr_monthly_chars > 0);

-- called by the translate function with its service key only
create or replace function public.tr_usage_add(p_chars int) returns void
language sql security definer set search_path = public as $$
  insert into public.tr_usage(month, chars, calls) values (date_trunc('month', now() at time zone 'utc')::date, greatest(coalesce(p_chars, 0), 0), 1)
  on conflict (month) do update set chars = tr_usage.chars + excluded.chars, calls = tr_usage.calls + 1, updated_at = now()
$$;
revoke all on function public.tr_usage_add(int) from public, anon, authenticated;

-- the admin site: this month's use, the allowance and the last six months
create or replace function public.platform_tr_usage() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_platform_admin() then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'limit', coalesce((select tr_monthly_chars from public.platform_settings limit 1), 2000000),
    'month', date_trunc('month', now() at time zone 'utc')::date,
    'chars', coalesce((select chars from public.tr_usage where month = date_trunc('month', now() at time zone 'utc')::date), 0),
    'days_left', (date_trunc('month', now() at time zone 'utc') + interval '1 month')::date - (now() at time zone 'utc')::date,
    'history', coalesce((select jsonb_agg(jsonb_build_object('month', month, 'chars', chars, 'calls', calls) order by month desc)
                          from (select * from public.tr_usage order by month desc limit 6) h), '[]'));
end $$;
revoke all on function public.platform_tr_usage() from public, anon;
grant execute on function public.platform_tr_usage() to authenticated;

create or replace function public.platform_tr_limit_set(p_chars bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_platform_admin() then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_chars is null or p_chars < 1000 then raise exception 'حد غير صحيح' using errcode = '22023'; end if;
  update public.platform_settings set tr_monthly_chars = p_chars;
end $$;
revoke all on function public.platform_tr_limit_set(bigint) from public, anon;
grant execute on function public.platform_tr_limit_set(bigint) to authenticated;
