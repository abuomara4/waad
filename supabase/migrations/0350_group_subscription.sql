-- 0350: one subscription for a group of companies.
-- The Waad team writes how many companies the group's contract covers (the paying company included). A subsidiary the group owner adds within
-- that number starts at once on the paying company's subscription (plan, departments, end date); beyond it, or with no number set, it waits for
-- approval like any new company. Limits belong to the contract, not to each company: file space, employees and users are counted across all the
-- companies the subscription covers, so a new subsidiary never adds space of its own.
-- An independent company (0244) is unchanged: its own subscription, always with approval.

alter table public.company_groups add column if not exists lead_company uuid references public.companies(id) on delete set null;   -- the company that pays
alter table public.company_groups add column if not exists max_companies int check (max_companies is null or max_companies between 1 and 100);   -- agreed in the contract, the paying company included
create index if not exists company_groups_lead_company_fk on public.company_groups(lead_company);
alter table public.company_subscriptions add column if not exists sub_of uuid references public.companies(id) on delete set null;   -- covered by this company's subscription
alter table public.company_subscriptions add column if not exists sub_hold boolean not null default false;   -- a covered company the team stopped on its own
create index if not exists company_subscriptions_sub_of_fk on public.company_subscriptions(sub_of);

-- every company that shares one subscription (just the company itself when nothing is shared)
create or replace function public.sub_lead(p_company uuid) returns uuid language sql stable security definer set search_path = public as $$
  select coalesce((select sub_of from public.company_subscriptions where company_id = p_company), p_company)
$$;
create or replace function public.sub_pool(p_company uuid) returns setof uuid language sql stable security definer set search_path = public as $$
  select public.sub_lead(p_company) union select company_id from public.company_subscriptions where sub_of = public.sub_lead(p_company)
$$;
create or replace function public.pool_files_bytes(p_company uuid) returns bigint language sql stable security definer set search_path = public as $$
  select coalesce(sum(public.company_files_bytes(c)), 0)::bigint from public.sub_pool(p_company) c
$$;

-- a covered company carries a copy of the paying company's subscription
create or replace function public.sub_cover(p_company uuid, p_lead uuid) returns void language plpgsql security definer set search_path = public as $$
declare s public.company_subscriptions;
begin
  select * into s from public.company_subscriptions where company_id = p_lead;
  if not found then return; end if;
  perform set_config('waad.subcover', '1', true);
  update public.company_subscriptions d set sub_of = p_lead, status = case when d.sub_hold then 'suspended' else s.status end, plan = s.plan, plan_id = s.plan_id, modules = s.modules,
         trial_ends = s.trial_ends, sub_ends = s.sub_ends, max_users = s.max_users, max_employees = s.max_employees, extra_storage_gb = 0,
         bill_mode = null, contract_start = null, contract_end = null, monthly_amount = null, payroll_proven_on = s.payroll_proven_on,
         reminded_end = s.sub_ends, welcomed_at = coalesce(d.welcomed_at, now()), updated_at = now()
   where d.company_id = p_company;
  update public.company_subscriptions set max_file_mb = s.max_file_mb where company_id = p_company;   -- after the plan trigger; the guard reads the paying company's anyway
  perform set_config('waad.subcover', '', true);
end $$;
create or replace function public.sub_cover_follow() returns trigger language plpgsql security definer set search_path = public as $$
declare b uuid;
begin
  if new.sub_of is not null then return null; end if;
  for b in select company_id from public.company_subscriptions where sub_of = new.company_id loop perform public.sub_cover(b, new.company_id); end loop;
  return null;
end $$;
drop trigger if exists sub_cover_follow on public.company_subscriptions;
create trigger sub_cover_follow after update on public.company_subscriptions for each row execute function public.sub_cover_follow();

-- the subscription of a covered company changes only on the paying company; the team may still stop it and start it again
create or replace function public.sub_covered_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare s public.company_subscriptions;
begin
  if old.sub_of is null or new.sub_of is null or coalesce(current_setting('waad.subcover', true), '') = '1' then return new; end if;
  if row(new.plan, new.plan_id, new.modules, new.trial_ends, new.sub_ends, new.max_users, new.max_employees, new.max_file_mb, new.extra_storage_gb, new.bill_mode, new.contract_start, new.contract_end, new.monthly_amount)
     is distinct from row(old.plan, old.plan_id, old.modules, old.trial_ends, old.sub_ends, old.max_users, old.max_employees, old.max_file_mb, old.extra_storage_gb, old.bill_mode, old.contract_start, old.contract_end, old.monthly_amount) then
    raise exception 'اشتراك هذه المنشأة ضمن اشتراك «%»: عدّله من صفحة تلك المنشأة', (select name from public.companies where id = old.sub_of); end if;
  if new.status is distinct from old.status then
    if new.status = 'suspended' then new.sub_hold := true;
    else
      select * into s from public.company_subscriptions where company_id = old.sub_of;
      if s.status <> 'active' then raise exception 'اشتراك «%» موقوف: فعّله أولا', (select name from public.companies where id = old.sub_of); end if;
      new.sub_hold := false; new.status := s.status;
    end if;
  end if;
  return new;
