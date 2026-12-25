-- 0358: who sees the national ID / iqama, the IBAN and the pay in full, enforced by the database; and the company's own layout for the
-- body of the invoice and of letters.
--
-- Part A, how the hiding works (comparison of the options in docs/map/security.md, 0358):
--  * nothing changes until the owner saves a matrix for the company (field_privacy). No row there = every policy below is always true.
--  * no column is moved, copied, renamed or dropped. The real value stays where payroll, bank files, GOSI and letters read it.
--  * a person who may not see one of the three kinds no longer reads the base row at all (restrictive policy «fp_hide»; own record excepted);
--    he reads the same row from the view <table>_fp, where the hidden columns arrive masked. He writes through the same view: a value that
--    is still the mask is «unchanged», so a mask can never be stored.
--  * the tables that are nothing but pay (payroll lines, salary history, …) give him no rows of other people.
--  * definer functions that return pay, IDs or IBANs refuse (fp_need) or mask (fp_json / fp_val) for him.
--  * levels: full (as before) · reveal (masked, one employee at a time with fp_reveal, always written to the access log) · mask.

/* ================= 1. the matrix ================= */
create table if not exists public.field_privacy (
  company_id uuid primary key references public.companies(id) on delete cascade,
  matrix jsonb not null,             -- {"id": {"admin": "full", "hr": …, "finance": …, "payroll": …, "other": …, "branch": …}, "iban": {…}, "pay": {…}}
  updated_by uuid default auth.uid(), updated_at timestamptz not null default now());
alter table public.field_privacy enable row level security;
drop policy if exists field_privacy_read on public.field_privacy;
create policy field_privacy_read on public.field_privacy for select to authenticated using (company_id in (select public.role_cos(array['owner','admin'])));
revoke all on public.field_privacy from anon, authenticated;
grant select on public.field_privacy to authenticated;     -- written by field_privacy_set only
drop trigger if exists a0_ro_guard on public.field_privacy;
create trigger a0_ro_guard before insert or update or delete on public.field_privacy for each row execute function public.ro_guard();

create or replace function public.fp_rank(p text) returns int language sql immutable set search_path = public as $$
  select case p when 'full' then 2 when 'reveal' then 1 else 0 end $$;

-- a permission of a member as his row says (own list, else the job's defaults) or by delegation
create or replace function public.fp_perm(m public.members, p_perm text) returns boolean language sql stable security definer set search_path = public as $$
  select case when exists(select 1 from public.member_perms x where x.company_id = m.company_id and x.user_id = m.user_id)
              then exists(select 1 from public.member_perms x where x.company_id = m.company_id and x.user_id = m.user_id and x.perm = p_perm)
              else exists(select 1 from public.finance_permissions f where f.company_id = m.company_id and f.perm = p_perm and (f.role = m.role or f.role = any(coalesce(m.extra_roles, '{}')))) end
      or public.dept_perm(m.role, p_perm) or exists(select 1 from unnest(coalesce(m.extra_roles, '{}')) r where public.dept_perm(r, p_perm))
      or exists(select 1 from public.dept_delegations d where d.company_id = m.company_id and d.user_id = m.user_id and d.perm = p_perm and (d.until is null or d.until >= public.riyadh_today())) $$;
-- what a member sees of one kind. Owner: always full. Limited to branches: never more than the «branch» cell, whatever else he holds.
-- Admin: the admin cell. The personal grant «sensitive data» (0332) lifts to full when the owner gave it (or an admin who sees that kind).
create or replace function public.fp_level_m(m public.members, p_kind text) returns text
language plpgsql stable security definer set search_path = public as $$
declare x jsonb; v int; ro text[];
begin
  select f.matrix->p_kind into x from public.field_privacy f where f.company_id = m.company_id;
  if x is null then return 'full'; end if;                      -- the company set nothing: as before
  if m.role is null then return 'mask'; end if;
  if m.role = 'owner' then return 'full'; end if;
  ro := array[m.role] || coalesce(m.extra_roles, '{}');
  if 'admin' = any(ro) then v := public.fp_rank(coalesce(x->>'admin', 'full'));
  elsif exists(select 1 from public.member_grants g join public.members b on b.company_id = g.company_id and b.user_id = g.by_user
             where g.company_id = m.company_id and g.user_id = m.user_id and g.kind = 'sens' and g.on_ and (b.role = 'owner' or (coalesce(x->>'admin', 'full') = 'full' and cardinality(coalesce(b.branches, '{}')) = 0))) then v := 2;
  else
    v := greatest(case when 'hr' = any(ro) then public.fp_rank(coalesce(x->>'hr', 'full')) else -1 end, case when 'finance' = any(ro) then public.fp_rank(coalesce(x->>'finance', 'full')) else -1 end);
    if v < 0 and (public.fp_perm(m, 'hr_pay') or public.fp_perm(m, 'hr_pay_prep')) then v := public.fp_rank(coalesce(x->>'payroll', 'full')); end if;
    if v < 0 then v := public.fp_rank(coalesce(x->>'other', 'full')); end if;
  end if;
  if cardinality(coalesce(m.branches, '{}')) > 0 then v := least(v, public.fp_rank(coalesce(x->>'branch', 'full'))); end if;
  return case v when 2 then 'full' when 1 then 'reveal' else 'mask' end;
end $$;
create or replace function public.fp_level(p_company uuid, p_kind text) returns text
language plpgsql stable security definer set search_path = public as $$
declare m public.members; u uuid := (select auth.uid());
begin
  if u is null or not exists(select 1 from public.field_privacy where company_id = p_company) then return 'full'; end if;   -- the server's own jobs; a company that set nothing
  select * into m from public.members where company_id = p_company and user_id = u;
  if not found then return 'mask'; end if;
  return public.fp_level_m(m, p_kind);
end $$;
revoke all on function public.fp_level(uuid, text), public.fp_level_m(public.members, text), public.fp_perm(public.members, text), public.fp_rank(text) from public, anon, authenticated;

-- my companies where something is hidden from me, and what (empty for every company that set nothing)
-- (plpgsql on purpose: asked once in nearly every statement, and its plan is kept; for a company that set nothing it is one index look-up)
create or replace function public.fp_my_hidden() returns table(c uuid, k text[]) language plpgsql stable security definer set search_path = public as $$
begin
  if not exists(select 1 from public.members m join public.field_privacy f on f.company_id = m.company_id where m.user_id = (select auth.uid())) then return; end if;
  return query select z.company_id, z.ks from (
    select m.company_id, array(select x from unnest(array['id','iban','pay']) x where public.fp_level(m.company_id, x) <> 'full') ks
      from public.members m join public.field_privacy f on f.company_id = m.company_id where m.user_id = (select auth.uid())) z where cardinality(z.ks) > 0;
end $$;
create or replace function public.fp_hidden_cos(p_kinds text[]) returns setof uuid language plpgsql stable security definer set search_path = public as $$
begin
  if not exists(select 1 from public.members m join public.field_privacy f on f.company_id = m.company_id where m.user_id = (select auth.uid())) then return; end if;
  return query select h.c from public.fp_my_hidden() h where h.k && p_kinds;
end $$;
-- rows of a parent table (payroll runs, …) in those companies, for the lines that carry no company
create or replace function public.fp_hidden_ids(p_parent text) returns setof uuid language plpgsql stable security definer set search_path = public as $$
begin
  if p_parent not in ('payroll_runs','housing_advances','leave_advances') then raise exception 'fp_hidden_ids: %', p_parent; end if;
  if not exists(select 1 from public.fp_hidden_cos(array['pay'])) then return; end if;
  return query execute format('select id from public.%I where company_id in (select public.fp_hidden_cos(array[''pay'']))', p_parent);
end $$;
-- «waad.fp_write» is on only inside fp_view_write below: the update the view makes on the base row, still under the caller's own write policies
revoke all on function public.fp_my_hidden(), public.fp_hidden_cos(text[]), public.fp_hidden_ids(text) from public, anon;
grant execute on function public.fp_my_hidden(), public.fp_hidden_cos(text[]), public.fp_hidden_ids(text) to authenticated;   -- read inside policies

-- table → its employee column (null: nobody reads these as his own record) and the hidden columns with their kind; «json» = a jsonb column whose keys are masked one by one, «agg» = one whose cost figures go with pay, «rep» = a kept report, «mfg» = a cost with the workers' own wages in it when the company counts it so; «letters.verify_token» = the key that opens the public check page, which prints the wage
create or replace function public.fp_spec() returns jsonb language sql immutable set search_path = public as $$
  select '{
    "employees": {"emp": "id", "cols": {"national_id": "id", "border_no": "id", "iban": "iban", "basic": "pay", "housing": "pay", "transport": "pay", "daily_rate": "pay"}},
    "employee_documents": {"emp": "employee_id", "cols": {"doc_no": "id"}},
    "employee_dependents": {"emp": "employee_id", "cols": {"id_no": "id", "passport_no": "id", "visa_no": "id"}},
    "insurance_members": {"emp": "employee_id", "cols": {"id_no": "id"}},
    "candidates": {"emp": null, "cols": {"national_id": "id", "expected_salary": "pay"}},
    "penalties": {"emp": "employee_id", "cols": {"daily_wage": "pay", "fine": "pay"}},
    "requests": {"emp": "employee_id", "cols": {"payload": "json"}},
    "letters": {"emp": "employee_id", "cols": {"data": "json", "verify_token": "paykey"}},
    "job_changes": {"emp": "employee_id", "cols": {"new": "json"}},
    "expat_recruits": {"emp": null, "cols": {"passport_no": "id", "visa_no": "id"}},
    "org_plans": {"emp": null, "cols": {"rows": "agg"}},
    "board_packs": {"emp": null, "cols": {"data": "rep"}},
    "strat_reviews": {"emp": null, "cols": {"snapshot": "rep", "hash": "pay"}},
    "production_orders": {"emp": null, "cols": {"labor_cost": "mfg", "total_cost": "mfg", "unit_extra": "mfg"}},
    "project_status_reports": {"emp": null, "cols": {"snapshot": "agg"}},
    "timesheets": {"emp": "employee_id", "cols": {"cost": "pay"}}}'::jsonb $$;
revoke all on function public.fp_spec() from public, anon, authenticated;

create or replace function public.fp_log_tables() returns text[] language sql immutable set search_path = public as $$
  select array(select jsonb_object_keys(public.fp_spec())) || array['salary_history','employee_allowances','final_settlements','pay_oc_lines','pay_retro_items','salary_review_lines','wage_week_lines',
    'bonus_lines','leave_advances','housing_advances','job_offers','payroll_lines','payroll_runs','penalty_deductions','gosi_recons','foreign_payroll','kpi_lib','kpi_values','report_copies','report_snapshots','eos_runs','okr_key_results','grc_kris','grc_kri_values'] $$;
