-- 0382: four rules that fall due up to the end of January 2027 (owner's decision, 26 December 2026). Every figure was read on its official page on 27 December 2026.
--   1. tourism localization: decision 137440 of 21 April 2025, procedural guide tables 1 to 5 (from 22 April 2026, 3 January 2027, 2 January 2028)
--   2. government tenders: the papers of Art. 15 of the regulation of the new law (uqn.gov.sa/decisions-and-regulations/4002573): the missing document types
--   3. training disclosure: decision 3568 of 25 July 2023 and its guide (hrsd.gov.sa/sites/default/files/2023-08/19082023.pdf)
--   4. e-invoicing wave 25 (zatca.gov.sa/ar/MediaCenter/News/Pages/Wave25-E-invoicing.aspx): linking from 1 February 2027
-- Nothing is sent to an authority. Nothing is deleted.
create or replace function public.zz_p382(p_fn text, p_old text, p_new text) returns void language plpgsql set search_path = public as $$
declare o oid; d text; n int;
begin
  select p.oid into strict o from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_new in d) > 0 then return; end if;   -- already patched
  n := (length(d) - length(replace(d, p_old, ''))) / length(p_old);
  if n <> 1 then raise exception '0382: % found % times', p_fn, n; end if;
  execute replace(d, p_old, p_new);
end $$;
revoke all on function public.zz_p382(text, text, text) from public, anon, authenticated;

/* ================= the company's answers: one row per rule and year ================= */
create table if not exists public.rule_marks (
  company_id uuid not null references public.companies(id) on delete cascade,
  rule text not null check (rule in ('tourism', 'train', 'wave25')), year int not null default 0 check (year between 0 and 2100),
  answer text not null check (answer in ('yes', 'no', 'linked', 'draft', 'done')),
  detail jsonb not null default '{}' check (jsonb_typeof(detail) = 'object' and length(detail::text) <= 8000),
  by_uid uuid, by_name text, at timestamptz not null default now(),
  primary key (company_id, rule, year));
