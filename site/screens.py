"""Regenerates the website's screenshots (site/img/*.webp) from the real system with sample data only.
Run:  bash devserver/start.sh app   (fresh DB)  then  python3 site/screens.py
Needs playwright + pillow. Signs up a throwaway owner on the local mock, loads the demo seed, adds a few
invoices, purchase bills and a payroll run, then captures one screen per module in Arabic and English."""
import os, tempfile
import re, sys, json
from playwright.sync_api import sync_playwright
OUT = tempfile.mkdtemp(); SITE = os.path.dirname(os.path.abspath(__file__)); BASE = 'http://127.0.0.1:54321'; PW = 'Passw0rd!x'
INIT = "window.WAAD_CONFIG={url:'%s',key:'test-publishable-key'}" % BASE
# DEMO_OUT=site/demo/demo-data.json: instead of screenshots, open every screen of the sample company and record the server's
# answers for the public demo (app/src/demo.js). Only this fictitious company is recorded.
DEMO_OUT = os.environ.get('DEMO_OUT')
if DEMO_OUT: INIT += r""";window.__rec = []; (() => { const of = window.fetch; window.fetch = async (u, o = {}) => { const r = await of(u, o);
  try { const url = String(u); if (r.ok && url.indexOf('/rest/v1/') > 0) { const t = await r.clone().text(); window.__rec.push([o.method || 'GET', url.slice(url.indexOf('/rest/v1/')), o.body || '', t]); } } catch (e) {}
  return r; }; })();"""
