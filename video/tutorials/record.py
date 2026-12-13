"""Tutorial videos: records one screen of Waad step by step on the local dev server (fresh database, sample company),
with a visible cursor, and writes the recording plus a captions file (seconds → text) for Remotion.
Usage: python record.py payroll   (needs `bash devserver/start.sh app` running on :54321)"""
import json, os, re, sys, time, shutil
from playwright.sync_api import sync_playwright

BASE = 'http://127.0.0.1:54321'; PW = 'Passw0rd!x'
IBANS = ['SA8780000000000000001000', 'SA6080000000000000001001', 'SA3380000000000000001002', 'SA0680000000000000001003', 'SA7680000000000000001004']
FIX_IBAN = 'SA4980000000000000001005'
HERE = os.path.dirname(os.path.abspath(__file__)); OUT = os.path.join(HERE, '..', 'public', 'tut')
INIT = "window.WAAD_CONFIG={url:'%s',key:'test-publishable-key'};" % BASE + r"""
// a visible cursor and a ring on every click (the recording itself has no mouse pointer)
addEventListener('DOMContentLoaded', () => {
  // the trial / subscription strip and the welcome card are not part of the lesson
  const st = document.createElement('style'); st.textContent = '#subbar,.wvcard{display:none!important}'; document.documentElement.appendChild(st);
  const c = document.createElement('div'); c.id = '__cur';
  c.style.cssText = 'position:fixed;z-index:2147483647;left:0;top:0;width:26px;height:26px;pointer-events:none;transform:translate(-4px,-3px);transition:transform .02s';
  c.innerHTML = '<svg viewBox="0 0 24 24" width="26" height="26"><path d="M4 2l15 9-7 1.6L8.6 20z" fill="#fff" stroke="#111" stroke-width="1.4" stroke-linejoin="round"/></svg>';
  document.documentElement.appendChild(c);
  addEventListener('mousemove', e => { c.style.left = e.clientX + 'px'; c.style.top = e.clientY + 'px'; }, true);
  addEventListener('mousedown', e => { const r = document.createElement('div');
    r.style.cssText = `position:fixed;z-index:2147483646;left:${e.clientX - 22}px;top:${e.clientY - 22}px;width:44px;height:44px;border-radius:50%;border:3px solid #C9B27B;pointer-events:none;opacity:1;transition:all .5s ease-out`;
    document.documentElement.appendChild(r); requestAnimationFrame(() => { r.style.transform = 'scale(1.8)'; r.style.opacity = '0'; }); setTimeout(() => r.remove(), 600); }, true);
});"""

