-- 0189 — free gaps (batch 3 of 5, 2026-12-03): warehouse bins and pick / pack lists.
--  Bins («مواقع التخزين»): shelves or rows inside a warehouse (A-01-02…). Where an item sits is a separate location ledger
--  (bin_moves) that never touches the stock value or quantity: put away (unplaced → bin), move between bins, and picking (bin → out).
--  What is in the warehouse but not placed in any bin shows as «غير مخزّن في موقع».
--  Pick lists («قوائم التجهيز», PK-NNNN): from an open sales order (what is not delivered yet) or by hand, each line with the bin that
--  holds most of the item; the storekeeper confirms what was picked (bin_moves out), then packs (boxes, weight) and marks it done.
--  Delivery and invoicing stay as they are (the delivery note / invoice moves the stock); the list is the warehouse's work order.

create table if not exists public.stock_bins (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  warehouse_id uuid not null references public.warehouses(id) on delete cascade,
  code text not null check (code ~ '^[A-Za-z0-9][A-Za-z0-9._/-]{0,29}$'),
  name text check (name is null or length(name) <= 80),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (warehouse_id, code)
);
create index if not exists stock_bins_company_id_fk on public.stock_bins(company_id);
create table if not exists public.bin_moves (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  warehouse_id uuid not null references public.warehouses(id) on delete cascade,
  item_id uuid not null references public.items(id) on delete cascade,
  from_bin uuid references public.stock_bins(id) on delete cascade,
  to_bin uuid references public.stock_bins(id) on delete cascade,
  qty numeric(14,3) not null check (qty > 0),
  kind text not null check (kind in ('put','move','pick','adjust')),
  pick_id uuid, note text check (note is null or length(note) <= 200),
  by_user uuid default auth.uid(), at timestamptz not null default now(),
  check (from_bin is not null or to_bin is not null), check (from_bin is distinct from to_bin)
);
create index if not exists bin_moves_item on public.bin_moves(warehouse_id, item_id);
create index if not exists bin_moves_company_id_fk on public.bin_moves(company_id);
create index if not exists bin_moves_item_id_fk on public.bin_moves(item_id);
create index if not exists bin_moves_from_bin_fk on public.bin_moves(from_bin);
create index if not exists bin_moves_to_bin_fk on public.bin_moves(to_bin);
create trigger bin_moves_immutable before update or delete on public.bin_moves for each row execute function public.block_change();

