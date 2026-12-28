#!/usr/bin/env python3
"""One table from the small JSON of each part (out/*.json) -> out/summary.md. A part that did not run is said so."""
import glob, json, os
O = os.environ['S10'] + '/out/'; L = lambda n: json.load(open(O + n)) if os.path.exists(O + n) else None; R = []
def row(p, d, v): R.append(f'| {p} | {d} | {v} |')
for n, t in [('money.json', 'figures')] + [(os.path.basename(f), 'figures after ' + os.path.basename(f)[17:-5]) for f in sorted(glob.glob(O + 'money-after-load-*.json'))]:
    m = L(n); row(t, f"{m['checks']} checks" if m else 'NOT RUN', f"{len(m['bad'])} differ" + ''.join(f"; {b['co']} {b['what']}: {b['mine']} / {b['waad']}" for b in m['bad'][:5]) if m else '')
m = L('iso.json')
if m: row('isolation', f"{m['calls']} calls, {m['reads']} table reads, {m['fns_answered']} of {m['fns']} functions answered at least once, {m['fns_showing_own_marked_text']} showed the company's own marked text", f"{len(m['leaks'])} to look at, {len(m['writes'])} writes across, {len(m['timeouts'])} cut")
else: row('isolation', 'NOT RUN', '')
m = L('diff.json'); row('counts with / without the others', f"{m['calls']} calls" if m else 'NOT RUN', f"{m['different']} different" if m else '')
for f in sorted(glob.glob(O + 'crawl*.json') + glob.glob(O + 'record.json')):
    if f.endswith('-calls.json'): continue
    m = json.load(open(f)); P = m['pages']; s = sorted(x['secs'] for x in P) or [0]; row(os.path.basename(f)[:-5], f"{len(P)} addresses, {sum(not x.get('moved') and not x['closed'] for x in P)} really seen ({sum(bool(x.get('moved')) for x in P)} sent elsewhere, {sum(x['closed'] for x in P)} closed to him), middle {s[len(s) // 2]} s, 95% {s[int(len(s) * .95)]} s", f"{sum(bool(x['errs']) for x in P)} with errors, {sum(bool(x['bad']) for x in P)} with refused calls, {sum(x['empty'] for x in P)} empty, {sum(bool(x['nums']) for x in P)} odd numbers, {sum(bool(x['other']) for x in P)} words of another company, {sum(x['wide'] > 0 for x in P)} too wide, {sum(bool(x['eng']) for x in P)} with English words")
for f in sorted(glob.glob(O + 'load-*.json')):
    m = json.load(open(f))
    for r in m['results']:
        if 'client' in r: row(r['name'], f"{r['client']['n']} calls, {r['calls_per_s']}/s, p50 {r['client']['p50']} p95 {r['client']['p95']} p99 {r['client']['p99']} ms; waited for a connection p95 {r['pool_wait']['p95']} ms; Mac busy {r['mac_cpu_busy']}%", f"{r['server_errors']} server errors, {sum(r['errors'].values())} refused {r.get('limit', '')}")
        elif 'races' in r: row('races', f"{len(r['races'])}", ', '.join(x['race'] for x in r['races'] if not x['ok']) or 'all right')
        elif 'failed' in r: row(r['name'], 'FAILED', r['failed'])
    row('after ' + os.path.basename(f)[:-5], f"deadlocks {m['deadlocks']}", 'books: ' + ('; '.join(str(x) for x in m['after'] if any(float(v) for k, v in x.items() if k != 'k')) or 'balance, no double number'))
m = L('slow.json'); row('calls over 2 s', f"{m['tried']} tried" if m else 'NOT RUN', f"{len(m['over'])} over, {sum(x['cut_by_limit'] for x in m['over'])} cut by the limit" if m else '')
m = L('site.json'); row('website', '; '.join(f"{v['visitors']} visitors p95 {v['p95']} ms" for v in m['visitors']) if m else 'NOT RUN', f"{sum(bool(x['errs'] or x['bad']) for x in m['pages'])} pages with errors" if m else '')
W = os.environ['S10'] + '/world.json'; old = [os.path.basename(f) for f in sorted(glob.glob(O + '*.json')) if os.path.exists(W) and os.path.getmtime(f) < os.path.getmtime(W)]
if old: R.append('| OLD RESULTS | made before the present data was built, do not use | ' + ', '.join(old) + ' |')
t = '| part | what ran | result |\n|---|---|---|\n' + '\n'.join(R) + '\n'
if (m := L('slow.json')): t += '\n| call | who | screen | ms | needs | Mac load | main cost |\n|---|---|---|---|---|---|---|\n' + '\n'.join(f"| {x['call']} | {x['who']} | {x['screen']} | {x['ms']}{' CUT' if x['cut_by_limit'] else ''} | {x['needs_ms']} | {x['mac_load']} | " + (f"{x['inside'][0]['ms']} ms in {x['inside'][0]['times']} runs: {x['inside'][0]['plan']} {x['inside'][0]['sql'][:110]}".replace('|', '/') if x['inside'] else 'in the function itself (no single statement)') + ' |' for x in m['over']) + '\n'
open(O + 'summary.md', 'w').write(t); print(t)
