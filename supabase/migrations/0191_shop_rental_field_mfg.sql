-- 0191 — free gaps (batch 5 of 5, 2026-12-03): a simple online store, equipment rental, field service and manufacturing work centres.
--  1. Store («المتجر الإلكتروني»), no online payment: the company ticks the items it shows (items.shop, shop_desc) and gets a public page
--     (site/shop.html?k=<32-hex>; anon shop_view / shop_order, 5 orders per device an hour, 200 per company a day). An order waits in
--     «طلبات المتجر» until staff accept it: the customer is found by phone/e-mail or added, and a normal sales order is made at the
--     items' prices of the day (shop_order_accept); payment and delivery are agreed with the customer as usual. Waad takes no money.
--  2. Equipment rental («تأجير المعدات»): rental_assets (an item or a named piece, daily rate, deposit), rentals with no double booking,
--     rental_return (days × rate, a late return counts the extra days), rental_invoice → a normal sales invoice (item RENTAL).
--     The deposit is recorded on the contract only (received / returned outside the books unless finance posts it).
--  3. Field service («الخدمة الميدانية»): field_jobs FJ-NNNN (customer, address, map location, time, technician, from a ticket or not,
--     checklist). The technician sees «مهامي الميدانية», moves it on the way → started → done with notes, checklist and the customer's
--     signature or a photo (field_job_move); a done job closes its ticket's response clock.
--  4. Work centres and routings: work_centers (hours a day, cost an hour), routing steps per bill of materials (minutes per batch);
--     mo_ops gives each open production order its steps and hours; wc_load = the planned hours of open orders against each centre's
--     capacity; mo_op_log records the actual minutes. The routing cost is an estimate on the order; the posted cost stays material
--     + the bill's extra cost (0145), so nothing is counted twice.

-- ================= 1. store =================
alter table public.companies add column if not exists shop_key text unique;
alter table public.companies add column if not exists shop_note text check (shop_note is null or length(shop_note) <= 500);
alter table public.items add column if not exists shop boolean not null default false;
alter table public.items add column if not exists shop_desc text check (shop_desc is null or length(shop_desc) <= 500);
create table if not exists public.shop_orders (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  name text not null check (length(btrim(name)) between 2 and 80),
  phone text not null check (phone ~ '^\+?[0-9 ]{8,16}$'),
  email text check (email is null or email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  city text check (city is null or length(city) <= 60), address text check (address is null or length(address) <= 300),
  note text check (note is null or length(note) <= 1000),
  lines jsonb not null,
  est_total numeric(14,2) not null default 0,
  status text not null default 'new' check (status in ('new','accepted','rejected')),
  order_id uuid references public.sales_orders(id) on delete set null,
  reason text, ip text, decided_by uuid, decided_at timestamptz, created_at timestamptz not null default now(),
  unique (company_id, no)
);
create index if not exists shop_orders_company_id_fk on public.shop_orders(company_id, status);
create index if not exists shop_orders_order_id_fk on public.shop_orders(order_id);
alter table public.shop_orders enable row level security;
drop policy if exists so_read on public.shop_orders;
create policy so_read on public.shop_orders for select using (public.fin_can(company_id, 'sales'));
revoke all on public.shop_orders from anon, authenticated;
grant select (id, company_id, no, name, phone, email, city, address, note, lines, est_total, status, order_id, reason, decided_by, decided_at, created_at) on public.shop_orders to authenticated;   -- never the IP
create table if not exists public.shop_hits (ip text not null, at timestamptz not null default now());
create index if not exists shop_hits_ip on public.shop_hits(ip, at);
alter table public.shop_hits enable row level security;
revoke all on public.shop_hits from anon, authenticated;

create or replace function public.shop_key_set(p_company uuid, p_on boolean, p_note text default null) returns text
language plpgsql security definer set search_path = public as $$
declare k text;
begin
  if not (public.has_role(p_company, array['owner','admin']) or public.fin_can(p_company, 'sales')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_on then update public.companies set shop_key = coalesce(shop_key, encode(gen_random_bytes(16), 'hex')), shop_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_company returning shop_key into k;
  else update public.companies set shop_key = null where id = p_company; end if;
  return k;
end $$;
create or replace function public.shop_price(i public.items) returns numeric language sql immutable as $$ select round(coalesce(i.sale_price, 0) * (1 + coalesce(i.vat_rate, 15) / 100.0), 2) $$;
create or replace function public.shop_view(p_key text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c public.companies;
begin
  if coalesce(p_key, '') !~ '^[0-9a-f]{32}$' then return null; end if;
  select * into c from public.companies where shop_key = p_key;
  if not found or not public.module_on(c.id, 'sales') then return null; end if;
  return jsonb_build_object('company', c.name, 'company_en', c.name_en, 'logo', c.logo, 'note', c.shop_note,
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'code', i.code, 'name', i.name, 'name_en', i.name_en, 'desc', i.shop_desc, 'unit', i.unit,
        'price', public.shop_price(i), 'available', i.type <> 'stock' or (public.stock_state(i.id)).qty > 0) order by i.name)
      from public.items i where i.company_id = c.id and i.shop and i.active and coalesce(i.sale_price, 0) > 0), '[]'));
