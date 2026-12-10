-- 0242: the plans, second edition (owner's decision 2026-12-11): higher prices with more employees, more space and the new
-- departments placed by plan. Prices include VAT; the year = 10 months.
--   أساس   699  · 20 employees · +15 · up to 50  · 30 GB  · HR, payroll, finance, compliance, partner law firms, simple approval routes
--   نمو   1,299 · 50          · +12 · up to 150 · 75 GB  · + sales, ZATCA, purchasing, stock, IT
--   ريادة 2,499 · 150         · +10 · up to 500 · 200 GB · + projects, legal affairs, advanced approval routes, branches, reports, API
--   مؤسسات from 4,999 · 500   · +8  · no limit  · 500 GB · + governance and the board, groups of companies, a written SLA
-- Current subscribers keep their plan, price and everything they use: the four first-edition plans stay as «legacy» rows
-- (inactive for new sales) and a legacy plan keeps every department open. The trial keeps everything open, as before.
-- The gate is enforced in the database (the department's set helpers, policies and entry functions), not only in the menu.

alter table public.platform_plans add column if not exists legacy boolean not null default false;
update public.platform_plans set legacy = true, active = false, name = name || ' (الإصدار الأول)'
 where tier in ('asas','numow','riyada','enterprise') and not legacy and name in ('أساس','نمو','ريادة','مؤسسات');
insert into public.platform_plans(name, price, period_days, modules, max_employees, tier, included_employees, extra_price, storage_gb, active) values
  ('أساس', 699, 30, array['hr','finance'], 50, 'asas', 20, 15, 30, true),
  ('نمو', 1299, 30, array['hr','finance','sales','purch','stock'], 150, 'numow', 50, 12, 75, true),
  ('ريادة', 2499, 30, array['hr','finance','sales','purch','stock','proj'], 500, 'riyada', 150, 10, 200, true),
  ('مؤسسات', 4999, 30, array['hr','finance','sales','purch','stock','proj'], null, 'enterprise', 500, 8, 500, true)
on conflict (name) do update set price = excluded.price, period_days = excluded.period_days, modules = excluded.modules, max_employees = excluded.max_employees,
  tier = excluded.tier, included_employees = excluded.included_employees, extra_price = excluded.extra_price, storage_gb = excluded.storage_gb, active = true, legacy = false;

/* ---------- the plan level a company has ---------- */
create or replace function public.tier_rank(p_tier text) returns int language sql immutable set search_path = public as $$
  select case p_tier when 'asas' then 1 when 'numow' then 2 when 'riyada' then 3 when 'enterprise' then 4 else 0 end
$$;
-- a department needing p_need is open: in the trial, without a plan, on a legacy plan, or on a plan at that level or above
create or replace function public.tier_ok(p_company uuid, p_need text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select case when s.status = 'trial' or s.plan_id is null or pl.id is null or pl.legacy or pl.tier is null then true
                               else public.tier_rank(pl.tier) >= public.tier_rank(p_need) end
                     from public.company_subscriptions s left join public.platform_plans pl on pl.id = s.plan_id where s.company_id = p_company), true)
$$;
-- the signed-in user's companies where it is open (for policies: a set, never a function per row)
create or replace function public.tier_cos(p_need text) returns setof uuid
language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m where m.user_id = (select auth.uid()) and public.tier_ok(m.company_id, p_need)
$$;
create or replace function public.tier_need(p_company uuid, p_need text) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.tier_ok(p_company, p_need) then
    raise exception 'هذه الإدارة في باقة «%» وما فوقها', case p_need when 'numow' then 'نمو' when 'riyada' then 'ريادة' when 'enterprise' then 'مؤسسات' else 'أساس' end;
  end if;
end $$;
revoke all on function public.tier_rank(text) from public, anon, authenticated;
revoke all on function public.tier_ok(uuid, text), public.tier_need(uuid, text) from public, anon;
revoke all on function public.tier_ok(uuid, text) from authenticated;   -- used only inside the database
revoke all on function public.tier_cos(text) from public, anon;
grant execute on function public.tier_cos(text) to authenticated;   -- used inside policies
revoke all on function public.tier_need(uuid, text) from authenticated;

/* ---------- IT: «نمو» and above ---------- */
create or replace function public.it_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m
   where m.user_id = (select auth.uid()) and public.is_member(m.company_id) and public.tier_ok(m.company_id, 'numow')
     and (public.has_role(m.company_id, array['owner','admin']) or exists(select 1 from public.it_team t where t.company_id = m.company_id and t.user_id = m.user_id))
$$;
create or replace function public.it_tier_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform public.tier_need(new.company_id, 'numow'); return new;
end $$;
drop trigger if exists it_tier_guard on public.it_tickets;
create trigger it_tier_guard before insert on public.it_tickets for each row execute function public.it_tier_guard();
revoke all on function public.it_tier_guard() from public, anon, authenticated;

-- the system's own tickets (a hire or an exit in HR) are not made on a plan without IT
create or replace function public.it_ticket_system(p_company uuid, p_emp uuid, p_cat text, p_subject text, p_body text, p_tasks text[], p_days int) returns uuid
language plpgsql security definer set search_path = public as $$
declare tid uuid; t text; i int := 0;
begin
  if not public.tier_ok(p_company, 'numow') then return null; end if;   -- 0242: no IT department on this plan
  insert into public.it_tickets(company_id, no, requester, requester_name, employee_id, category, priority, subject, body, due_at)
  values (p_company, public.next_doc_no(p_company, 'IT'), coalesce((select auth.uid()), (select user_id from public.members where company_id = p_company and role = 'owner' limit 1)),
          'الموارد البشرية', p_emp, p_cat, 'high', left(p_subject, 200), left(p_body, 4000), now() + make_interval(days => p_days))
  returning id into tid;
  foreach t in array coalesce(p_tasks, '{}') loop
    i := i + 1;
    insert into public.it_ticket_tasks(ticket_id, company_id, title, sort) values (tid, p_company, left(t, 200), i);
  end loop;
  return tid;
end $$;

/* ---------- legal affairs: «ريادة» and above (the partner law firms stay open to every plan through legal_cos) ---------- */
create or replace function public.legal_dept_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select c from public.legal_cos() c where public.tier_ok(c, 'riyada')
$$;
revoke all on function public.legal_dept_cos() from public, anon;
grant execute on function public.legal_dept_cos() to authenticated;
drop policy if exists legal_cases_all on public.legal_cases;
create policy legal_cases_all on public.legal_cases for all using (company_id in (select public.legal_dept_cos())) with check (company_id in (select public.legal_dept_cos()));
drop policy if exists legal_hearings_all on public.legal_hearings;
create policy legal_hearings_all on public.legal_hearings for all using (company_id in (select public.legal_dept_cos())) with check (company_id in (select public.legal_dept_cos()));
drop policy if exists legal_poas_all on public.legal_poas;
create policy legal_poas_all on public.legal_poas for all using (company_id in (select public.legal_dept_cos())) with check (company_id in (select public.legal_dept_cos()));
drop policy if exists legal_requests_team on public.legal_requests;
create policy legal_requests_team on public.legal_requests for select using (company_id in (select public.legal_dept_cos()));
drop policy if exists legal_case_fees_all on public.legal_case_fees;
create policy legal_case_fees_all on public.legal_case_fees for all using (company_id in (select public.legal_dept_cos())) with check (company_id in (select public.legal_dept_cos()));
create or replace function public.legal_tier_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin perform public.tier_need(new.company_id, 'riyada'); return new; end $$;
drop trigger if exists legal_tier_guard on public.legal_requests;
create trigger legal_tier_guard before insert on public.legal_requests for each row execute function public.legal_tier_guard();
revoke all on function public.legal_tier_guard() from public, anon, authenticated;

/* ---------- governance and the board: «مؤسسات» ---------- */
create or replace function public.gov_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m
   where m.user_id = (select auth.uid()) and public.is_member(m.company_id) and public.tier_ok(m.company_id, 'enterprise')
     and (public.has_role(m.company_id, array['owner','admin']) or exists(select 1 from public.gov_team t where t.company_id = m.company_id and t.user_id = m.user_id))
$$;

/* ---------- groups of companies: «مؤسسات» ---------- */
create or replace function public.group_tier_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.members m where m.user_id = new.owner and m.role = 'owner' and public.tier_ok(m.company_id, 'enterprise')) then
    raise exception 'مجموعات الشركات في باقة «مؤسسات»'; end if;
  return new;
