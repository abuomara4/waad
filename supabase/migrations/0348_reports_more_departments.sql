-- 0348 more departments told by their own work (owner, 2026-12-24): recruitment and training stand under HR, each may still be sent to
-- its own manager (as purchasing and inventory under finance, 0346); a maintenance, transport, safety or online-shop department the
-- company added is told by its work, not by attendance.

-- ================= 1. recruitment and training: sections under HR =================
create or replace function public.report_section_keys() returns text[] language sql immutable set search_path = public as
$$ select array['exec','hr','recruit','train','fin','sales','cs','purch','stock','mfg','proj','it','legal','grc','adm','forecast'] $$;
create or replace function public.sections_shape(p text[]) returns boolean language sql immutable set search_path = public as $$
  select not exists(select 1 from unnest(coalesce(p, '{}')) x where not (x = any(array['exec','hr','recruit','train','fin','sales','cs','purch','stock','mfg','proj','it','legal','grc','adm','forecast']) or x ~ '^d:[0-9a-f-]{36}$')) $$;
create or replace function public.hr_sub_figs(p_company uuid, p_a date, p_b date, p_pa date, p_pb date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare t date := public.riyadh_today(); c record; o record; j record; w record; x record;
begin
  if not public.module_on(p_company, 'hr') or coalesce(nullif(current_setting('waad.rb', true), ''), '') <> '' or coalesce(nullif(current_setting('waad.rd', true), ''), '') <> '' then return '{}'; end if;
  select count(*) filter (where d >= p_a and d < p_b) n, count(*) filter (where d >= p_pa and d < p_pb) np, count(*) filter (where live and stage = 'applied' and d < t - 7) o, max(t - d) filter (where live and stage = 'applied' and d < t - 7) oo,
         count(*) filter (where live and stage not in ('hired','rejected') and i between t and t + 6) iv
    into c from (select z.stage, (z.created_at at time zone 'Asia/Riyadh')::date d, (z.interview_at::timestamptz at time zone 'Asia/Riyadh')::date i, coalesce(q.status, 'closed') = 'open' live from public.candidates z left join public.job_openings q on q.id = z.opening_id where z.company_id = p_company) s;
  select count(*) filter (where status = 'accepted' and d >= p_a and d < p_b) n, count(*) filter (where status = 'accepted' and d >= p_pa and d < p_pb) np, count(*) filter (where status = 'sent') w, max(t - s) filter (where status = 'sent') wo
    into o from (select status, (responded_at at time zone 'Asia/Riyadh')::date d, (sent_at at time zone 'Asia/Riyadh')::date s from public.job_offers where company_id = p_company) z;
  select coalesce(sum(greatest(coalesce(q.positions, 1), 1)), 0) n, count(*) filter (where q.created_at < now() - interval '14 days' and not exists(select 1 from public.candidates z where z.opening_id = q.id)) e into j from public.job_openings q where q.company_id = p_company and q.status = 'open';
  select count(*) filter (where start_date >= p_a and start_date < p_b) n, count(*) filter (where start_date >= p_pa and start_date < p_pb) np, coalesce(sum(cost) filter (where start_date >= p_a and start_date < p_b), 0) c, coalesce(sum(cost) filter (where start_date >= p_pa and start_date < p_pb), 0) cp,
         count(*) filter (where start_date between t and t + 6) nx into w from public.trainings where company_id = p_company;
  select count(*) filter (where a.status = 'completed' and g.end_date >= p_a and g.end_date < p_b) n, count(*) filter (where a.status = 'completed' and g.end_date >= p_pa and g.end_date < p_pb) np,
         count(*) filter (where a.status = 'no_show' and g.end_date >= p_a and g.end_date < p_b) m, count(*) filter (where a.status = 'no_show' and g.end_date >= p_pa and g.end_date < p_pb) mp, count(*) filter (where a.cert_expiry < t and e.id is not null) ce,
         (select count(*) from public.course_assignments ca where ca.company_id = p_company and ca.due_on < t and not exists(select 1 from public.course_attempts y where y.course_id = ca.course_id and y.employee_id = ca.employee_id and y.passed)) cl
    into x from public.training_attendees a join public.trainings g on g.id = a.training_id left join public.employees e on e.id = a.employee_id and (e.end_date is null or e.end_date >= t) where a.company_id = p_company;
  return jsonb_build_object('recruit', public.rpt_sec(array[
      public.rpt_k('متقدمون جدد', 'New applicants', '#/recruit', c.n, c.np), public.rpt_k('عروض عمل قُبلت', 'Job offers accepted', '#/recruit', o.n, o.np), public.rpt_k('وظائف شاغرة', 'Open positions', '#/recruit', j.n), public.rpt_k('مقابلات خلال 7 أيام', 'Interviews within 7 days', '#/recruit', c.iv)], array[
      public.rpt_t(1, 'متقدمون لم تُراجع طلباتهم منذ أكثر من أسبوع', 'Applicants not reviewed for over a week', '#/recruit', c.o, c.oo), public.rpt_t(1, 'عروض عمل تنتظر رد المرشح', 'Job offers awaiting the candidate', '#/recruit', o.w, o.wo),
      public.rpt_t(1, 'وظائف مفتوحة منذ أسبوعين بلا متقدمين', 'Openings with no applicant for two weeks', '#/recruit', j.e)]),
    'train', public.rpt_sec(array[
      public.rpt_k('دورات بدأت', 'Courses started', '#/training', w.n, w.np), public.rpt_k('أكملوا التدريب', 'Completed the training', '#/training', x.n, x.np), public.rpt_k('لم يحضروا دوراتهم', 'Did not show up', '#/training', x.m, x.mp, false, false), public.rpt_k('تكلفة الدورات', 'Course cost', '#/training', w.c, w.cp, true, null)], array[
      public.rpt_t(1, 'دورات إلزامية متأخرة', 'Required courses overdue', '#/courses', x.cl), public.rpt_t(1, 'شهادات تدريب منتهية', 'Training certificates expired', '#/training', x.ce), public.rpt_t(1, 'دورات تبدأ خلال 7 أيام', 'Courses starting within 7 days', '#/training', w.nx)]));
end $$;

-- ================= 2. the added departments that have work of their own in Waad =================
create or replace function public.dept_kind(p_name text, p_name_en text) returns text language sql immutable set search_path = public as $$
  select case when public.is_marketing(p_name, p_name_en) then 'mkt'
              when coalesce(p_name, '') ~ '(الأمن|الامن|حراس)' or p_name = 'أمن' or coalesce(p_name_en, '') ~* '(security|guard)' then null
              when coalesce(p_name, '') ~ '(صيانة)' or coalesce(p_name_en, '') ~* 'maintenance' then 'maint'
              when coalesce(p_name, '') ~ '(النقل|نقليات|الأسطول|اسطول|المركبات|السيارات)' or coalesce(p_name_en, '') ~* '(fleet|transport)' then 'fleet'
              when coalesce(p_name, '') ~ '(السلامة|سلامة)' or coalesce(p_name_en, '') ~* '(safety|^hse$)' then 'safety'
              when coalesce(p_name, '') ~ '(متجر|التجارة الإلكترونية|التجارة الالكترونية)' or coalesce(p_name_en, '') ~* '(e-?commerce|online (shop|store))' then 'shop' end $$;
create or replace function public.dept_work_figs(p_company uuid, p_kind text, p_a date, p_b date, p_pa date, p_pb date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare t date := public.riyadh_today(); x record; y record; z record;
begin
  if p_kind = 'mkt' then return case when public.module_on(p_company, 'sales') then public.marketing_figs(p_company, p_a, p_b, p_pa, p_pb) end;
  elsif p_kind = 'maint' then
    select count(*) filter (where r >= p_a and r < p_b) n, count(*) filter (where r >= p_pa and r < p_pb) np, count(*) filter (where status = 'done' and d >= p_a and d < p_b) dn, count(*) filter (where status = 'done' and d >= p_pa and d < p_pb) dp,
           coalesce(sum(c) filter (where status = 'done' and d >= p_a and d < p_b), 0) c, coalesce(sum(c) filter (where status = 'done' and d >= p_pa and d < p_pb), 0) cp, count(*) filter (where live) o, count(*) filter (where live and r < t - 7) ol, max(t - r) filter (where live and r < t - 7) oo, count(*) filter (where live and dw) s
      into x from (select status, (reported_at at time zone 'Asia/Riyadh')::date r, (done_at at time zone 'Asia/Riyadh')::date d, coalesce(ext_cost, 0) + coalesce(parts_cost, 0) c, status in ('open','progress') live, down_from is not null and down_to is null dw from public.maint_orders where company_id = p_company and status <> 'cancelled') q;
    select count(*) filter (where next_due < t) l, max(t - next_due) filter (where next_due < t) lo, count(*) filter (where next_due between t and t + 6) w into y from public.maint_plans where company_id = p_company and active;
    return public.rpt_sec(array[public.rpt_k('طلبات صيانة جديدة', 'New maintenance orders', '#/maintenance', x.n, x.np, false, null), public.rpt_k('أعمال صيانة أُنجزت', 'Maintenance completed', '#/maintenance', x.dn, x.dp), public.rpt_k('أوامر صيانة مفتوحة', 'Open maintenance orders', '#/maintenance', x.o), public.rpt_k('تكلفة الصيانة المنجزة', 'Cost of completed maintenance', '#/maintenance', x.c, x.cp, true, null)], array[
      public.rpt_t(2, 'أعطال أوقفت العمل ولم تُصلح', 'Breakdowns still stopping work', '#/maintenance', x.s), public.rpt_t(2, 'صيانة دورية فات موعدها', 'Planned maintenance overdue', '#/maintenance', y.l, y.lo),
      public.rpt_t(1, 'أوامر صيانة مفتوحة منذ أكثر من أسبوع', 'Maintenance orders open for over a week', '#/maintenance', x.ol, x.oo), public.rpt_t(1, 'صيانة دورية خلال 7 أيام', 'Planned maintenance within 7 days', '#/maintenance', y.w)]);
  elsif p_kind = 'fleet' then
    select count(*) filter (where status = 'done' and d >= p_a and d < p_b) n, count(*) filter (where status = 'done' and d >= p_pa and d < p_pb) np, coalesce(sum(greatest(end_km - start_km, 0)) filter (where status = 'done' and d >= p_a and d < p_b), 0) km, coalesce(sum(greatest(end_km - start_km, 0)) filter (where status = 'done' and d >= p_pa and d < p_pb), 0) kp, count(*) filter (where status = 'requested') w
      into x from (select status, start_km, end_km, (ended_at at time zone 'Asia/Riyadh')::date d from public.fleet_trips where company_id = p_company) q;
    select count(*) n, count(*) filter (where least(istimara_expiry, insurance_expiry, inspection_expiry) < t) e, max(t - least(istimara_expiry, insurance_expiry, inspection_expiry)) filter (where least(istimara_expiry, insurance_expiry, inspection_expiry) < t) eo,
           count(*) filter (where least(istimara_expiry, insurance_expiry, inspection_expiry) >= t and least(istimara_expiry, insurance_expiry, inspection_expiry) <= t + 30) s, count(*) filter (where next_service_date <= t) sv into y from public.vehicles where company_id = p_company and active;
    select (select coalesce(sum(amount), 0) from public.vehicle_logs where company_id = p_company and day >= p_a and day < p_b) c, (select coalesce(sum(amount), 0) from public.vehicle_logs where company_id = p_company and day >= p_pa and day < p_pb) cp,
           (select count(*) from public.fleet_fines where company_id = p_company and status = 'open') f, (select count(*) from public.fleet_fines where company_id = p_company and status <> 'void' and paid_on is null and due_date < t) fl, (select count(*) from public.fleet_accidents where company_id = p_company and status = 'open') a into z;
    return public.rpt_sec(array[public.rpt_k('رحلات تمت', 'Trips completed', '#/fleet', x.n, x.np), public.rpt_k('كيلومترات الرحلات', 'Trip kilometres', '#/fleet', x.km, x.kp, false, null), public.rpt_k('مركبات نشطة', 'Active vehicles', '#/vehicles', y.n), public.rpt_k('مصروف المركبات', 'Vehicle expenses', '#/vehicles', z.c, z.cp, true, null)], array[
      public.rpt_t(2, 'مركبات وثائقها منتهية (الاستمارة أو التأمين أو الفحص)', 'Vehicles with expired registration, insurance or inspection', '#/vehicles', y.e, y.eo), public.rpt_t(2, 'مخالفات فات موعد سدادها', 'Traffic fines past due', '#/fleet', z.fl), public.rpt_t(1, 'حوادث مركبات لم تُغلق', 'Vehicle accidents not closed', '#/fleet', z.a),
      public.rpt_t(1, 'مخالفات لم يُحدد من يتحملها', 'Fines with nobody assigned', '#/fleet', z.f), public.rpt_t(1, 'طلبات رحلات تنتظر الرد', 'Trip requests waiting', '#/fleet', x.w), public.rpt_t(1, 'مركبات حان موعد صيانتها', 'Vehicles due for service', '#/vehicles', y.sv), public.rpt_t(1, 'وثائق مركبات تنتهي خلال 30 يوما', 'Vehicle documents expiring within 30 days', '#/vehicles', y.s)]);
  elsif p_kind = 'safety' then
    select count(*) filter (where occurred_on >= p_a and occurred_on < p_b) n, count(*) filter (where occurred_on >= p_pa and occurred_on < p_pb) np, coalesce(sum(days_lost) filter (where occurred_on >= p_a and occurred_on < p_b), 0) l, coalesce(sum(days_lost) filter (where occurred_on >= p_pa and occurred_on < p_pb), 0) lp,
           count(*) filter (where status = 'open') o, max(t - occurred_on) filter (where status = 'open') oo, count(*) filter (where status = 'open' and action_due < t) al into x from public.safety_incidents where company_id = p_company;
    select count(*) filter (where done_on >= p_a and done_on < p_b) n, count(*) filter (where done_on >= p_pa and done_on < p_pb) np, count(*) filter (where status = 'open' and n_crit > 0) c, count(*) filter (where status = 'open' and action_due < t) al,
           (select count(*) from public.safety_talks k where k.company_id = p_company and k.held_on >= p_a and k.held_on < p_b) tk, (select count(*) from public.safety_talks k where k.company_id = p_company and k.held_on >= p_pa and k.held_on < p_pb) tp into y from public.safety_inspections where company_id = p_company;
    return public.rpt_sec(array[public.rpt_k('حوادث السلامة', 'Safety incidents', '#/safety', x.n, x.np, false, false), public.rpt_k('أيام عمل ضاعت بسببها', 'Working days lost', '#/safety', x.l, x.lp, false, false), public.rpt_k('جولات تفتيش', 'Inspections', '#/safety', y.n, y.np), public.rpt_k('جلسات توعية', 'Safety talks', '#/safety', y.tk, y.tp)], array[
      public.rpt_t(2, 'حوادث سلامة لم تُغلق', 'Safety incidents not closed', '#/safety', x.o, x.oo), public.rpt_t(2, 'جولات تفتيش فيها ملاحظات حرجة', 'Inspections with critical findings', '#/safety', y.c), public.rpt_t(2, 'إجراءات سلامة فات موعدها', 'Safety actions overdue', '#/safety', x.al + y.al)]);
  elsif p_kind = 'shop' and public.module_on(p_company, 'sales') then
    select count(*) filter (where d >= p_a and d < p_b) n, count(*) filter (where d >= p_pa and d < p_pb) np, coalesce(sum(est_total) filter (where status <> 'rejected' and d >= p_a and d < p_b), 0) v, coalesce(sum(est_total) filter (where status <> 'rejected' and d >= p_pa and d < p_pb), 0) vp,
           count(*) filter (where dl >= p_a and dl < p_b) s, count(*) filter (where dl >= p_pa and dl < p_pb) sp, count(*) filter (where status = 'new') w, max(t - d) filter (where status = 'new') wo, count(*) filter (where status = 'accepted' and dl is null and db < t) l, max(t - db) filter (where status = 'accepted' and dl is null and db < t) lo
      into x from (select status, est_total, (created_at at time zone 'Asia/Riyadh')::date d, delivered_at::date dl, deliver_by::date db from public.shop_orders where company_id = p_company) q;
    return public.rpt_sec(array[public.rpt_k('طلبات المتجر', 'Shop orders', '#/shoporders', x.n, x.np), public.rpt_k('قيمة طلبات المتجر', 'Value of shop orders', '#/shoporders', x.v, x.vp, true), public.rpt_k('طلبات سُلّمت', 'Orders delivered', '#/shoporders', x.s, x.sp)], array[
      public.rpt_t(2, 'طلبات متجر تنتظر القبول', 'Shop orders waiting to be accepted', '#/shoporders', x.w, x.wo), public.rpt_t(2, 'طلبات متجر فات موعد تسليمها', 'Shop orders past their delivery date', '#/shoporders', x.l, x.lo)]);
  end if;
  return null;
end $$;
-- fourteen days of each: its first figure day by day
create or replace function public.dept_work_trend(p_company uuid, p_day date) returns jsonb
language sql stable security definer set search_path = public as $$
  with od as (select o.id, public.dept_kind(o.name, o.name_en) k from public.own_depts(p_company) o where coalesce(nullif(current_setting('waad.rb', true), ''), '') = ''),
  d as (select 'maint' k, (reported_at at time zone 'Asia/Riyadh')::date d from public.maint_orders where company_id = p_company and status <> 'cancelled' and reported_at >= (p_day - 14)::timestamptz
    union all select 'fleet', (ended_at at time zone 'Asia/Riyadh')::date from public.fleet_trips where company_id = p_company and status = 'done' and ended_at >= (p_day - 14)::timestamptz
    union all select 'safety', done_on from public.safety_inspections where company_id = p_company and done_on >= p_day - 13
    union all select 'shop', (created_at at time zone 'Asia/Riyadh')::date from public.shop_orders where company_id = p_company and created_at >= (p_day - 14)::timestamptz
    union all select 'recruit', (created_at at time zone 'Asia/Riyadh')::date from public.candidates where company_id = p_company and created_at >= (p_day - 14)::timestamptz),
  g as (select k, jsonb_object_agg(d, n) v from (select k, d, count(*) n from d where d between p_day - 13 and p_day group by 1, 2) z group by 1),
  n(k, ar, en) as (values ('maint', 'طلبات صيانة جديدة', 'New maintenance orders'), ('fleet', 'رحلات تمت', 'Trips completed'), ('safety', 'جولات تفتيش', 'Inspections'), ('shop', 'طلبات المتجر', 'Shop orders'), ('recruit', 'متقدمون جدد', 'New applicants'))
  select coalesce((select jsonb_object_agg(key, val) from (
    select 'd:' || od.id as key, jsonb_build_array(public.rpt_s(n.ar, n.en, false, public.rpt_fill(p_day - 13, coalesce(g.v, '{}')))) as val from od join n on n.k = od.k left join g on g.k = od.k
    union all select 'recruit', jsonb_build_array(public.rpt_s(n.ar, n.en, false, public.rpt_fill(p_day - 13, coalesce(g.v, '{}')))) from n left join g on g.k = n.k where n.k = 'recruit' and public.module_on(p_company, 'hr') and coalesce(nullif(current_setting('waad.rb', true), ''), '') = '') s), '{}') $$;
revoke all on function public.hr_sub_figs(uuid, date, date, date, date), public.dept_kind(text, text), public.dept_work_figs(uuid, text, date, date, date, date), public.dept_work_trend(uuid, date) from public, anon, authenticated;

-- ================= 3. into the reports =================
create or replace function public.fn_swap(p_fn regprocedure, p_old text, p_new text) returns void language plpgsql set search_path = public as $$
declare s text := pg_get_functiondef(p_fn);
begin
  if (length(s) - length(replace(s, p_old, ''))) / length(p_old) <> 1 then raise exception '0348: text not found once in %: %', p_fn, left(p_old, 90); end if;
  execute replace(s, p_old, p_new);
end $$;
revoke all on function public.fn_swap(regprocedure, text, text) from public, anon, authenticated;
do $p$
begin
  perform public.fn_swap('public.dept_section(uuid, text, text)', '(values (''hr'', ''hr'',', '(values (''recruit'', ''hr'', ''(توظيف|استقطاب|recruit|talent acq)'', 1.1), (''train'', ''hr'', ''(تدريب|training|learning)'', 1.2), (''hr'', ''hr'',');
  perform public.fn_swap('public.report_managers_suggest(uuid)', '(values (''hr'', ', '(values (''recruit'', ''(توظيف|استقطاب|recruit|talent acq)'', 1.1), (''train'', ''(تدريب|training|learning)'', 1.2), (''hr'', ');
  -- whoever has the HR section opens the two under it, as finance opens purchasing and inventory
  perform public.fn_swap('public.report_sections(uuid)', '  if ''fin'' = any(coalesce(extra, ''{}'')) then', '  if ''hr'' = any(s || coalesce(extra, ''{}'')) then s := s || array[''recruit'', ''train'']; end if;
  if ''fin'' = any(coalesce(extra, ''{}'')) then');
  perform public.fn_swap('public.day_report(uuid, date)', ' || public.own_dept_figs(', ' || public.hr_sub_figs(p_company, p_day, p_day + 1, p_day - 7, p_day - 6) || public.own_dept_figs(');
  perform public.fn_swap('public.day_report(uuid, date)', ' || public.own_dept_trend(p_company, p_day)', ' || public.own_dept_trend(p_company, p_day) || public.dept_work_trend(p_company, p_day)');
  perform public.fn_swap('public.owner_report(uuid, text, date, date)', ' || public.own_dept_figs(', ' || public.hr_sub_figs(p_company, a, b, pa, a) || public.own_dept_figs(');
  -- maintenance, transport, safety and the shop: their work first, then what waits about their staff (never attendance figures)
  perform public.fn_swap('public.own_dept_figs(uuid, date, date, date, date, jsonb)', '    r := r || jsonb_build_object(''d:'' || d.id, public.rpt_sec(k, w) || jsonb_build_object(', '    if whole and public.dept_kind(d.name, d.name_en) is not null and public.dept_work_figs(p_company, public.dept_kind(d.name, d.name_en), p_a, p_b, p_pa, p_pb) is not null then
      r := r || jsonb_build_object(''d:'' || d.id, (select jsonb_build_object(''k'', (m->''k'') || (public.rpt_sec(k[1:1], w)->''k''), ''t'', (m->''t'') || (public.rpt_sec(k, w)->''t''), ''lead'', 0, ''ar'', d.name, ''en'', coalesce(d.name_en, d.name)) from (select public.dept_work_figs(p_company, public.dept_kind(d.name, d.name_en), p_a, p_b, p_pa, p_pb) m) z));
      continue;
    end if;
    r := r || jsonb_build_object(''d:'' || d.id, public.rpt_sec(k, w) || jsonb_build_object(');
end $p$;
drop function public.fn_swap(regprocedure, text, text);

notify pgrst, 'reload schema';
