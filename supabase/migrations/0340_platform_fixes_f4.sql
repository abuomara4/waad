-- 0340 (chunk f4, «غير مناسبة» / «ناقصة» on the shared platform and IT, 2026-12-23)
--  1. Separation of duties: a new role «مدير التقنية» (itadmin) runs the users (invite / set access of employees and department
--     managers, two-step verification status and reset, idle sign-out) and the IT department, and sees no pay, no department data.
--     The system admin can no longer switch off compulsory two-step verification nor give an API key write access: the owner only.
--  2. Card payment: a company with a paper contract in force (0300) renews through a new contract, never by card.
--  3. Webhooks: retries with growing waits (1 min … 24 h, 8 tries), given-up deliveries kept and re-sent on demand, a delivery log;
--     the secret from gen_random_uuid (gen_random_bytes is not on the live search_path, see 0329/0330).
--  4. Device compliance: when the last import from the device-management tool ran, how many rows, and devices not seen for N days.

/* ===================== 1. «مدير التقنية» ===================== */
alter table public.members drop constraint if exists members_role_check;
alter table public.members add constraint members_role_check check (role in ('owner','admin','hr','finance','accountant','storekeeper','manager','employee','itadmin'));
alter table public.members drop constraint if exists members_extra_roles_check;
alter table public.members add constraint members_extra_roles_check check (extra_roles <@ array['admin','hr','finance','accountant','storekeeper','manager','employee','itadmin']::text[]);
alter table public.invites drop constraint if exists invites_role_check;
alter table public.invites add constraint invites_role_check check (role in ('admin','hr','finance','accountant','storekeeper','manager','employee','itadmin'));

-- who may hand out which role: the IT manager only the plain ones (employee, department manager)
create or replace function public.can_invite(p_company uuid, p_role text) returns boolean
language sql stable security definer set search_path = public as $$
  select case
    when public.has_role(p_company, array['owner']) then p_role <> 'owner'
    when public.has_role(p_company, array['admin']) then p_role not in ('owner','admin')
    when public.has_role(p_company, array['hr']) then p_role in ('employee','manager','finance','accountant','storekeeper')
    when public.has_role(p_company, array['finance']) then p_role in ('accountant','storekeeper')
    when public.has_role(p_company, array['itadmin']) then p_role in ('employee','manager')
    else false end
$$;

create or replace function public.set_member_access(p_company uuid, p_user uuid, p_roles text[], p_perms text[] default '{}')
returns void language plpgsql security definer set search_path = public as $$
declare m public.members; r text; main text; rest text[]; prio text[] := array['admin','hr','finance','accountant','storekeeper','itadmin','manager','employee'];
  old_roles text[];
begin
  perform public.require_role(p_company, array['owner','admin','hr','itadmin']);
  select * into m from public.members where company_id = p_company and user_id = p_user for update;
  if not found then raise exception 'المستخدم غير موجود في المنشأة'; end if;
  if p_user = auth.uid() then raise exception 'لا يمكنك تعديل صلاحياتك بنفسك'; end if;
  if m.role = 'owner' then raise exception 'المالك له كل الصلاحيات دائماً ولا تُعدَّل'; end if;
  p_roles := array(select distinct x from unnest(coalesce(p_roles, '{}')) x where x is not null);
  if cardinality(p_roles) = 0 then raise exception 'اختر صلاحية واحدة على الأقل'; end if;
  if 'owner' = any(p_roles) then raise exception 'صلاحية المالك لا تُمنح من هنا'; end if;
  old_roles := array[m.role] || m.extra_roles;
  -- HR and the IT manager may not touch HR staff, system admins or IT managers; only the owner/admin do
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) and old_roles && array['hr','admin','itadmin'] then
    raise exception 'صلاحيات الموارد البشرية ومدير النظام ومدير التقنية يعدّلها المالك' using errcode = '42501'; end if;
  -- 0340: the IT manager (without HR) changes only employees and department managers, never finance or stock jobs
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) and not (old_roles <@ array['employee','manager']) then
    raise exception 'مدير التقنية يعدّل صلاحيات الموظفين ومديري الأقسام فقط' using errcode = '42501'; end if;
  foreach r in array p_roles loop
    if not (r = any(prio)) then raise exception 'صلاحية غير معروفة: %', r; end if;
    if not (r = any(old_roles)) and not public.can_invite(p_company, r) then raise exception 'غير مصرح لك بمنح صلاحية «%»', r using errcode = '42501'; end if;
  end loop;
  foreach r in array old_roles loop
    if not (r = any(p_roles)) and not public.can_invite(p_company, r) then raise exception 'غير مصرح لك بسحب صلاحية «%»', r using errcode = '42501'; end if;
  end loop;
  select x into main from unnest(prio) with ordinality t(x, i) where x = any(p_roles) order by i limit 1;
  rest := array(select x from unnest(prio) with ordinality t(x, i) where x = any(p_roles) and x <> main order by i);
  update public.members set role = main, extra_roles = rest where company_id = p_company and user_id = p_user;
  -- individual finance permissions only make sense for accountants and storekeepers
  delete from public.member_perms where company_id = p_company and user_id = p_user;
  if p_roles && array['accountant','storekeeper'] then
    insert into public.member_perms(company_id, user_id, perm)
    select p_company, p_user, x from unnest(coalesce(p_perms, '{}')) x where x is not null group by x;
  end if;
