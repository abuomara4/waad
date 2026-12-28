-- 0394: internal vacancies and the career path (2026-12-28).
-- 1. HR offers an opening to the employees («متاحة للموظفين»), with a last day for them, and may keep it off the public careers page until a day
--    passes. An employee applies from his own page; his application is a row of candidates with internal_emp (employee_id stays the person hired from it).
--    He reads his own application's state in plain words only: never the stage's name, a score, a note or another applicant.
-- 2. An internal candidate is never hired as a new employee: HR raises the existing transfer / promotion request (kind «move»), its approval applies
--    the change to his file and closes the application.
-- 3. The career path: the steps between job descriptions (career_paths, 0162) in months, and what an employee meets and misses for each step.

-- ================= 1. internal vacancies =================
alter table public.job_openings add column if not exists internal boolean not null default false;
alter table public.job_openings add column if not exists internal_until date;
alter table public.job_openings add column if not exists internal_only_until date;
do $$ begin
  if not exists(select 1 from pg_constraint where conrelid = 'public.job_openings'::regclass and conname = 'job_openings_internal_only_check') then
    alter table public.job_openings add constraint job_openings_internal_only_check check (internal_only_until is null or internal);
  end if;
end $$;
create index if not exists job_openings_internal on public.job_openings(company_id) where internal and status = 'open';

alter table public.candidates add column if not exists internal_emp uuid references public.employees(id) on delete set null;
alter table public.candidates add column if not exists internal_request uuid references public.requests(id) on delete set null;
alter table public.candidates add column if not exists internal_withdrawn_at timestamptz;
create unique index if not exists candidates_internal_one on public.candidates(opening_id, internal_emp) where internal_emp is not null;
create index if not exists candidates_internal_emp on public.candidates(internal_emp) where internal_emp is not null;
create index if not exists candidates_internal_request on public.candidates(internal_request) where internal_request is not null;

-- who applied from inside is written by the functions below only: a candidate cannot be turned into an employee's application, or out of it, by hand
create or replace function public.candidate_internal_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if coalesce(current_setting('waad.internal', true), '') = 'on' then return new; end if;
  if tg_op = 'INSERT' then
    if new.internal_emp is not null or new.internal_request is not null or new.internal_withdrawn_at is not null then raise exception 'التقديم الداخلي يتم من صفحة الموظف' using errcode = '42501'; end if;
    return new;
  end if;
  if new.internal_emp is distinct from old.internal_emp and not (new.internal_emp is null and not exists(select 1 from public.employees where id = old.internal_emp))
     or new.internal_request is distinct from old.internal_request and not (new.internal_request is null and not exists(select 1 from public.requests where id = old.internal_request))
     or new.internal_withdrawn_at is distinct from old.internal_withdrawn_at then
    raise exception 'التقديم الداخلي لا يُعدّل يدويا' using errcode = '42501'; end if;
  if old.internal_withdrawn_at is not null and new.stage is distinct from old.stage then raise exception 'سحب الموظف طلبه: يعود إن تقدّم من جديد'; end if;
  return new;
end $$;
revoke all on function public.candidate_internal_guard() from public, anon, authenticated;
create or replace trigger candidates_internal_guard before insert or update on public.candidates for each row execute function public.candidate_internal_guard();

-- shown to the public: ticked, open, and past the days kept for the employees
create or replace function public.opening_public(o public.job_openings) returns boolean language sql stable set search_path = public as $$
  select coalesce(o.public and o.status = 'open' and (o.internal_only_until is null or o.internal_only_until < public.riyadh_today()), false) $$;
create or replace function public.opening_internal(o public.job_openings) returns boolean language sql stable set search_path = public as $$
  select coalesce(o.internal and o.status = 'open' and (o.internal_until is null or o.internal_until >= public.riyadh_today()), false) $$;
revoke all on function public.opening_public(public.job_openings), public.opening_internal(public.job_openings) from public, anon, authenticated;

create or replace function pg_temp.p94(p_fn text, p_old text, p_new text) returns void language plpgsql as $$
declare d text; o oid;
begin
  select oid into strict o from pg_proc where pronamespace = 'public'::regnamespace and proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_new in d) > 0 then return; end if;                              -- applied before
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> 1 then raise exception '0394: % does not hold once: %', p_fn, left(p_old, 140); end if;
  execute replace(d, p_old, p_new);
