-- 0247 — each person's interface language, so phone notifications reach them in it (owner's request 2026-12-12:
-- «يرسل بالعربي ويروح له بلغته»). The app saves it when the person signs in or changes language (set_my_lang); the notify job
-- reads it next to push_due / predict_push_due and translates the fixed titles with the app's own dictionaries
-- (app/i18n/en.tsv, app/src/i18n_xl.js). What a person typed (a document title, an announcement) is sent as written.

create table if not exists public.user_langs (
  user_id uuid primary key references auth.users(id) on delete cascade,
  lang text not null default 'ar' check (lang in ('ar', 'en', 'ur', 'hi', 'tl', 'bn', 'zh')),
  updated_at timestamptz not null default now()
);
alter table public.user_langs enable row level security;
revoke all on public.user_langs from anon, authenticated;
-- a person reads only their own row (the app never needs it; the notify job reads it as the database owner)
drop policy if exists user_langs_own on public.user_langs;
create policy user_langs_own on public.user_langs for select to authenticated using (user_id = (select auth.uid()));
grant select on public.user_langs to authenticated;

create or replace function public.set_my_lang(p_lang text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if (select auth.uid()) is null then raise exception 'سجّل الدخول أولاً' using errcode = '42501'; end if;
  if p_lang is null or p_lang not in ('ar', 'en', 'ur', 'hi', 'tl', 'bn', 'zh') then raise exception 'لغة غير معروفة' using errcode = '22023'; end if;
  insert into public.user_langs(user_id, lang) values ((select auth.uid()), p_lang)
    on conflict (user_id) do update set lang = excluded.lang, updated_at = now() where user_langs.lang is distinct from excluded.lang;
end $$;
revoke all on function public.set_my_lang(text) from public, anon;
grant execute on function public.set_my_lang(text) to authenticated;
