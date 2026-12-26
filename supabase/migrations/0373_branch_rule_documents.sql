-- 0373: the documents and lines that hang on a branch record and had no branch rule of their own (2026-12-26, after 0372).
-- The branch of such a row is the one its journal entry takes (je_source_branch, 0272): the invoice, the bill, the order or the payment behind it,
-- the store, the cost centre of an asset, a budget or a project, the person of a task. As in 0138 what belongs to a document of another
-- branch, or of the company as a whole, is hidden from someone limited to branches; a row tied to nothing stays the company's and is seen.
-- Shared on purpose: customers and suppliers with their contacts, points, cards and ratings (any branch sells to them), the sales pipeline (read;
-- a lead of someone in another branch is not changed), teams and set-up. The bank statement is of the whole company: matching and closing it
-- already ask for someone who sees every branch (0366), so its lines are for that person only.
-- The person who made a row, manages it, drives it or was asked to decide keeps it. Whoever is named on a record of another branch (the technician
-- of a visit, who is in charge of a maintenance plan, the owner of an issue, a sponsor, a requester, a booked person) keeps that one record.

/* ================= 1. the sets ================= */
create or replace function public.scoped_cc_ids() returns setof uuid language sql stable security definer set search_path = public as $$
  select c.id from public.cost_centers c where c.company_id in (select m.company_id from public.members m where m.user_id = (select auth.uid()) and public.branch_scope(m.company_id) is not null)
     and (c.branch_id is null or c.branch_id in (select public.scoped_branch_ids()))
$$;
-- the projects he works on
create or replace function public.member_projects() returns setof uuid language sql stable security definer set search_path = public as $$
  select pm.project_id from public.project_members pm where pm.employee_id in (select public.my_emp_ids())
$$;
-- the credit notes of the returns he took at the till, a sale of another branch among them
create or replace function public.my_till_notes() returns setof uuid language sql stable security definer set search_path = public as $$
  select r.note_id from public.pos_returns r where r.created_by = (select auth.uid()) and r.note_id is not null and (select public.aal_ok()) and r.company_id not in (select public.shut_cos())
$$;
-- the stores of his branches, for someone limited who works with stock
create or replace function public.my_ship_whs() returns setof uuid language sql stable security definer set search_path = public as $$
  select w.id from public.members m join public.warehouses w on w.company_id = m.company_id and w.branch_id = any(m.branches) where m.user_id = (select auth.uid()) and coalesce(public.fin_can(m.company_id, 'stock'), false)
