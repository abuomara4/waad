-- 0330: administrative services — the «غير موجودة» list, group B (consultant review 2026-12-21, chunk c19).
-- Already in Waad before this file (nothing rebuilt): the general register of incoming and outgoing letters with automatic numbers,
-- Hijri and Gregorian dates, the other party and the subject, and its confidentiality grades (0309 corr_items); corrective work
-- orders with a technician and spare parts issued from stock (0308 maint_orders / maint_part_issue).
-- New here:
--   1. Referral chains on a letter: the desk, the person holding it or a department head passes it on with an instruction
--      («تأشيرة») and a reply date; each holder answers or passes it again; late referrals show in the bell and the report.
--   2. Open and late letters per department and per person (corr_dept_report).
--   3. Verification of a printed letter: every HR letter and every issued outgoing letter carries a QR code with an unguessable
--      token; the public page (doc_verify, no sign-in) shows what the company issued and whether it still stands. HR can withdraw
--      a letter (letter_revoke); a voided outgoing letter shows as void.
--   4. Buildings, sites, floors and offices, and who sits where (fac_sites, fac_spaces, fac_seats).
--   5. Utility bills (electricity, water, telecom…) per site and meter with consumption, linked to the supplier bill when there is
--      one (no second entry in the books), and a monthly comparison.
--   6. Fleet: an employee asks for a car or a ride, the desk approves and schedules a vehicle and a driver with no overlap and a valid
--      licence, the driver logs the trip (from, to, purpose, odometer at start and end).
--   7. Traffic fines per vehicle: who drove at that time is suggested from the trips and handovers, the desk decides who bears it.
--      Charging the employee needs his written consent (Labor Law Art. 92, site/kb/labor_law.json: no deduction for private
--      claims without the worker's written consent); once he agrees, HR turns it into instalments from pay through the existing
--      loan path (emp_loan_create, finance approves). A fine the company bears is paid as a vehicle cost (0120, Dr 5240).
--   8. Accidents and insurance claims per vehicle: report number typed by hand (Waad has no link to Najm or the traffic police),
--      fault, damage estimate, claim stages, deductible, and a corrective repair order for the vehicle.
-- Rules: nothing is deleted (void with a reason), every new table has RLS with set-style policies, read-only guard and audit.

-- ================= 0. helpers =================
-- the fleet desk: as the vehicles screen (0097/0112)
create or replace function public.fleet_desk(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, array['owner','admin','hr','finance']) or public.fin_can(p_company, 'hr_cdocs'), false) $$;
-- utility bills: the administrative desk or finance
create or replace function public.fac_util_can(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.adm_desk(p_company) or public.has_role(p_company, array['finance']), false) $$;
-- a member's display name
create or replace function public.c19_uname(p_company uuid, p_user uuid) returns text language sql stable security definer set search_path = public as $$
  select coalesce((select e.full_name from public.members m join public.employees e on e.id = m.employee_id where m.company_id = p_company and m.user_id = p_user),
                  (select u.email from auth.users u where u.id = p_user), '') $$;
create or replace function public.c19_txt(p text, n int) returns text language sql immutable set search_path = public as $$
  select left(nullif(btrim(coalesce(p, '')), ''), n) $$;

-- ================= 1. correspondence: referral chains, closing date, report =================
alter table public.corr_items add column if not exists closed_at timestamptz;
alter table public.corr_items add column if not exists verify_token text not null default replace(gen_random_uuid()::text, '-', '');   -- 122 random bits (uuid v4)
create unique index if not exists corr_items_verify on public.corr_items(verify_token);
alter table public.corr_files add column if not exists path text;      -- openAttachment reads path with the data (0198); missing since 0309
update public.corr_items set closed_at = coalesce(updated_at, created_at) where status in ('closed','issued') and closed_at is null;

create table if not exists public.corr_refs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  item_id uuid not null references public.corr_items(id) on delete cascade,
  from_user uuid not null, from_name text,
  to_user uuid not null, to_name text,
  to_dept uuid references public.departments(id) on delete set null,
  note text check (note is null or length(note) <= 1000),        -- the instruction written on the letter («تأشيرة»)
  due date,
  status text not null default 'open' check (status in ('open','answered','passed','cancelled')),
  reply text check (reply is null or length(reply) <= 2000), replied_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists corr_refs_item on public.corr_refs(item_id, created_at);
create index if not exists corr_refs_co on public.corr_refs(company_id);
create index if not exists corr_refs_to on public.corr_refs(to_user) where status = 'open';
create index if not exists corr_refs_from on public.corr_refs(from_user);
create index if not exists corr_refs_to_dept_fk on public.corr_refs(to_dept);

-- the items I may read (0309) + the ones passed to me or by me
create or replace function public.my_corr_ids() returns setof uuid language sql stable security definer set search_path = public as $$
  select x.id from public.members m join public.corr_items x on x.company_id = m.company_id
   where m.user_id = (select auth.uid()) and public.member_live(m.employee_id, m.role) and public.aal_ok()
     and ((x.conf = 'normal' and public.adm_desk(x.company_id) and (x.branch_id is null or public.branch_ok(x.company_id, x.branch_id)))
          or x.created_by = (select auth.uid()) or x.assignee = (select auth.uid()) or (select auth.uid()) = any(x.readers)
          or (m.role = 'owner') or (x.conf = 'normal' and x.department_id is not null and exists(select 1 from public.departments d where d.id = x.department_id and d.head_id = m.employee_id))
          or exists(select 1 from public.corr_refs r where r.item_id = x.id and (r.to_user = (select auth.uid()) or r.from_user = (select auth.uid())))) $$;

-- closing date, and open referrals end with the item
create or replace function public.corr_close_track() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status in ('closed','issued') and old.status not in ('closed','issued') then new.closed_at := now();
  elsif new.status in ('open','draft') then new.closed_at := null; end if;
  if new.status in ('closed','issued','void') and old.status in ('open','draft') then
    update public.corr_refs set status = 'cancelled', replied_at = now() where item_id = new.id and status = 'open'; end if;
  return new;
end $$;
create trigger corr_close_track before update of status on public.corr_items for each row execute function public.corr_close_track();

-- pass an item on: to a person, or to a department (its head); the desk, the person holding it or one it was passed to
create or replace function public.corr_refer(p_item uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare x public.corr_items; me uuid := (select auth.uid()); tu uuid := nullif(p->>'to', '')::uuid; dp uuid := nullif(p->>'dept', '')::uuid;
  du date := nullif(p->>'due', '')::date; v uuid;
begin
  select * into x from public.corr_items where id = p_item for update;
  if not found or p_item not in (select public.my_corr_ids()) then raise exception 'المعاملة غير موجودة' using errcode = 'P0002'; end if;
  if x.status not in ('open','draft') then raise exception 'المعاملة منتهية أو ملغاة'; end if;
  if not (coalesce(public.adm_desk(x.company_id), false) or x.assignee = me
          or exists(select 1 from public.corr_refs r where r.item_id = x.id and r.to_user = me and r.status = 'open')) then
    raise exception 'يحيل المعاملة مكتب الاتصالات الإدارية أو من هي عنده' using errcode = '42501'; end if;
  if dp is not null then
    if not exists(select 1 from public.departments where id = dp and company_id = x.company_id) then raise exception 'الإدارة غير موجودة'; end if;
    if tu is null then
      select m.user_id into tu from public.departments d join public.members m on m.company_id = d.company_id and m.employee_id = d.head_id
       where d.id = dp and coalesce(public.member_live(m.employee_id, m.role), false) limit 1;
      if tu is null then raise exception 'مدير الإدارة ليس له حساب في وعد: اختر شخصا'; end if;
    end if;
  end if;
  if tu is null or not exists(select 1 from public.members m where m.company_id = x.company_id and m.user_id = tu and coalesce(public.member_live(m.employee_id, m.role), false)) then
    raise exception 'المحال إليه ليس من المنشأة'; end if;
  if tu = me then raise exception 'لا تُحال المعاملة إلى نفسك'; end if;
  if du is not null and du < public.riyadh_today() then raise exception 'مهلة الرد في الماضي'; end if;
  update public.corr_refs set status = 'passed', replied_at = now() where item_id = x.id and to_user = me and status = 'open';
  insert into public.corr_refs(company_id, item_id, from_user, from_name, to_user, to_name, to_dept, note, due)
  values (x.company_id, x.id, me, public.signer_name(x.company_id), tu, public.c19_uname(x.company_id, tu), dp, public.c19_txt(p->>'note', 1000), du) returning id into v;
  update public.corr_items set assignee = tu, department_id = coalesce(department_id, dp), reply_due = coalesce(reply_due, du), updated_at = now() where id = x.id;
  return v;
end $$;
-- the holder answers: the item goes back to whoever passed it
create or replace function public.corr_ref_answer(p_ref uuid, p_reply text) returns void language plpgsql security definer set search_path = public as $$
declare r public.corr_refs; me uuid := (select auth.uid());
begin
  select * into r from public.corr_refs where id = p_ref for update;
  if not found or r.to_user is distinct from me or r.status <> 'open' then raise exception 'الإحالة غير موجودة أو أُجيبت'; end if;
  if length(btrim(coalesce(p_reply, ''))) < 2 then raise exception 'اكتب الرد أو ما تم'; end if;
  update public.corr_refs set status = 'answered', reply = left(btrim(p_reply), 2000), replied_at = now() where id = r.id;
  update public.corr_items set assignee = r.from_user, updated_at = now() where id = r.item_id and assignee = me and status in ('open','draft');
end $$;
-- what is waiting for me
create or replace function public.my_corr_refs(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'item', x.id, 'no', x.no, 'subject', x.subject, 'party', x.party, 'conf', x.conf, 'from', r.from_name,
      'note', r.note, 'due', r.due, 'late', r.due < public.riyadh_today(), 'at', r.created_at) order by r.due nulls last, r.created_at)
    from public.corr_refs r join public.corr_items x on x.id = r.item_id
   where r.company_id = p_company and r.to_user = (select auth.uid()) and r.status = 'open' and x.status in ('open','draft')), '[]');
