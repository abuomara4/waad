-- 0363 — «حذف حسابي»: everyone with an account asks for its deletion from inside the system (phone apps: Apple guideline 5.1.1(v),
-- https://developer.apple.com/support/offering-account-deletion-in-your-app/ ; Google Play «account deletion»,
-- https://support.google.com/googleplay/android-developer/answer/13327111).
--   * a member (not the owner): the request goes to the company's owner / admin, who runs the account for him. «نفّذ» removes his
--     access and deletes the sign-in account itself when it belongs to no other company, law firm or Waad's team.
--   * the owner: his account and his company go together, so the request is a support request to Waad (as the privacy policy says).
-- What stays: the records the law obliges the company to keep. Personal Data Protection Law, Art. 4(5) (the right to ask for
-- destruction) and Art. 18(2) (data a legal basis keeps for a set period is destroyed after it):
-- https://dgp.sdaia.gov.sa/wps/portal/pdp/knowledgecenter/details/PDPL ; Labor Law Art. 17 (the employer keeps the records and files).
-- 30 days = the period Waad's own privacy policy promises («إغلاق الحساب»).

create table if not exists public.account_deletions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid references auth.users(id) on delete set null,
  employee_id uuid references public.employees(id) on delete set null,
  who text not null,
  role text not null,
  note text check (length(note) <= 1000),
  status text not null default 'open' check (status in ('open','done','rejected','cancelled')),
  response text check (length(response) <= 1000),
  login_deleted boolean,
  due_on date not null default public.riyadh_today() + 30,
  decided_by_name text,
  decided_at timestamptz,
  created_at timestamptz not null default now()
);
create unique index if not exists account_deletions_open on public.account_deletions(company_id, user_id) where status = 'open';
create index if not exists account_deletions_co on public.account_deletions(company_id, created_at desc);
create index if not exists account_deletions_user on public.account_deletions(user_id);
create index if not exists account_deletions_emp on public.account_deletions(employee_id);
alter table public.account_deletions enable row level security;
revoke all on public.account_deletions from anon, authenticated;   -- only the functions below
drop trigger if exists audit_account_deletions on public.account_deletions;
create trigger audit_account_deletions after insert or update or delete on public.account_deletions for each row execute function public.audit_trigger();

-- a person may leave a read-only company too
do $$
declare a text[] := public.ro_exempt();
begin
  drop trigger if exists a0_ro_guard on public.account_deletions;
  if not 'account_deletions' = any(a) then a := array_append(a, 'account_deletions'); end if;
  execute format('create or replace function public.ro_exempt() returns text[] language sql immutable set search_path = public as %L', 'select ' || quote_literal(a::text) || '::text[]');
end $$;
revoke all on function public.ro_exempt() from public, anon, authenticated;

create or replace function public.account_delete_mine(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'owner', m.role = 'owner',
    'req', (select jsonb_build_object('id', d.id, 'status', d.status, 'at', d.created_at, 'due', d.due_on, 'response', d.response, 'decided_at', d.decided_at)
              from public.account_deletions d where d.company_id = p_company and d.user_id = (select auth.uid()) and d.status <> 'cancelled' order by d.created_at desc limit 1),
    'ticket', (select jsonb_build_object('status', t.status, 'at', t.created_at, 'reply', t.reply)
                 from public.support_tickets t where t.company_id = p_company and t.user_id = (select auth.uid()) and t.route = '#/deleteaccount' order by t.created_at desc limit 1))
    from public.members m where m.company_id = p_company and m.user_id = (select auth.uid())
$$;

