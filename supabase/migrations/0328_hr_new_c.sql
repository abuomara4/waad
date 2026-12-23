-- 0328 «غير موجودة» — HR, part C (2026-12-23). Nine capabilities the review found missing:
--   1. periodic safety inspection checklists done on the phone, with photos, failed items, corrective action and closing by someone else
--   2. a safety-officer permission (hr_safety) that opens the safety screens alone, apart from the employees' files (hr_emp)
--   3. the employee's home summary: last payslip, requests, next leave, documents and contract near their end, courses, safety talks, messages
--   4. indirect teams: a head of department or a higher manager sees the whole tree under him (my_tree, 0305) and the department he heads
--   5. «فريقي اليوم»: who is in, late, on leave or not in yet; probation, iqama/documents and contracts near their end; birthdays and work anniversaries
--   6. the manager plans his team's shifts (company switch set by HR, future days only, never his own days)
--   7. the team's training, e-learning and documents near or past expiry
--   8. a manager's announcement to his team and a logged message from an employee to his direct manager (the team chat channel exists since 0305)
--   9. HR «ابدأ هنا»: what is set up and what is missing, ordered by task
-- No legal figure is introduced here. Nothing is deleted: checklists are switched off, inspections closed, messages kept.

-- patch an existing function in place (stops the migration if the text is not found; skips a patch already applied)
create or replace function public.c03_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i] in src) = 0 then
      if position(p_pairs[i + 1] in src) = 0 then raise exception '0328: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    else src := replace(src, p_pairs[i], p_pairs[i + 1]); end if;
    i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.c03_patch(regprocedure, text[]) from public, anon, authenticated;

