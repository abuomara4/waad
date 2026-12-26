-- 0375: second round of the 500-person trial company, HR (findings E1 and E3 to E25, 2026-12-26). E2 is 0373.
-- Functions are patched on their present bodies (what another migration changed in them stays); a patch that does not find its text stops the
-- migration. No patch is anchored on a comment: the live database has the first 56 migrations without theirs. Official texts: Labor Law (site/kb/labor_law.json) and «اللائحة التنفيذية لنظام العمل وملحقاتها» (hrsd.gov.sa, April 2025):
--   Art. 88: wages and dues within a week (two when he resigned); the employer deducts what is owed to him because of the work.
--   Art. 107(1): an extra hour = the hour's wage + 50% of the basic wage; Reg. 22 bis(4): unused compensatory leave is paid to who leaves;
--   model work regulation Art. 16: overtime is paid at the end of the month it was asked for in.
--   Reg. Art. 27(1)(4): overtime rules apply to part-time workers too. No text says how the hour's wage is worked out from a monthly wage (see hour_basis).
--   Social Insurance, Implementing Regulation Art. 20(1) (uqn.gov.sa, 5 Jul 2024): by days in the month of joining and of leaving only.
create or replace function pg_temp.p75(p_fn text, p_old text, p_new text, p_n int default 1) returns void language plpgsql as $$
declare d text; o oid;
begin
  select oid into strict o from pg_proc where pronamespace = 'public'::regnamespace and proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_new in d) > 0 then return; end if;                              -- applied before
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> p_n then raise exception '0375: % does not hold (% times): %', p_fn, p_n, left(p_old, 140); end if;
  execute replace(d, p_old, p_new);
end $$;
-- a whole stretch, from its first words to its last: only when it is the one this was written against, comments and spaces aside
create or replace function pg_temp.p75r(p_fn text, p_from text, p_to text, p_md5 text, p_new text) returns void language plpgsql as $$
declare d text; o oid; i int; j int;
begin
  select oid into strict o from pg_proc where pronamespace = 'public'::regnamespace and proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_new in d) > 0 then return; end if;
  i := position(p_from in d); j := case when i > 0 then position(p_to in substr(d, i)) end;
  if i = 0 or coalesce(j, 0) = 0 or md5(regexp_replace(regexp_replace(substr(d, i, j + length(p_to) - 1), '--[^\n]*', '', 'g'), '\s+', '', 'g')) <> p_md5 then raise exception '0375: % has changed at: %', p_fn, left(p_from, 140); end if;
  execute left(d, i - 1) || p_new || substr(d, i + j + length(p_to) - 1);
end $$;

/* ================= 1. the hour's wage (E3): the company's setting, today's rule by default ================= */
-- day8: a day's wage ÷ 8 for everybody (as before). shift: ÷ the working hours of his own shift, at most 8
alter table public.companies add column if not exists hour_basis text not null default 'day8';
do $$ begin
  if not exists(select 1 from pg_constraint where conname = 'companies_hour_basis_check') then alter table public.companies add constraint companies_hour_basis_check check (hour_basis in ('day8', 'shift')); end if;
end $$;
create or replace function public.emp_day_hours(p_emp uuid) returns numeric language plpgsql stable security definer set search_path = public as $$
declare s public.shifts; m numeric;
begin
  if (select c.hour_basis from public.companies c join public.employees e on e.company_id = c.id where e.id = p_emp) is distinct from 'shift' then return 8; end if;
  s := public.employee_shift(p_emp);
  if s.id is null then return 8; end if;
  if s.flex and s.req_min > 0 then m := s.req_min;
  else m := extract(epoch from s.end_time - s.start_time) / 60; if m <= 0 then m := m + 1440; end if;
    if m > 300 then m := m - coalesce(s.break_min, 0); end if; end if;          -- as att_recalc: the break is not work (Art. 101)
  return case when m >= 60 then least(8, round(m / 60, 4)) else 8 end;
end $$;
create or replace function public.hour_basis_set(p_company uuid, p_mode text) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner','admin']);
  if p_mode is null or p_mode not in ('day8', 'shift') then raise exception 'اختيار غير صحيح'; end if;
  update public.companies set hour_basis = p_mode where id = p_company;
end $$;
-- approved overtime, each day at the wage of that day (Art. 107), not rounded to hundredths of an hour first (E14, E23)
create or replace function public.ot_by_day(p_emp uuid, p_from date, p_to date, p_hours numeric) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sum(a.ot_min * (coalesce(h.basic + h.housing + h.transport, e.basic + e.housing + e.transport) + public.emp_allow(e.id, a.day) + 0.5 * coalesce(h.basic, e.basic)) / 30 / p_hours / 60), 0)
    from public.attendance a join public.employees e on e.id = a.employee_id
    left join lateral (select x.basic, x.housing, x.transport from public.salary_history x where x.employee_id = e.id and x.wage_change and x.effective_on <= a.day
                        order by x.effective_on desc, x.created_at desc, x.id desc limit 1) h on true
   where a.employee_id = p_emp and a.day between p_from and p_to and a.ot_min > 0 $$;
revoke all on function public.emp_day_hours(uuid), public.ot_by_day(uuid, date, date, numeric) from public, anon, authenticated;
revoke all on function public.hour_basis_set(uuid, text) from public, anon; grant execute on function public.hour_basis_set(uuid, text) to authenticated;

-- how the line was worked out, kept with it: from which day the overtime, the hours of a day, and the base of social insurance
alter table public.payroll_lines add column if not exists ot_from date, add column if not exists day_hours numeric, add column if not exists gosi_base numeric;
select pg_temp.p75('payroll_line_recalc', $a$prev numeric := 0; ab_amt numeric;$a$, $n$v_h numeric := public.emp_day_hours(p_emp); prev numeric := 0; ab_amt numeric;$n$);
select pg_temp.p75('payroll_line_recalc', $a$round(g / 30 / 8 / 60 * am.late_min, 2)$a$, $n$round(g / 30 / v_h / 60 * am.late_min, 2)$n$);
select pg_temp.p75('payroll_line_recalc', $a$overtime = round((g / 30 / 8 + 0.5 * wm.rate_basic / 30 / 8) * (l.overtime_hours + round(am.ot_min / 60.0, 2)), 2)$a$, $n$ot_from = vas, day_hours = v_h, gosi_base = public.gosi_base(wm.rate_basic, public.gosi_housing_for(e, wm.rate_basic, wm.rate_housing)),
    overtime = round(public.ot_by_day(p_emp, vas, vae, v_h) + (g / 30 / v_h + 0.5 * wm.rate_basic / 30 / v_h) * l.overtime_hours, 2)$n$);
select pg_temp.p75('retro_line_delta', $a$  ot := round((wm.rate_gross / 30 / 8 + 0.5 * wm.rate_basic / 30 / 8) * (l.overtime_hours + l.att_ot_hours), 2);$a$, $n$  ot := case when l.ot_from is null then round((wm.rate_gross / 30 / 8 + 0.5 * wm.rate_basic / 30 / 8) * (l.overtime_hours + l.att_ot_hours), 2)   -- Art. 107
             else round(public.ot_by_day(p_emp, l.ot_from, l.att_through, l.day_hours) + (wm.rate_gross / 30 / l.day_hours + 0.5 * wm.rate_basic / 30 / l.day_hours) * l.overtime_hours, 2) end;   -- 0375$n$);
select pg_temp.p75('comp_balance', $a$sum(days) * 8$a$, $n$sum(days) * public.emp_day_hours(p_emp)$n$, 2);
select pg_temp.p75('hr_dashboard', $a$sum(q.days) * 8$a$, $n$sum(q.days) * public.emp_day_hours(e.id)$n$);
select pg_temp.p75('submit_request', $a$if d * 8 > coalesce(bal, 0) then raise exception 'رصيد الإجازة التعويضية % ساعة (% يوم)', coalesce(bal, 0), floor(coalesce(bal, 0) / 8); end if;$a$, $n$if d * public.emp_day_hours(me) > coalesce(bal, 0) then raise exception 'رصيد الإجازة التعويضية % ساعة (% يوم)', coalesce(bal, 0), floor(coalesce(bal, 0) / public.emp_day_hours(me)); end if;$n$);
select pg_temp.p75('emp_hour_cost', $a$/ 240.0$a$, $n$/ (30.0 * public.emp_day_hours(e.id))$n$);
select pg_temp.p75('project_summary', $a$(e.basic + e.housing + e.transport) / 240.0$a$, $n$(e.basic + e.housing + e.transport) / (30.0 * public.emp_day_hours(e.id))$n$);
select pg_temp.p75('report_cost', $a$(e.basic + e.housing + e.transport) / 240.0$a$, $n$(e.basic + e.housing + e.transport) / (30.0 * public.emp_day_hours(e.id))$n$);
select pg_temp.p75('wage_line_calc', $a$rate / 8 * 1.5$a$, $n$rate / public.emp_day_hours(p_emp) * 1.5$n$, 3);
select pg_temp.p75('wage_week_set_line', $a$l.rate / 8 * 1.5$a$, $n$l.rate / public.emp_day_hours(p_emp) * 1.5$n$);

/* ================= 2. what a settlement takes back (E4): the loan closes with it ================= */
create table if not exists public.settlement_takes (
  settlement_id uuid not null references public.final_settlements(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  kind text not null check (kind in ('advance', 'leave', 'housing', 'carry')),      -- a loan, leave paid before it, housing paid before it, a shortfall of an earlier payroll
  ref_id uuid not null,                                                              -- the request or the payment; the employee for «carry»
  amount numeric not null check (amount > 0),
  primary key (settlement_id, kind, ref_id));
create index if not exists settlement_takes_ref on public.settlement_takes(ref_id, kind);
create index if not exists settlement_takes_co on public.settlement_takes(company_id);
create index if not exists settlement_takes_emp on public.settlement_takes(employee_id);
create index if not exists pay_retro_items_run on public.pay_retro_items(settled_run) where settled_run is not null;
alter table public.settlement_takes enable row level security;
revoke all on public.settlement_takes from public, anon, authenticated;
drop trigger if exists a0_ro_guard on public.settlement_takes;
create trigger a0_ro_guard before insert or update or delete on public.settlement_takes for each row execute function public.ro_guard();
-- closed = the entry that credits account 1500 is written (or it was marked paid): the loan list and the account move together
create or replace function public.settled_back(p_kind text, p_ref uuid) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sum(t.amount), 0) from public.settlement_takes t join public.final_settlements f on f.id = t.settlement_id
   where t.ref_id = p_ref and t.kind = p_kind and (f.status = 'paid' or f.entry_id is not null
      or exists(select 1 from public.pay_oc_lines l join public.pay_oc_runs r on r.id = l.run_id where l.employee_id = f.employee_id and r.kind = 'settlement' and r.status <> 'draft')) $$;
