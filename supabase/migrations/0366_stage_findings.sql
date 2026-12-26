-- 0366: what a trial company of 500 people found (S1 to S17, 2026-12-26).
-- 1. A person limited to his branches waited 4 to 26 seconds: his policies, masked views and lists asked emp_branch_ok / branch_ok once per
--    row (about 10 ms each). They now compare with a set worked out once per query, as 0219 did for people without a limit.
-- 2. The same ID number for two people working at the same time is refused; limiting HR and finance to branches works from the screens,
--    and nobody lifts his own limit.
-- 3. Import and update of employees: religion, daily pay and punching from anywhere; mobile and e-mail checked; a dry run that answers
--    with every wrong row at once.

/* ================= 1. the branch limit as a set ================= */
-- scoped_emps(): the employees a limited member sees = those of his branches + himself, exactly where emp_branch_ok is true.
-- scoped_branches(): the branches he sees, exactly where branch_ok is true. Companies without a limit are not here (unscoped_cos()).
create or replace function public.scoped_emps() returns table(company_id uuid, employee_id uuid)
language sql stable security definer set search_path = public as $$
  with s as materialized (select m.company_id c, public.branch_scope(m.company_id) b from public.members m where m.user_id = (select auth.uid()))
  select e.company_id, e.id from s join public.employees e on e.company_id = s.c where s.b is not null and e.branch_id = any(s.b)
  union
  select x.c, x.e from (select s.c, public.my_employee(s.c) e from s where s.b is not null) x where x.e is not null
$$;
create or replace function public.scoped_branches() returns table(company_id uuid, branch_id uuid)
language sql stable security definer set search_path = public as $$
  select s.c, b.id from (select m.company_id c, public.branch_scope(m.company_id) b from public.members m where m.user_id = (select auth.uid())) s, unnest(s.b) b(id)
   where s.b is not null and b.id is not null
$$;
revoke all on function public.scoped_emps(), public.scoped_branches() from public, anon;
grant execute on function public.scoped_emps(), public.scoped_branches() to authenticated;

do $$
declare
  p record; q text; c text; x text; i int; n int := 0; col text := '((?:[a-z_][a-z0-9_]*\.)?[a-z_][a-z0-9_]*)';
begin
  for p in select tablename, policyname, qual, with_check from pg_policies
            where schemaname = 'public' and coalesce(qual, '') || coalesce(with_check, '') ~ 'branch_(ok|scope)\(' loop
    q := p.qual; c := p.with_check;
    for i in 1..2 loop
      x := case i when 1 then q else c end;
      continue when x is null;
      x := regexp_replace(x, '(^|[^a-z0-9_.])(?:public\.)?emp_branch_ok\(' || col || ', ' || col || '\)', '\1((\2, \3) IN (SELECT s_.company_id, s_.employee_id FROM public.scoped_emps() s_))', 'g');
      x := regexp_replace(x, '(^|[^a-z0-9_.])(?:public\.)?branch_ok\(' || col || ', ' || col || '\)', '\1((\2, \3) IN (SELECT s_.company_id, s_.branch_id FROM public.scoped_branches() s_))', 'g');
      -- «no limit» is what unscoped_cos() already answered in the same rule (employees, 0138)
      x := regexp_replace(x, ' OR \((?:public\.)?branch_scope\(' || col || '\) IS NULL\)', '', 'g');
      if i = 1 then q := x; else c := x; end if;
    end loop;
    execute format('alter policy %I on public.%I', p.policyname, p.tablename)
      || case when q is not null then format(' using (%s)', q) else '' end || case when c is not null then format(' with check (%s)', c) else '' end;
    n := n + 1;
  end loop;
  raise notice 'branch limit as a set: % policies', n;
end $$;
-- payslip lines of a limited HR or finance member: can_see_payline asked per line (0220)
drop policy if exists pl_read on public.payroll_lines;
create policy pl_read on public.payroll_lines for select using (
  run_id in (select public.pay_runs_all())
  or (run_id in (select public.pay_runs_scoped()) and employee_id in (select s_.employee_id from public.scoped_emps() s_))
  or (employee_id in (select public.my_emp_ids()) and run_id in (select public.pay_runs_issued())));
select public.fp_rebuild();   -- the masked views carry the policies' text (0358)

-- the lists inside database functions, the same way. Only the ones that go through many rows; a check of one record stays as it is
do $$
declare
  f record; d text; nd text; n int := 0;
  a1 text := '([a-z_][a-z0-9_]*(?:\.[a-z_][a-z0-9_]*)?)'; a2 text := '((?:[a-z_][a-z0-9_]*\.[a-z_][a-z0-9_]*)|id|branch_id)'; pre text := '(^|[^a-z0-9_.])';
begin
  for f in select p.oid, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.proname = any(string_to_array('absence_bell absence_report ask_money_sum att_face_queue att_month_report att_sheet att_suspects bonus_plan_calc cal_view cdoc_brief certs_list comp_balance compliance_more consign_stock contact_check customer_360 dash_metric dependents_alerts dependents_summary doc_alerts driver_where dues_list establishment_assign exit_results expat_overview fac_overview face_alerts face_people field_board fj_board fj_suggest fleet_schedule flex_week gosi_report gpoint_qr ground_report housing_adv_list housing_inkind_list hr_analytics_plus ins_class_gaps it_sod_conflicts it_spend it_waad_access lc_list leave_advances_list leave_balances_at leave_carry_report leave_plan_list leave_policy_assign lessor_bill_due license_alerts lti_register mail_holds_list maint_kpis merit_apply move_options my_corr_ids my_team onboard_progress onboard_status org_chart overdue_customers pay_budget_report pay_equity pay_group_assign pay_market pay_oc_fill pay_oc_fill_retro payroll_variance payslip_mail_list payslip_mail_mark payslip_mail_queue phish_results positions_report pr_accuracy pr_attrition pr_buying pr_cash_risk pr_customers_pay pr_leave_build pr_promotion prepay_open probation_ends prof_wage_report project_housing purchase_approvals retro_list retro_scan safety_insp_due safety_people safety_talk_save scm_dashboard scm_fill scm_otif so_links staff_directory stock_levels supply_alerts support_overview team_scope tna_report training_cost_report transit_goods trip_ready trips_list visitor_mine wage_week_prepare work_reg_status wps_index wps_index_sys zatca_certs', ' ')) loop
    d := pg_get_functiondef(f.oid);
    nd := regexp_replace(d, '(' || a1 || ' in \(select public\.unscoped_cos\(\)\)(?:, false\))? or (?:coalesce\()?)(?:public\.)?emp_branch_ok\(' || a1 || ', ' || a2 || '\)', '\1((\3, \4) IN (SELECT s_.company_id, s_.employee_id FROM public.scoped_emps() s_))', 'gi');
    nd := regexp_replace(nd, '(' || a1 || ' in \(select public\.unscoped_cos\(\)\)(?:, false\))? or (?:coalesce\()?)(?:public\.)?branch_ok\(' || a1 || ', ' || a2 || '\)', '\1((\3, \4) IN (SELECT s_.company_id, s_.branch_id FROM public.scoped_branches() s_))', 'gi');
    nd := regexp_replace(nd, pre || '(?:public\.)?emp_branch_ok\(' || a1 || ', ' || a2 || '\)', '\1(\2 IN (SELECT public.unscoped_cos()) OR coalesce((\2, \3) IN (SELECT s_.company_id, s_.employee_id FROM public.scoped_emps() s_), false))', 'g');
    nd := regexp_replace(nd, pre || '(?:public\.)?branch_ok\(' || a1 || ', ' || a2 || '\)', '\1(\2 IN (SELECT public.unscoped_cos()) OR coalesce((\2, \3) IN (SELECT s_.company_id, s_.branch_id FROM public.scoped_branches() s_), false))', 'g');
    if nd is distinct from d then execute nd; n := n + 1; end if;
  end loop;
  raise notice 'branch limit as a set: % functions', n;
end $$;