/* ============================ 2. the safety officer's permission ============================ */
-- the permission lists of the three tables gain hr_safety (whatever other permissions later migrations added stay)
do $$
declare r record;
begin
  for r in select c.conrelid::regclass t, c.conname, pg_get_constraintdef(c.oid) d from pg_constraint c
            where c.conrelid in ('public.member_perms'::regclass, 'public.finance_permissions'::regclass, 'public.dept_delegations'::regclass)
              and c.contype = 'c' and pg_get_constraintdef(c.oid) like '%''hr_pay_prep''::text%' loop
    continue when r.d like '%''hr_safety''%';
    execute format('alter table %s drop constraint %I', r.t, r.conname);
    execute format('alter table %s add constraint %I %s', r.t, r.conname, replace(r.d, '''hr_pay_prep''::text', '''hr_pay_prep''::text, ''hr_safety''::text'));
  end loop;
end $$;
-- HR (and the owner/admin) may hand it to the safety officer, like the other HR permissions
select public.c03_patch('public.delegable_perms(uuid)'::regprocedure, array['''hr_att_edit'', ''hr_pay_prep'']', '''hr_att_edit'', ''hr_pay_prep'', ''hr_safety'']']);

-- who works on safety: owner/admin/HR, a holder of hr_emp (as before) or of hr_safety
create or replace function public.safety_can(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select p_company is not null and (coalesce(public.hr4_can(p_company, 'hr_emp'), false) or coalesce(public.fin_can(p_company, 'hr_safety'), false))
$$;
create or replace function public.safety_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select x from public.role_cos(array['owner','admin','hr']) x
  union select x from public.perm_cos('hr_emp') x
  union select x from public.perm_cos('hr_safety') x
$$;
revoke all on function public.safety_can(uuid) from public, anon, authenticated;
revoke all on function public.safety_cos() from public, anon;
grant execute on function public.safety_cos() to authenticated;   -- a set used by the policies below (like perm_cos)

-- the safety tables follow the set rule (0219) and open to the safety officer; a limited member keeps his branches
drop policy if exists si_rw on public.safety_incidents;
create policy si_rw on public.safety_incidents for all
  using (company_id in (select public.safety_cos()) and (employee_id is null or company_id in (select public.unscoped_cos()) or employee_id in (select public.scoped_emp_ids())))
  with check (company_id in (select public.safety_cos()) and (employee_id is null or ((company_id in (select public.unscoped_cos()) or employee_id in (select public.scoped_emp_ids()))
    and exists(select 1 from public.employees e where e.id = employee_id and e.company_id = safety_incidents.company_id))));
drop policy if exists ppe_rw on public.ppe_issues;
create policy ppe_rw on public.ppe_issues for all
  using (company_id in (select public.safety_cos()) and (company_id in (select public.unscoped_cos()) or employee_id in (select public.scoped_emp_ids())))
  with check (company_id in (select public.safety_cos()) and (company_id in (select public.unscoped_cos()) or employee_id in (select public.scoped_emp_ids()))
    and exists(select 1 from public.employees e where e.id = employee_id and e.company_id = ppe_issues.company_id));
-- safety records are kept: nobody deletes an incident or a PPE issue through the API (the safety officer now writes them too)
revoke delete on public.safety_incidents, public.ppe_issues from authenticated;
drop policy if exists shr_read on public.safety_hours;
create policy shr_read on public.safety_hours for select using (company_id in (select public.safety_cos()));
drop policy if exists sta_read on public.safety_talk_att;
create policy sta_read on public.safety_talk_att for select using (company_id in (select public.safety_cos()) or employee_id in (select public.my_emp_ids()));
drop policy if exists stk_read on public.safety_talks;
create policy stk_read on public.safety_talks for select using (company_id in (select public.safety_cos()) or id in (select a.talk_id from public.safety_talk_att a where a.employee_id in (select public.my_emp_ids())));
-- the safety functions of 0305 accept the safety officer
select public.c03_patch('public.safety_hours_set(uuid, date, numeric)'::regprocedure, array['coalesce(public.hr4_can(p_company, ''hr_emp''), false)', 'coalesce(public.safety_can(p_company), false)']);
select public.c03_patch('public.safety_kpis(uuid, integer)'::regprocedure, array['coalesce(public.hr4_can(p_company, ''hr_emp''), false)', 'coalesce(public.safety_can(p_company), false)']);
select public.c03_patch('public.safety_talk_save(uuid, jsonb, uuid[])'::regprocedure, array['coalesce(public.hr4_can(p_company, ''hr_emp''), false)', 'coalesce(public.safety_can(p_company), false)']);
select public.c03_patch('public.injury_calc(uuid)'::regprocedure, array['coalesce(public.hr4_can(i.company_id, ''hr_emp''), false)', 'coalesce(public.safety_can(i.company_id), false)']);

-- the staff the safety officer works with: names, numbers, branch, department and dates only (no pay, no ID numbers), inside his branches
create or replace function public.safety_people(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.safety_can(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'emp_no', e.emp_no, 'full_name', e.full_name, 'full_name_en', e.full_name_en, 'job_title', e.job_title,
      'branch_id', e.branch_id, 'department_id', e.department_id, 'hire_date', e.hire_date, 'end_date', e.end_date) order by e.emp_no)
    from public.employees e where e.company_id = p_company and (p_company in (select public.unscoped_cos()) or coalesce(public.emp_branch_ok(p_company, e.id), false))), '[]'::jsonb);
end $$;

/* ============================ 1. safety inspections from the phone ============================ */
create table if not exists public.safety_checklists (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 150),
  items jsonb not null check (jsonb_typeof(items) = 'array' and jsonb_array_length(items) between 1 and 100),   -- [{q, crit}]
  freq text not null default 'weekly' check (freq in ('daily', 'weekly', 'monthly', 'quarterly', 'once')),
  branch_id uuid references public.branches(id) on delete set null,       -- empty = every branch
  place text check (place is null or length(place) <= 200),
  active boolean not null default true,
  created_by uuid default auth.uid(), created_name text, created_at timestamptz not null default now(), updated_at timestamptz
);
create index if not exists safety_checklists_co on public.safety_checklists(company_id, active);
create index if not exists safety_checklists_branch_fk on public.safety_checklists(branch_id);
create table if not exists public.safety_inspections (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  checklist_id uuid not null references public.safety_checklists(id) on delete cascade,
  checklist_name text not null,
  branch_id uuid references public.branches(id) on delete set null,
  place text check (place is null or length(place) <= 200),
  done_on date not null,
  done_at timestamptz not null default now(),
  inspector uuid default auth.uid(), inspector_emp uuid references public.employees(id) on delete set null, inspector_name text,
  answers jsonb not null check (jsonb_typeof(answers) = 'array'),             -- [{q, crit, r: ok|fail|na, note}]
  n_items int not null, n_fail int not null default 0, n_crit int not null default 0, score numeric(5,1),
  lat numeric(9,6), lng numeric(9,6),
  status text not null default 'closed' check (status in ('open', 'closed')),   -- open while a failed item waits for its corrective action
  action text check (action is null or length(action) <= 2000), action_owner text check (action_owner is null or length(action_owner) <= 120), action_due date,
  closed_at timestamptz, closed_by uuid, closed_name text, close_note text check (close_note is null or length(close_note) <= 1000),
  incident_id uuid references public.safety_incidents(id) on delete set null
);
create index if not exists safety_inspections_co on public.safety_inspections(company_id, done_on desc);
create index if not exists safety_inspections_cl_fk on public.safety_inspections(checklist_id, done_on desc);
create index if not exists safety_inspections_branch_fk on public.safety_inspections(branch_id);
create index if not exists safety_inspections_emp_fk on public.safety_inspections(inspector_emp);
create index if not exists safety_inspections_inc_fk on public.safety_inspections(incident_id);
-- photos apart from the list (a list never downloads them); a small JPEG made on the phone, as the attendance selfie (0173)
create table if not exists public.safety_insp_photos (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  inspection_id uuid not null references public.safety_inspections(id) on delete cascade,
  item int not null check (item >= 0 and item < 100),
  data text not null check (data ~ '^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/=]+$' and length(data) <= 400000),
  created_at timestamptz not null default now()
);
create index if not exists safety_insp_photos_insp on public.safety_insp_photos(inspection_id);
create index if not exists safety_insp_photos_co on public.safety_insp_photos(company_id);
alter table public.safety_checklists enable row level security;
alter table public.safety_inspections enable row level security;
alter table public.safety_insp_photos enable row level security;
revoke all on public.safety_checklists, public.safety_inspections, public.safety_insp_photos from public, anon, authenticated;
grant select on public.safety_checklists, public.safety_inspections, public.safety_insp_photos to authenticated;
drop policy if exists scl_read on public.safety_checklists;
create policy scl_read on public.safety_checklists for select using (company_id in (select public.safety_cos())
  and (branch_id is null or company_id in (select public.unscoped_cos()) or branch_id in (select public.scoped_branch_ids())));
drop policy if exists sin_read on public.safety_inspections;
create policy sin_read on public.safety_inspections for select using ((company_id in (select public.safety_cos())
  and (company_id in (select public.unscoped_cos()) or branch_id in (select public.scoped_branch_ids()))) or inspector = (select auth.uid()));
drop policy if exists sip_read on public.safety_insp_photos;
create policy sip_read on public.safety_insp_photos for select using (inspection_id in (select i.id from public.safety_inspections i));

-- a checklist: name, questions (a critical question opens the inspection even alone), how often, branch, place
create or replace function public.safety_cl_save(p_company uuid, p_id uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid; it jsonb := '[]'; x jsonb; b uuid := nullif(p->>'branch_id', '')::uuid;
begin
  if not coalesce(public.safety_can(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if public.hr4_txt(p->>'name', 150) is null or length(btrim(p->>'name')) < 2 then raise exception 'اكتب اسم قائمة التفتيش'; end if;
  if jsonb_typeof(coalesce(p->'items', 'null')) <> 'array' or jsonb_array_length(p->'items') not between 1 and 100 then raise exception 'اكتب من بند إلى 100 بند'; end if;
  for x in select * from jsonb_array_elements(p->'items') loop
    if length(btrim(coalesce(x->>'q', ''))) not between 2 and 300 then raise exception 'نص كل بند من حرفين إلى 300 حرف'; end if;
    it := it || jsonb_build_array(jsonb_build_object('q', btrim(x->>'q'), 'crit', coalesce((x->>'crit')::boolean, false)));
  end loop;
  if coalesce(p->>'freq', 'weekly') not in ('daily', 'weekly', 'monthly', 'quarterly', 'once') then raise exception 'التكرار غير صحيح'; end if;
  if b is not null and not exists(select 1 from public.branches where id = b and company_id = p_company) then raise exception 'الفرع لا يخص هذه المنشأة'; end if;
  if not coalesce(case when b is null then p_company in (select public.unscoped_cos()) else public.branch_ok(p_company, b) end, false) then
    raise exception 'القائمة لكل الفروع تحتاج مستخدما يرى كل الفروع، أو اختر فرعك' using errcode = '42501'; end if;
  if p_id is null then
    insert into public.safety_checklists(company_id, name, items, freq, branch_id, place, created_name)
    values (p_company, btrim(p->>'name'), it, coalesce(p->>'freq', 'weekly'), b, public.hr4_txt(p->>'place', 200), public.signer_name(p_company)) returning id into v;
  else
    update public.safety_checklists set name = btrim(p->>'name'), items = it, freq = coalesce(p->>'freq', 'weekly'), branch_id = b, place = public.hr4_txt(p->>'place', 200), updated_at = now()
     where id = p_id and company_id = p_company and (branch_id is null and p_company in (select public.unscoped_cos()) or coalesce(public.branch_ok(p_company, branch_id), false))
    returning id into v;
    if v is null then raise exception 'القائمة غير موجودة'; end if;
  end if;
  return v;
end $$;
-- switch a checklist off (its inspections stay) or on again
create or replace function public.safety_cl_active(p_id uuid, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
declare c public.safety_checklists;
begin
  select * into c from public.safety_checklists where id = p_id;
  if c.id is null or not coalesce(public.safety_can(c.company_id), false)
     or not coalesce(case when c.branch_id is null then c.company_id in (select public.unscoped_cos()) else public.branch_ok(c.company_id, c.branch_id) end, false) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.safety_checklists set active = coalesce(p_on, true), updated_at = now() where id = p_id;
end $$;

-- one inspection: every item answered ok / fail / na; a failed item needs a note or a photo; photos ≤ 12, ~300 KB each
create or replace function public.safety_insp_submit(p_company uuid, p_checklist uuid, p jsonb, p_photos jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare c public.safety_checklists; v uuid; ans jsonb := '[]'; a jsonb; q jsonb; i int := 0; nf int := 0; nc int := 0; nok int := 0; ph jsonb;
        b uuid; d date := coalesce(nullif(p->>'done_on', '')::date, public.riyadh_today()); photo_items int[] := '{}';
begin
  if not coalesce(public.safety_can(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into c from public.safety_checklists where id = p_checklist and company_id = p_company;
  if c.id is null then raise exception 'قائمة التفتيش غير موجودة'; end if;
  if not c.active then raise exception 'القائمة موقوفة'; end if;
  b := coalesce(nullif(p->>'branch_id', '')::uuid, c.branch_id);
  if c.branch_id is not null and b is distinct from c.branch_id then raise exception 'القائمة لفرع آخر'; end if;
  if b is not null and not exists(select 1 from public.branches where id = b and company_id = p_company) then raise exception 'الفرع لا يخص هذه المنشأة'; end if;
  if not coalesce(case when b is null then p_company in (select public.unscoped_cos()) else public.branch_ok(p_company, b) end, false) then
    raise exception 'اختر فرعك' using errcode = '42501'; end if;
  if d > public.riyadh_today() or d < public.riyadh_today() - 7 then raise exception 'تاريخ التفتيش اليوم أو خلال الأيام السبعة الماضية'; end if;
  if jsonb_typeof(coalesce(p_photos, '[]')) <> 'array' or jsonb_array_length(coalesce(p_photos, '[]')) > 12 then raise exception 'الصور حتى 12 صورة'; end if;
  select coalesce(array_agg((x->>'item')::int), '{}') into photo_items from jsonb_array_elements(coalesce(p_photos, '[]')) x;
  if jsonb_typeof(coalesce(p->'answers', 'null')) <> 'array' or jsonb_array_length(p->'answers') <> jsonb_array_length(c.items) then raise exception 'أجب عن كل البنود'; end if;
  for q in select * from jsonb_array_elements(c.items) loop
    a := p->'answers'->i;
    if coalesce(a->>'r', '') not in ('ok', 'fail', 'na') then raise exception 'أجب عن البند %', i + 1; end if;
    if a->>'r' = 'fail' and length(btrim(coalesce(a->>'note', ''))) < 2 and not (i = any(photo_items)) then raise exception 'البند % غير مطابق: اكتب ملاحظة أو أرفق صورة', i + 1; end if;
    if a->>'r' = 'fail' then nf := nf + 1; if coalesce((q->>'crit')::boolean, false) then nc := nc + 1; end if; elsif a->>'r' = 'ok' then nok := nok + 1; end if;
    ans := ans || jsonb_build_array(jsonb_build_object('q', q->>'q', 'crit', coalesce((q->>'crit')::boolean, false), 'r', a->>'r', 'note', public.hr4_txt(a->>'note', 500)));
    i := i + 1;
  end loop;
  insert into public.safety_inspections(company_id, checklist_id, checklist_name, branch_id, place, done_on, inspector_emp, inspector_name, answers, n_items, n_fail, n_crit, score, lat, lng, status, action, action_owner, action_due)
  values (p_company, c.id, c.name, b, coalesce(public.hr4_txt(p->>'place', 200), c.place), d, public.my_employee(p_company), public.signer_name(p_company), ans, i, nf, nc,
          case when nok + nf > 0 then round(nok * 100.0 / (nok + nf), 1) end,
          case when coalesce(p->>'lat', '') ~ '^-?[0-9]{1,3}(\.[0-9]+)?$' and abs((p->>'lat')::numeric) <= 90 then round((p->>'lat')::numeric, 6) end,
          case when coalesce(p->>'lng', '') ~ '^-?[0-9]{1,3}(\.[0-9]+)?$' and abs((p->>'lng')::numeric) <= 180 then round((p->>'lng')::numeric, 6) end,
          case when nf > 0 then 'open' else 'closed' end, public.hr4_txt(p->>'action', 2000), public.hr4_txt(p->>'action_owner', 120), nullif(p->>'action_due', '')::date)
  returning id into v;
  for ph in select * from jsonb_array_elements(coalesce(p_photos, '[]')) loop
    if coalesce(ph->>'item', '') !~ '^[0-9]{1,2}$' or (ph->>'item')::int >= i then raise exception 'صورة لبند غير موجود'; end if;
    if length(coalesce(ph->>'data', '')) > 400000 then raise exception 'الصورة أكبر من المسموح، صغّرها'; end if;
    insert into public.safety_insp_photos(company_id, inspection_id, item, data) values (p_company, v, (ph->>'item')::int, ph->>'data');
  end loop;
  return v;
end $$;
-- the corrective action of an open inspection (who, what, by when); it may also link the incident report it led to
create or replace function public.safety_insp_action(p_id uuid, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare s public.safety_inspections;
begin
  select * into s from public.safety_inspections where id = p_id for update;
  if s.id is null or not coalesce(public.safety_can(s.company_id), false)
     or not coalesce(case when s.branch_id is null then s.company_id in (select public.unscoped_cos()) else public.branch_ok(s.company_id, s.branch_id) end, false) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if s.status <> 'open' then raise exception 'التفتيش مغلق'; end if;
  if nullif(p->>'incident_id', '') is not null and not exists(select 1 from public.safety_incidents where id = (p->>'incident_id')::uuid and company_id = s.company_id) then raise exception 'الحادث غير موجود'; end if;
  update public.safety_inspections set action = public.hr4_txt(p->>'action', 2000), action_owner = public.hr4_txt(p->>'action_owner', 120), action_due = nullif(p->>'action_due', '')::date,
         incident_id = coalesce(nullif(p->>'incident_id', '')::uuid, incident_id)
   where id = p_id;
end $$;
-- closing checks the corrective action was done: never by the inspector himself (four eyes), unless the owner alone runs the company
create or replace function public.safety_insp_close(p_id uuid, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare s public.safety_inspections;
begin
  select * into s from public.safety_inspections where id = p_id for update;
  if s.id is null or not coalesce(public.safety_can(s.company_id), false)
     or not coalesce(case when s.branch_id is null then s.company_id in (select public.unscoped_cos()) else public.branch_ok(s.company_id, s.branch_id) end, false) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if s.status <> 'open' then raise exception 'التفتيش مغلق'; end if;
  if s.inspector = (select auth.uid()) and not coalesce(public.sole_owner_ok(s.company_id, array['admin','hr']), false) then
    raise exception 'يغلق المخالفة غير من فتّش عليها بعد التأكد من الإجراء التصحيحي' using errcode = '42501'; end if;
  if public.hr4_txt(p_note, 1000) is null then raise exception 'اكتب ما تم من إجراء تصحيحي'; end if;
  if s.action is null then raise exception 'سجّل الإجراء التصحيحي أولا'; end if;
  update public.safety_inspections set status = 'closed', closed_at = now(), closed_by = (select auth.uid()), closed_name = public.signer_name(s.company_id), close_note = public.hr4_txt(p_note, 1000)
   where id = p_id;
end $$;
-- pure: the day a checklist is next due after its last inspection (once = never again after the first)
create or replace function public.safety_next_due(p_freq text, p_last date, p_since date) returns date language sql immutable set search_path = public as $$
  select case when p_last is null then p_since
              when p_freq = 'daily' then p_last + 1
              when p_freq = 'weekly' then p_last + 7
              when p_freq = 'monthly' then (p_last + interval '1 month')::date
              when p_freq = 'quarterly' then (p_last + interval '3 months')::date
              else null end
$$;
-- which checklists are due or late, per branch (a company-wide list is due once for each branch the reader sees, or once without branches)
create or replace function public.safety_insp_due(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.safety_can(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'freq', c.freq, 'branch_id', bx.b, 'last', l.d, 'open', l.open_n,
      'due', public.safety_next_due(c.freq, l.d, c.created_at::date), 'late', coalesce(public.safety_next_due(c.freq, l.d, c.created_at::date) < public.riyadh_today(), false))
      order by public.safety_next_due(c.freq, l.d, c.created_at::date) nulls last, c.name)
    from public.safety_checklists c
    cross join lateral (select c.branch_id b where c.branch_id is not null
                        union all select br.id from public.branches br where c.branch_id is null and br.company_id = p_company and coalesce(public.branch_ok(p_company, br.id), false)
                        union all select null::uuid where c.branch_id is null and not exists(select 1 from public.branches br where br.company_id = p_company)) bx
    left join lateral (select max(s.done_on) d, count(*) filter (where s.status = 'open') open_n from public.safety_inspections s
                        where s.checklist_id = c.id and s.branch_id is not distinct from bx.b) l on true
   where c.company_id = p_company and c.active
     and (c.branch_id is null or coalesce(public.branch_ok(p_company, c.branch_id), false))
     and (bx.b is not null or p_company in (select public.unscoped_cos()))), '[]'::jsonb);
end $$;

/* ============================ 4. indirect teams ============================ */
-- the people under the caller: direct reports (level 1), or with p_all the whole tree (my_tree) and the departments he heads (level 2 when not direct);
-- employees on the job (or starting within 60 days) inside the caller's branches. Internal.
create or replace function public.team_scope(p_company uuid, p_all boolean) returns table(emp uuid, lvl int) language sql stable security definer set search_path = public as $$
  with me as (select public.my_employee(p_company) id),
  t as (select e.id emp, 1 lvl from public.employees e, me where me.id is not null and e.company_id = p_company and e.manager_id = me.id
        union all select x.emp, x.lvl from public.my_tree(p_company) x where coalesce(p_all, false)
        union all select e.id, 2 from public.employees e join public.departments d on d.id = e.department_id, me
                   where coalesce(p_all, false) and me.id is not null and d.company_id = p_company and d.head_id = me.id)
  select t.emp, min(t.lvl)::int from t join public.employees e on e.id = t.emp, me
   where public.is_member(p_company) and e.company_id = p_company and t.emp <> me.id
     and (e.end_date is null or e.end_date >= public.riyadh_today()) and e.hire_date <= public.riyadh_today() + 60
     and (p_company in (select public.unscoped_cos()) or coalesce(public.emp_branch_ok(p_company, t.emp), false))
   group by t.emp
$$;
revoke all on function public.team_scope(uuid, boolean) from public, anon, authenticated;
create or replace function public.team_need(p_company uuid) returns uuid language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company);
begin
  if me is null or not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return me;
end $$;
revoke all on function public.team_need(uuid) from public, anon, authenticated;
-- the whole team with levels (no pay, no ID numbers)
create or replace function public.team_people(p_company uuid, p_all boolean) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.team_need(p_company);
  return coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'emp_no', e.emp_no, 'full_name', e.full_name, 'full_name_en', e.full_name_en, 'job_title', e.job_title, 'job_title_en', e.job_title_en,
      'department_id', e.department_id, 'branch_id', e.branch_id, 'manager_id', e.manager_id, 'manager_name', m.full_name, 'hire_date', e.hire_date, 'lvl', t.lvl,
      'reports', (select count(*) from public.employees r where r.manager_id = e.id and r.company_id = p_company and (r.end_date is null or r.end_date >= public.riyadh_today())))
      order by t.lvl, e.emp_no)
    from public.team_scope(p_company, p_all) t join public.employees e on e.id = t.emp left join public.employees m on m.id = e.manager_id), '[]'::jsonb);
end $$;

/* ============================ 5. «فريقي اليوم» ============================ */
-- pure: the next day on or after p_from with the month and day of p_d (29 February falls on the 28th in other years)
create or replace function public.next_yearly(p_d date, p_from date) returns date language sql immutable set search_path = public as $$
  select min(x) from (select (p_d + make_interval(years => y))::date x
                        from generate_series(greatest(0, extract(year from p_from)::int - extract(year from p_d)::int - 1), greatest(0, extract(year from p_from)::int - extract(year from p_d)::int + 1)) y) z
   where p_d is not null and x >= p_from
$$;
create or replace function public.team_today(p_company uuid, p_all boolean) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d date := public.riyadh_today();
begin
  perform public.team_need(p_company);
  return jsonb_build_object('day', d, 'rows', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'emp_no', e.emp_no, 'full_name', e.full_name, 'full_name_en', e.full_name_en, 'job_title', e.job_title,
      'department_id', e.department_id, 'lvl', t.lvl,
      'st', case when a.check_in is not null then case when coalesce(a.late_min, 0) > 0 then 'late' else 'in' end
                 when lv.id is not null then 'leave'
                 when e.hire_date > d then 'notyet'
                 when e.att_exempt then 'exempt'
                 when coalesce(public.hol_emp(e.id, d), false) or coalesce(r.off, false) or sh.id is null or not (extract(dow from d)::int = any(coalesce(sh.work_days, '{}'))) then 'off'
                 else 'none' end,
      'in', a.check_in, 'out', a.check_out, 'late', a.late_min, 'shift', sh.name, 'shift_start', sh.start_time,
      'leave', case when lv.id is null then null else jsonb_build_object('from', lv.from_date, 'to', lv.to_date, 'sub', case when t.lvl = 1 then lv.sub else 'leave' end) end,
      'alerts', coalesce((select jsonb_agg(z order by z->>'d') from (
          select jsonb_build_object('k', 'probation', 'd', e.probation_end) z where e.probation_end between d and d + 30
          union all select jsonb_build_object('k', 'doc', 't', x.doc_type, 'title', x.title, 'd', x.expiry_date) from public.employee_documents x
                     where x.employee_id = e.id and x.expiry_date is not null and x.expiry_date <= d + 60
                       and not exists(select 1 from public.employee_documents y where y.employee_id = e.id and y.doc_type = x.doc_type and y.doc_type <> 'other' and y.expiry_date > x.expiry_date)
          union all select jsonb_build_object('k', 'contract', 'd', c.end_date) from public.contracts c where c.employee_id = e.id and c.status = 'active' and c.end_date between d and d + 60) q), '[]'::jsonb),
      'occ', coalesce((select jsonb_agg(z) from (
          select jsonb_build_object('k', 'birthday', 'd', b.nd) z from (select public.next_yearly(e.birth_date, d) nd) b where b.nd <= d + 7
          union all select jsonb_build_object('k', 'anniv', 'd', an.nd, 'years', extract(year from an.nd)::int - extract(year from e.hire_date)::int)
                      from (select public.next_yearly(e.hire_date, d) nd) an where an.nd <= d + 7 and an.nd > e.hire_date) q), '[]'::jsonb))
      order by t.lvl, e.emp_no)
    from public.team_scope(p_company, p_all) t join public.employees e on e.id = t.emp
    left join public.attendance a on a.employee_id = e.id and a.day = d
    left join lateral (select q.id, q.from_date, q.to_date, q.sub from public.requests q where q.employee_id = e.id and q.kind = 'leave' and q.status = 'approved' and d between q.from_date and q.to_date limit 1) lv on true
    left join public.shift_roster r on r.employee_id = e.id and r.day = d
    left join lateral (select s.* from public.shifts s where s.id = r.shift_id union all select x.* from public.employee_shift(e.id) x where r.shift_id is null and not coalesce(r.off, false) limit 1) sh on true), '[]'::jsonb));
