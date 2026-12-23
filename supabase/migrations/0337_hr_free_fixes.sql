-- 0337 — HR «غير مناسبة / ناقصة» free list, chunk f1 (2026-12-23). Free, no new host in the app's CSP.
--   1. payroll groups: more than one regular payroll a month (by branch, category or pay day), each prepared and approved alone;
--      an employee is in one payroll a month at most (payroll_line_once)
--   2. payslips sent from the company's own mailbox (0332 company_mail_out) by the notify job, with the PDF; automatic on approval when chosen
--   3. housing in kind: the employee's full cost uses the same GOSI base as the payroll (emp_hour_cost)
--   4. notice pay (Art. 75/76) in the final settlement: the resignation date is taken when no date is written, and a settlement of an
--      open-ended contract is not saved or approved while the notice is unknown
--   5. punch photos against a reference photo, compared by a person (no automatic face matching: needs the owner's decision)
--   6. the public careers page: a short readable address and the company's own identity (colour, about, website, benefits)
--   7. the recruitment mailbox for Microsoft 365 / Outlook through Microsoft sign-in (OAuth), when the platform has a Microsoft app id
--   8. chat translation off by default for «مؤسسات» companies
--   9. managers see their whole tree (indirect teams) in the old screens: my_team, attendance, reviews

create or replace function public.f1_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1; n int;
begin
  while i < array_length(p_pairs, 1) loop
    n := (length(src) - length(replace(src, p_pairs[i], ''))) / greatest(length(p_pairs[i]), 1);
    if n = 0 then
      if position(p_pairs[i + 1] in src) = 0 then raise exception '0337: text not found in %: %', p_fn, left(p_pairs[i], 90); end if;
    elsif n > 1 then raise exception '0337: text found % times in %: %', n, p_fn, left(p_pairs[i], 90);
    else src := replace(src, p_pairs[i], p_pairs[i + 1]); end if;
    i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.f1_patch(regprocedure, text[]) from public, anon, authenticated;

/* ============================ 1. payroll groups ============================ */
create table if not exists public.pay_groups (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 80),
  name_en text check (name_en is null or length(name_en) <= 80),
  pay_day int check (pay_day is null or pay_day between 1 and 31),
  note text check (note is null or length(note) <= 300),
  active boolean not null default true,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, name)
);
create index if not exists pay_groups_co on public.pay_groups(company_id);
alter table public.pay_groups enable row level security;
revoke all on public.pay_groups from anon, authenticated;
grant select on public.pay_groups to authenticated;
drop policy if exists pay_groups_r on public.pay_groups;
create policy pay_groups_r on public.pay_groups for select using (company_id in (select public.role_cos(array['owner','admin','hr','finance']))
  or company_id in (select public.perm_cos('hr_pay')) or company_id in (select public.perm_cos('hr_pay_prep')));

alter table public.employees add column if not exists pay_group_id uuid references public.pay_groups(id) on delete set null;
create index if not exists employees_pay_group on public.employees(pay_group_id) where pay_group_id is not null;
alter table public.payroll_runs add column if not exists group_id uuid references public.pay_groups(id);
create index if not exists payroll_runs_group on public.payroll_runs(group_id) where group_id is not null;
-- one regular payroll a month per group (the main payroll is the one without a group)
alter table public.payroll_runs drop constraint if exists payroll_runs_company_id_year_month_key;
create unique index if not exists payroll_runs_month_group on public.payroll_runs(company_id, year, month, coalesce(group_id, '00000000-0000-0000-0000-000000000000'::uuid));
create index if not exists payroll_lines_emp on public.payroll_lines(employee_id);

-- an employee is paid by one regular payroll a month: a second line in another payroll of the same month is refused
create or replace function public.payroll_line_once() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if exists(select 1 from nl join public.payroll_runs n on n.id = nl.run_id
              join public.payroll_runs r on r.company_id = n.company_id and r.year = n.year and r.month = n.month and r.id <> n.id
              join public.payroll_lines l on l.run_id = r.id and l.employee_id = nl.employee_id) then
    raise exception 'الموظف في مسير آخر لهذا الشهر' using errcode = '23505'; end if;
  return null;
end $$;
revoke all on function public.payroll_line_once() from public, anon, authenticated;
drop trigger if exists payroll_line_once on public.payroll_lines;
create trigger payroll_line_once after insert on public.payroll_lines referencing new table as nl for each statement execute function public.payroll_line_once();

-- pure: the state of a month with several payrolls (paid when all are paid, approved when none is a draft)
create or replace function public.pay_runs_status(p text[]) returns text language sql immutable set search_path = public as $$
  select case when p is null or cardinality(p) = 0 then null when 'draft' = any(p) then 'draft' when 'approved' = any(p) then 'approved' else 'paid' end $$;

