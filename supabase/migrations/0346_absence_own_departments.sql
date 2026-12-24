-- 0346 (owner, 2026-12-24): 1. an employee whose absence nears or passes the limits of Labor Law art. 80(7) is named in the reports,
-- the bell and the phone alerts, before it is too late to warn him. The article: dismissal is allowed for absence without a lawful
-- reason of more than 30 days in the contract year or more than 15 consecutive days, after a written warning once he has been absent
-- 20 days in the first case or 10 days in the second, and after giving him the chance to object. Counted by absence_count (0298).
-- 2. a department the company added itself (security, marketing, operations …) has its own figures and report, like the built-in ones.

-- ================= 1. absence =================
-- the levels of absence_count in words; streak = the absence still running. Candidates are picked by set first: counting day by day for
-- every employee of a large company would take minutes
create or replace function public.absence_watch(p_company uuid, p_day date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare co public.companies; e record; s jsonb; r jsonb := '[]'; lv text; sn int; tt int; ar text; en text;
begin
  select * into co from public.companies where id = p_company;
  -- a company that hardly records attendance proves nobody absent: only the days HR recorded by hand count then
  if co.att_enabled and (select count(distinct a.employee_id) from public.attendance a where a.company_id = p_company and a.day between p_day - 13 and p_day) * 10
       < 3 * (select count(*) from public.employees x where x.company_id = p_company and not x.att_exempt and x.hire_date <= p_day and (x.end_date is null or x.end_date >= p_day)) then co.att_enabled := false; end if;
  for e in
    with em as (select x.id, x.full_name, x.full_name_en, x.department_id, x.att_exempt, greatest(p_day - 365, x.hire_date, coalesce(co.att_start, p_day)) f
                  from public.employees x where x.company_id = p_company and x.hire_date <= p_day and (x.end_date is null or x.end_date >= p_day) and public.rb_ok(x.branch_id) and public.rd_ok(x.id)),
    at_ as (select a.employee_id, count(*) n, max(a.day) last from public.attendance a where a.company_id = p_company and a.day between p_day - 365 and p_day group by 1),
    lv_ as (select q.employee_id, sum(least(q.to_date, p_day) - greatest(q.from_date, p_day - 365) + 1) n, bool_or(q.to_date >= p_day) now_ from public.requests q
             where q.company_id = p_company and q.kind in ('leave','remote') and q.status = 'approved' and q.from_date <= p_day and q.to_date >= p_day - 365 group by 1),
    ro as (select distinct r2.employee_id from public.shift_roster r2 where r2.company_id = p_company and r2.day between p_day - 365 and p_day),
    mk as (select distinct m.employee_id from public.absence_marks m where m.company_id = p_company and m.kind = 'absent' and m.day between p_day - 366 and p_day)
    select em.id, em.full_name, em.full_name_en, em.department_id, at_.n is null and mk.employee_id is null never from em
      left join at_ on at_.employee_id = em.id left join lv_ on lv_.employee_id = em.id left join ro on ro.employee_id = em.id left join mk on mk.employee_id = em.id
      left join lateral public.employee_shift(em.id) sh on true
     where mk.employee_id is not null
        or (co.att_enabled and not em.att_exempt and em.f <= p_day and (
              (coalesce(at_.last, em.f - 1) <= p_day - 7 and not coalesce(lv_.now_, false))
              or (p_day - em.f + 1 - coalesce(lv_.n, 0)) * (case when ro.employee_id is not null then 6 else coalesce(cardinality(sh.work_days), 0) end) / 7.0 - coalesce(at_.n, 0) >= 8))
  loop
    s := public.absence_count(e.id, p_day); lv := s->>'level'; sn := (s->>'streak_now')::int; tt := (s->>'total')::int;
    continue when lv = 'ok' or (lv = 'warned' and sn = 0) or (sn < 7 and tt < 15);   -- back at work, and far from the yearly limit: nothing to do
    if e.never then lv := 'never'; ar := 'لا يوجد له أي تسجيل حضور. تأكد أولا من ربطه بالبصمة'; en := 'no attendance on record at all; check first that he is enrolled on the time clock';   -- not a proof of absence
    elsif lv = 'art80' then ar := 'تجاوز الحد النظامي بعد الإنذار. القرار لك بعد سماع أسبابه'; en := 'past the legal limit after the warning; decide after hearing his reasons';
    elsif lv = 'art80_no_warning' then ar := 'تجاوز الحد دون إنذار سابق. أصدر الإنذار الكتابي أولا'; en := 'past the limit with no warning; issue the written warning first';
    elsif lv = 'warn_due' then ar := 'استحق الإنذار الكتابي الآن'; en := 'the written warning is due now';
    elsif lv = 'warned' then ar := 'أُنذر ولم يعد إلى العمل'; en := 'warned and not back at work';
    elsif sn >= 7 then ar := 'يستحق الإنذار الكتابي عند 10 أيام متتالية'; en := 'the written warning is due at 10 consecutive days';
    else ar := 'يستحق الإنذار الكتابي عند 20 يوما في السنة العقدية'; en := 'the written warning is due at 20 days in the contract year'; end if;
    r := r || jsonb_build_object('id', e.id, 'name', e.full_name, 'name_en', e.full_name_en, 'dept_id', e.department_id, 'dept', (select d.name from public.departments d where d.id = e.department_id),
      'level', lv, 'lv', case when lv in ('watch', 'warned', 'never') then 1 else 2 end, 'streak', sn, 'total', tt, 'year', s->>'from', 'ar', ar, 'en', en);
  end loop;
  return coalesce((select jsonb_agg(x order by (x->>'lv')::int desc, greatest((x->>'streak')::int * 2, (x->>'total')::int) desc, x->>'name') from jsonb_array_elements(r) x), '[]');
end $$;
revoke all on function public.absence_watch(uuid, date) from public, anon, authenticated;

-- one alert when an employee reaches each level in his contract year, written once a day by the HR daily job
create table if not exists public.absence_alerts (
  employee_id uuid not null references public.employees(id) on delete cascade,
  contract_year date not null,
  level text not null check (level in ('never','watch','warn_due','warned','art80','art80_no_warning')),
  company_id uuid not null references public.companies(id) on delete cascade,
  streak int not null default 0, total int not null default 0,
  day date not null default public.riyadh_today(),
  at timestamptz not null default now(),
  primary key (employee_id, contract_year, level)
);
create index if not exists absence_alerts_co on public.absence_alerts(company_id, day);
create table if not exists public.absence_scans (company_id uuid primary key references public.companies(id) on delete cascade, day date not null);
alter table public.absence_alerts enable row level security; alter table public.absence_scans enable row level security;   -- read through absence_bell
revoke all on public.absence_alerts, public.absence_scans from public, anon, authenticated;

create or replace function public.absence_scan() returns int
language plpgsql security definer set search_path = public as $$
declare c record; x jsonb; n int := 0; t date := public.riyadh_today();
begin
  for c in select co.id from public.companies co join public.company_subscriptions s on s.company_id = co.id
            where s.status in ('trial','active') and public.module_on(co.id, 'hr') and not exists(select 1 from public.absence_scans z where z.company_id = co.id and z.day >= t)
              and (co.att_enabled or exists(select 1 from public.absence_marks m where m.company_id = co.id)) order by co.id limit 50 loop
    insert into public.absence_scans(company_id, day) values (c.id, t) on conflict (company_id) do update set day = excluded.day;
    begin
      for x in select * from jsonb_array_elements(public.absence_watch(c.id, t - 1)) loop
        insert into public.absence_alerts(employee_id, contract_year, level, company_id, streak, total) values ((x->>'id')::uuid, (x->>'year')::date, x->>'level', c.id, (x->>'streak')::int, (x->>'total')::int)
        on conflict (employee_id, contract_year, level) do nothing;
        if found then n := n + 1; end if;
      end loop;
    exception when others then raise warning 'absence scan: % %', sqlstate, c.id; end;
  end loop;
  return n;
end $$;
revoke all on function public.absence_scan() from public, anon, authenticated;

-- the bell: the alerts of the last week whose employee has not come back since (management, HR and whoever holds attendance or discipline; his manager)
create or replace function public.absence_bell(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare full_ boolean := coalesce(public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_att') or public.fin_can(p_company, 'hr_disc'), false); me uuid := public.my_employee(p_company);
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(to_jsonb(z) order by z.day desc, z.name) from (
    select distinct on (a.employee_id) a.employee_id emp, e.full_name name, a.level, a.streak, a.total, a.day from public.absence_alerts a join public.employees e on e.id = a.employee_id
     where a.company_id = p_company and a.day >= public.riyadh_today() - 7 and (e.end_date is null or e.end_date >= public.riyadh_today())
       and not exists(select 1 from public.attendance t where t.employee_id = a.employee_id and t.day >= a.day)
       and ((full_ and public.emp_branch_ok(p_company, a.employee_id)) or (me is not null and e.manager_id = me))
     order by a.employee_id, a.day desc, a.at desc) z), '[]');
end $$;
revoke all on function public.absence_bell(uuid) from public, anon;
grant execute on function public.absence_bell(uuid) to authenticated;

create or replace function public.absence_push_due() returns table(user_id uuid, key text, title text, body text, url text)
language sql stable security definer set search_path = public as $$
  select w.u, 'abs:' || a.employee_id || ':' || a.contract_year || ':' || a.level,
         case a.level when 'never' then 'موظف بلا أي تسجيل حضور' when 'watch' then 'غياب متكرر يقترب من حد الإنذار' when 'warn_due' then 'موظف استحق إنذار الغياب' when 'warned' then 'أُنذر ولم يعد إلى العمل' else 'غياب تجاوز الحد النظامي' end,
         e.full_name || ' — ' || case when a.streak >= 7 then a.streak || ' يوما متتاليا' else a.total || ' يوما في السنة العقدية' end, '#/absence/' || a.employee_id
    from public.absence_alerts a join public.employees e on e.id = a.employee_id
    cross join lateral (select distinct m.user_id u from public.members m join public.push_receivers p on p.user_id = m.user_id
       where m.company_id = a.company_id and public.member_live(m.employee_id, m.role) and m.employee_id is distinct from a.employee_id
         and (m.role in ('owner','admin','hr') or m.extra_roles && array['admin','hr'] or m.employee_id = e.manager_id)
         and (public.member_branch_scope(a.company_id, m.user_id) is null or e.branch_id = any(public.member_branch_scope(a.company_id, m.user_id)))) w
   where a.at > now() - interval '2 days'
     and not exists(select 1 from public.push_sent x where x.user_id = w.u and x.key = 'abs:' || a.employee_id || ':' || a.contract_year || ':' || a.level) $$;
revoke all on function public.absence_push_due() from public, anon, authenticated;

-- ================= 2. the departments the company added =================
-- the report section a department belongs to by its name, when that section is there in the company's plan; null = a department of its own
create or replace function public.dept_section(p_company uuid, p_name text, p_name_en text) returns text
language sql stable security definer set search_path = public as $$
  select v.s from (values ('hr', 'hr', '(موارد بشرية|الموارد البشرية|شؤون الموظفين|human res|^hr$)', 1), ('fin', 'finance', '(مالي|محاسب|financ|account)', 2), ('sales', 'sales', '(مبيعات|sales)', 3), ('cs', 'sales', '(خدمة العملاء|العناية بالعملاء|customer)', 4),
    ('purch', 'purch', '(مشتريات|purchas|procure)', 5), ('stock', 'stock', '(مخزون|مستودع|مخازن|stock|inventor|warehouse)', 6), ('mfg', 'stock', '(إنتاج|انتاج|تصنيع|الجودة|production|manufact|quality)', 7), ('proj', 'proj', '(مشاريع|مشروعات|project)', 8),
    ('it', '-numow', '(تقنية المعلومات|نظم المعلومات|information tech|^it$)', 9), ('legal', '-riyada', '(قانون|legal)', 10), ('grc', '-riyada', '(حوكمة|مخاطر|الالتزام|مراجعة داخلية|المراجعة الداخلية|تدقيق|governance|risk|compliance|audit)', 11), ('adm', '', '(إداري|اداري|admin)', 12)) v(s, md, re, i)
   where (coalesce(p_name, '') ~* v.re or coalesce(p_name_en, '') ~* v.re)
     and case when v.md = '' then true when left(v.md, 1) = '-' then public.tier_ok(p_company, substr(v.md, 2)) else public.module_on(p_company, v.md) end
   order by v.i limit 1 $$;
revoke all on function public.dept_section(uuid, text, text) from public, anon, authenticated;

create or replace function public.own_depts(p_company uuid) returns table(id uuid, name text, name_en text, head_id uuid)
language sql stable security definer set search_path = public as $$
  select d.id, d.name, d.name_en, d.head_id from public.departments d where d.company_id = p_company and public.dept_section(p_company, d.name, d.name_en) is null order by d.name limit 60 $$;
revoke all on function public.own_depts(uuid) from public, anon, authenticated;

-- figures of those departments, keyed 'd:<department id>'; p_abs = absence_watch of the same moment
create or replace function public.own_dept_figs(p_company uuid, p_a date, p_b date, p_pa date, p_pb date, p_abs jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare t date := public.riyadh_today(); d record; x record; y record; r jsonb := '{}'; k jsonb[]; w jsonb[]; sec boolean; whole boolean := coalesce(nullif(current_setting('waad.rb', true), ''), '') = ''; a timestamptz := p_a::timestamp at time zone 'Asia/Riyadh'; b timestamptz := p_b::timestamp at time zone 'Asia/Riyadh'; one boolean := p_b - p_a = 1;
begin
  if not public.module_on(p_company, 'hr') then return r; end if;
  for d in select * from public.own_depts(p_company) loop
    select count(*) n, coalesce(array_agg(e.id), '{}') ids into x from public.employees e where e.company_id = p_company and e.department_id = d.id and (e.end_date is null or e.end_date >= t) and public.rb_ok(e.branch_id) and public.rd_ok(e.id);
    continue when x.n = 0;
    select (select count(*) from public.attendance h where h.company_id = p_company and h.employee_id = any(x.ids) and h.day >= p_a and h.day < p_b) p, (select count(*) from public.attendance h where h.company_id = p_company and h.employee_id = any(x.ids) and h.day >= p_a and h.day < p_b and h.late_min > 0) l,
           (select count(distinct q.employee_id) from public.requests q where q.company_id = p_company and q.employee_id = any(x.ids) and q.kind = 'leave' and q.status = 'approved' and q.from_date <= p_b - 1 and q.to_date >= p_b - 1) v,
           (select count(*) from public.requests q where q.company_id = p_company and q.employee_id = any(x.ids) and q.status = 'pending') rq, (select max(t - q.created_at::date) from public.requests q where q.company_id = p_company and q.employee_id = any(x.ids) and q.status = 'pending') rqo,
           (select count(*) from public.employee_documents c where c.employee_id = any(x.ids) and c.expiry_date < t) dc,
           (select count(*) from public.exec_directives z where z.company_id = p_company and z.to_dept = d.id and z.status in ('open','accepted') and z.due_on < t) dr, (select max(t - z.due_on) from public.exec_directives z where z.company_id = p_company and z.to_dept = d.id and z.status in ('open','accepted') and z.due_on < t) dro,
           (select count(*) from jsonb_array_elements(coalesce(p_abs, '[]')) q where q->>'dept_id' = d.id::text and (q->>'lv')::int = 2) a2, (select count(*) from jsonb_array_elements(coalesce(p_abs, '[]')) q where q->>'dept_id' = d.id::text and (q->>'lv')::int = 1) a1 into y;
    k := array[public.rpt_k('الموظفون', 'Staff', '#/employees', x.n), public.rpt_k(case when one then 'الحاضرون' else 'أيام الحضور' end, case when one then 'Present' else 'Days present' end, '#/att', y.p), public.rpt_k(case when one then 'المتأخرون' else 'مرات التأخر' end, case when one then 'Late' else 'Late arrivals' end, '#/att', y.l), public.rpt_k('في إجازة', 'On leave', '#/leavecal', y.v)];
    w := array[public.rpt_t(2, 'غياب بلغ حد الإنذار النظامي', 'Absence that reached the warning limit', '#/absence', y.a2), public.rpt_t(1, 'غياب يقترب من حد الإنذار', 'Absence nearing the warning limit', '#/absence', y.a1), public.rpt_t(2, 'توجيهات متأخرة', 'Directives overdue', '#/directives', y.dr, y.dro),
      public.rpt_t(2, 'مستندات موظفين منتهية', 'Expired staff documents', '#/docs', y.dc), public.rpt_t(1, 'طلبات تنتظر الاعتماد', 'Requests awaiting approval', '#/approvals', y.rq, y.rqo)];
    -- a security department also answers for the incidents, the guards' rounds and the visitors
    if whole and (d.name ~ '(الأمن|الامن|أمن |امن |حراس)' or d.name = 'أمن' or coalesce(d.name_en, '') ~* '(security|guard)') then
      select (select count(*) from public.sec_incidents i where i.company_id = p_company and i.occurred_at >= a and i.occurred_at < b) i, (select count(*) from public.sec_incidents i where i.company_id = p_company and i.status <> 'closed') o, (select max(t - i.occurred_at::date) from public.sec_incidents i where i.company_id = p_company and i.status <> 'closed') oo,
             (select count(*) from public.guard_rounds g where g.company_id = p_company and g.started_at >= a and g.started_at < b) g, (select count(*) from public.visitors v where v.company_id = p_company and v.status = 'in' and v.checked_in_at < b - interval '6 hours') vi into y;
      k := k[1:2] || array[public.rpt_k('بلاغات أمنية', 'Security incidents', '#/secinc', y.i), public.rpt_k('جولات الحراسة', 'Guard rounds', '#/secinc', y.g)] || k[3:4];
      w := array[public.rpt_t(2, 'بلاغات أمنية لم تُغلق', 'Security incidents not closed', '#/secinc', y.o, y.oo), public.rpt_t(1, 'زوار لم تُسجّل مغادرتهم', 'Visitors not checked out', '#/visitors', y.vi)] || w;
    end if;
    r := r || jsonb_build_object('d:' || d.id, public.rpt_sec(k, w) || jsonb_build_object('ar', d.name, 'en', coalesce(d.name_en, d.name)));
  end loop;
  return r;
end $$;
revoke all on function public.own_dept_figs(uuid, date, date, date, date, jsonb) from public, anon, authenticated;

create or replace function public.own_dept_trend(p_company uuid, p_day date) returns jsonb
language sql stable security definer set search_path = public as $$
  with od as (select id from public.own_depts(p_company)),
  a as (select e.department_id d, h.day, count(*) n, count(*) filter (where h.late_min > 0) l from public.attendance h join public.employees e on e.id = h.employee_id join od on od.id = e.department_id
         where h.company_id = p_company and h.day between p_day - 13 and p_day and public.rb_ok(e.branch_id) and public.rd_ok(e.id) group by 1, 2),
  g as (select d, jsonb_object_agg(day, n) n, jsonb_object_agg(day, l) l from a group by 1)
  select coalesce(jsonb_object_agg('d:' || d, jsonb_build_array(public.rpt_s('الحاضرون', 'Present', false, public.rpt_fill(p_day - 13, n)), public.rpt_s('المتأخرون', 'Late', false, public.rpt_fill(p_day - 13, l)))), '{}') from g $$;
revoke all on function public.own_dept_trend(uuid, date) from public, anon, authenticated;

-- the sections a recipient may have: the built-in ones, or a department of the company
create or replace function public.sections_shape(p text[]) returns boolean language sql immutable set search_path = public as $$
  select not exists(select 1 from unnest(coalesce(p, '{}')) x where not (x = any(array['exec','hr','fin','sales','cs','purch','stock','mfg','proj','it','legal','grc','adm','forecast']) or x ~ '^d:[0-9a-f-]{36}$')) $$;
create or replace function public.sections_ok(p_company uuid, p text[]) returns boolean language sql stable security definer set search_path = public as $$
  select public.sections_shape(p) and not exists(select 1 from unnest(coalesce(p, '{}')) x where left(x, 2) = 'd:' and not exists(select 1 from public.departments d where d.company_id = p_company and 'd:' || d.id = x)) $$;
revoke all on function public.sections_shape(text[]), public.sections_ok(uuid, text[]) from public, anon, authenticated;

-- a person's absence rows: HR and the whole report see all, a department's manager his own people
create or replace function public.absence_pick(p_rows jsonb, secs text[]) returns jsonb language sql immutable set search_path = public as $$
  select case when secs is null or cardinality(secs) = 0 or secs && array['exec','hr'] then coalesce(p_rows, '[]')
    else coalesce((select jsonb_agg(x) from jsonb_array_elements(coalesce(p_rows, '[]')) x where 'd:' || (x->>'dept_id') = any(secs)), '[]') end $$;
revoke all on function public.absence_pick(jsonb, text[]) from public, anon, authenticated;

create or replace function public.report_own_depts(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('k', 'd:' || o.id, 'name', o.name, 'name_en', o.name_en,
      'head', (select m.user_id from public.members m where m.company_id = p_company and m.employee_id = o.head_id and m.role <> 'owner' and public.member_live(m.employee_id, m.role) limit 1)) order by o.name), '[]')
    from public.own_depts(p_company) o where coalesce(public.has_role(p_company, array['owner','admin']), false) $$;
revoke all on function public.report_own_depts(uuid) from public, anon;
grant execute on function public.report_own_depts(uuid) to authenticated;

-- one replacement in a function's text, refused when the text is not there exactly once
create or replace function public.fn_swap(p_fn regprocedure, p_old text, p_new text) returns void language plpgsql set search_path = public as $$
declare s text := pg_get_functiondef(p_fn);
begin
  if (length(s) - length(replace(s, p_old, ''))) / length(p_old) <> 1 then raise exception '0346: text not found once in %: %', p_fn, left(p_old, 90); end if;
  execute replace(s, p_old, p_new);
end $$;
revoke all on function public.fn_swap(regprocedure, text, text) from public, anon, authenticated;

alter table public.report_recipients drop constraint if exists report_recipients_sections_check;
alter table public.report_recipients add constraint report_recipients_sections_check check (public.sections_shape(sections));
do $p$
declare k text;
begin
  perform public.fn_swap('public.report_recipient_save(uuid, uuid, text[], text[], boolean, uuid, uuid)', 'not coalesce(p_sections, ''{}'') <@ public.report_section_keys()', 'not public.sections_ok(p_company, p_sections)');
  perform public.fn_swap('public.report_section_assign(uuid, text, uuid[], text[])', 'p_section is null or not p_section = any(public.report_section_keys())', 'p_section is null or not public.sections_ok(p_company, array[p_section])');
  -- the attendance of the day is told as it is: no comparison with another day (owner 2026-12-24)
  perform public.fn_swap('public.day_report(uuid, date)', ' || jsonb_build_object(''prev'', public.day_att(p_company, t - 7) - ''by_dept'')', '');
  perform public.fn_swap('public.day_report(uuid, date)', '  r := r || jsonb_build_object(''df'', public.dept_figs(p_company, p_day, p_day + 1, p_day - 7, p_day - 6), ''trend'', public.day_trend(p_company, p_day));',
    '  if h then r := r || jsonb_build_object(''absence'', public.absence_watch(p_company, p_day)); end if;
  r := r || jsonb_build_object(''df'', public.dept_figs(p_company, p_day, p_day + 1, p_day - 7, p_day - 6) || public.own_dept_figs(p_company, p_day, p_day + 1, p_day - 7, p_day - 6, r->''absence''), ''trend'', public.day_trend(p_company, p_day) || public.own_dept_trend(p_company, p_day));');
  perform public.fn_swap('public.owner_report(uuid, text, date, date)', '  r := r || jsonb_build_object(''df'', public.dept_figs(p_company, a, b, pa, a));',
    '  if public.module_on(p_company, ''hr'') then r := r || jsonb_build_object(''absence'', public.absence_watch(p_company, least(b - 1, t - 1))); end if;
  r := r || jsonb_build_object(''df'', public.dept_figs(p_company, a, b, pa, a) || public.own_dept_figs(p_company, a, b, pa, a, r->''absence''));');
  perform public.fn_swap('public.report_day_pick(jsonb, text[])', '  return jsonb_strip_nulls(r);', '  if d ? ''absence'' then r := r || jsonb_build_object(''absence'', public.absence_pick(d->''absence'', secs)); end if;
  return jsonb_strip_nulls(r);');
  perform public.fn_swap('public.report_pick(jsonb, text[])', '  return o || jsonb_build_object(''sections'', to_jsonb(secs));', '  if r ? ''absence'' then o := o || jsonb_build_object(''absence'', public.absence_pick(r->''absence'', secs)); end if;
  return o || jsonb_build_object(''sections'', to_jsonb(secs));');
  select oid::regprocedure::text into k from pg_proc where proname = 'report_copy_make' and pronamespace = 'public'::regnamespace;
  perform public.fn_swap(k::regprocedure, 'd := d - ''df'';', 'd := d - ''df'' - ''absence'' - ''trend'';');
  -- the data handed to the mail job is already the recipient's own part (the charts of the file draw whatever they are given)
  perform public.fn_swap('public.report_for(uuid, text, date, date, text[], uuid, uuid)', 'then r := public.day_report(p_company, p_from);', 'then r := public.report_day_pick(public.day_report(p_company, p_from), p_sections);');
  -- one report for each department: a failed copy is tried again for the same departments only
  perform public.fn_swap(k::regprocedure, 'and x.ref_id is not distinct from p_ref', 'and x.sections is not distinct from p_sections and x.ref_id is not distinct from p_ref');
  -- purchasing and inventory stand under finance (owner 2026-12-24): whoever is sent the finance report opens them too
  perform public.fn_swap('public.report_sections(uuid)', '  return array(select distinct x from unnest(s ||', '  if ''fin'' = any(coalesce(extra, ''{}'')) then extra := extra || array[''purch'', ''stock'']; end if;
  return array(select distinct x from unnest(s ||');
  perform public.fn_swap('public.hr4_daily()', '  return jsonb_build_object(''job_changes'', n,', '  begin
    perform public.absence_scan();
  exception when others then bad := bad + 1;
  end;
  return jsonb_build_object(''job_changes'', n,');
end $p$;
drop function public.fn_swap(regprocedure, text, text);

-- a read-only company (0294) still gets its alerts recorded
do $ro$
declare a text[] := public.ro_exempt(); t text;
begin
  foreach t in array array['absence_alerts', 'absence_scans'] loop if not t = any(a) then a := array_append(a, t); end if; end loop;
  execute format('create or replace function public.ro_exempt() returns text[] language sql immutable set search_path = public as %L', 'select ' || quote_literal(a::text) || '::text[]');
end $ro$;
revoke all on function public.ro_exempt() from public, anon, authenticated;

notify pgrst, 'reload schema';