end $$;
-- open and late items per department and per person (what the caller may read)
create or replace function public.corr_dept_report(p_company uuid, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare t date := public.riyadh_today();
begin
  if not coalesce(public.adm_desk(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (with r as (select x.* from public.corr_items x where x.company_id = p_company and x.status <> 'void' and x.date between coalesce(p_from, '2000-01-01') and coalesce(p_to, t)
                       and x.id in (select public.my_corr_ids())),
    lr as (select f.item_id, count(*) n from public.corr_refs f where f.status = 'open' and f.due < t and f.item_id in (select r.id from r) group by f.item_id)
  select jsonb_build_object(
    'depts', coalesce((select jsonb_agg(z order by z->>'name') from (select jsonb_build_object('dept', r.department_id, 'name', coalesce(d.name, ''), 'name_en', d.name_en, 'total', count(*),
        'open', count(*) filter (where r.status in ('open','draft')), 'late', count(*) filter (where r.status = 'open' and r.reply_due < t),
        'closed', count(*) filter (where r.status in ('closed','issued')), 'late_refs', coalesce(sum(lr.n), 0),
        'avg_days', round(avg((r.closed_at at time zone 'Asia/Riyadh')::date - r.date) filter (where r.closed_at is not null), 1)) z
      from r left join public.departments d on d.id = r.department_id left join lr on lr.item_id = r.id group by r.department_id, d.name, d.name_en) q), '[]'),
    'people', coalesce((select jsonb_agg(jsonb_build_object('user', a.assignee, 'name', public.c19_uname(p_company, a.assignee), 'open', a.o, 'late', a.l) order by a.l desc, a.o desc)
      from (select r.assignee, count(*) o, count(*) filter (where r.reply_due < t) l from r where r.status = 'open' and r.assignee is not null group by r.assignee) a), '[]'),
    'late_rows', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'no', r.no, 'subject', case when r.conf = 'normal' then r.subject else '' end, 'party', r.party,
        'due', r.reply_due, 'days', t - r.reply_due, 'assignee', public.c19_uname(p_company, r.assignee), 'dept', r.department_id) order by r.reply_due)
      from r where r.status = 'open' and r.reply_due < t), '[]')));
end $$;

-- ================= 2. verifying a printed letter (QR) =================
alter table public.letters add column if not exists verify_token text not null default replace(gen_random_uuid()::text, '-', '');      -- 122 random bits (uuid v4)
alter table public.letters add column if not exists revoked_at timestamptz;
alter table public.letters add column if not exists revoke_reason text check (revoke_reason is null or length(revoke_reason) <= 300);
create unique index if not exists letters_verify on public.letters(verify_token);
create or replace function public.letter_revoke(p_id uuid, p_reason text) returns void language plpgsql security definer set search_path = public as $$
declare l public.letters;
begin
  select * into l from public.letters where id = p_id for update;
  if not found or not coalesce(public.has_role(l.company_id, array['owner','admin','hr']) and public.emp_branch_ok(l.company_id, l.employee_id), false) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if l.revoked_at is not null then raise exception 'الخطاب مسحوب من قبل'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'اكتب سبب سحب الخطاب'; end if;
  update public.letters set revoked_at = now(), revoke_reason = left(btrim(p_reason), 300) where id = l.id;
end $$;
-- the public check (no sign-in): only what the paper itself shows, and whether it still stands
create or replace function public.doc_verify(p_token text) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare l public.letters; x public.corr_items;
begin
  if coalesce(p_token, '') !~ '^[0-9a-f]{32}$' then return jsonb_build_object('ok', false); end if;
  select * into l from public.letters where verify_token = p_token;
  if found then
    return jsonb_build_object('ok', true, 'type', 'letter', 'kind', l.kind, 'no', l.ref_no,
      'date', coalesce(nullif(l.data->>'date', ''), to_char(l.issued_at at time zone 'Asia/Riyadh', 'YYYY-MM-DD')),
      'company', coalesce(nullif(l.data->'company'->>'name', ''), (select name from public.companies where id = l.company_id)),
      'name', l.data->'employee'->>'full_name', 'job', l.data->'employee'->>'job_title',
      'id4', right(nullif(l.data->'employee'->>'national_id', ''), 4), 'addressee', l.addressee,
      'gross', case when l.with_salary then l.data->'wage'->>'gross' end,
      'status', case when l.revoked_at is not null then 'revoked' else 'valid' end, 'revoked_at', l.revoked_at);
  end if;
  select * into x from public.corr_items where verify_token = p_token and direction = 'out' and status in ('issued','void') and no is not null;
  if found then
    return jsonb_build_object('ok', true, 'type', 'corr', 'no', x.no, 'date', x.date, 'company', (select name from public.companies where id = x.company_id),
      'party', x.party, 'subject', case when x.conf = 'normal' then x.subject end, 'signed_name', x.signed_name, 'signed_title', x.signed_title,
      'status', case when x.status = 'void' then 'void' else 'valid' end);
  end if;
  return jsonb_build_object('ok', false);
end $$;

