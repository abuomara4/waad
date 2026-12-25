-- 0351: the seller's side of a subscription (review of 2026-12-25 from the seller's, the merchant's and the user's side).
-- 1. The first payment covers the period from the approval (or the contract's start); it no longer adds a year after the days approval gave.
-- 2. A payment on a yearly contract paid monthly covers whole instalments; a smaller amount no longer marks one as paid.
-- 3. The number of employees a price was set for is kept; companies above it are listed with the monthly difference.
-- 4. Changing the plan mid-term is one action: the plan, its departments and limits, the unpaid instalments, and the difference to collect.
-- 5. An invoice number is never used twice; a deleted payment stays in a record.
-- 6. Extra file space is part of the price suggested.
-- 7. Free days on a contract paid monthly move the remaining instalments and the contract's end.
-- 8. Approving a subscription applies the plan's departments and limits.
-- 9. A contract paid monthly is a yearly contract: renewal reminders follow its real end.
-- 10-11. The team is told daily when the list of late or ended companies changes; every list shows the real phase.

alter table public.company_subscriptions add column if not exists unpaid_from date;       -- approved before any payment: the period to be paid starts here
alter table public.company_subscriptions add column if not exists billed_employees int;   -- employees the present price was set for
alter table public.platform_settings add column if not exists follow_sig text;            -- the last late/ended list e-mailed to the team

create or replace function public.g51_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i] in src) = 0 then raise exception '0351: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    src := replace(src, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.g51_patch(regprocedure, text[]) from public, anon, authenticated;

create or replace function public.sub_employees(p_company uuid) returns int language sql stable security definer set search_path = public as $$
  select count(*)::int from public.employees where company_id in (select public.sub_pool(p_company)) and (end_date is null or end_date >= public.riyadh_today())
$$;
-- extra file space: 49 SAR a month for each 50 GB, VAT included (the published price, 0206)
create or replace function public.storage_month(p_company uuid) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce((select extra_storage_gb / 50 * 49 from public.company_subscriptions where company_id = public.sub_lead(p_company)), 0)::numeric
$$;
-- the day the customer has to renew: a yearly contract paid monthly ends with its contract, not with the next instalment
create or replace function public.sub_renew_on(s public.company_subscriptions) returns date language sql stable set search_path = public as $$
  select case when s.status = 'active' and s.bill_mode = 'instalments' then coalesce(s.contract_end, s.sub_ends) else public.sub_live_until(s) end
$$;

-- ---------- 5. invoice numbers ----------
create table if not exists public.platform_inv_seq (yr text primary key, last int not null);
alter table public.platform_inv_seq enable row level security;
revoke all on public.platform_inv_seq from anon, authenticated;
create table if not exists public.platform_payments_void (id uuid primary key, for_company uuid, company_name text, inv_no text, data jsonb not null, voided_by uuid, voided_at timestamptz not null default now());
create index if not exists platform_payments_void_company on public.platform_payments_void(for_company);
alter table public.platform_payments_void enable row level security;
revoke all on public.platform_payments_void from anon, authenticated;
create or replace function public.platform_payments_number() returns trigger language plpgsql security definer set search_path = public as $$
declare y text := to_char(coalesce(new.paid_on, current_date), 'YYYY'); n int; m int;
begin
  if new.inv_no is null then
    perform pg_advisory_xact_lock(hashtext('waad_inv_' || y));
    select coalesce(max(substr(inv_no, 8)::int), 0) into m from public.platform_payments where inv_no like 'W-' || y || '-%';
    insert into public.platform_inv_seq(yr, last) values (y, m + 1) on conflict (yr) do update set last = greatest(platform_inv_seq.last, m) + 1 returning last into n;
    new.inv_no := 'W-' || y || '-' || public.pad_no(n, 4);
  end if;
  return new;
