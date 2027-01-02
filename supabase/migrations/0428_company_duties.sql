-- 0428 «الالتزامات النظامية» (owner, 2 January 2027): the 48 rules left for later, in one screen #/duties. The rules, their sources and their sums live in app/src/duties_lib.js;
--   the database keeps the company's answers (company_duties) and its registers (duty_log), and counts what only it can count (duty_facts).
-- Waad counts and reminds: nothing is sent to an authority. Nothing is deleted: a line is closed.

-- ================= who sees which part =================
create or replace function public.duty_area(p_rule text) returns text language sql immutable set search_path = public as $$
  select case
    when p_rule in ('saudi_jobs','wps_file','exec_contract','disabled','childcare','insurance','work_places','ajeer','job_advert','permit_job','night','coop','grads','workplace','conduct','self_check') then 'hr'
    when p_rule in ('safety_staff','incidents','fitness','sun','hazard_jobs','hse_system','fire','cctv') then 'safety'
    when p_rule in ('cr_confirm','cr_change','deposit','half_capital','assembly','ubo','ejar','pledge','land','merger') then 'law'
    when p_rule in ('own_bank','keep') then 'fin'
    when p_rule in ('ropa','breach','dsr','notice','dpo','controller','abroad','whistle','ncnicc') then 'privacy'
    when p_rule in ('discounts','product','trucks') then 'ops' end $$;
-- the whole company's matter, so never somebody limited to branches, nor a view-only visitor (0384): incidents and personal-data files are closed to him
create or replace function public.duty_cos(p_area text) returns setof uuid language sql stable security definer set search_path = public as $$
  select x from (
    select x from public.role_cos(case p_area when 'hr' then array['owner','admin','hr'] when 'safety' then array['owner','admin','hr'] when 'fin' then array['owner','admin','finance'] when 'ops' then array['owner','admin']
      when 'law' then array['owner','admin'] when 'privacy' then array['owner','admin'] else array[]::text[] end) x
    union select x from public.perm_cos('hr_emp') x where p_area = 'hr'
    union select x from public.safety_cos() x where p_area = 'safety'
    union select x from public.legal_read_cos() x where p_area = 'law'
    union select x from public.grc_cos('read') x where p_area = 'privacy'
    union select x from public.perm_cos('hr_cdocs') x where p_area = 'ops' union select x from public.perm_cos('sales') x where p_area = 'ops') q
  where x in (select public.unscoped_cos()) and x not in (select public.view_cos()) $$;

-- ================= the answers and the registers =================
create table if not exists public.company_duties (
  company_id uuid not null references public.companies(id) on delete cascade,
  rule text not null check (public.duty_area(rule) is not null),
  state text not null default 'open' check (state in ('open','done','na')),
  data jsonb not null default '{}' check (jsonb_typeof(data) = 'object' and length(data::text) <= 8000),
  by_uid uuid, by_name text, updated_at timestamptz not null default now(),
  primary key (company_id, rule));
create table if not exists public.duty_log (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  rule text not null check (public.duty_area(rule) is not null),
  employee_id uuid references public.employees(id) on delete cascade,
  name text check (length(name) <= 200), ref text check (length(ref) <= 100),
  on_date date not null, due_on date, closed_on date,
  data jsonb not null default '{}' check (jsonb_typeof(data) = 'object' and length(data::text) <= 4000),
  by_uid uuid, by_name text, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  check (employee_id is not null or length(btrim(coalesce(name, ''))) > 0));
create index if not exists duty_log_co on public.duty_log(company_id, rule);
create index if not exists duty_log_emp on public.duty_log(employee_id);
alter table public.company_duties enable row level security; alter table public.duty_log enable row level security;
revoke all on public.company_duties, public.duty_log from public, anon, authenticated;   -- read and written through the functions below
drop policy if exists company_duties_r on public.company_duties;
create policy company_duties_r on public.company_duties for select using (case public.duty_area(rule) when 'hr' then company_id in (select public.duty_cos('hr')) when 'safety' then company_id in (select public.duty_cos('safety'))
  when 'law' then company_id in (select public.duty_cos('law')) when 'fin' then company_id in (select public.duty_cos('fin')) when 'privacy' then company_id in (select public.duty_cos('privacy')) else company_id in (select public.duty_cos('ops')) end);
