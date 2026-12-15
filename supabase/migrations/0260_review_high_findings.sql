-- 0260: the high findings of the full review (2026-12-15, report waad-review-2026-12-15.pdf).

-- 1. A direct manager read every column of his team's rows in employees (0002 emp_read): basic, housing, transport, IBAN, national ID.
--    Now the full row is for owner/admin/HR/finance (and hr_emp, 0112) and the employee himself; a manager gets his team through
--    my_team(): who they are and where they work, never pay or identity numbers.
drop policy if exists emp_read on public.employees;
create policy emp_read on public.employees for select using (
  public.has_role(company_id, array['owner','admin','hr','finance'])
  or id = public.my_employee(company_id));
create or replace function public.my_team(p_company uuid) returns setof jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', e.id, 'company_id', e.company_id, 'emp_no', e.emp_no, 'full_name', e.full_name, 'full_name_en', e.full_name_en,
           'job_title', e.job_title, 'job_title_en', e.job_title_en, 'department_id', e.department_id, 'manager_id', e.manager_id, 'branch_id', e.branch_id,
           'hire_date', e.hire_date, 'end_date', e.end_date, 'gender', e.gender, 'is_saudi', e.is_saudi, 'nationality', e.nationality, 'phone', e.phone,
           'email', e.email, 'shift_id', e.shift_id, 'att_exempt', e.att_exempt, 'work_site_id', e.work_site_id, 'probation_end', e.probation_end)
    from public.employees e
   where e.company_id = p_company and public.is_member(p_company) and e.manager_id = public.my_employee(p_company)
     and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id))
   order by e.emp_no
$$;
revoke all on function public.my_team(uuid) from public, anon;
grant execute on function public.my_team(uuid) to authenticated;
-- the ids of the caller's direct reports, for the policies that let a manager see his team's requests, attendance and the like: they read
-- employees as the caller, which a manager can no longer do for other rows (a set check, 0219)
create or replace function public.my_report_ids() returns setof uuid language sql stable security definer set search_path = public as $$
  select e.id from public.employees e where e.manager_id in (select public.my_emp_ids())
$$;
revoke all on function public.my_report_ids() from public, anon;
grant execute on function public.my_report_ids() to authenticated;
alter policy req_read on public.requests using ((company_id in (select public.role_cos(array['owner','admin','hr','finance']))) or (employee_id in (select public.my_emp_ids()))
  or (employee_id in (select public.my_report_ids())));
alter policy att_read on public.attendance using ((company_id in (select public.role_cos(array['owner','admin','hr','finance']))) or (employee_id in (select public.my_emp_ids()))
  or (employee_id in (select public.my_report_ids())));
alter policy tg_read on public.talent_grid using (((company_id in (select public.unscoped_cos())) or public.emp_branch_ok(company_id, employee_id))
  and ((company_id in (select public.role_cos(array['owner','admin','hr']))) or (company_id in (select public.perm_cos('hr_emp')))
       or (employee_id in (select public.my_report_ids()) and employee_id <> public.my_employee(company_id))));
alter policy swaps_read on public.shift_swaps using ((public.my_employee(company_id) = from_emp) or (public.my_employee(company_id) = to_emp)
  or (company_id in (select public.role_cos(array['owner','admin','hr']))) or (from_emp in (select public.my_report_ids())) or (to_emp in (select public.my_report_ids())));
alter policy empc_read on public.employee_competencies using (((company_id in (select public.unscoped_cos())) or public.emp_branch_ok(company_id, employee_id))
  and ((company_id in (select public.role_cos(array['owner','admin','hr']))) or (company_id in (select public.perm_cos('hr_emp')))
       or (employee_id in (select public.my_emp_ids())) or (employee_id in (select public.my_report_ids()))));
alter policy sr_read on public.shift_roster using ((company_id in (select public.role_cos(array['owner','admin','hr']))) or (employee_id in (select public.my_emp_ids()))
  or (employee_id in (select public.my_report_ids())));

