"""python3 app/tests/search_test.py (Playwright; after python3 app/build.py) — «a search box in every place» (0389, app/src/listfind.js).
It opens the public demo with every list made longer than it is (14 lines at least) and walks every screen of the menu:
  1. a table, a list of cards or a list of ticks with more than 8 lines has a search: the shared box or the screen's own, and the own one is typed in;
  2. a list to choose from (<select>) with more than 8 choices opens with a search;
  3. the box itself: spelling, order of words, digits, count, what stays after a redraw and on the way back, «/», paper, files, select all, phone.
A new screen needs nothing: listfind.js finds its lists. A screen that fails here either marks its list with data-lf, or gets a line in EXCEPT
with the reason. SCREENS=a,b walks only those; REPORT=file writes what was found."""
import os, shutil, subprocess, sys, time, glob, tempfile, json
from playwright.sync_api import sync_playwright
# lists that need no search, and why (address start, part of the list's place or heading, reason)
EXCEPT = [
    ('#/pos', '', 'the till: big buttons, with its own product search'),
    ('#/calendar', '', 'a month of days'),
    ('#/leavecal', '', 'a month of days'),
    ('#/home', '', 'the first page: a few lines of each kind, each opens its full list'),
    ('#/mydash', '', 'figures and drawings the person placed himself'),
    ('', ' kpi', 'headline figures'),
    ('#/dash', 'DIV.row', 'the first lines of a figure on a dashboard'),
    ('#/report', 'DIV.row', 'the first lines of a figure on a dashboard'),
    ('#/tools', 'p.small', 'links under a calculator'),
    ('', 'hbars', 'bars of a drawing'),
    ('', '.fg>', 'the fields of a form'),
    ('', 'nbg', 'the nine boxes of the talent matrix'),
    ('', 'gq', 'the questions of a quiz: all are answered'),
]
W = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..')); T = tempfile.mkdtemp(prefix='waad-search-'); PORT = int(os.environ.get('PORT', '8767'))
os.makedirs(os.path.join(T, 'chunks'))
shutil.copy(os.path.join(W, 'app/waad-demo.html'), os.path.join(T, 'index.html')); shutil.copy(os.path.join(W, 'site/demo/demo-data.json'), T)
for f in glob.glob(os.path.join(W, 'app/chunks/*.js')): shutil.copy(f, os.path.join(T, 'chunks'))
srv = subprocess.Popen([sys.executable, '-m', 'http.server', str(PORT)], cwd=T, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL); time.sleep(1)
res = []
def ok(c, n): res.append(bool(c)); print(('PASS ' if c else 'FAIL ') + n, flush=True)
# every array of records the demo answers with gets 14 lines at least (copies with their own ids)
MANY = r"""() => { const o = demoApi, N = 14; let id = 0; window.ASKED = 0;
 const grow = a => { if (!a.length || a.length >= N || typeof a[0] !== 'object' || a[0] == null || Array.isArray(a[0])) return a; const out = a.slice();
   while (out.length < N) { const c = Object.assign({}, a[out.length % a.length]); if (typeof c.id === 'string' && /-/.test(c.id)) c.id = c.id.slice(0, -6) + String(++id).padStart(6, '0'); out.push(c); } return out; };
 const deep = (v, d) => Array.isArray(v) ? grow(v.map(x => deep(x, d + 1))) : v && typeof v === 'object' && d < 4 ? Object.fromEntries(Object.entries(v).map(([k, x]) => [k, deep(x, d + 1)])) : v;
 window.demoApi = async (p, m, b) => { window.ASKED++; const r = await o(p, m, b); return /^\/auth|companies|company_subscriptions|memberships|company_members|my_perms|platform_settings|limit=1(&|$)/.test(p) ? r : deep(r, 0); }; }"""
