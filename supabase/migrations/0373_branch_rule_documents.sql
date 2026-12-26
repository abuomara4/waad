-- 0373: the documents and lines that hang on a branch record and had no branch rule of their own (2026-12-26, after 0372).
-- The branch of such a row is the one its journal entry takes (je_source_branch, 0272): the invoice, the bill, the order or the payment behind it,
-- the store, the cost centre of an asset, a budget or a project, the person of a task. As in 0138 what belongs to a document of another
-- branch, or of the company as a whole, is hidden from someone limited to branches; a row tied to nothing stays the company's and is seen.
-- Shared on purpose: customers and suppliers with their contacts, points, cards and ratings (any branch sells to them), the sales pipeline (read;
-- a lead of someone in another branch is not changed), teams and set-up. The bank is of the whole company (0272): its lines are not for him.
-- The person who made a row, manages it, drives it or was asked to decide keeps it.

/* ================= 1. the sets ================= */
create or replace function public.scoped_cc_ids() returns setof uuid language sql stable security definer set search_path = public as $$
  select c.id from public.cost_centers c where c.company_id in (select m.company_id from public.members m where m.user_id = (select auth.uid()) and public.branch_scope(m.company_id) is not null)
     and (c.branch_id is null or c.branch_id in (select public.scoped_branch_ids()))
$$;
-- the projects he works on
create or replace function public.member_projects() returns setof uuid language sql stable security definer set search_path = public as $$
  select pm.project_id from public.project_members pm where pm.employee_id in (select public.my_emp_ids())
