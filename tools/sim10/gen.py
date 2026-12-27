#!/usr/bin/env python3
"""Fills the empty database with the companies. Usage: gen.py [c060 c008 …]  (default: all) ; the big ones run beside the small ones (JOBS=3)."""
import concurrent.futures as cf, json, os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import world
PGP = os.environ.get('PGP', '55601'); S10 = os.environ['S10']; HERE = os.path.dirname(os.path.abspath(__file__))
def psql(sql, f=None):
    a = ['psql', '-X', '-q', '-At', '-h', '/tmp', '-p', PGP, '-U', 'postgres', '-v', 'ON_ERROR_STOP=1'] + (['-f', f] if f else [])
    p = subprocess.run(a, input=None if f else sql, capture_output=True, text=True)
    if p.returncode: raise SystemExit('FAILED: ' + (p.stderr.strip()[:260] + ' … ' + p.stderr.strip()[-900:]) + '\n' + (sql or f)[:300])
    return p.stdout.strip()
def q(s): return "'" + s.replace("'", "''") + "'"
def steps(k):
    c = world.BY[k]; out = {}
    for name, sql in (('people', f"select s10.company({q(json.dumps(c, ensure_ascii=False))}::jsonb)"), ('time', f"select s10.time_('{k}')"), ('books', f"select s10.books('{k}')"), ('pay', f"call s10.pay('{k}')"), ('life', f"select s10.life('{k}')")):
        t = time.time(); psql("set client_min_messages = error; set synchronous_commit = off; " + sql); out[name] = round(time.time() - t, 1)
    print(k, out, flush=True); return k, out
if __name__ == '__main__':
    ks = sys.argv[1:] or [c['k'] for c in world.C]; t0 = time.time(); psql(None, os.path.join(HERE, 'lib.sql'))
    psql("""insert into auth.users(id, email, encrypted_password) values (md5('s10platform')::uuid, 'platform@s10.test', crypt('%s', gen_salt('bf', 4))) on conflict do nothing;
            insert into public.platform_admins(user_id, username, is_super) values (md5('s10platform')::uuid, 'platform', true) on conflict do nothing;
            update public.platform_settings set require_approval = false, require_admin_mfa = false;""" % world.PW)
    first = [k for k in ks if 'group_of' not in world.BY[k]]; subs = [k for k in ks if k not in first]; res = {}
    with cf.ThreadPoolExecutor(int(os.environ.get('JOBS', '3'))) as ex: res.update(ex.map(steps, first))
    for k in subs: res.update([steps(k)])
    if 'g802' in ks and 'g309' in ks: psql(open(os.path.join(HERE, 'links.sql')).read())
    t = time.time(); psql('vacuum analyze'); res['vacuum'] = round(time.time() - t, 1); res['total'] = round(time.time() - t0, 1)
    w = json.loads(psql("select json_agg(json_build_object('k', s.k, 'id', s.id, 'brand', s.brand, 'code', c.code, 'n', (s.cfg->>'n')::int, 'group_of', s.cfg->>'group_of') order by s.ix) from s10.co s join public.companies c on c.id = s.id"))
    json.dump(dict(companies=w, times=res), open(os.path.join(S10, 'world.json'), 'w'), ensure_ascii=False, indent=1); print('total', res['total'], 's; size', psql("select pg_size_pretty(pg_database_size('postgres'))"))
