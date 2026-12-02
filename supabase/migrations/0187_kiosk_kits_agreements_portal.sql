-- 0187 — free gaps found against Odoo / Zoho / SAP (batch 1 of 5, 2026-12-03).
--  1. Attendance kiosk: a tablet at the entrance opened by HR with a private link (att_kiosks, 64-hex token). An employee types his
--     number and his PIN (kiosk_pins: SHA-256 of id + PIN, no grants; set by HR or by himself) and, when HR asked for it, takes
--     a selfie; anon kiosk_punch checks in or out exactly like «حضوري» (shift, late, overtime via att_recalc) at the kiosk's site.
--     5 wrong PINs for a number on a kiosk in 15 minutes stop that number there.
--  2. Kits: an item with a bill of materials and items.kit_auto = true is assembled from its components when it is sold beyond its
--     stock (direct invoices and the till, post_sales_invoice_sn): components out at their average cost, the kit in at their sum —
--     inventory to inventory, so the books and the sale's cost of goods stay right.
--  3. Purchase framework agreements: agreed prices and quantities per supplier for a period (purchase_agreements + lines);
--     pa_status shows what was ordered against each line (purchase orders of that supplier in the period) and what remains.
--  4. Project portal: projects.portal_token → anon project_portal_view at #/pp/<64-hex>: progress actual vs planned, milestones,
--     approved progress claims and change orders — never costs, hours, wages or the team.

-- ================= 1. attendance kiosk =================
create table if not exists public.att_kiosks (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 60),
  site_id uuid references public.work_sites(id) on delete set null,
  token text not null unique default encode(gen_random_bytes(32), 'hex'),
  active boolean not null default true,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists att_kiosks_company_id_fk on public.att_kiosks(company_id);
create index if not exists att_kiosks_site_id_fk on public.att_kiosks(site_id);
alter table public.att_kiosks enable row level security;
drop policy if exists ak_read on public.att_kiosks;
create policy ak_read on public.att_kiosks for select using (public.has_role(company_id, array['owner','admin','hr']) or public.fin_can(company_id, 'hr_att'));
revoke all on public.att_kiosks from anon, authenticated;
grant select (id, company_id, name, site_id, active, created_at) on public.att_kiosks to authenticated;   -- the link only through kiosk_link
create table if not exists public.kiosk_fails (kiosk_id uuid not null references public.att_kiosks(id) on delete cascade, emp_no text not null, at timestamptz not null default now());
create index if not exists kiosk_fails_k on public.kiosk_fails(kiosk_id, emp_no, at);
alter table public.kiosk_fails enable row level security;
revoke all on public.kiosk_fails from anon, authenticated;
-- the PIN's hash lives apart from the employee file (HR reads the file; a 4–6 digit PIN's hash would be easy to try)
create table if not exists public.kiosk_pins (employee_id uuid primary key references public.employees(id) on delete cascade, hash text not null, set_at timestamptz not null default now());
alter table public.kiosk_pins enable row level security;
revoke all on public.kiosk_pins from anon, authenticated;
create or replace function public.kiosk_pins_set(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.kiosk_can(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(k.employee_id) from public.kiosk_pins k join public.employees e on e.id = k.employee_id where e.company_id = p_company), '[]');
end $$;

