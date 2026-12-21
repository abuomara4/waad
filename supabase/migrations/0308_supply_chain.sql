-- 0308: supply chain — the consultant's «ناقصة» list (2026-12-21, batch b6), and the trail of who was let into a confidential legal file.
-- Nothing here states a law, a customs rate or a bank's layout: every limit is a company setting, and Waad claims no link with any authority.
-- What it does:
--   1. Cost of stock per item: the company-wide weighted average (as before, and the default), an average per warehouse, first in first out,
--      or a standard cost. One function gives the cost of everything that leaves (stock_cost_out), so the stock and account 1300 always agree.
--   2. Every batch that moves is written down (stock_batch_moves): where it came from, who bought it, what it went into. Quality holds stop
--      the quantity from leaving. Recalls list the customers and the quantities.
--   3. Transfers in two steps (shipped, then received with its differences), blind counts with a second person who posts.
--   4. Purchase orders in foreign currency, the supplier's bill at its own price and VAT with a tolerance, price variances, completion
--      certificates for services, purchase requests from the item list, letters of credit followed with their order and shipment.
--   5. Manufacturing: planned → confirmed → in progress → done → closed, expiry-tracked components, the finished batch and its expiry,
--      check points inside the routing, time per employee with its real cost, a schedule per work centre, the expected cost through all levels.
--   6. Breakdown orders with downtime and spare parts from stock.
--   7. Planning figures: forecast per item, value and variability classes, ages of stock, turnover.
--   8. Several addresses per customer or supplier with coordinates, used by deliveries.
-- Existing companies keep what they had: the average cost, the one-step transfer, the open count and the fixed production cost stay the
-- defaults; each new way is a setting. No posted entry is changed.

create or replace function public.b6_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i] in src) = 0 then raise exception '0308: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    src := replace(src, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.b6_patch(regprocedure, text[]) from public, anon, authenticated;

-- ================= 0. the settings of the supply chain =================
create table public.supply_settings (
  company_id uuid primary key references public.companies(id) on delete cascade,
  cost_method text not null default 'avg' check (cost_method in ('avg','wh','fifo','std')),   -- for new items; each item keeps its own
  transfer_two_step boolean not null default false,
  count_blind boolean not null default false,
  block_expired boolean not null default false,
  qc_auto_hold boolean not null default false,
  service_cert boolean not null default false,
  price_tol_pct numeric(5,2) not null default 0 check (price_tol_pct between 0 and 100),
  price_tol_amt numeric(12,2) not null default 0 check (price_tol_amt >= 0),
  vat_tol numeric(6,2) not null default 1 check (vat_tol between 0 and 100),
  price_var_to text not null default 'stock' check (price_var_to in ('stock','account')),
  labor_basis text not null default 'center' check (labor_basis in ('center','wage')),
  mfg_days int[] not null default '{0,1,2,3,4}',
  abc_a numeric(5,2) not null default 80, abc_b numeric(5,2) not null default 95, xyz_x numeric(6,2) not null default 50, xyz_y numeric(6,2) not null default 100,
  aging_buckets int[] not null default '{30,60,90,180,365}',
  updated_by uuid, updated_at timestamptz not null default now(),
  check (abc_a > 0 and abc_a < abc_b and abc_b <= 100), check (xyz_x > 0 and xyz_x < xyz_y)
);
create or replace function public.supply_cfg(p_company uuid) returns public.supply_settings
language plpgsql stable security definer set search_path = public as $$
declare s public.supply_settings;
begin
  select * into s from public.supply_settings where company_id = p_company;
  if not found then
    s.company_id := p_company; s.cost_method := 'avg'; s.transfer_two_step := false; s.count_blind := false; s.block_expired := false; s.qc_auto_hold := false; s.service_cert := false;
    s.price_tol_pct := 0; s.price_tol_amt := 0; s.vat_tol := 1; s.price_var_to := 'stock'; s.labor_basis := 'center'; s.mfg_days := '{0,1,2,3,4}';
    s.abc_a := 80; s.abc_b := 95; s.xyz_x := 50; s.xyz_y := 100; s.aging_buckets := '{30,60,90,180,365}'; end if;
  return s;
end $$;
create or replace function public.supply_settings_set(p_company uuid, p_doc jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare s public.supply_settings;
begin
  if not public.has_role(p_company, array['owner','admin','finance']) then raise exception 'هذا الإعداد للمالك أو الإدارة أو المالية' using errcode = '42501'; end if;
  insert into public.supply_settings(company_id) values (p_company) on conflict do nothing;
  select * into s from public.supply_settings where company_id = p_company for update;
  if p_doc ? 'aging_buckets' and (jsonb_array_length(p_doc->'aging_buckets') not between 1 and 8
      or array(select x::int from jsonb_array_elements_text(p_doc->'aging_buckets') x) <> array(select distinct x::int from jsonb_array_elements_text(p_doc->'aging_buckets') x where x::int > 0 order by 1)) then
    raise exception 'الشرائح من 1 إلى 8 أرقام تصاعدية بالأيام'; end if;
  if p_doc ? 'mfg_days' and (jsonb_array_length(p_doc->'mfg_days') < 1 or exists(select 1 from jsonb_array_elements_text(p_doc->'mfg_days') x where x::int not between 0 and 6)) then
    raise exception 'اختر يوم عمل واحدا على الأقل'; end if;
  update public.supply_settings set
    cost_method = coalesce(p_doc->>'cost_method', s.cost_method), transfer_two_step = coalesce((p_doc->>'transfer_two_step')::boolean, s.transfer_two_step), count_blind = coalesce((p_doc->>'count_blind')::boolean, s.count_blind),
    block_expired = coalesce((p_doc->>'block_expired')::boolean, s.block_expired), qc_auto_hold = coalesce((p_doc->>'qc_auto_hold')::boolean, s.qc_auto_hold), service_cert = coalesce((p_doc->>'service_cert')::boolean, s.service_cert),
    price_tol_pct = coalesce(nullif(p_doc->>'price_tol_pct', '')::numeric, s.price_tol_pct), price_tol_amt = coalesce(nullif(p_doc->>'price_tol_amt', '')::numeric, s.price_tol_amt), vat_tol = coalesce(nullif(p_doc->>'vat_tol', '')::numeric, s.vat_tol),
    price_var_to = coalesce(p_doc->>'price_var_to', s.price_var_to), labor_basis = coalesce(p_doc->>'labor_basis', s.labor_basis),
    mfg_days = case when p_doc ? 'mfg_days' then array(select distinct x::int from jsonb_array_elements_text(p_doc->'mfg_days') x order by 1) else s.mfg_days end,
    abc_a = coalesce(nullif(p_doc->>'abc_a', '')::numeric, s.abc_a), abc_b = coalesce(nullif(p_doc->>'abc_b', '')::numeric, s.abc_b), xyz_x = coalesce(nullif(p_doc->>'xyz_x', '')::numeric, s.xyz_x), xyz_y = coalesce(nullif(p_doc->>'xyz_y', '')::numeric, s.xyz_y),
    aging_buckets = case when p_doc ? 'aging_buckets' then array(select x::int from jsonb_array_elements_text(p_doc->'aging_buckets') x) else s.aging_buckets end,
    updated_by = (select auth.uid()), updated_at = now()
   where company_id = p_company;
exception when check_violation then raise exception 'قيمة غير صحيحة في الإعدادات: راجع النسب والحدود';
end $$;

-- ================= 1. the cost of stock =================
alter table public.items add column if not exists cost_method text not null default 'avg' check (cost_method in ('avg','wh','fifo','std'));
alter table public.items add column if not exists std_cost numeric(14,4) check (std_cost is null or std_cost > 0);
alter table public.items add column if not exists shelf_days int check (shelf_days is null or shelf_days between 1 and 7300);
alter table public.items add column if not exists qc_hold boolean not null default false;   -- received or produced quantity waits for its inspection
alter table public.stock_moves drop constraint stock_moves_source_check;
alter table public.stock_moves add constraint stock_moves_source_check check (source in ('purchase','sale','adjust','void','return','transfer','count','production','landed','variance','reval'));
do $$ declare c text; begin
  select conname into c from pg_constraint where conrelid = 'public.stock_moves'::regclass and contype = 'c' and pg_get_constraintdef(oid) ~ 'qty <> ';
  execute format('alter table public.stock_moves drop constraint %I', c); end $$;
-- a value without a quantity: landed costs, a price difference on the supplier's bill, a change of cost
alter table public.stock_moves add constraint stock_moves_qty_check check (qty <> 0 or source in ('landed','purchase','void','variance','reval'));

-- first in, first out: what is left of each receipt, per warehouse (kept only for the items that use it)
create table public.stock_layers (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  item_id uuid not null references public.items(id) on delete cascade,
  warehouse_id uuid not null references public.warehouses(id) on delete cascade,
  move_id bigint, source_id uuid, date date not null,
  qty numeric(14,3) not null, value numeric(14,2) not null
);
create index stock_layers_open on public.stock_layers(item_id, warehouse_id, id) where qty > 0;
create index stock_layers_co on public.stock_layers(company_id);
create index stock_layers_wh on public.stock_layers(warehouse_id);
create table public.stock_cost_changes (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  item_id uuid not null references public.items(id) on delete cascade,
  old_method text not null, new_method text not null, old_std numeric(14,4), new_std numeric(14,4),
  qty numeric(14,3) not null, value_before numeric(14,2) not null, value_after numeric(14,2) not null,
  entry_id uuid, reason text, by_user uuid default auth.uid(), by_name text, at timestamptz not null default now()
);
create index stock_cost_changes_co on public.stock_cost_changes(company_id, at desc);
create index stock_cost_changes_item on public.stock_cost_changes(item_id);

-- one stock posting at a time in a company, always taken before a warehouse's own lock: two people cannot both take the same cost or quantity
create or replace function public.stock_lock(p_company uuid) returns void
language sql security definer set search_path = public as $$ select pg_advisory_xact_lock(hashtext('stockc:' || p_company::text)) $$;

create or replace function public.supply_accounts(p_company uuid) returns void
language sql security definer set search_path = public as $$
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header) values
    (p_company, '5140', 'هالك ومرفوضات الجودة', 'Scrap and quality rejects', 'exp', '5000', false),
    (p_company, '5180', 'فروقات أسعار الشراء والتكلفة المعيارية', 'Purchase price and standard cost variances', 'exp', '5000', false),
    (p_company, '5190', 'تكاليف تصنيع محمّلة', 'Manufacturing costs absorbed', 'exp', '5000', false),
    (p_company, '5245', 'صيانة المعدات والآلات', 'Equipment maintenance', 'exp', '5000', false)
  on conflict do nothing
$$;

-- the cost of p_qty leaving p_wh, by the item's own method. VOLATILE on purpose: the figures are read after the lock is taken
create or replace function public.stock_cost_out(p_item uuid, p_wh uuid, p_qty numeric) returns numeric
language plpgsql volatile security definer set search_path = public as $$
declare it public.items; q numeric; v numeric; r record; lft numeric := p_qty; res numeric := 0; take numeric;
begin
  select * into it from public.items where id = p_item;
  perform public.stock_lock(it.company_id);
  if it.cost_method = 'fifo' then
    for r in select * from public.stock_layers where item_id = p_item and warehouse_id = p_wh and qty > 0 order by id loop
      exit when lft <= 0;
      take := least(r.qty, lft);
      res := res + case when take = r.qty then r.value else round(r.value * take / r.qty, 2) end; lft := lft - take;
    end loop;
    return res;   -- more than the layers hold is refused by sm_before
  end if;
  if it.cost_method = 'wh' then select coalesce(sum(qty), 0), coalesce(sum(value), 0) into q, v from public.stock_moves where item_id = p_item and warehouse_id = p_wh;
  else select coalesce(sum(qty), 0), coalesce(sum(value), 0) into q, v from public.stock_moves where item_id = p_item; end if;
  if q = p_qty then return v; end if;
  if it.cost_method = 'std' then return v - round((q - p_qty) * it.std_cost, 2); end if;   -- what stays is exactly at the standard cost
  return case when q > 0 then round((v / q) * p_qty, 2) else 0 end;
end $$;
-- the cost of one unit there now (a surplus found, a quantity without its own cost)
create or replace function public.stock_unit_cost(p_item uuid, p_wh uuid) returns numeric
language plpgsql volatile security definer set search_path = public as $$
declare it public.items; q numeric; v numeric;
begin
  select * into it from public.items where id = p_item;
  if it.cost_method = 'std' then return it.std_cost; end if;
  if it.cost_method in ('wh','fifo') then
    select coalesce(sum(qty), 0), coalesce(sum(value), 0) into q, v from public.stock_moves where item_id = p_item and warehouse_id = p_wh;
    if q > 0 then return v / q; end if; end if;
  return (public.stock_state(p_item)).avg_cost;
end $$;
-- a value added to stock without a quantity: on the company's average as before; per warehouse and FIFO, spread over the warehouses that hold the item
create or replace function public.stock_value_add(p_company uuid, p_item uuid, p_value numeric, p_date date, p_source text, p_source_id uuid, p_note text, p_wh uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare it public.items; r record; tot numeric; n int; i int := 0; lft numeric := p_value; s numeric;
begin
  if coalesce(p_value, 0) = 0 then return; end if;
  select * into it from public.items where id = p_item;
  if it.cost_method in ('wh','fifo') then
    select sum(q), count(*) into tot, n from (select sum(qty) q from public.stock_moves where item_id = p_item group by warehouse_id having sum(qty) > 0) x;
    if coalesce(n, 0) > 0 then
      for r in select warehouse_id w, sum(qty) q from public.stock_moves where item_id = p_item group by warehouse_id having sum(qty) > 0 order by sum(qty), warehouse_id loop
        i := i + 1; s := case when i = n then lft else round(p_value * r.q / tot, 2) end; lft := lft - s;
        if s <> 0 then insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note) values (p_company, p_item, r.w, p_date, 0, s, p_source, p_source_id, p_note); end if;
      end loop;
      return;
    end if;
  end if;
  insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note) values (p_company, p_item, p_wh, p_date, 0, p_value, p_source, p_source_id, p_note);
end $$;

-- after each move: FIFO layers, and the difference to the standard cost
create or replace function public.sm_cost() returns trigger
language plpgsql security definer set search_path = public as $$
declare it public.items; r record; lft numeric; take numeric; tv numeric; got numeric := 0; d numeric; lid bigint; q numeric; v numeric; sid uuid;
begin
  select * into it from public.items where id = new.item_id;
  if it.cost_method = 'fifo' then
    if new.qty > 0 then
      insert into public.stock_layers(company_id, item_id, warehouse_id, move_id, source_id, date, qty, value) values (new.company_id, new.item_id, new.warehouse_id, new.id, new.source_id, new.date, new.qty, new.value);
      return null;
    end if;
    if new.qty < 0 then
      lft := -new.qty;
      -- goods sent back or cancelled leave the receipt they came in with; everything else leaves the oldest first
      for r in select * from public.stock_layers where item_id = new.item_id and warehouse_id = new.warehouse_id and qty > 0
                order by (new.source in ('void','transfer') and source_id is not distinct from new.source_id) desc, id for update loop
        exit when lft <= 0;
        take := least(r.qty, lft); tv := case when take = r.qty then r.value else round(r.value * take / r.qty, 2) end;
        update public.stock_layers set qty = qty - take, value = value - tv where id = r.id;
        lft := lft - take; got := got + tv;
      end loop;
      d := got + new.value;   -- the move left with another value (a return at the price of its bill): the rest stays on what remains
    else d := new.value; end if;
    if d <> 0 then
      select id into lid from public.stock_layers where item_id = new.item_id and qty > 0 order by (warehouse_id = new.warehouse_id) desc, id desc limit 1;
      if lid is not null then update public.stock_layers set value = value + d where id = lid; end if;
    end if;
  elsif it.cost_method = 'std' and new.source not in ('variance','reval','transfer') then
    select coalesce(sum(qty), 0), coalesce(sum(value), 0) into q, v from public.stock_moves where item_id = new.item_id;
    d := round(q * it.std_cost, 2) - v;
    if d <> 0 then
      sid := gen_random_uuid();
      insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note) values (new.company_id, new.item_id, new.warehouse_id, new.date, 0, d, 'variance', sid, 'فرق عن التكلفة المعيارية');
      perform public.supply_accounts(new.company_id);
      perform public.post_journal(new.company_id, new.date, 'فرق عن التكلفة المعيارية — ' || it.name, 'stock', sid,
        case when d > 0 then jsonb_build_array(jsonb_build_object('a','1300','d',d), jsonb_build_object('a','5180','c',d)) else jsonb_build_array(jsonb_build_object('a','5180','d',-d), jsonb_build_object('a','1300','c',-d)) end);
    end if;
  end if;
  return null;
end $$;
create trigger sm_cost after insert on public.stock_moves for each row execute function public.sm_cost();

-- the method and the standard cost change only through cost_method_set (it revalues what is on hand)
create or replace function public.item_cost_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare m text;
begin
  if tg_op = 'INSERT' then
    m := (public.supply_cfg(new.company_id)).cost_method;
    if new.type <> 'stock' then m := 'avg'; end if;
    if m = 'std' then new.std_cost := coalesce(new.std_cost, nullif(new.purchase_price, 0)); if new.std_cost is null then m := 'avg'; end if; end if;
    new.cost_method := m; return new;
  end if;
  if (new.cost_method, new.std_cost) is distinct from (old.cost_method, old.std_cost) and coalesce(current_setting('waad.cost', true), '') <> '1' then
    raise exception 'طريقة التكلفة والتكلفة المعيارية تتغيران من «طريقة التكلفة» حتى يُعاد تقييم الموجود'; end if;
  return new;
end $$;
create trigger item_cost_guard before insert or update on public.items for each row execute function public.item_cost_guard();

create or replace function public.item_cost_apply(p_item uuid, p_method text, p_std numeric, p_reason text) returns numeric
language plpgsql security definer set search_path = public as $$
declare it public.items; st record; r record; n int; i int := 0; lft numeric; t numeric; aid uuid := gen_random_uuid(); d numeric := 0; jid uuid; ns numeric;
begin
  select * into it from public.items where id = p_item for update;
  if it.type <> 'stock' then return 0; end if;
  if p_method = 'std' then ns := coalesce(p_std, it.std_cost); if coalesce(ns, 0) <= 0 then raise exception 'حدد التكلفة المعيارية للصنف «%»', it.name; end if; else ns := it.std_cost; end if;
  if it.cost_method = p_method and it.std_cost is not distinct from ns then return 0; end if;
  select * into st from public.stock_state(p_item);
  perform set_config('waad.cost', '1', true);
  update public.items set cost_method = 'avg' where id = p_item;   -- neutral while the values are moved
  update public.stock_layers set qty = 0, value = 0 where item_id = p_item and qty > 0;
  -- each warehouse at today's average: the total does not change, so no entry
  if p_method in ('wh','fifo') and it.cost_method not in ('wh','fifo') and st.qty > 0 then
    select count(*) into n from (select 1 from public.stock_moves where item_id = p_item group by warehouse_id having sum(qty) <> 0 or sum(value) <> 0) x;
    lft := st.value;
    for r in select warehouse_id w, sum(qty) q, sum(value) v from public.stock_moves where item_id = p_item group by warehouse_id having sum(qty) <> 0 or sum(value) <> 0 order by sum(qty), warehouse_id loop
      i := i + 1; t := case when i = n then lft else round(st.avg_cost * r.q, 2) end; lft := lft - t;
      if t <> r.v then insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note) values (it.company_id, p_item, r.w, current_date, 0, t - r.v, 'reval', aid, 'توزيع المتوسط على المستودعات'); end if;
    end loop;
  end if;
  if p_method = 'std' and st.qty > 0 then
    d := round(st.qty * ns, 2) - st.value;
    if d <> 0 then
      insert into public.stock_moves(company_id, item_id, date, qty, value, source, source_id, note, warehouse_id)
        select it.company_id, p_item, current_date, 0, d, 'reval', aid, 'إعادة تقييم بالتكلفة المعيارية', (select warehouse_id from public.stock_moves where item_id = p_item group by warehouse_id order by sum(qty) desc limit 1);
      perform public.supply_accounts(it.company_id);
      jid := public.post_journal(it.company_id, current_date, 'إعادة تقييم بالتكلفة المعيارية — ' || it.name, 'stock', aid,
        case when d > 0 then jsonb_build_array(jsonb_build_object('a','1300','d',d), jsonb_build_object('a','5180','c',d)) else jsonb_build_array(jsonb_build_object('a','5180','d',-d), jsonb_build_object('a','1300','c',-d)) end);
    end if;
  end if;
  if p_method = 'fifo' then
    insert into public.stock_layers(company_id, item_id, warehouse_id, source_id, date, qty, value)
    select it.company_id, p_item, warehouse_id, aid, current_date, sum(qty), sum(value) from public.stock_moves where item_id = p_item group by warehouse_id having sum(qty) > 0; end if;
  update public.items set cost_method = p_method, std_cost = ns where id = p_item;
  perform set_config('waad.cost', '', true);
  insert into public.stock_cost_changes(company_id, item_id, old_method, new_method, old_std, new_std, qty, value_before, value_after, entry_id, reason, by_name)
  values (it.company_id, p_item, it.cost_method, p_method, it.std_cost, ns, st.qty, st.value, st.value + d, jid, left(p_reason, 500), public.signer_name(it.company_id));
  return d;
