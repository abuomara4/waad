-- 0367: the Saudi day everywhere, an HR officer limited to branches adds people in his branches only, a fast expiry list (2026-12-26).
-- 1. HR limited to branches: adding an employee (form, import, hiring a candidate) needs one of his branches; he moves nobody out of or into
--    a branch he does not hold. Finance has no way to add employees.
-- 2. doc_alerts: the same rows in well under a second at 5,000 people.
-- 3. «Today» is Riyadh's day whatever the time zone of the session or the server: 0087 set the database to Riyadh, but a connection, a pooler
--    or a role setting can still say UTC, and then current_date is yesterday until 03:00.

/* ================= 1. HR limited to branches ================= */
-- Raises when a limited HR or finance member would leave an employee outside his branches. p_new = the branch after; p_old = the branch
-- before (p_ins: a new employee). An approval by a manager who is neither HR nor finance is not concerned (his step of the request route).
create or replace function public.emp_branch_need(p_company uuid, p_ins boolean, p_old uuid, p_new uuid) returns void
language plpgsql stable security definer set search_path = public as $$
declare sc uuid[];
begin
  if (select auth.uid()) is null or not coalesce(public.has_role(p_company, array['hr','finance']), false) then return; end if;
  sc := public.branch_scope(p_company);
  if sc is null then return; end if;
  if p_ins then
    if not coalesce(p_new = any(sc), false) then raise exception 'اختر للموظف فرعا من فروعك' using errcode = '42501'; end if;
  elsif not coalesce(p_old = any(sc), false) or not coalesce(p_new = any(sc), false) then
    raise exception 'النقل من فرع خارج فروعك أو إليه يقوم به المالك أو من لا يقيده فرع' using errcode = '42501';
  end if;
end $$;
create or replace function public.employees_branch_need() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then perform public.emp_branch_need(new.company_id, true, null, new.branch_id);
  -- a scheduled change was checked when it was scheduled (job_change_schedule); any HR officer may open the page that applies it. A transfer
  -- request was filed by someone and goes through its route: whoever takes the last step finishes it (move_apply)
  elsif new.branch_id is distinct from old.branch_id and coalesce(current_setting('waad.job_source', true), '') <> 'scheduled' and coalesce(current_setting('waad.move_ok', true), '') <> 'on' then
    perform public.emp_branch_need(new.company_id, false, old.branch_id, new.branch_id);
  end if;
  return new;
end $$;
revoke all on function public.emp_branch_need(uuid, boolean, uuid, uuid), public.employees_branch_need() from public, anon, authenticated;
drop trigger if exists employees_branch_need on public.employees;
create trigger employees_branch_need before insert or update of branch_id on public.employees for each row execute function public.employees_branch_need();

-- The rule compared the id with the people already stored, so a new row never passed: HR with a limit could not add anyone from the form.
-- Same people as scoped_emps(): those of his branches and himself.
alter policy branch_scope on public.employees
  using (company_id in (select public.unscoped_cos()) or (company_id, branch_id) in (select s_.company_id, s_.branch_id from public.scoped_branches() s_) or id in (select public.my_emp_ids()))
  with check (company_id in (select public.unscoped_cos()) or (company_id, branch_id) in (select s_.company_id, s_.branch_id from public.scoped_branches() s_) or id in (select public.my_emp_ids()));

select public.fp_rebuild();   -- the masked view copies the rule

create or replace function pg_temp.patch(p_fn text, p_old text, p_new text) returns void language plpgsql as $$
declare d text; o oid;
begin
  select oid into strict o from pg_proc where pronamespace = 'public'::regnamespace and proname = p_fn;
  d := pg_get_functiondef(o); if position(p_new in d) > 0 then return; end if;   -- run before
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> 1 then raise exception '0367: % is not as expected: %', p_fn, p_old; end if;
  execute replace(d, p_old, p_new);
