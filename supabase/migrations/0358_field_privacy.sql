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

-- what this person sees of one kind in one company. Owner: always full. Admin: the admin cell, whatever else he holds. The personal
-- grant «sensitive data» (0332) lifts to full when the owner gave it (or an admin who sees that kind himself). Someone limited to
-- branches never sees more than the «branch» cell.
create or replace function public.fp_level(p_company uuid, p_kind text) returns text
language plpgsql stable security definer set search_path = public as $$
declare x jsonb; m public.members; v int; u uuid := (select auth.uid());
begin
  if u is null then return 'full'; end if;                      -- the server's own jobs
  select f.matrix->p_kind into x from public.field_privacy f where f.company_id = p_company;
  if x is null then return 'full'; end if;                      -- the company set nothing: as before
  select * into m from public.members where company_id = p_company and user_id = u;
  if m.user_id is null then return 'mask'; end if;
  if m.role = 'owner' then return 'full'; end if;
  if m.role = 'admin' or 'admin' = any(coalesce(m.extra_roles, '{}')) then return coalesce(x->>'admin', 'full'); end if;
  if exists(select 1 from public.member_grants g join public.members b on b.company_id = g.company_id and b.user_id = g.by_user
             where g.company_id = p_company and g.user_id = u and g.kind = 'sens' and g.on_ and (b.role = 'owner' or coalesce(x->>'admin', 'full') = 'full')) then return 'full'; end if;
  v := greatest(
    case when m.role = 'hr' or 'hr' = any(coalesce(m.extra_roles, '{}')) then public.fp_rank(coalesce(x->>'hr', 'full')) else -1 end,
    case when m.role = 'finance' or 'finance' = any(coalesce(m.extra_roles, '{}')) then public.fp_rank(coalesce(x->>'finance', 'full')) else -1 end,
    case when public.fin_can(p_company, 'hr_pay') or public.fin_can(p_company, 'hr_pay_prep') then
      case when m.role in ('hr','finance') or coalesce(m.extra_roles, '{}') && array['hr','finance'] then -1 else public.fp_rank(coalesce(x->>'payroll', 'full')) end else -1 end);
  if v < 0 then v := public.fp_rank(coalesce(x->>'other', 'full')); end if;
  if public.branch_scope(p_company) is not null then v := least(v, public.fp_rank(coalesce(x->>'branch', 'full'))); end if;
  return case v when 2 then 'full' when 1 then 'reveal' else 'mask' end;
end $$;
revoke all on function public.fp_level(uuid, text), public.fp_rank(text) from public, anon, authenticated;

-- my companies where something is hidden from me, and what (empty for every company that set nothing)
create or replace function public.fp_my_hidden() returns table(c uuid, k text[]) language sql stable security definer set search_path = public as $$
  select z.company_id, z.ks from (
    select m.company_id, array(select x from unnest(array['id','iban','pay']) x where public.fp_level(m.company_id, x) <> 'full') ks
      from public.members m join public.field_privacy f on f.company_id = m.company_id where m.user_id = (select auth.uid())) z where cardinality(z.ks) > 0 $$;
create or replace function public.fp_hidden_cos(p_kinds text[]) returns setof uuid language sql stable security definer set search_path = public as $$
  select h.c from public.fp_my_hidden() h where h.k && p_kinds $$;
-- rows of a parent table (payroll runs, …) in those companies, for the lines that carry no company
create or replace function public.fp_hidden_ids(p_parent text) returns setof uuid language plpgsql stable security definer set search_path = public as $$
begin
  if p_parent not in ('payroll_runs','housing_advances','leave_advances') then raise exception 'fp_hidden_ids: %', p_parent; end if;
  if not exists(select 1 from public.fp_hidden_cos(array['pay'])) then return; end if;
  return query execute format('select id from public.%I where company_id in (select public.fp_hidden_cos(array[''pay'']))', p_parent);
