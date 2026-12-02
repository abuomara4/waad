-- 0179 — two Labor Law payment rules (official consolidated text, laws.boe.gov.sa):
--  1. Art. 109(1): annual leave is «بأجر يدفع مقدمًا» — the wage of the leave days is paid before the leave starts.
--     HR asks for it on an approved annual leave (leave_advance_create), finance pays it (leave_advance_pay: Dr 1500 «سلف الموظفين» /
--     Cr cash or bank, journal source 'advance'). The payroll of each month that covers leave days takes back what was already paid
--     (payroll_lines.leave_paid, never below a zero net: the rest waits for the next payroll), so nothing is paid twice; the
--     payroll entry credits 1500 with it. An advance not yet taken by an approved payroll can be returned (leave_advance_refund).
--  2. Art. 90(1-a): «العمال باليومية: تصرف أجورهم مرة كل أسبوع على الأقل». employees.pay_basis = 'daily' + daily_rate; such workers
--     leave the monthly payroll and are paid by a weekly wage sheet (wage_weeks): days from attendance (or entered by HR) × the daily
--     rate + overtime (Art. 107: the hour's wage + 50%) − deductions; approval posts Dr 5200 (cost centre) / Cr 2300, payment
--     Dr 2300 / Cr cash or bank (sources 'payroll' / 'payroll_pay', so the payroll permission guards them as it does monthly pay).

-- ================= 1. advance annual-leave pay =================
create table if not exists public.leave_advances (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  request_id uuid not null unique references public.requests(id) on delete cascade,
  from_date date not null,
  to_date date not null,
  days int not null check (days > 0),
  daily numeric(12,2) not null check (daily >= 0),
  amount numeric(12,2) not null check (amount >= 0),
  status text not null default 'pending' check (status in ('pending','paid','refunded','cancelled')),
  paid_from text,
  entry_id uuid references public.journal_entries(id) on delete set null,
  refund_entry_id uuid references public.journal_entries(id) on delete set null,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  paid_by uuid, paid_at timestamptz
);
create index if not exists leave_advances_company_id_fk on public.leave_advances(company_id);
create index if not exists leave_advances_employee_id_fk on public.leave_advances(employee_id);
create index if not exists leave_advances_entry_id_fk on public.leave_advances(entry_id);
create index if not exists leave_advances_refund_entry_id_fk on public.leave_advances(refund_entry_id);
alter table public.leave_advances enable row level security;
drop policy if exists la_read on public.leave_advances;
create policy la_read on public.leave_advances for select using (public.emp_branch_ok(company_id, employee_id) and (
  public.has_role(company_id, array['owner','admin','hr','finance']) or public.fin_can(company_id, 'hr_pay') or employee_id = public.my_employee(company_id)));
grant select on public.leave_advances to authenticated;

-- what each payroll took back from each advance (rebuilt by every recalculation of a draft line)
create table if not exists public.leave_advance_takes (
  run_id uuid not null references public.payroll_runs(id) on delete cascade,
  advance_id uuid not null references public.leave_advances(id) on delete cascade,
  amount numeric(12,2) not null check (amount > 0),
  primary key (run_id, advance_id)
);
create index if not exists leave_advance_takes_advance_id_fk on public.leave_advance_takes(advance_id);
alter table public.leave_advance_takes enable row level security;
drop policy if exists lat_read on public.leave_advance_takes;
create policy lat_read on public.leave_advance_takes for select using (exists(select 1 from public.leave_advances a where a.id = advance_id));
grant select on public.leave_advance_takes to authenticated;

alter table public.payroll_lines add column if not exists leave_paid numeric(12,2) not null default 0;

-- taken back by approved payrolls
create or replace function public.leave_advance_taken(p_adv uuid) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sum(t.amount), 0) from public.leave_advance_takes t join public.payroll_runs r on r.id = t.run_id where t.advance_id = p_adv and r.status <> 'draft'
$$;
revoke all on function public.leave_advance_taken(uuid) from public, anon, authenticated;