with sync_playwright() as p:
    b = p.chromium.launch()
    ctx = b.new_context(viewport={'width': 1280, 'height': 800}, locale='ar-SA', device_scale_factor=2)
    ctx.add_init_script(INIT); ctx.route(re.compile(r'https://fonts\.(googleapis|gstatic)\.com/.*'), lambda r: r.abort())
    o = ctx.new_page(); errs = []; o.on('pageerror', lambda e: errs.append(str(e)))
    o.goto(BASE + '/waad-app.html?start=signup')
    o.fill('input[name=email]', 'owner@demo.test'); o.fill('input[name=password]', PW); o.fill('input[name=password2]', PW); o.check('input[name=agree]'); o.click('#ab')
    o.wait_for_selector('#cf'); o.fill('#cf input[name=name]', 'مؤسسة الريادة للتجارة'); o.fill('#cf input[name=owner_phone]', '0500000000'); o.fill('#cf input[name=city]', 'الرياض'); o.select_option('#cf select[name=size_band]', '11-50'); o.select_option('#cf select[name=industry]', 'trade'); o.check('#cf input[name=xfer]');  o.fill('#cf input[name=vat]', '300000000000003'); o.click('#cb')
    o.wait_for_selector('#ccok'); o.check('#ccok'); o.click('#mok'); o.wait_for_selector('#dlg', state='hidden')
    res = o.evaluate("""async () => {
      const c = S.cid, out = {};
      await db.rpc('demo_seed', { p_company: c });
      const items = await db.get('items', { company_id: 'eq.' + c, type: 'eq.stock' });
      const today = new Date().toISOString().slice(0, 10);
      for (const it of items) await db.rpc('stock_adjust', { p_company: c, p_item: it.id, p_date: today, p_qty: 40, p_unit_cost: Math.round(it.sale_price * 0.6), p_reason: 'رصيد افتتاحي' });
      const cust = await db.get('parties', { company_id: 'eq.' + c, kind: 'eq.customer' });
      const all = await db.get('items', { company_id: 'eq.' + c });
      const by = Object.fromEntries(all.map(i => [i.code, i]));
      const inv = [[0, [['PRD-01', 6], ['SRV-01', 2]]], [1, [['SRV-02', 3], ['PRD-02', 10]]], [0, [['PRD-01', 4]]]];
      out.invoices = [];
      for (const [ci, lines] of inv) { try { out.invoices.push(await db.rpc('post_sales_invoice', { p_company: c, p_doc: { party: cust[ci % cust.length].id, lines: lines.map(([code, qty]) => ({ item: by[code].id, qty, price: by[code].sale_price })) } })); } catch (e) { out.invoices.push('ERR ' + e.message); } }
      const sup = await db.get('parties', { company_id: 'eq.' + c, kind: 'eq.supplier' });
      out.bills = [];
      for (const [ref, lines] of [['S-2041', [['PRD-01', 15, 1300], ['PRD-02', 20, 390]]], ['S-2057', [['PRD-02', 12, 385]]]]) { try { out.bills.push(await db.rpc('post_purchase_bill', { p_company: c, p_doc: { party: sup[0].id, ref, lines: lines.map(([code, qty, price]) => ({ item: by[code].id, qty, price })) } })); } catch (e) { out.bills.push('ERR ' + e.message); } }
      // last month's payroll prepared, signed by HR and finance, approved and paid (payslips and the wage protection file ready); this month's left as a draft
      const d = new Date(), pm = d.getMonth() === 0 ? 12 : d.getMonth(), py = d.getMonth() === 0 ? d.getFullYear() - 1 : d.getFullYear();
      try { const pr = await db.rpc('payroll_prepare', { p_company: c, p_year: py, p_month: pm }); await db.rpc('payroll_sign', { p_run: pr }); await db.rpc('payroll_sign', { p_run: pr });
        await db.rpc('payroll_approve', { p_run: pr }); await db.rpc('payroll_mark_paid', { p_run: pr, p_account: '1120' }); out.paid = pr; } catch (e) { out.paid = 'ERR ' + e.message; }
      try { out.run = await db.rpc('payroll_prepare', { p_company: c, p_year: d.getFullYear(), p_month: d.getMonth() + 1 }); } catch (e) { out.run = 'ERR ' + e.message; }
      out.projects = (await db.get('projects', { company_id: 'eq.' + c })).map(p => p.id);
      return out; }""")
    print(json.dumps(res, ensure_ascii=False)[:600])
    # e-invoicing: link the sample company to Fatoora on the local mock only, post one invoice and mark it cleared (no ZATCA call)
    import urllib.request
    def mx(q): urllib.request.urlopen(urllib.request.Request(BASE + '/mock/exec', data=json.dumps({'q': q}).encode(), headers={'Content-Type': 'application/json'}))
    cid = o.evaluate('S.cid')
    mx(f"insert into zatca_settings(company_id, enabled, env, onboarded_at) values ('{cid}', true, 'simulation', now()) on conflict (company_id) do update set enabled = true")
    mx(f"update parties set vat_no = '310000000000003' where id = (select id from parties where company_id = '{cid}' and kind = 'customer' order by name limit 1)")
    zinv = o.evaluate("""async () => { const c = S.cid, cust = await db.get('parties', { company_id: 'eq.' + c, kind: 'eq.customer' }), all = await db.get('items', { company_id: 'eq.' + c });
      const by = Object.fromEntries(all.map(i => [i.code, i]));
      return db.rpc('post_sales_invoice_sn', { p_company: c, p_doc: { party: cust.find(p => p.vat_no).id, lines: [['PRD-01', 3], ['SRV-01', 2]].map(([k, q]) => ({ item: by[k].id, qty: q, price: by[k].sale_price })) } }); }""")
    mx(f"update zatca_docs set status = 'cleared', sent_at = now() where doc_id = '{zinv}'")
    # a company announcement and a survey, so the home page and the compliance page look like a company in use
    o.evaluate("""async () => { const c = S.cid;
      await db.ins('company_announcements', { company_id: c, title: 'دوام رمضان', body: 'يبدأ الدوام الساعة العاشرة صباحا ولمدة ست ساعات طوال شهر رمضان.', pinned: true });
      await db.ins('surveys', { company_id: c, title: 'رضا الموظفين', kind: 'enps', questions: [{ t: 'ما مدى احتمال أن توصي بمنشأتنا كمكان عمل لصديق؟', type: 'enps' }, { t: 'ما أهم سبب لتقييمك؟', type: 'text' }] }); }""")
    # the sample project looks like one in progress: a contract, a cost budget and weighted milestones
    o.evaluate("""async id => { const c = S.cid, d = n => new Date(Date.now() + n * 864e5).toISOString().slice(0, 10);
      await db.upd('projects', { id: 'eq.' + id }, { billing: 'fixed', contract_value: 180000, cost_budget: 90000, start_date: d(-45), due_date: d(75) });
      for (const [name, weight, a, b, progress, sort] of [['التحليل والتصميم', 30, -45, -15, 100, 0], ['التطوير', 50, -15, 45, 40, 1], ['الاختبار والتسليم', 20, 45, 75, 0, 2]])
        await db.ins('project_milestones', { company_id: c, project_id: id, name, weight, start_date: d(a), end_date: d(b), progress, sort }); }""", res['projects'][0])
    # contracts with customers and suppliers: one ending soon (the bell and the badge), one renewing itself, one supply contract
    o.evaluate("""async () => { const c = S.cid, d = n => new Date(Date.now() + n * 864e5).toISOString().slice(0, 10);
      const cust = await db.get('parties', { company_id: 'eq.' + c, kind: 'eq.customer' }), sup = await db.get('parties', { company_id: 'eq.' + c, kind: 'eq.supplier' });
      for (const [dir, p, kind, title, a, b, value, billing, auto, notice] of [['sale', cust[0], 'maintenance', 'عقد صيانة الأجهزة السنوي', -340, 25, 48000, 'monthly', false, 30],
          ['sale', cust[1 % cust.length], 'subscription', 'اشتراك خدمات الدعم الفني', -120, 245, 18000, 'quarterly', true, 30], ['purchase', sup[0], 'supply', 'توريد مواد التغليف', -60, 305, 96000, 'monthly', false, 45],
          ['purchase', sup[1 % sup.length], 'lease', 'إيجار المستودع الرئيسي', -200, 165, 120000, 'semiannual', true, 60]])
        await db.ins('agreements', { company_id: c, direction: dir, party_id: p.id, kind, title, start_date: d(a), end_date: d(b), value, billing, auto_renew: auto, notice_days: notice }); }""")
    shots = [('compliance', '#/compliance'), ('hr', '#/hrdash'), ('finance', '#/reports'), ('marketing', '#/marketing'), ('purch', '#/purchases'), ('stock', '#/items'), ('project', '#/projects/' + (res['projects'] or [''])[0]), ('invoice', '#/sales/' + zinv)]
    shots.append(('agreements', '#/agreements'))
    # the free-gaps batch (0187–0191) in use: kiosk, bins and a pick list, a framework agreement, rental, field service, work centres,
    # a request form, a board, team chat, a visitor chat and a store order (all on the fictitious company)
    o.evaluate("""async () => { const c = S.cid, d = n => new Date(Date.now() + n * 864e5).toISOString().slice(0, 10), T = async f => { try { return await f(); } catch (e) { return 'ERR ' + e.message; } };
      const items = await db.get('items', { company_id: 'eq.' + c, type: 'eq.stock', order: 'code' }), cust = await db.get('parties', { company_id: 'eq.' + c, kind: 'eq.customer' });
      const sup = await db.get('parties', { company_id: 'eq.' + c, kind: 'eq.supplier' }), wh = (await db.get('warehouses', { company_id: 'eq.' + c, limit: 1 }))[0];
      const emps = await db.get('employees', { company_id: 'eq.' + c, order: 'emp_no' });
      await T(() => db.rpc('kiosk_save', { p_company: c, p_name: 'البوابة الرئيسية', p_site: null, p_id: null, p_active: true }));
      if (wh) { for (const code of ['A-01', 'A-02', 'B-01']) await T(() => db.ins('stock_bins', { company_id: c, warehouse_id: wh.id, code }));
        const bins = await db.get('stock_bins', { warehouse_id: 'eq.' + wh.id, order: 'code' });
        for (const [i, it] of items.slice(0, 3).entries()) await T(() => db.rpc('bin_move', { p_company: c, p_wh: wh.id, p_item: it.id, p_from: null, p_to: bins[i % bins.length].id, p_qty: 25 }));
        await T(() => db.rpc('pick_create', { p_company: c, p_order: null, p_wh: wh.id, p_lines: items.slice(0, 2).map(i => ({ item: i.id, qty: 3 })), p_assigned: emps[1] ? emps[1].id : null })); }
      if (sup[0] && items[0]) await T(async () => { const [pa] = await db.ins('purchase_agreements', { company_id: c, party_id: sup[0].id, title: 'توريد سنوي 2026', start_date: d(-30), end_date: d(330) });
        await db.ins('purchase_agreement_lines', { agreement_id: pa.id, company_id: c, item_id: items[0].id, price: Math.round(items[0].sale_price * 0.55), qty: 500 }); });
      await T(async () => { const [a] = await db.ins('rental_assets', { company_id: c, code: 'GEN-01', name: 'مولد كهربائي 50 ك.ف', daily_rate: 350, deposit: 2000 });
        await db.ins('rental_assets', { company_id: c, code: 'SCF-01', name: 'سقالات معدنية (طقم)', daily_rate: 120, deposit: 500 });
        await db.rpc('rental_out', { p_asset: a.id, p_party: cust[0].id, p_from: d(-4), p_to: d(6), p_rate: null, p_deposit: null }); });
      await T(() => db.rpc('field_job_save', { p_company: c, p_id: null, p: { title: 'صيانة دورية لأجهزة التكييف', party: cust[0].id, address: 'الرياض، حي العليا', at: new Date(Date.now() + 864e5).toISOString(),
        assigned: emps[2] ? emps[2].id : emps[0].id, checklist: [{ t: 'فحص الضاغط' }, { t: 'تنظيف الفلاتر' }, { t: 'قياس ضغط الغاز' }] } }));
      for (const [code, name, h, k] of [['ASM', 'خط التجميع', 8, 45], ['PKG', 'خط التغليف', 8, 30]]) await T(() => db.ins('work_centers', { company_id: c, code, name, hours_per_day: h, cost_per_hour: k }));
      await T(() => db.ins('request_forms', { company_id: c, name: 'طلب بطاقة دخول', description: 'لدخول المستودع أو موقع العميل', route: ['m', 'p'],
        fields: [{ key: 'f1', label: 'الموقع', type: 'select', options: ['المستودع', 'موقع العميل'], required: true }, { key: 'f2', label: 'من تاريخ', type: 'date', required: true }, { key: 'f3', label: 'السبب', type: 'textarea' }] }));
      await T(() => db.ins('dash_boards', { company_id: c, name: 'لوحة المدير', shared: true, widgets: [{ m: 'sales', p: 'month' }, { m: 'collections', p: 'month' }, { m: 'cash' }, { m: 'headcount' }, { m: 'top_customers', p: 'year' }, { m: 'sales_by_month', p: 'last365' }] }));
      await T(async () => { const [ch] = await db.ins('chat_channels', { company_id: c, kind: 'channel', name: 'عام', created_by: S.session.user.id });
        for (const body of ['صباح الخير يا فريق، اجتماع الأسبوع الساعة العاشرة.', 'تم تحديث قائمة الأسعار، راجعوها من المبيعات.']) await db.ins('chat_posts', { channel_id: ch.id, company_id: c, body }); });
      await T(async () => { const k = await db.rpc('chat_key_set', { p_company: c, p_on: true, p_greeting: 'أهلا بك، كيف نخدمك؟' });
        await db.rpc('chat_open', { p_key: k, p_name: 'زائر الموقع', p_contact: '0550000000', p_body: 'هل يتوفر التوصيل إلى جدة؟' });
        const [vc] = await db.get('visitor_chats', { company_id: 'eq.' + c, select: 'id' }); if (vc) await db.rpc('chat_reply', { p_chat: vc.id, p_body: 'نعم، خلال ثلاثة أيام عمل.' }); });
      await T(async () => { for (const it of items.slice(0, 3)) await db.upd('items', { id: 'eq.' + it.id }, { shop: true });
        const k = await db.rpc('shop_key_set', { p_company: c, p_on: true, p_note: 'التوصيل داخل الرياض خلال يومين.' });
        await db.rpc('shop_order', { p_key: k, p_name: 'نورة العتيبي', p_phone: '0551234567', p_email: null, p_city: 'الرياض', p_address: 'حي الياسمين', p_note: null, p_lines: [{ item: items[0].id, qty: 2 }] }); }); }""")
    # employee self-service: the owner is linked to a sample employee record and asks for leave and an expense, as any employee would
    e1 = o.evaluate("async () => (await db.get('employees', { company_id: 'eq.' + S.cid, order: 'emp_no', limit: 1 }))[0].id")
    mx(f"update members set employee_id = '{e1}' where company_id = '{cid}' and user_id = (select id from auth.users where email = 'owner@demo.test')")
    o.reload(); o.wait_for_selector('#nav')
    o.evaluate("""async () => { const c = S.cid, d = n => new Date(Date.now() + n * 864e5).toISOString().slice(0, 10);
      try { await db.rpc('submit_request', { p_company: c, p_kind: 'leave', p_sub: 'annual', p_from: d(20), p_to: d(24), p_payload: {} }); } catch (e) {}
      try { await db.rpc('submit_request', { p_company: c, p_kind: 'expense', p_amount: 230, p_payload: {}, p_note: 'ضيافة اجتماع العميل' }); } catch (e) {}
      try { await db.rpc('submit_request', { p_company: c, p_kind: 'letter', p_payload: {}, p_note: 'تعريف بالراتب للبنك' }); } catch (e) {} }""")
    shots.append(('self', '#/requests'))
    # the enterprise departments in use (2026-12-10): legal cases and a law-firm request, a board meeting with resolutions,
    # IT tickets; three partner law firms exist on the platform (all fictitious)
    for nm, lic, sp in [('مكتب العدالة للمحاماة والاستشارات', '41/1234', '{عمالي,تجاري,عقود}'), ('شركة الميزان للمحاماة', '41/5678', '{شركات,حوكمة,ملكية فكرية}'), ('مكتب الحكمة القانوني', '41/9012', '{عمالي,عقاري,تنفيذ}')]:
        mx(f"insert into law_firms(name, license_no, email, city, specialties, phone, about) values ('{nm}', '{lic}', 'firm{lic[-4:]}@example.com', 'الرياض', '{sp}', '0112345678', 'مكتب مرخص من الهيئة السعودية للمحامين.')")
    o.evaluate("""async () => { const c = S.cid, d = n => new Date(Date.now() + n * 864e5).toISOString().slice(0, 10), T = async f => { try { return await f(); } catch (e) { return 'ERR ' + e.message; } };
      const emps = await db.get('employees', { company_id: 'eq.' + c, order: 'emp_no' });
      for (const [title, kind, role, opp, court, cno, claim] of [['مطالبة مستحقات نهاية خدمة', 'labor', 'defendant', 'موظف سابق', 'المحكمة العمالية بالرياض', '4470123', 38000],
          ['تحصيل قيمة فواتير توريد', 'commercial', 'plaintiff', 'شركة النخبة للتجارة', 'المحكمة التجارية بالرياض', '4471456', 215000], ['نزاع عقد إيجار المستودع', 'real_estate', 'defendant', 'مالك العقار', 'محكمة التنفيذ', '4472789', 60000]])
        await T(async () => { const [k] = await db.ins('legal_cases', { company_id: c, title, kind, our_role: role, opponent: opp, court, case_no: cno, claim_amount: claim, filed_on: d(-40), status: 'open' });
          await db.ins('legal_hearings', { case_id: k.id, company_id: c, at: new Date(Date.now() + (5 + Math.floor(claim / 30000)) * 864e5).toISOString(), place: court, attendee: 'المستشار القانوني' }); });
      await T(() => db.ins('legal_poas', { company_id: c, agent: 'عبدالله الشهري', agent_id_no: '1012345678', no: '43219876', issued_on: d(-300), expires_on: d(20), status: 'active', scope: 'الترافع والمدافعة أمام المحاكم العمالية والتجارية' }));
      await T(() => db.rpc('legal_request_open', { p_company: c, p_kind: 'contract_review', p_subject: 'مراجعة عقد توريد جديد', p_body: 'نحتاج مراجعة بنود الغرامات والضمان قبل التوقيع', p_needed_by: d(7) }));
      const firms = await db.rpc('law_firms_list');
      if (firms[0]) await T(async () => { const r = await db.rpc('law_request_open', { p_company: c, p_firm: firms[0].id, p_subject: 'رأي في إنهاء عقد موظف', p_details: 'نحتاج رأيا قانونيا في إنهاء عقد موظف خلال فترة التجربة وما يستحقه.', p_contact_name: 'مدير الموارد البشرية', p_contact_phone: '0550000000', p_consent: true });
        await db.rpc('law_request_message', { p_request: r, p_body: 'أرفقنا العقد وسجل الحضور، وننتظر رأيكم.' }); });
      await T(async () => { const [b] = await db.ins('gov_bodies', { company_id: c, name: 'مجلس الإدارة', kind: 'board', term_from: d(-400), term_to: d(700) });
        for (const [nm, rl] of [['م. خالد الراشد', 'chair'], ['أ. سارة القحطاني', 'member'], ['د. فهد العمري', 'independent'], ['أ. ريم الدوسري', 'member']]) await T(() => db.ins('gov_members', { body_id: b.id, company_id: c, name: nm, role: rl }));
        const [m] = await db.ins('gov_meetings', { body_id: b.id, company_id: c, at: new Date(Date.now() - 12 * 864e5).toISOString(), place: 'قاعة الاجتماعات', agenda: 'اعتماد القوائم المالية الربعية، خطة التوسع في جدة، تجديد عقد المراجع الخارجي', attendees: 'م. خالد الراشد، أ. سارة القحطاني، د. فهد العمري', quorum_met: true });
        for (const [tx, f, ag] of [['اعتماد القوائم المالية للربع الثالث', 4, 0], ['الموافقة على افتتاح فرع جدة خلال الربع الأول', 3, 1]]) await db.ins('gov_resolutions', { meeting_id: m.id, company_id: c, text: tx, votes_for: f, votes_against: ag, votes_abstain: 0, owner_name: 'الرئيس التنفيذي', due: d(60) });
        await db.ins('gov_meetings', { body_id: b.id, company_id: c, at: new Date(Date.now() + 9 * 864e5).toISOString(), place: 'قاعة الاجتماعات', agenda: 'مراجعة المخاطر، تقييم أداء المجلس السنوي' }); });
      for (const [cat, pr, sub] of [['hardware', 'high', 'الحاسب المحمول لا يعمل بعد التحديث'], ['access', 'normal', 'صلاحية دخول لنظام المحاسبة لموظف جديد'], ['email', 'urgent', 'البريد لا يستقبل رسائل العملاء'], ['printer', 'low', 'طابعة الدور الثاني تحتاج حبرا']])
        await T(() => db.rpc('it_ticket_open', { p_company: c, p_category: cat, p_priority: pr, p_subject: sub, p_body: sub })); }""")
    o.evaluate("""async () => { const c = S.cid, T = async f => { try { return await f(); } catch (e) { return 'ERR ' + e.message; } };
      for (const [dt, min, steps, esc, note] of [['purchase_order', 0, [{ roles: ['purch'] }], null, 'كل أوامر الشراء: مدير المشتريات'],
          ['purchase_order', 50000, [{ manager: 1 }, { roles: ['finance'] }, { roles: ['owner'] }], 24, 'من 50 ألفا: المدير المباشر ثم المالية ثم المالك'],
          ['payment_out', 20000, [{ roles: ['finance'] }, { roles: ['owner', 'admin'] }], 12, 'المدفوعات الكبيرة: توقيعان'],
          ['sales_invoice', 100000, [{ roles: ['sales'] }, { roles: ['finance'] }], 48, 'فواتير المبيعات الكبيرة']])
        await T(() => db.ins('appr_rules', { company_id: c, doc_type: dt, min_amount: min, steps, escalate_hours: esc, note })); }""")
    shots += [('legal', '#/legal?t=cases'), ('lawfirms', '#/legal?t=firms'), ('gov', '#/gov'), ('it', '#/it'), ('approvals', '#/docappr?t=rules')]
    if DEMO_OUT:
        o.reload(); o.wait_for_selector('#nav')
        skip = {'#/portal', '#/careers', '#/q', '#/co', '#/csat', '#/book', '#/rfqa', '#/privacy', '#/terms', '#/letter', '#/statement', '#/welcome', '#/order', '#/kiosk', '#/pp'}
        routes = sorted(set(o.evaluate("Object.keys(VIEWS)")) - skip)
        ids = o.evaluate("""async () => { const c = S.cid, one = async (t, q) => { try { return ((await db.get(t, Object.assign({ company_id: 'eq.' + c, limit: 1 }, q || {})))[0] || {}).id; } catch (e) { return null; } };
          return { emp: await one('employees', { order: 'emp_no' }), cust: await one('parties', { kind: 'eq.customer' }), inv: await one('sales_invoices'), bill: await one('purchase_bills'),
            prj: await one('projects'), run: await one('payroll_runs'), po: await one('purchase_orders'), so: await one('sales_orders'), quote: await one('quotes') }; }""")
        for k, v in ids.items():
            if not v: continue
            routes += {'emp': ['#/emp/' + v, '#/employees/' + v], 'cust': ['#/customer/' + v], 'inv': ['#/sales/' + v], 'bill': ['#/purchases/' + v], 'run': ['#/payroll/' + v],
                       'po': ['#/porders/' + v], 'so': ['#/orders/' + v], 'quote': ['#/quotes/' + v],
                       'prj': ['#/projects/' + v + '?t=' + t for t in ('over', 'plan', 'gantt', 'hours', 'team', 'changes', 'risks', 'subs', 'site', 'pdocs', 'handover')]}[k]
        for h in routes + ['#/home']:
            try: o.evaluate("h => location.hash = h", h); o.wait_for_timeout(900); o.wait_for_function("!document.getElementById('loadbar') || document.getElementById('loadbar').hidden", timeout=8000)
            except Exception: pass
        rec = o.evaluate("window.__rec")
        user = o.evaluate("({ id: S.session.user.id, email: 'demo@waad.example' })")
        keep = {}
        for m, path, body, txt in rec: keep[(m, path, body)] = txt   # the last answer of each call
        data = {'made': __import__('datetime').date.today().isoformat(), 'cid': cid, 'user': user, 'rec': [[m, p, bd, t] for (m, p, bd), t in keep.items()]}
        os.makedirs(os.path.dirname(os.path.abspath(DEMO_OUT)), exist_ok=True)
        json.dump(data, open(DEMO_OUT, 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))
        print('demo: %d screens, %d answers, %d KB, errors: %s' % (len(routes), len(keep), os.path.getsize(DEMO_OUT) // 1024, errs[:3])); b.close(); sys.exit(0)
    if os.environ.get('ONLY'): shots = [x for x in shots if x[0] in os.environ['ONLY'].split(',')]   # ONLY=agreements regenerates just those
    for lang in ('ar', 'en'):
        o.evaluate("l => localStorage.setItem('waad.lang', JSON.stringify(l))", lang); o.reload(); o.wait_for_selector('#nav')
        for name, route in shots:
            o.evaluate("h => location.hash = h", route); o.mouse.move(1279, 799); o.wait_for_timeout(1500); o.screenshot(path=f'{OUT}/{name}-{lang}.png')
    print('errors:', errs[:3]); b.close()
from PIL import Image
for name, _ in shots:
    for lang in ('ar', 'en'):
        im = Image.open(f'{OUT}/{name}-{lang}.png').convert('RGB').resize((1280, 800), Image.LANCZOS)
        im.save(os.path.join(SITE, 'img', f'{name}-{lang}.webp'), 'WEBP', quality=80, method=6)
print('wrote site/img/*.webp')