create table if not exists public.pick_lists (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  warehouse_id uuid not null references public.warehouses(id),
  order_id uuid references public.sales_orders(id) on delete set null,
  party_id uuid references public.parties(id) on delete set null,
  status text not null default 'open' check (status in ('open','picked','packed','done','cancelled')),
  assigned_to uuid references public.employees(id) on delete set null,
  boxes int check (boxes is null or boxes between 1 and 9999), weight_kg numeric(10,2) check (weight_kg is null or weight_kg >= 0),
  note text check (note is null or length(note) <= 500),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), picked_at timestamptz, packed_at timestamptz, done_at timestamptz,
  unique (company_id, no)
);
create index if not exists pick_lists_company_id_fk on public.pick_lists(company_id, status);
create index if not exists pick_lists_warehouse_id_fk on public.pick_lists(warehouse_id);
create index if not exists pick_lists_order_id_fk on public.pick_lists(order_id);
create index if not exists pick_lists_party_id_fk on public.pick_lists(party_id);
create index if not exists pick_lists_assigned_to_fk on public.pick_lists(assigned_to);
create table if not exists public.pick_lines (
  id bigint generated always as identity primary key,
  pick_id uuid not null references public.pick_lists(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  item_id uuid not null references public.items(id),
  qty numeric(14,3) not null check (qty > 0),
  bin_id uuid references public.stock_bins(id) on delete set null,
  picked numeric(14,3) not null default 0 check (picked >= 0)
);
create index if not exists pick_lines_pick on public.pick_lines(pick_id);
create index if not exists pick_lines_company_id_fk on public.pick_lines(company_id);
create index if not exists pick_lines_item_id_fk on public.pick_lines(item_id);
create index if not exists pick_lines_bin_id_fk on public.pick_lines(bin_id);

alter table public.stock_bins enable row level security;
alter table public.bin_moves enable row level security;
alter table public.pick_lists enable row level security;
alter table public.pick_lines enable row level security;
drop policy if exists bins_read on public.stock_bins;
create policy bins_read on public.stock_bins for select using (public.fin_can(company_id, 'stock') or public.fin_can(company_id, 'sales'));
drop policy if exists bins_write on public.stock_bins;
create policy bins_write on public.stock_bins for all using (public.fin_can(company_id, 'stock'))
  with check (public.fin_can(company_id, 'stock') and exists(select 1 from public.warehouses w where w.id = warehouse_id and w.company_id = stock_bins.company_id));
drop policy if exists binm_read on public.bin_moves;
create policy binm_read on public.bin_moves for select using (public.fin_can(company_id, 'stock'));
drop policy if exists pick_read on public.pick_lists;
create policy pick_read on public.pick_lists for select using (public.fin_can(company_id, 'stock') or public.fin_can(company_id, 'sales'));
drop policy if exists pickl_read on public.pick_lines;
create policy pickl_read on public.pick_lines for select using (public.fin_can(company_id, 'stock') or public.fin_can(company_id, 'sales'));
revoke all on public.stock_bins, public.bin_moves, public.pick_lists, public.pick_lines from anon;
revoke insert, update, delete on public.bin_moves, public.pick_lists, public.pick_lines from authenticated;
grant select, insert, update, delete on public.stock_bins to authenticated;
grant select on public.bin_moves, public.pick_lists, public.pick_lines to authenticated;

-- what one bin holds of one item (internal)
create or replace function public.bin_qty(p_bin uuid, p_item uuid) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sum(case when to_bin = p_bin then qty else 0 end) - sum(case when from_bin = p_bin then qty else 0 end), 0) from public.bin_moves where item_id = p_item and (to_bin = p_bin or from_bin = p_bin)
$$;
-- what a warehouse holds per item and bin, plus what is not placed in any bin
create or replace function public.bin_stock(p_company uuid, p_wh uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.fin_can(p_company, 'stock') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.warehouses where id = p_wh and company_id = p_company) or not public.branch_ok(p_company, (select branch_id from public.warehouses where id = p_wh)) then raise exception 'المستودع غير موجود'; end if;
  return coalesce((
    with placed as (
      select m.item_id, b.id bin_id, b.code, sum(case when m.to_bin = b.id then m.qty else -m.qty end) q
        from public.bin_moves m join public.stock_bins b on b.id in (m.to_bin, m.from_bin) where m.warehouse_id = p_wh group by 1, 2, 3 having sum(case when m.to_bin = b.id then m.qty else -m.qty end) <> 0),
    onhand as (select item_id, sum(qty) q from public.stock_moves where warehouse_id = p_wh group by 1 having sum(qty) <> 0),
    items as (select item_id from onhand union select item_id from placed)
    select jsonb_agg(jsonb_build_object('item', i.id, 'code', i.code, 'name', i.name, 'on_hand', coalesce(o.q, 0),
             'bins', coalesce((select jsonb_agg(jsonb_build_object('bin', p.bin_id, 'code', p.code, 'qty', p.q) order by p.code) from placed p where p.item_id = i.id), '[]'),
             'unplaced', coalesce(o.q, 0) - coalesce((select sum(p.q) from placed p where p.item_id = i.id), 0)) order by i.code)
      from items x join public.items i on i.id = x.item_id left join onhand o on o.item_id = x.item_id), '[]');
