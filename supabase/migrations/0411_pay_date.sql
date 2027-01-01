-- 0411: a new payroll is not given a pay date before its month begins (a December payroll carried 15 November, the day it was being tried). Payrolls already
-- there are prepared again as they are. Article 90 of the Labor Law pays a monthly wage once a month; paying before the month begins is an advance (#/advances).
do $$
declare d text := pg_get_functiondef('public.payroll_prepare(uuid, integer, integer, date, uuid)'::regprocedure);
  a text := '  if rid is null then
    insert into public.payroll_runs(company_id, year, month, pay_date, group_id)';
  b text := '  if rid is null then
    if p_pay_date < make_date(p_year, p_month, 1) then raise exception ''تاريخ الصرف قبل بداية شهر المسير: اختر تاريخا من % أو بعده'', make_date(p_year, p_month, 1) using errcode = ''22023''; end if;
    insert into public.payroll_runs(company_id, year, month, pay_date, group_id)';
begin
  if position('تاريخ الصرف قبل بداية شهر المسير' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception '0411: payroll_prepare is not as expected'; end if;
  execute replace(d, a, b);
end $$;