-- ================= 3. buildings, floors, offices and seats =================
create table if not exists public.fac_sites (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  branch_id uuid references public.branches(id) on delete set null,
  name text not null check (length(btrim(name)) between 2 and 120),
  kind text not null default 'building' check (kind in ('building','site','warehouse','housing','other')),
  city text check (city is null or length(city) <= 60), address text check (address is null or length(address) <= 300),
  area_m2 numeric(12,2) check (area_m2 is null or area_m2 >= 0),
  active boolean not null default true,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, name)
);
create index if not exists fac_sites_branch_id_fk on public.fac_sites(branch_id);
create table if not exists public.fac_spaces (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  site_id uuid not null references public.fac_sites(id) on delete cascade,
  floor text check (floor is null or length(floor) <= 30),
  name text not null check (length(btrim(name)) between 1 and 80),
  kind text not null default 'office' check (kind in ('office','desk','room','hall','store','other')),
  capacity int not null default 1 check (capacity between 0 and 1000),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (site_id, name)
);
create index if not exists fac_spaces_co on public.fac_spaces(company_id);
create table if not exists public.fac_seats (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  space_id uuid not null references public.fac_spaces(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  from_date date not null default public.riyadh_today(), to_date date,
  by_name text, created_at timestamptz not null default now(),
  check (to_date is null or to_date >= from_date - 1)
);
create unique index if not exists fac_seats_open on public.fac_seats(employee_id) where to_date is null;
create index if not exists fac_seats_space on public.fac_seats(space_id) where to_date is null;
create index if not exists fac_seats_co on public.fac_seats(company_id);
create index if not exists fac_seats_space_id_fk on public.fac_seats(space_id);

create or replace function public.fac_site_ok(p_company uuid, p_site uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.fac_sites s where s.id = p_site and s.company_id = p_company and (s.branch_id is null or coalesce(public.branch_ok(p_company, s.branch_id), false))) $$;

create or replace function public.fac_site_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; br uuid := nullif(p->>'branch', '')::uuid;
begin
  if not coalesce(public.adm_desk(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if br is not null and not (exists(select 1 from public.branches where id = br and company_id = p_company) and coalesce(public.branch_ok(p_company, br), false)) then raise exception 'الفرع غير متاح'; end if;
  if length(btrim(coalesce(p->>'name', ''))) < 2 then raise exception 'اكتب اسم المبنى أو الموقع'; end if;
  if v is null then
    insert into public.fac_sites(company_id, branch_id, name, kind, city, address, area_m2)
    values (p_company, br, btrim(p->>'name'), coalesce(nullif(p->>'kind', ''), 'building'), public.c19_txt(p->>'city', 60), public.c19_txt(p->>'address', 300), nullif(p->>'area', '')::numeric)
    returning id into v;
  else
    if not public.fac_site_ok(p_company, v) then raise exception 'الموقع غير موجود' using errcode = 'P0002'; end if;
    update public.fac_sites set branch_id = br, name = btrim(p->>'name'), kind = coalesce(nullif(p->>'kind', ''), kind), city = public.c19_txt(p->>'city', 60),
      address = public.c19_txt(p->>'address', 300), area_m2 = nullif(p->>'area', '')::numeric, active = coalesce((p->>'active')::boolean, active) where id = v and company_id = p_company;
  end if;
  return v;
exception when unique_violation then raise exception 'يوجد موقع بالاسم نفسه';
end $$;
create or replace function public.fac_space_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; s uuid := nullif(p->>'site', '')::uuid; c int := coalesce(nullif(p->>'capacity', '')::int, 1);
begin
  if not coalesce(public.adm_desk(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if s is null or not public.fac_site_ok(p_company, s) then raise exception 'الموقع غير موجود'; end if;
  if length(btrim(coalesce(p->>'name', ''))) < 1 then raise exception 'اكتب اسم المكتب أو المكان'; end if;
  if v is null then
    insert into public.fac_spaces(company_id, site_id, floor, name, kind, capacity)
    values (p_company, s, public.c19_txt(p->>'floor', 30), btrim(p->>'name'), coalesce(nullif(p->>'kind', ''), 'office'), c) returning id into v;
  else
    if not exists(select 1 from public.fac_spaces x where x.id = v and x.company_id = p_company and public.fac_site_ok(p_company, x.site_id)) then raise exception 'المكان غير موجود' using errcode = 'P0002'; end if;
    if c < (select count(*) from public.fac_seats where space_id = v and to_date is null) then raise exception 'السعة أقل من عدد الجالسين فيه الآن'; end if;
    if coalesce((p->>'active')::boolean, true) = false and exists(select 1 from public.fac_seats where space_id = v and to_date is null) then raise exception 'انقل الجالسين فيه أولا'; end if;
    update public.fac_spaces set site_id = s, floor = public.c19_txt(p->>'floor', 30), name = btrim(p->>'name'), kind = coalesce(nullif(p->>'kind', ''), kind), capacity = c,
      active = coalesce((p->>'active')::boolean, active) where id = v and company_id = p_company;
  end if;
  return v;
exception when unique_violation then raise exception 'يوجد مكان بالاسم نفسه في هذا الموقع';
end $$;
-- seat an employee (closing his previous seat the day before), or clear his seat (p_space null)
create or replace function public.fac_seat_set(p_company uuid, p_emp uuid, p_space uuid, p_from date) returns void language plpgsql security definer set search_path = public as $$
declare sp public.fac_spaces; d date := coalesce(p_from, public.riyadh_today()); cur public.fac_seats;
begin
  if not coalesce(public.adm_desk(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.employees e where e.id = p_emp and e.company_id = p_company and (e.end_date is null or e.end_date >= public.riyadh_today()))
     or not coalesce(public.emp_branch_ok(p_company, p_emp), false) then raise exception 'الموظف غير موجود'; end if;
  select * into cur from public.fac_seats where employee_id = p_emp and to_date is null for update;
  if p_space is not null then
    select * into sp from public.fac_spaces where id = p_space and company_id = p_company and active for update;
    if not found or not public.fac_site_ok(p_company, sp.site_id) then raise exception 'المكان غير موجود'; end if;
    if cur.space_id = p_space then return; end if;
    if (select count(*) from public.fac_seats where space_id = p_space and to_date is null) >= sp.capacity then raise exception 'المكان ممتلئ (السعة %)', sp.capacity; end if;
  end if;
  if cur.id is not null then
    if d < cur.from_date then raise exception 'تاريخ الانتقال قبل جلوسه في مكانه الحالي'; end if;
    update public.fac_seats set to_date = d - 1 where id = cur.id;
  end if;
  if p_space is not null then
    insert into public.fac_seats(company_id, space_id, employee_id, from_date, by_name) values (p_company, p_space, p_emp, d, public.signer_name(p_company));
  end if;
end $$;
-- the plan: sites → spaces → who sits there; and the active employees without a seat
create or replace function public.fac_overview(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.adm_desk(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'sites', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'kind', s.kind, 'branch', s.branch_id, 'city', s.city, 'address', s.address, 'area', s.area_m2, 'active', s.active,
        'spaces', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'floor', x.floor, 'name', x.name, 'kind', x.kind, 'capacity', x.capacity, 'active', x.active,
            'people', coalesce((select jsonb_agg(jsonb_build_object('emp', e.id, 'name', e.full_name, 'no', e.emp_no, 'from', f.from_date) order by e.full_name)
               from public.fac_seats f join public.employees e on e.id = f.employee_id where f.space_id = x.id and f.to_date is null), '[]')) order by x.floor nulls first, x.name)
          from public.fac_spaces x where x.site_id = s.id), '[]')) order by s.name)
      from public.fac_sites s where s.company_id = p_company and public.fac_site_ok(p_company, s.id)), '[]'),
    'unseated', coalesce((select jsonb_agg(jsonb_build_object('emp', e.id, 'name', e.full_name, 'no', e.emp_no) order by e.full_name)
      from public.employees e where e.company_id = p_company and e.hire_date <= public.riyadh_today() and (e.end_date is null or e.end_date >= public.riyadh_today())
       and not exists(select 1 from public.fac_seats f where f.employee_id = e.id and f.to_date is null) and coalesce(public.emp_branch_ok(p_company, e.id), false)), '[]'));
