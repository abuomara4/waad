-- 0193 — each department sees its own sections (owner's decision, 2026-12-03; replaces the 0112 rule «HR and finance hold every
-- permission»). Owner/admin: everything. HR: the HR permissions only. Finance: every permission outside HR — sales, purchasing,
-- stock and projects records feed the books (invoices, bills, payments, stock value, project costs) — plus what it shares with HR:
-- the payroll it signs and posts (payroll, hr_pay). The app's menu shows finance only its own department (core.js navCan).
-- HR-only records (penalties, contracts, roster, salary reviews, time-off credits, training plans, grades, custody items) no longer
-- open to the finance role; what HR and finance share stays shared (payroll runs, weekly wages, salary history, allowances, advances,
-- travel tickets and visas, clearance, insurance, workforce plan, expense policies, overtime budgets).

create or replace function public.dept_perm(p_role text, p_perm text) returns boolean language sql immutable set search_path = public as $$
  select case p_role
    when 'hr' then public.perm_module(p_perm) = 'hr'
    when 'finance' then public.perm_module(p_perm) <> 'hr' or p_perm in ('payroll', 'hr_pay')
    else false end
$$;

create or replace function public.fin_can(p_company uuid, p_perm text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.aal_ok() and public.module_on(p_company, public.perm_module(p_perm))
     and exists(select 1 from public.members m where m.company_id = p_company and m.user_id = (select auth.uid()) and public.member_live(m.employee_id, m.role) and (
    m.role in ('owner','admin') or m.extra_roles && array['admin']
    or public.dept_perm(m.role, p_perm) or exists(select 1 from unnest(m.extra_roles) r where public.dept_perm(r, p_perm))
    or (case when exists(select 1 from public.member_perms x where x.company_id = p_company and x.user_id = m.user_id)
             then exists(select 1 from public.member_perms x where x.company_id = p_company and x.user_id = m.user_id and x.perm = p_perm)
             else exists(select 1 from public.finance_permissions f where f.company_id = p_company and f.perm = p_perm
                         and (f.role = m.role or f.role = any(m.extra_roles))) end)))
$$;

-- HR-only tables: take 'finance' out of their policies (each policy is rewritten from its own definition, nothing else changes)
do $$
declare r record; q text; c text; t text[] := array['penalties','contracts','contract_files','shift_roster','salary_reviews','salary_review_lines',
  'comp_credits','training_plans','job_grades','custody_items'];
begin
  for r in select * from pg_policies where schemaname = 'public' and tablename = any(t) loop
    q := r.qual; c := r.with_check;
    if coalesce(q, '') !~ '''finance''' and coalesce(c, '') !~ '''finance''' then continue; end if;
    q := regexp_replace(regexp_replace(q, '''finance''::text,\s*', '', 'g'), ',\s*''finance''::text', '', 'g');
    c := regexp_replace(regexp_replace(c, '''finance''::text,\s*', '', 'g'), ',\s*''finance''::text', '', 'g');
    if q is not null then execute format('alter policy %I on public.%I using (%s)', r.policyname, r.tablename, q); end if;
    if c is not null then execute format('alter policy %I on public.%I with check (%s)', r.policyname, r.tablename, c); end if;
  end loop;
end $$;

revoke all on function public.dept_perm(text, text) from public, anon;
grant execute on function public.dept_perm(text, text) to authenticated;   -- pure: role + permission name → yes/no
notify pgrst, 'reload schema';