end $$;

create or replace function public.member_access(p_company uuid)
returns table(user_id uuid, role text, roles text[], perms text[])
language sql stable security definer set search_path = public as $$
  select m.user_id, m.role, array[m.role] || m.extra_roles,
         array(select x.perm from public.member_perms x where x.company_id = m.company_id and x.user_id = m.user_id order by 1)
  from public.members m where m.company_id = p_company and coalesce(public.has_role(p_company, array['owner','admin','hr','itadmin']), false)
$$;

create or replace function public.members_activity(p_company uuid) returns table(user_id uuid, email text, last_sign_in_at timestamptz, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select u.id, u.email::text, u.last_sign_in_at, u.created_at from public.members m join auth.users u on u.id = m.user_id
   where m.company_id = p_company and coalesce(public.has_role(p_company, array['owner','admin','hr','itadmin']), false)
$$;

create or replace function public.members_mfa(p_company uuid) returns table(user_id uuid, mfa boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','itadmin']), false) then raise exception 'للمالك ومدير النظام ومدير التقنية فقط' using errcode = '42501'; end if;
  return query select m.user_id, exists(select 1 from auth.mfa_factors f where f.user_id = m.user_id and f.status = 'verified')
    from public.members m where m.company_id = p_company and (m.role <> 'employee' or cardinality(coalesce(m.extra_roles, '{}')) > 0);
end $$;

create or replace function public.member_mfa_reset(p_company uuid, p_user uuid) returns int
language plpgsql security definer set search_path = public as $$
declare mm public.members; n int;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','itadmin']), false) then raise exception 'للمالك ومدير النظام ومدير التقنية فقط' using errcode = '42501'; end if;
  if p_user = (select auth.uid()) then raise exception 'لحسابك استخدم «التحقق بخطوتين» من قائمة اسمك'; end if;
  select * into mm from public.members where company_id = p_company and user_id = p_user;
  if not found then raise exception 'المستخدم ليس في منشأتك'; end if;
  if mm.role = 'owner' and not coalesce(public.has_role(p_company, array['owner']), false) then raise exception 'لا يعيد ضبط المالك إلا المالك'; end if;
  -- 0340: the IT manager resets anyone but the owner, system admins and other IT managers
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) and (array[mm.role] || mm.extra_roles) && array['owner','admin','itadmin'] then
    raise exception 'يعيد ضبط المالك ومدير النظام ومدير التقنية: المالك أو مدير النظام' using errcode = '42501'; end if;
  if exists(select 1 from public.members where user_id = p_user and company_id <> p_company) then raise exception 'هذا الحساب مرتبط بمنشأة أخرى: يعيد ضبطه الدعم الفني'; end if;
  delete from auth.mfa_factors where user_id = p_user;
  get diagnostics n = row_count;
  if n > 0 then perform public.access_add(p_company, (select auth.uid()), null, 'security', null, 'mfa_reset:' || p_user, 'إعادة ضبط التحقق بخطوتين'); end if;
  return n;
end $$;

create or replace function public.idle_policy_set(p_company uuid, p_minutes int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','itadmin']), false) then raise exception 'للمالك ومدير النظام ومدير التقنية فقط' using errcode = '42501'; end if;
  if p_minutes is not null and (p_minutes < 5 or p_minutes > 480) then raise exception 'اختر مدة بين 5 دقائق و8 ساعات'; end if;
  update public.companies set idle_minutes = p_minutes where id = p_company;
end $$;

-- switching compulsory two-step verification ON: owner, admin or IT manager; switching it OFF lowers everyone's protection: the owner only
create or replace function public.mfa_policy_set(p_company uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','itadmin']), false) then raise exception 'للمالك ومدير النظام ومدير التقنية فقط' using errcode = '42501'; end if;
  if not coalesce(p_on, false) and not coalesce(public.has_role(p_company, array['owner']), false)
     and coalesce((select mfa_required from public.companies where id = p_company), false) then
    raise exception 'إلغاء إلزام التحقق بخطوتين للمالك فقط' using errcode = '42501'; end if;
  if p_on and coalesce(auth.jwt()->>'aal', 'aal1') <> 'aal2' then raise exception 'فعّل التحقق بخطوتين لحسابك أولا، ثم ادخل به، ثم اجعله إلزاميا'; end if;
  update public.companies set mfa_required = coalesce(p_on, false) where id = p_company;
end $$;

-- the same rule on the row itself: companies_update (0001) lets the admin write the company row, so a direct write of
-- mfa_required true → false would skip mfa_policy_set (review fB)
create or replace function public.mfa_off_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (select auth.uid()) is not null and coalesce(old.mfa_required, false) and not coalesce(new.mfa_required, false)
     and not coalesce(public.has_role(new.id, array['owner']), false) then
    raise exception 'إلغاء إلزام التحقق بخطوتين للمالك فقط' using errcode = '42501'; end if;
  return new;
end $$;
revoke all on function public.mfa_off_guard() from public, anon, authenticated;
drop trigger if exists zz_mfa_off_guard on public.companies;
create trigger zz_mfa_off_guard before update of mfa_required on public.companies for each row execute function public.mfa_off_guard();

-- an API key that writes into the books / HR is the owner's decision; the admin may still take write access away
create or replace function public.api_key_write_set(p_id uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
declare k public.api_keys;
begin
  select * into k from public.api_keys where id = p_id;
  if not found or not coalesce(public.has_role(k.company_id, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(p_on, false) and not coalesce(public.has_role(k.company_id, array['owner']), false) then
    raise exception 'السماح لمفتاح بالكتابة في البيانات للمالك فقط' using errcode = '42501'; end if;
  if k.revoked_at is not null then raise exception 'المفتاح ملغى'; end if;
  update public.api_keys set can_write = coalesce(p_on, false) where id = p_id;
end $$;

-- the IT department: owner, admin, the IT manager, and the IT team (0225/0242)
create or replace function public.it_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m
   where m.user_id = (select auth.uid()) and public.is_member(m.company_id) and public.tier_ok(m.company_id, 'numow')
     and (public.has_role(m.company_id, array['owner','admin','itadmin']) or exists(select 1 from public.it_team t where t.company_id = m.company_id and t.user_id = m.user_id))
$$;

-- the IT manager reads the members and invitations of his company (set check, 0219)
drop policy if exists members_itadmin_read on public.members;
create policy members_itadmin_read on public.members for select using (company_id in (select public.role_cos(array['itadmin'])));
drop policy if exists inv_itadmin_read on public.invites;
create policy inv_itadmin_read on public.invites for select using (company_id in (select public.role_cos(array['itadmin'])));

/* ===================== 2. no card payment under a paper contract ===================== */
create or replace function public.contract_in_force(p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.platform_contracts k where k.company_id = p_company
                 and k.starts_on <= public.riyadh_today() and (k.ends_on is null or k.ends_on >= public.riyadh_today()))
$$;
revoke all on function public.contract_in_force(uuid) from public, anon, authenticated;

create or replace function public.card_plans(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare n int; st public.platform_settings; k boolean;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  k := public.contract_in_force(p_company);
  if k then return jsonb_build_object('on', false, 'contract', true, 'plans', '[]'::jsonb); end if;
  select * into st from public.platform_settings limit 1;
  select count(*) into n from public.employees where company_id = p_company and (end_date is null or end_date >= public.riyadh_today());
  return jsonb_build_object('on', coalesce(st.card_pay_on, false) and st.moyasar_pk is not null, 'contract', false, 'test', coalesce(st.moyasar_pk like 'pk_test_%', false), 'employees', n,
    'plans', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'tier', p.tier, 'max', p.max_employees,
        'monthly', public.plan_quote(p.price, p.included_employees, p.extra_price, n), 'yearly', public.plan_quote(p.price, p.included_employees, p.extra_price, n, true),
        'fits', p.max_employees is null or n <= p.max_employees) order by p.price)
      from public.platform_plans p where p.active and coalesce(p.tier, '') <> 'enterprise' and p.price > 0), '[]'));
end $$;

create or replace function public.card_pay_start(p_company uuid, p_plan uuid, p_yearly boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
declare st public.platform_settings; pl public.platform_plans; n int; amt numeric; d int; v_id uuid;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if public.contract_in_force(p_company) then raise exception 'لمنشأتك عقد اشتراك ورقي ساري: التجديد وتغيير الباقة بعقد جديد، اطلبه من «دعم وعد»'; end if;
  select * into st from public.platform_settings limit 1;
  if not coalesce(st.card_pay_on, false) or st.moyasar_pk is null then raise exception 'الدفع بالبطاقة غير متاح حاليا، تواصل مع إدارة وعد'; end if;
  select * into pl from public.platform_plans where id = p_plan and active and coalesce(tier, '') <> 'enterprise' and price > 0;
  if not found then raise exception 'الباقة غير متاحة للدفع بالبطاقة'; end if;
  select count(*) into n from public.employees where company_id = p_company and (end_date is null or end_date >= public.riyadh_today());
  if pl.max_employees is not null and n > pl.max_employees then raise exception 'عدد موظفيك (%) أكثر من حد الباقة (%)، اختر باقة أكبر', n, pl.max_employees; end if;
  if (select count(*) from public.card_payments where company_id = p_company and status = 'created' and created_at > now() - interval '1 day') >= 10 then
    raise exception 'محاولات كثيرة اليوم، حاول غدا أو تواصل مع إدارة وعد'; end if;
  amt := public.plan_quote(pl.price, pl.included_employees, pl.extra_price, n, coalesce(p_yearly, false));
  d := case when p_yearly then 365 else coalesce(pl.period_days, 30) end;
  insert into public.card_payments(company_id, plan_id, yearly, employees, amount, days) values (p_company, pl.id, coalesce(p_yearly, false), n, amt, d)
  returning card_payments.id into v_id;
  return jsonb_build_object('id', v_id, 'amount', amt, 'halalas', (amt * 100)::bigint, 'pk', st.moyasar_pk,
    'description', 'اشتراك وعد · ' || pl.name || case when p_yearly then ' · سنة' else ' · شهر' end || ' · ' || (select name from public.companies where id = p_company));
end $$;

/* ===================== 3. webhooks: retries, given-up deliveries, log ===================== */
-- Built on 0339 (merge of the two free batches, 2026-12-23): 0339 already added next_at / last_error / last_at, wh_backoff,
-- webhook_mark(…, p_error) + the three-argument form, webhook_log(company, endpoint), webhook_redeliver(company, id) and webhook_test.
-- 0340 keeps those names and signatures (no second overload) and changes only the rule: 8 tries (1 min … 24 h) instead of 6,
-- then the delivery is kept as given up (dead_at) instead of stopping silently, and the whole set of given-up deliveries of an
-- address can be sent again (webhook_retry).
alter table public.webhook_deliveries add column if not exists next_at timestamptz;
alter table public.webhook_deliveries add column if not exists dead_at timestamptz;     -- given up after the last try; kept, re-sent on demand
alter table public.webhook_deliveries add column if not exists retried_by uuid;
drop index if exists public.webhook_deliveries_pending;
drop index if exists public.webhook_deliveries_next;
create index if not exists webhook_deliveries_due on public.webhook_deliveries(next_at) where delivered_at is null and dead_at is null;
-- deliveries 0339 stopped after 6 tries count as given up (they would otherwise start again silently)
update public.webhook_deliveries set dead_at = coalesce(last_at, now()) where delivered_at is null and dead_at is null and attempts >= 6;

-- the ONE wait schedule (pure; tested; app/src/platf3pure.js whWait mirrors it): the wait before try n+1 after n failed tries
create or replace function public.wh_backoff(p_tries int) returns interval
language sql immutable set search_path = public as $$
  select case greatest(coalesce(p_tries, 0), 0) when 0 then interval '0' when 1 then interval '1 minute' when 2 then interval '5 minutes' when 3 then interval '30 minutes'
    when 4 then interval '2 hours' when 5 then interval '6 hours' when 6 then interval '12 hours' else interval '24 hours' end
$$;
create or replace function public.webhook_max_tries() returns int language sql immutable set search_path = public as $$ select 8 $$;
revoke all on function public.webhook_max_tries() from public, anon, authenticated;

create or replace function public.webhooks_due() returns table(id bigint, url text, secret text, event text, payload jsonb)
language sql stable security definer set search_path = public as $$
  select d.id, w.url, w.secret, d.event, d.payload from public.webhook_deliveries d join public.webhook_endpoints w on w.id = d.endpoint_id
   where d.delivered_at is null and d.dead_at is null and d.attempts < public.webhook_max_tries() and w.active
     and coalesce(d.next_at, d.created_at) <= now()
   order by coalesce(d.next_at, d.created_at), d.id limit 300
$$;
revoke all on function public.webhooks_due() from public, anon, authenticated;
-- 0339's four-argument mark (the reason kept), now with the 8-try limit and the given-up mark; the three-argument form (0339) calls it
create or replace function public.webhook_mark(p_id bigint, p_status int, p_ok boolean, p_error text) returns void
language plpgsql security definer set search_path = public as $$
declare e uuid; n int;
begin
  update public.webhook_deliveries set attempts = attempts + 1, last_status = p_status, last_at = now(),
         delivered_at = case when p_ok then now() end,
         next_at = case when p_ok then null else now() + public.wh_backoff(attempts + 1) end,
         dead_at = case when not p_ok and attempts + 1 >= public.webhook_max_tries() then now() end,
         last_error = case when p_ok then null else left(coalesce(nullif(btrim(p_error), ''), case when coalesce(p_status, 0) = 0 then 'no answer' else 'HTTP ' || p_status end), 200) end
   where id = p_id returning endpoint_id, attempts into e, n;
  if e is null then return; end if;
  update public.webhook_endpoints set last_status = p_status, last_at = now(), failures = case when p_ok then 0 else failures + 1 end,
    active = case when not p_ok and failures + 1 >= 50 then false else active end where id = e;
  delete from public.webhook_deliveries where delivered_at < now() - interval '30 days';
end $$;
revoke all on function public.webhook_mark(bigint, int, boolean, text), public.webhook_mark(bigint, int, boolean) from public, anon, authenticated;
-- the notify workflow's cheap «anything to send?» check (0339) follows the same rule
create or replace function public.job_work_due() returns boolean
language plpgsql stable security definer set search_path = public as $$
begin
  if exists(select 1 from public.webhook_deliveries d where d.delivered_at is null and d.dead_at is null and d.attempts < public.webhook_max_tries() and coalesce(d.next_at, d.created_at) <= now()) then return true; end if;
  if exists(select 1 from public.mail_outbox o where o.status = 'queued') then return true; end if;
  if exists(select 1 from public.reports_due() limit 1) then return true; end if;
  return false;
exception when undefined_column or undefined_table or undefined_function then return false;
end $$;
revoke all on function public.job_work_due() from public, anon, authenticated;

create or replace function public.webhook_save(p_company uuid, p_url text, p_events text[], p_note text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v uuid; s text := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
begin
  perform public.require_role(p_company, array['owner','admin']);
  if btrim(coalesce(p_url, '')) !~ '^https://[^\s]{4,}$' or length(p_url) > 500 then raise exception 'الرابط يبدأ بـ https://'; end if;
  if not public.webhook_url_ok(p_url) then raise exception 'الرابط يجب أن يكون اسم موقع عام (لا عنوان IP ولا localhost ولا شبكة داخلية)'; end if;
  if coalesce(cardinality(p_events), 0) = 0 or not (p_events <@ public.webhook_events()) then raise exception 'اختر الأحداث'; end if;
  if (select count(*) from public.webhook_endpoints where company_id = p_company and active) >= 5 then raise exception 'الحد 5 روابط مفعّلة'; end if;
  insert into public.webhook_endpoints(company_id, url, secret, events, note) values (p_company, btrim(p_url), s, p_events, nullif(btrim(p_note), '')) returning id into v;
  return jsonb_build_object('id', v, 'secret', s);
end $$;

create or replace function public.webhook_list(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner','admin']);
  return coalesce((select jsonb_agg(jsonb_build_object('id', w.id, 'url', w.url, 'events', w.events, 'active', w.active, 'note', w.note, 'last_status', w.last_status, 'last_at', w.last_at, 'failures', w.failures,
      'pending', (select count(*) from public.webhook_deliveries d where d.endpoint_id = w.id and d.delivered_at is null and d.dead_at is null),
      'dead', (select count(*) from public.webhook_deliveries d where d.endpoint_id = w.id and d.delivered_at is null and d.dead_at is not null),
      'next_at', (select min(coalesce(d.next_at, d.created_at)) from public.webhook_deliveries d where d.endpoint_id = w.id and d.delivered_at is null and d.dead_at is null)) order by w.created_at)
    from public.webhook_endpoints w where w.company_id = p_company), '[]');
end $$;

-- 0339's log (same signature), with the given-up state: the last 100 deliveries, events and results only (the payload stays on the server)
create or replace function public.webhook_log(p_company uuid, p_endpoint uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if not exists(select 1 from public.webhook_endpoints w where w.id = p_endpoint and w.company_id = p_company) then raise exception 'الرابط غير موجود'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'event', d.event, 'created_at', d.created_at, 'attempts', d.attempts, 'status', d.last_status,
      'error', d.last_error, 'last_at', d.last_at, 'delivered_at', d.delivered_at, 'dead_at', d.dead_at,
      'next_at', case when d.delivered_at is null and d.dead_at is null then coalesce(d.next_at, d.created_at) end,
      'state', case when d.delivered_at is not null then 'ok' when d.dead_at is not null then 'failed' when d.attempts > 0 then 'retry' else 'queued' end) order by d.id desc)
    from (select * from public.webhook_deliveries x where x.endpoint_id = p_endpoint order by x.id desc limit 100) d), '[]');
end $$;
-- send ONE delivery again (0339's signature): a given-up one or one waiting for its next try goes out on the next run
create or replace function public.webhook_redeliver(p_company uuid, p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  update public.webhook_deliveries set attempts = 0, next_at = now(), last_error = null, dead_at = null, retried_by = (select auth.uid())
   where id = p_id and company_id = p_company and delivered_at is null;
  get diagnostics n = row_count;
  if n = 0 then raise exception 'الرسالة غير موجودة أو وصلت من قبل'; end if;
  update public.webhook_endpoints w set active = true, failures = 0 from public.webhook_deliveries d where d.id = p_id and w.id = d.endpoint_id and not w.active;
end $$;
-- send ALL given-up deliveries of one address again (the card's «إعادة الإرسال»); returns how many
create or replace function public.webhook_retry(p_company uuid, p_endpoint uuid) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if not exists(select 1 from public.webhook_endpoints w where w.id = p_endpoint and w.company_id = p_company) then raise exception 'الرابط غير موجود'; end if;
  update public.webhook_deliveries set dead_at = null, attempts = 0, next_at = now(), last_error = null, retried_by = (select auth.uid())
   where endpoint_id = p_endpoint and company_id = p_company and delivered_at is null and dead_at is not null;
  get diagnostics n = row_count;
  if n > 0 then update public.webhook_endpoints set active = true, failures = 0 where id = p_endpoint and not active; end if;
  return n;
end $$;
revoke all on function public.webhook_log(uuid, uuid), public.webhook_redeliver(uuid, bigint), public.webhook_retry(uuid, uuid) from public, anon;
grant execute on function public.webhook_log(uuid, uuid), public.webhook_redeliver(uuid, bigint), public.webhook_retry(uuid, uuid) to authenticated;

/* ===================== 4. device compliance: import freshness ===================== */
alter table public.it_settings add column if not exists ep_stale_days int not null default 14 check (ep_stale_days between 1 and 90);
alter table public.it_settings add column if not exists ep_import_at timestamptz;
alter table public.it_settings add column if not exists ep_import_n int;

create or replace function public.it_endpoints_import(p_company uuid, p_rows jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare r jsonb; aid uuid; n int := 0; miss int := 0;
  b constant text := '^(1|true|yes|y|نعم|enabled|on|encrypted|protected|ok|compliant)$';
begin
  perform public.it_need(p_company);
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 20000 then raise exception 'حتى 20000 سطر'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    aid := public.it_asset_match(p_company, r);
    if aid is null then miss := miss + 1; continue; end if;
    update public.it_assets set os = coalesce(nullif(left(btrim(coalesce(r->>'os', '')), 60), ''), os), os_version = coalesce(nullif(left(btrim(coalesce(r->>'os_version', '')), 60), ''), os_version),
           encrypted = case when r ? 'encrypted' then lower(btrim(r->>'encrypted')) ~ b else encrypted end,
           av_ok = case when r ? 'av' then lower(btrim(r->>'av')) ~ b else av_ok end,
           mdm = case when r ? 'mdm' then lower(btrim(r->>'mdm')) ~ b else coalesce(mdm, true) end,
           last_patch_on = coalesce(case when r->>'patched_on' ~ '^\d{4}-\d{2}-\d{2}' then left(r->>'patched_on', 10)::date end, last_patch_on),
           last_seen_on = coalesce(case when r->>'last_seen' ~ '^\d{4}-\d{2}-\d{2}' then left(r->>'last_seen', 10)::date end, last_seen_on),
           hostname = coalesce(hostname, nullif(left(btrim(coalesce(r->>'hostname', '')), 120), ''))
     where id = aid;
    n := n + 1;
  end loop;
  insert into public.it_settings(company_id, ep_import_at, ep_import_n) values (p_company, now(), n)
  on conflict (company_id) do update set ep_import_at = now(), ep_import_n = n, updated_at = now();
  return jsonb_build_object('updated', n, 'unmatched', miss);
end $$;

create or replace function public.it_endpoint_report(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare pd int; sd int; td date := public.riyadh_today();
begin
  perform public.it_need(p_company);
  select coalesce(max(patch_days), 30), coalesce(max(ep_stale_days), 14) into pd, sd from public.it_settings where company_id = p_company;
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'tag', a.tag, 'kind', a.kind, 'os', concat_ws(' ', a.os, a.os_version), 'employee', e.full_name, 'byod', a.byod,
      'encrypted', a.encrypted, 'av', a.av_ok, 'mdm', a.mdm, 'patched', a.last_patch_on, 'seen', a.last_seen_on,
      'issues', array_remove(array[case when a.encrypted is not true then 'encryption' end, case when a.av_ok is not true then 'antivirus' end,
                 case when a.last_patch_on is null or a.last_patch_on < td - pd then 'patch' end, case when a.mdm is not true and not a.byod then 'mdm' end,
                 case when a.last_seen_on is not null and a.last_seen_on < td - sd then 'stale' end], null)) order by a.tag)
    from public.it_assets a left join public.employees e on e.id = a.employee_id
   where a.company_id = p_company and a.kind in ('laptop','desktop','phone','tablet','server') and a.status in ('in_stock','assigned','repair')), '[]');
end $$;

-- when the data was last refreshed; «late» = the last import is older than the company's limit (or never ran while devices exist)
create or replace function public.it_endpoint_freshness(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare s public.it_settings; dev int;
begin
  perform public.it_need(p_company);
  select * into s from public.it_settings where company_id = p_company;
  select count(*) into dev from public.it_assets where company_id = p_company and kind in ('laptop','desktop','phone','tablet','server') and status in ('in_stock','assigned','repair');
  return jsonb_build_object('at', s.ep_import_at, 'rows', s.ep_import_n, 'stale_days', coalesce(s.ep_stale_days, 14), 'devices', dev,
    'late', dev > 0 and (s.ep_import_at is null or s.ep_import_at < now() - make_interval(days => coalesce(s.ep_stale_days, 14))));
end $$;
create or replace function public.it_ep_stale_set(p_company uuid, p_days int) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.it_need(p_company);
  if p_days is null or p_days < 1 or p_days > 90 then raise exception 'المدة بين يوم و90 يوما'; end if;
  insert into public.it_settings(company_id, ep_stale_days) values (p_company, p_days)
  on conflict (company_id) do update set ep_stale_days = p_days, updated_at = now();
end $$;
revoke all on function public.it_endpoint_freshness(uuid), public.it_ep_stale_set(uuid, int) from public, anon;
grant execute on function public.it_endpoint_freshness(uuid), public.it_ep_stale_set(uuid, int) to authenticated;

notify pgrst, 'reload schema';
