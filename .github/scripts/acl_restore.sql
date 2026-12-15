-- After a restore (docs/BACKUP.md, restore_drill.sh): put back exactly who may run each function and use each table, from the
-- backup's acl.tsv (security review WAD-07). Supabase, like the test shim, grants new objects to anon and signed-in users by default,
-- so objects re-created by pg_restore come back more open than the live ones unless this is run. Usage:
--   psql -d <db> -v acl=/path/acl.tsv -f acl_restore.sql      (prints only the number of changes)
create temp table acl_want(kind text, obj text, anon boolean, auth boolean);
\set q '\\copy acl_want from ' :'acl'
:q
do $$
declare r record; n int := 0;
begin
  for r in select * from acl_want loop
    if r.kind = 'f' then
      if to_regprocedure(r.obj) is null then continue; end if;
      if not r.anon and has_function_privilege('anon', r.obj::regprocedure, 'execute') then execute format('revoke execute on function %s from anon, public', r.obj); n := n + 1; end if;
      if not r.auth and has_function_privilege('authenticated', r.obj::regprocedure, 'execute') then execute format('revoke execute on function %s from authenticated, public', r.obj); n := n + 1; end if;
      if r.auth and not has_function_privilege('authenticated', r.obj::regprocedure, 'execute') then execute format('grant execute on function %s to authenticated', r.obj); n := n + 1; end if;
      if r.anon and not has_function_privilege('anon', r.obj::regprocedure, 'execute') then execute format('grant execute on function %s to anon', r.obj); n := n + 1; end if;
    else
      if to_regclass('public.' || quote_ident(r.obj)) is null then continue; end if;
      if not r.anon and has_table_privilege('anon', ('public.' || quote_ident(r.obj))::regclass, 'select,insert,update,delete') then execute format('revoke all on public.%I from anon', r.obj); n := n + 1; end if;
      if not r.auth and has_table_privilege('authenticated', ('public.' || quote_ident(r.obj))::regclass, 'select,insert,update,delete') then execute format('revoke all on public.%I from authenticated', r.obj); n := n + 1; end if;
    end if;
  end loop;
  raise notice 'permissions put back: % changes', n;
end $$;
