-- 0391: two small findings of the ten-company trial (2026-12-27).
-- 1. The late deduction is one division at the end (wage x minutes / minutes of the month). Dividing first lost a halala when the exact amount ends
--    in half a halala (3,000 a month, 3 minutes: 0.625 was kept as 0.62). The hour's basis (0375) and what is stored for each line stay as they are;
--    payrolls already approved are not touched.
-- 2. report_to_list gives the English name too, for the English screen.
create or replace function pg_temp.p91(p_fn text, p_old text, p_new text) returns void language plpgsql as $$
declare d text; o oid;
begin
  select oid into strict o from pg_proc where pronamespace = 'public'::regnamespace and proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_new in d) > 0 then return; end if;                              -- applied before
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> 1 then raise exception '0391: % does not hold once: %', p_fn, left(p_old, 140); end if;
  execute replace(d, p_old, p_new);
end $$;
select pg_temp.p91('payroll_line_recalc', $a$round(g / 30 / v_h / 60 * am.late_min, 2)$a$, $n$round(g * am.late_min / (30 * v_h * 60), 2)$n$);
select pg_temp.p91('report_to_list', $a$'name', x.nm, 'role'$a$, $n$'name', x.nm, 'name_en', x.nme, 'role'$n$);
