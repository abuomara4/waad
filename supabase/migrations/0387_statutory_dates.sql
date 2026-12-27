-- 0387 — the statutory HR dates ahead, measured on THIS company (owner, 27 December 2026: «تأكد من هذي وظفها»). Shown in #/compliance and #/calendar.
--   No second copy of a figure: localization dates come from loc_rules (0349, 0382), Nitaqat from hr4_nit_phases (0299), the pension steps from gosi_annuity (0109).
--   stat_dates holds only what no other table holds, each row with its official source. Next year's dates = new rows here, or a new phase in those places.
--   Work permits: hrsd.gov.sa, announced 30 June 2026, read 27 December 2026: until 31 December 2026 for workers whose permit expired more than 12 months ago
--   and workers issued none more than 6 months after joining; then «the prescribed statutory procedures». The ministry names no figure or penalty, so neither does Waad.
-- Waad only counts and reminds: the permit is renewed or issued on Qiwa by the company.
create table if not exists public.stat_dates (
  code text primary key check (code ~ '^[a-z0-9_]{3,40}$'), kind text not null check (kind in ('permit', 'gosi')), on_date date not null,
  title_ar text not null, title_en text not null, text_ar text not null, text_en text not null,
  detail jsonb not null default '{}' check (jsonb_typeof(detail) = 'object'),   -- permit: expired_months, none_months
  sources jsonb not null check (jsonb_typeof(sources) = 'array' and jsonb_array_length(sources) > 0),   -- [{ar, en, url}]
  checked_on date not null);
alter table public.stat_dates enable row level security;
revoke all on public.stat_dates from public, anon, authenticated; grant select on public.stat_dates to authenticated;
drop policy if exists stat_dates_r on public.stat_dates; create policy stat_dates_r on public.stat_dates for select to authenticated using (true);
-- the view-only guard of 0384, as on every table without a company
drop trigger if exists a0_view_guard on public.stat_dates;
create trigger a0_view_guard before insert or update or delete on public.stat_dates for each row when (coalesce(current_setting('waad.vw', true), '') <> '') execute function public.view_guard('-');

insert into public.stat_dates(code, kind, on_date, title_ar, title_en, text_ar, text_en, detail, sources, checked_on) values
 ('permit_2026', 'permit', '2026-12-31', 'آخر يوم لتصحيح أوضاع رخص العمل', 'Last day to correct work permits',
  'تنتهي المهلة لمن انتهت رخصة عمله منذ أكثر من 12 شهرا، ولمن مضى على انضمامه أكثر من 6 أشهر ولم تصدر له رخصة. التجديد والإصدار في منصة قوى.',
  'The period ends for workers whose permit expired more than 12 months ago, and for those who joined more than 6 months ago and were issued none. Renew or issue on Qiwa.',
  '{"expired_months": 12, "none_months": 6}',
  '[{"ar": "إعلان وزارة الموارد البشرية والتنمية الاجتماعية", "en": "Announcement of the Ministry of Human Resources and Social Development", "url": "https://www.hrsd.gov.sa/media-center/news/%D8%AA%D9%85%D8%AF%D8%AF-%D9%85%D9%87%D9%84%D8%A9-%D8%AA%D8%B5%D8%AD%D9%8A%D8%AD-%D8%A3%D9%88%D8%B6%D8%A7%D8%B9-%D8%B1%D8%AE%D8%B5-%D8%A7%D9%84%D8%B9%D9%85%D9%84"}]', '2026-12-27'),
 ('gosi_2027', 'gosi', '2027-07-01', 'زيادة اشتراك التأمينات في النظام الجديد', 'GOSI contributions rise under the new law',
  'يزيد اشتراك المعاشات على الموظف وعلى المنشأة لمن يشملهم نظام التأمينات الجديد.', 'The pension contribution rises for the employee and the employer, for those under the new Social Insurance Law.', '{}',
  '[{"ar": "المؤسسة العامة للتأمينات الاجتماعية", "en": "General Organization for Social Insurance", "url": "https://awareness.gosi.gov.sa/journey3.html"}]', '2026-12-27'),
 ('gosi_2028', 'gosi', '2028-07-01', 'زيادة اشتراك التأمينات في النظام الجديد', 'GOSI contributions rise under the new law',
  'يزيد اشتراك المعاشات على الموظف وعلى المنشأة لمن يشملهم نظام التأمينات الجديد.', 'The pension contribution rises for the employee and the employer, for those under the new Social Insurance Law.', '{}',
  '[{"ar": "المؤسسة العامة للتأمينات الاجتماعية", "en": "General Organization for Social Insurance", "url": "https://awareness.gosi.gov.sa/journey3.html"}]', '2026-12-27')