drop policy if exists duty_log_r on public.duty_log;
create policy duty_log_r on public.duty_log for select using (case public.duty_area(rule) when 'hr' then company_id in (select public.duty_cos('hr')) when 'safety' then company_id in (select public.duty_cos('safety'))
  when 'law' then company_id in (select public.duty_cos('law')) when 'fin' then company_id in (select public.duty_cos('fin')) when 'privacy' then company_id in (select public.duty_cos('privacy')) else company_id in (select public.duty_cos('ops')) end);
drop trigger if exists a0_ro_guard on public.company_duties; create trigger a0_ro_guard before insert or update or delete on public.company_duties for each row execute function public.ro_guard();
drop trigger if exists a0_ro_guard on public.duty_log; create trigger a0_ro_guard before insert or update or delete on public.duty_log for each row execute function public.ro_guard();
drop trigger if exists audit_company_duties on public.company_duties; create trigger audit_company_duties after insert or update or delete on public.company_duties for each row execute function public.audit_trigger();
drop trigger if exists audit_duty_log on public.duty_log; create trigger audit_duty_log after insert or update or delete on public.duty_log for each row execute function public.audit_trigger();

create or replace function public.duty_save(p_company uuid, p_rule text, p_state text, p_data jsonb) returns void language plpgsql security definer set search_path = public as $$
declare k text; v jsonb;
begin
  if not coalesce(p_company in (select public.duty_cos(public.duty_area(p_rule))), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(p_state, '') not in ('open','done','na') or jsonb_typeof(coalesce(p_data, '{}'::jsonb)) <> 'object' then raise exception 'البيانات غير صحيحة'; end if;
  for k, v in select * from jsonb_each(coalesce(p_data, '{}'::jsonb)) loop
    if k !~ '^[a-z_]{1,24}$' or length(v::text) > 4000 then raise exception 'البيانات غير صحيحة'; end if;
  end loop;
  insert into public.company_duties(company_id, rule, state, data, by_uid, by_name) values (p_company, p_rule, p_state, coalesce(p_data, '{}'::jsonb), auth.uid(), public.signer_name(p_company))
  on conflict (company_id, rule) do update set state = excluded.state, data = excluded.data, by_uid = excluded.by_uid, by_name = excluded.by_name, updated_at = now();
end $$;

create or replace function public.duty_log_save(p_company uuid, p_rule text, p_id uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare i uuid := p_id; em uuid := nullif(p->>'employee_id', '')::uuid; a date := nullif(p->>'on_date', '')::date; b date := nullif(p->>'due_on', '')::date;
begin
  if not coalesce(p_company in (select public.duty_cos(public.duty_area(p_rule))), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if em is not null and not coalesce(exists(select 1 from public.employees e where e.id = em and e.company_id = p_company) and (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, em)), false) then raise exception 'الموظف غير موجود'; end if;
  if a is null then raise exception 'اكتب التاريخ'; end if;
  if b < a then raise exception 'تاريخ الانتهاء قبل تاريخ البداية'; end if;
  if i is null then
    insert into public.duty_log(company_id, rule, employee_id, name, ref, on_date, due_on, data, by_uid, by_name)
    values (p_company, p_rule, em, nullif(btrim(coalesce(p->>'name', '')), ''), nullif(btrim(coalesce(p->>'ref', '')), ''), a, b, coalesce(p->'data', '{}'::jsonb), auth.uid(), public.signer_name(p_company)) returning id into i;
  else
    update public.duty_log set employee_id = em, name = nullif(btrim(coalesce(p->>'name', '')), ''), ref = nullif(btrim(coalesce(p->>'ref', '')), ''), on_date = a, due_on = b, data = coalesce(p->'data', '{}'::jsonb),
      by_uid = auth.uid(), by_name = public.signer_name(p_company), updated_at = now() where id = i and company_id = p_company and rule = p_rule;
    if not found then raise exception 'السطر غير موجود'; end if;
  end if;
  return i;
end $$;
-- a line is closed (done, ended, returned) or opened again, never deleted
create or replace function public.duty_log_close(p_id uuid, p_closed boolean) returns void language plpgsql security definer set search_path = public as $$
declare r public.duty_log;
begin
  select * into r from public.duty_log where id = p_id;
  if r.id is null or not coalesce(r.company_id in (select public.duty_cos(public.duty_area(r.rule))), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.duty_log set closed_on = case when p_closed then public.riyadh_today() end, by_uid = auth.uid(), by_name = public.signer_name(r.company_id), updated_at = now() where id = p_id;
end $$;

-- ================= work at night: 11 pm to 6 am =================
-- minutes of a stretch inside the night hours of the two nights it may touch
create or replace function public.night_min(p_in timestamptz, p_out timestamptz) returns int language sql immutable set search_path = public as $$
  select case when p_in is null or p_out is null or p_out <= p_in then 0 else (select coalesce(sum(greatest(0, extract(epoch from least(b, d.x + interval '30 hours') - greatest(a, d.x + interval '23 hours')) / 60)), 0)::int
    from (select p_in at time zone 'Asia/Riyadh' a, p_out at time zone 'Asia/Riyadh' b) q cross join lateral (values (date_trunc('day', a) - interval '1 day'), (date_trunc('day', a)), (date_trunc('day', a) + interval '1 day')) d(x)) end $$;
-- this month and the last: nights of an hour or more, the months in a row (looking back six), and how often less than 12 hours stood between two shifts
create or replace function public.duty_night(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  with m0 as (select date_trunc('month', public.riyadh_today())::date b),
  a as materialized (select t.employee_id e, t.day, t.check_in, t.check_out, public.night_min(t.check_in, t.check_out) n from public.attendance t, m0
     where t.company_id = p_company and t.day >= (m0.b - interval '5 months')::date and t.check_out is not null
       and ((t.check_out at time zone 'Asia/Riyadh')::date > (t.check_in at time zone 'Asia/Riyadh')::date or (t.check_out at time zone 'Asia/Riyadh')::time > time '23:00' or (t.check_in at time zone 'Asia/Riyadh')::time < time '06:00')),
  mm as (select e, date_trunc('month', day)::date m, count(*) c, sum(n) n from a where n >= 60 group by 1, 2),
  cur as (select e, sum(c) filter (where m >= (m0.b - interval '1 month')::date) nights, round(sum(n) filter (where m >= (m0.b - interval '1 month')::date) / 60.0, 1) hours,
      max(mm.m) last from mm, m0 group by e),
  run as (select c.e, count(*) k from cur c join lateral (select m, row_number() over (order by m desc) r from mm where mm.e = c.e) x on x.m = (c.last - make_interval(months => (x.r - 1)::int))::date group by c.e),
  gap as (select s.e, count(*) filter (where s.g < interval '12 hours') short from (select t.employee_id e, t.check_in - lag(t.check_out) over (partition by t.employee_id order by t.day) g, t.day d
      from public.attendance t, m0 where t.company_id = p_company and t.day >= (m0.b - interval '1 month')::date and t.employee_id in (select e from cur where nights > 0)) s group by s.e)
  select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'no', e.emp_no, 'name', e.full_name, 'nights', c.nights, 'hours', c.hours, 'months', run.k, 'short', coalesce(gap.short, 0)) order by c.hours desc, e.emp_no), '[]'::jsonb)
    from cur c join public.employees e on e.id = c.e join run on run.e = c.e left join gap on gap.e = c.e where c.nights > 0 and public.at_work(e.hire_date, e.end_date, public.riyadh_today()) $$;

-- ================= what Waad measures itself: each part only for who sees that part =================
create or replace function public.duty_facts(p_company uuid, p_full boolean) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today(); o jsonb := '{}'; hr boolean; sf boolean; lw boolean; pv boolean; op boolean;
  sj text[] := array(select public.loc_key(x) from unnest(array['كبير إداريي موارد بشرية','مدير شؤون موظفين','مدير شؤون عمل وعمال','مدير علاقات أفراد','اختصاصي شؤون أفراد','كاتب شؤون أفراد','كاتب توظيف','كاتب شؤون موظفين','كاتب دوام',
    'كاتب استقبال عام','كاتب استقبال فندقي','كاتب استقبال مرضى','كاتب شكاوى','أمين صندوق','حارس أمن خاص','معقب','ناسخ أو مصلح مفاتيح','مخلص جمركي']) x);
begin
  hr := coalesce(p_company in (select public.duty_cos('hr')), false) and public.module_on(p_company, 'hr'); sf := coalesce(p_company in (select public.duty_cos('safety')), false) and public.module_on(p_company, 'hr');
  lw := coalesce(p_company in (select public.duty_cos('law')), false); pv := coalesce(p_company in (select public.duty_cos('privacy')), false); op := coalesce(p_company in (select public.duty_cos('ops')), false);
  o := jsonb_build_object('fy_end', (select coalesce(c.fy_end_month, 12) from public.companies c where c.id = p_company));
  if hr or sf or pv then o := o || jsonb_build_object('staff', (select count(*) from public.employees e where e.company_id = p_company and public.at_work(e.hire_date, e.end_date, td))); end if;
  if hr then
    o := o || (with act as materialized (select e.* from public.employees e where e.company_id = p_company and public.at_work(e.hire_date, e.end_date, td)),
      ins as materialized (select m.employee_id, m.relation, m.id from public.insurance_members m join public.insurance_policies p on p.id = m.policy_id where m.company_id = p_company and m.status = 'active' and p.end_date >= td)
      select jsonb_build_object('women', count(*) filter (where gender = 'f'), 'disabled', count(*) filter (where nit_cat = 'disabled'), 'ajeer', count(*) filter (where sponsorship = 'ajeer'),
        'no_place', count(*) filter (where branch_id is null and work_site_id is null),
        'places', (select count(*) from public.branches b where b.company_id = p_company and b.active) + (select count(*) from public.work_sites w where w.company_id = p_company),
        'no_qiwa', count(*) filter (where not exists(select 1 from public.contracts c where c.employee_id = act.id and c.status = 'active' and c.qiwa_on is not null) and not exists(select 1 from public.onboarding_marks k where k.employee_id = act.id and k.item = 'qiwa')),
        'saudi_jobs', coalesce(jsonb_agg(jsonb_build_object('id', id, 'no', emp_no, 'name', full_name, 'job', job_title)) filter (where not is_saudi and (public.loc_key(job_title) = any(sj) or public.loc_key(official_profession) = any(sj) or public.loc_key(iqama_job) = any(sj))), '[]'::jsonb),
        'job_diff', coalesce((select jsonb_agg(x) from (select id, emp_no no, full_name name, job_title job, iqama_job job2 from act a where not a.is_saudi and a.iqama_job is not null and public.loc_key(a.iqama_job) not in (public.loc_key(a.job_title), public.loc_key(a.official_profession)) order by emp_no limit 500) x), '[]'::jsonb),
        'uninsured', coalesce((select jsonb_agg(x) from (select id, emp_no no, full_name name, hire_date hire from act a where not exists(select 1 from ins where ins.employee_id = a.id and ins.relation = 'self') order by hire_date desc, emp_no limit 500) x), '[]'::jsonb),
        'dep_uninsured', (select count(*) from public.employee_dependents d join act a on a.id = d.employee_id where d.active and not exists(select 1 from ins where ins.id = d.insurance_member_id)),
        'openings', (select count(*) from public.job_openings j where j.company_id = p_company and j.status = 'open'),
        'cand_wait', (select count(*) from public.candidates c where c.company_id = p_company and c.stage in ('applied','screening','interview') and not coalesce(c.pool, false) and (c.created_at at time zone 'Asia/Riyadh')::date < td - 30 and (c.created_at at time zone 'Asia/Riyadh')::date > td - 365),
        'iv', coalesce((select jsonb_agg(jsonb_build_object('set', (s.created_at at time zone 'Asia/Riyadh')::date, 'd', (s.starts_at at time zone 'Asia/Riyadh')::date)) from public.interview_slots s where s.company_id = p_company and s.candidate_id is not null and s.starts_at >= now() and s.status <> 'cancelled'), '[]'::jsonb),
        'runs', coalesce((select jsonb_agg(distinct jsonb_build_object('ym', r.year || '-' || lpad(r.month::text, 2, '0'), 'pay', x.pay)) from public.payroll_runs r cross join lateral (select max(coalesce(z.pay_date, (make_date(z.year, z.month, 1) + interval '1 month - 1 day')::date)) pay
            from public.payroll_runs z where z.company_id = p_company and z.year = r.year and z.month = r.month and z.status <> 'draft') x where r.company_id = p_company and r.status <> 'draft' and x.pay >= td - 90), '[]'::jsonb)) from act);
    if p_full then o := o || jsonb_build_object('night', public.duty_night(p_company)); end if;
  end if;
  if sf then o := o || jsonb_build_object(
      'incidents', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'on', i.occurred_on, 'kind', i.kind, 'sev', i.severity, 'death', coalesce(i.outcome = 'death', false), 'place', i.place) order by i.occurred_on) from public.safety_incidents i
         where i.company_id = p_company and i.authority_on is null and i.kind <> 'damage' and i.occurred_on > td - 180), '[]'::jsonb),
      'sites', coalesce((select jsonb_agg(jsonb_build_object('id', w.id, 'name', w.name) order by w.name) from public.work_sites w where w.company_id = p_company), '[]'::jsonb),
      'noon', coalesce((select jsonb_agg(jsonb_build_object('site', q.s, 'n', q.n)) from (select e.work_site_id s, count(*) n from public.employees e join public.co_shifts(p_company) k on k.emp = e.id join public.shifts h on h.id = k.sid
         where e.company_id = p_company and e.work_site_id is not null and public.at_work(e.hire_date, e.end_date, td) and h.start_time < time '15:00' and (h.end_time > time '12:00' or h.end_time <= h.start_time) group by 1) q), '[]'::jsonb),
      'joined', coalesce((select jsonb_agg(x) from (select e.id, e.emp_no no, e.full_name name from public.employees e where e.company_id = p_company and e.hire_date between td - 90 and td and public.at_work(e.hire_date, e.end_date, td) order by e.hire_date desc limit 500) x), '[]'::jsonb)); end if;
  if lw then o := o || jsonb_build_object('cr', coalesce((select jsonb_agg(jsonb_build_object('no', d.doc_no, 'due', d.confirm_due)) from public.company_documents d where d.company_id = p_company and d.doc_type = 'cr' and d.confirm_due is not null), '[]'::jsonb),
      'cr_blank', (select count(*) from public.company_documents d where d.company_id = p_company and d.doc_type = 'cr' and d.confirm_due is null)); end if;
  if pv then o := o || (select jsonb_build_object('ropa', count(*), 'ropa_blank', count(*) filter (where ended_on is null and coalesce(btrim(retention), '') = ''), 'ropa_out', count(*) filter (where ended_on is null and transfer_outside)) from public.pdpl_ropa where company_id = p_company)
      || jsonb_build_object('breaches', coalesce((select jsonb_agg(jsonb_build_object('no', b.no, 'by', (b.notify_by at time zone 'Asia/Riyadh')::date)) from public.pdpl_breaches b where b.company_id = p_company and b.authority_notified_at is null and b.risk_level <> 'low' and b.status <> 'closed'), '[]'::jsonb),
      'dsr', coalesce((select jsonb_agg(jsonb_build_object('no', r.no, 'by', r.due_on)) from public.pdpl_requests r where r.company_id = p_company and r.status not in ('done','rejected')), '[]'::jsonb)); end if;
  if coalesce(p_company in (select public.grc_cos('cases')), false) and pv then o := o || jsonb_build_object('retal', jsonb_array_length(public.wb_retal(p_company))); end if;
  if op then o := o || jsonb_build_object('promos', (select count(*) from public.pos_promos p where p.company_id = p_company and p.active and coalesce(p.starts, td) <= td and coalesce(p.ends, td) >= td),
      'recalls', (select count(*) from public.stock_recalls r where r.company_id = p_company and r.authority_on is null and r.closed_at is null), 'vehicles', (select count(*) from public.vehicles v where v.company_id = p_company and v.active)); end if;
  return o;
