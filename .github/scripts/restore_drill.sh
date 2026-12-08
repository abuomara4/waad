#!/usr/bin/env bash
# Restore drill: proves the latest encrypted backup can really be opened and restored (docs/BACKUP.md).
# Decrypts it, restores it into a throwaway PostgreSQL on the runner, then checks it — printing only pass / fail lines,
# never data or counts (the repository and its logs are public).
#   in : BK (folder with the downloaded waad-backup-*.enc), BACKUP_PASSPHRASE, TEST (throwaway DB URI), DB (live DB URI)
set -euo pipefail
PGBIN="${PGBIN:-}"; W=$(mktemp -d); fail=0
say() { echo "$1"; }
bad() { echo "::error::$1"; fail=1; }
f=$(ls "${BK:-bk}"/*.enc 2>/dev/null | head -1); [ -n "$f" ] || { echo "::error::no backup file found"; exit 1; }
say "backup file: $(basename "$f")"
openssl enc -d -aes-256-cbc -pbkdf2 -iter 200000 -pass env:BACKUP_PASSPHRASE -in "$f" -out "$W/b.tar.gz" || { echo "::error::cannot decrypt — wrong BACKUP_PASSPHRASE?"; exit 1; }
tar -C "$W" -xzf "$W/b.tar.gz"
for x in public.dump auth_users.jsonl README.txt; do [ -s "$W/$x" ] || bad "missing $x in the archive"; done
say "PASS decrypted and unpacked"

T="${PGBIN}psql -X -q -v ON_ERROR_STOP=1 -At -d $TEST"
$T -f supabase/tests/00_supabase_shim.sql > /dev/null
# Supabase keeps pgcrypto in the «extensions» schema and the dump's column defaults call it there (gen_random_bytes for the kiosk,
# RFQ, website-chat and file-sweep tokens); without it those tables are skipped by pg_restore
$T -c "create schema if not exists extensions" -c "create extension if not exists pgcrypto with schema extensions" > /dev/null
# sign-in accounts first (company data points at them)
$T -c "create temp table j(j jsonb)" -c "\copy j from '$W/auth_users.jsonl'" \
   -c "insert into auth.users(id, email, created_at) select (j->>'id')::uuid, j->>'email', coalesce((j->>'created_at')::timestamptz, now()) from j on conflict do nothing" > /dev/null
say "PASS sign-in accounts loaded"
"${PGBIN}pg_restore" --no-owner --no-privileges -d "$TEST" "$W/public.dump" 2> "$W/err.log" || true
n=$(grep -c '^pg_restore: error' "$W/err.log" || true)
# extensions / platform objects that exist only on Supabase are expected to fail here; real tables must not
if grep '^pg_restore: error' "$W/err.log" | grep -qiE 'create table|copy|table data|violates'; then bad "table data or a link between tables failed to restore"; grep '^pg_restore: error' "$W/err.log" | grep -iE 'create table|copy|violates' | cut -c1-160 | head -5; fi
say "restore finished ($n non-table messages, expected for Supabase-only objects)"

# every table in the dump exists, and every table that has rows in the dump got them back
want=$("${PGBIN}pg_restore" -l "$W/public.dump" | awk '/ TABLE public / {print $6}' | sort -u)
have=$($T -c "select tablename from pg_tables where schemaname = 'public' order by 1")
missing=$(comm -23 <(echo "$want") <(echo "$have") | tr '\n' ' ')
[ -z "${missing// }" ] && say "PASS all tables present" || bad "tables missing after restore: $missing"
for t in companies members employees sales_invoices journal_entries; do
  live=$("${PGBIN}psql" -X -At -d "$DB" -c "select exists(select 1 from public.$t)" 2>/dev/null || echo f)
  rest=$($T -c "select exists(select 1 from public.$t)")
  if [ "$live" = t ] && [ "$rest" != t ]; then bad "$t is empty in the restored copy"; else say "PASS $t restored"; fi
done
# the books still balance in the restored copy
ub=$($T -c "select count(*) from (select entry_id from public.journal_lines group by entry_id having sum(debit) <> sum(credit)) x")
[ "$ub" = 0 ] && say "PASS every journal entry balances" || bad "unbalanced journal entries after restore"

# REHEARSE=1 (deploy, before the live database): apply the migrations the copy does not have yet to this copy of the real
# data. A migration that fails on real rows, unbalances the books or empties a table stops the deploy before it touches
# the live database. Counts are compared here and never printed.
if [ "${REHEARSE:-}" = 1 ] && [ $fail = 0 ]; then
  cnt() { $T -c "select string_agg(relname || '=' || n, ',' order by relname) from (select c.relname, (xpath('/row/n/text()', query_to_xml(format('select count(*) as n from public.%I', c.relname), false, true, '')))[1]::text::bigint n from pg_class c join pg_namespace s on s.oid = c.relnamespace where s.nspname = 'public' and c.relkind = 'r') x"; }
  before=$(cnt); applied=0
  have_sm=$($T -c "select to_regclass('public.schema_migrations') is not null")
  for f in supabase/migrations/*.sql; do
    v=$(basename "$f" .sql)
    if [ "$have_sm" = t ] && [ "$($T -c "select count(*) from public.schema_migrations where version = '$v'")" != 0 ]; then continue; fi
    if ! $T -1 -f "$f" > "$W/m.log" 2>&1; then bad "migration $v fails on a copy of the real data"; grep -iE 'error' "$W/m.log" | sed -E 's/^psql:[^:]*:[0-9]+: //' | cut -c1-200 | head -3; break; fi
    [ "$have_sm" = t ] && $T -c "insert into public.schema_migrations(version) values ('$v')"
    applied=$((applied + 1)); say "PASS $v applies to a copy of the real data"
  done
  if [ $fail = 0 ]; then
    ub=$($T -c "select count(*) from (select entry_id from public.journal_lines group by entry_id having sum(debit) <> sum(credit)) x")
    [ "$ub" = 0 ] && say "PASS the books still balance after the new migrations" || bad "the new migrations unbalance journal entries"
    after=$(cnt)
    lost=$(python3 - "$before" "$after" <<'PY'
import sys
b = dict(x.split('=') for x in sys.argv[1].split(',') if x); a = dict(x.split('=') for x in sys.argv[2].split(',') if x)
print(' '.join(t for t, n in b.items() if int(a.get(t, 0)) < int(n)))
PY
)
    [ -z "$lost" ] && say "PASS no table lost rows ($applied new migrations)" || bad "the new migrations delete rows from: $lost"
  fi
fi
rm -rf "$W"
[ $fail = 0 ] && echo "RESTORE DRILL PASSED" || { echo "RESTORE DRILL FAILED"; exit 1; }
