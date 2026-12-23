#!/usr/bin/env bash
# Payroll timing for a large company (0319, «غير موجودة»): a throwaway Postgres with every migration, one company with N employees
# (default 5,000) across 5 branches and 10 departments, a month of attendance for each, then times the steps a payroll goes through:
# prepare (lines + attendance + GOSI), HR sign, finance sign, approval (journal entry), mark paid, the payslip mail list, the WPS
# index and the monthly attendance report. Not part of run.sh (it takes minutes). Usage:
#   PG_BIN=/opt/homebrew/opt/postgresql@16/bin bash supabase/tests/load/payroll_load.sh [N]
# Prints one line per step: name, seconds. Times are the database's own work (no network), as on Supabase's server side.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
N="${1:-5000}"
BIN="${PG_BIN:-$(ls -d /usr/lib/postgresql/*/bin 2>/dev/null | sort -V | tail -1)}"
DATA="$(mktemp -d)"; PORT="${PG_PORT:-55690}"; RUNAS=""
if [ "$(id -u)" = "0" ]; then chown -R postgres "$DATA"; RUNAS="runuser -u postgres --"; fi
$RUNAS "$BIN/initdb" -D "$DATA" -A trust -U postgres -E UTF8 --locale=C.UTF-8 >/dev/null 2>&1 || $RUNAS "$BIN/initdb" -D "$DATA" -A trust -U postgres -E UTF8 >/dev/null
$RUNAS "$BIN/pg_ctl" -D "$DATA" -o "-p $PORT -k /tmp" -l "$DATA/log" -w start >/dev/null
trap '$RUNAS "$BIN/pg_ctl" -D "$DATA" -m immediate stop >/dev/null; rm -rf "$DATA"' EXIT
PSQL="$BIN/psql -h /tmp -p $PORT -U postgres -d postgres -v ON_ERROR_STOP=1 -q"
$PSQL -f "$ROOT/supabase/tests/00_supabase_shim.sql" >/dev/null
for f in "$ROOT"/supabase/migrations/*.sql; do $PSQL -f "$f" >/dev/null 2>&1 || { echo "migration failed: $(basename "$f")"; exit 1; }; done
$PSQL -v n="$N" >/dev/null <<'SQL'
insert into auth.users(id, email) values ('00000000-0000-0000-0000-0000000000a1', 'owner@load'), ('00000000-0000-0000-0000-0000000000a2', 'hr@load'), ('00000000-0000-0000-0000-0000000000a3', 'fin@load');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false); set role authenticated;
select public.create_company('شركة اختبار الحمل', '300000000000003', '1010000000') as cid \gset
reset role;
insert into public.members(company_id, user_id, role) values (:'cid', '00000000-0000-0000-0000-0000000000a2', 'hr'), (:'cid', '00000000-0000-0000-0000-0000000000a3', 'finance');
update public.companies set att_enabled = true, att_start = date_trunc('month', public.riyadh_today())::date where id = :'cid';
insert into public.branches(company_id, code, name) select :'cid', 'B' || g, 'فرع ' || g from generate_series(1, 5) g;
insert into public.departments(company_id, name) select :'cid', 'قسم ' || g from generate_series(1, 10) g on conflict do nothing;
-- N employees: a GM, 50 managers under him, the rest under the managers; one in three non-Saudi; salaries 4,000–24,000
insert into public.employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, basic, housing, transport, iban, branch_id, department_id, email)
select :'cid', (100000 + g)::text, 'موظف ' || g, g % 3 <> 0, case when g % 4 = 0 then 'f' else 'm' end, 'وظيفة ' || (g % 40), date '2020-01-01' + (g % 1500),
       4000 + (g * 37) % 20000, round((4000 + (g * 37) % 20000) * 0.25), 500, 'SA' || lpad(((g::bigint * 7919) % 10000000000)::text, 22, '0'),
       (select id from public.branches where company_id = :'cid' order by code offset (g % 5) limit 1),
       (select id from public.departments where company_id = :'cid' and name like 'قسم %' order by name offset (g % 10) limit 1), 'e' || g || '@load.test'
  from generate_series(1, :n) g;
with m as (select id, row_number() over (order by emp_no) rn from public.employees where company_id = :'cid')
update public.employees e set manager_id = case when m.rn = 1 then null when m.rn <= 51 then (select id from m m2 where m2.rn = 1) else (select id from m m2 where m2.rn = 2 + (m.rn % 50)) end
  from m where m.id = e.id;
-- a punch for each working day of the month so far (Sunday–Thursday), a few late
insert into public.attendance(company_id, employee_id, day, check_in, check_out)
select :'cid', e.id, d::date, (d::date + time '08:00' + ((abs(hashtext(e.id::text || d::text)) % 40) || ' minutes')::interval) at time zone 'Asia/Riyadh',
       (d::date + time '16:30') at time zone 'Asia/Riyadh'
  from public.employees e cross join generate_series(date_trunc('month', public.riyadh_today()), public.riyadh_today() - 1, interval '1 day') d
 where e.company_id = :'cid' and extract(isodow from d) not in (5, 6);
analyze;
SQL
CID="$($PSQL -At -c "select id from public.companies where name = 'شركة اختبار الحمل'")"
t() { local name="$1" uid="$2" sql="$3"; local s e
  s=$(python3 -c 'import time;print(time.time())')
  $PSQL -At >/dev/null <<SQL
select set_config('request.jwt.claim.sub', '$uid', false); set role authenticated;
$sql
SQL
  e=$(python3 -c 'import time;print(time.time())')
  python3 -c "print('%-28s %6.1f s' % ('$name', $e - $s))"; }
HR=00000000-0000-0000-0000-0000000000a2; FIN=00000000-0000-0000-0000-0000000000a3; OWN=00000000-0000-0000-0000-0000000000a1
echo "employees: $($PSQL -At -c "select count(*) from public.employees where company_id = '$CID'"), attendance rows: $($PSQL -At -c "select count(*) from public.attendance where company_id = '$CID'")"
t "payroll_prepare" $HR "select public.payroll_prepare('$CID', extract(year from public.riyadh_today())::int, extract(month from public.riyadh_today())::int, public.riyadh_today());"
RUN="$($PSQL -At -c "select id from public.payroll_runs where company_id = '$CID'")"
echo "lines left after the first call: $($PSQL -At -c "select count(*) from public.payroll_lines where run_id = '$RUN' and calc_pending")"
# the screen then asks for the rest 400 at a time (0271: each call stays under Supabase's 8 s request limit)
left=1; calls=0; tot=0; mx=0
while [ "$left" != "0" ]; do
  s0=$(python3 -c 'import time;print(time.time())')
  left=$($PSQL -At -c "select set_config('request.jwt.claim.sub', '$HR', false); set role authenticated; select public.payroll_prepare_continue('$RUN', 400);" | tail -1)
  e0=$(python3 -c 'import time;print(time.time())'); d=$(python3 -c "print($e0 - $s0)")
  calls=$((calls + 1)); tot=$(python3 -c "print($tot + $d)"); mx=$(python3 -c "print(max($mx, $d))")
done
python3 -c "print('%-28s %6.1f s  (%d calls, longest %.1f s)' % ('payroll_prepare_continue', $tot, $calls, $mx))"
t "read all lines (HR)" $HR "select count(*) from public.payroll_lines where run_id = '$RUN';"
t "payroll_sign (HR)" $HR "select public.payroll_sign('$RUN');"
t "payroll_sign (finance)" $FIN "select public.payroll_sign('$RUN');"
t "payroll_approve (GM)" $OWN "select public.payroll_approve('$RUN');"
t "payroll_mark_paid" $OWN "select public.payroll_mark_paid('$RUN');"
t "payslip_mail_list" $HR "select jsonb_array_length(public.payslip_mail_list('$RUN')->'rows');"
t "wps_index (12 months)" $HR "select public.wps_index('$CID', 12)->>'on_time';"
t "att_month_report" $HR "select jsonb_array_length(public.att_month_report('$CID', public.riyadh_today())->'rows');"
t "leave_balances_at" $HR "select jsonb_array_length(public.leave_balances_at('$CID', public.riyadh_today()));"
echo "lines: $($PSQL -At -c "select count(*) from public.payroll_lines where run_id = '$RUN'"), net total: $($PSQL -At -c "select sum(net) from public.payroll_lines where run_id = '$RUN'")"
