-- 0336: administrative services, internal communication, reports and dashboards — the «غير موجودة» list (chunk c24).
-- Nothing here states a law or a rate. Every rule a company may want differently is a setting. Waad claims no link with any authority.
--   1. Fleet: cost per kilometre of each vehicle from its own log (odometer readings, fuel, maintenance) and the monthly fleet report.
--   2. Security: the gate log of vehicles and materials coming in and going out; material exit passes approved before anything
--      leaves (never by the person who asked); guard rounds by QR checkpoints scanned with the phone; keys and access cards handed
--      over and taken back, joined to the leaving employee's clearance.
--   3. A department head sends an announcement to his own department(s) (the company may turn it off); files in the team chat;
--      a suggestion box for the company itself (anonymous when the employee wants, answered by the owner/HR or the department head).
--   4. Reports: payroll, journal, stock movement and project sources in the custom report builder (read through each table's own
--      rules), a watermark on printouts, board packs kept as fixed copies, and the dashboards' own measures as KPIs of the library
--      (0307) that the balanced scorecard (0335, another chunk) reads.
-- Already there and NOT rebuilt (see the chunk report): the top-management and managers' chat groups and an automatic chat group per
-- department and per team that follow the org chart (0305); ODS export (sales9.js tablesOds); the Hijri date beside the Gregorian
-- one in screens and printouts and the «سري» classification line (0303 print settings).

create or replace function public.c24_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i + 1] in src) > 0 then i := i + 2; continue; end if;      -- already patched (a re-run)
    if position(p_pairs[i] in src) = 0 then raise exception '0336: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    src := replace(src, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.c24_patch(regprocedure, text[]) from public, anon, authenticated;

-- a QR or link token: two random UUIDs without dashes (244 random bits)
create or replace function public.tok64() returns text language sql volatile set search_path = public as $$
  select replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '') $$;
revoke all on function public.tok64() from public, anon, authenticated;

