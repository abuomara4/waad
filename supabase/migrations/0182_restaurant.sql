-- 0182 — restaurant mode for the point of sale (all-in-one roadmap, batch 4).
--  Tables (by area, seats), add-on groups for items (size, extras, «بدون بصل»…: required or optional, a price each, at most N),
--  open orders per table or takeaway, «إرسال للمطبخ» makes kitchen tickets (only the lines not sent before), the kitchen screen
--  moves each ticket new → preparing → ready → served, and paying the order goes through pos_sale (0144/0180) on the cashier's open
--  shift: one invoice line per item with its add-ons' prices folded into the line price (a priced add-on linked to an item becomes
--  its own line, so its stock moves). The add-ons' names travel on the kitchen ticket and the receipt.
alter table public.companies add column if not exists pos_mode text not null default 'retail';
alter table public.companies drop constraint if exists companies_pos_mode_check;
alter table public.companies add constraint companies_pos_mode_check check (pos_mode in ('retail','restaurant'));

create table if not exists public.pos_tables (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 1 and 30),
  area text, seats int not null default 4 check (seats between 1 and 100),
  active boolean not null default true, sort int not null default 0,
  unique (company_id, name)
);
create table if not exists public.modifier_groups (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 1 and 60), name_en text,
  required boolean not null default false,
  max_pick int not null default 1 check (max_pick between 1 and 20),
  options jsonb not null default '[]',   -- [{id, name, name_en, price, item}] (item = a stock item it takes out, optional)
  item_ids uuid[] not null default '{}', -- the menu items it applies to
  active boolean not null default true
);
create table if not exists public.pos_orders (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text,
  table_id uuid references public.pos_tables(id) on delete set null,
  kind text not null default 'dine_in' check (kind in ('dine_in','takeaway')),
  guests int check (guests is null or guests between 1 and 100),
  party_id uuid references public.parties(id),
  lines jsonb not null default '[]',   -- [{key, item, qty, mods:[{g, o, name, price, item}], note, sent_at}]
  status text not null default 'open' check (status in ('open','paid','cancelled')),
  invoice_id uuid references public.sales_invoices(id) on delete set null,
  opened_by uuid default auth.uid(), opened_at timestamptz not null default now(), closed_at timestamptz, cancel_reason text
);
create unique index if not exists pos_orders_one_per_table on public.pos_orders(table_id) where status = 'open' and table_id is not null;
create table if not exists public.kitchen_tickets (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  order_id uuid not null references public.pos_orders(id) on delete cascade,
  label text not null,
  lines jsonb not null,
  status text not null default 'new' check (status in ('new','preparing','ready','served')),
  created_at timestamptz not null default now(), ready_at timestamptz, served_at timestamptz
);
do $$ declare t text;
begin
  foreach t in array array['pos_tables','modifier_groups','pos_orders','kitchen_tickets'] loop
    execute format('create index if not exists %I on public.%I(company_id)', t || '_company_id_fk', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
  end loop;
end $$;
create index if not exists pos_orders_table_id_fk on public.pos_orders(table_id);
create index if not exists pos_orders_party_id_fk on public.pos_orders(party_id);
create index if not exists pos_orders_invoice_id_fk on public.pos_orders(invoice_id);
create index if not exists kitchen_tickets_order_id_fk on public.kitchen_tickets(order_id);
-- tables and add-ons: read by the till, set up by owner/admin/finance; orders and tickets only through the functions below
drop policy if exists pt_read on public.pos_tables;
create policy pt_read on public.pos_tables for select using (public.fin_can(company_id, 'sales'));
drop policy if exists pt_write on public.pos_tables;
create policy pt_write on public.pos_tables for all using (public.has_role(company_id, array['owner','admin','finance'])) with check (public.has_role(company_id, array['owner','admin','finance']));
drop policy if exists mg_read on public.modifier_groups;
create policy mg_read on public.modifier_groups for select using (public.fin_can(company_id, 'sales'));
drop policy if exists mg_write on public.modifier_groups;
create policy mg_write on public.modifier_groups for all using (public.has_role(company_id, array['owner','admin','finance'])) with check (public.has_role(company_id, array['owner','admin','finance']));
drop policy if exists po_read on public.pos_orders;
create policy po_read on public.pos_orders for select using (public.fin_can(company_id, 'sales'));
drop policy if exists kt_read on public.kitchen_tickets;
create policy kt_read on public.kitchen_tickets for select using (public.fin_can(company_id, 'sales'));
grant select, insert, update, delete on public.pos_tables, public.modifier_groups to authenticated;
grant select on public.pos_orders, public.kitchen_tickets to authenticated;

-- an order's lines checked against the menu: items of the company, add-ons of their groups (prices from the group, never the screen)
create or replace function public.pos_order_clean(p_company uuid, p_lines jsonb, p_old jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare l jsonb; out jsonb := '[]'; m jsonb; mods jsonb; g public.modifier_groups; o jsonb; old jsonb; picked int; q numeric;
begin
  for l in select * from jsonb_array_elements(coalesce(p_lines, '[]')) loop
    if not exists(select 1 from public.items where id = nullif(l->>'item', '')::uuid and company_id = p_company) then raise exception 'صنف غير موجود'; end if;
    q := (l->>'qty')::numeric;
    if q is null or q <= 0 or q > 1000 then raise exception 'تحقق من الكمية'; end if;
    select x into old from jsonb_array_elements(coalesce(p_old, '[]')) x where x->>'key' = l->>'key';
    -- a line already sent to the kitchen keeps its item and add-ons; only a larger quantity is a new line
    if old is not null and old->>'sent_at' is not null then
      if (l->>'item') <> (old->>'item') or q < (old->>'qty')::numeric then raise exception 'سطر أُرسل للمطبخ — لا يُعدّل ولا يُنقص (ألغِ الطلب أو أضف سطرا جديدا)'; end if;
      out := out || jsonb_build_array(old || jsonb_build_object('qty', q)); continue;
    end if;
    mods := '[]';
    for g in select * from public.modifier_groups where company_id = p_company and active and nullif(l->>'item', '')::uuid = any(item_ids) loop
      picked := 0;
      for m in select * from jsonb_array_elements(coalesce(l->'mods', '[]')) where value->>'g' = g.id::text loop
        select x into o from jsonb_array_elements(g.options) x where x->>'id' = m->>'o';
        if o is null then raise exception 'اختيار غير موجود في «%»', g.name; end if;
        mods := mods || jsonb_build_array(jsonb_build_object('g', g.id, 'o', o->>'id', 'name', o->>'name', 'name_en', o->>'name_en', 'price', coalesce((o->>'price')::numeric, 0), 'item', nullif(o->>'item', '')));
        picked := picked + 1;
      end loop;
      if g.required and picked = 0 then raise exception 'اختر «%»', g.name; end if;
      if picked > g.max_pick then raise exception '«%»: حتى % اختيار', g.name, g.max_pick; end if;
    end loop;
    if exists(select 1 from jsonb_array_elements(coalesce(l->'mods', '[]')) x where not exists(select 1 from jsonb_array_elements(mods) y where y->>'o' = x->>'o')) then
      raise exception 'إضافة لا تخص هذا الصنف'; end if;
    out := out || jsonb_build_array(jsonb_build_object('key', coalesce(nullif(l->>'key', ''), gen_random_uuid()::text), 'item', l->>'item', 'qty', q, 'mods', mods,
      'note', left(nullif(btrim(coalesce(l->>'note', '')), ''), 140), 'sent_at', null));
  end loop;
  return out;
end $$;

create or replace function public.pos_order_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare oid uuid := nullif(p_doc->>'id', '')::uuid; o public.pos_orders; tb uuid := nullif(p_doc->>'table', '')::uuid;
begin
  perform public.require_fin(p_company, 'sales');
  if tb is not null and not exists(select 1 from public.pos_tables where id = tb and company_id = p_company and active) then raise exception 'الطاولة غير موجودة'; end if;
  if oid is null then
    if tb is not null and exists(select 1 from public.pos_orders where table_id = tb and status = 'open') then raise exception 'على الطاولة طلب مفتوح'; end if;
    insert into public.pos_orders(company_id, no, table_id, kind, guests, party_id, lines)
    values (p_company, public.next_doc_no(p_company, 'ORD'), tb, case when tb is null then 'takeaway' else 'dine_in' end, nullif(p_doc->>'guests', '')::int,
            nullif(p_doc->>'party', '')::uuid, public.pos_order_clean(p_company, p_doc->'lines', '[]'))
    returning id into oid;
  else
    select * into o from public.pos_orders where id = oid and company_id = p_company for update;
    if not found or o.status <> 'open' then raise exception 'الطلب ليس مفتوحا'; end if;
    -- a sent line cannot disappear
    if exists(select 1 from jsonb_array_elements(o.lines) x where x->>'sent_at' is not null and not exists(select 1 from jsonb_array_elements(coalesce(p_doc->'lines', '[]')) y where y->>'key' = x->>'key')) then
      raise exception 'سطر أُرسل للمطبخ — لا يُحذف'; end if;
    if tb is not null and tb is distinct from o.table_id and exists(select 1 from public.pos_orders where table_id = tb and status = 'open') then raise exception 'على الطاولة طلب مفتوح'; end if;
    update public.pos_orders set lines = public.pos_order_clean(p_company, p_doc->'lines', o.lines), table_id = tb, kind = case when tb is null then 'takeaway' else 'dine_in' end,
      guests = nullif(p_doc->>'guests', '')::int, party_id = nullif(p_doc->>'party', '')::uuid where id = oid;
  end if;
  return oid;
end $$;

-- the lines not sent yet → one kitchen ticket
create or replace function public.pos_order_send(p_order uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.pos_orders; nl jsonb; tid uuid; lbl text;
begin
  select * into o from public.pos_orders where id = p_order for update;
  if not found then raise exception 'الطلب غير موجود'; end if;
  perform public.require_fin(o.company_id, 'sales');
  if o.status <> 'open' then raise exception 'الطلب ليس مفتوحا'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('name', i.name, 'name_en', i.name_en, 'qty', (x->>'qty')::numeric - coalesce((x->>'sent_qty')::numeric, 0), 'mods', (select coalesce(jsonb_agg(m->>'name'), '[]') from jsonb_array_elements(x->'mods') m), 'note', x->>'note')), '[]')
    into nl from jsonb_array_elements(o.lines) x join public.items i on i.id = (x->>'item')::uuid
   where (x->>'qty')::numeric > coalesce((x->>'sent_qty')::numeric, 0);
  if jsonb_array_length(nl) = 0 then raise exception 'لا جديد يُرسل للمطبخ'; end if;
  lbl := coalesce((select name from public.pos_tables where id = o.table_id), 'سفري') || ' · ' || o.no;
  insert into public.kitchen_tickets(company_id, order_id, label, lines) values (o.company_id, o.id, lbl, nl) returning id into tid;
  update public.pos_orders set lines = (select jsonb_agg(x || jsonb_build_object('sent_at', coalesce(x->>'sent_at', now()::text), 'sent_qty', (x->>'qty')::numeric)) from jsonb_array_elements(lines) x) where id = o.id;
  return tid;
end $$;

create or replace function public.kitchen_bump(p_ticket uuid, p_status text) returns void
language plpgsql security definer set search_path = public as $$
declare k public.kitchen_tickets;
begin
  select * into k from public.kitchen_tickets where id = p_ticket for update;
  if not found then raise exception 'غير موجود'; end if;
  perform public.require_fin(k.company_id, 'sales');
  if p_status not in ('preparing','ready','served') then raise exception 'حالة غير صالحة'; end if;
  update public.kitchen_tickets set status = p_status, ready_at = case when p_status = 'ready' then now() else ready_at end, served_at = case when p_status = 'served' then now() else served_at end where id = p_ticket;
end $$;

-- pay: the order becomes a till sale on the cashier's open shift (discount limits, promotions, coupons and payments as in pos_sale)
create or replace function public.pos_order_pay(p_order uuid, p_shift uuid, p_cash numeric, p_card numeric, p_extra jsonb default '{}') returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.pos_orders; lines jsonb := '[]'; x jsonb; m jsonb; it public.items; base numeric; add numeric; disc numeric := coalesce((p_extra->>'disc')::numeric, 0); iid uuid; pty uuid;
begin
  select * into o from public.pos_orders where id = p_order for update;
  if not found then raise exception 'الطلب غير موجود'; end if;
  perform public.require_fin(o.company_id, 'sales');
  if o.status <> 'open' then raise exception 'الطلب ليس مفتوحا'; end if;
  if jsonb_array_length(o.lines) = 0 then raise exception 'الطلب فارغ'; end if;
  if disc < 0 or disc > 100 then raise exception 'نسبة الخصم بين 0 و 100'; end if;
  if disc > (select pos_max_disc from public.companies where id = o.company_id) and not public.has_role(o.company_id, array['owner','admin','finance']) then
    raise exception 'أعلى خصم مسموح %', (select pos_max_disc from public.companies where id = o.company_id) || '%'; end if;
  for x in select * from jsonb_array_elements(o.lines) loop
    select * into it from public.items where id = (x->>'item')::uuid;
    add := 0;
    for m in select * from jsonb_array_elements(coalesce(x->'mods', '[]')) loop
      if nullif(m->>'item', '') is not null and coalesce((m->>'price')::numeric, 0) > 0 then
        lines := lines || jsonb_build_array(jsonb_build_object('item', m->>'item', 'qty', x->'qty', 'price', round((m->>'price')::numeric * (1 - disc / 100), 2)));
      else add := add + coalesce((m->>'price')::numeric, 0); end if;
    end loop;
    base := it.sale_price + add;
    lines := lines || jsonb_build_array(jsonb_build_object('item', it.id, 'qty', x->'qty', 'price', round(base * (1 - disc / 100), 2)));
  end loop;
  pty := coalesce(o.party_id, nullif(p_extra->>'party', '')::uuid,
    (select id from public.parties where company_id = o.company_id and kind = 'customer' and name = 'عميل نقدي' limit 1));
  if pty is null then
    insert into public.parties(company_id, kind, name) values (o.company_id, 'customer', 'عميل نقدي') returning id into pty;
  end if;
  iid := public.pos_sale(o.company_id, p_shift, jsonb_build_object('party', pty, 'coupon', p_extra->>'coupon', 'lines', lines), p_cash, p_card, null);
  update public.pos_orders set status = 'paid', invoice_id = iid, closed_at = now() where id = o.id;
  update public.kitchen_tickets set status = 'served', served_at = coalesce(served_at, now()) where order_id = o.id and status <> 'served';
  return iid;
end $$;

create or replace function public.pos_order_cancel(p_order uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare o public.pos_orders;
begin
  select * into o from public.pos_orders where id = p_order for update;
  if not found then raise exception 'الطلب غير موجود'; end if;
  perform public.require_fin(o.company_id, 'sales');
  if o.status <> 'open' then raise exception 'الطلب ليس مفتوحا'; end if;
  -- food already sent to the kitchen is cancelled by a manager only, with a reason
  if exists(select 1 from jsonb_array_elements(o.lines) x where x->>'sent_at' is not null) and not public.has_role(o.company_id, array['owner','admin','finance']) then
    raise exception 'طلب أُرسل للمطبخ — يلغيه المدير'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب الإلغاء'; end if;
  update public.pos_orders set status = 'cancelled', cancel_reason = btrim(p_reason), closed_at = now() where id = o.id;
  delete from public.kitchen_tickets where order_id = o.id and status = 'new';
end $$;

revoke all on function public.pos_order_clean(uuid, jsonb, jsonb) from public, anon, authenticated;
revoke all on function public.pos_order_save(uuid, jsonb), public.pos_order_send(uuid), public.kitchen_bump(uuid, text), public.pos_order_pay(uuid, uuid, numeric, numeric, jsonb),
  public.pos_order_cancel(uuid, text) from public, anon;
grant execute on function public.pos_order_save(uuid, jsonb), public.pos_order_send(uuid), public.kitchen_bump(uuid, text), public.pos_order_pay(uuid, uuid, numeric, numeric, jsonb),
  public.pos_order_cancel(uuid, text) to authenticated;
notify pgrst, 'reload schema';
