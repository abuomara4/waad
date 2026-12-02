-- 0186 — fixes from the external security review of 2026-12-02 («مراجعة نظام وعد — الأمان والجودة»).
--  1. Staff sign-in could be taken over before HR created it: anyone knowing the company code and a coming employee number could
--     sign up <number>.<code>@staff.waad.app first, and link_staff_login linked whatever account already had that address (the
--     impostor's open session survived the password change). Now: staff_login_prepare (HR) deletes any unlinked account with that
--     address — and with it every session — and hands HR a one-time nonce; the account HR then creates proves itself with that nonce
--     (staff_login_claim, called with the new account's own token); link_staff_login links only an account claimed that way.
--  2. Storage: the whole database stops taking new files at 92% of the plan (one company or a flood of CVs can no longer fill it for
--     everyone); every company gets a files allowance (100 MB by default, the admin raises it); CVs waiting in the recruitment mailbox
--     count too; the public careers form allows 5 applications per device an hour and 300 per company a day; the mailbox reader 200 a day.
--  3. Sign-in lockouts no longer hit everyone: the overall flood limits on the company code and «نسيت كلمة المرور» now stop only a
--     device that has itself failed recently, so one attacker cannot lock all employees out.
--  4. Applicants: a retention rule for applicants left in an early stage after their opening closed, and for recruitment-mailbox CVs.
--  (Clickjacking is handled in the page itself: build.py.)

-- ================= 1. staff sign-in =================
create table if not exists public.staff_login_intents (
  email text primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  role text not null,
  nonce text not null,
  user_id uuid,
  created_by uuid default auth.uid(),
  expires_at timestamptz not null default now() + interval '10 minutes'
);
create index if not exists staff_login_intents_company_id_fk on public.staff_login_intents(company_id);
create index if not exists staff_login_intents_employee_id_fk on public.staff_login_intents(employee_id);
alter table public.staff_login_intents enable row level security;   -- no policies: only the functions below touch it
revoke all on public.staff_login_intents from anon, authenticated;

create or replace function public.staff_login_prepare(p_company uuid, p_employee uuid, p_role text default 'employee') returns text
language plpgsql security definer set search_path = public as $$
declare em text; e public.employees; old uuid; n text := encode(gen_random_bytes(16), 'hex');
begin
  if not public.can_invite(p_company, p_role) then raise exception 'غير مصرح لك بمنح دور «%»', p_role using errcode = '42501'; end if;
  select * into e from public.employees where id = p_employee and company_id = p_company;
  if not found then raise exception 'الموظف غير موجود في المنشأة'; end if;
  if e.emp_no !~ '^[A-Za-z0-9_-]{1,20}$' then raise exception 'الرقم الوظيفي يُكتب بحروف إنجليزية أو أرقام فقط ليُستخدم في الدخول'; end if;
  if exists(select 1 from public.members where company_id = p_company and employee_id = p_employee) then raise exception 'للموظف حساب دخول مسبقاً'; end if;
  em := public.staff_email(p_company, p_employee);
  select id into old from auth.users where lower(email) = em;
  if old is not null then
    if exists(select 1 from public.members where user_id = old) then raise exception 'الحساب مرتبط مسبقاً'; end if;
    -- an account nobody linked: created outside HR's screen (or left from an interrupted attempt). It goes, with its sessions.
    begin delete from auth.users where id = old;
    exception when others then raise exception 'يوجد حساب قديم بهذا الرقم تعذّر حذفه — تواصل مع وعد'; end;
  end if;
  delete from public.staff_login_intents where expires_at < now();
  insert into public.staff_login_intents(email, company_id, employee_id, role, nonce) values (em, p_company, p_employee, p_role, n)
  on conflict (email) do update set company_id = excluded.company_id, employee_id = excluded.employee_id, role = excluded.role, nonce = excluded.nonce,
    user_id = null, created_by = auth.uid(), expires_at = now() + interval '10 minutes';
  return n;
end $$;

-- called by HR's screen with the NEW account's token right after creating it: proves the account is the one HR made
create or replace function public.staff_login_claim(p_nonce text) returns void
language plpgsql security definer set search_path = public as $$
declare me text := (select lower(email) from auth.users where id = auth.uid());
begin
  if auth.uid() is null or p_nonce is null or p_nonce !~ '^[0-9a-f]{32}$' then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.staff_login_intents set user_id = auth.uid() where email = me and nonce = p_nonce and expires_at > now() and user_id is null;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
end $$;

create or replace function public.link_staff_login(p_company uuid, p_employee uuid, p_role text default 'employee') returns void
language plpgsql security definer set search_path = public as $$
declare em text; uid uuid; e public.employees; it public.staff_login_intents;
begin
  if not public.can_invite(p_company, p_role) then raise exception 'غير مصرح لك بمنح دور «%»', p_role using errcode = '42501'; end if;
  select * into e from public.employees where id = p_employee and company_id = p_company;
  if not found then raise exception 'الموظف غير موجود في المنشأة'; end if;
  if e.emp_no !~ '^[A-Za-z0-9_-]{1,20}$' then raise exception 'الرقم الوظيفي يُكتب بحروف إنجليزية أو أرقام فقط ليُستخدم في الدخول'; end if;
  if exists(select 1 from public.members where company_id = p_company and employee_id = p_employee) then raise exception 'للموظف حساب دخول مسبقاً'; end if;
  em := public.staff_email(p_company, p_employee);
  select id into uid from auth.users where lower(email) = em;
  if uid is null then raise exception 'لم يُنشأ حساب الدخول بعد'; end if;
  if exists(select 1 from public.members where user_id = uid) then raise exception 'الحساب مرتبط مسبقاً'; end if;
  -- only the account HR created in this attempt (claimed with the nonce) is linked; anything else is refused
  select * into it from public.staff_login_intents where email = em and company_id = p_company and employee_id = p_employee and user_id = uid and expires_at > now();
  if not found then raise exception 'لم يُثبت أن هذا الحساب أنشأته الموارد البشرية — أعد «إنشاء الدخول»' using errcode = '42501'; end if;
  insert into public.members(company_id, user_id, role, employee_id, must_change_password) values (p_company, uid, p_role, p_employee, true);
  delete from public.staff_login_intents where email = em;
end $$;
revoke all on function public.staff_login_prepare(uuid, uuid, text), public.staff_login_claim(text), public.link_staff_login(uuid, uuid, text) from public, anon;
grant execute on function public.staff_login_prepare(uuid, uuid, text), public.staff_login_claim(text), public.link_staff_login(uuid, uuid, text) to authenticated;

-- ================= 2. storage =================
create or replace function public.company_files_bytes(p_company uuid) returns bigint language sql stable security definer set search_path = public as $$
  select coalesce(sum(size), 0)::bigint from (select company_id, size from public.request_attachments union all select company_id, size from public.travel_files union all select company_id, size from public.candidate_files union all select company_id, size from public.contract_files union all select company_id, size from public.document_files union all select company_id, size from public.custody_files union all select company_id, size from public.company_document_files union all select company_id, size from public.vehicle_files union all select company_id, size from public.purchase_bill_files union all select company_id, size from public.supplier_inbox_files union all select company_id, size from public.agreement_files union all select company_id, size from public.archive_docs union all select company_id, size from public.project_docs
    union all select company_id, size from public.mail_applications where data is not null) f where f.company_id = p_company
$$;
revoke all on function public.company_files_bytes(uuid) from public, anon, authenticated;
create or replace function public.files_quota_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare q int; lim int;
begin
  -- the whole database first: a full plan stops every customer, so new files stop at 92%
  select db_limit_mb into lim from public.platform_settings limit 1;
  if pg_database_size(current_database()) + coalesce(new.size, 0) > coalesce(lim, 500)::bigint * 1048576 * 92 / 100 then
    raise exception 'مساحة النظام ممتلئة مؤقتا ولا تُقبل ملفات جديدة الآن. تواصل مع وعد' using errcode = '53100'; end if;
  select max_file_mb into q from public.company_subscriptions where company_id = new.company_id;
  if q is not null and public.company_files_bytes(new.company_id) + coalesce(new.size, 0) > q::bigint * 1048576 then
    raise exception 'وصلت منشأتك إلى حد مساحة الملفات (% ميجابايت). احذف ملفات لا تحتاجها أو تواصل مع وعد', q; end if;
  return new;
end $$;
revoke all on function public.files_quota_guard() from public, anon, authenticated;
drop trigger if exists files_quota on public.mail_applications;
create trigger files_quota before insert on public.mail_applications for each row execute function public.files_quota_guard();
-- a project document's size is set before the allowance is checked (triggers fire in name order)
drop trigger if exists project_docs_site on public.project_docs;
drop trigger if exists aa_project_docs_size on public.project_docs;
create trigger aa_project_docs_size before insert on public.project_docs for each row execute function public.project_site_guard();
-- every company has an allowance: 100 MB for new ones; a company already above it keeps what it has + 50 MB (the admin raises it)
alter table public.company_subscriptions alter column max_file_mb set default 100;
update public.company_subscriptions s set max_file_mb = greatest(100, (public.company_files_bytes(s.company_id) / 1048576)::int + 50) where max_file_mb is null;

-- the public careers form: 5 applications per device an hour, 300 per company a day (and still 60 an hour)
create table if not exists public.careers_hits (ip text not null, at timestamptz not null default now());
create index if not exists careers_hits_ip_at on public.careers_hits(ip, at);
alter table public.careers_hits enable row level security;
revoke all on public.careers_hits from anon, authenticated;
create or replace function public.careers_apply(p_token text, p_opening uuid, p_name text, p_phone text, p_email text, p_note text,
  p_file_name text default null, p_mime text default null, p_data text default null) returns void
language plpgsql security definer set search_path = public as $$
declare c public.companies; o public.job_openings; cid uuid; ph text := regexp_replace(coalesce(p_phone, ''), '[\s-]', '', 'g');
  hdr text := nullif(current_setting('request.headers', true), ''); v_ip text;
begin
  begin v_ip := nullif(trim(coalesce(hdr::json ->> 'cf-connecting-ip', hdr::json ->> 'x-real-ip', split_part(hdr::json ->> 'x-forwarded-for', ',', 1))), ''); exception when others then v_ip := null; end;
  v_ip := coalesce(v_ip, 'unknown');
  if (select count(*) from public.careers_hits where ip = v_ip and at > now() - interval '1 hour') >= 5 then raise exception 'طلبات كثيرة من هذا الجهاز، حاول بعد ساعة'; end if;
  delete from public.careers_hits where at < now() - interval '1 day';
  insert into public.careers_hits(ip) values (v_ip);
  if p_token is null or p_token !~ '^[0-9a-f]{32}$' then raise exception 'الرابط غير صالح'; end if;
  select * into c from public.companies where careers_token = p_token;
  select * into o from public.job_openings where id = p_opening and company_id = c.id and public and status = 'open';
  if c.id is null or o.id is null then raise exception 'الوظيفة غير متاحة'; end if;
  if length(btrim(coalesce(p_name, ''))) < 3 or length(p_name) > 120 then raise exception 'اكتب اسمك الكامل'; end if;
  if ph !~ '^(05[0-9]{8}|\+9665[0-9]{8}|\+?[0-9]{8,15})$' then raise exception 'رقم الجوال غير صحيح'; end if;
  if p_email is not null and p_email <> '' and p_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'البريد الإلكتروني غير صحيح'; end if;
  if p_data is not null and (length(p_data) > 4200000 or coalesce(p_mime, '') not in ('application/pdf', 'image/jpeg', 'image/png',
       'application/msword', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document')) then raise exception 'السيرة الذاتية PDF أو Word أو صورة، حتى 3 ميجابايت'; end if;
  if exists(select 1 from public.candidates where opening_id = o.id and phone = ph) then raise exception 'سبق أن تقدّمت لهذه الوظيفة بهذا الجوال'; end if;
  if (select count(*) from public.candidates where company_id = c.id and source = 'careers' and created_at > now() - interval '1 hour') >= 60
     or (select count(*) from public.candidates where company_id = c.id and source = 'careers' and created_at > now() - interval '1 day') >= 300 then
    raise exception 'طلبات كثيرة الآن، حاول بعد قليل'; end if;
  insert into public.candidates(company_id, opening_id, full_name, phone, email, stage, notes, source)
  values (c.id, o.id, btrim(p_name), ph, nullif(btrim(coalesce(p_email, '')), ''), 'applied', nullif(left(btrim(coalesce(p_note, '')), 1500), ''), 'careers')
  returning id into cid;
  if p_data is not null then
    insert into public.candidate_files(company_id, candidate_id, file_name, mime, size, data)
    values (c.id, cid, left(coalesce(nullif(btrim(p_file_name), ''), 'cv'), 120), p_mime, (length(p_data) * 3 / 4)::int, p_data);
  end if;
end $$;
revoke all on function public.careers_apply(text, uuid, text, text, text, text, text, text, text) from public;
grant execute on function public.careers_apply(text, uuid, text, text, text, text, text, text, text) to anon, authenticated;

-- the recruitment mailbox: at most 200 CVs a company a day (the rest wait for the next day's runs)
create or replace function public.mail_daily_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from public.mail_applications where company_id = new.company_id and created_at > now() - interval '1 day')
   + (select count(*) from public.candidates where company_id = new.company_id and source = 'email' and created_at > now() - interval '1 day') >= 200 then
    raise exception 'حد سير البريد اليومي'; end if;
  return new;
end $$;
revoke all on function public.mail_daily_guard() from public, anon, authenticated;
drop trigger if exists mail_daily_guard on public.mail_applications;
create trigger mail_daily_guard before insert on public.mail_applications for each row execute function public.mail_daily_guard();
drop trigger if exists mail_daily_guard on public.candidates;
create trigger mail_daily_guard before insert on public.candidates for each row when (new.source = 'email') execute function public.mail_daily_guard();

-- ================= 3. sign-in lockouts that stop only the device that keeps failing =================
create or replace function public.company_by_code(p_code text) returns text
language plpgsql volatile security definer set search_path = public as $$
declare
  hdr text := nullif(current_setting('request.headers', true), '');
  v_ip text;
  nm text;
  mine int;
begin
  begin v_ip := nullif(trim(coalesce(hdr::json ->> 'cf-connecting-ip', hdr::json ->> 'x-real-ip', split_part(hdr::json ->> 'x-forwarded-for', ',', 1))), ''); exception when others then v_ip := null; end;
  v_ip := coalesce(v_ip, 'unknown');
  select count(*) into mine from public.code_lookups where ip = v_ip and not ok and at > now() - interval '15 minutes';
  -- 10 wrong codes from one device in 15 minutes stop it; during a wide flood (200 wrong a minute) a device stops after 3 of its own,
  -- so an employee typing the right code is never locked out by someone else
  if mine >= 10 or (mine >= 3 and (select count(*) from public.code_lookups where not ok and at > now() - interval '1 minute') >= 200) then
    raise exception 'محاولات كثيرة لرمز منشأة غير صحيح — حاول بعد ربع ساعة' using errcode = 'P0001';
  end if;
  select name into nm from public.companies where code = upper(trim(coalesce(p_code, '')));
  delete from public.code_lookups where at < now() - interval '1 day';
  insert into public.code_lookups (ip, ok) values (v_ip, nm is not null);
  return nm;
end $$;
revoke all on function public.company_by_code(text) from public;
grant execute on function public.company_by_code(text) to anon, authenticated;

create or replace function public.staff_password_help(p_code text, p_emp_no text) returns void
language plpgsql volatile security definer set search_path = public as $$
declare hdr text := nullif(current_setting('request.headers', true), ''); v_ip text; c uuid; e uuid; mine int;
begin
  begin v_ip := nullif(trim(coalesce(hdr::json ->> 'cf-connecting-ip', hdr::json ->> 'x-real-ip', split_part(hdr::json ->> 'x-forwarded-for', ',', 1))), ''); exception when others then v_ip := null; end;
  v_ip := coalesce(v_ip, 'unknown');
  select count(*) into mine from public.staff_help_hits where ip = v_ip and at > now() - interval '15 minutes';
  if mine >= 5 or (mine >= 2 and (select count(*) from public.staff_help_hits where at > now() - interval '1 minute') >= 100) then
    raise exception 'محاولات كثيرة — حاول بعد ربع ساعة' using errcode = 'P0001'; end if;
  delete from public.staff_help_hits where at < now() - interval '1 day';
  insert into public.staff_help_hits(ip) values (v_ip);
  select id into c from public.companies where code = upper(btrim(coalesce(p_code, '')));
  if c is null then return; end if;
  select em.id into e from public.employees em join public.members m on m.company_id = em.company_id and m.employee_id = em.id
    join auth.users u on u.id = m.user_id
   where em.company_id = c and lower(em.emp_no::text) = lower(btrim(coalesce(p_emp_no, ''))) and lower(u.email) = lower(em.emp_no::text) || '.' || lower(btrim(p_code)) || '@staff.waad.app' and em.end_date is null limit 1;
  if e is null then return; end if;
  if exists(select 1 from public.staff_password_requests where employee_id = e and created_at > now() - interval '10 minutes') then return; end if;
  insert into public.staff_password_requests(company_id, employee_id) values (c, e) on conflict do nothing;
end $$;
revoke all on function public.staff_password_help(text, text) from public, anon, authenticated;
grant execute on function public.staff_password_help(text, text) to anon, authenticated;

-- ================= 4. applicants' data =================
create or replace function public.retention_set(p_company uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare k text; v jsonb := '{}';
begin
  perform public.require_role(p_company, array['owner','admin']);
  foreach k in array array['visitors','room_bookings','bookings','csat','candidates','candidates_idle','mail_apps'] loop
    if nullif(p->>k, '') is not null then
      if (p->>k)::int < 30 or (p->>k)::int > 3650 then raise exception 'مدة الحفظ بين 30 و3650 يوما' using errcode = '22023'; end if;
      v := v || jsonb_build_object(k, (p->>k)::int); end if;
  end loop;
  update public.companies set retention = v where id = p_company;
end $$;
create or replace function public.retention_apply(p_company uuid, p_delete boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r jsonb; d int; n int; out jsonb := '{}';
begin
  select retention into r from public.companies where id = p_company;
  d := nullif(r->>'visitors', '')::int;
  if d is not null then
    if p_delete then delete from public.visitors where company_id = p_company and coalesce(checked_out_at, created_at) < now() - make_interval(days => d) and status in ('out','cancelled','expected'); get diagnostics n = row_count;
    else select count(*) into n from public.visitors where company_id = p_company and coalesce(checked_out_at, created_at) < now() - make_interval(days => d) and status in ('out','cancelled','expected'); end if;
    out := out || jsonb_build_object('visitors', n); end if;
  d := nullif(r->>'room_bookings', '')::int;
  if d is not null then
    if p_delete then delete from public.room_bookings where company_id = p_company and ends_at < (now() at time zone 'Asia/Riyadh') - make_interval(days => d); get diagnostics n = row_count;
    else select count(*) into n from public.room_bookings where company_id = p_company and ends_at < (now() at time zone 'Asia/Riyadh') - make_interval(days => d); end if;
    out := out || jsonb_build_object('room_bookings', n); end if;
  d := nullif(r->>'bookings', '')::int;
  if d is not null then
    if p_delete then delete from public.bookings where company_id = p_company and start_at < (now() at time zone 'Asia/Riyadh') - make_interval(days => d); get diagnostics n = row_count;
    else select count(*) into n from public.bookings where company_id = p_company and start_at < (now() at time zone 'Asia/Riyadh') - make_interval(days => d); end if;
    out := out || jsonb_build_object('bookings', n); end if;
  d := nullif(r->>'csat', '')::int;
  if d is not null then
    if p_delete then delete from public.csat_requests where company_id = p_company and created_at < now() - make_interval(days => d); get diagnostics n = row_count;
    else select count(*) into n from public.csat_requests where company_id = p_company and created_at < now() - make_interval(days => d); end if;
    out := out || jsonb_build_object('csat', n); end if;
  d := nullif(r->>'candidates', '')::int;   -- applicants who were not hired; a hired candidate is linked to the employee file and kept
  if d is not null then
    if p_delete then delete from public.candidates where company_id = p_company and stage = 'rejected' and created_at < now() - make_interval(days => d); get diagnostics n = row_count;
    else select count(*) into n from public.candidates where company_id = p_company and stage = 'rejected' and created_at < now() - make_interval(days => d); end if;
    out := out || jsonb_build_object('candidates', n); end if;
  -- applicants still in an early stage (applied / screening) whose opening is no longer open, older than the period
  d := nullif(r->>'candidates_idle', '')::int;
  if d is not null then
    if p_delete then delete from public.candidates x where x.company_id = p_company and x.stage in ('applied','screening') and x.employee_id is null and x.created_at < now() - make_interval(days => d)
        and not exists(select 1 from public.job_openings o where o.id = x.opening_id and o.status = 'open'); get diagnostics n = row_count;
    else select count(*) into n from public.candidates x where x.company_id = p_company and x.stage in ('applied','screening') and x.employee_id is null and x.created_at < now() - make_interval(days => d)
        and not exists(select 1 from public.job_openings o where o.id = x.opening_id and o.status = 'open'); end if;
    out := out || jsonb_build_object('candidates_idle', n); end if;
  -- CVs from the recruitment mailbox that were never assigned to an opening (or were dismissed)
  d := nullif(r->>'mail_apps', '')::int;
  if d is not null then
    if p_delete then delete from public.mail_applications where company_id = p_company and status <> 'assigned' and created_at < now() - make_interval(days => d); get diagnostics n = row_count;
    else select count(*) into n from public.mail_applications where company_id = p_company and status <> 'assigned' and created_at < now() - make_interval(days => d); end if;
    out := out || jsonb_build_object('mail_apps', n); end if;
  return out;
end $$;
revoke all on function public.retention_apply(uuid, boolean) from public, anon, authenticated;
notify pgrst, 'reload schema';