end $$;

create or replace function public.duty_state(p_company uuid, p_full boolean default true) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare ar text[];
begin
  ar := array(select x from unnest(array['hr','safety','law','fin','privacy','ops']) x where p_company in (select public.duty_cos(x)) and (x not in ('hr','safety') or public.module_on(p_company, 'hr')));
  if cardinality(ar) = 0 then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('areas', to_jsonb(ar), 'facts', public.duty_facts(p_company, coalesce(p_full, true)),
    'rules', coalesce((select jsonb_object_agg(d.rule, jsonb_build_object('state', d.state, 'data', d.data, 'by', d.by_name, 'at', d.updated_at)) from public.company_duties d where d.company_id = p_company and public.duty_area(d.rule) = any(ar)), '{}'::jsonb),
    'log', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'rule', l.rule, 'employee_id', l.employee_id, 'emp_name', e.full_name, 'emp_no', e.emp_no, 'name', l.name, 'ref', l.ref, 'on_date', l.on_date, 'due_on', l.due_on, 'closed_on', l.closed_on, 'data', l.data, 'by', l.by_name) order by l.on_date desc, l.created_at desc)
      from public.duty_log l left join public.employees e on e.id = l.employee_id where l.company_id = p_company and public.duty_area(l.rule) = any(ar)), '[]'::jsonb));