end $$;
-- true only inside fp_view_write below: the update the view makes on the base row, still under the caller's own write policies
create or replace function public.fp_writing() returns boolean language sql stable set search_path = public as $$
  select coalesce(current_setting('waad.fp_write', true), '') = 'on' $$;
revoke all on function public.fp_my_hidden(), public.fp_hidden_cos(text[]), public.fp_hidden_ids(text), public.fp_writing() from public, anon;
grant execute on function public.fp_my_hidden(), public.fp_hidden_cos(text[]), public.fp_hidden_ids(text), public.fp_writing() to authenticated;   -- read inside policies

-- table → its employee column and the hidden columns with their kind; «json:…» = a jsonb column whose keys are masked one by one
create or replace function public.fp_spec() returns jsonb language sql immutable set search_path = public as $$
  select '{
    "employees": {"emp": "id", "cols": {"national_id": "id", "border_no": "id", "iban": "iban", "basic": "pay", "housing": "pay", "transport": "pay", "daily_rate": "pay"}},
    "employee_documents": {"emp": "employee_id", "cols": {"doc_no": "id"}},
    "employee_dependents": {"emp": "employee_id", "cols": {"id_no": "id", "passport_no": "id", "visa_no": "id"}},
    "insurance_members": {"emp": "employee_id", "cols": {"id_no": "id"}},
    "candidates": {"emp": "employee_id", "cols": {"national_id": "id", "expected_salary": "pay"}},
    "penalties": {"emp": "employee_id", "cols": {"daily_wage": "pay", "fine": "pay"}},
    "requests": {"emp": "employee_id", "cols": {"payload": "json"}},
    "letters": {"emp": "employee_id", "cols": {"data": "json"}},
    "job_changes": {"emp": "employee_id", "cols": {"new": "json"}},
    "timesheets": {"emp": "employee_id", "cols": {"cost": "pay"}}}'::jsonb $$;
revoke all on function public.fp_spec() from public, anon, authenticated;

create or replace function public.fp_log_tables() returns text[] language sql immutable set search_path = public as $$
  select array(select jsonb_object_keys(public.fp_spec())) || array['salary_history','employee_allowances','final_settlements','pay_oc_lines','pay_retro_items','salary_review_lines','wage_week_lines',
    'bonus_lines','leave_advances','housing_advances','job_offers','payroll_lines','payroll_runs','gosi_recons','foreign_payroll'] $$;
