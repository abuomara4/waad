-- The ten-company trial: helper functions in their own schema. Everything is invented. Money and rules go through the system's own functions
-- (opening balances, invoices, bills, receipts, payroll); only raw facts (people, punches, leaves) are written straight, in bulk.
\set ON_ERROR_STOP 1
set client_min_messages = warning;
drop schema if exists s10 cascade; create schema s10;
create table s10.co(k text primary key, ix int, id uuid, cfg jsonb, brand text);
create function s10.h(t text) returns double precision language sql immutable as $$ select ('x' || substr(md5(t), 1, 8))::bit(32)::bigint / 4294967296.0::double precision $$;
create function s10.e(k text, g int) returns uuid language sql immutable as $$ select md5('s10e' || k || '.' || g)::uuid $$;
create function s10.u(k text, g int) returns uuid language sql immutable as $$ select md5('s10u' || k || '.' || g)::uuid $$;
create function s10.as_(u uuid) returns void language sql as $$ select set_config('request.jwt.claim.sub', u::text, false), set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated', 'aal', 'aal1')::text, false) $$;
create function s10.iban(n bigint) returns text language sql immutable as $$ select 'SA' || lpad((98 - ((b || '281000')::numeric % 97))::text, 2, '0') || b from (select '80' || lpad(n::text, 18, '0') b) x $$;
create function s10.pick(a text[], t text) returns text language sql immutable as $$ select a[1 + floor(s10.h(t) * cardinality(a))::int] $$;
create function s10.m0() returns date language sql stable as $$ select (date_trunc('month', public.riyadh_today()) - interval '5 months')::date $$;   -- first day of the six months

-- 1. the company, its people and its accounts --------------------------------------------------------------------------------------------
create function s10.company(c jsonb) returns uuid language plpgsql as $$
#variable_conflict use_column
declare k text := c->>'k'; ix int := (c->>'ix')::int; n int := (c->>'n')::int; b text := c->>'brand'; cid uuid; pw text := (select crypt(c->>'pw', gen_salt('bf', 4))); d jsonb; i int; mods text[]; s record; nd int := jsonb_array_length(c->'depts'); m0 date := s10.m0(); hd int[]; g int; gid uuid; par uuid;
  mn text[] := array['ماجد','ياسر','راكان','فارس','نايف','تركي','حسام','إياد','سلمان','معاذ','بدر','زياد','أنس','هشام','نواف','طلال','عبدالمجيد','جاسر','ريان','سعود','وليد','مشعل','عادل','فيصل'];
  fn_ text[] := array['ميساء','تهاني','أروى','أمل','هيفاء','نورة','ريم','دانة','لمى','سارة','غادة','وعد','رهام','جود'];
  fam text[] := array['العرعري','المزناوي','النخيلاني','البرقاني','الشعيباوي','الوادياني','الريحاني','السحابي','الهضباني','الطلحاني','الرملاوي','التلالي','الغديراني','السدراني'];
  xf text[] := array['عثمان','كاشف','أنيل','رحيم','جوزيه','كمال','سونيل','إمران','محمود','رامي','نزار','حسن','بلال','ديباك','ماركو','شفيق']; xl text[] := array['أحمد','خان','كومار','راجا','كروز','حسين','رحمن','مصطفى','إبراهيم','سليم','داود','منصور'];
  jobs text[] := array(select jsonb_array_elements_text(c->'jobs'));
  hb boolean := c->>'tier' in ('riyada','enterprise');
