-- 0304: reports and dashboards gaps (the consultant's «ناقصة» list for «التقارير ولوحات المتابعة», 2026-12-21).
--  * Dashboards and analytics (company_analytics): compare with the same period last year (p_cmp 'ly'); budget against actual and the
--    VAT return due (amount and date) on the overview; receivables «not due yet» in its own column (it fell in «up to 30 days»);
--    net sales after returns and gross margin by item and customer; the Nitaqat weighted ratio instead of a raw count of Saudis; every
--    staff, payroll, attendance and leave figure held to the caller's branches; ids for opening the record behind a figure.
--  * Company-set targets for the attention indicators (companies.kpi_targets, kpi_targets_set).
--  * Interactive report (my_report / owner_report): a branch manager gets his branch's report instead of a refusal; last year's figures
--    for finance, purchasing and projects; budget of the period; the Nitaqat ratio; staff figures follow the branch filter.
--  * Periodic reports: quarters, halves and years follow the fiscal year (report_periods_fy); the daily report respects holidays and
--    days off (report_workday) and counts only the staff expected at work; a recipient's department and branch (a department manager's
--    report carries only his department's staff figures, a branch manager's only his branch); a report asked for now reaches the one who
--    asked, with his sections (report_request / reports_due / report_for); a copy of every monthly-and-longer report is kept
--    (report_snapshots) and reaches the boards the owner names (board_report_rules, board_reports, gov_portal_reports).
--  * «لوحاتي» (dash_metric): branch and department filters; net sales, profit, payroll cost and Saudization measures.
--  * Forecast to year end (pr_year_end) on the fiscal year and the company's VAT period; access_note accepts 'export' (0303's exports).
--  * Home page: this month's sales and purchases before VAT against last month (home_month).
--  The report timer through pg_cron stays postponed (owner's decision 2026-12-20).

-- ================= periodic reports: fiscal-year periods, work days, a recipient's branch and department =================

-- the periods that just ended at p_at (Riyadh), quarters, halves and years counted from the company's fiscal year
-- (fy_end_month, 0286): a company whose year ends in June gets its yearly report on 1 July, its half-yearly on 1 January and 1 July.
-- Day, week and month as in report_periods (0296). Pure (no table read), tested in 10_test_all.sql «report periods (0304)».
create or replace function public.report_periods_fy(p_at timestamptz, p_fy_end int) returns table(kind text, from_date date, to_date date, due boolean)
language sql stable set search_path = public as $$
  with d as (select (p_at at time zone 'Asia/Riyadh')::date t, (case when coalesce(p_fy_end, 12) between 1 and 12 then coalesce(p_fy_end, 12) else 12 end) % 12 + 1 sm),
  b as (select t, date_trunc('month', t)::date ms, ((extract(month from t)::int - sm) % 12 + 12) % 12 k from d),
  c as (select t, ms, (ms - make_interval(months => k % 3))::date qs, (ms - make_interval(months => k % 6))::date hs, (ms - make_interval(months => k))::date ys from b)
  select x.kind, x.from_date, x.to_date, x.due from public.report_periods(p_at) x where x.kind in ('day','week','month')
  union all
  select k.* from c, lateral (values
    ('quarter', (c.qs - interval '3 months')::date, c.qs - 1, c.t - c.qs <= 4),
    ('half', (c.hs - interval '6 months')::date, c.hs - 1, c.t - c.hs <= 4),
    ('year', (c.ys - interval '1 year')::date, c.ys - 1, c.t - c.ys <= 4)) k(kind, from_date, to_date, due)
$$;
revoke all on function public.report_periods_fy(timestamptz, int) from public, anon;
grant execute on function public.report_periods_fy(timestamptz, int) to authenticated, service_role;

-- a working day for the daily report: not an official holiday of the company (holidays), and a work day of one of its shifts
-- (Sunday–Thursday when it has none). A day off with sales, payments or attendance still gets its report (a shop open on Friday).
create or replace function public.report_workday(p_company uuid, p_day date) returns boolean
language sql stable security definer set search_path = public as $$
  select (not exists(select 1 from public.holidays h where h.company_id = p_company and h.day = p_day)
          and case when exists(select 1 from public.shifts s where s.company_id = p_company)
                   then exists(select 1 from public.shifts s where s.company_id = p_company and extract(dow from p_day)::int = any(s.work_days))
                   else extract(dow from p_day)::int not in (5, 6) end)
      or exists(select 1 from public.sales_invoices s where s.company_id = p_company and s.date = p_day and s.status = 'posted')
      or exists(select 1 from public.payments y where y.company_id = p_company and y.date = p_day)
      or exists(select 1 from public.attendance a where a.company_id = p_company and a.day = p_day)
$$;
revoke all on function public.report_workday(uuid, date) from public, anon, authenticated;

-- the branches a member is limited to (branch_scope for a given user, for the report job that runs without one): null = every branch
create or replace function public.member_branch_scope(p_company uuid, p_user uuid) returns uuid[]
language sql stable security definer set search_path = public as $$
  select case when m.role in ('owner','admin') or coalesce(m.extra_roles && array['owner','admin'], false) then null
              when (m.role in ('hr','finance') or coalesce(m.extra_roles && array['hr','finance'], false)) and not (m.branch_strict and cardinality(coalesce(m.branches, '{}')) > 0) then null
              else nullif(m.branches, '{}') end
    from public.members m where m.company_id = p_company and m.user_id = p_user
$$;
revoke all on function public.member_branch_scope(uuid, uuid) from public, anon, authenticated;

alter table public.report_recipients add column if not exists dept_id uuid references public.departments(id) on delete set null;
alter table public.report_recipients add column if not exists branch_id uuid references public.branches(id) on delete set null;
alter table public.report_requests add column if not exists sections text[];
alter table public.report_requests add column if not exists branch_id uuid references public.branches(id) on delete set null;
alter table public.report_requests add column if not exists dept_id uuid references public.departments(id) on delete set null;
create index if not exists report_requests_by on public.report_requests(requested_by, created_at);

-- the owner names each manager's department and branch: a department manager's report then carries only his department's staff figures,
-- a branch manager's only his branch (a member limited to branches is held to them whatever is chosen)
drop function if exists public.report_recipient_save(uuid, uuid, text[], text[], boolean);
create or replace function public.report_recipient_save(p_company uuid, p_user uuid, p_sections text[], p_kinds text[], p_active boolean, p_dept uuid default null, p_branch uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare sc uuid[];
begin
  perform public.require_role(p_company, array['owner','admin']);
  if not exists(select 1 from public.members where company_id = p_company and user_id = p_user and role <> 'owner') then raise exception 'المستخدم ليس من المنشأة' using errcode = '22023'; end if;
  if not coalesce(p_sections, '{}') <@ array['exec','hr','fin','sales','purch','stock','proj','forecast'] or not coalesce(p_kinds, '{}') <@ array['day','week','month','quarter','half','year'] then
    raise exception 'اختيار غير صحيح' using errcode = '22023'; end if;
  if coalesce(p_active, false) and (cardinality(coalesce(p_sections, '{}')) = 0 or cardinality(coalesce(p_kinds, '{}')) = 0) then
    raise exception 'اختر تقريرا واحدا وقسما واحدا على الأقل' using errcode = '22023'; end if;
  if p_dept is not null and not exists(select 1 from public.departments where id = p_dept and company_id = p_company) then raise exception 'قسم غير صحيح' using errcode = '22023'; end if;
  if p_branch is not null and not exists(select 1 from public.branches where id = p_branch and company_id = p_company) then raise exception 'فرع غير صحيح' using errcode = '22023'; end if;
  sc := public.member_branch_scope(p_company, p_user);
  if sc is not null and p_branch is not null and not (p_branch = any(sc)) then raise exception 'الفرع خارج فروع هذا المستخدم' using errcode = '22023'; end if;
  insert into public.report_recipients(company_id, user_id, sections, kinds, active, dept_id, branch_id) values (p_company, p_user, coalesce(p_sections, '{}'), coalesce(p_kinds, '{}'), coalesce(p_active, false), p_dept, p_branch)
  on conflict (company_id, user_id) do update set sections = excluded.sections, kinds = excluded.kinds, active = excluded.active, dept_id = excluded.dept_id, branch_id = excluded.branch_id;
end $$;
revoke all on function public.report_recipient_save(uuid, uuid, text[], text[], boolean, uuid, uuid) from public, anon;
grant execute on function public.report_recipient_save(uuid, uuid, text[], text[], boolean, uuid, uuid) to authenticated;

drop function if exists public.report_recipients_list(uuid);
create or replace function public.report_recipients_list(p_company uuid) returns table(user_id uuid, name text, role text, email text, sections text[], kinds text[], active boolean, dept_id uuid, branch_id uuid, branches uuid[], heads uuid)
language sql stable security definer set search_path = public as $$
  select m.user_id, coalesce(e.full_name, u.email::text), m.role,
         coalesce(nullif(case when u.email ~* '@(staff|admin)\.waad\.app$' then null else u.email::text end, ''), nullif(e.email, '')),
         coalesce(r.sections, '{}'), coalesce(r.kinds, '{}'), coalesce(r.active, false), r.dept_id, r.branch_id,
         public.member_branch_scope(p_company, m.user_id),
         (select d.id from public.departments d where d.company_id = p_company and d.head_id = m.employee_id order by d.name limit 1)   -- the department he heads (the default)
    from public.members m join auth.users u on u.id = m.user_id
    left join public.employees e on e.id = m.employee_id
    left join public.report_recipients r on r.company_id = m.company_id and r.user_id = m.user_id
   where m.company_id = p_company and m.role <> 'owner' and public.member_live(m.employee_id, m.role)
     and coalesce(public.has_role(p_company, array['owner','admin']), false)
   order by (r.active is true) desc, 2
$$;
revoke all on function public.report_recipients_list(uuid) from public, anon;
grant execute on function public.report_recipients_list(uuid) to authenticated;

-- any period on request, by whoever may open the interactive report; it reaches HIS e-mail with HIS sections and branch (it reached the
-- owner only). Five a day for each person.
create or replace function public.report_request(p_company uuid, p_kind text, p_from date, p_to date) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid; secs text[] := public.report_sections(p_company); sc uuid[] := public.branch_scope(p_company); full_ boolean;
begin
  if cardinality(secs) = 0 then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not public.premium_on(p_company) then raise exception 'التقارير في باقة «ريادة»' using errcode = '42501'; end if;
  if p_kind not in ('week','month','quarter','half','year','custom') or p_from is null or p_to is null or p_to < p_from then raise exception 'فترة غير صحيحة' using errcode = '22023'; end if;
  if p_to - p_from > 1100 then raise exception 'الفترة حتى 3 سنوات' using errcode = '22023'; end if;
  if p_from > public.riyadh_today() then raise exception 'الفترة لم تبدأ بعد' using errcode = '22023'; end if;
  if (select count(*) from public.report_requests where company_id = p_company and requested_by = (select auth.uid()) and created_at > now() - interval '1 day') >= 5 then raise exception 'حتى 5 تقارير في اليوم' using errcode = '22023'; end if;
  full_ := coalesce(public.has_role(p_company, array['owner','admin']), false);
  insert into public.report_requests(company_id, kind, from_date, to_date, requested_by, sections, branch_id)
  values (p_company, p_kind, p_from, least(p_to, public.riyadh_today()), (select auth.uid()), case when full_ then null else secs end, case when sc is null then null else sc[1] end)
  returning id into v;
  return v;
end $$;
revoke all on function public.report_request(uuid, text, date, date) from public, anon;
grant execute on function public.report_request(uuid, text, date, date) to authenticated;
drop policy if exists rr_read on public.report_requests;
create policy rr_read on public.report_requests for select using (requested_by = (select auth.uid()) or company_id in (select public.role_cos(array['owner','admin'])));

drop function if exists public.reports_due();
create or replace function public.reports_due() returns table(request_id uuid, company_id uuid, name text, email text, kind text, from_date date, to_date date, recipient_id uuid, sections text[], branch_id uuid, dept_id uuid)
language sql stable security definer set search_path = public as $$
  with live as (select c.id, c.name, c.reports, c.reports_sent, coalesce(c.fy_end_month, 12) fy,
                  (select u.email::text from public.members mm join auth.users u on u.id = mm.user_id where mm.company_id = c.id and mm.role = 'owner' limit 1) email
             from public.companies c join public.company_subscriptions s on s.company_id = c.id where s.status in ('trial','active') and public.premium_on(c.id)),
  -- 0304: quarters, halves and years follow the company's fiscal year; the daily report skips a holiday or a day off with nothing on it
  lp as (select live.*, p.kind pk, p.from_date a, p.to_date b from live cross join lateral public.report_periods_fy(now(), live.fy) p
          where p.due and (p.kind <> 'day' or public.report_workday(live.id, p.from_date)))
  select null::uuid, lp.id, lp.name, lp.email, lp.pk, lp.a, lp.b, null::uuid, null::text[], null::uuid, null::uuid from lp
   where coalesce((lp.reports->>lp.pk)::boolean, lp.pk <> 'day') and lp.reports_sent->>lp.pk is distinct from lp.a::text
  union all
  select null::uuid, lp.id, lp.name,
         coalesce(nullif(case when u.email ~* '@(staff|admin)\.waad\.app$' then null else u.email::text end, ''), nullif(e.email, '')),
         lp.pk, lp.a, lp.b, r.id, r.sections,
         -- a member limited to branches gets his branch only (the one chosen if it is his, else his first)
         case when bs.sc is null then r.branch_id when r.branch_id = any(bs.sc) then r.branch_id else bs.sc[1] end,
         r.dept_id
    from public.report_recipients r join lp on lp.id = r.company_id and lp.pk = any(r.kinds)
    join public.members m on m.company_id = r.company_id and m.user_id = r.user_id
    join auth.users u on u.id = r.user_id left join public.employees e on e.id = m.employee_id
    cross join lateral (select public.member_branch_scope(r.company_id, r.user_id) sc) bs
   where r.active and cardinality(r.sections) > 0 and public.member_live(m.employee_id, m.role) and r.sent->>lp.pk is distinct from lp.a::text
  union all
  select r.id, live.id, live.name,
         coalesce(nullif(case when u.email ~* '@(staff|admin)\.waad\.app$' then null else u.email::text end, ''), nullif(e.email, ''), live.email),
         r.kind, r.from_date, r.to_date, null::uuid, r.sections, r.branch_id, r.dept_id
    from public.report_requests r join live on live.id = r.company_id
    left join auth.users u on u.id = r.requested_by
    left join public.members m on m.company_id = r.company_id and m.user_id = r.requested_by left join public.employees e on e.id = m.employee_id
   where r.status = 'pending'
  limit 500
$$;
revoke all on function public.reports_due() from public, anon, authenticated;
grant execute on function public.reports_due() to service_role;

-- the report the job sends one row of reports_due: the owner's, a manager's sections, his branch and his department (the job runs
-- without a signed-in user, so the filters go through the report's own settings waad.rb / waad.rd, as in my_report)
create or replace function public.report_for(p_company uuid, p_kind text, p_from date, p_to date, p_sections text[], p_branch uuid, p_dept uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r jsonb;
begin
  perform set_config('waad.rb', coalesce(p_branch::text, ''), true);
  perform set_config('waad.rd', coalesce(p_dept::text, ''), true);
  if p_kind = 'day' then r := public.day_report(p_company, p_from);
  else r := public.owner_report(p_company, p_kind, p_from, p_to);
    if p_sections is not null and cardinality(p_sections) > 0 then r := public.report_pick(r, p_sections); end if;
  end if;
  perform set_config('waad.rb', '', true); perform set_config('waad.rd', '', true); perform set_config('waad.pr_sys', '', true);
  return r || jsonb_build_object('filters', jsonb_build_object('branch', p_branch, 'dept', p_dept,
    'branch_name', (select b.name from public.branches b where b.id = p_branch and b.company_id = p_company),
    'dept_name', (select d.name from public.departments d where d.id = p_dept and d.company_id = p_company)));
end $$;
revoke all on function public.report_for(uuid, text, date, date, text[], uuid, uuid) from public, anon, authenticated;
grant execute on function public.report_for(uuid, text, date, date, text[], uuid, uuid) to service_role;

-- ================= a copy of every periodic report sent (VAT implementing regulations art. 66: reports are records) and the board =================
create table if not exists public.report_snapshots (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('month','quarter','half','year')),
  from_date date not null, to_date date not null,
  data jsonb not null,
  created_at timestamptz not null default now(),
  unique (company_id, kind, from_date)
);
alter table public.report_snapshots enable row level security;
drop policy if exists rsn_read on public.report_snapshots;
create policy rsn_read on public.report_snapshots for select using (company_id in (select public.role_cos(array['owner','admin'])));
revoke all on public.report_snapshots from anon;
revoke insert, update, delete on public.report_snapshots from authenticated;
grant select on public.report_snapshots to authenticated;
drop trigger if exists a0_ro_guard on public.report_snapshots;
create trigger a0_ro_guard before insert or update or delete on public.report_snapshots for each row execute function public.ro_guard();

-- which periodic reports reach which board or committee (the owner's choice; nothing goes to a board unless he names it)
create table if not exists public.board_report_rules (
  company_id uuid not null references public.companies(id) on delete cascade,
  body_id uuid not null references public.gov_bodies(id) on delete cascade,
  kinds text[] not null default '{}' check (kinds <@ array['month','quarter','half','year']),
  set_by uuid default auth.uid(), set_at timestamptz not null default now(),
  primary key (body_id)
);
create index if not exists board_report_rules_co on public.board_report_rules(company_id);
alter table public.board_report_rules enable row level security;
drop policy if exists brr_read on public.board_report_rules;
create policy brr_read on public.board_report_rules for select using (company_id in (select public.gov_cos()) or company_id in (select public.role_cos(array['owner','admin'])));
revoke all on public.board_report_rules from anon;
revoke insert, update, delete on public.board_report_rules from authenticated;
grant select on public.board_report_rules to authenticated;
drop trigger if exists a0_ro_guard on public.board_report_rules;
create trigger a0_ro_guard before insert or update or delete on public.board_report_rules for each row execute function public.ro_guard();

create or replace function public.board_reports_set(p_body uuid, p_kinds text[]) returns void
language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  select company_id into cid from public.gov_bodies where id = p_body;
  if cid is null then raise exception 'المجلس غير موجود' using errcode = '22023'; end if;
  perform public.require_role(cid, array['owner','admin']);
  if not coalesce(p_kinds, '{}') <@ array['month','quarter','half','year'] then raise exception 'اختيار غير صحيح' using errcode = '22023'; end if;
  insert into public.board_report_rules(company_id, body_id, kinds) values (cid, p_body, coalesce(p_kinds, '{}'))
  on conflict (body_id) do update set kinds = excluded.kinds, set_by = (select auth.uid()), set_at = now();
end $$;
revoke all on function public.board_reports_set(uuid, text[]) from public, anon;
grant execute on function public.board_reports_set(uuid, text[]) to authenticated;

-- the reports a body receives: the kinds the owner chose for it, from the snapshots kept when each periodic report was sent
create or replace function public.board_reports_core(p_body uuid, p_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when p_id is null then
    coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'kind', s.kind, 'from', s.from_date, 'to', s.to_date, 'at', s.created_at) order by s.to_date desc, s.kind)
      from (select s.* from public.report_snapshots s join public.board_report_rules br on br.company_id = s.company_id and br.body_id = p_body and s.kind = any(br.kinds)
             order by s.to_date desc limit 24) s), '[]')
  else (select jsonb_build_object('id', s.id, 'kind', s.kind, 'from', s.from_date, 'to', s.to_date, 'data', s.data)
          from public.report_snapshots s join public.board_report_rules br on br.company_id = s.company_id and br.body_id = p_body and s.kind = any(br.kinds) where s.id = p_id) end
$$;
revoke all on function public.board_reports_core(uuid, uuid) from public, anon, authenticated;

-- a member signed in to Waad (#/board), or the owner and the governance team checking what a body receives
create or replace function public.board_reports(p_body uuid, p_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare cid uuid;
begin
  select company_id into cid from public.gov_bodies where id = p_body;
  if cid is null or not (p_body in (select public.my_gov_bodies()) or cid in (select public.gov_cos()) or coalesce(public.has_role(cid, array['owner','admin']), false)) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  return public.board_reports_core(p_body, p_id);
end $$;
revoke all on function public.board_reports(uuid, uuid) from public, anon;
grant execute on function public.board_reports(uuid, uuid) to authenticated;

-- an outside member through his private portal link (0237)
create or replace function public.gov_portal_reports(p_token text, p_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m public.gov_members;
begin
  m := public.gov_member_by_token(p_token);
  return public.board_reports_core(m.body_id, p_id);
end $$;
revoke all on function public.gov_portal_reports(text, uuid) from public;
grant execute on function public.gov_portal_reports(text, uuid) to anon, authenticated;

-- a sent periodic report (month and longer) is kept: the board reads it, the owner can go back to exactly what was sent
create or replace function public.reports_mark(p_company uuid, p_kind text, p_from date, p_request uuid, p_ok boolean, p_recipient uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare t date;
begin
  if p_request is not null then update public.report_requests set status = case when p_ok then 'sent' else 'failed' end, sent_at = now() where id = p_request;
  elsif p_recipient is not null then
    if p_ok then update public.report_recipients set sent = sent || jsonb_build_object(p_kind, p_from::text) where id = p_recipient and company_id = p_company; end if;
  elsif p_ok then
    update public.companies set reports_sent = reports_sent || jsonb_build_object(p_kind, p_from::text) where id = p_company;
    if p_kind in ('month','quarter','half','year') and not exists(select 1 from public.report_snapshots where company_id = p_company and kind = p_kind and from_date = p_from) then
      t := (p_from + case p_kind when 'month' then interval '1 month' when 'quarter' then interval '3 months' when 'half' then interval '6 months' else interval '1 year' end - interval '1 day')::date;
      begin
        insert into public.report_snapshots(company_id, kind, from_date, to_date, data) values (p_company, p_kind, p_from, t, public.owner_report(p_company, p_kind, p_from, t))
        on conflict (company_id, kind, from_date) do nothing;
      exception when others then null;   -- keeping a copy never stops the mark
      end;
      perform set_config('waad.pr_sys', '', true);
    end if;
  end if;
end $$;
revoke all on function public.reports_mark(uuid, text, date, uuid, boolean, uuid) from public, anon, authenticated;
grant execute on function public.reports_mark(uuid, text, date, uuid, boolean, uuid) to service_role;

-- ================= targets the company sets for its attention indicators (they were fixed in the code: payroll 40% of revenue,
-- the largest customer 30%, turnover 10% — wrong for a services or contracting company) =================
alter table public.companies add column if not exists kpi_targets jsonb not null default '{}';
create or replace function public.kpi_targets_set(p_company uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare k text; v jsonb; clean jsonb := '{}';
begin
  perform public.require_role(p_company, array['owner','admin']);
  for k, v in select * from jsonb_each(coalesce(p, '{}')) loop
    if k not in ('payroll_ratio','top_customer','turnover','margin','gross_margin','dso','saudi','budget_var','net_sales_growth') then raise exception 'مؤشر غير معروف: %', k using errcode = '22023'; end if;
    if jsonb_typeof(v) = 'null' or v::text = '""' then continue; end if;
    if jsonb_typeof(v) <> 'number' or (v::text)::numeric < 0 or (v::text)::numeric > 1000 then raise exception 'قيمة غير صحيحة: %', k using errcode = '22023'; end if;
    clean := clean || jsonb_build_object(k, v);
  end loop;
  update public.companies set kpi_targets = clean where id = p_company;
end $$;
revoke all on function public.kpi_targets_set(uuid, jsonb) from public, anon;
grant execute on function public.kpi_targets_set(uuid, jsonb) to authenticated;

-- ================= home page: this month's sales and purchases before VAT, against last month (it showed every posted invoice since the
-- company started, VAT included). Invoker: the reader's own row rules apply, as home_figures (0295) =================
create or replace function public.home_month(p_company uuid) returns table(sales numeric, sales_prev numeric, purch numeric, purch_prev numeric, m_from date, prev_from date, prev_to date)
language plpgsql stable security invoker set search_path = public as $$
declare t date := public.riyadh_today(); a date := date_trunc('month', t)::date; pa date := (date_trunc('month', t) - interval '1 month')::date;
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  -- last month up to the same day, so «this month so far» compares like with like
  return query select
    (select coalesce(sum(s.subtotal), 0) from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and s.date between a and t),
    (select coalesce(sum(s.subtotal), 0) from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and s.date between pa and least(pa + (t - a), a - 1)),
    (select coalesce(sum(b.subtotal), 0) from public.purchase_bills b where b.company_id = p_company and b.status = 'posted' and b.date between a and t),
    (select coalesce(sum(b.subtotal), 0) from public.purchase_bills b where b.company_id = p_company and b.status = 'posted' and b.date between pa and least(pa + (t - a), a - 1)),
    a, pa, least(pa + (t - a), a - 1);
end $$;
revoke all on function public.home_month(uuid) from public, anon;
grant execute on function public.home_month(uuid) to authenticated;

-- ================= the Nitaqat weighted ratio for Rasheed and the dashboards (as on the Nitaqat screen, 0299) =================
create or replace function public.nit_now(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare x record; sc uuid[] := public.branch_scope(p_company);
begin
  if not (coalesce(public.has_role(p_company, array['owner','admin','hr']), false) or coalesce(public.fin_can(p_company, 'hr_emp'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select coalesce(sum(public.hr4_nit_w(e.is_saudi, e.basic + e.housing, e.nit_cat, public.hr4_nit_rule(c.nit_rules, public.riyadh_today()))), 0) w,
         coalesce(sum(public.hr4_nit_t(e.nit_cat, c.nit_rules)), 0) t, count(*) filter (where e.is_saudi) saudi, count(*) n into x
    from public.employees e join public.companies c on c.id = e.company_id
   where e.company_id = p_company and e.hire_date <= public.riyadh_today() and (e.end_date is null or e.end_date >= public.riyadh_today())
     and (e.is_saudi or c.nit_other_sponsor or coalesce(e.sponsorship, '') not in ('other', 'ajeer', 'family'))
     and (sc is null or coalesce(e.branch_id = any(sc), false));
  return jsonb_build_object('w', x.w, 't', x.t, 'pct', case when x.t > 0 then round(x.w / x.t * 100, 1) end, 'saudi', x.saudi, 'n', x.n, 'branches', sc is not null);
end $$;
revoke all on function public.nit_now(uuid) from public, anon;
grant execute on function public.nit_now(uuid) to authenticated;


-- ================= redefined from earlier migrations =================
drop function if exists public.company_analytics(uuid, date, date);
CREATE OR REPLACE FUNCTION public.company_analytics(p_company uuid, p_from date, p_to date, p_cmp text DEFAULT 'prev'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  r jsonb := jsonb_build_object('from', p_from, 'to', p_to);
  len int; pf date; pt date; cur record; prv record; me uuid := public.my_employee(p_company);
  exec boolean; fin boolean; hr boolean; ms date; hc_now int; hc_prev int; wh uuid[] := public.stock_wh_scope(p_company); sc uuid[] := case when auth.uid() is null then null else public.branch_scope(p_company) end;
  es uuid[]; bud record; vp record; vn record; mo boolean; nit record;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from then raise exception 'حدد الفترة'; end if;
  if p_to - p_from > 731 then raise exception 'الفترة لا تزيد على سنتين'; end if;
  len := p_to - p_from + 1; pt := p_from - 1; pf := pt - len + 1;
  -- whole calendar months (this month, a quarter, a year…) compare with the same number of whole months before:
  -- November 1–30 compares with October 1–31, not with October 2–31
  if extract(day from p_from) = 1 and p_to = (date_trunc('month', p_to) + interval '1 month - 1 day')::date then
    pf := (p_from - make_interval(months => ((extract(year from p_to) * 12 + extract(month from p_to)) - (extract(year from p_from) * 12 + extract(month from p_from)) + 1)::int))::date;
  end if;
  -- 0304: «the same period last year» instead of the period before (YoY, the CFO's comparison)
  if p_cmp = 'ly' then pf := (p_from - interval '1 year')::date; pt := (p_to - interval '1 year')::date; end if;
  r := r || jsonb_build_object('prev_from', pf, 'prev_to', pt, 'cmp', case when p_cmp = 'ly' then 'ly' else 'prev' end);
  -- 0304: a member limited to branches counts only the staff of his branches (one set, computed once)
  if sc is not null then es := array(select x.id from public.employees x where x.company_id = p_company and coalesce(x.branch_id = any(sc), false)); end if;
  exec := public.has_role(p_company, array['owner','admin']);
  fin := public.fin_can(p_company, 'reports');
  hr := public.has_role(p_company, array['owner','admin','hr']);

  -- ---------- executive ----------
  if exec or fin then
    select * into cur from public.an_pl(p_company, p_from, p_to);
    select * into prv from public.an_pl(p_company, pf, pt);
    select count(*) into hc_now from public.employees where company_id = p_company and (es is null or id = any(es)) and hire_date <= p_to and (end_date is null or end_date >= p_to);
    select coalesce(sum(b.months[g.i]) filter (where a.type = 'rev'), 0) rev, coalesce(sum(b.months[g.i]) filter (where a.type = 'exp'), 0) exp, count(*) n into bud
      from public.budgets b join public.accounts a on a.company_id = b.company_id and a.code = b.account_code cross join generate_series(1, 12) g(i)
     where b.company_id = p_company and b.cost_center_id is null and make_date(b.year, g.i, 1) between date_trunc('month', p_from)::date and p_to;
    r := r || jsonb_build_object('exec', jsonb_build_object(
      'budget', case when bud.n > 0 then jsonb_build_object('rev', bud.rev, 'exp', bud.exp, 'profit', bud.rev - bud.exp) end,
      'revenue', cur.revenue, 'revenue_prev', prv.revenue, 'expenses', cur.expenses, 'expenses_prev', prv.expenses,
      'profit', cur.revenue - cur.expenses, 'profit_prev', prv.revenue - prv.expenses,
      'margin', case when cur.revenue > 0 then round((cur.revenue - cur.expenses) / cur.revenue * 100, 1) end,
      'gross_margin', case when cur.revenue > 0 then round((cur.revenue - cur.cogs) / cur.revenue * 100, 1) end,
      'payroll', cur.payroll, 'payroll_prev', prv.payroll,
      'payroll_ratio', case when cur.revenue > 0 then round(cur.payroll / cur.revenue * 100, 1) end,
      'cash', public.an_balance(p_company, array['1110','1120'], p_to), 'cash_prev', public.an_balance(p_company, array['1110','1120'], pt),
      'ar', public.an_balance(p_company, array['1200'], p_to), 'ap', -public.an_balance(p_company, array['2100'], p_to),
      'inventory', public.an_balance(p_company, array['1300'], p_to),
      'headcount', hc_now, 'rev_per_emp', case when hc_now > 0 then round(cur.revenue / hc_now, 2) end,
      'months', coalesce((select jsonb_agg(jsonb_build_object('m', to_char(m, 'YYYY-MM'), 'revenue', p.revenue, 'expenses', p.expenses, 'profit', p.revenue - p.expenses) order by m)
          from generate_series(date_trunc('month', p_from), date_trunc('month', p_to), interval '1 month') m
          cross join lateral public.an_pl(p_company, greatest(m::date, p_from), least((m + interval '1 month - 1 day')::date, p_to)) p), '[]')));
  end if;

  -- ---------- finance ----------
  if fin then
    -- 0304: the VAT return of the last ended period (its net and its due date) and the current period so far (vat_period_of, 0211)
    mo := coalesce((select vat_period = 'monthly' from public.companies where id = p_company), false);
    select * into vp from public.vat_period_of((select q.period_start - 1 from public.vat_period_of(public.riyadh_today(), mo) q), mo);
    select * into vn from public.vat_period_of(public.riyadh_today(), mo);
    r := jsonb_set(r, '{exec}', coalesce(r->'exec', '{}') || jsonb_build_object(
      'vat_due', (select jsonb_build_object('from', vp.period_start, 'to', vp.period_end, 'due', vp.due,
                  'net', coalesce(sum(l.credit - l.debit) filter (where l.account_code = '2200'), 0) - coalesce(sum(l.debit - l.credit) filter (where l.account_code = '1400'), 0))
         from public.jl_rows(p_company) l join public.journal_entries j on j.id = l.entry_id where l.company_id = p_company and l.account_code in ('2200','1400') and j.date between vp.period_start and vp.period_end),
      'vat_cur', (select jsonb_build_object('from', vn.period_start, 'to', vn.period_end, 'due', vn.due,
                  'net', coalesce(sum(l.credit - l.debit) filter (where l.account_code = '2200'), 0) - coalesce(sum(l.debit - l.credit) filter (where l.account_code = '1400'), 0))
         from public.jl_rows(p_company) l join public.journal_entries j on j.id = l.entry_id where l.company_id = p_company and l.account_code in ('2200','1400') and j.date between vn.period_start and public.riyadh_today())));
    r := r || jsonb_build_object('finance', jsonb_build_object(
      'expense_accounts', coalesce((select jsonb_agg(jsonb_build_object('code', code, 'name', name, 'name_en', name_en, 'amount', amt) order by amt desc) from (
          select a.code, a.name, a.name_en, sum(l.debit - l.credit) amt from public.jl_rows(p_company) l join public.journal_entries j on j.id = l.entry_id
            join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
           where l.company_id = p_company and a.type = 'exp' and j.date between p_from and p_to and not (j.source = 'closing' or (j.source = 'reversal' and exists(select 1 from public.journal_entries o_cl where o_cl.id = j.reverses and o_cl.source = 'closing'))) group by 1, 2, 3 having sum(l.debit - l.credit) <> 0) q), '[]'),
      'cash_flow', coalesce((select jsonb_agg(jsonb_build_object('m', m, 'in', i, 'out', o) order by m) from (
          select to_char(j.date, 'YYYY-MM') m, sum(l.debit) i, sum(l.credit) o from public.jl_rows(p_company) l join public.journal_entries j on j.id = l.entry_id
           where l.company_id = p_company and l.account_code in ('1110','1120') and j.date between p_from and p_to group by 1) q), '[]'),
      'ar_aging', (select jsonb_build_object('cur', coalesce(sum(o) filter (where age <= 0), 0), 'd30', coalesce(sum(o) filter (where age between 1 and 30), 0), 'd60', coalesce(sum(o) filter (where age between 31 and 60), 0),
                    'd90', coalesce(sum(o) filter (where age between 61 and 90), 0), 'over', coalesce(sum(o) filter (where age > 90), 0))
          from (select greatest(0, s.total - coalesce((select sum(pp.amount) from public.payments pp where pp.invoice_id = s.id), 0) - coalesce((select sum(cn.total) from public.credit_notes cn where cn.doc_id = s.id), 0)) o, p_to - s.due_date age from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and s.date <= p_to and (sc is null or coalesce(s.branch_id = any(sc), false))) q where o > 0),
      'ap_aging', (select jsonb_build_object('cur', coalesce(sum(o) filter (where age <= 0), 0), 'd30', coalesce(sum(o) filter (where age between 1 and 30), 0), 'd60', coalesce(sum(o) filter (where age between 31 and 60), 0),
                    'd90', coalesce(sum(o) filter (where age between 61 and 90), 0), 'over', coalesce(sum(o) filter (where age > 90), 0))
          from (select greatest(0, b.total - coalesce((select sum(pp.amount) from public.payments pp where pp.bill_id = b.id), 0) - coalesce((select sum(cn.total) from public.credit_notes cn where cn.doc_id = b.id), 0)) o, p_to - b.due_date age from public.purchase_bills b where b.company_id = p_company and b.status = 'posted' and b.date <= p_to and (sc is null or coalesce(b.branch_id = any(sc), false))) q where o > 0),
      'vat', (select jsonb_build_object('output', coalesce(sum(l.credit - l.debit) filter (where l.account_code = '2200'), 0), 'input', coalesce(sum(l.debit - l.credit) filter (where l.account_code = '1400'), 0))
          from public.jl_rows(p_company) l join public.journal_entries j on j.id = l.entry_id where l.company_id = p_company and j.date between p_from and p_to)));
  end if;

  -- ---------- sales ----------
  if public.dept_can(p_company, 'sales') then
    r := r || jsonb_build_object('sales', jsonb_build_object(
      'total', (select coalesce(sum(subtotal), 0) from public.sales_invoices where company_id = p_company and status = 'posted' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))),
      'total_prev', (select coalesce(sum(subtotal), 0) from public.sales_invoices where company_id = p_company and status = 'posted' and date between pf and pt and (sc is null or coalesce(branch_id = any(sc), false))),
      'count', (select count(*) from public.sales_invoices where company_id = p_company and status = 'posted' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))),
      'returns', (select coalesce(sum(subtotal), 0) from public.credit_notes where company_id = p_company and kind = 'sales' and date between p_from and p_to
                   and (sc is null or doc_id in (select x.id from public.sales_invoices x where x.company_id = p_company and coalesce(x.branch_id = any(sc), false)))),
      'returns_prev', (select coalesce(sum(subtotal), 0) from public.credit_notes where company_id = p_company and kind = 'sales' and date between pf and pt
                   and (sc is null or doc_id in (select x.id from public.sales_invoices x where x.company_id = p_company and coalesce(x.branch_id = any(sc), false)))),
      'cost', (select coalesce(sum(l.cost), 0) from public.sales_invoice_lines l join public.sales_invoices s on s.id = l.invoice_id
                 where s.company_id = p_company and s.status = 'posted' and s.date between p_from and p_to and (sc is null or coalesce(s.branch_id = any(sc), false))),
      'collected', (select coalesce(sum(amount), 0) from public.payments where company_id = p_company and direction = 'in' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))),
      'months', coalesce((select jsonb_agg(jsonb_build_object('m', m, 'total', t, 'n', n) order by m) from (select to_char(date, 'YYYY-MM') m, sum(subtotal) t, count(*) n
          from public.sales_invoices where company_id = p_company and status = 'posted' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false)) group by 1) q), '[]'),
      'customers', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'name_en', p.name_en, 'total', q.t, 'n', q.n, 'cost', q.c) order by q.t desc) from (
          select party_id, sum(subtotal) t, count(*) n, sum((select coalesce(sum(l.cost), 0) from public.sales_invoice_lines l where l.invoice_id = sales_invoices.id)) c from public.sales_invoices where company_id = p_company and status = 'posted' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))
           group by 1 order by 2 desc limit 10) q join public.parties p on p.id = q.party_id), '[]'),
      'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'name', i.name, 'name_en', i.name_en, 'qty', q.qty, 'total', q.t, 'cost', q.c) order by q.t desc) from (
          select l.item_id, sum(l.qty) qty, sum(l.amount) t, sum(l.cost) c from public.sales_invoice_lines l join public.sales_invoices s on s.id = l.invoice_id
           where s.company_id = p_company and s.status = 'posted' and s.date between p_from and p_to and (sc is null or coalesce(s.branch_id = any(sc), false)) group by 1 order by 3 desc limit 10) q join public.items i on i.id = q.item_id), '[]')));
    -- 0304: the lowest margins (items sold below or near cost), for the gross-margin table
    r := jsonb_set(r, '{sales,low_margin}', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'name', i.name, 'name_en', i.name_en, 'total', q.t, 'cost', q.c) order by (q.t - q.c) / nullif(q.t, 0)) from (
        select l.item_id, sum(l.amount) t, sum(l.cost) c from public.sales_invoice_lines l join public.sales_invoices s on s.id = l.invoice_id
         where s.company_id = p_company and s.status = 'posted' and s.date between p_from and p_to and (sc is null or coalesce(s.branch_id = any(sc), false))
         group by 1 having sum(l.amount) > 0 and sum(l.cost) > 0 order by (sum(l.amount) - sum(l.cost)) / sum(l.amount) limit 10) q join public.items i on i.id = q.item_id), '[]'));
  end if;

  -- ---------- purchasing and stock ----------
  if public.dept_can(p_company, 'purch') or public.dept_can(p_company, 'stock') then
    r := r || jsonb_build_object('supply', jsonb_build_object(
      'purchases', (select coalesce(sum(subtotal), 0) from public.purchase_bills where company_id = p_company and status = 'posted' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))),
      'purchases_prev', (select coalesce(sum(subtotal), 0) from public.purchase_bills where company_id = p_company and status = 'posted' and date between pf and pt and (sc is null or coalesce(branch_id = any(sc), false))),
      'paid', (select coalesce(sum(amount), 0) from public.payments where company_id = p_company and direction = 'out' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))),
      'months', coalesce((select jsonb_agg(jsonb_build_object('m', m, 'total', t) order by m) from (select to_char(date, 'YYYY-MM') m, sum(subtotal) t
          from public.purchase_bills where company_id = p_company and status = 'posted' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false)) group by 1) q), '[]'),
      'suppliers', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'name_en', p.name_en, 'total', q.t, 'n', q.n) order by q.t desc) from (
          select party_id, sum(subtotal) t, count(*) n from public.purchase_bills where company_id = p_company and status = 'posted' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))
           group by 1 order by 2 desc limit 10) q join public.parties p on p.id = q.party_id), '[]'),
      'stock_value', (select coalesce(sum(m.value), 0) from public.stock_moves m where m.company_id = p_company and m.date <= p_to and (wh is null or coalesce(m.warehouse_id = any(wh), false))),
      'low_stock', coalesce((select jsonb_agg(jsonb_build_object('code', i.code, 'name', i.name, 'name_en', i.name_en, 'qty', q.qty, 'reorder', i.reorder_level) order by q.qty) from public.items i
          cross join lateral (select coalesce(sum(m.qty), 0) qty from public.stock_moves m where m.item_id = i.id and (wh is null or coalesce(m.warehouse_id = any(wh), false))) q
         where i.company_id = p_company and i.type = 'stock' and i.reorder_level > 0 and q.qty <= i.reorder_level), '[]'),
      'slow', coalesce((select jsonb_agg(jsonb_build_object('code', i.code, 'name', i.name, 'name_en', i.name_en, 'qty', q.qty, 'value', q.v) order by q.v desc) from public.items i
          cross join lateral (select coalesce(sum(m.qty), 0) qty, coalesce(sum(m.value), 0) v from public.stock_moves m where m.item_id = i.id and (wh is null or coalesce(m.warehouse_id = any(wh), false))) q
         where i.company_id = p_company and i.type = 'stock' and q.qty > 0
           and not exists(select 1 from public.stock_moves m where m.item_id = i.id and (wh is null or coalesce(m.warehouse_id = any(wh), false)) and m.source = 'sale' and m.date between p_from and p_to)), '[]')));
  end if;

  -- ---------- HR ----------
  if hr or exec then
    select coalesce(sum(public.hr4_nit_w(e.is_saudi, e.basic + e.housing, e.nit_cat, public.hr4_nit_rule(c.nit_rules, p_to))), 0) w, coalesce(sum(public.hr4_nit_t(e.nit_cat, c.nit_rules)), 0) t into nit
      from public.employees e join public.companies c on c.id = e.company_id
     where e.company_id = p_company and (es is null or e.id = any(es)) and e.hire_date <= p_to and (e.end_date is null or e.end_date >= p_to)
       and (e.is_saudi or c.nit_other_sponsor or coalesce(e.sponsorship, '') not in ('other', 'ajeer', 'family'));
    select count(*) into hc_prev from public.employees where company_id = p_company and (es is null or id = any(es)) and hire_date <= pt and (end_date is null or end_date >= pt);
    select count(*) into hc_now from public.employees where company_id = p_company and (es is null or id = any(es)) and hire_date <= p_to and (end_date is null or end_date >= p_to);
    r := r || jsonb_build_object('hr', jsonb_build_object(
      'headcount', hc_now, 'headcount_start', hc_prev,
      'joiners', (select count(*) from public.employees where company_id = p_company and (es is null or id = any(es)) and hire_date between p_from and p_to),
      'leavers', (select count(*) from public.employees where company_id = p_company and (es is null or id = any(es)) and end_date between p_from and p_to),
      'leavers_by_reason', coalesce((select jsonb_object_agg(coalesce(end_reason, 'other'), n) from (select end_reason, count(*) n from public.employees
          where company_id = p_company and end_date between p_from and p_to group by 1) q), '{}'),
      'turnover', case when hc_now + hc_prev > 0 then round((select count(*) from public.employees where company_id = p_company and (es is null or id = any(es)) and end_date between p_from and p_to)::numeric
          / ((hc_now + hc_prev) / 2.0) * 100, 1) else 0 end,
      'saudi', (select count(*) from public.employees where company_id = p_company and (es is null or id = any(es)) and is_saudi and hire_date <= p_to and (end_date is null or end_date >= p_to)),
      'nit_w', nit.w, 'nit_t', nit.t, 'nit_pct', case when nit.t > 0 then round(nit.w / nit.t * 100, 1) end,
      'female', (select count(*) from public.employees where company_id = p_company and (es is null or id = any(es)) and gender = 'f' and hire_date <= p_to and (end_date is null or end_date >= p_to)),
      'tenure', (select round(avg((p_to - hire_date) / 365.0), 1) from public.employees where company_id = p_company and (es is null or id = any(es)) and hire_date <= p_to and (end_date is null or end_date >= p_to)),
      'leave_days', coalesce((select jsonb_object_agg(sub, d) from (select q.sub, sum(greatest(0, least(q.to_date, p_to) - greatest(q.from_date, p_from) + 1)) d from public.requests q
          where q.company_id = p_company and (es is null or q.employee_id = any(es)) and q.kind = 'leave' and q.status = 'approved' and q.from_date <= p_to and q.to_date >= p_from group by 1) q), '{}'),
      'absent_days', (select coalesce(sum(l.att_absent_days + l.absence_days), 0) from public.payroll_lines l join public.payroll_runs pr on pr.id = l.run_id
          where pr.company_id = p_company and (es is null or l.employee_id = any(es)) and make_date(pr.year, pr.month, 1) between date_trunc('month', p_from) and p_to),
      'late_hours', (select round(coalesce(sum(late_min), 0) / 60.0, 1) from public.attendance where company_id = p_company and (es is null or employee_id = any(es)) and day between p_from and p_to),
      'ot_hours', (select round(coalesce(sum(ot_min), 0) / 60.0, 1) from public.attendance where company_id = p_company and (es is null or employee_id = any(es)) and day between p_from and p_to)
          + (select coalesce(sum(l.overtime_hours), 0) from public.payroll_lines l join public.payroll_runs pr on pr.id = l.run_id
              where pr.company_id = p_company and (es is null or l.employee_id = any(es)) and make_date(pr.year, pr.month, 1) between date_trunc('month', p_from) and p_to),
      'payroll', (select jsonb_build_object('gross', coalesce(sum(l.gross + l.arrears + l.overtime + l.bonus), 0), 'net', coalesce(sum(l.net), 0),
                    'employer_gosi', coalesce(sum(l.employer_gosi), 0), 'overtime', coalesce(sum(l.overtime), 0), 'deductions', coalesce(sum(l.gross + l.arrears + l.overtime + l.bonus - l.net), 0))
          from public.payroll_lines l join public.payroll_runs pr on pr.id = l.run_id
         where pr.company_id = p_company and (es is null or l.employee_id = any(es)) and make_date(pr.year, pr.month, 1) between date_trunc('month', p_from) and p_to)));
    -- departments
    r := r || jsonb_build_object('departments', coalesce((select jsonb_agg(x order by x->>'name') from (
      select jsonb_build_object('name', coalesce(d.name, '—'), 'name_en', d.name_en,
        'headcount', count(*) filter (where e.hire_date <= p_to and (e.end_date is null or e.end_date >= p_to)),
        'saudi', count(*) filter (where e.is_saudi and e.hire_date <= p_to and (e.end_date is null or e.end_date >= p_to)),
        'leavers', count(*) filter (where e.end_date between p_from and p_to),
        'avg_wage', round(avg(e.basic + e.housing + e.transport) filter (where e.hire_date <= p_to and (e.end_date is null or e.end_date >= p_to)), 2),
        'cost', coalesce(sum((select sum(l.gross + l.arrears + l.overtime + l.bonus + l.employer_gosi) from public.payroll_lines l join public.payroll_runs pr on pr.id = l.run_id
              where l.employee_id = e.id and make_date(pr.year, pr.month, 1) between date_trunc('month', p_from) and p_to)), 0),
        'absent_days', coalesce(sum((select sum(l.att_absent_days + l.absence_days) from public.payroll_lines l join public.payroll_runs pr on pr.id = l.run_id
              where l.employee_id = e.id and make_date(pr.year, pr.month, 1) between date_trunc('month', p_from) and p_to)), 0),
        'late_hours', round(coalesce(sum((select sum(a.late_min) from public.attendance a where a.employee_id = e.id and a.day between p_from and p_to)), 0) / 60.0, 1),
        'ot_hours', round(coalesce(sum((select sum(a.ot_min) from public.attendance a where a.employee_id = e.id and a.day between p_from and p_to)), 0) / 60.0, 1),
        'leave_days', coalesce(sum((select sum(greatest(0, least(q.to_date, p_to) - greatest(q.from_date, p_from) + 1)) from public.requests q
              where q.employee_id = e.id and q.kind = 'leave' and q.status = 'approved' and q.from_date <= p_to and q.to_date >= p_from)), 0)) x
      from public.employees e left join public.departments d on d.id = e.department_id
     where e.company_id = p_company and (es is null or e.id = any(es)) and e.hire_date <= p_to and (e.end_date is null or e.end_date >= p_from)
     group by d.id, d.name, d.name_en) q), '[]'));
  end if;

  -- ---------- a manager's own team ----------
  if me is not null and exists(select 1 from public.employees where company_id = p_company and (es is null or id = any(es)) and manager_id = me) then
    r := r || jsonb_build_object('team', coalesce((select jsonb_agg(jsonb_build_object('name', e.full_name, 'name_en', e.full_name_en,
        'present', (select count(*) from public.attendance a where a.employee_id = e.id and a.day between p_from and p_to),
        'late_hours', (select round(coalesce(sum(a.late_min), 0) / 60.0, 1) from public.attendance a where a.employee_id = e.id and a.day between p_from and p_to),
        'ot_hours', (select round(coalesce(sum(a.ot_min), 0) / 60.0, 1) from public.attendance a where a.employee_id = e.id and a.day between p_from and p_to),
        'leave_days', (select coalesce(sum(greatest(0, least(q.to_date, p_to) - greatest(q.from_date, p_from) + 1)), 0) from public.requests q
            where q.employee_id = e.id and q.kind = 'leave' and q.status = 'approved' and q.from_date <= p_to and q.to_date >= p_from),
        'pending', (select count(*) from public.requests q where q.employee_id = e.id and q.status = 'pending')) order by e.full_name)
      from public.employees e where e.company_id = p_company and e.manager_id = me and (e.end_date is null or e.end_date >= p_from)), '[]'));
  end if;
  return r;