end $$;
select pg_temp.p94('careers_view', $a$where o.company_id = c.id and o.public and o.status = 'open'$a$, $n$where o.company_id = c.id and public.opening_public(o)$n$);
select pg_temp.p94('careers_apply', $a$select * into o from public.job_openings where id = p_opening and company_id = c.id and public and status = 'open';$a$,
  $n$select * into o from public.job_openings jo where jo.id = p_opening and jo.company_id = c.id and public.opening_public(jo);$n$);
select pg_temp.p94('job_share', $a$'live', o.public and o.status = 'open'$a$, $n$'live', public.opening_public(o), 'internal_only_until', o.internal_only_until$n$);
-- the time and the cost of hiring are about people hired from outside
select pg_temp.p94('hr_analytics_plus', $a$join public.employees em on em.id = c.employee_id$a$, $n$join public.employees em on em.id = c.employee_id and c.internal_emp is null$n$);
-- an employee is never hired as a second employee
select pg_temp.p94('hire_candidate', $a$select * into o from public.job_openings where id = c.opening_id;$a$,
  $n$if c.internal_emp is not null then raise exception 'هذا المرشح موظف حالي، فلا يُنشأ له سجل جديد. ارفع له «طلب نقل أو ترقية» من بطاقته'; end if;
  select * into o from public.job_openings where id = c.opening_id;$n$);

-- the caller's employee record, for a company whose HR module is on
create or replace function public.internal_me(p_company uuid) returns uuid language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company);
begin
  if me is null or not coalesce(public.module_on(p_company, 'hr'), false) or not exists(select 1 from public.employees e where e.id = me and (e.end_date is null or e.end_date >= public.riyadh_today())) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  return me;
end $$;
revoke all on function public.internal_me(uuid) from public, anon, authenticated;

-- the state in words the employee may read
create or replace function public.internal_state(c public.candidates) returns text language sql stable set search_path = public as $$
  select case when c.internal_withdrawn_at is not null then 'withdrawn' when c.stage = 'hired' then 'accepted' when c.stage = 'rejected' then 'declined'
              when c.stage = 'offer' then 'final' when c.stage = 'interview' then 'interview' when c.stage = 'screening' then 'review' else 'received' end $$;
revoke all on function public.internal_state(public.candidates) from public, anon, authenticated;

create or replace function public.internal_jobs(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.internal_me(p_company);
begin
  return jsonb_build_object(
    'jobs', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'title', o.title, 'title_en', o.title_en, 'dept', d.name, 'dept_en', d.name_en, 'positions', o.positions, 'description', o.description,
          'requirements', o.requirements, 'until', o.internal_until, 'at', o.created_at,
          'applied', exists(select 1 from public.candidates c where c.opening_id = o.id and c.internal_emp = me and c.internal_withdrawn_at is null)) order by o.created_at desc)
        from public.job_openings o left join public.departments d on d.id = o.department_id where o.company_id = p_company and public.opening_internal(o)), '[]'::jsonb),
    'mine', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'opening', o.id, 'title', o.title, 'title_en', o.title_en, 'dept', d.name, 'dept_en', d.name_en, 'at', c.created_at,
          'state', public.internal_state(c), 'closed', o.status = 'closed',
          'interview', case when c.stage = 'interview' and c.internal_withdrawn_at is null and c.interview_at is not null then jsonb_build_object('at', c.interview_at, 'type', c.interview_type, 'place', c.interview_place, 'link', c.interview_link) end,
          'files', (select count(*) from public.candidate_files f where f.candidate_id = c.id and f.uploaded_by = (select auth.uid())),
          'can_withdraw', c.stage not in ('hired', 'rejected') and not exists(select 1 from public.requests q where q.id = c.internal_request and q.status in ('pending', 'approved'))) order by c.created_at desc)
        from public.candidates c join public.job_openings o on o.id = c.opening_id left join public.departments d on d.id = o.department_id
       where c.company_id = p_company and c.internal_emp = me), '[]'::jsonb));
end $$;

-- for the menu: openings he may still apply to, and his applications; null when he is not an employee here
create or replace function public.internal_jobs_count(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company);
begin
  if me is null or not coalesce(public.module_on(p_company, 'hr'), false) then return null; end if;
  return jsonb_build_object(
    'open', (select count(*) from public.job_openings o where o.company_id = p_company and public.opening_internal(o)),
    'fresh', (select count(*) from public.job_openings o where o.company_id = p_company and public.opening_internal(o) and o.created_at > now() - interval '14 days'
                 and not exists(select 1 from public.candidates c where c.opening_id = o.id and c.internal_emp = me)),
    'mine', (select count(*) from public.candidates c where c.internal_emp = me and c.company_id = p_company));
