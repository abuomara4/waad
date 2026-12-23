-- 0324: administrative services and internal communication — the «غير موجودة» list, part A (2026-12-23).
-- Nothing here states a law; the visitor instructions, the place and the contractor rule are the company's own settings.
-- What it adds:
--   1. An administrative-services team named by the owner/admin: reception and office staff run visitors, mail, rooms, correspondence,
--      security reports and service requests without any HR right (before: owner, admin, HR or the company-documents permission).
--   2. Visitors: an invitation with a pass code (sent by a wa.me link the host opens, read as a QR code at reception), the visitor's
--      signed acknowledgement of the company's safety and confidentiality instructions, contractor workers with a permit that must be
--      valid on the day, and a contractor-visits report. The host alert on arrival already exists (0309: bell + phone).
--   3. Incoming mail and parcels: registered at reception, the employee is told (bell + phone), handed over against a signature.
--   4. The manager's office: assistants named by the manager (or owner/admin) keep the manager's appointments; employees ask for a
--      meeting and the assistant or the manager answers; minutes of ordinary management meetings with actions (owner + due date);
--      executive directives to a department or a person with a deadline, followed until the issuer closes them; and the office
--      dashboard: late correspondence, directives, meeting actions and waiting approvals per department.
-- Signatures (visitors, mail) sit in adm_sigs, read through the functions only and kept out of the change log.

-- ================= 1. the administrative-services team =================
create table if not exists public.adm_team (
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null,
  active boolean not null default true,
  set_by uuid, set_at timestamptz not null default now(), ended_at timestamptz,
  primary key (company_id, user_id)
);
create index if not exists adm_team_user on public.adm_team(user_id);
alter table public.adm_team enable row level security;
revoke all on public.adm_team from anon, authenticated;
grant select on public.adm_team to authenticated;
drop policy if exists adm_team_r on public.adm_team;
create policy adm_team_r on public.adm_team for select using (user_id = (select auth.uid()) or company_id in (select public.role_cos(array['owner','admin','hr'])));

-- a live member of the company's team (two-step verification like the role checks)
create or replace function public.adm_member(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.aal_ok() and exists(select 1 from public.adm_team t join public.members m on m.company_id = t.company_id and m.user_id = t.user_id
     where t.company_id = p_company and t.user_id = (select auth.uid()) and t.active and public.member_live(m.employee_id, m.role)), false) $$;
-- the desk (0165, used by adm_desk 0309): owner, admin, HR, the company-documents permission, and now the team
create or replace function public.visitor_desk(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, array['owner','admin','hr']), false) or coalesce(public.fin_can(p_company, 'hr_cdocs'), false) or coalesce(public.adm_member(p_company), false) $$;

create or replace function public.adm_team_set(p_company uuid, p_user uuid, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'يعيّن فريق الخدمات الإدارية المالك أو مدير النظام' using errcode = '42501'; end if;
  if not exists(select 1 from public.members where company_id = p_company and user_id = p_user) then raise exception 'المستخدم ليس في منشأتك'; end if;
  if p_on then
    insert into public.adm_team(company_id, user_id, active, set_by) values (p_company, p_user, true, (select auth.uid()))
      on conflict (company_id, user_id) do update set active = true, set_by = (select auth.uid()), set_at = now(), ended_at = null;
  else
    update public.adm_team set active = false, ended_at = now(), set_by = (select auth.uid()) where company_id = p_company and user_id = p_user and active;
  end if;
end $$;
-- the team with names (owner/admin/HR)
create or replace function public.adm_team_list(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('user', m.user_id, 'name', coalesce(e.full_name, u.email), 'role', m.role, 'on', coalesce(t.active, false)) order by coalesce(e.full_name, u.email)), '[]')
    from public.members m left join public.employees e on e.id = m.employee_id left join auth.users u on u.id = m.user_id
    left join public.adm_team t on t.company_id = m.company_id and t.user_id = m.user_id
   where m.company_id = p_company and coalesce(public.member_live(m.employee_id, m.role), false));
end $$;

-- the office settings: the visitor instructions, the place and the contractor rule
create table if not exists public.adm_settings (
  company_id uuid primary key references public.companies(id) on delete cascade,
  visitor_terms text check (visitor_terms is null or length(visitor_terms) <= 4000),
  visitor_place text check (visitor_place is null or length(visitor_place) <= 300),
  visitor_map text check (visitor_map is null or (visitor_map ~ '^https://' and length(visitor_map) <= 500)),
  require_ack boolean not null default false,
  contractor_permit boolean not null default false,
  appt_minutes int not null default 30 check (appt_minutes between 10 and 240),
  updated_by uuid, updated_at timestamptz not null default now()
);
alter table public.adm_settings enable row level security;
revoke all on public.adm_settings from anon, authenticated;
grant select on public.adm_settings to authenticated;
drop policy if exists adm_settings_r on public.adm_settings;
create policy adm_settings_r on public.adm_settings for select using (company_id in (select public.my_cos()));
create or replace function public.adm_settings_set(p_company uuid, p jsonb) returns void language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if nullif(btrim(coalesce(p->>'map', '')), '') is not null and btrim(p->>'map') !~ '^https://' then raise exception 'رابط الموقع يبدأ بـ https://'; end if;
  if coalesce((p->>'require_ack')::boolean, false) and length(btrim(coalesce(p->>'terms', ''))) < 20 then raise exception 'اكتب نص تعليمات السلامة والسرية قبل طلب الإقرار'; end if;
  insert into public.adm_settings(company_id, visitor_terms, visitor_place, visitor_map, require_ack, contractor_permit, appt_minutes, updated_by)
  values (p_company, nullif(btrim(coalesce(p->>'terms', '')), ''), nullif(btrim(coalesce(p->>'place', '')), ''), nullif(btrim(coalesce(p->>'map', '')), ''),
          coalesce((p->>'require_ack')::boolean, false), coalesce((p->>'contractor_permit')::boolean, false), coalesce(nullif(p->>'appt_minutes', '')::int, 30), (select auth.uid()))
  on conflict (company_id) do update set visitor_terms = excluded.visitor_terms, visitor_place = excluded.visitor_place, visitor_map = excluded.visitor_map,
    require_ack = excluded.require_ack, contractor_permit = excluded.contractor_permit, appt_minutes = excluded.appt_minutes, updated_by = excluded.updated_by, updated_at = now();
end $$;

-- signatures drawn on the reception screen (visitor acknowledgement, mail handover): read through adm_sig() only, never in the change log
create table if not exists public.adm_sigs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('visitor','mail')),
  ref_id uuid not null,
  signer text check (signer is null or length(signer) <= 120),
  data text not null check (data ~ '^data:image/png;base64,' and length(data) <= 300000),
  at timestamptz not null default now(), by_user uuid default auth.uid()
);
create index if not exists adm_sigs_ref on public.adm_sigs(ref_id);
create index if not exists adm_sigs_company_id_fk on public.adm_sigs(company_id);
alter table public.adm_sigs enable row level security;   -- no rule: read through adm_sig()
revoke all on public.adm_sigs from anon, authenticated;

-- ================= 2. visitors: invitation and pass code, acknowledgement, contractor permits =================
alter table public.visitors add column if not exists pass_code text check (pass_code is null or pass_code ~ '^[A-Z0-9]{8,12}$');
alter table public.visitors add column if not exists invited_at timestamptz;
alter table public.visitors add column if not exists ack_at timestamptz;
alter table public.visitors add column if not exists ack_name text check (ack_name is null or length(ack_name) <= 120);
alter table public.visitors add column if not exists ack_terms text check (ack_terms is null or length(ack_terms) <= 4000);   -- the wording signed, as it was
alter table public.visitors add column if not exists ack_sig uuid references public.adm_sigs(id) on delete set null;
alter table public.visitors add column if not exists permit_no text check (permit_no is null or length(permit_no) <= 60);
alter table public.visitors add column if not exists permit_until date;
alter table public.visitors add column if not exists work_area text check (work_area is null or length(work_area) <= 200);
alter table public.visitors add column if not exists permit_by uuid;                 -- who entered the permit
alter table public.visitors add column if not exists permit_ok_by uuid;              -- who checked it (the desk, never the host who asked for it)
alter table public.visitors add column if not exists permit_ok_at timestamptz;
create unique index if not exists visitors_pass on public.visitors(company_id, pass_code) where pass_code is not null;
create index if not exists visitors_ack_sig_fk on public.visitors(ack_sig);

-- who may act for a visitor: the desk of its branch, the host, or who registered it
create or replace function public.visitor_mine(x public.visitors) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.is_member(x.company_id), false) and (
    (coalesce(public.visitor_desk(x.company_id), false) and (x.branch_id is null or coalesce(public.branch_ok(x.company_id, x.branch_id), false)))
    or coalesce(x.host_id = public.my_employee(x.company_id), false) or coalesce(x.created_by = (select auth.uid()), false)) $$;

