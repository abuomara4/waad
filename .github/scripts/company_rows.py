#!/usr/bin/env python3
"""Restore ONE company from a backup (0339): read the company's rows from a database restored from the backup (a throwaway copy,
never the live one) and write a SQL file that puts back into the live database only the rows that are missing there now
(deleted by mistake): `insert … on conflict do nothing`, parents before children (foreign keys), one transaction.

  python3 .github/scripts/company_rows.py --src <restored copy URI> --company <uuid> --out restore.sql [--tables t1,t2]

Every public table with a `company_id` column is read for that company, plus the `companies` row itself. Rows that still exist in
the live database are left as they are (nothing is overwritten). Attachments kept in Storage are listed by path at the end
(the backup's files/ folder holds them). Prints counts only (the Actions logs are public). Docs: docs/BACKUP.md.
"""
import argparse, json, subprocess, sys

def q(src, sql):
    return subprocess.run(['psql', '-X', '-q', '-At', '-v', 'ON_ERROR_STOP=1', '-d', src, '-c', sql], check=True, capture_output=True, text=True).stdout

def order_tables(tables, deps):
    # parents first (a table's foreign keys point at tables restored before it); a cycle keeps the remaining order
    out, left = [], list(tables)
    while left:
        ready = [t for t in left if not (deps.get(t, set()) & set(left) - {t})]
        if not ready: ready = [left[0]]
        for t in ready: out.append(t); left.remove(t)
    return out

def main(argv=None):
    a = argparse.ArgumentParser(); a.add_argument('--src', required=True); a.add_argument('--company', required=True); a.add_argument('--out', required=True)
    a.add_argument('--tables', default=''); o = a.parse_args(argv)
    cid = o.company.strip().lower()
    if len(cid) != 36 or any(c not in '0123456789abcdef-' for c in cid): sys.exit('company id must be a UUID')
    meta = json.loads(q(o.src, """select json_build_object(
      'tables', (select json_agg(c.table_name order by c.table_name) from information_schema.columns c join information_schema.tables t using (table_schema, table_name)
                  where c.table_schema = 'public' and c.column_name = 'company_id' and t.table_type = 'BASE TABLE'),
      'deps', (select json_agg(json_build_array(cl.relname, fr.relname)) from pg_constraint k join pg_class cl on cl.oid = k.conrelid join pg_class fr on fr.oid = k.confrelid
                where k.contype = 'f' and cl.relnamespace = 'public'::regnamespace and fr.relnamespace = 'public'::regnamespace))"""))
    want = set(x.strip() for x in o.tables.split(',') if x.strip())
    tables = ['companies'] + [t for t in (meta['tables'] or []) if t != 'companies' and (not want or t in want)]
    deps = {}
    for c, p in meta['deps'] or []: deps.setdefault(c, set()).add(p)
    counts, files = {}, 0
    with open(o.out, 'w', encoding='utf-8') as f:
        f.write('-- Waad: restore of one company from a backup (rows missing now only). Review the counts, then run with: psql -1 -v ON_ERROR_STOP=1 -f <this file>\n')
        f.write("set local statement_timeout = 0;\n")
        for t in order_tables(tables, deps):
            key = 'id' if t == 'companies' else 'company_id'
            # the backup's own columns (a column added since then takes its default), never a generated one; one INSERT per row built by the
            # database itself (format %L quotes every value), so no value is ever pasted by this script
            cols = q(o.src, "select string_agg(quote_ident(column_name), ',' order by ordinal_position) from information_schema.columns where table_schema = 'public' and table_name = '%s' and is_generated = 'NEVER' and generation_expression is null" % t).strip()
            if not cols: continue
            sql = ("select format('insert into public.%%I (%s) overriding system value select %s from json_populate_record(null::public.%%I, %%L) on conflict do nothing;', '%s', '%s', row_to_json(x)::text) "
                   "from public.%s x where x.%s = '%s'") % (cols.replace('%', '%%'), cols.replace('%', '%%'), t, t, t, key, cid)
            rows = [r for r in q(o.src, sql).split('\n') if r]
            if rows:
                counts[t] = len(rows); f.write('-- %s: %d\n' % (t, len(rows))); f.write('\n'.join(rows) + '\n')
        try: files = int(q(o.src, "select count(*) from (%s) x" % ' union all '.join("select path from public.%s where company_id = '%s' and path is not null" % (t, cid)
                                        for t in json.loads(q(o.src, "select json_agg(t) from unnest(public.file_tables()) t where to_regclass('public.' || t) is not null")) or []) or 'select null::text as path where false').strip() or 0)
        except Exception: files = 0
    print('company rows read: %d tables, %d rows; stored attachments: %d' % (len(counts), sum(counts.values()), files))
    if not counts: sys.exit('no rows for this company in the backup')

if __name__ == '__main__': main()