end $$;
drop trigger if exists sub_covered_guard on public.company_subscriptions;
create trigger sub_covered_guard before update on public.company_subscriptions for each row execute function public.sub_covered_guard();

-- how many companies the group's subscription covers now (the paying company included)
create or replace function public.group_covered(p_group uuid) returns int language sql stable security definer set search_path = public as $$
  select case when g.lead_company is null then 0 else 1 + (select count(*)::int from public.company_subscriptions where sub_of = g.lead_company) end
    from public.company_groups g where g.id = p_group
$$;
-- may the next subsidiary start at once?
create or replace function public.group_room(p_group uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select g.max_companies is not null and s.status = 'active' and s.plan_id is not null and public.sub_phase(s) = 'live' and public.tier_ok(g.lead_company, 'enterprise') and public.group_covered(g.id) < g.max_companies
                     from public.company_groups g join public.company_subscriptions s on s.company_id = g.lead_company where g.id = p_group), false)
$$;

create or replace function public.g50_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i] in src) = 0 then raise exception '0350: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    src := replace(src, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.g50_patch(regprocedure, text[]) from public, anon, authenticated;

-- ---------- the group owner adds a subsidiary ----------
do $b$ begin
  perform public.g50_patch('public.group_company_create(uuid, text, text, text, boolean)'::regprocedure, array[
    $q$  if not coalesce(p_consent, false)$q$, $q$  perform 1 from public.company_groups where id = p_group for update;   -- 0350: two at once never pass the agreed number
  if not coalesce(p_consent, false)$q$,
    $q$  perform public.seed_company(cid);$q$, $q$  perform public.seed_company(cid);
  if public.group_room(p_group) then perform public.sub_cover(cid, (select lead_company from public.company_groups where id = p_group)); end if;   -- 0350$q$]);
  perform public.g50_patch('public.group_company_remove(uuid)'::regprocedure, array[
    $q$  perform set_config('waad.group', '1', true);$q$, $q$  if exists(select 1 from public.company_subscriptions where (company_id = p_company and sub_of is not null) or sub_of = p_company) then
    raise exception 'اشتراك هذه المنشأة مشترك مع المجموعة: تواصل مع وعد لفصله أولا'; end if;   -- 0350
  perform set_config('waad.group', '1', true);$q$]);
  perform public.g50_patch('public.my_group()'::regprocedure, array[
    $q$'created_at', g.created_at, 'companies'$q$, $q$'created_at', g.created_at, 'max', g.max_companies, 'covered', public.group_covered(g.id), 'room', public.group_room(g.id), 'companies'$q$,
    $q$'sub_ends', s.sub_ends,$q$, $q$'sub_ends', s.sub_ends, 'covered', s.sub_of is not null, 'lead', c.id = g.lead_company,$q$]);
end $b$;

