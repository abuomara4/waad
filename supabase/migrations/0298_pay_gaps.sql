-- 0298: payroll and attendance gaps of the department review (2026-12-18, «الرواتب والحضور»). Every item is free and runs inside Waad.
--   1. off-cycle payroll runs (bonus, correction, final settlement, retro) in their own tables: payroll_runs keeps its one regular run
--      per (company, year, month), so the GOSI report, WPS/bank files of regular runs, postings and every report keep working;
--   2. retroactive pay: a raise / allowance with an effective date inside an approved payroll is found by retro_scan, approved by HR,
--      and paid as arrears in the next regular payroll (payroll_lines.retro, inside arrears) with the GOSI difference, or in an
--      off-cycle run;
--   3. payroll variance against the previous payroll (joiners, leavers, changes per component, unusual items);
--   4. company leave policies above the law's minimum (Art. 109: «لا تقل مدتها عن») by grade, and company leave types;
--   5. Art. 110 carry-over tracking by leave year, the annual leave plan (Art. 109/2: notice of at least 30 days), blackout periods
--      and a limit of employees absent together in a department;
--   6. the absence counter of Art. 80/7 with its warning letter: Waad warns, it never dismisses;
--   7. fingerprint devices that push their punches (a per-device token; ZKTeco ADMS through a small bridge on the office network);
--   8. flexible hours (core hours + required daily hours) and the weekly standard of Art. 98 for compressed weeks;
--   9. a suggested shift roster from the staffing need per department, shift and weekday;
--  10. GOSI monthly invoice reconciliation; 11. payroll budget against actual; 12. an employee's cost split over cost centres;
--  13. housing allowance paid in advance and taken back by each payroll; 14. the travel-ticket provision;
--  15. the end-of-service liability on a date and an approximate IAS 19 (projected unit credit) with the company's own assumptions;
--  16. payroll of staff outside the Kingdom recorded by hand (cost in riyals).
-- Legal texts quoted from site/kb/labor_law.json (official consolidated Labor Law). No new journal source: off-cycle runs post as
-- 'payroll' / 'payroll_pay', the housing advance as 'advance', the ticket provision as 'leave_prov' (an employee-benefit provision).

