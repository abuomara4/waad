#!/usr/bin/env python3
"""Correctness: every figure is worked out again here from raw rows (punches, wages, leaves, invoice lines, stock moves), then compared with what
Waad stored or answers. Nothing here calls the function it checks. Usage: probe_money.py [c060 …]  -> out/money.json
Rates used here (their sources are in site/kb/articles.py): GOSI Saudi 9% + 0.75% unemployment, new entrants (from 2024-07-03) 9% + 0.5% a year from
July 2025; employer the same + 2%; expats 2% on the employer. Overtime Art. 107, sick leave Art. 117, end of service Art. 84-85, annual leave Art. 109."""
import calendar, collections, datetime as dt, json, os, subprocess, sys, time
from decimal import Decimal as D, ROUND_HALF_UP
S10 = os.environ['S10']; PGP = os.environ.get('PGP', '55601'); Z = D(0); C2 = D('0.01')
def r2(x): return D(x).quantize(C2, ROUND_HALF_UP)
def rows(sql):
    p = subprocess.run(['psql', '-X', '-q', '-At', '-h', '/tmp', '-p', PGP, '-U', 'postgres', '-v', 'ON_ERROR_STOP=1'], input=f"select coalesce(json_agg(t), '[]') from ({sql}) t", capture_output=True, text=True)
    if p.returncode: raise SystemExit(p.stderr[:800])
    return json.loads(p.stdout, parse_float=D, parse_int=D)
def one(sql): return next(iter(rows(sql)[0].values()))
day = dt.date.fromisoformat
def mend(d): return d.replace(day=calendar.monthrange(d.year, d.month)[1])
res = []
def chk(co, what, mine, waad, tol=Z, note=''):
    ok = abs(D(str(mine)) - D(str(waad))) <= tol; res.append(dict(co=co, what=what, mine=str(mine), waad=str(waad), ok=ok, note=note))
    if not ok: print('  DIFF', co, what, 'mine', mine, 'waad', waad, note, flush=True)
def gosi(e, basic, housing, on):
    base = min(max(basic + housing, D(1500)), D(45000))
    if not e['is_saudi']: return Z, r2(base * 2 / 100)
    new = e['gosi_new'] if e['gosi_new'] is not None else day(e['hire_date']) >= dt.date(2024, 7, 3)
    ann = D(9) + (D('0.5') * sum(on >= dt.date(y, 7, 1) for y in (2025, 2026, 2027, 2028)) if new else Z)
    return r2(base * (ann + D('0.75')) / 100), r2(base * (ann + D('0.75') + 2) / 100)
