#!/usr/bin/env python3
"""The reports against the ledger and against each other: statements, dashboard, ageing, stock, branches, cash flow, VAT account, group statements; then a VAT payment
and an end-of-service settlement written and rolled back. Usage: probe_cross.py [c060 …]  -> out/cross.json"""
import json, os, subprocess, sys, time
from decimal import Decimal as D
S10 = os.environ['S10']; PGP = os.environ.get('PGP', '55601'); Z = D(0); res = []
def sql(s):
    p = subprocess.run(['psql', '-X', '-q', '-At', '-h', '/tmp', '-p', PGP, '-U', 'postgres', '-v', 'ON_ERROR_STOP=1'], input=s, capture_output=True, text=True)
    if p.returncode: raise RuntimeError(p.stderr[:400])
    return p.stdout.strip()
def chk(co, what, a, b, tol=D('0.02')):
    a, b = D(str(a or 0)), D(str(b or 0)); ok = abs(a - b) <= tol; res.append(dict(co=co, what=what, mine=str(a), waad=str(b), ok=ok))
    if not ok: print('  DIFF', co, what, 'ledger', a, 'report', b, flush=True)
def J(own, q, pre=''): # one row {name: json}
    t = sql(f"begin; set local client_min_messages = error; set local statement_timeout = '120s'; select set_config('request.jwt.claim.sub', '{own}', true) \\g /dev/null\n{pre}\nselect jsonb_build_object({q}); rollback"); return json.loads(t.splitlines()[-1], parse_float=D, parse_int=D)
