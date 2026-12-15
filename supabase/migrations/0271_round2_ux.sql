-- 0271: review round 2, screens and speed (2026-12-15).
--
-- 1. Lists read «newest first» for one company: #/sales and #/purchases ask «company_id = X order by date desc, no desc limit 300»;
--    with 100,000 invoices that was a sequential scan and a sort (81 ms) and an index scan with the index below (9 ms). The same for
--    the payments, sales orders and purchase orders lists (journal_entries already has (company_id, date), 0003).
create index if not exists sales_invoices_co_date on public.sales_invoices(company_id, date desc, no desc);
create index if not exists purchase_bills_co_date on public.purchase_bills(company_id, date desc, no desc);
create index if not exists payments_co_date on public.payments(company_id, date desc);
create index if not exists sales_orders_co_date on public.sales_orders(company_id, date desc);
create index if not exists purchase_orders_co_date on public.purchase_orders(company_id, date desc);

-- 2. Preparing a payroll for a big company: 5,005 employees took 11 s in one call (payroll_line_recalc ~2 ms per employee, 0221),
--    longer than the request time limit Supabase gives signed-in users (8 s). payroll_prepare now calculates at most 400 lines itself (~5 ms each locally)
--    and marks the rest «calc_pending»; the screen calls payroll_prepare_continue for the next 400 until none is left, with a progress
--    line. Same rules and the same figures: each line is still payroll_line_recalc. A run with lines not yet calculated cannot be
--    signed or approved (payroll_calc_guard).
alter table public.payroll_lines add column if not exists calc_pending boolean not null default false;

CREATE OR REPLACE FUNCTION public.payroll_prepare(p_company uuid, p_year integer, p_month integer, p_pay_date date DEFAULT NULL::date)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare rid uuid; ms date := make_date(p_year, p_month, 1); me date := (make_date(p_year, p_month, 1) + interval '1 month - 1 day')::date; e record; ps date; pe date;
begin
  if not (public.has_role(p_company, array['hr','admin','owner']) or public.fin_can(p_company, 'hr_pay_prep')) then
    raise exception 'غير مصرح: إعداد المسير للموارد البشرية أو لمن فوّضه مديرها' using errcode = '42501'; end if;
  select id into rid from public.payroll_runs where company_id = p_company and year = p_year and month = p_month;
  if rid is null then
    insert into public.payroll_runs(company_id, year, month, pay_date) values (p_company, p_year, p_month, p_pay_date) returning id into rid;
  elsif (select status from public.payroll_runs where id = rid for update) <> 'draft' then
    raise exception 'المسير معتمد ولا يمكن تعديله';
  end if;
  select x.ps, least(x.pe, me) into ps, pe from public.payroll_period(p_company, p_year, p_month) x;
  update public.payroll_runs set att_from = ps, att_to = pe where id = rid;   -- shown on the draft; recomputed on every preparation
  delete from public.payroll_lines pl where pl.run_id = rid and not exists(
    select 1 from public.employees x where x.id = pl.employee_id and x.hire_date <= pe and (x.end_date is null or x.end_date >= ms) and x.pay_basis = 'monthly');
  -- every line and every advance instalment first, in one statement each (5,000 employees: a growing table searched row by row
  -- before its statistics existed made the first preparation more than twice as slow), then each line is calculated
  insert into public.payroll_lines(run_id, employee_id, basic, housing, transport, gross, net)
  select rid, x.id, 0, 0, 0, 0, 0 from public.employees x
   where x.company_id = p_company and x.hire_date <= pe and (x.end_date is null or x.end_date >= ms) and x.pay_basis = 'monthly'
  on conflict do nothing;
  insert into public.advance_deductions(run_id, request_id, amount)
  select rid, q.id, least(public.advance_remaining(q.id), round(q.amount / greatest(coalesce((q.payload->>'inst')::int,1),1), 2))
    from public.requests q join public.employees x on x.id = q.employee_id
   where x.company_id = p_company and x.hire_date <= pe and (x.end_date is null or x.end_date >= ms) and x.pay_basis = 'monthly'
     and q.kind = 'advance' and q.status = 'approved' and public.advance_remaining(q.id) > 0
     and not exists(select 1 from public.advance_deductions d where d.run_id = rid and d.request_id = q.id)
  on conflict do nothing;
  analyze public.payroll_lines;
  -- 0271: every line waits for its calculation; the first 400 are calculated here, the rest by payroll_prepare_continue
  update public.payroll_lines set calc_pending = true where run_id = rid;
  for e in select employee_id from public.payroll_lines where run_id = rid order by employee_id limit 400 loop
    perform public.payroll_line_recalc(rid, e.employee_id);
    update public.payroll_lines set calc_pending = false where run_id = rid and employee_id = e.employee_id;
  end loop;
  update public.payroll_runs set prepared_by = (select auth.uid()), prepared_at = now(), prepared_name = public.signer_name(p_company) where id = rid;
  return rid;
end $function$;

-- the next lines of a preparation (at most 1,000 a call, 400 by default); returns how many are still waiting
create or replace function public.payroll_prepare_continue(p_run uuid, p_limit integer default 400)
returns integer language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; e record; n integer;
begin
  select * into r from public.payroll_runs where id = p_run for update;
  if not found then raise exception 'المسير غير موجود'; end if;
  if not (public.has_role(r.company_id, array['hr','admin','owner']) or public.fin_can(r.company_id, 'hr_pay_prep')) then
    raise exception 'غير مصرح: إعداد المسير للموارد البشرية أو لمن فوّضه مديرها' using errcode = '42501'; end if;
  if r.status <> 'draft' then raise exception 'المسير معتمد ولا يمكن تعديله'; end if;
  for e in select employee_id from public.payroll_lines where run_id = p_run and calc_pending
            order by employee_id limit least(greatest(coalesce(p_limit, 400), 1), 1000) loop
    perform public.payroll_line_recalc(p_run, e.employee_id);
    update public.payroll_lines set calc_pending = false where run_id = p_run and employee_id = e.employee_id;
  end loop;
  select count(*) into n from public.payroll_lines where run_id = p_run and calc_pending;
  return n;
end $$;
revoke all on function public.payroll_prepare_continue(uuid, integer) from public, anon;
grant execute on function public.payroll_prepare_continue(uuid, integer) to authenticated;

-- no sign-off and no approval while a line is still waiting for its calculation
create or replace function public.payroll_calc_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if ((new.hr_ok_at is not null and new.hr_ok_at is distinct from old.hr_ok_at)
      or (new.fin_ok_at is not null and new.fin_ok_at is distinct from old.fin_ok_at)
      or (new.status is distinct from old.status and new.status <> 'draft'))
     and exists(select 1 from public.payroll_lines where run_id = new.id and calc_pending) then
    raise exception 'لم يكتمل احتساب المسير بعد؛ أكمل الاحتساب ثم اعتمد' using errcode = '55000'; end if;
  return new;
end $$;
revoke all on function public.payroll_calc_guard() from public, anon, authenticated;
drop trigger if exists zz_payroll_calc_guard on public.payroll_runs;
create trigger zz_payroll_calc_guard before update on public.payroll_runs for each row execute function public.payroll_calc_guard();
