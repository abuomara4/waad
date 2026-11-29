-- 0173 attendance identity per employee (owner's decision: an option HR sets for chosen employees, not everyone):
-- a selfie with each punch, and/or punching only from the employee's own registered phone (closes fake-GPS and
-- punching for a colleague). The location rule (work sites, «any place», approved remote work) is unchanged.
alter table public.employees add column if not exists att_selfie boolean not null default false,
  add column if not exists att_device boolean not null default false,
  add column if not exists att_device_hash text check (att_device_hash is null or att_device_hash ~ '^[0-9a-f]{64}$'),
  add column if not exists att_device_at timestamptz;
alter table public.attendance add column if not exists in_photo text check (in_photo is null or (in_photo ~ '^data:image/jpeg;base64,' and length(in_photo) <= 150000)),
  add column if not exists out_photo text check (out_photo is null or (out_photo ~ '^data:image/jpeg;base64,' and length(out_photo) <= 150000));

-- the device token never leaves the phone in clear: only its SHA-256 is kept; the first punch registers the phone
create or replace function public.att_identity_check(e public.employees, p_device text, p_photo text) returns void
language plpgsql security definer set search_path = public as $$
declare h text;
begin
  if e.att_device then
    if nullif(p_device, '') is null or length(p_device) < 16 or length(p_device) > 100 then raise exception 'يُسجَّل حضورك من جوالك المسجّل فقط — افتح وعد من جوالك' using errcode = '42501'; end if;
    h := encode(sha256(convert_to(p_device, 'UTF8')), 'hex');
    if e.att_device_hash is null then update public.employees set att_device_hash = h, att_device_at = now() where id = e.id;
    elsif e.att_device_hash <> h then raise exception 'يُسجَّل حضورك من جوالك المسجّل فقط — اطلب من الموارد البشرية إعادة ربط الجهاز إذا غيّرت جوالك' using errcode = '42501'; end if;
  end if;
  if e.att_selfie and (p_photo is null or p_photo !~ '^data:image/jpeg;base64,' or length(p_photo) > 150000 or length(p_photo) < 1000) then
    raise exception 'التقط صورة لوجهك لتسجيل الحضور' using errcode = '22023'; end if;
end $$;

-- the punch functions take the photo and the device token (old calls without them keep working)
drop function if exists public.clock(uuid, numeric, numeric, numeric);
drop function if exists public.clock_offline(uuid, timestamptz, numeric, numeric, numeric);
create or replace function public.clock(p_company uuid, p_lat numeric default null, p_lng numeric default null, p_acc numeric default null, p_photo text default null, p_device text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); c public.companies; e public.employees; a public.attendance; s public.shifts;
        site uuid; near_name text; near_d numeric; d date := public.riyadh_today(); rid uuid;
begin
  if me is null then raise exception 'حسابك غير مربوط بسجل موظف' using errcode = '42501'; end if;
  select * into c from public.companies where id = p_company;
  if not c.att_enabled then raise exception 'تسجيل الحضور غير مفعّل في منشأتك'; end if;
  select * into e from public.employees where id = me;
  if e.att_exempt then raise exception 'أنت معفى من تسجيل الحضور'; end if;
  if e.end_date is not null and e.end_date < d then raise exception 'انتهت خدمتك'; end if;
  perform public.att_identity_check(e, p_device, p_photo);   -- per-employee selfie / own device (0173)
  if c.att_geofence and not e.att_any_place and not public.remote_on(me, d) and exists(select 1 from public.work_sites where company_id = p_company) then
    if p_lat is null or p_lng is null then raise exception 'فعّل خدمة الموقع في جوالك ثم أعد المحاولة'; end if;
    if coalesce(p_acc, 0) > 150 then raise exception 'دقة الموقع ضعيفة (± % م) — فعّل GPS أو اقترب من نافذة ثم أعد المحاولة', round(p_acc); end if;
    select id into site from public.work_sites w where w.company_id = p_company and (e.work_site_id is null or w.id = e.work_site_id) and public.geo_dist_m(w.lat, w.lng, p_lat, p_lng) <= w.radius_m + coalesce(p_acc, 0) / 2
     order by public.geo_dist_m(w.lat, w.lng, p_lat, p_lng) limit 1;
    if site is null then
      select name, round(public.geo_dist_m(lat, lng, p_lat, p_lng)) into near_name, near_d from public.work_sites where company_id = p_company and (e.work_site_id is null or id = e.work_site_id) order by public.geo_dist_m(lat, lng, p_lat, p_lng) limit 1;
      raise exception 'أنت خارج نطاق مواقع العمل — أقرب موقع «%» على بعد % م', near_name, near_d;
    end if;
  end if;
  -- an open record from today or a night shift that started yesterday → check out
  select * into a from public.attendance where employee_id = me and check_out is null and check_in > now() - interval '20 hours' order by check_in desc limit 1;
  if found then
    if now() < a.check_in + interval '1 minute' then raise exception 'سجّلت حضورك قبل لحظات'; end if;
    update public.attendance set check_out = now(), out_lat = p_lat, out_lng = p_lng, out_acc = p_acc, out_site = site, out_photo = case when e.att_selfie then p_photo end, updated_by = auth.uid(), updated_at = now() where id = a.id;
    perform public.att_recalc(a.id);
    select * into a from public.attendance where id = a.id;
    return jsonb_build_object('action', 'out', 'at', a.check_out, 'worked_min', a.worked_min, 'early_min', a.early_min, 'extra_min', a.extra_min);
  end if;
  if exists(select 1 from public.attendance where employee_id = me and day = d) then raise exception 'سجّلت الحضور والانصراف لهذا اليوم'; end if;
  s := public.employee_shift_on(me, d);
  insert into public.attendance(company_id, employee_id, day, shift_id, check_in, in_lat, in_lng, in_acc, in_site, in_photo)
  values (p_company, me, d, s.id, now(), p_lat, p_lng, p_acc, site, case when e.att_selfie then p_photo end) returning id into rid;
  perform public.att_recalc(rid);
  select * into a from public.attendance where id = rid;
  return jsonb_build_object('action', 'in', 'at', a.check_in, 'late_min', a.late_min, 'shift', s.name);
