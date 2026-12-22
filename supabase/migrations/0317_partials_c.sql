-- 0317: two «جزئيا» items made whole (v4 items 70 and 88).
--  1. Workers' housing per project: an assignment (and optionally a whole unit, a project's camp) carries the project the
--     worker is housed for. HR filters #/housing by project; the project page shows how many of its workers live where and
--     the housing cost it bears (rent per bed × its occupied beds; a unit dedicated to the project bears its empty beds too).
--     Counts follow the caller's branch scope; no names leave HR.
--  2. Site work permits («تصاريح العمل في الموقع»): per project, area, type (a company-editable list — Waad states no legal
--     list or rule), requested by, approved by, valid from–to, a precautions checklist, status draft → approved → active →
--     closed (or rejected). Approval by the project's manager or the safety role (owner/admin/HR or hr_emp), never by the
--     requester himself nor by the account that wrote the permit (created_by; covers an account with no employee record and a
--     permit written in another worker's name), owner/admin excepted. An approved or active permit past its end is flagged as expired and can only
--     be closed. Linked from #/safety.

-- ================= 1. housing per project =================
alter table public.housing_assignments add column if not exists project_id uuid references public.projects(id) on delete set null;
alter table public.housing_units add column if not exists project_id uuid references public.projects(id) on delete set null;
create index if not exists housing_assignments_project_id_fk on public.housing_assignments(project_id);
create index if not exists housing_units_project_id_fk on public.housing_units(project_id);
drop trigger if exists same_co_project on public.housing_assignments;
create trigger same_co_project before insert or update of project_id on public.housing_assignments for each row execute function public.same_co_project();
drop trigger if exists same_co_project on public.housing_units;
create trigger same_co_project before insert or update of project_id on public.housing_units for each row execute function public.same_co_project();

-- the project's housing on a day: per unit, its workers (an assignment's project, else the unit's) and the cost it bears.
-- Same rule as HSG.projectCost in app/src/sitework.js (node app/tests/sitework_test.js):
--   shared unit:     rent × project's occupied beds ÷ beds
--   dedicated unit:  rent × (beds − beds taken by other projects' workers) ÷ beds
create or replace function public.project_housing(p_project uuid, p_day date default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p public.projects; d date := coalesce(p_day, public.riyadh_today()); r jsonb;
begin
  select * into p from public.projects where id = p_project;
  if not found or not coalesce(coalesce(public.proj_can(p.company_id), false) or coalesce(public.proj_mgr(p.id), false)
                       or coalesce(public.has_role(p.company_id, array['owner','admin','hr']), false)
                       or coalesce(public.fin_can(p.company_id, 'hr_emp'), false), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  with live as (
    select a.unit_id, a.employee_id, coalesce(a.project_id, u.project_id) pid,
           (p.company_id in (select public.unscoped_cos()) or public.emp_branch_ok(p.company_id, a.employee_id)) vis
    from public.housing_assignments a join public.housing_units u on u.id = a.unit_id
    where a.company_id = p.company_id and a.from_date <= d and (a.to_date is null or a.to_date >= d)
  ), per as (
    select u.id, u.name, u.location, u.beds, u.rent_month, (u.project_id = p.id) dedicated,
           (select count(*) from live l where l.unit_id = u.id and l.pid = p.id and l.vis) n,
           (select count(*) from live l where l.unit_id = u.id and l.pid is not null and l.pid <> p.id) other
    from public.housing_units u where u.company_id = p.company_id
  ), rws as (
    select *, case when rent_month is null then 0
                   when dedicated then round(rent_month * greatest(beds - other, 0) / beds, 2)
                   else round(rent_month * n / beds, 2) end cost
    from per where n > 0 or dedicated
  )
  select jsonb_build_object('day', d, 'workers', coalesce(sum(n), 0), 'cost', coalesce(sum(cost), 0),
           'units', coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'location', location, 'beds', beds, 'workers', n, 'dedicated', dedicated, 'rent_month', rent_month, 'cost', cost) order by name), '[]'))
    into r from rws;
  return r;
end $$;

-- ================= 2. site work permits =================
create table if not exists public.work_permit_types (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 100),
  checklist text[] not null default '{}' check (cardinality(checklist) <= 30),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (company_id, name)
);
create table if not exists public.work_permits (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  no text not null,
  area text not null check (length(btrim(area)) between 2 and 200),
  type_id uuid references public.work_permit_types(id) on delete set null,
  type_name text not null,
  work text check (work is null or length(work) <= 1000),
  requested_by uuid references public.employees(id) on delete set null, requested_name text,
  approved_by uuid references public.employees(id) on delete set null, approved_name text, approved_uid uuid, approved_at timestamptz,
  valid_from timestamptz not null, valid_to timestamptz not null,
  checklist jsonb not null default '[]' check (jsonb_typeof(checklist) = 'array'),
  status text not null default 'draft' check (status in ('draft','approved','active','closed','rejected')),
  activated_at timestamptz, closed_at timestamptz, note text check (note is null or length(note) <= 500),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  check (valid_to > valid_from),
  unique (company_id, no)
);
create index if not exists work_permit_types_company on public.work_permit_types(company_id);
create index if not exists work_permits_company on public.work_permits(company_id, valid_to);
create index if not exists work_permits_project on public.work_permits(project_id);
create index if not exists work_permits_type_id_fk on public.work_permits(type_id);
create index if not exists work_permits_requested_by_fk on public.work_permits(requested_by);
create index if not exists work_permits_approved_by_fk on public.work_permits(approved_by);
alter table public.work_permit_types enable row level security;
alter table public.work_permits enable row level security;
-- read: whoever sees the project (project office, its manager), or the safety role; written by the functions below only
drop policy if exists work_permits_r on public.work_permits;
create policy work_permits_r on public.work_permits for select using (project_id in (select p.id from public.projects p)
  or company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp')));
drop policy if exists work_permit_types_r on public.work_permit_types;
create policy work_permit_types_r on public.work_permit_types for select using (company_id in (select p.company_id from public.projects p)
  or company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp')) or company_id in (select public.perm_cos('proj')));
revoke all on public.work_permit_types, public.work_permits from anon, authenticated;
grant select on public.work_permit_types, public.work_permits to authenticated;

-- the safety role: owner/admin/HR or the HR-employees permission (the same people as #/safety)
create or replace function public.ptw_safety(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, array['owner','admin','hr']), false) or coalesce(public.fin_can(p_company, 'hr_emp'), false)
$$;
-- may request / tick / start / close a permit on this project: the project office, the project's manager or the safety role
create or replace function public.ptw_req_ok(p_project uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.projects p where p.id = p_project
    and (coalesce(public.proj_can(p.company_id), false) or coalesce(public.proj_mgr(p.id), false) or public.ptw_safety(p.company_id)))
$$;
create or replace function public.ptw_who(p_company uuid) returns text language sql stable security definer set search_path = public as $$
  select coalesce(e.full_name, split_part(u.email::text, '@', 1)) from auth.users u left join public.members m on m.user_id = u.id and m.company_id = p_company
    left join public.employees e on e.id = m.employee_id where u.id = (select auth.uid())
$$;

create or replace function public.permit_type_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; nm text := btrim(coalesce(p->>'name', '')); cl text[];
begin
  if not (coalesce(public.proj_can(p_company), false) or public.ptw_safety(p_company)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(nm) < 2 or length(nm) > 100 then raise exception 'اسم النوع مطلوب'; end if;
  select coalesce(array_agg(btrim(x) order by o), '{}') into cl from jsonb_array_elements_text(coalesce(p->'checklist', '[]')) with ordinality j(x, o) where btrim(x) <> '';
  if cardinality(cl) > 30 or exists(select 1 from unnest(cl) x where length(x) > 200) then raise exception 'الاحتياطات: 30 بندا على الأكثر، كل بند 200 حرف'; end if;
  if v is null then
    insert into public.work_permit_types(company_id, name, checklist) values (p_company, nm, cl) returning id into v;
  else
    update public.work_permit_types set name = nm, checklist = cl, active = coalesce((p->>'active')::boolean, active) where id = v and company_id = p_company;
    if not found then raise exception 'النوع غير موجود'; end if;
  end if;
  return v;
end $$;

create or replace function public.permit_save(p_project uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare pr public.projects; t public.work_permit_types; w public.work_permits; v uuid := nullif(p->>'id', '')::uuid;
        rq uuid := nullif(p->>'requested_by', '')::uuid; vf timestamptz; vt timestamptz; cl jsonb; ar text := btrim(coalesce(p->>'area', ''));
begin
  select * into pr from public.projects where id = p_project;
  if not found or not public.ptw_req_ok(pr.id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if pr.closed_at is not null or pr.status = 'cancelled' then raise exception 'المشروع مغلق أو ملغى'; end if;
  select * into t from public.work_permit_types where id = nullif(p->>'type_id', '')::uuid and company_id = pr.company_id;
  if not found then raise exception 'اختر نوع التصريح'; end if;
  if length(ar) < 2 or length(ar) > 200 then raise exception 'المنطقة أو موقع العمل مطلوب'; end if;
  vf := nullif(p->>'valid_from', '')::timestamptz; vt := nullif(p->>'valid_to', '')::timestamptz;
  if vf is null or vt is null or vt <= vf then raise exception 'حدد بداية الصلاحية ونهايتها (النهاية بعد البداية)'; end if;
  if rq is not null and not exists(select 1 from public.employees e where e.id = rq and e.company_id = pr.company_id) then raise exception 'الموظف لا يخص المنشأة'; end if;
  rq := coalesce(rq, public.my_employee(pr.company_id));
  select coalesce(jsonb_agg(jsonb_build_object('item', x, 'done', false) order by o), '[]') into cl
    from (select btrim(coalesce(e->>'item', e #>> '{}')) x, o from jsonb_array_elements(case when jsonb_typeof(p->'checklist') = 'array' then p->'checklist' else to_jsonb(t.checklist) end) with ordinality j(e, o)) z
   where x <> '' and length(x) <= 200;
  if jsonb_array_length(cl) = 0 then raise exception 'أضف احتياطا واحدا على الأقل'; end if;
  if jsonb_array_length(cl) > 30 then raise exception 'الاحتياطات: 30 بندا على الأكثر'; end if;
  if v is null then
    if not t.active then raise exception 'نوع التصريح موقوف'; end if;
    insert into public.work_permits(company_id, project_id, no, area, type_id, type_name, work, requested_by, requested_name, valid_from, valid_to, checklist)
    values (pr.company_id, pr.id, public.next_doc_no(pr.company_id, 'PTW'), ar, t.id, t.name, nullif(btrim(coalesce(p->>'work', '')), ''), rq,
            coalesce((select full_name from public.employees where id = rq), public.ptw_who(pr.company_id)), vf, vt, cl)
    returning id into v;
  else
    select * into w from public.work_permits where id = v and project_id = pr.id for update;
    if not found then raise exception 'التصريح غير موجود'; end if;
    if w.status <> 'draft' then raise exception 'يُعدَّل التصريح وهو مسودة فقط'; end if;
    update public.work_permits set area = ar, type_id = t.id, type_name = t.name, work = nullif(btrim(coalesce(p->>'work', '')), ''), requested_by = rq,
      requested_name = coalesce((select full_name from public.employees where id = rq), requested_name), valid_from = vf, valid_to = vt, checklist = cl
     where id = w.id and company_id = w.company_id;
  end if;
  return v;
end $$;

-- tick (or untick) a precaution while the permit is a draft or approved and not yet started
create or replace function public.permit_check(p_id uuid, p_idx int, p_done boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
declare w public.work_permits; cl jsonb;
begin
  select * into w from public.work_permits where id = p_id for update;
  if not found or not public.ptw_req_ok(w.project_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if w.status not in ('draft','approved') then raise exception 'لا تُعدَّل الاحتياطات بعد بدء العمل أو إغلاق التصريح'; end if;
  if p_idx is null or p_idx < 0 or p_idx >= jsonb_array_length(w.checklist) then raise exception 'بند غير موجود'; end if;
  update public.work_permits set checklist = jsonb_set(checklist, array[p_idx::text, 'done'], to_jsonb(coalesce(p_done, false))) where id = w.id and company_id = w.company_id
  returning checklist into cl;
  return cl;
end $$;

create or replace function public.permit_act(p_id uuid, p_act text, p_note text default null) returns text
language plpgsql security definer set search_path = public as $$
declare w public.work_permits; c uuid; me uuid; approver boolean; st text;
begin
  select * into w from public.work_permits where id = p_id for update;
  if not found or not public.ptw_req_ok(w.project_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  c := w.company_id; me := public.my_employee(c);
  approver := coalesce(public.proj_mgr(w.project_id), false) or public.ptw_safety(c);
  if p_act in ('approve','reject') then
    if not approver then raise exception 'يعتمد التصريح مدير المشروع أو مسؤول السلامة' using errcode = '42501'; end if;
    if w.status not in ('draft') and not (p_act = 'reject' and w.status = 'approved') then raise exception 'لا يمكن هذا الإجراء في حالة التصريح الحالية'; end if;
    if p_act = 'approve' then
      if (coalesce(w.requested_by = me, false) or coalesce(w.created_by = (select auth.uid()), false))
         and not coalesce(public.has_role(c, array['owner','admin']), false) then raise exception 'لا يعتمد طالب التصريح تصريحه'; end if;
      if w.valid_to <= now() then raise exception 'انتهت مدة التصريح: عدّل الصلاحية أو أنشئ تصريحا جديدا'; end if;
      update public.work_permits set status = 'approved', approved_by = me, approved_uid = (select auth.uid()), approved_name = public.ptw_who(c), approved_at = now(),
        note = coalesce(nullif(btrim(coalesce(p_note, '')), ''), note) where id = w.id and company_id = c;
      st := 'approved';
    else
      if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
      update public.work_permits set status = 'rejected', approved_by = me, approved_uid = (select auth.uid()), approved_name = public.ptw_who(c), approved_at = now(), note = left(btrim(p_note), 500)
       where id = w.id and company_id = c;
      st := 'rejected';
    end if;
  elsif p_act = 'activate' then
    if w.status <> 'approved' then raise exception 'يبدأ العمل بتصريح معتمد فقط'; end if;
    if now() < w.valid_from then raise exception 'لم تبدأ مدة التصريح بعد'; end if;
    if now() >= w.valid_to then raise exception 'انتهت مدة التصريح'; end if;
    if exists(select 1 from jsonb_array_elements(w.checklist) e where not coalesce((e->>'done')::boolean, false)) then raise exception 'أكمل قائمة الاحتياطات قبل بدء العمل'; end if;
    update public.work_permits set status = 'active', activated_at = now() where id = w.id and company_id = c;
    st := 'active';
  elsif p_act = 'close' then
    if w.status not in ('approved','active') then raise exception 'يُغلق التصريح المعتمد أو الجاري فقط'; end if;
    update public.work_permits set status = 'closed', closed_at = now(), note = coalesce(left(nullif(btrim(coalesce(p_note, '')), ''), 500), note) where id = w.id and company_id = c;
    st := 'closed';
  else
    raise exception 'إجراء غير معروف';
  end if;
  return st;
end $$;

-- read-only guard (0294) and the change log on the new tables
do $$
declare t text;
begin
  foreach t in array array['work_permit_types','work_permits'] loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
    execute format('drop trigger if exists %I on public.%I', 'audit_' || t, t);
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t);
  end loop;
end $$;

revoke all on function public.project_housing(uuid, date), public.permit_type_save(uuid, jsonb), public.permit_save(uuid, jsonb), public.permit_check(uuid, int, boolean), public.permit_act(uuid, text, text) from public, anon;
grant execute on function public.project_housing(uuid, date), public.permit_type_save(uuid, jsonb), public.permit_save(uuid, jsonb), public.permit_check(uuid, int, boolean), public.permit_act(uuid, text, text) to authenticated;
revoke all on function public.ptw_safety(uuid), public.ptw_req_ok(uuid), public.ptw_who(uuid) from public, anon, authenticated;
notify pgrst, 'reload schema';
