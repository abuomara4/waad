-- 0219: security rules that check once per query, not once per row (load test 2026-12-09, owner's goal: large companies).
-- With 5,000 employees a plain «select count(*) from employees» took 6.5 s as the owner: every row called has_role / fin_can /
-- my_employee / emp_branch_ok (each a lookup in members). The same rules now compare the row's company with a SET of the user's
-- companies computed once per query (a hashed sub-plan): the employees count drops to about 9 ms.
-- Meaning is unchanged: each helper returns exactly the companies (or employee ids) for which the old per-row function is true.
--   has_role(c, roles)       →  c IN (SELECT role_cos(roles))
--   fin_can(c, perm)         →  c IN (SELECT perm_cos(perm))
--   x = my_employee(c)       →  x IN (SELECT my_emp_ids())          (employee ids are unique, each belongs to one company)
--   emp_branch_ok(c, e)      →  c IN (SELECT unscoped_cos()) OR emp_branch_ok(c, e)   (no branch limit: true without the per-row lookup)
--   branch_ok(c, b)          →  c IN (SELECT unscoped_cos()) OR branch_ok(c, b)
-- The rewrite runs over every policy in the public schema; anything not in these exact shapes is left as it was.

create or replace function public.role_cos(p_roles text[]) returns setof uuid
language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m where m.user_id = (select auth.uid()) and public.has_role(m.company_id, p_roles)
$$;
create or replace function public.perm_cos(p_perm text) returns setof uuid
language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m where m.user_id = (select auth.uid()) and public.fin_can(m.company_id, p_perm)
$$;
create or replace function public.my_emp_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select e from (select public.my_employee(m.company_id) e from public.members m where m.user_id = (select auth.uid()) and m.employee_id is not null) x where e is not null
$$;
create or replace function public.unscoped_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m where m.user_id = (select auth.uid()) and public.branch_scope(m.company_id) is null
$$;
revoke all on function public.role_cos(text[]), public.perm_cos(text), public.my_emp_ids(), public.unscoped_cos() from public, anon;
grant execute on function public.role_cos(text[]), public.perm_cos(text), public.my_emp_ids(), public.unscoped_cos() to authenticated;

do $$
declare
  p record; q text; c text; nq text; nc text; n int := 0; col text := '((?:[a-z_][a-z0-9_]*\.)?[a-z_][a-z0-9_]*)';
  arr text := '(ARRAY\[[^\]]*\](?:::text\[\])?|''\{[^}]*\}''::text\[\])';
begin
  for p in select schemaname, tablename, policyname, qual, with_check from pg_policies where schemaname = 'public' loop
    q := p.qual; c := p.with_check;
    foreach nq in array array['q', 'c'] loop
      nc := case nq when 'q' then q else c end;
      continue when nc is null;
      nc := regexp_replace(nc, '(?:public\.)?has_role\(' || col || ', ' || arr || '\)', '(\1 IN (SELECT public.role_cos(\2)))', 'g');
      nc := regexp_replace(nc, '(?:public\.)?fin_can\(' || col || ', (''[a-z_]+''::text)\)', '(\1 IN (SELECT public.perm_cos(\2)))', 'g');
      nc := regexp_replace(nc, col || ' = (?:public\.)?my_employee\(' || col || '\)', '(\1 IN (SELECT public.my_emp_ids()))', 'g');
      nc := regexp_replace(nc, '(?:public\.)?emp_branch_ok\(' || col || ', ' || col || '\)', '((\1 IN (SELECT public.unscoped_cos())) OR public.emp_branch_ok(\1, \2))', 'g');
      nc := regexp_replace(nc, '(^|[^a-z0-9_.])(?:public\.)?branch_ok\(' || col || ', ' || col || '\)', '\1((\2 IN (SELECT public.unscoped_cos())) OR public.branch_ok(\2, \3))', 'g');
      if nq = 'q' then q := nc; else c := nc; end if;
    end loop;
    if q is distinct from p.qual or c is distinct from p.with_check then
      execute format('alter policy %I on %I.%I', p.policyname, p.schemaname, p.tablename)
        || case when q is not null then format(' using (%s)', q) else '' end
        || case when c is not null then format(' with check (%s)', c) else '' end;
      n := n + 1;
    end if;
  end loop;
  raise notice 'rls set checks: % policies rewritten', n;
end $$;
notify pgrst, 'reload schema';