$$;
-- the documents of a table that are his to see, whatever his permissions there: asked once per statement by the rules of the lines, with an id by
-- the functions below. The same conditions as the rules of these tables
create or replace function public.scoped_docs(p_table text, p_id uuid default null) returns setof uuid language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare c uuid[] := array(select m.company_id from public.members m where m.user_id = (select auth.uid()) and public.branch_scope(m.company_id) is not null);
begin
  if cardinality(c) = 0 then return; end if;
  if p_table = 'sales_invoices' then return query select x.id from public.sales_invoices x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (branch_id in (select public.scoped_branch_ids()));
  elsif p_table = 'purchase_bills' then return query select x.id from public.purchase_bills x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (branch_id in (select public.scoped_branch_ids()));
  elsif p_table = 'sales_orders' then return query select x.id from public.sales_orders x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (branch_id in (select public.scoped_branch_ids()));
  elsif p_table = 'purchase_orders' then return query select x.id from public.purchase_orders x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (branch_id in (select public.scoped_branch_ids()));
  elsif p_table = 'payments' then return query select x.id from public.payments x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (branch_id in (select public.scoped_branch_ids()));
  elsif p_table = 'service_tickets' then return query select x.id from public.service_tickets x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (branch_id is null or branch_id in (select public.scoped_branch_ids()));
  elsif p_table = 'maint_orders' then return query select x.id from public.maint_orders x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (branch_id is null or branch_id in (select public.scoped_branch_ids()) or assignee_id in (select public.my_emp_ids()) or reported_by = (select auth.uid()));
  elsif p_table = 'requests' then return query select x.id from public.requests x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (employee_id in (select public.scoped_people()));
  elsif p_table = 'reviews' then return query select x.id from public.reviews x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (employee_id in (select public.scoped_people()));
  elsif p_table = 'trainings' then return query select x.id from public.trainings x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (branch_id is null or branch_id in (select public.scoped_branch_ids()));
  elsif p_table = 'positions' then return query select x.id from public.positions x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (branch_id is null or branch_id in (select public.scoped_branch_ids()));
  elsif p_table = 'production_orders' then return query select x.id from public.production_orders x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (warehouse_id is null or warehouse_id in (select public.scoped_wh_ids()));
  elsif p_table = 'journal_entries' then return query select x.id from public.journal_entries x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (branch_ids && array(select public.scoped_branch_ids()));
  elsif p_table = 'stock_transfers' then return query select x.id from public.stock_transfers x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (from_wh in (select public.scoped_wh_ids()) or to_wh in (select public.scoped_wh_ids()));
  elsif p_table = 'fixed_assets' then return query select x.id from public.fixed_assets x where x.company_id = any(c) and (p_id is null or x.id = p_id) and ((cost_center_id is null and (custodian_id is null or custodian_id in (select public.scoped_people()))) or cost_center_id in (select public.scoped_cc_ids()));
  elsif p_table = 'budget_subs' then return query select x.id from public.budget_subs x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (cost_center_id is null or cost_center_id in (select public.scoped_cc_ids()) or owner_user = (select auth.uid()) or submitted_by = (select auth.uid()));
  elsif p_table = 'cwip_projects' then return query select x.id from public.cwip_projects x where x.company_id = any(c) and (p_id is null or x.id = p_id) and ((cost_center_id is null or cost_center_id in (select public.scoped_cc_ids())));
  elsif p_table = 'leases' then return query select x.id from public.leases x where x.company_id = any(c) and (p_id is null or x.id = p_id) and ((cost_center_id is null or cost_center_id in (select public.scoped_cc_ids())));
  elsif p_table = 'projects' then return query select x.id from public.projects x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (cost_center_id is null or cost_center_id in (select public.scoped_cc_ids()) or manager_id in (select public.my_emp_ids()) or id in (select public.member_projects()));
  elsif p_table = 'delivery_notes' then return query select x.id from public.delivery_notes x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (order_id in (select public.scoped_docs('sales_orders')) or warehouse_id in (select public.scoped_wh_ids()) or driver_id in (select public.my_emp_ids()) or (order_id is null and warehouse_id is null));
  elsif p_table = 'goods_receipts' then return query select x.id from public.goods_receipts x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (order_id in (select public.scoped_docs('purchase_orders')) or warehouse_id in (select public.scoped_wh_ids()) or (order_id is null and warehouse_id is null));
  elsif p_table = 'supplier_returns' then return query select x.id from public.supplier_returns x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (order_id in (select public.scoped_docs('purchase_orders')) or warehouse_id in (select public.scoped_wh_ids()) or (order_id is null and warehouse_id is null));
  elsif p_table = 'pos_shifts' then return query select x.id from public.pos_shifts x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (warehouse_id is null or warehouse_id in (select public.scoped_wh_ids()) or opened_by = (select auth.uid()));
  elsif p_table = 'letters_of_credit' then return query select x.id from public.letters_of_credit x where x.company_id = any(c) and (p_id is null or x.id = p_id) and ((order_id is null or order_id in (select public.scoped_docs('purchase_orders'))));
  elsif p_table = 'pos_orders' then return query select x.id from public.pos_orders x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (invoice_id is null or invoice_id in (select public.scoped_docs('sales_invoices')) or opened_by = (select auth.uid()));
  elsif p_table = 'rfqs' then return query select x.id from public.rfqs x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (((request_id is null or request_id in (select public.scoped_docs('requests'))) and (po_id is null or po_id in (select public.scoped_docs('purchase_orders')))) or created_by = (select auth.uid()) or id in (select public.my_tender_ids()));
  elsif p_table = 'supplier_inbox' then return query select x.id from public.supplier_inbox x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (((order_id is null or order_id in (select public.scoped_docs('purchase_orders'))) and (bill_id is null or bill_id in (select public.scoped_docs('purchase_bills')))) or created_by = (select auth.uid()));
  elsif p_table = 'credit_notes' then return query select x.id from public.credit_notes x where x.company_id = any(c) and (p_id is null or x.id = p_id) and (doc_id in (select public.scoped_docs('sales_invoices')) or doc_id in (select public.scoped_docs('purchase_bills')));
  elsif p_table = 'shop_orders' then return query select x.id from public.shop_orders x where x.company_id = any(c) and (p_id is null or x.id = p_id) and ((order_id is null or order_id in (select public.scoped_docs('sales_orders'))));
  elsif p_table = 'bank_facilities' then return query select x.id from public.bank_facilities x where x.company_id = any(c) and (p_id is null or x.id = p_id) and ((project_id is null or project_id in (select public.scoped_docs('projects'))));
  elsif p_table = 'vehicles' then return query select x.id from public.vehicles x where x.company_id = any(c) and (p_id is null or x.id = p_id) and ((driver_id is null or driver_id in (select public.scoped_people())));
  else raise exception 'scoped_docs: %', p_table; end if;