revoke all on function public.settled_back(text, uuid) from public, anon, authenticated;
select pg_temp.p75('advance_remaining', $a$where request_id = p_req),0) from$a$, $n$where request_id = p_req),0) - public.settled_back('advance', p_req) from$n$);
select pg_temp.p75('leave_advance_taken', $a$select coalesce(sum(t.amount), 0) from$a$, $n$select public.settled_back('leave', p_adv) + coalesce(sum(t.amount), 0) from$n$);
select pg_temp.p75('housing_adv_taken', $a$select coalesce(sum(t.amount), 0) from$a$, $n$select public.settled_back('housing', p_adv) + coalesce(sum(t.amount), 0) from$n$);
select pg_temp.p75('payroll_carry_due', $a$where w.employee_id = p_emp), 0))$a$, $n$where w.employee_id = p_emp), 0) - public.settled_back('carry', p_emp))$n$);
-- what a settlement gave back of each loan, for the loan list
create or replace function public.loans_settled(p_company uuid) returns table(request_id uuid, amount numeric) language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr','finance']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if (select public.fp_nopay(p_company)) then return; end if;
  return query select t.ref_id, public.settled_back('advance', t.ref_id) from public.settlement_takes t where t.company_id = p_company and t.kind = 'advance'
     and (p_company in (select public.unscoped_cos()) or (p_company, t.employee_id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_)) group by t.ref_id;
end $$;
revoke all on function public.loans_settled(uuid) from public, anon; grant execute on function public.loans_settled(uuid) to authenticated;
-- everything he owes because of the work (Art. 88), as far as his dues reach; the rest stays open and is said
create or replace function public.settle_debts(p_emp uuid, p_end date, p_room numeric) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare x record; room numeric := greatest(0, round(p_room, 2)); t numeric; tk jsonb := '[]'; s jsonb := '{}'; lft numeric := 0; ms date := date_trunc('month', p_end)::date;
begin
  for x in
    select 1 o, 'leave' k, a.id, a.amount - public.leave_advance_taken(a.id) due, a.created_at from public.leave_advances a where a.employee_id = p_emp and a.status = 'paid'
    union all select 2, 'housing', a.id, a.amount - public.housing_adv_taken(a.id), a.created_at from public.housing_advances a where a.employee_id = p_emp and a.status = 'paid'
    union all select 3, 'carry', p_emp, public.payroll_carry_due(p_emp, (ms + interval '1 month')::date), null
    -- an instalment in the draft of the last month leaves with his line: it is still owed
    union all select 4, 'advance', q.id, public.advance_remaining(q.id) + coalesce((select sum(d.amount) from public.advance_deductions d join public.payroll_runs r on r.id = d.run_id
                where d.request_id = q.id and r.status = 'draft' and make_date(r.year, r.month, 1) >= ms), 0), q.created_at from public.requests q where q.employee_id = p_emp and q.kind = 'advance' and q.status = 'approved'
    order by 1, 5, 3
  loop
    continue when coalesce(x.due, 0) <= 0;
    t := least(x.due, room); lft := lft + x.due - t; room := room - t;
    if t > 0 then tk := tk || jsonb_build_object('k', x.k, 'id', x.id, 'amt', t); s := s || jsonb_build_object(x.k, coalesce((s->>x.k)::numeric, 0) + t); end if;
  end loop;
  return jsonb_build_object('takes', tk, 'sum', s, 'total', (select coalesce(sum((z->>'amt')::numeric), 0) from jsonb_array_elements(tk) z), 'left', lft);
end $$;
revoke all on function public.settle_debts(uuid, date, numeric) from public, anon, authenticated;

/* ================= 3. the settlement pays all that is owed for the last month, once, and says what it left out (E1) ================= */
alter table public.commissions add column if not exists settled_fs uuid references public.final_settlements(id) on delete set null;
create index if not exists commissions_fs on public.commissions(settled_fs) where settled_fs is not null;
alter table public.final_settlements add column if not exists typed jsonb;      -- hours and bonus HR had typed in his line of the draft payroll
alter table public.pay_retro_items add column if not exists acc text check (acc in ('2450'));   -- where the refund comes from: a fine lies in 2450, not in wages
-- the payroll's own engine for the days of a month (wage_month), now also up to a given last day, before that day is in his file
do $$ declare d text; k text := '(e.end_date is null or e.end_date >= s.d)';
begin
  if to_regprocedure('public.wage_month(uuid, date, date)') is null then return; end if;   -- applied before
  d := pg_get_functiondef('public.wage_month(uuid, date, date)'::regprocedure);
  if position('p_me date)' in d) = 0 or (length(d) - length(replace(d, k, ''))) / length(k) <> 1 then raise exception '0375: wage_month has changed'; end if;
  drop function public.wage_month(uuid, date, date);
  execute replace(regexp_replace(d, 'p_me date\)', 'p_me date, p_last date default null)'), k, '(coalesce(p_last, e.end_date) is null or coalesce(p_last, e.end_date) >= s.d)');
end $$;
revoke all on function public.wage_month(uuid, date, date, date) from public, anon, authenticated;
-- the days of the month before, of whoever joined in it and is in no payroll of it: the rule of the payroll line («مستحقات الشهر السابق»), in one place for the
-- line and the settlement. p_leaver: the settlement is the last chance, so it also pays whoever joined after the cutoff day of a month not closed yet: that
-- month's payroll never takes him (payroll_prepare), and once the settlement is approved it can not (fs_covers)
create or replace function public.prev_days_due(p_emp uuid, p_ms date, p_leaver boolean) returns table(days int, amount numeric, gosi numeric, gosi_er numeric) language plpgsql stable security definer set search_path = public as $$
declare e public.employees; pms date := (p_ms - interval '1 month')::date; pme date := p_ms - 1; w record; nw boolean; pe date;
begin
  select * into e from public.employees where id = p_emp;
  if e.id is null or e.hire_date not between pms and pme
     or exists(select 1 from public.payroll_lines x join public.payroll_runs r on r.id = x.run_id where x.employee_id = p_emp and r.year = extract(year from pms)::int and r.month = extract(month from pms)::int) then return; end if;
  if not exists(select 1 from public.payroll_runs r where r.company_id = e.company_id and r.year = extract(year from pms)::int and r.month = extract(month from pms)::int and r.status <> 'draft') then
    if not p_leaver then return; end if;
    select z.pe into pe from public.payroll_period(e.company_id, extract(year from pms)::int, extract(month from pms)::int) z;
    if e.hire_date <= pe then return; end if;
  end if;
  if p_leaver and exists(select 1 from public.payroll_lines x join public.payroll_runs r on r.id = x.run_id where x.employee_id = p_emp and r.status <> 'draft' and make_date(r.year, r.month, 1) = p_ms and x.arrears_days > 0) then return; end if;
  select * into w from public.wage_month(p_emp, pms, pme); nw := public.gosi_is_new(e.gosi_new, e.hire_date);
  return query select w.days, w.basic + w.housing + w.transport + w.allowances, round(public.gosi_emp_for(e, w.rate_basic, w.rate_housing, nw, pme) * w.days / 30.0, 2), round(public.gosi_er_for(e, w.rate_basic, w.rate_housing, nw, pme) * w.days / 30.0, 2);
end $$;
revoke all on function public.prev_days_due(uuid, date, boolean) from public, anon, authenticated;
select pg_temp.p75r('payroll_line_recalc', $a$  select * into pr from public.payroll_runs where company_id = r.company_id and year = extract(year from pms)::int$a$, $b$arr_days := wp.days;$b$, 'e3b463b30586ef1011e5a5983cdaa6d8',
$n$  if e.hire_date between pms and pme then
    select * into wp from public.prev_days_due(p_emp, ms, false); arr := coalesce(wp.amount, 0); arr_days := coalesce(wp.days, 0);$n$);
select pg_temp.p75('payroll_line_recalc', $a$ge := ge + round(public.gosi_emp_for(e, wp.rate_basic, wp.rate_housing, gnew, pme) * arr_days / 30.0, 2);$a$, $n$ge := ge + wp.gosi;$n$);
select pg_temp.p75('payroll_line_recalc', $a$gr := gr + round(public.gosi_er_for(e, wp.rate_basic, wp.rate_housing, gnew, pme) * arr_days / 30.0, 2);$a$, $n$gr := gr + wp.gosi_er;$n$);
select pg_temp.p75('fs_covers', $a$f.wage_in and f.status in ('approved','paid') and date_trunc('month', f.end_date)::date = p_ms$a$, $n$f.status in ('approved','paid') and ((f.wage_in and date_trunc('month', f.end_date)::date = p_ms) or date_trunc('month', (f.data->'last'->>'prev_from')::date)::date = p_ms)$n$);
-- a day paid by an approved settlement. p_punch: closed for punches too. He works on until his last day, so what is still to come stays open until then
create or replace function public.fs_day_settled(p_emp uuid, p_day date, p_punch boolean) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.final_settlements f where f.employee_id = p_emp and f.status in ('approved', 'paid') and p_day >= (f.data->'last'->>'from')::date
    and (not p_punch or public.riyadh_today() > f.end_date or p_day < coalesce((f.approved_at at time zone 'Asia/Riyadh')::date, 'infinity'::date))) $$;
create or replace function public.fs_ot_check(p_emp uuid, p_day date) returns void language plpgsql stable security definer set search_path = public as $$
begin
  if public.fs_day_settled(p_emp, p_day, false) then raise exception 'يوم % دخل في مخالصة الموظف المعتمدة: أعد فتحها بسبب، ثم عدّل الحضور وأعد حسابها', p_day using errcode = '22023'; end if;