-- the invitation: a pass code (made once), the date, the place and the map link; the screen builds the wa.me message and the QR code
create or replace function public.visitor_invite(p_id uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare x public.visitors; s public.adm_settings; code text;
begin
  select * into x from public.visitors where id = p_id for update;
  if not found or not coalesce(public.visitor_mine(x), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if x.status <> 'expected' then raise exception 'تُرسل الدعوة لزائر متوقع فقط'; end if;
  code := x.pass_code;
  while code is null loop
    code := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10));
    if exists(select 1 from public.visitors where company_id = x.company_id and pass_code = code) then code := null; end if;
  end loop;
  update public.visitors set pass_code = code, invited_at = now() where id = x.id;
  select * into s from public.adm_settings where company_id = x.company_id;
  return jsonb_build_object('code', code, 'name', x.name, 'phone', x.phone, 'expected', x.expected_at, 'company', (select name from public.companies where id = x.company_id),
    'host', (select full_name from public.employees where id = x.host_id), 'place', coalesce(s.visitor_place, (select name from public.branches where id = x.branch_id)), 'map', s.visitor_map);
end $$;

-- reception reads a pass (typed or scanned): its own branch only
create or replace function public.visitor_by_code(p_company uuid, p_code text) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare x public.visitors;
begin
  if not coalesce(public.visitor_desk(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into x from public.visitors where company_id = p_company and pass_code = upper(btrim(coalesce(p_code, '')));
  if not found or not (x.branch_id is null or coalesce(public.branch_ok(p_company, x.branch_id), false)) then raise exception 'رمز الدخول غير صحيح' using errcode = 'P0002'; end if;
  return jsonb_build_object('id', x.id, 'name', x.name, 'org', x.from_org, 'host', (select full_name from public.employees where id = x.host_id), 'status', x.status,
    'expected', x.expected_at, 'kind', x.kind, 'acked', x.ack_at is not null, 'permit_no', x.permit_no, 'permit_until', x.permit_until, 'permit_ok', x.permit_ok_at is not null);
end $$;

-- the visitor signs the company's instructions at reception; the wording signed is kept with the visit
create or replace function public.visitor_ack(p_id uuid, p_sig text, p_name text) returns void language plpgsql security definer set search_path = public as $$
declare x public.visitors; s public.adm_settings; sg uuid;
begin
  select * into x from public.visitors where id = p_id for update;
  if not found or not coalesce(public.visitor_desk(x.company_id), false) or not (x.branch_id is null or coalesce(public.branch_ok(x.company_id, x.branch_id), false)) then
    raise exception 'يسجّل الإقرار الاستقبال' using errcode = '42501'; end if;
  if x.status not in ('expected','in') then raise exception 'الزيارة منتهية'; end if;
  if x.ack_at is not null then raise exception 'وقّع الزائر الإقرار من قبل'; end if;
  select * into s from public.adm_settings where company_id = x.company_id;
  if length(btrim(coalesce(s.visitor_terms, ''))) < 20 then raise exception 'اكتب نص تعليمات السلامة والسرية في إعدادات الخدمات الإدارية أولا'; end if;
  if coalesce(p_sig, '') !~ '^data:image/png;base64,' then raise exception 'التوقيع مطلوب'; end if;
  insert into public.adm_sigs(company_id, kind, ref_id, signer, data) values (x.company_id, 'visitor', x.id, left(btrim(coalesce(nullif(p_name, ''), x.name)), 120), p_sig) returning id into sg;
  update public.visitors set ack_at = now(), ack_name = left(btrim(coalesce(nullif(p_name, ''), x.name)), 120), ack_terms = s.visitor_terms, ack_sig = sg where id = x.id;
end $$;

-- a contractor worker's permit (number, valid until, work area): entered by the host or the desk, before arrival or at the gate.
-- It counts at the gate only once someone other than the host and who entered it has checked it: the desk of the visitor's branch
-- (entered by that desk itself, when it is neither the host nor who registered the visitor, it is checked at once). Any change unchecks it.
create or replace function public.visitor_permit_checker(x public.visitors) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.visitor_desk(x.company_id), false) and (x.branch_id is null or coalesce(public.branch_ok(x.company_id, x.branch_id), false))
     and ((not coalesce(x.host_id = public.my_employee(x.company_id), false) and not coalesce(x.created_by = (select auth.uid()), false))
          or coalesce(public.sole_owner_ok(x.company_id, array['owner','admin']), false)) $$;
revoke all on function public.visitor_permit_checker(public.visitors) from public, anon, authenticated;
create or replace function public.visitor_permit(p_id uuid, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare x public.visitors; ok boolean;
begin
  select * into x from public.visitors where id = p_id for update;
  if not found or not coalesce(public.visitor_mine(x), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if x.status not in ('expected','in') then raise exception 'الزيارة منتهية'; end if;
  if nullif(p->>'until', '') is not null and (p->>'until')::date < public.riyadh_today() then raise exception 'التصريح منتهٍ'; end if;
  ok := coalesce(public.visitor_permit_checker(x), false);
  update public.visitors set kind = 'contractor', permit_no = nullif(btrim(coalesce(p->>'no', '')), ''), permit_until = nullif(p->>'until', '')::date,
    work_area = nullif(btrim(coalesce(p->>'area', '')), ''), permit_by = (select auth.uid()),
    permit_ok_by = case when ok then (select auth.uid()) end, permit_ok_at = case when ok then now() end where id = x.id;
end $$;
-- the desk checks a permit entered by the host (never the one who entered it)
create or replace function public.visitor_permit_ok(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare x public.visitors;
begin
  select * into x from public.visitors where id = p_id for update;
  if not found or not coalesce(public.visitor_permit_checker(x), false) then raise exception 'يتحقق من التصريح الاستقبال، لا المضيف' using errcode = '42501'; end if;
  if x.permit_by is not distinct from (select auth.uid()) and not coalesce(public.sole_owner_ok(x.company_id, array['owner','admin']), false) then
    raise exception 'يتحقق من التصريح شخص غير من أدخله' using errcode = '42501'; end if;
  if x.status not in ('expected','in') then raise exception 'الزيارة منتهية'; end if;
  if x.permit_no is null or x.permit_until is null or x.permit_until < public.riyadh_today() then raise exception 'التصريح ناقص أو منتهٍ'; end if;
  if x.permit_ok_at is not null then raise exception 'تُحقّق من التصريح من قبل'; end if;
  update public.visitors set permit_ok_by = (select auth.uid()), permit_ok_at = now() where id = x.id;
end $$;

-- check-in / check-out (0165, branch rule 0309): with the company's acknowledgement and contractor-permit rules
create or replace function public.visitor_move(p_id uuid, p_to text, p_badge text) returns void
language plpgsql security definer set search_path = public as $$
declare x public.visitors; s public.adm_settings;
begin
  select * into x from public.visitors where id = p_id for update;
  if not found then raise exception 'الزائر غير موجود' using errcode = 'P0002'; end if;
  if p_to = 'cancelled' then
    if not (coalesce(public.visitor_desk(x.company_id), false) or coalesce(x.created_by = (select auth.uid()), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
    if x.status <> 'expected' then raise exception 'يُلغى الزائر المتوقع فقط' using errcode = '22023'; end if;
  else
    if not coalesce(public.visitor_desk(x.company_id), false) or not (x.branch_id is null or coalesce(public.branch_ok(x.company_id, x.branch_id), false)) then
      raise exception 'يسجّل الحضور والانصراف الاستقبال أو الموارد البشرية' using errcode = '42501'; end if;
    if p_to = 'in' and x.status <> 'expected' then raise exception 'سُجّل حضوره من قبل' using errcode = '22023'; end if;
    if p_to = 'out' and x.status <> 'in' then raise exception 'لم يُسجّل حضوره' using errcode = '22023'; end if;
    if p_to not in ('in','out') then raise exception 'حالة غير صحيحة' using errcode = '22023'; end if;
    if p_to = 'in' then
      select * into s from public.adm_settings where company_id = x.company_id;
      if coalesce(s.require_ack, false) and x.ack_at is null then raise exception 'يوقّع الزائر إقرار السلامة والسرية قبل الدخول' using errcode = '22023'; end if;
      if x.kind = 'contractor' and coalesce(s.contractor_permit, false) and (x.permit_no is null or x.permit_until is null or x.permit_until < public.riyadh_today()) then
        raise exception 'عامل المقاول يحتاج تصريح عمل ساريا اليوم' using errcode = '22023'; end if;
      if x.kind = 'contractor' and coalesce(s.contractor_permit, false) and x.permit_ok_at is null then
        raise exception 'يتحقق الاستقبال من تصريح عامل المقاول قبل دخوله' using errcode = '22023'; end if;
    end if;
  end if;
  update public.visitors set status = p_to, checked_in_at = case when p_to = 'in' then now() else checked_in_at end, checked_out_at = case when p_to = 'out' then now() else checked_out_at end,
    badge = case when p_to = 'in' then nullif(btrim(coalesce(p_badge, '')), '') else badge end where id = p_id;
end $$;

-- contractor visits of a period: company, worker, permit and its validity on the day, hours on site (the desk; RLS keeps each branch's rows)
create or replace function public.visitor_contractors(p_company uuid, p_from date, p_to date) returns jsonb language plpgsql stable security invoker set search_path = public as $$
begin
  if not coalesce(public.visitor_desk(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'name', v.name, 'org', v.from_org, 'area', v.work_area, 'permit', v.permit_no, 'until', v.permit_until,
      'valid', v.permit_until is not null and v.permit_until >= (coalesce(v.checked_in_at, v.expected_at::timestamptz, v.created_at) at time zone 'Asia/Riyadh')::date,
      'in', v.checked_in_at, 'out', v.checked_out_at, 'hours', round((extract(epoch from v.checked_out_at - v.checked_in_at) / 3600)::numeric, 1),
      'host', (select full_name from public.employees where id = v.host_id), 'acked', v.ack_at is not null) order by coalesce(v.checked_in_at, v.created_at) desc), '[]')
    from public.visitors v where v.company_id = p_company and v.kind = 'contractor' and v.status <> 'cancelled'
     and coalesce(v.checked_in_at, v.expected_at::timestamptz, v.created_at) >= p_from::timestamptz and coalesce(v.checked_in_at, v.expected_at::timestamptz, v.created_at) < (p_to + 1)::timestamptz);
end $$;

-- a kept signature (visitor acknowledgement or mail handover), for whoever may read its record
create or replace function public.adm_sig(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare g public.adm_sigs; ok boolean := false;
begin
  select * into g from public.adm_sigs where id = p_id;
  if not found then raise exception 'غير موجود' using errcode = 'P0002'; end if;
  if g.kind = 'visitor' then ok := exists(select 1 from public.visitors v where v.id = g.ref_id and public.visitor_mine(v));
  else ok := exists(select 1 from public.mail_items m where m.id = g.ref_id and (public.mail_desk_ok(m) or coalesce(m.recipient_emp = public.my_employee(m.company_id), false))); end if;
  if not coalesce(ok, false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('signer', g.signer, 'at', g.at, 'png', g.data);
end $$;

-- ================= 3. incoming mail and parcels =================
create table if not exists public.mail_items (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text,
  branch_id uuid references public.branches(id) on delete set null,
  kind text not null default 'parcel' check (kind in ('letter','parcel','document','other')),
  carrier text check (carrier is null or length(carrier) <= 80),
  tracking text check (tracking is null or length(tracking) <= 80),
  from_party text check (from_party is null or length(from_party) <= 200),
  recipient_emp uuid references public.employees(id) on delete set null,
  department_id uuid references public.departments(id) on delete set null,
  shelf text check (shelf is null or length(shelf) <= 40),
  note text check (note is null or length(note) <= 500),
  received_at timestamptz not null default now(), received_by uuid default auth.uid(),
  status text not null default 'waiting' check (status in ('waiting','delivered','returned','void')),
  delivered_at timestamptz, delivered_by uuid, picked_by text check (picked_by is null or length(picked_by) <= 120), sig_id uuid references public.adm_sigs(id) on delete set null,
  void_reason text check (void_reason is null or length(void_reason) <= 300),
  check (recipient_emp is not null or department_id is not null)
);
create unique index if not exists mail_items_no on public.mail_items(company_id, no) where no is not null;
create index if not exists mail_items_co on public.mail_items(company_id, status, received_at desc);
create index if not exists mail_items_recipient_emp_fk on public.mail_items(recipient_emp);
create index if not exists mail_items_branch_id_fk on public.mail_items(branch_id);
create index if not exists mail_items_department_id_fk on public.mail_items(department_id);
create index if not exists mail_items_sig_id_fk on public.mail_items(sig_id);
alter table public.mail_items enable row level security;
revoke all on public.mail_items from anon, authenticated;
grant select on public.mail_items to authenticated;
drop policy if exists mail_items_r on public.mail_items;
create policy mail_items_r on public.mail_items for select using (
  (company_id in (select public.adm_cos()) and (branch_id is null or company_id in (select public.unscoped_cos()) or branch_id in (select public.scoped_branch_ids())))
  or recipient_emp in (select public.my_emp_ids()));
create or replace function public.mail_desk_ok(m public.mail_items) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.visitor_desk(m.company_id), false) and (m.branch_id is null or coalesce(public.branch_ok(m.company_id, m.branch_id), false)) $$;

create or replace function public.mail_receive(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid; emp uuid := nullif(p->>'recipient', '')::uuid; dep uuid := nullif(p->>'department', '')::uuid; br uuid := nullif(p->>'branch', '')::uuid;
begin
  if not coalesce(public.visitor_desk(p_company), false) then raise exception 'يسجّل البريد الوارد فريق الخدمات الإدارية' using errcode = '42501'; end if;
  if emp is null and dep is null then raise exception 'اختر الموظف أو الإدارة المستلمة'; end if;
  if emp is not null and not exists(select 1 from public.employees where id = emp and company_id = p_company) then raise exception 'الموظف غير موجود' using errcode = 'P0002'; end if;
  if dep is not null and not exists(select 1 from public.departments where id = dep and company_id = p_company) then raise exception 'الإدارة غير موجودة' using errcode = 'P0002'; end if;
  br := coalesce(br, (select branch_id from public.employees where id = emp));
  if br is not null and not (exists(select 1 from public.branches where id = br and company_id = p_company) and coalesce(public.branch_ok(p_company, br), false)) then raise exception 'الفرع غير متاح'; end if;
  if coalesce(p->>'kind', 'parcel') not in ('letter','parcel','document','other') then raise exception 'نوع غير معروف'; end if;
  insert into public.mail_items(company_id, no, branch_id, kind, carrier, tracking, from_party, recipient_emp, department_id, shelf, note)
  values (p_company, public.next_doc_no(p_company, 'ML-' || to_char(public.riyadh_today(), 'YYYY')), br, coalesce(nullif(p->>'kind', ''), 'parcel'),
    nullif(btrim(coalesce(p->>'carrier', '')), ''), nullif(btrim(coalesce(p->>'tracking', '')), ''), nullif(btrim(coalesce(p->>'from', '')), ''), emp, dep,
    nullif(btrim(coalesce(p->>'shelf', '')), ''), nullif(btrim(coalesce(p->>'note', '')), '')) returning id into v;
  return v;
end $$;
-- handed over: the receiver signs on the reception screen (or the desk writes who took it for the employee)
create or replace function public.mail_deliver(p_id uuid, p_sig text, p_by text) returns void language plpgsql security definer set search_path = public as $$
declare m public.mail_items; sg uuid; who text;
begin
  select * into m from public.mail_items where id = p_id for update;
  if not found or not coalesce(public.mail_desk_ok(m), false) then raise exception 'يسلّم البريد فريق الخدمات الإدارية' using errcode = '42501'; end if;
  if m.status <> 'waiting' then raise exception 'سُلّم أو أُعيد من قبل'; end if;
  who := nullif(btrim(coalesce(p_by, '')), '');
  if who is null then who := (select full_name from public.employees where id = m.recipient_emp); end if;
  if who is null or length(who) < 3 then raise exception 'اكتب اسم المستلم'; end if;
  if coalesce(p_sig, '') !~ '^data:image/png;base64,' then raise exception 'توقيع المستلم مطلوب'; end if;
  insert into public.adm_sigs(company_id, kind, ref_id, signer, data) values (m.company_id, 'mail', m.id, left(who, 120), p_sig) returning id into sg;
  update public.mail_items set status = 'delivered', delivered_at = now(), delivered_by = (select auth.uid()), picked_by = left(who, 120), sig_id = sg where id = m.id;
end $$;
-- returned to the sender, or voided (entered by mistake) with a reason; nothing is deleted
create or replace function public.mail_step(p_id uuid, p_to text, p_reason text) returns void language plpgsql security definer set search_path = public as $$
declare m public.mail_items;
begin
  select * into m from public.mail_items where id = p_id for update;
  if not found or not coalesce(public.mail_desk_ok(m), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if m.status <> 'waiting' then raise exception 'سُلّم أو أُعيد من قبل'; end if;
  if p_to not in ('returned','void') then raise exception 'حالة غير صحيحة'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  update public.mail_items set status = p_to, void_reason = left(btrim(p_reason), 300), delivered_by = (select auth.uid()), delivered_at = now() where id = m.id;
end $$;
-- my mail waiting at reception (the bell)
create or replace function public.my_mail(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'no', m.no, 'kind', m.kind, 'from', m.from_party, 'carrier', m.carrier, 'at', m.received_at, 'branch', (select name from public.branches where id = m.branch_id)) order by m.received_at), '[]')
    from public.mail_items m where m.company_id = p_company and coalesce(public.is_member(p_company), false) and m.status = 'waiting' and m.recipient_emp = public.my_employee(p_company) $$;

-- ================= 4. the manager's office =================
-- 4.1 assistants: named by the manager (for himself) or by owner/admin; they keep the manager's appointments and his office dashboard
create table if not exists public.exec_assistants (
  company_id uuid not null references public.companies(id) on delete cascade,
  manager_emp uuid not null references public.employees(id) on delete cascade,
  user_id uuid not null,
  active boolean not null default true,
  set_by uuid, set_at timestamptz not null default now(), ended_at timestamptz,
  primary key (manager_emp, user_id)
);
create index if not exists exec_assistants_user on public.exec_assistants(user_id);
create index if not exists exec_assistants_company_id_fk on public.exec_assistants(company_id);
alter table public.exec_assistants enable row level security;
revoke all on public.exec_assistants from anon, authenticated;
grant select on public.exec_assistants to authenticated;
-- the managers I assist (a set for the row rules)
create or replace function public.my_assisted_emps() returns setof uuid language sql stable security definer set search_path = public as $$
  select a.manager_emp from public.exec_assistants a join public.members m on m.company_id = a.company_id and m.user_id = a.user_id
   where a.user_id = (select auth.uid()) and a.active and public.aal_ok() and public.member_live(m.employee_id, m.role) $$;
drop policy if exists exec_assistants_r on public.exec_assistants;
create policy exec_assistants_r on public.exec_assistants for select using (user_id = (select auth.uid()) or manager_emp in (select public.my_emp_ids())
  or company_id in (select public.role_cos(array['owner','admin'])));
create or replace function public.assistant_set(p_company uuid, p_manager uuid, p_user uuid, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.employees where id = p_manager and company_id = p_company) then raise exception 'المدير غير موجود' using errcode = 'P0002'; end if;
  if not (coalesce(public.has_role(p_company, array['owner','admin']), false) or coalesce(public.is_member(p_company) and p_manager = public.my_employee(p_company), false)) then
    raise exception 'يعيّن مساعدي المدير المديرُ نفسه أو المالك أو مدير النظام' using errcode = '42501'; end if;
  if not exists(select 1 from public.members where company_id = p_company and user_id = p_user) then raise exception 'المستخدم ليس في منشأتك'; end if;
  if exists(select 1 from public.members where company_id = p_company and user_id = p_user and employee_id = p_manager) then raise exception 'المدير لا يكون مساعد نفسه'; end if;
  if p_on then
    insert into public.exec_assistants(company_id, manager_emp, user_id, set_by) values (p_company, p_manager, p_user, (select auth.uid()))
      on conflict (manager_emp, user_id) do update set active = true, set_by = (select auth.uid()), set_at = now(), ended_at = null;
  else
    update public.exec_assistants set active = false, ended_at = now(), set_by = (select auth.uid()) where manager_emp = p_manager and user_id = p_user and active;
  end if;
end $$;
-- the managers people may ask to meet: top management, department heads and anyone with an assistant
create or replace function public.appt_managers(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'name', e.full_name, 'title', e.job_title,
      'assisted', exists(select 1 from public.exec_assistants a where a.manager_emp = e.id and a.active),
      'mine', e.id in (select public.my_assisted_emps()) or e.id = public.my_employee(p_company)) order by e.full_name), '[]')
    from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= public.riyadh_today())
     and (e.id = any(coalesce((select exec_members from public.companies where id = p_company), '{}'::uuid[]))
          or exists(select 1 from public.departments d where d.company_id = p_company and d.head_id = e.id)
          or exists(select 1 from public.exec_assistants a where a.manager_emp = e.id and a.active)
          or exists(select 1 from public.members m where m.company_id = p_company and m.employee_id = e.id and m.role in ('owner','admin'))));
end $$;
-- the assistants of a manager (the manager, owner/admin)
create or replace function public.assistant_list(p_company uuid, p_manager uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not (coalesce(public.has_role(p_company, array['owner','admin']), false) or coalesce(public.is_member(p_company) and p_manager = public.my_employee(p_company), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('user', a.user_id, 'name', coalesce(e.full_name, u.email), 'since', a.set_at)), '[]')
    from public.exec_assistants a left join public.members m on m.company_id = a.company_id and m.user_id = a.user_id left join public.employees e on e.id = m.employee_id left join auth.users u on u.id = a.user_id
   where a.company_id = p_company and a.manager_emp = p_manager and a.active);
end $$;

-- 4.2 appointments in the manager's diary
create table if not exists public.exec_appts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  manager_emp uuid not null references public.employees(id) on delete cascade,
  starts_at timestamp not null, ends_at timestamp not null,
  title text not null check (length(btrim(title)) between 2 and 200),
  with_whom text check (with_whom is null or length(with_whom) <= 200),
  place text check (place is null or length(place) <= 200),
  kind text not null default 'meeting' check (kind in ('meeting','call','visit','block')),
  private boolean not null default false,
  status text not null default 'confirmed' check (status in ('requested','confirmed','declined','cancelled','done')),
  requested_by uuid, requester_emp uuid references public.employees(id) on delete set null, request_note text check (request_note is null or length(request_note) <= 1000),
  decided_by uuid, decided_at timestamptz, decided_note text check (decided_note is null or length(decided_note) <= 500),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), updated_at timestamptz,
  check (ends_at > starts_at)
);
create index if not exists exec_appts_mgr on public.exec_appts(manager_emp, starts_at);
create index if not exists exec_appts_co on public.exec_appts(company_id, starts_at);
create index if not exists exec_appts_requester_emp_fk on public.exec_appts(requester_emp);
alter table public.exec_appts enable row level security;
revoke all on public.exec_appts from anon, authenticated;
grant select on public.exec_appts to authenticated;
drop policy if exists exec_appts_r on public.exec_appts;
create policy exec_appts_r on public.exec_appts for select using (manager_emp in (select public.my_emp_ids()) or manager_emp in (select public.my_assisted_emps())
  or requested_by = (select auth.uid()));