-- ---------- the limits belong to the subscription ----------
do $b$ begin
  perform public.g50_patch('public.files_quota_guard()'::regprocedure, array[
    $q$where company_id = new.company_id;$q$, $q$where company_id = public.sub_lead(new.company_id);   -- 0350: one space for the whole subscription$q$,
    $q$public.company_files_bytes(new.company_id)$q$, $q$public.pool_files_bytes(new.company_id)$q$]);
  perform public.g50_patch('public.c23_room(uuid, bigint)'::regprocedure, array[
    $q$where company_id = p_company;$q$, $q$where company_id = public.sub_lead(p_company);$q$,
    $q$public.company_files_bytes(p_company)$q$, $q$public.pool_files_bytes(p_company)$q$]);
  perform public.g50_patch('public.employees_cap_guard()'::regprocedure, array[
    $q$e.company_id = new.company_id and$q$, $q$e.company_id in (select public.sub_pool(new.company_id)) and$q$]);
  perform public.g50_patch('public.members_cap_guard()'::regprocedure, array[
    $q$(select count(*) from public.members where company_id = new.company_id) >= cap$q$,
    $q$not exists(select 1 from public.members where company_id in (select public.sub_pool(new.company_id)) and user_id = new.user_id)   -- 0350: one person counts once in the group
     and (select count(distinct user_id) from public.members where company_id in (select public.sub_pool(new.company_id))) >= cap$q$]);
  perform public.g50_patch('public.my_storage(uuid)'::regprocedure, array[
    $q$'bytes', public.company_files_bytes(p_company), 'limit_mb', (select max_file_mb from public.company_subscriptions where company_id = p_company)$q$,
    $q$'bytes', public.pool_files_bytes(p_company), 'own_bytes', public.company_files_bytes(p_company), 'companies', (select count(*) from public.sub_pool(p_company)),
    'limit_mb', (select max_file_mb from public.company_subscriptions where company_id = public.sub_lead(p_company))$q$,
    $q$(select extra_storage_gb from public.company_subscriptions where company_id = p_company)$q$, $q$(select extra_storage_gb from public.company_subscriptions where company_id = public.sub_lead(p_company))$q$]);
  perform public.g50_patch('public.my_plan(uuid)'::regprocedure, array[
    $q$from public.employees where company_id = p_company and$q$, $q$from public.employees where company_id in (select public.sub_pool(p_company)) and$q$]);
  perform public.g50_patch('public.card_plans(uuid)'::regprocedure, array[
    $q$k := public.contract_in_force(p_company);$q$, $q$k := public.contract_in_force(p_company) or public.sub_lead(p_company) <> p_company;$q$,
    $q$from public.employees where company_id = p_company and$q$, $q$from public.employees where company_id in (select public.sub_pool(p_company)) and$q$]);
  perform public.g50_patch('public.card_pay_start(uuid, uuid, boolean)'::regprocedure, array[
    $q$  if public.contract_in_force(p_company)$q$, $q$  if public.sub_lead(p_company) <> p_company then raise exception 'اشتراك هذه المنشأة ضمن اشتراك المجموعة، ويُجدد من المنشأة الرئيسية'; end if;   -- 0350
  if public.contract_in_force(p_company)$q$,
    $q$from public.employees where company_id = p_company and$q$, $q$from public.employees where company_id in (select public.sub_pool(p_company)) and$q$]);
  -- renewal: the paying company is reminded, not every subsidiary; a referral reward goes to the paying company
  perform public.g50_patch('public.renew_notices_due()'::regprocedure, array[
    $q$and c.sandbox_of is null)$q$, $q$and c.sandbox_of is null and s.sub_of is null)$q$]);
  perform public.g50_patch('public.my_renewal(uuid)'::regprocedure, array[
    $q$yr := s.status = 'active' and public.sub_yearly(p_company);$q$, $q$yr := s.status = 'active' and s.sub_of is null and public.sub_yearly(p_company);$q$,
    $q$'status', s.status, 'days', d,$q$, $q$'status', s.status, 'days', d, 'covered_by', (select name from public.companies where id = s.sub_of),$q$]);
  perform public.g50_patch('public.platform_payments_referral()'::regprocedure, array[
    $q$  perform set_config('waad.ref', '1', true);$q$, $q$  c.referred_by := public.sub_lead(c.referred_by);   -- 0350
  perform set_config('waad.ref', '1', true);$q$]);
  perform public.g50_patch('public.execute_storage_summary(text)'::regprocedure, array[
    $q$'extra_gb', s.extra_storage_gb,$q$, $q$'extra_gb', s.extra_storage_gb, 'sub_of', (select x.name from public.companies x where x.id = s.sub_of),
                                                         'pool_bytes', (select sum(p2.bytes) from per p2 where p2.company_id in (select public.sub_pool(c.id))),$q$]);
end $b$;

-- ---------- the Waad team ----------
-- groups of companies come with «مؤسسات» (0242); what the seller charges by (employees of every covered company) and the shared space are shown together
create or replace function public.platform_group_of(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare l uuid; n int; sb public.company_subscriptions; pl public.platform_plans;
begin
  perform public.platform_guard();
  l := public.sub_lead(p_company);
  select * into sb from public.company_subscriptions where company_id = l;
  select * into pl from public.platform_plans where id = sb.plan_id;
  select count(*) into n from public.employees where company_id in (select public.sub_pool(p_company)) and (end_date is null or end_date >= public.riyadh_today());
  return (select jsonb_build_object('id', g.id, 'name', g.name, 'max', g.max_companies, 'covered', public.group_covered(g.id), 'lead', g.lead_company,
      'lead_name', (select name from public.companies where id = g.lead_company),
      'can_lead', exists(select 1 from public.company_subscriptions s where s.company_id = p_company and s.sub_of is null and s.status = 'active' and s.plan_id is not null) and public.tier_ok(p_company, 'enterprise'),
      'employees', n, 'included', pl.included_employees, 'extra', pl.extra_price, 'month', case when pl.id is not null then public.plan_quote(pl.price, pl.included_employees, pl.extra_price, n) end,
      'bytes', public.pool_files_bytes(p_company), 'limit_mb', sb.max_file_mb,
      'companies', (select jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'status', s.status, 'covered', s.sub_of is not null, 'lead', x.id = g.lead_company) order by x.created_at)
                      from public.companies x left join public.company_subscriptions s on s.company_id = x.id where x.group_id = g.id))
    from public.companies c join public.company_groups g on g.id = c.group_id where c.id = p_company);