end $$;
create or replace function public.platform_delete_payment(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare co uuid;
begin
  perform public.platform_need('billing'); perform public.platform_guard();
  insert into public.platform_payments_void(id, for_company, company_name, inv_no, data, voided_by)
  select p.id, p.company_id, coalesce((select name from public.companies where id = p.company_id), p.company_name), p.inv_no, to_jsonb(p), (select auth.uid()) from public.platform_payments p where p.id = p_id
  on conflict (id) do nothing;
  update public.sub_instalments set paid_on = null, payment_id = null where payment_id = p_id returning company_id into co;
  delete from public.platform_payments where id = p_id;
  if co is not null then perform public.inst_sync(co); end if;
end $$;
create or replace function public.platform_payments_voided(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_need('billing'); perform public.platform_guard();
  return coalesce((select jsonb_agg(jsonb_build_object('inv_no', v.inv_no, 'amount', v.data->'amount', 'paid_on', v.data->>'paid_on', 'at', v.voided_at,
             'by', (select coalesce(a.username, u.email) from auth.users u left join public.platform_admins a on a.user_id = u.id where u.id = v.voided_by)) order by v.voided_at desc)
    from public.platform_payments_void v where v.for_company = p_company), '[]'::jsonb);
end $$;

-- ---------- 2. instalments: whole ones only ----------
drop function public.inst_pay(uuid, uuid, numeric, date);
create function public.inst_pay(p_company uuid, p_payment uuid, p_amount numeric, p_paid_on date, p_strict boolean default false) returns date
language plpgsql security definer set search_path = public as $$
declare s public.company_subscriptions; st date; r record; rest numeric := p_amount; k int := 0; gd int := coalesce((select grace_days from public.platform_settings where id), 15);
begin
  select * into s from public.company_subscriptions where company_id = p_company for update;
  if s.bill_mode = 'instalments' and s.contract_start is not null
     and exists(select 1 from public.sub_instalments where company_id = p_company and contract_start = s.contract_start and paid_on is null) then
    st := s.contract_start;
  else
    -- a new contract starts where the approved, still unpaid period started; else on the payment day, or the day after a subscription still running
    st := case when s.unpaid_from is not null and (s.sub_ends is null or s.sub_ends + gd >= p_paid_on) then s.unpaid_from
               when s.status = 'active' and s.sub_ends is not null and s.sub_ends >= p_paid_on then s.sub_ends + 1 else p_paid_on end;
    insert into public.sub_instalments(company_id, contract_start, n, due_on, amount)
    select p_company, st, g, public.inst_due(st, g), p_amount from generate_series(1, 12) g
    on conflict do nothing;
    update public.company_subscriptions set bill_mode = 'instalments', contract_start = st, contract_end = public.inst_due(st, 13) - 1,
           monthly_amount = p_amount, billed_employees = public.sub_employees(p_company), updated_at = now()
     where company_id = p_company;
  end if;
  for r in select n, amount from public.sub_instalments where company_id = p_company and contract_start = st and paid_on is null order by n loop
    exit when rest <= 0.01 or (rest + 0.01 < r.amount and (p_strict or k > 0));
    update public.sub_instalments set paid_on = p_paid_on, payment_id = p_payment where company_id = p_company and contract_start = st and n = r.n;
    rest := rest - r.amount; k := k + 1;
  end loop;
  if p_strict and (k = 0 or rest > 0.01) then
    raise exception 'المبلغ لا يساوي قسطا كاملا أو أكثر. القسط المستحق %، فسجّل المبلغ عندما يكتمل',
      (select amount from public.sub_instalments where company_id = p_company and contract_start = st and (paid_on is null or payment_id = p_payment) order by n limit 1); end if;
  return public.inst_sync(p_company);
end $$;
-- ---------- 7. free days on a contract paid monthly ----------
create or replace function public.inst_shift(p_company uuid, p_days int) returns void language plpgsql security definer set search_path = public as $$
declare s public.company_subscriptions;
begin
  select * into s from public.company_subscriptions where company_id = p_company for update;
  if s.bill_mode is distinct from 'instalments' or s.contract_start is null then return; end if;
  update public.sub_instalments set due_on = due_on + p_days where company_id = p_company and contract_start = s.contract_start and paid_on is null;
  update public.company_subscriptions set contract_end = contract_end + p_days, updated_at = now() where company_id = p_company;
  perform public.inst_sync(p_company);
end $$;

do $b$ begin
  perform public.g51_patch('public.platform_quick(uuid, text, integer)'::regprocedure, array[
    $q$    if s.status = 'trial' then$q$, $q$    if s.status = 'active' and s.bill_mode = 'instalments' and s.contract_start is not null then perform public.inst_shift(p_company, p_days);   -- 0351
    elsif s.status = 'trial' then$q$]);
  perform public.g51_patch('public.platform_payments_referral()'::regprocedure, array[
    $q$  if s.status = 'active' and s.sub_ends is not null then$q$, $q$  if s.status = 'active' and s.bill_mode = 'instalments' and s.contract_start is not null then perform public.inst_shift(c.referred_by, 30);   -- 0351
  elsif s.status = 'active' and s.sub_ends is not null then$q$]);
  -- ---------- 1, 3. recording a payment ----------
  perform public.g51_patch('public.platform_add_payment(uuid, numeric, date, text, uuid, integer, text, text)'::regprocedure, array[
    $q$v_days := coalesce(v_days, pl.period_days); end if;$q$, $q$v_days := coalesce(v_days, pl.period_days); end if;
  if v_days = 0 then v_days := null; end if;   -- 0351: 0 = no extension (the difference of a plan change)$q$,
    $q$perform public.inst_pay(p_company, pay, p_amount, v_on);$q$, $q$perform public.inst_pay(p_company, pay, p_amount, v_on, true);$q$,
    $q$else max_employees end, updated_at = now()
     where company_id = p_company;
  elsif$q$, $q$else max_employees end, unpaid_from = null, updated_at = now()
     where company_id = p_company;
  elsif$q$,
    $q$case when s.status = 'active' then coalesce(s.sub_ends, current_date - 1) else current_date - 1 end);$q$,
    $q$case when s.status = 'active' then coalesce(s.sub_ends, current_date - 1) else current_date - 1 end);
    -- 0351: the period approved before any payment is the one being paid, not an extra one
    if s.unpaid_from is not null and (s.sub_ends is null or s.sub_ends + coalesce((select grace_days from public.platform_settings where id), 15) >= v_on) then v_from := s.unpaid_from - 1; end if;$q$,
    $q$monthly_amount = case when p_bill = 'y' then null else monthly_amount end, updated_at$q$,
    $q$monthly_amount = case when p_bill = 'y' then null else monthly_amount end, unpaid_from = null,
      billed_employees = case when p_plan is not null then public.sub_employees(p_company) else billed_employees end, updated_at$q$]);
