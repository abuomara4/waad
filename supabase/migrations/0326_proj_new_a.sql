-- 0326: the project management office («غير موجودة», projects part A)
-- * Programmes: several projects under one programme with its budget; the figures are rolled up on the screen from project_pnl.
-- * Project requests: a business case (cost, benefit, risks) that is scored, reviewed and approved before a project and its cost
--   centre exist; a company may require every new project to start from an approved request (pmo_settings.require_request).
-- * Weighted criteria (company list) and the requests ranked by their weighted score.
-- * Stage gates: a milestone can be a gate with a checklist; work of the later milestones does not start until the gate is approved
--   by the project office (never by whoever asked for it).
-- * Periodic status report written by the project manager with a frozen snapshot of the figures, reviewed by the project office.
-- * Project charter, stakeholder register and communication plan; an issue log separate from the risks.
-- * Baselines: the approved plan kept and compared with the current plan; MS Project (XML) / Primavera (XER) plans imported.
-- Projects have no branch of their own (0123); the same readers as the project (projects RLS / proj_can / proj_mgr) read these records.

alter table public.companies add column if not exists pmo_settings jsonb not null default '{}';   -- {require_request, exec_over, psr, charter_req}

-- the companies where the caller runs the project office, as a set for the row rules (0219)
create or replace function public.proj_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m where m.user_id = (select auth.uid()) and coalesce(public.proj_can(m.company_id), false)
$$;
revoke all on function public.proj_cos() from public, anon;
grant execute on function public.proj_cos() to authenticated;