def setup(ctx):
    """sign up the owner of a sample company and fill it with sample data (same as site/screens.py, no recording)"""
    o = ctx.new_page()
    o.goto(BASE + '/waad-app.html?start=signup')
    o.fill('input[name=email]', 'owner@demo.test'); o.fill('input[name=password]', PW); o.fill('input[name=password2]', PW); o.check('input[name=agree]'); o.click('#ab')
    o.wait_for_selector('#cf'); o.fill('#cf input[name=name]', 'مؤسسة الريادة للتجارة'); o.fill('#cf input[name=owner_phone]', '0500000000'); o.fill('#cf input[name=city]', 'الرياض')
    o.select_option('#cf select[name=size_band]', '11-50'); o.select_option('#cf select[name=industry]', 'trade'); o.check('#cf input[name=xfer]'); o.fill('#cf input[name=vat]', '300000000000003')
    o.click('#cb')
    o.wait_for_selector('#ccok'); o.check('#ccok'); o.click('#mok'); o.wait_for_selector('#dlg', state='hidden')
    o.evaluate("async () => { await db.rpc('demo_seed', { p_company: S.cid }); }")
    # valid sample IBANs (Al Rajhi code 80, mod-97 check digits) for every employee but no. 1005, so the payroll lesson can show
    # the wage-protection check catching a missing IBAN and how to fix it
    o.evaluate("""async (ibs) => { const es = await db.get('employees', { company_id: 'eq.' + S.cid, order: 'emp_no' });
      let i = 0; for (const e of es) await db.upd('employees', { id: 'eq.' + e.id }, { iban: e.emp_no === '1005' ? null : ibs[i++ % ibs.length] }); }""", IBANS)
    # two managers with their own accounts: Noura (HR manager, role hr) and Faisal (finance manager, role finance)
    o.evaluate("""async (ibs) => { const c = S.cid, d = new Date().toISOString().slice(0, 10);
      await db.ins('employees', [{ company_id: c, emp_no: '1101', full_name: 'نورة القحطاني', job_title: 'مديرة الموارد البشرية', is_saudi: true, nationality: 'SA', gender: 'f', national_id: '1098765432', hire_date: '2022-03-01', basic: 14000, housing: 3500, transport: 1000, iban: ibs[0] },
        { company_id: c, emp_no: '1102', full_name: 'فيصل العنزي', job_title: 'المدير المالي', is_saudi: true, nationality: 'SA', gender: 'm', national_id: '1087654321', hire_date: '2021-06-01', basic: 16000, housing: 4000, transport: 1000, iban: ibs[1] }]); }""", IBANS)
    # the owner's account is Abdullah's (no. 1001, the general manager), so his screens show his name and no «not linked» note
    o.evaluate("""async () => { const [e] = await db.get('employees', { company_id: 'eq.' + S.cid, emp_no: 'eq.1001' });
      await db.upd('members', { company_id: 'eq.' + S.cid, user_id: 'eq.' + S.session.user.id }, { employee_id: e.id }); }""")
    codes = {}
    for email, role, label in (('noura@demo.test', 'hr', 'نورة القحطاني (1101)'), ('faisal@demo.test', 'finance', 'فيصل العنزي (1102)')):
        o.goto(BASE + '/waad-app.html#/users'); o.reload(); o.wait_for_selector('#ni'); o.click('#ni'); o.wait_for_selector('#dlg select[name=emp]')
        opts = o.eval_on_selector_all('#dlg select[name=emp] option', 'els => els.map(e => e.textContent)')
        label = next((x for x in opts if label.split(' (')[0] in x), label)
        o.fill('#dlg input[name=email]', email); o.select_option('#dlg select[name=role]', role); o.select_option('#dlg select[name=emp]', label=label); o.click('#mok')
        o.wait_for_selector('#dlg[open] #ic'); codes[email] = o.inner_text('#ic'); o.click('#mx'); time.sleep(0.3)
    states = {'owner': ctx.storage_state()}; o.close()
    for who, email in (('hr', 'noura@demo.test'), ('fin', 'faisal@demo.test')):
        c2 = ctx.browser.new_context(viewport={'width': 1280, 'height': 720}, locale='ar-SA'); c2.add_init_script(INIT)
        c2.route(re.compile(r'https://fonts\.(googleapis|gstatic)\.com/.*'), lambda r: r.abort())
        e = c2.new_page(); e.goto(BASE + '/waad-app.html?start=signup')
        e.fill('input[name=email]', email); e.fill('input[name=password]', PW); e.fill('input[name=password2]', PW); e.check('input[name=agree]'); e.click('#ab')
        e.wait_for_selector('#jf'); e.fill('#jf input[name=code]', codes[email]); e.click('#jb'); e.wait_for_selector('#nav', state='attached'); time.sleep(1.0)
        states[who] = c2.storage_state(); c2.close()
    return states

class Rec:
    def __init__(self, page): self.p = page; self.t0 = time.time(); self.cap = []
    def say(self, text, hold=0.0):
        self.cap.append([round(time.time() - self.t0, 2), text]); time.sleep(hold)
    def move(self, sel, steps=28):
        b = self.p.locator(sel).first.bounding_box()
        self.p.mouse.move(b['x'] + b['width'] / 2, b['y'] + b['height'] / 2, steps=steps); time.sleep(0.35)
    def click(self, sel, wait=0.9):
        self.move(sel); self.p.locator(sel).first.click(); time.sleep(wait)
    def scroll(self, px, steps=12, pause=0.06):
        for _ in range(steps): self.p.mouse.wheel(0, px / steps); time.sleep(pause)

def bell(r, text):
    """open the user menu and the bell, then click the alert whose text contains `text`"""
    p = r.p
    r.click('#um', 0.8); r.click('#bell', 1.6)
    item = '#bpanel a:has-text("%s")' % text
    p.wait_for_selector(item, timeout=15000); r.move(item); time.sleep(1.2)
    return item

