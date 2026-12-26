#!/usr/bin/env python3
"""The live database's first 56 migrations were pasted by hand WITHOUT their comments. A later migration that patches a function by
searching for a comment passes every test and then stops on the live database (0368, 2026-12-26). This applies every migration to two
throwaway databases, one with the comments of 0001-0056 taken out, and compares every function and policy, comments aside.
Usage: PG_BIN=... python3 supabase/tests/live_like.py      (prints counts and names only)"""
import glob, os, re, subprocess, sys, tempfile, threading
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '../..'))
BIN = os.environ.get('PG_BIN') or sorted(glob.glob('/usr/lib/postgresql/*/bin'))[-1]
BASE = int(os.environ.get('PG_PORT', '55480'))

def strip(sql):
    """Comments out, strings kept. $$ bodies are code, so their comments go too."""
    out, i, n = [], 0, len(sql)
    while i < n:
        c = sql[i]
        if c == "'":
            j = i + 1
            while j < n:
                if sql[j] == "'":
                    if sql[j + 1:j + 2] == "'": j += 2; continue
                    break
                j += 1
            out.append(sql[i:j + 1]); i = j + 1
        elif sql.startswith('--', i):
            j = sql.find('\n', i); i = n if j < 0 else j
        elif sql.startswith('/*', i):
            j = sql.find('*/', i); i = n if j < 0 else j + 2
        else: out.append(c); i += 1
    return ''.join(out)

NOTES = "regexp_replace(regexp_replace(%s,'--[^\\n]*','','g'),'\\s+','','g')"
LISTS = {
  'functions': "select p.proname||'('||pg_get_function_identity_arguments(p.oid)||') '||md5(" + NOTES % 'p.prosrc' + ")||coalesce(array_to_string(p.proconfig,','),'')"
               "||p.provolatile::text||p.prosecdef::text from pg_proc p where p.pronamespace='public'::regnamespace order by 1",
  'policies': "select tablename||' '||policyname||' '||md5(coalesce(qual,'')||coalesce(with_check,'')) from pg_policies where schemaname='public' order by 1"}

def build(k, res):
    d = tempfile.mkdtemp(); port = str(BASE + k); env = dict(os.environ, LC_ALL=os.environ.get('LC_ALL', 'C.UTF-8'))
    run = lambda *a, **kw: subprocess.run(a, env=env, capture_output=True, text=True, **kw)
    psql = [BIN + '/psql', '-h', '/tmp', '-p', port, '-U', 'postgres', '-d', 'postgres', '-q']
    try:
        run(BIN + '/initdb', '-D', d, '-A', 'trust', '-U', 'postgres', '-E', 'UTF8', '--locale=C.UTF-8', check=True)
        subprocess.run([BIN + '/pg_ctl', '-D', d, '-o', '-p %s -k /tmp -c fsync=off' % port, '-l', d + '/log', '-w', 'start'], env=env, stdout=subprocess.DEVNULL, check=True)
        for f in [ROOT + '/supabase/tests/00_supabase_shim.sql'] + sorted(glob.glob(ROOT + '/supabase/migrations/*.sql')):
            name = os.path.basename(f); sql = open(f, encoding='utf-8').read()
            if k == 0 and '0001' <= name[:4] <= '0056' and 'shim' not in name: sql = strip(sql)
            r = run(*psql, '-v', 'ON_ERROR_STOP=1', input=sql)
            if r.returncode: res[k] = '%s: %s' % (name, next((l for l in r.stderr.splitlines() if 'ERROR' in l), 'failed')[:300]); return
        res[k] = {n: run(*psql, '-Atc', q, check=True).stdout.splitlines() for n, q in LISTS.items()}
    except Exception as e: res[k] = '%s %s' % (e, getattr(e, 'stderr', '') or '')
    finally:
        subprocess.run([BIN + '/pg_ctl', '-D', d, '-m', 'immediate', 'stop'], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        subprocess.run(['rm', '-rf', d])

if __name__ == '__main__':
    if hasattr(os, 'geteuid') and os.geteuid() == 0: sys.exit('run it as an ordinary user: Postgres refuses root')
    assert strip("a -- b\n'x -- y' /* z */ $$ q -- r\n$$ 'it''s -- k'") == "a \n'x -- y'  $$ q \n$$ 'it''s -- k'"
    res = [None, None]; ts = [threading.Thread(target=build, args=(k, res)) for k in (0, 1)]
    [t.start() for t in ts]; [t.join() for t in ts]
    bad = ['%s: %s' % (n, r) for n, r in zip(('without comments', 'as in the repository'), res) if not isinstance(r, dict)]
    if not bad:
        for n in LISTS:
            diff = sorted(set(res[0][n]) ^ set(res[1][n]))
            print('%s: %d compared, %d differ' % (n, len(res[1][n]), len({x.rsplit(' ', 1)[0] for x in diff})))
            bad += ['differs: ' + x.rsplit(' ', 1)[0][:160] for x in diff[:10]]
    print('\n'.join(bad) or 'live-like: OK'); sys.exit(1 if bad else 0)