end $$;
-- import: the branch comes with the row itself, not after it
select pg_temp.patch('import_employees', 'declare r jsonb; ln text; dep uuid;', 'declare sc uuid[] := public.branch_scope(p_company); br uuid; r jsonb; ln text; dep uuid;');
select pg_temp.patch('import_employees', $a$    dep := null;
$a$, $b$    dep := null; br := null;
    if public.hr4_txt(r->>'branch', 120) is not null then   -- 0367
      select id into br from public.branches where company_id = p_company and (code = public.hr4_txt(r->>'branch', 120) or name = public.hr4_txt(r->>'branch', 120) or name_en = public.hr4_txt(r->>'branch', 120)) limit 1;
      if br is null then raise exception '%الفرع «%» غير موجود', ln, r->>'branch'; end if;
      if sc is not null and not br = any(sc) then raise exception '%الفرع خارج فروعك', ln using errcode = '42501'; end if;
    elsif sc is not null then raise exception '%اختر للموظف فرعا من فروعك', ln using errcode = '42501'; end if;
$b$);
select pg_temp.patch('import_employees', 'iban, phone, email, full_name_en, job_title_en)', 'iban, phone, email, full_name_en, job_title_en, branch_id)');
select pg_temp.patch('import_employees', $a$nullif(trim(r->>'job_title_en'), ''));$a$, $b$nullif(trim(r->>'job_title_en'), ''), br);$b$);
-- hiring a candidate: with his branch
select pg_temp.patch('hire_candidate', $a$  if nullif(p_emp->>'manager_id', '') is not null and$a$, $b$  if nullif(p_emp->>'branch_id', '') is not null and not exists(select 1 from public.branches where id = (p_emp->>'branch_id')::uuid and company_id = c.company_id) then raise exception 'الفرع غير موجود'; end if;
  if nullif(p_emp->>'manager_id', '') is not null and$b$);