end $$;

/* ============================ 6. the team's shifts by the manager ============================ */
alter table public.companies add column if not exists mgr_roster boolean not null default true;   -- HR may keep the roster to itself
create or replace function public.mgr_roster_set(p_company uuid, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.companies set mgr_roster = coalesce(p_on, true) where id = p_company;
end $$;
create or replace function public.team_roster(p_company uuid, p_all boolean, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.team_need(p_company);
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 62 then raise exception 'الفترة حتى 63 يوما'; end if;
  return jsonb_build_object('on', (select mgr_roster from public.companies where id = p_company), 'today', public.riyadh_today(),
    'shifts', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'name_en', s.name_en, 'start', s.start_time, 'end', s.end_time, 'days', s.work_days) order by s.start_time, s.name)
                         from public.shifts s where s.company_id = p_company), '[]'::jsonb),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'emp_no', e.emp_no, 'full_name', e.full_name, 'full_name_en', e.full_name_en, 'lvl', t.lvl, 'base', (public.employee_shift(e.id)).id,
        'days', coalesce((select jsonb_agg(jsonb_build_object('d', r.day, 's', r.shift_id, 'off', r.off) order by r.day) from public.shift_roster r where r.employee_id = e.id and r.day between p_from and p_to), '[]'::jsonb),
        'leave', coalesce((select jsonb_agg(jsonb_build_object('from', q.from_date, 'to', q.to_date)) from public.requests q where q.employee_id = e.id and q.kind = 'leave' and q.status = 'approved'
                             and q.from_date <= p_to and q.to_date >= p_from), '[]'::jsonb))
      order by t.lvl, e.emp_no) from public.team_scope(p_company, p_all) t join public.employees e on e.id = t.emp), '[]'::jsonb));
