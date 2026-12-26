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
-- import, update file). A former employee hired again under a new number is fine. Records already doubled stay until their number is edited.
create or replace function public.employees_one_id() returns trigger language plpgsql security definer set search_path = public as $$
declare o public.employees;
begin
  if new.national_id is null or new.national_id = '' then return new; end if;
  select * into o from public.employees e where e.company_id = new.company_id and e.national_id = new.national_id and e.id <> new.id
     and (e.end_date is null or e.end_date >= new.hire_date) and (new.end_date is null or new.end_date >= e.hire_date) limit 1;
  if found then
    raise exception 'رقم الهوية مسجّل لموظف آخر على رأس العمل%', case when public.emp_branch_ok(new.company_id, o.id) then ' (الرقم الوظيفي ' || o.emp_no || ')' else '' end using errcode = '23505'; end if;
  return new;
end $$;
revoke all on function public.employees_one_id() from public, anon, authenticated;
create index if not exists employees_national_id on public.employees(company_id, national_id) where national_id is not null;
drop trigger if exists employees_one_id on public.employees;
create trigger employees_one_id before insert or update of national_id on public.employees for each row execute function public.employees_one_id();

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
notify pgrst, 'reload schema';