-- the manager himself or his assistant
create or replace function public.appt_keeper(p_company uuid, p_manager uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.is_member(p_company), false) and (coalesce(p_manager = public.my_employee(p_company), false) or coalesce(p_manager in (select public.my_assisted_emps()), false)) $$;
create or replace function public.appt_clash(p_manager uuid, p_from timestamp, p_to timestamp, p_skip uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.exec_appts a where a.manager_emp = p_manager and a.status = 'confirmed' and a.id is distinct from p_skip and a.starts_at < p_to and a.ends_at > p_from) $$;
-- an appointment written by the manager or his assistant (confirmed at once)
create or replace function public.appt_save(p_company uuid, p_manager uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; a public.exec_appts; f timestamp := (p->>'from')::timestamp; t timestamp := (p->>'to')::timestamp;
begin
  if not coalesce(public.appt_keeper(p_company, p_manager), false) then raise exception 'يدير المواعيد المدير أو مساعده' using errcode = '42501'; end if;
  if f is null or t is null or t <= f then raise exception 'وقت الموعد غير صحيح'; end if;
  if t - f > interval '12 hours' then raise exception 'الموعد 12 ساعة على الأكثر'; end if;
  if coalesce(p->>'kind', 'meeting') not in ('meeting','call','visit','block') then raise exception 'نوع غير معروف'; end if;
  if public.appt_clash(p_manager, f, t, v) and not coalesce((p->>'overlap')::boolean, false) then raise exception 'يتعارض مع موعد مؤكد في الوقت نفسه'; end if;
  if v is null then
    insert into public.exec_appts(company_id, manager_emp, starts_at, ends_at, title, with_whom, place, kind, private, status)
    values (p_company, p_manager, f, t, btrim(p->>'title'), nullif(btrim(coalesce(p->>'with', '')), ''), nullif(btrim(coalesce(p->>'place', '')), ''), coalesce(nullif(p->>'kind', ''), 'meeting'),
            coalesce((p->>'private')::boolean, false), 'confirmed') returning id into v;
  else
    select * into a from public.exec_appts where id = v and manager_emp = p_manager for update;
    if not found then raise exception 'الموعد غير موجود' using errcode = 'P0002'; end if;
    if a.status not in ('confirmed','requested') then raise exception 'الموعد منتهٍ أو ملغى'; end if;
    update public.exec_appts set starts_at = f, ends_at = t, title = btrim(p->>'title'), with_whom = nullif(btrim(coalesce(p->>'with', '')), ''), place = nullif(btrim(coalesce(p->>'place', '')), ''),
      kind = coalesce(nullif(p->>'kind', ''), kind), private = coalesce((p->>'private')::boolean, private), updated_at = now() where id = v;
  end if;
  return v;
end $$;
-- an employee asks to meet a manager: it waits for the assistant (or the manager)
create or replace function public.appt_request(p_company uuid, p_manager uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid; me uuid := public.my_employee(p_company); f timestamp := (p->>'from')::timestamp; mins int;
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.employees where id = p_manager and company_id = p_company and (end_date is null or end_date >= public.riyadh_today())) then raise exception 'المدير غير موجود' using errcode = 'P0002'; end if;
  if p_manager = me then raise exception 'لا تطلب موعدا مع نفسك'; end if;
  if f is null or f < (now() at time zone 'Asia/Riyadh') then raise exception 'اختر وقتا قادما'; end if;
  if length(btrim(coalesce(p->>'title', ''))) < 2 then raise exception 'اكتب موضوع الموعد'; end if;
  if (select count(*) from public.exec_appts where requested_by = (select auth.uid()) and manager_emp = p_manager and status = 'requested') >= 3 then raise exception 'لديك ثلاثة طلبات تنتظر الرد مع هذا المدير'; end if;
  mins := coalesce(nullif(p->>'minutes', '')::int, (select appt_minutes from public.adm_settings where company_id = p_company), 30);
  if mins not between 10 and 240 then raise exception 'المدة غير صحيحة'; end if;
  insert into public.exec_appts(company_id, manager_emp, starts_at, ends_at, title, with_whom, kind, status, requested_by, requester_emp, request_note)
  values (p_company, p_manager, f, f + make_interval(mins => mins), btrim(p->>'title'), (select full_name from public.employees where id = me), 'meeting', 'requested', (select auth.uid()), me,
          nullif(btrim(coalesce(p->>'note', '')), '')) returning id into v;
  return v;
end $$;
-- the assistant or the manager answers: confirmed (the time may move) or declined; never by who asked
create or replace function public.appt_decide(p_id uuid, p_ok boolean, p_note text, p_from timestamp) returns void language plpgsql security definer set search_path = public as $$
declare a public.exec_appts; f timestamp; t timestamp;
begin
  select * into a from public.exec_appts where id = p_id for update;
  if not found or not coalesce(public.appt_keeper(a.company_id, a.manager_emp), false) then raise exception 'يرد على الطلب المدير أو مساعده' using errcode = '42501'; end if;
  if a.status <> 'requested' then raise exception 'رُدّ على الطلب من قبل'; end if;
  if a.requested_by = (select auth.uid()) then raise exception 'لا يرد على الطلب من قدّمه' using errcode = '42501'; end if;
  f := coalesce(p_from, a.starts_at); t := f + (a.ends_at - a.starts_at);
  if p_ok and public.appt_clash(a.manager_emp, f, t, a.id) then raise exception 'يتعارض مع موعد مؤكد في الوقت نفسه'; end if;
  if not p_ok and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الاعتذار أو اقترح وقتا آخر'; end if;
  update public.exec_appts set status = case when p_ok then 'confirmed' else 'declined' end, starts_at = f, ends_at = t, decided_by = (select auth.uid()), decided_at = now(),
    decided_note = nullif(left(btrim(coalesce(p_note, '')), 500), ''), updated_at = now() where id = a.id;
end $$;
-- cancelled (who asked, while it waits or before it starts; or the manager/assistant) or marked done (manager/assistant)
create or replace function public.appt_step(p_id uuid, p_to text, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare a public.exec_appts; keeper boolean;
begin
  select * into a from public.exec_appts where id = p_id for update;
  if not found then raise exception 'الموعد غير موجود' using errcode = 'P0002'; end if;
  keeper := coalesce(public.appt_keeper(a.company_id, a.manager_emp), false);
  if p_to = 'cancelled' then
    if not (keeper or coalesce(a.requested_by = (select auth.uid()), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
    if a.status not in ('requested','confirmed') then raise exception 'الموعد منتهٍ'; end if;
  elsif p_to = 'done' then
    if not keeper then raise exception 'غير مصرح' using errcode = '42501'; end if;
    if a.status <> 'confirmed' then raise exception 'يُنهى الموعد المؤكد فقط'; end if;
  else raise exception 'حالة غير صحيحة'; end if;
  update public.exec_appts set status = p_to, decided_note = coalesce(nullif(left(btrim(coalesce(p_note, '')), 500), ''), decided_note), updated_at = now() where id = a.id;
end $$;
-- busy times of a manager (no titles), for who asks for a meeting
create or replace function public.appt_busy(p_company uuid, p_manager uuid, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_to - p_from > 62 then raise exception 'الفترة شهران على الأكثر'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('from', a.starts_at, 'to', a.ends_at) order by a.starts_at), '[]') from public.exec_appts a
    where a.company_id = p_company and a.manager_emp = p_manager and a.status = 'confirmed' and a.starts_at >= p_from::timestamp and a.starts_at < (p_to + 1)::timestamp);
end $$;

-- 4.3 minutes of ordinary management meetings, with actions (an owner and a due date)
create table if not exists public.mtg_minutes (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text,
  title text not null check (length(btrim(title)) between 2 and 200),
  held_at timestamp not null,
  place text check (place is null or length(place) <= 200),
  department_id uuid references public.departments(id) on delete set null,
  chair_emp uuid references public.employees(id) on delete set null,
  attendees uuid[] not null default '{}',
  absentees uuid[] not null default '{}',
  guests text check (guests is null or length(guests) <= 500),
  agenda text check (agenda is null or length(agenda) <= 8000),
  body text check (body is null or length(body) <= 30000),
  decisions text check (decisions is null or length(decisions) <= 15000),
  conf text not null default 'normal' check (conf in ('normal','confidential')),
  status text not null default 'draft' check (status in ('draft','final','void')),
  finalized_by uuid, finalized_at timestamptz, sha text, void_reason text,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), updated_at timestamptz
);
create unique index if not exists mtg_minutes_no on public.mtg_minutes(company_id, no) where no is not null;
create index if not exists mtg_minutes_co on public.mtg_minutes(company_id, held_at desc);
create index if not exists mtg_minutes_department_id_fk on public.mtg_minutes(department_id);
create index if not exists mtg_minutes_chair_emp_fk on public.mtg_minutes(chair_emp);
create index if not exists mtg_minutes_att on public.mtg_minutes using gin(attendees);
create table if not exists public.mtg_actions (
  id uuid primary key default gen_random_uuid(),
  minute_id uuid not null references public.mtg_minutes(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(btrim(title)) between 2 and 500),
  owner_emp uuid references public.employees(id) on delete set null,
  due_on date,
  status text not null default 'open' check (status in ('open','done','cancelled')),
  done_note text check (done_note is null or length(done_note) <= 1000), done_by uuid, done_at timestamptz,
  sort int not null default 0
);
create index if not exists mtg_actions_minute on public.mtg_actions(minute_id, sort);
create index if not exists mtg_actions_owner on public.mtg_actions(owner_emp, status);
create index if not exists mtg_actions_company_id_fk on public.mtg_actions(company_id);
alter table public.mtg_minutes enable row level security;
alter table public.mtg_actions enable row level security;
revoke all on public.mtg_minutes, public.mtg_actions from anon, authenticated;
grant select on public.mtg_minutes, public.mtg_actions to authenticated;
-- the minutes I may read: who wrote them, the chair, the attendees, an action's owner; top management for the normal ones
create or replace function public.my_mtg_ids() returns setof uuid language sql stable security definer set search_path = public as $$
  select x.id from public.members m join public.mtg_minutes x on x.company_id = m.company_id
   where m.user_id = (select auth.uid()) and public.member_live(m.employee_id, m.role) and public.aal_ok()
     and (x.created_by = (select auth.uid()) or x.chair_emp = m.employee_id or m.employee_id = any(x.attendees)
          or (x.conf = 'normal' and x.status <> 'draft' and coalesce(public.chat_is_exec(x.company_id), false))
          or (x.status = 'final' and exists(select 1 from public.mtg_actions a where a.minute_id = x.id and a.owner_emp = m.employee_id))) $$;
drop policy if exists mtg_minutes_r on public.mtg_minutes;
create policy mtg_minutes_r on public.mtg_minutes for select using (id in (select public.my_mtg_ids()));
drop policy if exists mtg_actions_r on public.mtg_actions;
create policy mtg_actions_r on public.mtg_actions for select using (minute_id in (select public.my_mtg_ids()));

-- a draft is written by whoever opens it (normally the secretary) and changed by its writer or the chair until it is approved
create or replace function public.mtg_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; x public.mtg_minutes; att uuid[]; abs uuid[]; ch uuid := nullif(p->>'chair', '')::uuid; dep uuid := nullif(p->>'department', '')::uuid; i int := 0; a jsonb;
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if ch is not null and not exists(select 1 from public.employees where id = ch and company_id = p_company) then raise exception 'رئيس الاجتماع غير موجود'; end if;
  if dep is not null and not exists(select 1 from public.departments where id = dep and company_id = p_company) then raise exception 'الإدارة غير موجودة'; end if;
  att := coalesce((select array_agg(distinct e.id) from public.employees e where e.company_id = p_company and e.id::text in (select jsonb_array_elements_text(coalesce(p->'attendees', '[]')))), '{}');
  abs := coalesce((select array_agg(distinct e.id) from public.employees e where e.company_id = p_company and e.id::text in (select jsonb_array_elements_text(coalesce(p->'absentees', '[]')))), '{}');
  if nullif(p->>'held_at', '') is null then raise exception 'اكتب تاريخ الاجتماع ووقته'; end if;
  if length(btrim(coalesce(p->>'title', ''))) < 2 then raise exception 'اكتب عنوان الاجتماع'; end if;
  if v is null then
    insert into public.mtg_minutes(company_id, title, held_at, place, department_id, chair_emp, attendees, absentees, guests, agenda, body, decisions, conf)
    values (p_company, btrim(p->>'title'), (p->>'held_at')::timestamp, nullif(btrim(coalesce(p->>'place', '')), ''), dep, ch, att, abs, nullif(btrim(coalesce(p->>'guests', '')), ''),
            nullif(p->>'agenda', ''), nullif(p->>'body', ''), nullif(p->>'decisions', ''), coalesce(nullif(p->>'conf', ''), 'normal')) returning id into v;
  else
    select * into x from public.mtg_minutes where id = v and company_id = p_company for update;
    if not found then raise exception 'المحضر غير موجود' using errcode = 'P0002'; end if;
    if not (coalesce(x.created_by = (select auth.uid()), false) or coalesce(x.chair_emp = public.my_employee(p_company), false)) then raise exception 'يعدّل المسودة كاتبها أو رئيس الاجتماع' using errcode = '42501'; end if;
    if x.status <> 'draft' then raise exception 'المحضر المعتمد لا يُعدّل'; end if;
    update public.mtg_minutes set title = btrim(p->>'title'), held_at = (p->>'held_at')::timestamp, place = nullif(btrim(coalesce(p->>'place', '')), ''), department_id = dep, chair_emp = ch,
      attendees = att, absentees = abs, guests = nullif(btrim(coalesce(p->>'guests', '')), ''), agenda = nullif(p->>'agenda', ''), body = nullif(p->>'body', ''), decisions = nullif(p->>'decisions', ''),
      conf = coalesce(nullif(p->>'conf', ''), conf), updated_at = now() where id = v;
  end if;
  -- the actions of a draft are written with it: a line sent with its id is changed, a new one added, one left out is cancelled (kept)
  if p ? 'actions' then
    if jsonb_array_length(coalesce(p->'actions', '[]')) > 100 then raise exception 'مئة تكليف على الأكثر'; end if;
    update public.mtg_actions set status = 'cancelled' where minute_id = v and status = 'open'
       and id::text not in (select coalesce(ja->>'id', '') from jsonb_array_elements(coalesce(p->'actions', '[]')) ja);
    for a in select * from jsonb_array_elements(coalesce(p->'actions', '[]')) loop
      i := i + 1;
      continue when length(btrim(coalesce(a->>'title', ''))) < 2;
      if nullif(a->>'owner', '') is not null and not exists(select 1 from public.employees where id = (a->>'owner')::uuid and company_id = p_company) then raise exception 'المكلّف غير موجود'; end if;
      if nullif(a->>'id', '') is not null then
        update public.mtg_actions set title = btrim(a->>'title'), owner_emp = nullif(a->>'owner', '')::uuid, due_on = nullif(a->>'due', '')::date, sort = i, status = 'open'
         where id = (a->>'id')::uuid and minute_id = v;
        if not found then raise exception 'التكليف غير موجود'; end if;
      else
        insert into public.mtg_actions(minute_id, company_id, title, owner_emp, due_on, sort) values (v, p_company, btrim(a->>'title'), nullif(a->>'owner', '')::uuid, nullif(a->>'due', '')::date, i);
      end if;
    end loop;
  end if;
  return v;
end $$;
-- approved by the chair only (a secretary who writes the minutes never approves them); numbered and sealed
create or replace function public.mtg_finalize(p_id uuid) returns text language plpgsql security definer set search_path = public as $$
declare x public.mtg_minutes; n text; h text;
begin
  select * into x from public.mtg_minutes where id = p_id for update;
  if not found or x.status <> 'draft' then raise exception 'المسودة غير موجودة'; end if;
  if x.chair_emp is null then raise exception 'حدّد رئيس الاجتماع ليعتمد المحضر'; end if;
  if not coalesce(x.chair_emp = public.my_employee(x.company_id), false) then
    raise exception 'يعتمد المحضر رئيس الاجتماع' using errcode = '42501'; end if;
  if x.created_by is not distinct from (select auth.uid()) and not coalesce(public.sole_owner_ok(x.company_id, array['owner','admin']), false) then
    raise exception 'لا يعتمد المحضر من كتبه: يعتمده رئيس الاجتماع وهو غير كاتبه' using errcode = '42501'; end if;
  if length(btrim(coalesce(x.body, '') || coalesce(x.decisions, ''))) < 5 then raise exception 'اكتب ما دار في الاجتماع أو قراراته'; end if;
  if exists(select 1 from public.mtg_actions where minute_id = x.id and status = 'open' and (owner_emp is null or due_on is null)) then raise exception 'لكل تكليف مسؤول وموعد'; end if;
  n := public.next_doc_no(x.company_id, 'MOM-' || to_char(public.riyadh_today(), 'YYYY'));
  h := encode(sha256(convert_to(n || '|' || x.title || '|' || x.held_at::text || '|' || coalesce(x.body, '') || '|' || coalesce(x.decisions, '') || '|' ||
      coalesce((select string_agg(a.title || ':' || coalesce(a.owner_emp::text, '') || ':' || coalesce(a.due_on::text, ''), ' | ' order by a.sort) from public.mtg_actions a where a.minute_id = x.id and a.status = 'open'), ''), 'UTF8')), 'hex');
  update public.mtg_minutes set status = 'final', no = n, finalized_by = (select auth.uid()), finalized_at = now(), sha = h where id = x.id;
  return n;
end $$;
-- a draft is set aside with a reason (kept)
create or replace function public.mtg_void(p_id uuid, p_reason text) returns void language plpgsql security definer set search_path = public as $$
declare x public.mtg_minutes;
begin
  select * into x from public.mtg_minutes where id = p_id for update;
  if not found or x.status <> 'draft' then raise exception 'تُلغى المسودة فقط'; end if;
  if not (coalesce(x.created_by = (select auth.uid()), false) or coalesce(x.chair_emp = public.my_employee(x.company_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  update public.mtg_minutes set status = 'void', void_reason = left(btrim(p_reason), 300), updated_at = now() where id = x.id;
end $$;
-- the owner of an action reports it done; the chair (or the writer) reopens it if it is not
create or replace function public.mtg_action_step(p_id uuid, p_to text, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare a public.mtg_actions; x public.mtg_minutes;
begin
  select * into a from public.mtg_actions where id = p_id for update;
  if not found then raise exception 'التكليف غير موجود' using errcode = 'P0002'; end if;
  select * into x from public.mtg_minutes where id = a.minute_id;
  if x.status <> 'final' then raise exception 'تُتابع تكليفات المحضر المعتمد'; end if;
  if p_to = 'done' then
    if not coalesce(a.owner_emp = public.my_employee(a.company_id), false) then raise exception 'يُنجز التكليف المسؤول عنه' using errcode = '42501'; end if;
    if a.status <> 'open' then raise exception 'التكليف ليس مفتوحا'; end if;
    if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب ما تم'; end if;
    update public.mtg_actions set status = 'done', done_note = left(btrim(p_note), 1000), done_by = (select auth.uid()), done_at = now() where id = a.id;
  elsif p_to in ('open','cancelled') then
    if not (coalesce(x.chair_emp = public.my_employee(a.company_id), false) or coalesce(x.created_by = (select auth.uid()), false)) then raise exception 'يعيد فتح التكليف رئيس الاجتماع أو كاتب المحضر' using errcode = '42501'; end if;
    if a.status = p_to then raise exception 'لا تغيير'; end if;
    if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب السبب'; end if;
    update public.mtg_actions set status = p_to, done_note = left(btrim(p_note), 1000), done_at = case when p_to = 'open' then null else now() end, done_by = case when p_to = 'open' then null else (select auth.uid()) end where id = a.id;
  else raise exception 'حالة غير صحيحة'; end if;
end $$;
-- my actions from approved minutes (the bell and «مهامي»)
create or replace function public.my_mtg_actions(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'title', a.title, 'due', a.due_on, 'late', a.due_on < public.riyadh_today(), 'minute', x.id, 'mtg', x.title, 'no', x.no) order by a.due_on nulls last), '[]')
    from public.mtg_actions a join public.mtg_minutes x on x.id = a.minute_id
   where a.company_id = p_company and coalesce(public.is_member(p_company), false) and a.status = 'open' and x.status = 'final' and a.owner_emp = public.my_employee(p_company) $$;

-- 4.4 executive directives: top management (or the assistant writing for a top manager) directs a department or a person, with a deadline
create table if not exists public.exec_directives (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text,
  issuer_emp uuid references public.employees(id) on delete set null,      -- the manager it comes from
  written_by uuid default auth.uid(),                                       -- the manager or his assistant
  to_dept uuid references public.departments(id) on delete set null,
  to_emp uuid references public.employees(id) on delete set null,
  subject text not null check (length(btrim(subject)) between 2 and 300),
  body text check (body is null or length(body) <= 10000),
  priority text not null default 'normal' check (priority in ('normal','urgent')),
  conf text not null default 'normal' check (conf in ('normal','confidential')),
  due_on date not null,
  corr_id uuid references public.corr_items(id) on delete set null,
  minute_id uuid references public.mtg_minutes(id) on delete set null,
  status text not null default 'open' check (status in ('open','accepted','done','closed','cancelled')),
  done_by uuid, done_at timestamptz, done_note text check (done_note is null or length(done_note) <= 2000),
  closed_by uuid, closed_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz,
  check (to_dept is not null or to_emp is not null)
);
create unique index if not exists exec_directives_no on public.exec_directives(company_id, no) where no is not null;
create index if not exists exec_directives_co on public.exec_directives(company_id, status, due_on);
create index if not exists exec_directives_to_dept_fk on public.exec_directives(to_dept);
create index if not exists exec_directives_to_emp_fk on public.exec_directives(to_emp);
create index if not exists exec_directives_issuer_emp_fk on public.exec_directives(issuer_emp);
create index if not exists exec_directives_corr_id_fk on public.exec_directives(corr_id);
create index if not exists exec_directives_minute_id_fk on public.exec_directives(minute_id);
create table if not exists public.exec_directive_log (
  id uuid primary key default gen_random_uuid(),
  directive_id uuid not null references public.exec_directives(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  action text not null check (action in ('issue','accept','progress','done','close','return','extend','cancel')),
  note text check (note is null or length(note) <= 2000),
  due_on date,
  by_user uuid default auth.uid(), at timestamptz not null default now()
);
create index if not exists exec_directive_log_d on public.exec_directive_log(directive_id, at);
create index if not exists exec_directive_log_company_id_fk on public.exec_directive_log(company_id);
alter table public.exec_directives enable row level security;
alter table public.exec_directive_log enable row level security;
revoke all on public.exec_directives, public.exec_directive_log from anon, authenticated;
grant select on public.exec_directives, public.exec_directive_log to authenticated;
-- the department heads I am (a set)
create or replace function public.my_head_depts() returns setof uuid language sql stable security definer set search_path = public as $$
  select d.id from public.departments d where d.head_id in (select public.my_emp_ids()) $$;
-- the directives I may read: issuer, writer, the manager's assistants, the person or the head of the department directed, top management (normal)
create or replace function public.my_dir_ids() returns setof uuid language sql stable security definer set search_path = public as $$
  select x.id from public.exec_directives x
   where x.company_id in (select public.my_cos())
     and (x.written_by = (select auth.uid()) or x.issuer_emp in (select public.my_emp_ids()) or x.issuer_emp in (select public.my_assisted_emps())
          or x.to_emp in (select public.my_emp_ids()) or x.to_dept in (select public.my_head_depts())
          or (x.conf = 'normal' and x.company_id in (select public.exec_cos()))) $$;
drop policy if exists exec_directives_r on public.exec_directives;
create policy exec_directives_r on public.exec_directives for select using (id in (select public.my_dir_ids()));
drop policy if exists exec_directive_log_r on public.exec_directive_log;
create policy exec_directive_log_r on public.exec_directive_log for select using (directive_id in (select public.my_dir_ids()));
-- who directs: top management (0305) for himself, or his assistant for him
create or replace function public.dir_issuer_ok(p_company uuid, p_emp uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.is_member(p_company), false) and p_emp is not null
     and (p_emp = any(coalesce((select exec_members from public.companies where id = p_company), '{}'::uuid[]))
          or exists(select 1 from public.members m where m.company_id = p_company and m.employee_id = p_emp and (m.role in ('owner','admin') or coalesce(m.extra_roles && array['admin'], false))))
     and (coalesce(p_emp = public.my_employee(p_company), false) or coalesce(p_emp in (select public.my_assisted_emps()), false)) $$;
-- the issuer's side of a directive: the manager it comes from (or his assistant); an owner/admin without an employee file issues in his own name
create or replace function public.dir_side(x public.exec_directives) returns boolean language sql stable security definer set search_path = public as $$
  select case when x.issuer_emp is null then coalesce(public.is_member(x.company_id), false)
                and (coalesce(x.written_by = (select auth.uid()), false) or coalesce(public.has_role(x.company_id, array['owner','admin']), false))
              else coalesce(public.dir_issuer_ok(x.company_id, x.issuer_emp), false) end $$;
-- the receiver: the person directed, or the head of the department directed
create or replace function public.dir_receiver(x public.exec_directives) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.is_member(x.company_id), false) and (coalesce(x.to_emp = public.my_employee(x.company_id), false)
     or (x.to_emp is null and exists(select 1 from public.departments d where d.id = x.to_dept and d.head_id = public.my_employee(x.company_id)))) $$;
create or replace function public.dir_issue(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid; iss uuid := coalesce(nullif(p->>'issuer', '')::uuid, public.my_employee(p_company)); te uuid := nullif(p->>'to_emp', '')::uuid; td uuid := nullif(p->>'to_dept', '')::uuid;
begin
  if not (coalesce(public.dir_issuer_ok(p_company, iss), false) or (iss is null and coalesce(public.has_role(p_company, array['owner','admin']), false))) then
    raise exception 'يصدر التوجيهات أعضاء الإدارة العليا أو مساعدوهم نيابة عنهم' using errcode = '42501'; end if;
  if te is null and td is null then raise exception 'اختر الإدارة أو الموظف'; end if;
  if te is not null and not exists(select 1 from public.employees where id = te and company_id = p_company and (end_date is null or end_date >= public.riyadh_today())) then raise exception 'الموظف غير موجود' using errcode = 'P0002'; end if;
  if td is not null and not exists(select 1 from public.departments where id = td and company_id = p_company) then raise exception 'الإدارة غير موجودة' using errcode = 'P0002'; end if;
  if te is null and not exists(select 1 from public.departments where id = td and head_id is not null) then raise exception 'للإدارة مدير يستلم التوجيه: حدّده في الهيكل أو وجّه لموظف'; end if;
  if te = iss then raise exception 'لا توجّه نفسك'; end if;
  if nullif(p->>'due', '') is null or (p->>'due')::date < public.riyadh_today() then raise exception 'حدّد مهلة قادمة'; end if;
  if nullif(p->>'corr', '') is not null and (p->>'corr')::uuid not in (select public.my_corr_ids()) then raise exception 'المعاملة غير متاحة'; end if;
  if nullif(p->>'minute', '') is not null and (p->>'minute')::uuid not in (select public.my_mtg_ids()) then raise exception 'المحضر غير متاح'; end if;
  insert into public.exec_directives(company_id, no, issuer_emp, to_dept, to_emp, subject, body, priority, conf, due_on, corr_id, minute_id)
  values (p_company, public.next_doc_no(p_company, 'DIR-' || to_char(public.riyadh_today(), 'YYYY')), iss, td, te, btrim(p->>'subject'), nullif(p->>'body', ''),
          coalesce(nullif(p->>'priority', ''), 'normal'), coalesce(nullif(p->>'conf', ''), 'normal'), (p->>'due')::date, nullif(p->>'corr', '')::uuid, nullif(p->>'minute', '')::uuid) returning id into v;
  insert into public.exec_directive_log(directive_id, company_id, action, due_on) values (v, p_company, 'issue', (p->>'due')::date);
  return v;
end $$;
-- the receiver accepts, reports progress and reports it done; the issuer's side closes it (never who reported it done), returns it,
-- extends the deadline or cancels it
create or replace function public.dir_act(p_id uuid, p_action text, p_note text, p_due date) returns void language plpgsql security definer set search_path = public as $$
declare x public.exec_directives; rcv boolean; iss boolean;
begin
  select * into x from public.exec_directives where id = p_id for update;
  if not found then raise exception 'التوجيه غير موجود' using errcode = 'P0002'; end if;
  rcv := coalesce(public.dir_receiver(x), false); iss := coalesce(public.dir_side(x), false);
  if p_action in ('accept','progress','done') then
    if not rcv then raise exception 'يتابع التوجيه من وُجّه إليه' using errcode = '42501'; end if;
    if x.status not in ('open','accepted') then raise exception 'التوجيه ليس مفتوحا'; end if;
    if p_action in ('progress','done') and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب ما تم'; end if;
    if p_action = 'accept' then update public.exec_directives set status = 'accepted', updated_at = now() where id = x.id;
    elsif p_action = 'done' then update public.exec_directives set status = 'done', done_by = (select auth.uid()), done_at = now(), done_note = left(btrim(p_note), 2000), updated_at = now() where id = x.id;
    else update public.exec_directives set updated_at = now() where id = x.id; end if;
  elsif p_action in ('close','return','extend','cancel') then
    if not iss then raise exception 'يغلق التوجيه مُصدره أو مساعده' using errcode = '42501'; end if;
    if p_action = 'close' then
      if x.status <> 'done' then raise exception 'يُغلق التوجيه بعد إفادة المنفّذ بالإنجاز'; end if;
      if x.done_by = (select auth.uid()) and not coalesce(public.sole_owner_ok(x.company_id, array['owner','admin']), false) then raise exception 'لا يغلق التوجيه من أفاد بإنجازه' using errcode = '42501'; end if;
      update public.exec_directives set status = 'closed', closed_by = (select auth.uid()), closed_at = now(), updated_at = now() where id = x.id;
    elsif p_action = 'return' then
      if x.status <> 'done' then raise exception 'يُعاد التوجيه بعد إفادة المنفّذ'; end if;
      if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب ما ينقص'; end if;
      update public.exec_directives set status = 'accepted', done_by = null, done_at = null, updated_at = now() where id = x.id;
    elsif p_action = 'extend' then
      if x.status in ('closed','cancelled') then raise exception 'التوجيه مغلق'; end if;
      if p_due is null or p_due < public.riyadh_today() then raise exception 'حدّد مهلة قادمة'; end if;
      update public.exec_directives set due_on = p_due, updated_at = now() where id = x.id;
    else
      if x.status in ('closed','cancelled') then raise exception 'التوجيه مغلق'; end if;
      if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب السبب'; end if;
      update public.exec_directives set status = 'cancelled', updated_at = now() where id = x.id;
    end if;
  else raise exception 'إجراء غير معروف'; end if;
  insert into public.exec_directive_log(directive_id, company_id, action, note, due_on) values (x.id, x.company_id, p_action, nullif(left(btrim(coalesce(p_note, '')), 2000), ''), p_due);
end $$;

-- 4.5 the office dashboard: per department, what is late (incoming correspondence past its reply date, directives past their deadline,
-- meeting actions past their date) and what waits too long for approval (HR requests and financial approvals older than p_days)
create or replace function public.mgr_office(p_company uuid, p_days int default 3) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d int := greatest(coalesce(p_days, 3), 0); td date := public.riyadh_today();
begin
  if not (coalesce(public.chat_is_exec(p_company), false) or exists(select 1 from public.my_assisted_emps() a(e) where public.dir_issuer_ok(p_company, a.e))) then
    raise exception 'لوحة مكتب المدير للإدارة العليا ومساعديها' using errcode = '42501'; end if;
  return (with deps as (select id, name from public.departments where company_id = p_company
                        union all select null::uuid, null::text),
    corr as (select department_id dep, count(*) n, count(*) filter (where conf <> 'normal') c from public.corr_items where company_id = p_company and direction = 'in' and status = 'open' and reply_due < td group by 1),
    dirs as (select coalesce(x.to_dept, e.department_id) dep, count(*) filter (where x.due_on < td) late, count(*) open from public.exec_directives x left join public.employees e on e.id = x.to_emp
              where x.company_id = p_company and x.status in ('open','accepted') group by 1),
    acts as (select e.department_id dep, count(*) n from public.mtg_actions a join public.mtg_minutes m on m.id = a.minute_id left join public.employees e on e.id = a.owner_emp
              where a.company_id = p_company and a.status = 'open' and m.status = 'final' and a.due_on < td group by 1),
    reqs as (select e.department_id dep, count(*) n from public.requests r join public.employees e on e.id = r.employee_id
              where r.company_id = p_company and r.status = 'pending' and r.created_at < now() - make_interval(days => d) group by 1),
    apps as (select department_id dep, count(*) n from public.appr_requests where company_id = p_company and status = 'pending' and created_at < now() - make_interval(days => d) group by 1)
    select jsonb_build_object('days', d,
      'rows', coalesce((select jsonb_agg(jsonb_build_object('dept', p.id, 'name', coalesce(p.name, '—'), 'corr', coalesce(c.n, 0), 'dirs_late', coalesce(r.late, 0), 'dirs_open', coalesce(r.open, 0),
            'acts', coalesce(a.n, 0), 'reqs', coalesce(q.n, 0), 'appr', coalesce(ap.n, 0)) order by (coalesce(c.n, 0) + coalesce(r.late, 0) + coalesce(a.n, 0) + coalesce(q.n, 0) + coalesce(ap.n, 0)) desc, p.name)
          from deps p left join corr c on c.dep is not distinct from p.id left join dirs r on r.dep is not distinct from p.id left join acts a on a.dep is not distinct from p.id
          left join reqs q on q.dep is not distinct from p.id left join apps ap on ap.dep is not distinct from p.id
         where coalesce(c.n, 0) + coalesce(r.open, 0) + coalesce(a.n, 0) + coalesce(q.n, 0) + coalesce(ap.n, 0) > 0), '[]'),
      'late_dirs', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'no', x.no, 'subject', case when x.conf = 'normal' then x.subject else 'سري' end, 'due', x.due_on,
            'to', coalesce((select full_name from public.employees where id = x.to_emp), (select name from public.departments where id = x.to_dept))) order by x.due_on)
          from (select * from public.exec_directives where company_id = p_company and status in ('open','accepted') and due_on < td order by due_on limit 50) x), '[]'),
      'late_corr', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'no', x.no, 'subject', case when x.conf = 'normal' then x.subject else 'سري' end, 'party', case when x.conf = 'normal' then x.party end, 'due', x.reply_due) order by x.reply_due)
          from (select * from public.corr_items where company_id = p_company and direction = 'in' and status = 'open' and reply_due < td order by reply_due limit 50) x), '[]'),
      'late_acts', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'title', case when m.conf = 'normal' then a.title else 'سري' end, 'due', a.due_on, 'mtg', m.no,
            'owner', (select full_name from public.employees where id = a.owner_emp)) order by a.due_on)
          from (select * from public.mtg_actions where company_id = p_company and status = 'open' and due_on < td order by due_on limit 50) a join public.mtg_minutes m on m.id = a.minute_id and m.status = 'final'), '[]')));
