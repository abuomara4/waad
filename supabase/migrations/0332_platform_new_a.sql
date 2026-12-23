-- 0332 — shared platform, «غير موجودة» list (2026-12-23, chunk c21). Free, no outside service, no new host.
-- Sections:
--   1. custom roles named by the company (a base job + a permission list), assigned to people; editing a role updates its holders
--   2. per-person grants: «export» (when the company restricts exports) and «sens» (see ID / IBAN / salary unmasked)
--   3. company privacy switches: mask sensitive fields, restrict exports; reveal and export are logged
--   4. sessions of the company's people for the owner / admins: list and end (one or all)
--   5. sign-in and API keys limited to IP ranges
--   6. sign-in log: successful sign-ins and failed attempts, seen by the owner / admins of the person's company
--   7. security feed for the company's SIEM: an API key with scope «audit» pulls the logs; owner / admins download a file
--   8. «who approved what and when»: one report over the approval records
--   9. requests: return for changes, ask for clarification, answer, resubmit
--  10. notification settings per person (in-app / phone per category, quiet hours) and categories a company keeps on
--  11. company outgoing mailbox: e-mails Waad sends for the company to outside parties leave from the company's own address
--  12. recycle bin: deleted records listed from the audit log and restored (the whole deletion together)
-- Platform admins get nothing new here: no function in this file answers them about a company.

/* ================= 1. custom roles ================= */
create table if not exists public.custom_roles (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 80),
  name_en text check (name_en is null or length(name_en) <= 80),
  base_role text not null check (base_role in ('manager','accountant','storekeeper')),
  perms text[] not null default '{}',
  grants text[] not null default '{}' check (grants <@ array['export','sens']),
  note text check (note is null or length(note) <= 500),
  active boolean not null default true,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create unique index if not exists custom_roles_name on public.custom_roles(company_id, lower(btrim(name)));
alter table public.custom_roles enable row level security;
drop policy if exists custom_roles_read on public.custom_roles;
create policy custom_roles_read on public.custom_roles for select to authenticated
  using (company_id in (select public.role_cos(array['owner','admin','hr'])));
revoke insert, update, delete on public.custom_roles from anon, authenticated;
alter table public.members add column if not exists custom_role_id uuid references public.custom_roles(id) on delete set null;
create index if not exists members_custom_role on public.members(custom_role_id) where custom_role_id is not null;

-- per-person grants that are not job permissions (kept apart from member_perms: a row there replaces the job's whole list)
create table if not exists public.member_grants (
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('export','sens')),
  on_ boolean not null default true,
  by_user uuid default auth.uid(), at timestamptz not null default now(),
  primary key (company_id, user_id, kind)
);
alter table public.member_grants enable row level security;
drop policy if exists member_grants_read on public.member_grants;
create policy member_grants_read on public.member_grants for select to authenticated
  using (user_id = (select auth.uid()) or company_id in (select public.role_cos(array['owner','admin','hr'])));
revoke insert, update, delete on public.member_grants from anon, authenticated;

-- the permissions a custom role may hold: the same list member_perms accepts
create or replace function public.cr_perm_list() returns text[] language sql immutable set search_path = public as $$
  select array['dash','sales','purch','stock','stockadj','items','void','je','jepost','ledger','reports','vat','coa','payroll','settings','mkt','proj',
               'hr_emp','hr_att','hr_pay','hr_disc','hr_recruit','hr_train','hr_ann','hr_cdocs','hr_att_edit','hr_pay_prep']
$$;
revoke all on function public.cr_perm_list() from public, anon, authenticated;

-- a person's roles changed by hand (set_member_access) end the custom role link; the assignment itself marks the session
create or replace function public.cr_member_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if coalesce(current_setting('waad.cr', true), '') <> '1' and new.custom_role_id is not distinct from old.custom_role_id
     and (new.role is distinct from old.role or new.extra_roles is distinct from old.extra_roles) then
    new.custom_role_id := null;
  end if;
  return new;
end $$;
revoke all on function public.cr_member_guard() from public, anon, authenticated;
drop trigger if exists cr_member_guard on public.members;
create trigger cr_member_guard before update on public.members for each row execute function public.cr_member_guard();

-- write one person's permissions from a role (internal)
create or replace function public.cr_apply(p_company uuid, p_user uuid, r public.custom_roles) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform set_config('waad.cr', '1', true);
  update public.members set role = r.base_role, extra_roles = '{}', custom_role_id = r.id where company_id = p_company and user_id = p_user;
  perform set_config('waad.cr', '', true);
  delete from public.member_perms where company_id = p_company and user_id = p_user and not (perm = any(r.perms));
  insert into public.member_perms(company_id, user_id, perm) select p_company, p_user, x from unnest(r.perms) x on conflict do nothing;
  insert into public.member_grants(company_id, user_id, kind, on_) select p_company, p_user, k, k = any(r.grants) from unnest(array['export','sens']) k
  on conflict (company_id, user_id, kind) do update set on_ = excluded.on_, by_user = auth.uid(), at = now();
end $$;
revoke all on function public.cr_apply(uuid, uuid, public.custom_roles) from public, anon, authenticated;

create or replace function public.custom_role_save(p_company uuid, p_id uuid, p_name text, p_name_en text, p_base text, p_perms text[], p_grants text[], p_note text, p_active boolean)
returns uuid language plpgsql security definer set search_path = public as $$
declare r public.custom_roles; v_id uuid; m record;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'للمالك ومدير النظام والموارد البشرية' using errcode = '42501'; end if;
  if coalesce(p_base, '') not in ('manager','accountant','storekeeper') then raise exception 'اختر الوظيفة الأساسية'; end if;
  p_perms := array(select distinct x from unnest(coalesce(p_perms, '{}')) x where x is not null order by 1);
  p_grants := array(select distinct x from unnest(coalesce(p_grants, '{}')) x where x is not null order by 1);
  if not (p_perms <@ public.cr_perm_list()) then raise exception 'صلاحية غير معروفة'; end if;
  if not (p_grants <@ array['export','sens']) then raise exception 'إذن غير معروف'; end if;
  if cardinality(p_perms) = 0 then raise exception 'اختر صلاحية واحدة على الأقل'; end if;
  -- HR may not grant what only the owner / admins hold: unmasked sensitive data
  if 'sens' = any(p_grants) and not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'إذن البيانات الحساسة يمنحه المالك أو مدير النظام' using errcode = '42501'; end if;
  if p_id is null then
    if (select count(*) from public.custom_roles where company_id = p_company) >= 100 then raise exception '100 دور على الأكثر'; end if;
    insert into public.custom_roles(company_id, name, name_en, base_role, perms, grants, note, active)
    values (p_company, btrim(p_name), nullif(btrim(coalesce(p_name_en, '')), ''), p_base, p_perms, p_grants, nullif(btrim(coalesce(p_note, '')), ''), coalesce(p_active, true))
    returning id into v_id;
  else
    select * into r from public.custom_roles where id = p_id and company_id = p_company for update;
    if not found then raise exception 'الدور غير موجود'; end if;
    update public.custom_roles set name = btrim(p_name), name_en = nullif(btrim(coalesce(p_name_en, '')), ''), base_role = p_base, perms = p_perms, grants = p_grants,
           note = nullif(btrim(coalesce(p_note, '')), ''), active = coalesce(p_active, true), updated_at = now()
     where id = p_id and company_id = p_company;
    v_id := p_id;
    select * into r from public.custom_roles where id = p_id;
    -- the role's holders follow it (an inactive role keeps its holders' last permissions until they are moved)
    if r.active then
      for m in select user_id from public.members where company_id = p_company and custom_role_id = p_id loop
        perform public.cr_apply(p_company, m.user_id, r);
      end loop;
    end if;
  end if;
  perform public.access_add(p_company, auth.uid(), public.signer_name(p_company), 'security', null, 'role:' || v_id, left('دور مخصص: ' || btrim(p_name), 150));
  return v_id;
end $$;