def pay_hr(r):
    p = r.p
    p.goto(BASE + '/waad-app.html#/payroll'); p.wait_for_selector('#np'); p.mouse.move(700, 420); time.sleep(1.2)
    r.say('نبدأ من حساب نورة، مديرة الموارد البشرية. صفحة مسير الرواتب: هنا يظهر مسير كل شهر في سطر، مع الإجمالي والصافي والحالة.', 5.0)
    r.say('يُعدّ المسير موظف الموارد البشرية، أو أي موظف يمنحه مدير الموارد صلاحية الموارد البشرية من «المستخدمون والدعوات».', 4.6)
    r.say('نبدأ مسير شهر جديد من زر «إعداد مسير شهر».', 1.2)
    r.click('#np', 1.2)
    r.say('اختر السنة والشهر وتاريخ الصرف. يحتسب النظام التأمينات والغياب وأقساط السلف تلقائيا.', 3.5)
    r.move('#mok'); p.locator('#mok').click()
    p.wait_for_selector('#sg', timeout=20000); time.sleep(1.5)
    r.say('هذا مسير الشهر: لكل موظف الأساسي والبدلات والإضافي والخصومات وحصته في التأمينات، ثم الصافي.', 4.5)
    r.scroll(520); time.sleep(1.5)
    r.say('في الأسفل المجاميع، وحصة المنشأة في التأمينات.', 3.0)
    r.scroll(-520); time.sleep(0.8)
    r.say('راجع الأسطر، ويمكن إعادة الاحتساب أو تعديل أي سطر ما دام المسير مسودة.', 3.0)
    r.say('الاعتماد على ثلاث مراحل، وكل مرحلة من حساب صاحبها، ولا يعتمد الشخص نفسه مرحلتين.', 4.0)
    r.say('المرحلة الأولى: تعتمده مديرة الموارد البشرية من حسابها.', 1.0)
    r.click('#sg', 2.4)
    r.say('تم اعتماد الموارد البشرية باسم نورة وتاريخه، وانتقل المسير إلى المالية.', 3.0)

def pay_fin(r):
    p = r.p
    p.goto(BASE + '/waad-app.html#/home'); p.wait_for_selector('#um'); p.mouse.move(700, 420); time.sleep(1.5)
    r.say('الآن من حساب فيصل، المدير المالي: وصله تنبيه في الجرس «مسير رواتب بانتظار اعتماد المالية».', 1.0)
    item = bell(r, 'اعتماد المالية'); time.sleep(1.6)
    r.say('ويمكن للمدير المالي أن يمنح أحد موظفيه صلاحية الاطلاع على مسير الرواتب ليراجعه قبله.', 1.0)
    p.locator(item).first.click(); p.wait_for_selector('#sg', timeout=15000); time.sleep(2.6)
    r.say('يراجع المسير ثم يعتمده من حسابه: المرحلة الثانية.', 1.0)
    r.click('#sg', 2.4)
    r.say('تم اعتماد المالية، وانتقل المسير للمدير العام.', 2.6)