on conflict (code) do update set kind = excluded.kind, on_date = excluded.on_date, title_ar = excluded.title_ar, title_en = excluded.title_en, text_ar = excluded.text_ar, text_en = excluded.text_en,
  detail = excluded.detail, sources = excluded.sources, checked_on = excluded.checked_on;

-- one array, by date. p_un = the whole company (else the caller's branches), p_pay = may see wages, p_people = with the names.
-- The staff are today's. Without p_pay a Saudi is counted whatever his wage, and what only wages tell is left out («hidden»).
create or replace function public.stat_dates_core(p_company uuid, p_day date, p_un boolean, p_pay boolean, p_people boolean) returns jsonb language sql stable security definer set search_path = public as $$
  with lim as (select p_day a, p_day + 400 z),
  staff as materialized (select e e, e.id, e.emp_no, e.full_name, e.job_title, e.is_saudi, e.hire_date, coalesce(e.sponsorship, '') sp, e.basic, e.housing, e.basic + e.housing wage from public.employees e
     where e.company_id = p_company and e.hire_date <= p_day and (e.end_date is null or e.end_date >= p_day)
       and (p_un or (e.company_id, e.id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_))),
  -- 1. localization decisions of the professions
  ph as materialized (select r.code, r.sort, r.name_ar, r.name_en, r.decision_no, r.guide_url, r.phases, x p, (x->>'from')::date d from public.loc_rules r, jsonb_array_elements(r.phases) x, lim
     where r.sector is null and (x->>'from')::date between lim.a and lim.z),
  -- only the pairs of a title and a day that a decision of that day may name: the two functions below are asked of those alone
  ttl as materialized (select t.t, k.k from (select distinct job_title t from staff where job_title is not null) t cross join lateral (select public.loc_key(t.t) k) k),
  par as materialized (select distinct ttl.t, ph.d from ttl join (select tkey, code from public.loc_jobs union select tkey, code from public.loc_titles where company_id = p_company and code is not null) j on j.tkey = ttl.k join ph on ph.code = j.code),
  own as materialized (select par.t, par.d, l.code from par cross join lateral public.loc_of(p_company, par.t, par.d) l where exists(select 1 from ph where ph.d = par.d and ph.code = l.code)),
  td as materialized (select own.*, public.prof_rule_of(p_company, own.t, own.d) r from own),
  cnt as (select td.d, td.code, count(*)::int n, count(*) filter (where s.is_saudi)::int s, count(*) filter (where s.is_saudi and (not p_pay or coalesce(case when (td.r).wage_basis = 'gross' then s.wage + (s.e).transport
              + coalesce((select sum(a.amount) from public.employee_allowances a where a.employee_id = s.id and a.start_on <= p_day and (a.end_on is null or a.end_on >= p_day)), 0) else s.wage end >= (td.r).min_wage, true)))::int c
     from td join staff s on s.job_title = td.t group by td.d, td.code),
  loc as (select ph.d, ph.sort s2, jsonb_build_object('kind', 'loc', 'code', ph.code, 'on', ph.d, 'name', ph.name_ar, 'name_en', ph.name_en, 'decision', ph.decision_no, 'url', ph.guide_url, 'total', coalesce(c.n, 0), 'saudis', coalesce(c.s, 0), 'counted', coalesce(c.c, 0),
       'pct', coalesce(public.loc_pct(ph.p, coalesce(c.n, 0)), (select max((b->>1)::numeric) from jsonb_array_elements(ph.p->'b') b)), 'min', (select min((b->>0)::int) from jsonb_array_elements(ph.p->'b') b),
       'now_pct', case when c.n > 0 then round(c.c * 100.0 / c.n, 1) end, 'required', public.loc_required(coalesce(c.n, 0), public.loc_pct(ph.p, coalesce(c.n, 0))),
       'need', greatest(public.loc_required(coalesce(c.n, 0), public.loc_pct(ph.p, coalesce(c.n, 0))) - coalesce(c.c, 0), 0), 'mine', public.loc_pct(ph.p, coalesce(c.n, 0)) is not null) j
     from ph left join cnt c on c.d = ph.d and c.code = ph.code),
  -- 2. tourism (0382), only for a company of that activity that did not answer «not licensed»
  tour as (select (r->>'from')::date d, 1000 s2, jsonb_build_object('kind', 'loc', 'code', r->>'code', 'on', r->>'from', 'name', r->>'name', 'name_en', r->>'name_en', 'decision', o.decision_no, 'url', o.guide_url, 'total', (r->>'total')::int, 'saudis', (r->>'saudis')::int,
       'counted', q.c, 'pct', (r->>'pct')::numeric, 'min', 1, 'now_pct', round(q.c * 100.0 / nullif((r->>'total')::int, 0), 1), 'required', (r->>'required')::int, 'need', greatest((r->>'required')::int - q.c, 0), 'mine', true) j
     from public.companies co cross join lateral jsonb_array_elements(public.tourism_core(p_company, p_day, p_un)->'rows') r join public.loc_rules o on o.code = r->>'code' cross join lim
       cross join lateral (select case when p_pay then (r->>'counted')::int else (r->>'saudis')::int end c) q
     where co.id = p_company and co.industry = 'hospitality' and not (r->>'on')::boolean and (r->>'from')::date between lim.a and lim.z
       and not exists(select 1 from public.rule_marks m where m.company_id = p_company and m.rule = 'tourism' and m.year = 0 and m.answer = 'no')),
  -- 3. Nitaqat: the wage that counts a Saudi rises
  nd as (select (x->>'from')::date d, x->>'ref' ref, x->>'url' url, public.hr4_nit_rule(co.nit_rules, p_day) r0, public.hr4_nit_rule(co.nit_rules, (x->>'from')::date) r1 from jsonb_array_elements(public.hr4_nit_phases()) x, public.companies co, lim
     where co.id = p_company and x->>'from' is not null and (x->>'from')::date between lim.a and lim.z),
  nw as materialized (select nd.d, s.id, s.emp_no, s.full_name, s.is_saudi, s.wage, (nd.r1->>'full')::numeric f, public.hr4_nit_w(s.is_saudi, s.wage, (s.e).nit_cat, nd.r0) w0, public.hr4_nit_w(s.is_saudi, s.wage, (s.e).nit_cat, nd.r1) w1, public.hr4_nit_t((s.e).nit_cat, co.nit_rules) t
     from nd cross join staff s join public.companies co on co.id = p_company where s.is_saudi or co.nit_other_sponsor or s.sp not in ('other', 'ajeer', 'family')),
  nit as (select nd.d, 0 s2, jsonb_build_object('kind', 'nit', 'code', 'nitaqat', 'on', nd.d, 'decision', nd.ref, 'url', nd.url, 'full', (nd.r1->>'full')::numeric, 'half', (nd.r1->>'half')::numeric) || case when not p_pay then jsonb_build_object('hidden', true, 'mine', exists(select 1 from staff where is_saudi)) else
       (select jsonb_build_object('total', count(*) filter (where nw.is_saudi and nw.wage < nw.f), 'saudis', count(*) filter (where nw.is_saudi), 'less', count(*) filter (where nw.w1 < nw.w0),
           'mine', count(*) filter (where nw.is_saudi and nw.wage < nw.f) > 0, 'now_pct', round(sum(nw.w0) * 100 / nullif(sum(nw.t), 0), 2), 'then_pct', round(sum(nw.w1) * 100 / nullif(sum(nw.t), 0), 2)) from nw where nw.d = nd.d)
       || case when p_people then jsonb_build_object('people', coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'no', q.emp_no, 'name', q.full_name, 'wage', q.wage, 'gap', q.f - q.wage, 'w0', q.w0, 'w1', q.w1) order by q.wage, q.full_name)
           from (select * from nw where nw.d = nd.d and nw.is_saudi and nw.wage < nw.f order by nw.wage, nw.full_name limit 1000) q), '[]'::jsonb)) else '{}' end end j from nd),
  -- 4. the pension step of the new Social Insurance Law
  gd as (select g.*, public.gosi_annuity(true, g.on_date) - public.gosi_annuity(true, g.on_date - 1) step from public.stat_dates g, lim where g.kind = 'gosi' and g.on_date between lim.a and lim.z),
  -- the step is on the pension branch alone, the same on both sides (0109): the payroll's own base times the payroll's own step
  gw as materialized (select gd.code, s.id, s.emp_no, s.full_name, (s.e).gosi_new is null unsure, case when p_pay and p_people then round(public.gosi_base(s.basic, public.gosi_housing_for(s.e, s.basic, s.housing)) * gd.step / 100, 2) end m
     from gd cross join staff s where s.is_saudi and public.gosi_is_new((s.e).gosi_new, s.hire_date)),
  gos as (select gd.on_date d, 0 s2, jsonb_build_object('kind', 'gosi', 'code', gd.code, 'on', gd.on_date, 'title', gd.title_ar, 'title_en', gd.title_en, 'text', gd.text_ar, 'text_en', gd.text_en, 'sources', gd.sources, 'step', gd.step,
       'total', (select count(*) from gw where gw.code = gd.code), 'unsure', (select count(*) from gw where gw.code = gd.code and gw.unsure), 'mine', exists(select 1 from gw where gw.code = gd.code))
       || case when not p_pay then '{"hidden": true}'::jsonb when p_people then (select jsonb_build_object('emp', coalesce(sum(gw.m), 0), 'er', coalesce(sum(gw.m), 0)) from gw where gw.code = gd.code)
       || jsonb_build_object('people', coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'no', q.emp_no, 'name', q.full_name, 'emp', q.m, 'er', q.m, 'unsure', q.unsure) order by q.full_name)
           from (select * from gw where gw.code = gd.code order by gw.full_name limit 1000) q), '[]'::jsonb)) else '{}' end j from gd),
  -- 5. work permits: shown for 60 days after the day too, while somebody is still in it. A Gulf national needs none, and another employer's worker has his permit there
  pd as (select g.* from public.stat_dates g where g.kind = 'permit' and g.on_date between p_day - 60 and p_day + 400),
  pw as materialized (select pd.code, s.id, s.emp_no, s.full_name, s.hire_date, x.n, x.exp from pd cross join staff s cross join lateral (select count(*) n, max(d.expiry_date) exp, bool_or(d.expiry_date is null) blank from public.employee_documents d where d.employee_id = s.id and d.doc_type = 'work_permit') x
     where not s.is_saudi and s.sp not in ('gcc', 'exempt', 'other', 'ajeer', 'family')
       and ((x.n = 0 and s.hire_date < (pd.on_date - make_interval(months => (pd.detail->>'none_months')::int))::date) or (not coalesce(x.blank and x.exp is null, false) and x.exp < (pd.on_date - make_interval(months => (pd.detail->>'expired_months')::int))::date))),
  per as (select pd.on_date d, 0 s2, jsonb_build_object('kind', 'permit', 'code', pd.code, 'on', pd.on_date, 'title', pd.title_ar, 'title_en', pd.title_en, 'text', pd.text_ar, 'text_en', pd.text_en, 'sources', pd.sources,
       'total', (select count(*) from pw where pw.code = pd.code), 'expired', (select count(*) from pw where pw.code = pd.code and pw.n > 0), 'none', (select count(*) from pw where pw.code = pd.code and pw.n = 0), 'mine', exists(select 1 from pw where pw.code = pd.code))
       || case when p_people then jsonb_build_object('people', coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'no', q.emp_no, 'name', q.full_name, 'exp', q.exp, 'hired', q.hire_date) order by q.exp nulls last, q.hire_date, q.full_name)
           from (select * from pw where pw.code = pd.code order by pw.exp nulls last, pw.hire_date, pw.full_name limit 1000) q), '[]'::jsonb)) else '{}' end j from pd
     where pd.on_date >= p_day or exists(select 1 from pw where pw.code = pd.code))
  select coalesce(jsonb_agg(j || jsonb_build_object('days', d - p_day) order by d, s2, j->>'code'), '[]'::jsonb) from (select * from loc union all select * from tour union all select * from nit union all select * from gos union all select * from per) z $$;