create or replace function public.leave_advance_create(p_request uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare q public.requests; e public.employees; wm record; d int; v_daily numeric; nid uuid;
begin
  select * into q from public.requests where id = p_request;
  if not found or not (public.has_role(q.company_id, array['owner','admin','hr']) or public.fin_can(q.company_id, 'hr_pay')) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not public.emp_branch_ok(q.company_id, q.employee_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if q.kind <> 'leave' or q.sub <> 'annual' then raise exception 'يُصرف الأجر مقدما للإجازة السنوية فقط (م109)'; end if;
  if q.status <> 'approved' then raise exception 'اعتمد الإجازة أولا'; end if;
  if exists(select 1 from public.leave_advances where request_id = p_request) then raise exception 'سبق طلب صرف أجر هذه الإجازة'; end if;
  select * into e from public.employees where id = q.employee_id;
  if coalesce(e.pay_basis, 'monthly') = 'daily' then raise exception 'عامل اليومية يُصرف أجره أسبوعيا'; end if;
  d := q.to_date - q.from_date + 1;
  -- the daily wage (gross ÷ 30, as the payroll counts a day) in force at the start of the leave
  select * into wm from public.wage_month(e.id, date_trunc('month', q.from_date)::date, (date_trunc('month', q.from_date) + interval '1 month - 1 day')::date);
  v_daily := round(coalesce(wm.rate_gross, public.gross_wage(e)) / 30, 2);
  insert into public.leave_advances(company_id, employee_id, request_id, from_date, to_date, days, daily, amount)
  values (q.company_id, q.employee_id, q.id, q.from_date, q.to_date, d, v_daily, round(v_daily * d, 2)) returning id into nid;
  return nid;
end $$;

create or replace function public.leave_advance_pay(p_id uuid, p_account text default '1120') returns uuid
language plpgsql security definer set search_path = public as $$
declare a public.leave_advances; je uuid; nm text;
begin
  select * into a from public.leave_advances where id = p_id for update;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.require_role(a.company_id, array['owner','finance']);
  if a.status <> 'pending' then raise exception 'سبق صرفه أو إلغاؤه'; end if;
  if p_account not in ('1110','1120') then raise exception 'اختر الصندوق أو البنك'; end if;
  if (select status from public.requests where id = a.request_id) <> 'approved' then raise exception 'الإجازة لم تعد معتمدة'; end if;
  select full_name into nm from public.employees where id = a.employee_id;
  je := public.post_journal(a.company_id, public.riyadh_today(), 'أجر إجازة مدفوع مقدما (م109) — ' || nm, 'advance', a.id,
    jsonb_build_array(jsonb_build_object('a','1500','d',a.amount), jsonb_build_object('a',p_account,'c',a.amount)));
  update public.leave_advances set status = 'paid', paid_from = p_account, entry_id = je, paid_by = auth.uid(), paid_at = now() where id = p_id;
  -- draft payrolls that cover the leave take it back at once
  perform public.payroll_line_recalc(l.run_id, l.employee_id) from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id
   where l.employee_id = a.employee_id and r.status = 'draft';
  return je;
end $$;

create or replace function public.leave_advance_cancel(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a public.leave_advances;
begin
  select * into a from public.leave_advances where id = p_id for update;
  if not found or not (public.has_role(a.company_id, array['owner','admin','hr','finance']) or public.fin_can(a.company_id, 'hr_pay')) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if a.status <> 'pending' then raise exception 'لا يُلغى إلا طلب لم يُصرف — المصروف يُسترد'; end if;
  update public.leave_advances set status = 'cancelled' where id = p_id;
end $$;

create or replace function public.leave_advance_refund(p_id uuid, p_account text default '1120') returns uuid
language plpgsql security definer set search_path = public as $$
declare a public.leave_advances; je uuid; nm text;
begin
  select * into a from public.leave_advances where id = p_id for update;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.require_role(a.company_id, array['owner','finance']);
  if a.status <> 'paid' then raise exception 'يُسترد المصروف فقط'; end if;
  if p_account not in ('1110','1120') then raise exception 'اختر الصندوق أو البنك'; end if;
  if public.leave_advance_taken(a.id) > 0 then raise exception 'استرد مسير معتمد جزءا منه — لا يمكن استرداده الآن'; end if;
  select full_name into nm from public.employees where id = a.employee_id;
  je := public.post_journal(a.company_id, public.riyadh_today(), 'استرداد أجر إجازة مدفوع مقدما — ' || nm, 'advance', a.id,
    jsonb_build_array(jsonb_build_object('a',p_account,'d',a.amount), jsonb_build_object('a','1500','c',a.amount)), a.entry_id);
  update public.leave_advances set status = 'refunded', refund_entry_id = je where id = p_id;
  delete from public.leave_advance_takes where advance_id = p_id;
  perform public.payroll_line_recalc(l.run_id, l.employee_id) from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id
   where l.employee_id = a.employee_id and r.status = 'draft';
  return je;
end $$;

-- approved annual leaves starting from 30 days ago, with their advance (if any): HR's list
create or replace function public.leave_advances_list(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.has_role(p_company, array['owner','admin','hr','finance']) or public.fin_can(p_company, 'hr_pay')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(x order by x->>'from') from (
    select jsonb_build_object('request', q.id, 'emp', e.id, 'name', e.full_name, 'emp_no', e.emp_no, 'from', q.from_date, 'to', q.to_date,
      'days', q.to_date - q.from_date + 1, 'asked', coalesce((q.payload->>'adv')::boolean, false), 'abroad', coalesce((q.payload->>'abroad')::boolean, false),
      'adv', a.id, 'status', a.status, 'amount', a.amount, 'daily', a.daily, 'paid_at', a.paid_at, 'taken', case when a.id is null then 0 else public.leave_advance_taken(a.id) end,
      'est', round(public.gross_wage(e) / 30, 2) * (q.to_date - q.from_date + 1)) x
    from public.requests q join public.employees e on e.id = q.employee_id
    left join public.leave_advances a on a.request_id = q.id
    where q.company_id = p_company and q.kind = 'leave' and q.sub = 'annual' and q.status = 'approved'
      and coalesce(e.pay_basis, 'monthly') <> 'daily' and public.emp_branch_ok(p_company, e.id)
      and (q.to_date >= public.riyadh_today() - 30 or a.status = 'paid')) s), '[]'::jsonb);
end $$;

-- ================= 2. weekly pay for daily workers =================
alter table public.employees add column if not exists pay_basis text not null default 'monthly';
alter table public.employees drop constraint if exists employees_pay_basis_check;
alter table public.employees add constraint employees_pay_basis_check check (pay_basis in ('monthly','daily'));
alter table public.employees add column if not exists daily_rate numeric(12,2) check (daily_rate is null or daily_rate >= 0);

create table if not exists public.wage_weeks (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  week_start date not null,
  week_end date not null,
  status text not null default 'draft' check (status in ('draft','approved','paid')),
  approved_by uuid, approved_at timestamptz, entry_id uuid references public.journal_entries(id) on delete set null,
  paid_at timestamptz, pay_entry_id uuid references public.journal_entries(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (company_id, week_start)
);
create index if not exists wage_weeks_entry_id_fk on public.wage_weeks(entry_id);
create index if not exists wage_weeks_pay_entry_id_fk on public.wage_weeks(pay_entry_id);
create table if not exists public.wage_week_lines (
  week_id uuid not null references public.wage_weeks(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  att_days int not null default 0,
  days numeric(4,1) not null default 0 check (days >= 0 and days <= 7),
  rate numeric(12,2) not null default 0,
  ot_hours numeric(6,2) not null default 0 check (ot_hours >= 0),
  overtime numeric(12,2) not null default 0,
  deductions numeric(12,2) not null default 0 check (deductions >= 0),
  note text,
  gross numeric(12,2) not null default 0,
  net numeric(12,2) not null default 0,
  primary key (week_id, employee_id)
);
create index if not exists wage_week_lines_company_id_fk on public.wage_week_lines(company_id);
create index if not exists wage_week_lines_employee_id_fk on public.wage_week_lines(employee_id);
alter table public.wage_weeks enable row level security;
alter table public.wage_week_lines enable row level security;
drop policy if exists ww_read on public.wage_weeks;
create policy ww_read on public.wage_weeks for select using (public.has_role(company_id, array['owner','admin','hr','finance']) or public.fin_can(company_id, 'hr_pay'));
drop policy if exists wwl_read on public.wage_week_lines;
create policy wwl_read on public.wage_week_lines for select using (public.emp_branch_ok(company_id, employee_id) and (
  public.has_role(company_id, array['owner','admin','hr','finance']) or public.fin_can(company_id, 'hr_pay')
  or (employee_id = public.my_employee(company_id) and exists(select 1 from public.wage_weeks w where w.id = week_id and w.status <> 'draft'))));
grant select on public.wage_weeks, public.wage_week_lines to authenticated;

create or replace function public.wage_line_calc(p_week uuid, p_emp uuid) returns void
language sql security definer set search_path = public as $$
  update public.wage_week_lines set
    overtime = round(rate / 8 * 1.5 * ot_hours, 2),                 -- Art. 107: the hour's wage + 50% (a daily worker's rate is his basic wage)
    gross = round(rate * days, 2) + round(rate / 8 * 1.5 * ot_hours, 2),
    net = greatest(0, round(rate * days, 2) + round(rate / 8 * 1.5 * ot_hours, 2) - deductions)
  where week_id = p_week and employee_id = p_emp
$$;
revoke all on function public.wage_line_calc(uuid, uuid) from public, anon, authenticated;

-- HR prepares the week (Sunday–Saturday): every daily worker in service; days = attendance days unless HR changed them
create or replace function public.wage_week_prepare(p_company uuid, p_start date) returns uuid
language plpgsql security definer set search_path = public as $$
declare wid uuid; we date := p_start + 6; w public.wage_weeks; e record; ad int;
begin
  if not (public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_pay')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if extract(dow from p_start) <> 0 then raise exception 'يبدأ الأسبوع يوم الأحد'; end if;
  if p_start > public.riyadh_today() then raise exception 'لا يُعد مسير أسبوع لم يبدأ'; end if;
  select * into w from public.wage_weeks where company_id = p_company and week_start = p_start;
  if found and w.status <> 'draft' then raise exception 'مسير الأسبوع معتمد ولا يمكن تعديله'; end if;
  if not found then insert into public.wage_weeks(company_id, week_start, week_end) values (p_company, p_start, we) returning id into wid; else wid := w.id; end if;
  delete from public.wage_week_lines l where l.week_id = wid and not exists(select 1 from public.employees x where x.id = l.employee_id and x.pay_basis = 'daily'
    and x.hire_date <= we and (x.end_date is null or x.end_date >= p_start));
  for e in select * from public.employees where company_id = p_company and pay_basis = 'daily' and hire_date <= we and (end_date is null or end_date >= p_start)
             and public.emp_branch_ok(p_company, id) loop
    select count(distinct day) into ad from public.attendance where employee_id = e.id and day between greatest(p_start, e.hire_date) and least(we, coalesce(e.end_date, we)) and check_in is not null;
    insert into public.wage_week_lines(week_id, company_id, employee_id, att_days, days, rate)
    values (wid, p_company, e.id, ad, ad, coalesce(e.daily_rate, 0))
    on conflict (week_id, employee_id) do update set att_days = excluded.att_days, rate = excluded.rate,
      days = case when wage_week_lines.days = wage_week_lines.att_days then excluded.att_days else wage_week_lines.days end;   -- HR's own figure is kept
    perform public.wage_line_calc(wid, e.id);
  end loop;
  return wid;
end $$;

create or replace function public.wage_week_set_line(p_week uuid, p_emp uuid, p_days numeric, p_ot numeric, p_deductions numeric, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare w public.wage_weeks; l public.wage_week_lines;
begin
  select * into w from public.wage_weeks where id = p_week;
  if not found or not (public.has_role(w.company_id, array['owner','admin','hr']) or public.fin_can(w.company_id, 'hr_pay')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if w.status <> 'draft' then raise exception 'مسير الأسبوع معتمد ولا يمكن تعديله'; end if;
  select * into l from public.wage_week_lines where week_id = p_week and employee_id = p_emp;
  if not found then raise exception 'العامل ليس في مسير هذا الأسبوع'; end if;
  if p_days < 0 or p_days > 7 or coalesce(p_ot, 0) < 0 or coalesce(p_deductions, 0) < 0 then raise exception 'قيمة غير صحيحة'; end if;
  -- Art. 92/93: deductions from a worker's wage stay within half of what he earned
  if coalesce(p_deductions, 0) > round((l.rate * p_days + l.rate / 8 * 1.5 * coalesce(p_ot, 0)) * 0.5, 2) then raise exception 'الحسميات لا تتجاوز نصف الأجر المستحق (م93)'; end if;
  update public.wage_week_lines set days = p_days, ot_hours = coalesce(p_ot, 0), deductions = coalesce(p_deductions, 0), note = nullif(btrim(coalesce(p_note, '')), '')
   where week_id = p_week and employee_id = p_emp;
  perform public.wage_line_calc(p_week, p_emp);
end $$;

create or replace function public.wage_week_approve(p_week uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare w public.wage_weeks; t record; exl jsonb; je uuid;
begin
  select * into w from public.wage_weeks where id = p_week for update;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.require_role(w.company_id, array['owner','finance']);
  if w.status <> 'draft' then raise exception 'مسير الأسبوع معتمد مسبقا'; end if;
  select coalesce(sum(gross), 0) g, coalesce(sum(deductions), 0) d, coalesce(sum(net), 0) n, count(*) filter (where gross > 0) c into t from public.wage_week_lines where week_id = p_week;
  if t.c = 0 then raise exception 'لا أجور في هذا الأسبوع'; end if;
  insert into public.accounts(company_id, code, name, type, parent_code, is_header)
  values (w.company_id, '2450', 'غرامات العاملين — لصالح العمال (م73)', 'liab', '2000', false) on conflict do nothing;
  select coalesce(jsonb_agg(jsonb_build_object('a','5200','d', s, 'cc', cc)), '[]'::jsonb) into exl from (
    select sum(l.gross) s, e.cost_center_id cc from public.wage_week_lines l join public.employees e on e.id = l.employee_id where l.week_id = p_week group by e.cost_center_id) q;
  je := public.post_journal(w.company_id, w.week_end, 'أجور عمال اليومية ' || to_char(w.week_start, 'YYYY-MM-DD') || ' – ' || to_char(w.week_end, 'YYYY-MM-DD'), 'payroll', w.id,
    exl || jsonb_build_array(jsonb_build_object('a','2450','c',t.d), jsonb_build_object('a','2300','c',t.n)));
  update public.wage_weeks set status = 'approved', approved_by = auth.uid(), approved_at = now(), entry_id = je where id = p_week;
  return je;
end $$;

create or replace function public.wage_week_mark_paid(p_week uuid, p_account text default '1120') returns uuid
language plpgsql security definer set search_path = public as $$
declare w public.wage_weeks; n numeric; je uuid;
begin
  select * into w from public.wage_weeks where id = p_week for update;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.require_role(w.company_id, array['owner','finance']);
  if w.status <> 'approved' then raise exception 'اعتمد مسير الأسبوع قبل الصرف'; end if;
  if p_account not in ('1110','1120') then raise exception 'اختر الصندوق أو البنك'; end if;
  select coalesce(sum(net), 0) into n from public.wage_week_lines where week_id = p_week;
  je := public.post_journal(w.company_id, public.riyadh_today(), 'صرف أجور عمال اليومية ' || to_char(w.week_start, 'YYYY-MM-DD'), 'payroll_pay', w.id,
    jsonb_build_array(jsonb_build_object('a','2300','d',n), jsonb_build_object('a',p_account,'c',n)));
  update public.wage_weeks set status = 'paid', paid_at = now(), pay_entry_id = je where id = p_week;
  return je;
end $$;

-- the monthly payroll leaves daily workers out (they are paid weekly)
create or replace function public.payroll_prepare(p_company uuid, p_year int, p_month int, p_pay_date date default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare rid uuid; ms date := make_date(p_year, p_month, 1); me date := (make_date(p_year, p_month, 1) + interval '1 month - 1 day')::date; e record; ps date; pe date;
begin
  perform public.require_role(p_company, array['hr','admin','owner']);
  select id into rid from public.payroll_runs where company_id = p_company and year = p_year and month = p_month;
  if rid is null then
    insert into public.payroll_runs(company_id, year, month, pay_date) values (p_company, p_year, p_month, p_pay_date) returning id into rid;
  elsif (select status from public.payroll_runs where id = rid) <> 'draft' then
    raise exception 'المسير معتمد ولا يمكن تعديله';
  end if;
  select x.ps, least(x.pe, me) into ps, pe from public.payroll_period(p_company, p_year, p_month) x;
  update public.payroll_runs set att_from = ps, att_to = pe where id = rid;   -- shown on the draft; recomputed on every preparation
  delete from public.payroll_lines pl where pl.run_id = rid and not exists(
    select 1 from public.employees x where x.id = pl.employee_id and x.hire_date <= pe and (x.end_date is null or x.end_date >= ms) and x.pay_basis = 'monthly');
  for e in select id from public.employees where company_id = p_company and hire_date <= pe and (end_date is null or end_date >= ms) and pay_basis = 'monthly' loop
    insert into public.payroll_lines(run_id, employee_id, basic, housing, transport, gross, net) values (rid, e.id, 0,0,0,0,0) on conflict do nothing;
    insert into public.advance_deductions(run_id, request_id, amount)
    select rid, q.id, least(public.advance_remaining(q.id), round(q.amount / greatest(coalesce((q.payload->>'inst')::int,1),1), 2))
    from public.requests q
    where q.employee_id = e.id and q.kind = 'advance' and q.status = 'approved' and public.advance_remaining(q.id) > 0
      and not exists(select 1 from public.advance_deductions x where x.run_id = rid and x.request_id = q.id)
    on conflict do nothing;
    perform public.payroll_line_recalc(rid, e.id);
  end loop;
  return rid;
end $$;

-- ================= the payroll line (0032) + the leave wage already paid in advance =================
create or replace function public.payroll_line_recalc(p_run uuid, p_emp uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; e public.employees; ms date; me date; ab numeric; l public.payroll_lines; g numeric; gp numeric; sk record; adv_sched numeric; room numeric;
        am record; deduct_late boolean; cap numeric; pen record; take numeric; pen_total numeric := 0; wm record; pp record; vps date; vpe date;
        pms date; pme date; pr public.payroll_runs; arr numeric := 0; arr_days int := 0; wp record; gnew boolean; ge numeric := 0; gr numeric := 0;
        la record; lroom numeric; ltot numeric := 0;
begin
  select * into r from public.payroll_runs where id = p_run;
  select * into e from public.employees where id = p_emp;
  select * into l from public.payroll_lines where run_id = p_run and employee_id = p_emp;
  select att_deduct_late into deduct_late from public.companies where id = r.company_id;
  ms := make_date(r.year, r.month, 1); me := (ms + interval '1 month - 1 day')::date;
  select * into pp from public.payroll_period(r.company_id, r.year, r.month);
  vps := pp.ps;                                                    -- attendance / leave period of this payroll
  vpe := case when e.end_date between ms and me then me else least(pp.pe, me) end;   -- a leaver's last payroll runs to the last day
  select * into wm from public.wage_month(p_emp, ms, me);
  g := wm.rate_gross;                                              -- daily rates: the wage in force on the last day worked
  gp := wm.basic + wm.housing + wm.transport + wm.allowances;     -- what is earned this month (Art. 2: allowances are wage)
  -- previous month's days of someone who was not in last month's (closed) payroll: a joiner after the cutoff
  pms := (ms - interval '1 month')::date; pme := ms - 1;
  select * into pr from public.payroll_runs where company_id = r.company_id and year = extract(year from pms)::int and month = extract(month from pms)::int;
  if e.hire_date between pms and pme and pr.id is not null and pr.status <> 'draft'
     and not exists(select 1 from public.payroll_lines x where x.run_id = pr.id and x.employee_id = p_emp) then
    select * into wp from public.wage_month(p_emp, pms, pme);
    arr := wp.basic + wp.housing + wp.transport + wp.allowances; arr_days := wp.days;
  end if;
  -- GOSI by the days worked in the month (since Feb 2022), plus the previous month's days paid as dues
  gnew := public.gosi_is_new(e.gosi_new, e.hire_date);
  ge := round(public.gosi_employee(e.is_saudi, wm.rate_basic, wm.rate_housing, gnew, me) * wm.days / 30.0, 2);
  gr := round(public.gosi_employer(e.is_saudi, wm.rate_basic, wm.rate_housing, gnew, me) * wm.days / 30.0, 2);
  if arr_days > 0 then
    ge := ge + round(public.gosi_employee(e.is_saudi, wp.rate_basic, wp.rate_housing, gnew, pme) * arr_days / 30.0, 2);
    gr := gr + round(public.gosi_employer(e.is_saudi, wp.rate_basic, wp.rate_housing, gnew, pme) * arr_days / 30.0, 2);
  end if;
  select coalesce(sum(greatest(0, least(to_date, vpe, coalesce(e.end_date, vpe)) - greatest(from_date, vps, e.hire_date) + 1)), 0) into ab
  from public.requests where employee_id = p_emp and kind = 'leave' and sub = 'unpaid' and status = 'approved' and from_date <= vpe and to_date >= vps;
  select * into sk from public.sick_deduction(p_emp, vps, vpe, g / 30);
  select * into am from public.att_month(p_emp, vps, vpe);
  update public.payroll_lines set
    basic = wm.basic, housing = wm.housing, transport = wm.transport, allowances = wm.allowances, gross = gp, paid_days = wm.days,
    arrears = arr, arrears_days = arr_days,
    gosi = ge, employer_gosi = gr,
    absence_days = ab, absence = round(g / 30 * ab, 2),
    sick_days = sk.days, sick_deduction = sk.amount,
    att_absent_days = am.absent_days, att_absence = round(g / 30 * am.absent_days, 2),
    late_min = am.late_min, late_deduction = case when deduct_late then round(g / 30 / 8 / 60 * am.late_min, 2) else 0 end,
    att_ot_hours = round(am.ot_min / 60.0, 2),
    overtime = round((g / 30 / 8 + 0.5 * wm.rate_basic / 30 / 8) * (l.overtime_hours + round(am.ot_min / 60.0, 2)), 2)  -- Art. 107
  where run_id = p_run and employee_id = p_emp;
  select * into l from public.payroll_lines where run_id = p_run and employee_id = p_emp;
  gp := gp + arr;                                                  -- the caps below apply to all the wage due in this payroll
  delete from public.penalty_deductions d using public.penalties p where d.run_id = p_run and p.id = d.penalty_id and p.employee_id = p_emp;
  cap := greatest(0, least(round(g / 30 * 5, 2) - l.deductions, round(gp * 0.5, 2) - l.gosi - l.deductions - l.damages));
  for pen in select p.id, p.fine - coalesce((select sum(x.amount) from public.penalty_deductions x join public.payroll_runs rr on rr.id = x.run_id
                                                 where x.penalty_id = p.id and rr.status = 'approved'), 0) due
               from public.penalties p where p.employee_id = p_emp and p.status = 'applied' and p.fine > 0 and p.notified_on <= me
               order by p.notified_on, p.created_at loop
    exit when cap <= 0;
    take := least(pen.due, cap);
    if take > 0 then insert into public.penalty_deductions(run_id, penalty_id, amount) values (p_run, pen.id, take); cap := cap - take; pen_total := pen_total + take; end if;
  end loop;
  update public.payroll_lines set penalty_fine = pen_total where run_id = p_run and employee_id = p_emp;
  select coalesce(sum(d.amount),0) into adv_sched from public.advance_deductions d join public.requests q on q.id = d.request_id
   where d.run_id = p_run and q.employee_id = p_emp;
  room := greatest(0, round(gp * 0.5, 2) - l.gosi - l.deductions - l.damages - pen_total);
  update public.payroll_lines set advance = least(adv_sched, round(gp * 0.10, 2), room) where run_id = p_run and employee_id = p_emp;
  if adv_sched > least(adv_sched, round(gp * 0.10, 2), room) then
    with x as (select d.request_id, d.amount, sum(d.amount) over (order by d.request_id) running from public.advance_deductions d
               join public.requests q on q.id = d.request_id where d.run_id = p_run and q.employee_id = p_emp)
    update public.advance_deductions ad set amount = greatest(0, least(x.amount, least(adv_sched, round(gp * 0.10, 2), room) - (x.running - x.amount)))
      from x where ad.run_id = p_run and ad.request_id = x.request_id;
    delete from public.advance_deductions where run_id = p_run and amount <= 0;
  end if;
  -- Art. 109: the wage of leave days up to the end of this payroll's period that was already paid before the leave is taken back here
  -- (it is the same wage paid early, not a deduction, so the Art. 92/93 caps do not apply); never below a zero net — the rest waits
  if r.status <> 'draft' then ltot := coalesce(l.leave_paid, 0);   -- an approved payroll keeps what it took
  else
    delete from public.leave_advance_takes t using public.leave_advances a where t.run_id = p_run and a.id = t.advance_id and a.employee_id = p_emp;
    select gross + arrears + overtime + bonus - gosi - absence - att_absence - late_deduction - sick_deduction - deductions - penalty_fine - damages - advance
      into lroom from public.payroll_lines where run_id = p_run and employee_id = p_emp;
    lroom := greatest(0, lroom);
    for la in select a.id, (case when a.to_date <= vpe then a.amount else least(a.amount, round(a.daily * (vpe - a.from_date + 1), 2)) end) - public.leave_advance_taken(a.id) due
                from public.leave_advances a where a.employee_id = p_emp and a.status = 'paid' and a.from_date <= vpe order by a.from_date, a.created_at loop
      exit when lroom <= 0;
      take := least(la.due, lroom);
      if take > 0 then insert into public.leave_advance_takes(run_id, advance_id, amount) values (p_run, la.id, take); lroom := lroom - take; ltot := ltot + take; end if;
    end loop;
  end if;
  update public.payroll_lines set leave_paid = ltot,
    net = gross + arrears + overtime + bonus - gosi - absence - att_absence - late_deduction - sick_deduction - deductions - penalty_fine - damages - advance - ltot
   where run_id = p_run and employee_id = p_emp;
end $$;

-- ================= the payroll entry (0047) + Cr 1500 for the leave wage paid in advance =================
create or replace function public.payroll_approve(p_run uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; t record; me date; je uuid; pp record; exl jsonb;
begin
  select * into r from public.payroll_runs where id = p_run for update;
  perform public.require_role(r.company_id, array['owner','finance']);
  if r.status <> 'draft' then raise exception 'المسير معتمد مسبقاً'; end if;
  select coalesce(sum(gross + arrears + overtime + bonus - absence - att_absence - late_deduction - sick_deduction - damages),0) ex, coalesce(sum(gosi),0) g, coalesce(sum(employer_gosi),0) eg,
         coalesce(sum(advance + leave_paid),0) adv, coalesce(sum(net),0) n, coalesce(sum(deductions + penalty_fine),0) fines, count(*) c
    into t from public.payroll_lines where run_id = p_run;
  if t.c = 0 then raise exception 'المسير فارغ'; end if;
  insert into public.accounts(company_id, code, name, type, parent_code, is_header)
  values (r.company_id, '2450', 'غرامات العاملين — لصالح العمال (م73)', 'liab', '2000', false) on conflict do nothing;
  -- salary and employer-GOSI expense split by each employee's cost center
  select coalesce(jsonb_agg(x), '[]'::jsonb) into exl from (
    select jsonb_build_object('a','5200','d', sum(l.gross + l.arrears + l.overtime + l.bonus - l.absence - l.att_absence - l.late_deduction - l.sick_deduction - l.damages), 'cc', e.cost_center_id) x
      from public.payroll_lines l join public.employees e on e.id = l.employee_id where l.run_id = p_run group by e.cost_center_id
    union all
    select jsonb_build_object('a','5210','d', sum(l.employer_gosi), 'cc', e.cost_center_id)
      from public.payroll_lines l join public.employees e on e.id = l.employee_id where l.run_id = p_run group by e.cost_center_id) q;
  me := (make_date(r.year, r.month, 1) + interval '1 month - 1 day')::date;
  je := public.post_journal(r.company_id, me, 'استحقاق رواتب ' || lpad(r.month::text,2,'0') || '/' || r.year, 'payroll', r.id,
    exl || jsonb_build_array(jsonb_build_object('a','2400','c',t.g + t.eg), jsonb_build_object('a','1500','c',t.adv),
                      jsonb_build_object('a','2450','c',t.fines), jsonb_build_object('a','2300','c',t.n)));
  select * into pp from public.payroll_period(r.company_id, r.year, r.month);
  update public.payroll_runs set status = 'approved', approved_by = auth.uid(), approved_at = now(), att_from = pp.ps, att_to = least(pp.pe, me) where id = p_run;
  return je;
end $$;

-- leave advances paid then refunded or cancelled never block a cancellation; a PAID advance blocks rejecting / revoking the leave
create or replace function public.leave_advance_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if old.status = 'approved' and new.status <> 'approved' and exists(select 1 from public.leave_advances where request_id = new.id and status = 'paid') then
    raise exception 'صُرف أجر هذه الإجازة مقدما — استرده أولا'; end if;
  if old.status = 'approved' and new.status <> 'approved' then update public.leave_advances set status = 'cancelled' where request_id = new.id and status = 'pending'; end if;
  return new;
end $$;
revoke all on function public.leave_advance_guard() from public, anon, authenticated;
drop trigger if exists requests_leave_advance_guard on public.requests;
create trigger requests_leave_advance_guard before update of status on public.requests for each row when (old.kind = 'leave') execute function public.leave_advance_guard();

grant execute on function public.leave_advance_create(uuid), public.leave_advance_pay(uuid, text), public.leave_advance_cancel(uuid),
  public.leave_advance_refund(uuid, text), public.leave_advances_list(uuid), public.wage_week_prepare(uuid, date),
  public.wage_week_set_line(uuid, uuid, numeric, numeric, numeric, text), public.wage_week_approve(uuid), public.wage_week_mark_paid(uuid, text) to authenticated;
revoke all on function public.leave_advance_create(uuid), public.leave_advance_pay(uuid, text), public.leave_advance_cancel(uuid),
  public.leave_advance_refund(uuid, text), public.leave_advances_list(uuid), public.wage_week_prepare(uuid, date),
  public.wage_week_set_line(uuid, uuid, numeric, numeric, numeric, text), public.wage_week_approve(uuid), public.wage_week_mark_paid(uuid, text) from public, anon;
notify pgrst, 'reload schema';