end $$;
-- the manager assigns shifts to people under him (whole tree), from today on, up to 63 days at a time; a null in p_shifts = a day off.
-- Never his own days (not_own_pay, 0267); past days stay with HR (they change absences and pay).
create or replace function public.team_roster_set(p_company uuid, p_emps uuid[], p_from date, p_to date, p_shifts uuid[], p_every int) returns int language plpgsql security definer set search_path = public as $$
declare me uuid := public.team_need(p_company); dd date; n int := 0; k int; sh uuid; e uuid; a public.attendance;
begin
  if not coalesce((select mgr_roster from public.companies where id = p_company), false) then raise exception 'توزيع الورديات للموارد البشرية في منشأتك' using errcode = '42501'; end if;
  if coalesce(cardinality(p_emps), 0) = 0 then raise exception 'اختر موظفا واحدا على الأقل'; end if;
  if me = any(p_emps) then raise exception 'سجلك أنت يعدّله المالك أو يُعتمد بطلب يوافق عليه غيرك' using errcode = '42501'; end if;
  if exists(select 1 from unnest(p_emps) x where x not in (select t.emp from public.team_scope(p_company, true) t)) then raise exception 'الموظف ليس من فريقك' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from then raise exception 'حدد الفترة'; end if;
  if p_from < public.riyadh_today() then raise exception 'الأيام الماضية تعدّلها الموارد البشرية'; end if;
  if p_to - p_from > 62 then raise exception 'الفترة حتى 63 يوما'; end if;
  if coalesce(cardinality(p_shifts), 0) = 0 then raise exception 'اختر وردية واحدة على الأقل'; end if;
  if coalesce(p_every, 0) < 1 or p_every > 31 then raise exception 'التبديل كل 1 إلى 31 يوما'; end if;
  if exists(select 1 from unnest(p_shifts) x where x is not null and not exists(select 1 from public.shifts s where s.id = x and s.company_id = p_company)) then raise exception 'الوردية ليست من المنشأة'; end if;
  foreach e in array p_emps loop
    perform public.not_own_pay(p_company, e);
    dd := p_from;
    while dd <= p_to loop
      k := ((dd - p_from) / p_every) % cardinality(p_shifts) + 1; sh := p_shifts[k];
      insert into public.shift_roster(company_id, employee_id, day, shift_id, off) values (p_company, e, dd, sh, sh is null)
      on conflict (employee_id, day) do update set shift_id = excluded.shift_id, off = excluded.off, created_by = (select auth.uid());
      select * into a from public.attendance where employee_id = e and day = dd;
      if found then update public.attendance set shift_id = coalesce(sh, shift_id) where id = a.id; perform public.att_recalc(a.id); end if;
      n := n + 1; dd := dd + 1;
    end loop;
  end loop;
  return n;
