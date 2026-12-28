#!/usr/bin/env bash
# snap.sh save NAME | restore NAME | up | down   (APFS clones: seconds, and only changed blocks take room)
set -euo pipefail; . "$(dirname "$0")/env.sh"
case "$1" in
 save) pg_down; N="$S10/snap/${2:?name}"; [ -d "$N" ] && rm -r "$N"; mkdir -p "$N"; cp -Rc "$DATA" "$N/pg"; ls "$ROOT"/supabase/migrations | sort > "$N/migrations.txt"; git -C "$ROOT" rev-parse HEAD > "$N/commit.txt"; for f in world.json expected.json; do [ -f "$S10/$f" ] && cp "$S10/$f" "$N/"; done; pg_up; echo "saved $2";;
 restore) N="$S10/snap/${2:?name}"; [ -d "$N/pg" ] || { echo "no snapshot $2"; ls "$S10/snap"; exit 1; }; pg_down; [ -d "$DATA" ] && rm -r "$DATA"; cp -Rc "$N/pg" "$DATA"; chmod 700 "$DATA"; for f in world.json expected.json; do [ -f "$N/$f" ] && cp "$N/$f" "$S10/"; done; pg_up "${3:-}"
   comm -13 "$N/migrations.txt" <(ls "$ROOT"/supabase/migrations | sort) | while read -r f; do echo "applying $f"; q -f "$ROOT/supabase/migrations/$f" </dev/null >/dev/null; done; echo "restored $2 on pg $PGP";;
 up) pg_up "${2:-}";; down) pg_down;;
esac
