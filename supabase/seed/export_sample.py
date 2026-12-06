"""Builds the public sample of a company export (site/files/waad-export-sample.zip and .json) from the demo company
(supabase/seed/demo_company.sql, made-up people and figures) in a throwaway local Postgres, through the system's own code:
company_export_data() for the JSON and exportZip() from app/src/export_lib.js for the Excel ZIP, so the sample has exactly the
shape an owner gets. Run it again after the export format changes:
  LC_ALL=en_US.UTF-8 PG_BIN=/opt/homebrew/opt/postgresql@16/bin python3 supabase/seed/export_sample.py
Needs Postgres 16 and Playwright (Chromium)."""
import base64, json, os, shutil, subprocess, tempfile
from playwright.sync_api import sync_playwright

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
BIN = os.environ.get('PG_BIN', '/opt/homebrew/opt/postgresql@16/bin')
OUT = os.path.join(ROOT, 'site', 'files')
PORT = '55498'

data = tempfile.mkdtemp()
subprocess.run([BIN + '/initdb', '-D', data, '-A', 'trust', '-U', 'postgres', '-E', 'UTF8', '--locale=en_US.UTF-8'], check=True, capture_output=True)
subprocess.run([BIN + '/pg_ctl', '-D', data, '-o', '-p %s -k /tmp' % PORT, '-l', data + '/log', '-w', 'start'], check=True, capture_output=True)
try:
    psql = [BIN + '/psql', '-h', '/tmp', '-p', PORT, '-U', 'postgres', '-d', 'postgres', '-v', 'ON_ERROR_STOP=1', '-q']
    run = lambda sql=None, f=None: subprocess.run(psql + (['-f', f] if f else ['-At', '-c', sql]), check=True, capture_output=True, text=True).stdout
    run(f=os.path.join(ROOT, 'supabase', 'tests', '00_supabase_shim.sql'))
    for m in sorted(os.listdir(os.path.join(ROOT, 'supabase', 'migrations'))):
        if m.endswith('.sql'): run(f=os.path.join(ROOT, 'supabase', 'migrations', m))
    run("insert into auth.users(id, email) values ('11111111-1111-1111-1111-111111111111', 'owner@example.com')")
    seed = open(os.path.join(ROOT, 'supabase', 'seed', 'demo_company.sql'), encoding='utf-8').read()
    seed = seed.replace("owner_email text := 'abuomara4@gmail.com'", "owner_email text := 'owner@example.com'").replace('عبدالعزيز (المدير العام)', 'خالد السبيعي')
    sf = os.path.join(data, 'seed.sql'); open(sf, 'w', encoding='utf-8').write(seed); run(f=sf)
    # what company_export returns to the owner (0102): the data without the two counters
    d = json.loads(run("select (public.company_export_data((select id from public.companies limit 1), true) - 'n_tables' - 'n_rows')::text"))
finally:
    subprocess.run([BIN + '/pg_ctl', '-D', data, '-m', 'immediate', 'stop'], capture_output=True)
    shutil.rmtree(data, ignore_errors=True)

d['exported_at'] = '2026-12-01T09:00:00+03:00'   # a fixed time, so a rerun only changes the file when the format changes
text = json.dumps(d, ensure_ascii=False, indent=1)
assert 'abuomara' not in text and 'عبدالعزيز' not in text, 'the sample must hold made-up data only'
os.makedirs(OUT, exist_ok=True)
open(os.path.join(OUT, 'waad-export-sample.json'), 'w', encoding='utf-8').write(text + '\n')

lib = open(os.path.join(ROOT, 'app', 'src', 'export_lib.js'), encoding='utf-8').read()
with sync_playwright() as pw:
    b = pw.chromium.launch(); g = b.new_page()
    g.set_content('<html dir="rtl"><body></body></html>')
    g.add_script_tag(content="let LANG = 'ar'; const tr = s => s; const toast = () => {};\n" + lib)
    b64 = g.evaluate("""async d => { const blob = await exportZip(d, 'مؤسسة الأفق التجريبية');
      const u = new Uint8Array(await blob.arrayBuffer()); let s = ''; for (let i = 0; i < u.length; i += 0x8000) s += String.fromCharCode(...u.subarray(i, i + 0x8000)); return btoa(s); }""", d)
    b.close()
open(os.path.join(OUT, 'waad-export-sample.zip'), 'wb').write(base64.b64decode(b64))
print('site/files/waad-export-sample.json + .zip:', len(d['tables']), 'tables,', sum(len(v) for v in d['tables'].values()), 'rows')
