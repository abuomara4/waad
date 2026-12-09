-- 0223: the second pass of 0219 (load test with 20,000 sales invoices, 2026-12-09): reading 60,000 journal lines as the owner took
-- 83 s and the app did not open, because the journal rules called je_visible() per line and 140 other rules still called is_member()
-- or module_on() per row. Same meaning, sets computed once per query:
--   is_member(c)           →  c IN (SELECT my_cos())
--   module_on(c, m)        →  c IN (SELECT mod_cos(m))  OR (c NOT IN (SELECT my_cos()) AND module_on(c, m))
--                             (the user's own companies by set; any other company keeps the exact old check)
--   je_visible(entry)      →  the journal rules below compare the entry's company with perm_cos('je') / perm_cos('payroll')

create or replace function public.my_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m where m.user_id = (select auth.uid()) and public.is_member(m.company_id)
$$;
create or replace function public.mod_cos(p_mod text) returns setof uuid
language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m where m.user_id = (select auth.uid()) and public.module_on(m.company_id, p_mod)
$$;
revoke all on function public.my_cos(), public.mod_cos(text) from public, anon;
grant execute on function public.my_cos(), public.mod_cos(text) to authenticated;

do $$
declare
  p record; q text; c text; nq text; nc text; n int := 0; col text := '((?:[a-z_][a-z0-9_]*\.)?[a-z_][a-z0-9_]*)';
begin
  for p in select schemaname, tablename, policyname, qual, with_check from pg_policies where schemaname = 'public' loop
    q := p.qual; c := p.with_check;
    foreach nq in array array['q', 'c'] loop
      nc := case nq when 'q' then q else c end;
      continue when nc is null;
      nc := regexp_replace(nc, '(^|[^a-z0-9_.])(?:public\.)?is_member\(' || col || '\)', '\1(\2 IN (SELECT public.my_cos()))', 'g');
      nc := regexp_replace(nc, '(^|[^a-z0-9_.])(?:public\.)?module_on\(' || col || ', (''[a-z_]+''::text)\)',
                           '\1((\2 IN (SELECT public.mod_cos(\3))) OR ((\2 NOT IN (SELECT public.my_cos())) AND public.module_on(\2, \3)))', 'g');
      if nq = 'q' then q := nc; else c := nc; end if;
    end loop;
    if q is distinct from p.qual or c is distinct from p.with_check then
      execute format('alter policy %I on %I.%I', p.policyname, p.schemaname, p.tablename)
        || case when q is not null then format(' using (%s)', q) else '' end
        || case when c is not null then format(' with check (%s)', c) else '' end;
      n := n + 1;
    end if;
  end loop;
  raise notice 'rls set checks 2: % policies rewritten', n;
end $$;

-- the books: an entry is visible with «je», and payroll-type entries also need «payroll» (je_visible, as sets)
alter policy je_read on public.journal_entries using (
  company_id in (select public.perm_cos('je'))
  and (source not in ('payroll','payroll_pay','advance','expense') or company_id in (select public.perm_cos('payroll'))));
alter policy jl_read on public.journal_lines using (exists(select 1 from public.journal_entries e where e.id = entry_id));
notify pgrst, 'reload schema';