end $$;
create or replace function public.shop_order(p_key text, p_name text, p_phone text, p_email text, p_city text, p_address text, p_note text, p_lines jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare c public.companies; v_ip text := public.chat_ip(); l jsonb; it public.items; ls jsonb := '[]'; tot numeric := 0; q numeric; v text;
begin
  if coalesce(p_key, '') !~ '^[0-9a-f]{32}$' then raise exception 'المتجر غير متاح'; end if;
  select * into c from public.companies where shop_key = p_key;
  if not found or not public.module_on(c.id, 'sales') then raise exception 'المتجر غير متاح'; end if;
  if (select count(*) from public.shop_hits where ip = v_ip and at > now() - interval '1 hour') >= 5 then raise exception 'طلبات كثيرة من هذا الجهاز، حاول لاحقا'; end if;
  if (select count(*) from public.shop_orders where company_id = c.id and created_at > now() - interval '1 day') >= 200 then raise exception 'حاول لاحقا'; end if;
  if jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) not between 1 and 30 then raise exception 'السلة فارغة'; end if;
  for l in select * from jsonb_array_elements(p_lines) loop
    select * into it from public.items where id = nullif(l->>'item', '')::uuid and company_id = c.id and shop and active;
    if not found then raise exception 'صنف غير متاح'; end if;
    q := coalesce((l->>'qty')::numeric, 0);
    if q <= 0 or q > 10000 then raise exception 'الكمية غير صحيحة'; end if;
    ls := ls || jsonb_build_array(jsonb_build_object('item', it.id, 'name', it.name, 'qty', q, 'price', public.shop_price(it)));
    tot := tot + q * public.shop_price(it);
  end loop;
  delete from public.shop_hits where at < now() - interval '1 day';
  insert into public.shop_hits(ip) values (v_ip);
  v := public.next_doc_no(c.id, 'WEB');
  insert into public.shop_orders(company_id, no, name, phone, email, city, address, note, lines, est_total, ip)
  values (c.id, v, left(btrim(coalesce(p_name, '')), 80), btrim(coalesce(p_phone, '')), nullif(lower(btrim(coalesce(p_email, ''))), ''), nullif(left(btrim(coalesce(p_city, '')), 60), ''),
          nullif(left(btrim(coalesce(p_address, '')), 300), ''), nullif(left(btrim(coalesce(p_note, '')), 1000), ''), ls, round(tot, 2), v_ip);
  return v;