end $$;

create or replace function public.internal_apply(p_company uuid, p_opening uuid, p_note text, p_file_name text default null, p_mime text default null, p_data text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare me uuid := public.internal_me(p_company); e public.employees; o public.job_openings; c public.candidates; cid uuid; nt text := public.hr4_txt(p_note, 1500);
begin
  select * into o from public.job_openings jo where jo.id = p_opening and jo.company_id = p_company and public.opening_internal(jo) for share;
  if o.id is null then raise exception 'الوظيفة غير متاحة للموظفين الآن'; end if;
  if p_data is not null and (length(p_data) > 4200000 or coalesce(p_mime, '') not in ('application/pdf', 'image/jpeg', 'image/png',
       'application/msword', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document')) then raise exception 'المرفق PDF أو Word أو صورة، حتى 3 ميجابايت'; end if;
  select * into e from public.employees where id = me;
  select * into c from public.candidates where opening_id = o.id and internal_emp = me for update;
  if c.id is not null and c.internal_withdrawn_at is null then raise exception 'سبق أن تقدّمت لهذه الوظيفة'; end if;
  perform set_config('waad.internal', 'on', true);
  if c.id is not null then
    update public.candidates set stage = 'applied', internal_withdrawn_at = null, internal_request = null, notes = left(concat_ws(E'\n', notes, nt), 4000) where id = c.id;
    cid := c.id;
  else
    insert into public.candidates(company_id, opening_id, full_name, full_name_en, phone, email, is_saudi, gender, stage, notes, source, internal_emp)
    values (p_company, o.id, e.full_name, e.full_name_en, e.phone, e.email, e.is_saudi, e.gender, 'applied', nt, 'internal', me) returning id into cid;
  end if;
  perform set_config('waad.internal', '', true);
  if p_data is not null then
    insert into public.candidate_files(company_id, candidate_id, file_name, mime, size, data, uploaded_by)
    values (p_company, cid, left(coalesce(nullif(btrim(p_file_name), ''), 'cv'), 120), p_mime, (length(p_data)::bigint * 3 / 4)::int, p_data, (select auth.uid()));
  end if;
  return cid;
exception when unique_violation then raise exception 'سبق أن تقدّمت لهذه الوظيفة';
end $$;

create or replace function public.internal_withdraw(p_cand uuid) returns void language plpgsql security definer set search_path = public as $$
declare c public.candidates;
begin
  select * into c from public.candidates where id = p_cand and internal_emp in (select public.my_emp_ids()) for update;
  if c.id is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.internal_me(c.company_id);
  if c.internal_withdrawn_at is not null then raise exception 'سحبت هذا الطلب من قبل'; end if;
  if c.stage in ('hired', 'rejected') then raise exception 'انتهى النظر في هذا الطلب'; end if;
  if exists(select 1 from public.requests q where q.id = c.internal_request and q.status in ('pending', 'approved')) then raise exception 'رُفع طلب نقلك للاعتماد. راجع الموارد البشرية'; end if;
  perform set_config('waad.internal', 'on', true);
  update public.candidates set stage = 'rejected', internal_withdrawn_at = now() where id = c.id;
  perform set_config('waad.internal', '', true);
end $$;

-- ---- the internal candidate is accepted through the transfer / promotion request ----
-- the approved request: the file takes the opening's job description and its position when one is free, the application is accepted, a full opening closes
create or replace function public.internal_move_done(p_cand uuid) returns void language plpgsql security definer set search_path = public as $$
declare c public.candidates; o public.job_openings; r public.requests; hc int; held int; pos uuid;
begin
  select * into c from public.candidates where id = p_cand and internal_emp is not null and stage <> 'hired' for update;
  if c.id is null then return; end if;
  select * into o from public.job_openings where id = c.opening_id for update;
  select * into r from public.requests where id = c.internal_request;
  if o.position_id is not null then
    select headcount into hc from public.positions where id = o.position_id and status = 'active';
    select count(*) into held from public.employees x where x.position_id = o.position_id and x.id <> c.internal_emp and (x.end_date is null or x.end_date >= public.riyadh_today());
    if hc is not null and held < hc then pos := o.position_id; end if;
  end if;
  if o.jd_id is not null or pos is not null then
    perform set_config('waad.job_on', coalesce(r.from_date, public.riyadh_today())::text, true); perform set_config('waad.job_source', 'request', true); perform set_config('waad.move_ok', 'on', true);
    update public.employees set jd_id = coalesce(o.jd_id, jd_id), position_id = coalesce(pos, position_id) where id = c.internal_emp and (jd_id, position_id) is distinct from (coalesce(o.jd_id, jd_id), coalesce(pos, position_id));
    perform set_config('waad.job_on', '', true); perform set_config('waad.job_source', '', true); perform set_config('waad.move_ok', '', true);
  end if;
  perform set_config('waad.hiring', 'on', true);
  update public.candidates set stage = 'hired', employee_id = internal_emp where id = c.id;
  perform set_config('waad.hiring', '', true);
  if (select count(*) from public.candidates where opening_id = o.id and stage = 'hired') >= o.positions then update public.job_openings set status = 'closed' where id = o.id; end if;
end $$;
revoke all on function public.internal_move_done(uuid) from public, anon, authenticated;

create or replace function public.internal_move_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare k uuid;
begin
  for k in select id from public.candidates where internal_request = new.id loop perform public.internal_move_done(k); end loop;
  return null;
end $$;
revoke all on function public.internal_move_trg() from public, anon, authenticated;
create or replace trigger zz_internal_move after update of status on public.requests for each row
  when (new.kind = 'move' and new.status = 'approved' and old.status is distinct from 'approved') execute function public.internal_move_trg();

-- HR raises the request from the candidate's card: the same request_file as the employee's page, tied to the application
create or replace function public.internal_move(p_cand uuid, p_from date, p_payload jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare c public.candidates; rid uuid;
begin
  perform public.rec_scope_need('candidates', p_cand);   -- as the other functions of a candidate (0372)
  select * into c from public.candidates where id = p_cand for update;
  if c.id is null or not coalesce(public.has_role(c.company_id, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if c.internal_emp is null then raise exception 'هذا المرشح ليس موظفا حاليا'; end if;
  if not coalesce(public.hr4_emp_ok(c.company_id, c.internal_emp), false) then raise exception 'الموظف خارج فروعك' using errcode = '42501'; end if;
  if c.internal_withdrawn_at is not null then raise exception 'سحب الموظف طلبه'; end if;
  if c.stage in ('hired', 'rejected') then raise exception 'انتهى النظر في هذا الطلب'; end if;
  if exists(select 1 from public.requests q where q.id = c.internal_request and q.status = 'pending') then raise exception 'طلب النقل مرفوع وينتظر الاعتماد'; end if;
  if coalesce((select hire_checks_required from public.companies where id = c.company_id), false) and exists(select 1 from public.candidate_checks k where k.candidate_id = c.id and k.status in ('pending', 'failed')) then
    raise exception 'أكمل بنود التحقق قبل رفع الطلب'; end if;
  rid := public.request_file(c.company_id, c.internal_emp, 'move', p_from, p_payload, null);
  perform set_config('waad.internal', 'on', true);
  update public.candidates set stage = 'offer', internal_request = rid where id = c.id;
  perform set_config('waad.internal', '', true);
  if (select status from public.requests where id = rid) = 'approved' then perform public.internal_move_done(c.id); end if;   -- nobody left to approve it
  return rid;
end $$;

-- ================= 2. the career path =================
alter table public.career_paths add column if not exists min_months int check (min_months between 0 and 480);   -- the least months in the job; empty: min_years of 0162

create or replace function public.career_need(p public.career_paths) returns int language sql immutable set search_path = public as $$
  select coalesce(p.min_months, round(p.min_years * 12)::int) $$;
revoke all on function public.career_need(public.career_paths) from public, anon, authenticated;

-- HR saves one step or the whole reviewed draft
create or replace function public.career_save(p_company uuid, p_rows jsonb) returns int language plpgsql security definer set search_path = public as $$
declare x jsonb; f uuid; t uuid; m int; n int := 0; pid uuid;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'اختر خطوة واحدة على الأقل'; end if;
  if jsonb_array_length(p_rows) > 1000 then raise exception 'ألف خطوة في المرة حدا أعلى'; end if;
  for x in select * from jsonb_array_elements(p_rows) loop
    f := nullif(x->>'from_jd', '')::uuid; t := nullif(x->>'to_jd', '')::uuid; pid := nullif(x->>'id', '')::uuid;
    if coalesce(x->>'min_months', '') !~ '^[0-9]{1,3}$' then raise exception 'أقل مدة في الوظيفة عدد صحيح من الأشهر'; end if;
    m := (x->>'min_months')::int;
    if m > 480 then raise exception 'أقل مدة في الوظيفة لا تزيد على 480 شهرا'; end if;
    if f is null or t is null or f = t then raise exception 'اختر وظيفتين مختلفتين'; end if;
    if (select count(*) from public.job_descriptions where company_id = p_company and id in (f, t)) <> 2 then raise exception 'الوصف الوظيفي ليس من المنشأة'; end if;
    if pid is not null then
      if exists(select 1 from public.career_paths where from_jd = f and to_jd = t and id <> pid) then raise exception 'هذه الخطوة مسجلة من قبل'; end if;
      update public.career_paths set from_jd = f, to_jd = t, min_months = m, min_years = round(m / 12.0, 1), requirements = public.hr4_txt(x->>'note', 1000) where id = pid and company_id = p_company;
      if not found then raise exception 'المسار غير موجود'; end if;
    else
      insert into public.career_paths(company_id, from_jd, to_jd, min_months, min_years, requirements) values (p_company, f, t, m, round(m / 12.0, 1), public.hr4_txt(x->>'note', 1000))
      on conflict (from_jd, to_jd) do update set min_months = excluded.min_months, min_years = excluded.min_years, requirements = excluded.requirements;
    end if;
    n := n + 1;
  end loop;
  return n;
end $$;

-- since when each one is in his present job: the last change of the job description (or of the title, when no description was linked before it).
-- Linking a description for the first time is not a new job
create or replace function public.job_since(p_company uuid, p_emps uuid[]) returns table(emp uuid, since date) language sql stable security definer set search_path = public as $$
  with h as (select h.employee_id, h.effective_on, h.jd_id, h.job_title, lag(h.jd_id) over w pj, lag(h.job_title) over w pt, row_number() over w k
               from public.job_history h where h.company_id = p_company and (p_emps is null or h.employee_id = any(p_emps)) window w as (partition by h.employee_id order by h.effective_on, h.created_at)),
  ch as (select h.employee_id, max(h.effective_on) d from h where h.k > 1
           and case when h.jd_id is not null and h.pj is not null then h.jd_id <> h.pj else public.ar_key(coalesce(h.job_title, '')) <> public.ar_key(coalesce(h.pt, '')) end group by h.employee_id)
  select e.id, greatest(coalesce(ch.d, e.hire_date), e.hire_date) from public.employees e left join ch on ch.employee_id = e.id
   where e.company_id = p_company and (p_emps is null or e.id = any(p_emps)) $$;
revoke all on function public.job_since(uuid, uuid[]) from public, anon, authenticated;

-- one line per employee and next step: the same comparison as the competency matrix and pr_promotion (his level against the level the job asks)
create or replace function public.career_lines(p_company uuid, p_emps uuid[], p_path uuid default null)
returns table(emp uuid, path uuid, to_jd uuid, since date, months int, need int, comp_n int, comp_ok int, lic text, lic_ok boolean, ready boolean)
language plpgsql stable security definer set search_path = public set plan_cache_mode = force_custom_plan as $$   -- planned for the company asked about: 5,000 employees in a tenth of a second
#variable_conflict use_column
begin
  return query
  with e as (select e.id, e.jd_id from public.employees e where e.company_id = p_company and e.jd_id is not null and e.hire_date <= public.riyadh_today() and (e.end_date is null or e.end_date >= public.riyadh_today())
               and (p_emps is null or e.id = any(p_emps))),
  p as (select p.*, public.career_need(p) nd, j.license_req from public.career_paths p join public.job_descriptions j on j.id = p.to_jd where p.company_id = p_company and (p_path is null or p.id = p_path)),
  s as (select * from public.job_since(p_company, p_emps)),
  b as (select e.id, p.id pid, p.to_jd, s.since, p.nd, p.license_req,
          (extract(year from age(public.riyadh_today(), s.since)) * 12 + extract(month from age(public.riyadh_today(), s.since)))::int mo from e join p on p.from_jd = e.jd_id join s on s.emp = e.id),
  c as (select b.id, b.pid, count(*)::int n, count(*) filter (where coalesce(ec.level, 0) >= jc.level)::int ok from b join public.jd_competencies jc on jc.jd_id = b.to_jd
          left join public.employee_competencies ec on ec.employee_id = b.id and ec.competency_id = jc.competency_id group by b.id, b.pid),
  -- a valid professional licence, as hr4_license_ok reads it, for everybody at once
  lv as (select distinct d.employee_id from public.employee_documents d where d.company_id = p_company and d.doc_type = 'professional'
           and (d.expiry_date is null or d.expiry_date >= public.riyadh_today()) and (d.issue_date is null or d.issue_date <= public.riyadh_today())),
  l as (select b.id, b.pid, b.license_req is null or lv.employee_id is not null ok from b left join lv on lv.employee_id = b.id)
  select b.id, b.pid, b.to_jd, b.since, greatest(b.mo, 0), b.nd, coalesce(c.n, 0), coalesce(c.ok, 0), b.license_req, l.ok, b.mo >= b.nd and coalesce(c.ok, 0) = coalesce(c.n, 0) and l.ok
    from b join l on l.id = b.id and l.pid = b.pid left join c on c.id = b.id and c.pid = b.pid;
end $$;
revoke all on function public.career_lines(uuid, uuid[], uuid) from public, anon, authenticated;

-- the courses and coming trainings that carry the competency's name (what idp_suggest always offered; one place for both now)
create or replace function public.comp_learning(p_company uuid, p_name text) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'courses', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'title', x.title)) from public.courses x where x.company_id = p_company and x.active and position(lower(p_name) in lower(x.title)) > 0), '[]'::jsonb),
    'trainings', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'title', t.title, 'start', t.start_date)) from public.trainings t
                             where t.company_id = p_company and (t.start_date is null or t.start_date >= public.riyadh_today()) and position(lower(p_name) in lower(t.title)) > 0), '[]'::jsonb)) $$;
