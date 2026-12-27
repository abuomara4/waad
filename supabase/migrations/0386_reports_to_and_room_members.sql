-- 0386: reports to chosen people and the members of a department's chat (owner's request, 27 December 2026)
-- 1. Reports: one person may get each department at its own times (finance daily, inventory monthly): report_recipients.sec_kinds. The screen
--    «من تصله التقارير» (#/reportto) reads one page at a time, says which departments are outside a person's work, and sends a trial copy.
-- 2. Chat: the head of a department (and owner/admin) says who is in its room beside the organisation chart: left out, read only, a guest.
--    Every step stays as a row (who, when) and the room is told. A guest reads from the moment he was added; a removal closes the room at once
--    in every way it is read, because all of them go through my_chat_ids() and the rule on chat_posts. Nobody shuts out an owner or an admin.
-- 3. The company's OWNER (that role alone, not admin or HR) reads and may write in every department's room without being added (owner's decision of the
--    same day). The room says so to its members, and what was written before this file stays closed to him (chat_channels.owner_after). One-to-one
--    chats, private groups, a manager's team group and top management stay closed to him unless he is in them (0309: the logged review only).
create or replace function public.zz_p386(p_fn text, p_old text, p_new text, p_n int default 1) returns void language plpgsql set search_path = public as $$
declare o oid; d text; n int;
begin
  select p.oid into strict o from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_new in d) > 0 then return; end if;   -- already patched
  n := (length(d) - length(replace(d, p_old, ''))) / length(p_old);
  if n <> p_n then raise exception '0386: % found % times (expected %)', p_fn, n, p_n; end if;
  execute replace(d, p_old, p_new);
end $$;
revoke all on function public.zz_p386(text, text, text, int) from public, anon, authenticated;

/* ================= 1. reports: a period for each department ================= */
alter table public.report_recipients add column if not exists sec_kinds jsonb not null default '{}'::jsonb;
alter table public.report_requests add column if not exists sent_by uuid;          -- who pressed «send now»: a trial copy goes to the recipient, not to the asker
alter table public.report_requests add column if not exists skip text[];
alter table public.report_requests drop constraint if exists report_requests_kind_check;
alter table public.report_requests add constraint report_requests_kind_check check (kind in ('day','week','month','quarter','half','year','custom'));

-- the periods of one department, and the departments of one period
create or replace function public.report_sec_kinds(p_kinds text[], p_sec jsonb, p_section text) returns text[] language sql immutable set search_path = public as $$
  select case when jsonb_typeof(p_sec->p_section) = 'array' then array(select jsonb_array_elements_text(p_sec->p_section)) else coalesce(p_kinds, '{}') end $$;
create or replace function public.report_secs_on(p_sections text[], p_kinds text[], p_sec jsonb, p_kind text) returns text[] language sql immutable set search_path = public as $$
  select coalesce(array_agg(s order by n), '{}') from unnest(p_sections) with ordinality x(s, n) where p_kind = any(public.report_sec_kinds(p_kinds, p_sec, s)) $$;

-- one form only: «sec_kinds» is empty when every department has the same periods, and «kinds» is always all the periods in use
create or replace function public.report_recipients_norm() returns trigger language plpgsql set search_path = public as $$
declare m jsonb := '{}'; s text; k text[]; ks text[] := '{}'; same boolean := true; f text[];
begin
  if new.sec_kinds is null or jsonb_typeof(new.sec_kinds) <> 'object' then new.sec_kinds := '{}'; end if;
  if new.sec_kinds = '{}'::jsonb or cardinality(new.sections) = 0 then new.sec_kinds := '{}'; return new; end if;
  foreach s in array new.sections loop
    k := array(select x.v from (values ('day', 1), ('week', 2), ('month', 3), ('quarter', 4), ('half', 5), ('year', 6)) x(v, n) where x.v = any(public.report_sec_kinds(new.kinds, new.sec_kinds, s)) order by x.n);
    if cardinality(k) = 0 then raise exception 'اختر موعدا واحدا على الأقل لكل إدارة' using errcode = '22023'; end if;
    if f is null then f := k; elsif k is distinct from f then same := false; end if;
    m := m || jsonb_build_object(s, to_jsonb(k)); ks := ks || k;
  end loop;
  new.kinds := array(select x.v from (values ('day', 1), ('week', 2), ('month', 3), ('quarter', 4), ('half', 5), ('year', 6)) x(v, n) where x.v = any(ks) order by x.n);
  new.sec_kinds := case when same then '{}'::jsonb else m end;
  return new;
end $$;
drop trigger if exists report_recipients_norm on public.report_recipients;
create trigger report_recipients_norm before insert or update of sections, kinds, sec_kinds on public.report_recipients for each row execute function public.report_recipients_norm();

