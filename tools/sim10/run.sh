#!/usr/bin/env bash
# One command for each part. run.sh PART ; parts that have their own database copy may run beside each other with other ports:  PGP=55602 HTTP=54602 run.sh iso
#   build   base + all companies + snapshot «ten»      money   independent figures        iso     isolation (fills a copy)     diff    counts with and without the others
#   record  main screens of ten companies, recorded    crawl   all routes of 802, 60, 8 (desktop, phone; admin site)          slow    calls over 2 s and what costs in them
#   load    rush, till, races, office ramp, timer jobs, month end                          site    marketing website           summary the table
#   small   the same proof on the companies of 60 and 8 only (snapshot «small»)
set -uo pipefail; . "$(dirname "$0")/env.sh"; T="$ROOT/tools/sim10"; SN=${SN:-ten}; t0=$(date +%s); mkdir -p "$S10/out" "$S10/logs"
fresh() { bash "$T/gate.sh" down; bash "$T/snap.sh" restore "$SN" >/dev/null && bash "$T/gate.sh" up; }
BIG=${BIG:-c802,c060,c008}; TENC=${TENC:-c802,c400,c309,c293,c210,c150,c100,c060,c025,c008}
case "${1:?part}" in
 build) bash "$T/base.sh" && SAVE=ten bash "$T/again.sh";;
 money) bash "$T/snap.sh" restore "$SN" >/dev/null; python3 "$T/probe_money.py";;
 iso) [ -d "$S10/snap/$SN-iso" ] && [ "$S10/snap/$SN/world.json" -nt "$S10/snap/$SN-iso/world.json" ] && rm -r "$S10/snap/$SN-iso"; bash "$T/iso.sh" "$SN" --par "${PAR:-3}" ${ISO:-};;
 diff) bash "$T/diff.sh" "${CO:-c060}";;
 record) fresh; python3 "$T/crawl.py" --co "$TENC" --routes main --record --out record;;
 crawl) fresh; python3 "$T/crawl.py" --co "$BIG" --out crawl-desktop --record --shots; python3 "$T/crawl.py" --co "$BIG" --roles owner,hr,finance,manager,employee --phone --out crawl-phone; python3 "$T/crawl.py" --admin --out crawl-admin; python3 "$T/crawl.py" --admin --phone --out crawl-admin-phone; [ -n "${CHANGED:-}" ] && python3 "$T/crawl.py" --co c400,c309,c293,c210,c150,c100,c025 --roles owner,manager,employee --routes "$CHANGED" --out crawl-changed;;
 slow) bash "$T/snap.sh" restore "$SN" >/dev/null; q -f "$T/iso_light.sql"; node "$T/iso.js" --fns --own-only --par "${PAR:-2}" --out sweep --co "$TENC" --roles owner,hr,finance,manager,employee; node "$T/slow.js";;
 load) fresh; node "$T/load.js" "${2:-all}" ${LOAD:-}; python3 "$T/probe_money.py" > "$S10/logs/money-after-load.log" 2>&1; mv "$S10/out/money.json" "$S10/out/money-after-load.json"; tail -30 "$S10/logs/money-after-load.log";;
 site) fresh; python3 "$T/website.py";;
 summary) python3 "$T/summary.py";;
 small) bash "$T/snap.sh" restore empty off >/dev/null; python3 "$T/gen.py" c060 c008 && bash "$T/snap.sh" save small; export SN=small TENC=c060,c008 BIG=c060,c008; for p in money iso record slow site; do bash "$T/run.sh" $p || echo "FAILED $p"; done;;
 *) sed -n 2,7p "$0"; exit 2;;
esac
rc=$?; bash "$T/gate.sh" down; echo "$1 finished in $(( $(date +%s) - t0 )) s, exit $rc"; exit $rc
