-- 0297 — HR department gaps from the 2026-12 department review (owner: «ابنِ كل الفجوات المجانية»). Each part below names its gap.
-- Rules kept: RLS on every table, policies compare with SETS (role_cos / perm_cos / my_emp_ids / my_report_ids / unscoped_cos), writes go
-- through security-definer functions that check the caller (has_role includes aal_ok), every definer function sets search_path, internal
-- helpers are closed to public/anon/authenticated, branch limits through emp_branch_ok / branch_ok, every UPDATE / DELETE has a WHERE.
-- Legal figures: only those already cited in Waad (Art. 53 probation ≤ 180 days). Everything that depends on rules Waad cannot verify
-- (Qiwa's Nitaqat weights and averaging, HRDF programme terms, Muqeem deadlines) is a company setting, empty by default, marked «to verify».
-- Waad prepares and tracks only: no link to Qiwa, Mudad, GOSI, Muqeem or HRDF.

-- ================= shared helpers (internal) =================
-- owner / admin / HR, or a holder of the given HR permission
create or replace function public.hr4_can(p_company uuid, p_perm text default null) returns boolean
language sql stable security definer set search_path = public as $$
  select p_company is not null and (public.has_role(p_company, array['owner','admin','hr'])
    or (p_perm is not null and coalesce(public.fin_can(p_company, p_perm), false)))
$$;
-- the employee belongs to the company and the caller's branch limits allow him
create or replace function public.hr4_emp_ok(p_company uuid, p_emp uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.employees e where e.id = p_emp and e.company_id = p_company)
     and coalesce(public.emp_branch_ok(p_company, p_emp), false)
$$;
-- the caller is the direct manager of the employee (never of himself)
create or replace function public.hr4_is_mgr(p_company uuid, p_emp uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select e.manager_id = public.my_employee(p_company) and e.id <> e.manager_id
                     from public.employees e where e.id = p_emp and e.company_id = p_company), false)
$$;
create or replace function public.hr4_txt(p text, p_max int) returns text language sql immutable set search_path = public as $$
  select nullif(left(btrim(coalesce(p, '')), p_max), '') $$;
revoke all on function public.hr4_can(uuid, text), public.hr4_emp_ok(uuid, uuid), public.hr4_is_mgr(uuid, uuid), public.hr4_txt(text, int) from public, anon, authenticated;

-- the record of an anonymous link (offer, candidate test, interview booking, talent-pool consent): only the SHA-256 of the token is kept
create table if not exists public.hr_links (
  token_hash text primary key check (token_hash ~ '^[0-9a-f]{64}$'),
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('offer', 'test', 'slot', 'consent')),
  ref_id uuid not null,
  candidate_id uuid not null references public.candidates(id) on delete cascade,
  expires_at timestamptz not null,
  used_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid());
create index if not exists hr_links_company_id_fk on public.hr_links(company_id);
create index if not exists hr_links_candidate_id_fk on public.hr_links(candidate_id);
alter table public.hr_links enable row level security;
revoke all on public.hr_links from anon, authenticated;   -- no policies: read only inside the functions below

-- a new link: returns the token once (64 hex characters from two random UUIDs); older links of the same kind and record stop working
create or replace function public.hr4_link_new(p_company uuid, p_kind text, p_ref uuid, p_cand uuid, p_expires timestamptz) returns text
language plpgsql security definer set search_path = public as $$
declare t text := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
begin
  update public.hr_links set expires_at = least(expires_at, now()) where company_id = p_company and kind = p_kind and ref_id = p_ref and expires_at > now();
  insert into public.hr_links(token_hash, company_id, kind, ref_id, candidate_id, expires_at)
    values (encode(sha256(convert_to(t, 'UTF8')), 'hex'), p_company, p_kind, p_ref, p_cand, p_expires);
  return t;
end $$;
revoke all on function public.hr4_link_new(uuid, text, uuid, uuid, timestamptz) from public, anon, authenticated;

-- ================= 1. positions (gap «إدارة المناصب») =================
-- A position is its own record: number, department, grade, job description, branch, cost centre, the position it reports to and a
-- monthly budget. It stays vacant when its holder leaves; openings and the workforce plan point to it.
create table if not exists public.positions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  code text not null check (code ~ '^[A-Za-z0-9._-]{1,20}$'),
  title text not null check (length(btrim(title)) between 2 and 120),
  title_en text check (title_en is null or length(title_en) <= 120),
  department_id uuid references public.departments(id) on delete set null,
  grade_id uuid references public.job_grades(id) on delete set null,
  jd_id uuid references public.job_descriptions(id) on delete set null,
  branch_id uuid references public.branches(id) on delete set null,
  cost_center_id uuid references public.cost_centers(id) on delete set null,
  reports_to uuid references public.positions(id) on delete set null,
  headcount int not null default 1 check (headcount between 1 and 500),
  budget_monthly numeric(12,2) check (budget_monthly is null or budget_monthly >= 0),
  status text not null default 'active' check (status in ('active', 'frozen', 'closed')),
  plan_id uuid references public.headcount_plans(id) on delete set null,
  note text check (note is null or length(note) <= 500),
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid(),
  unique (company_id, code),
  check (reports_to is null or reports_to <> id));
create index if not exists positions_company_id_fk on public.positions(company_id);
create index if not exists positions_department_id_fk on public.positions(department_id);
create index if not exists positions_grade_id_fk on public.positions(grade_id);
create index if not exists positions_jd_id_fk on public.positions(jd_id);
create index if not exists positions_branch_id_fk on public.positions(branch_id);
create index if not exists positions_cost_center_id_fk on public.positions(cost_center_id);
create index if not exists positions_reports_to_fk on public.positions(reports_to);
create index if not exists positions_plan_id_fk on public.positions(plan_id);
alter table public.positions enable row level security;
revoke all on public.positions from anon, authenticated;
grant select on public.positions to authenticated;
drop policy if exists pos_read on public.positions;
create policy pos_read on public.positions for select using (
  company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp'))
  or company_id in (select public.perm_cos('hr_recruit')));
drop policy if exists branch_scope on public.positions;
create policy branch_scope on public.positions as restrictive for select using (
  branch_id is null or company_id in (select public.unscoped_cos()) or public.branch_ok(company_id, branch_id));

alter table public.employees add column if not exists position_id uuid references public.positions(id) on delete set null;
create index if not exists employees_position_id_fk on public.employees(position_id);
alter table public.job_openings add column if not exists position_id uuid references public.positions(id) on delete set null;
create index if not exists job_openings_position_id_fk on public.job_openings(position_id);
alter table public.job_openings add column if not exists cost numeric(12,2) check (cost is null or cost >= 0);   -- recruitment cost (analytics: cost per hire)

-- a position, an employee and an opening belong to the same company
create or replace function public.hr4_position_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.position_id is not null and not exists(select 1 from public.positions p where p.id = new.position_id and p.company_id = new.company_id) then
    raise exception 'المنصب غير موجود في المنشأة' using errcode = '23503'; end if;
  return new;
end $$;
revoke all on function public.hr4_position_guard() from public, anon, authenticated;
drop trigger if exists employees_position_guard on public.employees;
create trigger employees_position_guard before insert or update of position_id on public.employees for each row execute function public.hr4_position_guard();
drop trigger if exists job_openings_position_guard on public.job_openings;
create trigger job_openings_position_guard before insert or update of position_id on public.job_openings for each row execute function public.hr4_position_guard();
drop trigger if exists audit_positions on public.positions;
create trigger audit_positions after insert or delete or update on public.positions for each row execute function public.audit_trigger();

create or replace function public.position_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare pid uuid := p_id; cd text := upper(btrim(coalesce(p->>'code', ''))); up uuid; n int := 0;
  dep uuid := nullif(p->>'department_id', '')::uuid; gr uuid := nullif(p->>'grade_id', '')::uuid; jd uuid := nullif(p->>'jd_id', '')::uuid;
  br uuid := nullif(p->>'branch_id', '')::uuid; cc uuid := nullif(p->>'cost_center_id', '')::uuid; rt uuid := nullif(p->>'reports_to', '')::uuid;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if pid is not null and not exists(select 1 from public.positions where id = pid and company_id = p_company) then raise exception 'المنصب غير موجود'; end if;
  if length(btrim(coalesce(p->>'title', ''))) < 2 then raise exception 'اكتب مسمى المنصب'; end if;
  if dep is not null and not exists(select 1 from public.departments where id = dep and company_id = p_company) then raise exception 'القسم غير موجود'; end if;
  if gr is not null and not exists(select 1 from public.job_grades where id = gr and company_id = p_company) then raise exception 'الدرجة غير موجودة'; end if;
  if jd is not null and not exists(select 1 from public.job_descriptions where id = jd and company_id = p_company) then raise exception 'الوصف الوظيفي غير موجود'; end if;
  if br is not null and not exists(select 1 from public.branches where id = br and company_id = p_company) then raise exception 'الفرع غير موجود'; end if;
  if br is not null and not coalesce((p_company in (select public.unscoped_cos()) or public.branch_ok(p_company, br)), false) then raise exception 'الفرع خارج صلاحيتك' using errcode = '42501'; end if;
  if cc is not null and not exists(select 1 from public.cost_centers where id = cc and company_id = p_company) then raise exception 'مركز التكلفة غير موجود'; end if;
  if rt is not null then
    if not exists(select 1 from public.positions where id = rt and company_id = p_company) then raise exception 'المنصب الأعلى غير موجود'; end if;
    up := rt;   -- no loop in the reporting line
    while up is not null and n < 60 loop
      if up = pid then raise exception 'لا يمكن أن يتبع المنصب نفسه أو أحد المناصب التابعة له'; end if;
      select reports_to into up from public.positions where id = up; n := n + 1;
    end loop;
  end if;
  if cd = '' then
    select 'P-' || lpad((count(*) + 1)::text, 4, '0') into cd from public.positions where company_id = p_company;
    while exists(select 1 from public.positions where company_id = p_company and code = cd) loop cd := 'P-' || upper(substr(md5(gen_random_uuid()::text), 1, 5)); end loop;
  end if;
  if coalesce(p->>'status', 'active') not in ('active', 'frozen', 'closed') then raise exception 'حالة المنصب غير صحيحة'; end if;
  if pid is null then
    insert into public.positions(company_id, code, title, title_en, department_id, grade_id, jd_id, branch_id, cost_center_id, reports_to, headcount, budget_monthly, status, note)
    values (p_company, cd, btrim(p->>'title'), public.hr4_txt(p->>'title_en', 120), dep, gr, jd, br, cc, rt, coalesce(nullif(p->>'headcount', '')::int, 1),
      nullif(p->>'budget_monthly', '')::numeric, coalesce(p->>'status', 'active'), public.hr4_txt(p->>'note', 500)) returning id into pid;
  else
    if coalesce(nullif(p->>'headcount', '')::int, 1) < (select count(*) from public.employees e where e.position_id = pid and (e.end_date is null or e.end_date >= public.riyadh_today())) then
      raise exception 'عدد الشواغر أقل من عدد شاغلي المنصب الحاليين'; end if;
    update public.positions set code = cd, title = btrim(p->>'title'), title_en = public.hr4_txt(p->>'title_en', 120), department_id = dep, grade_id = gr, jd_id = jd,
      branch_id = br, cost_center_id = cc, reports_to = rt, headcount = coalesce(nullif(p->>'headcount', '')::int, 1), budget_monthly = nullif(p->>'budget_monthly', '')::numeric,
      status = coalesce(p->>'status', 'active'), note = public.hr4_txt(p->>'note', 500)
     where id = pid and company_id = p_company;
  end if;
  return pid;
exception when unique_violation then raise exception 'رقم المنصب مستخدم';
end $$;