end $$;
-- where do I sit
create or replace function public.my_seat(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select (select jsonb_build_object('site', s.name, 'city', s.city, 'address', s.address, 'floor', x.floor, 'space', x.name, 'from', f.from_date)
    from public.fac_seats f join public.fac_spaces x on x.id = f.space_id join public.fac_sites s on s.id = x.site_id
   where f.company_id = p_company and f.to_date is null and f.employee_id = public.my_employee(p_company)) $$;

-- ================= 4. utility bills per site =================
create table if not exists public.fac_utilities (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  site_id uuid not null references public.fac_sites(id) on delete cascade,
  kind text not null check (kind in ('electricity','water','telecom','internet','gas','other')),
  account_no text not null default '' check (length(account_no) <= 40),           -- meter or account number ('' = one account for the site)
  period date not null check (extract(day from period) = 1),
  amount numeric(12,2) not null check (amount >= 0),
  consumption numeric(14,3) check (consumption is null or consumption >= 0),
  unit text check (unit is null or unit in ('kwh','m3','gb','min','l','other')),
  due_date date,
  bill_id uuid references public.purchase_bills(id) on delete set null,          -- the supplier bill already in the books, if any
  note text check (note is null or length(note) <= 300),
  status text not null default 'ok' check (status in ('ok','void')), void_reason text check (void_reason is null or length(void_reason) <= 300),
  by_name text, created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create unique index if not exists fac_util_one on public.fac_utilities(site_id, kind, account_no, period) where status = 'ok';
create index if not exists fac_util_co on public.fac_utilities(company_id, period);
create index if not exists fac_util_bill on public.fac_utilities(bill_id);
create or replace function public.fac_util_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare s uuid := nullif(p->>'site', '')::uuid; b uuid := nullif(p->>'bill', '')::uuid; pd date := date_trunc('month', nullif(p->>'period', '')::date)::date; v uuid;
begin
  if not public.fac_util_can(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if s is null or not public.fac_site_ok(p_company, s) then raise exception 'الموقع غير موجود'; end if;
  if pd is null or pd > public.riyadh_today() then raise exception 'اختر شهر الفاتورة (لا يكون في المستقبل)'; end if;
  if coalesce(nullif(p->>'amount', '')::numeric, -1) < 0 then raise exception 'أدخل مبلغ الفاتورة'; end if;
  if b is not null and not exists(select 1 from public.purchase_bills where id = b and company_id = p_company) then raise exception 'فاتورة المورد غير موجودة'; end if;
  insert into public.fac_utilities(company_id, site_id, kind, account_no, period, amount, consumption, unit, due_date, bill_id, note, by_name)
  values (p_company, s, coalesce(nullif(p->>'kind', ''), 'electricity'), coalesce(public.c19_txt(p->>'account', 40), ''), pd, round((p->>'amount')::numeric, 2),
    nullif(p->>'consumption', '')::numeric, nullif(p->>'unit', ''), nullif(p->>'due', '')::date, b, public.c19_txt(p->>'note', 300), public.signer_name(p_company)) returning id into v;
  return v;
exception when unique_violation then raise exception 'فاتورة هذا الشهر مسجلة لهذا العداد: ألغها أولا إن كانت خطأ';
end $$;
create or replace function public.fac_util_void(p_id uuid, p_reason text) returns void language plpgsql security definer set search_path = public as $$
declare u public.fac_utilities;
begin
  select * into u from public.fac_utilities where id = p_id for update;
  if not found or not public.fac_util_can(u.company_id) or not public.fac_site_ok(u.company_id, u.site_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if u.status = 'void' then raise exception 'ملغاة من قبل'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب الإلغاء'; end if;
  update public.fac_utilities set status = 'void', void_reason = left(btrim(p_reason), 300) where id = u.id;
end $$;
-- a year and the year before, month by month (the screen compares, app/src/admin30pure.js)
create or replace function public.fac_util_report(p_company uuid, p_year int) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.fac_util_can(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_year not between 2000 and 2100 then raise exception 'السنة غير صحيحة'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('site', u.site_id, 'site_name', s.name, 'kind', u.kind, 'account', u.account_no, 'period', u.period,
      'amount', u.amount, 'consumption', u.consumption, 'unit', u.unit) order by s.name, u.kind, u.account_no, u.period)
    from public.fac_utilities u join public.fac_sites s on s.id = u.site_id
   where u.company_id = p_company and u.status = 'ok' and extract(year from u.period) between p_year - 1 and p_year and public.fac_site_ok(p_company, u.site_id)), '[]');
end $$;

-- ================= 5. fleet: ride requests, scheduling and the trip log =================
create table if not exists public.fleet_trips (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  requested_by uuid references public.employees(id) on delete set null,     -- null when the desk logs a trip itself
  branch_id uuid references public.branches(id) on delete set null,
  purpose text not null check (length(btrim(purpose)) between 3 and 300),
  from_place text not null check (length(btrim(from_place)) between 2 and 200),
  to_place text not null check (length(btrim(to_place)) between 2 and 200),
  depart_at timestamptz not null, return_at timestamptz, check (return_at is null or return_at > depart_at),
  passengers int not null default 1 check (passengers between 1 and 60),
  need_driver boolean not null default true,
  status text not null default 'requested' check (status in ('requested','approved','rejected','assigned','started','done','cancelled')),
  decided_by uuid, decided_name text, decided_at timestamptz, decide_note text check (decide_note is null or length(decide_note) <= 300),
  vehicle_id uuid references public.vehicles(id) on delete set null,
  driver_id uuid references public.employees(id) on delete set null,
  start_km int check (start_km is null or start_km >= 0), end_km int check (end_km is null or end_km >= 0),
  check (end_km is null or start_km is null or end_km >= start_km),
  started_at timestamptz, ended_at timestamptz, end_note text check (end_note is null or length(end_note) <= 500),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, no)
);
create index if not exists fleet_trips_co on public.fleet_trips(company_id, depart_at desc);
create index if not exists fleet_trips_vehicle on public.fleet_trips(vehicle_id, depart_at);
create index if not exists fleet_trips_driver on public.fleet_trips(driver_id, depart_at);
create index if not exists fleet_trips_req on public.fleet_trips(requested_by);
create index if not exists fleet_trips_branch_id_fk on public.fleet_trips(branch_id);
-- the end of a trip's window for overlap checks (4 hours when no return time is given)
create or replace function public.fleet_trip_end_at(t public.fleet_trips) returns timestamptz language sql stable set search_path = public as $$
  select coalesce(t.ended_at, t.return_at, t.depart_at + interval '4 hours') $$;
create or replace function public.fleet_trip_ok(t public.fleet_trips) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.fleet_desk(t.company_id) and (t.branch_id is null or public.branch_ok(t.company_id, t.branch_id)), false) $$;

create or replace function public.fleet_trip_request(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); e public.employees; d timestamptz := nullif(p->>'depart', '')::timestamptz; r timestamptz := nullif(p->>'return', '')::timestamptz; v uuid;
begin
  if me is null then raise exception 'الطلب من حساب موظف' using errcode = '42501'; end if;
  select * into e from public.employees where id = me;
  if d is null or d < now() - interval '1 hour' then raise exception 'اختر وقت الانطلاق (ليس في الماضي)'; end if;
  if r is not null and r <= d then raise exception 'وقت العودة بعد الانطلاق'; end if;
  insert into public.fleet_trips(company_id, no, requested_by, branch_id, purpose, from_place, to_place, depart_at, return_at, passengers, need_driver)
  values (p_company, public.next_doc_no(p_company, 'TRP-' || to_char(public.riyadh_today(), 'YYYY')), me, e.branch_id, btrim(coalesce(p->>'purpose', '')), btrim(coalesce(p->>'from', '')),
    btrim(coalesce(p->>'to', '')), d, r, coalesce(nullif(p->>'passengers', '')::int, 1), coalesce((p->>'driver')::boolean, true)) returning id into v;
  return v;