select pg_temp.patch('hire_candidate', 'phone, email, full_name_en, job_title_en)', 'phone, email, full_name_en, job_title_en, branch_id)');
select pg_temp.patch('hire_candidate', $a$then o.title_en end)$a$, $b$then o.title_en end, nullif(p_emp->>'branch_id', '')::uuid)$b$);
select pg_temp.patch('job_change_schedule', $a$  insert into public.job_changes($a$, $b$  if p_new ? 'branch_id' and nullif(p_new->>'branch_id', '')::uuid is distinct from e.branch_id then perform public.emp_branch_need(co, false, e.branch_id, nullif(p_new->>'branch_id', '')::uuid); end if;   -- 0367
  insert into public.job_changes($b$);

select pg_temp.patch('move_apply', $a$  update public.employees set$a$, $b$  perform set_config('waad.move_ok', 'on', true);   -- 0367
  update public.employees set$b$);
select pg_temp.patch('move_apply', $a$  perform set_config('waad.sal_on', '', true); perform set_config('waad.sal_reason', '', true);$a$, $b$  perform set_config('waad.sal_on', '', true); perform set_config('waad.sal_reason', '', true); perform set_config('waad.move_ok', '', true);$b$);
-- a request without any step is approved as it is filed: there the one who files it is the one who moves
select pg_temp.patch('request_file', $a$  if cardinality(rt) = 0 then perform$a$, $b$  if cardinality(rt) = 0 and v_br is not null and v_br is distinct from e.branch_id then perform public.emp_branch_need(p_company, false, e.branch_id, v_br); end if;   -- 0367
  if cardinality(rt) = 0 then perform$b$);

/* ================= 2. the expiry list ================= */
-- The end of probation asked, per person and per day of the probation, two questions, and before that who is asking. Now: the calculation
-- on its own (counting the distinct days), and only for those whose end can fall in the period.
create or replace function public.probation_end_calc(p_emp uuid) returns date
language plpgsql stable security definer set search_path = public as $$
declare e record; ex int := 0; prev int := -1; fin date;
begin
  select id, company_id, branch_id, hire_date, probation_end into e from public.employees where id = p_emp;
  if e.probation_end is null then return null; end if;
  while ex <> prev loop
    prev := ex; fin := e.probation_end + ex;
    select count(*) into ex from (
      select h.day from public.holidays h where h.company_id = e.company_id and h.day between e.hire_date and fin and (h.branch_ids is null or e.branch_id = any(h.branch_ids))
      union
      select greatest(q.from_date, e.hire_date) + g from public.requests q cross join lateral generate_series(0, least(q.to_date, fin) - greatest(q.from_date, e.hire_date)) g
       where q.employee_id = e.id and q.kind = 'leave' and q.sub = 'sick' and q.status = 'approved' and q.from_date <= fin and q.to_date >= e.hire_date) z;
  end loop;
  return e.probation_end + ex;
end $$;
revoke all on function public.probation_end_calc(uuid) from public, anon, authenticated;
do $$
declare d text := pg_get_functiondef('public.probation_effective_end(uuid)'::regprocedure); i int := position('  while ex <> prev loop' in d); j int := position('  return e.probation_end + ex;' in d);
begin
  if d ~ 'probation_end_calc' then return; end if;
  if i = 0 or j < i then raise exception '0367: probation_effective_end is not as expected'; end if;
  d := replace(left(d, i - 1) || '  return public.probation_end_calc(p_emp);   -- 0367' || substr(d, j + length('  return e.probation_end + ex;')), 'e public.employees; ex int := 0; prev int := -1; fin date;', 'e public.employees;');
  execute d;
end $$;
CREATE OR REPLACE FUNCTION public.doc_alerts(p_company uuid, p_within integer DEFAULT 90)
 RETURNS TABLE(employee_id uuid, kind text, ref_id uuid, label text, ref_no text, due date, days_left integer, level text, note text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare td date := public.riyadh_today(); hid boolean := false;
begin
  if not (public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_emp')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  hid := 'id' = any(public.fp_kinds(p_company, null));   -- asked once; a person's own number stays shown, as in fp_doc
  return query
  with act as materialized (select * from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= td) and (p_company in (select public.unscoped_cos()) or ((p_company, e.id) IN (SELECT s_.company_id, s_.employee_id FROM public.scoped_emps() s_)))),
  docs as (
    select d.employee_id, 'doc'::text kind, d.id ref_id, d.doc_type label, case when hid and not d.employee_id in (select public.my_emp_ids()) then public.fp_mask(d.doc_no) else d.doc_no end ref_no, d.expiry_date due, null::text note
    from public.employee_documents d join act on act.id = d.employee_id
    where d.expiry_date is not null and d.expiry_date <= td + p_within
      and not exists(select 1 from public.employee_documents n where n.employee_id = d.employee_id and n.doc_type = d.doc_type and n.doc_type <> 'other'
                     and n.expiry_date > d.expiry_date)),
  con as (
    select c.employee_id, 'contract'::text kind, c.id ref_id, 'contract'::text label, null::text ref_no, c.end_date due,
      case when not act.is_saudi then 'م37: إذا استمر العمل بعد انتهائه عُدّ متجدداً لمدة مماثلة'
           when (c.renewal_no >= 3 or c.end_date >= c.first_start + interval '4 years' - interval '1 day') then 'م55/2: الاستمرار بعده يحوّله إلى غير محدد المدة'
           when c.renewal_clause then 'يتجدد تلقائياً للمدة المتفق عليها — م55/2'
           else 'م55/1: الاستمرار بعده يجعله غير محدد المدة' end note
    from public.contracts c join act on act.id = c.employee_id
    where c.status = 'active' and c.contract_type = 'fixed' and c.end_date <= td + p_within),
  miss as (
    select act.id employee_id, 'missing'::text kind, null::uuid ref_id, t.k label, null::text ref_no, null::date due, null::text note
    from act cross join (values ('iqama'), ('work_permit')) t(k)
    where not act.is_saudi and not exists(select 1 from public.employee_documents d where d.employee_id = act.id and d.doc_type = t.k)
    union all
    select act.id, 'missing'::text, null::uuid, 'contract'::text, null::text, null::date, null::text from act
    where not exists(select 1 from public.contracts c where c.employee_id = act.id and c.status = 'active')),
  -- statutory dates HR must act on: the end of probation (Reg. Art. 19: extended by holidays and sick days)
  prob as (
    select act.id employee_id, 'probation'::text kind, null::uuid ref_id, 'probation'::text label, null::text ref_no, pe.d due,
           'م53: قرّر التثبيت أو الإنهاء قبل نهايتها'::text note
    from (select a.* from act a where a.probation_end <= td + p_within
            -- holidays and sick days can only push the end later, by at most their number: whoever cannot reach today is left out
            and a.probation_end + (select count(*) from public.holidays h where h.company_id = p_company and h.day between a.hire_date and td + p_within)::int
              + coalesce((select sum(least(q.to_date, td + p_within) - greatest(q.from_date, a.hire_date) + 1) from public.requests q
                           where q.employee_id = a.id and q.kind = 'leave' and q.sub = 'sick' and q.status = 'approved'
                             and q.from_date <= td + p_within and q.to_date >= greatest(q.from_date, a.hire_date)), 0)::int >= td) act
      cross join lateral (select public.probation_end_calc(act.id) d) pe
    where act.probation_end is not null and pe.d between td and td + p_within),
  -- five years of service: annual leave becomes 30 days (Art. 109) and end-of-service a full month per year after (Art. 84)
  svc as (
    select act.id employee_id, 'service5'::text kind, null::uuid ref_id, 'service5'::text label, null::text ref_no, (act.hire_date + interval '5 years')::date due,
           'م109: تصبح الإجازة السنوية 30 يوماً — م84: أجر شهر عن كل سنة بعد الخمس'::text note
    from act where (act.hire_date + interval '5 years')::date between td and td + p_within)
  select x.employee_id, x.kind, x.ref_id, x.label, x.ref_no, x.due, (x.due - td)::int,
    case when x.due is null then 'missing' when x.due < td then 'expired' when x.due <= td + 30 then 'd30' when x.due <= td + 60 then 'd60' else 'd90' end,
    x.note
  from (select * from docs union all select * from con union all select * from miss union all select * from prob union all select * from svc) x
  order by x.due nulls last, x.employee_id;
end $function$;

/* ================= 3. the Saudi day ================= */
-- a. current_date in functions and defaults → riyadh_today() (stable and inlined like current_date, so plans and indexes stay the same).
do $$
declare r record; d text; n int := 0; k int := 0;
begin
  for r in select p.oid, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.prolang in (select oid from pg_language where lanname in ('sql','plpgsql'))
              and pg_get_functiondef(p.oid) ~* '\mcurrent_date\M' loop
    d := regexp_replace(pg_get_functiondef(r.oid), '\mcurrent_date\M', 'public.riyadh_today()', 'gi');
    execute d; n := n + 1;
  end loop;
  for r in select c.oid::regclass t, a.attname, pg_get_expr(x.adbin, x.adrelid) e from pg_attrdef x join pg_class c on c.oid = x.adrelid join pg_attribute a on a.attrelid = x.adrelid and a.attnum = x.adnum
            where c.relnamespace = 'public'::regnamespace and pg_get_expr(x.adbin, x.adrelid) ~* '\mcurrent_date\M' loop
    execute format('alter table %s alter column %I set default %s', r.t, r.attname, regexp_replace(r.e, '\mcurrent_date\M', 'public.riyadh_today()', 'gi')); k := k + 1;
  end loop;
  raise notice 'Saudi day: % functions, % defaults', n, k;
end $$;
-- b. functions that turn a stored moment into a day (created_at::date), a day into a moment (created_at >= p_from) or read a time typed without
--    a zone: they run in Riyadh time. Durations between two moments (extract epoch, token expiry, rate limits) do not depend on a zone.
do $$
declare r record; n int := 0;
begin
  for r in select p.oid::regprocedure s from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.proname = any(string_to_array('apply_deemed_resignations appr_stats approvals_report area_changes att_device_push att_face_queue audit_report_figures auditor_read capex_overview capex_position ccm_scan cs_dashboard csat_summary cycle_count_due day_brief dept_figs dept_work_figs dept_work_trend exit_results expense_flags field_changes field_changes_page field_job_save fj_assign fleet_acc_save fleet_fine_save fleet_trip_log fleet_trip_request ga_board grc_dashboard health_rows hr_analytics_plus hr_sub_figs inspection_act inspection_request it_dashboard it_release_save it_reviews_auto it_sla_report it_spend kudos_wall legal_hold_guard legal_hold_on legal_kpis legal_report loss_sources maint_order_save maint_order_step mkt_mail_left month_close_status monthly_report oee_prefill on_request_approved own_dept_figs own_dept_trend owner_report owner_report_d permit_save platform_activity platform_law_firms platform_references platform_referrals platform_status_note_save pr_hiring prof_rule_of push_due qc_supplier_stats qms_inputs quality_dashboard rep_360 rep_list report_fill report_hr_sum report_tasks resign_defer safety_insp_due sanction_alerts sec_report shop_order_delivered sl_create sl_order_put sl_refresh_done spend_summary strat_snapshot supplier_scores training_cost_report visitor_contractors visitor_page visitor_report wages_late wps_index wps_index_sys year_review year_review_core', ' ')) loop
    execute format('alter function %s set timezone to %L', r.s, 'Asia/Riyadh'); n := n + 1;
  end loop;
  raise notice 'Saudi time: % functions', n;
end $$;