-- ======================================================================================================================
-- 0. helpers
-- ======================================================================================================================
-- HR, finance or the payroll delegate may read payroll data; only HR (or the preparation delegate) prepares
create or replace function public.pay_read_ok(p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, array['owner','admin','hr','finance']) or public.fin_can(p_company, 'hr_pay'), false)
$$;
create or replace function public.pay_prep_ok(p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_pay_prep'), false)
$$;
revoke all on function public.pay_read_ok(uuid), public.pay_prep_ok(uuid) from public, anon, authenticated;

-- ======================================================================================================================
-- 12 (first: the payroll entries use it). An employee's cost over several cost centres by fixed percentages
-- ======================================================================================================================
create table if not exists public.emp_cost_splits (
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  cost_center_id uuid not null references public.cost_centers(id) on delete cascade,
  pct numeric(5,2) not null check (pct > 0 and pct <= 100),
  primary key (employee_id, cost_center_id)
);
create index if not exists emp_cost_splits_co on public.emp_cost_splits(company_id);
alter table public.emp_cost_splits enable row level security;
revoke all on public.emp_cost_splits from anon;
grant select on public.emp_cost_splits to authenticated;
drop policy if exists ecs_read on public.emp_cost_splits;
create policy ecs_read on public.emp_cost_splits for select using (
  (company_id in (select public.role_cos(array['owner','admin','hr','finance'])) or company_id in (select public.perm_cos('hr_pay')))
  and (company_id in (select public.unscoped_cos()) or public.emp_branch_ok(company_id, employee_id)));

-- p_rows: [{"cc": uuid, "pct": n}, ...] adding up to 100; an empty list removes the split (the employee's own cost centre again)
create or replace function public.cost_split_set(p_emp uuid, p_rows jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare e public.employees; tot numeric; n int;
begin
  select * into e from public.employees where id = p_emp;
  if not found then raise exception 'الموظف غير موجود'; end if;
  if not coalesce(public.has_role(e.company_id, array['owner','admin','hr','finance']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not coalesce(public.emp_branch_ok(e.company_id, p_emp), false) then raise exception 'الموظف خارج فروعك' using errcode = '42501'; end if;
  if jsonb_typeof(coalesce(p_rows, '[]'::jsonb)) <> 'array' then raise exception 'بيانات التوزيع غير صحيحة'; end if;
  if exists(select 1 from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) x
             where not exists(select 1 from public.cost_centers c where c.id = nullif(x->>'cc', '')::uuid and c.company_id = e.company_id)) then
    raise exception 'مركز التكلفة غير موجود في المنشأة'; end if;
  select coalesce(sum((x->>'pct')::numeric), 0), count(*) into tot, n from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) x;
  if n > 0 and tot <> 100 then raise exception 'مجموع النسب يجب أن يساوي 100%% (الآن %)', tot; end if;
  if n > 0 and (select count(distinct x->>'cc') from jsonb_array_elements(p_rows) x) <> n then raise exception 'مركز التكلفة مكرر'; end if;
  delete from public.emp_cost_splits where employee_id = p_emp;
  insert into public.emp_cost_splits(company_id, employee_id, cost_center_id, pct)
  select e.company_id, p_emp, (x->>'cc')::uuid, (x->>'pct')::numeric from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) x;
  return n;
end $$;
revoke all on function public.cost_split_set(uuid, jsonb) from public, anon;
grant execute on function public.cost_split_set(uuid, jsonb) to authenticated;

-- an amount of one employee spread over his split (exact: the last share takes the rounding); no split = his own cost centre
create or replace function public.cost_split_rows(p_emp uuid) returns table(cc uuid, pct numeric, last boolean)
language sql stable security definer set search_path = public as $$
  select s.cost_center_id, s.pct, row_number() over (order by s.pct, s.cost_center_id) = count(*) over () from public.emp_cost_splits s where s.employee_id = p_emp
  union all
  select e.cost_center_id, 100, true from public.employees e where e.id = p_emp and not exists(select 1 from public.emp_cost_splits s where s.employee_id = p_emp)
$$;
revoke all on function public.cost_split_rows(uuid) from public, anon, authenticated;

-- ======================================================================================================================
-- 13 (first: the payroll line takes it back). Housing allowance paid in advance (a common Saudi practice: yearly or half-yearly)
-- Paid like an advance (Dr 1500 / Cr cash); each payroll of the months it covers still earns the housing allowance (expense, GOSI
-- base) and takes back that month's housing from the net (Cr 1500), so nothing is paid twice; what is left when the employee leaves
-- stays owed by him and is shown for the final settlement.
-- ======================================================================================================================
create table if not exists public.housing_advances (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  start_month date not null check (start_month = date_trunc('month', start_month)::date),
  months int not null check (months between 1 and 12),
  amount numeric(12,2) not null check (amount > 0),
  status text not null default 'pending' check (status in ('pending','paid','cancelled')),
  note text check (note is null or length(note) <= 300),
  account text, entry_id uuid, paid_at timestamptz, paid_by uuid,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists housing_advances_emp on public.housing_advances(employee_id);
create index if not exists housing_advances_co on public.housing_advances(company_id, status);
create table if not exists public.housing_adv_takes (
  run_id uuid not null references public.payroll_runs(id) on delete cascade,
  advance_id uuid not null references public.housing_advances(id) on delete cascade,
  amount numeric(12,2) not null check (amount > 0),
  primary key (run_id, advance_id)
);
create index if not exists housing_adv_takes_adv on public.housing_adv_takes(advance_id);
alter table public.housing_advances enable row level security;
alter table public.housing_adv_takes enable row level security;
revoke all on public.housing_advances, public.housing_adv_takes from anon;
grant select on public.housing_advances, public.housing_adv_takes to authenticated;
drop policy if exists hadv_read on public.housing_advances;
create policy hadv_read on public.housing_advances for select using (
  ((company_id in (select public.role_cos(array['owner','admin','hr','finance'])) or company_id in (select public.perm_cos('hr_pay')))
   and (company_id in (select public.unscoped_cos()) or public.emp_branch_ok(company_id, employee_id)))
  or employee_id in (select public.my_emp_ids()));
drop policy if exists hadvt_read on public.housing_adv_takes;
create policy hadvt_read on public.housing_adv_takes for select using (advance_id in (select a.id from public.housing_advances a));
drop trigger if exists housing_adv_takes_locked on public.housing_adv_takes;
create trigger housing_adv_takes_locked before insert or update or delete on public.housing_adv_takes for each row execute function public.payroll_child_guard();

alter table public.payroll_lines add column if not exists housing_paid numeric(12,2) not null default 0 check (housing_paid >= 0);
alter table public.payroll_lines add column if not exists retro numeric(12,2) not null default 0;

create or replace function public.housing_adv_taken(p_adv uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(t.amount), 0) from public.housing_adv_takes t join public.payroll_runs r on r.id = t.run_id where t.advance_id = p_adv and r.status <> 'draft'
$$;
revoke all on function public.housing_adv_taken(uuid) from public, anon, authenticated;

-- called by payroll_line_recalc (draft runs only): this month's housing of the advances that cover it, within what the net allows
create or replace function public.housing_adv_take(p_run uuid, p_emp uuid, p_housing numeric, p_room numeric) returns numeric
language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; a record; room numeric := greatest(0, least(coalesce(p_housing, 0), coalesce(p_room, 0))); take numeric; tot numeric := 0; ms date;
begin
  select * into r from public.payroll_runs where id = p_run;
  if not found or r.status <> 'draft' then return 0; end if;
  ms := make_date(r.year, r.month, 1);
  delete from public.housing_adv_takes t using public.housing_advances x where t.run_id = p_run and x.id = t.advance_id and x.employee_id = p_emp;
  for a in select x.id, x.amount - public.housing_adv_taken(x.id) due from public.housing_advances x
            where x.employee_id = p_emp and x.status = 'paid' and x.start_month <= ms order by x.start_month, x.created_at loop
    exit when room <= 0;
    take := least(a.due, room);
    if take > 0 then insert into public.housing_adv_takes(run_id, advance_id, amount) values (p_run, a.id, take); room := room - take; tot := tot + take; end if;
  end loop;
  return tot;
end $$;
revoke all on function public.housing_adv_take(uuid, uuid, numeric, numeric) from public, anon, authenticated;

create or replace function public.housing_adv_create(p_emp uuid, p_start date, p_months int, p_amount numeric default null, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare e public.employees; v_id uuid; amt numeric;
begin
  select * into e from public.employees where id = p_emp;
  if not found then raise exception 'الموظف غير موجود'; end if;
  if not coalesce(public.pay_prep_ok(e.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not coalesce(public.emp_branch_ok(e.company_id, p_emp), false) then raise exception 'الموظف خارج فروعك' using errcode = '42501'; end if;
  perform public.not_own_pay(e.company_id, p_emp);
  if e.end_date is not null and e.end_date < public.riyadh_today() then raise exception 'انتهت خدمة الموظف'; end if;
  if coalesce(p_months, 0) not between 1 and 12 then raise exception 'عدد الأشهر من 1 إلى 12'; end if;
  if p_start is null then raise exception 'حدد الشهر الأول'; end if;
  if e.housing <= 0 then raise exception 'لا يوجد بدل سكن في ملف الموظف'; end if;
  amt := coalesce(p_amount, e.housing * p_months);
  if amt <= 0 then raise exception 'أدخل المبلغ'; end if;
  if amt > e.housing * p_months then raise exception 'المبلغ أكبر من بدل السكن للأشهر المحددة (%)', e.housing * p_months; end if;
  if exists(select 1 from public.housing_advances x where x.employee_id = p_emp and x.status in ('pending','paid')
             and x.amount > public.housing_adv_taken(x.id)
             and daterange(x.start_month, (x.start_month + make_interval(months => x.months))::date) && daterange(date_trunc('month', p_start)::date, (date_trunc('month', p_start) + make_interval(months => p_months))::date)) then
    raise exception 'توجد دفعة سكن مقدمة تغطي هذه الأشهر'; end if;
  insert into public.housing_advances(company_id, employee_id, start_month, months, amount, note)
  values (e.company_id, p_emp, date_trunc('month', p_start)::date, p_months, round(amt, 2), nullif(btrim(p_note), '')) returning housing_advances.id into v_id;
  return v_id;
end $$;

create or replace function public.housing_adv_pay(p_id uuid, p_account text default '1120') returns uuid
language plpgsql security definer set search_path = public as $$
declare a public.housing_advances; e public.employees; je uuid;
begin
  select * into a from public.housing_advances where id = p_id for update;
  if not found then raise exception 'غير موجود' using errcode = '42501'; end if;
  perform public.require_role(a.company_id, array['owner','finance']);
  perform public.not_own_pay(a.company_id, a.employee_id);
  if a.status <> 'pending' then raise exception 'الدفعة ليست بانتظار الصرف'; end if;
  if p_account not in ('1110','1120') then raise exception 'اختر الصندوق أو البنك'; end if;
  select * into e from public.employees where id = a.employee_id;
  je := public.post_journal(a.company_id, public.riyadh_today(), 'بدل سكن مقدم ' || a.months || ' شهر: ' || e.full_name, 'advance', a.id,
          jsonb_build_array(jsonb_build_object('a','1500','d',a.amount,'br',e.branch_id), jsonb_build_object('a',p_account,'c',a.amount,'br',e.branch_id)));
  update public.housing_advances set status = 'paid', account = p_account, entry_id = je, paid_at = now(), paid_by = auth.uid() where id = p_id;
  perform public.payroll_recalc_emp(a.employee_id);
  return je;
end $$;

create or replace function public.housing_adv_cancel(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a public.housing_advances;
begin
  select * into a from public.housing_advances where id = p_id for update;
  if not found then raise exception 'غير موجود' using errcode = '42501'; end if;
  if not coalesce(public.pay_prep_ok(a.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if a.status <> 'pending' then raise exception 'تُلغى الدفعة قبل صرفها فقط'; end if;
  update public.housing_advances set status = 'cancelled' where id = p_id;
end $$;

create or replace function public.housing_adv_list(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.pay_read_ok(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'emp', a.employee_id, 'name', e.full_name, 'emp_no', e.emp_no, 'start', a.start_month, 'months', a.months,
      'amount', a.amount, 'status', a.status, 'note', a.note, 'paid_at', a.paid_at, 'housing', e.housing, 'left', a.amount - public.housing_adv_taken(a.id),
      'ended', e.end_date) order by a.created_at desc)
    from public.housing_advances a join public.employees e on e.id = a.employee_id
   where a.company_id = p_company and public.emp_branch_ok(p_company, a.employee_id)), '[]'::jsonb);
end $$;
revoke all on function public.housing_adv_create(uuid, date, int, numeric, text), public.housing_adv_pay(uuid, text), public.housing_adv_cancel(uuid), public.housing_adv_list(uuid) from public, anon;
grant execute on function public.housing_adv_create(uuid, date, int, numeric, text), public.housing_adv_pay(uuid, text), public.housing_adv_cancel(uuid), public.housing_adv_list(uuid) to authenticated;

-- a paid housing advance blocks cancelling; the employee's lines are recalculated when one is paid (above)

-- ======================================================================================================================
-- 2 (first: the payroll line pays it). Retroactive pay
-- ======================================================================================================================
create table if not exists public.pay_retro_items (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  source_run uuid not null references public.payroll_runs(id) on delete cascade,
  year int not null, month int not null,
  d_basic numeric(12,2) not null default 0, d_housing numeric(12,2) not null default 0, d_other numeric(12,2) not null default 0,
  d_overtime numeric(12,2) not null default 0,
  amount numeric(12,2) not null,                       -- d_basic + d_housing + d_other + d_overtime
  gosi numeric(12,2) not null default 0, gosi_er numeric(12,2) not null default 0,
  status text not null default 'pending' check (status in ('pending','approved','dismissed')),
  note text, decided_by uuid, decided_at timestamptz,
  settled_run uuid references public.payroll_runs(id) on delete set null,
  settled_oc uuid,                                       -- references pay_oc_runs (below)
  created_at timestamptz not null default now()
);
create index if not exists pay_retro_items_emp on public.pay_retro_items(employee_id, status);
create index if not exists pay_retro_items_co on public.pay_retro_items(company_id, status);
alter table public.pay_retro_items enable row level security;
revoke all on public.pay_retro_items from anon;
grant select on public.pay_retro_items to authenticated;
drop policy if exists pri_read on public.pay_retro_items;
create policy pri_read on public.pay_retro_items for select using (
  (company_id in (select public.role_cos(array['owner','admin','hr','finance'])) or company_id in (select public.perm_cos('hr_pay')))
  and (company_id in (select public.unscoped_cos()) or public.emp_branch_ok(company_id, employee_id)));

-- what the approved lines of one employee would be with today's salary history, against what they paid
create or replace function public.retro_line_delta(p_run uuid, p_emp uuid)
returns table(d_basic numeric, d_housing numeric, d_other numeric, d_overtime numeric, gosi numeric, gosi_er numeric)
language plpgsql stable security definer set search_path = public as $$
declare r public.payroll_runs; l public.payroll_lines; e public.employees; ms date; me date; wm record; wp record; gnew boolean;
        nb numeric; nh numeric; no numeric; ge numeric; gr numeric; ot numeric;
begin
  select * into r from public.payroll_runs where id = p_run;
  select * into l from public.payroll_lines where run_id = p_run and employee_id = p_emp;
  select * into e from public.employees where id = p_emp;
  if l.run_id is null or e.id is null then return; end if;
  ms := make_date(r.year, r.month, 1); me := (ms + interval '1 month - 1 day')::date;
  select * into wm from public.wage_month(p_emp, ms, me);
  nb := wm.basic; nh := wm.housing; no := wm.transport + wm.allowances;
  gnew := public.gosi_is_new(e.gosi_new, e.hire_date);
  ge := round(public.gosi_emp_for(e, wm.rate_basic, wm.rate_housing, gnew, me) * wm.days / 30.0, 2);
  gr := round(public.gosi_er_for(e, wm.rate_basic, wm.rate_housing, gnew, me) * wm.days / 30.0, 2);
  if l.arrears_days > 0 then                                   -- a joiner's previous-month days paid in this line
    select * into wp from public.wage_month(p_emp, (ms - interval '1 month')::date, ms - 1);
    no := no + wp.basic + wp.housing + wp.transport + wp.allowances;
    ge := ge + round(public.gosi_emp_for(e, wp.rate_basic, wp.rate_housing, gnew, ms - 1) * l.arrears_days / 30.0, 2);
    gr := gr + round(public.gosi_er_for(e, wp.rate_basic, wp.rate_housing, gnew, ms - 1) * l.arrears_days / 30.0, 2);
  end if;
  ot := round((wm.rate_gross / 30 / 8 + 0.5 * wm.rate_basic / 30 / 8) * (l.overtime_hours + l.att_ot_hours), 2);   -- Art. 107
  return query select round(nb - l.basic, 2), round(nh - l.housing, 2), round(no - (l.transport + l.allowances + l.arrears - l.retro), 2),
                      round(ot - l.overtime, 2),
                      -- the GOSI of this line without what an earlier retro added
                      round(ge - (l.gosi - coalesce((select sum(i.gosi) from public.pay_retro_items i where i.settled_run = p_run and i.employee_id = p_emp), 0)), 2),
                      round(gr - (l.employer_gosi - coalesce((select sum(i.gosi_er) from public.pay_retro_items i where i.settled_run = p_run and i.employee_id = p_emp), 0)), 2);
end $$;
revoke all on function public.retro_line_delta(uuid, uuid) from public, anon, authenticated;

-- find the differences: lines of approved regular payrolls of the last p_months whose employee got a salary history row (a wage or
-- allowance change, 0021/0028) or an allowance after that payroll was approved (p_all: every line); what an earlier item already covers is not repeated
create or replace function public.retro_scan(p_company uuid, p_months int default 12, p_all boolean default false) returns int
language plpgsql security definer set search_path = public as $$
declare x record; d record; n int := 0; prev record; amt numeric; since date;
begin
  if not coalesce(public.pay_prep_ok(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  since := (date_trunc('month', public.riyadh_today()) - make_interval(months => greatest(1, least(coalesce(p_months, 12), 36))))::date;
  delete from public.pay_retro_items i where i.company_id = p_company and i.status = 'pending' and public.emp_branch_ok(p_company, i.employee_id);
  for x in select l.run_id, l.employee_id, r.year, r.month from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id
            where r.company_id = p_company and r.status <> 'draft' and make_date(r.year, r.month, 1) >= since
              and public.emp_branch_ok(p_company, l.employee_id)
              and (coalesce(p_all, false)
                   or exists(select 1 from public.salary_history h where h.employee_id = l.employee_id and h.created_at > r.approved_at
                               and h.effective_on <= (make_date(r.year, r.month, 1) + interval '1 month - 1 day')::date)
                   or exists(select 1 from public.employee_allowances a where a.employee_id = l.employee_id and a.created_at > r.approved_at
                               and a.start_on <= (make_date(r.year, r.month, 1) + interval '1 month - 1 day')::date))
            order by r.year, r.month loop
    select * into d from public.retro_line_delta(x.run_id, x.employee_id);
    select coalesce(sum(i.d_basic), 0) b, coalesce(sum(i.d_housing), 0) h, coalesce(sum(i.d_other), 0) o, coalesce(sum(i.d_overtime), 0) t,
           coalesce(sum(i.gosi), 0) g, coalesce(sum(i.gosi_er), 0) gr
      into prev from public.pay_retro_items i where i.source_run = x.run_id and i.employee_id = x.employee_id and i.status = 'approved';
    amt := (d.d_basic - prev.b) + (d.d_housing - prev.h) + (d.d_other - prev.o) + (d.d_overtime - prev.t);
    if abs(amt) >= 0.05 then
      insert into public.pay_retro_items(company_id, employee_id, source_run, year, month, d_basic, d_housing, d_other, d_overtime, amount, gosi, gosi_er)
      values (p_company, x.employee_id, x.run_id, x.year, x.month, d.d_basic - prev.b, d.d_housing - prev.h, d.d_other - prev.o, d.d_overtime - prev.t,
              round(amt, 2), greatest(0, d.gosi - prev.g), greatest(0, d.gosi_er - prev.gr));
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;

-- HR approves (paid in the next regular payroll or an off-cycle run) or dismisses; an overpayment (negative) is never deducted by
-- Waad: it can only be dismissed (a recovery needs the employee's written consent, Art. 92)
create or replace function public.retro_decide(p_ids uuid[], p_approve boolean, p_note text default null) returns int
language plpgsql security definer set search_path = public as $$
declare i record; n int := 0;
begin
  for i in select * from public.pay_retro_items where id = any(coalesce(p_ids, '{}')) for update loop
    if not coalesce(public.has_role(i.company_id, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
    if not coalesce(public.emp_branch_ok(i.company_id, i.employee_id), false) then raise exception 'الموظف خارج فروعك' using errcode = '42501'; end if;
    perform public.not_own_pay(i.company_id, i.employee_id);
    if i.status <> 'pending' then raise exception 'سبق البت في هذا الفرق'; end if;
    if p_approve and i.amount <= 0 then raise exception 'فرق بالسالب (مبلغ صُرف زيادة): لا يُحسم من الراتب إلا بموافقة العامل الكتابية (م92)، اعتمد رفضه وعالجه خارج المسير'; end if;
    update public.pay_retro_items set status = case when p_approve then 'approved' else 'dismissed' end, note = nullif(btrim(p_note), ''),
           decided_by = auth.uid(), decided_at = now() where id = i.id;
    if p_approve then perform public.payroll_recalc_emp(i.employee_id); end if;
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function public.retro_list(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.pay_read_ok(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'emp', i.employee_id, 'name', e.full_name, 'emp_no', e.emp_no, 'year', i.year, 'month', i.month,
      'basic', i.d_basic, 'housing', i.d_housing, 'other', i.d_other, 'overtime', i.d_overtime, 'amount', i.amount, 'gosi', i.gosi, 'gosi_er', i.gosi_er,
      'status', i.status, 'note', i.note, 'settled', case when sr.id is not null then jsonb_build_object('year', sr.year, 'month', sr.month, 'status', sr.status)
                                                          when i.settled_oc is not null then jsonb_build_object('oc', i.settled_oc) end)
      order by i.status <> 'pending', e.emp_no, i.year, i.month)
    from public.pay_retro_items i join public.employees e on e.id = i.employee_id left join public.payroll_runs sr on sr.id = i.settled_run
   where i.company_id = p_company and public.emp_branch_ok(p_company, i.employee_id)
     and (i.status = 'pending' or i.created_at > now() - interval '400 days')), '[]'::jsonb);
end $$;
revoke all on function public.retro_scan(uuid, int, boolean), public.retro_decide(uuid[], boolean, text), public.retro_list(uuid) from public, anon;
grant execute on function public.retro_scan(uuid, int, boolean), public.retro_decide(uuid[], boolean, text), public.retro_list(uuid) to authenticated;

-- called by payroll_line_recalc (draft regular runs): approved items not yet paid elsewhere are paid in this run
create or replace function public.pay_retro_take(p_run uuid, p_emp uuid) returns table(amount numeric, gosi numeric, gosi_er numeric)
language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.payroll_runs where id = p_run and status = 'draft') then return query select 0::numeric, 0::numeric, 0::numeric; return; end if;
  update public.pay_retro_items set settled_run = p_run
   where employee_id = p_emp and status = 'approved' and settled_oc is null
     and (settled_run is null or settled_run in (select x.id from public.payroll_runs x where x.status = 'draft' and x.id <> p_run
                                                   and make_date(x.year, x.month, 1) > (select make_date(y.year, y.month, 1) from public.payroll_runs y where y.id = p_run)));
  return query select coalesce(sum(i.amount), 0), coalesce(sum(i.gosi), 0), coalesce(sum(i.gosi_er), 0)
    from public.pay_retro_items i where i.settled_run = p_run and i.employee_id = p_emp and i.status = 'approved';
end $$;
revoke all on function public.pay_retro_take(uuid, uuid) from public, anon, authenticated;

-- the line calculation gains the retro arrears (with their GOSI) and the housing advance take-back. The current definition is
-- patched in place (as 0267 did for submit_request): the patch refuses to run if a line it expects is not there.
do $$
declare src text := pg_get_functiondef('public.payroll_line_recalc(uuid, uuid)'::regprocedure); n text;
  pairs text[] := array[
    'la record; lroom numeric; ltot numeric := 0;',
      'la record; lroom numeric; ltot numeric := 0; pxr record; pxh numeric := 0;',
    E'  update public.payroll_lines set\n    basic = wm.basic,',
      E'  select * into pxr from public.pay_retro_take(p_run, p_emp);                -- 0298: approved retro differences\n  update public.payroll_lines set\n    basic = wm.basic,',
    'arrears = arr, arrears_days = arr_days,',
      'arrears = arr + pxr.amount, arrears_days = arr_days, retro = pxr.amount,',
    'gosi = ge, employer_gosi = gr,',
      'gosi = ge + pxr.gosi, employer_gosi = gr + pxr.gosi_er,',
    'gp := gp + arr; ',
      'gp := gp + arr + pxr.amount; ',
    E'  base := base - ltot;\n',
      E'  base := base - ltot;\n  pxh := public.housing_adv_take(p_run, p_emp, l.housing, greatest(base, 0));   -- 0298: housing paid in advance\n  base := base - pxh;\n',
    'update public.payroll_lines set leave_paid = ltot,',
      'update public.payroll_lines set housing_paid = pxh, leave_paid = ltot,'];
  i int;
begin
  for i in 1 .. array_length(pairs, 1) by 2 loop
    n := replace(src, pairs[i], pairs[i + 1]);
    if n = src then raise exception '0298: payroll_line_recalc line not found: %', pairs[i]; end if;
    src := n;
  end loop;
  execute src;
end $$;

-- the payroll entry: the housing take-back closes the advance (Cr 1500 with the other advances); salaries and employer GOSI over
-- each employee's cost split (exact per employee), per branch
create or replace function public.payroll_je_lines(p_run uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with ln as (select l.employee_id, e.branch_id br,
                     l.gross + l.arrears + l.overtime + l.bonus - l.absence - l.att_absence - l.late_deduction - l.sick_deduction - l.damages amt, l.employer_gosi eg
                from public.payroll_lines l join public.employees e on e.id = l.employee_id where l.run_id = p_run),
  sp as (select ln.*, s.cc, s.pct, s.last,
                case when s.last then ln.amt - coalesce(sum(round(ln.amt * s.pct / 100, 2)) over w, 0) else round(ln.amt * s.pct / 100, 2) end a5200,
                case when s.last then ln.eg - coalesce(sum(round(ln.eg * s.pct / 100, 2)) over w, 0) else round(ln.eg * s.pct / 100, 2) end a5210
           from ln cross join lateral public.cost_split_rows(ln.employee_id) s
         window w as (partition by ln.employee_id order by s.last, s.pct, s.cc rows between unbounded preceding and 1 preceding))
  select coalesce(jsonb_agg(y), '[]'::jsonb) from (
    select jsonb_build_object('a','5200','d', sum(sp.a5200), 'cc', sp.cc, 'br', sp.br) y from sp group by sp.cc, sp.br
    union all
    select jsonb_build_object('a','5210','d', sum(sp.a5210), 'cc', sp.cc, 'br', sp.br) from sp group by sp.cc, sp.br
    union all
    select v.y from (select e.branch_id b, coalesce(sum(l.carry_out), 0) co, coalesce(sum(l.gosi), 0) + coalesce(sum(l.employer_gosi), 0) g,
                            coalesce(sum(l.advance + l.leave_paid + l.carry_in + l.housing_paid), 0) adv, coalesce(sum(l.deductions + l.penalty_fine), 0) fines, coalesce(sum(l.net), 0) n
                       from public.payroll_lines l join public.employees e on e.id = l.employee_id where l.run_id = p_run group by e.branch_id) s
    cross join lateral (values (jsonb_build_object('a','1500','d',s.co,'br',s.b)), (jsonb_build_object('a','2400','c',s.g,'br',s.b)), (jsonb_build_object('a','1500','c',s.adv,'br',s.b)),
                               (jsonb_build_object('a','2450','c',s.fines,'br',s.b)), (jsonb_build_object('a','2300','c',s.n,'br',s.b))) v(y)) q
$$;
revoke all on function public.payroll_je_lines(uuid) from public, anon, authenticated;

-- ======================================================================================================================
-- 1. Off-cycle payroll runs
-- ======================================================================================================================
create table if not exists public.pay_oc_runs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('bonus','correction','settlement','retro','other')),
  title text not null check (length(btrim(title)) between 2 and 120),
  year int not null check (year between 2020 and 2100), month int not null check (month between 1 and 12),
  pay_date date,
  status text not null default 'draft' check (status in ('draft','approved','paid')),
  note text check (note is null or length(note) <= 500),
  prepared_by uuid, prepared_name text, prepared_at timestamptz,
  hr_ok_by uuid, hr_ok_name text, hr_ok_at timestamptz, return_note text,
  approved_by uuid, approved_name text, approved_at timestamptz, entry_id uuid,
  paid_at timestamptz, pay_entry_id uuid,
  created_at timestamptz not null default now()
);
create index if not exists pay_oc_runs_co on public.pay_oc_runs(company_id, year desc, month desc);
alter table public.pay_retro_items drop constraint if exists pay_retro_items_settled_oc_fkey;
alter table public.pay_retro_items add constraint pay_retro_items_settled_oc_fkey foreign key (settled_oc) references public.pay_oc_runs(id) on delete set null;
create table if not exists public.pay_oc_lines (
  run_id uuid not null references public.pay_oc_runs(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id),
  basic numeric(12,2) not null default 0 check (basic >= 0),
  housing numeric(12,2) not null default 0 check (housing >= 0),
  other numeric(12,2) not null default 0 check (other >= 0),
  deductions numeric(12,2) not null default 0 check (deductions >= 0),
  gosi numeric(12,2) not null default 0 check (gosi >= 0),
  employer_gosi numeric(12,2) not null default 0 check (employer_gosi >= 0),
  net numeric(12,2) not null check (net >= 0),
  parts jsonb,                                            -- a final settlement: [{"a": account, "amt": n, "t": label}, ...] = other
  note text check (note is null or length(note) <= 300),
  primary key (run_id, employee_id)
);
create index if not exists pay_oc_lines_emp on public.pay_oc_lines(employee_id);
create index if not exists pay_oc_lines_co on public.pay_oc_lines(company_id);
alter table public.pay_oc_runs enable row level security;
alter table public.pay_oc_lines enable row level security;
revoke all on public.pay_oc_runs, public.pay_oc_lines from anon;
grant select on public.pay_oc_runs, public.pay_oc_lines to authenticated;
-- the approved off-cycle runs with a line of the caller (his payslips); a set, computed once per query
create or replace function public.my_pay_oc_runs() returns setof uuid
language sql stable security definer set search_path = public as $$
  select distinct l.run_id from public.pay_oc_lines l join public.pay_oc_runs r on r.id = l.run_id
   where r.status <> 'draft' and l.employee_id in (select public.my_emp_ids())
$$;
revoke all on function public.my_pay_oc_runs() from public, anon;
grant execute on function public.my_pay_oc_runs() to authenticated;
drop policy if exists poc_read on public.pay_oc_runs;
create policy poc_read on public.pay_oc_runs for select using (
  company_id in (select public.role_cos(array['owner','admin','hr','finance'])) or company_id in (select public.perm_cos('hr_pay')) or company_id in (select public.perm_cos('hr_pay_prep'))
  or id in (select public.my_pay_oc_runs()));
drop policy if exists pocl_read on public.pay_oc_lines;
create policy pocl_read on public.pay_oc_lines for select using (
  ((company_id in (select public.role_cos(array['owner','admin','hr','finance'])) or company_id in (select public.perm_cos('hr_pay')) or company_id in (select public.perm_cos('hr_pay_prep')))
   and (company_id in (select public.unscoped_cos()) or public.emp_branch_ok(company_id, employee_id)))
  or (employee_id in (select public.my_emp_ids()) and run_id in (select public.my_pay_oc_runs())));

-- a line changed after HR signed clears the signature (as 0113 does for regular runs)
create or replace function public.pay_oc_lock(p_run uuid) returns public.pay_oc_runs
language plpgsql security definer set search_path = public as $$
declare r public.pay_oc_runs;
begin
  select * into r from public.pay_oc_runs where id = p_run for update;
  if not found then raise exception 'المسير غير موجود' using errcode = '42501'; end if;
  if not coalesce(public.pay_prep_ok(r.company_id), false) then raise exception 'غير مصرح: إعداد المسير للموارد البشرية أو لمن فوّضه مديرها' using errcode = '42501'; end if;
  if r.status <> 'draft' then raise exception 'المسير معتمد ولا يمكن تعديله' using errcode = '55000'; end if;
  update public.pay_oc_runs set hr_ok_by = null, hr_ok_name = null, hr_ok_at = null,
         prepared_by = (select auth.uid()), prepared_at = now(), prepared_name = public.signer_name(r.company_id) where id = p_run;
  return r;
end $$;
revoke all on function public.pay_oc_lock(uuid) from public, anon, authenticated;

create or replace function public.pay_oc_create(p_company uuid, p_kind text, p_title text, p_year int, p_month int, p_pay_date date default null, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not coalesce(public.pay_prep_ok(p_company), false) then raise exception 'غير مصرح: إعداد المسير للموارد البشرية أو لمن فوّضه مديرها' using errcode = '42501'; end if;
  if p_kind not in ('bonus','correction','settlement','retro','other') then raise exception 'نوع المسير غير معروف'; end if;
  if length(btrim(coalesce(p_title, ''))) < 2 then raise exception 'اكتب عنوان المسير'; end if;
  insert into public.pay_oc_runs(company_id, kind, title, year, month, pay_date, note, prepared_by, prepared_at, prepared_name)
  values (p_company, p_kind, btrim(p_title), p_year, p_month, p_pay_date, nullif(btrim(p_note), ''), auth.uid(), now(), public.signer_name(p_company))
  returning pay_oc_runs.id into v_id;
  return v_id;
end $$;

-- one employee's line. basic / housing (a correction of the month's wage) carry the GOSI difference on that month's wage;
-- other = bonus, overtime or any other earning (no GOSI: the contribution base is basic + housing); deductions = amounts the
-- employee owes (advance or housing advance left, recovered from a settlement), never more than half of the line (Art. 93)
create or replace function public.pay_oc_set_line(p_run uuid, p_emp uuid, p_basic numeric, p_housing numeric, p_other numeric, p_deductions numeric,
  p_note text default null, p_parts jsonb default null) returns numeric
language plpgsql security definer set search_path = public as $$
declare r public.pay_oc_runs; e public.employees; ms date; me date; wm record; gnew boolean; ge numeric := 0; gr numeric := 0; earn numeric; nt numeric; ps jsonb; pt numeric;
begin
  r := public.pay_oc_lock(p_run);
  select * into e from public.employees where id = p_emp and company_id = r.company_id;
  if not found then raise exception 'الموظف غير موجود في المنشأة'; end if;
  if not coalesce(public.emp_branch_ok(r.company_id, p_emp), false) then raise exception 'الموظف خارج فروعك' using errcode = '42501'; end if;
  perform public.not_own_pay(r.company_id, p_emp);
  p_basic := round(greatest(coalesce(p_basic, 0), 0), 2); p_housing := round(greatest(coalesce(p_housing, 0), 0), 2);
  p_other := round(greatest(coalesce(p_other, 0), 0), 2); p_deductions := round(greatest(coalesce(p_deductions, 0), 0), 2);
  if r.kind in ('bonus','settlement') and (p_basic > 0 or p_housing > 0) then raise exception 'هذا المسير لا يتضمن أساسيا أو سكنا: اكتب المبلغ في «مبالغ أخرى»'; end if;
  if r.kind = 'settlement' then
    ps := coalesce(p_parts, '[]'::jsonb);
    if jsonb_typeof(ps) <> 'array' or jsonb_array_length(ps) = 0 then ps := jsonb_build_array(jsonb_build_object('a', '5200', 'amt', p_other, 't', 'مستحقات')); end if;
    if exists(select 1 from jsonb_array_elements(ps) x where not exists(select 1 from public.accounts a where a.company_id = r.company_id and a.code = x->>'a'
                and not a.is_header and a.type in ('exp','liab'))) then raise exception 'حساب المدين يجب أن يكون حساب مصروف أو مخصص (التزام) غير رئيسي'; end if;
    select coalesce(sum(round((x->>'amt')::numeric, 2)), 0) into pt from jsonb_array_elements(ps) x;
    if exists(select 1 from jsonb_array_elements(ps) x where coalesce((x->>'amt')::numeric, 0) < 0) then raise exception 'المبالغ لا تكون سالبة'; end if;
    p_other := pt; p_parts := ps;
  else p_parts := null; end if;
  earn := p_basic + p_housing + p_other;
  if p_basic + p_housing > 0 then
    ms := make_date(r.year, r.month, 1); me := (ms + interval '1 month - 1 day')::date;
    select * into wm from public.wage_month(p_emp, ms, me);
    gnew := public.gosi_is_new(e.gosi_new, e.hire_date);
    ge := round(public.gosi_emp_for(e, wm.rate_basic + p_basic, wm.rate_housing + p_housing, gnew, me) - public.gosi_emp_for(e, wm.rate_basic, wm.rate_housing, gnew, me), 2);
    gr := round(public.gosi_er_for(e, wm.rate_basic + p_basic, wm.rate_housing + p_housing, gnew, me) - public.gosi_er_for(e, wm.rate_basic, wm.rate_housing, gnew, me), 2);
    ge := greatest(ge, 0); gr := greatest(gr, 0);
  end if;
  if r.kind <> 'settlement' and p_deductions > round(earn * 0.5, 2) then raise exception 'الحسميات لا تزيد على نصف المبلغ المستحق (م93)'; end if;
  nt := earn - ge - p_deductions;
  if nt < 0 then raise exception 'الصافي بالسالب'; end if;
  if earn = 0 then
    delete from public.pay_oc_lines where run_id = p_run and employee_id = p_emp;
    return 0;
  end if;
  insert into public.pay_oc_lines(run_id, company_id, employee_id, basic, housing, other, deductions, gosi, employer_gosi, net, parts, note)
  values (p_run, r.company_id, p_emp, p_basic, p_housing, p_other, p_deductions, ge, gr, nt, p_parts, nullif(btrim(p_note), ''))
  on conflict (run_id, employee_id) do update set basic = excluded.basic, housing = excluded.housing, other = excluded.other, deductions = excluded.deductions,
     gosi = excluded.gosi, employer_gosi = excluded.employer_gosi, net = excluded.net, parts = excluded.parts, note = excluded.note;
  return nt;
end $$;

create or replace function public.pay_oc_remove_line(p_run uuid, p_emp uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r public.pay_oc_runs;
begin
  r := public.pay_oc_lock(p_run);
  if not coalesce(public.emp_branch_ok(r.company_id, p_emp), false) then raise exception 'الموظف خارج فروعك' using errcode = '42501'; end if;
  delete from public.pay_oc_lines where run_id = p_run and employee_id = p_emp;
  update public.pay_retro_items set settled_oc = null where settled_oc = p_run and employee_id = p_emp;
end $$;

-- a bonus to several employees at once: a fixed amount each, or a percentage of each one's basic salary
create or replace function public.pay_oc_fill(p_run uuid, p_emps uuid[], p_amount numeric, p_pct numeric default null, p_note text default null) returns int
language plpgsql security definer set search_path = public as $$
declare r public.pay_oc_runs; e record; n int := 0; v numeric;
begin
  select * into r from public.pay_oc_runs where id = p_run;
  if not found then raise exception 'المسير غير موجود' using errcode = '42501'; end if;
  if not coalesce(public.pay_prep_ok(r.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.kind not in ('bonus','other','correction') then raise exception 'التعبئة الجماعية لمسيرات المكافآت والتصحيح'; end if;
  if coalesce(p_amount, 0) <= 0 and coalesce(p_pct, 0) <= 0 then raise exception 'أدخل مبلغا أو نسبة'; end if;
  if coalesce(p_pct, 0) > 1000 then raise exception 'النسبة كبيرة جدا'; end if;
  for e in select x.id, x.basic from public.employees x where x.company_id = r.company_id and x.id = any(coalesce(p_emps, '{}'))
              and (x.end_date is null or x.end_date >= make_date(r.year, r.month, 1)) and public.emp_branch_ok(r.company_id, x.id)
              and x.id is distinct from public.my_employee(r.company_id) loop
    v := case when coalesce(p_pct, 0) > 0 then round(e.basic * p_pct / 100, 2) else round(p_amount, 2) end;
    if v > 0 then perform public.pay_oc_set_line(p_run, e.id, 0, 0, v, 0, p_note); n := n + 1; end if;
  end loop;
  return n;
end $$;

-- a retro run: the approved retro differences not paid yet (or waiting in a later draft payroll, taken back from it)
create or replace function public.pay_oc_fill_retro(p_run uuid) returns int
language plpgsql security definer set search_path = public as $$
declare r public.pay_oc_runs; x record; n int := 0; dr uuid;
begin
  r := public.pay_oc_lock(p_run);
  if r.kind <> 'retro' then raise exception 'هذا الإجراء لمسير فروقات الأثر الرجعي'; end if;
  for x in select i.employee_id, array_agg(i.id) ids, array_agg(distinct i.settled_run) filter (where i.settled_run is not null) runs,
                  sum(i.d_basic) b, sum(i.d_housing) h, sum(i.d_other + i.d_overtime) o, sum(i.gosi) g, sum(i.gosi_er) gr
             from public.pay_retro_items i
            where i.company_id = r.company_id and i.status = 'approved' and i.settled_oc is null and public.emp_branch_ok(r.company_id, i.employee_id)
              and i.employee_id is distinct from public.my_employee(r.company_id)
              and (i.settled_run is null or exists(select 1 from public.payroll_runs pr where pr.id = i.settled_run and pr.status = 'draft'))
            group by i.employee_id loop
    -- a negative component (a lower allowance with a higher basic) is netted into «other»
    insert into public.pay_oc_lines(run_id, company_id, employee_id, basic, housing, other, deductions, gosi, employer_gosi, net, note)
    values (p_run, r.company_id, x.employee_id, greatest(x.b, 0), greatest(x.h, 0), greatest(x.o + least(x.b, 0) + least(x.h, 0), 0), 0, x.g, x.gr,
            greatest(x.b, 0) + greatest(x.h, 0) + greatest(x.o + least(x.b, 0) + least(x.h, 0), 0) - x.g, 'فروقات بأثر رجعي')
    on conflict (run_id, employee_id) do update set basic = pay_oc_lines.basic + excluded.basic, housing = pay_oc_lines.housing + excluded.housing,
       other = pay_oc_lines.other + excluded.other, gosi = pay_oc_lines.gosi + excluded.gosi, employer_gosi = pay_oc_lines.employer_gosi + excluded.employer_gosi,
       net = pay_oc_lines.net + excluded.net;
    update public.pay_retro_items set settled_oc = p_run, settled_run = null where id = any(x.ids);
    foreach dr in array coalesce(x.runs, '{}') loop perform public.payroll_line_recalc(dr, x.employee_id); end loop;
    n := n + 1;
  end loop;
  return n;
end $$;

-- a final settlement paid through the run: the end-of-service award (Art. 84/85), the leave pay (Art. 111) and the Art. 77
-- compensation from eos_for_employee, each on its own debit account (provisions 2500 / 2510 if the company books them, else expense)
create or replace function public.pay_oc_fill_settlement(p_run uuid, p_emp uuid, p_end date, p_reason text, p_deductions numeric default 0) returns numeric
language plpgsql security definer set search_path = public as $$
declare r public.pay_oc_runs; x record; ps jsonb := '[]'; a_eos text; a_lv text;
begin
  select * into r from public.pay_oc_runs where id = p_run;
  if not found then raise exception 'المسير غير موجود' using errcode = '42501'; end if;
  if r.kind <> 'settlement' then raise exception 'هذا الإجراء لمسير المخالصات'; end if;
  if not exists(select 1 from public.employees where id = p_emp and company_id = r.company_id) then raise exception 'الموظف غير موجود في المنشأة'; end if;
  if not coalesce(public.pay_prep_ok(r.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into x from public.eos_for_employee(p_emp, p_end, p_reason, null);
  a_eos := case when exists(select 1 from public.accounts where company_id = r.company_id and code = '2500' and not is_header) then '2500' else '5200' end;
  a_lv := case when exists(select 1 from public.accounts where company_id = r.company_id and code = '2510' and not is_header) then '2510' else '5200' end;
  if x.award > 0 then ps := ps || jsonb_build_array(jsonb_build_object('a', a_eos, 'amt', x.award, 't', 'مكافأة نهاية الخدمة')); end if;
  if x.leave_pay > 0 then ps := ps || jsonb_build_array(jsonb_build_object('a', a_lv, 'amt', x.leave_pay, 't', 'بدل الإجازات (م111)')); end if;
  if x.compensation > 0 then ps := ps || jsonb_build_array(jsonb_build_object('a', '5200', 'amt', x.compensation, 't', 'تعويض (م77)')); end if;
  if jsonb_array_length(ps) = 0 then raise exception 'لا توجد مستحقات نهاية خدمة لهذا الموظف في هذا التاريخ'; end if;
  return public.pay_oc_set_line(p_run, p_emp, 0, 0, 0, coalesce(p_deductions, 0), 'مخالصة نهائية ' || p_end, ps);
end $$;

create or replace function public.pay_oc_sign(p_run uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r public.pay_oc_runs;
begin
  select * into r from public.pay_oc_runs where id = p_run for update;
  if not found then raise exception 'المسير غير موجود' using errcode = '42501'; end if;
  perform public.require_role(r.company_id, array['owner','admin','hr']);
  if r.status <> 'draft' then raise exception 'المسير معتمد مسبقاً'; end if;
  if r.hr_ok_at is not null then raise exception 'اعتمدته الموارد البشرية مسبقا'; end if;
  if not exists(select 1 from public.pay_oc_lines where run_id = p_run) then raise exception 'المسير فارغ'; end if;
  update public.pay_oc_runs set hr_ok_by = auth.uid(), hr_ok_at = now(), hr_ok_name = public.signer_name(r.company_id), return_note = null where id = p_run;
end $$;

create or replace function public.pay_oc_return(p_run uuid, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.pay_oc_runs;
begin
  select * into r from public.pay_oc_runs where id = p_run for update;
  if not found then raise exception 'المسير غير موجود' using errcode = '42501'; end if;
  perform public.require_role(r.company_id, array['owner','admin','hr','finance']);
  if r.status <> 'draft' then raise exception 'المسير معتمد ولا يمكن إرجاعه'; end if;
  update public.pay_oc_runs set hr_ok_by = null, hr_ok_at = null, hr_ok_name = null, return_note = nullif(btrim(p_note), '') where id = p_run;
end $$;

-- the entry lines of an off-cycle run (per cost split and branch)
create or replace function public.pay_oc_je_lines(p_run uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with ln as (select l.employee_id, e.branch_id br, l.employer_gosi eg,
                     coalesce(l.parts, jsonb_build_array(jsonb_build_object('a', '5200', 'amt', l.basic + l.housing + l.other))) parts
                from public.pay_oc_lines l join public.employees e on e.id = l.employee_id where l.run_id = p_run),
  pt as (select ln.employee_id, ln.br, x->>'a' acc, round((x->>'amt')::numeric, 2) amt from ln cross join lateral jsonb_array_elements(ln.parts) x
         union all select ln.employee_id, ln.br, '5210', ln.eg from ln),
  ex as (select pt.*, s.cc, s.last,
                case when s.last then pt.amt - coalesce(sum(round(pt.amt * s.pct / 100, 2)) over w, 0) else round(pt.amt * s.pct / 100, 2) end v
           from pt join public.accounts a on a.company_id = (select company_id from public.pay_oc_runs where id = p_run) and a.code = pt.acc
           cross join lateral (select * from public.cost_split_rows(pt.employee_id) where a.type = 'exp'
                               union all select null::uuid, 100::numeric, true where a.type <> 'exp') s
         window w as (partition by pt.employee_id, pt.acc order by s.last, s.pct, s.cc rows between unbounded preceding and 1 preceding))
  select coalesce(jsonb_agg(y), '[]'::jsonb) from (
    select jsonb_build_object('a', ex.acc, 'd', sum(ex.v), 'cc', ex.cc, 'br', ex.br) y from ex group by ex.acc, ex.cc, ex.br
    union all
    select v.y from (select e.branch_id b, coalesce(sum(l.gosi + l.employer_gosi), 0) g, coalesce(sum(l.deductions), 0) dd, coalesce(sum(l.net), 0) n
                       from public.pay_oc_lines l join public.employees e on e.id = l.employee_id where l.run_id = p_run group by e.branch_id) s
    cross join lateral (values (jsonb_build_object('a','2400','c',s.g,'br',s.b)), (jsonb_build_object('a','1500','c',s.dd,'br',s.b)),
                               (jsonb_build_object('a','2300','c',s.n,'br',s.b))) v(y)) q
$$;
revoke all on function public.pay_oc_je_lines(uuid) from public, anon, authenticated;

create or replace function public.pay_oc_approve(p_run uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.pay_oc_runs; je uuid; d date;
begin
  select * into r from public.pay_oc_runs where id = p_run for update;
  if not found then raise exception 'المسير غير موجود' using errcode = '42501'; end if;
  perform public.require_role(r.company_id, array['owner','finance']);
  if r.status <> 'draft' then raise exception 'المسير معتمد مسبقاً'; end if;
  if r.hr_ok_at is null then raise exception 'يعتمده مدير الموارد البشرية أولا'; end if;
  if not exists(select 1 from public.pay_oc_lines where run_id = p_run) then raise exception 'المسير فارغ'; end if;
  if exists(select 1 from public.pay_oc_lines l where l.run_id = p_run and l.employee_id = public.my_employee(r.company_id)) and not coalesce(public.has_role(r.company_id, array['owner']), false) then
    raise exception 'لا تعتمد مسيرا فيه بندك؛ يعتمده المالك' using errcode = '42501'; end if;
  d := least(coalesce(r.pay_date, public.riyadh_today()), public.riyadh_today());
  je := public.post_journal(r.company_id, d, r.title || ' (' || lpad(r.month::text, 2, '0') || '/' || r.year || ')', 'payroll', r.id, public.pay_oc_je_lines(p_run));
  update public.pay_oc_runs set status = 'approved', approved_by = auth.uid(), approved_at = now(), approved_name = public.signer_name(r.company_id), entry_id = je where id = p_run;
  return je;
end $$;

create or replace function public.pay_oc_mark_paid(p_run uuid, p_account text default '1120') returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.pay_oc_runs; je uuid;
begin
  select * into r from public.pay_oc_runs where id = p_run for update;
  if not found then raise exception 'المسير غير موجود' using errcode = '42501'; end if;
  perform public.require_role(r.company_id, array['owner','finance']);
  if r.status <> 'approved' then raise exception 'اعتمد المسير قبل الصرف'; end if;
  if p_account not in ('1110','1120') then raise exception 'اختر الصندوق أو البنك'; end if;
  je := public.post_journal(r.company_id, public.riyadh_today(), 'صرف: ' || r.title, 'payroll_pay', r.id,
    (select coalesce(jsonb_agg(v.y), '[]'::jsonb) from (select e.branch_id b, sum(l.net) n from public.pay_oc_lines l join public.employees e on e.id = l.employee_id
                                                          where l.run_id = p_run group by e.branch_id) s
       cross join lateral (values (jsonb_build_object('a','2300','d',s.n,'br',s.b)), (jsonb_build_object('a',p_account,'c',s.n,'br',s.b))) v(y)));
  update public.pay_oc_runs set status = 'paid', paid_at = now(), pay_entry_id = je where id = p_run;
  return je;
end $$;

create or replace function public.pay_oc_delete(p_run uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r public.pay_oc_runs;
begin
  r := public.pay_oc_lock(p_run);
  update public.pay_retro_items set settled_oc = null where settled_oc = p_run;
  delete from public.pay_oc_runs where id = p_run;
end $$;
revoke all on function public.pay_oc_create(uuid, text, text, int, int, date, text), public.pay_oc_set_line(uuid, uuid, numeric, numeric, numeric, numeric, text, jsonb),
  public.pay_oc_remove_line(uuid, uuid), public.pay_oc_fill(uuid, uuid[], numeric, numeric, text), public.pay_oc_fill_retro(uuid),
  public.pay_oc_fill_settlement(uuid, uuid, date, text, numeric), public.pay_oc_sign(uuid), public.pay_oc_return(uuid, text), public.pay_oc_approve(uuid),
  public.pay_oc_mark_paid(uuid, text), public.pay_oc_delete(uuid) from public, anon;
grant execute on function public.pay_oc_create(uuid, text, text, int, int, date, text), public.pay_oc_set_line(uuid, uuid, numeric, numeric, numeric, numeric, text, jsonb),
  public.pay_oc_remove_line(uuid, uuid), public.pay_oc_fill(uuid, uuid[], numeric, numeric, text), public.pay_oc_fill_retro(uuid),
  public.pay_oc_fill_settlement(uuid, uuid, date, text, numeric), public.pay_oc_sign(uuid), public.pay_oc_return(uuid, text), public.pay_oc_approve(uuid),
  public.pay_oc_mark_paid(uuid, text), public.pay_oc_delete(uuid) to authenticated;

-- ======================================================================================================================
-- 3. Payroll variance: each employee and component against the previous regular payroll
-- ======================================================================================================================
create or replace function public.payroll_variance(p_run uuid, p_prev uuid default null, p_pct numeric default 10) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r public.payroll_runs; pv public.payroll_runs; rows jsonb; tot jsonb;
begin
  select * into r from public.payroll_runs where id = p_run;
  if not found then raise exception 'المسير غير موجود' using errcode = '42501'; end if;
  if not coalesce(public.pay_read_ok(r.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_prev is not null then select * into pv from public.payroll_runs where id = p_prev and company_id = r.company_id;
  else select * into pv from public.payroll_runs x where x.company_id = r.company_id and make_date(x.year, x.month, 1) < make_date(r.year, r.month, 1)
        order by x.year desc, x.month desc limit 1; end if;
  with cur as (select l.*, l.transport + l.allowances oth, l.absence + l.att_absence + l.late_deduction + l.sick_deduction + l.deductions + l.penalty_fine + l.damages
                      + l.advance + l.leave_paid + l.carry_in + l.housing_paid ded from public.payroll_lines l where l.run_id = p_run),
  prv as (select l.*, l.transport + l.allowances oth, l.absence + l.att_absence + l.late_deduction + l.sick_deduction + l.deductions + l.penalty_fine + l.damages
                      + l.advance + l.leave_paid + l.carry_in + l.housing_paid ded from public.payroll_lines l where l.run_id = pv.id),
  j as (select coalesce(c.employee_id, p.employee_id) emp, c, p from cur c full join prv p on p.employee_id = c.employee_id),
  x as (select j.emp, e.full_name, e.emp_no, e.department_id, d.name dept,
               case when (j.c).employee_id is null then 'left' when (j.p).employee_id is null then 'new' else '' end st,
               jsonb_build_object(
                 'basic', jsonb_build_array(coalesce((j.c).basic, 0), coalesce((j.p).basic, 0)),
                 'housing', jsonb_build_array(coalesce((j.c).housing, 0), coalesce((j.p).housing, 0)),
                 'other', jsonb_build_array(coalesce((j.c).oth, 0), coalesce((j.p).oth, 0)),
                 'arrears', jsonb_build_array(coalesce((j.c).arrears, 0), coalesce((j.p).arrears, 0)),
                 'overtime', jsonb_build_array(coalesce((j.c).overtime, 0), coalesce((j.p).overtime, 0)),
                 'bonus', jsonb_build_array(coalesce((j.c).bonus, 0), coalesce((j.p).bonus, 0)),
                 'gosi', jsonb_build_array(coalesce((j.c).gosi, 0), coalesce((j.p).gosi, 0)),
                 'ded', jsonb_build_array(coalesce((j.c).ded, 0), coalesce((j.p).ded, 0)),
                 'net', jsonb_build_array(coalesce((j.c).net, 0), coalesce((j.p).net, 0)),
                 'er_gosi', jsonb_build_array(coalesce((j.c).employer_gosi, 0), coalesce((j.p).employer_gosi, 0))) v,
               coalesce((j.c).paid_days, 0) pd, coalesce((j.p).paid_days, 0) ppd
          from j join public.employees e on e.id = j.emp left join public.departments d on d.id = e.department_id
         where public.emp_branch_ok(r.company_id, j.emp))
  select coalesce(jsonb_agg(jsonb_build_object('emp', x.emp, 'name', x.full_name, 'emp_no', x.emp_no, 'dept', x.dept, 'status', x.st, 'v', x.v, 'days', x.pd, 'prev_days', x.ppd,
           'flags', to_jsonb(array_remove(array[
              case when x.st = '' and ((x.v->'basic'->>0)::numeric <> (x.v->'basic'->>1)::numeric or (x.v->'housing'->>0)::numeric <> (x.v->'housing'->>1)::numeric) and x.pd = 30 and x.ppd = 30 then 'wage' end,
              case when (x.v->'overtime'->>0)::numeric > 0 and (x.v->'overtime'->>0)::numeric > (x.v->'overtime'->>1)::numeric * (1 + coalesce(p_pct, 10) / 100) then 'overtime' end,
              case when (x.v->'bonus'->>0)::numeric > 0 and (x.v->'bonus'->>0)::numeric <> (x.v->'bonus'->>1)::numeric then 'bonus' end,
              case when (x.v->'ded'->>0)::numeric > 0 and (x.v->'ded'->>0)::numeric > (x.v->'ded'->>1)::numeric * (1 + coalesce(p_pct, 10) / 100) then 'ded' end,
              case when (x.v->'arrears'->>0)::numeric > 0 then 'arrears' end,
              case when x.st = '' and (x.v->'net'->>1)::numeric > 0 and abs((x.v->'net'->>0)::numeric - (x.v->'net'->>1)::numeric) > (x.v->'net'->>1)::numeric * coalesce(p_pct, 10) / 100 then 'net' end,
              case when x.pd < 30 and x.st = '' then 'days' end], null)))
         order by x.st desc, x.emp_no), '[]'::jsonb)
    into rows from x;
  select jsonb_build_object('count', jsonb_build_array((select count(*) from public.payroll_lines where run_id = p_run), (select count(*) from public.payroll_lines where run_id = pv.id)),
           'gross', jsonb_build_array(coalesce((select sum(gross + arrears + overtime + bonus) from public.payroll_lines where run_id = p_run), 0),
                                      coalesce((select sum(gross + arrears + overtime + bonus) from public.payroll_lines where run_id = pv.id), 0)),
           'net', jsonb_build_array(coalesce((select sum(net) from public.payroll_lines where run_id = p_run), 0), coalesce((select sum(net) from public.payroll_lines where run_id = pv.id), 0)),
           'er_gosi', jsonb_build_array(coalesce((select sum(employer_gosi) from public.payroll_lines where run_id = p_run), 0), coalesce((select sum(employer_gosi) from public.payroll_lines where run_id = pv.id), 0)))
    into tot;
  return jsonb_build_object('run', jsonb_build_object('id', r.id, 'year', r.year, 'month', r.month, 'status', r.status),
    'prev', case when pv.id is not null then jsonb_build_object('id', pv.id, 'year', pv.year, 'month', pv.month, 'status', pv.status) end,
    'totals', tot, 'rows', rows);
end $$;
revoke all on function public.payroll_variance(uuid, uuid, numeric) from public, anon;
grant execute on function public.payroll_variance(uuid, uuid, numeric) to authenticated;

-- ======================================================================================================================
-- 4. Company leave policies above the law's minimum, and the company's own leave types
-- Art. 109(1) (labor_law.json): «يستحق العامل عن كل عام إجازة سنوية لا تقل مدتها عن واحد وعشرين يومًا، تُزاد إلى مدة لا تقل عن ثلاثين
-- يومًا إذا أمضى العامل في خدمة صاحب العمل خمس سنوات متصلة» — a minimum: a company may give more (e.g. by grade), never less.
-- ======================================================================================================================
create table if not exists public.leave_policies (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 80),
  annual_days int not null check (annual_days between 21 and 60),          -- before five years of service (law: at least 21)
  annual_days_5y int not null check (annual_days_5y between 30 and 60),    -- after five years (law: at least 30)
  grade_ids uuid[] not null default '{}',
  is_default boolean not null default false,
  effective_from date not null default current_date,
  note text check (note is null or length(note) <= 300),
  created_at timestamptz not null default now(),
  unique (company_id, name)
);
create unique index if not exists leave_policies_one_default on public.leave_policies(company_id) where is_default;
alter table public.leave_policies enable row level security;
revoke all on public.leave_policies from anon;
grant select on public.leave_policies to authenticated;
drop policy if exists lp_read on public.leave_policies;
create policy lp_read on public.leave_policies for select using (company_id in (select m.company_id from public.members m where m.user_id = (select auth.uid())));
alter table public.employees add column if not exists leave_policy_id uuid references public.leave_policies(id) on delete set null;

-- the policy of an employee: his own, else his grade's, else the company default (none = the law)
create or replace function public.emp_leave_policy(e public.employees) returns public.leave_policies
language sql stable security definer set search_path = public as $$
  select p.* from public.leave_policies p
   where p.company_id = e.company_id and (p.id = e.leave_policy_id or (e.leave_policy_id is null and (e.grade_id = any(p.grade_ids) or p.is_default)))
   order by (p.id = e.leave_policy_id) desc, coalesce(e.grade_id = any(p.grade_ids), false) desc, p.is_default desc, p.created_at limit 1
$$;
-- the days the policy adds to the law's accrual up to p_as_of (from the policy's start, the hire date or the opening balance date)
create or replace function public.leave_policy_extra(e public.employees, p_as_of date) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare p public.leave_policies; s date; a5 date; d1 int; d2 int;
begin
  p := public.emp_leave_policy(e);
  if p.id is null then return 0; end if;
  s := greatest(p.effective_from, e.hire_date, coalesce(e.leave_open_date + 1, e.hire_date));
  if p_as_of < s then return 0; end if;
  a5 := public.cal_add_years(e.hire_date, 5, coalesce((select contract_calendar from public.companies where id = e.company_id), 'g'));
  d1 := greatest(0, least(p_as_of, a5 - 1) - s + 1);
  d2 := greatest(0, p_as_of - greatest(s, a5) + 1);
  return round(d1 * (p.annual_days - 21) / 365.0 + d2 * (p.annual_days_5y - 30) / 365.0, 2);
end $$;
revoke all on function public.emp_leave_policy(public.employees), public.leave_policy_extra(public.employees, date) from public, anon, authenticated;

-- the balance (0267) with the policy's extra days: used by the leave request, the balance, the provision and the final settlement
CREATE OR REPLACE FUNCTION public.annual_leave_raw(e employees, p_as_of date)
 RETURNS TABLE(accrued numeric, taken numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with c as (select contract_calendar cal from public.companies where id = e.company_id)
  select case when e.leave_open_date is null then public.annual_leave_accrued(e.hire_date, p_as_of, (select cal from c))
              else e.leave_open_days + greatest(0, public.annual_leave_accrued(e.hire_date, p_as_of, (select cal from c))
                                                   - public.annual_leave_accrued(e.hire_date, e.leave_open_date, (select cal from c))) end
         + public.leave_policy_extra(e, p_as_of),                                   -- 0298: the company's policy above the law
         (select coalesce(sum(r.days), 0) from public.requests r where r.employee_id = e.id and r.kind = 'leave' and r.sub = 'annual'
             and r.status in ('pending','approved') and (e.leave_open_date is null or r.from_date > e.leave_open_date))::numeric
$function$;

-- this year's entitlement of an employee (law or policy), for the screens
create or replace function public.emp_annual_days(p_emp uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare e public.employees; p public.leave_policies; a5 date; law int;
begin
  select * into e from public.employees where id = p_emp;
  if not found then raise exception 'الموظف غير موجود'; end if;
  if not coalesce((coalesce(e.id = public.my_employee(e.company_id), false) or public.has_role(e.company_id, array['owner','admin','hr','finance']) or public.fin_can(e.company_id, 'hr_emp')), false) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  p := public.emp_leave_policy(e);
  a5 := public.cal_add_years(e.hire_date, 5, coalesce((select contract_calendar from public.companies where id = e.company_id), 'g'));
  law := case when public.riyadh_today() >= a5 then 30 else 21 end;
  return jsonb_build_object('law', law, 'days', case when p.id is null then law when public.riyadh_today() >= a5 then p.annual_days_5y else p.annual_days end,
                            'policy', p.name, 'policy_id', p.id);
end $$;

create or replace function public.leave_policy_save(p_company uuid, p_id uuid, p_row jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid := p_id; g uuid[];
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if coalesce((p_row->>'annual_days')::int, 0) < 21 then raise exception 'الإجازة السنوية لا تقل عن 21 يوما (م109)'; end if;
  if coalesce((p_row->>'annual_days_5y')::int, 0) < 30 then raise exception 'بعد خمس سنوات لا تقل عن 30 يوما (م109)'; end if;
  if (p_row->>'annual_days_5y')::int < (p_row->>'annual_days')::int then raise exception 'أيام ما بعد خمس سنوات لا تقل عن أيام ما قبلها'; end if;
  g := coalesce(array(select x::uuid from jsonb_array_elements_text(coalesce(p_row->'grades', '[]'::jsonb)) x), '{}');
  if exists(select 1 from unnest(g) x where not exists(select 1 from public.job_grades j where j.id = x and j.company_id = p_company)) then raise exception 'الدرجة غير موجودة'; end if;
  if coalesce((p_row->>'is_default')::boolean, false) then update public.leave_policies set is_default = false where company_id = p_company and is_default and id is distinct from p_id; end if;
  if p_id is null then
    insert into public.leave_policies(company_id, name, annual_days, annual_days_5y, grade_ids, is_default, effective_from, note)
    values (p_company, btrim(p_row->>'name'), (p_row->>'annual_days')::int, (p_row->>'annual_days_5y')::int, g, coalesce((p_row->>'is_default')::boolean, false),
            coalesce(nullif(p_row->>'effective_from', '')::date, public.riyadh_today()), nullif(btrim(p_row->>'note'), '')) returning leave_policies.id into v_id;
  else
    update public.leave_policies set name = btrim(p_row->>'name'), annual_days = (p_row->>'annual_days')::int, annual_days_5y = (p_row->>'annual_days_5y')::int, grade_ids = g,
           is_default = coalesce((p_row->>'is_default')::boolean, false), effective_from = coalesce(nullif(p_row->>'effective_from', '')::date, effective_from),
           note = nullif(btrim(p_row->>'note'), '') where id = p_id and company_id = p_company;
    if not found then raise exception 'السياسة غير موجودة'; end if;
  end if;
  return v_id;
end $$;

create or replace function public.leave_policy_delete(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.leave_policies where id = p_id;
  if c is null then raise exception 'السياسة غير موجودة' using errcode = '42501'; end if;
  perform public.require_role(c, array['owner','admin','hr']);
  delete from public.leave_policies where id = p_id;
end $$;

-- assign a policy to employees (null = back to the grade / default rule)
create or replace function public.leave_policy_assign(p_company uuid, p_emps uuid[], p_policy uuid) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if p_policy is not null and not exists(select 1 from public.leave_policies where id = p_policy and company_id = p_company) then raise exception 'السياسة غير موجودة'; end if;
  update public.employees set leave_policy_id = p_policy where company_id = p_company and id = any(coalesce(p_emps, '{}')) and public.emp_branch_ok(p_company, id);
  get diagnostics n = row_count;
  return n;
end $$;

-- the company's own leave types (leave_types.company_id; the law's types stay global, company_id null)
alter table public.leave_types add column if not exists company_id uuid references public.companies(id) on delete cascade,
  add column if not exists paid boolean not null default true,
  add column if not exists yearly_days int check (yearly_days is null or yearly_days between 1 and 365),
  add column if not exists active boolean not null default true;
create index if not exists leave_types_co on public.leave_types(company_id);
drop policy if exists lt_read on public.leave_types;
create policy lt_read on public.leave_types for select using (company_id is null or company_id in (select m.company_id from public.members m where m.user_id = (select auth.uid())));

create or replace function public.leave_type_save(p_company uuid, p_code text, p_row jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare c text := p_code; nm text := btrim(coalesce(p_row->>'name_ar', ''));
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if length(nm) < 2 then raise exception 'اكتب اسم الإجازة'; end if;
  if exists(select 1 from public.leave_types where (company_id is null or company_id = p_company) and name_ar = nm and code is distinct from p_code) then raise exception 'يوجد نوع إجازة بهذا الاسم'; end if;
  if coalesce(p_row->>'gender', '') not in ('', 'm', 'f') then raise exception 'الجنس غير صحيح'; end if;
  if coalesce((p_row->>'max_days')::int, 1) < 1 or coalesce((p_row->>'min_days')::int, 1) < 1 or coalesce((p_row->>'notice_days')::int, 0) < 0 then raise exception 'الأيام غير صحيحة'; end if;
  if (p_row->>'min_days')::int > (p_row->>'max_days')::int then raise exception 'أقل مدة أكبر من أقصى مدة'; end if;
  if p_code is null then
    c := 'c_' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 10);
    insert into public.leave_types(code, name_ar, name_en, article, max_days, min_days, gender, min_service_years, once_in_service, notice_days, paid_note, doc_label,
                                   company_id, paid, yearly_days, active)
    values (c, nm, coalesce(nullif(btrim(p_row->>'name_en'), ''), nm), 'سياسة المنشأة', nullif(p_row->>'max_days', '')::int, nullif(p_row->>'min_days', '')::int,
            nullif(p_row->>'gender', ''), nullif(p_row->>'min_service', '')::numeric, coalesce((p_row->>'once')::boolean, false), nullif(p_row->>'notice_days', '')::int,
            case when coalesce((p_row->>'paid')::boolean, true) then 'كامل' else 'بدون أجر' end, nullif(btrim(p_row->>'doc_label'), ''),
            p_company, coalesce((p_row->>'paid')::boolean, true), nullif(p_row->>'yearly_days', '')::int, true);
  else
    update public.leave_types set name_ar = nm, name_en = coalesce(nullif(btrim(p_row->>'name_en'), ''), nm), max_days = nullif(p_row->>'max_days', '')::int,
           min_days = nullif(p_row->>'min_days', '')::int, gender = nullif(p_row->>'gender', ''), min_service_years = nullif(p_row->>'min_service', '')::numeric,
           once_in_service = coalesce((p_row->>'once')::boolean, false), notice_days = nullif(p_row->>'notice_days', '')::int,
           paid = coalesce((p_row->>'paid')::boolean, true), paid_note = case when coalesce((p_row->>'paid')::boolean, true) then 'كامل' else 'بدون أجر' end,
           doc_label = nullif(btrim(p_row->>'doc_label'), ''), yearly_days = nullif(p_row->>'yearly_days', '')::int, active = coalesce((p_row->>'active')::boolean, true)
     where code = p_code and company_id = p_company;
    if not found then raise exception 'نوع الإجازة غير موجود أو من أنواع النظام' using errcode = '42501'; end if;
  end if;
  return c;
end $$;

-- ======================================================================================================================
-- 5. Blackout periods and the share of a department on leave at once (Art. 109/2: «ولصاحب العمل أن يحدد مواعيد هذه الإجازات وفقًا
-- لمقتضيات العمل، أو يمنحها بالتناوب لكي يؤمن سير عمله»). Only annual leave and the company's own types: the leaves the law grants on
-- an event (sick, maternity, bereavement, marriage, Hajj, exams...) are never blocked.
-- ======================================================================================================================
create table if not exists public.leave_blackouts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  department_id uuid references public.departments(id) on delete cascade,
  branch_id uuid references public.branches(id) on delete cascade,
  from_date date not null, to_date date not null,
  reason text not null check (length(btrim(reason)) between 2 and 200),
  mode text not null default 'block' check (mode in ('block','warn')),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  check (to_date >= from_date)
);
create index if not exists leave_blackouts_co on public.leave_blackouts(company_id, from_date);
alter table public.leave_blackouts enable row level security;
revoke all on public.leave_blackouts from anon;
grant select on public.leave_blackouts to authenticated;
drop policy if exists lbo_read on public.leave_blackouts;
create policy lbo_read on public.leave_blackouts for select using (company_id in (select m.company_id from public.members m where m.user_id = (select auth.uid())));
alter table public.companies add column if not exists leave_max_absent_pct int check (leave_max_absent_pct is null or leave_max_absent_pct between 1 and 100),
  add column if not exists leave_absent_block boolean not null default false;

create or replace function public.leave_blackout_save(p_company uuid, p_id uuid, p_row jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid := p_id;
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if nullif(p_row->>'dept', '') is not null and not exists(select 1 from public.departments where id = (p_row->>'dept')::uuid and company_id = p_company) then raise exception 'القسم غير موجود'; end if;
  if nullif(p_row->>'branch', '') is not null and not exists(select 1 from public.branches where id = (p_row->>'branch')::uuid and company_id = p_company) then raise exception 'الفرع غير موجود'; end if;
  if nullif(p_row->>'from', '') is null or nullif(p_row->>'to', '') is null then raise exception 'حدد بداية الفترة ونهايتها'; end if;
  if (p_row->>'to')::date < (p_row->>'from')::date then raise exception 'تاريخ النهاية قبل البداية'; end if;
  if (p_row->>'to')::date - (p_row->>'from')::date > 92 then raise exception 'فترة المنع لا تزيد على 93 يوما'; end if;
  if p_id is null then
    insert into public.leave_blackouts(company_id, department_id, branch_id, from_date, to_date, reason, mode)
    values (p_company, nullif(p_row->>'dept', '')::uuid, nullif(p_row->>'branch', '')::uuid, (p_row->>'from')::date, (p_row->>'to')::date, btrim(p_row->>'reason'),
            coalesce(nullif(p_row->>'mode', ''), 'block')) returning leave_blackouts.id into v_id;
  else
    update public.leave_blackouts set department_id = nullif(p_row->>'dept', '')::uuid, branch_id = nullif(p_row->>'branch', '')::uuid, from_date = (p_row->>'from')::date,
           to_date = (p_row->>'to')::date, reason = btrim(p_row->>'reason'), mode = coalesce(nullif(p_row->>'mode', ''), 'block') where id = p_id and company_id = p_company;
  end if;
  return v_id;
end $$;
create or replace function public.leave_blackout_delete(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.leave_blackouts where id = p_id;
  if c is null then raise exception 'غير موجود' using errcode = '42501'; end if;
  perform public.require_role(c, array['owner','admin','hr']);
  delete from public.leave_blackouts where id = p_id;
end $$;
create or replace function public.leave_absent_limit_set(p_company uuid, p_pct int, p_block boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if p_pct is not null and p_pct not between 1 and 100 then raise exception 'النسبة من 1 إلى 100'; end if;
  update public.companies set leave_max_absent_pct = p_pct, leave_absent_block = coalesce(p_block, false) where id = p_company;
end $$;

-- the highest number of a department's staff (other than p_emp) on leave on one day of the period
create or replace function public.dept_on_leave_max(p_company uuid, p_dept uuid, p_from date, p_to date, p_emp uuid) returns int
language sql stable security definer set search_path = public as $$
  select coalesce(max(c), 0)::int from (
    select g::date d, count(distinct q.employee_id) c
      from generate_series(p_from, least(p_to, p_from + 120), interval '1 day') g
      join public.requests q on q.company_id = p_company and q.kind = 'leave' and q.status in ('pending','approved') and g::date between q.from_date and q.to_date
                            and q.employee_id is distinct from p_emp
      join public.employees x on x.id = q.employee_id and x.department_id = p_dept
     group by 1) z
$$;
revoke all on function public.dept_on_leave_max(uuid, uuid, date, date, uuid) from public, anon, authenticated;

-- a leave request: the company's own types (active, yearly days, paid or not) and the blackout / department rules; warnings go into
-- payload.cal_warn for the approvers
create or replace function public.requests_leave_policy() returns trigger
language plpgsql security definer set search_path = public as $$
declare lt public.leave_types; e public.employees; used numeric; bo record; n int; mx int; lim int; blk boolean; warn text[] := '{}';
begin
  if new.kind <> 'leave' then return new; end if;
  new.payload := coalesce(new.payload, '{}'::jsonb) - 'cal_warn' - 'ctype';
  select * into lt from public.leave_types where code = new.sub;
  if found and lt.company_id is not null then
    if lt.company_id <> new.company_id or not lt.active then raise exception 'نوع إجازة غير معروف'; end if;
    if lt.yearly_days is not null then
      select coalesce(sum(q.days), 0) into used from public.requests q where q.employee_id = new.employee_id and q.kind = 'leave' and q.status in ('pending','approved')
         and (q.sub = lt.code or q.payload->>'ctype' = lt.code) and extract(year from q.from_date) = extract(year from new.from_date);
      if used + coalesce(new.days, 0) > lt.yearly_days then raise exception 'رصيد «%» % يوما في السنة (المستخدم %)', lt.name_ar, lt.yearly_days, used; end if;
    end if;
    if not lt.paid then new.payload := new.payload || jsonb_build_object('ctype', lt.code); new.sub := 'unpaid'; end if;
  end if;
  if new.sub = 'annual' or (lt.code is not null and lt.company_id is not null) then
    select * into e from public.employees where id = new.employee_id;
    for bo in select b.* from public.leave_blackouts b where b.company_id = new.company_id and b.from_date <= new.to_date and b.to_date >= new.from_date
                and (b.department_id is null or b.department_id is not distinct from e.department_id) and (b.branch_id is null or b.branch_id is not distinct from e.branch_id)
              order by b.mode, b.from_date loop
      if bo.mode = 'block' then
        raise exception 'لا تُمنح الإجازة بين % و%: %. لصاحب العمل تحديد مواعيد الإجازات حسب مقتضيات العمل (م109)', bo.from_date, bo.to_date, bo.reason; end if;
      warn := warn || ('فترة ذروة ' || bo.from_date || ' – ' || bo.to_date || ': ' || bo.reason);
    end loop;
    select c.leave_max_absent_pct, c.leave_absent_block into lim, blk from public.companies c where c.id = new.company_id;
    if lim is not null and e.department_id is not null then
      select count(*) into n from public.employees x where x.company_id = new.company_id and x.department_id = e.department_id and x.hire_date <= new.to_date
         and (x.end_date is null or x.end_date >= new.from_date);
      mx := public.dept_on_leave_max(new.company_id, e.department_id, new.from_date, new.to_date, new.employee_id);
      if n > 0 and (mx + 1) * 100.0 / n > lim then
        if blk then raise exception 'تتجاوز الإجازة حد الغائبين في القسم (% من %، الحد %%%)', mx + 1, n, lim; end if;
        warn := warn || ('الغائبون في القسم مع هذه الإجازة ' || (mx + 1) || ' من ' || n || ' (الحد ' || lim || '%)');
      end if;
    end if;
    if cardinality(warn) > 0 then new.payload := new.payload || jsonb_build_object('cal_warn', to_jsonb(warn)); end if;
  end if;
  return new;
end $$;
revoke all on function public.requests_leave_policy() from public, anon, authenticated;
drop trigger if exists requests_leave_policy on public.requests;
create trigger requests_leave_policy before insert on public.requests for each row when (new.kind = 'leave') execute function public.requests_leave_policy();

-- ======================================================================================================================
-- 5b. Leave years, carry-over (Art. 110) and the annual leave plan (Art. 109/2)
-- Art. 110 (labor_law.json): «1- للعامل بموافقة صاحب العمل أن يؤجل إجازته السنوية أو أيامًا منها إلى السنة التالية.
--   2 - لصاحب العمل حق تأجيل إجازة العامل بعد نهاية سنة استحقاقها إذا اقتضت ظروف العمل ذلك لمدة لا تزيد على تسعين يومًا، فإذا اقتضت ظروف
--   العمل استمرار التأجيل وجب الحصول على موافقة العامل كتابة، على ألا يتعدى التأجيل نهاية السنة التالية لسنة استحقاق الإجازة.»
-- Art. 109/2: «يجب أن يتمتع العامل بإجازته في سنة استحقاقها ... وعليه إشعار العامل بالميعاد المحدد لتمتعه بالإجازة بوقت كافٍ لا يقل
--   عن ثلاثين يومًا.» The balance never lapses in Waad (it cannot be waived, Art. 109/2; unused days are paid on leaving, Art. 111):
-- the tracking shows what must be scheduled, deferred or consented to.
-- ======================================================================================================================
create table if not exists public.leave_deferrals (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  year_from date not null,                                  -- the start of the leave (service) year whose days are deferred
  kind text not null check (kind in ('worker','employer')), -- Art. 110/1 (the worker asks, the employer agrees) / Art. 110/2
  days numeric(6,2) not null check (days > 0),
  until date not null,
  consent_at timestamptz, consent_by text check (consent_by in ('app','paper')),
  note text check (note is null or length(note) <= 300),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (employee_id, year_from, kind)
);
create index if not exists leave_deferrals_co on public.leave_deferrals(company_id);
alter table public.leave_deferrals enable row level security;
revoke all on public.leave_deferrals from anon;
grant select on public.leave_deferrals to authenticated;
drop policy if exists ldf_read on public.leave_deferrals;
create policy ldf_read on public.leave_deferrals for select using (
  ((company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp')))
   and (company_id in (select public.unscoped_cos()) or public.emp_branch_ok(company_id, employee_id)))
  or employee_id in (select public.my_emp_ids()));

create table if not exists public.leave_plans (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  from_date date not null, to_date date not null,
  status text not null default 'planned' check (status in ('planned','requested','cancelled')),
  notified_on date not null default current_date,
  agreed boolean not null default false,                     -- the worker agreed to a shorter notice than 30 days
  ack_at timestamptz, request_id uuid references public.requests(id) on delete set null,
  note text check (note is null or length(note) <= 300),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  check (to_date >= from_date)
);
create index if not exists leave_plans_co on public.leave_plans(company_id, from_date);
create index if not exists leave_plans_emp on public.leave_plans(employee_id);
alter table public.leave_plans enable row level security;
revoke all on public.leave_plans from anon;
grant select on public.leave_plans to authenticated;
drop policy if exists lpl_read on public.leave_plans;
create policy lpl_read on public.leave_plans for select using (
  ((company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_att')))
   and (company_id in (select public.unscoped_cos()) or public.emp_branch_ok(company_id, employee_id)))
  or employee_id in (select public.my_emp_ids()));

-- the annual leave of each leave year (service year from the hire date in the company's calendar): accrued in the year, what is left
-- of it after the days taken (oldest first)
create or replace function public.leave_year_buckets(p_emp uuid, p_as_of date)
returns table(yr int, y_from date, y_to date, accrued numeric, remaining numeric)
language plpgsql stable security definer set search_path = public as $$
declare e public.employees; cal text; k int := 0; f date; t date; a0 numeric := 0; a1 numeric; cum numeric := 0; tk numeric;
begin
  select * into e from public.employees where id = p_emp;
  if not found then return; end if;
  select coalesce(contract_calendar, 'g') into cal from public.companies where id = e.company_id;
  select x.taken into tk from public.annual_leave_raw(e, p_as_of) x;
  loop
    f := public.cal_add_years(e.hire_date, k, cal);
    exit when f > p_as_of or k > 60;
    t := public.cal_add_years(e.hire_date, k + 1, cal) - 1;
    a1 := case when e.leave_open_date is not null and least(t, p_as_of) < e.leave_open_date then 0
               else (select x.accrued from public.annual_leave_raw(e, least(t, p_as_of)) x) end;
    cum := cum + (a1 - a0);
    yr := k + 1; y_from := f; y_to := t; accrued := round(a1 - a0, 2);
    remaining := round(greatest(0, least(a1 - a0, cum - tk)), 2);
    return next;
    a0 := a1; k := k + 1;
  end loop;
end $$;
revoke all on function public.leave_year_buckets(uuid, date) from public, anon, authenticated;

-- the state of each past year's days not taken: grace (the employer may defer up to 90 days after the year), deferred (with the
-- worker's request or within 90 days, or with his written consent), needs consent, or beyond the end of the following year
create or replace function public.leave_carry_status(p_emp uuid, p_as_of date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare b record; d record; res jsonb := '[]'; st text; lim date;
begin
  for b in select * from public.leave_year_buckets(p_emp, p_as_of) x where x.y_to < p_as_of and x.remaining > 0 order by x.y_from loop
    select * into d from public.leave_deferrals x where x.employee_id = p_emp and x.year_from = b.y_from order by (x.kind = 'worker') desc, x.created_at desc limit 1;
    lim := (b.y_to + interval '1 year')::date;                                     -- the end of the following year (Art. 110)
    st := case when p_as_of > lim then 'beyond'
               when d.id is null then case when p_as_of <= b.y_to + 90 then 'grace' else 'needs_action' end
               when d.consent_at is null and (d.kind = 'worker' or d.until > b.y_to + 90) then case when p_as_of <= b.y_to + 90 and d.kind = 'employer' then 'deferred' else 'needs_consent' end
               when p_as_of > d.until then 'expired'
               else 'deferred' end;
    res := res || jsonb_build_array(jsonb_build_object('yr', b.yr, 'from', b.y_from, 'to', b.y_to, 'accrued', b.accrued, 'left', b.remaining, 'status', st, 'limit', lim,
             'grace_to', b.y_to + 90, 'deferral', case when d.id is not null then jsonb_build_object('id', d.id, 'kind', d.kind, 'days', d.days, 'until', d.until,
                                                       'consent', d.consent_at, 'by', d.consent_by) end));
  end loop;
  return res;
end $$;
revoke all on function public.leave_carry_status(uuid, date) from public, anon, authenticated;

create or replace function public.leave_carry_report(p_company uuid, p_as_of date default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare e record; res jsonb := '[]'; s jsonb; d date := coalesce(p_as_of, public.riyadh_today());
begin
  if not coalesce((public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_emp')), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  for e in select x.id, x.full_name, x.emp_no, x.hire_date from public.employees x
            where x.company_id = p_company and x.hire_date <= d - 365 and (x.end_date is null or x.end_date >= d) and public.emp_branch_ok(p_company, x.id)
            order by x.emp_no loop
    s := public.leave_carry_status(e.id, d);
    if jsonb_array_length(s) > 0 then
      res := res || jsonb_build_array(jsonb_build_object('emp', e.id, 'name', e.full_name, 'emp_no', e.emp_no, 'years', s,
               'plan', (select jsonb_agg(jsonb_build_object('from', p.from_date, 'to', p.to_date, 'status', p.status) order by p.from_date) from public.leave_plans p
                         where p.employee_id = e.id and p.status <> 'cancelled' and p.to_date >= d)));
    end if;
  end loop;
  return res;
end $$;

create or replace function public.leave_defer_set(p_emp uuid, p_year_from date, p_kind text, p_days numeric, p_until date, p_paper boolean default false, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare e public.employees; b record; v_id uuid;
begin
  select * into e from public.employees where id = p_emp;
  if not found then raise exception 'الموظف غير موجود'; end if;
  perform public.require_role(e.company_id, array['owner','admin','hr']);
  if not coalesce(public.emp_branch_ok(e.company_id, p_emp), false) then raise exception 'الموظف خارج فروعك' using errcode = '42501'; end if;
  if p_kind not in ('worker','employer') then raise exception 'نوع التأجيل غير صحيح'; end if;
  select * into b from public.leave_year_buckets(p_emp, public.riyadh_today()) x where x.y_from = p_year_from;
  if b.yr is null then raise exception 'سنة الاستحقاق غير صحيحة'; end if;
  if coalesce(p_days, 0) <= 0 then raise exception 'أدخل عدد الأيام'; end if;
  if p_until is null or p_until <= b.y_to then raise exception 'تاريخ التأجيل بعد نهاية سنة الاستحقاق'; end if;
  if p_until > (b.y_to + interval '1 year')::date then
    raise exception 'لا يتعدى التأجيل نهاية السنة التالية لسنة استحقاق الإجازة (%) — م110', (b.y_to + interval '1 year')::date; end if;
  insert into public.leave_deferrals(company_id, employee_id, year_from, kind, days, until, consent_at, consent_by, note)
  values (e.company_id, p_emp, p_year_from, p_kind, p_days, p_until, case when p_paper then now() end, case when p_paper then 'paper' end, nullif(btrim(p_note), ''))
  on conflict (employee_id, year_from, kind) do update set days = excluded.days, until = excluded.until,
     consent_at = coalesce(excluded.consent_at, case when leave_deferrals.until >= excluded.until then leave_deferrals.consent_at end),
     consent_by = coalesce(excluded.consent_by, case when leave_deferrals.until >= excluded.until then leave_deferrals.consent_by end), note = excluded.note
  returning leave_deferrals.id into v_id;
  return v_id;
end $$;

-- the worker consents in Waad (his own written consent, Art. 110)
create or replace function public.leave_defer_consent(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare d public.leave_deferrals;
begin
  select * into d from public.leave_deferrals where id = p_id for update;
  if not found or not coalesce(d.employee_id = public.my_employee(d.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if d.consent_at is not null then raise exception 'سبق تسجيل موافقتك'; end if;
  update public.leave_deferrals set consent_at = now(), consent_by = 'app' where id = p_id;
end $$;

create or replace function public.leave_plan_set(p_emp uuid, p_from date, p_to date, p_agreed boolean default false, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare e public.employees; v_id uuid;
begin
  select * into e from public.employees where id = p_emp;
  if not found then raise exception 'الموظف غير موجود'; end if;
  perform public.require_role(e.company_id, array['owner','admin','hr']);
  if not coalesce(public.emp_branch_ok(e.company_id, p_emp), false) then raise exception 'الموظف خارج فروعك' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from then raise exception 'حدد بداية الإجازة ونهايتها'; end if;
  if p_from < public.riyadh_today() then raise exception 'الخطة لإجازة قادمة'; end if;
  if p_from < public.riyadh_today() + 30 and not coalesce(p_agreed, false) then
    raise exception 'يُشعر العامل بموعد إجازته قبل 30 يوما على الأقل (م109)؛ لموعد أقرب سجّل موافقة العامل'; end if;
  if exists(select 1 from public.leave_plans x where x.employee_id = p_emp and x.status <> 'cancelled' and x.from_date <= p_to and x.to_date >= p_from) then
    raise exception 'الخطة تتداخل مع إجازة مخططة'; end if;
  insert into public.leave_plans(company_id, employee_id, from_date, to_date, notified_on, agreed, note)
  values (e.company_id, p_emp, p_from, p_to, public.riyadh_today(), coalesce(p_agreed, false), nullif(btrim(p_note), '')) returning leave_plans.id into v_id;
  return v_id;
end $$;
create or replace function public.leave_plan_cancel(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare p public.leave_plans;
begin
  select * into p from public.leave_plans where id = p_id for update;
  if not found then raise exception 'غير موجود' using errcode = '42501'; end if;
  perform public.require_role(p.company_id, array['owner','admin','hr']);
  if p.status <> 'planned' then raise exception 'قُدّم طلب الإجازة من الخطة؛ يُلغى الطلب نفسه'; end if;
  update public.leave_plans set status = 'cancelled' where id = p_id;
end $$;
-- the worker acknowledges the notice, or turns the planned dates into his leave request
create or replace function public.leave_plan_ack(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare p public.leave_plans;
begin
  select * into p from public.leave_plans where id = p_id for update;
  if not found or not coalesce(p.employee_id = public.my_employee(p.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.leave_plans set ack_at = coalesce(ack_at, now()) where id = p_id;
end $$;
create or replace function public.leave_plan_request(p_id uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare p public.leave_plans; rid uuid;
begin
  select * into p from public.leave_plans where id = p_id for update;
  if not found or not coalesce(p.employee_id = public.my_employee(p.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p.status <> 'planned' then raise exception 'قُدّم الطلب مسبقا أو أُلغيت الخطة'; end if;
  rid := public.submit_request(p.company_id, 'leave', 'annual', p.from_date, p.to_date, null, jsonb_build_object('plan', p.id), 'من خطة الإجازات السنوية');
  update public.leave_plans set status = 'requested', request_id = rid, ack_at = coalesce(ack_at, now()) where id = p_id;
  return rid;
end $$;

create or replace function public.leave_plan_list(p_company uuid, p_year int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce((public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_att')), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'emp', p.employee_id, 'name', e.full_name, 'emp_no', e.emp_no, 'dept', d.name, 'from', p.from_date, 'to', p.to_date,
      'status', p.status, 'notified', p.notified_on, 'agreed', p.agreed, 'ack', p.ack_at, 'note', p.note,
      'req_status', (select q.status from public.requests q where q.id = p.request_id)) order by p.from_date, e.emp_no)
    from public.leave_plans p join public.employees e on e.id = p.employee_id left join public.departments d on d.id = e.department_id
   where p.company_id = p_company and extract(year from p.from_date) = p_year and public.emp_branch_ok(p_company, p.employee_id)), '[]'::jsonb);
end $$;

-- the worker's own view: his planned leave, the deferrals waiting for his consent, his leave years
create or replace function public.my_leave_overview(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company);
begin
  if me is null then raise exception 'حسابك غير مربوط بسجل موظف' using errcode = '42501'; end if;
  return jsonb_build_object(
    'plans', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'from', p.from_date, 'to', p.to_date, 'status', p.status, 'notified', p.notified_on, 'ack', p.ack_at, 'note', p.note) order by p.from_date)
                        from public.leave_plans p where p.employee_id = me and p.status <> 'cancelled' and p.to_date >= public.riyadh_today() - 30), '[]'::jsonb),
    'deferrals', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'year_from', d.year_from, 'kind', d.kind, 'days', d.days, 'until', d.until, 'consent', d.consent_at,
                                 'needs', d.consent_at is null and (d.kind = 'worker' or d.until > (select b.y_to from public.leave_year_buckets(me, public.riyadh_today()) b where b.y_from = d.year_from) + 90))
                                 order by d.year_from) from public.leave_deferrals d where d.employee_id = me and d.until >= public.riyadh_today()), '[]'::jsonb),
    'years', public.leave_carry_status(me, public.riyadh_today()),
    'entitlement', public.emp_annual_days(me));
end $$;

-- ======================================================================================================================
-- 6. The absence counter of Art. 80/7 (labor_law.json): «إذا تغيب العامل دون سبب مشروع أكثر من ثلاثين يومًا خلال السنة العقدية الواحدة
-- أو أكثر من خمسة عشر يومًا متتالية، على أن يسبق الفصل إنذار كتابي من صاحب العمل للعامل بعد غيابه عشرين يومًا في الحالة الأولى
-- وانقطاعه عشرة أيام في الحالة الثانية.» And the opening of Art. 80: the employer must let the worker state his objection. Waad counts,
-- reminds of the written warning and prints it; it never ends a contract (the decision and its procedure are the employer's).
-- ======================================================================================================================
create table if not exists public.absence_marks (
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  day date not null,
  kind text not null check (kind in ('absent','excused')),   -- absent: recorded by HR (companies without attendance); excused: a lawful reason
  note text check (note is null or length(note) <= 300),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  primary key (employee_id, day)
);
create table if not exists public.absence_warnings (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  kind text not null check (kind in ('total','streak')),
  contract_year date not null,
  days int not null,
  issued_on date not null default current_date,
  note text check (note is null or length(note) <= 500),
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists absence_warnings_emp on public.absence_warnings(employee_id, contract_year);
create index if not exists absence_warnings_co on public.absence_warnings(company_id);
create index if not exists absence_marks_co on public.absence_marks(company_id, day);
alter table public.absence_marks enable row level security;
alter table public.absence_warnings enable row level security;
revoke all on public.absence_marks, public.absence_warnings from anon;
grant select on public.absence_marks, public.absence_warnings to authenticated;
drop policy if exists abm_read on public.absence_marks;
create policy abm_read on public.absence_marks for select using (
  ((company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_att')))
   and (company_id in (select public.unscoped_cos()) or public.emp_branch_ok(company_id, employee_id)))
  or employee_id in (select public.my_emp_ids()));
drop policy if exists abw_read on public.absence_warnings;
create policy abw_read on public.absence_warnings for select using (
  ((company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_disc')))
   and (company_id in (select public.unscoped_cos()) or public.emp_branch_ok(company_id, employee_id)))
  or employee_id in (select public.my_emp_ids()));

-- the days of absence without a lawful reason: working days of the attendance calendar with no punch and no approved leave (as the
-- payroll counts them, 0255 att_month), plus the days HR recorded, less the days HR excused
create or replace function public.absent_dates(p_emp uuid, p_from date, p_to date) returns setof date
language plpgsql stable security definer set search_path = public as $$
declare e public.employees; c public.companies; s public.shifts;
begin
  select * into e from public.employees x where x.id = p_emp;
  select * into c from public.companies x where x.id = e.company_id;
  if c.att_enabled and not e.att_exempt then
    s := public.employee_shift(p_emp);
    return query
    select g::date from generate_series(greatest(p_from, e.hire_date, coalesce(c.att_start, p_to + 1)),
                                        least(p_to, coalesce(e.end_date, p_to), public.riyadh_today() - 1), interval '1 day') g
      left join public.shift_roster r on r.employee_id = p_emp and r.day = g::date
     where case when r.employee_id is not null then not r.off and r.shift_id is not null
                else s.id is not null and extract(dow from g::date)::int = any(s.work_days) end
       and not exists(select 1 from public.holidays h where h.company_id = e.company_id and h.day = g::date)
       and not exists(select 1 from public.attendance a where a.employee_id = p_emp and a.day = g::date)
       and not exists(select 1 from public.requests q where q.employee_id = p_emp and q.kind in ('leave','remote') and q.status = 'approved' and g::date between q.from_date and q.to_date)
       and not exists(select 1 from public.absence_marks m where m.employee_id = p_emp and m.day = g::date and m.kind = 'excused')
    union
    select m.day from public.absence_marks m where m.employee_id = p_emp and m.kind = 'absent' and m.day between p_from and p_to;
  else
    return query select m.day from public.absence_marks m where m.employee_id = p_emp and m.kind = 'absent' and m.day between p_from and p_to;
  end if;
end $$;
revoke all on function public.absent_dates(uuid, date, date) from public, anon, authenticated;

-- the contract year containing p_as_of and the counts. Consecutive absence: absent days with no day of work (a punch) or approved
-- leave between them and at most 3 days apart (a rest day or a holiday does not break the absence)
create or replace function public.absence_count(p_emp uuid, p_as_of date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare e public.employees; cal text; k int; cf date; ct date; tot int; mx int := 0; cur int := 0; prev date; d date; last date; wt int; ws int; now_streak int;
begin
  select * into e from public.employees where id = p_emp;
  select coalesce(contract_calendar, 'g') into cal from public.companies where id = e.company_id;
  k := floor(public.service_years(e.hire_date, p_as_of, cal))::int;
  cf := public.cal_add_years(e.hire_date, k, cal);
  if cf > p_as_of then k := k - 1; cf := public.cal_add_years(e.hire_date, k, cal); end if;
  ct := public.cal_add_years(e.hire_date, k + 1, cal) - 1;
  tot := 0;
  for d in select x from public.absent_dates(p_emp, cf, least(ct, p_as_of)) x order by 1 loop
    tot := tot + 1;
    if prev is not null and d - prev <= 3
       and not exists(select 1 from public.attendance a where a.employee_id = p_emp and a.day > prev and a.day < d)
       and not exists(select 1 from public.requests q where q.employee_id = p_emp and q.kind = 'leave' and q.status = 'approved' and q.from_date < d and q.to_date > prev) then
      cur := cur + 1;
    else cur := 1; end if;
    mx := greatest(mx, cur); prev := d; last := d;
  end loop;
  -- the streak still running: the last absence is the latest working day before today (nothing attended since)
  now_streak := case when last is not null and not exists(select 1 from public.attendance a where a.employee_id = p_emp and a.day > last) and p_as_of - last <= 4 then cur else 0 end;
  select max(w.days) filter (where w.kind = 'total'), max(w.days) filter (where w.kind = 'streak') into wt, ws
    from public.absence_warnings w where w.employee_id = p_emp and w.contract_year = cf;
  return jsonb_build_object('from', cf, 'to', ct, 'total', tot, 'streak_max', mx, 'streak_now', now_streak, 'warned_total', wt, 'warned_streak', ws,
    'level', case when (tot > 30 and wt is not null) or (mx > 15 and ws is not null) then 'art80'
                  when tot > 30 or mx > 15 then 'art80_no_warning'
                  when (tot >= 20 and wt is null) or (mx >= 10 and ws is null) then 'warn_due'
                  when wt is not null or ws is not null then 'warned'
                  when tot >= 15 or mx >= 7 then 'watch' else 'ok' end);
end $$;
revoke all on function public.absence_count(uuid, date) from public, anon, authenticated;

create or replace function public.absence_status(p_emp uuid, p_as_of date default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare e public.employees; d date := coalesce(p_as_of, public.riyadh_today());
begin
  select * into e from public.employees where id = p_emp;
  if not found then raise exception 'الموظف غير موجود'; end if;
  if not coalesce(((public.has_role(e.company_id, array['owner','admin','hr']) or public.fin_can(e.company_id, 'hr_att') or public.fin_can(e.company_id, 'hr_disc')) and public.emp_branch_ok(e.company_id, p_emp)), false)
     and not coalesce(e.id = public.my_employee(e.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return public.absence_count(p_emp, d) || jsonb_build_object('days', coalesce((select jsonb_agg(x order by x) from public.absent_dates(p_emp,
            (public.absence_count(p_emp, d)->>'from')::date, d) x), '[]'::jsonb));
end $$;

create or replace function public.absence_report(p_company uuid, p_as_of date default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare e record; s jsonb; res jsonb := '[]'; d date := coalesce(p_as_of, public.riyadh_today());
begin
  if not coalesce((public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_att') or public.fin_can(p_company, 'hr_disc')), false) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  for e in select x.id, x.full_name, x.emp_no, x.department_id from public.employees x
            where x.company_id = p_company and x.hire_date <= d and (x.end_date is null or x.end_date >= d) and public.emp_branch_ok(p_company, x.id) order by x.emp_no loop
    s := public.absence_count(e.id, d);
    if (s->>'total')::int > 0 then
      res := res || jsonb_build_array(s || jsonb_build_object('emp', e.id, 'name', e.full_name, 'emp_no', e.emp_no,
                                                              'dept', (select name from public.departments where id = e.department_id)));
    end if;
  end loop;
  return res;
end $$;

create or replace function public.absence_mark_set(p_emp uuid, p_day date, p_kind text, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare e public.employees;
begin
  select * into e from public.employees where id = p_emp;
  if not found then raise exception 'الموظف غير موجود'; end if;
  if not coalesce((public.has_role(e.company_id, array['owner','admin','hr']) or public.fin_can(e.company_id, 'hr_att_edit')), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not coalesce(public.emp_branch_ok(e.company_id, p_emp), false) then raise exception 'الموظف خارج فروعك' using errcode = '42501'; end if;
  perform public.not_own_pay(e.company_id, p_emp);
  if p_day is null or p_day > public.riyadh_today() then raise exception 'حدد يوما مضى'; end if;
  if p_day < e.hire_date or (e.end_date is not null and p_day > e.end_date) then raise exception 'اليوم خارج مدة الخدمة'; end if;
  if p_kind is null or p_kind = '' then delete from public.absence_marks where employee_id = p_emp and day = p_day; return; end if;
  if p_kind not in ('absent','excused') then raise exception 'النوع غير صحيح'; end if;
  if p_kind = 'excused' and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب السبب المشروع للغياب'; end if;
  if p_kind = 'absent' and exists(select 1 from public.attendance a where a.employee_id = p_emp and a.day = p_day) then raise exception 'للموظف تسجيل حضور في هذا اليوم'; end if;
  insert into public.absence_marks(company_id, employee_id, day, kind, note) values (e.company_id, p_emp, p_day, p_kind, nullif(btrim(p_note), ''))
  on conflict (employee_id, day) do update set kind = excluded.kind, note = excluded.note, created_by = auth.uid(), created_at = now();
end $$;

-- record the written warning the employer gave (the letter is printed from the screen); only when the count reached its threshold
create or replace function public.absence_warn_issue(p_emp uuid, p_kind text, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare e public.employees; s jsonb; v_id uuid; n int;
begin
  select * into e from public.employees where id = p_emp;
  if not found then raise exception 'الموظف غير موجود'; end if;
  if not coalesce((public.has_role(e.company_id, array['owner','admin','hr']) or public.fin_can(e.company_id, 'hr_disc')), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not coalesce(public.emp_branch_ok(e.company_id, p_emp), false) then raise exception 'الموظف خارج فروعك' using errcode = '42501'; end if;
  perform public.not_own_pay(e.company_id, p_emp);
  s := public.absence_count(p_emp, public.riyadh_today());
  if p_kind = 'total' then n := (s->>'total')::int; if n < 20 then raise exception 'الإنذار بعد غياب 20 يوما في السنة العقدية (م80)، الغياب الآن %', n; end if;
  elsif p_kind = 'streak' then n := (s->>'streak_max')::int; if n < 10 then raise exception 'الإنذار بعد انقطاع 10 أيام متتالية (م80)، أطول انقطاع الآن %', n; end if;
  else raise exception 'نوع الإنذار غير صحيح'; end if;
  insert into public.absence_warnings(company_id, employee_id, kind, contract_year, days, issued_on, note)
  values (e.company_id, p_emp, p_kind, (s->>'from')::date, n, public.riyadh_today(), nullif(btrim(p_note), '')) returning absence_warnings.id into v_id;
  return v_id;
end $$;

revoke all on function public.emp_annual_days(uuid), public.leave_policy_save(uuid, uuid, jsonb), public.leave_policy_delete(uuid), public.leave_policy_assign(uuid, uuid[], uuid),
  public.leave_type_save(uuid, text, jsonb), public.leave_blackout_save(uuid, uuid, jsonb), public.leave_blackout_delete(uuid), public.leave_absent_limit_set(uuid, int, boolean),
  public.leave_carry_report(uuid, date), public.leave_defer_set(uuid, date, text, numeric, date, boolean, text), public.leave_defer_consent(uuid),
  public.leave_plan_set(uuid, date, date, boolean, text), public.leave_plan_cancel(uuid), public.leave_plan_ack(uuid), public.leave_plan_request(uuid),
  public.leave_plan_list(uuid, int), public.my_leave_overview(uuid), public.absence_status(uuid, date), public.absence_report(uuid, date),
  public.absence_mark_set(uuid, date, text, text), public.absence_warn_issue(uuid, text, text) from public, anon;
grant execute on function public.emp_annual_days(uuid), public.leave_policy_save(uuid, uuid, jsonb), public.leave_policy_delete(uuid), public.leave_policy_assign(uuid, uuid[], uuid),
  public.leave_type_save(uuid, text, jsonb), public.leave_blackout_save(uuid, uuid, jsonb), public.leave_blackout_delete(uuid), public.leave_absent_limit_set(uuid, int, boolean),
  public.leave_carry_report(uuid, date), public.leave_defer_set(uuid, date, text, numeric, date, boolean, text), public.leave_defer_consent(uuid),
  public.leave_plan_set(uuid, date, date, boolean, text), public.leave_plan_cancel(uuid), public.leave_plan_ack(uuid), public.leave_plan_request(uuid),
  public.leave_plan_list(uuid, int), public.my_leave_overview(uuid), public.absence_status(uuid, date), public.absence_report(uuid, date),
  public.absence_mark_set(uuid, date, text, text), public.absence_warn_issue(uuid, text, text) to authenticated;

-- ======================================================================================================================
-- 7. Fingerprint devices that push their punches. Each device has a serial and a secret token (only its SHA-256 is kept); a device
-- or the small bridge program on the office network (ZKTeco «ADMS / cloud server» pointed at it) sends punches to att_device_push.
-- First punch of a day = check-in, last = check-out (as the file import, 0118); a day HR corrected or a forgotten-punch request set
-- is left alone; days inside an approved payroll are skipped (0261).
-- ======================================================================================================================
create table if not exists public.att_devices (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  branch_id uuid references public.branches(id) on delete set null,
  name text not null check (length(btrim(name)) between 2 and 80),
  serial text not null check (serial ~ '^[A-Za-z0-9_-]{3,40}$'),
  token_hash text not null,
  active boolean not null default true,
  last_seen timestamptz, last_count int not null default 0, total_count bigint not null default 0,
  win_start timestamptz, win_calls int not null default 0,
  created_at timestamptz not null default now(),
  unique (company_id, serial)
);
create unique index if not exists att_devices_serial on public.att_devices(serial);
create table if not exists public.att_device_punches (
  device_id uuid not null references public.att_devices(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  at timestamptz not null,
  received_at timestamptz not null default now(),
  primary key (employee_id, at)
);
create index if not exists att_device_punches_dev on public.att_device_punches(device_id, received_at desc);
create index if not exists att_device_punches_co on public.att_device_punches(company_id);
alter table public.att_devices enable row level security;
alter table public.att_device_punches enable row level security;
revoke all on public.att_devices, public.att_device_punches from anon;
revoke all on public.att_devices from authenticated;
grant select (id, company_id, branch_id, name, serial, active, last_seen, last_count, total_count, created_at) on public.att_devices to authenticated;
grant select on public.att_device_punches to authenticated;
drop policy if exists atd_read on public.att_devices;
create policy atd_read on public.att_devices for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_att')));
drop policy if exists atdp_read on public.att_device_punches;
create policy atdp_read on public.att_device_punches for select using (
  ((company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_att')))
   and (company_id in (select public.unscoped_cos()) or public.emp_branch_ok(company_id, employee_id)))
  or employee_id in (select public.my_emp_ids()));

-- create or edit a device; a new device (or p_new_token) returns its token once
create or replace function public.att_device_save(p_company uuid, p_id uuid, p_name text, p_serial text, p_branch uuid, p_active boolean default true, p_new_token boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_id uuid := p_id; tok text;
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if p_branch is not null and not exists(select 1 from public.branches where id = p_branch and company_id = p_company) then raise exception 'الفرع لا يخص هذه المنشأة'; end if;
  if coalesce(p_serial, '') !~ '^[A-Za-z0-9_-]{3,40}$' then raise exception 'الرقم التسلسلي للجهاز حروف إنجليزية وأرقام (3 إلى 40)'; end if;
  if exists(select 1 from public.att_devices where serial = p_serial and id is distinct from p_id) then raise exception 'هذا الرقم التسلسلي مسجل لجهاز آخر'; end if;
  if p_id is null or p_new_token then tok := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', ''); end if;
  if p_id is null then
    insert into public.att_devices(company_id, branch_id, name, serial, token_hash, active)
    values (p_company, p_branch, btrim(p_name), p_serial, encode(sha256(convert_to(tok, 'UTF8')), 'hex'), coalesce(p_active, true)) returning att_devices.id into v_id;
  else
    update public.att_devices set branch_id = p_branch, name = btrim(p_name), serial = p_serial, active = coalesce(p_active, true),
           token_hash = case when tok is not null then encode(sha256(convert_to(tok, 'UTF8')), 'hex') else token_hash end
     where id = p_id and company_id = p_company;
    if not found then raise exception 'الجهاز غير موجود'; end if;
  end if;
  return jsonb_build_object('id', v_id, 'token', tok);
end $$;
create or replace function public.att_device_delete(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.att_devices where id = p_id;
  if c is null then raise exception 'الجهاز غير موجود' using errcode = '42501'; end if;
  perform public.require_role(c, array['owner','admin','hr']);
  delete from public.att_devices where id = p_id;
end $$;

-- the attendance day of one employee from his device punches (internal)
create or replace function public.att_device_apply(p_emp uuid, p_day date, p_dev text) returns boolean
language plpgsql security definer set search_path = public as $$
declare e public.employees; a public.attendance; ti timestamptz; tout timestamptz; s public.shifts; aid uuid;
begin
  if public.att_day_locked(p_emp, p_day) then return false; end if;
  select * into e from public.employees where id = p_emp;
  select min(p.at), max(p.at) into ti, tout from public.att_device_punches p
   where p.employee_id = p_emp and (p.at at time zone 'Asia/Riyadh')::date = p_day;
  if ti is null then return false; end if;
  select * into a from public.attendance where employee_id = p_emp and day = p_day;
  if a.id is not null and (a.source = 'request' or (a.source = 'hr' and coalesce(a.note, '') not like 'جهاز البصمة%' and coalesce(a.note, '') <> 'استيراد من جهاز البصمة')) then
    return false; end if;                                                   -- HR's correction or an approved forgotten-punch request wins
  if a.id is not null and a.source = 'self' then ti := least(ti, a.check_in); tout := greatest(tout, coalesce(a.check_out, tout)); end if;
  if tout <= ti + interval '1 minute' then tout := null; end if;            -- one punch so far: checked in
  if a.id is null then
    s := public.employee_shift_on(p_emp, p_day);
    insert into public.attendance(company_id, employee_id, day, shift_id, check_in, check_out, source, note, updated_by)
    values (e.company_id, p_emp, p_day, s.id, ti, tout, 'hr', left('جهاز البصمة: ' || p_dev, 200), null) returning id into aid;
  else
    update public.attendance set check_in = ti, check_out = tout, source = case when a.source = 'self' then 'self' else 'hr' end,
           note = case when a.source = 'self' then a.note else left('جهاز البصمة: ' || p_dev, 200) end, updated_at = now() where id = a.id;
    aid := a.id;
  end if;
  perform public.att_recalc(aid);
  return true;
end $$;
revoke all on function public.att_device_apply(uuid, date, text) from public, anon, authenticated;

-- called by the device bridge without a sign-in: p_rows = [{"pin": employee number, "at": "YYYY-MM-DD HH:MM:SS" (Riyadh time)}, ...]
create or replace function public.att_device_push(p_serial text, p_token text, p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare dv public.att_devices; c public.companies; x jsonb; emp uuid; t timestamptz; n int := 0; unk int := 0; bad int := 0; ap int := 0; k record;
begin
  select * into dv from public.att_devices where serial = p_serial for update;
  if not found or not dv.active or dv.token_hash <> encode(sha256(convert_to(coalesce(p_token, ''), 'UTF8')), 'hex') then
    raise exception 'جهاز غير معروف أو رمز غير صحيح' using errcode = '42501'; end if;
  select * into c from public.companies where id = dv.company_id;
  if not c.att_enabled then raise exception 'تسجيل الحضور غير مفعّل في المنشأة'; end if;
  -- at most 60 calls a minute per device
  if dv.win_start is null or dv.win_start < now() - interval '1 minute' then update public.att_devices set win_start = now(), win_calls = 1 where id = dv.id;
  elsif dv.win_calls >= 60 then raise exception 'طلبات كثيرة من الجهاز، أعد المحاولة بعد دقيقة' using errcode = '54000';
  else update public.att_devices set win_calls = win_calls + 1 where id = dv.id; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 5000 then raise exception 'حتى 5,000 حركة في المرة'; end if;
  create temp table if not exists att_push_days(emp uuid, day date, primary key (emp, day)) on commit drop;
  for x in select * from jsonb_array_elements(p_rows) loop
    begin
      t := ((x->>'at')::timestamp at time zone 'Asia/Riyadh');
    exception when others then bad := bad + 1; continue;
    end;
    if t > now() + interval '5 minutes' or t < now() - interval '45 days' then bad := bad + 1; continue; end if;
    select e.id into emp from public.employees e where e.company_id = dv.company_id and e.emp_no = btrim(x->>'pin')
       and e.hire_date <= (t at time zone 'Asia/Riyadh')::date and (e.end_date is null or e.end_date >= (t at time zone 'Asia/Riyadh')::date);
    if emp is null then unk := unk + 1; continue; end if;
    insert into public.att_device_punches(device_id, company_id, employee_id, at) values (dv.id, dv.company_id, emp, date_trunc('second', t)) on conflict do nothing;
    if found then n := n + 1; insert into att_push_days values (emp, (t at time zone 'Asia/Riyadh')::date) on conflict do nothing; end if;
  end loop;
  for k in select * from att_push_days loop
    if public.att_device_apply(k.emp, k.day, dv.name) then ap := ap + 1; end if;
  end loop;
  delete from att_push_days where true;
  update public.att_devices set last_seen = now(), last_count = n, total_count = total_count + n where id = dv.id;
  return jsonb_build_object('saved', n, 'days', ap, 'unknown', unk, 'bad', bad);
end $$;
revoke all on function public.att_device_push(text, text, jsonb) from public;
grant execute on function public.att_device_push(text, text, jsonb) to anon, authenticated;
revoke all on function public.att_device_save(uuid, uuid, text, text, uuid, boolean, boolean), public.att_device_delete(uuid) from public, anon;
grant execute on function public.att_device_save(uuid, uuid, text, text, uuid, boolean, boolean), public.att_device_delete(uuid) to authenticated;

-- ======================================================================================================================
-- 8. Flexible hours and the weekly standard (Art. 98: «ثماني ساعات في اليوم الواحد، إذا اعتمد صاحب العمل المعيار اليومي، أو أكثر من
-- ثمان وأربعين ساعة في الأسبوع، إذا اعتمد المعيار الأسبوعي ... ست ساعات في اليوم، أو ست وثلاثين ساعة في الأسبوع» في رمضان; Art. 101:
-- no more than five hours in a row without a break and «لا يبقى العامل في مكان العمل أكثر من اثنتي عشرة ساعة في اليوم الواحد»).
-- A flexible shift: the time between start and end is the window in which the employee may work; core hours (optional) must be
-- covered; lateness is counted only from the core start; the day is short when the hours worked are below the required hours.
-- A weekly-standard shift may exceed 8 hours a day (a compressed week) within 48 hours a week and 12 hours at work.
-- ======================================================================================================================
alter table public.shifts add column if not exists flex boolean not null default false,
  add column if not exists core_start time, add column if not exists core_end time,
  add column if not exists req_min int check (req_min is null or req_min between 60 and 720),
  add column if not exists std text not null default 'd' check (std in ('d','w'));

create or replace function public.shift_guard() returns trigger language plpgsql set search_path = public as $$
declare wk int := cardinality(new.work_days); work int := public.span_min(new.start_time, new.end_time) - new.break_min;
begin
  if new.std = 'w' then                                              -- 0298: the weekly standard (compressed week)
    if public.span_min(new.start_time, new.end_time) > 720 then raise exception 'لا يبقى العامل في مكان العمل أكثر من 12 ساعة في اليوم — م101'; end if;
    if coalesce(new.req_min, work) * wk > 2880 then raise exception 'ساعات العمل في الأسبوع لا تزيد على 48 ساعة (المعيار الأسبوعي) — م98'; end if;
  elsif new.flex then
    if coalesce(new.req_min, 0) > 480 then raise exception 'ساعات العمل المطلوبة لا تزيد على 8 ساعات في اليوم — م98'; end if;
    if public.span_min(new.start_time, new.end_time) > 720 then raise exception 'لا يبقى العامل في مكان العمل أكثر من 12 ساعة في اليوم — م101'; end if;
  elsif work > 480 then
    raise exception 'ساعات العمل في الوردية لا تزيد على 8 ساعات بعد خصم الراحة — م98'; end if;
  if new.break_min >= public.span_min(new.start_time, new.end_time) then raise exception 'مدة الراحة أطول من الوردية'; end if;
  if new.flex then
    if new.req_min is null then raise exception 'حدد ساعات العمل المطلوبة في اليوم'; end if;
    if new.req_min + new.break_min > public.span_min(new.start_time, new.end_time) then raise exception 'ساعات العمل المطلوبة والراحة أطول من نافذة الدوام'; end if;
    if (new.core_start is null) <> (new.core_end is null) then raise exception 'حدد بداية الساعات الأساسية ونهايتها معا'; end if;
  end if;
  if new.ramadan_start is not null then
    if new.ramadan_start = new.ramadan_end then raise exception 'وقت رمضان: البداية تساوي النهاية'; end if;
    if new.std = 'w' then
      if (public.span_min(new.ramadan_start, new.ramadan_end) - new.break_min) * wk > 2160 then raise exception 'دوام رمضان لا يزيد على 36 ساعة في الأسبوع — م98'; end if;
    elsif public.span_min(new.ramadan_start, new.ramadan_end) - new.break_min > 360 then
      raise exception 'دوام رمضان لا يزيد على 6 ساعات بعد خصم الراحة — م98'; end if;
  end if;
  return new;
end $$;
drop trigger if exists shift_guard on public.shifts;
create trigger shift_guard before insert or update of start_time, end_time, break_min, ramadan_start, ramadan_end, flex, core_start, core_end, req_min, std, work_days on public.shifts
  for each row execute function public.shift_guard();

-- a flexible shift's day: after att_recalc wrote the fixed-shift figures, they are replaced on the same row (no change for other shifts)
create or replace function public.attendance_flex() returns trigger
language plpgsql security definer set search_path = public as $$
declare s public.shifts; req int; late int := 0; early int := 0; extra int := 0; pm int := 0; cl int; ce int; rmd boolean; c public.companies;
begin
  if new.shift_id is null or new.sched_start is null then return new; end if;   -- not a working day of a shift: unchanged
  select * into s from public.shifts where id = new.shift_id;
  if not found or not s.flex then return new; end if;
  req := s.req_min;
  select * into c from public.companies where id = new.company_id;
  select new.day between c.ramadan_from and c.ramadan_to and e.is_muslim into rmd from public.employees e where e.id = new.employee_id;
  if coalesce(rmd, false) then req := least(req, 360); end if;                -- Art. 98: six hours in Ramadan for Muslim workers
  if s.core_start is not null and new.check_in > public.riyadh_ts(new.day, s.core_start) + make_interval(mins => s.grace_min) then
    late := ceil(extract(epoch from new.check_in - public.riyadh_ts(new.day, s.core_start)) / 60)::int; end if;
  if new.check_out is not null then
    if s.std <> 'w' then early := greatest(0, req - new.worked_min - late); end if;
    if s.core_end is not null and new.check_out < public.riyadh_ts(new.day + case when s.core_end <= s.core_start then 1 else 0 end, s.core_end) then
      early := greatest(early, ceil(extract(epoch from public.riyadh_ts(new.day + case when s.core_end <= s.core_start then 1 else 0 end, s.core_end) - new.check_out) / 60)::int); end if;
    extra := greatest(0, new.worked_min - req);
  end if;
  select coalesce(sum(round(coalesce((r.payload->>'hours')::numeric, 0) * 60)), 0)::int into pm
    from public.requests r where r.employee_id = new.employee_id and r.kind = 'permit' and r.status = 'approved' and r.from_date = new.day;
  cl := least(late, pm); ce := least(early, pm - cl);
  new.late_min := late - cl; new.early_min := early - ce; new.permit_min := cl + ce; new.extra_min := extra; new.ot_min := least(new.ot_min, extra);
  return new;
end $$;
revoke all on function public.attendance_flex() from public, anon, authenticated;
drop trigger if exists attendance_flex on public.attendance;
create trigger attendance_flex before update on public.attendance for each row execute function public.attendance_flex();

create or replace function public.shift_flex_set(p_shift uuid, p_flex boolean, p_req_min int, p_core_start time, p_core_end time, p_std text) returns void
language plpgsql security definer set search_path = public as $$
declare s public.shifts;
begin
  select * into s from public.shifts where id = p_shift;
  if not found then raise exception 'الوردية غير موجودة' using errcode = '42501'; end if;
  perform public.require_role(s.company_id, array['owner','admin','hr']);
  if coalesce(p_std, 'd') not in ('d','w') then raise exception 'المعيار غير صحيح'; end if;
  update public.shifts set flex = coalesce(p_flex, false), req_min = case when coalesce(p_flex, false) then p_req_min end,
         core_start = case when coalesce(p_flex, false) then p_core_start end, core_end = case when coalesce(p_flex, false) then p_core_end end, std = coalesce(p_std, 'd')
   where id = p_shift;
end $$;

-- the week of each employee on a flexible or weekly-standard shift: hours worked against the hours required
create or replace function public.flex_week(p_company uuid, p_week_start date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce((public.has_role(p_company, array['owner','admin','hr','manager']) or public.fin_can(p_company, 'hr_att')), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(z order by z->>'emp_no') from (
    select jsonb_build_object('emp', e.id, 'name', e.full_name, 'emp_no', e.emp_no, 'shift', s.name, 'std', s.std,
             'worked', coalesce((select sum(a.worked_min) from public.attendance a where a.employee_id = e.id and a.day between p_week_start and p_week_start + 6), 0),
             'required', coalesce(s.req_min, public.span_min(s.start_time, s.end_time) - s.break_min) *
                         (select count(*) from generate_series(p_week_start, p_week_start + 6, interval '1 day') g where public.is_workday(e.id, g::date)
                            and not exists(select 1 from public.holidays h where h.company_id = p_company and h.day = g::date)
                            and not exists(select 1 from public.requests q where q.employee_id = e.id and q.kind = 'leave' and q.status = 'approved' and g::date between q.from_date and q.to_date)),
             'days', (select count(*) from public.attendance a where a.employee_id = e.id and a.day between p_week_start and p_week_start + 6)) z
      from public.employees e cross join lateral (select * from public.employee_shift_on(e.id, p_week_start)) s
     where e.company_id = p_company and (e.end_date is null or e.end_date >= p_week_start) and e.hire_date <= p_week_start + 6
       and (s.flex or s.std = 'w') and public.emp_branch_ok(p_company, e.id)
       and (public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_att')
            or e.manager_id = public.my_employee(p_company))) q), '[]'::jsonb);
end $$;
revoke all on function public.shift_flex_set(uuid, boolean, int, time, time, text), public.flex_week(uuid, date) from public, anon;
grant execute on function public.shift_flex_set(uuid, boolean, int, time, time, text), public.flex_week(uuid, date) to authenticated;

-- ======================================================================================================================
-- 9. A suggested shift roster: the staffing need per department, shift and weekday; the suggestion respects approved and pending
-- leave, one rest day in every week (Art. 104: «يوم الراحة الأسبوعية ... لا يقل عن أربع وعشرين ساعة متتالية»), at most 48 working
-- hours a week (Art. 98) and the company's limit of consecutive working days; HR reviews it and applies it to the roster.
-- ======================================================================================================================
create table if not exists public.roster_needs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  department_id uuid not null references public.departments(id) on delete cascade,
  shift_id uuid not null references public.shifts(id) on delete cascade,
  dow int not null check (dow between 0 and 6),
  headcount int not null check (headcount between 1 and 500),
  unique (department_id, shift_id, dow)
);
create index if not exists roster_needs_co on public.roster_needs(company_id);
alter table public.roster_needs enable row level security;
revoke all on public.roster_needs from anon;
grant select on public.roster_needs to authenticated;
drop policy if exists rn_read on public.roster_needs;
create policy rn_read on public.roster_needs for select using (company_id in (select public.role_cos(array['owner','admin','hr','manager'])) or company_id in (select public.perm_cos('hr_att')));

create or replace function public.roster_need_set(p_dept uuid, p_shift uuid, p_dows int[], p_count int) returns int
language plpgsql security definer set search_path = public as $$
declare d public.departments; n int;
begin
  select * into d from public.departments where id = p_dept;
  if not found then raise exception 'القسم غير موجود' using errcode = '42501'; end if;
  perform public.require_role(d.company_id, array['owner','admin','hr']);
  if not exists(select 1 from public.shifts where id = p_shift and company_id = d.company_id) then raise exception 'الوردية ليست من المنشأة'; end if;
  delete from public.roster_needs where department_id = p_dept and shift_id = p_shift and dow = any(coalesce(p_dows, '{}'));
  if coalesce(p_count, 0) > 0 then
    insert into public.roster_needs(company_id, department_id, shift_id, dow, headcount)
    select d.company_id, p_dept, p_shift, x, p_count from unnest(coalesce(p_dows, '{}')) x where x between 0 and 6;
  end if;
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function public.roster_suggest(p_dept uuid, p_from date, p_to date, p_max_consec int default 6) returns jsonb
language plpgsql security definer set search_path = public as $$
declare d public.departments; g date; nd record; c record; picked int; asg jsonb := '[]'; gaps jsonb := '[]'; wk date;
begin
  select * into d from public.departments where id = p_dept;
  if not found then raise exception 'القسم غير موجود' using errcode = '42501'; end if;
  perform public.require_role(d.company_id, array['owner','admin','hr']);
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 41 then raise exception 'الفترة حتى 6 أسابيع'; end if;
  if not exists(select 1 from public.roster_needs where department_id = p_dept) then raise exception 'حدد احتياج القسم من كل وردية أولا'; end if;
  create temp table if not exists rs_tmp(emp uuid, day date, shift uuid, mins int) on commit drop;
  delete from rs_tmp where true;
  for g in select x::date from generate_series(p_from, p_to, interval '1 day') x loop
    wk := g - extract(dow from g)::int;                                   -- the week from Sunday
    continue when exists(select 1 from public.holidays h where h.company_id = d.company_id and h.day = g);
    for nd in select n.shift_id, n.headcount, s.name, public.span_min(s.start_time, s.end_time) - s.break_min mins
                from public.roster_needs n join public.shifts s on s.id = n.shift_id where n.department_id = p_dept and n.dow = extract(dow from g)::int order by s.start_time loop
      picked := 0;
      for c in select e.id, e.full_name,
                      (select count(*) from rs_tmp t where t.emp = e.id) load,
                      exists(select 1 from rs_tmp t where t.emp = e.id and t.day = g - 1 and t.shift = nd.shift_id) same
                 from public.employees e
                where e.company_id = d.company_id and e.department_id = p_dept and e.hire_date <= g and (e.end_date is null or e.end_date >= g)
                  and e.id is distinct from public.my_employee(d.company_id)          -- nobody schedules himself (0267)
                  and not exists(select 1 from rs_tmp t where t.emp = e.id and t.day = g)
                  and not exists(select 1 from public.requests q where q.employee_id = e.id and q.kind = 'leave' and q.status in ('pending','approved') and g between q.from_date and q.to_date)
                  -- one rest day each week: at most six working days Sunday–Saturday, at most 48 hours
                  and (select count(*) from rs_tmp t where t.emp = e.id and t.day between wk and wk + 6) < 6
                  and coalesce((select sum(t.mins) from rs_tmp t where t.emp = e.id and t.day between wk and wk + 6), 0) + nd.mins <= 2880
                  -- the limit of consecutive working days
                  and (select count(*) from rs_tmp t where t.emp = e.id and t.day between g - greatest(1, least(coalesce(p_max_consec, 6), 6)) and g - 1) < greatest(1, least(coalesce(p_max_consec, 6), 6))
                order by load, same desc, e.emp_no loop
        exit when picked >= nd.headcount;
        insert into rs_tmp values (c.id, g, nd.shift_id, nd.mins);
        asg := asg || jsonb_build_array(jsonb_build_object('day', g, 'emp', c.id, 'name', c.full_name, 'shift', nd.shift_id, 'shift_name', nd.name));
        picked := picked + 1;
      end loop;
      if picked < nd.headcount then gaps := gaps || jsonb_build_array(jsonb_build_object('day', g, 'shift', nd.shift_id, 'shift_name', nd.name, 'missing', nd.headcount - picked)); end if;
    end loop;
  end loop;
  return jsonb_build_object('rows', asg, 'gaps', gaps);
end $$;

-- apply a reviewed suggestion: every employee of the department gets each day of the period, a shift or a day off
create or replace function public.roster_apply(p_dept uuid, p_from date, p_to date, p_rows jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare d public.departments; n int;
begin
  select * into d from public.departments where id = p_dept;
  if not found then raise exception 'القسم غير موجود' using errcode = '42501'; end if;
  perform public.require_role(d.company_id, array['owner','admin','hr']);
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 41 then raise exception 'الفترة حتى 6 أسابيع'; end if;
  if p_from < public.riyadh_today() then raise exception 'الجدول يبدأ من اليوم أو بعده'; end if;
  if exists(select 1 from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) x
             where not exists(select 1 from public.employees e where e.id = (x->>'emp')::uuid and e.company_id = d.company_id and e.department_id = p_dept)
                or not exists(select 1 from public.shifts s where s.id = (x->>'shift')::uuid and s.company_id = d.company_id)
                or (x->>'day')::date not between p_from and p_to) then raise exception 'بيانات الجدول لا تخص هذا القسم أو الفترة'; end if;
  if exists(select 1 from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) x where (x->>'emp')::uuid = public.my_employee(d.company_id)) then
    raise exception 'لا تعدّل جدول ورديتك بنفسك' using errcode = '42501'; end if;
  delete from public.shift_roster r using public.employees e where r.employee_id = e.id and e.department_id = p_dept and e.company_id = d.company_id and r.day between p_from and p_to
     and e.id is distinct from public.my_employee(d.company_id);
  insert into public.shift_roster(company_id, employee_id, day, shift_id, off)
  select d.company_id, e.id, g::date, (x->>'shift')::uuid, (x->>'shift') is null
    from public.employees e cross join generate_series(p_from, p_to, interval '1 day') g
    left join lateral (select y from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) y where (y->>'emp')::uuid = e.id and (y->>'day')::date = g::date limit 1) z(x) on true
   where e.company_id = d.company_id and e.department_id = p_dept and e.hire_date <= g::date and (e.end_date is null or e.end_date >= g::date)
     and e.id is distinct from public.my_employee(d.company_id);
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.roster_need_set(uuid, uuid, int[], int), public.roster_suggest(uuid, date, date, int), public.roster_apply(uuid, date, date, jsonb) from public, anon;
grant execute on function public.roster_need_set(uuid, uuid, int[], int), public.roster_suggest(uuid, date, date, int), public.roster_apply(uuid, date, date, jsonb) to authenticated;

-- ======================================================================================================================
-- 10. GOSI monthly invoice reconciliation: the invoice's rows (ID / iqama, contributory wage, contribution) against the payroll
-- ======================================================================================================================
create table if not exists public.gosi_recons (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  run_id uuid not null references public.payroll_runs(id) on delete cascade,
  summary jsonb not null, lines jsonb not null,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists gosi_recons_run on public.gosi_recons(run_id, created_at desc);
create index if not exists gosi_recons_co on public.gosi_recons(company_id);
alter table public.gosi_recons enable row level security;
revoke all on public.gosi_recons from anon;
grant select on public.gosi_recons to authenticated;
drop policy if exists gr_read on public.gosi_recons;
create policy gr_read on public.gosi_recons for select using (
  (company_id in (select public.role_cos(array['owner','admin','hr','finance'])) or company_id in (select public.perm_cos('hr_pay'))) and company_id in (select public.unscoped_cos()));

-- p_rows: [{"id": national id / iqama, "name": text, "wage": contributory wage, "amount": the month's contribution (both shares)}]
create or replace function public.gosi_recon(p_run uuid, p_rows jsonb, p_tol numeric default 1) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; lines jsonb; summ jsonb; v_id uuid;
begin
  select * into r from public.payroll_runs where id = p_run;
  if not found then raise exception 'المسير غير موجود' using errcode = '42501'; end if;
  if not coalesce(public.pay_read_ok(r.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if jsonb_typeof(coalesce(p_rows, '[]'::jsonb)) <> 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'الملف لا يحتوي صفوفا'; end if;
  if jsonb_array_length(p_rows) > 20000 then raise exception 'الملف كبير (حتى 20,000 صف)'; end if;
  with inv as (select regexp_replace(coalesce(x->>'id', ''), '\D', '', 'g') nid, max(x->>'name') nm, sum(coalesce(nullif(x->>'wage', '')::numeric, 0)) wage,
                      sum(coalesce(nullif(x->>'amount', '')::numeric, 0)) amt
                 from jsonb_array_elements(p_rows) x where regexp_replace(coalesce(x->>'id', ''), '\D', '', 'g') <> '' group by 1),
  pay as (select g.employee_id, e.national_id nid, e.full_name, e.emp_no, g.base, g.employee_share + g.employer_share amt, g.status
            from public.gosi_report(p_run) g join public.employees e on e.id = g.employee_id),
  j as (select coalesce(pay.nid, inv.nid) nid, pay.employee_id, coalesce(pay.full_name, inv.nm) nm, pay.emp_no, pay.base, pay.amt pamt, inv.wage, inv.amt iamt, pay.status pst,
               case when pay.employee_id is null then 'not_in_payroll'
                    when inv.nid is null then case when pay.amt = 0 then 'ok' else 'not_in_invoice' end
                    when abs(coalesce(pay.base, 0) - coalesce(inv.wage, 0)) > coalesce(p_tol, 1) and coalesce(inv.wage, 0) > 0 then 'wage_diff'
                    when abs(coalesce(pay.amt, 0) - coalesce(inv.amt, 0)) > coalesce(p_tol, 1) then 'amount_diff'
                    else 'ok' end st
          from pay full join inv on inv.nid = pay.nid)
  select coalesce(jsonb_agg(jsonb_build_object('nid', j.nid, 'emp', j.employee_id, 'name', j.nm, 'emp_no', j.emp_no, 'base', j.base, 'pay', j.pamt, 'wage', j.wage,
           'invoice', j.iamt, 'status', j.st, 'payroll_status', j.pst) order by j.st = 'ok', j.nm), '[]'::jsonb),
         jsonb_build_object('rows', count(*), 'ok', count(*) filter (where j.st = 'ok'), 'wage_diff', count(*) filter (where j.st = 'wage_diff'),
           'amount_diff', count(*) filter (where j.st = 'amount_diff'), 'not_in_invoice', count(*) filter (where j.st = 'not_in_invoice'),
           'not_in_payroll', count(*) filter (where j.st = 'not_in_payroll'), 'payroll_total', coalesce(sum(j.pamt), 0), 'invoice_total', coalesce(sum(j.iamt), 0))
    into lines, summ from j;
  insert into public.gosi_recons(company_id, run_id, summary, lines) values (r.company_id, p_run, summ, lines) returning gosi_recons.id into v_id;
  return jsonb_build_object('id', v_id, 'summary', summ, 'lines', lines);
end $$;
revoke all on function public.gosi_recon(uuid, jsonb, numeric) from public, anon;
grant execute on function public.gosi_recon(uuid, jsonb, numeric) to authenticated;

-- ======================================================================================================================
-- 11. Payroll budget against actual, per department and month (salaries, employer GOSI, other staff costs, headcount, planned hires)
-- ======================================================================================================================
create table if not exists public.pay_budgets (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  department_id uuid references public.departments(id) on delete cascade,
  month date not null check (month = date_trunc('month', month)::date),
  headcount int not null default 0 check (headcount >= 0),
  hires int not null default 0 check (hires >= 0),
  salaries numeric(14,2) not null default 0 check (salaries >= 0),
  gosi numeric(14,2) not null default 0 check (gosi >= 0),
  other numeric(14,2) not null default 0 check (other >= 0),
  note text check (note is null or length(note) <= 300),
  unique nulls not distinct (company_id, department_id, month)
);
alter table public.pay_budgets enable row level security;
revoke all on public.pay_budgets from anon;
grant select on public.pay_budgets to authenticated;
drop policy if exists pb_read on public.pay_budgets;
create policy pb_read on public.pay_budgets for select using (company_id in (select public.role_cos(array['owner','admin','hr','finance'])) or company_id in (select public.perm_cos('hr_pay')));

create or replace function public.pay_budget_set(p_company uuid, p_dept uuid, p_month date, p_months int, p_row jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare m date := date_trunc('month', p_month)::date; i int; n int := 0;
begin
  perform public.require_role(p_company, array['owner','admin','hr','finance']);
  if p_dept is not null and not exists(select 1 from public.departments where id = p_dept and company_id = p_company) then raise exception 'القسم غير موجود'; end if;
  if coalesce(p_months, 1) not between 1 and 12 then raise exception 'عدد الأشهر من 1 إلى 12'; end if;
  for i in 0 .. coalesce(p_months, 1) - 1 loop
    insert into public.pay_budgets(company_id, department_id, month, headcount, hires, salaries, gosi, other, note)
    values (p_company, p_dept, (m + make_interval(months => i))::date, coalesce((p_row->>'headcount')::int, 0), coalesce((p_row->>'hires')::int, 0),
            coalesce((p_row->>'salaries')::numeric, 0), coalesce((p_row->>'gosi')::numeric, 0), coalesce((p_row->>'other')::numeric, 0), nullif(btrim(p_row->>'note'), ''))
    on conflict (company_id, department_id, month) do update set headcount = excluded.headcount, hires = excluded.hires, salaries = excluded.salaries,
       gosi = excluded.gosi, other = excluded.other, note = excluded.note;
    n := n + 1;
  end loop;
  return n;
end $$;

-- actual = approved / paid regular payrolls + approved off-cycle runs + approved weekly wages of daily workers, by department
create or replace function public.pay_budget_report(p_company uuid, p_year int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc boolean := public.branch_scope(p_company) is null;
begin
  if not coalesce(public.pay_read_ok(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('dept', x.d, 'dept_name', coalesce(dp.name, case when x.d is null then 'كل المنشأة / بدون قسم' end), 'month', x.m,
      'b_head', x.bh, 'b_hires', x.bhi, 'b_sal', x.bs, 'b_gosi', x.bg, 'b_other', x.bo, 'a_head', x.ah, 'a_sal', x.asal, 'a_gosi', x.ag) order by dp.name nulls first, x.m)
    from (
      select coalesce(b.d, a.d) d, coalesce(b.m, a.m) m, coalesce(b.bh, 0) bh, coalesce(b.bhi, 0) bhi, coalesce(b.bs, 0) bs, coalesce(b.bg, 0) bg, coalesce(b.bo, 0) bo,
             coalesce(a.ah, 0) ah, coalesce(a.asal, 0) asal, coalesce(a.ag, 0) ag
        from (select department_id d, month m, headcount bh, hires bhi, salaries bs, gosi bg, other bo from public.pay_budgets
               where company_id = p_company and extract(year from month) = p_year) b
        full join (
          select q.d, q.m, count(distinct q.emp) filter (where q.k = 'r') ah, sum(q.sal) asal, sum(q.g) ag from (
            select e.department_id d, make_date(r.year, r.month, 1) m, l.employee_id emp, 'r' k,
                   l.gross + l.arrears + l.overtime + l.bonus - l.absence - l.att_absence - l.late_deduction - l.sick_deduction - l.damages sal, l.employer_gosi g
              from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id join public.employees e on e.id = l.employee_id
             where r.company_id = p_company and r.year = p_year and r.status <> 'draft' and (sc or public.emp_branch_ok(p_company, l.employee_id))
            union all
            select e.department_id, make_date(r.year, r.month, 1), l.employee_id, 'o', l.basic + l.housing + l.other, l.employer_gosi
              from public.pay_oc_lines l join public.pay_oc_runs r on r.id = l.run_id join public.employees e on e.id = l.employee_id
             where r.company_id = p_company and r.year = p_year and r.status <> 'draft' and (sc or public.emp_branch_ok(p_company, l.employee_id))
            union all
            select e.department_id, date_trunc('month', w.week_end)::date, l.employee_id, 'w', l.gross, 0
              from public.wage_week_lines l join public.wage_weeks w on w.id = l.week_id join public.employees e on e.id = l.employee_id
             where w.company_id = p_company and extract(year from w.week_end) = p_year and w.status <> 'draft' and (sc or public.emp_branch_ok(p_company, l.employee_id))) q
          group by q.d, q.m) a on a.d is not distinct from b.d and a.m = b.m) x
    left join public.departments dp on dp.id = x.d), '[]'::jsonb);
end $$;
revoke all on function public.pay_budget_set(uuid, uuid, date, int, jsonb), public.pay_budget_report(uuid, int) from public, anon;
grant execute on function public.pay_budget_set(uuid, uuid, date, int, jsonb), public.pay_budget_report(uuid, int) to authenticated;

-- ======================================================================================================================
-- 14. Travel-ticket provision: tickets earned and not used, plus the part of the current cycle, at the employee's ticket estimate
-- (employees.ticket_amount × persons). Like the leave provision (0162/0272): the entry brings 2520 to the computed liability
-- (Dr 5220 / Cr 2520, or back); a ticket issued later (0037, Dr 5220) lowers the next computed liability, so the true-up releases it.
-- ======================================================================================================================
create or replace function public.ticket_prov_rows(p_company uuid, p_as_of date) returns table(emp uuid, name text, branch uuid, every int, persons int, amount numeric,
  earned numeric, used int, owed numeric, liability numeric)
language sql stable security definer set search_path = public as $$
  select e.id, e.full_name, e.branch_id, e.ticket_every, e.ticket_persons, e.ticket_amount,
         round(m::numeric / e.ticket_every, 4),
         u,
         greatest(round(m::numeric / e.ticket_every, 4) - u, 0),
         round(greatest(m::numeric / e.ticket_every - u, 0) * e.ticket_persons * coalesce(e.ticket_amount, 0), 2)
    from public.employees e
    cross join lateral (select (extract(year from age(p_as_of, e.hire_date)) * 12 + extract(month from age(p_as_of, e.hire_date)))::int m,
                               (select count(*) from public.travel_tickets t where t.employee_id = e.id and t.status <> 'cancelled' and coalesce(t.issued_on, p_as_of) <= p_as_of)::int u) k
   where e.company_id = p_company and e.ticket_every is not null and e.hire_date <= p_as_of and (e.end_date is null or e.end_date >= p_as_of)
$$;
revoke all on function public.ticket_prov_rows(uuid, date) from public, anon, authenticated;

create or replace function public.ticket_prov_preview(p_company uuid, p_as_of date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc uuid[]; rows jsonb; tot numeric; booked numeric;
begin
  if not coalesce((public.has_role(p_company, array['owner','admin','finance']) or public.fin_can(p_company, 'je')), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  sc := public.jl_scope(p_company);
  select coalesce(jsonb_agg(jsonb_build_object('emp', x.emp, 'name', x.name, 'every', x.every, 'persons', x.persons, 'amount', x.amount, 'earned', x.earned, 'used', x.used,
           'owed', x.owed, 'liability', x.liability) order by x.name), '[]'), coalesce(sum(x.liability), 0)
    into rows, tot from public.ticket_prov_rows(p_company, p_as_of) x where sc is null or coalesce(x.branch = any(sc), false);
  select coalesce(sum(l.debit - l.credit), 0) into booked from public.jl_rows(p_company) l join public.journal_entries j on j.id = l.entry_id
   where l.account_code = '2520' and j.date <= p_as_of;
  return jsonb_build_object('rows', rows, 'total', tot, 'booked', -booked, 'adjust', tot + booked,
    'no_price', (select count(*) from public.ticket_prov_rows(p_company, p_as_of) x where x.amount is null and (sc is null or coalesce(x.branch = any(sc), false))));
end $$;

create or replace function public.ticket_prov_post(p_company uuid, p_as_of date) returns uuid
language plpgsql security definer set search_path = public as $$
declare sc uuid[]; ls jsonb;
begin
  if not coalesce((public.has_role(p_company, array['owner','admin','finance']) or public.fin_can(p_company, 'je')), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_as_of > public.riyadh_today() then raise exception 'لا يُقيّد المخصص بتاريخ مستقبلي'; end if;
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header)
  values (p_company, '5220', 'تذاكر سفر الموظفين', 'Employee travel tickets', 'exp', '5000', false),
         (p_company, '2520', 'مخصص تذاكر السفر', 'Provision for travel tickets', 'liab', '2000', false) on conflict do nothing;
  sc := public.jl_scope(p_company);
  select coalesce(jsonb_agg(v.y), '[]'::jsonb) into ls from (
    select q.b, sum(q.req) + sum(q.bal) adj from (
      select x.branch b, x.liability req, 0::numeric bal from public.ticket_prov_rows(p_company, p_as_of) x
      union all
      select l.branch_id, 0, l.debit - l.credit from public.jl_rows(p_company) l join public.journal_entries j on j.id = l.entry_id where l.account_code = '2520' and j.date <= p_as_of) q
     where sc is null or coalesce(q.b = any(sc), false)
     group by q.b) s
    cross join lateral (values (case when s.adj > 0 then jsonb_build_object('a','5220','d',s.adj,'br',s.b) else jsonb_build_object('a','2520','d',-s.adj,'br',s.b) end),
                               (case when s.adj > 0 then jsonb_build_object('a','2520','c',s.adj,'br',s.b) else jsonb_build_object('a','5220','c',-s.adj,'br',s.b) end)) v(y)
   where abs(s.adj) >= 0.01;
  if jsonb_array_length(ls) = 0 then raise exception 'المخصص مطابق ولا يحتاج قيدا' using errcode = '22023'; end if;
  return public.post_journal(p_company, p_as_of, 'مخصص تذاكر السفر حتى ' || p_as_of, 'leave_prov', null, ls);
end $$;
revoke all on function public.ticket_prov_preview(uuid, date), public.ticket_prov_post(uuid, date) from public, anon;
grant execute on function public.ticket_prov_preview(uuid, date), public.ticket_prov_post(uuid, date) to authenticated;

-- ======================================================================================================================
-- 15. End-of-service liability on a date (every employee in service, Art. 84 full award and the resignation basis of Art. 85) and an
-- approximate IAS 19 projected-unit-credit measure with the company's own assumptions (discount rate, salary growth, yearly
-- turnover, retirement age): an estimate to discuss with an actuary, not an actuarial valuation. Nothing is posted here (the monthly
-- provision entry is the finance batch's; a measured adjustment is posted by a manual entry).
-- ======================================================================================================================
-- pure: the PUC obligation and current service cost of one employee. Each future year t = 1..p_horizon he leaves with probability
-- turnover (resignation basis, Art. 85) and at the horizon (retirement, full award, Art. 84); the benefit at exit uses the projected
-- wage; the part attributed to past service is years / (years + t); discounted at p_disc.
create or replace function public.ias19_dbo(p_wage numeric, p_years numeric, p_disc numeric, p_growth numeric, p_turnover numeric, p_horizon int)
returns table(dbo numeric, service_cost numeric)
language plpgsql immutable set search_path = public as $$
declare t int; surv numeric := 1; q numeric := greatest(0, least(coalesce(p_turnover, 0), 1)); w numeric; y numeric; b numeric; pr numeric; o numeric := 0; sc numeric := 0;
begin
  if coalesce(p_wage, 0) <= 0 or coalesce(p_years, 0) <= 0 then return query select 0::numeric, 0::numeric; return; end if;
  for t in 1 .. greatest(coalesce(p_horizon, 0), 1) loop
    w := p_wage * power(1 + coalesce(p_growth, 0), t);
    y := p_years + t;
    if t < greatest(coalesce(p_horizon, 0), 1) then
      pr := surv * q; surv := surv * (1 - q);
      b := (case when y <= 5 then w / 2 * y else w / 2 * 5 + w * (y - 5) end) * public.eos_fraction('resign', y);
    else
      pr := surv;                                                         -- still in service at the horizon: full award
      b := case when y <= 5 then w / 2 * y else w / 2 * 5 + w * (y - 5) end;
    end if;
    o := o + pr * b * (p_years / y) / power(1 + coalesce(p_disc, 0), t);
    sc := sc + pr * b * (1 / y) / power(1 + coalesce(p_disc, 0), t);
  end loop;
  return query select round(o, 2), round(sc, 2);
end $$;
revoke all on function public.ias19_dbo(numeric, numeric, numeric, numeric, numeric, int) from public, anon;
grant execute on function public.ias19_dbo(numeric, numeric, numeric, numeric, numeric, int) to authenticated;

create or replace function public.eos_liability(p_company uuid, p_as_of date, p_assume jsonb default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc uuid[]; rows jsonb; booked numeric; cal text; ret int; dh int; disc numeric; gr numeric; tu numeric; ias boolean;
begin
  if not coalesce((public.has_role(p_company, array['owner','admin','hr','finance']) or public.fin_can(p_company, 'reports')), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  sc := public.branch_scope(p_company);
  select coalesce(contract_calendar, 'g') into cal from public.companies where id = p_company;
  ias := p_assume is not null and p_assume ? 'disc';
  if ias then
    disc := (p_assume->>'disc')::numeric / 100; gr := coalesce((p_assume->>'growth')::numeric, 0) / 100; tu := coalesce((p_assume->>'turnover')::numeric, 0) / 100;
    ret := (p_assume->>'ret_age')::int; dh := coalesce((p_assume->>'horizon')::int, 10);
    if disc is null or disc < 0 or disc > 0.3 or gr < 0 or gr > 0.3 or tu < 0 or tu > 1 or coalesce(ret, 60) not between 40 and 80 or dh not between 1 and 50 then
      raise exception 'افتراضات غير صحيحة'; end if;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('emp', x.id, 'name', x.full_name, 'emp_no', x.emp_no, 'dept', x.dept, 'hire', x.hire_date, 'wage', x.w, 'years', round(x.y, 4),
           'full', round(x.fa, 2), 'resign', round(x.fa * public.eos_fraction('resign', x.y), 2),
           'ias', case when ias then (select to_jsonb(i) from public.ias19_dbo(x.w, x.y, disc, gr, tu,
                        case when x.birth_date is not null and ret is not null then greatest(1, ret - extract(year from age(p_as_of, x.birth_date))::int) else dh end) i) end)
         order by x.emp_no), '[]'::jsonb)
    into rows
    from (select e.id, e.full_name, e.emp_no, e.hire_date, e.birth_date, d.name dept, public.gross_wage(e) w,
                 public.service_years(e.hire_date, p_as_of - public.unpaid_leave_excluded(e.id, p_as_of), cal) y,
                 case when public.service_years(e.hire_date, p_as_of - public.unpaid_leave_excluded(e.id, p_as_of), cal) <= 5
                      then public.gross_wage(e) / 2 * public.service_years(e.hire_date, p_as_of - public.unpaid_leave_excluded(e.id, p_as_of), cal)
                      else public.gross_wage(e) / 2 * 5 + public.gross_wage(e) * (public.service_years(e.hire_date, p_as_of - public.unpaid_leave_excluded(e.id, p_as_of), cal) - 5) end fa
            from public.employees e left join public.departments d on d.id = e.department_id
           where e.company_id = p_company and e.hire_date <= p_as_of and (e.end_date is null or e.end_date > p_as_of) and coalesce(e.pay_basis, 'monthly') = 'monthly'
             and (sc is null or coalesce(e.branch_id = any(sc), false))) x;
  select coalesce(sum(l.credit - l.debit), 0) into booked from public.jl_rows(p_company) l join public.journal_entries j on j.id = l.entry_id
   where l.account_code = '2500' and j.date <= p_as_of;
  return jsonb_build_object('rows', rows, 'booked', booked, 'as_of', p_as_of,
    'full', (select coalesce(sum((r->>'full')::numeric), 0) from jsonb_array_elements(rows) r),
    'resign', (select coalesce(sum((r->>'resign')::numeric), 0) from jsonb_array_elements(rows) r),
    'dbo', case when ias then (select coalesce(sum((r->'ias'->>'dbo')::numeric), 0) from jsonb_array_elements(rows) r) end,
    'service_cost', case when ias then (select coalesce(sum((r->'ias'->>'service_cost')::numeric), 0) from jsonb_array_elements(rows) r) end,
    'interest', case when ias then round((select coalesce(sum((r->'ias'->>'dbo')::numeric), 0) from jsonb_array_elements(rows) r) * disc, 2) end);
end $$;
revoke all on function public.eos_liability(uuid, date, jsonb) from public, anon;
grant execute on function public.eos_liability(uuid, date, jsonb) to authenticated;

-- ======================================================================================================================
-- 16. Payroll of staff outside the Kingdom (a group's branches in other countries): recorded by hand in the country's currency with
-- the rate to the riyal, posted as staff cost (Dr 5200 / Cr the account it was paid from or 2300), so the consolidated cost and the
-- budget include it. Waad does not calculate other countries' payroll rules.
-- ======================================================================================================================
create table if not exists public.foreign_payroll (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  month date not null check (month = date_trunc('month', month)::date),
  country text not null check (length(btrim(country)) between 2 and 60),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  fx_rate numeric(14,6) not null check (fx_rate > 0),
  person text not null check (length(btrim(person)) between 2 and 120),
  department_id uuid references public.departments(id) on delete set null,
  gross numeric(14,2) not null check (gross >= 0),
  employer_cost numeric(14,2) not null default 0 check (employer_cost >= 0),
  net numeric(14,2) not null default 0 check (net >= 0),
  note text check (note is null or length(note) <= 300),
  entry_id uuid,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists foreign_payroll_co on public.foreign_payroll(company_id, month);
alter table public.foreign_payroll enable row level security;
revoke all on public.foreign_payroll from anon;
grant select on public.foreign_payroll to authenticated;
drop policy if exists fp_read on public.foreign_payroll;
create policy fp_read on public.foreign_payroll for select using (company_id in (select public.role_cos(array['owner','admin','hr','finance'])) or company_id in (select public.perm_cos('hr_pay')));

create or replace function public.foreign_pay_save(p_company uuid, p_id uuid, p_row jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid := p_id;
begin
  perform public.require_role(p_company, array['owner','admin','hr','finance']);
  if p_id is not null and exists(select 1 from public.foreign_payroll where id = p_id and entry_id is not null) then raise exception 'رُحّل القيد ولا يمكن التعديل'; end if;
  if nullif(p_row->>'dept', '') is not null and not exists(select 1 from public.departments where id = (p_row->>'dept')::uuid and company_id = p_company) then raise exception 'القسم غير موجود'; end if;
  if upper(coalesce(p_row->>'currency', '')) = 'SAR' then raise exception 'هذه الشاشة لمن يعملون خارج المملكة بعملة بلدهم'; end if;
  if p_id is null then
    insert into public.foreign_payroll(company_id, month, country, currency, fx_rate, person, department_id, gross, employer_cost, net, note)
    values (p_company, date_trunc('month', (p_row->>'month')::date)::date, btrim(p_row->>'country'), upper(btrim(p_row->>'currency')), (p_row->>'fx')::numeric,
            btrim(p_row->>'person'), nullif(p_row->>'dept', '')::uuid, (p_row->>'gross')::numeric, coalesce((p_row->>'employer')::numeric, 0), coalesce((p_row->>'net')::numeric, 0),
            nullif(btrim(p_row->>'note'), '')) returning foreign_payroll.id into v_id;
  else
    update public.foreign_payroll set month = date_trunc('month', (p_row->>'month')::date)::date, country = btrim(p_row->>'country'), currency = upper(btrim(p_row->>'currency')),
           fx_rate = (p_row->>'fx')::numeric, person = btrim(p_row->>'person'), department_id = nullif(p_row->>'dept', '')::uuid, gross = (p_row->>'gross')::numeric,
           employer_cost = coalesce((p_row->>'employer')::numeric, 0), net = coalesce((p_row->>'net')::numeric, 0), note = nullif(btrim(p_row->>'note'), '')
     where id = p_id and company_id = p_company;
    if not found then raise exception 'السجل غير موجود'; end if;
  end if;
  return v_id;
end $$;
create or replace function public.foreign_pay_delete(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare f public.foreign_payroll;
begin
  select * into f from public.foreign_payroll where id = p_id;
  if not found then raise exception 'السجل غير موجود' using errcode = '42501'; end if;
  perform public.require_role(f.company_id, array['owner','admin','hr','finance']);
  if f.entry_id is not null then raise exception 'رُحّل القيد؛ اعكسه من القيود أولا'; end if;
  delete from public.foreign_payroll where id = p_id;
end $$;
-- post one month: staff cost in riyals (gross + employer cost) against the account it was paid from or salaries payable
create or replace function public.foreign_pay_post(p_company uuid, p_month date, p_account text) returns uuid
language plpgsql security definer set search_path = public as $$
declare m date := date_trunc('month', p_month)::date; tot numeric; je uuid;
begin
  perform public.require_role(p_company, array['owner','finance']);
  if p_account not in ('1110','1120','2300') then raise exception 'اختر الصندوق أو البنك أو الرواتب المستحقة'; end if;
  select coalesce(sum(round((gross + employer_cost) * fx_rate, 2)), 0) into tot from public.foreign_payroll where company_id = p_company and month = m and entry_id is null;
  if tot <= 0 then raise exception 'لا توجد سجلات غير مرحلة لهذا الشهر'; end if;
  perform public.need_all_branches(p_company);
  je := public.post_journal(p_company, (m + interval '1 month - 1 day')::date, 'رواتب موظفين خارج المملكة ' || to_char(m, 'MM/YYYY'), 'payroll', null,
          jsonb_build_array(jsonb_build_object('a','5200','d',tot), jsonb_build_object('a',p_account,'c',tot)));
  update public.foreign_payroll set entry_id = je where company_id = p_company and month = m and entry_id is null;
  return je;
end $$;
revoke all on function public.foreign_pay_save(uuid, uuid, jsonb), public.foreign_pay_delete(uuid), public.foreign_pay_post(uuid, date, text) from public, anon;
grant execute on function public.foreign_pay_save(uuid, uuid, jsonb), public.foreign_pay_delete(uuid), public.foreign_pay_post(uuid, date, text) to authenticated;

notify pgrst, 'reload schema';

-- the read-only guard of 0294 on every new company table (a company past its grace period can read, never write)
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
notify pgrst, 'reload schema';