revoke all on function public.comp_learning(uuid, text) from public, anon, authenticated;
select pg_temp.p94('idp_suggest', $a$'courses', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'title', x.title)) from public.courses x where x.company_id = co and x.active and x.title ilike '%' || c.name || '%'), '[]'::jsonb),
        'trainings', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'title', t.title, 'start', t.start_date)) from public.trainings t
                                 where t.company_id = co and (t.start_date is null or t.start_date >= public.riyadh_today()) and t.title ilike '%' || c.name || '%'), '[]'::jsonb))$a$,
  $n$'courses', '[]'::jsonb) || public.comp_learning(co, c.name)$n$);

-- the page «مساري الوظيفي»: his own, or one of his direct reports for the manager, or anybody within his branches for HR
create or replace function public.career_mine(p_company uuid, p_emp uuid default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); who uuid := coalesce(p_emp, public.my_employee(p_company)); e public.employees; s date;
begin
  select * into e from public.employees where id = who and company_id = p_company;
  if e.id is null or not coalesce(public.module_on(p_company, 'hr'), false) or not coalesce(who = me or (public.hr4_emp_ok(p_company, who) and (public.hr4_can(p_company, 'hr_emp') or public.hr4_is_mgr(p_company, who))), false) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  select x.since into s from public.job_since(p_company, array[who]) x;
  return jsonb_build_object('mine', who is not distinct from me,
    'emp', jsonb_build_object('id', e.id, 'name', e.full_name, 'name_en', e.full_name_en, 'job', e.job_title, 'job_en', e.job_title_en, 'since', s,
       'months', greatest((extract(year from age(public.riyadh_today(), s)) * 12 + extract(month from age(public.riyadh_today(), s)))::int, 0),
       'jd', e.jd_id, 'jd_title', (select title from public.job_descriptions where id = e.jd_id), 'jd_title_en', (select title_en from public.job_descriptions where id = e.jd_id)),
    'steps', coalesce((select jsonb_agg(jsonb_build_object('path', l.path, 'to_jd', l.to_jd, 'title', j.title, 'title_en', j.title_en, 'dept', d.name, 'dept_en', d.name_en, 'grade', g.name, 'grade_en', g.name_en,
         'months', l.months, 'need', l.need, 'comp_n', l.comp_n, 'comp_ok', l.comp_ok, 'lic', l.lic, 'lic_ok', l.lic_ok, 'ready', l.ready, 'note', p.requirements,
         'comps', coalesce((select jsonb_agg(jsonb_build_object('name', c.name, 'level', ec.level, 'need', jc.level) || case when coalesce(ec.level, 0) < jc.level then public.comp_learning(p_company, c.name) else '{}'::jsonb end
                               order by coalesce(ec.level, 0) >= jc.level, c.name)
                             from public.jd_competencies jc join public.competencies c on c.id = jc.competency_id left join public.employee_competencies ec on ec.competency_id = c.id and ec.employee_id = who where jc.jd_id = l.to_jd), '[]'::jsonb),
         'openings', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'title', o.title, 'title_en', o.title_en, 'until', o.internal_until)) from public.job_openings o
                                where o.company_id = p_company and o.jd_id = l.to_jd and public.opening_internal(o)), '[]'::jsonb),
         'next', coalesce((select jsonb_agg(jsonb_build_object('title', nj.title, 'title_en', nj.title_en) order by nj.title) from public.career_paths np join public.job_descriptions nj on nj.id = np.to_jd
                            where np.from_jd = l.to_jd and np.to_jd is distinct from e.jd_id), '[]'::jsonb)) order by l.ready desc, l.need, j.title)
       from public.career_lines(p_company, array[who]) l join public.career_paths p on p.id = l.path join public.job_descriptions j on j.id = l.to_jd
       left join public.departments d on d.id = j.department_id left join public.job_grades g on g.id = j.grade_id), '[]'::jsonb));
