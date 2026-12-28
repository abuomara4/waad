-- 0391: findings of the ten-company trial, and the lowest contribution wage by its branch (2026-12-27).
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
-- 3. The lowest contribution wage of who is in the occupational hazards branch only (a non-Saudi, GCC citizens apart) is 400, not 1,500:
--    Registration and Contributions Regulations, Art. 19(1) (beta.gosi.gov.sa/social-insurance): 1,500 for the pensions branch, 400 for those not in
--    it; GOSI's questions page (beta.gosi.gov.sa/faq, 18 Dec 2026) gives the same 1,500 / 400 / 45,000. The new law (M/273, Art. 8(1)) leaves the
--    figure to the competent authority and no decision with another one was found on 27 Dec 2026. The 45,000 ceiling is for both.
--    Approved payrolls keep what they took: the base kept on their lines is read first (gosi_line_base).
create or replace function public.gosi_base_for(e public.employees, p_basic numeric, p_housing numeric) returns numeric language sql immutable set search_path = public as $$
  select least(greatest(p_basic + p_housing, case when e.is_saudi or e.gcc_emp_pct is not null or e.gcc_er_pct is not null then 1500 else 400 end), 45000)
$$;
revoke all on function public.gosi_base_for(public.employees, numeric, numeric) from public, anon, authenticated;
select pg_temp.p91('gosi_employer', $a$round(public.gosi_base(p_basic, p_housing) * case$a$, $n$round(case when p_saudi then public.gosi_base(p_basic, p_housing) else least(greatest(p_basic + p_housing, 400), 45000) end * case$n$);
select pg_temp.p91('gosi_line_base', $a$public.gosi_base(w.rate_basic, $a$, $n$public.gosi_base_for(e, w.rate_basic, $n$);
select pg_temp.p91('gosi_report', $a$public.gosi_base(w.rate_basic, $a$, $n$public.gosi_base_for(e, w.rate_basic, $n$);
select pg_temp.p91('payroll_line_recalc', $a$public.gosi_base(wm.rate_basic, $a$, $n$public.gosi_base_for(e, wm.rate_basic, $n$);
select pg_temp.p91('housing_inkind_list', $a$public.gosi_base(e.basic, e.housing)$a$, $n$public.gosi_base_for(e, e.basic, e.housing)$n$);
select pg_temp.p91('housing_inkind_list', $a$public.gosi_base(e.basic, public.gosi_housing_for$a$, $n$public.gosi_base_for(e, e.basic, public.gosi_housing_for$n$);
