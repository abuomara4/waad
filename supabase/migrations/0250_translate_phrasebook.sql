-- Conversation translation, fewer characters to Microsoft (owner 2026-12-13: «اكثر عدد ممكن من الكلمات او الجمل المستخدمه محفوظه
-- عشان يقل الاستهلاك»). The translate function now answers, in this order, without the outside service when it can:
--   1. a workplace phrasebook built into the function (supabase/functions/_shared/phrasebook.ts: thousands of everyday work
--      sentences in the seven languages, Saudi dialect and Roman Urdu/Hindi included; «مرحبا {name}» when the name is one of the
--      company's employees);
--   2. the same text already translated inside the same company (tr_memo below; never across companies, never confidential reports);
--   3. only then Microsoft Translator.
-- The month's characters that did not go out are counted too, so the admin site shows what the phrasebook saved.

-- 2. a company's translations by the text's fingerprint (sha-256 of the trimmed text): read and written only by the server function
create table if not exists public.tr_memo (
  company_id uuid not null references public.companies(id) on delete cascade,
  lang text not null check (lang in ('ar', 'en', 'ur', 'hi', 'tl', 'bn', 'zh')),
  h text not null check (h ~ '^[0-9a-f]{64}$'),
  body text not null check (length(body) <= 8000),
  same boolean not null default false,
  at timestamptz not null default now(),
  primary key (company_id, lang, h)
);
alter table public.tr_memo enable row level security;
revoke all on public.tr_memo from public, anon, authenticated;

-- the characters answered inside Waad this month (phrasebook + the company's earlier translations)
alter table public.tr_usage add column if not exists saved bigint not null default 0 check (saved >= 0);

drop function if exists public.tr_usage_add(int);
create or replace function public.tr_usage_add(p_chars int, p_saved int default 0) returns void
language sql security definer set search_path = public as $$
  insert into public.tr_usage(month, chars, calls, saved)
  values (date_trunc('month', now() at time zone 'utc')::date, greatest(coalesce(p_chars, 0), 0), (coalesce(p_chars, 0) > 0)::int, greatest(coalesce(p_saved, 0), 0))
  on conflict (month) do update set chars = tr_usage.chars + excluded.chars, calls = tr_usage.calls + excluded.calls,
    saved = tr_usage.saved + excluded.saved, updated_at = now()
$$;
revoke all on function public.tr_usage_add(int, int) from public, anon, authenticated;

create or replace function public.platform_tr_usage() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_platform_admin() then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'limit', coalesce((select tr_monthly_chars from public.platform_settings limit 1), 2000000),
    'month', date_trunc('month', now() at time zone 'utc')::date,
    'chars', coalesce((select chars from public.tr_usage where month = date_trunc('month', now() at time zone 'utc')::date), 0),
    'saved', coalesce((select saved from public.tr_usage where month = date_trunc('month', now() at time zone 'utc')::date), 0),
    'days_left', (date_trunc('month', now() at time zone 'utc') + interval '1 month')::date - (now() at time zone 'utc')::date,
    'history', coalesce((select jsonb_agg(jsonb_build_object('month', month, 'chars', chars, 'calls', calls, 'saved', saved) order by month desc)
                          from (select * from public.tr_usage order by month desc limit 6) h), '[]'));
end $$;
revoke all on function public.platform_tr_usage() from public, anon;
grant execute on function public.platform_tr_usage() to authenticated;