end $$;

-- ================= 5. phone alerts (the notify job unions this with the others) =================
create or replace function public.adm24_push_due() returns table(user_id uuid, key text, title text, body text, url text) language sql stable security definer set search_path = public as $$
  with ev as (
    select m.user_id u, 'mail:' || x.id k, 'وصلك بريد في الاستقبال' t, coalesce(x.from_party, '') || coalesce(' · ' || x.carrier, '') b, '#/mail' l
      from public.mail_items x join public.members m on m.company_id = x.company_id and m.employee_id = x.recipient_emp
     where x.status = 'waiting' and x.received_at > now() - interval '2 days'
    union all
    select m.user_id, 'dir:' || x.id, 'توجيه جديد', x.no || ' — ' || case when x.conf = 'normal' then x.subject else 'سري' end, '#/directives'
      from public.exec_directives x join public.departments d on d.id = x.to_dept and x.to_emp is null join public.members m on m.company_id = x.company_id and m.employee_id = d.head_id
     where x.status = 'open' and x.created_at > now() - interval '2 days'
    union all
    select m.user_id, 'dir:' || x.id, 'توجيه جديد', x.no || ' — ' || case when x.conf = 'normal' then x.subject else 'سري' end, '#/directives'
      from public.exec_directives x join public.members m on m.company_id = x.company_id and m.employee_id = x.to_emp
     where x.status = 'open' and x.created_at > now() - interval '2 days'
    union all
    select a.user_id, 'apq:' || x.id, 'طلب موعد مع المدير', x.title || ' · ' || to_char(x.starts_at, 'YYYY-MM-DD HH24:MI'), '#/agenda'
      from public.exec_appts x join public.exec_assistants a on a.manager_emp = x.manager_emp and a.active
     where x.status = 'requested' and x.created_at > now() - interval '2 days'
    union all
    select x.requested_by, 'apd:' || x.id, case when x.status = 'confirmed' then 'تأكد موعدك' else 'اعتذار عن الموعد' end, x.title || ' · ' || to_char(x.starts_at, 'YYYY-MM-DD HH24:MI'), '#/agenda'
      from public.exec_appts x where x.requested_by is not null and x.status in ('confirmed','declined') and x.decided_at > now() - interval '2 days'
    union all
    select m.user_id, 'mta:' || a.id, 'تكليف من محضر اجتماع', a.title || coalesce(' · ' || a.due_on, ''), '#/minutes'
      from public.mtg_actions a join public.mtg_minutes x on x.id = a.minute_id and x.status = 'final' join public.members m on m.company_id = a.company_id and m.employee_id = a.owner_emp
     where a.status = 'open' and x.finalized_at > now() - interval '2 days')
  select ev.u, ev.k, ev.t, ev.b, ev.l from ev
   where ev.u is not null and exists(select 1 from public.push_subscriptions s where s.user_id = ev.u) and not exists(select 1 from public.push_sent p where p.user_id = ev.u and p.key = ev.k) $$;