-- add, rename or switch off a group (switching off sends its employees back to the main payroll); never deleted
create or replace function public.pay_group_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; g public.pay_groups;
begin
  if not coalesce(public.pay_prep_ok(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(btrim(coalesce(p->>'name', ''))) < 2 then raise exception 'اكتب اسم المجموعة'; end if;
  if nullif(p->>'pay_day', '') is not null and (p->>'pay_day' !~ '^[0-9]{1,2}$' or (p->>'pay_day')::int not between 1 and 31) then raise exception 'يوم الصرف من 1 إلى 31'; end if;
  if v is null then
    if (select count(*) from public.pay_groups where company_id = p_company) >= 40 then raise exception 'حتى 40 مجموعة'; end if;
    insert into public.pay_groups(company_id, name, name_en, pay_day, note)
    values (p_company, btrim(p->>'name'), nullif(btrim(coalesce(p->>'name_en', '')), ''), nullif(p->>'pay_day', '')::int, nullif(btrim(coalesce(p->>'note', '')), ''))
    returning id into v;
    return v;
  end if;
  select * into g from public.pay_groups where id = v and company_id = p_company for update;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.pay_groups set name = btrim(p->>'name'), name_en = nullif(btrim(coalesce(p->>'name_en', '')), ''), pay_day = nullif(p->>'pay_day', '')::int,
         note = nullif(btrim(coalesce(p->>'note', '')), ''), active = coalesce((p->>'active')::boolean, active)
   where id = v and company_id = p_company;
  if not coalesce((p->>'active')::boolean, true) then
    update public.employees set pay_group_id = null where company_id = p_company and pay_group_id = v;
  end if;
  return v;
end $$;
-- put employees in a group (or back in the main payroll with p_group null)
create or replace function public.pay_group_assign(p_company uuid, p_group uuid, p_emps uuid[]) returns int language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not coalesce(public.pay_prep_ok(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_group is not null and not exists(select 1 from public.pay_groups where id = p_group and company_id = p_company and active) then raise exception 'المجموعة غير موجودة أو موقوفة'; end if;
  if cardinality(coalesce(p_emps, '{}')) > 20000 then raise exception 'عدد كبير'; end if;
  update public.employees e set pay_group_id = p_group
   where e.company_id = p_company and e.id = any(p_emps) and e.pay_group_id is distinct from p_group
     and (p_company in (select public.unscoped_cos()) or coalesce(public.emp_branch_ok(p_company, e.id), false));
  get diagnostics n = row_count;
  return n;
end $$;
-- the groups with their employees' count and this month's payroll of each
create or replace function public.pay_groups_list(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.pay_read_ok(p_company), false) and not coalesce(public.pay_prep_ok(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'name_en', g.name_en, 'pay_day', g.pay_day, 'note', g.note, 'active', g.active,
      'staff', (select count(*) from public.employees e where e.company_id = p_company and e.pay_group_id = g.id and (e.end_date is null or e.end_date >= public.riyadh_today()))) order by g.active desc, g.name)
    from public.pay_groups g where g.company_id = p_company), '[]'::jsonb)
    || jsonb_build_array(jsonb_build_object('id', null, 'main', true,
      'staff', (select count(*) from public.employees e where e.company_id = p_company and e.pay_group_id is null and (e.end_date is null or e.end_date >= public.riyadh_today()))));
end $$;

-- the preparation takes the group: the main payroll (no group) has everyone outside a group; a group's payroll has its own people
do $$
declare src text := pg_get_functiondef('public.payroll_prepare(uuid, integer, integer, date)'::regprocedure); n int;
begin
  n := (length(src) - length(replace(src, 'x.pay_basis = ''monthly'' and not public.fs_covers(x.id, ms)', ''))) / length('x.pay_basis = ''monthly'' and not public.fs_covers(x.id, ms)');
  if n <> 3 then raise exception '0337: payroll_prepare has % member conditions, 3 expected', n; end if;
  src := replace(src, 'payroll_prepare(p_company uuid, p_year integer, p_month integer, p_pay_date date DEFAULT NULL::date)',
                      'payroll_prepare(p_company uuid, p_year integer, p_month integer, p_pay_date date DEFAULT NULL::date, p_group uuid DEFAULT NULL::uuid)');
  src := replace(src, 'select id into rid from public.payroll_runs where company_id = p_company and year = p_year and month = p_month;',
    'if p_group is not null and not exists(select 1 from public.pay_groups g where g.id = p_group and g.company_id = p_company and g.active) then raise exception ''المجموعة غير موجودة أو موقوفة''; end if;
  select id into rid from public.payroll_runs where company_id = p_company and year = p_year and month = p_month and group_id is not distinct from p_group;');
  src := replace(src, 'insert into public.payroll_runs(company_id, year, month, pay_date) values (p_company, p_year, p_month, p_pay_date)',
                      'insert into public.payroll_runs(company_id, year, month, pay_date, group_id) values (p_company, p_year, p_month, p_pay_date, p_group)');
  -- 0337: the run's own people, and never someone already in another payroll of this month
  src := replace(src, 'x.pay_basis = ''monthly'' and not public.fs_covers(x.id, ms)',
    'x.pay_basis = ''monthly'' and not public.fs_covers(x.id, ms) and x.pay_group_id is not distinct from p_group
       and not exists(select 1 from public.payroll_lines zl join public.payroll_runs zr on zr.id = zl.run_id where zl.employee_id = x.id and zr.company_id = p_company and zr.year = p_year and zr.month = p_month and zr.id <> rid)');
  if position('p_group uuid DEFAULT' in src) = 0 or position('group_id) values' in src) = 0 or position('group_id is not distinct from p_group' in src) = 0 then
    raise exception '0337: payroll_prepare text not found'; end if;
  drop function public.payroll_prepare(uuid, integer, integer, date);
  execute src;
end $$;
revoke all on function public.payroll_prepare(uuid, integer, integer, date, uuid) from public, anon;
grant execute on function public.payroll_prepare(uuid, integer, integer, date, uuid) to authenticated;
-- the cutoff day re-prepares every draft with its own group
select public.f1_patch('public.payroll_cutoff_set(uuid, integer)', array['perform public.payroll_prepare(p_company, r.year, r.month, r.pay_date) from', 'perform public.payroll_prepare(p_company, r.year, r.month, r.pay_date, r.group_id) from']);
-- the attendance period: the month's frozen period from an approved payroll of the month, else from last month's approved ones
select public.f1_patch('public.payroll_period(uuid, integer, integer)', array[
  'select * into r from public.payroll_runs where company_id = p_company and year = p_year and month = p_month;',
  'select * into r from public.payroll_runs where company_id = p_company and year = p_year and month = p_month order by (status <> ''draft'') desc, att_to desc nulls last limit 1;',
  'select * into pr from public.payroll_runs where company_id = p_company and year = extract(year from pms)::int and month = extract(month from pms)::int;',
  'select * into pr from public.payroll_runs where company_id = p_company and year = extract(year from pms)::int and month = extract(month from pms)::int order by (status <> ''draft'') desc, att_to desc nulls last limit 1;']);
-- a joiner after the cutoff: «not in last month's closed payroll» means in none of last month's payrolls
select public.f1_patch('public.payroll_line_recalc(uuid, uuid)', array[
  'select * into pr from public.payroll_runs where company_id = r.company_id and year = extract(year from pms)::int and month = extract(month from pms)::int;',
  'select * into pr from public.payroll_runs where company_id = r.company_id and year = extract(year from pms)::int and month = extract(month from pms)::int order by (status <> ''draft'') desc limit 1;',
  'and not exists(select 1 from public.payroll_lines x where x.run_id = pr.id and x.employee_id = p_emp) then',
  'and not exists(select 1 from public.payroll_lines x join public.payroll_runs xr on xr.id = x.run_id where xr.company_id = r.company_id and xr.year = pr.year and xr.month = pr.month and x.employee_id = p_emp) then']);
-- the GOSI report compares with the employee's line in any of last month's payrolls
select public.f1_patch('public.gosi_report(uuid)', array[
  'pme date; pr uuid;', 'pme date; pr uuid; prs uuid[];',
  'select id into pr from public.payroll_runs where company_id = r.company_id and year = extract(year from pms)::int and month = extract(month from pms)::int;',
  'select array_agg(id) into prs from public.payroll_runs where company_id = r.company_id and year = extract(year from pms)::int and month = extract(month from pms)::int; pr := prs[1];',
  'case when pr is not null and exists(select 1 from public.payroll_lines x where x.run_id = pr and x.employee_id = l.employee_id)',
  'case when pr is not null and exists(select 1 from public.payroll_lines x where x.run_id = any(prs) and x.employee_id = l.employee_id)',
  '(pr is not null and not exists(select 1 from public.payroll_lines x where x.run_id = pr and x.employee_id = l.employee_id))',
  '(pr is not null and not exists(select 1 from public.payroll_lines x where x.run_id = any(prs) and x.employee_id = l.employee_id))']);
-- the month is closed when every payroll of it is approved
select public.f1_patch('public.month_close_status(uuid, date)', array[
  'and month = extract(month from ms) and status in (''approved'',''paid''));',
  'and month = extract(month from ms) and status in (''approved'',''paid''))
             and not exists(select 1 from public.payroll_runs where company_id = p_company and year = extract(year from ms) and month = extract(month from ms) and status = ''draft'');']);
-- the reports read the month's payrolls together (a single run per month was assumed: «more than one row» otherwise)
select public.f1_patch('public.monthly_report(uuid, date)', array[
  '(select jsonb_build_object(''status'', r.status, ''net'', coalesce((select sum(l.net) from public.payroll_lines l where l.run_id = r.id), 0), ''n'', (select count(*) from public.payroll_lines l where l.run_id = r.id))',
  '(select jsonb_build_object(''status'', public.pay_runs_status(array_agg(r.status)), ''net'', coalesce((select sum(l.net) from public.payroll_lines l where l.run_id = any(array_agg(r.id))), 0), ''n'', (select count(*) from public.payroll_lines l where l.run_id = any(array_agg(r.id))))',
  'r.year = extract(year from m.a) and r.month = extract(month from m.a)),', 'r.year = extract(year from m.a) and r.month = extract(month from m.a) having count(*) > 0),']);
select public.f1_patch('public.owner_report(uuid, text, date, date)', array[
  'jsonb_build_object(''status'', pr.status, ''net'', (select sum(net) from public.payroll_lines where run_id = pr.id)) from public.payroll_runs pr',
  'jsonb_build_object(''status'', public.pay_runs_status(array_agg(pr.status)), ''net'', (select sum(net) from public.payroll_lines where run_id = any(array_agg(pr.id)))) from public.payroll_runs pr',
  'pr.year = extract(year from t) and pr.month = extract(month from t)),', 'pr.year = extract(year from t) and pr.month = extract(month from t) having count(*) > 0),']);
select public.f1_patch('public.hr_dashboard(uuid)', array[
  '''status'', pr.status,', '''status'', public.pay_runs_status(array_agg(distinct pr.status)),',
  'group by pr.id order by pr.year desc, pr.month desc limit 6', 'group by pr.year, pr.month order by pr.year desc, pr.month desc limit 6']);
select public.f1_patch('public.wps_index(uuid, integer)', array['''run'', r.id,', '''run'', r.id, ''grp'', (select g.name from public.pay_groups g where g.id = r.group_id),']);

/* ============================ 2. payslips from the company's own mailbox ============================ */
alter table public.payslip_sends add column if not exists channel text not null default 'manual' check (channel in ('manual','mail'));
alter table public.payslip_sends add column if not exists delivered_at timestamptz;
alter table public.payslip_sends add column if not exists failed boolean not null default false;
alter table public.companies add column if not exists payslip_auto_mail boolean not null default false;
do $$
declare d text; k text[];
begin
  select pg_get_constraintdef(c.oid) into d from pg_constraint c where c.conrelid = 'public.mail_outbox'::regclass and c.conname = 'mail_outbox_kind_check';
  -- the stored form is either kind = ANY ('{a,b}'::text[]) or ARRAY['a'::text, …]: every kind other migrations added stays
  k := coalesce(case when d ~ '\{[a-z_,]+\}' then string_to_array(substring(d from '\{([a-z_,]+)\}'), ',')
                     else array(select (regexp_matches(d, '''([a-z_]+)''', 'g'))[1]) end, '{}');
  if cardinality(k) < 5 then raise exception '0337: mail_outbox kinds not read (%)', d; end if;
  k := array(select distinct x from unnest(k || array['payslip']) x order by 1);
  alter table public.mail_outbox drop constraint if exists mail_outbox_kind_check;
  execute format('alter table public.mail_outbox add constraint mail_outbox_kind_check check (kind = any (%L::text[]))', k);
end $$;
-- the link e-mails job never takes the payslips: they go only from the company's mailbox (payslip_mail_due), never from Waad's
select public.f1_patch('public.mail_outbox_due()', array['from public.mail_outbox o where o.status = ''queued''', 'from public.mail_outbox o where o.status = ''queued'' and o.kind <> ''payslip''']);

-- internal: the company has a tested mailbox of its own
create or replace function public.company_mail_ready(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.company_mail_out b join public.company_mail_out_secrets s on s.company_id = b.company_id where b.company_id = p_company and b.enabled and b.status = 'ok') $$;
revoke all on function public.company_mail_ready(uuid) from public, anon, authenticated;
-- internal: queue the payslips of an approved payroll (all, or the employees given) for the company's mailbox
create or replace function public.payslip_queue_x(p_run uuid, p_emps uuid[]) returns int language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; n int;
begin
  select * into r from public.payroll_runs where id = p_run;
  if r.id is null or r.status not in ('approved','paid') or not public.company_mail_ready(r.company_id) then return 0; end if;
  with t as (
    select l.employee_id, lower(btrim(e.email)) em from public.payroll_lines l join public.employees e on e.id = l.employee_id
     where l.run_id = p_run and (p_emps is null or l.employee_id = any(p_emps))
       and e.email is not null and btrim(e.email) ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' and length(btrim(e.email)) <= 200
       and not exists(select 1 from public.payslip_sends s where s.run_id = p_run and s.employee_id = l.employee_id and s.channel = 'mail' and not s.failed)),
  q as (insert into public.mail_outbox(company_id, kind, to_email, ref_id, payload)
        select r.company_id, 'payslip', t.em, p_run, jsonb_build_object('emp', t.employee_id) from t returning payload)
  insert into public.payslip_sends(company_id, run_id, employee_id, channel, delivered_at, failed)
  select r.company_id, p_run, (q.payload->>'emp')::uuid, 'mail', null, false from q
  on conflict (run_id, employee_id) do update set channel = 'mail', sent_at = now(), sent_by = (select auth.uid()), delivered_at = null, failed = false;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.payslip_queue_x(uuid, uuid[]) from public, anon, authenticated;
create or replace function public.payslip_mail_queue(p_run uuid, p_emps uuid[] default null) returns int language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs;
begin
  select * into r from public.payroll_runs where id = p_run;
  if r.id is null or not coalesce(public.pay_read_ok(r.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status not in ('approved', 'paid') then raise exception 'تُرسل القسائم بعد اعتماد المسير'; end if;
  if not public.company_mail_ready(r.company_id) then raise exception 'اربط بريد المنشأة أولا من الإعدادات ← الرسائل الخارجية من بريد منشأتك، وانتظر نجاح رسالة الاختبار'; end if;
  if cardinality(coalesce(p_emps, '{}')) > 20000 then raise exception 'عدد كبير'; end if;
  -- a branch-limited user sends only his branches' payslips
  if r.company_id not in (select public.unscoped_cos()) then
    p_emps := array(select l.employee_id from public.payroll_lines l where l.run_id = p_run and (p_emps is null or l.employee_id = any(p_emps)) and coalesce(public.emp_branch_ok(r.company_id, l.employee_id), false));
  end if;
  return public.payslip_queue_x(p_run, p_emps);
end $$;
-- send every payslip by e-mail when the payroll is approved (needs the company's tested mailbox)
create or replace function public.payslip_auto_set(p_company uuid, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if coalesce(p_on, false) and not public.company_mail_ready(p_company) then raise exception 'اربط بريد المنشأة أولا من الإعدادات ← الرسائل الخارجية من بريد منشأتك'; end if;
  update public.companies set payslip_auto_mail = coalesce(p_on, false) where id = p_company;
end $$;
create or replace function public.payslip_auto_trg() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'approved' and old.status = 'draft' and coalesce((select payslip_auto_mail from public.companies where id = new.company_id), false) then
    perform public.payslip_queue_x(new.id, null);
  end if;
  return null;
end $$;
revoke all on function public.payslip_auto_trg() from public, anon, authenticated;
drop trigger if exists zz_payslip_auto on public.payroll_runs;
create trigger zz_payslip_auto after update of status on public.payroll_runs for each row execute function public.payslip_auto_trg();
-- the list shows how each payslip went
select public.f1_patch('public.payslip_mail_list(uuid)', array['''gross'', l.gross, ''net'', l.net, ''sent_at'', s.sent_at)',
  '''gross'', l.gross, ''net'', l.net, ''sent_at'', s.sent_at, ''channel'', s.channel, ''delivered_at'', s.delivered_at, ''failed'', s.failed)']);
-- for the notify job only: the payslips waiting, with the company's mailbox and the slip's figures (never printed in the public log)
create or replace function public.payslip_mail_due() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'to', o.to_email, 'company_id', o.company_id, 'sender', public.company_mail_sender(o.company_id),
      'company', c.name, 'company_en', c.name_en, 'logo', case when length(coalesce(c.logo, '')) < 300000 then c.logo end, 'year', r.year, 'month', r.month,
      'name', e.full_name, 'name_en', e.full_name_en, 'emp_no', e.emp_no, 'job', e.job_title, 'line', to_jsonb(l) - 'run_id' - 'employee_id' - 'calc_pending') order by o.created_at), '[]'::jsonb)
    from (select * from public.mail_outbox where status = 'queued' and kind = 'payslip' and public.company_mail_ready(company_id) order by created_at limit 200) o
    join public.companies c on c.id = o.company_id
    join public.payroll_runs r on r.id = o.ref_id
    join public.employees e on e.id = (o.payload->>'emp')::uuid
    join public.payroll_lines l on l.run_id = r.id and l.employee_id = e.id
$$;
create or replace function public.payslip_mail_done(p_id uuid, p_ok boolean) returns void language plpgsql security definer set search_path = public as $$
declare o public.mail_outbox;
begin
  perform public.mail_outbox_mark(p_id, p_ok);
  select * into o from public.mail_outbox where id = p_id and kind = 'payslip';
  if o.id is null then return; end if;
  update public.payslip_sends set delivered_at = case when o.status = 'sent' then now() end, failed = (o.status = 'failed')
   where run_id = o.ref_id and employee_id = (o.payload->>'emp')::uuid;
end $$;
revoke all on function public.payslip_mail_due(), public.payslip_mail_done(uuid, boolean) from public, anon, authenticated;

/* ============================ 3. housing in kind: the employee's cost on the same GOSI base as the payroll ============================ */
select public.f1_patch('public.emp_hour_cost(uuid, date)', array['public.gosi_employer(e.is_saudi, e.basic, e.housing, public.gosi_is_new(e.gosi_new, e.hire_date), coalesce(p_date, current_date))',
  'public.gosi_er_for(e, e.basic, e.housing, public.gosi_is_new(e.gosi_new, e.hire_date), coalesce(p_date, current_date))']);

/* ============================ 4. notice pay in the final settlement (Art. 75, 76) ============================ */
-- with no date written, a resignation's notice is the day the resignation was submitted in Waad; an open-ended contract with no notice
-- date at all is marked «unknown» (never silently treated as kept)
select public.f1_patch('public.settlement_calc(uuid, date, text, date, date)', array[
  'declare e public.employees; x record;', 'declare v_non date; e public.employees; x record;',
  'given := case when p_notice_on is null then null else greatest(0, p_end - p_notice_on) end;',
  'v_non := coalesce(p_notice_on, case when p_reason = ''resign'' then (select (q.created_at at time zone ''Asia/Riyadh'')::date from public.requests q
                                      where q.employee_id = p_emp and q.kind = ''resign'' and q.status in (''approved'',''pending'') order by q.created_at desc limit 1) end);
  given := case when v_non is null then null else greatest(0, p_end - v_non) end;',
  '''notice'', jsonb_build_object(''required'', nd, ''given'', given,',
  '''notice'', jsonb_build_object(''on'', v_non, ''auto'', p_notice_on is null and v_non is not null, ''unknown'', nd > 0 and v_non is null, ''required'', nd, ''given'', given,']);
select public.f1_patch('public.settlement_save(uuid, date, text, date, date)', array[
  'd := public.settlement_calc(p_emp, p_end, p_reason, p_contract_end, p_notice_on);',
  'd := public.settlement_calc(p_emp, p_end, p_reason, p_contract_end, p_notice_on);
  if coalesce((d->''notice''->>''unknown'')::boolean, false) then
    raise exception ''العقد غير محدد المدة: اكتب تاريخ الإشعار الكتابي (م75)، أو اختر «لم يُعطَ إشعار» ليُحسب مقابل المهلة (م76)''; end if;
  p_notice_on := coalesce(p_notice_on, nullif(d->''notice''->>''on'', '''')::date);']);
select public.f1_patch('public.settlement_act(uuid, text, date)', array[
  'if f.status <> ''draft'' then raise exception ''سبق اعتماد المخالصة''; end if;',
  'if f.status <> ''draft'' then raise exception ''سبق اعتماد المخالصة''; end if;
    if coalesce((f.data->''notice''->>''required'')::int, 0) > 0 and f.data->''notice''->>''given'' is null then
      raise exception ''أكمل تاريخ الإشعار في المخالصة ثم اعتمدها (م75، م76)''; end if;']);

/* ============================ 5. punch photos against a reference photo (a person compares) ============================ */
create table if not exists public.att_face_refs (
  employee_id uuid primary key references public.employees(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  photo text not null check (photo ~ '^data:image/jpeg;base64,' and length(photo) between 1000 and 150000),
  set_by uuid default auth.uid(), set_name text, set_at timestamptz not null default now()
);
create index if not exists att_face_refs_co on public.att_face_refs(company_id);
alter table public.att_face_refs enable row level security;
revoke all on public.att_face_refs from anon, authenticated;
grant select on public.att_face_refs to authenticated;
drop policy if exists att_face_refs_r on public.att_face_refs;
create policy att_face_refs_r on public.att_face_refs for select using (
  ((company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_att')))
    and (company_id in (select public.unscoped_cos()) or public.emp_branch_ok(company_id, employee_id)))
  or employee_id in (select public.my_emp_ids()));
create table if not exists public.att_face_checks (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  att_id uuid not null references public.attendance(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  side text not null check (side in ('in','out')),
  verdict text not null check (verdict in ('match','mismatch','unclear')),
  note text check (note is null or length(note) <= 300),
  checked_by uuid default auth.uid(), checked_name text, checked_at timestamptz not null default now(),
  unique (att_id, side)
);
create index if not exists att_face_checks_co on public.att_face_checks(company_id, checked_at);
create index if not exists att_face_checks_emp on public.att_face_checks(employee_id);
alter table public.att_face_checks enable row level security;
revoke all on public.att_face_checks from anon, authenticated;
grant select on public.att_face_checks to authenticated;
drop policy if exists att_face_checks_r on public.att_face_checks;
create policy att_face_checks_r on public.att_face_checks for select using (
  (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_att')))
  and (company_id in (select public.unscoped_cos()) or public.emp_branch_ok(company_id, employee_id)));

create or replace function public.att_face_can(p_company uuid, p_emp uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_att'))
    and exists(select 1 from public.employees e where e.id = p_emp and e.company_id = p_company)
    and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, p_emp))
    and p_emp is distinct from public.my_employee(p_company), false) $$;
revoke all on function public.att_face_can(uuid, uuid) from public, anon, authenticated;
-- the reference photo: taken by HR, or one of the employee's own punch photos chosen as the reference
create or replace function public.att_face_ref_set(p_company uuid, p_emp uuid, p_photo text, p_att uuid default null, p_side text default null) returns void
language plpgsql security definer set search_path = public as $$
declare ph text := p_photo;
begin
  if not public.att_face_can(p_company, p_emp) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_att is not null then
    select case when p_side = 'out' then a.out_photo else a.in_photo end into ph from public.attendance a where a.id = p_att and a.employee_id = p_emp and a.company_id = p_company;
  end if;
  if ph is null then
    delete from public.att_face_refs where employee_id = p_emp and company_id = p_company;   -- the photo is personal data: removed, not archived
    return;
  end if;
  if ph !~ '^data:image/jpeg;base64,' or length(ph) not between 1000 and 150000 then raise exception 'صورة JPEG حتى 100 كيلوبايت'; end if;
  insert into public.att_face_refs(employee_id, company_id, photo, set_name) values (p_emp, p_company, ph, public.signer_name(p_company))
  on conflict (employee_id) do update set photo = excluded.photo, set_by = (select auth.uid()), set_name = excluded.set_name, set_at = now();
end $$;
-- the punches with a photo in a period (for comparing), the newest first; the photos themselves are read from attendance / att_face_refs
create or replace function public.att_face_queue(p_company uuid, p_from date, p_to date, p_open boolean default true) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not (coalesce(public.has_role(p_company, array['owner','admin','hr']), false) or coalesce(public.fin_can(p_company, 'hr_att'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 62 then raise exception 'الفترة من يوم إلى 62 يوما'; end if;
  return jsonb_build_object(
    'rows', coalesce((select jsonb_agg(x order by x->>'day' desc, x->>'emp_no') from (
      select jsonb_build_object('att', a.id, 'emp', e.id, 'emp_no', e.emp_no, 'name', e.full_name, 'day', a.day, 'side', s.side, 'at', case when s.side = 'in' then a.check_in else a.check_out end,
             'ref', exists(select 1 from public.att_face_refs f where f.employee_id = e.id), 'verdict', k.verdict, 'note', k.note, 'by', k.checked_name) x
        from public.attendance a join public.employees e on e.id = a.employee_id
        cross join lateral (values ('in', a.in_photo is not null), ('out', a.out_photo is not null)) s(side, has)
        left join public.att_face_checks k on k.att_id = a.id and k.side = s.side
       where a.company_id = p_company and a.day between p_from and p_to and s.has and e.id is distinct from public.my_employee(p_company)
         and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id))
         and (not coalesce(p_open, true) or k.id is null)
       order by a.day desc, e.emp_no limit 300) y), '[]'::jsonb),
    'done', (select count(*) from public.att_face_checks k where k.company_id = p_company and k.checked_at >= p_from and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, k.employee_id))),
    'mismatch', (select count(*) from public.att_face_checks k join public.attendance a on a.id = k.att_id where k.company_id = p_company and k.verdict = 'mismatch' and a.day between p_from and p_to
                   and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, k.employee_id))),
    'no_ref', (select count(*) from public.employees e where e.company_id = p_company and e.att_selfie and (e.end_date is null or e.end_date >= public.riyadh_today())
                 and not exists(select 1 from public.att_face_refs f where f.employee_id = e.id) and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id))));
end $$;
create or replace function public.att_face_mark(p_att uuid, p_side text, p_verdict text, p_note text default null) returns void language plpgsql security definer set search_path = public as $$
declare a public.attendance;
begin
  select * into a from public.attendance where id = p_att;
  if a.id is null or not public.att_face_can(a.company_id, a.employee_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_side not in ('in','out') or p_verdict not in ('match','mismatch','unclear') then raise exception 'قيمة غير صحيحة'; end if;
  if (p_side = 'in' and a.in_photo is null) or (p_side = 'out' and a.out_photo is null) then raise exception 'لا توجد صورة لهذه البصمة'; end if;
  if p_verdict = 'mismatch' and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب ملاحظة عند عدم التطابق'; end if;
  insert into public.att_face_checks(company_id, att_id, employee_id, side, verdict, note, checked_name)
  values (a.company_id, a.id, a.employee_id, p_side, p_verdict, nullif(left(btrim(coalesce(p_note, '')), 300), ''), public.signer_name(a.company_id))
  on conflict (att_id, side) do update set verdict = excluded.verdict, note = excluded.note, checked_by = (select auth.uid()), checked_name = excluded.checked_name, checked_at = now();
end $$;

/* ============================ 6. careers page: a short address and the company's identity ============================ */
alter table public.companies add column if not exists careers_slug text;
alter table public.companies add column if not exists careers_cfg jsonb not null default '{}'::jsonb;
do $$ begin
  if not exists(select 1 from pg_constraint where conname = 'companies_careers_slug_ok') then
    alter table public.companies add constraint companies_careers_slug_ok check (careers_slug is null or (careers_slug ~ '^[a-z][a-z0-9-]{2,39}$' and careers_slug !~ '^[0-9a-f]{32}$'));
  end if;
end $$;
create unique index if not exists companies_careers_slug on public.companies(careers_slug) where careers_slug is not null;
-- the company that a careers address opens: the long private token or the short name
create or replace function public.careers_company(p_key text) returns uuid language sql stable security definer set search_path = public as $$
  select id from public.companies
   where (p_key ~ '^[0-9a-f]{32}$' and careers_token = p_key) or (p_key ~ '^[a-z][a-z0-9-]{2,39}$' and careers_slug = p_key and careers_token is not null) limit 1 $$;
revoke all on function public.careers_company(text) from public, anon, authenticated;
create or replace function public.careers_page_set(p_company uuid, p_slug text, p_cfg jsonb) returns text language plpgsql security definer set search_path = public as $$
declare s text := lower(btrim(coalesce(p_slug, ''))); c jsonb := coalesce(p_cfg, '{}'::jsonb);
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if s = '' then s := null;
  elsif s !~ '^[a-z][a-z0-9-]{2,39}$' or s ~ '^[0-9a-f]{32}$' then raise exception 'الاسم المختصر بالإنجليزية: حروف صغيرة وأرقام وشرطة، من 3 إلى 40 ويبدأ بحرف';
  elsif s in ('admin','api','app','apply','careers','jobs','login','waad','www','support','help','demo','test') then raise exception 'هذا الاسم محجوز، اختر غيره';
  elsif exists(select 1 from public.companies where careers_slug = s and id <> p_company) then raise exception 'الاسم مستخدم لمنشأة أخرى'; end if;
  if coalesce(c->>'color', '') <> '' and c->>'color' !~ '^#[0-9a-fA-F]{6}$' then raise exception 'اللون بصيغة #RRGGBB'; end if;
  if coalesce(c->>'website', '') <> '' and (c->>'website' !~ '^https://[^\s<>"]+$' or length(c->>'website') > 200) then raise exception 'الموقع يبدأ بـ https://'; end if;
  if length(coalesce(c->>'about', '')) > 1500 or length(coalesce(c->>'about_en', '')) > 1500 or length(coalesce(c->>'benefits', '')) > 1500 or length(coalesce(c->>'benefits_en', '')) > 1500 then raise exception 'النص حتى 1500 حرف'; end if;
  update public.companies set careers_slug = s,
         careers_cfg = jsonb_strip_nulls(jsonb_build_object('color', nullif(c->>'color', ''), 'website', nullif(c->>'website', ''), 'about', nullif(btrim(coalesce(c->>'about', '')), ''),
           'about_en', nullif(btrim(coalesce(c->>'about_en', '')), ''), 'benefits', nullif(btrim(coalesce(c->>'benefits', '')), ''), 'benefits_en', nullif(btrim(coalesce(c->>'benefits_en', '')), '')))
   where id = p_company;
  if (select careers_token from public.companies where id = p_company) is null then perform public.careers_link_get(p_company); end if;
  return s;
end $$;
create or replace function public.careers_page_get(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  return (select jsonb_build_object('slug', careers_slug, 'cfg', careers_cfg) from public.companies where id = p_company);
end $$;
select public.f1_patch('public.careers_view(text)', array[
  'if p_token is null or p_token !~ ''^[0-9a-f]{32}$'' then return null; end if;
  select * into c from public.companies where careers_token = p_token;',
  'select * into c from public.companies where id = public.careers_company(p_token);',
  '''logo'', c.logo, ''city'', c.city,', '''logo'', c.logo, ''city'', c.city, ''slug'', c.careers_slug, ''cfg'', c.careers_cfg,']);
select public.f1_patch('public.careers_apply(text, uuid, text, text, text, text, text, text, text)', array[
  'if p_token is null or p_token !~ ''^[0-9a-f]{32}$'' then raise exception ''الرابط غير صالح''; end if;
  select * into c from public.companies where careers_token = p_token;',
  'select * into c from public.companies where id = public.careers_company(p_token);
  if c.id is null then raise exception ''الرابط غير صالح''; end if;']);

/* ============================ 7. recruitment mailbox: Microsoft 365 / Outlook through Microsoft sign-in ============================ */
-- Microsoft accepts no app passwords for reading mail; with the platform's Microsoft app (free registration, its id in the Supabase secret
-- MS_MAIL_CLIENT_ID) the HR user signs in with Microsoft once, the server function «msmail» keeps the refresh token here, and the notify
-- job reads the inbox over IMAP with a short-lived token (XOAUTH2), read-only like the other mailboxes.
alter table public.recruit_mailboxes add column if not exists auth text not null default 'password' check (auth in ('password','ms'));
create table if not exists public.recruit_mailbox_oauth (
  company_id uuid primary key references public.companies(id) on delete cascade,
  provider text not null default 'ms' check (provider = 'ms'),
  client_id text not null check (length(client_id) between 8 and 100),
  refresh text not null check (length(refresh) between 20 and 8000),
  updated_at timestamptz not null default now()
);
alter table public.recruit_mailbox_oauth enable row level security;
revoke all on public.recruit_mailbox_oauth from public, anon, authenticated;
-- the server function asks as the signed-in user whether he may link the company's recruitment mailbox
create or replace function public.recruit_mailbox_ms_can(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.recruit_can(p_company), false) $$;
-- the server function (service role only) keeps the link
create or replace function public.recruit_mailbox_ms_save(p_company uuid, p_email text, p_client text, p_refresh text, p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_email is null or btrim(p_email) !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(p_email) > 200 then raise exception 'البريد الإلكتروني غير صحيح'; end if;
  insert into public.recruit_mailboxes(company_id, email, host, username, enabled, since, last_status, last_check_at, updated_by, updated_at, auth)
  values (p_company, lower(btrim(p_email)), 'outlook.office365.com', lower(btrim(p_email)), true, public.riyadh_today() - 7, null, null, p_user, now(), 'ms')
  on conflict (company_id) do update set email = excluded.email, host = excluded.host, username = excluded.username, enabled = true, auth = 'ms',
    last_status = null, last_check_at = null, updated_by = excluded.updated_by, updated_at = now();
  delete from public.recruit_mailbox_secrets where company_id = p_company;
  insert into public.recruit_mailbox_oauth(company_id, client_id, refresh) values (p_company, p_client, p_refresh)
  on conflict (company_id) do update set client_id = excluded.client_id, refresh = excluded.refresh, updated_at = now();
end $$;
-- the job: the Microsoft mailboxes due, and the new refresh token Microsoft returns with each use
create or replace function public.recruit_mailboxes_ms_due() returns table(company_id uuid, email text, host text, port int, username text, client_id text, refresh text, since date)
language sql stable security definer set search_path = public as $$
  select m.company_id, m.email, m.host, m.port, m.username, o.client_id, o.refresh, greatest(m.since, public.riyadh_today() - 14)
    from public.recruit_mailboxes m join public.recruit_mailbox_oauth o on o.company_id = m.company_id
   where m.enabled and m.auth = 'ms' and public.module_on(m.company_id, 'hr') $$;
create or replace function public.recruit_mailbox_ms_token(p_company uuid, p_refresh text) returns void language sql security definer set search_path = public as $$
  update public.recruit_mailbox_oauth set refresh = p_refresh, updated_at = now() where company_id = p_company and length(coalesce(p_refresh, '')) between 20 and 8000 $$;
revoke all on function public.recruit_mailbox_ms_save(uuid, text, text, text, uuid), public.recruit_mailboxes_ms_due(), public.recruit_mailbox_ms_token(uuid, text) from public, anon, authenticated;
grant execute on function public.recruit_mailbox_ms_save(uuid, text, text, text, uuid) to service_role;
-- switching off deletes the Microsoft token too; a password mailbox is not offered for Microsoft hosts
select public.f1_patch('public.recruit_mailbox_off(uuid)', array['delete from public.recruit_mailbox_secrets where company_id = p_company;',
  'delete from public.recruit_mailbox_secrets where company_id = p_company;
  delete from public.recruit_mailbox_oauth where company_id = p_company;']);
select public.f1_patch('public.recruit_mailbox_set(uuid, text, text, text, text)', array['ولا يمكن ربطه بهذه الطريقة''', 'استخدم زر «الربط بحساب Microsoft»''',
  'on conflict (company_id) do update set email = excluded.email, host = excluded.host, username = excluded.username, enabled = true,',
  'on conflict (company_id) do update set email = excluded.email, host = excluded.host, username = excluded.username, enabled = true, auth = ''password'',']);
create or replace function public.recruit_mailbox_set_oauth_clear() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.auth = 'password' then delete from public.recruit_mailbox_oauth where company_id = new.company_id; end if;
  return null;
end $$;
revoke all on function public.recruit_mailbox_set_oauth_clear() from public, anon, authenticated;
drop trigger if exists recruit_mailbox_oauth_clear on public.recruit_mailboxes;
create trigger recruit_mailbox_oauth_clear after update of auth on public.recruit_mailboxes for each row when (new.auth = 'password' and old.auth = 'ms') execute function public.recruit_mailbox_set_oauth_clear();

/* ============================ 8. chat translation off by default for «مؤسسات» ============================ */
-- a company that moves to the «مؤسسات» plan starts with translation off (its policy may forbid any outside service); the owner may turn it on
create or replace function public.chat_translate_tier_trg() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.plan_id is not null and (tg_op = 'INSERT' or new.plan_id is distinct from old.plan_id)
     and exists(select 1 from public.platform_plans p where p.id = new.plan_id and p.tier = 'enterprise')
     and (tg_op = 'INSERT' or not exists(select 1 from public.platform_plans p where p.id = old.plan_id and p.tier = 'enterprise')) then
    update public.companies set chat_translate = false where id = new.company_id;
  end if;
  return null;
end $$;
revoke all on function public.chat_translate_tier_trg() from public, anon, authenticated;
drop trigger if exists zz_chat_translate_tier on public.company_subscriptions;
create trigger zz_chat_translate_tier after insert or update of plan_id on public.company_subscriptions for each row execute function public.chat_translate_tier_trg();

/* ============================ 9. managers see their whole tree ============================ */
-- everyone under the caller at any level (and in the departments he heads), in every company he is in; never himself. A set for the policies.
create or replace function public.my_tree_ids() returns setof uuid language sql stable security definer set search_path = public as $$
  with recursive me as (select x id from public.my_emp_ids() x),
  t as (select e.id, 1 l from public.employees e where e.manager_id in (select id from me)
        union select e.id, t.l + 1 from public.employees e join t on e.manager_id = t.id where t.l < 12)
  select id from t where id not in (select id from me)
  union select e.id from public.employees e join public.departments d on d.id = e.department_id where d.head_id in (select id from me) and e.id not in (select id from me)
$$;
revoke all on function public.my_tree_ids() from public, anon;
grant execute on function public.my_tree_ids() to authenticated;
-- the manager's team (no pay, no ID numbers) is the whole tree now; 'direct' tells his own reports from the rest
create or replace function public.my_team(p_company uuid) returns setof jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', e.id, 'company_id', e.company_id, 'emp_no', e.emp_no, 'full_name', e.full_name, 'full_name_en', e.full_name_en,
           'job_title', e.job_title, 'job_title_en', e.job_title_en, 'department_id', e.department_id, 'manager_id', e.manager_id, 'branch_id', e.branch_id,
           'hire_date', e.hire_date, 'end_date', e.end_date, 'gender', e.gender, 'is_saudi', e.is_saudi, 'nationality', e.nationality, 'phone', e.phone,
           'email', e.email, 'shift_id', e.shift_id, 'att_exempt', e.att_exempt, 'work_site_id', e.work_site_id, 'probation_end', e.probation_end,
           'direct', e.manager_id = public.my_employee(p_company), 'lvl', coalesce(t.lvl, 1))
    from public.employees e
    left join public.team_scope(p_company, true) t on t.emp = e.id
   where e.company_id = p_company and public.is_member(p_company)
     and (e.manager_id = public.my_employee(p_company) or t.emp is not null)
     and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e.id))
   order by coalesce(t.lvl, 1), e.emp_no
$$;
-- the attendance sheet of a manager covers the tree
select public.f1_patch('public.att_sheet(uuid, date, date, uuid)', array['and (hr or e.id = me or e.manager_id = me)',
  'and (hr or e.id = me or e.manager_id = me or e.id in (select x from public.my_tree_ids() x))']);
alter policy att_read on public.attendance using ((company_id in (select public.role_cos(array['owner','admin','hr','finance']))) or (employee_id in (select public.my_emp_ids()))
  or (employee_id in (select public.my_report_ids())) or (employee_id in (select public.my_tree_ids())));
-- reviews: the upper manager reads the submitted and approved reviews of his tree (the drafts stay with their reviewer)
alter policy rv_read on public.reviews using ((company_id in (select public.role_cos(array['owner','admin','hr'])))
  or ((reviewer_id is not null) and (reviewer_id in (select public.my_emp_ids())))
  or ((employee_id in (select public.my_emp_ids())) and (status = 'approved'))
  or ((employee_id in (select public.my_tree_ids())) and (status in ('submitted','approved'))));

/* ============================ guards, audit and grants ============================ */
do $$
declare t text;
begin
  foreach t in array array['pay_groups','att_face_refs','att_face_checks','recruit_mailbox_oauth'] loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
  end loop;
  -- the audit log keeps who made or changed a group or a verdict; not the reference photos (personal data the log would keep after a
  -- deletion; the row itself says who set it and when) nor the Microsoft token (a secret)
  foreach t in array array['pay_groups','att_face_checks'] loop
    execute format('drop trigger if exists %I on public.%I', 'audit_' || t, t);
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t);
  end loop;
end $$;
drop function public.f1_patch(regprocedure, text[]);

revoke all on function public.pay_runs_status(text[]) from public, anon;
grant execute on function public.pay_runs_status(text[]) to authenticated;   -- pure
revoke all on function public.pay_group_save(uuid, jsonb), public.pay_group_assign(uuid, uuid, uuid[]), public.pay_groups_list(uuid), public.payslip_mail_queue(uuid, uuid[]),
  public.payslip_auto_set(uuid, boolean), public.att_face_ref_set(uuid, uuid, text, uuid, text), public.att_face_queue(uuid, date, date, boolean), public.att_face_mark(uuid, text, text, text),
  public.careers_page_set(uuid, text, jsonb), public.careers_page_get(uuid), public.recruit_mailbox_ms_can(uuid) from public, anon;
grant execute on function public.pay_group_save(uuid, jsonb), public.pay_group_assign(uuid, uuid, uuid[]), public.pay_groups_list(uuid), public.payslip_mail_queue(uuid, uuid[]),
  public.payslip_auto_set(uuid, boolean), public.att_face_ref_set(uuid, uuid, text, uuid, text), public.att_face_queue(uuid, date, date, boolean), public.att_face_mark(uuid, text, text, text),
  public.careers_page_set(uuid, text, jsonb), public.careers_page_get(uuid), public.recruit_mailbox_ms_can(uuid) to authenticated;
notify pgrst, 'reload schema';