end $$;
drop trigger if exists group_tier_guard on public.company_groups;
create trigger group_tier_guard before insert on public.company_groups for each row execute function public.group_tier_guard();
revoke all on function public.group_tier_guard() from public, anon, authenticated;
create or replace function public.group_need(p_group uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.group_can(p_group), false) then raise exception 'تقارير المجموعة لمالك المجموعة فقط' using errcode = '42501'; end if;
  if not exists(select 1 from public.companies c where c.group_id = p_group and public.tier_ok(c.id, 'enterprise')) then raise exception 'مجموعات الشركات في باقة «مؤسسات»'; end if;
end $$;

/* ---------- approval routes: a branch, escalation, named people or the manager chain need «ريادة» ---------- */
create or replace function public.appr_tier_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if (new.branch_id is not null or new.escalate_hours is not null
      or exists(select 1 from jsonb_array_elements(new.steps) s where s ? 'users' or s ? 'manager'))
     and not public.tier_ok(new.company_id, 'riyada') then
    raise exception 'الفروع والتصعيد والأشخاص المحددون والمدير المباشر في مسار الاعتماد في باقة «ريادة» وما فوقها'; end if;
  return new;
end $$;
drop trigger if exists appr_tier_guard on public.appr_rules;
create trigger appr_tier_guard before insert or update on public.appr_rules for each row execute function public.appr_tier_guard();
revoke all on function public.appr_tier_guard() from public, anon, authenticated;

/* ---------- the app learns which departments its plan opens ---------- */
create or replace function public.my_plan(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.company_subscriptions; pl public.platform_plans; n int;
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into s from public.company_subscriptions where company_id = p_company;
  if s.plan_id is not null then select * into pl from public.platform_plans where id = s.plan_id; end if;
  select count(*) into n from public.employees where company_id = p_company and (end_date is null or end_date >= public.riyadh_today());
  return jsonb_build_object('premium', public.premium_on(p_company), 'tier', pl.tier, 'name', pl.name, 'included', pl.included_employees, 'extra', pl.extra_price,
    'max', coalesce(s.max_employees, pl.max_employees), 'employees', n, 'legacy', coalesce(pl.legacy, false),
    'open', jsonb_build_object('numow', public.tier_ok(p_company, 'numow'), 'riyada', public.tier_ok(p_company, 'riyada'), 'enterprise', public.tier_ok(p_company, 'enterprise')),
    'monthly', case when pl.id is not null and pl.tier <> 'enterprise' then public.plan_quote(pl.price, pl.included_employees, pl.extra_price, n) end);
end $$;
notify pgrst, 'reload schema';
