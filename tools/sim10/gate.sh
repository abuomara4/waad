#!/usr/bin/env bash
# gate.sh up | down : the gateway on port $HTTP over the database that is running
. "$(dirname "$0")/env.sh"; F="$S10/gate-$HTTP.pid"
[ -f "$F" ] && kill "$(cat "$F")" 2>/dev/null; rm -f "$F"; [ "${1:-up}" = down ] && exit 0
nohup node "$ROOT/tools/sim10/gate.js" > "$S10/logs/gate-$HTTP.log" 2>&1 & echo $! > "$F"
for i in $(seq 40); do curl -s -o /dev/null "http://127.0.0.1:$HTTP/sim/stats" && exit 0; sleep .25; done; tail -5 "$S10/logs/gate-$HTTP.log"; exit 1