/* ================= 2. one person, one ID number at a time ================= */
-- The same ID number for two people whose work overlaps in the same company is one person paid twice: refused wherever it is typed (form,
-- import, update file). A former employee hired again under a new number is fine. Records already doubled stay until their number is edited
-- or their working period grows (clearing the last day of one of them makes two people at work again).
create or replace function public.employees_one_id() returns trigger language plpgsql security definer set search_path = public as $$
declare o public.employees;
begin
  if new.national_id is null or new.national_id = '' then return new; end if;
  -- the form and the update file send the whole row: a save that neither changes the number nor widens the working period is not refused
  if tg_op = 'UPDATE' and new.national_id is not distinct from old.national_id and new.hire_date >= old.hire_date
     and (old.end_date is null or coalesce(new.end_date <= old.end_date, false)) then return new; end if;
  select * into o from public.employees e where e.company_id = new.company_id and e.national_id = new.national_id and e.id <> new.id
     and (e.end_date is null or e.end_date >= new.hire_date) and (new.end_date is null or new.end_date >= e.hire_date) limit 1;
  if found then
    raise exception 'رقم الهوية مسجّل لموظف آخر على رأس العمل%', case when public.emp_branch_ok(new.company_id, o.id) then ' (الرقم الوظيفي ' || o.emp_no || ')' else '' end using errcode = '23505'; end if;
  return new;
end $$;
revoke all on function public.employees_one_id() from public, anon, authenticated;
create index if not exists employees_national_id on public.employees(company_id, national_id) where national_id is not null;
drop trigger if exists employees_one_id on public.employees;
create trigger employees_one_id before insert or update of national_id, hire_date, end_date on public.employees for each row execute function public.employees_one_id();