end $$;

-- ================= the report of an incident on the national platform =================
alter table public.safety_incidents add column if not exists authority_on date, add column if not exists authority_ref text check (authority_ref is null or length(authority_ref) <= 100), add column if not exists investigator text check (investigator is null or length(investigator) <= 150);

-- ================= personal data: the extension and the five years =================
alter table public.pdpl_requests add column if not exists ext_on date, add column if not exists ext_why text check (ext_why is null or length(ext_why) <= 1000);
alter table public.pdpl_ropa add column if not exists ended_on date;
-- Article 3 of the regulation: 30 days, and one extension of no more than 30 by prior notice and a reason
create or replace function public.pdpl_ext_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'extended' and (tg_op = 'INSERT' or old.status is distinct from 'extended' or new.ext_on is distinct from old.ext_on or new.due_on is distinct from old.due_on) then
    if new.ext_on is null or coalesce(btrim(new.ext_why), '') = '' then raise exception 'سجّل تاريخ إشعار صاحب البيانات بالتمديد وسببه'; end if;
    if new.ext_on > new.received_on + 30 then raise exception 'يُشعر صاحب البيانات بالتمديد قبل انتهاء الثلاثين يوما'; end if;
    new.due_on := new.received_on + 60;
  end if;
  return new;
end $$;
drop trigger if exists pdpl_zext on public.pdpl_requests; create trigger pdpl_zext before insert or update on public.pdpl_requests for each row execute function public.pdpl_ext_guard();   -- after pdpl_guard, by name
-- Article 33: kept while the activity runs and five years after it ends
create or replace function public.pdpl_ropa_keep() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if exists(select 1 from public.companies c where c.id = old.company_id) and (old.ended_on is null or old.ended_on + interval '5 years' > public.riyadh_today()) then
    raise exception 'يُحفظ سطر السجل خمس سنوات بعد انتهاء النشاط. سجّل تاريخ انتهائه بدل حذفه'; end if;
  return old;
