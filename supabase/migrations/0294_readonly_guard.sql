-- 0294 — read-only after the grace period, enforced on WRITES (review of 0292 before release, 2026-12-19).
-- 0292 first relied on PostgREST's READ ONLY transactions (GET and STABLE functions) to tell a read from a write. Many screens,
-- reports, exports and the payslips read through VOLATILE functions (POST), so a read-only company would have lost them. Now:
--   * module_on stays open in the read-only phase (0292), so every read works, through RLS and through any function;
--   * ro_guard, a BEFORE INSERT / UPDATE / DELETE trigger on every company table, refuses any change a signed-in person makes
--     to a read-only company, with one clear Arabic message. The few tables a read-only company still needs are listed in
--     ro_exempt(): its subscription and payments to Waad, opinion and ideas, support requests to Waad, members and their
--     permissions (an owner can still take access away), sign-in, access and audit logs, exports, menu preferences.
--   * the server's jobs (no signed-in user, not the anon role), the Waad team (platform admins) and a company's deletion
--     (waad.purge) pass. Anonymous public forms (kiosk, portals, careers, shop, API keys) are refused like members; only the
--     password-help requests stay open, so an employee can still sign in to read his payslips.
-- 10_test_all checks that every table with a company_id carries the guard or is on the list, so a new table cannot miss it.
-- Also here: a training copy (0293) is never billed — no platform payment and no card payment can be recorded for it.

/* ---------- the read-only phase of a company ---------- */
create or replace function public.co_readonly(p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select public.sub_phase(s) = 'readonly' from public.company_subscriptions s where s.company_id = p_company), false)
$$;
revoke all on function public.co_readonly(uuid) from public, anon, authenticated;

-- the companies of the signed-in person that are read-only now (the app learns it from my_renewal; this serves set-style checks)
create or replace function public.ro_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m join public.company_subscriptions s on s.company_id = m.company_id
   where m.user_id = (select auth.uid()) and public.sub_phase(s) = 'readonly'
$$;
revoke all on function public.ro_cos() from public, anon;
grant execute on function public.ro_cos() to authenticated;

-- tables a read-only company still writes (or only Waad's own jobs write)
create or replace function public.ro_exempt() returns text[]
language sql immutable set search_path = public as $$
  select array['company_subscriptions','platform_payments','card_payments','platform_touches','platform_notes','platform_health_snap',
               'renewal_notices','company_renewal','waad_feedback','waad_ideas','waad_idea_votes','support_tickets',
               'members','member_perms','staff_login_intents','access_log','audit_log','audit_access_log','client_errors',
               'export_requests','export_file_grants','nav_prefs','announcement_reads','mail_outbox',
               'it_mail_seen','recruit_mail_seen','support_mail_seen','tr_usage_co','staff_password_requests','owner_password_requests']
$$;
revoke all on function public.ro_exempt() from public, anon, authenticated;

-- one check per company and transaction (cached in a transaction-local setting)
create or replace function public.ro_check(p_company uuid) returns void
language plpgsql security definer set search_path = public as $$
declare k text; v text;
begin
  if p_company is null then return; end if;
  k := 'waad.ro_' || replace(p_company::text, '-', '');
  v := current_setting(k, true);
  if v is null or v = '' then
    v := case when public.co_readonly(p_company) then '1' else '0' end;
    perform set_config(k, v, true);
  end if;
  if v = '1' and not public.is_platform_admin() then
    raise exception 'المنشأة في وضع القراءة فقط بعد انتهاء الاشتراك: تستطيع العرض والتصدير والطباعة، وجدّد للعودة إلى الحفظ'
      using errcode = '42501';
  end if;
end $$;
revoke all on function public.ro_check(uuid) from public, anon, authenticated;

-- the server's own work: no signed-in user and not an anonymous visitor (the role stays 'anon' inside definer functions)
create or replace function public.ro_server() returns boolean
language sql stable set search_path = public as $$
  select ((select auth.uid()) is null and coalesce(current_setting('role', true), 'none') <> 'anon')
      or coalesce(current_setting('waad.purge', true), '') = 'on'
$$;
revoke all on function public.ro_server() from public, anon, authenticated;

create or replace function public.ro_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if public.ro_server() then
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  if tg_op = 'DELETE' then perform public.ro_check(old.company_id); return old; end if;
  perform public.ro_check(new.company_id);
  if tg_op = 'UPDATE' and new.company_id is distinct from old.company_id then perform public.ro_check(old.company_id); end if;
  return new;
end $$;
revoke all on function public.ro_guard() from public, anon, authenticated;

-- the companies table itself (its settings), keyed by id
create or replace function public.ro_guard_co() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if public.ro_server() or tg_op = 'INSERT' then
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  perform public.ro_check(old.id);
  return case when tg_op = 'DELETE' then old else new end;
end $$;
revoke all on function public.ro_guard_co() from public, anon, authenticated;

do $$
declare t text;
begin
  for t in select c.table_name from information_schema.columns c join information_schema.tables x using (table_schema, table_name)
            where c.table_schema = 'public' and c.column_name = 'company_id' and x.table_type = 'BASE TABLE'
              and c.table_name <> all(public.ro_exempt()) loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
  end loop;
end $$;
drop trigger if exists a0_ro_guard on public.companies;
create trigger a0_ro_guard before update or delete on public.companies for each row execute function public.ro_guard_co();

/* ---------- a training copy is never billed ---------- */
create or replace function public.sandbox_no_bill() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if exists(select 1 from public.companies c where c.id = new.company_id and c.sandbox_of is not null) then
    raise exception 'النسخة التدريبية لا تُفوتر: اشتراكها يتبع المنشأة الأصلية' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function public.sandbox_no_bill() from public, anon, authenticated;
drop trigger if exists sandbox_no_bill on public.platform_payments;
create trigger sandbox_no_bill before insert on public.platform_payments for each row execute function public.sandbox_no_bill();
drop trigger if exists sandbox_no_bill on public.card_payments;
create trigger sandbox_no_bill before insert on public.card_payments for each row execute function public.sandbox_no_bill();

notify pgrst, 'reload schema';