end $b$;

-- ---------- 8. approval with the plan's departments and limits; the period to be paid starts at the contract, else today ----------
create or replace function public.platform_approve(p_company uuid, p_status text, p_days integer, p_plan uuid) returns void
language plpgsql security definer set search_path = public as $$
declare pl public.platform_plans;
begin
  perform public.platform_need('subs');
  if not public.is_platform_admin() then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_plan is not null then
    select * into pl from public.platform_plans where id = p_plan and active;
    if not found then raise exception 'الباقة غير موجودة'; end if;
    update public.company_subscriptions set plan_id = pl.id where company_id = p_company;
  end if;
  perform public.platform_approve(p_company, p_status, p_days);
  if p_plan is not null and p_status = 'active' then
    update public.company_subscriptions set plan = pl.name, modules = coalesce(pl.modules, modules), max_users = coalesce(pl.max_users, max_users), max_employees = pl.max_employees,
           unpaid_from = case when exists(select 1 from public.platform_payments where company_id = p_company) then null
             else coalesce((select starts_on from public.platform_contracts where company_id = p_company and kind = 'subscription' order by starts_on desc limit 1), public.riyadh_today()) end
     where company_id = p_company;
  end if;
end $$;

-- ---------- 4. change of plan (or of headcount) mid-term ----------
create or replace function public.platform_change_plan(p_company uuid, p_plan uuid, p_apply boolean default false) returns jsonb language plpgsql security definer set search_path = public as $$
declare s public.company_subscriptions; pl public.platform_plans; n int; new_m numeric; old_m numeric; diff numeric; lft int; k int := 0; td date := public.riyadh_today(); inst boolean;
begin
  perform public.platform_need('subs'); perform public.platform_guard();
  select * into s from public.company_subscriptions where company_id = p_company for update;
  if not found then raise exception 'المنشأة غير موجودة'; end if;
  if s.sub_of is not null then raise exception 'اشتراك هذه المنشأة ضمن اشتراك المجموعة: غيّر الباقة من المنشأة التي تدفع'; end if;
  if s.status <> 'active' then raise exception 'تغيير الباقة للاشتراك المفعّل فقط'; end if;
  select * into pl from public.platform_plans where id = p_plan and active;
  if not found then raise exception 'الباقة غير موجودة'; end if;
  n := public.sub_employees(p_company);
  if pl.max_employees is not null and n > pl.max_employees then raise exception 'عدد الموظفين (%) أكثر من حد الباقة (%)', n, pl.max_employees; end if;
  if exists(select 1 from public.company_subscriptions where sub_of = p_company) and coalesce(pl.tier, '') <> 'enterprise' and not coalesce(pl.legacy, false) then
    raise exception 'المنشأة تدفع عن مجموعة، واشتراك المجموعة من باقة «مؤسسات»'; end if;
  inst := s.bill_mode is not distinct from 'instalments' and s.contract_start is not null;
  new_m := public.plan_quote(pl.price, pl.included_employees, pl.extra_price, n) + public.storage_month(p_company);
  if inst then
    old_m := s.monthly_amount;
    select count(*) into k from public.sub_instalments where company_id = p_company and contract_start = s.contract_start and paid_on is null and due_on > td;
  else
    -- a year paid once: what was paid for it, the rest of its days at the new price
    select p.amount / 10 into old_m from public.platform_payments p where p.company_id = p_company and p.days >= 180 order by p.paid_on desc, p.created_at desc limit 1;
    lft := greatest(0, coalesce(s.sub_ends - td, 0));
    if old_m is not null and lft > 0 then diff := greatest(0, round((new_m - old_m) * 10 * least(lft, 365) / 365, 2)); end if;
  end if;
  if p_apply then
    update public.company_subscriptions set plan_id = pl.id, plan = pl.name, modules = coalesce(pl.modules, modules), max_users = pl.max_users, max_employees = pl.max_employees,
           billed_employees = n, monthly_amount = case when inst then new_m else monthly_amount end, updated_at = now() where company_id = p_company;
    if inst then update public.sub_instalments set amount = new_m where company_id = p_company and contract_start = s.contract_start and paid_on is null and due_on > td; end if;
  end if;
  return jsonb_build_object('mode', case when inst then 'instalments' else 'year' end, 'employees', n, 'old_month', old_m, 'new_month', new_m, 'lines', k, 'days_left', lft, 'difference', diff, 'ends', public.sub_renew_on(s));
