-- 0305 — HR gaps, second round (consultant review 2026-12-21, batch b2: items rated «ناقصة», free, no owner decision needed).
-- Legal figures come from the articles in site/kb/labor_law.json (Labor Law, BoE text); each function names its article.
-- What the law leaves open is a company setting. Sections:
--   1. official holidays per branch (the key stays company + day, so payroll and leave keep one rule)
--   2. annual leave counted in calendar days or in working days
--   3. counted start of service, opening advances, wider Excel update and salary changes by file
--   4. advances above 10% with the worker's written consent (Art. 92), housing and car loans
--   5. more letter kinds, issued on approval
--   6. establishments (Mudad / GOSI numbers) and several file templates (banks, Mudad, insurer)
--   7. end of service: wage at the end date with commissions (Art. 2, 86), the full final settlement with the last month's wage and
--      the notice (Art. 75, 76), its due date (Art. 88) and alerts
--   8. IAS 19 assumptions kept on the server
--   9. attendance review: signs of a copied photo or a false location
--  10. onboarding starts by itself
--  11. work regulation (Art. 13) behind penalties, grievance dates (Art. 72)
--  12. safety: treatment and compensation (Art. 133–138), indicators, safety talks
--  13. government fees paid, medical insurance class by grade, Qiwa authentication of contracts, late exit-and-return visas
--  14. compliance figures, group HR report, the change history of one employee, team tree
--  15. chat groups: top management, managers, each department, each team, private groups

-- replaces exact text inside an existing function and fails loudly when the text is not there (as 0298 does)
create or replace function public.b2_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i] in src) = 0 then raise exception '0305: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    src := replace(src, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.b2_patch(regprocedure, text[]) from public, anon, authenticated;

-- the GOSI rates (0002 noted a secondary source): checked in December 2026 against GOSI's own awareness site
comment on function public.gosi_annuity(boolean, date) is 'Source: https://awareness.gosi.gov.sa/journey3.html (GOSI): the annuities branch of the new law rises 0.5 a year from the second year to 11% on each side; SANED 1.5% shared equally; occupational hazards 2% on the employer. New law: civilians who join after 3 July 2024 with no earlier contribution period left uncompensated.';

-- ================= 1. holidays per branch =================
-- branch_ids null = every branch. One row per company and day: two branches with the same day share the row.
alter table public.holidays add column if not exists branch_ids uuid[];
create or replace function public.holidays_branch_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.branch_ids is not null then
    if cardinality(new.branch_ids) = 0 then new.branch_ids := null;
    elsif exists(select 1 from unnest(new.branch_ids) b where not exists(select 1 from public.branches x where x.id = b and x.company_id = new.company_id)) then
      raise exception 'الفرع لا يخص هذه المنشأة'; end if;
  end if;
  return new;
end $$;
drop trigger if exists holidays_branch_guard on public.holidays;
create trigger holidays_branch_guard before insert or update on public.holidays for each row execute function public.holidays_branch_guard();

-- the holidays that apply to one employee
create or replace function public.hol_emp(p_emp uuid, p_day date) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.employees e join public.holidays h on h.company_id = e.company_id and h.day = p_day
                 where e.id = p_emp and (h.branch_ids is null or e.branch_id = any(h.branch_ids)))
$$;
do $$
declare br text := ' and (h.branch_ids is null or e.branch_id = any(h.branch_ids))'; co text := ' and h.branch_ids is null';
begin
  perform public.b2_patch('public.absent_dates(uuid, date, date)', array['h.company_id = e.company_id and h.day = g::date)', 'h.company_id = e.company_id and h.day = g::date' || br || ')']);
  perform public.b2_patch('public.att_month(uuid, date, date)', array['h.company_id = e.company_id and h.day = g::date)', 'h.company_id = e.company_id and h.day = g::date' || br || ')']);
  perform public.b2_patch('public.att_recalc(uuid)', array['not exists(select 1 from public.holidays h where h.company_id = a.company_id and h.day = a.day)', 'not public.hol_emp(a.employee_id, a.day)']);
  perform public.b2_patch('public.att_sheet(uuid, date, date, uuid)', array['h.company_id = p_company and h.day = dd.d', 'h.company_id = p_company and h.day = dd.d and (h.branch_ids is null or exists(select 1 from public.employees hb where hb.id = e.id and hb.branch_id = any(h.branch_ids)))']);
  perform public.b2_patch('public.flex_week(uuid, date)', array['not exists(select 1 from public.holidays h where h.company_id = p_company and h.day = g::date)', 'not public.hol_emp(e.id, g::date)']);
  perform public.b2_patch('public.probation_effective_end(uuid)', array['h.company_id = e.company_id and h.day = g::date)', 'h.company_id = e.company_id and h.day = g::date' || br || ')']);
  perform public.b2_patch('public.unpaid_leave_excluded(uuid, date)', array['h.company_id = e.company_id and h.day = d)', 'h.company_id = e.company_id and h.day = d' || br || ')']);
  perform public.b2_patch('public.sick_deduction(uuid, date, date, numeric)', array['not exists(select 1 from public.holidays h where h.company_id = cid and h.day = d)', 'not public.hol_emp(p_emp, d)']);
  -- figures of the whole company (reports, department roster, IT and support hours): only the holidays of every branch
  perform public.b2_patch('public.day_report(uuid, date)', array['where company_id = p_company and day = t;', 'where company_id = p_company and day = t and branch_ids is null;']);
  perform public.b2_patch('public.report_workday(uuid, date)', array['h.company_id = p_company and h.day = p_day)', 'h.company_id = p_company and h.day = p_day' || co || ')']);
  perform public.b2_patch('public.roster_suggest(uuid, date, date, integer)', array['h.company_id = d.company_id and h.day = g)', 'h.company_id = d.company_id and h.day = g' || co || ')']);
  perform public.b2_patch('public.cs_add_work(uuid, timestamptz, numeric)', array['h.company_id = p_company and h.day = d)', 'h.company_id = p_company and h.day = d' || co || ')']);
  perform public.b2_patch('public.cs_work_secs(uuid, timestamptz, timestamptz)', array['h.company_id = p_company and h.day = d)', 'h.company_id = p_company and h.day = d' || co || ')']);
  perform public.b2_patch('public.it_add_work(uuid, timestamptz, numeric)', array['h.company_id = p_company and h.day = d)', 'h.company_id = p_company and h.day = d' || co || ')']);
  perform public.b2_patch('public.it_in_hours(uuid, timestamptz)', array['h.company_id = p_company and h.day = t::date)', 'h.company_id = p_company and h.day = t::date' || co || ')']);
end $$;
-- (pen_grievance_deadline keeps counting every holiday: a longer time for the worker, never a shorter one)

-- ================= 2. annual leave in working days =================
-- Art. 109 gives 21 / 30 days a year. A company may count only the employee's working days: 21 working days are never less than
-- the law's 21 days, so the choice only adds to the worker's leave.
alter table public.companies add column if not exists annual_workdays boolean not null default false;
create or replace function public.annual_days_count(p_emp uuid, p_from date, p_to date) returns int
language plpgsql stable security definer set search_path = public as $$
declare e public.employees; wd boolean; has_shift boolean; n int;
begin
  select * into e from public.employees where id = p_emp;
  if not found or p_from is null or p_to is null or p_to < p_from or p_to - p_from > 800 then return 0; end if;
  select annual_workdays into wd from public.companies where id = e.company_id;
  has_shift := (public.employee_shift(p_emp)).id is not null;
  -- Reg. Art. 24(2): official holidays inside annual leave are never counted; no shift = Friday rest (Art. 104)
  select count(*)::int into n from generate_series(p_from, p_to, interval '1 day') g
   where not public.hol_emp(p_emp, g::date)
     and (not coalesce(wd, false) or case when has_shift then public.is_workday(p_emp, g::date) else extract(dow from g)::int <> 5 end);
  return n;