begin
  perform set_config('session_replication_role', 'origin', false);
  insert into auth.users(id, email, encrypted_password, last_sign_in_at) values (s10.u(k, 1), 'owner@' || k || '.test', pw, now() - interval '1 day');
  perform s10.as_(s10.u(coalesce(c->>'group_of', k), 1));
  if c ? 'group_of' then   -- a subsidiary inside another company's group, made as its owner makes it
    select id into par from s10.co where s10.co.k = c->>'group_of';
    select group_id into gid from public.companies where id = par;
    if gid is null then gid := public.group_create(par, 'مجموعة ' || (select brand from s10.co where id = par)); end if;
    cid := public.group_company_create(gid, c->>'name', '3' || lpad((7000000 + ix * 1013)::text, 13, '0') || '3', '10' || lpad((400000 + ix * 37)::text, 8, '0'), true);
  else
    cid := public.create_company(c->>'name', '3' || lpad((7000000 + ix * 1013)::text, 13, '0') || '3', '10' || lpad((400000 + ix * 37)::text, 8, '0'));
  end if;
  insert into s10.co values (k, ix, cid, c, b);
  select modules into mods from public.platform_plans where tier = c->>'tier' and active and not coalesce(legacy, false) limit 1;
  update public.company_subscriptions set status = 'active', plan = c->>'tier', plan_id = (select id from public.platform_plans where tier = c->>'tier' and active and not coalesce(legacy, false) limit 1), modules = mods,
    max_employees = case c->>'tier' when 'enterprise' then null when 'riyada' then 500 when 'numow' then 150 else 50 end, sub_ends = public.riyadh_today() + 200, trial_ends = null, contract_start = public.riyadh_today() - 165, contract_end = public.riyadh_today() + 200,
    monthly_amount = case c->>'tier' when 'enterprise' then 4999 when 'riyada' then 2499 when 'numow' then 1299 else 699 end where company_id = cid;
  update public.companies set industry = c->>'industry', name_en = c->>'name_en', address = 'طريق ' || b || '، الرياض', city = 'الرياض', district = 'حي ' || b, street = 'شارع ' || b, bld_no = lpad((1000 + ix)::text, 4, '0'), postal_code = '12' || lpad(ix::text, 3, '0'),
    phone = '0119' || lpad(ix::text, 6, '0'), email = 'info@' || k || '.test', att_enabled = true, att_start = m0, att_geofence = true, att_deduct_late = coalesce((c->>'late')::boolean, true),
    uses_pos = coalesce((c->>'pos')::boolean, false), uses_cs = coalesce((c->>'cs')::boolean, true), uses_mfg = coalesce((c->>'mfg')::boolean, false) where id = cid;
  insert into public.holidays(company_id, day, name) values (cid, make_date(extract(year from m0)::int, 9, 23), 'اليوم الوطني') on conflict do nothing;
  -- branches, places, stores
  for d, i in select x, o from jsonb_array_elements(c->'branches') with ordinality z(x, o) loop
    if hb then insert into public.branches(id, company_id, code, name, city, is_main, active) values (md5('s10b' || k || i)::uuid, cid, 'B' || i, d->>'name' || ' ' || b, d->>'city', false, true) on conflict do nothing; end if;
    insert into public.work_sites(id, company_id, name, lat, lng, radius_m, branch_id) values (md5('s10s' || k || i)::uuid, cid, 'موقع ' || (d->>'name') || ' ' || b, (d->>'lat')::numeric, (d->>'lng')::numeric, 500, case when hb then md5('s10b' || k || i)::uuid end);
    if 'stock' = any(mods) then insert into public.warehouses(id, company_id, code, name, branch_id, is_default) values (md5('s10w' || k || i)::uuid, cid, 'WH' || i, 'مستودع ' || (d->>'name') || ' ' || b, case when hb and i > 1 then md5('s10b' || k || i)::uuid end, false); end if;
  end loop;
  insert into public.shifts(id, company_id, name, start_time, end_time, grace_min, work_days, is_default, break_min) select md5('s10h' || k || v.n)::uuid, cid, v.nm || ' ' || b, v.a::time, v.z::time, 15, v.wd::int[], false, v.br
    from (values ('off', 'الدوام الرسمي', '08:00', '17:00', '{0,1,2,3,4}', 60), ('mor', 'الوردية الصباحية', '07:00', '15:30', '{0,1,2,3,4,6}', 30), ('eve', 'الوردية المسائية', '15:00', '23:30', '{0,1,2,3,4,6}', 30),
                 ('nig', 'الوردية الليلية', '23:00', '07:00', '{0,1,2,3,4}', 30), ('par', 'دوام جزئي', '16:00', '20:00', '{0,1,2,3,4}', 0), ('sch', 'دوام المدرسة', '06:45', '14:15', '{0,1,2,3,4}', 30)) v(n, nm, a, z, wd, br)
   where not exists(select 1 from public.shifts z where z.company_id = cid and z.name = v.nm || ' ' || b);
  update public.shifts set is_default = false where company_id = cid and is_default; update public.shifts set is_default = true where id = md5('s10h' || k || case when c->>'k' = 'c100' then 'sch' else 'off' end)::uuid;
  delete from public.departments dd where dd.company_id = cid and not exists(select 1 from public.employees where department_id = dd.id);
  insert into public.departments(id, company_id, name, name_en) select md5('s10d' || k || o)::uuid, cid, x->>'n', x->>'en' from jsonb_array_elements(c->'depts') with ordinality z(x, o);
  -- people: 1 owner, 2 admin, 3 HR, 4 finance, 5 accountant, 6 sales, 7 stores (or a manager), 8 purchasing (or an employee), then the heads of the other departments, then the rest
  create temp table if not exists pp(g int primary key, dep int, mgr int, sal numeric, sa boolean, fem boolean, sh text, br int, job text, hire date, endd date) on commit drop; truncate pp;
  insert into pp(g) select generate_series(1, n);
  -- departments by weight; the special people go to their own
  update pp set dep = (select o::int from (select o, sum((x->>'w')::numeric) over (order by o) / sum((x->>'w')::numeric) over () cum from jsonb_array_elements(c->'depts') with ordinality z(x, o)) q where q.cum >= s10.h(k || 'dep' || pp.g) - 1e-9 order by o limit 1);
  for d, i in select x, o from jsonb_array_elements(c->'depts') with ordinality z(x, o) loop
    g := case d->>'t' when 'adm' then 2 when 'hr' then 3 when 'fin' then 4 when 'sales' then 6 when 'store' then case when n >= 25 then 7 end when 'purch' then case when n >= 25 then 8 end end;
    if g is null then g := case when n >= 25 then 8 + i else 7 end; end if;
    hd[i] := g; update pp set dep = i, mgr = 1 where pp.g = hd[i];
    if d->>'t' = 'fin' then update pp set dep = i, mgr = 4 where pp.g = 5; end if;
  end loop;
  update pp set dep = coalesce((select o::int from jsonb_array_elements(c->'depts') with ordinality z(x, o) where x->>'t' = 'adm' limit 1), 1) where pp.g = 1;
  -- teams of about 20 inside a department: a leader under the head, the rest under the leader
  update pp p set mgr = case when q.lead = p.g or q.lead is null then hd[p.dep] else q.lead end from (select x.g, x.dep, case when count(*) over (partition by x.dep) > 25 then first_value(x.g) over (partition by x.dep, x.t order by x.g) end lead
     from (select z.g, z.dep, (row_number() over (partition by z.dep order by z.g) - 1) / 20 t from pp z where z.mgr is null and z.g > 1) x) q where q.g = p.g and p.g > 1;
  update pp set sa = g <= 8 or s10.h(k || 'sa' || g) < (c->>'saudi')::numeric, fem = g > 2 and s10.h(k || 'fe' || g) < (c->>'women')::numeric, br = case when g <= 8 then 1 else 1 + floor(s10.h(k || 'br' || g) * jsonb_array_length(c->'branches'))::int end;
  update pp set sh = case when g <= 8 or g = any(hd) then null else (select x->>'s' from (select x, sum((x->>'w')::numeric) over (order by o) / sum((x->>'w')::numeric) over () cum from jsonb_array_elements(c->'shifts') with ordinality z(x, o)) q where q.cum >= s10.h(k || 'sh' || pp.g) - 1e-9 order by cum limit 1) end,
    sal = case when g = 1 then 38000 when g = 2 then 21000 when g in (3, 4) then 18500 when g = 6 then 14500 when g <= 8 then 9500 when g = any(hd) then 13500 when sa then 4000 + 100 * floor(s10.h(k || 'sl' || g) * 60) else 1800 + 100 * floor(s10.h(k || 'sl' || g) * 42) end,
    job = case when g = 1 then 'المدير العام' when g = 2 then 'مدير الإدارة' when g = 3 then 'مدير الموارد البشرية' when g = 4 then 'المدير المالي' when g = 5 then 'محاسب' when g = 6 then 'مدير المبيعات' when g = 7 and n >= 25 then 'أمين مستودع' when g = 8 and n >= 25 then 'مسؤول مشتريات' when g = any(hd) then 'مدير قسم' else s10.pick(jobs, k || 'jb' || g) end,
    hire = case when g > 8 and not g = any(hd) and s10.h(k || 'jo' || g) < 0.05 then m0 + 3 + floor(s10.h(k || 'jd' || g) * 140)::int else date '2015-02-01' + floor(s10.h(k || 'hd' || g) * 4100)::int end;
  update pp set endd = m0 + 50 + floor(s10.h(k || 'ed' || g) * 90)::int where g > 8 + nd and s10.h(k || 'lv' || g) < 0.02 and hire < m0 and not exists(select 1 from pp z where z.mgr = pp.g);
  insert into public.employees(id, company_id, emp_no, full_name, full_name_en, national_id, is_saudi, nationality, gender, job_title, job_title_en, department_id, hire_date, basic, housing, transport, iban, phone, email, birth_date, marital_status, shift_id, is_muslim, branch_id, work_site_id, att_any_place, short_address)
  select s10.e(k, p.g), cid, (1000 + p.g)::text, case when p.sa then s10.pick(case when p.fem then fn_ else mn end, k || 'n1' || p.g) || ' ' || s10.pick(mn, k || 'n2' || p.g) || ' ' || s10.pick(fam, k || 'n3' || p.g) else s10.pick(xf, k || 'n1' || p.g) || ' ' || s10.pick(xl, k || 'n3' || p.g) end || ' ' || b,
         'Staff ' || k || ' ' || (1000 + p.g), case when p.sa then '1' else '2' end || lpad((ix * 10000 + p.g)::text, 9, '0'), p.sa, case when p.sa then 'SA' else s10.pick(array['EG','IN','PK','BD','PH','YE','SD','JO','SY','NP'], k || 'na' || p.g) end,
         case when p.fem then 'f' else 'm' end, p.job, null, md5('s10d' || k || p.dep)::uuid, p.hire, p.sal, round(p.sal * 0.25, 2), case when p.sal < 3000 then 200 else 500 end, s10.iban(ix * 100000 + p.g), '05' || lpad((ix * 100000 + p.g)::text, 8, '0'), 'e' || (1000 + p.g) || '@' || k || '.test',
         date '1975-03-01' + floor(s10.h(k || 'bd' || p.g) * 9000)::int, case when s10.h(k || 'ms' || p.g) < 0.6 then 'married' else 'single' end, md5('s10h' || k || case p.sh when 'rem' then 'off' when 'rot' then 'mor' else p.sh end)::uuid, p.sa or s10.h(k || 'mu' || p.g) < 0.8, case when hb then md5('s10b' || k || p.br)::uuid end, md5('s10s' || k || p.br)::uuid, p.sh is not distinct from 'rem', 'RRRD' || lpad((ix * 10 + p.g % 1000)::text, 4, '0')
    from pp p order by p.g;
  update public.employees x set manager_id = s10.e(k, p.mgr) from pp p where x.id = s10.e(k, p.g) and p.mgr is not null;
  update public.departments x set head_id = s10.e(k, hd[o::int]) from generate_series(1, nd) o where x.id = md5('s10d' || k || o)::uuid;
  update public.branches x set manager_id = s10.e(k, hd[1 + (o::int % nd)]) from generate_series(1, jsonb_array_length(c->'branches')) o where x.id = md5('s10b' || k || o)::uuid;
  update public.employees x set end_date = p.endd, end_reason = 'resign' from pp p where x.id = s10.e(k, p.g) and p.endd is not null;
  -- rises on the first day of the fourth month for one in twenty
  perform set_config('waad.sal_on', (m0 + interval '3 months')::date::text, false), set_config('waad.sal_reason', 'علاوة سنوية', false);
  update public.employees x set basic = x.basic + 300, housing = round((x.basic + 300) * 0.25, 2) from pp p where x.id = s10.e(k, p.g) and p.hire < m0 and p.endd is null and p.g > 8 and s10.h(k || 'ra' || p.g) < 0.05;
  perform set_config('waad.sal_on', '', false), set_config('waad.sal_reason', '', false);
  insert into public.employee_allowances(company_id, employee_id, name, amount, start_on) select cid, s10.e(k, p.g), 'بدل طبيعة عمل', 400, p.hire from pp p where s10.h(k || 'al' || p.g) < 0.08 and p.g > 8;
  -- accounts: every person signs in with the company code and his number; the owner by e-mail
  insert into auth.users(id, email, encrypted_password, last_sign_in_at) select s10.u(k, p.g), lower((1000 + p.g) || '.' || (select code from public.companies where id = cid)) || '@staff.waad.app', pw, now() - interval '2 days' from pp p where p.g > 1 and p.endd is null;
  if c ? 'group_of' then null; else update public.members set employee_id = s10.e(k, 1) where company_id = cid and user_id = s10.u(k, 1); end if;
  insert into public.members(company_id, user_id, role, employee_id, must_change_password) select cid, s10.u(k, p.g), case when p.g = 2 then 'admin' when p.g = 3 then 'hr' when p.g = 4 then 'finance' when p.g in (5, 6) then 'accountant' when p.g = 7 and n >= 25 then 'storekeeper' when p.g = 8 and n >= 25 then 'accountant' when p.g = any(hd) or p.g = 7 then 'manager' else 'employee' end, s10.e(k, p.g), false from pp p where p.g > 1 and p.endd is null;
  insert into public.member_perms(company_id, user_id, perm) select cid, s10.u(k, v.g), v.p from (values (6, 'sales'), (6, 'mkt'), (6, 'price'), (8, 'purch'), (8, 'items')) v(g, p) where v.g = 6 or n >= 25 on conflict do nothing;
  if n >= 60 and hb and jsonb_array_length(c->'branches') > 1 then   -- an HR officer and a finance officer who see the second branch only, one from IT, two cashiers
    update public.members m set role = v.r, branches = case when v.r in ('hr','finance') then array[md5('s10b' || k || 2)::uuid] end, branch_strict = v.r in ('hr','finance') from (values (n - 1, 'hr'), (n - 2, 'finance'), (n - 3, 'itadmin'), (n - 4, 'accountant'), (n - 5, 'accountant')) v(g, r) where m.user_id = s10.u(k, v.g) and m.company_id = cid;
    insert into public.member_perms(company_id, user_id, perm) select cid, s10.u(k, x), 'sales' from unnest(array[n - 4, n - 5]) x where exists(select 1 from public.members where user_id = s10.u(k, x)) on conflict do nothing;
  end if;
  return cid;