-- the older ways of saving keep their meaning: one set of periods for the whole person; a department added to somebody with periods of his own brings its own
select public.zz_p386('report_recipient_save', 'kinds = excluded.kinds, active', 'kinds = excluded.kinds, sec_kinds = ''{}'', active');
select public.zz_p386('report_section_assign', 'else excluded.kinds end, active = true', 'else excluded.kinds end,
    sec_kinds = case when report_recipients.active and report_recipients.sec_kinds <> ''{}'' and not report_recipients.sec_kinds ? p_section then report_recipients.sec_kinds || jsonb_build_object(p_section, to_jsonb(p_kinds)) when report_recipients.active then report_recipients.sec_kinds else ''{}'' end, active = true');

-- what is due carries the departments of that period only; «skip» = departments with times of their own, which the report of the one above them leaves out
do $$ declare d text; begin
  select pg_get_functiondef(p.oid) into strict d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'reports_due';
  if position('skip text[]' in d) = 0 then
    if position('lp.pk, lp.a, lp.b, r.id, r.sections,' in d) = 0 or position('r.active and cardinality(r.sections) > 0' in d) = 0 or position('branch_id uuid, dept_id uuid)' in d) = 0
       or position('null::uuid, null::text[], null::uuid, null::uuid from lp' in d) = 0 or position('         r.dept_id
' in d) = 0 or position('null::uuid, r.sections, r.branch_id, r.dept_id' in d) = 0 then raise exception '0386: reports_due has changed'; end if;
    d := replace(d, 'branch_id uuid, dept_id uuid)', 'branch_id uuid, dept_id uuid, skip text[])');
    d := replace(d, 'null::uuid, null::text[], null::uuid, null::uuid from lp', 'null::uuid, null::text[], null::uuid, null::uuid, null::text[] from lp');
    d := replace(d, 'lp.pk, lp.a, lp.b, r.id, r.sections,', 'lp.pk, lp.a, lp.b, r.id, public.report_secs_on(r.sections, r.kinds, r.sec_kinds, lp.pk),');
    d := replace(d, '         r.dept_id
', '         r.dept_id, array(select x from unnest(r.sections) x where not lp.pk = any(public.report_sec_kinds(r.kinds, r.sec_kinds, x)))
');
    d := replace(d, 'r.active and cardinality(r.sections) > 0', 'r.active and cardinality(public.report_secs_on(r.sections, r.kinds, r.sec_kinds, lp.pk)) > 0');
    d := replace(d, 'null::uuid, r.sections, r.branch_id, r.dept_id', 'null::uuid, r.sections, r.branch_id, r.dept_id, r.skip');
    -- whoever has left meanwhile gets no copy he asked for or that was sent to him, and a trial copy is not kept for the day he comes back
    if (length(d) - length(replace(d, 'where r.status = ''pending''', ''))) <> length('where r.status = ''pending''') then raise exception '0386: reports_due has changed (requests)'; end if;
    d := replace(d, 'where r.status = ''pending''', 'where r.status = ''pending'' and m.user_id is not null and public.member_live(m.employee_id, m.role) and (r.sent_by is null or r.created_at > now() - interval ''1 day'')');
    drop function public.reports_due();
    execute d;
  end if;
end $$;
revoke all on function public.reports_due() from public, anon, authenticated;
grant execute on function public.reports_due() to service_role;
select public.zz_p386('report_note_waits', 'r.sections', 'public.report_secs_on(r.sections, r.kinds, r.sec_kinds, q.k)', 3);
select public.zz_p386('report_request', 'requested_by = (select auth.uid()) and created_at', 'requested_by = (select auth.uid()) and sent_by is null and created_at');

-- the departments somebody sees by his work, for the warning only: his role, his permissions, his teams, the department he heads. It opens nothing.
create or replace function public.report_usual(p_company uuid, p_user uuid) returns text[] language plpgsql stable security definer set search_path = public as $$
declare s text[] := '{}'; m public.members; r text[];
begin
  select * into m from public.members where company_id = p_company and user_id = p_user;
  if not found then return '{}'; end if;
  r := coalesce(m.extra_roles, '{}') || m.role;
  if r && array['owner','admin'] then return public.report_section_keys() || coalesce((select array_agg('d:' || o.id) from public.own_depts(p_company) o), '{}'); end if;
  if 'hr' = any(r) then s := s || array['hr'];
  elsif r && array['finance','accountant'] then s := s || array['fin'];
  else s := s || array(select x from unnest(array['sales','purch','stock','proj']) x where public.perm_direct(p_company, p_user, x)); end if;
  if 'sales' = any(s) then s := s || array['cs']; end if;
  if 'stock' = any(s) then s := s || array['mfg']; end if;
  if 'itadmin' = any(r) or exists(select 1 from public.it_team where company_id = p_company and user_id = p_user) then s := s || array['it']; end if;
  if exists(select 1 from public.legal_team where company_id = p_company and user_id = p_user) then s := s || array['legal']; end if;
  if exists(select 1 from public.grc_team where company_id = p_company and user_id = p_user) then s := s || array['grc']; end if;
  if exists(select 1 from public.adm_team where company_id = p_company and user_id = p_user and active and ended_at is null) then s := s || array['adm']; end if;
  -- the head of a department sees his own
  s := s || array(select coalesce(public.dept_section(p_company, d.name, d.name_en), 'd:' || d.id) from public.departments d where d.company_id = p_company and d.head_id = m.employee_id);
  if 'hr' = any(s) then s := s || array['recruit','train']; end if;
  if 'fin' = any(s) then s := s || array['purch','stock']; end if;   -- they stand under finance (0345)
  return array(select distinct x from unnest(s) x where x is not null order by 1);
end $$;

-- the name shown for an account
create or replace function public.co_uname(p_company uuid, p_user uuid) returns text language sql stable security definer set search_path = public as $$
  select coalesce((select e.full_name from public.members m join public.employees e on e.id = m.employee_id where m.company_id = p_company and m.user_id = p_user), public.former_name(p_company, p_user), public.board_name(p_company, p_user),
    (select split_part(u.email::text, '@', 1) from auth.users u where u.id = p_user)) $$;

create or replace function public.report_to_mail(p_company uuid, p_user uuid) returns text language sql stable security definer set search_path = public as $$
  select coalesce(nullif(case when u.email ~* '@(staff|admin)\.waad\.app$' then null else u.email::text end, ''), nullif(public.fp_mail(e.id, e.email), ''))
    from auth.users u left join public.members m on m.user_id = u.id and m.company_id = p_company left join public.employees e on e.id = m.employee_id where u.id = p_user $$;

-- who gets reports, one page at a time
create or replace function public.report_to_list(p_company uuid, p_q text default null, p_offset int default 0) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare w text[] := public.ar_words(coalesce(p_q, '')); r jsonb;
begin
  perform public.require_role(p_company, array['owner','admin']); perform public.view_refuse(p_company);
  with a as (select rr.*, m.role, m.employee_id, public.co_uname(p_company, rr.user_id) nm, e.full_name_en nme, e.job_title, d.name dn, d.name_en dne
      from public.report_recipients rr join public.members m on m.company_id = rr.company_id and m.user_id = rr.user_id left join public.employees e on e.id = m.employee_id left join public.departments d on d.id = e.department_id
     where rr.company_id = p_company and rr.active and cardinality(rr.sections) > 0 and m.role <> 'owner' and public.member_live(m.employee_id, m.role)),
  f as (select * from a where cardinality(w) = 0 or public.ar_key(concat_ws(' ', a.nm, a.nme, a.job_title, a.dn, a.dne)) like all (w))
  select jsonb_build_object('total', (select count(*) from f), 'all', (select count(*) from a), 'rows', coalesce((select jsonb_agg(jsonb_build_object('user_id', x.user_id, 'name', x.nm, 'role', x.role, 'job', x.job_title, 'dept', x.dn, 'dept_en', x.dne,
      'mail', public.report_to_mail(p_company, x.user_id) is not null, 'sections', x.sections, 'plan', (select jsonb_object_agg(s, to_jsonb(public.report_sec_kinds(x.kinds, x.sec_kinds, s))) from unnest(x.sections) s),
      'dept_id', x.dept_id, 'branch_id', x.branch_id, 'last', (select max(c.sent_at) from public.report_copies c where c.company_id = p_company and c.user_id = x.user_id and c.status = 'sent')) order by x.nm, x.user_id)
    from (select * from f order by nm, user_id limit 50 offset greatest(coalesce(p_offset, 0), 0)) x), '[]')) into r;
  return r;
end $$;

-- everybody who can be chosen: searched on the server
create or replace function public.report_to_pick(p_company uuid, p_q text default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare w text[] := public.ar_words(coalesce(p_q, ''));
begin
  perform public.require_role(p_company, array['owner','admin']); perform public.view_refuse(p_company);
  return (with a as (select m.user_id, m.role, coalesce(e.full_name, public.co_uname(p_company, m.user_id)) nm, e.full_name_en, e.job_title, d.name dn, d.name_en dne,
        exists(select 1 from public.report_recipients r where r.company_id = p_company and r.user_id = m.user_id and r.active) has
      from public.members m left join public.employees e on e.id = m.employee_id left join public.departments d on d.id = e.department_id
     where m.company_id = p_company and m.role <> 'owner' and (e.end_date is null or e.end_date >= public.riyadh_today())),
   f as (select * from a where cardinality(w) = 0 or public.ar_key(concat_ws(' ', a.nm, a.full_name_en, a.job_title, a.dn, a.dne)) like all (w))
   select jsonb_build_object('total', (select count(*) from f), 'rows', coalesce((select jsonb_agg(jsonb_build_object('user_id', x.user_id, 'name', x.nm, 'role', x.role, 'job', x.job_title, 'dept', x.dn, 'dept_en', x.dne, 'has', x.has) order by x.o, x.nm)
     from (select f.*, (f.role = 'employee') o from f order by (f.role = 'employee'), f.nm limit 40) x), '[]')));
end $$;

-- one person: what is saved, what his work already shows him, his e-mail and his branches
create or replace function public.report_to_person(p_company uuid, p_user uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare m public.members; r public.report_recipients;
begin
  perform public.require_role(p_company, array['owner','admin']); perform public.view_refuse(p_company);
  select * into m from public.members where company_id = p_company and user_id = p_user and role <> 'owner';
  if not found or not public.member_live(m.employee_id, m.role) then raise exception 'المستخدم ليس من المنشأة' using errcode = '22023'; end if;
  select * into r from public.report_recipients where company_id = p_company and user_id = p_user;
  return jsonb_build_object('user_id', p_user, 'name', public.co_uname(p_company, p_user), 'role', m.role, 'roles', to_jsonb(coalesce(m.extra_roles, '{}') || m.role), 'mail', public.report_to_mail(p_company, p_user),
    'usual', to_jsonb(public.report_usual(p_company, p_user)), 'branches', public.member_branch_scope(p_company, p_user), 'heads', (select d.id from public.departments d where d.company_id = p_company and d.head_id = m.employee_id order by d.name limit 1),
    'active', coalesce(r.active and cardinality(r.sections) > 0, false), 'dept_id', r.dept_id, 'branch_id', r.branch_id,
    'plan', coalesce((select jsonb_object_agg(s, to_jsonb(public.report_sec_kinds(r.kinds, r.sec_kinds, s))) from unnest(r.sections) s), '{}'));
end $$;

-- the whole choice at once: {department: [periods]}. The checks are those of report_recipient_save.
create or replace function public.report_to_save(p_company uuid, p_user uuid, p_plan jsonb, p_dept uuid default null, p_branch uuid default null) returns void language plpgsql security definer set search_path = public as $$
declare ss text[]; ks text[]; k text; v jsonb;
begin
  perform public.require_role(p_company, array['owner','admin']); perform public.view_refuse(p_company);
  if jsonb_typeof(coalesce(p_plan, 'null')) <> 'object' then raise exception 'اختيار غير صحيح' using errcode = '22023'; end if;
  for k, v in select * from jsonb_each(p_plan) loop
    if jsonb_typeof(v) <> 'array' then raise exception 'اختيار غير صحيح' using errcode = '22023'; end if;
    if jsonb_array_length(v) = 0 then raise exception 'اختر موعدا واحدا على الأقل لكل إدارة' using errcode = '22023'; end if;
  end loop;
  ss := array(select x from jsonb_object_keys(p_plan) x order by array_position(public.report_section_keys(), x) nulls last, x);
  if cardinality(ss) = 0 then raise exception 'اختر إدارة واحدة على الأقل' using errcode = '22023'; end if;
  ks := array(select distinct x from jsonb_each(p_plan) e cross join lateral jsonb_array_elements_text(e.value) x);
  if not exists(select 1 from public.members m where m.company_id = p_company and m.user_id = p_user and m.role <> 'owner' and public.member_live(m.employee_id, m.role)) then raise exception 'المستخدم ليس من المنشأة' using errcode = '22023'; end if;
  perform public.users_scope_need(p_company, array[p_user]);   -- 0366
  perform public.report_recipient_save(p_company, p_user, ss, ks, true, p_dept, p_branch);
  update public.report_recipients set sec_kinds = p_plan where company_id = p_company and user_id = p_user;
end $$;
create or replace function public.report_to_stop(p_company uuid, p_user uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner','admin']); perform public.view_refuse(p_company);
  update public.report_recipients set active = false where company_id = p_company and user_id = p_user and active;
  if not found then raise exception 'لا تصله تقارير' using errcode = '22023'; end if;
end $$;

-- a trial copy of what he gets, for the last period that ended; the job sends it like any report asked for
create or replace function public.report_to_try(p_company uuid, p_user uuid, p_kind text) returns text language plpgsql security definer set search_path = public as $$
declare r public.report_recipients; secs text[]; sc uuid[]; em text; a date; b date;
begin
  perform public.require_role(p_company, array['owner','admin']); perform public.view_refuse(p_company);
  if not public.premium_on(p_company) then raise exception 'التقارير في باقة «ريادة»' using errcode = '42501'; end if;
  select x.* into r from public.report_recipients x join public.members m on m.company_id = x.company_id and m.user_id = x.user_id where x.company_id = p_company and x.user_id = p_user and x.active and public.member_live(m.employee_id, m.role);
  if not found then raise exception 'احفظ تقاريره أولا' using errcode = '22023'; end if;
  secs := public.report_secs_on(r.sections, r.kinds, r.sec_kinds, p_kind);
  if cardinality(secs) = 0 then raise exception 'لا يصله تقرير في هذا الموعد' using errcode = '22023'; end if;
  em := public.report_to_mail(p_company, p_user);
  if em is null then raise exception 'لا يوجد بريد لهذا المستخدم: أضف بريده في ملف الموظف ليصله التقرير.' using errcode = '22023'; end if;
  if (select count(*) from public.report_requests where company_id = p_company and sent_by is not null and created_at > now() - interval '1 day') >= 10 then raise exception 'حتى 10 نسخ تجربة في اليوم' using errcode = '22023'; end if;
  select x.from_date, x.to_date into a, b from public.report_periods_fy(now(), (select coalesce(c.fy_end_month, 12) from public.companies c where c.id = p_company)) x where x.kind = p_kind;
  if a is null then raise exception 'فترة غير صحيحة' using errcode = '22023'; end if;
  sc := public.member_branch_scope(p_company, p_user);
  insert into public.report_requests(company_id, kind, from_date, to_date, requested_by, sent_by, sections, skip, branch_id, dept_id)
  values (p_company, p_kind, a, b, p_user, (select auth.uid()), secs, array(select x from unnest(r.sections) x where not x = any(secs)), case when sc is null or r.branch_id = any(sc) then r.branch_id else sc[1] end, r.dept_id);
  return em;
end $$;

/* ================= 2. the members of a department's room ================= */
-- the permanent deletion of a company goes table by table before the company itself: the two guards of the kept chat stopped it for every company with a
-- message (since 0309). They step aside for it alone.
select public.zz_p386('chat_keep', 'if tg_op = ''DELETE'' and not exists(select 1 from public.companies where id = old.company_id) then return old; end if;', 'if tg_op = ''DELETE'' and (public.purging() or not exists(select 1 from public.companies where id = old.company_id)) then return old; end if;');
select public.zz_p386('chat_log_keep', 'if tg_op = ''DELETE'' and not exists(select 1 from public.companies where id = old.company_id) then return old; end if;', 'if tg_op = ''DELETE'' and (public.purging() or not exists(select 1 from public.companies where id = old.company_id)) then return old; end if;');
create table if not exists public.chat_room_rules (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  channel_id uuid not null references public.chat_channels(id) on delete cascade,
  user_id uuid not null,
  mode text not null check (mode in ('out','ro','guest','guest_ro')),
  was text check (was in ('out','ro','guest','guest_ro')),   -- what it replaced, so the room is told the right thing
  after_id bigint not null default 0,                        -- a guest reads what came after this message
  from_at timestamptz not null default now(),
  by_user uuid,
  seen_at timestamptz,
  ended_at timestamptz,
  ended_by uuid,
  end_kind text check (end_kind in ('removed','left','changed','moved','gone')),
  check ((ended_at is null) = (end_kind is null))
);
create unique index if not exists chat_room_rules_one on public.chat_room_rules(channel_id, user_id) where ended_at is null;
create index if not exists chat_room_rules_mine on public.chat_room_rules(user_id) where ended_at is null;
create index if not exists chat_room_rules_channel on public.chat_room_rules(channel_id, from_at);
create index if not exists chat_room_rules_company_id_fk on public.chat_room_rules(company_id);
alter table public.chat_room_rules enable row level security;   -- no rule and no grant: read and written through the functions below only
revoke all on public.chat_room_rules from public, anon, authenticated;
drop trigger if exists a0_ro_guard on public.chat_room_rules;
create trigger a0_ro_guard before insert or update or delete on public.chat_room_rules for each row execute function public.ro_guard();
drop trigger if exists chat_keep on public.chat_room_rules;   -- the record of who was added and removed stays
create trigger chat_keep before delete on public.chat_room_rules for each row execute function public.chat_keep();
select public.zz_p386('export_wall', '''chat_review_log'',', '''chat_review_log'',''chat_room_rules'',');

-- the owner reads a department's room from this file on: the last message of before stays the line he does not pass; a room made later is his from its start
do $$ begin
  if not exists(select 1 from information_schema.columns where table_schema = 'public' and table_name = 'chat_channels' and column_name = 'owner_after') then
    alter table public.chat_channels add column owner_after bigint not null default 0, add column owner_from timestamptz not null default now();
    update public.chat_channels c set owner_after = x.m from (select p.channel_id, max(p.id) m from public.chat_posts p group by 1) x where x.channel_id = c.id and c.kind = 'dept';
  end if;
end $$;

-- the caller's place in the rooms of departments, worked out once per statement: member (by the chart, not left out), guest, or reader (the owner)
create or replace function public.chat_dept_places() returns table(channel_id uuid, place text, after_id bigint) language sql stable security definer set search_path = public as $$
  with co as materialized (select x c, public.my_employee(x) e, public.has_role(x, array['owner']) own from public.seat_cos() x),
  ru as materialized (select r.channel_id c, r.mode, r.after_id a from public.chat_room_rules r where r.user_id = (select auth.uid()) and r.ended_at is null),
  rm as (select c.id, c.dept_id, c.owner_after oa, co.own, co.e from co join public.chat_channels c on c.company_id = co.c and c.kind = 'dept' and c.dept_id is not null
          where co.own or c.dept_id = (select x.department_id from public.employees x where x.id = co.e) or c.dept_id in (select d.id from public.departments d where d.head_id = co.e) or c.id in (select ru.c from ru)),
  pl as (select rm.*, ru.mode, ru.a, exists(select 1 from public.employees x where x.id = rm.e and x.department_id = rm.dept_id) or exists(select 1 from public.departments d where d.id = rm.dept_id and d.head_id = rm.e) org from rm left join ru on ru.c = rm.id)
  select pl.id, case when pl.org and pl.mode is distinct from 'out' then 'member' when not pl.org and pl.mode in ('guest','guest_ro') then 'guest' when pl.own then 'reader' end,
         case when pl.org and pl.mode is distinct from 'out' then 0 when pl.own then pl.oa else coalesce(pl.a, 0) end
    from pl where (pl.org and pl.mode is distinct from 'out') or (not pl.org and pl.mode in ('guest','guest_ro')) or pl.own $$;
-- the rooms read from a certain message on (a guest; the owner)
create or replace function public.chat_rooms_from() returns table(channel_id uuid, after_id bigint) language sql stable security definer set search_path = public as $$
  select p.channel_id, p.after_id from public.chat_dept_places() p where p.place <> 'member' and p.after_id > 0 $$;
create or replace function public.chat_post_shown(p_channel uuid, p_post bigint) returns boolean language sql stable security definer set search_path = public as $$
  select not exists(select 1 from public.chat_rooms_from() g where g.channel_id = p_channel and p_post <= g.after_id) $$;

select public.zz_p386('my_chat_ids', 'when ''dept'' then exists(select 1 from public.employees e left join public.departments d on d.id = c.dept_id where e.id = public.my_employee(c.company_id) and (e.department_id = c.dept_id or d.head_id = e.id))',
  'when ''dept'' then c.id in (select g.channel_id from public.chat_dept_places() g)');
-- read only: never for an owner or an admin
select public.zz_p386('chat_can_post', 'select c.archived_at is null and (', 'select c.archived_at is null and (public.has_role(c.company_id, array[''owner'',''admin'']) or not exists(select 1 from public.chat_room_rules r where r.channel_id = c.id and r.user_id = (select auth.uid()) and r.ended_at is null and r.mode in (''ro'',''guest_ro'')))
                     and (');
-- nothing older than the reader's own line, whichever way he asks (files follow their message)
drop policy if exists read_from on public.chat_posts;
create policy read_from on public.chat_posts as restrictive for select to authenticated using (channel_id not in (select g.channel_id from public.chat_rooms_from() g)
  or exists(select 1 from public.chat_rooms_from() g where g.channel_id = chat_posts.channel_id and chat_posts.id > g.after_id));
-- the owner's own count and bell leave out the rooms he only reads; a colleague who names him there is still told in the bell, never on the phone
select public.zz_p386('chat_unread', 'from public.chat_channels c
  cross join lateral', 'from public.chat_channels c left join (select * from public.chat_dept_places()) g on g.channel_id = c.id
  cross join lateral');
select public.zz_p386('chat_unread', 'and p.id > coalesce((select r.last_id', 'and p.id > coalesce(g.after_id, 0) and p.id > coalesce((select r.last_id');
select public.zz_p386('chat_unread', 'and c.id in (select public.my_chat_ids()) and x.n > 0', 'and c.id in (select public.my_chat_ids()) and g.place is distinct from ''reader'' and x.n > 0');
select public.zz_p386('chat_mentions', 'and p.channel_id in (select public.my_chat_ids())', 'and p.channel_id in (select public.my_chat_ids()) and not exists(select 1 from public.chat_rooms_from() g where g.channel_id = p.channel_id and p.id <= g.after_id)');
-- the phone job asked «may he act?» (can_act, about 15 questions each) of every waiting request for every phone, and read two days of messages for every
-- phone. act_maybe answers for all the requests at once: those he can act on for sure, and those only can_act can tell; the rest he cannot. Its
-- rules are those of can_act / can_act_self / req_step_held in sets, and a test compares them person by person. A mention is found by its index (0309's,
-- which «= any» could not use).
create or replace function public.act_maybe() returns table(id uuid, sure boolean) language sql stable security definer set search_path = public as $$
  with my as materialized (select m.company_id c, m.employee_id e from public.members m where m.user_id = (select auth.uid()) and public.is_member(m.company_id)),
  -- himself, and whoever asked him to decide in his place: for those can_act decides each time (sure = false), without the step above
  who as (select my.c, my.e, (select auth.uid()) u, true self from my
    union select my.c, my.e, g.from_user, false from my join public.approval_delegations g on g.company_id = my.c and g.to_user = (select auth.uid()) and g.from_user <> g.to_user and public.riyadh_today() between g.from_date and g.to_date),
  me as materialized (select w.c, m.employee_id e, w.e own, w.u, w.self, z.rl, not (z.rl && array['owner','admin','finance']) and (not w.self or public.fin_can(w.c, 'purch')) buys, c.hr_manager hm, case when w.self then c.request_escalate_days end esc,
      cardinality(coalesce(m.branches, '{}')) = 0 or not m.branch_strict wide
      from who w join public.members m on m.company_id = w.c and m.user_id = w.u join public.companies c on c.id = w.c cross join lateral (select coalesce(m.extra_roles, '{}') || m.role rl) z),
  -- who holds the step of HR, of finance and of the owner, whatever the branch: one of them who is not the requester is enough
  hd as materialized (select distinct me.c, h.employee_id e, coalesce(h.extra_roles, '{}') || h.role rl from me join public.members h on h.company_id = me.c
      where me.rl && array['owner','admin'] and (h.role <> 'employee' or cardinality(coalesce(h.extra_roles, '{}')) > 0) and public.member_live(h.employee_id, h.role) and cardinality(coalesce(h.branches, '{}')) = 0),
  rq as (select me.*, r.id, r.employee_id re, r.step_user su, q.manager_id m1, b.manager_id m2, r.route[r.step + 1] p,
      case when me.esc is not null and coalesce(r.step_at, r.created_at) < now() - make_interval(days => me.esc) then public.step_above(r.route[r.step + 1]) end up
      from me join public.requests r on r.company_id = me.c and r.status = 'pending' left join public.employees q on q.id = r.employee_id left join public.employees b on b.id = q.manager_id),
  -- his by himself: the case of can_act_self, never his own request
  dr as (select rq.*, rq.e is distinct from rq.re and coalesce(case rq.p when 'm' then rq.m1 = rq.e when 'n' then rq.m2 = rq.e when 'u' then rq.su = rq.u when 'h' then rq.hm = rq.u
      when 'p' then rq.rl && array['hr','admin'] and rq.wide when 'f' then 'finance' = any(rq.rl) and rq.wide when 'g' then 'owner' = any(rq.rl) end, false) mine from rq)
  select dr.id, bool_or(dr.mine and dr.self) from dr
   where (dr.self or dr.own is distinct from dr.re) and (dr.mine or (dr.up = 'n' and dr.m2 = dr.e) or (dr.up = 'g' and 'owner' = any(dr.rl))
      or (dr.p = 'b' and dr.buys) or (dr.p = 'p' and dr.rl && array['hr','admin']) or (dr.p = 'f' and 'finance' = any(dr.rl))
      -- the owner and the admins take what nobody holds
      or (dr.rl && array['owner','admin'] and exists(select 1 from unnest(array[dr.p, dr.up]) k(s) where k.s is not null and not case
            when k.s in ('m','n') then exists(select 1 from public.members h where h.company_id = dr.c and h.employee_id = case k.s when 'm' then dr.m1 else dr.m2 end and h.employee_id is distinct from dr.re and public.member_live(h.employee_id, h.role))
            when k.s in ('u','h') then exists(select 1 from public.members h where h.company_id = dr.c and h.user_id = case k.s when 'u' then dr.su else dr.hm end and h.employee_id is distinct from dr.re and public.member_live(h.employee_id, h.role))
            when k.s in ('p','f','g') then exists(select 1 from hd where hd.c = dr.c and hd.rl && case k.s when 'p' then array['hr','admin'] when 'f' then array['finance'] else array['owner'] end and hd.e is distinct from dr.re)
            else false end)))
   group by dr.id $$;
revoke all on function public.act_maybe() from public, anon, authenticated;
select public.zz_p386('push_due', 'and public.member_live(m.employee_id, m.role)),
    ev as (', 'and public.member_live(m.employee_id, m.role)),
    act as materialized (select * from public.act_maybe()),
    ev as (');
select public.zz_p386('push_due', 'from public.requests r join mine on mine.company_id = r.company_id
       where r.status = ''pending'' and', 'from act x join public.requests r on r.id = x.id join mine on mine.company_id = r.company_id
       where r.status = ''pending'' and', 2);
select public.zz_p386('push_due', 'public.can_act(r, r.route[r.step + 1])', 'case when x.sure then true else public.can_act(r, r.route[r.step + 1]) end', 2);
select public.zz_p386('push_due', 'where u.user_id = any(p.mentions) and p.at > since and', 'where p.mentions @> array[u.user_id] and p.at > since and');
select public.zz_p386('push_due', 'and p.deleted_at is null and p.channel_id in (select public.my_chat_ids())', 'and p.deleted_at is null and p.channel_id in (select public.my_chat_ids()) and not exists(select 1 from public.chat_dept_places() g where g.channel_id = p.channel_id and (g.place = ''reader'' or p.id <= g.after_id))
      union all
      select ''chg:'' || r.id, ''أُضفت إلى محادثة قسم'', ''المحادثة الداخلية'', ''#/chat?c='' || r.channel_id
        from public.chat_room_rules r join mine on mine.company_id = r.company_id
       where r.user_id = u.user_id and r.ended_at is null and r.mode in (''guest'',''guest_ro'') and r.from_at > since and r.seen_at is null and r.by_user is distinct from u.user_id and r.channel_id in (select public.my_chat_ids())');
select public.zz_p386('chat_post_in', 'p.id = new.reply_to and p.channel_id = new.channel_id)', 'p.id = new.reply_to and p.channel_id = new.channel_id and public.chat_post_shown(p.channel_id, p.id))');
select public.zz_p386('chat_post_edit', 'or p.channel_id not in (select public.my_chat_ids()) then', 'or p.channel_id not in (select public.my_chat_ids()) or not public.chat_post_shown(p.channel_id, p.id) then');
select public.zz_p386('chat_post_delete', 'or p.channel_id not in (select public.my_chat_ids())', 'or p.channel_id not in (select public.my_chat_ids()) or not public.chat_post_shown(p.channel_id, p.id)');

-- who sets the members: the head of the department, the owner and the admins; never somebody who only looks into the company (0384)
create or replace function public.chat_room_boss(p_channel uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select public.has_role(c.company_id, array['owner','admin']) or c.dept_id in (select public.my_head_depts()) from public.chat_channels c
    where c.id = p_channel and c.kind = 'dept' and c.dept_id is not null and c.company_id in (select public.seat_cos())), false) $$;
create or replace function public.chat_top(p_company uuid, p_user uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.members m where m.company_id = p_company and m.user_id = p_user and (m.role in ('owner','admin') or coalesce(m.extra_roles, '{}') && array['owner','admin'])) $$;

-- the room of a department, made the first time it is asked for
create or replace function public.chat_dept_open(p_company uuid, p_dept uuid) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid; me uuid := public.my_employee(p_company);
begin
  if not p_company in (select public.seat_cos()) or not exists(select 1 from public.departments d where d.id = p_dept and d.company_id = p_company and (coalesce(public.has_role(p_company, array['owner','admin']), false) or coalesce(d.head_id = me, false)
      or exists(select 1 from public.employees e where e.id = me and e.department_id = d.id))) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select id into v from public.chat_channels where dept_id = p_dept and kind = 'dept';
  if v is null then
    insert into public.chat_channels(company_id, kind, dept_id, created_by) values (p_company, 'dept', p_dept, null) on conflict do nothing;
    select id into v from public.chat_channels where dept_id = p_dept and kind = 'dept';
  end if;
  return v;
end $$;

-- the rooms the caller looks after; «place» = his own place in each, «new» = what the owner has not read in a room he only reads
create or replace function public.chat_dept_rooms(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare top boolean := coalesce(public.has_role(p_company, array['owner','admin']), false); me uuid := public.my_employee(p_company);
begin
  if not p_company in (select public.seat_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((with pl as materialized (select * from public.chat_dept_places()),
    n as (select e.department_id d, count(*) k from public.members m join public.employees e on e.id = m.employee_id where m.company_id = p_company and (e.end_date is null or e.end_date >= public.riyadh_today()) group by 1),
    ru as (select r.channel_id c, count(*) filter (where r.mode = 'out') o, count(*) filter (where r.mode in ('ro','guest_ro')) ro, count(*) filter (where r.mode in ('guest','guest_ro')) g from public.chat_room_rules r where r.company_id = p_company and r.ended_at is null group by 1)
    select jsonb_agg(jsonb_build_object('dept', d.id, 'name', d.name, 'name_en', d.name_en, 'head', h.full_name, 'head_en', h.full_name_en, 'channel', c.id, 'place', pl.place,
        'new', case when pl.place = 'reader' then (select count(*) from public.chat_posts p where p.channel_id = c.id and p.user_id <> (select auth.uid()) and p.id > greatest(pl.after_id, coalesce((select r.last_id from public.chat_reads r where r.channel_id = c.id and r.user_id = (select auth.uid())), 0))) end,
        'n', coalesce(n.k, 0), 'out', coalesce(ru.o, 0), 'ro', coalesce(ru.ro, 0), 'guests', coalesce(ru.g, 0)) order by d.name)
      from public.departments d left join public.employees h on h.id = d.head_id left join public.chat_channels c on c.dept_id = d.id and c.kind = 'dept' left join n on n.d = d.id left join ru on ru.c = c.id left join pl on pl.channel_id = c.id
     where d.company_id = p_company and (top or coalesce(d.head_id = me, false))), '[]');
end $$;

-- who is in the room: its people read the list, whoever sets it also sees those left out
create or replace function public.chat_room_members(p_channel uuid, p_q text default null, p_offset int default 0) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare c public.chat_channels; boss boolean := public.chat_room_boss(p_channel); w text[] := public.ar_words(coalesce(p_q, '')); h uuid;
begin
  select * into c from public.chat_channels where id = p_channel and kind = 'dept';
  if not found or c.dept_id is null or not (boss or p_channel in (select public.my_chat_ids())) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select d.head_id into h from public.departments d where d.id = c.dept_id;
  return (with a as (select m.user_id, m.role, coalesce(e.full_name, public.co_uname(c.company_id, m.user_id)) nm, e.full_name_en nme, e.job_title job, e.job_title_en jobe, dd.name dn, dd.name_en dne, r.mode, r.from_at since, r.by_user,
        coalesce(e.department_id = c.dept_id or e.id = h, false) org, coalesce(e.id = h, false) head
      from public.members m left join public.employees e on e.id = m.employee_id left join public.departments dd on dd.id = e.department_id
      left join public.chat_room_rules r on r.channel_id = p_channel and r.user_id = m.user_id and r.ended_at is null
     where m.company_id = c.company_id and (e.department_id = c.dept_id or e.id = h or r.mode in ('guest','guest_ro')) and (e.end_date is null or e.end_date >= public.riyadh_today() or m.role = 'owner')),
   i as (select a.*, case when org then coalesce(case when mode in ('out','ro') then mode end, 'in') else mode end st from a),
   v as (select * from i where st <> 'out' or boss),
   f as (select * from v where cardinality(w) = 0 or public.ar_key(concat_ws(' ', nm, nme, job, jobe, dn, dne)) like all (w))
   select jsonb_build_object('boss', boss, 'total', (select count(*) from f), 'in', (select count(*) from i where st <> 'out'), 'out', case when boss then (select count(*) from i where st = 'out') end, 'guests', (select count(*) from i where not org),
     'noacc', (select count(*) from public.employees e where e.department_id = c.dept_id and (e.end_date is null or e.end_date >= public.riyadh_today()) and not exists(select 1 from public.members m where m.company_id = c.company_id and m.employee_id = e.id)),
     'rows', coalesce((select jsonb_agg(jsonb_build_object('user_id', x.user_id, 'name', x.nm, 'name_en', x.nme, 'job', x.job, 'job_en', x.jobe, 'dept', case when not x.org then x.dn end, 'dept_en', case when not x.org then x.dne end, 'head', x.head,
         'top', public.chat_top(c.company_id, x.user_id), 'st', x.st, 'since', case when x.st <> 'in' then x.since end, 'by', case when x.st <> 'in' then public.co_uname(c.company_id, x.by_user) end) order by x.o, x.nm, x.user_id)
       from (select f.*, case when head then 0 when st in ('guest','guest_ro') then 1 when st = 'out' then 2 when st = 'ro' then 3 else 4 end o from f order by o, nm, user_id limit 50 offset greatest(coalesce(p_offset, 0), 0)) x), '[]')));
end $$;

-- one step on one person: in (back to the chart's own rule), out, ro; guest, guest_ro, gone for somebody from elsewhere
create or replace function public.chat_room_set(p_channel uuid, p_user uuid, p_mode text) returns void language plpgsql security definer set search_path = public as $$
declare c public.chat_channels; me uuid := (select auth.uid()); r public.chat_room_rules; emp uuid; org boolean; head boolean; top boolean; aft bigint;
begin
  if not public.chat_room_boss(p_channel) then raise exception 'يحدد أعضاء المحادثة مدير القسم أو المالك أو مدير النظام' using errcode = '42501'; end if;
  if p_mode is null or not p_mode in ('in','out','ro','guest','guest_ro','gone') then raise exception 'اختيار غير صحيح' using errcode = '22023'; end if;
  select * into c from public.chat_channels where id = p_channel for update;
  if c.archived_at is not null then raise exception 'القناة مؤرشفة: للقراءة فقط'; end if;
  select m.employee_id into emp from public.members m where m.company_id = c.company_id and m.user_id = p_user and (p_mode in ('gone','in') or public.member_live(m.employee_id, m.role));
  if not found then raise exception 'اختر زميلا من المنشأة' using errcode = '22023'; end if;
  head := exists(select 1 from public.departments d where d.id = c.dept_id and d.head_id = emp);
  org := head or exists(select 1 from public.employees e where e.id = emp and e.department_id = c.dept_id);
  top := public.chat_top(c.company_id, p_user);
  select * into r from public.chat_room_rules x where x.channel_id = p_channel and x.user_id = p_user and x.ended_at is null;
  if org and not p_mode in ('in','out','ro') then raise exception 'هو من القسم أصلا' using errcode = '22023'; end if;
  if not org and not p_mode in ('guest','guest_ro','gone') then raise exception 'ليس من القسم: أضفه ضيفا' using errcode = '22023'; end if;
  if head and p_mode in ('out','ro') then raise exception 'مدير القسم يبقى في محادثة قسمه' using errcode = '22023'; end if;
  if top and p_user is distinct from me and p_mode in ('out','ro','guest_ro','gone') then raise exception 'لا يُخرج أحد المالك ولا مدير النظام: يغادر بنفسه' using errcode = '42501'; end if;
  if p_mode in ('in','gone') then
    if r.id is null then return; end if;
    update public.chat_room_rules set ended_at = now(), ended_by = me, end_kind = 'removed' where id = r.id; return;
  end if;
  if r.mode = p_mode then return; end if;
  if p_mode in ('guest','guest_ro') and r.id is null and (select count(*) from public.chat_room_rules x where x.channel_id = p_channel and x.ended_at is null and x.mode in ('guest','guest_ro')) >= 50 then raise exception 'حتى 50 ضيفا في المحادثة' using errcode = '22023'; end if;
  aft := case when p_mode in ('guest','guest_ro') then case when r.mode in ('guest','guest_ro') then r.after_id else coalesce((select max(p.id) from public.chat_posts p where p.channel_id = p_channel), 0) end else 0 end;
  if r.id is not null then update public.chat_room_rules set ended_at = now(), ended_by = me, end_kind = 'changed' where id = r.id; end if;
  insert into public.chat_room_rules(company_id, channel_id, user_id, mode, was, after_id, by_user, seen_at) values (c.company_id, p_channel, p_user, p_mode, r.mode, aft, me, case when p_user = me then now() when r.mode in ('guest','guest_ro') then r.seen_at end);
end $$;

-- a guest leaves when he likes; an owner or admin who belongs to the department too. The others are there by the organisation chart.
create or replace function public.chat_room_leave(p_channel uuid) returns void language plpgsql security definer set search_path = public as $$
declare c public.chat_channels; me uuid := (select auth.uid()); pl text;
begin
  select * into c from public.chat_channels where id = p_channel and kind = 'dept' and company_id in (select public.seat_cos()) for update;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select p.place into pl from public.chat_dept_places() p where p.channel_id = p_channel;
  if pl is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if pl = 'guest' then
    update public.chat_room_rules set ended_at = now(), ended_by = me, end_kind = 'left' where channel_id = p_channel and user_id = me and ended_at is null; return;
  end if;
  if pl <> 'member' or not public.chat_top(c.company_id, me) or c.dept_id in (select public.my_head_depts()) then raise exception 'لا يمكن مغادرة هذه المحادثة'; end if;
  update public.chat_room_rules set ended_at = now(), ended_by = me, end_kind = 'changed' where channel_id = p_channel and user_id = me and ended_at is null;
  insert into public.chat_room_rules(company_id, channel_id, user_id, mode, by_user, seen_at) values (c.company_id, p_channel, me, 'out', me, now());
end $$;

-- what the open room needs beside its messages, asked with every look: am I still in, may I write, and what was changed in its members
create or replace function public.chat_room_state(p_channel uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare c public.chat_channels; me uuid := (select auth.uid()); r public.chat_room_rules; pl text; fr timestamptz;
begin
  select * into c from public.chat_channels where id = p_channel and company_id in (select public.seat_cos());
  if c.id is null or not coalesce(p_channel in (select public.my_chat_ids()), false) then return jsonb_build_object('in', false); end if;
  if c.kind <> 'dept' or c.dept_id is null then return jsonb_build_object('in', true, 'post', public.chat_can_post(p_channel)); end if;
  select p.place into pl from public.chat_dept_places() p where p.channel_id = p_channel;
  select * into r from public.chat_room_rules x where x.channel_id = p_channel and x.user_id = me and x.ended_at is null;
  fr := case when pl = 'member' then null when public.has_role(c.company_id, array['owner']) then case when c.owner_after > 0 then c.owner_from end else r.from_at end;
  return jsonb_build_object('in', true, 'post', public.chat_can_post(p_channel), 'boss', public.chat_room_boss(p_channel), 'place', pl, 'since', fr, 'fresh', pl = 'guest' and r.seen_at is null,
    'owner_from', case when c.owner_after > 0 then c.owner_from end,
    'leave', pl = 'guest' or (pl = 'member' and public.chat_top(c.company_id, me) and not c.dept_id in (select public.my_head_depts())),
    'log', coalesce((select jsonb_agg(jsonb_build_object('at', z.at, 'what', z.what, 'who', public.co_uname(c.company_id, z.who), 'by', case when z.by is distinct from z.who then public.co_uname(c.company_id, z.by) end, 'me', z.who = me) order by z.at, z.n) from (
        select y.* from (
          select x.from_at at, 2 n, case when x.mode in ('guest','guest_ro') and x.was in ('guest','guest_ro') then case x.mode when 'guest' then 'write' else 'read' end when x.mode = 'guest' then 'add' when x.mode = 'guest_ro' then 'add_ro' when x.mode = 'ro' then case x.was when 'out' then 'back_ro' else 'read' end
              when x.by_user = x.user_id then 'left' else 'out' end what, x.user_id who, x.by_user by from public.chat_room_rules x where x.channel_id = p_channel
          union all
          select x.ended_at, 1, case when x.end_kind = 'left' then 'left' when x.mode in ('guest','guest_ro') then 'out' when x.mode = 'out' then 'back' else 'write' end, x.user_id, x.ended_by from public.chat_room_rules x where x.channel_id = p_channel and x.end_kind in ('removed','left')) y
         where fr is null or y.at >= fr order by y.at desc, y.n desc limit 100) z), '[]'));
end $$;
-- the bell of somebody added to a room, until he opens it
create or replace function public.chat_room_seen(p_channel uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(p_channel in (select public.my_chat_ids()), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.chat_room_rules set seen_at = now() where channel_id = p_channel and user_id = (select auth.uid()) and ended_at is null and seen_at is null;
end $$;
create or replace function public.chat_added(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not p_company in (select public.seat_cos()) then return '[]'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('channel', r.channel_id, 'dept', d.name, 'dept_en', d.name_en, 'at', r.from_at, 'by', public.co_uname(p_company, r.by_user)) order by r.from_at desc)
    from public.chat_room_rules r join public.chat_channels c on c.id = r.channel_id join public.departments d on d.id = c.dept_id
   where r.company_id = p_company and r.user_id = (select auth.uid()) and r.ended_at is null and r.seen_at is null and r.mode in ('guest','guest_ro') and r.channel_id in (select public.my_chat_ids())), '[]');
end $$;

-- a word in one conversation: under the caller's own rules (security invoker), the newest first
create or replace function public.chat_search(p_channel uuid, p_q text, p_before bigint default null) returns table(id bigint, user_id uuid, at timestamptz, body text) language sql stable set search_path = public as $$
  select p.id, p.user_id, p.at, left(p.body, 400) from public.chat_posts p where p.channel_id = p_channel and p.deleted_at is null and (p_before is null or p.id < p_before)
     and length(btrim(coalesce(p_q, ''))) >= 2 and public.ar_key(p.body) like all (public.ar_words(p_q)) order by p.id desc limit 50 $$;

-- moving between departments, a new head, and leaving the company end what no longer fits: nobody comes back later to an old exception
create or replace function public.chat_rules_moved() returns trigger language plpgsql security definer set search_path = public as $$
begin
  update public.chat_room_rules r set ended_at = now(), ended_by = (select auth.uid()), end_kind = 'moved' from public.chat_channels c, public.members m
   where r.ended_at is null and c.id = r.channel_id and c.company_id = new.company_id and c.kind = 'dept' and c.dept_id in (old.department_id, new.department_id) and m.company_id = new.company_id and m.employee_id = new.id and m.user_id = r.user_id
     and ((c.dept_id = old.department_id and r.mode in ('out','ro')) or (c.dept_id = new.department_id and r.mode in ('guest','guest_ro')));
  return null;
end $$;
drop trigger if exists chat_rules_moved on public.employees;
create trigger chat_rules_moved after update of department_id on public.employees for each row when (old.department_id is distinct from new.department_id) execute function public.chat_rules_moved();
create or replace function public.chat_rules_head() returns trigger language plpgsql security definer set search_path = public as $$
begin
  update public.chat_room_rules r set ended_at = now(), ended_by = (select auth.uid()), end_kind = 'moved' from public.chat_channels c, public.members m
   where r.ended_at is null and c.id = r.channel_id and c.kind = 'dept' and c.dept_id = new.id and m.company_id = new.company_id and m.employee_id = new.head_id and m.user_id = r.user_id;
  return null;
end $$;
drop trigger if exists chat_rules_head on public.departments;
create trigger chat_rules_head after update of head_id on public.departments for each row when (new.head_id is not null and old.head_id is distinct from new.head_id) execute function public.chat_rules_head();
create or replace function public.chat_rules_gone() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if public.purging() or not exists(select 1 from public.companies where id = old.company_id) then return null; end if;
  update public.chat_room_rules set ended_at = now(), ended_by = (select auth.uid()), end_kind = 'gone' where company_id = old.company_id and user_id = old.user_id and ended_at is null;
  return null;
end $$;
drop trigger if exists chat_rules_gone on public.members;
create trigger chat_rules_gone after delete on public.members for each row execute function public.chat_rules_gone();
-- the same account on another employee record is a new start
drop trigger if exists chat_rules_moved_member on public.members;
create trigger chat_rules_moved_member after update of employee_id on public.members for each row when (old.employee_id is distinct from new.employee_id) execute function public.chat_rules_gone();
-- service that had ended and starts again (the date cleared or moved forward): a new start as well, not the place he had
create or replace function public.chat_rules_back() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if old.end_date < public.riyadh_today() and (new.end_date is null or new.end_date >= public.riyadh_today()) then
    update public.chat_room_rules r set ended_at = now(), ended_by = (select auth.uid()), end_kind = 'gone' from public.members m
     where r.ended_at is null and r.company_id = new.company_id and m.company_id = new.company_id and m.employee_id = new.id and m.user_id = r.user_id;
  end if;
  return null;
end $$;
drop trigger if exists chat_rules_back on public.employees;
create trigger chat_rules_back after update of end_date on public.employees for each row when (old.end_date is not null and old.end_date is distinct from new.end_date) execute function public.chat_rules_back();

-- whom to talk to: my people (team), my department's colleagues (dept), heads of departments, the owner, everybody. Any member may already write to
-- any other (chat_people); the job and the department of somebody outside the caller's branches are not told, except of a head or the owner.
create or replace function public.chat_pick(p_company uuid, p_scope text, p_q text default null, p_offset int default 0, p_channel uuid default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := (select auth.uid()); emp uuid := public.my_employee(p_company); w text[] := public.ar_words(coalesce(p_q, '')); whole boolean; dp uuid; rd uuid;
begin
  if not p_company in (select public.seat_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_scope is null or not p_scope in ('team','dept','heads','owner','all') then raise exception 'اختيار غير صحيح' using errcode = '22023'; end if;
  whole := p_company in (select public.unscoped_cos()); select e.department_id into dp from public.employees e where e.id = emp;
  if p_channel is not null then   -- choosing a guest: without the people of that department and the guests already there
    if not public.chat_room_boss(p_channel) then raise exception 'غير مصرح' using errcode = '42501'; end if;
    select c.dept_id into rd from public.chat_channels c where c.id = p_channel and c.company_id = p_company; if rd is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  end if;
  return (with tm as (select x from public.my_tree_ids() x where p_scope = 'team'), sc as (select s.employee_id from public.scoped_emps() s where s.company_id = p_company and not whole),
   hd as (select d.head_id h, min(d.name) n, min(d.name_en) ne from public.departments d where d.company_id = p_company and d.head_id is not null group by 1),
   b as (select m.user_id, coalesce(e.full_name, public.co_uname(p_company, m.user_id)) nm, e.full_name_en nme, hd.h is not null head, m.role = 'owner' own, whole or hd.h is not null or m.role = 'owner' or e.id in (select employee_id from sc) told,
        e.job_title job, e.job_title_en jobe, case when p_scope = 'heads' then hd.n else d.name end dn, case when p_scope = 'heads' then hd.ne else d.name_en end dne
      from public.members m left join public.employees e on e.id = m.employee_id left join public.departments d on d.id = e.department_id left join hd on hd.h = e.id
     where m.company_id = p_company and m.user_id <> me and (m.role = 'owner' or e.end_date is null or e.end_date >= public.riyadh_today())
       and case p_scope when 'team' then e.id in (select x from tm) when 'dept' then e.department_id = dp when 'heads' then hd.h is not null when 'owner' then m.role = 'owner' else true end
       and (rd is null or not (coalesce(e.department_id = rd, false) or coalesce(e.id = (select x.head_id from public.departments x where x.id = rd), false)
            or exists(select 1 from public.chat_room_rules r where r.channel_id = p_channel and r.user_id = m.user_id and r.ended_at is null and r.mode in ('guest','guest_ro'))))),
   a as (select user_id, nm, nme, head, own, case when told then job end job, case when told then jobe end jobe, case when told then dn end dn, case when told then dne end dne from b),
   f as (select * from a where cardinality(w) = 0 or public.ar_key(concat_ws(' ', nm, nme, job, jobe, dn, dne)) like all (w))
   select jsonb_build_object('total', (select count(*) from f), 'rows', coalesce((select jsonb_agg(jsonb_build_object('user_id', x.user_id, 'name', x.nm, 'name_en', x.nme, 'job', x.job, 'job_en', x.jobe, 'dept', x.dn, 'dept_en', x.dne, 'head', x.head, 'owner', x.own) order by x.dn nulls last, x.nm, x.user_id)
     from (select * from f order by dn nulls last, nm, user_id limit 50 offset greatest(coalesce(p_offset, 0), 0)) x), '[]')));
end $$;

-- what «محادثة جديدة» offers: the departments I head, my own department and my manager
create or replace function public.chat_new_info(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare emp uuid := public.my_employee(p_company);
begin
  if not p_company in (select public.seat_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('top', coalesce(public.has_role(p_company, array['owner','admin']), false), 'owner', coalesce(public.has_role(p_company, array['owner']), false),
    'heads', coalesce((select jsonb_agg(jsonb_build_object('dept', d.id, 'name', d.name, 'name_en', d.name_en) order by d.name) from public.departments d where d.company_id = p_company and d.head_id = emp), '[]'),
    'team', exists(select 1 from public.my_tree_ids() x join public.employees e on e.id = x and e.company_id = p_company),
    'dept', (select jsonb_build_object('dept', d.id, 'name', d.name, 'name_en', d.name_en, 'out', exists(select 1 from public.chat_channels c join public.chat_room_rules r on r.channel_id = c.id where c.dept_id = d.id and c.kind = 'dept' and r.user_id = (select auth.uid()) and r.ended_at is null and r.mode = 'out'))
        from public.employees e join public.departments d on d.id = e.department_id where e.id = emp),
    'manager', (select jsonb_build_object('user_id', m.user_id, 'name', b.full_name, 'name_en', b.full_name_en, 'job', b.job_title, 'job_en', b.job_title_en) from public.employees e join public.employees b on b.id = e.manager_id
        left join public.members m on m.company_id = p_company and m.employee_id = b.id and public.member_live(m.employee_id, m.role) where e.id = emp limit 1));
end $$;

/* ================= who may call what ================= */
revoke all on function public.report_sec_kinds(text[], jsonb, text), public.report_secs_on(text[], text[], jsonb, text), public.report_recipients_norm(), public.report_usual(uuid, uuid), public.co_uname(uuid, uuid), public.report_to_mail(uuid, uuid),
  public.chat_dept_places(), public.chat_post_shown(uuid, bigint), public.chat_room_boss(uuid), public.chat_top(uuid, uuid), public.chat_rules_moved(), public.chat_rules_head(), public.chat_rules_gone(), public.chat_rules_back() from public, anon, authenticated;
revoke all on function public.report_to_list(uuid, text, int), public.report_to_pick(uuid, text), public.report_to_person(uuid, uuid), public.report_to_save(uuid, uuid, jsonb, uuid, uuid), public.report_to_stop(uuid, uuid), public.report_to_try(uuid, uuid, text),
  public.chat_rooms_from(), public.chat_dept_open(uuid, uuid), public.chat_dept_rooms(uuid), public.chat_room_members(uuid, text, int), public.chat_room_set(uuid, uuid, text), public.chat_room_leave(uuid), public.chat_room_state(uuid),
  public.chat_room_seen(uuid), public.chat_added(uuid), public.chat_search(uuid, text, bigint), public.chat_pick(uuid, text, text, int, uuid), public.chat_new_info(uuid) from public, anon, authenticated;
grant execute on function public.report_to_list(uuid, text, int), public.report_to_pick(uuid, text), public.report_to_person(uuid, uuid), public.report_to_save(uuid, uuid, jsonb, uuid, uuid), public.report_to_stop(uuid, uuid), public.report_to_try(uuid, uuid, text),
  public.chat_rooms_from(), public.chat_dept_open(uuid, uuid), public.chat_dept_rooms(uuid), public.chat_room_members(uuid, text, int), public.chat_room_set(uuid, uuid, text), public.chat_room_leave(uuid), public.chat_room_state(uuid),
  public.chat_room_seen(uuid), public.chat_added(uuid), public.chat_search(uuid, text, bigint), public.chat_pick(uuid, text, text, int, uuid), public.chat_new_info(uuid) to authenticated;   -- chat_rooms_from: used inside the policy on chat_posts (the caller's own rooms only)
drop function public.zz_p386(text, text, text, int);
