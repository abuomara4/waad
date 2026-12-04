-- 0203 — a lost phone: the owner (or the system admin) removes a member's authenticator so they can sign in and add it again.
-- Only for an account that belongs to this company alone (removing it from an account that also manages another company would
-- weaken that company's protection), never one's own (use the menu), and the system admin cannot reset the owner. Logged in the
-- company's access log.
alter table public.access_log drop constraint if exists access_log_kind_check;
alter table public.access_log add constraint access_log_kind_check check (kind in ('employee','payroll','payslip','bank_file','report','file','export','security'));
create or replace function public.member_mfa_reset(p_company uuid, p_user uuid) returns int
language plpgsql security definer set search_path = public as $$
declare r text; n int;
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if p_user = (select auth.uid()) then raise exception 'لحسابك استخدم «التحقق بخطوتين» من قائمة اسمك'; end if;
  select role into r from public.members where company_id = p_company and user_id = p_user;
  if r is null then raise exception 'المستخدم ليس في منشأتك'; end if;
  if r = 'owner' and not public.has_role(p_company, array['owner']) then raise exception 'لا يعيد ضبط المالك إلا المالك'; end if;
  if exists(select 1 from public.members where user_id = p_user and company_id <> p_company) then raise exception 'هذا الحساب مرتبط بمنشأة أخرى: يعيد ضبطه الدعم الفني'; end if;
  delete from auth.mfa_factors where user_id = p_user;
  get diagnostics n = row_count;
  if n > 0 then perform public.access_add(p_company, (select auth.uid()), null, 'security', null, 'mfa_reset:' || p_user, 'إعادة ضبط التحقق بخطوتين'); end if;
  return n;
end $$;
revoke all on function public.member_mfa_reset(uuid, uuid) from public, anon;
grant execute on function public.member_mfa_reset(uuid, uuid) to authenticated;
notify pgrst, 'reload schema';
