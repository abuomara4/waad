'use strict';
/* ===== shared by the system and the admin site: file download, uncompressed ZIP, .xlsx writer, full company export ===== */
function anSave(blob, name) { const a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = xClean(name); document.body.appendChild(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 5000); }
function crc32(b) { let c, t = crc32.t; if (!t) { t = crc32.t = []; for (let n = 0; n < 256; n++) { c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1; t[n] = c >>> 0; } }
  c = 0xFFFFFFFF; for (let i = 0; i < b.length; i++) c = t[(c ^ b[i]) & 255] ^ (c >>> 8); return (c ^ 0xFFFFFFFF) >>> 0; }
function zipStore(files, type) {
  const enc = new TextEncoder(), parts = [], cen = []; let off = 0;
  for (const [name, text] of files) {
    const nb = enc.encode(name), d = typeof text === 'string' ? enc.encode(text) : text, crc = crc32(d), h = new DataView(new ArrayBuffer(30));
    h.setUint32(0, 0x04034b50, true); h.setUint16(4, 20, true); h.setUint16(6, 0x0800, true); h.setUint32(14, crc, true); h.setUint32(18, d.length, true); h.setUint32(22, d.length, true); h.setUint16(26, nb.length, true);
    parts.push(new Uint8Array(h.buffer), nb, d);
    const c = new DataView(new ArrayBuffer(46)); c.setUint32(0, 0x02014b50, true); c.setUint16(4, 20, true); c.setUint16(6, 20, true); c.setUint16(8, 0x0800, true); c.setUint32(16, crc, true); c.setUint32(20, d.length, true); c.setUint32(24, d.length, true); c.setUint16(28, nb.length, true); c.setUint32(42, off, true);
    cen.push(new Uint8Array(c.buffer), nb); off += 30 + nb.length + d.length;
  }
  const size = cen.reduce((a, x) => a + x.length, 0), e = new DataView(new ArrayBuffer(22));
  e.setUint32(0, 0x06054b50, true); e.setUint16(8, files.length, true); e.setUint16(10, files.length, true); e.setUint32(12, size, true); e.setUint32(16, off, true);
  return new Blob([...parts, ...cen, new Uint8Array(e.buffer)], { type: type || 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' });
}
function xlsxBook(sheets) {
  const x = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c])).replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u2060]/g, '');
  const colL = i => (i >= 26 ? String.fromCharCode(64 + Math.floor(i / 26)) : '') + String.fromCharCode(65 + i % 26), used = new Set();
  const nm = s => { let b = String(s).replace(/[\[\]:*?/\\]/g, ' ').slice(0, 28).trim() || 'Sheet', n = b, i = 2; while (used.has(n.toLowerCase())) n = b.slice(0, 25) + ' ' + i++; used.add(n.toLowerCase()); return n; };
  const rtl = document.documentElement.dir === 'rtl', names = sheets.map(s => nm(s.name));
  const sheetXml = rows => `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetViews><sheetView workbookViewId="0"${rtl ? ' rightToLeft="1"' : ''}/></sheetViews><cols><col min="1" max="1" width="34" customWidth="1"/><col min="2" max="${rows.reduce((m, r) => Math.max(m, r.length), 2)}" width="16" customWidth="1"/></cols><sheetData>${rows.map((r, ri) => `<row r="${ri + 1}">${r.map((v, ci) => v && typeof v === 'object' && isFinite(v.sar) ? `<c r="${colL(ci)}${ri + 1}" s="3"><v>${v.sar}</v></c>` : typeof v === 'number' && ri > 0 && isFinite(v) ? `<c r="${colL(ci)}${ri + 1}" s="2"><v>${v}</v></c>` : `<c r="${colL(ci)}${ri + 1}" t="inlineStr"${ri === 0 ? ' s="1"' : ''}><is><t>${x(v)}</t></is></c>`).join('')}</row>`).join('')}</sheetData></worksheet>`;
  return zipStore([
    ['[Content_Types].xml', `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>${sheets.map((_, i) => `<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>`).join('')}<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>`],
    ['_rels/.rels', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'],
    ['xl/workbook.xml', `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>${names.map((n, i) => `<sheet name="${x(n)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>`).join('')}</sheets></workbook>`],
    ['xl/_rels/workbook.xml.rels', `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">${sheets.map((_, i) => `<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>`).join('')}<Relationship Id="rId${sheets.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>`],
    ['xl/styles.xml', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><numFmts count="1"><numFmt numFmtId="164" formatCode="&quot;\u20C1&quot;\u00A0#,##0.00;&quot;\u20C1&quot;\u00A0-#,##0.00"/></numFmts><fonts count="2"><font><sz val="11"/><name val="Arial"/></font><font><b/><sz val="11"/><name val="Arial"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border/></borders><cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="4"><xf/><xf fontId="1" applyFont="1"/><xf numFmtId="4" applyNumberFormat="1"/><xf numFmtId="164" applyNumberFormat="1"/></cellXfs></styleSheet>'],
    ...sheets.map((s, i) => [`xl/worksheets/sheet${i + 1}.xml`, sheetXml(s.rows)])]);
}

/* ----- full company export as a ZIP: one Excel file per section (a sheet per table) + the attachments as real files -----
   Names are [Arabic, English] pairs chosen by the interface language (this file is outside the i18n extract). */
const EXP_SECTIONS = [
  [['الموظفون والموارد البشرية', 'Employees and HR'], ['employees', 'departments', 'job_grades', 'employee_allowances', 'salary_history', 'contracts', 'employee_documents', 'letters', 'custody', 'custody_items', 'custody_names', 'clearance_marks',
    'penalties', 'penalty_deductions', 'violation_types', 'exit_visas', 'travel_tickets', 'insurance_policies', 'insurance_members', 'comp_credits', 'advance_deductions', 'work_sites', 'holidays', 'leave_types', 'policies', 'policy_acks',
    'signature_requests', 'form_issues', 'form_templates', 'guide_quiz_results']],
  [['الحضور والورديات', 'Attendance and shifts'], ['attendance', 'shifts', 'shift_roster', 'timesheets']],
  [['الرواتب', 'Payroll'], ['payroll_runs', 'payroll_lines']],
  [['الطلبات والاعتمادات', 'Requests and approvals'], ['requests', 'request_actions', 'workflows']],
  [['التوظيف والتدريب والتقييم', 'Hiring, training and reviews'], ['job_openings', 'candidates', 'trainings', 'training_plans', 'training_attendees', 'review_cycles', 'reviews']],
  [['المالية والمحاسبة', 'Finance and accounting'], ['accounts', 'journal_entries', 'journal_lines', 'cost_centers', 'budgets', 'currencies', 'payments', 'cheques', 'bank_recons', 'bank_cleared', 'petty_funds', 'petty_claims',
    'fixed_assets', 'asset_depreciation', 'fiscal_closings', 'period_locks', 'opening_batches', 'finance_permissions']],
  [['المبيعات والعملاء', 'Sales and customers'], ['parties', 'sales_orders', 'sales_order_lines', 'sales_invoices', 'sales_invoice_lines', 'delivery_notes', 'delivery_note_lines', 'credit_notes', 'credit_note_lines',
    'recurring_invoices', 'zatca_settings', 'zatca_docs']],
  [['المشتريات والموردون', 'Purchasing and suppliers'], ['purchase_orders', 'purchase_order_lines', 'purchase_bills', 'purchase_bill_lines', 'goods_receipts', 'goods_receipt_lines', 'rfqs', 'rfq_lines', 'rfq_quotes', 'rfq_quote_lines', 'supplier_ratings']],
  [['المخزون', 'Inventory'], ['items', 'item_units', 'item_serials', 'warehouses', 'stock_moves', 'stock_batches', 'stock_counts', 'stock_count_lines', 'stock_transfers', 'stock_transfer_lines']],
  [['التسويق والمشاريع', 'Marketing and projects'], ['crm_leads', 'crm_activities', 'marketing_campaigns', 'projects', 'project_tasks']],
  [['المنشأة والمستخدمون', 'Company and users'], ['companies', 'company_subscriptions', 'members', 'member_perms', 'invites', 'company_documents', 'vehicles', 'custom_fields', 'record_notes', 'code_lookups', 'audit_log', 'access_log']]];
const EXP_T = {
  rule_marks: ['إجابات الأنظمة المستحقة', 'Answers on due rules'], loc_tour_titles: ['مسميات القطاع السياحي', 'Tourism job titles'],
  ai_systems: ['أنظمة الذكاء الاصطناعي', 'AI systems'], ai_answers: ['إجابات أنظمة الذكاء', 'Answers on AI systems'], ai_system_risks: ['مخاطر أنظمة الذكاء', 'Risks of AI systems'], ai_history: ['سجل قرارات أنظمة الذكاء', 'Decisions on AI systems'],
  employees: ['الموظفون', 'Employees'], departments: ['الأقسام', 'Departments'], job_grades: ['الدرجات الوظيفية', 'Job grades'], employee_allowances: ['البدلات', 'Allowances'], salary_history: ['سجل الرواتب', 'Salary history'],
  contracts: ['العقود', 'Contracts'], employee_documents: ['مستندات الموظفين', 'Employee documents'], letters: ['الخطابات', 'Letters'], custody: ['العهد', 'Custody'], custody_items: ['أصناف العهد', 'Custody items'],
  custody_names: ['مسميات العهد', 'Custody names'], clearance_marks: ['إخلاء الطرف', 'Clearance'], penalties: ['الجزاءات', 'Penalties'], penalty_deductions: ['خصومات الجزاءات', 'Penalty deductions'],
  violation_types: ['أنواع المخالفات', 'Violation types'], exit_visas: ['تأشيرات الخروج', 'Exit visas'], travel_tickets: ['تذاكر السفر', 'Travel tickets'], insurance_policies: ['وثائق التأمين', 'Insurance policies'],
  insurance_members: ['المؤمن عليهم', 'Insured members'], comp_credits: ['أيام التعويض', 'Comp days'], advance_deductions: ['أقساط السلف', 'Advance deductions'], work_sites: ['مواقع العمل', 'Work sites'],
  holidays: ['العطل الرسمية', 'Holidays'], leave_types: ['أنواع الإجازات', 'Leave types'], policies: ['السياسات', 'Policies'], policy_acks: ['الإقرار بالسياسات', 'Policy acknowledgements'],
  signature_requests: ['التوقيعات', 'Signatures'], form_issues: ['النماذج المصدرة', 'Issued forms'], form_templates: ['قوالب النماذج', 'Form templates'], guide_quiz_results: ['نتائج اختبار الدليل', 'Guide quiz results'],
  attendance: ['الحضور', 'Attendance'], shifts: ['الورديات', 'Shifts'], shift_roster: ['جدول الورديات', 'Shift roster'], timesheets: ['ساعات العمل', 'Timesheets'],
  payroll_runs: ['مسيرات الرواتب', 'Payroll runs'], payroll_lines: ['تفاصيل المسيرات', 'Payroll lines'], requests: ['الطلبات', 'Requests'], request_actions: ['إجراءات الطلبات', 'Request actions'], workflows: ['مسارات الاعتماد', 'Workflows'],
  job_openings: ['الوظائف الشاغرة', 'Job openings'], candidates: ['المرشحون', 'Candidates'], trainings: ['الدورات', 'Trainings'], training_plans: ['خطط التدريب', 'Training plans'], training_attendees: ['حضور الدورات', 'Training attendees'],
  review_cycles: ['دورات التقييم', 'Review cycles'], reviews: ['التقييمات', 'Reviews'], accounts: ['دليل الحسابات', 'Chart of accounts'], journal_entries: ['القيود', 'Journal entries'], journal_lines: ['سطور القيود', 'Journal lines'],
  cost_centers: ['مراكز التكلفة', 'Cost centers'], budgets: ['الموازنات', 'Budgets'], currencies: ['العملات', 'Currencies'], payments: ['المدفوعات والمقبوضات', 'Payments'], cheques: ['الشيكات', 'Cheques'],
  bank_recons: ['التسويات البنكية', 'Bank reconciliations'], bank_cleared: ['الحركات المسواة', 'Cleared items'], petty_funds: ['العهد النقدية', 'Petty cash funds'], petty_claims: ['مصروفات العهد النقدية', 'Petty cash claims'],
  fixed_assets: ['الأصول الثابتة', 'Fixed assets'], asset_depreciation: ['الإهلاك', 'Depreciation'], fiscal_closings: ['إقفال السنوات', 'Year-end closings'], period_locks: ['إقفال الفترات', 'Period locks'],
  opening_batches: ['الأرصدة الافتتاحية', 'Opening balances'], finance_permissions: ['صلاحيات المالية', 'Finance permissions'], parties: ['العملاء والموردون', 'Customers and suppliers'],
  sales_orders: ['أوامر البيع', 'Sales orders'], sales_order_lines: ['سطور أوامر البيع', 'Sales order lines'], sales_invoices: ['فواتير المبيعات', 'Sales invoices'], sales_invoice_lines: ['سطور فواتير المبيعات', 'Sales invoice lines'],
  delivery_notes: ['سندات التسليم', 'Delivery notes'], delivery_note_lines: ['سطور سندات التسليم', 'Delivery note lines'], credit_notes: ['الإشعارات الدائنة', 'Credit notes'], credit_note_lines: ['سطور الإشعارات', 'Credit note lines'],
  recurring_invoices: ['الفواتير المتكررة', 'Recurring invoices'], zatca_settings: ['إعدادات زاتكا', 'ZATCA settings'], zatca_docs: ['سجل زاتكا', 'ZATCA log'],
  purchase_orders: ['أوامر الشراء', 'Purchase orders'], purchase_order_lines: ['سطور أوامر الشراء', 'PO lines'], purchase_bills: ['فواتير المشتريات', 'Purchase bills'], purchase_bill_lines: ['سطور فواتير المشتريات', 'Bill lines'],
  goods_receipts: ['سندات الاستلام', 'Goods receipts'], goods_receipt_lines: ['سطور الاستلام', 'Receipt lines'], rfqs: ['طلبات عروض الأسعار', 'RFQs'], rfq_lines: ['سطور طلبات العروض', 'RFQ lines'],
  rfq_quotes: ['عروض الموردين', 'Supplier quotes'], rfq_quote_lines: ['سطور عروض الموردين', 'Quote lines'], supplier_ratings: ['تقييم الموردين', 'Supplier ratings'],
  items: ['الأصناف', 'Items'], item_units: ['وحدات الأصناف', 'Item units'], item_serials: ['الأرقام التسلسلية', 'Serial numbers'], warehouses: ['المستودعات', 'Warehouses'], stock_moves: ['حركات المخزون', 'Stock moves'],
  stock_batches: ['الدفعات', 'Batches'], stock_counts: ['الجرد', 'Stock counts'], stock_count_lines: ['سطور الجرد', 'Count lines'], stock_transfers: ['التحويلات', 'Transfers'], stock_transfer_lines: ['سطور التحويلات', 'Transfer lines'],
  crm_leads: ['العملاء المحتملون', 'Leads'], crm_activities: ['أنشطة العملاء', 'CRM activities'], marketing_campaigns: ['الحملات', 'Campaigns'], projects: ['المشاريع', 'Projects'], project_tasks: ['مهام المشاريع', 'Project tasks'],
  work_logs: ['سجلات العمل', 'Work logs'], work_files: ['ملفات سجلات العمل', 'Work log files'], work_tasks: ['مهام الأقسام', 'Department tasks'], work_task_people: ['إنجاز المهام', 'Task progress'], work_asks: ['طلب السجل اليومي', 'Daily log requests'],
  companies: ['بيانات المنشأة', 'Company'], group_delegates: ['التفويض بالاطلاع', 'View-only delegations'], group_view_opens: ['زيارات الاطلاع', 'View-only visits'], company_subscriptions: ['الاشتراك', 'Subscription'], members: ['المستخدمون', 'Users'], member_perms: ['الصلاحيات', 'Permissions'], invites: ['الدعوات', 'Invites'],
  company_documents: ['مستندات المنشأة', 'Company documents'], vehicles: ['السيارات', 'Vehicles'], custom_fields: ['الحقول المخصصة', 'Custom fields'], record_notes: ['الملاحظات', 'Notes'], code_lookups: ['محاولات رمز المنشأة', 'Code lookups'],
  audit_log: ['سجل التدقيق', 'Audit log'],
  access_log: ['سجل الوصول', 'Access log'],
  document_files: ['مرفقات المستندات', 'Document files'], contract_files: ['مرفقات العقود', 'Contract files'], custody_files: ['مرفقات العهد', 'Custody files'], request_attachments: ['مرفقات الطلبات', 'Request attachments'],
  travel_files: ['مرفقات السفر', 'Travel files'], candidate_files: ['مرفقات المرشحين', 'Candidate files'], company_document_files: ['مرفقات مستندات المنشأة', 'Company document files'], vehicle_files: ['مرفقات السيارات', 'Vehicle files'] };
// 0371: a change log names the record in words, never by its table: the names below, then the section it belongs to
const TBL_T = {
  gov_team: ['أمانة المجلس', 'Board secretariat'], gov_bodies: ['المجلس واللجان', 'Board and committees'], gov_members: ['أعضاء المجلس واللجان', 'Board members'], gov_meetings: ['اجتماعات المجلس', 'Board meetings'], gov_agenda_items: ['بنود جدول الأعمال', 'Agenda items'],
  gov_resolutions: ['قرارات المجلس', 'Board resolutions'], gov_votes: ['أصوات الأعضاء', 'Member votes'], gov_minutes_versions: ['نسخ المحاضر', 'Minutes versions'], gov_disclosures: ['إفصاحات تعارض المصالح', 'Conflict disclosures'], gov_docs: ['مستندات المجلس', 'Board documents'],
  gov_evaluations: ['تقييم المجلس', 'Board evaluation'], gov_calendar: ['تقويم الحوكمة', 'Governance calendar'], gov_insiders: ['قائمة المطلعين', 'Insiders list'], gov_blackouts: ['فترات الحظر', 'Blackout periods'], gov_invites: ['دعوات الاجتماعات', 'Meeting invitations'], gov_attendance: ['حضور الاجتماعات', 'Meeting attendance'],
  share_holders: ['المساهمون', 'Shareholders'], share_moves: ['حركة الأسهم', 'Share movements'], strat_plans: ['الخطة الاستراتيجية', 'Strategic plan'], doa_rules: ['جدول الصلاحيات', 'Authority matrix'], board_packs: ['حزم المجلس', 'Board packs'],
  legal_team: ['الفريق القانوني', 'Legal team'], legal_entities: ['الكيانات القانونية', 'Legal entities'], legal_cases: ['القضايا', 'Legal cases'], legal_hearings: ['الجلسات', 'Hearings'], legal_requests: ['الطلبات القانونية', 'Legal requests'], legal_matters: ['الملفات القانونية', 'Legal matters'], legal_poas: ['الوكالات', 'Powers of attorney'],
  legal_notices: ['الإنذارات والإخطارات', 'Legal notices'], legal_obligations: ['الالتزامات', 'Obligations'], legal_templates: ['نماذج العقود', 'Contract templates'], legal_ip: ['الملكية الفكرية', 'Intellectual property'], contract_clauses: ['بنود العقود', 'Contract clauses'], legal_access: ['من يطلع على الملف', 'File access'],
  grc_team: ['فرق المخاطر والتدقيق', 'Risk and audit teams'], grc_settings: ['إعدادات الحوكمة', 'Governance settings'], grc_controls: ['الضوابط', 'Controls'], grc_kris: ['مؤشرات المخاطر', 'Risk indicators'], grc_gifts: ['الهدايا', 'Gifts'], grc_coi: ['إفصاحات الموظفين', 'Staff disclosures'], risks: ['سجل المخاطر', 'Risk register'], risk_actions: ['خطط المعالجة', 'Risk actions'],
  loss_events: ['الحوادث والخسائر', 'Loss events'], audit_plans: ['خطة التدقيق', 'Audit plan'], audit_plan_items: ['بنود خطة التدقيق', 'Audit plan items'], audit_universe: ['عالم التدقيق', 'Audit universe'], audit_engagements: ['مهام التدقيق', 'Audit engagements'], audit_findings: ['ملاحظات التدقيق', 'Audit findings'], audit_access: ['دخول المدقق الخارجي', 'External auditor access'],
  capa: ['الإجراءات التصحيحية', 'Corrective actions'], pdpl_breaches: ['حوادث البيانات الشخصية', 'Personal data breaches'], pdpl_requests: ['طلبات أصحاب البيانات', 'Data subject requests'], bcm_plans: ['خطط الاستمرارية', 'Continuity plans'], bcm_processes: ['العمليات الحرجة', 'Critical processes'], vendor_risk: ['مخاطر الموردين', 'Vendor risk'],
  adm_settings: ['إعدادات الخدمات الإدارية', 'Administration settings'], adm_team: ['فريق الخدمات الإدارية', 'Administration team'], corr_items: ['المعاملات والخطابات', 'Correspondence'], mtg_minutes: ['محاضر الاجتماعات', 'Minutes'], supply_reqs: ['طلبات المستلزمات', 'Supply requests'], svc_jobs: ['طلبات الخدمات', 'Service jobs'], sec_incidents: ['البلاغات الأمنية', 'Security reports'],
  it_team: ['فريق التقنية', 'IT team'], it_assets: ['الأجهزة', 'IT assets'], it_software: ['البرامج والتراخيص', 'Software and licences'], it_access: ['صلاحيات الأنظمة', 'System access'], it_systems: ['الأنظمة', 'Systems'], it_groups: ['مجموعات الدعم', 'Support groups'], it_settings: ['إعدادات التقنية', 'IT settings'],
  api_keys: ['مفاتيح الربط', 'API keys'], security_cfg: ['إعدادات الأمان', 'Security settings'], field_settings: ['إعدادات الحقول', 'Field settings'], lead_forms: ['نماذج التقاط العملاء', 'Lead forms'], crm_pipelines: ['خطوط البيع', 'Pipelines'], sales_settings: ['إعدادات المبيعات', 'Sales settings'], price_lists: ['قوائم الأسعار', 'Price lists'],
  payment_batches: ['دفعات السداد', 'Payment batches'], appr_rules: ['مسارات الاعتماد', 'Approval rules'], account_deletions: ['طلبات حذف الحساب', 'Account deletion requests'], dept_delegations: ['تفويض الصلاحيات', 'Delegations'], pay_groups: ['مجموعات الرواتب', 'Payroll groups'], positions: ['المناصب', 'Positions'] };
const TBL_P = [[/^(gov|share|strat|bsc|board)_/, ['المجلس والاستراتيجية', 'Board and strategy']], [/^legal_|^contract_/, ['الشؤون القانونية', 'Legal affairs']], [/^(grc|risk|csa|bcm|pdpl|vendor|loss|policy|ai)_/, ['المخاطر والالتزام', 'Risk and compliance']], [/^audit_/, ['التدقيق الداخلي', 'Internal audit']],
  [/^(capa|calib|qms|quality)/, ['الجودة', 'Quality']], [/^it_/, ['تقنية المعلومات', 'IT']], [/^(cs|csat)_/, ['خدمة العملاء', 'Customer service']], [/^(mkt|marketing|pr|content|crm)_/, ['التسويق والفرص', 'Marketing and CRM']], [/^(sales|price|rebate|shop|store|pos|consumer|trade|customer)/, ['المبيعات', 'Sales']],
  [/^(proj|project|rd|resource)_/, ['المشاريع', 'Projects']], [/^(mfg|mo|mps|bom|std|eng|subcon|batch)_/, ['التصنيع', 'Manufacturing']], [/^(stock|transfer|pick|putaway|sop|scm|scmc|supply|shipment|demand|reorder|transit)/, ['المخزون والتوريد', 'Stock and supply']],
  [/^(fin|corp|lessor|lc|capex|alloc|analytic|budget|group|tax|book|currency|payment|ic|fs|bank|credit)/, ['المالية', 'Finance']], [/^(ga|housing|camp|safety|hse|att|face|prof|lti|bonus|pip|talent|job|train|payslip|pay|org|work|establish)/, ['الموارد البشرية', 'Human resources']],
  [/^(adm|fac|fleet|gate|guard|key|mail|material|corr|mtg|exec|vehicle|paper|svc|delivery|maint)/, ['الخدمات الإدارية', 'Administration']]];
const tblTitle = k => { const x = TBL_T[k] || EXP_T[k] || (TBL_P.find(p => p[0].test(k)) || [])[1] || ['سجل آخر', 'Other record']; return x[LANG === 'en' ? 1 : 0]; };
const EXP_C = { name: ['الاسم', 'Name'], full_name: ['الاسم الكامل', 'Full name'], emp_no: ['الرقم الوظيفي', 'Employee no.'], national_id: ['رقم الهوية', 'ID number'], nationality: ['الجنسية', 'Nationality'],
  job_title: ['المسمى الوظيفي', 'Job title'], hire_date: ['تاريخ المباشرة', 'Hire date'], end_date: ['تاريخ الانتهاء', 'End date'], basic: ['الراتب الأساسي', 'Basic salary'], housing: ['بدل السكن', 'Housing'],
  transport: ['بدل النقل', 'Transport'], phone: ['الجوال', 'Mobile'], email: ['البريد الإلكتروني', 'E-mail'], iban: ['الآيبان', 'IBAN'], date: ['التاريخ', 'Date'], no: ['الرقم', 'No.'], code: ['الرمز', 'Code'],
  amount: ['المبلغ', 'Amount'], total: ['الإجمالي', 'Total'], subtotal: ['قبل الضريبة', 'Subtotal'], vat: ['الضريبة', 'VAT'], qty: ['الكمية', 'Qty'], price: ['السعر', 'Price'], status: ['الحالة', 'Status'],
  note: ['ملاحظة', 'Note'], reason: ['السبب', 'Reason'], kind: ['النوع', 'Kind'], type: ['النوع', 'Type'], title: ['العنوان', 'Title'], description: ['الوصف', 'Description'], start_date: ['تاريخ البداية', 'Start date'],
  due_date: ['تاريخ الاستحقاق', 'Due date'], expiry_date: ['تاريخ الانتهاء', 'Expiry date'], file_name: ['اسم الملف', 'File name'], debit: ['مدين', 'Debit'], credit: ['دائن', 'Credit'], memo: ['البيان', 'Memo'],
  month: ['الشهر', 'Month'], days: ['الأيام', 'Days'], role: ['الصلاحية', 'Role'], created_at: ['تاريخ الإنشاء', 'Created at'],
  // the other fields of the change log (C25, C26), without _id / _name: what the owner and the auditor read instead of a column's code
  active: ['مفعّل', 'Active'], at: ['الوقت', 'Time'], by_name: ['بواسطة', 'By'], user_id: ['المستخدم', 'User'], source: ['المصدر', 'Source'], body: ['النص', 'Text'], category: ['التصنيف', 'Category'], by_user: ['بواسطة', 'By'], version: ['الإصدار', 'Version'],
  owner: ['المسؤول', 'Owner'], due_on: ['الموعد', 'Due on'], approved_by: ['اعتمده', 'Approved by'], approved: ['اعتمده', 'Approved by'], entry: ['القيد', 'Journal entry'], cost_entry: ['قيد التكلفة', 'Cost entry'], plan: ['الخطة', 'Plan'],
  seq: ['الترتيب', 'Order'], sort: ['الترتيب', 'Order'], place: ['المكان', 'Place'], location: ['الموقع', 'Location'], done_at: ['وقت الإنجاز', 'Done at'], done_on: ['تاريخ الإنجاز', 'Done on'], done_by: ['أنجزه', 'Done by'], result: ['النتيجة', 'Result'],
  outcome: ['النتيجة', 'Outcome'], conclusion: ['الخلاصة', 'Conclusion'], action: ['الإجراء', 'Action'], actions: ['الإجراءات', 'Actions'], void_reason: ['سبب الإلغاء', 'Reason for cancelling'], ref: ['المرجع', 'Reference'], ref_no: ['رقم المرجع', 'Reference no.'],
  period_from: ['من فترة', 'Period from'], period_to: ['إلى فترة', 'Period to'], period: ['الفترة', 'Period'], case: ['القضية', 'Case'], value: ['القيمة', 'Value'], contract_value: ['قيمة العقد', 'Contract value'], created_by: ['أنشأه', 'Created by'],
  created: ['أنشأه', 'Created by'], member: ['العضو', 'Member'], meeting: ['الاجتماع', 'Meeting'], requested_by: ['طلبه', 'Requested by'], requested: ['مقدم الطلب', 'Requested by'], closed_on: ['تاريخ الإغلاق', 'Closed on'], closed_by: ['أغلقه', 'Closed by'],
  close_note: ['ملاحظة الإغلاق', 'Closing note'], data: ['البيانات', 'Data'], engagement: ['مهمة التدقيق', 'Audit engagement'], resolution: ['القرار', 'Resolution'], day: ['اليوم', 'Day'], order: ['الأمر', 'Order'], invoice: ['الفاتورة', 'Invoice'],
  invoice_no: ['رقم الفاتورة', 'Invoice no.'], body_id: ['المجلس أو اللجنة', 'Board or committee'], submitted_at: ['وقت التقديم', 'Submitted at'], submitted_by: ['قدّمه', 'Submitted by'], decision: ['القرار', 'Decision'], decision_note: ['ملاحظة القرار', 'Decision note'],
  decide_note: ['ملاحظة القرار', 'Decision note'], decided_by: ['قرّره', 'Decided by'], decided: ['قرّره', 'Decided by'], decided_on: ['تاريخ القرار', 'Decided on'], decided_at: ['وقت القرار', 'Decided at'], subject: ['الموضوع', 'Subject'],
  vehicle: ['المركبة', 'Vehicle'], matter: ['الملف القانوني', 'Legal matter'], added_at: ['وقت الإضافة', 'Added at'], added_by: ['أضافه', 'Added by'], lines: ['البنود', 'Lines'], items: ['الأصناف', 'Items'], campaign: ['الحملة', 'Campaign'],
  request: ['الطلب', 'Request'], budget: ['الموازنة', 'Budget'], cost_budget: ['موازنة التكلفة', 'Cost budget'], detail: ['التفاصيل', 'Detail'], details: ['التفاصيل', 'Details'], expires_on: ['تاريخ الانتهاء', 'Expires on'], expires_at: ['وقت الانتهاء', 'Expires at'],
  expiry: ['تاريخ الانتهاء', 'Expiry'], agreement: ['العقد', 'Contract'], contract: ['العقد', 'Contract'], basis: ['الأساس', 'Basis'], currency: ['العملة', 'Currency'], asset: ['الأصل', 'Asset'], valid_from: ['ساري من', 'Valid from'],
  valid_to: ['ساري حتى', 'Valid to'], valid_until: ['ساري حتى', 'Valid until'], issued_at: ['وقت الإصدار', 'Issued at'], issued_on: ['تاريخ الإصدار', 'Issued on'], issued_by: ['أصدره', 'Issued by'], summary: ['الملخص', 'Summary'],
  risk: ['الخطر', 'Risk'], group: ['المجموعة', 'Group'], grp: ['المجموعة', 'Group'], review_on: ['موعد المراجعة', 'Review on'], review: ['المراجعة', 'Review'], review_note: ['ملاحظة المراجعة', 'Review note'], reviewed_by: ['راجعه', 'Reviewed by'],
  area: ['النطاق', 'Area'], scope: ['النطاق', 'Scope'], doc: ['المستند', 'Document'], since: ['منذ', 'Since'], sent_at: ['وقت الإرسال', 'Sent at'], fx_rate: ['سعر الصرف', 'Exchange rate'], fx_total: ['الإجمالي بالعملة', 'Total in currency'],
  rate: ['النسبة أو السعر', 'Rate'], start_on: ['تاريخ البداية', 'Start date'], starts_on: ['تاريخ البداية', 'Start date'], date_from: ['من تاريخ', 'From date'], date_to: ['إلى تاريخ', 'To date'], starts: ['البداية', 'Starts'], end_on: ['تاريخ النهاية', 'End date'],
  ends_on: ['تاريخ النهاية', 'End date'], ends: ['النهاية', 'Ends'], ends_at: ['وقت النهاية', 'Ends at'], starts_at: ['وقت البداية', 'Starts at'], started_at: ['وقت البدء', 'Started at'], ended_at: ['وقت الانتهاء', 'Ended at'], custom: ['حقول إضافية', 'Extra fields'],
  driver: ['السائق', 'Driver'], level: ['المستوى', 'Level'], cost: ['التكلفة', 'Cost'], label: ['التسمية', 'Label'], mo_id: ['أمر الإنتاج', 'Production order'], serial: ['الرقم التسلسلي', 'Serial no.'], signed_at: ['وقت التوقيع', 'Signed at'],
  signed: ['الموقّع', 'Signed by'], signer: ['الموقّع', 'Signer'], months: ['عدد الأشهر', 'Months'], bill: ['فاتورة المورد', 'Supplier bill'], shares: ['عدد الأسهم', 'Shares'], id_no: ['رقم الهوية', 'ID number'], delivered_at: ['وقت التسليم', 'Delivered at'],
  channel: ['القناة', 'Channel'], carrier: ['الناقل', 'Carrier'], capacity: ['الطاقة', 'Capacity'], dept: ['القسم', 'Department'], department: ['القسم', 'Department'], branch: ['الفرع', 'Branch'], employee: ['الموظف', 'Employee'],
  occurred_on: ['تاريخ الحدوث', 'Occurred on'], response: ['الرد', 'Response'], authority: ['الجهة', 'Authority'], evidence: ['الدليل', 'Evidence'], contact: ['جهة الاتصال', 'Contact'], firm: ['المكتب', 'Firm'], policy: ['السياسة', 'Policy'],
  attendees: ['الحضور', 'Attendees'], audience: ['الجمهور', 'Audience'], assessed_on: ['تاريخ التقييم', 'Assessed on'], end_reason: ['سبب الانتهاء', 'Reason for ending'], org: ['الجهة', 'Organisation'], mode: ['الطريقة', 'Mode'], received_on: ['تاريخ الاستلام', 'Received on'],
  received_by: ['استلمه', 'Received by'], country: ['الدولة', 'Country'], city: ['المدينة', 'City'], district: ['الحي', 'District'], street: ['الشارع', 'Street'], postal_code: ['الرمز البريدي', 'Postal code'], address: ['العنوان', 'Address'],
  vat_rate: ['نسبة الضريبة', 'VAT rate'], year_end: ['نهاية السنة', 'Year end'], grade: ['الدرجة', 'Grade'], quarter: ['الربع', 'Quarter'], required: ['مطلوب', 'Required'], journal: ['القيد', 'Journal entry'], unit: ['الوحدة', 'Unit'],
  payment: ['السند', 'Payment'], ticket: ['التذكرة', 'Ticket'], batch: ['الدفعة', 'Batch'], short_address: ['العنوان المختصر', 'Short address'], done_note: ['ملاحظة الإنجاز', 'Completion note'], target: ['المستهدف', 'Target'], frequency: ['التكرار', 'Frequency'],
  every_months: ['كل كم شهر', 'Every (months)'], notice_days: ['مدة الإشعار بالأيام', 'Notice days'], person: ['الشخص', 'Person'], perm: ['الصلاحية', 'Permission'], reported_by: ['أبلغ عنه', 'Reported by'], requester: ['مقدم الطلب', 'Requester'],
  objective: ['الهدف', 'Objective'], obligation: ['الالتزام', 'Obligation'], returned_on: ['تاريخ الإرجاع', 'Returned on'], return_note: ['ملاحظة الإرجاع', 'Return note'], auto_renew: ['تجديد تلقائي', 'Auto renew'], run: ['المسير', 'Payroll run'],
  sales_rep: ['المندوب', 'Sales rep'], scores: ['الدرجات', 'Scores'], paid_on: ['تاريخ الدفع', 'Paid on'], parent: ['التابع له', 'Parent'], activity: ['النشاط', 'Activity'], assignee: ['المكلف', 'Assignee'], assigned_on: ['تاريخ التكليف', 'Assigned on'],
  planned_on: ['التاريخ المخطط', 'Planned on'], source_url: ['رابط المصدر', 'Source link'], spent: ['المصروف', 'Spent'], po_id: ['أمر الشراء', 'Purchase order'], stage: ['المرحلة', 'Stage'], milestone: ['المرحلة', 'Milestone'], tags: ['الوسوم', 'Tags'],
  system: ['النظام', 'System'], terms: ['الشروط', 'Terms'], from_wh: ['من مستودع', 'From warehouse'], to_wh: ['إلى مستودع', 'To warehouse'], program: ['البرنامج', 'Programme'], manager: ['المدير', 'Manager'], control: ['الضابط', 'Control'],
  provider: ['مزود الخدمة', 'Provider'], material: ['المادة', 'Material'], published_at: ['وقت النشر', 'Published at'], training: ['الدورة', 'Training'], updated_at: ['وقت التعديل', 'Updated at'], updated_by: ['عدّله', 'Updated by'],
  metric: ['المؤشر', 'Metric'], billing: ['طريقة الفوترة', 'Billing'], min_amount: ['الحد الأدنى', 'Minimum amount'], max_amount: ['الحد الأعلى', 'Maximum amount'], birth_date: ['تاريخ الميلاد', 'Birth date'], counterparty: ['الطرف الآخر', 'Counterparty'],
  approved_on: ['تاريخ الاعتماد', 'Approved on'], approved_at: ['وقت الاعتماد', 'Approved at'], enabled: ['مفعّل', 'Enabled'], credit_note: ['الإشعار الدائن', 'Credit note'], written_by: ['كتبه', 'Written by'], about: ['نبذة', 'About'],
  account: ['الحساب', 'Account'], account_code: ['الحساب', 'Account'], account_emptied: ['أُفرغ الحساب', 'Account emptied'], cost_center: ['مركز التكلفة', 'Cost centre'], party: ['الطرف', 'Party'], customer: ['العميل', 'Customer'],
  supplier: ['المورد', 'Supplier'], item: ['الصنف', 'Item'], warehouse: ['المستودع', 'Warehouse'], project: ['المشروع', 'Project'], task: ['المهمة', 'Task'], lead: ['الفرصة', 'Lead'], name_en: ['الاسم بالإنجليزية', 'Name in English'],
  title_en: ['العنوان بالإنجليزية', 'Title in English'], full_name_en: ['الاسم الكامل بالإنجليزية', 'Full name in English'], cr_no: ['رقم السجل التجاري', 'CR number'], vat_no: ['الرقم الضريبي', 'VAT number'], bank: ['البنك', 'Bank'],
  credit_limit: ['حد الائتمان', 'Credit limit'], terms_days: ['مدة السداد بالأيام', 'Payment terms (days)'], retention_pct: ['نسبة المحتجز', 'Retention %'], salvage: ['القيمة المتبقية', 'Salvage value'], life_months: ['العمر بالأشهر', 'Life in months'],
  sponsorship: ['الكفالة', 'Sponsorship'], gender: ['الجنس', 'Gender'], notes: ['الملاحظات', 'Notes'], color: ['اللون', 'Colour'], likelihood: ['الاحتمال', 'Likelihood'], impact: ['الأثر', 'Impact'], severity: ['الشدة', 'Severity'],
  sub: ['التفصيل', 'Detail'], discount: ['الخصم', 'Discount'], paid: ['المدفوع', 'Paid'], balance: ['الرصيد', 'Balance'], sale_price: ['سعر البيع', 'Sale price'], purchase_price: ['سعر الشراء', 'Purchase price'], reorder_level: ['حد إعادة الطلب', 'Reorder level'],
  shift_id: ['الوردية', 'Shift'], work_site_id: ['موقع العمل', 'Work site'], other_allowances: ['بدلات أخرى', 'Other allowances'], from_date: ['من تاريخ', 'From date'], to_date: ['إلى تاريخ', 'To date'], hours: ['الساعات', 'Hours'],
  is_saudi: ['سعودي', 'Saudi'], mobile: ['الجوال', 'Mobile'], roles: ['الأدوار', 'Roles'], perms: ['الصلاحيات', 'Permissions'], step: ['مرحلة الاعتماد', 'Approval step'], route: ['مسار الاعتماد', 'Approval route'], payload: ['تفاصيل الطلب', 'Request details'],
  prepared_by: ['أعدّه', 'Prepared by'], prepared_at: ['وقت الإعداد', 'Prepared at'], prepared_name: ['اسم من أعدّه', 'Prepared by (name)'], reviewed_at: ['وقت المراجعة', 'Reviewed at'], posted_by: ['رحّله', 'Posted by'], posted_at: ['وقت الترحيل', 'Posted at'],
  paid_at: ['وقت الدفع', 'Paid at'], closed_at: ['وقت الإغلاق', 'Closed at'], cancelled_at: ['وقت الإلغاء', 'Cancelled at'], year: ['السنة', 'Year'], check_in: ['الحضور', 'Check-in'], check_out: ['الانصراف', 'Check-out'], late_min: ['دقائق التأخير', 'Late minutes'],
  early_min: ['دقائق الخروج المبكر', 'Early-leave minutes'], worked_min: ['دقائق العمل', 'Minutes worked'], extra_min: ['الدقائق الإضافية', 'Extra minutes'], ot_min: ['الإضافي المعتمد', 'Approved overtime'], permit_min: ['دقائق الاستئذان', 'Permission minutes'],
  start_time: ['وقت البداية', 'Start time'], end_time: ['وقت النهاية', 'End time'], grace_min: ['مهلة التأخير', 'Grace minutes'], break_min: ['الاستراحة', 'Break'], work_days: ['أيام العمل', 'Working days'], is_default: ['افتراضية', 'Default'],
  lat: ['خط العرض', 'Latitude'], lng: ['خط الطول', 'Longitude'], radius_m: ['نطاق الموقع (م)', 'radius m'], progress: ['نسبة الإنجاز', 'Completion rate'], priority: ['الأولوية', 'Priority'], due: ['الموعد', 'Due'], att_enabled: ['تفعيل الحضور', 'Attendance on'],
  att_start: ['بداية الحضور', 'Attendance start'], modules: ['الأقسام المفعّلة', 'Enabled modules'], logo: ['الشعار', 'Logo'], contract_type: ['نوع العقد', 'Contract type'], renewal_no: ['رقم التجديد', 'Renewal number'], doc_type: ['نوع المستند', 'Document type'],
  doc_no: ['رقم المستند', 'Document no.'], issue_date: ['تاريخ الإصدار', 'Issue date'], score: ['الدرجة', 'Score'], rating: ['التقييم', 'Rating'], direction: ['النوع', 'Type'], method: ['طريقة الدفع', 'Payment method'] };
// the fields of the main records (employees, parties, items, company settings, payroll, attendance, reviews): named in the change log and in exports
const EXP_C2 = { att_any_place: ['الحضور من أي مكان', 'Attendance from anywhere'], att_device: ['جهاز الحضور', 'Attendance device'], att_device_at: ['وقت ربط جهاز الحضور', 'Attendance device linked at'], att_exempt: ['معفى من الحضور', 'Exempt from attendance'], att_selfie: ['صورة عند الحضور', 'Photo at the punch'],
  border_no: ['رقم الحدود', 'Border number'], buddy_id: ['الزميل المرافق', 'Buddy'], can_request_purchase: ['يطلب الشراء', 'May request purchases'], daily_rate: ['الأجر اليومي', 'Daily rate'], dependents: ['عدد المرافقين', 'Dependants'],
  dir_email: ['إظهار البريد في الدليل', 'Email shown in the directory'], dir_phone: ['إظهار الجوال في الدليل', 'Mobile shown in the directory'], education: ['المؤهل', 'Education'], emergency_name: ['اسم جهة الطوارئ', 'Emergency contact'], emergency_phone: ['جوال الطوارئ', 'Emergency phone'],
  emergency_relation: ['صلة جهة الطوارئ', 'Emergency contact relation'], establishment_id: ['المنشأة الفرعية', 'Establishment'], ext: ['التحويلة', 'Extension'], final_exit: ['خروج نهائي', 'Final exit'], final_exit_on: ['تاريخ الخروج النهائي', 'Final exit date'],
  first_day: ['أول يوم', 'First day'], gosi_new: ['مشترك جديد في التأمينات', 'New GOSI subscriber'], housing_in_kind: ['سكن عيني', 'Housing in kind'], housing_in_kind_since: ['السكن العيني منذ', 'Housing in kind since'], iqama_job: ['المهنة في الإقامة', 'Occupation on the iqama'],
  jd_id: ['الوصف الوظيفي', 'Job description'], job_title_en: ['المسمى بالإنجليزية', 'Job title in English'], leave_open_date: ['تاريخ رصيد الإجازات الافتتاحي', 'Opening leave balance date'], leave_open_days: ['رصيد الإجازات الافتتاحي', 'Opening leave balance'], leave_policy_id: ['سياسة الإجازات', 'Leave policy'],
  license_req: ['يتطلب رخصة مهنية', 'Professional licence required'], marital_status: ['الحالة الاجتماعية', 'Marital status'], national_address: ['العنوان الوطني', 'National address'], official_profession: ['المهنة الرسمية', 'Official occupation'], pay_basis: ['أساس الأجر', 'Pay basis'],
  pay_group_id: ['مجموعة الرواتب', 'Pay group'], position_id: ['المنصب', 'Position'], probation_end: ['نهاية فترة التجربة', 'End of probation'], rehire: ['قابل لإعادة التوظيف', 'Eligible for rehire'], rehire_note: ['ملاحظة إعادة التوظيف', 'Rehire note'],
  service_from: ['بداية الخدمة', 'Service from'], specialization: ['التخصص', 'Specialisation'], sponsor_name: ['اسم الكفيل', 'Sponsor name'], ticket_amount: ['قيمة التذكرة', 'Ticket amount'], ticket_class: ['درجة التذكرة', 'Ticket class'],
  ticket_dest: ['وجهة التذكرة', 'Ticket destination'], ticket_dest_en: ['وجهة التذكرة بالإنجليزية', 'Ticket destination in English'], ticket_every: ['دورية التذكرة', 'Ticket every'], ticket_persons: ['عدد تذاكر السفر', 'Ticket persons'], add_no: ['الرقم الإضافي', 'Additional number'],
  bld_no: ['رقم المبنى', 'Building number'], buyer_type: ['نوع المشتري', 'Buyer type'], disc_days: ['مدة خصم السداد المبكر بالأيام', 'Early-payment discount days'], disc_pct: ['نسبة خصم السداد المبكر', 'Early-payment discount %'], group_company_id: ['شركة في المجموعة', 'Group company'],
  group_limit: ['حد ائتمان المجموعة', 'Group credit limit'], lc_cert_expiry: ['انتهاء شهادة المحتوى المحلي', 'Local content certificate expiry'], local_content_pct: ['نسبة المحتوى المحلي', 'Local content %'], price_list_id: ['قائمة الأسعار', 'Price list'], related_party: ['طرف ذو علاقة', 'Related party'],
  related_relation: ['نوع العلاقة', 'Relation'], size_class: ['فئة الحجم', 'Size class'], spend_cat_id: ['فئة الإنفاق', 'Spend category'], sup_status: ['حالة اعتماد المورد', 'Supplier approval status'], sup_status_at: ['وقت تغيير حالة المورد', 'Supplier status changed at'],
  sup_status_by: ['غيّر حالة المورد', 'Supplier status changed by'], sup_status_reason: ['سبب حالة المورد', 'Supplier status reason'], sup_status_until: ['حالة المورد حتى', 'Supplier status until'], territory_id: ['منطقة البيع', 'Sales territory'], wht_cert_expiry: ['انتهاء شهادة ضريبة الاستقطاع', 'Withholding certificate expiry'],
  wht_cert_no: ['رقم شهادة ضريبة الاستقطاع', 'Withholding certificate no.'], wht_treaty_country: ['دولة الاتفاقية الضريبية', 'Tax treaty country'], wht_treaty_rate: ['نسبة الاتفاقية الضريبية', 'Tax treaty rate'], wht_type: ['نوع ضريبة الاستقطاع', 'Withholding tax type'], attrs: ['خصائص الصنف', 'Item attributes'],
  barcode: ['الباركود', 'Barcode'], cost_method: ['طريقة التكلفة', 'Costing method'], internal_use: ['للاستعمال الداخلي', 'Internal use'], min_margin: ['أقل هامش ربح', 'Minimum margin'], min_price: ['أقل سعر بيع', 'Minimum price'],
  plu: ['رمز الميزان', 'Scale code (PLU)'], qc_hold: ['يوقف للفحص عند الاستلام', 'Held for inspection on receipt'], reorder_qty: ['كمية إعادة الطلب', 'Reorder quantity'], safety_stock: ['مخزون الأمان', 'Safety stock'], shelf_days: ['مدة الصلاحية بالأيام', 'Shelf life (days)'],
  shop: ['يظهر في المتجر', 'Shown in the shop'], shop_desc: ['وصف المتجر', 'Shop description'], std_cost: ['التكلفة المعيارية', 'Standard cost'], template_id: ['القالب', 'Template'], track_expiry: ['تتبع تاريخ الصلاحية', 'Track expiry'],
  track_serial: ['تتبع الأرقام التسلسلية', 'Track serial numbers'], vat_exempt_code: ['رمز الإعفاء من الضريبة', 'VAT exemption code'], vat_exempt_reason: ['سبب الإعفاء من الضريبة', 'VAT exemption reason'], volume_m3: ['الحجم (م³)', 'Volume (m³)'], warranty_months: ['مدة الضمان بالأشهر', 'Warranty (months)'],
  weight_kg: ['الوزن (كجم)', 'Weight (kg)'], fs_line: ['بند القوائم المالية', 'Financial statement line'], inactive: ['موقوف', 'Inactive'], is_header: ['حساب رئيسي', 'Header account'], no_manual: ['يمنع القيد اليدوي', 'No manual entries'],
  parent_code: ['الحساب الرئيسي', 'Parent account'], branch_strict: ['مقيد بفروعه فقط', 'Limited to own branches'], branches: ['الفروع', 'Branches'], custom_role_id: ['الدور المخصص', 'Custom role'], extra_roles: ['أدوار إضافية', 'Extra roles'],
  must_change_password: ['يغيّر كلمة المرور عند الدخول', 'Must change password'], about_en: ['النبذة بالإنجليزية', 'About in English'], allowed_domains: ['نطاقات البريد المسموحة', 'Allowed e-mail domains'], allowed_ips: ['عناوين IP المسموحة', 'Allowed IP addresses'], annual_workdays: ['أيام العمل في السنة', 'Working days a year'],
  att_deduct_late: ['خصم التأخير', 'Deduct lateness'], att_geofence: ['التحقق من موقع الحضور', 'Attendance location check'], att_offline: ['الحضور دون إنترنت', 'Offline attendance'], att_offline_hours: ['مهلة الحضور دون إنترنت بالساعات', 'Offline attendance window (hours)'], bank_file: ['ملف البنك', 'Bank file'],
  bill_approve_above: ['اعتماد فواتير المشتريات فوق مبلغ', 'Approve bills above'], book_currency: ['عملة الدفاتر', 'Book currency'], books_closed_through: ['الدفاتر مقفلة حتى', 'Books closed through'], branch_stock: ['المخزون حسب الفرع', 'Stock by branch'], budget_block: ['منع تجاوز الميزانية', 'Block over-budget'],
  chat_greeting: ['رسالة ترحيب المحادثة', 'Chat greeting'], chat_review_on: ['مراجعة المحادثات', 'Chat review'], chat_reviewers: ['مراجعو المحادثات', 'Chat reviewers'], chat_translate: ['ترجمة المحادثات', 'Chat translation'], cheque_layout: ['تصميم الشيك', 'Cheque layout'],
  contract_calendar: ['تقويم العقود', 'Contract calendar'], core_values: ['قيم المنشأة', 'Core values'], doc_layouts: ['تصميم المستندات', 'Document layouts'], ecl_rates: ['نسب الخسائر الائتمانية المتوقعة', 'Expected credit loss rates'], eos_commission: ['العمولة في نهاية الخدمة', 'Commission in end of service'],
  eos_commission_months: ['أشهر متوسط العمولة', 'Commission average months'], expat_fees: ['رسوم غير السعوديين', 'Expatriate fees'], export_restricted: ['تقييد التصدير', 'Export restricted'], fy_end_month: ['شهر نهاية السنة المالية', 'Fiscal year-end month'], gosi_no: ['رقم المنشأة في التأمينات', 'GOSI establishment no.'],
  heard_from: ['كيف عرفت وعد', 'Heard of Waad from'], hire_checks_required: ['فحوص ما قبل المباشرة إلزامية', 'Pre-hire checks required'], hour_basis: ['أساس حساب الساعة', 'Hourly basis'], hr_manager: ['مدير الموارد البشرية', 'HR manager'], idle_minutes: ['الخروج التلقائي بعد (دقيقة)', 'Sign out when idle (minutes)'],
  income_tax_rate: ['نسبة ضريبة الدخل', 'Income tax rate'], industry: ['النشاط', 'Industry'], kpi_targets: ['مستهدفات المؤشرات', 'KPI targets'], leave_max_absent_pct: ['أعلى نسبة غياب مسموحة في الإجازات', 'Most of a team on leave (%)'], license_block: ['منع الإسناد دون رخصة سارية', 'Block without a valid licence'],
  lock_after: ['قفل الحساب بعد محاولات', 'Lock after attempts'], lock_minutes: ['مدة قفل الحساب بالدقائق', 'Lock time (minutes)'], idle_scope: ['يشمله الخروج التلقائي', 'Who the idle sign-out covers'], edit_reason: ['متى يُطلب سبب التعديل', 'When an edit needs a reason'], loyalty_earn: ['نقاط الولاء لكل ريال', 'Loyalty points earned'], loyalty_min: ['أقل نقاط للاستبدال', 'Minimum points to redeem'], loyalty_on: ['برنامج الولاء', 'Loyalty programme'],
  loyalty_value: ['قيمة نقطة الولاء', 'Loyalty point value'], mask_sensitive: ['إخفاء البيانات الحساسة', 'Mask sensitive data'], mfa_required: ['إلزام التحقق بخطوتين', 'Two-step verification required'], mhrsd_no: ['رقم المنشأة في الموارد البشرية', 'MHRSD establishment no.'], monthly_report: ['التقرير الشهري', 'Monthly report'],
  monthly_report_sent: ['آخر إرسال للتقرير الشهري', 'Monthly report last sent'], weekly_report: ['التقرير الأسبوعي', 'Weekly report'], weekly_report_sent: ['آخر إرسال للتقرير الأسبوعي', 'Weekly report last sent'], nitaqat: ['إعدادات نطاقات', 'Nitaqat settings'], objection_days: ['مهلة الاعتراض بالأيام', 'Objection period (days)'],
  onboarding_items: ['بنود التهيئة', 'Onboarding items'], org_visibility: ['من يرى الهيكل التنظيمي', 'Who sees the org chart'], owner_phone: ['جوال المالك', 'Owner mobile'], pay_approve_over: ['اعتماد الدفع فوق مبلغ', 'Approve payments above'], pay_day: ['يوم الصرف', 'Pay day'],
  payroll_cutoff: ['يوم إقفال الرواتب', 'Payroll cut-off day'], payslip_auto_mail: ['إرسال قسيمة الراتب تلقائيا', 'Payslips mailed automatically'], per_diem_in: ['بدل الانتداب داخل المملكة', 'Per diem inside the Kingdom'], per_diem_out: ['بدل الانتداب خارج المملكة', 'Per diem abroad'], perf_scale: ['سلم التقييم', 'Rating scale'],
  perf_targets: ['مستهدفات الأداء', 'Performance targets'], permit_hours_month: ['ساعات الاستئذان في الشهر', 'Permission hours a month'], po_approve_above: ['اعتماد أوامر الشراء فوق مبلغ', 'Approve purchase orders above'], po_split_days: ['مدة كشف تجزئة الشراء بالأيام', 'Split-purchase window (days)'], pos_max_disc: ['أعلى خصم في نقطة البيع', 'Highest POS discount'],
  pos_offline: ['البيع دون إنترنت', 'POS offline'], print_prefs: ['إعدادات الطباعة', 'Print settings'], purchase_requesters: ['من يطلب الشراء', 'Who requests purchases'], pw_complex: ['كلمة مرور مركبة', 'Complex password'], pw_history: ['منع تكرار كلمات المرور السابقة', 'Password history'],
  pw_min_len: ['أقل طول لكلمة المرور', 'Minimum password length'], ramadan_from: ['بداية رمضان', 'Ramadan from'], ramadan_to: ['نهاية رمضان', 'Ramadan to'], ramadan_hours: ['ساعات العمل في رمضان', 'Ramadan hours'], ramadan_start: ['بداية الدوام في رمضان', 'Ramadan start time'],
  ramadan_end: ['نهاية الدوام في رمضان', 'Ramadan end time'], report_delivery: ['طريقة إرسال التقارير', 'Report delivery'], reports: ['التقارير الدورية', 'Periodic reports'], reports_sent: ['آخر إرسال للتقارير', 'Reports last sent'], request_escalate_days: ['تصعيد الطلب بعد أيام', 'Escalate a request after (days)'],
  request_sla_days: ['مهلة الرد على الطلب بالأيام', 'Request reply time (days)'], retention: ['مدد الحفظ', 'Retention periods'], saudi_share_pct: ['نسبة الملكية السعودية', 'Saudi ownership %'], size_band: ['فئة حجم المنشأة', 'Company size band'], solo_approval: ['اعتماد المالك وحده', 'Sole owner approval'],
  support_sla_hours: ['مهلة الرد على الدعم بالساعات', 'Support reply time (hours)'], unified_no: ['الرقم الموحد', 'Unified number'], uses_cs: ['يستخدم خدمة العملاء', 'Uses customer service'], uses_mfg: ['يستخدم التصنيع', 'Uses manufacturing'], uses_pos: ['يستخدم نقطة البيع', 'Uses point of sale'],
  vat_period: ['فترة الإقرار الضريبي', 'VAT period'], vat_bd_months: ['أشهر الديون المعدومة في الضريبة', 'VAT bad-debt months'], vision: ['الرؤية', 'Vision'], vision_en: ['الرؤية بالإنجليزية', 'Vision in English'], work_reg: ['لائحة تنظيم العمل', 'Work regulation'],
  wel_title: ['عنوان رسالة أول يوم', 'First-day title'], wel_title_en: ['عنوان رسالة أول يوم بالإنجليزية', 'First-day title in English'], wel_note: ['رسالة أول يوم', 'First-day note'], wel_note_en: ['رسالة أول يوم بالإنجليزية', 'First-day note in English'], wel_place: ['مكان أول يوم', 'First-day place'],
  wel_time: ['وقت أول يوم', 'First-day time'], fx_amount: ['المبلغ بالعملة الأجنبية', 'Foreign currency amount'], void_of: ['إلغاء للسند', 'Void of'], adv_net: ['الدفعة المقدمة قبل الضريبة', 'Advance before VAT'], adv_vat: ['ضريبة الدفعة المقدمة', 'Advance VAT'],
  is_opening: ['رصيد افتتاحي', 'Opening balance'], pos_discount: ['خصم نقطة البيع', 'POS discount'], pos_shift_id: ['وردية نقطة البيع', 'POS shift'], appr: ['حالة الاعتماد', 'Approval'], appr_at: ['وقت الاعتماد', 'Approved at'],
  appr_by: ['اعتمده', 'Approved by'], appr_note: ['ملاحظة الاعتماد', 'Approval note'], match_hold: ['موقوفة لعدم المطابقة', 'Held for mismatch'], match_note: ['ملاحظة المطابقة', 'Matching note'], rc_vat: ['ضريبة الاحتساب العكسي', 'Reverse-charge VAT'],
  supplier_ref: ['رقم فاتورة المورد', 'Supplier invoice no.'], vat_treat: ['المعاملة الضريبية', 'VAT treatment'], step_at: ['وقت وصول المرحلة', 'Step reached at'], att_from: ['الحضور من', 'Attendance from'], att_to: ['الحضور إلى', 'Attendance to'],
  fin_ok_at: ['وقت اعتماد المالية', 'Finance approved at'], fin_ok_by: ['اعتماد المالية', 'Finance approved by'], fin_ok_name: ['اسم معتمد المالية', 'Finance approver'], hr_ok_at: ['وقت اعتماد الموارد البشرية', 'HR approved at'], hr_ok_by: ['اعتماد الموارد البشرية', 'HR approved by'],
  hr_ok_name: ['اسم معتمد الموارد البشرية', 'HR approver'], pay_date: ['تاريخ الصرف', 'Pay date'], net: ['الصافي', 'Net'], why: ['السبب', 'Reason'], facts: ['الوقائع', 'Facts'],
  in_offline: ['حضور دون إنترنت', 'Offline check-in'], in_site: ['موقع الحضور', 'Check-in site'], out_offline: ['انصراف دون إنترنت', 'Offline check-out'], out_site: ['موقع الانصراف', 'Check-out site'], in_acc: ['دقة موقع الحضور', 'Check-in accuracy'],
  in_lat: ['خط عرض الحضور', 'Check-in latitude'], in_lng: ['خط طول الحضور', 'Check-in longitude'], out_acc: ['دقة موقع الانصراف', 'Check-out accuracy'], out_lat: ['خط عرض الانصراف', 'Check-out latitude'], out_lng: ['خط طول الانصراف', 'Check-out longitude'],
  in_recv_at: ['وصول بصمة الحضور', 'Check-in received at'], out_recv_at: ['وصول بصمة الانصراف', 'Check-out received at'], ot_comp_min: ['دقائق الإضافي المعوض بإجازة', 'Overtime taken as leave (minutes)'], sched_start: ['بداية الدوام المجدول', 'Scheduled start'], sched_end: ['نهاية الدوام المجدول', 'Scheduled end'],
  core_start: ['بداية الساعات الأساسية', 'Core hours start'], core_end: ['نهاية الساعات الأساسية', 'Core hours end'], flex: ['دوام مرن', 'Flexible hours'], req_min: ['الدقائق المطلوبة', 'Required minutes'], ack_at: ['وقت الاطلاع', 'Acknowledged at'],
  cal_at: ['وقت المعايرة', 'Calibrated at'], cal_reason: ['سبب المعايرة', 'Calibration reason'], calibrated: ['الدرجة بعد المعايرة', 'Calibrated rating'], comp_score: ['درجة الجدارات', 'Competency score'], cycle_id: ['دورة التقييم', 'Review cycle'],
  employee_comment: ['تعليق الموظف', 'Employee comment'], goals: ['الأهداف', 'Goals'], goals_score: ['درجة الأهداف', 'Goals score'], hr_comment: ['تعليق الموارد البشرية', 'HR comment'], improvements: ['نقاط التحسين', 'Improvements'],
  manager_comment: ['تعليق المدير', 'Manager comment'], mid_at: ['وقت مراجعة منتصف المدة', 'Mid-year review at'], mid_note: ['ملاحظة منتصف المدة', 'Mid-year note'], mid_emp_at: ['وقت رد الموظف في منتصف المدة', 'Employee mid-year reply at'], mid_emp_note: ['رد الموظف في منتصف المدة', 'Employee mid-year reply'],
  overall: ['التقييم العام', 'Overall rating'], reviewer_id: ['المقيّم', 'Reviewer'], self_at: ['وقت التقييم الذاتي', 'Self review at'], self_comment: ['تعليق التقييم الذاتي', 'Self review comment'], self_goals: ['أهداف التقييم الذاتي', 'Self review goals'],
  self_overall: ['التقييم الذاتي العام', 'Self overall rating'], strengths: ['نقاط القوة', 'Strengths'], issued: ['المسلّم', 'Issued'], returned: ['المرتجع', 'Returned'], features: ['المزايا', 'Features'],
  needs_approval: ['يحتاج اعتمادا', 'Needs approval'], cv_at: ['وقت قراءة السيرة', 'CV read at'], cv_match: ['نتيجة مطابقة السيرة', 'CV match result'], cv_score: ['درجة مطابقة السيرة', 'CV match score'], cv_text: ['نص السيرة', 'CV text'],
  accepted_at: ['وقت القبول', 'Accepted at'], consent_at: ['وقت الموافقة', 'Consent at'], answer: ['الإجابة', 'Answer'], purpose: ['الغرض', 'Purpose'], notified_at: ['وقت الإشعار', 'Notified at'],
  relation: ['الصلة', 'Relation'], assigned_at: ['وقت الإسناد', 'Assigned at'], filed_on: ['تاريخ التقديم', 'Filed on'], inspector: ['المفتش', 'Inspector'] };
for (const k in EXP_C2) if (!EXP_C[k]) EXP_C[k] = EXP_C2[k];
const fieldKnown = k => !!(EXP_C[k] || EXP_C[String(k).replace(/_name$/, '')] || EXP_C[String(k).replace(/_(id|user|emp)$/, '')]);
const fieldTitle = k => { if (!k) return ''; const x = EXP_C[k] || EXP_C[k.replace(/_name$/, '')] || EXP_C[k.replace(/_(id|user|emp)$/, '')], w = String(k).replace(/_/g, ' '); if (x) return x[LANG === 'en' ? 1 : 0];
  return LANG === 'en' ? w : 'حقل آخر: ' + w; };
const expPick = p => xT(p[0], p[1]);
const expB64 = s => { const b = atob(s), u = new Uint8Array(b.length); for (let i = 0; i < b.length; i++) u[i] = b.charCodeAt(i); return u; };
const expSafe = s => String(s || '').replace(/[\\/:*?"<>|\u0000-\u001f]/g, ' ').replace(/\s+/g, ' ').trim().slice(0, 80);
/* 0390: the copy is read in short parts (a signed-in call is stopped at 8 s): begin() starts it on the server, then company_export_part is asked for the first
   part, the next, and so on (the server keeps the place). A part that failed is asked again; when it still fails, what was read stays in the page and the next press goes on from the same place (EXP_RUN,
   by key; nothing of it is kept on the device). tell({tables, of, rows}) = the progress. Returns the shape company_export had, between two times. */
const EXP_RUN = {};
const EXP_WAIT = [600, 2000, 5000];
async function exportFetch(key, begin, tell, rpc = (f, a) => db.rpc(f, a), sleep = ms => new Promise(r => setTimeout(r, ms))) {
  let run = EXP_RUN[key];
  if (run && Date.now() > run.until) run = EXP_RUN[key] = null;
  if (!run) { const st = await begin(); run = EXP_RUN[key] = { st, until: Date.now() + 9e6, at: 1, tables: {}, many: new Set(), withheld: {}, rows: 0, done: 0, end: st.started_at }; st.tables.forEach(t => { run.tables[t] = []; }); }
  const show = () => tell && tell({ tables: run.done, of: run.st.tables.length, rows: run.rows }); show();
  while (run.at) {
    let r;
    for (let i = 0; ; i++) {
      try { r = await rpc('company_export_part', { p_start: run.st.start, p_n: run.at }); break; }
      catch (e) { if (e.code === '42501' || (e.status >= 400 && e.status < 500 && ![408, 429].includes(e.status))) { delete EXP_RUN[key]; throw e; }   // a refusal, not a fault (expired, no longer his right): from the start
        if (i >= EXP_WAIT.length) throw e; await sleep(EXP_WAIT[i]); } }
    for (const [t, rows] of r.parts) { const to = run.tables[t] || (run.tables[t] = []); if (to.length) run.many.add(t); for (const x of rows) to.push(x); run.rows += rows.length; }
    if (r.withheld) run.withheld = r.withheld;   // with the last part only
    run.at = r.next || 0; run.done = r.done; run.end = r.at; show();
  }
  delete EXP_RUN[key];
  // a table read in several looks came by its key: back to the order it was written in
  const when = r => String(r.created_at || r.at || r.day || r.date || '');
  for (const t of run.many) { let a = run.tables[t]; if (a.length && a[0].id != null) a = run.tables[t] = [...new Map(a.map(x => [x.id, x])).values()];   // changed while it was read: its last form, once
    if (a.length && when(a[0])) a.sort((x, y) => { const p = when(x), q = when(y); return p < q ? -1 : p > q ? 1 : 0; }); }
  const { start, expires_at, started_at, tables, ...head } = run.st;
  return { ...head, exported_at: started_at, finished_at: run.end, tables: run.tables, withheld: run.withheld };
}
// what the screen says meanwhile: el = an empty box under the button
function expSay(el) {
  const n = x => Number(x || 0).toLocaleString('en'), put = (bar, t, live) => { if (!el || !el.isConnected) return; el.hidden = false;
    if (!$('.xpt', el)) el.innerHTML = `<progress max="100" aria-label="${esc(xT('تقدم التصدير', 'Export progress'))}"></progress><div class="small muted xpt" role="status"></div>`;
    const p = $('progress', el); if (bar == null) p.removeAttribute('value'); else p.value = bar; p.hidden = live === 0; const w = $('.xpt', el); if (w.textContent !== t) w.textContent = t; };
  return {
    rows: p => put(Math.round(p.tables / p.of * 100), xT(`نقرأ بياناتك: ${n(p.tables)} من ${n(p.of)} جدولا · ${n(p.rows)} سجل. أبقِ الصفحة مفتوحة.`, `Reading your data: ${n(p.tables)} of ${n(p.of)} tables · ${n(p.rows)} records. Keep this page open.`)),
    pack: () => put(null, xT('نجهّز الملف مع المرفقات…', 'Preparing the file with the attachments…')),
    end: () => { if (el) { el.hidden = true; el.innerHTML = ''; } },
    stop: key => { const r = EXP_RUN[key]; if (r) put(Math.round(r.done / r.st.tables.length * 100), xT('توقف التصدير. ما قُرئ محفوظ في هذه الصفحة: اضغط الزر مرة أخرى ليكمل من حيث توقف.', 'The export stopped. What was read is kept in this page: press the button again to go on from there.')); else if (el) { el.hidden = true; el.innerHTML = ''; } } };
}
// the JSON file, a table at a time: one string of everything passes the browser's limit in a large company
function exportJson(d) {
  const { tables, ...rest } = d, head = { ...rest, left_out: EXP_LEFT }, out = [JSON.stringify(head, null, 1).replace(/\n}$/, ''), ',\n "tables": {']; let n = 0;
  for (const [t, rows] of Object.entries(tables)) { out.push((n++ ? ',' : '') + '\n  ' + JSON.stringify(t) + ': ['); for (let i = 0; i < rows.length; i += 500) out.push((i ? ',\n' : '\n') + rows.slice(i, i + 500).map(r => '   ' + JSON.stringify(r)).join(',\n')); out.push(rows.length ? '\n  ]' : ']'); }
  out.push('\n }\n}'); return new Blob(out, { type: 'application/json' });
}
// what every copy leaves out, said in the file itself, in all the languages of the system (0390)
const EXP_LEFT = {
  ar: 'لم يُدرج في الملف حفاظا على الخصوصية: المحادثات والرسائل الخاصة وملفاتها، والخطابات والتوجيهات والقضايا السرية ونصوصها في سجل التغييرات، وهوية من قدّم بلاغا دون اسمه، وكلمات المرور والمفاتيح السرية.',
  en: 'Left out of this file to protect privacy: private chats and messages with their files, confidential letters, directives and cases with their words in the change log, who sent an anonymous complaint, and passwords and secret keys.',
  ur: 'رازداری کے تحفظ کے لیے اس فائل میں شامل نہیں: نجی چیٹس اور پیغامات اور ان کی فائلیں، خفیہ خطوط، ہدایات اور مقدمات اور تبدیلیوں کے ریکارڈ میں ان کا متن، گمنام شکایت کرنے والے کی شناخت، اور پاس ورڈ اور خفیہ کلیدیں۔',
  hi: 'गोपनीयता की रक्षा के लिए इस फ़ाइल में शामिल नहीं: निजी चैट और संदेश व उनकी फ़ाइलें, गोपनीय पत्र, निर्देश और मामले तथा बदलाव लॉग में उनका पाठ, बिना नाम शिकायत करने वाले की पहचान, और पासवर्ड व गुप्त कुंजियाँ।',
  tl: 'Hindi isinama sa file na ito para protektahan ang privacy: mga pribadong chat at mensahe at ang mga file nito, mga kumpidensyal na liham, direktiba at kaso at ang laman ng mga ito sa talaan ng pagbabago, kung sino ang nagsumite ng reklamong walang pangalan, at mga password at lihim na susi.',
  bn: 'গোপনীয়তা রক্ষায় এই ফাইলে রাখা হয়নি: ব্যক্তিগত চ্যাট ও বার্তা এবং সেগুলির ফাইল, গোপনীয় চিঠি, নির্দেশ ও মামলা এবং পরিবর্তনের লগে সেগুলির লেখা, নাম ছাড়া অভিযোগকারীর পরিচয়, এবং পাসওয়ার্ড ও গোপন কী।',
  zh: '为保护隐私，本文件未包含：私聊和私人消息及其文件，机密信函、指令和案件及其在更改日志中的文字，匿名投诉人的身份，以及密码和密钥。' };
const expLeftN = d => Object.values(d.withheld || {}).reduce((a, n) => a + (+n || 0), 0);
const EXP_SHEET = 250000;   // rows in one sheet: a longer table goes on in the next (Excel takes 1,048,576)
// d = the result of exportFetch (or of company_export / platform_company_export); returns a ZIP Blob. getFile(table, row) → bytes of a file that lives in
// Storage (0198); without it (the platform's export) such files are listed as not included
async function exportZip(d, companyName, getFile) {
  const tables = d.tables || {}, files = [], done = new Set(), ar = LANG !== 'en';
  const cell = v => v == null ? '' : typeof v === 'number' ? v : typeof v === 'boolean' ? (v ? (ar ? 'نعم' : 'Yes') : (ar ? 'لا' : 'No')) : (typeof v === 'object' ? JSON.stringify(v) : String(v)).slice(0, 32000);
  // the company's own fields (0100/0303) become columns of their own, named as the company named them
  const CF_OF = { employees: 'employee', parties: 'party', items: 'item', projects: 'project', fixed_assets: 'asset' };
  const cfDefsX = t => (tables.custom_fields || []).filter(c => c.entity === CF_OF[t]).sort((a, b) => (a.sort || 0) - (b.sort || 0));
  const sheet = t => { const rows = tables[t]; done.add(t); if (!rows || !rows.length) return null;
    const defs = CF_OF[t] ? cfDefsX(t) : [];
    const all = [...new Set(rows.flatMap(r => Object.keys(r)))].filter(c => c !== 'company_id' && c !== 'data' && c !== 'path' && !(t === 'companies' && c === 'logo') && !(defs.length && c === 'custom'));
    const ids = all.filter(c => c === 'id' || /_id$/.test(c)), cols = [...all.filter(c => !ids.includes(c)), ...ids];
    return { name: expPick(EXP_T[t] || [t, t]), rows: [[...cols.map(c => EXP_C[c] ? expPick(EXP_C[c]) : c), ...defs.map(c => (!ar && c.label_en) || c.label)],
      ...rows.map(r => [...cols.map(c => cell(r[c])), ...defs.map(c => cell(r.custom && r.custom[c.id] != null ? r.custom[c.id] : null))])] }; };
  const cut = sh => sh.flatMap(s => { if (s.rows.length <= EXP_SHEET + 1) return [s]; const o = []; for (let i = 1; i < s.rows.length; i += EXP_SHEET) o.push({ name: s.name, rows: [s.rows[0], ...s.rows.slice(i, i + EXP_SHEET)] }); return o; });
  const index = [];
  EXP_SECTIONS.forEach(([sn, list], i) => { const sh = list.map(sheet).filter(Boolean); if (!sh.length) return;
    const fname = String(i + 1).padStart(2, '0') + ' ' + expPick(sn) + '.xlsx'; index.push([fname, sh.map(s => s.name + ' (' + (s.rows.length - 1) + ')').join('، ')]);
    files.push([fname, sh]); });
  const fileT = Object.keys(tables).filter(t => (tables[t] || []).some(r => r && 'file_name' in r));
  const rest = Object.keys(tables).filter(t => !done.has(t) && !fileT.includes(t)).sort().map(sheet).filter(Boolean);
  if (rest.length) { const fname = '99 ' + (ar ? 'أخرى' : 'Other') + '.xlsx'; index.push([fname, rest.map(s => s.name).join('، ')]); files.push([fname, rest]); }
  // attachments: a list sheet + the files themselves
  const att = [], attRows = [[ar ? 'المجلد' : 'Folder', ar ? 'اسم الملف' : 'File name', ar ? 'المسار في الملف المضغوط' : 'Path in the ZIP', 'id']], used = new Set();
  for (const t of fileT) { const folder = expSafe(expPick(EXP_T[t] || [t, t]));
    for (const r of tables[t]) { let fn = expSafe(r.file_name) || String(r.id).slice(0, 8), path = (ar ? 'المرفقات/' : 'Attachments/') + folder + '/' + fn;
      if (used.has(path)) path = path.replace(/(\.[^./]*)?$/, m => '-' + String(r.id).slice(0, 6) + m); used.add(path);
      let u = null;
      try { u = r.data ? expB64(r.data) : (r.path && getFile ? await getFile(t, r) : null); } catch (e) { /* a damaged or unreachable file is listed but skipped */ }
      attRows.push([folder, r.file_name || '', u ? path : (ar ? 'غير مضمّن' : 'not included'), r.id]);
      if (u) att.push([path, u]); } }
  if (attRows.length > 1) { const fname = '98 ' + (ar ? 'قائمة المرفقات' : 'Attachments list') + '.xlsx'; index.push([fname, String(attRows.length - 1)]); files.push([fname, [{ name: ar ? 'المرفقات' : 'Attachments', rows: attRows }]]); }
  const entries = [];
  for (const [fname, sheets] of files) entries.push([fname, new Uint8Array(await xlsxBook(cut(sheets)).arrayBuffer())]);
  const readme = [(ar ? 'نسخة كاملة من بيانات المنشأة: ' : 'Full copy of the company data: ') + companyName, (ar ? 'تاريخ التصدير: ' : 'Exported at: ') + saT(d.exported_at), ...(d.finished_at ? [ar ? 'أُخذت البيانات بين ' + saT(d.exported_at) + ' و' + saT(d.finished_at) + '. ما كُتب أو عُدّل بينهما قد يظهر في جدول دون آخر.' : 'The data was taken between ' + saT(d.exported_at) + ' and ' + saT(d.finished_at) + '. What was written or changed in between may show in one table and not in another.'] : []), EXP_LEFT[(typeof XL !== 'undefined' && XL) || LANG] + (expLeftN(d) ? (ar ? ' عدد السجلات التي لم تُدرج: ' : ' Records left out: ') + expLeftN(d) + '.' : ''), '',
    ...index.map(([f, s]) => f + '\n   ' + s), '', ar ? 'كل ملف Excel قسم، وكل ورقة فيه جدول. الأعمدة id وما ينتهي بـ _id تربط الجداول ببعضها. المرفقات الأصلية في مجلد «المرفقات».' : 'Each Excel file is a section and each sheet a table. The id and *_id columns link the tables. The original attachments are in the «Attachments» folder.'].join('\n');
  return zipStore([[ar ? 'اقرأني.txt' : 'README.txt', '﻿' + readme], ...entries, ...att], 'application/zip');
}

// every table inside a box as one Excel sheet each (numbers stay numbers)
function tablesXlsx(root, name, title) { const num = t0 => { const t = xClean(t0), v = t.replace(/[,\s\u2066\u2069\u20C1\u00A0]/g, '').replace(/\u2212/g, '-').replace(/^\+/, t.includes('\u20C1') ? '' : '+'); return /^-?\d+(\.\d+)?$/.test(v) ? (t.includes('\u20C1') ? { sar: +v } : +v) : t; };
  const rowsOf = tb => typeof tableRows === 'function' ? tableRows(tb) : Array.from(tb.rows).map(r => Array.from(r.cells).map(c => c.innerText.trim()));   // docgen.js: every row of a long table
  const lab = typeof printLabel === 'function' ? printLabel() : '';
  const tabs = Array.from(root.querySelectorAll('table')), many = title && tabs.length > 1 && typeof dgHead === 'function';   // G28: a report of many tables: each sheet carries its table's title, and the headline figures come first
  const sheets = tabs.map((tb, i) => ({ name: (many && dgHead(tb, root)) || (name || 'Waad') + (i ? ' ' + (i + 1) : ''), rows: [...(many ? [[[dgHead(tb, root), title].filter(Boolean).join(' · ')]] : []), ...(lab ? [[lab]] : []), ...rowsOf(tb).map(r => r.map(v => num(String(v))))] }));
  const ks = many ? dgKpis(root) : []; if (ks.length) sheets.unshift({ name: tr(DG_KPI), rows: [[title || name], ...ks.map(k => [k.l, num(k.v), k.d])] });
  if (!sheets.length) return toast(tr('لا توجد بيانات للتصدير')); anSave(xlsxBook(sheets), (name || 'waad') + '.xlsx'); }
