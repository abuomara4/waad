-- 0385: the department's work (owner's request, 27 December 2026: «خانة لكل موظف يرفعها لمدير القسم يطلع عليها … و مدير القسم يقدر يحط … مهام او
-- اهداف وكل واحد يكتب وش حقق والموظف يشوف نسبة انجازة و مدير القسم يشوف والمالك يطلع»; the number of tasks has no limit: «مو بس خمس مهام»).
--   work_logs         what a person did on a day or in a week, his manager's mark and remark, his one answer
--   work_files        the files of a log (private files, 0198)
--   work_tasks        tasks or goals: of a department, or of the people somebody picks among his own
--   work_task_people  what each one achieved: his own percentage, and the manager's beside it (both kept)
--   work_asks         a department whose head (or the owner) asks for a log every working day; without it nobody is reminded
-- Who reads: the person himself, his managers (my_tree_ids), owner and admin, HR within its branches. Never a colleague, never the platform, never
-- a delegate who only looks into the company (0384). Nothing here feeds pay, penalties or reviews.
-- The OKR module (0118) stays as it is: open to everybody in the company, about results of a quarter or a year.

create table if not exists public.work_tasks (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  scope text not null check (scope in ('dept','people')),
  department_id uuid references public.departments(id) on delete cascade,
  title text not null check (length(btrim(title)) between 3 and 200),
  done_means text check (length(done_means) <= 1000),
  important boolean not null default false,   -- shown first; the average counts every task the same
  period text not null check (period in ('day','week','month','quarter','date')),
  from_day date not null, due_on date not null,
  target numeric check (target > 0), unit text check (length(unit) <= 30),
  status text not null default 'open' check (status in ('open','done','cancelled')),
  created_by uuid, by_name text, created_at timestamptz not null default now(), ended_at timestamptz,
  check ((scope = 'dept') = (department_id is not null)), check (due_on >= from_day));
create index if not exists work_tasks_co on public.work_tasks(company_id, due_on);
create index if not exists work_tasks_dept on public.work_tasks(department_id) where status = 'open';

create table if not exists public.work_task_people (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  task_id uuid not null references public.work_tasks(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  note text check (length(note) <= 2000), val numeric check (val >= 0), pct int check (pct between 0 and 100), self_at timestamptz,
  pct_ok int check (pct_ok between 0 and 100), pct_seen int, ok_reason text check (length(ok_reason) <= 500), ok_by uuid, ok_name text, ok_at timestamptz,
  seen_at timestamptz, created_at timestamptz not null default now(),
  unique (task_id, employee_id));
create index if not exists work_task_people_emp on public.work_task_people(employee_id);
create index if not exists work_task_people_co on public.work_task_people(company_id);

create table if not exists public.work_logs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  kind text not null default 'day' check (kind in ('day','week')),
  day date not null,   -- of a week: its Sunday
  body text not null check (length(btrim(body)) between 2 and 4000),
  task_id uuid references public.work_tasks(id) on delete set null,
  mark text check (mark in ('great','done','improve','redo')), remark text check (length(remark) <= 1000), marked_by uuid, marked_name text, marked_at timestamptz,
  seen_at timestamptz, reply text check (length(reply) <= 1000), reply_at timestamptz, reply_seen_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  check ((mark is null) = (marked_at is null)));
create index if not exists work_logs_emp on public.work_logs(employee_id, day desc);
create index if not exists work_logs_co on public.work_logs(company_id, day);
create index if not exists work_logs_wait on public.work_logs(company_id, employee_id) where marked_at is null;
create index if not exists work_logs_task on public.work_logs(task_id) where task_id is not null;

