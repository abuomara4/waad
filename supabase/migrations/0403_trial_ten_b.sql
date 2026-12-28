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
-- 2) Who can sign in, on the employees screen (5.5 s in the office load of the company of 802): staff_email() asked membership, view and branch again for
-- every person. They are the caller's, asked once; the rows are already those he may see.
do $$
declare d text := pg_get_functiondef('public.staff_logins(uuid)'::regprocedure);
  a text := 'lower(u.email) = public.staff_email(p_company, m.employee_id)';
  b text := 'case when (select public.is_member(p_company) and not public.view_on(p_company)) then lower(u.email) = (select lower(e.emp_no) || ''.'' || lower(c.code) || ''@staff.waad.app'' from public.employees e join public.companies c on c.id = e.company_id where e.id = m.employee_id and e.company_id = p_company) end';
begin
  if position('@staff.waad.app' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception '0403: staff_logins is not as expected'; end if;
  execute replace(d, a, b);
end $$;