create or replace function public.custom_role_assign(p_company uuid, p_user uuid, p_role uuid) returns void
language plpgsql security definer set search_path = public as $$
declare m public.members; r public.custom_roles; old_roles text[];
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'للمالك ومدير النظام والموارد البشرية' using errcode = '42501'; end if;
  select * into m from public.members where company_id = p_company and user_id = p_user for update;
  if not found then raise exception 'المستخدم غير موجود في المنشأة'; end if;
  if p_user = (select auth.uid()) then raise exception 'لا يمكنك تعديل صلاحياتك بنفسك'; end if;
  if m.role = 'owner' then raise exception 'المالك له كل الصلاحيات دائماً ولا تُعدَّل'; end if;
  old_roles := array[m.role] || coalesce(m.extra_roles, '{}');
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) and old_roles && array['hr','admin','finance'] then
    raise exception 'صلاحيات الموارد البشرية والمالية ومدير النظام يعدّلها المالك' using errcode = '42501'; end if;
  if p_role is null then
    perform set_config('waad.cr', '1', true);
    update public.members set custom_role_id = null where company_id = p_company and user_id = p_user;
    perform set_config('waad.cr', '', true);
    return;
  end if;
  select * into r from public.custom_roles where id = p_role and company_id = p_company;
  if not found or not r.active then raise exception 'الدور غير موجود أو موقوف'; end if;
  if not coalesce(public.can_invite(p_company, r.base_role), false) then raise exception 'غير مصرح لك بمنح هذه الوظيفة' using errcode = '42501'; end if;
  if 'sens' = any(r.grants) and not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'إذن البيانات الحساسة يمنحه المالك أو مدير النظام' using errcode = '42501'; end if;
  perform public.cr_apply(p_company, p_user, r);
  perform public.access_add(p_company, auth.uid(), public.signer_name(p_company), 'security', null, 'role_assign:' || p_user, left('إسناد دور: ' || r.name, 150));
end $$;

-- the roles with their holders' count, for the roles page
create or replace function public.custom_roles_list(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then '[]'::jsonb else
    coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'name', r.name, 'name_en', r.name_en, 'base_role', r.base_role, 'perms', r.perms, 'grants', r.grants,
        'note', r.note, 'active', r.active, 'n', (select count(*) from public.members m where m.company_id = r.company_id and m.custom_role_id = r.id),
        'holders', coalesce((select jsonb_agg(jsonb_build_object('user_id', m.user_id, 'name', coalesce(e.full_name, u.email)) order by coalesce(e.full_name, u.email))
           from public.members m left join public.employees e on e.id = m.employee_id left join auth.users u on u.id = m.user_id
          where m.company_id = r.company_id and m.custom_role_id = r.id), '[]'))
      order by r.active desc, r.name) from public.custom_roles r where r.company_id = p_company), '[]') end
$$;
revoke all on function public.custom_role_save(uuid, uuid, text, text, text, text[], text[], text, boolean), public.custom_role_assign(uuid, uuid, uuid), public.custom_roles_list(uuid) from public, anon;
grant execute on function public.custom_role_save(uuid, uuid, text, text, text, text[], text[], text, boolean), public.custom_role_assign(uuid, uuid, uuid), public.custom_roles_list(uuid) to authenticated;

/* ================= 2–3. grants, masking and export rules ================= */
alter table public.companies add column if not exists mask_sensitive boolean not null default false;
alter table public.companies add column if not exists export_restricted boolean not null default false;

create or replace function public.grant_on(p_company uuid, p_kind text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.member_grants g where g.company_id = p_company and g.user_id = (select auth.uid()) and g.kind = p_kind and g.on_)
$$;
revoke all on function public.grant_on(uuid, text) from public, anon, authenticated;