end $$;
drop trigger if exists pdpl_ropa_keep on public.pdpl_ropa; create trigger pdpl_ropa_keep before delete on public.pdpl_ropa for each row execute function public.pdpl_ropa_keep();

-- ================= the protected reporter =================
-- known only to who handles that report: no other screen says that this person reported anything
create table if not exists public.wb_protected (
  case_id uuid primary key references public.wb_cases(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade, since date not null default public.riyadh_today(), by_uid uuid, at timestamptz not null default now());
create index if not exists wb_protected_co on public.wb_protected(company_id); create index if not exists wb_protected_emp on public.wb_protected(employee_id);
alter table public.wb_protected enable row level security; revoke all on public.wb_protected from public, anon, authenticated;
drop policy if exists wb_protected_r on public.wb_protected; create policy wb_protected_r on public.wb_protected for select using (company_id in (select public.grc_cos('cases')) and public.wb_sees(case_id));
drop trigger if exists a0_ro_guard on public.wb_protected; create trigger a0_ro_guard before insert or update or delete on public.wb_protected for each row execute function public.ro_guard();
create or replace function public.wb_protect(p_id uuid, p_emp_no text) returns text language plpgsql security definer set search_path = public as $$
declare c public.wb_cases := public.wb_guard(p_id); e public.employees;
begin
  select * into e from public.employees x where x.company_id = c.company_id and x.emp_no = btrim(p_emp_no);
  if e.id is null then raise exception 'لا موظف بهذا الرقم الوظيفي'; end if;
  insert into public.wb_protected(case_id, company_id, employee_id, since, by_uid) values (c.id, c.company_id, e.id, c.created_on, auth.uid())
  on conflict (case_id) do update set employee_id = excluded.employee_id, by_uid = excluded.by_uid, at = now();
  return e.full_name;
end $$;
-- what happened to the protected person after the report: a penalty, or the end of service. Only the cases the caller handles
create or replace function public.wb_retal(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('case', q.case_id, 'no', q.no, 'kind', q.kind, 'on', q.d, 'name', q.full_name) order by q.d desc), '[]'::jsonb) from (
    select p.case_id, c.no, 'penalty' kind, n.occurred_on d, e.full_name from public.wb_protected p join public.wb_cases c on c.id = p.case_id join public.employees e on e.id = p.employee_id
      join public.penalties n on n.employee_id = p.employee_id and (n.created_at at time zone 'Asia/Riyadh')::date >= p.since where p.company_id = p_company and public.wb_sees(p.case_id)
    union all select p.case_id, c.no, 'end', e.end_date, e.full_name from public.wb_protected p join public.wb_cases c on c.id = p.case_id join public.employees e on e.id = p.employee_id and e.end_date >= p.since
      where p.company_id = p_company and public.wb_sees(p.case_id)) q $$;