def pay_gm(r):
    p = r.p
    p.goto(BASE + '/waad-app.html#/home'); p.wait_for_selector('#um'); p.mouse.move(700, 420); time.sleep(1.5)
    r.say('ومن حساب عبدالله، المدير العام: وصله تنبيه «مسير رواتب بانتظار اعتمادك النهائي».', 1.0)
    item = bell(r, 'اعتمادك النهائي'); time.sleep(1.4)
    p.locator(item).first.click(); p.wait_for_selector('#ap', timeout=15000); time.sleep(2.0)
    r.say('يظهر في أعلى المسير من اعتمد كل مرحلة وتاريخها. المرحلة الأخيرة: الاعتماد النهائي، فيُرحّل قيد الرواتب في الحسابات تلقائيا.', 1.6)
    r.click('#ap', 1.4)
    r.move('#mok'); p.locator('#mok').click(); p.wait_for_selector('#pd', timeout=20000); time.sleep(1.8)
    r.say('بعد الاعتماد تظهر ملفات الصرف: ملف حماية الأجور لرفعه على منصة «مدد»، وملف البنك، وتقرير التأمينات.', 1.2)
    run_url = p.url
    r.click('#wps', 1.6)
    r.say('قبل التنزيل يفحص وعد كل سطر: رقم الهوية، والآيبان ورقم التحقق فيه، ومطابقة الصافي.', 3.6)
    r.say('هنا وجد موظفا بلا آيبان. لا تنزّل الملف قبل التصحيح، فالبنك يرفض أي سطر بلا آيبان صحيح.', 4.4)
    r.click('#mx', 0.8)
    r.say('نصحح من ملف الموظف: افتح «الموظفون والمستندات» ثم اختر الموظف.', 1.0)
    p.goto(BASE + '/waad-app.html#/employees'); p.wait_for_selector('#emptbl tr[data-row]'); time.sleep(1.2)
    r.click('#emptbl tr[data-row]:has-text("1005")', 1.6)
    r.say('في قسم «التواصل والبنك» اكتب الآيبان كما في شهادة البنك، ويتعرف وعد على البنك من الآيبان تلقائيا.', 0.6)
    p.locator('#dlg input[name=iban]').scroll_into_view_if_needed(); time.sleep(0.8)
    r.click('#dlg input[name=iban]', 0.4)
    p.locator('#dlg input[name=iban]').fill(''); p.locator('#dlg input[name=iban]').press_sequentially(FIX_IBAN, delay=70); time.sleep(1.8)
    r.say('ثم احفظ.', 0.6)
    r.move('#mok'); p.locator('#mok').click(); p.wait_for_selector('#dlg', state='hidden'); time.sleep(1.2)
    r.say('نرجع إلى المسير ونفتح ملف حماية الأجور من جديد.', 0.8)
    p.goto(run_url); p.wait_for_selector('#wps'); time.sleep(1.2)
    r.click('#wps', 1.6)
    r.say('الآن كل السطور سليمة. نزّل الملف بصيغة Excel أو CSV وارفعه على منصة «مدد».', 2.4)
    with p.expect_download(timeout=15000):
        r.click('#wx', 0.3)
    time.sleep(2.0)
    r.click('#mx', 1.0)
    r.say('وبعد تحويل الرواتب، سجّل الصرف واختر الحساب الذي صُرفت منه.', 1.2)
    r.click('#pd', 1.4)
    r.move('#mok'); p.locator('#mok').click(); time.sleep(2.5)
    r.say('صار المسير «مصروفا»، وقُيد الصرف في الحسابات. وتصل قسيمة الراتب لكل موظف في حسابه.', 4.5)

# a lesson = section, title, then its parts: (account, who is shown on screen, steps)
LESSONS = {'payroll': ('الموارد البشرية', 'مسير الرواتب', [
    ('hr', 'نورة القحطاني · مديرة الموارد البشرية', pay_hr),
    ('fin', 'فيصل العنزي · المدير المالي', pay_fin),
    ('owner', 'عبدالله القحطاني · المدير العام', pay_gm)])}

if __name__ == '__main__':
    key = sys.argv[1]; section, title, parts = LESSONS[key]
    os.makedirs(OUT, exist_ok=True); vd = os.path.join(OUT, '_raw'); shutil.rmtree(vd, ignore_errors=True)
    segs = []
    with sync_playwright() as pw:
        b = pw.chromium.launch()
        ctx = b.new_context(viewport={'width': 1600, 'height': 900}, locale='ar-SA', accept_downloads=True)
        ctx.add_init_script(INIT); ctx.route(re.compile(r'https://fonts\.(googleapis|gstatic)\.com/.*'), lambda r: r.abort())
        states = setup(ctx); ctx.close()
        for i, (acct, who, fn) in enumerate(parts):
            # a smaller window (the recording is not scaled up by the browser; Remotion enlarges it), so the screen's text is large in the video
            ctx = b.new_context(viewport={'width': 1280, 'height': 720}, locale='ar-SA', accept_downloads=True,
                                record_video_dir=vd, record_video_size={'width': 1280, 'height': 720}, storage_state=states[acct])
            ctx.add_init_script(INIT); ctx.route(re.compile(r'https://fonts\.(googleapis|gstatic)\.com/.*'), lambda r: r.abort())
            page = ctx.new_page(); r = Rec(page)
            fn(r); time.sleep(1.0)
            secs = round(time.time() - r.t0, 2); vpath = page.video.path(); ctx.close()
            name = '%s-%d.webm' % (key, i + 1); shutil.move(vpath, os.path.join(OUT, name))
            segs.append({'who': who, 'video': 'tut/' + name, 'seconds': secs, 'captions': r.cap})
        b.close()
    json.dump({'section': section, 'title': title, 'parts': segs}, open(os.path.join(OUT, key + '.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
    print(key, [round(x['seconds']) for x in segs], 's,', sum(len(x['captions']) for x in segs), 'captions')
