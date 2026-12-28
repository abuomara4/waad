"""Regenerates the website's screenshots (site/img/*.webp) from the real system with sample data only.
Run:  bash devserver/start.sh app   (fresh DB)  then  python3 site/screens.py
Needs playwright + pillow. Signs up a throwaway owner on the local mock, loads the demo seed, adds a few
invoices, purchase bills and a payroll run, then captures one screen per module in Arabic and English."""
import os, tempfile
import re, sys, json
from playwright.sync_api import sync_playwright
OUT = tempfile.mkdtemp(); SITE = os.path.dirname(os.path.abspath(__file__)); BASE = os.environ.get('WAAD_BASE', 'http://127.0.0.1:54321'); PW = 'Passw0rd!x'
INIT = "window.WAAD_CONFIG={url:'%s',key:'test-publishable-key'}" % BASE
# DEMO_OUT=site/demo/demo-data.json: instead of screenshots, open every screen of the sample company and record the server's
# answers for the public demo (app/src/demo.js). Only this fictitious company is recorded.
DEMO_OUT = os.environ.get('DEMO_OUT')
if DEMO_OUT: INIT += r""";window.__rec = []; window.__open = 0; window.__idle = Date.now(); window.__bad = []; (() => { const of = window.fetch; window.fetch = async (u, o = {}) => { if (String(u).includes('/rpc/app_start')) throw new TypeError('demo');   // the demo asks for the start in its separate calls (core.js bootCalls), so those are the ones to record
  window.__open++; try { const r = await of(u, o);
  try { const url = String(u); if (url.indexOf('/rest/v1/') > 0) { const t = await r.clone().text(); (r.ok ? window.__rec : window.__bad).push([o.method || 'GET', url.slice(url.indexOf('/rest/v1/')), o.body || '', t, location.hash]); } } catch (e) {}
  return r; } finally { window.__open--; window.__idle = Date.now(); } }; })();"""

