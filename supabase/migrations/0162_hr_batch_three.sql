-- 0162 HR batch three (owner's list of free features): annual salary review, the 9-box talent grid, career paths, e-learning with a
-- quiz and certificate, the monthly leave provision, an overtime budget per department, and booking options on business trips.

-- ---------------- 1. annual salary review: a budget %, managers propose a % for their team (they never see amounts),
-- HR sees amounts, the owner or an admin approves, HR applies on the effective date (salary history keeps the reason) ----------------
create table if not exists public.salary_reviews (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  year int not null check (year between 2020 and 2100),
  title text not null check (length(btrim(title)) between 2 and 120),
  budget_pct numeric(5,2) not null default 0 check (budget_pct between 0 and 100),
  effective_on date not null,
  status text not null default 'open' check (status in ('open','approved','applied','cancelled')),
  created_by uuid default auth.uid(), approved_by uuid, approved_at timestamptz, applied_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists salary_reviews_co on public.salary_reviews(company_id, year);
create table if not exists public.salary_review_lines (
  review_id uuid not null references public.salary_reviews(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  cur_basic numeric(12,2) not null, pct numeric(6,2) not null default 0 check (pct between 0 and 100),
  new_basic numeric(12,2) not null, reason text check (reason is null or length(reason) <= 300),
  proposed_by uuid, proposed_at timestamptz,
  primary key (review_id, employee_id)
);
create index if not exists salary_review_lines_emp on public.salary_review_lines(employee_id);
create index if not exists salary_review_lines_co on public.salary_review_lines(company_id);
alter table public.salary_reviews enable row level security;
alter table public.salary_review_lines enable row level security;
revoke all on public.salary_reviews, public.salary_review_lines from anon;
grant select on public.salary_reviews, public.salary_review_lines to authenticated;
drop policy if exists srv_read on public.salary_reviews;
create policy srv_read on public.salary_reviews for select using (public.has_role(company_id, array['owner','admin','hr','finance']) or public.fin_can(company_id, 'hr_pay'));
drop policy if exists srl_read on public.salary_review_lines;
create policy srl_read on public.salary_review_lines for select using (public.emp_branch_ok(company_id, employee_id) and (public.has_role(company_id, array['owner','admin','hr','finance']) or public.fin_can(company_id, 'hr_pay')));

create or replace function public.review_create(p_company uuid, p_year int, p_title text, p_budget_pct numeric, p_effective date) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if p_effective is null then raise exception 'حدد تاريخ سريان الزيادات' using errcode = '22023'; end if;
  insert into public.salary_reviews(company_id, year, title, budget_pct, effective_on) values (p_company, p_year, btrim(p_title), coalesce(p_budget_pct, 0), p_effective) returning id into v;
  insert into public.salary_review_lines(review_id, employee_id, company_id, cur_basic, new_basic)
    select v, e.id, p_company, e.basic, e.basic from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= current_date);
  return v;
end $$;

-- a manager (for his direct reports) or HR sets the % for one employee
create or replace function public.review_propose(p_review uuid, p_emp uuid, p_pct numeric, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.salary_reviews; me uuid; l public.salary_review_lines;
begin
  select * into r from public.salary_reviews where id = p_review;
  if not found then raise exception 'المراجعة غير موجودة' using errcode = 'P0002'; end if;
  me := public.my_employee(r.company_id);
  if not (public.has_role(r.company_id, array['owner','admin','hr']) or (me is not null and me <> p_emp and exists(select 1 from public.employees where id = p_emp and manager_id = me))) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'open' then raise exception 'المراجعة مغلقة للاقتراحات' using errcode = '22023'; end if;
  if coalesce(p_pct, -1) < 0 or p_pct > 100 then raise exception 'النسبة بين 0 و100' using errcode = '22023'; end if;
  select * into l from public.salary_review_lines where review_id = p_review and employee_id = p_emp;
  if not found then raise exception 'الموظف ليس في هذه المراجعة' using errcode = 'P0002'; end if;
  update public.salary_review_lines set pct = round(p_pct, 2), new_basic = round(l.cur_basic * (1 + p_pct / 100), 2), reason = nullif(btrim(coalesce(p_reason, '')), ''),
    proposed_by = (select auth.uid()), proposed_at = now() where review_id = p_review and employee_id = p_emp;
end $$;

-- what a manager sees: his team and the % proposed, never the salaries
create or replace function public.review_my_team(p_review uuid) returns table(employee_id uuid, name text, name_en text, job text, pct numeric, reason text)
language plpgsql stable security definer set search_path = public as $$
declare r public.salary_reviews; me uuid;
begin
  select * into r from public.salary_reviews where id = p_review;
  if not found or not public.is_member(r.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  me := public.my_employee(r.company_id);
  return query select l.employee_id, e.full_name, e.full_name_en, e.job_title, l.pct, l.reason from public.salary_review_lines l join public.employees e on e.id = l.employee_id
    where l.review_id = p_review and me is not null and e.manager_id = me order by e.full_name;
end $$;
-- the open reviews a manager can propose in
create or replace function public.reviews_open_for_me(p_company uuid) returns table(id uuid, title text, year int, effective_on date, team int)
language plpgsql stable security definer set search_path = public as $$
declare me uuid;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  me := public.my_employee(p_company);
  return query select r.id, r.title, r.year, r.effective_on, (select count(*)::int from public.salary_review_lines l join public.employees e on e.id = l.employee_id where l.review_id = r.id and e.manager_id = me)
    from public.salary_reviews r where r.company_id = p_company and r.status = 'open' and me is not null
     and exists(select 1 from public.salary_review_lines l join public.employees e on e.id = l.employee_id where l.review_id = r.id and e.manager_id = me);
end $$;

create or replace function public.review_summary(p_review uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r public.salary_reviews; cur numeric; nw numeric;
begin
  select * into r from public.salary_reviews where id = p_review;
  if not found or not (public.has_role(r.company_id, array['owner','admin','hr','finance']) or public.fin_can(r.company_id, 'hr_pay')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select coalesce(sum(cur_basic), 0), coalesce(sum(new_basic), 0) into cur, nw from public.salary_review_lines where review_id = p_review;
  return jsonb_build_object('current', cur, 'proposed', nw, 'increase', nw - cur, 'pct', case when cur > 0 then round((nw - cur) / cur * 100, 2) else 0 end,
    'budget_pct', r.budget_pct, 'budget_amount', round(cur * r.budget_pct / 100, 2), 'over', cur > 0 and (nw - cur) > cur * r.budget_pct / 100 + 0.005,
    'people', (select count(*) from public.salary_review_lines where review_id = p_review and pct > 0));
end $$;

create or replace function public.review_approve(p_review uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r public.salary_reviews;
begin
  select * into r from public.salary_reviews where id = p_review for update;
  if not found then raise exception 'المراجعة غير موجودة' using errcode = 'P0002'; end if;
  perform public.require_role(r.company_id, array['owner','admin']);
  if r.status <> 'open' then raise exception 'المراجعة ليست مفتوحة' using errcode = '22023'; end if;
  update public.salary_reviews set status = 'approved', approved_by = (select auth.uid()), approved_at = now() where id = p_review;
end $$;

create or replace function public.review_apply(p_review uuid) returns int
language plpgsql security definer set search_path = public as $$
declare r public.salary_reviews; l record; n int := 0;
begin
  select * into r from public.salary_reviews where id = p_review for update;
  if not found then raise exception 'المراجعة غير موجودة' using errcode = 'P0002'; end if;
  perform public.require_role(r.company_id, array['owner','admin','hr']);
  if r.status <> 'approved' then raise exception 'تُطبّق المراجعة بعد اعتمادها' using errcode = '22023'; end if;
  if r.effective_on > current_date then raise exception 'تُطبّق الزيادات في تاريخ سريانها أو بعده' using errcode = '22023'; end if;
  for l in select sl.*, e.basic from public.salary_review_lines sl join public.employees e on e.id = sl.employee_id
            where sl.review_id = p_review and sl.new_basic > sl.cur_basic and (e.end_date is null or e.end_date >= current_date) loop
    perform set_config('waad.sal_on', greatest(r.effective_on, (select hire_date from public.employees where id = l.employee_id))::text, true);
    perform set_config('waad.sal_reason', 'مراجعة الرواتب السنوية ' || r.year || ' (' || l.pct || '%)', true);
    update public.employees set basic = l.new_basic where id = l.employee_id;
    perform public.payroll_recalc_emp(l.employee_id);
    n := n + 1;
  end loop;
  perform set_config('waad.sal_on', '', true); perform set_config('waad.sal_reason', '', true);
  update public.salary_reviews set status = 'applied', applied_at = now() where id = p_review;
  return n;
end $$;

-- ---------------- 2. the 9-box grid: performance × potential (1 low … 3 high) per year, by HR or the direct manager; confidential ----------------
create table if not exists public.talent_grid (
  employee_id uuid not null references public.employees(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  period text not null check (period ~ '^\d{4}$'),
  performance int not null check (performance between 1 and 3),
  potential int not null check (potential between 1 and 3),
  note text check (note is null or length(note) <= 500),
  assessed_by uuid default auth.uid(), assessed_at timestamptz not null default now(),
  primary key (employee_id, period)
);
create index if not exists talent_grid_co on public.talent_grid(company_id, period);
alter table public.talent_grid enable row level security;
revoke all on public.talent_grid from anon;
grant select on public.talent_grid to authenticated;
drop policy if exists tg_read on public.talent_grid;
create policy tg_read on public.talent_grid for select using (public.emp_branch_ok(company_id, employee_id) and (public.has_role(company_id, array['owner','admin','hr']) or public.fin_can(company_id, 'hr_emp')
  or exists(select 1 from public.employees e where e.id = employee_id and e.manager_id = public.my_employee(company_id) and employee_id <> public.my_employee(company_id))));
create or replace function public.grid_set(p_company uuid, p_emp uuid, p_period text, p_perf int, p_pot int, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company);
begin
  if not exists(select 1 from public.employees where id = p_emp and company_id = p_company) then raise exception 'الموظف غير موجود' using errcode = 'P0002'; end if;
  if not (public.has_role(p_company, array['owner','admin','hr']) or (me is not null and me <> p_emp and exists(select 1 from public.employees where id = p_emp and manager_id = me))) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.talent_grid(employee_id, company_id, period, performance, potential, note) values (p_emp, p_company, p_period, p_perf, p_pot, nullif(btrim(coalesce(p_note, '')), ''))
    on conflict (employee_id, period) do update set performance = excluded.performance, potential = excluded.potential, note = excluded.note, assessed_by = (select auth.uid()), assessed_at = now();
end $$;

-- ---------------- 3. career paths: from one job description to the next, with years and requirements; everyone reads them ----------------
create table if not exists public.career_paths (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  from_jd uuid not null references public.job_descriptions(id) on delete cascade,
  to_jd uuid not null references public.job_descriptions(id) on delete cascade,
  min_years numeric(4,1) not null default 0 check (min_years between 0 and 40),
  requirements text check (requirements is null or length(requirements) <= 1000),
  check (from_jd <> to_jd), unique (from_jd, to_jd)
);
create index if not exists career_paths_co on public.career_paths(company_id);
create index if not exists career_paths_to on public.career_paths(to_jd);
alter table public.career_paths enable row level security;
revoke all on public.career_paths from anon;
grant select, insert, update, delete on public.career_paths to authenticated;
drop policy if exists cp_read on public.career_paths;
create policy cp_read on public.career_paths for select using (public.is_member(company_id));
drop policy if exists cp_write on public.career_paths;
create policy cp_write on public.career_paths for all using (public.has_role(company_id, array['owner','admin','hr']))
  with check (public.has_role(company_id, array['owner','admin','hr']) and exists(select 1 from public.job_descriptions j where j.id = from_jd and j.company_id = career_paths.company_id)
    and exists(select 1 from public.job_descriptions j where j.id = to_jd and j.company_id = career_paths.company_id));

-- ---------------- 4. e-learning: courses with a lesson (text and a link), a quiz whose answers stay on the server, assignment, a certificate ----------------
create table if not exists public.courses (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(btrim(title)) between 2 and 150),
  lesson text check (lesson is null or length(lesson) <= 20000),
  link text check (link is null or link ~ '^https://'),
  pass_pct int not null default 80 check (pass_pct between 1 and 100),
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create index if not exists courses_co on public.courses(company_id);
create table if not exists public.course_questions (
  id uuid primary key default gen_random_uuid(),
  course_id uuid not null references public.courses(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  q text not null check (length(btrim(q)) between 3 and 500),
  options jsonb not null check (jsonb_typeof(options) = 'array' and jsonb_array_length(options) between 2 and 6),
  sort int not null default 0
);
create index if not exists course_questions_c on public.course_questions(course_id);
create index if not exists course_questions_co on public.course_questions(company_id);
create table if not exists public.course_keys (   -- the right answers: no direct access, only course_submit reads them
  question_id uuid primary key references public.course_questions(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  answer int not null check (answer >= 0)
);
create index if not exists course_keys_co on public.course_keys(company_id);
create table if not exists public.course_assignments (
  course_id uuid not null references public.courses(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  due_on date, assigned_at timestamptz not null default now(),
  primary key (course_id, employee_id)
);
create index if not exists course_assign_emp on public.course_assignments(employee_id);
create index if not exists course_assign_co on public.course_assignments(company_id);
create table if not exists public.course_attempts (
  id uuid primary key default gen_random_uuid(),
  course_id uuid not null references public.courses(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  score int not null, total int not null, passed boolean not null, taken_at timestamptz not null default now()
);
create index if not exists course_attempts_ce on public.course_attempts(course_id, employee_id);
create index if not exists course_attempts_emp on public.course_attempts(employee_id);
create index if not exists course_attempts_co on public.course_attempts(company_id);
alter table public.courses enable row level security;
alter table public.course_questions enable row level security;
alter table public.course_keys enable row level security;
alter table public.course_assignments enable row level security;
alter table public.course_attempts enable row level security;
revoke all on public.courses, public.course_questions, public.course_keys, public.course_assignments, public.course_attempts from anon;
revoke all on public.course_keys from authenticated;
grant select on public.courses, public.course_questions, public.course_assignments, public.course_attempts to authenticated;
drop policy if exists crs_read on public.courses;
create policy crs_read on public.courses for select using (public.is_member(company_id));
drop policy if exists crq_read on public.course_questions;
create policy crq_read on public.course_questions for select using (public.is_member(company_id));
drop policy if exists cra_read on public.course_assignments;
create policy cra_read on public.course_assignments for select using (public.has_role(company_id, array['owner','admin','hr']) or public.fin_can(company_id, 'hr_train') or employee_id = public.my_employee(company_id));
drop policy if exists crt_read on public.course_attempts;
create policy crt_read on public.course_attempts for select using (public.has_role(company_id, array['owner','admin','hr']) or public.fin_can(company_id, 'hr_train') or employee_id = public.my_employee(company_id));

create or replace function public.course_can(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_train'), false) $$;
create or replace function public.course_save(p_company uuid, p_id uuid, p_title text, p_lesson text, p_link text, p_pass int, p_active boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := p_id;
begin
  if not public.course_can(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if v is null then insert into public.courses(company_id, title, lesson, link, pass_pct, active) values (p_company, btrim(p_title), nullif(p_lesson, ''), nullif(btrim(coalesce(p_link, '')), ''), coalesce(p_pass, 80), coalesce(p_active, true)) returning id into v;
  else update public.courses set title = btrim(p_title), lesson = nullif(p_lesson, ''), link = nullif(btrim(coalesce(p_link, '')), ''), pass_pct = coalesce(p_pass, 80), active = coalesce(p_active, true)
       where id = v and company_id = p_company;
       if not found then raise exception 'الدورة غير موجودة' using errcode = 'P0002'; end if; end if;
  return v;
end $$;
-- the quiz is replaced as a whole: [{q, options: [..], answer: index}]
create or replace function public.course_quiz_set(p_course uuid, p_items jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare c public.courses; x jsonb; qid uuid; n int := 0;
begin
  select * into c from public.courses where id = p_course;
  if not found or not public.course_can(c.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) > 50 then raise exception 'الأسئلة قائمة حتى 50 سؤالا' using errcode = '22023'; end if;
  delete from public.course_questions where course_id = p_course;
  for x in select * from jsonb_array_elements(p_items) loop
    if (x->>'answer')::int is null or (x->>'answer')::int < 0 or (x->>'answer')::int >= jsonb_array_length(x->'options') then raise exception 'حدد الإجابة الصحيحة لكل سؤال' using errcode = '22023'; end if;
    insert into public.course_questions(course_id, company_id, q, options, sort) values (p_course, c.company_id, btrim(x->>'q'), x->'options', n) returning id into qid;
    insert into public.course_keys(question_id, company_id, answer) values (qid, c.company_id, (x->>'answer')::int);
    n := n + 1;
  end loop;
  return n;
end $$;
-- HR reads the answers back to edit the quiz
create or replace function public.course_quiz_get(p_course uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c public.courses;
begin
  select * into c from public.courses where id = p_course;
  if not found or not public.course_can(c.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('q', q.q, 'options', q.options, 'answer', k.answer) order by q.sort) from public.course_questions q join public.course_keys k on k.question_id = q.id where q.course_id = p_course), '[]');
end $$;
create or replace function public.course_assign(p_course uuid, p_emps uuid[], p_due date) returns int
language plpgsql security definer set search_path = public as $$
declare c public.courses; n int;
begin
  select * into c from public.courses where id = p_course;
  if not found or not public.course_can(c.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.course_assignments(course_id, employee_id, company_id, due_on)
    select p_course, e.id, c.company_id, p_due from public.employees e where e.company_id = c.company_id and (e.end_date is null or e.end_date >= current_date)
      and (p_emps is null or cardinality(p_emps) = 0 or e.id = any(p_emps))
  on conflict (course_id, employee_id) do update set due_on = excluded.due_on;
  get diagnostics n = row_count; return n;
end $$;
-- the employee answers; the server marks it
create or replace function public.course_submit(p_course uuid, p_answers jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.courses; me uuid; tot int; ok int; pass boolean;
begin
  select * into c from public.courses where id = p_course and active;
  if not found or not public.is_member(c.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  me := public.my_employee(c.company_id); if me is null then raise exception 'حسابك غير مربوط بسجل موظف' using errcode = '42501'; end if;
  select count(*), count(*) filter (where (p_answers->>q.id::text)::int = k.answer) into tot, ok from public.course_questions q join public.course_keys k on k.question_id = q.id where q.course_id = p_course;
  if tot = 0 then raise exception 'لا توجد أسئلة في هذه الدورة' using errcode = '22023'; end if;
  pass := ok * 100 >= c.pass_pct * tot;
  insert into public.course_attempts(course_id, employee_id, company_id, score, total, passed) values (p_course, me, c.company_id, ok, tot, pass);
  return jsonb_build_object('score', ok, 'total', tot, 'passed', pass, 'pass_pct', c.pass_pct);
end $$;

-- ---------------- 5. leave provision: unused annual leave × daily wage (gross ÷ 30), booked monthly against 2510 ----------------
create or replace function public.ensure_hr5_accounts(p_company uuid) returns void language sql security definer set search_path = public as $$
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header) values
    (p_company, '2510', 'مخصص الإجازات المستحقة', 'Accrued leave provision', 'liab', '2000', false),
    (p_company, '5215', 'مصروف الإجازات السنوية', 'Annual leave expense', 'exp', '5000', false)
  on conflict do nothing;
$$;
alter table public.journal_entries drop constraint if exists journal_entries_source_check;
alter table public.journal_entries add constraint journal_entries_source_check check (source in ('manual','reversal','sales','purchase','receipt','payment',
  'stock','payroll','payroll_pay','advance','expense','opening','sales_return','purchase_return','asset','depreciation','cheque','closing','petty','trip','vehicle',
  'prepaid','bank','loan','guarantee','zakat','project','pos','production','landed','deferred','wht','fx','allocation','loyalty','leave_prov'));

create or replace function public.leave_provision_preview(p_company uuid, p_as_of date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare rows jsonb; tot numeric; booked numeric;
begin
  if not (public.has_role(p_company, array['owner','admin','finance']) or public.fin_can(p_company, 'je')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('emp', x.id, 'name', x.full_name, 'days', x.days, 'daily', x.daily, 'amount', round(x.days * x.daily, 2)) order by x.full_name), '[]'), coalesce(sum(round(x.days * x.daily, 2)), 0)
    into rows, tot
    from (select e.id, e.full_name, greatest(coalesce((select b.balance from public.annual_leave_balance(e.id, p_as_of) b), 0), 0) days, round((e.basic + e.housing + e.transport) / 30, 2) daily
            from public.employees e where e.company_id = p_company and e.hire_date <= p_as_of and (e.end_date is null or e.end_date >= p_as_of)) x;
  booked := coalesce(public.account_balance(p_company, '2510', p_as_of), 0);
  return jsonb_build_object('rows', rows, 'total', tot, 'booked', -booked, 'adjust', tot + booked);
end $$;
create or replace function public.leave_provision_post(p_company uuid, p_as_of date) returns uuid
language plpgsql security definer set search_path = public as $$
declare p jsonb; d numeric;
begin
  if not (public.has_role(p_company, array['owner','admin','finance']) or public.fin_can(p_company, 'je')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.ensure_hr5_accounts(p_company);
  p := public.leave_provision_preview(p_company, p_as_of); d := round((p->>'adjust')::numeric, 2);
  if abs(d) < 0.01 then raise exception 'المخصص مطابق ولا يحتاج قيدا' using errcode = '22023'; end if;
  return public.post_journal(p_company, p_as_of, 'مخصص الإجازات السنوية حتى ' || p_as_of, 'leave_prov', null,
    case when d > 0 then jsonb_build_array(jsonb_build_object('a', '5215', 'd', d), jsonb_build_object('a', '2510', 'c', d))
         else jsonb_build_array(jsonb_build_object('a', '2510', 'd', -d), jsonb_build_object('a', '5215', 'c', -d)) end);
end $$;

-- ---------------- 6. overtime budget: hours per department and month; used = approved overtime in attendance ----------------
create table if not exists public.ot_budgets (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  department_id uuid references public.departments(id) on delete cascade,
  month date not null check (extract(day from month) = 1),
  hours numeric(8,1) not null check (hours >= 0)
);
create unique index if not exists ot_budgets_one on public.ot_budgets(company_id, coalesce(department_id, '00000000-0000-0000-0000-000000000000'::uuid), month);
create index if not exists ot_budgets_dept on public.ot_budgets(department_id);
alter table public.ot_budgets enable row level security;
revoke all on public.ot_budgets from anon;
grant select on public.ot_budgets to authenticated;
drop policy if exists otb_read on public.ot_budgets;
create policy otb_read on public.ot_budgets for select using (public.has_role(company_id, array['owner','admin','hr','finance']) or public.fin_can(company_id, 'hr_att'));
create or replace function public.ot_budget_set(p_company uuid, p_dept uuid, p_month date, p_hours numeric) returns void
language plpgsql security definer set search_path = public as $$
declare m date := date_trunc('month', p_month)::date;
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if p_dept is not null and not exists(select 1 from public.departments where id = p_dept and company_id = p_company) then raise exception 'القسم غير موجود' using errcode = 'P0002'; end if;
  delete from public.ot_budgets where company_id = p_company and department_id is not distinct from p_dept and month = m;
  if coalesce(p_hours, 0) > 0 then insert into public.ot_budgets(company_id, department_id, month, hours) values (p_company, p_dept, m, p_hours); end if;
end $$;
create or replace function public.ot_budget_status(p_company uuid, p_month date) returns table(department_id uuid, department text, budget numeric, used numeric, pending numeric)
language plpgsql stable security definer set search_path = public as $$
declare m date := date_trunc('month', p_month)::date;
begin
  if not (public.has_role(p_company, array['owner','admin','hr','finance','manager']) or public.fin_can(p_company, 'hr_att')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  with u as (select e.department_id d, sum(a.ot_min) / 60.0 h from public.attendance a join public.employees e on e.id = a.employee_id
              where a.company_id = p_company and a.day >= m and a.day < (m + interval '1 month') group by 1),
       pn as (select e.department_id d, sum(coalesce((r.payload->>'hours')::numeric, 0)) h from public.requests r join public.employees e on e.id = r.employee_id
              where r.company_id = p_company and r.kind = 'overtime' and r.status = 'pending' and r.from_date >= m and r.from_date < (m + interval '1 month') group by 1)
  select b.department_id, coalesce(dp.name, 'كل المنشأة'), b.hours,
         round(coalesce(case when b.department_id is null then (select sum(h) from u) else (select h from u where u.d = b.department_id) end, 0), 1),
         round(coalesce(case when b.department_id is null then (select sum(h) from pn) else (select h from pn where pn.d = b.department_id) end, 0), 1)
    from public.ot_budgets b left join public.departments dp on dp.id = b.department_id
   where b.company_id = p_company and b.month = m order by dp.name nulls first;
end $$;

-- ---------------- 7. business trip booking options: flights / hotels / cars with price, one chosen per kind ----------------
create table if not exists public.trip_options (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  request_id uuid not null references public.requests(id) on delete cascade,
  kind text not null check (kind in ('flight','hotel','car','other')),
  vendor text not null check (length(btrim(vendor)) between 2 and 120),
  details text check (details is null or length(details) <= 500),
  price numeric(12,2) not null check (price >= 0),
  chosen boolean not null default false,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists trip_options_req on public.trip_options(request_id);
create index if not exists trip_options_co on public.trip_options(company_id);
alter table public.trip_options enable row level security;
revoke all on public.trip_options from anon;
grant select on public.trip_options to authenticated;
-- whoever can read the trip request reads its options (the request's own rules decide)
drop policy if exists tro_read on public.trip_options;
create policy tro_read on public.trip_options for select using (exists(select 1 from public.requests r where r.id = request_id));
create or replace function public.trip_option_can(p_request uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select r.kind = 'trip' and (r.employee_id = public.my_employee(r.company_id) or public.has_role(r.company_id, array['owner','admin','hr','finance']) or public.fin_can(r.company_id, 'je'))
    from public.requests r where r.id = p_request), false) $$;
create or replace function public.trip_option_add(p_request uuid, p_kind text, p_vendor text, p_details text, p_price numeric) returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.requests; v uuid;
begin
  select * into r from public.requests where id = p_request;
  if not found or not public.trip_option_can(p_request) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status not in ('pending','approved') then raise exception 'الطلب مغلق' using errcode = '22023'; end if;
  insert into public.trip_options(company_id, request_id, kind, vendor, details, price) values (r.company_id, p_request, p_kind, btrim(p_vendor), nullif(btrim(coalesce(p_details, '')), ''), p_price) returning id into v;
  return v;
end $$;
create or replace function public.trip_option_choose(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o public.trip_options;
begin
  select * into o from public.trip_options where id = p_id;
  if not found then raise exception 'الخيار غير موجود' using errcode = 'P0002'; end if;
  if not (public.has_role(o.company_id, array['owner','admin','hr','finance']) or public.fin_can(o.company_id, 'je')) then raise exception 'يختار الحجز الموارد البشرية أو المالية' using errcode = '42501'; end if;
  update public.trip_options set chosen = (id = p_id) where request_id = o.request_id and kind = o.kind;
end $$;
create or replace function public.trip_option_del(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o public.trip_options;
begin
  select * into o from public.trip_options where id = p_id;
  if not found or not public.trip_option_can(o.request_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.chosen then raise exception 'لا يُحذف الخيار المختار' using errcode = '22023'; end if;
  delete from public.trip_options where id = p_id;
end $$;

-- ---------------- grants ----------------
revoke all on function public.review_create(uuid, int, text, numeric, date), public.review_propose(uuid, uuid, numeric, text), public.review_my_team(uuid), public.reviews_open_for_me(uuid),
  public.review_summary(uuid), public.review_approve(uuid), public.review_apply(uuid), public.grid_set(uuid, uuid, text, int, int, text),
  public.course_save(uuid, uuid, text, text, text, int, boolean), public.course_quiz_set(uuid, jsonb), public.course_quiz_get(uuid), public.course_assign(uuid, uuid[], date), public.course_submit(uuid, jsonb),
  public.leave_provision_preview(uuid, date), public.leave_provision_post(uuid, date), public.ot_budget_set(uuid, uuid, date, numeric), public.ot_budget_status(uuid, date),
  public.trip_option_add(uuid, text, text, text, numeric), public.trip_option_choose(uuid), public.trip_option_del(uuid) from public, anon;
grant execute on function public.review_create(uuid, int, text, numeric, date), public.review_propose(uuid, uuid, numeric, text), public.review_my_team(uuid), public.reviews_open_for_me(uuid),
  public.review_summary(uuid), public.review_approve(uuid), public.review_apply(uuid), public.grid_set(uuid, uuid, text, int, int, text),
  public.course_save(uuid, uuid, text, text, text, int, boolean), public.course_quiz_set(uuid, jsonb), public.course_quiz_get(uuid), public.course_assign(uuid, uuid[], date), public.course_submit(uuid, jsonb),
  public.leave_provision_preview(uuid, date), public.leave_provision_post(uuid, date), public.ot_budget_set(uuid, uuid, date, numeric), public.ot_budget_status(uuid, date),
  public.trip_option_add(uuid, text, text, text, numeric), public.trip_option_choose(uuid), public.trip_option_del(uuid) to authenticated;
revoke all on function public.course_can(uuid), public.trip_option_can(uuid), public.ensure_hr5_accounts(uuid) from public, anon, authenticated;
notify pgrst, 'reload schema';