revoke all on function public.fp_log_tables() from public, anon, authenticated;
/* ================= 2. masking helpers ================= */
-- the measures made of pay, in every catalogue (dashboard, goals, scorecard, risk indicators, limits): d_payroll, payroll, dash:payroll, payroll_ratio.
-- (Expenses, profit and net margin are the books' figures and stay with the books.) No «set» here: it is folded into the policies that use it.
create or replace function public.fp_pay_metric(p text) returns boolean language sql immutable as $$ select coalesce(p ~ 'payroll', false) $$;
revoke all on function public.fp_pay_metric(text) from public, anon;
grant execute on function public.fp_pay_metric(text) to authenticated;
-- does the company hide pay from anyone
create or replace function public.fp_pay_set(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.field_privacy f, jsonb_each_text(f.matrix->'pay') x where f.company_id = p_company and x.value <> 'full') $$;
revoke all on function public.fp_pay_set(uuid) from public, anon, authenticated;
create or replace function public.fp_mask(p text) returns text language sql immutable set search_path = public as $$
  select case when p is null or p = '' then p when length(p) > 7 then '••••••' || right(p, 4) else '••••••' end $$;
-- the kind a column or a json key belongs to (null = not one of the three)
create or replace function public.fp_kind(p_key text) returns text language sql immutable set search_path = public as $$
  select case
    when lower(p_key) in ('national_id','border_no','id_no','iqama','iqama_no','nid','passport_no','visa_no','doc_no') then 'id'
    when lower(p_key) in ('iban','new_iban','old_iban') then 'iban'
    when lower(p_key) in ('basic','housing','transport','daily_rate','daily_wage','gross','net','wage','salary','expected_salary','other_allow','allowances','prev_gross',
      'cur_basic','new_basic','old_basic','old_housing','old_transport','total_wage','full_wage','monthly','daily','hourly','fine','award','leave_pay','full_award') then 'pay' end $$;
create or replace function public.fp_json(p jsonb, p_kinds text[]) returns jsonb language plpgsql immutable set search_path = public as $$
begin
  if p is null or p_kinds is null or cardinality(p_kinds) = 0 then return p; end if;
  if jsonb_typeof(p) = 'object' then
    -- inside «wage» everything is pay whatever its name; the share of the wage in a loan's consent gives the wage away
    return coalesce((select jsonb_object_agg(e.key, case when 'pay' = any(p_kinds) and e.key in ('wage','consent') and jsonb_typeof(e.value) = 'object' then
        case e.key when 'wage' then (select coalesce(jsonb_object_agg(k, null::jsonb), '{}') from jsonb_object_keys(e.value) k) else e.value - 'pct' end
      when public.fp_kind(e.key) = any(p_kinds) and jsonb_typeof(e.value) in ('string','number') then
        case when public.fp_kind(e.key) = 'pay' then 'null'::jsonb else to_jsonb(public.fp_mask(e.value #>> '{}')) end
      else public.fp_json(e.value, p_kinds) end) from jsonb_each(p) e), '{}'::jsonb);
  elsif jsonb_typeof(p) = 'array' then
    return coalesce((select jsonb_agg(public.fp_json(e.value, p_kinds) order by e.n) from jsonb_array_elements(p) with ordinality e(value, n)), '[]'::jsonb);
  end if;
  return p;
end $$;
-- a saved picture (organisation plan, project status report) without its cost figures
create or replace function public.fp_cost(p jsonb) returns jsonb language sql immutable set search_path = public as $$
  select case jsonb_typeof(p) when 'object' then (select coalesce(jsonb_object_agg(e.key, case when e.key = 'cost' then 'null'::jsonb else public.fp_cost(e.value) end), '{}') from jsonb_each(p) e)
    when 'array' then (select coalesce(jsonb_agg(public.fp_cost(e.value) order by e.n), '[]') from jsonb_array_elements(p) with ordinality e(value, n)) else p end $$;
-- the report on screen, its kept copy and the e-mailed one: without pay for a reader from whom pay is hidden
create or replace function public.fp_report(p jsonb) returns jsonb language plpgsql immutable set search_path = public as $$
declare o jsonb;
begin
  if jsonb_typeof(p) = 'object' then
    if public.fp_pay_metric(p->>'metric') then return (p - 'value' - 'actual' - 'met') || '{"value": null, "met": null}'; end if;   -- a KPI kept in a board pack or a quarterly review
    select coalesce(jsonb_object_agg(e.key, case when e.key = 'payroll' then 'null'::jsonb
        when e.key = 'cost' and jsonb_typeof(e.value) = 'array' then (select coalesce(jsonb_agg(z), '[]') from jsonb_array_elements(e.value) z where z->>'sec' is distinct from 'hr')
        -- a quarterly review of before 0358 does not say which measure each KPI is
        when e.key = 'kpis' and jsonb_typeof(e.value) = 'array' then (select coalesce(jsonb_agg(case when z ? 'met' and not z ? 'metric' then z || '{"value": null, "met": null}' else public.fp_report(z) end order by n), '[]') from jsonb_array_elements(e.value) with ordinality q(z, n))
        else public.fp_report(e.value) end), '{}') into o from jsonb_each(p) e; return o;
  elsif jsonb_typeof(p) = 'array' then return (select coalesce(jsonb_agg(public.fp_report(e.value) order by e.n), '[]') from jsonb_array_elements(p) with ordinality e(value, n)
    -- the SWOT sentence about payroll against revenue, suggested or taken into the list
    where not (jsonb_typeof(e.value) = 'object' and e.value ? 'quad' and (coalesce(e.value->>'auto_key', e.value->>'key', '') = 'payroll' or coalesce(e.value->>'ar', e.value->>'body', '') ~ '^الرواتب [0-9]+% من الإيرادات'))); end if;
  return p;
end $$;
-- what is hidden from the caller about one employee (his own record: nothing)
create or replace function public.fp_kinds(p_company uuid, p_emp uuid) returns text[] language sql stable security definer set search_path = public as $$
  select case when p_emp is not null and p_emp in (select public.my_emp_ids()) then '{}'::text[]
              else array(select x from unnest(array['id','iban','pay']) x where public.fp_level(p_company, x) <> 'full') end $$;
-- one old/new value of a change log: by the field, and any amount or json text of a table that is nothing but pay
create or replace function public.fp_val(p_kinds text[], p_entity text, p_field text, p_value text) returns text language sql stable set search_path = public as $$
  select case when p_value is null or p_kinds is null or cardinality(p_kinds) = 0 or not coalesce(p_entity = any(public.fp_log_tables()), false) then p_value
              when 'pay' = any(p_kinds) and public.fp_kind(p_field) = 'pay' then '••••••'
              when public.fp_kind(p_field) = any(p_kinds) then public.fp_mask(p_value)
              when left(btrim(p_value), 1) in ('{','[') then '••••••'
              when 'pay' = any(p_kinds) and p_value ~ '^-?[0-9]+(\.[0-9]+)?$' and not public.fp_spec() ? p_entity then '••••••'
              else p_value end $$;
-- a function whose whole answer is one of the kinds: refused, with a sentence that says why
create or replace function public.fp_need(p_company uuid, p_kinds text[], p_emp uuid default null) returns void language plpgsql stable security definer set search_path = public as $$
declare k text;
begin
  if p_company is null or not exists(select 1 from public.field_privacy where company_id = p_company) then return; end if;
  select x into k from unnest(public.fp_kinds(p_company, p_emp)) x where x = any(p_kinds) limit 1;
  if k is not null then raise exception '% عنك بإعداد المالك في «الأمن والخصوصية»، وهذه الشاشة تحتاج رؤية كاملة',
    case k when 'id' then 'أرقام الهوية والإقامة مخفية' when 'iban' then 'أرقام الآيبان مخفية' else 'الأجور مخفية' end using errcode = '42501'; end if;
end $$;
revoke all on function public.fp_mask(text), public.fp_kind(text), public.fp_json(jsonb, text[]), public.fp_kinds(uuid, uuid), public.fp_val(text[], text, text, text),
  public.fp_need(uuid, text[], uuid) from public, anon, authenticated;

/* ================= 3. the masked views and the policies ================= */
-- the projects the caller sees, with his own rights (plpgsql: never folded into a view)
create or replace function public.fp_my_projects() returns setof uuid language plpgsql stable set search_path = public as $$ begin return query select p.id from public.projects p; end $$;
revoke all on function public.fp_my_projects() from public, anon;
grant execute on function public.fp_my_projects() to authenticated;
-- companies that charge the worker's own wage to production orders
create or replace function public.fp_wage_cos() returns setof uuid language sql stable security definer set search_path = public as $$ select company_id from public.supply_settings where labor_basis = 'wage' and company_id in (select public.my_cos()) $$;
revoke all on function public.fp_wage_cos() from public, anon;
grant execute on function public.fp_wage_cos() to authenticated;
-- builds every <table>_fp again from the table's present columns and its present read policies. A later migration that adds a column to one
-- of these tables, or changes who reads it, ends with «select public.fp_rebuild();» (the database tests fail until it does).
create or replace function public.fp_rebuild() returns int language plpgsql set search_path = public as $$
declare t text; s jsonb; cols text; ok_ text; must text; n int := 0;
begin
  for t, s in select key, value from jsonb_each(public.fp_spec()) loop
    select string_agg(case
        when s->'cols'->>a.attname is null then format('%I.%I', t, a.attname)
        when s->'cols'->>a.attname = 'json' then format('case when h_k is null or o_e is not null then %1$I.%2$I else public.fp_json(%1$I.%2$I, h_k) end as %2$I', t, a.attname)
        when s->'cols'->>a.attname = 'paykey' then format('case when h_k is null or o_e is not null or not (''pay'' = any(h_k)) or not letters.with_salary then %1$I.%2$I end as %2$I', t, a.attname)
        when s->'cols'->>a.attname = 'mfg' then format('case when h_k is null or not (''pay'' = any(h_k)) or %1$I.company_id not in (select fp_ss.c from public.fp_wage_cos() fp_ss(c)) then %1$I.%2$I end as %2$I', t, a.attname)
        when s->'cols'->>a.attname = 'rep' then format('case when h_k is null or not (''pay'' = any(h_k)) then %1$I.%2$I else public.fp_report(%1$I.%2$I) end as %2$I', t, a.attname)
        when s->'cols'->>a.attname = 'agg' then format('case when h_k is null or not (''pay'' = any(h_k)) then %1$I.%2$I else public.fp_cost(%1$I.%2$I) end as %2$I', t, a.attname)
        when s->'cols'->>a.attname = 'pay' then format('case when h_k is null or o_e is not null or not (''pay'' = any(h_k)) then %1$I.%2$I end as %2$I', t, a.attname)
        else format('case when h_k is null or o_e is not null or not (%3$L = any(h_k)) then %1$I.%2$I else public.fp_mask(%1$I.%2$I) end as %2$I', t, a.attname, s->'cols'->>a.attname) end, ', ' order by a.attnum)
      into cols from pg_attribute a where a.attrelid = ('public.' || t)::regclass and a.attnum > 0 and not a.attisdropped;
    select '(' || string_agg('(' || pg_get_expr(p.polqual, p.polrelid) || ')', ' or ') || ')' into ok_ from pg_policy p
     where p.polrelid = ('public.' || t)::regclass and p.polpermissive and p.polcmd in ('r', '*') and p.polqual is not null;
    select string_agg(' and (' || pg_get_expr(p.polqual, p.polrelid) || ')', '' order by p.polname) into must from pg_policy p
     where p.polrelid = ('public.' || t)::regclass and not p.polpermissive and p.polcmd in ('r', '*') and p.polqual is not null and p.polname <> 'fp_hide';
    -- a view reads with its owner's rights: a read policy that looks into another table would skip that table's own policies
    ok_ := regexp_replace(ok_, 'FROM projects p\M', 'FROM public.fp_my_projects() p(id)', 'g');
    if (ok_ || coalesce(must, '')) ~ 'FROM \(*[a-z_]+(\s|\))' then raise exception 'fp_rebuild: a read policy of % reads another table: %', t, substring(ok_ || coalesce(must, '') from 'FROM \(*[a-z_]+'); end if;
    execute format('create or replace view public.%I with (security_barrier = true, security_invoker = false) as select case when o_e is null then h_k end as fp_hidden, %s
      from public.%I left join public.fp_my_hidden() h(h_c, h_k) on h_c = %I.company_id left join public.my_emp_ids() o(o_e) on %s where %s%s',
      t || '_fp', cols, t, t, case when s->>'emp' is null then 'false' else format('o_e = %I.%I', t, s->>'emp') end, ok_, coalesce(must, ''));
    execute format('comment on view public.%I is %L', t || '_fp', public.fp_sig(t));
    execute format('revoke all on public.%I from public, anon, authenticated', t || '_fp');
    execute format('grant select, insert, update, delete on public.%I to authenticated', t || '_fp');
    execute format('create or replace trigger fp_write instead of insert or update or delete on public.%I for each row execute function public.fp_view_write(%L, %L, %L)', t || '_fp', t, s->'cols', coalesce(s->>'emp', ''));
    n := n + 1;
  end loop;
  return n;
end $$;
-- the columns and read policies a view was built from
create or replace function public.fp_sig(p_table text) returns text language sql stable set search_path = public as $$
  select md5((select string_agg(a.attname, ',' order by a.attnum) from pg_attribute a where a.attrelid = ('public.' || p_table)::regclass and a.attnum > 0 and not a.attisdropped)
    || coalesce((select string_agg(p.polname || p.polcmd::text || p.polpermissive::text || pg_get_expr(p.polqual, p.polrelid), '|' order by p.polname) from pg_policy p
         where p.polrelid = ('public.' || p_table)::regclass and p.polcmd in ('r', '*') and p.polqual is not null and p.polname <> 'fp_hide'), '')) $$;

-- writing through a view: runs as the caller, so the table's own write policies, guards and error texts apply unchanged. Only the
-- columns that really changed are written; what still shows the mask did not change.
create or replace function public.fp_view_write() returns trigger language plpgsql set search_path = public as $$
declare t text := tg_argv[0]; spec jsonb := tg_argv[1]::jsonb; o jsonb; n jsonb; d jsonb := '{}'; k text; cols text; hid text[]; cnt int; v text;
begin
  if tg_op = 'DELETE' then
    perform set_config('waad.fp_write', 'on', true);
    execute format('delete from public.%I where id = $1', t) using old.id; get diagnostics cnt = row_count;
    perform set_config('waad.fp_write', '', true);
    return case when cnt > 0 then old end;
  end if;
  n := to_jsonb(new) - 'fp_hidden';
  if tg_op = 'INSERT' then
    for k in select jsonb_object_keys(spec) loop
      if n->>k like '%•%' then raise exception 'القيمة مخفية: اكتب الرقم كاملا'; end if;
    end loop;
    select coalesce(jsonb_object_agg(e.key, e.value), '{}') into d from jsonb_each(n) e where e.value <> 'null'::jsonb;   -- what was not given takes the column's default
    if not d ? 'id' then d := d || jsonb_build_object('id', gen_random_uuid()); end if;
    select string_agg(format('%I', e), ', ') into cols from jsonb_object_keys(d) e;
    execute format('insert into public.%I (%s) select %s from jsonb_populate_record(null::public.%I, $1)', t, cols, cols, t) using d;
    execute format('select * from public.%I where id = $1', tg_table_name) into new using (d->>'id')::uuid;
    return new;
  end if;
  o := to_jsonb(old) - 'fp_hidden'; hid := coalesce(old.fp_hidden, '{}');
  for k in select jsonb_object_keys(n) loop
    if n->k is not distinct from o->k then continue; end if;
    -- moving a row with something hidden to another person or company would show it there
    if k in ('id', 'company_id', 'employee_id') and (cardinality(hid) > 0 or k <> 'employee_id') then raise exception 'لا يُنقل سجل فيه بيان مخفي عنك إلى موظف أو منشأة أخرى' using errcode = '42501'; end if;
    v := spec->>k;
    if v = 'json' and cardinality(hid) > 0 or v in ('pay', 'agg', 'rep', 'paykey', 'mfg') and 'pay' = any(hid) then
      raise exception 'لا يمكنك تعديل قيمة مخفية عنك' using errcode = '42501'; end if;
    if v in ('id', 'iban') and n->>k like '%•%' or v = any(hid) and btrim(coalesce(n->>k, '')) = '' then continue; end if;   -- the mask sent back, or a hidden number left empty: unchanged
    d := d || jsonb_build_object(k, n->k);
  end loop;
  if d <> '{}'::jsonb then
    select string_agg(format('%I', e), ', ') into cols from jsonb_object_keys(d) e;
    perform set_config('waad.fp_write', 'on', true);
    execute format('update public.%I set (%s) = (select %s from jsonb_populate_record(null::public.%I, $1)) where id = $2', t, cols, cols, t) using d, old.id;
    get diagnostics cnt = row_count;
    perform set_config('waad.fp_write', '', true);
    if cnt = 0 then return null; end if;      -- no right to write this row: the same empty answer the table gives
    execute format('select * from public.%I where id = $1', tg_table_name) into new using (n->>'id')::uuid;
  end if;
  return new;
end $$;
revoke all on function public.fp_view_write(), public.fp_sig(text), public.fp_rebuild() from public, anon, authenticated;
-- the views call these as the reader (pure text helpers: they hold no data)
revoke all on function public.fp_cost(jsonb), public.fp_report(jsonb) from public, anon;
grant execute on function public.fp_mask(text), public.fp_kind(text), public.fp_json(jsonb, text[]), public.fp_cost(jsonb), public.fp_report(jsonb) to authenticated;

select public.fp_rebuild();

-- someone from whom a kind is hidden reads these rows in the view only; his own rows stay as they are
do $b$ declare t text; s jsonb; ks text[]; begin
  for t, s in select key, value from jsonb_each(public.fp_spec()) loop
    ks := case when exists(select 1 from jsonb_each_text(s->'cols') where value = 'json') then array['id','iban','pay'] else array(select distinct case when value in ('agg', 'rep', 'paykey', 'mfg') then 'pay' else value end from jsonb_each_text(s->'cols')) end;
    execute format('drop policy if exists fp_hide on public.%I', t);
    execute format('create policy fp_hide on public.%I as restrictive for select to authenticated using (company_id not in (select public.fp_hidden_cos(%L::text[])) or (select coalesce(current_setting(''waad.fp_write'', true), '''') = ''on'') or %s)', t, ks,
      case when s->>'emp' is null then 'false' else format('coalesce(%I in (select public.my_emp_ids()), false)', s->>'emp') end);
  end loop;
  -- nothing but pay: no rows of other people
  foreach t in array array['salary_history','employee_allowances','final_settlements','pay_oc_lines','pay_retro_items','salary_review_lines','wage_week_lines','bonus_lines','leave_advances','housing_advances','job_offers','payroll_carry_waivers'] loop
    execute format('drop policy if exists fp_hide on public.%I', t);
    execute format('create policy fp_hide on public.%I as restrictive for select to authenticated using (company_id not in (select public.fp_hidden_cos(array[''pay''])) or coalesce(employee_id in (select public.my_emp_ids()), false))', t);
  end loop;
end $b$;
drop policy if exists fp_hide on public.payroll_lines;
create policy fp_hide on public.payroll_lines as restrictive for select to authenticated
  using (run_id not in (select public.fp_hidden_ids('payroll_runs')) or employee_id in (select public.my_emp_ids()));
drop policy if exists fp_hide on public.leave_advance_takes;
create policy fp_hide on public.leave_advance_takes as restrictive for select to authenticated using (advance_id not in (select public.fp_hidden_ids('leave_advances')));
drop policy if exists fp_hide on public.housing_adv_takes;
create policy fp_hide on public.housing_adv_takes as restrictive for select to authenticated using (advance_id not in (select public.fp_hidden_ids('housing_advances')));
drop policy if exists fp_hide on public.penalty_deductions;
create policy fp_hide on public.penalty_deductions as restrictive for select to authenticated
  using (run_id not in (select public.fp_hidden_ids('payroll_runs')) or penalty_id in (select p.id from public.penalties p where p.employee_id in (select public.my_emp_ids())));
drop policy if exists fp_hide on public.gosi_recons;
create policy fp_hide on public.gosi_recons as restrictive for select to authenticated using (company_id not in (select public.fp_hidden_cos(array['id','pay'])));
drop policy if exists fp_hide on public.foreign_payroll;
create policy fp_hide on public.foreign_payroll as restrictive for select to authenticated using (company_id not in (select public.fp_hidden_cos(array['pay'])));
-- saved results that hold pay totals
do $b$ declare t text; begin
  foreach t in array array['eos_runs','report_copies','report_snapshots'] loop
    execute format('drop policy if exists fp_hide on public.%I', t);
    execute format('create policy fp_hide on public.%I as restrictive for select to authenticated using (company_id not in (select public.fp_hidden_cos(array[''pay''])))', t); end loop;
  -- a private link holds the document itself (a payslip, a letter): each reads his own
  drop policy if exists fp_hide on public.doc_shares;
  create policy fp_hide on public.doc_shares as restrictive for select to authenticated using (company_id not in (select public.fp_hidden_cos(array['id','iban','pay'])) or created_by = (select auth.uid()));
  -- receipts of production keep their labour cost (the order's screen shows them through mo_exec_view)
  drop policy if exists fp_hide on public.mo_receipts;
  create policy fp_hide on public.mo_receipts as restrictive for select to authenticated using (company_id not in (select public.fp_hidden_cos(array['pay'])) or company_id not in (select public.fp_wage_cos()));
  drop policy if exists fp_hide on public.kpi_lib;
  create policy fp_hide on public.kpi_lib as restrictive for select to authenticated using (not public.fp_pay_metric(metric) or company_id not in (select public.fp_hidden_cos(array['pay'])));
  drop policy if exists fp_hide on public.kpi_values;
  create policy fp_hide on public.kpi_values as restrictive for select to authenticated using (company_id not in (select public.fp_hidden_cos(array['pay'])) or kpi_id in (select k.id from public.kpi_lib k));
  drop policy if exists fp_hide on public.grc_kris;
  create policy fp_hide on public.grc_kris as restrictive for select to authenticated using (not public.fp_pay_metric(metric) or company_id not in (select public.fp_hidden_cos(array['pay'])));
  drop policy if exists fp_hide on public.grc_kri_values;
  create policy fp_hide on public.grc_kri_values as restrictive for select to authenticated using (company_id not in (select public.fp_hidden_cos(array['pay'])) or kri_id in (select k.id from public.grc_kris k));
end $b$;
-- the audit log keeps the old and new values: an admin from whom a kind is hidden does not read its rows about these tables
do $b$ begin
  drop policy if exists fp_hide on public.audit_log;
  execute format('create policy fp_hide on public.audit_log as restrictive for select to authenticated using (company_id is null or entity <> all(%L::text[]) or company_id not in (select public.fp_hidden_cos(array[''id'',''iban'',''pay''])))', public.fp_log_tables());
end $b$;

-- policies and caller-rights functions that look one of these tables up read the view instead: the same rows for everybody, and still
-- the row when a kind is hidden
do $b$ declare p record; t text; q text; w text; q2 text; w2 text; begin
  for p in select * from pg_policies where schemaname = 'public' and policyname <> 'fp_hide' loop
    q := p.qual; w := p.with_check; q2 := q; w2 := w;
    for t in select jsonb_object_keys(public.fp_spec()) loop
      if p.tablename = t then continue; end if;
      q2 := regexp_replace(regexp_replace(q2, '((?:FROM|JOIN) \(*)' || t || '(?= [a-z])', '\1' || t || '_fp', 'g'), '((?:FROM|JOIN) \(*)' || t || '\M(?! [a-z])', '\1' || t || '_fp ' || t, 'g');
      w2 := regexp_replace(regexp_replace(w2, '((?:FROM|JOIN) \(*)' || t || '(?= [a-z])', '\1' || t || '_fp', 'g'), '((?:FROM|JOIN) \(*)' || t || '\M(?! [a-z])', '\1' || t || '_fp ' || t, 'g');
    end loop;
    if q2 is distinct from q or w2 is distinct from w then
      -- a check runs for every row written: the table first, the view only when that says no
      execute format('alter policy %I on public.%I%s%s', p.policyname, p.tablename, case when q2 is not null then ' using (' || q2 || ')' else '' end,
        case when w2 is null then '' when w2 = w then ' with check (' || w || ')' else ' with check ((' || w || ') or (' || w2 || '))' end);
    end if;
  end loop;
end $b$;

create or replace function public.g58_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i] in src) = 0 then raise exception '0358: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    src := replace(src, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.g58_patch(regprocedure, text[]) from public, anon, authenticated;

do $b$ begin
  perform public.g58_patch('public.home_figures(uuid)', array['from public.employees e', 'from public.employees_fp e']);
  perform public.g58_patch('public.sales_goals_progress(uuid, text, date)', array['left join public.employees e', 'left join public.employees_fp e']);
  perform public.g58_patch('public.visitor_report(uuid, date)', array['left join public.employees e', 'left join public.employees_fp e']);
  perform public.g58_patch('public.visitor_contractors(uuid, date, date)', array['from public.employees where', 'from public.employees_fp where']);
  perform public.g58_patch('public.projects_terms_guard()', array['from public.timesheets t', 'from public.timesheets_fp t']);
  -- these run for every row written: the table first, as before; the view only when the row is not found there (someone it is hidden from)
  perform public.g58_patch('public.contract_guard()', array['declare e public.employees;', 'declare e record;', 'select * into e from public.employees where id = new.employee_id;',
    'select company_id, is_saudi into e from public.employees where id = new.employee_id;
  if not found then select company_id, is_saudi into e from public.employees_fp where id = new.employee_id; end if;']);
  -- (two statements, not one condition: the view is then not even prepared for a row found in the table)
  perform public.g58_patch('public.document_guard()', array['  if not exists(select 1 from public.employees e where e.id = new.employee_id and e.company_id = new.company_id) then',
    '  perform 1 from public.employees e where e.id = new.employee_id and e.company_id = new.company_id;
  if found then return new; end if;
  if not exists(select 1 from public.employees_fp e where e.id = new.employee_id and e.company_id = new.company_id) then']);
  perform public.g58_patch('public.department_guard()', array['  if new.head_id is not null and not exists(select 1 from public.employees e where', '  if new.head_id is null then return new; end if;
  perform 1 from public.employees e where e.id = new.head_id and e.company_id = new.company_id;
  if found then return new; end if;
  if not exists(select 1 from public.employees_fp e where']);
  perform public.g58_patch('public.employee_manager_guard()', array['  if not exists(select 1 from public.employees m where m.id = new.manager_id and m.company_id = new.company_id) then
    raise exception ''المدير المباشر ليس من موظفي المنشأة''; end if;',
    '  perform 1 from public.employees m where m.id = new.manager_id and m.company_id = new.company_id;
  if not found then if not exists(select 1 from public.employees_fp m where m.id = new.manager_id and m.company_id = new.company_id) then
    raise exception ''المدير المباشر ليس من موظفي المنشأة''; end if; end if;',
    'select manager_id into cur from public.employees where id = cur;', 'nx := cur; select manager_id into cur from public.employees where id = nx;
    if not found then select manager_id into cur from public.employees_fp where id = nx; end if;', 'n int := 0;', 'n int := 0; nx uuid;']);
end $b$;
create or replace view public.rb_payroll with (security_invoker = true) as
  select l.run_id || ':' || l.employee_id as id, r.company_id, make_date(r.year, r.month, 1) as period, r.year, r.month, r.status, l.employee_id, e.department_id, e.branch_id,
         l.basic, l.housing, l.transport, l.gross, l.overtime, l.bonus, l.gosi, l.employer_gosi, l.absence, l.deductions, l.advance, l.net
    from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id join public.employees_fp e on e.id = l.employee_id;

/* ================= 4. the owner's setting, and showing one value ================= */
create or replace function public.field_privacy_get(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  return jsonb_build_object('matrix', (select matrix from public.field_privacy where company_id = p_company), 'can', coalesce(public.has_role(p_company, array['owner']), false),
    'at', (select updated_at from public.field_privacy where company_id = p_company), 'by', (select public.user_label(p_company, updated_by) from public.field_privacy where company_id = p_company));
end $$;
create or replace function public.field_privacy_set(p_company uuid, p_matrix jsonb) returns void language plpgsql security definer set search_path = public as $$
declare k text; r text; v text; m jsonb := '{}'; c jsonb; allfull boolean := true;
begin
  if not coalesce(public.has_role(p_company, array['owner']), false) then raise exception 'هذا الإعداد للمالك فقط' using errcode = '42501'; end if;
  if p_matrix is null or jsonb_typeof(p_matrix) <> 'object' then raise exception 'إعداد غير صحيح'; end if;
  foreach k in array array['id','iban','pay'] loop
    c := '{}';
    foreach r in array array['admin','hr','finance','payroll','other','branch'] loop
      v := coalesce(p_matrix->k->>r, 'full');
      if v not in ('full','reveal','mask') then raise exception 'إعداد غير صحيح'; end if;
      if v <> 'full' then allfull := false; end if;
      c := c || jsonb_build_object(r, v);
    end loop;
    m := m || jsonb_build_object(k, c);
  end loop;
  if allfull then delete from public.field_privacy where company_id = p_company;
  else insert into public.field_privacy(company_id, matrix, updated_by, updated_at) values (p_company, m, auth.uid(), now())
       on conflict (company_id) do update set matrix = excluded.matrix, updated_by = excluded.updated_by, updated_at = now(); end if;
  if public.fp_pay_set(p_company) then perform public.fp_pay_clear(p_company); end if;   -- payroll figures that were copied where everyone reads (section 8)
  insert into public.access_log(company_id, user_id, actor_name, kind, ref, label) values (p_company, auth.uid(), left(public.signer_name(p_company), 120), 'security', 'field_privacy',
    case when allfull then 'إظهار الهوية والآيبان والأجور: كما كان لكل من له الصلاحية' else 'تغيير من يرى الهوية والآيبان والأجور كاملة' end);
end $$;
-- one employee, one kind: the real value, and always one line in the access log (never merged with an earlier one)
create or replace function public.fp_reveal(p_emp uuid, p_kind text) returns jsonb language plpgsql security definer set search_path = public as $$
declare e public.employees; lv text; r jsonb; me uuid := auth.uid();
begin
  if p_kind is null or p_kind not in ('id','iban','pay') then raise exception 'نوع غير معروف'; end if;
  if me is null or not exists(select 1 from public.employees_fp x where x.id = p_emp) then raise exception 'غير مصرح' using errcode = '42501'; end if;   -- only an employee he may open
  select * into e from public.employees where id = p_emp;
  lv := case when e.id in (select public.my_emp_ids()) then 'full' else public.fp_level(e.company_id, p_kind) end;
  if lv = 'mask' then raise exception 'هذا البيان مخفي عنك بإعداد المالك' using errcode = '42501'; end if;
  if e.id not in (select public.my_emp_ids()) then
    perform pg_advisory_xact_lock(hashtextextended('fp_reveal:' || me, 0));   -- one at a time per person: parallel calls count each other
    if (select count(*) from public.access_log where company_id = e.company_id and user_id = me and ref like 'reveal:%' and at > now() - interval '1 hour') >= 60 then
      raise exception 'أظهرت بيانات كثيرة خلال ساعة. حاول لاحقا أو اطلب من المالك صلاحية الرؤية الكاملة'; end if;
    insert into public.access_log(company_id, user_id, actor_name, kind, employee_id, employee_name, ref, label)
    values (e.company_id, me, left(public.signer_name(e.company_id), 120), 'employee', e.id, e.full_name, 'reveal:' || p_kind,
      'إظهار بيانات حساسة: ' || case p_kind when 'id' then 'رقم الهوية' when 'iban' then 'الآيبان' else 'الأجر' end);
  end if;
  return case p_kind when 'id' then jsonb_build_object('national_id', e.national_id, 'border_no', e.border_no)
    when 'iban' then jsonb_build_object('iban', e.iban)
    else jsonb_build_object('basic', e.basic, 'housing', e.housing, 'transport', e.transport, 'daily_rate', e.daily_rate) end;
end $$;
-- what is hidden from me in a company: {"id": "reveal", "pay": "mask"}; null = nothing (the app then reads the tables as before)
create or replace function public.fp_mine(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select nullif(jsonb_object_agg(x, public.fp_level(p_company, x)) filter (where public.fp_level(p_company, x) <> 'full'), '{}'::jsonb)
    from unnest(array['id','iban','pay']) x where public.is_member(p_company) $$;
revoke all on function public.field_privacy_get(uuid), public.field_privacy_set(uuid, jsonb), public.fp_reveal(uuid, text), public.fp_mine(uuid) from public, anon;
grant execute on function public.field_privacy_get(uuid), public.field_privacy_set(uuid, jsonb), public.fp_reveal(uuid, text), public.fp_mine(uuid) to authenticated;

/* ================= 5. functions of the server that return or work on one of the kinds ================= */
-- a first line in the function: refuse when the kind is hidden from the caller (his own figures excepted)
create or replace function public.g58_gate(p_fn regprocedure, p_call text) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); a int := position('AS $function$' in src); b int;
begin
  b := position(E'\nbegin\n' in substr(src, a));
  if a = 0 or b = 0 then raise exception '0358: no begin in %', p_fn; end if;
  execute substr(src, 1, a + b + 5) || case when p_call = '' then '  perform public.fp_link_need(p_company);   -- 0358' else '  perform public.fp_need(' || p_call || ');   -- 0358' end || E'\n' || substr(src, a + b + 6);
end $$;
revoke all on function public.g58_gate(regprocedure, text) from public, anon, authenticated;
do $b$ declare f text; g record; begin
  for g in select * from (values
    ('p_company, array[''pay'']', array['emp_cost_report','eos_liability','eos_provision_preview','grade_exceptions','housing_adv_list','housing_inkind_list','leave_advances_list','leave_provision_preview',
       'offer_save','pay_budget_report','pay_equity','pay_oc_create','payroll_prepare','prof_wage_report','retro_list','retro_scan','review_create','salary_raise_bulk','salary_update_file','wage_week_prepare']),
    ('(select fp_q.company_id from public.employees fp_q where fp_q.id = p_emp), array[''pay''], p_emp', array['allowance_save','emp_loan_create','payroll_carry_waive','eos_for_employee','housing_adv_create','salary_change','settlement_calc','settlement_save']),
    ('p_company, array[''id'',''iban'',''pay''], p_emp', array['dsr_export']),
    ('(select fp_q.company_id from public.employees fp_q where fp_q.id = p_emp), array[''id'',''iban'',''pay''], p_emp', array['group_transfer']),
    ('(select fp_q.company_id from public.payroll_runs fp_q where fp_q.id = p_run), array[''id'',''pay'']', array['gosi_recon']),
    ('(select fp_q.company_id from public.payroll_runs fp_q where fp_q.id = p_run), array[''pay'']', array['gosi_report','payroll_prepare_continue','payroll_set_line','payroll_approve','payroll_sign','payroll_ot_fill','payroll_variance',
       'payslip_mail_list','payslip_mail_queue']),
    ('(select fp_q.company_id from public.pay_oc_runs fp_q where fp_q.id = p_run), array[''pay'']', array['pay_oc_fill','pay_oc_fill_retro','pay_oc_fill_final','pay_oc_fill_settlement','pay_oc_set_line','pay_oc_approve','pay_oc_mark_paid','pay_oc_sign','pay_oc_remove_line']),
    ('(select fp_q.company_id from public.bonus_plans fp_q where fp_q.id = p_plan), array[''pay'']', array['bonus_plan_calc','bonus_plan_pay','bonus_line_set','bonus_plan_approve']),
    ('(select fp_q.company_id from public.job_offers fp_q where fp_q.id = p_offer), array[''pay'']', array['offer_submit','offer_send','offer_decide']),
    ('(select fp_q.company_id from public.requests fp_q where fp_q.id = p_request), array[''pay'']', array['leave_advance_create']),
    ('(select fp_q.company_id from public.leave_advances fp_q where fp_q.id = p_id), array[''pay'']', array['leave_advance_pay','leave_advance_refund']),
    ('(select fp_q.company_id from public.wage_weeks fp_q where fp_q.id = p_week), array[''pay'']', array['wage_week_set_line','wage_week_approve','wage_week_mark_paid']),
    ('(select fp_q.company_id from public.org_plans fp_q where fp_q.id = p_id), array[''pay'']', array['org_plan_save']),
    ('(select fp_q.company_id from public.salary_reviews fp_q where fp_q.id = p_review), array[''pay'']', array['review_apply','review_summary','merit_apply']),
    ('(select fp_q.company_id from public.pay_surveys fp_q where fp_q.id = p_survey), array[''pay'']', array['pay_market']),
    ('(select fp_q.company_id from public.safety_incidents fp_q where fp_q.id = p_id), array[''pay''], (select fp_q.employee_id from public.safety_incidents fp_q where fp_q.id = p_id)', array['injury_calc'])) v(call, fns) loop
    foreach f in array g.fns loop
      if (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = f) <> 1 then raise exception '0358: % is not one function', f; end if;
      perform public.g58_gate((select oid::regprocedure from pg_proc where pronamespace = 'public'::regnamespace and proname = f), g.call);
    end loop;
  end loop;
end $b$;

-- one value inside an answer: the document number masked, the amount left out
create or replace function public.fp_doc(p_company uuid, p_emp uuid, p_no text) returns text language sql stable security definer set search_path = public as $$
  select case when 'id' = any(public.fp_kinds(p_company, p_emp)) then public.fp_mask(p_no) else p_no end $$;
create or replace function public.fp_pay(p_company uuid, p_emp uuid, p_v numeric) returns numeric language sql stable security definer set search_path = public as $$
  select case when 'pay' = any(public.fp_kinds(p_company, p_emp)) then null else p_v end $$;
revoke all on function public.fp_doc(uuid, uuid, text), public.fp_pay(uuid, uuid, numeric) from public, anon, authenticated;

-- functions that are still useful without the hidden kind: the answer goes out with it masked
do $b$ declare f regprocedure; begin
  perform public.g58_patch('public.employee_360(uuid, uuid)', array[
    $q$declare e public.employees;$q$, $q$declare fk text[] := public.fp_kinds(p_company, p_emp); e public.employees;$q$,
    $q$pay := self or public.has_role(p_company, array['owner','admin','hr','finance']) or public.fin_can(p_company, 'hr_pay');$q$,
    $q$pay := (self or public.has_role(p_company, array['owner','admin','hr','finance']) or public.fin_can(p_company, 'hr_pay')) and not ('pay' = any(fk));$q$,
    $q$p.action, p.fine, p.status$q$, $q$p.action, case when 'pay' = any(fk) then null else p.fine end fine, p.status$q$,
    $q$'no', d.doc_no$q$, $q$'no', case when 'id' = any(fk) then public.fp_mask(d.doc_no) else d.doc_no end$q$]);
  perform public.g58_patch('public.employee_changes(uuid, bigint, integer)', array['left(k.ov, 300), left(k.nv, 300)',
    'left(public.fp_val(public.fp_kinds(c, p_emp), a.entity, k.key, k.ov), 300), left(public.fp_val(public.fp_kinds(c, p_emp), a.entity, k.key, k.nv), 300)']);
  perform public.g58_patch('public.field_changes(uuid, date, date, text, text)', array['left(k.ov, 300) old_value, left(k.nv, 300) new_value',
    'left(public.fp_val((select public.fp_kinds(p_company, null)), a.entity, k.key, k.ov), 300) old_value, left(public.fp_val((select public.fp_kinds(p_company, null)), a.entity, k.key, k.nv), 300) new_value']);
  perform public.g58_patch('public.field_changes_page(uuid, date, date, text, text, timestamp with time zone, bigint, integer)', array['left(k.ov, 300), left(k.nv, 300)',
    'left(public.fp_val((select public.fp_kinds(p_company, null)), a.entity, k.key, k.ov), 300), left(public.fp_val((select public.fp_kinds(p_company, null)), a.entity, k.key, k.nv), 300)']);
  perform public.g58_patch('public.delegated_pending(uuid)', array['select to_jsonb(r) || ', $q$select to_jsonb(r) || jsonb_build_object('payload', public.fp_json(r.payload, public.fp_kinds(p_company, r.employee_id))) || $q$]);
  perform public.g58_patch('public.positions_report(uuid)', array[$q$'cost', case when pay then coalesce(occ.cost, 0) end$q$,
    $q$'cost', case when pay and not (select 'pay' = any(public.fp_kinds(p_company, null))) then coalesce(occ.cost, 0) end$q$]);
  perform public.g58_patch('public.org_plan_current(uuid)', array['return public.org_rows(p_company);',
    $q$if 'pay' = any(public.fp_kinds(p_company, null)) then return (select coalesce(jsonb_agg(x || '{"cost": null}'::jsonb), '[]') from jsonb_array_elements(public.org_rows(p_company)) x); end if;
  return public.org_rows(p_company);$q$]);
  perform public.g58_patch('public.leave_balances_at(uuid, date)', array['declare d date', 'declare fk text[] := public.fp_kinds(p_company, null); d date',
    $q$'daily', round((e.basic + e.housing + e.transport) / 30, 2)$q$, $q$'daily', case when not ('pay' = any(fk)) then round((e.basic + e.housing + e.transport) / 30, 2) end$q$]);
  perform public.g58_patch('public.move_options(uuid, uuid)', array[$q$'current', jsonb_build_object($q$, $q$'current', public.fp_json(jsonb_build_object($q$,
    $q$'transport', e.transport, 'name', e.full_name)$q$, $q$'transport', e.transport, 'name', e.full_name), public.fp_kinds(p_company, p_emp))$q$]);
  perform public.g58_patch('public.request_file(uuid, uuid, text, date, jsonb, text)', array[
    -- «lower than now» answers a guess: with pay hidden the request is raised without figures, and the grade's range is left to who sees it
    $q$  if v_basic is not null and v_basic <> e.basic then$q$, $q$  if v_basic is not null or v_housing is not null or v_transport is not null then perform public.fp_need(p_company, array['pay'], p_emp); end if;
  if v_basic is not null and v_basic <> e.basic then$q$,
    $q$  if (p ? 'grade_id' or p ? 'basic') and$q$, $q$  if not ('pay' = any(public.fp_kinds(p_company, p_emp))) and (p ? 'grade_id' or p ? 'basic') and$q$]);
  perform public.g58_patch('public.legal_labor_file(uuid)', array[$q$'payroll', coalesce(pay, '[]')$q$, $q$'payroll', public.fp_json(coalesce(pay, '[]'), public.fp_kinds(c.company_id, e.id))$q$]);
  perform public.g58_patch('public.pen_grievance_decide(uuid, boolean, text)', array['return case when p_overturn then paid else 0 end;',
    $q$return case when 'pay' = any(public.fp_kinds(p.company_id, p.employee_id)) then null when p_overturn then paid else 0 end;$q$]);
  perform public.g58_patch('public.issue_letter(uuid, text, text, text, boolean, text, uuid, jsonb, jsonb)', array['declare e public.employees;', 'declare l public.letters; e public.employees;',
    'return public.letter_make(p_emp, p_kind, p_lang, p_to, p_salary, p_nat, r.id, p_en, p_more);',
    'l := public.letter_make(p_emp, p_kind, p_lang, p_to, p_salary, p_nat, r.id, p_en, p_more);
  l.data := public.fp_json(l.data, public.fp_kinds(l.company_id, l.employee_id));   -- kept in full; shown masked to who may not see it
  if l.with_salary and ''pay'' = any(public.fp_kinds(l.company_id, l.employee_id)) then l.verify_token := null; end if;   -- its public page prints the wage
  return l;']);
  for f in select oid::regprocedure from pg_proc where pronamespace = 'public'::regnamespace and proname = 'doc_alerts' loop
    perform public.g58_patch(f, array['d.doc_type label, d.doc_no ref_no', 'd.doc_type label, public.fp_doc(d.company_id, d.employee_id, d.doc_no) ref_no']); end loop;
  for f in select oid::regprocedure from pg_proc where pronamespace = 'public'::regnamespace and proname in ('expat_overview','license_alerts') loop
    perform public.g58_patch(f, array[$q$'no', d.doc_no$q$, $q$'no', public.fp_doc(d.company_id, d.employee_id, d.doc_no)$q$]); end loop;
  for f in select oid::regprocedure from pg_proc where pronamespace = 'public'::regnamespace and proname = 'support_overview' loop
    perform public.g58_patch(f, array[$q$'monthly', m.amt, 'wage', e.basic + e.housing + e.transport, 'net_cost', case when e.id is not null then e.basic + e.housing + e.transport - coalesce(m.amt, 0) end$q$,
      $q$'monthly', case when s.monthly_amount is null and e.id is not null then public.fp_pay(e.company_id, e.id, m.amt) else m.amt end, 'wage', public.fp_pay(e.company_id, e.id, e.basic + e.housing + e.transport),
       'net_cost', case when e.id is not null then public.fp_pay(e.company_id, e.id, e.basic + e.housing + e.transport - coalesce(m.amt, 0)) end$q$]); end loop;
  -- a form that shows the mask sends the mask back: the border number then stays as it was
  perform public.g58_patch('public.expat_set(uuid, jsonb)', array[$q$border_no = nullif(btrim(coalesce(p->>'border_no', '')), '')$q$,
    $q$border_no = case when p->>'border_no' like '%•%' or ('id' = any(public.fp_kinds(e.company_id, p_emp)) and btrim(coalesce(p->>'border_no', '')) = '') then border_no else nullif(btrim(coalesce(p->>'border_no', '')), '') end$q$]);
end $b$;

-- item by item: what came back as the mask, or empty while it is hidden from the sender, did not change
create or replace function public.fp_keep(p_new text, p_old text, p_hidden boolean) returns text language sql immutable set search_path = public as $$
  select case when p_new like '%•%' or (p_hidden and btrim(coalesce(p_new, '')) = '') then p_old else p_new end $$;
create or replace function public.fp_strip(p jsonb, p_kinds text[]) returns jsonb language sql immutable set search_path = public as $$
  select coalesce(jsonb_object_agg(e.key, e.value), '{}') from jsonb_each(p) e
   where not (coalesce(public.fp_kind(e.key), '') in ('id', 'iban') and ((e.value #>> '{}') like '%•%' or (public.fp_kind(e.key) = any(p_kinds) and btrim(coalesce(e.value #>> '{}', '')) = ''))) $$;
revoke all on function public.fp_keep(text, text, boolean), public.fp_strip(jsonb, text[]) from public, anon, authenticated;
do $b$ begin
  perform public.g58_patch('public.update_employees(uuid, jsonb)', array['declare r jsonb;', 'declare fk text[] := public.fp_kinds(p_company, null); r jsonb;',
    $q$    ln := 'السطر ' || coalesce(r->>'_row', '?') || ': ';
    select * into e from public.employees$q$, $q$    ln := 'السطر ' || coalesce(r->>'_row', '?') || ': ';
    if cardinality(fk) > 0 or r->>'national_id' like '%•%' or r->>'iban' like '%•%' then r := public.fp_strip(r, fk); end if;
    select * into e from public.employees$q$]);
  perform public.g58_patch('public.import_documents(uuid, jsonb)', array[$q$    ln := 'السطر ' || coalesce(r->>'_row', '?') || ': ';$q$,
    $q$    ln := 'السطر ' || coalesce(r->>'_row', '?') || ': ';
    if r->>'doc_no' like '%•%' then r := r - 'doc_no'; end if;$q$]);
  perform public.g58_patch('public.dependent_save(uuid, uuid, jsonb)', array['declare did uuid := p_id;', 'declare fk boolean; o public.employee_dependents; did uuid := p_id;',
    $q$  if nullif(p->>'id_no', '') is not null$q$, $q$  if did is not null then select * into o from public.employee_dependents where id = did; end if;
  fk := did is not null and 'id' = any(public.fp_kinds(p_company, e));
  p := p || jsonb_build_object('id_no', public.fp_keep(p->>'id_no', o.id_no, fk), 'passport_no', public.fp_keep(p->>'passport_no', o.passport_no, fk), 'visa_no', public.fp_keep(p->>'visa_no', o.visa_no, fk));
  if nullif(p->>'id_no', '') is not null$q$]);
  perform public.g58_patch('public.expat_rec_save(uuid, uuid, jsonb)', array['declare rid uuid := p_id;', 'declare fk boolean; o public.expat_recruits; rid uuid := p_id;',
    $q$  if nullif(p->>'candidate_id', '') is not null$q$, $q$  if rid is not null then select * into o from public.expat_recruits where id = rid; end if;
  fk := rid is not null and 'id' = any(public.fp_kinds(p_company, null));
  p := p || jsonb_build_object('passport_no', public.fp_keep(p->>'passport_no', o.passport_no, fk), 'visa_no', public.fp_keep(p->>'visa_no', o.visa_no, fk));
  if nullif(p->>'candidate_id', '') is not null$q$]);
end $b$;
-- and the last word is the table's: the mask is never written into one of these columns, whoever writes it. A value that already holds that
-- character stays editable around it (only the change is looked at), and a row without it costs no function call (when)
create or replace function public.fp_nomask() returns trigger language plpgsql set search_path = public as $$
begin
  if tg_op = 'UPDATE' and to_jsonb(new)->>tg_argv[0] is not distinct from to_jsonb(old)->>tg_argv[0] then return new; end if;
  raise exception 'القيمة مخفية: اكتب الرقم كاملا' using errcode = '23514';
end $$;
revoke all on function public.fp_nomask() from public, anon, authenticated;
do $b$ declare t text; c text; begin
  for t, c in select k.key, x.key from jsonb_each(public.fp_spec()) k, jsonb_each_text(k.value->'cols') x where x.value in ('id', 'iban') loop
    execute format('drop trigger if exists %I on public.%I', 'fp_nomask_' || c, t);
    execute format('create trigger %I before insert or update of %I on public.%I for each row when (new.%I ~ ''•'') execute function public.fp_nomask(%L)', 'fp_nomask_' || c, c, t, c, c);
  end loop;
end $b$;

/* ================= 5b. figures of a department, a branch or a project: one person's wage when there is one person ================= */
create or replace function public.fp_null(p jsonb) returns jsonb language sql immutable set search_path = public as $$
  select case jsonb_typeof(p) when 'object' then (select coalesce(jsonb_object_agg(e.key, public.fp_null(e.value)), '{}') from jsonb_each(p) e) when 'array' then '[]'::jsonb else 'null'::jsonb end $$;
-- every pay figure of a report answer emptied, at any depth (lists become empty, numbers null)
create or replace function public.fp_agg(p jsonb) returns jsonb language sql immutable set search_path = public as $$
  select case jsonb_typeof(p)
    when 'object' then (select coalesce(jsonb_object_agg(e.key, case when e.key in ('payroll','payroll_prev','payroll_ratio','avg_wage','wages','last_cost','employer_gosi') or (e.key = 'cost' and p ? 'headcount') then public.fp_null(e.value) else public.fp_agg(e.value) end), '{}') from jsonb_each(p) e)
    when 'array' then (select coalesce(jsonb_agg(public.fp_agg(e.value) order by e.n), '[]') from jsonb_array_elements(p) with ordinality e(value, n)) else p end $$;
create or replace function public.fp_nopay(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select 'pay' = any(public.fp_kinds(p_company, null)) $$;
revoke all on function public.fp_null(jsonb), public.fp_agg(jsonb), public.fp_nopay(uuid) from public, anon, authenticated;
do $b$ declare f text; begin
  foreach f in array array['public.company_analytics(uuid, date, date, text)', 'public.hr_dashboard(uuid)'] loop
    perform public.g58_patch(f::regprocedure, array[E'  return r;\nend $function$', E'  if public.fp_nopay(p_company) then return public.fp_agg(r); end if;   -- 0358\n  return r;\nend $function$']); end loop;
  perform public.g58_patch('public.dash_metric(uuid, text, date, date, uuid, uuid)', array[$q$  if p_metric in ('payroll') and not$q$, $q$  if p_metric = 'payroll' and public.fp_nopay(p_company) then return null; end if;
  if p_metric in ('payroll') and not$q$]);
  perform public.g58_patch('public.branch_summary(uuid, date, date)', array['coalesce((select sum(l.gross + l.employer_gosi)', 'case when (select public.fp_nopay(p_company)) then null else coalesce((select sum(l.gross + l.employer_gosi)',
    E'and e.branch_id is not distinct from b.id), 0),\n    (select count(*) from public.employees e', E'and e.branch_id is not distinct from b.id), 0) end,\n    (select count(*) from public.employees e']);
  perform public.g58_patch('public.group_hr_report(uuid)', array[$q$'wages', n.wages,$q$, $q$'wages', case when not sc.h then n.wages end,$q$, $q$'last_cost', (select$q$, $q$'last_cost', case when not sc.h then (select$q$,
    'order by r.year desc, r.month desc limit 1)) x', 'order by r.year desc, r.month desc limit 1) end) x', '(select public.branch_scope(c.id) s offset 0) sc', '(select public.branch_scope(c.id) s, public.fp_nopay(c.id) h offset 0) sc']);
  perform public.g58_patch('public.ias24_note(uuid, date, date)', array[$q$or public.fin_can(p_company, 'payroll');$q$, $q$or public.fin_can(p_company, 'payroll'); pay := pay and not public.fp_nopay(p_company);$q$]);
  perform public.g58_patch('public.wps_index(uuid, integer)', array[$q$'net', coalesce(l.net, 0)$q$, $q$'net', case when not (select public.fp_nopay(p_company)) then coalesce(l.net, 0) end$q$]);
  perform public.g58_patch('public.pr_payroll_next(uuid)', array[E'  return jsonb_build_object(\'year\', y,', E'  if public.fp_nopay(p_company) then return jsonb_build_object(\'year\', y, \'employees\', n, \'hidden\', true); end if;\n  return jsonb_build_object(\'year\', y,']);
  perform public.g58_patch('public.group_summary(uuid, date, date)', array['round(s.payroll * (fa->>s.company_id::text)::numeric, 2)', 'case when not public.fp_nopay(s.company_id) then round(s.payroll * (fa->>s.company_id::text)::numeric, 2) end']);
  perform public.g58_patch('public.pen_preview(uuid, text, date)', array['return query select * from public.pen_calc(p_emp, p_code, p_on);',
    $q$return query select x.step, x.action, case when not ('pay' = any(public.fp_kinds(c, p_emp))) then x.daily_wage end, case when not ('pay' = any(public.fp_kinds(c, p_emp))) then x.fine end from public.pen_calc(p_emp, p_code, p_on) x;$q$]);
  perform public.g58_patch('public.baseline_compare(uuid, uuid)', array[$q$'cost', cur->'cost'$q$, $q$'cost', case when not public.fp_nopay(pr.company_id) then cur->'cost' end$q$]);
  -- the board's kept reports: by what the reader sees; through a member's private link, without pay in a company that hides it from anyone
  perform public.g58_patch('public.board_reports(uuid, uuid)', array['return public.board_reports_core(p_body, p_id);', 'return case when public.fp_nopay(cid) then public.fp_report(public.board_reports_core(p_body, p_id)) else public.board_reports_core(p_body, p_id) end;']);
  perform public.g58_patch('public.gov_portal_reports(text, uuid)', array['return public.board_reports_core(m.body_id, p_id);',
    $q$return case when exists(select 1 from public.field_privacy f, public.gov_bodies b where b.id = m.body_id and f.company_id = b.company_id and exists(select 1 from jsonb_each_text(f.matrix->'pay') z where z.value <> 'full'))
    then public.fp_report(public.board_reports_core(m.body_id, p_id)) else public.board_reports_core(m.body_id, p_id) end;$q$]);
  -- the forecast goes on without salaries and says so
  perform public.g58_patch('public.pr_cashflow(uuid, integer)', array[E'  if pay = 0 then pay :=', E'  if public.fp_nopay(p_company) then pay := 0; elsif pay = 0 then pay :=', $q$'payroll', round(pay, 2),$q$, $q$'payroll', case when not public.fp_nopay(p_company) then round(pay, 2) end,$q$]);
  perform public.g58_patch('public.project_summary(uuid)', array['coalesce((select round(sum(h.hours * (e.basic', 'case when (select public.fp_nopay(p_company)) then null else coalesce((select round(sum(h.hours * (e.basic',
    E'where h.project_id = p.id), 0)\n    from public.projects p', E'where h.project_id = p.id), 0) end\n    from public.projects p']);
  -- cost of a project without its labour (hours are visible, so labour ÷ hours is a wage)
  perform public.g58_patch('public.project_pnl(uuid)', array[$q$filter (where a.type = 'exp'), 0) ex$q$, $q$filter (where a.type = 'exp' and not ((select public.fp_nopay(p_company)) and public.proj_cost_type(p_company, l.account_code) = 'labor')), 0) ex$q$,
    't.cost_entry is null), 0) un', 't.cost_entry is null and not (select public.fp_nopay(p_company))), 0) un', 'round(h.un, 2), h.hrs', 'case when not (select public.fp_nopay(p_company)) then round(h.un, 2) end, h.hrs']);
  perform public.g58_patch('public.project_budget_vs(uuid)', array['declare p public.projects;', 'declare hid boolean; p public.projects;', '  select coalesce(sum(t.hours * public.emp_hour_cost', '  hid := public.fp_nopay(p.company_id);
  select coalesce(sum(t.hours * public.emp_hour_cost', 't.cost_entry is null;', 't.cost_entry is null and not hid;', $q$a.type = 'exp'$q$, $q$a.type = 'exp' and not (hid and public.proj_cost_type(p.company_id, l.account_code) = 'labor')$q$,
    $q$'unposted_labor', round(un, 2)$q$, $q$'unposted_labor', case when not hid then round(un, 2) end$q$]);
  perform public.g58_patch('public.rd_report(uuid, date, date)', array[$q$a.type = 'exp'$q$, $q$a.type = 'exp' and not ((select public.fp_nopay(p_company)) and public.proj_cost_type(p_company, l.account_code) = 'labor')$q$]);
end $b$;

-- the same question about another member (the jobs write reports for people)
create or replace function public.fp_nopay_of(p_company uuid, p_user uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.field_privacy where company_id = p_company) and coalesce((select public.fp_level_m(m, 'pay') <> 'full' from public.members m where m.company_id = p_company and m.user_id = p_user), true) $$;
revoke all on function public.fp_nopay_of(uuid, uuid) from public, anon, authenticated;
do $b$ begin
  perform public.g58_patch('public.my_report(uuid, text, date, date, uuid, uuid)', array['  return public.report_pick(r ||', '  if public.fp_nopay(p_company) then r := public.fp_report(r); end if;
  return public.report_pick(r ||']);
  perform public.g58_patch('public.report_copy_get(uuid)', array[$q$c.status in ('sent','held') and c.revoked_at is null then c.token end$q$, $q$c.status in ('sent','held') and c.revoked_at is null and not public.fp_nopay(c.company_id) then c.token end$q$,
    $q$'data', c.data,$q$, $q$'data', case when public.fp_nopay(c.company_id) then public.fp_report(c.data) else c.data end,$q$]);
  perform public.g58_patch('public.report_copy_make(uuid, text, date, date, text[], uuid, uuid, text, uuid)', array[$q$  if p_to_kind = 'outsider' then d := d - 'df'$q$,
    $q$  -- 0358: an outside address gets what the person who added it may see
  if public.fp_nopay_of(p_company, case when p_to_kind = 'outsider' then o.created_by else u end) then d := public.fp_report(d); end if;
  if p_to_kind = 'outsider' then d := d - 'df'$q$]);
  perform public.g58_patch('public.kpi_board(uuid)', array['else pf := null; pe := null; v := k.last_value; end if;', 'else pf := null; pe := null; v := k.last_value; end if;
    if public.fp_pay_metric(k.metric) and public.fp_nopay(p_company) then continue; end if;']);
  perform public.g58_patch('public.bpack_data(uuid, date, date)', array['where k.company_id = p_company and k.active)', $q$where k.company_id = p_company and k.active and (not public.fp_pay_metric(k.metric) or not public.fp_nopay(p_company)))$q$]);
  perform public.g58_patch('public.metric_alert_list(uuid)', array['from public.metric_alerts a where a.company_id = p_company)', $q$from public.metric_alerts a where a.company_id = p_company and (not public.fp_pay_metric(a.metric) or not public.fp_nopay(p_company)))$q$]);
  perform public.g58_patch('public.metric_alert_bell(uuid)', array['a.active and a.hit_at is not null', $q$a.active and a.hit_at is not null and (not public.fp_pay_metric(a.metric) or not public.fp_nopay(p_company))$q$]);
  -- a limit moved up and down would find the figure
  perform public.g58_patch('public.metric_alert_save(uuid, uuid, jsonb)', array[$q$  if l is null then raise exception 'اكتب الحد'$q$, $q$  if public.fp_pay_metric(m) then perform public.fp_need(p_company, array['pay']); end if;
  if l is null then raise exception 'اكتب الحد'$q$]);
end $b$;

-- the cost of a production order when the company charges the worker's own wage to it (minutes are visible, so cost ÷ minutes is a wage)
create or replace function public.fp_mfg(p_company uuid, p jsonb) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.fp_nopay(p_company) or (public.supply_cfg(p_company)).labor_basis is distinct from 'wage' then return p; end if;
  if jsonb_typeof(p) = 'array' then return (select coalesce(jsonb_agg(public.fp_mfg(p_company, e.value) order by e.n), '[]') from jsonb_array_elements(p) with ordinality e(value, n)); end if;
  if jsonb_typeof(p) <> 'object' then return p; end if;
  return (select coalesce(jsonb_object_agg(e.key, case when e.key in ('routing','extra','total','unit_cost','scrap_cost','main','outputs','cost','var','actual','eff_var','spend_var','total_var','eff','spend','last_unit','totals','labor_cost','total_cost','unit_extra','fg_value') then 'null'::jsonb
    when jsonb_typeof(e.value) in ('array','object') then public.fp_mfg(p_company, e.value) else e.value end), '{}') from jsonb_each(p) e);
end $$;
revoke all on function public.fp_mfg(uuid, jsonb) from public, anon, authenticated;
do $b$ declare x record; src text; o text; begin
  for x in select * from (values ('mo_complete', 'jsonb_build_object\(''material''', 'o.company_id'), ('mo_receive', 'jsonb_build_object\(''receipt''', 'o.company_id'), ('mfg_variance', 'coalesce\(\(select jsonb_agg', 'p_company'),
      ('std_variance', 'jsonb_build_object\(''rows''', 'p_company'), ('bom_cost', 'r \|\| jsonb_build_object', 'p_company'),
      ('mo_exec_view', 'jsonb_build_object\(''order''', 'o.company_id')) v(fn, pat, co) loop
    select pg_get_functiondef(oid) into src from pg_proc where pronamespace = 'public'::regnamespace and proname = x.fn;
    o := regexp_replace(src, 'return (' || x.pat || '[^;]*);', 'return public.fp_mfg(' || x.co || ', \1);');
    if o = src then raise exception '0358: % not patched', x.fn; end if;
    execute o;
  end loop;
end $b$;

/* ================= 5c. another account: nobody opens for someone else, or for a second account of his own, what he may not see ================= */
-- a permission that opens other people's records or pay figures
create or replace function public.fp_reach_perms() returns text[] language sql immutable set search_path = public as $$
  select array['hr_emp','hr_pay','hr_pay_prep','payroll','hr_disc','hr_recruit','hr_att','hr_att_edit','proj','reports','dash'] $$;
-- what a member can reach, kind by kind (0 when he reaches nobody's record but his own)
create or replace function public.fp_sees_m(m public.members) returns int[] language sql stable security definer set search_path = public as $$
  select case when m.role is null then '{0,0,0}'::int[]
    when array[m.role] || coalesce(m.extra_roles, '{}') && array['owner','admin','hr','finance'] or exists(select 1 from unnest(public.fp_reach_perms()) p where public.fp_perm(m, p))
    then array[public.fp_rank(public.fp_level_m(m, 'id')), public.fp_rank(public.fp_level_m(m, 'iban')), public.fp_rank(public.fp_level_m(m, 'pay'))] else '{0,0,0}'::int[] end $$;
create or replace function public.fp_sees(p_company uuid, p_user uuid) returns int[] language sql stable security definer set search_path = public as $$
  select case when not exists(select 1 from public.fp_my_hidden() h where h.c = p_company) then null else coalesce((select public.fp_sees_m(m) from public.members m where m.company_id = p_company and m.user_id = p_user), '{0,0,0}'::int[]) end $$;
create or replace function public.fp_no_wider() returns void language plpgsql immutable set search_path = public as $$
begin raise exception 'أخفى المالك عنك بيانات للموظفين، فلا تفتح لغيرك ما لا تراه. هذه الخطوة للمالك أو لمن يرى كل البيانات' using errcode = '42501'; end $$;
-- after a change of someone's access by a person with something hidden: no kind rose above what that person sees
create or replace function public.fp_access_need(p_company uuid, p_user uuid, p_before int[]) returns void language plpgsql stable security definer set search_path = public as $$
declare a int[]; ks text[] := array['id','iban','pay']; i int;
begin
  if p_before is null then return; end if;                      -- nothing is hidden from the caller
  select public.fp_sees_m(m) into a from public.members m where m.company_id = p_company and m.user_id = p_user;
  for i in 1..3 loop if coalesce(a[i], 0) > p_before[i] and a[i] > public.fp_rank(public.fp_level(p_company, ks[i])) then perform public.fp_no_wider(); end if; end loop;
end $$;
-- making a login for an employee, or a new password for it, opens that employee's own record
create or replace function public.fp_link_need(p_company uuid) returns void language plpgsql stable security definer set search_path = public as $$
begin if exists(select 1 from public.fp_my_hidden() h where h.c = p_company) then perform public.fp_no_wider(); end if; end $$;
create or replace function public.fp_access_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare m public.members; o public.members; n int[]; b int[] := '{0,0,0}'; ks text[] := array['id','iban','pay']; i int;
begin
  if (select auth.uid()) is null or not exists(select 1 from public.fp_my_hidden() h where h.c = new.company_id) then return new; end if;
  if tg_op = 'UPDATE' and tg_table_name = 'members' then o := old; end if;
  if new.employee_id is not null and (tg_op = 'INSERT' or tg_table_name = 'invites' or new.employee_id is distinct from old.employee_id) then perform public.fp_no_wider(); end if;
  if tg_table_name = 'invites' then m.company_id := new.company_id; m.role := new.role; else m := new; if tg_op = 'UPDATE' then b := public.fp_sees_m(o); end if; end if;
  n := public.fp_sees_m(m);
  for i in 1..3 loop if n[i] > b[i] and n[i] > public.fp_rank(public.fp_level(new.company_id, ks[i])) then perform public.fp_no_wider(); end if; end loop;
  return new;
end $$;
drop trigger if exists fp_access_guard on public.members;
create trigger fp_access_guard before insert or update of company_id, user_id, role, extra_roles, employee_id, branches on public.members for each row execute function public.fp_access_guard();
drop trigger if exists fp_access_guard on public.invites;
create trigger fp_access_guard before insert or update of company_id, role, employee_id, email on public.invites for each row execute function public.fp_access_guard();
-- an invitation written earlier counts by what its writer sees on the day it is accepted
create or replace function public.fp_invite_ok(i public.invites) returns boolean language plpgsql stable security definer set search_path = public as $$
declare w public.members; m public.members; n int[]; ks text[] := array['id','iban','pay']; k int; hid boolean := false;
begin
  if not exists(select 1 from public.field_privacy where company_id = i.company_id) then return true; end if;
  select * into w from public.members where company_id = i.company_id and user_id = i.created_by;
  m.company_id := i.company_id; m.role := i.role; n := public.fp_sees_m(m);
  for k in 1..3 loop
    hid := hid or public.fp_level_m(w, ks[k]) <> 'full' or w.role is null;
    if n[k] > (case when w.role is null then 0 else public.fp_rank(public.fp_level_m(w, ks[k])) end) then return false; end if;
  end loop;
  return not (hid and i.employee_id is not null);
end $$;
revoke all on function public.fp_reach_perms(), public.fp_sees_m(public.members), public.fp_sees(uuid, uuid), public.fp_no_wider(), public.fp_access_need(uuid, uuid, int[]), public.fp_link_need(uuid),
  public.fp_access_guard(), public.fp_invite_ok(public.invites) from public, anon, authenticated;
do $b$ declare f text; g record; src text; begin
  perform public.g58_patch('public.accept_invite(text)', array['  insert into public.members(company_id', $q$  if not public.fp_invite_ok(i) then raise exception 'هذه الدعوة تفتح بيانات أخفاها المالك عمن أرسلها: اطلب من المالك دعوة جديدة' using errcode = '42501'; end if;
  insert into public.members(company_id$q$]);
  foreach f in array array['set_member_access','cr_apply','dept_delegate_set','dept_delegate_until','member_branches_set','member_branch_strict_set','member_grant_set'] loop
    select oid::regprocedure::text fn, pg_get_functiondef(oid) d into g from pg_proc where pronamespace = 'public'::regnamespace and proname = f;
    src := g.d;
    if src !~ E'\ndeclare ' then src := replace(src, E'\nbegin\n', E'\ndeclare fp0 int[] := public.fp_sees(p_company, p_user);\nbegin\n'); else src := regexp_replace(src, E'\ndeclare ', E'\ndeclare fp0 int[] := public.fp_sees(p_company, p_user); '); end if;
    if src !~ 'fp0' or src !~ E'\nend \\$function\\$\\s*$' then raise exception '0358: % not patched', f; end if;
    execute regexp_replace(src, E'\nend \\$function\\$\\s*$', E'\n  perform public.fp_access_need(p_company, p_user, fp0);   -- 0358\nend \$function\$');
  end loop;
  -- the defaults of a job: judged for a person of that job with nothing of his own
  perform public.g58_patch('public.set_finance_permission(uuid, text, text, boolean)', array['  if p_allowed then insert', $q$  if p_allowed and p_perm = any(public.fp_reach_perms()) and exists(select 1 from public.fp_my_hidden() h where h.c = p_company) then perform public.fp_no_wider(); end if;
  if p_allowed then insert$q$]);
  perform public.g58_gate('public.reset_staff_password(uuid, uuid, text)', '');
  perform public.g58_gate('public.staff_login_prepare(uuid, uuid, text)', '');
end $b$;
drop function public.g58_patch(regprocedure, text[]);
drop function public.g58_gate(regprocedure, text);
-- a membership belongs to the person who got it: its account and company never change (another person's membership would bring his record)
create or replace function public.fp_member_fixed() returns trigger language plpgsql set search_path = public as $$
begin
  if auth.uid() is not null then raise exception 'لا يُنقل حساب من شخص إلى آخر: أضف المستخدم من صفحة المستخدمين' using errcode = '42501'; end if;
  return new;
end $$;
revoke all on function public.fp_member_fixed() from public, anon, authenticated;
drop trigger if exists fp_member_fixed on public.members;
create trigger fp_member_fixed before update of user_id, company_id on public.members for each row
  when (new.user_id is distinct from old.user_id or new.company_id is distinct from old.company_id) execute function public.fp_member_fixed();
-- an employee, or anything of his, never changes company by hand (the group transfer makes a new record)
create or replace function public.fp_company_fixed() returns trigger language plpgsql set search_path = public as $$
begin
  if new.company_id is distinct from old.company_id and current_user in ('authenticated', 'anon') then raise exception 'لا يُنقل السجل بين المنشآت من هنا' using errcode = '42501'; end if;
  return new;
end $$;
revoke all on function public.fp_company_fixed() from public, anon, authenticated;
do $b$ declare t text; begin
  for t in select jsonb_object_keys(public.fp_spec()) loop
    execute format('drop trigger if exists fp_company_fixed on public.%I', t);
    execute format('create trigger fp_company_fixed before update of company_id on public.%I for each row execute function public.fp_company_fixed()', t);
  end loop;
end $b$;

-- a refused value inside a definer function used to answer with «Failing row contains (…)», the whole employee record: the sentence stays, the
-- record does not go out
do $b$ declare f regprocedure; src text; begin
  for f in select oid::regprocedure from pg_proc where pronamespace = 'public'::regnamespace and proname in ('update_employees','expat_set','nit_cat_set','license_req_set','rehire_set','transfer_save','probation_decide',
      'welcome_emp_set','establishment_assign','salary_change','offer_hire','hire_candidate','import_employees','group_transfer') loop
    src := pg_get_functiondef(f);
    if src !~ E'\nend \\$function\\$\\s*$' then raise exception '0358: end not found in %', f; end if;
    execute regexp_replace(src, E'\nend \\$function\\$\\s*$', E'\nexception when check_violation or not_null_violation then raise exception using message = sqlerrm, errcode = sqlstate;   -- 0358: without the row\nend \$function\$');
  end loop;
end $b$;

/* ================= 6. the company's layout of the body of invoices and letters ================= */
-- companies.doc_layouts = {"invoice": {on, blocks: [{k, x, y, w, h, on, ar, en}], cols, size}, "letter": {…}}: millimetres inside the page margins
-- (186 × 273). The same rules as priv58pure.js dlClean / dlIssues: required parts are always on and never under their smallest size, nothing
-- lies on or beside something it would hide. No layout = Waad's standard sheet.
alter table public.companies add column if not exists doc_layouts jsonb not null default '{}'::jsonb;
create or replace function public.doc_layout_clean(p_kind text, p jsonb) returns jsonb language plpgsql immutable set search_path = public as $$
declare def jsonb; b jsonb; out jsonb := '[]'; k text; d jsonb; x int; y int; w int; h int; is_on boolean; a jsonb; c jsonb;
begin
  def := case p_kind when 'invoice' then '{"logo":[15,10,0],"seller":[60,15,1],"title":[45,10,1],"info":[60,15,1],"buyer":[60,15,1],"items":[140,30,1],"qr":[30,35,1],"totals":[75,25,1],"note":[30,5,0],"bank":[60,5,0],"sign":[30,15,0],"stamp":[25,15,0],"t1":[20,5,0],"t2":[20,5,0],"t3":[20,5,0]}'::jsonb
    when 'letter' then '{"logo":[15,10,0],"company":[50,10,0],"meta":[45,15,1],"title":[60,10,1],"to":[60,5,1],"body":[120,40,1],"sign":[50,20,0],"qr":[30,30,1],"stamp":[25,25,0],"foot":[60,10,0],"t1":[20,5,0]}'::jsonb end;
  if def is null then raise exception 'مستند غير معروف'; end if;
  if jsonb_typeof(p) is distinct from 'object' or jsonb_typeof(p->'blocks') is distinct from 'array' or jsonb_array_length(p->'blocks') > 30 then raise exception 'التصميم غير صحيح'; end if;
  for b in select value from jsonb_array_elements(p->'blocks') loop
    k := b->>'k'; d := def->k;
    if d is null or exists(select 1 from jsonb_array_elements(out) o where o->>'k' = k) then raise exception 'التصميم غير صحيح'; end if;
    if coalesce(b->>'x', '') !~ '^[0-9]{1,3}$' or coalesce(b->>'y', '') !~ '^[0-9]{1,3}$' or coalesce(b->>'w', '') !~ '^[0-9]{1,3}$' or coalesce(b->>'h', '') !~ '^[0-9]{1,3}$' then raise exception 'التصميم غير صحيح'; end if;
    x := (b->>'x')::int; y := (b->>'y')::int; w := (b->>'w')::int; h := (b->>'h')::int; is_on := coalesce((b->>'on') = 'true', false);
    if (d->>2) = '1' and not is_on then raise exception 'بيان نظامي في المستند لا يُخفى'; end if;
    if w < (d->>0)::int or h < (d->>1)::int then raise exception 'جزء من التصميم أصغر من أن يُقرأ'; end if;
    if x + w > 186 or y + h > 273 then raise exception 'جزء من التصميم خارج الصفحة'; end if;
    out := out || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('k', k, 'x', x, 'y', y, 'w', w, 'h', h, 'on', is_on, 'ar', case when k ~ '^t[0-9]$' then left(coalesce(b->>'ar', ''), 600) end, 'en', case when k ~ '^t[0-9]$' then left(coalesce(b->>'en', ''), 600) end)));
  end loop;
  if exists(select 1 from jsonb_each(def) e where e.value->>2 = '1' and not exists(select 1 from jsonb_array_elements(out) o where o->>'k' = e.key)) then raise exception 'بيان نظامي في المستند لا يُخفى'; end if;
  for a in select value from jsonb_array_elements(out) where value->>'on' = 'true' loop
    for c in select value from jsonb_array_elements(out) where value->>'on' = 'true' and value->>'k' > a->>'k' loop
      if (a->>'y')::int < (c->>'y')::int + (c->>'h')::int and (c->>'y')::int < (a->>'y')::int + (a->>'h')::int
         and ('items' in (a->>'k', c->>'k') or ((a->>'x')::int < (c->>'x')::int + (c->>'w')::int and (c->>'x')::int < (a->>'x')::int + (a->>'w')::int)) then
        raise exception 'جزآن من التصميم فوق بعضهما، أو جزء بجانب جدول البنود'; end if;
    end loop;
  end loop;
  return jsonb_build_object('on', coalesce((p->>'on') = 'true', false), 'blocks', out, 'size', case when p->>'size' in ('9','10','11') then (p->>'size')::int else 10 end)
    || case when p_kind = 'invoice' then jsonb_build_object('cols', jsonb_build_object('code', coalesce(p->'cols'->>'code' = 'true', false), 'total', coalesce(p->'cols'->>'total' <> 'false', true))) else '{}'::jsonb end;
end $$;
revoke all on function public.doc_layout_clean(text, jsonb) from public, anon, authenticated;
-- null = back to the standard sheet
create or replace function public.doc_layout_set(p_company uuid, p_kind text, p_layout jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare r jsonb;
begin
  if not coalesce(public.has_role(p_company, case when p_kind = 'letter' then array['owner','admin','hr'] else array['owner','admin','finance'] end), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_kind is null or p_kind not in ('invoice','letter') then raise exception 'مستند غير معروف'; end if;
  perform public.ro_check(p_company);
  perform set_config('waad.doc_layout', 'on', true);
  update public.companies set doc_layouts = case when p_layout is null or p_layout = 'null'::jsonb then doc_layouts - p_kind else doc_layouts || jsonb_build_object(p_kind, public.doc_layout_clean(p_kind, p_layout)) end
   where id = p_company returning doc_layouts into r;
  perform set_config('waad.doc_layout', '', true);
  return r;
end $$;
revoke all on function public.doc_layout_set(uuid, text, jsonb) from public, anon;
grant execute on function public.doc_layout_set(uuid, text, jsonb) to authenticated;
-- written by the function above only (an owner may otherwise update his company's row directly)
create or replace function public.doc_layouts_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if auth.uid() is not null and coalesce(current_setting('waad.doc_layout', true), '') <> 'on' and coalesce(current_setting('waad.sandbox', true), '') <> 'on' then
    if tg_op = 'INSERT' then new.doc_layouts := '{}'; elsif new.doc_layouts is distinct from old.doc_layouts then raise exception 'التصميم يُحفظ من شاشته' using errcode = '42501'; end if;
  end if;
  return new;
end $$;
revoke all on function public.doc_layouts_guard() from public, anon, authenticated;
drop trigger if exists doc_layouts_guard on public.companies;
create trigger doc_layouts_guard before insert or update of doc_layouts on public.companies for each row execute function public.doc_layouts_guard();

/* ================= 7. an address or a number changed by someone from whom pay is hidden ================= */
-- payslips (and reports) go to the e-mail in the employee file; a letter's private link, a login or a job offer goes to the phone. When one of them is
-- written by a person from whom pay is hidden, nothing with pay goes to it until the owner, someone who sees pay, or the employee himself says it is right.
-- A candidate has no account and is entered by the recruiter: only a change of what was already there waits. No setting in the company = no row here, ever.
create table if not exists public.mail_holds (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid references public.employees(id) on delete cascade,
  candidate_id uuid references public.candidates(id) on delete cascade,
  kind text not null default 'email' check (kind in ('email','phone')),
  email text not null, old_email text,                              -- the address, or the number, as it is compared (fp_contact)
  by_user uuid default auth.uid(), by_name text, at timestamptz not null default now(),
  check ((employee_id is null) <> (candidate_id is null)));
create unique index if not exists mail_holds_emp on public.mail_holds(employee_id, kind) where employee_id is not null;
create unique index if not exists mail_holds_cand on public.mail_holds(candidate_id, kind) where candidate_id is not null;
create index if not exists mail_holds_company on public.mail_holds(company_id);
alter table public.mail_holds enable row level security;
revoke all on public.mail_holds from anon, authenticated;           -- read and answered through the functions below
drop trigger if exists a0_ro_guard on public.mail_holds;
create trigger a0_ro_guard before insert or update or delete on public.mail_holds for each row execute function public.ro_guard();
-- one way of writing an address or a number: 0551234567, 966551234567 and +966 55 123 4567 are the same
create or replace function public.fp_contact(p_kind text, p text) returns text language sql immutable set search_path = public as $$
  select case when p_kind = 'email' then nullif(lower(btrim(p)), '')
              else nullif(regexp_replace(regexp_replace(translate(coalesce(p, ''), '٠١٢٣٤٥٦٧٨٩', '0123456789'), '\D', '', 'g'), '^(00)?(966)?0*', ''), '') end $$;
revoke all on function public.fp_contact(text, text) from public, anon, authenticated;
create or replace function public.mail_hold_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare k text; o text; n text; cand boolean := tg_table_name = 'candidates'; jn jsonb := to_jsonb(new); jo jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) end; wait_ boolean;
begin
  foreach k in array array['email','phone'] loop
    o := public.fp_contact(k, jo->>k); n := public.fp_contact(k, jn->>k);
    continue when n is not distinct from o;
    wait_ := (select auth.uid()) is not null and n is not null and public.fp_nopay(new.company_id);
    if wait_ and cand then wait_ := o is not null;
    elsif wait_ then wait_ := new.id not in (select public.my_emp_ids())
      -- what the employee himself asked for in an update request
      and not exists(select 1 from public.requests q join public.members m on m.company_id = q.company_id and m.employee_id = q.employee_id and m.user_id = q.created_by
                      where q.employee_id = new.id and q.kind = 'update' and public.fp_contact(k, q.payload->>k) = n); end if;
    if not wait_ then delete from public.mail_holds where kind = k and case when cand then candidate_id = new.id else employee_id = new.id end;
    else
      update public.mail_holds set email = n, by_user = (select auth.uid()), by_name = public.signer_name(new.company_id), at = now() where kind = k and case when cand then candidate_id = new.id else employee_id = new.id end;
      if not found then insert into public.mail_holds(employee_id, candidate_id, company_id, kind, email, old_email, by_user, by_name)
        values (case when not cand then new.id end, case when cand then new.id end, new.company_id, k, n, o, (select auth.uid()), public.signer_name(new.company_id)); end if;
    end if;
  end loop;
  return null;
end $$;
revoke all on function public.mail_hold_trg() from public, anon, authenticated;
drop trigger if exists zz_mail_hold on public.employees;
create trigger zz_mail_hold after insert or update of email, phone on public.employees for each row execute function public.mail_hold_trg();
drop trigger if exists zz_mail_hold on public.candidates;
create trigger zz_mail_hold after update of email, phone on public.candidates for each row execute function public.mail_hold_trg();
-- the address, or nothing while it waits
create or replace function public.fp_mail(p_emp uuid, p_email text) returns text language sql stable security definer set search_path = public as $$
  select case when exists(select 1 from public.mail_holds h where h.employee_id = p_emp and h.kind = 'email' and h.email = lower(btrim(p_email))) then null else p_email end $$;
revoke all on function public.fp_mail(uuid, text) from public, anon, authenticated;
-- before a private link, a login or an offer is sent from the user's own phone or mailbox: which of the two must be left out, because it waits for a
-- yes or is not what the file says now (a letter keeps the number of the day it was written). {} = both may be used; always {} without the setting.
create or replace function public.contact_check(p_company uuid, p_emp uuid, p_phone text, p_email text) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare ph text; em text; found_ boolean := false; r jsonb := '{}'; k text; v text;
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_emp is null or not public.fp_pay_set(p_company) then return r; end if;
  select e.phone, e.email, true into ph, em, found_ from public.employees e where e.id = p_emp and e.company_id = p_company
     and (e.id in (select public.my_emp_ids()) or public.has_role(p_company, array['owner','admin','hr','finance']) and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id)));
  if not coalesce(found_, false) then select c.phone, c.email, true into ph, em, found_ from public.candidates c where c.id = p_emp and c.company_id = p_company and public.has_role(p_company, array['owner','admin','hr']); end if;
  foreach k in array array['phone','email'] loop
    v := public.fp_contact(k, case k when 'phone' then p_phone else p_email end);
    if v is not null and (not coalesce(found_, false) or v is distinct from public.fp_contact(k, case k when 'phone' then ph else em end)
        or exists(select 1 from public.mail_holds h where p_emp in (h.employee_id, h.candidate_id) and h.kind = k and h.email = v)) then r := r || jsonb_build_object(k, true); end if;
  end loop;
  return r;
end $$;
revoke all on function public.contact_check(uuid, uuid, text, text) from public, anon;
grant execute on function public.contact_check(uuid, uuid, text, text) to authenticated;
-- one line for each person: the address and the number that wait
create or replace function public.mail_holds_list(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare boss boolean := coalesce(public.has_role(p_company, array['owner','admin','hr','finance']), false) and not public.fp_nopay(p_company); me uuid := public.my_employee(p_company);
begin
  return coalesce((select jsonb_agg(z.j order by z.at desc) from (
    select max(h.at) at, jsonb_build_object('emp', coalesce(h.employee_id, h.candidate_id), 'mine', h.employee_id is not null and h.employee_id is not distinct from me, 'at', max(h.at),
        'email', max(h.email) filter (where h.kind = 'email'), 'phone', max(h.email) filter (where h.kind = 'phone'))
      || case when boss then jsonb_build_object('cand', h.candidate_id is not null, 'name', coalesce(max(e.full_name), max(c.full_name)), 'no', max(e.emp_no),
        'old', max(h.old_email) filter (where h.kind = 'email'), 'old_phone', max(h.old_email) filter (where h.kind = 'phone'), 'by', string_agg(distinct h.by_name, '، ')) else '{}' end j
      from public.mail_holds h left join public.employees e on e.id = h.employee_id left join public.candidates c on c.id = h.candidate_id
     where h.company_id = p_company and case when not boss then coalesce(h.employee_id = me, false) else h.candidate_id is not null or p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, h.employee_id) end
     group by h.employee_id, h.candidate_id) z), '[]');
end $$;
-- p_seen = the address and number that were on the screen: one changed again meanwhile is not confirmed unseen
create or replace function public.mail_hold_ok(p_emp uuid, p_seen text[] default null) returns void language plpgsql security definer set search_path = public as $$
declare h public.mail_holds; run record; n int := 0;
begin
  for h in select * from public.mail_holds where p_emp in (employee_id, candidate_id) order by kind for update loop
    n := n + 1;
    if not (coalesce(h.employee_id = public.my_employee(h.company_id), false)
       or (coalesce(public.has_role(h.company_id, array['owner','admin','hr','finance']), false) and not public.fp_nopay(h.company_id) and h.by_user is distinct from (select auth.uid())
           and (h.candidate_id is not null or h.company_id in (select public.unscoped_cos()) or public.emp_branch_ok(h.company_id, p_emp)))) then raise exception 'يؤكده الموظف من حسابه، أو المالك، أو من يرى الأجور' using errcode = '42501'; end if;
    if p_seen is not null and not (h.email = any(p_seen)) then raise exception 'تغيّر البريد أو الجوال بعد فتح القائمة. حدّث الصفحة وراجعه'; end if;
    delete from public.mail_holds where id = h.id;
    insert into public.access_log(company_id, user_id, actor_name, kind, employee_id, ref, label)
    values (h.company_id, (select auth.uid()), left(public.signer_name(h.company_id), 120), 'security', h.employee_id, 'mail_ok', left(case when h.kind = 'phone' then 'تأكيد رقم الجوال: ' else 'تأكيد بريد قسائم الراتب: ' end || h.email, 150));
    -- payslips that would have gone by themselves in the meantime
    if h.kind = 'email' and h.employee_id is not null and exists(select 1 from public.companies where id = h.company_id and payslip_auto_mail) then
      for run in select r.id from public.payroll_runs r where r.company_id = h.company_id and r.status in ('approved','paid') and coalesce(r.approved_at, r.paid_at) >= h.at loop perform public.payslip_queue_x(run.id, array[p_emp]); end loop;
    end if;
  end loop;
  if n = 0 then raise exception 'لا يوجد بريد أو رقم بانتظار التأكيد'; end if;
end $$;
revoke all on function public.mail_holds_list(uuid), public.mail_hold_ok(uuid, text[]) from public, anon;
grant execute on function public.mail_holds_list(uuid), public.mail_hold_ok(uuid, text[]) to authenticated;
do $b$ declare f text; src text; n int := 0; begin
  -- every place that writes to that address with pay in it: at the queue, and again when it leaves
  foreach f in array array['payslip_queue_x','report_copy_make','reports_due','approval_reminders_due'] loop
    select pg_get_functiondef(oid) into src from pg_proc where pronamespace = 'public'::regnamespace and proname = f;
    if src !~ '\me\.email\M' then raise exception '0358: no e-mail in %', f; end if;
    execute regexp_replace(src, '\me\.email\M', 'public.fp_mail(e.id, e.email)', 'g');
  end loop;
  select pg_get_functiondef(oid) into src from pg_proc where pronamespace = 'public'::regnamespace and proname = 'payslip_mail_due';
  if position('join public.employees e on e.id = (o.payload->>''emp'')::uuid' in src) = 0 then raise exception '0358: payslip_mail_due'; end if;
  execute replace(src, 'join public.employees e on e.id = (o.payload->>''emp'')::uuid', 'join public.employees e on e.id = (o.payload->>''emp'')::uuid and public.fp_mail(e.id, o.to_email) is not null');
  select pg_get_functiondef(oid) into src from pg_proc where pronamespace = 'public'::regnamespace and proname = 'payslip_mail_list';
  if position('''email'', nullif(btrim(e.email), ''''),' in src) = 0 then raise exception '0358: payslip_mail_list'; end if;
  execute replace(src, '''email'', nullif(btrim(e.email), ''''),', '''email'', nullif(btrim(e.email), ''''), ''held'', public.fp_mail(e.id, e.email) is null and nullif(btrim(e.email), '''') is not null,');
end $b$;

/* ================= 8. a payroll figure kept somewhere else: goals, key results, scorecard, quarterly reviews, risk indicators, SWOT ================= */
-- which payroll figures were copied out of a payroll measure, and until when a goal measured pay. The company that hides nothing keeps them as before;
-- the day the owner hides pay they are cleared, because they stand where everyone reads. Read by nobody: only the functions below use it.
create table if not exists public.fp_pay_copies (
  kind text not null check (kind in ('kr','kpi','kri')), ref uuid not null,
  company_id uuid not null references public.companies(id) on delete cascade,
  value numeric, until timestamptz not null default now(), primary key (kind, ref));
create index if not exists fp_pay_copies_company on public.fp_pay_copies(company_id);
alter table public.fp_pay_copies enable row level security;
revoke all on public.fp_pay_copies from anon, authenticated;
drop trigger if exists a0_ro_guard on public.fp_pay_copies;
create trigger a0_ro_guard before insert or update or delete on public.fp_pay_copies for each row execute function public.ro_guard();
-- every reading remembers whether it measured pay when it was taken: only those are ever cleared, never a goal's other history
alter table public.kpi_values add column if not exists pay boolean not null default false;
alter table public.grc_kri_values add column if not exists pay boolean not null default false;
create or replace function public.fp_reading_mark() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'kpi_values' then new.pay := coalesce((select public.fp_pay_metric(k.metric) from public.kpi_lib k where k.id = new.kpi_id), false);
  else new.pay := coalesce((select public.fp_pay_metric(k.metric) from public.grc_kris k where k.id = new.kri_id), false); end if;
  if tg_op = 'UPDATE' and new.value is not distinct from old.value then new.pay := new.pay or old.pay; end if;   -- the same figure stays what it was
  return new;
end $$;
revoke all on function public.fp_reading_mark() from public, anon, authenticated;
update public.kpi_values v set pay = true from public.kpi_lib k where k.id = v.kpi_id and public.fp_pay_metric(k.metric);      -- taken before this column existed
update public.grc_kri_values v set pay = true from public.grc_kris k where k.id = v.kri_id and public.fp_pay_metric(k.metric);
drop trigger if exists fp_reading_mark on public.kpi_values;
create trigger fp_reading_mark before insert or update on public.kpi_values for each row execute function public.fp_reading_mark();
drop trigger if exists fp_reading_mark on public.grc_kri_values;
create trigger fp_reading_mark before insert or update on public.grc_kri_values for each row execute function public.fp_reading_mark();
create or replace function public.fp_pay_clear(p_company uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  update public.okr_key_results r set current = r.start_value, updated_at = now() where r.company_id = p_company and r.current <> r.start_value
     and (exists(select 1 from public.fp_pay_copies c where c.kind = 'kr' and c.ref = r.id and c.value = r.current)
       or exists(select 1 from public.kpi_lib k where k.kr_id = r.id and k.company_id = p_company and public.fp_pay_metric(k.metric) and k.last_value = r.current));
  delete from public.kpi_values v using public.kpi_lib k where v.company_id = p_company and v.pay and k.id = v.kpi_id and not public.fp_pay_metric(k.metric);
  update public.kpi_lib k set last_value = null, last_at = null from public.fp_pay_copies c where k.company_id = p_company and c.kind = 'kpi' and c.ref = k.id and not public.fp_pay_metric(k.metric) and k.last_at <= c.until;
  delete from public.grc_kri_values v using public.grc_kris k where v.company_id = p_company and v.pay and k.id = v.kri_id and not public.fp_pay_metric(k.metric);
  update public.grc_kris k set last_value = null, last_level = null, last_at = null from public.fp_pay_copies c where k.company_id = p_company and c.kind = 'kri' and c.ref = k.id and not public.fp_pay_metric(k.metric) and k.last_at <= c.until;
  delete from public.fp_pay_copies where company_id = p_company;
end $$;
revoke all on function public.fp_pay_clear(uuid) from public, anon, authenticated;
-- a goal or a risk indicator that measures pay is written only by someone who sees pay, whatever way it is written (its target against «met» would find the
-- figure); when it stops measuring pay, or measures another department or branch, what it had read goes away
create or replace function public.fp_metric_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare o jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) - array['last_value','last_level','last_at'] end; n jsonb := to_jsonb(new) - array['last_value','last_level','last_at']; was boolean; is_ boolean := public.fp_pay_metric(new.metric);
begin
  if tg_op = 'UPDATE' and o = n then return new; end if;                         -- a new reading, not a new definition
  was := tg_op = 'UPDATE' and public.fp_pay_metric(o->>'metric');
  if not (was or is_) then return new; end if;
  if (select auth.uid()) is not null then perform public.fp_need(new.company_id, array['pay']); end if;
  if was and (new.metric is distinct from o->>'metric' or n->>'branch_id' is distinct from o->>'branch_id' or n->>'dept_id' is distinct from o->>'dept_id') then
    if public.fp_pay_set(new.company_id) then
      new.last_value := null; new.last_at := null;
      if tg_table_name = 'kpi_lib' then delete from public.kpi_values where kpi_id = new.id and pay;
      else new.last_level := null; delete from public.grc_kri_values where kri_id = new.id and pay; end if;
    elsif not is_ then
      insert into public.fp_pay_copies(kind, ref, company_id, until) values (case tg_table_name when 'kpi_lib' then 'kpi' else 'kri' end, new.id, new.company_id, now()) on conflict (kind, ref) do update set until = excluded.until;
    end if;
  end if;
  return new;
end $$;
revoke all on function public.fp_metric_guard() from public, anon, authenticated;
drop trigger if exists fp_metric_guard on public.kpi_lib;
create trigger fp_metric_guard before insert or update on public.kpi_lib for each row execute function public.fp_metric_guard();
drop trigger if exists fp_metric_guard on public.grc_kris;
create trigger fp_metric_guard before insert or update on public.grc_kris for each row execute function public.fp_metric_guard();
do $b$ declare x record; src text; begin
  for x in select * from (values
    ('public.kpi_goal_save(uuid, uuid, jsonb)', $q$  if nullif(p->>'target', '') is null then raise$q$,
     $q$  if public.fp_pay_metric(m) or exists(select 1 from public.kpi_lib k0 where k0.id = p_id and k0.company_id = p_company and public.fp_pay_metric(k0.metric)) then perform public.fp_need(p_company, array['pay']); end if;   -- 0358
  if nullif(p->>'target', '') is null then raise$q$),
    -- a key result is read by the whole company: where pay is hidden from anyone, a payroll figure is not copied into it
    ('public.kpi_refresh(uuid)', $q$    if k.kr_id is not null then update$q$,
     $q$    if k.kr_id is not null and public.fp_pay_metric(k.metric) then
      if public.fp_pay_set(p_company) then n := n + 1; continue; end if;
      insert into public.fp_pay_copies(kind, ref, company_id, value) values ('kr', k.kr_id, p_company, v) on conflict (kind, ref) do update set value = excluded.value, until = now();
    end if;
    if k.kr_id is not null then update$q$),
    ('public.strat_view(uuid)', $q$from public.kpi_lib k where k.id = o.kpi_id)$q$,
     $q$from (select k0.name, k0.target, k0.direction, k0.unit, case when not (public.fp_pay_metric(k0.metric) and public.fp_nopay(p.company_id)) then k0.last_value end last_value from public.kpi_lib k0 where k0.id = o.kpi_id) k)$q$),
    ('public.bsc_data(uuid)', $q$'name', k.name, 'value', k.last_value$q$, $q$'name', k.name, 'metric', k.metric, 'value', k.last_value$q$),
    ('public.bsc_view(uuid)', 'return public.bsc_data(p_company);', 'return case when public.fp_nopay(p_company) then public.fp_report(public.bsc_data(p_company)) else public.bsc_data(p_company) end;'),
    ('public.report_push_due()', $q$ or m.user_id = any(a.users))$q$, $q$ or m.user_id = any(a.users)) and not (public.fp_pay_metric(a.metric) and public.fp_nopay_of(a.company_id, m.user_id))$q$)) v(fn, a, b) loop
    src := pg_get_functiondef(x.fn::regprocedure);
    if position(x.a in src) = 0 then raise exception '0358: % has changed', x.fn; end if;
    execute replace(src, x.a, x.b);
  end loop;
end $b$;
do $b$ declare src text := pg_get_functiondef('public.swot_board(uuid)'::regprocedure); o text; begin
  o := regexp_replace(src, 'return (jsonb_build_object\(''manage''.*);\s*\nend', E'return case when public.fp_nopay(p_company) then public.fp_report(\\1) else \\1 end;\nend');
  if o = src then raise exception '0358: swot_board has changed'; end if;
  execute o;
end $b$;
-- what was copied before this migration
insert into public.fp_pay_copies(kind, ref, company_id, value)
  select distinct on (k.kr_id) 'kr', k.kr_id, k.company_id, k.last_value from public.kpi_lib k join public.okr_key_results r on r.id = k.kr_id and r.current = k.last_value where public.fp_pay_metric(k.metric) order by k.kr_id, k.last_at desc on conflict do nothing;
insert into public.fp_pay_copies(kind, ref, company_id, until)
  select case l.entity when 'kpi_lib' then 'kpi' else 'kri' end, (l.entity_id)::uuid, l.company_id, max(l.at) from public.audit_log l join public.companies c on c.id = l.company_id
   where l.entity in ('kpi_lib','grc_kris') and l.action = 'update' and public.fp_pay_metric(l.data->'old'->>'metric') and not public.fp_pay_metric(l.data->'new'->>'metric') group by 1, 2, 3 on conflict do nothing;