# DEMO_OUT only: sample data for the screens of 0355, 0356 and 0357, through the system's own functions. Every name, address, number and
# list here is invented (example.com addresses, no phones); nothing is sent and no site is checked: what the scheduled jobs would have
# written (a mailing that left, past website checks) is put in the throwaway database by mx(). A refused step stops the recording.
def demo_new_screens(o, mx, cid):
    q = lambda s: str(s).replace("'", "''")
    link = lambda emp: mx(f"update members set employee_id = '{emp}' where company_id = '{cid}' and user_id = (select id from auth.users where email = 'owner@demo.test')")
    HELP = """const c = S.cid, d = n => { const x = new Date(Date.now() + 3 * 36e5 + n * 864e5); return x.toISOString().slice(0, 10); }, at = (n, t) => d(n) + 'T' + t + ':00+03:00', eq = x => 'eq.' + x,
      rpc = async (f, a) => { try { return await db.rpc(f, a); } catch (e) { throw new Error(f + ': ' + e.message); } }, ins = async (t, r) => { try { return (await db.ins(t, r))[0]; } catch (e) { throw new Error(t + ': ' + e.message); } };"""
    run = lambda js, arg=None: o.evaluate("async a => { " + HELP + js + " }", arg)
    # the departments that a trading company may switch on: customer service and manufacturing join the menu
    k = run("""await db.upd('companies', { id: eq(c) }, { uses_cs: true, uses_mfg: true });
      await rpc('face_setup_set', { p_company: c, p: { enabled: true, notice: true, keep_days: 90 } });   // 0362: on, and everyone still decides for himself
      const emps = await db.get('employees', { company_id: eq(c), order: 'emp_no' }), by = n => emps.find(e => e.emp_no === n);
      const tech = await ins('employees', { company_id: c, emp_no: '1007', full_name: 'سامي النموذجي', full_name_en: 'Sami Namudhaji', job_title: 'فني تكييف', job_title_en: 'AC Technician', department_id: by('1004').department_id, is_saudi: true, gender: 'm', hire_date: d(-500), basic: 6000, housing: 1500, transport: 600 });
      const driver = await ins('employees', { company_id: c, emp_no: '1008', full_name: 'ناصر المثالي', full_name_en: 'Nasser Mithali', job_title: 'سائق توصيل', job_title_en: 'Delivery Driver', department_id: by('1004').department_id, is_saudi: true, gender: 'm', hire_date: d(-420), basic: 5000, housing: 1250, transport: 500 });
      // customers with a place in Riyadh, an invented e-mail and a representative
      const cust = [];
      for (const [i, [name, en, la, lo]] of [['شركة واحة النموذج', 'Namudhaj Oasis Co.', 24.7136, 46.6753], ['مؤسسة ركن المثال', 'Mithal Corner Est.', 24.7421, 46.6592], ['متجر سحابة العرض', 'Sample Cloud Store', 24.6877, 46.7219], ['مخبز السنبلة الخيالية', 'Imaginary Ear Bakery', 24.7743, 46.7386], ['مقهى حبة وفكرة', 'Bean and Idea Cafe', 24.6712, 46.6904]].entries()) {
        const p = await ins('parties', { company_id: c, kind: 'customer', name, name_en: en, city: 'الرياض', email: 'buyer' + (i + 1) + '@example.com', sales_rep_id: by('1003').id }); cust.push(p.id);
        await rpc('field_point_set', { p_company: c, p_party: p.id, p_lat: la, p_lng: lo }); }
      return { cust, tech: tech.id, driver: driver.id, rep: by('1003').id, sales: by('1002').id, gm: by('1001').id, raj: by('1004').id };""")
    # items: weighed goods with their scale numbers, two label shapes
    k['items'] = run("""const out = {};
      for (const [code, name, en, unit, price, plu] of [['WGT-01', 'تمر سكري', 'Sukkari Dates', 'كجم', 32, '101'], ['WGT-02', 'قهوة عربية محمصة', 'Roasted Arabic Coffee', 'كجم', 78, '102'], ['WGT-03', 'هيل حب', 'Whole Cardamom', 'كجم', 145, '103'], ['BOX-01', 'كرتون ورق فواتير', 'Receipt Paper Box', 'كرتون', 90, null], ['BOX-02', 'كرتون ملصقات أسعار', 'Price Labels Box', 'كرتون', 120, null]]) {
        const i = await ins('items', { company_id: c, code, name, name_en: en, type: 'stock', unit, sale_price: price, plu }); out[code] = i.id;
        await rpc('stock_adjust', { p_company: c, p_item: i.id, p_date: d(0), p_qty: 300, p_unit_cost: Math.round(price * 0.6), p_reason: 'رصيد افتتاحي' }); }
      await ins('scale_formats', { company_id: c, name: 'ميزان التمور (وزن)', prefix: '21', code_len: 5, gap: 0, value_len: 5, kind: 'weight', decimals: 3, check_digit: true, vat_incl: true, active: true });
      await ins('scale_formats', { company_id: c, name: 'ميزان القهوة (سعر)', prefix: '22', code_len: 5, gap: 0, value_len: 5, kind: 'price', decimals: 2, check_digit: true, vat_incl: true, active: true });
      for (const [k, kg, m3] of [['BOX-01', 9, 0.03], ['BOX-02', 12, 0.04], ['WGT-01', 1, 0.002]]) await rpc('trip_item_dims', { p_company: c, p_item: out[k], p_kg: kg, p_m3: m3 });
      return out;""")
    # pay against a survey
    run("""await rpc('pay_survey_save', { p_company: c, p: { name: 'دراسة رواتب تجريبية (أرقام مخترعة)', date: d(-50), basis: 'total', rows: [
        ['مدير عام', 34000, 41000, 50000, 'المدير العام'], ['مدير مبيعات', 20000, 24500, 29000, 'مديرة المبيعات'], ['أخصائي مبيعات', 9500, 11500, 13500, 'أخصائي مبيعات'], ['فني عمليات', 7600, 8800, 10200, 'فني عمليات'],
        ['منسق عمليات', 9000, 10800, 12400, 'منسقة عمليات'], ['فني تكييف', 6800, 7900, 9300, 'فني تكييف'], ['سائق توصيل', 5200, 6100, 7000, 'سائق توصيل']].map(([label, p25, median, p75, title]) => ({ label, p25, median, p75, title })) } });""")
    k['job'] = run("return (await ins('job_openings', { company_id: c, title: 'أخصائي خدمة عملاء', title_en: 'Customer Service Specialist', positions: 2, description: 'الرد على العملاء ومتابعة طلباتهم حتى إغلاقها.', requirements: 'خبرة سنة في خدمة العملاء، وإجادة استخدام الحاسب.', status: 'open', public: true })).id;")   # its share page (0355)
    # marketing e-mail: consents, a template, one mailing that left, one waiting, one draft (the mailbox is a made-up address without a server)
    mx(f"insert into company_mail_out(company_id, email, from_name, host, port, username, enabled, status, checked_at) values ('{cid}', 'news@riyada.example.com', 'مؤسسة الريادة للتجارة', 'mail.example.com', 465, 'news@riyada.example.com', true, 'ok', now()); insert into company_mail_out_secrets(company_id, secret) values ('{cid}', 'not-a-real-one')")
    m = run("""for (const [i, p] of a.cust.slice(0, 4).entries()) await rpc('consent_set', { p_company: c, p: { party: p, channels: ['email'], granted: true, evidence: 'نموذج موافقة موقّع عند فتح الحساب' } });
      const leads = await db.get('crm_leads', { company_id: eq(c), stage: 'not.in.(won,lost)', order: 'created_at' });
      for (const [i, l] of leads.entries()) { await db.upd('crm_leads', { id: eq(l.id) }, { email: 'lead' + (i + 1) + '@example.com', contact_name: ['ريان المثالي', 'هند النموذجية', 'ماجد التجريبي'][i] || 'جهة تواصل' }); if (i < 2) await rpc('consent_set', { p_company: c, p: { lead: l.id, channels: ['email'], granted: true, evidence: 'طلب عرض سعر من الموقع' } }); }
      const camp = (await db.get('marketing_campaigns', { company_id: eq(c), order: 'created_at', limit: 1 }))[0];
      await rpc('mkt_mail_set_save', { p_company: c, p: { cap: 200, identity: 'مؤسسة الريادة للتجارة، الرياض، news@riyada.example.com' } });
      await ins('mkt_mail_templates', { company_id: c, name: 'عرض شهري', subject: 'عروض الشهر من الريادة', body: 'مرحبا {الاسم}،\\nجمعنا لك عروض هذا الشهر على أجهزة نقاط البيع والطابعات.\\nنسعد بخدمتك.' });
      const save = p => rpc('mkt_mailing_save', { p_company: c, p });
      const m1 = await save({ name: 'عروض نهاية السنة', subject: 'خصم على طابعات الفواتير حتى نهاية الشهر', body: 'مرحبا {الاسم}،\\nخصم 15% على طابعات الفواتير وورقها حتى نهاية الشهر. اطلب من مندوبك أو من متجرنا.', campaign: camp.id, audience: { kind: 'customers' } });
      await rpc('mkt_mailing_schedule', { p_id: m1, p_at: null });
      const m2 = await save({ name: 'متابعة العملاء المحتملين', subject: 'هل ما زلت تبحث عن نظام نقاط بيع؟', body: 'مرحبا {الاسم}،\\nنرتب لك عرضا حيا لمدة 20 دقيقة في الوقت الذي يناسبك.', audience: { kind: 'leads' } });
      await rpc('mkt_mailing_schedule', { p_id: m2, p_at: at(3, '10:00') });
      const m3 = await save({ name: 'افتتاح فرع جدة', subject: 'ندعوك إلى افتتاح فرعنا الجديد', body: 'مرحبا {الاسم}،\\nيسعدنا حضورك افتتاح فرعنا في جدة. التفاصيل قريبا.', audience: { kind: 'customers' } });
      return { m1, m2, m3, camp: camp.id };""", k)
    mx(f"update mkt_mailings set status = 'done', send_at = now() - interval '6 days', finished_at = now() - interval '6 days' + interval '20 minutes', created_at = now() - interval '7 days' where id = '{m['m1']}'; "
       f"update mkt_mail_rcpts set status = 'sent', released_at = now() - interval '6 days', sent_at = now() - interval '6 days' + interval '10 minutes' where mailing_id = '{m['m1']}'")
    # public relations and the content calendar
    k['pr'] = run("""const con = []; for (const [name, outlet, role, beat, email] of [['لمى التحريرية', 'صحيفة المثال الاقتصادية', 'محررة', 'التقنية والأعمال', 'editor1@example.com'], ['بدر الإذاعي', 'إذاعة النموذج', 'معد برامج', 'المنشآت الصغيرة', 'radio@example.com'], ['نوف المدونة', 'مدونة تجارة تجريبية', 'كاتبة', 'التجارة الإلكترونية', 'blog@example.com']])
        con.push((await ins('pr_contacts', { company_id: c, name, outlet, role, beat, email })).id);
      const rel = async (title, body, on, to, p) => { const id = await rpc('pr_release_save', { p_company: c, p: { title, body, contact: 'إدارة التسويق، news@riyada.example.com', planned_on: on, campaign: null } }); for (const s of to) await rpc('pr_release_move', { p_id: id, p_to: s, p: s === 'published' ? p : {} }); return id; };
      const r1 = await rel('الريادة تطلق خدمة الدعم الفني على مدار الساعة', 'أعلنت مؤسسة الريادة للتجارة إطلاق خدمة الدعم الفني على مدار الساعة لعملاء نقاط البيع، مع زمن استجابة معلن لكل بلاغ.', d(-14), ['review', 'approved', 'published'], { on: d(-14), url: 'https://news.example.com/riyada-support' });
      const r2 = await rel('افتتاح فرع جدة في الربع الأول', 'تستعد مؤسسة الريادة للتجارة لافتتاح فرعها الأول في جدة خلال الربع الأول من العام القادم، ويخدم الفرع منشآت المنطقة الغربية.', d(12), ['review', 'approved']);
      const r3 = await rel('شراكة لتدريب الطلاب', 'وقعت مؤسسة الريادة للتجارة شراكة لتدريب عشرين طالبا على صيانة أجهزة نقاط البيع خلال فصل الصيف.', d(25), ['review']);
      const r4 = await rel('نتائج استطلاع رضا العملاء', 'مسودة: نجمع أرقام استطلاع رضا العملاء قبل كتابة البيان.', null, []);
      for (const [outlet, title, n, tone, url, r, i] of [['صحيفة المثال الاقتصادية', 'دعم فني لا ينام: تجربة منشأة من الرياض', -13, 'positive', 'https://news.example.com/article-1', r1, 0], ['إذاعة النموذج', 'لقاء عن خدمة ما بعد البيع', -9, 'positive', null, r1, 1], ['مدونة تجارة تجريبية', 'مقارنة بين موردي أجهزة نقاط البيع', -5, 'neutral', 'https://blog.example.com/compare', null, 2], ['منتدى تجريبي', 'شكوى من تأخر توصيل طابعة', -3, 'negative', null, null, null]])
        await ins('pr_coverage', { company_id: c, outlet, title, covered_on: d(n), tone, url, release_id: r, contact_id: i == null ? null : con[i] });
      await ins('pr_followups', { company_id: c, contact_id: con[0], release_id: r2, due_on: d(4), what: 'إرسال دعوة حضور الافتتاح' }); await ins('pr_followups', { company_id: c, contact_id: con[1], due_on: d(0), what: 'تأكيد موعد اللقاء الإذاعي' });
      const post = async (title, body, channel, n, time, to, p) => { const id = await rpc('content_save', { p_company: c, p: { title, body, channel, on: n == null ? '' : d(n), time: time || '', note: '', campaign: null } }); for (const s of to) await rpc('content_move', { p_id: id, p_to: s, p: s === 'published' ? p : {} }); return id; };
      const pub = ['review', 'approved', 'published'], ok = ['review', 'approved'];
      await post('نصيحة: كيف تختار طابعة الفواتير', 'ثلاثة أسئلة قبل شراء طابعة الفواتير: السرعة، عرض الورق، وطريقة الربط.', 'x', -11, '18:00', pub, { url: 'https://social.example.com/p/1' });
      await post('خلف الكواليس: فريق الدعم', 'يوم مع فريق الدعم الفني في المستودع.', 'instagram', -8, '20:00', pub, { url: 'https://social.example.com/p/2' });
      await post('قصة عميل: مقهى حبة وفكرة', 'كيف اختصر المقهى وقت الطلب إلى النصف.', 'linkedin', -4, '09:30', pub, { url: 'https://social.example.com/p/3' });
      await post('عرض نهاية السنة', 'خصم 15% على طابعات الفواتير وورقها حتى نهاية الشهر.', 'snapchat', -1, '17:00', pub, { url: 'https://social.example.com/p/4' });
      await post('سؤال الأسبوع', 'ما أكثر ما يؤخر الإقفال اليومي في محلك؟', 'x', 1, '18:00', ok); await post('شرح: الجرد في خمس دقائق', 'مقطع قصير يوضح الجرد بالجوال.', 'tiktok', 3, '19:00', ['review']);
      await post('ملخص السنة بالأرقام', 'عدد الأجهزة التي ركبناها ووقت الاستجابة.', 'linkedin', 5, '10:00', []); await post('تلميح افتتاح جدة', 'قريبا في جدة.', 'instagram', 9, '20:00', ok);
      await post('أسئلة شائعة عن الضمان', 'مدة الضمان وما يشمله وطريقة طلب الصيانة.', 'website', 13, '09:00', []); await post('دعوة افتتاح فرع جدة', 'موعد الافتتاح والعنوان.', 'whatsapp', 18, '11:00', ['review']); await post('ورشة مجانية لأصحاب المحلات', '', 'youtube', 24, '', []);
      await post('سلسلة مقاطع عن خدمة العميل', '', 'youtube', null, '', []); return { r1, r2, r3, r4, con };""")
    # field visits: a plan for the representative and for the owner, five days of visits with their orders (each entry as from the phone)
    dow = lambda n: (__import__('datetime').datetime.now(__import__('datetime').timezone.utc) + __import__('datetime').timedelta(hours=3, days=n)).isoweekday() % 7
    run("""const plan = (e, rows) => rpc('field_plan_save', { p_company: c, p_emp: e, p_rows: rows.map(([i, days]) => ({ party: a.cust[i], days, every: 1, start: d(-28) })) });
      await rpc('field_settings_set', { p_company: c, p: { keep_days: 90, near_m: 200 } });
      await plan(a.rep, [[0, [0, 1, 2, 3, 4, 5, 6]], [1, [0, 2, 4, 5]], [2, [1, 3, 5, 6]], [3, [0, 3, 5]]]); await plan(a.gm, [[4, [0, 1, 2, 3, 4, 5, 6]], [1, [0, 1, 2, 3, 4, 5, 6]], [2, [0, 1, 2, 3, 4, 5, 6]]]);""", k)
    for n in range(-5, 0): mx(f"select field_gen('{cid}', '{k['rep']}', riyadh_today() + ({n}))")
    day = """const pts = [[24.7136, 46.6753], [24.7421, 46.6592], [24.6877, 46.7219], [24.7743, 46.7386], [24.6712, 46.6904]]; let seq = 0;
      const op = (kind, t, p) => rpc('field_op', { p_company: c, p_client: 'demo-' + a.tag + '-' + Date.now() + '-' + (++seq), p_kind: kind, p_at: t, p }), R = ['order', 'no_need', 'order', 'follow', 'collected'], N = ['', 'رصيده يكفي أسبوعين', '', 'يريد عرض سعر لثلاث طابعات', 'سلّم شيكا بالدفعة'];
      const visit = async (n, i, t0, t1, r, off) => { const pos = { lat: pts[i][0] + (off || 0.0004), lng: pts[i][1], acc: 12 }; await op('in', t0, { party: a.cust[i], ...pos }); if (!t1) return;
        if (r === 'order') await op('order', t1, { party: a.cust[i], lines: [{ item: a.items['BOX-01'], qty: 2 + (n + 6) % 3, seen: 90 }, { item: a.items['BOX-02'], qty: 1, seen: 120 }] }); await op('out', t1, { party: a.cust[i], result: r, note: r === 'order' ? '' : N[R.indexOf(r)], next_on: r === 'follow' ? d(3) : null, ...pos }); };"""
    link(k['rep'])
    run(day + """const D = { }; const res = i => R[i % R.length];
      for (let n = -5; n < 0; n++) { const vs = (await db.rpc('field_board', { p_company: c, p_from: d(n), p_to: d(n), p_emp: a.rep })).visits.filter(v => v.status === 'planned').sort((x, y) => x.seq - y.seq); let h = 9;
        for (const [j, v] of vs.entries()) { const i = a.cust.indexOf(v.party), hh = String(h + j).padStart(2, '0'); if (n === -3 && j === 1) { await op('skip', at(n, hh + ':00'), { party: v.party, note: 'أغلق المحل مبكرا' }); continue; } await visit(n, i, at(n, hh + ':05'), at(n, hh + ':' + (25 + j * 7)), res(j + n + 5), j === 2 ? 0.004 : 0.0004); } }""", dict(k, tag='rep'))
    # today's visits stand at this morning, or at the first minutes of the day when it is recorded early
    today = """const now = Date.now(), dayStart = new Date(d(0) + 'T00:00:00+03:00').getTime(), base = Math.min(dayStart + 9 * 36e5, now - 45 * 6e4) < dayStart ? dayStart : Math.min(dayStart + 9 * 36e5, now - 45 * 6e4), T = m => new Date(Math.min(now, base + m * 6e4)).toISOString();"""
    run(day + today + "await visit(0, 0, T(0), T(18), 'order'); await visit(0, 1, T(25), T(40), 'no_need');", dict(k, tag='rep0')) if dow(0) in (0, 2, 4, 5) else run(day + today + "await visit(0, 0, T(0), T(18), 'order');", dict(k, tag='rep0'))
    link(k['gm'])
    run(day + today + "await visit(0, 4, T(0), T(20), 'order'); await visit(0, 1, T(30), null);", dict(k, tag='own'))
    mx(f"update field_visits set in_offline = false, out_offline = false where company_id = '{cid}'")
    # technicians: skills, a week of visits
    run("""const sk = {}; for (const n of ['تكييف', 'كهرباء', 'أجهزة نقاط البيع']) sk[n] = await rpc('tech_skill_save', { p_company: c, p_id: null, p_name: n, p_active: null });
      await rpc('tech_skills_set', { p_company: c, p_emp: a.tech, p_rows: [{ skill: sk['تكييف'], until: d(200) }, { skill: sk['كهرباء'], until: '' }] }); await rpc('tech_skills_set', { p_company: c, p_emp: a.raj, p_rows: [{ skill: sk['أجهزة نقاط البيع'], until: '' }, { skill: sk['كهرباء'], until: d(20) }] });
      const pts = [[24.7136, 46.6753], [24.7421, 46.6592], [24.6877, 46.7219], [24.7743, 46.7386], [24.6712, 46.6904]];
      for (const [title, i, n, t, dur, s, who] of [['صيانة مكيف المعرض', 0, 0, '09:00', 90, 'تكييف', a.tech], ['تركيب جهاز نقطة بيع', 1, 0, '10:00', 60, 'أجهزة نقاط البيع', a.raj], ['فحص لوحة الكهرباء', 3, 0, '13:00', 60, 'كهرباء', a.tech], ['تبديل طابعة فواتير', 4, 1, '09:30', 45, 'أجهزة نقاط البيع', a.raj], ['صيانة مكيف المستودع', 2, 1, '11:00', 120, 'تكييف', a.tech],
          ['تمديد نقطة كهرباء', 0, -1, '14:00', 60, 'كهرباء', a.raj], ['تركيب جهازي نقطة بيع', 3, 2, '10:00', 120, 'أجهزة نقاط البيع', a.raj], ['زيارة وقائية للتكييف', 1, -2, '09:00', 90, 'تكييف', a.tech], ['فحص ضعف التبريد', 4, 3, '10:30', 60, 'تكييف', null], ['تدريب على الجهاز الجديد', 2, 2, '13:00', 60, null, null]])
        await rpc('field_job_save', { p_company: c, p_id: null, p: { title, party: a.cust[i], address: 'الرياض', lat: pts[i][0], lng: pts[i][1], at: at(n, t), dur, assigned: who || '', skill: s ? sk[s] : '', checklist: [{ t: 'معاينة' }, { t: 'تنفيذ العمل' }, { t: 'توقيع العميل' }] } });""", k)
    # delivery trips: one closed, one on the road, one being prepared, and orders waiting for a trip
    k['trips'] = run("""for (const e of [a.driver, a.raj]) await ins('employee_documents', { company_id: c, employee_id: e, doc_type: 'driving', issue_date: d(-400), expiry_date: d(700) });   // a vehicle needs a driver with a valid licence
      const veh = []; for (const [plate, make, model, driver_id, odometer, kg, m3] of [['أ ب ج 1111', 'فان', 'توصيل', a.driver, 48210, 800, 6], ['د ه و 2222', 'شاحنة', 'صغيرة', a.raj, 91340, 2500, 14]]) { const v = await ins('vehicles', { company_id: c, plate, make, model, driver_id, odometer, year: 2023, istimara_expiry: d(210), insurance_expiry: d(140), inspection_expiry: d(95) }); veh.push(v.id); await rpc('trip_vehicle_cap', { p_company: c, p_vehicle: v.id, p_kg: kg, p_m3: m3 }); }
      const order = (i, x, y) => rpc('sales_doc_save', { p_company: c, p_doc: { kind: 'order', party: a.cust[i], date: d(-1), promised: d(1), lines: [{ item: a.items['BOX-01'], qty: x, price: 90 }, { item: a.items['BOX-02'], qty: y, price: 120 }] } });
      const cv = document.createElement('canvas'); cv.width = 120; cv.height = 40; const g = cv.getContext('2d'); g.strokeStyle = '#123'; g.lineWidth = 2; g.beginPath(); g.moveTo(8, 28); g.bezierCurveTo(30, 0, 45, 44, 70, 18); g.lineTo(110, 24); g.stroke(); const sign = cv.toDataURL('image/png');
      const trip = async (v, driver, os, note) => { const id = await rpc('trip_save', { p_company: c, p_id: null, p: { vehicle: veh[v], driver, date: d(0), note } }); await rpc('trip_add', { p_trip: id, p_notes: null, p_orders: os }); return id; };
      const stops = async id => (await rpc('trip_view', { p_trip: id })).stops, done = (s, r, p) => rpc('trip_stop_done', { p_stop: s.id, p_result: r, p });
      const t1 = await trip(0, a.driver, [await order(0, 6, 2), await order(1, 4, 1), await order(2, 3, 3)], 'شمال الرياض'); await rpc('trip_start', { p_trip: t1, p: { km: 48210 } }); let s = await stops(t1);
      await done(s[0], 'delivered', { name: 'أمين المستودع', sign }); await done(s[1], 'delivered', { name: 'مدير المحل', sign }); await done(s[2], 'refused', { reason: 'المحل مغلق' }); await rpc('trip_close', { p_trip: t1, p: { km: 48263, back_ok: true, note: 'عادت طلبية واحدة' } });
      const t2 = await trip(1, a.raj, [await order(3, 10, 4), await order(4, 5, 2)], 'شرق ووسط الرياض'); await rpc('trip_start', { p_trip: t2, p: { km: 91340 } }); s = await stops(t2); await done(s[0], 'delivered', { name: 'مستلم المخبز', sign });
      const t3 = await trip(0, a.driver, [await order(1, 8, 3), await order(0, 5, 5)], 'رحلة الغد'); await order(2, 6, 2); await order(3, 3, 1); return [t1, t2, t3];""", k)
    # equipment effectiveness: two lines, two weeks of shifts, stops and their reasons
    run("""const wcs = await db.get('work_centers', { company_id: eq(c), order: 'code' }), rs = await rpc('oee_reasons_get', { p_company: c }), un = rs.filter(r => !r.planned), pl = rs.find(r => r.planned);
      for (let n = -13; n <= 0; n++) for (const [w, wc] of wcs.slice(0, 2).entries()) { const j = n + 13, down = [25, 40, 15, 60, 30, 20, 45][(j + w * 3) % 7], ideal = w ? 30 : 60, made = Math.round((480 - 30 - down) * 60 / ideal * (0.84 + ((j * 5 + w * 3) % 9) / 100));
        await rpc('oee_save', { p_company: c, p_id: null, p: { center: wc.id, day: d(n), shift: 'صباحية', mo: null, planned_min: 480, ideal_sec: ideal, produced: made, rejected: Math.round(made * (0.01 + (j % 4) / 100)), note: '', stops: [{ reason: pl.id, minutes: 30 }, { reason: un[(j + w) % un.length].id, minutes: down, open: j === 10 && w === 0, note: j === 10 && w === 0 ? 'صوت غير معتاد في السير' : '' }] } }); }""")
    # websites: invented addresses under example.com; their check results are written here, no site is ever asked
    w = run("""const out = []; for (const [n, u] of [['موقع المنشأة', 'https://www.riyada.example.com/'], ['المتجر الإلكتروني', 'https://store.riyada.example.com/'], ['صفحة الدعم الفني', 'https://help.riyada.example.com/']]) out.push(await rpc('web_monitor_save', { p_company: c, p_id: null, p_name: n, p_url: u, p_active: true }));
      return (await db.get('web_monitors', { company_id: eq(c) })).map(m => ({ id: m.id, url: m.url })).sort((x, y) => out.indexOf(x.id) - out.indexOf(y.id));""")
    for i, x in enumerate(w):
        mx(f"insert into web_checks(monitor_id, company_id, day, n, up, ms_sum, ms_max) select '{x['id']}', '{cid}', g::date, 144, 144 - case when extract(day from g)::int % {9 + i * 4} = 3 then {2 + i * 3} else 0 end, 144 * {180 + i * 90}, {620 + i * 200} from generate_series(riyadh_today() - 75, riyadh_today() - 1, interval '1 day') g")
        rec = lambda ok, cert: "select web_record('" + json.dumps([dict(id=x['id'], url=x['url'], ok=ok, ms=(180 + i * 90) if ok else None, code=200 if ok else None, err=None if ok else 'timeout', cert=cert)]) + "'::jsonb)"
        cert = str(__import__('datetime').date.today() + __import__('datetime').timedelta(days=[160, 9, 88][i]))
        mx(rec(True, cert))
        if i == 1: mx(rec(False, cert)); mx(f"update web_monitors set state_since = now() - interval '24 minutes' where id = '{x['id']}'"); mx(rec(True, cert))
    mx(f"update web_events set at = now() - interval '3 days' where company_id = '{cid}' and kind = 'down'; update web_events set at = now() - interval '3 days' + interval '24 minutes' where company_id = '{cid}' and kind = 'up'")
    # lists to screen against: a sample list of invented names, and says so in its name
    run("""const sup = await ins('parties', { company_id: c, kind: 'supplier', name: 'مؤسسة زهير قرموش الخيالية', name_en: 'Zuhair Qarmoush Imaginary Est.', city: 'الرياض', email: 'supplier1@example.com' }), s2 = await ins('parties', { company_id: c, kind: 'supplier', name: 'شركة الصقر الورقي القابضة', name_en: 'Paper Falcon Holding', city: 'جدة', email: 'supplier2@example.com' });
      const l = await rpc('sanction_import_start', { p_company: c, p_code: 'demo_sample', p_name: 'قائمة تجريبية بأسماء مخترعة (ليست قائمة رسمية)', p_url: 'https://lists.example.com/sample', p_file: 'sample-list.csv', p_date: d(-6) }), note = 'اسم مخترع للعرض فقط';
      const rows = [{ ref: 'DEMO-1', type: 'person', name: 'زهير قرموش', names: ['Zuhair Qarmoush'], birth: '1971', years: [1971], countries: 'بلد خيالي', note }, { ref: 'DEMO-2', type: 'entity', name: 'شركة الصقر الورقي القابضة', names: ['Paper Falcon Holding'], countries: 'بلد خيالي', note },
        { ref: 'DEMO-3', type: 'person', name: 'برقوق بن فستق النموذجي', names: ['Barquq Fustuq Namudhaji'], birth: '1980', years: [1980], countries: 'بلد خيالي', note }, { ref: 'DEMO-4', type: 'entity', name: 'مجموعة القمر الكرتوني', names: ['Cardboard Moon Group'], countries: 'بلد خيالي', note }, { ref: 'DEMO-5', type: 'person', name: 'مشمش زعتر التجريبي', names: ['Mishmish Zaatar Tajribi'], birth: '1965', years: [1965], countries: 'بلد خيالي', note }];
      await rpc('sanction_import_rows', { p_list: l, p_rows: rows }); await rpc('sanction_import_done', { p_list: l, p_expected: rows.length }); for (let i = 0, r = { left: 1 }; i < 20 && r.left > 0; i++) r = await rpc('sanction_run', { p_company: c, p_all: i === 0 });
      await rpc('sanction_owner_save', { p_party: a.cust[1], p_id: null, p: { name: 'برقوق فستق النموذجي', name_en: 'Barquq Fustuq Namudhaji', role: 'مالك', birth: '1994-03-02', country: '', share: '60' } }); await rpc('sanction_owner_save', { p_party: a.cust[0], p_id: null, p: { name: 'ريان المثالي', name_en: '', role: 'مدير', birth: '', country: '', share: '' } });
      const hits = await db.get('sanction_hits', { company_id: eq(c), order: 'score.desc' }), h = hits.find(x => x.subj_kind === 'owner'); if (hits.length < 3 || !h) throw new Error('sanctions: ' + hits.length + ' possible matches, 3 expected');
      await rpc('sanction_decide', { p_hit: h.id, p_decision: 'false', p_reason: 'سنة الميلاد مختلفة في السجل التجاري' });""", k)
    # 0385 to 0387: the department's work, reports to chosen people, a department's room, and staff that the statutory dates name. Everybody invented;
    # each step is taken by the person himself through the system's own functions (the sign-in is only named to the database)
    mx(r"""
      create function pg_temp.as_(k text) returns void language sql as $f$ select set_config('request.jwt.claim.sub', md5('demo' || k)::uuid::text, false), set_config('request.jwt.claims', '{"aal":"aal2"}', false) $f$;
      create function pg_temp.e_(n text) returns uuid language sql as $f$ select id from public.employees where company_id = '%(c)s' and emp_no = n $f$;
      do $d$
      declare c uuid := '%(c)s'; td date := public.riyadh_today(); da uuid; ds uuid; t uuid; t2 uuid; t3 uuid; t4 uuid; t5 uuid; l uuid; ch uuid; r record;
        gm uuid := (select user_id from public.members where company_id = c and role = 'owner');
      begin
        select department_id into da from public.employees where id = pg_temp.e_('1001'); select department_id into ds from public.employees where id = pg_temp.e_('1002');
        insert into public.employees(company_id, emp_no, full_name, full_name_en, job_title, job_title_en, department_id, manager_id, is_saudi, nationality, gender, hire_date, basic, housing, transport) values (c, '1101', 'هند التجريبية', 'Hind Tajribiya', 'مدير مالي', 'Finance Manager', da, pg_temp.e_('1001'), true, 'SA', 'f', td - 1300, 14000, 3500, 1000);
        insert into public.employees(company_id, emp_no, full_name, full_name_en, job_title, job_title_en, department_id, manager_id, is_saudi, nationality, gender, hire_date, basic, housing, transport)
          select c, x.no, x.ar, x.en, x.j, x.je, da, pg_temp.e_('1101'), x.sa, x.nat, x.g, td - x.days, x.b, x.h, 500 from (values ('1102', 'لمى المثالية', 'Lama Mithaliya', 'محاسب', 'Accountant', true, 'SA', 'f', 640, 6800, 1700), ('1103', 'يزيد النموذجي', 'Yazid Namudhaji', 'محاسب', 'Accountant', true, 'SA', 'm', 300, 3800, 950),
            ('1104', 'رافي كومار', 'Ravi Kumar', 'محاسب', 'Accountant', false, 'IN', 'm', 1500, 5200, 1300), ('1105', 'جون سانتوس', 'John Santos', 'محاسب', 'Accountant', false, 'PH', 'm', 900, 5400, 1350), ('1106', 'سمير الافتراضي', 'Samir Iftiradi', 'محاسب', 'Accountant', false, 'EG', 'm', 820, 5600, 1400),
            ('1107', 'أروى التوضيحية', 'Arwa Tawdihiya', 'منسق إداري', 'Administrative Coordinator', true, 'SA', 'f', 410, 5000, 1250)) x(no, ar, en, j, je, sa, nat, g, days, b, h);
        insert into public.employee_documents(company_id, employee_id, doc_type, issue_date, expiry_date) select c, e.id, 'work_permit', td - 800, case when e.emp_no = '1104' then td - 430 else td + 240 end from public.employees e
          where e.company_id = c and not e.is_saudi and (e.end_date is null or e.end_date >= td) and not exists(select 1 from public.employee_documents d where d.employee_id = e.id and d.doc_type = 'work_permit');
        insert into auth.users(id, email) select md5('demo' || k)::uuid, 'staff' || k || '@example.com' from unnest(array['1002', '1003', '1004', '1101', '1102', '1103', '1104', '1105', '1106', '1107', 'vp']) k;
        insert into public.members(company_id, user_id, role, employee_id) select c, md5('demo' || k)::uuid, case k when '1101' then 'finance' when 'vp' then 'admin' when '1002' then 'manager' when '1004' then 'storekeeper' else 'employee' end, pg_temp.e_(k) from unnest(array['1002', '1003', '1004', '1101', '1102', '1103', '1104', '1105', '1106', '1107', 'vp']) k;
        update public.departments set head_id = pg_temp.e_('1101') where id = da; update public.departments set head_id = pg_temp.e_('1002') where id = ds;
        -- tasks: of the whole department, and of people; a number to reach, or a percentage each one writes
        perform pg_temp.as_('vp');
        t := public.work_task_save(c, jsonb_build_object('title', 'تحديث أدلة إجراءات القسم', 'done', 'دليل مكتوب ومعتمد لكل إجراء', 'scope', 'dept', 'dept', da, 'period', 'month', 'target', 6, 'unit', 'دليل'));
        t2 := public.work_task_save(c, jsonb_build_object('title', 'زيارة أكبر خمسة عملاء', 'done', 'محضر لكل زيارة', 'scope', 'people', 'people', jsonb_build_array(pg_temp.e_('1001')), 'period', 'quarter', 'target', 5, 'unit', 'زيارة'));
        perform pg_temp.as_('1101');
        t3 := public.work_task_save(c, jsonb_build_object('title', 'مطابقة أرصدة البنوك', 'done', 'لا فروق مفتوحة أقدم من أسبوع', 'scope', 'people', 'people', jsonb_build_array(pg_temp.e_('1102'), pg_temp.e_('1103'), pg_temp.e_('1104')), 'period', 'date', 'due', td + 6, 'important', true));
        t4 := public.work_task_save(c, jsonb_build_object('title', 'أرشفة فواتير الموردين', 'scope', 'people', 'people', jsonb_build_array(pg_temp.e_('1105'), pg_temp.e_('1107')), 'period', 'date', 'due', td + 20, 'target', 300, 'unit', 'فاتورة'));
        perform public.work_ask_set(c, da, true);
        perform pg_temp.as_('1002'); t5 := public.work_task_save(c, jsonb_build_object('title', 'متابعة عروض الأسعار المفتوحة', 'scope', 'dept', 'dept', ds, 'period', 'month', 'target', 20, 'unit', 'عرض'));
        for r in select * from (values ('1102', t, 5, 'خمسة أدلة اعتُمدت وبقي دليل الخزينة'), ('1103', t, 4, 'أربعة أدلة جاهزة'), ('1104', t, 3, 'ثلاثة أدلة، والرابع قيد المراجعة'), ('1105', t, 6, 'كل الأدلة المطلوبة'), ('1106', t, 2, 'دليلان، وتأخرت بسبب الإقفال'), ('1107', t, 5, 'خمسة أدلة مع نماذجها'), ('1105', t4, 210, 'أرشفت فواتير تسعة أشهر'), ('1003', t5, 13, 'تواصلت مع 13 عميلا')) x(k, tk, v, n) loop
          perform pg_temp.as_(r.k); perform public.work_task_progress(r.tk, jsonb_build_object('note', r.n, 'val', r.v)); end loop;
        perform pg_temp.as_('1102'); perform public.work_task_progress(t3, '{"note":"طابقت بنكين من ثلاثة","pct":70}'); perform pg_temp.as_('1103'); perform public.work_task_progress(t3, '{"note":"طابقت الحساب الجاري","pct":50}');
        perform pg_temp.as_('1101');   -- confirmed as written, corrected with a reason; the others wait
        perform public.work_task_confirm(t, (select jsonb_agg(jsonb_build_object('e', p.employee_id, 'v', p.ver)) from public.work_task_people p where p.task_id = t and p.employee_id in (pg_temp.e_('1102'), pg_temp.e_('1103'), pg_temp.e_('1107'))));
        perform public.work_task_confirm(t, (select jsonb_agg(jsonb_build_object('e', p.employee_id, 'v', p.ver, 'pct', 80)) from public.work_task_people p where p.task_id = t and p.employee_id = pg_temp.e_('1105')), 'دليل المشتريات يحتاج اعتمادا');
        perform public.work_task_confirm(t3, (select jsonb_agg(jsonb_build_object('e', p.employee_id, 'v', p.ver)) from public.work_task_people p where p.task_id = t3 and p.employee_id = pg_temp.e_('1102')));
        -- logs in every state
        for r in select * from (values ('1102', 0, 'أقفلت يومية المبيعات وطابقت الصندوق', null, null), ('1103', 0, 'سجلت 14 فاتورة موردين', null, null), ('1107', 0, 'رتبت اجتماع الأسبوع وأرسلت جدول الأعمال', null, null), ('1104', 1, 'طابقت كشف البنك لهذا الأسبوع', 'great', 'عمل دقيق'), ('1105', 1, 'أدخلت عهدة النثرية', 'improve', 'أرفق صور الإيصالات'),
            ('1106', 2, 'جهزت تقرير المصروفات', 'redo', 'المقارنة بالشهر السابق ناقصة'), ('1102', 2, 'أعددت مذكرة التسوية', 'done', null), ('1003', 0, 'زرت ثلاثة عملاء في حي النموذج', null, null)) x(k, ago, b, m, rm) loop
          perform pg_temp.as_(r.k); l := public.work_log_save(c, jsonb_build_object('body', r.b, 'day', td - r.ago)); update public.work_logs set created_at = created_at - make_interval(days => r.ago) where id = l;
          if r.m is not null then perform pg_temp.as_('1101'); perform public.work_log_mark((select jsonb_build_array(jsonb_build_object('id', x.id, 'v', x.ver)) from public.work_logs x where x.id = l), r.m, r.rm); end if;
          if r.m = 'improve' then perform pg_temp.as_(r.k); perform public.work_log_reply(l, 'أرفقتها في ملف العهدة'); end if;
        end loop;
        -- his own page: the visitor is the general manager
        perform set_config('request.jwt.claim.sub', gm::text, false);
        perform public.work_task_progress(t, '{"note":"راجعت أربعة أدلة","val":4}'); perform public.work_task_progress(t2, '{"note":"ثلاث زيارات، والرابعة الأسبوع القادم","val":3}');
        l := public.work_log_save(c, jsonb_build_object('body', 'اجتماع مع مدير المبيعات عن خطة الربع القادم', 'day', td - 1)); perform public.work_log_save(c, '{"body":"زيارة عميل في الرياض ومراجعة عرض السعر"}');
        perform pg_temp.as_('vp'); perform public.work_log_mark((select jsonb_build_array(jsonb_build_object('id', x.id, 'v', x.ver)) from public.work_logs x where x.id = l), 'great', 'ممتاز، أرسل الخطة لبقية المديرين');
        -- all of it since last week: an employee sees the total of his department as yesterday left it
        update public.work_tasks set created_at = now() - interval '6 days' where company_id = c; update public.work_task_people set created_at = now() - interval '6 days', day_on = null, day_fig = null where company_id = c;
        update public.work_task_people set self_at = self_at - interval '2 days', ok_at = ok_at - interval '2 days' where company_id = c;
        -- who gets which reports, and when
        perform set_config('request.jwt.claim.sub', gm::text, false);
        perform public.report_to_save(c, md5('demo1101')::uuid, '{"fin":["day","month"],"sales":["week"],"purch":["week"],"stock":["month"]}'); perform public.report_to_save(c, md5('demo1002')::uuid, '{"sales":["day","week"],"cs":["week"]}'); perform public.report_to_save(c, md5('demo1004')::uuid, '{"stock":["week"],"mfg":["month"]}');
        -- the room of the department: a guest from sales, one who only reads
        perform public.chat_ensure(c);   -- the rooms by the chart
        perform pg_temp.as_('1101'); ch := public.chat_dept_open(c, da); insert into public.chat_posts(channel_id, company_id, user_id, body) values (ch, c, md5('demo1101')::uuid, 'أهلا بفريق الإدارة والمالية. إقفال الشهر يوم الخميس.');
        perform public.chat_room_set(ch, md5('demo1002')::uuid, 'guest'); perform public.chat_room_set(ch, md5('demo1106')::uuid, 'ro');
        for r in select * from (values ('1102', 'مطابقة البنوك تنتهي غدا.'), ('1002', 'أرسلت لكم كشف عمولات المبيعات.'), ('1101', 'وصل، شكرا. نراجعه في اجتماع الغد.')) x(k, b) loop perform pg_temp.as_(r.k); insert into public.chat_posts(channel_id, company_id, user_id, body) values (ch, c, md5('demo' || r.k)::uuid, r.b); end loop;
        update public.chat_channels set last_at = last_at - interval '1 hour' where company_id = c and id <> ch;   -- one transaction, one moment: the room with the talk comes first
        -- a course to finish, a paper to sign, and numbered devices: three screens that would open empty
        perform pg_temp.as_('vp'); l := public.course_save(c, null, 'حماية البيانات الشخصية في العمل', 'اجمع أقل ما تحتاجه، ولا ترسل ملفات الموظفين إلى بريد شخصي، وأبلغ عن أي تسرب فور علمك به.', null, 80, true);
        insert into public.course_questions(course_id, company_id, q, options, sort) values (l, c, 'وصلك ملف رواتب بالخطأ، ماذا تفعل؟', '["أحذفه وأبلغ المرسل","أحفظه عندي"]', 1);
        perform public.course_assign(l, array[pg_temp.e_('1001'), pg_temp.e_('1102'), pg_temp.e_('1103')], td + 14);
        perform public.sign_request_create(c, pg_temp.e_('1001'), 'policy', null, 'سياسة استخدام الأجهزة', 'أقر بأني قرأت سياسة استخدام أجهزة المنشأة وألتزم بها.');
        perform set_config('request.jwt.claim.sub', gm::text, false);
        insert into public.items(company_id, code, name, name_en, type, sale_price, track_serial) values (c, 'SCN-01', 'قارئ باركود لاسلكي', 'Wireless barcode scanner', 'stock', 650, true) returning id into t;
        update public.appr_rules set active = false where company_id = c and doc_type = 'purchase_order';   -- this one order needs no signatures here; the rules come back below
        t2 := public.po_save(c, jsonb_build_object('party', (select id from public.parties where company_id = c and kind = 'supplier' order by name limit 1), 'expected', td, 'lines', jsonb_build_array(jsonb_build_object('item', t, 'qty', 4, 'price', 410))));
        update public.purchase_orders set status = 'open' where id = t2 and status not in ('open', 'received');
        perform public.grn_post_sn(t2, jsonb_build_object('lines', jsonb_build_array(jsonb_build_object('line', (select id from public.purchase_order_lines where order_id = t2 limit 1), 'qty', 4, 'serials', jsonb_build_array('SCN-DEMO-001', 'SCN-DEMO-002', 'SCN-DEMO-003', 'SCN-DEMO-004')))));
        set constraints all immediate; update public.appr_rules set active = true where company_id = c and doc_type = 'purchase_order';
      end $d$""".replace('%(c)s', cid))
    k['work'] = o.evaluate("""async () => { const c = S.cid, t = await db.rpc('deptwork_tasks', { p_company: c, p: { state: 'all' } }), l = await db.rpc('deptwork_people', { p_company: c, p: { q: '110' } }), r = await db.rpc('chat_dept_rooms', { p_company: c });
      return { tasks: t.rows.map(x => x.id), people: l.rows.map(x => x.id), rooms: r.map(x => x.channel).filter(Boolean) }; }""")
    if len(k['work']['tasks']) < 4 or len(k['work']['people']) < 7 or not k['work']['rooms']: sys.exit('demo: the department work is not all there: %s' % k['work'])
    import demo_year; mx(demo_year.people(cid))
    # 0394 to 0396: job descriptions with a next step, an opening offered to the employees, and applicants whose CVs are read by the page's own rules
    # (all invented). What a supplier's earlier bills say is asked once for each supplier, so the bill form has its answer.
    mx("""insert into public.job_grades(company_id, code, name, min_basic, max_basic) select '%(c)s', v.* from (values ('D1', 'أخصائي', 5000, 9000), ('D2', 'مشرف', 9000, 15000)) v(a, b, x, y) where not exists(select 1 from public.job_grades g where g.company_id = '%(c)s' and g.code = v.a);
      insert into public.job_descriptions(company_id, title, title_en, department_id, grade_id) select '%(c)s', v.t, v.e, (select department_id from public.employees where company_id = '%(c)s' and emp_no = v.n), (select id from public.job_grades where company_id = '%(c)s' and code = v.g limit 1)
        from (values ('أخصائي مبيعات', 'Sales Specialist', '1003', 'D1'), ('مشرف مبيعات', 'Sales Supervisor', '1003', 'D2'), ('محاسب', 'Accountant', '1102', 'D1'), ('رئيس حسابات', 'Chief Accountant', '1102', 'D2')) v(t, e, n, g) where not exists(select 1 from public.job_descriptions j where j.company_id = '%(c)s' and j.title = v.t);
      update public.employees e set jd_id = j.id from public.job_descriptions j where e.company_id = '%(c)s' and j.company_id = e.company_id and j.title = case when e.emp_no = '1003' then 'أخصائي مبيعات' when e.emp_no in ('1102', '1103', '1104', '1105', '1106') then 'محاسب' end""".replace('%(c)s', cid))
    k['help'] = run("""const jd = Object.fromEntries((await db.get('job_descriptions', { company_id: eq(c) })).map(j => [j.title, j.id])), e = Object.fromEntries((await db.get('employees', { company_id: eq(c) })).map(x => [x.emp_no, x]));
      await rpc('career_save', { p_company: c, p_rows: [{ from_jd: jd['أخصائي مبيعات'], to_jd: jd['مشرف مبيعات'], min_months: 24, note: 'اجتياز دورة قيادة الفرق' }, { from_jd: jd['محاسب'], to_jd: jd['رئيس حسابات'], min_months: 24, note: '' }] });
      await ins('job_openings', { company_id: c, title: 'مشرف مبيعات', title_en: 'Sales Supervisor', positions: 1, department_id: e['1003'].department_id, jd_id: jd['مشرف مبيعات'], description: 'الإشراف على فريق المبيعات في المعرض.', requirements: 'خبرة سنتين في المبيعات.', status: 'open', public: true, internal: true, internal_until: d(20), internal_only_until: d(6) });
      const must = ['خدمة العملاء', 'Excel'], q = Object.assign(CVM.reqsFrom(''), { must, nice: ['CRM'], years: 1 });
      await db.upd('job_openings', { id: eq(a.job) }, { cv_reqs: q });
      for (const [n, en, ph, t] of [['لينا التجريبية', 'Lina Tajribiya', '0550000071', 'أخصائية خدمة العملاء. خبرة 4 سنوات في خدمة العملاء. إجادة Excel و CRM.'], ['مازن النموذجي', 'Mazen Namudhaji', '0550000072', 'موظف استقبال. خبرة سنتان في خدمة العملاء.'], ['وليد الافتراضي', 'Walid Iftiradi', '0550000073', 'سائق. رخصة نقل ثقيل.'], ['نورة المثالية', 'Noura Mithaliya', '0550000074', 'خدمة العملاء 3 سنوات و Excel متقدم.']]) {
        const x = await ins('candidates', { company_id: c, opening_id: a.job, full_name: n, full_name_en: en, phone: ph, stage: 'applied', source: 'demo' });
        await ins('candidate_files', { company_id: c, candidate_id: x.id, file_name: 'cv.pdf', mime: 'application/pdf', size: 9, data: 'JVBERi0xLjQK' });
        const m = CVM.analyse(t, q); await db.upd('candidates', { id: eq(x.id) }, { cv_score: m.score, cv_match: Object.assign(m, { req: q }), cv_at: new Date(Date.now() + 1000).toISOString() }); }
      const steps = await db.get('career_paths', { company_id: eq(c) }), runs = await db.get('payroll_runs', { company_id: eq(c), status: 'eq.draft' }), sups = await db.get('parties', { company_id: eq(c), kind: 'eq.supplier' });
      return { steps: steps.map(x => x.id), emps: ['1003', '1102'].map(n => e[n].id), runs: runs.map(x => x.id), sups: sups.map(x => x.id) };""", k)
    return k