end $$;
create or replace function public.fleet_trip_decide(p_id uuid, p_ok boolean, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare t public.fleet_trips;
begin
  select * into t from public.fleet_trips where id = p_id for update;
  if not found or not public.fleet_trip_ok(t) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t.status <> 'requested' then raise exception 'الطلب ليس بانتظار القرار'; end if;
  if t.requested_by is not null and t.requested_by = public.my_employee(t.company_id) and not coalesce(public.sole_owner_ok(t.company_id, array['owner','admin','hr','finance']), false) then
    raise exception 'لا يعتمد الموظف طلبه بنفسه' using errcode = '42501'; end if;
  if not coalesce(p_ok, false) and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  update public.fleet_trips set status = case when coalesce(p_ok, false) then 'approved' else 'rejected' end, decided_by = (select auth.uid()), decided_name = public.signer_name(t.company_id),
    decided_at = now(), decide_note = public.c19_txt(p_note, 300) where id = t.id;
end $$;
-- a vehicle and a driver for the trip's time: both free, the vehicle active and not in someone's custody, the driver with a valid licence
create or replace function public.fleet_trip_assign(p_id uuid, p_vehicle uuid, p_driver uuid) returns void language plpgsql security definer set search_path = public as $$
declare t public.fleet_trips; v public.vehicles; dr uuid; lic public.employee_documents; e2 timestamptz; h public.vehicle_handovers;
begin
  select * into t from public.fleet_trips where id = p_id for update;
  if not found or not public.fleet_trip_ok(t) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t.status not in ('approved','assigned') then raise exception 'الرحلة ليست معتمدة'; end if;
  select * into v from public.vehicles where id = p_vehicle and company_id = t.company_id and active;
  if not found then raise exception 'السيارة غير موجودة'; end if;
  dr := coalesce(p_driver, case when not t.need_driver then t.requested_by end);
  if dr is null then raise exception 'اختر السائق'; end if;
  if not exists(select 1 from public.employees where id = dr and company_id = t.company_id and (end_date is null or end_date >= (t.depart_at at time zone 'Asia/Riyadh')::date))
     or not coalesce(public.emp_branch_ok(t.company_id, dr), false) then raise exception 'السائق غير موجود'; end if;
  lic := public.driver_licence(dr);
  if lic.id is null or lic.expiry_date is null or lic.expiry_date < (public.fleet_trip_end_at(t) at time zone 'Asia/Riyadh')::date then raise exception 'رخصة قيادة السائق غير سارية في موعد الرحلة'; end if;
  select * into h from public.vehicle_handovers where vehicle_id = v.id and in_at is null;
  if h.id is not null and h.employee_id <> dr then raise exception 'السيارة في عهدة موظف آخر: استلمها أولا'; end if;
  e2 := public.fleet_trip_end_at(t);
  if exists(select 1 from public.fleet_trips o where o.id <> t.id and o.vehicle_id = v.id and o.status in ('assigned','started') and o.depart_at < e2 and public.fleet_trip_end_at(o) > t.depart_at) then
    raise exception 'السيارة محجوزة لرحلة أخرى في هذا الوقت'; end if;
  if exists(select 1 from public.fleet_trips o where o.id <> t.id and o.driver_id = dr and o.status in ('assigned','started') and o.depart_at < e2 and public.fleet_trip_end_at(o) > t.depart_at) then
    raise exception 'السائق مشغول برحلة أخرى في هذا الوقت'; end if;
  update public.fleet_trips set vehicle_id = v.id, driver_id = dr, status = 'assigned' where id = t.id;
end $$;
-- the desk logs a trip that was not requested (a delivery, an errand): assigned, or done when the odometer at the end is given
create or replace function public.fleet_trip_log(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid; t public.fleet_trips; d timestamptz := nullif(p->>'depart', '')::timestamptz; sk int := nullif(p->>'start_km', '')::int; ek int := nullif(p->>'end_km', '')::int; vo int;
begin
  if not public.fleet_desk(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if d is null then raise exception 'اختر وقت الانطلاق'; end if;
  insert into public.fleet_trips(company_id, no, branch_id, purpose, from_place, to_place, depart_at, return_at, passengers, need_driver, status, decided_by, decided_name, decided_at)
  values (p_company, public.next_doc_no(p_company, 'TRP-' || to_char(public.riyadh_today(), 'YYYY')), nullif(p->>'branch', '')::uuid, btrim(coalesce(p->>'purpose', '')), btrim(coalesce(p->>'from', '')),
    btrim(coalesce(p->>'to', '')), d, nullif(p->>'return', '')::timestamptz, coalesce(nullif(p->>'passengers', '')::int, 1), true, 'approved', (select auth.uid()), public.signer_name(p_company), now())
  returning id into v;
  select * into t from public.fleet_trips where id = v;
  if t.branch_id is not null and not (exists(select 1 from public.branches where id = t.branch_id and company_id = p_company) and coalesce(public.branch_ok(p_company, t.branch_id), false)) then raise exception 'الفرع غير متاح'; end if;
  perform public.fleet_trip_assign(v, nullif(p->>'vehicle', '')::uuid, nullif(p->>'driver', '')::uuid);
  if sk is not null then
    select odometer into vo from public.vehicles where id = nullif(p->>'vehicle', '')::uuid;
    if ek is not null and ek < sk then raise exception 'قراءة العداد عند العودة أقل من قراءة الانطلاق'; end if;
    update public.fleet_trips set start_km = sk, started_at = d, end_km = ek, ended_at = case when ek is not null then coalesce(return_at, d) end,
      status = case when ek is not null then 'done' else 'started' end where id = v;
    update public.vehicles set odometer = greatest(coalesce(odometer, 0), coalesce(ek, sk)) where id = nullif(p->>'vehicle', '')::uuid;
  end if;
  return v;
end $$;
create or replace function public.fleet_trip_start(p_id uuid, p_km int) returns void language plpgsql security definer set search_path = public as $$
declare t public.fleet_trips; vo int;
begin
  select * into t from public.fleet_trips where id = p_id for update;
  if not found or not (public.fleet_trip_ok(t) or coalesce(t.driver_id in (select public.my_emp_ids()), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t.status <> 'assigned' then raise exception 'الرحلة ليست جاهزة للانطلاق'; end if;
  if p_km is null or p_km < 0 then raise exception 'أدخل قراءة العداد'; end if;
  select odometer into vo from public.vehicles where id = t.vehicle_id;
  if vo is not null and p_km < vo then raise exception 'قراءة العداد أقل من آخر قراءة للسيارة (%)', vo; end if;
  update public.fleet_trips set status = 'started', start_km = p_km, started_at = now() where id = t.id;
  update public.vehicles set odometer = greatest(coalesce(odometer, 0), p_km) where id = t.vehicle_id;
end $$;
create or replace function public.fleet_trip_end(p_id uuid, p_km int, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare t public.fleet_trips;
begin
  select * into t from public.fleet_trips where id = p_id for update;
  if not found or not (public.fleet_trip_ok(t) or coalesce(t.driver_id in (select public.my_emp_ids()), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t.status <> 'started' then raise exception 'الرحلة لم تبدأ'; end if;
  if p_km is null or p_km < coalesce(t.start_km, 0) then raise exception 'قراءة العداد عند العودة أقل من قراءة الانطلاق (%)', t.start_km; end if;
  if p_km - coalesce(t.start_km, p_km) > 5000 then raise exception 'المسافة أكثر من 5000 كم: راجع القراءة'; end if;
  update public.fleet_trips set status = 'done', end_km = p_km, ended_at = now(), end_note = public.c19_txt(p_note, 500) where id = t.id;
  update public.vehicles set odometer = greatest(coalesce(odometer, 0), p_km) where id = t.vehicle_id;
end $$;
create or replace function public.fleet_trip_cancel(p_id uuid, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare t public.fleet_trips;
begin
  select * into t from public.fleet_trips where id = p_id for update;
  if not found or not (public.fleet_trip_ok(t) or coalesce(t.requested_by in (select public.my_emp_ids()), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t.status not in ('requested','approved','assigned') then raise exception 'لا تُلغى الرحلة بعد انطلاقها'; end if;
  update public.fleet_trips set status = 'cancelled', decide_note = coalesce(public.c19_txt(p_note, 300), decide_note) where id = t.id;
end $$;
-- the board: trips of the days, the vehicles and the drivers with a valid licence
create or replace function public.fleet_schedule(p_company uuid, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.fleet_desk(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_to < p_from or p_to - p_from > 62 then raise exception 'الفترة حتى 62 يوما'; end if;
  return jsonb_build_object(
    'trips', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'no', t.no, 'status', t.status, 'depart', t.depart_at, 'end', public.fleet_trip_end_at(t), 'purpose', t.purpose,
        'from', t.from_place, 'to', t.to_place, 'vehicle', t.vehicle_id, 'plate', v.plate, 'driver', t.driver_id, 'driver_name', d.full_name, 'by', r.full_name, 'passengers', t.passengers,
        'need_driver', t.need_driver, 'start_km', t.start_km, 'end_km', t.end_km) order by t.depart_at)
      from public.fleet_trips t left join public.vehicles v on v.id = t.vehicle_id left join public.employees d on d.id = t.driver_id left join public.employees r on r.id = t.requested_by
     where t.company_id = p_company and (t.depart_at at time zone 'Asia/Riyadh')::date <= p_to and (public.fleet_trip_end_at(t) at time zone 'Asia/Riyadh')::date >= p_from
       and t.status not in ('rejected','cancelled') and (t.branch_id is null or coalesce(public.branch_ok(p_company, t.branch_id), false))), '[]'),
    'vehicles', coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'plate', v.plate, 'make', v.make, 'model', v.model, 'odometer', v.odometer,
        'held_by', (select e.full_name from public.vehicle_handovers h join public.employees e on e.id = h.employee_id where h.vehicle_id = v.id and h.in_at is null limit 1)) order by v.plate)
      from public.vehicles v where v.company_id = p_company and v.active), '[]'),
    'drivers', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'name', e.full_name, 'expiry', (public.driver_licence(e.id)).expiry_date) order by e.full_name)
      from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= public.riyadh_today())
       and coalesce((public.driver_licence(e.id)).expiry_date >= public.riyadh_today(), false) and coalesce(public.emp_branch_ok(p_company, e.id), false)), '[]'));
end $$;
-- my requests and the trips I drive, with the vehicle's plate (an employee does not read the vehicles table)
create or replace function public.my_trips(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(to_jsonb(t) || jsonb_build_object('plate', v.plate, 'driver_name', d.full_name, 'mine', t.requested_by = public.my_employee(p_company),
      'driving', t.driver_id = public.my_employee(p_company)) order by t.depart_at desc), '[]')
    from public.fleet_trips t left join public.vehicles v on v.id = t.vehicle_id left join public.employees d on d.id = t.driver_id
   where t.company_id = p_company and public.my_employee(p_company) is not null
     and (t.requested_by = public.my_employee(p_company) or (t.driver_id = public.my_employee(p_company) and t.status in ('assigned','started','done')))
     and t.depart_at > now() - interval '120 days' $$;
-- who drove the vehicle at a moment: a trip, else the custody handover, else the vehicle's driver
create or replace function public.fleet_who_drove(p_vehicle uuid, p_at timestamptz) returns uuid language sql stable security definer set search_path = public as $$
  select coalesce(
    (select t.driver_id from public.fleet_trips t where t.vehicle_id = p_vehicle and t.status in ('assigned','started','done') and t.driver_id is not null
        and coalesce(t.started_at, t.depart_at) <= p_at and public.fleet_trip_end_at(t) >= p_at order by t.depart_at desc limit 1),
    (select h.employee_id from public.vehicle_handovers h where h.vehicle_id = p_vehicle and h.out_at <= p_at and (h.in_at is null or h.in_at >= p_at) order by h.out_at desc limit 1),
    (select v.driver_id from public.vehicles v where v.id = p_vehicle)) $$;

