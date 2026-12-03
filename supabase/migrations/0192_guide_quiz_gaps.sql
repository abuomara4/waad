-- Waad ERP — 0192 «اختبر فهمك» covers the free-gaps batch (2026-12-03): e13 the attendance kiosk PIN, e14 who sees a private
-- team chat. Same ids and order as GUIDE_QUIZ in app/src/guide_lib.js; the key stays
-- server-side only.
create or replace function public.guide_quiz_key(p_section text) returns jsonb
language sql immutable set search_path = public as $$
  select case p_section
    when 'emp' then '{"e1":1,"e2":0,"e3":2,"e4":0,"e5":1,"e6":2,"e7":0,"e8":0,"e9":1,"e10":2,"e11":1,"e12":0,"e13":2,"e14":0}'::jsonb
    when 'mgr' then '{"m1":1,"m2":0,"m3":2,"m4":0,"m5":1,"m6":0,"m7":1}'::jsonb end
$$;
revoke all on function public.guide_quiz_key(text) from public, anon, authenticated;