end $$;
create or replace function public.my_annual_days(p_company uuid, p_from date, p_to date) returns int
language sql stable security definer set search_path = public as $$ select public.annual_days_count(public.my_employee(p_company), p_from, p_to) $$;
create or replace function public.annual_workdays_set(p_company uuid, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  update public.companies set annual_workdays = coalesce(p_on, false) where id = p_company;
end $$;

-- ================= 3. counted start of service, opening advances, Excel =================
alter table public.employees add column if not exists service_from date;       -- earlier service the company counts (its own choice, never less than the hire date): the award and the 5-year leave step
alter table public.employees add column if not exists establishment_id uuid;
create or replace function public.service_from_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if new.service_from is not null and new.service_from > new.hire_date then raise exception 'بداية الخدمة المحتسبة قبل تاريخ المباشرة أو يومه'; end if;
  if new.service_from = new.hire_date then new.service_from := null; end if;
  return new;
end $$;
drop trigger if exists service_from_guard on public.employees;
create trigger service_from_guard before insert or update of service_from, hire_date on public.employees for each row execute function public.service_from_guard();

-- days added between the counted fifth anniversary and the hire's one: 30 instead of 21 a year (Art. 109)
create or replace function public.prior_service_extra(e public.employees, p_as_of date) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare cal text; a date; b date;
begin
  if e.service_from is null then return 0; end if;
  select coalesce(contract_calendar, 'g') into cal from public.companies where id = e.company_id;
  a := greatest(public.cal_add_years(e.service_from, 5, cal), e.hire_date, coalesce(e.leave_open_date + 1, e.hire_date));
  b := least(public.cal_add_years(e.hire_date, 5, cal) - 1, p_as_of);
  return round(greatest(0, b - a + 1) * 9 / 365.0, 2);
end $$;
select public.b2_patch('public.annual_leave_raw(public.employees, date)', array['+ public.leave_policy_extra(e, p_as_of),', '+ greatest(public.leave_policy_extra(e, p_as_of), public.prior_service_extra(e, p_as_of)),']);

-- an advance still owed when the company starts with Waad: no journal (the balance is in the opening balances)
create or replace function public.advance_opening_put(p_company uuid, p_emp uuid, p_left numeric, p_inst numeric, p_note text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid; n int;
begin
  if coalesce(p_left, 0) <= 0 then raise exception 'أدخل المتبقي من السلفة'; end if;
  if coalesce(p_inst, 0) <= 0 then raise exception 'أدخل القسط الشهري للسلفة'; end if;
  if exists(select 1 from public.requests where employee_id = p_emp and kind = 'advance' and payload->>'opening' = 'true' and status = 'approved') then raise exception 'سبق تسجيل سلفة افتتاحية للموظف'; end if;
  n := greatest(1, ceil(p_left / p_inst))::int;
  insert into public.requests(company_id, employee_id, kind, amount, payload, note, route, step, status, decided_at)
  values (p_company, p_emp, 'advance', round(p_left, 2), jsonb_build_object('inst', n, 'opening', true), public.hr4_txt(coalesce(p_note, 'رصيد سلفة افتتاحي'), 300), '{}', 0, 'approved', now()) returning id into v;
  insert into public.request_actions(request_id, actor, action) values (v, auth.uid(), 'submitted');
  return v;
end $$;
create or replace function public.advance_opening_add(p_emp uuid, p_left numeric, p_inst numeric, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.employees where id = p_emp;
  if not coalesce(public.hr4_can(c), false) or not coalesce(public.hr4_emp_ok(c, p_emp), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.not_own_pay(c, p_emp);
  return public.advance_opening_put(c, p_emp, p_left, p_inst, p_note);
end $$;

-- the fields the Excel files may carry beyond emp_apply_profile
create or replace function public.emp_apply_more(p_company uuid, p_emp uuid, r jsonb, ln text) returns void
language plpgsql security definer set search_path = public as $$
declare v text; sh uuid; br uuid; gr uuid; es uuid; k text; f public.custom_fields; cu jsonb;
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
    if r ?| array['shift','branch','grade','establishment','service_from','gosi_new','custom'] then
      update public.employees set
        shift_id = case when r ? 'shift' then sh else shift_id end, branch_id = case when r ? 'branch' then br else branch_id end,
        grade_id = case when r ? 'grade' then gr else grade_id end, establishment_id = case when r ? 'establishment' then es else establishment_id end,
        service_from = case when r ? 'service_from' then nullif(r->>'service_from', '')::date else service_from end,
        gosi_new = case when r ? 'gosi_new' then nullif(r->>'gosi_new', '')::boolean else gosi_new end,
        custom = coalesce(cu, custom)
       where id = p_emp;
    end if;
    if coalesce(r->>'advance_left', '') <> '' then
      if r->>'advance_left' !~ '^[0-9]+(\.[0-9]+)?$' or coalesce(r->>'advance_inst', '') !~ '^[0-9]+(\.[0-9]+)?$' then raise exception 'المتبقي من السلفة والقسط الشهري رقمان'; end if;
      if (r->>'advance_left')::numeric > 0 then perform public.advance_opening_put(p_company, p_emp, (r->>'advance_left')::numeric, (r->>'advance_inst')::numeric, null); end if;
    end if;
  exception when raise_exception or check_violation then raise exception '%', ln || sqlerrm;
  end;
end $$;

-- salaries and allowances from a file: the reason and the effective date go into the salary history, all rows or none
create or replace function public.salary_update_file(p_company uuid, p_rows jsonb, p_effective date, p_reason text, p_consent boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r jsonb; e public.employees; ln text; ns int := 0; na int := 0; k text; b numeric; h numeric; t numeric;
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'لا توجد تغييرات في الملف'; end if;
  if jsonb_array_length(p_rows) > 1000 then raise exception 'الحد الأقصى 1000 سطر في الملف الواحد'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    ln := 'السطر ' || coalesce(r->>'_row', '?') || ': ';
    select * into e from public.employees where company_id = p_company and emp_no = btrim(coalesce(r->>'emp_no', ''));
    if not found then raise exception '%الرقم الوظيفي % غير موجود', ln, coalesce(r->>'emp_no', ''); end if;
    if not coalesce(public.hr4_emp_ok(p_company, e.id), false) then raise exception '%الموظف خارج فروعك', ln using errcode = '42501'; end if;
    perform public.not_own_pay(p_company, e.id);
    foreach k in array array['basic','housing','transport','allowance'] loop
      if coalesce(r->>k, '') !~ '^([0-9]+(\.[0-9]+)?)?$' then raise exception '%المبالغ أرقام', ln; end if; end loop;
    b := coalesce(nullif(r->>'basic', '')::numeric, e.basic); h := coalesce(nullif(r->>'housing', '')::numeric, e.housing); t := coalesce(nullif(r->>'transport', '')::numeric, e.transport);
    begin
      if (b, h, t) is distinct from (e.basic, e.housing, e.transport) then
        perform public.salary_change(e.id, b, h, t, p_effective, p_reason, p_consent); ns := ns + 1; end if;
      if coalesce(nullif(r->>'allowance', '')::numeric, 0) > 0 then
        perform public.allowance_save(null, e.id, r->>'allowance_name', null, (r->>'allowance')::numeric, p_effective, null, p_reason); na := na + 1; end if;
    exception when raise_exception or check_violation then raise exception '%', ln || sqlerrm; end;
  end loop;
  return jsonb_build_object('salaries', ns, 'allowances', na);
end $$;

-- ================= 6 (table first: used above). establishments =================
create table if not exists public.establishments (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 120),
  mol_no text not null check (length(btrim(mol_no)) between 3 and 30),     -- the establishment number in the ministry's systems (Mudad)
  gosi_no text, cr_no text,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (company_id, mol_no)
);
alter table public.establishments enable row level security;
drop policy if exists est_read on public.establishments;
create policy est_read on public.establishments for select using (company_id in (select public.role_cos(array['owner','admin','hr','finance'])) or company_id in (select public.perm_cos('hr_pay')) or company_id in (select public.perm_cos('hr_emp')));
revoke all on public.establishments from public, anon, authenticated; grant select on public.establishments to authenticated;
drop trigger if exists a0_ro_guard on public.establishments;
create trigger a0_ro_guard before insert or update or delete on public.establishments for each row execute function public.ro_guard();
do $$ begin
  if not exists(select 1 from pg_constraint where conname = 'employees_establishment_fk') then
    alter table public.employees add constraint employees_establishment_fk foreign key (establishment_id) references public.establishments(id) on delete set null; end if; end $$;
create index if not exists employees_establishment_idx on public.employees(establishment_id) where establishment_id is not null;
create or replace function public.employees_est_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.establishment_id is not null and not exists(select 1 from public.establishments where id = new.establishment_id and company_id = new.company_id) then
    raise exception 'المنشأة لا تخص شركتك'; end if;
  return new;
end $$;
drop trigger if exists employees_est_guard on public.employees;
create trigger employees_est_guard before insert or update of establishment_id on public.employees for each row execute function public.employees_est_guard();
create or replace function public.establishment_save(p_company uuid, p_id uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := p_id;
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if public.hr4_txt(p->>'name', 120) is null or public.hr4_txt(p->>'mol_no', 30) is null then raise exception 'اكتب اسم المنشأة ورقمها'; end if;
  if p_id is null then
    insert into public.establishments(company_id, name, mol_no, gosi_no, cr_no) values (p_company, btrim(p->>'name'), btrim(p->>'mol_no'), public.hr4_txt(p->>'gosi_no', 30), public.hr4_txt(p->>'cr_no', 30)) returning id into v;
  else
    update public.establishments set name = btrim(p->>'name'), mol_no = btrim(p->>'mol_no'), gosi_no = public.hr4_txt(p->>'gosi_no', 30), cr_no = public.hr4_txt(p->>'cr_no', 30),
      active = coalesce((p->>'active')::boolean, true) where id = p_id and company_id = p_company;
    if not found then raise exception 'المنشأة غير موجودة'; end if;
  end if;
  return v;
end $$;
create or replace function public.establishment_assign(p_company uuid, p_est uuid, p_emps uuid[]) returns int language plpgsql security definer set search_path = public as $$
declare n int;
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  update public.employees e set establishment_id = p_est where e.company_id = p_company and e.id = any(p_emps)
     and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id));
  get diagnostics n = row_count; return n;
end $$;

-- file templates: {banks: [{bank, codes[], headers[], map[], ext}], wps: {...}, ins: {...}}
alter table public.companies add column if not exists file_tpls jsonb not null default '{}'::jsonb;
create or replace function public.file_tpl_ok(t jsonb) returns boolean language sql immutable set search_path = public as $$
  select coalesce(jsonb_typeof(t->'headers') = 'array' and jsonb_typeof(t->'map') = 'array' and jsonb_array_length(t->'headers') = jsonb_array_length(t->'map')
     and jsonb_array_length(t->'headers') between 1 and 60 and length(t::text) < 20000, false) $$;
create or replace function public.file_tpl_set(p_company uuid, p_key text, p_tpl jsonb) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner','admin','hr','finance']);
  if p_key not in ('banks','wps','ins') then raise exception 'قالب غير معروف'; end if;
  if p_tpl is not null and p_tpl <> 'null'::jsonb then
    if p_key = 'banks' then
      if jsonb_typeof(p_tpl) <> 'array' or jsonb_array_length(p_tpl) > 12 or exists(select 1 from jsonb_array_elements(p_tpl) x where not public.file_tpl_ok(x)) then raise exception 'قالب ملف البنك غير صحيح'; end if;
    elsif not public.file_tpl_ok(p_tpl) then raise exception 'القالب غير صحيح'; end if;
  end if;
  update public.companies set file_tpls = case when p_tpl is null or p_tpl = 'null'::jsonb then coalesce(file_tpls, '{}'::jsonb) - p_key else coalesce(file_tpls, '{}'::jsonb) || jsonb_build_object(p_key, p_tpl) end
   where id = p_company;
end $$;

-- the import and the update accept the new columns. A call keeps its limit (1,000 / 3,000 rows): the time grows with the square of the
-- rows, so the app sends a big file in parts of 500 (measured with 5,000 employees: about 2 seconds a part)
select public.b2_patch('public.import_employees(uuid, jsonb)', array[
  'and emp_no = v), r, ln);', 'and emp_no = v), r, ln);
    if r ?| array[''shift'',''branch'',''grade'',''establishment'',''service_from'',''gosi_new'',''custom'',''advance_left''] then
      perform public.emp_apply_more(p_company, (select id from public.employees where company_id = p_company and emp_no = v), r, ln); end if;']);
select public.b2_patch('public.update_employees(uuid, jsonb)', array[
  '''leave_open_days'',''leave_open_date'']', '''leave_open_days'',''leave_open_date'',''shift'',''branch'',''grade'',''establishment'',''service_from'',''gosi_new'',''custom'']',
  'perform public.emp_apply_profile(p_company, e.id, r, ln);', 'perform public.emp_apply_profile(p_company, e.id, r, ln);
    perform public.emp_apply_more(p_company, e.id, r - ''advance_left'', ln);']);

-- ================= 4. advances with written consent (Art. 92) =================
-- Art. 92(1): the instalment of an employer's loan is at most 10% of the wage unless the worker agrees in writing. The consent is
-- recorded (who, when, on the screen or on paper); whatever he agrees to, all deductions stay within half the wage (Art. 93).
alter table public.companies add column if not exists advance_over10 boolean not null default false;
create or replace function public.advance_over10_set(p_company uuid, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
begin perform public.require_role(p_company, array['owner','admin']); update public.companies set advance_over10 = coalesce(p_on, false) where id = p_company; end $$;
-- pure (tested): the share of one payroll the advances may take = the consented instalments in full + the others up to 10%
create or replace function public.advance_cap_of(p_gross numeric, p_consented numeric, p_other numeric) returns numeric language sql immutable set search_path = public as $$
  select coalesce(p_consented, 0) + least(coalesce(p_other, 0), round(p_gross * 0.10, 2)) $$;
create or replace function public.advance_cap(p_run uuid, p_emp uuid, p_gross numeric) returns numeric language sql stable security definer set search_path = public as $$
  select greatest(round(p_gross * 0.10, 2), public.advance_cap_of(p_gross, coalesce(sum(d.amount) filter (where q.payload ? 'consent'), 0), coalesce(sum(d.amount) filter (where not q.payload ? 'consent'), 0)))
    from public.advance_deductions d join public.requests q on q.id = d.request_id where d.run_id = p_run and q.employee_id = p_emp $$;
select public.b2_patch('public.payroll_line_recalc(uuid, uuid)', array[
  'declare r public.payroll_runs;', 'declare acap numeric := 0; r public.payroll_runs;',
  'if adv_sched > least(adv_sched, round(gp * 0.10, 2), room) then', 'acap := public.advance_cap(p_run, p_emp, gp);                                  -- 0305: consented instalments beyond 10% (Art. 92)
  if adv_sched > least(adv_sched, acap, room) then',
  'sum(d.amount) over (order by d.request_id) running', 'sum(d.amount) over (order by (q.payload ? ''consent'') desc, d.request_id) running',
  'least(adv_sched, round(gp * 0.10, 2), room)', 'least(adv_sched, acap, room)']);
select public.b2_patch('public.submit_request(uuid, text, text, date, date, numeric, jsonb, text)', array[
  'if p_sub = ''annual'' then d := d - public.holidays_in(p_company, p_from, p_to); end if;', 'if p_sub = ''annual'' then d := public.annual_days_count(me, p_from, p_to); end if;     -- 0305: the branch''s holidays, calendar or working days',
  'if coalesce((p_payload->>''inst'')::int, 1) < minst then', 'p_payload := p_payload - ''consent'' - ''opening'' - ''loan'';
      if coalesce((p_payload->>''inst'')::int, 1) < minst and coalesce(p_payload->>''over10'', '''') = ''true'' and (select advance_over10 from public.companies where id = p_company) then
        if p_amount / greatest(coalesce((p_payload->>''inst'')::int, 1), 1) > round(g * 0.5, 2) then raise exception ''القسط لا يزيد على نصف الأجر حتى بموافقتك (م93)''; end if;
        p_payload := (p_payload - ''over10'') || jsonb_build_object(''consent'', jsonb_build_object(''at'', now(), ''by'', ''app'', ''pct'', round(p_amount / greatest(coalesce((p_payload->>''inst'')::int, 1), 1) / nullif(g, 0) * 100, 1)));
      elsif coalesce((p_payload->>''inst'')::int, 1) < minst then']);
-- a loan recorded by HR (housing, car, other): any amount, up to 120 instalments; finance approves and the journal follows (kind «advance»)
create or replace function public.emp_loan_create(p_emp uuid, p_loan text, p_amount numeric, p_inst int, p_consent_on date default null, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare e public.employees; g numeric; per numeric; v uuid;
begin
  select * into e from public.employees where id = p_emp;
  if e.id is null or not coalesce(public.hr4_can(e.company_id), false) or not coalesce(public.hr4_emp_ok(e.company_id, p_emp), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.not_own_pay(e.company_id, p_emp);
  if p_loan not in ('housing','car','other') then raise exception 'نوع القرض غير معروف'; end if;
  if coalesce(p_amount, 0) <= 0 or coalesce(p_inst, 0) not between 1 and 120 then raise exception 'أدخل المبلغ وعدد الأقساط (حتى 120)'; end if;
  if e.end_date is not null then raise exception 'انتهت خدمة الموظف'; end if;
  g := public.gross_wage(e); per := round(p_amount / p_inst, 2);
  if per > round(g * 0.5, 2) then raise exception 'القسط لا يزيد على نصف الأجر (م93)'; end if;
  if per > round(g * 0.10, 2) and p_consent_on is null then raise exception 'القسط % يزيد على 10%% من الأجر: سجّل تاريخ موافقة الموظف الكتابية (م92)', per; end if;
  if p_consent_on > public.riyadh_today() then raise exception 'تاريخ الموافقة في المستقبل'; end if;
  insert into public.requests(company_id, employee_id, kind, amount, payload, note, route, step, status)
  values (e.company_id, p_emp, 'advance', round(p_amount, 2), jsonb_strip_nulls(jsonb_build_object('inst', p_inst, 'loan', p_loan, 'by_hr', true,
     'consent', case when p_consent_on is not null then jsonb_build_object('at', p_consent_on, 'by', 'paper', 'pct', round(per / nullif(g, 0) * 100, 1)) end)), public.hr4_txt(p_note, 300), array['f'], 0, 'pending') returning id into v;
  insert into public.request_actions(request_id, actor, action) values (v, auth.uid(), 'submitted');
  return v;
end $$;

-- ================= 5. letters =================
alter table public.letters drop constraint if exists letters_kind_check;
alter table public.letters add constraint letters_kind_check check (kind in ('salary','service','employment','embassy','bank'));
-- the letter itself, without a permission test: called by issue_letter (tested caller) and by the approval of a letter request
create or replace function public.letter_make(p_emp uuid, p_kind text, p_lang text, p_to text, p_salary boolean, p_nat text, p_request uuid, p_en jsonb, p_more jsonb) returns public.letters
language plpgsql security definer set search_path = public as $$
declare e public.employees; c public.companies; td date := public.riyadh_today(); dept text; l public.letters; v_sal boolean := coalesce(p_salary, true); m jsonb;
begin
  select * into e from public.employees where id = p_emp;
  if p_kind not in ('salary','service','employment','embassy','bank') then raise exception 'نوع الخطاب غير معروف'; end if;
  if coalesce(p_lang, 'ar') not in ('ar','en') then raise exception 'لغة الخطاب غير معروفة'; end if;
  if p_kind <> 'service' and e.end_date is not null and e.end_date < td then raise exception 'الموظف ليس على رأس العمل — أصدر له شهادة خدمة'; end if;
  if p_kind = 'service' then
    if e.end_date is null then raise exception 'شهادة الخدمة تصدر عند انتهاء العلاقة التعاقدية — سجّل تاريخ نهاية الخدمة أولاً (م64)'; end if;
    if e.end_date > td then raise exception 'تصدر شهادة الخدمة في آخر يوم عمل أو بعده (م64)'; end if;
    v_sal := true;   -- Art. 64: the last wage is a required part of the certificate
  end if;
  if p_kind = 'employment' then v_sal := false; end if;
  if p_kind = 'bank' then v_sal := true; end if;
  if p_kind = 'embassy' then
    if coalesce(p_more->>'from', '') !~ '^\d{4}-\d{2}-\d{2}$' or coalesce(p_more->>'until', '') !~ '^\d{4}-\d{2}-\d{2}$' or (p_more->>'until')::date < (p_more->>'from')::date then raise exception 'حدد تاريخ السفر والعودة لخطاب السفارة'; end if;
  end if;
  m := jsonb_strip_nulls(jsonb_build_object('purpose', public.hr4_txt(p_more->>'purpose', 200), 'country', public.hr4_txt(p_more->>'country', 80), 'from', public.hr4_txt(p_more->>'from', 10), 'until', public.hr4_txt(p_more->>'until', 10),
        'iban', case when p_kind = 'bank' then e.iban end));
  if p_request is not null and exists(select 1 from public.letters where request_id = p_request and lang = coalesce(p_lang, 'ar')) then raise exception 'صدر خطاب لهذا الطلب بهذه اللغة — اطبعه من سجل الخطابات'; end if;
  select * into c from public.companies where id = e.company_id;
  select name into dept from public.departments where id = e.department_id;
  insert into public.letters(company_id, employee_id, kind, lang, ref_no, addressee, with_salary, request_id, data)
  values (e.company_id, e.id, p_kind, coalesce(p_lang, 'ar'), public.next_doc_no(e.company_id, 'LTR'), nullif(trim(p_to), ''), v_sal, p_request,
    jsonb_build_object(
      'company', jsonb_build_object('name', c.name, 'cr_no', c.cr_no, 'vat_no', c.vat_no, 'address', c.address),
      'employee', jsonb_build_object('full_name', e.full_name, 'emp_no', e.emp_no, 'gender', e.gender, 'is_saudi', e.is_saudi,
        'nationality', coalesce(nullif(trim(p_nat), ''), case when e.is_saudi then 'سعودي' end), 'national_id', e.national_id,
        'job_title', e.job_title, 'department', dept, 'hire_date', e.hire_date, 'end_date', case when p_kind = 'service' then e.end_date end),
      'wage', case when v_sal then jsonb_build_object('basic', e.basic, 'housing', e.housing, 'transport', e.transport, 'other', public.emp_allow(e.id, current_date), 'gross', public.gross_wage(e)) end,
      'en', jsonb_strip_nulls(jsonb_build_object('name', coalesce(nullif(trim(p_en->>'name'), ''), e.full_name_en), 'job', coalesce(nullif(trim(p_en->>'job'), ''), e.job_title_en),
        'company', coalesce(nullif(trim(p_en->>'company'), ''), c.name_en))),
      'more', m, 'date', td))
  returning * into l;
  return l;
end $$;
drop function if exists public.issue_letter(uuid, text, text, text, boolean, text, uuid, jsonb);
create or replace function public.issue_letter(p_emp uuid, p_kind text, p_lang text default 'ar', p_to text default null, p_salary boolean default true, p_nat text default null, p_request uuid default null, p_en jsonb default null, p_more jsonb default null) returns public.letters
language plpgsql security definer set search_path = public as $$
declare e public.employees; r public.requests;
begin
  select * into e from public.employees where id = p_emp;
  if not found then raise exception 'الموظف غير موجود'; end if;
  if not coalesce(public.has_role(e.company_id, array['owner','admin','hr']), false) then
    -- an employee prints his own letter only against an approved request, and never the service certificate
    if e.id is distinct from public.my_employee(e.company_id) or p_kind = 'service' then raise exception 'غير مصرح' using errcode = '42501'; end if;
    select * into r from public.requests where id = p_request and employee_id = e.id and kind = 'cert' and status = 'approved';
    if not found then raise exception 'يصدر الخطاب بعد اعتماد طلب التعريف بالراتب'; end if;
    if p_kind is distinct from coalesce(r.payload->'ltr'->>'kind', 'salary') then raise exception 'نوع الخطاب يختلف عن الطلب المعتمد'; end if;
  elsif p_request is not null then
    select * into r from public.requests where id = p_request and employee_id = e.id and kind = 'cert';
    if not found then raise exception 'الطلب لا يخص هذا الموظف'; end if;
  end if;
  return public.letter_make(p_emp, p_kind, p_lang, p_to, p_salary, p_nat, r.id, p_en, p_more);
end $$;
alter table public.request_actions drop constraint if exists request_actions_action_check;
alter table public.request_actions add constraint request_actions_action_check check (action in ('submitted','approved','rejected','cancelled','attached','verified','note'));
-- a letter request says which letter, to whom and in which language; the letter is issued the moment the request is approved
create or replace function public.cert_auto() returns trigger language plpgsql security definer set search_path = public as $$
declare x jsonb := new.payload->'ltr';
begin
  if new.kind = 'cert' and new.status = 'approved' and (tg_op = 'INSERT' or old.status is distinct from 'approved') and x is not null and x->>'kind' in ('salary','employment','embassy','bank')
     and not exists(select 1 from public.letters where request_id = new.id) then
    begin
      perform public.letter_make(new.employee_id, x->>'kind', coalesce(x->>'lang', 'ar'), x->>'to', coalesce((x->>'salary')::boolean, true), null, new.id, x->'en', x);
    exception when raise_exception then
      insert into public.request_actions(request_id, actor, action, note) values (new.id, auth.uid(), 'note', 'لم يصدر الخطاب آليا: ' || sqlerrm);
    end;
  end if;
  return null;
end $$;
drop trigger if exists cert_auto on public.requests;
create trigger cert_auto after insert or update of status on public.requests for each row when (new.kind = 'cert') execute function public.cert_auto();

-- ================= 7. end of service =================
-- Art. 2: the wage is the actual wage, commissions included; Art. 86: the two sides may agree to leave the commissions out of the
-- award's wage. The law gives no averaging rule for a commission beside a basic wage: the months averaged are the company's setting.
alter table public.companies add column if not exists eos_commission text not null default 'include';
alter table public.companies add column if not exists eos_commission_months int not null default 12;
do $$ begin
  if not exists(select 1 from pg_constraint where conname = 'companies_eos_commission_chk') then
    alter table public.companies add constraint companies_eos_commission_chk check (eos_commission in ('include','exclude') and eos_commission_months between 1 and 24); end if; end $$;
create or replace function public.eos_commission_set(p_company uuid, p_mode text, p_months int) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner','admin']);
  if p_mode not in ('include','exclude') or coalesce(p_months, 0) not between 1 and 24 then raise exception 'اختيار غير صحيح'; end if;
  update public.companies set eos_commission = p_mode, eos_commission_months = p_months where id = p_company;
end $$;
-- the monthly average of the approved commissions before the end of service
create or replace function public.commission_avg(p_emp uuid, p_end date) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(round(sum(c.amount) filter (where c.year * 12 + c.month > extract(year from p_end) * 12 + extract(month from p_end) - m.n) / greatest(1, least(m.n, m.served)), 2), 0)
    from public.employees e join public.companies co on co.id = e.company_id
    cross join lateral (select co.eos_commission_months n, ((extract(year from p_end) - extract(year from e.hire_date)) * 12 + extract(month from p_end) - extract(month from e.hire_date) + 1)::int served) m
    left join public.commissions c on c.employee_id = e.id and c.status in ('approved','payroll') and c.year * 12 + c.month <= extract(year from p_end) * 12 + extract(month from p_end)
   where e.id = p_emp group by m.n, m.served $$;
select public.b2_patch('public.eos_for_employee(uuid, date, text, date)', array[
  'declare e public.employees; w numeric;', 'declare e public.employees; w numeric; we numeric; cm text;',
  'select contract_calendar into cal from public.companies', 'select contract_calendar, eos_commission into cal, cm from public.companies',
  'w := public.gross_wage(e);                       -- Art. 84: last wage', 'w := e.basic + e.housing + e.transport + public.emp_allow(e.id, p_end) + public.commission_avg(e.id, p_end);   -- 0305: Art. 84 and 2, the last actual wage: the allowances of the last day and the commissions
  we := case when cm = ''exclude'' then w - public.commission_avg(e.id, p_end) else w end;                             -- Art. 86',
  'sd := (p_end - e.hire_date + 1) - ex;', 'sd := (p_end - coalesce(e.service_from, e.hire_date) + 1) - ex;',
  'public.service_years(e.hire_date, p_end - ex, cal)', 'public.service_years(coalesce(e.service_from, e.hire_date), p_end - ex, cal)',
  'then w / 2 * y else w / 2 * 5 + w * (y - 5) end;', 'then we / 2 * y else we / 2 * 5 + we * (y - 5) end;']);
select public.b2_patch('public.eos_liability(uuid, date, jsonb)', array['public.service_years(e.hire_date,', 'public.service_years(coalesce(e.service_from, e.hire_date),']);
select public.b2_patch('public.eos_obligation_rows(uuid, date, uuid[])', array['public.eos_calc(w, e.hire_date, greatest(p_as_of - ex, e.hire_date),', 'public.eos_calc(w, coalesce(e.service_from, e.hire_date), greatest(p_as_of - ex, coalesce(e.service_from, e.hire_date)),']);

-- pure (tested). Art. 75: days of notice for an open-ended contract: 30 from a monthly-paid worker, 60 from the employer, 30 from
-- either side when the wage is not monthly. A fixed-term contract, probation, an agreement and the other endings need none.
create or replace function public.notice_days(p_reason text, p_contract text, p_monthly boolean) returns int language sql immutable set search_path = public as $$
  select case when coalesce(p_contract, '') <> 'indefinite' then 0
              when p_reason = 'resign' then 30
              when p_reason = 'employer' then case when coalesce(p_monthly, true) then 60 else 30 end else 0 end $$;
-- Art. 88: within one week, or two when the worker ended the contract
create or replace function public.settle_due(p_end date, p_reason text) returns date language sql immutable set search_path = public as $$
  select p_end + case when coalesce(p_reason, '') like 'resign%' then 14 else 7 end $$;

create table if not exists public.final_settlements (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  end_date date not null, reason text not null, contract_end date, notice_on date,
  data jsonb not null, total numeric(14,2) not null,
  status text not null default 'draft' check (status in ('draft','approved','paid','cancelled')),
  due_on date not null, paid_on date, wage_in boolean not null default false,
  created_by uuid default auth.uid(), created_name text, created_at timestamptz not null default now(),
  approved_by uuid, approved_name text, approved_at timestamptz
);
create unique index if not exists final_settlements_live on public.final_settlements(employee_id) where status <> 'cancelled';
create index if not exists final_settlements_co on public.final_settlements(company_id, end_date);
alter table public.final_settlements enable row level security;
drop policy if exists fst_read on public.final_settlements;
create policy fst_read on public.final_settlements for select using (
  (company_id in (select public.role_cos(array['owner','admin','hr','finance'])) and (company_id in (select public.unscoped_cos()) or public.emp_branch_ok(company_id, employee_id)))
  or (employee_id in (select public.my_emp_ids()) and status in ('approved','paid')));
revoke all on public.final_settlements from public, anon, authenticated; grant select on public.final_settlements to authenticated;
drop trigger if exists a0_ro_guard on public.final_settlements;
create trigger a0_ro_guard before insert or update or delete on public.final_settlements for each row execute function public.ro_guard();

-- an approved settlement that already carries the last month's wage keeps the employee out of that month's payroll
create or replace function public.fs_covers(p_emp uuid, p_ms date) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.final_settlements f where f.employee_id = p_emp and f.wage_in and f.status in ('approved','paid') and date_trunc('month', f.end_date)::date = p_ms) $$;
select public.b2_patch('public.payroll_prepare(uuid, integer, integer, date)', array['x.pay_basis = ''monthly''', 'x.pay_basis = ''monthly'' and not public.fs_covers(x.id, ms)']);

-- the whole settlement on one page: award, leave, compensation, the last month's wage, notice, compensatory hours, tickets, advance
create or replace function public.settlement_calc(p_emp uuid, p_end date, p_reason text, p_contract_end date default null, p_notice_on date default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare e public.employees; x record; ms date; me date; wm record; paid boolean; ab numeric := 0; ab_amt numeric := 0; lw numeric := 0; gnew boolean; ge numeric := 0; gr numeric := 0; k numeric;
  ct public.contracts; nd int; given int; short int; namt numeric := 0; cb numeric; cpay numeric; tk record; tpay numeric := 0; adv numeric; tot numeric; daily numeric; v_last jsonb;
begin
  select * into e from public.employees where id = p_emp;
  if not found then raise exception 'الموظف غير موجود'; end if;
  perform public.require_role(e.company_id, array['owner','admin','hr','finance']);
  if not coalesce(public.hr4_emp_ok(e.company_id, p_emp), false) then raise exception 'الموظف خارج فروعك' using errcode = '42501'; end if;
  select * into x from public.eos_for_employee(p_emp, p_end, p_reason, p_contract_end);
  -- the last month: the days worked up to the end, on the payroll's 30-day basis, less unpaid leave and absence, with GOSI
  ms := date_trunc('month', p_end)::date; me := (ms + interval '1 month - 1 day')::date;
  paid := exists(select 1 from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id where l.employee_id = p_emp and r.year = extract(year from p_end) and r.month = extract(month from p_end) and r.status <> 'draft');
  if coalesce(e.pay_basis, 'monthly') = 'monthly' and not paid then
    select * into wm from public.wage_month(p_emp, ms, me);
    k := case when e.end_date is not null and e.end_date <= p_end then wm.days else least(30, case when p_end = me then 30 else p_end - ms + 1 end) - case when e.hire_date > ms then e.hire_date - ms else 0 end end;
    k := greatest(0, k); daily := wm.rate_gross / 30;
    select count(distinct z.d) into ab from (
      select g::date d from public.requests q cross join lateral generate_series(greatest(q.from_date, ms), least(q.to_date, p_end), interval '1 day') g where q.employee_id = p_emp and q.kind = 'leave' and q.sub = 'unpaid' and q.status = 'approved' and q.to_date >= ms and q.from_date <= p_end
      union select a from public.absent_dates(p_emp, ms, p_end) a) z;
    ab := least(ab, k); ab_amt := round(daily * ab, 2);
    lw := round(daily * k, 2);
    gnew := public.gosi_is_new(e.gosi_new, e.hire_date);
    ge := round(public.gosi_emp_for(e, wm.rate_basic, wm.rate_housing, gnew, me) * k / 30, 2); gr := round(public.gosi_er_for(e, wm.rate_basic, wm.rate_housing, gnew, me) * k / 30, 2);
    v_last := jsonb_build_object('days', k, 'amount', lw, 'absent_days', ab, 'absent', ab_amt, 'gosi', ge, 'gosi_er', gr, 'net', lw - ab_amt - ge);
  else v_last := jsonb_build_object('days', 0, 'amount', 0, 'absent_days', 0, 'absent', 0, 'gosi', 0, 'gosi_er', 0, 'net', 0, 'covered', paid); end if;
  -- the notice (Art. 75) and its pay when it was not kept (Art. 76): the side that ended the contract pays the other
  select * into ct from public.contracts c where c.employee_id = p_emp and c.start_date <= p_end order by (c.status = 'active') desc, c.start_date desc limit 1;
  nd := public.notice_days(p_reason, ct.contract_type, ct.monthly_paid);
  given := case when p_notice_on is null then null else greatest(0, p_end - p_notice_on) end;
  short := case when nd = 0 or given is null then 0 else greatest(0, nd - given) end;
  namt := round(x.wage / 30 * short, 2);
  select greatest(0, balance_hours) into cb from public.comp_balance(p_emp);
  cpay := round(coalesce(cb, 0) * x.wage / 30 / 8, 2);
  select * into tk from public.ticket_status(p_emp, p_end);
  if found and tk.amount is not null then tpay := round(tk.available * tk.persons * tk.amount, 2); end if;
  select coalesce(sum(public.advance_remaining(q.id)), 0) into adv from public.requests q where q.employee_id = p_emp and q.kind = 'advance' and q.status = 'approved';
  tot := x.total + (v_last->>'net')::numeric + case when p_reason = 'employer' then namt else -namt end + cpay + tpay - adv;
  return to_jsonb(x) || jsonb_build_object('award_wage', case when (select eos_commission from public.companies where id = e.company_id) = 'exclude' then x.wage - public.commission_avg(p_emp, p_end) else x.wage end,
    'commission', public.commission_avg(p_emp, p_end), 'last', v_last,
    'notice', jsonb_build_object('required', nd, 'given', given, 'short', short, 'amount', namt, 'side', case when p_reason = 'employer' then 'company' else 'worker' end, 'contract', ct.contract_type),
    'comp_hours', coalesce(cb, 0), 'comp_pay', cpay, 'tickets', case when tk.available > 0 then jsonb_build_object('n', tk.available, 'persons', tk.persons, 'amount', tk.amount, 'pay', tpay) end,
    'advance', adv, 'due_on', public.settle_due(p_end, p_reason), 'grand', round(tot, 2));
end $$;

create or replace function public.settlement_save(p_emp uuid, p_end date, p_reason text, p_contract_end date default null, p_notice_on date default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare e public.employees; d jsonb; v uuid; old public.final_settlements;
begin
  select * into e from public.employees where id = p_emp;
  if e.id is null or not coalesce(public.hr4_can(e.company_id), false) or not coalesce(public.hr4_emp_ok(e.company_id, p_emp), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.not_own_pay(e.company_id, p_emp);
  if e.end_date is distinct from p_end then raise exception 'سجّل تاريخ نهاية الخدمة (%) في ملف الموظف أولا', p_end; end if;
  select * into old from public.final_settlements where employee_id = p_emp and status <> 'cancelled' for update;
  if old.id is not null and old.status <> 'draft' then raise exception 'المخالصة معتمدة ولا تُعدّل'; end if;
  d := public.settlement_calc(p_emp, p_end, p_reason, p_contract_end, p_notice_on);
  if old.id is not null then
    update public.final_settlements set end_date = p_end, reason = p_reason, contract_end = p_contract_end, notice_on = p_notice_on, data = d, total = (d->>'grand')::numeric, due_on = (d->>'due_on')::date,
      wage_in = (d->'last'->>'days')::numeric > 0, created_by = auth.uid(), created_name = public.signer_name(e.company_id), created_at = now() where id = old.id;
    return old.id;
  end if;
  insert into public.final_settlements(company_id, employee_id, end_date, reason, contract_end, notice_on, data, total, due_on, wage_in, created_name)
  values (e.company_id, p_emp, p_end, p_reason, p_contract_end, p_notice_on, d, (d->>'grand')::numeric, (d->>'due_on')::date, (d->'last'->>'days')::numeric > 0, public.signer_name(e.company_id)) returning id into v;
  return v;
end $$;
-- approve (owner / admin / HR), cancel, or record the payment (finance or the owner)
create or replace function public.settlement_act(p_id uuid, p_act text, p_on date default null) returns void language plpgsql security definer set search_path = public as $$
declare f public.final_settlements;
begin
  select * into f from public.final_settlements where id = p_id for update;
  if not found or not coalesce(public.hr4_emp_ok(f.company_id, f.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_act = 'paid' then
    perform public.require_role(f.company_id, array['owner','admin','finance']); perform public.not_own_pay(f.company_id, f.employee_id);
    if f.status <> 'approved' then raise exception 'اعتمد المخالصة أولا'; end if;
    if coalesce(p_on, public.riyadh_today()) > public.riyadh_today() then raise exception 'تاريخ الصرف في المستقبل'; end if;
    update public.final_settlements set status = 'paid', paid_on = coalesce(p_on, public.riyadh_today()) where id = p_id; return;
  end if;
  perform public.require_role(f.company_id, array['owner','admin','hr']); perform public.not_own_pay(f.company_id, f.employee_id);
  if p_act = 'approve' then
    if f.status <> 'draft' then raise exception 'سبق اعتماد المخالصة'; end if;
    -- the last month's wage is paid here: his line leaves that month's payroll while it is still a draft (as payroll_prepare does)
    if f.wage_in then
      if exists(select 1 from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id where l.employee_id = f.employee_id and r.year = extract(year from f.end_date) and r.month = extract(month from f.end_date) and r.status <> 'draft') then
        raise exception 'اعتُمد مسير الشهر وفيه أجره: أعد حساب المخالصة'; end if;
      delete from public.advance_deductions d using public.payroll_runs r, public.requests q where d.run_id = r.id and r.company_id = f.company_id and r.status = 'draft' and r.year = extract(year from f.end_date) and r.month = extract(month from f.end_date) and q.id = d.request_id and q.employee_id = f.employee_id;
      delete from public.payroll_lines l using public.payroll_runs r where l.run_id = r.id and r.company_id = f.company_id and r.status = 'draft' and r.year = extract(year from f.end_date) and r.month = extract(month from f.end_date) and l.employee_id = f.employee_id;
    end if;
    update public.final_settlements set status = 'approved', approved_by = auth.uid(), approved_name = public.signer_name(f.company_id), approved_at = now() where id = p_id;
  elsif p_act = 'cancel' then
    if f.status = 'paid' then raise exception 'المخالصة مصروفة'; end if;
    update public.final_settlements set status = 'cancelled' where id = p_id;
  else raise exception 'إجراء غير معروف'; end if;
end $$;
-- the off-cycle settlement run takes the approved settlement as it is (Art. 88 allows deducting debts due because of the work)
create or replace function public.pay_oc_fill_final(p_run uuid, p_settlement uuid) returns numeric language plpgsql security definer set search_path = public as $$
declare r public.pay_oc_runs; f public.final_settlements; d jsonb; ps jsonb := '[]'; a_eos text; a_lv text; w numeric; nt numeric; ded numeric; ge numeric; gr numeric; v_net numeric;
begin
  select * into r from public.pay_oc_runs where id = p_run;
  if not found or not coalesce(public.pay_prep_ok(r.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.kind <> 'settlement' then raise exception 'هذا الإجراء لمسير المخالصات'; end if;
  select * into f from public.final_settlements where id = p_settlement and company_id = r.company_id;
  if not found or f.status <> 'approved' then raise exception 'اعتمد المخالصة أولا'; end if;
  if exists(select 1 from public.pay_oc_lines l join public.pay_oc_runs x on x.id = l.run_id where l.employee_id = f.employee_id and x.kind = 'settlement' and x.id <> p_run) then raise exception 'المخالصة موجودة في مسير آخر'; end if;
  d := f.data;
  a_eos := case when exists(select 1 from public.accounts where company_id = r.company_id and code = '2500' and not is_header) then '2500' else '5200' end;
  a_lv := case when exists(select 1 from public.accounts where company_id = r.company_id and code = '2510' and not is_header) then '2510' else '5200' end;
  -- the notice the worker owes lowers the wage part first (Art. 76)
  nt := case when d->'notice'->>'side' = 'worker' then (d->'notice'->>'amount')::numeric else 0 end;
  w := (d->'last'->>'amount')::numeric - (d->'last'->>'absent')::numeric;
  ge := (d->'last'->>'gosi')::numeric; gr := (d->'last'->>'gosi_er')::numeric;
  ded := (d->>'advance')::numeric + greatest(0, nt - greatest(w - ge, 0)); w := w - least(nt, greatest(w - ge, 0));
  if w > 0 then ps := ps || jsonb_build_array(jsonb_build_object('a', '5200', 'amt', w, 't', 'أجر أيام الشهر الأخير')); end if;
  if (d->>'award')::numeric > 0 then ps := ps || jsonb_build_array(jsonb_build_object('a', a_eos, 'amt', (d->>'award')::numeric, 't', 'مكافأة نهاية الخدمة')); end if;
  if (d->>'leave_pay')::numeric + (d->>'comp_pay')::numeric > 0 then ps := ps || jsonb_build_array(jsonb_build_object('a', a_lv, 'amt', (d->>'leave_pay')::numeric + (d->>'comp_pay')::numeric, 't', 'بدل الإجازات (م111)')); end if;
  if (d->>'compensation')::numeric > 0 then ps := ps || jsonb_build_array(jsonb_build_object('a', '5200', 'amt', (d->>'compensation')::numeric, 't', 'تعويض (م77)')); end if;
  if d->'notice'->>'side' = 'company' and (d->'notice'->>'amount')::numeric > 0 then ps := ps || jsonb_build_array(jsonb_build_object('a', '5200', 'amt', (d->'notice'->>'amount')::numeric, 't', 'مقابل الإشعار (م76)')); end if;
  if coalesce((d->'tickets'->>'pay')::numeric, 0) > 0 then ps := ps || jsonb_build_array(jsonb_build_object('a', '5200', 'amt', (d->'tickets'->>'pay')::numeric, 't', 'تذاكر سفر مستحقة')); end if;
  if jsonb_array_length(ps) = 0 then raise exception 'لا توجد مستحقات في المخالصة'; end if;
  v_net := public.pay_oc_set_line(p_run, f.employee_id, 0, 0, 0, ded, 'مخالصة نهائية ' || f.end_date, ps);
  if ge + gr > 0 then
    if v_net - ge < 0 then raise exception 'الصافي بالسالب'; end if;
    update public.pay_oc_lines set gosi = ge, employer_gosi = gr, net = pay_oc_lines.net - ge where run_id = p_run and employee_id = f.employee_id returning pay_oc_lines.net into v_net; end if;
  return v_net;
end $$;
-- the entry of an off-cycle run lost an amount when one employee had two parts on the same account (the cost split counted the first
-- part as already allocated): the parts are added up per account first
select public.b2_patch('public.pay_oc_je_lines(uuid)', array[
  'pt as (select ln.employee_id,', 'p0 as (select ln.employee_id,',
  '''5210'', ln.eg from ln),', '''5210'', ln.eg from ln),
  pt as (select p0.employee_id, p0.br, p0.acc, sum(p0.amt) amt from p0 group by 1, 2, 3),']);
create or replace function public.fs_paid_sync() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'paid' and old.status is distinct from 'paid' and new.kind = 'settlement' then
    update public.final_settlements f set status = 'paid', paid_on = public.riyadh_today() where f.company_id = new.company_id and f.status = 'approved' and f.employee_id in (select employee_id from public.pay_oc_lines where run_id = new.id);
  end if;
  return null;
end $$;
drop trigger if exists fs_paid_sync on public.pay_oc_runs;
create trigger fs_paid_sync after update of status on public.pay_oc_runs for each row execute function public.fs_paid_sync();

-- who left and still waits for his dues (Art. 88), and the wages of last month not marked paid (Art. 90, 94)
alter table public.companies add column if not exists pay_day int;
do $$ begin if not exists(select 1 from pg_constraint where conname = 'companies_pay_day_chk') then alter table public.companies add constraint companies_pay_day_chk check (pay_day between 1 and 31); end if; end $$;
create or replace function public.pay_day_set(p_company uuid, p_day int) returns void language plpgsql security definer set search_path = public as $$
begin perform public.require_role(p_company, array['owner','admin','hr','finance']);
  if p_day is not null and p_day not between 1 and 31 then raise exception 'يوم الصرف من 1 إلى 31'; end if;
  update public.companies set pay_day = p_day where id = p_company; end $$;
create or replace function public.dues_rows(p_company uuid) returns table(emp uuid, name text, emp_no text, end_date date, reason text, due_on date, settlement uuid, status text, total numeric, paid_on date, late int)
language sql stable security definer set search_path = public as $$
  select e.id, e.full_name, e.emp_no, e.end_date, e.end_reason, public.settle_due(e.end_date, e.end_reason), f.id, coalesce(f.status, 'none'), f.total, f.paid_on,
         greatest(0, coalesce(f.paid_on, public.riyadh_today()) - public.settle_due(e.end_date, e.end_reason))
    from public.employees e left join public.final_settlements f on f.employee_id = e.id and f.status <> 'cancelled'
   where e.company_id = p_company and e.end_date is not null and e.end_date <= public.riyadh_today() + 30 and e.end_date > public.riyadh_today() - 365
     and not (f.id is null and exists(select 1 from public.pay_oc_lines l join public.pay_oc_runs r on r.id = l.run_id where l.employee_id = e.id and r.kind = 'settlement' and r.status = 'paid')) $$;
create or replace function public.dues_list(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner','admin','hr','finance']);
  return coalesce((select jsonb_agg(to_jsonb(d) order by (d.status = 'paid'), d.due_on) from public.dues_rows(p_company) d
                    where p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, d.emp)), '[]'::jsonb);
end $$;
create or replace function public.wages_late(p_company uuid) returns table(year int, month int, due date, run uuid, status text) language sql stable security definer set search_path = public as $$
  select extract(year from m.d)::int, extract(month from m.d)::int, x.due, r.id, coalesce(r.status, 'none')
    from public.companies c
    cross join lateral (select (date_trunc('month', public.riyadh_today()) - make_interval(months => k))::date d from generate_series(0, 1) k) m
    -- monthly wages once a month (Art. 90): the company's pay day, the month's last day when none is set
    cross join lateral (select least((m.d + interval '1 month - 1 day')::date, m.d + coalesce(c.pay_day, 31) - 1) due) x
    left join public.payroll_runs r on r.company_id = c.id and r.year = extract(year from m.d) and r.month = extract(month from m.d)
   where c.id = p_company and x.due < public.riyadh_today() and coalesce(r.status, 'none') <> 'paid'
     and exists(select 1 from public.payroll_runs z where z.company_id = c.id and z.status = 'paid')      -- companies that record their payments in Waad
     and c.created_at::date <= x.due $$;
revoke all on function public.wages_late(uuid) from public, anon, authenticated;
revoke all on function public.dues_rows(uuid) from public, anon, authenticated;
create or replace function public.wages_late_list(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin perform public.require_role(p_company, array['owner','admin','hr','finance']);
  return coalesce((select jsonb_agg(to_jsonb(w)) from public.wages_late(p_company) w), '[]'::jsonb); end $$;

-- ================= 8. IAS 19 assumptions on the server =================
create table if not exists public.eos_assumptions (
  id bigint generated always as identity primary key, company_id uuid not null references public.companies(id) on delete cascade,
  as_of date not null, a jsonb not null, note text, by_user uuid default auth.uid(), by_name text, at timestamptz not null default now());
create index if not exists eos_assumptions_co on public.eos_assumptions(company_id, at desc);
alter table public.eos_assumptions enable row level security;
drop policy if exists easm_read on public.eos_assumptions;
create policy easm_read on public.eos_assumptions for select using (company_id in (select public.role_cos(array['owner','admin','hr','finance'])) or company_id in (select public.perm_cos('reports')));
revoke all on public.eos_assumptions from public, anon, authenticated; grant select on public.eos_assumptions to authenticated;
drop trigger if exists a0_ro_guard on public.eos_assumptions;
create trigger a0_ro_guard before insert or update or delete on public.eos_assumptions for each row execute function public.ro_guard();
create or replace function public.eos_assume_save(p_company uuid, p_as_of date, p_a jsonb, p_note text default null) returns bigint language plpgsql security definer set search_path = public as $$
declare v bigint; k text;
begin
  perform public.require_role(p_company, array['owner','admin','hr','finance']);
  foreach k in array array['disc','growth','turnover','ret_age','horizon'] loop if jsonb_typeof(p_a->k) is distinct from 'number' then raise exception 'أكمل كل الافتراضات'; end if; end loop;
  perform public.eos_liability(p_company, p_as_of, p_a);            -- the same checks as the estimate itself
  insert into public.eos_assumptions(company_id, as_of, a, note, by_name) values (p_company, p_as_of, jsonb_build_object('disc', p_a->'disc', 'growth', p_a->'growth', 'turnover', p_a->'turnover', 'ret_age', p_a->'ret_age', 'horizon', p_a->'horizon'),
    public.hr4_txt(p_note, 500), public.signer_name(p_company)) returning id into v;
  return v;
end $$;

-- ================= 9. attendance review =================
-- No face matching (it needs an outside service). Waad points HR at the punches worth a look: the very same picture sent again,
-- the very same coordinates to the last digit on many days, a location with no accuracy, two employees at the same exact point
-- within two minutes, and a distance no one travels between two punches.
create or replace function public.att_suspects(p_company uuid, p_from date, p_to date) returns table(emp uuid, day date, kind text, detail text) language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.hr4_can(p_company, 'hr_att'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 92 then raise exception 'الفترة حتى 3 أشهر'; end if;
  return query
  with p as (
    select a.employee_id e, a.day d, v.t, v.la, v.ln, v.ac, v.ph from public.attendance a
      cross join lateral (values (a.check_in, a.in_lat, a.in_lng, a.in_acc, a.in_photo), (a.check_out, a.out_lat, a.out_lng, a.out_acc, a.out_photo)) v(t, la, ln, ac, ph)
     where a.company_id = p_company and a.day between p_from and p_to and v.t is not null and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, a.employee_id))),
  same as (select p.e, p.la, p.ln, count(distinct p.d) n, max(p.d) d from p where p.la is not null group by p.e, p.la, p.ln having count(distinct p.d) >= 5),
  pic as (select p.e, md5(p.ph) h, count(*) n, max(p.d) d from p where p.ph is not null group by p.e, md5(p.ph) having count(*) > 1),
  mv as (select p.e, p.d, p.t, p.la, p.ln, lag(p.t) over w pt, lag(p.la) over w pla, lag(p.ln) over w pln from p where p.la is not null window w as (partition by p.e order by p.t))
  select same.e, same.d, 'same_point', same.n || ' أيام' from same
  union all select pic.e, pic.d, 'same_photo', pic.n || ' مرات' from pic
  union all select distinct p.e, p.d, 'no_accuracy', null::text from p where p.la is not null and coalesce(p.ac, 0) <= 0
  union all select distinct a.e, a.d, 'together', (select x.full_name from public.employees x where x.id = b.e) from p a join p b on b.d = a.d and b.e <> a.e and b.la = a.la and b.ln = a.ln and abs(extract(epoch from a.t - b.t)) <= 120 where a.la is not null
  union all select mv.e, mv.d, 'jump', round((public.geo_km(mv.pla, mv.pln, mv.la, mv.ln))::numeric, 0) || ' كم' from mv
     where mv.pt is not null and public.geo_km(mv.pla, mv.pln, mv.la, mv.ln) > 50 and public.geo_km(mv.pla, mv.pln, mv.la, mv.ln) / greatest(extract(epoch from mv.t - mv.pt) / 3600.0, 0.02) > 900;
end $$;
create or replace function public.geo_km(a1 numeric, o1 numeric, a2 numeric, o2 numeric) returns double precision language sql immutable set search_path = public as $$
  select 12742 * asin(least(1, sqrt(power(sin(radians((a2 - a1)::float8) / 2), 2) + cos(radians(a1::float8)) * cos(radians(a2::float8)) * power(sin(radians((o2 - o1)::float8) / 2), 2)))) $$;

-- ================= 10. onboarding starts by itself =================
alter table public.companies add column if not exists onboard_auto boolean not null default true;
create or replace function public.onboard_auto_set(p_company uuid, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
begin perform public.require_role(p_company, array['owner','admin','hr']); update public.companies set onboard_auto = coalesce(p_on, true) where id = p_company; end $$;
create or replace function public.onboard_run(p_emp uuid, p_template uuid) returns int language plpgsql security definer set search_path = public as $$
declare e public.employees; t public.onboard_templates; ow jsonb; x jsonb; n int := 0;
begin
  select * into e from public.employees where id = p_emp;
  if exists(select 1 from public.onboard_tasks where employee_id = p_emp) then return -1; end if;
  if p_template is not null then select * into t from public.onboard_templates where id = p_template and company_id = e.company_id;
  else select * into t from public.onboard_templates y where y.company_id = e.company_id and y.active
         and (y.jd_id is null or y.jd_id = e.jd_id) and (y.department_id is null or y.department_id = e.department_id) and (y.branch_id is null or y.branch_id = e.branch_id)
       order by (y.jd_id is not null)::int * 4 + (y.department_id is not null)::int * 2 + (y.branch_id is not null)::int desc, y.created_at limit 1; end if;
  if t.id is null then return 0; end if;
  select onboard_owners into ow from public.companies where id = e.company_id;
  for x in select * from jsonb_array_elements(t.tasks) loop
    n := n + 1;
    insert into public.onboard_tasks(company_id, employee_id, template_id, title, role, assignee_emp, due_on, note, sort)
    values (e.company_id, p_emp, t.id, left(btrim(x->>'t'), 200), x->>'role',
      case x->>'role' when 'manager' then e.manager_id when 'buddy' then e.buddy_id when 'employee' then e.id
                      when 'hr' then null else nullif(ow->>(x->>'role'), '')::uuid end,
      e.hire_date + coalesce((x->>'days')::int, 0), public.hr4_txt(x->>'note', 500), n);
  end loop;
  return n;
end $$;
create or replace function public.onboard_start(p_emp uuid, p_template uuid) returns int language plpgsql security definer set search_path = public as $$
declare c uuid; n int;
begin
  select company_id into c from public.employees where id = p_emp;
  if c is null or not coalesce(public.has_role(c, array['owner','admin','hr']), false) or not coalesce(public.hr4_emp_ok(c, p_emp), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  n := public.onboard_run(p_emp, p_template);
  if n = -1 then raise exception 'بدأت مهام التهيئة لهذا الموظف'; elsif n = 0 then raise exception 'لا يوجد قالب مهام مناسب، أضف قالبا أولا'; end if;
  return n;
end $$;
-- a new employee (starting within the last month or later) gets the tasks of the matching template; the manager comes with a later
-- update when a file is imported, so an open manager task without an owner follows him
create or replace function public.onboard_auto() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    if new.hire_date >= public.riyadh_today() - 30 and new.end_date is null and (select onboard_auto from public.companies where id = new.company_id) then perform public.onboard_run(new.id, null); end if;
  else
    update public.onboard_tasks set assignee_emp = case role when 'manager' then new.manager_id else new.buddy_id end where employee_id = new.id and status = 'open'
      and ((role = 'manager' and new.manager_id is distinct from old.manager_id) or (role = 'buddy' and new.buddy_id is distinct from old.buddy_id));
  end if;
  return null;
end $$;
drop trigger if exists zz_onboard_auto on public.employees;
create trigger zz_onboard_auto after insert or update of manager_id, buddy_id on public.employees for each row execute function public.onboard_auto();

-- ================= 11. work regulation (Art. 13) =================
-- The company's work regulation is one of its policies (versions, acknowledgements and languages are there already); here its
-- approval number, dates and how it was announced. A penalty keeps the regulation's version and clause.
alter table public.companies add column if not exists work_reg jsonb;
alter table public.penalties add column if not exists reg_clause text;
alter table public.penalties add column if not exists reg_ref text;
create or replace function public.work_reg_set(p_company uuid, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare po public.policies;
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  select * into po from public.policies where id = nullif(p->>'policy_id', '')::uuid and company_id = p_company;
  if po.id is null then raise exception 'اختر اللائحة من «السياسات واللوائح»'; end if;
  if nullif(p->>'approved_on', '')::date > public.riyadh_today() then raise exception 'تاريخ الاعتماد في المستقبل'; end if;
  update public.companies set work_reg = jsonb_strip_nulls(jsonb_build_object('policy_id', po.id, 'ref_no', public.hr4_txt(p->>'ref_no', 60), 'approved_on', public.hr4_txt(p->>'approved_on', 10), 'effective_on', public.hr4_txt(p->>'effective_on', 10),
     'announced_on', public.hr4_txt(p->>'announced_on', 10), 'announced_how', public.hr4_txt(p->>'announced_how', 200), 'by', public.signer_name(p_company), 'at', now())) where id = p_company;
end $$;
create or replace function public.work_reg_status(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare w jsonb; po public.policies; n int; a int;
begin
  if not coalesce(public.hr4_can(p_company, 'hr_disc'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select work_reg into w from public.companies where id = p_company;
  if w is null then return null; end if;
  select * into po from public.policies where id = (w->>'policy_id')::uuid;
  select count(*), count(*) filter (where exists(select 1 from public.policy_acks k where k.employee_id = e.id and k.policy_id = po.id and coalesce(k.version, 1) >= coalesce(po.version, 1))) into n, a
    from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= public.riyadh_today()) and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id));
  return w || jsonb_build_object('title', po.title, 'version', po.version, 'active', po.active, 'staff', n, 'acked', a);
end $$;
create or replace function public.penalty_reg() returns trigger language plpgsql security definer set search_path = public as $$
declare w jsonb; po public.policies;
begin
  if tg_op = 'INSERT' then
    select work_reg into w from public.companies where id = new.company_id;
    if w is not null then
      select * into po from public.policies where id = (w->>'policy_id')::uuid;
      new.reg_ref := left(coalesce(po.title, '') || ' v' || coalesce(po.version, 1) || coalesce(' — ' || (w->>'ref_no'), ''), 300);
    end if;
  end if;
  return new;
end $$;
drop trigger if exists penalty_reg on public.penalties;
create trigger penalty_reg before insert on public.penalties for each row execute function public.penalty_reg();
create or replace function public.penalty_clause_set(p_id uuid, p_clause text) returns void language plpgsql security definer set search_path = public as $$
declare c uuid; e uuid;
begin
  select company_id, employee_id into c, e from public.penalties where id = p_id;
  if c is null or not coalesce(public.hr4_can(c, 'hr_disc'), false) or not coalesce(public.hr4_emp_ok(c, e), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.penalties set reg_clause = public.hr4_txt(p_clause, 200) where id = p_id;
end $$;
-- Art. 72: the grievance is answered in writing within 15 days, then the worker has 30 days (official holidays not counted) for the labour courts
create or replace function public.pen_grievance_dates(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare p public.penalties; ans date; rej date;
begin
  select * into p from public.penalties where id = p_id;
  if p.id is null or not (coalesce(public.hr4_can(p.company_id, 'hr_disc'), false) or coalesce(p.employee_id = public.my_employee(p.company_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  ans := case when p.griev_on is not null then p.griev_on + 15 end;
  rej := case when p.griev_on is null then null when p.griev_on_decided is not null then least(p.griev_on_decided, ans) else ans end;
  return jsonb_build_object('grieve_by', case when p.notified_on is not null then public.pen_grievance_deadline(p.company_id, p.notified_on) end, 'answer_by', ans, 'late', p.griev_on is not null and p.griev_on_decided is null and ans < public.riyadh_today(),
    'court_by', case when rej is not null then public.pen_grievance_deadline(p.company_id, rej) end);
end $$;

-- ================= 12. safety =================
alter table public.safety_incidents add column if not exists treat_from date, add column if not exists treat_to date, add column if not exists treat_place text, add column if not exists treat_cost numeric(12,2),
  add column if not exists outcome text, add column if not exists disability_pct numeric(5,2), add column if not exists comp_paid_on date, add column if not exists comp_paid numeric(12,2), add column if not exists comp_by text;
do $$ begin if not exists(select 1 from pg_constraint where conname = 'safety_incidents_care_chk') then
  alter table public.safety_incidents add constraint safety_incidents_care_chk check ((outcome is null or outcome in ('treating','recovered','partial','total','death')) and (disability_pct is null or disability_pct between 0 and 100)
    and (treat_to is null or treat_from is null or treat_to >= treat_from) and (comp_by is null or comp_by in ('gosi','employer')) and coalesce(treat_cost, 0) >= 0 and coalesce(comp_paid, 0) >= 0); end if; end $$;
-- pure (tested). Art. 137: the full wage for 60 days, then 75% while treated, up to one year. Art. 138: three years' wages, 54,000 at
-- least, for death or permanent total disability; the disability's share of that for a partial one.
create or replace function public.injury_comp(p_wage numeric, p_days int, p_outcome text, p_pct numeric) returns jsonb language sql immutable set search_path = public as $$
  select jsonb_build_object('allowance', round(p_wage / 30 * (least(d, 60) + greatest(least(d, 365) - 60, 0) * 0.75), 2), 'days_full', least(d, 60), 'days_75', greatest(least(d, 365) - 60, 0),
    'compensation', case when p_outcome in ('total','death') then t when p_outcome = 'partial' then round(t * coalesce(p_pct, 0) / 100, 2) else 0 end, 'over_year', d >= 365)
    from (select greatest(coalesce(p_days, 0), 0) d, round(greatest(p_wage * 36, 54000), 2) t) x $$;
create or replace function public.injury_calc(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare i public.safety_incidents; e public.employees; w numeric;
begin
  select * into i from public.safety_incidents where id = p_id;
  if i.id is null or not coalesce(public.hr4_can(i.company_id, 'hr_emp'), false) or i.employee_id is null or not coalesce(public.hr4_emp_ok(i.company_id, i.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into e from public.employees where id = i.employee_id; w := public.gross_wage(e);
  return public.injury_comp(w, case when i.treat_from is not null then coalesce(i.treat_to, public.riyadh_today()) - i.treat_from + 1 else i.days_lost end, i.outcome, i.disability_pct) || jsonb_build_object('wage', w);
end $$;
create table if not exists public.safety_hours (company_id uuid not null references public.companies(id) on delete cascade, month date not null check (extract(day from month) = 1), hours numeric(12,1) not null check (hours >= 0), by_user uuid default auth.uid(), at timestamptz not null default now(), primary key (company_id, month));
alter table public.safety_hours enable row level security;
drop policy if exists shr_read on public.safety_hours;
create policy shr_read on public.safety_hours for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp')));
revoke all on public.safety_hours from public, anon, authenticated; grant select on public.safety_hours to authenticated;
drop trigger if exists a0_ro_guard on public.safety_hours;
create trigger a0_ro_guard before insert or update or delete on public.safety_hours for each row execute function public.ro_guard();
create or replace function public.safety_hours_set(p_company uuid, p_month date, p_hours numeric) returns void language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.hr4_can(p_company, 'hr_emp'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(p_hours, -1) < 0 then raise exception 'أدخل ساعات العمل'; end if;
  insert into public.safety_hours(company_id, month, hours) values (p_company, date_trunc('month', p_month)::date, p_hours) on conflict (company_id, month) do update set hours = excluded.hours, by_user = auth.uid(), at = now();
end $$;
-- pure (tested): cases × base ÷ hours; null without hours
create or replace function public.safety_rate(p_n numeric, p_hours numeric, p_base numeric) returns numeric language sql immutable set search_path = public as $$ select case when coalesce(p_hours, 0) > 0 then round(p_n * p_base / p_hours, 2) end $$;
-- lost-time injury frequency and severity per 1,000,000 hours (ILO), recordable cases per 200,000 hours (OSHA)
create or replace function public.safety_kpis(p_company uuid, p_year int) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare rows jsonb; sc uuid[] := public.branch_scope(p_company);
begin
  if not coalesce(public.hr4_can(p_company, 'hr_emp'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select jsonb_agg(z order by z->>'m') into rows from (
    select jsonb_build_object('m', to_char(m.d, 'YYYY-MM'), 'hours', coalesce(h.hours, a.w, 0), 'manual', h.hours is not null, 'lti', i.lti, 'rec', i.rec, 'near', i.near, 'days', i.days,
             'talks', (select count(*) from public.safety_talks t where t.company_id = p_company and t.held_on >= m.d and t.held_on < m.d + interval '1 month')) z
      from (select generate_series(make_date(p_year, 1, 1), make_date(p_year, 12, 1), interval '1 month')::date d) m
      left join public.safety_hours h on h.company_id = p_company and h.month = m.d and sc is null
      left join lateral (select round(sum(x.worked_min) / 60.0, 1) w from public.attendance x where x.company_id = p_company and x.day >= m.d and x.day < m.d + interval '1 month' and (sc is null or exists(select 1 from public.employees e where e.id = x.employee_id and e.branch_id = any(sc)))) a on true
      left join lateral (select count(*) filter (where s.kind in ('injury','illness') and s.severity in ('lost_time','serious')) lti, count(*) filter (where s.kind in ('injury','illness') and s.severity <> 'first_aid') rec,
                                count(*) filter (where s.kind = 'near_miss') near, coalesce(sum(s.days_lost), 0) days
                           from public.safety_incidents s where s.company_id = p_company and s.occurred_on >= m.d and s.occurred_on < m.d + interval '1 month'
                            and (sc is null or s.employee_id is null or exists(select 1 from public.employees e where e.id = s.employee_id and e.branch_id = any(sc)))) i on true) q;
  return (select jsonb_build_object('rows', rows, 'hours', t.h, 'lti', t.l, 'rec', t.r, 'near', t.n, 'days', t.d, 'ltifr', public.safety_rate(t.l, t.h, 1000000), 'trir', public.safety_rate(t.r, t.h, 200000), 'sev', public.safety_rate(t.d, t.h, 1000000))
            from (select sum((x->>'hours')::numeric) h, sum((x->>'lti')::int) l, sum((x->>'rec')::int) r, sum((x->>'near')::int) n, sum((x->>'days')::numeric) d from jsonb_array_elements(rows) x) t);
end $$;
create table if not exists public.safety_talks (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade,
  held_on date not null, topic text not null, kind text not null default 'talk' check (kind in ('talk','induction','drill','ppe')), points text, place text, presenter text, minutes int check (minutes between 1 and 600),
  branch_id uuid references public.branches(id) on delete set null, risk_id uuid references public.risks(id) on delete set null, incident_id uuid references public.safety_incidents(id) on delete set null,
  created_by uuid default auth.uid(), created_at timestamptz not null default now());
create table if not exists public.safety_talk_att (talk_id uuid not null references public.safety_talks(id) on delete cascade, company_id uuid not null, employee_id uuid not null references public.employees(id) on delete cascade, ack_at timestamptz, primary key (talk_id, employee_id));
create index if not exists safety_talks_co on public.safety_talks(company_id, held_on desc);
create index if not exists safety_talk_att_emp on public.safety_talk_att(employee_id);
alter table public.safety_talks enable row level security; alter table public.safety_talk_att enable row level security;
drop policy if exists stk_read on public.safety_talks; drop policy if exists sta_read on public.safety_talk_att;
create policy sta_read on public.safety_talk_att for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp')) or employee_id in (select public.my_emp_ids()));
create policy stk_read on public.safety_talks for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp')) or id in (select a.talk_id from public.safety_talk_att a where a.employee_id in (select public.my_emp_ids())));
revoke all on public.safety_talks, public.safety_talk_att from public, anon, authenticated; grant select on public.safety_talks, public.safety_talk_att to authenticated;
do $$ declare t text; begin foreach t in array array['safety_talks','safety_talk_att'] loop execute format('drop trigger if exists a0_ro_guard on public.%I', t);
  execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t); end loop; end $$;
create or replace function public.safety_talk_save(p_company uuid, p jsonb, p_emps uuid[]) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  if not coalesce(public.hr4_can(p_company, 'hr_emp'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if public.hr4_txt(p->>'topic', 200) is null or nullif(p->>'held_on', '') is null then raise exception 'اكتب موضوع التوعية وتاريخها'; end if;
  if coalesce(cardinality(p_emps), 0) = 0 then raise exception 'اختر الحاضرين'; end if;
  if nullif(p->>'risk_id', '') is not null and not exists(select 1 from public.risks where id = (p->>'risk_id')::uuid and company_id = p_company) then raise exception 'الخطر غير موجود'; end if;
  if nullif(p->>'incident_id', '') is not null and not exists(select 1 from public.safety_incidents where id = (p->>'incident_id')::uuid and company_id = p_company) then raise exception 'الحادث غير موجود'; end if;
  if nullif(p->>'branch_id', '') is not null and not exists(select 1 from public.branches where id = (p->>'branch_id')::uuid and company_id = p_company) then raise exception 'الفرع لا يخص هذه المنشأة'; end if;
  insert into public.safety_talks(company_id, held_on, topic, kind, points, place, presenter, minutes, branch_id, risk_id, incident_id)
  values (p_company, (p->>'held_on')::date, btrim(p->>'topic'), coalesce(nullif(p->>'kind', ''), 'talk'), public.hr4_txt(p->>'points', 3000), public.hr4_txt(p->>'place', 200), public.hr4_txt(p->>'presenter', 120), nullif(p->>'minutes', '')::int,
    nullif(p->>'branch_id', '')::uuid, nullif(p->>'risk_id', '')::uuid, nullif(p->>'incident_id', '')::uuid) returning id into v;
  insert into public.safety_talk_att(talk_id, company_id, employee_id) select v, p_company, e.id from public.employees e where e.company_id = p_company and e.id = any(p_emps) and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id));
  return v;
end $$;
create or replace function public.safety_talk_ack(p_talk uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  update public.safety_talk_att set ack_at = now() where talk_id = p_talk and ack_at is null and employee_id in (select public.my_emp_ids());
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
end $$;

-- ================= 13. government fees, insurance class, Qiwa, visas =================
create table if not exists public.gov_fees (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade, employee_id uuid references public.employees(id) on delete set null,
  kind text not null check (kind in ('iqama','work_permit','exit_reentry','transfer','visa','fine','other')), amount numeric(12,2) not null check (amount > 0), paid_on date not null, ref_no text, period_from date, period_to date, note text,
  status text not null default 'recorded' check (status in ('recorded','posted','void')), account text, entry_id uuid, created_by uuid default auth.uid(), created_name text, created_at timestamptz not null default now(), posted_by_name text, check (period_to is null or period_from is null or period_to >= period_from));
create index if not exists gov_fees_co on public.gov_fees(company_id, paid_on desc);
create index if not exists gov_fees_emp on public.gov_fees(employee_id);
alter table public.gov_fees enable row level security;
drop policy if exists gvf_read on public.gov_fees;
create policy gvf_read on public.gov_fees for select using ((company_id in (select public.role_cos(array['owner','admin','hr','finance'])) or company_id in (select public.perm_cos('hr_emp'))) and (company_id in (select public.unscoped_cos()) or employee_id is null or public.emp_branch_ok(company_id, employee_id)));
revoke all on public.gov_fees from public, anon, authenticated; grant select on public.gov_fees to authenticated;
drop trigger if exists a0_ro_guard on public.gov_fees;
create trigger a0_ro_guard before insert or update or delete on public.gov_fees for each row execute function public.ro_guard();
do $$ declare d text; begin      -- the journal's sources plus «gov_fee», whatever the list already holds
  select pg_get_constraintdef(oid) into d from pg_constraint where conrelid = 'public.journal_entries'::regclass and conname = 'journal_entries_source_check';
  if position('gov_fee' in d) = 0 then
    alter table public.journal_entries drop constraint journal_entries_source_check;
    execute 'alter table public.journal_entries add constraint journal_entries_source_check ' || replace(d, '''{', '''{gov_fee,'); end if; end $$;
select public.b2_patch('public.je_module(text)', array['''leave_prov'',''eos_prov'')', '''leave_prov'',''eos_prov'',''gov_fee'')']);   -- closed with the payroll's lock
create or replace function public.gov_fee_add(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid; em uuid := nullif(p->>'employee_id', '')::uuid;
begin
  if not (coalesce(public.hr4_can(p_company, 'hr_emp'), false) or coalesce(public.has_role(p_company, array['finance']), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if em is not null and not coalesce(public.hr4_emp_ok(p_company, em), false) then raise exception 'الموظف غير موجود في المنشأة'; end if;
  if (p->>'paid_on')::date > public.riyadh_today() then raise exception 'تاريخ السداد في المستقبل'; end if;
  if public.hr4_txt(p->>'ref_no', 60) is not null and exists(select 1 from public.gov_fees where company_id = p_company and status <> 'void' and kind = p->>'kind' and ref_no = btrim(p->>'ref_no')) then raise exception 'رقم السداد مسجّل من قبل'; end if;
  insert into public.gov_fees(company_id, employee_id, kind, amount, paid_on, ref_no, period_from, period_to, note, created_name)
  values (p_company, em, p->>'kind', (p->>'amount')::numeric, (p->>'paid_on')::date, public.hr4_txt(p->>'ref_no', 60), nullif(p->>'period_from', '')::date, nullif(p->>'period_to', '')::date, public.hr4_txt(p->>'note', 300), public.signer_name(p_company)) returning id into v;
  return v;
end $$;
-- finance posts it: Dr government fees (the employee's cost centre and branch) / Cr bank or safe; voiding a posted fee reverses the entry
create or replace function public.gov_fee_post(p_ids uuid[], p_account text) returns int language plpgsql security definer set search_path = public as $$
declare f public.gov_fees; e public.employees; n int := 0; je uuid;
begin
  if p_account not in ('1110','1120') then raise exception 'اختر الصندوق أو البنك'; end if;
  for f in select * from public.gov_fees where id = any(p_ids) order by paid_on, id for update loop
    perform public.require_role(f.company_id, array['owner','admin','finance']);
    if f.employee_id is not null and not coalesce(public.hr4_emp_ok(f.company_id, f.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
    if f.status <> 'recorded' then continue; end if;
    select * into e from public.employees where id = f.employee_id;
    insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header) values (f.company_id, '5260', 'رسوم حكومية للموظفين', 'Government fees for staff', 'exp', '5000', false) on conflict do nothing;
    je := public.post_journal(f.company_id, f.paid_on, 'رسوم حكومية' || coalesce(' — ' || e.full_name, '') || coalesce(' — ' || f.ref_no, ''), 'gov_fee', f.id,
      jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('a', '5260', 'd', f.amount, 'cc', e.cost_center_id, 'br', e.branch_id)), jsonb_strip_nulls(jsonb_build_object('a', p_account, 'c', f.amount, 'br', e.branch_id))));
    update public.gov_fees set status = 'posted', account = p_account, entry_id = je, posted_by_name = public.signer_name(f.company_id) where id = f.id; n := n + 1;
  end loop;
  return n;
end $$;
create or replace function public.gov_fee_void(p_id uuid, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare f public.gov_fees; e public.employees;
begin
  select * into f from public.gov_fees where id = p_id for update;
  if not found or not (coalesce(public.has_role(f.company_id, array['owner','admin','finance']), false) or (f.status = 'recorded' and coalesce(public.hr4_can(f.company_id, 'hr_emp'), false)))
     or (f.employee_id is not null and not coalesce(public.hr4_emp_ok(f.company_id, f.employee_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if f.status = 'void' then raise exception 'الرسم ملغى'; end if;
  if public.hr4_txt(p_note, 200) is null then raise exception 'اكتب سبب الإلغاء'; end if;
  if f.status = 'posted' then
    select * into e from public.employees where id = f.employee_id;
    perform public.post_journal(f.company_id, public.riyadh_today(), 'عكس رسوم حكومية — ' || btrim(p_note), 'gov_fee', f.id,
      jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('a', f.account, 'd', f.amount, 'br', e.branch_id)), jsonb_strip_nulls(jsonb_build_object('a', '5260', 'c', f.amount, 'cc', e.cost_center_id, 'br', e.branch_id))), f.entry_id); end if;
  update public.gov_fees set status = 'void', note = left(coalesce(note || ' · ', '') || btrim(p_note), 500) where id = p_id;
end $$;

alter table public.job_grades add column if not exists ins_class text;
create or replace function public.ins_class_auto() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if nullif(btrim(coalesce(new.class, '')), '') is null then
    new.class := coalesce((select g.ins_class from public.employees e join public.job_grades g on g.id = e.grade_id where e.id = new.employee_id), 'B'); end if;
  return new;
end $$;
drop trigger if exists ins_class_auto on public.insurance_members;
create trigger ins_class_auto before insert on public.insurance_members for each row execute function public.ins_class_auto();
create or replace function public.grade_ins_class_set(p_company uuid, p_map jsonb) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  update public.job_grades g set ins_class = public.hr4_txt(p_map->>(g.id::text), 40) where g.company_id = p_company and p_map ? g.id::text;
end $$;
create or replace function public.ins_class_gaps(p_company uuid) returns table(member uuid, emp uuid, name text, class text, should text) language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  return query select m.id, e.id, coalesce(m.name, e.full_name), m.class, g.ins_class from public.insurance_members m join public.insurance_policies p on p.id = m.policy_id join public.employees e on e.id = m.employee_id join public.job_grades g on g.id = e.grade_id
   where m.company_id = p_company and m.status = 'active' and p.end_date >= public.riyadh_today() and g.ins_class is not null and g.ins_class is distinct from m.class and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id));
end $$;
create or replace function public.ins_class_apply(p_company uuid) returns int language plpgsql security definer set search_path = public as $$
declare n int;
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  update public.insurance_members m set class = x.should from public.ins_class_gaps(p_company) x where x.member = m.id; get diagnostics n = row_count; return n;
end $$;

alter table public.contracts add column if not exists qiwa_no text, add column if not exists qiwa_on date;
create or replace function public.contract_qiwa_set(p_contract uuid, p_no text, p_on date) returns void language plpgsql security definer set search_path = public as $$
declare c public.contracts;
begin
  select * into c from public.contracts where id = p_contract;
  if c.id is null or not coalesce(public.hr4_can(c.company_id, 'hr_emp'), false) or not coalesce(public.hr4_emp_ok(c.company_id, c.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_on > public.riyadh_today() then raise exception 'تاريخ التوثيق في المستقبل'; end if;
  update public.contracts set qiwa_no = public.hr4_txt(p_no, 60), qiwa_on = p_on where id = p_contract;
end $$;

-- ================= 14. compliance figures, group report, history, team =================
create or replace function public.compliance_more(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today(); un boolean;
begin
  if not coalesce(public.hr4_can(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  un := p_company in (select public.unscoped_cos());
  return (with act as (select e.* from public.employees e where e.company_id = p_company and e.hire_date <= td and (e.end_date is null or e.end_date >= td) and (un or public.emp_branch_ok(p_company, e.id)))
  select jsonb_build_object(
    'qiwa', (select count(*) from act where not exists(select 1 from public.contracts c where c.employee_id = act.id and c.status = 'active' and c.qiwa_on is not null) and not exists(select 1 from public.onboarding_marks m where m.employee_id = act.id and m.item = 'qiwa')),
    'visa_late', (select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'emp', act.id, 'name', act.full_name, 'emp_no', act.emp_no, 'return_on', v.return_on, 'expires_on', v.expires_on, 'days', td - least(v.return_on, v.expires_on)) order by least(v.return_on, v.expires_on)), '[]'::jsonb)
                    from public.exit_visas v join act on act.id = v.employee_id where v.status in ('issued','not_returned') and v.returned_on is null and least(v.return_on, v.expires_on) < td),
    'license', (select count(distinct act.id) from act join public.employee_documents d on d.employee_id = act.id where d.doc_type = 'professional' and d.expiry_date < td + 30
                 and not exists(select 1 from public.employee_documents y where y.employee_id = act.id and y.doc_type = 'professional' and y.expiry_date >= td + 30)),
    'license_missing', (select count(*) from act where act.license_req is not null and not exists(select 1 from public.employee_documents d where d.employee_id = act.id and d.doc_type = 'professional')),
    'probation_open', (select count(*) from act where act.probation_end < td and act.probation_end > td - 120 and not exists(select 1 from public.probation_reviews p where p.employee_id = act.id and p.decision is not null)),
    'gosi_unknown', (select count(*) from act where act.is_saudi and act.gosi_new is null and act.hire_date >= date '2024-07-03'),
    'injury_gosi', (select count(*) from public.safety_incidents s where s.company_id = p_company and s.kind in ('injury','illness') and s.severity <> 'first_aid' and s.gosi_reported_on is null and s.occurred_on > td - 365),
    'safety_open', (select count(*) from public.safety_incidents s where s.company_id = p_company and s.status = 'open' and s.action_due < td),
    'dues_late', (select count(*) from public.dues_rows(p_company) d where d.status <> 'paid' and d.due_on < td and (un or public.emp_branch_ok(p_company, d.emp))),
    'dues_soon', (select count(*) from public.dues_rows(p_company) d where d.status <> 'paid' and d.due_on between td and td + 7 and (un or public.emp_branch_ok(p_company, d.emp))),
    'wages_late', (select count(*) from public.wages_late(p_company)),
    'work_reg', (select c.work_reg is not null from public.companies c where c.id = p_company),
    'griev_late', (select count(*) from public.penalties p join act on act.id = p.employee_id where p.griev_on is not null and p.griev_on_decided is null and p.griev_on + 15 < td),
    'defer_consent', (select count(*) from public.leave_deferrals f join act on act.id = f.employee_id where f.kind = 'employer' and f.consent_at is null and f.until >= td and f.until > (f.year_from + interval '1 year')::date + 89)));
end $$;

-- the companies of one group where the caller is management or HR: headcount, Saudization, movement, wage cost
create or replace function public.group_hr_report(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare g uuid; td date := public.riyadh_today();
begin
  if not coalesce(public.hr4_can(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select group_id into g from public.companies where id = p_company;
  return coalesce((select jsonb_agg(x order by x->>'name') from (
    select jsonb_build_object('id', c.id, 'name', c.name, 'name_en', c.name_en, 'head', n.head, 'saudi', n.saudi, 'women', n.women, 'hired', n.hired, 'left', n.lft,
       'turnover', case when n.head + n.head0 > 0 then round(n.lft * 200.0 / (n.head + n.head0), 1) end, 'wages', n.wages, 'nit', (public.nit_now(c.id)->>'pct')::numeric,
       'last_cost', (select jsonb_build_object('year', r.year, 'month', r.month, 'amount', (select coalesce(sum(l.gross + l.overtime + l.bonus + l.arrears + l.employer_gosi), 0) from public.payroll_lines l join public.employees e on e.id = l.employee_id
                        where l.run_id = r.id and (sc.s is null or e.branch_id = any(sc.s)))) from public.payroll_runs r where r.company_id = c.id and r.status <> 'draft' order by r.year desc, r.month desc limit 1)) x
      from public.companies c cross join lateral (select public.branch_scope(c.id) s offset 0) sc      -- offset 0: worked out once, not for every employee
      cross join lateral (select count(*) filter (where a) head, count(*) filter (where a and e.is_saudi) saudi, count(*) filter (where a and e.gender = 'f') women, count(*) filter (where e.hire_date > td - 365 and e.hire_date <= td) hired,
          count(*) filter (where e.end_date > td - 365 and e.end_date < td) lft, count(*) filter (where e.hire_date <= td - 365 and (e.end_date is null or e.end_date >= td - 365)) head0, coalesce(sum(public.gross_wage(e)) filter (where a), 0) wages
        from (select e as e, (e.hire_date <= td and (e.end_date is null or e.end_date >= td)) a from public.employees e where e.company_id = c.id and (sc.s is null or e.branch_id = any(sc.s))) q cross join lateral (select (q.e).*) e) n
     where (c.id = p_company or (g is not null and c.group_id = g)) and coalesce(public.has_role(c.id, array['owner','admin','hr']), false)) y), '[]'::jsonb);
end $$;

-- who changed what in one employee's file: the file itself, contracts, documents, allowances, insurance (HR reads it; the log is append-only)
create index if not exists audit_log_entity_idx on public.audit_log(entity_id, entity, at desc);
create or replace function public.employee_changes(p_emp uuid, p_before bigint default null, p_limit int default 200) returns table(id bigint, at timestamptz, actor text, action text, entity text, field text, old_value text, new_value text, via text)
language plpgsql stable security definer set search_path = public as $$
declare c uuid;
begin
  select e.company_id into c from public.employees e where e.id = p_emp;
  if c is null or not coalesce(public.hr4_can(c), false) or not coalesce(public.hr4_emp_ok(c, p_emp), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  with ids as (select 'employees'::text t, p_emp::text i union all select 'contracts', x.id::text from public.contracts x where x.employee_id = p_emp union all select 'employee_documents', x.id::text from public.employee_documents x where x.employee_id = p_emp
               union all select 'employee_allowances', x.id::text from public.employee_allowances x where x.employee_id = p_emp union all select 'insurance_members', x.id::text from public.insurance_members x where x.employee_id = p_emp),
  a as (select l.* from public.audit_log l join ids on ids.t = l.entity and ids.i = l.entity_id where l.company_id = c and (p_before is null or l.id < p_before) order by l.id desc limit least(greatest(coalesce(p_limit, 200), 1), 1000))
  select a.id, a.at, coalesce((select coalesce(e.full_name, u.email) from auth.users u left join public.members m on m.user_id = u.id and m.company_id = c left join public.employees e on e.id = m.employee_id where u.id = a.actor limit 1), case when a.via = 'server' then 'خادم وعد / قاعدة البيانات' else '—' end),
         a.action, a.entity, k.key, left(k.ov, 300), left(k.nv, 300), a.via
    from a left join lateral (select n.key, o.value #>> '{}' ov, n.value #>> '{}' nv from jsonb_each(coalesce(a.data->'new', '{}'::jsonb)) n left join jsonb_each(coalesce(a.data->'old', '{}'::jsonb)) o on o.key = n.key
       where a.action = 'update' and o.value is distinct from n.value and n.key not in ('updated_at','created_at','id','company_id') and n.key !~ '(token|hash|secret|password|photo|^data$|signature)') k on true
   where a.action <> 'update' or k.key is not null order by a.id desc, k.key;
end $$;

-- everyone below me, at any level
create or replace function public.my_tree(p_company uuid) returns table(emp uuid, lvl int) language sql stable security definer set search_path = public as $$
  with recursive t as (select e.id, 1 l from public.employees e where e.company_id = p_company and e.manager_id = public.my_employee(p_company)
    union all select e.id, t.l + 1 from public.employees e join t on e.manager_id = t.id where e.company_id = p_company and t.l < 12)
  select id, min(l) from t where public.is_member(p_company) group by id $$;
-- the leave of the whole tree for the manager's calendar; the type is shown for direct reports only
create or replace function public.team_leave(p_company uuid, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_member(p_company) or p_from is null or p_to is null or p_to - p_from > 370 then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'emp_no', e.emp_no, 'full_name', e.full_name, 'full_name_en', e.full_name_en, 'manager_id', e.manager_id, 'department_id', e.department_id, 'hire_date', e.hire_date, 'end_date', e.end_date, 'lvl', t.lvl,
       'leaves', coalesce((select jsonb_agg(jsonb_build_object('employee_id', e.id, 'from_date', r.from_date, 'to_date', r.to_date, 'status', r.status, 'sub', case when t.lvl = 1 then r.sub else 'leave' end)) from public.requests r
          where r.employee_id = e.id and r.kind = 'leave' and r.status in ('approved','pending') and r.from_date <= p_to and r.to_date >= p_from), '[]'::jsonb)) order by t.lvl, e.emp_no)
    from public.my_tree(p_company) t join public.employees e on e.id = t.emp where e.hire_date <= p_to and (e.end_date is null or e.end_date >= p_from)), '[]'::jsonb);
end $$;

-- ================= 15. chat groups =================
alter table public.chat_channels add column if not exists dept_id uuid references public.departments(id) on delete cascade;
alter table public.chat_channels add column if not exists lead_emp uuid references public.employees(id) on delete cascade;
alter table public.companies add column if not exists exec_members uuid[] not null default '{}';      -- employees the owner adds to top management
do $$ declare r record; begin
  for r in select conname from pg_constraint where conrelid = 'public.chat_channels'::regclass and contype = 'c' and pg_get_constraintdef(oid) ~ 'kind' loop execute format('alter table public.chat_channels drop constraint %I', r.conname); end loop; end $$;
alter table public.chat_channels add constraint chat_channels_kind_check check (
  (kind = 'dm' and members is not null and array_length(members, 1) = 2) or (kind = 'channel' and name is not null) or (kind = 'group' and name is not null and members is not null and cardinality(members) between 2 and 500)
  or (kind = 'dept' and dept_id is not null) or (kind = 'team' and lead_emp is not null) or kind in ('exec','managers'));
create unique index if not exists chat_one_dept on public.chat_channels(dept_id) where kind = 'dept';
create unique index if not exists chat_one_team on public.chat_channels(lead_emp) where kind = 'team';
create unique index if not exists chat_one_top on public.chat_channels(company_id, kind) where kind in ('exec','managers');
-- who belongs is worked out from the org chart each time, so a transfer or a leaving moves the person by itself
create or replace function public.chat_is_exec(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select public.is_member(p_company) and coalesce(public.has_role(p_company, array['owner','admin']) or public.my_employee(p_company) = any(c.exec_members), false) from public.companies c where c.id = p_company $$;
create or replace function public.chat_is_manager(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select public.is_member(p_company) and coalesce(public.chat_is_exec(p_company) or exists(select 1 from public.departments d where d.company_id = p_company and d.head_id = public.my_employee(p_company)), false) $$;
create or replace function public.my_chat_ids() returns setof uuid language sql stable security definer set search_path = public as $$
  select c.id from public.my_cos() mc(company) join public.chat_channels c on c.company_id = mc.company
   where case c.kind when 'channel' then true when 'dm' then (select auth.uid()) = any(c.members) when 'group' then (select auth.uid()) = any(c.members)
     when 'dept' then exists(select 1 from public.employees e left join public.departments d on d.id = c.dept_id where e.id = public.my_employee(c.company_id) and (e.department_id = c.dept_id or d.head_id = e.id))
     when 'team' then exists(select 1 from public.employees e where e.id = public.my_employee(c.company_id) and (e.manager_id = c.lead_emp or e.id = c.lead_emp))
     when 'exec' then public.chat_is_exec(c.company_id) when 'managers' then public.chat_is_manager(c.company_id) else false end $$;
create or replace function public.chat_can_see(p_channel uuid) returns boolean language sql stable security definer set search_path = public as $$ select coalesce(p_channel in (select public.my_chat_ids()), false) $$;
drop policy if exists cc_read on public.chat_channels;
create policy cc_read on public.chat_channels for select using (company_id in (select public.my_cos()) and (kind = 'channel' or (select auth.uid()) = any(members) or id in (select public.my_chat_ids())));
drop policy if exists cp_read on public.chat_posts;
create policy cp_read on public.chat_posts for select using (channel_id in (select public.my_chat_ids()));
create or replace function public.chat_unread(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_object_agg(c.id, n), '{}') from public.chat_channels c
  cross join lateral (select count(*) n from public.chat_posts p where p.channel_id = c.id and p.user_id <> (select auth.uid())
                       and p.id > coalesce((select r.last_id from public.chat_reads r where r.channel_id = c.id and r.user_id = (select auth.uid())), 0)) x
  where c.company_id = p_company and c.id in (select public.my_chat_ids()) and x.n > 0 $$;
-- opening the chat creates the groups I belong to that do not exist yet
create or replace function public.chat_ensure(p_company uuid) returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company);
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(public.co_readonly(p_company), false) then return; end if;
  if public.chat_is_exec(p_company) then insert into public.chat_channels(company_id, kind, created_by) values (p_company, 'exec', null) on conflict do nothing; end if;
  if public.chat_is_manager(p_company) then insert into public.chat_channels(company_id, kind, created_by) values (p_company, 'managers', null) on conflict do nothing; end if;
  if me is null then return; end if;
  insert into public.chat_channels(company_id, kind, dept_id, created_by) select p_company, 'dept', d.id, null from public.departments d where d.company_id = p_company and (d.head_id = me or d.id = (select department_id from public.employees where id = me)) on conflict do nothing;
  insert into public.chat_channels(company_id, kind, lead_emp, created_by)
    select p_company, 'team', l.i, null from (select me i where exists(select 1 from public.employees where manager_id = me and end_date is null) union select e.manager_id from public.employees e where e.id = me and e.manager_id is not null) l on conflict do nothing;
end $$;
create or replace function public.chat_group_new(p_company uuid, p_name text, p_users uuid[]) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid; ms uuid[];
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(btrim(coalesce(p_name, ''))) < 2 then raise exception 'اكتب اسم المجموعة'; end if;
  select array_agg(distinct m.user_id) into ms from public.members m where m.company_id = p_company and (m.user_id = any(p_users) or m.user_id = (select auth.uid()));
  if coalesce(cardinality(ms), 0) < 2 then raise exception 'اختر زميلا واحدا على الأقل'; end if;
  insert into public.chat_channels(company_id, kind, name, members, created_by) values (p_company, 'group', left(btrim(p_name), 60), ms, (select auth.uid())) returning id into v;
  return v;
end $$;
create or replace function public.chat_group_set(p_channel uuid, p_name text, p_users uuid[]) returns void language plpgsql security definer set search_path = public as $$
declare c public.chat_channels; ms uuid[];
begin
  select * into c from public.chat_channels where id = p_channel and kind = 'group' for update;
  if not found or not public.is_member(c.company_id) or not coalesce(c.created_by = (select auth.uid()), false) then raise exception 'يعدّل المجموعة من أنشأها' using errcode = '42501'; end if;
  select array_agg(distinct m.user_id) into ms from public.members m where m.company_id = c.company_id and (m.user_id = any(p_users) or m.user_id = c.created_by);
  if coalesce(cardinality(ms), 0) < 2 then raise exception 'اختر زميلا واحدا على الأقل'; end if;
  update public.chat_channels set name = coalesce(nullif(left(btrim(p_name), 60), ''), name), members = ms where id = p_channel;
end $$;
create or replace function public.chat_leave(p_channel uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  update public.chat_channels set members = array_remove(members, (select auth.uid())) where id = p_channel and kind = 'group' and (select auth.uid()) = any(members) and cardinality(members) > 2;
  if not found then raise exception 'لا يمكن مغادرة هذه المحادثة'; end if;
end $$;
create or replace function public.exec_members_set(p_company uuid, p_emps uuid[]) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner','admin']);
  update public.companies set exec_members = coalesce((select array_agg(e.id) from public.employees e where e.company_id = p_company and e.id = any(p_emps)), '{}') where id = p_company;
end $$;

-- phone alerts of this file: dues near or past their date (Art. 88) and wages past the pay day (Art. 90) to HR, finance and the owner
create or replace function public.hr5_push_due() returns table(user_id uuid, key text, title text, body text, url text) language sql stable security definer set search_path = public as $$
  with who as (select distinct m.company_id c, m.user_id u from public.members m join public.push_subscriptions s on s.user_id = m.user_id
                where (m.role in ('owner','admin','hr','finance') or m.extra_roles && array['admin','hr','finance']) and public.member_live(m.employee_id, m.role)),
  ev as (select w.u, 'dues:' || d.emp || ':' || case when d.due_on < public.riyadh_today() then 'w' || (public.riyadh_today() - d.due_on - 1) / 7 else 'soon' end k,      -- once before the date, then once a week while late
                case when d.due_on < public.riyadh_today() then 'تأخر صرف مستحقات نهاية الخدمة' else 'مستحقات نهاية خدمة تُصرف خلال يومين' end t, d.name || ' — ' || d.due_on b, '#/dues' l
           from (select distinct c from who) co cross join lateral public.dues_rows(co.c) d join who w on w.c = co.c
          where d.status <> 'paid' and d.end_date <= public.riyadh_today() and d.due_on <= public.riyadh_today() + 2 and d.due_on > public.riyadh_today() - 30
         union all
         select w.u, 'wage:' || co.c || ':' || x.year || '-' || x.month, 'لم يُسجّل صرف رواتب الشهر', x.month || '/' || x.year || ' — ' || x.due, '#/payroll'
           from (select distinct c from who) co cross join lateral public.wages_late(co.c) x join who w on w.c = co.c)
  select ev.u, ev.k, ev.t, ev.b, ev.l from ev where not exists(select 1 from public.push_sent p where p.user_id = ev.u and p.key = ev.k) $$;

-- ================= grants =================
do $$ declare f text; begin
  -- callable by signed-in users: each one checks its caller
  foreach f in array array['my_annual_days(uuid, date, date)','annual_workdays_set(uuid, boolean)','advance_opening_add(uuid, numeric, numeric, text)','salary_update_file(uuid, jsonb, date, text, boolean)','establishment_save(uuid, uuid, jsonb)',
    'establishment_assign(uuid, uuid, uuid[])','file_tpl_set(uuid, text, jsonb)','advance_over10_set(uuid, boolean)','emp_loan_create(uuid, text, numeric, integer, date, text)','issue_letter(uuid, text, text, text, boolean, text, uuid, jsonb, jsonb)',
    'eos_commission_set(uuid, text, integer)','settlement_calc(uuid, date, text, date, date)','settlement_save(uuid, date, text, date, date)','settlement_act(uuid, text, date)','pay_oc_fill_final(uuid, uuid)','pay_day_set(uuid, integer)','dues_list(uuid)','wages_late_list(uuid)',
    'eos_assume_save(uuid, date, jsonb, text)','att_suspects(uuid, date, date)','onboard_auto_set(uuid, boolean)','onboard_start(uuid, uuid)','work_reg_set(uuid, jsonb)','work_reg_status(uuid)','penalty_clause_set(uuid, text)','pen_grievance_dates(uuid)',
    'injury_calc(uuid)','safety_hours_set(uuid, date, numeric)','safety_kpis(uuid, integer)','safety_talk_save(uuid, jsonb, uuid[])','safety_talk_ack(uuid)','gov_fee_add(uuid, jsonb)','gov_fee_post(uuid[], text)','gov_fee_void(uuid, text)',
    'grade_ins_class_set(uuid, jsonb)','ins_class_gaps(uuid)','ins_class_apply(uuid)','contract_qiwa_set(uuid, text, date)','compliance_more(uuid)','group_hr_report(uuid)','employee_changes(uuid, bigint, integer)','my_tree(uuid)','team_leave(uuid, date, date)',
    'my_chat_ids()','chat_can_see(uuid)','chat_unread(uuid)','chat_ensure(uuid)','chat_group_new(uuid, text, uuid[])','chat_group_set(uuid, text, uuid[])','chat_leave(uuid)','exec_members_set(uuid, uuid[])',
    'advance_cap_of(numeric, numeric, numeric)','notice_days(text, text, boolean)','settle_due(date, text)','injury_comp(numeric, integer, text, numeric)','safety_rate(numeric, numeric, numeric)','file_tpl_ok(jsonb)'] loop
    execute format('revoke all on function public.%s from public, anon', f); execute format('grant execute on function public.%s to authenticated', f); end loop;
  -- internal helpers and triggers
  foreach f in array array['holidays_branch_guard()','hol_emp(uuid, date)','annual_days_count(uuid, date, date)','service_from_guard()','prior_service_extra(public.employees, date)','advance_opening_put(uuid, uuid, numeric, numeric, text)','emp_apply_more(uuid, uuid, jsonb, text)',
    'employees_est_guard()','advance_cap(uuid, uuid, numeric)','letter_make(uuid, text, text, text, boolean, text, uuid, jsonb, jsonb)','cert_auto()','commission_avg(uuid, date)','fs_covers(uuid, date)','fs_paid_sync()','geo_km(numeric, numeric, numeric, numeric)',
    'onboard_run(uuid, uuid)','onboard_auto()','penalty_reg()','ins_class_auto()','chat_is_exec(uuid)','chat_is_manager(uuid)','hr5_push_due()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f); end loop;
end $$;
drop function public.b2_patch(regprocedure, text[]);
