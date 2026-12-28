-- 0403: the second round of the trial of ten companies.
-- 1) Hours waiting for approval: the branch rule was asked again for every sheet (10,205 times on the finance home of a company of 802, cut at 8 s on a busy
-- day). Who is not limited to branches is known once; the others are still asked for every sheet.
do $$
declare d text := pg_get_functiondef('public.timesheets_pending(uuid)'::regprocedure);
  a text := 'al and public.emps_scope_ok(array[t.employee_id], true)'; b text := 'al and (p_company in (select public.unscoped_cos()) or public.emps_scope_ok(array[t.employee_id], true))';
begin
  if position(b in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception '0403: timesheets_pending is not as expected'; end if;
  execute replace(d, a, b);
end $$;