end $$;
revoke all on function public.fs_day_settled(uuid, date, boolean), public.fs_ot_check(uuid, date) from public, anon, authenticated;
-- hours, a bonus or a deduction typed by hand in his line of a payroll after the month he left in. That line goes (payroll_prepare, or the approval of the settlement), so
-- what was typed is kept here and named until HR decides: into the settlement or dropped, or, for somebody who stays after all, into his line of the payroll or dropped.
-- The same for what a settlement opened again held when it is cancelled or his last day changes. Nothing is added by itself, nothing goes without a word
alter table public.final_settlements add column if not exists later jsonb;      -- the figures decided on, and the decision (act: add | drop)
create table if not exists public.payroll_typed_left (
  employee_id uuid not null references public.employees(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  month date not null, bonus numeric not null default 0, ot numeric not null default 0, fines numeric not null default 0, dmg numeric not null default 0,
  primary key (employee_id, month));
create index if not exists payroll_typed_left_co on public.payroll_typed_left(company_id);
alter table public.payroll_typed_left enable row level security;
revoke all on public.payroll_typed_left from public, anon, authenticated;
drop trigger if exists a0_ro_guard on public.payroll_typed_left;
create trigger a0_ro_guard before insert or update or delete on public.payroll_typed_left for each row execute function public.ro_guard();
create or replace function public.typed_keep(p_emp uuid, p_month date, p_bonus numeric, p_ot numeric, p_fines numeric, p_dmg numeric) returns void language sql security definer set search_path = public as $$
  insert into public.payroll_typed_left as k (employee_id, company_id, month, bonus, ot, fines, dmg)
    select e.id, e.company_id, p_month, coalesce(p_bonus, 0), coalesce(p_ot, 0), coalesce(p_fines, 0), coalesce(p_dmg, 0) from public.employees e where e.id = p_emp and coalesce(p_bonus, 0) + coalesce(p_ot, 0) + coalesce(p_fines, 0) + coalesce(p_dmg, 0) > 0
    on conflict (employee_id, month) do update set bonus = k.bonus + excluded.bonus, ot = k.ot + excluded.ot, fines = k.fines + excluded.fines, dmg = k.dmg + excluded.dmg $$;
create or replace function public.settle_later(p_emp uuid, p_end date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare x jsonb; f jsonb;
begin
  select jsonb_build_object('bonus', sum(z.b), 'ot', sum(z.o), 'ded', sum(z.f + z.d), 'dmg', sum(z.d)) into x from (
    select greatest(0, l.bonus - coalesce((select sum(k.amount) from public.commissions k where k.employee_id = p_emp and k.payroll_run_id = r.id), 0)) b, l.overtime_hours o, l.deductions f, l.damages d
      from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id where l.employee_id = p_emp and r.status = 'draft' and make_date(r.year, r.month, 1) > p_end
    union all select k.bonus, k.ot, k.fines, k.dmg from public.payroll_typed_left k where k.employee_id = p_emp) z;
  if coalesce((x->>'bonus')::numeric + (x->>'ot')::numeric + (x->>'ded')::numeric, 0) = 0 then return null; end if;
  select s.later into f from public.final_settlements s where s.employee_id = p_emp and s.status = 'draft' and s.end_date = p_end;
  return x || case when f - 'act' = x then jsonb_build_object('act', f->'act') else '{}' end;   -- a decision holds for the figures it was made on
end $$;
revoke all on function public.typed_keep(uuid, date, numeric, numeric, numeric, numeric) from public, anon, authenticated;
revoke all on function public.settle_later(uuid, date) from public, anon, authenticated;
create or replace function public.settlement_later_set(p_id uuid, p_add boolean) returns void language plpgsql security definer set search_path = public as $$
declare f public.final_settlements; j jsonb;
begin
  select * into f from public.final_settlements where id = p_id for update;
  if not found or not coalesce(public.has_role(f.company_id, array['owner','admin','hr']), false) or not coalesce(public.hr4_emp_ok(f.company_id, f.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(f.company_id, array['pay'], f.employee_id); perform public.not_own_pay(f.company_id, f.employee_id);
  if f.status <> 'draft' then raise exception 'المخالصة معتمدة ولا تُعدّل'; end if;
  j := public.settle_later(f.employee_id, f.end_date);
  if p_add is null or j is null then raise exception 'اختيار غير صحيح'; end if;
  update public.final_settlements set later = j || jsonb_build_object('act', case when p_add then 'add' else 'drop' end) where id = p_id;
end $$;
revoke all on function public.settlement_later_set(uuid, boolean) from public, anon; grant execute on function public.settlement_later_set(uuid, boolean) to authenticated;
-- a settlement opened again is cancelled, or his last day changes: what it kept from his payroll line is his payroll's again, unless it was typed there anew
create or replace function public.fs_typed_back(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare f public.final_settlements;
begin
  select * into f from public.final_settlements where id = p_id and status = 'draft';
  if f.typed is null then return; end if;
  if not exists(select 1 from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id where l.employee_id = f.employee_id and r.status = 'draft' and make_date(r.year, r.month, 1) = date_trunc('month', f.end_date)::date
                  and l.overtime_hours + greatest(0, l.bonus - coalesce((select sum(k.amount) from public.commissions k where k.employee_id = f.employee_id and k.payroll_run_id = r.id), 0)) > 0) then
    perform public.typed_keep(f.employee_id, date_trunc('month', f.end_date)::date, (f.typed->>'bonus')::numeric, (f.typed->>'ot')::numeric, 0, 0); end if;
  update public.final_settlements set typed = null where id = p_id;
end $$;
create or replace function public.emp_end_typed() returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform public.fs_typed_back(f.id) from public.final_settlements f where f.employee_id = new.id and f.status = 'draft' and f.typed is not null and f.end_date is distinct from new.end_date;
  return null;
end $$;
revoke all on function public.fs_typed_back(uuid), public.emp_end_typed() from public, anon, authenticated;
drop trigger if exists zz_end_typed on public.employees;
create trigger zz_end_typed after update of end_date on public.employees for each row when (old.end_date is distinct from new.end_date) execute function public.emp_end_typed();
-- he stays: what was typed for him goes into his line of this payroll by HR's word, or is dropped
create or replace function public.payroll_kept_set(p_run uuid, p_emp uuid, p_add boolean) returns void language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; l public.payroll_lines; k record;
begin
  perform public.emps_scope_need(array[p_emp]); select * into r from public.payroll_runs where id = p_run for update;
  if r.id is null or not (coalesce(public.has_role(r.company_id, array['hr','admin','owner']), false) or coalesce(public.fin_can(r.company_id, 'hr_pay_prep'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(r.company_id, array['pay'], p_emp); perform public.not_own_pay(r.company_id, p_emp);
  if r.status <> 'draft' then raise exception 'المسير معتمد ولا يمكن تعديله'; end if;
  select * into l from public.payroll_lines where run_id = p_run and employee_id = p_emp; if not found then raise exception 'الموظف غير موجود في المسير'; end if;
  select sum(z.bonus) b, sum(z.ot) o, sum(z.fines) f, sum(z.dmg) d into k from public.payroll_typed_left z where z.employee_id = p_emp and z.month <= make_date(r.year, r.month, 1);
  if p_add is null or k.b is null then raise exception 'اختيار غير صحيح'; end if;
  if p_add then perform public.payroll_set_line(p_run, p_emp, l.overtime_hours + k.o, l.bonus + k.b, l.deductions + k.f, l.damages + k.d); end if;
  delete from public.payroll_typed_left where employee_id = p_emp and month <= make_date(r.year, r.month, 1);
end $$;
revoke all on function public.payroll_kept_set(uuid, uuid, boolean) from public, anon; grant execute on function public.payroll_kept_set(uuid, uuid, boolean) to authenticated;
-- a settlement that leaves the month before to its payroll, and that payroll was approved without him: nobody pays it until the settlement is opened again
create or replace function public.fs_prev_missing(p_emp uuid, p_end date, p_left jsonb) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from jsonb_array_elements(case when jsonb_typeof(p_left) = 'array' then p_left else '[]' end) y where y->>'k' in ('prev_run', 'prev_none'))
    and not exists(select 1 from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id where l.employee_id = p_emp and make_date(r.year, r.month, 1) = (date_trunc('month', p_end) - interval '1 month')::date) $$;
revoke all on function public.fs_prev_missing(uuid, date, jsonb) from public, anon, authenticated;
create or replace function public.settlement_stale(p_id uuid) returns boolean language plpgsql stable security definer set search_path = public as $$
declare f public.final_settlements;
begin
  select * into f from public.final_settlements where id = p_id;
  if not found or not coalesce(public.has_role(f.company_id, array['owner','admin','hr','finance']), false) or not coalesce(public.hr4_emp_ok(f.company_id, f.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(f.company_id, array['pay'], f.employee_id);
  return public.fs_prev_missing(f.employee_id, f.end_date, f.data->'left') and exists(select 1 from public.payroll_runs r join public.employees e on e.id = f.employee_id
    where r.company_id = f.company_id and make_date(r.year, r.month, 1) = (date_trunc('month', f.end_date) - interval '1 month')::date and r.status <> 'draft' and r.group_id is not distinct from e.pay_group_id);
end $$;
revoke all on function public.settlement_stale(uuid) from public, anon; grant execute on function public.settlement_stale(uuid) to authenticated;
-- p_last = the wage part as settlement_calc has it. The same rules and the same days as a payroll line (payroll_line_recalc): a day belongs to one of the two
create or replace function public.settle_month(p_emp uuid, p_end date, p_paid boolean, p_last jsonb) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare e public.employees; c public.companies; ms date := date_trunc('month', p_end)::date; me date; nx date; pp record; thr date; pv boolean; fr date; wm record; h numeric; g numeric; hr numeric;
  o_min int := 0; o_open int := 0; l_min int := 0; typ numeric := 0; bon numeric := 0; ot numeric := 0; lt numeric := 0; sk record; su record; sd numeric := 0; sa numeric := 0; xd numeric := 0; xa numeric := 0;
  cm numeric := 0; cid jsonb := '[]'; dr record; pd record; du int := 0; da int := 0; dp numeric := 0; din int := 0; rm numeric; lft jsonb := '[]'; lt2 jsonb; short numeric := 0; t numeric; n int; a numeric; mon boolean;
begin
  select * into e from public.employees where id = p_emp; select * into c from public.companies where id = e.company_id;
  me := (ms + interval '1 month - 1 day')::date; nx := me + 1; mon := coalesce(e.pay_basis, 'monthly') = 'monthly'; h := public.emp_day_hours(p_emp);
  select * into pp from public.payroll_period(e.company_id, extract(year from ms)::int, extract(month from ms)::int);
  select * into wm from public.wage_month(p_emp, ms, me, p_end); g := wm.rate_gross; hr := g / 30 / h + 0.5 * wm.rate_basic / 30 / h;
  -- the day after the last one an approved payroll counted for him; a month never paid through Waad is not guessed at
  select max(coalesce(x.att_through, least(coalesce(r.att_to, (make_date(r.year, r.month, 1) + interval '1 month - 1 day')::date), (r.approved_at at time zone 'Asia/Riyadh')::date))),
         coalesce(bool_or(make_date(r.year, r.month, 1) = (ms - interval '1 month')::date), false)
    into thr, pv from public.payroll_lines x join public.payroll_runs r on r.id = x.run_id where x.employee_id = p_emp and r.status <> 'draft' and make_date(r.year, r.month, 1) <= ms;
  fr := greatest(e.hire_date, case when p_paid then thr + 1 when pv and thr + 1 < pp.ps then thr + 1 else pp.ps end);
  -- his days of the month before, in no payroll: as the line of the payroll has them
  select * into pd from public.prev_days_due(p_emp, ms, true) z where mon; select null::uuid run_id, 0::numeric ded into dr;
  if pd.days > 0 then
    p_last := p_last || jsonb_build_object('prev_from', e.hire_date, 'prev_days', pd.days, 'prev', pd.amount, 'prev_gosi', pd.gosi, 'gosi', (p_last->>'gosi')::numeric + pd.gosi, 'gosi_er', (p_last->>'gosi_er')::numeric + pd.gosi_er,
      'net', (p_last->>'net')::numeric + pd.amount - pd.gosi); end if;
  if mon then
    select coalesce(sum(x.ot_min), 0), coalesce(sum(x.late_min), 0), coalesce(sum(greatest(0, x.extra_min - x.ot_min - x.ot_comp_min)), 0) into o_min, l_min, o_open
      from public.attendance x where x.employee_id = p_emp and x.day between fr and p_end;
    -- typed in his line of the draft payroll, which goes when the settlement is approved
    select l.overtime_hours, l.bonus, l.deductions + l.damages ded, l.run_id into dr from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id
      where l.employee_id = p_emp and r.status = 'draft' and make_date(r.year, r.month, 1) = ms limit 1;
    if dr.run_id is not null then typ := dr.overtime_hours; bon := greatest(0, dr.bonus - coalesce((select sum(k.amount) from public.commissions k where k.employee_id = p_emp and k.payroll_run_id = dr.run_id), 0)); end if;
    if not p_paid then   -- a settlement opened again keeps what its first approval took from that line
      select case when typ + bon = 0 then coalesce((f.typed->>'ot')::numeric, 0) else typ end, case when typ + bon = 0 then coalesce((f.typed->>'bonus')::numeric, 0) else bon end into typ, bon from (select 1) o left join public.final_settlements f on f.employee_id = p_emp and f.status = 'draft' and f.end_date = p_end limit 1; end if;
    if not c.att_enabled then   -- as payroll_ot_fill: without attendance the approved requests are the hours
      typ := greatest(typ, coalesce((select sum((q.payload->>'hours')::numeric) from public.requests q where q.employee_id = p_emp and q.kind = 'overtime' and q.status = 'approved' and q.from_date between fr and p_end), 0)); end if;
    lt2 := public.settle_later(p_emp, p_end);   -- typed in a later payroll: only what HR decided to add
    if lt2->>'act' = 'add' then typ := typ + (lt2->>'ot')::numeric; bon := bon + (lt2->>'bonus')::numeric; end if;
    ot := round(public.ot_by_day(p_emp, fr, p_end, h) + hr * typ, 2);
    if c.att_deduct_late then lt := round(g / 30 / h / 60 * l_min, 2); end if;
    -- sick leave at part of the wage or none (Art. 117), unpaid leave and absence outside the days the wage part already looked at
    if not p_paid then select * into sk from public.sick_deduction(p_emp, pp.ps, p_end, g / 30); sd := sk.days; sa := sk.amount; end if;
    select * into su from public.sick_undeducted(p_emp, case when p_paid then nx else ms end); sd := sd + su.days; sa := sa + su.amount;
    -- unpaid leave, absence and what earlier payrolls did not take: each rounded by itself, as in the line
    select count(*) filter (where y.u), count(*) filter (where not y.u), count(*) filter (where not p_paid and y.d >= ms) into du, da, din from (select z.d, bool_or(z.u) u from (
      select g_::date d, true u from public.requests q cross join lateral generate_series(greatest(q.from_date, pp.ps, e.hire_date), least(q.to_date, p_end), interval '1 day') g_
       where not p_paid and q.employee_id = p_emp and q.kind = 'leave' and q.sub = 'unpaid' and q.status = 'approved' and q.from_date <= p_end and q.to_date >= pp.ps
      union all select w, false from public.absent_dates(p_emp, fr, p_end) w) z group by z.d) y;
    dp := public.unpaid_leave_undeducted(p_emp, case when p_paid then nx else ms end); xd := du + da + dp - din;   -- din: in the wage part already
    xa := case when p_paid or (p_last->>'absent_days')::numeric < (p_last->>'days')::numeric then round(g / 30 * du, 2) + round(g / 30 * da, 2) + round(g / 30 * dp, 2) - (p_last->>'absent')::numeric else round(g / 30 * xd, 2) end;
  end if;
  select coalesce(sum(k.amount), 0), coalesce(jsonb_agg(k.id order by k.id), '[]') into cm, cid from public.commissions k
    where k.employee_id = p_emp and k.settled_fs is null and ((k.status = 'approved' and k.payroll_run_id is null) or k.payroll_run_id in (select r.id from public.payroll_runs r where r.company_id = e.company_id and r.status = 'draft' and make_date(r.year, r.month, 1) >= ms));   -- a later draft too
  -- never more taken than there is wage; the rest is said, not taken from the award
  rm := greatest(0, (p_last->>'net')::numeric + ot + bon + cm);
  t := least(xa, rm); if t < xa then short := short + xa - t; xd := round(xd * t / xa, 2); xa := t; end if; rm := rm - xa;
  t := least(sa, rm); short := short + sa - t; sa := t; rm := rm - sa;
  t := least(lt, rm); short := short + lt - t; lt := t;
  -- what is not in it
  if p_end >= public.riyadh_today() then lft := lft || jsonb_build_object('k', 'future'); end if;
  if not mon and not exists(select 1 from public.wage_week_lines l join public.wage_weeks w on w.id = l.week_id where l.employee_id = p_emp and w.status <> 'draft' and p_end between w.week_start and w.week_end) then lft := lft || jsonb_build_object('k', 'week'); end if;
  -- the month before, when neither an approved payroll nor this settlement pays it: still a draft, closed without him, or never made
  if mon and not pv and e.hire_date < ms and pd.days is null and not exists(select 1 from public.payroll_lines x join public.payroll_runs r on r.id = x.run_id where p_paid and x.employee_id = p_emp and r.status <> 'draft' and make_date(r.year, r.month, 1) = ms and x.arrears_days > 0) then
    lft := lft || jsonb_build_object('k', case when exists(select 1 from public.payroll_runs r where r.company_id = e.company_id and make_date(r.year, r.month, 1) = (ms - interval '1 month')::date and r.status = 'draft'
                                                             and (r.group_id is not distinct from e.pay_group_id or exists(select 1 from public.payroll_lines x where x.run_id = r.id and x.employee_id = p_emp))) then 'prev_run'
      when exists(select 1 from public.payroll_runs r where r.company_id = e.company_id and make_date(r.year, r.month, 1) = (ms - interval '1 month')::date and r.status <> 'draft' and r.group_id is not distinct from e.pay_group_id) then 'prev_out' else 'prev_none' end); end if;
  if o_open > 0 then lft := lft || jsonb_build_object('k', 'ot_open', 'n', o_open); end if;
  select count(*) into n from public.requests q where q.employee_id = p_emp and q.kind = 'overtime' and q.status = 'pending'; if n > 0 then lft := lft || jsonb_build_object('k', 'ot_req', 'n', n); end if;
  select count(*) into n from public.requests q where q.employee_id = p_emp and q.kind = 'punch' and q.status = 'pending'; if n > 0 then lft := lft || jsonb_build_object('k', 'punch_req', 'n', n); end if;
  select count(*), sum(q.amount) into n, a from public.requests q where q.employee_id = p_emp and q.kind in ('expense', 'trip') and coalesce(q.amount, 0) > 0 and q.status = 'pending'; if n > 0 then lft := lft || jsonb_build_object('k', 'expense', 'n', n, 'amt', a); end if;
  select count(*), sum(k.amount) into n, a from public.commissions k where k.employee_id = p_emp and k.status = 'calculated' and k.amount > 0; if n > 0 then lft := lft || jsonb_build_object('k', 'commission', 'n', n, 'amt', a); end if;
  select count(*), sum(i.amount) into n, a from public.pay_retro_items i where i.employee_id = p_emp and i.status = 'pending' and i.amount > 0; if n > 0 then lft := lft || jsonb_build_object('k', 'retro', 'n', n, 'amt', a); end if;
  if public.raise_unpaid(p_emp) then lft := lft || jsonb_build_object('k', 'raise'); end if;
  if p_paid then select l.paid_days - wm.days, l.gross - (wm.basic + wm.housing + wm.transport + wm.allowances) into n, a from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id where l.employee_id = p_emp and r.status <> 'draft' and make_date(r.year, r.month, 1) = ms and p_end < me limit 1;
    if n > 0 then lft := lft || jsonb_build_object('k', 'over', 'n', n, 'amt', a); end if; end if;
  -- whole months an approved payroll paid him after his last day
  lft := lft || coalesce((select jsonb_agg(jsonb_build_object('k', 'over_next', 'm', to_char(make_date(r.year, r.month, 1), 'YYYY-MM'), 'n', l.paid_days, 'amt', l.gross) order by r.year, r.month) from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id
    where l.employee_id = p_emp and r.status <> 'draft' and make_date(r.year, r.month, 1) > p_end and l.gross > 0), '[]');
  select coalesce(sum(p.fine - coalesce((select sum(x.amount) from public.penalty_deductions x join public.payroll_runs r on r.id = x.run_id where x.penalty_id = p.id and r.status <> 'draft'), 0)), 0) into a from public.penalties p where p.employee_id = p_emp and p.status = 'applied' and p.fine > 0;
  a := a + coalesce(dr.ded, 0); if a > 0 then lft := lft || jsonb_build_object('k', 'fines', 'amt', a); end if;
  if lt2 is not null then
    if lt2->>'act' is distinct from 'add' then
      if (lt2->>'bonus')::numeric > 0 then lft := lft || jsonb_build_object('k', 'later_bonus', 'amt', (lt2->>'bonus')::numeric); end if;
      if (lt2->>'ot')::numeric > 0 then lft := lft || jsonb_build_object('k', 'later_ot', 'n', (lt2->>'ot')::numeric); end if; end if;
    if (lt2->>'ded')::numeric > 0 then lft := lft || jsonb_build_object('k', 'later_ded', 'amt', (lt2->>'ded')::numeric); end if; end if;
  if short > 0 then lft := lft || jsonb_build_object('k', 'short', 'amt', short); end if;
  return p_last || jsonb_build_object('from', case when mon and fr <= p_end then fr end, 'hours', h, 'ot_min', o_min, 'ot_typed', typ, 'ot', ot, 'late_min', l_min, 'late', lt, 'sick_days', sd, 'sick', sa, 'bonus', bon, 'commission', cm, 'commission_ids', cid,
    'absent_days', (p_last->>'absent_days')::numeric + xd, 'absent', (p_last->>'absent')::numeric + xa, 'net', (p_last->>'net')::numeric + ot + bon + cm - xa - sa - lt, 'left', lft) || case when lt2 is null then '{}' else jsonb_build_object('later', lt2) end;
end $$;
-- a raise written after a payroll it reaches back into was approved, and not looked at yet on #/retro (E12)
create or replace function public.raise_unpaid(p_emp uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id, lateral (select (make_date(r.year, r.month, 1) + interval '1 month - 1 day')::date me) m
    where l.employee_id = p_emp and r.status <> 'draft' and r.approved_at > now() - interval '12 months'
      and exists(select 1 from (select h.created_at at from public.salary_history h where h.employee_id = p_emp and h.wage_change and h.created_at > r.approved_at and h.effective_on <= m.me
                 union all select a.created_at from public.employee_allowances a where a.employee_id = p_emp and a.created_at > r.approved_at and a.start_on <= m.me) c
               where not exists(select 1 from public.pay_retro_items i where i.source_run = r.id and i.employee_id = p_emp and i.acc is null and i.created_at >= c.at))
      and exists(select 1 from public.retro_line_delta(r.id, p_emp) d where abs(d.d_basic + d.d_housing + d.d_other + d.d_overtime - coalesce((select sum(i.d_basic + i.d_housing + i.d_other + i.d_overtime) from public.pay_retro_items i where i.source_run = r.id and i.employee_id = p_emp and i.status = 'approved'), 0)) >= 0.05)) $$;
revoke all on function public.settle_month(uuid, date, boolean, jsonb), public.raise_unpaid(uuid) from public, anon, authenticated;
select pg_temp.p75('settlement_calc', $a$declare v_chk jsonb;$a$, $n$declare v_ow jsonb; v_chk jsonb;$n$);
-- the partial month by the payroll's engine: each day at its own wage, also when a raise or an allowance began or ended inside it
select pg_temp.p75r('settlement_calc', $a$    select * into wm from public.wage_month(p_emp, ms, me);$a$, $b$daily := wm.rate_gross / 30;$b$, '3daa43264ca7563db11d8e58eeb4d52c',
$n$    select * into wm from public.wage_month(p_emp, ms, me, p_end); k := wm.days; daily := wm.rate_gross / 30;$n$);
select pg_temp.p75('settlement_calc', $a$ab_amt := round(daily * ab, 2);
    lw := round(daily * k, 2);$a$, $n$lw := wm.basic + wm.housing + wm.transport + wm.allowances;
    ab_amt := case when ab >= k then lw else public.absence_amount(wm.rate_gross, ab, lw) end;   -- 0375: as the payroll line$n$);
select pg_temp.p75('settlement_calc', $a$'net', 0, 'covered', paid); end if;$a$, $n$'net', 0, 'covered', paid); end if;
  v_last := public.settle_month(p_emp, p_end, paid, v_last);   -- 0375: overtime, lateness, sick leave, commissions, and the days since the last payroll$n$);
select pg_temp.p75('settlement_calc', $a$  cpay := round(coalesce(cb, 0) * x.wage / 30 / 8, 2);$a$, $n$  -- 0375: compensatory leave asked for and not taken by the last day is hours still his (Reg. 22 bis (4))
  cb := coalesce(cb, 0) + public.emp_day_hours(p_emp) * coalesce((select sum(case when q.status = 'pending' or q.from_date > p_end then q.days else greatest(0, q.days - (p_end - q.from_date + 1)) end) from public.requests q
     where q.employee_id = p_emp and q.kind = 'leave' and q.sub = 'comp' and (q.status = 'pending' or (q.status = 'approved' and q.to_date > p_end))), 0);
  cpay := round(coalesce(cb, 0) * x.wage / 30 / public.emp_day_hours(p_emp), 2);$n$);
select pg_temp.p75('settlement_calc', $a$  select coalesce(sum(public.advance_remaining(q.id)), 0) into adv from public.requests q where q.employee_id = p_emp and q.kind = 'advance' and q.status = 'approved';
$a$, $n$  -- 0375: what he owes is worked out last, as far as his dues reach
$n$);
select pg_temp.p75('settlement_calc', $a$'ids', coalesce(jsonb_agg(i.id order by i.id), '[]')) into v_rf$a$, $n$'ids', coalesce(jsonb_agg(i.id order by i.id), '[]'),
      'fines', coalesce(sum(i.amount) filter (where (select z.acc from public.pay_retro_items z where z.id = i.id) = '2450'), 0)) into v_rf$n$);
select pg_temp.p75('settlement_calc', $a$+ cpay + tpay - adv;$a$, $n$+ cpay + tpay;
  v_ow := public.settle_debts(p_emp, p_end, tot); adv := coalesce((v_ow->'sum'->>'advance')::numeric, 0); tot := tot - (v_ow->>'total')::numeric;$n$);
select pg_temp.p75('settlement_calc', $a$'advance', adv, 'notes'$a$, $n$'advance', adv, 'owes', v_ow->'sum', 'takes', v_ow->'takes', 'left', (v_last->'left') || case when (v_ow->>'left')::numeric > 0 then jsonb_build_array(jsonb_build_object('k', 'debt', 'amt', (v_ow->>'left')::numeric)) else '[]' end, 'notes'$n$);
select pg_temp.p75('settlement_act', $a$    select array_agg(distinct settled_run) into v_runs$a$, $n$    -- 0375: what is approved is what is owed today: overtime approved, a loan repaid or a commission added since it was worked out
    declare y jsonb := public.settlement_calc(f.employee_id, f.end_date, f.reason, f.contract_end, f.notice_on, nullif(f.data->>'event', ''), nullif(f.data->>'event_on', '')::date, p_waived => f.waived_by);
    begin
      if (y->'last') - 'left' is distinct from (f.data->'last') - 'left' or y->'takes' is distinct from f.data->'takes' or y->'comp_pay' is distinct from f.data->'comp_pay' then
        raise exception 'تغيّر أجر الشهر الأخير أو ما على الموظف بعد حساب المخالصة: أعد حسابها واحفظها ثم اعتمدها'; end if;
      if y->'last' ? 'later' and y->'last'->'later'->>'act' is null then raise exception 'في مسير لاحق مبالغ أو ساعات مكتوبة للموظف: قرر إضافتها إلى المخالصة أو تركها، ثم اعتمدها'; end if;
      update public.final_settlements set data = data || jsonb_build_object('left', y->'left'), later = y->'last'->'later', typed = (select jsonb_build_object('ot', (y->'last'->>'ot_typed')::numeric - case when z.a then (y->'last'->'later'->>'ot')::numeric else 0 end,
        'bonus', (y->'last'->>'bonus')::numeric - case when z.a then (y->'last'->'later'->>'bonus')::numeric else 0 end) from (select coalesce(y->'last'->'later'->>'act' = 'add', false) a) z) where id = p_id;
    end;
    select array_agg(distinct settled_run) into v_runs$n$);
select pg_temp.p75('settlement_act', $a$    update public.final_settlements set status = 'approved',$a$, $n$    update public.commissions set status = 'payroll', payroll_run_id = null, settled_fs = p_id where employee_id = f.employee_id and id in (select jsonb_array_elements_text(f.data->'last'->'commission_ids')::uuid);
    insert into public.settlement_takes(settlement_id, company_id, employee_id, kind, ref_id, amount) select p_id, f.company_id, f.employee_id, z->>'k', (z->>'id')::uuid, (z->>'amt')::numeric from jsonb_array_elements(f.data->'takes') z;
    update public.final_settlements set status = 'approved',$n$);
select pg_temp.p75('settlement_act', $a$    update public.commissions set status = 'payroll', payroll_run_id = null, settled_fs = p_id$a$, $n$    -- a payroll of a later month prepared before he was known to leave: his line and his instalments leave it (its commissions are paid here)
    delete from public.advance_deductions d using public.payroll_runs r, public.requests q where d.run_id = r.id and r.company_id = f.company_id and r.status = 'draft' and make_date(r.year, r.month, 1) >= date_trunc('month', f.end_date)::date and q.id = d.request_id and q.employee_id = f.employee_id;
    delete from public.payroll_lines l using public.payroll_runs r where l.run_id = r.id and r.company_id = f.company_id and r.status = 'draft' and make_date(r.year, r.month, 1) > f.end_date and l.employee_id = f.employee_id;
    delete from public.payroll_typed_left where employee_id = f.employee_id and f.data->'last' ? 'later';   -- decided on, and kept in final_settlements.later
    update public.commissions set status = 'payroll', payroll_run_id = null, settled_fs = p_id$n$);
select pg_temp.p75('settlement_reopen', $a$  update public.pay_retro_items set settled_fs = null where settled_fs = p_id;$a$, $n$  update public.pay_retro_items set settled_fs = null where settled_fs = p_id;
  update public.commissions set status = 'approved', settled_fs = null where settled_fs = p_id; delete from public.settlement_takes where settlement_id = p_id;   -- 0375
  perform public.typed_keep(f.employee_id, (date_trunc('month', f.end_date) + interval '1 month')::date, (f.later->>'bonus')::numeric, (f.later->>'ot')::numeric, (f.later->>'ded')::numeric - (f.later->>'dmg')::numeric, (f.later->>'dmg')::numeric);$n$);
select pg_temp.p75('settlement_act', $a$    update public.final_settlements set status = 'cancelled' where id = p_id;$a$, $n$    perform public.fs_typed_back(p_id);   -- 0375
    update public.final_settlements set status = 'cancelled' where id = p_id;$n$);
select pg_temp.p75('payroll_line_left', $a$    delete from public.payroll_takes where run_id = old.run_id$a$, $n$    perform public.typed_keep(old.employee_id, make_date(r.year, r.month, 1), greatest(0, old.bonus - coalesce((select sum(k.amount) from public.commissions k where k.employee_id = old.employee_id and k.payroll_run_id = r.id), 0)), old.overtime_hours, old.deductions, old.damages)
      from public.payroll_runs r join public.employees e on e.id = old.employee_id where r.id = old.run_id and make_date(r.year, r.month, 1) > e.end_date;
    update public.commissions set status = 'approved', payroll_run_id = null where payroll_run_id = old.run_id and employee_id = old.employee_id and status = 'payroll';   -- 0375
    -- what the draft was to take from him goes with his line: a loan, a fine, leave or housing paid early is owed as before
    delete from public.advance_deductions d using public.requests q where d.run_id = old.run_id and q.id = d.request_id and q.employee_id = old.employee_id;
    delete from public.penalty_deductions d using public.penalties p where d.run_id = old.run_id and p.id = d.penalty_id and p.employee_id = old.employee_id;
    delete from public.leave_advance_takes t using public.leave_advances a where t.run_id = old.run_id and a.id = t.advance_id and a.employee_id = old.employee_id;
    delete from public.housing_adv_takes t using public.housing_advances a where t.run_id = old.run_id and a.id = t.advance_id and a.employee_id = old.employee_id;
    delete from public.payroll_takes where run_id = old.run_id$n$);
select pg_temp.p75('att_day_locked', $a$coalesce(l.att_through, (r.approved_at at time zone 'Asia/Riyadh')::date, 'infinity'::date)))$a$, $n$coalesce(l.att_through, (r.approved_at at time zone 'Asia/Riyadh')::date, 'infinity'::date)))
      or public.fs_day_settled(p_emp, p_day, true)   -- 0375: paid by his settlement$n$);
select pg_temp.p75('att_lock_check', $a$  if public.att_day_locked(p_emp, p_day) then$a$, $n$  if public.fs_day_settled(p_emp, p_day, true) then perform public.fs_ot_check(p_emp, p_day); end if;
  if public.att_day_locked(p_emp, p_day) then$n$);
-- days still open for punches after the approval: their overtime is not paid by it, so it is not approved without opening it again; the money of a leave the same
select pg_temp.p75('att_approve_ot', $a$  perform public.att_lock_check(a.employee_id, a.day);$a$, $n$  perform public.fs_ot_check(a.employee_id, a.day); perform public.att_lock_check(a.employee_id, a.day);$n$);
select pg_temp.p75('att_ot_to_comp', $a$  perform public.att_lock_check(a.employee_id, a.day);$a$, $n$  perform public.fs_ot_check(a.employee_id, a.day); perform public.att_lock_check(a.employee_id, a.day);$n$);
select pg_temp.p75('ot_preapproved_apply', $a$if public.att_day_locked(p_emp, p_day) then$a$, $n$if public.att_day_locked(p_emp, p_day) or public.fs_day_settled(p_emp, p_day, false) then$n$);
select pg_temp.p75('leave_change_plan', $a$public.att_day_locked(q.employee_id, g::date)$a$, $n$(public.att_day_locked(q.employee_id, g::date) or public.fs_day_settled(q.employee_id, g::date, false))$n$, 2);
select pg_temp.p75('sick_stops_annual', $a$public.att_day_locked(a.employee_id, g::date)$a$, $n$(public.att_day_locked(a.employee_id, g::date) or public.fs_day_settled(a.employee_id, g::date, false))$n$);
-- hours and a bonus that a settlement opened again keeps from his payroll line: HR corrects them here, for the line itself is gone
create or replace function public.settlement_typed_set(p_id uuid, p_ot numeric, p_bonus numeric) returns void language plpgsql security definer set search_path = public as $$
declare f public.final_settlements;
begin
  select * into f from public.final_settlements where id = p_id for update;
  if not found or not coalesce(public.has_role(f.company_id, array['owner','admin','hr']), false) or not coalesce(public.hr4_emp_ok(f.company_id, f.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(f.company_id, array['pay'], f.employee_id); perform public.not_own_pay(f.company_id, f.employee_id);
  if f.status <> 'draft' or f.typed is null then raise exception 'هذا لمخالصة أُعيد فتحها'; end if;
  if p_ot is null or p_bonus is null or not (p_ot >= 0 and p_ot < 'infinity' and p_bonus >= 0 and p_bonus < 'infinity') then raise exception 'القيم لا تكون سالبة'; end if;
  if exists(select 1 from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id where l.employee_id = f.employee_id and r.status = 'draft' and make_date(r.year, r.month, 1) = date_trunc('month', f.end_date)::date
              and (l.overtime_hours > 0 or l.bonus > coalesce((select sum(k.amount) from public.commissions k where k.employee_id = f.employee_id and k.payroll_run_id = r.id), 0))) then
    raise exception 'مكتوبة في بنده من مسير الشهر: عدّلها منه'; end if;
  perform public.ot_cap_check(f.employee_id, extract(year from f.end_date)::int, p_ot - coalesce((f.typed->>'ot')::numeric, 0));
  update public.final_settlements set typed = jsonb_build_object('ot', p_ot, 'bonus', p_bonus) where id = p_id;
end $$;
revoke all on function public.settlement_typed_set(uuid, numeric, numeric) from public, anon; grant execute on function public.settlement_typed_set(uuid, numeric, numeric) to authenticated;
select pg_temp.p75('settle_link_view', $a$'comp_hours','comp_pay','advance']) k)$a$, $n$'comp_hours','comp_pay','advance','owes']) k)$n$);
select pg_temp.p75('settle_link_view', $a$(f.data->'last') - 'gosi_er' - 'covered'$a$, $n$(f.data->'last') - 'gosi_er' - 'covered' - 'commission_ids' - 'left' - 'from' - 'prev_from' - 'later'$n$);

