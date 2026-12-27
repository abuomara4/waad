#!/usr/bin/env bash
# again.sh c060 c008 : fresh empty database, then the named companies (none = all), then a snapshot «ten» (or «small» when named)
set -euo pipefail; . "$(dirname "$0")/env.sh"
bash "$ROOT/tools/sim10/snap.sh" restore empty off >/dev/null
python3 "$ROOT/tools/sim10/gen.py" "$@"
[ -n "${SAVE:-}" ] && bash "$ROOT/tools/sim10/snap.sh" save "$SAVE" || true
