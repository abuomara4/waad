-- 0274: two platform switches did nothing on the live database. Supabase runs pg-safeupdate for API requests, which refuses an UPDATE
-- without a WHERE clause («UPDATE requires a WHERE clause»); platform_settings has one row keyed by the boolean id = true, and the other
-- setters already say «where id». The local test database has no safeupdate, so the tests passed. Same bodies, with «where id».

create or replace function public.platform_lawfirm_captcha_set(p_on boolean) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  perform public.platform_need('subs');
  if p_on is null then raise exception 'p_on' using errcode = '22023'; end if;
  update public.platform_settings set lawfirm_captcha = p_on, updated_at = now() where id;
  return p_on;
end $$;
revoke all on function public.platform_lawfirm_captcha_set(boolean) from public, anon;
grant execute on function public.platform_lawfirm_captcha_set(boolean) to authenticated;

create or replace function public.platform_tr_limit_set(p_chars bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_platform_admin() then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_chars is null or p_chars < 1000 then raise exception 'حد غير صحيح' using errcode = '22023'; end if;
  update public.platform_settings set tr_monthly_chars = p_chars where id;
end $$;
revoke all on function public.platform_tr_limit_set(bigint) from public, anon;
grant execute on function public.platform_tr_limit_set(bigint) to authenticated;
