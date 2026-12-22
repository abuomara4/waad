-- 0314 — Instalments of the yearly subscription (owner decision 2026-12-22, terms 2027-01 «الدفع والإلغاء»).
-- Every Waad subscription is a 12-month contract, paid once for the year (10 × the monthly price) or in monthly instalments
-- (the monthly price), as set in the signed agreement. Until now a payment only moved sub_ends forward; nothing kept the schedule.
--  * company_subscriptions gets the billing mode (year | instalments), the contract's start and end and the monthly amount;
--    existing rows keep bill_mode null = the earlier behaviour (each payment extends sub_ends by its period).
--  * the first payment the team records as «قسط شهري من الاشتراك السنوي» creates the 12-line schedule (due dates monthly from the
--    contract start, the amount each); every later instalment payment marks the oldest unpaid line paid.
--  * sub_ends of an instalment contract follows the paid lines: it is the due date of the oldest unpaid line (the contract's end
--    when all are paid). A missed instalment therefore runs 0292's phases by itself: grace (platform_settings.grace_days, 15 since
--    0312) with full access, then read-only (0294); paying the overdue instalment reopens the company.
--  * the Waad team (billing permission) sees a company's schedule and the late instalments of all companies: dates, amounts and
--    names only, never a company record. The owner and admins see their own schedule; reminders are in-system (the bell).
-- Instalments of a yearly contract are a business arrangement of Waad's own terms (site/pages/terms.html), not a legal rate.

alter table public.company_subscriptions
  add column if not exists bill_mode text check (bill_mode in ('year','instalments')),
  add column if not exists contract_start date,
  add column if not exists contract_end date,
  add column if not exists monthly_amount numeric(12,2) check (monthly_amount is null or monthly_amount > 0);

create table if not exists public.sub_instalments (
  company_id uuid not null references public.companies(id) on delete cascade,
  contract_start date not null,
  n int not null check (n between 1 and 12),
  due_on date not null,
  amount numeric(12,2) not null check (amount > 0),
  paid_on date,
  payment_id uuid references public.platform_payments(id) on delete set null,
  created_at timestamptz not null default now(),
  primary key (company_id, contract_start, n)
);
create index if not exists sub_instalments_open on public.sub_instalments(due_on) where paid_on is null;
create index if not exists sub_instalments_pay on public.sub_instalments(payment_id) where payment_id is not null;
alter table public.sub_instalments enable row level security;
revoke all on public.sub_instalments from anon, authenticated;   -- reached only through the functions below

-- Waad's own billing table: written while a company is read-only (paying reopens it). Appended to 0294's list as it stands now,
-- so a list another migration extended is kept.
do $ro$
declare a text[] := public.ro_exempt();
begin
  if not 'sub_instalments' = any(a) then
    execute format('create or replace function public.ro_exempt() returns text[] language sql immutable set search_path = public as %L',
                   'select ' || quote_literal(array_append(a, 'sub_instalments')::text) || '::text[]');
  end if;
end $ro$;
revoke all on function public.ro_exempt() from public, anon, authenticated;

/* ---------- pure: the state of one instalment on a given day ---------- */
-- paid | upcoming (more than 7 days ahead) | due (within 7 days or today) | grace (past due, within the grace days) | late (after them)
create or replace function public.inst_state(p_due date, p_paid date, p_grace int, p_today date) returns text
language sql immutable set search_path = public as $$
  select case when p_paid is not null then 'paid' when p_today < p_due - 7 then 'upcoming' when p_today <= p_due then 'due'
              when p_today <= p_due + coalesce(p_grace, 15) then 'grace' else 'late' end
$$;
-- the due date of instalment n (1..12) of a contract starting on p_start: the same day of each following month
create or replace function public.inst_due(p_start date, p_n int) returns date
language sql immutable set search_path = public as $$
  select (p_start + make_interval(months => p_n - 1))::date
$$;
revoke all on function public.inst_state(date, date, int, date), public.inst_due(date, int) from public, anon, authenticated;

/* ---------- internal: keep sub_ends on the paid instalments ---------- */
create or replace function public.inst_sync(p_company uuid) returns date
language plpgsql security definer set search_path = public as $$
declare s public.company_subscriptions; nx date;
begin
  select * into s from public.company_subscriptions where company_id = p_company for update;
  if s.bill_mode is distinct from 'instalments' or s.contract_start is null then return s.sub_ends; end if;
  select min(due_on) into nx from public.sub_instalments where company_id = p_company and contract_start = s.contract_start and paid_on is null;
  update public.company_subscriptions set sub_ends = coalesce(nx, s.contract_end), updated_at = now() where company_id = p_company;
  return coalesce(nx, s.contract_end);
end $$;

