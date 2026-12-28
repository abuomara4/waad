# Shared settings of the ten-company trial (source me). Only this Mac, only a throwaway Postgres; nothing here talks to a live system.
export S10=${S10:-/private/tmp/claude-501/s/396221956308/scratchpad/sim10}
export ROOT=${ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/../.." && pwd)}
export LC_ALL=en_US.UTF-8 PG_BIN=${PG_BIN:-/opt/homebrew/opt/postgresql@16/bin}
export PATH=$PG_BIN:$PATH
export PGP=${PGP:-55601} HTTP=${HTTP:-54601}
export DATA=${DATA:-$S10/pg-$PGP}
export CHROME_PATH=${CHROME_PATH:-/Users/abdulazizalfawzan/Library/Caches/ms-playwright/chromium-1148/chrome-mac/Chromium.app/Contents/MacOS/Chromium}
q() { psql -X -q -h /tmp -p "$PGP" -U postgres -v ON_ERROR_STOP=1 "$@"; }
pg_up() { # $1 = off -> fast loading without safe writes; otherwise safe writes as on a real server
  [ -f "$DATA/postmaster.pid" ] && pg_ctl -D "$DATA" status >/dev/null 2>&1 && return 0
  local fs=on; [ "${1:-}" = off ] && fs=off
  pg_ctl -D "$DATA" -o "-p $PGP -k /tmp -c listen_addresses='' -c shared_buffers=${SB:-256MB} -c max_connections=80 -c fsync=$fs -c full_page_writes=$fs -c synchronous_commit=$fs -c max_wal_size=${WAL:-400MB} -c min_wal_size=80MB -c wal_recycle=off -c wal_init_zero=off -c shared_preload_libraries=pg_stat_statements -c pg_stat_statements.track=all -c pg_stat_statements.max=10000 -c deadlock_timeout=1s -c log_lock_waits=on" -l "$DATA/log" -w start >/dev/null || { tail -5 "$DATA/log"; return 1; }
}
pg_down() { [ -f "$DATA/postmaster.pid" ] && pg_ctl -D "$DATA" -m fast -w stop >/dev/null 2>&1; return 0; }