end $$;
-- put away / move / take out by hand (adjust): from_bin null = from the unplaced stock, to_bin null = out of the bins
create or replace function public.bin_move(p_company uuid, p_wh uuid, p_item uuid, p_from uuid, p_to uuid, p_qty numeric, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare onh numeric; placed numeric;
begin
  if not public.fin_can(p_company, 'stock') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.warehouses where id = p_wh and company_id = p_company) then raise exception 'المستودع غير موجود'; end if;
  if not exists(select 1 from public.items where id = p_item and company_id = p_company and type = 'stock') then raise exception 'اختر صنفا مخزنيا'; end if;
  if coalesce(p_qty, 0) <= 0 then raise exception 'الكمية يجب أن تكون أكبر من صفر'; end if;
  if p_from is null and p_to is null or p_from = p_to then raise exception 'اختر موقعا مختلفا'; end if;
  if (p_from is not null and not exists(select 1 from public.stock_bins where id = p_from and warehouse_id = p_wh))
     or (p_to is not null and not exists(select 1 from public.stock_bins where id = p_to and warehouse_id = p_wh and active)) then raise exception 'الموقع ليس في هذا المستودع'; end if;
  if p_from is not null then
    if public.bin_qty(p_from, p_item) < p_qty then raise exception 'الكمية في الموقع لا تكفي (المتاح %)', public.bin_qty(p_from, p_item); end if;
  else
    select coalesce(sum(qty), 0) into onh from public.stock_moves where warehouse_id = p_wh and item_id = p_item;
    select coalesce(sum(case when to_bin is not null then qty else 0 end) - sum(case when from_bin is not null then qty else 0 end), 0) into placed from public.bin_moves where warehouse_id = p_wh and item_id = p_item;
    if onh - placed < p_qty then raise exception 'الكمية غير المخزّنة في موقع لا تكفي (المتاح %)', greatest(onh - placed, 0); end if;
  end if;
  insert into public.bin_moves(company_id, warehouse_id, item_id, from_bin, to_bin, qty, kind, note)
  values (p_company, p_wh, p_item, p_from, p_to, p_qty, case when p_from is null then 'put' when p_to is null then 'adjust' else 'move' end, nullif(btrim(coalesce(p_note, '')), ''));
end $$;
-- the bin to pick an item from: the one holding most of it
create or replace function public.bin_best(p_wh uuid, p_item uuid) returns uuid language sql stable security definer set search_path = public as $$
  select b.id from public.stock_bins b where b.warehouse_id = p_wh and public.bin_qty(b.id, p_item) > 0 order by public.bin_qty(b.id, p_item) desc, b.code limit 1