end $$;
revoke all on function public.scoped_cc_ids(), public.member_projects(), public.scoped_docs(text, uuid) from public, anon;
grant execute on function public.scoped_cc_ids(), public.member_projects(), public.scoped_docs(text, uuid) to authenticated;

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
    ('rfqs', '((request_id is null or request_id in (select public.scoped_docs(''requests''))) and (po_id is null or po_id in (select public.scoped_docs(''purchase_orders'')))) or created_by = (select auth.uid()) or id in (select public.my_tender_ids())'),
    ('supplier_inbox', '((order_id is null or order_id in (select public.scoped_docs(''purchase_orders''))) and (bill_id is null or bill_id in (select public.scoped_docs(''purchase_bills'')))) or created_by = (select auth.uid())'),
    ('vat_bad_debts', '(invoice_id is null or invoice_id in (select public.scoped_docs(''sales_invoices'')))'),
    ('wht_records', '(bill_id is null or bill_id in (select public.scoped_docs(''purchase_bills''))) and (payment_id is null or payment_id in (select public.scoped_docs(''payments'')))'),
    ('tax_assessments', '(entry_id is null or entry_id in (select public.scoped_docs(''journal_entries'')))'),
    ('credit_notes', 'doc_id in (select public.scoped_docs(''sales_invoices'')) or doc_id in (select public.scoped_docs(''purchase_bills''))'),
    ('zatca_docs', 'doc_id in (select public.scoped_docs(''sales_invoices'')) or doc_id in (select public.scoped_docs(''credit_notes'')) or unit in (select public.scoped_branch_ids())'),
    ('shop_orders', '(order_id is null or order_id in (select public.scoped_docs(''sales_orders'')))'),
    ('store_orders', '(shop_order_id is null or shop_order_id in (select public.scoped_docs(''shop_orders'')))'),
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
    ('field_jobs', '((assigned_to is null or assigned_to in (select public.scoped_people())) and (ticket_id is null or ticket_id in (select public.scoped_docs(''service_tickets'')))) or created_by = (select auth.uid())'),
    ('job_openings', '(position_id is null or position_id in (select public.scoped_docs(''positions'')))'),
    ('oee_stops', '(maint_id is null or maint_id in (select public.scoped_docs(''maint_orders'')))'),
    ('svc_jobs', 'request_id is null or request_id in (select public.scoped_docs(''requests'')) or (select auth.uid()) = any(team) or taken_by = (select auth.uid())'),
    ('training_plans', '(training_id is null or training_id in (select public.scoped_docs(''trainings'')))'),
    -- the lines and papers behind them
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
  for r in select * from (values ('crm_leads', '(owner_id is null or owner_id in (select public.scoped_users()))'), ('crm_activities', '(user_id is null or user_id in (select public.scoped_users()))')) v(t, x) loop
    x := '(company_id in (select public.unscoped_cos()) or ' || r.x || ')';
    foreach c in array array['insert', 'update', 'delete'] loop
      execute format('drop policy if exists %I on public.%I', 'branch_scope_' || c, r.t);
      execute format('create policy %I on public.%I as restrictive for %s to authenticated', 'branch_scope_' || c, r.t, c)
        || case when c <> 'insert' then ' using (' || x || ')' else '' end || case when c <> 'delete' then ' with check (' || x || ')' else '' end;
    end loop;
  end loop;
end $$;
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