create or replace function public.account_delete_request(p_company uuid, p_note text default null) returns text
language plpgsql security definer set search_path = public as $$
declare m public.members; w text; n text := nullif(btrim(coalesce(p_note, '')), '');
begin
  select * into m from public.members where company_id = p_company and user_id = (select auth.uid());
  if m.user_id is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(n) > 1000 then raise exception 'الملاحظة أطول من 1000 حرف'; end if;
  if m.role = 'owner' then
    if not public.aal_ok() then raise exception 'غير مصرح' using errcode = '42501'; end if;
    if exists(select 1 from public.support_tickets where company_id = p_company and user_id = m.user_id and route = '#/deleteaccount' and status = 'open') then raise exception 'طلبك وصل من قبل وهو قيد المعالجة'; end if;
    insert into public.support_tickets(company_id, user_id, kind, subject, body, route)
    values (p_company, m.user_id, 'question', 'طلب حذف حساب المالك وبيانات المنشأة', 'أطلب حذف حسابي وبيانات منشأتي.' || coalesce(E'\n' || n, ''), '#/deleteaccount');
    return 'waad';
  end if;
  w := coalesce((select e.full_name || ' (' || e.emp_no || ')' from public.employees e where e.id = m.employee_id), (select u.email from auth.users u where u.id = m.user_id), '');
  begin
    insert into public.account_deletions(company_id, user_id, employee_id, who, role, note) values (p_company, m.user_id, m.employee_id, w, m.role, n);
  exception when unique_violation then raise exception 'طلبك وصل من قبل وهو قيد المعالجة'; end;
  return 'company';
end $$;

