-- 0166 offline mode (owner's list of free features): attendance and the point of sale keep working when the connection drops.
-- The device queues the punch / the sale with its own time and sends it when the connection returns; each one is flagged
-- «offline» so HR and finance can review it. Both are off until the company switches them on.

alter table public.companies add column if not exists att_offline boolean not null default false,
  add column if not exists pos_offline boolean not null default false;
alter table public.attendance add column if not exists in_offline boolean not null default false,
  add column if not exists out_offline boolean not null default false;

create or replace function public.offline_set(p_company uuid, p_att boolean, p_pos boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_att is not null then perform public.require_role(p_company, array['owner','admin','hr']); update public.companies set att_offline = p_att where id = p_company; end if;
  if p_pos is not null then perform public.require_role(p_company, array['owner','admin','finance']); update public.companies set pos_offline = p_pos where id = p_company; end if;
end $$;

-- a punch made while offline, at the device's time p_at (up to 48 hours back); same rules as clock(), flagged offline
create or replace function public.clock_offline(p_company uuid, p_at timestamptz, p_lat numeric default null, p_lng numeric default null, p_acc numeric default null)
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
    update public.attendance set check_out = p_at, out_lat = p_lat, out_lng = p_lng, out_acc = p_acc, out_site = site, out_offline = true, updated_by = auth.uid(), updated_at = now() where id = a.id;
    perform public.att_recalc(a.id);
    select * into a from public.attendance where id = a.id;
    return jsonb_build_object('action', 'out', 'at', a.check_out, 'offline', true);
  end if;
  if exists(select 1 from public.attendance where employee_id = me and day = d) then raise exception 'سجّلت الحضور والانصراف لهذا اليوم'; end if;
  s := public.employee_shift_on(me, d);
  insert into public.attendance(company_id, employee_id, day, shift_id, check_in, in_lat, in_lng, in_acc, in_site, in_offline)
  values (p_company, me, d, s.id, p_at, p_lat, p_lng, p_acc, site, true) returning id into rid;
  perform public.att_recalc(rid);
  select * into a from public.attendance where id = rid;
  return jsonb_build_object('action', 'in', 'at', a.check_in, 'late_min', a.late_min, 'offline', true);
end $$;

-- a till sale made while offline: sent once (the device's id makes a retry harmless), cash or card only, on the cashier's open shift
create table if not exists public.pos_offline_sales (
  company_id uuid not null references public.companies(id) on delete cascade,
  client_id text not null check (client_id ~ '^[A-Za-z0-9-]{8,64}$'),
  invoice_id uuid references public.sales_invoices(id) on delete set null,
  sold_at timestamptz not null, synced_at timestamptz not null default now(), synced_by uuid default auth.uid(),
  primary key (company_id, client_id)
);
create index if not exists pos_offline_sales_inv on public.pos_offline_sales(invoice_id);
alter table public.pos_offline_sales enable row level security;
revoke all on public.pos_offline_sales from anon;
grant select on public.pos_offline_sales to authenticated;
drop policy if exists pos_off_read on public.pos_offline_sales;
create policy pos_off_read on public.pos_offline_sales for select using (public.fin_can(company_id, 'sales'));
create or replace function public.pos_sale_offline(p_company uuid, p_shift uuid, p_doc jsonb, p_cash numeric, p_card numeric, p_client text, p_at timestamptz) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.companies; inv uuid; r jsonb;
begin
  select * into c from public.companies where id = p_company;
  if not found or not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not c.pos_offline then raise exception 'البيع دون اتصال غير مفعّل في منشأتك'; end if;
  if p_client is null or p_client !~ '^[A-Za-z0-9-]{8,64}$' then raise exception 'معرّف البيع غير صحيح' using errcode = '22023'; end if;
  select invoice_id into inv from public.pos_offline_sales where company_id = p_company and client_id = p_client;
  if found then return jsonb_build_object('invoice', inv, 'duplicate', true); end if;   -- already sent: a retry does nothing
  if p_at is null or p_at > now() + interval '2 minutes' or p_at < now() - interval '72 hours' then raise exception 'وقت البيع دون اتصال غير صحيح' using errcode = '22023'; end if;
  if coalesce((p_doc->>'points')::int, 0) <> 0 then raise exception 'لا تُستخدم النقاط دون اتصال' using errcode = '22023'; end if;
  r := public.pos_sale_pts(p_company, p_shift, p_doc, coalesce(p_cash, 0), coalesce(p_card, 0), null);   -- the offline flag and the sale time stay in pos_offline_sales
  insert into public.pos_offline_sales(company_id, client_id, invoice_id, sold_at) values (p_company, p_client, (r->>'invoice')::uuid, p_at);
  return r || jsonb_build_object('offline', true);
end $$;

revoke all on function public.offline_set(uuid, boolean, boolean), public.clock_offline(uuid, timestamptz, numeric, numeric, numeric), public.pos_sale_offline(uuid, uuid, jsonb, numeric, numeric, text, timestamptz) from public, anon;
grant execute on function public.offline_set(uuid, boolean, boolean), public.clock_offline(uuid, timestamptz, numeric, numeric, numeric), public.pos_sale_offline(uuid, uuid, jsonb, numeric, numeric, text, timestamptz) to authenticated;
notify pgrst, 'reload schema';