end $$;

-- what the payment form starts from
create or replace function public.platform_due(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_need('billing'); perform public.platform_guard();
  return (select jsonb_build_object('employees', public.sub_employees(p_company), 'plan_id', s.plan_id, 'storage_gb', s.extra_storage_gb, 'storage_month', public.storage_month(p_company), 'mode', s.bill_mode,
      'unpaid_from', s.unpaid_from, 'next', (select amount from public.sub_instalments i where i.company_id = p_company and i.contract_start = s.contract_start and s.bill_mode = 'instalments' and i.paid_on is null order by n limit 1))
    from public.company_subscriptions s where s.company_id = p_company);
end $$;
-- ---------- 3. more employees than the price was set for ----------
create or replace function public.platform_headcount_over() returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_need('billing'); perform public.platform_guard();
  return coalesce((select jsonb_agg(jsonb_build_object('company_id', x.id, 'name', x.name, 'billed', x.billed, 'now', x.n, 'included', x.inc, 'month', x.more * x.ex) order by x.more * x.ex desc) from (
    select c.id, c.name, s.billed_employees billed, e.n, pl.included_employees inc, pl.extra_price ex,
           greatest(0, e.n - pl.included_employees) - greatest(0, s.billed_employees - pl.included_employees) more
      from public.company_subscriptions s join public.companies c on c.id = s.company_id join public.platform_plans pl on pl.id = s.plan_id
      cross join lateral (select public.sub_employees(c.id) n) e
     where s.status = 'active' and s.sub_of is null and c.sandbox_of is null and s.billed_employees is not null and pl.included_employees is not null and pl.extra_price > 0) x
    where x.more > 0), '[]'::jsonb);
end $$;

-- ---------- 6. extra space in the card prices too ----------
do $b$ begin
  perform public.g51_patch('public.card_pay_start(uuid, uuid, boolean)'::regprocedure, array[
    $q$pl.extra_price, n, coalesce(p_yearly, false));$q$, $q$pl.extra_price, n, coalesce(p_yearly, false)) + public.storage_month(p_company) * case when p_yearly then 10 else 1 end;$q$]);
  perform public.g51_patch('public.card_plans(uuid)'::regprocedure, array[
    $q$p.extra_price, n), 'yearly'$q$, $q$p.extra_price, n) + public.storage_month(p_company), 'yearly'$q$,
    $q$p.extra_price, n, true),$q$, $q$p.extra_price, n, true) + public.storage_month(p_company) * 10,$q$]);
  -- ---------- 9. a contract paid monthly is a yearly one ----------
  perform public.g51_patch('public.sub_yearly(uuid)'::regprocedure, array[
    $q$  select coalesce((select coalesce(p.days$q$, $q$  select coalesce((select bill_mode in ('instalments', 'year') from public.company_subscriptions where company_id = p_company), false) or coalesce((select coalesce(p.days$q$]);
  perform public.g51_patch('public.my_renewal(uuid)'::regprocedure, array[
    $q$d := lu - public.riyadh_today();$q$, $q$d := public.sub_renew_on(s) - public.riyadh_today();$q$]);
  perform public.g51_patch('public.health_rows()'::regprocedure, array[
    $q$public.sub_live_until(s) lu,$q$, $q$public.sub_renew_on(s) lu,$q$]);
  perform public.g51_patch('public.renew_notices_due()'::regprocedure, array[
    $q$s.status, public.sub_live_until(s) lu, public.sub_phase(s) ph,$q$,
    $q$s.status, case when public.sub_phase(s) = 'live' then public.sub_renew_on(s) else public.sub_live_until(s) end lu, public.sub_phase(s) ph, s.bill_mode is not distinct from 'instalments' and s.sub_ends < s.contract_end inst,$q$,
    $q$'kind', d.kind,$q$, $q$'kind', d.kind, 'inst', d.inst,$q$]);
  -- a team member without the billing permission does not read the amounts
  perform public.g51_patch('public.platform_company(uuid)'::regprocedure, array[
    $q$'payments', coalesce((select jsonb_agg(to_jsonb(p) order by p.paid_on desc, p.created_at desc) from public.platform_payments p where p.company_id = p_company), '[]'),$q$,
    $q$'payments', case when public.platform_has('billing') then coalesce((select jsonb_agg(to_jsonb(p) order by p.paid_on desc, p.created_at desc) from public.platform_payments p where p.company_id = p_company), '[]') else '[]' end,$q$]);
end $b$;

-- ---------- 11. every list shows the real phase ----------
drop function public.platform_companies();
create function public.platform_companies() returns table(company_id uuid, name text, created_at timestamptz, owner_email text, plan text, modules text[], status text, trial_ends date, sub_ends date, max_users int, note text, users int,
  last_sign_in timestamptz, owner_phone text, city text, size_band text, industry text, heard_from text, usage jsonb, max_employees int, group_name text,
  phase text, live_until date, renew_on date, grace_until date, extra_storage_gb int, included_employees int, bill_mode text)
language plpgsql stable security definer set search_path = public as $$
declare gd int := coalesce((select grace_days from public.platform_settings where id), 14);
begin
  if not public.is_platform_admin() then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  select c.id, c.name, c.created_at,
         (select u.email::text from public.members m join auth.users u on u.id = m.user_id where m.company_id = c.id and m.role = 'owner' limit 1),
         s.plan, s.modules, s.status, s.trial_ends, s.sub_ends, s.max_users, s.note,
         (select count(*)::int from public.members m where m.company_id = c.id),
         (select max(u.last_sign_in_at) from public.members m join auth.users u on u.id = m.user_id where m.company_id = c.id),
         c.owner_phone, c.city, c.size_band, c.industry, c.heard_from, public.company_usage(c.id), s.max_employees,
         (select g.name from public.company_groups g where g.id = c.group_id),
         public.sub_phase(s), public.sub_live_until(s), public.sub_renew_on(s), public.sub_live_until(s) + gd, s.extra_storage_gb, pl.included_employees, s.bill_mode
    from public.companies c left join public.company_subscriptions s on s.company_id = c.id left join public.platform_plans pl on pl.id = s.plan_id
   order by (s.status = 'pending') desc, c.created_at desc;
end $$;

-- ---------- 10. the team's daily list, sent only when it changes (called by the notify job) ----------
create or replace function public.platform_follow_due() returns jsonb language plpgsql security definer set search_path = public as $$
declare r jsonb; sg text; gd int := coalesce((select grace_days from public.platform_settings where id), 14);
begin
  select coalesce(jsonb_agg(jsonb_build_object('name', c.name, 'kind', case when s.status = 'trial' then 'trial' when s.bill_mode = 'instalments' and s.sub_ends < s.contract_end then 'inst' else 'sub' end,
           'phase', public.sub_phase(s), 'since', public.sub_live_until(s), 'grace_until', public.sub_live_until(s) + gd) order by public.sub_live_until(s) desc, c.name), '[]'::jsonb),
         md5(coalesce(string_agg(c.id::text || public.sub_phase(s) || public.sub_live_until(s)::text, ',' order by c.id), ''))
    into r, sg from public.company_subscriptions s join public.companies c on c.id = s.company_id
   where public.sub_phase(s) in ('grace', 'readonly', 'closed') and s.sub_of is null and c.sandbox_of is null and public.sub_live_until(s) > public.riyadh_today() - 90;
  if jsonb_array_length(r) = 0 or sg is not distinct from (select follow_sig from public.platform_settings where id) then return jsonb_build_object('rows', '[]'::jsonb); end if;
  return jsonb_build_object('rows', r, 'sig', sg);
end $$;

revoke all on function public.sub_employees(uuid), public.storage_month(uuid), public.sub_renew_on(public.company_subscriptions), public.inst_pay(uuid, uuid, numeric, date, boolean), public.inst_shift(uuid, int),
  public.platform_payments_number(), public.platform_follow_due(), public.platform_payments_voided(uuid), public.platform_change_plan(uuid, uuid, boolean), public.platform_due(uuid), public.platform_headcount_over(),
  public.platform_companies(), public.platform_delete_payment(uuid) from public, anon, authenticated;
grant execute on function public.platform_payments_voided(uuid), public.platform_change_plan(uuid, uuid, boolean), public.platform_due(uuid), public.platform_headcount_over(), public.platform_companies(), public.platform_delete_payment(uuid) to authenticated;
drop function public.g51_patch(regprocedure, text[]);