-- ================= settings =================
create or replace function public.pmo_settings_set(p_company uuid, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare cur jsonb; ex numeric := nullif(p->>'exec_over', '')::numeric;
begin
  if not coalesce(public.proj_can(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select pmo_settings into cur from public.companies where id = p_company;
  -- binding the owner's own authority (every project from a request, the amount that needs the top management) is for owner/admin
  if ((coalesce((p->>'require_request')::boolean, false) is distinct from coalesce((cur->>'require_request')::boolean, false))
      or (ex is distinct from nullif(cur->>'exec_over', '')::numeric))
     and not coalesce(public.has_role(p_company, array['owner','admin']), false) then
    raise exception 'هذا الإعداد للمالك أو مدير النظام' using errcode = '42501'; end if;
  if ex is not null and ex < 0 then raise exception 'المبلغ لا يكون سالبا'; end if;
  if coalesce(p->>'psr', '') not in ('', 'weekly', 'monthly') then raise exception 'دورية تقرير الحالة: أسبوعي أو شهري'; end if;
  update public.companies set pmo_settings = jsonb_build_object('require_request', coalesce((p->>'require_request')::boolean, false), 'exec_over', ex,
      'psr', nullif(p->>'psr', ''), 'charter_req', coalesce((p->>'charter_req')::boolean, false))
   where id = p_company;
end $$;

-- ================= programmes =================
create table if not exists public.proj_programs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  name text not null check (length(btrim(name)) between 2 and 150),
  goal text check (goal is null or length(goal) <= 2000),
  sponsor_emp uuid references public.employees(id) on delete set null,
  manager_emp uuid references public.employees(id) on delete set null,
  budget numeric(16,2) check (budget is null or budget >= 0),
  start_date date, end_date date,
  status text not null default 'active' check (status in ('active','on_hold','closed')),
  created_at timestamptz not null default now(),
  unique (company_id, no),
  check (end_date is null or start_date is null or end_date >= start_date)
);
create index if not exists proj_programs_company on public.proj_programs(company_id, status);
create index if not exists proj_programs_sponsor_fk on public.proj_programs(sponsor_emp);
create index if not exists proj_programs_manager_fk on public.proj_programs(manager_emp);
alter table public.projects add column if not exists program_id uuid references public.proj_programs(id) on delete set null;
create index if not exists projects_program on public.projects(program_id);
alter table public.proj_programs enable row level security;
revoke all on public.proj_programs from anon, authenticated;
grant select on public.proj_programs to authenticated;
drop policy if exists proj_programs_r on public.proj_programs;
create policy proj_programs_r on public.proj_programs for select using (company_id in (select public.proj_cos()));

create or replace function public.program_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; nm text := btrim(coalesce(p->>'name', '')); sp uuid := nullif(p->>'sponsor_emp', '')::uuid; mg uuid := nullif(p->>'manager_emp', '')::uuid;
        bd numeric := nullif(p->>'budget', '')::numeric; sd date := nullif(p->>'start_date', '')::date; ed date := nullif(p->>'end_date', '')::date; st text := coalesce(nullif(p->>'status', ''), 'active');
begin
  if not coalesce(public.proj_can(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(nm) < 2 or length(nm) > 150 then raise exception 'اسم البرنامج مطلوب'; end if;
  if (sp is not null and not exists(select 1 from public.employees where id = sp and company_id = p_company))
     or (mg is not null and not exists(select 1 from public.employees where id = mg and company_id = p_company)) then raise exception 'الموظف لا يخص المنشأة'; end if;
  if bd is not null and bd < 0 then raise exception 'المبلغ لا يكون سالبا'; end if;
  if ed is not null and sd is not null and ed < sd then raise exception 'تاريخ النهاية قبل البداية'; end if;
  if st not in ('active','on_hold','closed') then raise exception 'حالة غير معروفة'; end if;
  if v is null then
    insert into public.proj_programs(company_id, no, name, goal, sponsor_emp, manager_emp, budget, start_date, end_date, status)
    values (p_company, public.next_doc_no(p_company, 'PGM'), nm, nullif(btrim(coalesce(p->>'goal', '')), ''), sp, mg, round(bd, 2), sd, ed, st) returning id into v;
  else
    update public.proj_programs set name = nm, goal = nullif(btrim(coalesce(p->>'goal', '')), ''), sponsor_emp = sp, manager_emp = mg, budget = round(bd, 2), start_date = sd, end_date = ed, status = st
     where id = v and company_id = p_company;
    if not found then raise exception 'البرنامج غير موجود'; end if;
  end if;
  return v;
end $$;
-- a project joins (or leaves, null) a programme of its own company
create or replace function public.project_program_set(p_project uuid, p_program uuid) returns void language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.projects where id = p_project;
  if c is null or not coalesce(public.proj_can(c), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_program is not null and not exists(select 1 from public.proj_programs where id = p_program and company_id = c and status <> 'closed') then raise exception 'البرنامج غير موجود أو مغلق'; end if;
  update public.projects set program_id = p_program where id = p_project and company_id = c;
end $$;

-- ================= weighted criteria and project requests =================
create table if not exists public.proj_criteria (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 120),
  weight numeric(6,2) not null check (weight > 0 and weight <= 100),
  sort int not null default 0,
  active boolean not null default true
);
create index if not exists proj_criteria_company on public.proj_criteria(company_id, sort);
alter table public.proj_criteria enable row level security;
revoke all on public.proj_criteria from anon, authenticated;
grant select on public.proj_criteria to authenticated;
drop policy if exists proj_criteria_r on public.proj_criteria;
create policy proj_criteria_r on public.proj_criteria for select using (company_id in (select public.proj_cos()));

-- the company's list: rows given with an id are updated, new ones added, the ones left out stop being used (never deleted: old scores keep their meaning)
create or replace function public.pmo_criteria_set(p_company uuid, p jsonb) returns int language plpgsql security definer set search_path = public as $$
declare x jsonb; i int := 0; v uuid; keep uuid[] := '{}';
begin
  if not coalesce(public.proj_can(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if jsonb_typeof(coalesce(p, '[]')) <> 'array' or jsonb_array_length(coalesce(p, '[]')) > 20 then raise exception 'حتى 20 معيارا'; end if;
  for x in select * from jsonb_array_elements(coalesce(p, '[]')) loop
    i := i + 1; v := nullif(x->>'id', '')::uuid;
    if length(btrim(coalesce(x->>'name', ''))) < 2 then raise exception 'اسم المعيار مطلوب'; end if;
    if coalesce(nullif(x->>'weight', '')::numeric, 0) <= 0 or (x->>'weight')::numeric > 100 then raise exception 'وزن المعيار من 1 إلى 100'; end if;
    if v is not null then
      update public.proj_criteria set name = btrim(x->>'name'), weight = (x->>'weight')::numeric, sort = i, active = true where id = v and company_id = p_company;
      if not found then v := null; end if;
    end if;
    if v is null then insert into public.proj_criteria(company_id, name, weight, sort) values (p_company, btrim(x->>'name'), (x->>'weight')::numeric, i) returning id into v; end if;
    keep := keep || v;
  end loop;
  update public.proj_criteria set active = false where company_id = p_company and active and not (id = any(keep));
  return i;
end $$;

create table if not exists public.project_requests (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  title text not null check (length(btrim(title)) between 3 and 150),
  department_id uuid references public.departments(id) on delete set null,
  sponsor_emp uuid references public.employees(id) on delete set null,
  program_id uuid references public.proj_programs(id) on delete set null,
  need text check (need is null or length(need) <= 4000),            -- the business need / problem
  objectives text check (objectives is null or length(objectives) <= 4000),
  scope text check (scope is null or length(scope) <= 4000),
  alternatives text check (alternatives is null or length(alternatives) <= 4000),
  risks text check (risks is null or length(risks) <= 4000),
  est_cost numeric(16,2) check (est_cost is null or est_cost >= 0),          -- one-off cost to deliver
  est_benefit numeric(16,2) check (est_benefit is null or est_benefit >= 0),  -- yearly benefit (revenue or saving)
  est_opex numeric(16,2) check (est_opex is null or est_opex >= 0),          -- yearly running cost once delivered
  years int check (years is null or years between 1 and 30),                 -- the period of the case
  discount_pct numeric(5,2) check (discount_pct is null or discount_pct between 0 and 50),
  start_wanted date, months int check (months is null or months between 1 and 240),
  scores jsonb not null default '{}', score numeric(5,1), scored_by uuid, scored_name text, scored_at timestamptz,
  status text not null default 'draft' check (status in ('draft','submitted','returned','reviewed','approved','rejected','converted')),
  requested_by uuid default auth.uid(), requested_name text, submitted_at timestamptz,
  reviewed_by uuid, reviewed_name text, reviewed_at timestamptz,
  decided_by uuid, decided_name text, decided_at timestamptz, decision_note text check (decision_note is null or length(decision_note) <= 1000),
  project_id uuid references public.projects(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
create index if not exists project_requests_company on public.project_requests(company_id, status);
create index if not exists project_requests_by on public.project_requests(requested_by);
create index if not exists project_requests_department_fk on public.project_requests(department_id);
create index if not exists project_requests_sponsor_fk on public.project_requests(sponsor_emp);
create index if not exists project_requests_program_fk on public.project_requests(program_id);
create index if not exists project_requests_project_fk on public.project_requests(project_id);
alter table public.project_requests enable row level security;
revoke all on public.project_requests from anon, authenticated;
grant select on public.project_requests to authenticated;
drop policy if exists project_requests_r on public.project_requests;
-- the project office reads every request; whoever asked reads his own
create policy project_requests_r on public.project_requests for select using (company_id in (select public.proj_cos()) or requested_by = (select auth.uid()));

-- weighted score 0–100: Σ weight × score (1–5) ÷ Σ weight × 5 over the company's criteria in use (a criterion not scored counts 0)
create or replace function public.prq_score_of(p_company uuid, p_scores jsonb) returns numeric language sql stable security definer set search_path = public as $$
  select case when coalesce(sum(c.weight), 0) = 0 then null else round(sum(c.weight * least(greatest(coalesce((p_scores->>c.id::text)::numeric, 0), 0), 5)) * 100 / (sum(c.weight) * 5), 1) end
    from public.proj_criteria c where c.company_id = p_company and c.active
$$;
revoke all on function public.prq_score_of(uuid, jsonb) from public, anon, authenticated;

create or replace function public.prq_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; r public.project_requests; t text := btrim(coalesce(p->>'title', ''));
        dp uuid := nullif(p->>'department_id', '')::uuid; sp uuid := nullif(p->>'sponsor_emp', '')::uuid; pg uuid := nullif(p->>'program_id', '')::uuid;
begin
  if not (coalesce(public.is_member(p_company), false) and coalesce(public.module_on(p_company, 'proj'), false) and coalesce(public.aal_ok(), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(t) < 3 or length(t) > 150 then raise exception 'عنوان الطلب مطلوب'; end if;
  if dp is not null and not exists(select 1 from public.departments where id = dp and company_id = p_company) then raise exception 'الإدارة لا تخص المنشأة'; end if;
  if sp is not null and not exists(select 1 from public.employees where id = sp and company_id = p_company) then raise exception 'الموظف لا يخص المنشأة'; end if;
  if pg is not null and not exists(select 1 from public.proj_programs where id = pg and company_id = p_company) then raise exception 'البرنامج غير موجود أو مغلق'; end if;
  if v is null then
    insert into public.project_requests(company_id, no, title, requested_by, requested_name) values (p_company, public.next_doc_no(p_company, 'PRQ'), t, (select auth.uid()), public.ptw_who(p_company)) returning id into v;
  else
    select * into r from public.project_requests where id = v and company_id = p_company for update;
    if not found then raise exception 'الطلب غير موجود'; end if;
    if r.requested_by is distinct from (select auth.uid()) and not coalesce(public.proj_can(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
    if r.status not in ('draft','returned') then raise exception 'يُعدَّل الطلب وهو مسودة أو معاد للاستكمال فقط'; end if;
  end if;
  -- the sponsor and the programme are the office's fields: a requester's form without them keeps what the office set
  update public.project_requests set title = t, department_id = dp, sponsor_emp = case when p ? 'sponsor_emp' then sp else sponsor_emp end, program_id = case when p ? 'program_id' then pg else program_id end,
    need = nullif(btrim(coalesce(p->>'need', '')), ''), objectives = nullif(btrim(coalesce(p->>'objectives', '')), ''), scope = nullif(btrim(coalesce(p->>'scope', '')), ''),
    alternatives = nullif(btrim(coalesce(p->>'alternatives', '')), ''), risks = nullif(btrim(coalesce(p->>'risks', '')), ''),
    est_cost = round(nullif(p->>'est_cost', '')::numeric, 2), est_benefit = round(nullif(p->>'est_benefit', '')::numeric, 2), est_opex = round(nullif(p->>'est_opex', '')::numeric, 2),
    years = nullif(p->>'years', '')::int, discount_pct = nullif(p->>'discount_pct', '')::numeric, start_wanted = nullif(p->>'start_wanted', '')::date, months = nullif(p->>'months', '')::int
   where id = v and company_id = p_company;
  return v;
end $$;

create or replace function public.prq_submit(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare r public.project_requests;
begin
  select * into r from public.project_requests where id = p_id for update;
  if not found or (r.requested_by is distinct from (select auth.uid()) and not coalesce(public.proj_can(r.company_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status not in ('draft','returned') then raise exception 'قُدّم الطلب من قبل'; end if;
  if r.need is null or r.est_cost is null then raise exception 'اكتب الحاجة إلى المشروع وتكلفته التقديرية قبل التقديم'; end if;
  update public.project_requests set status = 'submitted', submitted_at = now() where id = r.id and company_id = r.company_id;
end $$;

-- the project office scores a request against the criteria; nobody scores his own request
create or replace function public.prq_score(p_id uuid, p_scores jsonb) returns numeric language plpgsql security definer set search_path = public as $$
declare r public.project_requests; k text; s numeric; clean jsonb := '{}';
begin
  select * into r from public.project_requests where id = p_id for update;
  if not found or not coalesce(public.proj_can(r.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.requested_by = (select auth.uid()) and not coalesce(public.sole_owner_ok(r.company_id, array['owner','admin']), false) then raise exception 'لا تقيّم طلبا قدمته بنفسك' using errcode = '42501'; end if;
  if r.status not in ('submitted','reviewed') then raise exception 'يُقيَّم الطلب المقدم فقط'; end if;
  if jsonb_typeof(coalesce(p_scores, '{}')) <> 'object' then raise exception 'صيغة التقييم غير صحيحة'; end if;
  for k in select jsonb_object_keys(coalesce(p_scores, '{}')) loop
    if not exists(select 1 from public.proj_criteria where id::text = k and company_id = r.company_id and active) then raise exception 'معيار غير معروف'; end if;
    s := nullif(p_scores->>k, '')::numeric;
    if s is null then continue; end if;
    if s not in (0, 1, 2, 3, 4, 5) then raise exception 'الدرجة من 0 إلى 5'; end if;
    clean := clean || jsonb_build_object(k, s);
  end loop;
  update public.project_requests set scores = clean, score = public.prq_score_of(r.company_id, clean), scored_by = (select auth.uid()), scored_name = public.ptw_who(r.company_id), scored_at = now()
   where id = r.id and company_id = r.company_id;
  return public.prq_score_of(r.company_id, clean);
end $$;

-- return / reject / approve. The project office approves; above the company's amount (pmo_settings.exec_over) its approval is a
-- recommendation and the owner or the system admin approves. The one who asked never decides his own request (a one-manager company aside).
create or replace function public.prq_decide(p_id uuid, p_act text, p_note text default null) returns text language plpgsql security definer set search_path = public as $$
declare r public.project_requests; ex numeric; top boolean; st text;
begin
  select * into r from public.project_requests where id = p_id for update;
  if not found or not coalesce(public.proj_can(r.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.requested_by = (select auth.uid()) and not coalesce(public.sole_owner_ok(r.company_id, array['owner','admin']), false) then raise exception 'لا تعتمد طلبا قدمته بنفسك' using errcode = '42501'; end if;
  if r.status not in ('submitted','reviewed') then raise exception 'الطلب ليس بانتظار قرار'; end if;
  top := coalesce(public.has_role(r.company_id, array['owner','admin']), false);
  select nullif(pmo_settings->>'exec_over', '')::numeric into ex from public.companies where id = r.company_id;
  if p_act in ('return','reject') then
    if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب السبب'; end if;
    st := case p_act when 'return' then 'returned' else 'rejected' end;
    update public.project_requests set status = st, decided_by = (select auth.uid()), decided_name = public.ptw_who(r.company_id), decided_at = now(), decision_note = left(btrim(p_note), 1000)
     where id = r.id and company_id = r.company_id;
  elsif p_act = 'approve' then
    if r.status = 'reviewed' and not top then raise exception 'يعتمد الطلب بعد التوصية المالك أو مدير النظام' using errcode = '42501'; end if;
    if r.status = 'reviewed' and r.reviewed_by = (select auth.uid()) and not coalesce(public.sole_owner_ok(r.company_id, array['owner','admin']), false) then
      raise exception 'يعتمد الطلب شخص غير من أوصى به' using errcode = '42501'; end if;
    if ex is not null and coalesce(r.est_cost, 0) > ex and not top then
      st := 'reviewed';
      update public.project_requests set status = st, reviewed_by = (select auth.uid()), reviewed_name = public.ptw_who(r.company_id), reviewed_at = now(),
        decision_note = nullif(left(btrim(coalesce(p_note, '')), 1000), '') where id = r.id and company_id = r.company_id;
    else
      st := 'approved';
      update public.project_requests set status = st, decided_by = (select auth.uid()), decided_name = public.ptw_who(r.company_id), decided_at = now(),
        decision_note = coalesce(nullif(left(btrim(coalesce(p_note, '')), 1000), ''), decision_note) where id = r.id and company_id = r.company_id;
    end if;
  else
    raise exception 'إجراء غير معروف';
  end if;
  return st;
end $$;

-- an approved request becomes a project (and its cost centre, 0123): the only way when the company requires requests
create or replace function public.prq_convert(p_id uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare r public.project_requests; v uuid; mg uuid := nullif(p->>'manager_id', '')::uuid;
begin
  select * into r from public.project_requests where id = p_id for update;
  if not found or not coalesce(public.proj_can(r.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'approved' then raise exception 'يُفتح المشروع من طلب معتمد فقط'; end if;
  if mg is not null and not exists(select 1 from public.employees where id = mg and company_id = r.company_id) then raise exception 'الموظف لا يخص المنشأة'; end if;
  perform set_config('waad.prq', r.id::text, true);
  insert into public.projects(company_id, name, billing, cost_budget, manager_id, department_id, program_id, start_date, status, note)
  values (r.company_id, coalesce(nullif(btrim(coalesce(p->>'name', '')), ''), r.title), 'internal', r.est_cost, mg, r.department_id,
          (select id from public.proj_programs where id = r.program_id and status <> 'closed'), coalesce(nullif(p->>'start_date', '')::date, r.start_wanted), 'active', 'طلب المشروع ' || r.no)
  returning id into v;
  perform set_config('waad.prq', '', true);
  update public.project_requests set status = 'converted', project_id = v where id = r.id and company_id = r.company_id;
  return v;
end $$;

-- the requests ranked by weighted score (the screen picks within a budget)
create or replace function public.prq_rank(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.proj_can(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'no', r.no, 'title', r.title, 'status', r.status, 'cost', r.est_cost, 'benefit', r.est_benefit, 'score', r.score,
      'department_id', r.department_id, 'program_id', r.program_id) order by r.score desc nulls last, r.est_cost nulls last, r.no)
    from public.project_requests r where r.company_id = p_company and r.status in ('submitted','reviewed','approved')), '[]');
end $$;

-- when the company requires it, a project is created only from an approved request (prq_convert); direct inserts through the API are refused
-- invoker rights (as projects_terms_guard 0260): current_user tells a direct API write from a Waad function
create or replace function public.projects_prq_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if tg_op = 'INSERT' and current_user in ('authenticated', 'anon') and coalesce(current_setting('waad.prq', true), '') = ''
     and coalesce((select (pmo_settings->>'require_request')::boolean from public.companies where id = new.company_id), false) then
    raise exception 'تبدأ المشاريع الجديدة بطلب مشروع معتمد' using errcode = '42501'; end if;
  if new.program_id is not null and (tg_op = 'INSERT' or new.program_id is distinct from old.program_id)
     and not exists(select 1 from public.proj_programs where id = new.program_id and company_id = new.company_id) then raise exception 'البرنامج غير موجود أو مغلق'; end if;
  return new;
end $$;
revoke all on function public.projects_prq_guard() from public, anon, authenticated;
drop trigger if exists projects_prq_guard on public.projects;
create trigger projects_prq_guard before insert or update of program_id on public.projects for each row execute function public.projects_prq_guard();

-- ================= stage gates =================
alter table public.project_milestones add column if not exists gate boolean not null default false;
alter table public.project_milestones add column if not exists gate_items jsonb not null default '[]';     -- [{item, done}]
alter table public.project_milestones add column if not exists gate_status text check (gate_status in ('open','pending','approved','rejected'));
alter table public.project_milestones add column if not exists gate_req_by uuid;
alter table public.project_milestones add column if not exists gate_req_name text;
alter table public.project_milestones add column if not exists gate_req_at timestamptz;
alter table public.project_milestones add column if not exists gate_by uuid;
alter table public.project_milestones add column if not exists gate_name text;
alter table public.project_milestones add column if not exists gate_at timestamptz;
alter table public.project_milestones add column if not exists gate_note text check (gate_note is null or length(gate_note) <= 1000);

-- the first earlier gate (by the plan's order) not yet approved: its name, or null
create or replace function public.ms_gate_block(p_project uuid, p_ms uuid) returns text language sql stable security definer set search_path = public as $$
  select g.name from public.project_milestones m join public.project_milestones g on g.project_id = m.project_id and g.id <> m.id and g.gate
     and coalesce(g.gate_status, 'open') <> 'approved'
     and (g.sort, coalesce(g.start_date, 'infinity'::date), g.created_at) < (m.sort, coalesce(m.start_date, 'infinity'::date), m.created_at)
   where m.id = p_ms and m.project_id = p_project
   order by g.sort, g.start_date, g.created_at limit 1
$$;
revoke all on function public.ms_gate_block(uuid, uuid) from public, anon, authenticated;

-- the gate fields move only through the gate functions; the work of a later milestone waits for the gate
create or replace function public.ms_gate_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare b text;
begin
  if coalesce(current_setting('waad.gate', true), '') = '' then
    if tg_op = 'INSERT' then
      if new.gate or new.gate_items <> '[]'::jsonb or new.gate_status is not null or new.gate_by is not null or new.gate_req_by is not null then raise exception 'تُضبط بوابة المرحلة من تبويب البوابات'; end if;
    elsif (new.gate, new.gate_items, new.gate_status, new.gate_req_by, new.gate_req_name, new.gate_req_at, new.gate_by, new.gate_name, new.gate_at, new.gate_note)
          is distinct from (old.gate, old.gate_items, old.gate_status, old.gate_req_by, old.gate_req_name, old.gate_req_at, old.gate_by, old.gate_name, old.gate_at, old.gate_note) then
      raise exception 'تُضبط بوابة المرحلة من تبويب البوابات';
    end if;
  end if;
  if tg_op = 'UPDATE' and new.progress > old.progress then
    b := public.ms_gate_block(new.project_id, new.id);
    if b is not null then raise exception 'لم تُعتمد بوابة المرحلة السابقة «%» بعد', b; end if;
  end if;
  return new;
end $$;
revoke all on function public.ms_gate_guard() from public, anon, authenticated;
drop trigger if exists ms_gate_guard on public.project_milestones;
create trigger ms_gate_guard before insert or update on public.project_milestones for each row execute function public.ms_gate_guard();

create or replace function public.task_gate_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare b text;
begin
  if new.milestone_id is not null and new.status in ('doing','done') and (tg_op = 'INSERT' or old.status = 'todo' or new.milestone_id is distinct from old.milestone_id) then
    b := public.ms_gate_block(new.project_id, new.milestone_id);
    if b is not null then raise exception 'لم تُعتمد بوابة المرحلة السابقة «%» بعد', b; end if;
  end if;
  return new;
end $$;
revoke all on function public.task_gate_guard() from public, anon, authenticated;
drop trigger if exists task_gate_guard on public.project_tasks;
create trigger task_gate_guard before insert or update of status, milestone_id on public.project_tasks for each row execute function public.task_gate_guard();

-- the project manager or the office makes a milestone a gate with its checklist (not once approved)
create or replace function public.ms_gate_set(p_ms uuid, p_gate boolean, p_items jsonb) returns void language plpgsql security definer set search_path = public as $$
declare m public.project_milestones; pr public.projects; cl jsonb;
begin
  select * into m from public.project_milestones where id = p_ms for update;
  if not found then raise exception 'المرحلة غير موجودة'; end if;
  select * into pr from public.projects where id = m.project_id;
  if not (coalesce(public.proj_can(pr.company_id), false) or coalesce(public.proj_mgr(pr.id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if pr.closed_at is not null then raise exception 'المشروع مغلق'; end if;
  if m.gate_status in ('pending','approved') then raise exception 'البوابة معتمدة أو بانتظار الاعتماد فلا تتغير'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('item', x, 'done', false) order by o), '[]') into cl
    from (select btrim(coalesce(e->>'item', e #>> '{}')) x, o from jsonb_array_elements(case when jsonb_typeof(p_items) = 'array' then p_items else '[]' end) with ordinality j(e, o)) z
   where x <> '' and length(x) <= 200;
  if coalesce(p_gate, false) and jsonb_array_length(cl) = 0 then raise exception 'أضف بندا واحدا على الأقل لقائمة التحقق'; end if;
  if jsonb_array_length(cl) > 30 then raise exception 'قائمة التحقق: 30 بندا على الأكثر'; end if;
  perform set_config('waad.gate', '1', true);
  update public.project_milestones set gate = coalesce(p_gate, false), gate_items = case when coalesce(p_gate, false) then cl else '[]' end,
    gate_status = case when coalesce(p_gate, false) then 'open' end, gate_note = null where id = m.id and project_id = pr.id;
  perform set_config('waad.gate', '', true);
end $$;
create or replace function public.ms_gate_tick(p_ms uuid, p_idx int, p_done boolean) returns void language plpgsql security definer set search_path = public as $$
declare m public.project_milestones; pr public.projects;
begin
  select * into m from public.project_milestones where id = p_ms for update;
  if not found then raise exception 'المرحلة غير موجودة'; end if;
  select * into pr from public.projects where id = m.project_id;
  if not (coalesce(public.proj_can(pr.company_id), false) or coalesce(public.proj_mgr(pr.id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not m.gate or m.gate_status not in ('open','rejected') then raise exception 'قائمة التحقق لا تتغير الآن'; end if;
  if p_idx is null or p_idx < 0 or p_idx >= jsonb_array_length(m.gate_items) then raise exception 'بند غير موجود'; end if;
  perform set_config('waad.gate', '1', true);
  update public.project_milestones set gate_items = jsonb_set(gate_items, array[p_idx::text, 'done'], to_jsonb(coalesce(p_done, false))) where id = m.id and project_id = pr.id;
  perform set_config('waad.gate', '', true);
end $$;
-- ask for the gate: every checklist item ticked and the milestone's work finished (its tasks done, or 100 % when it has none)
create or replace function public.ms_gate_request(p_ms uuid, p_note text default null) returns void language plpgsql security definer set search_path = public as $$
declare m public.project_milestones; pr public.projects; ch text;
begin
  select * into m from public.project_milestones where id = p_ms for update;
  if not found then raise exception 'المرحلة غير موجودة'; end if;
  select * into pr from public.projects where id = m.project_id;
  if not (coalesce(public.proj_can(pr.company_id), false) or coalesce(public.proj_mgr(pr.id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not m.gate then raise exception 'المرحلة ليست بوابة'; end if;
  if m.gate_status not in ('open','rejected') then raise exception 'طُلب اعتماد البوابة من قبل'; end if;
  if exists(select 1 from jsonb_array_elements(m.gate_items) e where not coalesce((e->>'done')::boolean, false)) then raise exception 'أكمل قائمة التحقق قبل طلب الاعتماد'; end if;
  if exists(select 1 from public.project_tasks t where t.milestone_id = m.id and t.status <> 'done') or (not exists(select 1 from public.project_tasks t where t.milestone_id = m.id) and m.progress < 100) then
    raise exception 'لم تكتمل أعمال المرحلة بعد'; end if;
  select pmo_settings->>'charter_req' into ch from public.companies where id = pr.company_id;
  if coalesce(ch::boolean, false) and not exists(select 1 from public.project_charters c where c.project_id = pr.id and c.status = 'approved') then raise exception 'يُعتمد ميثاق المشروع أولا'; end if;
  perform set_config('waad.gate', '1', true);
  update public.project_milestones set gate_status = 'pending', gate_req_by = (select auth.uid()), gate_req_name = public.ptw_who(pr.company_id), gate_req_at = now(),
    gate_note = nullif(left(btrim(coalesce(p_note, '')), 1000), '') where id = m.id and project_id = pr.id;
  perform set_config('waad.gate', '', true);
end $$;
-- the project office decides; never whoever asked for the gate
create or replace function public.ms_gate_decide(p_ms uuid, p_ok boolean, p_note text default null) returns text language plpgsql security definer set search_path = public as $$
declare m public.project_milestones; pr public.projects;
begin
  select * into m from public.project_milestones where id = p_ms for update;
  if not found then raise exception 'المرحلة غير موجودة'; end if;
  select * into pr from public.projects where id = m.project_id;
  if not coalesce(public.proj_can(pr.company_id), false) then raise exception 'يعتمد البوابة مكتب المشاريع' using errcode = '42501'; end if;
  if m.gate_status is distinct from 'pending' then raise exception 'البوابة ليست بانتظار الاعتماد'; end if;
  if m.gate_req_by = (select auth.uid()) and not coalesce(public.sole_owner_ok(pr.company_id, array['owner','admin']), false) then raise exception 'يعتمد البوابة شخص غير من طلبها' using errcode = '42501'; end if;
  if not coalesce(p_ok, false) and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  perform set_config('waad.gate', '1', true);
  update public.project_milestones set gate_status = case when coalesce(p_ok, false) then 'approved' else 'rejected' end, gate_by = (select auth.uid()), gate_name = public.ptw_who(pr.company_id), gate_at = now(),
    gate_note = coalesce(nullif(left(btrim(coalesce(p_note, '')), 1000), ''), gate_note) where id = m.id and project_id = pr.id;
  perform set_config('waad.gate', '', true);
  return case when coalesce(p_ok, false) then 'approved' else 'rejected' end;
end $$;

-- ================= issue log (separate from the risks: an issue has happened) =================
create table if not exists public.project_issues (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  no text not null,
  title text not null check (length(btrim(title)) between 3 and 200),
  detail text check (detail is null or length(detail) <= 4000),
  category text not null default 'other' check (category in ('scope','time','cost','quality','resources','supplier','customer','technical','safety','other')),
  priority text not null default 'medium' check (priority in ('low','medium','high','critical')),
  owner_emp uuid references public.employees(id) on delete set null,
  due_date date,
  risk_id uuid references public.project_risks(id) on delete set null,
  escalated boolean not null default false,
  status text not null default 'open' check (status in ('open','doing','resolved','closed')),
  resolution text check (resolution is null or length(resolution) <= 4000),
  raised_by uuid default auth.uid(), raised_name text, created_at timestamptz not null default now(),
  resolved_at timestamptz, closed_at timestamptz, closed_by uuid,
  unique (company_id, no)
);
create index if not exists project_issues_p on public.project_issues(project_id, status);
create index if not exists project_issues_owner on public.project_issues(owner_emp) where status in ('open','doing');
create index if not exists project_issues_risk_fk on public.project_issues(risk_id);
create index if not exists project_issues_company on public.project_issues(company_id);
alter table public.project_issues enable row level security;
revoke all on public.project_issues from anon, authenticated;
grant select on public.project_issues to authenticated;
drop policy if exists project_issues_r on public.project_issues;
-- the project's readers, and the employee the issue is given to
create policy project_issues_r on public.project_issues for select using (project_id in (select p.id from public.projects p) or owner_emp in (select public.my_emp_ids()));

create or replace function public.issue_save(p_project uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare pr public.projects; v uuid := nullif(p->>'id', '')::uuid; i public.project_issues; t text := btrim(coalesce(p->>'title', ''));
        ow uuid := nullif(p->>'owner_emp', '')::uuid; rk uuid := nullif(p->>'risk_id', '')::uuid;
begin
  select * into pr from public.projects where id = p_project;
  if not found or not (coalesce(public.proj_can(pr.company_id), false) or coalesce(public.proj_mgr(pr.id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if pr.closed_at is not null then raise exception 'المشروع مغلق'; end if;
  if length(t) < 3 or length(t) > 200 then raise exception 'عنوان القضية مطلوب'; end if;
  if ow is not null and not exists(select 1 from public.employees where id = ow and company_id = pr.company_id) then raise exception 'الموظف لا يخص المنشأة'; end if;
  if rk is not null and not exists(select 1 from public.project_risks where id = rk and project_id = pr.id) then raise exception 'المخاطرة لا تخص المشروع'; end if;
  if coalesce(p->>'category', 'other') not in ('scope','time','cost','quality','resources','supplier','customer','technical','safety','other')
     or coalesce(p->>'priority', 'medium') not in ('low','medium','high','critical') then raise exception 'قيمة غير معروفة'; end if;
  if v is null then
    insert into public.project_issues(company_id, project_id, no, title, raised_name) values (pr.company_id, pr.id, public.next_doc_no(pr.company_id, 'ISS'), t, public.ptw_who(pr.company_id)) returning id into v;
  else
    select * into i from public.project_issues where id = v and project_id = pr.id for update;
    if not found then raise exception 'القضية غير موجودة'; end if;
    if i.status = 'closed' then raise exception 'القضية مغلقة'; end if;
  end if;
  update public.project_issues set title = t, detail = nullif(btrim(coalesce(p->>'detail', '')), ''), category = coalesce(nullif(p->>'category', ''), 'other'),
    priority = coalesce(nullif(p->>'priority', ''), 'medium'), owner_emp = ow, due_date = nullif(p->>'due_date', '')::date, risk_id = rk, escalated = coalesce((p->>'escalated')::boolean, false)
   where id = v and project_id = pr.id;
  return v;
end $$;
-- the person responsible works it and resolves it; the project manager or the office closes or reopens it
create or replace function public.issue_step(p_id uuid, p_status text, p_note text default null) returns void language plpgsql security definer set search_path = public as $$
declare i public.project_issues; pr public.projects; mgr boolean; mine boolean;
begin
  select * into i from public.project_issues where id = p_id for update;
  if not found then raise exception 'القضية غير موجودة'; end if;
  select * into pr from public.projects where id = i.project_id;
  mgr := coalesce(public.proj_can(pr.company_id), false) or coalesce(public.proj_mgr(pr.id), false);
  mine := coalesce(i.owner_emp = public.my_employee(pr.company_id), false);
  if not (mgr or mine) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_status = 'doing' then
    if i.status <> 'open' then raise exception 'القضية ليست مفتوحة'; end if;
    update public.project_issues set status = 'doing' where id = i.id and project_id = i.project_id;
  elsif p_status = 'resolved' then
    if i.status not in ('open','doing') then raise exception 'القضية ليست مفتوحة'; end if;
    if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب الحل'; end if;
    update public.project_issues set status = 'resolved', resolution = left(btrim(p_note), 4000), resolved_at = now() where id = i.id and project_id = i.project_id;
  elsif p_status = 'closed' then
    if not mgr then raise exception 'يغلق القضية مدير المشروع أو مكتب المشاريع' using errcode = '42501'; end if;
    if i.status <> 'resolved' then raise exception 'تُغلق القضية بعد حلها'; end if;
    update public.project_issues set status = 'closed', closed_at = now(), closed_by = (select auth.uid()) where id = i.id and project_id = i.project_id;
  elsif p_status = 'open' then
    if not mgr then raise exception 'يعيد فتح القضية مدير المشروع أو مكتب المشاريع' using errcode = '42501'; end if;
    if i.status not in ('resolved','closed') then raise exception 'القضية مفتوحة'; end if;
    if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب السبب'; end if;
    update public.project_issues set status = 'open', resolved_at = null, closed_at = null, closed_by = null,
      resolution = coalesce(resolution, '') || E'\n— ' || left(btrim(p_note), 500) where id = i.id and project_id = i.project_id;
  else
    raise exception 'إجراء غير معروف';
  end if;
end $$;

-- ================= the project's figures at a moment (status reports and baselines) =================
create or replace function public.pmo_snap(p_project uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('progress', public.project_progress(p.id), 'contract', p.contract_value, 'cost_budget', p.cost_budget,
    'cost', round(coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.accounts a on a.company_id = l.company_id and a.code = l.account_code and a.type = 'exp'
                             where l.company_id = p.company_id and l.cost_center_id = p.cost_center_id), 0)
          + coalesce((select sum(t.hours * public.emp_hour_cost(t.employee_id, t.work_date)) from public.timesheets t where t.project_id = p.id and t.status = 'approved' and t.cost_entry is null), 0), 2),
    'invoiced', coalesce((select sum(i.subtotal) from public.sales_invoices i where i.company_id = p.company_id and i.cost_center_id = p.cost_center_id and i.status = 'posted'), 0),
    'start', p.start_date, 'due', p.due_date,
    'finish', greatest((select max(coalesce(t.due_date, t.start_date)) from public.project_tasks t where t.project_id = p.id), (select max(m.end_date) from public.project_milestones m where m.project_id = p.id), p.due_date),
    'open_issues', (select count(*) from public.project_issues i where i.project_id = p.id and i.status in ('open','doing')),
    'high_risks', (select count(*) from public.project_risks k where k.project_id = p.id and k.status = 'open' and k.probability * k.impact >= 12),
    'tasks', (select count(*) from public.project_tasks t where t.project_id = p.id), 'tasks_done', (select count(*) from public.project_tasks t where t.project_id = p.id and t.status = 'done'))
  from public.projects p where p.id = p_project
$$;

-- ================= periodic status report =================
create table if not exists public.project_status_reports (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  kind text not null default 'monthly' check (kind in ('weekly','monthly')),
  period_from date not null, period_to date not null,
  overall text check (overall in ('green','amber','red')), time_rag text check (time_rag in ('green','amber','red')),
  cost_rag text check (cost_rag in ('green','amber','red')), scope_rag text check (scope_rag in ('green','amber','red')),
  summary text check (summary is null or length(summary) <= 4000),
  done_text text check (done_text is null or length(done_text) <= 4000),          -- achieved this period
  next_text text check (next_text is null or length(next_text) <= 4000),          -- planned next period
  issues_text text check (issues_text is null or length(issues_text) <= 4000),
  decisions_text text check (decisions_text is null or length(decisions_text) <= 4000),   -- decisions needed from management
  snapshot jsonb,
  status text not null default 'draft' check (status in ('draft','submitted','approved','returned')),
  prepared_by uuid default auth.uid(), prepared_name text, submitted_at timestamptz,
  reviewed_by uuid, reviewed_name text, reviewed_at timestamptz, review_note text check (review_note is null or length(review_note) <= 1000),
  created_at timestamptz not null default now(),
  unique (project_id, kind, period_from),
  check (period_to >= period_from)
);
create index if not exists project_status_reports_c on public.project_status_reports(company_id, status);
create index if not exists project_status_reports_p on public.project_status_reports(project_id, period_from desc);
alter table public.project_status_reports enable row level security;
revoke all on public.project_status_reports from anon, authenticated;
grant select on public.project_status_reports to authenticated;
drop policy if exists project_status_reports_r on public.project_status_reports;
create policy project_status_reports_r on public.project_status_reports for select using (project_id in (select p.id from public.projects p));

create or replace function public.psr_save(p_project uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare pr public.projects; v uuid := nullif(p->>'id', '')::uuid; s public.project_status_reports; k text := coalesce(nullif(p->>'kind', ''), 'monthly');
        f date := nullif(p->>'period_from', '')::date; t date := nullif(p->>'period_to', '')::date; c text;
begin
  select * into pr from public.projects where id = p_project;
  if not found or not (coalesce(public.proj_can(pr.company_id), false) or coalesce(public.proj_mgr(pr.id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if pr.closed_at is not null then raise exception 'المشروع مغلق'; end if;
  if k not in ('weekly','monthly') then raise exception 'دورية تقرير الحالة: أسبوعي أو شهري'; end if;
  if f is null or t is null or t < f or t - f > 31 then raise exception 'حدد فترة التقرير (حتى 31 يوما)'; end if;
  foreach c in array array['overall','time_rag','cost_rag','scope_rag'] loop
    if coalesce(p->>c, '') not in ('', 'green', 'amber', 'red') then raise exception 'قيمة غير معروفة'; end if;
  end loop;
  if v is null then
    if exists(select 1 from public.project_status_reports where project_id = pr.id and kind = k and period_from = f) then raise exception 'يوجد تقرير لهذه الفترة'; end if;
    insert into public.project_status_reports(company_id, project_id, kind, period_from, period_to, prepared_name) values (pr.company_id, pr.id, k, f, t, public.ptw_who(pr.company_id)) returning id into v;
  else
    select * into s from public.project_status_reports where id = v and project_id = pr.id for update;
    if not found then raise exception 'التقرير غير موجود'; end if;
    if s.status not in ('draft','returned') then raise exception 'يُعدَّل التقرير وهو مسودة أو معاد فقط'; end if;
  end if;
  update public.project_status_reports set kind = k, period_from = f, period_to = t, overall = nullif(p->>'overall', ''), time_rag = nullif(p->>'time_rag', ''), cost_rag = nullif(p->>'cost_rag', ''),
    scope_rag = nullif(p->>'scope_rag', ''), summary = nullif(btrim(coalesce(p->>'summary', '')), ''), done_text = nullif(btrim(coalesce(p->>'done_text', '')), ''),
    next_text = nullif(btrim(coalesce(p->>'next_text', '')), ''), issues_text = nullif(btrim(coalesce(p->>'issues_text', '')), ''), decisions_text = nullif(btrim(coalesce(p->>'decisions_text', '')), '')
   where id = v and project_id = pr.id;
  return v;
end $$;
-- submitting freezes the figures of that day in the report
create or replace function public.psr_submit(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare s public.project_status_reports; pr public.projects;
begin
  select * into s from public.project_status_reports where id = p_id for update;
  if not found then raise exception 'التقرير غير موجود'; end if;
  select * into pr from public.projects where id = s.project_id;
  if not (coalesce(public.proj_can(pr.company_id), false) or coalesce(public.proj_mgr(pr.id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if s.status not in ('draft','returned') then raise exception 'قُدّم التقرير من قبل'; end if;
  if s.overall is null or s.summary is null then raise exception 'اختر اللون العام واكتب الملخص'; end if;
  update public.project_status_reports set status = 'submitted', submitted_at = now(), prepared_by = (select auth.uid()), prepared_name = public.ptw_who(pr.company_id), snapshot = public.pmo_snap(pr.id)
   where id = s.id and project_id = pr.id;
end $$;
create or replace function public.psr_review(p_id uuid, p_ok boolean, p_note text default null) returns void language plpgsql security definer set search_path = public as $$
declare s public.project_status_reports; pr public.projects;
begin
  select * into s from public.project_status_reports where id = p_id for update;
  if not found then raise exception 'التقرير غير موجود'; end if;
  select * into pr from public.projects where id = s.project_id;
  if not coalesce(public.proj_can(pr.company_id), false) then raise exception 'يعتمد التقرير مكتب المشاريع' using errcode = '42501'; end if;
  if s.status <> 'submitted' then raise exception 'التقرير ليس بانتظار المراجعة'; end if;
  if s.prepared_by = (select auth.uid()) and not coalesce(public.sole_owner_ok(pr.company_id, array['owner','admin']), false) then raise exception 'يعتمد التقرير شخص غير من أعدّه' using errcode = '42501'; end if;
  if not coalesce(p_ok, false) and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  update public.project_status_reports set status = case when coalesce(p_ok, false) then 'approved' else 'returned' end, reviewed_by = (select auth.uid()),
    reviewed_name = public.ptw_who(pr.company_id), reviewed_at = now(), review_note = nullif(left(btrim(coalesce(p_note, '')), 1000), '') where id = s.id and project_id = pr.id;
end $$;

-- ================= charter, stakeholders, communication plan =================
create table if not exists public.project_charters (
  project_id uuid primary key references public.projects(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  body jsonb not null default '{}',     -- the standard sections (purpose, objectives, scope_in, scope_out, deliverables, success, assumptions, constraints, risks, budget, milestones)
  sponsor_emp uuid references public.employees(id) on delete set null,
  version int not null default 1,
  status text not null default 'draft' check (status in ('draft','approved')),
  prepared_by uuid default auth.uid(), prepared_name text, updated_at timestamptz not null default now(),
  approved_by uuid, approved_name text, approved_at timestamptz,
  history jsonb not null default '[]'   -- earlier approved versions
);
create index if not exists project_charters_company on public.project_charters(company_id);
create index if not exists project_charters_sponsor_fk on public.project_charters(sponsor_emp);
create table if not exists public.project_stakeholders (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 150),
  org text check (org is null or length(org) <= 150),
  role_text text check (role_text is null or length(role_text) <= 150),
  employee_id uuid references public.employees(id) on delete set null,
  contact text check (contact is null or length(contact) <= 200),
  interest int not null default 3 check (interest between 1 and 5),
  influence int not null default 3 check (influence between 1 and 5),
  attitude text not null default 'neutral' check (attitude in ('supportive','neutral','resistant','unknown')),
  strategy text check (strategy is null or length(strategy) <= 1000),
  active boolean not null default true, created_at timestamptz not null default now()
);
create index if not exists project_stakeholders_p on public.project_stakeholders(project_id);
create index if not exists project_stakeholders_company on public.project_stakeholders(company_id);
create index if not exists project_stakeholders_emp_fk on public.project_stakeholders(employee_id);
create table if not exists public.project_comms (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  what text not null check (length(btrim(what)) between 2 and 200),
  audience text not null check (length(btrim(audience)) between 2 and 200),
  channel text not null default 'meeting' check (channel in ('meeting','email','report','portal','chat','letter','other')),
  frequency text not null default 'weekly' check (frequency in ('daily','weekly','biweekly','monthly','milestone','adhoc')),
  owner_emp uuid references public.employees(id) on delete set null,
  note text check (note is null or length(note) <= 500),
  active boolean not null default true, created_at timestamptz not null default now()
);
create index if not exists project_comms_p on public.project_comms(project_id);
create index if not exists project_comms_company on public.project_comms(company_id);
create index if not exists project_comms_owner_fk on public.project_comms(owner_emp);
alter table public.project_charters enable row level security;
alter table public.project_stakeholders enable row level security;
alter table public.project_comms enable row level security;
revoke all on public.project_charters, public.project_stakeholders, public.project_comms from anon, authenticated;
grant select on public.project_charters, public.project_stakeholders, public.project_comms to authenticated;
drop policy if exists project_charters_r on public.project_charters;
create policy project_charters_r on public.project_charters for select using (project_id in (select p.id from public.projects p));
drop policy if exists project_stakeholders_r on public.project_stakeholders;
create policy project_stakeholders_r on public.project_stakeholders for select using (project_id in (select p.id from public.projects p));
drop policy if exists project_comms_r on public.project_comms;
create policy project_comms_r on public.project_comms for select using (project_id in (select p.id from public.projects p));

create or replace function public.charter_save(p_project uuid, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare pr public.projects; c public.project_charters; b jsonb := '{}'; k text; sp uuid := nullif(p->>'sponsor_emp', '')::uuid;
begin
  select * into pr from public.projects where id = p_project;
  if not found or not (coalesce(public.proj_can(pr.company_id), false) or coalesce(public.proj_mgr(pr.id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if pr.closed_at is not null then raise exception 'المشروع مغلق'; end if;
  if sp is not null and not exists(select 1 from public.employees where id = sp and company_id = pr.company_id) then raise exception 'الموظف لا يخص المنشأة'; end if;
  foreach k in array array['purpose','objectives','scope_in','scope_out','deliverables','success','assumptions','constraints','risks','budget','milestones'] loop
    if length(coalesce(p->'body'->>k, '')) > 4000 then raise exception 'النص طويل (4000 حرف لكل قسم)'; end if;
    if nullif(btrim(coalesce(p->'body'->>k, '')), '') is not null then b := b || jsonb_build_object(k, btrim(p->'body'->>k)); end if;
  end loop;
  if nullif(b->>'purpose', '') is null then raise exception 'اكتب الغرض من المشروع'; end if;
  select * into c from public.project_charters where project_id = pr.id for update;
  if not found then
    insert into public.project_charters(project_id, company_id, body, sponsor_emp, prepared_by, prepared_name) values (pr.id, pr.company_id, b, sp, (select auth.uid()), public.ptw_who(pr.company_id));
  elsif c.status = 'approved' then
    -- a change to an approved charter is a new version, approved again
    update public.project_charters set history = (history || jsonb_build_object('version', c.version, 'body', c.body, 'approved_by', c.approved_name, 'approved_at', c.approved_at)),
      body = b, sponsor_emp = sp, version = c.version + 1, status = 'draft', prepared_by = (select auth.uid()), prepared_name = public.ptw_who(pr.company_id), updated_at = now(),
      approved_by = null, approved_name = null, approved_at = null where project_id = pr.id;
  else
    update public.project_charters set body = b, sponsor_emp = sp, prepared_by = (select auth.uid()), prepared_name = public.ptw_who(pr.company_id), updated_at = now() where project_id = pr.id;
  end if;
end $$;
-- the sponsor named in the charter or the project office approves it; never the one who last wrote it
create or replace function public.charter_approve(p_project uuid) returns void language plpgsql security definer set search_path = public as $$
declare pr public.projects; c public.project_charters;
begin
  select * into pr from public.projects where id = p_project;
  select * into c from public.project_charters where project_id = p_project for update;
  if pr.id is null or c.project_id is null then raise exception 'لا يوجد ميثاق'; end if;
  if not (coalesce(public.proj_can(pr.company_id), false) or coalesce(c.sponsor_emp = public.my_employee(pr.company_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if c.status = 'approved' then raise exception 'الميثاق معتمد'; end if;
  if c.prepared_by = (select auth.uid()) and not coalesce(public.sole_owner_ok(pr.company_id, array['owner','admin']), false) then raise exception 'يعتمد الميثاق شخص غير من كتبه' using errcode = '42501'; end if;
  update public.project_charters set status = 'approved', approved_by = (select auth.uid()), approved_name = public.ptw_who(pr.company_id), approved_at = now() where project_id = pr.id;
end $$;
-- the sponsor reads the charter he approves
drop policy if exists project_charters_sponsor on public.project_charters;
create policy project_charters_sponsor on public.project_charters for select using (sponsor_emp in (select public.my_emp_ids()));

create or replace function public.stakeholder_save(p_project uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare pr public.projects; v uuid := nullif(p->>'id', '')::uuid; e uuid := nullif(p->>'employee_id', '')::uuid; nm text := btrim(coalesce(p->>'name', ''));
begin
  select * into pr from public.projects where id = p_project;
  if not found or not (coalesce(public.proj_can(pr.company_id), false) or coalesce(public.proj_mgr(pr.id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if pr.closed_at is not null then raise exception 'المشروع مغلق'; end if;
  if e is not null and not exists(select 1 from public.employees where id = e and company_id = pr.company_id) then raise exception 'الموظف لا يخص المنشأة'; end if;
  if nm = '' and e is not null then select full_name into nm from public.employees where id = e; end if;
  if length(nm) < 2 or length(nm) > 150 then raise exception 'الاسم مطلوب'; end if;
  if coalesce((p->>'interest')::int, 3) not between 1 and 5 or coalesce((p->>'influence')::int, 3) not between 1 and 5 then raise exception 'الاهتمام والتأثير من 1 إلى 5'; end if;
  if coalesce(p->>'attitude', 'neutral') not in ('supportive','neutral','resistant','unknown') then raise exception 'قيمة غير معروفة'; end if;
  if v is null then
    insert into public.project_stakeholders(company_id, project_id, name) values (pr.company_id, pr.id, nm) returning id into v;
  elsif not exists(select 1 from public.project_stakeholders where id = v and project_id = pr.id) then raise exception 'السجل غير موجود';
  end if;
  update public.project_stakeholders set name = nm, org = nullif(btrim(coalesce(p->>'org', '')), ''), role_text = nullif(btrim(coalesce(p->>'role_text', '')), ''), employee_id = e,
    contact = nullif(btrim(coalesce(p->>'contact', '')), ''), interest = coalesce((p->>'interest')::int, 3), influence = coalesce((p->>'influence')::int, 3),
    attitude = coalesce(nullif(p->>'attitude', ''), 'neutral'), strategy = nullif(btrim(coalesce(p->>'strategy', '')), ''), active = true
   where id = v and project_id = pr.id;
  return v;
end $$;
create or replace function public.comm_plan_save(p_project uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare pr public.projects; v uuid := nullif(p->>'id', '')::uuid; ow uuid := nullif(p->>'owner_emp', '')::uuid;
begin
  select * into pr from public.projects where id = p_project;
  if not found or not (coalesce(public.proj_can(pr.company_id), false) or coalesce(public.proj_mgr(pr.id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if pr.closed_at is not null then raise exception 'المشروع مغلق'; end if;
  if ow is not null and not exists(select 1 from public.employees where id = ow and company_id = pr.company_id) then raise exception 'الموظف لا يخص المنشأة'; end if;
  if length(btrim(coalesce(p->>'what', ''))) < 2 or length(btrim(coalesce(p->>'audience', ''))) < 2 then raise exception 'اكتب ما يُبلَّغ ولمن'; end if;
  if coalesce(p->>'channel', 'meeting') not in ('meeting','email','report','portal','chat','letter','other')
     or coalesce(p->>'frequency', 'weekly') not in ('daily','weekly','biweekly','monthly','milestone','adhoc') then raise exception 'قيمة غير معروفة'; end if;
  if v is null then
    insert into public.project_comms(company_id, project_id, what, audience) values (pr.company_id, pr.id, btrim(p->>'what'), btrim(p->>'audience')) returning id into v;
  elsif not exists(select 1 from public.project_comms where id = v and project_id = pr.id) then raise exception 'السجل غير موجود';
  end if;
  update public.project_comms set what = left(btrim(p->>'what'), 200), audience = left(btrim(p->>'audience'), 200), channel = coalesce(nullif(p->>'channel', ''), 'meeting'),
    frequency = coalesce(nullif(p->>'frequency', ''), 'weekly'), owner_emp = ow, note = nullif(left(btrim(coalesce(p->>'note', '')), 500), ''), active = true
   where id = v and project_id = pr.id;
  return v;
end $$;
-- a row leaves the register (kept, marked inactive)
create or replace function public.pmo_reg_off(p_kind text, p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare pj uuid; pr public.projects;
begin
  if p_kind = 'stakeholder' then select project_id into pj from public.project_stakeholders where id = p_id;
  elsif p_kind = 'comm' then select project_id into pj from public.project_comms where id = p_id;
  else raise exception 'إجراء غير معروف'; end if;
  select * into pr from public.projects where id = pj;
  if pr.id is null or not (coalesce(public.proj_can(pr.company_id), false) or coalesce(public.proj_mgr(pr.id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_kind = 'stakeholder' then update public.project_stakeholders set active = false where id = p_id and project_id = pr.id;
  else update public.project_comms set active = false where id = p_id and project_id = pr.id; end if;
end $$;

-- ================= baselines =================
create table if not exists public.project_baselines (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  no int not null,
  name text not null check (length(btrim(name)) between 2 and 120),
  reason text check (reason is null or length(reason) <= 1000),
  snapshot jsonb not null,
  status text not null default 'proposed' check (status in ('proposed','approved','rejected')),
  set_by uuid default auth.uid(), set_name text, set_at timestamptz not null default now(),
  decided_by uuid, decided_name text, decided_at timestamptz, note text check (note is null or length(note) <= 1000),
  unique (project_id, no)
);
create index if not exists project_baselines_c on public.project_baselines(company_id, status);
create index if not exists project_baselines_p on public.project_baselines(project_id, no);
alter table public.project_baselines enable row level security;
revoke all on public.project_baselines from anon, authenticated;
grant select on public.project_baselines to authenticated;
drop policy if exists project_baselines_r on public.project_baselines;
create policy project_baselines_r on public.project_baselines for select using (project_id in (select p.id from public.projects p));

create or replace function public.baseline_save(p_project uuid, p_name text, p_reason text default null) returns uuid language plpgsql security definer set search_path = public as $$
declare pr public.projects; v uuid; sn jsonb;
begin
  select * into pr from public.projects where id = p_project for update;
  if not found or not (coalesce(public.proj_can(pr.company_id), false) or coalesce(public.proj_mgr(pr.id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if pr.closed_at is not null then raise exception 'المشروع مغلق'; end if;
  if length(btrim(coalesce(p_name, ''))) < 2 then raise exception 'اسم خط الأساس مطلوب'; end if;
  if exists(select 1 from public.project_baselines where project_id = pr.id and status = 'proposed') then raise exception 'يوجد خط أساس بانتظار الاعتماد'; end if;
  if not exists(select 1 from public.project_tasks where project_id = pr.id) and not exists(select 1 from public.project_milestones where project_id = pr.id) then raise exception 'لا توجد خطة لحفظها'; end if;
  if exists(select 1 from public.project_baselines where project_id = pr.id and status = 'approved') and length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب تغيير خط الأساس'; end if;
  sn := jsonb_build_object('start', pr.start_date, 'due', pr.due_date, 'contract', pr.contract_value, 'cost_budget', pr.cost_budget,
    'finish', public.pmo_snap(pr.id)->'finish',
    'milestones', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'name', m.name, 'start', m.start_date, 'end', m.end_date, 'weight', m.weight) order by m.sort, m.start_date, m.created_at)
                  from public.project_milestones m where m.project_id = pr.id), '[]'),
    'tasks', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'title', t.title, 'ms', t.milestone_id, 'start', t.start_date, 'finish', coalesce(t.due_date, t.start_date), 'days', t.duration_days) order by t.start_date nulls last, t.created_at)
                  from public.project_tasks t where t.project_id = pr.id), '[]'),
    'budget_lines', coalesce((select jsonb_agg(jsonb_build_object('type', l.cost_type, 'name', l.name, 'amount', l.amount) order by l.sort) from public.project_budget_lines l where l.project_id = pr.id), '[]'));
  insert into public.project_baselines(company_id, project_id, no, name, reason, snapshot, set_name)
  values (pr.company_id, pr.id, coalesce((select max(no) from public.project_baselines where project_id = pr.id), 0) + 1, btrim(p_name), nullif(left(btrim(coalesce(p_reason, '')), 1000), ''), sn, public.ptw_who(pr.company_id))
  returning id into v;
  return v;
end $$;
create or replace function public.baseline_decide(p_id uuid, p_ok boolean, p_note text default null) returns void language plpgsql security definer set search_path = public as $$
declare b public.project_baselines; pr public.projects;
begin
  select * into b from public.project_baselines where id = p_id for update;
  if not found then raise exception 'خط الأساس غير موجود'; end if;
  select * into pr from public.projects where id = b.project_id;
  if not coalesce(public.proj_can(pr.company_id), false) then raise exception 'يعتمد خط الأساس مكتب المشاريع' using errcode = '42501'; end if;
  if b.status <> 'proposed' then raise exception 'خط الأساس ليس بانتظار الاعتماد'; end if;
  if b.set_by = (select auth.uid()) and not coalesce(public.sole_owner_ok(pr.company_id, array['owner','admin']), false) then raise exception 'يعتمد خط الأساس شخص غير من حفظه' using errcode = '42501'; end if;
  if not coalesce(p_ok, false) and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  update public.project_baselines set status = case when coalesce(p_ok, false) then 'approved' else 'rejected' end, decided_by = (select auth.uid()), decided_name = public.ptw_who(pr.company_id),
    decided_at = now(), note = nullif(left(btrim(coalesce(p_note, '')), 1000), '') where id = b.id and project_id = pr.id;
end $$;
-- the current plan against a baseline (the latest approved when none is given): days late (+) or early (−) for each task and milestone
create or replace function public.baseline_compare(p_project uuid, p_baseline uuid default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare pr public.projects; b public.project_baselines; cur jsonb;
begin
  select * into pr from public.projects where id = p_project;
  if not found or not (coalesce(public.proj_can(pr.company_id), false) or coalesce(public.proj_mgr(pr.id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into b from public.project_baselines where project_id = pr.id and (case when p_baseline is null then status = 'approved' else id = p_baseline end) order by no desc limit 1;
  if not found then return null; end if;
  cur := public.pmo_snap(pr.id);
  return jsonb_build_object('baseline', jsonb_build_object('id', b.id, 'no', b.no, 'name', b.name, 'status', b.status, 'set_at', b.set_at, 'decided_name', b.decided_name),
    'project', jsonb_build_object('base_start', b.snapshot->'start', 'start', pr.start_date, 'base_finish', b.snapshot->'finish', 'finish', cur->'finish',
       'finish_var', (cur->>'finish')::date - (b.snapshot->>'finish')::date, 'base_budget', b.snapshot->'cost_budget', 'budget', pr.cost_budget,
       'base_contract', b.snapshot->'contract', 'contract', pr.contract_value, 'cost', cur->'cost', 'progress', cur->'progress'),
    'tasks', coalesce((select jsonb_agg(x order by x->>'base_finish' nulls last, x->>'title') from (
        select jsonb_build_object('id', coalesce(t.id::text, s->>'id'), 'title', coalesce(t.title, s->>'title'), 'base_start', s->>'start', 'base_finish', s->>'finish',
          'start', t.start_date, 'finish', coalesce(t.due_date, t.start_date), 'status', t.status,
          'var_start', t.start_date - (s->>'start')::date, 'var_finish', coalesce(t.due_date, t.start_date) - (s->>'finish')::date,
          'change', case when s is null then 'added' when t.id is null then 'removed' else 'same' end) x
          from (select * from jsonb_array_elements(b.snapshot->'tasks')) bs(s) full join (select * from public.project_tasks where project_id = pr.id) t on t.id::text = bs.s->>'id') z), '[]'),
    'milestones', coalesce((select jsonb_agg(x order by x->>'base_finish' nulls last) from (
        select jsonb_build_object('id', coalesce(m.id::text, s->>'id'), 'name', coalesce(m.name, s->>'name'), 'base_start', s->>'start', 'base_finish', s->>'end', 'start', m.start_date, 'finish', m.end_date,
          'var_finish', m.end_date - (s->>'end')::date, 'change', case when s is null then 'added' when m.id is null then 'removed' else 'same' end) x
          from (select * from jsonb_array_elements(b.snapshot->'milestones')) bs(s) full join (select * from public.project_milestones where project_id = pr.id) m on m.id::text = bs.s->>'id') z), '[]'));
end $$;

-- ================= a plan from MS Project (XML) or Primavera (XER), parsed in the browser =================
-- p = {milestones: [{key, name, start, end}], tasks: [{key, title, start, finish, days, ms (milestone key), deps: [{key, t, lag}]}]}; only on a project without a plan
create or replace function public.project_schedule_import(p_project uuid, p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare pr public.projects; x jsonb; d jsonb; ms jsonb := '{}'; tk jsonb := '{}'; nid uuid; i int := 0; deps uuid[]; links jsonb; nt int := 0; nm int := 0; nd int := 0;
begin
  select * into pr from public.projects where id = p_project for update;
  if not found or not (coalesce(public.proj_can(pr.company_id), false) or coalesce(public.proj_mgr(pr.id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if pr.closed_at is not null then raise exception 'المشروع مغلق'; end if;
  if exists(select 1 from public.project_tasks where project_id = pr.id) or exists(select 1 from public.project_milestones where project_id = pr.id) then
    raise exception 'المشروع فيه خطة — الاستيراد لمشروع بلا مهام ولا مراحل'; end if;
  if jsonb_typeof(p->'tasks') <> 'array' or jsonb_array_length(p->'tasks') = 0 then raise exception 'لا توجد مهام في الملف'; end if;
  if jsonb_array_length(p->'tasks') > 3000 or jsonb_array_length(coalesce(p->'milestones', '[]')) > 300 then raise exception 'الملف كبير: حتى 3000 مهمة و300 مرحلة'; end if;
  for x in select * from jsonb_array_elements(coalesce(p->'milestones', '[]')) loop
    insert into public.project_milestones(company_id, project_id, name, start_date, end_date, sort)
    values (pr.company_id, pr.id, left(coalesce(nullif(btrim(x->>'name'), ''), 'مرحلة'), 150), nullif(x->>'start', '')::date,
            greatest(nullif(x->>'end', '')::date, nullif(x->>'start', '')::date), i) returning id into nid;
    ms := ms || jsonb_build_object(x->>'key', nid); i := i + 1; nm := nm + 1;
  end loop;
  for x in select * from jsonb_array_elements(p->'tasks') loop
    insert into public.project_tasks(company_id, project_id, title, start_date, due_date, duration_days, milestone_id)
    values (pr.company_id, pr.id, left(coalesce(nullif(btrim(x->>'title'), ''), 'مهمة'), 200), nullif(x->>'start', '')::date, greatest(nullif(x->>'finish', '')::date, nullif(x->>'start', '')::date),
            least(greatest(coalesce(nullif(x->>'days', '')::int, 0), 0), 3650), nullif(ms->>(x->>'ms'), '')::uuid) returning id into nid;
    tk := tk || jsonb_build_object(x->>'key', nid); nt := nt + 1;
  end loop;
  -- dependencies once every task exists (a link may point to a later row of the file); an unknown key is skipped
  for x in select * from jsonb_array_elements(p->'tasks') loop
    deps := '{}'; links := '{}';
    for d in select * from jsonb_array_elements(coalesce(x->'deps', '[]')) loop
      nid := nullif(tk->>(d->>'key'), '')::uuid;
      if nid is null or nid = (tk->>(x->>'key'))::uuid or nid = any(deps) then continue; end if;
      deps := deps || nid; nd := nd + 1;
      if coalesce(d->>'t', 'FS') <> 'FS' or coalesce(nullif(d->>'lag', '')::int, 0) <> 0 then
        links := links || jsonb_build_object(nid::text, jsonb_build_object('t', case when d->>'t' in ('FS','SS','FF','SF') then d->>'t' else 'FS' end, 'lag', least(greatest(coalesce(nullif(d->>'lag', '')::int, 0), -999), 999)));
      end if;
    end loop;
    if cardinality(deps) > 0 then update public.project_tasks set depends_on = deps, dep_links = links where id = (tk->>(x->>'key'))::uuid and project_id = pr.id; end if;
  end loop;
  return jsonb_build_object('tasks', nt, 'milestones', nm, 'links', nd);
end $$;

-- ================= guards, change log, grants =================
do $$
declare t text;
begin
  foreach t in array array['proj_programs','proj_criteria','project_requests','project_issues','project_status_reports','project_charters','project_stakeholders','project_comms','project_baselines'] loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
    execute format('drop trigger if exists %I on public.%I', 'audit_' || t, t);
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t);
  end loop;
end $$;
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('pmo_settings_set','program_save','project_program_set','pmo_criteria_set',
      'prq_save','prq_submit','prq_score','prq_decide','prq_convert','prq_rank','ms_gate_set','ms_gate_tick','ms_gate_request','ms_gate_decide','issue_save','issue_step',
      'psr_save','psr_submit','psr_review','charter_save','charter_approve','stakeholder_save','comm_plan_save','pmo_reg_off','baseline_save','baseline_decide','baseline_compare','project_schedule_import') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('prq_score_of','projects_prq_guard','ms_gate_block','ms_gate_guard','task_gate_guard','pmo_snap') loop
    execute format('revoke all on function %s from public, anon, authenticated', f); end loop;
end $$;
notify pgrst, 'reload schema';
