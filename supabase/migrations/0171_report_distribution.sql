-- 0171 report distribution (owner's request): the owner / general manager sends each manager his own report — which
-- reports (daily … yearly) and which department sections — plus a short daily morning report, and the interactive
-- report inside Waad (my_report) shows each user only the sections he may see.

-- ---------- who receives what ----------
create table if not exists public.report_recipients (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  sections text[] not null default '{}' check (sections <@ array['exec','hr','fin','sales','purch','stock','proj','forecast']),
  kinds text[] not null default '{}' check (kinds <@ array['day','week','month','quarter','half','year']),
  active boolean not null default true,
  sent jsonb not null default '{}',
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  unique (company_id, user_id)
);
create index if not exists report_recipients_user on public.report_recipients(user_id);
alter table public.report_recipients enable row level security;
revoke all on public.report_recipients from anon;
grant select on public.report_recipients to authenticated;
drop policy if exists rcp_read on public.report_recipients;
create policy rcp_read on public.report_recipients for select
  using (public.has_role(company_id, array['owner','admin']) or user_id = (select auth.uid()));

-- the owner's daily report is off until switched on
update public.companies set reports = reports || '{"day":false}' where not reports ? 'day';
alter table public.companies alter column reports set default '{"day":false,"week":true,"month":true,"quarter":true,"half":true,"year":true}';

create or replace function public.reports_set(p_company uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare k text; v jsonb := '{}';
begin
  perform public.require_role(p_company, array['owner','admin']);
  foreach k in array array['day','week','month','quarter','half','year'] loop v := v || jsonb_build_object(k, coalesce((p->>k)::boolean, false)); end loop;
  update public.companies set reports = v, weekly_report = (v->>'week')::boolean, monthly_report = (v->>'month')::boolean where id = p_company;
end $$;

-- the people who can receive reports, with what each receives (owner / admin)
create or replace function public.report_recipients_list(p_company uuid) returns table(user_id uuid, name text, role text, email text, sections text[], kinds text[], active boolean)
language sql stable security definer set search_path = public as $$
  select m.user_id, coalesce(e.full_name, u.email::text), m.role,
         coalesce(nullif(case when u.email ~* '@(staff|admin)\.waad\.app$' then null else u.email::text end, ''), nullif(e.email, '')),
         coalesce(r.sections, '{}'), coalesce(r.kinds, '{}'), coalesce(r.active, false)
    from public.members m join auth.users u on u.id = m.user_id
    left join public.employees e on e.id = m.employee_id
    left join public.report_recipients r on r.company_id = m.company_id and r.user_id = m.user_id
   where m.company_id = p_company and m.role <> 'owner' and public.member_live(m.employee_id, m.role)
     and coalesce(public.has_role(p_company, array['owner','admin']), false)
   order by (r.active is true) desc, 2
$$;

create or replace function public.report_recipient_save(p_company uuid, p_user uuid, p_sections text[], p_kinds text[], p_active boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_role(p_company, array['owner','admin']);
  if not exists(select 1 from public.members where company_id = p_company and user_id = p_user and role <> 'owner') then raise exception 'المستخدم ليس من المنشأة' using errcode = '22023'; end if;
  if not coalesce(p_sections, '{}') <@ array['exec','hr','fin','sales','purch','stock','proj','forecast'] or not coalesce(p_kinds, '{}') <@ array['day','week','month','quarter','half','year'] then
    raise exception 'اختيار غير صحيح' using errcode = '22023'; end if;
  if coalesce(p_active, false) and (cardinality(coalesce(p_sections, '{}')) = 0 or cardinality(coalesce(p_kinds, '{}')) = 0) then
    raise exception 'اختر تقريرا واحدا وقسما واحدا على الأقل' using errcode = '22023'; end if;
  insert into public.report_recipients(company_id, user_id, sections, kinds, active) values (p_company, p_user, coalesce(p_sections, '{}'), coalesce(p_kinds, '{}'), coalesce(p_active, false))
  on conflict (company_id, user_id) do update set sections = excluded.sections, kinds = excluded.kinds, active = excluded.active;
end $$;

-- ---------- the sections a report may show ----------
-- report_pick keeps only the parts of owner_report that belong to the given sections ('exec' = everything)
create or replace function public.report_pick(r jsonb, secs text[]) returns jsonb
language plpgsql immutable set search_path = public as $$
declare ck text[] := '{}'; sk text[] := array['w']; tk text[] := array['kind','step','modules','filters']; xk text[] := '{}'; o jsonb; k text;
begin
  if 'exec' = any(secs) then return r || jsonb_build_object('sections', to_jsonb(secs)); end if;
  if 'hr' = any(secs) then ck := ck || array['from','to','late','present_days','on_leave','joined','left','pending','expiring']; sk := sk || array['present','late']; tk := tk || array['hr','depts']; xk := xk || array['hr']; end if;
  if 'fin' = any(secs) then ck := ck || array['from','to','collected','paid_out','cash','overdue_n','overdue']; sk := sk || array['collected','paid_out','rev','exp']; tk := tk || array['fin','aging','expenses']; xk := xk || array['fin']; end if;
  if 'sales' = any(secs) then ck := ck || array['from','to','sales_n','sales','overdue_n','overdue','contracts_due']; sk := sk || array['sales']; tk := tk || array['sales','top_customers','top_items','pipeline_stages']; xk := xk || array['sales']; end if;
  if 'purch' = any(secs) then ck := ck || array['from','to']; sk := sk || array['purchases']; tk := tk || array['stock']; xk := xk || array['purch']; end if;
  if 'stock' = any(secs) then ck := ck || array['from','to']; tk := tk || array['stock']; xk := xk || array['stock']; end if;
  if 'proj' = any(secs) then ck := ck || array['from','to']; sk := sk || array['hours']; tk := tk || array['proj','projects']; xk := xk || array['proj']; end if;
  if 'forecast' = any(secs) then tk := tk || array['alerts']; end if;
  o := (select coalesce(jsonb_object_agg(key, value), '{}') from jsonb_each(r) where key = any(tk));
  foreach k in array array['cur','prev','ly'] loop
    if jsonb_typeof(r->k) = 'object' then o := o || jsonb_build_object(k, (select coalesce(jsonb_object_agg(key, value), '{}') from jsonb_each(r->k) where key = any(ck))); end if;
  end loop;
  o := o || jsonb_build_object('series', (select coalesce(jsonb_agg((select coalesce(jsonb_object_agg(key, value), '{}') from jsonb_each(s) where key = any(sk))), '[]') from jsonb_array_elements(coalesce(r->'series', '[]')) s));
  foreach k in array array['x','d'] loop
    o := o || jsonb_build_object(k, (select coalesce(jsonb_object_agg(key, value), '{}') from jsonb_each(coalesce(r->k, '{}')) where key = any(xk)));
  end loop;
  return o || jsonb_build_object('sections', to_jsonb(secs));
end $$;

-- ---------- the daily morning report ----------
-- yesterday's sales and money, today's attendance so far, the approvals waiting and the top alerts
create or replace function public.day_report(p_company uuid, p_day date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare t date := public.riyadh_today(); co record; r jsonb; h boolean := public.module_on(p_company, 'hr'); al jsonb;
begin
  perform set_config('waad.pr_sys', 'on', true);
  select * into co from public.companies where id = p_company;
  r := jsonb_build_object('kind', 'day', 'day', p_day, 'today', t, 'modules', to_jsonb(array(select x from unnest(array['hr','finance','sales','purch','stock','proj']) x where public.module_on(p_company, x))),
    'y', public.period_stats(p_company, p_day, p_day + 1),
    'y_prev', public.period_stats(p_company, p_day - 7, p_day - 6),   -- the same weekday last week
    'pending_by_kind', (select coalesce(jsonb_object_agg(kind, n), '{}') from (select kind, count(*) n from public.requests where company_id = p_company and status = 'pending' group by kind) x),
    'pending', (select count(*) from public.requests where company_id = p_company and status = 'pending'));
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
              from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= t) and e.hire_date <= t and not e.att_exempt) z));
    r := jsonb_set(r, '{att,missing_names}', coalesce((select jsonb_agg(nm) from (select e.full_name nm from public.employees e
          where e.company_id = p_company and (e.end_date is null or e.end_date >= t) and e.hire_date <= t and not e.att_exempt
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

-- ---------- what is due: the owner's reports, each recipient's reports, and requests ----------
drop function if exists public.reports_due();
create or replace function public.reports_due() returns table(request_id uuid, company_id uuid, name text, email text, kind text, from_date date, to_date date, recipient_id uuid, sections text[])
language sql stable security definer set search_path = public as $$
  with d as (select public.riyadh_today() t, extract(hour from now() at time zone 'Asia/Riyadh')::int h),
  p as (select k.kind, k.a, k.b, k.ok from d, lateral (values
      ('day', d.t - 1, d.t - 1, d.h >= 8),   -- the morning report, from 8:00 Riyadh time
      ('week', (d.t - extract(dow from d.t)::int - 7), (d.t - extract(dow from d.t)::int - 1), extract(dow from d.t) in (0, 1)),
      ('month', (date_trunc('month', d.t) - interval '1 month')::date, (date_trunc('month', d.t) - interval '1 day')::date, extract(day from d.t) between 1 and 3),
      ('quarter', (date_trunc('quarter', d.t) - interval '3 months')::date, (date_trunc('quarter', d.t) - interval '1 day')::date, d.t - date_trunc('quarter', d.t)::date between 1 and 5),
      ('half', (make_date(extract(year from d.t)::int, case when extract(month from d.t) <= 6 then 1 else 7 end, 1) - interval '6 months')::date,
               (make_date(extract(year from d.t)::int, case when extract(month from d.t) <= 6 then 1 else 7 end, 1) - interval '1 day')::date,
               extract(month from d.t) in (1, 7) and extract(day from d.t) between 2 and 6),
      ('year', make_date(extract(year from d.t)::int - 1, 1, 1), make_date(extract(year from d.t)::int - 1, 12, 31), extract(month from d.t) = 1 and extract(day from d.t) between 3 and 7)) k(kind, a, b, ok)),
  live as (select c.id, c.name, c.reports, c.reports_sent,
                  (select u.email::text from public.members mm join auth.users u on u.id = mm.user_id where mm.company_id = c.id and mm.role = 'owner' limit 1) email
             from public.companies c join public.company_subscriptions s on s.company_id = c.id where s.status in ('trial','active'))
  select null::uuid, live.id, live.name, live.email, p.kind, p.a, p.b, null::uuid, null::text[] from live, p
   where p.ok and coalesce((live.reports->>p.kind)::boolean, p.kind <> 'day') and live.reports_sent->>p.kind is distinct from p.a::text
  union all
  select null::uuid, live.id, live.name,
         coalesce(nullif(case when u.email ~* '@(staff|admin)\.waad\.app$' then null else u.email::text end, ''), nullif(e.email, '')),
         p.kind, p.a, p.b, r.id, r.sections
    from public.report_recipients r join live on live.id = r.company_id join p on p.ok and p.kind = any(r.kinds)
    join public.members m on m.company_id = r.company_id and m.user_id = r.user_id
    join auth.users u on u.id = r.user_id left join public.employees e on e.id = m.employee_id
   where r.active and cardinality(r.sections) > 0 and public.member_live(m.employee_id, m.role) and r.sent->>p.kind is distinct from p.a::text
  union all
  select r.id, live.id, live.name, live.email, r.kind, r.from_date, r.to_date, null::uuid, null::text[] from public.report_requests r join live on live.id = r.company_id where r.status = 'pending'
  limit 500
$$;

drop function if exists public.reports_mark(uuid, text, date, uuid, boolean);
create or replace function public.reports_mark(p_company uuid, p_kind text, p_from date, p_request uuid, p_ok boolean, p_recipient uuid default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_request is not null then update public.report_requests set status = case when p_ok then 'sent' else 'failed' end, sent_at = now() where id = p_request;
  elsif p_recipient is not null then
    if p_ok then update public.report_recipients set sent = sent || jsonb_build_object(p_kind, p_from::text) where id = p_recipient and company_id = p_company; end if;
  elsif p_ok then update public.companies set reports_sent = reports_sent || jsonb_build_object(p_kind, p_from::text) where id = p_company; end if;
end $$;

-- ---------- the interactive report inside Waad ----------
-- the sections a user may open: owner / admin everything; the rest by role and permission (like the dashboards), plus
-- whatever the owner chose to send him
create or replace function public.report_sections(p_company uuid) returns text[]
language plpgsql stable security definer set search_path = public as $$
declare s text[] := '{}'; extra text[];
begin
  if not coalesce(public.is_member(p_company), false) then return '{}'; end if;
  if coalesce(public.has_role(p_company, array['owner','admin']), false) then return array['exec','hr','fin','sales','purch','stock','proj','forecast']; end if;
  -- like the dashboards: HR → its section; finance / accountant → money, sales and supply; others by their permissions
  if coalesce(public.has_role(p_company, array['hr']), false) then s := s || array['hr'];
  elsif coalesce(public.has_role(p_company, array['finance','accountant']), false) then s := s || array['fin','sales','purch','stock','proj'];
  else
    if coalesce(public.fin_can(p_company, 'sales'), false) then s := s || array['sales']; end if;
    if coalesce(public.fin_can(p_company, 'purch'), false) then s := s || array['purch']; end if;
    if coalesce(public.fin_can(p_company, 'stock'), false) then s := s || array['stock']; end if;
    if coalesce(public.fin_can(p_company, 'proj'), false) then s := s || array['proj']; end if;
  end if;
  select r.sections into extra from public.report_recipients r where r.company_id = p_company and r.user_id = (select auth.uid()) and r.active;
  return array(select distinct x from unnest(s || coalesce(extra, '{}')) x order by 1);
end $$;

-- the report of any period for the signed-in user, by branch and/or department; users limited to some branches do not
-- get it (the books are company-wide)
create or replace function public.my_report(p_company uuid, p_kind text, p_from date, p_to date, p_branch uuid default null, p_dept uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare secs text[] := public.report_sections(p_company); r jsonb;
begin
  if cardinality(secs) = 0 then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if public.branch_scope(p_company) is not null then raise exception 'التقرير التفاعلي لمن يرى كل الفروع' using errcode = '42501'; end if;
  if p_branch is not null and not exists(select 1 from public.branches where id = p_branch and company_id = p_company) then raise exception 'فرع غير صحيح' using errcode = '22023'; end if;
  if p_dept is not null and not exists(select 1 from public.departments where id = p_dept and company_id = p_company) then raise exception 'قسم غير صحيح' using errcode = '22023'; end if;
  if p_from > public.riyadh_today() then raise exception 'الفترة لم تبدأ بعد' using errcode = '22023'; end if;
  perform set_config('waad.rb', coalesce(p_branch::text, ''), true);
  perform set_config('waad.rd', coalesce(p_dept::text, ''), true);
  r := public.owner_report(p_company, p_kind, p_from, least(p_to, public.riyadh_today()));
  perform set_config('waad.rb', '', true); perform set_config('waad.rd', '', true); perform set_config('waad.pr_sys', '', true);
  return public.report_pick(r || jsonb_build_object('filters', jsonb_build_object('branch', p_branch, 'dept', p_dept)), secs);
end $$;

revoke all on function public.report_pick(jsonb, text[]), public.day_report(uuid, date), public.reports_due(), public.reports_mark(uuid, text, date, uuid, boolean, uuid) from public, anon, authenticated;
grant execute on function public.report_pick(jsonb, text[]), public.day_report(uuid, date), public.reports_due(), public.reports_mark(uuid, text, date, uuid, boolean, uuid) to service_role;
revoke all on function public.report_recipients_list(uuid), public.report_recipient_save(uuid, uuid, text[], text[], boolean), public.report_sections(uuid),
  public.my_report(uuid, text, date, date, uuid, uuid), public.reports_set(uuid, jsonb) from public, anon;
grant execute on function public.report_recipients_list(uuid), public.report_recipient_save(uuid, uuid, text[], text[], boolean), public.report_sections(uuid),
  public.my_report(uuid, text, date, date, uuid, uuid), public.reports_set(uuid, jsonb) to authenticated;
-- the filter helpers of 0170 are read only inside the report functions
revoke all on function public.rb_ok(uuid), public.rd_ok(uuid) from public, anon, authenticated;
notify pgrst, 'reload schema';