WALK = r"""async ([hs, EX]) => {
 const wait = ms => new Promise(r => setTimeout(r, ms)), vis = e => e.getClientRects().length > 0, txt = () => ((document.querySelector('#page') || {}).innerText || '').trim(), loading = t => !t || /^(جاري التحميل…|Loading…)$/.test(t), out = [];
 const place = (el, root) => { const p = []; for (let e = el; e && e !== root && p.length < 3; e = e.parentElement) p.unshift(e.tagName.toLowerCase() + (e.id ? '#' + e.id : '') + (typeof e.className === 'string' && e.className.trim() ? '.' + e.className.trim().split(/\s+/).join('.') : '')); return p.join('>'); };
 for (const h of hs) {
  const old = document.querySelector('#page').firstElementChild, T0 = Date.now(); location.hash = h; let a = '', b = null;
  while (Date.now() - T0 < 8000 && (document.querySelector('#page').firstElementChild === old && Date.now() - T0 < 600 || loading(a = txt()) || a !== b)) { b = a; await wait(35); }
  const root = document.querySelector('#page'), add = (k, n, w, s) => { const e = EX.find(([p, m]) => h.startsWith(p) && w.includes(m)); out.push({ h, k, n, w: w.slice(0, 120), s, x: e ? e[2] : '' }); };
  const boxes = [...root.querySelectorAll('input[type=search]')];
  const own = async (l, rows) => {   // the screen's own search: typed in, the lines go away or the server is asked
   const s = lfOwn(l, root); if (!s) return ''; const n0 = rows().length, asked = window.ASKED, h0 = location.hash; s.value = 'ظظظ٩٩'; s.dispatchEvent(new Event('input', { bubbles: true })); await wait(450);
   if (rows().length < n0 || window.ASKED > asked) { if (location.hash === h0 && s.isConnected) { s.value = ''; s.dispatchEvent(new Event('input', { bubbles: true })); await wait(300); } return 'own'; }
   if (s.form) { s.form.requestSubmit(); await wait(300); if (window.ASKED > asked || location.hash !== h0) return 'own'; } else { s.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true })); s.dispatchEvent(new Event('change', { bubbles: true })); await wait(300); if (window.ASKED > asked || location.hash !== h0 || rows().length < n0) return 'own'; }
   s.value = ''; return ''; };
  for (const t of [...root.querySelectorAll('table')].filter(vis)) { const rows = () => [...t.tBodies].flatMap(x => [...x.rows]).filter(r => vis(r)); const n = rows().length; if (n <= 8) continue; const tw = t.closest('.tw');
   const s = t.lfBar && t.lfBar.isConnected ? 'box' : tw && tw.dataset.tm && tw.previousElementSibling && tw.previousElementSibling.querySelector('[data-tmq]') ? 'box' : await own(t, rows); add('table', n, place(t, root) + ' ' + [...t.querySelectorAll('thead th')].map(x => x.textContent.trim()).join('|'), s); if (!t.isConnected) break; }
  root.querySelectorAll('*').forEach(p => { if (p.childElementCount < 9 || !vis(p) || p.closest('table,svg,select,datalist,nav,.pdoc,.a4')) return; const g = {};
   for (const c of p.children) { if (!vis(c)) continue; const k = c.tagName + '.' + String(c.className).trim().split(/\s+/)[0]; (g[k] = g[k] || []).push(c); }
   for (const k in g) { const a = g[k]; if (a.length < 9 || !/^(A|LABEL|LI|ARTICLE|DETAILS|BUTTON|DIV|FIELDSET)\./.test(k)) continue; const card = a.every(x => x.matches('.card,a,article,details,label,[data-lfi]') || (x.tagName === 'DIV' && x.querySelector('a,button,input[type=checkbox]'))); if (!card || a.filter(x => x.textContent.trim().length > 2).length < 9 || p.matches('.tabs,.seg,.ctabs')) continue;
    const kb = p.closest('.kanban'); let l = null; for (let e = p; e && e !== root && !l; e = e.parentElement) if (e.lfBar && e.lfBar.isConnected) l = e; add('cards', a.length, place(p, root) + '>' + k + ' ' + a[0].className, l || lfOwn(p, root) ? 'box' : ''); } });
  for (const s of root.querySelectorAll('select')) { if (s.multiple || s.options.length <= 8 || !vis(s) || s.disabled) continue; if (lfFew(s)) { out.push({ h, k: 'select', n: s.options.length, w: s.name || s.id, s: '', x: 'numbers only: the device\'s own list' }); continue; }
   s.dispatchEvent(new MouseEvent('mousedown', { bubbles: true, cancelable: true })); const q = document.querySelector('.sfp .sfq'); out.push({ h, k: 'select', n: s.options.length, w: s.name || s.id || place(s, root), s: q ? 'box' : '', x: '' }); if (SEL_OPEN) SEL_OPEN.close(); }
 }
 return out; }"""