-- ================= 0. security settings: the guards, and whether materials need a pass to leave =================
create table public.security_cfg (
  company_id uuid primary key references public.companies(id) on delete cascade,
  guards uuid[] not null default '{}',                 -- employees who keep the gate log and walk the rounds
  out_needs_pass boolean not null default true,        -- materials leave only against an approved exit pass
  updated_by uuid, updated_at timestamptz not null default now()
);
create or replace function public.sec_guard(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.is_member(p_company) and public.my_employee(p_company) = any(s.guards), false) from public.security_cfg s where s.company_id = p_company $$;
create or replace function public.sec_ok(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.adm_desk(p_company), false) or coalesce(public.sec_guard(p_company), false) $$;
-- the companies where I keep the gate (the administrative desk 0309, or a named guard)
create or replace function public.sec_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m where m.user_id = (select auth.uid()) and public.sec_ok(m.company_id) $$;
create or replace function public.sec_me(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare s public.security_cfg;
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into s from public.security_cfg where company_id = p_company;
  return jsonb_build_object('desk', coalesce(public.adm_desk(p_company), false), 'guard', coalesce(public.sec_guard(p_company), false),
    'out_needs_pass', coalesce(s.out_needs_pass, true), 'guards', case when coalesce(public.adm_desk(p_company), false) then to_jsonb(coalesce(s.guards, '{}')) end);
end $$;
create or replace function public.sec_cfg_set(p_company uuid, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare g uuid[];
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'للمالك ومدير النظام والموارد البشرية' using errcode = '42501'; end if;
  g := coalesce((select array_agg(distinct x::uuid) from jsonb_array_elements_text(coalesce(p->'guards', '[]')) x), '{}');
  if exists(select 1 from unnest(g) x where not exists(select 1 from public.employees e where e.id = x and e.company_id = p_company)) then raise exception 'الحارس من موظفي المنشأة'; end if;
  if cardinality(g) > 200 then raise exception 'عدد الحراس كبير'; end if;
  insert into public.security_cfg(company_id) values (p_company) on conflict do nothing;
  update public.security_cfg set guards = g, out_needs_pass = coalesce((p->>'out_needs_pass')::boolean, out_needs_pass), updated_by = (select auth.uid()), updated_at = now() where company_id = p_company;
end $$;

-- ================= 1. fleet: cost per kilometre and the monthly report =================
-- km of a vehicle in a month = the highest odometer reading up to the month's end − the highest before the month (or the lowest
-- reading inside the month when there is none before). Costs are the log's amounts in the month by kind.
create or replace function public.fleet_month_report(p_company uuid, p_month date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare f date := date_trunc('month', coalesce(p_month, public.riyadh_today()))::date; t date; y0 date;
begin
  if not (coalesce(public.has_role(p_company, array['owner','admin','hr','finance']), false) or coalesce(public.fin_can(p_company, 'hr_cdocs'), false)) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  t := (f + interval '1 month' - interval '1 day')::date; y0 := date_trunc('year', f)::date;
  return jsonb_build_object('month', f, 'to', t, 'rows', coalesce((select jsonb_agg(r order by r->>'plate') from (
    select jsonb_build_object('id', v.id, 'plate', v.plate, 'make', v.make, 'model', v.model, 'driver_id', v.driver_id, 'odometer', v.odometer,
      'km', k.km, 'fuel', c.fuel, 'maint', c.maint, 'other', c.other, 'total', c.fuel + c.maint + c.other, 'liters', c.liters, 'fills', c.fills,
      'per_km', case when k.km > 0 then round((c.fuel + c.maint + c.other) / k.km, 3) end,
      'l100', case when k.km > 0 and c.liters > 0 then round(c.liters * 100 / k.km, 2) end,
      'ytd_total', yc.total, 'ytd_km', yk.km, 'ytd_per_km', case when yk.km > 0 then round(yc.total / yk.km, 3) end) r
      from public.vehicles v
      cross join lateral (select coalesce(sum(l.amount) filter (where l.kind = 'fuel'), 0) fuel, coalesce(sum(l.amount) filter (where l.kind in ('maintenance','service','repair')), 0) maint,
          coalesce(sum(l.amount) filter (where l.kind = 'other'), 0) other, coalesce(sum(l.liters), 0) liters, count(*) filter (where l.kind = 'fuel') fills
          from public.vehicle_logs l where l.vehicle_id = v.id and l.day between f and t) c
      cross join lateral (select greatest((select max(l.odometer) from public.vehicle_logs l where l.vehicle_id = v.id and l.day <= t)
          - coalesce((select max(l.odometer) from public.vehicle_logs l where l.vehicle_id = v.id and l.day < f), (select min(l.odometer) from public.vehicle_logs l where l.vehicle_id = v.id and l.day between f and t)), 0) km) k
      cross join lateral (select coalesce(sum(l.amount), 0) total from public.vehicle_logs l where l.vehicle_id = v.id and l.day between y0 and t) yc
      cross join lateral (select greatest((select max(l.odometer) from public.vehicle_logs l where l.vehicle_id = v.id and l.day <= t)
          - coalesce((select max(l.odometer) from public.vehicle_logs l where l.vehicle_id = v.id and l.day < y0), (select min(l.odometer) from public.vehicle_logs l where l.vehicle_id = v.id and l.day between y0 and t)), 0) km) yk
     where v.company_id = p_company and (v.active or exists(select 1 from public.vehicle_logs l where l.vehicle_id = v.id and l.day between f and t))) x), '[]'::jsonb));
end $$;

-- ================= 2. the gate log =================
create table public.gate_logs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  branch_id uuid references public.branches(id) on delete set null,
  no text not null,
  at timestamptz not null default now(),
  direction text not null check (direction in ('in','out')),
  kind text not null check (kind in ('vehicle','material','both')),
  plate text check (plate is null or length(btrim(plate)) between 2 and 20),
  vehicle_id uuid references public.vehicles(id) on delete set null,        -- one of the company's own vehicles
  driver text check (driver is null or length(driver) <= 120),
  org text check (org is null or length(org) <= 120),                      -- the visiting company / supplier
  material text check (material is null or length(material) <= 1000),
  pass_id uuid,                                                             -- the material exit pass shown at the gate
  note text check (note is null or length(note) <= 500),
  guard_user uuid not null default auth.uid(),
  voided_at timestamptz, voided_by uuid, void_reason text check (void_reason is null or length(void_reason) <= 300),
  created_at timestamptz not null default now(),
  unique (company_id, no),
  check (kind = 'material' or plate is not null or vehicle_id is not null),
  check (kind = 'vehicle' or material is not null)
);
create index gate_logs_co on public.gate_logs(company_id, at desc);
create index gate_logs_branch_id_fk on public.gate_logs(branch_id);
create index gate_logs_vehicle_id_fk on public.gate_logs(vehicle_id);
create index gate_logs_pass on public.gate_logs(pass_id);

-- ================= 3. material exit passes =================
create table public.material_passes (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  branch_id uuid references public.branches(id) on delete set null,
  no text not null,
  requester_emp uuid references public.employees(id) on delete set null,
  requested_by uuid not null default auth.uid(),
  reason text not null check (length(btrim(reason)) between 3 and 500),
  carrier text check (carrier is null or length(carrier) <= 120),
  plate text check (plate is null or length(plate) <= 20),
  lines jsonb not null check (jsonb_typeof(lines) = 'array' and jsonb_array_length(lines) between 1 and 50),
  returnable boolean not null default false,
  return_due date,
  valid_from date not null default public.riyadh_today(),
  valid_to date not null default public.riyadh_today(),
  status text not null default 'pending' check (status in ('pending','approved','rejected','cancelled','out','returned')),
  decided_by uuid, decided_at timestamptz, decide_note text check (decide_note is null or length(decide_note) <= 500),
  token text not null default public.tok64() unique,
  out_at timestamptz, out_gate uuid references public.gate_logs(id) on delete set null,
  back_at timestamptz, back_gate uuid references public.gate_logs(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (company_id, no),
  check (valid_to >= valid_from and valid_to - valid_from <= 31),
  check (not returnable or return_due is not null)
);
create index material_passes_co on public.material_passes(company_id, created_at desc);
create index material_passes_branch_id_fk on public.material_passes(branch_id);
create index material_passes_requester_emp_fk on public.material_passes(requester_emp);
create index material_passes_out_gate_fk on public.material_passes(out_gate);
create index material_passes_back_gate_fk on public.material_passes(back_gate);
alter table public.gate_logs add constraint gate_logs_pass_fk foreign key (pass_id) references public.material_passes(id) on delete set null;

create or replace function public.gate_branch(p_company uuid, p_branch uuid) returns uuid language plpgsql stable security definer set search_path = public as $$
declare b uuid := p_branch;
begin
  if b is null then select e.branch_id into b from public.employees e where e.id = public.my_employee(p_company); end if;
  if b is not null and not exists(select 1 from public.branches x where x.id = b and x.company_id = p_company) then raise exception 'الفرع غير موجود'; end if;
  if b is not null and not (coalesce(p_company in (select public.unscoped_cos()), false) or coalesce(public.branch_ok(p_company, b), false)) then raise exception 'الفرع خارج الفروع المسموحة لك' using errcode = '42501'; end if;
  return b;
end $$;

create or replace function public.gate_log_add(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid; k text := coalesce(nullif(p->>'kind', ''), 'vehicle'); d text := coalesce(nullif(p->>'direction', ''), 'in'); s public.security_cfg; vid uuid := nullif(p->>'vehicle_id', '')::uuid;
begin
  if not coalesce(public.sec_ok(p_company), false) then raise exception 'سجل البوابة للحراسة والخدمات الإدارية' using errcode = '42501'; end if;
  if k not in ('vehicle','material','both') or d not in ('in','out') then raise exception 'بيانات غير صحيحة'; end if;
  select * into s from public.security_cfg where company_id = p_company;
  -- materials leave only against an approved pass (mpass_out), when the company asks for it
  if d = 'out' and k <> 'vehicle' and coalesce(s.out_needs_pass, true) then raise exception 'خروج المواد بتصريح معتمد: افتح التصريح وسجّل خروجه منه'; end if;
  if vid is not null and not exists(select 1 from public.vehicles x where x.id = vid and x.company_id = p_company) then raise exception 'السيارة غير موجودة'; end if;
  insert into public.gate_logs(company_id, branch_id, no, direction, kind, plate, vehicle_id, driver, org, material, note)
  values (p_company, public.gate_branch(p_company, nullif(p->>'branch', '')::uuid), public.next_doc_no(p_company, 'GATE-' || to_char(public.riyadh_today(), 'YYYY')), d, k,
    coalesce(nullif(btrim(coalesce(p->>'plate', '')), ''), (select x.plate from public.vehicles x where x.id = vid)), vid, nullif(btrim(coalesce(p->>'driver', '')), ''), nullif(btrim(coalesce(p->>'org', '')), ''),
    nullif(btrim(coalesce(p->>'material', '')), ''), nullif(btrim(coalesce(p->>'note', '')), '')) returning id into v;
  return v;
exception when check_violation then raise exception 'أكمل البيانات: رقم اللوحة للمركبة، ووصف المواد للمواد';
end $$;
-- a wrong line is voided with its reason by the desk, never erased
create or replace function public.gate_log_void(p_id uuid, p_reason text) returns void language plpgsql security definer set search_path = public as $$
declare g public.gate_logs;
begin
  select * into g from public.gate_logs where id = p_id for update;
  if not found or not coalesce(public.adm_desk(g.company_id), false) then raise exception 'يلغي السطر الخدمات الإدارية' using errcode = '42501'; end if;
  if g.branch_id is not null and not (coalesce(g.company_id in (select public.unscoped_cos()), false) or coalesce(public.branch_ok(g.company_id, g.branch_id), false)) then raise exception 'الفرع خارج الفروع المسموحة لك' using errcode = '42501'; end if;
  if g.voided_at is not null then raise exception 'السطر ملغى من قبل'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب الإلغاء'; end if;
  if g.pass_id is not null then raise exception 'سطر مرتبط بتصريح إخراج لا يُلغى'; end if;
  update public.gate_logs set voided_at = now(), voided_by = (select auth.uid()), void_reason = btrim(p_reason) where id = g.id;
end $$;

create or replace function public.mpass_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid; ls jsonb := '[]'; x jsonb; me uuid := public.my_employee(p_company); r boolean := coalesce((p->>'returnable')::boolean, false);
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if (select count(*) from public.material_passes where company_id = p_company and requested_by = (select auth.uid()) and created_at > now() - interval '1 day') >= 30 then raise exception 'تجاوزت عدد التصاريح اليومي'; end if;
  for x in select * from jsonb_array_elements(case when jsonb_typeof(p->'lines') = 'array' then p->'lines' else '[]' end) loop
    if length(btrim(coalesce(x->>'d', ''))) < 2 then continue; end if;
    ls := ls || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('d', left(btrim(x->>'d'), 200), 'q', left(nullif(btrim(coalesce(x->>'q', '')), ''), 30), 'sn', left(nullif(btrim(coalesce(x->>'sn', '')), ''), 60))));
  end loop;
  if jsonb_array_length(ls) = 0 then raise exception 'اكتب المواد أو الأصول الخارجة'; end if;
  if jsonb_array_length(ls) > 50 then raise exception 'خمسون سطرا كحد أعلى'; end if;
  insert into public.material_passes(company_id, branch_id, no, requester_emp, reason, carrier, plate, lines, returnable, return_due, valid_from, valid_to)
  values (p_company, public.gate_branch(p_company, nullif(p->>'branch', '')::uuid), public.next_doc_no(p_company, 'MP-' || to_char(public.riyadh_today(), 'YYYY')), me, btrim(coalesce(p->>'reason', '')),
    nullif(btrim(coalesce(p->>'carrier', '')), ''), nullif(btrim(coalesce(p->>'plate', '')), ''), ls, r, case when r then nullif(p->>'return_due', '')::date end,
    coalesce(nullif(p->>'valid_from', '')::date, public.riyadh_today()), coalesce(nullif(p->>'valid_to', '')::date, nullif(p->>'valid_from', '')::date, public.riyadh_today())) returning id into v;
  return v;
exception when check_violation then raise exception 'راجع البيانات: السبب، ومدة الصلاحية (31 يوما على الأكثر)، وتاريخ الإرجاع للمواد التي تعود';
end $$;
-- approved by the administrative desk, never by the person who asked (a one-manager company: the owner may)
create or replace function public.mpass_decide(p_id uuid, p_ok boolean, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare m public.material_passes;
begin
  select * into m from public.material_passes where id = p_id for update;
  if not found or not coalesce(public.adm_desk(m.company_id), false) then raise exception 'يعتمد التصريح الخدمات الإدارية' using errcode = '42501'; end if;
  if m.branch_id is not null and not (coalesce(m.company_id in (select public.unscoped_cos()), false) or coalesce(public.branch_ok(m.company_id, m.branch_id), false)) then raise exception 'الفرع خارج الفروع المسموحة لك' using errcode = '42501'; end if;
  if m.status <> 'pending' then raise exception 'التصريح ليس بانتظار الاعتماد'; end if;
  if (m.requested_by = (select auth.uid()) or coalesce(m.requester_emp = public.my_employee(m.company_id), false)) and not coalesce(public.sole_owner_ok(m.company_id, array['owner','admin','hr']), false) then
    raise exception 'لا تعتمد تصريحا طلبته بنفسك؛ يعتمده شخص ثانٍ'; end if;
  if not coalesce(p_ok, false) and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  update public.material_passes set status = case when p_ok then 'approved' else 'rejected' end, decided_by = (select auth.uid()), decided_at = now(), decide_note = nullif(btrim(coalesce(p_note, '')), '') where id = m.id;
end $$;
create or replace function public.mpass_cancel(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare m public.material_passes;
begin
  select * into m from public.material_passes where id = p_id for update;
  if not found or not (m.requested_by = (select auth.uid()) or coalesce(public.adm_desk(m.company_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if m.status not in ('pending','approved') then raise exception 'لا يُلغى تصريح خرجت مواده'; end if;
  update public.material_passes set status = 'cancelled' where id = m.id;
end $$;
-- the guard reads a pass by its QR token or its number
create or replace function public.mpass_find(p_company uuid, p_code text) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare m public.material_passes; c text := btrim(coalesce(p_code, ''));
begin
  if not coalesce(public.sec_ok(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  c := regexp_replace(c, '^.*[#/]mp/', '');
  select * into m from public.material_passes where company_id = p_company and (token = c or no = upper(c))
     and (branch_id is null or p_company in (select public.unscoped_cos()) or coalesce(public.branch_ok(p_company, branch_id), false)) limit 1;
  if not found then return null; end if;
  return to_jsonb(m) - 'token' || jsonb_build_object('emp', (select e.full_name from public.employees e where e.id = m.requester_emp),
    'valid_today', public.riyadh_today() between m.valid_from and m.valid_to, 'late', m.returnable and m.status = 'out' and m.return_due < public.riyadh_today());
end $$;
-- the gate side of a pass: a guard or the desk of the pass's branch, never the person who asked for it (a one-manager company: the owner may)
create or replace function public.mpass_gate_ok(m public.material_passes) returns void language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.sec_ok(m.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if m.branch_id is not null and not (coalesce(m.company_id in (select public.unscoped_cos()), false) or coalesce(public.branch_ok(m.company_id, m.branch_id), false)) then raise exception 'الفرع خارج الفروع المسموحة لك' using errcode = '42501'; end if;
  if (m.requested_by = (select auth.uid()) or coalesce(m.requester_emp = public.my_employee(m.company_id), false)) and not coalesce(public.sole_owner_ok(m.company_id, array['owner','admin','hr']), false) then
    raise exception 'لا تسجّل عند البوابة تصريحا طلبته بنفسك؛ يسجله حارس آخر' using errcode = '42501'; end if;
end $$;
create or replace function public.mpass_out(p_id uuid, p_note text) returns uuid language plpgsql security definer set search_path = public as $$
declare m public.material_passes; g uuid;
begin
  select * into m from public.material_passes where id = p_id for update;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.mpass_gate_ok(m);
  if m.status <> 'approved' then raise exception 'التصريح غير معتمد أو استُخدم'; end if;
  if public.riyadh_today() not between m.valid_from and m.valid_to then raise exception 'التصريح خارج مدة صلاحيته'; end if;
  insert into public.gate_logs(company_id, branch_id, no, direction, kind, plate, driver, material, pass_id, note)
  values (m.company_id, m.branch_id, public.next_doc_no(m.company_id, 'GATE-' || to_char(public.riyadh_today(), 'YYYY')), 'out', case when m.plate is null then 'material' else 'both' end, m.plate, m.carrier,
    left(m.no || ': ' || (select string_agg((x->>'d') || coalesce(' ×' || (x->>'q'), ''), '، ') from jsonb_array_elements(m.lines) x), 1000), m.id, nullif(btrim(coalesce(p_note, '')), '')) returning id into g;
  update public.material_passes set status = case when returnable then 'out' else 'returned' end, out_at = now(), out_gate = g where id = m.id;
  return g;
end $$;
create or replace function public.mpass_back(p_id uuid, p_note text) returns uuid language plpgsql security definer set search_path = public as $$
declare m public.material_passes; g uuid;
begin
  select * into m from public.material_passes where id = p_id for update;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.mpass_gate_ok(m);
  if not m.returnable or m.status <> 'out' then raise exception 'لا توجد مواد خارجة بهذا التصريح بانتظار العودة'; end if;
  insert into public.gate_logs(company_id, branch_id, no, direction, kind, plate, driver, material, pass_id, note)
  values (m.company_id, m.branch_id, public.next_doc_no(m.company_id, 'GATE-' || to_char(public.riyadh_today(), 'YYYY')), 'in', case when m.plate is null then 'material' else 'both' end, m.plate, m.carrier,
    left(m.no || ': ' || (select string_agg(x->>'d', '، ') from jsonb_array_elements(m.lines) x), 1000), m.id, nullif(btrim(coalesce(p_note, '')), '')) returning id into g;
  update public.material_passes set status = 'returned', back_at = now(), back_gate = g where id = m.id;
  return g;
end $$;

-- ================= 4. guard rounds: QR checkpoints =================
create table public.guard_points (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  branch_id uuid references public.branches(id) on delete set null,
  name text not null check (length(btrim(name)) between 2 and 120),
  place text check (place is null or length(place) <= 200),
  seq int not null default 0,
  token text not null default public.tok64() unique,       -- what the printed QR carries; read by the desk only (guard_points_qr)
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create index guard_points_co on public.guard_points(company_id, seq);
create index guard_points_branch_id_fk on public.guard_points(branch_id);
create table public.guard_rounds (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  branch_id uuid references public.branches(id) on delete set null,
  guard_user uuid not null default auth.uid(),
  started_at timestamptz not null default now(), ended_at timestamptz,
  note text check (note is null or length(note) <= 500)
);
create index guard_rounds_co on public.guard_rounds(company_id, started_at desc);
create index guard_rounds_branch_id_fk on public.guard_rounds(branch_id);
create unique index guard_rounds_one_open on public.guard_rounds(company_id, guard_user) where ended_at is null;
create table public.guard_scans (
  id bigint generated always as identity primary key,
  round_id uuid not null references public.guard_rounds(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  point_id uuid not null references public.guard_points(id) on delete cascade,
  at timestamptz not null default now(),
  note text check (note is null or length(note) <= 300)
);
create index guard_scans_round on public.guard_scans(round_id);
create index guard_scans_point_id_fk on public.guard_scans(point_id);
create index guard_scans_company_id_fk on public.guard_scans(company_id);

create or replace function public.gpoint_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; b uuid;
begin
  if not coalesce(public.adm_desk(p_company), false) then raise exception 'نقاط الحراسة تديرها الخدمات الإدارية' using errcode = '42501'; end if;
  b := public.gate_branch(p_company, nullif(p->>'branch', '')::uuid);
  if v is null then
    insert into public.guard_points(company_id, branch_id, name, place, seq) values (p_company, b, btrim(coalesce(p->>'name', '')), nullif(btrim(coalesce(p->>'place', '')), ''), coalesce(nullif(p->>'seq', '')::int, 0)) returning id into v;
  else
    update public.guard_points set name = btrim(coalesce(p->>'name', name)), place = nullif(btrim(coalesce(p->>'place', place, '')), ''), seq = coalesce(nullif(p->>'seq', '')::int, seq), branch_id = b,
      active = coalesce((p->>'active')::boolean, active) where id = v and company_id = p_company;
    if not found then raise exception 'النقطة غير موجودة'; end if;
  end if;
  return v;
exception when check_violation then raise exception 'اكتب اسم النقطة';
end $$;
-- the QR of every point, for printing; a new code makes the old printout useless (a copied code)
create or replace function public.gpoint_qr(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.adm_desk(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(public.sec_guard(p_company), false) and not coalesce(public.sole_owner_ok(p_company, array['owner','admin','hr']), false) then raise exception 'الحارس لا يطبع رموز النقاط التي يمسحها' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'place', g.place, 'branch_id', g.branch_id, 'token', g.token) order by g.seq, g.name)
    from public.guard_points g where g.company_id = p_company and g.active and (g.branch_id is null or p_company in (select public.unscoped_cos()) or coalesce(public.branch_ok(p_company, g.branch_id), false))), '[]'::jsonb);
end $$;
create or replace function public.gpoint_renew(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare g public.guard_points;
begin
  select * into g from public.guard_points where id = p_id;
  if not found or not coalesce(public.adm_desk(g.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(public.sec_guard(g.company_id), false) and not coalesce(public.sole_owner_ok(g.company_id, array['owner','admin','hr']), false) then raise exception 'الحارس لا يجدد رموز النقاط التي يمسحها' using errcode = '42501'; end if;
  if g.branch_id is not null and not (coalesce(g.company_id in (select public.unscoped_cos()), false) or coalesce(public.branch_ok(g.company_id, g.branch_id), false)) then raise exception 'الفرع خارج الفروع المسموحة لك' using errcode = '42501'; end if;
  update public.guard_points set token = public.tok64() where id = g.id;
end $$;
-- the guard scans a point: his open round in that company is used (or started); the same point twice within 2 minutes counts once.
-- Only a named guard scans: the desk can print the codes, so its own scan would prove no presence (a one-manager company: the owner may)
create or replace function public.ground_scan(p_token text, p_note text) returns jsonb language plpgsql security definer set search_path = public as $$
declare g public.guard_points; r public.guard_rounds; t text := regexp_replace(btrim(coalesce(p_token, '')), '^.*[#/]gp/', '');
begin
  if t !~ '^[0-9a-f]{64}$' then raise exception 'رمز نقطة الحراسة غير صحيح'; end if;
  select * into g from public.guard_points where token = t and active;
  if not found or not (coalesce(public.sec_guard(g.company_id), false) or coalesce(public.sole_owner_ok(g.company_id, array['owner','admin','hr']), false)) then raise exception 'رمز نقطة الحراسة غير صحيح أو ليس لمنشأتك' using errcode = '42501'; end if;
  if g.branch_id is not null and not (coalesce(g.company_id in (select public.unscoped_cos()), false) or coalesce(public.branch_ok(g.company_id, g.branch_id), false)) then raise exception 'رمز نقطة الحراسة غير صحيح أو ليس لمنشأتك' using errcode = '42501'; end if;
  select * into r from public.guard_rounds where company_id = g.company_id and guard_user = (select auth.uid()) and ended_at is null for update;
  if not found or r.started_at < now() - interval '12 hours' then
    if found then update public.guard_rounds set ended_at = now(), note = coalesce(note, 'أُغلقت تلقائيا بعد 12 ساعة') where id = r.id; end if;
    insert into public.guard_rounds(company_id, branch_id) values (g.company_id, g.branch_id) returning * into r;
  end if;
  if not exists(select 1 from public.guard_scans s where s.round_id = r.id and s.point_id = g.id and s.at > now() - interval '2 minutes') then
    insert into public.guard_scans(round_id, company_id, point_id, note) values (r.id, g.company_id, g.id, nullif(btrim(coalesce(p_note, '')), ''));
  end if;
  return jsonb_build_object('round', r.id, 'point', g.name, 'company', g.company_id, 'done', (select count(distinct s.point_id) from public.guard_scans s where s.round_id = r.id),
    'total', (select count(*) from public.guard_points x where x.company_id = g.company_id and x.active and (r.branch_id is null or x.branch_id is null or x.branch_id = r.branch_id)));
end $$;
create or replace function public.ground_end(p_round uuid, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare r public.guard_rounds;
begin
  select * into r from public.guard_rounds where id = p_round for update;
  if not found or not (r.guard_user = (select auth.uid()) or coalesce(public.adm_desk(r.company_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.ended_at is not null then raise exception 'الجولة منتهية'; end if;
  update public.guard_rounds set ended_at = now(), note = coalesce(nullif(btrim(coalesce(p_note, '')), ''), note) where id = r.id;
end $$;
-- rounds in a period: points scanned against the active points of the round's branch, and the points missed
create or replace function public.ground_report(p_company uuid, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.adm_desk(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_to < p_from or p_to - p_from > 370 then raise exception 'الفترة غير صحيحة'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'guard', coalesce((select e.full_name from public.members m join public.employees e on e.id = m.employee_id where m.company_id = r.company_id and m.user_id = r.guard_user limit 1), '—'),
      'branch_id', r.branch_id, 'started_at', r.started_at, 'ended_at', r.ended_at, 'note', r.note,
      'done', (select count(distinct s.point_id) from public.guard_scans s where s.round_id = r.id), 'total', cardinality(pts.ids),
      'missed', (select coalesce(jsonb_agg(g.name order by g.seq), '[]') from public.guard_points g where g.id = any(pts.ids) and not exists(select 1 from public.guard_scans s where s.round_id = r.id and s.point_id = g.id)),
      'scans', (select coalesce(jsonb_agg(jsonb_build_object('point', g.name, 'at', s.at, 'note', s.note) order by s.at), '[]') from public.guard_scans s join public.guard_points g on g.id = s.point_id where s.round_id = r.id)) order by r.started_at desc)
    from public.guard_rounds r cross join lateral (select array(select g.id from public.guard_points g where g.company_id = r.company_id and g.active and (r.branch_id is null or g.branch_id is null or g.branch_id = r.branch_id)) ids) pts
   where r.company_id = p_company and (r.started_at at time zone 'Asia/Riyadh')::date between p_from and p_to
     and (r.branch_id is null or p_company in (select public.unscoped_cos()) or coalesce(public.branch_ok(p_company, r.branch_id), false))), '[]'::jsonb);
end $$;

-- ================= 5. keys and access cards =================
create table public.key_register (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  branch_id uuid references public.branches(id) on delete set null,
  kind text not null default 'key' check (kind in ('key','card','badge','remote','other')),
  code text not null check (length(btrim(code)) between 1 and 40),
  label text not null check (length(btrim(label)) between 2 and 120),      -- what it opens
  status text not null default 'available' check (status in ('available','issued','lost','retired')),
  note text check (note is null or length(note) <= 300),
  created_at timestamptz not null default now(),
  unique (company_id, code)
);
create index key_register_branch_id_fk on public.key_register(branch_id);
create table public.key_issues (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  key_id uuid not null references public.key_register(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  issued_at timestamptz not null default now(), issued_by uuid not null default auth.uid(),
  due date, note text check (note is null or length(note) <= 300),
  returned_at timestamptz, received_by uuid, condition text check (condition is null or condition in ('good','damaged','lost'))
);
create unique index key_issues_one_open on public.key_issues(key_id) where returned_at is null;
create index key_issues_emp on public.key_issues(employee_id);
create index key_issues_company_id_fk on public.key_issues(company_id);

create or replace function public.key_save(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; st text := nullif(p->>'status', '');
begin
  if not coalesce(public.adm_desk(p_company), false) then raise exception 'سجل المفاتيح للخدمات الإدارية' using errcode = '42501'; end if;
  if v is null then
    insert into public.key_register(company_id, branch_id, kind, code, label, note) values (p_company, public.gate_branch(p_company, nullif(p->>'branch', '')::uuid), coalesce(nullif(p->>'kind', ''), 'key'),
      btrim(coalesce(p->>'code', '')), btrim(coalesce(p->>'label', '')), nullif(btrim(coalesce(p->>'note', '')), '')) returning id into v;
  else
    if st is not null and st not in ('available','lost','retired') then raise exception 'حالة غير صحيحة'; end if;
    if st is not null and exists(select 1 from public.key_issues i where i.key_id = v and i.returned_at is null) then raise exception 'المفتاح لدى موظف: استلمه أولا'; end if;
    update public.key_register set kind = coalesce(nullif(p->>'kind', ''), kind), label = btrim(coalesce(p->>'label', label)), note = nullif(btrim(coalesce(p->>'note', note, '')), ''), status = coalesce(st, status)
     where id = v and company_id = p_company;
    if not found then raise exception 'غير موجود'; end if;
  end if;
  return v;
exception when unique_violation then raise exception 'الرمز مستخدم لمفتاح أو بطاقة أخرى';
  when check_violation then raise exception 'اكتب الرمز وما يفتحه';
end $$;
create or replace function public.key_issue(p_key uuid, p_emp uuid, p_due date, p_note text) returns uuid language plpgsql security definer set search_path = public as $$
declare k public.key_register; v uuid;
begin
  select * into k from public.key_register where id = p_key for update;
  if not found or not coalesce(public.adm_desk(k.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if k.status <> 'available' then raise exception 'المفتاح أو البطاقة غير متاح'; end if;
  if not exists(select 1 from public.employees e where e.id = p_emp and e.company_id = k.company_id and (e.end_date is null or e.end_date >= public.riyadh_today())) then raise exception 'الموظف غير موجود أو انتهت خدمته'; end if;
  if coalesce(p_emp = public.my_employee(k.company_id), false) and not coalesce(public.sole_owner_ok(k.company_id, array['owner','admin','hr']), false) then raise exception 'لا تسلّم مفتاحا لنفسك؛ يسلّمه شخص ثانٍ' using errcode = '42501'; end if;
  insert into public.key_issues(company_id, key_id, employee_id, due, note) values (k.company_id, k.id, p_emp, p_due, nullif(btrim(coalesce(p_note, '')), '')) returning id into v;
  update public.key_register set status = 'issued' where id = k.id;
  return v;
end $$;
create or replace function public.key_return(p_issue uuid, p_condition text, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare i public.key_issues;
begin
  select * into i from public.key_issues where id = p_issue for update;
  if not found or not coalesce(public.adm_desk(i.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if i.returned_at is not null then raise exception 'استُلم من قبل'; end if;
  if coalesce(i.employee_id = public.my_employee(i.company_id), false) and not coalesce(public.sole_owner_ok(i.company_id, array['owner','admin','hr']), false) then raise exception 'لا تستلم مفتاحا كان لديك؛ يستلمه شخص ثانٍ' using errcode = '42501'; end if;
  if coalesce(p_condition, '') not in ('good','damaged','lost') then raise exception 'اختر الحالة'; end if;
  update public.key_issues set returned_at = now(), received_by = (select auth.uid()), condition = p_condition, note = coalesce(nullif(btrim(coalesce(p_note, '')), ''), note) where id = i.id;
  update public.key_register set status = case when p_condition = 'lost' then 'lost' else 'available' end where id = i.key_id;
end $$;
-- the leaving employee's clearance (0033/0151) gains a line: keys and cards not handed back
select public.c24_patch('public.clearance_status(uuid)', array[
  'union all select ''advance'', adv = 0, case when adv = 0 then null else adv::text end, null, null, false',
  'union all select ''advance'', adv = 0, case when adv = 0 then null else adv::text end, null, null, false
  union all select ''keys'', not exists(select 1 from public.key_issues ki where ki.employee_id = p_emp and ki.returned_at is null),
    (select string_agg(k.code || '' '' || k.label, ''، '') from public.key_issues ki join public.key_register k on k.id = ki.key_id where ki.employee_id = p_emp and ki.returned_at is null), null, null, false']);

-- ================= 6. a department head announces to his department =================
alter table public.companies add column if not exists team_ann boolean not null default true;
create or replace function public.team_ann_set(p_company uuid, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'للمالك ومدير النظام والموارد البشرية' using errcode = '42501'; end if;
  update public.companies set team_ann = coalesce(p_on, true) where id = p_company;
end $$;
create or replace function public.my_head_depts(p_company uuid) returns uuid[] language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(d.id), '{}') from public.departments d where d.company_id = p_company and d.head_id is not null and d.head_id = public.my_employee(p_company) and public.is_member(p_company) $$;
create or replace function public.team_ann_post(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare ds uuid[]; mine uuid[] := public.my_head_depts(p_company); v uuid;
begin
  if cardinality(mine) = 0 then raise exception 'الإعلان لفريقك لمدير الإدارة' using errcode = '42501'; end if;
  if not coalesce((select team_ann from public.companies where id = p_company), true) then raise exception 'أوقفت منشأتك إعلانات المديرين لفرقهم' using errcode = '42501'; end if;
  ds := coalesce((select array_agg(distinct x::uuid) from jsonb_array_elements_text(coalesce(p->'depts', '[]')) x), mine);
  if cardinality(ds) = 0 or not (ds <@ mine) then raise exception 'تعلن لإداراتك أنت فقط' using errcode = '42501'; end if;
  if (select count(*) from public.company_announcements a where a.company_id = p_company and a.created_by = (select auth.uid()) and a.created_at > now() - interval '1 day') >= 20 then raise exception 'تجاوزت عدد الإعلانات اليومي'; end if;
  insert into public.company_announcements(company_id, title, body, dept_ids, requires_ack, kind, created_by)
  values (p_company, btrim(coalesce(p->>'title', '')), btrim(coalesce(p->>'body', '')), ds, coalesce((p->>'ack')::boolean, false), 'ann', (select auth.uid())) returning id into v;
  return v;
exception when check_violation then raise exception 'اكتب العنوان والنص';
end $$;
create or replace function public.team_ann_stop(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare a public.company_announcements;
begin
  select * into a from public.company_announcements where id = p_id for update;
  if not found or a.created_by is distinct from (select auth.uid()) or not coalesce(public.is_member(a.company_id), false) then raise exception 'يوقف الإعلانَ كاتبُه' using errcode = '42501'; end if;
  if a.archived_at is not null then raise exception 'الإعلان موقوف'; end if;
  update public.company_announcements set archived_at = now() where id = a.id;
end $$;
-- my own announcements with who read and acknowledged them, against the people of the departments
create or replace function public.team_ann_list(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('depts', to_jsonb(public.my_head_depts(p_company)), 'on', coalesce((select team_ann from public.companies where id = p_company), true),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'title', a.title, 'body', a.body, 'dept_ids', a.dept_ids, 'requires_ack', a.requires_ack, 'created_at', a.created_at, 'archived_at', a.archived_at,
      'reads', (select count(*) from public.announcement_reads r where r.announcement_id = a.id), 'acks', (select count(*) from public.announcement_reads r where r.announcement_id = a.id and r.acked_at is not null),
      'people', (select count(*) from public.members m join public.employees e on e.id = m.employee_id where m.company_id = p_company and e.department_id = any(a.dept_ids) and public.member_live(m.employee_id, m.role))) order by a.created_at desc)
      from public.company_announcements a where a.company_id = p_company and a.created_by = (select auth.uid()) and a.kind = 'ann'), '[]'::jsonb));
end $$;

-- ================= 7. files in the team chat =================
create table public.chat_files (
  id uuid primary key default gen_random_uuid(),
  post_id bigint not null references public.chat_posts(id) on delete cascade,
  channel_id uuid not null references public.chat_channels(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null default auth.uid(),
  file_name text not null check (length(file_name) between 1 and 150),
  mime text not null,
  size int not null default 0,
  data text not null,
  created_at timestamptz not null default now()
);
create index chat_files_post on public.chat_files(post_id);
create index chat_files_channel_id_fk on public.chat_files(channel_id);
create index chat_files_company_id_fk on public.chat_files(company_id);
create index chat_files_user on public.chat_files(user_id, created_at);
-- kinds that open safely (no page or script that could run in Waad's own address); anything else is refused
create or replace function public.chat_mime_ok(p text) returns boolean language sql immutable set search_path = public as $$
  select p in ('image/png','image/jpeg','image/gif','image/webp','application/pdf','text/plain','text/csv','application/zip',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet','application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'application/msword','application/vnd.ms-excel','application/vnd.ms-powerpoint','application/vnd.oasis.opendocument.text','application/vnd.oasis.opendocument.spreadsheet','audio/mpeg','audio/mp4','video/mp4') $$;
create or replace function public.chat_file_add(p_post bigint, p_name text, p_mime text, p_data text) returns uuid language plpgsql security definer set search_path = public as $$
declare p public.chat_posts; v uuid; n text := left(regexp_replace(btrim(coalesce(p_name, '')), '[\\/:*?"<>|\u0000-\u001f]', ' ', 'g'), 150);
begin
  select * into p from public.chat_posts where id = p_post;
  if not found or p.user_id is distinct from (select auth.uid()) or not coalesce(public.is_member(p.company_id), false) or p.channel_id not in (select public.my_chat_ids()) then raise exception 'يرفق الملف كاتب الرسالة' using errcode = '42501'; end if;
  if not coalesce(public.chat_can_post(p.channel_id), false) then raise exception 'المحادثة للقراءة فقط' using errcode = '42501'; end if;
  if p.at < now() - interval '10 minutes' or p.deleted_at is not null then raise exception 'يُرفق الملف مع رسالة جديدة'; end if;
  if not public.chat_mime_ok(coalesce(p_mime, '')) then raise exception 'نوع الملف غير مقبول'; end if;
  if coalesce(p_data, '') !~ '^[A-Za-z0-9+/=]+$' then raise exception 'ملف غير صحيح'; end if;
  if length(p_data) * 3 / 4 > 5 * 1048576 then raise exception 'حجم الملف أكبر من 5 ميجابايت'; end if;
  if (select count(*) from public.chat_files f where f.post_id = p.id) >= 5 then raise exception 'خمسة ملفات للرسالة كحد أعلى'; end if;
  -- one person fills neither the company's space nor the shared database: 100 files and 50 MB a day
  if (select count(*) >= 100 or coalesce(sum(f.size), 0) + length(p_data) * 3 / 4 > 50 * 1048576 from public.chat_files f where f.user_id = (select auth.uid()) and f.created_at > now() - interval '1 day') then
    raise exception 'تجاوزت حد الملفات اليومي في المحادثة'; end if;
  if length(n) = 0 then n := 'file'; end if;
  insert into public.chat_files(post_id, channel_id, company_id, file_name, mime, size, data) values (p.id, p.channel_id, p.company_id, n, p_mime, (length(p_data) * 3 / 4)::int, p_data) returning id into v;
  return v;
end $$;

-- ================= 8. the suggestion box of the company itself =================
alter table public.companies add column if not exists sugg_open boolean not null default false;   -- employees see (and support) each other's suggestions
create table public.staff_suggestions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  title text not null check (length(btrim(title)) between 3 and 150),
  body text not null check (length(btrim(body)) between 5 and 4000),
  category text not null default 'other' check (category in ('process','cost','service','safety','workplace','tech','other')),
  dept_id uuid references public.departments(id) on delete set null,       -- the department it is addressed to (none = the company)
  anonymous boolean not null default false,
  author_user uuid,                 -- kept only when the employee signs it
  author_key text not null,         -- md5(company secret, author, this suggestion's number): finds «mine», links nothing to nothing
  status text not null default 'new' check (status in ('new','review','accepted','rejected','done')),
  reply text check (reply is null or length(reply) <= 2000),
  replied_by uuid, replied_at timestamptz,
  created_at timestamptz not null default now(),
  unique (company_id, no),
  check (anonymous or author_user is not null)
);
create index staff_suggestions_co on public.staff_suggestions(company_id, created_at desc);
create index staff_suggestions_dept_id_fk on public.staff_suggestions(dept_id);
create table public.staff_suggestion_votes (
  suggestion_id uuid not null references public.staff_suggestions(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  voter_key text not null,          -- md5(company secret, voter, suggestion): one support each, the voter never named
  active boolean not null default true,
  at timestamptz not null default now(),
  primary key (suggestion_id, voter_key)
);
create index staff_suggestion_votes_company_id_fk on public.staff_suggestion_votes(company_id);
create table public.sugg_secrets (company_id uuid primary key references public.companies(id) on delete cascade, secret text not null default public.tok64());
-- the company's secret (made on first use); read by the functions below only
create or replace function public.sugg_secret(p_company uuid) returns text language plpgsql security definer set search_path = public as $$
declare s text;
begin
  select secret into s from public.sugg_secrets where company_id = p_company;
  if s is null then
    begin insert into public.sugg_secrets(company_id) values (p_company) on conflict do nothing returning secret into s;
    exception when others then s := null; end;     -- a read-only company (0294) writes nothing: its box is read as it is
    if s is null then select secret into s from public.sugg_secrets where company_id = p_company; end if;
  end if;
  return coalesce(s, '');
end $$;
create or replace function public.sugg_k(p_secret text, p_salt text) returns text language sql stable set search_path = public as $$
  select md5(p_secret || ':' || (select auth.uid())::text || ':' || p_salt) $$;
-- who answers: the owner, the system admin, HR — and the head of the department it is addressed to
create or replace function public.sugg_rev(p_company uuid, p_dept uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, array['owner','admin','hr']), false)
      or coalesce(p_dept is not null and p_dept = any(public.my_head_depts(p_company)), false) $$;
create or replace function public.sugg_add(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare sec text; v uuid; n text; an boolean := coalesce((p->>'anonymous')::boolean, false); d uuid := nullif(p->>'dept', '')::uuid;
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  sec := public.sugg_secret(p_company);
  if (select count(*) from public.staff_suggestions s where s.company_id = p_company and s.created_at > now() - interval '1 day' and s.author_key = public.sugg_k(sec, s.no)) >= 10 then
    raise exception 'عشرة اقتراحات في اليوم كحد أعلى'; end if;
  if d is not null and not exists(select 1 from public.departments x where x.id = d and x.company_id = p_company) then raise exception 'الإدارة غير موجودة'; end if;
  n := public.next_doc_no(p_company, 'SUG-' || to_char(public.riyadh_today(), 'YYYY'));
  insert into public.staff_suggestions(company_id, no, title, body, category, dept_id, anonymous, author_user, author_key)
  values (p_company, n, btrim(coalesce(p->>'title', '')), btrim(coalesce(p->>'body', '')), coalesce(nullif(p->>'category', ''), 'other'), d, an,
    case when an then null else (select auth.uid()) end, public.sugg_k(sec, n)) returning id into v;
  return v;
exception when check_violation then raise exception 'اكتب عنوان الاقتراح وتفاصيله';
end $$;
-- p_scope: mine | all (the company's, when it lets employees see them) | review (what I answer)
create or replace function public.sugg_list(p_company uuid, p_scope text) returns jsonb language plpgsql security definer set search_path = public as $$
declare sec text; heads uuid[] := public.my_head_depts(p_company); allrev boolean := coalesce(public.has_role(p_company, array['owner','admin','hr']), false); op boolean;
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  sec := public.sugg_secret(p_company); op := coalesce((select sugg_open from public.companies where id = p_company), false);
  if p_scope = 'review' and not allrev and cardinality(heads) = 0 then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_scope = 'all' and not op and not allrev then raise exception 'منشأتك لا تعرض الاقتراحات للجميع' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'no', s.no, 'title', s.title, 'body', s.body, 'category', s.category, 'dept_id', s.dept_id, 'anonymous', s.anonymous, 'status', s.status,
      'reply', s.reply, 'replied_at', s.replied_at, 'created_at', s.created_at, 'mine', s.author_key = public.sugg_k(sec, s.no),
      'author', case when s.anonymous then null else (select coalesce(e.full_name, u.email) from auth.users u left join public.members m on m.user_id = u.id and m.company_id = s.company_id left join public.employees e on e.id = m.employee_id where u.id = s.author_user limit 1) end,
      'votes', (select count(*) from public.staff_suggestion_votes v where v.suggestion_id = s.id and v.active),
      'voted', exists(select 1 from public.staff_suggestion_votes v where v.suggestion_id = s.id and v.active and v.voter_key = public.sugg_k(sec, s.id::text)),
      'can_answer', allrev or coalesce(s.dept_id = any(heads), false)) order by s.created_at desc)
    from public.staff_suggestions s where s.company_id = p_company
      and case p_scope when 'mine' then s.author_key = public.sugg_k(sec, s.no) when 'all' then true when 'review' then allrev or coalesce(s.dept_id = any(heads), false) else false end), '[]'::jsonb);
end $$;
create or replace function public.sugg_vote(p_id uuid, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
declare s public.staff_suggestions; sec text;
begin
  select * into s from public.staff_suggestions where id = p_id;
  if not found or not coalesce(public.is_member(s.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not coalesce((select sugg_open from public.companies where id = s.company_id), false) then raise exception 'منشأتك لا تعرض الاقتراحات للجميع' using errcode = '42501'; end if;
  sec := public.sugg_secret(s.company_id);
  if s.author_key = public.sugg_k(sec, s.no) then raise exception 'لا تؤيد اقتراحك'; end if;
  insert into public.staff_suggestion_votes(suggestion_id, company_id, voter_key, active) values (s.id, s.company_id, public.sugg_k(sec, s.id::text), coalesce(p_on, true))
  on conflict (suggestion_id, voter_key) do update set active = excluded.active, at = now();
end $$;
create or replace function public.sugg_answer(p_id uuid, p_status text, p_reply text) returns void language plpgsql security definer set search_path = public as $$
declare s public.staff_suggestions;
begin
  select * into s from public.staff_suggestions where id = p_id for update;
  if not found or not coalesce(public.sugg_rev(s.company_id, s.dept_id), false) then raise exception 'يجيب على الاقتراح المالك أو الموارد البشرية أو مدير الإدارة' using errcode = '42501'; end if;
  if s.author_key = public.sugg_k(public.sugg_secret(s.company_id), s.no) and not coalesce(public.sole_owner_ok(s.company_id, array['owner','admin','hr']), false) then raise exception 'لا تجيب على اقتراحك؛ يجيب عليه شخص ثانٍ'; end if;
  if coalesce(p_status, '') not in ('review','accepted','rejected','done') then raise exception 'اختر الحالة'; end if;
  if p_status in ('rejected','accepted') and length(btrim(coalesce(p_reply, ''))) < 3 then raise exception 'اكتب الرد ليعرف صاحب الاقتراح السبب'; end if;
  update public.staff_suggestions set status = p_status, reply = coalesce(nullif(btrim(coalesce(p_reply, '')), ''), reply), replied_by = (select auth.uid()), replied_at = now() where id = s.id;
end $$;
create or replace function public.sugg_set(p_company uuid, p_open boolean) returns void language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'للمالك ومدير النظام والموارد البشرية' using errcode = '42501'; end if;
  update public.companies set sugg_open = coalesce(p_open, false) where id = p_company;
end $$;

-- ================= 9. custom report builder: payroll, journal, stock movement and projects =================
-- read through each table's own rules (security invoker): a person sees in a report what the screens show him
create or replace view public.rb_payroll with (security_invoker = true) as
  select l.run_id || ':' || l.employee_id as id, r.company_id, make_date(r.year, r.month, 1) as period, r.year, r.month, r.status, l.employee_id, e.department_id, e.branch_id,
         l.basic, l.housing, l.transport, l.gross, l.overtime, l.bonus, l.gosi, l.employer_gosi, l.absence, l.deductions, l.advance, l.net
    from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id join public.employees e on e.id = l.employee_id;
create or replace view public.rb_journal with (security_invoker = true) as
  select l.id, j.company_id, j.date, j.no, j.memo, j.source, l.account_code, a.name as account_name, l.debit, l.credit
    from public.journal_lines l join public.journal_entries j on j.id = l.entry_id left join public.accounts a on a.company_id = l.company_id and a.code = l.account_code;
create or replace view public.rb_stock with (security_invoker = true) as
  select m.id, m.company_id, m.date, m.item_id, i.code as item_code, i.name as item_name, m.warehouse_id, m.qty, m.value, m.source, m.note
    from public.stock_moves m join public.items i on i.id = m.item_id;
revoke all on public.rb_payroll, public.rb_journal, public.rb_stock from anon, public;
grant select on public.rb_payroll, public.rb_journal, public.rb_stock to authenticated;
alter table public.report_defs drop constraint if exists report_defs_dataset_check;
alter table public.report_defs add constraint report_defs_dataset_check check (dataset in ('employees','sales_invoices','purchase_bills','payments','requests','items','parties','attendance',
  'rb_payroll','rb_journal','rb_stock','projects'));

-- ================= 10. a watermark on printouts (print settings, 0303) =================
select public.c24_patch('public.print_prefs_set(uuid, jsonb)', array[
  '''ids'', case when jsonb_typeof(p->''ids'') = ''boolean'' then p->''ids'' end));',
  '''ids'', case when jsonb_typeof(p->''ids'') = ''boolean'' then p->''ids'' end,
    ''wm'', case when jsonb_typeof(p->''wm'') = ''boolean'' then p->''wm'' end));']);

-- ================= 11. the KPI library (0307, the scorecard of 0335 reads it) takes the dashboards' own measures =================
-- a KPI may be one of «لوحاتي»'s measures (dash_metric 0304) over its period: this month, this quarter, the year to date or the last 30 days
-- merge with 0333 (wave 5): 0333 added kpi_lib.period first (null, or month / quarter / fiscal year for its d_* targets), so this column
-- already exists: its check takes both lists, a dash:* measure defaults to the month, and kpi_period answers ytd and last30 too
alter table public.kpi_lib add column if not exists period text;
alter table public.kpi_lib drop constraint if exists kpi_lib_period_check;
alter table public.kpi_lib add constraint kpi_lib_period_check check (period is null or period in ('month','quarter','year','ytd','last30'));
-- the measures of «لوحاتي» (dash_metric 0304) usable as a KPI: dash:<measure>
create or replace function public.bsc_dash_ok(p text) returns boolean language sql immutable set search_path = public as $$
  select p in ('sales','net_sales','profit','purchases','collections','payments_out','expenses','receivables','payables','cash','overdue','headcount','new_hires','payroll','saudization','stock_value','low_stock','open_tickets') $$;
select public.c24_patch('public.kpi_lib_guard()', array[
  'if new.metric <> ''manual'' and new.metric not in (',
  'if new.metric like ''dash:%'' then
    if not public.bsc_dash_ok(substr(new.metric, 6)) then raise exception ''مقياس غير معروف''; end if;
  elsif new.metric <> ''manual'' and new.metric not in (',
  -- 0333's rule keeps a period only on its d_* measures: a dash:* measure keeps its own (the month when none is chosen)
  'if not (new.metric = any(public.kpi_dash_metrics())) then new.period := null;',
  'if new.metric like ''dash:%'' then new.period := coalesce(new.period, ''month''); new.branch_id := null; new.dept_id := null;
  elsif new.metric = any(public.kpi_dash_metrics()) and new.period not in (''month'',''quarter'',''year'') then raise exception ''اختيار غير صحيح'';
  elsif not (new.metric = any(public.kpi_dash_metrics())) then new.period := null;']);
-- 0333's period of a target, with this list's two more: the calendar year to date and the last 30 days
create or replace function public.kpi_period(p_company uuid, p_period text, p_at date) returns table(from_date date, end_date date)
language plpgsql stable security definer set search_path = public as $$
declare fe int := coalesce((select fy_end_month from public.companies where id = p_company), 12); fs date; n int;
begin
  if p_period = 'ytd' then from_date := date_trunc('year', p_at)::date; end_date := p_at; return next; return; end if;
  if p_period = 'last30' then from_date := p_at - 29; end_date := p_at; return next; return; end if;
  if coalesce(p_period, 'month') = 'month' then from_date := date_trunc('month', p_at)::date; end_date := (date_trunc('month', p_at) + interval '1 month - 1 day')::date; return next; return; end if;
  fs := make_date(extract(year from p_at)::int, fe % 12 + 1, 1);
  if fs > p_at then fs := (fs - interval '1 year')::date; end if;
  if p_period = 'year' then from_date := fs; end_date := (fs + interval '1 year - 1 day')::date; return next; return; end if;
  n := ((extract(year from p_at) * 12 + extract(month from p_at)) - (extract(year from fs) * 12 + extract(month from fs)))::int / 3;
  from_date := (fs + make_interval(months => n * 3))::date; end_date := (from_date + interval '3 months - 1 day')::date; return next;
end $$;
revoke all on function public.kpi_period(uuid, text, date) from public, anon, authenticated;
create or replace function public.kpi_window(p_period text) returns daterange language sql stable set search_path = public as $$
  select case p_period when 'quarter' then daterange(date_trunc('quarter', public.riyadh_today())::date, public.riyadh_today(), '[]')
    when 'ytd' then daterange(date_trunc('year', public.riyadh_today())::date, public.riyadh_today(), '[]')
    when 'last30' then daterange(public.riyadh_today() - 29, public.riyadh_today(), '[]')
    else daterange(date_trunc('month', public.riyadh_today())::date, public.riyadh_today(), '[]') end $$;
create or replace function public.kpi_value(p_company uuid, p_metric text, p_period text) returns numeric language plpgsql security definer set search_path = public as $$
declare w daterange := case when p_period = 'year'   -- 0333's fiscal year (merge with wave 5)
  then (select daterange(x.from_date, least(x.end_date, public.riyadh_today()), '[]') from public.kpi_period(p_company, 'year', public.riyadh_today()) x)
  else public.kpi_window(p_period) end;
begin
  if p_metric like 'dash:%' then
    return nullif(public.dash_metric(p_company, substr(p_metric, 6), lower(w), upper(w) - 1)->>'value', '')::numeric;
  end if;
  return public.kri_metric(p_company, p_metric);
end $$;
select public.c24_patch('public.kpi_refresh(uuid)', array[
  'v := public.kri_metric(p_company, k.metric);', 'v := public.kpi_value(p_company, k.metric, k.period);']);
-- ================= 12. board packs: one file (financial summary, indicators, scorecard, risks, decisions), kept as issued =================
create table public.board_packs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  title text not null check (length(btrim(title)) between 3 and 200),
  period_from date not null, period_to date not null, check (period_to >= period_from and period_to - period_from <= 400),
  body_id uuid references public.gov_bodies(id) on delete set null,       -- the board or committee it is for (its members read it once issued)
  notes text check (notes is null or length(notes) <= 8000),              -- the chief executive's summary
  data jsonb not null default '{}',
  status text not null default 'draft' check (status in ('draft','issued','withdrawn')),
  created_by uuid not null default auth.uid(), created_at timestamptz not null default now(),
  updated_by uuid,                                                        -- the last one who prepared it (never its issuer)
  issued_by uuid, issued_at timestamptz, withdrawn_reason text check (withdrawn_reason is null or length(withdrawn_reason) <= 500),
  hash text,                                                              -- SHA-256 of what was issued
  unique (company_id, no)
);
create index board_packs_co on public.board_packs(company_id, created_at desc);
create index board_packs_body_id_fk on public.board_packs(body_id);
create or replace function public.bpack_ok(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, array['owner','admin','finance']), false) or coalesce(p_company in (select public.gov_cos()), false) $$;
-- the companies where I may prepare packs (a set for the read rule)
create or replace function public.bpack_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select x from public.role_cos(array['owner','admin','finance']) x union select x from public.gov_cos() x $$;
-- the figures of a period and the same length just before it: measures the caller may see (dash_metric answers null otherwise)
create or replace function public.bpack_data(p_company uuid, p_from date, p_to date) returns jsonb language plpgsql security definer set search_path = public as $$
declare n int; pf date; pt date; fin jsonb := '{}'; m text; cur jsonb; prv jsonb; bsc jsonb;
begin
  if not coalesce(public.bpack_ok(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 400 then raise exception 'الفترة غير صحيحة'; end if;
  n := p_to - p_from + 1; pt := p_from - 1; pf := p_from - n;
  foreach m in array array['net_sales','profit','expenses','collections','cash','receivables','payables','payroll','headcount','saudization','stock_value','overdue'] loop
    cur := public.dash_metric(p_company, m, p_from, p_to); prv := public.dash_metric(p_company, m, pf, pt);
    if cur is not null then fin := fin || jsonb_build_object(m, jsonb_build_object('v', cur->'value', 'p', prv->'value')); end if;
  end loop;
  -- the balanced scorecard's perspectives (0335), when that scorecard is there and the caller is the owner/admin
  if to_regprocedure('public.bsc_data(uuid)') is not null and coalesce(public.has_role(p_company, array['owner','admin']), false) then
    execute 'select public.bsc_data($1)->''perspectives''' into bsc using p_company; end if;
  return jsonb_build_object('from', p_from, 'to', p_to, 'prev_from', pf, 'prev_to', pt, 'fin', fin, 'bsc', bsc,
    'kpis', case when coalesce(public.has_role(p_company, array['owner','admin']), false) then coalesce((select jsonb_agg(jsonb_build_object('name', k.name, 'perspective', k.perspective, 'metric', k.metric, 'unit', k.unit,
        'direction', k.direction, 'target', k.target, 'warn', k.warn, 'period', k.period, 'value', k.last_value, 'at', k.last_at) order by k.perspective, k.name) from public.kpi_lib k where k.company_id = p_company and k.active), '[]') end,
    'risks', case when p_company in (select public.grc_cos('read')) then coalesce((select jsonb_agg(x order by (x->>'score')::int desc) from (select jsonb_build_object('title', r.title, 'category', r.category,
        'score', r.likelihood * r.impact, 'likelihood', r.likelihood, 'impact', r.impact, 'treatment', r.treatment, 'action', r.action, 'due', r.due, 'owner', r.owner) x
        from public.risks r where r.company_id = p_company and r.status = 'open' order by r.likelihood * r.impact desc limit 15) y), '[]') end,
    'decisions', case when p_company in (select public.gov_cos()) then coalesce((select jsonb_agg(jsonb_build_object('no', d.no, 'text', left(d.text, 600), 'owner', d.owner_name, 'due', d.due, 'status', d.status, 'done_on', d.done_on,
        'late', d.status in ('open','in_progress') and d.due < public.riyadh_today()) order by d.due nulls last)
        from public.gov_resolutions d where d.company_id = p_company and (d.status in ('open','in_progress') or d.done_on between p_from and p_to)), '[]') end);
end $$;
create or replace function public.bpack_make(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; f date := nullif(p->>'from', '')::date; t date := nullif(p->>'to', '')::date; b uuid := nullif(p->>'body', '')::uuid; d jsonb;
begin
  if not coalesce(public.bpack_ok(p_company), false) then raise exception 'تُعد الحزمة الإدارة العليا أو المالية أو فريق الحوكمة' using errcode = '42501'; end if;
  if b is not null and not exists(select 1 from public.gov_bodies x where x.id = b and x.company_id = p_company) then raise exception 'المجلس أو اللجنة غير موجودة'; end if;
  d := public.bpack_data(p_company, f, t);
  if v is null then
    insert into public.board_packs(company_id, no, title, period_from, period_to, body_id, notes, data)
    values (p_company, public.next_doc_no(p_company, 'BP-' || to_char(public.riyadh_today(), 'YYYY')), btrim(coalesce(p->>'title', '')), f, t, b, nullif(btrim(coalesce(p->>'notes', '')), ''), d) returning id into v;
  else
    -- a draft is changed by who prepared it or by the owner / system admin
    update public.board_packs set title = btrim(coalesce(p->>'title', title)), period_from = f, period_to = t, body_id = b, notes = nullif(btrim(coalesce(p->>'notes', '')), ''), data = d,
           updated_by = (select auth.uid())
     where id = v and company_id = p_company and status = 'draft' and (created_by = (select auth.uid()) or coalesce(public.has_role(p_company, array['owner','admin']), false));
    if not found then raise exception 'الحزمة الصادرة لا تُعدّل: أعدّ حزمة جديدة'; end if;
  end if;
  return v;
exception when check_violation then raise exception 'اكتب العنوان واختر فترة لا تزيد على 400 يوم';
end $$;
-- issued by the owner or the system admin, not by the person who prepared it (a one-manager company: the owner may)
create or replace function public.bpack_issue(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare k public.board_packs;
begin
  select * into k from public.board_packs where id = p_id for update;
  if not found or not coalesce(public.has_role(k.company_id, array['owner','admin']), false) then raise exception 'يصدر الحزمة المالك أو مدير النظام' using errcode = '42501'; end if;
  if k.status <> 'draft' then raise exception 'الحزمة صادرة من قبل'; end if;
  if (k.created_by = (select auth.uid()) or k.updated_by = (select auth.uid())) and not coalesce(public.sole_owner_ok(k.company_id, array['owner','admin']), false) then raise exception 'لا تصدر حزمة أعددتها بنفسك؛ يصدرها شخص ثانٍ'; end if;
  update public.board_packs set status = 'issued', issued_by = (select auth.uid()), issued_at = now(),
         hash = encode(sha256(convert_to(k.data::text || coalesce(k.notes, '') || k.title || k.period_from || k.period_to, 'UTF8')), 'hex') where id = k.id;
end $$;
create or replace function public.bpack_withdraw(p_id uuid, p_reason text) returns void language plpgsql security definer set search_path = public as $$
declare k public.board_packs;
begin
  select * into k from public.board_packs where id = p_id for update;
  if not found or not coalesce(public.has_role(k.company_id, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if k.status = 'withdrawn' then raise exception 'مسحوبة من قبل'; end if;
  if k.status = 'draft' and not (k.created_by = (select auth.uid()) or coalesce(public.has_role(k.company_id, array['owner','admin']), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب السحب'; end if;
  update public.board_packs set status = 'withdrawn', withdrawn_reason = btrim(p_reason) where id = k.id;
end $$;

-- ================= 12b. the bell and the menu: one call (what I am, what waits for me) =================
create or replace function public.admr_bell(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare desk boolean := coalesce(public.adm_desk(p_company), false); g boolean := coalesce(public.sec_guard(p_company), false); heads uuid[] := public.my_head_depts(p_company);
  rev boolean := coalesce(public.has_role(p_company, array['owner','admin','hr']), false); me uuid := public.my_employee(p_company);
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('desk', desk, 'guard', g, 'head', cardinality(heads) > 0, 'rev', rev or cardinality(heads) > 0,
    'mp_pending', case when desk then (select count(*) from public.material_passes m where m.company_id = p_company and m.status = 'pending' and m.requested_by is distinct from (select auth.uid())
        and (m.branch_id is null or p_company in (select public.unscoped_cos()) or m.branch_id in (select public.scoped_branch_ids()))) else 0 end,
    'mp_late', case when desk or g then (select count(*) from public.material_passes m where m.company_id = p_company and m.status = 'out' and m.returnable and m.return_due < public.riyadh_today()) else 0 end,
    'keys_due', case when desk then (select count(*) from public.key_issues i where i.company_id = p_company and i.returned_at is null and i.due < public.riyadh_today()) else 0 end,
    'my_mp', (select count(*) from public.material_passes m where m.company_id = p_company and m.requested_by = (select auth.uid()) and m.status in ('approved','rejected') and m.decided_at > now() - interval '3 days'),
    'round', case when g or desk then (select r.id from public.guard_rounds r where r.company_id = p_company and r.guard_user = (select auth.uid()) and r.ended_at is null limit 1) end,
    'sugg_new', case when rev or cardinality(heads) > 0 then (select count(*) from public.staff_suggestions s where s.company_id = p_company and s.status = 'new' and (rev or s.dept_id = any(heads))) else 0 end,
    'my_keys', case when me is null then 0 else (select count(*) from public.key_issues i where i.employee_id = me and i.returned_at is null) end);
end $$;

-- ================= 13. rules, change log, the read-only guard, grants =================
do $b$
declare t text; r text;
begin
  for t, r in values
    ('security_cfg', ''),
    ('gate_logs', 'company_id in (select public.sec_cos()) and (branch_id is null or company_id in (select public.unscoped_cos()) or branch_id in (select public.scoped_branch_ids()))'),
    ('material_passes', 'requested_by = (select auth.uid()) or requester_emp in (select public.my_emp_ids()) or (company_id in (select public.sec_cos()) and (branch_id is null or company_id in (select public.unscoped_cos()) or branch_id in (select public.scoped_branch_ids())))'),
    ('guard_points', 'company_id in (select public.sec_cos()) and (branch_id is null or company_id in (select public.unscoped_cos()) or branch_id in (select public.scoped_branch_ids()))'),
    ('guard_rounds', 'guard_user = (select auth.uid()) or (company_id in (select public.adm_cos()) and (branch_id is null or company_id in (select public.unscoped_cos()) or branch_id in (select public.scoped_branch_ids())))'),
    ('guard_scans', 'round_id in (select r.id from public.guard_rounds r)'),
    ('key_register', 'company_id in (select public.adm_cos()) or id in (select i.key_id from public.key_issues i where i.employee_id in (select public.my_emp_ids()))'),
    ('key_issues', 'company_id in (select public.adm_cos()) or employee_id in (select public.my_emp_ids())'),
    ('chat_files', 'channel_id in (select public.my_chat_ids()) and post_id in (select p.id from public.chat_posts p where p.deleted_at is null)'),
    ('staff_suggestions', ''), ('staff_suggestion_votes', ''), ('sugg_secrets', ''),
    ('board_packs', 'company_id in (select public.role_cos(array[''owner'',''admin''])) or (created_by = (select auth.uid()) and company_id in (select public.bpack_cos())) or (status = ''issued'' and (company_id in (select public.gov_cos()) or body_id in (select public.my_gov_bodies())))') loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    if r <> '' then
      execute format('create policy %I on public.%I for select using (%s)', t || '_r', t, r);
      execute format('grant select on public.%I to authenticated', t); end if;
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
    -- no change log on the suggestion box: the log keeps who acted, and an anonymous suggestion must stay anonymous
    -- no change log either on the files (each would copy up to 5 MB) nor on the scans (written by ground_scan only)
    if t not in ('guard_scans','chat_files','staff_suggestions','staff_suggestion_votes','sugg_secrets') then
      execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t); end if;
  end loop;
end $b$;
-- the guards never read a point's QR code from the database (it would prove presence without being there): every column but token
revoke select on public.guard_points from authenticated;
grant select (id, company_id, branch_id, name, place, seq, active, created_at) on public.guard_points to authenticated;
-- the file's content is read one file at a time (the list asks for the names only); a deleted message hides its files
create trigger files_quota before insert or update of data on public.chat_files for each row execute function public.files_quota_guard();
select public.c24_patch('public.company_files_bytes(uuid)', array[
  'union all select company_id, size from public.corr_files',
  'union all select company_id, size from public.corr_files
    union all select company_id, size from public.chat_files   -- 0336']);
-- the board pack issued stays as it was: the figures, the notes and the period never change after issue
create or replace function public.bpack_keep() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    if public.purging() or not exists(select 1 from public.companies where id = old.company_id) then return old; end if;
    raise exception 'الحزمة لا تُحذف: اسحبها بسببها';
  end if;
  if old.status <> 'draft' and ((new.data, new.notes, new.title, new.period_from, new.period_to, new.body_id, new.no, new.company_id, new.created_by, new.updated_by, new.issued_by, new.issued_at, new.hash)
      is distinct from (old.data, old.notes, old.title, old.period_from, old.period_to, old.body_id, old.no, old.company_id, old.created_by, old.updated_by, old.issued_by, old.issued_at, old.hash)
      or new.status = 'draft' or (old.status = 'withdrawn' and new.status <> 'withdrawn') or (old.status = 'withdrawn' and new.withdrawn_reason is distinct from old.withdrawn_reason)) then
    raise exception 'الحزمة الصادرة لا تُعدّل'; end if;
  return new;
end $$;
create trigger bpack_keep before update or delete on public.board_packs for each row execute function public.bpack_keep();
-- gate lines, passes and key hand-overs are never erased
create or replace function public.sec_keep() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if public.purging() or not exists(select 1 from public.companies where id = old.company_id) then return old; end if;
  raise exception 'السجل لا يُحذف: يُلغى أو يُغلق بسببه';
end $$;
do $k$ declare t text; begin
  foreach t in array array['gate_logs','material_passes','guard_rounds','guard_scans','key_issues','key_register','staff_suggestions','chat_files'] loop
    execute format('create trigger sec_keep before delete on public.%I for each row execute function public.sec_keep()', t); end loop; end $k$;
revoke all on function public.bpack_keep(), public.sec_keep() from public, anon, authenticated;
do $g$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('sec_me','sec_cfg_set','fleet_month_report','gate_log_add','gate_log_void',
      'mpass_save','mpass_decide','mpass_cancel','mpass_find','mpass_out','mpass_back','gpoint_save','gpoint_qr','gpoint_renew','ground_scan','ground_end','ground_report',
      'key_save','key_issue','key_return','team_ann_set','team_ann_post','team_ann_stop','team_ann_list','chat_file_add','sugg_add','sugg_list','sugg_vote','sugg_answer','sugg_set',
      'bpack_data','bpack_make','bpack_issue','bpack_withdraw','admr_bell') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('sec_guard','sec_ok','sec_cos','gate_branch','my_head_depts','chat_mime_ok','sugg_secret','sugg_k','sugg_rev',
      'bsc_dash_ok','kpi_window','kpi_value','bpack_ok','mpass_gate_ok') loop
    execute format('revoke all on function %s from public, anon, authenticated', f); end loop;
end $g$;
-- the read rules above call these set functions once per query
grant execute on function public.sec_cos(), public.bpack_cos() to authenticated;
revoke all on function public.bpack_cos() from public, anon;
drop function public.c24_patch(regprocedure, text[]);
notify pgrst, 'reload schema';
