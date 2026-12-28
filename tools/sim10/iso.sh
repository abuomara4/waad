#!/usr/bin/env bash
# Isolation on a throwaway copy: iso.sh [SNAPSHOT=ten] [iso.js options]   (writes out/iso.json)
set -euo pipefail; . "$(dirname "$0")/env.sh"; SN=${1:-ten}; shift || true
if [ -d "$S10/snap/$SN-iso" ]; then bash "$ROOT/tools/sim10/snap.sh" restore "$SN-iso" off; else bash "$ROOT/tools/sim10/snap.sh" restore "$SN" off; q -At -f "$ROOT/tools/sim10/iso_prep.sql" | tail -2; bash "$ROOT/tools/sim10/snap.sh" save "$SN-iso"; fi
node "$ROOT/tools/sim10/iso.js" "$@"