end $$;

/* ============================ 7. the team's training and documents ============================ */
create or replace function public.team_dev(p_company uuid, p_all boolean) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d date := public.riyadh_today();
begin
  perform public.team_need(p_company);
  return coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'emp_no', e.emp_no, 'full_name', e.full_name, 'full_name_en', e.full_name_en, 'job_title', e.job_title, 'lvl', t.lvl,
      'trainings', coalesce((select jsonb_agg(jsonb_build_object('title', tr.title, 'title_en', tr.title_en, 'from', tr.start_date, 'to', tr.end_date, 'hours', tr.hours, 'status', ta.status, 'cert_expiry', ta.cert_expiry) order by tr.start_date desc)
          from public.training_attendees ta join public.trainings tr on tr.id = ta.training_id
         where ta.employee_id = e.id and (tr.start_date >= d - 365 or tr.end_date >= d - 365 or ta.cert_expiry >= d - 30)), '[]'::jsonb),
      'courses', coalesce((select jsonb_agg(jsonb_build_object('title', c.title, 'due', ca.due_on,
            'passed', exists(select 1 from public.course_attempts x where x.course_id = c.id and x.employee_id = e.id and x.passed)) order by ca.due_on nulls last)
          from public.course_assignments ca join public.courses c on c.id = ca.course_id where ca.employee_id = e.id), '[]'::jsonb),
      'docs', coalesce((select jsonb_agg(jsonb_build_object('t', x.doc_type, 'title', x.title, 'title_en', x.title_en, 'd', x.expiry_date) order by x.expiry_date)
          from public.employee_documents x where x.employee_id = e.id and x.expiry_date is not null and x.expiry_date <= d + 90
           and not exists(select 1 from public.employee_documents y where y.employee_id = e.id and y.doc_type = x.doc_type and y.doc_type <> 'other' and y.expiry_date > x.expiry_date)), '[]'::jsonb))
      order by t.lvl, e.emp_no)
    from public.team_scope(p_company, p_all) t join public.employees e on e.id = t.emp), '[]'::jsonb);