end $$;

-- 2. six months of attendance, leaves, advances and penalties -----------------------------------------------------------------------------
create function s10.time_(k text) returns void language plpgsql as $$
#variable_conflict use_column
declare cid uuid := (select id from s10.co where s10.co.k = $1); c jsonb := (select cfg from s10.co where s10.co.k = $1); m0 date := s10.m0(); t date := public.riyadh_today(); n int := (c->>'n')::int; r record;
begin
  -- the rotating teams: two mornings, two nights, two days off
  if exists(select 1 from jsonb_array_elements(c->'shifts') x where x->>'s' = 'rot') then
    insert into public.shift_roster(company_id, employee_id, day, shift_id, off) select cid, e.id, d::date, case when z.p < 2 then md5('s10h' || k || 'mor')::uuid when z.p < 4 then md5('s10h' || k || 'nig')::uuid end, z.p >= 4
      from public.employees e cross join generate_series(m0, t + 14, interval '1 day') d cross join lateral (select ((d::date - m0) + (e.emp_no::int % 3) * 2) % 6 p) z
     where e.company_id = cid and e.shift_id = md5('s10h' || k || 'mor')::uuid and s10.h(k || 'ro' || e.emp_no) < 0.5;
  end if;
  -- leaves: annual in one month, sick or unpaid in others; one in a hundred is sick for 45 days (Art. 117: 30 days in full, then three quarters)
  insert into public.requests(company_id, employee_id, kind, sub, from_date, to_date, days, route, step, status, created_by, decided_at, note)
  select cid, e.id, 'leave', v.s, v.a, v.z, v.z - v.a + 1, '{}', 0, 'approved', null, now(), 'إجازة ' || (c->>'brand')
    from public.employees e cross join lateral (select e.emp_no x, floor(s10.h(k || 'm1' || e.emp_no) * 5)::int m1, s10.h(k || 'lk' || e.emp_no) lk) q cross join lateral (
      select 'sick' s, (m0 + interval '1 month')::date a, (m0 + interval '1 month')::date + 44 z where q.lk < 0.01
      union all select 'annual', (m0 + make_interval(months => q.m1))::date + 1, (m0 + make_interval(months => q.m1))::date + 1 + 4 + floor(s10.h(k || 'ld' || q.x) * 14)::int where q.lk between 0.01 and 0.55
      union all select 'sick', (m0 + make_interval(months => (q.m1 + 2) % 6))::date + 4, (m0 + make_interval(months => (q.m1 + 2) % 6))::date + 4 + floor(s10.h(k || 'sd' || q.x) * 4)::int where q.lk between 0.40 and 0.70
      union all select 'unpaid', (m0 + make_interval(months => (q.m1 + 4) % 6))::date + 9, (m0 + make_interval(months => (q.m1 + 4) % 6))::date + 9 + floor(s10.h(k || 'ud' || q.x) * 5)::int where q.lk between 0.52 and 0.58) v
   where e.company_id = cid and e.hire_date < m0 - 200 and (e.end_date is null or v.z < e.end_date) and v.z < t;
  perform set_config('session_replication_role', 'replica', false);   -- raw punches in bulk: no audit line for each
  insert into public.attendance(company_id, employee_id, day, shift_id, check_in, check_out, in_lat, in_lng, in_acc, sched_start, sched_end, late_min, early_min, worked_min, extra_min, ot_min, source)
  select cid, z.id, z.d, z.sid, z.ss + make_interval(mins => z.li), z.se + make_interval(mins => z.lo), z.lat + round((s10.h(z.id || 'g' || z.d)::numeric - 0.5) * 0.0005, 6), z.lng + round((s10.h(z.id || 'j' || z.d)::numeric - 0.5) * 0.0005, 6), 12,   -- a real phone never gives the same point twice
         z.ss, z.se, case when z.li > 15 then z.li else 0 end, case when z.lo < 0 then -z.lo else 0 end,
         case when w > 300 then w - z.br else w end, greatest(z.lo, 0), case when z.lo >= 60 then (z.lo / 30) * 30 else 0 end, 'self'
    from (select y.*, (extract(epoch from y.se - y.ss) / 60)::int + y.lo - y.li w from (
      select e.id, d::date d, s.id sid, s.break_min br, public.riyadh_ts(d::date, s.start_time) ss, public.riyadh_ts(d::date + case when s.end_time <= s.start_time then 1 else 0 end, s.end_time) se, w.lat, w.lng,
             case when s10.h(e.id || 'a' || d::date) < 0.08 then 16 + floor(s10.h(e.id || 'b' || d::date) * 45)::int else -10 + floor(s10.h(e.id || 'b' || d::date) * 20)::int end li,
             case when s10.h(e.id || 'c' || d::date) < 0.04 then -5 - floor(s10.h(e.id || 'e' || d::date) * 35)::int when s10.h(e.id || 'c' || d::date) < 0.11 then 60 + floor(s10.h(e.id || 'e' || d::date) * 70)::int else floor(s10.h(e.id || 'e' || d::date) * 10)::int end lo
        from public.employees e left join public.work_sites w on w.id = e.work_site_id cross join generate_series(m0, t - 1, interval '1 day') d left join public.shift_roster r on r.employee_id = e.id and r.day = d::date
        join public.shifts s on s.id = case when r.employee_id is not null then r.shift_id else coalesce(e.shift_id, (select x.id from public.shifts x where x.company_id = cid and x.is_default)) end
       where e.company_id = cid and d::date >= e.hire_date and (e.end_date is null or d::date <= e.end_date) and (r.employee_id is not null and not r.off or r.employee_id is null and extract(dow from d)::int = any(s.work_days))
         and s10.h(e.id || 'x' || d::date) >= 0.012 and not exists(select 1 from public.holidays h where h.company_id = cid and h.day = d::date)
         and not exists(select 1 from public.requests q where q.employee_id = e.id and q.kind = 'leave' and q.status = 'approved' and d::date between q.from_date and q.to_date)) y) z;
  perform set_config('session_replication_role', 'origin', false);
  -- advances over some months (Art. 92: a tenth of the wage a month unless he agreed in writing) and fines
  insert into public.requests(company_id, employee_id, kind, amount, payload, route, step, status, decided_at, note)
  select cid, e.id, 'advance', round(public.gross_wage(e) * 0.4, 0), jsonb_build_object('inst', 5), '{}', 0, 'approved', now(), 'سلفة ' || (c->>'brand') from public.employees e where e.company_id = cid and e.hire_date < m0 - 100 and s10.h(k || 'av' || e.emp_no) < 0.05;
  insert into public.penalties(company_id, employee_id, code, occurred_on, discovered_on, description, step, action, daily_wage, fine, status, inv_mode, inv_on, inv_text, decided_on, notified_on, decision_note)
  select cid, e.id, 'T04', x.d, x.d, 'تأخر متكرر ' || (c->>'brand'), 2, 'p50', round(public.gross_wage(e) / 30, 2), round(public.gross_wage(e) / 60, 2), 'applied', 'written', x.d + 1, 'أفاد بتعطل سيارته', x.d + 2, x.d + 3, 'طبقت اللائحة'
    from public.employees e cross join lateral (select (m0 + 12 + floor(s10.h(k || 'pd' || e.emp_no) * 120)::int) d) x where e.company_id = cid and e.end_date is null and e.hire_date < m0 - 100 and s10.h(k || 'pn' || e.emp_no) < 0.04;