-- one instalment paid: opens the 12-line contract when none is open, then marks its oldest unpaid line
create or replace function public.inst_pay(p_company uuid, p_payment uuid, p_amount numeric, p_paid_on date) returns date
language plpgsql security definer set search_path = public as $$
declare s public.company_subscriptions; st date; k int;
begin
  select * into s from public.company_subscriptions where company_id = p_company for update;
  if s.bill_mode = 'instalments' and s.contract_start is not null
     and exists(select 1 from public.sub_instalments where company_id = p_company and contract_start = s.contract_start and paid_on is null) then
    st := s.contract_start;
  else
    -- a new contract starts on the payment day, or the day after a subscription that is still running
    st := case when s.status = 'active' and s.sub_ends is not null and s.sub_ends >= p_paid_on then s.sub_ends + 1 else p_paid_on end;
    insert into public.sub_instalments(company_id, contract_start, n, due_on, amount)
    select p_company, st, g, public.inst_due(st, g), p_amount from generate_series(1, 12) g
    on conflict do nothing;
    update public.company_subscriptions set bill_mode = 'instalments', contract_start = st, contract_end = public.inst_due(st, 13) - 1,
           monthly_amount = p_amount, updated_at = now()
     where company_id = p_company;
  end if;
  select min(n) into k from public.sub_instalments where company_id = p_company and contract_start = st and paid_on is null;
  if k is not null then
    update public.sub_instalments set paid_on = p_paid_on, payment_id = p_payment where company_id = p_company and contract_start = st and n = k;
  end if;
  return public.inst_sync(p_company);
end $$;