$$;
-- the documents of a table that are his to see, whatever his permissions there: asked once per statement by the rules of the lines, with an id by
-- the functions below. The same conditions as the rules of these tables
create or replace function public.scoped_docs(p_table text, p_id uuid default null) returns setof uuid language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare c uuid[] := array(select m.company_id from public.members m where m.user_id = (select auth.uid()) and public.branch_scope(m.company_id) is not null);
begin
  if cardinality(c) = 0 then return; end if;
  if p_table = 'alloc_rules' then
    if p_id is null then return query select x.id from public.alloc_rules x where x.company_id = any(c) and ((source_cc is null or source_cc in (select public.scoped_cc_ids())));
    else return query select x.id from public.alloc_rules x where x.company_id = any(c) and x.id = p_id and ((source_cc is null or source_cc in (select public.scoped_cc_ids()))); end if;
  elsif p_table = 'asset_counts' then
    if p_id is null then return query select x.id from public.asset_counts x where x.company_id = any(c) and ((cost_center_id is null or cost_center_id in (select public.scoped_cc_ids())));
    else return query select x.id from public.asset_counts x where x.company_id = any(c) and x.id = p_id and ((cost_center_id is null or cost_center_id in (select public.scoped_cc_ids()))); end if;
  elsif p_table = 'bank_facilities' then
    if p_id is null then return query select x.id from public.bank_facilities x where x.company_id = any(c) and ((project_id is null or project_id in (select public.scoped_docs('projects'))));
    else return query select x.id from public.bank_facilities x where x.company_id = any(c) and x.id = p_id and ((project_id is null or (x.project_id is not null and exists(select 1 from public.scoped_docs('projects', x.project_id))))); end if;
  elsif p_table = 'budget_revisions' then
    if p_id is null then return query select x.id from public.budget_revisions x where x.company_id = any(c) and ((from_cc is null or from_cc in (select public.scoped_cc_ids())) and (to_cc is null or to_cc in (select public.scoped_cc_ids())));
    else return query select x.id from public.budget_revisions x where x.company_id = any(c) and x.id = p_id and ((from_cc is null or from_cc in (select public.scoped_cc_ids())) and (to_cc is null or to_cc in (select public.scoped_cc_ids()))); end if;
  elsif p_table = 'budget_subs' then
    if p_id is null then return query select x.id from public.budget_subs x where x.company_id = any(c) and (cost_center_id is null or cost_center_id in (select public.scoped_cc_ids()) or owner_user = (select auth.uid()) or submitted_by = (select auth.uid()));
    else return query select x.id from public.budget_subs x where x.company_id = any(c) and x.id = p_id and (cost_center_id is null or cost_center_id in (select public.scoped_cc_ids()) or owner_user = (select auth.uid()) or submitted_by = (select auth.uid())); end if;
  elsif p_table = 'calib_devices' then
    if p_id is null then return query select x.id from public.calib_devices x where x.company_id = any(c) and ((asset_id is null or asset_id in (select public.scoped_docs('fixed_assets'))));
    else return query select x.id from public.calib_devices x where x.company_id = any(c) and x.id = p_id and ((asset_id is null or (x.asset_id is not null and exists(select 1 from public.scoped_docs('fixed_assets', x.asset_id))))); end if;
  elsif p_table = 'cheques' then
    if p_id is null then return query select x.id from public.cheques x where x.company_id = any(c) and (((payment_id is null or payment_id in (select public.scoped_docs('payments'))) and (invoice_id is null or invoice_id in (select public.scoped_docs('sales_invoices'))) and (bill_id is null or bill_id in (select public.scoped_docs('purchase_bills')))) or created_by = (select auth.uid()));
    else return query select x.id from public.cheques x where x.company_id = any(c) and x.id = p_id and (((payment_id is null or (x.payment_id is not null and exists(select 1 from public.scoped_docs('payments', x.payment_id)))) and (invoice_id is null or (x.invoice_id is not null and exists(select 1 from public.scoped_docs('sales_invoices', x.invoice_id)))) and (bill_id is null or (x.bill_id is not null and exists(select 1 from public.scoped_docs('purchase_bills', x.bill_id))))) or created_by = (select auth.uid())); end if;
  elsif p_table = 'cost_centers' then
    if p_id is null then return query select x.id from public.cost_centers x where x.company_id = any(c) and (branch_id is null or branch_id in (select public.scoped_branch_ids()));
    else return query select x.id from public.cost_centers x where x.company_id = any(c) and x.id = p_id and (branch_id is null or branch_id in (select public.scoped_branch_ids())); end if;
  elsif p_table = 'credit_notes' then
    if p_id is null then return query select x.id from public.credit_notes x where x.company_id = any(c) and (doc_id in (select public.scoped_docs('sales_invoices')) or doc_id in (select public.scoped_docs('purchase_bills')) or id in (select public.my_till_notes()));
    else return query select x.id from public.credit_notes x where x.company_id = any(c) and x.id = p_id and ((x.doc_id is not null and exists(select 1 from public.scoped_docs('sales_invoices', x.doc_id))) or (x.doc_id is not null and exists(select 1 from public.scoped_docs('purchase_bills', x.doc_id))) or id in (select public.my_till_notes())); end if;
  elsif p_table = 'cs_reg_complaints' then
    if p_id is null then return query select x.id from public.cs_reg_complaints x where x.company_id = any(c) and ((ticket_id is null or ticket_id in (select public.scoped_docs('service_tickets'))) or owner_emp in (select public.my_emp_ids()));
    else return query select x.id from public.cs_reg_complaints x where x.company_id = any(c) and x.id = p_id and ((ticket_id is null or (x.ticket_id is not null and exists(select 1 from public.scoped_docs('service_tickets', x.ticket_id)))) or owner_emp in (select public.my_emp_ids())); end if;
  elsif p_table = 'cs_rma' then
    if p_id is null then return query select x.id from public.cs_rma x where x.company_id = any(c) and (branch_id is null or branch_id in (select public.scoped_branch_ids()));
    else return query select x.id from public.cs_rma x where x.company_id = any(c) and x.id = p_id and (branch_id is null or branch_id in (select public.scoped_branch_ids())); end if;
  elsif p_table = 'csat_requests' then
    if p_id is null then return query select x.id from public.csat_requests x where x.company_id = any(c) and (ref_id is null or ref_kind in ('visit', 'other') or ref_id in (select public.scoped_docs('sales_invoices')) or ref_id in (select public.scoped_docs('service_tickets')) or ref_id in (select public.scoped_docs('delivery_notes')));
    else return query select x.id from public.csat_requests x where x.company_id = any(c) and x.id = p_id and (ref_id is null or ref_kind in ('visit', 'other') or (x.ref_id is not null and exists(select 1 from public.scoped_docs('sales_invoices', x.ref_id))) or (x.ref_id is not null and exists(select 1 from public.scoped_docs('service_tickets', x.ref_id))) or (x.ref_id is not null and exists(select 1 from public.scoped_docs('delivery_notes', x.ref_id)))); end if;
  elsif p_table = 'customer_subscriptions' then
    if p_id is null then return query select x.id from public.customer_subscriptions x where x.company_id = any(c) and ((recurring_id is null or recurring_id in (select public.scoped_docs('recurring_invoices'))));
    else return query select x.id from public.customer_subscriptions x where x.company_id = any(c) and x.id = p_id and ((recurring_id is null or (x.recurring_id is not null and exists(select 1 from public.scoped_docs('recurring_invoices', x.recurring_id))))); end if;
  elsif p_table = 'cwip_projects' then
    if p_id is null then return query select x.id from public.cwip_projects x where x.company_id = any(c) and ((cost_center_id is null or cost_center_id in (select public.scoped_cc_ids())));
    else return query select x.id from public.cwip_projects x where x.company_id = any(c) and x.id = p_id and ((cost_center_id is null or cost_center_id in (select public.scoped_cc_ids()))); end if;
  elsif p_table = 'deferred_schedules' then
    if p_id is null then return query select x.id from public.deferred_schedules x where x.company_id = any(c) and ((cost_center_id is null or cost_center_id in (select public.scoped_cc_ids())) and (invoice_id is null or invoice_id in (select public.scoped_docs('sales_invoices'))));
    else return query select x.id from public.deferred_schedules x where x.company_id = any(c) and x.id = p_id and ((cost_center_id is null or cost_center_id in (select public.scoped_cc_ids())) and (invoice_id is null or (x.invoice_id is not null and exists(select 1 from public.scoped_docs('sales_invoices', x.invoice_id))))); end if;
  elsif p_table = 'delivery_notes' then
    if p_id is null then return query select x.id from public.delivery_notes x where x.company_id = any(c) and (order_id in (select public.scoped_docs('sales_orders')) or warehouse_id in (select public.scoped_wh_ids()) or driver_id in (select public.my_emp_ids()) or (order_id is null and warehouse_id is null));
    else return query select x.id from public.delivery_notes x where x.company_id = any(c) and x.id = p_id and ((x.order_id is not null and exists(select 1 from public.scoped_docs('sales_orders', x.order_id))) or warehouse_id in (select public.scoped_wh_ids()) or driver_id in (select public.my_emp_ids()) or (order_id is null and warehouse_id is null)); end if;
  elsif p_table = 'delivery_trip_stops' then
    if p_id is null then return query select x.id from public.delivery_trip_stops x where x.company_id = any(c) and ((note_id is null or note_id in (select public.scoped_docs('delivery_notes'))));
    else return query select x.id from public.delivery_trip_stops x where x.company_id = any(c) and x.id = p_id and ((note_id is null or (x.note_id is not null and exists(select 1 from public.scoped_docs('delivery_notes', x.note_id))))); end if;
  elsif p_table = 'field_jobs' then
    if p_id is null then return query select x.id from public.field_jobs x where x.company_id = any(c) and (((assigned_to is null or assigned_to in (select public.scoped_people())) and (ticket_id is null or ticket_id in (select public.scoped_docs('service_tickets')))) or created_by = (select auth.uid()) or assigned_to in (select public.my_emp_ids()));
    else return query select x.id from public.field_jobs x where x.company_id = any(c) and x.id = p_id and (((assigned_to is null or assigned_to in (select public.scoped_people())) and (ticket_id is null or (x.ticket_id is not null and exists(select 1 from public.scoped_docs('service_tickets', x.ticket_id))))) or created_by = (select auth.uid()) or assigned_to in (select public.my_emp_ids())); end if;
  elsif p_table = 'fixed_assets' then
    if p_id is null then return query select x.id from public.fixed_assets x where x.company_id = any(c) and ((cost_center_id is null and (custodian_id is null or custodian_id in (select public.scoped_people()))) or cost_center_id in (select public.scoped_cc_ids()) or custodian_id in (select public.my_emp_ids()));
    else return query select x.id from public.fixed_assets x where x.company_id = any(c) and x.id = p_id and ((cost_center_id is null and (custodian_id is null or custodian_id in (select public.scoped_people()))) or cost_center_id in (select public.scoped_cc_ids()) or custodian_id in (select public.my_emp_ids())); end if;
  elsif p_table = 'goods_receipts' then
    if p_id is null then return query select x.id from public.goods_receipts x where x.company_id = any(c) and (order_id in (select public.scoped_docs('purchase_orders')) or warehouse_id in (select public.scoped_wh_ids()) or (order_id is null and warehouse_id is null));
    else return query select x.id from public.goods_receipts x where x.company_id = any(c) and x.id = p_id and ((x.order_id is not null and exists(select 1 from public.scoped_docs('purchase_orders', x.order_id))) or warehouse_id in (select public.scoped_wh_ids()) or (order_id is null and warehouse_id is null)); end if;
  elsif p_table = 'ic_cn_docs' then
    if p_id is null then return query select x.id from public.ic_cn_docs x where x.company_id = any(c) and (ic_doc_id in (select public.scoped_docs('ic_docs')));
    else return query select x.id from public.ic_cn_docs x where x.company_id = any(c) and x.id = p_id and ((x.ic_doc_id is not null and exists(select 1 from public.scoped_docs('ic_docs', x.ic_doc_id)))); end if;
  elsif p_table = 'ic_docs' then
    if p_id is null then return query select x.id from public.ic_docs x where x.company_id = any(c) and (bill_id is null or bill_id in (select public.scoped_docs('purchase_bills')) or src_invoice in (select public.scoped_docs('sales_invoices')));
    else return query select x.id from public.ic_docs x where x.company_id = any(c) and x.id = p_id and (bill_id is null or (x.bill_id is not null and exists(select 1 from public.scoped_docs('purchase_bills', x.bill_id))) or (x.src_invoice is not null and exists(select 1 from public.scoped_docs('sales_invoices', x.src_invoice)))); end if;
  elsif p_table = 'job_openings' then
    if p_id is null then return query select x.id from public.job_openings x where x.company_id = any(c) and ((position_id is null or position_id in (select public.scoped_docs('positions'))));
    else return query select x.id from public.job_openings x where x.company_id = any(c) and x.id = p_id and ((position_id is null or (x.position_id is not null and exists(select 1 from public.scoped_docs('positions', x.position_id))))); end if;
  elsif p_table = 'journal_entries' then
    if p_id is null then return query select x.id from public.journal_entries x where x.company_id = any(c) and (branch_ids && array(select public.scoped_branch_ids()));
    else return query select x.id from public.journal_entries x where x.company_id = any(c) and x.id = p_id and (branch_ids && array(select public.scoped_branch_ids())); end if;
  elsif p_table = 'kitchen_tickets' then
    if p_id is null then return query select x.id from public.kitchen_tickets x where x.company_id = any(c) and ((order_id is null or order_id in (select public.scoped_docs('pos_orders'))));
    else return query select x.id from public.kitchen_tickets x where x.company_id = any(c) and x.id = p_id and ((order_id is null or (x.order_id is not null and exists(select 1 from public.scoped_docs('pos_orders', x.order_id))))); end if;
  elsif p_table = 'leases' then
    if p_id is null then return query select x.id from public.leases x where x.company_id = any(c) and ((cost_center_id is null or cost_center_id in (select public.scoped_cc_ids())));
    else return query select x.id from public.leases x where x.company_id = any(c) and x.id = p_id and ((cost_center_id is null or cost_center_id in (select public.scoped_cc_ids()))); end if;
  elsif p_table = 'letters_of_credit' then
    if p_id is null then return query select x.id from public.letters_of_credit x where x.company_id = any(c) and ((order_id is null or order_id in (select public.scoped_docs('purchase_orders'))));
    else return query select x.id from public.letters_of_credit x where x.company_id = any(c) and x.id = p_id and ((order_id is null or (x.order_id is not null and exists(select 1 from public.scoped_docs('purchase_orders', x.order_id))))); end if;
  elsif p_table = 'mail_applications' then
    if p_id is null then return query select x.id from public.mail_applications x where x.company_id = any(c) and (candidate_id is null or candidate_id in (select public.scoped_rows('candidates')));
    else return query select x.id from public.mail_applications x where x.company_id = any(c) and x.id = p_id and (candidate_id is null or candidate_id in (select public.scoped_rows('candidates'))); end if;
  elsif p_table = 'maint_orders' then
    if p_id is null then return query select x.id from public.maint_orders x where x.company_id = any(c) and (branch_id is null or branch_id in (select public.scoped_branch_ids()) or assignee_id in (select public.my_emp_ids()) or reported_by = (select auth.uid()));
    else return query select x.id from public.maint_orders x where x.company_id = any(c) and x.id = p_id and (branch_id is null or branch_id in (select public.scoped_branch_ids()) or assignee_id in (select public.my_emp_ids()) or reported_by = (select auth.uid())); end if;
  elsif p_table = 'maint_parts' then
    if p_id is null then return query select x.id from public.maint_parts x where x.company_id = any(c) and ((order_id is null or order_id in (select public.scoped_docs('maint_orders'))));
    else return query select x.id from public.maint_parts x where x.company_id = any(c) and x.id = p_id and ((order_id is null or (x.order_id is not null and exists(select 1 from public.scoped_docs('maint_orders', x.order_id))))); end if;
  elsif p_table = 'maint_plans' then
    if p_id is null then return query select x.id from public.maint_plans x where x.company_id = any(c) and ((asset_id is null or asset_id in (select public.scoped_docs('fixed_assets'))) or assignee_id in (select public.my_emp_ids()));
    else return query select x.id from public.maint_plans x where x.company_id = any(c) and x.id = p_id and ((asset_id is null or (x.asset_id is not null and exists(select 1 from public.scoped_docs('fixed_assets', x.asset_id)))) or assignee_id in (select public.my_emp_ids())); end if;
  elsif p_table = 'oee_shifts' then
    if p_id is null then return query select x.id from public.oee_shifts x where x.company_id = any(c) and ((mo_id is null or mo_id in (select public.scoped_docs('production_orders'))));
    else return query select x.id from public.oee_shifts x where x.company_id = any(c) and x.id = p_id and ((mo_id is null or (x.mo_id is not null and exists(select 1 from public.scoped_docs('production_orders', x.mo_id))))); end if;
  elsif p_table = 'payment_batches' then
    if p_id is null then return query select x.id from public.payment_batches x where x.company_id = any(c) and (created_by = (select auth.uid()) or not exists(select 1 from jsonb_array_elements(case when jsonb_typeof(items) = 'array' then items else '[]' end) i where nullif(i->>'bill', '')::uuid not in (select public.scoped_docs('purchase_bills'))));
    else return query select x.id from public.payment_batches x where x.company_id = any(c) and x.id = p_id and (created_by = (select auth.uid()) or not exists(select 1 from jsonb_array_elements(case when jsonb_typeof(items) = 'array' then items else '[]' end) i where nullif(i->>'bill', '')::uuid not in (select public.scoped_docs('purchase_bills')))); end if;
  elsif p_table = 'payments' then
    if p_id is null then return query select x.id from public.payments x where x.company_id = any(c) and (branch_id in (select public.scoped_branch_ids()));
    else return query select x.id from public.payments x where x.company_id = any(c) and x.id = p_id and (branch_id in (select public.scoped_branch_ids())); end if;
  elsif p_table = 'pos_orders' then
    if p_id is null then return query select x.id from public.pos_orders x where x.company_id = any(c) and (invoice_id is null or invoice_id in (select public.scoped_docs('sales_invoices')) or opened_by = (select auth.uid()));
    else return query select x.id from public.pos_orders x where x.company_id = any(c) and x.id = p_id and (invoice_id is null or (x.invoice_id is not null and exists(select 1 from public.scoped_docs('sales_invoices', x.invoice_id))) or opened_by = (select auth.uid())); end if;
  elsif p_table = 'pos_shifts' then
    if p_id is null then return query select x.id from public.pos_shifts x where x.company_id = any(c) and (warehouse_id is null or warehouse_id in (select public.scoped_wh_ids()) or opened_by = (select auth.uid()));
    else return query select x.id from public.pos_shifts x where x.company_id = any(c) and x.id = p_id and (warehouse_id is null or warehouse_id in (select public.scoped_wh_ids()) or opened_by = (select auth.uid())); end if;
  elsif p_table = 'positions' then
    if p_id is null then return query select x.id from public.positions x where x.company_id = any(c) and (branch_id is null or branch_id in (select public.scoped_branch_ids()));
    else return query select x.id from public.positions x where x.company_id = any(c) and x.id = p_id and (branch_id is null or branch_id in (select public.scoped_branch_ids())); end if;
  elsif p_table = 'prepaid_schedules' then
    if p_id is null then return query select x.id from public.prepaid_schedules x where x.company_id = any(c) and ((cost_center_id is null or cost_center_id in (select public.scoped_cc_ids())));
    else return query select x.id from public.prepaid_schedules x where x.company_id = any(c) and x.id = p_id and ((cost_center_id is null or cost_center_id in (select public.scoped_cc_ids()))); end if;
  elsif p_table = 'production_orders' then
    if p_id is null then return query select x.id from public.production_orders x where x.company_id = any(c) and (warehouse_id is null or warehouse_id in (select public.scoped_wh_ids()));
    else return query select x.id from public.production_orders x where x.company_id = any(c) and x.id = p_id and (warehouse_id is null or warehouse_id in (select public.scoped_wh_ids())); end if;
  elsif p_table = 'project_baselines' then
    if p_id is null then return query select x.id from public.project_baselines x where x.company_id = any(c) and ((project_id is null or project_id in (select public.scoped_docs('projects'))));
    else return query select x.id from public.project_baselines x where x.company_id = any(c) and x.id = p_id and ((project_id is null or (x.project_id is not null and exists(select 1 from public.scoped_docs('projects', x.project_id))))); end if;
  elsif p_table = 'project_change_orders' then
    if p_id is null then return query select x.id from public.project_change_orders x where x.company_id = any(c) and ((project_id is null or project_id in (select public.scoped_docs('projects'))));
    else return query select x.id from public.project_change_orders x where x.company_id = any(c) and x.id = p_id and ((project_id is null or (x.project_id is not null and exists(select 1 from public.scoped_docs('projects', x.project_id))))); end if;
  elsif p_table = 'project_claims' then
    if p_id is null then return query select x.id from public.project_claims x where x.company_id = any(c) and ((project_id is null or project_id in (select public.scoped_docs('projects'))));
    else return query select x.id from public.project_claims x where x.company_id = any(c) and x.id = p_id and ((project_id is null or (x.project_id is not null and exists(select 1 from public.scoped_docs('projects', x.project_id))))); end if;
  elsif p_table = 'project_eot_claims' then
    if p_id is null then return query select x.id from public.project_eot_claims x where x.company_id = any(c) and ((project_id is null or project_id in (select public.scoped_docs('projects'))));
    else return query select x.id from public.project_eot_claims x where x.company_id = any(c) and x.id = p_id and ((project_id is null or (x.project_id is not null and exists(select 1 from public.scoped_docs('projects', x.project_id))))); end if;
  elsif p_table = 'project_inspections' then
    if p_id is null then return query select x.id from public.project_inspections x where x.company_id = any(c) and ((project_id is null or project_id in (select public.scoped_docs('projects'))));
    else return query select x.id from public.project_inspections x where x.company_id = any(c) and x.id = p_id and ((project_id is null or (x.project_id is not null and exists(select 1 from public.scoped_docs('projects', x.project_id))))); end if;
  elsif p_table = 'project_issues' then
    if p_id is null then return query select x.id from public.project_issues x where x.company_id = any(c) and ((project_id is null or project_id in (select public.scoped_docs('projects'))) or owner_emp in (select public.my_emp_ids()));
    else return query select x.id from public.project_issues x where x.company_id = any(c) and x.id = p_id and ((project_id is null or (x.project_id is not null and exists(select 1 from public.scoped_docs('projects', x.project_id)))) or owner_emp in (select public.my_emp_ids())); end if;
  elsif p_table = 'project_itps' then
    if p_id is null then return query select x.id from public.project_itps x where x.company_id = any(c) and ((project_id is null or project_id in (select public.scoped_docs('projects'))));
    else return query select x.id from public.project_itps x where x.company_id = any(c) and x.id = p_id and ((project_id is null or (x.project_id is not null and exists(select 1 from public.scoped_docs('projects', x.project_id))))); end if;
  elsif p_table = 'project_material_requests' then
    if p_id is null then return query select x.id from public.project_material_requests x where x.company_id = any(c) and ((project_id is null or project_id in (select public.scoped_docs('projects'))) or created_by = (select auth.uid()));
    else return query select x.id from public.project_material_requests x where x.company_id = any(c) and x.id = p_id and ((project_id is null or (x.project_id is not null and exists(select 1 from public.scoped_docs('projects', x.project_id)))) or created_by = (select auth.uid())); end if;
  elsif p_table = 'project_milestones' then
    if p_id is null then return query select x.id from public.project_milestones x where x.company_id = any(c) and ((project_id is null or project_id in (select public.scoped_docs('projects'))));
    else return query select x.id from public.project_milestones x where x.company_id = any(c) and x.id = p_id and ((project_id is null or (x.project_id is not null and exists(select 1 from public.scoped_docs('projects', x.project_id))))); end if;
  elsif p_table = 'project_requests' then
    if p_id is null then return query select x.id from public.project_requests x where x.company_id = any(c) and ((project_id is null or project_id in (select public.scoped_docs('projects'))) or requested_by = (select auth.uid()) or sponsor_emp in (select public.my_emp_ids()));
    else return query select x.id from public.project_requests x where x.company_id = any(c) and x.id = p_id and ((project_id is null or (x.project_id is not null and exists(select 1 from public.scoped_docs('projects', x.project_id)))) or requested_by = (select auth.uid()) or sponsor_emp in (select public.my_emp_ids())); end if;
  elsif p_table = 'project_stakeholders' then
    if p_id is null then return query select x.id from public.project_stakeholders x where x.company_id = any(c) and ((project_id is null or project_id in (select public.scoped_docs('projects'))) or employee_id in (select public.my_emp_ids()));
    else return query select x.id from public.project_stakeholders x where x.company_id = any(c) and x.id = p_id and ((project_id is null or (x.project_id is not null and exists(select 1 from public.scoped_docs('projects', x.project_id)))) or employee_id in (select public.my_emp_ids())); end if;
  elsif p_table = 'project_status_reports' then
    if p_id is null then return query select x.id from public.project_status_reports x where x.company_id = any(c) and ((project_id is null or project_id in (select public.scoped_docs('projects'))));
    else return query select x.id from public.project_status_reports x where x.company_id = any(c) and x.id = p_id and ((project_id is null or (x.project_id is not null and exists(select 1 from public.scoped_docs('projects', x.project_id))))); end if;
  elsif p_table = 'project_submittals' then
    if p_id is null then return query select x.id from public.project_submittals x where x.company_id = any(c) and ((project_id is null or project_id in (select public.scoped_docs('projects'))));
    else return query select x.id from public.project_submittals x where x.company_id = any(c) and x.id = p_id and ((project_id is null or (x.project_id is not null and exists(select 1 from public.scoped_docs('projects', x.project_id))))); end if;
  elsif p_table = 'projects' then
    if p_id is null then return query select x.id from public.projects x where x.company_id = any(c) and (cost_center_id is null or cost_center_id in (select public.scoped_cc_ids()) or manager_id in (select public.my_emp_ids()) or id in (select public.member_projects()));
    else return query select x.id from public.projects x where x.company_id = any(c) and x.id = p_id and (cost_center_id is null or cost_center_id in (select public.scoped_cc_ids()) or manager_id in (select public.my_emp_ids()) or id in (select public.member_projects())); end if;
  elsif p_table = 'purchase_bills' then
    if p_id is null then return query select x.id from public.purchase_bills x where x.company_id = any(c) and (branch_id in (select public.scoped_branch_ids()));
    else return query select x.id from public.purchase_bills x where x.company_id = any(c) and x.id = p_id and (branch_id in (select public.scoped_branch_ids())); end if;
  elsif p_table = 'purchase_orders' then
    if p_id is null then return query select x.id from public.purchase_orders x where x.company_id = any(c) and (branch_id in (select public.scoped_branch_ids()));
    else return query select x.id from public.purchase_orders x where x.company_id = any(c) and x.id = p_id and (branch_id in (select public.scoped_branch_ids())); end if;
  elsif p_table = 'qc_inspections' then
    if p_id is null then return query select x.id from public.qc_inspections x where x.company_id = any(c) and (ref_id is null or ref_kind = 'other' or ref_id in (select public.scoped_docs('goods_receipts')) or ref_id in (select public.scoped_docs('delivery_notes')) or ref_id in (select public.scoped_docs('production_orders')) or inspector = (select auth.uid()));
    else return query select x.id from public.qc_inspections x where x.company_id = any(c) and x.id = p_id and (ref_id is null or ref_kind = 'other' or (x.ref_id is not null and exists(select 1 from public.scoped_docs('goods_receipts', x.ref_id))) or (x.ref_id is not null and exists(select 1 from public.scoped_docs('delivery_notes', x.ref_id))) or (x.ref_id is not null and exists(select 1 from public.scoped_docs('production_orders', x.ref_id))) or inspector = (select auth.uid())); end if;
  elsif p_table = 'rd_caps' then
    if p_id is null then return query select x.id from public.rd_caps x where x.company_id = any(c) and ((project_id is null or project_id in (select public.scoped_docs('projects'))));
    else return query select x.id from public.rd_caps x where x.company_id = any(c) and x.id = p_id and ((project_id is null or (x.project_id is not null and exists(select 1 from public.scoped_docs('projects', x.project_id))))); end if;
  elsif p_table = 'rd_grant_items' then
    if p_id is null then return query select x.id from public.rd_grant_items x where x.company_id = any(c) and ((grant_id is null or grant_id in (select public.scoped_docs('rd_grants'))));
    else return query select x.id from public.rd_grant_items x where x.company_id = any(c) and x.id = p_id and ((grant_id is null or (x.grant_id is not null and exists(select 1 from public.scoped_docs('rd_grants', x.grant_id))))); end if;
  elsif p_table = 'rd_grants' then
    if p_id is null then return query select x.id from public.rd_grants x where x.company_id = any(c) and ((project_id is null or project_id in (select public.scoped_docs('projects'))));
    else return query select x.id from public.rd_grants x where x.company_id = any(c) and x.id = p_id and ((project_id is null or (x.project_id is not null and exists(select 1 from public.scoped_docs('projects', x.project_id))))); end if;
  elsif p_table = 'recurring_invoices' then
    if p_id is null then return query select x.id from public.recurring_invoices x where x.company_id = any(c) and ((last_invoice_id is null or last_invoice_id in (select public.scoped_docs('sales_invoices'))));
    else return query select x.id from public.recurring_invoices x where x.company_id = any(c) and x.id = p_id and ((last_invoice_id is null or (x.last_invoice_id is not null and exists(select 1 from public.scoped_docs('sales_invoices', x.last_invoice_id))))); end if;
  elsif p_table = 'rentals' then
    if p_id is null then return query select x.id from public.rentals x where x.company_id = any(c) and ((invoice_id is null or invoice_id in (select public.scoped_docs('sales_invoices'))));
    else return query select x.id from public.rentals x where x.company_id = any(c) and x.id = p_id and ((invoice_id is null or (x.invoice_id is not null and exists(select 1 from public.scoped_docs('sales_invoices', x.invoice_id))))); end if;
  elsif p_table = 'requests' then
    if p_id is null then return query select x.id from public.requests x where x.company_id = any(c) and (employee_id in (select public.scoped_people()));
    else return query select x.id from public.requests x where x.company_id = any(c) and x.id = p_id and (employee_id in (select public.scoped_people())); end if;
  elsif p_table = 'rett_records' then
    if p_id is null then return query select x.id from public.rett_records x where x.company_id = any(c) and ((asset_id is null or asset_id in (select public.scoped_docs('fixed_assets'))));
    else return query select x.id from public.rett_records x where x.company_id = any(c) and x.id = p_id and ((asset_id is null or (x.asset_id is not null and exists(select 1 from public.scoped_docs('fixed_assets', x.asset_id))))); end if;
  elsif p_table = 'reviews' then
    if p_id is null then return query select x.id from public.reviews x where x.company_id = any(c) and (employee_id in (select public.scoped_people()));
    else return query select x.id from public.reviews x where x.company_id = any(c) and x.id = p_id and (employee_id in (select public.scoped_people())); end if;
  elsif p_table = 'rfq_quotes' then
    if p_id is null then return query select x.id from public.rfq_quotes x where x.company_id = any(c) and ((rfq_id is null or rfq_id in (select public.scoped_docs('rfqs'))));
    else return query select x.id from public.rfq_quotes x where x.company_id = any(c) and x.id = p_id and ((rfq_id is null or (x.rfq_id is not null and exists(select 1 from public.scoped_docs('rfqs', x.rfq_id))))); end if;
  elsif p_table = 'rfqs' then
    if p_id is null then return query select x.id from public.rfqs x where x.company_id = any(c) and (((request_id is null or request_id in (select public.scoped_docs('requests'))) and (po_id is null or po_id in (select public.scoped_docs('purchase_orders')))) or request_id in (select public.scoped_docs('requests')) or created_by = (select auth.uid()) or id in (select public.my_tender_ids()));
    else return query select x.id from public.rfqs x where x.company_id = any(c) and x.id = p_id and (((request_id is null or (x.request_id is not null and exists(select 1 from public.scoped_docs('requests', x.request_id)))) and (po_id is null or (x.po_id is not null and exists(select 1 from public.scoped_docs('purchase_orders', x.po_id))))) or (x.request_id is not null and exists(select 1 from public.scoped_docs('requests', x.request_id))) or created_by = (select auth.uid()) or id in (select public.my_tender_ids())); end if;
  elsif p_table = 'sales_blankets' then
    if p_id is null then return query select x.id from public.sales_blankets x where x.company_id = any(c) and (branch_id is null or branch_id in (select public.scoped_branch_ids()));
    else return query select x.id from public.sales_blankets x where x.company_id = any(c) and x.id = p_id and (branch_id is null or branch_id in (select public.scoped_branch_ids())); end if;
  elsif p_table = 'sales_invoices' then
    if p_id is null then return query select x.id from public.sales_invoices x where x.company_id = any(c) and (branch_id in (select public.scoped_branch_ids()));
    else return query select x.id from public.sales_invoices x where x.company_id = any(c) and x.id = p_id and (branch_id in (select public.scoped_branch_ids())); end if;
  elsif p_table = 'sales_orders' then
    if p_id is null then return query select x.id from public.sales_orders x where x.company_id = any(c) and (branch_id in (select public.scoped_branch_ids()));
    else return query select x.id from public.sales_orders x where x.company_id = any(c) and x.id = p_id and (branch_id in (select public.scoped_branch_ids())); end if;
  elsif p_table = 'service_tickets' then
    if p_id is null then return query select x.id from public.service_tickets x where x.company_id = any(c) and (branch_id is null or branch_id in (select public.scoped_branch_ids()));
    else return query select x.id from public.service_tickets x where x.company_id = any(c) and x.id = p_id and (branch_id is null or branch_id in (select public.scoped_branch_ids())); end if;
  elsif p_table = 'shift_swaps' then
    if p_id is null then return query select x.id from public.shift_swaps x where x.company_id = any(c) and (from_emp in (select public.scoped_people()) or to_emp in (select public.scoped_people()));
    else return query select x.id from public.shift_swaps x where x.company_id = any(c) and x.id = p_id and (from_emp in (select public.scoped_people()) or to_emp in (select public.scoped_people())); end if;
  elsif p_table = 'shop_orders' then
    if p_id is null then return query select x.id from public.shop_orders x where x.company_id = any(c) and ((order_id is null or order_id in (select public.scoped_docs('sales_orders'))));
    else return query select x.id from public.shop_orders x where x.company_id = any(c) and x.id = p_id and ((order_id is null or (x.order_id is not null and exists(select 1 from public.scoped_docs('sales_orders', x.order_id))))); end if;
  elsif p_table = 'stock_counts' then
    if p_id is null then return query select x.id from public.stock_counts x where x.company_id = any(c) and (warehouse_id is null or warehouse_id in (select public.scoped_wh_ids()) or counters && array(select public.my_emp_ids()) or (select auth.uid()) = any(counters));
    else return query select x.id from public.stock_counts x where x.company_id = any(c) and x.id = p_id and (warehouse_id is null or warehouse_id in (select public.scoped_wh_ids()) or counters && array(select public.my_emp_ids()) or (select auth.uid()) = any(counters)); end if;
  elsif p_table = 'stock_transfers' then
    if p_id is null then return query select x.id from public.stock_transfers x where x.company_id = any(c) and (from_wh in (select public.scoped_wh_ids()) or to_wh in (select public.scoped_wh_ids()));
    else return query select x.id from public.stock_transfers x where x.company_id = any(c) and x.id = p_id and (from_wh in (select public.scoped_wh_ids()) or to_wh in (select public.scoped_wh_ids())); end if;
  elsif p_table = 'store_orders' then
    if p_id is null then return query select x.id from public.store_orders x where x.company_id = any(c) and ((shop_order_id is null or shop_order_id in (select public.scoped_docs('shop_orders'))));
    else return query select x.id from public.store_orders x where x.company_id = any(c) and x.id = p_id and ((shop_order_id is null or (x.shop_order_id is not null and exists(select 1 from public.scoped_docs('shop_orders', x.shop_order_id))))); end if;
  elsif p_table = 'subcontracts' then
    if p_id is null then return query select x.id from public.subcontracts x where x.company_id = any(c) and ((project_id is null or project_id in (select public.scoped_docs('projects'))));
    else return query select x.id from public.subcontracts x where x.company_id = any(c) and x.id = p_id and ((project_id is null or (x.project_id is not null and exists(select 1 from public.scoped_docs('projects', x.project_id))))); end if;
  elsif p_table = 'succession_plans' then
    if p_id is null then return query select x.id from public.succession_plans x where x.company_id = any(c) and ((incumbent_id is null or incumbent_id in (select public.scoped_people())));
    else return query select x.id from public.succession_plans x where x.company_id = any(c) and x.id = p_id and ((incumbent_id is null or incumbent_id in (select public.scoped_people()))); end if;
  elsif p_table = 'supplier_inbox' then
    if p_id is null then return query select x.id from public.supplier_inbox x where x.company_id = any(c) and (((order_id is null or order_id in (select public.scoped_docs('purchase_orders'))) and (bill_id is null or bill_id in (select public.scoped_docs('purchase_bills')))) or created_by = (select auth.uid()));
    else return query select x.id from public.supplier_inbox x where x.company_id = any(c) and x.id = p_id and (((order_id is null or (x.order_id is not null and exists(select 1 from public.scoped_docs('purchase_orders', x.order_id)))) and (bill_id is null or (x.bill_id is not null and exists(select 1 from public.scoped_docs('purchase_bills', x.bill_id))))) or created_by = (select auth.uid())); end if;
  elsif p_table = 'supplier_returns' then
    if p_id is null then return query select x.id from public.supplier_returns x where x.company_id = any(c) and (order_id in (select public.scoped_docs('purchase_orders')) or warehouse_id in (select public.scoped_wh_ids()) or (order_id is null and warehouse_id is null));
    else return query select x.id from public.supplier_returns x where x.company_id = any(c) and x.id = p_id and ((x.order_id is not null and exists(select 1 from public.scoped_docs('purchase_orders', x.order_id))) or warehouse_id in (select public.scoped_wh_ids()) or (order_id is null and warehouse_id is null)); end if;
  elsif p_table = 'svc_jobs' then
    if p_id is null then return query select x.id from public.svc_jobs x where x.company_id = any(c) and (request_id is null or request_id in (select public.scoped_docs('requests')) or (select auth.uid()) = any(team) or taken_by = (select auth.uid()));
    else return query select x.id from public.svc_jobs x where x.company_id = any(c) and x.id = p_id and (request_id is null or (x.request_id is not null and exists(select 1 from public.scoped_docs('requests', x.request_id))) or (select auth.uid()) = any(team) or taken_by = (select auth.uid())); end if;
  elsif p_table = 'tax_assessments' then
    if p_id is null then return query select x.id from public.tax_assessments x where x.company_id = any(c) and ((entry_id is null or entry_id in (select public.scoped_docs('journal_entries'))));
    else return query select x.id from public.tax_assessments x where x.company_id = any(c) and x.id = p_id and ((entry_id is null or (x.entry_id is not null and exists(select 1 from public.scoped_docs('journal_entries', x.entry_id))))); end if;
  elsif p_table = 'trainings' then
    if p_id is null then return query select x.id from public.trainings x where x.company_id = any(c) and (branch_id is null or branch_id in (select public.scoped_branch_ids()));
    else return query select x.id from public.trainings x where x.company_id = any(c) and x.id = p_id and (branch_id is null or branch_id in (select public.scoped_branch_ids())); end if;
  elsif p_table = 'vehicles' then
    if p_id is null then return query select x.id from public.vehicles x where x.company_id = any(c) and ((driver_id is null or driver_id in (select public.scoped_people())));
    else return query select x.id from public.vehicles x where x.company_id = any(c) and x.id = p_id and ((driver_id is null or driver_id in (select public.scoped_people()))); end if;
  elsif p_table = 'warehouses' then
    if p_id is null then return query select x.id from public.warehouses x where x.company_id = any(c) and (branch_id in (select public.scoped_branch_ids()));
    else return query select x.id from public.warehouses x where x.company_id = any(c) and x.id = p_id and (branch_id in (select public.scoped_branch_ids())); end if;
  elsif p_table = 'wht_records' then
    if p_id is null then return query select x.id from public.wht_records x where x.company_id = any(c) and ((bill_id is null or bill_id in (select public.scoped_docs('purchase_bills'))) and (payment_id is null or payment_id in (select public.scoped_docs('payments'))));
    else return query select x.id from public.wht_records x where x.company_id = any(c) and x.id = p_id and ((bill_id is null or (x.bill_id is not null and exists(select 1 from public.scoped_docs('purchase_bills', x.bill_id)))) and (payment_id is null or (x.payment_id is not null and exists(select 1 from public.scoped_docs('payments', x.payment_id))))); end if;
  elsif p_table = 'work_permits' then
    if p_id is null then return query select x.id from public.work_permits x where x.company_id = any(c) and ((project_id is null or project_id in (select public.scoped_docs('projects'))) or requested_by in (select public.my_emp_ids()) or approved_by in (select public.my_emp_ids()) or created_by = (select auth.uid()));
    else return query select x.id from public.work_permits x where x.company_id = any(c) and x.id = p_id and ((project_id is null or (x.project_id is not null and exists(select 1 from public.scoped_docs('projects', x.project_id)))) or requested_by in (select public.my_emp_ids()) or approved_by in (select public.my_emp_ids()) or created_by = (select auth.uid())); end if;
  else raise exception 'scoped_docs: %', p_table; end if;
