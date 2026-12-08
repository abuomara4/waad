-- 0216: every employee's «forgot password» reaches HR (owner's request 2026-12-08).
-- Until now only the staff sign-in (company code + employee number, 0129) sent HR a request; an employee who signs in with an
-- e-mail only got Supabase's reset e-mail. Now the e-mail tab also calls member_password_help(e-mail): a request goes to the HR
-- of every company where that e-mail belongs to a member linked to an employee in service (never the owner). Same IP limits and
-- the same silent answer as staff_password_help, so nobody learns whether an address exists. The reset e-mail is still sent.
-- reset_staff_password may now reset an E-MAIL account too, but only while that person has an open request of his own from the
-- last 24 hours, and never an account that belongs to another company as well: HR cannot take over an account unasked.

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
end $$;
revoke all on function public.member_password_help(text) from public, anon, authenticated;
grant execute on function public.member_password_help(text) to anon, authenticated;

-- returns the sign-in e-mail for an e-mail account (to hand over with the temporary password), null for a staff sign-in
drop function if exists public.reset_staff_password(uuid, uuid, text);
create function public.reset_staff_password(p_company uuid, p_employee uuid, p_password text) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare m public.members; mail text; by_number boolean;
begin
  select * into m from public.members where company_id = p_company and employee_id = p_employee;
  if not found then raise exception 'لا يوجد حساب دخول لهذا الموظف'; end if;
  if not public.can_invite(p_company, m.role) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if m.user_id = (select auth.uid()) then raise exception 'غيّر كلمة مرورك من حسابك'; end if;
  if m.role = 'owner' then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(coalesce(p_password, '')) < 8 then raise exception 'كلمة المرور 8 أحرف على الأقل'; end if;
  select lower(email) into mail from auth.users where id = m.user_id;
  by_number := mail = public.staff_email(p_company, p_employee);
  if not by_number then
    if exists(select 1 from public.members x where x.user_id = m.user_id and x.company_id <> p_company) then
      raise exception 'هذا الحساب مرتبط بمنشأة أخرى أيضا: يستعيد كلمة المرور من رابط البريد'; end if;
    if not exists(select 1 from public.staff_password_requests q where q.company_id = p_company and q.employee_id = p_employee
                   and q.status = 'open' and q.created_at > now() - interval '24 hours') then
      raise exception 'هذا الموظف يدخل ببريده: لا تُعاد كلمة مروره إلا بطلب منه من «نسيت كلمة المرور» خلال آخر 24 ساعة'; end if;
  end if;
  update auth.users set encrypted_password = crypt(p_password, gen_salt('bf')) where id = m.user_id;
  update public.members set must_change_password = true where company_id = p_company and user_id = m.user_id;
  update public.staff_password_requests set status = 'done', handled_by = (select auth.uid()), handled_at = now()
   where company_id = p_company and employee_id = p_employee and status = 'open';
  return case when by_number then null else mail end;
end $$;
revoke all on function public.reset_staff_password(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.reset_staff_password(uuid, uuid, text) to authenticated;
notify pgrst, 'reload schema';