end $$;

/* ============================ 8. team announcements and logged messages to the manager ============================ */
create table if not exists public.team_msgs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('ann', 'msg')),                     -- ann = manager → his team; msg = employee → his direct manager
  from_user uuid default auth.uid(), from_emp uuid not null references public.employees(id) on delete cascade, from_name text,
  to_emp uuid references public.employees(id) on delete set null,       -- msg: the manager at the time of sending
  recipients uuid[] not null default '{}',                              -- ann: the team at the time of sending; msg: the manager
  scope text check (scope is null or scope in ('direct', 'all')),
  subject text not null check (length(btrim(subject)) between 2 and 150),
  body text not null check (length(btrim(body)) between 2 and 4000),
  created_at timestamptz not null default now(),
  status text not null default 'open' check (status in ('open', 'answered', 'sent')),
  reply text check (reply is null or length(reply) <= 4000), reply_at timestamptz, reply_by uuid, reply_name text,
  check ((kind = 'msg') = (to_emp is not null))
);
create index if not exists team_msgs_co on public.team_msgs(company_id, created_at desc);
create index if not exists team_msgs_from on public.team_msgs(from_emp, created_at desc);
create index if not exists team_msgs_to on public.team_msgs(to_emp, created_at desc);
create index if not exists team_msgs_rcpt on public.team_msgs using gin(recipients);
create table if not exists public.team_msg_reads (
  msg_id uuid not null references public.team_msgs(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  read_at timestamptz not null default now(),
  primary key (msg_id, employee_id)
);
create index if not exists team_msg_reads_emp on public.team_msg_reads(employee_id);
create index if not exists team_msg_reads_co on public.team_msg_reads(company_id);
-- no direct reads or writes: the parties only, through the functions (like the confidential reports, 0154)
alter table public.team_msgs enable row level security;
alter table public.team_msg_reads enable row level security;
revoke all on public.team_msgs, public.team_msg_reads from public, anon, authenticated;

create or replace function public.team_ann_send(p_company uuid, p_all boolean, p_subject text, p_body text) returns uuid language plpgsql security definer set search_path = public as $$
declare me uuid := public.team_need(p_company); rc uuid[]; v uuid;
begin
  select array_agg(t.emp) into rc from public.team_scope(p_company, p_all) t join public.employees e on e.id = t.emp where e.hire_date <= public.riyadh_today();
  if coalesce(cardinality(rc), 0) = 0 then raise exception 'لا يوجد في فريقك من يصله الإعلان' using errcode = '42501'; end if;
  insert into public.team_msgs(company_id, kind, from_emp, from_name, recipients, scope, subject, body, status)
  values (p_company, 'ann', me, public.signer_name(p_company), rc, case when coalesce(p_all, false) then 'all' else 'direct' end, btrim(coalesce(p_subject, '')), btrim(coalesce(p_body, '')), 'sent')
  returning id into v;
  return v;
end $$;
create or replace function public.team_msg_send(p_company uuid, p_subject text, p_body text) returns uuid language plpgsql security definer set search_path = public as $$
declare me uuid := public.team_need(p_company); mg uuid; v uuid;
begin
  select e.manager_id into mg from public.employees e join public.employees m on m.id = e.manager_id
   where e.id = me and m.company_id = p_company and (m.end_date is null or m.end_date >= public.riyadh_today());
  if mg is null or mg = me then raise exception 'لا يوجد مدير مباشر في ملفك، راجع الموارد البشرية'; end if;
  insert into public.team_msgs(company_id, kind, from_emp, from_name, to_emp, recipients, subject, body)
  values (p_company, 'msg', me, public.signer_name(p_company), mg, array[mg], btrim(coalesce(p_subject, '')), btrim(coalesce(p_body, '')))
  returning id into v;
  return v;
end $$;
-- the manager it was sent to answers once; the message and the answer stay as sent
create or replace function public.team_msg_reply(p_id uuid, p_reply text) returns void language plpgsql security definer set search_path = public as $$
declare m public.team_msgs;
begin
  select * into m from public.team_msgs where id = p_id for update;
  if m.id is null or m.kind <> 'msg' or not coalesce(m.to_emp = public.my_employee(m.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if m.status <> 'open' then raise exception 'تم الرد على هذه الرسالة'; end if;
  if length(btrim(coalesce(p_reply, ''))) not between 2 and 4000 then raise exception 'اكتب الرد'; end if;
  update public.team_msgs set status = 'answered', reply = btrim(p_reply), reply_at = now(), reply_by = (select auth.uid()), reply_name = public.signer_name(m.company_id) where id = p_id;
end $$;
create or replace function public.team_msg_read(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare m public.team_msgs; me uuid;
begin
  select * into m from public.team_msgs where id = p_id;
  me := public.my_employee(m.company_id);
  if m.id is null or me is null or not (me = any(m.recipients) or me = m.from_emp) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.team_msg_reads(msg_id, company_id, employee_id) values (p_id, m.company_id, me) on conflict do nothing;
end $$;
-- what reached me (announcements of my managers, messages to me as a manager, answers to mine) and what I sent, with who read it
create or replace function public.team_msg_list(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.team_need(p_company);
begin
  return jsonb_build_object(
    'manager', (select jsonb_build_object('id', m.id, 'full_name', m.full_name, 'full_name_en', m.full_name_en) from public.employees e join public.employees m on m.id = e.manager_id where e.id = me),
    'team', exists(select 1 from public.team_scope(p_company, false)),
    'inbox', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'kind', x.kind, 'from_name', x.from_name, 'subject', x.subject, 'body', x.body, 'at', x.created_at, 'status', x.status,
        'reply', x.reply, 'reply_at', x.reply_at, 'read', exists(select 1 from public.team_msg_reads r where r.msg_id = x.id and r.employee_id = me)) order by x.created_at desc)
      from (select * from public.team_msgs where company_id = p_company and me = any(recipients) order by created_at desc limit 300) x), '[]'::jsonb),
    'sent', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'kind', x.kind, 'subject', x.subject, 'body', x.body, 'at', x.created_at, 'status', x.status, 'scope', x.scope,
        'to_name', (select full_name from public.employees where id = x.to_emp), 'reply', x.reply, 'reply_name', x.reply_name, 'reply_at', x.reply_at,
        'n', cardinality(x.recipients), 'n_read', (select count(*) from public.team_msg_reads r where r.msg_id = x.id and r.employee_id = any(x.recipients)),
        'seen', exists(select 1 from public.team_msg_reads r where r.msg_id = x.id and r.employee_id = me)) order by x.created_at desc)
      from (select * from public.team_msgs where company_id = p_company and from_emp = me order by created_at desc limit 300) x), '[]'::jsonb));