$$;
-- a pick list from an open sales order (what is not delivered yet), or from given lines [{item, qty}]
create or replace function public.pick_create(p_company uuid, p_order uuid, p_wh uuid, p_lines jsonb default null, p_assigned uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.sales_orders; wh uuid; pid uuid; l jsonb; n int := 0;
begin
  if not (public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'sales')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_order is not null then
    select * into o from public.sales_orders where id = p_order and company_id = p_company and kind = 'order';
    if not found then raise exception 'أمر البيع غير موجود'; end if;
    if o.status <> 'open' then raise exception 'أمر البيع ليس مفتوحا'; end if;
  end if;
  wh := coalesce(p_wh, o.warehouse_id, public.wh_default(p_company));
  if not exists(select 1 from public.warehouses where id = wh and company_id = p_company) then raise exception 'المستودع غير موجود'; end if;
  if p_assigned is not null and not exists(select 1 from public.employees where id = p_assigned and company_id = p_company) then raise exception 'الموظف غير موجود'; end if;
  insert into public.pick_lists(company_id, no, warehouse_id, order_id, party_id, assigned_to)
  values (p_company, public.next_doc_no(p_company, 'PK'), wh, p_order, o.party_id, p_assigned) returning id into pid;
  if p_order is not null then
    insert into public.pick_lines(pick_id, company_id, item_id, qty, bin_id)
    select pid, p_company, l.item_id, sum(l.qty - l.delivered), public.bin_best(wh, l.item_id) from public.sales_order_lines l join public.items i on i.id = l.item_id
     where l.order_id = p_order and i.type = 'stock' and l.qty > l.delivered group by l.item_id;
    get diagnostics n = row_count;
  else
    for l in select * from jsonb_array_elements(coalesce(p_lines, '[]')) loop
      if coalesce((l->>'qty')::numeric, 0) <= 0 then continue; end if;
      if not exists(select 1 from public.items where id = (l->>'item')::uuid and company_id = p_company and type = 'stock') then raise exception 'اختر صنفا مخزنيا'; end if;
      insert into public.pick_lines(pick_id, company_id, item_id, qty, bin_id) values (pid, p_company, (l->>'item')::uuid, (l->>'qty')::numeric, public.bin_best(wh, (l->>'item')::uuid));
      n := n + 1;
    end loop;
  end if;
  if n = 0 then raise exception 'لا أصناف مخزنية بانتظار التجهيز'; end if;
  return pid;
end $$;
-- the storekeeper confirms what was picked: [{line, picked, bin}] → bin_moves out of each bin (a line taken from no bin = from the unplaced stock)
create or replace function public.pick_confirm(p_pick uuid, p_lines jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare p public.pick_lists; l jsonb; ln public.pick_lines; q numeric; b uuid;
begin
  select * into p from public.pick_lists where id = p_pick;
  if not found or not public.fin_can(p.company_id, 'stock') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p.status <> 'open' then raise exception 'القائمة ليست مفتوحة'; end if;
  for l in select * from jsonb_array_elements(coalesce(p_lines, '[]')) loop
    select * into ln from public.pick_lines where id = (l->>'line')::bigint and pick_id = p_pick;
    if not found then raise exception 'سطر غير موجود'; end if;
    q := coalesce((l->>'picked')::numeric, 0); b := coalesce(nullif(l->>'bin', '')::uuid, ln.bin_id);
    if q < 0 or q > ln.qty then raise exception 'الكمية المجهّزة بين صفر والمطلوب'; end if;
    if b is not null and not exists(select 1 from public.stock_bins where id = b and warehouse_id = p.warehouse_id) then raise exception 'الموقع ليس في هذا المستودع'; end if;
    if q > 0 and b is not null then
      if public.bin_qty(b, ln.item_id) < q then raise exception 'الكمية في الموقع % لا تكفي', (select code from public.stock_bins where id = b); end if;
      insert into public.bin_moves(company_id, warehouse_id, item_id, from_bin, to_bin, qty, kind, pick_id) values (p.company_id, p.warehouse_id, ln.item_id, b, null, q, 'pick', p_pick);
    end if;
    update public.pick_lines set picked = q, bin_id = b where id = ln.id;
  end loop;
  if not exists(select 1 from public.pick_lines where pick_id = p_pick and picked > 0) then raise exception 'لم يُجهّز شيء'; end if;
  update public.pick_lists set status = 'picked', picked_at = now() where id = p_pick;
end $$;
create or replace function public.pick_pack(p_pick uuid, p_boxes int, p_weight numeric, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare p public.pick_lists;
begin
  select * into p from public.pick_lists where id = p_pick;
  if not found or not public.fin_can(p.company_id, 'stock') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p.status <> 'picked' then raise exception 'جهّز الأصناف أولا'; end if;
  if coalesce(p_boxes, 0) < 1 then raise exception 'عدد الصناديق'; end if;
  update public.pick_lists set status = 'packed', boxes = p_boxes, weight_kg = p_weight, note = coalesce(nullif(btrim(coalesce(p_note, '')), ''), note), packed_at = now() where id = p_pick;
end $$;
create or replace function public.pick_status(p_pick uuid, p_status text) returns void
language plpgsql security definer set search_path = public as $$
declare p public.pick_lists;
begin
  select * into p from public.pick_lists where id = p_pick;
  if not found or not public.fin_can(p.company_id, 'stock') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_status = 'done' and p.status <> 'packed' then raise exception 'غلّف الطلب أولا'; end if;
  if p_status = 'cancelled' and p.status not in ('open') then raise exception 'تُلغى القائمة قبل التجهيز فقط'; end if;
  if p_status not in ('done','cancelled') then raise exception 'حالة غير صحيحة'; end if;
  update public.pick_lists set status = p_status, done_at = case when p_status = 'done' then now() end where id = p_pick;
end $$;

revoke all on function public.bin_qty(uuid, uuid), public.bin_best(uuid, uuid) from public, anon, authenticated;
revoke all on function public.bin_stock(uuid, uuid), public.bin_move(uuid, uuid, uuid, uuid, uuid, numeric, text), public.pick_create(uuid, uuid, uuid, jsonb, uuid),
  public.pick_confirm(uuid, jsonb), public.pick_pack(uuid, int, numeric, text), public.pick_status(uuid, text) from public, anon;
grant execute on function public.bin_stock(uuid, uuid), public.bin_move(uuid, uuid, uuid, uuid, uuid, numeric, text), public.pick_create(uuid, uuid, uuid, jsonb, uuid),
  public.pick_confirm(uuid, jsonb), public.pick_pack(uuid, int, numeric, text), public.pick_status(uuid, text) to authenticated;
notify pgrst, 'reload schema';