-- positions from an approved line of the workforce plan (one position with the plan's count)
create or replace function public.position_from_plan(p_plan uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare h public.headcount_plans; pid uuid;
begin
  select * into h from public.headcount_plans where id = p_plan;
  if h.id is null or not coalesce(public.has_role(h.company_id, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if h.status not in ('approved', 'hired') then raise exception 'بند الخطة غير معتمد بعد'; end if;
  if exists(select 1 from public.positions where plan_id = p_plan) then raise exception 'أُنشئ منصب لهذا البند من قبل'; end if;
  pid := public.position_save(h.company_id, null, jsonb_build_object('title', h.title, 'department_id', h.department_id, 'headcount', greatest(h.positions, 1),
    'budget_monthly', round(h.monthly_cost / greatest(h.positions, 1), 2), 'note', h.reason));
  update public.positions set plan_id = p_plan where id = pid;
  if h.opening_id is not null then update public.job_openings set position_id = pid where id = h.opening_id and position_id is null; end if;
  return pid;
end $$;

-- holders and vacancies of each position, and per department: approved (active positions), filled, vacant, frozen
create or replace function public.positions_report(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today(); pay boolean;
begin
  if not coalesce(public.hr4_can(p_company, 'hr_emp'), false) and not coalesce(public.hr4_can(p_company, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  pay := public.has_role(p_company, array['owner','admin','hr']) or coalesce(public.fin_can(p_company, 'hr_pay'), false);
  return (with p as (select * from public.positions x where x.company_id = p_company and (x.branch_id is null or p_company in (select public.unscoped_cos()) or public.branch_ok(p_company, x.branch_id))),
    occ as (select e.position_id, count(*) n, sum(e.basic + e.housing + e.transport) cost, jsonb_agg(jsonb_build_object('id', e.id, 'name', e.full_name, 'no', e.emp_no) order by e.emp_no) who
              from public.employees e where e.company_id = p_company and e.position_id is not null and (e.end_date is null or e.end_date >= td) group by e.position_id),
    op as (select o.position_id, count(*) n from public.job_openings o where o.company_id = p_company and o.status = 'open' and o.position_id is not null group by o.position_id)
    select jsonb_build_object(
      'rows', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'code', p.code, 'title', p.title, 'title_en', p.title_en, 'department_id', p.department_id, 'grade_id', p.grade_id,
          'jd_id', p.jd_id, 'branch_id', p.branch_id, 'cost_center_id', p.cost_center_id, 'reports_to', p.reports_to, 'headcount', p.headcount, 'status', p.status, 'note', p.note,
          'budget_monthly', case when pay then p.budget_monthly end, 'cost', case when pay then coalesce(occ.cost, 0) end,
          'filled', coalesce(occ.n, 0), 'vacant', case when p.status = 'active' then greatest(p.headcount - coalesce(occ.n, 0), 0) else 0 end,
          'holders', coalesce(occ.who, '[]'::jsonb), 'openings', coalesce(op.n, 0)) order by p.code)
        from p left join occ on occ.position_id = p.id left join op on op.position_id = p.id), '[]'::jsonb),
      'depts', coalesce((select jsonb_agg(jsonb_build_object('department_id', d.department_id, 'approved', d.approved, 'filled', d.filled, 'vacant', d.vacant, 'frozen', d.frozen))
        from (select p.department_id, sum(p.headcount) filter (where p.status = 'active') approved, sum(coalesce(occ.n, 0)) filled,
                     sum(case when p.status = 'active' then greatest(p.headcount - coalesce(occ.n, 0), 0) else 0 end) vacant, sum(p.headcount) filter (where p.status = 'frozen') frozen
                from p left join occ on occ.position_id = p.id group by p.department_id) d), '[]'::jsonb),
      'unassigned', (select count(*) from public.employees e where e.company_id = p_company and e.position_id is null and (e.end_date is null or e.end_date >= td)
                       and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id)))));
end $$;

-- ================= 2. job history with effective dates (gap «السجل الوظيفي بتواريخ نفاذ») =================
-- Every change of department, title, grade, manager, branch, cost centre, position or job description is kept with its effective date;
-- the date comes from the change that caused it (waad.job_on for scheduled changes, waad.sal_on for approved moves (0151), else today).
create table if not exists public.job_history (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  effective_on date not null,
  kind text not null check (kind in ('hire', 'baseline', 'change')),
  department_id uuid, job_title text, grade_id uuid, manager_id uuid, branch_id uuid, cost_center_id uuid, position_id uuid, jd_id uuid,   -- the state after the change
  changed text[] not null default '{}',
  reason text check (reason is null or length(reason) <= 500),
  source text check (source is null or length(source) <= 40),
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now());
create index if not exists job_history_company_id_fk on public.job_history(company_id);
create index if not exists job_history_employee_id_fk on public.job_history(employee_id, effective_on);
alter table public.job_history enable row level security;
revoke all on public.job_history from anon, authenticated;
grant select on public.job_history to authenticated;
drop policy if exists jh_read on public.job_history;
create policy jh_read on public.job_history for select using (
  company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp'))
  or employee_id in (select public.my_emp_ids()) or employee_id in (select public.my_report_ids()));
drop policy if exists branch_scope on public.job_history;
create policy branch_scope on public.job_history as restrictive for select using ((company_id in (select public.unscoped_cos())) or public.emp_branch_ok(company_id, employee_id));

create or replace function public.hr4_job_history_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare ch text[] := '{}'; d date; r text; s text;
begin
  if tg_op = 'INSERT' then
    insert into public.job_history(company_id, employee_id, effective_on, kind, department_id, job_title, grade_id, manager_id, branch_id, cost_center_id, position_id, jd_id, source)
    values (new.company_id, new.id, new.hire_date, 'hire', new.department_id, new.job_title, new.grade_id, new.manager_id, new.branch_id, new.cost_center_id, new.position_id, new.jd_id,
            coalesce(nullif(current_setting('waad.job_source', true), ''), 'hire'));
    return new;
  end if;
  if new.department_id is distinct from old.department_id then ch := array_append(ch, 'department_id'); end if;
  if new.job_title is distinct from old.job_title then ch := array_append(ch, 'job_title'); end if;
  if new.grade_id is distinct from old.grade_id then ch := array_append(ch, 'grade_id'); end if;
  if new.manager_id is distinct from old.manager_id then ch := array_append(ch, 'manager_id'); end if;
  if new.branch_id is distinct from old.branch_id then ch := array_append(ch, 'branch_id'); end if;
  if new.cost_center_id is distinct from old.cost_center_id then ch := array_append(ch, 'cost_center_id'); end if;
  if new.position_id is distinct from old.position_id then ch := array_append(ch, 'position_id'); end if;
  if new.jd_id is distinct from old.jd_id then ch := array_append(ch, 'jd_id'); end if;
  if cardinality(ch) = 0 then return new; end if;
  d := coalesce(nullif(current_setting('waad.job_on', true), '')::date, nullif(current_setting('waad.sal_on', true), '')::date, public.riyadh_today());
  r := coalesce(nullif(current_setting('waad.job_reason', true), ''), nullif(current_setting('waad.sal_reason', true), ''));
  s := coalesce(nullif(current_setting('waad.job_source', true), ''), case when nullif(current_setting('waad.sal_on', true), '') is not null then 'request' else 'edit' end);
  insert into public.job_history(company_id, employee_id, effective_on, kind, department_id, job_title, grade_id, manager_id, branch_id, cost_center_id, position_id, jd_id, changed, reason, source)
  values (new.company_id, new.id, d, 'change', new.department_id, new.job_title, new.grade_id, new.manager_id, new.branch_id, new.cost_center_id, new.position_id, new.jd_id, ch, left(r, 500), s);
  return new;
end $$;
revoke all on function public.hr4_job_history_trg() from public, anon, authenticated;
drop trigger if exists zz_job_history on public.employees;
create trigger zz_job_history after insert or update of department_id, job_title, grade_id, manager_id, branch_id, cost_center_id, position_id, jd_id on public.employees
  for each row execute function public.hr4_job_history_trg();
-- the timeline starts with what each employee holds today
insert into public.job_history(company_id, employee_id, effective_on, kind, department_id, job_title, grade_id, manager_id, branch_id, cost_center_id, position_id, jd_id, source)
select e.company_id, e.id, e.hire_date, 'baseline', e.department_id, e.job_title, e.grade_id, e.manager_id, e.branch_id, e.cost_center_id, e.position_id, e.jd_id, 'baseline'
  from public.employees e where not exists(select 1 from public.job_history h where h.employee_id = e.id);

-- a change with a future date waits here and is applied on its day
create table if not exists public.job_changes (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  effective_on date not null,
  new jsonb not null check (jsonb_typeof(new) = 'object'),
  reason text check (reason is null or length(reason) <= 500),
  status text not null default 'scheduled' check (status in ('scheduled', 'applied', 'cancelled')),
  cancel_note text check (cancel_note is null or length(cancel_note) <= 300),
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  applied_at timestamptz);
create index if not exists job_changes_company_id_fk on public.job_changes(company_id);
create index if not exists job_changes_employee_id_fk on public.job_changes(employee_id);
create index if not exists job_changes_due on public.job_changes(effective_on) where status = 'scheduled';
alter table public.job_changes enable row level security;
revoke all on public.job_changes from anon, authenticated;
grant select on public.job_changes to authenticated;
drop policy if exists jc_read on public.job_changes;
create policy jc_read on public.job_changes for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp')));
drop policy if exists branch_scope on public.job_changes;
create policy branch_scope on public.job_changes as restrictive for select using ((company_id in (select public.unscoped_cos())) or public.emp_branch_ok(company_id, employee_id));

-- checks the keys of a change against the company (internal)
create or replace function public.hr4_job_new_check(p_company uuid, p_emp uuid, n jsonb) returns void
language plpgsql stable security definer set search_path = public as $$
declare k text;
begin
  if jsonb_typeof(n) <> 'object' or n = '{}'::jsonb then raise exception 'حدد ما يتغير'; end if;
  for k in select jsonb_object_keys(n) loop
    if k not in ('department_id','job_title','job_title_en','grade_id','manager_id','branch_id','cost_center_id','position_id','jd_id') then raise exception 'بند غير مسموح في التغيير الوظيفي: %', k; end if;
  end loop;
  if nullif(n->>'department_id', '') is not null and not exists(select 1 from public.departments where id = (n->>'department_id')::uuid and company_id = p_company) then raise exception 'القسم غير موجود'; end if;
  if nullif(n->>'grade_id', '') is not null and not exists(select 1 from public.job_grades where id = (n->>'grade_id')::uuid and company_id = p_company) then raise exception 'الدرجة غير موجودة'; end if;
  if nullif(n->>'manager_id', '') is not null and (not exists(select 1 from public.employees where id = (n->>'manager_id')::uuid and company_id = p_company) or (n->>'manager_id')::uuid = p_emp) then raise exception 'المدير المباشر غير صحيح'; end if;
  if nullif(n->>'branch_id', '') is not null and not exists(select 1 from public.branches where id = (n->>'branch_id')::uuid and company_id = p_company) then raise exception 'الفرع غير موجود'; end if;
  if nullif(n->>'cost_center_id', '') is not null and not exists(select 1 from public.cost_centers where id = (n->>'cost_center_id')::uuid and company_id = p_company) then raise exception 'مركز التكلفة غير موجود'; end if;
  if nullif(n->>'position_id', '') is not null and not exists(select 1 from public.positions where id = (n->>'position_id')::uuid and company_id = p_company and status = 'active') then raise exception 'المنصب غير موجود أو غير نشط'; end if;
  if nullif(n->>'jd_id', '') is not null and not exists(select 1 from public.job_descriptions where id = (n->>'jd_id')::uuid and company_id = p_company) then raise exception 'الوصف الوظيفي غير موجود'; end if;
  if n ? 'job_title' and length(btrim(coalesce(n->>'job_title', ''))) < 2 then raise exception 'اكتب المسمى الوظيفي'; end if;
end $$;
-- applies one change now (internal): the history row carries the change's own date and reason
create or replace function public.hr4_job_apply(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare c public.job_changes; n jsonb;
begin
  select * into c from public.job_changes where id = p_id and status = 'scheduled' for update;
  if not found then return; end if;
  n := c.new;
  perform set_config('waad.job_on', c.effective_on::text, true); perform set_config('waad.job_reason', coalesce(c.reason, ''), true); perform set_config('waad.job_source', 'scheduled', true);
  update public.employees set
    department_id = case when n ? 'department_id' then nullif(n->>'department_id', '')::uuid else department_id end,
    manager_id = case when n ? 'manager_id' then nullif(n->>'manager_id', '')::uuid else manager_id end,
    branch_id = case when n ? 'branch_id' then nullif(n->>'branch_id', '')::uuid else branch_id end,
    grade_id = case when n ? 'grade_id' then nullif(n->>'grade_id', '')::uuid else grade_id end,
    cost_center_id = case when n ? 'cost_center_id' then nullif(n->>'cost_center_id', '')::uuid else cost_center_id end,
    position_id = case when n ? 'position_id' then nullif(n->>'position_id', '')::uuid else position_id end,
    jd_id = case when n ? 'jd_id' then nullif(n->>'jd_id', '')::uuid else jd_id end,
    job_title = case when n ? 'job_title' then btrim(n->>'job_title') else job_title end,
    job_title_en = case when n ? 'job_title_en' then nullif(btrim(n->>'job_title_en'), '') else job_title_en end
   where id = c.employee_id;
  perform set_config('waad.job_on', '', true); perform set_config('waad.job_reason', '', true); perform set_config('waad.job_source', '', true);
  update public.job_changes set status = 'applied', applied_at = now() where id = p_id;
end $$;
revoke all on function public.hr4_job_new_check(uuid, uuid, jsonb), public.hr4_job_apply(uuid) from public, anon, authenticated;

create or replace function public.job_change_schedule(p_emp uuid, p_on date, p_new jsonb, p_reason text) returns uuid
language plpgsql security definer set search_path = public as $$
declare co uuid; cid uuid; e public.employees;
begin
  select * into e from public.employees where id = p_emp; co := e.company_id;
  if co is null or not coalesce(public.has_role(co, array['owner','admin','hr']), false) or not coalesce(public.hr4_emp_ok(co, p_emp), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_on is null or p_on < e.hire_date then raise exception 'تاريخ النفاذ قبل تاريخ المباشرة'; end if;
  if e.end_date is not null and p_on > e.end_date then raise exception 'تاريخ النفاذ بعد انتهاء خدمة الموظف'; end if;
  if p_on > public.riyadh_today() + 730 then raise exception 'تاريخ النفاذ أبعد من سنتين'; end if;
  perform public.hr4_job_new_check(co, p_emp, p_new);
  insert into public.job_changes(company_id, employee_id, effective_on, new, reason) values (co, p_emp, p_on, p_new, public.hr4_txt(p_reason, 500)) returning id into cid;
  if p_on <= public.riyadh_today() then perform public.hr4_job_apply(cid); end if;
  return cid;
end $$;
create or replace function public.job_change_cancel(p_id uuid, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.job_changes;
begin
  select * into c from public.job_changes where id = p_id for update;
  if c.id is null or not coalesce(public.has_role(c.company_id, array['owner','admin','hr']), false) or not coalesce(public.hr4_emp_ok(c.company_id, c.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if c.status <> 'scheduled' then raise exception 'التغيير ليس مجدولا'; end if;
  update public.job_changes set status = 'cancelled', cancel_note = public.hr4_txt(p_note, 300) where id = p_id;
end $$;
-- applies the company's changes that are due (HR opens the screens: the app calls it; hr4_daily() does it for all companies)
create or replace function public.job_changes_apply(p_company uuid) returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  for r in select id from public.job_changes where company_id = p_company and status = 'scheduled' and effective_on <= public.riyadh_today() order by effective_on, created_at loop
    perform public.hr4_job_apply(r.id); n := n + 1;
  end loop;
  return n;
end $$;

-- assigns a position (and takes its department, grade, job description, branch and cost centre); a future date schedules it
create or replace function public.position_assign(p_emp uuid, p_pos uuid, p_on date, p_sync boolean default true, p_reason text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare e public.employees; p public.positions; n jsonb; held int;
begin
  select * into e from public.employees where id = p_emp;
  if e.id is null or not coalesce(public.has_role(e.company_id, array['owner','admin','hr']), false) or not coalesce(public.hr4_emp_ok(e.company_id, p_emp), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_pos is null then n := jsonb_build_object('position_id', null);
  else
    select * into p from public.positions where id = p_pos and company_id = e.company_id;
    if p.id is null then raise exception 'المنصب غير موجود'; end if;
    if p.status <> 'active' then raise exception 'المنصب % ولا يُشغل', case p.status when 'frozen' then 'مجمّد' else 'مغلق' end; end if;
    select count(*) into held from public.employees x where x.position_id = p_pos and x.id <> p_emp and (x.end_date is null or x.end_date >= coalesce(p_on, public.riyadh_today()));
    if held >= p.headcount then raise exception 'المنصب مشغول بالكامل (% من %)', held, p.headcount; end if;
    n := jsonb_build_object('position_id', p.id);
    if coalesce(p_sync, true) then
      n := n || jsonb_strip_nulls(jsonb_build_object('department_id', p.department_id, 'grade_id', p.grade_id, 'jd_id', p.jd_id, 'branch_id', p.branch_id, 'cost_center_id', p.cost_center_id))
             || jsonb_build_object('job_title', p.title) || case when p.title_en is not null then jsonb_build_object('job_title_en', p.title_en) else '{}'::jsonb end;
    end if;
  end if;
  return public.job_change_schedule(p_emp, coalesce(p_on, public.riyadh_today()), n, coalesce(p_reason, 'تسكين على منصب'));
end $$;

-- a hired candidate takes the position of his opening (when there is room)
create or replace function public.hr4_cand_hired_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare pid uuid; hc int; held int;
begin
  if new.stage = 'hired' and old.stage is distinct from 'hired' and new.employee_id is not null then
    select o.position_id into pid from public.job_openings o where o.id = new.opening_id;
    if pid is not null then
      select headcount into hc from public.positions where id = pid and status = 'active';
      select count(*) into held from public.employees x where x.position_id = pid and (x.end_date is null or x.end_date >= public.riyadh_today());
      if hc is not null and held < hc then
        perform set_config('waad.job_source', 'hire', true);
        update public.employees set position_id = pid where id = new.employee_id and position_id is null;
        perform set_config('waad.job_source', '', true);
      end if;
    end if;
  end if;
  return new;
end $$;
revoke all on function public.hr4_cand_hired_trg() from public, anon, authenticated;
drop trigger if exists candidates_hired_position on public.candidates;
create trigger candidates_hired_position after update of stage on public.candidates for each row execute function public.hr4_cand_hired_trg();

-- ================= 3. one review form: self-review, mid-year, competencies and OKRs with weights (gap «نموذج تقييم متكامل») =================
alter table public.review_cycles add column if not exists self_review boolean not null default false;
alter table public.review_cycles add column if not exists mid_year date;
alter table public.review_cycles add column if not exists w_goals int not null default 100;
alter table public.review_cycles add column if not exists w_comp int not null default 0;
alter table public.review_cycles add column if not exists w_okr int not null default 0;
alter table public.review_cycles drop constraint if exists review_cycles_weights;
alter table public.review_cycles add constraint review_cycles_weights check (w_goals >= 0 and w_comp >= 0 and w_okr >= 0 and w_goals + w_comp + w_okr = 100 and w_goals > 0);
alter table public.reviews add column if not exists self_goals jsonb;
alter table public.reviews add column if not exists self_overall smallint check (self_overall between 1 and 5);
alter table public.reviews add column if not exists self_comment text check (self_comment is null or length(self_comment) <= 2000);
alter table public.reviews add column if not exists self_at timestamptz;
alter table public.reviews add column if not exists comp jsonb not null default '{}';
alter table public.reviews add column if not exists goals_score numeric(3,2);
alter table public.reviews add column if not exists comp_score numeric(3,2);
alter table public.reviews add column if not exists okr_score numeric(3,2);
alter table public.reviews add column if not exists mid_note text check (mid_note is null or length(mid_note) <= 2000);
alter table public.reviews add column if not exists mid_at timestamptz;
alter table public.reviews add column if not exists mid_emp_note text check (mid_emp_note is null or length(mid_emp_note) <= 1000);
alter table public.reviews add column if not exists mid_emp_at timestamptz;
alter table public.reviews add column if not exists calibrated numeric(3,2) check (calibrated is null or calibrated between 1 and 5);
alter table public.reviews add column if not exists cal_reason text check (cal_reason is null or length(cal_reason) <= 500);
alter table public.reviews add column if not exists cal_at timestamptz;
-- the company's words for the five ratings and its target spread for calibration (percent of people per rating, total 100)
alter table public.companies add column if not exists perf_scale jsonb not null default '{}';
alter table public.companies add column if not exists perf_targets jsonb not null default '{"1":5,"2":15,"3":50,"4":20,"5":10}';

-- OKR result of an employee for the years of a cycle (internal): progress of his key results, 0..1 → 1..5
create or replace function public.hr4_okr_score(p_emp uuid, p_from date, p_to date) returns numeric
language sql stable security definer set search_path = public as $$
  select round(1 + 4 * avg(least(greatest(case when k.target = k.start_value then case when coalesce(k.current, k.start_value) >= k.target then 1 else 0 end
                                          else (coalesce(k.current, k.start_value) - k.start_value) / (k.target - k.start_value) end, 0), 1)), 2)
    from public.okr_key_results k join public.okr_objectives o on o.id = k.objective_id
   where o.employee_id = p_emp and left(o.period, 4) ~ '^[0-9]{4}$' and left(o.period, 4)::int between extract(year from p_from)::int and extract(year from p_to)::int
$$;
revoke all on function public.hr4_okr_score(uuid, date, date) from public, anon, authenticated;

-- when a review is sent for approval: the self-review must be in (when the cycle asks for it), and the result blends goals, competencies
-- and OKRs by the cycle's weights (a part with nothing to measure gives its weight to the others)
create or replace function public.hr4_review_blend() returns trigger language plpgsql security definer set search_path = public as $$
declare c public.review_cycles; g numeric; k numeric; o numeric; w numeric := 0; s numeric := 0;
begin
  if new.status <> 'submitted' or old.status = 'submitted' then return new; end if;
  select * into c from public.review_cycles where id = new.cycle_id;
  if c.self_review and new.self_at is null then raise exception 'لم يرسل الموظف تقييمه الذاتي بعد'; end if;
  g := new.overall;
  if c.w_comp > 0 then
    select round(avg(v::numeric), 2) into k from jsonb_each_text(coalesce(new.comp, '{}')) x(kk, v) where v ~ '^[1-5]$';
    if k is null then raise exception 'قيّم الجدارات قبل الإرسال (وزنها % في هذه الدورة)', c.w_comp; end if;
  end if;
  if c.w_okr > 0 then o := public.hr4_okr_score(new.employee_id, c.period_start, c.period_end); end if;
  if g is not null then w := w + c.w_goals; s := s + c.w_goals * g; end if;
  if k is not null then w := w + c.w_comp; s := s + c.w_comp * k; end if;
  if o is not null then w := w + c.w_okr; s := s + c.w_okr * o; end if;
  new.goals_score := g; new.comp_score := k; new.okr_score := o;
  new.overall := case when w > 0 then round(s / w, 2) else new.overall end;
  new.calibrated := null; new.cal_reason := null; new.cal_at := null;
  return new;
end $$;
revoke all on function public.hr4_review_blend() from public, anon, authenticated;
drop trigger if exists reviews_blend on public.reviews;
create trigger reviews_blend before update of status on public.reviews for each row execute function public.hr4_review_blend();

create or replace function public.perf_cycle_setup(p_cycle uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare c public.review_cycles; wg int := coalesce(nullif(p->>'w_goals', '')::int, 100); wc int := coalesce(nullif(p->>'w_comp', '')::int, 0); wo int := coalesce(nullif(p->>'w_okr', '')::int, 0);
begin
  select * into c from public.review_cycles where id = p_cycle;
  if c.id is null or not coalesce(public.has_role(c.company_id, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if c.status <> 'open' then raise exception 'دورة التقييم مغلقة'; end if;
  if wg <= 0 or wc < 0 or wo < 0 or wg + wc + wo <> 100 then raise exception 'مجموع الأوزان 100%% ووزن الأهداف أكبر من صفر'; end if;
  if nullif(p->>'mid_year', '') is not null and (p->>'mid_year')::date not between c.period_start and c.period_end then raise exception 'مراجعة منتصف العام داخل فترة الدورة'; end if;
  if exists(select 1 from public.reviews where cycle_id = p_cycle and status <> 'draft') and (wg, wc, wo) is distinct from (c.w_goals, c.w_comp, c.w_okr) then
    raise exception 'أُرسلت تقييمات في هذه الدورة: لا تتغير الأوزان الآن'; end if;
  update public.review_cycles set self_review = coalesce((p->>'self_review')::boolean, false), mid_year = nullif(p->>'mid_year', '')::date,
    w_goals = wg, w_comp = wc, w_okr = wo where id = p_cycle;
end $$;

create or replace function public.perf_scale_set(p_company uuid, p_labels jsonb, p_targets jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare k int; t numeric := 0;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if jsonb_typeof(coalesce(p_labels, '{}')) <> 'object' or length(coalesce(p_labels, '{}')::text) > 3000 then raise exception 'تسميات التقدير غير صحيحة'; end if;
  for k in 1..5 loop
    if coalesce((p_targets->>k::text)::numeric, -1) < 0 then raise exception 'أدخل النسبة المستهدفة لكل تقدير'; end if;
    t := t + (p_targets->>k::text)::numeric;
  end loop;
  if t <> 100 then raise exception 'مجموع التوزيع المستهدف 100%% (الحالي %)', t; end if;
  update public.companies set perf_scale = coalesce(p_labels, '{}'), perf_targets = jsonb_build_object('1', p_targets->'1', '2', p_targets->'2', '3', p_targets->'3', '4', p_targets->'4', '5', p_targets->'5')
   where id = p_company;
end $$;

-- the employee's own view of his review while it is open (goals and weights, his self-ratings, the mid-year note); never the manager's scores
create or replace function public.self_review_get(p_review uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r public.reviews; c public.review_cycles; me uuid;
begin
  select * into r from public.reviews where id = p_review;
  me := public.my_employee(r.company_id);
  if r.id is null or me is null or me <> r.employee_id then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into c from public.review_cycles where id = r.cycle_id;
  return jsonb_build_object('id', r.id, 'cycle', c.name, 'period_start', c.period_start, 'period_end', c.period_end, 'cycle_open', c.status = 'open', 'self_review', c.self_review,
    'mid_year', c.mid_year, 'status', r.status, 'goals', (select coalesce(jsonb_agg(jsonb_build_object('t', g->>'t', 'w', g->'w')), '[]'::jsonb) from jsonb_array_elements(coalesce(r.goals, '[]')) g),
    'self_goals', r.self_goals, 'self_overall', r.self_overall, 'self_comment', r.self_comment, 'self_at', r.self_at,
    'mid_note', r.mid_note, 'mid_at', r.mid_at, 'mid_emp_note', r.mid_emp_note, 'mid_emp_at', r.mid_emp_at,
    'weights', jsonb_build_object('goals', c.w_goals, 'comp', c.w_comp, 'okr', c.w_okr));
end $$;
-- reviews waiting for the employee himself: self-review to send, mid-year note to read
create or replace function public.my_perf_tasks(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company);
begin
  if me is null then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'cycle', c.name, 'status', r.status, 'self_review', c.self_review, 'self_at', r.self_at,
      'mid_at', r.mid_at, 'mid_emp_at', r.mid_emp_at, 'mid_year', c.mid_year) order by c.period_end desc)
    from public.reviews r join public.review_cycles c on c.id = r.cycle_id
   where r.employee_id = me and c.status = 'open' and r.status = 'draft' and ((c.self_review and r.self_at is null) or (r.mid_at is not null and r.mid_emp_at is null) or c.self_review or c.mid_year is not null)), '[]'::jsonb);
end $$;

create or replace function public.self_review_save(p_review uuid, p_goals jsonb, p_overall int, p_comment text, p_submit boolean) returns void
language plpgsql security definer set search_path = public as $$
declare r public.reviews; c public.review_cycles; me uuid; g jsonb; n int := 0;
begin
  select * into r from public.reviews where id = p_review for update;
  me := public.my_employee(r.company_id);
  if r.id is null or me is null or me <> r.employee_id then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into c from public.review_cycles where id = r.cycle_id;
  if c.status <> 'open' or not c.self_review then raise exception 'التقييم الذاتي غير مفتوح في هذه الدورة'; end if;
  if r.status <> 'draft' or r.self_at is not null then raise exception 'أُرسل تقييمك الذاتي ولا يُعدّل'; end if;
  if jsonb_typeof(coalesce(p_goals, '[]')) <> 'array' or jsonb_array_length(coalesce(p_goals, '[]')) > 10 then raise exception 'الأهداف من 1 إلى 10'; end if;
  for g in select * from jsonb_array_elements(coalesce(p_goals, '[]')) loop
    n := n + 1;
    if g->>'s' is not null and (g->>'s') !~ '^[1-5]$' then raise exception 'درجة الهدف % من 1 إلى 5', n; end if;
    if length(coalesce(g->>'c', '')) > 500 or length(coalesce(g->>'t', '')) > 300 then raise exception 'التعليق طويل'; end if;
  end loop;
  if p_overall is not null and p_overall not between 1 and 5 then raise exception 'التقدير العام من 1 إلى 5'; end if;
  if p_submit and (p_overall is null or exists(select 1 from jsonb_array_elements(coalesce(p_goals, '[]')) x where x->>'s' is null)) then raise exception 'قيّم كل هدف وضع تقديرك العام قبل الإرسال'; end if;
  update public.reviews set self_goals = coalesce(p_goals, '[]'), self_overall = p_overall, self_comment = public.hr4_txt(p_comment, 2000),
    self_at = case when p_submit then now() end where id = p_review;
end $$;

create or replace function public.review_mid_save(p_review uuid, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.reviews; me uuid;
begin
  select * into r from public.reviews where id = p_review for update;
  if r.id is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  me := public.my_employee(r.company_id);
  if not coalesce((public.has_role(r.company_id, array['owner','admin','hr']) or (me is not null and me = r.reviewer_id and me <> r.employee_id)), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.review_cycles where id = r.cycle_id and status = 'open') or r.status <> 'draft' then raise exception 'التقييم ليس مفتوحا'; end if;
  if length(btrim(coalesce(p_note, ''))) < 5 then raise exception 'اكتب ملاحظات مراجعة منتصف العام'; end if;
  update public.reviews set mid_note = public.hr4_txt(p_note, 2000), mid_at = now(), mid_emp_note = null, mid_emp_at = null where id = p_review;
end $$;
create or replace function public.review_mid_ack(p_review uuid, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.reviews; me uuid;
begin
  select * into r from public.reviews where id = p_review for update;
  me := public.my_employee(r.company_id);
  if r.id is null or me is null or me <> r.employee_id then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.mid_at is null then raise exception 'لا توجد مراجعة منتصف العام بعد'; end if;
  update public.reviews set mid_emp_note = public.hr4_txt(p_note, 1000), mid_emp_at = now() where id = p_review;
end $$;
-- the reviewer rates the company's competencies (1..5); the competency matrix takes the same levels
create or replace function public.review_comp_save(p_review uuid, p_ratings jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare r public.reviews; me uuid; k text; v text;
begin
  select * into r from public.reviews where id = p_review for update;
  if r.id is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  me := public.my_employee(r.company_id);
  if not coalesce((public.has_role(r.company_id, array['owner','admin','hr']) or (me is not null and me = r.reviewer_id and me <> r.employee_id)), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.review_cycles where id = r.cycle_id and status = 'open') or r.status <> 'draft' then raise exception 'التقييم ليس مفتوحا'; end if;
  if jsonb_typeof(coalesce(p_ratings, '{}')) <> 'object' then raise exception 'تقديرات الجدارات غير صحيحة'; end if;
  for k, v in select * from jsonb_each_text(coalesce(p_ratings, '{}')) loop
    if v !~ '^[1-5]$' then raise exception 'تقدير الجدارة من 1 إلى 5'; end if;
    if not exists(select 1 from public.competencies where id = k::uuid and company_id = r.company_id) then raise exception 'الجدارة غير موجودة'; end if;
    insert into public.employee_competencies(employee_id, competency_id, company_id, level) values (r.employee_id, k::uuid, r.company_id, v::int)
      on conflict (employee_id, competency_id) do update set level = excluded.level, assessed_by = (select auth.uid()), assessed_at = now();
  end loop;
  update public.reviews set comp = coalesce(p_ratings, '{}') where id = p_review;
end $$;

-- ================= 4. calibration (gap «معايرة التقييمات») =================
create table if not exists public.calibration_sessions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  cycle_id uuid not null references public.review_cycles(id) on delete cascade,
  department_id uuid references public.departments(id) on delete set null,        -- empty: the whole company
  title text not null check (length(btrim(title)) between 2 and 150),
  targets jsonb not null,
  status text not null default 'open' check (status in ('open', 'locked')),
  note text check (note is null or length(note) <= 1000),
  locked_at timestamptz, locked_by uuid,
  created_by uuid default auth.uid(), created_at timestamptz not null default now());
create table if not exists public.calibration_changes (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  session_id uuid not null references public.calibration_sessions(id) on delete cascade,
  review_id uuid not null references public.reviews(id) on delete cascade,
  from_rating numeric(3,2), to_rating numeric(3,2) not null,
  reason text not null check (length(btrim(reason)) between 5 and 500),
  by_user uuid default auth.uid(), at timestamptz not null default now());
create index if not exists calibration_sessions_company_id_fk on public.calibration_sessions(company_id);
create index if not exists calibration_sessions_cycle_id_fk on public.calibration_sessions(cycle_id);
create index if not exists calibration_sessions_department_id_fk on public.calibration_sessions(department_id);
create index if not exists calibration_changes_company_id_fk on public.calibration_changes(company_id);
create index if not exists calibration_changes_session_id_fk on public.calibration_changes(session_id);
create index if not exists calibration_changes_review_id_fk on public.calibration_changes(review_id);
alter table public.calibration_sessions enable row level security;
alter table public.calibration_changes enable row level security;
revoke all on public.calibration_sessions, public.calibration_changes from anon, authenticated;
grant select on public.calibration_sessions, public.calibration_changes to authenticated;
drop policy if exists cal_read on public.calibration_sessions;
create policy cal_read on public.calibration_sessions for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_disc')));
drop policy if exists calc_read on public.calibration_changes;
create policy calc_read on public.calibration_changes for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_disc')));

create or replace function public.cal_session_create(p_cycle uuid, p_dept uuid, p_title text, p_targets jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare c public.review_cycles; sid uuid; t jsonb; k int; s numeric := 0;
begin
  select * into c from public.review_cycles where id = p_cycle;
  if c.id is null or not coalesce(public.has_role(c.company_id, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_dept is not null and not exists(select 1 from public.departments where id = p_dept and company_id = c.company_id) then raise exception 'القسم غير موجود'; end if;
  if exists(select 1 from public.calibration_sessions where cycle_id = p_cycle and department_id is not distinct from p_dept and status = 'open') then raise exception 'توجد جلسة معايرة مفتوحة لهذا النطاق'; end if;
  t := coalesce(p_targets, (select perf_targets from public.companies where id = c.company_id));
  for k in 1..5 loop s := s + coalesce((t->>k::text)::numeric, 0); end loop;
  if s <> 100 then raise exception 'مجموع التوزيع المستهدف 100%%'; end if;
  insert into public.calibration_sessions(company_id, cycle_id, department_id, title, targets) values (c.company_id, p_cycle, p_dept, coalesce(public.hr4_txt(p_title, 150), c.name), t) returning id into sid;
  return sid;
end $$;

-- the reviews in the session's scope with their ratings, and the actual spread against the target
create or replace function public.cal_view(p_session uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.calibration_sessions;
begin
  select * into s from public.calibration_sessions where id = p_session;
  if s.id is null or not coalesce(public.hr4_can(s.company_id, 'hr_disc'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (with rv as (
      select r.id, r.employee_id, e.full_name, e.emp_no, e.job_title, e.department_id, r.status, r.overall, r.calibrated, r.cal_reason, coalesce(r.calibrated, r.overall) fin,
             r.goals_score, r.comp_score, r.okr_score, r.self_overall, m.full_name mgr
        from public.reviews r join public.employees e on e.id = r.employee_id left join public.employees m on m.id = r.reviewer_id
       where r.cycle_id = s.cycle_id and (s.department_id is null or e.department_id = s.department_id)
         and (s.company_id in (select public.unscoped_cos()) or public.emp_branch_ok(s.company_id, r.employee_id)))
    select jsonb_build_object('session', to_jsonb(s), 'cycle', (select name from public.review_cycles where id = s.cycle_id),
      'rows', coalesce((select jsonb_agg(to_jsonb(rv) order by rv.fin desc nulls last, rv.full_name) from rv), '[]'::jsonb),
      'rated', (select count(*) from rv where rv.status in ('submitted', 'approved') and rv.fin is not null),
      'actual', (select jsonb_object_agg(k, coalesce((select count(*) from rv where rv.status in ('submitted', 'approved') and least(5, greatest(1, round(rv.fin)))::int = k), 0)) from generate_series(1, 5) k),
      'changes', coalesce((select jsonb_agg(jsonb_build_object('review_id', x.review_id, 'from', x.from_rating, 'to', x.to_rating, 'reason', x.reason, 'at', x.at) order by x.at desc)
                  from public.calibration_changes x where x.session_id = s.id), '[]'::jsonb)));
end $$;

create or replace function public.cal_adjust(p_session uuid, p_review uuid, p_rating numeric, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare s public.calibration_sessions; r public.reviews; d uuid;
begin
  select * into s from public.calibration_sessions where id = p_session for update;
  if s.id is null or not coalesce(public.has_role(s.company_id, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if s.status <> 'open' then raise exception 'الجلسة مقفلة'; end if;
  select * into r from public.reviews where id = p_review and cycle_id = s.cycle_id for update;
  if r.id is null or not coalesce(public.hr4_emp_ok(s.company_id, r.employee_id), false) then raise exception 'التقييم ليس في هذه الجلسة'; end if;
  select department_id into d from public.employees where id = r.employee_id;
  if s.department_id is not null and d is distinct from s.department_id then raise exception 'التقييم ليس في هذه الجلسة'; end if;
  if r.status not in ('submitted', 'approved') or r.overall is null then raise exception 'المعايرة لتقييم أرسله المقيّم'; end if;
  if public.my_employee(s.company_id) is not distinct from r.employee_id then raise exception 'لا تعاير تقييمك' using errcode = '42501'; end if;
  if p_rating is not null and (p_rating < 1 or p_rating > 5) then raise exception 'التقدير من 1 إلى 5'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'اكتب سبب التعديل'; end if;
  insert into public.calibration_changes(company_id, session_id, review_id, from_rating, to_rating, reason)
    values (s.company_id, s.id, r.id, coalesce(r.calibrated, r.overall), coalesce(round(p_rating, 2), r.overall), btrim(p_reason));
  update public.reviews set calibrated = case when p_rating is null or round(p_rating, 2) = overall then null else round(p_rating, 2) end,
    cal_reason = case when p_rating is null then null else btrim(p_reason) end, cal_at = now() where id = r.id;
end $$;
create or replace function public.cal_lock(p_session uuid) returns void
language plpgsql security definer set search_path = public as $$
declare s public.calibration_sessions;
begin
  select * into s from public.calibration_sessions where id = p_session for update;
  if s.id is null or not coalesce(public.has_role(s.company_id, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if s.status <> 'open' then raise exception 'الجلسة مقفلة'; end if;
  update public.calibration_sessions set status = 'locked', locked_at = now(), locked_by = (select auth.uid()) where id = p_session;
end $$;
-- a locked session freezes its ratings
create or replace function public.hr4_cal_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.calibrated is distinct from old.calibrated and exists(select 1 from public.calibration_sessions s join public.employees e on e.id = new.employee_id
       where s.cycle_id = new.cycle_id and s.status = 'locked' and (s.department_id is null or s.department_id = e.department_id)) then
    raise exception 'المعايرة مقفلة لهذه الدورة'; end if;
  return new;
end $$;
revoke all on function public.hr4_cal_guard() from public, anon, authenticated;
drop trigger if exists reviews_cal_guard on public.reviews;
create trigger reviews_cal_guard before update of calibrated on public.reviews for each row execute function public.hr4_cal_guard();

-- ================= 5. merit matrix and the annual bonus plan (gap «ربط الأداء بالزيادة والمكافأة») =================
create table if not exists public.merit_matrix (
  company_id uuid not null references public.companies(id) on delete cascade,
  rating int not null check (rating between 1 and 5),
  band text not null check (band in ('low', 'mid', 'high')),                 -- the salary's place in its grade (compa-ratio)
  pct numeric(5,2) not null check (pct between 0 and 100),
  primary key (company_id, rating, band));
alter table public.merit_matrix enable row level security;
revoke all on public.merit_matrix from anon, authenticated;
grant select on public.merit_matrix to authenticated;
drop policy if exists mm_read on public.merit_matrix;
create policy mm_read on public.merit_matrix for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_pay')));
alter table public.companies add column if not exists merit_bands jsonb not null default '{"low":0.9,"high":1.1}';

create or replace function public.merit_matrix_set(p_company uuid, p_cells jsonb, p_low numeric, p_high numeric) returns void
language plpgsql security definer set search_path = public as $$
declare x jsonb;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_low is null or p_high is null or p_low <= 0 or p_high <= p_low or p_high > 3 then raise exception 'حدود موقع الراتب غير صحيحة'; end if;
  if jsonb_typeof(coalesce(p_cells, '[]')) <> 'array' or jsonb_array_length(coalesce(p_cells, '[]')) > 15 then raise exception 'خلايا المصفوفة غير صحيحة'; end if;
  delete from public.merit_matrix where company_id = p_company;
  for x in select * from jsonb_array_elements(coalesce(p_cells, '[]')) loop
    insert into public.merit_matrix(company_id, rating, band, pct) values (p_company, (x->>'rating')::int, x->>'band', round((x->>'pct')::numeric, 2));
  end loop;
  update public.companies set merit_bands = jsonb_build_object('low', p_low, 'high', p_high) where id = p_company;
end $$;

-- fills an open salary review from the matrix: rating (after calibration) × the salary's place in its grade; may scale to the budget
-- and never passes the grade's maximum
create or replace function public.merit_apply(p_review uuid, p_cycle uuid, p_fit boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare sr public.salary_reviews; b jsonb; r record; f numeric := 1; tot numeric := 0; budget numeric; n int := 0; skipped int := 0; capped int := 0; v_pct numeric; nb numeric;
begin
  select * into sr from public.salary_reviews where id = p_review for update;
  if sr.id is null or not coalesce(public.has_role(sr.company_id, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if sr.status <> 'open' then raise exception 'المراجعة مغلقة للاقتراحات'; end if;
  if not exists(select 1 from public.review_cycles where id = p_cycle and company_id = sr.company_id) then raise exception 'دورة التقييم غير موجودة'; end if;
  if not exists(select 1 from public.merit_matrix where company_id = sr.company_id) then raise exception 'أدخل مصفوفة الزيادات أولا'; end if;
  select merit_bands into b from public.companies where id = sr.company_id;
  create temp table if not exists hr4_merit(employee_id uuid primary key, cur numeric, mpct numeric, gmax numeric, note text) on commit drop;
  delete from hr4_merit where employee_id is not null;
  for r in select l.employee_id, l.cur_basic, g.min_basic, g.max_basic, (select least(5, greatest(1, round(coalesce(v.calibrated, v.overall))))::int from public.reviews v
              where v.cycle_id = p_cycle and v.employee_id = l.employee_id and v.status = 'approved' limit 1) rt
             from public.salary_review_lines l join public.employees e on e.id = l.employee_id left join public.job_grades g on g.id = e.grade_id
            where l.review_id = p_review and (sr.company_id in (select public.unscoped_cos()) or public.emp_branch_ok(sr.company_id, l.employee_id)) loop
    if r.rt is null then skipped := skipped + 1; continue; end if;
    select m.pct into v_pct from public.merit_matrix m where m.company_id = sr.company_id and m.rating = r.rt
       and m.band = case when r.min_basic is null or r.max_basic is null or r.max_basic + r.min_basic = 0 then 'mid'
                         when r.cur_basic / ((r.min_basic + r.max_basic) / 2) < (b->>'low')::numeric then 'low'
                         when r.cur_basic / ((r.min_basic + r.max_basic) / 2) > (b->>'high')::numeric then 'high' else 'mid' end;
    insert into hr4_merit values (r.employee_id, r.cur_basic, coalesce(v_pct, 0), r.max_basic, 'مصفوفة الزيادات: التقدير ' || r.rt);
  end loop;
  select coalesce(sum(cur * mpct / 100), 0) into tot from hr4_merit;
  select coalesce(sum(cur_basic), 0) * sr.budget_pct / 100 into budget from public.salary_review_lines where review_id = p_review;
  if p_fit and tot > budget and tot > 0 then f := budget / tot; end if;
  for r in select * from hr4_merit loop
    v_pct := round(r.mpct * f, 2); nb := round(r.cur * (1 + v_pct / 100), 2);
    if r.gmax is not null and nb > r.gmax and r.cur < r.gmax then v_pct := round((r.gmax / r.cur - 1) * 100, 2); nb := r.gmax; capped := capped + 1;
    elsif r.gmax is not null and r.cur >= r.gmax then v_pct := 0; nb := r.cur; capped := capped + 1; end if;
    update public.salary_review_lines set pct = v_pct, new_basic = nb, reason = left(r.note || case when f < 1 then ' · مُعدّلة للميزانية' else '' end, 300),
      proposed_by = (select auth.uid()), proposed_at = now() where review_id = p_review and employee_id = r.employee_id;
    n := n + 1;
  end loop;
  return jsonb_build_object('lines', n, 'skipped', skipped, 'capped', capped, 'factor', round(f, 4), 'increase', round(tot * f, 2), 'budget', round(budget, 2));
end $$;

create table if not exists public.bonus_plans (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  year int not null check (year between 2020 and 2100),
  title text not null check (length(btrim(title)) between 2 and 150),
  base text not null default 'basic' check (base in ('basic', 'gross')),          -- annual basic, or basic + housing + transport
  target_pct numeric(6,2) not null default 0 check (target_pct between 0 and 500),  -- % of the annual base, unless the grade has its own
  grade_targets jsonb not null default '{}',
  rating_factors jsonb not null default '{"1":0,"2":50,"3":100,"4":120,"5":150}',
  company_factor numeric(6,2) not null default 100 check (company_factor between 0 and 300),
  cycle_id uuid references public.review_cycles(id) on delete set null,
  prorate boolean not null default true,
  min_months int not null default 3 check (min_months between 0 and 12),
  status text not null default 'draft' check (status in ('draft', 'approved', 'paid', 'cancelled')),
  approved_by uuid, approved_at timestamptz,
  created_by uuid default auth.uid(), created_at timestamptz not null default now());
create table if not exists public.bonus_lines (
  plan_id uuid not null references public.bonus_plans(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  base numeric(12,2) not null, target_pct numeric(6,2) not null, rating numeric(3,2), perf_factor numeric(6,2), months numeric(5,2),
  amount numeric(12,2) not null default 0, override numeric(12,2) check (override is null or override >= 0), note text check (note is null or length(note) <= 300),
  paid_run uuid references public.payroll_runs(id) on delete set null,
  primary key (plan_id, employee_id));
create index if not exists bonus_plans_company_id_fk on public.bonus_plans(company_id);
create index if not exists bonus_plans_cycle_id_fk on public.bonus_plans(cycle_id);
create index if not exists bonus_lines_company_id_fk on public.bonus_lines(company_id);
create index if not exists bonus_lines_employee_id_fk on public.bonus_lines(employee_id);
create index if not exists bonus_lines_paid_run_fk on public.bonus_lines(paid_run);
alter table public.bonus_plans enable row level security;
alter table public.bonus_lines enable row level security;
revoke all on public.bonus_plans, public.bonus_lines from anon, authenticated;
grant select on public.bonus_plans, public.bonus_lines to authenticated;
drop policy if exists bp_read on public.bonus_plans;
create policy bp_read on public.bonus_plans for select using (company_id in (select public.role_cos(array['owner','admin','hr','finance'])) or company_id in (select public.perm_cos('hr_pay')));
drop policy if exists bl_read on public.bonus_lines;
create policy bl_read on public.bonus_lines for select using (company_id in (select public.role_cos(array['owner','admin','hr','finance'])) or company_id in (select public.perm_cos('hr_pay')));
drop policy if exists branch_scope on public.bonus_lines;
create policy branch_scope on public.bonus_lines as restrictive for select using ((company_id in (select public.unscoped_cos())) or public.emp_branch_ok(company_id, employee_id));
drop trigger if exists audit_bonus_plans on public.bonus_plans;
create trigger audit_bonus_plans after insert or delete or update on public.bonus_plans for each row execute function public.audit_trigger();

create or replace function public.bonus_plan_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare bid uuid := p_id; k text; v text;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if bid is not null and not exists(select 1 from public.bonus_plans where id = bid and company_id = p_company and status = 'draft') then raise exception 'الخطة غير موجودة أو ليست مسودة'; end if;
  if nullif(p->>'cycle_id', '') is not null and not exists(select 1 from public.review_cycles where id = (p->>'cycle_id')::uuid and company_id = p_company) then raise exception 'دورة التقييم غير موجودة'; end if;
  for k, v in select * from jsonb_each_text(coalesce(p->'grade_targets', '{}')) loop
    if not exists(select 1 from public.job_grades where id = k::uuid and company_id = p_company) or v::numeric not between 0 and 500 then raise exception 'نسب الدرجات غير صحيحة'; end if;
  end loop;
  for k in 1..5 loop
    if coalesce((p->'rating_factors'->>k::text)::numeric, -1) not between 0 and 300 then raise exception 'معامل الأداء لكل تقدير بين 0 و300%%'; end if;
  end loop;
  if bid is null then
    insert into public.bonus_plans(company_id, year, title, base, target_pct, grade_targets, rating_factors, company_factor, cycle_id, prorate, min_months)
    values (p_company, (p->>'year')::int, btrim(p->>'title'), coalesce(p->>'base', 'basic'), coalesce((p->>'target_pct')::numeric, 0), coalesce(p->'grade_targets', '{}'),
      p->'rating_factors', coalesce((p->>'company_factor')::numeric, 100), nullif(p->>'cycle_id', '')::uuid, coalesce((p->>'prorate')::boolean, true), coalesce((p->>'min_months')::int, 3))
    returning id into bid;
  else
    update public.bonus_plans set year = (p->>'year')::int, title = btrim(p->>'title'), base = coalesce(p->>'base', 'basic'), target_pct = coalesce((p->>'target_pct')::numeric, 0),
      grade_targets = coalesce(p->'grade_targets', '{}'), rating_factors = p->'rating_factors', company_factor = coalesce((p->>'company_factor')::numeric, 100),
      cycle_id = nullif(p->>'cycle_id', '')::uuid, prorate = coalesce((p->>'prorate')::boolean, true), min_months = coalesce((p->>'min_months')::int, 3)
     where id = bid and company_id = p_company;
  end if;
  return bid;
end $$;

-- one line per employee in service during the plan year: base × target % × performance factor × company factor × months/12
create or replace function public.bonus_plan_calc(p_plan uuid) returns int
language plpgsql security definer set search_path = public as $$
declare bp public.bonus_plans; ys date; ye date; td date := public.riyadh_today(); n int := 0; r record; mo numeric; rt numeric; pf numeric; tp numeric; base numeric; amt numeric;
begin
  select * into bp from public.bonus_plans where id = p_plan for update;
  if bp.id is null or not coalesce(public.has_role(bp.company_id, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if bp.status <> 'draft' then raise exception 'الخطة ليست مسودة'; end if;
  ys := make_date(bp.year, 1, 1); ye := make_date(bp.year, 12, 31);
  delete from public.bonus_lines l where l.plan_id = p_plan and not exists(select 1 from public.employees e where e.id = l.employee_id and (e.end_date is null or e.end_date >= td) and e.hire_date <= ye);
  for r in select e.* from public.employees e where e.company_id = bp.company_id and e.hire_date <= ye and (e.end_date is null or e.end_date >= td) and e.pay_basis = 'monthly'
             and (bp.company_id in (select public.unscoped_cos()) or public.emp_branch_ok(bp.company_id, e.id)) loop
    mo := round(((least(coalesce(r.end_date, ye), ye) - greatest(r.hire_date, ys) + 1)::numeric / (ye - ys + 1)) * 12, 2);
    rt := (select coalesce(v.calibrated, v.overall) from public.reviews v where v.cycle_id = bp.cycle_id and v.employee_id = r.id and v.status = 'approved' limit 1);
    pf := case when bp.cycle_id is null then 100 when rt is null then null else (bp.rating_factors->>least(5, greatest(1, round(rt)))::int::text)::numeric end;
    tp := coalesce((bp.grade_targets->>r.grade_id::text)::numeric, bp.target_pct);
    base := 12 * case bp.base when 'gross' then r.basic + r.housing + r.transport else r.basic end;
    amt := case when mo < bp.min_months or pf is null then 0
                else round(base * tp / 100 * pf / 100 * bp.company_factor / 100 * case when bp.prorate then mo / 12 else 1 end, 2) end;
    insert into public.bonus_lines(plan_id, employee_id, company_id, base, target_pct, rating, perf_factor, months, amount)
      values (p_plan, r.id, bp.company_id, base, tp, rt, pf, mo, amt)
      on conflict (plan_id, employee_id) do update set base = excluded.base, target_pct = excluded.target_pct, rating = excluded.rating, perf_factor = excluded.perf_factor,
        months = excluded.months, amount = excluded.amount;
    n := n + 1;
  end loop;
  return n;
end $$;
create or replace function public.bonus_line_set(p_plan uuid, p_emp uuid, p_override numeric, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare bp public.bonus_plans;
begin
  select * into bp from public.bonus_plans where id = p_plan;
  if bp.id is null or not coalesce(public.has_role(bp.company_id, array['owner','admin','hr']), false) or not coalesce(public.hr4_emp_ok(bp.company_id, p_emp), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if bp.status <> 'draft' then raise exception 'الخطة ليست مسودة'; end if;
  if public.my_employee(bp.company_id) is not distinct from p_emp and not coalesce(public.has_role(bp.company_id, array['owner']), false) then raise exception 'لا تعدّل مكافأتك' using errcode = '42501'; end if;
  if p_override is not null and p_override < 0 then raise exception 'المبلغ لا يقل عن صفر'; end if;
  if p_override is not null and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب تعديل المبلغ'; end if;
  update public.bonus_lines set override = round(p_override, 2), note = public.hr4_txt(p_note, 300) where plan_id = p_plan and employee_id = p_emp;
  if not found then raise exception 'الموظف ليس في الخطة'; end if;
end $$;
-- the general manager (owner or system admin) approves; HR prepared it (separation of duties, as payroll 0113)
create or replace function public.bonus_plan_approve(p_plan uuid) returns void
language plpgsql security definer set search_path = public as $$
declare bp public.bonus_plans;
begin
  select * into bp from public.bonus_plans where id = p_plan for update;
  if bp.id is null or not coalesce(public.has_role(bp.company_id, array['owner','admin']), false) then raise exception 'غير مصرح: الاعتماد للمالك أو مدير النظام' using errcode = '42501'; end if;
  if bp.status <> 'draft' then raise exception 'الخطة ليست مسودة'; end if;
  if not exists(select 1 from public.bonus_lines where plan_id = p_plan) then raise exception 'احسب الخطة أولا'; end if;
  update public.bonus_plans set status = 'approved', approved_by = (select auth.uid()), approved_at = now() where id = p_plan;
end $$;
-- pays an approved plan through a draft payroll run: each amount is added to the line's bonus (payroll_set_line keeps its own checks)
create or replace function public.bonus_plan_pay(p_plan uuid, p_run uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare bp public.bonus_plans; pr public.payroll_runs; l record; pl public.payroll_lines; paid int := 0; skip jsonb := '[]'; amt numeric;
begin
  select * into bp from public.bonus_plans where id = p_plan for update;
  if bp.id is null or not coalesce(public.has_role(bp.company_id, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if bp.status <> 'approved' then raise exception 'الخطة غير معتمدة'; end if;
  select * into pr from public.payroll_runs where id = p_run and company_id = bp.company_id;
  if pr.id is null or pr.status <> 'draft' then raise exception 'اختر مسير رواتب مسودة'; end if;
  for l in select * from public.bonus_lines where plan_id = p_plan and paid_run is null and coalesce(override, amount) > 0 loop
    amt := coalesce(l.override, l.amount);
    select * into pl from public.payroll_lines where run_id = p_run and employee_id = l.employee_id;
    if pl.run_id is null then skip := skip || jsonb_build_object('employee_id', l.employee_id, 'why', 'ليس في المسير'); continue; end if;
    begin
      perform public.payroll_set_line(p_run, l.employee_id, pl.overtime_hours, coalesce(pl.bonus, 0) + amt, pl.deductions, pl.damages);
      update public.bonus_lines set paid_run = p_run where plan_id = p_plan and employee_id = l.employee_id;
      paid := paid + 1;
    exception when others then skip := skip || jsonb_build_object('employee_id', l.employee_id, 'why', sqlerrm);
    end;
  end loop;
  if not exists(select 1 from public.bonus_lines where plan_id = p_plan and paid_run is null and coalesce(override, amount) > 0) then
    update public.bonus_plans set status = 'paid' where id = p_plan; end if;
  return jsonb_build_object('paid', paid, 'skipped', skip);
end $$;

-- ================= 6. performance improvement plan (gap «خطة تحسين الأداء») =================
create table if not exists public.pip_plans (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  manager_id uuid references public.employees(id) on delete set null,
  review_id uuid references public.reviews(id) on delete set null,
  reason text not null check (length(btrim(reason)) between 5 and 2000),
  goals jsonb not null default '[]' check (jsonb_typeof(goals) = 'array' and jsonb_array_length(goals) <= 10),
  support text check (support is null or length(support) <= 2000),
  start_on date not null, end_on date not null, check_every int not null default 14 check (check_every between 7 and 60),
  status text not null default 'draft' check (status in ('draft', 'active', 'extended', 'completed', 'failed', 'cancelled')),
  outcome_note text check (outcome_note is null or length(outcome_note) <= 2000),
  closed_at timestamptz, emp_ack_at timestamptz, emp_comment text check (emp_comment is null or length(emp_comment) <= 2000),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  check (end_on > start_on));
create table if not exists public.pip_checkins (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  pip_id uuid not null references public.pip_plans(id) on delete cascade,
  on_date date not null default current_date,
  progress text not null check (progress in ('on_track', 'at_risk', 'off_track')),
  note text not null check (length(btrim(note)) between 3 and 2000),
  by_user uuid default auth.uid(), by_name text, created_at timestamptz not null default now());
create index if not exists pip_plans_company_id_fk on public.pip_plans(company_id);
create index if not exists pip_plans_employee_id_fk on public.pip_plans(employee_id);
create index if not exists pip_plans_manager_id_fk on public.pip_plans(manager_id);
create index if not exists pip_plans_review_id_fk on public.pip_plans(review_id);
create index if not exists pip_checkins_company_id_fk on public.pip_checkins(company_id);
create index if not exists pip_checkins_pip_id_fk on public.pip_checkins(pip_id);
alter table public.pip_plans enable row level security;
alter table public.pip_checkins enable row level security;
revoke all on public.pip_plans, public.pip_checkins from anon, authenticated;
grant select on public.pip_plans, public.pip_checkins to authenticated;
drop policy if exists pip_read on public.pip_plans;
create policy pip_read on public.pip_plans for select using (
  company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_disc'))
  or employee_id in (select public.my_report_ids()) or (employee_id in (select public.my_emp_ids()) and status <> 'draft'));
drop policy if exists branch_scope on public.pip_plans;
create policy branch_scope on public.pip_plans as restrictive for select using ((company_id in (select public.unscoped_cos())) or public.emp_branch_ok(company_id, employee_id));
drop policy if exists pipc_read on public.pip_checkins;
create policy pipc_read on public.pip_checkins for select using (pip_id in (select p.id from public.pip_plans p));
drop trigger if exists audit_pip_plans on public.pip_plans;
create trigger audit_pip_plans after insert or delete or update on public.pip_plans for each row execute function public.audit_trigger();

create or replace function public.pip_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare pid uuid := p_id; e uuid := nullif(p->>'employee_id', '')::uuid; s date := nullif(p->>'start_on', '')::date; en date := nullif(p->>'end_on', '')::date; g jsonb; old public.pip_plans;
begin
  if pid is not null then select * into old from public.pip_plans where id = pid and company_id = p_company; e := old.employee_id;
    if old.id is null then raise exception 'الخطة غير موجودة'; end if;
    if old.status <> 'draft' then raise exception 'الخطة بدأت ولا تُعدّل، أضف متابعة أو أغلقها'; end if; end if;
  if e is null or not coalesce(public.hr4_emp_ok(p_company, e), false) or not coalesce((public.hr4_can(p_company, 'hr_disc') or public.hr4_is_mgr(p_company, e)), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if public.my_employee(p_company) is not distinct from e then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if s is null or en is null or en - s < 14 or en - s > 180 then raise exception 'مدة الخطة من 14 إلى 180 يوما'; end if;
  if jsonb_typeof(coalesce(p->'goals', '[]')) <> 'array' or jsonb_array_length(coalesce(p->'goals', '[]')) not between 1 and 10 then raise exception 'أضف من هدف إلى 10 أهداف'; end if;
  for g in select * from jsonb_array_elements(p->'goals') loop
    if length(btrim(coalesce(g->>'t', ''))) < 3 then raise exception 'اكتب كل هدف'; end if;
  end loop;
  if nullif(p->>'review_id', '') is not null and not exists(select 1 from public.reviews where id = (p->>'review_id')::uuid and employee_id = e) then raise exception 'التقييم غير موجود'; end if;
  if pid is null then
    insert into public.pip_plans(company_id, employee_id, manager_id, review_id, reason, goals, support, start_on, end_on, check_every)
    values (p_company, e, (select manager_id from public.employees where id = e), nullif(p->>'review_id', '')::uuid, btrim(p->>'reason'), p->'goals', public.hr4_txt(p->>'support', 2000), s, en,
      coalesce(nullif(p->>'check_every', '')::int, 14)) returning id into pid;
  else
    update public.pip_plans set reason = btrim(p->>'reason'), goals = p->'goals', support = public.hr4_txt(p->>'support', 2000), start_on = s, end_on = en,
      check_every = coalesce(nullif(p->>'check_every', '')::int, 14), review_id = nullif(p->>'review_id', '')::uuid where id = pid;
  end if;
  return pid;
end $$;
-- HR starts the plan (the employee then sees it); the manager or HR follows up; the employee acknowledges; HR closes it
create or replace function public.pip_start(p_pip uuid) returns void
language plpgsql security definer set search_path = public as $$
declare x public.pip_plans;
begin
  select * into x from public.pip_plans where id = p_pip for update;
  if x.id is null or not coalesce(public.has_role(x.company_id, array['owner','admin','hr']), false) or not coalesce(public.hr4_emp_ok(x.company_id, x.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if x.status <> 'draft' then raise exception 'الخطة بدأت'; end if;
  if exists(select 1 from public.pip_plans where employee_id = x.employee_id and status in ('active', 'extended')) then raise exception 'للموظف خطة قائمة'; end if;
  update public.pip_plans set status = 'active' where id = p_pip;
end $$;
create or replace function public.pip_checkin(p_pip uuid, p_progress text, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare x public.pip_plans;
begin
  select * into x from public.pip_plans where id = p_pip;
  if x.id is null or not coalesce(public.hr4_emp_ok(x.company_id, x.employee_id), false) or not coalesce((public.hr4_can(x.company_id, 'hr_disc') or public.hr4_is_mgr(x.company_id, x.employee_id)), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if x.status not in ('active', 'extended') then raise exception 'الخطة ليست قائمة'; end if;
  insert into public.pip_checkins(company_id, pip_id, on_date, progress, note, by_name)
    values (x.company_id, p_pip, public.riyadh_today(), p_progress, btrim(coalesce(p_note, '')), public.signer_name(x.company_id));
end $$;
create or replace function public.pip_ack(p_pip uuid, p_comment text) returns void
language plpgsql security definer set search_path = public as $$
declare x public.pip_plans; me uuid;
begin
  select * into x from public.pip_plans where id = p_pip for update;
  me := public.my_employee(x.company_id);
  if x.id is null or me is null or me <> x.employee_id or x.status = 'draft' then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if x.emp_ack_at is not null then raise exception 'سبق أن اطّلعت على الخطة'; end if;
  update public.pip_plans set emp_ack_at = now(), emp_comment = public.hr4_txt(p_comment, 2000) where id = p_pip;
end $$;
create or replace function public.pip_close(p_pip uuid, p_outcome text, p_note text, p_new_end date default null) returns void
language plpgsql security definer set search_path = public as $$
declare x public.pip_plans;
begin
  select * into x from public.pip_plans where id = p_pip for update;
  if x.id is null or not coalesce(public.has_role(x.company_id, array['owner','admin','hr']), false) or not coalesce(public.hr4_emp_ok(x.company_id, x.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if x.status not in ('draft', 'active', 'extended') then raise exception 'الخطة مغلقة'; end if;
  if p_outcome not in ('completed', 'extended', 'failed', 'cancelled') then raise exception 'النتيجة غير صحيحة'; end if;
  if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب ملخص النتيجة'; end if;
  if p_outcome = 'extended' then
    if x.status = 'draft' or p_new_end is null or p_new_end <= x.end_on or p_new_end > x.end_on + 90 then raise exception 'التمديد حتى 90 يوما بعد نهاية الخطة'; end if;
    update public.pip_plans set status = 'extended', end_on = p_new_end, outcome_note = btrim(p_note) where id = p_pip;
  else
    update public.pip_plans set status = p_outcome, outcome_note = btrim(p_note), closed_at = now() where id = p_pip;
  end if;
end $$;

-- ================= 7. development plans, training needs and training impact (gap «خطط التطوير الفردية…») =================
create table if not exists public.idp_items (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  year int not null check (year between 2020 and 2100),
  competency_id uuid references public.competencies(id) on delete set null,
  gap text check (gap is null or length(gap) <= 500),
  action text not null check (action in ('course', 'training', 'project', 'mentoring', 'reading', 'other')),
  title text not null check (length(btrim(title)) between 2 and 200),
  course_id uuid references public.courses(id) on delete set null,
  training_id uuid references public.trainings(id) on delete set null,
  due_on date,
  status text not null default 'planned' check (status in ('planned', 'in_progress', 'done', 'cancelled')),
  note text check (note is null or length(note) <= 1000),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), updated_at timestamptz);
create index if not exists idp_items_company_id_fk on public.idp_items(company_id);
create index if not exists idp_items_employee_id_fk on public.idp_items(employee_id);
create index if not exists idp_items_competency_id_fk on public.idp_items(competency_id);
create index if not exists idp_items_course_id_fk on public.idp_items(course_id);
create index if not exists idp_items_training_id_fk on public.idp_items(training_id);
alter table public.idp_items enable row level security;
revoke all on public.idp_items from anon, authenticated;
grant select on public.idp_items to authenticated;
drop policy if exists idp_read on public.idp_items;
create policy idp_read on public.idp_items for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_train'))
  or employee_id in (select public.my_emp_ids()) or employee_id in (select public.my_report_ids()));
drop policy if exists branch_scope on public.idp_items;
create policy branch_scope on public.idp_items as restrictive for select using ((company_id in (select public.unscoped_cos())) or public.emp_branch_ok(company_id, employee_id));

create table if not exists public.training_evals (
  training_id uuid not null references public.trainings(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  satisfaction int check (satisfaction between 1 and 5), relevance int check (relevance between 1 and 5), comment text check (comment is null or length(comment) <= 1000), fb_at timestamptz,
  pre_score numeric(5,2) check (pre_score between 0 and 100), post_score numeric(5,2) check (post_score between 0 and 100),
  impact int check (impact between 1 and 5), impact_note text check (impact_note is null or length(impact_note) <= 1000), impact_by uuid, impact_at timestamptz,
  primary key (training_id, employee_id));
create index if not exists training_evals_company_id_fk on public.training_evals(company_id);
create index if not exists training_evals_employee_id_fk on public.training_evals(employee_id);
alter table public.training_evals enable row level security;
revoke all on public.training_evals from anon, authenticated;
grant select on public.training_evals to authenticated;
drop policy if exists te_read on public.training_evals;
create policy te_read on public.training_evals for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_train'))
  or employee_id in (select public.my_emp_ids()) or employee_id in (select public.my_report_ids()));
drop policy if exists branch_scope on public.training_evals;
create policy branch_scope on public.training_evals as restrictive for select using ((company_id in (select public.unscoped_cos())) or public.emp_branch_ok(company_id, employee_id));

-- HR / hr_train, the direct manager or the employee himself writes his plan; the employee moves only the status of his own items
create or replace function public.idp_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare iid uuid := p_id; e uuid := nullif(p->>'employee_id', '')::uuid; me uuid := public.my_employee(p_company); o public.idp_items;
begin
  if iid is not null then select * into o from public.idp_items where id = iid and company_id = p_company; if o.id is null then raise exception 'البند غير موجود'; end if; e := o.employee_id; end if;
  if e is null or not coalesce(public.hr4_emp_ok(p_company, e), false) or not coalesce((public.hr4_can(p_company, 'hr_train') or public.hr4_is_mgr(p_company, e) or (me is not null and me = e)), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(p->>'action', '') not in ('course', 'training', 'project', 'mentoring', 'reading', 'other') then raise exception 'نوع النشاط غير صحيح'; end if;
  if length(btrim(coalesce(p->>'title', ''))) < 2 then raise exception 'اكتب النشاط'; end if;
  if nullif(p->>'competency_id', '') is not null and not exists(select 1 from public.competencies where id = (p->>'competency_id')::uuid and company_id = p_company) then raise exception 'الجدارة غير موجودة'; end if;
  if nullif(p->>'course_id', '') is not null and not exists(select 1 from public.courses where id = (p->>'course_id')::uuid and company_id = p_company) then raise exception 'الدورة غير موجودة'; end if;
  if nullif(p->>'training_id', '') is not null and not exists(select 1 from public.trainings where id = (p->>'training_id')::uuid and company_id = p_company) then raise exception 'التدريب غير موجود'; end if;
  if coalesce(p->>'status', 'planned') not in ('planned', 'in_progress', 'done', 'cancelled') then raise exception 'الحالة غير صحيحة'; end if;
  if iid is null then
    insert into public.idp_items(company_id, employee_id, year, competency_id, gap, action, title, course_id, training_id, due_on, status, note)
    values (p_company, e, coalesce(nullif(p->>'year', '')::int, extract(year from public.riyadh_today())::int), nullif(p->>'competency_id', '')::uuid, public.hr4_txt(p->>'gap', 500), p->>'action',
      btrim(p->>'title'), nullif(p->>'course_id', '')::uuid, nullif(p->>'training_id', '')::uuid, nullif(p->>'due_on', '')::date, coalesce(p->>'status', 'planned'), public.hr4_txt(p->>'note', 1000))
    returning id into iid;
  else
    update public.idp_items set year = coalesce(nullif(p->>'year', '')::int, year), competency_id = nullif(p->>'competency_id', '')::uuid, gap = public.hr4_txt(p->>'gap', 500), action = p->>'action',
      title = btrim(p->>'title'), course_id = nullif(p->>'course_id', '')::uuid, training_id = nullif(p->>'training_id', '')::uuid, due_on = nullif(p->>'due_on', '')::date,
      status = coalesce(p->>'status', status), note = public.hr4_txt(p->>'note', 1000), updated_at = now() where id = iid;
  end if;
  return iid;
end $$;
create or replace function public.idp_delete(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o public.idp_items;
begin
  select * into o from public.idp_items where id = p_id;
  if o.id is null or not coalesce(public.hr4_emp_ok(o.company_id, o.employee_id), false) or not coalesce((public.hr4_can(o.company_id, 'hr_train') or public.hr4_is_mgr(o.company_id, o.employee_id)), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  delete from public.idp_items where id = p_id;
end $$;
-- gaps of one employee (below the level his job description asks, or at level 1–2; the development notes of his last approved review) and the
-- courses / trainings named like them
create or replace function public.idp_suggest(p_emp uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare co uuid; me uuid;
begin
  select company_id into co from public.employees where id = p_emp;
  me := public.my_employee(co);
  if co is null or not coalesce(public.hr4_emp_ok(co, p_emp), false) or not coalesce((public.hr4_can(co, 'hr_train') or public.hr4_is_mgr(co, p_emp) or (me is not null and me = p_emp)), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'gaps', coalesce((select jsonb_agg(jsonb_build_object('competency_id', c.id, 'name', c.name, 'level', ec.level, 'required', jc.level,
        'courses', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'title', x.title)) from public.courses x where x.company_id = co and x.active and x.title ilike '%' || c.name || '%'), '[]'::jsonb),
        'trainings', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'title', t.title, 'start', t.start_date)) from public.trainings t
                                 where t.company_id = co and (t.start_date is null or t.start_date >= public.riyadh_today()) and t.title ilike '%' || c.name || '%'), '[]'::jsonb)) order by ec.level nulls first, c.name)
      from public.competencies c left join public.employee_competencies ec on ec.competency_id = c.id and ec.employee_id = p_emp
      left join public.jd_competencies jc on jc.competency_id = c.id and jc.jd_id = (select e.jd_id from public.employees e where e.id = p_emp)
     where c.company_id = co and ((jc.level is not null and coalesce(ec.level, 0) < jc.level) or ec.level <= 2)), '[]'::jsonb),
    'review', (select jsonb_build_object('improvements', r.improvements, 'overall', coalesce(r.calibrated, r.overall)) from public.reviews r join public.review_cycles y on y.id = r.cycle_id
                where r.employee_id = p_emp and r.status = 'approved' order by y.period_end desc limit 1));
end $$;
-- training needs: per competency how many people sit at level 1–2, what is planned for them, and the courses that match
create or replace function public.tna_report(p_company uuid, p_year int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today();
begin
  if not coalesce(public.hr4_can(p_company, 'hr_train'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(x order by (x->>'weak')::int desc, x->>'name') from (
    select jsonb_build_object('competency_id', c.id, 'name', c.name, 'category', c.category,
      'assessed', count(ec.employee_id), 'weak', count(ec.employee_id) filter (where ec.level <= 2), 'avg', round(avg(ec.level), 2),
      'planned', (select count(*) from public.idp_items i where i.company_id = p_company and i.competency_id = c.id and i.year = p_year and i.status <> 'cancelled'),
      'done', (select count(*) from public.idp_items i where i.company_id = p_company and i.competency_id = c.id and i.year = p_year and i.status = 'done'),
      'courses', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'title', x.title)) from public.courses x where x.company_id = p_company and x.active and x.title ilike '%' || c.name || '%'), '[]'::jsonb),
      'depts', coalesce((select jsonb_object_agg(coalesce(d.name, '—'), d.n) from (select dd.name, count(*) n from public.employee_competencies e2 join public.employees em on em.id = e2.employee_id
           left join public.departments dd on dd.id = em.department_id where e2.competency_id = c.id and e2.level <= 2 and (em.end_date is null or em.end_date >= td) group by dd.name) d), '{}'::jsonb)) x
    from public.competencies c left join public.employee_competencies ec on ec.competency_id = c.id
      and exists(select 1 from public.employees em where em.id = ec.employee_id and (em.end_date is null or em.end_date >= td)
                 and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, em.id)))
   where c.company_id = p_company group by c.id) s), '[]'::jsonb);
end $$;
-- the attendee rates the training (once he is on its list)
create or replace function public.training_feedback(p_training uuid, p_sat int, p_rel int, p_comment text) returns void
language plpgsql security definer set search_path = public as $$
declare co uuid; me uuid;
begin
  select company_id into co from public.trainings where id = p_training;
  me := public.my_employee(co);
  if co is null or me is null or not exists(select 1 from public.training_attendees where training_id = p_training and employee_id = me and status <> 'no_show') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_sat not between 1 and 5 or p_rel not between 1 and 5 then raise exception 'التقييم من 1 إلى 5'; end if;
  insert into public.training_evals(training_id, employee_id, company_id, satisfaction, relevance, comment, fb_at) values (p_training, me, co, p_sat, p_rel, public.hr4_txt(p_comment, 1000), now())
    on conflict (training_id, employee_id) do update set satisfaction = excluded.satisfaction, relevance = excluded.relevance, comment = excluded.comment, fb_at = now();
end $$;
create or replace function public.training_scores_set(p_training uuid, p_emp uuid, p_pre numeric, p_post numeric) returns void
language plpgsql security definer set search_path = public as $$
declare co uuid;
begin
  select company_id into co from public.trainings where id = p_training;
  if co is null or not coalesce(public.hr4_can(co, 'hr_train'), false) or not coalesce(public.hr4_emp_ok(co, p_emp), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.training_attendees where training_id = p_training and employee_id = p_emp) then raise exception 'الموظف ليس من المتدربين'; end if;
  if (p_pre is not null and p_pre not between 0 and 100) or (p_post is not null and p_post not between 0 and 100) then raise exception 'الدرجة من 0 إلى 100'; end if;
  insert into public.training_evals(training_id, employee_id, company_id, pre_score, post_score) values (p_training, p_emp, co, p_pre, p_post)
    on conflict (training_id, employee_id) do update set pre_score = excluded.pre_score, post_score = excluded.post_score;
end $$;
-- the manager (or HR) rates the effect on the job, usually some weeks after
create or replace function public.training_impact_set(p_training uuid, p_emp uuid, p_impact int, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare co uuid;
begin
  select company_id into co from public.trainings where id = p_training;
  if co is null or not coalesce(public.hr4_emp_ok(co, p_emp), false) or not coalesce((public.hr4_can(co, 'hr_train') or public.hr4_is_mgr(co, p_emp)), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.training_attendees where training_id = p_training and employee_id = p_emp and status = 'completed') then raise exception 'يقاس الأثر لمن أكمل التدريب'; end if;
  if p_impact not between 1 and 5 then raise exception 'الأثر من 1 إلى 5'; end if;
  insert into public.training_evals(training_id, employee_id, company_id, impact, impact_note, impact_by, impact_at) values (p_training, p_emp, co, p_impact, public.hr4_txt(p_note, 1000), (select auth.uid()), now())
    on conflict (training_id, employee_id) do update set impact = excluded.impact, impact_note = excluded.impact_note, impact_by = excluded.impact_by, impact_at = now();
end $$;
-- the year's training per employee (hours, cost share, courses passed) and per department against the training-plan budget, plus the
-- averages of satisfaction, test gain and impact for each training
create or replace function public.training_cost_report(p_company uuid, p_year int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.hr4_can(p_company, 'hr_train'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (with t as (select x.*, (select count(*) from public.training_attendees a where a.training_id = x.id and a.status <> 'no_show') n
                       from public.trainings x where x.company_id = p_company and extract(year from coalesce(x.start_date, x.created_at::date)) = p_year),
    per as (select a.employee_id, count(*) trainings, sum(coalesce(t.hours, 0)) filter (where a.status = 'completed') hours, sum(case when t.n > 0 then t.cost / t.n else 0 end) cost
              from public.training_attendees a join t on t.id = a.training_id where a.status <> 'no_show'
               and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, a.employee_id)) group by a.employee_id),
    crs as (select employee_id, count(distinct course_id) passed from public.course_attempts where company_id = p_company and passed and extract(year from taken_at) = p_year group by employee_id)
    select jsonb_build_object(
      'employees', coalesce((select jsonb_agg(jsonb_build_object('employee_id', e.id, 'name', e.full_name, 'department_id', e.department_id, 'trainings', coalesce(per.trainings, 0),
          'hours', coalesce(per.hours, 0), 'cost', round(coalesce(per.cost, 0), 2), 'courses', coalesce(crs.passed, 0)) order by coalesce(per.cost, 0) desc, e.full_name)
        from public.employees e left join per on per.employee_id = e.id left join crs on crs.employee_id = e.id
       where e.company_id = p_company and (e.end_date is null or e.end_date >= make_date(p_year, 1, 1)) and e.hire_date <= make_date(p_year, 12, 31)
         and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id))), '[]'::jsonb),
      'depts', coalesce((select jsonb_agg(jsonb_build_object('department_id', d.id, 'name', d.name, 'cost', round(coalesce((select sum(per.cost) from per join public.employees e on e.id = per.employee_id where e.department_id = d.id), 0), 2),
          'budget', (select sum(p.budget) from public.training_plans p where p.company_id = p_company and p.year = p_year and p.department_id = d.id and p.status <> 'cancelled')) order by d.name)
        from public.departments d where d.company_id = p_company), '[]'::jsonb),
      'budget_all', (select sum(p.budget) from public.training_plans p where p.company_id = p_company and p.year = p_year and p.status <> 'cancelled'),
      'cost_all', (select round(coalesce(sum(cost), 0), 2) from t),
      'trainings', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'title', t.title, 'start', t.start_date, 'cost', t.cost, 'hours', t.hours, 'attendees', t.n,
          'sat', (select round(avg(v.satisfaction), 2) from public.training_evals v where v.training_id = t.id), 'rel', (select round(avg(v.relevance), 2) from public.training_evals v where v.training_id = t.id),
          'gain', (select round(avg(v.post_score - v.pre_score), 2) from public.training_evals v where v.training_id = t.id and v.pre_score is not null and v.post_score is not null),
          'impact', (select round(avg(v.impact), 2) from public.training_evals v where v.training_id = t.id), 'answers', (select count(*) from public.training_evals v where v.training_id = t.id and v.fb_at is not null))
        order by t.start_date desc nulls last) from t), '[]'::jsonb)));
end $$;

-- ================= 8. job offer: approval and acceptance by link (gap «اعتماد العرض الوظيفي وقبوله إلكترونيا») =================
-- Approval: a salary inside the grade's range, under the company's limit and the position's budget is approved by HR; otherwise finance
-- then the general manager (the owner) approve it, as payroll's sign-off (0113). The candidate opens the offer by a private link, accepts it
-- by typing his name or declines it with a reason; the link stops at the offer's expiry date.
alter table public.companies add column if not exists offer_limit numeric(12,2) check (offer_limit is null or offer_limit >= 0);
create table if not exists public.job_offers (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  candidate_id uuid not null references public.candidates(id) on delete cascade,
  opening_id uuid references public.job_openings(id) on delete set null,
  position_id uuid references public.positions(id) on delete set null,
  grade_id uuid references public.job_grades(id) on delete set null,
  job_title text not null check (length(btrim(job_title)) between 2 and 120),
  basic numeric(12,2) not null check (basic >= 0), housing numeric(12,2) not null default 0 check (housing >= 0), transport numeric(12,2) not null default 0 check (transport >= 0),
  other_allow numeric(12,2) not null default 0 check (other_allow >= 0),
  benefits text check (benefits is null or length(benefits) <= 2000),
  start_on date, probation_days int check (probation_days between 0 and 180),            -- Art. 53: probation at most 180 days
  contract_type text not null default 'fixed' check (contract_type in ('fixed', 'indefinite')), contract_months int check (contract_months between 1 and 120),
  expires_on date not null,
  status text not null default 'draft' check (status in ('draft', 'pending', 'approved', 'sent', 'accepted', 'declined', 'expired', 'withdrawn')),
  reasons text[] not null default '{}', needs text[] not null default '{}',
  fin_by uuid, fin_at timestamptz, gm_by uuid, gm_at timestamptz, decided_note text check (decided_note is null or length(decided_note) <= 500),
  sent_at timestamptz, responded_at timestamptz, signer_name text check (signer_name is null or length(signer_name) <= 150), response_note text check (response_note is null or length(response_note) <= 1000),
  response_ip text, employee_id uuid references public.employees(id) on delete set null,
  created_by uuid default auth.uid(), created_at timestamptz not null default now());
create index if not exists job_offers_company_id_fk on public.job_offers(company_id);
create index if not exists job_offers_candidate_id_fk on public.job_offers(candidate_id);
create index if not exists job_offers_opening_id_fk on public.job_offers(opening_id);
create index if not exists job_offers_position_id_fk on public.job_offers(position_id);
create index if not exists job_offers_grade_id_fk on public.job_offers(grade_id);
create index if not exists job_offers_employee_id_fk on public.job_offers(employee_id);
alter table public.job_offers enable row level security;
revoke all on public.job_offers from anon, authenticated;
grant select on public.job_offers to authenticated;
drop policy if exists jof_read on public.job_offers;
create policy jof_read on public.job_offers for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_recruit'))
  or (company_id in (select public.role_cos(array['finance'])) and status <> 'draft'));
drop trigger if exists audit_job_offers on public.job_offers;
create trigger audit_job_offers after insert or delete or update on public.job_offers for each row execute function public.audit_trigger();

create or replace function public.offer_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare oid_ uuid := p_id; c public.candidates; o public.job_offers; pos public.positions;
begin
  if not coalesce(public.hr4_can(p_company, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if oid_ is not null then select * into o from public.job_offers where id = oid_ and company_id = p_company;
    if o.id is null then raise exception 'العرض غير موجود'; end if;
    if o.status <> 'draft' then raise exception 'العرض أُرسل للاعتماد ولا يُعدّل'; end if; end if;
  select * into c from public.candidates where id = coalesce(o.candidate_id, nullif(p->>'candidate_id', '')::uuid) and company_id = p_company;
  if c.id is null then raise exception 'المرشح غير موجود'; end if;
  if c.stage in ('hired', 'rejected') then raise exception 'لا يُقدَّم عرض لمرشح مرحلته منتهية'; end if;
  if nullif(p->>'position_id', '') is not null then select * into pos from public.positions where id = (p->>'position_id')::uuid and company_id = p_company;
    if pos.id is null then raise exception 'المنصب غير موجود'; end if; end if;
  if nullif(p->>'grade_id', '') is not null and not exists(select 1 from public.job_grades where id = (p->>'grade_id')::uuid and company_id = p_company) then raise exception 'الدرجة غير موجودة'; end if;
  if coalesce(nullif(p->>'basic', '')::numeric, -1) < 0 then raise exception 'أدخل الراتب الأساسي'; end if;
  if nullif(p->>'expires_on', '') is null or (p->>'expires_on')::date < public.riyadh_today() then raise exception 'حدد تاريخ انتهاء العرض'; end if;
  if nullif(p->>'probation_days', '') is not null and (p->>'probation_days')::int not between 0 and 180 then raise exception 'فترة التجربة لا تزيد على 180 يوما — م53'; end if;
  if coalesce(p->>'contract_type', 'fixed') = 'fixed' and nullif(p->>'contract_months', '') is null then raise exception 'حدد مدة العقد بالأشهر'; end if;
  if oid_ is null then
    insert into public.job_offers(company_id, candidate_id, opening_id, position_id, grade_id, job_title, basic, housing, transport, other_allow, benefits, start_on, probation_days, contract_type, contract_months, expires_on)
    values (p_company, c.id, c.opening_id, pos.id, coalesce(nullif(p->>'grade_id', '')::uuid, pos.grade_id),
      coalesce(public.hr4_txt(p->>'job_title', 120), pos.title, (select title from public.job_openings where id = c.opening_id)),
      (p->>'basic')::numeric, coalesce(nullif(p->>'housing', '')::numeric, 0), coalesce(nullif(p->>'transport', '')::numeric, 0), coalesce(nullif(p->>'other_allow', '')::numeric, 0),
      public.hr4_txt(p->>'benefits', 2000), nullif(p->>'start_on', '')::date, nullif(p->>'probation_days', '')::int, coalesce(p->>'contract_type', 'fixed'),
      case when coalesce(p->>'contract_type', 'fixed') = 'fixed' then nullif(p->>'contract_months', '')::int end, (p->>'expires_on')::date) returning id into oid_;
  else
    update public.job_offers set position_id = pos.id, grade_id = coalesce(nullif(p->>'grade_id', '')::uuid, pos.grade_id), job_title = coalesce(public.hr4_txt(p->>'job_title', 120), pos.title, job_title),
      basic = (p->>'basic')::numeric, housing = coalesce(nullif(p->>'housing', '')::numeric, 0), transport = coalesce(nullif(p->>'transport', '')::numeric, 0),
      other_allow = coalesce(nullif(p->>'other_allow', '')::numeric, 0), benefits = public.hr4_txt(p->>'benefits', 2000), start_on = nullif(p->>'start_on', '')::date,
      probation_days = nullif(p->>'probation_days', '')::int, contract_type = coalesce(p->>'contract_type', 'fixed'),
      contract_months = case when coalesce(p->>'contract_type', 'fixed') = 'fixed' then nullif(p->>'contract_months', '')::int end, expires_on = (p->>'expires_on')::date,
      decided_note = null where id = oid_;
  end if;
  return oid_;
end $$;

create or replace function public.offer_submit(p_offer uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare o public.job_offers; g public.job_grades; lim numeric; bud numeric; rs text[] := '{}'; gross numeric;
begin
  select * into o from public.job_offers where id = p_offer for update;
  if o.id is null or not coalesce(public.hr4_can(o.company_id, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.status <> 'draft' then raise exception 'العرض ليس مسودة'; end if;
  if o.expires_on < public.riyadh_today() then raise exception 'انتهى تاريخ العرض، عدّله أولا'; end if;
  gross := o.basic + o.housing + o.transport + o.other_allow;
  select * into g from public.job_grades where id = o.grade_id;
  if g.id is not null and (o.basic < g.min_basic or o.basic > g.max_basic) then rs := array_append(rs, 'out_of_range'); end if;
  select offer_limit into lim from public.companies where id = o.company_id;
  if lim is not null and gross > lim then rs := array_append(rs, 'over_limit'); end if;
  select budget_monthly into bud from public.positions where id = o.position_id;
  if bud is not null and gross > bud then rs := array_append(rs, 'over_budget'); end if;
  update public.job_offers set reasons = rs, needs = case when cardinality(rs) = 0 then '{}' else array['fin', 'gm'] end,
    status = case when cardinality(rs) = 0 then 'approved' else 'pending' end, fin_by = null, fin_at = null, gm_by = null, gm_at = null, decided_note = null where id = p_offer;
  return jsonb_build_object('status', case when cardinality(rs) = 0 then 'approved' else 'pending' end, 'reasons', to_jsonb(rs));
end $$;
-- finance, then the general manager (owner); a refusal returns the offer to HR as a draft with the reason
create or replace function public.offer_decide(p_offer uuid, p_approve boolean, p_note text) returns text
language plpgsql security definer set search_path = public as $$
declare o public.job_offers; st text;
begin
  select * into o from public.job_offers where id = p_offer for update;
  if o.id is null or o.status <> 'pending' or cardinality(o.needs) = 0 then raise exception 'العرض ليس بانتظار الاعتماد'; end if;
  if o.needs[1] = 'fin' and not coalesce(public.has_role(o.company_id, array['finance', 'owner']), false) then raise exception 'غير مصرح: الاعتماد للمالية' using errcode = '42501'; end if;
  if o.needs[1] = 'gm' and not coalesce(public.has_role(o.company_id, array['owner']), false) then raise exception 'غير مصرح: الاعتماد للمدير العام (المالك)' using errcode = '42501'; end if;
  if o.needs[1] = 'gm' and o.fin_by is not distinct from (select auth.uid()) and exists(select 1 from public.members m where m.company_id = o.company_id and m.role = 'finance' and m.user_id <> (select auth.uid())) then
    raise exception 'المالية اعتمدت، والاعتماد الأخير لشخص آخر'; end if;
  if not coalesce(p_approve, false) then
    if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الإعادة'; end if;
    update public.job_offers set status = 'draft', needs = '{}', decided_note = btrim(p_note) where id = p_offer; return 'draft'; end if;
  if o.needs[1] = 'fin' then update public.job_offers set fin_by = (select auth.uid()), fin_at = now(), needs = o.needs[2:], status = case when cardinality(o.needs) = 1 then 'approved' else 'pending' end where id = p_offer;
  else update public.job_offers set gm_by = (select auth.uid()), gm_at = now(), needs = o.needs[2:], status = case when cardinality(o.needs) = 1 then 'approved' else 'pending' end where id = p_offer; end if;
  select status into st from public.job_offers where id = p_offer;
  return st;
end $$;
-- the private link for the candidate (valid to the end of the expiry day, Riyadh time); a new link replaces the old one
create or replace function public.offer_send(p_offer uuid) returns text
language plpgsql security definer set search_path = public as $$
declare o public.job_offers; t text;
begin
  select * into o from public.job_offers where id = p_offer for update;
  if o.id is null or not coalesce(public.hr4_can(o.company_id, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.status not in ('approved', 'sent') then raise exception 'العرض غير معتمد'; end if;
  if o.expires_on < public.riyadh_today() then raise exception 'انتهى تاريخ العرض'; end if;
  t := public.hr4_link_new(o.company_id, 'offer', o.id, o.candidate_id, ((o.expires_on + 1)::timestamp at time zone 'Asia/Riyadh'));
  update public.job_offers set status = 'sent', sent_at = now() where id = p_offer;
  update public.candidates set stage = 'offer' where id = o.candidate_id and stage in ('applied', 'screening', 'interview');
  return t;
end $$;
create or replace function public.offer_withdraw(p_offer uuid, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare o public.job_offers;
begin
  select * into o from public.job_offers where id = p_offer for update;
  if o.id is null or not coalesce(public.hr4_can(o.company_id, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.status in ('accepted', 'declined', 'withdrawn') then raise exception 'لا يُسحب عرض حالته منتهية'; end if;
  if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب السحب'; end if;
  update public.job_offers set status = 'withdrawn', decided_note = btrim(p_note) where id = p_offer;
  update public.hr_links set expires_at = least(expires_at, now()) where kind = 'offer' and ref_id = p_offer and expires_at > now();
end $$;
-- an accepted offer becomes the employee (hire_candidate keeps its own checks) and takes the offer's position and grade
create or replace function public.offer_hire(p_offer uuid, p_emp jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.job_offers; eid uuid;
begin
  select * into o from public.job_offers where id = p_offer for update;
  if o.id is null or not coalesce(public.has_role(o.company_id, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.status <> 'accepted' then raise exception 'العرض لم يُقبل'; end if;
  if o.employee_id is not null then raise exception 'عُيّن صاحب العرض من قبل'; end if;
  eid := public.hire_candidate(o.candidate_id, coalesce(p_emp, '{}') || jsonb_strip_nulls(jsonb_build_object('job_title', o.job_title, 'basic', o.basic, 'housing', o.housing, 'transport', o.transport,
    'hire_date', coalesce(p_emp->>'hire_date', o.start_on::text),
    'probation_end', case when coalesce(o.probation_days, 0) > 0 then (coalesce(nullif(p_emp->>'hire_date', '')::date, o.start_on, public.riyadh_today()) + o.probation_days - 1)::text end,
    'department_id', coalesce(nullif(p_emp->>'department_id', ''), (select department_id::text from public.positions where id = o.position_id)))));
  perform set_config('waad.job_source', 'hire', true);
  update public.employees set grade_id = coalesce(grade_id, o.grade_id), position_id = coalesce(position_id, case when exists(select 1 from public.positions where id = o.position_id and status = 'active') then o.position_id end)
   where id = eid;
  perform set_config('waad.job_source', '', true);
  update public.job_offers set employee_id = eid where id = p_offer;
  return eid;
end $$;

-- ================= 9. talent pool with consent and former-employee check (gaps «مخزون المرشحين», «أهلية إعادة التوظيف») =================
alter table public.candidates add column if not exists pool boolean not null default false;
alter table public.candidates add column if not exists pool_until date;
alter table public.candidates add column if not exists pool_consent_at timestamptz;
alter table public.candidates add column if not exists pool_consent_how text check (pool_consent_how is null or length(pool_consent_how) <= 200);
alter table public.candidates add column if not exists skills text[] not null default '{}';
alter table public.candidates add column if not exists pool_from uuid references public.candidates(id) on delete set null;
alter table public.candidates add column if not exists former_emp_id uuid references public.employees(id) on delete set null;
create index if not exists candidates_pool_from_fk on public.candidates(pool_from);
create index if not exists candidates_former_emp_id_fk on public.candidates(former_emp_id);
create index if not exists candidates_pool on public.candidates(company_id) where pool;
alter table public.employees add column if not exists rehire text check (rehire in ('yes', 'no', 'conditional'));
alter table public.employees add column if not exists rehire_note text check (rehire_note is null or length(rehire_note) <= 500);
alter table public.employees add column if not exists exit_regretted boolean;

-- a candidate who once worked here (same ID number, mobile or e-mail, service ended) is marked for HR
create or replace function public.hr4_cand_former_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare ph text := right(regexp_replace(coalesce(new.phone, ''), '[^0-9]', '', 'g'), 9);
begin
  new.former_emp_id := (select e.id from public.employees e where e.company_id = new.company_id and e.end_date is not null and e.end_date < public.riyadh_today()
      and ((new.national_id is not null and e.national_id = new.national_id) or (length(ph) = 9 and right(regexp_replace(coalesce(e.phone, ''), '[^0-9]', '', 'g'), 9) = ph)
           or (new.email is not null and lower(e.email) = lower(btrim(new.email))))
     order by e.end_date desc limit 1);
  return new;
end $$;
revoke all on function public.hr4_cand_former_trg() from public, anon, authenticated;
drop trigger if exists candidates_former on public.candidates;
create trigger candidates_former before insert or update of national_id, phone, email on public.candidates for each row execute function public.hr4_cand_former_trg();
update public.candidates c set former_emp_id = (select e.id from public.employees e where e.company_id = c.company_id and e.end_date is not null and e.end_date < current_date
    and ((c.national_id is not null and e.national_id = c.national_id) or (c.email is not null and lower(e.email) = lower(c.email))) order by e.end_date desc limit 1)
 where c.stage <> 'hired' and (c.national_id is not null or c.email is not null);

create or replace function public.rehire_set(p_emp uuid, p_rehire text, p_note text, p_regretted boolean) returns void
language plpgsql security definer set search_path = public as $$
declare e public.employees;
begin
  select * into e from public.employees where id = p_emp;
  if e.id is null or not coalesce(public.has_role(e.company_id, array['owner','admin','hr']), false) or not coalesce(public.hr4_emp_ok(e.company_id, p_emp), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if e.end_date is null then raise exception 'أهلية إعادة التوظيف تُحدَّد عند انتهاء الخدمة'; end if;
  if p_rehire is not null and p_rehire not in ('yes', 'no', 'conditional') then raise exception 'القيمة غير صحيحة'; end if;
  if p_rehire in ('no', 'conditional') and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  update public.employees set rehire = p_rehire, rehire_note = public.hr4_txt(p_note, 500), exit_regretted = p_regretted where id = p_emp;
end $$;
create or replace function public.candidate_former(p_cand uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c public.candidates;
begin
  select * into c from public.candidates where id = p_cand;
  if c.id is null or not coalesce(public.hr4_can(c.company_id, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if c.former_emp_id is null then return null; end if;
  return (select jsonb_build_object('id', e.id, 'name', e.full_name, 'emp_no', e.emp_no, 'job_title', e.job_title, 'hire_date', e.hire_date, 'end_date', e.end_date, 'end_reason', e.end_reason,
      'rehire', e.rehire, 'rehire_note', e.rehire_note, 'regretted', e.exit_regretted) from public.employees e where e.id = c.former_emp_id);
end $$;

-- keep a good candidate (1–24 months); he is searchable for new openings once he agreed (by the link, or HR records how he agreed)
create or replace function public.pool_add(p_cand uuid, p_months int, p_skills text[]) returns void
language plpgsql security definer set search_path = public as $$
declare c public.candidates;
begin
  select * into c from public.candidates where id = p_cand for update;
  if c.id is null or not coalesce(public.hr4_can(c.company_id, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if c.stage = 'hired' then raise exception 'المرشح عُيّن'; end if;
  if coalesce(p_months, 0) not between 1 and 24 then raise exception 'مدة الحفظ من شهر إلى 24 شهرا'; end if;
  if cardinality(coalesce(p_skills, '{}')) > 30 then raise exception 'المهارات حتى 30'; end if;
  update public.candidates set pool = true, pool_until = (public.riyadh_today() + make_interval(months => p_months))::date,
    skills = (select coalesce(array_agg(distinct left(btrim(s), 60)), '{}') from unnest(coalesce(p_skills, '{}')) s where btrim(s) <> '') where id = p_cand;
end $$;
create or replace function public.pool_remove(p_cand uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c public.candidates;
begin
  select * into c from public.candidates where id = p_cand;
  if c.id is null or not coalesce(public.hr4_can(c.company_id, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.candidates set pool = false, pool_until = null where id = p_cand;
end $$;
create or replace function public.pool_consent_record(p_cand uuid, p_how text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.candidates;
begin
  select * into c from public.candidates where id = p_cand;
  if c.id is null or not coalesce(public.hr4_can(c.company_id, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not c.pool then raise exception 'أضف المرشح إلى المخزون أولا'; end if;
  if length(btrim(coalesce(p_how, ''))) < 5 then raise exception 'اكتب كيف وافق المرشح (مثال: رسالة بريد بتاريخ…)'; end if;
  update public.candidates set pool_consent_at = now(), pool_consent_how = left(btrim(p_how), 200) where id = p_cand;
end $$;
create or replace function public.pool_consent_link(p_cand uuid) returns text
language plpgsql security definer set search_path = public as $$
declare c public.candidates;
begin
  select * into c from public.candidates where id = p_cand;
  if c.id is null or not coalesce(public.hr4_can(c.company_id, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not c.pool then raise exception 'أضف المرشح إلى المخزون أولا'; end if;
  return public.hr4_link_new(c.company_id, 'consent', c.id, c.id, now() + interval '30 days');
end $$;
create or replace function public.pool_search(p_company uuid, p_q text, p_skills text[]) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare q text := nullif(btrim(coalesce(p_q, '')), '');
begin
  if not coalesce(public.hr4_can(p_company, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.full_name, 'phone', c.phone, 'email', c.email, 'skills', c.skills, 'until', c.pool_until,
      'consent', c.pool_consent_at is not null, 'opening', o.title, 'stage', c.stage, 'cv_score', c.cv_score, 'rating', c.rating, 'is_saudi', c.is_saudi, 'former', c.former_emp_id is not null,
      'match', (select count(*) from unnest(c.skills) s where s ilike any (select '%' || x || '%' from unnest(coalesce(p_skills, '{}')) x))) order by c.pool_until desc)
    from public.candidates c left join public.job_openings o on o.id = c.opening_id
   where c.company_id = p_company and c.pool and c.pool_until >= public.riyadh_today()
     and (q is null or c.full_name ilike '%' || q || '%' or coalesce(c.notes, '') ilike '%' || q || '%' or o.title ilike '%' || q || '%' or array_to_string(c.skills, ' ') ilike '%' || q || '%'
          or coalesce(c.cv_match::text, '') ilike '%' || q || '%')
     and (cardinality(coalesce(p_skills, '{}')) = 0 or exists(select 1 from unnest(c.skills) s, unnest(p_skills) x where s ilike '%' || x || '%'))), '[]'::jsonb);
end $$;
-- a pool candidate joins a new opening as a new application (his files stay on the first record, linked by pool_from)
create or replace function public.pool_attach(p_cand uuid, p_opening uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare c public.candidates; nid uuid;
begin
  select * into c from public.candidates where id = p_cand;
  if c.id is null or not coalesce(public.hr4_can(c.company_id, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not c.pool or c.pool_until < public.riyadh_today() then raise exception 'المرشح ليس في المخزون'; end if;
  if c.pool_consent_at is null then raise exception 'لم يوافق المرشح على حفظ بياناته بعد'; end if;
  if not exists(select 1 from public.job_openings where id = p_opening and company_id = c.company_id and status = 'open') then raise exception 'الوظيفة غير موجودة أو مغلقة'; end if;
  if exists(select 1 from public.candidates where opening_id = p_opening and (pool_from = p_cand or id = p_cand)) then raise exception 'المرشح في هذه الوظيفة بالفعل'; end if;
  insert into public.candidates(company_id, opening_id, full_name, full_name_en, email, phone, national_id, is_saudi, gender, stage, expected_salary, notes, source, skills, pool_from)
  values (c.company_id, p_opening, c.full_name, c.full_name_en, c.email, c.phone, c.national_id, c.is_saudi, c.gender, 'screening', c.expected_salary, c.notes, 'pool', c.skills, c.id) returning id into nid;
  return nid;
end $$;
-- personal data kept past the agreed period is deleted (PDPL: kept only as long as needed); HR presses it after seeing the count
create or replace function public.pool_expired(p_company uuid) returns int
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.hr4_can(p_company, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (select count(*) from public.candidates where company_id = p_company and pool and pool_until < public.riyadh_today() and stage <> 'hired'
            and not exists(select 1 from public.job_offers o where o.candidate_id = candidates.id and o.status in ('pending', 'approved', 'sent', 'accepted')));
end $$;
create or replace function public.pool_purge(p_company uuid) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  delete from public.candidates c where c.company_id = p_company and c.pool and c.pool_until < public.riyadh_today() and c.stage <> 'hired'
     and not exists(select 1 from public.job_offers o where o.candidate_id = c.id and o.status in ('pending', 'approved', 'sent', 'accepted'));
  get diagnostics n = row_count;
  return n;
end $$;

-- ================= 10. reference checks and candidate tests (gap «التحقق من المراجع واختبارات المرشحين») =================
alter table public.companies add column if not exists hire_checks_required boolean not null default false;
create table if not exists public.candidate_checks (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  candidate_id uuid not null references public.candidates(id) on delete cascade,
  kind text not null check (kind in ('reference', 'employment', 'education', 'certificate', 'license', 'identity', 'medical', 'other')),
  name text check (name is null or length(name) <= 150), org text check (org is null or length(org) <= 150), contact text check (contact is null or length(contact) <= 150),
  status text not null default 'pending' check (status in ('pending', 'verified', 'failed', 'na')),
  result text check (result is null or length(result) <= 1000),
  checked_by uuid, checked_at timestamptz, created_at timestamptz not null default now());
create index if not exists candidate_checks_company_id_fk on public.candidate_checks(company_id);
create index if not exists candidate_checks_candidate_id_fk on public.candidate_checks(candidate_id);
alter table public.candidate_checks enable row level security;
revoke all on public.candidate_checks from anon, authenticated;
grant select on public.candidate_checks to authenticated;
drop policy if exists cck_read on public.candidate_checks;
create policy cck_read on public.candidate_checks for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_recruit')));

create or replace function public.cand_check_save(p_cand uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare c public.candidates; cid uuid := p_id;
begin
  select * into c from public.candidates where id = p_cand;
  if c.id is null or not coalesce(public.hr4_can(c.company_id, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if cid is not null and not exists(select 1 from public.candidate_checks where id = cid and candidate_id = p_cand) then raise exception 'البند غير موجود'; end if;
  if coalesce(p->>'kind', '') not in ('reference', 'employment', 'education', 'certificate', 'license', 'identity', 'medical', 'other') then raise exception 'نوع التحقق غير صحيح'; end if;
  if coalesce(p->>'status', 'pending') not in ('pending', 'verified', 'failed', 'na') then raise exception 'الحالة غير صحيحة'; end if;
  if coalesce(p->>'status', 'pending') in ('verified', 'failed') and length(btrim(coalesce(p->>'result', ''))) < 3 then raise exception 'اكتب نتيجة التحقق'; end if;
  if cid is null then
    insert into public.candidate_checks(company_id, candidate_id, kind, name, org, contact, status, result, checked_by, checked_at)
    values (c.company_id, p_cand, p->>'kind', public.hr4_txt(p->>'name', 150), public.hr4_txt(p->>'org', 150), public.hr4_txt(p->>'contact', 150), coalesce(p->>'status', 'pending'),
      public.hr4_txt(p->>'result', 1000), case when coalesce(p->>'status', 'pending') <> 'pending' then (select auth.uid()) end, case when coalesce(p->>'status', 'pending') <> 'pending' then now() end)
    returning id into cid;
  else
    update public.candidate_checks set kind = p->>'kind', name = public.hr4_txt(p->>'name', 150), org = public.hr4_txt(p->>'org', 150), contact = public.hr4_txt(p->>'contact', 150),
      status = coalesce(p->>'status', 'pending'), result = public.hr4_txt(p->>'result', 1000),
      checked_by = case when coalesce(p->>'status', 'pending') <> 'pending' then (select auth.uid()) end, checked_at = case when coalesce(p->>'status', 'pending') <> 'pending' then now() end
     where id = cid;
  end if;
  return cid;
end $$;
create or replace function public.cand_check_delete(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare k public.candidate_checks;
begin
  select * into k from public.candidate_checks where id = p_id;
  if k.id is null or not coalesce(public.hr4_can(k.company_id, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  delete from public.candidate_checks where id = p_id;
end $$;
-- the usual checklist before hiring
create or replace function public.cand_checks_default(p_cand uuid) returns int
language plpgsql security definer set search_path = public as $$
declare c public.candidates; n int;
begin
  select * into c from public.candidates where id = p_cand;
  if c.id is null or not coalesce(public.hr4_can(c.company_id, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.candidate_checks(company_id, candidate_id, kind)
  select c.company_id, p_cand, k from unnest(array['identity', 'education', 'certificate', 'employment', 'reference', 'reference']) k
   where not exists(select 1 from public.candidate_checks x where x.candidate_id = p_cand);
  get diagnostics n = row_count;
  return n;
end $$;
-- with «لا تعيين قبل التحقق» on, a candidate with an open or failed check is not hired
create or replace function public.hr4_hire_checks_trg() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.stage = 'hired' and old.stage is distinct from 'hired' and coalesce((select hire_checks_required from public.companies where id = new.company_id), false)
     and exists(select 1 from public.candidate_checks k where k.candidate_id = new.id and k.status in ('pending', 'failed')) then
    raise exception 'أكمل التحقق من المراجع والشهادات قبل التعيين (بنود معلّقة أو غير مطابقة)'; end if;
  return new;
end $$;
revoke all on function public.hr4_hire_checks_trg() from public, anon, authenticated;
drop trigger if exists candidates_hire_checks on public.candidates;
create trigger candidates_hire_checks before update of stage on public.candidates for each row execute function public.hr4_hire_checks_trg();
create or replace function public.hire_checks_set(p_company uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.companies set hire_checks_required = coalesce(p_on, false) where id = p_company;
end $$;

-- a test: one of the company's e-learning courses with questions, taken by the candidate through a link and marked on the server
create table if not exists public.candidate_tests (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  candidate_id uuid not null references public.candidates(id) on delete cascade,
  course_id uuid not null references public.courses(id) on delete cascade,
  sent_at timestamptz not null default now(), due_at timestamptz not null,
  score int, total int, pct numeric(5,2), passed boolean, taken_at timestamptz);
create index if not exists candidate_tests_company_id_fk on public.candidate_tests(company_id);
create index if not exists candidate_tests_candidate_id_fk on public.candidate_tests(candidate_id);
create index if not exists candidate_tests_course_id_fk on public.candidate_tests(course_id);
alter table public.candidate_tests enable row level security;
revoke all on public.candidate_tests from anon, authenticated;
grant select on public.candidate_tests to authenticated;
drop policy if exists ctst_read on public.candidate_tests;
create policy ctst_read on public.candidate_tests for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_recruit')));
create or replace function public.cand_test_send(p_cand uuid, p_course uuid, p_days int) returns text
language plpgsql security definer set search_path = public as $$
declare c public.candidates; tid uuid; due timestamptz := now() + make_interval(days => least(greatest(coalesce(p_days, 3), 1), 30));
begin
  select * into c from public.candidates where id = p_cand;
  if c.id is null or not coalesce(public.hr4_can(c.company_id, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.courses where id = p_course and company_id = c.company_id and active) then raise exception 'الاختبار غير موجود'; end if;
  if not exists(select 1 from public.course_questions q join public.course_keys k on k.question_id = q.id where q.course_id = p_course) then raise exception 'أضف أسئلة بإجاباتها للدورة أولا'; end if;
  insert into public.candidate_tests(company_id, candidate_id, course_id, due_at) values (c.company_id, p_cand, p_course, due) returning id into tid;
  return public.hr4_link_new(c.company_id, 'test', tid, p_cand, due);
end $$;

-- ================= 11. interview booking (gap «جدولة المقابلات بالتقويم») =================
create table if not exists public.interview_slots (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  opening_id uuid not null references public.job_openings(id) on delete cascade,
  starts_at timestamptz not null,
  minutes int not null default 45 check (minutes between 10 and 240),
  mode text not null default 'onsite' check (mode in ('onsite', 'remote', 'phone')),
  place text check (place is null or length(place) <= 200), link text check (link is null or link ~ '^https://[^\s]{4,500}$'),
  interviewers uuid[] not null default '{}',
  candidate_id uuid references public.candidates(id) on delete set null,
  booked_at timestamptz,
  status text not null default 'open' check (status in ('open', 'cancelled')),
  created_by uuid default auth.uid(), created_at timestamptz not null default now());
create index if not exists interview_slots_company_id_fk on public.interview_slots(company_id);
create index if not exists interview_slots_opening_id_fk on public.interview_slots(opening_id, starts_at);
create index if not exists interview_slots_candidate_id_fk on public.interview_slots(candidate_id);
create index if not exists interview_slots_interviewers on public.interview_slots using gin(interviewers);
alter table public.interview_slots enable row level security;
revoke all on public.interview_slots from anon, authenticated;
grant select on public.interview_slots to authenticated;
drop policy if exists isl_read on public.interview_slots;
create policy isl_read on public.interview_slots for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_recruit'))
  or interviewers && array(select public.my_emp_ids()));

create or replace function public.slot_add(p_opening uuid, p_starts timestamptz[], p_minutes int, p_mode text, p_place text, p_link text, p_interviewers uuid[]) returns int
language plpgsql security definer set search_path = public as $$
declare o public.job_openings; t timestamptz; n int := 0; mins int := coalesce(p_minutes, 45);
begin
  select * into o from public.job_openings where id = p_opening;
  if o.id is null or not coalesce(public.hr4_can(o.company_id, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if cardinality(coalesce(p_starts, '{}')) not between 1 and 60 then raise exception 'أضف من موعد إلى 60 موعدا'; end if;
  if coalesce(p_mode, '') not in ('onsite', 'remote', 'phone') then raise exception 'نوع المقابلة غير صحيح'; end if;
  if p_mode = 'remote' and coalesce(p_link, '') !~ '^https://' then raise exception 'رابط الاجتماع يبدأ بـ https://'; end if;
  if exists(select 1 from unnest(coalesce(p_interviewers, '{}')) x where not exists(select 1 from public.employees e where e.id = x and e.company_id = o.company_id)) then raise exception 'المقابِل غير موجود'; end if;
  foreach t in array p_starts loop
    if t < now() then raise exception 'الموعد في الماضي'; end if;
    if exists(select 1 from public.interview_slots s where s.company_id = o.company_id and s.status = 'open' and s.interviewers && coalesce(p_interviewers, '{}')
                and tstzrange(s.starts_at, s.starts_at + make_interval(mins => s.minutes)) && tstzrange(t, t + make_interval(mins => mins))) then
      raise exception 'أحد المقابِلين لديه موعد آخر في %', to_char(t at time zone 'Asia/Riyadh', 'YYYY-MM-DD HH24:MI'); end if;
    insert into public.interview_slots(company_id, opening_id, starts_at, minutes, mode, place, link, interviewers)
      values (o.company_id, p_opening, t, mins, p_mode, public.hr4_txt(p_place, 200), public.hr4_txt(p_link, 500), coalesce(p_interviewers, '{}'));
    n := n + 1;
  end loop;
  return n;
end $$;
-- books a slot for a candidate (internal, used by HR and by the candidate's link): the candidate's interview fields follow the slot
create or replace function public.hr4_slot_book(p_slot uuid, p_cand uuid) returns void language plpgsql security definer set search_path = public as $$
declare s public.interview_slots; c public.candidates;
begin
  select * into s from public.interview_slots where id = p_slot for update;
  select * into c from public.candidates where id = p_cand;
  if s.id is null or c.id is null or s.opening_id <> c.opening_id or s.status <> 'open' then raise exception 'الموعد غير متاح'; end if;
  if s.candidate_id is not null and s.candidate_id <> p_cand then raise exception 'حُجز هذا الموعد لمرشح آخر'; end if;
  if s.starts_at < now() then raise exception 'الموعد مضى'; end if;
  update public.interview_slots set candidate_id = null, booked_at = null where opening_id = c.opening_id and candidate_id = p_cand and id <> p_slot;
  update public.interview_slots set candidate_id = p_cand, booked_at = now() where id = p_slot;
  update public.candidates set interview_at = s.starts_at, interview_type = s.mode, interview_place = s.place, interview_link = s.link,
    stage = case when stage in ('applied', 'screening') then 'interview' else stage end where id = p_cand;
end $$;
revoke all on function public.hr4_slot_book(uuid, uuid) from public, anon, authenticated;
create or replace function public.slot_book(p_slot uuid, p_cand uuid) returns void
language plpgsql security definer set search_path = public as $$
declare co uuid;
begin
  select company_id into co from public.interview_slots where id = p_slot;
  if co is null or not coalesce(public.hr4_can(co, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.hr4_slot_book(p_slot, p_cand);
end $$;
create or replace function public.slot_cancel(p_slot uuid) returns void
language plpgsql security definer set search_path = public as $$
declare s public.interview_slots;
begin
  select * into s from public.interview_slots where id = p_slot for update;
  if s.id is null or not coalesce(public.hr4_can(s.company_id, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.interview_slots set status = 'cancelled' where id = p_slot;
  if s.candidate_id is not null then update public.candidates set interview_at = null where id = s.candidate_id and interview_at = s.starts_at; end if;
end $$;
create or replace function public.slot_link(p_cand uuid, p_days int) returns text
language plpgsql security definer set search_path = public as $$
declare c public.candidates;
begin
  select * into c from public.candidates where id = p_cand;
  if c.id is null or not coalesce(public.hr4_can(c.company_id, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if c.stage in ('hired', 'rejected') then raise exception 'مرحلة المرشح منتهية'; end if;
  if not exists(select 1 from public.interview_slots where opening_id = c.opening_id and status = 'open' and candidate_id is null and starts_at > now()) then raise exception 'أضف مواعيد متاحة للوظيفة أولا'; end if;
  return public.hr4_link_new(c.company_id, 'slot', c.id, c.id, now() + make_interval(days => least(greatest(coalesce(p_days, 5), 1), 30)));
end $$;
-- an interviewer's coming interviews (with the candidate's name and the job only)
create or replace function public.my_interviews(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company);
begin
  if me is null then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'starts_at', s.starts_at, 'minutes', s.minutes, 'mode', s.mode, 'place', s.place, 'link', s.link,
      'candidate', c.full_name, 'job', o.title) order by s.starts_at)
    from public.interview_slots s join public.job_openings o on o.id = s.opening_id left join public.candidates c on c.id = s.candidate_id
   where s.company_id = p_company and s.status = 'open' and me = any(s.interviewers) and s.candidate_id is not null and s.starts_at > now() - interval '1 day'), '[]'::jsonb);
end $$;

-- ================= 12. pre-boarding and onboarding tasks for every party (gap «ما قبل المباشرة ومهام التهيئة الموزعة») =================
alter table public.companies add column if not exists onboard_owners jsonb not null default '{}';   -- {"it": employee, "finance": employee, "admin": employee}
create table if not exists public.onboard_templates (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 120),
  department_id uuid references public.departments(id) on delete set null,
  branch_id uuid references public.branches(id) on delete set null,
  jd_id uuid references public.job_descriptions(id) on delete set null,
  tasks jsonb not null check (jsonb_typeof(tasks) = 'array' and jsonb_array_length(tasks) between 1 and 60),
  active boolean not null default true,
  created_at timestamptz not null default now());
create table if not exists public.onboard_tasks (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  template_id uuid references public.onboard_templates(id) on delete set null,
  title text not null check (length(btrim(title)) between 2 and 200),
  role text not null check (role in ('hr', 'manager', 'it', 'finance', 'admin', 'buddy', 'employee')),
  assignee_emp uuid references public.employees(id) on delete set null,
  due_on date not null,
  status text not null default 'open' check (status in ('open', 'done', 'skipped')),
  note text check (note is null or length(note) <= 500),
  done_by uuid, done_at timestamptz, sort int not null default 0, created_at timestamptz not null default now());
create index if not exists onboard_templates_company_id_fk on public.onboard_templates(company_id);
create index if not exists onboard_templates_department_id_fk on public.onboard_templates(department_id);
create index if not exists onboard_templates_branch_id_fk on public.onboard_templates(branch_id);
create index if not exists onboard_templates_jd_id_fk on public.onboard_templates(jd_id);
create index if not exists onboard_tasks_company_id_fk on public.onboard_tasks(company_id);
create index if not exists onboard_tasks_employee_id_fk on public.onboard_tasks(employee_id);
create index if not exists onboard_tasks_template_id_fk on public.onboard_tasks(template_id);
create index if not exists onboard_tasks_assignee_emp_fk on public.onboard_tasks(assignee_emp) where status = 'open';
alter table public.onboard_templates enable row level security;
alter table public.onboard_tasks enable row level security;
revoke all on public.onboard_templates, public.onboard_tasks from anon, authenticated;
grant select on public.onboard_templates, public.onboard_tasks to authenticated;
drop policy if exists obt_read on public.onboard_templates;
create policy obt_read on public.onboard_templates for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp')));
drop policy if exists obk_read on public.onboard_tasks;
create policy obk_read on public.onboard_tasks for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp'))
  or assignee_emp in (select public.my_emp_ids()) or employee_id in (select public.my_emp_ids()) or employee_id in (select public.my_report_ids()));
drop policy if exists branch_scope on public.onboard_tasks;
create policy branch_scope on public.onboard_tasks as restrictive for select using ((company_id in (select public.unscoped_cos())) or public.emp_branch_ok(company_id, employee_id)
  or assignee_emp in (select public.my_emp_ids()));

create or replace function public.onboard_template_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare tid uuid := p_id; t jsonb;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if tid is not null and not exists(select 1 from public.onboard_templates where id = tid and company_id = p_company) then raise exception 'القالب غير موجود'; end if;
  if jsonb_typeof(coalesce(p->'tasks', 'null')) <> 'array' or jsonb_array_length(p->'tasks') not between 1 and 60 then raise exception 'أضف من مهمة إلى 60 مهمة'; end if;
  for t in select * from jsonb_array_elements(p->'tasks') loop
    if length(btrim(coalesce(t->>'t', ''))) < 2 or coalesce(t->>'role', '') not in ('hr', 'manager', 'it', 'finance', 'admin', 'buddy', 'employee')
       or coalesce(t->>'days', '0') !~ '^-?[0-9]{1,3}$' then raise exception 'مهمة غير مكتملة: %', coalesce(t->>'t', ''); end if;
  end loop;
  if nullif(p->>'department_id', '') is not null and not exists(select 1 from public.departments where id = (p->>'department_id')::uuid and company_id = p_company) then raise exception 'القسم غير موجود'; end if;
  if nullif(p->>'branch_id', '') is not null and not exists(select 1 from public.branches where id = (p->>'branch_id')::uuid and company_id = p_company) then raise exception 'الفرع غير موجود'; end if;
  if nullif(p->>'jd_id', '') is not null and not exists(select 1 from public.job_descriptions where id = (p->>'jd_id')::uuid and company_id = p_company) then raise exception 'الوصف الوظيفي غير موجود'; end if;
  if tid is null then
    insert into public.onboard_templates(company_id, name, department_id, branch_id, jd_id, tasks, active)
    values (p_company, btrim(p->>'name'), nullif(p->>'department_id', '')::uuid, nullif(p->>'branch_id', '')::uuid, nullif(p->>'jd_id', '')::uuid, p->'tasks', coalesce((p->>'active')::boolean, true)) returning id into tid;
  else
    update public.onboard_templates set name = btrim(p->>'name'), department_id = nullif(p->>'department_id', '')::uuid, branch_id = nullif(p->>'branch_id', '')::uuid,
      jd_id = nullif(p->>'jd_id', '')::uuid, tasks = p->'tasks', active = coalesce((p->>'active')::boolean, true) where id = tid;
  end if;
  return tid;
end $$;
create or replace function public.onboard_owners_set(p_company uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare k text; v text;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  for k, v in select * from jsonb_each_text(coalesce(p, '{}')) loop
    if k not in ('it', 'finance', 'admin') or (nullif(v, '') is not null and not exists(select 1 from public.employees where id = v::uuid and company_id = p_company and end_date is null)) then
      raise exception 'المسؤول غير صحيح'; end if;
  end loop;
  update public.companies set onboard_owners = jsonb_strip_nulls(jsonb_build_object('it', nullif(p->>'it', ''), 'finance', nullif(p->>'finance', ''), 'admin', nullif(p->>'admin', ''))) where id = p_company;
end $$;
-- the tasks of a new employee from a template (the best match by job description, department, branch, then a general one)
create or replace function public.onboard_start(p_emp uuid, p_template uuid) returns int
language plpgsql security definer set search_path = public as $$
declare e public.employees; t public.onboard_templates; ow jsonb; x jsonb; n int := 0; i int := 0;
begin
  select * into e from public.employees where id = p_emp;
  if e.id is null or not coalesce(public.has_role(e.company_id, array['owner','admin','hr']), false) or not coalesce(public.hr4_emp_ok(e.company_id, p_emp), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if exists(select 1 from public.onboard_tasks where employee_id = p_emp) then raise exception 'بدأت مهام التهيئة لهذا الموظف'; end if;
  if p_template is not null then select * into t from public.onboard_templates where id = p_template and company_id = e.company_id;
  else select * into t from public.onboard_templates x where x.company_id = e.company_id and x.active
         and (x.jd_id is null or x.jd_id = e.jd_id) and (x.department_id is null or x.department_id = e.department_id) and (x.branch_id is null or x.branch_id = e.branch_id)
       order by (x.jd_id is not null)::int * 4 + (x.department_id is not null)::int * 2 + (x.branch_id is not null)::int desc, x.created_at limit 1; end if;
  if t.id is null then raise exception 'لا يوجد قالب مهام مناسب، أضف قالبا أولا'; end if;
  select onboard_owners into ow from public.companies where id = e.company_id;
  for x in select * from jsonb_array_elements(t.tasks) loop
    i := i + 1;
    insert into public.onboard_tasks(company_id, employee_id, template_id, title, role, assignee_emp, due_on, note, sort)
    values (e.company_id, p_emp, t.id, left(btrim(x->>'t'), 200), x->>'role',
      case x->>'role' when 'manager' then e.manager_id when 'buddy' then e.buddy_id when 'employee' then e.id
                      when 'hr' then null else nullif(ow->>(x->>'role'), '')::uuid end,
      e.hire_date + coalesce((x->>'days')::int, 0), public.hr4_txt(x->>'note', 500), i);
    n := n + 1;
  end loop;
  return n;
end $$;
create or replace function public.onboard_task_add(p_emp uuid, p_title text, p_role text, p_due date, p_assignee uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare e public.employees; tid uuid;
begin
  select * into e from public.employees where id = p_emp;
  if e.id is null or not coalesce(public.has_role(e.company_id, array['owner','admin','hr']), false) or not coalesce(public.hr4_emp_ok(e.company_id, p_emp), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_assignee is not null and not exists(select 1 from public.employees where id = p_assignee and company_id = e.company_id) then raise exception 'المسؤول غير موجود'; end if;
  insert into public.onboard_tasks(company_id, employee_id, title, role, assignee_emp, due_on, sort)
    values (e.company_id, p_emp, btrim(coalesce(p_title, '')), coalesce(p_role, 'hr'), p_assignee, coalesce(p_due, e.hire_date), 999) returning id into tid;
  return tid;
end $$;
-- the person a task is on (or HR) marks it done or not needed
create or replace function public.onboard_task_set(p_task uuid, p_status text, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare t public.onboard_tasks; me uuid;
begin
  select * into t from public.onboard_tasks where id = p_task for update;
  if t.id is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  me := public.my_employee(t.company_id);
  if not coalesce(((public.has_role(t.company_id, array['owner','admin','hr']) and public.hr4_emp_ok(t.company_id, t.employee_id)) or (me is not null and me = t.assignee_emp)), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_status not in ('open', 'done', 'skipped') then raise exception 'الحالة غير صحيحة'; end if;
  if p_status = 'skipped' and not coalesce(public.has_role(t.company_id, array['owner','admin','hr']), false) then raise exception 'إلغاء المهمة للموارد البشرية' using errcode = '42501'; end if;
  update public.onboard_tasks set status = p_status, note = coalesce(public.hr4_txt(p_note, 500), note),
    done_by = case when p_status = 'open' then null else (select auth.uid()) end, done_at = case when p_status = 'open' then null else now() end where id = p_task;
end $$;
create or replace function public.onboard_task_reassign(p_task uuid, p_assignee uuid, p_due date) returns void
language plpgsql security definer set search_path = public as $$
declare t public.onboard_tasks;
begin
  select * into t from public.onboard_tasks where id = p_task;
  if t.id is null or not coalesce(public.has_role(t.company_id, array['owner','admin','hr']), false) or not coalesce(public.hr4_emp_ok(t.company_id, t.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_assignee is not null and not exists(select 1 from public.employees where id = p_assignee and company_id = t.company_id) then raise exception 'المسؤول غير موجود'; end if;
  update public.onboard_tasks set assignee_emp = p_assignee, due_on = coalesce(p_due, due_on) where id = p_task;
end $$;
-- tasks waiting for me (IT, finance, a manager, a buddy or the new employee himself)
create or replace function public.my_onboard_tasks(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company);
begin
  if me is null then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'title', t.title, 'role', t.role, 'due_on', t.due_on, 'status', t.status, 'note', t.note,
      'employee', e.full_name, 'employee_id', e.id, 'hire_date', e.hire_date, 'self', e.id = me) order by t.due_on, t.sort)
    from public.onboard_tasks t join public.employees e on e.id = t.employee_id where t.company_id = p_company and t.assignee_emp = me and t.status = 'open'), '[]'::jsonb);
end $$;
-- for HR: each new employee's tasks (done, open, late) by role
create or replace function public.onboard_status(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today();
begin
  if not coalesce(public.hr4_can(p_company, 'hr_emp'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('employee_id', e.id, 'name', e.full_name, 'hire_date', e.hire_date, 'total', x.total, 'done', x.done, 'late', x.late,
      'roles', x.roles) order by e.hire_date desc)
    from public.employees e join (select employee_id, count(*) total, count(*) filter (where status <> 'open') done, count(*) filter (where status = 'open' and due_on < td) late,
        jsonb_object_agg(role, 1) roles from public.onboard_tasks where company_id = p_company group by employee_id) x on x.employee_id = e.id
   where e.company_id = p_company and (e.end_date is null or e.end_date >= td) and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id))), '[]'::jsonb);
end $$;

-- the new employee before (and in the first days after) his start date: what is still missing on his side
create or replace function public.preboard_me(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); e public.employees; td date := public.riyadh_today();
begin
  if me is null then return null; end if;
  select * into e from public.employees where id = me;
  return jsonb_build_object('hire_date', e.hire_date, 'days_to_start', e.hire_date - td, 'open', e.hire_date >= td - 14,
    'profile', jsonb_build_object('iban', e.iban is not null, 'emergency', e.emergency_phone is not null, 'address', e.national_address is not null or e.short_address is not null,
      'birth_date', e.birth_date is not null, 'marital', e.marital_status is not null),
    'docs', (select count(*) from public.employee_documents d where d.employee_id = me),
    'sign', (select count(*) from public.signature_requests s where s.employee_id = me and s.status = 'pending'),
    'policies', (select count(*) from public.policies p where p.company_id = p_company and p.active and not exists(select 1 from public.policy_acks a where a.policy_id = p.id and a.employee_id = me)),
    'tasks', (select count(*) from public.onboard_tasks t where t.employee_id = me and t.assignee_emp = me and t.status = 'open'),
    'first_day', e.first_day, 'buddy', (select full_name from public.employees b where b.id = e.buddy_id), 'manager', (select full_name from public.employees m where m.id = e.manager_id));
end $$;
-- the new employee fills his own details during pre-boarding (up to 14 days after his start); a bank account only when none is on file
create or replace function public.preboard_set(p_company uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); e public.employees; ib text := upper(regexp_replace(coalesce(p->>'iban', ''), '\s', '', 'g'));
begin
  if me is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into e from public.employees where id = me;
  if e.hire_date < public.riyadh_today() - 14 then raise exception 'انتهت فترة ما قبل المباشرة، حدّث بياناتك بطلب تحديث'; end if;
  if ib <> '' and ib !~ '^SA[0-9]{22}$' then raise exception 'رقم الآيبان: SA ثم 22 رقما'; end if;
  if ib <> '' and e.iban is not null and e.iban <> ib then raise exception 'الحساب البنكي مسجّل، تغييره عن طريق الموارد البشرية'; end if;
  if nullif(p->>'birth_date', '') is not null and ((p->>'birth_date')::date > public.riyadh_today() - interval '15 years' or (p->>'birth_date')::date < date '1930-01-01') then raise exception 'تاريخ الميلاد غير صحيح'; end if;
  if coalesce(p->>'marital_status', '') not in ('', 'single', 'married', 'divorced', 'widowed') then raise exception 'الحالة الاجتماعية غير صحيحة'; end if;
  update public.employees set iban = coalesce(nullif(ib, ''), iban),
    emergency_name = coalesce(public.hr4_txt(p->>'emergency_name', 120), emergency_name), emergency_relation = coalesce(public.hr4_txt(p->>'emergency_relation', 60), emergency_relation),
    emergency_phone = coalesce(public.hr4_txt(p->>'emergency_phone', 20), emergency_phone), national_address = coalesce(public.hr4_txt(p->>'national_address', 300), national_address),
    short_address = coalesce(upper(public.hr4_txt(p->>'short_address', 8)), short_address), birth_date = coalesce(nullif(p->>'birth_date', '')::date, birth_date),
    marital_status = coalesce(nullif(p->>'marital_status', ''), marital_status) where id = me;
end $$;
-- a copy of an identity, passport, certificate or licence from the new employee (PDF or picture, up to 3 MB); HR sees it under his documents
create or replace function public.preboard_doc_add(p_company uuid, p_type text, p_title text, p_no text, p_expiry date, p_file_name text, p_mime text, p_data text) returns uuid
language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); e public.employees; did uuid;
begin
  if me is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into e from public.employees where id = me;
  if e.hire_date < public.riyadh_today() - 14 then raise exception 'انتهت فترة ما قبل المباشرة'; end if;
  if coalesce(p_type, '') not in ('national_id', 'iqama', 'passport', 'health', 'driving', 'professional', 'other') then raise exception 'نوع المستند غير صحيح'; end if;
  if coalesce(p_mime, '') not in ('application/pdf', 'image/jpeg', 'image/png', 'image/webp') then raise exception 'الملف PDF أو صورة'; end if;
  if p_data is null or length(p_data) > 4194304 then raise exception 'حجم الملف أكبر من 3 ميجابايت'; end if;
  if (select count(*) from public.employee_documents where employee_id = me) >= 20 then raise exception 'وصلت إلى حد المستندات'; end if;
  insert into public.employee_documents(company_id, employee_id, doc_type, title, doc_no, expiry_date, notes)
    values (p_company, me, p_type, coalesce(public.hr4_txt(p_title, 120), case when p_type in ('other', 'professional') then 'مستند من الموظف' end), public.hr4_txt(p_no, 40), p_expiry, 'رفعه الموظف قبل المباشرة')
    returning id into did;
  insert into public.document_files(company_id, document_id, file_name, mime, size, data) values (p_company, did, left(coalesce(p_file_name, 'file'), 200), p_mime, (length(p_data) * 3 / 4)::int, p_data);
  return did;
end $$;

-- ================= 13. family register (gap «سجل المرافقين والعائلة») =================
create table if not exists public.employee_dependents (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 150), name_en text check (name_en is null or length(name_en) <= 150),
  relation text not null check (relation in ('spouse', 'son', 'daughter', 'father', 'mother', 'other')),
  gender text check (gender in ('m', 'f')), birth_date date, nationality text check (nationality is null or length(nationality) <= 60),
  id_no text check (id_no is null or id_no ~ '^[12][0-9]{9}$'), id_expiry date,
  passport_no text check (passport_no is null or length(passport_no) <= 20), passport_expiry date,
  visa_no text check (visa_no is null or length(visa_no) <= 20), visa_expiry date,              -- exit/re-entry visa
  fee_by text not null default 'none' check (fee_by in ('company', 'employee', 'none')),       -- who pays the dependants' fee (the company's own figure)
  yearly_fee numeric(12,2) check (yearly_fee is null or yearly_fee >= 0),
  insurance_member_id uuid references public.insurance_members(id) on delete set null,
  active boolean not null default true, note text check (note is null or length(note) <= 500),
  created_at timestamptz not null default now());
create index if not exists employee_dependents_company_id_fk on public.employee_dependents(company_id);
create index if not exists employee_dependents_employee_id_fk on public.employee_dependents(employee_id);
create index if not exists employee_dependents_insurance_member_id_fk on public.employee_dependents(insurance_member_id);
alter table public.employee_dependents enable row level security;
revoke all on public.employee_dependents from anon, authenticated;
grant select on public.employee_dependents to authenticated;
drop policy if exists dep_read on public.employee_dependents;
create policy dep_read on public.employee_dependents for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp'))
  or employee_id in (select public.my_emp_ids()));
drop policy if exists branch_scope on public.employee_dependents;
create policy branch_scope on public.employee_dependents as restrictive for select using ((company_id in (select public.unscoped_cos())) or public.emp_branch_ok(company_id, employee_id));

create or replace function public.dependent_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare did uuid := p_id; e uuid := nullif(p->>'employee_id', '')::uuid;
begin
  if did is not null then select employee_id into e from public.employee_dependents where id = did and company_id = p_company; if e is null then raise exception 'السجل غير موجود'; end if; end if;
  if e is null or not coalesce(public.hr4_can(p_company, 'hr_emp'), false) or not coalesce(public.hr4_emp_ok(p_company, e), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if nullif(p->>'id_no', '') is not null and (p->>'id_no') !~ '^[12][0-9]{9}$' then raise exception 'رقم الهوية/الإقامة 10 أرقام يبدأ بـ 1 أو 2'; end if;
  if coalesce(p->>'fee_by', 'none') not in ('company', 'employee', 'none') then raise exception 'تحمل المقابل المالي غير صحيح'; end if;
  if did is null then
    insert into public.employee_dependents(company_id, employee_id, name, name_en, relation, gender, birth_date, nationality, id_no, id_expiry, passport_no, passport_expiry, visa_no, visa_expiry, fee_by, yearly_fee, active, note)
    values (p_company, e, btrim(p->>'name'), public.hr4_txt(p->>'name_en', 150), p->>'relation', nullif(p->>'gender', ''), nullif(p->>'birth_date', '')::date, public.hr4_txt(p->>'nationality', 60),
      nullif(p->>'id_no', ''), nullif(p->>'id_expiry', '')::date, public.hr4_txt(p->>'passport_no', 20), nullif(p->>'passport_expiry', '')::date, public.hr4_txt(p->>'visa_no', 20),
      nullif(p->>'visa_expiry', '')::date, coalesce(p->>'fee_by', 'none'), nullif(p->>'yearly_fee', '')::numeric, coalesce((p->>'active')::boolean, true), public.hr4_txt(p->>'note', 500)) returning id into did;
  else
    update public.employee_dependents set name = btrim(p->>'name'), name_en = public.hr4_txt(p->>'name_en', 150), relation = p->>'relation', gender = nullif(p->>'gender', ''),
      birth_date = nullif(p->>'birth_date', '')::date, nationality = public.hr4_txt(p->>'nationality', 60), id_no = nullif(p->>'id_no', ''), id_expiry = nullif(p->>'id_expiry', '')::date,
      passport_no = public.hr4_txt(p->>'passport_no', 20), passport_expiry = nullif(p->>'passport_expiry', '')::date, visa_no = public.hr4_txt(p->>'visa_no', 20),
      visa_expiry = nullif(p->>'visa_expiry', '')::date, fee_by = coalesce(p->>'fee_by', 'none'), yearly_fee = nullif(p->>'yearly_fee', '')::numeric,
      active = coalesce((p->>'active')::boolean, true), note = public.hr4_txt(p->>'note', 500) where id = did;
  end if;
  return did;
end $$;
create or replace function public.dependent_delete(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare d public.employee_dependents;
begin
  select * into d from public.employee_dependents where id = p_id;
  if d.id is null or not coalesce(public.hr4_can(d.company_id, 'hr_emp'), false) or not coalesce(public.hr4_emp_ok(d.company_id, d.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  delete from public.employee_dependents where id = p_id;
end $$;
-- the employee's «dependants» number follows the register once it has entries
create or replace function public.hr4_dep_count_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare e uuid := coalesce(new.employee_id, old.employee_id);
begin
  update public.employees set dependents = (select count(*) from public.employee_dependents d where d.employee_id = e and d.active) where id = e;
  return null;
end $$;
revoke all on function public.hr4_dep_count_trg() from public, anon, authenticated;
drop trigger if exists employee_dependents_count on public.employee_dependents;
create trigger employee_dependents_count after insert or update of active or delete on public.employee_dependents for each row execute function public.hr4_dep_count_trg();
-- a family member joins the company's medical policy as a member (relation other than «other»)
create or replace function public.dependent_insure(p_id uuid, p_policy uuid, p_class text) returns uuid
language plpgsql security definer set search_path = public as $$
declare d public.employee_dependents; mid uuid;
begin
  select * into d from public.employee_dependents where id = p_id;
  if d.id is null or not coalesce(public.has_role(d.company_id, array['owner','admin','hr']), false) or not coalesce(public.hr4_emp_ok(d.company_id, d.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if d.relation = 'other' then raise exception 'صلة القرابة غير مشمولة في وثيقة التأمين'; end if;
  if d.insurance_member_id is not null and exists(select 1 from public.insurance_members where id = d.insurance_member_id and status = 'active') then raise exception 'مؤمَّن عليه بالفعل'; end if;
  if not exists(select 1 from public.insurance_policies where id = p_policy and company_id = d.company_id) then raise exception 'الوثيقة غير موجودة'; end if;
  insert into public.insurance_members(company_id, policy_id, employee_id, relation, name, birth_date, id_no, class)
    values (d.company_id, p_policy, d.employee_id, d.relation, d.name, d.birth_date, d.id_no, coalesce(nullif(btrim(p_class), ''), 'B')) returning id into mid;
  update public.employee_dependents set insurance_member_id = mid where id = p_id;
  return mid;
end $$;
create or replace function public.dependents_alerts(p_company uuid, p_within int default 60) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today();
begin
  if not coalesce(public.hr4_can(p_company, 'hr_emp'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(x order by x->>'due') from (
    select jsonb_build_object('id', d.id, 'employee_id', d.employee_id, 'employee', e.full_name, 'name', d.name, 'kind', k.kind, 'due', k.due, 'days', k.due - td) x
      from public.employee_dependents d join public.employees e on e.id = d.employee_id
      cross join lateral (values ('id', d.id_expiry), ('passport', d.passport_expiry), ('visa', d.visa_expiry)) k(kind, due)
     where d.company_id = p_company and d.active and k.due is not null and k.due <= td + least(greatest(coalesce(p_within, 60), 1), 365)
       and (e.end_date is null or e.end_date >= td) and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id))) s), '[]'::jsonb);
end $$;
create or replace function public.dependents_summary(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.hr4_can(p_company, 'hr_emp'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (select jsonb_build_object('count', count(*), 'employees', count(distinct d.employee_id), 'insured', count(*) filter (where d.insurance_member_id is not null),
      'fee_company', coalesce(sum(d.yearly_fee) filter (where d.fee_by = 'company'), 0), 'fee_employee', coalesce(sum(d.yearly_fee) filter (where d.fee_by = 'employee'), 0),
      'by_relation', coalesce((select jsonb_object_agg(relation, n) from (select relation, count(*) n from public.employee_dependents where company_id = p_company and active group by relation) r), '{}'::jsonb))
    from public.employee_dependents d join public.employees e on e.id = d.employee_id
   where d.company_id = p_company and d.active and (e.end_date is null or e.end_date >= public.riyadh_today()) and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id)));
end $$;

-- ================= 14. recruiting from abroad (gap «مسار الاستقدام من الخارج») =================
-- Each stage's date and cost; the deadlines (for example the residence permit after arrival) are the company's own figures, empty by
-- default (to verify with Muqeem / Qiwa); Waad does not connect to them.
alter table public.companies add column if not exists recruit_deadlines jsonb not null default '{}';
create table if not exists public.expat_recruits (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  candidate_id uuid references public.candidates(id) on delete set null,
  employee_id uuid references public.employees(id) on delete set null,
  full_name text not null check (length(btrim(full_name)) between 2 and 150),
  nationality text check (nationality is null or length(nationality) <= 60), profession text check (profession is null or length(profession) <= 120),
  passport_no text check (passport_no is null or length(passport_no) <= 20),
  agency text check (agency is null or length(agency) <= 150), agency_contact text check (agency_contact is null or length(agency_contact) <= 150),
  visa_no text check (visa_no is null or length(visa_no) <= 30),
  stage text not null default 'visa' check (stage in ('visa', 'agency', 'medical', 'stamping', 'travel', 'arrived', 'iqama', 'done', 'cancelled')),
  dates jsonb not null default '{}' check (jsonb_typeof(dates) = 'object'),
  costs jsonb not null default '{}' check (jsonb_typeof(costs) = 'object'),
  note text check (note is null or length(note) <= 1000),
  created_by uuid default auth.uid(), created_at timestamptz not null default now());
create index if not exists expat_recruits_company_id_fk on public.expat_recruits(company_id);
create index if not exists expat_recruits_candidate_id_fk on public.expat_recruits(candidate_id);
create index if not exists expat_recruits_employee_id_fk on public.expat_recruits(employee_id);
alter table public.expat_recruits enable row level security;
revoke all on public.expat_recruits from anon, authenticated;
grant select on public.expat_recruits to authenticated;
drop policy if exists exr_read on public.expat_recruits;
create policy exr_read on public.expat_recruits for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_recruit'))
  or company_id in (select public.perm_cos('hr_emp')));

create or replace function public.expat_rec_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare rid uuid := p_id; k text; v text;
begin
  if not coalesce((public.hr4_can(p_company, 'hr_recruit') or public.hr4_can(p_company, 'hr_emp')), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if rid is not null and not exists(select 1 from public.expat_recruits where id = rid and company_id = p_company) then raise exception 'الملف غير موجود'; end if;
  if nullif(p->>'candidate_id', '') is not null and not exists(select 1 from public.candidates where id = (p->>'candidate_id')::uuid and company_id = p_company) then raise exception 'المرشح غير موجود'; end if;
  if nullif(p->>'employee_id', '') is not null and not coalesce(public.hr4_emp_ok(p_company, (p->>'employee_id')::uuid), false) then raise exception 'الموظف غير موجود'; end if;
  for k, v in select * from jsonb_each_text(coalesce(p->'dates', '{}')) loop
    if k not in ('visa_requested','visa_issued','agency_signed','medical_done','stamped','travel_booked','arrived','iqama_issued','work_permit','insurance') or (v <> '' and v !~ '^\d{4}-\d{2}-\d{2}$') then raise exception 'تاريخ غير صحيح: %', k; end if;
  end loop;
  for k, v in select * from jsonb_each_text(coalesce(p->'costs', '{}')) loop
    if k not in ('visa','agency','medical','stamping','ticket','iqama','work_permit','insurance','other') or (v <> '' and (v !~ '^[0-9]+(\.[0-9]{1,2})?$')) then raise exception 'تكلفة غير صحيحة: %', k; end if;
  end loop;
  if coalesce(p->>'stage', 'visa') not in ('visa', 'agency', 'medical', 'stamping', 'travel', 'arrived', 'iqama', 'done', 'cancelled') then raise exception 'المرحلة غير صحيحة'; end if;
  if rid is null then
    insert into public.expat_recruits(company_id, candidate_id, employee_id, full_name, nationality, profession, passport_no, agency, agency_contact, visa_no, stage, dates, costs, note)
    values (p_company, nullif(p->>'candidate_id', '')::uuid, nullif(p->>'employee_id', '')::uuid, btrim(p->>'full_name'), public.hr4_txt(p->>'nationality', 60), public.hr4_txt(p->>'profession', 120),
      public.hr4_txt(p->>'passport_no', 20), public.hr4_txt(p->>'agency', 150), public.hr4_txt(p->>'agency_contact', 150), public.hr4_txt(p->>'visa_no', 30), coalesce(p->>'stage', 'visa'),
      jsonb_strip_nulls(coalesce(p->'dates', '{}')), jsonb_strip_nulls(coalesce(p->'costs', '{}')), public.hr4_txt(p->>'note', 1000)) returning id into rid;
  else
    update public.expat_recruits set candidate_id = nullif(p->>'candidate_id', '')::uuid, employee_id = nullif(p->>'employee_id', '')::uuid, full_name = btrim(p->>'full_name'),
      nationality = public.hr4_txt(p->>'nationality', 60), profession = public.hr4_txt(p->>'profession', 120), passport_no = public.hr4_txt(p->>'passport_no', 20),
      agency = public.hr4_txt(p->>'agency', 150), agency_contact = public.hr4_txt(p->>'agency_contact', 150), visa_no = public.hr4_txt(p->>'visa_no', 30), stage = coalesce(p->>'stage', stage),
      dates = jsonb_strip_nulls(coalesce(p->'dates', '{}')), costs = jsonb_strip_nulls(coalesce(p->'costs', '{}')), note = public.hr4_txt(p->>'note', 1000) where id = rid;
  end if;
  return rid;
end $$;
create or replace function public.recruit_deadlines_set(p_company uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare k text; v text;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  for k, v in select * from jsonb_each_text(coalesce(p, '{}')) loop
    if k not in ('iqama_days', 'medical_days', 'visa_days') or (v <> '' and v !~ '^[0-9]{1,3}$') then raise exception 'المهلة غير صحيحة'; end if;
  end loop;
  update public.companies set recruit_deadlines = jsonb_strip_nulls(jsonb_build_object('iqama_days', nullif(p->>'iqama_days', '')::int, 'medical_days', nullif(p->>'medical_days', '')::int,
    'visa_days', nullif(p->>'visa_days', '')::int)) where id = p_company;
end $$;

-- ================= 15. Nitaqat: special categories, the weekly average and a 12-month plan (gap «نطاقات: الفئات الخاصة والمتوسط المتحرك») =================
-- Waad states no Qiwa weight. Each company enters, from Qiwa, the weight of each special category (and its count in the total), the wage
-- thresholds and the number of weeks averaged; empty = the estimate Waad already used (Saudi with basic + housing ≥ 4,000 = 1, ≥ 3,000 = ½,
-- hr.js nitW). Weeks before Waad's own weekly records are rebuilt from hire and end dates with today's wages (marked approximate).
alter table public.employees add column if not exists nit_cat text check (nit_cat in ('disabled', 'student', 'part_time', 'remote', 'flexible', 'gcc', 'saudi_mother', 'other'));
alter table public.companies add column if not exists nit_rules jsonb not null default '{}';
create table if not exists public.nitaqat_weeks (
  company_id uuid not null references public.companies(id) on delete cascade,
  week_start date not null,
  saudi_w numeric(10,2) not null, total numeric(10,2) not null,
  taken_at timestamptz not null default now(),
  primary key (company_id, week_start));
create table if not exists public.nitaqat_plans (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(btrim(title)) between 2 and 120),
  months jsonb not null check (jsonb_typeof(months) = 'array' and jsonb_array_length(months) = 12),
  created_by uuid default auth.uid(), created_at timestamptz not null default now());
create index if not exists nitaqat_plans_company_id_fk on public.nitaqat_plans(company_id);
alter table public.nitaqat_weeks enable row level security;
alter table public.nitaqat_plans enable row level security;
revoke all on public.nitaqat_weeks, public.nitaqat_plans from anon, authenticated;
grant select on public.nitaqat_weeks, public.nitaqat_plans to authenticated;
drop policy if exists nw_read on public.nitaqat_weeks;
create policy nw_read on public.nitaqat_weeks for select using (company_id in (select public.role_cos(array['owner','admin','hr'])));
drop policy if exists np_read on public.nitaqat_plans;
create policy np_read on public.nitaqat_plans for select using (company_id in (select public.role_cos(array['owner','admin','hr'])));

-- an employee's weight in the Saudi count and in the total (internal)
create or replace function public.hr4_nit_w(p_saudi boolean, p_wage numeric, p_cat text, r jsonb) returns numeric
language sql immutable set search_path = public as $$
  select case when p_cat is not null and nullif(r->'w'->>p_cat, '') is not null then (r->'w'->>p_cat)::numeric
              when not p_saudi then 0
              when p_wage >= coalesce(nullif(r->>'full', '')::numeric, 4000) then 1
              when p_wage >= coalesce(nullif(r->>'half', '')::numeric, 3000) then coalesce(nullif(r->>'half_w', '')::numeric, 0.5) else 0 end
$$;
create or replace function public.hr4_nit_t(p_cat text, r jsonb) returns numeric language sql immutable set search_path = public as $$
  select case when p_cat is not null and nullif(r->'t'->>p_cat, '') is not null then (r->'t'->>p_cat)::numeric else 1 end $$;
-- the Saudi count and the total on one day (internal)
create or replace function public.hr4_nit_on(p_company uuid, p_day date) returns table(saudi_w numeric, total numeric)
language sql stable security definer set search_path = public as $$
  select coalesce(sum(public.hr4_nit_w(e.is_saudi, e.basic + e.housing, e.nit_cat, c.nit_rules)), 0), coalesce(sum(public.hr4_nit_t(e.nit_cat, c.nit_rules)), 0)
    from public.employees e join public.companies c on c.id = e.company_id
   where e.company_id = p_company and e.hire_date <= p_day and (e.end_date is null or e.end_date >= p_day)
     and (e.is_saudi or c.nit_other_sponsor or coalesce(e.sponsorship, '') not in ('other', 'ajeer', 'family'))
$$;
revoke all on function public.hr4_nit_w(boolean, numeric, text, jsonb), public.hr4_nit_t(text, jsonb), public.hr4_nit_on(uuid, date) from public, anon, authenticated;

create or replace function public.nitaqat_rules_set(p_company uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare k text; v text;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  for k, v in select * from jsonb_each_text(coalesce(p->'w', '{}')) union all select * from jsonb_each_text(coalesce(p->'t', '{}')) loop
    if k not in ('disabled', 'student', 'part_time', 'remote', 'flexible', 'gcc', 'saudi_mother', 'other') or (v <> '' and (v !~ '^[0-9]+(\.[0-9]{1,3})?$' or v::numeric > 5)) then
      raise exception 'وزن الفئة بين 0 و5'; end if;
  end loop;
  if nullif(p->>'full', '') is not null and nullif(p->>'half', '') is not null and (p->>'half')::numeric >= (p->>'full')::numeric then raise exception 'حد النصف أقل من حد الاحتساب الكامل'; end if;
  if nullif(p->>'weeks', '') is not null and (p->>'weeks')::int not between 1 and 52 then raise exception 'عدد الأسابيع من 1 إلى 52'; end if;
  if nullif(p->>'half_w', '') is not null and (p->>'half_w')::numeric not between 0 and 1 then raise exception 'وزن النصف بين 0 و1'; end if;
  update public.companies set nit_rules = jsonb_strip_nulls(jsonb_build_object(
      'w', (select jsonb_object_agg(k2, v2::numeric) from jsonb_each_text(coalesce(p->'w', '{}')) x(k2, v2) where v2 <> ''),
      't', (select jsonb_object_agg(k2, v2::numeric) from jsonb_each_text(coalesce(p->'t', '{}')) x(k2, v2) where v2 <> ''),
      'full', nullif(p->>'full', '')::numeric, 'half', nullif(p->>'half', '')::numeric, 'half_w', nullif(p->>'half_w', '')::numeric, 'weeks', nullif(p->>'weeks', '')::int,
      'source', public.hr4_txt(p->>'source', 300), 'checked_on', nullif(p->>'checked_on', '')::date)) where id = p_company;
end $$;
create or replace function public.nit_cat_set(p_emp uuid, p_cat text) returns void
language plpgsql security definer set search_path = public as $$
declare co uuid;
begin
  select company_id into co from public.employees where id = p_emp;
  if co is null or not coalesce(public.hr4_can(co, 'hr_emp'), false) or not coalesce(public.hr4_emp_ok(co, p_emp), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.employees set nit_cat = nullif(p_cat, '') where id = p_emp;
end $$;
-- the weeks averaged (this week is recorded as it stands now; older weeks come from the records or are rebuilt)
create or replace function public.nitaqat_series(p_company uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare td date := public.riyadh_today(); wk date := date_trunc('week', td)::date; n int; cur record; r jsonb;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select nit_rules into r from public.companies where id = p_company;
  n := coalesce(nullif(r->>'weeks', '')::int, 26);
  select * into cur from public.hr4_nit_on(p_company, td);
  insert into public.nitaqat_weeks(company_id, week_start, saudi_w, total) values (p_company, wk, cur.saudi_w, cur.total)
    on conflict (company_id, week_start) do update set saudi_w = excluded.saudi_w, total = excluded.total, taken_at = now();
  return (with w as (select (wk - 7 * g)::date ws from generate_series(0, n - 1) g),
    v as (select w.ws, coalesce(k.saudi_w, x.saudi_w) s, coalesce(k.total, x.total) t, k.week_start is null approx
            from w left join public.nitaqat_weeks k on k.company_id = p_company and k.week_start = w.ws
            left join lateral public.hr4_nit_on(p_company, least(w.ws + 6, td)) x on k.week_start is null)
    select jsonb_build_object('weeks', n, 'rules', r, 'current', jsonb_build_object('saudi_w', cur.saudi_w, 'total', cur.total, 'pct', case when cur.total > 0 then round(cur.saudi_w / cur.total * 100, 2) else 0 end),
      'avg_saudi', round(avg(s), 2), 'avg_total', round(avg(t), 2), 'avg_pct', case when avg(t) > 0 then round(avg(s) / avg(t) * 100, 2) else 0 end,
      'approx', bool_or(approx), 'series', jsonb_agg(jsonb_build_object('week', ws, 'saudi_w', s, 'total', t, 'pct', case when t > 0 then round(s / t * 100, 2) else 0 end, 'approx', approx) order by ws)) from v);
end $$;
create or replace function public.nitaqat_plan_save(p_company uuid, p_id uuid, p_title text, p_months jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare pid uuid := p_id; m jsonb;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if jsonb_typeof(coalesce(p_months, 'null')) <> 'array' or jsonb_array_length(p_months) <> 12 then raise exception 'الخطة 12 شهرا'; end if;
  for m in select * from jsonb_array_elements(p_months) loop
    if jsonb_typeof(m) <> 'object' or exists(select 1 from jsonb_each_text(m) x where x.key not in ('sh', 'sw', 'fh', 'sx', 'fx') or x.value !~ '^[0-9]{1,6}$') then raise exception 'أرقام الخطة غير صحيحة'; end if;
  end loop;
  if pid is null then insert into public.nitaqat_plans(company_id, title, months) values (p_company, coalesce(public.hr4_txt(p_title, 120), 'خطة توطين'), p_months) returning id into pid;
  else update public.nitaqat_plans set title = coalesce(public.hr4_txt(p_title, 120), title), months = p_months where id = pid and company_id = p_company;
    if not found then raise exception 'الخطة غير موجودة'; end if; end if;
  return pid;
end $$;
create or replace function public.nitaqat_plan_delete(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare co uuid;
begin
  select company_id into co from public.nitaqat_plans where id = p_id;
  if co is null or not coalesce(public.has_role(co, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  delete from public.nitaqat_plans where id = p_id;
end $$;

-- ================= 16. Saudization support programmes — Hadaf wage support, Tamheer (gap «برامج دعم التوطين») =================
-- Each programme's share, cap, period and conditions are entered by HR from the HRDF agreement (to verify on hrdf.org.sa); Waad tracks
-- the claims and the effective cost and states no programme term.
create table if not exists public.support_programs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid references public.employees(id) on delete cascade,
  trainee_name text check (trainee_name is null or length(trainee_name) <= 150),               -- a Tamheer trainee is not an employee
  program text not null check (program in ('hadaf_wage', 'tamheer', 'hadaf_training', 'other')),
  name text check (name is null or length(name) <= 150), ref_no text check (ref_no is null or length(ref_no) <= 60),
  start_on date not null, end_on date not null,
  support_pct numeric(5,2) check (support_pct is null or support_pct between 0 and 100),
  monthly_cap numeric(12,2) check (monthly_cap is null or monthly_cap >= 0),
  monthly_amount numeric(12,2) check (monthly_amount is null or monthly_amount >= 0),
  conditions text check (conditions is null or length(conditions) <= 2000),
  claim_day int check (claim_day between 1 and 31),
  status text not null default 'active' check (status in ('active', 'ended', 'stopped')),
  stop_reason text check (stop_reason is null or length(stop_reason) <= 500),
  created_at timestamptz not null default now(),
  check (end_on >= start_on), check (employee_id is not null or trainee_name is not null));
create table if not exists public.support_claims (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  program_id uuid not null references public.support_programs(id) on delete cascade,
  month date not null check (extract(day from month) = 1),
  claimed numeric(12,2) check (claimed is null or claimed >= 0), received numeric(12,2) check (received is null or received >= 0),
  claimed_on date, received_on date, note text check (note is null or length(note) <= 300),
  unique (program_id, month));
create index if not exists support_programs_company_id_fk on public.support_programs(company_id);
create index if not exists support_programs_employee_id_fk on public.support_programs(employee_id);
create index if not exists support_claims_company_id_fk on public.support_claims(company_id);
create index if not exists support_claims_program_id_fk on public.support_claims(program_id);
alter table public.support_programs enable row level security;
alter table public.support_claims enable row level security;
revoke all on public.support_programs, public.support_claims from anon, authenticated;
grant select on public.support_programs, public.support_claims to authenticated;
drop policy if exists sp_read on public.support_programs;
create policy sp_read on public.support_programs for select using (company_id in (select public.role_cos(array['owner','admin','hr','finance'])) or company_id in (select public.perm_cos('hr_pay')));
drop policy if exists branch_scope on public.support_programs;
create policy branch_scope on public.support_programs as restrictive for select using (employee_id is null or (company_id in (select public.unscoped_cos())) or public.emp_branch_ok(company_id, employee_id));
drop policy if exists spc_read on public.support_claims;
create policy spc_read on public.support_claims for select using (program_id in (select s.id from public.support_programs s));

create or replace function public.support_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare sid uuid := p_id; e uuid := nullif(p->>'employee_id', '')::uuid;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if sid is not null and not exists(select 1 from public.support_programs where id = sid and company_id = p_company) then raise exception 'السجل غير موجود'; end if;
  if e is not null and not coalesce(public.hr4_emp_ok(p_company, e), false) then raise exception 'الموظف غير موجود'; end if;
  if e is null and length(btrim(coalesce(p->>'trainee_name', ''))) < 3 then raise exception 'اختر الموظف أو اكتب اسم المتدرب'; end if;
  if coalesce(p->>'program', '') not in ('hadaf_wage', 'tamheer', 'hadaf_training', 'other') then raise exception 'البرنامج غير صحيح'; end if;
  if nullif(p->>'start_on', '') is null or nullif(p->>'end_on', '') is null or (p->>'end_on')::date < (p->>'start_on')::date then raise exception 'حدد مدة الدعم'; end if;
  if coalesce(p->>'status', 'active') not in ('active', 'ended', 'stopped') then raise exception 'الحالة غير صحيحة'; end if;
  if coalesce(p->>'status', 'active') = 'stopped' and length(btrim(coalesce(p->>'stop_reason', ''))) < 3 then raise exception 'اكتب سبب توقف الدعم'; end if;
  if sid is null then
    insert into public.support_programs(company_id, employee_id, trainee_name, program, name, ref_no, start_on, end_on, support_pct, monthly_cap, monthly_amount, conditions, claim_day, status, stop_reason)
    values (p_company, e, case when e is null then btrim(p->>'trainee_name') end, p->>'program', public.hr4_txt(p->>'name', 150), public.hr4_txt(p->>'ref_no', 60), (p->>'start_on')::date, (p->>'end_on')::date,
      nullif(p->>'support_pct', '')::numeric, nullif(p->>'monthly_cap', '')::numeric, nullif(p->>'monthly_amount', '')::numeric, public.hr4_txt(p->>'conditions', 2000),
      nullif(p->>'claim_day', '')::int, coalesce(p->>'status', 'active'), public.hr4_txt(p->>'stop_reason', 500)) returning id into sid;
  else
    update public.support_programs set employee_id = e, trainee_name = case when e is null then btrim(p->>'trainee_name') end, program = p->>'program', name = public.hr4_txt(p->>'name', 150),
      ref_no = public.hr4_txt(p->>'ref_no', 60), start_on = (p->>'start_on')::date, end_on = (p->>'end_on')::date, support_pct = nullif(p->>'support_pct', '')::numeric,
      monthly_cap = nullif(p->>'monthly_cap', '')::numeric, monthly_amount = nullif(p->>'monthly_amount', '')::numeric, conditions = public.hr4_txt(p->>'conditions', 2000),
      claim_day = nullif(p->>'claim_day', '')::int, status = coalesce(p->>'status', 'active'), stop_reason = public.hr4_txt(p->>'stop_reason', 500) where id = sid;
  end if;
  return sid;
end $$;
create or replace function public.support_claim_save(p_program uuid, p_month date, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare s public.support_programs; m date := date_trunc('month', p_month)::date;
begin
  select * into s from public.support_programs where id = p_program;
  if s.id is null or not coalesce(public.has_role(s.company_id, array['owner','admin','hr','finance']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if m < date_trunc('month', s.start_on) or m > s.end_on then raise exception 'الشهر خارج مدة الدعم'; end if;
  insert into public.support_claims(company_id, program_id, month, claimed, received, claimed_on, received_on, note)
  values (s.company_id, p_program, m, nullif(p->>'claimed', '')::numeric, nullif(p->>'received', '')::numeric, nullif(p->>'claimed_on', '')::date, nullif(p->>'received_on', '')::date, public.hr4_txt(p->>'note', 300))
  on conflict (program_id, month) do update set claimed = excluded.claimed, received = excluded.received, claimed_on = excluded.claimed_on, received_on = excluded.received_on, note = excluded.note;
end $$;
-- per programme: expected support so far (the month's amount, or the share of the wage up to the cap), claimed, received, outstanding,
-- what is left to the end, and the employee's cost after support
create or replace function public.support_overview(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today();
begin
  if not coalesce((public.has_role(p_company, array['owner','admin','hr','finance']) or coalesce(public.fin_can(p_company, 'hr_pay'), false)), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(x order by x->>'end_on') from (
    select jsonb_build_object('id', s.id, 'employee_id', s.employee_id, 'who', coalesce(e.full_name, s.trainee_name), 'program', s.program, 'name', s.name, 'ref_no', s.ref_no,
      'start_on', s.start_on, 'end_on', s.end_on, 'status', s.status, 'support_pct', s.support_pct, 'monthly_cap', s.monthly_cap, 'conditions', s.conditions, 'claim_day', s.claim_day,
      'monthly', m.amt, 'wage', e.basic + e.housing + e.transport, 'net_cost', case when e.id is not null then e.basic + e.housing + e.transport - coalesce(m.amt, 0) end,
      'months_done', mo.done, 'months_left', mo.left_, 'expected', round(coalesce(m.amt, 0) * mo.done, 2), 'remaining', round(coalesce(m.amt, 0) * mo.left_, 2),
      'claimed', coalesce(c.claimed, 0), 'received', coalesce(c.received, 0), 'outstanding', coalesce(c.claimed, 0) - coalesce(c.received, 0), 'ending_soon', s.end_on between td and td + 60) x
    from public.support_programs s left join public.employees e on e.id = s.employee_id
    cross join lateral (select coalesce(s.monthly_amount, case when s.support_pct is not null and e.id is not null then least(round((e.basic + e.housing + e.transport) * s.support_pct / 100, 2), coalesce(s.monthly_cap, 1e12)) end) amt) m
    cross join lateral (select greatest(0, (extract(year from age(least(td, s.end_on), s.start_on)) * 12 + extract(month from age(least(td, s.end_on), s.start_on)))::int) done,
                               greatest(0, (extract(year from age(s.end_on, greatest(td, s.start_on))) * 12 + extract(month from age(s.end_on, greatest(td, s.start_on))))::int) left_) mo
    left join (select program_id, sum(claimed) claimed, sum(received) received from public.support_claims group by program_id) c on c.program_id = s.id
   where s.company_id = p_company and (s.employee_id is null or p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, s.employee_id))) y), '[]'::jsonb);
end $$;

-- ================= 17. professional licences (gap «الرخص والاعتمادات المهنية») =================
alter table public.employee_documents drop constraint if exists employee_documents_doc_type_check;
alter table public.employee_documents add constraint employee_documents_doc_type_check check (doc_type in ('iqama', 'national_id', 'passport', 'work_permit', 'health', 'driving', 'professional', 'other'));
alter table public.employee_documents add column if not exists issuer text check (issuer is null or length(issuer) <= 150);
alter table public.job_descriptions add column if not exists license_req text check (license_req is null or length(license_req) <= 150);   -- the licence the job needs (e.g. SCFHS)
alter table public.employees add column if not exists license_req text check (license_req is null or length(license_req) <= 150);
alter table public.companies add column if not exists license_block boolean not null default true;
-- the job needs a licence: no shift on a day the employee has no valid professional licence (company setting, on by default)
create or replace function public.hr4_license_need(p_emp uuid) returns text language sql stable security definer set search_path = public as $$
  select coalesce(e.license_req, j.license_req) from public.employees e left join public.job_descriptions j on j.id = e.jd_id where e.id = p_emp $$;
create or replace function public.hr4_license_ok(p_emp uuid, p_day date) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.employee_documents d where d.employee_id = p_emp and d.doc_type = 'professional' and (d.expiry_date is null or d.expiry_date >= p_day)
                  and (d.issue_date is null or d.issue_date <= p_day)) $$;
revoke all on function public.hr4_license_need(uuid), public.hr4_license_ok(uuid, date) from public, anon, authenticated;
create or replace function public.hr4_roster_license_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare need text;
begin
  if coalesce(new.off, false) or not coalesce((select license_block from public.companies where id = new.company_id), true) then return new; end if;
  need := public.hr4_license_need(new.employee_id);
  if need is not null and not coalesce(public.hr4_license_ok(new.employee_id, new.day), false) then
    raise exception 'لا تُسند وردية: الوظيفة تتطلب رخصة مهنية سارية (%) يوم %', need, new.day; end if;
  return new;
end $$;
revoke all on function public.hr4_roster_license_trg() from public, anon, authenticated;
drop trigger if exists shift_roster_license on public.shift_roster;
create trigger shift_roster_license before insert or update of day, shift_id, off, employee_id on public.shift_roster for each row execute function public.hr4_roster_license_trg();
create or replace function public.license_settings(p_company uuid, p_block boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.companies set license_block = coalesce(p_block, true) where id = p_company;
end $$;
create or replace function public.license_req_set(p_company uuid, p_jd uuid, p_emp uuid, p_req text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_jd is not null then update public.job_descriptions set license_req = public.hr4_txt(p_req, 150) where id = p_jd and company_id = p_company;
  elsif p_emp is not null and public.hr4_emp_ok(p_company, p_emp) then update public.employees set license_req = public.hr4_txt(p_req, 150) where id = p_emp;
  else raise exception 'اختر الوصف الوظيفي أو الموظف'; end if;
end $$;
-- licences that end soon or ended, and staff whose job needs one they do not hold
create or replace function public.license_alerts(p_company uuid, p_within int default 60) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today();
begin
  if not coalesce(public.hr4_can(p_company, 'hr_emp'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'expiring', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'employee_id', e.id, 'employee', e.full_name, 'title', d.title, 'issuer', d.issuer, 'no', d.doc_no, 'expiry', d.expiry_date,
        'days', d.expiry_date - td, 'required', public.hr4_license_need(e.id)) order by d.expiry_date)
      from public.employee_documents d join public.employees e on e.id = d.employee_id
     where d.company_id = p_company and d.doc_type = 'professional' and d.expiry_date is not null and d.expiry_date <= td + least(greatest(coalesce(p_within, 60), 1), 365)
       and (e.end_date is null or e.end_date >= td) and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id))
       and not exists(select 1 from public.employee_documents n where n.employee_id = d.employee_id and n.doc_type = 'professional' and coalesce(n.issuer, '') = coalesce(d.issuer, '') and n.expiry_date > d.expiry_date)), '[]'::jsonb),
    'missing', coalesce((select jsonb_agg(jsonb_build_object('employee_id', e.id, 'employee', e.full_name, 'job', e.job_title, 'required', public.hr4_license_need(e.id)) order by e.full_name)
      from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= td) and public.hr4_license_need(e.id) is not null and not coalesce(public.hr4_license_ok(e.id, td), false)
       and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id))), '[]'::jsonb),
    'jobs', coalesce((select jsonb_agg(jsonb_build_object('id', j.id, 'title', j.title, 'license_req', j.license_req) order by j.title) from public.job_descriptions j where j.company_id = p_company), '[]'::jsonb),
    'block', (select license_block from public.companies where id = p_company));
end $$;

-- ================= 18. moving an employee between the group's companies (gap «نقل الموظفين بين شركات المجموعة») =================
-- Owner's decision pending: «carry» keeps the service (same hire date, leave balance carried, no end-of-service paid now) or «settle»
-- (the first company settles end of service and leave as usual and the new one starts fresh). HR picks per transfer; the sponsorship
-- transfer itself is done on the official platforms (Qiwa / Muqeem): Waad records it only.
create table if not exists public.employee_transfers (
  id uuid primary key default gen_random_uuid(),
  from_company uuid not null references public.companies(id) on delete cascade,
  to_company uuid not null references public.companies(id) on delete cascade,
  from_emp uuid references public.employees(id) on delete set null,
  to_emp uuid references public.employees(id) on delete set null,
  on_date date not null,
  mode text not null check (mode in ('carry', 'settle')),
  leave_days numeric(7,2),
  note text check (note is null or length(note) <= 500),
  by_user uuid default auth.uid(), at timestamptz not null default now());
create index if not exists employee_transfers_from_company_fk on public.employee_transfers(from_company);
create index if not exists employee_transfers_to_company_fk on public.employee_transfers(to_company);
create index if not exists employee_transfers_from_emp_fk on public.employee_transfers(from_emp);
create index if not exists employee_transfers_to_emp_fk on public.employee_transfers(to_emp);
alter table public.employee_transfers enable row level security;
revoke all on public.employee_transfers from anon, authenticated;
grant select on public.employee_transfers to authenticated;
drop policy if exists etr_read on public.employee_transfers;
create policy etr_read on public.employee_transfers for select using (from_company in (select public.role_cos(array['owner','admin','hr'])) or to_company in (select public.role_cos(array['owner','admin','hr'])));

-- the companies of the caller's group where he is owner / admin / HR (the transfer screen's list)
create or replace function public.group_transfer_targets(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare g uuid;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select group_id into g from public.companies where id = p_company;
  if g is null then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name) order by c.name) from public.companies c
    where c.group_id = g and c.id <> p_company and public.has_role(c.id, array['owner','admin','hr'])), '[]'::jsonb);
end $$;
create or replace function public.group_transfer(p_emp uuid, p_to uuid, p_on date, p_mode text, p_emp_no text, p_note text) returns uuid
language plpgsql security definer set search_path = public as $$
declare e public.employees; g1 uuid; g2 uuid; nid uuid; bal numeric; held int; no_ text := btrim(coalesce(p_emp_no, ''));
begin
  select * into e from public.employees where id = p_emp for update;
  if e.id is null or not coalesce(public.has_role(e.company_id, array['owner','admin','hr']), false) or not coalesce(public.hr4_emp_ok(e.company_id, p_emp), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_to is null or p_to = e.company_id or not coalesce(public.has_role(p_to, array['owner','admin','hr']), false) then raise exception 'غير مصرح في المنشأة المنقول إليها' using errcode = '42501'; end if;
  select group_id into g1 from public.companies where id = e.company_id; select group_id into g2 from public.companies where id = p_to;
  if g1 is null or g1 is distinct from g2 then raise exception 'النقل بين منشآت المجموعة الواحدة فقط'; end if;
  if coalesce(p_mode, '') not in ('carry', 'settle') then raise exception 'اختر: حفظ مدة الخدمة أو تسويتها'; end if;
  if e.end_date is not null then raise exception 'خدمة الموظف منتهية'; end if;
  if p_on is null or p_on <= e.hire_date or p_on > public.riyadh_today() + 90 then raise exception 'تاريخ النقل غير صحيح'; end if;
  if public.my_employee(e.company_id) is not distinct from p_emp then raise exception 'لا تنقل نفسك' using errcode = '42501'; end if;
  select count(*) into held from public.custody_items where employee_id = p_emp and status = 'held';
  if held > 0 then raise exception 'لدى الموظف % عهد لم تُسلَّم، أخلِ طرفه منها أولا', held; end if;
  if no_ = '' or exists(select 1 from public.employees where company_id = p_to and emp_no = no_) then raise exception 'الرقم الوظيفي في المنشأة الجديدة فارغ أو مستخدم'; end if;
  if p_mode = 'carry' then select balance into bal from public.annual_leave_balance(p_emp, p_on - 1); end if;
  insert into public.employees(company_id, emp_no, full_name, full_name_en, national_id, is_saudi, gender, job_title, job_title_en, hire_date, basic, housing, transport, iban, phone, email,
      nationality, birth_date, marital_status, dependents, official_profession, education, specialization, emergency_name, emergency_relation, emergency_phone, short_address, national_address,
      is_muslim, sponsorship, sponsor_name, border_no, iqama_job, gcc_emp_pct, gcc_er_pct, pay_basis, daily_rate, leave_open_days, leave_open_date, ticket_every, ticket_persons, ticket_class, ticket_dest, ticket_amount)
  values (p_to, no_, e.full_name, e.full_name_en, e.national_id, e.is_saudi, e.gender, e.job_title, e.job_title_en, case when p_mode = 'carry' then e.hire_date else p_on end,
      e.basic, e.housing, e.transport, e.iban, e.phone, e.email, e.nationality, e.birth_date, e.marital_status, e.dependents, e.official_profession, e.education, e.specialization,
      e.emergency_name, e.emergency_relation, e.emergency_phone, e.short_address, e.national_address, e.is_muslim, e.sponsorship, e.sponsor_name, e.border_no, e.iqama_job,
      e.gcc_emp_pct, e.gcc_er_pct, e.pay_basis, e.daily_rate, case when p_mode = 'carry' then greatest(coalesce(bal, 0), 0) end, case when p_mode = 'carry' then p_on end,
      e.ticket_every, e.ticket_persons, e.ticket_class, e.ticket_dest, e.ticket_amount)
  returning id into nid;
  insert into public.employee_documents(company_id, employee_id, doc_type, title, title_en, doc_no, issue_date, expiry_date, notes, issuer)
    select p_to, nid, d.doc_type, d.title, d.title_en, d.doc_no, d.issue_date, d.expiry_date, 'منقول من منشأة المجموعة', d.issuer from public.employee_documents d where d.employee_id = p_emp;
  insert into public.employee_dependents(company_id, employee_id, name, name_en, relation, gender, birth_date, nationality, id_no, id_expiry, passport_no, passport_expiry, visa_no, visa_expiry, fee_by, yearly_fee, active, note)
    select p_to, nid, d.name, d.name_en, d.relation, d.gender, d.birth_date, d.nationality, d.id_no, d.id_expiry, d.passport_no, d.passport_expiry, d.visa_no, d.visa_expiry, d.fee_by, d.yearly_fee, d.active, d.note
      from public.employee_dependents d where d.employee_id = p_emp;
  update public.employees set end_date = p_on - 1, end_reason = 'transfer' where id = p_emp;
  insert into public.employee_transfers(from_company, to_company, from_emp, to_emp, on_date, mode, leave_days, note)
    values (e.company_id, p_to, p_emp, nid, p_on, p_mode, bal, public.hr4_txt(p_note, 500));
  return nid;
end $$;

-- ================= 19. advanced HR analytics (gap «تحليلات الموارد البشرية المتقدمة») =================
-- Regretted / non-regretted and first-year turnover, time and cost to hire, the sources that hire, the Bradford factor (S² × D over the
-- last 12 months, from approved sick-leave requests), training hours per employee and the span of control.
create or replace function public.hr_analytics_plus(p_company uuid, p_year int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ys date := make_date(p_year, 1, 1); ye date := make_date(p_year, 12, 31); td date := public.riyadh_today();
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (with e as (select * from public.employees x where x.company_id = p_company and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, x.id))),
    lv as (select * from e where e.end_date between ys and ye and coalesce(e.end_reason, '') <> 'transfer'),
    hc as (select (select count(*) from e where e.hire_date <= ys and (e.end_date is null or e.end_date >= ys)) a, (select count(*) from e where e.hire_date <= least(ye, td) and (e.end_date is null or e.end_date >= least(ye, td))) b),
    hires as (select c.id, c.source, c.opening_id, o.created_at::date opened, o.cost, em.created_at::date hired_on from public.candidates c join public.job_openings o on o.id = c.opening_id
               join public.employees em on em.id = c.employee_id where c.company_id = p_company and c.stage = 'hired' and em.created_at::date between ys and ye),
    sick as (select r.employee_id, count(*) s, sum(coalesce(r.days, r.to_date - r.from_date + 1)) d from public.requests r join e on e.id = r.employee_id
              where r.kind = 'leave' and r.sub = 'sick' and r.status = 'approved' and r.from_date >= td - 365 group by r.employee_id),
    act as (select * from e where e.end_date is null or e.end_date >= td),
    span as (select m.id, m.full_name, count(r.id) n from act m join act r on r.manager_id = m.id group by m.id, m.full_name),
    trn as (select a.employee_id, sum(coalesce(t.hours, 0)) h from public.training_attendees a join public.trainings t on t.id = a.training_id
             where a.company_id = p_company and a.status = 'completed' and coalesce(t.end_date, t.start_date) between ys and ye group by a.employee_id)
    select jsonb_build_object('year', p_year,
      'headcount_start', (select a from hc), 'headcount_end', (select b from hc),
      'leavers', (select count(*) from lv), 'regretted', (select count(*) from lv where exit_regretted), 'non_regretted', (select count(*) from lv where exit_regretted = false),
      'unclassified', (select count(*) from lv where exit_regretted is null),
      'turnover_pct', (select case when (a + b) > 0 then round((select count(*) from lv) * 200.0 / (a + b), 1) else 0 end from hc),
      'regretted_pct', (select case when (a + b) > 0 then round((select count(*) from lv where exit_regretted) * 200.0 / (a + b), 1) else 0 end from hc),
      'first_year_leavers', (select count(*) from lv where lv.end_date - lv.hire_date < 365),
      'first_year_pct', (select case when count(*) > 0 then round(count(*) filter (where x.end_date is not null and x.end_date - x.hire_date < 365 and x.end_date <= td) * 100.0 / count(*), 1) else 0 end
                           from e x where x.hire_date between ys - 365 and ye - 365),
      'hires', (select count(*) from hires), 'time_to_hire', (select round(avg(hired_on - opened), 1) from hires),
      'cost_per_hire', (select case when count(*) > 0 then round(coalesce((select sum(o.cost) from public.job_openings o where o.company_id = p_company and o.id in (select opening_id from hires)), 0)
                         + coalesce((select sum(v.value::numeric) from public.expat_recruits x2, jsonb_each_text(x2.costs) v where x2.company_id = p_company and x2.created_at::date between ys and ye and v.value ~ '^[0-9.]+$'), 0), 2) / count(*) end from hires),
      'openings', coalesce((select jsonb_agg(jsonb_build_object('title', o.title, 'hires', x.n, 'days', x.days, 'cost', o.cost) order by x.days desc) from (select opening_id, count(*) n, round(avg(hired_on - opened), 1) days from hires group by opening_id) x
                    join public.job_openings o on o.id = x.opening_id), '[]'::jsonb),
      'sources', coalesce((select jsonb_agg(jsonb_build_object('source', s.src, 'applied', s.applied, 'interviewed', s.iv, 'hired', s.hired, 'rate', case when s.applied > 0 then round(s.hired * 100.0 / s.applied, 1) else 0 end) order by s.hired desc, s.applied desc)
                    from (select coalesce(c.source, 'manual') src, count(*) applied, count(*) filter (where c.stage in ('interview', 'offer', 'hired') or c.interview_at is not null) iv, count(*) filter (where c.stage = 'hired') hired
                            from public.candidates c where c.company_id = p_company and c.created_at::date between ys and ye group by 1) s), '[]'::jsonb),
      'bradford', coalesce((select jsonb_agg(jsonb_build_object('employee_id', x.id, 'name', x.full_name, 'spells', sk.s, 'days', sk.d, 'score', sk.s * sk.s * sk.d) order by sk.s * sk.s * sk.d desc)
                    from sick sk join act x on x.id = sk.employee_id), '[]'::jsonb),
      'training_hours', (select round(coalesce(sum(h), 0), 1) from trn), 'training_per_emp', (select case when (select count(*) from act) > 0 then round(coalesce(sum(h), 0) / (select count(*) from act), 1) else 0 end from trn),
      'managers', (select count(*) from span), 'span_avg', (select round(avg(n), 1) from span), 'span_max', (select max(n) from span),
      'staff_per_manager', (select case when count(*) > 0 then round((select count(*) from act) * 1.0 / count(*), 1) end from span),
      'spans', coalesce((select jsonb_agg(jsonb_build_object('employee_id', id, 'name', full_name, 'reports', n) order by n desc) from span), '[]'::jsonb)));
end $$;

-- ================= 20. pulse surveys, heat map by department and action plans (gap «استبيانات النبض الدورية وخطط العمل») =================
alter table public.surveys add column if not exists repeat text check (repeat in ('monthly', 'quarterly'));
alter table public.surveys add column if not exists next_on date;
alter table public.surveys add column if not exists series_id uuid references public.surveys(id) on delete set null;
create index if not exists surveys_series_id_fk on public.surveys(series_id);
-- the department of each answer, kept apart from the answers (no grants, no policies): only the heat map reads it, from 3 answers per group
create table if not exists public.survey_resp_depts (
  response_id uuid primary key references public.survey_responses(id) on delete cascade,
  survey_id uuid not null references public.surveys(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  department_id uuid references public.departments(id) on delete set null);
create index if not exists survey_resp_depts_company_id_fk on public.survey_resp_depts(company_id);
create index if not exists survey_resp_depts_survey_id_fk on public.survey_resp_depts(survey_id);
create index if not exists survey_resp_depts_department_id_fk on public.survey_resp_depts(department_id);
alter table public.survey_resp_depts enable row level security;
revoke all on public.survey_resp_depts from anon, authenticated;
create or replace function public.hr4_survey_dept_trg() returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.survey_resp_depts(response_id, survey_id, company_id, department_id)
  values (new.id, new.survey_id, new.company_id, (select e.department_id from public.members m join public.employees e on e.id = m.employee_id
                                                    where m.company_id = new.company_id and m.user_id = (select auth.uid()) limit 1));
  return null;
end $$;
revoke all on function public.hr4_survey_dept_trg() from public, anon, authenticated;
drop trigger if exists survey_responses_dept on public.survey_responses;
create trigger survey_responses_dept after insert on public.survey_responses for each row execute function public.hr4_survey_dept_trg();

create table if not exists public.survey_actions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  survey_id uuid references public.surveys(id) on delete set null,
  department_id uuid references public.departments(id) on delete set null,
  title text not null check (length(btrim(title)) between 3 and 300),
  owner_emp uuid references public.employees(id) on delete set null,
  due_on date,
  status text not null default 'open' check (status in ('open', 'in_progress', 'done')),
  note text check (note is null or length(note) <= 1000),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), updated_at timestamptz);
create index if not exists survey_actions_company_id_fk on public.survey_actions(company_id);
create index if not exists survey_actions_survey_id_fk on public.survey_actions(survey_id);
create index if not exists survey_actions_department_id_fk on public.survey_actions(department_id);
create index if not exists survey_actions_owner_emp_fk on public.survey_actions(owner_emp);
alter table public.survey_actions enable row level security;
revoke all on public.survey_actions from anon, authenticated;
grant select on public.survey_actions to authenticated;
drop policy if exists sa_read on public.survey_actions;
create policy sa_read on public.survey_actions for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_ann'))
  or owner_emp in (select public.my_emp_ids()) or department_id in (select d.id from public.departments d where d.head_id in (select public.my_emp_ids())));

create or replace function public.survey_repeat_set(p_survey uuid, p_repeat text, p_next date) returns void
language plpgsql security definer set search_path = public as $$
declare s public.surveys;
begin
  select * into s from public.surveys where id = p_survey;
  if s.id is null or not coalesce(public.hr4_can(s.company_id, 'hr_ann'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_repeat is not null and p_repeat not in ('monthly', 'quarterly') then raise exception 'التكرار شهري أو ربع سنوي'; end if;
  if p_repeat is not null and (p_next is null or p_next <= public.riyadh_today()) then raise exception 'حدد تاريخ النسخة القادمة'; end if;
  update public.surveys set repeat = p_repeat, next_on = case when p_repeat is null then null else p_next end, series_id = coalesce(series_id, case when p_repeat is not null then id end) where id = p_survey;
end $$;
-- opens the next copy of each repeating survey that is due (internal; the app calls survey_repeat_due, the daily job hr4_daily)
create or replace function public.hr4_survey_spawn(p_company uuid) returns int language plpgsql security definer set search_path = public as $$
declare s record; n int := 0; nid uuid;
begin
  for s in select * from public.surveys where (p_company is null or company_id = p_company) and repeat is not null and next_on <= public.riyadh_today() for update loop
    insert into public.surveys(company_id, title, kind, questions, anonymous, status, closes_on, created_by, repeat, next_on, series_id)
    values (s.company_id, left(regexp_replace(s.title, ' — [0-9]{4}-[0-9]{2}$', '') || ' — ' || to_char(s.next_on, 'YYYY-MM'), 150), s.kind, s.questions, s.anonymous, 'open', s.next_on + 14, s.created_by,
      s.repeat, (s.next_on + case s.repeat when 'monthly' then interval '1 month' else interval '3 months' end)::date, coalesce(s.series_id, s.id)) returning id into nid;
    update public.surveys set repeat = null, next_on = null, status = 'closed', series_id = coalesce(series_id, id) where id = s.id;
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public.hr4_survey_spawn(uuid) from public, anon, authenticated;
create or replace function public.survey_repeat_due(p_company uuid) returns int
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.hr4_can(p_company, 'hr_ann'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return public.hr4_survey_spawn(p_company);
end $$;
-- averages per department for the rating questions; a department with fewer than 3 answers joins «others», shown only from 3 too
create or replace function public.survey_heatmap(p_survey uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.surveys;
begin
  select * into s from public.surveys where id = p_survey;
  if s.id is null or not coalesce(public.hr4_can(s.company_id, 'hr_ann'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (with a as (select r.answers, d.department_id from public.survey_responses r left join public.survey_resp_depts d on d.response_id = r.id where r.survey_id = p_survey),
    g as (select a.*, case when count(*) over (partition by department_id) >= 3 then department_id::text else 'other' end grp from a),
    q as (select (ord - 1)::int i, x->>'type' ty, x->>'t' t from jsonb_array_elements(s.questions) with ordinality z(x, ord) where x->>'type' in ('scale', 'enps')),
    cell as (select g.grp, q.i, case when q.ty = 'enps' then
                round((count(*) filter (where g.answers->>q.i ~ '^[0-9]+$' and (g.answers->>q.i)::numeric >= 9) - count(*) filter (where g.answers->>q.i ~ '^[0-9]+$' and (g.answers->>q.i)::numeric <= 6))
                      * 100.0 / nullif(count(*) filter (where g.answers->>q.i ~ '^[0-9]+$'), 0))
              else round(avg((g.answers->>q.i)::numeric) filter (where g.answers->>q.i ~ '^[0-9]+$'), 2) end v
               from g cross join q group by g.grp, q.i, q.ty),
    gn as (select grp, count(*) n from g group by grp having count(*) >= 3)
    select jsonb_build_object('n', (select count(*) from a), 'questions', coalesce((select jsonb_agg(jsonb_build_object('i', i, 'type', ty, 't', t) order by i) from q), '[]'::jsonb),
      'groups', coalesce((select jsonb_agg(jsonb_build_object('group', gn.grp, 'name', case when gn.grp = 'other' then null else (select name from public.departments where id = gn.grp::uuid) end,
          'n', gn.n, 'vals', (select jsonb_object_agg(c.i, c.v) from cell c where c.grp = gn.grp)) order by gn.n desc) from gn), '[]'::jsonb),
      'hidden', (select count(*) from g where grp = 'other') between 1 and 2));
end $$;
-- each survey of a repeating series: answers, average of the rating questions and the eNPS
create or replace function public.survey_trend(p_survey uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.surveys; sid uuid;
begin
  select * into s from public.surveys where id = p_survey;
  if s.id is null or not coalesce(public.hr4_can(s.company_id, 'hr_ann'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  sid := coalesce(s.series_id, s.id);
  return coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'title', v.title, 'at', v.created_at, 'n', v.n, 'avg', v.av, 'enps', v.np) order by v.created_at) from (
    select x.id, x.title, x.created_at, (select count(*) from public.survey_responses r where r.survey_id = x.id) n,
      case when (select count(*) from public.survey_responses r where r.survey_id = x.id) >= 3 then
        (select round(avg((r.answers->>(q.ord - 1)::int)::numeric), 2) from public.survey_responses r, jsonb_array_elements(x.questions) with ordinality q(v, ord)
          where r.survey_id = x.id and q.v->>'type' = 'scale' and r.answers->>(q.ord - 1)::int ~ '^[0-9]+$') end av,
      case when (select count(*) from public.survey_responses r where r.survey_id = x.id) >= 3 then
        (select round((count(*) filter (where (r.answers->>(q.ord - 1)::int)::numeric >= 9) - count(*) filter (where (r.answers->>(q.ord - 1)::int)::numeric <= 6)) * 100.0 / nullif(count(*), 0))
           from public.survey_responses r, jsonb_array_elements(x.questions) with ordinality q(v, ord) where r.survey_id = x.id and q.v->>'type' = 'enps' and r.answers->>(q.ord - 1)::int ~ '^[0-9]+$') end np
    from public.surveys x where x.company_id = s.company_id and (x.id = sid or x.series_id = sid)) v), '[]'::jsonb);
end $$;
create or replace function public.survey_action_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare aid uuid := p_id; me uuid := public.my_employee(p_company); a public.survey_actions; dep uuid := nullif(p->>'department_id', '')::uuid;
begin
  if aid is not null then select * into a from public.survey_actions where id = aid and company_id = p_company; if a.id is null then raise exception 'الإجراء غير موجود'; end if; end if;
  if not coalesce((public.hr4_can(p_company, 'hr_ann') or (me is not null and (a.owner_emp = me or exists(select 1 from public.departments d where d.id = coalesce(dep, a.department_id) and d.head_id = me and d.company_id = p_company)))), false) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if nullif(p->>'survey_id', '') is not null and not exists(select 1 from public.surveys where id = (p->>'survey_id')::uuid and company_id = p_company) then raise exception 'الاستبيان غير موجود'; end if;
  if dep is not null and not exists(select 1 from public.departments where id = dep and company_id = p_company) then raise exception 'القسم غير موجود'; end if;
  if nullif(p->>'owner_emp', '') is not null and not exists(select 1 from public.employees where id = (p->>'owner_emp')::uuid and company_id = p_company) then raise exception 'المسؤول غير موجود'; end if;
  if coalesce(p->>'status', 'open') not in ('open', 'in_progress', 'done') then raise exception 'الحالة غير صحيحة'; end if;
  if aid is null then
    insert into public.survey_actions(company_id, survey_id, department_id, title, owner_emp, due_on, status, note)
    values (p_company, nullif(p->>'survey_id', '')::uuid, dep, btrim(p->>'title'), nullif(p->>'owner_emp', '')::uuid, nullif(p->>'due_on', '')::date, coalesce(p->>'status', 'open'), public.hr4_txt(p->>'note', 1000))
    returning id into aid;
  else
    update public.survey_actions set department_id = dep, title = btrim(p->>'title'), owner_emp = nullif(p->>'owner_emp', '')::uuid, due_on = nullif(p->>'due_on', '')::date,
      status = coalesce(p->>'status', 'open'), note = public.hr4_txt(p->>'note', 1000), updated_at = now() where id = aid;
  end if;
  return aid;
end $$;

-- ================= the anonymous links: an offer, a test, an interview booking, a consent (no sign-in; the token is the key) =================
create or replace function public.hr4_link_get(p_token text) returns public.hr_links language sql stable security definer set search_path = public as $$
  select * from public.hr_links where p_token ~ '^[0-9a-f]{64}$' and token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex') $$;
revoke all on function public.hr4_link_get(text) from public, anon, authenticated;

create or replace function public.hr_link_view(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare l public.hr_links; co public.companies; c public.candidates; o public.job_offers; t public.candidate_tests; base jsonb;
begin
  l := public.hr4_link_get(p_token);
  if l.token_hash is null then return null; end if;
  select * into co from public.companies where id = l.company_id;
  select * into c from public.candidates where id = l.candidate_id;
  base := jsonb_build_object('kind', l.kind, 'company', co.name, 'company_en', co.name_en, 'logo', co.logo, 'candidate', c.full_name, 'expired', l.expires_at < now(), 'used', l.used_at is not null);
  if l.kind = 'offer' then
    select * into o from public.job_offers where id = l.ref_id;
    if o.id is null then return null; end if;
    if o.status = 'sent' and o.expires_on < public.riyadh_today() then update public.job_offers set status = 'expired' where id = o.id; o.status := 'expired'; end if;
    return base || jsonb_build_object('offer', jsonb_build_object('job', o.job_title, 'dept', (select d.name from public.positions p join public.departments d on d.id = p.department_id where p.id = o.position_id),
      'basic', o.basic, 'housing', o.housing, 'transport', o.transport, 'other', o.other_allow, 'total', o.basic + o.housing + o.transport + o.other_allow, 'benefits', o.benefits,
      'start_on', o.start_on, 'probation_days', o.probation_days, 'contract_type', o.contract_type, 'contract_months', o.contract_months, 'expires_on', o.expires_on,
      'status', o.status, 'responded_at', o.responded_at, 'signer', o.signer_name));
  elsif l.kind = 'test' then
    select * into t from public.candidate_tests where id = l.ref_id;
    if t.id is null then return null; end if;
    return base || jsonb_build_object('test', jsonb_build_object('title', (select title from public.courses where id = t.course_id), 'due_at', t.due_at, 'done', t.taken_at is not null,
      'score', t.score, 'total', t.total, 'pct', t.pct, 'passed', t.passed,
      'questions', case when t.taken_at is null and l.expires_at >= now() then coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'q', q.q, 'options', q.options) order by q.sort, q.id)
                     from public.course_questions q where q.course_id = t.course_id), '[]'::jsonb) else '[]'::jsonb end));
  elsif l.kind = 'slot' then
    return base || jsonb_build_object('job', (select title from public.job_openings where id = c.opening_id),
      'booked', (select jsonb_build_object('id', s.id, 'starts_at', s.starts_at, 'minutes', s.minutes, 'mode', s.mode, 'place', s.place, 'link', s.link)
                   from public.interview_slots s where s.candidate_id = c.id and s.opening_id = c.opening_id and s.status = 'open' order by s.starts_at desc limit 1),
      'slots', case when l.expires_at >= now() then coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'starts_at', s.starts_at, 'minutes', s.minutes, 'mode', s.mode) order by s.starts_at)
                 from public.interview_slots s where s.opening_id = c.opening_id and s.status = 'open' and s.candidate_id is null and s.starts_at > now() + interval '2 hours'), '[]'::jsonb) else '[]'::jsonb end);
  else
    return base || jsonb_build_object('until', c.pool_until, 'consent', c.pool_consent_at is not null, 'in_pool', c.pool);
  end if;
end $$;

create or replace function public.hr_link_act(p_token text, p_action text, p_data jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare l public.hr_links; o public.job_offers; t public.candidate_tests; c public.candidates; q record; sc int := 0; tot int := 0; pp int; ip text;
begin
  l := public.hr4_link_get(p_token);
  if l.token_hash is null then raise exception 'الرابط غير صالح'; end if;
  if l.expires_at < now() then raise exception 'انتهت صلاحية الرابط'; end if;
  ip := left(coalesce(nullif(current_setting('request.headers', true), '')::jsonb->>'cf-connecting-ip', ''), 45);
  if l.kind = 'offer' then
    select * into o from public.job_offers where id = l.ref_id for update;
    if o.status <> 'sent' then raise exception 'العرض لم يعد متاحا'; end if;
    if o.expires_on < public.riyadh_today() then update public.job_offers set status = 'expired' where id = o.id; raise exception 'انتهت مدة العرض'; end if;
    if p_action = 'accept' then
      if length(btrim(coalesce(p_data->>'name', ''))) < 3 or coalesce((p_data->>'agree')::boolean, false) is not true then raise exception 'اكتب اسمك الكامل ووافق على العرض'; end if;
      update public.job_offers set status = 'accepted', responded_at = now(), signer_name = left(btrim(p_data->>'name'), 150), response_note = public.hr4_txt(p_data->>'note', 1000), response_ip = nullif(ip, '') where id = o.id;
    elsif p_action = 'decline' then
      update public.job_offers set status = 'declined', responded_at = now(), response_note = public.hr4_txt(p_data->>'note', 1000), response_ip = nullif(ip, '') where id = o.id;
    else raise exception 'إجراء غير صحيح'; end if;
    update public.hr_links set used_at = now() where token_hash = l.token_hash;
    return jsonb_build_object('status', case when p_action = 'accept' then 'accepted' else 'declined' end);
  elsif l.kind = 'test' then
    select * into t from public.candidate_tests where id = l.ref_id for update;
    if p_action <> 'submit' or t.taken_at is not null then raise exception 'أُرسلت الإجابات من قبل'; end if;
    if jsonb_typeof(coalesce(p_data->'answers', 'null')) <> 'object' then raise exception 'الإجابات غير مكتملة'; end if;
    for q in select k.question_id, k.answer from public.course_keys k join public.course_questions x on x.id = k.question_id where x.course_id = t.course_id loop
      tot := tot + 1;
      if (p_data->'answers'->>q.question_id::text) ~ '^[0-9]{1,2}$' and (p_data->'answers'->>q.question_id::text)::int = q.answer then sc := sc + 1; end if;
    end loop;
    select pass_pct into pp from public.courses where id = t.course_id;
    update public.candidate_tests set score = sc, total = tot, pct = case when tot > 0 then round(sc * 100.0 / tot, 2) else 0 end,
      passed = tot > 0 and sc * 100.0 / tot >= pp, taken_at = now() where id = t.id;
    update public.hr_links set used_at = now() where token_hash = l.token_hash;
    return jsonb_build_object('score', sc, 'total', tot, 'passed', tot > 0 and sc * 100.0 / tot >= pp);
  elsif l.kind = 'slot' then
    if p_action <> 'book' or nullif(p_data->>'slot', '') is null then raise exception 'اختر موعدا'; end if;
    perform public.hr4_slot_book((p_data->>'slot')::uuid, l.candidate_id);
    if (select starts_at from public.interview_slots where id = (p_data->>'slot')::uuid) < now() + interval '2 hours' then raise exception 'الموعد قريب جدا، اختر موعدا آخر'; end if;
    update public.hr_links set used_at = now() where token_hash = l.token_hash;
    return (select jsonb_build_object('starts_at', s.starts_at, 'minutes', s.minutes, 'mode', s.mode, 'place', s.place, 'link', s.link) from public.interview_slots s where s.id = (p_data->>'slot')::uuid);
  else
    select * into c from public.candidates where id = l.candidate_id for update;
    if p_action = 'accept' then update public.candidates set pool_consent_at = now(), pool_consent_how = 'رابط الموافقة' || coalesce(' · ' || nullif(ip, ''), '') where id = c.id;
    elsif p_action = 'decline' then update public.candidates set pool = false, pool_until = null, pool_consent_at = null where id = c.id;
    else raise exception 'إجراء غير صحيح'; end if;
    update public.hr_links set used_at = now() where token_hash = l.token_hash;
    return jsonb_build_object('status', p_action);
  end if;
end $$;

-- ================= alerts for the bell (one call): what waits for the caller in these features =================
create or replace function public.hr4_my_alerts(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); hr boolean := public.has_role(p_company, array['owner','admin','hr']); td date := public.riyadh_today(); out jsonb := '[]'; n int; m int;
begin
  if me is null and not hr and not coalesce(public.has_role(p_company, array['finance']), false) then return '[]'::jsonb; end if;
  if me is not null then
    select count(*), count(*) filter (where due_on < td) into n, m from public.onboard_tasks where company_id = p_company and assignee_emp = me and status = 'open';
    if n > 0 then out := out || jsonb_build_object('k', 'onb', 'n', n, 'late', m, 'h', '#/mytasks', 'hot', m > 0); end if;
    select count(*) into n from public.reviews r join public.review_cycles c on c.id = r.cycle_id where r.employee_id = me and c.status = 'open' and c.self_review and r.status = 'draft' and r.self_at is null;
    if n > 0 then out := out || jsonb_build_object('k', 'self', 'n', n, 'h', '#/myperf', 'hot', true); end if;
    select count(*) into n from public.reviews r where r.employee_id = me and r.mid_at is not null and r.mid_emp_at is null and r.status = 'draft';
    if n > 0 then out := out || jsonb_build_object('k', 'mid', 'n', n, 'h', '#/myperf', 'hot', true); end if;
    select count(*) into n from public.pip_plans where employee_id = me and status in ('active', 'extended') and emp_ack_at is null;
    if n > 0 then out := out || jsonb_build_object('k', 'pip', 'n', n, 'h', '#/myperf', 'hot', true); end if;
    if exists(select 1 from public.employees e where e.id = me and e.hire_date >= td - 14 and (e.iban is null or not exists(select 1 from public.employee_documents d where d.employee_id = me))) then
      out := out || jsonb_build_object('k', 'pre', 'n', 1, 'h', '#/preboard', 'hot', true); end if;
    select count(*) into n from public.interview_slots s where s.company_id = p_company and s.status = 'open' and me = any(s.interviewers) and s.candidate_id is not null and s.starts_at between now() and now() + interval '2 days';
    if n > 0 then out := out || jsonb_build_object('k', 'iv', 'n', n, 'h', '#/interviews', 'hot', true); end if;
    select count(*) into n from public.survey_actions a where a.company_id = p_company and a.owner_emp = me and a.status <> 'done' and a.due_on < td;
    if n > 0 then out := out || jsonb_build_object('k', 'sact', 'n', n, 'h', '#/pulse', 'hot', true); end if;
  end if;
  if public.has_role(p_company, array['finance', 'owner']) then
    select count(*) into n from public.job_offers where company_id = p_company and status = 'pending' and needs[1] = 'fin';
    if n > 0 then out := out || jsonb_build_object('k', 'ofin', 'n', n, 'h', '#/offers', 'hot', true); end if;
  end if;
  if public.has_role(p_company, array['owner']) then
    select count(*) into n from public.job_offers where company_id = p_company and status = 'pending' and needs[1] = 'gm';
    if n > 0 then out := out || jsonb_build_object('k', 'ogm', 'n', n, 'h', '#/offers', 'hot', true); end if;
  end if;
  if hr then
    select count(*) into n from public.job_changes where company_id = p_company and status = 'scheduled' and effective_on <= td + 7;
    if n > 0 then out := out || jsonb_build_object('k', 'jc', 'n', n, 'h', '#/jobhistory'); end if;
    select count(*) into n from public.employee_documents d join public.employees e on e.id = d.employee_id where d.company_id = p_company and d.doc_type = 'professional'
       and d.expiry_date <= td + 30 and (e.end_date is null or e.end_date >= td)
       and not exists(select 1 from public.employee_documents x where x.employee_id = d.employee_id and x.doc_type = 'professional' and coalesce(x.issuer, '') = coalesce(d.issuer, '') and x.expiry_date > d.expiry_date);
    if n > 0 then out := out || jsonb_build_object('k', 'lic', 'n', n, 'h', '#/licenses', 'hot', true); end if;
    select count(*) into n from public.employee_dependents d join public.employees e on e.id = d.employee_id where d.company_id = p_company and d.active and (e.end_date is null or e.end_date >= td)
       and least(coalesce(d.id_expiry, '9999-12-31'), coalesce(d.passport_expiry, '9999-12-31'), coalesce(d.visa_expiry, '9999-12-31')) <= td + 30;
    if n > 0 then out := out || jsonb_build_object('k', 'dep', 'n', n, 'h', '#/family'); end if;
    select count(*) into n from public.candidates where company_id = p_company and pool and pool_until < td and stage <> 'hired';
    if n > 0 then out := out || jsonb_build_object('k', 'pool', 'n', n, 'h', '#/talentpool'); end if;
    select count(*) into n from public.job_offers where company_id = p_company and status = 'accepted' and employee_id is null;
    if n > 0 then out := out || jsonb_build_object('k', 'acc', 'n', n, 'h', '#/offers', 'hot', true); end if;
    select count(*) into n from public.pip_plans p where p.company_id = p_company and p.status in ('active', 'extended')
       and coalesce((select max(on_date) from public.pip_checkins c where c.pip_id = p.id), p.start_on) <= td - p.check_every;
    if n > 0 then out := out || jsonb_build_object('k', 'pipc', 'n', n, 'h', '#/pip'); end if;
    select count(*) into n from public.pip_plans p where p.company_id = p_company and p.status in ('active', 'extended') and p.end_on < td;
    if n > 0 then out := out || jsonb_build_object('k', 'pipe', 'n', n, 'h', '#/pip', 'hot', true); end if;
    select count(*) into n from public.support_programs where company_id = p_company and status = 'active' and end_on between td and td + 30;
    if n > 0 then out := out || jsonb_build_object('k', 'sup', 'n', n, 'h', '#/hadaf'); end if;
    select count(*) into n from public.onboard_tasks where company_id = p_company and status = 'open' and due_on < td;
    if n > 0 then out := out || jsonb_build_object('k', 'onbl', 'n', n, 'h', '#/onboardplus'); end if;
  end if;
  return out;
end $$;

-- ================= the daily run (for the notify job: `select public.hr4_daily()`; not callable from the app) =================
create or replace function public.hr4_daily() returns jsonb language plpgsql security definer set search_path = public as $$
declare r record; n int := 0; s int; x int;
begin
  for r in select id from public.job_changes where status = 'scheduled' and effective_on <= public.riyadh_today() order by effective_on, created_at loop
    perform public.hr4_job_apply(r.id); n := n + 1;
  end loop;
  s := public.hr4_survey_spawn(null);
  update public.job_offers set status = 'expired' where status = 'sent' and expires_on < public.riyadh_today();
  get diagnostics x = row_count;
  return jsonb_build_object('job_changes', n, 'surveys', s, 'offers_expired', x);
end $$;
revoke all on function public.hr4_daily() from public, anon, authenticated;

-- ================= grants =================
do $$
declare f record;
begin
  for f in select p.oid::regprocedure sig from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in (
      'position_save','position_from_plan','positions_report','position_assign','job_change_schedule','job_change_cancel','job_changes_apply',
      'perf_cycle_setup','perf_scale_set','self_review_get','my_perf_tasks','self_review_save','review_mid_save','review_mid_ack','review_comp_save',
      'cal_session_create','cal_view','cal_adjust','cal_lock','merit_matrix_set','merit_apply','bonus_plan_save','bonus_plan_calc','bonus_line_set','bonus_plan_approve','bonus_plan_pay',
      'pip_save','pip_start','pip_checkin','pip_ack','pip_close','idp_save','idp_delete','idp_suggest','tna_report','training_feedback','training_scores_set','training_impact_set','training_cost_report',
      'offer_save','offer_submit','offer_decide','offer_send','offer_withdraw','offer_hire','rehire_set','candidate_former','pool_add','pool_remove','pool_consent_record','pool_consent_link',
      'pool_search','pool_attach','pool_expired','pool_purge','cand_check_save','cand_check_delete','cand_checks_default','hire_checks_set','cand_test_send',
      'slot_add','slot_book','slot_cancel','slot_link','my_interviews','onboard_template_save','onboard_owners_set','onboard_start','onboard_task_add','onboard_task_set','onboard_task_reassign',
      'my_onboard_tasks','onboard_status','preboard_me','preboard_set','preboard_doc_add','dependent_save','dependent_delete','dependent_insure','dependents_alerts','dependents_summary',
      'expat_rec_save','recruit_deadlines_set','nitaqat_rules_set','nit_cat_set','nitaqat_series','nitaqat_plan_save','nitaqat_plan_delete','support_save','support_claim_save','support_overview',
      'license_settings','license_req_set','license_alerts','group_transfer_targets','group_transfer','hr_analytics_plus','survey_repeat_set','survey_repeat_due','survey_heatmap','survey_trend',
      'survey_action_save','hr4_my_alerts') loop
    execute format('revoke all on function %s from public, anon', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;
revoke all on function public.hr_link_view(text), public.hr_link_act(text, text, jsonb) from public;
grant execute on function public.hr_link_view(text), public.hr_link_act(text, text, jsonb) to anon, authenticated;
notify pgrst, 'reload schema';

-- the read-only guard of 0294 on every new company table (a company past its grace period can read, never write)
do $$
declare t text;
begin
  for t in select c.table_name from information_schema.columns c join information_schema.tables x using (table_schema, table_name)
            where c.table_schema = 'public' and c.column_name = 'company_id' and x.table_type = 'BASE TABLE'
              and c.table_name <> all(public.ro_exempt()) loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
  end loop;
end $$;
notify pgrst, 'reload schema';

-- the monthly gross above which an offer needs finance and the general manager (owner's decision per company; empty = no limit)
create or replace function public.offer_limit_set(p_company uuid, p_limit numeric) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_limit is not null and p_limit < 0 then raise exception 'الحد غير صحيح'; end if;
  update public.companies set offer_limit = p_limit where id = p_company;
end $$;
revoke all on function public.offer_limit_set(uuid, numeric) from public, anon;
grant execute on function public.offer_limit_set(uuid, numeric) to authenticated;
notify pgrst, 'reload schema';
