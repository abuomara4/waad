-- 0362: face matching at the punch, an option each company chooses (owner's decision 2026-12-26). Off by default.
--  * It runs on the employee's own phone (site/app/face, loaded only then). The database receives a template (128 numbers) once, and after
--    a punch only the result, a band and the model's version. A template is read back by its owner's own session only: no grant, no policy.
--  * Explicit consent by the employee, withdrawn as easily and at any time; withdrawal deletes the template and the reference photo at once
--    (Implementing Regulations of the Personal Data Protection Law, Art. 11(2)(a) and Art. 12; biometric data = sensitive data, Law Art. 1).
--    Nothing records a refusal or a reason, and managers read one neutral state for everyone who does not use it.
--  * The machine never refuses a punch and never touches pay: «different» / «unclear» only puts the punch in #/attfaces, a person decides.
--    A phone can lie, so the server writes «unchecked» itself at the punch; the phone may replace it once, within ten minutes.
--  * Punch photos are no longer read from the tables: att_photos() answers whoever may see them (the named reviewers, where the company
--    named some) and writes the access log. A new column of public.attendance needs its own «grant select (col)» (tests fail until then).
--  * The photo requirement (0173 att_selfie): an employee who asks to punch without a photo has it at once, HR cannot turn it back on
--    (att_photo_free) and only tells him which other way to use; HR may also lift it for anyone. No reason anywhere.

/* ================= 1. tables ================= */
create table if not exists public.face_settings (
  company_id uuid primary key references public.companies(id) on delete cascade,
  enabled boolean not null default false,
  keep_days int not null default 90 check (keep_days between 30 and 365),      -- the results
  off_branches uuid[] not null default '{}',
  notice_ver text, on_by uuid, on_name text, on_at timestamptz, updated_at timestamptz not null default now());
-- who sees the punch photos of whom; no row covering a person = HR as before
create table if not exists public.face_reviewers (
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  covers text not null default 'all' check (covers in ('all','f','m')),
  added_by uuid default auth.uid(), added_at timestamptz not null default now(),
  primary key (company_id, user_id));
create index if not exists face_reviewers_user on public.face_reviewers(user_id);
-- the proof of a consent; how it ended (withdrawn, option off, service ended) is not written
create table if not exists public.face_consents (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  ver text not null, keep_days int not null, given_at timestamptz not null default now(), ended_at timestamptz);
create unique index if not exists face_consents_live on public.face_consents(employee_id) where ended_at is null;
create index if not exists face_consents_emp on public.face_consents(employee_id);
create index if not exists face_consents_co on public.face_consents(company_id);
create table if not exists public.face_templates (
  employee_id uuid primary key references public.employees(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  tpl real[] not null check (cardinality(tpl) = 128),
  model text not null check (length(model) between 1 and 60),
  photo text check (photo is null or (photo ~ '^data:image/jpeg;base64,' and length(photo) between 1000 and 150000)),   -- until HR confirms it, then it is the reference
  status text not null default 'wait' check (status in ('wait','ok')),
  made_at timestamptz not null default now(), ok_by uuid, ok_at timestamptz);
create index if not exists face_templates_co on public.face_templates(company_id);
create table if not exists public.face_off (       -- HR switched it off for one person
  employee_id uuid primary key references public.employees(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  set_by uuid default auth.uid(), at timestamptz not null default now());
create index if not exists face_off_co on public.face_off(company_id);
create table if not exists public.att_photo_free ( -- he asked to punch without a photo: true from that moment until he takes it back himself
  employee_id uuid primary key references public.employees(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade, at timestamptz not null default now(),
  way text check (way in ('phone','kiosk','device')), way_by uuid, way_at timestamptz);   -- HR's answer: how he punches instead
create index if not exists att_photo_free_co on public.att_photo_free(company_id);
create table if not exists public.att_face_auto (
  att_id uuid not null references public.attendance(id) on delete cascade,
  side text not null check (side in ('in','out')),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  result text not null default 'unchecked' check (result in ('match','different','unclear','unchecked')),
  why text check (why in ('missing','offline','no_photo','model','slow','no_face','many_faces')),
  band text check (band in ('0-0.4','0.4-0.5','0.5-0.6','0.6+')),
  model text check (model is null or length(model) <= 60),
  at timestamptz not null default now(), del_on date not null,
  primary key (att_id, side));
create index if not exists att_face_auto_co on public.att_face_auto(company_id, at);
create index if not exists att_face_auto_emp on public.att_face_auto(employee_id);
create index if not exists att_face_auto_del on public.att_face_auto(del_on);

do $$
declare t text; a text[] := public.ro_exempt();
begin
  foreach t in array array['face_settings','face_reviewers','face_consents','face_templates','face_off','att_photo_free','att_face_auto'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
  -- a person withdraws, and the option is switched off, even when the company is read-only; the functions check everything else (ro_check)
  foreach t in array array['face_settings','face_consents','face_templates','face_off','att_photo_free','att_face_refs'] loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    if not t = any(a) then a := array_append(a, t); end if;
  end loop;
  execute format('create or replace function public.ro_exempt() returns text[] language sql immutable set search_path = public as %L', 'select ' || quote_literal(a::text) || '::text[]');
  foreach t in array array['face_reviewers','att_face_auto'] loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
  end loop;
  foreach t in array array['face_settings','face_reviewers'] loop
    execute format('drop trigger if exists %I on public.%I', 'audit_' || t, t);
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t);
  end loop;
end $$;
revoke all on function public.ro_exempt() from public, anon, authenticated;

grant select on public.face_settings, public.face_reviewers, public.att_face_auto to authenticated;   -- the other four: nobody reads them, only the functions below
drop policy if exists face_settings_r on public.face_settings;
create policy face_settings_r on public.face_settings for select to authenticated using (company_id in (select public.role_cos(array['owner','admin','hr'])));
drop policy if exists face_reviewers_r on public.face_reviewers;
create policy face_reviewers_r on public.face_reviewers for select to authenticated using (company_id in (select public.role_cos(array['owner','admin'])));
drop policy if exists att_face_auto_r on public.att_face_auto;
create policy att_face_auto_r on public.att_face_auto for select to authenticated using (
  ((company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_att')))
    and (company_id in (select public.unscoped_cos()) or public.emp_branch_ok(company_id, employee_id)))
  or employee_id in (select public.my_emp_ids()));

/* ================= 2. the punch photos are read through att_photos() only ================= */
-- an audit entry as a reader sees it: a punch photo in it is replaced by words, the entry itself is not changed
create or replace function public.audit_shown(p_entity text, d jsonb) returns jsonb language plpgsql immutable set search_path = public as $$
declare k text; g text;
begin
  if p_entity is distinct from 'attendance' or d is null or jsonb_typeof(d) <> 'object' then return d; end if;
  foreach k in array array['in_photo','out_photo'] loop
    if d->>k is not null then d := jsonb_set(d, array[k], '"صورة محجوبة"'); end if;
    foreach g in array array['old','new'] loop if d->g->>k is not null then d := jsonb_set(d, array[g, k], '"صورة محجوبة"'); end if; end loop;
  end loop;
  return d;
end $$;
revoke all on function public.audit_shown(text, jsonb) from public, anon, authenticated;
do $$
declare cols text;
begin
  select string_agg(quote_ident(attname), ', ' order by attnum) into cols from pg_attribute
   where attrelid = 'public.attendance'::regclass and attnum > 0 and not attisdropped and attname not in ('in_photo','out_photo');
  revoke select on public.attendance from authenticated;
  execute format('grant select (%s) on public.attendance to authenticated', cols);
  revoke select on public.att_face_refs from authenticated;
  grant select (employee_id, company_id, set_by, set_name, set_at) on public.att_face_refs to authenticated;
end $$;
-- the audit log kept a copy of every punch photo, read by any admin: from now on it does not
do $$
declare d text; n text;
begin
  d := pg_get_functiondef('public.audit_trigger()'::regprocedure);
  n := replace(d, '''text_body'']', '''text_body'',''in_photo'',''out_photo'']');
  if n = d then raise exception '0362: audit_trigger changed'; end if;
  execute n;
  -- the entries of before 0362 still hold the photos. No row is changed: every reader gets the words «صورة محجوبة» instead (fp_val: the
  -- change-history screens; audit_shown: the exports), and the table itself does not give such a row (policy audit_photo_hide below)
  d := pg_get_functiondef('public.fp_val(text[],text,text,text)'::regprocedure);
  n := replace(d, 'select case when p_value is null or', 'select case when p_entity = ''attendance'' and p_field in (''in_photo'', ''out_photo'') and p_value is not null then ''صورة محجوبة'' when p_value is null or');
  if n = d then raise exception '0362: fp_val changed'; end if;
  execute n;
  -- the file handed over for a data-subject request (0296): built from every table with an employee_id, so the template would have been in it
  d := pg_get_functiondef('public.dsr_export(uuid,uuid)'::regprocedure);
  n := replace(d, '(''audit_log'',''access_log'',''zatca_unit_secrets'')', '(''audit_log'',''access_log'',''zatca_unit_secrets'',''face_templates'',''face_consents'',''face_off'',''att_photo_free'')');
  n := replace(n, '- ''''photo''''), ''''[]'''')', '- ''''photo'''' - ''''in_photo'''' - ''''out_photo''''), ''''[]'''')');
  if n !~ 'face_templates' or n !~ 'out_photo' then raise exception '0362: dsr_export changed'; end if;
  execute n;
  -- the recycle bin asked for a grant on the whole table; attendance now has one per column
  d := pg_get_functiondef('public.trash_ok_table(text)'::regprocedure);
  n := replace(d, 'then has_table_privilege(''authenticated'', format(''public.%I'', p_t), ''SELECT'')', 'then has_table_privilege(''authenticated'', format(''public.%I'', p_t), ''SELECT'') or p_t = ''attendance''');
  if n = d then raise exception '0362: trash_ok_table changed'; end if;
  execute n;
  -- the templates are never exported, nor the consents (they would tell who withdrew); photos follow the named reviewers
  d := pg_get_functiondef('public.company_export_data(uuid,boolean)'::regprocedure);
  n := replace(d, '''file_sweep_key''', '''file_sweep_key'', ''face_templates'', ''face_consents'', ''att_photo_free''');
  n := replace(n, 'public.export_scrub(x.data, x.entity)', 'public.audit_shown(x.entity, public.export_scrub(x.data, x.entity))');
  n := replace(n, 'and (public.export_secret_col(t.tbl, a.attname)', 'and (public.export_secret_col(t.tbl, a.attname)
              or (t.tbl in (''attendance'', ''att_face_refs'') and a.attname in (''in_photo'', ''out_photo'', ''photo'') and exists(select 1 from public.face_reviewers fr where fr.company_id = p_company))');
  if n !~ 'face_templates' or n !~ 'face_reviewers' or n !~ 'audit_shown' then raise exception '0362: company_export_data changed'; end if;
  execute n;
  -- «مدة حفظ البيانات»: the punch photos have a period too, set by the company (none = kept, as before)
  d := pg_get_functiondef('public.retention_set(uuid,jsonb)'::regprocedure);
  n := replace(d, '''mail_apps'']', '''mail_apps'',''att_photos'']');
  if n = d then raise exception '0362: retention_set changed'; end if;
  execute n;
  d := pg_get_functiondef('public.retention_apply(uuid,boolean)'::regprocedure);
  n := replace(d, 'if public.legal_hold_pauses(p_company) then out :=', 'd := nullif(r->>''att_photos'', '''')::int;   -- 0362: the photo goes, the punch stays
  if d is not null then
    if p_delete then update public.attendance set in_photo = null, out_photo = null where company_id = p_company and day < public.riyadh_today() - d and (in_photo is not null or out_photo is not null); get diagnostics n = row_count;
    else select count(*) into n from public.attendance where company_id = p_company and day < public.riyadh_today() - d and (in_photo is not null or out_photo is not null); end if;
    out := out || jsonb_build_object(''att_photos'', n); end if;
  if public.legal_hold_pauses(p_company) then out :=');
  if n = d then raise exception '0362: retention_apply changed'; end if;
  execute n;
end $$;

drop policy if exists audit_photo_hide on public.audit_log;
create policy audit_photo_hide on public.audit_log as restrictive for select to authenticated using (
  entity <> 'attendance' or coalesce(data->>'in_photo', data->>'out_photo', data->'old'->>'in_photo', data->'old'->>'out_photo', data->'new'->>'in_photo', data->'new'->>'out_photo') is null);
-- the old photos go by themselves with the new period (0362 «att_photos»): only the photo changes, so nothing of the day is counted again.
-- attendance_flex (0298) recounted late / early / extra on ANY update, with the shift's rules of today
drop trigger if exists attendance_flex on public.attendance;
create trigger attendance_flex before update on public.attendance for each row
  when ((new.in_photo is not distinct from old.in_photo and new.out_photo is not distinct from old.out_photo) or new.check_in is distinct from old.check_in or new.check_out is distinct from old.check_out)
  execute function public.attendance_flex();

/* ================= 3. who may do what ================= */
-- is the option on for this person: the company's switch, his branch, HR's switch for him, in service
create or replace function public.face_on(p_emp uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select s.enabled and not coalesce(e.branch_id = any(s.off_branches), false) and (e.end_date is null or e.end_date >= public.riyadh_today())
      and not exists(select 1 from public.face_off o where o.employee_id = e.id)
    from public.employees e join public.face_settings s on s.company_id = e.company_id where e.id = p_emp), false) $$;
-- the employees (by the gender in their file) whose photos the caller sees: named reviewers where some cover them, otherwise HR as before
create or replace function public.face_cover(p_company uuid) returns text[] language sql stable security definer set search_path = public as $$
  select array(select g from unnest(array['f','m']) g where coalesce(case
      when exists(select 1 from public.face_reviewers r where r.company_id = p_company and r.covers in ('all', g))
        then public.is_member(p_company) and exists(select 1 from public.face_reviewers r where r.company_id = p_company and r.user_id = (select auth.uid()) and r.covers in ('all', g))
      else public.hr4_can(p_company, 'hr_att') end, false)) $$;
create or replace function public.att_face_can(p_company uuid, p_emp uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(exists(select 1 from public.employees e where e.id = p_emp and e.company_id = p_company and e.gender = any(public.face_cover(p_company)))
    and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, p_emp))
    and p_emp is distinct from public.my_employee(p_company), false) $$;
-- HR for one person: the switch and the photo requirement (nobody for himself but the owner)
create or replace function public.face_hr_emp(p_emp uuid) returns uuid language plpgsql stable security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.employees where id = p_emp;
  if c is null or not coalesce(public.hr4_can(c, 'hr_att') and public.emp_branch_ok(c, p_emp)
      and (p_emp is distinct from public.my_employee(c) or public.has_role(c, array['owner'])), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return c;
end $$;
-- deletes a person's face data: the template, the reference photo; the consent ends. Someone who never used face matching keeps the
-- reference photo HR chose for its own review (0337)
create or replace function public.face_wipe(p_emp uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.face_templates where employee_id = p_emp) and not exists(select 1 from public.face_consents where employee_id = p_emp and ended_at is null) then return; end if;
  delete from public.face_templates where employee_id = p_emp;
  delete from public.att_face_refs where employee_id = p_emp;
  update public.face_consents set ended_at = now() where employee_id = p_emp and ended_at is null;
end $$;
revoke all on function public.face_on(uuid), public.face_cover(uuid), public.att_face_can(uuid, uuid), public.face_hr_emp(uuid), public.face_wipe(uuid) from public, anon, authenticated;

/* ================= 4. the company's setting ================= */
create or replace function public.face_setup_get(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare own boolean := coalesce(public.has_role(p_company, array['owner','admin']), false); s public.face_settings;
begin
  if not coalesce(public.hr4_can(p_company, 'hr_att'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into s from public.face_settings where company_id = p_company;
  return jsonb_build_object('edit', own, 'enabled', coalesce(s.enabled, false), 'keep_days', coalesce(s.keep_days, 90), 'off_branches', to_jsonb(coalesce(s.off_branches, '{}')), 'on_name', s.on_name, 'on_at', s.on_at,
    'reviewers', case when own then coalesce((select jsonb_agg(jsonb_build_object('user', r.user_id, 'covers', r.covers, 'live', m.user_id is not null and public.member_live(m.employee_id, m.role),
        'name', coalesce(e.full_name, u.email)) order by coalesce(e.full_name, u.email)) from public.face_reviewers r join auth.users u on u.id = r.user_id
        left join public.members m on m.company_id = r.company_id and m.user_id = r.user_id left join public.employees e on e.id = m.employee_id where r.company_id = p_company), '[]') end,
    'staff', case when own then coalesce((select jsonb_agg(jsonb_build_object('user', m.user_id, 'name', coalesce(e.full_name, u.email)) order by coalesce(e.full_name, u.email))
        from public.members m join auth.users u on u.id = m.user_id left join public.employees e on e.id = m.employee_id where m.company_id = p_company and public.member_live(m.employee_id, m.role)), '[]') end);
end $$;
-- p: enabled, notice (true: the notice was read), keep_days, off_branches. Switching off deletes every template and reference at once.
create or replace function public.face_setup_set(p_company uuid, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare v_on boolean := coalesce((p->>'enabled')::boolean, false); d int := coalesce(nullif(p->>'keep_days', '')::int, 90); br uuid[]; was boolean; x uuid;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'تفعيل مطابقة الوجه للمالك أو مدير النظام' using errcode = '42501'; end if;
  select enabled into was from public.face_settings where company_id = p_company;
  if v_on then
    perform public.ro_check(p_company);
    if not coalesce(was, false) and not coalesce((p->>'notice')::boolean, false) then raise exception 'اقرأ التنبيه ووافق عليه قبل التفعيل'; end if;
    if d not between 30 and 365 then raise exception 'مدة حفظ النتائج بين 30 و365 يوما'; end if;
    br := array(select b.id from public.branches b where b.company_id = p_company and coalesce(p->'off_branches', '[]') ? b.id::text);
    insert into public.face_settings(company_id, enabled, keep_days, off_branches, notice_ver, on_by, on_name, on_at)
    values (p_company, true, d, br, '2026-12', auth.uid(), public.signer_name(p_company), now())
    on conflict (company_id) do update set enabled = true, keep_days = excluded.keep_days, off_branches = excluded.off_branches, updated_at = now(),
      notice_ver = excluded.notice_ver, on_by = case when face_settings.enabled then face_settings.on_by else excluded.on_by end,
      on_name = case when face_settings.enabled then face_settings.on_name else excluded.on_name end, on_at = case when face_settings.enabled then face_settings.on_at else excluded.on_at end;
  else
    update public.face_settings set enabled = false, updated_at = now() where company_id = p_company;
  end if;
  for x in select c.employee_id from public.face_consents c where c.company_id = p_company and c.ended_at is null and not public.face_on(c.employee_id) loop perform public.face_wipe(x); end loop;
end $$;
-- the named reviewers, the whole list each time: [{user, covers}]; an empty list = HR again
create or replace function public.face_reviewers_set(p_company uuid, p_list jsonb) returns void language plpgsql security definer set search_path = public as $$
declare r jsonb; old uuid[] := array(select user_id from public.face_reviewers where company_id = p_company);
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_list is null or jsonb_typeof(p_list) <> 'array' or jsonb_array_length(p_list) > 50 then raise exception 'قائمة غير صحيحة'; end if;
  delete from public.face_reviewers where company_id = p_company;
  for r in select value from jsonb_array_elements(p_list) loop
    if coalesce(r->>'covers', '') not in ('all','f','m') then raise exception 'حدد صور من يراجعها'; end if;
    if not (r->>'user')::uuid = any(old) and not exists(select 1 from public.members m where m.company_id = p_company and m.user_id = (r->>'user')::uuid and public.member_live(m.employee_id, m.role)) then raise exception 'المراجع ليس من مستخدمي المنشأة'; end if;
    insert into public.face_reviewers(company_id, user_id, covers) values (p_company, (r->>'user')::uuid, r->>'covers')
    on conflict (company_id, user_id) do update set covers = excluded.covers;
  end loop;
  insert into public.access_log(company_id, user_id, actor_name, kind, ref, label)
  values (p_company, auth.uid(), left(public.signer_name(p_company), 120), 'security', 'face_reviewers', 'تغيير من يرى صور البصمة: ' || jsonb_array_length(p_list));
end $$;
-- every employee with one neutral state; a person who refused, withdrew or was never asked all read the same
create or replace function public.face_people(p_company uuid) returns table(emp uuid, emp_no text, name text, branch uuid, state text, stopped boolean, photo boolean, asked boolean, way text)
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.hr4_can(p_company, 'hr_att'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query select e.id, e.emp_no::text, e.full_name::text, e.branch_id, case when t.status = 'ok' then 'on' when t.status = 'wait' then 'wait' else 'none' end, o.employee_id is not null, e.att_selfie, a.employee_id is not null, a.way
    from public.employees e left join public.face_templates t on t.employee_id = e.id left join public.face_off o on o.employee_id = e.id left join public.att_photo_free a on a.employee_id = e.id
   where e.company_id = p_company and (e.end_date is null or e.end_date >= public.riyadh_today()) and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id))
   order by e.full_name;
end $$;
create or replace function public.face_person_set(p_emp uuid, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
declare c uuid := public.face_hr_emp(p_emp);
begin
  if p_on is null then raise exception 'قيمة غير صحيحة'; end if;
  if p_on then perform public.ro_check(c); delete from public.face_off where employee_id = p_emp;
  else insert into public.face_off(employee_id, company_id) values (p_emp, c) on conflict (employee_id) do nothing; perform public.face_wipe(p_emp); end if;
end $$;
-- HR lifts the photo requirement for one person: no reason is asked, none is kept
create or replace function public.face_photo_lift(p_emp uuid) returns void language plpgsql security definer set search_path = public as $$
declare c uuid := public.face_hr_emp(p_emp);
begin
  perform public.ro_check(c);
  update public.employees set att_selfie = false where id = p_emp and att_selfie;
end $$;
-- which ways other than a photo this person has now. Waad has three: his phone (checked by the place, where the company has work sites),
-- the kiosk (number + PIN) and a fingerprint device linked to Waad
create or replace function public.att_ways(p_emp uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('on', c.att_enabled, 'exempt', e.att_exempt, 'phone', c.att_enabled and exists(select 1 from public.members m where m.company_id = e.company_id and m.employee_id = e.id),
      'place', c.att_geofence and not e.att_any_place and exists(select 1 from public.work_sites w where w.company_id = e.company_id and (e.work_site_id is null or w.id = e.work_site_id)),
      'kiosk', c.att_enabled and exists(select 1 from public.att_kiosks k where k.company_id = e.company_id and k.active), 'pin', exists(select 1 from public.kiosk_pins p where p.employee_id = e.id),
      'device', c.att_enabled and exists(select 1 from public.att_devices d where d.company_id = e.company_id and d.active and (d.branch_id is null or e.branch_id is null or d.branch_id = e.branch_id)))
    from public.employees e join public.companies c on c.id = e.company_id where e.id = p_emp $$;
revoke all on function public.att_ways(uuid) from public, anon, authenticated;
create or replace function public.face_ways(p_emp uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin perform public.face_hr_emp(p_emp); return public.att_ways(p_emp); end $$;
-- HR's only answer to a request: which other way he uses. It must be one that works for him now
create or replace function public.face_way_set(p_emp uuid, p_way text) returns void language plpgsql security definer set search_path = public as $$
declare c uuid := public.face_hr_emp(p_emp);
begin
  perform public.ro_check(c);
  if p_way is null or p_way not in ('phone','kiosk','device') then raise exception 'اختر طريقة التسجيل'; end if;
  if not coalesce((public.att_ways(p_emp)->>p_way)::boolean, false) then raise exception 'هذه الطريقة غير متاحة لهذا الموظف الآن، فعّلها أولا'; end if;
  update public.att_photo_free set way = p_way, way_by = auth.uid(), way_at = now() where employee_id = p_emp;
  if not found then raise exception 'لم يطلب هذا الموظف البصمة بلا صورة'; end if;
end $$;
-- nobody turns the photo back on for him: not the file, not an import, not a direct call
create or replace function public.att_photo_free_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if exists(select 1 from public.att_photo_free where employee_id = new.id) then raise exception 'اختار هذا الموظف البصمة بلا صورة، فلا تُفرض عليه. اختر له طريقة أخرى من «مطابقة الوجه»' using errcode = '42501'; end if;
  return new;
end $$;
revoke all on function public.att_photo_free_guard() from public, anon, authenticated;
drop trigger if exists att_photo_free_g on public.employees;
create trigger att_photo_free_g before update of att_selfie on public.employees for each row when (new.att_selfie and not old.att_selfie) execute function public.att_photo_free_guard();

/* ================= 5. the employee's own side ================= */
create or replace function public.face_mine(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); s public.face_settings; e public.employees; t public.face_templates; c public.face_consents; rv jsonb;
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if me is null then return jsonb_build_object('avail', false, 'reviewer', cardinality(public.face_cover(p_company)) > 0); end if;
  select * into e from public.employees where id = me; select * into s from public.face_settings where company_id = p_company;
  select * into t from public.face_templates where employee_id = me; select * into c from public.face_consents where employee_id = me and ended_at is null;
  select jsonb_agg(coalesce(x.full_name, 'مستخدم في المنشأة') order by x.full_name) into rv from public.face_reviewers r left join public.members m on m.company_id = r.company_id and m.user_id = r.user_id
    left join public.employees x on x.id = m.employee_id where r.company_id = p_company and r.covers in ('all', e.gender);
  return jsonb_build_object('avail', public.face_on(me), 'consent_at', c.given_at, 'state', case when c.id is null then null else t.status end, 'made_at', t.made_at,
    'keep_days', coalesce(s.keep_days, 90), 'reviewers', rv, 'photo', e.att_selfie, 'free', exists(select 1 from public.att_photo_free a where a.employee_id = me), 'way', (select a.way from public.att_photo_free a where a.employee_id = me), 'ways', public.att_ways(me),
    'ref', exists(select 1 from public.att_face_refs f where f.employee_id = me), 'reviewer', cardinality(public.face_cover(p_company)) > 0);
end $$;
-- true = explicit consent to the notice p_ver; false = withdrawn: everything is deleted in the same step, always allowed
create or replace function public.face_consent(p_company uuid, p_yes boolean, p_ver text default null) returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company);
begin
  if me is null then raise exception 'حسابك غير مربوط بسجل موظف' using errcode = '42501'; end if;
  if p_yes is null then raise exception 'قيمة غير صحيحة'; end if;
  if not p_yes then perform public.face_wipe(me); return; end if;
  if not public.face_on(me) then raise exception 'مطابقة الوجه غير مفعّلة لك'; end if;
  perform public.ro_check(p_company);
  if coalesce(p_ver, '') <> '2026-12' then raise exception 'حدّث الصفحة واقرأ الإشعار الحالي ثم وافق'; end if;
  delete from public.att_photo_free where employee_id = me;   -- he chooses the camera himself now
  insert into public.face_consents(company_id, employee_id, ver, keep_days) select p_company, me, p_ver, s.keep_days from public.face_settings s where s.company_id = p_company
  on conflict (employee_id) where ended_at is null do nothing;
end $$;
create or replace function public.face_enrol(p_company uuid, p_tpl jsonb, p_photo text, p_model text) returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); v real[];
begin
  if me is null then raise exception 'حسابك غير مربوط بسجل موظف' using errcode = '42501'; end if;
  -- the consent row is held until the end: a withdrawal at the same moment waits, then deletes what is saved here
  perform 1 from public.face_consents where employee_id = me and ended_at is null for update;
  if not found or not public.face_on(me) then raise exception 'وافق أولا على مطابقة الوجه' using errcode = '42501'; end if;
  perform public.ro_check(p_company);
  if jsonb_typeof(p_tpl) is distinct from 'array' or jsonb_array_length(p_tpl) <> 128 or exists(select 1 from jsonb_array_elements(p_tpl) x where jsonb_typeof(x) <> 'number' or abs((x #>> '{}')::numeric) > 2) then
    raise exception 'لم تكتمل قراءة الوجه، أعد التقاط الصورة'; end if;
  select array_agg((x #>> '{}')::real order by n) into v from jsonb_array_elements(p_tpl) with ordinality z(x, n);
  if (select sum(abs(x)) from unnest(v) x) < 0.5 then raise exception 'لم تكتمل قراءة الوجه، أعد التقاط الصورة'; end if;
  if p_photo is null or p_photo !~ '^data:image/jpeg;base64,' or length(p_photo) not between 1000 and 150000 then raise exception 'صورة JPEG حتى 100 كيلوبايت'; end if;
  insert into public.face_templates(employee_id, company_id, tpl, model, photo) values (me, p_company, v, left(coalesce(nullif(p_model, ''), '?'), 60), p_photo)
  on conflict (employee_id) do update set tpl = excluded.tpl, model = excluded.model, photo = excluded.photo, status = 'wait', made_at = now(), ok_by = null, ok_at = null;
end $$;
-- the caller's own template, for the comparison on his phone; there is no way to name another employee
create or replace function public.face_template_mine(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('tpl', to_jsonb(t.tpl), 'model', t.model) from public.face_templates t
   where t.employee_id = public.my_employee(p_company) and t.company_id = p_company and t.status = 'ok' and public.face_on(t.employee_id)
     and exists(select 1 from public.face_consents c where c.employee_id = t.employee_id and c.ended_at is null) $$;
-- «without a photo»: takes effect at once; HR is told (face_alerts) and answers with another way only (face_way_set)
create or replace function public.face_photo_ask(p_company uuid, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company);
begin
  if me is null then raise exception 'حسابك غير مربوط بسجل موظف' using errcode = '42501'; end if;
  if not coalesce(p_on, false) then delete from public.att_photo_free where employee_id = me; return; end if;
  if exists(select 1 from public.att_photo_free where employee_id = me) then return; end if;
  if not public.face_on(me) and not exists(select 1 from public.employees where id = me and att_selfie) then raise exception 'منشأتك لا تطلب صورة مع بصمتك'; end if;
  insert into public.att_photo_free(employee_id, company_id) values (me, p_company) on conflict (employee_id) do nothing;
  update public.employees set att_selfie = false where id = me and att_selfie;   -- from the next punch, on the phone and at the kiosk
  perform public.face_wipe(me);                                                  -- matching needs the camera, so it ends too
end $$;

/* ================= 6. enrolment confirmed by a person ================= */
create or replace function public.face_enrol_photo(p_emp uuid) returns text language plpgsql security definer set search_path = public as $$
declare t public.face_templates;
begin
  select * into t from public.face_templates where employee_id = p_emp and status = 'wait';
  if t.employee_id is null or not public.att_face_can(t.company_id, p_emp) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.access_add(t.company_id, auth.uid(), public.signer_name(t.company_id), 'employee', p_emp, 'face:enrol', 'عرض بيانات حساسة: صورة تسجيل الوجه');
  return t.photo;
end $$;
create or replace function public.face_confirm(p_emp uuid, p_ok boolean) returns void language plpgsql security definer set search_path = public as $$
declare t public.face_templates;
begin
  select * into t from public.face_templates where employee_id = p_emp and status = 'wait' for update;
  if t.employee_id is null or p_ok is null or not public.att_face_can(t.company_id, p_emp) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not p_ok then delete from public.face_templates where employee_id = p_emp; return; end if;   -- he may take another photo
  perform public.ro_check(t.company_id);
  perform 1 from public.face_consents where employee_id = p_emp and ended_at is null for update;
  if not found or not public.face_on(p_emp) then raise exception 'مطابقة الوجه غير مفعّلة لهذا الموظف'; end if;
  insert into public.att_face_refs(employee_id, company_id, photo, set_name) values (p_emp, t.company_id, t.photo, public.signer_name(t.company_id))
  on conflict (employee_id) do update set photo = excluded.photo, set_by = auth.uid(), set_name = excluded.set_name, set_at = now();
  update public.face_templates set status = 'ok', photo = null, ok_by = auth.uid(), ok_at = now() where employee_id = p_emp;
end $$;

/* ================= 7. at the punch ================= */
-- the server's own mark: a person who uses the option and punched from his own session starts as «unchecked». Never stops a punch.
create or replace function public.att_face_auto_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare sd text;
begin
  if auth.uid() is null or new.source <> 'self' then return null; end if;
  if tg_op = 'INSERT' then sd := 'in'; elsif new.check_out is not null and old.check_out is null then sd := 'out'; else return null; end if;
  if not exists(select 1 from public.face_templates where employee_id = new.employee_id and status = 'ok') then return null; end if;
  begin
    if new.employee_id = public.my_employee(new.company_id) and public.face_on(new.employee_id) then
      insert into public.att_face_auto(att_id, side, company_id, employee_id, why, del_on)
      select new.id, sd, new.company_id, new.employee_id, case when (sd = 'in' and new.in_offline) or (sd = 'out' and new.out_offline) then 'offline' else 'missing' end, public.riyadh_today() + least(c.keep_days, s.keep_days)
        from public.face_consents c join public.face_settings s on s.company_id = c.company_id where c.employee_id = new.employee_id and c.ended_at is null
      on conflict (att_id, side) do nothing;
    end if;
  exception when others then raise warning 'att_face_auto: %', sqlerrm;
  end;
  return null;
end $$;
drop trigger if exists att_face_auto_t on public.attendance;
create trigger att_face_auto_t after insert or update of check_out on public.attendance for each row execute function public.att_face_auto_trg();
revoke all on function public.att_face_auto_trg() from public, anon, authenticated;

-- the phone's result, once, for the punch just made
create or replace function public.face_result_put(p_company uuid, p_result text, p_band text default null, p_why text default null, p_model text default null) returns boolean language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); a public.attendance;
begin
  if me is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not coalesce(case p_result when 'match' then p_band in ('0-0.4','0.4-0.5') and p_why is null when 'different' then p_band = '0.6+' and p_why is null
      when 'unclear' then (p_band = '0.5-0.6' and p_why is null) or (p_band is null and p_why in ('no_face','many_faces')) when 'unchecked' then p_band is null and p_why in ('no_photo','model','slow') end, false) then
    raise exception 'قيمة غير صحيحة'; end if;
  select * into a from public.attendance where employee_id = me and day >= public.riyadh_today() - 1 order by coalesce(check_out, check_in) desc limit 1;
  if a.id is null or coalesce(a.check_out, a.check_in) < now() - interval '10 minutes' then return false; end if;
  update public.att_face_auto set result = p_result, band = p_band, why = p_why, model = left(p_model, 60), at = now()
   where att_id = a.id and side = case when a.check_out is null then 'in' else 'out' end and result = 'unchecked' and why = 'missing';
  return found;
end $$;

/* ================= 8. the review (0337) with the machine's sign and the named reviewers ================= */
create or replace function public.att_photos(p_att uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare a public.attendance; own boolean; r public.att_face_refs;
begin
  select * into a from public.attendance where id = p_att;
  own := coalesce(a.employee_id = public.my_employee(a.company_id), false);
  if a.id is null or not (own or public.att_face_can(a.company_id, a.employee_id)) then raise exception 'صور البصمة يراها من حددتهم المنشأة فقط' using errcode = '42501'; end if;
  select * into r from public.att_face_refs where employee_id = a.employee_id;
  if not own then perform public.access_add(a.company_id, auth.uid(), public.signer_name(a.company_id), 'employee', a.employee_id, 'face:' || a.id, 'عرض بيانات حساسة: صورة البصمة ' || a.day); end if;
  return jsonb_build_object('in', a.in_photo, 'out', a.out_photo, 'ref', r.photo, 'ref_by', r.set_name, 'ref_at', r.set_at);
end $$;
create or replace function public.att_face_ref_set(p_company uuid, p_emp uuid, p_photo text, p_att uuid default null, p_side text default null) returns void
language plpgsql security definer set search_path = public as $$
declare ph text := p_photo;
begin
  if not public.att_face_can(p_company, p_emp) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_att is not null then
    select case when p_side = 'out' then a.out_photo else a.in_photo end into ph from public.attendance a where a.id = p_att and a.employee_id = p_emp and a.company_id = p_company;
  end if;
  if ph is null then
    delete from public.att_face_refs where employee_id = p_emp and company_id = p_company;   -- the photo is personal data: removed, not archived
    return;
  end if;
  perform public.ro_check(p_company);
  if ph !~ '^data:image/jpeg;base64,' or length(ph) not between 1000 and 150000 then raise exception 'صورة JPEG حتى 100 كيلوبايت'; end if;
  insert into public.att_face_refs(employee_id, company_id, photo, set_name) values (p_emp, p_company, ph, public.signer_name(p_company))
  on conflict (employee_id) do update set photo = excluded.photo, set_by = (select auth.uid()), set_name = excluded.set_name, set_at = now();
end $$;
-- waiting: a photo nobody judged, unless the phone found a match; and every «different» / «unclear», with a photo or not
create or replace function public.att_face_queue(p_company uuid, p_from date, p_to date, p_open boolean default true) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare cov text[]; me uuid; un boolean;
begin
  cov := public.face_cover(p_company);
  if cardinality(cov) = 0 and not coalesce(public.hr4_can(p_company, 'hr_att'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 62 then raise exception 'الفترة من يوم إلى 62 يوما'; end if;
  me := public.my_employee(p_company); un := p_company in (select public.unscoped_cos());
  return jsonb_build_object(
    'rows', coalesce((select jsonb_agg(x order by (x->>'auto' in ('different','unclear')) desc nulls last, x->>'day' desc, x->>'emp_no') from (
      select jsonb_build_object('att', a.id, 'emp', e.id, 'emp_no', e.emp_no, 'name', e.full_name, 'day', a.day, 'side', s.side, 'at', case when s.side = 'in' then a.check_in else a.check_out end, 'photo', s.has,
             'ref', exists(select 1 from public.att_face_refs f where f.employee_id = e.id), 'verdict', k.verdict, 'note', k.note, 'by', k.checked_name, 'auto', u.result, 'band', u.band, 'why', u.why) x
        from public.attendance a join public.employees e on e.id = a.employee_id
        cross join lateral (values ('in', a.in_photo is not null), ('out', a.out_photo is not null)) s(side, has)
        left join public.att_face_checks k on k.att_id = a.id and k.side = s.side
        left join public.att_face_auto u on u.att_id = a.id and u.side = s.side
       where a.company_id = p_company and a.day between p_from and p_to and (s.has or u.att_id is not null) and e.gender = any(cov) and e.id is distinct from me
         and (un or public.emp_branch_ok(p_company, e.id))
         and (not coalesce(p_open, true) or (k.id is null and (coalesce(u.result, '') in ('different','unclear') or (s.has and coalesce(u.result, '') <> 'match'))))
       order by (coalesce(u.result, '') in ('different','unclear')) desc, a.day desc, e.emp_no limit 300) y), '[]'::jsonb),
    'done', (select count(*) from public.att_face_checks k join public.employees e on e.id = k.employee_id where k.company_id = p_company and k.checked_at >= p_from and e.gender = any(cov) and (un or public.emp_branch_ok(p_company, k.employee_id))),
    'mismatch', (select count(*) from public.att_face_checks k join public.attendance a on a.id = k.att_id join public.employees e on e.id = k.employee_id where k.company_id = p_company and k.verdict = 'mismatch' and a.day between p_from and p_to
                   and e.gender = any(cov) and (un or public.emp_branch_ok(p_company, k.employee_id))),
    'no_ref', (select count(*) from public.employees e where e.company_id = p_company and e.att_selfie and (e.end_date is null or e.end_date >= public.riyadh_today())
                 and e.gender = any(cov) and not exists(select 1 from public.att_face_refs f where f.employee_id = e.id) and (un or public.emp_branch_ok(p_company, e.id))),
    'unchecked', (select count(*) from public.att_face_auto u join public.attendance a on a.id = u.att_id join public.employees e on e.id = u.employee_id where u.company_id = p_company and u.result = 'unchecked' and a.day between p_from and p_to
                   and e.gender = any(cov) and (un or public.emp_branch_ok(p_company, u.employee_id))),
    'pending', coalesce((select jsonb_agg(jsonb_build_object('emp', e.id, 'emp_no', e.emp_no, 'name', e.full_name, 'at', t.made_at) order by t.made_at) from public.face_templates t join public.employees e on e.id = t.employee_id
                   where t.company_id = p_company and t.status = 'wait' and e.gender = any(cov) and e.id is distinct from me and (un or public.emp_branch_ok(p_company, e.id))), '[]'::jsonb),
    'on', coalesce((select enabled from public.face_settings where company_id = p_company), false), 'named', exists(select 1 from public.face_reviewers where company_id = p_company));
end $$;
create or replace function public.att_face_mark(p_att uuid, p_side text, p_verdict text, p_note text default null) returns void language plpgsql security definer set search_path = public as $$
declare a public.attendance;
begin
  select * into a from public.attendance where id = p_att;
  if a.id is null or not public.att_face_can(a.company_id, a.employee_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_side is null or p_verdict is null or p_side not in ('in','out') or p_verdict not in ('match','mismatch','unclear') then raise exception 'قيمة غير صحيحة'; end if;
  if ((p_side = 'in' and a.in_photo is null) or (p_side = 'out' and a.out_photo is null)) and not exists(select 1 from public.att_face_auto u where u.att_id = a.id and u.side = p_side) then raise exception 'لا توجد صورة لهذه البصمة'; end if;
  if p_verdict = 'mismatch' and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب ملاحظة عند عدم التطابق'; end if;
  insert into public.att_face_checks(company_id, att_id, employee_id, side, verdict, note, checked_name)
  values (a.company_id, a.id, a.employee_id, p_side, p_verdict, nullif(left(btrim(coalesce(p_note, '')), 300), ''), public.signer_name(a.company_id))
  on conflict (att_id, side) do update set verdict = excluded.verdict, note = excluded.note, checked_by = (select auth.uid()), checked_name = excluded.checked_name, checked_at = now();
end $$;
-- the bell: faces to confirm, punches to look at (7 days), requests for a punch without a photo
create or replace function public.face_alerts(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare cov text[] := public.face_cover(p_company); hr boolean := coalesce(public.hr4_can(p_company, 'hr_att'), false); un boolean; me uuid;
begin
  if cardinality(cov) = 0 and not hr then return null; end if;
  un := p_company in (select public.unscoped_cos()); me := public.my_employee(p_company);
  return jsonb_build_object(
    'pending', (select count(*) from public.face_templates t join public.employees e on e.id = t.employee_id where t.company_id = p_company and t.status = 'wait' and e.gender = any(cov) and e.id is distinct from me and (un or public.emp_branch_ok(p_company, e.id))),
    'review', (select count(*) from public.att_face_auto u join public.employees e on e.id = u.employee_id where u.company_id = p_company and u.at > now() - interval '7 days' and u.result in ('different','unclear') and e.gender = any(cov)
                 and e.id is distinct from me and (un or public.emp_branch_ok(p_company, e.id)) and not exists(select 1 from public.att_face_checks k where k.att_id = u.att_id and k.side = u.side)),
    'asks', case when hr then (select count(*) from public.att_photo_free a join public.employees e on e.id = a.employee_id where a.company_id = p_company and a.way is null and e.id is distinct from me and (un or public.emp_branch_ok(p_company, e.id))) else 0 end);
end $$;

/* ================= 9. deletion ================= */
-- at once when the end date passes today or is written afterwards; the daily job catches a date that arrived, a moved branch and the old results
create or replace function public.face_end_trg() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.end_date < public.riyadh_today() then perform public.face_wipe(new.id); end if;
  return null;
end $$;
drop trigger if exists face_end_t on public.employees;
create trigger face_end_t after update of end_date on public.employees for each row when (new.end_date is not null and new.end_date is distinct from old.end_date) execute function public.face_end_trg();
revoke all on function public.face_end_trg() from public, anon, authenticated;
create or replace function public.face_purge() returns int language plpgsql security definer set search_path = public as $$
declare x uuid; n int := 0;
begin
  for x in select t.employee_id from public.face_templates t where not public.face_on(t.employee_id)
     union select t.employee_id from public.face_templates t where not exists(select 1 from public.face_consents c where c.employee_id = t.employee_id and c.ended_at is null)
     union select c.employee_id from public.face_consents c where c.ended_at is null and not public.face_on(c.employee_id) loop perform public.face_wipe(x); n := n + 1; end loop;
  delete from public.att_photo_free a using public.employees e where e.id = a.employee_id and e.end_date < public.riyadh_today() - 60;   -- a date typed by mistake does not lose his choice
  delete from public.att_face_auto u where u.del_on < public.riyadh_today() and not public.legal_hold_pauses(u.company_id);
  return n;
end $$;
revoke all on function public.face_purge() from public, anon, authenticated;
create or replace function public.retention_run_all() returns int
language plpgsql security definer set search_path = public as $$
declare c uuid; n int := 0;
begin
  perform public.face_purge();   -- 0362: the same daily job
  for c in select id from public.companies where retention <> '{}'::jsonb loop perform public.retention_apply(c, true); n := n + 1; end loop;
  return n;
end $$;

/* ================= 10. grants ================= */
do $$
declare f text;
begin
  foreach f in array array['face_setup_get(uuid)','face_setup_set(uuid, jsonb)','face_reviewers_set(uuid, jsonb)','face_people(uuid)','face_person_set(uuid, boolean)','face_photo_lift(uuid)','face_ways(uuid)','face_way_set(uuid, text)','face_mine(uuid)',
      'face_consent(uuid, boolean, text)','face_enrol(uuid, jsonb, text, text)','face_template_mine(uuid)','face_photo_ask(uuid, boolean)','face_enrol_photo(uuid)','face_confirm(uuid, boolean)',
      'face_result_put(uuid, text, text, text, text)','att_photos(uuid)','face_alerts(uuid)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;
notify pgrst, 'reload schema';