with sync_playwright() as p:
    b = p.chromium.launch()
    ctx = b.new_context(viewport={'width': 1280, 'height': 800}, locale='ar-SA', device_scale_factor=2)
    ctx.add_init_script(INIT); ctx.route(re.compile(r'https://fonts\.(googleapis|gstatic)\.com/.*'), lambda r: r.abort())
    o = ctx.new_page(); errs = []; o.on('pageerror', lambda e: errs.append(str(e)))
    o.goto(BASE + '/waad-app.html?start=signup')
    o.fill('input[name=email]', 'owner@demo.test'); o.fill('input[name=password]', PW); o.fill('input[name=password2]', PW); o.check('input[name=agree]'); o.click('#ab')
    o.wait_for_selector('#cf'); o.fill('#cf input[name=name]', 'مؤسسة الريادة للتجارة'); o.fill('#cf input[name=owner_phone]', '0500000000'); o.fill('#cf input[name=city]', 'الرياض'); o.select_option('#cf select[name=size_band]', '11-50'); o.select_option('#cf select[name=industry]', 'trade'); o.check('#cf input[name=xfer]');  o.fill('#cf input[name=vat]', '300000000000003'); o.click('#cb')
    o.wait_for_selector('#ccok'); o.check('#ccok'); o.click('#mok'); o.wait_for_selector('#dlg', state='hidden')
    import urllib.request, urllib.error
    def mx(q):
        try: urllib.request.urlopen(urllib.request.Request(BASE + '/mock/exec', data=json.dumps({'q': q}).encode(), headers={'Content-Type': 'application/json'}))
        except urllib.error.HTTPError as e: sys.exit('sql: ' + e.read().decode()[:1500])
    o.evaluate("db.rpc('demo_seed', { p_company: S.cid })")
    if DEMO_OUT: sys.path.insert(0, SITE); import demo_year; mx(demo_year.books(o.evaluate('S.cid'))); o.reload(); o.wait_for_selector('#nav')
    res = o.evaluate("""async year => {   // year: the demo's twelve months are already there (demo_year.py)
      const c = S.cid, out = {};
      const items = await db.get('items', { company_id: 'eq.' + c, type: 'eq.stock' });
      const today = new Date().toISOString().slice(0, 10);
      if (!year) for (const it of items) await db.rpc('stock_adjust', { p_company: c, p_item: it.id, p_date: today, p_qty: 40, p_unit_cost: Math.round(it.sale_price * 0.6), p_reason: 'رصيد افتتاحي' });
      const cust = await db.get('parties', { company_id: 'eq.' + c, kind: 'eq.customer' });
      const all = await db.get('items', { company_id: 'eq.' + c });
      const by = Object.fromEntries(all.map(i => [i.code, i]));
      const inv = [[0, [['PRD-01', 6], ['SRV-01', 2]]], [1, [['SRV-02', 3], ['PRD-02', 10]]], [0, [['PRD-01', 4]]]];
      out.invoices = [];
      for (const [ci, lines] of inv) { try { out.invoices.push(await db.rpc('post_sales_invoice', { p_company: c, p_doc: { party: cust[ci % cust.length].id, lines: lines.map(([code, qty]) => ({ item: by[code].id, qty, price: by[code].sale_price })) } })); } catch (e) { out.invoices.push('ERR ' + e.message); } }
      const sup = await db.get('parties', { company_id: 'eq.' + c, kind: 'eq.supplier' });
      await db.upd('parties', { id: 'eq.' + sup[0].id }, { vat_no: '311111111100003' });   // a bill with VAT needs the supplier's VAT number
      out.bills = [];
      for (const [ref, lines] of [['S-2041', [['PRD-01', 15, 1300], ['PRD-02', 20, 390]]], ['S-2057', [['PRD-02', 12, 385]]]]) { try { out.bills.push(await db.rpc('post_purchase_bill', { p_company: c, p_doc: { party: sup[0].id, ref, lines: lines.map(([code, qty, price]) => ({ item: by[code].id, qty, price })) } })); } catch (e) { out.bills.push('ERR ' + e.message); } }
      // last month's payroll prepared, signed by HR and finance, approved and paid (payslips and the wage protection file ready); this month's left as a draft
      const d = new Date(), pm = d.getMonth() === 0 ? 12 : d.getMonth(), py = d.getMonth() === 0 ? d.getFullYear() - 1 : d.getFullYear();
      if (!year) try { const pr = await db.rpc('payroll_prepare', { p_company: c, p_year: py, p_month: pm }); await db.rpc('payroll_sign', { p_run: pr }); await db.rpc('payroll_sign', { p_run: pr });
        await db.rpc('payroll_approve', { p_run: pr }); await db.rpc('payroll_mark_paid', { p_run: pr, p_account: '1120' }); out.paid = pr; } catch (e) { out.paid = 'ERR ' + e.message; }
      if (!year) try { out.run = await db.rpc('payroll_prepare', { p_company: c, p_year: d.getFullYear(), p_month: d.getMonth() + 1 }); } catch (e) { out.run = 'ERR ' + e.message; }
      out.projects = (await db.get('projects', { company_id: 'eq.' + c })).map(p => p.id);
      return out; }""", bool(DEMO_OUT))
    print(json.dumps(res, ensure_ascii=False)[:600])
    # e-invoicing: link the sample company to Fatoora on the local mock only, post one invoice and mark it cleared (no ZATCA call)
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
    # accounting and audit offices (0380): the page of the company with a bookkeeper and an auditor, both invented
    if not DEMO_OUT: sys.path.insert(0, SITE); from offices_seed import offices_sql; mx(offices_sql(cid))
    shots += [('acctfirm', '#/acctfirm'), ('legal', '#/legal?t=cases'), ('lawfirms', '#/legal?t=firms'), ('gov', '#/gov'), ('it', '#/it'), ('approvals', '#/docappr?t=rules')]
    if DEMO_OUT:
        dk = demo_new_screens(o, mx, cid)
        o.reload(); o.wait_for_selector('#nav')
        skip = {'#/portal', '#/careers', '#/q', '#/co', '#/book', '#/rfqa', '#/privacy', '#/terms', '#/letter', '#/statement', '#/welcome', '#/order', '#/kiosk', '#/pp'}
        routes = sorted(set(o.evaluate("Object.keys(VIEWS)")) - skip)
        ids = o.evaluate("""async () => { const c = S.cid, one = async (t, q) => { try { return ((await db.get(t, Object.assign({ company_id: 'eq.' + c, limit: 1 }, q || {})))[0] || {}).id; } catch (e) { return null; } };
          return { emp: await one('employees', { order: 'emp_no' }), cust: await one('parties', { kind: 'eq.customer' }), inv: await one('sales_invoices'), bill: await one('purchase_bills'),
            prj: await one('projects'), run: await one('payroll_runs'), po: await one('purchase_orders'), so: await one('sales_orders'), quote: await one('quotes') }; }""")
        for k, v in ids.items():
            if not v: continue
            routes += {'emp': ['#/emp/' + v, '#/employees/' + v], 'cust': ['#/customer/' + v], 'inv': ['#/sales/' + v], 'bill': ['#/purchases/' + v], 'run': ['#/payroll/' + v],
                       'po': ['#/porders/' + v], 'so': ['#/orders/' + v], 'quote': ['#/quotes/' + v],
                       'prj': ['#/projects/' + v + '?t=' + t for t in ('over', 'plan', 'gantt', 'hours', 'team', 'changes', 'risks', 'subs', 'site', 'pdocs', 'handover')]}[k]
        # the tabs and details of the screens of 0355 to 0357, then the screens themselves again: the last answer of a call is the one a
        # visitor gets when the demo is asked something that was not recorded
        new = ['#/oee', '#/mailings', '#/fieldreps', '#/myvisits', '#/techboard', '#/trips', '#/webmon', '#/sanctions', '#/pr', '#/content', '#/paymarket', '#/scalecodes', '#/deptwork?t=in', '#/deptwork?t=tasks', '#/deptwork?t=people', '#/deptwork', '#/mywork', '#/reportto', '#/compliance?t=dates', '#/chat']
        ids2 = o.evaluate("async () => (await db.rpc('mkt_mail_home', { p_company: S.cid })).mailings.map(m => '#/mailings/' + m.id)")
        routes += ['#/doclayout/letter']   # 0358: the second designer (the invoice's one, #/fieldprivacy and #/mailholds are in VIEWS); the privacy setting stays unset here
        routes += ['#/recruit/' + dk['job'], '#/jobshare/' + dk['job']] + ids2 + ['#/trips/' + t for t in dk['trips']] + ['#/pr/' + dk['pr'][r] for r in ('r1', 'r2', 'r3', 'r4')] + ['#/trips?t=caps', '#/techboard?v=day', '#/content?v=list']
        routes += ['#/pr?t=' + t for t in ('cov', 'con', 'fol')] + ['#/fieldreps?t=' + t for t in ('plans', 'set')] + ['#/fieldreps?t=plans&e=' + e for e in (dk['gm'], dk['rep'])] + ['#/sanctions?t=' + t for t in ('parties', 'lists', 'log', 'hits&s=true', 'hits&s=false', 'hits&s=all', 'hits&s=open')]
        wk = dk['work']; routes += ['#/deptwork?t=in&s=' + x for x in ('all', 'reply')] + ['#/deptwork?t=tasks&s=waiting'] + ['#/deptwork?task=' + x for x in wk['tasks']] + ['#/deptwork/' + x for x in wk['people']] + ['#/mywork?p=' + x for x in ('week', 'quarter', 'year')] + ['#/chat?c=' + x for x in wk['rooms']]
        hp = dk['help']; routes += ['#/hirehelp?o=' + dk['job'], '#/hirehelp?o=' + dk['job'] + '&do=meet'] + ['#/careerpaths/' + x for x in hp['steps']] + ['#/mypath/' + x for x in hp['emps']] + ['#/payhelp?run=' + x for x in hp['runs']]; new += ['#/jobsin', '#/mypath', '#/careerpaths', '#/payhelp', '#/hirehelp?o=' + dk['job']]
        o.evaluate("async l => { for (const p of l) await db.rpc('bill_hint', { p_company: S.cid, p_party: p }); }", hp['sups'])
        rec = []
        for h in routes + new + ['#/home']:
            try:
                o.evaluate("""async h => { location.hash = h; const T = Date.now(), wait = ms => new Promise(r => setTimeout(r, ms)), busy = () => window.__open || Date.now() - window.__idle < 220 || /^(جاري التحميل…)?$/.test((document.querySelector('#page') || document.body).innerText.trim());
                  await wait(120); while (busy() && Date.now() - T < 9000) await wait(60); }""", h)   # an evaluate, not wait_for_function: the page's CSP refuses that one
            except Exception as e: print('  not recorded: %s · %s' % (h, str(e)[:120]))
        # the technicians' schedule suggests someone for each visit when the visit is opened
        o.evaluate("""async () => { const wait = ms => new Promise(r => setTimeout(r, ms)); location.hash = '#/techboard'; await wait(1500); const n = document.querySelectorAll('#page [data-j]').length;
          for (let i = 0; i < n; i++) { document.querySelectorAll('#page [data-j]')[i].click(); await wait(450); const d = document.getElementById('dlg'); if (d.open) d.close(); await wait(60); } location.hash = '#/home'; await wait(1200); }""")
        rec = o.evaluate("window.__rec.map(x => x.slice(0, 4))")
        refused = o.evaluate("[...new Set(window.__bad.map(x => x[4] + ' ' + x[1].slice(0, 70) + ' ' + x[3].slice(0, 120)))]")
        print('refused while recording: %d' % len(refused)); [print('  ' + x) for x in refused[:60]]
        for x in rec:   # the change log page answers up to 500 changes; the demo keeps the latest 60 (a sixth of the file otherwise)
            if x[1].startswith('/rest/v1/rpc/field_changes_page'): x[3] = json.dumps(json.loads(x[3])[:60], ensure_ascii=False, separators=(',', ':'))
        user = o.evaluate("({ id: S.session.user.id, email: 'demo@waad.example' })")
        keep = {}
        for m, path, body, txt in rec: keep.pop((m, path, body), None); keep[(m, path, body)] = txt   # the last answer of each call, in the order of the last asking
        data = {'made': __import__('datetime').date.today().isoformat(), 'cid': cid, 'user': user, 'rec': [[m, p, bd, t] for (m, p, bd), t in keep.items()]}
        os.makedirs(os.path.dirname(os.path.abspath(DEMO_OUT)), exist_ok=True)
        json.dump(data, open(DEMO_OUT, 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))
        print('demo: %d screens, %d answers, %d KB, errors: %s' % (len(routes), len(keep), os.path.getsize(DEMO_OUT) // 1024, errs[:3])); b.close(); sys.exit(0)
    if os.environ.get('ONLY'): shots = [x for x in shots if x[0] in os.environ['ONLY'].split(',')]   # ONLY=agreements regenerates just those
    o.set_viewport_size({'width': 1280, 'height': 736})   # the pictures' size on the website; the trial bar is hidden
    for lang in ('ar', 'en'):
        o.evaluate("l => localStorage.setItem('waad.lang', JSON.stringify(l))", lang); o.reload(); o.wait_for_selector('#nav')
        for name, route in shots:
            o.evaluate("h => location.hash = h", route); o.mouse.move(1279, 735); o.wait_for_timeout(1500); o.evaluate("() => { for (const i of ['subbar', 'setupg']) { const b = document.getElementById(i); if (b) b.style.display = 'none'; } }"); o.wait_for_timeout(120); o.screenshot(path=f'{OUT}/{name}-{lang}.png')
    print('errors:', errs[:3]); b.close()
from PIL import Image
for name, _ in shots:
    for lang in ('ar', 'en'):
        im = Image.open(f'{OUT}/{name}-{lang}.png').convert('RGB').resize((1280, 736), Image.LANCZOS)
        im.save(os.path.join(SITE, 'img', f'{name}-{lang}.webp'), 'WEBP', quality=80, method=6)
print('wrote site/img/*.webp')