create table if not exists public.work_files (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  log_id uuid not null references public.work_logs(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  file_name text not null check (length(file_name) between 1 and 200), mime text, size bigint not null default 0, data text, path text,
  created_at timestamptz not null default now());
create index if not exists work_files_log on public.work_files(log_id);
create index if not exists work_files_emp on public.work_files(employee_id);
create index if not exists work_files_co on public.work_files(company_id);
create unique index if not exists work_files_path on public.work_files(path) where path is not null;
create index if not exists work_files_to_move on public.work_files(id) where data is not null;

create table if not exists public.work_asks (
  department_id uuid primary key references public.departments(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  since date not null, set_by uuid, set_at timestamptz not null default now());
create index if not exists work_asks_co on public.work_asks(company_id);

/* ================= who reads: sets only ================= */
do $$
declare t text; who text := 'employee_id in (select public.my_emp_ids()) or employee_id in (select public.my_tree_ids()) or company_id in (select public.role_cos(array[''owner'',''admin'',''hr'']))';
  open_ text := '(select public.aal_ok()) and company_id not in (select public.shut_cos())';
  br text := 'company_id in (select public.unscoped_cos()) or employee_id in (select public.scoped_people()) or employee_id in (select public.my_emp_ids())';
begin
  foreach t in array array['work_logs','work_files','work_task_people','work_tasks','work_asks'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('drop policy if exists %I on public.%I', t || '_r', t);
    -- a task is read by whoever reads one of its people (that table's own rules answer), and by whoever set it
    if t <> 'work_asks' then   -- read through its functions only
      execute format('create policy %I on public.%I for select to authenticated using (%s)', t || '_r', t, case t
        when 'work_tasks' then 'id in (select p.task_id from public.work_task_people p) or (created_by = (select auth.uid()) and company_id in (select public.my_cos()))' else who end);
      execute format('grant select on public.%I to authenticated', t); end if;
    if t in ('work_logs','work_files','work_task_people') then
      execute format('drop policy if exists branch_scope on public.%I', t);
      execute format('create policy branch_scope on public.%I as restrictive for all to authenticated using (%s) with check (%s)', t, br, br); end if;
    execute format('drop policy if exists module_lock on public.%I', t);
    execute format('create policy module_lock on public.%I as restrictive for all to authenticated using (company_id in (select public.module_cos(''hr''))) with check (company_id in (select public.module_cos(''hr'')))', t);
    execute format('drop policy if exists person_open on public.%I', t);
    execute format('create policy person_open on public.%I as restrictive for all to authenticated using (%s) with check (%s)', t, open_, open_);
    execute format('drop policy if exists view_closed on public.%I', t);
    execute format('create policy view_closed on public.%I as restrictive for all using (company_id not in (select public.view_cos()))', t);
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
  end loop;
end $$;
drop trigger if exists audit_work_tasks on public.work_tasks;
create trigger audit_work_tasks after insert or update or delete on public.work_tasks for each row execute function public.audit_trigger();

/* ================= the files: the person adds and removes them until his manager has marked the log ================= */
create or replace function public.work_file_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare l public.work_logs;
begin
  select * into l from public.work_logs where id = new.log_id and company_id = new.company_id for update;
  if l.id is null or not coalesce(l.employee_id = public.my_employee(l.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if l.marked_at is not null then raise exception 'اطلع مديرك على هذا السجل ووضع تقييمه، فأضف سجلا جديدا'; end if;
  if (select count(*) from public.work_files f where f.log_id = l.id) >= 5 then raise exception 'خمسة ملفات لكل سجل كحد أعلى'; end if;
  new.employee_id := l.employee_id; new.created_at := now();
  return new;
end $$;
drop trigger if exists a1_work_file_guard on public.work_files;
create trigger a1_work_file_guard before insert on public.work_files for each row execute function public.work_file_guard();
drop policy if exists work_files_i on public.work_files;
create policy work_files_i on public.work_files for insert to authenticated with check (employee_id in (select public.my_emp_ids()));
drop policy if exists work_files_d on public.work_files;
create policy work_files_d on public.work_files for delete to authenticated using (employee_id in (select public.my_emp_ids()) and log_id in (select l.id from public.work_logs l where l.marked_at is null and l.employee_id in (select public.my_emp_ids())));
grant insert, delete on public.work_files to authenticated;
do $$
declare a text[] := public.file_tables(); d text;
begin
  if not 'work_files' = any(a) then
    execute format('create or replace function public.file_tables() returns text[] language sql immutable as %L', 'select ' || quote_literal((a || 'work_files'::text)::text) || '::text[]'); end if;
  d := pg_get_functiondef('public.company_files_bytes(uuid)'::regprocedure);
  if position('public.work_files' in d) = 0 then
    if position('union all select company_id, size from public.pr_files' in d) = 0 then raise exception '0385: company_files_bytes changed'; end if;
    execute replace(d, 'union all select company_id, size from public.pr_files', 'union all select company_id, size from public.pr_files union all select company_id, size from public.work_files'); end if;
end $$;
drop trigger if exists aa_file_size on public.work_files; create trigger aa_file_size before insert or update of data, size, path on public.work_files for each row execute function public.file_size_guard();
drop trigger if exists ab_file_type on public.work_files; create trigger ab_file_type before insert or update of file_name, mime, data on public.work_files for each row execute function public.file_type_guard('file_name', 'mime', 'data');
drop trigger if exists files_quota on public.work_files; create trigger files_quota before insert or update of data on public.work_files for each row execute function public.files_quota_guard();
drop trigger if exists zz_file_path_guard on public.work_files; create trigger zz_file_path_guard before insert or update of path on public.work_files for each row execute function public.file_path_guard();
drop trigger if exists file_trash on public.work_files; create trigger file_trash after delete on public.work_files for each row when (old.path is not null) execute function public.file_trash_add();

/* ================= helpers ================= */
-- a member with the staff module, not somebody who only looks into the company; answers his employee file (null for an owner without one)
create or replace function public.work_need(p_company uuid) returns uuid language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.is_member(p_company), false) or coalesce(public.view_on(p_company), true) or not coalesce(public.module_on(p_company, 'hr'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return public.my_employee(p_company);
end $$;
create or replace function public.work_name(p_company uuid) returns text language sql stable security definer set search_path = public as $$
  select coalesce((select e.full_name from public.employees e where e.id = public.my_employee(p_company)), case when public.has_role(p_company, array['owner']) then 'المالك' else 'الإدارة' end) $$;
-- whose work the caller reads («can»: and marks; «mine»: he is the first who reads it): his own people, everybody for owner and admin; HR reads without
-- marking. The first reader: the direct manager; without one at work, the head of the department; without either, the owner
create or replace function public.work_people(p_company uuid) returns table(emp uuid, dept uuid, can boolean, mine boolean) language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); top boolean; own boolean; hr boolean; free boolean; t date := public.riyadh_today();
begin
  if not coalesce(public.is_member(p_company), false) or coalesce(public.view_on(p_company), true) then return; end if;
  top := coalesce(public.has_role(p_company, array['owner','admin']), false); own := coalesce(public.has_role(p_company, array['owner']), false);
  hr := coalesce(public.has_role(p_company, array['hr']), false); free := public.branch_scope(p_company) is null;
  if not (top or hr) and me is null then return; end if;
  return query
    with tree as materialized (select x id from public.my_tree_ids() x where me is not null), sc as materialized (select x id from public.scoped_people() x where not free)
    select e.id, e.department_id, top or tr.id is not null, coalesce(coalesce(m.id, h.id) = me, false) or (own and m.id is null and h.id is null)
      from public.employees e left join tree tr on tr.id = e.id
      left join public.employees m on m.id = e.manager_id and m.id <> e.id and public.at_work(m.hire_date, m.end_date, t)
      left join public.departments d on d.id = e.department_id left join public.employees h on h.id = d.head_id and h.id <> e.id and public.at_work(h.hire_date, h.end_date, t)
     where e.company_id = p_company and public.at_work(e.hire_date, e.end_date, t) and e.id is distinct from me
       and (top or hr or tr.id is not null) and (free or e.id in (select s.id from sc s));
end $$;
-- one rule for every percentage: the figure the manager confirmed, before that the one the person wrote, before that zero;
-- a person = the average of his tasks in the period (open or finished, never cancelled), a department = the average of its people
create or replace function public.work_figs(p_company uuid, p_from date, p_to date) returns table(emp uuid, n int, waiting int, pct numeric) language sql stable security definer set search_path = public as $$
  select p.employee_id, count(*)::int, count(*) filter (where p.self_at > coalesce(p.ok_at, '-infinity'))::int, avg(coalesce(p.pct_ok, p.pct, 0))
    from public.work_tasks t join public.work_task_people p on p.task_id = t.id
   where t.company_id = p_company and t.status <> 'cancelled' and t.from_day <= p_to and t.due_on >= p_from group by p.employee_id $$;
-- who wrote about a day: that day, or the week it falls in
create or replace function public.work_sent(p_company uuid, p_day date) returns setof uuid language sql stable security definer set search_path = public as $$
  select distinct l.employee_id from public.work_logs l where l.company_id = p_company and ((l.kind = 'day' and l.day = p_day) or (l.kind = 'week' and l.day = public.riyadh_week_start(p_day))) $$;
-- who is asked for a log on a day: his department asks, he has an account, it is a working day and he is not on leave; not the head who asks
create or replace function public.work_asked(p_company uuid, p_day date) returns setof uuid language sql stable security definer set search_path = public as $$
  select e.id from public.work_asks a join public.departments d on d.id = a.department_id join public.employees e on e.department_id = d.id and e.company_id = a.company_id
   where a.company_id = p_company and a.since <= p_day and (select public.report_workday(p_company, p_day)) and e.id is distinct from d.head_id and public.at_work(e.hire_date, e.end_date, p_day)
     and exists(select 1 from public.members m where m.company_id = p_company and m.employee_id = e.id)
     and not exists(select 1 from public.requests q where q.company_id = p_company and q.employee_id = e.id and q.kind = 'leave' and q.status = 'approved' and p_day between q.from_date and q.to_date) $$;
create or replace function public.work_files_of(p_log uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'name', f.file_name, 'size', f.size) order by f.created_at), '[]') from public.work_files f where f.log_id = p_log $$;
-- a word typed in a search box, as a pattern: its own % and _ are letters
create or replace function public.work_like(p jsonb) returns text language sql immutable set search_path = public as $$
  select '%' || replace(replace(replace(nullif(left(btrim(coalesce(p->>'q', '')), 80), ''), '\', '\\'), '%', '\%'), '_', '\_') || '%' $$;

/* ================= the employee ================= */
create or replace function public.work_log_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare me uuid := public.work_need(p_company); l public.work_logs; t date := public.riyadh_today(); k text := coalesce(p->>'kind', 'day'); d date := coalesce(nullif(p->>'day', '')::date, t);
  tk uuid := nullif(p->>'task', '')::uuid; b text := btrim(coalesce(p->>'body', '')); i uuid := nullif(p->>'id', '')::uuid;
begin
  if me is null then raise exception 'سجل العمل لمن له ملف موظف' using errcode = '42501'; end if;
  if length(b) < 2 then raise exception 'اكتب ما أنجزته'; end if;
  if length(b) > 4000 then raise exception 'النص أطول من 4000 حرف'; end if;
  if tk is not null and not exists(select 1 from public.work_task_people x join public.work_tasks z on z.id = x.task_id where x.task_id = tk and x.employee_id = me and z.company_id = p_company and z.status <> 'cancelled') then raise exception 'المهمة ليست من مهامك'; end if;
  if i is not null then
    select * into l from public.work_logs where id = i and company_id = p_company for update;
    if l.id is null or l.employee_id is distinct from me then raise exception 'غير مصرح' using errcode = '42501'; end if;
    if l.marked_at is not null then raise exception 'اطلع مديرك على هذا السجل ووضع تقييمه، فأضف سجلا جديدا'; end if;
    update public.work_logs set body = b, task_id = tk, updated_at = now() where id = i;
    return i;
  end if;
  if k not in ('day', 'week') then raise exception 'اختر يوما أو أسبوعا'; end if;
  if d > t or d < t - 7 then raise exception 'اكتب عن اليوم أو عن السبعة أيام الماضية'; end if;
  if k = 'week' then d := public.riyadh_week_start(d); end if;
  perform pg_advisory_xact_lock(hashtextextended('work_log:' || me, 0));
  if (select count(*) from public.work_logs x where x.employee_id = me and x.day = d) >= 20 then raise exception 'كتبت عشرين سجلا لهذا اليوم، وهو الحد الأعلى'; end if;
  insert into public.work_logs(company_id, employee_id, kind, day, body, task_id) values (p_company, me, k, d, b, tk) returning id into i;
  return i;
end $$;
create or replace function public.work_log_delete(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare l public.work_logs;
begin
  select * into l from public.work_logs where id = p_id for update;
  if l.id is null or not coalesce(l.employee_id = public.my_employee(l.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.work_need(l.company_id);
  if l.marked_at is not null then raise exception 'اطلع مديرك على هذا السجل ووضع تقييمه، ويبقى كما هو'; end if;
  delete from public.work_logs where id = l.id;
end $$;
create or replace function public.work_log_reply(p_id uuid, p_text text) returns void language plpgsql security definer set search_path = public as $$
declare l public.work_logs; b text := btrim(coalesce(p_text, ''));
begin
  select * into l from public.work_logs where id = p_id for update;
  if l.id is null or not coalesce(l.employee_id = public.my_employee(l.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.work_need(l.company_id);
  if l.marked_at is null then raise exception 'الرد بعد أن يقيّم مديرك السجل'; end if;
  if l.reply_at is not null then raise exception 'رددت على هذا التقييم من قبل، والرد مرة واحدة'; end if;
  if length(b) not between 1 and 1000 then raise exception 'اكتب ردك في 1000 حرف كحد أعلى'; end if;
  update public.work_logs set reply = b, reply_at = now(), reply_seen_at = null, seen_at = coalesce(seen_at, now()) where id = l.id;
end $$;
create or replace function public.work_task_progress(p_task uuid, p jsonb) returns int language plpgsql security definer set search_path = public as $$
declare t public.work_tasks; x public.work_task_people; b text := btrim(coalesce(p->>'note', '')); v numeric := nullif(p->>'val', '')::numeric; c int;
begin
  select * into t from public.work_tasks where id = p_task;
  select * into x from public.work_task_people where task_id = t.id and employee_id = public.my_employee(t.company_id) for update;
  if x.id is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.work_need(t.company_id);
  if t.status <> 'open' then raise exception 'انتهت هذه المهمة'; end if;
  if length(b) not between 2 and 2000 then raise exception 'اكتب ما حققته في 2000 حرف كحد أعلى'; end if;
  if t.target is not null then
    if v is null or not (v >= 0 and v <= 1e12) then raise exception 'أدخل الرقم الذي حققته'; end if;
    c := least(100, floor(v * 100 / t.target))::int;
  else
    v := null; if coalesce(p->>'pct', '') !~ '^\d{1,3}$' or (p->>'pct')::int > 100 then raise exception 'النسبة رقم صحيح من 0 إلى 100'; end if;
    c := (p->>'pct')::int;
  end if;
  update public.work_task_people set note = b, val = v, pct = c, self_at = clock_timestamp(), seen_at = coalesce(seen_at, now()) where id = x.id;
  return c;
end $$;
-- the head of #/mywork: my percentage, and of my department its total alone (from three people up, or it would tell a colleague's figure)
create or replace function public.mywork(p_company uuid, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.work_need(p_company); e public.employees; dn record; t date := public.riyadh_today(); q text;
begin
  if me is null then raise exception 'هذه الصفحة لمن له ملف موظف' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 370 then raise exception 'الفترة غير صحيحة'; end if;
  select * into e from public.employees where id = me;
  -- work_figs' rule, for his department alone
  with x as materialized (select p.employee_id emp, count(*) n, avg(coalesce(p.pct_ok, p.pct, 0)) pct from public.employees c join public.work_task_people p on p.employee_id = c.id join public.work_tasks k on k.id = p.task_id
      where (c.id = me or (c.company_id = p_company and c.department_id = e.department_id and public.at_work(c.hire_date, c.end_date, t))) and k.status <> 'cancelled' and k.from_day <= p_to and k.due_on >= p_from group by 1)
  select count(*) n, avg(x.pct) pct, max(x.n) filter (where x.emp = me) my_n, max(x.pct) filter (where x.emp = me) my_pct into dn from x;
  q := coalesce((select m.full_name from public.employees m where m.id = e.manager_id and m.id <> me and public.at_work(m.hire_date, m.end_date, t)),
    (select h.full_name from public.departments d join public.employees h on h.id = d.head_id and h.id <> me and public.at_work(h.hire_date, h.end_date, t) where d.id = e.department_id));
  return jsonb_build_object('today', t, 'to', q, 'pct', round(dn.my_pct), 'n', coalesce(dn.my_n, 0),
    'dept', case when dn.n >= 3 then (select jsonb_build_object('name', d.name, 'name_en', d.name_en, 'pct', round(dn.pct), 'n', dn.n) from public.departments d where d.id = e.department_id) end,
    'asked', me in (select public.work_asked(p_company, t)), 'sent', me in (select public.work_sent(p_company, t)),
    'open', (select count(*) from public.work_task_people x join public.work_tasks w on w.id = x.task_id where x.employee_id = me and w.status = 'open'),
    'late', (select count(*) from public.work_task_people x join public.work_tasks w on w.id = x.task_id where x.employee_id = me and w.status = 'open' and w.due_on < t and coalesce(x.pct_ok, x.pct, 0) < 100));
end $$;
-- my tasks: open or ended, a period, a word. 30 a page, the nearest date first
create or replace function public.mywork_tasks(p_company uuid, p jsonb) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.work_need(p_company); r jsonb; q text := public.work_like(p); st text := coalesce(p->>'state', 'open'); a_ date := nullif(p->>'from', '')::date; b_ date := nullif(p->>'to', '')::date;
begin
  with b as materialized (select w.*, x.note, x.val, x.pct, x.self_at, x.pct_ok, x.pct_seen, x.ok_reason, x.ok_name, x.ok_at, x.seen_at from public.work_task_people x join public.work_tasks w on w.id = x.task_id where x.employee_id = me and w.company_id = p_company
      and case st when 'all' then w.status <> 'cancelled' else w.status = st end and (a_ is null or w.due_on >= a_) and (b_ is null or w.from_day <= b_) and (q is null or w.title ilike q or w.done_means ilike q)),
    g as (select * from b order by b.status = 'open' desc, b.due_on, b.important desc, b.created_at, b.id limit least(greatest(coalesce((p->>'lim')::int, 30), 1), 1000) offset greatest(coalesce((p->>'off')::int, 0), 0))
  select jsonb_build_object('n', (select count(*) from b), 'rows', coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'title', g.title, 'done', g.done_means, 'important', g.important, 'scope', g.scope, 'period', g.period, 'from', g.from_day, 'due', g.due_on, 'target', g.target, 'unit', g.unit, 'status', g.status, 'by', g.by_name,
      'note', g.note, 'val', g.val, 'pct', g.pct, 'self_at', g.self_at, 'ok', g.pct_ok, 'ok_seen', g.pct_seen, 'reason', g.ok_reason, 'ok_name', g.ok_name, 'ok_at', g.ok_at, 'waiting', coalesce(g.self_at > coalesce(g.ok_at, '-infinity'), false), 'fig', coalesce(g.pct_ok, g.pct, 0), 'new', g.seen_at is null) order by g.status = 'open' desc, g.due_on, g.important desc, g.created_at, g.id), '[]')) into r from g;
  return r;
end $$;
-- my logs, the newest first; a word is looked for in what I wrote and in the remark. 20 a page
create or replace function public.mywork_logs(p_company uuid, p jsonb) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.work_need(p_company); r jsonb; q text := public.work_like(p); st text := coalesce(p->>'state', 'all');
begin
  with b as materialized (select l.* from public.work_logs l where l.employee_id = me and l.company_id = p_company and case st when 'all' then true when 'wait' then l.marked_at is null else l.mark = st end and (q is null or l.body ilike q or l.remark ilike q)),
    g as (select * from b order by b.day desc, b.created_at desc limit least(greatest(coalesce((p->>'lim')::int, 20), 1), 1000) offset greatest(coalesce((p->>'off')::int, 0), 0))
  select jsonb_build_object('n', (select count(*) from b), 'rows', coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'kind', l.kind, 'day', l.day, 'body', l.body, 'task', l.task_id, 'task_t', (select w.title from public.work_tasks w where w.id = l.task_id),
      'mark', l.mark, 'remark', l.remark, 'by', l.marked_name, 'marked_at', l.marked_at, 'reply', l.reply, 'new', l.marked_at is not null and l.seen_at is null, 'at', l.created_at, 'files', public.work_files_of(l.id)) order by l.day desc, l.created_at desc), '[]')) into r from g l;
  return r;
end $$;
-- he opened the page: the bell is quiet about what he saw. Nothing is written for a company in the read-only stage
create or replace function public.work_seen(p_company uuid) returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.work_need(p_company);
begin
  if me is null or public.co_readonly(p_company) then return; end if;
  update public.work_logs set seen_at = now() where employee_id = me and marked_at is not null and seen_at is null;
  update public.work_task_people set seen_at = now() where employee_id = me and seen_at is null;
end $$;

/* ================= the manager ================= */
create or replace function public.work_log_mark(p_ids uuid[], p_mark text, p_remark text default null) returns int language plpgsql security definer set search_path = public as $$
declare co uuid; n int; r text := nullif(btrim(coalesce(p_remark, '')), '');
begin
  if coalesce(cardinality(p_ids), 0) not between 1 and 500 then raise exception 'اختر سجلا واحدا على الأقل'; end if;
  select l.company_id into co from public.work_logs l where l.id = p_ids[1];
  if co is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.work_need(co);
  if (select count(distinct x) from unnest(p_ids) x) <> (select count(*) from public.work_logs l join public.work_people(co) w on w.emp = l.employee_id and w.can where l.id = any(p_ids) and l.company_id = co) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(p_mark, '') not in ('great', 'done', 'improve', 'redo') then raise exception 'اختر التقييم'; end if;
  if length(r) > 1000 then raise exception 'الملاحظة أطول من 1000 حرف'; end if;
  if p_mark in ('improve', 'redo') and r is null then raise exception 'اكتب ملاحظتك: ما الذي يُحسَّن أو يُعاد'; end if;
  update public.work_logs set mark = p_mark, remark = r, marked_by = (select auth.uid()), marked_name = public.work_name(co), marked_at = now(), seen_at = null where id = any(p_ids) and company_id = co;
  get diagnostics n = row_count; return n;
end $$;
-- the reader opened the answers
create or replace function public.work_replies_seen(p_company uuid, p_ids uuid[]) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.work_need(p_company);
  if public.co_readonly(p_company) then return; end if;
  update public.work_logs set reply_seen_at = now() where id = any(p_ids) and company_id = p_company and marked_by = (select auth.uid()) and reply_at is not null and reply_seen_at is null;
end $$;

-- may the caller change this task: owner and admin; the head of its department; for picked people, whoever leads them all, or set it and still leads one
create or replace function public.work_task_may(t public.work_tasks) returns boolean language sql stable security definer set search_path = public as $$
  select t.id is not null and coalesce(public.is_member(t.company_id), false) and not coalesce(public.view_on(t.company_id), true) and coalesce(
    public.has_role(t.company_id, array['owner','admin']) or case when t.scope = 'dept' then t.department_id = any(public.my_head_depts(t.company_id))
      else (select coalesce(bool_and(coalesce(w.can, false)), false) or (t.created_by = (select auth.uid()) and coalesce(bool_or(w.can), false)) from public.work_task_people p left join public.work_people(t.company_id) w on w.emp = p.employee_id where p.task_id = t.id) end, false) $$;
create or replace function public.work_task_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare me uuid := public.work_need(p_company); t public.work_tasks; i uuid := nullif(p->>'id', '')::uuid; td date := public.riyadh_today(); sc text := p->>'scope'; pr text := p->>'period'; dp uuid := nullif(p->>'dept', '')::uuid; imp boolean := coalesce((p->>'important')::boolean, false);
  st date := coalesce(nullif(p->>'start', '')::date, td); du date := nullif(p->>'due', '')::date; tl text := btrim(coalesce(p->>'title', '')); dn text := nullif(btrim(coalesce(p->>'done', '')), ''); tg numeric := nullif(p->>'target', '')::numeric; un text := nullif(btrim(coalesce(p->>'unit', '')), '');
  pp uuid[] := array(select distinct x::uuid from jsonb_array_elements_text(case when jsonb_typeof(p->'people') = 'array' then p->'people' else '[]' end) x); wrote boolean;
begin
  if i is not null then
    select * into t from public.work_tasks where id = i and company_id = p_company for update;
    if not coalesce(public.work_task_may(t), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
    if t.status <> 'open' then raise exception 'انتهت هذه المهمة. أعد فتحها لتعدلها'; end if;
    sc := t.scope; pr := t.period; dp := t.department_id;
  end if;
  if length(tl) not between 3 and 200 then raise exception 'اكتب المهمة في 3 أحرف إلى 200 حرف'; end if;
  if length(dn) > 1000 then raise exception 'وصف الإنجاز أطول من 1000 حرف'; end if;
  if tg is not null and not (tg > 0 and tg < 1e12) then raise exception 'المستهدف رقم أكبر من صفر'; end if;
  if tg is null then un := null; end if;
  if length(un) > 30 then raise exception 'الوحدة أطول من 30 حرفا'; end if;
  if coalesce(sc, '') not in ('dept', 'people') then raise exception 'اختر لمن المهمة: للقسم كله أو لأشخاص تختارهم'; end if;
  if sc = 'people' then
    if i is not null and cardinality(pp) = 0 then pp := array(select x.employee_id from public.work_task_people x where x.task_id = i); end if;
    if cardinality(pp) not between 1 and 500 then raise exception 'اختر من موظف واحد إلى 500 موظف'; end if;
    if exists(select 1 from unnest(pp) x where x not in (select w.emp from public.work_people(p_company) w where w.can) and not exists(select 1 from public.work_task_people y where y.task_id = i and y.employee_id = x)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  end if;
  if i is not null then
    select exists(select 1 from public.work_task_people x where x.task_id = i and (x.self_at is not null or x.ok_at is not null)) into wrote;
    if wrote and (tg, un) is distinct from (t.target, t.unit) then raise exception 'كتب بعضهم ما حققه على هذا المستهدف، فلا يتغير. أنهِ المهمة وأضف غيرها'; end if;
    if pr = 'date' and du is distinct from t.due_on then if du is null or du < td or du > td + 400 then raise exception 'موعد المهمة من اليوم إلى سنة'; end if; else du := t.due_on; end if;
    if sc = 'people' then
      if exists(select 1 from public.work_task_people y where y.task_id = i and y.employee_id <> all(pp) and (y.self_at is not null or y.ok_at is not null)) then raise exception 'لا يُستبعد من المهمة من كتب ما حققه فيها'; end if;
      delete from public.work_task_people where task_id = i and employee_id <> all(pp);
      insert into public.work_task_people(company_id, task_id, employee_id) select p_company, i, x from unnest(pp) x on conflict do nothing;
    end if;
    update public.work_tasks set title = tl, done_means = dn, important = imp, target = tg, unit = un, due_on = du where id = i;
    return i;
  end if;
  if sc = 'dept' then
    if dp is null or not exists(select 1 from public.departments d where d.id = dp and d.company_id = p_company) or not coalesce(public.has_role(p_company, array['owner','admin']) or dp = any(public.my_head_depts(p_company)), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  else dp := null; end if;
  if coalesce(pr, '') not in ('day', 'week', 'month', 'quarter', 'date') then raise exception 'اختر الفترة أو الموعد'; end if;
  if pr = 'date' then st := td;
  elsif pr = 'day' then du := st;
  elsif pr = 'week' then st := public.riyadh_week_start(st); du := st + 6;
  else st := date_trunc(pr, st::timestamp)::date; du := (st + case pr when 'month' then interval '1 month' else interval '3 months' end)::date - 1; end if;
  if du is null or du < td or du > td + 400 then raise exception 'موعد المهمة من اليوم إلى سنة'; end if;
  insert into public.work_tasks(company_id, scope, department_id, title, done_means, important, period, from_day, due_on, target, unit, created_by, by_name) values (p_company, sc, dp, tl, dn, imp, pr, st, du, tg, un, (select auth.uid()), public.work_name(p_company)) returning id into i;
  if sc = 'dept' then
    insert into public.work_task_people(company_id, task_id, employee_id) select p_company, i, e.id from public.employees e join public.departments d on d.id = e.department_id
     where e.company_id = p_company and e.department_id = dp and e.id is distinct from d.head_id and e.id is distinct from me and (e.end_date is null or e.end_date >= td);
    if not found then raise exception 'لا يوجد في القسم موظفون غير مديره'; end if;
  else insert into public.work_task_people(company_id, task_id, employee_id) select p_company, i, x from unnest(pp) x; end if;
  return i;
end $$;
create or replace function public.work_task_state(p_task uuid, p_to text) returns void language plpgsql security definer set search_path = public as $$
declare t public.work_tasks;
begin
  select * into t from public.work_tasks where id = p_task for update;
  if not coalesce(public.work_task_may(t), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.work_need(t.company_id);
  if coalesce(p_to, '') not in ('open', 'done', 'cancelled') then raise exception 'الحالة غير صحيحة'; end if;
  if p_to <> t.status then update public.work_tasks set status = p_to, ended_at = case when p_to = 'open' then null else now() end where id = t.id; end if;
end $$;
-- the manager confirms what each one wrote, or corrects it with a reason; the person's own figure stays beside his
create or replace function public.work_task_confirm(p_task uuid, p_items jsonb, p_reason text default null) returns int language plpgsql security definer set search_path = public as $$
declare t public.work_tasks; r text := nullif(btrim(coalesce(p_reason, '')), ''); n int; k int;
begin
  select * into t from public.work_tasks where id = p_task;
  if t.id is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.work_need(t.company_id);
  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) not between 1 and 500 then raise exception 'اختر موظفا واحدا على الأقل'; end if;
  select count(distinct x->>'e') into k from jsonb_array_elements(p_items) x;
  if k = 0 or k <> (select count(*) from public.work_task_people p join public.work_people(t.company_id) w on w.emp = p.employee_id and w.can where p.task_id = t.id and p.employee_id in (select (x->>'e')::uuid from jsonb_array_elements(p_items) x)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t.status = 'cancelled' then raise exception 'أُلغيت هذه المهمة'; end if;
  if exists(select 1 from jsonb_array_elements(p_items) x where coalesce(x->>'pct', '') !~ '^\d{0,3}$' or nullif(x->>'pct', '')::int > 100) then raise exception 'النسبة رقم صحيح من 0 إلى 100'; end if;
  if exists(select 1 from jsonb_array_elements(p_items) x join public.work_task_people p on p.task_id = t.id and p.employee_id = (x->>'e')::uuid where nullif(x->>'pct', '') is null and p.pct is null) then raise exception 'لم يكتب الموظف نسبته بعد'; end if;
  if r is null and exists(select 1 from jsonb_array_elements(p_items) x join public.work_task_people p on p.task_id = t.id and p.employee_id = (x->>'e')::uuid where nullif(x->>'pct', '')::int is distinct from p.pct and nullif(x->>'pct', '') is not null) then raise exception 'اكتب سبب تعديل النسبة'; end if;
  if length(r) > 500 then raise exception 'السبب أطول من 500 حرف'; end if;
  update public.work_task_people p set pct_ok = coalesce(z.v, p.pct), pct_seen = p.pct, ok_reason = case when coalesce(z.v, p.pct) is distinct from p.pct then r end, ok_by = (select auth.uid()), ok_name = public.work_name(t.company_id), ok_at = clock_timestamp(), seen_at = null
    from (select distinct on (x->>'e') (x->>'e')::uuid e, nullif(x->>'pct', '')::int v from jsonb_array_elements(p_items) x) z where p.task_id = t.id and p.employee_id = z.e;
  get diagnostics n = row_count; return n;
end $$;
create or replace function public.work_ask_set(p_company uuid, p_dept uuid, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.work_need(p_company);
  if not exists(select 1 from public.departments d where d.id = p_dept and d.company_id = p_company) or not coalesce(public.has_role(p_company, array['owner','admin']) or p_dept = any(public.my_head_depts(p_company)), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(p_on, false) then insert into public.work_asks(department_id, company_id, since, set_by) values (p_dept, p_company, public.riyadh_today(), (select auth.uid())) on conflict (department_id) do nothing;
  else delete from public.work_asks where department_id = p_dept and company_id = p_company; end if;
end $$;

-- the departments with their counts, for whoever reads somebody's work
create or replace function public.deptwork(p_company uuid, p_day date, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb; hd uuid[]; top boolean; t date := public.riyadh_today(); d0 date := coalesce(p_day, public.riyadh_today());
begin
  perform public.work_need(p_company);
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 370 or d0 > t or d0 < t - 370 then raise exception 'الفترة غير صحيحة'; end if;
  top := coalesce(public.has_role(p_company, array['owner','admin']), false); hd := public.my_head_depts(p_company);
  if not (top or coalesce(public.has_role(p_company, array['hr']), false)) and cardinality(hd) = 0 and not exists(select 1 from public.work_people(p_company)) then raise exception 'هذه الصفحة لمن له فريق' using errcode = '42501'; end if;
  with w as materialized (select * from public.work_people(p_company)), s as materialized (select x id from public.work_sent(p_company, d0) x), a as materialized (select x id from public.work_asked(p_company, d0) x),
    ac as materialized (select distinct m.employee_id id from public.members m where m.company_id = p_company and m.employee_id is not null),
    u as materialized (select l.employee_id id, count(*) n from public.work_logs l where l.company_id = p_company and l.marked_at is null group by 1), f as materialized (select * from public.work_figs(p_company, p_from, p_to)),
    g as (select w.dept, count(*) staff, count(ac.id) acc, count(s.id) sent, count(a.id) asked, count(a.id) filter (where s.id is null) missing, coalesce(sum(u.n), 0) wait, coalesce(sum(u.n) filter (where w.mine), 0) mine, coalesce(sum(f.waiting), 0) confirm, coalesce(sum(f.waiting) filter (where w.mine), 0) confirm_mine, count(f.emp) withtask, avg(f.pct) pct
           from w left join ac on ac.id = w.emp left join s on s.id = w.emp left join a on a.id = w.emp left join u on u.id = w.emp left join f on f.emp = w.emp group by w.dept),
    ids as (select g.dept id from g union select x from unnest(hd) x),
    z as (select d.id, d.name, d.name_en, g.*, k.department_id is not null ask, (top and d.id is not null) or coalesce(d.id = any(hd), false) head, h.full_name boss
            from ids left join g on g.dept is not distinct from ids.id left join public.departments d on d.id = ids.id left join public.employees h on h.id = d.head_id left join public.work_asks k on k.department_id = d.id)
  select jsonb_build_object('day', d0, 'today', t, 'workday', public.report_workday(p_company, d0), 'top', top, 'can', exists(select 1 from w where w.can),
    'depts', coalesce(jsonb_agg(jsonb_build_object('id', z.id, 'name', z.name, 'name_en', z.name_en, 'boss', z.boss, 'staff', coalesce(z.staff, 0), 'acc', coalesce(z.acc, 0), 'sent', coalesce(z.sent, 0), 'asked', coalesce(z.asked, 0), 'missing', coalesce(z.missing, 0), 'wait', coalesce(z.wait, 0), 'mine', coalesce(z.mine, 0), 'confirm', coalesce(z.confirm, 0), 'confirm_mine', coalesce(z.confirm_mine, 0),
      'withtask', coalesce(z.withtask, 0), 'pct', round(z.pct), 'ask', z.ask, 'head', z.head) order by z.name nulls last), '[]')) into r from z;
  return r;
end $$;
-- people of a department (or all): who sent and who did not on the day, what waits, the percentage. 50 a page
create or replace function public.deptwork_people(p_company uuid, p jsonb) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb; d0 date := coalesce(nullif(p->>'day', '')::date, public.riyadh_today()); a_ date := coalesce(nullif(p->>'from', '')::date, public.riyadh_today()); b_ date := coalesce(nullif(p->>'to', '')::date, public.riyadh_today());
  dp text := nullif(p->>'dept', ''); q text := public.work_like(p); st text := coalesce(p->>'state', ''); off int := greatest(coalesce((p->>'off')::int, 0), 0); lim int := least(greatest(coalesce((p->>'lim')::int, 50), 1), 5000);
begin
  perform public.work_need(p_company);
  if b_ - a_ > 370 then raise exception 'الفترة غير صحيحة'; end if;
  with w as materialized (select * from public.work_people(p_company) x where (dp is null or (dp = 'none' and x.dept is null) or x.dept::text = dp) and (not coalesce((p->>'can')::boolean, false) or x.can)),
    s as materialized (select x id from public.work_sent(p_company, d0) x), k as materialized (select x id from public.work_asked(p_company, d0) x),
    ac as materialized (select distinct m.employee_id id from public.members m where m.company_id = p_company and m.employee_id is not null),
    b as materialized (select e.id, e.emp_no, e.full_name, e.full_name_en, e.job_title, e.job_title_en, e.department_id, w.can, ac.id is not null acc, s.id is not null sent, k.id is not null asked
           from w join public.employees e on e.id = w.emp left join s on s.id = e.id left join k on k.id = e.id left join ac on ac.id = e.id
          where (q is null or e.full_name ilike q or e.full_name_en ilike q or e.emp_no ilike q or e.job_title ilike q)
            and case st when 'sent' then s.id is not null when 'missing' then s.id is null and ac.id is not null else true end),
    pg as (select * from b order by b.full_name, b.id limit lim offset off), f as materialized (select * from public.work_figs(p_company, a_, b_))
  select jsonb_build_object('n', (select count(*) from b), 'rows', coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'no', g.emp_no, 'name', g.full_name, 'name_en', g.full_name_en, 'job', g.job_title, 'job_en', g.job_title_en, 'dept', (select jsonb_build_object('id', d.id, 'name', d.name, 'name_en', d.name_en) from public.departments d where d.id = g.department_id), 'can', g.can, 'acc', g.acc, 'sent', g.sent, 'asked', g.asked,
      'wait', (select count(*) from public.work_logs l where l.employee_id = g.id and l.marked_at is null), 'last', (select max(l.day) from public.work_logs l where l.employee_id = g.id), 'tasks', coalesce(f.n, 0), 'confirm', coalesce(f.waiting, 0), 'pct', round(f.pct)) order by g.full_name, g.id), '[]')) into r
    from pg g left join f on f.emp = g.id;
  return r;
end $$;
-- the inbox: logs waiting for a mark first, or everything of a person or a span of days; a word is looked for in the name, the number and the text. 50 a page
create or replace function public.deptwork_logs(p_company uuid, p jsonb) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb; dp text := nullif(p->>'dept', ''); em uuid := nullif(p->>'emp', '')::uuid; st text := coalesce(p->>'state', 'wait'); off int := greatest(coalesce((p->>'off')::int, 0), 0); lim int := least(greatest(coalesce((p->>'lim')::int, 50), 1), 2000);
  a_ date := nullif(p->>'from', '')::date; b_ date := nullif(p->>'to', '')::date; q text := public.work_like(p);
begin
  perform public.work_need(p_company);
  with w as materialized (select x.*, e.emp_no, e.full_name, e.full_name_en from public.work_people(p_company) x join public.employees e on e.id = x.emp where (dp is null or (dp = 'none' and x.dept is null) or x.dept::text = dp) and (em is null or x.emp = em) and (not coalesce((p->>'mine')::boolean, false) or x.mine)),
    b as materialized (select l.id, l.day, l.created_at from public.work_logs l join w on w.emp = l.employee_id where l.company_id = p_company
          and case st when 'wait' then l.marked_at is null when 'reply' then l.reply_at is not null and l.reply_seen_at is null and l.marked_by = (select auth.uid()) when 'all' then true else l.mark = st end
          and (a_ is null or l.day >= a_) and (b_ is null or l.day <= b_) and (q is null or w.full_name ilike q or w.full_name_en ilike q or w.emp_no ilike q or l.body ilike q)),
    pg as (select b.id from b order by b.day desc, b.created_at desc limit lim offset off)
  select jsonb_build_object('n', (select count(*) from b), 'rows', coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'emp', l.employee_id, 'no', w.emp_no, 'name', w.full_name, 'name_en', w.full_name_en, 'dept', (select jsonb_build_object('id', d.id, 'name', d.name, 'name_en', d.name_en) from public.departments d where d.id = w.dept), 'kind', l.kind, 'day', l.day, 'body', l.body, 'at', l.created_at, 'task_t', (select t.title from public.work_tasks t where t.id = l.task_id),
      'mark', l.mark, 'remark', l.remark, 'by', l.marked_name, 'marked_at', l.marked_at, 'reply', l.reply, 'reply_new', coalesce(l.reply_at is not null and l.reply_seen_at is null and l.marked_by = (select auth.uid()), false), 'can', w.can, 'files', public.work_files_of(l.id)) order by l.day desc, l.created_at desc), '[]')) into r
    from pg join public.work_logs l on l.id = pg.id join w on w.emp = l.employee_id;
  return r;
end $$;
-- the tasks, with the figures of the people the caller reads; the nearest date first. 50 a page
create or replace function public.deptwork_tasks(p_company uuid, p jsonb) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb; dp text := nullif(p->>'dept', ''); em uuid := nullif(p->>'emp', '')::uuid; st text := coalesce(p->>'state', 'open'); a_ date := nullif(p->>'from', '')::date; b_ date := nullif(p->>'to', '')::date; hd uuid[]; off int := greatest(coalesce((p->>'off')::int, 0), 0); lim int := least(greatest(coalesce((p->>'lim')::int, 50), 1), 2000);
  q text := public.work_like(p); top boolean; uid uuid := (select auth.uid());
begin
  perform public.work_need(p_company); hd := public.my_head_depts(p_company); top := coalesce(public.has_role(p_company, array['owner','admin']), false);
  with w as materialized (select * from public.work_people(p_company)),
    x as materialized (select y.task_id, count(*) n, count(y.self_at) wrote, count(*) filter (where y.self_at > coalesce(y.ok_at, '-infinity')) waiting, avg(coalesce(y.pct_ok, y.pct, 0)) pct, bool_or(dp is null or (dp = 'none' and w.dept is null) or w.dept::text = dp) hit, count(*) filter (where w.can) cans
           from public.work_task_people y join w on w.emp = y.employee_id where y.company_id = p_company and (em is null or y.employee_id = em) group by 1),
    b as materialized (select t.*, x.n, x.wrote, x.waiting, x.pct p_, x.cans from public.work_tasks t left join x on x.task_id = t.id where t.company_id = p_company and (x.task_id is not null or (em is null and t.department_id = any(hd)))
          and (dp is null or t.department_id::text = dp or (t.scope = 'people' and x.hit)) and case st when 'all' then t.status <> 'cancelled' when 'late' then t.status = 'open' and t.due_on < public.riyadh_today() when 'waiting' then x.waiting > 0 and t.status <> 'cancelled' else t.status = st end
          and (a_ is null or t.due_on >= a_) and (b_ is null or t.from_day <= b_) and (q is null or t.title ilike q or t.done_means ilike q)),
    pg as (select * from b order by b.status = 'open' desc, b.due_on, b.important desc, b.created_at, b.id limit lim offset off)
  select jsonb_build_object('n', (select count(*) from b), 'rows', coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'title', g.title, 'done', g.done_means, 'important', g.important, 'scope', g.scope, 'dept', (select jsonb_build_object('id', d.id, 'name', d.name, 'name_en', d.name_en) from public.departments d where d.id = g.department_id), 'period', g.period, 'from', g.from_day, 'due', g.due_on, 'target', g.target, 'unit', g.unit, 'status', g.status, 'by', g.by_name,
      'n', coalesce(g.n, 0), 'wrote', coalesce(g.wrote, 0), 'waiting', coalesce(g.waiting, 0), 'pct', round(g.p_)) order by g.status = 'open' desc, g.due_on, g.important desc, g.created_at, g.id), '[]')) into r from pg g;
  return r;
end $$;
create or replace function public.deptwork_task(p_task uuid, p jsonb default '{}') returns jsonb language plpgsql stable security definer set search_path = public as $$
declare t public.work_tasks; r jsonb; off int := greatest(coalesce((p->>'off')::int, 0), 0); lim int := least(greatest(coalesce((p->>'lim')::int, 50), 1), 5000); em uuid := nullif(p->>'emp', '')::uuid; q text := public.work_like(p); may boolean; tot int; av numeric; ppl jsonb;
begin
  select * into t from public.work_tasks where id = p_task;
  if t.id is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.work_need(t.company_id);
  may := coalesce(public.work_task_may(t), false);
  with a as materialized (select x.*, w.can, e.full_name, e.full_name_en, e.emp_no from public.work_task_people x join public.work_people(t.company_id) w on w.emp = x.employee_id join public.employees e on e.id = x.employee_id where x.task_id = t.id),
    b as materialized (select * from a where (em is null or a.employee_id = em) and (q is null or a.full_name ilike q or a.full_name_en ilike q or a.emp_no ilike q) and case coalesce(p->>'state', '') when 'waiting' then coalesce(a.self_at > coalesce(a.ok_at, '-infinity'), false) when 'none' then a.self_at is null else true end),
    pg as (select * from b order by coalesce(b.self_at > coalesce(b.ok_at, '-infinity'), false) desc, b.full_name, b.id limit lim offset off)
  select (select count(*) from a), (select round(avg(coalesce(a.pct_ok, a.pct, 0))) from a), (select jsonb_agg(jsonb_build_object('id', a.employee_id, 'name', a.full_name, 'name_en', a.full_name_en, 'wrote', a.self_at is not null or a.ok_at is not null) order by a.full_name) from a where t.scope = 'people'),
    jsonb_build_object('n', (select count(*) from b), 'rows', coalesce(jsonb_agg(jsonb_build_object('e', g.employee_id, 'no', g.emp_no, 'name', g.full_name, 'name_en', g.full_name_en, 'note', g.note, 'val', g.val, 'pct', g.pct, 'self_at', g.self_at, 'ok', g.pct_ok, 'ok_seen', g.pct_seen, 'reason', g.ok_reason, 'ok_name', g.ok_name, 'ok_at', g.ok_at,
      'waiting', coalesce(g.self_at > coalesce(g.ok_at, '-infinity'), false), 'fig', coalesce(g.pct_ok, g.pct, 0), 'can', g.can) order by coalesce(g.self_at > coalesce(g.ok_at, '-infinity'), false) desc, g.full_name, g.id), '[]')) into tot, av, ppl, r from pg g;
  if tot = 0 and not may then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return r || jsonb_build_object('task', jsonb_build_object('id', t.id, 'title', t.title, 'done', t.done_means, 'important', t.important, 'scope', t.scope, 'dept', (select jsonb_build_object('id', d.id, 'name', d.name, 'name_en', d.name_en) from public.departments d where d.id = t.department_id), 'period', t.period, 'from', t.from_day, 'due', t.due_on, 'target', t.target, 'unit', t.unit, 'status', t.status, 'by', t.by_name, 'may', may, 'staff', tot, 'avg', av, 'people', ppl));
end $$;
-- one person: the head of his page (his logs and tasks come from the lists above)
create or replace function public.deptwork_person(p_company uuid, p_emp uuid, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare w record; e public.employees; f record;
begin
  perform public.work_need(p_company);
  select * into w from public.work_people(p_company) x where x.emp = p_emp;
  if w.emp is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to - p_from > 370 then raise exception 'الفترة غير صحيحة'; end if;
  select * into e from public.employees where id = p_emp;
  select * into f from public.work_figs(p_company, p_from, p_to) x where x.emp = p_emp;
  return jsonb_build_object('id', e.id, 'no', e.emp_no, 'name', e.full_name, 'name_en', e.full_name_en, 'job', e.job_title, 'job_en', e.job_title_en, 'dept', (select jsonb_build_object('id', d.id, 'name', d.name, 'name_en', d.name_en) from public.departments d where d.id = e.department_id),
    'can', w.can, 'pct', round(f.pct), 'n', coalesce(f.n, 0), 'logs', (select count(*) from public.work_logs l where l.employee_id = e.id), 'acc', exists(select 1 from public.members m where m.company_id = p_company and m.employee_id = e.id));
end $$;

/* ================= the bell and the phone: counts and generic words ================= */
create or replace function public.work_bell(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid; r jsonb := '{}'; t date := public.riyadh_today();
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(public.view_on(p_company), true) or not coalesce(public.module_on(p_company, 'hr'), false) then return r; end if;
  me := public.my_employee(p_company);
  if me is not null then
    r := jsonb_build_object('marked', (select count(*) from public.work_logs l where l.employee_id = me and l.marked_at is not null and l.seen_at is null),
      'tasks', (select count(*) from public.work_task_people x join public.work_tasks w on w.id = x.task_id where x.employee_id = me and x.seen_at is null and x.ok_at is null and w.status = 'open'),
      'confirmed', (select count(*) from public.work_task_people x join public.work_tasks w on w.id = x.task_id where x.employee_id = me and x.seen_at is null and x.ok_at is not null and w.status <> 'cancelled'),
      'ask', extract(hour from now() at time zone 'Asia/Riyadh') >= 14 and exists(select 1 from public.work_asks a join public.employees e on e.department_id = a.department_id where e.id = me) and me in (select public.work_asked(p_company, t)) and me not in (select public.work_sent(p_company, t)));
  end if;
  if coalesce(public.has_role(p_company, array['owner','admin','hr']), false) or cardinality(public.my_head_depts(p_company)) > 0 or exists(select 1 from public.my_tree_ids()) then
    r := r || jsonb_build_object('lead', true, 'replies', (select count(*) from public.work_logs l where l.company_id = p_company and l.marked_by = (select auth.uid()) and l.reply_at is not null and l.reply_seen_at is null), 'wait', 0, 'confirm', 0);
    -- the whole staff is looked at only when something waits in the company
    if exists(select 1 from public.work_logs l where l.company_id = p_company and l.marked_at is null) or exists(select 1 from public.work_task_people x where x.company_id = p_company and x.self_at > coalesce(x.ok_at, '-infinity')) then
      with w as materialized (select z.emp from public.work_people(p_company) z where z.mine)
      select r || jsonb_build_object('wait', (select count(*) from public.work_logs l join w on w.emp = l.employee_id where l.company_id = p_company and l.marked_at is null),
        'confirm', (select count(*) from public.work_task_people x join w on w.emp = x.employee_id join public.work_tasks k on k.id = x.task_id where x.company_id = p_company and k.status <> 'cancelled' and x.self_at > coalesce(x.ok_at, '-infinity'))) into r;
    end if;
  end if;
  return r;
end $$;
create or replace function public.work_push_due() returns table(user_id uuid, key text, title text, body text, url text) language sql stable security definer set search_path = public as $$
  with sb as materialized (select b.company_id co from public.company_subscriptions b join public.companies c on c.id = b.company_id where c.sandbox_of is null and public.sub_phase(b) in ('live', 'grace') and public.module_on(b.company_id, 'hr')
      and (exists(select 1 from public.work_logs l where l.company_id = b.company_id) or exists(select 1 from public.work_tasks k where k.company_id = b.company_id) or exists(select 1 from public.work_asks a where a.company_id = b.company_id))),
  me as materialized (select m.company_id co, m.user_id u, m.employee_id e, m.role from public.members m join sb on sb.co = m.company_id where m.user_id in (select v.user_id from public.push_receivers v) and public.member_live(m.employee_id, m.role)),
  -- the first reader of a log written in the last two days and still unmarked (work_people's rule, for nobody signed in)
  wt as (select distinct l.company_id co, coalesce(g.id, h.id) lead from public.work_logs l join sb on sb.co = l.company_id join public.employees e on e.id = l.employee_id
           left join public.employees g on g.id = e.manager_id and g.id <> e.id and public.at_work(g.hire_date, g.end_date, public.riyadh_today())
           left join public.departments d on d.id = e.department_id left join public.employees h on h.id = d.head_id and h.id <> e.id and public.at_work(h.hire_date, h.end_date, public.riyadh_today())
          where l.marked_at is null and l.created_at > now() - interval '2 days'),
  ak as (select sb.co, public.work_asked(sb.co, public.riyadh_today()) e from sb where exists(select 1 from public.work_asks a where a.company_id = sb.co) and extract(hour from now() at time zone 'Asia/Riyadh') between 15 and 21),
  ev(u, k, t, b, l) as (
    select me.u, 'wkm:' || l.id || ':' || extract(epoch from l.marked_at)::bigint, 'اطلع مديرك على سجل عملك', '', '#/mywork' from public.work_logs l join me on me.e = l.employee_id where l.marked_at > now() - interval '2 days' and l.seen_at is null
    union all
    select me.u, 'wkt:' || x.id, 'مهمة جديدة من مديرك', '', '#/mywork' from public.work_task_people x join me on me.e = x.employee_id join public.work_tasks k on k.id = x.task_id where k.status = 'open' and x.created_at > now() - interval '2 days' and x.seen_at is null and x.ok_at is null
    union all
    select me.u, 'wkc:' || x.id || ':' || extract(epoch from x.ok_at)::bigint, 'راجع مديرك نسبة إنجازك', '', '#/mywork' from public.work_task_people x join me on me.e = x.employee_id join public.work_tasks k on k.id = x.task_id where k.status <> 'cancelled' and x.ok_at > now() - interval '2 days' and x.seen_at is null
    union all
    select me.u, 'wkl:' || me.co || ':' || public.riyadh_today(), 'سجلات عمل تنتظر اطلاعك', '', '#/deptwork' from wt join me on me.co = wt.co and case when wt.lead is null then me.role = 'owner' else me.e = wt.lead end
    union all
    select me.u, 'wka:' || me.co || ':' || public.riyadh_today(), 'اكتب ما أنجزته اليوم', '', '#/mywork' from ak join me on me.co = ak.co and me.e = ak.e where not exists(select 1 from public.work_logs l where l.employee_id = ak.e and ((l.kind = 'day' and l.day = public.riyadh_today()) or (l.kind = 'week' and l.day = public.riyadh_week_start(public.riyadh_today())))))
  select distinct ev.u, ev.k, ev.t, ev.b, ev.l from ev where not exists(select 1 from public.push_sent s where s.user_id = ev.u and s.key = ev.k) $$;

/* ================= people who join or move: the open tasks of the department follow ================= */
create or replace function public.work_emp_dept() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' then
    if new.department_id is not distinct from old.department_id then return null; end if;
    delete from public.work_task_people x using public.work_tasks t where t.id = x.task_id and x.employee_id = new.id and t.scope = 'dept' and t.status = 'open' and t.department_id = old.department_id and x.self_at is null and x.ok_at is null;
  end if;
  if new.department_id is not null and (new.end_date is null or new.end_date >= public.riyadh_today()) then
    insert into public.work_task_people(company_id, task_id, employee_id) select new.company_id, t.id, new.id from public.work_tasks t join public.departments d on d.id = t.department_id
     where t.department_id = new.department_id and t.scope = 'dept' and t.status = 'open' and t.due_on >= public.riyadh_today() and d.head_id is distinct from new.id on conflict do nothing;
  end if;
  return null;
end $$;
drop trigger if exists zz_work_dept on public.employees;
create trigger zz_work_dept after insert or update of department_id on public.employees for each row execute function public.work_emp_dept();

/* ================= the management reports: counts by department, only where the feature is used ================= */
-- logs sent of those asked for in [p_a, p_b): the working days of each asked person, less his leave; a week's log answers for its days
create or replace function public.work_expected(p_company uuid, p_a date, p_b date) returns table(dept uuid, asked bigint, sent bigint) language sql stable security definer set search_path = public as $$
  with d as materialized (select g::date dy, public.report_workday(p_company, g::date) w from generate_series(p_a, least(p_b - 1, public.riyadh_today()), interval '1 day') g where exists(select 1 from public.work_asks a where a.company_id = p_company)),
  c as materialized (select d.dy, d.w, count(*) filter (where d.w) over (order by d.dy) n from d),
  p as materialized (select e.id, e.department_id dp, greatest(a.since, e.hire_date, p_a) lo, least(coalesce(e.end_date, 'infinity'::date), p_b - 1, public.riyadh_today()) hi
         from public.work_asks a join public.departments z on z.id = a.department_id join public.employees e on e.department_id = z.id and e.company_id = p_company and e.id is distinct from z.head_id
        where a.company_id = p_company and public.rb_ok(e.branch_id) and public.rd_ok(e.id) and exists(select 1 from public.members m where m.company_id = p_company and m.employee_id = e.id)),
  -- the working days of a span = the running count at its end less the count before its start
  x as materialized (select p.id, p.dp, p.lo, p.hi, h.n - l.n + l.w::int n from p join c h on h.dy = p.hi join c l on l.dy = p.lo where p.hi >= p.lo),
  v as (select x.id, sum(h.n - l.n + l.w::int) n from x join public.requests q on q.company_id = p_company and q.employee_id = x.id and q.kind = 'leave' and q.status = 'approved' and q.from_date <= x.hi and q.to_date >= x.lo
          join c h on h.dy = least(q.to_date, x.hi) join c l on l.dy = greatest(q.from_date, x.lo) group by x.id),
  g as materialized (select l.employee_id e, l.day dy from public.work_logs l where l.company_id = p_company and l.kind = 'day' and l.day >= p_a and l.day < p_b
          union select l.employee_id, l.day + o from public.work_logs l cross join generate_series(0, 6) o where l.company_id = p_company and l.kind = 'week' and l.day >= p_a - 6 and l.day < p_b),
  s as (select x.id, count(*) n from g join x on x.id = g.e and g.dy between x.lo and x.hi join c on c.dy = g.dy and c.w group by x.id)
  select x.dp, sum(greatest(x.n - coalesce(v.n, 0), 0))::bigint, sum(least(coalesce(s.n, 0), greatest(x.n - coalesce(v.n, 0), 0)))::bigint from x left join v on v.id = x.id left join s on s.id = x.id group by x.dp $$;
create or replace function public.work_df(p_company uuid, p_a date, p_b date, p_pa date, p_pb date, p_df jsonb) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d record; o jsonb := coalesce(p_df, '{}'); k jsonb;
begin
  if not public.module_on(p_company, 'hr') or not (exists(select 1 from public.work_tasks where company_id = p_company) or exists(select 1 from public.work_asks where company_id = p_company)) then return o; end if;
  for d in
    with e as materialized (select e.id, e.department_id dp from public.employees e where e.company_id = p_company and e.department_id is not null and public.at_work(e.hire_date, e.end_date, public.riyadh_today()) and public.rb_ok(e.branch_id) and public.rd_ok(e.id)),
      s as materialized (select z.id, coalesce(public.dept_section(p_company, z.name, z.name_en), 'd:' || z.id) sec from public.departments z where z.company_id = p_company),
      t as (select s.sec, round(avg(f.pct)) pct from public.work_figs(p_company, p_a, p_b - 1) f join e on e.id = f.emp join s on s.id = e.dp group by 1), u as (select s.sec, round(avg(f.pct)) pct from public.work_figs(p_company, p_pa, p_pb - 1) f join e on e.id = f.emp join s on s.id = e.dp group by 1),
      l as (select s.sec, sum(x.asked) asked, sum(x.sent) sent from public.work_expected(p_company, p_a, p_b) x join s on s.id = x.dept group by 1)
    select y.sec, t.pct, u.pct pp, l.asked, l.sent from (select distinct s.sec from s) y left join t on t.sec = y.sec left join u on u.sec = y.sec left join l on l.sec = y.sec where t.pct is not null or l.asked > 0
  loop
    k := case when d.pct is not null then jsonb_build_array(public.rpt_k('إنجاز المهام (%)', 'Tasks done (%)', '#/deptwork', d.pct, d.pp)) else '[]' end
      || case when d.asked > 0 then jsonb_build_array(public.rpt_k('سجلات عمل أُرسلت', 'Work logs sent', '#/deptwork', d.sent), public.rpt_k('سجلات عمل مطلوبة', 'Work logs asked for', '#/deptwork', d.asked)) else '[]' end;
    if o ? d.sec then o := jsonb_set(o, array[d.sec, 'k'], coalesce(o->d.sec->'k', '[]') || k);
    elsif left(d.sec, 2) <> 'd:' then o := o || jsonb_build_object(d.sec, jsonb_build_object('k', k, 't', '[]'::jsonb)); end if;
  end loop;
  return o;
end $$;
create or replace function public.w85_patch(p_fn regprocedure, p_from text, p_to text) returns void language plpgsql set search_path = public as $$
declare d text := pg_get_functiondef(p_fn); n int;
begin
  if position(p_to in d) > 0 then return; end if;   -- already patched
  n := (length(d) - length(replace(d, p_from, ''))) / length(p_from);
  if n <> 1 then raise exception '0385: % has the text % times', p_fn, n; end if;
  execute replace(d, p_from, p_to);
end $$;
revoke all on function public.w85_patch(regprocedure, text, text) from public, anon, authenticated;
do $$
declare f regprocedure;
begin
  select p.oid::regprocedure into strict f from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'owner_report';
  perform public.w85_patch(f, '''df'', public.dept_figs(p_company, a, b, pa, a) || public.hr_sub_figs(p_company, a, b, pa, a) || public.own_dept_figs(p_company, a, b, pa, a, r->''absence''))',
    '''df'', public.work_df(p_company, a, b, pa, a, public.dept_figs(p_company, a, b, pa, a) || public.hr_sub_figs(p_company, a, b, pa, a) || public.own_dept_figs(p_company, a, b, pa, a, r->''absence'')))');
  select p.oid::regprocedure into strict f from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'day_report';
  perform public.w85_patch(f, '''df'', public.dept_figs(p_company, p_day, p_day + 1, p_day - 7, p_day - 6) || public.hr_sub_figs(p_company, p_day, p_day + 1, p_day - 7, p_day - 6) || public.own_dept_figs(p_company, p_day, p_day + 1, p_day - 7, p_day - 6, r->''absence''),',
    '''df'', public.work_df(p_company, p_day, p_day + 1, p_day - 7, p_day - 6, public.dept_figs(p_company, p_day, p_day + 1, p_day - 7, p_day - 6) || public.hr_sub_figs(p_company, p_day, p_day + 1, p_day - 7, p_day - 6) || public.own_dept_figs(p_company, p_day, p_day + 1, p_day - 7, p_day - 6, r->''absence'')),');
  -- how long logs and finished tasks are kept (#/retention)
  perform public.w85_patch('public.retention_set(uuid, jsonb)'::regprocedure, '''mail_apps'',''att_photos''', '''mail_apps'',''att_photos'',''work_logs''');
  perform public.w85_patch('public.retention_apply(uuid, boolean)'::regprocedure, '  if public.legal_hold_pauses(p_company) then out := out || jsonb_build_object(''held'', true); end if;', '  d := nullif(r->>''work_logs'', '''')::int;   -- 0385: work logs with their files, and the tasks that ended
  if d is not null then
    if p_delete then
      delete from public.work_logs where company_id = p_company and day < public.riyadh_today() - d; get diagnostics n = row_count;
      delete from public.work_tasks where company_id = p_company and status <> ''open'' and due_on < public.riyadh_today() - d;
    else select count(*) into n from public.work_logs where company_id = p_company and day < public.riyadh_today() - d; end if;
    out := out || jsonb_build_object(''work_logs'', n); end if;
  if public.legal_hold_pauses(p_company) then out := out || jsonb_build_object(''held'', true); end if;');
  perform public.w85_patch('public.notif_cat(text)'::regprocedure, 'when ''lga'' then ''myreq''', 'when ''lga'' then ''myreq'' when ''wkm'' then ''reminders'' when ''wkt'' then ''reminders'' when ''wkc'' then ''reminders'' when ''wkl'' then ''reminders'' when ''wka'' then ''reminders''');
end $$;
drop function public.w85_patch(regprocedure, text, text);

do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('work_log_save','work_log_delete','work_log_reply','work_task_progress','mywork','mywork_tasks','mywork_logs','work_seen','work_log_mark','work_replies_seen','work_task_save','work_task_state',
      'work_task_confirm','work_ask_set','deptwork','deptwork_people','deptwork_logs','deptwork_tasks','deptwork_task','deptwork_person','work_bell') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('work_file_guard','work_need','work_name','work_people','work_figs','work_sent','work_asked','work_files_of','work_like','work_task_may','work_push_due','work_emp_dept','work_expected','work_df') loop
    execute format('revoke all on function %s from public, anon, authenticated', f); end loop;
end $$;
grant execute on function public.work_push_due() to service_role;
notify pgrst, 'reload schema';