create or replace function public.account_delete_cancel(p_company uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.account_deletions set status = 'cancelled', decided_at = now() where company_id = p_company and user_id = (select auth.uid()) and status = 'open';
  if not found then raise exception 'لا يوجد طلب مفتوح'; end if;
end $$;

create or replace function public.account_delete_list(p_company uuid) returns table(id uuid, who text, role text, note text, status text, response text, login_deleted boolean, due_on date, created_at timestamptz, decided_at timestamptz, decided_by_name text, mine boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  return query select d.id, d.who, d.role, d.note, d.status, d.response, d.login_deleted, d.due_on, d.created_at, d.decided_at, d.decided_by_name, coalesce(d.user_id = (select auth.uid()), false)
    from public.account_deletions d where d.company_id = p_company and d.status <> 'cancelled' order by (d.status = 'open') desc, d.created_at desc limit 200;
end $$;

-- p_ok: access removed, and the sign-in account deleted when nothing else uses it → 'login' | 'member'; else 'rejected' with a reason
create or replace function public.account_delete_decide(p_id uuid, p_ok boolean, p_response text default null) returns text
language plpgsql security definer set search_path = public as $$
declare d public.account_deletions; m public.members; r text := nullif(btrim(coalesce(p_response, '')), ''); gone boolean := false;
begin
  select * into d from public.account_deletions where id = p_id for update;
  if d.id is null or not coalesce(public.has_role(d.company_id, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if d.status <> 'open' then raise exception 'عولج هذا الطلب من قبل'; end if;
  if d.user_id = (select auth.uid()) then raise exception 'لا تعالج طلبك بنفسك'; end if;
  if length(r) > 1000 then raise exception 'الرد أطول من 1000 حرف'; end if;
  if not coalesce(p_ok, false) then
    if r is null then raise exception 'اكتب سبب الرفض ليصل إلى صاحب الطلب'; end if;
    update public.account_deletions set status = 'rejected', response = r, decided_at = now(), decided_by_name = public.signer_name(d.company_id) where id = p_id;
    return 'rejected';
  end if;
  select * into m from public.members where company_id = d.company_id and user_id = d.user_id;
  if m.role = 'owner' then raise exception 'صار صاحب الطلب مالكا للمنشأة، فيُعالج طلبه مع وعد'; end if;
  if m.role = 'admin' and not coalesce(public.has_role(d.company_id, array['owner']), false) then raise exception 'حذف حساب مدير النظام للمالك فقط' using errcode = '42501'; end if;
  update public.account_deletions set status = 'done', response = r, decided_at = now(), decided_by_name = public.signer_name(d.company_id) where id = p_id;
  delete from public.members where company_id = d.company_id and user_id = d.user_id;
  if d.user_id is not null and not exists(select 1 from public.members where user_id = d.user_id)
     and not exists(select 1 from public.platform_admins where user_id = d.user_id) and not exists(select 1 from public.law_firm_users where user_id = d.user_id) then
    delete from auth.sessions where user_id = d.user_id;
    if not exists(select 1 from public.rfq_committee where user_id = d.user_id) and not exists(select 1 from public.it_change_approvals where user_id = d.user_id) then
      begin delete from auth.users where id = d.user_id; gone := true; exception when others then gone := false; end;
    end if;
    if not gone then   -- the company's records (a vote in a committee, a shift at the till) still point at the account: it stays as an empty number, with no address, password or name
      update auth.users set email = 'deleted-' || d.user_id || '@deleted.invalid', encrypted_password = null where id = d.user_id;
      if exists(select 1 from information_schema.columns where table_schema = 'auth' and table_name = 'users' and column_name = 'raw_user_meta_data') then
        execute 'update auth.users set raw_user_meta_data = ''{}''::jsonb, phone = null where id = $1' using d.user_id;
      end if;
      if to_regclass('auth.identities') is not null then execute 'delete from auth.identities where user_id = $1' using d.user_id; end if;
      gone := true;
    end if;
  end if;
  update public.account_deletions set login_deleted = gone where id = p_id;
  return case when gone then 'login' else 'member' end;
end $$;

revoke all on function public.account_delete_mine(uuid), public.account_delete_request(uuid, text), public.account_delete_cancel(uuid), public.account_delete_list(uuid), public.account_delete_decide(uuid, boolean, text) from public, anon;
grant execute on function public.account_delete_mine(uuid), public.account_delete_request(uuid, text), public.account_delete_cancel(uuid), public.account_delete_list(uuid), public.account_delete_decide(uuid, boolean, text) to authenticated;

-- phone notices: a request to the owner and admins, a refusal to the person (0338's list, read by the notify job)
create or replace function public.f2_push_due() returns table(user_id uuid, key text, title text, body text, url text)
language sql stable security definer set search_path = public as $$
  select t.user_id, 'ptest:' || t.id, 'تنبيه تجريبي من وعد', 'وصل التنبيه إلى هذا الجهاز. تصلك بالطريقة نفسها تذكيرات الجلسات والاعتمادات.', '#/profile'
    from public.push_tests t where t.at > now() - interval '1 day' and not exists(select 1 from public.push_sent p where p.user_id = t.user_id and p.key = 'ptest:' || t.id)
  union all
  select m.user_id, 'adel:' || d.id, 'طلب حذف حساب', 'وصل طلب حذف حساب من أحد المستخدمين، راجعه قبل نهاية مهلته.', '#/deleteaccount'
    from public.account_deletions d join public.members m on m.company_id = d.company_id and (m.role in ('owner','admin') or 'admin' = any(m.extra_roles)) and m.user_id is distinct from d.user_id
   where d.status = 'open' and d.created_at > now() - interval '2 days' and public.member_live(m.employee_id, m.role) and not exists(select 1 from public.push_sent p where p.user_id = m.user_id and p.key = 'adel:' || d.id)
  union all
  select d.user_id, 'adelr:' || d.id, 'رد على طلب حذف حسابك', 'ردت منشأتك على طلبك، افتحه لتقرأ السبب.', '#/deleteaccount'
    from public.account_deletions d
   where d.status = 'rejected' and d.user_id is not null and d.decided_at > now() - interval '2 days' and not exists(select 1 from public.push_sent p where p.user_id = d.user_id and p.key = 'adelr:' || d.id)
$$;
revoke all on function public.f2_push_due() from public, anon, authenticated;
grant execute on function public.f2_push_due() to service_role;
notify pgrst, 'reload schema';