alter table public.rule_marks enable row level security;
revoke all on public.rule_marks from public, anon, authenticated;   -- read through the functions below: the wages somebody wrote are not for everybody who keeps the training
drop policy if exists rule_marks_r on public.rule_marks;
create policy rule_marks_r on public.rule_marks for select using (case when rule = 'wave25' then company_id in (select public.perm_cos('vat'))
  when rule = 'train' then company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_train'))
  else company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp')) end);
drop trigger if exists a0_ro_guard on public.rule_marks;
create trigger a0_ro_guard before insert or update or delete on public.rule_marks for each row execute function public.ro_guard();

-- may he see the wages: the payroll permission, and the pay not hidden from him (0358)
create or replace function public.rule_pay_ok(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.hr4_can(p_company, 'hr_pay') and not public.fp_nopay(p_company), false) $$;
-- who may answer: the whole company's matter, so never somebody limited to branches
create or replace function public.rule_mark_ok(p_company uuid, p_rule text) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(p_company in (select public.unscoped_cos()) and case p_rule when 'wave25' then public.fin_can(p_company, 'vat') when 'train' then public.hr4_can(p_company, 'hr_train')
    when 'tourism' then public.hr4_can(p_company, 'hr_emp') else false end, false) $$;

/* ================= 1. tourism localization ================= */
alter table public.loc_rules add column if not exists sector text check (sector in ('tourism'));   -- a decision for the establishments of one sector: read by its own report, never by a title alone
drop table if exists loc_src; create temp table loc_src as select x, i from jsonb_array_elements($LOC$[
{"code":"tour_reception","name_ar":"موظف استقبال","name_en":"Receptionist","tab":1,"pct":100,"from":"2026-04-22","jobs":[{"c":"422601","t":"موظف استقبال"}]},
{"code":"tour_hotel_reception","name_ar":"موظف استقبال فندق","name_en":"Hotel receptionist","tab":1,"pct":100,"from":"2026-04-22","jobs":[{"c":"422401","t":"موظف استقبال فندق"}]},
{"code":"tour_operator","name_ar":"مأمور سنترال","name_en":"Switchboard operator","tab":1,"pct":100,"from":"2026-04-22","jobs":[{"c":"422301","t":"مأمور سنترال"}]},
{"code":"tour_inquiry","name_ar":"كاتب استعلامات","name_en":"Enquiry clerk","tab":1,"pct":100,"from":"2026-04-22","jobs":[{"c":"422501","t":"كاتب استعلامات"}]},
{"code":"tour_branch_mgr","name_ar":"مدير فرع","name_en":"Branch manager","tab":2,"pct":70,"from":"2026-04-22","jobs":[{"c":"112008","t":"مدير فرع"}]},
{"code":"tour_hotel_ctrl_spec","name_ar":"أخصائي رقابة فندقية","name_en":"Hotel control specialist","tab":2,"pct":70,"from":"2026-04-22","jobs":[{"c":"263212","t":"أخصائي رقابة فندقية"}]},
{"code":"tour_guide","name_ar":"مرشد سياحي","name_en":"Tourist guide","tab":2,"pct":70,"from":"2026-04-22","jobs":[{"c":"511301","t":"مرشد سياحي"}]},
{"code":"tour_hotel_ctrl_mgr","name_ar":"مدير رقابة فنادق","name_en":"Hotel control manager","tab":2,"pct":70,"from":"2026-04-22","jobs":[{"c":"141103","t":"مدير رقابة فنادق"}]},
{"code":"tour_hotel_inspector","name_ar":"مراقب فنادق","name_en":"Hotel inspector","tab":2,"pct":70,"from":"2026-04-22","jobs":[{"c":"335904","t":"مراقب فنادق"}]},
{"code":"tour_services_inspector","name_ar":"مراقب خدمات عامة","name_en":"Public services inspector","tab":2,"pct":70,"from":"2026-04-22","jobs":[{"c":"335907","t":"مراقب خدمات عامة"}]},
{"code":"tour_purchasing_spec","name_ar":"أخصائي مشتريات","name_en":"Procurement specialist","tab":2,"pct":70,"from":"2026-04-22","jobs":[{"c":"243102","t":"أخصائي مشتريات"}]},
{"code":"tour_pr_spec","name_ar":"أخصائي علاقات عامة","name_en":"Public relations specialist","tab":2,"pct":70,"from":"2026-04-22","jobs":[{"c":"243202","t":"أخصائي علاقات عامة"}]},
{"code":"tour_guidance_spec","name_ar":"أخصائي إرشاد سياحي","name_en":"Tourist guidance specialist","tab":2,"pct":70,"from":"2026-04-22","jobs":[{"c":"263208","t":"أخصائي إرشاد سياحي"}]},
{"code":"tour_sales_spec","name_ar":"أخصائي مبيعات","name_en":"Sales specialist","tab":2,"pct":70,"from":"2026-04-22","jobs":[{"c":"243109","t":"أخصائي مبيعات"}]},
{"code":"tour_tourism_spec","name_ar":"أخصائي سياحة","name_en":"Tourism specialist","tab":2,"pct":70,"from":"2026-04-22","jobs":[{"c":"263211","t":"أخصائي سياحة"}]},
{"code":"tour_health_club","name_ar":"مضيف نادي صحي","name_en":"Health club attendant","tab":2,"pct":70,"from":"2026-04-22","jobs":[{"c":"514204","t":"مضيف نادي صحي"}]},
{"code":"tour_ticket_seller","name_ar":"بائع تذاكر","name_en":"Ticket seller","tab":3,"pct":50,"from":"2026-04-22","jobs":[{"c":"523002","t":"بائع تذاكر"}]},
{"code":"tour_organiser","name_ar":"منظم سياحي","name_en":"Tour organiser","tab":3,"pct":50,"from":"2026-04-22","jobs":[{"c":"333905","t":"منظم سياحي"}]},
{"code":"tour_development_spec","name_ar":"أخصائي تطوير سياحي","name_en":"Tourism development specialist","tab":3,"pct":50,"from":"2026-04-22","jobs":[{"c":"263207","t":"أخصائي تطوير سياحي"}]},
{"code":"tour_travel_clerk","name_ar":"كاتب تذاكر سفر","name_en":"Travel ticket clerk","tab":3,"pct":50,"from":"2026-04-22","jobs":[{"c":"422103","t":"كاتب تذاكر سفر"}]},
{"code":"tour_marketing_spec","name_ar":"أخصائي تسويق","name_en":"Marketing specialist","tab":3,"pct":50,"from":"2026-04-22","jobs":[{"c":"243110","t":"أخصائي تسويق"}]},
{"code":"tour_hospitality_spec","name_ar":"أخصائي فندقة","name_en":"Hospitality specialist","tab":3,"pct":50,"from":"2026-04-22","jobs":[{"c":"263210","t":"أخصائي فندقة"}]},
{"code":"tour_events","name_ar":"منسق فعاليات","name_en":"Events coordinator","tab":3,"pct":50,"from":"2026-04-22","jobs":[{"c":"333202","t":"منسق فعاليات"}]},
{"code":"tour_waiter","name_ar":"مضيف مطعم","name_en":"Restaurant host","tab":3,"pct":50,"from":"2026-04-22","jobs":[{"c":"513101","t":"مضيف مطعم"}]},
{"code":"tour_housekeeping","name_ar":"مشرف تنظيف وتدبير","name_en":"Cleaning and housekeeping supervisor","tab":3,"pct":50,"from":"2026-04-22","jobs":[{"c":"515101","t":"مشرف تنظيف وتدبير"}]},
{"code":"tour_agent","name_ar":"وكيل سياحي","name_en":"Tourist agent","tab":3,"pct":50,"from":"2026-04-22","jobs":[{"c":"333904","t":"وكيل سياحي"}]},
{"code":"tour_purchasing_rep","name_ar":"مندوب مشتريات","name_en":"Procurement representative","tab":3,"pct":50,"from":"2026-04-22","jobs":[{"c":"332302","t":"مندوب مشتريات"}]},
{"code":"tour_sales_rep","name_ar":"مندوب مبيعات","name_en":"Sales representative","tab":3,"pct":50,"from":"2026-04-22","jobs":[{"c":"332201","t":"مندوب مبيعات"}]},
{"code":"tour_cook","name_ar":"طاهي","name_en":"Cook","tab":4,"pct":30,"from":"2027-01-03","jobs":[{"c":"512001","t":"طاهي"}]},
{"code":"tour_managers","name_ar":"مجموعة المدراء","name_en":"The managers group","tab":5,"pct":50,"from":"2028-01-02","jobs":[{"c":"121310","t":"مدير تخطيط وتطوير"},{"c":"122104","t":"مدير مبيعات"},{"c":"141102","t":"مدير عمليات فندقة"},{"c":"121314","t":"مدير إدارة مشاريع"},{"c":"132114","t":"مدير عمليات تشغيل"},{"c":"141203","t":"مدير مطعم"},{"c":"122101","t":"مدير تجاري"},{"c":"132417","t":"مدير مشتريات"},{"c":"141205","t":"مدير خدمات أطعمة ومشروبات"},{"c":"122103","t":"مدير تسويق"},{"c":"141101","t":"مدير فندق"},{"c":"143902","t":"مدير وكالة سفر"}]}
]$LOC$::jsonb) with ordinality a(x, i);
insert into public.loc_rules(code, sort, name_ar, name_en, decision_no, decision_date, guide_url, phases, act, act_en, checked_on, sector)
select x->>'code', 100 + i, x->>'name_ar', x->>'name_en', '137440', '2025-04-21', 'https://www.hrsd.gov.sa/sites/default/files/2025-04/%D8%A7%D9%84%D8%AF%D9%84%D9%8A%D9%84%20%D8%A7%D9%84%D8%A7%D8%AC%D8%B1%D8%A7%D8%A6%D9%8A%20%D9%84%D9%82%D8%B1%D8%A7%D8%B1%20%D8%AA%D9%88%D8%B7%D9%8A%D9%86%20%D8%A7%D9%84%D9%82%D8%B7%D8%A7%D8%B9%20%D8%A7%D9%84%D8%B3%D9%8A%D8%A7%D8%AD%D9%8A_1.pdf',
  jsonb_build_array(jsonb_build_object('from', x->>'from', 'b', jsonb_build_array(jsonb_build_array(1, (x->>'pct')::int)), 'w', null)),
  'منشآت القطاع السياحي التي ترخصها وزارة السياحة', 'Tourism establishments licensed by the Ministry of Tourism', '2026-12-27', 'tourism' from loc_src
on conflict (code) do update set sort = excluded.sort, name_ar = excluded.name_ar, name_en = excluded.name_en, decision_no = excluded.decision_no, decision_date = excluded.decision_date, guide_url = excluded.guide_url,
  phases = excluded.phases, act = excluded.act, act_en = excluded.act_en, checked_on = excluded.checked_on, sector = excluded.sector;
insert into public.loc_jobs(code, occ, title, tkey) select x->>'code', j->>'c', j->>'t', public.loc_key(j->>'t') from loc_src, jsonb_array_elements(x->'jobs') j
on conflict (code, occ) do update set title = excluded.title, tkey = excluded.tkey;
drop table loc_src;
-- the profession decisions of 0349 keep their own link; a title may be under both, and the higher percentage applies (guide, 3.2)
select public.zz_p382('loc_title_set', 'from public.loc_rules where code = p_code)', 'from public.loc_rules where code = p_code and sector is null)');

create table if not exists public.loc_tour_titles (
  company_id uuid not null references public.companies(id) on delete cascade, tkey text not null check (length(tkey) between 1 and 200), title text not null,
  how text not null check (how in ('link', 'none', 'auto')), code text references public.loc_rules(code), check ((how = 'link') = (code is not null)),
  set_by uuid default auth.uid(), set_name text, set_at timestamptz not null default now(), primary key (company_id, tkey));
create index if not exists loc_tour_titles_code on public.loc_tour_titles(code);
alter table public.loc_tour_titles enable row level security;
revoke all on public.loc_tour_titles from public, anon, authenticated; grant select on public.loc_tour_titles to authenticated;
drop policy if exists loc_tour_titles_r on public.loc_tour_titles;
create policy loc_tour_titles_r on public.loc_tour_titles for select using (company_id in (select public.role_cos(array['owner','admin','hr'])) or company_id in (select public.perm_cos('hr_emp')) or company_id in (select public.perm_cos('hr_pay')));
drop trigger if exists a0_ro_guard on public.loc_tour_titles;
create trigger a0_ro_guard before insert or update or delete on public.loc_tour_titles for each row execute function public.ro_guard();

create or replace function public.loc_tour_set(p_company uuid, p_title text, p_code text) returns void language plpgsql security definer set search_path = public as $$
declare k text := public.loc_key(p_title); h text := case when p_code = 'auto' then 'auto' when nullif(p_code, '') is null then 'none' else 'link' end;
begin
  if not coalesce(public.hr4_can(p_company, 'hr_emp'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(k) not between 1 and 200 then raise exception 'اكتب المسمى'; end if;
  if h = 'link' and not exists(select 1 from public.loc_rules where code = p_code and sector = 'tourism') then raise exception 'المهنة غير موجودة'; end if;
  insert into public.loc_tour_titles(company_id, tkey, title, how, code, set_name) values (p_company, k, btrim(p_title), h, case when h = 'link' then p_code end, public.signer_name(p_company))
  on conflict (company_id, tkey) do update set title = excluded.title, how = excluded.how, code = excluded.code, set_by = (select auth.uid()), set_name = excluded.set_name, set_at = now();
end $$;

-- the decision counts each profession by itself and the managers of table 5 as one group; a list is required only from its own date.
-- A Saudi under the wage of a profession decision (0349) is not counted here either (guide, question 6).
create or replace function public.tourism_core(p_company uuid, p_day date, p_un boolean) returns jsonb language sql stable security definer set search_path = public as $$
  with staff as materialized (select e.id, e.job_title, e.is_saudi, e.basic, e.housing, e.transport from public.employees e
      where e.company_id = p_company and e.hire_date <= p_day and (e.end_date is null or e.end_date >= p_day) and (p_un or coalesce(public.emp_branch_ok(p_company, e.id), false))),
  ttl as materialized (select t.job_title, case when lk.how in ('link', 'none') then lk.code else j.code end code, coalesce(lk.how in ('link', 'none'), false) linked, public.prof_rule_of(p_company, t.job_title, p_day) r
      from (select distinct coalesce(job_title, '') job_title from staff) t left join public.loc_tour_titles lk on lk.company_id = p_company and lk.tkey = public.loc_key(t.job_title)
      left join lateral (select x.code from public.loc_jobs x join public.loc_rules o on o.code = x.code and o.sector = 'tourism' where x.tkey = public.loc_key(t.job_title) limit 1) j on true),
  emp as (select t.code, e.is_saudi, (t.r).min_wage floor, case when (t.r).wage_basis = 'gross' then e.basic + e.housing + e.transport + coalesce((select sum(x.amount) from public.employee_allowances x where x.employee_id = e.id
             and x.start_on <= p_day and (x.end_on is null or x.end_on >= p_day)), 0) else e.basic + e.housing end wage
      from staff e join ttl t on t.job_title = coalesce(e.job_title, '') where t.code is not null),
  grp as (select code, count(*)::int n, count(*) filter (where is_saudi)::int s, count(*) filter (where is_saudi and coalesce(wage >= floor, true))::int c from emp group by code),
  r1 as (select g.*, o.name_ar, o.name_en, o.sort, ph, coalesce(ph, public.loc_next(o.phases, p_day)) p from grp g join public.loc_rules o on o.code = g.code cross join lateral (select public.loc_phase(o.phases, p_day) ph) z)
  select jsonb_build_object(
    'rows', coalesce((select jsonb_agg(jsonb_build_object('code', code, 'name', name_ar, 'name_en', name_en, 'on', ph is not null, 'from', p->>'from', 'pct', public.loc_pct(p, n), 'total', n, 'saudis', s, 'counted', c,
        'required', public.loc_required(n, public.loc_pct(p, n)), 'need', greatest(public.loc_required(n, public.loc_pct(p, n)) - c, 0),
        'other', (select jsonb_build_object('name', (t.r).profession, 'pct', (t.r).loc_pct, 'min', (t.r).min_staff) from ttl t where t.code = r1.code and (t.r).id is not null and (t.r).loc_pct > public.loc_pct(p, n) order by (t.r).loc_pct desc limit 1)) order by ph is null, sort) from r1), '[]'::jsonb),
    'unmatched', coalesce((select jsonb_agg(jsonb_build_object('title', job_title, 'n', n) order by n desc, job_title) from (select e.job_title, count(*) n from staff e join ttl t on t.job_title = e.job_title
        where btrim(e.job_title) <> '' and t.code is null and not t.linked group by e.job_title order by count(*) desc, e.job_title limit 100) u), '[]'::jsonb)) $$;

create or replace function public.tourism_loc(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare ind text; a text;
begin
  if not public.rule_pay_ok(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;   -- who is counted tells who is paid under a figure
  select c.industry into ind from public.companies c where c.id = p_company;
  if ind is distinct from 'hospitality' then return jsonb_build_object('on', false); end if;
  select m.answer into a from public.rule_marks m where m.company_id = p_company and m.rule = 'tourism' and m.year = 0;
  if a = 'no' then return jsonb_build_object('on', false, 'answer', a, 'can', public.rule_mark_ok(p_company, 'tourism')); end if;
  return public.tourism_core(p_company, public.riyadh_today(), p_company in (select public.unscoped_cos())) || jsonb_build_object('on', true, 'whole', p_company in (select public.unscoped_cos()), 'answer', a, 'can', public.rule_mark_ok(p_company, 'tourism'));
end $$;

/* ================= 2. the papers of a government tender ================= */
alter table public.company_documents drop constraint if exists company_documents_doc_type_check;
alter table public.company_documents add constraint company_documents_doc_type_check check (doc_type in ('cr','municipal','chamber','civil_defense','lease','insurance','zakat','gosi','saudization','vat','other',
  'contractors','engineers','classification','local_content','wage_cert','sme','activity_licence'));
-- the commercial register has no end date any more: its data are confirmed every year (law M/83, Art. 11), and it is suspended 90 days after a confirmation that fell due (Art. 15): uqn.gov.sa/details?p=26565
alter table public.company_documents add column if not exists confirm_due date;

/* ================= 3. the yearly training disclosure ================= */
alter table public.trainings add column if not exists kind text check (kind in ('course','workshop','lecture','elearning','study','mentoring','ojt','rotation'));   -- the guide's table of training kinds
alter table public.trainings add column if not exists measure numeric(6,1) check (measure >= 0);   -- study: credit hours; on the job and rotation: working days
-- the time of one training unit (guide, instruction 3); null = what it needs was not written
create or replace function public.train_units(p_kind text, p_hours numeric, p_measure numeric) returns numeric language sql immutable set search_path = public as $$
  select case when p_kind in ('course','workshop','lecture','mentoring') then p_hours / 2 when p_kind = 'elearning' then p_hours / 4 when p_kind = 'study' then p_measure * 2 when p_kind in ('ojt','rotation') then p_measure / 2.5 end $$;
-- the average number of workers between two days: the days each was employed over the days of the period
create or replace function public.train_avg(p_company uuid, p_from date, p_to date) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sum(least(coalesce(e.end_date, p_to), p_to) - greatest(e.hire_date, p_from) + 1), 0)::numeric / greatest(p_to - p_from + 1, 1)
    from public.employees e where e.company_id = p_company and e.hire_date <= p_to and (e.end_date is null or (e.end_date >= p_from and e.end_date >= e.hire_date)) $$;

-- the disclosure a day belongs to: from 15 December the year that is ending, until 14 December the year before. Its last day is 31 January.
create or replace function public.train_due_core(p_company uuid, p_day date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare y int := extract(year from p_day + 17)::int - 1; due date := make_date(extract(year from p_day + 17)::int, 1, 31);
begin
  if exists(select 1 from public.rule_marks m where m.company_id = p_company and m.rule = 'train' and m.year = y and m.answer = 'done') then return null; end if;
  if not exists(select 1 from public.companies c where c.id = p_company and (c.created_at at time zone 'Asia/Riyadh')::date <= due) then return null; end if;   -- it joined after that date
  if public.train_avg(p_company, make_date(y, 1, 1), least(p_day, make_date(y, 12, 31))) < 50 then return null; end if;
  return jsonb_build_object('year', y, 'due', due, 'days', due - p_day);
end $$;
create or replace function public.train_due(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.rule_mark_ok(p_company, 'train') then return null; end if;
  return public.train_due_core(p_company, public.riyadh_today());
end $$;

-- the wages of a year and ONE answer about them: complete, or what is left out. Complete = nothing at all is left out.
-- Added: every approved payroll of a month (one for each pay group, 0337: nobody stands in two of them), at the amount its journal entry takes to wages, and approved
-- weekly pay (0179), a week in the year it ends. Left out, and so named: a payroll or a week still a draft; a person employed on any day of a month (a daily worker: of a week)
-- without approved pay for it, by group when the group has no payroll at all; every settlement that holds the last wage and every off-cycle payroll, approved or draft. Not left out, because no wage was
-- due: a stretch wholly on approved unpaid leave, and a week without work. A joiner paid for those days in the next month's payroll of the same year (arrears) has his pay in the total.
-- Pay of people abroad (0298) is outside: they are neither in the employee file nor in the average of workers.
create or replace function public.train_wages(p_company uuid, p_year int, p_to date) returns table(total numeric, left_out jsonb) language sql stable security definer set search_path = public as $$
  with runs as materialized (select r.id, r.month m, r.group_id g, r.status <> 'draft' ok from public.payroll_runs r where r.company_id = p_company and r.year = p_year and r.month <= extract(month from p_to)),
  -- a cancelled fine given back in a payroll is no wage (0375 fines_back, here for all lines at once)
  back as materialized (select i.settled_run r, i.employee_id e, sum(i.amount) v from public.pay_retro_items i join runs on runs.id = i.settled_run where i.company_id = p_company and i.acc = '2450' and i.status = 'approved' group by 1, 2),
  paid as materialized (select r.m, l.employee_id e, r.ok, l.arrears_days ad, l.gross + l.arrears + l.overtime + l.bonus - l.absence - l.att_absence - l.late_deduction - l.sick_deduction - l.damages - coalesce(b.v, 0) amt
      from runs r join public.payroll_lines l on l.run_id = r.id left join back b on b.r = r.id and b.e = l.employee_id),
  wks as materialized (select w.id, w.week_start d, extract(month from w.week_end)::int m, w.status <> 'draft' ok from public.wage_weeks w where w.company_id = p_company and w.week_end between make_date(p_year, 1, 1) and p_to),
  wl as materialized (select w.d, w.m, w.ok, l.employee_id e, l.gross from wks w join public.wage_week_lines l on l.week_id = w.id),
  mon as (select m, make_date(p_year, m, 1) ms, least((make_date(p_year, m, 1) + interval '1 month - 1 day')::date, p_to) me from generate_series(1, extract(month from p_to)::int) m),
  staff as materialized (select e.id, e.pay_group_id g, e.pay_basis = 'daily' daily, e.hire_date h, e.end_date x from public.employees e
      where e.company_id = p_company and e.hire_date <= p_to and (e.end_date is null or (e.end_date >= make_date(p_year, 1, 1) and e.end_date >= e.hire_date))),
  st as materialized (select f.employee_id e, f.end_date, f.status = 'draft' dr from public.final_settlements f where f.company_id = p_company and f.status <> 'cancelled' and f.wage_in and f.end_date between make_date(p_year, 1, 1) and p_to),
  ul as materialized (select q.employee_id e, range_agg(daterange(q.from_date, q.to_date, '[]')) r from public.requests q where q.company_id = p_company and q.kind = 'leave' and q.sub = 'unpaid' and q.status = 'approved'
      and q.from_date <= q.to_date and q.from_date <= p_to and q.to_date >= make_date(p_year, 1, 1) group by 1),
  -- the days a person was paid by the week, before he was put on a monthly wage
  wr as materialized (select l.employee_id e, range_agg(daterange(coalesce(l.pay_from, w.week_start), coalesce(l.pay_to, w.week_end), '[]')) r from public.wage_weeks w join public.wage_week_lines l on l.week_id = w.id
      where w.company_id = p_company and w.week_end >= make_date(p_year, 1, 1) and w.week_start <= p_to group by 1),
  -- a month of a person: from his first to his last day in it, without a line in any payroll of it
  pm as (select s.id, s.g, mon.m, greatest(s.h, mon.ms) a, least(coalesce(s.x, mon.me), mon.me) z, s.h > mon.ms or s.x < mon.me part from staff s join mon on s.h <= mon.me and (s.x is null or s.x >= mon.ms) where not s.daily),
  miss as materialized (select pm.* from pm left join ul on ul.e = pm.id left join wr on wr.e = pm.id where not exists(select 1 from paid p where p.m = pm.m and p.e = pm.id) and not exists(select 1 from paid p where p.m = pm.m + 1 and p.e = pm.id and p.ok and p.ad > 0 and p.ad >= least(pm.z - pm.a, 29))
      and not exists(select 1 from st where st.e = pm.id and st.end_date between pm.a and pm.z) and not (coalesce(ul.r, '{}') + coalesce(wr.r, '{}')) @> daterange(pm.a, pm.z, '[]')),
  -- a week of a daily worker, the same
  wd as (select gs::date d from generate_series(make_date(p_year, 1, 1) - extract(dow from make_date(p_year, 1, 1))::int, p_to - 6, interval '7 days') gs where gs::date + 6 >= make_date(p_year, 1, 1)),
  wm as (select distinct wd.d from wd join staff s on s.daily and s.h <= wd.d + 6 and (s.x is null or s.x >= wd.d) left join ul on ul.e = s.id where not exists(select 1 from wl where wl.d = wd.d and wl.e = s.id)
      and not exists(select 1 from paid p where p.m = extract(month from wd.d + 6)::int and p.e = s.id) and not exists(select 1 from st where st.e = s.id and st.end_date between wd.d and wd.d + 6)
      and not coalesce(ul.r @> daterange(greatest(s.h, wd.d), least(coalesce(s.x, wd.d + 6), wd.d + 6), '[]'), false)),
  o as (select 1 k, r.m, 'draft' st, r.g, 1 n from runs r where not r.ok
    union all select 2, q.m, 'none', q.g, 1 from (select distinct miss.m, miss.g from miss where not exists(select 1 from runs r where r.m = miss.m and r.g is not distinct from miss.g)) q
    union all select 3, miss.m, case when miss.part then 'part' else 'out' end, null, count(*)::int from miss where exists(select 1 from runs r where r.m = miss.m and r.g is not distinct from miss.g) group by miss.m, miss.part
    union all select 4, w.m, 'wdraft', null, count(distinct w.d)::int from wl w where not w.ok and w.gross > 0 group by w.m
    union all select 5, extract(month from wm.d + 6)::int, 'wnone', null, count(*)::int from wm group by 2
    union all select 6, null, case when st.dr then 'fsdraft' else 'fs' end, null, count(*)::int from st group by st.dr
    union all select 7, null, case when c.status = 'draft' then 'ocdraft' else 'oc' end, null, count(*)::int from public.pay_oc_runs c where c.company_id = p_company and c.year = p_year and c.month <= extract(month from p_to)
      -- a run that only pays settlements speaks through them
      and (c.kind <> 'settlement' or exists(select 1 from public.pay_oc_lines l where l.run_id = c.id and not exists(select 1 from public.final_settlements f where f.employee_id = l.employee_id and f.status <> 'cancelled'))) group by c.status = 'draft')
  select (select coalesce(sum(amt), 0) from paid where ok) + (select coalesce(sum(gross), 0) from wl where ok),
    coalesce((select jsonb_agg(jsonb_build_object('m', o.m, 'st', o.st, 'n', o.n, 'group', g.name, 'group_en', g.name_en) order by o.m nulls last, o.k, g.name nulls first, o.st) from o left join public.pay_groups g on g.id = o.g), '[]'::jsonb) $$;

create or replace function public.train_disclosure(p_company uuid, p_year int) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today(); d1 date; d2 date; av numeric; pay boolean;
begin
  if not coalesce(public.hr4_can(p_company, 'hr_train'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not public.rule_mark_ok(p_company, 'train') then raise exception 'الإفصاح عن المنشأة كلها، فيُعده من يرى كل الفروع' using errcode = '42501'; end if;
  if p_year is null or p_year not between 2023 and extract(year from td)::int then raise exception 'السنة غير صحيحة'; end if;
  d1 := make_date(p_year, 1, 1); d2 := least(td, make_date(p_year, 12, 31)); av := public.train_avg(p_company, d1, d2); pay := public.rule_pay_ok(p_company);
  return (with t as materialized (select x.*, public.train_units(x.kind, x.hours, x.measure) u from public.trainings x where x.company_id = p_company and coalesce(x.end_date, x.start_date) between d1 and d2),
    att as materialized (select a.training_id, a.employee_id, a.status, e.is_saudi, t.kind, t.hours, t.u from public.training_attendees a join t on t.id = a.training_id join public.employees e on e.id = a.employee_id and e.company_id = p_company),
    -- the guide counts a study for Saudi workers only
    per as (select att.employee_id, att.is_saudi, sum(case when att.kind = 'study' and not att.is_saudi then 0 else att.u end) u, bool_or(att.u is null and (att.kind is distinct from 'study' or att.is_saudi)) unk from att where att.status = 'completed' group by 1, 2),
    el as (select distinct c.employee_id, e.is_saudi from public.course_attempts c join public.employees e on e.id = c.employee_id and e.company_id = p_company where c.company_id = p_company and c.passed and (c.taken_at at time zone 'Asia/Riyadh')::date between d1 and d2),
    opn as (select att.training_id, count(*) n from att where att.status = 'enrolled' group by 1),
    own as (select nullif(m.detail->>'wages', '')::numeric v from public.rule_marks m where m.company_id = p_company and m.rule = 'train' and m.year = p_year and pay),
    -- the one answer: the figure to use is the user's own, else Waad's when nothing is left out of it; without one no share is worked out
    wag as materialized (select w.total, w.left_out, w.left_out = '[]' ok, (select v from own) own, coalesce((select v from own), case when w.left_out = '[]' then w.total end) used from public.train_wages(p_company, p_year, d2) w where pay),
    pl as (select * from public.training_plans p where p.company_id = p_company and p.year = p_year + 1 and p.status <> 'cancelled')
    select jsonb_build_object('year', p_year, 'from', d1, 'to', d2, 'ended', d2 = make_date(p_year, 12, 31), 'avg', round(av, 1), 'over', av >= 50, 'pay', pay,
      'saudi', (select count(*) from per where is_saudi), 'other', (select count(*) from per where not is_saudi),
      'el_saudi', (select count(*) from el where is_saudi), 'el_other', (select count(*) from el where not is_saudi),
      'hours', (select coalesce(sum(att.hours), 0) from att where att.status = 'completed'),
      'cost', (select coalesce(sum(t.cost), 0) from t),
      'low', jsonb_build_object('saudi', (select count(*) from per where is_saudi and not unk and u < 8), 'other', (select count(*) from per where not is_saudi and not unk and u < 8)),
      'unknown', jsonb_build_object('saudi', (select count(*) from per where is_saudi and unk and coalesce(u, 0) < 8), 'other', (select count(*) from per where not is_saudi and unk and coalesce(u, 0) < 8)),
      'kinds', coalesce((select jsonb_agg(jsonb_build_object('kind', k.kind, 'n', k.n, 'saudi', k.s, 'other', k.o) order by k.kind nulls last) from (select t.kind, count(*) n, coalesce(max(c.s), 0) s, coalesce(max(c.o), 0) o from t left join (select att.kind, count(distinct att.employee_id) filter (where att.is_saudi) s,
          count(distinct att.employee_id) filter (where not att.is_saudi) o from att where att.status = 'completed' group by att.kind) c on c.kind is not distinct from t.kind group by t.kind) k), '[]'::jsonb),
      'gaps', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'title', t.title, 'title_en', t.title_en, 'kind', t.kind is null, 'hours', t.hours is null, 'measure', t.kind in ('study', 'ojt', 'rotation') and t.measure is null, 'cost', t.cost = 0,
          'open', coalesce(o.n, 0)) order by t.start_date)
        from t left join opn o on o.training_id = t.id where t.kind is null or t.hours is null or (t.kind in ('study', 'ojt', 'rotation') and t.measure is null) or t.cost = 0 or o.n > 0), '[]'::jsonb),
      'wage', (select jsonb_build_object('total', w.total, 'complete', w.ok, 'left', w.left_out, 'own', w.own, 'used', w.used, 'pct', case when w.used > 0 then round((select coalesce(sum(t.cost), 0) from t) * 100 / w.used, 2) end) from wag w),
      'tamheer', (select count(*) from public.support_programs s where s.company_id = p_company and s.program = 'tamheer' and s.start_on <= d2 and s.end_on >= d1),
      'plan', (select jsonb_build_object('n', count(*), 'people', sum(participants), 'no_people', count(*) filter (where participants is null), 'budget', sum(budget), 'no_budget', count(*) filter (where budget is null),
          'titles', coalesce(jsonb_agg(jsonb_build_object('t', title, 'e', title_en) order by quarter nulls last, title), '[]'::jsonb)) from pl),
      'mark', (select jsonb_build_object('answer', m.answer, 'detail', case when pay then m.detail else m.detail - array['wages', 'n_wages'] end, 'by', m.by_name, 'at', m.at) from public.rule_marks m where m.company_id = p_company and m.rule = 'train' and m.year = p_year)));
end $$;

/* ================= 4. e-invoicing, wave 25 ================= */
-- linked = the company or one of its branches is linked in production; a trial link (simulation) is not
create or replace function public.wave25_linked(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.zatca_settings s where s.company_id = p_company and s.enabled and s.env = 'production')
      or exists(select 1 from public.zatca_units u where u.company_id = p_company and u.enabled and u.env = 'production') $$;
-- the bell's line: nothing is added up here
create or replace function public.wave25_alert(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a text; due date := '2027-02-01';
begin
  if not public.rule_mark_ok(p_company, 'wave25') or public.wave25_linked(p_company) then return '[]'; end if;
  select m.answer into a from public.rule_marks m where m.company_id = p_company and m.rule = 'wave25' and m.year = 0;
  if a in ('no', 'linked') or (a is null and not exists(select 1 from public.companies c where c.id = p_company and coalesce(btrim(c.vat_no), '') <> '')) then return '[]'; end if;
  return jsonb_build_array(jsonb_build_object('kind', 'wave25', 'name', coalesce(a, 'ask'), 'due', due, 'days', due - public.riyadh_today()));
end $$;
select public.zz_p382('tax_alerts', 'return coalesce((select jsonb_agg(x order by', 'out := out || public.wave25_alert(p_company);
  return coalesce((select jsonb_agg(x order by');

create or replace function public.wave25_state(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare m public.rule_marks; ln boolean;
begin
  if not coalesce(public.fin_can(p_company, 'vat'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  ln := public.wave25_linked(p_company);
  if ln or not public.rule_mark_ok(p_company, 'wave25') then return jsonb_build_object('linked', ln, 'can', false); end if;
  select * into m from public.rule_marks x where x.company_id = p_company and x.rule = 'wave25' and x.year = 0;
  return jsonb_build_object('linked', false, 'can', true, 'vat_no', exists(select 1 from public.companies c where c.id = p_company and coalesce(btrim(c.vat_no), '') <> ''), 'answer', m.answer, 'by', m.by_name, 'at', m.at,
    -- what Waad holds of each year: null = nothing
    'years', (select jsonb_agg(jsonb_build_object('year', y, 'std', s.std, 'zero', s.zero) order by y) from generate_series(2022, 2025) y cross join lateral (
        select round(sum(r.amount + r.adj) filter (where r.box = 's_std'), 2) std, round(sum(r.amount + r.adj) filter (where r.box in ('s_zero', 's_export', 's_citizen')), 2) zero
          from public.vat_return_rows(p_company, make_date(y, 1, 1), make_date(y, 12, 31), null, false) r where r.box in ('s_std', 's_zero', 's_export', 's_citizen')) s));
end $$;

/* ================= the answer itself ================= */
create or replace function public.rule_mark_set(p_company uuid, p_rule text, p_year int, p_answer text, p_detail jsonb default '{}') returns void language plpgsql security definer set search_path = public as $$
declare d jsonb := coalesce(p_detail, '{}'::jsonb); k text; v jsonb;
begin
  if not public.rule_mark_ok(p_company, p_rule) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not coalesce(case p_rule when 'tourism' then p_year = 0 and p_answer in ('yes', 'no') when 'wave25' then p_year = 0 and p_answer in ('yes', 'no', 'linked')
      when 'train' then p_year between 2023 and extract(year from public.riyadh_today())::int and p_answer in ('draft', 'done') end, false) then raise exception 'الإجابة غير صحيحة'; end if;
  if jsonb_typeof(d) <> 'object' or (p_rule <> 'train' and d <> '{}'::jsonb) then raise exception 'البيانات غير صحيحة'; end if;
  for k, v in select * from jsonb_each(d) loop   -- what the user fills in himself: people, money, and the kinds of training in words
    if k ~ '^(st|gr|n_wk|n_st|n_gr)_(s|o)$' and jsonb_typeof(v) = 'number' and v::text ~ '^[0-9]{1,6}$' then continue; end if;
    if k in ('wages', 'n_budget', 'n_wages') and jsonb_typeof(v) = 'number' and v::text::numeric between 0 and 1000000000000 then continue; end if;
    if k in ('kinds', 'n_kinds') and jsonb_typeof(v) = 'string' and length(v #>> '{}') <= 1000 then continue; end if;
    raise exception 'البيانات غير صحيحة';
  end loop;
  if p_rule = 'train' and not public.rule_pay_ok(p_company) then   -- what he is not shown stays as it was
    d := coalesce((select jsonb_object_agg(x.key, x.value) from public.rule_marks m, jsonb_each(m.detail) x where m.company_id = p_company and m.rule = 'train' and m.year = p_year and x.key in ('wages', 'n_wages')), '{}'::jsonb) || (d - array['wages', 'n_wages']);
  end if;
  insert into public.rule_marks(company_id, rule, year, answer, detail, by_uid, by_name) values (p_company, p_rule, p_year, p_answer, d, (select auth.uid()), public.signer_name(p_company))
  on conflict (company_id, rule, year) do update set answer = excluded.answer, detail = excluded.detail, by_uid = excluded.by_uid, by_name = excluded.by_name, at = now();
end $$;

revoke all on function public.rule_mark_ok(uuid, text), public.rule_pay_ok(uuid), public.tourism_core(uuid, date, boolean), public.train_units(text, numeric, numeric), public.train_avg(uuid, date, date), public.train_wages(uuid, int, date), public.train_due_core(uuid, date),
  public.wave25_linked(uuid), public.wave25_alert(uuid) from public, anon, authenticated;
revoke all on function public.loc_tour_set(uuid, text, text), public.tourism_loc(uuid), public.train_due(uuid), public.train_disclosure(uuid, int), public.wave25_state(uuid), public.rule_mark_set(uuid, text, int, text, jsonb) from public, anon, authenticated;
grant execute on function public.loc_tour_set(uuid, text, text), public.tourism_loc(uuid), public.train_due(uuid), public.train_disclosure(uuid, int), public.wave25_state(uuid), public.rule_mark_set(uuid, text, int, text, jsonb) to authenticated;
drop function public.zz_p382(text, text, text);
