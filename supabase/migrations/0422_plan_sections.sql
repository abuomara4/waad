-- 0422: a section outside the plan stays shut at the server too (the yearly trial of 2027-01-02, owner: «المفروض ما يفتح إلا حسب اشتراكه»).
-- Seven tables let the owner of a plan without the section write, and eight settings functions saved for a closed section.
-- Same rule as 0206's hr_module: a member's company must have the section; a reader who is not a member (partner, portal) asks module_on.
do $$ declare t text; m text; begin
  foreach t in array array['pos_tables:sales','pos_promos:sales','modifier_groups:sales','commission_plans:sales','calib_devices:stock','quality_costs:stock'] loop
    m := split_part(t, ':', 2); t := split_part(t, ':', 1);
    execute format('drop policy if exists section_open on public.%I', t);
    execute format('create policy section_open on public.%I as restrictive for all to authenticated using ((company_id in (select public.mod_cos(%L))) or ((not (company_id in (select public.my_cos()))) and public.module_on(company_id, %L)))', t, m, m);
  end loop;
end $$;
-- corrective actions serve both quality (stock) and customer complaints (sales)
drop policy if exists section_open on public.capa;
create policy section_open on public.capa as restrictive for all to authenticated
  using ((company_id in (select public.mod_cos('stock'))) or (company_id in (select public.mod_cos('sales'))) or ((not (company_id in (select public.my_cos()))) and (public.module_on(company_id, 'stock') or public.module_on(company_id, 'sales'))));

-- the settings of a section: refused when the plan does not have it (the first «begin» of each function)
do $$ declare x text; f text; m text; d text; k int; begin
  foreach x in array array['sales_settings_set:sales','price_rules_set:sales','field_settings_set:sales','trip_save:sales','mfg_settings_set:stock','scm_settings_set:stock','purchase_limits_set:purch','purch_appr_rule_save:purch'] loop
    f := split_part(x, ':', 1); m := split_part(x, ':', 2);
    select pg_get_functiondef(p.oid) into strict d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = f;
    if d like '%module_on(p_company, ''' || m || ''')%' then continue; end if;
    k := strpos(d, E'\nbegin');
    if k = 0 then raise exception '0422: no body found in %', f; end if;
    k := k + 6; d := substr(d, 1, k - 1) || format(E'\n  if not public.module_on(p_company, %L) then raise exception ''هذا القسم غير مشمول في باقة منشأتك'' using errcode = ''42501''; end if;', m) || substr(d, k);
    execute d;
  end loop;
end $$;

-- a year of 5,000 people: the bell on every screen asked for every waiting timesheet (65,033 rows, 6.5 s in the database) to show one number.
-- Now a count for the bell and the oldest 500 for the screen; a project page asks for its own project.
create index if not exists timesheets_waiting on public.timesheets(company_id, work_date) where status = 'submitted';
create or replace function public.timesheets_pending_n(p_company uuid) returns int language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); al boolean := public.proj_can(p_company); wide boolean := p_company in (select public.unscoped_cos());
begin
  if not coalesce(al, false) and me is null then return 0; end if;
  return (select count(*) from public.timesheets t join public.projects p on p.id = t.project_id
    where t.company_id = p_company and t.status = 'submitted' and ((al and (wide or public.emps_scope_ok(array[t.employee_id], true))) or p.manager_id = me) and t.employee_id is distinct from me);
end $$;
drop function if exists public.timesheets_pending(uuid);
create or replace function public.timesheets_pending(p_company uuid, p_project uuid default null, p_limit int default 500) returns jsonb
  language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); al boolean := public.proj_can(p_company); wide boolean := p_company in (select public.unscoped_cos());
begin
  if not coalesce(al, false) and me is null then return '[]'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', z.id, 'date', z.work_date, 'hours', z.hours, 'billable', z.billable, 'note', z.note,
      'employee', e.full_name, 'employee_en', e.full_name_en, 'project', z.pname, 'project_id', z.project_id, 'task', k.title) order by z.work_date, e.full_name)
    from (select t.id, t.work_date, t.hours, t.billable, t.note, t.employee_id, t.project_id, t.task_id, p.name pname
            from public.timesheets t join public.projects p on p.id = t.project_id
           where t.company_id = p_company and t.status = 'submitted' and (p_project is null or t.project_id = p_project)
             and ((al and (wide or public.emps_scope_ok(array[t.employee_id], true))) or p.manager_id = me) and t.employee_id is distinct from me
           order by t.work_date, t.id limit least(greatest(coalesce(p_limit, 500), 1), 2000)) z
    join public.employees e on e.id = z.employee_id left join public.project_tasks k on k.id = z.task_id), '[]');
end $$;
revoke all on function public.timesheets_pending_n(uuid) from public, anon;
revoke all on function public.timesheets_pending(uuid, uuid, int) from public, anon;
grant execute on function public.timesheets_pending_n(uuid) to authenticated;
grant execute on function public.timesheets_pending(uuid, uuid, int) to authenticated;

-- governance, risk, compliance and internal audit from «ريادة» (owner, 2027-01-02). The confidential reports («cases») stay on every plan.
do $$ declare d text; a text; begin
  d := pg_get_functiondef('public.grc_cos(text)'::regprocedure); a := 'public.is_member(m.company_id)';
  if d not like '%tier_ok(m.company_id%' then if strpos(d, a) = 0 then raise exception '0422: grc_cos changed'; end if;
    execute replace(d, a, a || ' and (p_area = ''cases'' or public.tier_ok(m.company_id, ''riyada''))'); end if;
end $$;
create or replace function public.sanc_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select c from (select public.role_cos(array['owner', 'admin', 'finance']) c union select public.grc_cos('compliance')) z where public.tier_ok(c, 'riyada')
$$;