end $$;

-- HR: how many are ready for each step, within his branches
create or replace function public.career_scope(p_company uuid) returns uuid[] language sql stable security definer set search_path = public as $$
  select case when p_company in (select public.unscoped_cos()) then null
              else coalesce((select array_agg(z.employee_id) from public.scoped_emps() z where z.company_id = p_company), '{}') end $$;
revoke all on function public.career_scope(uuid) from public, anon, authenticated;
create or replace function public.career_ready(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare w uuid[];
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  w := public.career_scope(p_company);
  return jsonb_build_object(
    'steps', coalesce((select jsonb_object_agg(x.path, jsonb_build_object('n', x.n, 'ready', x.r)) from (select l.path, count(*) n, count(*) filter (where l.ready) r from public.career_lines(p_company, w) l group by l.path) x), '{}'::jsonb),
    'no_jd', (select count(*) from public.employees e where e.company_id = p_company and e.jd_id is null and e.hire_date <= public.riyadh_today() and (e.end_date is null or e.end_date >= public.riyadh_today()) and (w is null or e.id = any(w))),
    'no_comp', coalesce((select jsonb_agg(distinct p.to_jd) from public.career_paths p where p.company_id = p_company and not exists(select 1 from public.jd_competencies c where c.jd_id = p.to_jd)), '[]'::jsonb));
end $$;
-- everybody in the first job of one step, the ready ones first
create or replace function public.career_ready_list(p_path uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare p public.career_paths;
begin
  select * into p from public.career_paths where id = p_path;
  if p.id is null or not coalesce(public.has_role(p.company_id, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'no', e.emp_no, 'name', e.full_name, 'name_en', e.full_name_en, 'dept', d.name, 'dept_en', d.name_en, 'since', l.since, 'months', l.months, 'need', l.need,
        'comp_n', l.comp_n, 'comp_ok', l.comp_ok, 'lic', l.lic, 'lic_ok', l.lic_ok, 'ready', l.ready) order by l.ready desc, l.comp_n - l.comp_ok, greatest(l.need - l.months, 0), e.emp_no)
      from public.career_lines(p.company_id, public.career_scope(p.company_id), p.id) l join public.employees e on e.id = l.emp left join public.departments d on d.id = e.department_id), '[]'::jsonb);
end $$;

revoke all on function public.internal_jobs(uuid), public.internal_jobs_count(uuid), public.internal_apply(uuid, uuid, text, text, text, text), public.internal_withdraw(uuid), public.internal_move(uuid, date, jsonb),
  public.career_save(uuid, jsonb), public.career_mine(uuid, uuid), public.career_ready(uuid), public.career_ready_list(uuid) from public, anon;
grant execute on function public.internal_jobs(uuid), public.internal_jobs_count(uuid), public.internal_apply(uuid, uuid, text, text, text, text), public.internal_withdraw(uuid), public.internal_move(uuid, date, jsonb),
  public.career_save(uuid, jsonb), public.career_mine(uuid, uuid), public.career_ready(uuid), public.career_ready_list(uuid) to authenticated;

select public.fp_rebuild();   -- candidates_fp takes the new columns