end $$;
-- for the menu and the home page: unread announcements and messages, and answers to my messages not seen yet
create or replace function public.team_msg_unread(p_company uuid) returns int language sql stable security definer set search_path = public as $$
  select coalesce((select count(*)::int from public.team_msgs x where x.company_id = p_company and public.my_employee(p_company) = any(x.recipients)
            and not exists(select 1 from public.team_msg_reads r where r.msg_id = x.id and r.employee_id = public.my_employee(p_company))), 0)
       + coalesce((select count(*)::int from public.team_msgs x where x.company_id = p_company and x.kind = 'msg' and x.status = 'answered' and x.from_emp = public.my_employee(p_company)
            and not exists(select 1 from public.team_msg_reads r where r.msg_id = x.id and r.employee_id = x.from_emp and r.read_at >= x.reply_at)), 0)
$$;
-- an answer seen by the sender: his read time moves past the answer
create or replace function public.team_msg_seen(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare m public.team_msgs;
begin
  select * into m from public.team_msgs where id = p_id;
  if m.id is null or not coalesce(m.from_emp = public.my_employee(m.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.team_msg_reads(msg_id, company_id, employee_id) values (p_id, m.company_id, m.from_emp)
  on conflict (msg_id, employee_id) do update set read_at = now() where team_msg_reads.msg_id = p_id and team_msg_reads.employee_id = m.from_emp;
end $$;

/* ============================ 3. the employee's home summary ============================ */
create or replace function public.my_home(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.team_need(p_company); d date := public.riyadh_today(); e public.employees;
begin
  select * into e from public.employees where id = me;
  return jsonb_build_object(
    'slip', (select jsonb_build_object('run', r.id, 'year', r.year, 'month', r.month, 'net', l.net, 'gross', l.gross + coalesce(l.arrears, 0), 'status', r.status, 'pay_date', r.pay_date)
               from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id where l.employee_id = me and r.status in ('approved', 'paid') order by r.year desc, r.month desc limit 1),
    'requests', coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'kind', q.kind, 'sub', q.sub, 'status', q.status, 'from', q.from_date, 'to', q.to_date, 'amount', q.amount, 'at', q.created_at) order by q.created_at desc)
               from (select * from public.requests where employee_id = me order by created_at desc limit 5) q), '[]'::jsonb),
    'pending', (select count(*) from public.requests where employee_id = me and status = 'pending'),
    'leave', (select jsonb_build_object('from', q.from_date, 'to', q.to_date, 'sub', q.sub) from public.requests q
               where q.employee_id = me and q.kind = 'leave' and q.status = 'approved' and q.to_date >= d order by q.from_date limit 1),
    'docs', coalesce((select jsonb_agg(jsonb_build_object('t', x.doc_type, 'title', x.title, 'title_en', x.title_en, 'd', x.expiry_date) order by x.expiry_date)
               from public.employee_documents x where x.employee_id = me and x.expiry_date is not null and x.expiry_date <= d + 60
                and not exists(select 1 from public.employee_documents y where y.employee_id = me and y.doc_type = x.doc_type and y.doc_type <> 'other' and y.expiry_date > x.expiry_date)), '[]'::jsonb),
    'contract_end', (select min(c.end_date) from public.contracts c where c.employee_id = me and c.status = 'active' and c.end_date between d and d + 90),
    'probation_end', case when e.probation_end >= d then e.probation_end end,
    'courses', (select count(*) from public.course_assignments ca join public.courses c on c.id = ca.course_id
                 where ca.employee_id = me and c.active and not exists(select 1 from public.course_attempts x where x.course_id = ca.course_id and x.employee_id = me and x.passed)),
    'talks', (select count(*) from public.safety_talk_att a where a.employee_id = me and a.ack_at is null),
    'msgs', public.team_msg_unread(p_company));