-- the bell (one call): my mail, directives to act on, appointment requests to answer, my meeting actions, my directives done (to close)
create or replace function public.adm24_bell(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company);
begin
  if not coalesce(public.is_member(p_company), false) then return '{}'::jsonb; end if;
  return jsonb_build_object(
    'mail', (select count(*) from public.mail_items where company_id = p_company and status = 'waiting' and recipient_emp = me),
    'dirs', (select count(*) from public.exec_directives x where x.company_id = p_company and x.status in ('open','accepted') and public.dir_receiver(x)),
    'dirs_late', (select count(*) from public.exec_directives x where x.company_id = p_company and x.status in ('open','accepted') and x.due_on < public.riyadh_today() and public.dir_receiver(x)),
    'to_close', (select count(*) from public.exec_directives x where x.company_id = p_company and x.status = 'done' and public.dir_side(x)),
    'appt_req', (select count(*) from public.exec_appts x where x.company_id = p_company and x.status = 'requested' and public.appt_keeper(p_company, x.manager_emp) and x.requested_by is distinct from (select auth.uid())),
    'acts', (select count(*) from public.mtg_actions a join public.mtg_minutes m on m.id = a.minute_id where a.company_id = p_company and a.status = 'open' and m.status = 'final' and a.owner_emp = me),
    'drafts', (select count(*) from public.mtg_minutes m where m.company_id = p_company and m.status = 'draft' and m.chair_emp = me and m.created_by is distinct from (select auth.uid())),
    'team', coalesce(public.adm_member(p_company), false),
    'assist', exists(select 1 from public.my_assisted_emps()),
    'office', coalesce(public.chat_is_exec(p_company), false) or exists(select 1 from public.my_assisted_emps() a(e) where public.dir_issuer_ok(p_company, a.e)));