end $function$;
revoke all on function public.company_analytics(uuid, date, date, text) from public, anon;
grant execute on function public.company_analytics(uuid, date, date, text) to authenticated;

CREATE OR REPLACE FUNCTION public.owner_report(p_company uuid, p_kind text, p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare a date := p_from; b date := p_to + 1; pa date; t date := public.riyadh_today(); r jsonb := '{}'; m0 date := date_trunc('month', t)::date;
        st interval; nn int; s0 date; sk text; la date; lb date; ly boolean;
begin
  if p_kind not in ('week','month','quarter','half','year','custom') or p_from is null or p_to is null or p_to < p_from or p_to - p_from > 1100 then raise exception 'فترة غير صحيحة' using errcode = '22023'; end if;
  perform set_config('waad.pr_sys', 'on', true);
  -- the previous period of the same length, and the trend: periods of the same kind going back
  st := case p_kind when 'week' then interval '7 days' when 'month' then interval '1 month' when 'quarter' then interval '3 months' when 'half' then interval '6 months' when 'year' then interval '1 year' end;
  pa := case when st is null then a - (b - a) else (a - st)::date end;
  sk := case when p_kind <> 'custom' then p_kind when b - a > 62 then 'month' else 'week' end;
  nn := case sk when 'week' then 8 when 'month' then 12 when 'quarter' then 8 when 'half' then 6 else 5 end;
  st := case sk when 'week' then interval '7 days' when 'month' then interval '1 month' when 'quarter' then interval '3 months' when 'half' then interval '6 months' else interval '1 year' end;
  s0 := case when p_kind = 'custom' then (date_trunc(case sk when 'week' then 'week' else 'month' end, p_to) - st * (nn - 1))::date else (a - st * (nn - 1))::date end;
  -- 0304: last year's figures for the finance, purchasing and project sections too (they were dropped when «last year» was chosen)
  ly := p_kind in ('month','quarter','half','year') or (p_kind = 'custom' and b - a > 27); la := (a - interval '1 year')::date; lb := (b - interval '1 year')::date;
  r := jsonb_build_object('kind', p_kind, 'step', sk, 'cur', public.period_stats(p_company, a, b), 'prev', public.period_stats(p_company, pa, a),
    'ly', case when p_kind in ('month','quarter','half','year') or (p_kind = 'custom' and b - a > 27) then public.period_stats(p_company, (a - interval '1 year')::date, (b - interval '1 year')::date) end,
    'modules', to_jsonb(array(select x from unnest(array['hr','finance','sales','purch','stock','proj']) x where public.module_on(p_company, x))));
  if public.module_on(p_company, 'finance') then
    r := r || jsonb_build_object('fin', jsonb_build_object(
      'rev', (select coalesce(sum(l.credit - l.debit), 0) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'rev' and e.source <> 'closing' and e.date >= a and e.date < b),
      'exp', (select coalesce(sum(l.debit - l.credit), 0) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'exp' and e.source <> 'closing' and e.date >= a and e.date < b),
      'rev_prev', (select coalesce(sum(l.credit - l.debit), 0) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'rev' and e.source <> 'closing' and e.date >= pa and e.date < a),
      'exp_prev', (select coalesce(sum(l.debit - l.credit), 0) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'exp' and e.source <> 'closing' and e.date >= pa and e.date < a),
      'rev_ly', case when ly then (select coalesce(sum(l.credit - l.debit), 0) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'rev' and e.source <> 'closing' and e.date >= la and e.date < lb) end,
      'exp_ly', case when ly then (select coalesce(sum(l.debit - l.credit), 0) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'exp' and e.source <> 'closing' and e.date >= la and e.date < lb) end,
      -- 0304: the company-level budget of the whole months in the period, against the actual (the monthly pack)
      'budget', (select case when count(*) > 0 then jsonb_build_object('rev', coalesce(sum(bu.months[g.i]) filter (where ac.type = 'rev'), 0), 'exp', coalesce(sum(bu.months[g.i]) filter (where ac.type = 'exp'), 0)) end
                   from public.budgets bu join public.accounts ac on ac.company_id = bu.company_id and ac.code = bu.account_code cross join generate_series(1, 12) g(i)
                  where bu.company_id = p_company and bu.cost_center_id is null and nullif(current_setting('waad.rb', true), '') is null
                    and make_date(bu.year, g.i, 1) >= date_trunc('month', a)::date and make_date(bu.year, g.i, 1) < b),
      'receivable', (select coalesce(sum(s.total - public.paid_on(s.id)), 0) from public.sales_invoices s where public.rb_ok(s.branch_id) and s.company_id = p_company and s.status = 'posted' and s.total - public.paid_on(s.id) > 0.005),
      'payable_7', (select coalesce(sum(x.total - public.paid_on(x.id)), 0) from public.purchase_bills x where public.rb_ok(x.branch_id) and x.company_id = p_company and x.status = 'posted' and x.due_date < t + 7 and x.total - public.paid_on(x.id) > 0.005),
      'top_expense', (select jsonb_build_object('name', ac.name, 'amount', sum(l.debit - l.credit)) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'exp' and e.source <> 'closing' and e.date >= a and e.date < b group by ac.name order by sum(l.debit - l.credit) desc limit 1),
      'low_week', (select (public.pr_cashflow(p_company, 13)->>'first_low_week')::int)));
  end if;
  if public.module_on(p_company, 'sales') then
    r := r || jsonb_build_object('sales', jsonb_build_object(
      'top_customer', (select jsonb_build_object('name', p.name, 'amount', sum(s.total)) from public.sales_invoices s join public.parties p on p.id = s.party_id
                        where s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= a and s.date < b and p.name <> 'عميل نقدي' group by p.name order by sum(s.total) desc limit 1),
      'top_item', (select jsonb_build_object('name', i.name, 'qty', sum(l.qty), 'amount', sum(l.amount)) from public.sales_invoice_lines l join public.sales_invoices s on s.id = l.invoice_id join public.items i on i.id = l.item_id
                    where s.company_id = p_company and s.status = 'posted' and s.date >= a and s.date < b group by i.name order by sum(l.amount) desc limit 1),
      'new_customers', (select count(*) from public.parties where company_id = p_company and kind = 'customer' and created_at >= a and created_at < b),
      'quotes', (select count(*) from public.sales_orders where company_id = p_company and kind = 'quote' and date >= a and date < b),
      'quotes_won', (select count(*) from public.sales_orders where company_id = p_company and kind = 'quote' and status in ('accepted','converted') and date >= a and date < b),
      'pipeline', (select coalesce(sum(value), 0) from public.crm_leads where company_id = p_company and stage not in ('won','lost')),
      'leads_new', (select count(*) from public.crm_leads where company_id = p_company and created_at >= a and created_at < b),
      'stopped', (select count(*) from public.pr_buying(p_company) x where x.risk = 'high')));
  end if;
  if public.module_on(p_company, 'stock') or public.module_on(p_company, 'purch') then
    r := r || jsonb_build_object('stock', jsonb_build_object(
      'purchases', (select coalesce(sum(x.total), 0) from public.purchase_bills x where public.rb_ok(x.branch_id) and x.company_id = p_company and x.status = 'posted' and x.date >= a and x.date < b),
      'purchases_prev', (select coalesce(sum(x.total), 0) from public.purchase_bills x where public.rb_ok(x.branch_id) and x.company_id = p_company and x.status = 'posted' and x.date >= pa and x.date < a),
      'purchases_ly', case when ly then (select coalesce(sum(x.total), 0) from public.purchase_bills x where public.rb_ok(x.branch_id) and x.company_id = p_company and x.status = 'posted' and x.date >= la and x.date < lb) end,
      'running_out', (select coalesce(jsonb_agg(jsonb_build_object('name', s.name, 'days', s.days_left) order by s.days_left), '[]') from (select * from public.pr_stock(p_company) x where x.days_left is not null and x.days_left <= 14 limit 5) s),
      'running_out_n', (select count(*) from public.pr_stock(p_company) x where x.days_left is not null and x.days_left <= 14),
      'slow_value', (select coalesce(sum(x.value), 0) from public.pr_stock(p_company) x where x.slow),
      'stock_value', (select coalesce(sum(x.value), 0) from public.pr_stock(p_company) x),
      'late_po', (select count(*) from public.purchase_orders o where o.company_id = p_company and o.status = 'open' and o.expected_date < t
                    and not exists(select 1 from public.goods_receipts g where g.order_id = o.id and g.status = 'posted'))));
  end if;
  if public.module_on(p_company, 'hr') then
    r := r || jsonb_build_object('hr', jsonb_build_object(
      -- 0304: the Nitaqat weighted ratio (as on the Nitaqat screen), and the branch filter on staff figures
      'nit_pct', (select case when sum(public.hr4_nit_t(e.nit_cat, c.nit_rules)) > 0 then round(sum(public.hr4_nit_w(e.is_saudi, e.basic + e.housing, e.nit_cat, public.hr4_nit_rule(c.nit_rules, t))) / sum(public.hr4_nit_t(e.nit_cat, c.nit_rules)) * 100, 1) end
                    from public.employees e join public.companies c on c.id = e.company_id where e.company_id = p_company and public.rd_ok(e.id) and public.rb_ok(e.branch_id)
                     and e.hire_date <= t and (e.end_date is null or e.end_date >= t) and (e.is_saudi or c.nit_other_sponsor or coalesce(e.sponsorship, '') not in ('other', 'ajeer', 'family'))),
      'staff', (select count(*) from public.employees where public.rd_ok(id) and public.rb_ok(branch_id) and company_id = p_company and (end_date is null or end_date >= t)),
      'saudi', (select count(*) from public.employees where public.rd_ok(id) and public.rb_ok(branch_id) and company_id = p_company and is_saudi and (end_date is null or end_date >= t)),
      'absent_prev_month', (select coalesce(sum(pl.absence_days), 0) from public.payroll_lines pl join public.payroll_runs pr on pr.id = pl.run_id
                             where pr.company_id = p_company and make_date(pr.year, pr.month, 1) = (m0 - interval '1 month')::date),
      'payroll', (select jsonb_build_object('status', pr.status, 'net', (select sum(net) from public.payroll_lines where run_id = pr.id)) from public.payroll_runs pr
                   where pr.company_id = p_company and pr.year = extract(year from t) and pr.month = extract(month from t)),
      'attrition_high', (select count(*) from public.pr_attrition(p_company) x where x.score >= 50),
      'openings', (select count(*) from public.job_openings where company_id = p_company and status = 'open'),
      'probation_ending', (select count(*) from public.employees e where e.company_id = p_company and e.end_date is null and e.probation_end between t and t + 30),
      'expat', public.expat_digest(p_company)));   -- defined in 0169
  end if;
  if public.module_on(p_company, 'proj') then
    r := r || jsonb_build_object('proj', jsonb_build_object(
      'active', (select count(*) from public.projects where company_id = p_company and status = 'active'),
      'late', (select count(*) from public.pr_projects(p_company) x where coalesce(x.late_days, 0) > 0),
      'over', (select count(*) from public.pr_projects(p_company) x where coalesce(x.over_pct, 0) > 0),
      'hours', (select coalesce(sum(hours), 0) from public.timesheets where company_id = p_company and work_date >= a and work_date < b),
      'hours_prev', (select coalesce(sum(hours), 0) from public.timesheets where company_id = p_company and work_date >= pa and work_date < a),
      'hours_ly', case when ly then (select coalesce(sum(hours), 0) from public.timesheets where company_id = p_company and work_date >= la and work_date < lb) end));
  end if;
  -- dashboard data: eight weeks of trends, receivables by age, the week's top lists, staff by department
  r := r || jsonb_build_object('series', (select jsonb_agg(jsonb_build_object('w', w,
      'sales', (select coalesce(sum(s.total), 0) from public.sales_invoices s where public.rb_ok(s.branch_id) and s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= w and s.date < we),
      'collected', (select coalesce(sum(amount), 0) from public.payments where public.rb_ok(branch_id) and company_id = p_company and direction = 'in' and date >= w and date < we),
      'paid_out', (select coalesce(sum(amount), 0) from public.payments where public.rb_ok(branch_id) and company_id = p_company and direction = 'out' and date >= w and date < we),
      'rev', (select coalesce(sum(l.credit - l.debit), 0) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'rev' and e.source <> 'closing' and e.date >= w and e.date < we),
      'exp', (select coalesce(sum(l.debit - l.credit), 0) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
               where l.company_id = p_company and ac.type = 'exp' and e.source <> 'closing' and e.date >= w and e.date < we),
      'purchases', (select coalesce(sum(x.total), 0) from public.purchase_bills x where public.rb_ok(x.branch_id) and x.company_id = p_company and x.status = 'posted' and x.date >= w and x.date < we),
      'present', (select count(*) from public.attendance where public.rd_ok(employee_id) and company_id = p_company and day >= w and day < we and check_in is not null),
      'late', (select count(*) from public.attendance where public.rd_ok(employee_id) and company_id = p_company and day >= w and day < we and late_min > 0),
      'hours', (select coalesce(sum(hours), 0) from public.timesheets where company_id = p_company and work_date >= w and work_date < we)) order by w)
      from (select (s0 + st * k)::date w, (s0 + st * (k + 1))::date we from generate_series(0, nn - 1) k) ws),
    'aging', (select jsonb_build_object('current', coalesce(sum(rem) filter (where dd <= 0), 0), 'd30', coalesce(sum(rem) filter (where dd between 1 and 30), 0),
                 'd60', coalesce(sum(rem) filter (where dd between 31 and 60), 0), 'd90', coalesce(sum(rem) filter (where dd between 61 and 90), 0), 'over90', coalesce(sum(rem) filter (where dd > 90), 0))
              from (select s.total - public.paid_on(s.id) rem, t - s.due_date dd from public.sales_invoices s where public.rb_ok(s.branch_id) and s.company_id = p_company and s.status = 'posted' and s.total - public.paid_on(s.id) > 0.005) q),
    'top_customers', (select coalesce(jsonb_agg(x), '[]') from (select p.name, sum(s.total) amount from public.sales_invoices s join public.parties p on p.id = s.party_id
                        where public.rb_ok(s.branch_id) and s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.date >= a and s.date < b group by p.name order by 2 desc limit 5) x),
    'top_items', (select coalesce(jsonb_agg(x), '[]') from (select i.name, sum(l.qty) qty, sum(l.amount) amount from public.sales_invoice_lines l join public.sales_invoices s on s.id = l.invoice_id join public.items i on i.id = l.item_id
                    where public.rb_ok(s.branch_id) and s.company_id = p_company and s.status = 'posted' and s.date >= a and s.date < b group by i.name order by 3 desc limit 5) x),
    'expenses', (select coalesce(jsonb_agg(x), '[]') from (select ac.name, sum(l.debit - l.credit) amount from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
                   where l.company_id = p_company and ac.type = 'exp' and e.source <> 'closing' and e.date >= a and e.date < b group by ac.name having sum(l.debit - l.credit) > 0 order by 2 desc limit 6) x),
    'pipeline_stages', (select coalesce(jsonb_agg(x), '[]') from (select stage, count(*) n, coalesce(sum(value), 0) amount from public.crm_leads where company_id = p_company and stage not in ('won','lost') group by stage) x),
    'depts', (select coalesce(jsonb_agg(x), '[]') from (select coalesce(d.name, 'بدون قسم') name, count(*) n, count(*) filter (where e.is_saudi) saudi from public.employees e left join public.departments d on d.id = e.department_id
                where e.company_id = p_company and public.rd_ok(e.id) and public.rb_ok(e.branch_id) and (e.end_date is null or e.end_date >= t) group by 1 order by 2 desc limit 8) x),
    'projects', (select coalesce(jsonb_agg(x), '[]') from (select pr.name, (public.project_progress(pr.id)->>'actual')::numeric actual, (public.project_progress(pr.id)->>'planned')::numeric planned
                   from public.projects pr where pr.company_id = p_company and pr.status = 'active' order by pr.due_date nulls last limit 6) x));
  r := r || jsonb_build_object('x', public.owner_report_x(p_company, a, b), 'd', public.owner_report_d(p_company, a, b, pa));   -- attention items, extra figures, detail tables
  return r || jsonb_build_object('alerts', public.predict_digest(p_company));
end $function$;

CREATE OR REPLACE FUNCTION public.pr_year_end(p_company uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d date := public.riyadh_today(); fy record; mo boolean; vq record; nm int; hist numeric[]; ytd numeric; fc numeric[]; q0 date; qe date; vo numeric; vi numeric; frac numeric;
begin
  if not public.pr_g_fin(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  -- 0304: the year runs on the company's fiscal year (fy_bounds, 0286), the VAT on its own return period (vat_period_of, 0211)
  select * into fy from public.fy_bounds(p_company, d);
  mo := coalesce((select vat_period = 'monthly' from public.companies where id = p_company), false);
  select * into vq from public.vat_period_of(d, mo);
  nm := ((extract(year from fy.fy_to) * 12 + extract(month from fy.fy_to)) - (extract(year from d) * 12 + extract(month from d)))::int + 1;
  hist := array(select coalesce((select sum(case when a.type = 'rev' then l.credit - l.debit else l.debit - l.credit end * case when a.type = 'rev' then 1 else -1 end)
                   from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                  where l.company_id = p_company and a.type in ('rev','exp') and e.source <> 'closing' and e.date >= g and e.date < g + interval '1 month'), 0)
                from generate_series(date_trunc('month', d) - interval '12 months', date_trunc('month', d) - interval '1 month', interval '1 month') g order by g);
  ytd := coalesce((select sum(case when a.type = 'rev' then l.credit - l.debit else l.debit - l.credit end * case when a.type = 'rev' then 1 else -1 end)
                   from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                  where l.company_id = p_company and a.type in ('rev','exp') and e.source <> 'closing' and e.date >= fy.fy_from and e.date <= d), 0);
  fc := public.forecast_trend(hist, nm);
  frac := (d - date_trunc('month', d)::date + 1)::numeric / extract(day from (date_trunc('month', d) + interval '1 month - 1 day'));
  q0 := vq.period_start; qe := vq.period_end;
  select coalesce(sum(credit - debit), 0) into vo from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id where l.company_id = p_company and l.account_code = '2200' and e.date between q0 and d;
  select coalesce(sum(debit - credit), 0) into vi from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id where l.company_id = p_company and l.account_code = '1400' and e.date between q0 and d;
  return jsonb_build_object('ytd', round(ytd, 2), 'rest', round(coalesce((select sum(x) from unnest(fc) x), 0) - coalesce(fc[1], 0) * frac, 2),
    'year_end', round(ytd + coalesce((select sum(x) from unnest(fc) x), 0) - coalesce(fc[1], 0) * frac, 2), 'history', to_jsonb(hist),
    'fy_from', fy.fy_from, 'fy_to', fy.fy_to,
    'vat', jsonb_build_object('from', q0, 'to', qe, 'due_by', vq.due, 'output', round(vo, 2), 'input', round(vi, 2), 'so_far', round(vo - vi, 2),
       'expected', round((vo - vi) / greatest((d - q0 + 1)::numeric / (qe - q0 + 1), 0.05), 2)));
end $function$;

create or replace function public.my_report(p_company uuid, p_kind text, p_from date, p_to date, p_branch uuid default null, p_dept uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare secs text[] := public.report_sections(p_company); r jsonb; sc uuid[] := public.branch_scope(p_company);
begin
  if cardinality(secs) = 0 then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not public.premium_on(p_company) then raise exception 'التقرير التفاعلي في باقة «ريادة»' using errcode = '42501'; end if;
  -- 0304: a branch manager (limited to some branches) opens the report of one of his branches, never the whole company
  if sc is not null then
    if p_branch is null then p_branch := sc[1]; end if;
    if not (p_branch = any(sc)) then raise exception 'الفرع خارج الفروع المسموحة لك' using errcode = '42501'; end if;
  end if;
  if p_branch is not null and not exists(select 1 from public.branches where id = p_branch and company_id = p_company) then raise exception 'فرع غير صحيح' using errcode = '22023'; end if;
  if p_dept is not null and not exists(select 1 from public.departments where id = p_dept and company_id = p_company) then raise exception 'قسم غير صحيح' using errcode = '22023'; end if;
  if p_from > public.riyadh_today() then raise exception 'الفترة لم تبدأ بعد' using errcode = '22023'; end if;
  perform set_config('waad.rb', coalesce(p_branch::text, ''), true);
  perform set_config('waad.rd', coalesce(p_dept::text, ''), true);
  r := public.owner_report(p_company, p_kind, p_from, least(p_to, public.riyadh_today()));
  perform set_config('waad.rb', '', true); perform set_config('waad.rd', '', true); perform set_config('waad.pr_sys', '', true);
  return public.report_pick(r || jsonb_build_object('filters', jsonb_build_object('branch', p_branch, 'dept', p_dept), 'my_branches', to_jsonb(sc)), secs);
end $$;

create or replace function public.day_report(p_company uuid, p_day date) returns jsonb
language plpgsql security definer set search_path = public as $$
-- 0296: t = the day reported, for its attendance (the report arrives at 00:00, when «today» has just begun)
declare t date := p_day; co record; r jsonb; h boolean := public.module_on(p_company, 'hr'); al jsonb; hol text; sh boolean;
begin
  perform set_config('waad.pr_sys', 'on', true);
  select * into co from public.companies where id = p_company;
  -- 0304: an official holiday or a day off: nobody is expected at work and nobody is counted missing
  select name into hol from public.holidays where company_id = p_company and day = t;
  sh := exists(select 1 from public.shifts s where s.company_id = p_company);
  r := jsonb_build_object('kind', 'day', 'day', p_day, 'today', public.riyadh_today(), 'modules', to_jsonb(array(select x from unnest(array['hr','finance','sales','purch','stock','proj']) x where public.module_on(p_company, x))),
    'y', public.period_stats(p_company, p_day, p_day + 1),
    'y_prev', public.period_stats(p_company, p_day - 7, p_day - 6),   -- the same weekday last week
    'pending_by_kind', (select coalesce(jsonb_object_agg(kind, n), '{}') from (select kind, count(*) n from public.requests where company_id = p_company and status = 'pending' group by kind) x),
    'pending', (select count(*) from public.requests where company_id = p_company and status = 'pending'),
    'holiday', hol, 'workday', public.report_workday(p_company, t));
  if h and co.att_enabled then
    r := r || jsonb_build_object('att', (select jsonb_build_object(
      'expected', count(*) filter (where not lv),
      'present', count(*) filter (where pin),
      'late', count(*) filter (where lt),
      'on_leave', count(*) filter (where lv),
      'missing', count(*) filter (where not pin and not lv)
    ) from (select e.full_name nm,
                   exists(select 1 from public.attendance a where a.employee_id = e.id and a.day = t) pin,
                   exists(select 1 from public.attendance a where a.employee_id = e.id and a.day = t and a.late_min > 0) lt,
                   exists(select 1 from public.requests q where q.employee_id = e.id and q.status = 'approved' and q.kind in ('leave','remote') and t between q.from_date and q.to_date) lv
              from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= t) and e.hire_date <= t and not e.att_exempt
               and public.rb_ok(e.branch_id) and public.rd_ok(e.id) and hol is null
               and case when sh then public.is_workday(e.id, t) else extract(dow from t)::int not in (5, 6) end) z));
    r := jsonb_set(r, '{att,missing_names}', coalesce((select jsonb_agg(nm) from (select e.full_name nm from public.employees e
          where e.company_id = p_company and (e.end_date is null or e.end_date >= t) and e.hire_date <= t and not e.att_exempt
            and public.rb_ok(e.branch_id) and public.rd_ok(e.id) and hol is null
            and case when sh then public.is_workday(e.id, t) else extract(dow from t)::int not in (5, 6) end
            and not exists(select 1 from public.attendance a where a.employee_id = e.id and a.day = t)
            and not exists(select 1 from public.requests q where q.employee_id = e.id and q.status = 'approved' and q.kind in ('leave','remote') and t between q.from_date and q.to_date)
          order by e.full_name limit 10) x), '[]'));
  end if;
  begin
    al := public.pr_alerts_for(p_company, public.module_on(p_company, 'finance'), h, public.module_on(p_company, 'sales'), public.module_on(p_company, 'stock'), public.module_on(p_company, 'proj'));
  exception when others then al := '[]'; end;
  return r || jsonb_build_object('alerts', (select coalesce(jsonb_agg(a), '[]') from (select a from jsonb_array_elements(coalesce(al, '[]')) a
                                   order by case a->>'lvl' when 'bad' then 0 when 'warn' then 1 else 2 end limit 3) x));
end $$;

create or replace function public.access_note(p_company uuid, p_kind text, p_emp uuid, p_ref text, p_label text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_kind not in ('employee','payroll','payslip','bank_file','report','file','export') then raise exception 'نوع غير معروف'; end if;
  if p_emp is not null and p_emp = public.my_employee(p_company) then return; end if;
  if (select count(*) from public.access_log where user_id = auth.uid() and at > now() - interval '1 hour') >= 300 then return; end if;
  perform public.access_add(p_company, auth.uid(), public.signer_name(p_company), p_kind, p_emp, p_ref, p_label);
end $$;

drop function if exists public.dash_metric(uuid, text, date, date);
CREATE OR REPLACE FUNCTION public.dash_metric(p_company uuid, p_metric text, p_from date, p_to date, p_branch uuid DEFAULT NULL::uuid, p_dept uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare f date := coalesce(p_from, date_trunc('month', current_date)::date); t date := coalesce(p_to, current_date); v numeric; r jsonb;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t < f or t - f > 1100 then raise exception 'الفترة غير صحيحة'; end if;
  -- 0304: a branch must be one of the company's and of the caller's; a department one of the company's
  if p_branch is not null and (not exists(select 1 from public.branches b where b.id = p_branch and b.company_id = p_company)
      or not coalesce(public.branch_scope(p_company) is null or p_branch = any(public.branch_scope(p_company)), false)) then raise exception 'الفرع خارج الفروع المسموحة لك' using errcode = '42501'; end if;
  if p_dept is not null and not exists(select 1 from public.departments d where d.id = p_dept and d.company_id = p_company) then raise exception 'قسم غير صحيح' using errcode = '22023'; end if;
  if p_metric in ('net_sales') and not coalesce(public.fin_can(p_company, 'sales'), false) then return null; end if;
  if p_metric in ('profit') and not coalesce(public.fin_can(p_company, 'reports'), false) then return null; end if;
  if p_metric in ('payroll') and not coalesce(public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'payroll'), false) then return null; end if;
  if p_metric in ('saudization') and not coalesce(public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_emp'), false) then return null; end if;
  if p_metric in ('sales','sales_by_month','top_customers','top_items','receivables','overdue') and not coalesce(public.fin_can(p_company, 'sales'), false) then return null; end if;
  if p_metric in ('purchases','payables') and not coalesce(public.fin_can(p_company, 'purch'), false) then return null; end if;
  if p_metric in ('collections','payments_out','cash','expenses') and not coalesce(public.fin_can(p_company, 'je'), false) then return null; end if;
  if p_metric in ('headcount','headcount_by_dept','on_leave_today','new_hires') and not coalesce(public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_emp'), false) then return null; end if;
  if p_metric in ('stock_value','low_stock') and not coalesce(public.fin_can(p_company, 'stock'), false) then return null; end if;
  if p_metric = 'open_tickets' and not coalesce(public.fin_can(p_company, 'sales'), false) then return null; end if;
  case p_metric
  when 'sales' then select coalesce(sum(subtotal), 0) into v from public.sales_invoices where company_id = p_company and status <> 'void' and date between f and t and public.branch_ok(company_id, branch_id) and (p_branch is null or branch_id = p_branch);
  when 'purchases' then select coalesce(sum(subtotal), 0) into v from public.purchase_bills where company_id = p_company and status <> 'void' and date between f and t and public.branch_ok(company_id, branch_id) and (p_branch is null or branch_id = p_branch);
  when 'collections' then select coalesce(sum(amount), 0) into v from public.payments where company_id = p_company and direction = 'in' and date between f and t and public.branch_ok(company_id, branch_id) and (p_branch is null or branch_id = p_branch);
  when 'payments_out' then select coalesce(sum(amount), 0) into v from public.payments where company_id = p_company and direction = 'out' and date between f and t and public.branch_ok(company_id, branch_id) and (p_branch is null or branch_id = p_branch);
  when 'receivables' then select coalesce(sum(l.debit - l.credit), 0) into v from public.jl_rows(p_company, p_branch) l join public.journal_entries j on j.id = l.entry_id where j.company_id = p_company and l.account_code = '1200';
  when 'payables' then select coalesce(sum(l.credit - l.debit), 0) into v from public.jl_rows(p_company, p_branch) l join public.journal_entries j on j.id = l.entry_id where j.company_id = p_company and l.account_code = '2100';
  when 'cash' then select coalesce(sum(l.debit - l.credit), 0) into v from public.jl_rows(p_company, p_branch) l join public.journal_entries j on j.id = l.entry_id where j.company_id = p_company and l.account_code in ('1110','1120');
  when 'expenses' then select coalesce(sum(l.debit - l.credit), 0) into v from public.jl_rows(p_company, p_branch) l join public.journal_entries j on j.id = l.entry_id where j.company_id = p_company and l.account_code like '5%' and j.date between f and t;
  when 'overdue' then select count(*) into v from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and s.due_date < current_date and s.total > coalesce((select sum(y.amount) from public.payments y where y.invoice_id = s.id), 0) and public.branch_ok(s.company_id, s.branch_id) and (p_branch is null or s.branch_id = p_branch);
  when 'headcount' then select count(*) into v from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= current_date) and public.emp_branch_ok(p_company, e.id) and (p_branch is null or e.branch_id = p_branch) and (p_dept is null or e.department_id = p_dept);
  when 'new_hires' then select count(*) into v from public.employees e where e.company_id = p_company and e.hire_date between f and t and public.emp_branch_ok(p_company, e.id) and (p_branch is null or e.branch_id = p_branch) and (p_dept is null or e.department_id = p_dept);
  when 'on_leave_today' then select count(distinct q.employee_id) into v from public.requests q where q.company_id = p_company and q.kind = 'leave' and q.status = 'approved' and current_date between q.from_date and q.to_date and public.emp_branch_ok(p_company, q.employee_id) and (p_branch is null and p_dept is null or q.employee_id in (select x.id from public.employees x where x.company_id = p_company and (p_branch is null or x.branch_id = p_branch) and (p_dept is null or x.department_id = p_dept)));
  when 'stock_value' then select coalesce(sum(m.value), 0) into v from public.stock_moves m where m.company_id = p_company and (m.warehouse_id is null and public.branch_scope(p_company) is null
    or m.warehouse_id in (select w.id from public.warehouses w where w.company_id = p_company and public.branch_ok(w.company_id, w.branch_id)));   -- one set, not a call per row
  when 'low_stock' then select count(*) into v from public.items i where i.company_id = p_company and i.type = 'stock' and i.active and i.reorder_level > 0 and (public.stock_state(i.id)).qty <= i.reorder_level;
  when 'open_tickets' then select count(*) into v from public.service_tickets where company_id = p_company and status not in ('resolved','closed');
  when 'net_sales' then select coalesce(sum(subtotal), 0) - coalesce((select sum(c.subtotal) from public.credit_notes c where c.company_id = p_company and c.kind = 'sales' and c.date between f and t
        and c.doc_id in (select x.id from public.sales_invoices x where x.company_id = p_company and public.branch_ok(x.company_id, x.branch_id) and (p_branch is null or x.branch_id = p_branch))), 0) into v
      from public.sales_invoices where company_id = p_company and status = 'posted' and date between f and t and public.branch_ok(company_id, branch_id) and (p_branch is null or branch_id = p_branch);
  when 'profit' then select coalesce(sum(case when a.type = 'rev' then l.credit - l.debit else l.debit - l.credit end * case when a.type = 'rev' then 1 else -1 end), 0) into v
      from public.jl_rows(p_company, p_branch) l join public.journal_entries j on j.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
     where l.company_id = p_company and a.type in ('rev','exp') and j.source <> 'closing' and j.date between f and t;
  when 'payroll' then select coalesce(sum(l.gross + l.arrears + l.overtime + l.bonus + l.employer_gosi), 0) into v from public.payroll_lines l join public.payroll_runs pr on pr.id = l.run_id
     where pr.company_id = p_company and pr.status <> 'draft' and make_date(pr.year, pr.month, 1) between date_trunc('month', f)::date and t
       and l.employee_id in (select e.id from public.employees e where e.company_id = p_company and public.emp_branch_ok(p_company, e.id) and (p_branch is null or e.branch_id = p_branch) and (p_dept is null or e.department_id = p_dept));
  when 'saudization' then select case when sum(public.hr4_nit_t(e.nit_cat, c.nit_rules)) > 0 then round(sum(public.hr4_nit_w(e.is_saudi, e.basic + e.housing, e.nit_cat, public.hr4_nit_rule(c.nit_rules, t))) / sum(public.hr4_nit_t(e.nit_cat, c.nit_rules)) * 100, 1) else 0 end into v
      from public.employees e join public.companies c on c.id = e.company_id where e.company_id = p_company and e.hire_date <= t and (e.end_date is null or e.end_date >= t)
       and (e.is_saudi or c.nit_other_sponsor or coalesce(e.sponsorship, '') not in ('other', 'ajeer', 'family'))
       and public.emp_branch_ok(p_company, e.id) and (p_branch is null or e.branch_id = p_branch) and (p_dept is null or e.department_id = p_dept);
  when 'sales_by_month' then
    select coalesce(jsonb_agg(jsonb_build_object('label', m, 'value', s) order by m), '[]') into r from (
      select to_char(date, 'YYYY-MM') m, sum(subtotal) s from public.sales_invoices
       where company_id = p_company and status <> 'void' and date between f and t and public.branch_ok(company_id, branch_id) and (p_branch is null or branch_id = p_branch) group by 1) x;
  when 'top_customers' then
    select coalesce(jsonb_agg(jsonb_build_object('label', n, 'value', s) order by s desc), '[]') into r from (
      select p.name n, sum(i.subtotal) s from public.sales_invoices i join public.parties p on p.id = i.party_id
       where i.company_id = p_company and i.status <> 'void' and i.date between f and t and public.branch_ok(i.company_id, i.branch_id) and (p_branch is null or i.branch_id = p_branch) group by 1 order by 2 desc limit 8) x;
  when 'top_items' then
    select coalesce(jsonb_agg(jsonb_build_object('label', n, 'value', s) order by s desc), '[]') into r from (
      select it.name n, sum(l.amount) s from public.sales_invoice_lines l join public.sales_invoices i on i.id = l.invoice_id join public.items it on it.id = l.item_id
       where i.company_id = p_company and i.status <> 'void' and i.date between f and t and public.branch_ok(i.company_id, i.branch_id) and (p_branch is null or i.branch_id = p_branch) group by 1 order by 2 desc limit 8) x;
  when 'headcount_by_dept' then
    select coalesce(jsonb_agg(jsonb_build_object('label', n, 'value', c) order by c desc), '[]') into r from (
      select coalesce(d.name, '—') n, count(*) c from public.employees e left join public.departments d on d.id = e.department_id
       where e.company_id = p_company and (e.end_date is null or e.end_date >= current_date) and public.emp_branch_ok(p_company, e.id) and (p_branch is null or e.branch_id = p_branch) and (p_dept is null or e.department_id = p_dept) group by 1) x;
  else raise exception 'مقياس غير معروف: %', p_metric;
  end case;
  return case when r is not null then jsonb_build_object('rows', r) else jsonb_build_object('value', v) end;
end $function$;
revoke all on function public.dash_metric(uuid, text, date, date, uuid, uuid) from public, anon;
grant execute on function public.dash_metric(uuid, text, date, date, uuid, uuid) to authenticated;

notify pgrst, 'reload schema';