end $$;

-- 3. books: opening, suppliers' bills, invoices, receipts and payments through the posting functions --------------------------------------------
create function s10.doc(k text, g int, what text) returns uuid language sql immutable as $$ select md5('s10' || what || k || '.' || g)::uuid $$;
create function s10.books(k text) returns void language plpgsql as $$
#variable_conflict use_column
declare cid uuid := (select id from s10.co where s10.co.k = $1); c jsonb := (select cfg from s10.co where s10.co.k = $1); b text := c->>'brand'; ix int := (c->>'ix')::int; m0 date := s10.m0(); t date := public.riyadh_today(); n int := (c->>'n')::int; pay numeric; f jsonb := c->'f';
  ni int := (f->>'items')::int; nc int := (f->>'cust')::int; ns int := (f->>'supp')::int; mm int; i int; j int; nl int; d date; ls jsonb; v uuid; tot numeric; stock boolean; hi date; seed text;
begin
  select sum(public.gross_wage(e)) into pay from public.employees e where e.company_id = cid; stock := ni > 0 and exists(select 1 from public.company_subscriptions s where s.company_id = cid and 'stock' = any(s.modules));
  perform s10.as_(s10.u(coalesce(c->>'group_of', k), 1));
  perform public.opening_post(cid, m0 - 1, jsonb_build_array(jsonb_build_object('t', 'acc', 'a', '1120', 'd', round(pay * 9, -3)), jsonb_build_object('t', 'acc', 'a', '1110', 'd', 20000), jsonb_build_object('t', 'acc', 'a', '1700', 'd', round(pay * 2, -3)), jsonb_build_object('t', 'acc', 'a', '3100', 'c', round(pay * 9, -3) + round(pay * 2, -3) + 20000)));
  insert into public.parties(id, company_id, kind, name, vat_no, phone, city, email, terms_days, country) select s10.doc(k, g, 'cu'), cid, 'customer', s10.pick(array['مؤسسة','شركة','مجموعة','متجر'], k || 'ck' || g) || ' ' || s10.pick(array['الأفق','الربوة','الساحل','المدار','السنابل','الواحة','المنارة','الركن'], k || 'cn' || g) || ' ' || g || ' ' || b,
    case when g % 5 <> 0 and g % 12 <> 7 then '3' || lpad((8000000 + ix * 100000 + g)::text, 13, '0') || '3' end, '05' || lpad((50000000 + ix * 100000 + g)::text, 8, '0'), s10.pick(array['الرياض','جدة','الدمام'], k || 'cc' || g), 'c' || g || '@' || k || '.test', 30, case when g % 12 = 7 then 'AE' else 'SA' end from generate_series(1, nc) g;
  insert into public.parties(id, company_id, kind, name, vat_no, phone, city, email, terms_days, iban) select s10.doc(k, g, 'su'), cid, 'supplier', 'توريدات ' || s10.pick(array['الأفق','الربوة','الساحل','المدار','السنابل','الواحة'], k || 'sn' || g) || ' ' || g || ' ' || b,
    '3' || lpad((9000000 + ix * 100000 + g)::text, 13, '0') || '3', '05' || lpad((60000000 + ix * 100000 + g)::text, 8, '0'), 'الرياض', 's' || g || '@' || k || '.test', 30, s10.iban(ix * 100000 + 50000 + g) from generate_series(1, ns) g;
  insert into public.items(id, company_id, code, name, type, unit, sale_price, reorder_level, category, purchase_price) select s10.doc(k, g, 'it'), cid, 'IT' || lpad(g::text, 4, '0'), s10.pick(array(select jsonb_array_elements_text(f->'goods')), k || 'ig' || g) || ' ' || g || ' ' || b, 'stock', 'قطعة', round(p * 1.35, 2), 20, 'فئة ' || (1 + g % 8), p
    from (select g, round((5 + s10.h(k || 'ip' || g) * (f->>'cost')::numeric)::numeric, 2) p from generate_series(1, case when stock then ni else 0 end) g) z;
  insert into public.items(id, company_id, code, name, type, unit, sale_price, vat_rate, vat_exempt_code, vat_exempt_reason) select s10.doc(k, g, 'sv'), cid, 'SV' || lpad(g::text, 3, '0'), s10.pick(array(select jsonb_array_elements_text(f->'services')), k || 'ig' || g) || ' ' || g || ' ' || b, 'service', 'خدمة', round((200 + s10.h(k || 'vp' || g) * (f->>'svc')::numeric)::numeric, 0), case when f ? 'zc' and g <= 12 * (f->>'zero')::numeric then 0 else 15 end, case when f ? 'zc' and g <= 12 * (f->>'zero')::numeric then f->>'zc' end, case when f ? 'zc' and g <= 12 * (f->>'zero')::numeric then 'نسبة الصفر' end from generate_series(1, 12) g;
  if not exists(select 1 from public.company_subscriptions s where s.company_id = cid and 'sales' = any(s.modules)) then   -- the plan «أساس» has no invoices: the accountant writes journals
    for mm in 0..5 loop hi := least((m0 + make_interval(months => mm + 1))::date - 1, t);
      for i in 1..(f->>'bills')::int loop
        d := least((m0 + make_interval(months => mm))::date + (i * 26 / (f->>'bills')::int), hi); tot := round((pay * 1.3 / (f->>'bills')::int * (0.7 + s10.h(k || 'jr' || mm || i) * 0.6))::numeric, 2);
        perform public.post_manual_journal(cid, d, 'إيراد خدمات ' || i || ' ' || b, jsonb_build_array(jsonb_build_object('a', '1120', 'd', tot + round(tot * 0.15, 2)), jsonb_build_object('a', '4200', 'c', tot), jsonb_build_object('a', '2200', 'c', round(tot * 0.15, 2))));
        perform public.post_manual_journal(cid, d, 'مصروف ' || i || ' ' || b, jsonb_build_array(jsonb_build_object('a', (array['5300','5400','5500'])[1 + i % 3], 'd', round(tot * 0.1, 2)), jsonb_build_object('a', '1400', 'd', round(round(tot * 0.1, 2) * 0.15, 2)), jsonb_build_object('a', '1120', 'c', round(tot * 0.1, 2) + round(round(tot * 0.1, 2) * 0.15, 2))));
      end loop; end loop;
    return;
  end if;
  -- first stock, then every month
  if stock then
    i := 0;
    while i < ni loop
      select jsonb_agg(jsonb_build_object('item', z.id, 'qty', z.q, 'price', z.p)) into ls from (select it2.id, 200 + floor(s10.h(k || 'q0' || g) * 400) q, it2.purchase_price p from generate_series(i + 1, least(i + 12, ni)) g join public.items it2 on it2.id = s10.doc(k, g, 'it')) z;
      v := public.post_purchase_bill_wh(cid, jsonb_build_object('party', s10.doc(k, 1 + (i / 12) % ns, 'su'), 'ref', 'OP-' || i, 'date', m0, 'due', m0 + 30, 'lines', ls));
      i := i + 12;
    end loop;
  end if;
  for mm in 0..5 loop
    hi := least((m0 + make_interval(months => mm + 1))::date - 1, t); exit when (m0 + make_interval(months => mm))::date > t;
    for i in 1..(f->>'bills')::int loop
      seed := k || 'bl' || mm || '.' || i; d := least((m0 + make_interval(months => mm))::date + floor(s10.h(seed) * 27)::int, hi); nl := 1 + floor(s10.h(seed || 'n') * 5)::int;
      if stock and i > 4 then
        select jsonb_agg(jsonb_build_object('item', z.id, 'qty', 40 + floor(s10.h(seed || 'q' || z.g) * 120), 'price', round(z.purchase_price * (0.95 + s10.h(seed || 'p' || z.g) * 0.12)::numeric, 2))) into ls
          from (select distinct on (it2.id) it2.id, it2.purchase_price, g from generate_series(1, nl) g join public.items it2 on it2.id = s10.doc(k, 1 + floor(s10.h(seed || 'i' || g) * ni)::int, 'it') order by it2.id) z;
      else ls := jsonb_build_array(jsonb_build_object('account', (array['5300','5400','5500'])[1 + i % 3], 'qty', 1, 'price', round((800 + s10.h(seed || 'e') * n * 60)::numeric, 2))); end if;
      v := public.post_purchase_bill_wh(cid, jsonb_build_object('party', s10.doc(k, 1 + floor(s10.h(seed || 's') * ns)::int, 'su'), 'ref', 'R' || mm || '-' || i, 'date', d, 'due', d + 30, 'lines', ls));
      if s10.h(seed || 'y') < 0.7 then select total into tot from public.purchase_bills where id = v; perform public.record_payment(cid, jsonb_build_object('direction', 'out', 'party', (select party_id from public.purchase_bills where id = v), 'bill', v, 'amount', tot, 'date', least(d + 12, t), 'account', '1120')); end if;
    end loop;
    for i in 1..(f->>'inv')::int loop
      seed := k || 'iv' || mm || '.' || i; d := least((m0 + make_interval(months => mm))::date + floor(s10.h(seed) * 27)::int, hi); nl := 1 + floor(s10.h(seed || 'n') * 4)::int;
      select jsonb_agg(z.l) into ls from (select distinct on (it2.id) jsonb_build_object('item', it2.id, 'qty', case when it2.type = 'stock' then 1 + floor(s10.h(seed || 'q' || g) * 6) else 1 + floor(s10.h(seed || 'q' || g) * (f->>'svq')::numeric) end, 'price', it2.sale_price, 'vat', case when px.country <> 'SA' then 0 else coalesce(it2.vat_rate, 15) end) l
         from generate_series(1, nl) g join public.parties px on px.id = s10.doc(k, 1 + floor(s10.h(seed || 's') * nc)::int, 'cu') join public.items it2 on it2.id = case when stock and s10.h(seed || 'k' || g) < (f->>'gs')::numeric then s10.doc(k, 1 + floor(s10.h(seed || 'i' || g) * ni)::int, 'it') else s10.doc(k, 1 + floor(s10.h(seed || 'i' || g) * 12)::int, 'sv') end order by it2.id) z;
      v := public.post_sales_invoice_wh(cid, jsonb_build_object('party', s10.doc(k, 1 + floor(s10.h(seed || 's') * nc)::int, 'cu'), 'date', d, 'due', d + 30, 'note', 'فاتورة ' || b, 'lines', ls));
      if s10.h(seed || 'y') < 0.75 then select total into tot from public.sales_invoices where id = v; if tot > 0 then perform public.record_payment(cid, jsonb_build_object('direction', 'in', 'party', (select party_id from public.sales_invoices where id = v), 'invoice', v, 'amount', case when s10.h(seed || 'h') < 0.1 then round(tot / 2, 2) else tot end, 'date', least(d + 9, t), 'account', '1120')); end if;
      elsif s10.h(seed || 'r') < 0.15 then
        perform public.post_credit_note(cid, jsonb_build_object('kind', 'sales', 'doc', v, 'reason', 'مرتجع ' || b, 'date', least(d + 3, t), 'lines', (select jsonb_agg(jsonb_build_object('line', l.id, 'qty', 1)) from (select id from public.sales_invoice_lines where invoice_id = v order by id limit 1) l)));
      end if;
    end loop;
    perform public.post_manual_journal(cid, hi, 'إهلاك ' || b, jsonb_build_array(jsonb_build_object('a', '5900', 'd', round(pay * 0.02, 2)), jsonb_build_object('a', '1700', 'c', round(pay * 0.02, 2))));
  end loop;