create or replace function public.wb_protected_of(p_id uuid) returns text language plpgsql stable security definer set search_path = public as $$
declare c public.wb_cases := public.wb_guard(p_id);
begin return (select e.full_name || ' (' || e.emp_no || ')' from public.wb_protected p join public.employees e on e.id = p.employee_id where p.case_id = c.id); end $$;
create or replace function public.wb_retal_mine(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(p_company in (select public.grc_cos('cases') union select public.wb_indep_cos()), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return public.wb_retal(p_company);
end $$;

revoke all on function public.duty_area(text), public.duty_cos(text), public.duty_save(uuid, text, text, jsonb), public.duty_log_save(uuid, text, uuid, jsonb), public.duty_log_close(uuid, boolean), public.night_min(timestamptz, timestamptz),
  public.duty_night(uuid), public.duty_facts(uuid, boolean), public.duty_state(uuid, boolean), public.pdpl_ext_guard(), public.pdpl_ropa_keep(), public.wb_protect(uuid, text), public.wb_retal(uuid), public.wb_protected_of(uuid), public.wb_retal_mine(uuid) from public, anon, authenticated;
grant execute on function public.duty_save(uuid, text, text, jsonb), public.duty_log_save(uuid, text, uuid, jsonb), public.duty_log_close(uuid, boolean), public.duty_state(uuid, boolean), public.wb_protect(uuid, text), public.wb_protected_of(uuid), public.wb_retal_mine(uuid) to authenticated;
