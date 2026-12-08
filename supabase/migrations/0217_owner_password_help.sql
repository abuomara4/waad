-- 0217: the owner's «forgot password» goes to the company's HR / finance / system admin (owner's decision 2026-12-08).
-- Only for an owner who uses two-step verification: a temporary password alone never opens an owner's account (aal_ok refuses
-- every role check without the second step, 0201), and only the owner can reset his own authenticator (member_mfa_reset), so
-- whoever issues the password cannot use it. Without two-step verification the owner recovers by the e-mail link, as before.
-- The reset needs the owner's own request from the last 24 hours, is logged, and the owner is e-mailed at once (notify job).

create table if not exists public.owner_password_requests (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null,
  status text not null default 'open' check (status in ('open','done','dismissed')),
  created_at timestamptz not null default now(),
  handled_by uuid, handled_name text, handled_at timestamptz,
  notified_at timestamptz
);
create unique index if not exists owner_password_requests_open on public.owner_password_requests(company_id, user_id) where status = 'open';
create index if not exists owner_password_requests_co on public.owner_password_requests(company_id, status);
alter table public.owner_password_requests enable row level security;
drop policy if exists opr_read on public.owner_password_requests;
create policy opr_read on public.owner_password_requests for select using (public.has_role(company_id, array['owner','admin','hr','finance']));
revoke insert, update, delete on public.owner_password_requests from anon, authenticated;
grant select on public.owner_password_requests to authenticated;

create or replace function public.owner_has_mfa(p_user uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from auth.mfa_factors f where f.user_id = p_user and f.status = 'verified')
$$;
revoke all on function public.owner_has_mfa(uuid) from public, anon, authenticated;

-- 0216 + the owner: an owner with two-step verification also gets a request to his company's HR / finance / admin
create or replace function public.member_password_help(p_email text) returns void
language plpgsql volatile security definer set search_path = public as $$
declare hdr text := nullif(current_setting('request.headers', true), ''); v_ip text; mine int; r record;
begin
  begin v_ip := nullif(trim(coalesce(hdr::json ->> 'cf-connecting-ip', hdr::json ->> 'x-real-ip', split_part(hdr::json ->> 'x-forwarded-for', ',', 1))), ''); exception when others then v_ip := null; end;
  v_ip := coalesce(v_ip, 'unknown');
  select count(*) into mine from public.staff_help_hits where ip = v_ip and at > now() - interval '15 minutes';
  if mine >= 5 or (mine >= 2 and (select count(*) from public.staff_help_hits where at > now() - interval '1 minute') >= 100) then
    raise exception 'محاولات كثيرة — حاول بعد ربع ساعة' using errcode = 'P0001'; end if;
  delete from public.staff_help_hits where at < now() - interval '1 day';
  insert into public.staff_help_hits(ip) values (v_ip);
  if length(btrim(coalesce(p_email, ''))) < 5 or lower(btrim(p_email)) like '%@staff.waad.app' then return; end if;
  for r in select m.company_id, m.employee_id from public.members m join auth.users u on u.id = m.user_id
             join public.employees e on e.id = m.employee_id and e.company_id = m.company_id
            where lower(u.email) = lower(btrim(p_email)) and m.role <> 'owner' and e.end_date is null loop
    if exists(select 1 from public.staff_password_requests where employee_id = r.employee_id and created_at > now() - interval '10 minutes') then continue; end if;
    insert into public.staff_password_requests(company_id, employee_id) values (r.company_id, r.employee_id) on conflict do nothing;
  end loop;
  for r in select m.company_id, m.user_id from public.members m join auth.users u on u.id = m.user_id
            where lower(u.email) = lower(btrim(p_email)) and m.role = 'owner' and public.owner_has_mfa(m.user_id) loop
    if exists(select 1 from public.owner_password_requests q where q.company_id = r.company_id and q.user_id = r.user_id and q.created_at > now() - interval '10 minutes') then continue; end if;
    insert into public.owner_password_requests(company_id, user_id) values (r.company_id, r.user_id) on conflict do nothing;
  end loop;
end $$;
revoke all on function public.member_password_help(text) from public, anon, authenticated;
grant execute on function public.member_password_help(text) to anon, authenticated;

-- HR, finance or the system admin issues the owner a temporary password; returns the owner's sign-in e-mail to hand it over
create or replace function public.owner_password_reset(p_company uuid, p_password text) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare q public.owner_password_requests; mail text;
begin
  if not public.has_role(p_company, array['admin','hr','finance']) or public.has_role(p_company, array['owner']) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into q from public.owner_password_requests where company_id = p_company and status = 'open' and created_at > now() - interval '24 hours'
   order by created_at desc limit 1;
  if not found then raise exception 'لا يوجد طلب من المالك خلال آخر 24 ساعة'; end if;
  if not public.owner_has_mfa(q.user_id) then raise exception 'المالك غير مفعّل للتحقق بخطوتين: يستعيد كلمة المرور من رابط البريد'; end if;
  -- an owner of a group of companies has one account in each of them: any of their HR may answer, and the request closes everywhere
  if exists(select 1 from public.members x where x.user_id = q.user_id and x.company_id <> p_company and x.role <> 'owner') then
    raise exception 'هذا الحساب مرتبط بمنشأة أخرى أيضا: يستعيد كلمة المرور من رابط البريد'; end if;
  if length(coalesce(p_password, '')) < 8 then raise exception 'كلمة المرور 8 أحرف على الأقل'; end if;
  update auth.users set encrypted_password = crypt(p_password, gen_salt('bf')) where id = q.user_id returning lower(email) into mail;
  update public.members set must_change_password = true where user_id = q.user_id and role = 'owner';
  update public.owner_password_requests set status = 'done', handled_by = (select auth.uid()), handled_name = public.signer_name(p_company), handled_at = now(),
         notified_at = case when id = q.id then null else now() end   -- one e-mail to the owner, from the company that answered
   where user_id = q.user_id and status = 'open';
  perform public.access_add(p_company, (select auth.uid()), null, 'security', null, 'owner_pw:' || q.id, 'إصدار كلمة مرور مؤقتة للمالك');
  return mail;
end $$;
revoke all on function public.owner_password_reset(uuid, text) from public, anon, authenticated;
grant execute on function public.owner_password_reset(uuid, text) to authenticated;

create or replace function public.owner_password_dismiss(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare q public.owner_password_requests;
begin
  select * into q from public.owner_password_requests where id = p_id;
  if not found or not public.has_role(q.company_id, array['owner','admin','hr','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.owner_password_requests set status = 'dismissed', handled_by = (select auth.uid()), handled_name = public.signer_name(q.company_id), handled_at = now()
   where id = p_id and status = 'open';
end $$;
revoke all on function public.owner_password_dismiss(uuid) from public, anon, authenticated;
grant execute on function public.owner_password_dismiss(uuid) to authenticated;
notify pgrst, 'reload schema';