-- ================= 6. traffic fines =================
create table if not exists public.fleet_fines (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  vehicle_id uuid not null references public.vehicles(id),
  no text not null,
  violation_no text check (violation_no is null or length(violation_no) <= 40),
  violated_at timestamptz not null,
  kind text not null check (length(btrim(kind)) between 2 and 200),
  place text check (place is null or length(place) <= 200),
  amount numeric(12,2) not null check (amount > 0),
  due_date date,
  emp_id uuid references public.employees(id) on delete set null,           -- who drove at that time (suggested, the desk confirms)
  bearer text check (bearer in ('company','employee')),
  decided_by uuid, decided_name text, decided_at timestamptz, decide_note text check (decide_note is null or length(decide_note) <= 500),
  emp_answer text check (emp_answer in ('agreed','objected')), emp_answer_at timestamptz, emp_note text check (emp_note is null or length(emp_note) <= 500),
  inst int check (inst is null or inst between 1 and 120),
  loan_request uuid references public.requests(id) on delete set null,     -- the instalments from pay (emp_loan_create)
  paid_on date, paid_from text check (paid_from in ('1110','1120')), paid_log uuid references public.vehicle_logs(id) on delete set null,
  status text not null default 'open' check (status in ('open','decided','void')),
  void_reason text check (void_reason is null or length(void_reason) <= 300),
  by_name text, created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, no)
);
create index if not exists fleet_fines_co on public.fleet_fines(company_id, violated_at desc);
create index if not exists fleet_fines_vehicle on public.fleet_fines(vehicle_id);
create index if not exists fleet_fines_emp on public.fleet_fines(emp_id);
create index if not exists fleet_fines_loan_request_fk on public.fleet_fines(loan_request);
create index if not exists fleet_fines_paid_log_fk on public.fleet_fines(paid_log);
create unique index if not exists fleet_fines_vno on public.fleet_fines(company_id, violation_no) where violation_no is not null and status <> 'void';

