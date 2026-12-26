-- 0383: functions that ask pgcrypto (gen_random_bytes, crypt, gen_salt, digest, hmac) must find it. Supabase keeps the extension in the schema
--   «extensions»; a function whose search_path is «public» alone stops there with «function does not exist», while a test database, where 0001 put
--   the extension in public, passes. Same path as the sign-in functions have had since 0006. supabase/tests/live_like.py now builds one database
--   with the extension where Supabase keeps it and refuses such a function.
do $$
declare r record;
begin
  for r in select p.oid::regprocedure f from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.prosrc ~ '(^|[^.[:alnum:]_])(gen_random_bytes|crypt|gen_salt|digest|hmac)[[:space:]]*\('
      and exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%' and c not like '%extensions%')
      and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
  loop
    execute format('alter function %s set search_path = public, extensions', r.f);
  end loop;
end $$;