create or replace function public.statutory_dates(p_company uuid, p_people boolean default true) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare un boolean := p_company in (select public.unscoped_cos()); pay boolean;
begin
  if not coalesce(public.hr4_can(p_company, 'hr_emp'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  pay := public.rule_pay_ok(p_company);
  return jsonb_build_object('whole', coalesce(un, false), 'pay', pay, 'rows', public.stat_dates_core(p_company, public.riyadh_today(), coalesce(un, false), pay, coalesce(p_people, true)));
end $$;

-- the reminder a day belongs to: 90, 30 or 7 days before (each window a week long, so a late job misses none; the last runs to the day itself)
create or replace function public.stat_stage(p_days int) returns int language sql immutable set search_path = public as $$
  select case when p_days between 0 and 7 then 7 when p_days between 24 and 30 then 30 when p_days between 84 and 90 then 90 end $$;

-- the phone: counts only, asked as the person himself, so he hears of his branches and his permissions and no more
create or replace function public.stat_push_due() returns table(user_id uuid, key text, title text, body text, url text) language plpgsql security definer set search_path = public, auth as $$
declare u record; r jsonb; x jsonb; st int; td date := public.riyadh_today(); k text;
begin
  -- most days no date stands in a window: nobody is asked
  if not exists(select 1 from (select g.on_date d from public.stat_dates g union all select (p->>'from')::date from public.loc_rules l, jsonb_array_elements(l.phases) p
      union all select (n->>'from')::date from jsonb_array_elements(public.hr4_nit_phases()) n) q where public.stat_stage(q.d - td) is not null) then return; end if;
  for u in select distinct m.user_id uid, m.company_id cid, c.name cname from public.members m join public.companies c on c.id = m.company_id where (m.role in ('owner','admin','hr') or coalesce(m.extra_roles, '{}') && array['admin','hr'])
      and public.member_live(m.employee_id, m.role) and public.module_on(m.company_id, 'hr') and exists(select 1 from public.push_receivers p where p.user_id = m.user_id) loop
    perform set_config('request.jwt.claim.sub', u.uid::text, true); perform set_config('request.jwt.claims', '{"aal":"aal2"}', true);
    begin r := public.statutory_dates(u.cid, false); exception when insufficient_privilege then r := null; end;
    for x in select * from jsonb_array_elements(coalesce(r->'rows', '[]'::jsonb)) loop
      st := public.stat_stage((x->>'days')::int); k := 'sd:' || (x->>'code') || ':' || u.cid || ':' || (x->>'on') || ':' || coalesce(st, 0);
      if st is null or not (x->>'mine')::boolean or exists(select 1 from public.push_sent s where s.user_id = u.uid and s.key = k) then continue; end if;
      user_id := u.uid; key := k; title := 'موعد نظامي يخص منشأتك'; url := '#/compliance?t=dates';
      body := u.cname || ' · ' || (x->>'on') || ' · ' || case x->>'kind' when 'loc' then (x->>'name') || ' · المطلوب ' || (x->>'pct') || '%' || case when (x->>'need')::int > 0 then ' · ينقصك ' || (x->>'need') else '' end
        when 'nit' then 'أجر احتساب السعودي في نطاقات' || coalesce(' · العدد ' || (x->>'total'), '') else (x->>'title') || ' · العدد ' || (x->>'total') end;
      return next;
    end loop;
  end loop;
  perform set_config('request.jwt.claim.sub', '', true); perform set_config('request.jwt.claims', '', true);
end $$;

-- its category in the person's notice settings: reminders
do $$ declare d text := pg_get_functiondef('public.notif_cat(text)'::regprocedure); o text := 'when ''pr'' then ''reminders''';
begin
  if position('when ''sd'' then' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, o, ''))) / length(o) <> 1 then raise exception '0387: notif_cat is not as expected'; end if;
  execute replace(d, o, o || ' when ''sd'' then ''reminders''');
end $$;

revoke all on function public.stat_dates_core(uuid, date, boolean, boolean, boolean), public.stat_stage(int), public.stat_push_due(), public.statutory_dates(uuid, boolean) from public, anon, authenticated;
grant execute on function public.stat_push_due() to service_role;
grant execute on function public.statutory_dates(uuid, boolean) to authenticated;