-- the schedule of the current contract, for the team and for the company's owner and admins (dates and amounts only)
create or replace function public.inst_view(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with g as (select coalesce((select grace_days from public.platform_settings where id), 15) gd, public.riyadh_today() td),
  s as (select * from public.company_subscriptions where company_id = p_company),
  r as (select i.* from public.sub_instalments i, s where i.company_id = p_company and i.contract_start = s.contract_start and s.bill_mode = 'instalments')
  select jsonb_build_object('mode', s.bill_mode, 'contract_start', s.contract_start, 'contract_end', s.contract_end, 'monthly', s.monthly_amount,
    'grace_days', g.gd, 'today', g.td,
    'rows', coalesce((select jsonb_agg(jsonb_build_object('n', r.n, 'due_on', r.due_on, 'amount', r.amount, 'paid_on', r.paid_on,
               'state', public.inst_state(r.due_on, r.paid_on, g.gd, g.td),
               'days_late', case when r.paid_on is null and g.td > r.due_on then g.td - r.due_on end,
               'grace_until', r.due_on + g.gd) order by r.n) from r), '[]'::jsonb),
    'paid', coalesce((select sum(amount) from r where paid_on is not null), 0),
    'remaining', coalesce((select sum(amount) from r where paid_on is null), 0),
    'next', (select jsonb_build_object('n', r.n, 'due_on', r.due_on, 'amount', r.amount, 'days', r.due_on - g.td, 'grace_until', r.due_on + g.gd,
               'state', public.inst_state(r.due_on, null, g.gd, g.td)) from r where r.paid_on is null order by r.n limit 1))
    from s, g
$$;
revoke all on function public.inst_sync(uuid), public.inst_pay(uuid, uuid, numeric, date), public.inst_view(uuid) from public, anon, authenticated;

/* ---------- the admin site: recording a payment (0104) with its billing mode ---------- */
-- p_bill: null = as before; 'y' = the year paid once (extends by the days given, marks the contract yearly);
--         'm' = a monthly instalment of the yearly contract (schedule above; p_days is not used)
drop function if exists public.platform_add_payment(uuid, numeric, date, text, uuid, integer, text);
create or replace function public.platform_add_payment(p_company uuid, p_amount numeric, p_paid_on date, p_method text, p_plan uuid, p_days int, p_note text,
                                                       p_bill text default null) returns void
language plpgsql security definer set search_path = public as $$
declare pl public.platform_plans; s public.company_subscriptions; v_days int := p_days; v_from date; v_on date := coalesce(p_paid_on, public.riyadh_today()); pay uuid;
begin
  perform public.platform_need('billing');
  perform public.platform_guard();
  if coalesce(p_amount, 0) <= 0 then raise exception 'اكتب المبلغ'; end if;
  if p_bill is not null and p_bill not in ('y','m') then raise exception 'طريقة الدفع غير معروفة' using errcode = '22023'; end if;
  if p_plan is not null then select * into pl from public.platform_plans where id = p_plan; v_days := coalesce(v_days, pl.period_days); end if;
  insert into public.platform_payments(company_id, amount, paid_on, method, plan_id, days, note)
  values (p_company, p_amount, v_on, coalesce(p_method, 'transfer'), p_plan, v_days, nullif(trim(p_note), ''))
  returning id into pay;
  if p_bill = 'm' then
    perform public.inst_pay(p_company, pay, p_amount, v_on);
    update public.company_subscriptions set status = 'active', trial_ends = null,
      plan_id = coalesce(p_plan, plan_id), plan = coalesce(pl.name, case when plan = 'trial' then 'اشتراك' else plan end),
      modules = coalesce(pl.modules, modules), max_users = coalesce(pl.max_users, max_users),
      max_employees = case when p_plan is not null then pl.max_employees else max_employees end, updated_at = now()
     where company_id = p_company;
  elsif v_days is not null then
    select * into s from public.company_subscriptions where company_id = p_company;
    v_from := greatest(current_date - 1, case when s.status = 'active' then coalesce(s.sub_ends, current_date - 1) else current_date - 1 end);
    update public.company_subscriptions set status = 'active', sub_ends = v_from + v_days, trial_ends = null,
      plan_id = coalesce(p_plan, plan_id), plan = coalesce(pl.name, case when plan = 'trial' then 'اشتراك' else plan end),
      modules = coalesce(pl.modules, modules), max_users = coalesce(pl.max_users, max_users),
      max_employees = case when p_plan is not null then pl.max_employees else max_employees end,
      bill_mode = case when p_bill = 'y' then 'year' else bill_mode end,
      contract_start = case when p_bill = 'y' then v_from + 1 else contract_start end,
      contract_end = case when p_bill = 'y' then v_from + v_days else contract_end end,
      monthly_amount = case when p_bill = 'y' then null else monthly_amount end, updated_at = now()
     where company_id = p_company;
  end if;
end $$;
revoke all on function public.platform_add_payment(uuid, numeric, date, text, uuid, int, text, text) from public, anon;
grant execute on function public.platform_add_payment(uuid, numeric, date, text, uuid, int, text, text) to authenticated;

-- deleting a payment that paid an instalment makes that instalment unpaid again (and sub_ends follows it)
create or replace function public.platform_delete_payment(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare co uuid;
begin
  perform public.platform_need('billing'); perform public.platform_guard();
  update public.sub_instalments set paid_on = null, payment_id = null where payment_id = p_id returning company_id into co;
  delete from public.platform_payments where id = p_id;
  if co is not null then perform public.inst_sync(co); end if;
end $$;
revoke all on function public.platform_delete_payment(uuid) from public, anon;
grant execute on function public.platform_delete_payment(uuid) to authenticated;

-- a monthly card payment (0230) of a company with an open instalment contract pays its oldest instalment
create or replace function public.inst_card_paid() returns trigger
language plpgsql security definer set search_path = public as $$
declare s public.company_subscriptions;
begin
  if new.status = 'paid' and old.status is distinct from 'paid' and not coalesce(new.yearly, false) then
    select * into s from public.company_subscriptions where company_id = new.company_id;
    if s.bill_mode = 'instalments' and exists(select 1 from public.sub_instalments i where i.company_id = new.company_id and i.contract_start = s.contract_start and i.paid_on is null) then
      perform public.inst_pay(new.company_id, new.payment_id, new.amount, public.riyadh_today());
    end if;
  end if;
  return new;
end $$;
revoke all on function public.inst_card_paid() from public, anon, authenticated;
drop trigger if exists inst_card_paid on public.card_payments;
create trigger inst_card_paid after update of status on public.card_payments for each row execute function public.inst_card_paid();

/* ---------- reading the schedule ---------- */
create or replace function public.platform_instalments(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_need('billing'); perform public.platform_guard();
  return public.inst_view(p_company);
end $$;
-- the late instalments of every company the team bills: name, due date, amount, days late (no company record)
create or replace function public.platform_instalments_late() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare gd int := coalesce((select grace_days from public.platform_settings where id), 15); td date := public.riyadh_today();
begin
  perform public.platform_need('billing'); perform public.platform_guard();
  return coalesce((select jsonb_agg(jsonb_build_object('company_id', c.id, 'name', c.name, 'n', i.n, 'due_on', i.due_on, 'amount', i.amount,
             'days_late', td - i.due_on, 'grace_until', i.due_on + gd, 'state', public.inst_state(i.due_on, null, gd, td)) order by i.due_on, c.name)
    from public.sub_instalments i join public.company_subscriptions s on s.company_id = i.company_id and s.contract_start = i.contract_start
    join public.companies c on c.id = i.company_id
   where s.bill_mode = 'instalments' and s.status = 'active' and c.sandbox_of is null and i.paid_on is null and i.due_on < td), '[]'::jsonb);
end $$;
-- the company's own schedule: the owner and admins only
create or replace function public.my_instalments(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return public.inst_view(p_company);
end $$;
revoke all on function public.platform_instalments(uuid), public.platform_instalments_late(), public.my_instalments(uuid) from public, anon;
grant execute on function public.platform_instalments(uuid), public.platform_instalments_late(), public.my_instalments(uuid) to authenticated;

notify pgrst, 'reload schema';