end $$;
-- p_items empty = every stock item, and the method becomes the default for new items
create or replace function public.cost_method_set(p_company uuid, p_method text, p_items uuid[], p_std numeric, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare i uuid; n int := 0; tot numeric := 0; skipped text[] := '{}'; it public.items;
begin
  if not public.has_role(p_company, array['owner','admin','finance']) then raise exception 'طريقة التكلفة للمالك أو الإدارة أو المالية' using errcode = '42501'; end if;
  perform public.need_all_branches(p_company);
  if p_method is null or p_method not in ('avg','wh','fifo','std') then raise exception 'طريقة التكلفة غير معروفة'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب التغيير'; end if;
  perform public.stock_lock(p_company);
  if coalesce(cardinality(p_items), 0) = 0 then
    perform public.supply_settings_set(p_company, jsonb_build_object('cost_method', p_method));
    for it in select * from public.items where company_id = p_company and type = 'stock' order by code loop
      if p_method = 'std' and it.std_cost is null then skipped := skipped || it.code; continue; end if;
      tot := tot + public.item_cost_apply(it.id, p_method, null, p_reason); n := n + 1; end loop;
  else
    foreach i in array p_items loop
      if not exists(select 1 from public.items where id = i and company_id = p_company and type = 'stock') then raise exception 'الصنف غير موجود أو ليس مخزنياً'; end if;
      tot := tot + public.item_cost_apply(i, p_method, p_std, p_reason); n := n + 1; end loop;
  end if;
  return jsonb_build_object('items', n, 'revalued', tot, 'skipped', to_jsonb(skipped[1:50]));
end $$;

-- everything that leaves takes its cost from stock_cost_out
select public.b6_patch('public.post_sales_invoice(uuid, jsonb)', array[
  'cst := case when st.qty = q then st.value else round(st.avg_cost * q, 2) end;', 'cst := public.stock_cost_out(it.id, wid, q);',
  'no text; g record; va numeric[];', 'no text; g record; va numeric[]; wid uuid;',
  'pid, 0, 0, 0, p_doc->>''note'') returning id into iid;', 'pid, 0, 0, 0, p_doc->>''note'') returning id, warehouse_id into iid, wid;
  perform public.stock_lock(p_company);']);
select public.b6_patch('public.kit_assemble(uuid, uuid, numeric, uuid, date)', array[
  'v := case when st.qty = cq then st.value else round(cq * st.avg_cost, 2) end;', 'v := public.stock_cost_out(l.item_id, p_wh, cq);',
  'need := p_qty - public.wh_qty(p_item, p_wh);', 'perform public.stock_lock(p_company);
  need := p_qty - public.wh_free(p_item, p_wh);',
  'if public.wh_qty(l.item_id, p_wh) < cq', 'if public.wh_free(l.item_id, p_wh) < cq']);
select public.b6_patch('public.stock_adjust(uuid, uuid, date, numeric, numeric, text, uuid, date, boolean)', array[
  'v := case when p_qty > 0 then round(p_qty * coalesce(p_unit_cost, st.avg_cost), 2)
            when st.qty + p_qty = 0 then -st.value else round(p_qty * st.avg_cost, 2) end;', 'v := case when p_qty > 0 then round(p_qty * coalesce(p_unit_cost, public.stock_unit_cost(p_item, w)), 2) else -public.stock_cost_out(p_item, w, -p_qty) end;',
  'select * into st from public.stock_state(p_item);', 'perform public.stock_lock(p_company);']);
select public.b6_patch('public.stock_issue_project(uuid, jsonb)', array[
  'v := case when st.qty = q then st.value else round(q * st.avg_cost, 2) end;', 'v := public.stock_cost_out(it.id, w, q);',
  'select * into st from public.stock_state(it.id);', '']);
select public.b6_patch('public.cs_rma_part(uuid, jsonb)', array[
  'v := case when st.qty = q then st.value else round(q * st.avg_cost, 2) end;', 'v := public.stock_cost_out(it.id, w, q);', 'select * into st from public.stock_state(it.id);', '']);
select public.b6_patch('public.cs_rma_replace(uuid, jsonb)', array[
  'v := case when st.qty = q then st.value else round(q * st.avg_cost, 2) end;', 'v := public.stock_cost_out(it.id, w, q);', 'select * into st from public.stock_state(it.id);', '']);
select public.b6_patch('public.landed_post(uuid, jsonb)', array[
  'insert into public.stock_moves(company_id, item_id, date, qty, value, source, source_id, note, warehouse_id) values (p_company, x.item_id, d, 0, round(share * coalesce(f, 0), 2), ''landed'', lid, ''تكاليف محمّلة'', wh);',
  'perform public.stock_value_add(p_company, x.item_id, round(share * coalesce(f, 0), 2), d, ''landed'', lid, ''تكاليف محمّلة'', wh);',
  'left_amt := tot;', 'left_amt := tot; perform public.stock_lock(p_company);']);
-- what a warehouse holds is worth its own cost when the item is costed per warehouse
select public.b6_patch('public.stock_levels(uuid)', array[
  'round(sum(m.qty) * (select s.avg_cost from public.stock_state(m.item_id) s), 2)', 'case when (select i.cost_method from public.items i where i.id = m.item_id) in (''wh'',''fifo'') then sum(m.value)::numeric else round(sum(m.qty) * (select s.avg_cost from public.stock_state(m.item_id) s), 2) end']);

-- ================= 2. batches written on every move, quality holds, recalls =================
alter table public.warehouses add column if not exists is_transit boolean not null default false;   -- «في الطريق»: one per company, never picked by hand
create unique index if not exists warehouses_transit on public.warehouses(company_id) where is_transit;
alter table public.production_orders add column if not exists batch text check (length(batch) <= 60), add column if not exists expiry date;
create table public.stock_batch_moves (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  move_id bigint not null, item_id uuid not null references public.items(id) on delete cascade, warehouse_id uuid not null references public.warehouses(id) on delete cascade,
  batch text, expiry date,          -- null batch = the item had no recorded batch for this quantity
  qty numeric(14,3) not null, source text not null, source_id uuid, date date not null
);
create index stock_batch_moves_item on public.stock_batch_moves(item_id, batch, expiry);
create index stock_batch_moves_src on public.stock_batch_moves(source_id, item_id);
create index stock_batch_moves_co on public.stock_batch_moves(company_id, date);
create index stock_batch_moves_wh on public.stock_batch_moves(warehouse_id);
-- what was already recorded: receipts and transfers carried their batch; earlier sales did not (the trace says so)
insert into public.stock_batch_moves(company_id, move_id, item_id, warehouse_id, batch, expiry, qty, source, source_id, date)
select m.company_id, m.id, m.item_id, m.warehouse_id, case when m.qty > 0 then coalesce(m.batch, '') else m.batch end, m.expiry, m.qty, m.source, m.source_id, m.date
  from public.stock_moves m join public.items i on i.id = m.item_id and i.track_expiry where m.qty <> 0 and m.warehouse_id is not null;

create table public.stock_recalls (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null, item_id uuid not null references public.items(id), batches jsonb not null, reason text not null check (length(btrim(reason)) between 3 and 1000),
  message text check (length(message) <= 2000), status text not null default 'open' check (status in ('open','closed')), summary text check (length(summary) <= 2000),
  qty_sold numeric(14,3) not null default 0, qty_held numeric(14,3) not null default 0, unknown_qty numeric(14,3) not null default 0,
  created_by uuid default auth.uid(), created_by_name text, created_at timestamptz not null default now(), closed_by uuid, closed_by_name text, closed_at timestamptz,
  unique (company_id, no)
);
create index stock_recalls_item on public.stock_recalls(item_id);
create table public.stock_recall_lines (
  id uuid primary key default gen_random_uuid(),
  recall_id uuid not null references public.stock_recalls(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade,
  party_id uuid references public.parties(id), invoice_id uuid references public.sales_invoices(id), item_id uuid not null references public.items(id), batch text, expiry date,
  qty numeric(14,3) not null, notified_at timestamptz, notified_by text, channel text check (channel in ('phone','whatsapp','email','visit','letter')),
  qty_recovered numeric(14,3) not null default 0 check (qty_recovered >= 0), note text check (length(note) <= 500)
);
create index stock_recall_lines_r on public.stock_recall_lines(recall_id);
create index stock_recall_lines_co on public.stock_recall_lines(company_id);
create index stock_recall_lines_party on public.stock_recall_lines(party_id);
create index stock_recall_lines_inv on public.stock_recall_lines(invoice_id);
create index stock_recall_lines_item on public.stock_recall_lines(item_id);

-- a hold: a quantity that stays in the warehouse and cannot be issued until someone decides
create table public.stock_holds (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null, item_id uuid not null references public.items(id), warehouse_id uuid not null references public.warehouses(id), batch text, expiry date,
  qty numeric(14,3) not null check (qty > 0), qty_left numeric(14,3) not null check (qty_left >= 0), reason text not null check (length(btrim(reason)) between 3 and 500),
  source text not null check (source in ('manual','auto','qc','recall')), ref_id uuid, inspection_id uuid references public.qc_inspections(id), recall_id uuid references public.stock_recalls(id),
  status text not null default 'open' check (status in ('open','closed')),
  created_by uuid default auth.uid(), created_by_name text, created_at timestamptz not null default now(), closed_at timestamptz, unique (company_id, no)
);
create index stock_holds_open on public.stock_holds(item_id, warehouse_id) where status = 'open';
create index stock_holds_co on public.stock_holds(company_id, status);
create index stock_holds_ref on public.stock_holds(ref_id);
create index stock_holds_insp on public.stock_holds(inspection_id);
create index stock_holds_recall on public.stock_holds(recall_id);
create index stock_holds_wh on public.stock_holds(warehouse_id);
create table public.stock_hold_acts (
  id bigint generated always as identity primary key,
  hold_id uuid not null references public.stock_holds(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade,
  action text not null check (action in ('release','rework','scrap','return','void')), qty numeric(14,3) not null, value numeric(14,2), note text check (length(note) <= 500), ref_id uuid,
  by_user uuid default auth.uid(), by_name text, at timestamptz not null default now()
);
create index stock_hold_acts_h on public.stock_hold_acts(hold_id);
create index stock_hold_acts_co on public.stock_hold_acts(company_id);

-- how much of the item is on hold in a warehouse (the hold being decided right now aside)
create or replace function public.wh_held(p_item uuid, p_wh uuid) returns numeric
language plpgsql volatile security definer set search_path = public as $$
begin return (select coalesce(sum(qty_left), 0) from public.stock_holds where item_id = p_item and warehouse_id = p_wh and status = 'open' and id is distinct from nullif(current_setting('waad.hold', true), '')::uuid); end $$;
create or replace function public.wh_free(p_item uuid, p_wh uuid) returns numeric
language plpgsql volatile security definer set search_path = public as $$
begin return public.wh_qty(p_item, p_wh) - public.wh_held(p_item, p_wh); end $$;

create or replace function public.sm_before() returns trigger
language plpgsql security definer set search_path = public as $$
declare w uuid; b text; x date; nm text; whn text; free numeric; held numeric := 0; old_ numeric := 0; ex boolean; te boolean;
begin
  perform public.stock_lock(new.company_id);   -- always before the warehouse's own lock (0308)
  if new.warehouse_id is null then
    if new.source = 'sale' then select warehouse_id into w from public.sales_invoices where id = new.source_id;
    elsif new.source = 'purchase' then select warehouse_id into w from public.purchase_bills where id = new.source_id;
    elsif new.source = 'return' then
      select coalesce(si.warehouse_id, pb.warehouse_id) into w from public.credit_notes cn
        left join public.sales_invoices si on si.id = cn.doc_id left join public.purchase_bills pb on pb.id = cn.doc_id where cn.id = new.source_id;
    elsif new.source = 'void' then
      select m.warehouse_id, m.batch, m.expiry into w, b, x from public.stock_moves m
       where m.source_id = new.source_id and m.item_id = new.item_id and m.source <> 'void' and sign(m.qty) = -sign(new.qty) order by m.id desc limit 1;
      new.batch := coalesce(new.batch, b); new.expiry := coalesce(new.expiry, x);
    end if;
    new.warehouse_id := coalesce(w, public.wh_cfg(new.company_id), public.wh_default(new.company_id));
  end if;
  if new.qty < 0 then
    perform pg_advisory_xact_lock(hashtext('stock:' || new.warehouse_id::text));   -- the same key as mo_complete (0257)
    free := public.wh_qty(new.item_id, new.warehouse_id);
    -- a count states what is there, a cancelled receipt takes back what came: neither is stopped by a hold
    if new.source not in ('count','void') and not (new.source = 'transfer' and exists(select 1 from public.warehouses where id = new.warehouse_id and is_transit)) then
      held := public.wh_held(new.item_id, new.warehouse_id);
      if new.source in ('sale','production') and (public.supply_cfg(new.company_id)).block_expired and exists(select 1 from public.items where id = new.item_id and track_expiry) then
        select coalesce(sum(greatest(sb.qty - coalesce((select sum(h.qty_left) from public.stock_holds h where h.item_id = sb.item_id and h.warehouse_id = sb.warehouse_id and h.status = 'open' and h.batch is not distinct from sb.batch and h.expiry is not distinct from sb.expiry), 0), 0)), 0)
          into old_ from public.stock_batches sb where sb.item_id = new.item_id and sb.warehouse_id = new.warehouse_id and sb.qty > 0 and sb.expiry < new.date; end if;
    end if;
    if free - held - old_ + new.qty < -0.0005 then
      select name into nm from public.items where id = new.item_id; select name into whn from public.warehouses where id = new.warehouse_id;
      if held + old_ > 0 then raise exception 'المتاح للصرف من «%» في «%» % فقط (المحجوز للجودة %، والمنتهي %)', nm, whn, greatest(free - held - old_, 0), held, old_; end if;
      raise exception 'الكمية المتوفرة من «%» في «%» % فقط', nm, whn, free;
    end if;
  end if;
  return new;
end $$;

create or replace function public.sm_batches() returns trigger
language plpgsql security definer set search_path = public as $$
declare left_q numeric; r record; take numeric; doc uuid; blk boolean; fr numeric;
begin
  if new.qty = 0 or not exists(select 1 from public.items where id = new.item_id and track_expiry) then return null; end if;
  if new.qty > 0 then
    left_q := new.qty;
    -- goods that come back from a sale return to the batches that left with it
    if new.source in ('void','return') and new.batch is null and new.expiry is null then
      doc := case when new.source = 'void' then new.source_id else (select doc_id from public.credit_notes where id = new.source_id) end;
      for r in select b.batch, b.expiry, -sum(b.qty) q from public.stock_batch_moves b
                where b.item_id = new.item_id and b.batch is not null and (b.source_id = doc or b.source_id in (select id from public.credit_notes where doc_id = doc)) and b.source in ('sale','void','return')
                group by b.batch, b.expiry having sum(b.qty) < 0 order by b.expiry desc nulls first loop
        exit when left_q <= 0;
        take := least(r.q, left_q);
        insert into public.stock_batches(company_id, item_id, warehouse_id, batch, expiry, qty) values (new.company_id, new.item_id, new.warehouse_id, r.batch, r.expiry, take)
          on conflict (item_id, warehouse_id, batch, coalesce(expiry, '9999-12-31'::date)) do update set qty = stock_batches.qty + excluded.qty;
        insert into public.stock_batch_moves(company_id, move_id, item_id, warehouse_id, batch, expiry, qty, source, source_id, date) values (new.company_id, new.id, new.item_id, new.warehouse_id, r.batch, r.expiry, take, new.source, new.source_id, new.date);
        left_q := left_q - take;
      end loop;
      if left_q <= 0 then return null; end if;
    end if;
    insert into public.stock_batches(company_id, item_id, warehouse_id, batch, expiry, qty)
    values (new.company_id, new.item_id, new.warehouse_id, coalesce(new.batch, ''), new.expiry, left_q)
    on conflict (item_id, warehouse_id, batch, coalesce(expiry, '9999-12-31'::date)) do update set qty = stock_batches.qty + excluded.qty;
    insert into public.stock_batch_moves(company_id, move_id, item_id, warehouse_id, batch, expiry, qty, source, source_id, date)
    values (new.company_id, new.id, new.item_id, new.warehouse_id, coalesce(new.batch, ''), new.expiry, left_q, new.source, new.source_id, new.date);
  else
    left_q := -new.qty; blk := new.source in ('sale','production') and (public.supply_cfg(new.company_id)).block_expired;
    for r in select * from public.stock_batches where item_id = new.item_id and warehouse_id = new.warehouse_id and qty > 0 and not (blk and expiry is not null and expiry < new.date)
             order by (new.batch is not null and batch = new.batch and expiry is not distinct from coalesce(new.expiry, expiry)) desc, expiry nulls last, id loop
      exit when left_q <= 0;
      fr := r.qty;
      if new.source not in ('count','void') and not (new.source = 'transfer' and exists(select 1 from public.warehouses where id = new.warehouse_id and is_transit)) then
        fr := r.qty - coalesce((select sum(h.qty_left) from public.stock_holds h where h.item_id = r.item_id and h.warehouse_id = r.warehouse_id and h.status = 'open' and h.batch is not distinct from r.batch and h.expiry is not distinct from r.expiry
                                   and h.id is distinct from nullif(current_setting('waad.hold', true), '')::uuid), 0); end if;
      continue when fr <= 0;
      take := least(fr, left_q);
      update public.stock_batches set qty = qty - take where id = r.id;
      insert into public.stock_batch_moves(company_id, move_id, item_id, warehouse_id, batch, expiry, qty, source, source_id, date) values (new.company_id, new.id, new.item_id, new.warehouse_id, r.batch, r.expiry, -take, new.source, new.source_id, new.date);
      left_q := left_q - take;
    end loop;
    if left_q > 0 then   -- stock that was there before the item tracked its batches
      insert into public.stock_batch_moves(company_id, move_id, item_id, warehouse_id, batch, expiry, qty, source, source_id, date) values (new.company_id, new.id, new.item_id, new.warehouse_id, null, null, -left_q, new.source, new.source_id, new.date); end if;
  end if;
  return null;
end $$;

create or replace function public.hold_put(p_company uuid, p_item uuid, p_wh uuid, p_batch text, p_expiry date, p_qty numeric, p_reason text, p_source text, p_ref uuid, p_insp uuid default null, p_recall uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare id_ uuid;
begin
  insert into public.stock_holds(company_id, no, item_id, warehouse_id, batch, expiry, qty, qty_left, reason, source, ref_id, inspection_id, recall_id, created_by_name)
  values (p_company, public.next_doc_no(p_company, 'QH'), p_item, p_wh, p_batch, p_expiry, p_qty, p_qty, left(p_reason, 500), p_source, p_ref, p_insp, p_recall, public.signer_name(p_company)) returning id into id_;
  return id_;
end $$;
-- an item that waits for its inspection is held as it arrives (from a supplier or from production); a cancelled receipt closes its hold
create or replace function public.sm_hold() returns trigger
language plpgsql security definer set search_path = public as $$
declare it public.items; h record;
begin
  if new.source = 'void' and new.qty < 0 then
    for h in select * from public.stock_holds where ref_id = new.source_id and item_id = new.item_id and status = 'open' loop
      insert into public.stock_hold_acts(hold_id, company_id, action, qty, note, by_name) values (h.id, h.company_id, 'void', h.qty_left, 'أُلغي المستند', public.signer_name(h.company_id));
      update public.stock_holds set qty_left = 0, status = 'closed', closed_at = now() where id = h.id; end loop;
    return null;
  end if;
  if new.qty <= 0 or new.source not in ('purchase','production') then return null; end if;
  select * into it from public.items where id = new.item_id;
  if not it.qc_hold or (new.source = 'production' and not exists(select 1 from public.production_orders where id = new.source_id)) then return null; end if;
  perform public.hold_put(new.company_id, new.item_id, new.warehouse_id, case when it.track_expiry then coalesce(new.batch, '') end, case when it.track_expiry then new.expiry end, new.qty, 'بانتظار فحص الجودة', 'auto', new.source_id);
  return null;
end $$;
create trigger sm_hold after insert on public.stock_moves for each row execute function public.sm_hold();

create or replace function public.stock_hold_add(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare it public.items; w uuid := nullif(p_doc->>'warehouse', '')::uuid; q numeric := nullif(p_doc->>'qty', '')::numeric; b text := p_doc->>'batch'; x date := nullif(p_doc->>'expiry', '')::date; insp uuid := nullif(p_doc->>'inspection', '')::uuid; free numeric;
begin
  perform public.require_fin(p_company, 'stock');
  perform public.stock_lock(p_company);
  select * into it from public.items where id = nullif(p_doc->>'item', '')::uuid and company_id = p_company and type = 'stock';
  if not found then raise exception 'الصنف غير موجود أو ليس مخزنياً'; end if;
  w := coalesce(w, public.wh_default(p_company));
  if not exists(select 1 from public.warehouses where id = w and company_id = p_company) or not public.wh_ok(w) then raise exception 'المستودع غير موجود أو موقوف'; end if;
  if coalesce(q, 0) <= 0 then raise exception 'أدخل الكمية'; end if;
  if length(btrim(coalesce(p_doc->>'reason', ''))) < 3 then raise exception 'اكتب سبب الحجز'; end if;
  if insp is not null and not exists(select 1 from public.qc_inspections where id = insp and company_id = p_company) then raise exception 'الفحص غير موجود'; end if;
  if it.track_expiry then
    select qty - coalesce((select sum(h.qty_left) from public.stock_holds h where h.item_id = it.id and h.warehouse_id = w and h.status = 'open' and h.batch is not distinct from sb.batch and h.expiry is not distinct from sb.expiry), 0)
      into free from public.stock_batches sb where sb.item_id = it.id and sb.warehouse_id = w and sb.batch = coalesce(b, '') and sb.expiry is not distinct from x;
    if free is null then raise exception 'اختر الدفعة المحجوزة'; end if;
    b := coalesce(b, '');
  else free := public.wh_free(it.id, w); b := null; x := null; end if;
  if q > free + 0.0005 then raise exception 'المتاح للحجز % فقط', greatest(free, 0); end if;
  return public.hold_put(p_company, it.id, w, b, x, q, btrim(p_doc->>'reason'), case when insp is null then 'manual' else 'qc' end, null, insp);
end $$;
create or replace function public.hold_take(p_hold uuid, p_action text, p_qty numeric, p_note text, p_value numeric, p_ref uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into public.stock_hold_acts(hold_id, company_id, action, qty, value, note, ref_id, by_name) select id, company_id, p_action, p_qty, p_value, left(p_note, 500), p_ref, public.signer_name(company_id) from public.stock_holds where id = p_hold;
  update public.stock_holds set qty_left = qty_left - p_qty, status = case when qty_left - p_qty <= 0.0005 then 'closed' else 'open' end, closed_at = case when qty_left - p_qty <= 0.0005 then now() end where id = p_hold;
end $$;
-- goods on hold while they travel arrive on hold: the hold follows them (or ends with what was lost on the way)
create or replace function public.hold_shift(p_item uuid, p_from uuid, p_to uuid, p_batch text, p_expiry date, p_qty numeric) returns void
language plpgsql security definer set search_path = public as $$
declare h public.stock_holds; t numeric; lft numeric := p_qty; nid uuid;
begin
  for h in select * from public.stock_holds where item_id = p_item and warehouse_id = p_from and status = 'open' and batch is not distinct from p_batch and expiry is not distinct from p_expiry order by created_at for update loop
    exit when lft <= 0;
    t := least(lft, h.qty_left);
    if p_to is not null then
      nid := public.hold_put(h.company_id, h.item_id, p_to, h.batch, h.expiry, t, h.reason, h.source, h.ref_id, h.inspection_id, h.recall_id); end if;
    perform public.hold_take(h.id, 'void', t, case when p_to is null then 'فُقد في الطريق' else 'انتقل مع التحويل' end, null, nid); lft := lft - t;
  end loop;
end $$;
-- the decision on a held quantity: back to stock, back to stock after rework, back to the supplier, or scrapped (its cost leaves the stock)
create or replace function public.stock_hold_decide(p_hold uuid, p_action text, p_qty numeric, p_note text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare h public.stock_holds; q numeric; v numeric; aid uuid := gen_random_uuid(); it public.items; onh numeric;
begin
  select * into h from public.stock_holds where id = p_hold;
  if not found or not public.wh_ok(h.warehouse_id) then raise exception 'الحجز غير موجود'; end if;
  perform public.require_fin(h.company_id, 'stockadj');
  perform public.stock_lock(h.company_id);
  select * into h from public.stock_holds where id = p_hold for update;
  if h.status <> 'open' then raise exception 'سبق البت في هذا الحجز'; end if;
  if p_action not in ('release','rework','scrap','return') then raise exception 'اختر القرار'; end if;
  if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب القرار'; end if;
  q := coalesce(p_qty, h.qty_left);
  if q <= 0 or q > h.qty_left then raise exception 'الكمية المحجوزة % فقط', h.qty_left; end if;
  if h.recall_id is not null and p_action <> 'scrap' and exists(select 1 from public.stock_recalls where id = h.recall_id and status = 'open') then raise exception 'الكمية ضمن استدعاء مفتوح: أغلق الاستدعاء قبل إعادتها للبيع'; end if;
  -- the inspector who refused it does not release it alone
  if p_action in ('release','rework') and h.inspection_id is not null and exists(select 1 from public.qc_inspections where id = h.inspection_id and inspector = (select auth.uid())) and not public.has_role(h.company_id, array['owner']) then
    raise exception 'يفرج عن الكمية شخص غير من فحصها'; end if;
  if p_action = 'scrap' then
    select * into it from public.items where id = h.item_id;
    onh := public.wh_qty(h.item_id, h.warehouse_id); if q > onh then raise exception 'الرصيد في المستودع % فقط', onh; end if;
    if it.track_serial then raise exception 'صنف بأرقام تسلسلية: أفرج عنه ثم سجّل إتلافه بتسوية مخزون لكل رقم'; end if;
    perform set_config('waad.hold', h.id::text, true);
    v := public.stock_cost_out(h.item_id, h.warehouse_id, q);
    insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, batch, expiry, note) values (h.company_id, h.item_id, h.warehouse_id, current_date, -q, -v, 'adjust', aid, h.batch, h.expiry, 'إتلاف — حجز ' || h.no);
    perform set_config('waad.hold', '', true);
    perform public.supply_accounts(h.company_id);
    if v <> 0 then perform public.post_journal(h.company_id, current_date, 'إتلاف مرفوضات الجودة ' || h.no || ' — ' || it.name, 'stock', aid, jsonb_build_array(jsonb_build_object('a','5140','d',v), jsonb_build_object('a','1300','c',v))); end if;
  end if;
  perform public.hold_take(h.id, p_action, q, btrim(p_note), v, case when p_action = 'scrap' then aid end);
  return jsonb_build_object('left', h.qty_left - q, 'value', v);
end $$;

-- the inspection decides: what passed is released, what was refused stays on hold (or is put on hold, when the company chose so)
alter table public.qc_inspections add column if not exists step_id uuid references public.routing_steps(id) on delete set null;
create index if not exists qc_inspections_ref on public.qc_inspections(ref_id);
create index if not exists qc_inspections_step on public.qc_inspections(step_id);
create or replace function public.qc_hold_apply(p_insp uuid) returns void
language plpgsql security definer set search_path = public as $$
declare i public.qc_inspections; h record; keep numeric; rel numeric; b record; it public.items; had boolean := false;
begin
  select * into i from public.qc_inspections where id = p_insp;
  if i.item_id is null or i.ref_id is null or i.ref_kind not in ('receipt','production') or i.step_id is not null then return; end if;
  perform public.stock_lock(i.company_id);
  keep := case when i.status = 'pass' then 0 when i.qty_rejected > 0 then i.qty_rejected else null end;   -- null = everything stays
  for h in select * from public.stock_holds where ref_id = i.ref_id and item_id = i.item_id and status = 'open' and source = 'auto' order by created_at desc for update loop
    had := true;
    if keep is null then update public.stock_holds set inspection_id = i.id, reason = 'لم يجتز الفحص ' || i.no where id = h.id; continue; end if;
    rel := greatest(h.qty_left - keep, 0); keep := greatest(keep - h.qty_left, 0);
    if rel > 0 then perform public.hold_take(h.id, 'release', rel, 'اجتاز الفحص ' || i.no, null, i.id); end if;
    if rel < h.qty_left then update public.stock_holds set inspection_id = i.id, reason = 'مرفوض في الفحص ' || i.no where id = h.id; end if;
  end loop;
  if not had and coalesce(keep, 0) > 0 and (public.supply_cfg(i.company_id)).qc_auto_hold then
    select * into it from public.items where id = i.item_id;
    for b in select m.warehouse_id w, case when it.track_expiry then coalesce(m.batch, '') end bt, case when it.track_expiry then m.expiry end x, sum(m.qty) q from public.stock_moves m where m.source_id = i.ref_id and m.item_id = i.item_id and m.qty > 0 group by 1, 2, 3 loop
      exit when keep <= 0;
      rel := least(keep, b.q, public.wh_free(i.item_id, b.w));
      if it.track_expiry then rel := least(rel, coalesce((select sb.qty from public.stock_batches sb where sb.item_id = i.item_id and sb.warehouse_id = b.w and sb.batch = b.bt and sb.expiry is not distinct from b.x), 0)); end if;
      if rel > 0 then perform public.hold_put(i.company_id, i.item_id, b.w, b.bt, b.x, rel, 'مرفوض في الفحص ' || i.no, 'qc', i.ref_id, i.id); keep := keep - rel; end if;
    end loop;
  end if;
end $$;
select public.b6_patch('public.qc_save(uuid, jsonb)', array[
  'insert into public.qc_inspections(company_id, no, ref_kind, ref_id, ref_label, party_id, item_id, template_id, results, qty_checked, qty_rejected, status, note)',
  'if nullif(p->>''step'', '''') is not null and not exists(select 1 from public.routing_steps s join public.boms b on b.id = s.bom_id join public.production_orders o on o.item_id = b.item_id and o.company_id = b.company_id
      where s.id = (p->>''step'')::uuid and o.id = ref and k = ''production'') then raise exception ''المرحلة ليست من مسار هذا الصنف''; end if;
  insert into public.qc_inspections(company_id, no, ref_kind, ref_id, ref_label, party_id, item_id, template_id, results, qty_checked, qty_rejected, status, note, step_id)',
  'nullif(btrim(coalesce(p->>''note'', '''')), ''''))
    returning id into v;', 'nullif(btrim(coalesce(p->>''note'', '''')), ''''), nullif(p->>''step'', '''')::uuid)
    returning id into v;
  perform public.qc_hold_apply(v);']);
-- a corrective action from a refused inspection (0307 has the register)
create or replace function public.capa_from_inspection(p_insp uuid, p_owner uuid default null, p_due date default null) returns text
language plpgsql security definer set search_path = public as $$
declare i public.qc_inspections; n text;
begin
  select * into i from public.qc_inspections where id = p_insp;
  if not found or i.company_id not in (select public.quality_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if i.status = 'pass' then raise exception 'الفحص مقبول: لا يحتاج إجراء تصحيحيا'; end if;
  select no into n from public.capa where inspection_id = p_insp and status <> 'closed' limit 1;
  if n is not null then return n; end if;
  insert into public.capa(company_id, title, source, inspection_id, problem, owner_emp, due)
  values (i.company_id, left('عدم مطابقة ' || i.no || coalesce(' · ' || (select name from public.items where id = i.item_id), ''), 200), case when i.party_id is not null then 'supplier' else 'inspection' end, i.id,
    left(concat_ws(E'\n', 'الكمية المرفوضة ' || i.qty_rejected || ' من ' || i.qty_checked, (select string_agg('✗ ' || (x->>'check'), E'\n') from jsonb_array_elements(i.results) x where not coalesce((x->>'ok')::boolean, false)), i.note), 4000), p_owner, p_due) returning no into n;
  return n;
end $$;

-- the batch a picker really took, when it is not the nearest to expire that Waad assumed
create or replace function public.batch_reassign(p_bm bigint, p_batch text, p_expiry date, p_qty numeric, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare b public.stock_batch_moves; t public.stock_batches; held numeric;
begin
  select * into b from public.stock_batch_moves where id = p_bm;
  if not found or not public.wh_ok(b.warehouse_id) then raise exception 'الحركة غير موجودة'; end if;
  perform public.require_fin(b.company_id, 'stockadj');
  perform public.stock_lock(b.company_id);
  select * into b from public.stock_batch_moves where id = p_bm for update;
  if b.qty >= 0 or b.source not in ('sale','adjust') then raise exception 'تُصحح دفعة الصرف فقط'; end if;
  if coalesce(p_qty, 0) <= 0 or p_qty > -b.qty then raise exception 'الكمية في هذه الحركة % فقط', -b.qty; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  select * into t from public.stock_batches where item_id = b.item_id and warehouse_id = b.warehouse_id and batch = coalesce(p_batch, '') and expiry is not distinct from p_expiry for update;
  select coalesce(sum(qty_left), 0) into held from public.stock_holds where item_id = b.item_id and warehouse_id = b.warehouse_id and status = 'open' and batch is not distinct from coalesce(p_batch, '') and expiry is not distinct from p_expiry;
  if t.id is null or t.qty - held < p_qty then raise exception 'المتوفر من الدفعة المختارة %', greatest(coalesce(t.qty, 0) - held, 0); end if;
  if (t.batch, t.expiry) is not distinct from (b.batch, b.expiry) then return; end if;
  update public.stock_batches set qty = qty - p_qty where id = t.id;
  if b.batch is not null then
    insert into public.stock_batches(company_id, item_id, warehouse_id, batch, expiry, qty) values (b.company_id, b.item_id, b.warehouse_id, b.batch, b.expiry, p_qty)
      on conflict (item_id, warehouse_id, batch, coalesce(expiry, '9999-12-31'::date)) do update set qty = stock_batches.qty + excluded.qty; end if;
  -- the first record stays; a pair of records moves the quantity from one batch to the other
  insert into public.stock_batch_moves(company_id, move_id, item_id, warehouse_id, batch, expiry, qty, source, source_id, date)
  values (b.company_id, b.move_id, b.item_id, b.warehouse_id, b.batch, b.expiry, p_qty, b.source, b.source_id, b.date), (b.company_id, b.move_id, b.item_id, b.warehouse_id, t.batch, t.expiry, -p_qty, b.source, b.source_id, b.date);
  insert into public.stock_batch_fixes(company_id, bm_id, from_batch, to_batch, qty, reason, by_name) values (b.company_id, b.id, b.batch, t.batch, p_qty, btrim(p_reason), public.signer_name(b.company_id));
end $$;
create table public.stock_batch_fixes (
  id bigint generated always as identity primary key, company_id uuid not null references public.companies(id) on delete cascade, bm_id bigint not null,
  from_batch text, to_batch text, qty numeric(14,3) not null, reason text not null, by_user uuid default auth.uid(), by_name text, at timestamptz not null default now()
);
create index stock_batch_fixes_co on public.stock_batch_fixes(company_id);

-- the batches of the company, for a picker
create or replace function public.batch_list(p_company uuid, p_item uuid default null, p_q text default null, p_wh uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare wh uuid[] := public.stock_wh_scope(p_company); k text := '%' || replace(replace(btrim(coalesce(p_q, '')), '%', ''), '_', '') || '%';
begin
  if not (public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'sales')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('item', x.item_id, 'code', i.code, 'name', i.name, 'batch', x.batch, 'expiry', x.expiry, 'qty', x.q, 'wh', x.w) order by x.expiry nulls last, i.code) from (
      select b.item_id, b.batch, b.expiry, sum(b.qty) q, case when p_wh is not null then p_wh end w from public.stock_batches b
       where b.company_id = p_company and (p_item is null or b.item_id = p_item) and (p_wh is null or b.warehouse_id = p_wh) and (wh is null or coalesce(b.warehouse_id = any(wh), false)) and (p_item is not null or b.qty > 0.0005 or p_q is not null)
         and (coalesce(btrim(p_q), '') = '' or b.batch ilike k or b.item_id in (select z.id from public.items z where z.company_id = p_company and (z.code ilike k or z.name ilike k)))
       group by 1, 2, 3 having p_wh is null or sum(b.qty) > 0.0005 order by b.expiry nulls last limit 300) x join public.items i on i.id = x.item_id), '[]');
end $$;

-- forward and backward: suppliers and components behind a batch, products made with it, customers who took it
create or replace function public.batch_trace_x(p_company uuid, p_item uuid, p_batches jsonb, p_wh uuid[]) returns jsonb
language sql stable security definer set search_path = public as $$
  with recursive sel as (select x->>'batch' b, nullif(x->>'expiry', '')::date e from jsonb_array_elements(p_batches) x),
  bm as not materialized (select * from public.stock_batch_moves where company_id = p_company and batch is not null),
  fw(item_id, b, e) as (
    select p_item, sel.b, sel.e from sel
    union
    select o.item_id, o.batch, o.expiry from fw join bm u on u.item_id = fw.item_id and u.batch = fw.b and u.expiry is not distinct from fw.e and u.source = 'production' and u.qty < 0
      join bm o on o.source_id = u.source_id and o.source = 'production' and o.qty > 0),
  bw(item_id, b, e) as (
    select p_item, sel.b, sel.e from sel
    union
    select u.item_id, u.batch, u.expiry from bw join bm o on o.item_id = bw.item_id and o.batch = bw.b and o.expiry is not distinct from bw.e and o.source = 'production' and o.qty > 0
      join bm u on u.source_id = o.source_id and u.source = 'production' and u.qty < 0)
  select jsonb_build_object(
    'from', coalesce((select jsonb_agg(jsonb_build_object('item', z.item_id, 'name', i.name, 'batch', z.b, 'expiry', z.e, 'kind', z.k, 'doc', z.doc, 'no', z.no, 'party', p.name, 'date', z.d, 'qty', z.q) order by z.d) from (
        select bw.item_id, bw.b, bw.e, case when m.source = 'purchase' then case when g.id is not null then 'grn' else 'bill' end else m.source end k, m.source_id doc, coalesce(g.no, pb.no, o.no) no, coalesce(g.party_id, pb.party_id) pid, min(m.date) d, sum(m.qty) q
          from bw join bm m on m.item_id = bw.item_id and m.batch = bw.b and m.expiry is not distinct from bw.e and m.qty > 0 and m.source in ('purchase','production','adjust','count')
          left join public.goods_receipts g on g.id = m.source_id left join public.purchase_bills pb on pb.id = m.source_id left join public.production_orders o on o.id = m.source_id
         where p_wh is null or coalesce(m.warehouse_id = any(p_wh), false) group by 1, 2, 3, 4, 5, 6, 7) z join public.items i on i.id = z.item_id left join public.parties p on p.id = z.pid), '[]'),
    'used', coalesce((select jsonb_agg(jsonb_build_object('mo', o.id, 'no', o.no, 'item', o.item_id, 'name', i.name, 'batch', o.batch, 'expiry', o.expiry, 'qty', -y.q) order by o.no) from (
        select m.source_id, sum(m.qty) q from fw join bm m on m.item_id = fw.item_id and m.batch = fw.b and m.expiry is not distinct from fw.e and m.source = 'production' and m.qty < 0 where p_wh is null or coalesce(m.warehouse_id = any(p_wh), false) group by 1) y
        join public.production_orders o on o.id = y.source_id join public.items i on i.id = o.item_id), '[]'),
    'sold', coalesce((select jsonb_agg(jsonb_build_object('invoice', s.id, 'no', s.no, 'date', s.date, 'party', s.party_id, 'customer', p.name, 'item', y.item_id, 'name', i.name, 'batch', y.b, 'expiry', y.e, 'qty', y.q) order by s.date, s.no) from (
        select m.item_id, fw.b, fw.e, coalesce(cn.doc_id, m.source_id) doc, -sum(m.qty) q from fw join bm m on m.item_id = fw.item_id and m.batch = fw.b and m.expiry is not distinct from fw.e and m.source in ('sale','return','void')
          left join public.credit_notes cn on cn.id = m.source_id where p_wh is null or coalesce(m.warehouse_id = any(p_wh), false) group by 1, 2, 3, 4 having sum(m.qty) < 0) y
        join public.sales_invoices s on s.id = y.doc join public.parties p on p.id = s.party_id join public.items i on i.id = y.item_id), '[]'),
    'other', coalesce((select jsonb_agg(jsonb_build_object('item', y.item_id, 'name', i.name, 'batch', y.b, 'source', y.source, 'qty', -y.q, 'note', (select max(sm.note) from public.stock_moves sm where sm.source_id = y.source_id and sm.item_id = y.item_id))) from (
        select m.item_id, fw.b, m.source, m.source_id, sum(m.qty) q from fw join bm m on m.item_id = fw.item_id and m.batch = fw.b and m.expiry is not distinct from fw.e and m.source in ('adjust','count') and m.qty < 0 where p_wh is null or coalesce(m.warehouse_id = any(p_wh), false) group by 1, 2, 3, 4) y join public.items i on i.id = y.item_id), '[]'),
    'stock', coalesce((select jsonb_agg(jsonb_build_object('item', sb.item_id, 'name', i.name, 'batch', sb.batch, 'expiry', sb.expiry, 'wh', sb.warehouse_id, 'warehouse', w.name, 'transit', w.is_transit, 'qty', sb.qty)) from fw
        join public.stock_batches sb on sb.item_id = fw.item_id and sb.batch = fw.b and sb.expiry is not distinct from fw.e and sb.qty > 0.0005 join public.items i on i.id = sb.item_id join public.warehouses w on w.id = sb.warehouse_id
         where p_wh is null or coalesce(sb.warehouse_id = any(p_wh), false)), '[]'),
    -- quantities of the same items sold without a recorded batch (before the batch was written on every move)
    'unknown', coalesce((select -sum(m.qty) from public.stock_batch_moves m where m.company_id = p_company and m.batch is null and m.source = 'sale' and m.qty < 0 and m.item_id in (select item_id from fw)), 0)
             + coalesce((select -sum(m.qty) from public.stock_moves m where m.company_id = p_company and m.source = 'sale' and m.qty < 0 and m.item_id in (select f.item_id from fw f join public.items t on t.id = f.item_id and t.track_expiry)
                            and not exists(select 1 from public.stock_batch_moves b where b.move_id = m.id)), 0))
$$;
create or replace function public.batch_trace(p_company uuid, p_item uuid, p_batches jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.fin_can(p_company, 'stock') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.items where id = p_item and company_id = p_company) then raise exception 'الصنف غير موجود'; end if;
  if jsonb_typeof(p_batches) <> 'array' or jsonb_array_length(p_batches) not between 1 and 50 then raise exception 'اختر الدفعة'; end if;
  return public.batch_trace_x(p_company, p_item, p_batches, public.stock_wh_scope(p_company));
end $$;

-- a recall: the customers and quantities are written once, what is left in the warehouses is held, and it closes when everyone was told
create or replace function public.recall_open(p_company uuid, p_item uuid, p_batches jsonb, p_reason text, p_message text) returns uuid
language plpgsql security definer set search_path = public as $$
declare tr jsonb; rid uuid; x jsonb; fr numeric; hq numeric := 0;
begin
  perform public.require_fin(p_company, 'stockadj');
  perform public.need_all_branches(p_company);   -- a recall covers the whole company
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب الاستدعاء'; end if;
  perform public.stock_lock(p_company);
  tr := public.batch_trace(p_company, p_item, p_batches);
  insert into public.stock_recalls(company_id, no, item_id, batches, reason, message, unknown_qty, created_by_name)
  values (p_company, public.next_doc_no(p_company, 'RCL'), p_item, p_batches, btrim(p_reason), nullif(btrim(coalesce(p_message, '')), ''), (tr->>'unknown')::numeric, public.signer_name(p_company)) returning id into rid;
  insert into public.stock_recall_lines(recall_id, company_id, party_id, invoice_id, item_id, batch, expiry, qty)
  select rid, p_company, (s->>'party')::uuid, (s->>'invoice')::uuid, (s->>'item')::uuid, s->>'batch', nullif(s->>'expiry', '')::date, (s->>'qty')::numeric from jsonb_array_elements(tr->'sold') s;
  for x in select * from jsonb_array_elements(tr->'stock') loop
    select (x->>'qty')::numeric - coalesce(sum(qty_left), 0) into fr from public.stock_holds where item_id = (x->>'item')::uuid and warehouse_id = (x->>'wh')::uuid and status = 'open' and batch is not distinct from x->>'batch' and expiry is not distinct from nullif(x->>'expiry', '')::date;
    if fr > 0 then perform public.hold_put(p_company, (x->>'item')::uuid, (x->>'wh')::uuid, x->>'batch', nullif(x->>'expiry', '')::date, fr, 'استدعاء: ' || btrim(p_reason), 'recall', null, null, rid); hq := hq + fr; end if;
  end loop;
  update public.stock_recalls set qty_held = hq, qty_sold = (select coalesce(sum(qty), 0) from public.stock_recall_lines where recall_id = rid) where id = rid;
  return rid;
end $$;
create or replace function public.recall_line_set(p_line uuid, p_channel text, p_recovered numeric, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare l public.stock_recall_lines;
begin
  select * into l from public.stock_recall_lines where id = p_line for update;
  if not found then raise exception 'السطر غير موجود'; end if;
  if not (public.fin_can(l.company_id, 'stockadj') or public.fin_can(l.company_id, 'sales')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.need_all_branches(l.company_id);
  if (select status from public.stock_recalls where id = l.recall_id) <> 'open' then raise exception 'الاستدعاء مغلق'; end if;
  if p_recovered is not null and (p_recovered < 0 or p_recovered > l.qty) then raise exception 'الكمية المستردة بين صفر و%', l.qty; end if;
  update public.stock_recall_lines set notified_at = case when p_channel is not null then coalesce(notified_at, now()) else notified_at end, notified_by = case when p_channel is not null then public.signer_name(l.company_id) else notified_by end,
    channel = coalesce(p_channel, channel), qty_recovered = coalesce(p_recovered, qty_recovered), note = coalesce(nullif(btrim(coalesce(p_note, '')), ''), note) where id = p_line;
end $$;
create or replace function public.recall_view(p_recall uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r public.stock_recalls; s boolean;
begin
  select * into r from public.stock_recalls where id = p_recall;
  if not found or not (public.fin_can(r.company_id, 'stock') or public.fin_can(r.company_id, 'sales')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.need_all_branches(r.company_id);
  s := public.fin_can(r.company_id, 'sales');   -- phone and e-mail are the sales team's
  return to_jsonb(r) || jsonb_build_object('item_name', (select name from public.items where id = r.item_id), 'item_code', (select code from public.items where id = r.item_id), 'contacts', s,
    'lines', coalesce((select jsonb_agg(to_jsonb(l) || jsonb_build_object('customer', p.name, 'invoice_no', i.no, 'invoice_date', i.date, 'name', t.name, 'phone', case when s then p.phone end, 'email', case when s then p.email end) order by p.name, i.date)
       from public.stock_recall_lines l left join public.parties p on p.id = l.party_id left join public.sales_invoices i on i.id = l.invoice_id join public.items t on t.id = l.item_id where l.recall_id = r.id), '[]'),
    'holds', coalesce((select jsonb_agg(jsonb_build_object('no', h.no, 'item', t.name, 'batch', h.batch, 'warehouse', w.name, 'qty', h.qty, 'left', h.qty_left, 'status', h.status)) from public.stock_holds h join public.warehouses w on w.id = h.warehouse_id join public.items t on t.id = h.item_id where h.recall_id = r.id), '[]'));
end $$;
create or replace function public.recall_close(p_recall uuid, p_summary text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.stock_recalls; n int;
begin
  select * into r from public.stock_recalls where id = p_recall for update;
  if not found then raise exception 'الاستدعاء غير موجود'; end if;
  perform public.require_fin(r.company_id, 'stockadj'); perform public.need_all_branches(r.company_id);
  if r.status <> 'open' then raise exception 'الاستدعاء مغلق'; end if;
  select count(*) into n from public.stock_recall_lines where recall_id = r.id and notified_at is null;
  if n > 0 then raise exception 'لم يُبلَّغ % من العملاء بعد', n; end if;
  if length(btrim(coalesce(p_summary, ''))) < 5 then raise exception 'اكتب نتيجة الاستدعاء'; end if;
  update public.stock_recalls set status = 'closed', summary = btrim(p_summary), closed_by = (select auth.uid()), closed_by_name = public.signer_name(r.company_id), closed_at = now() where id = r.id;
end $$;
-- goods on hold are not handed over either
select public.b6_patch('public.delivery_post(uuid, jsonb)', array['public.wh_qty(it.id, o.warehouse_id) - public.delivered_uninvoiced_wh', 'public.wh_free(it.id, o.warehouse_id) - public.delivered_uninvoiced_wh']);

-- ================= 3. transfers in two steps, blind counts =================
alter table public.stock_transfers add column if not exists status text not null default 'done' check (status in ('done','transit','received'));   -- done = moved at once, as before
alter table public.stock_transfers add column if not exists expected_on date, add column if not exists carrier text check (length(carrier) <= 200),
  add column if not exists shipped_by uuid, add column if not exists shipped_by_name text, add column if not exists received_by uuid, add column if not exists received_by_name text, add column if not exists received_at timestamptz;
create table public.stock_transfer_parcels (
  id bigint generated always as identity primary key,
  transfer_id uuid not null references public.stock_transfers(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade,
  item_id uuid not null references public.items(id), batch text, expiry date, qty numeric(14,3) not null, value numeric(14,2) not null,
  received numeric(14,3) not null default 0, lost numeric(14,3) not null default 0, back numeric(14,3) not null default 0, value_out numeric(14,2) not null default 0
);
create index stock_transfer_parcels_t on public.stock_transfer_parcels(transfer_id);
create index stock_transfer_parcels_co on public.stock_transfer_parcels(company_id);
create index stock_transfer_parcels_item on public.stock_transfer_parcels(item_id);
create table public.stock_transfer_acts (
  id bigint generated always as identity primary key,
  transfer_id uuid not null references public.stock_transfers(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade,
  action text not null check (action in ('ship','receive','lost','back')), date date not null, lines jsonb not null default '[]', note text check (length(note) <= 500), value numeric(14,2), ref_id uuid,
  by_user uuid default auth.uid(), by_name text, at timestamptz not null default now()
);
create index stock_transfer_acts_t on public.stock_transfer_acts(transfer_id);
create index stock_transfer_acts_co on public.stock_transfer_acts(company_id);

create or replace function public.wh_transit(p_company uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare w uuid; c text := 'TRANSIT';
begin
  select id into w from public.warehouses where company_id = p_company and is_transit;
  if w is not null then return w; end if;
  if exists(select 1 from public.warehouses where company_id = p_company and code = c) then c := 'TRANSIT-W'; end if;
  insert into public.warehouses(company_id, code, name, name_en, active, is_transit) values (p_company, c, 'في الطريق', 'In transit', false, true) returning id into w;
  return w;
end $$;
-- the transit warehouse is the transfers' own: not renamed, activated or made the default by hand
create or replace function public.wh_transit_guard() returns trigger
language plpgsql set search_path = public as $$
begin
  if old.is_transit and (new.active or new.is_default or not new.is_transit or new.branch_id is not null) then raise exception 'مستودع «في الطريق» للتحويلات فقط'; end if;
  return new;
end $$;
create trigger wh_transit_guard before update on public.warehouses for each row execute function public.wh_transit_guard();

-- p_doc.two_step (or the company's setting): the goods leave now and wait «in transit» until the other side receives them
create or replace function public.stock_transfer(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare fw uuid := (p_doc->>'from')::uuid; tw uuid := (p_doc->>'to')::uuid; d date := coalesce((p_doc->>'date')::date, current_date);
  tid uuid; l jsonb; it public.items; q numeric; v numeric; r record; take numeric; left_q numeric; two boolean; dst uuid; ex date := nullif(p_doc->>'expected', '')::date; tv numeric := 0; bt text; bx date;
begin
  perform public.require_fin(p_company, 'stock');
  if fw is null or tw is null or fw = tw then raise exception 'اختر مستودعين مختلفين'; end if;
  if (select count(*) from public.warehouses where id in (fw, tw) and company_id = p_company and active) <> 2 then raise exception 'المستودع غير موجود أو موقوف'; end if;
  if not public.wh_ok(fw) then raise exception 'المستودع غير موجود أو موقوف'; end if;   -- from one of the user's own branches
  if d > current_date then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if jsonb_array_length(coalesce(p_doc->'lines', '[]')) = 0 then raise exception 'أضف بنداً واحداً على الأقل'; end if;
  two := coalesce((p_doc->>'two_step')::boolean, (public.supply_cfg(p_company)).transfer_two_step);
  if ex is not null and ex < d then raise exception 'موعد الوصول بعد تاريخ الشحن'; end if;
  perform public.stock_lock(p_company);
  dst := case when two then public.wh_transit(p_company) else tw end;
  insert into public.stock_transfers(company_id, no, date, from_wh, to_wh, note, status, expected_on, carrier, shipped_by, shipped_by_name)
  values (p_company, public.next_doc_no(p_company, 'TRF'), d, fw, tw, nullif(trim(p_doc->>'note'), ''), case when two then 'transit' else 'done' end, case when two then ex end, case when two then left(nullif(btrim(p_doc->>'carrier'), ''), 200) end,
          case when two then (select auth.uid()) end, case when two then public.signer_name(p_company) end) returning id into tid;
  for l in select * from jsonb_array_elements(p_doc->'lines') loop
    q := (l->>'qty')::numeric;
    if q is null or q <= 0 then raise exception 'الكمية أكبر من صفر'; end if;
    select * into it from public.items where id = (l->>'item')::uuid and company_id = p_company and type = 'stock';
    if not found then raise exception 'الصنف غير موجود أو ليس مخزنياً'; end if;
    insert into public.stock_transfer_lines(transfer_id, item_id, qty) values (tid, it.id, q);
    left_q := q; bt := l->>'batch'; bx := nullif(l->>'expiry', '')::date;
    if it.track_expiry then
      -- move batch by batch (the chosen batch, else the earliest expiry first) so the batches arrive intact
      for r in select sb.*, sb.qty - coalesce((select sum(h.qty_left) from public.stock_holds h where h.item_id = sb.item_id and h.warehouse_id = sb.warehouse_id and h.status = 'open' and h.batch is not distinct from sb.batch and h.expiry is not distinct from sb.expiry), 0) fr
                 from public.stock_batches sb where sb.item_id = it.id and sb.warehouse_id = fw and sb.qty > 0 and (bt is null or (sb.batch = bt and sb.expiry is not distinct from coalesce(bx, sb.expiry))) order by sb.expiry nulls last, sb.id loop
        exit when left_q <= 0;
        take := least(r.fr, left_q); continue when take <= 0;
        v := public.stock_cost_out(it.id, fw, take);
        insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, batch, expiry, note) values (p_company, it.id, fw, d, -take, -v, 'transfer', tid, r.batch, r.expiry, 'تحويل');
        insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, batch, expiry, note) values (p_company, it.id, dst, d, take, v, 'transfer', tid, r.batch, r.expiry, 'تحويل');
        if two then insert into public.stock_transfer_parcels(transfer_id, company_id, item_id, batch, expiry, qty, value) values (tid, p_company, it.id, r.batch, r.expiry, take, v); end if;
        left_q := left_q - take; tv := tv + v;
      end loop;
      if left_q > 0 and bt is not null then raise exception 'المتوفر من الدفعة المختارة %', q - left_q; end if;
    end if;
    if left_q > 0 then
      v := public.stock_cost_out(it.id, fw, left_q);
      insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note) values (p_company, it.id, fw, d, -left_q, -v, 'transfer', tid, 'تحويل');
      insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note) values (p_company, it.id, dst, d, left_q, v, 'transfer', tid, 'تحويل');
      if two then insert into public.stock_transfer_parcels(transfer_id, company_id, item_id, batch, qty, value) values (tid, p_company, it.id, case when it.track_expiry then '' end, left_q, v); end if;
      tv := tv + v;
    end if;
  end loop;
  if two then insert into public.stock_transfer_acts(transfer_id, company_id, action, date, note, value, by_name) values (tid, p_company, 'ship', d, nullif(btrim(p_doc->>'note'), ''), tv, public.signer_name(p_company)); end if;
  return tid;
end $$;

-- one parcel leaves the transit warehouse with its own value; the last piece takes what is left of it
create or replace function public.transfer_out(p_parcel bigint, p_qty numeric, p_date date) returns numeric
language plpgsql security definer set search_path = public as $$
declare p public.stock_transfer_parcels; o numeric; v numeric; it public.items; tw uuid;
begin
  select * into p from public.stock_transfer_parcels where id = p_parcel for update;
  o := p.qty - p.received - p.lost - p.back;
  if p_qty > o + 0.0005 then raise exception 'المتبقي في الطريق % فقط', o; end if;
  select * into it from public.items where id = p.item_id; tw := public.wh_transit(p.company_id);
  -- the parcel keeps the value it left with; a standard cost may have been changed while it was on the way
  v := case when it.cost_method = 'std' then public.stock_cost_out(p.item_id, tw, p_qty) when p_qty = o then p.value - p.value_out else round(p.value * p_qty / p.qty, 2) end;
  insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, batch, expiry, note) values (p.company_id, p.item_id, tw, p_date, -p_qty, -v, 'transfer', p.transfer_id, p.batch, p.expiry, 'خروج من الطريق');
  update public.stock_transfer_parcels set value_out = value_out + v where id = p.id;
  return v;
end $$;
create or replace function public.transfer_receive(p_transfer uuid, p_doc jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare t public.stock_transfers; l jsonb; p public.stock_transfer_parcels; q numeric; v numeric; d date := coalesce(nullif(p_doc->>'date', '')::date, current_date); n int := 0; lft numeric; tv numeric := 0;
begin
  select * into t from public.stock_transfers where id = p_transfer;
  if not found then raise exception 'التحويل غير موجود'; end if;
  perform public.require_fin(t.company_id, 'stock');
  if not public.wh_ok(t.to_wh) then raise exception 'يستلمه من يعمل على المستودع المستقبِل' using errcode = '42501'; end if;
  perform public.stock_lock(t.company_id);
  select * into t from public.stock_transfers where id = p_transfer for update;   -- two people receiving at once: the second sees what the first took
  if t.status <> 'transit' then raise exception 'التحويل ليس في الطريق'; end if;
  if t.shipped_by = (select auth.uid()) and not public.has_role(t.company_id, array['owner','admin','finance']) then raise exception 'يستلم التحويل شخص غير من شحنه'; end if;
  if d > current_date or d < t.date then raise exception 'تاريخ الاستلام بين تاريخ الشحن واليوم'; end if;
  for l in select * from jsonb_array_elements(coalesce(p_doc->'lines', '[]')) loop
    q := nullif(l->>'qty', '')::numeric; continue when q is null or q = 0;
    if q < 0 then raise exception 'الكمية لا تكون سالبة'; end if;
    select * into p from public.stock_transfer_parcels where id = (l->>'parcel')::bigint and transfer_id = t.id for update;
    if not found then raise exception 'بند غير موجود في التحويل'; end if;
    v := public.transfer_out(p.id, q, d);
    insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, batch, expiry, note) values (t.company_id, p.item_id, t.to_wh, d, q, v, 'transfer', t.id, p.batch, p.expiry, 'استلام تحويل ' || t.no);
    perform public.hold_shift(p.item_id, public.wh_transit(t.company_id), t.to_wh, p.batch, p.expiry, q);
    update public.stock_transfer_parcels set received = received + q where id = p.id; n := n + 1; tv := tv + v;
  end loop;
  if n = 0 then raise exception 'أدخل الكمية المستلمة'; end if;
  select sum(qty - received - lost - back) into lft from public.stock_transfer_parcels where transfer_id = t.id;
  insert into public.stock_transfer_acts(transfer_id, company_id, action, date, lines, note, value, by_name) values (t.id, t.company_id, 'receive', d, p_doc->'lines', left(nullif(btrim(coalesce(p_doc->>'note', '')), ''), 500), tv, public.signer_name(t.company_id));
  update public.stock_transfers set received_by = (select auth.uid()), received_by_name = public.signer_name(t.company_id), received_at = now(), status = case when lft <= 0.0005 then 'received' else status end where id = t.id;
  return jsonb_build_object('left', lft);
end $$;
-- what did not arrive: written off as a loss (stock adjustment permission), or taken back into the warehouse it left
create or replace function public.transfer_settle(p_transfer uuid, p_action text, p_reason text) returns numeric
language plpgsql security definer set search_path = public as $$
declare t public.stock_transfers; p public.stock_transfer_parcels; o numeric; v numeric; tv numeric := 0; aid uuid := gen_random_uuid();
begin
  select * into t from public.stock_transfers where id = p_transfer;
  if not found then raise exception 'التحويل غير موجود'; end if;
  perform public.require_fin(t.company_id, case when p_action = 'lost' then 'stockadj' else 'stock' end);
  if not (public.wh_ok(t.from_wh) or (p_action = 'lost' and public.wh_ok(t.to_wh))) then raise exception 'التحويل غير موجود' using errcode = '42501'; end if;
  if p_action not in ('lost','back') then raise exception 'اختر المعالجة'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  perform public.stock_lock(t.company_id);
  select * into t from public.stock_transfers where id = p_transfer for update;
  if t.status <> 'transit' then raise exception 'التحويل ليس في الطريق'; end if;
  for p in select * from public.stock_transfer_parcels where transfer_id = t.id order by id for update loop
    o := p.qty - p.received - p.lost - p.back; continue when o <= 0;
    v := public.transfer_out(p.id, o, current_date); tv := tv + v;
    if p_action = 'back' then
      insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, batch, expiry, note) values (t.company_id, p.item_id, t.from_wh, current_date, o, v, 'transfer', t.id, p.batch, p.expiry, 'عودة تحويل ' || t.no);
      perform public.hold_shift(p.item_id, public.wh_transit(t.company_id), t.from_wh, p.batch, p.expiry, o);
      update public.stock_transfer_parcels set back = back + o where id = p.id;
    else perform public.hold_shift(p.item_id, public.wh_transit(t.company_id), null, p.batch, p.expiry, o); update public.stock_transfer_parcels set lost = lost + o where id = p.id; end if;
  end loop;
  if p_action = 'lost' and tv <> 0 then
    perform public.post_journal(t.company_id, current_date, 'نقص في الطريق — تحويل ' || t.no, 'stock', aid, jsonb_build_array(
      jsonb_build_object('a','5600','d',tv,'br',(select branch_id from public.warehouses where id = t.from_wh)), jsonb_build_object('a','1300','c',tv,'br',(select branch_id from public.warehouses where id = t.from_wh)))); end if;
  insert into public.stock_transfer_acts(transfer_id, company_id, action, date, note, value, ref_id, by_name) values (t.id, t.company_id, p_action, current_date, left(btrim(p_reason), 500), tv, case when p_action = 'lost' then aid end, public.signer_name(t.company_id));
  update public.stock_transfers set status = 'received' where id = t.id;
  return tv;
end $$;

-- blind counts: the counter never receives the system quantity, and someone else posts the differences
alter table public.stock_counts add column if not exists blind boolean not null default false, add column if not exists counters uuid[] not null default '{}', add column if not exists counted_by uuid[] not null default '{}',
  add column if not exists counted_by_name text, add column if not exists submitted_at timestamptz, add column if not exists posted_by uuid, add column if not exists posted_by_name text;
alter table public.stock_counts drop constraint stock_counts_status_check;
alter table public.stock_counts add constraint stock_counts_status_check check (status in ('draft','counted','posted','cancelled'));
alter table public.stock_count_lines alter column system_qty drop not null;
create table public.stock_count_snaps (   -- no grants: read by functions only, until the count is handed in
  line_id bigint primary key references public.stock_count_lines(id) on delete cascade, count_id uuid not null references public.stock_counts(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade, system_qty numeric(14,3) not null
);
create index stock_count_snaps_c on public.stock_count_snaps(count_id);
create index stock_count_snaps_co on public.stock_count_snaps(company_id);
create or replace function public.count_can(p_count uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select (public.fin_can(c.company_id, 'stockadj') and public.wh_ok(c.warehouse_id)) or (public.is_member(c.company_id) and (select auth.uid()) = any(c.counters)) from public.stock_counts c where c.id = p_count), false)
$$;
drop function public.count_open(uuid, uuid, text);
create function public.count_open(p_company uuid, p_wh uuid, p_note text default null, p_blind boolean default null, p_counters uuid[] default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare cid uuid; bl boolean := coalesce(p_blind, (public.supply_cfg(p_company)).count_blind);
begin
  perform public.require_fin(p_company, 'stockadj');
  if not exists(select 1 from public.warehouses where id = p_wh and company_id = p_company and active) or not public.wh_ok(p_wh) then raise exception 'المستودع غير موجود أو موقوف'; end if;
  if exists(select 1 from unnest(coalesce(p_counters, '{}')) u where not exists(select 1 from public.members m where m.company_id = p_company and m.user_id = u)) then raise exception 'المستخدم ليس في منشأتك'; end if;
  perform public.stock_lock(p_company);
  perform pg_advisory_xact_lock(hashtext('stock:' || p_wh::text));   -- the snapshot sits wholly before or after any sale (sm_before)
  if exists(select 1 from public.stock_counts where warehouse_id = p_wh and status in ('draft','counted')) then raise exception 'يوجد جرد مفتوح لهذا المستودع'; end if;
  insert into public.stock_counts(company_id, no, warehouse_id, date, note, blind, counters) values (p_company, public.next_doc_no(p_company, 'STC'), p_wh, current_date, nullif(trim(p_note), ''), bl, coalesce(p_counters, '{}'))
  returning id into cid;
  insert into public.stock_count_lines(count_id, item_id, system_qty, snap_at)
  select cid, i.id, public.wh_qty(i.id, p_wh), now() from public.items i where i.company_id = p_company and i.type = 'stock' order by i.code;
  if bl then
    insert into public.stock_count_snaps(line_id, count_id, company_id, system_qty) select id, cid, p_company, system_qty from public.stock_count_lines where count_id = cid;
    update public.stock_count_lines set system_qty = null where count_id = cid; end if;
  return cid;
end $$;
create or replace function public.count_save(p_id uuid, p_lines jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare c public.stock_counts; l jsonb; it uuid; locked boolean := false; q numeric; lid bigint;
begin
  select * into c from public.stock_counts where id = p_id;
  if not found then raise exception 'الجرد غير موجود'; end if;
  if not public.count_can(p_id) then perform public.require_fin(c.company_id, 'stockadj'); raise exception 'غير مصرح' using errcode = '42501'; end if;
  if exists(select 1 from jsonb_array_elements(coalesce(p_lines, '[]')) x where nullif(x->>'id', '') is null and nullif(x->>'item', '') is not null) then
    perform public.stock_lock(c.company_id); perform pg_advisory_xact_lock(hashtext('stock:' || c.warehouse_id::text)); end if;
  select * into c from public.stock_counts where id = p_id for update;
  if c.status <> 'draft' then raise exception 'الجرد مرحّل أو ملغى'; end if;
  for l in select * from jsonb_array_elements(coalesce(p_lines, '[]')) loop
    if nullif(l->>'counted', '') is not null and (l->>'counted')::numeric < 0 then raise exception 'الكمية لا تكون سالبة'; end if;
    if nullif(l->>'id', '') is null and nullif(l->>'item', '') is not null then
      it := (l->>'item')::uuid;
      if not exists(select 1 from public.items where id = it and company_id = c.company_id and type = 'stock') then raise exception 'الصنف غير موجود'; end if;
      if not exists(select 1 from public.stock_count_lines where count_id = p_id and item_id = it) then
        q := public.wh_qty(it, c.warehouse_id);
        insert into public.stock_count_lines(count_id, item_id, system_qty, snap_at) values (p_id, it, case when c.blind then null else q end, now()) returning id into lid;
        if c.blind then insert into public.stock_count_snaps(line_id, count_id, company_id, system_qty) values (lid, p_id, c.company_id, q); end if;
      end if;
      update public.stock_count_lines set counted = nullif(l->>'counted', '')::numeric, batch = nullif(trim(l->>'batch'), ''), expiry = nullif(l->>'expiry', '')::date
      where count_id = p_id and item_id = it;
    else
      update public.stock_count_lines set counted = nullif(l->>'counted', '')::numeric, batch = nullif(trim(l->>'batch'), ''), expiry = nullif(l->>'expiry', '')::date
      where id = (l->>'id')::bigint and count_id = p_id;
    end if;
  end loop;
  if (select auth.uid()) is not null and not (select auth.uid()) = any(c.counted_by) then
    update public.stock_counts set counted_by = counted_by || (select auth.uid()), counted_by_name = concat_ws('، ', counted_by_name, public.signer_name(c.company_id)) where id = p_id; end if;
end $$;
-- the sheet of a counter: the items, never the system quantity while the count is blind and open
create or replace function public.count_sheet(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c public.stock_counts;
begin
  if not public.count_can(p_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into c from public.stock_counts where id = p_id;
  return jsonb_build_object('id', c.id, 'no', c.no, 'date', c.date, 'status', c.status, 'note', c.note, 'blind', c.blind, 'warehouse', (select name from public.warehouses where id = c.warehouse_id),
    'lines', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'item', l.item_id, 'code', i.code, 'name', i.name, 'unit', i.unit, 'barcode', i.barcode, 'expiry_tracked', i.track_expiry, 'counted', l.counted, 'batch', l.batch, 'expiry', l.expiry) order by i.code)
                         from public.stock_count_lines l join public.items i on i.id = l.item_id where l.count_id = p_id), '[]'),
    'units', coalesce((select jsonb_agg(jsonb_build_object('item', u.item_id, 'factor', u.factor, 'barcode', u.barcode)) from public.item_units u where u.company_id = c.company_id and u.barcode is not null), '[]'));
end $$;
create or replace function public.my_counts(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'no', c.no, 'date', c.date, 'status', c.status, 'warehouse', w.name) order by c.created_at desc), '[]')
    from public.stock_counts c join public.warehouses w on w.id = c.warehouse_id where c.company_id = p_company and public.is_member(p_company) and (select auth.uid()) = any(c.counters) and c.status in ('draft','counted')
$$;
create or replace function public.count_submit(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c public.stock_counts;
begin
  select * into c from public.stock_counts where id = p_id for update;
  if not found or not public.count_can(p_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if c.status <> 'draft' then raise exception 'الجرد مرحّل أو ملغى'; end if;
  if not exists(select 1 from public.stock_count_lines where count_id = p_id and counted is not null) then raise exception 'أدخل الكمية المعدودة لصنف واحد على الأقل'; end if;
  update public.stock_count_lines l set system_qty = s.system_qty from public.stock_count_snaps s where s.line_id = l.id and l.count_id = p_id and l.system_qty is null;
  update public.stock_counts set status = 'counted', submitted_at = now() where id = p_id;
end $$;
-- the reviewer asks for some items to be counted again: a new snapshot now, hidden again
create or replace function public.count_recount(p_id uuid, p_lines bigint[]) returns void
language plpgsql security definer set search_path = public as $$
declare c public.stock_counts;
begin
  select * into c from public.stock_counts where id = p_id;
  if not found then raise exception 'الجرد غير موجود'; end if;
  perform public.require_fin(c.company_id, 'stockadj');
  if not public.wh_ok(c.warehouse_id) then raise exception 'الجرد غير موجود'; end if;
  perform public.stock_lock(c.company_id); perform pg_advisory_xact_lock(hashtext('stock:' || c.warehouse_id::text));
  select * into c from public.stock_counts where id = p_id for update;
  if c.status <> 'counted' then raise exception 'يُعاد العد بعد تسليم ورقة العد'; end if;
  if coalesce(cardinality(p_lines), 0) = 0 then raise exception 'حدد الأصناف التي يُعاد عدها'; end if;
  update public.stock_count_lines set counted = null, batch = null, expiry = null, snap_at = now(), system_qty = null where count_id = p_id and id = any(p_lines);
  insert into public.stock_count_snaps(line_id, count_id, company_id, system_qty) select l.id, p_id, c.company_id, public.wh_qty(l.item_id, c.warehouse_id) from public.stock_count_lines l where l.count_id = p_id and l.id = any(p_lines)
    on conflict (line_id) do update set system_qty = excluded.system_qty;
  -- the other lines keep their count; their system quantity is hidden again too
  if c.blind then insert into public.stock_count_snaps(line_id, count_id, company_id, system_qty) select l.id, p_id, c.company_id, l.system_qty from public.stock_count_lines l where l.count_id = p_id and l.system_qty is not null on conflict (line_id) do update set system_qty = excluded.system_qty;
    update public.stock_count_lines set system_qty = null where count_id = p_id; end if;
  update public.stock_counts set status = 'draft', submitted_at = null where id = p_id;
end $$;
select public.b6_patch('public.count_post(uuid)', array[
  'select * into c from public.stock_counts where id = p_id for update;', 'select * into c from public.stock_counts where id = p_id;
  if found then perform public.stock_lock(c.company_id); end if;
  select * into c from public.stock_counts where id = p_id for update;',
  'if c.status <> ''draft'' then raise exception ''الجرد مرحّل أو ملغى''; end if;', 'if not public.wh_ok(c.warehouse_id) then raise exception ''الجرد غير موجود''; end if;
  if c.blind and c.status = ''draft'' then raise exception ''سلّم ورقة العد أولا، ثم يراجع الفروقات ويرحّلها شخص آخر''; end if;
  if c.status not in (''draft'',''counted'') then raise exception ''الجرد مرحّل أو ملغى''; end if;
  if c.blind and (select auth.uid()) = any(c.counted_by) and not public.has_role(c.company_id, array[''owner'']) then raise exception ''يرحّل الجرد الأعمى شخص غير من عدّه''; end if;',
  'v := case when st.qty + df = 0 then -st.value else round(df * st.avg_cost, 2) end;', 'v := case when df > 0 then round(df * public.stock_unit_cost(l.item_id, c.warehouse_id), 2) else -public.stock_cost_out(l.item_id, c.warehouse_id, -df) end;',
  'select * into st from public.stock_state(l.item_id);', '',
  'posted_at = now() where id = p_id;', 'posted_at = now(), posted_by = (select auth.uid()), posted_by_name = public.signer_name(c.company_id) where id = p_id;']);
select public.b6_patch('public.count_cancel(uuid)', array['if c.status <> ''draft'' then', 'if c.status not in (''draft'',''counted'') then']);

-- ================= 4. purchasing =================
-- 4a. purchase orders in foreign currency: the books stay in riyals, the order keeps the currency, the price in it and the rate of its date
alter table public.purchase_orders add column if not exists currency text check (currency ~ '^[A-Z]{3}$'), add column if not exists fx_rate numeric(14,6) check (fx_rate > 0), add column if not exists fx_total numeric(14,2),
  add column if not exists needs_cert boolean not null default false;
alter table public.purchase_order_lines add column if not exists fx_price numeric(14,4), add column if not exists fx_amount numeric(14,2),
  add column if not exists cert_qty numeric(14,3) not null default 0, add column if not exists cert_value numeric(14,2) not null default 0;
alter table public.goods_receipts add column if not exists fx_rate numeric(14,6);
alter table public.purchase_bills add column if not exists match_hold boolean not null default false, add column if not exists match_note text;
alter table public.purchase_bill_lines add column if not exists fx_price numeric(14,4), add column if not exists grni numeric(14,2);   -- grni = what the receipts had booked for this quantity

-- one line in the order's currency → riyals (pure): the amount is rounded once in the currency and once in riyals
create or replace function public.po_line_fx(p_cur text, p_rate numeric, p_qty numeric, p_price numeric, out unit numeric, out amount numeric, out fxp numeric, out fxa numeric)
language plpgsql immutable as $$
begin
  if p_cur is null then unit := round(p_price, 2); amount := round(p_qty * unit, 2); fxp := null; fxa := null;
  else fxp := round(p_price, 4); fxa := round(p_qty * fxp, 2); amount := round(fxa * p_rate, 2); unit := round(amount / nullif(p_qty, 0), 2); end if;
end $$;
create or replace function public.po_fx_total(p_order uuid) returns numeric
language sql stable security definer set search_path = public as $$ select sum(fx_amount + round(fx_amount * vat_rate / 100, 2)) from public.purchase_order_lines where order_id = p_order $$;

select public.b6_patch('public.po_save(uuid, jsonb)', array[
  'o public.purchase_orders;
begin', 'o public.purchase_orders; cur text := upper(nullif(btrim(p_doc->>''currency''), '''')); rt numeric := nullif(p_doc->>''fx_rate'', '''')::numeric;
begin',
  'if rq is not null then', 'if cur = ''SAR'' then cur := null; end if;
  if cur is not null then
    if not exists(select 1 from public.currencies where company_id = p_company and code = cur) then raise exception ''العملة % غير معرّفة'', cur; end if;
    rt := coalesce(rt, public.fx_rate_on(p_company, cur, d));
    if rt is null or rt <= 0 then raise exception ''أدخل سعر صرف أكبر من صفر''; end if;
  else rt := null; end if;
  if rq is not null then',
  'insert into public.purchase_orders(company_id, no, date, expected_date, party_id, request_id, note, terms)', 'insert into public.purchase_orders(company_id, no, date, expected_date, party_id, request_id, note, terms, currency, fx_rate, needs_cert)',
  'nullif(trim(p_doc->>''note''), ''''), nullif(trim(p_doc->>''terms''), ''''))', 'nullif(trim(p_doc->>''note''), ''''), nullif(trim(p_doc->>''terms''), ''''), cur, rt, coalesce((p_doc->>''needs_cert'')::boolean, (public.supply_cfg(p_company)).service_cert))',
  'party_id = pid, request_id = rq,', 'party_id = pid, request_id = rq, currency = cur, fx_rate = rt, needs_cert = coalesce((p_doc->>''needs_cert'')::boolean, needs_cert),']);
create or replace function public.po_fill_lines(p_id uuid, p_company uuid, p_lines jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare l jsonb; it public.items; q numeric; pr numeric; vr numeric; vt numeric; acc text; sub numeric := 0; v_vat numeric := 0; o public.purchase_orders; f record;
begin
  if jsonb_array_length(coalesce(p_lines, '[]')) = 0 then raise exception 'أضف بنداً واحداً على الأقل'; end if;
  select * into o from public.purchase_orders where id = p_id;
  delete from public.purchase_order_lines where order_id = p_id;
  for l in select * from jsonb_array_elements(p_lines) loop
    q := (l->>'qty')::numeric; pr := (l->>'price')::numeric; vr := coalesce((l->>'vat')::numeric, 15);
    if q is null or q <= 0 then raise exception 'الكمية أكبر من صفر'; end if;
    if pr is null or pr < 0 then raise exception 'أدخل السعر'; end if;
    if vr not in (0, 15) then raise exception 'نسبة الضريبة 15%% أو 0%%'; end if;
    select * into f from public.po_line_fx(o.currency, o.fx_rate, q, pr); vt := round(f.amount * vr / 100, 2);
    if nullif(l->>'item', '') is not null then
      select * into it from public.items where id = (l->>'item')::uuid and company_id = p_company;
      if not found then raise exception 'صنف غير موجود'; end if;
      insert into public.purchase_order_lines(order_id, item_id, description, qty, unit_price, vat_rate, amount, vat, fx_price, fx_amount)
      values (p_id, it.id, nullif(trim(l->>'desc'), ''), q, f.unit, vr, f.amount, vt, f.fxp, f.fxa);
    else
      acc := l->>'account';
      if not exists(select 1 from public.accounts where company_id = p_company and code = acc and not is_header and type in ('exp','asset')
                    and acc not in ('1100','1110','1120','1200','1300','1400') and coalesce(parent_code, '') <> '1100') then
        raise exception 'اختر صنفاً أو حساب مصروف صالحاً'; end if;
      insert into public.purchase_order_lines(order_id, account_code, description, qty, unit_price, vat_rate, amount, vat, fx_price, fx_amount)
      values (p_id, acc, nullif(trim(l->>'desc'), ''), q, f.unit, vr, f.amount, vt, f.fxp, f.fxa);
    end if;
    sub := sub + f.amount; v_vat := v_vat + vt;
  end loop;
  update public.purchase_orders set subtotal = sub, vat = v_vat, total = sub + v_vat, fx_total = case when o.currency is not null then public.po_fx_total(p_id) end, updated_at = now() where id = p_id;
end $$;
-- change orders in the order's own currency
select public.b6_patch('public.po_change(uuid, jsonb)', array[
  'ex date := nullif(p_doc->>''expected'', '''')::date; tb numeric;', 'ex date := nullif(p_doc->>''expected'', '''')::date; tb numeric; f record;',
  'pr := coalesce(round(nullif(l->>''price'', '''')::numeric, 2), ol.unit_price);', 'pr := coalesce(nullif(l->>''price'', '''')::numeric, case when o.currency is null then ol.unit_price else ol.fx_price end);
      select * into f from public.po_line_fx(o.currency, o.fx_rate, q, pr);',
  'if ol.billed > 0 and pr <> ol.unit_price then', 'if ol.billed > 0 and round(pr, 4) <> (case when o.currency is null then ol.unit_price else ol.fx_price end) then',
  'amt := round(q * pr, 2);
      update public.purchase_order_lines set qty = q, unit_price = pr, amount = amt,', 'amt := f.amount;
      update public.purchase_order_lines set qty = q, unit_price = f.unit, amount = amt, fx_price = f.fxp, fx_amount = f.fxa,',
  'q := (l->>''qty'')::numeric; pr := round((l->>''price'')::numeric, 2);', 'q := (l->>''qty'')::numeric; pr := (l->>''price'')::numeric;',
  'amt := round(q * pr, 2);
      if nullif', 'select * into f from public.po_line_fx(o.currency, o.fx_rate, q, pr); amt := f.amount;
      if nullif',
  'insert into public.purchase_order_lines(order_id, item_id, description, qty, unit_price, vat_rate, amount, vat, promised_date)', 'insert into public.purchase_order_lines(order_id, item_id, description, qty, unit_price, fx_price, fx_amount, vat_rate, amount, vat, promised_date)',
  'nullif(trim(l->>''desc''), ''''), q, pr, vr, amt, round(amt * vr / 100, 2), nullif(l->>''promised'', '''')::date);
      else', 'nullif(trim(l->>''desc''), ''''), q, f.unit, f.fxp, f.fxa, vr, amt, round(amt * vr / 100, 2), nullif(l->>''promised'', '''')::date);
      else',
  'insert into public.purchase_order_lines(order_id, account_code, description, qty, unit_price, vat_rate, amount, vat, promised_date)', 'insert into public.purchase_order_lines(order_id, account_code, description, qty, unit_price, fx_price, fx_amount, vat_rate, amount, vat, promised_date)',
  'values (o.id, acc, nullif(trim(l->>''desc''), ''''), q, pr, vr, amt,', 'values (o.id, acc, nullif(trim(l->>''desc''), ''''), q, f.unit, f.fxp, f.fxa, vr, amt,',
  'total = x.s + x.v, revision = rev,', 'total = x.s + x.v, fx_total = case when o.currency is not null then public.po_fx_total(o.id) end, revision = rev,']);

-- a receipt on a foreign order is booked at the rate of the day it arrived (the order's quantity in currency × that rate)
select public.b6_patch('public.grn_post(uuid, jsonb)', array[
  'w uuid; bt text; ex date;', 'w uuid; bt text; ex date; rt numeric;',
  'w := public.wh_use(', 'if o.currency is not null then
    rt := coalesce(case when public.fin_can(o.company_id, ''purch'') then nullif(p_doc->>''fx_rate'', '''')::numeric end, public.fx_rate_on(o.company_id, o.currency, d), o.fx_rate);
    if coalesce(rt, 0) <= 0 then raise exception ''أدخل سعر صرف أكبر من صفر''; end if; end if;
  w := public.wh_use(',
  'supplier_doc, note, warehouse_id)', 'supplier_doc, note, warehouse_id, fx_rate)',
  'nullif(trim(p_doc->>''note''), ''''), w)', 'nullif(trim(p_doc->>''note''), ''''), w, rt)',
  'v := round(q * ol.unit_price, 2);', 'v := case when o.currency is null then round(q * ol.unit_price, 2) else round((round(ol.fx_amount * (ol.received + q) / ol.qty, 2) - round(ol.fx_amount * ol.received / ol.qty, 2)) * rt, 2) end;']);
-- cancelling or sending back takes out the value that came in, and never what is not there (a warehouse's own balance is checked by the move)
select public.b6_patch('public.grn_void(uuid, text)', array[
  'select * into g from public.goods_receipts where id = p_id for update;', 'select * into g from public.goods_receipts where id = p_id;
  perform 1 from public.purchase_orders where id = g.order_id for update;   -- the order first, as a receipt or a bill does: no two of them cross
  select * into g from public.goods_receipts where id = p_id for update;']);

-- the order is locked before the stock everywhere, so billing and cancelling at the same moment wait for each other instead of colliding
select public.b6_patch('public.void_purchase_bill(uuid, text)', array[
  'select * into b from public.purchase_bills where id = p_id for update;', 'perform 1 from public.purchase_orders where id = (select order_id from public.purchase_bills where id = p_id) for update;
  select * into b from public.purchase_bills where id = p_id for update;']);
-- what the receipts booked for a line and no bill has cleared yet
create or replace function public.po_line_grni(p_line bigint) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((select sum(l.value) from public.goods_receipt_lines l join public.goods_receipts g on g.id = l.receipt_id where l.order_line = p_line and g.status = 'posted'), 0)
       - coalesce((select sum(round(l.qty * l.unit_cost, 2)) from public.supplier_return_lines l join public.supplier_returns r on r.id = l.return_id where l.order_line = p_line and r.status not in ('draft','cancelled') and r.credit_note_id is null), 0)
       - coalesce((select sum(coalesce(l.grni, l.amount)) from public.purchase_bill_lines l join public.purchase_bills b on b.id = l.bill_id where l.order_line = p_line and b.status = 'posted'), 0)
$$;
-- goods sent back before their bill leave at what their receipts were booked at
select public.b6_patch('public.rts_ship(uuid, text, uuid)', array[
  'select * into r from public.supplier_returns where id = p_id for update;', 'perform 1 from public.purchase_orders where id = (select order_id from public.supplier_returns where id = p_id) for update;
  select * into r from public.supplier_returns where id = p_id for update;',
  'rma text;
begin', 'rma text; uc numeric;
begin',
  'select * into it from public.items where id = x.item_id;
    if it.type', 'select * into it from public.items where id = x.item_id;
    if exists(select 1 from public.purchase_orders where id = r.order_id and currency is not null) and x.received > 0 then
      select sum(l.value) / nullif(sum(l.qty), 0) into uc from public.goods_receipt_lines l join public.goods_receipts g on g.id = l.receipt_id where l.order_line = x.order_line and g.status = ''posted'';
      if uc is not null then x.unit_cost := round(uc, 2); update public.supplier_return_lines set unit_cost = x.unit_cost where id = x.id; end if;
    end if;
    if it.type']);

-- 4b. the supplier's bill as he wrote it: his price, his VAT to the halala, compared with the order
create or replace function public.po_bill(p_order uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.purchase_orders; l jsonb; ol public.purchase_order_lines; it public.items; q numeric; cap numeric; amt numeric; vt numeric; acc text; s public.supply_settings;
  bid uuid; no text; sub numeric := 0; v_vat numeric := 0; dr jsonb := '{}'; jl jsonb := '[]'; k text; n int := 0; cur text; rt numeric; fxa numeric; fxt numeric := 0; fxp numeric; expd numeric; clr numeric; d_ numeric; fxd numeric; pv numeric; stk numeric; onh numeric; f numeric;
  hold boolean := false; notes text[] := '{}'; vtot numeric := nullif(p_doc->>'vat_total', '')::numeric; big bigint; bigamt numeric := 0; blid bigint; given boolean; bv numeric; wantv numeric;
  d date := coalesce((p_doc->>'date')::date, current_date); ref text := nullif(trim(p_doc->>'ref'), '');
begin
  select * into o from public.purchase_orders where id = p_order for update;
  if not found then raise exception 'الأمر غير موجود'; end if;
  perform public.require_fin(o.company_id, 'purch');
  if o.status <> 'open' then raise exception 'الأمر ليس مفتوحاً'; end if;
  perform public.cc_use(o.company_id, o.cost_center_id::text); perform public.ms_use(o.company_id, o.cost_center_id, o.milestone_id);   -- the order's project / cost center (0123)
  if d > current_date then raise exception 'تاريخ الفاتورة لا يكون في المستقبل'; end if;
  if (p_doc->>'due') is not null and (p_doc->>'due')::date < d then raise exception 'تاريخ الاستحقاق قبل تاريخ الفاتورة'; end if;
  if ref is not null and exists(select 1 from public.purchase_bills where company_id = o.company_id and party_id = o.party_id and supplier_ref = ref and status = 'posted') then
    raise exception 'رقم فاتورة المورد مسجّل مسبقاً'; end if;
  s := public.supply_cfg(o.company_id); cur := o.currency;
  if cur is not null then
    rt := coalesce(nullif(p_doc->>'fx_rate', '')::numeric, public.fx_rate_on(o.company_id, cur, d), o.fx_rate);
    if coalesce(rt, 0) <= 0 then raise exception 'أدخل سعر صرف أكبر من صفر'; end if;
    perform public.ensure_fin2_accounts(o.company_id);
  end if;
  no := public.next_doc_no(o.company_id, 'BIL');
  insert into public.purchase_bills(company_id, no, supplier_ref, date, due_date, party_id, subtotal, vat, total, note, order_id, cost_center_id)
  values (o.company_id, no, ref, d, coalesce((p_doc->>'due')::date, d), o.party_id, 0, 0, 0, 'أمر شراء ' || o.no, o.id, o.cost_center_id) returning id into bid;
  perform public.stock_lock(o.company_id);
  for ol in select * from public.purchase_order_lines where order_id = o.id order by id for update loop
    l := null;
    if p_doc ? 'lines' then
      select x.value into l from jsonb_array_elements(p_doc->'lines') x where (x.value->>'line')::bigint = ol.id limit 1;
      q := case when l is null then 0 else (l->>'qty')::numeric end;
    else q := null; end if;
    it := null; if ol.item_id is not null then select * into it from public.items where id = ol.item_id; end if;
    -- three-way match: stock lines up to what was received, services up to what was certified (when the order asks for it), others up to what was ordered
    cap := case when it.type = 'stock' then ol.received - ol.billed when o.needs_cert then ol.cert_qty - ol.billed else ol.qty - ol.billed end;
    q := coalesce(q, greatest(cap, 0));
    continue when q = 0;
    if q < 0 then raise exception 'الكمية لا تكون سالبة'; end if;
    if q > cap then raise exception '«%»: الكمية القابلة للفوترة % (%)', coalesce(it.name, ol.account_code), greatest(cap, 0),
      case when it.type = 'stock' then 'المستلم ناقص المفوتر' when o.needs_cert then 'المعتمد في شهادات الإنجاز ناقص المفوتر' else 'المطلوب ناقص المفوتر' end; end if;
    -- the order's price for this quantity, in riyals (a foreign one at the bill's rate)
    fxa := null; fxp := null;
    if cur is null then expd := case when q = ol.qty then ol.amount else round(q * ol.unit_price, 2) end;
    else fxa := round(ol.fx_amount * (ol.billed + q) / ol.qty, 2) - round(ol.fx_amount * ol.billed / ol.qty, 2); expd := round(fxa * rt, 2); end if;
    if it.type is distinct from 'stock' and o.needs_cert then
      select coalesce(sum(x.amount), 0) into bv from public.purchase_bill_lines x join public.purchase_bills b on b.id = x.bill_id where x.order_line = ol.id and b.status = 'posted';
      wantv := case when q = cap then ol.cert_value - bv else round((ol.cert_value - bv) * q / cap, 2) end;
      expd := least(expd, wantv);   -- deductions written on the certificate
      if cur is not null then fxa := round(expd / rt, 2); end if;
    end if;
    given := l is not null and (nullif(l->>'amount', '') is not null or nullif(l->>'price', '') is not null);
    if given then
      amt := coalesce(nullif(l->>'amount', '')::numeric, round(q * (l->>'price')::numeric, 2));
      if amt < 0 then raise exception 'السعر لا يكون سالبا'; end if;
      if cur is not null then fxa := round(amt, 2); amt := round(fxa * rt, 2); else amt := round(amt, 2); end if;
    else amt := expd; end if;
    if cur is not null then fxp := round(fxa / q, 4); end if;
    vt := round(amt * ol.vat_rate / 100, 2);
    if amt - expd > greatest(s.price_tol_amt, round(expd * s.price_tol_pct / 100, 2)) + 0.01 then
      hold := true; notes := notes || (coalesce(it.name, ol.description, ol.account_code) || ': ' || round(amt / q, 2) || ' بدل ' || round(expd / q, 2)); end if;
    clr := null; acc := case when it.type = 'stock' then '2150' when it.id is not null then '5500' else ol.account_code end;
    if it.type = 'stock' then
      clr := public.po_line_grni(ol.id); if q < ol.received - ol.billed then clr := round(clr * q / (ol.received - ol.billed), 2); end if;
      d_ := amt - clr;
      if d_ <> 0 then
        fxd := case when cur is null then 0 else expd - clr end; pv := d_ - fxd;
        if fxd > 0 then dr := jsonb_set(dr, '{5950}', to_jsonb(coalesce((dr->>'5950')::numeric, 0) + fxd)); elsif fxd < 0 then dr := jsonb_set(dr, '{4950}', to_jsonb(coalesce((dr->>'4950')::numeric, 0) + fxd)); end if;
        if pv <> 0 then
          if s.price_var_to = 'account' or it.cost_method = 'std' then
            perform public.supply_accounts(o.company_id); dr := jsonb_set(dr, '{5180}', to_jsonb(coalesce((dr->>'5180')::numeric, 0) + pv));
          else
            -- the true cost: on what is still in stock, and in the cost of sales for what was already sold
            onh := greatest((public.stock_state(it.id)).qty, 0); f := least(1, onh / q); stk := round(pv * f, 2);
            if stk <> 0 then perform public.stock_value_add(o.company_id, it.id, stk, d, 'purchase', bid, 'فرق سعر فاتورة المورد ' || no, (select g.warehouse_id from public.goods_receipt_lines gl join public.goods_receipts g on g.id = gl.receipt_id where gl.order_line = ol.id and g.status = 'posted' order by gl.id desc limit 1));
              dr := jsonb_set(dr, '{1300}', to_jsonb(coalesce((dr->>'1300')::numeric, 0) + stk)); end if;
            if pv - stk <> 0 then dr := jsonb_set(dr, '{5100}', to_jsonb(coalesce((dr->>'5100')::numeric, 0) + pv - stk)); end if;
          end if;
        end if;
      end if;
    end if;
    insert into public.purchase_bill_lines(bill_id, item_id, account_code, qty, unit_price, vat_rate, amount, vat, order_line, fx_price, grni)
    values (bid, ol.item_id, case when ol.item_id is null then ol.account_code end, q, case when given or cur is not null or o.needs_cert then round(amt / q, 2) else ol.unit_price end, ol.vat_rate, amt, vt, ol.id, fxp, clr) returning id into blid;
    if ol.vat_rate > 0 and amt > bigamt then big := blid; bigamt := amt; end if;
    update public.purchase_order_lines set billed = billed + q where id = ol.id;
    dr := jsonb_set(dr, array[acc], to_jsonb(coalesce((dr->>acc)::numeric, 0) + coalesce(clr, amt)));
    sub := sub + amt; v_vat := v_vat + vt; n := n + 1;
    if cur is not null then fxt := fxt + fxa; end if;
  end loop;
  if n = 0 then raise exception 'لا يوجد ما يُفوتر — استلم البضاعة أولاً'; end if;
  -- the VAT printed on the supplier's invoice (rounding differs from line to line); more than the tolerance is a wrong rate, not a rounding
  if vtot is not null then
    if cur is not null then vtot := round(vtot * rt, 2); end if;
    if vtot <> v_vat then
      if big is null or abs(vtot - v_vat) > s.vat_tol then raise exception 'ضريبة الفاتورة % والمحسوبة %: الفرق أكبر من المسموح (%)، راجع نسبة الضريبة في الأمر', vtot, v_vat, s.vat_tol; end if;
      update public.purchase_bill_lines set vat = vat + vtot - v_vat where id = big; v_vat := vtot;
    end if;
  end if;
  update public.purchase_bills set subtotal = sub, vat = v_vat, total = sub + v_vat, currency = cur, fx_rate = rt, fx_total = case when cur is not null then fxt + round(v_vat / rt, 2) end,
    match_hold = hold, match_note = case when hold then left('سعر الفاتورة أعلى من الأمر — ' || array_to_string(notes, '، '), 500) end where id = bid;
  for k in select jsonb_object_keys(dr) loop
    if (dr->>k)::numeric > 0 then jl := jl || jsonb_build_array(jsonb_build_object('a', k, 'd', (dr->>k)::numeric)); elsif (dr->>k)::numeric < 0 then jl := jl || jsonb_build_array(jsonb_build_object('a', k, 'c', -(dr->>k)::numeric)); end if; end loop;
  jl := jl || jsonb_build_array(jsonb_build_object('a','1400','d',v_vat), jsonb_build_object('a','2100','c',sub + v_vat));
  perform public.ensure_grni(o.company_id);
  perform public.post_journal(o.company_id, d, 'فاتورة مشتريات ' || no || ' — أمر ' || o.no, 'purchase', bid, jl);
  if not exists(select 1 from public.purchase_order_lines where order_id = o.id and billed < qty) then
    update public.purchase_orders set status = 'closed', updated_at = now() where id = o.id; end if;
  return bid;
end $$;
-- above the tolerance the bill waits for a second person before it is paid
select public.b6_patch('public.purchase_appr_trg()', array[
  'if po.appr = ''approved'' and new.total <= po.total + 0.01 then lim := null; end if; end if;', 'if po.appr = ''approved'' and new.total <= po.total + 0.01 then lim := null; end if; end if;
    if new.match_hold then nr := 1; end if;']);
drop function public.po_match(uuid);
create function public.po_match(p_order uuid) returns table(line_id bigint, label text, ordered numeric, received numeric, billed numeric, po_price numeric, bill_price numeric, issue text, variance numeric, currency text)
language plpgsql stable security definer set search_path = public as $$
declare o public.purchase_orders;
begin
  select * into o from public.purchase_orders where id = p_order;
  if not found or not public.fin_can(o.company_id, 'purch') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  select l.id, coalesce(i.name, l.description, l.account_code), l.qty, l.received, l.billed, coalesce(l.fx_price, l.unit_price), bp.p,
    case when l.billed > l.received and i.type = 'stock' then 'billed_over_received'
         when bp.p is not null and abs(bp.p - coalesce(l.fx_price, l.unit_price)) > 0.009 then 'price_diff'
         when l.received < l.qty and o.status = 'closed' then 'short_received'
         when l.billed < l.received then 'not_billed' else null end,
    round((bp.p - coalesce(l.fx_price, l.unit_price)) * bp.q, 2), o.currency
    from public.purchase_order_lines l left join public.items i on i.id = l.item_id
    left join lateral (select round(sum(case when o.currency is null then bl.amount else bl.fx_price * bl.qty end) / nullif(sum(bl.qty), 0), 2) p, sum(bl.qty) q from public.purchase_bill_lines bl
                         join public.purchase_bills pb on pb.id = bl.bill_id and pb.status = 'posted' where bl.order_line = l.id) bp on true
   where l.order_id = p_order order by l.id;
end $$;
-- the supplier reads his order in its own currency
select public.b6_patch('public.supplier_portal_view(text)', array['''total'', o.total,', '''total'', coalesce(o.fx_total, o.total), ''currency'', o.currency,', '''price'', l.unit_price,', '''price'', coalesce(l.fx_price, l.unit_price),']);

-- 4c. completion certificates for services bought outside projects (cleaning, guarding, maintenance)
create table public.service_certs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade, no text not null, order_id uuid not null references public.purchase_orders(id), party_id uuid not null references public.parties(id),
  date date not null, period_from date, period_to date, status text not null default 'pending' check (status in ('pending','approved','rejected','void')),
  note text check (length(note) <= 1000), rating int check (rating between 1 and 5), verifier uuid, total numeric(14,2) not null default 0, deductions numeric(14,2) not null default 0,
  created_by uuid default auth.uid(), created_by_name text, created_at timestamptz not null default now(), decided_by uuid, decided_by_name text, decided_at timestamptz, decision_note text check (length(decision_note) <= 500),
  unique (company_id, no), check (period_to is null or period_from is null or period_to >= period_from)
);
create index service_certs_order on public.service_certs(order_id);
create index service_certs_party on public.service_certs(party_id);
create table public.service_cert_lines (
  id bigint generated always as identity primary key, cert_id uuid not null references public.service_certs(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade,
  order_line bigint not null references public.purchase_order_lines(id), qty numeric(14,3) not null check (qty > 0), gross numeric(14,2) not null, deduct numeric(14,2) not null default 0 check (deduct >= 0), reason text check (length(reason) <= 300)
);
create index service_cert_lines_c on public.service_cert_lines(cert_id);
create index service_cert_lines_co on public.service_cert_lines(company_id);
create index service_cert_lines_ol on public.service_cert_lines(order_line);
create or replace function public.cert_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.purchase_orders; l jsonb; ol public.purchase_order_lines; q numeric; g numeric; dd numeric; cid uuid; pend numeric; v uuid := nullif(p_doc->>'verifier', '')::uuid; tot numeric := 0; td numeric := 0;
begin
  if not (public.fin_can(p_company, 'purch') or public.fin_can(p_company, 'stock')) then raise exception 'غير مصرح: تحتاج صلاحية المشتريات أو المخزون' using errcode = '42501'; end if;
  select * into o from public.purchase_orders where id = (p_doc->>'order')::uuid and company_id = p_company for update;
  if not found or not public.branch_ok(p_company, o.branch_id) then raise exception 'الأمر غير موجود'; end if;
  if o.status <> 'open' then raise exception 'الأمر ليس مفتوحاً'; end if;
  if o.appr in ('pending','rejected') then raise exception 'أمر الشراء بانتظار الاعتماد'; end if;
  if not o.needs_cert then raise exception 'هذا الأمر يُفوتر دون شهادة إنجاز؛ فعّلها من تعديل الأمر'; end if;
  if v is not null and not exists(select 1 from public.members where company_id = p_company and user_id = v) then raise exception 'المستخدم ليس في منشأتك'; end if;
  if v = (select auth.uid()) then raise exception 'يعتمد الشهادة شخص غير من أعدّها'; end if;
  insert into public.service_certs(company_id, no, order_id, party_id, date, period_from, period_to, note, rating, verifier, created_by_name)
  values (p_company, public.next_doc_no(p_company, 'SES'), o.id, o.party_id, coalesce(nullif(p_doc->>'date', '')::date, public.riyadh_today()), nullif(p_doc->>'from', '')::date, nullif(p_doc->>'to', '')::date, left(nullif(btrim(coalesce(p_doc->>'note', '')), ''), 1000),
          nullif(p_doc->>'rating', '')::int, v, public.signer_name(p_company)) returning id into cid;
  for l in select * from jsonb_array_elements(coalesce(p_doc->'lines', '[]')) loop
    q := nullif(l->>'qty', '')::numeric; continue when q is null or q = 0;
    if q < 0 then raise exception 'الكمية لا تكون سالبة'; end if;
    select * into ol from public.purchase_order_lines where id = (l->>'line')::bigint and order_id = o.id;
    if not found then raise exception 'بند غير موجود في الأمر'; end if;
    if exists(select 1 from public.items where id = ol.item_id and type = 'stock') then raise exception 'الأصناف المخزنية تُستلم بسند استلام لا بشهادة إنجاز'; end if;
    select coalesce(sum(cl.qty), 0) into pend from public.service_cert_lines cl join public.service_certs c on c.id = cl.cert_id where cl.order_line = ol.id and c.status = 'pending' and c.id <> cid;
    if ol.cert_qty + pend + q > ol.qty then raise exception 'المتبقي للشهادة من البند % فقط', ol.qty - ol.cert_qty - pend; end if;
    g := round(ol.amount * q / ol.qty, 2); dd := round(coalesce(nullif(l->>'deduct', '')::numeric, 0), 2);
    if dd < 0 or dd > g then raise exception 'الحسم أكبر من قيمة العمل المنجز'; end if;
    if dd > 0 and length(btrim(coalesce(l->>'reason', ''))) < 3 then raise exception 'اكتب سبب الحسم'; end if;
    insert into public.service_cert_lines(cert_id, company_id, order_line, qty, gross, deduct, reason) values (cid, p_company, ol.id, q, g, dd, left(nullif(btrim(coalesce(l->>'reason', '')), ''), 300));
    tot := tot + g - dd; td := td + dd;
  end loop;
  if not exists(select 1 from public.service_cert_lines where cert_id = cid) then raise exception 'أدخل كمية منجزة لبند واحد على الأقل'; end if;
  update public.service_certs set total = tot, deductions = td where id = cid;
  return cid;
end $$;
create or replace function public.cert_decide(p_cert uuid, p_ok boolean, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.service_certs; l record;
begin
  select * into c from public.service_certs where id = p_cert;
  if not found or not public.is_member(c.company_id) or not coalesce(c.verifier = (select auth.uid()) or public.has_role(c.company_id, array['owner','admin','finance']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform 1 from public.purchase_orders where id = c.order_id for update;
  select * into c from public.service_certs where id = p_cert for update;
  if c.status <> 'pending' then raise exception 'سبق البت في الشهادة'; end if;
  if c.created_by = (select auth.uid()) and not public.has_role(c.company_id, array['owner']) then raise exception 'يعتمد الشهادة شخص غير من أعدّها'; end if;
  if not p_ok and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  if p_ok then for l in select * from public.service_cert_lines where cert_id = c.id loop
    update public.purchase_order_lines set cert_qty = cert_qty + l.qty, cert_value = cert_value + l.gross - l.deduct where id = l.order_line; end loop; end if;
  update public.service_certs set status = case when p_ok then 'approved' else 'rejected' end, decided_by = (select auth.uid()), decided_by_name = public.signer_name(c.company_id), decided_at = now(), decision_note = left(nullif(btrim(coalesce(p_note, '')), ''), 500) where id = c.id;
end $$;
create or replace function public.cert_void(p_cert uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.service_certs; l record;
begin
  select * into c from public.service_certs where id = p_cert;
  if not found or not public.has_role(c.company_id, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform 1 from public.purchase_orders where id = c.order_id for update;
  select * into c from public.service_certs where id = p_cert for update;
  if c.status not in ('pending','approved') then raise exception 'الشهادة ليست سارية'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب الإلغاء'; end if;
  if c.status = 'approved' then for l in select cl.*, ol.billed, ol.cert_qty from public.service_cert_lines cl join public.purchase_order_lines ol on ol.id = cl.order_line where cl.cert_id = c.id loop
    if l.cert_qty - l.qty < l.billed then raise exception 'فُوتر العمل في هذه الشهادة، فلا تُلغى'; end if;
    update public.purchase_order_lines set cert_qty = cert_qty - l.qty, cert_value = cert_value - (l.gross - l.deduct) where id = l.order_line; end loop; end if;
  update public.service_certs set status = 'void', decision_note = left(btrim(p_reason), 500), decided_by = (select auth.uid()), decided_by_name = public.signer_name(c.company_id), decided_at = now() where id = c.id;
end $$;
-- the certificates I may see: the buyers', and the ones waiting for me (without prices of anything else)
create or replace function public.certs_list(p_company uuid, p_order uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare al boolean;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  al := public.fin_can(p_company, 'purch') or public.fin_can(p_company, 'stock') or public.has_role(p_company, array['owner','admin','finance']);
  return coalesce((select jsonb_agg(x order by x->>'created_at' desc) from (select to_jsonb(c) || jsonb_build_object('order_no', o.no, 'supplier', p.name, 'mine', coalesce(c.verifier = (select auth.uid()), false),
      'can_decide', c.status = 'pending' and coalesce(c.verifier = (select auth.uid()) or public.has_role(p_company, array['owner','admin','finance']), false) and (c.created_by is distinct from (select auth.uid()) or public.has_role(p_company, array['owner'])),
      'lines', (select jsonb_agg(jsonb_build_object('desc', coalesce(l.description, i.name, a.name, l.account_code), 'qty', cl.qty, 'of', l.qty, 'gross', cl.gross, 'deduct', cl.deduct, 'reason', cl.reason) order by cl.id)
                  from public.service_cert_lines cl join public.purchase_order_lines l on l.id = cl.order_line left join public.items i on i.id = l.item_id left join public.accounts a on a.company_id = p_company and a.code = l.account_code where cl.cert_id = c.id)) x
     from public.service_certs c join public.purchase_orders o on o.id = c.order_id join public.parties p on p.id = c.party_id
    where c.company_id = p_company and (p_order is null or c.order_id = p_order) and ((al and public.branch_ok(p_company, o.branch_id)) or coalesce(c.verifier = (select auth.uid()), false)) order by c.created_at desc limit 300) z), '[]');
end $$;

-- 4d. purchase requests from the item list: «sku» is an item of the list (the catalogue keeps its own key «item», with its agreed price)
select public.b6_patch('public.purchase_request_check()', array[
  'd := trim(coalesce(l->>''desc'', ''''));', 'if nullif(l->>''sku'', '''') is not null then
        if not exists(select 1 from public.items where id = (l->>''sku'')::uuid and company_id = new.company_id and coalesce(active, true)) then raise exception ''الصنف غير موجود''; end if;
        l := l || jsonb_build_object(''desc'', coalesce(nullif(btrim(coalesce(l->>''desc'', '''')), ''''), (select name from public.items where id = (l->>''sku'')::uuid)));
      end if;
      d := trim(coalesce(l->>''desc'', ''''));',
  'ls := ls || jsonb_build_object(''desc'', left(d, 200), ''qty'', q, ''price'', round(p, 2));', 'ls := ls || (jsonb_build_object(''desc'', left(d, 200), ''qty'', q, ''price'', round(p, 2)) || case when nullif(l->>''sku'', '''') is not null then jsonb_build_object(''sku'', l->>''sku'') else ''{}''::jsonb end);']);
-- a requester sees the names and units of the items, never quantities or prices
create or replace function public.pr_items(p_company uuid, p_q text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare k text := '%' || replace(replace(btrim(coalesce(p_q, '')), '%', ''), '_', '') || '%';
begin
  if not (public.is_member(p_company) and (coalesce(public.purchase_allowed(p_company, public.my_employee(p_company)), false) or public.fin_can(p_company, 'purch'))) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'code', code, 'name', name, 'name_en', name_en, 'unit', unit) order by code) from (select * from public.items where company_id = p_company and coalesce(active, true)
     and (name ilike k or code ilike k or name_en ilike k or barcode ilike k) order by code limit 30) i), '[]');
end $$;
-- purchasing or finance names the item or the expense account of a free-text line, before or after the approval
create or replace function public.pr_classify(p_request uuid, p_lines jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare r public.requests; l jsonb; i int; ls jsonb; x jsonb;
begin
  select * into r from public.requests where id = p_request for update;
  if not found or r.kind <> 'purchase' or not (public.fin_can(r.company_id, 'purch') or public.has_role(r.company_id, array['owner','admin','finance'])) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not public.emp_branch_ok(r.company_id, r.employee_id) then raise exception 'الطلب غير موجود'; end if;
  if r.status not in ('pending','approved') or coalesce((r.payload->>'catalog')::boolean, false) then raise exception 'لا يُصنَّف هذا الطلب'; end if;
  if exists(select 1 from public.purchase_orders where request_id = r.id and status <> 'cancelled') then raise exception 'صدر أمر شراء لهذا الطلب من قبل'; end if;
  ls := r.payload->'lines';
  for l in select * from jsonb_array_elements(coalesce(p_lines, '[]')) loop
    i := (l->>'i')::int; x := ls->i;
    if i is null or i < 0 or x is null then raise exception 'بند غير موجود في الطلب'; end if;
    if nullif(x->>'item', '') is not null then continue; end if;   -- a catalogue line has its agreement
    x := x - 'sku' - 'acct';
    if nullif(l->>'sku', '') is not null then
      if not exists(select 1 from public.items where id = (l->>'sku')::uuid and company_id = r.company_id) then raise exception 'الصنف غير موجود'; end if; x := x || jsonb_build_object('sku', l->>'sku');
    elsif nullif(l->>'acct', '') is not null then
      if not exists(select 1 from public.accounts where company_id = r.company_id and code = l->>'acct' and not is_header and type in ('exp','asset') and code not in ('1100','1110','1120','1200','1300','1400') and coalesce(parent_code, '') <> '1100') then raise exception 'اختر صنفاً أو حساب مصروف صالحاً'; end if;
      x := x || jsonb_build_object('acct', l->>'acct'); end if;
    ls := jsonb_set(ls, array[i::text], x);
  end loop;
  update public.requests set payload = jsonb_set(payload, '{lines}', ls) || jsonb_build_object('classified_by', public.signer_name(r.company_id)) where id = r.id;
end $$;
-- the budget of a purchase request, account by account once its lines are classified (stock items are not an expense yet)
create or replace function public.pr_budget_x(p_company uuid, p_emp uuid, p_lines jsonb, p_date date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare g record; b jsonb; res jsonb := '[]'; cc uuid := (select cost_center_id from public.employees where id = p_emp);
begin
  for g in select a, sum(v) v from (select case when nullif(x->>'acct', '') is not null then x->>'acct' when i.type = 'service' then '5500' when i.type = 'stock' then '1300' end a,
                    round(coalesce((x->>'qty')::numeric, 0) * coalesce((x->>'price')::numeric, 0), 2) v from jsonb_array_elements(coalesce(p_lines, '[]')) x left join public.items i on i.id = nullif(x->>'sku', '')::uuid) z group by a loop
    if g.a = '1300' then res := res || jsonb_build_object('account', '1300', 'amount', g.v, 'over', false, 'stock', true); continue; end if;
    b := public.budget_position(p_company, cc, g.a, g.v, p_date);
    res := res || (coalesce(b, '{}'::jsonb) || jsonb_build_object('account', g.a, 'name', (select name from public.accounts where company_id = p_company and code = g.a), 'amount', g.v));
  end loop;
  return res;
end $$;
create or replace function public.pr_budget(p_request uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r public.requests;
begin
  select * into r from public.requests where id = p_request;
  if not found or r.kind <> 'purchase' or not (public.fin_can(r.company_id, 'purch') or public.fin_can(r.company_id, 'reports') or public.has_role(r.company_id, array['owner','admin','finance'])) then return '[]'; end if;
  return public.pr_budget_x(r.company_id, r.employee_id, r.payload->'lines', coalesce(r.from_date, current_date));
end $$;
select public.b6_patch('public.requests_budget_guard()', array[
  'if new.status = ''approved'' and old.status is distinct from ''approved'' and new.kind in (', 'if new.status = ''approved'' and old.status is distinct from ''approved'' and new.kind = ''purchase'' and coalesce(new.payload->>''capex'', '''') <> ''true''
     and exists(select 1 from jsonb_array_elements(coalesce(new.payload->''lines'', ''[]'')) x where x ? ''sku'' or x ? ''acct'') and (select budget_block from public.companies where id = new.company_id) then
    -- classified lines (0308): each account against its own budget
    select x into b from jsonb_array_elements(public.pr_budget_x(new.company_id, new.employee_id, new.payload->''lines'', coalesce(new.from_date, current_date))) x where coalesce((x->>''over'')::boolean, false) limit 1;
    if b is not null then raise exception ''الطلب يتجاوز الموازنة (المتبقي % ريال) — منشأتك تمنع اعتماد ما يتجاوزها'', round((b->>''remaining'')::numeric, 2); end if;
    return new;
  end if;
  if new.status = ''approved'' and old.status is distinct from ''approved'' and new.kind in (']);

-- 4e. letters of credit with their order and shipment
alter table public.letters_of_credit add column if not exists latest_ship date, add column if not exists tolerance_pct numeric(5,2) check (tolerance_pct between 0 and 100), add column if not exists incoterm text check (length(incoterm) <= 40),
  add column if not exists shipped_on date, add column if not exists eta date, add column if not exists bl_no text check (length(bl_no) <= 60), add column if not exists docs jsonb not null default '[]';
create table public.lc_amendments (
  id bigint generated always as identity primary key, lc_id uuid not null references public.letters_of_credit(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade,
  seq int not null, amount_before numeric(16,2) not null, amount_after numeric(16,2) not null, expiry_before date not null, expiry_after date not null, ship_before date, ship_after date, fee numeric(16,2) not null default 0, margin_add numeric(16,2) not null default 0, reason text not null check (length(btrim(reason)) between 3 and 500),
  entry_id uuid, by_user uuid default auth.uid(), by_name text, at timestamptz not null default now()
);
create index lc_amendments_lc on public.lc_amendments(lc_id);
create index lc_amendments_co on public.lc_amendments(company_id);
create or replace function public.lc_track_set(p_lc uuid, p_doc jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare l public.letters_of_credit; po public.purchase_orders; x jsonb;
begin
  select * into l from public.letters_of_credit where id = p_lc for update;
  if not found or not (public.fin_can(l.company_id, 'jepost') or public.fin_can(l.company_id, 'purch')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_doc ? 'order' then
    if nullif(p_doc->>'order', '') is not null then
      select * into po from public.purchase_orders where id = (p_doc->>'order')::uuid and company_id = l.company_id;
      if not found or not public.branch_ok(l.company_id, po.branch_id) then raise exception 'أمر الشراء غير موجود'; end if;
      if l.party_id is not null and po.party_id <> l.party_id then raise exception 'أمر الشراء لمورد آخر'; end if;
      if coalesce(po.currency, 'SAR') <> l.currency then raise exception 'عملة الاعتماد % وعملة أمر الشراء %', l.currency, coalesce(po.currency, 'SAR'); end if;
    end if;
    update public.letters_of_credit set order_id = nullif(p_doc->>'order', '')::uuid, party_id = coalesce(party_id, po.party_id) where id = l.id;
  end if;
  if p_doc ? 'docs' then
    if jsonb_typeof(p_doc->'docs') <> 'array' or jsonb_array_length(p_doc->'docs') > 30 then raise exception 'المستندات حتى 30'; end if;
    for x in select * from jsonb_array_elements(p_doc->'docs') loop if length(btrim(coalesce(x->>'name', ''))) not between 2 and 120 then raise exception 'اكتب اسم المستند'; end if; end loop;
  end if;
  update public.letters_of_credit set
    latest_ship = case when p_doc ? 'latest_ship' then nullif(p_doc->>'latest_ship', '')::date else latest_ship end, tolerance_pct = case when p_doc ? 'tolerance_pct' then nullif(p_doc->>'tolerance_pct', '')::numeric else tolerance_pct end,
    incoterm = case when p_doc ? 'incoterm' then left(nullif(btrim(p_doc->>'incoterm'), ''), 40) else incoterm end, shipped_on = case when p_doc ? 'shipped_on' then nullif(p_doc->>'shipped_on', '')::date else shipped_on end,
    eta = case when p_doc ? 'eta' then nullif(p_doc->>'eta', '')::date else eta end, bl_no = case when p_doc ? 'bl_no' then left(nullif(btrim(p_doc->>'bl_no'), ''), 60) else bl_no end,
    docs = case when p_doc ? 'docs' then (select coalesce(jsonb_agg(jsonb_build_object('name', btrim(d->>'name'), 'on', nullif(d->>'on', ''))), '[]') from jsonb_array_elements(p_doc->'docs') d) else docs end where id = l.id;
end $$;
create or replace function public.lc_amend(p_lc uuid, p_doc jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare l public.letters_of_credit; a numeric; e date; s date; fe numeric := round(coalesce(nullif(p_doc->>'fee', '')::numeric, 0), 2); mg numeric := round(coalesce(nullif(p_doc->>'margin_add', '')::numeric, 0), 2); ls jsonb := '[]'; jid uuid; td date := public.riyadh_today();
begin
  select * into l from public.letters_of_credit where id = p_lc for update;
  if not found then raise exception 'الاعتماد غير موجود'; end if;
  perform public.require_fin(l.company_id, 'jepost'); perform public.need_all_branches(l.company_id);
  if l.status <> 'open' then raise exception 'الاعتماد مغلق'; end if;
  if length(btrim(coalesce(p_doc->>'reason', ''))) < 3 then raise exception 'اكتب سبب التعديل'; end if;
  a := coalesce(nullif(p_doc->>'amount', '')::numeric, l.amount); e := coalesce(nullif(p_doc->>'expiry', '')::date, l.expiry); s := coalesce(nullif(p_doc->>'latest_ship', '')::date, l.latest_ship);
  if a <= 0 or fe < 0 or mg < 0 then raise exception 'المبلغ يجب أن يكون أكبر من صفر'; end if;
  if e < l.opened_on or (s is not null and s > e) then raise exception 'آخر موعد للشحن قبل انتهاء الاعتماد'; end if;
  if fe + mg > 0 then
    if fe + mg > public.account_balance(l.company_id, l.bank_account, td) then raise exception 'الرصيد المتاح %', public.account_balance(l.company_id, l.bank_account, td); end if;
    if mg > 0 then ls := ls || jsonb_build_array(jsonb_build_object('a','1815','d',mg), jsonb_build_object('a',l.bank_account,'c',mg)); end if;
    if fe > 0 then ls := ls || jsonb_build_array(jsonb_build_object('a',l.fee_account,'d',fe), jsonb_build_object('a',l.bank_account,'c',fe)); end if;
    jid := public.post_journal(l.company_id, td, 'تعديل الاعتماد المستندي ' || l.no, 'treasury', l.id, ls);
  end if;
  insert into public.lc_amendments(lc_id, company_id, seq, amount_before, amount_after, expiry_before, expiry_after, ship_before, ship_after, fee, margin_add, reason, entry_id, by_name)
  values (l.id, l.company_id, (select count(*) + 1 from public.lc_amendments where lc_id = l.id), l.amount, round(a, 2), l.expiry, e, l.latest_ship, s, fe, mg, btrim(p_doc->>'reason'), jid, public.signer_name(l.company_id));
  update public.letters_of_credit set amount = round(a, 2), expiry = e, latest_ship = s, fees = fees + fe, margin = margin + mg where id = l.id;
end $$;
-- the letter of credit beside its order, receipts and bills (purchasing sees the credit of its own order, not the treasury)
create or replace function public.lc_list(p_company uuid, p_order uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare tr boolean := public.fin_can(p_company, 'je') or public.fin_can(p_company, 'reports');
begin
  if not (tr or public.fin_can(p_company, 'purch')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(to_jsonb(l) - case when tr then '{}'::text[] else array['margin','fees','fee_account','bank_account','open_entry','close_entry'] end || jsonb_build_object('supplier', p.name, 'order_no', o.no, 'order_total', coalesce(o.fx_total, o.total), 'order_currency', coalesce(o.currency, 'SAR'),
      'received', (select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'no', g.no, 'date', g.date) order by g.date), '[]') from public.goods_receipts g where g.order_id = o.id and g.status = 'posted'),
      'bills', (select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'no', b.no, 'ref', b.supplier_ref, 'total', coalesce(b.fx_total, b.total)) order by b.date), '[]') from public.purchase_bills b where b.order_id = o.id and b.status = 'posted'),
      'billed', (select coalesce(sum(coalesce(b.fx_total, b.total)), 0) from public.purchase_bills b where b.order_id = o.id and b.status = 'posted'),
      'amendments', (select coalesce(jsonb_agg(to_jsonb(a) - 'company_id' order by a.seq), '[]') from public.lc_amendments a where a.lc_id = l.id)) order by l.opened_on desc)
    from public.letters_of_credit l left join public.parties p on p.id = l.party_id left join public.purchase_orders o on o.id = l.order_id
   where l.company_id = p_company and (p_order is null or l.order_id = p_order) and (tr or (l.order_id is not null and public.branch_ok(p_company, o.branch_id)))), '[]');
end $$;

-- ================= 5. manufacturing =================
alter table public.production_orders drop constraint production_orders_status_check;
alter table public.production_orders add constraint production_orders_status_check check (status in ('planned','open','in_progress','done','closed','cancelled'));   -- open = confirmed
alter table public.production_orders add column if not exists started_at timestamptz, add column if not exists closed_on date, add column if not exists closed_by_name text, add column if not exists labor_cost numeric(14,2),
  add column if not exists cancel_reason text check (length(cancel_reason) <= 300);
-- how the operations of the routing are charged: as before (a fixed amount per batch), the planned minutes, or the minutes really worked
alter table public.boms add column if not exists cost_src text not null default 'fixed' check (cost_src in ('fixed','planned','actual'));
alter table public.routing_steps add column if not exists qc_template_id uuid references public.qc_templates(id) on delete set null;
create index if not exists routing_steps_qc on public.routing_steps(qc_template_id);
create or replace function public.routing_qc_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if new.qc_template_id is not null and not exists(select 1 from public.qc_templates where id = new.qc_template_id and company_id = new.company_id) then raise exception 'النموذج غير موجود'; end if;
  return new;
end $$;
create trigger routing_qc_guard before insert or update of qc_template_id on public.routing_steps for each row execute function public.routing_qc_guard();
alter table public.mo_op_logs add column if not exists employee_id uuid references public.employees(id), add column if not exists worked_on date, add column if not exists by_name text,
  add column if not exists voided_at timestamptz, add column if not exists void_reason text check (length(void_reason) <= 200), add column if not exists voided_by uuid;
create index if not exists mo_op_logs_emp on public.mo_op_logs(employee_id, worked_on);
create index if not exists mo_op_logs_mo on public.mo_op_logs(mo_id);
-- the cost of each entry; no grants: an hour's cost on the «wage» basis would show what a person earns
create table public.mo_op_costs (
  log_id bigint primary key references public.mo_op_logs(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade, center_rate numeric(12,4) not null default 0, labor_rate numeric(12,4) not null default 0
);
create index mo_op_costs_co on public.mo_op_costs(company_id);

select public.b6_patch('public.bom_save(uuid, uuid, jsonb)', array[
  'if ci.track_serial or ci.track_expiry then raise exception ''المكوّن «%» يتتبع أرقاما تسلسلية أو تواريخ صلاحية — لا يُستهلك في التصنيع هنا بعد'', ci.name; end if;', 'if ci.track_serial then raise exception ''المكوّن «%» يتتبع أرقاما تسلسلية، ولا يُستهلك في التصنيع هنا بعد'', ci.name; end if;',
  'if n = 0 then raise', 'if p ? ''cost_src'' then update public.boms set cost_src = p->>''cost_src'' where id = bid; end if;
  if n = 0 then raise']);

drop function public.mo_needs(uuid);
create function public.mo_needs(p_id uuid) returns table(item_id uuid, code text, name text, unit text, need numeric, available numeric, avg_cost numeric, track_expiry boolean)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare o public.production_orders; b public.boms;
begin
  select * into o from public.production_orders where id = p_id;
  if not found or not (public.fin_can(o.company_id, 'stock') or public.fin_can(o.company_id, 'purch')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.warehouse_id is not null and not public.wh_ok(o.warehouse_id) then raise exception 'المستودع غير موجود'; end if;
  select * into b from public.boms where company_id = o.company_id and item_id = o.item_id;
  return query select i.id, i.code, i.name, i.unit, round(sum(l.qty * o.qty / b.output_qty * (1 + l.scrap_pct / 100)), 3),
    -- what may be used today: not on hold, not expired
    public.wh_free(i.id, o.warehouse_id) - case when i.track_expiry then coalesce((select sum(sb.qty) from public.stock_batches sb where sb.item_id = i.id and sb.warehouse_id = o.warehouse_id and sb.qty > 0 and sb.expiry < public.riyadh_today()
        and not exists(select 1 from public.stock_holds h where h.item_id = sb.item_id and h.warehouse_id = sb.warehouse_id and h.status = 'open' and h.batch is not distinct from sb.batch and h.expiry is not distinct from sb.expiry)), 0) else 0 end,
    round(public.stock_unit_cost(i.id, o.warehouse_id), 4), i.track_expiry
    from public.bom_lines l join public.items i on i.id = l.item_id where l.bom_id = b.id group by i.id, i.code, i.name, i.unit, i.track_expiry order by i.name;
end $$;
create or replace function public.mo_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare id_ uuid := nullif(p->>'id', '')::uuid; it uuid := nullif(p->>'item', '')::uuid; q numeric := (p->>'qty')::numeric; o public.production_orders; d date := coalesce(nullif(p->>'date', '')::date, current_date); x date := nullif(p->>'expiry', '')::date; w uuid;
begin
  perform public.require_fin(p_company, 'stock');
  if q is null or q <= 0 then raise exception 'أدخل الكمية'; end if;
  if x is not null and x <= d then raise exception 'تاريخ الانتهاء بعد تاريخ الإنتاج'; end if;
  if id_ is not null then
    select * into o from public.production_orders where id = id_ and company_id = p_company for update;
    if not found or not public.wh_ok(o.warehouse_id) then raise exception 'أمر الإنتاج غير موجود'; end if;
    if o.status not in ('planned','open') then raise exception 'يُعدَّل الأمر قبل بدء تنفيذه'; end if;
    update public.production_orders set qty = q, planned_date = d, batch = left(nullif(btrim(coalesce(p->>'batch', '')), ''), 60), expiry = x, note = nullif(btrim(coalesce(p->>'note', '')), '') where id = id_;
    return id_;
  end if;
  if not exists(select 1 from public.boms where company_id = p_company and item_id = it) then raise exception 'عرّف مكوّنات الصنف أولا'; end if;
  w := public.wh_use(p_company, p->>'warehouse');
  insert into public.production_orders(company_id, no, item_id, qty, warehouse_id, planned_date, note, status, batch, expiry)
  values (p_company, public.next_doc_no(p_company, 'MO'), it, q, w, d, nullif(btrim(coalesce(p->>'note', '')), ''), case when coalesce((p->>'planned')::boolean, false) then 'planned' else 'open' end, left(nullif(btrim(coalesce(p->>'batch', '')), ''), 60), x)
  returning id into id_;
  return id_;
end $$;
-- planned → confirmed → in progress; done → closed (nothing more is written on it)
create or replace function public.mo_step(p_id uuid, p_to text) returns void
language plpgsql security definer set search_path = public as $$
declare o public.production_orders;
begin
  select * into o from public.production_orders where id = p_id for update;
  if not found or not public.wh_ok(o.warehouse_id) then raise exception 'أمر الإنتاج غير موجود'; end if;
  perform public.require_fin(o.company_id, 'stock');
  if p_to = 'open' and o.status = 'planned' then update public.production_orders set status = 'open' where id = p_id;
  elsif p_to = 'in_progress' and o.status = 'open' then update public.production_orders set status = 'in_progress', started_at = now() where id = p_id;
  elsif p_to = 'closed' and o.status = 'done' then
    if exists(select 1 from public.stock_holds where ref_id = o.id and status = 'open') then raise exception 'كمية من هذا الأمر محجوزة للجودة: ابتّ فيها قبل الإقفال'; end if;
    update public.production_orders set status = 'closed', closed_on = public.riyadh_today(), closed_by_name = public.signer_name(o.company_id) where id = p_id;
  else raise exception 'لا ينتقل الأمر إلى هذه الحالة'; end if;
end $$;
select public.b6_patch('public.mo_cancel(uuid)', array['if o.status <> ''open'' then raise exception ''أمر الإنتاج ليس مفتوحا''; end if;', 'if o.status not in (''planned'',''open'',''in_progress'') then raise exception ''أمر الإنتاج ليس مفتوحا''; end if;
  if not public.wh_ok(o.warehouse_id) then raise exception ''أمر الإنتاج غير موجود''; end if;']);

-- the cost of the operations of an order (pure part: minutes × rate)
create or replace function public.mo_routing_cost(p_mo uuid, p_src text) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare o public.production_orders; b public.boms;
begin
  select * into o from public.production_orders where id = p_mo; select * into b from public.boms where company_id = o.company_id and item_id = o.item_id;
  if p_src = 'planned' then return coalesce((select round(sum(s.minutes * o.qty / b.output_qty / 60 * w.cost_per_hour), 2) from public.routing_steps s join public.work_centers w on w.id = s.work_center_id where s.bom_id = b.id), 0); end if;
  return coalesce((select round(sum(l.minutes / 60 * (c.center_rate + c.labor_rate)), 2) from public.mo_op_logs l join public.mo_op_costs c on c.log_id = l.id where l.mo_id = p_mo and l.voided_at is null), 0);
end $$;
drop function public.mo_op_log(uuid, uuid, numeric, text);
create function public.mo_op_log(p_mo uuid, p_step uuid, p_minutes numeric, p_note text default null, p_emp uuid default null, p_date date default null) returns void
language plpgsql security definer set search_path = public as $$
declare o public.production_orders; b public.boms; w public.work_centers; d date := coalesce(p_date, public.riyadh_today()); lid bigint; tot numeric; basis text;
begin
  select * into o from public.production_orders where id = p_mo for update;
  if not found or not public.fin_can(o.company_id, 'stock') or not public.wh_ok(o.warehouse_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.status = 'cancelled' then raise exception 'الأمر ملغى'; end if;
  if o.status = 'closed' then raise exception 'الأمر مقفل'; end if;
  if o.status = 'planned' then raise exception 'أكّد الأمر قبل تسجيل الوقت'; end if;
  select b1.* into b from public.boms b1 where b1.company_id = o.company_id and b1.item_id = o.item_id;
  select w1.* into w from public.routing_steps s join public.work_centers w1 on w1.id = s.work_center_id where s.id = p_step and s.bom_id = b.id;
  if not found then raise exception 'المرحلة ليست من مسار هذا الصنف'; end if;
  if b.cost_src = 'actual' and o.status = 'done' then raise exception 'رُحّلت تكلفة الأمر على الوقت المسجل، فلا يُضاف وقت بعد إنهائه'; end if;
  if coalesce(p_minutes, 0) <= 0 or p_minutes > 100000 then raise exception 'الدقائق غير صحيحة'; end if;
  if d > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  basis := (public.supply_cfg(o.company_id)).labor_basis;
  if p_emp is not null then
    if not exists(select 1 from public.employees where id = p_emp and company_id = o.company_id and hire_date <= d and (end_date is null or end_date >= d)) then raise exception 'الموظف ليس على رأس العمل في هذا التاريخ'; end if;
    if p_minutes > 1440 then raise exception 'اليوم 1440 دقيقة'; end if;
    select coalesce(sum(minutes), 0) into tot from public.mo_op_logs where employee_id = p_emp and worked_on = d and voided_at is null;
    if tot + p_minutes > 1440 then raise exception 'مجموع دقائق الموظف في هذا اليوم يتجاوز 1440'; end if;
  elsif basis = 'wage' and b.cost_src = 'actual' then raise exception 'اختر الموظف: التكلفة على أجر الموظف الفعلي'; end if;
  insert into public.mo_op_logs(company_id, mo_id, step_id, minutes, note, employee_id, worked_on, by_name) values (o.company_id, o.id, p_step, p_minutes, nullif(left(btrim(coalesce(p_note, '')), 200), ''), p_emp, d, public.signer_name(o.company_id)) returning id into lid;
  insert into public.mo_op_costs(log_id, company_id, center_rate, labor_rate) values (lid, o.company_id, w.cost_per_hour, case when basis = 'wage' and p_emp is not null then public.emp_hour_cost(p_emp, d) else 0 end);
  if o.status = 'open' then update public.production_orders set status = 'in_progress', started_at = coalesce(started_at, now()) where id = o.id; end if;
end $$;
create or replace function public.mo_op_void(p_log bigint, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare l public.mo_op_logs; o public.production_orders;
begin
  select * into l from public.mo_op_logs where id = p_log;
  select * into o from public.production_orders where id = l.mo_id for update;
  if l.id is null or not public.fin_can(l.company_id, 'stock') or not public.wh_ok(o.warehouse_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.status in ('done','closed') then raise exception 'الأمر منتهٍ، ولا يتغير الوقت المسجل عليه'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  update public.mo_op_logs set voided_at = now(), void_reason = left(btrim(p_reason), 200), voided_by = (select auth.uid()) where id = p_log and voided_at is null;
  if not found then raise exception 'السطر ملغى'; end if;
end $$;
create or replace function public.mo_ops(p_mo uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o public.production_orders; b public.boms;
begin
  select * into o from public.production_orders where id = p_mo;
  if not found or not public.fin_can(o.company_id, 'stock') or not (o.warehouse_id is null or public.wh_ok(o.warehouse_id)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into b from public.boms where item_id = o.item_id and company_id = o.company_id;
  if not found then return '[]'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('step', s.id, 'seq', s.seq, 'name', s.name, 'center', w.name, 'planned_min', round(s.minutes * o.qty / b.output_qty, 1),
      'actual_min', (select coalesce(sum(l.minutes), 0) from public.mo_op_logs l where l.mo_id = o.id and l.step_id = s.id and l.voided_at is null),
      'est_cost', round(s.minutes * o.qty / b.output_qty / 60 * w.cost_per_hour, 2),
      'qc', s.qc_template_id, 'qc_status', case when s.qc_template_id is not null then coalesce((select q.status from public.qc_inspections q where q.ref_id = o.id and q.step_id = s.id order by q.created_at desc, q.no desc limit 1), 'none') end,
      -- who worked and for how long; never what an hour costs
      'logs', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'min', l.minutes, 'on', l.worked_on, 'emp', (select full_name from public.employees e where e.id = l.employee_id), 'by', l.by_name, 'note', l.note, 'void', l.void_reason) order by l.id), '[]') from public.mo_op_logs l where l.mo_id = o.id and l.step_id = s.id)) order by s.seq)
    from public.routing_steps s join public.work_centers w on w.id = s.work_center_id where s.bom_id = b.id), '[]');
end $$;

-- finishing: components out batch by batch, the finished item in with its batch and expiry, operations charged as the bill of materials says
drop function public.mo_complete(uuid, date);
create function public.mo_complete(p_id uuid, p_date date default null, p_batch text default null, p_expiry date default null, p_use jsonb default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare o public.production_orders; b public.boms; r record; s record; v numeric; mat numeric := 0; ext numeric; rt numeric := 0; d date := coalesce(p_date, current_date); eid uuid; it public.items; lft numeric; t numeric; bt text; bx date; miss text;
begin
  select * into o from public.production_orders where id = p_id;
  if not found then raise exception 'أمر الإنتاج غير موجود'; end if;
  perform public.require_fin(o.company_id, 'stock');
  if not public.wh_ok(o.warehouse_id) then raise exception 'أمر الإنتاج غير موجود'; end if;
  -- the company's stock lock, then the order: two people finishing one order, or two orders using the same components, go one after the other
  perform public.stock_lock(o.company_id);
  select * into o from public.production_orders where id = p_id for update;
  if o.status not in ('open','in_progress') then raise exception 'أمر الإنتاج ليس مفتوحا'; end if;
  perform pg_advisory_xact_lock(hashtext('stock:' || o.warehouse_id::text));
  if d > current_date then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  select * into b from public.boms where company_id = o.company_id and item_id = o.item_id;
  if not found then raise exception 'عرّف مكوّنات الصنف أولا'; end if;
  select * into it from public.items where id = o.item_id;
  -- check points inside the routing
  select string_agg(x.name, '، ' order by x.seq) into miss from public.routing_steps x where x.bom_id = b.id and x.qc_template_id is not null
     and coalesce((select q.status from public.qc_inspections q where q.ref_id = o.id and q.step_id = x.id order by q.created_at desc, q.no desc limit 1), 'none') not in ('pass','partial');
  if miss is not null then raise exception 'نقاط فحص لم تُجتز: %', miss; end if;
  if it.track_expiry then
    bt := left(coalesce(nullif(btrim(coalesce(p_batch, '')), ''), o.batch, o.no), 60); bx := coalesce(p_expiry, o.expiry, case when it.shelf_days is not null then d + it.shelf_days end);
    if bx is null then raise exception 'أدخل تاريخ صلاحية المنتج، أو مدة صلاحيته في بطاقة الصنف'; end if;
    if bx <= d then raise exception 'تاريخ الانتهاء بعد تاريخ الإنتاج'; end if;
  else bt := left(coalesce(nullif(btrim(coalesce(p_batch, '')), ''), o.batch), 60); bx := null; end if;
  for r in select * from public.mo_needs(p_id) loop
    if r.available < r.need then raise exception 'الكمية المتوفرة من «%» في المستودع % والمطلوب %', r.name, r.available, r.need; end if;
    lft := r.need;
    if r.track_expiry then
      if p_use ? r.item_id::text and round((select sum((x->>'qty')::numeric) from jsonb_array_elements(p_use->(r.item_id::text)) x), 3) <> r.need then raise exception 'مجموع دفعات «%» يساوي المطلوب %', r.name, r.need; end if;
      -- the chosen batches, else the nearest to expire; an expired or held batch never goes into a product
      for s in select sb.batch, sb.expiry, sb.qty - coalesce((select sum(h.qty_left) from public.stock_holds h where h.item_id = sb.item_id and h.warehouse_id = sb.warehouse_id and h.status = 'open' and h.batch is not distinct from sb.batch and h.expiry is not distinct from sb.expiry), 0) fr,
                      u.q ask from public.stock_batches sb
                 left join (select x->>'batch' bb, nullif(x->>'expiry', '')::date ee, sum((x->>'qty')::numeric) q from jsonb_array_elements(coalesce(p_use->(r.item_id::text), '[]')) x group by 1, 2) u on u.bb = sb.batch and u.ee is not distinct from sb.expiry
                where sb.item_id = r.item_id and sb.warehouse_id = o.warehouse_id and sb.qty > 0 and (sb.expiry is null or sb.expiry >= d) and (not coalesce(p_use ? r.item_id::text, false) or u.q > 0) order by sb.expiry nulls last, sb.id loop
        exit when lft <= 0;
        t := least(s.fr, lft, coalesce(s.ask, lft));
        if s.ask is not null and t < s.ask then raise exception 'المتوفر من الدفعة المختارة %', greatest(s.fr, 0); end if;
        continue when t <= 0;
        v := public.stock_cost_out(r.item_id, o.warehouse_id, t);
        insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, batch, expiry, note) values (o.company_id, r.item_id, o.warehouse_id, d, -t, -v, 'production', o.id, s.batch, s.expiry, 'صرف لأمر الإنتاج ' || o.no);
        mat := mat + v; lft := lft - t;
      end loop;
      if lft > 0 and (p_use ? r.item_id::text) then raise exception 'دفعة مختارة من «%» غير متوفرة أو منتهية', r.name; end if;
    end if;
    if lft > 0 then
      v := public.stock_cost_out(r.item_id, o.warehouse_id, lft);
      insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note)
      values (o.company_id, r.item_id, o.warehouse_id, d, -lft, -v, 'production', o.id, 'صرف لأمر الإنتاج ' || o.no);
      mat := mat + v;
    end if;
  end loop;
  if b.cost_src = 'actual' and exists(select 1 from public.routing_steps where bom_id = b.id) and not exists(select 1 from public.mo_op_logs where mo_id = o.id and voided_at is null) then
    raise exception 'سجّل الوقت الفعلي على المراحل أولا: تكلفة هذا الصنف على الوقت الفعلي'; end if;
  if b.cost_src <> 'fixed' then rt := public.mo_routing_cost(o.id, b.cost_src); end if;
  ext := round(b.extra_cost * o.qty / b.output_qty, 2) + rt;
  insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, batch, expiry, note)
  values (o.company_id, o.item_id, o.warehouse_id, d, o.qty, mat + ext, 'production', o.id, bt, bx, 'إنتاج — أمر ' || o.no);
  if ext > 0 then
    perform public.supply_accounts(o.company_id);
    eid := public.post_journal(o.company_id, d, 'تكاليف تصنيع محمّلة — أمر ' || o.no || ' — ' || it.name, 'production', o.id,
      jsonb_build_array(jsonb_build_object('a', '1300', 'd', ext), jsonb_build_object('a', '5190', 'c', ext)));
  end if;
  update public.production_orders set status = 'done', done_on = d, material_cost = mat, extra_cost = ext, labor_cost = rt, total_cost = mat + ext, entry_id = eid, batch = bt, expiry = bx where id = p_id;
  return jsonb_build_object('material', mat, 'extra', ext, 'routing', rt, 'total', mat + ext, 'unit_cost', round((mat + ext) / o.qty, 4), 'batch', bt, 'expiry', bx);
end $$;
-- production that is planned or running counts in the plan as it did when it was only «open»
select public.b6_patch('public.mrp_plan(uuid)', array['p.company_id = p_company and p.status = ''open'' and bl.item_id', 'p.company_id = p_company and p.status in (''planned'',''open'',''in_progress'') and bl.item_id', 'p.item_id = i.id and p.status = ''open''', 'p.item_id = i.id and p.status in (''planned'',''open'',''in_progress'')']);
select public.b6_patch('public.bom_delete(uuid, uuid)', array['and status = ''open'')', 'and status in (''planned'',''open'',''in_progress''))']);
select public.b6_patch('public.wc_load(uuid, integer)', array['o.status = ''open''', 'o.status in (''planned'',''open'',''in_progress'')', 'l.mo_id = o.id and l.step_id = s.id)', 'l.mo_id = o.id and l.step_id = s.id and l.voided_at is null)']);

-- the schedule: every order from its planned date, step after step, each centre no more than its hours a day for one order; a day above the centre's hours shows as overload
create or replace function public.wc_schedule(p_company uuid, p_days int default 21) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare st public.supply_settings := public.supply_cfg(p_company); td date := public.riyadh_today(); nd int := least(greatest(coalesce(p_days, 21), 7), 90); o record; s record; d date; h numeric; t numeric; usd numeric; ops jsonb := '[]'; ld jsonb := '{}'; k text; fst date; lst date; ords jsonb := '[]'; n int; w0 date;
begin
  if not public.fin_can(p_company, 'stock') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  for o in select m.*, b.id bom, b.output_qty oq, i.name iname from public.production_orders m join public.boms b on b.company_id = m.company_id and b.item_id = m.item_id join public.items i on i.id = m.item_id
            where m.company_id = p_company and m.status in ('planned','open','in_progress') and (m.warehouse_id is null or public.wh_ok(m.warehouse_id)) order by m.planned_date, m.no loop
    d := greatest(o.planned_date, td); usd := 0; fst := null; lst := null;
    for s in select x.*, w.hours_per_day hd, greatest(x.minutes * o.qty / o.oq - coalesce((select sum(l.minutes) from public.mo_op_logs l where l.mo_id = o.id and l.step_id = x.id and l.voided_at is null), 0), 0) / 60 hrs
               from public.routing_steps x join public.work_centers w on w.id = x.work_center_id where x.bom_id = o.bom order by x.seq loop
      h := s.hrs; n := 0;
      while h > 0.004 and n < 400 loop
        n := n + 1;
        if not (extract(dow from d)::int = any(st.mfg_days)) or exists(select 1 from public.holidays x where x.company_id = p_company and x.day = d and x.branch_ids is null) then d := d + 1; usd := 0; continue; end if;
        -- usd = the part of the working day this order has already spent on earlier steps
        t := least(h, greatest(s.hd * (1 - usd), 0));
        if t <= 0.004 then d := d + 1; usd := 0; continue; end if;
        k := s.work_center_id || '|' || d; ld := jsonb_set(ld, array[k], to_jsonb(coalesce((ld->>k)::numeric, 0) + t));
        ops := ops || jsonb_build_array(jsonb_build_object('mo', o.id, 'no', o.no, 'item', o.iname, 'step', s.name, 'center', s.work_center_id, 'day', d, 'h', round(t, 2)));
        fst := coalesce(fst, d); lst := d; h := h - t; usd := usd + t / s.hd;
      end loop;
    end loop;
    ords := ords || jsonb_build_array(jsonb_build_object('id', o.id, 'no', o.no, 'item', o.iname, 'qty', o.qty, 'status', o.status, 'planned', o.planned_date, 'start', fst, 'end', lst));
  end loop;
  return jsonb_build_object('from', td, 'days', nd, 'work_days', to_jsonb(st.mfg_days), 'orders', ords,
    'centers', coalesce((select jsonb_agg(jsonb_build_object('id', w.id, 'code', w.code, 'name', w.name, 'hours', w.hours_per_day) order by w.code) from public.work_centers w where w.company_id = p_company and w.active), '[]'),
    'load', coalesce((select jsonb_agg(jsonb_build_object('center', split_part(e.key, '|', 1), 'day', split_part(e.key, '|', 2), 'h', round(e.value::text::numeric, 2))) from jsonb_each(ld) e where split_part(e.key, '|', 2)::date < td + nd), '[]'),
    'ops', coalesce((select jsonb_agg(x) from jsonb_array_elements(ops) x where (x->>'day')::date < td + nd), '[]'));
end $$;

-- the expected cost of a product before it is made, through every level of its bill of materials
create or replace function public.bom_cost_x(p_company uuid, p_item uuid, p_qty numeric, p_basis text, p_depth int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare b public.boms; it public.items; l record; c jsonb; kids jsonb := '[]'; mat numeric := 0; rt numeric := 0; ex numeric := 0; u numeric; last_ numeric;
begin
  select * into it from public.items where id = p_item;
  select * into b from public.boms where company_id = p_company and item_id = p_item;
  if b.id is null or p_depth > 12 then
    select bl.amount / nullif(bl.qty, 0) into last_ from public.purchase_bill_lines bl join public.purchase_bills x on x.id = bl.bill_id where x.company_id = p_company and x.status = 'posted' and bl.item_id = p_item order by x.date desc, bl.id desc limit 1;
    u := case p_basis when 'std' then coalesce(it.std_cost, nullif((public.stock_state(p_item)).avg_cost, 0), last_, it.purchase_price) when 'last' then coalesce(last_, it.purchase_price, nullif((public.stock_state(p_item)).avg_cost, 0)) else coalesce(nullif((public.stock_state(p_item)).avg_cost, 0), last_, it.purchase_price) end;
    return jsonb_build_object('item', p_item, 'code', it.code, 'name', it.name, 'unit', it.unit, 'qty', round(p_qty, 4), 'unit_cost', round(coalesce(u, 0), 4), 'total', round(coalesce(u, 0) * p_qty, 4), 'missing', u is null, 'made', false, 'lines', '[]'::jsonb);
  end if;
  for l in select item_id, qty, scrap_pct from public.bom_lines where bom_id = b.id order by id loop
    c := public.bom_cost_x(p_company, l.item_id, l.qty * p_qty / b.output_qty * (1 + l.scrap_pct / 100), p_basis, p_depth + 1);
    kids := kids || jsonb_build_array(c); mat := mat + (c->>'total')::numeric;
  end loop;
  ex := b.extra_cost * p_qty / b.output_qty;
  -- the routing's cost is part of the expected cost when the item is charged by time (planned or actual minutes)
  select coalesce(sum(s.minutes * p_qty / b.output_qty / 60 * w.cost_per_hour), 0) into rt from public.routing_steps s join public.work_centers w on w.id = s.work_center_id where s.bom_id = b.id;
  return jsonb_build_object('item', p_item, 'code', it.code, 'name', it.name, 'unit', it.unit, 'qty', round(p_qty, 4), 'made', true, 'cost_src', b.cost_src, 'materials', round(mat, 4), 'extra', round(ex, 4), 'routing', round(rt, 4),
    'total', round(mat + ex + case when b.cost_src = 'fixed' then 0 else rt end, 4), 'unit_cost', round((mat + ex + case when b.cost_src = 'fixed' then 0 else rt end) / nullif(p_qty, 0), 4), 'missing', exists(select 1 from jsonb_array_elements(kids) k where (k->>'missing')::boolean), 'lines', kids);
end $$;
create or replace function public.bom_cost(p_company uuid, p_item uuid, p_qty numeric default 1, p_basis text default 'avg') returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; it public.items;
begin
  if not public.fin_can(p_company, 'stock') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into it from public.items where id = p_item and company_id = p_company;
  if not found then raise exception 'الصنف غير موجود'; end if;
  if coalesce(p_qty, 0) <= 0 then raise exception 'أدخل الكمية'; end if;
  r := public.bom_cost_x(p_company, p_item, p_qty, coalesce(p_basis, 'avg'), 1);
  return r || jsonb_build_object('basis', coalesce(p_basis, 'avg'), 'stock_unit', round((public.stock_state(p_item)).avg_cost, 4), 'std', it.std_cost, 'sale_price', it.sale_price, 'method', it.cost_method,
    'last_unit', (select round(total_cost / qty, 4) from public.production_orders where company_id = p_company and item_id = p_item and status in ('done','closed') order by done_on desc, created_at desc limit 1));
end $$;

-- ================= 6. breakdowns, downtime and spare parts =================
create table public.maint_orders (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade, no text not null, kind text not null default 'breakdown' check (kind in ('breakdown','corrective','preventive')),
  plan_id uuid references public.maint_plans(id), asset_id uuid references public.fixed_assets(id), vehicle_id uuid references public.vehicles(id), work_center_id uuid references public.work_centers(id), equipment text check (length(equipment) <= 120),
  title text not null check (length(btrim(title)) between 3 and 200), description text check (length(description) <= 2000), priority text not null default 'normal' check (priority in ('low','normal','high','stop')),
  status text not null default 'open' check (status in ('open','progress','done','cancelled')), branch_id uuid references public.branches(id),
  reported_by uuid default auth.uid(), reported_by_name text, reported_at timestamptz not null default now(), assignee_id uuid references public.employees(id),
  down_from timestamptz, down_to timestamptz, cause text check (length(cause) <= 1000), fix text check (length(fix) <= 1000), labor_hours numeric(8,2) not null default 0 check (labor_hours >= 0), ext_cost numeric(12,2) not null default 0 check (ext_cost >= 0), ext_note text check (length(ext_note) <= 300),
  parts_cost numeric(14,2) not null default 0, done_at timestamptz, done_by_name text, unique (company_id, no),
  check (num_nonnulls(asset_id, vehicle_id, work_center_id, equipment) = 1), check (down_to is null or down_from is not null and down_to >= down_from)
);
create index maint_orders_co on public.maint_orders(company_id, status);
create index maint_orders_asset on public.maint_orders(asset_id); create index maint_orders_vehicle on public.maint_orders(vehicle_id); create index maint_orders_wc on public.maint_orders(work_center_id);
create index maint_orders_plan on public.maint_orders(plan_id); create index maint_orders_emp on public.maint_orders(assignee_id); create index maint_orders_br on public.maint_orders(branch_id);
create table public.maint_parts (
  id uuid primary key default gen_random_uuid(), order_id uuid not null references public.maint_orders(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade,
  item_id uuid not null references public.items(id), warehouse_id uuid not null references public.warehouses(id), qty numeric(14,3) not null check (qty > 0), value numeric(14,2) not null, returned numeric(14,3) not null default 0, value_back numeric(14,2) not null default 0,
  account_code text not null, by_user uuid default auth.uid(), by_name text, at timestamptz not null default now()
);
create index maint_parts_o on public.maint_parts(order_id); create index maint_parts_co on public.maint_parts(company_id); create index maint_parts_item on public.maint_parts(item_id); create index maint_parts_wh on public.maint_parts(warehouse_id);
create or replace function public.maint_order_can(o public.maint_orders) returns boolean
language sql stable security definer set search_path = public as $$ select coalesce((public.maint_can(o.company_id) and (o.branch_id is null or public.branch_ok(o.company_id, o.branch_id))) or o.assignee_id = public.my_employee(o.company_id), false) $$;
create or replace function public.maint_order_save(p_company uuid, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.maint_orders; mgr boolean := public.maint_can(p_company); a uuid := nullif(p->>'asset', '')::uuid; v uuid := nullif(p->>'vehicle', '')::uuid; w uuid := nullif(p->>'center', '')::uuid; e text := left(nullif(btrim(coalesce(p->>'equipment', '')), ''), 120); asg uuid := nullif(p->>'assignee', '')::uuid; id_ uuid; pl uuid := nullif(p->>'plan', '')::uuid; br uuid;
begin
  -- any employee may report a machine that stopped; assigning and planning belong to maintenance
  if not (mgr or (public.my_employee(p_company) is not null and p_id is null)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not mgr then asg := null; pl := null; a := null; v := null; end if;
  if num_nonnulls(a, v, w, e) <> 1 then raise exception 'اختر الآلة أو المركبة أو اكتب اسم المعدّة' using errcode = '22023'; end if;
  if a is not null and not exists(select 1 from public.fixed_assets where id = a and company_id = p_company) then raise exception 'الأصل غير موجود'; end if;
  if v is not null and not exists(select 1 from public.vehicles where id = v and company_id = p_company) then raise exception 'السيارة غير موجودة'; end if;
  if w is not null and not exists(select 1 from public.work_centers where id = w and company_id = p_company) then raise exception 'مركز العمل غير موجود'; end if;
  if asg is not null and not exists(select 1 from public.employees where id = asg and company_id = p_company) then raise exception 'الموظف غير موجود'; end if;
  if pl is not null and not exists(select 1 from public.maint_plans where id = pl and company_id = p_company) then raise exception 'الخطة غير موجودة'; end if;
  if nullif(p->>'down_from', '')::timestamptz > now() then raise exception 'بداية التوقف لا تكون في المستقبل'; end if;
  if p_id is null then
    br := coalesce((select e1.branch_id from public.employees e1 where e1.id = public.my_employee(p_company)), (public.branch_scope(p_company))[1]);
    insert into public.maint_orders(company_id, no, kind, plan_id, asset_id, vehicle_id, work_center_id, equipment, title, description, priority, assignee_id, down_from, reported_by_name, branch_id)
    values (p_company, public.next_doc_no(p_company, 'MW'), case when mgr then coalesce(nullif(p->>'kind', ''), 'breakdown') else 'breakdown' end, pl, a, v, w, e, btrim(coalesce(p->>'title', '')), left(nullif(btrim(coalesce(p->>'description', '')), ''), 2000), coalesce(nullif(p->>'priority', ''), 'normal'), asg, nullif(p->>'down_from', '')::timestamptz, public.signer_name(p_company), br) returning id into id_;
    return id_;
  end if;
  select * into o from public.maint_orders where id = p_id and company_id = p_company for update;
  if not found or not public.maint_order_can(o) then raise exception 'أمر الصيانة غير موجود'; end if;
  if o.status in ('done','cancelled') then raise exception 'أمر الصيانة مغلق'; end if;
  update public.maint_orders set kind = coalesce(nullif(p->>'kind', ''), kind), asset_id = a, vehicle_id = v, work_center_id = w, equipment = e, title = btrim(coalesce(p->>'title', '')), description = left(nullif(btrim(coalesce(p->>'description', '')), ''), 2000), priority = coalesce(nullif(p->>'priority', ''), priority), assignee_id = asg,
    down_from = nullif(p->>'down_from', '')::timestamptz where id = p_id;
  return p_id;
exception when check_violation then raise exception 'راجع العنوان (3 أحرف على الأقل) والأوقات';
end $$;
create or replace function public.maint_order_step(p_id uuid, p_to text, p jsonb default '{}') returns void
language plpgsql security definer set search_path = public as $$
declare o public.maint_orders; dt timestamptz := nullif(p->>'down_to', '')::timestamptz; df timestamptz;
begin
  select * into o from public.maint_orders where id = p_id for update;
  if not found or not public.maint_order_can(o) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.status in ('done','cancelled') then raise exception 'أمر الصيانة مغلق'; end if;
  if p_to = 'progress' then update public.maint_orders set status = 'progress' where id = p_id;
  elsif p_to = 'cancelled' then
    if o.parts_cost <> 0 then raise exception 'أعد القطع المصروفة قبل الإلغاء'; end if;
    if length(btrim(coalesce(p->>'note', ''))) < 3 then raise exception 'اكتب السبب'; end if;
    update public.maint_orders set status = 'cancelled', fix = left(btrim(p->>'note'), 1000), done_at = now(), done_by_name = public.signer_name(o.company_id) where id = p_id;
  elsif p_to = 'done' then
    df := coalesce(nullif(p->>'down_from', '')::timestamptz, o.down_from);
    if length(btrim(coalesce(p->>'fix', ''))) < 3 then raise exception 'اكتب ما تم إصلاحه'; end if;
    if o.kind = 'breakdown' and length(btrim(coalesce(p->>'cause', ''))) < 3 then raise exception 'اكتب سبب العطل'; end if;
    if df is not null and dt is null then raise exception 'اكتب وقت عودة الآلة للعمل'; end if;
    if dt > now() + interval '5 minutes' or dt < df then raise exception 'وقت عودة الآلة بين بداية التوقف والآن'; end if;
    update public.maint_orders set status = 'done', cause = left(nullif(btrim(coalesce(p->>'cause', '')), ''), 1000), fix = left(btrim(p->>'fix'), 1000), down_from = df, down_to = dt, labor_hours = coalesce(nullif(p->>'hours', '')::numeric, 0), ext_cost = coalesce(nullif(p->>'ext', '')::numeric, 0),
      ext_note = left(nullif(btrim(coalesce(p->>'ext_note', '')), ''), 300), done_at = now(), done_by_name = public.signer_name(o.company_id) where id = p_id;
    if o.plan_id is not null then update public.maint_plans set next_due = public.riyadh_today() + every_days where id = o.plan_id;
      insert into public.maint_logs(plan_id, company_id, done_on, cost, checks, note) values (o.plan_id, o.company_id, public.riyadh_today(), o.parts_cost + coalesce(nullif(p->>'ext', '')::numeric, 0), '[]', left('أمر الصيانة ' || o.no || ': ' || btrim(p->>'fix'), 500)); end if;
  else raise exception 'لا ينتقل الأمر إلى هذه الحالة'; end if;
end $$;
-- spare parts leave the stock at their cost, charged to equipment maintenance (vehicles keep their own account)
create or replace function public.maint_part_issue(p_order uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.maint_orders; it public.items; q numeric := nullif(p_doc->>'qty', '')::numeric; w uuid; v numeric; pid uuid := gen_random_uuid(); acc text;
begin
  select * into o from public.maint_orders where id = p_order;
  if not found then raise exception 'أمر الصيانة غير موجود'; end if;
  perform public.require_fin(o.company_id, 'stock');
  perform public.stock_lock(o.company_id);
  select * into o from public.maint_orders where id = p_order for update;
  if o.status in ('done','cancelled') then raise exception 'أمر الصيانة مغلق'; end if;
  select * into it from public.items where id = nullif(p_doc->>'item', '')::uuid and company_id = o.company_id and type = 'stock';
  if not found then raise exception 'الصنف غير موجود أو ليس مخزنياً'; end if;
  if it.track_serial then raise exception 'قطعة برقم تسلسلي: اصرفها بتسوية مخزون على رقمها'; end if;
  if coalesce(q, 0) <= 0 then raise exception 'أدخل الكمية'; end if;
  w := public.wh_use(o.company_id, p_doc->>'warehouse');
  if not public.wh_ok(w) then raise exception 'المستودع غير موجود أو موقوف'; end if;
  if public.wh_free(it.id, w) < q then raise exception 'الكمية أكبر من الرصيد المتوفر في المستودع (%)', public.wh_free(it.id, w); end if;
  acc := case when o.vehicle_id is not null then '5240' else '5245' end;
  v := public.stock_cost_out(it.id, w, q);
  insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note) values (o.company_id, it.id, w, current_date, -q, -v, 'adjust', pid, 'قطع غيار — أمر صيانة ' || o.no);
  perform public.supply_accounts(o.company_id);
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header) values (o.company_id, '5240', 'مصروفات السيارات (وقود وصيانة)', 'Vehicle expenses (fuel, maintenance)', 'exp', '5000', false) on conflict do nothing;
  if v <> 0 then perform public.post_journal(o.company_id, current_date, 'قطع غيار — أمر صيانة ' || o.no || ' — ' || it.name, 'stock', pid, jsonb_build_array(jsonb_build_object('a',acc,'d',v), jsonb_build_object('a','1300','c',v))); end if;
  insert into public.maint_parts(id, order_id, company_id, item_id, warehouse_id, qty, value, account_code, by_name) values (pid, o.id, o.company_id, it.id, w, q, v, acc, public.signer_name(o.company_id));
  update public.maint_orders set parts_cost = parts_cost + v, status = case when status = 'open' then 'progress' else status end where id = o.id;
  return pid;
end $$;
create or replace function public.maint_part_return(p_part uuid, p_qty numeric) returns void
language plpgsql security definer set search_path = public as $$
declare p public.maint_parts; o public.maint_orders; v numeric; aid uuid := gen_random_uuid(); bt text; bx date;
begin
  select * into p from public.maint_parts where id = p_part;
  if not found then raise exception 'السطر غير موجود'; end if;
  perform public.require_fin(p.company_id, 'stock');
  if not public.wh_ok(p.warehouse_id) then raise exception 'المستودع غير موجود أو موقوف'; end if;
  perform public.stock_lock(p.company_id);
  select * into o from public.maint_orders where id = p.order_id for update; select * into p from public.maint_parts where id = p_part for update;
  if o.status in ('done','cancelled') then raise exception 'أمر الصيانة مغلق'; end if;
  if coalesce(p_qty, 0) <= 0 or p_qty > p.qty - p.returned then raise exception 'المتبقي من المصروف % فقط', p.qty - p.returned; end if;
  v := case when p_qty = p.qty - p.returned then p.value - p.value_back else round(p.value * p_qty / p.qty, 2) end;
  select batch, expiry into bt, bx from public.stock_batch_moves where source_id = p.id and batch is not null order by id desc limit 1;
  insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, batch, expiry, note) values (p.company_id, p.item_id, p.warehouse_id, current_date, p_qty, v, 'adjust', aid, bt, bx, 'إعادة قطع غيار — ' || o.no);
  if v <> 0 then perform public.post_journal(p.company_id, current_date, 'إعادة قطع غيار — أمر صيانة ' || o.no, 'stock', aid, jsonb_build_array(jsonb_build_object('a','1300','d',v), jsonb_build_object('a',p.account_code,'c',v))); end if;
  update public.maint_parts set returned = returned + p_qty, value_back = value_back + v where id = p.id;
  update public.maint_orders set parts_cost = parts_cost - v where id = o.id;
end $$;
-- how often each machine stops, for how long, and what it costs (calendar hours)
create or replace function public.maint_kpis(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a timestamptz := p_from::timestamp at time zone 'Asia/Riyadh'; z timestamptz := least((p_to + 1)::timestamp at time zone 'Asia/Riyadh', now()); hrs numeric;
begin
  if not public.maint_can(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_to < p_from or p_to - p_from > 1100 then raise exception 'الفترة غير صحيحة'; end if;
  hrs := greatest(extract(epoch from z - a) / 3600, 0);
  return jsonb_build_object('hours', round(hrs, 1), 'rows', coalesce((select jsonb_agg(jsonb_build_object('target', y.t, 'failures', y.n, 'down_h', round(y.dh, 1), 'mttr', case when y.nd > 0 then round(y.dh / y.nd, 1) end, 'mtbf', case when y.n > 0 then round(greatest(hrs - y.dh, 0) / y.n, 1) end,
      'avail', case when hrs > 0 then round(100 * greatest(hrs - y.dh, 0) / hrs, 1) end, 'parts', y.parts, 'ext', y.ext, 'open', y.op) order by y.dh desc, y.t) from (
        select coalesce(w.name, f.code || ' · ' || f.name, ve.plate, o.equipment) t, count(*) filter (where o.kind = 'breakdown') n, count(*) filter (where o.down_from is not null) nd, count(*) filter (where o.status in ('open','progress')) op,
               coalesce(sum(greatest(extract(epoch from least(coalesce(o.down_to, now()), z) - greatest(o.down_from, a)) / 3600, 0)), 0) dh, sum(o.parts_cost) parts, sum(o.ext_cost) ext
          from public.maint_orders o left join public.work_centers w on w.id = o.work_center_id left join public.fixed_assets f on f.id = o.asset_id left join public.vehicles ve on ve.id = o.vehicle_id
         where o.company_id = p_company and o.status <> 'cancelled' and (o.branch_id is null or public.branch_ok(p_company, o.branch_id)) and coalesce(o.down_from, o.reported_at) < z and coalesce(o.down_to, case when o.status = 'done' then coalesce(o.down_from, o.reported_at) else now() end) >= a group by 1) y), '[]'));
end $$;

-- ================= 7. planning figures =================
-- a forecast of the next month from the months before it (pure); p_method: linear | avg3 | avg | season (the same month a year ago × this year's growth)
create or replace function public.forecast_by(p_vals numeric[], p_method text, p_step int default 1) returns numeric
language plpgsql immutable set search_path = public as $$
declare n int := coalesce(array_length(p_vals, 1), 0); a numeric; b numeric; ix int;
begin
  if n = 0 then return 0; end if;
  if p_method = 'linear' then return (public.forecast_linear(p_vals, p_step))[p_step]; end if;
  if p_method = 'avg3' then return round((select avg(x) from unnest(p_vals[greatest(n - 2, 1):n]) x), 2); end if;
  if p_method = 'season' then
    ix := n - 12 + p_step; if ix < 1 or ix > n then return null; end if;
    if n >= 24 then select sum(x) into a from unnest(p_vals[n - 11:n]) x; select sum(x) into b from unnest(p_vals[n - 23:n - 12]) x; end if;
    return round(p_vals[ix] * case when coalesce(b, 0) > 0 then a / b else 1 end, 2);
  end if;
  return round((select avg(x) from unnest(p_vals) x), 2);
end $$;
-- the method that would have been closest over the last three months (pure): {method, error_pct}
create or replace function public.forecast_pick(p_vals numeric[]) returns jsonb
language plpgsql immutable set search_path = public as $$
declare n int := coalesce(array_length(p_vals, 1), 0); m text; i int; f numeric; e numeric; tot numeric; best text := 'linear'; be numeric; ok boolean;
begin
  if n < 6 then return jsonb_build_object('method', case when n < 3 then 'avg' else 'linear' end, 'error_pct', null); end if;
  select sum(x) into tot from unnest(p_vals[n - 2:n]) x;
  foreach m in array array['linear','avg3','avg','season'] loop
    e := 0; ok := true;
    for i in n - 2 .. n loop f := public.forecast_by(p_vals[1:i - 1], m); if f is null then ok := false; exit; end if; e := e + abs(p_vals[i] - f); end loop;
    if ok and (be is null or e < be) then be := e; best := m; end if;
  end loop;
  return jsonb_build_object('method', best, 'error_pct', case when tot > 0 then round(100 * be / tot, 1) end);
end $$;
create table public.demand_plans (   -- the planner's own figure for a month, over the calculated one
  company_id uuid not null references public.companies(id) on delete cascade, item_id uuid not null references public.items(id) on delete cascade, month date not null check (extract(day from month) = 1),
  qty numeric(14,3) not null check (qty >= 0), reason text not null check (length(btrim(reason)) between 3 and 300), by_user uuid default auth.uid(), by_name text, at timestamptz not null default now(), primary key (item_id, month)
);
create index demand_plans_co on public.demand_plans(company_id);
create or replace function public.demand_plan_set(p_company uuid, p_item uuid, p_month date, p_qty numeric, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare m date := date_trunc('month', p_month)::date;
begin
  if not (public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'purch')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.need_all_branches(p_company);
  if not exists(select 1 from public.items where id = p_item and company_id = p_company and type = 'stock') then raise exception 'الصنف غير موجود أو ليس مخزنياً'; end if;
  if m < date_trunc('month', public.riyadh_today()) or m > date_trunc('month', public.riyadh_today()) + interval '18 months' then raise exception 'الشهر من الحالي حتى 18 شهرا قادما'; end if;
  if p_qty is null then delete from public.demand_plans where item_id = p_item and month = m; return; end if;   -- back to the calculated figure
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب التعديل'; end if;
  insert into public.demand_plans(company_id, item_id, month, qty, reason, by_user, by_name) values (p_company, p_item, m, p_qty, btrim(p_reason), (select auth.uid()), public.signer_name(p_company))
    on conflict (item_id, month) do update set qty = excluded.qty, reason = excluded.reason, by_user = excluded.by_user, by_name = excluded.by_name, at = now();
end $$;
create or replace function public.demand_forecast(p_company uuid, p_months int default 12, p_cover numeric default 1, p_method text default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m0 date := date_trunc('month', public.riyadh_today())::date; k int := least(greatest(coalesce(p_months, 12), 3), 36); cv numeric := greatest(coalesce(p_cover, 1), 0.25); wh uuid[] := public.stock_wh_scope(p_company); sc uuid[] := public.branch_scope(p_company);
begin
  if not (public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'purch')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('months', (select jsonb_agg(to_char(g, 'YYYY-MM') order by g) from generate_series(m0 - make_interval(months => k), m0 - interval '1 month', interval '1 month') g), 'next', to_char(m0 + interval '1 month', 'YYYY-MM'), 'rows', coalesce((
   with mv as materialized (select m.item_id, m.date, m.qty, m.source from public.stock_moves m where m.company_id = p_company and (wh is null or coalesce(m.warehouse_id = any(wh), false))),
   -- demand = sold less returned, and what production consumed
   u as (select item_id, date_trunc('month', date)::date mo, -sum(qty) q from mv where (source in ('sale','return') or (source = 'production' and qty < 0)) and date >= m0 - make_interval(months => k) and date < m0 group by 1, 2),
   oh as (select item_id, sum(qty) q from mv group by 1),
   inc as (select l.item_id, sum(l.qty - l.received) q from public.purchase_order_lines l join public.purchase_orders o on o.id = l.order_id where o.company_id = p_company and o.status = 'open' and l.item_id is not null and (sc is null or coalesce(o.branch_id = any(sc), false)) group by 1),
   s as (select i.id, i.code, i.name, i.unit, i.category, coalesce(i.reorder_level, 0) rl, coalesce(oh.q, 0) oh, coalesce(inc.q, 0) inc,
           array(select greatest(coalesce(u.q, 0), 0) from generate_series(m0 - make_interval(months => k), m0 - interval '1 month', interval '1 month') g left join u on u.item_id = i.id and u.mo = g::date order by g) v
           from public.items i left join oh on oh.item_id = i.id left join inc on inc.item_id = i.id where i.company_id = p_company and i.type = 'stock' and i.active and (oh.q > 0 or exists(select 1 from u where u.item_id = i.id))),
   -- months before the item's first sale are not «zero demand»
   t as (select s.*, coalesce((select min(ix) from unnest(s.v) with ordinality z(x, ix) where x > 0), 1) f from s),
   p as (select t.*, t.v[t.f:] vv, case when p_method in ('linear','avg3','avg','season') then jsonb_build_object('method', p_method) else public.forecast_pick(t.v[t.f:]) end pk from t),
   r as (select p.*, coalesce(public.forecast_by(p.vv, p.pk->>'method', 1), public.forecast_by(p.vv, 'linear', 1)) cur, coalesce(public.forecast_by(p.vv, p.pk->>'method', 2), public.forecast_by(p.vv, 'linear', 2)) nx, dp.qty man, dp.reason, dp.by_name from p left join public.demand_plans dp on dp.item_id = p.id and dp.month = (m0 + interval '1 month')::date)
   select jsonb_agg(jsonb_build_object('item', id, 'code', code, 'name', name, 'unit', unit, 'cat', category, 'v', to_jsonb(v), 'avg', round((select avg(x) from unnest(vv) x), 2), 'method', pk->>'method', 'error_pct', pk->'error_pct', 'this', cur, 'calc', nx, 'manual', man, 'reason', reason, 'by', by_name, 'next', coalesce(man, nx),
      'on_hand', oh, 'incoming', inc, 'reorder', rl, 'cover', case when coalesce(man, nx) > 0 then round(oh / coalesce(man, nx), 1) end, 'suggest', greatest(ceil(coalesce(man, nx) * cv + rl - oh - inc), 0)) order by greatest(ceil(coalesce(man, nx) * cv + rl - oh - inc), 0) desc, code) from r), '[]'));
end $$;

-- value classes (A, B, C) and variability classes (X, Y, Z)
create or replace function public.stock_classes(p_company uuid, p_months int default 12) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m0 date := date_trunc('month', public.riyadh_today())::date; k int := least(greatest(coalesce(p_months, 12), 3), 36); st public.supply_settings := public.supply_cfg(p_company); wh uuid[] := public.stock_wh_scope(p_company);
begin
  if not (public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'purch')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('a', st.abc_a, 'b', st.abc_b, 'x', st.xyz_x, 'y', st.xyz_y, 'rows', coalesce((
   with mv as materialized (select m.item_id, m.date, m.qty, m.value, m.source from public.stock_moves m where m.company_id = p_company and (wh is null or coalesce(m.warehouse_id = any(wh), false))),
   u as (select item_id, date_trunc('month', date)::date mo, greatest(-sum(qty), 0) q, -sum(value) val from mv where (source in ('sale','return') or (source = 'production' and qty < 0)) and date >= m0 - make_interval(months => k) and date < m0 group by 1, 2),
   s as (select i.id, i.code, i.name, i.category, i.unit, coalesce(x.q, 0) q, greatest(coalesce(x.val, 0), 0) val, x.sq, coalesce(h.q, 0) oh, coalesce(h.v, 0) hv from public.items i
          left join (select item_id, sum(q) q, sum(val) val, sum(q * q) sq from u group by 1) x on x.item_id = i.id left join (select item_id, sum(qty) q, sum(value) v from mv group by 1) h on h.item_id = i.id
          where i.company_id = p_company and i.type = 'stock' and i.active),
   c as (select s.*, sum(val) over () tot, sum(val) over (order by val desc, code rows unbounded preceding) - val bef,
           case when q > 0 then round(100 * sqrt(greatest(sq / k - (q / k) * (q / k), 0)) / (q / k), 1) end cv from s)
   select jsonb_agg(jsonb_build_object('item', id, 'code', code, 'name', name, 'cat', category, 'unit', unit, 'qty', q, 'value', round(val, 2), 'share', case when tot > 0 then round(100 * val / tot, 1) end, 'cv', cv, 'on_hand', oh, 'stock_value', round(hv, 2),
      'abc', case when val <= 0 then 'N' when 100 * bef / tot < st.abc_a then 'A' when 100 * bef / tot < st.abc_b then 'B' else 'C' end, 'xyz', case when cv is null then '-' when cv <= st.xyz_x then 'X' when cv <= st.xyz_y then 'Y' else 'Z' end) order by val desc, code) from c), '[]'));
end $$;

-- how old the stock is: what is on hand came with the latest receipts (first in first out), by the company's buckets
create or replace function public.stock_aging(p_company uuid, p_as_of date default null, p_wh uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d date := coalesce(p_as_of, public.riyadh_today()); bk int[] := (public.supply_cfg(p_company)).aging_buckets; wh uuid[] := public.stock_wh_scope(p_company);
begin
  if not (public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'purch')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_wh is not null then if not public.wh_ok(p_wh) or not exists(select 1 from public.warehouses where id = p_wh and company_id = p_company) then raise exception 'المستودع غير موجود'; end if; wh := array[p_wh]; end if;
  return jsonb_build_object('as_of', d, 'buckets', to_jsonb(bk), 'rows', coalesce((
   with mv as materialized (select m.id, m.item_id, m.date, m.qty, m.value, m.source from public.stock_moves m where m.company_id = p_company and m.date <= d and (wh is null or coalesce(m.warehouse_id = any(wh), false))),
   oh as (select item_id, sum(qty) q, sum(value) v, max(date) filter (where qty < 0 and source in ('sale','production','adjust')) lo from mv group by 1 having sum(qty) > 0.0005),
   -- a transfer is a new arrival only when one warehouse (or one branch) is looked at
   ib as (select mv.item_id, mv.date, mv.qty, coalesce(sum(mv.qty) over (partition by mv.item_id order by mv.date desc, mv.id desc rows between unbounded preceding and 1 preceding), 0) bef from mv join oh on oh.item_id = mv.item_id
            where mv.qty > 0 and mv.source <> 'void' and (wh is not null or mv.source <> 'transfer')),
   pt as (select ib.item_id, d - ib.date age, least(ib.qty, oh.q - ib.bef) q from ib join oh on oh.item_id = ib.item_id where oh.q > ib.bef),
   b as (select item_id, array(select coalesce(sum(p2.q), 0) from generate_series(0, cardinality(bk)) g left join pt p2 on p2.item_id = z.item_id and p2.age > (case when g = 0 then -1 else bk[g] end) and (g = cardinality(bk) or p2.age <= bk[g + 1]) group by g order by g) q, sum(z.q) sq, round(sum(z.age * z.q) / nullif(sum(z.q), 0)) av from pt z group by 1)
   select jsonb_agg(jsonb_build_object('item', i.id, 'code', i.code, 'name', i.name, 'cat', i.category, 'unit', i.unit, 'qty', oh.q, 'value', round(oh.v, 2), 'q', to_jsonb(coalesce(b.q, array_fill(0::numeric, array[cardinality(bk) + 1]))), 'unknown', greatest(oh.q - coalesce(b.sq, 0), 0), 'age', b.av, 'last_out', oh.lo, 'idle', d - oh.lo) order by b.av desc nulls first, i.code)
     from oh join public.items i on i.id = oh.item_id left join b on b.item_id = oh.item_id), '[]'));
end $$;

-- turnover = cost of what was used ÷ average stock value (opening and each month's end); days of cover from the period's daily use
create or replace function public.stock_turnover(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare wh uuid[] := public.stock_wh_scope(p_company); nd int := p_to - p_from + 1; pts date[];
begin
  if not (public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'purch')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_to < p_from or p_to - p_from > 1100 or p_to > public.riyadh_today() then raise exception 'الفترة غير صحيحة'; end if;
  pts := array(select distinct x from (select p_from - 1 x union all select p_to union all select (date_trunc('month', g) + interval '1 month - 1 day')::date from generate_series(p_from, p_to, interval '1 month') g) z where x <= p_to and x >= p_from - 1 order by x);
  return jsonb_build_object('from', p_from, 'to', p_to, 'days', nd, 'points', cardinality(pts), 'rows', coalesce((
   with mv as materialized (select m.item_id, m.date, m.qty, m.value, m.source from public.stock_moves m where m.company_id = p_company and m.date <= p_to and (wh is null or coalesce(m.warehouse_id = any(wh), false))),
   s as (select i.id, i.code, i.name, i.category, i.unit,
           (select -sum(m.value) from mv m where m.item_id = i.id and m.date >= p_from and (m.source in ('sale','return') or (m.source = 'production' and m.qty < 0))) used,
           (select -sum(m.qty) from mv m where m.item_id = i.id and m.date >= p_from and (m.source in ('sale','return') or (m.source = 'production' and m.qty < 0))) uq,
           (select sum(m.value * (select count(*) from unnest(pts) d where d >= m.date)) / cardinality(pts) from mv m where m.item_id = i.id) av,
           (select sum(m.qty) from mv m where m.item_id = i.id) oh, (select sum(m.value) from mv m where m.item_id = i.id) ov
           from public.items i where i.company_id = p_company and i.type = 'stock' and exists(select 1 from mv m where m.item_id = i.id))
   select jsonb_agg(jsonb_build_object('item', id, 'code', code, 'name', name, 'cat', category, 'unit', unit, 'used', round(coalesce(used, 0), 2), 'used_qty', coalesce(uq, 0), 'avg_value', round(coalesce(av, 0), 2), 'qty', oh, 'value', round(ov, 2),
      'turn', case when av > 0 then round(coalesce(used, 0) / av * 365 / nd, 2) end, 'days', case when used > 0 and av > 0 then round(av / used * nd) end, 'cover', case when uq > 0 then round(oh / (uq / nd)) end) order by ov desc nulls last, code) from s), '[]'));
end $$;

-- ================= 8. lists from the server, page by page =================
create or replace function public.items_page(p_company uuid, p_q text default null, p_flag text default null, p_off int default 0, p_lim int default 50) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare k text := '%' || replace(replace(btrim(coalesce(p_q, '')), '%', '\%'), '_', '\_') || '%'; st boolean := public.fin_can(p_company, 'stock'); wh uuid[] := public.stock_wh_scope(p_company); l int := least(greatest(coalesce(p_lim, 50), 1), 200); ids uuid[]; n int; pg uuid[];
begin
  if not (st or public.fin_can(p_company, 'sales') or public.fin_can(p_company, 'purch') or public.fin_can(p_company, 'items')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  ids := array(select i.id from public.items i where i.company_id = p_company and (coalesce(btrim(p_q), '') = '' or i.code ilike k or i.name ilike k or i.name_en ilike k or i.barcode ilike k or i.category ilike k)
     and case coalesce(p_flag, '') when 'stock' then i.type = 'stock' when 'service' then i.type = 'service' when 'inactive' then not coalesce(i.active, true) when 'held' then st and exists(select 1 from public.stock_holds h where h.item_id = i.id and h.status = 'open' and (wh is null or h.warehouse_id = any(wh)))
              when 'low' then st and i.reorder_level > 0 and coalesce((select sum(m.qty) from public.stock_moves m where m.item_id = i.id and (wh is null or m.warehouse_id = any(wh))), 0) <= i.reorder_level
              when 'zero' then st and i.type = 'stock' and coalesce((select sum(m.qty) from public.stock_moves m where m.item_id = i.id and (wh is null or m.warehouse_id = any(wh))), 0) <= 0 else true end order by i.code);
  n := cardinality(ids); pg := ids[greatest(coalesce(p_off, 0), 0) + 1 : greatest(coalesce(p_off, 0), 0) + l];
  return jsonb_build_object('total', n, 'off', greatest(coalesce(p_off, 0), 0), 'lim', l, 'cats', (select coalesce(jsonb_agg(distinct category), '[]') from public.items where company_id = p_company and category is not null),
    'rows', coalesce((select jsonb_agg(to_jsonb(i) || case when st and i.type = 'stock' then jsonb_build_object('_by', coalesce(b.j, '{}'), '_val', case when i.cost_method in ('wh','fifo') then b.v else round(coalesce(b.q, 0) * (public.stock_state(i.id)).avg_cost, 2) end, '_held', (select coalesce(sum(h.qty_left), 0) from public.stock_holds h where h.item_id = i.id and h.status = 'open' and (wh is null or h.warehouse_id = any(wh)))) else '{}'::jsonb end order by i.code)
       from public.items i left join lateral (select jsonb_object_agg(z.w, z.q) j, sum(z.q) q, sum(z.v) v from (select m.warehouse_id w, sum(m.qty) q, sum(m.value) v from public.stock_moves m where m.item_id = i.id and (wh is null or m.warehouse_id = any(wh)) group by 1 having abs(sum(m.qty)) > 0.0005) z) b on true
      where i.id = any(pg)), '[]'));
end $$;
create or replace function public.po_page(p_company uuid, p_q text default null, p_status text default null, p_off int default 0, p_lim int default 50) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare k text := '%' || replace(replace(btrim(coalesce(p_q, '')), '%', '\%'), '_', '\_') || '%'; sc uuid[] := public.branch_scope(p_company); l int := least(greatest(coalesce(p_lim, 50), 1), 200); ids uuid[]; pg uuid[];
begin
  if not (public.fin_can(p_company, 'purch') or public.fin_can(p_company, 'stock')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  ids := array(select o.id from public.purchase_orders o join public.parties p on p.id = o.party_id where o.company_id = p_company and (sc is null or coalesce(o.branch_id = any(sc), false)) and (coalesce(btrim(p_q), '') = '' or o.no ilike k or p.name ilike k or p.name_en ilike k or o.note ilike k)
     and case coalesce(p_status, '') when '' then true when 'pending' then o.appr = 'pending' and o.status = 'open' when 'late' then o.status = 'open' and o.expected_date < public.riyadh_today() and exists(select 1 from public.purchase_order_lines x where x.order_id = o.id and x.item_id is not null and x.received < x.qty) else o.status = p_status end
     order by o.date desc, o.no desc);
  pg := ids[greatest(coalesce(p_off, 0), 0) + 1 : greatest(coalesce(p_off, 0), 0) + l];
  return jsonb_build_object('total', cardinality(ids), 'off', greatest(coalesce(p_off, 0), 0), 'lim', l, 'rows', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'no', o.no, 'date', o.date, 'expected_date', o.expected_date, 'status', o.status, 'reason', o.reason, 'appr', o.appr, 'appr_note', o.appr_note, 'total', o.total, 'currency', o.currency, 'fx_total', o.fx_total, 'supplier', p.name,
       'q', x.q, 'rq', x.rq, 'r', x.r, 'b', x.b) order by o.date desc, o.no desc) from public.purchase_orders o join public.parties p on p.id = o.party_id
       left join lateral (select sum(qty) q, sum(billed) b, sum(qty) filter (where item_id is not null) rq, sum(received) filter (where item_id is not null) r from public.purchase_order_lines where order_id = o.id) x on true where o.id = any(pg)), '[]'));
end $$;

-- ================= 9. several addresses, with coordinates =================
create table public.party_addresses (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade, party_id uuid not null references public.parties(id) on delete cascade, kind text not null,   -- the party's kind: who may see it follows the party
  label text not null check (length(btrim(label)) between 2 and 80), use text not null default 'ship' check (use in ('ship','bill','both')), is_default boolean not null default false, active boolean not null default true,
  country text not null default 'SA' check (country ~ '^[A-Z]{2}$'), city text check (length(city) <= 80), district text check (length(district) <= 80), street text check (length(street) <= 120), bld_no text check (length(bld_no) <= 10), postal_code text check (length(postal_code) <= 12), add_no text check (length(add_no) <= 10), short_address text check (length(short_address) <= 12),
  lat numeric(9,6) check (lat between -90 and 90), lng numeric(9,6) check (lng between -180 and 180), contact text check (length(contact) <= 120), phone text check (length(phone) <= 30), note text check (length(note) <= 300),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), check ((lat is null) = (lng is null))
);
create index party_addresses_party on public.party_addresses(party_id);
create index party_addresses_co on public.party_addresses(company_id);
create unique index party_addresses_def on public.party_addresses(party_id) where is_default and active;
alter table public.sales_orders add column if not exists address_id uuid references public.party_addresses(id);
alter table public.delivery_notes add column if not exists address_id uuid references public.party_addresses(id), add column if not exists address jsonb;
create index if not exists sales_orders_addr on public.sales_orders(address_id);
create index if not exists delivery_notes_addr on public.delivery_notes(address_id);
create or replace function public.party_address_save(p_party uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare p public.parties; id_ uuid := nullif(p_doc->>'id', '')::uuid; def boolean := coalesce((p_doc->>'is_default')::boolean, false); act boolean := coalesce((p_doc->>'active')::boolean, true);
begin
  select * into p from public.parties where id = p_party;
  if not found or not public.fin_can(p.company_id, case p.kind when 'customer' then 'sales' else 'purch' end) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(btrim(coalesce(p_doc->>'label', ''))) < 2 then raise exception 'اكتب اسم العنوان'; end if;
  if (nullif(p_doc->>'lat', '') is null) <> (nullif(p_doc->>'lng', '') is null) then raise exception 'اكتب خط العرض وخط الطول معا'; end if;
  if nullif(p_doc->>'lat', '') is not null and ((p_doc->>'lat')::numeric not between -90 and 90 or (p_doc->>'lng')::numeric not between -180 and 180) then raise exception 'الإحداثيات غير صحيحة'; end if;
  if id_ is null then
    if not exists(select 1 from public.party_addresses where party_id = p_party and active and is_default) then def := act; end if;
    if def then update public.party_addresses set is_default = false where party_id = p_party and is_default; end if;
    insert into public.party_addresses(company_id, party_id, kind, label, is_default, active) values (p.company_id, p.id, p.kind, btrim(p_doc->>'label'), def, act) returning id into id_;
  else
    if not exists(select 1 from public.party_addresses where id = id_ and party_id = p_party) then raise exception 'العنوان غير موجود'; end if;
    if def and act then update public.party_addresses set is_default = false where party_id = p_party and is_default and id <> id_; end if;
  end if;
  update public.party_addresses set label = btrim(p_doc->>'label'), use = coalesce(nullif(p_doc->>'use', ''), 'ship'), is_default = def and act, active = act, country = upper(coalesce(nullif(btrim(coalesce(p_doc->>'country', '')), ''), 'SA')), city = nullif(btrim(coalesce(p_doc->>'city', '')), ''), district = nullif(btrim(coalesce(p_doc->>'district', '')), ''),
    street = nullif(btrim(coalesce(p_doc->>'street', '')), ''), bld_no = nullif(btrim(coalesce(p_doc->>'bld_no', '')), ''), postal_code = nullif(btrim(coalesce(p_doc->>'postal_code', '')), ''), add_no = nullif(btrim(coalesce(p_doc->>'add_no', '')), ''), short_address = upper(nullif(btrim(coalesce(p_doc->>'short_address', '')), '')),
    lat = nullif(p_doc->>'lat', '')::numeric, lng = nullif(p_doc->>'lng', '')::numeric, contact = nullif(btrim(coalesce(p_doc->>'contact', '')), ''), phone = nullif(btrim(coalesce(p_doc->>'phone', '')), ''), note = nullif(btrim(coalesce(p_doc->>'note', '')), '') where id = id_;
  return id_;
exception when check_violation then raise exception 'أحد حقول العنوان أطول من المسموح';
end $$;
create or replace function public.address_snap(p_address uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('label', a.label, 'text', concat_ws('، ', nullif(concat_ws(' ', a.bld_no, a.street), ''), a.district, a.city, nullif(concat_ws('-', a.postal_code, a.add_no), ''), a.short_address), 'lat', a.lat, 'lng', a.lng, 'contact', a.contact, 'phone', a.phone, 'note', a.note) from public.party_addresses a where a.id = p_address
$$;
-- a delivery note keeps the address as it was the day it left: the order's, else the customer's default
create or replace function public.delivery_address_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.address_id is null then
    select coalesce(o.address_id, (select a.id from public.party_addresses a where a.party_id = new.party_id and a.active and a.is_default and a.use in ('ship','both'))) into new.address_id from public.sales_orders o where o.id = new.order_id; end if;
  if new.address_id is not null then new.address := public.address_snap(new.address_id); end if;
  return new;
end $$;
create trigger delivery_address_trg before insert on public.delivery_notes for each row execute function public.delivery_address_trg();
create or replace function public.doc_address_set(p_kind text, p_id uuid, p_address uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c uuid; pty uuid; st text; br uuid;
begin
  if p_kind = 'order' then select company_id, party_id, status, branch_id into c, pty, st, br from public.sales_orders where id = p_id;
  elsif p_kind = 'delivery' then select n.company_id, n.party_id, n.status, o.branch_id into c, pty, st, br from public.delivery_notes n join public.sales_orders o on o.id = n.order_id where n.id = p_id;
  else raise exception 'نوع غير معروف'; end if;
  if c is null or not (public.fin_can(c, 'sales') or (p_kind = 'delivery' and public.fin_can(c, 'stock'))) or not public.branch_ok(c, br) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_address is not null and not exists(select 1 from public.party_addresses where id = p_address and party_id = pty and active) then raise exception 'العنوان ليس لهذا العميل'; end if;
  if p_kind = 'order' then update public.sales_orders set address_id = p_address where id = p_id;
  else
    if st = 'void' or exists(select 1 from public.delivery_notes where id = p_id and dstatus = 'delivered') then raise exception 'سُلّم الطلب أو أُلغي، فلا يتغير عنوانه'; end if;
    update public.delivery_notes set address_id = p_address, address = case when p_address is null then null else public.address_snap(p_address) end where id = p_id; end if;
end $$;
-- the addresses of a document's customer, for whoever handles the document
create or replace function public.doc_addresses(p_kind text, p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c uuid; pty uuid; br uuid; cur uuid;
begin
  if p_kind = 'order' then select company_id, party_id, branch_id, address_id into c, pty, br, cur from public.sales_orders where id = p_id;
  else select n.company_id, n.party_id, o.branch_id, n.address_id into c, pty, br, cur from public.delivery_notes n join public.sales_orders o on o.id = n.order_id where n.id = p_id; end if;
  if c is null or not (public.fin_can(c, 'sales') or (p_kind = 'delivery' and public.fin_can(c, 'stock'))) or not public.branch_ok(c, br) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('current', cur, 'list', coalesce((select jsonb_agg(public.address_snap(a.id) || jsonb_build_object('id', a.id) order by a.is_default desc, a.label) from public.party_addresses a where a.party_id = pty and a.active), '[]'));
end $$;
select public.b6_patch('public.my_deliveries(uuid)', array['''phone'', p.phone, ''address'', p.city,', '''phone'', coalesce(n.address->>''phone'', p.phone), ''contact'', n.address->>''contact'', ''address'', coalesce(nullif(n.address->>''text'', ''''), p.city), ''lat'', n.address->''lat'', ''lng'', n.address->''lng'', ''anote'', n.address->>''note'',']);

-- ================= 10. what waits for me =================
create or replace function public.supply_alerts(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today(); stk boolean; adj boolean; pur boolean; mnt boolean; me uuid := (select auth.uid()); r jsonb := '{}';
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  stk := public.fin_can(p_company, 'stock'); adj := public.fin_can(p_company, 'stockadj'); pur := public.fin_can(p_company, 'purch'); mnt := public.maint_can(p_company);
  r := jsonb_build_object('counts', (select count(*) from public.stock_counts where company_id = p_company and status = 'draft' and me = any(counters)),
    'certs', (select count(*) from public.service_certs where company_id = p_company and status = 'pending' and verifier = me));
  if stk then r := r || jsonb_build_object('transit', (select count(*) from public.stock_transfers t where t.company_id = p_company and t.status = 'transit' and public.wh_ok(t.to_wh)), 'transit_late', (select count(*) from public.stock_transfers t where t.company_id = p_company and t.status = 'transit' and t.expected_on < td and (public.wh_ok(t.to_wh) or public.wh_ok(t.from_wh))),
    'holds', (select count(*) from public.stock_holds h where h.company_id = p_company and h.status = 'open' and public.wh_ok(h.warehouse_id))); end if;
  if adj then r := r || jsonb_build_object('counted', (select count(*) from public.stock_counts c where c.company_id = p_company and c.status = 'counted' and public.wh_ok(c.warehouse_id)), 'recalls', (select count(*) from public.stock_recalls where company_id = p_company and status = 'open')); end if;
  if public.fin_can(p_company, 'je') or pur then r := r || jsonb_build_object('lc', (select count(*) from public.letters_of_credit l left join public.purchase_orders o on o.id = l.order_id where l.company_id = p_company and l.status = 'open' and (l.expiry <= td + 14 or (l.latest_ship <= td + 7 and l.shipped_on is null)) and (public.fin_can(p_company, 'je') or (l.order_id is not null and public.branch_ok(p_company, o.branch_id))))); end if;
  r := r || jsonb_build_object('breakdowns', (select count(*) from public.maint_orders o where o.company_id = p_company and o.status in ('open','progress') and (o.assignee_id = public.my_employee(p_company) or (mnt and o.priority = 'stop' and (o.branch_id is null or public.branch_ok(p_company, o.branch_id))))));
  return r;
end $$;

-- ================= 11. who was let into a confidential legal file, and who was taken off =================
create table public.legal_access_log (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade, kind text not null, ref_id uuid not null, user_id uuid not null, user_name text, action text not null check (action in ('add','remove')),
  by_user uuid, by_name text, at timestamptz not null default now()
);
create index legal_access_log_ref on public.legal_access_log(ref_id, at);
create index legal_access_log_co on public.legal_access_log(company_id);
-- the people already on a file: their entry as it was written
insert into public.legal_access_log(company_id, kind, ref_id, user_id, user_name, action, by_user, by_name, at)
select a.company_id, a.kind, a.ref_id, a.user_id, coalesce((select e.full_name from public.members m join public.employees e on e.id = m.employee_id where m.company_id = a.company_id and m.user_id = a.user_id), (select u.email from auth.users u where u.id = a.user_id)), 'add', a.added_by, a.added_by_name, a.added_at from public.legal_access a;
-- written by the table itself, whatever function changed it
create or replace function public.legal_access_trail() returns trigger
language plpgsql security definer set search_path = public as $$
declare r public.legal_access; nm text;
begin
  r := case when tg_op = 'DELETE' then old else new end;
  if not exists(select 1 from public.companies where id = r.company_id) then return null; end if;   -- the whole company is being removed
  nm := coalesce((select e.full_name from public.members m join public.employees e on e.id = m.employee_id where m.company_id = r.company_id and m.user_id = r.user_id), (select u.email from auth.users u where u.id = r.user_id));
  insert into public.legal_access_log(company_id, kind, ref_id, user_id, user_name, action, by_user, by_name)
  values (r.company_id, r.kind, r.ref_id, r.user_id, nm, case when tg_op = 'DELETE' then 'remove' else 'add' end, (select auth.uid()), nullif(public.signer_name(r.company_id), ''));
  return null;
end $$;
create or replace function public.legal_log_keep() returns trigger
language plpgsql set search_path = public as $$
begin
  if tg_op = 'DELETE' and not exists(select 1 from public.companies where id = old.company_id) then return old; end if;
  raise exception 'سجل الاطلاع لا يُعدَّل ولا يُحذف';
end $$;
create trigger legal_access_trail after insert or delete on public.legal_access for each row execute function public.legal_access_trail();
create trigger legal_access_log_keep before update or delete on public.legal_access_log for each row execute function public.legal_log_keep();

do $$
declare d text := pg_get_functiondef('public.export_wall(text, uuid)'::regprocedure);
begin
  if position('p_table = ''legal_access''' in d) = 0 then raise exception '0308: export_wall changed'; end if;
  execute replace(d, 'p_table = ''legal_access''', 'p_table in (''legal_access'',''legal_access_log'')');
end $$;

-- ================= 12. rules, change log, the read-only guard, grants =================
do $$
declare t text; r text; f regprocedure;
begin
  -- written by functions only; who reads ('' = nobody directly)
  for t, r in values
    ('supply_settings','company_id in (select public.my_cos())'), ('stock_layers',''), ('stock_count_snaps',''), ('mo_op_costs',''),
    ('stock_cost_changes','company_id in (select public.perm_cos(''reports'')) or company_id in (select public.role_cos(array[''owner'',''admin'',''finance'']))'),
    ('stock_batch_moves','company_id in (select public.perm_cos(''stock'')) and warehouse_id in (select w.id from public.warehouses w)'), ('stock_batch_fixes','company_id in (select public.perm_cos(''stock''))'),
    ('stock_holds','company_id in (select public.perm_cos(''stock'')) and warehouse_id in (select w.id from public.warehouses w)'), ('stock_hold_acts','hold_id in (select h.id from public.stock_holds h)'),
    ('stock_recalls','company_id in (select public.unscoped_cos()) and (company_id in (select public.perm_cos(''stock'')) or company_id in (select public.perm_cos(''sales'')))'), ('stock_recall_lines','recall_id in (select x.id from public.stock_recalls x)'),
    ('stock_transfer_parcels','transfer_id in (select x.id from public.stock_transfers x)'), ('stock_transfer_acts','transfer_id in (select x.id from public.stock_transfers x)'),
    ('service_certs','order_id in (select o.id from public.purchase_orders o)'), ('service_cert_lines','cert_id in (select c.id from public.service_certs c)'),
    ('lc_amendments','company_id in (select public.perm_cos(''je'')) or company_id in (select public.perm_cos(''reports''))'),
    ('maint_orders','(company_id in (select public.role_cos(array[''owner'',''admin'',''finance'',''hr''])) or company_id in (select public.perm_cos(''stock'')) or company_id in (select public.perm_cos(''je'')) or assignee_id in (select public.my_emp_ids()) or reported_by = (select auth.uid()))'),
    ('maint_parts','order_id in (select o.id from public.maint_orders o)'),
    ('demand_plans','company_id in (select public.perm_cos(''stock'')) or company_id in (select public.perm_cos(''purch''))'),
    ('party_addresses','case kind when ''customer'' then company_id in (select public.perm_cos(''sales'')) else company_id in (select public.perm_cos(''purch'')) end'),
    ('legal_access_log','company_id in (select public.legal_read_cos()) and ref_id not in (select public.legal_hidden_ids())') loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    if r <> '' then
      execute format('create policy %I on public.%I for select using (%s)', t || '_r', t, r);
      execute format('grant select on public.%I to authenticated', t); end if;
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
    if t in ('supply_settings','stock_holds','stock_recalls','stock_recall_lines','service_certs','lc_amendments','maint_orders','demand_plans','party_addresses') then
      execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t); end if;
  end loop;
end $$;
-- a member limited to some branches sees the orders of his branches (his own report and his own task are his in any case)
create policy branch_scope on public.maint_orders as restrictive for all using (company_id in (select public.unscoped_cos()) or branch_id is null or public.branch_ok(company_id, branch_id) or assignee_id in (select public.my_emp_ids()) or reported_by = (select auth.uid()));
drop trigger if exists audit_stock_transfers on public.stock_transfers;
create trigger audit_stock_transfers after insert or update on public.stock_transfers for each row execute function public.audit_trigger();
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('supply_settings_set','cost_method_set','stock_hold_add','stock_hold_decide','capa_from_inspection','batch_reassign','batch_list','batch_trace','recall_open','recall_line_set','recall_view','recall_close',
      'stock_transfer','transfer_receive','transfer_settle','count_open','count_save','count_sheet','my_counts','count_submit','count_recount','po_match','cert_save','cert_decide','cert_void','certs_list','pr_items','pr_classify','pr_budget','lc_track_set','lc_amend','lc_list',
      'mo_needs','mo_save','mo_step','mo_op_log','mo_op_void','mo_ops','mo_complete','wc_schedule','bom_cost','maint_order_save','maint_order_step','maint_part_issue','maint_part_return','maint_kpis','demand_plan_set','demand_forecast','stock_classes','stock_aging','stock_turnover','items_page','po_page',
      'party_address_save','doc_address_set','doc_addresses','supply_alerts') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('supply_cfg','stock_lock','supply_accounts','stock_cost_out','stock_unit_cost','stock_value_add','sm_cost','item_cost_guard','item_cost_apply','wh_held','wh_free','sm_before','sm_batches','hold_put','sm_hold','hold_take','hold_shift','qc_hold_apply','batch_trace_x',
      'wh_transit','wh_transit_guard','transfer_out','count_can','po_line_fx','po_fx_total','po_fill_lines','po_line_grni','pr_budget_x','routing_qc_guard','mo_routing_cost','bom_cost_x','forecast_by','forecast_pick','address_snap','delivery_address_trg','legal_access_trail','legal_log_keep','maint_order_can') loop
    execute format('revoke all on function %s from public, anon, authenticated', f); end loop;
end $$;
drop function public.b6_patch(regprocedure, text[]);
notify pgrst, 'reload schema';