-- 2. Payroll lines changed at the moment of the final approval (0214 payroll_set_line, 0221 payroll_prepare): the run is now read with
--    a lock, so an edit waits for an approval in progress (payroll_approve locks the run, 0179) and then finds it approved. Unchanged otherwise.
create or replace function public.payroll_set_line(p_run uuid, p_emp uuid, p_ot_hours numeric, p_bonus numeric, p_fines numeric, p_damages numeric default 0)
returns void language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; g numeric; l public.payroll_lines;
begin
  select * into r from public.payroll_runs where id = p_run for update;
  if not (public.has_role(r.company_id, array['hr','admin','owner']) or public.fin_can(r.company_id, 'hr_pay_prep')) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'draft' then raise exception 'المسير معتمد ولا يمكن تعديله'; end if;
  select gross into g from public.payroll_lines where run_id = p_run and employee_id = p_emp;
  if not found then raise exception 'الموظف غير موجود في المسير'; end if;
  if coalesce(p_fines,0) > round(g / 30 * 5, 2) then raise exception 'الغرامات لا تزيد على أجر 5 أيام في الشهر (%) — م70', round(g / 30 * 5, 2); end if;
  if coalesce(p_damages,0) > round(g / 30 * 5, 2) then raise exception 'اقتطاع التلفيات لا يزيد على أجر 5 أيام في الشهر (%) — م91', round(g / 30 * 5, 2); end if;
  if coalesce(p_ot_hours,0) < 0 or coalesce(p_bonus,0) < 0 or coalesce(p_fines,0) < 0 or coalesce(p_damages,0) < 0 then raise exception 'القيم لا تكون سالبة'; end if;
  select * into l from public.payroll_lines where run_id = p_run and employee_id = p_emp;
  if l.gosi + coalesce(p_fines,0) + coalesce(p_damages,0) > round(g * 0.5, 2) then
    raise exception 'مجموع الحسميات لا يتجاوز نصف الأجر — م93'; end if;
  perform public.ot_cap_check(p_emp, r.year, coalesce(p_ot_hours,0) - l.overtime_hours);
  update public.payroll_lines set overtime_hours = coalesce(p_ot_hours,0), bonus = coalesce(p_bonus,0), deductions = coalesce(p_fines,0), damages = coalesce(p_damages,0)
   where run_id = p_run and employee_id = p_emp;
  perform public.payroll_line_recalc(p_run, p_emp);
end $$;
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
  for e in select id from public.employees where company_id = p_company and hire_date <= pe and (end_date is null or end_date >= ms) and pay_basis = 'monthly' loop
    perform public.payroll_line_recalc(rid, e.id);
  end loop;
  update public.payroll_runs set prepared_by = (select auth.uid()), prepared_at = now(), prepared_name = public.signer_name(p_company) where id = rid;
  return rid;
end $function$;

-- 3. The month-end lock (books_closed_through) moves only through period_close / period_reopen / the year close (0043, 0045), where
--    reopening is the owner's and logged in period_locks. An admin could set it straight through the API (companies_update, 0001) and
--    reopen closed months unseen. This check runs as the caller: a direct API call («authenticated») cannot change the date.
create or replace function public.books_lock_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if current_user in ('authenticated', 'anon') and new.books_closed_through is distinct from old.books_closed_through then
    raise exception 'إقفال الفترات يتم من شاشة إقفال الفترة فقط، وفتحها للمالك' using errcode = '42501'; end if;
  return new;
end $$;
revoke all on function public.books_lock_guard() from public, anon, authenticated;
drop trigger if exists zz_books_lock_guard on public.companies;
create trigger zz_books_lock_guard before update of books_closed_through on public.companies for each row execute function public.books_lock_guard();