end $$;

-- ================= 6. read-only guard, change log, grants =================
do $$
declare t text;
begin
  foreach t in array array['adm_team','adm_settings','adm_sigs','mail_items','exec_assistants','exec_appts','mtg_minutes','mtg_actions','exec_directives','exec_directive_log'] loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
  end loop;
  -- the change log for the business records (signatures and the directives' own trail stay out)
  foreach t in array array['adm_team','adm_settings','mail_items','exec_assistants','exec_appts','mtg_minutes','mtg_actions','exec_directives'] loop
    execute format('drop trigger if exists %I on public.%I', 'audit_' || t, t);
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t);
  end loop;
end $$;
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('adm_team_set','adm_team_list','adm_settings_set','visitor_invite','visitor_by_code',
      'visitor_ack','visitor_permit','visitor_permit_ok','visitor_move','visitor_contractors','adm_sig','mail_receive','mail_deliver','mail_step','my_mail','assistant_set','appt_managers','assistant_list','appt_save',
      'appt_request','appt_decide','appt_step','appt_busy','mtg_save','mtg_finalize','mtg_void','mtg_action_step','my_mtg_actions','dir_issue','dir_act','mgr_office','adm24_bell',
      -- used inside row rules: a set or a yes/no about the caller only
      'adm_member','visitor_desk','my_assisted_emps','my_mtg_ids','my_head_depts','my_dir_ids') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('visitor_mine','visitor_permit_checker','mail_desk_ok','appt_keeper','appt_clash','dir_issuer_ok','dir_side','dir_receiver','adm24_push_due') loop
    execute format('revoke all on function %s from public, anon, authenticated', f); end loop;
end $$;
notify pgrst, 'reload schema';
