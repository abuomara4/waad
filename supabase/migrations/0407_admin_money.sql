-- 0407: the admin site: money and activation (the owner's review of 1 January 2027, notes 1 to 8, 12 to 17).
alter table public.platform_plans add column if not exists price_per text not null default 'month' check (price_per in ('month', 'year')), add column if not exists no_tier_ok boolean not null default false;
update public.platform_plans set price_per = 'year' where period_days >= 300 and price_per = 'month';
-- a plan saved without a level stays as it is for whoever holds it today; from now on a level is asked for, and a plan without one is the lowest, not the highest
update public.platform_plans set no_tier_ok = true where tier is null and not coalesce(legacy, false) and not no_tier_ok;
alter table public.platform_payments add column if not exists ref text check (length(ref) <= 80), add column if not exists reason text check (length(reason) <= 300),
  add column if not exists sub_before jsonb, add column if not exists inv_data jsonb;

-- ================= 1. one end date for a trial =================
create or replace function public.sub_ended_on(s public.company_subscriptions) returns date language sql stable set search_path = public as $$
  select case when s.status in ('trial', 'active') and public.sub_live_until(s) < public.riyadh_today() then public.sub_live_until(s) end
$$;
-- a warning already sent for an earlier date is sent again for the right one (purge_notices_due compares the date itself)

-- ================= 2. helpers =================
-- a plan's prices by the month: a yearly price is already ten months (the year paid once)
create or replace function public.plan_month(p public.platform_plans) returns public.platform_plans language plpgsql immutable set search_path = public as $$
begin
  if p.price_per = 'year' then p.price := p.price / 10; p.extra_price := p.extra_price / 10; end if;
  return p;
end $$;
-- why something was done outside the rule: in the Waad team's log, never in the customer's
create or replace function public.platform_why(p_company uuid, p_what text, p_reason text) returns void language plpgsql security definer set search_path = public as $$
begin
  insert into public.platform_log(by_user, by_name, area, act, ref, co, co_name, ch)
  values (auth.uid(), (select coalesce(a.username, u.email::text) from auth.users u left join public.platform_admins a on a.user_id = u.id where u.id = auth.uid()), 'company_subscriptions', 'edit', p_company::text, p_company,
    (select name from public.companies where id = p_company), jsonb_build_object('why', p_what || ': ' || left(btrim(p_reason), 300)));
end $$;
-- a subscription starts with its plan, its contract, its payment and its last day; the platform's owner may except one, in writing
create or replace function public.sub_gate(p_company uuid, p_plan uuid, p_end date, p_paid boolean, p_reason text) returns void language plpgsql security definer set search_path = public as $$
declare m text[] := '{}';
begin
  if p_plan is null then m := m || 'الباقة'::text; end if;
  if not exists(select 1 from public.platform_contracts where company_id = p_company and kind = 'subscription') then m := m || 'العقد'::text; end if;
  if not coalesce(p_paid, false) then m := m || 'الدفعة'::text; end if;
  if p_end is null then m := m || 'تاريخ النهاية'::text; end if;
  if cardinality(m) = 0 then return; end if;
  if nullif(btrim(p_reason), '') is null then raise exception 'لا يُفعّل الاشتراك قبل اكتمال: %. وللاستثناء يكتب مالك المنصة السبب', array_to_string(m, '، '); end if;
  if not public.platform_is_super() then raise exception 'التفعيل قبل اكتمال (%) يعتمده مالك منصة وعد', array_to_string(m, '، ') using errcode = '42501'; end if;
  perform public.platform_why(p_company, 'تفعيل دون: ' || array_to_string(m, '، '), p_reason);
end $$;
revoke all on function public.plan_month(public.platform_plans), public.platform_why(uuid, text, text), public.sub_gate(uuid, uuid, date, boolean, text) from public, anon, authenticated;

-- ================= 3. activation =================
drop function if exists public.platform_set_subscription(uuid, text, text[], text, date, integer, text, date, integer);
drop function if exists public.platform_set_subscription(uuid, text, text[], text, date, integer, text, date);
drop function if exists public.platform_set_subscription(uuid, text, text[], text, date, integer, text);
create or replace function public.platform_set_subscription(p_company uuid, p_plan text, p_modules text[], p_status text, p_trial_ends date, p_max_users integer, p_note text,
  p_sub_ends date default null, p_max_employees integer default null, p_reason text default null) returns void language plpgsql security definer set search_path = public as $$
declare s public.company_subscriptions;
begin
  perform public.platform_need('subs'); perform public.platform_guard();
  if not exists(select 1 from public.companies where id = p_company) then raise exception 'المنشأة غير موجودة'; end if;
  if coalesce(cardinality(p_modules), 0) = 0 then raise exception 'اختر قسماً واحداً على الأقل'; end if;
  select * into s from public.company_subscriptions where company_id = p_company for update;
  if p_status = 'active' and s.status is distinct from 'active' then
    perform public.sub_gate(p_company, s.plan_id, p_sub_ends, exists(select 1 from public.platform_payments where company_id = p_company), p_reason);
  elsif p_status = 'trial' and p_trial_ends is null and (s.status is distinct from 'trial' or s.trial_ends is not null) then raise exception 'حدد تاريخ نهاية التجربة';
  end if;
  insert into public.company_subscriptions(company_id, plan, modules, status, trial_ends, max_users, note, sub_ends, max_employees, updated_at)
  values (p_company, coalesce(nullif(trim(p_plan), ''), 'custom'), p_modules, p_status, p_trial_ends, p_max_users, nullif(trim(p_note), ''), p_sub_ends, p_max_employees, now())
  on conflict (company_id) do update set plan = excluded.plan, modules = excluded.modules, status = excluded.status, trial_ends = excluded.trial_ends, max_users = excluded.max_users, note = excluded.note,
    sub_ends = excluded.sub_ends, max_employees = excluded.max_employees, updated_at = now();
end $$;
drop function if exists public.platform_approve(uuid, text, integer, uuid);
drop function if exists public.platform_approve(uuid, text, integer);
create or replace function public.platform_approve(p_company uuid, p_status text, p_days integer, p_plan uuid default null, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare pl public.platform_plans; v_end date := case when p_days is not null then public.riyadh_today() + p_days end; pid uuid; paid boolean;
begin
  perform public.platform_need('subs'); perform public.platform_guard();
  if p_status not in ('trial','active') then raise exception 'اختر تجربة أو اشتراك'; end if;
  select plan_id into pid from public.company_subscriptions where company_id = p_company for update;
  if not found then raise exception 'المنشأة غير موجودة'; end if;
  if p_plan is not null then
    select * into pl from public.platform_plans where id = p_plan and active;
    if not found then raise exception 'الباقة غير موجودة'; end if;
    pid := pl.id;
  end if;
  if p_status = 'active' and pid is null then raise exception 'اختر الباقة قبل قبول الاشتراك'; end if;
  if p_days is not null and (p_days < 1 or p_days > 3660) then raise exception 'المدة من يوم إلى ١٠ سنوات'; end if;
  if p_status = 'trial' and p_days is null then raise exception 'حدد مدة التجربة'; end if;
  paid := exists(select 1 from public.platform_payments where company_id = p_company);
  if p_status = 'active' then perform public.sub_gate(p_company, pid, v_end, paid, p_reason); end if;
  update public.company_subscriptions
     set status = p_status, plan_id = pid, plan = case when p_status = 'trial' then 'trial' when pl.id is not null then pl.name when plan = 'trial' then 'اشتراك' else plan end,
         trial_ends = case when p_status = 'trial' then v_end end, sub_ends = case when p_status = 'active' then v_end end, updated_at = now()
   where company_id = p_company;
  if pl.id is not null and p_status = 'active' then
    update public.company_subscriptions set modules = coalesce(pl.modules, modules), max_users = coalesce(pl.max_users, max_users), max_employees = pl.max_employees,
           unpaid_from = case when paid then null
             else coalesce((select starts_on from public.platform_contracts where company_id = p_company and kind = 'subscription' order by starts_on desc limit 1), public.riyadh_today()) end
     where company_id = p_company;
  end if;
end $$;
-- free days are written down with their reason; a trial stopped and started again stays a trial
drop function if exists public.platform_quick(uuid, text, integer);
create or replace function public.platform_quick(p_company uuid, p_action text, p_days integer default null, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare s public.company_subscriptions;
begin
  perform public.platform_need('subs'); perform public.platform_guard();
  select * into s from public.company_subscriptions where company_id = p_company for update;
  if not found then raise exception 'المنشأة غير موجودة'; end if;
  if p_action = 'extend' then
    if coalesce(p_days, 0) < 1 or p_days > 3660 then raise exception 'المدة من يوم إلى ١٠ سنوات'; end if;
    if nullif(btrim(p_reason), '') is null then raise exception 'اكتب سبب التمديد'; end if;
    if s.status = 'active' and s.bill_mode = 'instalments' and s.contract_start is not null then perform public.inst_shift(p_company, p_days);   -- 0351
    elsif s.status = 'trial' then
      update public.company_subscriptions set trial_ends = greatest(coalesce(trial_ends, public.riyadh_today()), public.riyadh_today()) + p_days, updated_at = now() where company_id = p_company;
    elsif s.status = 'active' then
      update public.company_subscriptions set sub_ends = greatest(coalesce(sub_ends, public.riyadh_today()), public.riyadh_today()) + p_days, updated_at = now() where company_id = p_company;
    else raise exception 'التمديد للتجربة أو الاشتراك فقط'; end if;
    perform public.platform_why(p_company, 'تمديد ' || p_days || ' يوم', p_reason);
  elsif p_action = 'suspend' then
    update public.company_subscriptions set status = 'suspended', updated_at = now() where company_id = p_company;
  elsif p_action = 'resume' then
    update public.company_subscriptions set status = case when sub_ends is not null or (plan_id is not null and trial_ends is null) then 'active' else 'trial' end, updated_at = now() where company_id = p_company;
  else raise exception 'إجراء غير معروف'; end if;
end $$;

-- ================= 4. payments =================
-- what the period costs: the plan for the company's employees, its extra space, a year paid once = ten months
create or replace function public.pay_expected(p_company uuid, p_plan uuid, p_days integer, p_bill text) returns numeric language plpgsql stable security definer set search_path = public as $$
declare pl public.platform_plans; m numeric;
begin
  select * into pl from public.platform_plans where id = coalesce(p_plan, (select plan_id from public.company_subscriptions where company_id = p_company));
  if pl.id is null or coalesce(p_days, 0) <= 0 then return null; end if;
  pl := public.plan_month(pl);
  m := public.plan_quote(pl.price, pl.included_employees, pl.extra_price, public.sub_employees(p_company)) + public.storage_month(p_company);
  return round(case when p_bill = 'm' then m when p_days >= 360 then m * 10 * p_days / case when p_days between 360 and 366 then p_days else 365 end
    else m * p_days / case when p_days between 28 and 31 then p_days else 30 end end, 2);
end $$;
revoke all on function public.pay_expected(uuid, uuid, integer, text) from public, anon, authenticated;
drop function if exists public.platform_add_payment(uuid, numeric, date, text, uuid, integer, text, text);
create or replace function public.platform_add_payment(p_company uuid, p_amount numeric, p_paid_on date, p_method text, p_plan uuid, p_days integer, p_note text, p_bill text default null,
  p_ref text default null, p_reason text default null, p_again boolean default false) returns void language plpgsql security definer set search_path = public as $$
declare pl public.platform_plans; s public.company_subscriptions; v_days int := p_days; v_from date; v_on date := coalesce(p_paid_on, public.riyadh_today()); pay uuid; want numeric; why text := nullif(btrim(p_reason), ''); running boolean;
begin
  perform public.platform_need('billing'); perform public.platform_guard();
  if coalesce(p_amount, 0) <= 0 then raise exception 'اكتب المبلغ'; end if;
  if p_bill is not null and p_bill not in ('y','m') then raise exception 'طريقة الدفع غير معروفة' using errcode = '22023'; end if;
  if v_on > public.riyadh_today() then raise exception 'تاريخ الدفع في المستقبل: سجّل الدفعة يوم وصولها'; end if;
  if coalesce(p_method, 'transfer') = 'transfer' and nullif(btrim(p_ref), '') is null then raise exception 'اكتب رقم الحوالة أو مرجعها'; end if;
  perform pg_advisory_xact_lock(hashtext('waad_pay_' || p_company));
  if not coalesce(p_again, false) and exists(select 1 from public.platform_payments where company_id = p_company and amount = p_amount and paid_on = v_on) then
    raise exception 'دفعة بالمبلغ نفسه واليوم نفسه مسجلة من قبل. إن كانت دفعة أخرى فأكّد ذلك'; end if;
  if p_plan is not null then select * into pl from public.platform_plans where id = p_plan; v_days := coalesce(v_days, pl.period_days); end if;
  if v_days = 0 then v_days := null; end if;   -- 0351: 0 = no extension (the difference of a plan change)
  select * into s from public.company_subscriptions where company_id = p_company for update;
  running := s.bill_mode = 'instalments' and s.contract_start is not null and exists(select 1 from public.sub_instalments where company_id = p_company and contract_start = s.contract_start and paid_on is null);
  if p_bill = 'm' or v_days is not null then
    if s.status is distinct from 'active' then perform public.sub_gate(p_company, coalesce(p_plan, s.plan_id), v_on, true, why); end if;
    -- less than the price only with the owner's written reason; an instalment of a running contract is checked by inst_pay
    if not (p_bill is not distinct from 'm' and coalesce(running, false)) then
      want := public.pay_expected(p_company, p_plan, coalesce(v_days, 30), p_bill);
      if want is not null and p_amount < want - 1 then
        if why is null then raise exception 'المبلغ أقل من سعر الباقة (%). للخصم يكتب مالك المنصة السبب', to_char(want, 'FM999,999,990.00'); end if;
        if not public.platform_is_super() then raise exception 'الخصم يعتمده مالك منصة وعد' using errcode = '42501'; end if;
        perform public.platform_why(p_company, 'خصم: ' || to_char(p_amount, 'FM999,999,990.00') || ' بدل ' || to_char(want, 'FM999,999,990.00'), why);
      end if;
    end if;
  end if;
  insert into public.platform_payments(company_id, amount, paid_on, method, plan_id, days, note, ref, reason, sub_before)
  values (p_company, p_amount, v_on, coalesce(p_method, 'transfer'), p_plan, v_days, nullif(trim(p_note), ''), nullif(btrim(p_ref), ''), why,
    (select jsonb_object_agg(k, v) from jsonb_each(to_jsonb(s)) e(k, v) where k in ('status','sub_ends','trial_ends','plan','plan_id','modules','max_users','max_employees','bill_mode','contract_start','contract_end','monthly_amount','unpaid_from','billed_employees')))
  returning id into pay;
  if p_bill = 'm' then
    perform public.inst_pay(p_company, pay, p_amount, v_on, true);
    update public.platform_payments set period_from = (select min(due_on) from public.sub_instalments where payment_id = pay),
      period_to = (select sub_ends - case when sub_ends < contract_end then 1 else 0 end from public.company_subscriptions where company_id = p_company) where id = pay;
    update public.company_subscriptions set status = 'active', trial_ends = null,
      plan_id = coalesce(p_plan, plan_id), plan = coalesce(pl.name, case when plan = 'trial' then 'اشتراك' else plan end),
      modules = coalesce(pl.modules, modules), max_users = coalesce(pl.max_users, max_users),
      max_employees = case when p_plan is not null then pl.max_employees else max_employees end, unpaid_from = null, updated_at = now()
     where company_id = p_company;
  elsif v_days is not null then
    v_from := greatest(public.riyadh_today() - 1, case when s.status = 'active' then coalesce(s.sub_ends, public.riyadh_today() - 1) else public.riyadh_today() - 1 end);
    -- 0351: the period approved before any payment is the one being paid, not an extra one
    if s.unpaid_from is not null and (s.sub_ends is null or s.sub_ends + coalesce((select grace_days from public.platform_settings where id), 15) >= v_on) then v_from := s.unpaid_from - 1; end if;
    update public.platform_payments set period_from = v_from + 1, period_to = v_from + v_days where id = pay;
    update public.company_subscriptions set status = 'active', sub_ends = v_from + v_days, trial_ends = null,
      plan_id = coalesce(p_plan, plan_id), plan = coalesce(pl.name, case when plan = 'trial' then 'اشتراك' else plan end),
      modules = coalesce(pl.modules, modules), max_users = coalesce(pl.max_users, max_users),
      max_employees = case when p_plan is not null then pl.max_employees else max_employees end,
      bill_mode = case when p_bill = 'y' then 'year' else bill_mode end,
      contract_start = case when p_bill = 'y' then v_from + 1 else contract_start end,
      contract_end = case when p_bill = 'y' then v_from + v_days else contract_end end,
      monthly_amount = case when p_bill = 'y' then null else monthly_amount end, unpaid_from = null,
      billed_employees = case when p_plan is not null then public.sub_employees(p_company) else billed_employees end, updated_at = now()
     where company_id = p_company;
  end if;
end $$;
-- a deleted payment gives back the time it bought; the first one puts the company back where it stood
create or replace function public.platform_delete_payment(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare co uuid; p public.platform_payments; s public.company_subscriptions; b jsonb;
begin
  perform public.platform_need('billing'); perform public.platform_guard();
  select * into p from public.platform_payments where id = p_id for update;
  if p.id is null then return; end if;
  if exists(select 1 from public.platform_refunds where payment_id = p_id) then raise exception 'رُدّ جزء من هذه الدفعة للعميل، فلا تُحذف'; end if;   -- 0353
  insert into public.platform_payments_void(id, for_company, company_name, inv_no, data, voided_by)
  values (p.id, p.company_id, coalesce((select name from public.companies where id = p.company_id), p.company_name), p.inv_no, to_jsonb(p), (select auth.uid()))
  on conflict (id) do nothing;
  update public.sub_instalments set paid_on = null, payment_id = null where payment_id = p_id returning company_id into co;
  delete from public.platform_payments where id = p_id;
  if co is not null then perform public.inst_sync(co); return; end if;
  if p.days is null or p.period_to is null then return; end if;
  select * into s from public.company_subscriptions where company_id = p.company_id for update;
  if s.company_id is null or s.status not in ('active', 'suspended') or s.sub_of is not null or s.sub_ends is null or s.sub_ends < p.period_to then return; end if;
  b := p.sub_before;
  if b is not null and (b->>'status' <> 'active' or b->>'sub_ends' is null) and not exists(select 1 from public.platform_payments where company_id = p.company_id and days is not null) then
    update public.company_subscriptions set status = case when s.status = 'suspended' then 'suspended' else b->>'status' end, sub_ends = (b->>'sub_ends')::date, trial_ends = (b->>'trial_ends')::date, plan = b->>'plan', plan_id = (b->>'plan_id')::uuid,
      modules = array(select jsonb_array_elements_text(b->'modules')), max_users = (b->>'max_users')::int, max_employees = (b->>'max_employees')::int, bill_mode = b->>'bill_mode', contract_start = (b->>'contract_start')::date,
      contract_end = (b->>'contract_end')::date, monthly_amount = (b->>'monthly_amount')::numeric, unpaid_from = (b->>'unpaid_from')::date, billed_employees = (b->>'billed_employees')::int, updated_at = now() where company_id = p.company_id;
  else
    update public.platform_payments set period_from = period_from - p.days, period_to = period_to - p.days where company_id = p.company_id and days is not null and period_from > p.period_to;
    update public.company_subscriptions set sub_ends = s.sub_ends - p.days, updated_at = now(),
      contract_start = case when s.bill_mode = 'year' and s.contract_start = p.period_from and b is not null then (b->>'contract_start')::date when s.bill_mode = 'year' and s.contract_start > p.period_to then s.contract_start - p.days else s.contract_start end,
      contract_end = case when s.bill_mode = 'year' and s.contract_start = p.period_from and b is not null then (b->>'contract_end')::date when s.bill_mode = 'year' and s.contract_start > p.period_to then s.contract_end - p.days else s.contract_end end
     where company_id = p.company_id;
  end if;
end $$;

-- ================= 5. an issued invoice keeps its seller, its customer and its tax =================
create or replace function public.inv_snapshot(p_company uuid, p_name text) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('rate', case when s.inv_vat is not null then s.inv_vat_rate else 0 end, 'tax', s.inv_vat is not null,
    'seller', jsonb_build_object('name', coalesce(s.inv_name, 'وعد'), 'vat', s.inv_vat, 'cr', s.inv_cr, 'address', s.inv_address),
    'buyer', (select jsonb_build_object('name', coalesce(c.name, p_name), 'vat', c.vat_no, 'cr', c.cr_no, 'city', c.city) from (select 1) o left join public.companies c on c.id = p_company))
    from public.platform_settings s where s.id
$$;
revoke all on function public.inv_snapshot(uuid, text) from public, anon, authenticated;
create or replace function public.platform_payments_snapshot() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then new.inv_data := public.inv_snapshot(new.company_id, new.company_name);
  elsif old.inv_data is not null and new.inv_data is distinct from old.inv_data then raise exception 'بيانات الفاتورة الصادرة لا تتغير'; end if;
  return new;
end $$;
revoke all on function public.platform_payments_snapshot() from public, anon, authenticated;
drop trigger if exists platform_payments_snapshot on public.platform_payments;
create trigger platform_payments_snapshot before insert or update on public.platform_payments for each row execute function public.platform_payments_snapshot();
-- the invoices before today kept no copy: they are fixed as they read today, and say so («since»)
update public.platform_payments set inv_data = public.inv_snapshot(company_id, company_name) || jsonb_build_object('since', public.riyadh_today()) where inv_data is null;

-- ================= 6. rights, levels, and the screens that read the trial's end =================
do $$
declare x text[]; d text; f regprocedure;
begin
  foreach x slice 1 in array array[
    ['public.waad_invoice(uuid)', 'rate := case when s.inv_vat is not null then s.inv_vat_rate else 0 end;', 'p.inv_data := coalesce(p.inv_data, public.inv_snapshot(p.company_id, p.company_name)); rate := (p.inv_data->>''rate'')::numeric;'],
    ['public.waad_invoice(uuid)', '''tax'', s.inv_vat is not null,', '''tax'', (p.inv_data->>''tax'')::boolean,'],
    ['public.waad_invoice(uuid)', '''seller'', jsonb_build_object(''name'', coalesce(s.inv_name, ''وعد''), ''vat'', s.inv_vat, ''cr'', s.inv_cr, ''address'', s.inv_address),', '''seller'', p.inv_data->''seller'',  ''ref'', p.ref,'],
    ['public.waad_invoice(uuid)', '''buyer'', jsonb_build_object(''name'', coalesce(c.name, p.company_name), ''vat'', c.vat_no, ''cr'', c.cr_no, ''city'', c.city));', '''buyer'', p.inv_data->''buyer'');'],
    ['public.platform_payments_list(date, date)', 'perform public.platform_guard();', 'perform public.platform_need(''billing''); perform public.platform_guard();'],
    ['public.platform_tickets(text)', 'perform public.platform_guard();', 'perform public.platform_need(''support''); perform public.platform_guard();'],
    ['public.tier_ok(uuid, text)', 'or pl.legacy or pl.tier is null then true', 'or pl.legacy or (pl.tier is null and pl.no_tier_ok) then true'],
    ['public.platform_activity()', '''ends'', case when s.status = ''trial'' then s.trial_ends else s.sub_ends end,', '''ends'', public.sub_renew_on(s),'],
    ['public.platform_activity()', '(case when (case when s.status = ''trial'' then s.trial_ends else s.sub_ends end) between', '(case when public.sub_live_until(s) between'],
    ['public.platform_change_plan(uuid, uuid, boolean)', 'n := public.sub_employees(p_company);', 'pl := public.plan_month(pl); n := public.sub_employees(p_company);'],
    ['public.platform_group_of(uuid)', 'select * into pl from public.platform_plans where id = sb.plan_id;', 'select * into pl from public.platform_plans where id = sb.plan_id; pl := public.plan_month(pl);'],
    ['public.card_pay_start(uuid, uuid, boolean)', 'if not found then raise exception ''الباقة غير متاحة للدفع بالبطاقة''; end if;', 'if not found then raise exception ''الباقة غير متاحة للدفع بالبطاقة''; end if; pl := public.plan_month(pl);'],
    ['public.card_plans(uuid)', 'from public.platform_plans p where p.active', 'from (select (public.plan_month(y)).* from public.platform_plans y) p where p.active'],
    ['public.platform_headcount_over()', 'pl.included_employees inc, pl.extra_price ex,', 'pl.included_employees inc, (public.plan_month(pl)).extra_price ex,'],
    ['public.platform_act()', 'k in (''subject'',''body'',''reply'')', 'k in (''subject'',''body'',''reply'',''replies'')'],
    ['public.platform_act()', '|key_hash)$', '|key_hash|sub_before|inv_data)$']] loop
    f := x[1]::regprocedure; d := pg_get_functiondef(f);
    if position(x[3] in d) > 0 then continue; end if;
    if (length(d) - length(replace(d, x[2], ''))) / length(x[2]) <> 1 then raise exception '0407: % is not as expected: %', x[1], left(x[2], 60); end if;
    execute replace(d, x[2], x[3]);
  end loop;
end $$;
-- a level and the kind of price are asked for with every plan
create or replace function public.platform_save_plan(p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; m text[] := case when jsonb_typeof(p->'modules') = 'array' then array(select jsonb_array_elements_text(p->'modules')) else array['hr','finance','sales','purch','stock','proj'] end;
        tr text := nullif(p->>'tier', ''); pp text := coalesce(nullif(p->>'price_per', ''), (select price_per from public.platform_plans where id = v), 'month');
begin
  perform public.platform_need('billing'); perform public.platform_guard();
  if nullif(trim(p->>'name'), '') is null then raise exception 'اكتب اسم الباقة'; end if;
  if coalesce(cardinality(m), 0) = 0 then raise exception 'اختر قسماً واحداً على الأقل'; end if;
  if tr is not null and tr not in ('asas','numow','riyada','enterprise') then raise exception 'مستوى الباقة غير صحيح'; end if;
  if tr is null and not exists(select 1 from public.platform_plans where id = v and tier is null and (legacy or no_tier_ok)) then raise exception 'اختر مستوى الباقة: به تُفتح مزاياها'; end if;
  if pp not in ('month','year') then raise exception 'السعر شهري أو سنوي'; end if;
  if v is null then
    insert into public.platform_plans(name, price, period_days, modules, max_users, max_employees, active, tier, included_employees, extra_price, price_per)
    values (trim(p->>'name'), coalesce((p->>'price')::numeric, 0), coalesce((p->>'period_days')::int, case pp when 'year' then 365 else 30 end), m, nullif(p->>'max_users', '')::int,
            nullif(p->>'max_employees', '')::int, coalesce((p->>'active')::boolean, true), tr, nullif(p->>'included_employees', '')::int, nullif(p->>'extra_price', '')::numeric, pp)
    returning id into v;
  else
    update public.platform_plans set name = trim(p->>'name'), price = coalesce((p->>'price')::numeric, 0), period_days = coalesce((p->>'period_days')::int, 30),
      modules = m, max_users = nullif(p->>'max_users', '')::int, max_employees = nullif(p->>'max_employees', '')::int, active = coalesce((p->>'active')::boolean, true),
      tier = tr, included_employees = nullif(p->>'included_employees', '')::int, extra_price = nullif(p->>'extra_price', '')::numeric, price_per = pp where id = v;
  end if;
  return v;
exception when unique_violation then raise exception 'اسم الباقة مستخدم مسبقاً';
end $$;

-- ================= 7. every reply of a support request is kept =================
alter table public.support_tickets add column if not exists replies jsonb not null default '[]'::jsonb;
update public.support_tickets set replies = jsonb_build_array(jsonb_build_object('at', replied_at, 'body', reply)) where reply is not null and replies = '[]'::jsonb;
create or replace function public.platform_reply_ticket(p_id uuid, p_reply text, p_status text) returns void language plpgsql security definer set search_path = public as $$
declare r text := nullif(trim(p_reply), '');
begin
  perform public.platform_need('support'); perform public.platform_guard();
  if p_status not in ('open','answered','closed') then raise exception 'حالة غير معروفة'; end if;
  update public.support_tickets set status = p_status, replied_by = case when r is not null then auth.uid() else replied_by end,
      replied_at = case when r is not null and r is distinct from reply then now() else replied_at end,
      reply_notified_at = case when r is not null and r is distinct from reply then null else reply_notified_at end,
      replies = case when r is not null and r is distinct from reply then replies || jsonb_build_object('at', now(), 'body', r, 'by', (select a.username from public.platform_admins a where a.user_id = auth.uid())) else replies end,
      reply = coalesce(r, reply)
   where id = p_id;
  if not found then raise exception 'الطلب غير موجود'; end if;
end $$;
-- the customer reads them all, newest last, in the same place
create or replace function public.ticket_replies(p_replies jsonb, p_last text) returns text language sql stable set search_path = public set timezone = 'Asia/Riyadh' as $$
  select case when jsonb_array_length(coalesce(p_replies, '[]')) < 2 then p_last
    else (select string_agg(to_char((x->>'at')::timestamptz, 'YYYY-MM-DD HH24:MI') || E'\n' || (x->>'body'), E'\n\n' order by o) from jsonb_array_elements(p_replies) with ordinality e(x, o)) end
$$;
revoke all on function public.ticket_replies(jsonb, text) from public, anon, authenticated;
do $$
declare d text := pg_get_functiondef('public.support_mine(uuid)'::regprocedure); a text := 't.status, t.reply, t.replied_at'; b text := 't.status, public.ticket_replies(t.replies, t.reply), t.replied_at';
begin
  if position(b in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception '0407: support_mine is not as expected'; end if;
  execute replace(d, a, b);
end $$;
create or replace function public.platform_ticket_thread(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_need('support'); perform public.platform_guard();
  return coalesce((select replies from public.support_tickets where id = p_id), '[]'::jsonb);
end $$;

do $$ declare f regprocedure; begin
  for f in select oid::regprocedure from pg_proc where pronamespace = 'public'::regnamespace and proname in ('platform_set_subscription','platform_approve','platform_quick','platform_add_payment','platform_delete_payment','platform_save_plan','platform_reply_ticket','platform_ticket_thread') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop; end $$;
notify pgrst, 'reload schema';