end $$;

-- 4. payrolls: five closed months, each prepared by HR, signed by HR and finance, approved by the owner and paid -------------------------------
create procedure s10.pay(k text) language plpgsql as $$
#variable_conflict use_column
declare cid uuid := (select id from s10.co where s10.co.k = $1); c jsonb := (select cfg from s10.co where s10.co.k = $1); m0 date := s10.m0(); d date; r uuid; left_ int; own uuid := s10.u(coalesce(c->>'group_of', k), 1); hr uuid := s10.u(k, 3); fin uuid := s10.u(k, 4);
begin
  if c ? 'group_of' then hr := own; fin := own; end if;
  for i in 0..4 loop
    d := (m0 + make_interval(months => i))::date; perform s10.as_(hr);
    r := public.payroll_prepare(cid, extract(year from d)::int, extract(month from d)::int, (d + interval '1 month' - interval '3 days')::date);
    loop select public.payroll_prepare_continue(r, 1000) into left_; exit when left_ = 0; end loop;
    perform public.payroll_sign(r); perform s10.as_(fin); perform public.payroll_sign(r); perform s10.as_(own); perform public.payroll_approve(r); perform public.payroll_mark_paid(r);
    commit;
  end loop;
end $$;

-- 5. the rest of a working company --------------------------------------------------------------------------------------------------------
create function s10.life(k text) returns void language plpgsql as $$
#variable_conflict use_column
declare cid uuid := (select id from s10.co where s10.co.k = $1); c jsonb := (select cfg from s10.co where s10.co.k = $1); b text := c->>'brand'; m0 date := s10.m0(); t date := public.riyadh_today(); n int := (c->>'n')::int; nc int := (c->'f'->>'cust')::int; np int := coalesce((c->>'projects')::int, 0); d record; own uuid := s10.u(coalesce(c->>'group_of', k), 1); v uuid; ch uuid; i int; mods text[] := (select modules from public.company_subscriptions where company_id = (select id from s10.co where s10.co.k = $1)); nd int := jsonb_array_length(c->'depts');
begin
  perform s10.as_(own);
  insert into public.contracts(company_id, employee_id, contract_type, start_date, end_date, first_start, status) select cid, e.id, case when e.is_saudi and s10.h(k || 'ct' || e.emp_no) < 0.5 then 'indefinite' else 'fixed' end, e.hire_date, case when e.is_saudi and s10.h(k || 'ct' || e.emp_no) < 0.5 then null else greatest(e.hire_date + 364, t + floor(s10.h(k || 'ce' || e.emp_no) * 330)::int - 10) end, e.hire_date, 'active' from public.employees e where e.company_id = cid and e.end_date is null;
  insert into public.employee_documents(company_id, employee_id, doc_type, doc_no, issue_date, expiry_date, notes) select cid, e.id, case when e.is_saudi then 'national_id' else 'iqama' end, e.national_id, t - 300, t + floor(s10.h(k || 'dx' || e.emp_no) * 500)::int - 20, 'وثيقة ' || b from public.employees e where e.company_id = cid and e.end_date is null;
  -- waiting requests, through the same function the screen calls
  for d in select e.id, m.user_id from public.employees e join public.members m on m.employee_id = e.id and m.company_id = cid where e.company_id = cid and e.end_date is null and e.hire_date < t - 400 and m.role = 'employee' and s10.h(k || 'pq' || e.emp_no) < 0.06 loop
    perform s10.as_(d.user_id); begin perform public.submit_request(cid, 'leave', 'annual', t + 30, t + 34, null, '{}', 'إجازة عائلية ' || b); exception when raise_exception then null; end; end loop;
  perform s10.as_(own);
  insert into public.company_announcements(company_id, title, body, kind) select cid, 'إعلان ' || g || ' ' || b, 'نص الإعلان الداخلي ' || b, 'ann' from generate_series(1, 6) g;
  insert into public.crm_leads(company_id, no, title, prospect, phone, source, stage, value, lost_reason, note, created_at) select cid, 'LEAD-' || lpad((g + 1000)::text, 4, '0'), 'فرصة ' || g || ' ' || b, 'عميل محتمل ' || g || ' ' || b, '05' || lpad((70000000 + g)::text, 8, '0'), s10.pick(array['website','referral','call','social','exhibition'], k || 'ls' || g), z.s, round((1000 + s10.h(k || 'lv' || g) * 60000)::numeric, 0), case when z.s = 'lost' then 'السعر أعلى' end, 'ملاحظة ' || b, now() - make_interval(days => floor(s10.h(k || 'lt' || g) * 170)::int)
    from generate_series(1, least(400, greatest(10, nc))) g cross join lateral (select s10.pick(array['new','contacted','qualified','proposal','negotiation','won','lost'], k || 'lg' || g) s) z where 'sales' = any(mods);
  insert into public.marketing_campaigns(company_id, no, name, channel, budget, spent, start_date, end_date, status) select cid, 'CMP-' || (100 + g), 'حملة ' || g || ' ' || b, s10.pick(array['social','google','email','event'], k || 'mc' || g), 5000 * g, 2000 * g, t - 60, t + 20, 'active' from generate_series(1, 4) g where 'sales' = any(mods);
  insert into public.service_tickets(company_id, no, party_id, contact, kind, subject, description, priority, status, created_at) select cid, 'TKT-' || lpad((g + 1000)::text, 4, '0'), s10.doc(k, 1 + g % nc, 'cu'), 'مسؤول ' || b, s10.pick(array['support','complaint','question','maintenance'], k || 'tk' || g), 'طلب خدمة ' || g || ' ' || b, 'وصف الطلب ' || b, s10.pick(array['low','normal','high'], k || 'tp' || g), s10.pick(array['new','open','waiting','resolved','closed'], k || 'ts' || g), now() - make_interval(days => floor(s10.h(k || 'td' || g) * 120)::int) from generate_series(1, least(300, n)) g;
  if 'proj' = any(mods) and np > 0 then
    insert into public.projects(id, company_id, no, name, party_id, billing, status, start_date, due_date, contract_value, cost_budget, manager_id, department_id, hourly_rate) select s10.doc(k, g, 'pj'), cid, 'PRJ-' || lpad((g + 1000)::text, 4, '0'), 'مشروع ' || g || ' ' || b, s10.doc(k, 1 + g % nc, 'cu'), case when g % 3 = 0 then 'hourly' else 'fixed' end, 'active', m0 + g, t + 60 + g, 500000 + 90000 * g, 350000 + 60000 * g, s10.e(k, 9), md5('s10d' || k || (1 + g % nd))::uuid, 250 from generate_series(1, np) g;
    insert into public.project_members(company_id, project_id, employee_id) select cid, s10.doc(k, 1 + (e.emp_no::int % np), 'pj'), e.id from public.employees e where e.company_id = cid and e.end_date is null and s10.h(k || 'pm' || e.emp_no) < 0.4 on conflict do nothing;
    insert into public.project_tasks(company_id, project_id, title, assignee_id, status, due_date, start_date) select cid, m.project_id, 'مهمة ' || z || ' ' || b, m.employee_id, s10.pick(array['todo','doing','done'], m.id || 't' || z), t + z * 5 - 10, t - 30 from public.project_members m cross join generate_series(1, 2) z where m.company_id = cid;
    insert into public.timesheets(company_id, project_id, employee_id, work_date, hours, billable, note, status) select cid, m.project_id, m.employee_id, a.day, 6, true, 'عمل ' || b, 'submitted' from public.project_members m join public.attendance a on a.employee_id = m.employee_id where m.company_id = cid and a.day >= t - 45;
  end if;
  insert into public.employee_documents(company_id, employee_id, doc_type, doc_no, issue_date, expiry_date) select cid, z.id, 'driving', z.national_id, t - 200, t + 900 from (select e.id, e.national_id from public.employees e where e.company_id = cid and e.end_date is null and e.emp_no::int > 1008 order by e.emp_no limit coalesce((c->>'cars')::int, 0)) z;
  insert into public.vehicles(company_id, plate, make, model, year, istimara_expiry, insurance_expiry, driver_id, notes) select cid, 'أ ب ج ' || (1000 * (c->>'ix')::int + g), 'تويوتا', 'هايلكس', 2022, t + g * 9, t + g * 11, (select e.id from public.employees e where e.company_id = cid and e.end_date is null and e.emp_no::int > 1008 order by e.emp_no offset g - 1 limit 1), 'مركبة ' || b from generate_series(1, coalesce((c->>'cars')::int, 0)) g;
  if c->>'k' in ('c060', 'c802') then
    insert into public.legal_matters(company_id, no, title, kind, status, description, counterparty) select cid, 'MAT-' || (1000 + g), 'قضية ' || g || ' ' || b, s10.pick(array['transaction','licensing','employment','regulatory','other'], k || 'lm' || g), 'open', 'تفاصيل ' || b, 'خصم ' || b from generate_series(1, 25) g; end if;
  if 'sales' = any(mods) and coalesce((c->>'pos')::boolean, false) then
    insert into public.pos_promos(company_id, name, kind, code, pct, min_total, max_uses) values (cid, 'كوبون مرة واحدة ' || b, 'coupon', 'ONCE1', 10, 0, 1), (cid, 'كوبون عام ' || b, 'coupon', 'OPEN10', 10, 0, 100000); end if;
  -- the department's work (0385): tasks through its function, six weeks of logs in bulk, some marked by the manager
  for d in select x.id, x.head_id, m.user_id from public.departments x join public.members m on m.employee_id = x.head_id and m.company_id = cid where x.company_id = cid loop
    perform s10.as_(own);
    begin perform public.work_task_save(cid, jsonb_build_object('scope', 'dept', 'dept', d.id, 'title', 'إنجاز خطة الشهر ' || b, 'period', 'month', 'target', 100, 'unit', 'وحدة')); perform public.work_task_save(cid, jsonb_build_object('scope', 'dept', 'dept', d.id, 'title', 'ترتيب ملفات القسم ' || b, 'period', 'date', 'due', t + 12, 'important', true)); exception when raise_exception then null; end;
    ch := public.chat_dept_open(cid, d.id);
    insert into public.chat_posts(channel_id, company_id, user_id, body, at) select ch, cid, m2.user_id, s10.pick(array['صباح الخير','تم إنهاء المطلوب','أحتاج توضيح الموعد','وصلت المواد','الاجتماع بعد الظهر'], ch || 'p' || g) || ' ' || b, now() - make_interval(mins => (g * 97)) from (select m3.user_id, row_number() over (order by m3.user_id) rn, count(*) over () ct from public.members m3 join public.employees e3 on e3.id = m3.employee_id where m3.company_id = cid and e3.department_id = d.id) m2 join generate_series(1, 60) g on g % m2.ct = m2.rn - 1;
  end loop;
  update public.work_task_people p set val = floor(s10.h(p.id::text) * 100), pct = floor(s10.h(p.id::text) * 100)::int, self_at = now(), note = 'أنجزت جزءا ' || b where p.company_id = cid and s10.h('q' || p.id) < 0.5 and exists(select 1 from public.work_tasks z where z.id = p.task_id and z.target is not null);
  insert into public.work_logs(company_id, employee_id, kind, day, body) select cid, a.employee_id, 'day', a.day, 'أنجزت أعمال اليوم المعتادة ' || b from public.attendance a join public.members m on m.employee_id = a.employee_id where a.company_id = cid and a.day >= t - 14 and s10.h('wl' || a.employee_id) < 0.4;
  -- the reports to people (0386): part of the plan «ريادة» and above
  perform s10.as_(own);
  if c->>'tier' not in ('riyada','enterprise') then return; end if;
  perform public.report_to_save(cid, s10.u(k, 4), '{"fin":["day","week","month"]}'::jsonb || case when 'sales' = any(mods) then '{"sales":["week"],"purch":["week"],"stock":["month"]}'::jsonb else '{}' end);
  perform public.report_to_save(cid, s10.u(k, 3), '{"hr":["day","week","month"]}'); perform public.report_to_save(cid, s10.u(k, 2), '{"exec":["week","month"],"hr":["month"]}');
end $$;