revoke all on function public.fp_log_tables() from public, anon, authenticated;
/* ================= 2. masking helpers ================= */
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
    return coalesce((select jsonb_object_agg(e.key, case when public.fp_kind(e.key) = any(p_kinds) and jsonb_typeof(e.value) in ('string','number') then
        case when public.fp_kind(e.key) = 'pay' then 'null'::jsonb else to_jsonb(public.fp_mask(e.value #>> '{}')) end
      else public.fp_json(e.value, p_kinds) end) from jsonb_each(p) e), '{}'::jsonb);
  elsif jsonb_typeof(p) = 'array' then
    return coalesce((select jsonb_agg(public.fp_json(e.value, p_kinds) order by e.n) from jsonb_array_elements(p) with ordinality e(value, n)), '[]'::jsonb);
  end if;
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
-- builds every <table>_fp again from the table's present columns and its present read policies. A later migration that adds a column to one
-- of these tables, or changes who reads it, ends with «select public.fp_rebuild();» (the database tests fail until it does).
create or replace function public.fp_rebuild() returns int language plpgsql set search_path = public as $$
declare t text; s jsonb; cols text; ok_ text; must text; n int := 0;
begin
  for t, s in select key, value from jsonb_each(public.fp_spec()) loop
    select string_agg(case
        when s->'cols'->>a.attname is null then format('%I.%I', t, a.attname)
        when s->'cols'->>a.attname = 'json' then format('case when h_k is null or o_e is not null then %1$I.%2$I else public.fp_json(%1$I.%2$I, h_k) end as %2$I', t, a.attname)
        when s->'cols'->>a.attname = 'pay' then format('case when h_k is null or o_e is not null or not (''pay'' = any(h_k)) then %1$I.%2$I end as %2$I', t, a.attname)
        else format('case when h_k is null or o_e is not null or not (%3$L = any(h_k)) then %1$I.%2$I else public.fp_mask(%1$I.%2$I) end as %2$I', t, a.attname, s->'cols'->>a.attname) end, ', ' order by a.attnum)
      into cols from pg_attribute a where a.attrelid = ('public.' || t)::regclass and a.attnum > 0 and not a.attisdropped;
    select '(' || string_agg('(' || pg_get_expr(p.polqual, p.polrelid) || ')', ' or ') || ')' into ok_ from pg_policy p
     where p.polrelid = ('public.' || t)::regclass and p.polpermissive and p.polcmd in ('r', '*') and p.polqual is not null;
    select string_agg(' and (' || pg_get_expr(p.polqual, p.polrelid) || ')', '' order by p.polname) into must from pg_policy p
     where p.polrelid = ('public.' || t)::regclass and not p.polpermissive and p.polcmd in ('r', '*') and p.polqual is not null and p.polname <> 'fp_hide';
    execute format('create or replace view public.%I with (security_barrier = true, security_invoker = false) as select case when o_e is null then h_k end as fp_hidden, %s
      from public.%I left join public.fp_my_hidden() h(h_c, h_k) on h_c = %I.company_id left join public.my_emp_ids() o(o_e) on o_e = %I.%I where %s%s',
      t || '_fp', cols, t, t, t, s->>'emp', ok_, coalesce(must, ''));
    execute format('comment on view public.%I is %L', t || '_fp', public.fp_sig(t));
    execute format('revoke all on public.%I from public, anon, authenticated', t || '_fp');
    execute format('grant select, insert, update, delete on public.%I to authenticated', t || '_fp');
    execute format('create or replace trigger fp_write instead of insert or update or delete on public.%I for each row execute function public.fp_view_write(%L, %L)', t || '_fp', t, s->'cols');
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
    v := spec->>k;
    if v = 'json' and cardinality(hid) > 0 or v = 'pay' and v = any(hid) then
      raise exception 'لا يمكنك تعديل قيمة مخفية عنك' using errcode = '42501'; end if;
    if v = any(hid) then
      if n->>k is null then raise exception 'لا يمكنك مسح رقم مخفي عنك' using errcode = '42501'; end if;
      if n->>k like '%•%' then raise exception 'القيمة مخفية: اكتب الرقم كاملا أو اتركها كما هي'; end if;
    end if;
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
grant execute on function public.fp_mask(text), public.fp_kind(text), public.fp_json(jsonb, text[]) to authenticated;

select public.fp_rebuild();

-- someone from whom a kind is hidden reads these rows in the view only; his own rows stay as they are
do $b$ declare t text; s jsonb; ks text[]; begin
  for t, s in select key, value from jsonb_each(public.fp_spec()) loop
    ks := case when exists(select 1 from jsonb_each_text(s->'cols') where value = 'json') then array['id','iban','pay'] else array(select distinct value from jsonb_each_text(s->'cols')) end;
    execute format('drop policy if exists fp_hide on public.%I', t);
    execute format('create policy fp_hide on public.%I as restrictive for select to authenticated using ((select public.fp_writing()) or company_id not in (select public.fp_hidden_cos(%L::text[])) or coalesce(%I in (select public.my_emp_ids()), false))', t, ks, s->>'emp');
  end loop;
  -- nothing but pay: no rows of other people
  foreach t in array array['salary_history','employee_allowances','final_settlements','pay_oc_lines','pay_retro_items','salary_review_lines','wage_week_lines','bonus_lines','leave_advances','housing_advances','job_offers'] loop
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
drop policy if exists fp_hide on public.gosi_recons;
create policy fp_hide on public.gosi_recons as restrictive for select to authenticated using (company_id not in (select public.fp_hidden_cos(array['id','pay'])));
drop policy if exists fp_hide on public.foreign_payroll;
create policy fp_hide on public.foreign_payroll as restrictive for select to authenticated using (company_id not in (select public.fp_hidden_cos(array['pay'])));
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
      execute format('alter policy %I on public.%I%s%s', p.policyname, p.tablename, case when q2 is not null then ' using (' || q2 || ')' else '' end, case when w2 is not null then ' with check (' || w2 || ')' else '' end);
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

do $b$ declare f text; u text := '(select id, company_id, manager_id, is_saudi from public.employees union select id, company_id, manager_id, is_saudi from public.employees_fp)'; begin
  perform public.g58_patch('public.home_figures(uuid)', array['from public.employees e', 'from public.employees_fp e']);
  perform public.g58_patch('public.sales_goals_progress(uuid, text, date)', array['left join public.employees e', 'left join public.employees_fp e']);
  perform public.g58_patch('public.visitor_report(uuid, date)', array['left join public.employees e', 'left join public.employees_fp e']);
  perform public.g58_patch('public.visitor_contractors(uuid, date, date)', array['from public.employees where', 'from public.employees_fp where']);
  perform public.g58_patch('public.projects_terms_guard()', array['from public.timesheets t', 'from public.timesheets_fp t']);
  -- these run both as the caller and inside definer functions: the table for the second, the view for the first
  perform public.g58_patch('public.contract_guard()', array['declare e public.employees;', 'declare e record;', 'select * into e from public.employees where', 'select * into e from ' || u || ' fp_q where']);
  perform public.g58_patch('public.document_guard()', array['from public.employees e', 'from ' || u || ' e']);
  perform public.g58_patch('public.department_guard()', array['from public.employees e', 'from ' || u || ' e']);
  perform public.g58_patch('public.employee_manager_guard()', array['from public.employees m', 'from ' || u || ' m', 'from public.employees where', 'from ' || u || ' fp_q where']);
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
  execute substr(src, 1, a + b + 5) || '  perform public.fp_need(' || p_call || ');   -- 0358' || E'\n' || substr(src, a + b + 6);
end $$;
revoke all on function public.g58_gate(regprocedure, text) from public, anon, authenticated;
do $b$ declare f text; g record; begin
  for g in select * from (values
    ('p_company, array[''pay'']', array['emp_cost_report','eos_liability','eos_provision_preview','grade_exceptions','housing_adv_list','housing_inkind_list','leave_advances_list','leave_provision_preview',
       'offer_save','pay_budget_report','pay_equity','pay_oc_create','payroll_prepare','prof_wage_report','retro_list','retro_scan','review_create','salary_raise_bulk','salary_update_file']),
    ('(select fp_q.company_id from public.employees fp_q where fp_q.id = p_emp), array[''pay''], p_emp', array['allowance_save','eos_for_employee','housing_adv_create','salary_change','settlement_calc','settlement_save']),
    ('p_company, array[''id'',''iban'',''pay''], p_emp', array['dsr_export']),
    ('(select fp_q.company_id from public.payroll_runs fp_q where fp_q.id = p_run), array[''id'',''pay'']', array['gosi_recon']),
    ('(select fp_q.company_id from public.payroll_runs fp_q where fp_q.id = p_run), array[''pay'']', array['gosi_report','payroll_prepare_continue','payroll_set_line','payroll_approve','payroll_sign','payroll_ot_fill','payroll_variance',
       'payslip_mail_list']),
    ('(select fp_q.company_id from public.pay_oc_runs fp_q where fp_q.id = p_run), array[''pay'']', array['pay_oc_fill','pay_oc_fill_retro','pay_oc_fill_final','pay_oc_fill_settlement','pay_oc_set_line']),
    ('(select fp_q.company_id from public.bonus_plans fp_q where fp_q.id = p_plan), array[''pay'']', array['bonus_plan_calc','bonus_plan_pay','bonus_line_set','bonus_plan_approve']),
    ('(select fp_q.company_id from public.job_offers fp_q where fp_q.id = p_offer), array[''pay'']', array['offer_submit']),
    ('(select fp_q.company_id from public.salary_reviews fp_q where fp_q.id = p_review), array[''pay'']', array['review_apply','review_summary']),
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
  perform public.g58_patch('public.positions_report(uuid)', array[$q$or coalesce(public.fin_can(p_company, 'hr_pay'), false);$q$,
    $q$or coalesce(public.fin_can(p_company, 'hr_pay'), false); pay := pay and not ('pay' = any(public.fp_kinds(p_company, null)));$q$]);
  perform public.g58_patch('public.org_plan_current(uuid)', array['return public.org_rows(p_company);',
    $q$if 'pay' = any(public.fp_kinds(p_company, null)) then return (select coalesce(jsonb_agg(x || '{"cost": null}'::jsonb), '[]') from jsonb_array_elements(public.org_rows(p_company)) x); end if;
  return public.org_rows(p_company);$q$]);
  perform public.g58_patch('public.leave_balances_at(uuid, date)', array['declare d date', 'declare fk text[] := public.fp_kinds(p_company, null); d date',
    $q$'daily', round((e.basic + e.housing + e.transport) / 30, 2)$q$, $q$'daily', case when not ('pay' = any(fk)) then round((e.basic + e.housing + e.transport) / 30, 2) end$q$]);
  perform public.g58_patch('public.move_options(uuid, uuid)', array[$q$'current', jsonb_build_object($q$, $q$'current', public.fp_json(jsonb_build_object($q$,
    $q$'transport', e.transport, 'name', e.full_name)$q$, $q$'transport', e.transport, 'name', e.full_name), public.fp_kinds(p_company, p_emp))$q$]);
  perform public.g58_patch('public.request_file(uuid, uuid, text, date, jsonb, text)', array[
    $q$(الحالي %)', e.basic;$q$, $q$(الحالي %)', case when 'pay' = any(public.fp_kinds(p_company, p_emp)) then 'مخفي' else e.basic::text end;$q$,
    $q$(الحالي %)', e.housing;$q$, $q$(الحالي %)', case when 'pay' = any(public.fp_kinds(p_company, p_emp)) then 'مخفي' else e.housing::text end;$q$]);
  perform public.g58_patch('public.legal_labor_file(uuid)', array[$q$'payroll', coalesce(pay, '[]')$q$, $q$'payroll', public.fp_json(coalesce(pay, '[]'), public.fp_kinds(c.company_id, e.id))$q$]);
  perform public.g58_patch('public.pen_grievance_decide(uuid, boolean, text)', array['return case when p_overturn then paid else 0 end;',
    $q$return case when 'pay' = any(public.fp_kinds(p.company_id, p.employee_id)) then null when p_overturn then paid else 0 end;$q$]);
  perform public.g58_patch('public.issue_letter(uuid, text, text, text, boolean, text, uuid, jsonb, jsonb)', array['declare e public.employees;', 'declare l public.letters; e public.employees;',
    'return public.letter_make(p_emp, p_kind, p_lang, p_to, p_salary, p_nat, r.id, p_en, p_more);',
    'l := public.letter_make(p_emp, p_kind, p_lang, p_to, p_salary, p_nat, r.id, p_en, p_more);
  l.data := public.fp_json(l.data, public.fp_kinds(l.company_id, l.employee_id));   -- kept in full; shown masked to who may not see it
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
drop function public.g58_patch(regprocedure, text[]);
drop function public.g58_gate(regprocedure, text);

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