/* ================= 3. branches of HR and finance, set where the users are ================= */
CREATE OR REPLACE FUNCTION public.member_branches_set(p_company uuid, p_user uuid, p_branches uuid[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare fp0 int[] := public.fp_sees(p_company, p_user); b uuid[] := nullif(array(select distinct x from unnest(coalesce(p_branches, '{}')) x where x is not null), '{}');
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if b is not null and exists(select 1 from unnest(b) x where not exists(select 1 from public.branches r where r.id = x and r.company_id = p_company)) then
    raise exception 'الفرع لا يخص هذه المنشأة'; end if;
  -- 0366: HR may set the branches of others, not lift a limit the owner put on HR or finance, nor his own; one who is limited gives only his branches
  if not public.has_role(p_company, array['owner','admin']) then
    if p_user = (select auth.uid()) then raise exception 'لا تغيّر فروعك بنفسك، يغيّرها المالك أو مدير النظام' using errcode = '42501'; end if;
    if exists(select 1 from public.members m where m.company_id = p_company and m.user_id = p_user and (m.branch_strict or m.role in ('owner','admin') or m.extra_roles && array['admin'])) then
      raise exception 'فروع هذا المستخدم يغيّرها المالك أو مدير النظام' using errcode = '42501'; end if;
    if public.branch_scope(p_company) is not null and (b is null or not b <@ public.branch_scope(p_company)) then raise exception 'اختر من فروعك أنت فقط' using errcode = '42501'; end if;
  end if;
  update public.members set branches = b, branch_id = case when b is not null and (branch_id is null or not branch_id = any(b)) then b[1] else branch_id end
   where company_id = p_company and user_id = p_user;
  if not found then raise exception 'المستخدم غير موجود'; end if;
  perform public.fp_access_need(p_company, p_user, fp0);   -- 0358
end $function$

;

-- the bell asks for the number of prices waiting for me: whoever does not approve prices gets 0, not a refusal
create or replace function public.price_pending_count(p_company uuid) returns integer
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not coalesce(public.price_can_approve(p_company), false) then return 0; end if;
  return (select count(*) from jsonb_array_elements(public.price_pending(p_company)) x where not coalesce((x.value->>'mine')::boolean, false));
end $$;
revoke all on function public.price_pending_count(uuid) from public, anon;
grant execute on function public.price_pending_count(uuid) to authenticated;
-- does this user approve prices: the page asks before it asks for the list
create or replace function public.price_approver_me(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$ select coalesce(public.price_can_approve(p_company), false) $$;
revoke all on function public.price_approver_me(uuid) from public, anon;
grant execute on function public.price_approver_me(uuid) to authenticated;

/* ================= 4. employee import and update ================= */
CREATE OR REPLACE FUNCTION public.emp_apply_more(p_company uuid, p_emp uuid, r jsonb, ln text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare pb text; dr numeric; v text; sh uuid; br uuid; gr uuid; es uuid; k text; f public.custom_fields; cu jsonb;
begin
  if r ? 'shift' then v := public.hr4_txt(r->>'shift', 120);
    if v is not null then select id into sh from public.shifts where company_id = p_company and (name = v or name_en = v) limit 1;
      if sh is null then raise exception '%الوردية «%» غير موجودة', ln, v; end if; end if; end if;
  if r ? 'branch' then v := public.hr4_txt(r->>'branch', 120);
    if v is not null then select id into br from public.branches where company_id = p_company and (code = v or name = v or name_en = v) limit 1;
      if br is null then raise exception '%الفرع «%» غير موجود', ln, v; end if;
      if not coalesce(public.branch_ok(p_company, br), false) then raise exception '%الفرع خارج فروعك', ln using errcode = '42501'; end if; end if; end if;
  if r ? 'grade' then v := public.hr4_txt(r->>'grade', 120);
    if v is not null then select id into gr from public.job_grades where company_id = p_company and (code = v or name = v or name_en = v) limit 1;
      if gr is null then raise exception '%الدرجة الوظيفية «%» غير موجودة', ln, v; end if; end if; end if;
  if r ? 'establishment' then v := public.hr4_txt(r->>'establishment', 120);
    if v is not null then select id into es from public.establishments where company_id = p_company and (mol_no = v or name = v) limit 1;
      if es is null then raise exception '%المنشأة برقم «%» غير موجودة', ln, v; end if; end if; end if;
  if coalesce(r->>'service_from', '') <> '' and r->>'service_from' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception '%التاريخ بصيغة YYYY-MM-DD (%)', ln, r->>'service_from'; end if;
  if coalesce(r->>'gosi_new', '') not in ('', 'true', 'false') then raise exception '%نظام التأمينات: السابق أو الجديد', ln; end if;
  -- 0366: religion (Ramadan hours, Art. 98), daily pay (Art. 90) and punching from anywhere, as in the employee's own form
  if r ? 'is_muslim' and coalesce(r->>'is_muslim', '') not in ('true', 'false') then raise exception '%الديانة: مسلم أو غير مسلم', ln; end if;
  if r ? 'att_any_place' and coalesce(r->>'att_any_place', '') not in ('true', 'false') then raise exception '%الحضور من أي مكان: نعم أو لا', ln; end if;
  if r ?| array['pay_basis','daily_rate'] then
    if r ? 'pay_basis' and coalesce(r->>'pay_basis', '') not in ('monthly', 'daily') then raise exception '%طريقة الأجر: شهري أو يومي', ln; end if;
    if coalesce(r->>'daily_rate', '') !~ '^([0-9]+(\.[0-9]+)?)?$' then raise exception '%الأجر اليومي رقم', ln; end if;
    select case when r ? 'pay_basis' then r->>'pay_basis' else e.pay_basis end, case when r ? 'daily_rate' then nullif(r->>'daily_rate', '')::numeric else e.daily_rate end into pb, dr
      from public.employees e where e.id = p_emp;
    if pb = 'daily' and not coalesce(dr > 0, false) then raise exception '%أدخل الأجر اليومي لمن أجره باليومية', ln; end if;
  end if;
  if r ? 'custom' and jsonb_typeof(r->'custom') = 'object' then
    select custom into cu from public.employees where id = p_emp;
    for k in select jsonb_object_keys(r->'custom') loop
      select * into f from public.custom_fields where company_id = p_company and entity = 'employee' and active and id::text = k;
      if not found then raise exception '%حقل مخصص غير معروف', ln; end if;
      v := public.hr4_txt(r->'custom'->>k, 2000);
      if v is null and f.required then raise exception '%الحقل «%» إلزامي', ln, f.label; end if;
      if f.kind = 'select' and v is not null and not v = any(f.options) then raise exception '%«%»: قيمة غير موجودة في القائمة', ln, f.label; end if;
      if f.kind = 'number' and v is not null and v !~ '^-?[0-9]+(\.[0-9]+)?$' then raise exception '%«%» رقم', ln, f.label; end if;
      cu := case when v is null then coalesce(cu, '{}'::jsonb) - k else coalesce(cu, '{}'::jsonb) || jsonb_build_object(k, case when f.kind = 'number' then to_jsonb(v::numeric) else to_jsonb(v) end) end;
    end loop;
  end if;
  begin
    if r ?| array['shift','branch','grade','establishment','service_from','gosi_new','custom','is_muslim','pay_basis','daily_rate','att_any_place'] then
      update public.employees set
        shift_id = case when r ? 'shift' then sh else shift_id end, branch_id = case when r ? 'branch' then br else branch_id end,
        grade_id = case when r ? 'grade' then gr else grade_id end, establishment_id = case when r ? 'establishment' then es else establishment_id end,
        service_from = case when r ? 'service_from' then nullif(r->>'service_from', '')::date else service_from end,
        gosi_new = case when r ? 'gosi_new' then nullif(r->>'gosi_new', '')::boolean else gosi_new end,
        is_muslim = case when r ? 'is_muslim' then (r->>'is_muslim')::boolean else is_muslim end,
        att_any_place = case when r ? 'att_any_place' then (r->>'att_any_place')::boolean else att_any_place end,
        pay_basis = coalesce(pb, pay_basis), daily_rate = case when pb is null then daily_rate else dr end,
        custom = coalesce(cu, custom)
       where id = p_emp;
    end if;
    if coalesce(r->>'advance_left', '') <> '' then
      if r->>'advance_left' !~ '^[0-9]+(\.[0-9]+)?$' or coalesce(r->>'advance_inst', '') !~ '^[0-9]+(\.[0-9]+)?$' then raise exception 'المتبقي من السلفة والقسط الشهري رقمان'; end if;
      if (r->>'advance_left')::numeric > 0 then perform public.advance_opening_put(p_company, p_emp, (r->>'advance_left')::numeric, (r->>'advance_inst')::numeric, null); end if;
    end if;
  exception when raise_exception or check_violation then raise exception '%', ln || sqlerrm;
  end;
end $function$

;
CREATE OR REPLACE FUNCTION public.import_employees(p_company uuid, p_rows jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r jsonb; ln text; dep uuid; n int := 0; d date; seen text[] := '{}'; v text;
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'الملف لا يحتوي موظفين'; end if;
  if jsonb_array_length(p_rows) > 1000 then raise exception 'الحد الأقصى 1000 موظف في الملف الواحد'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    ln := 'السطر ' || coalesce(r->>'_row', '?') || ': ';
    v := trim(coalesce(r->>'emp_no', ''));
    if v = '' then raise exception '%الرقم الوظيفي مطلوب', ln; end if;
    if v = any(seen) then raise exception '%الرقم الوظيفي % مكرر في الملف', ln, v; end if;
    seen := seen || v;
    if exists(select 1 from public.employees where company_id = p_company and emp_no = v) then raise exception '%الرقم الوظيفي % مسجّل مسبقاً', ln, v; end if;
    if length(trim(coalesce(r->>'full_name', ''))) < 3 then raise exception '%الاسم الكامل مطلوب', ln; end if;
    if coalesce(r->>'national_id', '') <> '' and r->>'national_id' !~ '^[12][0-9]{9}$' then raise exception '%رقم الهوية/الإقامة 10 أرقام يبدأ بـ 1 أو 2', ln; end if;
    if coalesce(r->>'iban', '') <> '' and r->>'iban' !~ '^SA[0-9]{22}$' then raise exception '%الآيبان يبدأ بـ SA ويليه 22 رقماً', ln; end if;
    if coalesce(r->>'phone', '') <> '' and r->>'phone' !~ '^(05[0-9]{8}|\+9665[0-9]{8})$' then raise exception '%رقم الجوال بصيغة 05XXXXXXXX', ln; end if;   -- 0366: the update file's rules
    if coalesce(r->>'email', '') <> '' and r->>'email' !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception '%البريد الإلكتروني غير صحيح', ln; end if;
    if coalesce(r->>'gender', 'm') not in ('m','f') then raise exception '%الجنس: ذكر أو أنثى', ln; end if;
    begin d := (r->>'hire_date')::date; exception when others then d := null; end;
    if d is null then raise exception '%تاريخ المباشرة مطلوب بصيغة YYYY-MM-DD', ln; end if;
    begin perform nullif(r->>'probation_end', '')::date; exception when others then raise exception '%نهاية فترة التجربة تاريخ غير صحيح', ln; end;
    if coalesce(r->>'probation_end', '') <> '' and (r->>'probation_end')::date > d + 179 then raise exception '%فترة التجربة لا تزيد على 180 يوماً — م53', ln; end if;
    if coalesce(r->>'basic', '') !~ '^[0-9]+(\.[0-9]+)?$' then raise exception '%الراتب الأساسي رقم مطلوب', ln; end if;
    if coalesce(r->>'housing', '') !~ '^([0-9]+(\.[0-9]+)?)?$' or coalesce(r->>'transport', '') !~ '^([0-9]+(\.[0-9]+)?)?$' then raise exception '%البدلات أرقام', ln; end if;
    dep := null;
    if coalesce(trim(r->>'department'), '') <> '' then
      select id into dep from public.departments where company_id = p_company and name = trim(r->>'department');
      if dep is null then insert into public.departments(company_id, name) values (p_company, trim(r->>'department')) returning id into dep; end if;
    end if;
    begin
    insert into public.employees(company_id, emp_no, full_name, national_id, is_saudi, gender, job_title, department_id, hire_date, probation_end, basic, housing, transport, iban, phone, email, full_name_en, job_title_en)
    values (p_company, v, trim(r->>'full_name'), nullif(r->>'national_id', ''), coalesce((r->>'is_saudi')::boolean, true), coalesce(r->>'gender', 'm'),
            nullif(trim(r->>'job_title'), ''), dep, d, nullif(r->>'probation_end', '')::date,
            (r->>'basic')::numeric, coalesce(nullif(r->>'housing', '')::numeric, 0), coalesce(nullif(r->>'transport', '')::numeric, 0),
            nullif(r->>'iban', ''), nullif(trim(r->>'phone'), ''), nullif(trim(r->>'email'), ''),
            nullif(trim(r->>'full_name_en'), ''), nullif(trim(r->>'job_title_en'), ''));
    exception when unique_violation then raise exception '%', ln || case when sqlerrm like 'رقم الهوية%' then sqlerrm else 'الرقم الوظيفي مسجّل مسبقاً' end; end;
    perform public.emp_apply_profile(p_company, (select id from public.employees where company_id = p_company and emp_no = v), r, ln);
    if r ?| array['shift','branch','grade','establishment','service_from','gosi_new','custom','advance_left','is_muslim','pay_basis','daily_rate','att_any_place'] then
      perform public.emp_apply_more(p_company, (select id from public.employees where company_id = p_company and emp_no = v), r, ln); end if;
    n := n + 1;
  end loop;
  -- managers last, so a manager can appear anywhere in the file
  for r in select * from jsonb_array_elements(p_rows) where coalesce(value->>'manager_emp_no', '') <> '' loop
    if r->>'manager_emp_no' = r->>'emp_no' then raise exception 'السطر %: لا يكون الموظف مديراً لنفسه', r->>'_row'; end if;
    update public.employees e set manager_id = m.id from public.employees m
     where e.company_id = p_company and e.emp_no = trim(r->>'emp_no') and m.company_id = p_company and m.emp_no = trim(r->>'manager_emp_no');
    if not found then raise exception 'السطر %: المدير المباشر % غير موجود', r->>'_row', r->>'manager_emp_no'; end if;
  end loop;
  return n;
exception when check_violation or not_null_violation then raise exception using message = sqlerrm, errcode = sqlstate;   -- 0358: without the row
end $function$

;
CREATE OR REPLACE FUNCTION public.update_employees(p_company uuid, p_rows jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare fk text[] := public.fp_kinds(p_company, null); r jsonb; ln text; e public.employees; k text; dep uuid; n int := 0; seen uuid[] := '{}'; v text; mgr uuid;
  allowed text[] := array['_row','emp_no','full_name','full_name_en','national_id','is_saudi','gender','job_title','job_title_en','department','manager_emp_no','phone','email','iban','nationality','birth_date','marital_status','dependents','official_profession','education','specialization','emergency_name','emergency_relation','emergency_phone','short_address','national_address','cost_center','work_site','leave_open_days','leave_open_date','shift','branch','grade','establishment','service_from','gosi_new','custom','is_muslim','pay_basis','daily_rate','att_any_place'];
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'لا توجد تغييرات في الملف'; end if;
  if jsonb_array_length(p_rows) > 3000 then raise exception 'الحد الأقصى 3000 سطر في الملف الواحد'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    ln := 'السطر ' || coalesce(r->>'_row', '?') || ': ';
    if cardinality(fk) > 0 or r->>'national_id' like '%•%' or r->>'iban' like '%•%' then r := public.fp_strip(r, fk); end if;
    select * into e from public.employees where company_id = p_company and emp_no = trim(coalesce(r->>'emp_no', '')) for update;
    if not found then raise exception '%الرقم الوظيفي % غير موجود', ln, coalesce(r->>'emp_no', ''); end if;
    if e.id = any(seen) then raise exception '%الرقم الوظيفي % مكرر في الملف', ln, e.emp_no; end if;
    seen := seen || e.id;
    for k in select jsonb_object_keys(r) loop
      if not (k = any(allowed)) then raise exception '%لا يمكن تحديث الحقل «%» من الملف', ln, k; end if;
    end loop;
    if r ?| array['pay_basis','daily_rate'] and 'pay' = any(fk) then perform public.fp_need(p_company, array['pay']); end if;   -- 0366: hidden pay is not changed from a file
    if r ? 'full_name' and length(trim(coalesce(r->>'full_name', ''))) < 3 then raise exception '%الاسم الكامل لا يُمسح', ln; end if;
    if coalesce(r->>'national_id', '') <> '' and r->>'national_id' !~ '^[12][0-9]{9}$' then raise exception '%رقم الهوية/الإقامة 10 أرقام يبدأ بـ 1 أو 2', ln; end if;
    if coalesce(r->>'iban', '') <> '' and r->>'iban' !~ '^SA[0-9]{22}$' then raise exception '%الآيبان يبدأ بـ SA ويليه 22 رقماً', ln; end if;
    if coalesce(r->>'phone', '') <> '' and r->>'phone' !~ '^(05[0-9]{8}|\+9665[0-9]{8})$' then raise exception '%رقم الجوال بصيغة 05XXXXXXXX', ln; end if;
    if coalesce(r->>'email', '') <> '' and r->>'email' !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception '%البريد الإلكتروني غير صحيح', ln; end if;
    if r ? 'gender' and coalesce(r->>'gender', '') not in ('m','f') then raise exception '%الجنس: ذكر أو أنثى', ln; end if;
    if r ? 'is_saudi' and coalesce(r->>'is_saudi', '') not in ('true','false') then raise exception '%الجنسية: سعودي أو غير سعودي', ln; end if;
    if r ? 'is_saudi' and r->>'is_saudi' = 'false' and exists(select 1 from public.contracts c where c.employee_id = e.id and c.status = 'active' and c.contract_type = 'indefinite') then
      raise exception '%للموظف عقد غير محدد المدة، وعقد غير السعودي محدد المدة — عدّل العقد أولاً (م37)', ln; end if;
    dep := e.department_id;
    if r ? 'department' then
      v := nullif(trim(coalesce(r->>'department', '')), '');
      if v is null then dep := null;
      else
        select id into dep from public.departments where company_id = p_company and name = v;
        if dep is null then insert into public.departments(company_id, name) values (p_company, v) returning id into dep; end if;
      end if;
    end if;
    begin
    update public.employees set
      full_name = case when r ? 'full_name' then trim(r->>'full_name') else full_name end,
      full_name_en = case when r ? 'full_name_en' then nullif(trim(coalesce(r->>'full_name_en', '')), '') else full_name_en end,
      national_id = case when r ? 'national_id' then nullif(r->>'national_id', '') else national_id end,
      is_saudi = case when r ? 'is_saudi' then (r->>'is_saudi')::boolean else is_saudi end,
      gender = case when r ? 'gender' then r->>'gender' else gender end,
      job_title = case when r ? 'job_title' then nullif(trim(coalesce(r->>'job_title', '')), '') else job_title end,
      job_title_en = case when r ? 'job_title_en' then nullif(trim(coalesce(r->>'job_title_en', '')), '') else job_title_en end,
      department_id = dep,
      phone = case when r ? 'phone' then nullif(r->>'phone', '') else phone end,
      email = case when r ? 'email' then nullif(trim(coalesce(r->>'email', '')), '') else email end,
      iban = case when r ? 'iban' then nullif(r->>'iban', '') else iban end
    where id = e.id;
    exception when unique_violation then raise exception '%', ln || sqlerrm; end;
    perform public.emp_apply_profile(p_company, e.id, r, ln);
    perform public.emp_apply_more(p_company, e.id, r - 'advance_left', ln);
    n := n + 1;
  end loop;
  -- reporting lines last: detach the rows being moved first, then attach them one by one, so the result is checked
  -- for loops as a whole (a valid swap of two managers is not refused half-way)
  update public.employees em set manager_id = null from jsonb_array_elements(p_rows) x
   where x.value ? 'manager_emp_no' and em.company_id = p_company and em.emp_no = trim(x.value->>'emp_no');
  for r in select * from jsonb_array_elements(p_rows) where value ? 'manager_emp_no' loop
    ln := 'السطر ' || coalesce(r->>'_row', '?') || ': ';
    mgr := null;
    if coalesce(trim(r->>'manager_emp_no'), '') <> '' then
      select id into mgr from public.employees where company_id = p_company and emp_no = trim(r->>'manager_emp_no');
      if mgr is null then raise exception '%المدير المباشر % غير موجود', ln, r->>'manager_emp_no'; end if;
    end if;
    begin
      update public.employees set manager_id = mgr where company_id = p_company and emp_no = trim(r->>'emp_no');
    exception when raise_exception or check_violation then
      raise exception '%', ln || sqlerrm;
    end;
  end loop;
  return n;
exception when check_violation or not_null_violation then raise exception using message = sqlerrm, errcode = sqlstate;   -- 0358: without the row
end $function$

;

-- a dry run: every row goes through the real import (or update) alone and is taken back, so «ready» in the preview means it will go in.
-- Answers with the rows that would be refused: [{row, error}]. Nothing is saved, whatever the answer.
create or replace function public.employees_file_check(p_company uuid, p_rows jsonb, p_update boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r jsonb; m text; out_ jsonb := '[]';
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if jsonb_typeof(p_rows) is distinct from 'array' then raise exception 'الملف لا يحتوي موظفين'; end if;
  if jsonb_array_length(p_rows) > 500 then raise exception 'الحد الأقصى 500 سطر في المراجعة الواحدة'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    m := null;
    begin
      -- the manager may be another row of the file: the screen checks him
      if coalesce(p_update, false) then perform public.update_employees(p_company, jsonb_build_array(r - 'manager_emp_no'));
      else perform public.import_employees(p_company, jsonb_build_array(r - 'manager_emp_no')); end if;
      raise exception 'taken back' using errcode = 'WD366';
    exception when sqlstate 'WD366' then null;
      when others then m := sqlerrm;
    end;
    if m is not null then out_ := out_ || jsonb_build_object('row', r->'_row', 'error', regexp_replace(m, '^السطر [^:]*: ', '')); end if;
  end loop;
  return out_;
end $$;
revoke all on function public.employees_file_check(uuid, jsonb, boolean) from public, anon;
grant execute on function public.employees_file_check(uuid, jsonb, boolean) to authenticated;
/* ================= 5. a person limited to his branches changes people of his branches only ================= */
-- The rules of the tables stop him, but a definer function writes past them: these took an employee's number or a record's number and never
-- asked whose it is, so a limited HR officer could change the pay, contract, attendance or sign-in of someone he cannot even see.
-- One indexed question per call, so that lists of thousands may ask it: branch_scope() written out (owner and admin see all; HR and finance
-- are limited only when the owner said so; the others by the branches on their membership). A person without a branch is outside every branch.
-- p_mgr: the employee's own manager is not concerned (reviews, clearance, balances, requests).
create or replace function public.emps_scope_ok(p_emps uuid[], p_mgr boolean default false) returns boolean
language sql stable security definer set search_path = public as $$
  select not exists(select 1 from public.members m join public.employees e on e.company_id = m.company_id
     where m.user_id = (select auth.uid()) and cardinality(m.branches) > 0 and e.id = any(p_emps)
       and not (m.role in ('owner','admin') or m.extra_roles && array['owner','admin'])
       and (m.branch_strict or not (m.role in ('hr','finance') or m.extra_roles && array['hr','finance']))
       and not coalesce(e.branch_id = any(m.branches), false) and e.id is distinct from m.employee_id and not (p_mgr and coalesce(e.manager_id = m.employee_id, false)))
$$;
create or replace function public.emps_scope_need(p_emps uuid[], p_mgr boolean default false) returns void
language plpgsql stable security definer set search_path = public as $$
begin if not public.emps_scope_ok(p_emps, p_mgr) then raise exception 'الموظف خارج فروعك' using errcode = '42501'; end if; end $$;
-- a user of the company, by the employee he is linked to; one who is linked to nobody belongs to no branch
create or replace function public.users_scope_need(p_company uuid, p_users uuid[]) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if exists(select 1 from public.members m where m.company_id = p_company and m.user_id = (select auth.uid()) and cardinality(m.branches) > 0 and not (m.role in ('owner','admin') or m.extra_roles && array['owner','admin'])
       and (m.branch_strict or not (m.role in ('hr','finance') or m.extra_roles && array['hr','finance']))
       and exists(select 1 from public.members t left join public.employees e on e.id = t.employee_id where t.company_id = p_company and t.user_id = any(p_users) and t.user_id <> m.user_id and not coalesce(e.branch_id = any(m.branches), false))) then
    raise exception 'المستخدم خارج فروعك' using errcode = '42501'; end if;
end $$;
-- a branch; none chosen (null) stays the function's own matter
create or replace function public.branches_scope_ok(p_branches uuid[]) returns boolean
language sql stable security definer set search_path = public as $$
  select not exists(select 1 from public.members m join public.branches b on b.company_id = m.company_id
     where m.user_id = (select auth.uid()) and cardinality(m.branches) > 0 and b.id = any(p_branches) and not (m.role in ('owner','admin') or m.extra_roles && array['owner','admin'])
       and (m.branch_strict or not (m.role in ('hr','finance') or m.extra_roles && array['hr','finance'])) and not b.id = any(m.branches))
$$;
create or replace function public.branches_scope_need(p_branches uuid[]) returns void
language plpgsql stable security definer set search_path = public as $$
begin if not public.branches_scope_ok(p_branches) then raise exception 'الفرع خارج فروعك' using errcode = '42501'; end if; end $$;
-- a record: by its employee, otherwise by its branch, as the rule of its table does; what is his own or in his hands stays open
create or replace function public.rec_scope_need(p_table text, p_id uuid) returns void
language plpgsql stable security definer set search_path = public as $$
declare j jsonb; me uuid; u text := (select auth.uid())::text; k text;
begin
  if u is null or p_id is null or not exists(select 1 from public.members m where m.user_id = u::uuid and cardinality(m.branches) > 0) then return; end if;
  execute format('select to_jsonb(t) from public.%I t where t.id = $1', p_table) into j using p_id;
  if j is null then return; end if;
  select m.employee_id into me from public.members m where m.user_id = u::uuid and m.company_id = (j->>'company_id')::uuid;
  foreach k in array array['created_by','by_user','reported_by','user_id','inspector','guard_user','assignee_user','handler_user'] loop if j->>k = u then return; end if; end loop;
  foreach k in array array['employee_id','emp_id','assignee_id','assignee_emp','agent_id','requester_emp','driver_id','host_id','recipient_emp','holder_emp'] loop if j->>k = me::text then return; end if; end loop;
  if j->>'employee_id' is not null then perform public.emps_scope_need(array[(j->>'employee_id')::uuid], true);
  elsif j->>'branch_id' is not null then perform public.branches_scope_need(array[(j->>'branch_id')::uuid]); end if;
end $$;
-- a run over many people (payroll, reviews, bonuses): only by someone who sees all of them
create or replace function public.all_scope_need(p_emps uuid[]) returns void
language plpgsql stable security definer set search_path = public as $$
begin if not public.emps_scope_ok(p_emps) then raise exception 'هذه العملية على مستوى المنشأة كلها وتحتاج مستخدما يرى كل الفروع' using errcode = '42501'; end if; end $$;
revoke all on function public.emps_scope_ok(uuid[], boolean), public.emps_scope_need(uuid[], boolean), public.all_scope_need(uuid[]), public.users_scope_need(uuid, uuid[]), public.branches_scope_ok(uuid[]), public.branches_scope_need(uuid[]), public.rec_scope_need(text, uuid) from public, anon, authenticated;

do $$
declare r record; d text; body int; o oid; rec text := 'array(select zq.employee_id from public.%s zq where zq.id = %s)';
begin
  for r in select * from (values
    -- by the employee
    ('allowance_save', 'array[p_emp] || array(select zq.employee_id from public.employee_allowances zq where zq.id = p_id)', false),
    ('custody_save', 'array[p_emp] || array(select zq.employee_id from public.custody_items zq where zq.id = p_id)', false),
    ('att_device_reset', 'array[p_emp]', false), ('att_set', 'array[p_emp]', false), ('comp_credit', 'array[p_emp]', false), ('contract_add', 'array[p_emp]', false),
    ('dsr_log', 'array[p_emp]', false), ('dsr_anonymize', 'array[p_emp]', false), ('employee_delete', 'array[p_emp]', false), ('employee_jd_set', 'array[p_emp]', false),
    ('expat_set', 'array[p_emp]', false), ('payroll_carry_waive', 'array[p_emp]', false), ('payroll_set_line', 'array[p_emp]', false), ('wage_week_set_line', 'array[p_emp]', false),
    ('pen_open', 'array[p_emp]', false), ('salary_change', 'array[p_emp]', false), ('sign_request_create', 'array[p_emp]', false), ('welcome_emp_set', 'array[p_emp]', false),
    ('clearance_mark', 'array[p_emp]', true), ('feedback_request', 'array[p_employee]', true), ('review_propose', 'array[p_emp]', true),
    ('roster_assign', 'p_emps', false), ('roster_clear', 'p_emps', false),
    ('roster_apply', 'array(select nullif(zq->>''emp'', '''')::uuid from jsonb_array_elements(p_rows) zq) || array(select zq.id from public.employees zq where zq.department_id = p_dept)', false),
    ('transfer_save', 'array[nullif(p->>''employee'', '''')::uuid] || array(select zq.employee_id from public.sponsor_transfers zq where zq.id = p_id)', false),
    -- his account
    ('link_staff_login', 'array[p_employee]', false), ('staff_login_prepare', 'array[p_employee]', false), ('invite_member', 'array[p_employee]', false), ('reset_staff_password', 'array[p_employee]', false),
    ('staff_password_dismiss', format(rec, 'staff_password_requests', 'p_id'), false),
    -- by a record of his
    ('att_approve_ot', format(rec, 'attendance', 'p_id'), false), ('att_ot_to_comp', format(rec, 'attendance', 'p_att'), false),
    ('contract_make_indefinite', format(rec, 'contracts', 'p_id'), false), ('contract_renew', format(rec, 'contracts', 'p_id'), false),
    ('custody_return', format(rec, 'custody_items', 'p_id'), false), ('housing_adv_cancel', format(rec, 'housing_advances', 'p_id'), false), ('housing_adv_pay', format(rec, 'housing_advances', 'p_id'), false),
    ('leave_advance_cancel', format(rec, 'leave_advances', 'p_id'), false), ('leave_advance_pay', format(rec, 'leave_advances', 'p_id'), false), ('leave_advance_refund', format(rec, 'leave_advances', 'p_id'), false),
    ('leave_plan_cancel', format(rec, 'leave_plans', 'p_id'), false),
    ('pen_decide', format(rec, 'penalties', 'p_id'), false), ('pen_grievance_decide', format(rec, 'penalties', 'p_id'), false), ('pen_grieve', format(rec, 'penalties', 'p_id'), false), ('pen_investigate', format(rec, 'penalties', 'p_id'), false),
    ('exam_not_sat', format(rec, 'requests', 'p_id'), false), ('request_attach', format(rec, 'requests', 'p_id'), false), ('request_override', format(rec, 'requests', 'p_id'), false),
    ('resign_defer', format(rec, 'requests', 'p_id'), false), ('sick_verify', format(rec, 'requests', 'p_id'), false), ('sign_cancel', format(rec, 'signature_requests', 'p_id'), false),
    ('ticket_attach', format(rec, 'travel_tickets', 'p_id'), false), ('ticket_cancel', format(rec, 'travel_tickets', 'p_id'), false), ('ticket_pay', format(rec, 'travel_tickets', 'p_id'), false),
    ('visa_close', format(rec, 'exit_visas', 'p_id'), false), ('visa_record', format(rec, 'exit_visas', 'p_id'), false),
    ('fleet_fine_decide', 'array(select zq.emp_id from public.fleet_fines zq where zq.id = p_id)', false),
    ('decide_review', format(rec, 'reviews', 'p_id'), true),
    -- the reviewer named on the review writes it wherever the person works
    ('save_review', 'array(select zq.employee_id from public.reviews zq where zq.id = p_id and zq.reviewer_id is distinct from public.my_employee(zq.company_id))', true),
    ('review_mid_save', 'array(select zq.employee_id from public.reviews zq where zq.id = p_review and zq.reviewer_id is distinct from public.my_employee(zq.company_id))', true),
    ('review_comp_save', 'array(select zq.employee_id from public.reviews zq where zq.id = p_review and zq.reviewer_id is distinct from public.my_employee(zq.company_id))', true),
    -- many people at once
    ('review_apply', 'array(select zq.employee_id from public.salary_review_lines zq where zq.review_id = p_review)', false),
    ('department_shift_set', 'case when p_override then array(select zq.id from public.employees zq where zq.department_id = p_dept and zq.shift_id is not null) end', false),
    ('course_assign', 'case when coalesce(cardinality(p_emps), 0) > 0 then p_emps else array(select zq.id from public.employees zq where zq.company_id = (select zc.company_id from public.courses zc where zc.id = p_course) and zq.end_date is null) end', true)
  ) v(fn, ex, mgr) loop
    select p.oid into strict o from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = r.fn;
    d := pg_get_functiondef(o); continue when d ~ 'emps_scope_need\(';
    body := position('AS $function$' in d);
    if body = 0 or substr(d, body) !~* '\mbegin\M' then raise exception '0366: % is not as expected', r.fn; end if;
    execute left(d, body - 1) || regexp_replace(substr(d, body), '\mbegin\M', 'begin' || E'\n  perform public.emps_scope_need(' || replace(r.ex, '\', '\\') || case when r.mgr then ', true' else '' end || ');   -- 0366', 'i');
  end loop;
  -- files: a person outside his branches is «not found», as on his screens
  for r in select unnest(array['update_employees','import_documents','import_contracts']) fn loop
    select p.oid into strict o from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = r.fn;
    d := pg_get_functiondef(o); continue when d ~ 'mine uuid';
    if d !~ 'emp_no = trim\(coalesce\(r->>''emp_no'', ''''\)\)' or d !~ '\mdeclare ' then raise exception '0366: % is not as expected', r.fn; end if;
    d := regexp_replace(d, '\mdeclare ', 'declare sc uuid[] := public.branch_scope(p_company); mine uuid := public.my_employee(p_company); ');
    execute regexp_replace(d, '(select \* into e from public\.employees where company_id = p_company and emp_no = trim\(coalesce\(r->>''emp_no'', ''''\)\))', '\1 and (sc is null or branch_id = any(sc) or id = mine)');
  end loop;
end $$;
-- reading a person, a user, a branch or a record by its number: the same question first
do $$
declare r record; d text; body int; o oid; l text;
begin
  for r in select * from (values
    ('annual_leave_balance', 'emps_scope_need(array[p_emp], true)'), ('clearance_status', 'emps_scope_need(array[p_emp], true)'), ('comp_balance', 'emps_scope_need(array[p_emp], true)'), ('emp_annual_days', 'emps_scope_need(array[p_emp], true)'),
    ('ot_year_hours', 'emps_scope_need(array[p_emp], true)'), ('sick_preview', 'emps_scope_need(array[p_emp], true)'), ('per_diem_rate', 'emps_scope_need(array[p_emp], true)'), ('eos_for_employee', 'emps_scope_need(array[p_emp])'), ('pen_preview', 'emps_scope_need(array[p_emp])'), ('petty_open', 'emps_scope_need(array[p_employee])'), ('issue_letter', 'emps_scope_need(array[p_emp])'), ('kiosk_pin_set', 'emps_scope_need(array[p_emp])'),
    ('key_issue', 'emps_scope_need(array[p_emp])'), ('vehicle_out', 'emps_scope_need(array[nullif(p->>''employee'', '''')::uuid])'), ('support_save', 'emps_scope_need(array[nullif(p->>''employee_id'', '''')::uuid])'),
    ('set_member_access', 'users_scope_need(p_company, array[p_user])'), ('custom_role_assign', 'users_scope_need(p_company, array[p_user])'), ('member_branch_set', 'users_scope_need(p_company, array[p_user])'),
    ('att_device_save', 'branches_scope_need(array[p_branch] || array(select zq.branch_id from public.att_devices zq where zq.id = p_id))'), ('att_device_delete', 'rec_scope_need(''att_devices'', p_id)'),
    ('ground_end', 'rec_scope_need(''guard_rounds'', p_round)'), ('housing_ticket_act', 'rec_scope_need(''housing_tickets'', p_id)'), ('hse_act', 'rec_scope_need(''hse_assess'', p_id)'), ('hse_done', 'rec_scope_need(''hse_assess'', p_id)'), ('hse_review', 'rec_scope_need(''hse_assess'', p_id)'),
    ('maint_part_issue', 'rec_scope_need(''maint_orders'', p_order)'), ('mpass_cancel', 'rec_scope_need(''material_passes'', p_id)'), ('pen_grievance_dates', 'rec_scope_need(''penalties'', p_id)'), ('support_claim_save', 'rec_scope_need(''support_programs'', p_program)'),
    ('early_disc_info', 'branches_scope_need(array(select zq.branch_id from public.sales_invoices zq where zq.id = p_doc) || array(select zq.branch_id from public.purchase_bills zq where zq.id = p_doc))'),
    ('pay_with_discount', 'branches_scope_need(array(select zq.branch_id from public.sales_invoices zq where zq.id = p_doc) || array(select zq.branch_id from public.purchase_bills zq where zq.id = p_doc))'),
    ('void_sales_invoice', 'rec_scope_need(''sales_invoices'', p_id)'), ('prepay_apply', 'branches_scope_need(array(select zq.branch_id from public.sales_invoices zq where zq.id in (p_invoice, p_prepay)))'), ('void_purchase_bill', 'rec_scope_need(''purchase_bills'', p_id)'),
    ('dropship_deliver', 'rec_scope_need(''purchase_orders'', p_po)'), ('grn_post', 'rec_scope_need(''purchase_orders'', p_order)'), ('po_cancel', 'rec_scope_need(''purchase_orders'', p_id)'), ('po_confirm', 'rec_scope_need(''purchase_orders'', p_order)'), ('catalog_po', 'rec_scope_need(''requests'', p_request)'),
    ('blanket_close', 'rec_scope_need(''sales_blankets'', p_blanket)'), ('blanket_release', 'rec_scope_need(''sales_blankets'', p_blanket)'), ('capa_from_ticket', 'rec_scope_need(''service_tickets'', p_ticket)'), ('ticket_asset_set', 'rec_scope_need(''service_tickets'', p_ticket)'),
    ('cs_rma_invoice', 'rec_scope_need(''cs_rma'', p_rma)'), ('cs_rma_replace', 'rec_scope_need(''cs_rma'', p_rma)'), ('consign_set', 'rec_scope_need(''warehouses'', p_wh)'), ('warehouse_set_default', 'rec_scope_need(''warehouses'', p_id)'),
    -- whoever the request is waiting for, or who already decided on it, reads its steps
    ('request_timeline', 'emps_scope_need(array(select zq.employee_id from public.requests zq where zq.id = p_id and not coalesce(public.can_act(zq, zq.route[zq.step + 1]), false) and not exists(select 1 from public.request_actions za where za.request_id = zq.id and za.actor = (select auth.uid()))), true)'),
    ('payroll_prepare_continue', 'all_scope_need(array(select zq.employee_id from public.payroll_lines zq where zq.run_id = p_run))'),
    ('payroll_ot_fill', 'all_scope_need(array(select zq.employee_id from public.payroll_lines zq where zq.run_id = p_run))'),
    ('payroll_ot_requests', 'all_scope_need(array(select zq.employee_id from public.payroll_lines zq where zq.run_id = p_run))'),
    ('payroll_sign', 'all_scope_need(array(select zq.employee_id from public.payroll_lines zq where zq.run_id = p_run))'),
    ('payroll_return', 'all_scope_need(array(select zq.employee_id from public.payroll_lines zq where zq.run_id = p_run))'),
    ('payroll_solo_approve', 'all_scope_need(array(select zq.employee_id from public.payroll_lines zq where zq.run_id = p_run))'),
    ('payroll_approve', 'all_scope_need(array(select zq.employee_id from public.payroll_lines zq where zq.run_id = p_run))'),
    ('payroll_mark_paid', 'all_scope_need(array(select zq.employee_id from public.payroll_lines zq where zq.run_id = p_run))'),
    ('commission_to_payroll', 'all_scope_need(array(select zq.employee_id from public.payroll_lines zq where zq.run_id = p_run))'),
    ('bonus_plan_pay', 'all_scope_need(array(select zq.employee_id from public.bonus_lines zq where zq.plan_id = p_plan))'),
    ('review_approve', 'all_scope_need(array(select zq.employee_id from public.salary_review_lines zq where zq.review_id = p_review))'),
    ('wage_week_approve', 'all_scope_need(array(select zq.employee_id from public.wage_week_lines zq where zq.week_id = p_week))'),
    ('wage_week_mark_paid', 'all_scope_need(array(select zq.employee_id from public.wage_week_lines zq where zq.week_id = p_week))'),
    ('payroll_prepare', 'all_scope_need(array(select zq.id from public.employees zq where zq.company_id = p_company and (zq.end_date is null or zq.end_date >= make_date(p_year, p_month, 1)) and (p_group is null or zq.pay_group_id = p_group)))'),
    ('jd_approve', 'branches_scope_need(array(select nullif(zl->>''br'', '''')::uuid from public.journal_drafts zq, jsonb_array_elements(zq.lines) zl where zq.id = p_id and zq.created_by is distinct from (select auth.uid())))'),
    ('jd_delete', 'branches_scope_need(array(select nullif(zl->>''br'', '''')::uuid from public.journal_drafts zq, jsonb_array_elements(zq.lines) zl where zq.id = p_id and zq.created_by is distinct from (select auth.uid())))'),
    ('pay_oc_lock', 'all_scope_need(array(select zq.employee_id from public.pay_oc_lines zq where zq.run_id = p_run))'),
    ('pay_oc_approve', 'all_scope_need(array(select zq.employee_id from public.pay_oc_lines zq where zq.run_id = p_run))'),
    ('pay_oc_mark_paid', 'all_scope_need(array(select zq.employee_id from public.pay_oc_lines zq where zq.run_id = p_run))'),
    ('pay_oc_fill', 'all_scope_need(array(select zq.employee_id from public.pay_oc_lines zq where zq.run_id = p_run))'),
    ('payslip_mail_list', 'all_scope_need(array(select zq.employee_id from public.payroll_lines zq where zq.run_id = p_run))'),
    ('payslip_mail_mark', 'all_scope_need(array(select zq.employee_id from public.payroll_lines zq where zq.run_id = p_run))'),
    ('payslip_mail_queue', 'all_scope_need(array(select zq.employee_id from public.payroll_lines zq where zq.run_id = p_run))'),
    ('gosi_recon', 'all_scope_need(array(select zq.employee_id from public.payroll_lines zq where zq.run_id = p_run))'),
    ('bonus_plan_calc', 'all_scope_need(array(select zq.employee_id from public.bonus_lines zq where zq.plan_id = p_plan))'),
    ('review_summary', 'all_scope_need(array(select zq.employee_id from public.salary_review_lines zq where zq.review_id = p_review))'),
    ('pay_oc_fill_final', 'all_scope_need(array(select zq.employee_id from public.pay_oc_lines zq where zq.run_id = p_run) || array(select zq.employee_id from public.final_settlements zq where zq.id = p_settlement))'),
    ('pay_oc_fill_settlement', 'emps_scope_need(array[p_emp])'),
    ('order_cancel', 'rec_scope_need(''sales_orders'', p_id)'),
    ('order_invoice', 'rec_scope_need(''sales_orders'', p_order)'),
    ('quote_decide', 'rec_scope_need(''sales_orders'', p_id)'),
    ('quote_link_get', 'rec_scope_need(''sales_orders'', p_id)'),
    ('quote_to_order', 'rec_scope_need(''sales_orders'', p_id)'),
    ('delivery_post', 'rec_scope_need(''sales_orders'', p_order)'),
    ('delivery_void', 'rec_scope_need(''sales_orders'', (select zq.order_id from public.delivery_notes zq where zq.id = p_id))'),
    ('crm_link_quote', 'rec_scope_need(''sales_orders'', p_quote)'),
    ('po_budget', 'rec_scope_need(''purchase_orders'', p_order)'),
    ('po_bill', 'rec_scope_need(''purchase_orders'', p_order)'),
    ('consign_settle', 'rec_scope_need(''warehouses'', p_wh)'),
    ('cs_rma_vendor', 'rec_scope_need(''cs_rma'', p_rma)'),
    ('bad_debt_writeoff', 'rec_scope_need(''sales_invoices'', p_invoice)'),
    ('grn_void', 'branches_scope_need(array(select zo.branch_id from public.goods_receipts zq join public.purchase_orders zo on zo.id = zq.order_id where zq.id = p_id))'),
    ('member_grant_set', 'users_scope_need(p_company, array[p_user])'),
    ('it_asset_assign', 'emps_scope_need(array[p_emp])'),
    ('it_asset_return', 'emps_scope_need(array(select zq.employee_id from public.it_assets zq where zq.id = p_asset))'),
    ('fleet_fine_save', 'emps_scope_need(array[nullif(p->>''emp'', '''')::uuid])'),
    ('fleet_acc_save', 'emps_scope_need(array[nullif(p->>''emp'', '''')::uuid])'),
    ('leave_blackout_save', 'branches_scope_need(array[nullif(p_row->>''branch'', '''')::uuid])'),
    ('metric_alert_save', 'branches_scope_need(array[nullif(p->>''branch_id'', '''')::uuid])'),
    ('report_outsider_save', 'branches_scope_need(array[nullif(p->>''branch_id'', '''')::uuid])'),
    ('blanket_save', 'branches_scope_need(array[nullif(p_doc->>''branch'', '''')::uuid])'),
    ('onboard_template_save', 'branches_scope_need(array[nullif(p->>''branch_id'', '''')::uuid])'),
    ('succession_save', 'emps_scope_need(array[nullif(p_doc->>''incumbent'', '''')::uuid] || array(select (zq->>''emp'')::uuid from jsonb_array_elements(coalesce(p_doc->''successors'', ''[]'')) zq))'),
    ('opening_post', 'branches_scope_need(array(select zb.id from jsonb_array_elements(case when jsonb_typeof(p_rows) = ''array'' then p_rows else ''[]'' end) zq join public.branches zb on zb.company_id = p_company and (upper(zb.code) = upper(btrim(zq->>''branch'')) or zb.id::text = btrim(zq->>''branch''))))'),
    ('expense_flags', 'emps_scope_need(array(select zq.employee_id from public.requests zq where zq.id = p_request and not coalesce(public.can_act(zq, zq.route[zq.step + 1]), false) and not exists(select 1 from public.request_actions za where za.request_id = zq.id and za.actor = (select auth.uid()))), true)'),
    ('request_budget', 'emps_scope_need(array(select zq.employee_id from public.requests zq where zq.id = p_request and not coalesce(public.can_act(zq, zq.route[zq.step + 1]), false) and not exists(select 1 from public.request_actions za where za.request_id = zq.id and za.actor = (select auth.uid()))), true)'),
    ('pr_budget', 'emps_scope_need(array(select zq.employee_id from public.requests zq where zq.id = p_request and not coalesce(public.can_act(zq, zq.route[zq.step + 1]), false) and not exists(select 1 from public.request_actions za where za.request_id = zq.id and za.actor = (select auth.uid()))), true)')
  ) v(fn, st) loop
    select p.oid, g.lanname into strict o, l from pg_proc p join pg_language g on g.oid = p.prolang where p.pronamespace = 'public'::regnamespace and p.proname = r.fn;
    d := pg_get_functiondef(o); continue when d ~ '(emps|all|users|branches|rec)_scope_need\(';
    body := position('AS $function$' in d);
    if body = 0 or l = 'plpgsql' and substr(d, body) !~* '\mbegin\M' then raise exception '0366: % is not as expected', r.fn; end if;
    if l = 'sql' then d := left(d, body + length('AS $function$') - 1) || E'\n  select public.' || r.st || ';   -- 0366' || substr(d, body + length('AS $function$'));
    else d := left(d, body - 1) || regexp_replace(substr(d, body), '\mbegin\M', 'begin' || E'\n  perform public.' || replace(r.st, '\', '\\') || ';   -- 0366', 'i'); end if;
    execute d;
  end loop;
  -- the dashboard of HR: the lists by name (leave balances, overtime near the limit, compensatory hours) are of his branches
  d := pg_get_functiondef('public.hr_dashboard(uuid)'::regprocedure);
  if d !~ 'sc uuid' then
    if (length(d) - length(replace(d, 'where e.company_id = p_company and (e.end_date is null or e.end_date >= td) and ', ''))) / length('where e.company_id = p_company and (e.end_date is null or e.end_date >= td) and ') <> 3 then raise exception '0366: hr_dashboard is not as expected'; end if;
    execute replace(regexp_replace(d, '\mdeclare ', 'declare sc uuid[] := public.branch_scope(p_company); '), 'where e.company_id = p_company and (e.end_date is null or e.end_date >= td) and ', 'where e.company_id = p_company and (sc is null or e.branch_id = any(sc)) and (e.end_date is null or e.end_date >= td) and '); end if;
  -- a round of reviews started by someone limited holds his people (the others are added by who sees them); the sign-in list and the sign-in name answer for his people
  for r in select * from (values
    ('review_create', 'from public.employees e where e.company_id = p_company and', 'from public.employees e where e.company_id = p_company and public.emps_scope_ok(array[e.id]) and'),
    ('start_review_cycle', 'where e.company_id = p_company and', 'where e.company_id = p_company and public.emps_scope_ok(array[e.id]) and'),
    ('review_cycle_add', 'where e.company_id = c.company_id and', 'where e.company_id = c.company_id and public.emps_scope_ok(array[e.id]) and'),
    ('staff_logins', 'where m.company_id = p_company and m.employee_id is not null and', 'where m.company_id = p_company and m.employee_id is not null and (p_company in (select public.unscoped_cos()) or coalesce((p_company, m.employee_id) in (select z.company_id, z.employee_id from public.scoped_emps() z), false)) and'),
    ('staff_email', 'and public.is_member(p_company)', 'and public.is_member(p_company) and public.emps_scope_ok(array[p_employee], true)')
  ) v(fn, st, nw) loop
    select pg_get_functiondef(p.oid) into strict d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = r.fn;
    continue when position(r.nw in d) > 0;
    if position(r.st in d) = 0 then raise exception '0366: % is not as expected', r.fn; end if;
    execute replace(d, r.st, r.nw);
  end loop;
  -- the gate of the customer tickets, and the files of a request (asked inside a rule: an answer, not a refusal)
  d := pg_get_functiondef('public.cs_can_ticket(uuid)'::regprocedure);
  if d !~ 'branches_scope_ok' then
    if d !~ 'select public\.fin_can\(t\.company_id, ''sales''\)' then raise exception '0366: cs_can_ticket is not as expected'; end if;
    execute replace(replace(d, 'select public.fin_can(t.company_id, ''sales'')', 'select public.branches_scope_ok(array[t.branch_id]) and (public.fin_can(t.company_id, ''sales'')'), 'public.cs_my_team_ids()))', 'public.cs_my_team_ids())))'); end if;
  d := pg_get_functiondef('public.request_files_can(uuid)'::regprocedure);
  if d !~ 'emps_scope_ok' then
    if d !~ 'q\.kind <> ''leave''\s+and' then raise exception '0366: request_files_can is not as expected'; end if;
    execute regexp_replace(d, 'q\.kind <> ''leave''\s+and', 'q.kind <> ''leave'' and (public.emps_scope_ok(array[q.employee_id], true) or coalesce(public.can_act(q, q.route[q.step + 1]), false)) and'); end if;
end $$;
/* ================= 6. the files of a person ================= */
-- The papers themselves (passport, contract, custody, ticket, request) followed the role only: a limited HR officer read and deleted the
-- files of people he cannot see. They now follow their document's employee; the set is worked out once per query and does not depend on what
-- is hidden from him (0358), so HR with hidden ID numbers still adds a file.
create or replace function public.scoped_file_parents(p_kind text) returns setof uuid
language sql stable security definer set search_path = public as $$
  select d.id from public.employee_documents d join public.scoped_emps() z on z.company_id = d.company_id and z.employee_id = d.employee_id where p_kind = 'document'
  union all select d.id from public.contracts d join public.scoped_emps() z on z.company_id = d.company_id and z.employee_id = d.employee_id where p_kind = 'contract'
  union all select d.id from public.custody_items d join public.scoped_emps() z on z.company_id = d.company_id and z.employee_id = d.employee_id where p_kind = 'custody'
  union all select d.id from public.requests d join public.scoped_emps() z on z.company_id = d.company_id and z.employee_id = d.employee_id where p_kind = 'request'
$$;
revoke all on function public.scoped_file_parents(text) from public, anon;
grant execute on function public.scoped_file_parents(text) to authenticated;
do $$
declare r record; x text;
begin
  for r in select * from (values ('document_files', 'document_id', 'document'), ('contract_files', 'contract_id', 'contract'), ('custody_files', 'custody_id', 'custody'), ('travel_files', 'employee_id', '')) v(t, c, k) loop
    execute format('drop policy if exists branch_scope on public.%I', r.t);
    x := case when r.k = '' then '(company_id, employee_id) in (select z.company_id, z.employee_id from public.scoped_emps() z)' else format('%I in (select public.scoped_file_parents(%L))', r.c, r.k) end;
    execute format('create policy branch_scope on public.%I as restrictive for all using (company_id in (select public.unscoped_cos()) or %s) with check (company_id in (select public.unscoped_cos()) or %s)', r.t, x, x);
  end loop;
end $$;
do $$
declare q text := (select qual from pg_policies where schemaname = 'public' and tablename = 'request_attachments' and policyname = 'ra_read'); a text := '(company_id IN ( SELECT role_cos(ARRAY[''owner''::text, ''admin''::text, ''hr''::text]) AS role_cos))';
begin
  if q ~ 'scoped_file_parents' then return; end if;
  if position(a in q) = 0 then raise exception '0366: the rule of request_attachments is not as expected'; end if;
  execute 'alter policy ra_read on public.request_attachments using (' || replace(q, a, '(' || a || ' and (company_id in (select public.unscoped_cos()) or request_id in (select public.scoped_file_parents(''request''))))') || ')';
end $$;
notify pgrst, 'reload schema';