try:
    with sync_playwright() as p:
        b = p.chromium.launch(**({'executable_path': os.environ['CHROME_PATH']} if os.environ.get('CHROME_PATH') else {})); ctx = b.new_context(viewport={'width': 1280, 'height': 860})
        ctx.route('**/*', lambda r: r.continue_() if r.request.url.startswith(('http://localhost:%d/' % PORT, 'data:', 'blob:')) else r.abort())
        pg = ctx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)[:200])); pg.on('console', lambda m: 'listfind' in m.text and errs.append(m.text[:200]))
        pg.goto('http://localhost:%d/' % PORT); pg.wait_for_selector('#nav', timeout=30000); pg.wait_for_function('typeof waadReadyOk === "undefined" || waadReadyOk'); pg.evaluate(MANY)
        # ----- the box itself, on a list written here: names, amounts, a total, ticks -----
        SAMPLE = """k => { const names = ['عبدالرحمن الأحمد', 'فاطمة الهدى', 'مؤسسة إبداع', 'سالم القحطاني', 'نورة الشهري', 'خالد العتيبي', 'هُدى الزهراني', 'ماجد الحربي', 'ريم السبيعي', 'فهد الدوسري', 'لمى الغامدي', 'سالم الأحمد'];
          const rows = names.map((n, i) => ({ id: i + 1, n, no: 'INV-' + (1000 + i), a: 1234.5 + i * 1000 }));
          const el = document.querySelector('#page > div') || document.querySelector('#page'); el.innerHTML = '<div class="head"><h1>قائمة</h1></div><div id="smp">' + '</div>'; window.SMP = () => { document.querySelector('#smp').innerHTML = '<label><input type="checkbox" id="smpall"> all</label>' + tbl([{ t: '', h: r => `<input type="checkbox" data-smp="${r.id}">` }, { t: 'الاسم', k: 'n' }, { t: 'الرقم', k: 'no' }, { t: 'المبلغ', r: 1, h: r => money(r.a) }], rows, { foot: '<td colspan="3">المجموع</td><td>9</td>' });
            document.querySelector('#smpall').onchange = e => document.querySelectorAll('[data-smp]').forEach(x => { x.checked = e.target.checked; }); }; SMP(); }"""
        pg.evaluate("location.hash = '#/kudos'"); pg.wait_for_timeout(800); pg.evaluate(SAMPLE); q = pg.locator('#smp .lsq'); shown = lambda: pg.locator('#smp tbody tr:visible').count()
        ok(q.count() == 1 and shown() == 12, 'box: a list of 12 lines gets one search box, a table of its own total')
        got = []
        for t, n in (('الاحمد عبد الرحمن', 1), ('الهدي', 1), ('هدى', 2), ('ابداع', 1), ('سالم', 2), ('الأحمد سالم', 1), ('inv-١٠٠٣', 1), ('3234', 1), ('3,234.50', 1), ('لا أحد', 0), ('', 12)):
            q.fill(t); got.append((t, shown(), n))
        ok(all(a == n for _, a, n in got), 'box: any spelling of alef, ha and ya, vowel marks, words in any order, a part of a word, any digits, amounts with or without commas %s' % [g for g in got if g[1] != g[2]])
        q.fill('سالم'); note = pg.inner_text('#smp .lfn'); ok('2' in note and '12' in note and 'المجموع لكل الصفوف' in note, 'box: says how many are shown, and that the total is of every line · ' + note)
        pg.check('#smpall'); pg.wait_for_timeout(60); n = pg.evaluate("[document.querySelectorAll('[data-smp]:checked').length, document.querySelectorAll('.lfx [data-smp]:checked').length]"); ok(n == [2, 0], 'box: «select all» ticks the lines shown only %s' % n)
        q.focus(); pg.evaluate('SMP()'); ok(pg.input_value('#smp .lsq') == 'سالم' and shown() == 2 and pg.evaluate("document.activeElement.className") == 'lsq', 'box: the text, the lines and the cursor stay when the list is drawn again')
        pr = pg.evaluate("() => { const c = document.querySelector('#smp').cloneNode(true); expandPaged(document.querySelector('#smp'), c); return [c.querySelectorAll('tbody tr').length, c.querySelectorAll('.lfb').length, (c.querySelector('.lfp') || {}).textContent || '', tableRows(document.querySelector('#smp table')).length, lfFileNote(document.querySelector('#smp'))]; }")
        ok(pr[0] == 2 and pr[1] == 0 and 'سالم' in pr[2] and '12' in pr[2] and pr[3] == 4 and 'سالم' in pr[4], 'paper and files: the lines of the search only, and they say so %s' % pr)
        q.fill(''); ok('كل الصفوف' in pg.evaluate("lfFileNote(document.querySelector('#smp'))") and pg.evaluate("tableRows(document.querySelector('#smp table')).length") == 14, 'paper and files: without a search every line, and they say so')
        pg.evaluate("document.activeElement.blur()"); pg.keyboard.press('/'); ok(pg.evaluate("document.activeElement.className") == 'lsq' and pg.input_value('#smp .lsq') == '', '«/» puts the cursor in the box')
        short = pg.evaluate("() => { const d = document.createElement('div'); d.innerHTML = tbl([{ t: 'x', k: 'x' }], Array.from({ length: 8 }, (_, i) => ({ x: i }))); document.querySelector('#smp').after(d); return new Promise(r => setTimeout(() => { r(d.querySelectorAll('.lsq').length); d.remove(); }, 50)); }"); ok(short == 0, 'box: none on a list of 8 lines')
        # ----- what is hidden and ticked, choices in the lines, a new line, a long list -----
        pg.evaluate("location.hash = '#/projects'"); pg.evaluate("new Promise((ok, no) => { let n = 0; const t = setInterval(() => { if (typeof tsPendingTable === 'function') { clearInterval(t); ok(); } else if (++n > 80) { clearInterval(t); no(new Error('projects part not loaded')); } }, 100); })"); pg.wait_for_timeout(500); pg.evaluate(SAMPLE); h = pg.evaluate("""async () => { const wait = ms => new Promise(r => setTimeout(r, ms)), smp = document.querySelector('#smp'), type = async v => { const q = document.querySelector('#smp .lsq'); q.value = v; q.dispatchEvent(new Event('input', { bubbles: true })); await wait(450); }, seen = () => [...document.querySelectorAll('#smp tbody tr')].filter(r => r.offsetParent).length, out = {};
          const nm = i => i < 2 ? 'سالم ' + i : 'موظف ' + i; let sent = null; const real = db.rpc; db.rpc = async (f, a) => { if (f === 'timesheet_review') { sent = a.p_ids; return a.p_ids.length; } return real.call(db, f, a); }; const rt = window.route;
          smp.innerHTML = tsPendingTable(Array.from({ length: 12 }, (_, i) => ({ id: 'x' + i, date: '2026-12-01', employee: nm(i), project: 'مشروع', hours: 1 }))); bindTsPending(smp); await wait(60); await type('سالم'); out.note = document.querySelector('#smp .lfn').textContent; document.querySelector('#tsok').click(); await wait(100); out.sent = sent; db.rpc = real; await wait(500);
          return out; }"""); ok(h['sent'] == ['x0', 'x1'] and '10' in h['note'] and 'لا يدخل' in h['note'], 'approve the ticked: the lines the search hid are not sent, and the box says so %s' % h)
        pg.evaluate("location.hash = '#/kudos'"); pg.wait_for_timeout(600); pg.evaluate(SAMPLE); h = pg.evaluate("""async () => { const wait = ms => new Promise(r => setTimeout(r, ms)), smp = document.querySelector('#smp'), type = async v => { const q = document.querySelector('#smp .lsq'); q.value = v; q.dispatchEvent(new Event('input', { bubbles: true })); await wait(450); }, seen = () => [...document.querySelectorAll('#smp tbody tr')].filter(r => r.offsetParent).length, out = {};
          const row = i => `<tr><td>${i}</td><td><input value="بند ${i}"></td><td><select data-nofind>${opt('a', 'محاسب', i < 2 ? 'a' : 'b')}${opt('b', 'مهندس', i < 2 ? 'a' : 'b')}</select></td></tr>`;
          smp.innerHTML = '<table><tbody>' + Array.from({ length: 12 }, (_, i) => row(i)).join('') + '</tbody></table>'; await wait(60); await type('محاسب'); out.chosen = seen();
          document.querySelector('#smp tbody').insertAdjacentHTML('beforeend', '<tr><td>12</td><td><input></td><td></td></tr>'); await wait(60); out.added = seen(); await type('محاسب '); out.again = seen();
          smp.innerHTML = tbl([{ t: 'الاسم', k: 'n' }], Array.from({ length: 400 }, (_, i) => ({ n: i < 3 ? 'سالم ' + i : 'موظف ' + i }))); await wait(60); const q = smp.querySelector('[data-tmq]'); q.value = 'سالم'; q.dispatchEvent(new Event('input', { bubbles: true })); await wait(500);
          const c = smp.cloneNode(true); expandPaged(smp, c); out.long = [smp.querySelector('.tmbar[data-tmb]').textContent, (c.querySelector('.lfp') || {}).textContent || '', c.querySelectorAll('tbody tr').length]; return out; }""")
        ok(h['chosen'] == 2, 'a choice in a line counts by what is chosen %s' % h['chosen']); ok(h['added'] == 3 and h['again'] == 2, 'a line added during a search stays in sight until the text changes %s' % [h['added'], h['again']])
        ok('400' in h['long'][0] and 'سالم' in h['long'][1] and '400' in h['long'][1] and h['long'][2] == 3, 'a long list drawn in pages: it and its paper say they are filtered %s' % h['long'])
        pg.evaluate("location.hash = '#/home'"); pg.wait_for_timeout(300)
        # ----- the way back -----
        pg.evaluate("location.hash = '#/sales'"); pg.wait_for_selector('#page .lsq'); pg.fill('#page .lsq', 'INV'); pg.locator('#page tbody tr[data-row]:visible').first.click(); pg.wait_for_function("location.hash !== '#/sales'"); pg.wait_for_timeout(500); pg.go_back(); pg.wait_for_selector('#page .lsq')
        ok(pg.input_value('#page .lsq') == 'INV', 'box: the text is there on the way back from a record'); pg.evaluate("location.hash = '#/kudos'"); pg.wait_for_timeout(300); pg.evaluate("() => { const a = document.createElement('a'); a.href = '#/sales'; document.querySelector('#nav').append(a); a.click(); }"); pg.wait_for_selector('#page .lsq'); pg.wait_for_timeout(200); ok(pg.input_value('#page .lsq') == '', 'box: opened from the menu, the list is clean')
        # ----- a list to choose from -----
        pg.evaluate("location.hash = '#/kudos'"); pg.wait_for_timeout(500); pg.evaluate(SAMPLE)
        pg.evaluate("() => { const s = document.createElement('select'); s.id = 'smpsel'; s.innerHTML = '<option value=\"\">—</option>' + Array.from({ length: 40 }, (_, i) => opt('v' + i, i === 7 ? 'مؤسسة الأمل' : 'عميل ' + i)).join(''); window.CH = []; s.onchange = () => CH.push(s.value); document.querySelector('#smp').before(s); }")
        pg.click('#smpsel'); ok(pg.locator('.sfp .sfq').count() == 1 and pg.evaluate("document.activeElement.className") == 'sfq', 'choices: a long list opens with a search'); pg.keyboard.type('امل'); ok(pg.locator('.sfp .sfi').count() == 1, 'choices: «امل» finds «الأمل»'); pg.keyboard.press('Enter')
        ok(pg.evaluate("[smpsel.value, smpsel.options.length, CH.join(), document.activeElement.id, document.querySelectorAll('.sfp').length]") == ['v7', 41, 'v7', 'smpsel', 0], 'choices: Enter chooses, the form is told once, every choice stays in the list')
        pg.keyboard.press('ArrowDown'); pg.wait_for_selector('.sfp'); pg.keyboard.press('Escape'); ok(pg.locator('.sfp').count() == 0 and pg.evaluate("smpsel.value") == 'v7', 'choices: opened and left by the keyboard'); pg.select_option('#smpsel', 'v3'); ok(pg.evaluate("smpsel.value") == 'v3', 'choices: the list is still an ordinary one')
        # ----- in a dialog -----
        pg.evaluate("""() => { modal('نافذة', '<select id="dsl">' + Array.from({ length: 20 }, (_, i) => opt(i + 'x', 'صنف ' + i)).join('') + '</select><div>' + Array.from({ length: 12 }, (_, i) => `<label class="row"><input type="checkbox" name="c${i}"> فرع ${i}</label>`).join('') + '</div>', { onOk: () => { window.SAVED = 1; } }); }"""); pg.wait_for_timeout(120)
        ok(pg.locator('#dlg .lsq').count() == 1, 'dialog: a list of ticks gets the box'); pg.fill('#dlg .lsq', 'فرع 11'); pg.press('#dlg .lsq', 'Enter'); ok(pg.locator('#dlg label:visible').count() == 1 and pg.evaluate("document.getElementById('dlg').open && !window.SAVED"), 'dialog: Enter in the box saves nothing')
        pg.click('#dsl'); g = pg.evaluate("(() => { const a = document.querySelector('.sfp').getBoundingClientRect(), b = dsl.getBoundingClientRect(); return [Math.abs(a.right - b.right) < 3 || Math.abs(a.left - b.left) < 3, a.top >= b.bottom - 1 || a.bottom <= b.top + 1, a.bottom <= innerHeight]; })()"); ok(all(g), 'dialog: the choices open beside their list %s' % g); pg.keyboard.press('Escape'); ok(pg.evaluate("document.getElementById('dlg').open"), 'dialog: Escape closes the choices, not the dialog'); pg.evaluate("document.getElementById('dlg').close()")
        # ----- every screen -----
        menu = pg.evaluate("[...new Set(navItems().filter(x => x.h).map(x => x.h))]") if not os.environ.get('SCREENS') else os.environ['SCREENS'].split(','); found = []; t0 = time.time()
        for i in range(0, len(menu), 20): found += pg.evaluate(WALK, [menu[i:i + 20], EXCEPT]); pg.evaluate("document.getElementById('dlg').open && document.getElementById('dlg').close()")
        if os.environ.get('REPORT'): json.dump(found, open(os.environ['REPORT'], 'w'), ensure_ascii=False, indent=0)
        for k, w in (('table', 'tables'), ('cards', 'lists of cards and ticks'), ('select', 'lists to choose from')):
            f = [x for x in found if x['k'] == k]; bad = [x for x in f if not x['s'] and not x['x']]
            ok((len(f) > (20 if k == 'cards' else 40) or os.environ.get('SCREENS')) and not bad, 'every screen: %d %s of more than 8 lines, all with a search (%d justified) · %s' % (len(f), w, len([x for x in f if not x['s'] and x['x']]), ' ; '.join('%s [%d] %s' % (x['h'], x['n'], x['w'][:70]) for x in bad)[:1800]))
        print('%d screens in %d s' % (len(menu), time.time() - t0))
        # ----- a phone -----
        ph = b.new_context(viewport={'width': 390, 'height': 844}, has_touch=True, is_mobile=True); ph.route('**/*', lambda r: r.continue_() if r.request.url.startswith(('http://localhost:%d/' % PORT, 'data:', 'blob:')) else r.abort()); m = ph.new_page(); m.on('pageerror', lambda e: errs.append('phone ' + str(e)[:200]))
        m.goto('http://localhost:%d/' % PORT); m.wait_for_selector('#page', timeout=30000); m.wait_for_function('typeof waadReadyOk === "undefined" || waadReadyOk'); m.evaluate(MANY); wide = []
        for h in ('#/sales', '#/requests', '#/purchases', '#/forms?d=hr', '#/crm', '#/webmon', '#/compliance'):
            m.evaluate("h => location.hash = h", h)
            try: m.wait_for_selector('#page .lsq', timeout=6000)
            except Exception: pass
            g = m.evaluate("() => { const q = document.querySelector('#page .lsq'); const r = q && q.getBoundingClientRect(); return [document.documentElement.scrollWidth <= innerWidth + 1, !!q, q ? r.left >= 0 && r.right <= innerWidth + 1 && r.height >= 36 : false]; }")
            if not all(g): wide.append((h, g))
        ok(not wide, 'phone: the box fits the screen on the lists looked at %s' % wide)
        m.evaluate("() => { const s = document.createElement('select'); s.id = 'smpsel'; s.innerHTML = Array.from({ length: 40 }, (_, i) => opt('v' + i, 'عميل ' + i)).join(''); document.querySelector('#page').prepend(s); s.scrollIntoView({ block: 'center' }); }"); m.tap('#smpsel'); m.wait_for_selector('.sfp.sfs', timeout=3000); g = m.evaluate("(() => { const r = document.querySelector('.sfp').getBoundingClientRect(); return [r.left <= 0.5, Math.abs(r.right - innerWidth) < 1, Math.abs(r.bottom - innerHeight) < 2, document.activeElement.className !== 'sfq']; })()"); m.tap('.sfp .sfi >> nth=3')
        ok(all(g) and m.evaluate("smpsel.value") == 'v3' and m.locator('.sfp').count() == 0, 'phone: a tap opens the choices at the bottom of the screen, and a tap chooses %s' % g)
        ok(not errs, 'no page errors · ' + '; '.join(sorted(set(errs)))[:600]); b.close()
finally: srv.terminate(); shutil.rmtree(T, ignore_errors=True)
print('%d passed, %d failed' % (sum(res), len(res) - sum(res))); sys.exit(0 if all(res) else 1)