def payroll(k, cid):
    emps = {e['id']: e for e in rows(f"select id, emp_no, is_saudi, gosi_new, hire_date, end_date, basic, housing, transport, shift_id, att_exempt, branch_id from employees where company_id = '{cid}'")}
    hist = collections.defaultdict(list); al = collections.defaultdict(list); lv = collections.defaultdict(list); att = collections.defaultdict(dict); adv = collections.defaultdict(list); pen = collections.defaultdict(list); ros = {}
    for h in rows(f"select employee_id, effective_on, basic, housing, transport from salary_history where company_id = '{cid}' and wage_change order by effective_on, created_at, id"): hist[h['employee_id']].append(h)
    for a in rows(f"select employee_id, amount, start_on, end_on from employee_allowances where company_id = '{cid}'"): al[a['employee_id']].append(a)
    for q in rows(f"select employee_id, sub, from_date, to_date from requests where company_id = '{cid}' and kind = 'leave' and status = 'approved' order by from_date"): lv[q['employee_id']].append((q['sub'], day(q['from_date']), day(q['to_date'])))
    for a in rows(f"select a.employee_id, a.day, extract(epoch from a.check_in)::bigint i, extract(epoch from a.check_out)::bigint o, a.shift_id, a.ot_min from attendance a where a.company_id = '{cid}'"): att[a['employee_id']][day(a['day'])] = a
    sh = {s['id']: s for s in rows(f"select id, start_time, end_time, grace_min, break_min, work_days, is_default from shifts where company_id = '{cid}'")}; dflt = [s for s in sh.values() if s['is_default']][0]
    for r in rows(f"select employee_id, day, shift_id, off from shift_roster where company_id = '{cid}'"): ros[(r['employee_id'], day(r['day']))] = r
    hol = {day(h['day']) for h in rows(f"select day from holidays where company_id = '{cid}'")}
    for a in rows(f"select id, employee_id, amount, payload->>'inst' inst from requests where company_id = '{cid}' and kind = 'advance' and status = 'approved'"): adv[a['employee_id']].append([a['id'], a['amount'], D(a['inst'])])
    for p in rows(f"select id, employee_id, fine, notified_on from penalties where company_id = '{cid}' and status = 'applied' and fine > 0 order by notified_on, created_at"): pen[p['employee_id']].append([p['id'], p['fine'], day(p['notified_on'])])
    late_on = one(f"select att_deduct_late from companies where id = '{cid}'"); astart = day(one(f"select att_start from companies where id = '{cid}'")); taken_adv = collections.Counter(); taken_pen = collections.Counter(); unp_left = collections.Counter(); sick_left = collections.Counter()
    runs = rows(f"select id, year, month, status from payroll_runs where company_id = '{cid}' and group_id is null order by year, month"); seen_prev = set()
    for run in runs:
        ms = dt.date(int(run['year']), int(run['month']), 1); me = mend(ms); lines = {l['employee_id']: l for l in rows(f"select * from payroll_lines where run_id = '{run['id']}'")}; tot = collections.Counter(); w = collections.Counter(); bad = 0
        want = {i for i, e in emps.items() if day(e['hire_date']) <= me and (e['end_date'] is None or day(e['end_date']) >= ms)}
        chk(k, f'{ms:%Y-%m} people in the payroll', len(want), len(lines), note='' if want == set(lines) else 'set differs')
        for i in want & set(lines):
            e = emps[i]; l = lines[i]; hd = day(e['hire_date']); ed = day(e['end_date']) if e['end_date'] else None
            b = h_ = t = a_ = Z; n = 0; rate = None
            for s in range(30):
                d = min(ms + dt.timedelta(s), me)
                if s == 29 and hd > d: d = me if hd <= me else d
                if hd > d or (ed and ed < d): continue
                hs = [x for x in hist[i] if day(x['effective_on']) <= d]; x = hs[-1] if hs else e
                aa = sum((y['amount'] for y in al[i] if day(y['start_on']) <= d and (y['end_on'] is None or day(y['end_on']) >= d)), Z)
                b += x['basic']; h_ += x['housing']; t += x['transport']; a_ += aa; n += 1; rate = (x['basic'], x['housing'], x['transport'], aa)
            if rate is None: rate = (e['basic'], e['housing'], e['transport'], Z)
            gross = r2(b / 30) + r2(h_ / 30) + r2(t / 30) + r2(a_ / 30); g = sum(rate); dr = g / 30
            ge, gr = gosi(e, rate[0], rate[1], me); ge, gr = r2(ge * n / 30), r2(gr * n / 30)
            last = min(me, ed or me); first = max(ms, hd)
            unpaid = sum(max(0, (min(z, last) - max(a, first)).days + 1) for s, a, z in lv[i] if s == 'unpaid')
            ab = min(gross, gross if unpaid and unpaid >= (last - first).days + 1 else r2(dr * unpaid))
            # sick leave: the 31st to the 90th day of a year at three quarters, after that nothing
            ws = None; idx = 0; sick = Z
            for s, a, z in lv[i]:
                if s != 'sick': continue
                d = a
                while d <= z:
                    if ws is None or d >= ws.replace(year=ws.year + 1): ws, idx = d, 0
                    idx += 1
                    if ms <= d <= me and idx > 30 and d not in hol: sick += dr * (D('0.25') if idx <= 90 else 1)
                    d += dt.timedelta(1)
            sick = r2(sick); absent = late = 0; ot = Z; d = max(first, astart)
            while d <= min(last, YDAY):   # a payroll counts attendance up to yesterday
                r = ros.get((i, d)); s = (sh.get(r['shift_id']) if r and not r['off'] else None) if r else sh.get(e['shift_id']) or dflt
                work = s is not None and (r is not None or (d.weekday() + 1) % 7 in [int(x) for x in s['work_days']]); p = att[i].get(d)
                onleave = any(a <= d <= z for _, a, z in lv[i])
                if work and d not in hol and p is None and not onleave: absent += 1
                if p and work and d not in hol:
                    st = int(dt.datetime.combine(d, dt.time.fromisoformat(s['start_time']), dt.timezone(dt.timedelta(hours=3))).timestamp()); lm = -(-(int(p['i']) - st) // 60)
                    if int(p['i']) > st + int(s['grace_min']) * 60: late += lm
                    et = int(dt.datetime.combine(d + dt.timedelta(1 if s['end_time'] <= s['start_time'] else 0), dt.time.fromisoformat(s['end_time']), dt.timezone(dt.timedelta(hours=3))).timestamp())
                    if p['ot_min'] > max(0, (int(p['o']) - et) // 60): bad += 1
                if p and p['ot_min']:
                    hs = [x for x in hist[i] if day(x['effective_on']) <= d]; x = hs[-1] if hs else e; aa = sum((y['amount'] for y in al[i] if day(y['start_on']) <= d), Z)
                    ot += p['ot_min'] * ((x['basic'] + x['housing'] + x['transport'] + aa) + x['basic'] / 2) / 30 / 8 / 60
                d += dt.timedelta(1)
            aabs = min(gross - ab, r2(dr * absent)); ld = r2(dr / 8 / 60 * late) if late_on else Z; ot = r2(ot)
            cap = max(Z, min(r2(dr * 5), r2(gross / 2) - ge)); pt = Z
            for p in pen[i]:
                due = p[1] - taken_pen[p[0]]
                if p[2] <= me and due > 0 and cap > 0: x = min(due, cap); taken_pen[p[0]] += x; cap -= x; pt += x
            ad = Z
            for q in adv[i]:
                left = q[1] - taken_adv[q[0]]
                if left > 0: x = min(left, r2(q[1] / q[2]), max(Z, min(r2(gross / 10), r2(gross / 2) - ge - pt))); taken_adv[q[0]] += x; ad += x
            net = gross + ot - ge - ab - aabs - ld - sick - pt - ad
            for f, m in (('gross', gross), ('gosi', ge), ('employer_gosi', gr), ('absence', ab), ('att_absence', aabs), ('late_deduction', ld), ('sick_deduction', sick), ('overtime', ot), ('penalty_fine', pt), ('advance', ad), ('net', max(net, Z))):
                tot[f] += m; w[f] += l[f]
                if abs(m - l[f]) > C2:
                    bad += 1
                    if bad <= 3: print('   line', k, f'{ms:%Y-%m}', e['emp_no'], f, 'mine', m, 'waad', l[f], flush=True)
        for f in tot: chk(k, f'{ms:%Y-%m} payroll {f}', tot[f], w[f], D('0.05') + D('0.0005') * len(lines))   # a halala on a line now and then: the same sum divided in another order
        chk(k, f'{ms:%Y-%m} payroll lines that differ', 0, bad)
        if run['status'] != 'draft':
            j = {x['a']: x['v'] for x in rows(f"select l.account_code a, sum(l.debit - l.credit) v from journal_lines l join journal_entries j on j.id = l.entry_id where j.source = 'payroll' and j.source_id = '{run['id']}' group by 1")}
            chk(k, f'{ms:%Y-%m} GOSI owed in the books', -(w['gosi'] + w['employer_gosi']), j.get('2400', Z)); chk(k, f'{ms:%Y-%m} wages owed in the books', -w['net'], j.get('2300', Z))
def rate_sums(ls):
    c = collections.Counter()
    for l in ls: c[l['vat_rate']] += r2(l['qty'] * l['unit_price'])
    return c
def books(k, cid):
    jl = rows(f"select l.account_code a, sum(l.debit) d, sum(l.credit) c from journal_lines l where l.company_id = '{cid}' group by 1"); bal = {x['a']: x['d'] - x['c'] for x in jl}
    chk(k, 'trial balance debit = credit', sum(x['d'] for x in jl), sum(x['c'] for x in jl))
    chk(k, 'entries that do not balance', 0, one(f"select count(*) n from (select entry_id from journal_lines where company_id = '{cid}' group by 1 having sum(debit) <> sum(credit)) x"))
    own = one(f"select user_id from members where company_id = '{cid}' and role = 'owner' limit 1"); as_ = lambda s: f"select ({s}) v from (select set_config('request.jwt.claim.sub', '{own}', true)) z"
    tb = rows(f"select t.* from (select set_config('request.jwt.claim.sub', '{own}', true)) z, lateral trial_balance('{cid}', riyadh_today()) t") if has('trial_balance') else None
    td = rows(f"select l.account_code a, sum(l.debit - l.credit) v from journal_lines l join journal_entries j on j.id = l.entry_id where l.company_id = '{cid}' and j.date <= riyadh_today() group by 1")   # the payroll of the running month is dated on its last day
    if tb is not None: chk(k, 'trial_balance() debit', sum((max(x['v'], Z) for x in td), Z), sum((D(x.get('debit') or 0) for x in tb), Z), note='closing balances')
    inv = rows(f"select i.id, i.date, i.total, i.vat, i.subtotal, i.status, i.party_id from sales_invoices i where i.company_id = '{cid}' and i.status = 'posted'")
    ln = collections.defaultdict(list)
    for l in rows(f"select l.invoice_id, l.qty, l.unit_price, l.vat_rate, l.vat from sales_invoice_lines l join sales_invoices i on i.id = l.invoice_id where i.company_id = '{cid}'"): ln[l['invoice_id']].append(l)
    wrong = 0; outv = Z
    for i in inv:
        by = collections.Counter()
        for l in ln[i['id']]: by[l['vat_rate']] += r2(l['qty'] * l['unit_price'])
        v = sum((r2(a * r / 100) for r, a in by.items()), Z); s = sum(by.values(), Z); outv += v
        if v != i['vat'] or s + v != i['total']: wrong += 1
    chk(k, 'invoices whose VAT or total is wrong', 0, wrong, note=f'{len(inv)} invoices')
    cn = {x['kind']: x for x in rows(f"select kind, sum(vat) vat, sum(total) total from credit_notes where company_id = '{cid}' group by 1")}; cs = cn.get('sales', dict(vat=Z, total=Z)); cp = cn.get('purchase', dict(vat=Z, total=Z))
    bl = rows(f"select coalesce(sum(vat), 0) vat, coalesce(sum(total), 0) total from purchase_bills where company_id = '{cid}' and status = 'posted'")[0]
    pay = {x['direction']: x['s'] for x in rows(f"select direction, sum(amount) s from payments where company_id = '{cid}' and coalesce(status, 'posted') = 'posted' group by 1")} if col('payments', 'status') else {x['direction']: x['s'] for x in rows(f"select direction, sum(amount) s from payments where company_id = '{cid}' group by 1")}
    if inv:
        chk(k, 'output VAT account', outv - cs['vat'], -bal.get('2200', Z)); chk(k, 'input VAT account', bl['vat'] - cp['vat'], bal.get('1400', Z))
        chk(k, 'customers account', sum((i['total'] for i in inv), Z) - cs['total'] - pay.get('in', Z), bal.get('1200', Z)); chk(k, 'suppliers account', bl['total'] - cp['total'] - pay.get('out', Z), -bal.get('2100', Z))
        # moving average worked out again from the moves in their order
        st = collections.defaultdict(lambda: [Z, Z]); off = 0; neg = 0
        for m in rows(f"select item_id, qty, value, source from stock_moves where company_id = '{cid}' order by id"):
            s = st[m['item_id']]
            if m['qty'] < 0 and m['source'] == 'sale' and s[0] > 0:
                if abs(r2(s[1] / s[0] * -m['qty']) - (-m['value'])) > C2: off += 1
            s[0] += m['qty']; s[1] += m['value']; neg += s[0] < 0
        chk(k, 'sales whose stock cost is not the average', 0, off); chk(k, 'items below zero at any moment', 0, neg); chk(k, 'stock account', sum((s[1] for s in st.values()), Z), bal.get('1300', Z))
        q0 = one(f"select date_trunc('quarter', riyadh_today())::date d"); vr = rows(f"select ({'public.vat_return'}('{cid}', '{q0}', riyadh_today()))::text v from (select set_config('request.jwt.claim.sub', '{own}', true)) z") if has('vat_return') and one("select prorettype = 'jsonb'::regtype b from pg_proc where proname = 'vat_return' limit 1") else None
        if vr:
            v = json.loads(vr[0]['v'], parse_float=D, parse_int=D); w = f"company_id = '{cid}' and date >= '{q0}'"
            cq = {x['kind']: x['v'] for x in rows(f"select kind, sum(vat) v from credit_notes where {w} group by 1")}; sv = sum((sum((r2(a * r / 100) for r, a in rate_sums(ln[i['id']]).items()), Z) for i in inv if i['date'] >= q0), Z); pv = one(f"select coalesce(sum(vat), 0) v from purchase_bills where {w} and status = 'posted'")
            chk(k, 'VAT return: tax on sales this quarter', sv - cq.get('sales', Z), v['sales']['vat']); chk(k, 'VAT return: tax on purchases', pv - cq.get('purchase', Z), v['purchases']['vat']); chk(k, 'VAT return: to pay', sv - cq.get('sales', Z) - pv + cq.get('purchase', Z), v['net'])
            chk(k, 'VAT return: sales amount', sum((i['subtotal'] for i in inv if i['date'] >= q0), Z) + sum((-x['s'] for x in rows(f"select coalesce(sum(subtotal), 0) s from credit_notes where {w} and kind = 'sales'")), Z), v['sales']['amount'] + (v['sales'].get('adj') or 0) if False else v['sales']['amount'] + v['sales']['adj'])
def yrs(a, b):   # whole calendar years, then the days left over a year of 365
    b += dt.timedelta(1); y = b.year - a.year; f = lambda n: a.replace(year=a.year + n) if not (a.month == 2 and a.day == 29) else dt.date(a.year + n, 3, 1)
    if f(y) > b: y -= 1
    return D(y) + D((b - f(y)).days) / D((f(y + 1) - f(y)).days)
def eos(k, cid):
    n = bad = 0; own = one(f"select user_id from members where company_id = '{cid}' and role = 'owner' limit 1"); on = dt.date.today()
    for reason, fr in (('employer', lambda y: D(1)), ('resign', lambda y: Z if y < 2 else D(1) / 3 if y <= 5 else D(2) / 3 if y < 10 else D(1))):
        for r in rows(f"select e.id, e.emp_no, e.hire_date, x.*, (select coalesce(sum(to_date - from_date + 1), 0) from requests q where q.employee_id = e.id and q.kind = 'leave' and q.sub = 'unpaid' and q.status = 'approved') unpaid, e.basic + e.housing + e.transport + coalesce((select sum(amount) from employee_allowances a where a.employee_id = e.id), 0) g from (select set_config('request.jwt.claim.sub', '{own}', true)) z, lateral (select * from employees where company_id = '{cid}' and end_date is null order by emp_no limit 60) e, lateral eos_for_employee(e.id, riyadh_today(), '{reason}') x"):
            n += 1; y = yrs(day(r['hire_date']), on); full = r['g'] / 2 * min(y, D(5)) + r['g'] * max(Z, y - 5); mine = full * fr(y)
            got = D(r.get('award', r.get('due_award', r.get('due', 0))) or 0)
            if abs(mine - got) > r['g'] * D('0.004') + 1:
                bad += 1
                if bad < 4: print('   eos', k, r['emp_no'], reason, 'mine', r2(mine), 'waad', got, {a: str(b) for a, b in r.items() if a not in ('id',)}, flush=True)
    chk(k, 'end of service that differs', 0, bad, note=f'{n} cases')
def leaves(k, cid):
    own = one(f"select user_id from members where company_id = '{cid}' and role = 'owner' limit 1"); got = json.loads(rows(f"select leave_balances_at('{cid}', riyadh_today())::text v from (select set_config('request.jwt.claim.sub', '{own}', true)) z")[0]['v'], parse_float=D, parse_int=D)
    e = {x['emp_no']: x for x in rows(f"select e.emp_no, e.hire_date, coalesce((select sum(days) from requests q where q.employee_id = e.id and q.kind = 'leave' and q.sub = 'annual' and q.status = 'approved'), 0) used, coalesce((select sum(to_date - from_date + 1) from requests q where q.employee_id = e.id and q.kind = 'leave' and q.sub = 'unpaid' and q.status = 'approved'), 0) unpaid from employees e where e.company_id = '{cid}' and e.end_date is null")}
    lst = got if isinstance(got, list) else got.get('rows', []); res.append(dict(co=k, what='leave_balances_at sample', mine='', waad=str({a: str(b) for a, b in (lst[0] if lst else {}).items()})[:400], ok=True, note='for reading')); td = dt.date.fromisoformat(one("select riyadh_today() d")); bad = n = tk = 0
    for r in lst:
        x = e.get(str(r.get('no')))
        if not x or r.get('accrued') is None: continue
        h = day(x['hire_date']); days = (td - h).days + 1 - int(x['unpaid']); five = (h.replace(year=h.year + 5) if not (h.month == 2 and h.day == 29) else h.replace(year=h.year + 5, day=28)); a = D((min(td, five) - h).days) * 21 / 365 + D(max(0, (td - five).days)) * 30 / 365; n += 1
        if abs(a - D(str(r['accrued']))) > D('0.6') + D(x['unpaid']) * 30 / 365: bad += 1; bad <= 3 and print('   leave', k, r['no'], 'mine', round(a, 2), 'waad', {a: str(b) for a, b in r.items()}, flush=True)
        if D(str(r['taken'])) != D(str(x['used'])) or abs(D(str(r['accrued'])) - D(str(r['taken'])) - D(str(r['balance']))) > D('0.02'): tk += 1
    chk(k, 'annual leave taken or left that differs', 0, tk, note=f'{n} people')
    chk(k, 'annual leave earned that differs', 0, bad, note=f'{n} people')
_h = {}
def has(f): _h.setdefault(f, one(f"select count(*) n from pg_proc where proname = '{f}' and pronamespace = 'public'::regnamespace") > 0); return _h[f]
def col(t, c): return one(f"select count(*) n from pg_attribute where attrelid = 'public.{t}'::regclass and attname = '{c}'") > 0
if __name__ == '__main__':
    YDAY = day(one('select riyadh_today() - 1 d')); W = json.load(open(os.path.join(S10, 'world.json')))['companies']; ks = sys.argv[1:] or [c['k'] for c in W]; t0 = time.time()
    for c in W:
        if c['k'] not in ks: continue
        t = time.time()
        for f in (payroll, books, eos, leaves): f(c['k'], c['id'])
        x = [r for r in res if r['co'] == c['k']]; print(c['k'], len(x), 'checks,', sum(not r['ok'] for r in x), 'differ', round(time.time() - t, 1), 's', flush=True)
    json.dump(dict(part='money', checks=len(res), bad=[r for r in res if not r['ok']], all=res, secs=round(time.time() - t0, 1)), open(os.path.join(S10, 'out', os.environ.get('MONEY_OUT', 'money') + '.json'), 'w'), ensure_ascii=False, indent=1)