end $$;
-- staff accept: the customer (by phone or e-mail, else new) and a sales order at today's prices before VAT
create or replace function public.shop_order_accept(p_id uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.shop_orders; pid uuid; sid uuid; ls jsonb;
begin
  select * into o from public.shop_orders where id = p_id for update;
  if not found or not public.fin_can(o.company_id, 'sales') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.status <> 'new' then raise exception 'قُرر هذا الطلب من قبل'; end if;
  select id into pid from public.parties where company_id = o.company_id and kind = 'customer' and (replace(phone, ' ', '') = replace(o.phone, ' ', '') or (o.email is not null and lower(email) = o.email)) limit 1;
  if pid is null then
    insert into public.parties(company_id, kind, name, phone, email, city) values (o.company_id, 'customer', o.name, replace(o.phone, ' ', ''), o.email, o.city) returning id into pid;
  end if;
  select jsonb_agg(jsonb_build_object('item', i.id, 'qty', (x->>'qty')::numeric, 'price', coalesce(i.sale_price, 0), 'vat', coalesce(i.vat_rate, 15))) into ls
    from jsonb_array_elements(o.lines) x join public.items i on i.id = (x->>'item')::uuid and i.company_id = o.company_id;
  if ls is null then raise exception 'أصناف الطلب لم تعد موجودة'; end if;
  sid := public.sales_doc_save(o.company_id, jsonb_build_object('kind', 'order', 'party', pid, 'date', current_date, 'lines', ls,
           'note', 'طلب المتجر ' || o.no || coalesce(' — ' || o.address, '') || coalesce(' — ' || o.note, '')));
  update public.shop_orders set status = 'accepted', order_id = sid, decided_by = auth.uid(), decided_at = now() where id = p_id;
  return sid;
end $$;
create or replace function public.shop_order_reject(p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare o public.shop_orders;
begin
  select * into o from public.shop_orders where id = p_id;
  if not found or not public.fin_can(o.company_id, 'sales') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.status <> 'new' then raise exception 'قُرر هذا الطلب من قبل'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  update public.shop_orders set status = 'rejected', reason = left(btrim(p_reason), 300), decided_by = auth.uid(), decided_at = now() where id = p_id;
end $$;

-- ================= 2. equipment rental =================
create table if not exists public.rental_assets (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  code text not null check (length(btrim(code)) between 1 and 30), name text not null check (length(btrim(name)) between 2 and 120),
  item_id uuid references public.items(id) on delete set null, serial text,
  daily_rate numeric(12,2) not null check (daily_rate >= 0), deposit numeric(12,2) not null default 0 check (deposit >= 0),
  active boolean not null default true, note text, created_at timestamptz not null default now(),
  unique (company_id, code)
);
create index if not exists rental_assets_item_id_fk on public.rental_assets(item_id);
create table if not exists public.rentals (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  asset_id uuid not null references public.rental_assets(id),
  party_id uuid not null references public.parties(id),
  start_date date not null, end_date date not null, returned_on date,
  daily_rate numeric(12,2) not null check (daily_rate >= 0), deposit numeric(12,2) not null default 0,
  days int, amount numeric(14,2), condition text, invoice_id uuid references public.sales_invoices(id) on delete set null,
  status text not null default 'out' check (status in ('booked','out','returned','cancelled')),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  check (end_date >= start_date), unique (company_id, no)
);
create index if not exists rentals_asset on public.rentals(asset_id, start_date);
create index if not exists rentals_company_id_fk on public.rentals(company_id, status);
create index if not exists rentals_party_id_fk on public.rentals(party_id);
create index if not exists rentals_invoice_id_fk on public.rentals(invoice_id);
alter table public.rental_assets enable row level security;
alter table public.rentals enable row level security;
drop policy if exists ra_read on public.rental_assets;
create policy ra_read on public.rental_assets for select using (public.fin_can(company_id, 'sales') or public.fin_can(company_id, 'stock'));
drop policy if exists ra_write on public.rental_assets;
create policy ra_write on public.rental_assets for all using (public.fin_can(company_id, 'sales')) with check (public.fin_can(company_id, 'sales'));
drop policy if exists rn_read on public.rentals;
create policy rn_read on public.rentals for select using (public.fin_can(company_id, 'sales') or public.fin_can(company_id, 'stock'));
revoke all on public.rental_assets, public.rentals from anon;
revoke insert, update, delete on public.rentals from authenticated;
grant select, insert, update, delete on public.rental_assets to authenticated;
grant select on public.rentals to authenticated;

create or replace function public.rental_out(p_asset uuid, p_party uuid, p_from date, p_to date, p_rate numeric default null, p_deposit numeric default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare a public.rental_assets; rid uuid;
begin
  select * into a from public.rental_assets where id = p_asset;
  if not found or not public.fin_can(a.company_id, 'sales') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not a.active then raise exception 'المعدة موقوفة'; end if;
  if not exists(select 1 from public.parties where id = p_party and company_id = a.company_id and kind = 'customer') then raise exception 'اختر العميل'; end if;
  if p_from is null or p_to is null or p_to < p_from then raise exception 'تاريخ النهاية قبل البداية'; end if;
  perform 1 from public.rental_assets where id = p_asset for update;   -- one booking at a time per asset
  if exists(select 1 from public.rentals r where r.asset_id = p_asset and r.status in ('booked','out') and p_from <= coalesce(r.returned_on, r.end_date) and p_to >= r.start_date) then
    raise exception 'المعدة محجوزة أو مؤجرة في هذه الفترة'; end if;
  insert into public.rentals(company_id, no, asset_id, party_id, start_date, end_date, daily_rate, deposit, status)
  values (a.company_id, public.next_doc_no(a.company_id, 'RN'), a.id, p_party, p_from, p_to, coalesce(p_rate, a.daily_rate), coalesce(p_deposit, a.deposit),
          case when p_from > public.riyadh_today() then 'booked' else 'out' end) returning id into rid;
  return rid;
end $$;
-- the return: days from start to return (both counted), at the daily rate; later than planned = the extra days
create or replace function public.rental_return(p_id uuid, p_date date, p_condition text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.rentals; d int;
begin
  select * into r from public.rentals where id = p_id for update;
  if not found or not public.fin_can(r.company_id, 'sales') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status not in ('out','booked') then raise exception 'العقد ليس قائما'; end if;
  if p_date is null or p_date < r.start_date then raise exception 'تاريخ الإرجاع قبل بداية التأجير'; end if;
  d := p_date - r.start_date + 1;
  update public.rentals set status = 'returned', returned_on = p_date, days = d, amount = round(d * daily_rate, 2), condition = nullif(left(btrim(coalesce(p_condition, '')), 300), '') where id = p_id;
  return jsonb_build_object('days', d, 'amount', round(d * r.daily_rate, 2), 'late_days', greatest(p_date - r.end_date, 0));
end $$;
create or replace function public.rental_cancel(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r public.rentals;
begin
  select * into r from public.rentals where id = p_id;
  if not found or not public.fin_can(r.company_id, 'sales') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'booked' then raise exception 'يُلغى الحجز قبل التسليم فقط'; end if;
  update public.rentals set status = 'cancelled' where id = p_id;
end $$;
create or replace function public.rental_invoice(p_id uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.rentals; a public.rental_assets; itm uuid; iid uuid;
begin
  select * into r from public.rentals where id = p_id for update;
  if not found or not public.fin_can(r.company_id, 'sales') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'returned' then raise exception 'سجّل الإرجاع أولا'; end if;
  if r.invoice_id is not null then raise exception 'فُوتر هذا العقد من قبل'; end if;
  if coalesce(r.amount, 0) <= 0 then raise exception 'لا مبلغ للفوترة'; end if;
  select * into a from public.rental_assets where id = r.asset_id;
  insert into public.items(company_id, code, name, type, unit) values (r.company_id, 'RENTAL', 'تأجير معدات', 'service', 'يوم') on conflict (company_id, code) do nothing;
  select id into itm from public.items where company_id = r.company_id and code = 'RENTAL';
  iid := public.post_sales_invoice_wh(r.company_id, jsonb_build_object('party', r.party_id, 'date', least(r.returned_on, current_date),
           'lines', jsonb_build_array(jsonb_build_object('item', itm, 'qty', r.days, 'price', r.daily_rate, 'desc', a.code || ' ' || a.name || ' — ' || r.no)),
           'note', 'عقد تأجير ' || r.no || ' من ' || r.start_date || ' إلى ' || r.returned_on));
  update public.rentals set invoice_id = iid where id = p_id;
  return iid;
end $$;

-- ================= 3. field service =================
create table if not exists public.field_jobs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  title text not null check (length(btrim(title)) between 3 and 200),
  party_id uuid references public.parties(id) on delete set null,
  contact text check (contact is null or length(contact) <= 120), phone text check (phone is null or length(phone) <= 30),
  address text check (address is null or length(address) <= 300), lat numeric(9,6), lng numeric(9,6),
  scheduled_at timestamptz not null,
  assigned_to uuid references public.employees(id) on delete set null,
  ticket_id uuid references public.service_tickets(id) on delete set null,
  checklist jsonb not null default '[]' check (jsonb_typeof(checklist) = 'array' and jsonb_array_length(checklist) <= 30),
  status text not null default 'scheduled' check (status in ('scheduled','on_way','started','done','failed','cancelled')),
  report text, proof_name text, proof_sign text, proof_photo text,
  on_way_at timestamptz, started_at timestamptz, done_at timestamptz,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  check (proof_sign is null or (proof_sign ~ '^data:image/(png|jpeg);base64,' and length(proof_sign) <= 300000)),
  check (proof_photo is null or (proof_photo ~ '^data:image/(png|jpeg|webp);base64,' and length(proof_photo) <= 700000)),
  unique (company_id, no)
);
create index if not exists field_jobs_company_id_fk on public.field_jobs(company_id, status, scheduled_at);
create index if not exists field_jobs_party_id_fk on public.field_jobs(party_id);
create index if not exists field_jobs_assigned_to_fk on public.field_jobs(assigned_to);
create index if not exists field_jobs_ticket_id_fk on public.field_jobs(ticket_id);
alter table public.field_jobs enable row level security;
drop policy if exists fj_read on public.field_jobs;
create policy fj_read on public.field_jobs for select using (public.fin_can(company_id, 'sales') or coalesce(assigned_to = public.my_employee(company_id), false));
revoke all on public.field_jobs from anon;
revoke insert, update, delete on public.field_jobs from authenticated;
grant select on public.field_jobs to authenticated;

create or replace function public.field_job_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare j public.field_jobs; jid uuid := p_id; emp uuid := nullif(p->>'assigned', '')::uuid; pid uuid := nullif(p->>'party', '')::uuid; tk uuid := nullif(p->>'ticket', '')::uuid;
  cl jsonb := coalesce(p->'checklist', '[]');
begin
  if not public.fin_can(p_company, 'sales') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if emp is not null and not exists(select 1 from public.employees where id = emp and company_id = p_company) then raise exception 'الموظف غير موجود'; end if;
  if pid is not null and not exists(select 1 from public.parties where id = pid and company_id = p_company) then raise exception 'العميل غير موجود'; end if;
  if tk is not null and not exists(select 1 from public.service_tickets where id = tk and company_id = p_company) then raise exception 'التذكرة غير موجودة'; end if;
  if jsonb_typeof(cl) <> 'array' then cl := '[]'; end if;
  cl := coalesce((select jsonb_agg(jsonb_build_object('t', left(btrim(x->>'t'), 120), 'done', coalesce((x->>'done')::boolean, false))) from jsonb_array_elements(cl) x where length(btrim(coalesce(x->>'t', ''))) > 0), '[]');
  if jid is null then
    insert into public.field_jobs(company_id, no, title, party_id, contact, phone, address, lat, lng, scheduled_at, assigned_to, ticket_id, checklist)
    values (p_company, public.next_doc_no(p_company, 'FJ'), btrim(p->>'title'), pid, nullif(btrim(coalesce(p->>'contact', '')), ''), nullif(btrim(coalesce(p->>'phone', '')), ''), nullif(btrim(coalesce(p->>'address', '')), ''),
            nullif(p->>'lat', '')::numeric, nullif(p->>'lng', '')::numeric, coalesce(nullif(p->>'at', '')::timestamptz, now()), emp, tk, cl) returning id into jid;
  else
    select * into j from public.field_jobs where id = jid and company_id = p_company for update;
    if not found then raise exception 'المهمة غير موجودة'; end if;
    if j.status in ('done','cancelled') then raise exception 'المهمة منتهية'; end if;
    update public.field_jobs set title = btrim(coalesce(p->>'title', title)), party_id = pid, contact = nullif(btrim(coalesce(p->>'contact', '')), ''), phone = nullif(btrim(coalesce(p->>'phone', '')), ''),
      address = nullif(btrim(coalesce(p->>'address', '')), ''), lat = nullif(p->>'lat', '')::numeric, lng = nullif(p->>'lng', '')::numeric,
      scheduled_at = coalesce(nullif(p->>'at', '')::timestamptz, scheduled_at), assigned_to = emp, ticket_id = tk, checklist = cl,
      status = case when p->>'status' = 'cancelled' then 'cancelled' else status end where id = jid;
  end if;
  return jid;
end $$;
-- the technician (or sales management) moves the job; done needs a report and the customer's signature or a photo
create or replace function public.field_job_move(p_id uuid, p_status text, p jsonb default '{}') returns void
language plpgsql security definer set search_path = public as $$
declare j public.field_jobs; cl jsonb;
begin
  select * into j from public.field_jobs where id = p_id for update;
  if not found or not (public.fin_can(j.company_id, 'sales') or coalesce(j.assigned_to = public.my_employee(j.company_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if j.status in ('done','cancelled','failed') then raise exception 'المهمة منتهية'; end if;
  if p_status not in ('on_way','started','done','failed') then raise exception 'حالة غير صحيحة'; end if;
  if p ? 'checklist' and jsonb_typeof(p->'checklist') = 'array' then   -- only the ticks change, never the items
    cl := coalesce((select jsonb_agg(jsonb_set(x.v, '{done}', to_jsonb(coalesce((p->'checklist'->>(x.i - 1)::int)::boolean, false))) order by x.i) from jsonb_array_elements(j.checklist) with ordinality x(v, i)), '[]');
  else cl := j.checklist; end if;
  if p_status = 'done' then
    if length(btrim(coalesce(p->>'report', ''))) < 3 then raise exception 'اكتب ما تم'; end if;
    if nullif(p->>'sign', '') is null and nullif(p->>'photo', '') is null then raise exception 'أضف توقيع العميل أو صورة'; end if;
  end if;
  if p_status = 'failed' and length(btrim(coalesce(p->>'report', ''))) < 3 then raise exception 'اكتب السبب'; end if;
  update public.field_jobs set status = p_status, checklist = cl,
    on_way_at = case when p_status = 'on_way' then now() else on_way_at end, started_at = case when p_status = 'started' then now() else started_at end,
    done_at = case when p_status in ('done','failed') then now() else done_at end,
    report = coalesce(nullif(left(btrim(coalesce(p->>'report', '')), 2000), ''), report), proof_name = coalesce(nullif(left(btrim(coalesce(p->>'name', '')), 120), ''), proof_name),
    proof_sign = coalesce(nullif(p->>'sign', ''), proof_sign), proof_photo = coalesce(nullif(p->>'photo', ''), proof_photo) where id = p_id;
  if p_status = 'done' and j.ticket_id is not null then
    update public.service_tickets set first_reply_at = coalesce(first_reply_at, now()), status = case when status in ('new','open','waiting') then 'resolved' else status end,
      resolution = coalesce(resolution, left('زيارة ميدانية ' || j.no || ': ' || btrim(p->>'report'), 500)), resolved_at = coalesce(resolved_at, now()), updated_at = now() where id = j.ticket_id;
  end if;
end $$;

-- ================= 4. work centres and routings =================
create table if not exists public.work_centers (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  code text not null check (length(btrim(code)) between 1 and 20), name text not null check (length(btrim(name)) between 2 and 80),
  hours_per_day numeric(5,2) not null default 8 check (hours_per_day > 0 and hours_per_day <= 24),
  cost_per_hour numeric(12,2) not null default 0 check (cost_per_hour >= 0),
  active boolean not null default true, unique (company_id, code)
);
create table if not exists public.routing_steps (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  bom_id uuid not null references public.boms(id) on delete cascade,
  seq int not null check (seq between 1 and 99),
  name text not null check (length(btrim(name)) between 2 and 80),
  work_center_id uuid not null references public.work_centers(id) on delete restrict,
  minutes numeric(10,2) not null check (minutes > 0),   -- per batch of the bill's output quantity
  unique (bom_id, seq)
);
create index if not exists routing_steps_company_id_fk on public.routing_steps(company_id);
create index if not exists routing_steps_work_center_id_fk on public.routing_steps(work_center_id);
create table if not exists public.mo_op_logs (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  mo_id uuid not null references public.production_orders(id) on delete cascade,
  step_id uuid references public.routing_steps(id) on delete set null,
  minutes numeric(10,2) not null check (minutes > 0), note text check (note is null or length(note) <= 200),
  by_user uuid default auth.uid(), at timestamptz not null default now()
);
create index if not exists mo_op_logs_mo on public.mo_op_logs(mo_id);
create index if not exists mo_op_logs_company_id_fk on public.mo_op_logs(company_id);
create index if not exists mo_op_logs_step_id_fk on public.mo_op_logs(step_id);
alter table public.work_centers enable row level security;
alter table public.routing_steps enable row level security;
alter table public.mo_op_logs enable row level security;
drop policy if exists wc_rw on public.work_centers;
create policy wc_rw on public.work_centers for all using (public.fin_can(company_id, 'stock')) with check (public.fin_can(company_id, 'stock'));
drop policy if exists rs_rw on public.routing_steps;
create policy rs_rw on public.routing_steps for all using (public.fin_can(company_id, 'stock'))
  with check (public.fin_can(company_id, 'stock') and exists(select 1 from public.boms b where b.id = bom_id and b.company_id = routing_steps.company_id)
              and exists(select 1 from public.work_centers w where w.id = work_center_id and w.company_id = routing_steps.company_id));
drop policy if exists mol_read on public.mo_op_logs;
create policy mol_read on public.mo_op_logs for select using (public.fin_can(company_id, 'stock'));
revoke all on public.work_centers, public.routing_steps, public.mo_op_logs from anon;
revoke insert, update, delete on public.mo_op_logs from authenticated;
grant select, insert, update, delete on public.work_centers, public.routing_steps to authenticated;
grant select on public.mo_op_logs to authenticated;

-- a production order's steps: planned minutes = step minutes × order qty ÷ the bill's output; actual from the logs; estimated cost
create or replace function public.mo_ops(p_mo uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o public.production_orders; b public.boms;
begin
  select * into o from public.production_orders where id = p_mo;
  if not found or not public.fin_can(o.company_id, 'stock') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into b from public.boms where item_id = o.item_id and company_id = o.company_id;
  if not found then return '[]'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('step', s.id, 'seq', s.seq, 'name', s.name, 'center', w.name, 'planned_min', round(s.minutes * o.qty / b.output_qty, 1),
      'actual_min', (select coalesce(sum(l.minutes), 0) from public.mo_op_logs l where l.mo_id = o.id and l.step_id = s.id),
      'est_cost', round(s.minutes * o.qty / b.output_qty / 60 * w.cost_per_hour, 2)) order by s.seq)
    from public.routing_steps s join public.work_centers w on w.id = s.work_center_id where s.bom_id = b.id), '[]');
end $$;
create or replace function public.mo_op_log(p_mo uuid, p_step uuid, p_minutes numeric, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare o public.production_orders;
begin
  select * into o from public.production_orders where id = p_mo;
  if not found or not public.fin_can(o.company_id, 'stock') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.status = 'cancelled' then raise exception 'الأمر ملغى'; end if;
  if not exists(select 1 from public.routing_steps s join public.boms b on b.id = s.bom_id where s.id = p_step and b.item_id = o.item_id and b.company_id = o.company_id) then raise exception 'المرحلة ليست من مسار هذا الصنف'; end if;
  if coalesce(p_minutes, 0) <= 0 or p_minutes > 100000 then raise exception 'الدقائق غير صحيحة'; end if;
  insert into public.mo_op_logs(company_id, mo_id, step_id, minutes, note) values (o.company_id, o.id, p_step, p_minutes, nullif(left(btrim(coalesce(p_note, '')), 200), ''));
end $$;
-- load: the remaining planned hours of open production orders per centre against its hours over the coming days
create or replace function public.wc_load(p_company uuid, p_days int default 14) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d int := least(greatest(coalesce(p_days, 14), 1), 90);
begin
  if not public.fin_can(p_company, 'stock') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('center', w.id, 'code', w.code, 'name', w.name, 'capacity_h', round(w.hours_per_day * d, 1),
      'planned_h', round(coalesce(x.h, 0), 1), 'orders', coalesce(x.n, 0), 'load_pct', case when w.hours_per_day > 0 then round(coalesce(x.h, 0) / (w.hours_per_day * d) * 100) end) order by w.code)
    from public.work_centers w left join lateral (
      select sum(greatest(s.minutes * o.qty / b.output_qty - coalesce((select sum(l.minutes) from public.mo_op_logs l where l.mo_id = o.id and l.step_id = s.id), 0), 0)) / 60 h, count(distinct o.id) n
        from public.routing_steps s join public.boms b on b.id = s.bom_id join public.production_orders o on o.item_id = b.item_id and o.company_id = b.company_id and o.status = 'open'
       where s.work_center_id = w.id and o.planned_date <= current_date + d) x on true
    where w.company_id = p_company and w.active), '[]');
end $$;

revoke all on function public.shop_price(public.items) from public, anon, authenticated;
revoke all on function public.shop_key_set(uuid, boolean, text), public.shop_order_accept(uuid), public.shop_order_reject(uuid, text),
  public.rental_out(uuid, uuid, date, date, numeric, numeric), public.rental_return(uuid, date, text), public.rental_cancel(uuid), public.rental_invoice(uuid),
  public.field_job_save(uuid, uuid, jsonb), public.field_job_move(uuid, text, jsonb), public.mo_ops(uuid), public.mo_op_log(uuid, uuid, numeric, text), public.wc_load(uuid, int) from public, anon;
grant execute on function public.shop_key_set(uuid, boolean, text), public.shop_order_accept(uuid), public.shop_order_reject(uuid, text),
  public.rental_out(uuid, uuid, date, date, numeric, numeric), public.rental_return(uuid, date, text), public.rental_cancel(uuid), public.rental_invoice(uuid),
  public.field_job_save(uuid, uuid, jsonb), public.field_job_move(uuid, text, jsonb), public.mo_ops(uuid), public.mo_op_log(uuid, uuid, numeric, text), public.wc_load(uuid, int) to authenticated;
revoke all on function public.shop_view(text), public.shop_order(text, text, text, text, text, text, text, jsonb) from public;
grant execute on function public.shop_view(text), public.shop_order(text, text, text, text, text, text, text, jsonb) to anon, authenticated;
notify pgrst, 'reload schema';