-- what this person may do here: see sensitive fields unmasked, export
create or replace function public.my_privacy(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when not coalesce(public.is_member(p_company), false) then null else
    jsonb_build_object('mask', c.mask_sensitive, 'restricted', c.export_restricted,
      'sens_ok', not c.mask_sensitive or coalesce(public.has_role(p_company, array['owner','admin']), false) or public.grant_on(p_company, 'sens'),
      'export_ok', not c.export_restricted or coalesce(public.has_role(p_company, array['owner','admin']), false) or public.grant_on(p_company, 'export'))
  end from public.companies c where c.id = p_company
$$;
create or replace function public.privacy_set(p_company uuid, p_mask boolean, p_restrict boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  update public.companies set mask_sensitive = coalesce(p_mask, false), export_restricted = coalesce(p_restrict, false) where id = p_company;
  perform public.access_add(p_company, auth.uid(), public.signer_name(p_company), 'security', null, 'privacy',
    'إخفاء البيانات الحساسة: ' || case when p_mask then 'نعم' else 'لا' end || ' · تقييد التصدير: ' || case when p_restrict then 'نعم' else 'لا' end);
end $$;
-- one grant for one person (owner / admin; HR may grant «export» only)
create or replace function public.member_grant_set(p_company uuid, p_user uuid, p_kind text, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_kind not in ('export','sens') then raise exception 'إذن غير معروف'; end if;
  if not coalesce(public.has_role(p_company, case when p_kind = 'sens' then array['owner','admin'] else array['owner','admin','hr'] end), false) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_user = (select auth.uid()) then raise exception 'لا يمكنك تعديل صلاحياتك بنفسك'; end if;
  if not exists(select 1 from public.members where company_id = p_company and user_id = p_user) then raise exception 'المستخدم غير موجود في المنشأة'; end if;
  insert into public.member_grants(company_id, user_id, kind, on_) values (p_company, p_user, p_kind, coalesce(p_on, false))
  on conflict (company_id, user_id, kind) do update set on_ = excluded.on_, by_user = auth.uid(), at = now();
  perform public.access_add(p_company, auth.uid(), public.signer_name(p_company), 'security', null, 'grant:' || p_kind || ':' || p_user,
    case p_kind when 'export' then 'إذن التصدير' else 'إذن البيانات الحساسة' end || ': ' || case when p_on then 'منح' else 'سحب' end);
end $$;
-- the people and their grants (owner / admin / HR)
create or replace function public.member_grants_list(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then '[]'::jsonb else
    coalesce((select jsonb_agg(jsonb_build_object('user_id', m.user_id, 'name', coalesce(e.full_name, u.email), 'role', m.role,
        'export', exists(select 1 from public.member_grants g where g.company_id = m.company_id and g.user_id = m.user_id and g.kind = 'export' and g.on_),
        'sens', exists(select 1 from public.member_grants g where g.company_id = m.company_id and g.user_id = m.user_id and g.kind = 'sens' and g.on_))
      order by coalesce(e.full_name, u.email))
      from public.members m left join public.employees e on e.id = m.employee_id left join auth.users u on u.id = m.user_id
     where m.company_id = p_company and m.role <> 'owner' and (m.role <> 'employee' or cardinality(coalesce(m.extra_roles, '{}')) > 0)), '[]') end
$$;
revoke all on function public.my_privacy(uuid), public.privacy_set(uuid, boolean, boolean), public.member_grant_set(uuid, uuid, text, boolean), public.member_grants_list(uuid) from public, anon;
grant execute on function public.my_privacy(uuid), public.privacy_set(uuid, boolean, boolean), public.member_grant_set(uuid, uuid, text, boolean), public.member_grants_list(uuid) to authenticated;

-- access_note: «reveal» (a masked field shown) joins the kinds; an export by someone without the right is refused here too
create or replace function public.access_note(p_company uuid, p_kind text, p_emp uuid, p_ref text, p_label text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_kind not in ('employee','payroll','payslip','bank_file','report','file','export','reveal') then raise exception 'نوع غير معروف'; end if;
  if p_kind = 'export' and not coalesce((public.my_privacy(p_company)->>'export_ok')::boolean, false) then raise exception 'التصدير غير مسموح لك في هذه المنشأة' using errcode = '42501'; end if;
  if p_kind = 'reveal' and not coalesce((public.my_privacy(p_company)->>'sens_ok')::boolean, false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_emp is not null and p_emp = public.my_employee(p_company) then return; end if;
  if (select count(*) from public.access_log where user_id = auth.uid() and at > now() - interval '1 hour') >= 300 then return; end if;
  perform public.access_add(p_company, auth.uid(), public.signer_name(p_company), case when p_kind = 'reveal' then 'employee' else p_kind end, p_emp,
    case when p_kind = 'reveal' then 'reveal:' || coalesce(p_ref, '') else p_ref end, case when p_kind = 'reveal' then left('إظهار بيانات حساسة: ' || coalesce(p_label, ''), 150) else p_label end);
end $$;

/* ================= 4. the company's sessions ================= */
create or replace function public.company_sessions(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when not coalesce(public.has_role(p_company, array['owner','admin']), false) then '[]'::jsonb else
    coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'user_id', s.user_id, 'name', coalesce(e.full_name, u.email), 'role', m.role,
        'created_at', s.created_at, 'last', coalesce(s.refreshed_at::timestamptz, s.updated_at, s.created_at), 'ua', left(coalesce(s.user_agent, ''), 300), 'ip', host(s.ip),
        'mine', s.user_id = (select auth.uid()), 'current', s.id::text = coalesce(auth.jwt()->>'session_id', ''))
      order by coalesce(s.refreshed_at::timestamptz, s.updated_at, s.created_at) desc)
      from auth.sessions s join public.members m on m.user_id = s.user_id and m.company_id = p_company
      left join public.employees e on e.id = m.employee_id left join auth.users u on u.id = s.user_id
     where m.role <> 'owner' or coalesce(public.has_role(p_company, array['owner']), false)), '[]') end
$$;
-- end one session (p_session) or every session of a person; the owner's sessions only by the owner, never one's own here
create or replace function public.company_session_end(p_company uuid, p_user uuid, p_session uuid) returns int
language plpgsql volatile security definer set search_path = public as $$
declare n int; m public.members; who text;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if p_user is null or p_user = (select auth.uid()) then raise exception 'أنهِ جلساتك من «أجهزتي وجلساتي»'; end if;
  select * into m from public.members where company_id = p_company and user_id = p_user;
  if not found then raise exception 'المستخدم غير موجود في المنشأة'; end if;
  if m.role = 'owner' and not coalesce(public.has_role(p_company, array['owner']), false) then raise exception 'جلسات المالك ينهيها المالك' using errcode = '42501'; end if;
  delete from auth.sessions where user_id = p_user and (p_session is null or id = p_session);
  get diagnostics n = row_count;
  select coalesce(e.full_name, '') into who from public.employees e where e.id = m.employee_id;
  perform public.access_add(p_company, auth.uid(), public.signer_name(p_company), 'security', null, 'session_end:' || p_user || ':' || coalesce(p_session::text, 'all'),
    left('إنهاء ' || case when p_session is null then 'كل جلسات' else 'جلسة' end || ' ' || coalesce(nullif(who, ''), 'مستخدم') || ' (' || n || ')', 150));
  return n;
end $$;
revoke all on function public.company_sessions(uuid), public.company_session_end(uuid, uuid, uuid) from public, anon;
grant execute on function public.company_sessions(uuid), public.company_session_end(uuid, uuid, uuid) to authenticated;

/* ================= 5. IP ranges ================= */
-- the caller's IP from the request headers (null outside a web request)
create or replace function public.req_ip() returns text
language plpgsql stable set search_path = public as $$
declare h json; v text;
begin
  begin h := nullif(current_setting('request.headers', true), '')::json; exception when others then h := null; end;
  if h is null then return null; end if;
  -- Cloudflare's own header first (Cloudflare overwrites it); the forwarded chain only when it is missing (tests, other proxies)
  v := nullif(btrim(coalesce(nullif(h->>'cf-connecting-ip', ''), nullif(h->>'x-real-ip', ''), split_part(coalesce(h->>'x-forwarded-for', ''), ',', 1))), '');
  begin return host(v::inet); exception when others then return null; end;
end $$;
revoke all on function public.req_ip() from public, anon, authenticated;
-- pure rule (tested): an empty list allows every address; an unknown address is allowed (no web request = Waad's own jobs)
create or replace function public.ip_in(p_ips text[], p_ip text) returns boolean
language plpgsql immutable set search_path = public as $$
declare x text;
begin
  if p_ips is null or cardinality(p_ips) = 0 or p_ip is null then return true; end if;
  foreach x in array p_ips loop
    begin if p_ip::inet <<= x::cidr then return true; end if; exception when others then null; end;
  end loop;
  return false;
end $$;
revoke all on function public.ip_in(text[], text) from public, anon;
grant execute on function public.ip_in(text[], text) to authenticated;
-- normalise and check a list typed by a person: «10.0.0.0/8, 212.1.2.3» → cidr texts
create or replace function public.ip_list_clean(p_ips text[]) returns text[]
language plpgsql immutable set search_path = public as $$
declare out_ text[] := '{}'; x text; c cidr;
begin
  foreach x in array coalesce(p_ips, '{}') loop
    x := btrim(coalesce(x, '')); if x = '' then continue; end if;
    begin c := x::cidr; exception when others then raise exception 'عنوان أو نطاق غير صحيح: %', x; end;
    if masklen(c) < (case when family(c) = 4 then 8 else 32 end) then raise exception 'النطاق % واسع جدا', x; end if;
    if not (c::text = any(out_)) then out_ := out_ || c::text; end if;
  end loop;
  if cardinality(out_) > 20 then raise exception '20 عنوانا أو نطاقا على الأكثر'; end if;
  return out_;
end $$;
revoke all on function public.ip_list_clean(text[]) from public, anon;
grant execute on function public.ip_list_clean(text[]) to authenticated;

alter table public.companies add column if not exists allowed_ips text[] not null default '{}';
alter table public.api_keys add column if not exists allowed_ips text[] not null default '{}';

-- a management account signing in from outside its company's ranges loses its rights there (like the e-mail domains, 0303)
-- aal_ok() runs inside every role check, so this is answered once per statement: the answer is kept in a transaction setting keyed by
-- the person, the address and the statement's start (a new statement, person or address asks again). No address (Waad's own jobs,
-- tests, a local server) never blocks, so a missing header cannot lock anyone out.
create or replace function public.ip_block_me() returns boolean
language plpgsql stable security definer set search_path = public as $$
declare u uuid := auth.uid(); ip text; k text; c text; r boolean;
begin
  if u is null then return false; end if;
  ip := public.req_ip();
  if ip is null then return false; end if;
  k := u::text || '|' || ip || '|' || statement_timestamp()::text || '=';
  c := current_setting('waad.ipblk', true);
  if c is not null and left(c, length(k)) = k then return substr(c, length(k) + 1) = 't'; end if;
  r := exists(select 1 from public.members m join public.companies c2 on c2.id = m.company_id
               where m.user_id = u and cardinality(c2.allowed_ips) > 0 and m.role <> 'owner'
                 and (m.role <> 'employee' or cardinality(coalesce(m.extra_roles, '{}')) > 0)
                 and not public.ip_in(c2.allowed_ips, ip));
  perform set_config('waad.ipblk', k || case when r then 't' else 'f' end, true);
  return r;
end $$;
revoke all on function public.ip_block_me() from public, anon, authenticated;
create or replace function public.aal_ok() returns boolean
language sql stable security definer set search_path = public as $$
  select (coalesce(auth.jwt()->>'aal', 'aal1') = 'aal2'
      or (not exists(select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status = 'verified') and not public.mfa_required_me()))
     and not public.domain_block_me() and not public.ip_block_me()
$$;
create or replace function public.ip_state() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('blocked', public.ip_block_me(), 'ip', public.req_ip())
$$;
revoke all on function public.ip_state() from public, anon;
grant execute on function public.ip_state() to authenticated;
create or replace function public.allowed_ips_set(p_company uuid, p_ips text[]) returns text[]
language plpgsql security definer set search_path = public as $$
declare ds text[];
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  ds := public.ip_list_clean(p_ips);
  if cardinality(ds) > 0 and not coalesce(public.has_role(p_company, array['owner']), false) and not public.ip_in(ds, public.req_ip()) then
    raise exception 'عنوانك الحالي (%) ليس في القائمة، فستفقد صلاحياتك: أضفه أولا', coalesce(public.req_ip(), '?'); end if;
  update public.companies set allowed_ips = ds where id = p_company;
  perform public.access_add(p_company, auth.uid(), public.signer_name(p_company), 'security', null, 'allowed_ips', left('عناوين الدخول المسموحة: ' || coalesce(nullif(array_to_string(ds, '، '), ''), 'الكل'), 150));
  return ds;
end $$;
create or replace function public.api_key_ips_set(p_key uuid, p_ips text[]) returns text[]
language plpgsql security definer set search_path = public as $$
declare k public.api_keys; ds text[];
begin
  select * into k from public.api_keys where id = p_key;
  if not found or not coalesce(public.has_role(k.company_id, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  ds := public.ip_list_clean(p_ips);
  update public.api_keys set allowed_ips = ds where id = p_key;
  perform public.access_add(k.company_id, auth.uid(), public.signer_name(k.company_id), 'security', null, 'api_ips:' || p_key, left('عناوين مفتاح «' || k.name || '»: ' || coalesce(nullif(array_to_string(ds, '، '), ''), 'الكل'), 150));
  return ds;
end $$;
revoke all on function public.allowed_ips_set(uuid, text[]), public.api_key_ips_set(uuid, text[]) from public, anon;
grant execute on function public.allowed_ips_set(uuid, text[]), public.api_key_ips_set(uuid, text[]) to authenticated;
grant select (allowed_ips) on public.api_keys to authenticated;

-- the key's ranges are checked before any read or write
create or replace function public.api_ip_check(p_key text) returns void
language plpgsql stable security definer set search_path = public as $$
declare ips text[];
begin
  select allowed_ips into ips from public.api_keys where key_hash = encode(sha256(convert_to(coalesce(p_key, ''), 'UTF8')), 'hex');
  if found and not public.ip_in(ips, public.req_ip()) then raise exception 'المفتاح غير مسموح من هذا العنوان' using errcode = '42501'; end if;
end $$;
revoke all on function public.api_ip_check(text) from public, anon, authenticated;
create or replace function public.api_get(p_key text, p_resource text, p_since timestamptz default null, p_limit int default 100, p_offset int default 0) returns jsonb
language plpgsql security definer set search_path = public as $$
declare res jsonb; k public.api_keys;
begin
  perform public.api_ip_check(p_key);
  res := public.api_get_core(p_key, p_resource, p_since, p_limit, p_offset);
  select * into k from public.api_keys where key_hash = encode(sha256(convert_to(coalesce(p_key, ''), 'UTF8')), 'hex');
  perform public.access_add(k.company_id, k.created_by, 'API: ' || k.name, 'api', null, 'api:' || k.id || ':' || p_resource, p_resource);
  return res;
end $$;
do $$ begin
  if not exists(select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'api_post_core') then
    alter function public.api_post(text, text, jsonb) rename to api_post_core;
  end if;
end $$;
revoke all on function public.api_post_core(text, text, jsonb) from public, anon, authenticated;
create or replace function public.api_post(p_key text, p_action text, p_body jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform public.api_ip_check(p_key);
  return public.api_post_core(p_key, p_action, p_body);
end $$;
revoke all on function public.api_post(text, text, jsonb) from public, anon;
grant execute on function public.api_post(text, text, jsonb) to anon, authenticated;

/* ================= 6. sign-in log ================= */
create table if not exists public.login_events (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  ok boolean not null,
  method text check (method is null or method in ('password','google','microsoft','staff','link','app')),
  ip text check (ip is null or length(ip) <= 64),
  ua text check (ua is null or length(ua) <= 300),
  at timestamptz not null default now()
);
create index if not exists login_events_user on public.login_events(user_id, at desc);
create index if not exists login_events_ip on public.login_events(ip, at desc) where not ok;
alter table public.login_events enable row level security;   -- no policies: read through company_logins / my_logins
revoke all on public.login_events from public, anon, authenticated;

create or replace function public.req_ua() returns text
language plpgsql stable set search_path = public as $$
declare h json;
begin
  begin h := nullif(current_setting('request.headers', true), '')::json; exception when others then return null; end;
  return left(nullif(h->>'user-agent', ''), 300);
end $$;
revoke all on function public.req_ua() from public, anon, authenticated;
-- after a sign-in the app records it (once per minute at most)
create or replace function public.login_note(p_method text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if (select auth.uid()) is null then return; end if;
  if exists(select 1 from public.login_events where user_id = (select auth.uid()) and ok and at > now() - interval '1 minute') then return; end if;
  insert into public.login_events(user_id, ok, method, ip, ua) values ((select auth.uid()), true,
    case when p_method in ('password','google','microsoft','staff','link','app') then p_method else 'app' end, public.req_ip(), public.req_ua());
end $$;
-- a failed sign-in, told by the sign-in page: kept only for an account that exists and belongs to a company; nothing is answered
create or replace function public.login_fail_note(p_email text) returns void
language plpgsql security definer set search_path = public as $$
declare uid uuid; v_ip text := public.req_ip();
begin
  if p_email is null or length(p_email) > 200 then return; end if;
  if v_ip is not null and (select count(*) from public.login_events where ip = v_ip and not ok and at > now() - interval '1 hour') >= 30 then return; end if;
  select u.id into uid from auth.users u where lower(u.email) = lower(btrim(p_email));
  if uid is null or not exists(select 1 from public.members m where m.user_id = uid) then return; end if;
  if (select count(*) from public.login_events where user_id = uid and not ok and at > now() - interval '1 hour') >= 20 then return; end if;
  insert into public.login_events(user_id, ok, method, ip, ua) values (uid, false, case when lower(p_email) like '%@staff.waad.app' then 'staff' else 'password' end, v_ip, public.req_ua());
end $$;
revoke all on function public.login_note(text), public.login_fail_note(text) from public, anon;
grant execute on function public.login_note(text) to authenticated;
grant execute on function public.login_fail_note(text) to anon, authenticated;
-- the company's people: sign-ins and failed attempts in a period (owner / admins)
create or replace function public.company_logins(p_company uuid, p_from date, p_to date, p_failed boolean default false) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare f date := coalesce(p_from, public.riyadh_today() - 30); t date := coalesce(p_to, public.riyadh_today());
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if t < f or t - f > 366 then raise exception 'الفترة سنة على الأكثر'; end if;
  return coalesce((select jsonb_agg(x order by x.at desc) from (
    select l.at, l.ok, l.method, l.ip, l.ua, l.user_id, coalesce(e.full_name, u.email) as name, m.role
      from public.login_events l join public.members m on m.user_id = l.user_id and m.company_id = p_company
      left join public.employees e on e.id = m.employee_id left join auth.users u on u.id = l.user_id
     where (l.at at time zone 'Asia/Riyadh')::date between f and t and (not coalesce(p_failed, false) or not l.ok)
       and (m.role <> 'owner' or coalesce(public.has_role(p_company, array['owner']), false))
     order by l.at desc limit 5000) x), '[]');
end $$;
create or replace function public.my_logins() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce((select jsonb_agg(x order by x.at desc) from (select at, ok, method, ip, ua from public.login_events where user_id = (select auth.uid()) order by at desc limit 50) x), '[]')
$$;
-- kept 400 days (the notify job's purge)
create or replace function public.login_events_purge() returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  delete from public.login_events where at < now() - interval '400 days';
  get diagnostics n = row_count; return n;
end $$;
revoke all on function public.company_logins(uuid, date, date, boolean), public.my_logins(), public.login_events_purge() from public, anon;
grant execute on function public.company_logins(uuid, date, date, boolean), public.my_logins() to authenticated;
revoke all on function public.login_events_purge() from authenticated;

/* ================= 7. security feed (SIEM) ================= */
alter table public.api_keys drop constraint if exists api_keys_scopes_check;
alter table public.api_keys add constraint api_keys_scopes_check check (scopes <@ array['hr','sales','purch','stock','finance','audit'] and cardinality(scopes) > 0);
create or replace function public.api_key_create(p_company uuid, p_name text, p_scopes text[], p_days int default 365) returns jsonb
language plpgsql security definer set search_path = public as $$
declare k text := 'waad_' || replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', ''); id_ uuid;
begin
  if not (public.aal_ok() and coalesce(public.has_role(p_company, array['owner','admin']), false)) then raise exception 'مفاتيح الربط لمالك المنشأة أو مديرها' using errcode = '42501'; end if;
  if p_scopes is null or cardinality(p_scopes) = 0 or not (p_scopes <@ array['hr','sales','purch','stock','finance','audit']) then raise exception 'اختر صلاحية واحدة على الأقل'; end if;
  if p_days is not null and (p_days < 1 or p_days > 730) then raise exception 'مدة المفتاح بين يوم وسنتين'; end if;
  if (select count(*) from public.api_keys where company_id = p_company and revoked_at is null and (expires_at is null or expires_at > now())) >= 10 then
    raise exception 'الحد الأعلى 10 مفاتيح فعّالة'; end if;
  insert into public.api_keys(company_id, name, prefix, key_hash, scopes, expires_at)
  values (p_company, btrim(p_name), left(k, 12), encode(sha256(convert_to(k, 'UTF8')), 'hex'), (select array_agg(distinct s order by s) from unnest(p_scopes) s),
          case when p_days is null then null else now() + make_interval(days => p_days) end)
  returning id into id_;
  return jsonb_build_object('id', id_, 'key', k);
end $$;

-- one shape for every security record: changes (audit_log), reads and exports (access_log), sign-ins (login_events)
create or replace function public.sec_events(p_company uuid, p_since timestamptz, p_until timestamptz, p_limit int) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(x order by x.ts, x.src, x.rid), '[]') from (
    select * from (
      select a.at ts, 'change' src, a.id::text rid, a.actor::text actor, null::text actor_name, a.action, a.entity, a.entity_id, a.ip, a.via detail
        from public.audit_log a where a.company_id = p_company and a.at > p_since and a.at <= p_until
      union all
      select l.at, 'access', l.id::text, l.user_id::text, l.actor_name, l.kind, l.ref, l.employee_id::text, l.ip, l.label
        from public.access_log l where l.company_id = p_company and l.at > p_since and l.at <= p_until
      union all
      select e.at, 'signin', e.id::text, e.user_id::text, null, case when e.ok then 'login' else 'login_failed' end, e.method, null, e.ip, e.ua
        from public.login_events e where e.user_id in (select m.user_id from public.members m where m.company_id = p_company) and e.at > p_since and e.at <= p_until
    ) u order by ts limit least(greatest(coalesce(p_limit, 500), 1), 1000)) x
$$;
revoke all on function public.sec_events(uuid, timestamptz, timestamptz, int) from public, anon, authenticated;
-- pulled by the company's SIEM with an API key holding scope «audit» (POST /rest/v1/rpc/api_audit); 1,000 calls an hour per key
create or replace function public.api_audit(p_key text, p_since timestamptz default null, p_limit int default 500) returns jsonb
language plpgsql security definer set search_path = public as $$
declare k public.api_keys; n int; res jsonb;
begin
  select * into k from public.api_keys where key_hash = encode(sha256(convert_to(coalesce(p_key, ''), 'UTF8')), 'hex');
  if not found or k.revoked_at is not null or (k.expires_at is not null and k.expires_at <= now()) then raise exception 'مفتاح الربط غير صالح' using errcode = '28000'; end if;
  if not ('audit' = any(k.scopes)) then raise exception 'المفتاح لا يملك صلاحية «audit»' using errcode = '42501'; end if;
  if not public.ip_in(k.allowed_ips, public.req_ip()) then raise exception 'المفتاح غير مسموح من هذا العنوان' using errcode = '42501'; end if;
  if not exists(select 1 from public.company_subscriptions s where s.company_id = k.company_id and s.status in ('active','trial')) then raise exception 'الاشتراك غير مفعّل' using errcode = '42501'; end if;
  insert into public.api_usage(key_id, hour, n) values (k.id, date_trunc('hour', now()), 1)
  on conflict (key_id, hour) do update set n = api_usage.n + 1 returning api_usage.n into n;
  if n > 1000 then raise exception 'تجاوزت 1000 طلب في الساعة' using errcode = '53400'; end if;
  update public.api_keys set last_used_at = now(), uses = uses + 1 where id = k.id;
  res := public.sec_events(k.company_id, coalesce(p_since, now() - interval '1 day'), now(), p_limit);
  perform public.access_add(k.company_id, k.created_by, 'API: ' || k.name, 'api', null, 'api:' || k.id || ':audit', 'audit');
  return jsonb_build_object('company', k.company_id, 'until', now(), 'events', res);
end $$;
revoke all on function public.api_audit(text, timestamptz, int) from public, anon;
grant execute on function public.api_audit(text, timestamptz, int) to anon, authenticated;
-- the same records as a file for the owner / admins (the app writes JSON lines, CEF or CSV)
create or replace function public.audit_feed(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if p_to < p_from or p_to - p_from > 92 then raise exception 'الفترة 92 يوما على الأكثر في الملف الواحد'; end if;
  return public.sec_events(p_company, (p_from::timestamp at time zone 'Asia/Riyadh') - interval '1 microsecond', ((p_to + 1)::timestamp at time zone 'Asia/Riyadh'), 1000);
end $$;
revoke all on function public.audit_feed(uuid, date, date) from public, anon;
grant execute on function public.audit_feed(uuid, date, date) to authenticated;

/* ================= 8. who approved what and when ================= */
-- a person's name in a company (internal)
create or replace function public.user_label(p_company uuid, p_user uuid) returns text
language sql stable security definer set search_path = public as $$
  select coalesce((select e.full_name from public.members m join public.employees e on e.id = m.employee_id where m.company_id = p_company and m.user_id = p_user),
                  (select u.email from auth.users u where u.id = p_user), '')
$$;
revoke all on function public.user_label(uuid, uuid) from public, anon, authenticated;
create or replace function public.approvals_report(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare f timestamptz; t timestamptz;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if p_to < p_from or p_to - p_from > 366 then raise exception 'الفترة سنة على الأكثر'; end if;
  f := p_from::timestamp at time zone 'Asia/Riyadh'; t := (p_to + 1)::timestamp at time zone 'Asia/Riyadh';
  return coalesce((select jsonb_agg(jsonb_build_object('at', x.at, 'area', x.area, 'doc', x.doc, 'decision', x.decision, 'actor', x.actor, 'name', coalesce(x.nm, public.user_label(p_company, x.actor)), 'note', x.note) order by x.at)
    from (select * from (
      select a.at, 'requests' area, coalesce(public.request_kind_ar(r.kind), r.kind) || ' — ' || coalesce((select e.full_name from public.employees e where e.id = r.employee_id), '') doc,
             a.action decision, a.actor, null::text nm, a.note
        from public.request_actions a join public.requests r on r.id = a.request_id
       where r.company_id = p_company and a.action in ('approved','rejected','returned') and a.at >= f and a.at < t
      union all
      select a.at, 'appr', coalesce(q.no, '') || ' ' || coalesce(q.title, q.doc_type), case when a.ok then 'approved' else 'rejected' end, a.actor, a.actor_name, a.note
        from public.appr_actions a join public.appr_requests q on q.id = a.request_id where a.company_id = p_company and a.at >= f and a.at < t
      union all
      select s.at, 'solo', s.kind, 'approved', s.actor, s.actor_name, s.note from public.solo_approvals s where s.company_id = p_company and s.at >= f and s.at < t
      union all
      select p.hr_ok_at, 'payroll', p.month || '/' || p.year || ' (HR)', 'approved', p.hr_ok_by, null, null from public.payroll_runs p where p.company_id = p_company and p.hr_ok_at >= f and p.hr_ok_at < t
      union all
      select p.fin_ok_at, 'payroll', p.month || '/' || p.year || ' (المالية)', 'approved', p.fin_ok_by, null, null from public.payroll_runs p where p.company_id = p_company and p.fin_ok_at >= f and p.fin_ok_at < t
      union all
      select p.approved_at, 'payroll', p.month || '/' || p.year, 'approved', p.approved_by, null, null from public.payroll_runs p where p.company_id = p_company and p.approved_at >= f and p.approved_at < t
      union all
      select x.approved_at, 'settlement', coalesce((select e.full_name from public.employees e where e.id = x.employee_id), ''), 'approved', x.approved_by, x.approved_name, null
        from public.final_settlements x where x.company_id = p_company and x.approved_at >= f and x.approved_at < t
      union all
      select x.decided_at, 'petty', x.no, x.status, x.decided_by, null, x.reason from public.petty_claims x where x.company_id = p_company and x.decided_at >= f and x.decided_at < t and x.decided_by is not null
      union all
      select x.decided_at, 'payment_batch', x.no, x.status, x.decided_by, null, x.reject_note from public.payment_batches x where x.company_id = p_company and x.decided_at >= f and x.decided_at < t and x.decided_by is not null
      union all
      select x.decided_at, 'card', coalesce(x.merchant, '') || ' ' || x.amount, x.status, x.decided_by, null, x.note from public.corp_card_txns x where x.company_id = p_company and x.decided_at >= f and x.decided_at < t and x.decided_by is not null
      union all
      select x.decided_at, 'iban', coalesce((select p.name from public.parties p where p.id = x.party_id), ''), x.status, x.decided_by, null, x.decide_note from public.party_iban_changes x where x.company_id = p_company and x.decided_at >= f and x.decided_at < t and x.decided_by is not null
      union all
      select x.approved_at, 'salary_review', x.title, 'approved', x.approved_by, null, null from public.salary_reviews x where x.company_id = p_company and x.approved_at >= f and x.approved_at < t
      union all
      select x.approved_at, 'journal', coalesce(x.memo, ''), 'approved', x.approved_by, null, x.note from public.journal_drafts x where x.company_id = p_company and x.approved_at >= f and x.approved_at < t and x.approved_by is not null
      union all
      select x.approved_at, 'commission', x.month || '/' || x.year || ' — ' || coalesce((select e.full_name from public.employees e where e.id = x.employee_id), ''), 'approved', x.approved_by, null, null
        from public.commissions x where x.company_id = p_company and x.approved_at >= f and x.approved_at < t and x.approved_by is not null
      union all
      select x.decided_at, 'transfer', x.no, x.status, x.decided_by, x.decided_by_name, x.decide_note from public.transfer_requests x where x.company_id = p_company and x.decided_at >= f and x.decided_at < t and x.decided_by is not null
      union all
      select x.decided_at, 'supply', x.no, x.status, x.decided_by, null, x.reason from public.supply_reqs x where x.company_id = p_company and x.decided_at >= f and x.decided_at < t and x.decided_by is not null
      union all
      select x.decided_at, 'budget', 'v' || x.version, x.status, x.decided_by, null, x.decide_note from public.budget_subs x where x.company_id = p_company and x.decided_at >= f and x.decided_at < t and x.decided_by is not null
    ) u order by at limit 10000) x), '[]');
end $$;
revoke all on function public.approvals_report(uuid, date, date) from public, anon;
grant execute on function public.approvals_report(uuid, date, date) to authenticated;

/* ================= 9. requests: return for changes, clarification ================= */
alter table public.requests drop constraint if exists requests_status_check;
alter table public.requests add constraint requests_status_check check (status in ('pending','approved','rejected','cancelled','returned'));
alter table public.request_actions drop constraint if exists request_actions_action_check;
alter table public.request_actions add constraint request_actions_action_check check (action in ('submitted','approved','rejected','cancelled','attached','verified','note','returned','clarify','answered','resubmitted'));
alter table public.requests add column if not exists clarify_open boolean not null default false;

-- the person a request belongs to (internal)
create or replace function public.req_owner_ok(r public.requests) returns boolean
language sql stable security definer set search_path = public as $$
  select case when r.kind = 'move' then r.created_by = (select auth.uid()) else r.employee_id is not distinct from public.my_employee(r.company_id) and r.employee_id is not null end
$$;
revoke all on function public.req_owner_ok(public.requests) from public, anon, authenticated;

create or replace function public.request_return(p_id uuid, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.requests; cur text;
begin
  select * into r from public.requests where id = p_id for update;
  if not found then raise exception 'الطلب غير موجود'; end if;
  if r.status <> 'pending' then raise exception 'الطلب ليس بانتظار قرار'; end if;
  cur := r.route[r.step + 1];
  if not coalesce(public.can_act(r, cur), false) then raise exception 'غير مصرح لك باعتماد هذه المرحلة' using errcode = '42501'; end if;
  if public.req_owner_ok(r) then raise exception 'لا تعيد طلبك لنفسك'; end if;
  if coalesce(length(btrim(p_note)), 0) < 3 then raise exception 'اكتب ما المطلوب تعديله'; end if;
  update public.requests set status = 'returned', step_at = now(), clarify_open = false where id = p_id;
  insert into public.request_actions(request_id, actor, actor_step, action, note) values (p_id, auth.uid(), cur, 'returned', left(btrim(p_note), 1000));
end $$;
create or replace function public.request_clarify(p_id uuid, p_question text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.requests; cur text;
begin
  select * into r from public.requests where id = p_id for update;
  if not found then raise exception 'الطلب غير موجود'; end if;
  if r.status <> 'pending' then raise exception 'الطلب ليس بانتظار قرار'; end if;
  cur := r.route[r.step + 1];
  if not coalesce(public.can_act(r, cur), false) then raise exception 'غير مصرح لك باعتماد هذه المرحلة' using errcode = '42501'; end if;
  if coalesce(length(btrim(p_question)), 0) < 3 then raise exception 'اكتب سؤالك'; end if;
  update public.requests set clarify_open = true where id = p_id;
  insert into public.request_actions(request_id, actor, actor_step, action, note) values (p_id, auth.uid(), cur, 'clarify', left(btrim(p_question), 1000));
end $$;
create or replace function public.request_answer(p_id uuid, p_text text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.requests;
begin
  select * into r from public.requests where id = p_id for update;
  if not found or not public.req_owner_ok(r) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status not in ('pending','returned') then raise exception 'تم البت في الطلب'; end if;
  if coalesce(length(btrim(p_text)), 0) < 2 then raise exception 'اكتب ردك'; end if;
  update public.requests set clarify_open = false where id = p_id;
  insert into public.request_actions(request_id, actor, actor_step, action, note) values (p_id, auth.uid(), null, 'answered', left(btrim(p_text), 1000));
end $$;
-- the requester sends a returned request again (with a note; files through request_attach); it starts its route again
create or replace function public.request_resubmit(p_id uuid, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.requests; e public.employees; bal numeric; used numeric;
begin
  select * into r from public.requests where id = p_id for update;
  if not found or not public.req_owner_ok(r) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'returned' then raise exception 'الطلب ليس معادا للتعديل'; end if;
  -- the leave may no longer fit: another leave in the same days, or the annual balance used meanwhile
  if r.kind = 'leave' and r.from_date is not null then
    if exists(select 1 from public.requests x where x.employee_id = r.employee_id and x.kind = 'leave' and x.id <> r.id and x.status in ('pending','approved')
               and x.from_date <= coalesce(r.to_date, r.from_date) and coalesce(x.to_date, x.from_date) >= r.from_date) then
      raise exception 'لديك إجازة أخرى في هذه الأيام: ألغِ هذا الطلب وقدّم طلبا جديدا'; end if;
    if r.sub = 'annual' then
      select * into e from public.employees where id = r.employee_id;
      select x.taken, floor(x.accrued - x.taken) into used, bal from public.annual_leave_raw(e, coalesce(r.to_date, r.from_date)) x;
      if coalesce(r.days, 0) > coalesce(bal, 0) then raise exception 'رصيدك المستحق حتى نهاية الإجازة % يوماً', greatest(coalesce(bal, 0), 0); end if;
    end if;
  end if;
  update public.requests set status = 'pending', step = 0, step_at = now(), clarify_open = false,
         note = case when nullif(btrim(coalesce(p_note, '')), '') is null then note else left(btrim(p_note), 1000) end where id = p_id;
  insert into public.request_actions(request_id, actor, action, note) values (p_id, auth.uid(), 'resubmitted', nullif(left(btrim(coalesce(p_note, '')), 1000), ''));
end $$;
create or replace function public.request_withdraw(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r public.requests;
begin
  select * into r from public.requests where id = p_id for update;
  if not found or not public.req_owner_ok(r) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'returned' then raise exception 'الطلب ليس معادا للتعديل'; end if;
  update public.requests set status = 'cancelled', decided_at = now(), clarify_open = false where id = p_id;
  insert into public.request_actions(request_id, actor, action) values (p_id, auth.uid(), 'cancelled');
end $$;
-- my requests that wait for me: returned for changes, or a question to answer
create or replace function public.my_request_asks(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'kind', r.kind, 'status', r.status, 'clarify', r.clarify_open,
      'note', (select a.note from public.request_actions a where a.request_id = r.id and a.action in ('returned','clarify') order by a.at desc limit 1),
      'at', (select max(a.at) from public.request_actions a where a.request_id = r.id and a.action in ('returned','clarify'))) order by r.created_at desc), '[]')
    from public.requests r
   where r.company_id = p_company and (r.status = 'returned' or (r.status = 'pending' and r.clarify_open)) and public.req_owner_ok(r)
$$;
-- phone push: a request returned or asked about (to its owner), an answer (to the step's approvers)
create or replace function public.c21_push_due() returns table(user_id uuid, key text, title text, body text, url text)
language plpgsql security definer set search_path = public, auth as $$
declare u record; since timestamptz;
begin
  for u in select s.user_id, min(s.created_at) as first_at from public.push_subscriptions s group by s.user_id loop
    since := greatest(u.first_at, now() - interval '2 days');
    perform set_config('request.jwt.claim.sub', u.user_id::text, true);
    return query
    with mine as (select m.company_id, m.employee_id from public.members m where m.user_id = u.user_id and public.member_live(m.employee_id, m.role)),
    ev as (
      select 'rr:' || a.id as k, case a.action when 'returned' then 'أُعيد طلبك للتعديل' else 'استيضاح على طلبك' end as t, left(coalesce(a.note, ''), 120) as b, '#/requests' as l
        from public.request_actions a join public.requests r on r.id = a.request_id join mine on mine.employee_id = r.employee_id
       where a.action in ('returned','clarify') and a.at > since
      union all
      select 'ra:' || a.id, 'رد الموظف على الاستيضاح', left(coalesce(a.note, ''), 120), '#/approvals'
        from public.request_actions a join public.requests r on r.id = a.request_id join mine on mine.company_id = r.company_id
       where a.action = 'answered' and a.at > since and r.status = 'pending' and public.can_act(r, r.route[r.step + 1]))
    select u.user_id, ev.k, ev.t, ev.b, ev.l from ev where not exists(select 1 from public.push_sent x where x.user_id = u.user_id and x.key = ev.k);
  end loop;
  perform set_config('request.jwt.claim.sub', '', true);
end $$;
revoke all on function public.req_owner_ok(public.requests), public.c21_push_due() from public, anon, authenticated;
revoke all on function public.request_return(uuid, text), public.request_clarify(uuid, text), public.request_answer(uuid, text), public.request_resubmit(uuid, text), public.request_withdraw(uuid), public.my_request_asks(uuid) from public, anon;
grant execute on function public.request_return(uuid, text), public.request_clarify(uuid, text), public.request_answer(uuid, text), public.request_resubmit(uuid, text), public.request_withdraw(uuid), public.my_request_asks(uuid) to authenticated;

/* ================= 10. notification settings ================= */
create table if not exists public.notif_settings (
  user_id uuid primary key references auth.users(id) on delete cascade,
  muted_app text[] not null default '{}',
  muted_push text[] not null default '{}',
  quiet_from smallint check (quiet_from is null or quiet_from between 0 and 23),
  quiet_to smallint check (quiet_to is null or quiet_to between 0 and 23),
  updated_at timestamptz not null default now()
);
alter table public.notif_settings enable row level security;
drop policy if exists notif_settings_own on public.notif_settings;
create policy notif_settings_own on public.notif_settings for select to authenticated using (user_id = (select auth.uid()));
revoke insert, update, delete on public.notif_settings from anon, authenticated;
alter table public.companies add column if not exists notif_forced text[] not null default '{}';

-- the categories (kept in step with plat_a.js NOTIF_CATS)
create or replace function public.notif_cats() returns text[] language sql immutable set search_path = public as $$
  select array['approvals','myreq','payroll','docs','chat','ann','visitors','reminders','gov','it','finance','other']
$$;
revoke all on function public.notif_cats() from public, anon;
grant execute on function public.notif_cats() to authenticated;
-- pure rule (tested): a phone notice's key → its category
create or replace function public.notif_cat(p_key text) returns text language sql immutable set search_path = public as $$
  select case split_part(coalesce(p_key, ''), ':', 1)
    when 'req' then 'approvals' when 'appr' then 'approvals' when 'itrev' then 'approvals' when 'ra' then 'approvals'
    when 'dec' then 'myreq' when 'rr' then 'myreq'
    when 'pay' then 'payroll' when 'wage' then 'payroll' when 'dues' then 'payroll'
    when 'sig' then 'docs' when 'inst' then 'docs'
    when 'note' then 'chat' when 'chm' then 'chat' when 'fb' then 'chat'
    when 'ann' then 'ann'
    when 'vis' then 'visitors' when 'srv' then 'visitors'
    when 'rem' then 'reminders' when 'pw' then 'reminders' when 'lg' then 'reminders' when 'ts' then 'reminders' when 'tsr' then 'reminders' when 'pr' then 'reminders'
    when 'ginv' then 'gov' when 'gmin' then 'gov' when 'hear' then 'gov' when 'ract' then 'gov'
    else 'other' end
$$;
revoke all on function public.notif_cat(text) from public, anon;
grant execute on function public.notif_cat(text) to authenticated;
-- pure rule (tested): is the hour inside a quiet span (spans may cross midnight)
create or replace function public.quiet_hour(p_from int, p_to int, p_h int) returns boolean language sql immutable set search_path = public as $$
  select p_from is not null and p_to is not null and p_from <> p_to and case when p_from < p_to then p_h >= p_from and p_h < p_to else p_h >= p_from or p_h < p_to end
$$;
revoke all on function public.quiet_hour(int, int, int) from public, anon;
grant execute on function public.quiet_hour(int, int, int) to authenticated;
-- the notify job holds a phone notice the person muted (a category a company keeps on is never muted; quiet hours delay it)
create or replace function public.push_muted(p_user uuid, p_key text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select (public.notif_cat(p_key) = any(s.muted_push)
                           or public.quiet_hour(s.quiet_from, s.quiet_to, extract(hour from now() at time zone 'Asia/Riyadh')::int))
                          and not exists(select 1 from public.members m join public.companies c on c.id = m.company_id
                                          where m.user_id = p_user and public.notif_cat(p_key) = any(c.notif_forced))
                     from public.notif_settings s where s.user_id = p_user), false)
$$;
revoke all on function public.push_muted(uuid, text) from public, anon, authenticated;
create or replace function public.notif_prefs_me(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when not coalesce(public.is_member(p_company), false) then null else jsonb_build_object('muted_app', coalesce(s.muted_app, '{}'), 'muted_push', coalesce(s.muted_push, '{}'), 'quiet_from', s.quiet_from, 'quiet_to', s.quiet_to,
    'forced', coalesce((select array_agg(distinct x) from public.members m join public.companies c on c.id = m.company_id, unnest(c.notif_forced) x where m.user_id = (select auth.uid())), '{}'),
    'company_forced', coalesce((select c.notif_forced from public.companies c where c.id = p_company), '{}')) end
  from (select 1) one left join public.notif_settings s on s.user_id = (select auth.uid())
$$;
create or replace function public.notif_prefs_set(p_muted_app text[], p_muted_push text[], p_quiet_from int, p_quiet_to int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if (select auth.uid()) is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not (coalesce(p_muted_app, '{}') <@ public.notif_cats() and coalesce(p_muted_push, '{}') <@ public.notif_cats()) then raise exception 'فئة غير معروفة'; end if;
  if (p_quiet_from is null) <> (p_quiet_to is null) or coalesce(p_quiet_from, 0) not between 0 and 23 or coalesce(p_quiet_to, 0) not between 0 and 23 then raise exception 'ساعات الهدوء غير صحيحة'; end if;
  insert into public.notif_settings(user_id, muted_app, muted_push, quiet_from, quiet_to)
  values ((select auth.uid()), coalesce(p_muted_app, '{}'), coalesce(p_muted_push, '{}'), p_quiet_from, p_quiet_to)
  on conflict (user_id) do update set muted_app = excluded.muted_app, muted_push = excluded.muted_push, quiet_from = excluded.quiet_from, quiet_to = excluded.quiet_to, updated_at = now();
end $$;
create or replace function public.notif_forced_set(p_company uuid, p_cats text[]) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if not (coalesce(p_cats, '{}') <@ public.notif_cats()) then raise exception 'فئة غير معروفة'; end if;
  update public.companies set notif_forced = array(select distinct x from unnest(coalesce(p_cats, '{}')) x order by 1) where id = p_company;
end $$;
revoke all on function public.notif_prefs_me(uuid), public.notif_prefs_set(text[], text[], int, int), public.notif_forced_set(uuid, text[]) from public, anon;
grant execute on function public.notif_prefs_me(uuid), public.notif_prefs_set(text[], text[], int, int), public.notif_forced_set(uuid, text[]) to authenticated;

/* ================= 11. company outgoing mailbox ================= */
-- Like the recruitment mailbox (0178): the company's own address and an app password; the password sits in a table with no grants
-- and no policies (only the notify job reads it). Waad then sends the company's link e-mails to outside parties (contracts to sign,
-- board portal, supplier portal) from that address; with none set, or after a failed test, they leave from Waad as before.
create table if not exists public.company_mail_out (
  company_id uuid primary key references public.companies(id) on delete cascade,
  email text not null check (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' and length(email) <= 200),
  from_name text check (from_name is null or length(from_name) <= 120),
  host text not null check (host ~ '^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$' and length(host) <= 120),
  port int not null default 465 check (port in (465, 587)),
  username text not null check (length(username) between 3 and 200),
  enabled boolean not null default true,
  status text not null default 'test' check (status in ('test','ok','auth','connect','error')),
  test_to text check (test_to is null or length(test_to) <= 200),
  checked_at timestamptz, sent int not null default 0,
  updated_by uuid default auth.uid(), updated_at timestamptz not null default now()
);
alter table public.company_mail_out enable row level security;
drop policy if exists company_mail_out_read on public.company_mail_out;
create policy company_mail_out_read on public.company_mail_out for select to authenticated using (company_id in (select public.role_cos(array['owner','admin'])));
revoke insert, update, delete on public.company_mail_out from anon, authenticated;
create table if not exists public.company_mail_out_secrets (
  company_id uuid primary key references public.companies(id) on delete cascade,
  secret text not null check (length(secret) between 4 and 200)
);
alter table public.company_mail_out_secrets enable row level security;
revoke all on public.company_mail_out_secrets from public, anon, authenticated;

create or replace function public.company_mail_out_set(p_company uuid, p_email text, p_name text, p_host text, p_port int, p_user text, p_password text) returns void
language plpgsql security definer set search_path = public as $$
declare me text;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if lower(split_part(coalesce(p_email, ''), '@', 2)) in ('gmail.com','hotmail.com','outlook.com','yahoo.com','icloud.com','live.com') then raise exception 'استخدم بريد نطاق منشأتك، لا بريدا عاما'; end if;
  if p_password is null and not exists(select 1 from public.company_mail_out_secrets where company_id = p_company) then raise exception 'اكتب كلمة مرور التطبيق'; end if;
  select u.email into me from auth.users u where u.id = (select auth.uid());
  insert into public.company_mail_out(company_id, email, from_name, host, port, username, enabled, status, test_to, checked_at)
  values (p_company, lower(btrim(p_email)), nullif(btrim(coalesce(p_name, '')), ''), lower(btrim(p_host)), coalesce(p_port, 465), btrim(p_user), true, 'test', me, null)
  on conflict (company_id) do update set email = excluded.email, from_name = excluded.from_name, host = excluded.host, port = excluded.port, username = excluded.username,
     enabled = true, status = 'test', test_to = excluded.test_to, checked_at = null, updated_by = auth.uid(), updated_at = now();
  if p_password is not null then
    insert into public.company_mail_out_secrets(company_id, secret) values (p_company, regexp_replace(p_password, '\s', '', 'g'))
    on conflict (company_id) do update set secret = excluded.secret;
  end if;
  perform public.access_add(p_company, auth.uid(), public.signer_name(p_company), 'security', null, 'mail_out', left('بريد المنشأة الصادر: ' || lower(btrim(p_email)), 150));
end $$;
create or replace function public.company_mail_out_off(p_company uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  update public.company_mail_out set enabled = false, updated_by = auth.uid(), updated_at = now() where company_id = p_company;
  delete from public.company_mail_out_secrets where company_id = p_company;   -- the password is not kept after switching off
  perform public.access_add(p_company, auth.uid(), public.signer_name(p_company), 'security', null, 'mail_out', 'إيقاف بريد المنشأة الصادر');
end $$;
revoke all on function public.company_mail_out_set(uuid, text, text, text, int, text, text), public.company_mail_out_off(uuid) from public, anon;
grant execute on function public.company_mail_out_set(uuid, text, text, text, int, text, text), public.company_mail_out_off(uuid) to authenticated;
-- the notify job: the sender for one outbox message (null = Waad's own), the boxes to test, and the result
-- the company's tested mailbox (null = none): the notify job only, never a signed-in user
create or replace function public.company_mail_sender(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('company_id', b.company_id, 'host', b.host, 'port', b.port, 'user', b.username, 'password', s.secret, 'from', b.email, 'name', coalesce(b.from_name, c.name))
    from public.company_mail_out b join public.company_mail_out_secrets s on s.company_id = b.company_id join public.companies c on c.id = b.company_id
   where b.company_id = p_company and b.enabled and b.status = 'ok'
$$;
create or replace function public.mail_outbox_sender(p_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select public.company_mail_sender(o.company_id) from public.mail_outbox o
   where o.id = p_id and o.kind in ('csign','board','lawfirm','supiban','supapp','supportal')   -- the company's own messages to outside parties; Waad's own stay Waad's
$$;
create or replace function public.company_mail_tests_due() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('company_id', b.company_id, 'host', b.host, 'port', b.port, 'user', b.username, 'password', s.secret, 'from', b.email,
      'name', coalesce(b.from_name, c.name), 'to', b.test_to)), '[]')
    from public.company_mail_out b join public.company_mail_out_secrets s on s.company_id = b.company_id join public.companies c on c.id = b.company_id
   where b.enabled and b.status = 'test' and b.test_to is not null
$$;
create or replace function public.company_mail_mark(p_company uuid, p_status text, p_sent boolean default false) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_status not in ('ok','auth','connect','error') then return; end if;
  update public.company_mail_out set status = p_status, checked_at = now(), sent = sent + case when p_sent then 1 else 0 end where company_id = p_company;
end $$;
revoke all on function public.company_mail_sender(uuid), public.mail_outbox_sender(uuid), public.company_mail_tests_due(), public.company_mail_mark(uuid, text, boolean) from public, anon, authenticated;

/* ================= 12. recycle bin ================= */
create table if not exists public.trash_restores (
  audit_id bigint primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  entity text not null, entity_id text,
  by_user uuid default auth.uid(), at timestamptz not null default now()
);
alter table public.trash_restores enable row level security;   -- read through trash_list
revoke all on public.trash_restores from public, anon, authenticated;
create index if not exists trash_restores_co on public.trash_restores(company_id);

-- tables never restored from the bin: access, security, logs and platform records
create or replace function public.trash_skip() returns text[] language sql immutable set search_path = public as $$
  select array['companies','company_subscriptions','members','member_perms','member_grants','invites','audit_log','access_log','api_keys','api_usage','push_subscriptions',
               'push_devices','push_sent','zatca_secrets','recruit_mailbox_secrets','company_mail_out_secrets','portal_links','doc_shares','custom_roles','finance_permissions',
               'trash_restores','login_events','dept_delegations','mfa_recovery_codes','password_history','client_errors','doc_sequences','report_outsider_keys',
               'company_mail_out','driver_pings','report_copies']
$$;
revoke all on function public.trash_skip() from public, anon, authenticated;
create or replace function public.trash_ok_table(p_t text) returns boolean
language sql stable security definer set search_path = public as $$
  select not (p_t = any(public.trash_skip())) and p_t !~ '(secret|_keys?$|token|password)'
     -- a table no signed-in user may read (secrets, job tables) is never restored by a person
     and case when exists(select 1 from pg_tables t where t.schemaname = 'public' and t.tablename = p_t) then has_table_privilege('authenticated', format('public.%I', p_t), 'SELECT') else false end
     and exists(select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = p_t and c.column_name = 'company_id')
     and exists(select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = p_t and c.column_name = 'id')
     and exists(select 1 from pg_tables t where t.schemaname = 'public' and t.tablename = p_t)
$$;
revoke all on function public.trash_ok_table(text) from public, anon, authenticated;
-- deleted records of a period (owner / admins); a record already restored, or whose id is back, is not listed
create or replace function public.trash_list(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if public.branch_scope(p_company) is not null then raise exception 'سلة المحذوفات لمن يرى كل الفروع' using errcode = '42501'; end if;
  if p_to < p_from or p_to - p_from > 366 then raise exception 'الفترة سنة على الأكثر'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'at', a.at, 'entity', a.entity, 'entity_id', a.entity_id, 'by', public.user_label(p_company, a.actor),
      'label', left(coalesce(a.data->>'full_name', a.data->>'name', a.data->>'title', a.data->>'no', a.data->>'code', a.data->>'subject', a.data->>'memo', ''), 120),
      'group', (select count(*) from public.audit_log g where g.company_id = a.company_id and g.action = 'delete' and g.at = a.at and g.actor is not distinct from a.actor)) order by a.at desc)
    -- a person's deletions only: what Waad's jobs removed (retention rules, privacy purges) is never brought back from here
    from (select * from public.audit_log a where a.company_id = p_company and a.action = 'delete' and a.actor is not null and a.at >= (p_from::timestamp at time zone 'Asia/Riyadh')
             and a.at < ((p_to + 1)::timestamp at time zone 'Asia/Riyadh') and public.trash_ok_table(a.entity)
             and not exists(select 1 from public.trash_restores r where r.audit_id = a.id)
           order by a.at desc limit 2000) a), '[]');
end $$;
-- restore one deleted record and everything deleted with it (the same moment, the same person): parents first, retried until none moves
create or replace function public.trash_restore(p_company uuid, p_audit bigint) returns int
language plpgsql security definer set search_path = public as $$
declare a public.audit_log; g record; n int := 0; moved boolean; left_ int; err text; done bigint[] := '{}'; exists_ boolean;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if public.branch_scope(p_company) is not null then raise exception 'سلة المحذوفات لمن يرى كل الفروع' using errcode = '42501'; end if;
  select * into a from public.audit_log where id = p_audit and company_id = p_company and action = 'delete' and actor is not null;
  if not found then raise exception 'السجل غير موجود في المحذوفات'; end if;
  if exists(select 1 from public.trash_restores where audit_id = p_audit) then raise exception 'استُعيد هذا السجل من قبل'; end if;
  loop
    moved := false; left_ := 0;
    for g in select * from public.audit_log x where x.company_id = p_company and x.action = 'delete' and x.at = a.at and x.actor is not distinct from a.actor
               and public.trash_ok_table(x.entity) and not (x.id = any(done)) and not exists(select 1 from public.trash_restores r where r.audit_id = x.id)
             order by (x.id <> p_audit), x.id loop
      if (g.data->>'company_id') is distinct from p_company::text then done := done || g.id; continue; end if;
      execute format('select exists(select 1 from public.%I where id::text = $1)', g.entity) into exists_ using g.data->>'id';
      if exists_ then done := done || g.id; continue; end if;
      begin
        execute format('insert into public.%I select * from jsonb_populate_record(null::public.%I, $1)', g.entity, g.entity) using g.data;
        insert into public.trash_restores(audit_id, company_id, entity, entity_id) values (g.id, p_company, g.entity, g.entity_id);
        done := done || g.id; n := n + 1; moved := true;
      exception when others then left_ := left_ + 1; err := sqlerrm;
      end;
    end loop;
    exit when not moved or left_ = 0;
  end loop;
  if n = 0 then raise exception 'تعذرت الاستعادة: %', coalesce(err, 'السجل موجود أو مرتبط بسجل محذوف'); end if;
  perform public.access_add(p_company, auth.uid(), public.signer_name(p_company), 'security', null, 'restore:' || p_audit, left('استعادة من المحذوفات: ' || a.entity || ' (' || n || ')', 150));
  return n;
end $$;
revoke all on function public.trash_list(uuid, date, date), public.trash_restore(uuid, bigint) from public, anon;
grant execute on function public.trash_list(uuid, date, date), public.trash_restore(uuid, bigint) to authenticated;

-- the read-only guard (0294) on this file's company tables (the notify job passes: ro_server)
do $$
declare t text;
begin
  foreach t in array array['custom_roles','member_grants','company_mail_out','company_mail_out_secrets','trash_restores'] loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
  end loop;
end $$;

notify pgrst, 'reload schema';
