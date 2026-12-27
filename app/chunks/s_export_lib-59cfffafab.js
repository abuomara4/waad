void 's';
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
const expB64 = s => { const b = atob(s), u = new Uint8Array(b.length); for (let i = 0; i < b.length; i++) u[i] = b.charCodeAt(i); return u; };
const expSafe = s => String(s || '').replace(/[\\/:*?"<>|\u0000-\u001f]/g, ' ').replace(/\s+/g, ' ').trim().slice(0, 80);
const EXP_WAIT = [600, 2000, 5000];
async function exportFetch(key, begin, tell, rpc = (f, a) => db.rpc(f, a), sleep = ms => new Promise(r => setTimeout(r, ms))) {
let run = EXP_RUN[key];
if (run && Date.now() > run.until) run = EXP_RUN[key] = null;
if (!run) { const st = await begin(); run = EXP_RUN[key] = { st, until: Date.now() + 9e6, at: 1, after: null, tables: {}, many: new Set(), withheld: {}, rows: 0, done: 0, end: st.started_at }; st.tables.forEach(t => { run.tables[t] = []; }); }
const show = () => tell && tell({ tables: run.done, of: run.st.tables.length, rows: run.rows }); show();
while (run.at) {
let r;
for (let i = 0; ; i++) {
try { r = await rpc('company_export_part', { p_start: run.st.start, p_at: run.at, p_after: run.after }); break; }
catch (e) { if (e.code === '42501' || (e.status >= 400 && e.status < 500 && ![408, 429].includes(e.status))) { delete EXP_RUN[key]; throw e; }   
if (i >= EXP_WAIT.length) throw e; await sleep(EXP_WAIT[i]); } }
for (const [t, rows] of r.parts) { const to = run.tables[t] || (run.tables[t] = []); if (to.length) run.many.add(t); for (const x of rows) to.push(x); run.rows += rows.length; }
for (const [t, n] of Object.entries(r.withheld || {})) run.withheld[t] = (run.withheld[t] || 0) + n;
if (run.after || (r.next && r.next.after)) [run.after && run.st.tables[run.at - 1], r.next && r.next.after && run.st.tables[r.next.at - 1]].forEach(t => t && run.many.add(t));
run.at = r.next ? r.next.at : 0; run.after = r.next ? r.next.after : null; run.done = r.done; run.end = r.at; show();
}
delete EXP_RUN[key];

const when = r => String(r.created_at || r.at || r.day || r.date || '');
for (const t of run.many) { let a = run.tables[t]; if (a.length && a[0].id != null) a = run.tables[t] = [...new Map(a.map(x => [x.id, x])).values()];   
if (a.length && when(a[0])) a.sort((x, y) => { const p = when(x), q = when(y); return p < q ? -1 : p > q ? 1 : 0; }); }
const { start, expires_at, started_at, tables, ...head } = run.st;
return { ...head, exported_at: started_at, finished_at: run.end, tables: run.tables, withheld: run.withheld };
}
const expLeftN = d => Object.values(d.withheld || {}).reduce((a, n) => a + (+n || 0), 0);
const EXP_SHEET = 250000;   
async function exportZip(d, companyName, getFile) {
const tables = d.tables || {}, files = [], done = new Set(), ar = LANG !== 'en';
const cell = v => v == null ? '' : typeof v === 'number' ? v : typeof v === 'boolean' ? (v ? (ar ? 'نعم' : 'Yes') : (ar ? 'لا' : 'No')) : (typeof v === 'object' ? JSON.stringify(v) : String(v)).slice(0, 32000);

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

const att = [], attRows = [[ar ? 'المجلد' : 'Folder', ar ? 'اسم الملف' : 'File name', ar ? 'المسار في الملف المضغوط' : 'Path in the ZIP', 'id']], used = new Set();
for (const t of fileT) { const folder = expSafe(expPick(EXP_T[t] || [t, t]));
for (const r of tables[t]) { let fn = expSafe(r.file_name) || String(r.id).slice(0, 8), path = (ar ? 'المرفقات/' : 'Attachments/') + folder + '/' + fn;
if (used.has(path)) path = path.replace(/(\.[^./]*)?$/, m => '-' + String(r.id).slice(0, 6) + m); used.add(path);
let u = null;
try { u = r.data ? expB64(r.data) : (r.path && getFile ? await getFile(t, r) : null); } catch (e) {   }
attRows.push([folder, r.file_name || '', u ? path : (ar ? 'غير مضمّن' : 'not included'), r.id]);
if (u) att.push([path, u]); } }
if (attRows.length > 1) { const fname = '98 ' + (ar ? 'قائمة المرفقات' : 'Attachments list') + '.xlsx'; index.push([fname, String(attRows.length - 1)]); files.push([fname, [{ name: ar ? 'المرفقات' : 'Attachments', rows: attRows }]]); }
const entries = [];
for (const [fname, sheets] of files) entries.push([fname, new Uint8Array(await xlsxBook(cut(sheets)).arrayBuffer())]);
const readme = [(ar ? 'نسخة كاملة من بيانات المنشأة: ' : 'Full copy of the company data: ') + companyName, (ar ? 'تاريخ التصدير: ' : 'Exported at: ') + saT(d.exported_at), ...(d.finished_at ? [ar ? 'أُخذت البيانات بين ' + saT(d.exported_at) + ' و' + saT(d.finished_at) + '. ما كُتب أو عُدّل بينهما قد يظهر في جدول دون آخر.' : 'The data was taken between ' + saT(d.exported_at) + ' and ' + saT(d.finished_at) + '. What was written or changed in between may show in one table and not in another.'] : []), EXP_LEFT[(typeof XL !== 'undefined' && XL) || LANG] + (expLeftN(d) ? (ar ? ' عدد السجلات التي لم تُدرج: ' : ' Records left out: ') + expLeftN(d) + '.' : ''), '',
...index.map(([f, s]) => f + '\n   ' + s), '', ar ? 'كل ملف Excel قسم، وكل ورقة فيه جدول. الأعمدة id وما ينتهي بـ _id تربط الجداول ببعضها. المرفقات الأصلية في مجلد «المرفقات».' : 'Each Excel file is a section and each sheet a table. The id and *_id columns link the tables. The original attachments are in the «Attachments» folder.'].join('\n');
return zipStore([[ar ? 'اقرأني.txt' : 'README.txt', '﻿' + readme], ...entries, ...att], 'application/zip');
}