def tab(f): return f"(select coalesce(json_agg(t), '[]') from public.{f} t)"
def run(k, c, own):
    today, y0, q0, m0 = sql("select riyadh_today(), date_trunc('year', riyadh_today())::date, date_trunc('quarter', riyadh_today())::date, date_trunc('month', riyadh_today())::date").split('|')
    def gl(w, sign=1): return sign * D(sql(f"select coalesce(sum(l.debit - l.credit), 0) from journal_lines l join journal_entries j on j.id = l.entry_id join accounts a on a.company_id = l.company_id and a.code = l.account_code where l.company_id = '{c}' and {w}"))
    rev = gl(f"a.type = 'rev' and j.date between '{q0}' and '{today}'", -1); exp = gl(f"a.type = 'exp' and j.date between '{q0}' and '{today}'"); cash = gl("a.parent_code = '1100'")
    r = J(own, f"""'is', {tab(f"income_statement('{c}', '{q0}', '{today}')")}, 'bs', {tab(f"balance_sheet('{c}', '{today}')")}, 'cf', {tab(f"cash_flow('{c}', '{q0}', '{today}')")}, 'ar', {tab(f"aging('{c}', 'sales', '{today}')")}, 'ap', {tab(f"aging('{c}', 'purchase', '{today}')")},
       'an', company_analytics('{c}', '{q0}', '{today}'), 'cfi', cash_flow_indirect('{c}', '{q0}', '{today}'), 'fs', fin_statements('{c}', '{q0}', '{today}'), 'vs', {tab(f"vat_summary('{c}', '{q0}', '{today}')")}, 'vg', vat_gl_recon('{c}', '{q0}', '{today}'), 'vr', vat_return('{c}', '{q0}', '{today}')""")
    S = lambda rows, sec: sum((x['amount'] for x in rows if x['section'] == sec), Z)
    chk(k, 'income statement: revenue', rev, S(r['is'], 'revenue')); chk(k, 'income statement: net profit', rev - exp, S(r['is'], 'net_profit'))
    chk(k, 'balance sheet balances', S(r['bs'], 'asset'), S(r['bs'], 'liab') + S(r['bs'], 'equity'))
    chk(k, 'cash flow: opening + moves = closing', sum((x['amount'] for x in r['cf'] if x['section'][0] not in '9'), Z), S(r['cf'], '9close')); chk(k, 'cash flow: closing', cash, S(r['cf'], '9close')); chk(k, 'indirect cash flow: closing', cash, r['cfi']['cash_close'])
    f = r['cfi']; s = lambda n: sum((x['amount'] for x in f[n]), Z); chk(k, 'indirect cash flow adds up', f['cash_close'] - f['cash_open'], f['profit'] + f['noncash'] + s('wc') + s('investing') + s('financing') + s('provisions'))
    chk(k, 'customers by age', gl("l.account_code = '1200'"), sum((x['net'] for x in r['ar']), Z)); chk(k, 'suppliers by age', gl("l.account_code = '2100'", -1), sum((x['net'] for x in r['ap']), Z))
    e = r['an']['exec']; chk(k, 'dashboard: revenue', rev, e['revenue']); chk(k, 'dashboard: profit', rev - exp, e['profit']); chk(k, 'dashboard: cash', cash, e['cash']); chk(k, 'dashboard: stock', gl("l.account_code = '1300'"), e['inventory']); chk(k, 'dashboard: months add up', e['revenue'], sum((x['revenue'] for x in e['months']), Z))
    v = r['vs'][0] if r['vs'] else None; net = r['vr']['net']
    chk(k, 'VAT summary = return', net, v['net_vat'] if v else 0); chk(k, 'dashboard: VAT of this quarter = return', net, e['vat_cur']['net']); chk(k, 'VAT return = ledger (sales)', r['vg']['gl_out'], r['vg']['ret_out']); chk(k, 'VAT return = ledger (purchases)', r['vg']['gl_in'], r['vg']['ret_in'])
    try: J(own, f"'y', pr_year_end('{c}')"); ye = f"pr_year_end('{c}')"
    except RuntimeError: ye = 'null::jsonb'   # not in this plan
    r = J(own, f"'b', branch_sales_compare('{c}', '{q0}', '{today}'), 's', stock_aging('{c}'), 'ye', {ye}, 'h', hr_analytics_plus('{c}', extract(year from riyadh_today())::int)")
    chk(k, 'sales by branch without VAT', D(sql(f"select coalesce((select sum(subtotal) from sales_invoices where company_id = '{c}' and status = 'posted' and date between '{q0}' and '{today}'), 0)")), sum((x['net'] for x in r['b']['branches']), Z))
    chk(k, 'stock by age', gl("l.account_code = '1300'"), sum((x['value'] for x in r['s']['rows']), Z))
    if r['ye']: chk(k, 'year end: VAT so far', net, r['ye']['vat']['so_far']); chk(k, 'year end: profit so far', gl(f"a.type in ('rev', 'exp') and j.date between '{y0}' and '{today}'", -1), r['ye']['ytd'])
    # the VAT of last quarter paid today must not change this quarter's
    have = sql(f"select proname || ':' || pg_get_function_arguments(oid) from pg_proc where proname = 'post_manual_journal' and pronamespace = 'public'::regnamespace")
    if have: r = J(own, f"'d', company_analytics('{c}', '{q0}', '{today}')->'exec'->'vat_cur'->'net', 'y', ({ye})->'vat'->'so_far', 'r', vat_return('{c}', '{q0}', '{today}')->'net'", f"select post_manual_journal('{c}', '{today}', 'سداد ضريبة الربع السابق', '[{{\"a\":\"2200\",\"d\":1000,\"c\":0}},{{\"a\":\"1400\",\"d\":0,\"c\":300}},{{\"a\":\"1120\",\"d\":0,\"c\":700}}]'::jsonb) \\g /dev/null"); [chk(k, 'VAT after paying last quarter: ' + n, net, r[x]) for n, x in (('dashboard', 'd'), ('year end', 'y'), ('return', 'r')) if r[x] is not None]
if __name__ == '__main__':
    t0 = time.time()
    for l in sql("select s.k, s.id, (select user_id from members m where m.company_id = s.id and role = 'owner' limit 1) from s10.co s order by s.ix").splitlines():
        k, c, own = l.split('|')
        if sys.argv[1:] and k not in sys.argv[1:]: continue
        t = time.time(); n = len(res)
        try: run(k, c, own)
        except Exception as e:
            if 'غير مشمول' in str(e): print(k, 'has no accounting in its plan'); continue
            res.append(dict(co=k, what='stopped', mine='', waad=str(e)[:400], ok=False)); print('  STOPPED', k, str(e)[:400])
        x = res[n:]; print(k, len(x), 'checks,', sum(not r['ok'] for r in x), 'differ', round(time.time() - t, 1), 's', flush=True)
    json.dump(dict(part='cross', checks=len(res), bad=[r for r in res if not r['ok']], all=res, secs=round(time.time() - t0, 1)), open(S10 + '/out/cross.json', 'w'), ensure_ascii=False, indent=1)