/* ================= 4. one journal entry for a settlement, whichever screen it is posted from (E5) ================= */
-- wages, notice, Art. 77 and tickets to 5200, the award to its provision, leave to its own, fines given back from 2450; what he owes back to 1500
create or replace function public.settlement_parts(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare f public.final_settlements; d jsonb; l jsonb; ps jsonb := '[]'; a_eos text; a_lv text; w numeric; nt numeric; ge numeric; gr numeric; k numeric; x numeric; fb numeric; own numeric;
begin
  select * into f from public.final_settlements where id = p_id; d := f.data; l := d->'last';
  a_eos := case when exists(select 1 from public.accounts where company_id = f.company_id and code = '2500' and not is_header) then '2500' else '5200' end;
  a_lv := case when exists(select 1 from public.accounts where company_id = f.company_id and code = '2510' and not is_header) then '2510' else '5200' end;
  ge := (l->>'gosi')::numeric + coalesce((d->'refunds'->>'gosi')::numeric, 0); gr := (l->>'gosi_er')::numeric + coalesce((d->'refunds'->>'gosi_er')::numeric, 0);
  x := coalesce((l->>'ot')::numeric, 0); w := (l->>'amount')::numeric + coalesce((l->>'prev')::numeric, 0) - (l->>'absent')::numeric - coalesce((l->>'late')::numeric, 0) - coalesce((l->>'sick')::numeric, 0);
  if w < 0 then x := x + w; w := 0; end if;
  -- the notice the worker owes lowers the wages first (Art. 76); it is never a loan
  nt := case when d->'notice'->>'side' = 'worker' then (d->'notice'->>'amount')::numeric else 0 end;
  k := least(nt, greatest(w - (l->>'gosi')::numeric, 0)); w := w - k; nt := nt - k;
  if w > 0 then ps := ps || jsonb_build_object('a', '5200', 'amt', w, 't', case when (l->>'prev')::numeric > 0 then 'أجر أيام الشهر الأخير والشهر السابق' else 'أجر أيام الشهر الأخير' end); end if;
  if x <> 0 then ps := ps || jsonb_build_object('a', '5200', 'amt', x, 't', 'العمل الإضافي (م107)'); end if;
  if coalesce((l->>'commission')::numeric, 0) + coalesce((l->>'bonus')::numeric, 0) > 0 then ps := ps || jsonb_build_object('a', '5200', 'amt', coalesce((l->>'commission')::numeric, 0) + coalesce((l->>'bonus')::numeric, 0), 't', 'عمولات ومكافآت'); end if;
  if (d->>'award')::numeric > 0 then ps := ps || jsonb_build_object('a', a_eos, 'amt', (d->>'award')::numeric, 't', 'مكافأة نهاية الخدمة'); end if;
  if (d->>'leave_pay')::numeric + (d->>'comp_pay')::numeric > 0 then ps := ps || jsonb_build_object('a', a_lv, 'amt', (d->>'leave_pay')::numeric + (d->>'comp_pay')::numeric, 't', 'بدل الإجازات (م111)'); end if;
  if (d->>'compensation')::numeric > 0 then ps := ps || jsonb_build_object('a', '5200', 'amt', (d->>'compensation')::numeric, 't', 'تعويض (م77)'); end if;
  if d->'notice'->>'side' = 'company' and (d->'notice'->>'amount')::numeric > 0 then ps := ps || jsonb_build_object('a', '5200', 'amt', (d->'notice'->>'amount')::numeric, 't', 'مقابل الإشعار (م76)'); end if;
  if coalesce((d->'tickets'->>'pay')::numeric, 0) > 0 then ps := ps || jsonb_build_object('a', '5200', 'amt', (d->'tickets'->>'pay')::numeric, 't', 'تذاكر سفر مستحقة'); end if;
  fb := coalesce((d->'refunds'->>'fines')::numeric, 0); x := coalesce((d->'refunds'->>'amount')::numeric, 0) - fb;
  if x <> 0 then ps := ps || jsonb_build_object('a', '5200', 'amt', x, 't', 'مبالغ مستردة وفروقات سابقة'); end if;
  if fb > 0 then ps := ps || jsonb_build_object('a', '2450', 'amt', fb, 't', 'غرامة أُلغيت بعد التظلم'); end if;
  if nt > 0 then ps := ps || jsonb_build_object('a', '5200', 'amt', -nt, 't', 'مقابل الإشعار على الموظف (م76)'); end if;
  own := case when d ? 'owes' then coalesce((select sum(z.value::numeric) from jsonb_each_text(d->'owes') z), 0) else coalesce((d->>'advance')::numeric, 0) end;
  return jsonb_build_object('parts', ps, 'owed', own, 'gosi', ge, 'gosi_er', gr);
end $$;
-- the entry posted from #/eos: the accrual and the payment of the run in one
create or replace function public.settlement_je_lines(p_id uuid, p_cr text) returns jsonb language sql stable security definer set search_path = public as $$
  with f as (select f.*, e.branch_id br, public.settlement_parts(f.id) p from public.final_settlements f join public.employees e on e.id = f.employee_id where f.id = p_id),
  pt as (select z.acc, sum(z.amt) amt from (select x->>'a' acc, (x->>'amt')::numeric amt from f cross join lateral jsonb_array_elements(f.p->'parts') x
                                              union all select '5210', (f.p->>'gosi_er')::numeric from f) z group by 1),
  ex as (select pt.acc, s.cc, case when s.last then pt.amt - coalesce(sum(round(pt.amt * s.pct / 100, 2)) over w, 0) else round(pt.amt * s.pct / 100, 2) end v
           from f cross join pt join public.accounts a on a.company_id = f.company_id and a.code = pt.acc
           cross join lateral (select * from public.cost_split_rows(f.employee_id) where a.type = 'exp' union all select null::uuid, 100::numeric, true where a.type <> 'exp') s
         window w as (partition by pt.acc order by s.last, s.pct, s.cc rows between unbounded preceding and 1 preceding))
  select coalesce(jsonb_agg(y), '[]'::jsonb) from (
    select jsonb_build_object('a', ex.acc, 'd', greatest(sum(ex.v), 0), 'c', greatest(-sum(ex.v), 0), 'cc', ex.cc, 'br', (select br from f)) y from ex group by ex.acc, ex.cc
    union all select v.y from f cross join lateral (values (jsonb_build_object('a', '2400', 'c', (f.p->>'gosi')::numeric + (f.p->>'gosi_er')::numeric, 'br', f.br)), (jsonb_build_object('a', '1500', 'c', (f.p->>'owed')::numeric, 'br', f.br)),
                                                           (jsonb_build_object('a', p_cr, 'c', f.total, 'br', f.br))) v(y)) q $$;
revoke all on function public.settlement_parts(uuid), public.settlement_je_lines(uuid, text) from public, anon, authenticated;
-- shown before posting
create or replace function public.settlement_entry(p_id uuid, p_cr text default '1120') returns jsonb language plpgsql stable security definer set search_path = public as $$
declare f public.final_settlements;
begin
  select * into f from public.final_settlements where id = p_id;
  if not found or not coalesce(public.hr4_emp_ok(f.company_id, f.employee_id), false) or not (coalesce(public.has_role(f.company_id, array['owner','admin','finance']), false) or coalesce(public.fin_can(f.company_id, 'jepost'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(f.company_id, array['pay'], f.employee_id);
  return coalesce((select jsonb_agg(jsonb_build_object('a', z.a, 'name', (select name from public.accounts x where x.company_id = f.company_id and x.code = z.a), 'd', z.d, 'c', z.c) order by z.d = 0, z.a)
    from (select y->>'a' a, sum(coalesce((y->>'d')::numeric, 0)) d, sum(coalesce((y->>'c')::numeric, 0)) c from jsonb_array_elements(public.settlement_je_lines(p_id, p_cr)) y group by 1) z where z.d <> 0 or z.c <> 0), '[]');
end $$;
revoke all on function public.settlement_entry(uuid, text) from public, anon; grant execute on function public.settlement_entry(uuid, text) to authenticated;
select pg_temp.p75r('pay_oc_fill_final', $a$  a_eos := case when exists$a$, $b$raise exception 'لا توجد مستحقات في المخالصة'; end if;$b$, '8ccc78b12c273ee4b6d4214bdb00dc00',
$n$  -- 0375: the accounts are those of settlement_parts, the same as the entry posted from #/eos
  d := public.settlement_parts(f.id); ge := (d->>'gosi')::numeric; gr := (d->>'gosi_er')::numeric;
  select coalesce(jsonb_agg(z) filter (where (z->>'amt')::numeric > 0), '[]'), (d->>'owed')::numeric + coalesce(-sum((z->>'amt')::numeric) filter (where (z->>'amt')::numeric < 0), 0) into ps, ded from jsonb_array_elements(d->'parts') z;
  if jsonb_array_length(ps) = 0 then raise exception 'لا توجد مستحقات في المخالصة'; end if;$n$);
select pg_temp.p75('pay_oc_fill_final', $a$  if v_net <> f.total then$a$, $n$  -- what lowers the wages stays with the wages: account 1500 gets the loans only
  update public.pay_oc_lines l set parts = d->'parts', deductions = (d->>'owed')::numeric, other = (select sum((z->>'amt')::numeric) from jsonb_array_elements(d->'parts') z) where l.run_id = p_run and l.employee_id = f.employee_id;
  if v_net <> f.total then$n$);
select pg_temp.p75('pay_oc_je_lines', $a$jsonb_build_object('a', ex.acc, 'd', sum(ex.v), 'cc'$a$, $n$jsonb_build_object('a', ex.acc, 'd', greatest(sum(ex.v), 0), 'c', greatest(-sum(ex.v), 0), 'cc'$n$);
select pg_temp.p75('settlement_post', $a$  if f.total <= 0 then raise exception 'لا يوجد مبلغ يُصرف في المخالصة'; end if;$a$, $n$  if f.total < 0 then raise exception 'لا يوجد مبلغ يُصرف في المخالصة'; end if;   -- 0375: nil = his dues repaid what he owed, and that is an entry too
  if not public.is_cash_acc(f.company_id, p_cr) then raise exception 'اختر الصندوق أو البنك'; end if;$n$);
select pg_temp.p75r('settlement_post', $a$    jsonb_build_array(jsonb_build_object('a', p_dr$a$, $b$'br', e.branch_id)));$b$, 'e40ff421c9cc8852a0657a461b508fc2',
$n$    public.settlement_je_lines(p_id, p_cr));   -- 0375: wages, provision, social insurance and loans, each to its account (p_dr is no longer asked)$n$);

/* ================= 5. a cancelled fine goes back to him (E9) ================= */
create or replace function public.fines_back(p_run uuid, p_oc uuid, p_emp uuid) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sum(i.amount), 0) from public.pay_retro_items i where i.employee_id = p_emp and i.acc = '2450' and i.status = 'approved' and ((p_run is not null and i.settled_run = p_run) or (p_oc is not null and i.settled_oc = p_oc)) $$;
revoke all on function public.fines_back(uuid, uuid, uuid) from public, anon, authenticated;
select pg_temp.p75('pen_grievance_decide', $a$  select coalesce(sum(d.amount), 0) into paid from public.penalty_deductions d where d.penalty_id = p_id;$a$, $n$  select coalesce(sum(d.amount), 0) into paid from public.penalty_deductions d where d.penalty_id = p_id;
  -- 0375: what approved payrolls took comes back in the next one (or in his settlement), out of the fines account
  if p_overturn and paid > 0 then
    insert into public.pay_retro_items(company_id, employee_id, source_run, year, month, amount, status, note, acc, decided_by, decided_at)
      select p.company_id, p.employee_id, r.id, r.year, r.month, sum(d.amount), 'approved', 'رد غرامة أُلغيت بعد التظلم', '2450', (select auth.uid()), now()
        from public.penalty_deductions d join public.payroll_runs r on r.id = d.run_id where d.penalty_id = p_id group by r.id, r.year, r.month;
    perform public.payroll_recalc_emp(p.employee_id);
  end if;$n$);
select pg_temp.p75('payroll_je_lines', $a$l.sick_deduction - l.damages amt,$a$, $n$l.sick_deduction - l.damages - public.fines_back(p_run, null, l.employee_id) amt,$n$);
select pg_temp.p75('payroll_je_lines', $a$coalesce(sum(l.deductions + l.penalty_fine), 0) fines$a$, $n$coalesce(sum(l.deductions + l.penalty_fine - public.fines_back(p_run, null, l.employee_id)), 0) fines$n$);
select pg_temp.p75('payroll_je_lines', $a$jsonb_build_object('a','2450','c',s.fines,'br',s.b)$a$, $n$jsonb_build_object('a','2450','c',greatest(s.fines, 0),'d',greatest(-s.fines, 0),'br',s.b)$n$);
select pg_temp.p75('pay_oc_je_lines', $a$jsonb_build_array(jsonb_build_object('a', '5200', 'amt', l.basic + l.housing + l.other))$a$, $n$jsonb_build_array(jsonb_build_object('a', '5200', 'amt', l.basic + l.housing + l.other - public.fines_back(null, p_run, l.employee_id)), jsonb_build_object('a', '2450', 'amt', public.fines_back(null, p_run, l.employee_id)))$n$);
select pg_temp.p75('pen_calc', $a$dw numeric;
begin$a$, $n$dw numeric; rw numeric;
begin$n$);
select pg_temp.p75('pen_calc', $a$  dw := round(case when base = 'basic' then e.basic else public.gross_wage(e) end / 30, 2);$a$, $n$  rw := case when base = 'basic' then e.basic else public.gross_wage(e) end / 30; dw := round(rw, 2);   -- 0375: rounded once, at the end$n$);
select pg_temp.p75('pen_calc', $a$least(round(dw * 5, 2),$a$, $n$least(round(rw * 5, 2),$n$);
select pg_temp.p75('pen_calc', $a$round(dw * substr(a, 2)::numeric / 100, 2)$a$, $n$round(rw * substr(a, 2)::numeric / 100, 2)$n$);
select pg_temp.p75('pen_calc', $a$round(dw * substr(a, 2)::numeric, 2)$a$, $n$round(rw * substr(a, 2)::numeric, 2)$n$);

/* ================= 6. the social insurance list of a month (E6) ================= */
-- the base a line was worked out on. Lines from before 0375 have none: the base of today's figures, in the proportion of what the line really took
create or replace function public.gosi_line_base(p_run uuid, p_emp uuid) returns numeric language plpgsql stable security definer set search_path = public as $$
declare l public.payroll_lines; e public.employees; r public.payroll_runs; ms date; me date; w record; b numeric; er numeric; tk numeric;
begin
  select * into l from public.payroll_lines where run_id = p_run and employee_id = p_emp;
  if l.gosi_base is not null then return l.gosi_base; end if;
  select * into e from public.employees where id = p_emp; select * into r from public.payroll_runs where id = p_run;
  ms := make_date(r.year, r.month, 1); me := (ms + interval '1 month - 1 day')::date;
  select * into w from public.wage_month(p_emp, ms, me);
  if e.housing_in_kind and not coalesce(e.housing_in_kind_since <= me, true) then e.housing_in_kind := false; end if;
  b := public.gosi_base(w.rate_basic, public.gosi_housing_for(e, w.rate_basic, w.rate_housing));
  if r.status = 'draft' or l.arrears_days > 0 or coalesce(l.paid_days, 0) = 0 then return b; end if;
  er := round(public.gosi_er_for(e, w.rate_basic, w.rate_housing, public.gosi_is_new(e.gosi_new, e.hire_date), me) * l.paid_days / 30.0, 2);
  tk := l.employer_gosi - coalesce((select sum(i.gosi_er) from public.pay_retro_items i where i.settled_run = p_run and i.employee_id = p_emp), 0);
  return case when er > 0 and tk > 0 and abs(er - tk) > 0.02 then round(b * tk / er, 2) else b end;
end $$;
revoke all on function public.gosi_line_base(uuid, uuid) from public, anon, authenticated;
select pg_temp.p75('housing_inkind_set', $a$   where id = p_emp and company_id = p_company;
end$a$, $n$   where id = p_emp and company_id = p_company;
  perform public.payroll_recalc_emp(p_emp);   -- 0375: the draft payroll follows, as for any change of the wage
end$n$);
select pg_temp.p75('gosi_report', $a$         public.gosi_base(w.rate_basic, public.gosi_housing_for(e, w.rate_basic, w.rate_housing)), l.gosi, l.employer_gosi,$a$, $n$         public.gosi_line_base(p_run, l.employee_id), l.gosi + st.ge, l.employer_gosi + st.gr,   -- 0375: as it was worked out$n$);
select pg_temp.p75r('gosi_report', $a$              then (select public.gosi_base(p.rate_basic,$a$, $b$from public.wage_month(l.employee_id, pms, pme) p) end,$b$, 'e9223724c148eaf80c984878c66be4f6',
$n$              then (select public.gosi_line_base(x.run_id, l.employee_id) from public.payroll_lines x where x.run_id = any(prs) and x.employee_id = l.employee_id limit 1) end,$n$);
select pg_temp.p75('gosi_report', $a$    cross join lateral (select * from public.wage_month(l.employee_id, ms, me)) w
$a$, $n$    -- 0375: whoever was paid the month by his settlement is below; here, days of the month before that only his settlement paid
    cross join lateral (select coalesce(sum((f.data->'last'->>'gosi')::numeric), 0) ge, coalesce(sum((f.data->'last'->>'gosi_er')::numeric), 0) gr from public.final_settlements f
      where f.employee_id = l.employee_id and f.status in ('approved', 'paid') and not f.wage_in and f.end_date between ms and me and f.data->'last' ? 'prev') st
$n$);
select pg_temp.p75('gosi_report', $a$   order by e.emp_no;$a$, $n$   order by e.emp_no;
  return query
  select f.employee_id, e.is_saudi, public.gosi_is_new(e.gosi_new, e.hire_date), public.gosi_base(w.rate_basic, public.gosi_housing_for(e, w.rate_basic, w.rate_housing)),
         (f.data->'last'->>'gosi')::numeric + coalesce((f.data->'refunds'->>'gosi')::numeric, 0), (f.data->'last'->>'gosi_er')::numeric + coalesce((f.data->'refunds'->>'gosi_er')::numeric, 0),
         (select public.gosi_line_base(x.run_id, f.employee_id) from public.payroll_lines x where x.run_id = any(prs) and x.employee_id = f.employee_id limit 1), 'settled'::text
    from public.final_settlements f join public.employees e on e.id = f.employee_id cross join lateral (select * from public.wage_month(f.employee_id, ms, me)) w
   where f.company_id = r.company_id and f.status in ('approved', 'paid') and f.wage_in and f.end_date between ms and me and e.pay_group_id is not distinct from r.group_id
     and not exists(select 1 from public.payroll_lines x where x.run_id = p_run and x.employee_id = f.employee_id)
     and (r.company_id IN (SELECT public.unscoped_cos()) OR coalesce((r.company_id, f.employee_id) IN (SELECT s_.company_id, s_.employee_id FROM public.scoped_emps() s_), false))
   order by e.emp_no;$n$);

/* ================= 7. daily workers: approved overtime reaches the weekly wage (E7) ================= */
alter table public.wage_week_lines add column if not exists att_ot_hours numeric not null default 0;
select pg_temp.p75('wage_week_prepare', $a$e record; ad int;$a$, $n$e record; ad int; ao numeric; wh numeric;$n$);
select pg_temp.p75r('wage_week_prepare', $a$    select count(distinct day) into ad from$a$, $b$check_in is not null;$b$, 'd334e681d93148d13e01ab735b7bf741',
$n$    -- 0375: approved overtime with it. Work on his rest day or a holiday whose approved hours come to a day's wage or more is paid as overtime (Art. 107(3)), not as a day too
    wh := public.emp_day_hours(e.id);
    select count(*) filter (where not z.ot_day), coalesce(sum(z.ot_min) filter (where z.ot_day or z.wd), 0) / 60.0 into ad, ao from (
      select a.ot_min, k.wd, not k.wd and a.ot_min * 1.5 >= wh * 60 ot_day from public.attendance a
        cross join lateral (select public.is_workday(e.id, a.day) and not public.hol_emp(e.id, a.day) wd) k
       where a.employee_id = e.id and a.day between greatest(p_start, e.hire_date) and least(we, coalesce(e.end_date, we)) and a.check_in is not null) z;
    ao := round(ao, 4);$n$);
select pg_temp.p75('wage_week_prepare', $a$(week_id, company_id, employee_id, att_days, days, rate)$a$, $n$(week_id, company_id, employee_id, att_days, days, rate, att_ot_hours, ot_hours)$n$);
select pg_temp.p75('wage_week_prepare', $a$values (wid, p_company, e.id, ad, ad, coalesce(e.daily_rate, 0))$a$, $n$values (wid, p_company, e.id, ad, ad, coalesce(e.daily_rate, 0), ao, ao)$n$);
select pg_temp.p75('wage_week_prepare', $a$set att_days = excluded.att_days, rate = excluded.rate,$a$, $n$set att_days = excluded.att_days, rate = excluded.rate, att_ot_hours = excluded.att_ot_hours,
      ot_hours = case when wage_week_lines.ot_hours = wage_week_lines.att_ot_hours then excluded.att_ot_hours else wage_week_lines.ot_hours end,$n$);

/* ================= 8. attendance ================= */
-- E8: being late never costs more than being absent: the break is not work, and a day is eight hours at most
select pg_temp.p75('att_recalc', $a$    if a.check_out is not null and a.check_out > se then extra :=$a$, $n$    declare net int := least(480, greatest(0, ceil(extract(epoch from se - ss) / 60)::int - case when se - ss > interval '5 hours' then coalesce(s.break_min, 0) else 0 end));   -- 0375
    begin late := least(late, net); early := least(early, net - late); end;
    if a.check_out is not null and a.check_out > se then extra :=$n$);
select pg_temp.p75('attendance_flex', $a$  select coalesce(sum(round(coalesce((r.payload->>'hours')::numeric, 0) * 60)), 0)::int into pm$a$, $n$  late := least(late, full_req, 480); early := least(early, greatest(0, full_req - late));   -- 0375
  select coalesce(sum(round(coalesce((r.payload->>'hours')::numeric, 0) * 60)), 0)::int into pm$n$);
select pg_temp.p75('att_set', $a$  perform public.att_lock_check(p_emp, p_day);$a$, $n$  -- 0375: a closed day of a leave he came back from early: his attendance is recorded first, then the leave is shortened (nothing is paid or taken twice)
  if not (p_in is not null and not exists(select 1 from public.attendance x where x.employee_id = p_emp and x.day = p_day)
          and exists(select 1 from public.requests q where q.employee_id = p_emp and q.kind = 'leave' and q.status = 'approved' and p_day between q.from_date and q.to_date)
          and not exists(select 1 from public.final_settlements f where f.employee_id = p_emp and f.status in ('approved', 'paid'))) then
    perform public.att_lock_check(p_emp, p_day); end if;$n$);
select pg_temp.p75('submit_request', $a$    if nullif(p_payload->>'in', '') is null and nullif(p_payload->>'out', '') is null then raise exception 'اكتب وقت الحضور أو الانصراف'; end if;$a$, $n$    if public.att_day_locked(me, p_from) then raise exception 'يوم % دخل في مسير رواتب معتمد، فلا يُعدّل حضوره بطلب: راجع الموارد البشرية', p_from; end if;   -- 0375
    if nullif(p_payload->>'in', '') is null and nullif(p_payload->>'out', '') is null then raise exception 'اكتب وقت الحضور أو الانصراف'; end if;$n$);
select pg_temp.p75r('att_suspects', $a$     where mv.pt is not null and public.geo_km$a$, $b$> 900$b$, 'a6ee02a2a328b4be7dd0e1c9d9b7466f',
$n$     where mv.pt is not null and public.geo_km(mv.pla, mv.pln, mv.la, mv.ln) > 5 and public.geo_km(mv.pla, mv.pln, mv.la, mv.ln) / greatest(extract(epoch from mv.t - mv.pt) / 3600.0, 0.02)
         > case when public.geo_km(mv.pla, mv.pln, mv.la, mv.ln) > 300 then 900 else 120 end   -- 0375: faster than a road allows; beyond 300 km he may have flown$n$);
select pg_temp.p75('wps_index', $a$m.d >= date_trunc('month', c.created_at)::date) y(x);$a$, $n$(m.d >= date_trunc('month', c.created_at)::date or m.d >= (select min(make_date(z.year, z.month, 1)) from public.payroll_runs z where z.company_id = c.id))) y(x);   -- 0375: also months paid in Waad before the company joined$n$);
select pg_temp.p75('wps_index_sys', $a$m.d >= date_trunc('month', c.created_at)::date$a$, $n$(m.d >= date_trunc('month', c.created_at)::date or m.d >= (select min(make_date(z.year, z.month, 1)) from public.payroll_runs z where z.company_id = c.id))$n$);
select pg_temp.p75('payroll_mark_paid', $a$coalesce(r.pay_date, public.riyadh_today())$a$, $n$least(coalesce(r.pay_date, public.riyadh_today()), public.riyadh_today())$n$);
select pg_temp.p75('employee_360', $a$l.gross + coalesce(l.arrears, 0) gross,$a$, $n$l.gross + coalesce(l.arrears, 0) + coalesce(l.overtime, 0) + coalesce(l.bonus, 0) gross,$n$);
select pg_temp.p75('employee_360', $a$coalesce(l.leave_paid, 0) + coalesce(l.carry_in, 0) deductions$a$, $n$coalesce(l.leave_paid, 0) + coalesce(l.housing_paid, 0) + coalesce(l.carry_in, 0) - coalesce(l.carry_out, 0) deductions$n$);
-- days of open periods recorded with the old limit
do $$
declare x record;
begin
  for x in select a.id from public.attendance a join public.shifts s on s.id = a.shift_id
            where a.late_min > 0 and a.sched_start is not null and a.late_min + a.early_min > least(480, extract(epoch from a.sched_end - a.sched_start) / 60 - case when a.sched_end - a.sched_start > interval '5 hours' then coalesce(s.break_min, 0) else 0 end)
              and not public.att_day_locked(a.employee_id, a.day) and not exists(select 1 from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id where l.employee_id = a.employee_id and r.status <> 'draft' and make_date(r.year, r.month, 1) >= date_trunc('month', a.day)::date) loop
    perform public.att_recalc(x.id);
  end loop;
end $$;
-- E19: a holiday of one branch does not lengthen the complaint period of another branch's worker
create or replace function public.pen_griev_until(p_emp uuid, p_from date) returns date language plpgsql stable security definer set search_path = public as $$
declare d date := p_from; n int := 0;
begin
  if p_from is null then return null; end if;
  while n < 30 loop d := d + 1; if not public.hol_emp(p_emp, d) then n := n + 1; end if; end loop;
  return d;
end $$;
revoke all on function public.pen_griev_until(uuid, date) from public, anon, authenticated;
select pg_temp.p75('pen_grieve', $a$public.pen_grievance_deadline(p.company_id, p.notified_on)$a$, $n$public.pen_griev_until(p.employee_id, p.notified_on)$n$);
select pg_temp.p75('pen_grievance_dates', $a$public.pen_grievance_deadline(p.company_id, p.notified_on)$a$, $n$public.pen_griev_until(p.employee_id, p.notified_on)$n$);
select pg_temp.p75('pen_grievance_dates', $a$public.pen_grievance_deadline(p.company_id, rej)$a$, $n$public.pen_griev_until(p.employee_id, rej)$n$);

/* ================= 9. what to look at before the payroll is approved (E10, E12, E13, E16) ================= */
-- the light part, asked again at the moment of approval: settlements that leave this month to this payroll of people who are not in it (approved like this, nobody pays
-- their days), and what was typed for people of it and is not in their line
create or replace function public.payroll_check_data(p_run uuid, p_lim boolean) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r public.payroll_runs; ms date;
begin
  select * into r from public.payroll_runs where id = p_run; ms := make_date(r.year, r.month, 1);
  if r.status <> 'draft' then return '{"settle_miss": [], "kept": []}'; end if;
  return jsonb_build_object('settle_miss', coalesce((select jsonb_agg(f.employee_id order by e.emp_no) from public.final_settlements f join public.employees e on e.id = f.employee_id
       where f.company_id = r.company_id and f.status <> 'cancelled' and f.end_date >= (ms + interval '1 month')::date and f.end_date < (ms + interval '2 months')::date and e.pay_group_id is not distinct from r.group_id
         and public.fs_prev_missing(f.employee_id, f.end_date, f.data->'left') and (not p_lim or (r.company_id, e.id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_))), '[]'),
    'kept', coalesce((select jsonb_agg(z.j) from (select jsonb_build_object('emp', k.employee_id, 'bonus', sum(k.bonus), 'ot', sum(k.ot), 'ded', sum(k.fines + k.dmg)) j from public.payroll_typed_left k
       where k.company_id = r.company_id and k.month <= ms and exists(select 1 from public.payroll_lines l where l.run_id = p_run and l.employee_id = k.employee_id)
         and (not p_lim or (r.company_id, k.employee_id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_)) group by k.employee_id) z), '[]'));
end $$;
revoke all on function public.payroll_check_data(uuid, boolean) from public, anon, authenticated;
create or replace function public.payroll_check(p_run uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r public.payroll_runs;
begin
  select * into r from public.payroll_runs where id = p_run;
  if not found or not coalesce(public.pay_read_ok(r.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(r.company_id, array['pay']);
  return public.payroll_check_data(p_run, not (r.company_id in (select public.unscoped_cos())));
end $$;
revoke all on function public.payroll_check(uuid) from public, anon; grant execute on function public.payroll_check(uuid) to authenticated;
create or replace function public.payroll_ready(p_run uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r public.payroll_runs; lim boolean; tot int; mine int; me date;
begin
  select * into r from public.payroll_runs where id = p_run;
  if not found or not coalesce(public.pay_read_ok(r.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(r.company_id, array['pay']);
  me := (make_date(r.year, r.month, 1) + interval '1 month - 1 day')::date; lim := not (r.company_id in (select public.unscoped_cos()));
  select count(*), count(*) filter (where not lim or (r.company_id, l.employee_id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_)) into tot, mine from public.payroll_lines l where l.run_id = p_run;
  if lim and mine = 0 then raise exception 'لا أحد من فروعك في هذا المسير' using errcode = '42501'; end if;
  return public.payroll_check_data(p_run, lim) || jsonb_build_object('limited', lim and mine < tot, 'mine', mine, 'all', tot,
    'att_from', r.att_from, 'att_through', (select max(l.att_through) from public.payroll_lines l where l.run_id = p_run), 'att_to', r.att_to,
    'raises', case when r.status = 'draft' then coalesce((select jsonb_agg(e.id order by e.emp_no) from public.payroll_lines l join public.employees e on e.id = l.employee_id
       where l.run_id = p_run and (not lim or (r.company_id, e.id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_))
         and (exists(select 1 from public.salary_history h where h.employee_id = e.id and h.wage_change and h.effective_on < make_date(r.year, r.month, 1) and h.created_at > now() - interval '12 months')
           or exists(select 1 from public.employee_allowances a where a.employee_id = e.id and a.start_on < make_date(r.year, r.month, 1) and a.created_at > now() - interval '12 months'))
         and public.raise_unpaid(e.id)), '[]') else '[]' end,
    'no_iban', coalesce((select jsonb_agg(e.id order by e.emp_no) from public.payroll_lines l join public.employees e on e.id = l.employee_id
       where l.run_id = p_run and l.net > 0 and nullif(btrim(e.iban), '') is null and (not lim or (r.company_id, e.id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_))), '[]'));
end $$;
revoke all on function public.payroll_ready(uuid) from public, anon; grant execute on function public.payroll_ready(uuid) to authenticated;

-- the balance of the safe or the bank in the books, shown beside a payment
create or replace function public.pay_account_left(p_company uuid, p_code text) returns numeric language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','finance']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_code is null or p_code not in ('1110', '1120') then raise exception 'اختر الصندوق أو البنك'; end if;
  if not (p_company in (select public.unscoped_cos())) then return null; end if;   -- limited to branches: the whole company's balance is not his to see
  return public.account_balance(p_company, p_code, public.riyadh_today());
end $$;
revoke all on function public.pay_account_left(uuid, text) from public, anon; grant execute on function public.pay_account_left(uuid, text) to authenticated;

/* ================= 10. settlements approved before this: the loans they took back ================= */
do $$
declare f record; q record; rm numeric; t numeric;
begin
  for f in select * from public.final_settlements s where s.status in ('approved', 'paid') and not s.data ? 'takes' and coalesce((s.data->>'advance')::numeric, 0) > 0
             and not exists(select 1 from public.settlement_takes k where k.settlement_id = s.id) loop
    rm := (f.data->>'advance')::numeric;
    for q in select r.id, public.advance_remaining(r.id) due from public.requests r where r.employee_id = f.employee_id and r.kind = 'advance' and r.status = 'approved' order by r.created_at, r.id loop
      t := least(rm, q.due); if t > 0 then insert into public.settlement_takes values (f.id, f.company_id, f.employee_id, 'advance', q.id, t); rm := rm - t; end if;
    end loop;
  end loop;
end $$;