end $$;
-- the agreed number, on the company that pays (empty = every subsidiary waits for approval)
create or replace function public.platform_group_set(p_company uuid, p_max int) returns void language plpgsql security definer set search_path = public as $$
declare g public.company_groups; n int;
begin
  perform public.platform_need('subs'); perform public.platform_guard();
  select x.* into g from public.company_groups x join public.companies c on c.group_id = x.id where c.id = p_company for update of x;
  if not found then raise exception 'المنشأة ليست في مجموعة'; end if;
  if p_max is not null and (p_max < 1 or p_max > 100) then raise exception 'عدد المنشآت من 1 إلى 100'; end if;
  n := public.group_covered(g.id);
  if n > 1 and g.lead_company <> p_company then raise exception 'اشتراك المجموعة على «%»: عدّل العدد من صفحتها', (select name from public.companies where id = g.lead_company); end if;
  if n > 1 and p_max is not null and p_max < n then raise exception 'الاشتراك يشمل % منشآت الآن: افصل منها قبل تقليل العدد', n; end if;
  if p_max is not null and not exists(select 1 from public.company_subscriptions where company_id = p_company and sub_of is null and status = 'active' and plan_id is not null) then
    raise exception 'فعّل اشتراك هذه المنشأة بباقة أولا'; end if;
  if p_max is not null and not public.tier_ok(p_company, 'enterprise') then raise exception 'اشتراك المجموعة من باقة «مؤسسات»'; end if;
  update public.company_groups set max_companies = p_max, lead_company = case when p_max is null and n <= 1 then null when p_max is null then lead_company else p_company end where id = g.id;
end $$;
-- a company of the group that was waiting (or had its own subscription) joins the group's subscription
create or replace function public.platform_group_cover(p_company uuid) returns void language plpgsql security definer set search_path = public as $$
declare g public.company_groups;
begin
  perform public.platform_need('subs'); perform public.platform_guard();
  select x.* into g from public.company_groups x join public.companies c on c.group_id = x.id where c.id = p_company for update of x;
  if not found or g.lead_company is null then raise exception 'حدد أولا عدد المنشآت المتفق عليه من صفحة المنشأة التي تدفع'; end if;
  if g.lead_company = p_company or exists(select 1 from public.company_subscriptions where company_id = p_company and sub_of is not null) then raise exception 'المنشأة ضمن اشتراك المجموعة بالفعل'; end if;
  if not public.group_room(g.id) then raise exception 'اكتمل العدد المتفق عليه (%) أو اشتراك المجموعة غير سار', coalesce(g.max_companies, 0); end if;
  update public.company_subscriptions set sub_hold = false, notified_at = coalesce(notified_at, now()) where company_id = p_company;
  perform public.sub_cover(p_company, g.lead_company);
end $$;
-- out of the group's subscription: the company keeps the same plan and end date as a subscription of its own, which the team then sets
create or replace function public.platform_group_uncover(p_company uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.platform_need('subs'); perform public.platform_guard();
  perform set_config('waad.subcover', '1', true);
  update public.company_subscriptions set sub_of = null, sub_hold = false, updated_at = now() where company_id = p_company and sub_of is not null;
  if not found then raise exception 'المنشأة ليست ضمن اشتراك مجموعة'; end if;
  perform set_config('waad.subcover', '', true);
end $$;

revoke all on function public.sub_lead(uuid), public.sub_pool(uuid), public.pool_files_bytes(uuid), public.sub_cover(uuid, uuid), public.sub_cover_follow(), public.sub_covered_guard(),
  public.group_covered(uuid), public.group_room(uuid), public.platform_group_of(uuid), public.platform_group_set(uuid, int), public.platform_group_cover(uuid), public.platform_group_uncover(uuid)
  from public, anon, authenticated;
grant execute on function public.platform_group_of(uuid), public.platform_group_set(uuid, int), public.platform_group_cover(uuid), public.platform_group_uncover(uuid) to authenticated;
drop function public.g50_patch(regprocedure, text[]);