-- 4. Voiding an invoice or bill dated in a closed month changed that month's filed VAT return after the fact (0003). A closed month is
--    now corrected by a credit/debit note dated today, as a VAT return is. Unchanged otherwise.
create or replace function public.void_sales_invoice(p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare s public.sales_invoices; m record;
begin
  select * into s from public.sales_invoices where id = p_id for update;
  if not found then raise exception 'الفاتورة غير موجودة'; end if;
  perform public.require_fin(s.company_id, 'void');
  if s.status = 'void' then raise exception 'الفاتورة ملغاة مسبقاً'; end if;
  if s.date <= coalesce((select books_closed_through from public.companies where id = s.company_id), '-infinity') then
    raise exception 'الفاتورة في فترة مقفلة، ولا تُلغى حتى لا يتغير إقرارها؛ أصدر إشعارا دائنا بتاريخ اليوم'; end if;
  if public.paid_on(p_id) > 0 then raise exception 'لا يمكن إلغاء فاتورة عليها سداد'; end if;
  if length(trim(coalesce(p_reason,''))) < 3 then raise exception 'اكتب سبب الإلغاء'; end if;
  for m in select * from public.stock_moves where source_id = p_id and source = 'sale' loop
    insert into public.stock_moves(company_id, item_id, date, qty, value, source, source_id, note) values (m.company_id, m.item_id, current_date, -m.qty, -m.value, 'void', p_id, p_reason);
  end loop;
  perform public.reverse_source(s.company_id, p_id, current_date, 'إلغاء فاتورة مبيعات');
  update public.sales_invoices set status = 'void', note = coalesce(note || ' — ','') || 'سبب الإلغاء: ' || trim(p_reason) where id = p_id;
end $$;
create or replace function public.void_purchase_bill(p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare b public.purchase_bills; m record; st record;
begin
  select * into b from public.purchase_bills where id = p_id for update;
  if not found then raise exception 'الفاتورة غير موجودة'; end if;
  perform public.require_fin(b.company_id, 'void');
  if b.status = 'void' then raise exception 'الفاتورة ملغاة مسبقاً'; end if;
  if b.date <= coalesce((select books_closed_through from public.companies where id = b.company_id), '-infinity') then
    raise exception 'الفاتورة في فترة مقفلة، ولا تُلغى حتى لا يتغير إقرارها؛ سجّل إشعارا مدينا أو مرتجعا بتاريخ اليوم'; end if;
  if public.paid_on(p_id) > 0 then raise exception 'لا يمكن إلغاء فاتورة عليها سداد'; end if;
  if length(trim(coalesce(p_reason,''))) < 3 then raise exception 'اكتب سبب الإلغاء'; end if;
  for m in select * from public.stock_moves where source_id = p_id and source = 'purchase' loop
    select * into st from public.stock_state(m.item_id);
    if st.qty < m.qty then raise exception 'لا يمكن الإلغاء: جزء من الكمية بيع'; end if;
    insert into public.stock_moves(company_id, item_id, date, qty, value, source, source_id, note) values (m.company_id, m.item_id, current_date, -m.qty, -m.value, 'void', p_id, p_reason);
  end loop;
  perform public.reverse_source(b.company_id, p_id, current_date, 'إلغاء فاتورة مشتريات');
  update public.purchase_bills set status = 'void', note = coalesce(note || ' — ','') || 'سبب الإلغاء: ' || trim(p_reason) where id = p_id;
end $$;

-- 5. The VAT rate of a sales line came from the request (0003 post_sales_invoice: vr := coalesce(l->>'vat', 15)): a taxable item could
--    be sold at 0% and collect no VAT, and with e-invoicing the ZATCA chain stops at that invoice (a zero line needs its exemption
--    code). A VAT-registered company sells at 0% only an item that carries its ZATCA exemption code (VATEX-SA-…, 0080), for exports,
--    medicines and the like; opening balances and notes on an earlier invoice are not new sales.
create or replace function public.sil_zero_rate_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare nm text;
begin
  if coalesce(new.vat_rate, 15) = 0 and new.item_id is not null then
    select i.name into nm from public.items i join public.sales_invoices s on s.id = new.invoice_id join public.companies c on c.id = s.company_id
     where i.id = new.item_id and nullif(btrim(coalesce(c.vat_no, '')), '') is not null and i.vat_exempt_code is null
       and not coalesce(s.is_opening, false) and coalesce(s.doc_type, 'invoice') = 'invoice';
    if found then raise exception 'الصنف «%» خاضع للضريبة: البيع بنسبة 0%% يحتاج رمز الإعفاء من زاتكا في بطاقة الصنف (مثل التصدير أو الأدوية)', nm; end if;
  end if;
  return new;
end $$;
revoke all on function public.sil_zero_rate_guard() from public, anon, authenticated;
drop trigger if exists sil_zero_rate_guard on public.sales_invoice_lines;
create trigger sil_zero_rate_guard before insert on public.sales_invoice_lines for each row execute function public.sil_zero_rate_guard();

-- 6. Progress claims (0124/0125): the same contract item twice in one claim doubled the billing (200,000 on a 100,000 contract), and two
--    claims approved at the same moment each saw nothing approved before them and billed the same work twice. Each item now appears
--    once with a quantity of zero or more and from this project, and approving locks the project first (as 0257).
CREATE OR REPLACE FUNCTION public.claim_figures(p_project uuid, p_kind text, p_lines jsonb, p_advance numeric, p_except uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p public.projects; g numeric := 0; pg numeric; ao numeric; bad text;
begin
  select * into p from public.projects where id = p_project;
  if p_kind <> 'advance' then
    if exists(select 1 from jsonb_array_elements(coalesce(p_lines, '[]')) l group by l->>'boq' having count(*) > 1) then raise exception 'البند مكرر في المستخلص؛ اذكر كل بند مرة واحدة بكميته المنفذة حتى تاريخه'; end if;
    if exists(select 1 from jsonb_array_elements(coalesce(p_lines, '[]')) l where coalesce((l->>'qty')::numeric, -1) < 0) then raise exception 'الكمية المنفذة لا تكون سالبة'; end if;
    if exists(select 1 from jsonb_array_elements(coalesce(p_lines, '[]')) l where not exists(select 1 from public.project_boq b where b.id = (l->>'boq')::uuid and b.project_id = p_project)) then
      raise exception 'بند ليس من بنود عقد هذا المشروع'; end if;
    select b.description into bad from jsonb_array_elements(coalesce(p_lines, '[]')) l join public.project_boq b on b.id = (l->>'boq')::uuid and b.project_id = p_project
     where (l->>'qty')::numeric > b.qty + 0.0005 limit 1;
    if bad is not null then raise exception 'الكمية المنفذة أكبر من كمية العقد في البند: %', bad; end if;
    select coalesce(sum(round((l->>'qty')::numeric * b.rate, 2)), 0) into g from jsonb_array_elements(coalesce(p_lines, '[]')) l
      join public.project_boq b on b.id = (l->>'boq')::uuid and b.project_id = p_project;
  end if;
  select coalesce(sum(this_gross - credited_gross) filter (where kind <> 'advance'), 0),
         coalesce(sum(this_gross - credited_gross) filter (where kind = 'advance'), 0) - coalesce(sum(advance_recovery - credited_recovery), 0)
    into pg, ao from public.project_claims where project_id = p_project and status = 'approved' and id is distinct from p_except;
  return public.claim_calc(jsonb_build_object('kind', p_kind, 'gross_to_date', g, 'previous_gross', pg, 'advance', p_advance, 'adv_open', ao,
           'recovery_pct', p.advance_recovery_pct, 'retention_pct', p.retention_pct, 'retention_base', p.retention_base, 'vat_rate', 15))
         || jsonb_build_object('gross_to_date', g, 'previous_gross', pg, 'adv_open', ao);
end $function$;
create or replace function public.claim_approve(p_id uuid) returns uuid language plpgsql security definer set search_path = public as $$
declare c public.project_claims; p public.projects; f jsonb; itm uuid; iid uuid; cc uuid;
begin
  select * into c from public.project_claims where id = p_id for update;
  if not found then raise exception 'المستخلص غير موجود'; end if;
  select * into p from public.projects where id = c.project_id for update;   -- one approval per project at a time
  perform public.require_fin(c.company_id, 'sales');
  if c.status <> 'draft' then raise exception 'المستخلص معتمد مسبقاً'; end if;
  if c.date > current_date then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  -- figures again, in case an earlier claim was approved meanwhile
  f := public.claim_figures(c.project_id, c.kind, c.lines, c.this_gross, c.id);
  update public.project_claims set gross_to_date = (f->>'gross_to_date')::numeric, previous_gross = (f->>'previous_gross')::numeric, this_gross = (f->>'this_gross')::numeric,
    advance_recovery = (f->>'advance_recovery')::numeric, net = (f->>'net')::numeric, vat = (f->>'vat')::numeric, retention = (f->>'retention')::numeric,
    payable = (f->>'payable')::numeric where id = p_id returning * into c;
  if c.this_gross <= 0 then raise exception 'لا أعمال جديدة في هذا المستخلص'; end if;
  perform public.fin3_accounts(c.company_id);
  cc := public.project_cc(p.id);
  if c.net > 0 then
    insert into public.items(company_id, code, name, type, unit) values (c.company_id, 'PRJ-CLM', 'أعمال منفذة — مستخلص مشروع', 'service', 'مستخلص') on conflict (company_id, code) do nothing;
    select id into itm from public.items where company_id = c.company_id and code = 'PRJ-CLM';
    iid := public.post_sales_invoice_wh(c.company_id, jsonb_build_object('party', p.party_id, 'date', c.date, 'cost_center', cc,
      'lines', jsonb_build_array(jsonb_build_object('item', itm, 'qty', 1, 'price', c.net, 'vat', 15)),
      'note', case c.kind when 'advance' then 'دفعة مقدمة' when 'final' then 'المستخلص الختامي' else 'مستخلص جاري' end || ' ' || c.no || ' — ' || p.no || ' ' || p.name
        || case when c.retention > 0 then ' — محتجز ضمان حسن التنفيذ ' || c.retention || ' — المطلوب سداده ' || c.payable else '' end));
  end if;
  -- the down payment is a liability until recovered; recovery recognises it as revenue
  if c.kind = 'advance' then
    perform public.post_journal(c.company_id, c.date, 'دفعة مقدمة ' || c.no || ' — ' || p.no, 'project', p.id,
      jsonb_build_array(jsonb_build_object('a', '4200', 'd', c.net, 'cc', cc), jsonb_build_object('a', '2170', 'c', c.net)));
  elsif c.advance_recovery > 0 then
    perform public.post_journal(c.company_id, c.date, 'استرداد دفعة مقدمة ' || c.no || ' — ' || p.no, 'project', p.id,
      jsonb_build_array(jsonb_build_object('a', '2170', 'd', c.advance_recovery), jsonb_build_object('a', '4200', 'c', c.advance_recovery, 'cc', cc)));
  end if;
  update public.project_claims set status = 'approved', invoice_id = iid, approved_by = auth.uid(), approved_at = now() where id = p_id;
  return iid;
end $$;

-- 7. An approved purchase order could be changed (another supplier, other items at the same total) and stay approved (0180 rechecked
--    only a higher total). A new supplier, or any change of an approved order's items, quantities or prices, sends it back for approval
--    when it is above the company's limit. Receiving and billing (received / billed) do not.
create or replace function public.purchase_appr_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare lim numeric; po public.purchase_orders;
begin
  if tg_op = 'UPDATE' and current_setting('waad.appr', true) = '1' then return new; end if;   -- the decision itself
  if tg_table_name = 'purchase_orders' then select po_approve_above into lim from public.companies where id = new.company_id;
  else
    select bill_approve_above into lim from public.companies where id = new.company_id;
    if coalesce(new.is_opening, false) then lim := null; end if;
    if new.order_id is not null then select * into po from public.purchase_orders where id = new.order_id;
      if po.appr = 'approved' and new.total <= po.total + 0.01 then lim := null; end if; end if;   -- billed within an approved order
  end if;
  if lim is null or new.total <= lim then new.appr := null; new.appr_by := null; new.appr_at := null;
  elsif tg_op = 'INSERT' or new.total > old.total or new.party_id is distinct from old.party_id or old.appr is null or old.appr = 'rejected' then
    new.appr := 'pending'; new.appr_by := null; new.appr_at := null;
  end if;
  return new;
end $$;
drop trigger if exists purchase_orders_appr on public.purchase_orders;
create trigger purchase_orders_appr before insert or update of total, party_id on public.purchase_orders for each row execute function public.purchase_appr_trg();
create or replace function public.po_lines_reappr() returns trigger language plpgsql security definer set search_path = public as $$
declare o public.purchase_orders; lim numeric;
begin
  select * into o from public.purchase_orders where id = coalesce(new.order_id, old.order_id);
  if not found or o.appr is distinct from 'approved' then return null; end if;
  select po_approve_above into lim from public.companies where id = o.company_id;
  if lim is not null and o.total > lim then update public.purchase_orders set appr = 'pending', appr_by = null, appr_at = null where id = o.id; end if;
  return null;
end $$;
revoke all on function public.po_lines_reappr() from public, anon, authenticated;
drop trigger if exists po_lines_reappr on public.purchase_order_lines;
create trigger po_lines_reappr after insert or delete or update of item_id, account_code, qty, unit_price, vat_rate on public.purchase_order_lines
  for each row execute function public.po_lines_reappr();

-- 8. projects (0058 projects_all): every role of proj_can (HR included) could change a project straight through the API — the customer,
--    contract value, retention, advance recovery, billing, the portal link — and delete a project with approved claims, leaving its
--    invoices and entries without a project. Through the API (the caller is «authenticated») the contract terms are for sales/finance
--    (fin_can 'sales') and fixed once a claim is approved (a change order changes them, 0124), the portal link comes only from
--    project_portal_link, and a project with approved claims is not deleted.
create or replace function public.projects_terms_guard() returns trigger language plpgsql set search_path = public as $$
declare terms boolean;
begin
  if current_user not in ('authenticated', 'anon') then return coalesce(new, old); end if;
  if tg_op = 'DELETE' then
    if exists(select 1 from public.project_claims c where c.project_id = old.id and c.status = 'approved') then
      raise exception 'للمشروع مستخلصات معتمدة فلا يُحذف؛ أغلقه بدلا من حذفه'; end if;
    return old;
  end if;
  if tg_op = 'INSERT' then new.portal_token := null; return new; end if;
  new.portal_token := old.portal_token;
  terms := (new.party_id, new.contract_value, new.retention_pct, new.retention_base, new.advance_recovery_pct, new.billing)
           is distinct from (old.party_id, old.contract_value, old.retention_pct, old.retention_base, old.advance_recovery_pct, old.billing);
  if terms and not public.fin_can(new.company_id, 'sales') then raise exception 'شروط عقد المشروع (العميل والقيمة والمحتجز والدفعة المقدمة) للمبيعات والمالية' using errcode = '42501'; end if;
  if terms and exists(select 1 from public.project_claims c where c.project_id = new.id and c.status = 'approved') then
    raise exception 'للمشروع مستخلصات معتمدة؛ تتغير شروط عقده بأمر تغيير'; end if;
  return new;
end $$;
revoke all on function public.projects_terms_guard() from public, anon, authenticated;
drop trigger if exists zz_projects_terms_guard on public.projects;
create trigger zz_projects_terms_guard before insert or update or delete on public.projects for each row execute function public.projects_terms_guard();
notify pgrst, 'reload schema';
