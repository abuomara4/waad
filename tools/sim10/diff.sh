#!/usr/bin/env bash
# Counts: the answers a company gets must be the same whether the other companies exist or not. diff.sh [c060]   (two throwaway copies one after another)
set -euo pipefail; . "$(dirname "$0")/env.sh"; K=${1:-c060}; T="$ROOT/tools/sim10"
bash "$T/snap.sh" restore ten off >/dev/null; q -f "$T/iso_light.sql"
node "$T/iso.js" --co "$K" --fns --own-only --rec "$S10/out/with.rec" --out diff-with
q -v k="$K" <<'SQL'
set session_replication_role = replica;
create temp table gone as select id from s10.co where k <> :'k';
do $$ declare r record; begin for r in select c.relname t from pg_class c join pg_attribute a on a.attrelid = c.oid and a.attname = 'company_id' and not a.attisdropped where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' loop execute format('delete from public.%I where company_id in (select id from gone)', r.t); end loop;
  for i in 1..3 loop for r in select k.conrelid::regclass::text c, a.attname ca, k.confrelid::regclass::text p, b.attname pa from pg_constraint k join pg_attribute a on a.attrelid = k.conrelid and a.attnum = k.conkey[1] join pg_attribute b on b.attrelid = k.confrelid and b.attnum = k.confkey[1]
      where k.contype = 'f' and cardinality(k.conkey) = 1 and k.connamespace = 'public'::regnamespace and k.confrelid::regclass::text !~ '^auth' and not exists(select 1 from pg_attribute z where z.attrelid = k.conrelid and z.attname = 'company_id' and not z.attisdropped) loop
    execute format('delete from %s c where c.%I is not null and not exists(select 1 from %s p where p.%I = c.%I)', r.c, r.ca, r.p, r.pa, r.ca); end loop; end loop; end $$;
delete from public.companies where id in (select id from gone); analyze;
SQL
node "$T/iso.js" --co "$K" --fns --own-only --rec "$S10/out/without.rec" --out diff-without
python3 - "$S10" <<'PY'
import json, sys, re
d = sys.argv[1] + '/out/'; a, b = json.load(open(d + 'with.rec')), json.load(open(d + 'without.rec')); n = lambda s: re.sub(r'(TS|\d\d:\d\d(:\d\d)?)', 'T', s)
x = [dict(call=k, others_there=a[k][:300], alone=b.get(k, '')[:300]) for k in a if n(a[k]) != n(b.get(k, ''))]
json.dump(dict(part='diff', calls=len(a), different=len(x), list=x), open(d + 'diff.json', 'w'), ensure_ascii=False, indent=1); print('calls', len(a), 'different answers', len(x)); [print(' ', i['call'], '|', i['others_there'][:120], '|', i['alone'][:120]) for i in x[:30]]
PY