create or replace function public.fleet_fine_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; vh uuid := nullif(p->>'vehicle', '')::uuid; at_ timestamptz := nullif(p->>'at', '')::timestamptz; em uuid := nullif(p->>'emp', '')::uuid; f public.fleet_fines;
begin
  if not public.fleet_desk(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if vh is null or not exists(select 1 from public.vehicles where id = vh and company_id = p_company) then raise exception 'السيارة غير موجودة'; end if;
  if at_ is null or at_ > now() then raise exception 'أدخل وقت المخالفة (ليس في المستقبل)'; end if;
  if coalesce(nullif(p->>'amount', '')::numeric, 0) <= 0 then raise exception 'أدخل مبلغ المخالفة'; end if;
  if em is not null and not exists(select 1 from public.employees where id = em and company_id = p_company) then raise exception 'الموظف غير موجود'; end if;
  em := coalesce(em, public.fleet_who_drove(vh, at_));
  if v is null then
    insert into public.fleet_fines(company_id, vehicle_id, no, violation_no, violated_at, kind, place, amount, due_date, emp_id, by_name)
    values (p_company, vh, public.next_doc_no(p_company, 'TFN-' || to_char(public.riyadh_today(), 'YYYY')), public.c19_txt(p->>'vno', 40), at_, btrim(coalesce(p->>'kind', '')),
      public.c19_txt(p->>'place', 200), round((p->>'amount')::numeric, 2), nullif(p->>'due', '')::date, em, public.signer_name(p_company)) returning id into v;
  else
    select * into f from public.fleet_fines where id = v and company_id = p_company for update;
    if not found then raise exception 'المخالفة غير موجودة' using errcode = 'P0002'; end if;
    if f.status <> 'open' then raise exception 'صدر قرار في المخالفة: لا تُعدّل'; end if;
    update public.fleet_fines set vehicle_id = vh, violation_no = public.c19_txt(p->>'vno', 40), violated_at = at_, kind = btrim(coalesce(p->>'kind', '')), place = public.c19_txt(p->>'place', 200),
      amount = round((p->>'amount')::numeric, 2), due_date = nullif(p->>'due', '')::date, emp_id = em where id = v;
  end if;
  return v;
exception when unique_violation then raise exception 'رقم المخالفة مسجل من قبل';
end $$;
-- who bears it: the company, or the employee (who must then agree in writing, Art. 92); after an objection the desk may move it to the company
create or replace function public.fleet_fine_decide(p_id uuid, p_bearer text, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare f public.fleet_fines;
begin
  select * into f from public.fleet_fines where id = p_id for update;
  if not found or not public.fleet_desk(f.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_bearer not in ('company','employee') then raise exception 'اختر من يتحمل المخالفة'; end if;
  if not (f.status = 'open' or (f.status = 'decided' and f.bearer = 'employee' and f.emp_answer = 'objected' and p_bearer = 'company')) then raise exception 'صدر القرار من قبل'; end if;
  if p_bearer = 'employee' and f.emp_id is null then raise exception 'حدد الموظف الذي كان يقود'; end if;
  if f.emp_id is not null and f.emp_id = public.my_employee(f.company_id) and not coalesce(public.sole_owner_ok(f.company_id, array['owner','admin','hr','finance']), false) then
    raise exception 'لا يقرر الموظف في مخالفة منسوبة إليه' using errcode = '42501'; end if;
  if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب القرار'; end if;
  update public.fleet_fines set status = 'decided', bearer = p_bearer, decided_by = (select auth.uid()), decided_name = public.signer_name(f.company_id), decided_at = now(),
    decide_note = left(btrim(p_note), 500) where id = f.id;
end $$;
-- the employee answers in Waad: his written agreement with the number of monthly instalments, or his objection
create or replace function public.fleet_fine_answer(p_id uuid, p_agree boolean, p_inst int, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare f public.fleet_fines;
begin
  select * into f from public.fleet_fines where id = p_id for update;
  if not found or f.emp_id is null or not coalesce(f.emp_id in (select public.my_emp_ids()), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if f.status <> 'decided' or f.bearer <> 'employee' or f.emp_answer is not null then raise exception 'لا يوجد ما ينتظر ردك'; end if;
  if coalesce(p_agree, false) then
    if coalesce(p_inst, 1) not between 1 and 120 then raise exception 'عدد الأقساط من 1 إلى 120'; end if;
    update public.fleet_fines set emp_answer = 'agreed', emp_answer_at = now(), inst = coalesce(p_inst, 1), emp_note = public.c19_txt(p_note, 500) where id = f.id;
  else
    if length(btrim(coalesce(p_note, ''))) < 5 then raise exception 'اكتب سبب اعتراضك'; end if;
    update public.fleet_fines set emp_answer = 'objected', emp_answer_at = now(), emp_note = left(btrim(p_note), 500) where id = f.id;
  end if;
end $$;
-- HR turns an agreed fine into instalments from pay (the loan path: finance approves, payroll deducts)
create or replace function public.fleet_fine_deduct(p_id uuid) returns uuid language plpgsql security definer set search_path = public as $$
declare f public.fleet_fines; r uuid;
begin
  select * into f from public.fleet_fines where id = p_id for update;
  if not found or not coalesce(public.hr4_can(f.company_id) and public.hr4_emp_ok(f.company_id, f.emp_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if f.status <> 'decided' or f.bearer <> 'employee' or f.emp_answer is distinct from 'agreed' then raise exception 'لم يوافق الموظف كتابيا على تحمل المخالفة'; end if;
  if f.loan_request is not null then raise exception 'حُوّلت للخصم من قبل'; end if;
  r := public.emp_loan_create(f.emp_id, 'other', f.amount, coalesce(f.inst, 1), (f.emp_answer_at at time zone 'Asia/Riyadh')::date,
    'مخالفة مرورية ' || f.no || coalesce(' رقم ' || f.violation_no, '') || ' (موافقة الموظف في وعد)');
  update public.fleet_fines set loan_request = r where id = f.id;
  return r;
end $$;
-- a fine the company bears is paid as a vehicle cost (posted Dr 5240 by vehicle_logs_post when the books are on)
create or replace function public.fleet_fine_pay(p_id uuid, p_from text, p_day date) returns uuid language plpgsql security definer set search_path = public as $$
declare f public.fleet_fines; v public.vehicles; lg uuid;
begin
  select * into f from public.fleet_fines where id = p_id for update;
  if not found or not public.fleet_desk(f.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if f.status <> 'decided' or f.bearer <> 'company' then raise exception 'تسدد هنا المخالفة التي تتحملها المنشأة؛ مخالفة الموظف تُسدد عند صرف القسط في المالية'; end if;
  if f.paid_on is not null then raise exception 'مسددة من قبل'; end if;
  if coalesce(p_from, '1120') not in ('1110','1120') then raise exception 'اختر الصندوق أو البنك'; end if;
  if coalesce(p_day, public.riyadh_today()) > public.riyadh_today() then raise exception 'تاريخ السداد في المستقبل'; end if;
  select * into v from public.vehicles where id = f.vehicle_id;
  insert into public.vehicle_logs(company_id, vehicle_id, kind, day, amount, driver_id, note, paid_from)
  values (f.company_id, f.vehicle_id, 'other', coalesce(p_day, public.riyadh_today()), f.amount, f.emp_id, left('مخالفة مرورية ' || f.no || coalesce(' ' || f.violation_no, ''), 300), coalesce(p_from, '1120')) returning id into lg;
  update public.fleet_fines set paid_on = coalesce(p_day, public.riyadh_today()), paid_from = coalesce(p_from, '1120'), paid_log = lg where id = f.id;
  return lg;
end $$;
create or replace function public.fleet_fine_void(p_id uuid, p_reason text) returns void language plpgsql security definer set search_path = public as $$
declare f public.fleet_fines;
begin
  select * into f from public.fleet_fines where id = p_id for update;
  if not found or not public.fleet_desk(f.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if f.status = 'void' then raise exception 'ملغاة من قبل'; end if;
  if f.loan_request is not null or f.paid_log is not null then raise exception 'سُددت أو حُوّلت للخصم: لا تُلغى'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب الإلغاء'; end if;
  update public.fleet_fines set status = 'void', void_reason = left(btrim(p_reason), 300) where id = f.id;
end $$;

-- ================= 7. accidents and insurance claims =================
create table if not exists public.fleet_accidents (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  vehicle_id uuid not null references public.vehicles(id),
  no text not null,
  happened_at timestamptz not null,
  place text check (place is null or length(place) <= 200),
  emp_id uuid references public.employees(id) on delete set null,
  description text not null check (length(btrim(description)) between 5 and 2000),
  injuries boolean not null default false,
  report_no text check (report_no is null or length(report_no) <= 60),         -- typed from the Najm / traffic report: no link to them
  fault text not null default 'unknown' check (fault in ('unknown','ours','other','shared','none')),
  fault_pct int check (fault_pct is null or fault_pct between 0 and 100),
  damage_est numeric(12,2) check (damage_est is null or damage_est >= 0),
  insurer text check (insurer is null or length(insurer) <= 120), policy_no text check (policy_no is null or length(policy_no) <= 60),
  claim_no text check (claim_no is null or length(claim_no) <= 60),
  claim_status text not null default 'none' check (claim_status in ('none','filed','approved','rejected','paid')),
  claim_amount numeric(12,2) check (claim_amount is null or claim_amount >= 0),
  approved_amount numeric(12,2) check (approved_amount is null or approved_amount >= 0),
  paid_amount numeric(12,2) check (paid_amount is null or paid_amount >= 0),
  deductible numeric(12,2) check (deductible is null or deductible >= 0),
  claim_note text check (claim_note is null or length(claim_note) <= 500),
  repair_order uuid references public.maint_orders(id) on delete set null,
  status text not null default 'open' check (status in ('open','closed','void')),
  close_note text check (close_note is null or length(close_note) <= 500),
  by_name text, created_by uuid default auth.uid(), created_at timestamptz not null default now(), updated_at timestamptz,
  unique (company_id, no)
);
create index if not exists fleet_acc_co on public.fleet_accidents(company_id, happened_at desc);
create index if not exists fleet_acc_vehicle on public.fleet_accidents(vehicle_id);
create index if not exists fleet_acc_emp on public.fleet_accidents(emp_id);
create index if not exists fleet_acc_repair_order_fk on public.fleet_accidents(repair_order);
create table if not exists public.fleet_files (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  fine_id uuid references public.fleet_fines(id) on delete cascade,
  accident_id uuid references public.fleet_accidents(id) on delete cascade,
  file_name text not null check (length(file_name) between 1 and 150), mime text not null default 'application/octet-stream',
  data text not null, size int not null default 0, path text,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  check (num_nonnulls(fine_id, accident_id) = 1)
);
create index if not exists fleet_files_co on public.fleet_files(company_id);
create index if not exists fleet_files_fine on public.fleet_files(fine_id);
create index if not exists fleet_files_acc on public.fleet_files(accident_id);

create or replace function public.fleet_acc_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; vh uuid := nullif(p->>'vehicle', '')::uuid; at_ timestamptz := nullif(p->>'at', '')::timestamptz; em uuid := nullif(p->>'emp', '')::uuid; a public.fleet_accidents;
begin
  if not public.fleet_desk(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if vh is null or not exists(select 1 from public.vehicles where id = vh and company_id = p_company) then raise exception 'السيارة غير موجودة'; end if;
  if at_ is null or at_ > now() then raise exception 'أدخل وقت الحادث (ليس في المستقبل)'; end if;
  if em is not null and not exists(select 1 from public.employees where id = em and company_id = p_company) then raise exception 'الموظف غير موجود'; end if;
  if p->>'fault' is not null and p->>'fault' not in ('unknown','ours','other','shared','none') then raise exception 'نسبة الخطأ غير معروفة'; end if;
  em := coalesce(em, public.fleet_who_drove(vh, at_));
  if v is null then
    insert into public.fleet_accidents(company_id, vehicle_id, no, happened_at, place, emp_id, description, injuries, report_no, fault, fault_pct, damage_est, insurer, policy_no, by_name)
    values (p_company, vh, public.next_doc_no(p_company, 'ACC-' || to_char(public.riyadh_today(), 'YYYY')), at_, public.c19_txt(p->>'place', 200), em, btrim(coalesce(p->>'description', '')),
      coalesce((p->>'injuries')::boolean, false), public.c19_txt(p->>'report_no', 60), coalesce(nullif(p->>'fault', ''), 'unknown'), nullif(p->>'fault_pct', '')::int, nullif(p->>'damage', '')::numeric,
      public.c19_txt(p->>'insurer', 120), public.c19_txt(p->>'policy_no', 60), public.signer_name(p_company)) returning id into v;
  else
    select * into a from public.fleet_accidents where id = v and company_id = p_company for update;
    if not found then raise exception 'الحادث غير موجود' using errcode = 'P0002'; end if;
    if a.status <> 'open' then raise exception 'الحادث مغلق'; end if;
    update public.fleet_accidents set vehicle_id = vh, happened_at = at_, place = public.c19_txt(p->>'place', 200), emp_id = em, description = btrim(coalesce(p->>'description', '')),
      injuries = coalesce((p->>'injuries')::boolean, false), report_no = public.c19_txt(p->>'report_no', 60), fault = coalesce(nullif(p->>'fault', ''), 'unknown'), fault_pct = nullif(p->>'fault_pct', '')::int,
      damage_est = nullif(p->>'damage', '')::numeric, insurer = public.c19_txt(p->>'insurer', 120), policy_no = public.c19_txt(p->>'policy_no', 60), updated_at = now() where id = v;
  end if;
  return v;
end $$;
-- the insurance claim moves forward one stage at a time: none → filed → approved | rejected; approved → paid
create or replace function public.fleet_acc_claim(p_id uuid, p_to text, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare a public.fleet_accidents;
begin
  select * into a from public.fleet_accidents where id = p_id for update;
  if not found or not public.fleet_desk(a.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if a.status <> 'open' then raise exception 'الحادث مغلق'; end if;
  if p_to = 'filed' and a.claim_status = 'none' then
    if public.c19_txt(p->>'claim_no', 60) is null or coalesce(nullif(p->>'amount', '')::numeric, 0) <= 0 then raise exception 'أدخل رقم المطالبة ومبلغها'; end if;
    update public.fleet_accidents set claim_status = 'filed', claim_no = public.c19_txt(p->>'claim_no', 60), claim_amount = round((p->>'amount')::numeric, 2),
      insurer = coalesce(public.c19_txt(p->>'insurer', 120), insurer), policy_no = coalesce(public.c19_txt(p->>'policy_no', 60), policy_no), claim_note = public.c19_txt(p->>'note', 500), updated_at = now() where id = a.id;
  elsif p_to = 'approved' and a.claim_status = 'filed' then
    if coalesce(nullif(p->>'amount', '')::numeric, -1) < 0 then raise exception 'أدخل المبلغ المعتمد من شركة التأمين'; end if;
    update public.fleet_accidents set claim_status = 'approved', approved_amount = round((p->>'amount')::numeric, 2), deductible = nullif(p->>'deductible', '')::numeric,
      claim_note = coalesce(public.c19_txt(p->>'note', 500), claim_note), updated_at = now() where id = a.id;
  elsif p_to = 'rejected' and a.claim_status = 'filed' then
    if public.c19_txt(p->>'note', 500) is null then raise exception 'اكتب سبب رفض المطالبة'; end if;
    update public.fleet_accidents set claim_status = 'rejected', claim_note = public.c19_txt(p->>'note', 500), updated_at = now() where id = a.id;
  elsif p_to = 'paid' and a.claim_status = 'approved' then
    if coalesce(nullif(p->>'amount', '')::numeric, 0) <= 0 then raise exception 'أدخل المبلغ المستلم'; end if;
    update public.fleet_accidents set claim_status = 'paid', paid_amount = round((p->>'amount')::numeric, 2), claim_note = coalesce(public.c19_txt(p->>'note', 500), claim_note), updated_at = now() where id = a.id;
  else raise exception 'خطوة غير متاحة في هذه المرحلة'; end if;
end $$;
-- a corrective repair order for the vehicle (0308 maintenance: technician and spare parts from stock there)
create or replace function public.fleet_acc_repair(p_id uuid) returns uuid language plpgsql security definer set search_path = public as $$
declare a public.fleet_accidents; v public.vehicles; o uuid;
begin
  select * into a from public.fleet_accidents where id = p_id for update;
  if not found or not public.fleet_desk(a.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not coalesce(public.maint_can(a.company_id), false) then raise exception 'أمر الإصلاح يفتحه مسؤول الصيانة' using errcode = '42501'; end if;
  if a.status <> 'open' then raise exception 'الحادث مغلق'; end if;
  if a.repair_order is not null then raise exception 'فُتح أمر إصلاح من قبل'; end if;
  select * into v from public.vehicles where id = a.vehicle_id;
  o := public.maint_order_save(a.company_id, null, jsonb_build_object('kind', 'corrective', 'vehicle', a.vehicle_id, 'priority', 'high',
    'title', left('إصلاح بعد الحادث ' || a.no || ' — ' || v.plate, 200), 'description', left(a.description, 2000)));
  update public.fleet_accidents set repair_order = o, updated_at = now() where id = a.id;
  return o;
end $$;
create or replace function public.fleet_acc_step(p_id uuid, p_to text, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare a public.fleet_accidents;
begin
  select * into a from public.fleet_accidents where id = p_id for update;
  if not found or not public.fleet_desk(a.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if a.status <> 'open' then raise exception 'الحادث مغلق'; end if;
  if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب ملاحظة الإغلاق أو سبب الإلغاء'; end if;
  if p_to = 'closed' then
    if a.claim_status = 'filed' then raise exception 'المطالبة لدى شركة التأمين لم يُبت فيها'; end if;
    update public.fleet_accidents set status = 'closed', close_note = left(btrim(p_note), 500), updated_at = now() where id = a.id;
  elsif p_to = 'void' then
    if a.claim_status <> 'none' or a.repair_order is not null then raise exception 'له مطالبة أو أمر إصلاح: أغلقه بدل الإلغاء'; end if;
    update public.fleet_accidents set status = 'void', close_note = left(btrim(p_note), 500), updated_at = now() where id = a.id;
  else raise exception 'خطوة غير متاحة'; end if;
end $$;
create or replace function public.fleet_file_add(p_kind text, p_ref uuid, p_name text, p_mime text, p_data text) returns uuid language plpgsql security definer set search_path = public as $$
declare c uuid; v uuid; sz int := (length(coalesce(p_data, '')) * 3 / 4)::int;
begin
  if p_kind = 'fine' then select company_id into c from public.fleet_fines where id = p_ref and status <> 'void';
  elsif p_kind = 'accident' then select company_id into c from public.fleet_accidents where id = p_ref and status <> 'void';
  else raise exception 'نوع غير معروف'; end if;
  if c is null or not public.fleet_desk(c) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if sz < 1 or sz > 5 * 1048576 then raise exception 'حجم الملف حتى 5 ميجابايت'; end if;
  insert into public.fleet_files(company_id, fine_id, accident_id, file_name, mime, data, size)
  values (c, case when p_kind = 'fine' then p_ref end, case when p_kind = 'accident' then p_ref end, left(coalesce(nullif(btrim(p_name), ''), 'file'), 150), coalesce(nullif(p_mime, ''), 'application/octet-stream'), p_data, sz)
  returning id into v;
  return v;
end $$;
-- per vehicle over a period: trips and kilometres, fines, accidents and claims
create or replace function public.fleet_summary(p_company uuid, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.fleet_desk(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'plate', v.plate, 'make', v.make, 'model', v.model,
      'trips', (select count(*) from public.fleet_trips t where t.vehicle_id = v.id and t.status = 'done' and (t.depart_at at time zone 'Asia/Riyadh')::date between p_from and p_to),
      'km', (select coalesce(sum(t.end_km - t.start_km), 0) from public.fleet_trips t where t.vehicle_id = v.id and t.status = 'done' and (t.depart_at at time zone 'Asia/Riyadh')::date between p_from and p_to),
      'fines', (select count(*) from public.fleet_fines f where f.vehicle_id = v.id and f.status <> 'void' and (f.violated_at at time zone 'Asia/Riyadh')::date between p_from and p_to),
      'fines_amt', (select coalesce(sum(f.amount), 0) from public.fleet_fines f where f.vehicle_id = v.id and f.status <> 'void' and (f.violated_at at time zone 'Asia/Riyadh')::date between p_from and p_to),
      'fines_emp', (select coalesce(sum(f.amount), 0) from public.fleet_fines f where f.vehicle_id = v.id and f.status = 'decided' and f.bearer = 'employee' and f.emp_answer = 'agreed' and (f.violated_at at time zone 'Asia/Riyadh')::date between p_from and p_to),
      'accidents', (select count(*) from public.fleet_accidents a where a.vehicle_id = v.id and a.status <> 'void' and (a.happened_at at time zone 'Asia/Riyadh')::date between p_from and p_to),
      'claims_paid', (select coalesce(sum(a.paid_amount), 0) from public.fleet_accidents a where a.vehicle_id = v.id and a.status <> 'void' and (a.happened_at at time zone 'Asia/Riyadh')::date between p_from and p_to)) order by v.plate)
    from public.vehicles v where v.company_id = p_company), '[]');
end $$;

-- ================= 8. row rules, guards, audit, grants =================
create or replace function public.c19_keep() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    if not exists(select 1 from public.companies where id = old.company_id) then return old; end if;
    raise exception 'لا يُحذف السجل: ألغه بسبب ليبقى في السجل';
  end if;
  return new;
end $$;
do $$
declare t text; r text;
begin
  for t, r in values
    ('corr_refs', 'item_id in (select public.my_corr_ids())'),
    ('fac_sites', '(company_id in (select public.adm_cos()) or company_id in (select public.role_cos(array[''finance'']))) and (branch_id is null or company_id in (select public.unscoped_cos()) or branch_id in (select public.scoped_branch_ids()))'),
    ('fac_spaces', 'site_id in (select s.id from public.fac_sites s)'),
    ('fac_seats', 'space_id in (select x.id from public.fac_spaces x) or employee_id in (select public.my_emp_ids())'),
    ('fac_utilities', 'site_id in (select s.id from public.fac_sites s)'),
    ('fleet_trips', '((company_id in (select public.role_cos(array[''owner'',''admin'',''hr'',''finance''])) or company_id in (select public.perm_cos(''hr_cdocs''))) and (branch_id is null or company_id in (select public.unscoped_cos()) or branch_id in (select public.scoped_branch_ids()))) or requested_by in (select public.my_emp_ids()) or driver_id in (select public.my_emp_ids())'),
    ('fleet_fines', 'company_id in (select public.role_cos(array[''owner'',''admin'',''hr'',''finance''])) or company_id in (select public.perm_cos(''hr_cdocs'')) or (bearer = ''employee'' and emp_id in (select public.my_emp_ids()))'),
    ('fleet_accidents', 'company_id in (select public.role_cos(array[''owner'',''admin'',''hr'',''finance''])) or company_id in (select public.perm_cos(''hr_cdocs''))'),
    ('fleet_files', 'company_id in (select public.role_cos(array[''owner'',''admin'',''hr'',''finance''])) or company_id in (select public.perm_cos(''hr_cdocs''))') loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('create policy %I on public.%I for select using (%s)', t || '_r', t, r);
    execute format('grant select on public.%I to authenticated', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
    execute format('create trigger c19_keep before delete on public.%I for each row execute function public.c19_keep()', t);
    if t <> 'fleet_files' then
      execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t); end if;
  end loop;
end $$;
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('corr_refer','corr_ref_answer','my_corr_refs','corr_dept_report',
      'letter_revoke','fac_site_save','fac_space_save','fac_seat_set','fac_overview','my_seat','fac_util_save','fac_util_void','fac_util_report',
      'fleet_trip_request','fleet_trip_decide','fleet_trip_assign','fleet_trip_log','fleet_trip_start','fleet_trip_end','fleet_trip_cancel','fleet_schedule','my_trips',
      'fleet_fine_save','fleet_fine_decide','fleet_fine_answer','fleet_fine_deduct','fleet_fine_pay','fleet_fine_void',
      'fleet_acc_save','fleet_acc_claim','fleet_acc_repair','fleet_acc_step','fleet_file_add','fleet_summary') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('fleet_desk','fac_util_can','c19_uname','c19_txt','corr_close_track',
      'fac_site_ok','fleet_trip_end_at','fleet_trip_ok','fleet_who_drove','c19_keep') loop
    execute format('revoke all on function %s from public, anon, authenticated', f); end loop;
  -- the letter check is public (no sign-in): the token is 128 random bits printed on the paper
  revoke all on function public.doc_verify(text) from public;
  grant execute on function public.doc_verify(text) to anon, authenticated;
end $$;
-- my_corr_ids was replaced: keep its grants (0309)
revoke all on function public.my_corr_ids() from public, anon;
grant execute on function public.my_corr_ids() to authenticated;
notify pgrst, 'reload schema';
