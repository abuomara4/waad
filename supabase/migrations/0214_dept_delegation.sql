-- 0214 — delegation inside each department (owner's decision, 2026-12-08): a department head hands any permission of
-- their own department to an employee of that department, e.g. Khalid reviews and corrects attendance, Fahd prepares the
-- payroll and the HR manager approves it; finance and every other department the same way.
--  * dept_delegations: one row per person and permission, who granted it and when; additive (never replaces role defaults);
--    dept_delegation_log keeps every grant and withdrawal.
--  * who may delegate: owner/admin anything to anyone; otherwise a head (role hr, finance or manager) a permission they hold
--    themselves (not through a delegation) to a member whose employee record is in their department or reports to them.
--  * two new «do» permissions next to the «view» ones: hr_att_edit (correct attendance, approve overtime) and hr_pay_prep
--    (prepare and adjust the payroll draft). Granting one also grants its view permission.
--  * segregation of duties needs no new rule: a delegate who prepares the payroll has no HR role, so the HR step stays
--    with the HR manager; payroll_runs.prepared_by/prepared_name record who prepared it (shown on the draft, and the bell
--    tells HR the draft is waiting).

alter table public.member_perms drop constraint if exists member_perms_perm_check;
alter table public.member_perms add constraint member_perms_perm_check check (perm = any(array['dash', 'sales', 'purch', 'stock', 'stockadj', 'items', 'void', 'je', 'jepost', 'ledger', 'reports', 'vat', 'coa', 'payroll', 'settings', 'mkt', 'proj', 'hr_emp', 'hr_att', 'hr_pay', 'hr_disc', 'hr_recruit', 'hr_train', 'hr_ann', 'hr_cdocs', 'hr_att_edit', 'hr_pay_prep']));
alter table public.finance_permissions drop constraint if exists finance_permissions_perm_check;
alter table public.finance_permissions add constraint finance_permissions_perm_check check (perm = any(array['dash', 'sales', 'purch', 'stock', 'stockadj', 'items', 'void', 'je', 'jepost', 'ledger', 'reports', 'vat', 'coa', 'payroll', 'settings', 'mkt', 'proj', 'hr_emp', 'hr_att', 'hr_pay', 'hr_disc', 'hr_recruit', 'hr_train', 'hr_ann', 'hr_cdocs', 'hr_att_edit', 'hr_pay_prep']));

create table if not exists public.dept_delegations (
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  perm text not null check (perm = any(array['dash', 'sales', 'purch', 'stock', 'stockadj', 'items', 'void', 'je', 'jepost', 'ledger', 'reports', 'vat', 'coa', 'payroll', 'settings', 'mkt', 'proj', 'hr_emp', 'hr_att', 'hr_pay', 'hr_disc', 'hr_recruit', 'hr_train', 'hr_ann', 'hr_cdocs', 'hr_att_edit', 'hr_pay_prep'])),
  granted_by uuid references auth.users(id) on delete set null,
  granted_by_name text,
  granted_at timestamptz not null default now(),
  primary key (company_id, user_id, perm)
);
create index if not exists dept_delegations_user on public.dept_delegations(user_id);
alter table public.dept_delegations enable row level security;
drop policy if exists dd_read on public.dept_delegations;
create policy dd_read on public.dept_delegations for select using (
  user_id = (select auth.uid()) or granted_by = (select auth.uid()) or public.has_role(company_id, array['owner','admin']));

create table if not exists public.dept_delegation_log (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null,
  perm text not null,
  action text not null check (action in ('grant','revoke')),
  by_user uuid,
  by_name text,
  at timestamptz not null default now()
);
create index if not exists dept_delegation_log_company on public.dept_delegation_log(company_id, at desc);
alter table public.dept_delegation_log enable row level security;
drop policy if exists ddl_read on public.dept_delegation_log;
create policy ddl_read on public.dept_delegation_log for select using (
  user_id = (select auth.uid()) or by_user = (select auth.uid()) or public.has_role(company_id, array['owner','admin']));
revoke insert, update, delete on public.dept_delegations, public.dept_delegation_log from authenticated, anon;
grant select on public.dept_delegations, public.dept_delegation_log to authenticated;

-- what a person holds by role or personal permissions (no delegations): the base of fin_can, and what a head may delegate
create or replace function public.perm_direct(p_company uuid, p_user uuid, p_perm text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.module_on(p_company, public.perm_module(p_perm))
     and exists(select 1 from public.members m where m.company_id = p_company and m.user_id = p_user and public.member_live(m.employee_id, m.role) and (
    m.role in ('owner','admin') or m.extra_roles && array['admin']
    or public.dept_perm(m.role, p_perm) or exists(select 1 from unnest(m.extra_roles) r where public.dept_perm(r, p_perm))
    or (case when exists(select 1 from public.member_perms x where x.company_id = p_company and x.user_id = m.user_id)
             then exists(select 1 from public.member_perms x where x.company_id = p_company and x.user_id = m.user_id and x.perm = p_perm)
             else exists(select 1 from public.finance_permissions f where f.company_id = p_company and f.perm = p_perm
                         and (f.role = m.role or f.role = any(m.extra_roles))) end)))
$$;

create or replace function public.fin_can(p_company uuid, p_perm text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.aal_ok() and (public.perm_direct(p_company, (select auth.uid()), p_perm)
    or (public.module_on(p_company, public.perm_module(p_perm)) and exists(
      select 1 from public.dept_delegations d join public.members m on m.company_id = d.company_id and m.user_id = d.user_id
       where d.company_id = p_company and d.user_id = (select auth.uid()) and d.perm = p_perm and public.member_live(m.employee_id, m.role))))
$$;

-- the people a head may delegate to: owner/admin everyone; a head the members whose employee is in their department or reports to them
create or replace function public.delegate_ok(p_company uuid, p_target uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select p_target <> (select auth.uid()) and exists(select 1 from public.members t where t.company_id = p_company and t.user_id = p_target and t.role <> 'owner')
    and (public.has_role(p_company, array['owner','admin'])
      or (public.has_role(p_company, array['hr','finance','manager']) and exists(
        select 1 from public.members me join public.employees a on a.id = me.employee_id,
                      public.members t join public.employees b on b.id = t.employee_id
         where me.company_id = p_company and me.user_id = (select auth.uid()) and t.company_id = p_company and t.user_id = p_target
           and ((a.department_id is not null and a.department_id = b.department_id) or b.manager_id = a.id))))
$$;

-- the permissions the caller may hand out
create or replace function public.delegable_perms(p_company uuid) returns text[]
language sql stable security definer set search_path = public as $$
  select case when not public.is_member(p_company) then '{}'::text[]
    when public.has_role(p_company, array['owner','admin']) then array['dash', 'sales', 'purch', 'stock', 'stockadj', 'items', 'void', 'je', 'jepost', 'ledger', 'reports', 'vat', 'coa', 'payroll', 'settings', 'mkt', 'proj', 'hr_emp', 'hr_att', 'hr_pay', 'hr_disc', 'hr_recruit', 'hr_train', 'hr_ann', 'hr_cdocs', 'hr_att_edit', 'hr_pay_prep']
    when not public.has_role(p_company, array['hr','finance','manager']) then '{}'::text[]
    else array(select p from unnest(array['dash', 'sales', 'purch', 'stock', 'stockadj', 'items', 'void', 'je', 'jepost', 'ledger', 'reports', 'vat', 'coa', 'payroll', 'settings', 'mkt', 'proj', 'hr_emp', 'hr_att', 'hr_pay', 'hr_disc', 'hr_recruit', 'hr_train', 'hr_ann', 'hr_cdocs', 'hr_att_edit', 'hr_pay_prep']) p
               where public.perm_direct(p_company, (select auth.uid()), p)
                  or (p = 'hr_att_edit' and public.has_role(p_company, array['hr']))
                  or (p = 'hr_pay_prep' and public.has_role(p_company, array['hr'])))
  end
$$;

-- the screen: each member the caller may delegate to, with their employee and current delegations
create or replace function public.delegate_list(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('perms', to_jsonb(public.delegable_perms(p_company)), 'people', coalesce((
    select jsonb_agg(jsonb_build_object('user_id', m.user_id, 'name', coalesce(e.full_name, ''), 'emp_no', e.emp_no, 'title', e.job_title,
             'dept', (select d.name from public.departments d where d.id = e.department_id),
             'perms', coalesce((select jsonb_agg(x.perm order by x.perm) from public.dept_delegations x where x.company_id = p_company and x.user_id = m.user_id), '[]'::jsonb))
           order by e.emp_no)
      from public.members m left join public.employees e on e.id = m.employee_id
     where m.company_id = p_company and public.member_live(m.employee_id, m.role) and public.delegate_ok(p_company, m.user_id)), '[]'::jsonb));
end $$;

create or replace function public.dept_delegate_set(p_company uuid, p_user uuid, p_perm text, p_allowed boolean) returns void
language plpgsql security definer set search_path = public as $$
declare nm text := public.signer_name(p_company); view_perm text := case p_perm when 'hr_att_edit' then 'hr_att' when 'hr_pay_prep' then 'hr_pay' end;
begin
  if not public.delegate_ok(p_company, p_user) then raise exception 'لا يمكنك تفويض هذا الشخص: التفويض لموظفي قسمك فقط' using errcode = '42501'; end if;
  if not (p_perm = any(public.delegable_perms(p_company))) then raise exception 'لا يمكنك تفويض صلاحية ليست من قسمك' using errcode = '42501'; end if;
  if p_allowed then
    insert into public.dept_delegations(company_id, user_id, perm, granted_by, granted_by_name) values (p_company, p_user, p_perm, (select auth.uid()), nm)
      on conflict (company_id, user_id, perm) do nothing;
    if found then insert into public.dept_delegation_log(company_id, user_id, perm, action, by_user, by_name) values (p_company, p_user, p_perm, 'grant', (select auth.uid()), nm); end if;
    if view_perm is not null then
      insert into public.dept_delegations(company_id, user_id, perm, granted_by, granted_by_name) values (p_company, p_user, view_perm, (select auth.uid()), nm)
        on conflict (company_id, user_id, perm) do nothing;
    end if;
  else
    delete from public.dept_delegations where company_id = p_company and user_id = p_user and perm = p_perm;
    if found then insert into public.dept_delegation_log(company_id, user_id, perm, action, by_user, by_name) values (p_company, p_user, p_perm, 'revoke', (select auth.uid()), nm); end if;
  end if;
end $$;

-- payroll: who prepared it
alter table public.payroll_runs add column if not exists prepared_by uuid, add column if not exists prepared_at timestamptz, add column if not exists prepared_name text;

create or replace function public.payroll_prepare(p_company uuid, p_year int, p_month int, p_pay_date date default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare rid uuid; ms date := make_date(p_year, p_month, 1); me date := (make_date(p_year, p_month, 1) + interval '1 month - 1 day')::date; e record; ps date; pe date;
begin
  if not (public.has_role(p_company, array['hr','admin','owner']) or public.fin_can(p_company, 'hr_pay_prep')) then
    raise exception 'غير مصرح: إعداد المسير للموارد البشرية أو لمن فوّضه مديرها' using errcode = '42501'; end if;
  select id into rid from public.payroll_runs where company_id = p_company and year = p_year and month = p_month;
  if rid is null then
    insert into public.payroll_runs(company_id, year, month, pay_date) values (p_company, p_year, p_month, p_pay_date) returning id into rid;
  elsif (select status from public.payroll_runs where id = rid) <> 'draft' then
    raise exception 'المسير معتمد ولا يمكن تعديله';
  end if;
  select x.ps, least(x.pe, me) into ps, pe from public.payroll_period(p_company, p_year, p_month) x;
  update public.payroll_runs set att_from = ps, att_to = pe where id = rid;   -- shown on the draft; recomputed on every preparation
  delete from public.payroll_lines pl where pl.run_id = rid and not exists(
    select 1 from public.employees x where x.id = pl.employee_id and x.hire_date <= pe and (x.end_date is null or x.end_date >= ms) and x.pay_basis = 'monthly');
  for e in select id from public.employees where company_id = p_company and hire_date <= pe and (end_date is null or end_date >= ms) and pay_basis = 'monthly' loop
    insert into public.payroll_lines(run_id, employee_id, basic, housing, transport, gross, net) values (rid, e.id, 0,0,0,0,0) on conflict do nothing;
    insert into public.advance_deductions(run_id, request_id, amount)
    select rid, q.id, least(public.advance_remaining(q.id), round(q.amount / greatest(coalesce((q.payload->>'inst')::int,1),1), 2))
    from public.requests q
    where q.employee_id = e.id and q.kind = 'advance' and q.status = 'approved' and public.advance_remaining(q.id) > 0
      and not exists(select 1 from public.advance_deductions x where x.run_id = rid and x.request_id = q.id)
    on conflict do nothing;
    perform public.payroll_line_recalc(rid, e.id);
  end loop;
  update public.payroll_runs set prepared_by = (select auth.uid()), prepared_at = now(), prepared_name = public.signer_name(p_company) where id = rid;
  return rid;
end $$;

create or replace function public.payroll_set_line(p_run uuid, p_emp uuid, p_ot_hours numeric, p_bonus numeric, p_fines numeric, p_damages numeric default 0)
returns void language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; g numeric; l public.payroll_lines;
begin
  select * into r from public.payroll_runs where id = p_run;
  if not (public.has_role(r.company_id, array['hr','admin','owner']) or public.fin_can(r.company_id, 'hr_pay_prep')) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'draft' then raise exception 'المسير معتمد ولا يمكن تعديله'; end if;
  select gross into g from public.payroll_lines where run_id = p_run and employee_id = p_emp;
  if not found then raise exception 'الموظف غير موجود في المسير'; end if;
  if coalesce(p_fines,0) > round(g / 30 * 5, 2) then raise exception 'الغرامات لا تزيد على أجر 5 أيام في الشهر (%) — م70', round(g / 30 * 5, 2); end if;
  if coalesce(p_damages,0) > round(g / 30 * 5, 2) then raise exception 'اقتطاع التلفيات لا يزيد على أجر 5 أيام في الشهر (%) — م91', round(g / 30 * 5, 2); end if;
  if coalesce(p_ot_hours,0) < 0 or coalesce(p_bonus,0) < 0 or coalesce(p_fines,0) < 0 or coalesce(p_damages,0) < 0 then raise exception 'القيم لا تكون سالبة'; end if;
  select * into l from public.payroll_lines where run_id = p_run and employee_id = p_emp;
  if l.gosi + coalesce(p_fines,0) + coalesce(p_damages,0) > round(g * 0.5, 2) then
    raise exception 'مجموع الحسميات لا يتجاوز نصف الأجر — م93'; end if;
  perform public.ot_cap_check(p_emp, r.year, coalesce(p_ot_hours,0) - l.overtime_hours);
  update public.payroll_lines set overtime_hours = coalesce(p_ot_hours,0), bonus = coalesce(p_bonus,0), deductions = coalesce(p_fines,0), damages = coalesce(p_damages,0)
   where run_id = p_run and employee_id = p_emp;
  perform public.payroll_line_recalc(p_run, p_emp);
end $$;

create or replace function public.att_set(p_company uuid, p_emp uuid, p_day date, p_in time, p_out time, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare e public.employees; s public.shifts; ti timestamptz; tout timestamptz; rid uuid;
begin
  if not (public.has_role(p_company, array['owner','admin','hr']) or (public.fin_can(p_company, 'hr_att_edit') and p_emp is distinct from public.my_employee(p_company))) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into e from public.employees where id = p_emp and company_id = p_company;
  if not found then raise exception 'الموظف غير موجود في المنشأة'; end if;
  if length(trim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب التعديل'; end if;
  if p_day > public.riyadh_today() then raise exception 'لا يمكن تسجيل حضور ليوم لم يأتِ بعد'; end if;
  if p_in is null then delete from public.attendance where employee_id = p_emp and day = p_day; return; end if;
  ti := public.riyadh_ts(p_day, p_in);
  if p_out is not null then tout := public.riyadh_ts(p_day + case when p_out <= p_in then 1 else 0 end, p_out); end if;
  if tout is not null and tout > now() then raise exception 'وقت الانصراف في المستقبل'; end if;
  select id into rid from public.attendance where employee_id = p_emp and day = p_day;
  if rid is null then
    s := public.employee_shift_on(p_emp, p_day);
    insert into public.attendance(company_id, employee_id, day, shift_id, check_in, check_out, source, note)
    values (p_company, p_emp, p_day, s.id, ti, tout, 'hr', trim(p_note)) returning id into rid;
  else
    update public.attendance set check_in = ti, check_out = tout, source = 'hr', note = trim(p_note), updated_by = auth.uid(), updated_at = now() where id = rid;
  end if;
  perform public.att_recalc(rid);
end $$;

create or replace function public.att_approve_ot(p_id uuid, p_minutes int) returns void
language plpgsql security definer set search_path = public as $$
declare a public.attendance;
begin
  select * into a from public.attendance where id = p_id;
  if not found then raise exception 'السجل غير موجود'; end if;
  if not (public.has_role(a.company_id, array['owner','admin','hr']) or (public.fin_can(a.company_id, 'hr_att_edit') and a.employee_id is distinct from public.my_employee(a.company_id))) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_minutes < 0 or p_minutes + a.ot_comp_min > a.extra_min then raise exception 'الإضافي المعتمد بين 0 و% دقيقة', a.extra_min - a.ot_comp_min; end if;
  if exists(select 1 from public.payroll_runs r where r.company_id = a.company_id and r.status <> 'draft'
            and make_date(r.year, r.month, 1) <= a.day and a.day < make_date(r.year, r.month, 1) + interval '1 month') then
    raise exception 'مسير هذا الشهر معتمد — لا يمكن تعديل الإضافي'; end if;
  perform public.ot_cap_check(a.employee_id, extract(year from a.day)::int, (p_minutes - a.ot_min) / 60.0);
  update public.attendance set ot_min = p_minutes, updated_by = auth.uid(), updated_at = now() where id = p_id;
end $$;

create or replace function public.att_ot_to_comp(p_att uuid, p_minutes int, p_rate numeric, p_consent boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare a public.attendance;
begin
  select * into a from public.attendance where id = p_att for update;
  if not found then raise exception 'السجل غير موجود'; end if;
  if not (public.has_role(a.company_id, array['owner','admin','hr']) or (public.fin_can(a.company_id, 'hr_att_edit') and a.employee_id is distinct from public.my_employee(a.company_id))) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_minutes is null or p_minutes <= 0 or p_minutes > a.ot_min then raise exception 'الدقائق المحوّلة من الإضافي المعتمد (حتى % دقيقة)', a.ot_min; end if;
  if exists(select 1 from public.payroll_runs r where r.company_id = a.company_id and r.status <> 'draft'
            and make_date(r.year, r.month, 1) <= a.day and a.day < make_date(r.year, r.month, 1) + interval '1 month') then
    raise exception 'مسير هذا الشهر معتمد — لا يمكن تعديل الإضافي'; end if;
  update public.attendance set ot_min = ot_min - p_minutes, ot_comp_min = ot_comp_min + p_minutes where id = p_att;
  return public.comp_credit(a.employee_id, round(p_minutes / 60.0, 2), p_rate, a.day, p_consent, 'تحويل إضافي يوم ' || a.day, p_att);
end $$;

revoke all on function public.perm_direct(uuid, uuid, text), public.delegate_ok(uuid, uuid) from public, anon, authenticated;
revoke all on function public.delegable_perms(uuid), public.delegate_list(uuid), public.dept_delegate_set(uuid, uuid, text, boolean) from public, anon;
grant execute on function public.delegable_perms(uuid), public.delegate_list(uuid), public.dept_delegate_set(uuid, uuid, text, boolean) to authenticated;
notify pgrst, 'reload schema';
