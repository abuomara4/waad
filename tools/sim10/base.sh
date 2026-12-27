#!/usr/bin/env bash
# Empty database with every migration -> snap/empty (1 to 3 minutes). Usage: base.sh
set -euo pipefail; . "$(dirname "$0")/env.sh"; pg_down
[ -d "$DATA" ] && mv "$DATA" "$DATA.old.$$" && rm -r "$DATA.old.$$"
initdb -D "$DATA" -A trust -U postgres -E UTF8 --locale=C.UTF-8 >/dev/null
pg_up off
q -f "$ROOT/supabase/tests/00_supabase_shim.sql"
for f in "$ROOT"/supabase/migrations/*.sql; do q -f "$f" >/dev/null 2>"$S10/logs/base.err" || { echo "failed: $f"; tail -5 "$S10/logs/base.err"; exit 1; }; done
q -c "alter database postgres set timezone='UTC'; create schema if not exists s10x; create extension if not exists pg_stat_statements schema s10x; alter role authenticated set statement_timeout = '8s'; alter role anon set statement_timeout = '3s'" >/dev/null
bash "$ROOT/tools/sim10/snap.sh" save empty
