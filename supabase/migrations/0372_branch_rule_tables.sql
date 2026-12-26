-- 0372: the tables with an employee, a user or a branch that had no branch rule of their own (2026-12-26).
-- Someone limited to branches read, and in places changed or deleted, rows of people he cannot see: letters, custody, tickets, visas, fines,
-- commissions, offers, permissions, password requests… and the papers behind them. One restrictive rule per table, worked out as a set once
-- per statement (0219, 0366). It only narrows what a limited person sees; nobody without a limit is concerned. He keeps what is his own, what
-- belongs to the people he manages, and what waits for him.
-- Left open on purpose: see the lists in supabase/tests/40_branch_probe.sql (teams, rooms, price of a colleague's name…).

/* ================= 1. the sets ================= */
-- the people a limited person reaches: those of his branches, himself, and whoever reports to him directly (in any branch)
create or replace function public.scoped_people() returns setof uuid language sql stable security definer set search_path = public as $$
  select z.employee_id from public.scoped_emps() z
  union
  select e.id from public.members m join public.employees e on e.company_id = m.company_id and e.manager_id = m.employee_id
   where m.user_id = (select auth.uid()) and m.employee_id is not null and public.branch_scope(m.company_id) is not null
$$;
-- their accounts, and his own, company by company. An account without an employee record belongs to the branches written on it
create or replace function public.scoped_users() returns table(company_id uuid, user_id uuid) language sql stable security definer set search_path = public as $$
  select m.company_id, m.user_id from public.members m where m.user_id = (select auth.uid()) or m.employee_id in (select public.scoped_people())
  union
  select t.company_id, t.user_id from public.members t join public.members me on me.company_id = t.company_id and me.user_id = (select auth.uid())
   where t.employee_id is null and coalesce(nullif(t.branches, '{}'), array[t.branch_id]) && public.branch_scope(me.company_id)
$$;
-- the keys of his branches, whoever holds them
create or replace function public.scoped_keys() returns setof uuid language sql stable security definer set search_path = public as $$
  select k.id from public.key_register k where k.branch_id in (select public.scoped_branch_ids())
$$;
-- the records of his people in a table whose rows may be hidden from him for another reason (0358), for the papers and lines behind them
create or replace function public.scoped_rows(p_table text) returns setof uuid language sql stable security definer set search_path = public as $$
  with p as materialized (select public.scoped_people() id), c as materialized (select m.company_id id from public.members m where m.user_id = (select auth.uid()) and public.branch_scope(m.company_id) is not null)
  select t.id from public.candidates t where p_table = 'candidates' and t.company_id in (select id from c) and (t.employee_id is null or t.employee_id in (select id from p))
  union all select t.id from public.fleet_fines t where p_table = 'fleet_fines' and t.company_id in (select id from c) and (t.emp_id is null or t.emp_id in (select id from p))
  union all select t.id from public.fleet_accidents t where p_table = 'fleet_accidents' and t.company_id in (select id from c) and (t.emp_id is null or t.emp_id in (select id from p))
  union all select t.id from public.vehicle_handovers t where p_table = 'vehicle_handovers' and t.company_id in (select id from c) and t.employee_id in (select id from p)
  union all select t.id from public.petty_funds t where p_table = 'petty_funds' and t.company_id in (select id from c) and t.employee_id in (select id from p)
$$;
-- approvals of another branch that wait for him, or that he (or his deputy for him) already decided: those of his branches pass without asking
create or replace function public.appr_my_ids() returns setof uuid language sql stable security definer set search_path = public as $$
  select p.id from public.appr_requests p where p.status = 'pending' and p.company_id in (select m.company_id from public.members m where m.user_id = (select auth.uid())) and p.branch_id not in (select public.scoped_branch_ids()) and public.appr_can_act(p)
  union select a.request_id from public.appr_actions a where (select auth.uid()) in (a.actor, a.for_user)
$$;
-- the projects he manages
create or replace function public.led_projects() returns setof uuid language sql stable security definer set search_path = public as $$
  select p.id from public.projects p where p.manager_id in (select public.my_emp_ids()) and public.module_on(p.company_id, 'proj')
$$;
revoke all on function public.scoped_people(), public.scoped_users(), public.scoped_keys(), public.scoped_rows(text), public.appr_my_ids(), public.led_projects() from public, anon;
grant execute on function public.scoped_people(), public.scoped_users(), public.scoped_keys(), public.scoped_rows(text), public.appr_my_ids(), public.led_projects() to authenticated;

/* ================= 2. one rule per table ================= */
do $$
declare r record; x text; c text;
begin
  for r in select * from (values
    -- by the person. A row of nobody yet (a candidate, a fine without a driver) belongs to the company
    ('candidates', 'employee_id is null or employee_id in (select public.scoped_people())', 'all'), ('clearance_marks', 'employee_id in (select public.scoped_people())', 'all'),
    ('commission_plans', 'employee_id is null or employee_id in (select public.scoped_people())', 'all'), ('commissions', 'employee_id in (select public.scoped_people())', 'all'), ('comp_credits', 'employee_id in (select public.scoped_people())', 'all'),
    ('course_assignments', 'employee_id in (select public.scoped_people())', 'all'), ('course_attempts', 'employee_id in (select public.scoped_people())', 'all'), ('custody', 'employee_id in (select public.scoped_people())', 'all'),
    ('exit_visas', 'employee_id in (select public.scoped_people())', 'all'), ('expat_recruits', 'employee_id is null or employee_id in (select public.scoped_people())', 'all'),
    ('fleet_accidents', 'emp_id is null or emp_id in (select public.scoped_people())', 'all'), ('fleet_fines', 'emp_id is null or emp_id in (select public.scoped_people())', 'all'),
    ('job_offers', 'employee_id is null or employee_id in (select public.scoped_people())', 'all'), ('key_issues', 'employee_id in (select public.scoped_people()) or key_id in (select public.scoped_keys())', 'all'), ('letters', 'employee_id in (select public.scoped_people())', 'all'),
    ('mo_op_logs', 'employee_id is null or employee_id in (select public.scoped_people()) or by_user = (select auth.uid())', 'all'), ('onboarding_marks', 'employee_id in (select public.scoped_people())', 'all'),
    ('payroll_carry_waivers', 'employee_id in (select public.scoped_people())', 'all'), ('petty_funds', 'employee_id in (select public.scoped_people())', 'all'), ('policy_ack_log', 'employee_id in (select public.scoped_people())', 'all'),
    ('policy_exceptions', 'employee_id is null or employee_id in (select public.scoped_people()) or requested_by = (select auth.uid())', 'all'), ('safety_talk_att', 'employee_id in (select public.scoped_people())', 'all'),
    ('signature_requests', 'employee_id in (select public.scoped_people())', 'all'), ('staff_password_requests', 'employee_id in (select public.scoped_people())', 'all'),
    ('training_attendees', 'employee_id in (select public.scoped_people())', 'all'), ('travel_tickets', 'employee_id in (select public.scoped_people())', 'all'), ('vehicle_handovers', 'employee_id in (select public.scoped_people())', 'all'),
    -- a store request also waits for the store it asks from; hours also for the manager of the project
    ('supply_reqs', 'employee_id is null or employee_id in (select public.scoped_people()) or requester = (select auth.uid()) or warehouse_id in (select public.scoped_wh_ids())', 'all'),
    ('timesheets', 'employee_id in (select public.scoped_people()) or project_id in (select public.led_projects())', 'all'),
    -- an invitation not tied to an employee belongs to who sent it
    ('invites', 'employee_id in (select public.scoped_people()) or created_by = (select auth.uid())', 'all'),
    -- by the account
    ('members', '(company_id, user_id) in (select z.company_id, z.user_id from public.scoped_users() z)', 'all'), ('member_perms', '(company_id, user_id) in (select z.company_id, z.user_id from public.scoped_users() z)', 'all'), ('member_grants', '(company_id, user_id) in (select z.company_id, z.user_id from public.scoped_users() z)', 'all'),
    ('announcement_reads', '(company_id, user_id) in (select z.company_id, z.user_id from public.scoped_users() z)', 'all'), ('guide_quiz_results', '(company_id, user_id) in (select z.company_id, z.user_id from public.scoped_users() z)', 'all'), ('pos_parked', '(company_id, user_id) in (select z.company_id, z.user_id from public.scoped_users() z)', 'all'),
    -- by the branch; without a branch it is the company's
    ('appr_requests', 'branch_id is null or branch_id in (select public.scoped_branch_ids()) or maker = (select auth.uid()) or id in (select public.appr_my_ids())', 'all'),
    ('key_register', 'branch_id is null or branch_id in (select public.scoped_branch_ids()) or id in (select i.key_id from public.key_issues i where i.employee_id in (select public.my_emp_ids()))', 'all'),
    ('leave_blackouts', 'branch_id is null or branch_id in (select public.scoped_branch_ids()) or branch_id in (select e.branch_id from public.employees e where e.id in (select public.my_emp_ids()))', 'all'),
    ('onboard_templates', 'branch_id is null or branch_id in (select public.scoped_branch_ids())', 'all'), ('workflow_routes', 'branch_id is null or branch_id in (select public.scoped_branch_ids())', 'all'),
    ('zatca_units', 'branch_id is null or branch_id in (select public.scoped_branch_ids())', 'all'),
    ('safety_talks', 'branch_id is null or branch_id in (select public.scoped_branch_ids()) or id in (select a.talk_id from public.safety_talk_att a where a.employee_id in (select public.my_emp_ids()))', 'all'),
    ('trainings', 'branch_id is null or branch_id in (select public.scoped_branch_ids()) or id in (select a.training_id from public.training_attendees a where a.employee_id in (select public.my_emp_ids()))', 'all'),
    -- read by everybody in the company (where one may punch in, the company's objectives), written for his own only
    ('work_sites', 'branch_id is null or branch_id in (select public.scoped_branch_ids())', 'write'), ('okr_objectives', 'employee_id is null or employee_id in (select public.scoped_people())', 'write'),
    ('okr_key_results', 'objective_id in (select o.id from public.okr_objectives o where o.employee_id is null or o.employee_id in (select public.scoped_people()))', 'write'),
    -- the papers and the lines behind such a row
    ('candidate_files', 'candidate_id in (select public.scoped_rows(''candidates''))', 'all'), ('candidate_scores', 'candidate_id in (select public.scoped_rows(''candidates''))', 'all'), ('candidate_checks', 'candidate_id in (select public.scoped_rows(''candidates''))', 'all'),
    ('candidate_tests', 'candidate_id in (select public.scoped_rows(''candidates''))', 'all'), ('interview_slots', 'candidate_id is null or candidate_id in (select public.scoped_rows(''candidates'')) or interviewers && array(select public.my_emp_ids())', 'all'),
    ('job_referrals', 'candidate_id is null or candidate_id in (select public.scoped_rows(''candidates'')) or referrer_id in (select public.scoped_people())', 'all'), ('mail_applications', 'candidate_id is null or candidate_id in (select public.scoped_rows(''candidates''))', 'all'),
    ('fleet_files', '(fine_id is null or fine_id in (select public.scoped_rows(''fleet_fines''))) and (accident_id is null or accident_id in (select public.scoped_rows(''fleet_accidents'')))', 'all'),
    ('vehicle_files', 'handover_id is null or handover_id in (select public.scoped_rows(''vehicle_handovers''))', 'all'), ('petty_claims', 'fund_id in (select public.scoped_rows(''petty_funds''))', 'all'),
    ('supply_req_lines', 'req_id in (select q.id from public.supply_reqs q)', 'all'), ('appr_actions', 'request_id in (select q.id from public.appr_requests q)', 'all'),
    ('purchase_bill_files', 'bill_id in (select b.id from public.purchase_bills b)', 'all'), ('company_document_files', 'company_document_id in (select d.id from public.company_documents d)', 'all')
  ) v(t, x, k) loop
    x := '(company_id in (select public.unscoped_cos()) or ' || r.x || ')';
    foreach c in array case when r.k = 'all' then array['all'] else array['insert', 'update', 'delete'] end loop
      execute format('drop policy if exists %I on public.%I', 'branch_scope' || case when c = 'all' then '' else '_' || c end, r.t);
      execute format('create policy %I on public.%I as restrictive for %s to authenticated', 'branch_scope' || case when c = 'all' then '' else '_' || c end, r.t, c)
        || case when c <> 'insert' then ' using (' || x || ')' else '' end || case when c <> 'delete' then ' with check (' || x || ')' else '' end;
    end loop;
  end loop;
end $$;
-- a rule that names the person himself also waits for his second factor and his open account (0364); these two had none
do $$
declare t text; x text := '(company_id is null or ((select public.aal_ok()) and company_id not in (select public.shut_cos())))';
begin
  foreach t in array array['invites', 'mo_op_logs'] loop
    execute format('drop policy if exists person_open on public.%I', t);
    execute format('create policy person_open on public.%I as restrictive for all to authenticated using %s with check %s', t, x, x);
  end loop;
end $$;

/* ================= 3. the functions on these tables ================= */
-- a fine or an accident names its driver as emp_id
do $$
declare d text := pg_get_functiondef('public.rec_scope_need(text, uuid)'::regprocedure); a text := 'if j->>''employee_id'' is not null then perform public.emps_scope_need(array[(j->>''employee_id'')::uuid], true);';
begin
  if d ~ 'coalesce\(j->>''employee_id'', j->>''emp_id''\)' then return; end if;
  if position(a in d) = 0 then raise exception '0372: rec_scope_need is not as expected'; end if;
  execute replace(d, a, 'if coalesce(j->>''employee_id'', j->>''emp_id'') is not null then perform public.emps_scope_need(array[coalesce(j->>''employee_id'', j->>''emp_id'')::uuid], true);');
end $$;
do $$
declare r record; d text; b int; o oid;
begin
  for r in select * from (values
    ('cand_check_save', 'rec_scope_need(''candidates'', p_cand)'),
    ('cand_checks_default', 'rec_scope_need(''candidates'', p_cand)'),
    ('cand_test_send', 'rec_scope_need(''candidates'', p_cand)'),
    ('hire_candidate', 'rec_scope_need(''candidates'', p_cand)'),
    ('pool_add', 'rec_scope_need(''candidates'', p_cand)'),
    ('pool_attach', 'rec_scope_need(''candidates'', p_cand)'),
    ('pool_consent_link', 'rec_scope_need(''candidates'', p_cand)'),
    ('pool_consent_record', 'rec_scope_need(''candidates'', p_cand)'),
    ('pool_remove', 'rec_scope_need(''candidates'', p_cand)'),
    ('slot_link', 'rec_scope_need(''candidates'', p_cand)'),
    ('candidate_score_save', 'rec_scope_need(''candidates'', p_candidate)'),
    ('offer_hire', 'rec_scope_need(''job_offers'', p_offer)'),
    ('offer_send', 'rec_scope_need(''job_offers'', p_offer)'),
    ('offer_submit', 'rec_scope_need(''job_offers'', p_offer)'),
    ('offer_withdraw', 'rec_scope_need(''job_offers'', p_offer)'),
    ('offer_decide', 'rec_scope_need(''job_offers'', p_offer)'),
    ('offer_save', 'rec_scope_need(''job_offers'', p_id)'),
    ('expat_rec_save', 'rec_scope_need(''expat_recruits'', p_id)'),
    ('key_return', 'rec_scope_need(''key_issues'', (select zq.id from public.key_issues zq where zq.id = p_issue and zq.key_id not in (select public.scoped_keys())))'),
    ('key_save', 'rec_scope_need(''key_register'', nullif(p->>''id'', '''')::uuid)'), ('cand_check_delete', 'rec_scope_need(''candidates'', (select zq.candidate_id from public.candidate_checks zq where zq.id = p_id))'),
    ('fleet_fine_void', 'rec_scope_need(''fleet_fines'', p_id)'), ('fleet_fine_pay', 'rec_scope_need(''fleet_fines'', p_id)'), ('fleet_acc_step', 'rec_scope_need(''fleet_accidents'', p_id)'), ('fleet_acc_claim', 'rec_scope_need(''fleet_accidents'', p_id)'),
    ('supply_req_decide', 'rec_scope_need(''supply_reqs'', (select zq.id from public.supply_reqs zq where zq.id = p_id and zq.requester is distinct from (select auth.uid()) and not coalesce(zq.warehouse_id in (select public.scoped_wh_ids()), false)))'),
    ('referral_pay', 'emps_scope_need(array(select zc.employee_id from public.job_referrals zq join public.candidates zc on zc.id = zq.candidate_id where zq.id = p_id and not public.emps_scope_ok(array[zq.referrer_id], true)), true)'),
    ('referral_void', 'emps_scope_need(array(select zc.employee_id from public.job_referrals zq join public.candidates zc on zc.id = zq.candidate_id where zq.id = p_id and not public.emps_scope_ok(array[zq.referrer_id], true)), true)'),
    ('leave_blackout_delete', 'rec_scope_need(''leave_blackouts'', p_id)'),
    ('onboard_template_save', 'rec_scope_need(''onboard_templates'', p_id)'),
    ('petty_claim_submit', 'rec_scope_need(''petty_funds'', p_fund)'),
    ('petty_close', 'rec_scope_need(''petty_funds'', p_fund)'),
    ('petty_topup', 'rec_scope_need(''petty_funds'', p_fund)'),
    ('petty_set_note', 'rec_scope_need(''petty_funds'', p_id)'),
    ('policy_exception_decide', 'rec_scope_need(''policy_exceptions'', p_id)'),
    ('train_mark', 'rec_scope_need(''trainings'', p_training)'),
    ('vehicle_in', 'rec_scope_need(''vehicle_handovers'', p_handover)'),
    ('fleet_file_add', 'rec_scope_need(case p_kind when ''fine'' then ''fleet_fines'' else ''fleet_accidents'' end, p_ref)'),
    ('petty_claim_decide', 'rec_scope_need(''petty_funds'', (select zq.fund_id from public.petty_claims zq where zq.id = p_id))'),
    ('petty_claim_set_cc', 'rec_scope_need(''petty_funds'', (select zq.fund_id from public.petty_claims zq where zq.id = p_id))'),
    ('petty_claim_set_project', 'rec_scope_need(''petty_funds'', (select zq.fund_id from public.petty_claims zq where zq.id = p_id))'),
    ('pos_park_drop', 'users_scope_need((select zq.company_id from public.pos_parked zq where zq.id = p_id), array(select zq.user_id from public.pos_parked zq where zq.id = p_id))'),
    ('pos_park_take', 'users_scope_need((select zq.company_id from public.pos_parked zq where zq.id = p_id), array(select zq.user_id from public.pos_parked zq where zq.id = p_id))'),
    ('kiosk_save', 'branches_scope_need(array(select zs.branch_id from public.work_sites zs where zs.id = p_site or zs.id = (select zq.site_id from public.att_kiosks zq where zq.id = p_id)))'),
    ('workflow_route_save', 'branches_scope_need(array[p_branch] || array(select zq.branch_id from public.workflow_routes zq where zq.id = p_id))'),
    ('pay_oc_fill_settlement', 'emps_scope_need(array[p_emp])')
  ) v(fn, st) loop
    select p.oid into strict o from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = r.fn;
    d := pg_get_functiondef(o); continue when d ~ '-- 0372';
    b := position('AS $function$' in d);
    if b = 0 or substr(d, b) !~* '\mbegin\M' then raise exception '0372: % is not as expected', r.fn; end if;
    execute left(d, b - 1) || regexp_replace(substr(d, b), '\mbegin\M', 'begin' || E'\n  perform public.' || replace(r.st, '\', '\\') || ';   -- 0372', 'i');
  end loop;
  -- commissions of the month: calculated and approved for his people, the rest wait for who sees them
  d := pg_get_functiondef('public.commission_approve(uuid, integer, integer)'::regprocedure);
  if d !~ 'emps_scope_ok' then
    if position('month = p_month and status = ''calculated''' in d) = 0 then raise exception '0372: commission_approve is not as expected'; end if;
    execute replace(d, 'month = p_month and status = ''calculated''', 'month = p_month and public.emps_scope_ok(array[employee_id], true) and status = ''calculated'''); end if;
  d := pg_get_functiondef('public.commission_calc(uuid, integer, integer)'::regprocedure);
  if d !~ 'emps_scope_ok' then
    if position('y_i.sales_rep_id is not null) x loop' in d) = 0 then raise exception '0372: commission_calc is not as expected'; end if;
    execute replace(d, 'y_i.sales_rep_id is not null) x loop', 'y_i.sales_rep_id is not null) x where public.emps_scope_ok(array[x.emp], true) loop'); end if;
  -- lists that answered for everybody, and hours approved in a batch: a project's manager keeps his team
  for r in select * from (values
    ('timesheets_pending', 'and (al or p.manager_id = me)', 'and (al and public.emps_scope_ok(array[t.employee_id], true) or p.manager_id = me)'),
    ('timesheet_review', 'if t.employee_id = public.my_employee(t.company_id) and not', 'if not exists(select 1 from public.projects zp where zp.id = t.project_id and zp.manager_id = public.my_employee(t.company_id)) then perform public.emps_scope_need(array[t.employee_id], true); end if;
    if t.employee_id = public.my_employee(t.company_id) and not'),
    ('referral_list', 'where r.company_id = p_company)', 'where r.company_id = p_company and (public.emps_scope_ok(array[c.employee_id], true) or public.emps_scope_ok(array[r.referrer_id], true)))'),
    ('petty_list', 'where f.company_id = p_company order by', 'where f.company_id = p_company and public.emps_scope_ok(array[f.employee_id], true) order by'),
    ('pool_search', 'where c.company_id = p_company and c.pool and', 'where c.company_id = p_company and public.emps_scope_ok(array[c.employee_id], true) and c.pool and'),
    ('fleet_alerts', 'where v.company_id = p_company and v.active and', 'where v.company_id = p_company and public.emps_scope_ok(array[v.driver_id], true) and v.active and'),
    ('members_activity', 'where m.company_id = p_company and', 'where m.company_id = p_company and (p_company in (select public.unscoped_cos()) or (m.company_id, m.user_id) in (select z.company_id, z.user_id from public.scoped_users() z)) and'),
    ('member_access', 'where m.company_id = p_company and', 'where m.company_id = p_company and (p_company in (select public.unscoped_cos()) or (m.company_id, m.user_id) in (select z.company_id, z.user_id from public.scoped_users() z)) and'),
    -- an account without an employee record: by the branches written on it
    ('users_scope_need', 'not coalesce(e.branch_id = any(m.branches), false)', 'not coalesce(case when t.employee_id is null then coalesce(nullif(t.branches, ''{}''), array[t.branch_id]) && m.branches else e.branch_id = any(m.branches) end, false)')
  ) v(fn, st, nw) loop
    select pg_get_functiondef(p.oid) into strict d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = r.fn;
    continue when position(r.nw in d) > 0;
    if (length(d) - length(replace(d, r.st, ''))) / length(r.st) <> 1 then raise exception '0372: % is not as expected', r.fn; end if;
    execute replace(d, r.st, r.nw);
  end loop;
  -- the travel page lists his people; objectives are managed for his people
  d := pg_get_functiondef('public.travel_board(uuid)'::regprocedure);
  if d !~ 'emps_scope_ok' then
    if (length(d) - length(replace(d, 'where company_id = p_company and ticket_every', ''))) = 0 or position('where t.company_id = p_company and (' in d) = 0 or position('where v.company_id = p_company and (' in d) = 0 then raise exception '0372: travel_board is not as expected'; end if;
    execute replace(replace(replace(d, 'where company_id = p_company and ticket_every', 'where company_id = p_company and public.emps_scope_ok(array[id], true) and ticket_every'),
      'where t.company_id = p_company and (', 'where t.company_id = p_company and public.emps_scope_ok(array[t.employee_id], true) and ('), 'where v.company_id = p_company and (', 'where v.company_id = p_company and public.emps_scope_ok(array[v.employee_id], true) and (');
  end if;
  d := pg_get_functiondef('public.okr_can_manage(uuid, uuid)'::regprocedure);
  if d !~ 'emps_scope_ok' then
    if position('select public.has_role(p_company, array[''owner'',''admin'',''hr''])' in d) = 0 then raise exception '0372: okr_can_manage is not as expected'; end if;
    execute replace(d, 'select public.has_role(p_company, array[''owner'',''admin'',''hr''])', 'select (public.has_role(p_company, array[''owner'',''admin'',''hr'']) and public.emps_scope_ok(array[p_emp], true))'); end if;
end $$;
-- The project tables asked «does he handle projects» and «does he manage this one» once per row: 50,000 hours took 16 to 37 seconds for
-- everybody. The same answers as a set (proj_cos, led_projects).
do $$
declare p record; q text; w text;
begin
  for p in select tablename, policyname, qual, with_check from pg_policies where schemaname = 'public' and coalesce(qual, '') || coalesce(with_check, '') ~ '\mproj_(can|mgr)\((company_id|project_id)\)' loop
    q := replace(replace(p.qual, 'proj_can(company_id)', '(company_id in (select public.proj_cos()))'), 'proj_mgr(project_id)', '(project_id in (select public.led_projects()))');
    w := replace(replace(p.with_check, 'proj_can(company_id)', '(company_id in (select public.proj_cos()))'), 'proj_mgr(project_id)', '(project_id in (select public.led_projects()))');
    execute format('alter policy %I on public.%I', p.policyname, p.tablename) || case when q is not null then ' using (' || q || ')' else '' end || case when w is not null then ' with check (' || w || ')' else '' end;
  end loop;
end $$;
select public.fp_rebuild();   -- the masked views (candidates, letters, timesheets…) copy the rules
notify pgrst, 'reload schema';