end $$;

/* ============================ 9. HR «ابدأ هنا» ============================ */
create or replace function public.hr_start(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare c public.companies; d date := public.riyadh_today();
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into c from public.companies where id = p_company;
  return (with act as (select * from public.employees e where e.company_id = p_company and e.hire_date <= d and (e.end_date is null or e.end_date >= d))
    select jsonb_build_object(
      'branches', (select count(*) from public.branches where company_id = p_company),
      'departments', (select count(*) from public.departments where company_id = p_company),
      'heads', (select count(*) from public.departments where company_id = p_company and head_id is not null),
      'employees', (select count(*) from act),
      'no_manager', (select count(*) from act where manager_id is null) - least(1, (select count(*) from act)),
      'no_iban', (select count(*) from act where iban is null),
      'no_id', (select count(*) from act where national_id is null),
      'no_contract', (select count(*) from act a where not exists(select 1 from public.contracts k where k.employee_id = a.id and k.status = 'active')),
      'users', (select count(*) from public.members where company_id = p_company and employee_id is not null),
      'grades', (select count(*) from public.job_grades where company_id = p_company),
      'positions', (select count(*) from public.positions where company_id = p_company),
      'att', c.att_enabled, 'shifts', (select count(*) from public.shifts where company_id = p_company), 'sites', (select count(*) from public.work_sites where company_id = p_company),
      'holidays', (select count(*) from public.holidays where company_id = p_company and day >= make_date(extract(year from d)::int, 1, 1)),
      'leave_pol', (select count(*) from public.leave_policies where company_id = p_company),
      'work_reg', c.work_reg is not null, 'policies', (select count(*) from public.policies where company_id = p_company),
      'workflows', (select count(*) from public.workflows where company_id = p_company),
      'runs', (select count(*) from public.payroll_runs where company_id = p_company), 'runs_ok', (select count(*) from public.payroll_runs where company_id = p_company and status in ('approved', 'paid')),
      'docs', (select count(*) from public.employee_documents where company_id = p_company),
      'docs_due', (select count(*) from public.employee_documents x join act a on a.id = x.employee_id where x.expiry_date is not null and x.expiry_date <= d + 30),
      'insurance', (select count(*) from public.insurance_policies where company_id = p_company),
      'onboard', (select count(*) from public.onboard_templates where company_id = p_company),
      'cycles', (select count(*) from public.review_cycles where company_id = p_company),
      'trainings', (select count(*) from public.trainings where company_id = p_company),
      'checklists', (select count(*) from public.safety_checklists where company_id = p_company and active),
      'pending', (select count(*) from public.requests where company_id = p_company and status = 'pending')));
end $$;

/* ============================ guards, audit and grants ============================ */
do $$
declare t text;
begin
  foreach t in array array['safety_checklists','safety_inspections','safety_insp_photos','team_msgs','team_msg_reads'] loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
  end loop;
  -- the audit log keeps who changed a checklist or closed an inspection; the messages are their own record (never changed but by the answer)
  foreach t in array array['safety_checklists','safety_inspections'] loop
    execute format('drop trigger if exists %I on public.%I', 'audit_' || t, t);
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t);
  end loop;
end $$;
drop function public.c03_patch(regprocedure, text[]);

revoke all on function public.safety_next_due(text, date, date), public.next_yearly(date, date) from public, anon;
grant execute on function public.safety_next_due(text, date, date), public.next_yearly(date, date) to authenticated;   -- pure
revoke all on function public.safety_people(uuid), public.safety_cl_save(uuid, uuid, jsonb), public.safety_cl_active(uuid, boolean), public.safety_insp_submit(uuid, uuid, jsonb, jsonb), public.safety_insp_action(uuid, jsonb),
  public.safety_insp_close(uuid, text), public.safety_insp_due(uuid), public.team_people(uuid, boolean), public.team_today(uuid, boolean), public.mgr_roster_set(uuid, boolean),
  public.team_roster(uuid, boolean, date, date), public.team_roster_set(uuid, uuid[], date, date, uuid[], int), public.team_dev(uuid, boolean), public.team_ann_send(uuid, boolean, text, text),
  public.team_msg_send(uuid, text, text), public.team_msg_reply(uuid, text), public.team_msg_read(uuid), public.team_msg_list(uuid), public.team_msg_unread(uuid), public.team_msg_seen(uuid),
  public.my_home(uuid), public.hr_start(uuid) from public, anon;
grant execute on function public.safety_people(uuid), public.safety_cl_save(uuid, uuid, jsonb), public.safety_cl_active(uuid, boolean), public.safety_insp_submit(uuid, uuid, jsonb, jsonb), public.safety_insp_action(uuid, jsonb),
  public.safety_insp_close(uuid, text), public.safety_insp_due(uuid), public.team_people(uuid, boolean), public.team_today(uuid, boolean), public.mgr_roster_set(uuid, boolean),
  public.team_roster(uuid, boolean, date, date), public.team_roster_set(uuid, uuid[], date, date, uuid[], int), public.team_dev(uuid, boolean), public.team_ann_send(uuid, boolean, text, text),
  public.team_msg_send(uuid, text, text), public.team_msg_reply(uuid, text), public.team_msg_read(uuid), public.team_msg_list(uuid), public.team_msg_unread(uuid), public.team_msg_seen(uuid),
  public.my_home(uuid), public.hr_start(uuid) to authenticated;
notify pgrst, 'reload schema';