end $$;
-- his tasks and risks as they stood before the statement that is changing them (a stable function does not see its changes); away: in a project
-- of another branch, where only the name lets him in
create or replace function public.my_named_rows(p_table text) returns table(id uuid, project_id uuid, away boolean) language sql stable security definer set search_path = public as $$
  with r as (select t.company_id, t.id, t.project_id from public.project_tasks t where p_table = 'project_tasks' and t.assignee_id in (select public.my_emp_ids())
    union all select t.company_id, t.id, t.project_id from public.project_risks t where p_table = 'project_risks' and t.owner_id in (select public.my_emp_ids()))
  select r.id, r.project_id, not (r.company_id in (select public.unscoped_cos()) or coalesce(r.project_id in (select public.scoped_docs('projects')), true)) from r
$$;
revoke all on function public.scoped_cc_ids(), public.member_projects(), public.my_till_notes(), public.my_ship_whs(), public.my_named_rows(text), public.scoped_docs(text, uuid) from public, anon;
grant execute on function public.scoped_cc_ids(), public.member_projects(), public.my_till_notes(), public.my_ship_whs(), public.my_named_rows(text), public.scoped_docs(text, uuid) to authenticated;

/* ================= 2. the rules ================= */
do $$
declare r record; x text; c text;
begin
  for r in select * from (values
    -- by its cost centre; one without a branch, or none, is the company's
    ('fixed_assets', '(cost_center_id is null and (custodian_id is null or custodian_id in (select public.scoped_people()))) or cost_center_id in (select public.scoped_cc_ids())'),
    ('asset_counts', '(cost_center_id is null or cost_center_id in (select public.scoped_cc_ids()))'),
    ('budgets', '(cost_center_id is null or cost_center_id in (select public.scoped_cc_ids()))'),
    ('capex_budgets', '(cost_center_id is null or cost_center_id in (select public.scoped_cc_ids()))'),
    ('budget_subs', 'cost_center_id is null or cost_center_id in (select public.scoped_cc_ids()) or owner_user = (select auth.uid()) or submitted_by = (select auth.uid())'),
    ('budget_revisions', '(from_cc is null or from_cc in (select public.scoped_cc_ids())) and (to_cc is null or to_cc in (select public.scoped_cc_ids()))'),
    ('alloc_rules', '(source_cc is null or source_cc in (select public.scoped_cc_ids()))'),
    ('cwip_projects', '(cost_center_id is null or cost_center_id in (select public.scoped_cc_ids()))'),
    ('leases', '(cost_center_id is null or cost_center_id in (select public.scoped_cc_ids()))'),
    ('prepaid_schedules', '(cost_center_id is null or cost_center_id in (select public.scoped_cc_ids()))'),
    ('purch_plan_lines', '(cost_center_id is null or cost_center_id in (select public.scoped_cc_ids()))'),
    ('deferred_schedules', '(cost_center_id is null or cost_center_id in (select public.scoped_cc_ids())) and (invoice_id is null or invoice_id in (select public.scoped_docs(''sales_invoices'')))'),
    ('projects', 'cost_center_id is null or cost_center_id in (select public.scoped_cc_ids()) or manager_id in (select public.my_emp_ids()) or id in (select public.member_projects())'),
    -- by the store, or by the order it answers
    ('delivery_notes', 'order_id in (select public.scoped_docs(''sales_orders'')) or warehouse_id in (select public.scoped_wh_ids()) or driver_id in (select public.my_emp_ids()) or (order_id is null and warehouse_id is null)'),
    ('goods_receipts', 'order_id in (select public.scoped_docs(''purchase_orders'')) or warehouse_id in (select public.scoped_wh_ids()) or (order_id is null and warehouse_id is null)'),
    ('supplier_returns', 'order_id in (select public.scoped_docs(''purchase_orders'')) or warehouse_id in (select public.scoped_wh_ids()) or (order_id is null and warehouse_id is null)'),
    ('stock_counts', 'warehouse_id is null or warehouse_id in (select public.scoped_wh_ids()) or counters && array(select public.my_emp_ids()) or (select auth.uid()) = any(counters)'),
    ('item_serials', '(warehouse_id is null or warehouse_id in (select public.scoped_wh_ids()))'),
    ('stock_batches', '(warehouse_id is null or warehouse_id in (select public.scoped_wh_ids()))'),
    ('pos_shifts', 'warehouse_id is null or warehouse_id in (select public.scoped_wh_ids()) or opened_by = (select auth.uid())'),
    -- by the invoice, the bill, the payment or the order behind it
    ('cheques', '((payment_id is null or payment_id in (select public.scoped_docs(''payments''))) and (invoice_id is null or invoice_id in (select public.scoped_docs(''sales_invoices''))) and (bill_id is null or bill_id in (select public.scoped_docs(''purchase_bills'')))) or created_by = (select auth.uid())'),
    ('letters_of_credit', '(order_id is null or order_id in (select public.scoped_docs(''purchase_orders'')))'),
    ('po_appr_steps', 'order_id in (select public.scoped_docs(''purchase_orders'')) or approver_user = (select auth.uid()) or done_by = (select auth.uid())'),
    ('po_versions', 'order_id in (select public.scoped_docs(''purchase_orders''))'),
    ('pos_offline_sales', '(invoice_id is null or invoice_id in (select public.scoped_docs(''sales_invoices'')))'),
    ('pos_orders', 'invoice_id is null or invoice_id in (select public.scoped_docs(''sales_invoices'')) or opened_by = (select auth.uid())'),
    ('pos_promo_uses', '(invoice_id is null or invoice_id in (select public.scoped_docs(''sales_invoices'')))'),
    ('pos_returns', 'invoice_id is null or invoice_id in (select public.scoped_docs(''sales_invoices'')) or created_by = (select auth.uid())'),
    ('prepay_applications', 'invoice_id in (select public.scoped_docs(''sales_invoices'')) or prepay_id in (select public.scoped_docs(''sales_invoices''))'),
    ('recurring_invoices', '(last_invoice_id is null or last_invoice_id in (select public.scoped_docs(''sales_invoices'')))'),
    ('rentals', '(invoice_id is null or invoice_id in (select public.scoped_docs(''sales_invoices'')))'),
    ('rfqs', '((request_id is null or request_id in (select public.scoped_docs(''requests''))) and (po_id is null or po_id in (select public.scoped_docs(''purchase_orders'')))) or request_id in (select public.scoped_docs(''requests'')) or created_by = (select auth.uid()) or id in (select public.my_tender_ids())'),
    ('supplier_inbox', '((order_id is null or order_id in (select public.scoped_docs(''purchase_orders''))) and (bill_id is null or bill_id in (select public.scoped_docs(''purchase_bills'')))) or created_by = (select auth.uid())'),
    ('vat_bad_debts', '(invoice_id is null or invoice_id in (select public.scoped_docs(''sales_invoices'')))'),
    ('wht_records', '(bill_id is null or bill_id in (select public.scoped_docs(''purchase_bills''))) and (payment_id is null or payment_id in (select public.scoped_docs(''payments'')))'),
    ('tax_assessments', '(entry_id is null or entry_id in (select public.scoped_docs(''journal_entries'')))'),
    ('credit_notes', 'doc_id in (select public.scoped_docs(''sales_invoices'')) or doc_id in (select public.scoped_docs(''purchase_bills''))'),
    ('zatca_docs', 'doc_id in (select public.scoped_docs(''sales_invoices'')) or doc_id in (select public.scoped_docs(''credit_notes'')) or unit in (select public.scoped_branch_ids())'),
    ('shop_orders', '(order_id is null or order_id in (select public.scoped_docs(''sales_orders'')))'),
    ('store_orders', '(shop_order_id is null or shop_order_id in (select public.scoped_docs(''shop_orders'')))'),
    ('payment_batches', 'created_by = (select auth.uid()) or not exists(select 1 from jsonb_array_elements(case when jsonb_typeof(items) = ''array'' then items else ''[]'' end) i where nullif(i->>''bill'', '''')::uuid not in (select public.scoped_docs(''purchase_bills'')))'),
    ('credit_overrides', 'doc_id is null or doc_id in (select public.scoped_docs(''sales_invoices'')) or doc_id in (select public.scoped_docs(''sales_orders''))'),
    ('price_overrides', 'doc_id is null or doc_id in (select public.scoped_docs(''sales_invoices'')) or doc_id in (select public.scoped_docs(''sales_orders''))'),
    ('qc_inspections', 'ref_id is null or ref_kind = ''other'' or ref_id in (select public.scoped_docs(''goods_receipts'')) or ref_id in (select public.scoped_docs(''delivery_notes'')) or ref_id in (select public.scoped_docs(''production_orders''))'),
    ('csat_requests', 'ref_id is null or ref_kind in (''visit'', ''other'') or ref_id in (select public.scoped_docs(''sales_invoices'')) or ref_id in (select public.scoped_docs(''service_tickets'')) or ref_id in (select public.scoped_docs(''delivery_notes''))'),
    ('bank_facilities', '(project_id is null or project_id in (select public.scoped_docs(''projects'')))'),
    -- by the person, the ticket, the position or the course
    ('archive_docs', '(employee_id is null or employee_id in (select public.scoped_people()))'),
    ('record_notes', '(entity = ''employee'' and ref_id in (select public.scoped_people())) or (entity = ''sales'' and (ref_id in (select public.scoped_docs(''sales_invoices'')) or ref_id in (select public.scoped_docs(''sales_orders'')))) or (entity = ''purchase'' and (ref_id in (select public.scoped_docs(''purchase_bills'')) or ref_id in (select public.scoped_docs(''purchase_orders'')))) or (entity = ''project'' and ref_id in (select public.scoped_docs(''projects''))) or entity in (''party'', ''crm'') or created_by = (select auth.uid()) or (select auth.uid()) = any(mentions)'),
    ('vehicles', '(driver_id is null or driver_id in (select public.scoped_people()))'),
    ('vehicle_logs', 'driver_id in (select public.scoped_people()) or (driver_id is null and vehicle_id in (select public.scoped_docs(''vehicles'')))'),
    ('succession_plans', '(incumbent_id is null or incumbent_id in (select public.scoped_people()))'),
    ('shift_swaps', 'from_emp in (select public.scoped_people()) or to_emp in (select public.scoped_people())'),
    ('cod_settlements', 'driver_id is null or driver_id in (select public.scoped_people()) or created_by = (select auth.uid())'),
    ('calibration_changes', 'review_id in (select public.scoped_docs(''reviews''))'),
    ('capa', '(ticket_id is null or ticket_id in (select public.scoped_docs(''service_tickets''))) or owner_emp in (select public.my_emp_ids()) or created_by = (select auth.uid())'),
    ('cs_contract_usage', '(ticket_id is null or ticket_id in (select public.scoped_docs(''service_tickets'')))'),
    ('cs_reg_complaints', '(ticket_id is null or ticket_id in (select public.scoped_docs(''service_tickets''))) or owner_emp in (select public.my_emp_ids())'),
    ('field_jobs', '((assigned_to is null or assigned_to in (select public.scoped_people())) and (ticket_id is null or ticket_id in (select public.scoped_docs(''service_tickets''))))'),
    ('job_openings', '(position_id is null or position_id in (select public.scoped_docs(''positions'')))'),
    ('oee_stops', '(maint_id is null or maint_id in (select public.scoped_docs(''maint_orders'')))'),
    ('svc_jobs', 'request_id is null or request_id in (select public.scoped_docs(''requests'')) or (select auth.uid()) = any(team) or taken_by = (select auth.uid())'),
    ('training_plans', '(training_id is null or training_id in (select public.scoped_docs(''trainings'')))'),
    -- the lines and papers behind them
    ('calib_records', 'device_id is null or device_id in (select public.scoped_docs(''calib_devices''))'),
    ('customer_subscriptions', 'recurring_id is null or recurring_id in (select public.scoped_docs(''recurring_invoices''))'),
    ('supplier_files', 'quote_id is null or quote_id in (select public.scoped_docs(''rfq_quotes''))'),
    ('rd_grant_items', 'grant_id is null or grant_id in (select public.scoped_docs(''rd_grants''))'),
    ('facility_instalments', 'facility_id is null or facility_id in (select public.scoped_docs(''bank_facilities''))'),
    ('asset_depreciation', 'asset_id is null or asset_id in (select public.scoped_docs(''fixed_assets''))'),
    ('maint_plans', 'asset_id is null or asset_id in (select public.scoped_docs(''fixed_assets''))'),
    ('asset_units', 'asset_id is null or asset_id in (select public.scoped_docs(''fixed_assets''))'),
    ('asset_events', 'asset_id is null or asset_id in (select public.scoped_docs(''fixed_assets''))'),
    ('asset_count_lines', 'asset_id is null or asset_id in (select public.scoped_docs(''fixed_assets''))'),
    ('rett_records', 'asset_id is null or asset_id in (select public.scoped_docs(''fixed_assets''))'),
    ('calib_devices', 'asset_id is null or asset_id in (select public.scoped_docs(''fixed_assets''))'),
    ('budget_sub_versions', 'sub_id is null or sub_id in (select public.scoped_docs(''budget_subs''))'),
    ('cwip_costs', 'project_id is null or project_id in (select public.scoped_docs(''cwip_projects''))'),
    ('lease_postings', 'lease_id is null or lease_id in (select public.scoped_docs(''leases''))'),
    ('lc_amendments', 'lc_id is null or lc_id in (select public.scoped_docs(''letters_of_credit''))'),
    ('delivery_trip_stops', 'note_id is null or note_id in (select public.scoped_docs(''delivery_notes''))'),
    ('supplier_return_lines', 'return_id is null or return_id in (select public.scoped_docs(''supplier_returns''))'),
    ('supplier_inbox_files', 'inbox_id is null or inbox_id in (select public.scoped_docs(''supplier_inbox''))'),
    ('kitchen_tickets', 'order_id is null or order_id in (select public.scoped_docs(''pos_orders''))'),
    ('pos_sup_log', 'shift_id is null or shift_id in (select public.scoped_docs(''pos_shifts''))'),
    ('stock_transfer_parcels', 'transfer_id is null or transfer_id in (select public.scoped_docs(''stock_transfers''))'),
    ('stock_transfer_acts', 'transfer_id is null or transfer_id in (select public.scoped_docs(''stock_transfers''))'),
    ('maint_parts', 'order_id is null or order_id in (select public.scoped_docs(''maint_orders''))'),
    ('rfq_quotes', 'rfq_id is null or rfq_id in (select public.scoped_docs(''rfqs''))'),
    ('rfq_invites', 'rfq_id is null or rfq_id in (select public.scoped_docs(''rfqs''))'),
    ('rfq_committee', 'rfq_id is null or rfq_id in (select public.scoped_docs(''rfqs''))'),
    ('rfq_tech_scores', 'rfq_id is null or rfq_id in (select public.scoped_docs(''rfqs''))'),
    ('rfq_criteria', 'rfq_id is null or rfq_id in (select public.scoped_docs(''rfqs''))'),
    ('rfq_awards', 'rfq_id is null or rfq_id in (select public.scoped_docs(''rfqs''))'),
    ('rfq_minutes', 'rfq_id is null or rfq_id in (select public.scoped_docs(''rfqs''))'),
    ('rfq_requests', 'rfq_id is null or rfq_id in (select public.scoped_docs(''rfqs''))'),
    ('mps_lines', 'mo_id is null or mo_id in (select public.scoped_docs(''production_orders''))'),
    ('mo_materials', 'mo_id is null or mo_id in (select public.scoped_docs(''production_orders''))'),
    ('mo_issues', 'mo_id is null or mo_id in (select public.scoped_docs(''production_orders''))'),
    ('mo_issue_lines', 'mo_id is null or mo_id in (select public.scoped_docs(''production_orders''))'),
    ('mo_receipts', 'mo_id is null or mo_id in (select public.scoped_docs(''production_orders''))'),
    ('mo_receipt_lines', 'mo_id is null or mo_id in (select public.scoped_docs(''production_orders''))'),
    ('floor_sessions', 'mo_id is null or mo_id in (select public.scoped_docs(''production_orders''))'),
    ('batch_certs', 'mo_id is null or mo_id in (select public.scoped_docs(''production_orders''))'),
    ('mo_serials', 'mo_id is null or mo_id in (select public.scoped_docs(''production_orders''))'),
    ('oee_shifts', 'mo_id is null or mo_id in (select public.scoped_docs(''production_orders''))'),
    ('project_tasks', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_members', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_milestones', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_boq', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_claims', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_change_orders', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_versions', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_risks', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('subcontracts', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_daily_reports', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_docs', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_rfis', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_material_requests', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_equipment_logs', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_snags', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_meetings', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_budget_lines', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_lessons', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('rd_caps', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('rd_cap_assess', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('rd_grants', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('work_permits', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_requests', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_issues', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_status_reports', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_charters', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_stakeholders', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_comms', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_baselines', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_cal_days', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_shifts', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('resource_bookings', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_budget_versions', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_eot_claims', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_submittals', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_itps', 'project_id is null or project_id in (select public.scoped_docs(''projects''))'),
    ('project_inspections', 'project_id is null or project_id in (select public.scoped_docs(''projects''))')
  ) v(t, x) loop
    x := '(company_id in (select public.unscoped_cos()) or ' || r.x || ')';
    execute format('drop policy if exists branch_scope on public.%I', r.t);
    execute format('create policy branch_scope on public.%I as restrictive for all to authenticated using (%s) with check (%s)', r.t, x, x);
  end loop;
  -- whoever is named on a record of another branch reads it and does what he did on it, and that one only. The name is asked of the row as it
  -- is, never of the row he writes: naming oneself, or moving a row of one's own to a record of another branch, opens nothing
  for r in select * from (values
    ('field_jobs', 'assigned_to in (select public.my_emp_ids()) or created_by = (select auth.uid())'),
    ('fixed_assets', 'custodian_id in (select public.my_emp_ids())'),
    ('maint_plans', 'assignee_id in (select public.my_emp_ids())'),
    ('floor_sessions', 'employee_id in (select public.my_emp_ids())'),
    ('project_requests', 'requested_by = (select auth.uid()) or sponsor_emp in (select public.my_emp_ids())'),
    ('project_issues', 'owner_emp in (select public.my_emp_ids())'),
    ('project_charters', 'sponsor_emp in (select public.my_emp_ids())'),
    ('project_tasks', 'assignee_id in (select public.my_emp_ids())'),
    ('project_risks', 'owner_id in (select public.my_emp_ids())'),
    ('project_stakeholders', 'employee_id in (select public.my_emp_ids())'),
    ('project_comms', 'owner_emp in (select public.my_emp_ids())'),
    ('project_members', 'employee_id in (select public.my_emp_ids())'),
    ('resource_bookings', 'employee_id in (select public.my_emp_ids()) or requested_by = (select auth.uid())'),
    ('work_permits', 'requested_by in (select public.my_emp_ids()) or approved_by in (select public.my_emp_ids()) or created_by = (select auth.uid())'),
    ('project_material_requests', 'created_by = (select auth.uid())'),
    ('project_rfis', 'created_by = (select auth.uid())'),
    ('qc_inspections', 'inspector = (select auth.uid())'),
    ('credit_notes', 'id in (select public.my_till_notes())')
  ) v(t, who) loop
    select replace(replace(p.with_check, chr(10), ' '), '  ', ' ') into strict x from pg_policies p where p.schemaname = 'public' and p.tablename = r.t and p.policyname = 'branch_scope';
    execute format('drop policy branch_scope on public.%I', r.t);
    if r.t in ('project_tasks', 'project_risks') then
      -- these two are saved straight from the screen: he keeps his task or risk up to date in the project it is in; he neither carries it off
      -- to another project nor deletes it
      execute format('create policy branch_scope on public.%1$I as restrictive for all to authenticated using (%2$s or %3$s) with check ((%2$s and id not in (select z.id from public.my_named_rows(%1$L) z where z.away)) or (id, project_id) in (select z.id, z.project_id from public.my_named_rows(%1$L) z))', r.t, x, r.who);
      execute format('drop policy if exists branch_scope_delete on public.%I', r.t);
      execute format('create policy branch_scope_delete on public.%I as restrictive for delete to authenticated using (%s)', r.t, x);
    else
      execute format('create policy branch_scope on public.%I as restrictive for all to authenticated using (%s or %s) with check (%s)', r.t, x, r.who, x);
    end if;
  end loop;
  -- an order of any branch is seen by who works with stock in the store it is delivered from
  alter policy branch_scope on public.sales_orders using (company_id in (select public.unscoped_cos()) or branch_id in (select public.scoped_branch_ids())
    or (kind = 'order' and warehouse_id in (select public.my_ship_whs())));
  -- a document between two companies of a group: whoever sees all of either one, or the invoice or the bill
  x := '(company_id in (select public.unscoped_cos()) or src_company in (select public.unscoped_cos()) or bill_id is null or bill_id in (select public.scoped_docs(''purchase_bills'')) or src_invoice in (select public.scoped_docs(''sales_invoices'')))';
  drop policy if exists branch_scope on public.ic_docs;
  execute 'create policy branch_scope on public.ic_docs as restrictive for all to authenticated using (' || x || ') with check (' || x || ')';
  drop policy if exists branch_scope on public.ic_cn_docs;
  create policy branch_scope on public.ic_cn_docs as restrictive for all to authenticated using (ic_doc_id in (select d.id from public.ic_docs d)) with check (ic_doc_id in (select d.id from public.ic_docs d));
  -- the bank
  foreach c in array array['bank_lines', 'bank_recons', 'bank_cleared'] loop
    execute format('drop policy if exists branch_scope on public.%I', c);
    execute format('create policy branch_scope on public.%I as restrictive for all to authenticated using (company_id in (select public.unscoped_cos())) with check (company_id in (select public.unscoped_cos()))', c);
  end loop;
  -- the pipeline is read by all of sales; a lead or a task of someone in another branch is not changed
  for r in select * from (values ('crm_leads', 'owner_id is null or (company_id, owner_id) in (select z.company_id, z.user_id from public.scoped_users() z)'), ('crm_activities', 'user_id is null or (company_id, user_id) in (select z.company_id, z.user_id from public.scoped_users() z)')) v(t, x) loop
    x := '(company_id in (select public.unscoped_cos()) or ' || r.x || ')';
    foreach c in array array['insert', 'update', 'delete'] loop
      execute format('drop policy if exists %I on public.%I', 'branch_scope_' || c, r.t);
      execute format('create policy %I on public.%I as restrictive for %s to authenticated', 'branch_scope_' || c, r.t, c)
        || case when c <> 'insert' then ' using (' || x || ')' else '' end || case when c <> 'delete' then ' with check (' || x || ')' else '' end;
    end loop;
  end loop;
end $$;

/* ================= 3. the functions that take such a document ================= */
create or replace function public.doc_scope_need(p_table text, p_id uuid, p_say text default null) returns void language plpgsql stable security definer set search_path = public as $$
declare co uuid;
begin
  if p_table is null or p_id is null or not exists(select 1 from public.members m where m.user_id = (select auth.uid()) and cardinality(m.branches) > 0) then return; end if;
  execute format('select t.company_id from public.%I t where t.id = $1', p_table) into co using p_id;
  if co is null or public.branch_scope(co) is null then return; end if;   -- not found, or not limited there: the function says it in its own words
  if not exists(select 1 from public.scoped_docs(p_table, p_id)) then raise exception '%', coalesce(p_say, 'السجل خارج فروعك') using errcode = '42501'; end if;
end $$;
revoke all on function public.doc_scope_need(text, uuid, text) from public, anon, authenticated;
-- who sees whom: a member with a role sees everybody, or only his branches and his own reports
create or replace function public.member_sees_branch(m public.members, p_branch uuid) returns boolean language sql stable set search_path = public as $$
  select p_branch is null or coalesce(cardinality(m.branches), 0) = 0 or m.role in ('owner','admin') or coalesce(m.extra_roles && array['owner','admin'], false)
      or (not coalesce(m.branch_strict, false) and (m.role in ('hr','finance') or coalesce(m.extra_roles && array['hr','finance'], false))) or p_branch = any(m.branches)
$$;
create or replace function public.member_sees(m public.members, p_emp uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select (e.branch_id is not null and public.member_sees_branch(m, e.branch_id)) or public.member_sees_branch(m, gen_random_uuid()) or coalesce(e.manager_id = m.employee_id, false) from public.employees e where e.id = p_emp), true)
$$;
revoke all on function public.member_sees_branch(public.members, uuid), public.member_sees(public.members, uuid) from public, anon, authenticated;
-- somebody of the company today: he has an account in it and his service has not ended
create or replace function public.member_now(p_company uuid, p_user uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.members m where m.company_id = p_company and m.user_id = p_user and public.member_live(m.employee_id, m.role))
$$;
revoke all on function public.member_now(uuid, uuid) from public, anon, authenticated;
-- an order of another branch is picked and shipped by who works with stock in the store it is delivered from (p_wh: the store he picks from)
create or replace function public.ship_scope_need(p_order uuid, p_wh uuid default null) returns void language plpgsql stable security definer set search_path = public as $$
declare o public.sales_orders; w uuid;
begin
  if (select auth.uid()) is null or p_order is null then return; end if;
  select * into o from public.sales_orders where id = p_order;
  if not found then return; end if;
  w := coalesce(o.warehouse_id, (select x.id from public.warehouses x where x.company_id = o.company_id and x.is_default));
  if o.kind = 'order' and coalesce(w in (select public.scoped_wh_ids()), false) and coalesce(p_wh, w) = w and coalesce(public.fin_can(o.company_id, 'stock'), false) then return; end if;
  perform public.doc_scope_need('sales_orders', p_order, 'الأمر من فرع آخر ولا يُسلَّم من مستودع في فروعك: يجهزه ويسلمه من يعمل في مستودع الأمر');
end $$;
-- the branch of a document its writer gave none: his own; for someone limited whose own is empty or not among his branches, that of the
-- till's store, else the first of his branches. Without it the document is out of his sight and he cannot take its payment
create or replace function public.my_doc_branch(p_company uuid) returns uuid language plpgsql stable security definer set search_path = public as $$
declare d uuid; sc uuid[] := public.branch_scope(p_company); t uuid;
begin
  select m.branch_id into d from public.members m where m.company_id = p_company and m.user_id = (select auth.uid());
  if coalesce(cardinality(sc), 0) = 0 or coalesce(d = any(sc), false) then return d; end if;
  select w.branch_id into t from public.pos_shifts s join public.warehouses w on w.id = s.warehouse_id
   where s.id = nullif(current_setting('waad.pos_shift', true), '')::uuid and s.company_id = p_company;
  return case when coalesce(t = any(sc), false) then t else sc[1] end;
end $$;
-- somebody other than the requester can decide this step: he holds it, his account works and he sees the requester's branch
create or replace function public.req_step_held(r public.requests, p text) returns boolean language plpgsql stable security definer set search_path = public as $$
declare who uuid; roles text[] := case p when 'p' then array['hr','admin'] when 'f' then array['finance'] end;
begin
  if p in ('m','n') then
    select case p when 'm' then e.manager_id else b.manager_id end into who from public.employees e left join public.employees b on b.id = e.manager_id where e.id = r.employee_id;
    return who is not null and who is distinct from r.employee_id and exists(select 1 from public.members m where m.company_id = r.company_id and m.employee_id = who and public.member_live(m.employee_id, m.role));
  elsif p in ('u','h') then
    who := case p when 'u' then r.step_user else (select c.hr_manager from public.companies c where c.id = r.company_id) end;
    return who is not null and exists(select 1 from public.members m where m.company_id = r.company_id and m.user_id = who and m.employee_id is distinct from r.employee_id and public.member_live(m.employee_id, m.role));
  elsif p = 'b' then
    return exists(select 1 from public.members m join public.member_perms x on x.company_id = m.company_id and x.user_id = m.user_id and x.perm = 'purch' where m.company_id = r.company_id
      and (m.role = 'accountant' or coalesce('accountant' = any(m.extra_roles), false)) and not (m.role in ('owner','admin','finance') or coalesce(m.extra_roles && array['owner','admin','finance'], false))
      and m.employee_id is distinct from r.employee_id and public.perm_direct(r.company_id, m.user_id, 'purch') and public.member_sees(m, r.employee_id));
  elsif p in ('p','f') then
    return exists(select 1 from public.members m where m.company_id = r.company_id and (m.role = any(roles) or m.extra_roles && roles)
      and m.employee_id is distinct from r.employee_id and public.member_live(m.employee_id, m.role) and public.member_sees(m, r.employee_id));
  elsif p = 'g' then
    return exists(select 1 from public.members m where m.company_id = r.company_id and (m.role = 'owner' or coalesce('owner' = any(m.extra_roles), false)) and m.employee_id is distinct from r.employee_id);
  end if;
  return false;
end $$;
-- who decides a step. When nobody suitable does (none holds it, none sees the requester's branch, or the only one is the requester himself), it
-- goes to the owner; to the admin when the only owner is the requester. Nobody decides his own request, but the owner nobody else can decide
-- for: no other owner or admin, nobody who holds the step, no deputy of his (who decides then in his place). The record says so (req_own_note)
create or replace function public.can_act_self(r public.requests, p text) returns boolean language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(r.company_id);
begin
  if me is not null and me = r.employee_id then
    return coalesce(public.sole_owner_ok(r.company_id, array['owner','admin']), false) and p in ('m','n','u','h','b','p','f','g') and not public.req_step_held(r, p)
      and (coalesce(current_setting('waad.deputy', true), '') = txid_current()::text or not exists(select 1 from public.approval_delegations g join public.members m on m.company_id = g.company_id and m.user_id = g.to_user
        where g.company_id = r.company_id and g.from_user = (select auth.uid()) and g.to_user <> g.from_user and public.riyadh_today() between g.from_date and g.to_date and public.member_live(m.employee_id, m.role)));
  end if;
  if (case p
    when 'm' then me is not null and exists(select 1 from public.employees e where e.id = r.employee_id and e.manager_id = me)
    when 'n' then me is not null and exists(select 1 from public.employees e join public.employees b on b.id = e.manager_id where e.id = r.employee_id and b.manager_id = me)
    when 'u' then r.step_user is not null and r.step_user = (select auth.uid()) and public.is_member(r.company_id)
    when 'h' then exists(select 1 from public.companies c where c.id = r.company_id and c.hr_manager = (select auth.uid())) and public.is_member(r.company_id)
    when 'b' then public.fin_can(r.company_id, 'purch') and public.emps_scope_ok(array[r.employee_id], true) and not public.has_role(r.company_id, array['owner','admin','finance'])
    when 'p' then public.has_role(r.company_id, array['hr','admin']) and public.emps_scope_ok(array[r.employee_id], true)
    when 'f' then public.has_role(r.company_id, array['finance']) and public.emps_scope_ok(array[r.employee_id], true)
    when 'g' then public.has_role(r.company_id, array['owner'])
    else false end) then return true; end if;
  if p is null or p not in ('m','n','u','h','b','p','f','g') then return false; end if;
  if not public.has_role(r.company_id, array['owner']) and not (public.has_role(r.company_id, array['admin']) and (p = 'b' or not public.req_step_held(r, 'g'))) then return false; end if;
  return not public.req_step_held(r, p);
end $$;
-- the owner who decided for himself: written on the action whatever the way it came
create or replace function public.req_own_note() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.action in ('approved','rejected') and exists(select 1 from public.requests r join public.members m on m.company_id = r.company_id and m.user_id = new.actor and m.employee_id = r.employee_id where r.id = new.request_id) then
    new.note := 'قرر المالك في طلبه بنفسه، ولا يوجد غيره من يبت فيه' || coalesce(' · ' || new.note, ''); end if;
  return new;
end $$;
revoke all on function public.req_own_note() from public, anon, authenticated;
drop trigger if exists req_own_note on public.request_actions;
create trigger req_own_note before insert on public.request_actions for each row execute function public.req_own_note();
create or replace function public.request_waiting_on(p_id uuid) returns table(employee_id uuid, full_name text, phone text, step text) language plpgsql stable security definer set search_path = public as $$
declare r public.requests; st text; roles text[];
begin
  perform public.doc_scope_need('requests', p_id);   -- 0373
  select * into r from public.requests where id = p_id;
  if not found then raise exception 'الطلب غير موجود'; end if;
  if not (coalesce(r.employee_id = public.my_employee(r.company_id), false) or public.has_role(r.company_id, array['owner','admin','hr'])) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'pending' then return; end if;
  st := r.route[r.step + 1];
  if st is null then return; end if;
  if not public.req_step_held(r, st) then roles := case when public.req_step_held(r, 'g') then array['owner'] else array['admin'] end;   -- as can_act_self
  elsif st = 'm' then
    return query select m.id, m.full_name, m.phone, st from public.employees e join public.employees m on m.id = e.manager_id where e.id = r.employee_id;
    return;
  elsif st = 'h' then
    return query select x.id, x.full_name, x.phone, st from public.companies c join public.members mb on mb.company_id = c.id and mb.user_id = c.hr_manager
      join public.employees x on x.id = mb.employee_id where c.id = r.company_id;
    return;
  else roles := case st when 'p' then array['hr','admin'] when 'f' then array['finance'] when 'g' then array['owner'] else array[]::text[] end; end if;
  return query select distinct x.id, x.full_name, x.phone, st from public.members mb join public.employees x on x.id = mb.employee_id
    where mb.company_id = r.company_id and (mb.role = any(roles) or mb.extra_roles && roles) and x.id <> r.employee_id and public.member_sees(mb, r.employee_id) and (x.end_date is null or x.end_date >= public.riyadh_today())
    order by x.full_name;
  if not found and public.can_act_self(r, st) then return query select x.id, x.full_name, x.phone, st from public.employees x where x.id = r.employee_id; end if;   -- the only owner, himself
end $$;
revoke all on function public.ship_scope_need(uuid, uuid), public.my_doc_branch(uuid), public.req_step_held(public.requests, text) from public, anon, authenticated;
do $$
declare r record; d text; b int; o oid;
begin
  for r in select x.fn, string_agg('perform public.' || x.ask || ';', ' ' order by x.n) ask from (select v.*, row_number() over () n from (values
    ('asset_addition', 'doc_scope_need(''fixed_assets'', p_asset)'),
    ('asset_change_life', 'doc_scope_need(''fixed_assets'', p_asset)'),
    ('asset_impair', 'doc_scope_need(''fixed_assets'', p_asset)'),
    ('asset_revalue', 'doc_scope_need(''fixed_assets'', p_asset)'),
    ('asset_set_method', 'doc_scope_need(''fixed_assets'', p_asset)'),
    ('asset_units_set', 'doc_scope_need(''fixed_assets'', p_asset)'),
    ('asset_dispose', 'doc_scope_need(''fixed_assets'', p_id)'),
    ('it_asset_link_fa', 'doc_scope_need(''fixed_assets'', p_fa)'),
    ('it_asset_capitalize', 'doc_scope_need(''fixed_assets'', (select zq.fixed_asset_id from public.it_assets zq where zq.id = p_asset))'),
    ('it_asset_dispose', 'doc_scope_need(''fixed_assets'', (select zq.fixed_asset_id from public.it_assets zq where zq.id = p_asset))'),
    ('asset_count_result', 'doc_scope_need(''asset_counts'', p_count)'),
    ('asset_count_scan', 'doc_scope_need(''asset_counts'', p_count)'),
    ('baseline_decide', 'doc_scope_need(''project_baselines'', p_id)'),
    ('budget_revision_decide', 'doc_scope_need(''budget_revisions'', p_id)'),
    ('alloc_rule_save', 'doc_scope_need(''alloc_rules'', p_id)'),
    ('alloc_rule_save', 'doc_scope_need(''cost_centers'', p_source)'),
    ('budget_save', 'doc_scope_need(''cost_centers'', p_cc)'),
    ('capex_budget_set', 'doc_scope_need(''cost_centers'', p_cc)'),
    ('charter_approve', 'doc_scope_need(''projects'', (select zq.project_id from public.project_charters zq where zq.project_id = p_project and not coalesce(zq.sponsor_emp in (select public.my_emp_ids()), false)))'),
    ('claim_save', 'doc_scope_need(''projects'', p_project)'),
    ('co_save', 'doc_scope_need(''projects'', p_project)'),
    ('inspection_request', 'doc_scope_need(''projects'', p_project)'),
    ('project_contract', 'doc_scope_need(''projects'', p_project)'),
    ('project_equipment_post', 'doc_scope_need(''projects'', p_project)'),
    ('project_milestone_costs', 'doc_scope_need(''projects'', p_project)'),
    ('project_portal_link', 'doc_scope_need(''projects'', p_project)'),
    ('project_portal_off', 'doc_scope_need(''projects'', p_project)'),
    ('project_template_save', 'doc_scope_need(''projects'', p_project)'),
    ('rd_cap_assess_approve', 'doc_scope_need(''projects'', p_project)'),
    ('rd_cap_assess_save', 'doc_scope_need(''projects'', p_project)'),
    ('sc_save', 'doc_scope_need(''projects'', p_project)'),
    ('submittal_save', 'doc_scope_need(''projects'', p_project)'),
    ('it_project_link', 'doc_scope_need(''projects'', p_project)'),
    ('lg_set_project', 'doc_scope_need(''projects'', p_project)'),
    ('cheque_clear', 'doc_scope_need(''cheques'', p_id)'),
    ('cheque_printed', 'doc_scope_need(''cheques'', p_id)'),
    ('claim_approve', 'doc_scope_need(''project_claims'', p_id)'),
    ('claim_delete', 'doc_scope_need(''project_claims'', p_id)'),
    ('claim_retention_released', 'doc_scope_need(''project_claims'', p_id)'),
    ('co_decide_internal', 'doc_scope_need(''project_change_orders'', p_id)'),
    ('co_send', 'doc_scope_need(''project_change_orders'', p_id)'),
    ('cod_collect', 'doc_scope_need(''delivery_notes'', p_note)'),
    ('cod_set', 'doc_scope_need(''delivery_notes'', p_note)'),
    ('delivery_assign', 'doc_scope_need(''delivery_notes'', p_note)'),
    ('delivery_proof', 'doc_scope_need(''delivery_notes'', p_note)'),
    ('delivery_void', 'doc_scope_need(''delivery_notes'', p_id)'),
    ('count_cancel', 'doc_scope_need(''stock_counts'', p_id)'),
    ('count_save', 'doc_scope_need(''stock_counts'', p_id)'),
    ('cycle_count_open', 'doc_scope_need(''warehouses'', p_wh)'),
    ('csub_status', 'doc_scope_need(''customer_subscriptions'', p_id)'),
    ('cwip_capitalise', 'doc_scope_need(''cwip_projects'', p_project)'),
    ('deferred_stop', 'doc_scope_need(''deferred_schedules'', p_id)'),
    ('delivery_post_sn', 'ship_scope_need(p_order)'),
    ('grn_post_sn', 'doc_scope_need(''purchase_orders'', p_order)'),
    ('eot_event_add', 'doc_scope_need(''project_eot_claims'', p_claim)'),
    ('field_job_checkin', 'doc_scope_need(''field_jobs'', p_job)'),
    ('field_job_place', 'doc_scope_need(''field_jobs'', p_job)'),
    ('ic_reject', 'doc_scope_need(''ic_docs'', p_id)'),
    ('kitchen_bump', 'doc_scope_need(''kitchen_tickets'', p_ticket)'),
    ('lease_delete', 'doc_scope_need(''leases'', p_id)'),
    ('lease_end', 'doc_scope_need(''leases'', p_id)'),
    ('lease_pay', 'doc_scope_need(''leases'', p_id)'),
    ('lease_remeasure', 'doc_scope_need(''leases'', p_id)'),
    ('lease_remeasure_preview', 'doc_scope_need(''leases'', p_id)'),
    ('lease_start', 'doc_scope_need(''leases'', p_id)'),
    ('lease_impair', 'doc_scope_need(''leases'', p_lease)'),
    ('lg_action', 'doc_scope_need(''bank_facilities'', p_id)'),
    ('lg_set_project', 'doc_scope_need(''bank_facilities'', p_id)'),
    ('maint_done', 'doc_scope_need(''maint_plans'', p_plan)'),
    ('mr_decide', 'doc_scope_need(''project_material_requests'', p_id)'),
    ('ms_gate_decide', 'doc_scope_need(''project_milestones'', p_ms)'),
    ('ms_gate_request', 'doc_scope_need(''project_milestones'', p_ms)'),
    ('ms_gate_set', 'doc_scope_need(''project_milestones'', p_ms)'),
    ('ms_gate_tick', 'doc_scope_need(''project_milestones'', p_ms)'),
    ('pmo_reg_off', 'doc_scope_need(''project_stakeholders'', p_id)'),
    ('pos_drawer_open', 'doc_scope_need(''pos_shifts'', p_shift)'),
    ('pos_order_pay', 'doc_scope_need(''pos_shifts'', p_shift)'),
    ('pos_sale_offline', 'doc_scope_need(''pos_shifts'', p_shift)'),
    ('pos_shift_close', 'doc_scope_need(''pos_shifts'', p_shift)'),
    ('pos_order_cancel', 'doc_scope_need(''pos_orders'', p_order)'),
    ('pos_order_cancel_sup', 'doc_scope_need(''pos_orders'', p_order)'),
    ('pos_order_pay', 'doc_scope_need(''pos_orders'', p_order)'),
    ('pos_order_send', 'doc_scope_need(''pos_orders'', p_order)'),
    ('prepaid_stop', 'doc_scope_need(''prepaid_schedules'', p_id)'),
    ('prq_decide', 'doc_scope_need(''project_requests'', p_id)'),
    ('prq_score', 'doc_scope_need(''project_requests'', p_id)'),
    ('prq_submit', 'doc_scope_need(''project_requests'', p_id)'),
    ('psr_review', 'doc_scope_need(''project_status_reports'', p_id)'),
    ('psr_submit', 'doc_scope_need(''project_status_reports'', p_id)'),
    ('rd_cap_reverse', 'doc_scope_need(''rd_caps'', p_id)'),
    ('recurring_issue', 'doc_scope_need(''recurring_invoices'', p_id)'),
    ('rett_delete', 'doc_scope_need(''rett_records'', p_id)'),
    ('rfq_award', 'doc_scope_need(''rfqs'', (select zq.rfq_id from public.rfq_quotes zq where zq.id = p_quote))'),
    ('rfq_cancel', 'doc_scope_need(''rfqs'', p_rfq)'),
    ('rfq_invite', 'doc_scope_need(''rfqs'', p_rfq)'),
    ('rfq_quote_save', 'doc_scope_need(''rfqs'', p_rfq)'),
    ('sc_claim_approve', 'doc_scope_need(''subcontracts'', (select zq.subcontract_id from public.subcontract_claims zq where zq.id = p_claim))'),
    ('sc_claim_save', 'doc_scope_need(''subcontracts'', p_sub)'),
    ('sc_retention_release', 'doc_scope_need(''subcontracts'', p_sub)'),
    ('shop_pay_confirm', 'doc_scope_need(''shop_orders'', p_id)'),
    ('submittal_act', 'doc_scope_need(''project_submittals'', p_id)'),
    ('supplier_inbox_review', 'doc_scope_need(''supplier_inbox'', p_id)'),
    ('trip_vehicle_cap', 'doc_scope_need(''vehicles'', p_vehicle)'),
    -- found by reading every function that takes a document by its number (trial, round 2)
    ('it_assets_receive', 'doc_scope_need(''purchase_orders'', p_po)'),
    ('project_close_check', 'doc_scope_need(''projects'', p_project)'),
    ('acknowledge_review', 'doc_scope_need(''reviews'', p_id)'),
    ('legal_execution_writeoff', 'doc_scope_need(''sales_invoices'', p_invoice)'),
    ('budget_sub_get', 'doc_scope_need(''budget_subs'', p_sub)'),
    ('comm_plan_save', 'doc_scope_need(''projects'', p_project)'),
    ('cancel_request', 'doc_scope_need(''requests'', (select zq.id from public.requests zq where zq.id = p_id and zq.created_by is distinct from (select auth.uid())))'),
    ('ms_bill', 'doc_scope_need(''project_milestones'', p_milestone)'),
    ('project_template_apply', 'doc_scope_need(''projects'', p_project)'),
    ('tender_setup', 'doc_scope_need(''rfqs'', p_rfq)'),
    ('budget_sub_save', 'doc_scope_need(''budget_subs'', p_sub)'),
    ('ic_view', 'doc_scope_need(''ic_docs'', p_id)'),
    ('supplier_inbox_link', 'doc_scope_need(''supplier_inbox'', p_id)'),
    ('request_withdraw', 'doc_scope_need(''requests'', p_id)'),
    ('swap_answer', 'doc_scope_need(''shift_swaps'', p_id)'),
    ('rental_cancel', 'doc_scope_need(''rentals'', p_id)'),
    ('shop_order_delivered', 'doc_scope_need(''shop_orders'', p_id)'),
    ('rd_grant_item_save', 'doc_scope_need(''rd_grants'', p_grant)'),
    ('field_job_move', 'doc_scope_need(''field_jobs'', p_id)'),
    ('rts_ship', 'doc_scope_need(''purchase_bills'', p_bill)'),
    ('maint_order_step', 'doc_scope_need(''maint_orders'', p_id)'),
    ('issue_step', 'doc_scope_need(''project_issues'', p_id)'),
    ('self_review_get', 'doc_scope_need(''reviews'', p_review)'),
    ('rts_close', 'doc_scope_need(''supplier_returns'', p_id)'),
    ('shop_order_reject', 'doc_scope_need(''shop_orders'', p_id)'),
    ('capa_from_inspection', 'doc_scope_need(''qc_inspections'', p_insp)'),
    ('store_order_issues', 'doc_scope_need(''store_orders'', p_id)'),
    ('lesson_add', 'doc_scope_need(''projects'', p_project)'),
    ('rd_grant_status', 'doc_scope_need(''rd_grants'', p_grant)'),
    ('supplier_inbox_link', 'doc_scope_need(''purchase_bills'', p_bill)'),
    ('pos_shift_summary', 'doc_scope_need(''pos_shifts'', p_shift)'),
    ('trip_remove', 'doc_scope_need(''delivery_trip_stops'', p_stop)'),
    ('rental_invoice', 'doc_scope_need(''rentals'', p_id)'),
    ('baseline_save', 'doc_scope_need(''projects'', p_project)'),
    ('cwip_add_cost', 'doc_scope_need(''cwip_projects'', p_project)'),
    ('rts_ship', 'doc_scope_need(''supplier_returns'', p_id)'),
    ('request_resubmit', 'doc_scope_need(''requests'', p_id)'),
    ('pos_park', 'doc_scope_need(''pos_shifts'', p_shift)'),
    ('baseline_compare', 'doc_scope_need(''projects'', p_project)'),
    ('shop_order_accept', 'doc_scope_need(''shop_orders'', p_id)'),
    ('project_cal', 'doc_scope_need(''projects'', p_project)'),
    ('tender_open_fin', 'doc_scope_need(''rfqs'', p_rfq)'),
    ('count_submit', 'doc_scope_need(''stock_counts'', p_id)'),
    ('slot_add', 'doc_scope_need(''job_openings'', p_opening)'),
    ('rental_return', 'doc_scope_need(''rentals'', p_id)'),
    ('permit_act', 'doc_scope_need(''work_permits'', p_id)'),
    ('asset_details', 'doc_scope_need(''fixed_assets'', p_id)'),
    ('request_answer', 'doc_scope_need(''requests'', p_id)'),
    ('svc_step', 'doc_scope_need(''svc_jobs'', p_id)'),
    ('swap_cancel', 'doc_scope_need(''shift_swaps'', p_id)'),
    ('vat_bd_post', 'doc_scope_need(''sales_invoices'', p_invoice)'),
    ('mail_application_assign', 'doc_scope_need(''job_openings'', p_opening)'),
    ('ic_cn_view', 'doc_scope_need(''ic_cn_docs'', p_id)'),
    ('warranty_lookup', 'doc_scope_need(''sales_invoices'', p_invoice)'),
    ('request_resubmit_as', 'doc_scope_need(''requests'', p_id)'),
    ('inspection_act', 'doc_scope_need(''project_inspections'', p_id)'),
    ('cheque_return', 'doc_scope_need(''cheques'', p_id)'),
    ('pos_sale', 'doc_scope_need(''pos_shifts'', p_shift)'),
    ('project_budget_vs', 'doc_scope_need(''projects'', p_project)'),
    ('eot_act', 'doc_scope_need(''project_eot_claims'', p_id)'),
    ('count_sheet', 'doc_scope_need(''stock_counts'', p_id)'),
    ('project_invoice_hours', 'doc_scope_need(''projects'', p_project)'),
    ('project_links', 'doc_scope_need(''projects'', p_project)'),
    ('project_program_set', 'doc_scope_need(''projects'', p_project)'),
    ('job_share', 'doc_scope_need(''job_openings'', p_opening)'),
    ('rd_capitalise', 'doc_scope_need(''projects'', p_project)'),
    ('issue_save', 'doc_scope_need(''projects'', p_project)'),
    ('training_feedback', 'doc_scope_need(''trainings'', (select zq.id from public.trainings zq where zq.id = p_training and not exists(select 1 from public.training_attendees za where za.training_id = zq.id and za.employee_id in (select public.my_emp_ids()))))'),
    ('rfq_award_split', 'doc_scope_need(''rfqs'', p_rfq)'),
    ('rd_grant_item_set', 'doc_scope_need(''rd_grant_items'', p_id)'),
    ('itp_act', 'doc_scope_need(''project_itps'', p_id)'),
    ('cs_csat_followup', 'doc_scope_need(''csat_requests'', p_id)'),
    ('stakeholder_save', 'doc_scope_need(''projects'', p_project)'),
    ('project_commitments', 'doc_scope_need(''projects'', p_project)'),
    ('tender_sheet', 'doc_scope_need(''rfqs'', p_rfq)'),
    ('ic_bill_make', 'doc_scope_need(''ic_docs'', p_id)'),
    ('permit_check', 'doc_scope_need(''work_permits'', p_id)'),
    ('charter_save', 'doc_scope_need(''projects'', p_project)'),
    ('pos_return', 'doc_scope_need(''pos_shifts'', p_shift)'),
    ('project_reopen', 'doc_scope_need(''projects'', p_project)'),
    ('project_it_items', 'doc_scope_need(''projects'', p_project)'),
    ('psr_save', 'doc_scope_need(''projects'', p_project)'),
    ('leave_change_preview', 'doc_scope_need(''requests'', p_id)'),
    ('budget_sub_decide', 'doc_scope_need(''budget_subs'', p_sub)'),
    ('oee_delete', 'doc_scope_need(''oee_shifts'', p_id)'),
    ('tender_close_tech', 'doc_scope_need(''rfqs'', p_rfq)'),
    ('stock_issue_project', 'doc_scope_need(''projects'', p_project)'),
    ('project_budget_set', 'doc_scope_need(''projects'', p_project)'),
    ('tender_close', 'doc_scope_need(''rfqs'', p_rfq)'),
    ('po_match', 'doc_scope_need(''purchase_orders'', p_order)'),
    ('ic_cn_post', 'doc_scope_need(''ic_cn_docs'', p_id)'),
    ('ic_cn_reject', 'doc_scope_need(''ic_cn_docs'', p_id)'),
    ('project_close', 'doc_scope_need(''projects'', p_project)'),
    ('prq_convert', 'doc_scope_need(''project_requests'', p_id)'),
    ('project_schedule_import', 'doc_scope_need(''projects'', p_project)'),
    ('permit_save', 'doc_scope_need(''projects'', p_project)'),
    ('self_review_save', 'doc_scope_need(''reviews'', p_review)'),
    ('review_mid_ack', 'doc_scope_need(''reviews'', p_review)'),
    ('oee_save', 'doc_scope_need(''oee_shifts'', p_id)'),
    ('swap_decide', 'doc_scope_need(''shift_swaps'', p_id)'),
    -- a return at the till was asked for with the receipt's number (pos_return marks the transaction)
    ('post_credit_note', 'doc_scope_need(case when coalesce(current_setting(''waad.pos_ret'', true), '''') = txid_current()::text then null when p_doc->>''kind'' = ''sales'' then ''sales_invoices'' else ''purchase_bills'' end, nullif(p_doc->>''doc'', '''')::uuid)'),
    ('post_credit_note_cc', 'doc_scope_need(case when p_doc->>''kind'' = ''sales'' then ''sales_invoices'' else ''purchase_bills'' end, nullif(p_doc->>''doc'', '''')::uuid)'),
    ('post_debit_note', 'doc_scope_need(''sales_invoices'', nullif(p_doc->>''ref'', '''')::uuid)'),
    ('record_payment', 'doc_scope_need(''sales_invoices'', nullif(p_doc->>''invoice'', '''')::uuid, ''الفاتورة من فرع آخر: سجّل المبلغ على حساب العميل بلا اختيار فاتورة، أو اطلب السند ممن يرى الفرعين'')'),
    ('record_payment', 'doc_scope_need(''purchase_bills'', nullif(p_doc->>''bill'', '''')::uuid)'),
    ('cheque_save', 'doc_scope_need(''sales_invoices'', nullif(p_doc->>''invoice'', '''')::uuid)'),
    ('cheque_save', 'doc_scope_need(''purchase_bills'', nullif(p_doc->>''bill'', '''')::uuid)'),
    ('record_payment_fx', 'doc_scope_need(''purchase_bills'', nullif(p_doc->>''bill'', '''')::uuid)'),
    ('wht_pay', 'doc_scope_need(''purchase_bills'', nullif(p_doc->>''bill'', '''')::uuid)'),
    ('rescission_refund', 'doc_scope_need(''credit_notes'', nullif(p->>''credit_note'', '''')::uuid)'),
    ('po_save', 'doc_scope_need(''purchase_orders'', nullif(p_doc->>''id'', '''')::uuid)'),
    ('po_save', 'doc_scope_need(''requests'', nullif(p_doc->>''request'', '''')::uuid)'),
    ('po_save_wh', 'doc_scope_need(''purchase_orders'', nullif(p_doc->>''id'', '''')::uuid)'),
    ('sales_doc_save', 'doc_scope_need(''sales_orders'', nullif(p_doc->>''id'', '''')::uuid)'),
    ('rfq_save', 'doc_scope_need(''rfqs'', nullif(p_doc->>''id'', '''')::uuid)'),
    ('rfq_save', 'doc_scope_need(''requests'', nullif(p_doc->>''request'', '''')::uuid)'),
    ('pos_order_save', 'doc_scope_need(''pos_orders'', nullif(p_doc->>''id'', '''')::uuid)'),
    ('qc_save', 'doc_scope_need(case p->>''ref_kind'' when ''receipt'' then ''goods_receipts'' when ''production'' then ''production_orders'' when ''delivery'' then ''delivery_notes'' end, case when p->>''ref_kind'' in (''receipt'', ''production'', ''delivery'') then nullif(p->>''ref'', '''')::uuid end)'),
    ('tax_assess_save', 'doc_scope_need(''tax_assessments'', nullif(p->>''id'', '''')::uuid)'),
    ('lease_save', 'doc_scope_need(''leases'', nullif(p->>''id'', '''')::uuid)'),
    ('lease_save', 'doc_scope_need(''cost_centers'', nullif(p->>''cc'', '''')::uuid)'),
    ('field_job_save', 'doc_scope_need(''service_tickets'', nullif(p->>''ticket'', '''')::uuid)'),
    ('field_job_save', 'doc_scope_need(''field_jobs'', p_id)'),
    ('cs_reg_save', 'doc_scope_need(''service_tickets'', nullif(p_doc->>''ticket'', '''')::uuid)'),
    ('cs_reg_save', 'doc_scope_need(''cs_reg_complaints'', p_id)'),
    ('cs_rma_sale_set', 'doc_scope_need(''sales_invoices'', nullif(p->>''invoice'', '''')::uuid)'),
    ('asset_save', 'doc_scope_need(''fixed_assets'', nullif(p_doc->>''id'', '''')::uuid)'),
    ('asset_transfer', 'doc_scope_need(''fixed_assets'', p_asset)'),
    ('deferred_create', 'doc_scope_need(''sales_invoices'', nullif(p_doc->>''invoice'', '''')::uuid)'),
    ('deferred_create', 'doc_scope_need(''cost_centers'', nullif(p_doc->>''cc'', '''')::uuid)'),
    ('prepaid_create', 'doc_scope_need(''cost_centers'', nullif(p_doc->>''cc'', '''')::uuid)'),
    ('asset_count_open', 'doc_scope_need(''cost_centers'', nullif(p_doc->>''cc'', '''')::uuid)'),
    ('maint_save', 'doc_scope_need(''maint_plans'', p_id)'),
    ('maint_save', 'doc_scope_need(''fixed_assets'', nullif(p->>''asset'', '''')::uuid)'),
    ('cwip_save', 'doc_scope_need(''cwip_projects'', nullif(p_doc->>''id'', '''')::uuid)'),
    ('budget_revise', 'doc_scope_need(''cost_centers'', nullif(p_doc->>''from_cc'', '''')::uuid)'),
    ('budget_revise', 'doc_scope_need(''cost_centers'', nullif(p_doc->>''to_cc'', '''')::uuid)'),
    ('rd_grant_save', 'doc_scope_need(''rd_grants'', nullif(p->>''id'', '''')::uuid)'),
    ('rd_grant_save', 'doc_scope_need(''projects'', nullif(p->>''project_id'', '''')::uuid)'),
    ('prq_save', 'doc_scope_need(''project_requests'', nullif(p->>''id'', '''')::uuid)'),
    ('fac_util_save', 'doc_scope_need(''purchase_bills'', nullif(p->>''bill'', '''')::uuid)'),
    ('warehouse_save', 'doc_scope_need(''warehouses'', nullif(p_doc->>''id'', '''')::uuid)'),
    ('eot_save', 'doc_scope_need(''projects'', p_project)'),
    ('project_shift_save', 'doc_scope_need(''projects'', p_project)'),
    ('itp_save', 'doc_scope_need(''projects'', p_project)'),
    ('project_cal_set', 'doc_scope_need(''projects'', p_project)'),
    ('project_housing', 'doc_scope_need(''projects'', p_project)'),
    ('fj_assign', 'doc_scope_need(''field_jobs'', p_job)'),
    ('fj_suggest', 'doc_scope_need(''field_jobs'', p_job)'),
    ('lc_track_set', 'doc_scope_need(''letters_of_credit'', p_lc)'),
    ('maint_part_return', 'doc_scope_need(''maint_parts'', p_part)'),
    ('mo_needs', 'doc_scope_need(''production_orders'', p_id)'),
    ('store_order_close', 'doc_scope_need(''store_orders'', p_id)'),
    ('store_order_fix', 'doc_scope_need(''store_orders'', p_id)'),
    ('store_order_view', 'doc_scope_need(''store_orders'', p_id)'),
    ('asset_from_bill_line', 'doc_scope_need(''purchase_bills'', (select zq.bill_id from public.purchase_bill_lines zq where zq.id = p_line))'),
    ('cs_rma_part', 'doc_scope_need(''cs_rma'', p_rma)'),
    ('maint_order_save', 'doc_scope_need(''maint_orders'', p_id)'),
    ('pick_create', 'ship_scope_need(p_order, p_wh)'),
    ('pr_classify', 'doc_scope_need(''requests'', p_request)'),
    ('capa_of_ticket', 'doc_scope_need(''service_tickets'', p_ticket)'),
    ('position_save', 'doc_scope_need(''positions'', p_id)'),
    ('trip_save', 'doc_scope_need(''vehicles'', nullif(p->>''vehicle'', '''')::uuid)'),
    ('succession_save', 'doc_scope_need(''succession_plans'', p_id)'),
    ('blanket_left', 'doc_scope_need(''sales_blankets'', p_blanket)'),
    ('mail_application_dismiss', 'doc_scope_need(''mail_applications'', p_id)'),
    ('mail_application_assign', 'doc_scope_need(''mail_applications'', p_id)'),
    ('budget_report', 'doc_scope_need(''cost_centers'', p_cc)'),
    ('store_books_cover', 'doc_scope_need(''journal_entries'', p_entry)'),
    ('payment_batch_decide', 'doc_scope_need(''payment_batches'', p_batch, ''في الدفعة فاتورة من فرع آخر: يبت فيها المالك أو من يرى الفرعين'')'),
    ('sales_doc_save_wh', 'doc_scope_need(''warehouses'', (select zw.id from public.warehouses zw where zw.id = nullif(p_doc->>''warehouse'', '''')::uuid and zw.branch_id is not null))'),
    ('post_sales_invoice_wh', 'doc_scope_need(''warehouses'', (select zw.id from public.warehouses zw where zw.id = nullif(p_doc->>''warehouse'', '''')::uuid and zw.branch_id is not null))'),
    ('post_purchase_bill_wh', 'doc_scope_need(''warehouses'', (select zw.id from public.warehouses zw where zw.id = nullif(p_doc->>''warehouse'', '''')::uuid and zw.branch_id is not null))'),
    ('putaway_do', 'doc_scope_need(''warehouses'', p_wh)'),
    ('candidate_former', 'rec_scope_need(''candidates'', p_cand)'),
    ('timesheet_withdraw', 'rec_scope_need(''timesheets'', p_id)'),
    ('fleet_acc_repair', 'rec_scope_need(''fleet_accidents'', p_id)'),
    ('att_face_mark', 'rec_scope_need(''attendance'', p_att)'),
    ('pip_ack', 'rec_scope_need(''pip_plans'', p_pip)'),
    ('att_face_ref_set', 'rec_scope_need(''attendance'', p_att)'),
    ('revoke_invite', 'rec_scope_need(''invites'', p_id)'),
    ('sign_submit', 'rec_scope_need(''signature_requests'', p_id)'),
    ('fleet_fine_answer', 'rec_scope_need(''fleet_fines'', p_id)'),
    ('booking_act', 'doc_scope_need(''projects'', (select zq.project_id from public.resource_bookings zq where zq.id = p_id and not coalesce(zq.employee_id in (select public.my_emp_ids()), false)))'),
    ('att_photos', 'rec_scope_need(''attendance'', p_att)'),
    ('pen_defend', 'rec_scope_need(''penalties'', p_id)'),
    ('slot_book', 'rec_scope_need(''candidates'', (select zq.candidate_id from public.interview_slots zq where zq.id = p_slot))'),
    ('slot_cancel', 'rec_scope_need(''candidates'', (select zq.candidate_id from public.interview_slots zq where zq.id = p_slot))'),
    ('loan_pay', 'doc_scope_need(''bank_facilities'', (select zq.facility_id from public.facility_instalments zq where zq.id = p_inst))'),
    ('floor_pause', 'emps_scope_need(array(select zq.employee_id from public.floor_sessions zq where zq.id = p_id), true)'),
    ('floor_stop', 'emps_scope_need(array(select zq.employee_id from public.floor_sessions zq where zq.id = p_id), true)'),
    ('payment_batch', 'doc_scope_need(''purchase_bills'', nullif(zi->>''bill'', '''')::uuid, ''في الدفعة فاتورة من فرع آخر: أخرجها من الدفعة، أو اطلب الدفعة ممن يرى الفرعين'') from jsonb_array_elements(case when jsonb_typeof(p_doc->''items'') = ''array'' then p_doc->''items'' else ''[]'' end) zi'),
    ('payment_allocate', 'doc_scope_need(case when p_doc->>''direction'' = ''in'' then ''sales_invoices'' else ''purchase_bills'' end, zi::uuid) from jsonb_array_elements_text(case when jsonb_typeof(p_doc->''docs'') = ''array'' then p_doc->''docs'' else ''[]'' end) zi'),
    ('rfq_from_requests', 'doc_scope_need(''requests'', nullif(zi, '''')::uuid) from jsonb_array_elements_text(case when jsonb_typeof(p_doc->''requests'') = ''array'' then p_doc->''requests'' else ''[]'' end) zi'),
    ('salary_raise_bulk', 'emps_scope_need(p_emps)'),
    ('pay_oc_sign', 'all_scope_need(array(select zq.employee_id from public.pay_oc_lines zq where zq.run_id = p_run))'),
    ('pay_oc_return', 'all_scope_need(array(select zq.employee_id from public.pay_oc_lines zq where zq.run_id = p_run))'),
    ('feedback_summary', 'emps_scope_need(array[p_employee], true)'),
    -- the whole company's books and settings
    ('account_add2', 'need_all_branches(p_company)'),
    ('account_meta_set', 'need_all_branches(p_company)'),
    ('account_rename', 'need_all_branches(p_company)'),
    ('account_set_name_en', 'need_all_branches(p_company)'),
    ('add_account', 'need_all_branches(p_company)'),
    ('control_accounts_protect', 'need_all_branches(p_company)'),
    ('fs_line_delete', 'need_all_branches(p_company)'),
    ('acct_unlock', 'need_all_branches(p_company)'),
    ('recon_start', 'need_all_branches(p_company)'),
    ('bank_lines_import', 'need_all_branches(p_company)'),
    ('budget_round_open', 'need_all_branches(p_company)'),
    ('scenario_create', 'need_all_branches(p_company)'),
    ('close_task_save', 'need_all_branches(p_company)'),
    ('dim_budget_save', 'need_all_branches(p_company)'),
    ('segment_save', 'need_all_branches(p_company)'),
    ('aging_buckets_set', 'need_all_branches(p_company)'),
    ('fin_settings_save', 'need_all_branches(p_company)'),
    ('year_close', 'need_all_branches(p_company)'),
    ('year_reopen', 'need_all_branches(p_company)'),
    ('period_close', 'need_all_branches(p_company)'),
    ('period_reopen', 'need_all_branches(p_company)'),
    ('module_lock_set', 'need_all_branches(p_company)'),
    ('opening_post', 'need_all_branches(p_company)'),
    ('opening_undo', 'need_all_branches(p_company)'),
    ('fx_acct_post', 'need_all_branches(p_company)'),
    ('vat_return_unfile', 'need_all_branches(p_company)'),
    ('adm_settings_set', 'need_all_branches(p_company)'),
    ('consumer_settings_set', 'need_all_branches(p_company)'),
    ('cs_help_set', 'need_all_branches(p_company)'),
    ('cs_settings_set', 'need_all_branches(p_company)'),
    ('field_settings_set', 'need_all_branches(p_company)'),
    ('face_setup_set', 'need_all_branches(p_company)'),
    ('it_endpoints_import', 'need_all_branches(p_company)'),
    ('it_ep_stale_set', 'need_all_branches(p_company)'),
    ('it_review_schedule_set', 'need_all_branches(p_company)'),
    ('grc_settings_set', 'need_all_branches(p_company)'),
    ('kmp_set', 'need_all_branches(p_company)'),
    ('mfg_settings_set', 'need_all_branches(p_company)'),
    ('ot_budget_set', 'need_all_branches(p_company)'),
    ('pay_budget_set', 'need_all_branches(p_company)'),
    ('purch_settings_set', 'need_all_branches(p_company)'),
    ('doc_tpl_set', 'need_all_branches(p_company)'),
    ('sales_settings_set', 'need_all_branches(p_company)'),
    ('salesx_set', 'need_all_branches(p_company)'),
    ('sanction_settings_set', 'need_all_branches(p_company)'),
    ('scm_settings_set', 'need_all_branches(p_company)'),
    ('scmc_settings_set', 'need_all_branches(p_company)'),
    ('shop_pay_set', 'need_all_branches(p_company)'),
    ('supply_settings_set', 'need_all_branches(p_company)'),
    ('legal_settings_set', 'need_all_branches(p_company)'),
    ('gov_otp_set', 'need_all_branches(p_company)'),
    ('grc_gov_set', 'need_all_branches(p_company)'),
    ('wb_enable', 'need_all_branches(p_company)'),
    ('chan_save', 'need_all_branches(p_company)'),
    ('purch_appr_rule_save', 'need_all_branches(p_company)'),
    ('pay_group_save', 'need_all_branches(p_company)'),
    ('store_books_cover', 'need_all_branches(p_company)'),
    ('cc_owner_set', 'need_all_branches((select zq.company_id from public.cost_centers zq where zq.id = p_cc))'),
    ('store_link_set', 'need_all_branches((select zq.company_id from public.store_links zq where zq.id = p_link))'),
    ('acct_recon_review', 'need_all_branches((select zq.company_id from public.acct_recons zq where zq.id = p_id))'),
    ('budget_round_close', 'need_all_branches((select zq.company_id from public.budget_rounds zq where zq.id = p_round))'),
    ('scenario_delete', 'need_all_branches((select zq.company_id from public.budget_scenarios zq where zq.id = p_scenario))'),
    ('scenario_line_set', 'need_all_branches((select zq.company_id from public.budget_scenarios zq where zq.id = p_scenario))'),
    ('close_task_mark', 'need_all_branches((select zq.company_id from public.close_tasks zq where zq.id = p_task))'),
    ('csat_link', 'doc_scope_need(case p_kind when ''invoice'' then ''sales_invoices'' when ''ticket'' then ''service_tickets'' when ''delivery'' then ''delivery_notes'' end, p_ref)'),
    ('member_branch_set', 'branches_scope_need(array_remove(array[p_branch], null))'),
    ('bank_unmatch', 'need_all_branches((select zq.company_id from public.bank_lines zq where zq.id = p_line))'),
    ('recon_cancel', 'need_all_branches((select zq.company_id from public.bank_recons zq where zq.id = p_id))'),
    ('crm_make_customer', 'users_scope_need((select zq.company_id from public.crm_leads zq where zq.id = p_lead), array(select zq.owner_id from public.crm_leads zq where zq.id = p_lead and zq.owner_id is not null))'),
    ('crm_merge', 'users_scope_need((select zq.company_id from public.crm_leads zq where zq.id = p_keep), array(select zq.owner_id from public.crm_leads zq where zq.id in (p_keep, p_dup) and zq.owner_id is not null))')
  ) v(fn, ask)) x group by 1 loop
    if not exists(select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = r.fn) then raise exception '0373: % is missing', r.fn; end if;
    for o in select p.oid from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = r.fn loop
      d := pg_get_functiondef(o); continue when d ~ '-- 0373';
      b := position('AS $function$' in d);
      if b = 0 or substr(d, b) !~* '\mbegin\M' then raise exception '0373: % is not as expected', r.fn; end if;
      execute left(d, b - 1) || regexp_replace(substr(d, b), '\mbegin\M', 'begin' || E'\n  ' || replace(r.ask, '\', '\\') || '   -- 0373' || E'\n', 'i');
    end loop;
  end loop;
end $$;

-- what is typed from a paper: Arabic or Latin digits, a thousands mark, the riyal sign. Anything else is no amount
create or replace function public.typed_amount(p text) returns numeric language sql immutable set search_path = public as $$
  select case when x.t ~ '^[0-9]{1,12}([.][0-9]{1,2})?$' then x.t::numeric end from (select case when z.t ~ '^[0-9]+,[0-9]{2}$' then replace(z.t, ',', '.') else replace(z.t, ',', '') end t
    from (select btrim(regexp_replace(translate(public.lat_digits(coalesce(p, '')), '٫٬،', '.,,'), '[^0-9.,]', '', 'g'), '.,') t) z) x
$$;
alter table public.pos_sup_log drop constraint if exists pos_sup_log_action_check;
alter table public.pos_sup_log add constraint pos_sup_log_action_check check (action in ('return','cancel','drawer','fail','find','find_no'));
-- a sale of a branch the cashier does not see, asked for with two things printed on its receipt: the number and the total. Only a sale that
-- passed a till; whatever does not match gives the same nothing. Ten wrong pairs in an hour stop him: the caller answers without raising,
-- so the try stays written, and one user's tries are taken one after another
create or replace function public.pos_other_sale(p_company uuid, p_no text, p_total text, p_invoice uuid default null) returns uuid language plpgsql security definer set search_path = public as $$
declare n text := upper(btrim(public.lat_digits(coalesce(p_no, '')))); a numeric := public.typed_amount(p_total); me uuid := (select auth.uid()); v uuid;
begin
  if me is null or n = '' or a is null then return null; end if;
  perform pg_advisory_xact_lock(hashtext('pos_find:' || p_company::text || me::text));
  if (select count(*) from public.pos_sup_log l where l.company_id = p_company and l.cashier = me and l.action = 'find_no' and l.at > now() - interval '1 hour') >= 10 then
    raise exception 'محاولات كثيرة لإيصال من فرع آخر: يسجل المرتجع مستخدم يرى كل الفروع، أو حاول بعد ساعة'; end if;
  select s.id into v from public.sales_invoices s where s.company_id = p_company and upper(s.no) = n and s.status = 'posted' and s.pos_shift_id is not null and s.total = a and (p_invoice is null or s.id = p_invoice);
  if v is null or p_invoice is null then
    insert into public.pos_sup_log(company_id, action, ref_id, cashier, reason) values (p_company, case when v is null then 'find_no' else 'find' end, v, me, left(n, 60)); end if;
  return v;
end $$;
revoke all on function public.typed_amount(text), public.pos_other_sale(uuid, text, text, uuid) from public, anon, authenticated;
drop function if exists public.pos_receipt_find(uuid, text);
create or replace function public.pos_receipt_find(p_company uuid, p_no text, p_total text default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare iv public.sales_invoices; own boolean; v uuid;
begin
  perform public.require_fin(p_company, 'sales');
  select * into iv from public.sales_invoices where company_id = p_company and upper(no) = upper(btrim(coalesce(p_no, ''))) and status = 'posted';
  own := found and coalesce(p_company in (select public.unscoped_cos()) or public.branch_ok(p_company, iv.branch_id), false);
  if not own then   -- nothing says whether it is there
    if p_company in (select public.unscoped_cos()) or not exists(select 1 from public.pos_shifts s where s.company_id = p_company and s.opened_by = (select auth.uid()) and s.status = 'open') then return null; end if;
    v := public.pos_other_sale(p_company, p_no, p_total);
    if v is null then return null; end if;
    select * into iv from public.sales_invoices where id = v;
  end if;
  return jsonb_build_object('id', iv.id, 'no', iv.no, 'date', iv.date, 'total', iv.total, 'paid', public.paid_on(iv.id), 'other', not own, 'party', case when own then (select name from public.parties where id = iv.party_id) end,
    'lines', (select jsonb_agg(jsonb_build_object('line', l.id, 'item', i.name, 'code', i.code, 'qty', l.qty, 'price', l.unit_price, 'rate', l.vat_rate, 'amount', l.amount, 'vat', l.vat,
       'left', l.qty - coalesce((select sum(cl.qty) from public.credit_note_lines cl where cl.src_line = l.id), 0)) order by l.id)
      from public.sales_invoice_lines l left join public.items i on i.id = l.item_id where l.invoice_id = iv.id));
end $$;
revoke all on function public.pos_receipt_find(uuid, text, text) from public, anon; grant execute on function public.pos_receipt_find(uuid, text, text) to authenticated;
do $$
declare d text; a text := 'p_exchange boolean DEFAULT false)';
begin
  if to_regprocedure('public.pos_return(uuid, uuid, uuid, jsonb, text, text, text, boolean, text, text)') is not null then return; end if;
  d := pg_get_functiondef('public.pos_return(uuid, uuid, uuid, jsonb, text, text, text, boolean)'::regprocedure);
  if position(a in d) = 0 then raise exception '0373: pos_return is not as expected'; end if;
  drop function public.pos_return(uuid, uuid, uuid, jsonb, text, text, text, boolean);
  execute replace(d, a, 'p_exchange boolean DEFAULT false, p_no text DEFAULT NULL::text, p_total text DEFAULT NULL::text)');
end $$;
revoke all on function public.pos_return(uuid, uuid, uuid, jsonb, text, text, text, boolean, text, text) from public, anon; grant execute on function public.pos_return(uuid, uuid, uuid, jsonb, text, text, text, boolean, text, text) to authenticated;
-- lists that answered for every branch; the open invoices a receipt is spread over; the steps of an approval that a role decides
-- (a named person and a deputy keep theirs). A list asked by a job (reports, alerts) has no user and is the whole company's
do $$
declare r record; d text; pat text; o oid;
begin
  for r in select * from (values
    ('asset_register', 'where f.company_id = p_company)', 'where f.company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or f.id in (select public.scoped_docs(''fixed_assets''))))'),
    ('cwip_list', 'from public.cwip_projects p where p.company_id = p_company)', 'from public.cwip_projects p where p.company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or p.id in (select public.scoped_docs(''cwip_projects''))))'),
    ('facility_alerts', 'where i.company_id = p_company and', 'where i.company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or f.id in (select public.scoped_docs(''bank_facilities''))) and'),
    ('facility_alerts', 'where f.company_id = p_company and', 'where f.company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or f.id in (select public.scoped_docs(''bank_facilities''))) and'),
    ('field_map', 'where j.company_id = p_company and', 'where j.company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or j.id in (select public.scoped_docs(''field_jobs''))) and'),
    ('fj_board', 'where j.company_id = p_company and', 'where j.company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or j.id in (select public.scoped_docs(''field_jobs''))) and'),
    ('fleet_month_report', 'where v.company_id = p_company and', 'where v.company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or v.id in (select public.scoped_docs(''vehicles''))) and'),
    ('fleet_schedule', 'where v.company_id = p_company and v.active', 'where v.company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or v.id in (select public.scoped_docs(''vehicles''))) and v.active'),
    ('fleet_summary', 'where v.company_id = p_company)', 'where v.company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or v.id in (select public.scoped_docs(''vehicles''))))'),
    ('trip_ready', 'where v.company_id = p_company and v.active', 'where v.company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or v.id in (select public.scoped_docs(''vehicles''))) and v.active'),
    ('ga_board', 'where a.company_id = p_company and a.active)', 'where a.company_id = p_company and a.active and public.emps_scope_ok(array[a.employee_id], true))'),
    ('grievance_inbox', 'where g.company_id = p_company and', 'where g.company_id = p_company and public.emps_scope_ok(array[g.employee_id], true) and'),
    ('insurance_alerts', 'where e.company_id = p_company and', 'where e.company_id = p_company and public.emps_scope_ok(array[e.id], true) and'),
    ('maint_due', 'where p.company_id = p_company and p.active', 'where p.company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or p.assignee_id = public.my_employee(p_company) or p.id in (select public.scoped_docs(''maint_plans''))) and p.active'),
    ('people_perm_gaps', 'where m.company_id = p_company and x.missing', 'where m.company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or (m.company_id, m.user_id) in (select z.company_id, z.user_id from public.scoped_users() z)) and x.missing'),
    ('kiosk_pins_set', 'where e.company_id = p_company)', 'where e.company_id = p_company and public.emps_scope_ok(array[e.id], true))'),
    ('pr_projects', 'from public.projects pr where pr.company_id = p_company and', 'from public.projects pr where pr.company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or pr.id in (select public.scoped_docs(''projects''))) and'),
    ('proj_pick', 'from public.projects where company_id = p_company and', 'from public.projects where company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or id in (select public.scoped_docs(''projects''))) and'),
    ('project_pnl', 'from public.projects p where p.company_id = p_company and', 'from public.projects p where p.company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or p.id in (select public.scoped_docs(''projects''))) and'),
    ('project_summary', 'from public.projects p where p.company_id = p_company order', 'from public.projects p where p.company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or p.id in (select public.scoped_docs(''projects''))) order'),
    ('svc_queue', 'where j.company_id = p_company and', 'where j.company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or j.id in (select public.scoped_docs(''svc_jobs''))) and'),
    ('train_cal', 'and (hr or exists(', 'and (hr and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or t.id in (select public.scoped_docs(''trainings''))) or exists('),
    ('training_cost_report', 'from public.trainings x where x.company_id = p_company and', 'from public.trainings x where x.company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or x.id in (select public.scoped_docs(''trainings''))) and'),
    ('payment_allocate', 'from public.sales_invoices where dir = ''in'' and', 'from public.sales_invoices where ((select auth.uid()) is null or (p_company in (select public.unscoped_cos()) or id in (select public.scoped_docs(''sales_invoices'')))) and dir = ''in'' and'),
    ('payment_allocate', 'from public.purchase_bills where dir = ''out'' and', 'from public.purchase_bills where ((select auth.uid()) is null or (p_company in (select public.unscoped_cos()) or id in (select public.scoped_docs(''purchase_bills'')))) and dir = ''out'' and'),
    ('purchase_requests', 'where r.company_id = p_company and', 'where r.company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or r.id in (select public.scoped_docs(''requests''))) and'),
    ('lc_list', 'where l.company_id = p_company', 'where l.company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or l.id in (select public.scoped_docs(''letters_of_credit'')))'),
    -- the same trap in the reports and alerts (since 0366 and earlier): attrition, buying habits, payment habits, the wage index
    ('pr_attrition', 'and (p_company IN (SELECT public.unscoped_cos()) OR', 'and ((select auth.uid()) is null or p_company IN (SELECT public.unscoped_cos()) OR'),
    ('pr_buying', 'and (p_company IN (SELECT public.unscoped_cos()) OR', 'and ((select auth.uid()) is null or p_company IN (SELECT public.unscoped_cos()) OR'),
    ('pr_customers_pay', 'and (p_company IN (SELECT public.unscoped_cos()) OR', 'and ((select auth.uid()) is null or p_company IN (SELECT public.unscoped_cos()) OR'),
    ('wps_index_sys', 'and (c.id in (select public.unscoped_cos()) or', 'and ((select auth.uid()) is null or c.id in (select public.unscoped_cos()) or'),
    -- the branch of a new document
    ('branch_guard', 'select m.branch_id into d from public.members m where m.company_id = new.company_id and m.user_id = auth.uid();', 'd := public.my_doc_branch(new.company_id);'),
    ('customs_vat_save', 'select m.branch_id into br from public.members m where m.company_id = p_company and m.user_id = (select auth.uid());', 'br := public.my_doc_branch(p_company);'),
    ('lessor_lease_save', '(select m.branch_id from public.members m where m.company_id = p_company and m.user_id = (select auth.uid()))', 'public.my_doc_branch(p_company)'),
    -- shipping an order of another branch from a store of his own
    ('delivery_post', 'perform public.rec_scope_need(''sales_orders'', p_order);', 'perform public.ship_scope_need(p_order);'),
    -- a sale of another branch comes back at this till: known by the number and the total on its receipt (pos_other_sale), the goods enter this
    -- till's store and the money leaves this branch's drawer
    ('pos_return', 'exp numeric;', 'exp numeric; rb uuid;'),
    ('pos_return', 'select * into iv from public.sales_invoices where id = p_invoice and company_id = p_company;', 'if not coalesce(p_company in (select public.unscoped_cos()) or exists(select 1 from public.sales_invoices zi where zi.id = p_invoice and zi.company_id = p_company and public.branch_ok(p_company, zi.branch_id)), false)
     and public.pos_other_sale(p_company, p_no, p_total, p_invoice) is null then return jsonb_build_object(''error'', ''لا يوجد إيصال بهذا الرقم وهذا الإجمالي''); end if;
  select * into iv from public.sales_invoices where id = p_invoice and company_id = p_company;'),
    -- the customer's account stays whole in the branch that sold: its sale, its credit note and what was given back
    ('pos_return', 'jsonb_build_array(jsonb_build_object(''a'', ''1200'', ''d'', amt),', 'jsonb_build_array(jsonb_build_object(''a'', ''1200'', ''d'', amt) || case when rb is not null then jsonb_build_object(''br'', iv.branch_id) else ''{}'' end,'),
    ('pos_return', 'perform set_config(''waad.pos_ret'', txid_current()::text, true);', 'select coalesce(w.branch_id, m.branch_id) into rb from (select 1) o left join public.warehouses w on w.id = s.warehouse_id left join public.members m on m.company_id = p_company and m.user_id = s.opened_by;
  if iv.branch_id is null or rb is not distinct from iv.branch_id then rb := null; end if;
  perform set_config(''waad.pos_ret'', txid_current()::text, true); perform set_config(''waad.pos_ret_wh'', case when rb is not null and exists(select 1 from public.warehouses w where w.id = s.warehouse_id and w.branch_id = rb) then s.warehouse_id::text else '''' end, true);'),
    ('pos_return', 'perform set_config(''waad.pos_ret'', '''', true);', 'perform set_config(''waad.pos_ret'', '''', true); perform set_config(''waad.pos_ret_wh'', '''', true);'),
    ('pos_return', 'invoice_id, date, amount, account_code, note)', 'invoice_id, date, amount, account_code, note, branch_id)'),
    ('pos_return', '''رد مرتجع '' || iv.no) returning', '''رد مرتجع '' || iv.no, rb) returning'),
    ('post_credit_note', 'insert into public.stock_moves(company_id, item_id, date, qty, value, source, source_id, note) values (p_company, it.id, d, q, cst, ''return'', nid, rsn);', 'insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note) values (p_company, it.id, nullif(current_setting(''waad.pos_ret_wh'', true), '''')::uuid, d, q, cst, ''return'', nid, rsn);'),
    ('post_credit_note', 'jsonb_build_object(''a'',''1300'',''d'',cogs),', 'jsonb_build_object(''a'',''1300'',''d'',cogs) || coalesce((select jsonb_build_object(''br'', w.branch_id) from public.warehouses w where w.id = nullif(current_setting(''waad.pos_ret_wh'', true), '''')::uuid), ''{}''),'),
    -- whoever covers for the owner decides the owner's own request in his place
    ('can_act', 'ok := public.can_act_self(r, p);', 'perform set_config(''waad.deputy'', txid_current()::text, true); ok := public.can_act_self(r, p); perform set_config(''waad.deputy'', '''', true);'),
    -- a delegation counts while both are in the company, the deputy and the one he stands for; it needs no ending by hand (is_member asks for the
    -- second factor as before). Nor does a step wait for a named person who left: the owner decides it
    ('can_act', 'if not coalesce(public.aal_ok_in(r.company_id), false) then return false; end if;', 'if not coalesce(public.is_member(r.company_id), false) then return false; end if; continue when not public.member_now(r.company_id, d.from_user);'),
    ('appr_acts_for', 'if p.maker = me then return null; end if;', 'if p.maker = me or not coalesce(public.is_member(p.company_id), false) then return null; end if;'),
    ('appr_acts_for', 'where dl.company_id = p.company_id and dl.to_user = me and', 'where dl.company_id = p.company_id and public.member_now(dl.company_id, dl.from_user) and dl.to_user = me and'),
    ('delegation_set', 'if not exists(select 1 from public.members where company_id = p_company and user_id = who) or not exists(select 1 from public.members where company_id = p_company and user_id = p_to) then', 'if not public.member_now(p_company, who) or not public.member_now(p_company, p_to) then'),
    ('appr_acts_for', 'if public.has_role(p.company_id, array[r]) then', 'if public.has_role(p.company_id, array[r]) and public.branches_scope_ok(array_remove(array[p.branch_id], null)) then'),
    ('appr_acts_for', 'if public.appr_user_has_role(p.company_id, u::uuid, r) then', 'if public.appr_user_has_role(p.company_id, u::uuid, r) and (select public.member_sees_branch(zm, p.branch_id) from public.members zm where zm.company_id = p.company_id and zm.user_id = u::uuid) then'),
    ('wht_month', 'from public.wht_records where company_id = p_company and', 'from public.wht_records where company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or id in (select public.scoped_docs(''wht_records''))) and'),
    ('wht_month', 'where w.company_id = p_company and', 'where w.company_id = p_company and ((select auth.uid()) is null or p_company in (select public.unscoped_cos()) or w.id in (select public.scoped_docs(''wht_records''))) and')
  ) v(fn, st, nw) loop
    select p.oid into strict o from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = r.fn;
    d := pg_get_functiondef(o); continue when position(r.nw in d) > 0;
    pat := regexp_replace(regexp_replace(r.st, '([][^$*+?(){}|.\\])', '\\\1', 'g'), ' ', '\\s+', 'g');   -- line breaks count as a space
    if d !~ pat then raise exception '0373: % is not as expected: %', r.fn, r.st; end if;
    execute regexp_replace(d, pat, r.nw, 'g');
  end loop;
end $$;

/* ================= 4. a sign-in made for an employee starts with the branch of his record ================= */
-- his documents take it, the till and the stock screens open on its store. It limits nothing: the branches he may see are members.branches
create or replace function public.member_branch_default() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.branch_id is null and new.employee_id is not null then
    select e.branch_id into new.branch_id from public.employees e where e.id = new.employee_id and e.company_id = new.company_id;
  end if;
  return new;
end $$;
revoke all on function public.member_branch_default() from public, anon, authenticated;
drop trigger if exists a_branch_default on public.members;   -- before branch_guard, by name
create trigger a_branch_default before insert on public.members for each row execute function public.member_branch_default();

-- a rule that names the person himself also waits for his second factor and his open account (0364)
do $$
declare t text; x text := '(company_id is null or ((select public.aal_ok()) and company_id not in (select public.shut_cos())))';
begin
  for t in select distinct p.tablename from pg_policies p where p.schemaname = 'public' and p.policyname ~ '^branch_scope' and coalesce(p.qual, '') || coalesce(p.with_check, '') ~ 'auth\.uid\(\)' and p.tablename <> 'members'
      and not exists(select 1 from pg_policies o where o.schemaname = 'public' and o.tablename = p.tablename and o.policyname = 'person_open') loop
    execute format('create policy person_open on public.%I as restrictive for all to authenticated using %s with check %s', t, x, x);
  end loop;
end $$;
select public.fp_rebuild();   -- the masked views copy the rules
notify pgrst, 'reload schema';