create or replace function public.kiosk_can(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_att')
$$;
create or replace function public.kiosk_save(p_company uuid, p_name text, p_site uuid default null, p_id uuid default null, p_active boolean default true) returns uuid
language plpgsql security definer set search_path = public as $$
declare kid uuid := p_id;
begin
  if not public.kiosk_can(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_site is not null and not exists(select 1 from public.work_sites where id = p_site and company_id = p_company) then raise exception 'موقع العمل غير موجود'; end if;
  if kid is null then insert into public.att_kiosks(company_id, name, site_id) values (p_company, btrim(p_name), p_site) returning id into kid;
  else update public.att_kiosks set name = btrim(p_name), site_id = p_site, active = coalesce(p_active, active) where id = kid and company_id = p_company;
    if not found then raise exception 'الكشك غير موجود'; end if; end if;
  return kid;
end $$;
create or replace function public.kiosk_link(p_kiosk uuid, p_new boolean default false) returns text
language plpgsql security definer set search_path = public as $$
declare k public.att_kiosks;
begin
  select * into k from public.att_kiosks where id = p_kiosk;
  if not found or not public.kiosk_can(k.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_new then update public.att_kiosks set token = encode(gen_random_bytes(32), 'hex') where id = p_kiosk returning * into k; end if;
  return k.token;
end $$;
-- HR sets an employee's PIN, or the employee sets his own (4 to 6 digits)
create or replace function public.kiosk_pin_set(p_emp uuid, p_pin text) returns void
language plpgsql security definer set search_path = public as $$
declare e public.employees;
begin
  select * into e from public.employees where id = p_emp;
  if not found or not (public.kiosk_can(e.company_id) or coalesce(e.id = public.my_employee(e.company_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(p_pin, '') !~ '^[0-9]{4,6}$' then raise exception 'الرمز من 4 إلى 6 أرقام'; end if;
  if p_pin ~ '^(\d)\1+$' or p_pin in ('1234', '12345', '123456', '0123', '4321') then raise exception 'اختر رمزا غير متسلسل وغير مكرر'; end if;
  insert into public.kiosk_pins(employee_id, hash) values (e.id, encode(sha256(convert_to(e.id::text || ':' || p_pin, 'UTF8')), 'hex'))
  on conflict (employee_id) do update set hash = excluded.hash, set_at = now();
end $$;
create or replace function public.kiosk_view(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare k public.att_kiosks; c public.companies;
begin
  if coalesce(p_token, '') !~ '^[0-9a-f]{64}$' then return null; end if;
  select * into k from public.att_kiosks where token = p_token and active;
  if not found then return null; end if;
  select * into c from public.companies where id = k.company_id;
  return jsonb_build_object('company', c.name, 'company_en', c.name_en, 'logo', c.logo, 'kiosk', k.name, 'att', c.att_enabled);
end $$;
create or replace function public.kiosk_punch(p_token text, p_emp_no text, p_pin text, p_photo text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare k public.att_kiosks; c public.companies; e public.employees; a public.attendance; s public.shifts; d date := public.riyadh_today(); rid uuid; no text := btrim(coalesce(p_emp_no, ''));
begin
  if coalesce(p_token, '') !~ '^[0-9a-f]{64}$' then raise exception 'الكشك غير متاح'; end if;
  select * into k from public.att_kiosks where token = p_token and active;
  if not found then raise exception 'الكشك غير متاح'; end if;
  select * into c from public.companies where id = k.company_id;
  if not c.att_enabled then raise exception 'تسجيل الحضور غير مفعّل في المنشأة'; end if;
  if (select count(*) from public.kiosk_fails where kiosk_id = k.id and emp_no = no and at > now() - interval '15 minutes') >= 5 then
    raise exception 'محاولات كثيرة لهذا الرقم — حاول بعد ربع ساعة'; end if;
  select * into e from public.employees where company_id = k.company_id and lower(emp_no::text) = lower(no) and (end_date is null or end_date >= d) limit 1;
  if not found or not exists(select 1 from public.kiosk_pins kp where kp.employee_id = e.id and kp.hash = encode(sha256(convert_to(e.id::text || ':' || coalesce(p_pin, ''), 'UTF8')), 'hex')) then
    delete from public.kiosk_fails where at < now() - interval '1 day';
    insert into public.kiosk_fails(kiosk_id, emp_no) values (k.id, no);
    return jsonb_build_object('ok', false, 'msg', 'الرقم أو الرمز غير صحيح');   -- the same answer whether the number exists or not
  end if;
  if e.att_exempt then raise exception 'معفى من تسجيل الحضور'; end if;
  if e.att_selfie and (p_photo is null or length(p_photo) < 200) then raise exception 'التقط صورتك أولا'; end if;
  if p_photo is not null and length(p_photo) > 200000 then raise exception 'الصورة كبيرة'; end if;
  select * into a from public.attendance where employee_id = e.id and check_out is null and check_in > now() - interval '20 hours' order by check_in desc limit 1;
  if found then
    if now() < a.check_in + interval '1 minute' then raise exception 'سجّلت حضورك قبل لحظات'; end if;
    update public.attendance set check_out = now(), out_site = k.site_id, out_photo = case when e.att_selfie then p_photo end, updated_at = now() where id = a.id;
    perform public.att_recalc(a.id);
    select * into a from public.attendance where id = a.id;
    return jsonb_build_object('ok', true, 'action', 'out', 'name', e.full_name, 'at', a.check_out, 'worked_min', a.worked_min);
  end if;
  if exists(select 1 from public.attendance where employee_id = e.id and day = d) then raise exception 'سجّلت الحضور والانصراف لهذا اليوم'; end if;
  s := public.employee_shift_on(e.id, d);
  insert into public.attendance(company_id, employee_id, day, shift_id, check_in, in_site, in_photo)
  values (k.company_id, e.id, d, s.id, now(), k.site_id, case when e.att_selfie then p_photo end) returning id into rid;
  perform public.att_recalc(rid);
  select * into a from public.attendance where id = rid;
  return jsonb_build_object('ok', true, 'action', 'in', 'name', e.full_name, 'at', a.check_in, 'late_min', a.late_min);
end $$;

-- ================= 2. kits assembled on sale =================
alter table public.items add column if not exists kit_auto boolean not null default false;
create or replace function public.kit_assemble(p_company uuid, p_item uuid, p_qty numeric, p_wh uuid, p_date date) returns void
language plpgsql security definer set search_path = public as $$
declare b public.boms; l public.bom_lines; need numeric; aid uuid := gen_random_uuid(); st record; cq numeric; v numeric; tot numeric := 0; nm text;
begin
  select * into b from public.boms where company_id = p_company and item_id = p_item;
  if not found then return; end if;
  need := p_qty - public.wh_qty(p_item, p_wh);
  if need <= 0 then return; end if;
  for l in select * from public.bom_lines where bom_id = b.id loop
    cq := round(need / b.output_qty * l.qty * (1 + l.scrap_pct / 100), 3);
    if public.wh_qty(l.item_id, p_wh) < cq then
      select name into nm from public.items where id = l.item_id;
      raise exception 'لا تكفي مكونات المنتج المجمّع: «%» المتوفر %، المطلوب %', nm, public.wh_qty(l.item_id, p_wh), cq; end if;
    select * into st from public.stock_state(l.item_id);
    v := case when st.qty = cq then st.value else round(cq * st.avg_cost, 2) end;
    insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note)
    values (p_company, l.item_id, p_wh, p_date, -cq, -v, 'production', aid, 'تجميع منتج عند البيع');
    tot := tot + v;
  end loop;
  insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note)
  values (p_company, p_item, p_wh, p_date, need, tot, 'production', aid, 'تجميع منتج عند البيع');
end $$;
revoke all on function public.kit_assemble(uuid, uuid, numeric, uuid, date) from public, anon, authenticated;

create or replace function public.post_sales_invoice_sn(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare iid uuid; d date; l jsonb; it public.items; w uuid;
begin
  -- kits sold beyond their stock are assembled first (0187), in the invoice's warehouse
  w := coalesce(nullif(p_doc->>'warehouse', '')::uuid, public.wh_cfg(p_company), public.wh_default(p_company));
  for l in select x from jsonb_array_elements(coalesce(p_doc->'lines', '[]')) x loop
    continue when nullif(l->>'item', '') is null;
    select * into it from public.items where id = (l->>'item')::uuid and company_id = p_company;
    if it.kit_auto and it.type = 'stock' then perform public.kit_assemble(p_company, it.id, (l->>'qty')::numeric, w, coalesce(nullif(p_doc->>'date', '')::date, current_date)); end if;
  end loop;
  iid := public.post_sales_invoice_wh(p_company, p_doc);
  select date into d from public.sales_invoices where id = iid;
  for l in select x from jsonb_array_elements(p_doc->'lines') x loop
    continue when nullif(l->>'item', '') is null;
    select * into it from public.items where id = (l->>'item')::uuid;
    if it.type = 'stock' then perform public.sn_out(p_company, it.id, (l->>'qty')::numeric, l->'serials', 'invoice', iid, d); end if;
  end loop;
  return iid;
end $$;

-- ================= 3. purchase framework agreements =================
create table if not exists public.purchase_agreements (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  party_id uuid not null references public.parties(id),
  no text,
  title text not null check (length(btrim(title)) >= 3),
  start_date date not null, end_date date not null,
  status text not null default 'active' check (status in ('active','closed')),
  note text,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  check (end_date >= start_date)
);
create table if not exists public.purchase_agreement_lines (
  id bigint generated always as identity primary key,
  agreement_id uuid not null references public.purchase_agreements(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  item_id uuid not null references public.items(id),
  price numeric(14,2) not null check (price >= 0),
  qty numeric(14,3) check (qty is null or qty > 0)        -- null = no agreed quantity
);
create index if not exists purchase_agreements_company_id_fk on public.purchase_agreements(company_id);
create index if not exists purchase_agreements_party_id_fk on public.purchase_agreements(party_id);
create index if not exists purchase_agreement_lines_agreement_id_fk on public.purchase_agreement_lines(agreement_id);
create index if not exists purchase_agreement_lines_company_id_fk on public.purchase_agreement_lines(company_id);
create index if not exists purchase_agreement_lines_item_id_fk on public.purchase_agreement_lines(item_id);
alter table public.purchase_agreements enable row level security;
alter table public.purchase_agreement_lines enable row level security;
drop policy if exists pa_rw on public.purchase_agreements;
create policy pa_rw on public.purchase_agreements for all using (public.fin_can(company_id, 'purch')) with check (public.fin_can(company_id, 'purch')
  and exists(select 1 from public.parties p where p.id = party_id and p.company_id = purchase_agreements.company_id and p.kind = 'supplier'));
drop policy if exists pal_rw on public.purchase_agreement_lines;
create policy pal_rw on public.purchase_agreement_lines for all using (public.fin_can(company_id, 'purch')) with check (public.fin_can(company_id, 'purch')
  and exists(select 1 from public.purchase_agreements a where a.id = agreement_id and a.company_id = purchase_agreement_lines.company_id)
  and exists(select 1 from public.items i where i.id = item_id and i.company_id = purchase_agreement_lines.company_id));
revoke all on public.purchase_agreements, public.purchase_agreement_lines from anon;
grant select, insert, update, delete on public.purchase_agreements, public.purchase_agreement_lines to authenticated;
create or replace function public.pa_no() returns trigger language plpgsql security definer set search_path = public as $$
begin new.no := public.next_doc_no(new.company_id, 'PA'); return new; end $$;
revoke all on function public.pa_no() from public, anon, authenticated;
drop trigger if exists pa_no on public.purchase_agreements;
create trigger pa_no before insert on public.purchase_agreements for each row execute function public.pa_no();
-- what was ordered against each agreed line: purchase orders of the same supplier in the period, not cancelled
create or replace function public.pa_status(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.fin_can(p_company, 'purch') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('agreement', a.id, 'no', a.no, 'title', a.title, 'party', a.party_id, 'start', a.start_date, 'end', a.end_date, 'status', a.status,
      'live', a.status = 'active' and public.riyadh_today() between a.start_date and a.end_date,
      'lines', (select coalesce(jsonb_agg(jsonb_build_object('item', l.item_id, 'price', l.price, 'qty', l.qty,
          'ordered', coalesce((select sum(pl.qty) from public.purchase_order_lines pl join public.purchase_orders o on o.id = pl.order_id
                                where o.company_id = a.company_id and o.party_id = a.party_id and o.status <> 'cancelled' and pl.item_id = l.item_id
                                  and o.date between a.start_date and a.end_date), 0)) order by l.id), '[]') from public.purchase_agreement_lines l where l.agreement_id = a.id))
    order by a.end_date desc) from public.purchase_agreements a where a.company_id = p_company), '[]');
end $$;

-- ================= 4. the project portal for the customer =================
alter table public.projects add column if not exists portal_token text unique;
create or replace function public.project_portal_link(p_project uuid, p_new boolean default false) returns text
language plpgsql security definer set search_path = public as $$
declare c uuid := public.require_proj_of(p_project); t text;
begin
  select portal_token into t from public.projects where id = p_project;
  if t is null or p_new then t := encode(gen_random_bytes(32), 'hex'); update public.projects set portal_token = t where id = p_project; end if;
  return t;
end $$;
create or replace function public.project_portal_off(p_project uuid) returns void
language plpgsql security definer set search_path = public as $$
begin perform public.require_proj_of(p_project); update public.projects set portal_token = null where id = p_project; end $$;
create or replace function public.project_portal_view(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p public.projects; c public.companies;
begin
  if coalesce(p_token, '') !~ '^[0-9a-f]{64}$' then return null; end if;
  select * into p from public.projects where portal_token = p_token;
  if not found then return null; end if;
  select * into c from public.companies where id = p.company_id;
  return jsonb_build_object('company', c.name, 'company_en', c.name_en, 'logo', c.logo, 'project', p.name, 'no', p.no, 'status', p.status,
    'start', p.start_date, 'due', p.due_date, 'handover', p.handover_date, 'contract', p.contract_value,
    'progress', public.project_progress(p.id),
    'milestones', (select coalesce(jsonb_agg(jsonb_build_object('name', m.name, 'weight', m.weight, 'start', m.start_date, 'end', m.end_date, 'progress', m.progress) order by m.sort, m.start_date), '[]') from public.project_milestones m where m.project_id = p.id),
    'claims', (select coalesce(jsonb_agg(jsonb_build_object('no', x.no, 'date', x.date, 'to', x.period_to, 'gross_to_date', x.gross_to_date, 'this', x.this_gross, 'retention', x.retention, 'payable', x.payable) order by x.date), '[]')
               from public.project_claims x where x.project_id = p.id and x.status <> 'draft'),
    'changes', (select coalesce(jsonb_agg(jsonb_build_object('no', o.no, 'date', o.date, 'title', o.title, 'value', o.value_delta, 'days', o.days_delta, 'status', o.status) order by o.date), '[]')
               from public.project_change_orders o where o.project_id = p.id and o.status <> 'draft'));
end $$;

revoke all on function public.kiosk_can(uuid) from public, anon, authenticated;
revoke all on function public.kiosk_save(uuid, text, uuid, uuid, boolean), public.kiosk_link(uuid, boolean), public.kiosk_pin_set(uuid, text), public.kiosk_pins_set(uuid),
  public.pa_status(uuid), public.project_portal_link(uuid, boolean), public.project_portal_off(uuid) from public, anon;
grant execute on function public.kiosk_save(uuid, text, uuid, uuid, boolean), public.kiosk_link(uuid, boolean), public.kiosk_pin_set(uuid, text), public.kiosk_pins_set(uuid),
  public.pa_status(uuid), public.project_portal_link(uuid, boolean), public.project_portal_off(uuid) to authenticated;
revoke all on function public.kiosk_view(text), public.kiosk_punch(text, text, text, text), public.project_portal_view(text) from public;
grant execute on function public.kiosk_view(text), public.kiosk_punch(text, text, text, text), public.project_portal_view(text) to anon, authenticated;
notify pgrst, 'reload schema';
