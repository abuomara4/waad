-- 0388 — the server no longer compiles a query before running it (JIT). Waad asks many short questions, and a payroll check calls a small calculation once
-- per person and month: each call was compiled anew. On the test runner `payroll_twice` took an hour with JIT and about a second without it (27 Dec 2026).
-- It is a setting of this database only, for every new connection. Where the account may not change it, nothing else fails: the setting stays as it was.
do $$ begin
  execute format('alter database %I set jit = off', current_database());
exception when insufficient_privilege then raise notice 'jit: not allowed to change it here'; end $$;
