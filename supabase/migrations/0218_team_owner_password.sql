-- 0218: an owner's «forgot password» also reaches the Waad team (owner's decision 2026-12-09).
-- Every owner's request is listed in the admin site; the team calls the owner on the phone registered for the company, and only
-- after confirming it is him issues a temporary password (sent to the same phone). Never without the owner's own request from the
-- last 24 hours; the owner must change it at sign-in, is e-mailed at once that the Waad team issued it (notify job, 0217), and the
-- action is written to each of his companies' access log. The team still never sees company data: it only answers the request.
-- Owners with two-step verification keep the 0217 path (their HR / finance can answer too); without it, only the team can.

alter table public.owner_password_requests add column if not exists mfa boolean not null default true;
alter table public.owner_password_requests add column if not exists team_notified_at timestamptz;   -- the notify job tells the team once
drop policy if exists opr_read on public.owner_password_requests;
create policy opr_read on public.owner_password_requests for select using (mfa and public.has_role(company_id, array['owner','admin','hr','finance']));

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
            where lower(u.email) = lower(btrim(p_email)) and m.role = 'owner' loop
    if exists(select 1 from public.owner_password_requests q where q.company_id = r.company_id and q.user_id = r.user_id and q.created_at > now() - interval '10 minutes') then continue; end if;
    insert into public.owner_password_requests(company_id, user_id, mfa) values (r.company_id, r.user_id, public.owner_has_mfa(r.user_id)) on conflict do nothing;
  end loop;
end $$;
revoke all on function public.member_password_help(text) from public, anon, authenticated;
grant execute on function public.member_password_help(text) to anon, authenticated;

-- the admin site: open owner requests of the last 24 hours with the phone registered for the company (one row per owner)
create or replace function public.platform_owner_pw_requests() returns table(id uuid, company_id uuid, name text, owner_email text, owner_phone text, created_at timestamptz, mfa boolean, companies int)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_need('support');
  return query select distinct on (q.user_id) q.id, q.company_id, c.name, u.email::text, c.owner_phone, q.created_at, q.mfa,
         (select count(*)::int from public.owner_password_requests x where x.user_id = q.user_id and x.status = 'open')
    from public.owner_password_requests q join public.companies c on c.id = q.company_id join auth.users u on u.id = q.user_id
   where q.status = 'open' and q.created_at > now() - interval '24 hours'
   order by q.user_id, q.created_at desc;
end $$;
revoke all on function public.platform_owner_pw_requests() from public, anon, authenticated;
grant execute on function public.platform_owner_pw_requests() to authenticated;

create or replace function public.platform_owner_pw_reset(p_id uuid, p_password text) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare q public.owner_password_requests; mail text; who text; c record;
begin
  perform public.platform_need('support');
  select * into q from public.owner_password_requests where id = p_id and status = 'open' and created_at > now() - interval '24 hours';
  if not found then raise exception 'لا يوجد طلب مفتوح من المالك خلال آخر 24 ساعة'; end if;
  if length(coalesce(p_password, '')) < 8 then raise exception 'كلمة المرور 8 أحرف على الأقل'; end if;
  select 'فريق وعد' || coalesce(' (' || a.username || ')', '') into who from public.platform_admins a where a.user_id = (select auth.uid());
  update auth.users set encrypted_password = crypt(p_password, gen_salt('bf')) where id = q.user_id returning lower(email) into mail;
  update public.members set must_change_password = true where user_id = q.user_id and role = 'owner';
  update public.owner_password_requests set status = 'done', handled_by = (select auth.uid()), handled_name = coalesce(who, 'فريق وعد'), handled_at = now(),
         notified_at = case when id = q.id then null else now() end   -- one e-mail to the owner
   where user_id = q.user_id and status = 'open';
  for c in select m.company_id from public.members m where m.user_id = q.user_id and m.role = 'owner' loop
    perform public.access_add(c.company_id, (select auth.uid()), coalesce(who, 'فريق وعد'), 'security', null, 'owner_pw:' || q.id, 'إصدار كلمة مرور مؤقتة للمالك من فريق وعد بطلبه');
  end loop;
  return mail;
end $$;
revoke all on function public.platform_owner_pw_reset(uuid, text) from public, anon, authenticated;
grant execute on function public.platform_owner_pw_reset(uuid, text) to authenticated;

create or replace function public.platform_owner_pw_dismiss(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare u uuid;
begin
  perform public.platform_need('support');
  select user_id into u from public.owner_password_requests where id = p_id;
  update public.owner_password_requests set status = 'dismissed', handled_by = (select auth.uid()), handled_name = 'فريق وعد', handled_at = now()
   where user_id = u and status = 'open';
end $$;
revoke all on function public.platform_owner_pw_dismiss(uuid) from public, anon, authenticated;
grant execute on function public.platform_owner_pw_dismiss(uuid) to authenticated;
notify pgrst, 'reload schema';