end $$;

create or replace function public.clock_offline(p_company uuid, p_at timestamptz, p_lat numeric default null, p_lng numeric default null, p_acc numeric default null, p_photo text default null, p_device text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); c public.companies; e public.employees; a public.attendance; s public.shifts;
        site uuid; d date; rid uuid;
begin
  if me is null then raise exception 'حسابك غير مربوط بسجل موظف' using errcode = '42501'; end if;
  select * into c from public.companies where id = p_company;
  if not c.att_enabled then raise exception 'تسجيل الحضور غير مفعّل في منشأتك'; end if;
  if not c.att_offline then raise exception 'التسجيل دون اتصال غير مفعّل في منشأتك'; end if;
  if p_at is null or p_at > now() + interval '2 minutes' then raise exception 'وقت التسجيل غير صحيح'; end if;
  if p_at < now() - interval '48 hours' then raise exception 'مضى على التسجيل دون اتصال أكثر من 48 ساعة — اطلب تعديل البصمة'; end if;
  d := (p_at at time zone 'Asia/Riyadh')::date;
  select * into e from public.employees where id = me;
  if e.att_exempt then raise exception 'أنت معفى من تسجيل الحضور'; end if;
  if e.end_date is not null and e.end_date < d then raise exception 'انتهت خدمتك'; end if;
  perform public.att_identity_check(e, p_device, p_photo);   -- per-employee selfie / own device (0173)
  if c.att_geofence and not e.att_any_place and not public.remote_on(me, d) and exists(select 1 from public.work_sites where company_id = p_company) then
    if p_lat is null or p_lng is null then raise exception 'فعّل خدمة الموقع في جوالك ثم أعد المحاولة'; end if;
    select id into site from public.work_sites w where w.company_id = p_company and (e.work_site_id is null or w.id = e.work_site_id) and public.geo_dist_m(w.lat, w.lng, p_lat, p_lng) <= w.radius_m + coalesce(p_acc, 150) / 2
     order by public.geo_dist_m(w.lat, w.lng, p_lat, p_lng) limit 1;
    if site is null then raise exception 'كنت خارج نطاق مواقع العمل وقت التسجيل'; end if;
  end if;
  if exists(select 1 from public.attendance where employee_id = me and (check_in > p_at or check_out > p_at)) then raise exception 'يوجد تسجيل أحدث من هذا الوقت'; end if;
  select * into a from public.attendance where employee_id = me and check_out is null and check_in > p_at - interval '20 hours' and check_in < p_at order by check_in desc limit 1;
  if found then
    if p_at < a.check_in + interval '1 minute' then raise exception 'سجّلت حضورك قبل لحظات'; end if;
    update public.attendance set check_out = p_at, out_lat = p_lat, out_lng = p_lng, out_acc = p_acc, out_site = site, out_offline = true, out_photo = case when e.att_selfie then p_photo end, updated_by = auth.uid(), updated_at = now() where id = a.id;
    perform public.att_recalc(a.id);
    select * into a from public.attendance where id = a.id;
    return jsonb_build_object('action', 'out', 'at', a.check_out, 'offline', true);
  end if;
  if exists(select 1 from public.attendance where employee_id = me and day = d) then raise exception 'سجّلت الحضور والانصراف لهذا اليوم'; end if;
  s := public.employee_shift_on(me, d);
  insert into public.attendance(company_id, employee_id, day, shift_id, check_in, in_lat, in_lng, in_acc, in_site, in_offline, in_photo)
  values (p_company, me, d, s.id, p_at, p_lat, p_lng, p_acc, site, true, case when e.att_selfie then p_photo end) returning id into rid;
  perform public.att_recalc(rid);
  select * into a from public.attendance where id = rid;
  return jsonb_build_object('action', 'in', 'at', a.check_in, 'late_min', a.late_min, 'offline', true);
end $$;

-- HR re-binds a new phone (the next punch registers it)
create or replace function public.att_device_reset(p_emp uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.employees where id = p_emp;
  if c is null or not coalesce(public.has_role(c, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.employees set att_device_hash = null, att_device_at = null where id = p_emp;
end $$;

revoke all on function public.att_identity_check(public.employees, text, text) from public, anon, authenticated;
revoke all on function public.clock(uuid, numeric, numeric, numeric, text, text), public.clock_offline(uuid, timestamptz, numeric, numeric, numeric, text, text), public.att_device_reset(uuid) from public, anon;
grant execute on function public.clock(uuid, numeric, numeric, numeric, text, text), public.clock_offline(uuid, timestamptz, numeric, numeric, numeric, text, text), public.att_device_reset(uuid) to authenticated;
notify pgrst, 'reload schema';
