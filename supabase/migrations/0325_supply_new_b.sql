-- 0325: supply chain — the «غير موجودة» list, group B (warehouse work and manufacturing).
-- Nothing here states a law, a rate or an accounting standard: how scrap is booked and how often each value class is counted are
-- company settings («للتحقق» with the company's accountant), and existing companies keep what they had until they use the new parts.
--   1. Cycle counts by value class: A / B / C items counted every N days (company setting), a count opened for the items due only,
--      and the accuracy of past counts per class.
--   2. Directed put-away: zones, capacity and walking order on the bins; rules by item or category to a bin or a zone; suggestions
--      for what sits in a warehouse without a bin. Wave picking: several sales orders picked together in one walk, bin by bin.
--   3. Versions of a bill of materials with their dates: every save keeps the recipe it replaced; alternative bills per item;
--      substitute materials per component; by-products (at a value per unit) and co-products (a share of the cost).
--   4. Engineering change orders: a change to a bill proposed, approved by someone other than the requester, applied on its date.
--      The company may require them (then a bill is no longer edited directly).
--   5. A production order keeps its own materials (the bill in force when it was made), may be linked to a sales order line,
--      takes materials from a raw-materials warehouse and puts the product into another.
--   6. Materials issued before production, extra issues (with a reason) and returns, into work in progress (1310); receipts in
--      parts with good, scrap and rework quantities; the last receipt clears what is left. WIP report against the ledger.
--   7. Actual consumption against the bill for the quantity made (quantity and value), per order and per period.
--   8. Shop floor: a worker of a work centre starts, pauses and stops a step on a tablet and reports the quantities; the time
--      goes to the step's log as before.

create or replace function public.c10_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i] in src) = 0 then raise exception '0325: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    src := replace(src, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.c10_patch(regprocedure, text[]) from public, anon, authenticated;

-- ================= 0. settings =================
create table public.mfg_settings (
  company_id uuid primary key references public.companies(id) on delete cascade,
  eco_required boolean not null default false,          -- bills change only through an approved engineering change
  scrap_acct text not null default 'absorb' check (scrap_acct in ('absorb','expense')),   -- scrap cost in the good units, or to 5195
  raw_wh uuid references public.warehouses(id) on delete set null,    -- default warehouse materials are issued from
  fg_wh uuid references public.warehouses(id) on delete set null,     -- default warehouse finished goods go into
  cc_a int not null default 30 check (cc_a between 1 and 365), cc_b int not null default 90 check (cc_b between 1 and 365),
  cc_c int not null default 180 check (cc_c between 1 and 730), cc_n int not null default 365 check (cc_n between 1 and 730),
  updated_by uuid, updated_at timestamptz not null default now()
);
create index mfg_settings_raw on public.mfg_settings(raw_wh);
create index mfg_settings_fg on public.mfg_settings(fg_wh);
create or replace function public.mfg_cfg(p_company uuid) returns public.mfg_settings
language plpgsql stable security definer set search_path = public as $$
declare s public.mfg_settings;
begin
  select * into s from public.mfg_settings where company_id = p_company;
  if not found then s.company_id := p_company; s.eco_required := false; s.scrap_acct := 'absorb'; s.cc_a := 30; s.cc_b := 90; s.cc_c := 180; s.cc_n := 365; end if;
  return s;
end $$;
create or replace function public.mfg_settings_get(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return to_jsonb(public.mfg_cfg(p_company)) - 'updated_by';
end $$;
create or replace function public.mfg_settings_set(p_company uuid, p_doc jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare s public.mfg_settings; w uuid;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','finance']), false) then raise exception 'هذا الإعداد للمالك أو الإدارة أو المالية' using errcode = '42501'; end if;
  foreach w in array array[nullif(p_doc->>'raw_wh', '')::uuid, nullif(p_doc->>'fg_wh', '')::uuid] loop
    if w is not null and not exists(select 1 from public.warehouses where id = w and company_id = p_company and active and not coalesce(is_transit, false)) then raise exception 'المستودع غير موجود أو موقوف'; end if;
  end loop;
  insert into public.mfg_settings(company_id) values (p_company) on conflict do nothing;
  select * into s from public.mfg_settings where company_id = p_company for update;
  update public.mfg_settings set
    eco_required = coalesce((p_doc->>'eco_required')::boolean, s.eco_required), scrap_acct = coalesce(nullif(p_doc->>'scrap_acct', ''), s.scrap_acct),
    raw_wh = case when p_doc ? 'raw_wh' then nullif(p_doc->>'raw_wh', '')::uuid else s.raw_wh end, fg_wh = case when p_doc ? 'fg_wh' then nullif(p_doc->>'fg_wh', '')::uuid else s.fg_wh end,
    cc_a = coalesce(nullif(p_doc->>'cc_a', '')::int, s.cc_a), cc_b = coalesce(nullif(p_doc->>'cc_b', '')::int, s.cc_b), cc_c = coalesce(nullif(p_doc->>'cc_c', '')::int, s.cc_c), cc_n = coalesce(nullif(p_doc->>'cc_n', '')::int, s.cc_n),
    updated_by = (select auth.uid()), updated_at = now()
   where company_id = p_company;
exception when check_violation then raise exception 'قيمة غير صحيحة في الإعدادات: راجع الأيام والخيارات';
end $$;
create or replace function public.mfg_accounts(p_company uuid) returns void
language sql security definer set search_path = public as $$
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header) values
    (p_company, '1310', 'إنتاج تحت التشغيل', 'Work in progress', 'asset', '1000', false),
    (p_company, '5190', 'تكاليف تصنيع محمّلة', 'Manufacturing costs absorbed', 'exp', '5000', false),
    (p_company, '5195', 'هالك الإنتاج', 'Production scrap', 'exp', '5000', false)
  on conflict do nothing
$$;

-- ================= 1. cycle counts by value class =================
alter table public.stock_counts add column if not exists cycle boolean not null default false;
-- a count may be opened for some items only (the GUC is set by cycle_count_open for its own call)
select public.c10_patch('public.count_open(uuid, uuid, text, boolean, uuid[])', array[
  'from public.items i where i.company_id = p_company and i.type = ''stock'' order by i.code;',
  'from public.items i where i.company_id = p_company and i.type = ''stock''
     and (coalesce(current_setting(''waad.ccitems'', true), '''') = '''' or i.id = any(string_to_array(current_setting(''waad.ccitems'', true), '','')::uuid[])) order by i.code;']);

-- each item of the warehouse: its class, how often it is counted, when it was last counted and whether it is due
create or replace function public.cycle_count_due(p_company uuid, p_wh uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare st public.mfg_settings := public.mfg_cfg(p_company); cl jsonb; td date := public.riyadh_today();
begin
  if not coalesce(public.fin_can(p_company, 'stock'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.warehouses where id = p_wh and company_id = p_company) or not coalesce(public.wh_ok(p_wh), false) then raise exception 'المستودع غير موجود'; end if;
  cl := public.stock_classes(p_company, 12)->'rows';
  return jsonb_build_object('days', jsonb_build_object('A', st.cc_a, 'B', st.cc_b, 'C', st.cc_c, 'N', st.cc_n),
    'open', (select c.no from public.stock_counts c where c.warehouse_id = p_wh and c.status in ('draft','counted') limit 1),
    'rows', coalesce((
     with oh as (select item_id, sum(qty) q from public.stock_moves where warehouse_id = p_wh group by 1),
     lc as (select l.item_id, max(c.posted_at)::date d from public.stock_count_lines l join public.stock_counts c on c.id = l.count_id
             where c.warehouse_id = p_wh and c.status = 'posted' and l.counted is not null group by 1),
     r as (select i.id, i.code, i.name, i.unit, coalesce(x->>'abc', 'N') abc, coalesce(oh.q, 0) q, lc.d from public.items i
             left join oh on oh.item_id = i.id left join lc on lc.item_id = i.id
             left join lateral (select y x from jsonb_array_elements(cl) y where y->>'item' = i.id::text limit 1) z on true
            where i.company_id = p_company and i.type = 'stock' and i.active and (coalesce(oh.q, 0) <> 0 or lc.d is not null)),
     s as (select r.*, case abc when 'A' then st.cc_a when 'B' then st.cc_b when 'C' then st.cc_c else st.cc_n end n from r)
     select jsonb_agg(jsonb_build_object('item', id, 'code', code, 'name', name, 'unit', unit, 'abc', abc, 'every', n, 'on_hand', q, 'last', d,
        'next', coalesce(d + n, td), 'due', d is null or d + n <= td, 'late', case when d is null then null else td - (d + n) end)
        order by (d is null or d + n <= td) desc, abc, coalesce(d + n, td), code) from s), '[]'),
    -- how often the counts found the system right, per class (last 12 months, posted counts of this warehouse)
    'accuracy', coalesce((
     with l as (select l.item_id, l.diff from public.stock_count_lines l join public.stock_counts c on c.id = l.count_id
                 where c.warehouse_id = p_wh and c.status = 'posted' and l.counted is not null and c.posted_at >= now() - interval '12 months')
     select jsonb_object_agg(k, jsonb_build_object('lines', n, 'exact', e, 'pct', round(100.0 * e / n, 1))) from (
       select coalesce((select y->>'abc' from jsonb_array_elements(cl) y where y->>'item' = l.item_id::text limit 1), 'N') k, count(*) n, count(*) filter (where coalesce(l.diff, 0) = 0) e
         from l group by 1) a), '{}'));
end $$;
-- a count of the chosen items only (blind and counters as the full count)
create or replace function public.cycle_count_open(p_company uuid, p_wh uuid, p_items uuid[], p_blind boolean default null, p_counters uuid[] default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare cid uuid; n int;
begin
  perform public.require_fin(p_company, 'stockadj');
  n := cardinality(coalesce(p_items, '{}'));
  if n = 0 then raise exception 'اختر الأصناف المستحق جردها'; end if;
  if n > 2000 then raise exception 'الجرد الدوري حتى 2000 صنف في المرة'; end if;
  if exists(select 1 from unnest(p_items) u where not exists(select 1 from public.items i where i.id = u and i.company_id = p_company and i.type = 'stock')) then raise exception 'صنف ليس من أصناف المنشأة المخزنية'; end if;
  perform set_config('waad.ccitems', array_to_string(p_items, ','), true);
  begin
    cid := public.count_open(p_company, p_wh, 'جرد دوري حسب أهمية الصنف', p_blind, p_counters);
  exception when others then perform set_config('waad.ccitems', '', true); raise; end;
  perform set_config('waad.ccitems', '', true);
  update public.stock_counts set cycle = true where id = cid;
  return cid;
end $$;

-- ================= 2. directed put-away and wave picking =================
alter table public.stock_bins add column if not exists zone text check (zone is null or zone ~ '^[A-Za-z0-9][A-Za-z0-9._-]{0,19}$'),
  add column if not exists max_qty numeric(14,3) check (max_qty is null or max_qty > 0), add column if not exists seq int not null default 0 check (seq between 0 and 99999);
create table public.putaway_rules (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  warehouse_id uuid not null references public.warehouses(id) on delete cascade,
  item_id uuid references public.items(id) on delete cascade,
  category text check (category is null or length(category) <= 80),
  bin_id uuid references public.stock_bins(id) on delete cascade,
  zone text check (zone is null or length(zone) <= 20),
  priority int not null default 10 check (priority between 1 and 999),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  check ((item_id is not null) <> (category is not null)), check ((bin_id is not null) <> (zone is not null))
);
create index putaway_rules_wh on public.putaway_rules(warehouse_id, active);
create index putaway_rules_co on public.putaway_rules(company_id);
create index putaway_rules_item on public.putaway_rules(item_id);
create index putaway_rules_bin on public.putaway_rules(bin_id);

create or replace function public.bin_attr_set(p_bin uuid, p_doc jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare b public.stock_bins;
begin
  select * into b from public.stock_bins where id = p_bin;
  if not found or not coalesce(public.fin_can(b.company_id, 'stock'), false) or not coalesce(public.wh_ok(b.warehouse_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.stock_bins set zone = case when p_doc ? 'zone' then nullif(upper(btrim(p_doc->>'zone')), '') else zone end,
    max_qty = case when p_doc ? 'max_qty' then nullif(p_doc->>'max_qty', '')::numeric else max_qty end,
    seq = coalesce(nullif(p_doc->>'seq', '')::int, seq) where id = p_bin;
exception when check_violation then raise exception 'المنطقة حروف وأرقام بلا مسافات، والسعة أكبر من صفر';
end $$;
create or replace function public.putaway_rule_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare rid uuid := nullif(p_doc->>'id', '')::uuid; w uuid := nullif(p_doc->>'warehouse', '')::uuid; r public.putaway_rules; it uuid := nullif(p_doc->>'item', '')::uuid; bn uuid := nullif(p_doc->>'bin', '')::uuid;
begin
  perform public.require_fin(p_company, 'stock');
  if rid is not null then
    select * into r from public.putaway_rules where id = rid and company_id = p_company for update;
    if not found or not coalesce(public.wh_ok(r.warehouse_id), false) then raise exception 'القاعدة غير موجودة'; end if;
    w := r.warehouse_id;
  end if;
  if not exists(select 1 from public.warehouses where id = w and company_id = p_company) or not coalesce(public.wh_ok(w), false) then raise exception 'المستودع غير موجود'; end if;
  if it is not null and not exists(select 1 from public.items where id = it and company_id = p_company and type = 'stock') then raise exception 'اختر صنفا مخزنيا'; end if;
  if bn is not null and not exists(select 1 from public.stock_bins where id = bn and warehouse_id = w) then raise exception 'الموقع ليس في هذا المستودع'; end if;
  if rid is null then
    insert into public.putaway_rules(company_id, warehouse_id, item_id, category, bin_id, zone, priority)
    values (p_company, w, it, case when it is null then nullif(btrim(p_doc->>'category'), '') end, bn, case when bn is null then nullif(upper(btrim(p_doc->>'zone')), '') end, coalesce(nullif(p_doc->>'priority', '')::int, 10))
    returning id into rid;
  else
    update public.putaway_rules set item_id = it, category = case when it is null then nullif(btrim(p_doc->>'category'), '') end, bin_id = bn, zone = case when bn is null then nullif(upper(btrim(p_doc->>'zone')), '') end,
      priority = coalesce(nullif(p_doc->>'priority', '')::int, priority), active = coalesce((p_doc->>'active')::boolean, active) where id = rid;
  end if;
  return rid;
exception when check_violation then raise exception 'القاعدة لصنف أو فئة، إلى موقع أو منطقة';
end $$;
-- for what sits in the warehouse without a bin: the bins to put it in, by the rules (item, then category, by priority), then a bin
-- already holding the item, then empty bins in walking order; a bin with a capacity takes no more than its free room (all items)
create or replace function public.putaway_suggest(p_company uuid, p_wh uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r record; c record; lft numeric; res jsonb := '[]'; sg jsonb; room jsonb := '{}'; fr numeric; t numeric; why text;
begin
  if not coalesce(public.fin_can(p_company, 'stock'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.warehouses where id = p_wh and company_id = p_company) or not coalesce(public.wh_ok(p_wh), false) then raise exception 'المستودع غير موجود'; end if;
  -- free room of every bin with a capacity
  select coalesce(jsonb_object_agg(b.id::text, b.max_qty - coalesce((select sum(case when m.to_bin = b.id then m.qty else -m.qty end) from public.bin_moves m where m.to_bin = b.id or m.from_bin = b.id), 0)), '{}')
    into room from public.stock_bins b where b.warehouse_id = p_wh and b.active and b.max_qty is not null;
  for r in select i.id, i.code, i.name, i.unit, i.category, oh.q - coalesce(pl.q, 0) un
             from (select item_id, sum(qty) q from public.stock_moves where warehouse_id = p_wh group by 1) oh join public.items i on i.id = oh.item_id
             left join (select item_id, sum(case when to_bin is not null then qty else 0 end) - sum(case when from_bin is not null then qty else 0 end) q from public.bin_moves where warehouse_id = p_wh group by 1) pl on pl.item_id = oh.item_id
            where oh.q - coalesce(pl.q, 0) > 0.0005 order by i.code loop
    lft := r.un; sg := '[]';
    for c in
      select x.bin, x.code, min(x.k) k, min(x.why) why from (
        select b.id bin, b.code, 1000 + p.priority * 10 + 0 k, 'rule' why, b.seq from public.putaway_rules p join public.stock_bins b on b.id = p.bin_id
         where p.warehouse_id = p_wh and p.active and b.active and (p.item_id = r.id) union all
        select b.id, b.code, 1000 + p.priority * 10 + 1, 'rule', b.seq from public.putaway_rules p join public.stock_bins b on b.warehouse_id = p_wh and b.zone = p.zone and b.active
         where p.warehouse_id = p_wh and p.active and p.item_id = r.id union all
        select b.id, b.code, 20000 + p.priority * 10, 'cat', b.seq from public.putaway_rules p join public.stock_bins b on b.id = p.bin_id
         where p.warehouse_id = p_wh and p.active and b.active and p.category is not null and p.category = r.category union all
        select b.id, b.code, 20000 + p.priority * 10 + 1, 'cat', b.seq from public.putaway_rules p join public.stock_bins b on b.warehouse_id = p_wh and b.zone = p.zone and b.active
         where p.warehouse_id = p_wh and p.active and p.category is not null and p.category = r.category union all
        select b.id, b.code, 40000, 'same', b.seq from public.stock_bins b where b.warehouse_id = p_wh and b.active and public.bin_qty(b.id, r.id) > 0 union all
        select b.id, b.code, 60000, 'empty', b.seq from public.stock_bins b where b.warehouse_id = p_wh and b.active
           and not exists(select 1 from public.bin_moves m where (m.to_bin = b.id or m.from_bin = b.id) group by m.item_id having sum(case when m.to_bin = b.id then m.qty else -m.qty end) > 0)) x
       group by x.bin, x.code, x.seq order by min(x.k), x.seq, x.code limit 40 loop
      exit when lft <= 0.0005;
      fr := case when room ? c.bin::text then (room->>c.bin::text)::numeric end;
      t := case when fr is null then lft else least(lft, greatest(fr, 0)) end;
      continue when t <= 0.0005;
      sg := sg || jsonb_build_array(jsonb_build_object('bin', c.bin, 'code', c.code, 'qty', round(t, 3), 'why', c.why));
      if fr is not null then room := jsonb_set(room, array[c.bin::text], to_jsonb(fr - t)); end if;
      lft := lft - t;
    end loop;
    res := res || jsonb_build_array(jsonb_build_object('item', r.id, 'code', r.code, 'name', r.name, 'unit', r.unit, 'unplaced', r.un, 'left', round(greatest(lft, 0), 3), 'bins', sg));
  end loop;
  return res;
end $$;
create or replace function public.putaway_do(p_company uuid, p_wh uuid, p_lines jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare l jsonb; n int := 0; b public.stock_bins; pl numeric;
begin
  if not coalesce(public.fin_can(p_company, 'stock'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtext('bins:' || p_wh::text));
  for l in select * from jsonb_array_elements(coalesce(p_lines, '[]')) loop
    continue when coalesce(nullif(l->>'qty', '')::numeric, 0) <= 0;
    select * into b from public.stock_bins where id = nullif(l->>'bin', '')::uuid and warehouse_id = p_wh;
    if not found then raise exception 'الموقع ليس في هذا المستودع'; end if;
    if b.max_qty is not null then
      select coalesce(sum(case when m.to_bin = b.id then m.qty else -m.qty end), 0) into pl from public.bin_moves m where m.to_bin = b.id or m.from_bin = b.id;
      if pl + (l->>'qty')::numeric > b.max_qty + 0.0005 then raise exception 'سعة الموقع % لا تكفي (المتبقي %)', b.code, greatest(b.max_qty - pl, 0); end if;
    end if;
    perform public.bin_move(p_company, p_wh, (l->>'item')::uuid, null, b.id, (l->>'qty')::numeric, 'إيداع موجّه');
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'لا شيء للإيداع'; end if;
  return n;
end $$;

create table public.pick_waves (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  warehouse_id uuid not null references public.warehouses(id),
  status text not null default 'open' check (status in ('open','picked','cancelled')),
  assigned_to uuid references public.employees(id) on delete set null,
  note text check (note is null or length(note) <= 300),
  by_name text, created_by uuid default auth.uid(), created_at timestamptz not null default now(), picked_at timestamptz,
  unique (company_id, no)
);
create index pick_waves_co on public.pick_waves(company_id, status);
create index pick_waves_wh on public.pick_waves(warehouse_id);
create index pick_waves_emp on public.pick_waves(assigned_to);
alter table public.pick_lists add column if not exists wave_id uuid references public.pick_waves(id) on delete set null;
create index if not exists pick_lists_wave on public.pick_lists(wave_id);

-- open sales orders of the warehouse with stock still to deliver and no open pick list
create or replace function public.wave_candidates(p_company uuid, p_wh uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare dw uuid := public.wh_default(p_company);
begin
  if not coalesce(public.fin_can(p_company, 'stock'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.warehouses where id = p_wh and company_id = p_company) or not coalesce(public.wh_ok(p_wh), false) then raise exception 'المستودع غير موجود'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('order', o.id, 'no', o.no, 'date', o.date, 'customer', p.name, 'lines', x.n, 'qty', x.q) order by o.date, o.no)
    from public.sales_orders o left join public.parties p on p.id = o.party_id
    join lateral (select count(*) n, sum(l.qty - l.delivered) q from public.sales_order_lines l join public.items i on i.id = l.item_id where l.order_id = o.id and i.type = 'stock' and l.qty > l.delivered) x on x.n > 0
   where o.company_id = p_company and o.kind = 'order' and o.status = 'open' and coalesce(o.warehouse_id, dw) = p_wh
     and not exists(select 1 from public.pick_lists k where k.order_id = o.id and k.status = 'open')), '[]');
end $$;
create or replace function public.wave_create(p_company uuid, p_wh uuid, p_orders uuid[], p_assigned uuid default null, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare wid uuid; o uuid; pid uuid; n int := 0;
begin
  perform public.require_fin(p_company, 'stock');
  if not exists(select 1 from public.warehouses where id = p_wh and company_id = p_company) or not coalesce(public.wh_ok(p_wh), false) then raise exception 'المستودع غير موجود'; end if;
  if cardinality(coalesce(p_orders, '{}')) < 1 then raise exception 'اختر أوامر البيع'; end if;
  if cardinality(p_orders) > 100 then raise exception 'الموجة حتى 100 أمر'; end if;
  insert into public.pick_waves(company_id, no, warehouse_id, assigned_to, note, by_name)
  values (p_company, public.next_doc_no(p_company, 'WV'), p_wh, p_assigned, nullif(left(btrim(coalesce(p_note, '')), 300), ''), public.signer_name(p_company)) returning id into wid;
  foreach o in array p_orders loop
    if exists(select 1 from public.pick_lists k where k.order_id = o and k.status = 'open') then raise exception 'لأمر البيع قائمة تجهيز مفتوحة'; end if;
    pid := public.pick_create(p_company, o, p_wh, null, p_assigned);
    update public.pick_lists set wave_id = wid where id = pid;
    n := n + 1;
  end loop;
  return wid;
end $$;
-- one walk: every bin in its order with the items to take and, for each, how much goes to which order
create or replace function public.wave_sheet(p_wave uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare w public.pick_waves;
begin
  select * into w from public.pick_waves where id = p_wave;
  if not found or not coalesce(public.fin_can(w.company_id, 'stock'), false) or not coalesce(public.wh_ok(w.warehouse_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('wave', to_jsonb(w) - 'created_by', 'warehouse', (select name from public.warehouses where id = w.warehouse_id),
    'emp', (select full_name from public.employees where id = w.assigned_to),
    'lists', coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'no', k.no, 'status', k.status, 'order', so.no, 'customer', p.name) order by k.no)
       from public.pick_lists k left join public.sales_orders so on so.id = k.order_id left join public.parties p on p.id = k.party_id where k.wave_id = w.id), '[]'),
    'stops', coalesce((select jsonb_agg(s order by s->>'seqk', s->>'bin_code', s->>'code') from (
       select jsonb_build_object('bin', l.bin_id, 'bin_code', coalesce(b.code, ''), 'zone', b.zone, 'seqk', lpad(coalesce(b.seq, 99999)::text, 6, '0'), 'item', i.id, 'code', i.code, 'name', i.name, 'unit', i.unit,
              'qty', sum(l.qty), 'picked', sum(l.picked), 'in_bin', case when l.bin_id is not null then public.bin_qty(l.bin_id, i.id) end,
              'split', jsonb_agg(jsonb_build_object('line', l.id, 'pick', k.no, 'order', so.no, 'qty', l.qty) order by k.no)) s
         from public.pick_lines l join public.pick_lists k on k.id = l.pick_id join public.items i on i.id = l.item_id left join public.stock_bins b on b.id = l.bin_id left join public.sales_orders so on so.id = k.order_id
        where k.wave_id = w.id and k.status <> 'cancelled' group by l.bin_id, b.code, b.zone, b.seq, i.id, i.code, i.name, i.unit) x), '[]'));
end $$;
-- what was picked per bin and item is shared over the orders in list order; each list is confirmed as a single list is
create or replace function public.wave_confirm(p_wave uuid, p_lines jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare w public.pick_waves; l jsonb; q numeric; ln record; t numeric; per jsonb := '{}'; k text; n int := 0;
begin
  select * into w from public.pick_waves where id = p_wave for update;
  if not found or not coalesce(public.fin_can(w.company_id, 'stock'), false) or not coalesce(public.wh_ok(w.warehouse_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if w.status <> 'open' then raise exception 'الموجة ليست مفتوحة'; end if;
  for l in select * from jsonb_array_elements(coalesce(p_lines, '[]')) loop
    q := coalesce(nullif(l->>'picked', '')::numeric, 0); continue when q <= 0;
    for ln in select pl.id, pl.pick_id, pl.qty from public.pick_lines pl join public.pick_lists pk on pk.id = pl.pick_id
               where pk.wave_id = w.id and pk.status = 'open' and pl.item_id = (l->>'item')::uuid and pl.bin_id is not distinct from nullif(l->>'bin', '')::uuid order by pk.no, pl.id loop
      exit when q <= 0;
      t := least(q, ln.qty);
      per := jsonb_set(per, array[ln.pick_id::text], coalesce(per->ln.pick_id::text, '[]') || jsonb_build_array(jsonb_build_object('line', ln.id, 'picked', t)));
      q := q - t;
    end loop;
    if q > 0.0005 then raise exception 'الكمية المجهّزة أكبر من المطلوب في الموجة'; end if;
  end loop;
  for k in select jsonb_object_keys(per) loop
    perform public.pick_confirm(k::uuid, per->k); n := n + 1;
  end loop;
  if n = 0 then raise exception 'لم يُجهّز شيء'; end if;
  update public.pick_waves set status = 'picked', picked_at = now() where id = w.id;
  return n;
end $$;
create or replace function public.wave_cancel(p_wave uuid) returns void
language plpgsql security definer set search_path = public as $$
declare w public.pick_waves;
begin
  select * into w from public.pick_waves where id = p_wave for update;
  if not found or not coalesce(public.fin_can(w.company_id, 'stock'), false) or not coalesce(public.wh_ok(w.warehouse_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if w.status <> 'open' then raise exception 'الموجة ليست مفتوحة'; end if;
  update public.pick_lists set status = 'cancelled' where wave_id = w.id and status = 'open';
  update public.pick_waves set status = 'cancelled' where id = w.id;
end $$;

-- ================= 3. bill versions, alternatives, substitutes, by-products =================
create table public.bom_versions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  item_id uuid not null references public.items(id) on delete cascade,
  alt text not null default '' check (alt = '' or alt ~ '^[A-Za-z0-9][A-Za-z0-9-]{0,19}$'),   -- '' = the main bill
  name text check (name is null or length(name) <= 80),
  ver int not null check (ver > 0),
  status text not null default 'active' check (status in ('active','superseded')),
  valid_from date not null, valid_to date,
  output_qty numeric(14,3) not null check (output_qty > 0), extra_cost numeric(14,2) not null default 0, cost_src text not null default 'fixed',
  lines jsonb not null default '[]', outputs jsonb not null default '[]', subs jsonb not null default '[]',
  reason text check (reason is null or length(reason) <= 300), eco_id uuid,
  by_name text, by_user uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, item_id, alt, ver)
);
create unique index bom_versions_one_active on public.bom_versions(company_id, item_id, alt) where status = 'active';
create index bom_versions_item on public.bom_versions(item_id);
-- every bill already there becomes its version 1
insert into public.bom_versions(company_id, item_id, alt, ver, status, valid_from, output_qty, extra_cost, cost_src, lines, reason, by_name)
select b.company_id, b.item_id, '', 1, 'active', b.updated_at::date, b.output_qty, b.extra_cost, b.cost_src,
       coalesce((select jsonb_agg(jsonb_build_object('item', l.item_id, 'qty', l.qty, 'scrap', l.scrap_pct) order by l.id) from public.bom_lines l where l.bom_id = b.id), '[]'), 'الإصدار الموجود قبل تتبع الإصدارات', null
  from public.boms b;

-- checks a proposed bill and returns it in one shape: {output_qty, extra_cost, cost_src, note, lines, outputs, subs}
create or replace function public.bom_norm(p_company uuid, p_item uuid, p jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare it public.items; ci public.items; l jsonb; ls jsonb := '[]'; os jsonb := '[]'; ss jsonb := '[]'; li uuid[] := '{}'; oi uuid[] := '{}'; sh numeric := 0; oq numeric := coalesce(nullif(p->>'output_qty', '')::numeric, 1);
begin
  select * into it from public.items where id = p_item and company_id = p_company;
  if not found or it.type <> 'stock' then raise exception 'الصنف المصنّع يكون صنفا مخزنيا'; end if;
  if it.track_serial then raise exception 'الأصناف ذات الأرقام التسلسلية لا تُصنّع هنا بعد'; end if;
  if oq <= 0 then raise exception 'كمية الإنتاج أكبر من صفر'; end if;
  if coalesce(nullif(p->>'extra_cost', '')::numeric, 0) < 0 then raise exception 'التكلفة الإضافية لا تكون سالبة'; end if;
  if coalesce(p->>'cost_src', 'fixed') not in ('fixed','planned','actual') then raise exception 'طريقة تحميل المراحل غير صحيحة'; end if;
  for l in select x from jsonb_array_elements(coalesce(p->'lines', '[]')) x loop
    select * into ci from public.items where id = nullif(l->>'item', '')::uuid and company_id = p_company;
    if not found or ci.type <> 'stock' then raise exception 'المكوّن يكون صنفا مخزنيا من أصناف المنشأة'; end if;
    if ci.id = p_item then raise exception 'الصنف لا يكون مكوّنا لنفسه'; end if;
    if ci.track_serial then raise exception 'المكوّن «%» يتتبع أرقاما تسلسلية، ولا يُستهلك في التصنيع هنا بعد', ci.name; end if;
    if coalesce(nullif(l->>'qty', '')::numeric, 0) <= 0 then raise exception 'كمية المكوّن أكبر من صفر'; end if;
    if coalesce(nullif(l->>'scrap', '')::numeric, 0) not between 0 and 90 then raise exception 'نسبة الهدر بين 0 و90'; end if;
    if ci.id = any(li) then raise exception 'المكوّن «%» مكرر في القائمة', ci.name; end if;
    li := li || ci.id;
    ls := ls || jsonb_build_array(jsonb_build_object('item', ci.id, 'qty', (l->>'qty')::numeric, 'scrap', coalesce(nullif(l->>'scrap', '')::numeric, 0)));
  end loop;
  if jsonb_array_length(ls) = 0 then raise exception 'أضف مكوّنا واحدا على الأقل'; end if;
  -- no loop: the item must not appear among the components of its components, at any depth (through the main bills)
  if exists(with recursive r(item) as (select u from unnest(li) u
              union select bl.item_id from r join public.boms b on b.item_id = r.item and b.company_id = p_company join public.bom_lines bl on bl.bom_id = b.id)
            select 1 from r where r.item = p_item) then raise exception 'المكوّنات تعود إلى الصنف نفسه (حلقة)'; end if;
  -- by-products (a value per unit, taken off the cost) and co-products (a share of the cost)
  for l in select x from jsonb_array_elements(coalesce(p->'outputs', '[]')) x loop
    continue when nullif(l->>'item', '') is null;
    select * into ci from public.items where id = (l->>'item')::uuid and company_id = p_company;
    if not found or ci.type <> 'stock' then raise exception 'الناتج الثانوي يكون صنفا مخزنيا'; end if;
    if ci.id = p_item or ci.id = any(li) or ci.id = any(oi) then raise exception 'الناتج «%» هو الصنف نفسه أو أحد مكوّناته أو مكرر', ci.name; end if;
    if ci.track_serial then raise exception 'الناتج «%» يتتبع أرقاما تسلسلية', ci.name; end if;
    if coalesce(nullif(l->>'qty', '')::numeric, 0) <= 0 then raise exception 'كمية الناتج أكبر من صفر'; end if;
    if coalesce(l->>'kind', '') not in ('by','co') then raise exception 'نوع الناتج: ثانوي أو مشترك'; end if;
    if l->>'kind' = 'co' then
      if coalesce(nullif(l->>'share', '')::numeric, 0) <= 0 or (l->>'share')::numeric >= 100 then raise exception 'حصة الناتج المشترك من التكلفة بين 0 و100'; end if;
      sh := sh + (l->>'share')::numeric;
    elsif nullif(l->>'value', '') is not null and (l->>'value')::numeric < 0 then raise exception 'قيمة الناتج الثانوي لا تكون سالبة'; end if;
    oi := oi || ci.id;
    os := os || jsonb_build_array(jsonb_build_object('item', ci.id, 'qty', (l->>'qty')::numeric, 'kind', l->>'kind',
      'share', case when l->>'kind' = 'co' then (l->>'share')::numeric end, 'value', case when l->>'kind' = 'by' then nullif(l->>'value', '')::numeric end));
  end loop;
  if sh >= 100 then raise exception 'مجموع حصص النواتج المشتركة أقل من 100، والباقي للصنف الرئيسي'; end if;
  -- substitutes: another material in place of a component, at a ratio (units of the substitute for one unit of the component)
  for l in select x from jsonb_array_elements(coalesce(p->'subs', '[]')) x loop
    continue when nullif(l->>'item', '') is null;
    if not (nullif(l->>'of', '')::uuid = any(li)) then raise exception 'البديل لمكوّن موجود في القائمة'; end if;
    select * into ci from public.items where id = (l->>'item')::uuid and company_id = p_company;
    if not found or ci.type <> 'stock' or ci.track_serial then raise exception 'المادة البديلة صنف مخزني بلا أرقام تسلسلية'; end if;
    if ci.id = p_item or ci.id = (l->>'of')::uuid then raise exception 'المادة البديلة غير المكوّن نفسه'; end if;
    if coalesce(nullif(l->>'ratio', '')::numeric, 0) <= 0 or (l->>'ratio')::numeric > 1000 then raise exception 'نسبة البديل أكبر من صفر'; end if;
    if exists(select 1 from jsonb_array_elements(ss) y where y->>'of' = l->>'of' and y->>'item' = l->>'item') then continue; end if;
    ss := ss || jsonb_build_array(jsonb_build_object('of', (l->>'of')::uuid, 'item', ci.id, 'ratio', (l->>'ratio')::numeric, 'pri', coalesce(nullif(l->>'pri', '')::int, 1)));
  end loop;
  return jsonb_build_object('output_qty', oq, 'extra_cost', coalesce(nullif(p->>'extra_cost', '')::numeric, 0), 'cost_src', coalesce(nullif(p->>'cost_src', ''), 'fixed'),
    'note', nullif(btrim(coalesce(p->>'note', '')), ''), 'name', nullif(left(btrim(coalesce(p->>'name', '')), 80), ''), 'lines', ls, 'outputs', os, 'subs', ss);
end $$;
-- a new version of a bill (main or alternative): the active one before it ends today
create or replace function public.bom_ver_add(p_company uuid, p_item uuid, p_alt text, n jsonb, p_reason text, p_eco uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare vid uuid; v int; td date := public.riyadh_today();
begin
  perform pg_advisory_xact_lock(hashtext('bomver:' || p_item::text || ':' || coalesce(p_alt, '')));
  select coalesce(max(ver), 0) + 1 into v from public.bom_versions where company_id = p_company and item_id = p_item and alt = coalesce(p_alt, '');
  update public.bom_versions set status = 'superseded', valid_to = td where company_id = p_company and item_id = p_item and alt = coalesce(p_alt, '') and status = 'active';
  insert into public.bom_versions(company_id, item_id, alt, name, ver, status, valid_from, output_qty, extra_cost, cost_src, lines, outputs, subs, reason, eco_id, by_name)
  values (p_company, p_item, coalesce(p_alt, ''), n->>'name', v, 'active', td, (n->>'output_qty')::numeric, (n->>'extra_cost')::numeric, n->>'cost_src', n->'lines', n->'outputs', n->'subs',
          nullif(left(btrim(coalesce(p_reason, '')), 300), ''), p_eco, public.signer_name(p_company))
  returning id into vid;
  return vid;
end $$;
-- the main bill written as before (boms + bom_lines) and kept as a version; outputs and substitutes are carried from the version before when not given
create or replace function public.bom_write(p_company uuid, p_item uuid, p jsonb, p_reason text, p_eco uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare bid uuid; n jsonb; pv public.bom_versions; l jsonb;
begin
  select * into pv from public.bom_versions where company_id = p_company and item_id = p_item and alt = '' and status = 'active';
  if found then
    if not (p ? 'outputs') then p := p || jsonb_build_object('outputs', pv.outputs); end if;
    -- carried substitutes of a component taken off the bill go with it
    if not (p ? 'subs') then p := p || jsonb_build_object('subs', coalesce((select jsonb_agg(s) from jsonb_array_elements(pv.subs) s where exists(select 1 from jsonb_array_elements(coalesce(p->'lines', '[]')) x where x->>'item' = s->>'of')), '[]')); end if;
    if not (p ? 'cost_src') then p := p || jsonb_build_object('cost_src', pv.cost_src); end if;
  end if;
  if not (p ? 'cost_src') then p := p || jsonb_build_object('cost_src', coalesce((select cost_src from public.boms where company_id = p_company and item_id = p_item), 'fixed')); end if;
  n := public.bom_norm(p_company, p_item, p);
  insert into public.boms(company_id, item_id, output_qty, extra_cost, note, cost_src) values (p_company, p_item, (n->>'output_qty')::numeric, (n->>'extra_cost')::numeric, n->>'note', n->>'cost_src')
  on conflict (company_id, item_id) do update set output_qty = excluded.output_qty, extra_cost = excluded.extra_cost, note = excluded.note, cost_src = excluded.cost_src, updated_at = now()
  returning id into bid;
  delete from public.bom_lines where bom_id = bid;
  for l in select x from jsonb_array_elements(n->'lines') x loop
    insert into public.bom_lines(company_id, bom_id, item_id, qty, scrap_pct) values (p_company, bid, (l->>'item')::uuid, (l->>'qty')::numeric, (l->>'scrap')::numeric);
  end loop;
  perform public.bom_ver_add(p_company, p_item, '', n, p_reason, p_eco);
  return bid;
end $$;
create or replace function public.bom_save(p_company uuid, p_item uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'stock');
  if (public.mfg_cfg(p_company)).eco_required and exists(select 1 from public.boms where company_id = p_company and item_id = p_item) then
    raise exception 'تعديل قائمة المكوّنات بأمر تغيير هندسي معتمد (إعداد المنشأة)'; end if;
  return public.bom_write(p_company, p_item, p, p->>'reason', null);
end $$;
-- an alternative bill of an item (another recipe for the same product), chosen on a production order
create or replace function public.bom_alt_save(p_company uuid, p_item uuid, p_alt text, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare a text := upper(btrim(coalesce(p_alt, '')));
begin
  perform public.require_fin(p_company, 'stock');
  if a = '' or a !~ '^[A-Z0-9][A-Z0-9-]{0,19}$' then raise exception 'رمز القائمة البديلة حروف لاتينية وأرقام (حتى 20)'; end if;
  if not exists(select 1 from public.boms where company_id = p_company and item_id = p_item) then raise exception 'عرّف القائمة الرئيسية للصنف أولا'; end if;
  if (public.mfg_cfg(p_company)).eco_required then raise exception 'القوائم البديلة بأمر تغيير هندسي معتمد (إعداد المنشأة)'; end if;
  if nullif(btrim(coalesce(p->>'name', '')), '') is null then raise exception 'اكتب اسم القائمة البديلة'; end if;
  return public.bom_ver_add(p_company, p_item, a, public.bom_norm(p_company, p_item, p), p->>'reason', null);
end $$;
create or replace function public.bom_alt_off(p_company uuid, p_item uuid, p_alt text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'stock');
  if coalesce(p_alt, '') = '' then raise exception 'القائمة الرئيسية تُحذف من «قوائم المكوّنات»'; end if;
  update public.bom_versions set status = 'superseded', valid_to = public.riyadh_today() where company_id = p_company and item_id = p_item and alt = p_alt and status = 'active';
  if not found then raise exception 'القائمة البديلة غير موجودة'; end if;
end $$;
select public.c10_patch('public.bom_delete(uuid, uuid)', array[
  'delete from public.boms where company_id = p_company and item_id = p_item;',
  'update public.bom_versions set status = ''superseded'', valid_to = public.riyadh_today() where company_id = p_company and item_id = p_item and status = ''active'';
  delete from public.boms where company_id = p_company and item_id = p_item;']);

-- ================= 4. engineering change orders =================
create table public.eng_changes (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  item_id uuid not null references public.items(id) on delete cascade,
  alt text not null default '',
  title text not null check (length(btrim(title)) between 3 and 150),
  reason text check (reason is null or length(reason) <= 1000),
  effective date not null,
  proposed jsonb not null, before jsonb,
  status text not null default 'draft' check (status in ('draft','submitted','approved','rejected','applied','cancelled')),
  req_by uuid default auth.uid(), req_name text, submitted_at timestamptz,
  dec_by uuid, dec_name text, dec_at timestamptz, dec_note text check (dec_note is null or length(dec_note) <= 500),
  applied_at timestamptz, version_id uuid references public.bom_versions(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
create index eng_changes_co on public.eng_changes(company_id, status);
create index eng_changes_item on public.eng_changes(item_id);
create index eng_changes_ver on public.eng_changes(version_id);
alter table public.bom_versions add constraint bom_versions_eco_fk foreign key (eco_id) references public.eng_changes(id) on delete set null;
create index bom_versions_eco on public.bom_versions(eco_id);

create or replace function public.eco_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare eid uuid := nullif(p_doc->>'id', '')::uuid; e public.eng_changes; it uuid := nullif(p_doc->>'item', '')::uuid; a text := upper(btrim(coalesce(p_doc->>'alt', ''))); ef date := coalesce(nullif(p_doc->>'effective', '')::date, public.riyadh_today()); n jsonb;
begin
  perform public.require_fin(p_company, 'stock');
  if eid is not null then
    select * into e from public.eng_changes where id = eid and company_id = p_company for update;
    if not found then raise exception 'الأمر غير موجود'; end if;
    if e.status <> 'draft' then raise exception 'يُعدَّل الأمر وهو مسودة'; end if;
    if e.req_by is distinct from (select auth.uid()) and not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'يعدّله من أنشأه' using errcode = '42501'; end if;
    it := e.item_id; a := e.alt;
  end if;
  if a <> '' and a !~ '^[A-Z0-9][A-Z0-9-]{0,19}$' then raise exception 'رمز القائمة البديلة حروف لاتينية وأرقام (حتى 20)'; end if;
  if ef < public.riyadh_today() then raise exception 'تاريخ السريان اليوم أو بعده'; end if;
  if length(btrim(coalesce(p_doc->>'title', ''))) < 3 then raise exception 'اكتب عنوان التغيير'; end if;
  if a <> '' and not exists(select 1 from public.boms where company_id = p_company and item_id = it) then raise exception 'عرّف القائمة الرئيسية للصنف أولا'; end if;
  n := public.bom_norm(p_company, it, coalesce(p_doc->'proposed', '{}'));
  if a <> '' and n->>'name' is null then raise exception 'اكتب اسم القائمة البديلة'; end if;
  if eid is null then
    insert into public.eng_changes(company_id, no, item_id, alt, title, reason, effective, proposed, req_name)
    values (p_company, public.next_doc_no(p_company, 'ECO'), it, a, btrim(p_doc->>'title'), nullif(btrim(coalesce(p_doc->>'reason', '')), ''), ef, n, public.signer_name(p_company)) returning id into eid;
  else
    update public.eng_changes set title = btrim(p_doc->>'title'), reason = nullif(btrim(coalesce(p_doc->>'reason', '')), ''), effective = ef, proposed = n where id = eid;
  end if;
  return eid;
end $$;
-- apply an approved change: a new version of the bill (the main one rewrites the live bill). No permission test here: eco_act and the job call it.
create or replace function public.eco_apply(p_id uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare e public.eng_changes; vid uuid;
begin
  select * into e from public.eng_changes where id = p_id for update;
  if e.status <> 'approved' then return null; end if;
  if e.alt = '' then
    perform public.bom_write(e.company_id, e.item_id, e.proposed, e.no || ' · ' || e.title, e.id);
  else
    perform public.bom_ver_add(e.company_id, e.item_id, e.alt, public.bom_norm(e.company_id, e.item_id, e.proposed), e.no || ' · ' || e.title, e.id);
  end if;
  select id into vid from public.bom_versions where company_id = e.company_id and item_id = e.item_id and alt = e.alt and status = 'active';
  update public.eng_changes set status = 'applied', applied_at = now(), version_id = vid where id = e.id;
  return vid;
end $$;
-- submit (the requester), approve / reject (owner, admin or the stock-adjustment permission, never the requester — the owner
-- alone only when no other owner/admin exists), cancel (the requester or owner/admin, before it is applied)
create or replace function public.eco_act(p_id uuid, p_act text, p_note text default null) returns text
language plpgsql security definer set search_path = public as $$
declare e public.eng_changes; me uuid := (select auth.uid()); cur public.bom_versions;
begin
  select * into e from public.eng_changes where id = p_id for update;
  if not found or not (coalesce(public.fin_can(e.company_id, 'stock'), false) or coalesce(public.has_role(e.company_id, array['owner','admin']), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_act = 'submit' then
    if e.status <> 'draft' then raise exception 'الأمر ليس مسودة'; end if;
    if e.req_by is distinct from me and not coalesce(public.has_role(e.company_id, array['owner','admin']), false) then raise exception 'يرفعه من أنشأه' using errcode = '42501'; end if;
    select * into cur from public.bom_versions where company_id = e.company_id and item_id = e.item_id and alt = e.alt and status = 'active';
    update public.eng_changes set status = 'submitted', submitted_at = now(),
      before = case when cur.id is null then null else jsonb_build_object('ver', cur.ver, 'output_qty', cur.output_qty, 'extra_cost', cur.extra_cost, 'cost_src', cur.cost_src, 'lines', cur.lines, 'outputs', cur.outputs, 'subs', cur.subs, 'name', cur.name) end
     where id = e.id;
    return 'submitted';
  elsif p_act in ('approve','reject') then
    if e.status <> 'submitted' then raise exception 'الأمر ليس بانتظار الاعتماد'; end if;
    if not (coalesce(public.has_role(e.company_id, array['owner','admin']), false) or coalesce(public.fin_can(e.company_id, 'stockadj'), false)) then raise exception 'يعتمد التغيير الهندسي المالك أو الإدارة أو صاحب صلاحية تسويات المخزون' using errcode = '42501'; end if;
    if e.req_by = me and not coalesce(public.sole_owner_ok(e.company_id, array['owner','admin']), false) then raise exception 'لا يعتمد صاحب الطلب طلبه' using errcode = '42501'; end if;
    if p_act = 'reject' and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
    update public.eng_changes set status = case when p_act = 'approve' then 'approved' else 'rejected' end, dec_by = me, dec_name = public.signer_name(e.company_id), dec_at = now(),
      dec_note = nullif(left(btrim(coalesce(p_note, '')), 500), '') where id = e.id;
    if p_act = 'approve' and e.effective <= public.riyadh_today() then perform public.eco_apply(e.id); return 'applied'; end if;
    return case when p_act = 'approve' then 'approved' else 'rejected' end;
  elsif p_act = 'cancel' then
    if e.status not in ('draft','submitted','approved') then raise exception 'لا يُلغى الأمر في حالته'; end if;
    if e.req_by is distinct from me and not coalesce(public.has_role(e.company_id, array['owner','admin']), false) then raise exception 'يلغيه من أنشأه أو المالك أو الإدارة' using errcode = '42501'; end if;
    update public.eng_changes set status = 'cancelled' where id = e.id;
    return 'cancelled';
  end if;
  raise exception 'إجراء غير معروف';
end $$;
-- the daily job (from supply_daily): approved changes whose date has come; one change's failure does not stop the others
create or replace function public.mfg_daily() returns jsonb
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0; bad int := 0;
begin
  for r in select id from public.eng_changes where status = 'approved' and effective <= public.riyadh_today() order by effective, created_at limit 500 loop
    begin perform public.eco_apply(r.id); n := n + 1;
    exception when others then bad := bad + 1;
    end;
  end loop;
  return jsonb_build_object('eco_applied', n, 'eco_failed', bad);
end $$;
select public.c10_patch('public.supply_daily()', array[
  'return jsonb_build_object(''companies'', k, ''kept'', n, ''failed'', bad);',
  'begin perform public.mfg_daily(); exception when others then bad := bad + 1; end;   -- 0325: engineering changes due today
  return jsonb_build_object(''companies'', k, ''kept'', n, ''failed'', bad);']);

-- ================= 5. the order's own materials, warehouses and sales order =================
alter table public.production_orders
  add column if not exists src_wh_id uuid references public.warehouses(id),
  add column if not exists sales_order_id uuid references public.sales_orders(id) on delete set null,
  add column if not exists so_line_id bigint references public.sales_order_lines(id) on delete set null,
  add column if not exists bom_alt text not null default '',
  add column if not exists bom_ver_id uuid references public.bom_versions(id) on delete set null,
  add column if not exists unit_extra numeric(16,6),
  add column if not exists outputs jsonb not null default '[]',
  add column if not exists wip boolean not null default false,
  add column if not exists qty_done numeric(14,3) not null default 0,
  add column if not exists scrap_done numeric(14,3) not null default 0,
  add column if not exists rework_qty numeric(14,3) not null default 0;
create index if not exists production_orders_src on public.production_orders(src_wh_id);
create index if not exists production_orders_so on public.production_orders(sales_order_id);
create index if not exists production_orders_sol on public.production_orders(so_line_id);
create index if not exists production_orders_ver on public.production_orders(bom_ver_id);

create table public.mo_materials (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  mo_id uuid not null references public.production_orders(id) on delete cascade,
  item_id uuid not null references public.items(id),
  per_unit numeric(18,8) not null check (per_unit >= 0),     -- for one unit of the product, scrap allowance included
  qty numeric(14,4) not null check (qty >= 0),
  sub_of bigint references public.mo_materials(id) on delete cascade,
  ratio numeric(12,4)
);
create index mo_materials_mo on public.mo_materials(mo_id);
create index mo_materials_co on public.mo_materials(company_id);
create index mo_materials_item on public.mo_materials(item_id);
create index mo_materials_sub on public.mo_materials(sub_of);

-- the materials of an order: the version of the bill in force (or the alternative chosen) when the order is first used
create or replace function public.mo_mat_build(p_mo uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o public.production_orders; v public.bom_versions; b public.boms;
begin
  select * into o from public.production_orders where id = p_mo;
  if exists(select 1 from public.mo_materials where mo_id = p_mo) then return; end if;
  select * into v from public.bom_versions where company_id = o.company_id and item_id = o.item_id and alt = o.bom_alt and status = 'active';
  if v.id is not null then
    insert into public.mo_materials(company_id, mo_id, item_id, per_unit, qty)
    select o.company_id, o.id, (l->>'item')::uuid, (l->>'qty')::numeric / v.output_qty * (1 + (l->>'scrap')::numeric / 100), round((l->>'qty')::numeric / v.output_qty * (1 + (l->>'scrap')::numeric / 100) * o.qty, 4)
      from jsonb_array_elements(v.lines) l;
    update public.production_orders set bom_ver_id = v.id, unit_extra = v.extra_cost / v.output_qty,
      outputs = coalesce((select jsonb_agg(x || jsonb_build_object('pu', (x->>'qty')::numeric / v.output_qty)) from jsonb_array_elements(v.outputs) x), '[]') where id = o.id;
  else
    select * into b from public.boms where company_id = o.company_id and item_id = o.item_id;
    if b.id is null then raise exception 'عرّف مكوّنات الصنف أولا'; end if;
    insert into public.mo_materials(company_id, mo_id, item_id, per_unit, qty)
    select o.company_id, o.id, l.item_id, l.qty / b.output_qty * (1 + l.scrap_pct / 100), round(l.qty / b.output_qty * (1 + l.scrap_pct / 100) * o.qty, 4) from public.bom_lines l where l.bom_id = b.id;
    update public.production_orders set unit_extra = b.extra_cost / b.output_qty where id = o.id;
  end if;
end $$;
-- after mo_save: warehouses (company defaults), the alternative bill, the sales order line, the materials
create or replace function public.mo_after_save(p_id uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare o public.production_orders; st public.mfg_settings; w uuid; a text; sl record; fresh boolean;
begin
  select * into o from public.production_orders where id = p_id for update;
  st := public.mfg_cfg(o.company_id);
  fresh := not exists(select 1 from public.mo_materials where mo_id = o.id);
  -- the finished goods warehouse: the company default when none was chosen on a new order
  if fresh and nullif(p->>'warehouse', '') is null and nullif(p->>'id', '') is null and st.fg_wh is not null and exists(select 1 from public.warehouses where id = st.fg_wh and active) and coalesce(public.wh_ok(st.fg_wh), false) then
    update public.production_orders set warehouse_id = st.fg_wh where id = o.id; o.warehouse_id := st.fg_wh; end if;
  if p ? 'src_wh' then
    w := nullif(p->>'src_wh', '')::uuid;
    if w is not null and (not exists(select 1 from public.warehouses where id = w and company_id = o.company_id and active and not coalesce(is_transit, false)) or not coalesce(public.wh_ok(w), false)) then raise exception 'مستودع الخامات غير موجود أو موقوف'; end if;
    update public.production_orders set src_wh_id = case when w = o.warehouse_id then null else w end where id = o.id;
  elsif fresh and nullif(p->>'id', '') is null and st.raw_wh is not null and st.raw_wh <> o.warehouse_id and exists(select 1 from public.warehouses where id = st.raw_wh and active) and coalesce(public.wh_ok(st.raw_wh), false) then
    update public.production_orders set src_wh_id = st.raw_wh where id = o.id;
  end if;
  if nullif(p->>'id', '') is null and nullif(btrim(coalesce(p->>'alt', '')), '') is not null then
    a := upper(btrim(p->>'alt'));
    if not exists(select 1 from public.bom_versions where company_id = o.company_id and item_id = o.item_id and alt = a and status = 'active') then raise exception 'القائمة البديلة غير موجودة'; end if;
    update public.production_orders set bom_alt = a where id = o.id;
  end if;
  if p ? 'so_line' then
    if nullif(p->>'so_line', '') is null then update public.production_orders set sales_order_id = null, so_line_id = null where id = o.id;
    else
      select l.id, l.item_id, so.id so_id, so.status, so.kind, so.branch_id into sl from public.sales_order_lines l join public.sales_orders so on so.id = l.order_id
       where l.id = (p->>'so_line')::bigint and so.company_id = o.company_id;
      if sl.id is null or sl.kind <> 'order' or not (sl.branch_id is null or coalesce(public.branch_ok(o.company_id, sl.branch_id), false)) then raise exception 'بند أمر البيع غير موجود'; end if;
      if sl.status <> 'open' then raise exception 'أمر البيع ليس مفتوحا'; end if;
      if sl.item_id <> o.item_id then raise exception 'بند أمر البيع لصنف آخر'; end if;
      update public.production_orders set sales_order_id = sl.so_id, so_line_id = sl.id where id = o.id;
    end if;
  end if;
  if fresh then perform public.mo_mat_build(o.id);
  else update public.mo_materials set qty = round(per_unit * o.qty, 4) where mo_id = o.id and qty <> round(per_unit * o.qty, 4); end if;
end $$;
select public.c10_patch('public.mo_save(uuid, jsonb)', array['return id_;', 'perform public.mo_after_save(id_, p); return id_;']);

-- what the order needs: its own materials (else the bill as before), available in its materials warehouse
drop function public.mo_needs(uuid);
create function public.mo_needs(p_id uuid) returns table(item_id uuid, code text, name text, unit text, need numeric, available numeric, avg_cost numeric, track_expiry boolean)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare o public.production_orders; b public.boms; sw uuid;
begin
  select * into o from public.production_orders where id = p_id;
  if not found or not (coalesce(public.fin_can(o.company_id, 'stock'), false) or coalesce(public.fin_can(o.company_id, 'purch'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.warehouse_id is not null and not coalesce(public.wh_ok(o.warehouse_id), false) then raise exception 'المستودع غير موجود'; end if;
  sw := coalesce(o.src_wh_id, o.warehouse_id);
  if sw is not null and not coalesce(public.wh_ok(sw), false) then raise exception 'مستودع الخامات خارج فروعك' using errcode = '42501'; end if;
  select * into b from public.boms where company_id = o.company_id and item_id = o.item_id;
  return query
  with src as (
    select m.item_id iid, sum(m.qty) q from public.mo_materials m where m.mo_id = o.id group by 1
    union all
    select l.item_id, sum(l.qty * o.qty / b.output_qty * (1 + l.scrap_pct / 100)) from public.bom_lines l where l.bom_id = b.id and not exists(select 1 from public.mo_materials m where m.mo_id = o.id) group by 1)
  select i.id, i.code, i.name, i.unit, round(sum(s.q), 3),
    public.wh_free(i.id, sw) - case when i.track_expiry then coalesce((select sum(sb.qty) from public.stock_batches sb where sb.item_id = i.id and sb.warehouse_id = sw and sb.qty > 0 and sb.expiry < public.riyadh_today()
        and not exists(select 1 from public.stock_holds h where h.item_id = sb.item_id and h.warehouse_id = sb.warehouse_id and h.status = 'open' and h.batch is not distinct from sb.batch and h.expiry is not distinct from sb.expiry)), 0) else 0 end,
    round(public.stock_unit_cost(i.id, sw), 4), i.track_expiry
    from src s join public.items i on i.id = s.iid where s.q > 0 group by i.id, i.code, i.name, i.unit, i.track_expiry order by i.name;
end $$;
-- the one-step finish stays for plain orders; an order with issues, receipts, by-products, an alternative bill or a separate
-- materials warehouse is finished from «تنفيذ الإنتاج»
select public.c10_patch('public.mo_complete(uuid, date, text, date, jsonb)', array[
  'if o.status not in (''open'',''in_progress'') then raise exception ''أمر الإنتاج ليس مفتوحا''; end if;',
  'if o.status not in (''open'',''in_progress'') then raise exception ''أمر الإنتاج ليس مفتوحا''; end if;
  if o.wip or o.qty_done > 0 or o.scrap_done > 0 or o.bom_alt <> '''' or jsonb_array_length(o.outputs) > 0 or coalesce(o.src_wh_id, o.warehouse_id) <> o.warehouse_id
     or exists(select 1 from public.mo_materials m where m.mo_id = o.id and m.sub_of is not null) then
    raise exception ''أنهِ هذا الأمر من «تنفيذ الإنتاج»: له صرف أو استلام جزئي أو نواتج ثانوية أو قائمة بديلة أو مستودع خامات''; end if;']);
select public.c10_patch('public.mo_cancel(uuid)', array[
  'update public.production_orders set status = ''cancelled'' where id = p_id;',
  'if o.qty_done > 0 or o.scrap_done > 0 then raise exception ''استُلم إنتاج من هذا الأمر: أنهِه بدل إلغائه''; end if;
  if exists(select 1 from public.mo_wip(o.id) w where abs(w.iq - w.cq) > 0.0005 or abs(w.iv - w.cv) >= 0.01) then raise exception ''أرجع المواد المصروفة للأمر إلى المستودع أولا''; end if;
  update public.production_orders set status = ''cancelled'' where id = p_id;']);

-- substitute: part (or all) of a component replaced by an approved substitute of the bill, at its ratio
create or replace function public.mo_substitute(p_mo uuid, p_line bigint, p_item uuid, p_qty numeric) returns void
language plpgsql security definer set search_path = public as $$
declare o public.production_orders; ln public.mo_materials; r numeric; iss numeric; ex bigint;
begin
  select * into o from public.production_orders where id = p_mo for update;
  if not found or not coalesce(public.fin_can(o.company_id, 'stock'), false) or not coalesce(public.wh_ok(o.warehouse_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.status not in ('planned','open','in_progress') then raise exception 'أمر الإنتاج ليس مفتوحا'; end if;
  perform public.mo_mat_build(o.id);
  select * into ln from public.mo_materials where id = p_line and mo_id = o.id and sub_of is null for update;
  if not found then raise exception 'المكوّن غير موجود في الأمر'; end if;
  select (s->>'ratio')::numeric into r from public.bom_versions v, jsonb_array_elements(v.subs) s
   where v.id = coalesce(o.bom_ver_id, (select id from public.bom_versions where company_id = o.company_id and item_id = o.item_id and alt = '' and status = 'active')) and s->>'of' = ln.item_id::text and s->>'item' = p_item::text;
  if r is null then raise exception 'ليست مادة بديلة معتمدة لهذا المكوّن في قائمة المكوّنات'; end if;
  select coalesce(sum(qty), 0) into iss from public.mo_issue_lines where mo_id = o.id and item_id = ln.item_id;
  if coalesce(p_qty, 0) <= 0 or p_qty > ln.qty - least(iss, ln.qty) + 0.0005 then raise exception 'الكمية بين صفر وغير المصروف من المكوّن (%)', round(ln.qty - least(iss, ln.qty), 3); end if;
  update public.mo_materials set qty = round(qty - p_qty, 4), per_unit = (qty - p_qty) / o.qty where id = ln.id;
  select id into ex from public.mo_materials where mo_id = o.id and sub_of = ln.id and item_id = p_item;
  if ex is null then
    insert into public.mo_materials(company_id, mo_id, item_id, per_unit, qty, sub_of, ratio) values (o.company_id, o.id, p_item, p_qty * r / o.qty, round(p_qty * r, 4), ln.id, r);
  else update public.mo_materials set qty = round(qty + p_qty * r, 4), per_unit = (qty + p_qty * r) / o.qty where id = ex; end if;
end $$;

-- ================= 6. issues to work in progress, returns, receipts in parts =================
create table public.mo_issues (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  mo_id uuid not null references public.production_orders(id) on delete cascade,
  kind text not null check (kind in ('issue','extra','return','backflush')),
  date date not null, reason text check (reason is null or length(reason) <= 300),
  value numeric(14,2) not null default 0, entry_id uuid references public.journal_entries(id),
  by_name text, by_user uuid default auth.uid(), at timestamptz not null default now()
);
create index mo_issues_mo on public.mo_issues(mo_id);
create index mo_issues_co on public.mo_issues(company_id);
create index mo_issues_je on public.mo_issues(entry_id);
create table public.mo_issue_lines (
  id bigint generated always as identity primary key,
  issue_id uuid not null references public.mo_issues(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  mo_id uuid not null references public.production_orders(id) on delete cascade,
  item_id uuid not null references public.items(id),
  qty numeric(14,3) not null,       -- + into the order, − back to the warehouse
  value numeric(14,2) not null,
  batch text, expiry date
);
create index mo_issue_lines_mo on public.mo_issue_lines(mo_id, item_id);
create index mo_issue_lines_iss on public.mo_issue_lines(issue_id);
create index mo_issue_lines_co on public.mo_issue_lines(company_id);
create index mo_issue_lines_item on public.mo_issue_lines(item_id);
create table public.mo_receipts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  mo_id uuid not null references public.production_orders(id) on delete cascade,
  seq int not null, date date not null,
  good_qty numeric(14,3) not null default 0 check (good_qty >= 0), scrap_qty numeric(14,3) not null default 0 check (scrap_qty >= 0), rework_qty numeric(14,3) not null default 0 check (rework_qty >= 0),
  scrap_reason text check (scrap_reason is null or length(scrap_reason) <= 200),
  final boolean not null default false,
  material numeric(14,2) not null default 0, extra_fixed numeric(14,2) not null default 0, routing numeric(14,2) not null default 0, scrap_cost numeric(14,2) not null default 0,
  main_value numeric(14,2) not null default 0, outputs jsonb not null default '[]',
  batch text, expiry date, entry_id uuid references public.journal_entries(id),
  by_name text, by_user uuid default auth.uid(), at timestamptz not null default now(),
  unique (mo_id, seq)
);
create index mo_receipts_co on public.mo_receipts(company_id, date);
create index mo_receipts_je on public.mo_receipts(entry_id);
create table public.mo_receipt_lines (
  id bigint generated always as identity primary key,
  receipt_id uuid not null references public.mo_receipts(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  mo_id uuid not null references public.production_orders(id) on delete cascade,
  item_id uuid not null references public.items(id),
  qty numeric(14,3) not null, value numeric(14,2) not null     -- what this receipt consumed out of work in progress
);
create index mo_receipt_lines_mo on public.mo_receipt_lines(mo_id, item_id);
create index mo_receipt_lines_rc on public.mo_receipt_lines(receipt_id);
create index mo_receipt_lines_co on public.mo_receipt_lines(company_id);
create index mo_receipt_lines_item on public.mo_receipt_lines(item_id);

-- per material of an order: issued (net of returns) and consumed by receipts, in quantity and value
create or replace function public.mo_wip(p_mo uuid) returns table(item_id uuid, iq numeric, iv numeric, cq numeric, cv numeric)
language sql stable security definer set search_path = public as $$
  select x.item_id, coalesce(sum(x.iq), 0), coalesce(sum(x.iv), 0), coalesce(sum(x.cq), 0), coalesce(sum(x.cv), 0) from (
    select l.item_id, l.qty iq, l.value iv, 0::numeric cq, 0::numeric cv from public.mo_issue_lines l where l.mo_id = p_mo
    union all select r.item_id, 0, 0, r.qty, r.value from public.mo_receipt_lines r where r.mo_id = p_mo) x group by x.item_id
$$;
-- take materials out of a warehouse into an order (batches nearest to expire first; expired or held never)
create or replace function public.mo_take(p_issue uuid, p_wh uuid, p_item uuid, p_qty numeric, p_date date) returns numeric
language plpgsql security definer set search_path = public as $$
declare i public.mo_issues; o public.production_orders; it public.items; s record; lft numeric := p_qty; t numeric; v numeric; tot numeric := 0;
begin
  select * into i from public.mo_issues where id = p_issue;
  select * into o from public.production_orders where id = i.mo_id;
  select * into it from public.items where id = p_item and company_id = o.company_id;
  if it.id is null or it.type <> 'stock' then raise exception 'اختر صنفا مخزنيا'; end if;
  if it.track_serial then raise exception 'الصنف «%» يتتبع أرقاما تسلسلية، ولا يُصرف للإنتاج هنا', it.name; end if;
  if it.track_expiry then
    for s in select sb.batch, sb.expiry, sb.qty - coalesce((select sum(h.qty_left) from public.stock_holds h where h.item_id = sb.item_id and h.warehouse_id = sb.warehouse_id and h.status = 'open' and h.batch is not distinct from sb.batch and h.expiry is not distinct from sb.expiry), 0) fr
               from public.stock_batches sb where sb.item_id = p_item and sb.warehouse_id = p_wh and sb.qty > 0 and (sb.expiry is null or sb.expiry >= p_date) order by sb.expiry nulls last, sb.id loop
      exit when lft <= 0.0005;
      t := least(s.fr, lft); continue when t <= 0;
      v := public.stock_cost_out(p_item, p_wh, t);
      insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, batch, expiry, note) values (o.company_id, p_item, p_wh, p_date, -t, -v, 'production', o.id, s.batch, s.expiry, 'صرف لأمر الإنتاج ' || o.no);
      insert into public.mo_issue_lines(issue_id, company_id, mo_id, item_id, qty, value, batch, expiry) values (p_issue, o.company_id, o.id, p_item, t, v, s.batch, s.expiry);
      tot := tot + v; lft := lft - t;
    end loop;
    if lft > 0.0005 then raise exception 'لا تكفي الدفعات الصالحة من «%» (ينقص %)', it.name, round(lft, 3); end if;
  else
    v := public.stock_cost_out(p_item, p_wh, p_qty);
    insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note) values (o.company_id, p_item, p_wh, p_date, -p_qty, -v, 'production', o.id, 'صرف لأمر الإنتاج ' || o.no);
    insert into public.mo_issue_lines(issue_id, company_id, mo_id, item_id, qty, value) values (p_issue, o.company_id, o.id, p_item, p_qty, v);
    tot := v;
  end if;
  return tot;
end $$;
-- materials back from the order to the warehouse, at what they cost in the order, into the batches they left
create or replace function public.mo_put_back(p_issue uuid, p_wh uuid, p_item uuid, p_qty numeric, p_date date) returns numeric
language plpgsql security definer set search_path = public as $$
declare i public.mo_issues; o public.production_orders; w record; s record; lft numeric := p_qty; t numeric; v numeric; tot numeric := 0; rq numeric := 0; it public.items;
begin
  select * into i from public.mo_issues where id = p_issue;
  select * into o from public.production_orders where id = i.mo_id;
  select * into it from public.items where id = p_item;
  select * into w from public.mo_wip(o.id) x where x.item_id = p_item;
  if w.item_id is null or p_qty > w.iq - w.cq + 0.0005 then raise exception 'المرتجع من «%» أكبر من المصروف للأمر غير المستهلك (%)', it.name, round(greatest(coalesce(w.iq - w.cq, 0), 0), 3); end if;
  for s in select l.batch, l.expiry, sum(l.qty) q from public.mo_issue_lines l where l.mo_id = o.id and l.item_id = p_item group by l.batch, l.expiry having sum(l.qty) > 0 order by max(l.id) desc loop
    exit when lft <= 0.0005;
    t := case when it.track_expiry then least(s.q, lft) else lft end;
    v := case when abs(rq + t - (w.iq - w.cq)) <= 0.0005 then w.iv - w.cv - tot else round((w.iv - w.cv) * t / (w.iq - w.cq), 2) end;
    insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, batch, expiry, note) values (o.company_id, p_item, p_wh, p_date, t, v, 'production', o.id, s.batch, s.expiry, 'مرتجع مواد من أمر الإنتاج ' || o.no);
    insert into public.mo_issue_lines(issue_id, company_id, mo_id, item_id, qty, value, batch, expiry) values (p_issue, o.company_id, o.id, p_item, -t, -v, s.batch, s.expiry);
    tot := tot + v; lft := lft - t; rq := rq + t;
  end loop;
  if lft > 0.0005 then raise exception 'تعذّر إرجاع كامل الكمية إلى دفعاتها'; end if;
  return tot;
end $$;
-- the entry of one issue: Dr 1310 / Cr 1300 (a return the other way)
create or replace function public.mo_issue_post(p_issue uuid) returns void
language plpgsql security definer set search_path = public as $$
declare i public.mo_issues; o public.production_orders; v numeric; eid uuid; ttl text;
begin
  select * into i from public.mo_issues where id = p_issue;
  select * into o from public.production_orders where id = i.mo_id;
  select coalesce(sum(value), 0) into v from public.mo_issue_lines where issue_id = i.id;
  if v <> 0 then
    perform public.mfg_accounts(o.company_id);
    ttl := case i.kind when 'return' then 'مرتجع مواد من الإنتاج' when 'extra' then 'صرف إضافي للإنتاج' when 'backflush' then 'صرف مواد مع الاستلام' else 'صرف مواد للإنتاج' end || ' — أمر ' || o.no;
    eid := public.post_journal(o.company_id, i.date, ttl, 'production', o.id,
      case when v > 0 then jsonb_build_array(jsonb_build_object('a', '1310', 'd', v), jsonb_build_object('a', '1300', 'c', v))
           else jsonb_build_array(jsonb_build_object('a', '1300', 'd', -v), jsonb_build_object('a', '1310', 'c', -v)) end);
  end if;
  update public.mo_issues set value = v, entry_id = eid where id = i.id;
end $$;
-- p_kind: issue (within the plan), extra (above it or another material, with a reason), return (back to the materials warehouse)
-- p_lines = [{item, qty}]
create or replace function public.mo_issue(p_mo uuid, p_kind text, p_lines jsonb, p_date date default null, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare o public.production_orders; d date := coalesce(p_date, public.riyadh_today()); iss uuid; l jsonb; q numeric; it uuid; pl numeric; w record; sw uuid; v numeric := 0; n int := 0;
begin
  select * into o from public.production_orders where id = p_mo;
  if not found or not coalesce(public.fin_can(o.company_id, 'stock'), false) or not coalesce(public.wh_ok(o.warehouse_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.require_fin(o.company_id, 'stock');
  sw := coalesce(o.src_wh_id, o.warehouse_id);
  if not coalesce(public.wh_ok(sw), false) then raise exception 'مستودع الخامات خارج فروعك' using errcode = '42501'; end if;
  perform public.stock_lock(o.company_id);
  select * into o from public.production_orders where id = p_mo for update;
  if o.status = 'planned' then raise exception 'أكّد الأمر قبل صرف المواد'; end if;
  if o.status not in ('open','in_progress') then raise exception 'أمر الإنتاج ليس مفتوحا'; end if;
  if p_kind not in ('issue','extra','return') then raise exception 'نوع الحركة غير صحيح'; end if;
  if d > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if p_kind in ('extra','return') and length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  perform pg_advisory_xact_lock(hashtext('stock:' || sw::text));
  perform public.mo_mat_build(o.id);
  insert into public.mo_issues(company_id, mo_id, kind, date, reason, by_name) values (o.company_id, o.id, p_kind, d, nullif(left(btrim(coalesce(p_reason, '')), 300), ''), public.signer_name(o.company_id)) returning id into iss;
  for l in select * from jsonb_array_elements(coalesce(p_lines, '[]')) loop
    q := round(coalesce(nullif(l->>'qty', '')::numeric, 0), 3); continue when q <= 0;
    it := (l->>'item')::uuid;
    if p_kind = 'return' then perform public.mo_put_back(iss, sw, it, q, d);
    else
      select coalesce(sum(m.qty), 0) into pl from public.mo_materials m where m.mo_id = o.id and m.item_id = it;
      if p_kind = 'issue' then
        if pl = 0 then raise exception 'المادة ليست من مواد الأمر: اصرفها صرفا إضافيا بسبب'; end if;
        select * into w from public.mo_wip(o.id) x where x.item_id = it;
        if coalesce(w.iq, 0) + q > pl + 0.0005 then raise exception 'يتجاوز المخطط للأمر (المتبقي %): اصرف الزيادة صرفا إضافيا بسبب', round(greatest(pl - coalesce(w.iq, 0), 0), 3); end if;
      end if;
      perform public.mo_take(iss, sw, it, q, d);
    end if;
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'أدخل كمية لمادة واحدة على الأقل'; end if;
  perform public.mo_issue_post(iss);
  select value into v from public.mo_issues where id = iss;
  update public.production_orders set wip = true, status = 'in_progress', started_at = coalesce(started_at, now()) where id = o.id;
  return jsonb_build_object('issue', iss, 'value', v);
end $$;

-- a receipt: good units into the finished goods warehouse, scrap and rework counted. Missing materials for the quantity made are
-- issued with it (backflush); the materials it consumes leave work in progress at their cost there. The last receipt (final)
-- consumes all that is left. p = {good, scrap, rework, reason, date, final, batch, expiry, outputs:{item: qty}}
create or replace function public.mo_receive(p_mo uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare o public.production_orders; it public.items; st public.mfg_settings; b public.boms; d date := coalesce(nullif(p->>'date', '')::date, public.riyadh_today());
  g numeric := round(coalesce(nullif(p->>'good', '')::numeric, 0), 3); sc numeric := round(coalesce(nullif(p->>'scrap', '')::numeric, 0), 3); rw numeric := round(coalesce(nullif(p->>'rework', '')::numeric, 0), 3);
  fin boolean := coalesce((p->>'final')::boolean, false); sw uuid; cum numeric; m record; w record; sh numeric; iss uuid; rid uuid; take numeric; val numeric;
  mat numeric := 0; fx numeric := 0; rt numeric := 0; tot numeric; scost numeric := 0; gv numeric; byv numeric := 0; cov numeric := 0; mainv numeric; ox jsonb; oq numeric; ov numeric; outs jsonb := '[]';
  eid uuid; ls jsonb := '[]'; bt text; bx date; miss text; oit public.items; seqn int; prior_fx numeric; prior_rt numeric; absorb_only boolean; xq numeric;
begin
  select * into o from public.production_orders where id = p_mo;
  if not found or not coalesce(public.fin_can(o.company_id, 'stock'), false) or not coalesce(public.wh_ok(o.warehouse_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.require_fin(o.company_id, 'stock');
  sw := coalesce(o.src_wh_id, o.warehouse_id);
  if not coalesce(public.wh_ok(sw), false) then raise exception 'مستودع الخامات خارج فروعك' using errcode = '42501'; end if;
  perform public.stock_lock(o.company_id);
  select * into o from public.production_orders where id = p_mo for update;
  if o.status = 'planned' then raise exception 'أكّد الأمر أولا'; end if;
  if o.status not in ('open','in_progress') then raise exception 'أمر الإنتاج ليس مفتوحا'; end if;
  if d > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if g < 0 or sc < 0 or rw < 0 then raise exception 'الكميات لا تكون سالبة'; end if;
  if g + sc + rw <= 0 and not fin then raise exception 'أدخل الكمية السليمة أو الهالك'; end if;
  if sc > 0 and length(btrim(coalesce(p->>'reason', ''))) < 3 then raise exception 'اكتب سبب الهالك'; end if;
  perform pg_advisory_xact_lock(hashtext('stock:' || sw::text));
  if sw <> o.warehouse_id then perform pg_advisory_xact_lock(hashtext('stock:' || o.warehouse_id::text)); end if;
  st := public.mfg_cfg(o.company_id);
  select * into it from public.items where id = o.item_id;
  select * into b from public.boms where company_id = o.company_id and item_id = o.item_id;
  if g > 0 then
    -- check points inside the routing, as the one-step finish
    select string_agg(x.name, '، ' order by x.seq) into miss from public.routing_steps x where x.bom_id = b.id and x.qc_template_id is not null
       and coalesce((select q.status from public.qc_inspections q where q.ref_id = o.id and q.step_id = x.id order by q.created_at desc, q.no desc limit 1), 'none') not in ('pass','partial');
    if miss is not null then raise exception 'نقاط فحص لم تُجتز: %', miss; end if;
    if it.track_expiry then
      bt := left(coalesce(nullif(btrim(coalesce(p->>'batch', '')), ''), o.batch, o.no), 60); bx := coalesce(nullif(p->>'expiry', '')::date, o.expiry, case when it.shelf_days is not null then d + it.shelf_days end);
      if bx is null then raise exception 'أدخل تاريخ صلاحية المنتج، أو مدة صلاحيته في بطاقة الصنف'; end if;
      if bx <= d then raise exception 'تاريخ الانتهاء بعد تاريخ الإنتاج'; end if;
    else bt := left(coalesce(nullif(btrim(coalesce(p->>'batch', '')), ''), o.batch), 60); end if;
  end if;
  perform public.mo_mat_build(o.id);
  select * into o from public.production_orders where id = p_mo;
  cum := o.qty_done + o.scrap_done + g + sc;
  -- scrap with nothing good, booked in the good units: nothing leaves work in progress now, the next receipt carries it
  absorb_only := not fin and g = 0 and st.scrap_acct = 'absorb';
  -- 1. backflush: what the quantity made so far needs and was not issued
  if not absorb_only then
    for m in select mm.item_id, sum(mm.per_unit) pu from public.mo_materials mm where mm.mo_id = o.id group by 1 loop
      select * into w from public.mo_wip(o.id) x where x.item_id = m.item_id;
      -- an extra issue (net of returns) is a loss on top of the bill, it does not cover the bill's quantity
      select greatest(coalesce(sum(l.qty) filter (where i.kind = 'extra'), 0) + coalesce(sum(l.qty) filter (where i.kind = 'return'), 0), 0) into xq
        from public.mo_issue_lines l join public.mo_issues i on i.id = l.issue_id where l.mo_id = o.id and l.item_id = m.item_id;
      sh := round(m.pu * cum, 3) - (coalesce(w.iq, 0) - xq);
      if sh > 0.0005 then
        if iss is null then insert into public.mo_issues(company_id, mo_id, kind, date, by_name) values (o.company_id, o.id, 'backflush', d, public.signer_name(o.company_id)) returning id into iss; end if;
        perform public.mo_take(iss, sw, m.item_id, sh, d);
      end if;
    end loop;
    if iss is not null then perform public.mo_issue_post(iss); end if;
  end if;
  -- 2. consumption out of work in progress
  select coalesce(max(seq), 0) + 1, coalesce(sum(extra_fixed), 0), coalesce(sum(routing), 0) into seqn, prior_fx, prior_rt from public.mo_receipts where mo_id = o.id;
  insert into public.mo_receipts(company_id, mo_id, seq, date, good_qty, scrap_qty, rework_qty, scrap_reason, final, by_name)
  values (o.company_id, o.id, seqn, d, g, sc, rw, nullif(left(btrim(coalesce(p->>'reason', '')), 200), ''), fin, public.signer_name(o.company_id)) returning id into rid;
  if not absorb_only then
    for w in select x.*, coalesce((select sum(mm.per_unit) from public.mo_materials mm where mm.mo_id = o.id and mm.item_id = x.item_id), 0) pu from public.mo_wip(o.id) x loop
      continue when w.iq - w.cq <= 0.0005 and not (fin and abs(w.iv - w.cv) >= 0.01);
      take := case when fin then w.iq - w.cq else least(greatest(round(w.pu * cum, 3) - w.cq, 0), w.iq - w.cq) end;
      continue when take <= 0.0005 and not fin;
      val := case when abs(take - (w.iq - w.cq)) <= 0.0005 then w.iv - w.cv else round((w.iv - w.cv) * take / (w.iq - w.cq), 2) end;
      insert into public.mo_receipt_lines(receipt_id, company_id, mo_id, item_id, qty, value) values (rid, o.company_id, o.id, w.item_id, take, val);
      mat := mat + val;
    end loop;
    -- 3. conversion: the bill's extra cost and the routing, up to the quantity made so far
    fx := greatest(round(coalesce(o.unit_extra, 0) * cum, 2) - prior_fx, 0);
    if b.cost_src = 'planned' then rt := greatest(round(public.mo_routing_cost(o.id, 'planned') * cum / o.qty, 2) - prior_rt, 0);
    elsif b.cost_src = 'actual' then rt := greatest(public.mo_routing_cost(o.id, 'actual') - prior_rt, 0); end if;
  end if;
  tot := mat + fx + rt;
  -- 4. scrap: in the good units (absorb) or to 5195; with no good unit everything goes to 5195
  if g = 0 then scost := tot;
  elsif st.scrap_acct = 'expense' and sc > 0 then scost := round(tot * sc / (g + sc), 2); end if;
  gv := tot - scost;
  -- 5. by-products at their value per unit (off the cost), co-products by their share, the main item the rest
  if g > 0 then
    for ox in select x from jsonb_array_elements(o.outputs) x loop
      oq := round(coalesce(nullif(p->'outputs'->>(ox->>'item'), '')::numeric, (ox->>'pu')::numeric * g), 3);
      continue when oq <= 0;
      if ox->>'kind' = 'by' then ov := round(oq * coalesce((ox->>'value')::numeric, public.stock_unit_cost((ox->>'item')::uuid, o.warehouse_id)), 2); byv := byv + ov;
        outs := outs || jsonb_build_array(jsonb_build_object('item', ox->>'item', 'kind', 'by', 'qty', oq, 'value', ov)); end if;
    end loop;
    if byv > gv then raise exception 'قيمة النواتج الثانوية (%) أكبر من تكلفة الإنتاج (%)', byv, gv; end if;
    for ox in select x from jsonb_array_elements(o.outputs) x where x->>'kind' = 'co' loop
      oq := round(coalesce(nullif(p->'outputs'->>(ox->>'item'), '')::numeric, (ox->>'pu')::numeric * g), 3);
      continue when oq <= 0;
      ov := round((gv - byv) * (ox->>'share')::numeric / 100, 2); cov := cov + ov;
      outs := outs || jsonb_build_array(jsonb_build_object('item', ox->>'item', 'kind', 'co', 'qty', oq, 'value', ov));
    end loop;
    mainv := gv - byv - cov;
    insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, batch, expiry, note)
    values (o.company_id, o.item_id, o.warehouse_id, d, g, mainv, 'production', o.id, bt, bx, 'إنتاج — أمر ' || o.no || case when fin then '' else ' (دفعة ' || seqn || ')' end);
    for ox in select x from jsonb_array_elements(outs) x loop
      select * into oit from public.items where id = (ox->>'item')::uuid;
      insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, batch, expiry, note)
      values (o.company_id, oit.id, o.warehouse_id, d, (ox->>'qty')::numeric, (ox->>'value')::numeric, 'production', o.id,
              case when oit.track_expiry then coalesce(bt, o.no) end, case when oit.track_expiry then coalesce(case when oit.shelf_days is not null then d + oit.shelf_days end, bx) end,
              case when ox->>'kind' = 'by' then 'ناتج ثانوي — أمر ' else 'ناتج مشترك — أمر ' end || o.no);
    end loop;
  else mainv := 0; end if;
  -- 6. the entry: Dr 1300 what went into stock, Dr 5195 scrap / Cr 1310 materials, Cr 5190 conversion
  if tot <> 0 then
    perform public.mfg_accounts(o.company_id);
    if gv <> 0 then ls := ls || jsonb_build_array(jsonb_build_object('a', '1300', 'd', gv)); end if;
    if scost <> 0 then ls := ls || jsonb_build_array(jsonb_build_object('a', '5195', 'd', scost)); end if;
    if mat <> 0 then ls := ls || jsonb_build_array(jsonb_build_object('a', '1310', 'c', mat)); end if;
    if fx + rt <> 0 then ls := ls || jsonb_build_array(jsonb_build_object('a', '5190', 'c', fx + rt)); end if;
    eid := public.post_journal(o.company_id, d, 'استلام إنتاج — أمر ' || o.no || ' — ' || it.name, 'production', o.id, ls);
  end if;
  update public.mo_receipts set material = mat, extra_fixed = fx, routing = rt, scrap_cost = scost, main_value = mainv, outputs = outs, batch = bt, expiry = bx, entry_id = eid where id = rid;
  update public.production_orders set qty_done = qty_done + g, scrap_done = scrap_done + sc, rework_qty = rework_qty + rw,
    material_cost = coalesce(material_cost, 0) + mat, extra_cost = coalesce(extra_cost, 0) + fx + rt, labor_cost = coalesce(labor_cost, 0) + rt, total_cost = coalesce(total_cost, 0) + tot,
    status = case when fin then 'done' else 'in_progress' end, done_on = case when fin then d else done_on end, started_at = coalesce(started_at, now()),
    batch = coalesce(bt, batch), expiry = coalesce(bx, expiry), wip = true where id = o.id;
  return jsonb_build_object('receipt', rid, 'seq', seqn, 'material', mat, 'extra', fx, 'routing', rt, 'total', tot, 'scrap_cost', scost, 'main', mainv, 'outputs', outs,
    'unit_cost', case when g > 0 then round(mainv / g, 4) end, 'final', fin);
end $$;

-- ================= 7. reports: the order's execution, work in progress, variance =================
create or replace function public.mo_exec_view(p_mo uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o public.production_orders; it public.items;
begin
  select * into o from public.production_orders where id = p_mo;
  if not found or not (coalesce(public.fin_can(o.company_id, 'stock'), false) or coalesce(public.fin_can(o.company_id, 'purch'), false)) or not (o.warehouse_id is null or coalesce(public.wh_ok(o.warehouse_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into it from public.items where id = o.item_id;
  return jsonb_build_object('order', to_jsonb(o) - 'created_by', 'item', jsonb_build_object('id', it.id, 'code', it.code, 'name', it.name, 'unit', it.unit, 'track_expiry', it.track_expiry, 'shelf_days', it.shelf_days),
    'wh', (select name from public.warehouses where id = o.warehouse_id), 'src_wh', (select name from public.warehouses where id = coalesce(o.src_wh_id, o.warehouse_id)),
    'so', (select jsonb_build_object('id', so.id, 'no', so.no, 'customer', p.name) from public.sales_orders so left join public.parties p on p.id = so.party_id where so.id = o.sales_order_id),
    'ver', (select jsonb_build_object('ver', v.ver, 'alt', v.alt, 'name', v.name, 'from', v.valid_from, 'subs', v.subs) from public.bom_versions v where v.id = o.bom_ver_id),
    'materials', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'item', m.item_id, 'code', i.code, 'name', i.name, 'unit', i.unit, 'planned', m.qty, 'per_unit', m.per_unit, 'sub_of', m.sub_of, 'ratio', m.ratio,
        'issued', coalesce((select sum(l.qty) from public.mo_issue_lines l where l.mo_id = o.id and l.item_id = m.item_id), 0)) order by coalesce(m.sub_of, m.id), m.id)
       from public.mo_materials m join public.items i on i.id = m.item_id where m.mo_id = o.id), '[]'),
    'wip', coalesce((select jsonb_agg(jsonb_build_object('item', w.item_id, 'name', i.name, 'unit', i.unit, 'issued', w.iq, 'issued_value', w.iv, 'used', w.cq, 'used_value', w.cv, 'qty', w.iq - w.cq, 'value', w.iv - w.cv) order by i.name)
       from public.mo_wip(o.id) w join public.items i on i.id = w.item_id), '[]'),
    'issues', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'kind', x.kind, 'date', x.date, 'reason', x.reason, 'value', x.value, 'by', x.by_name,
        'lines', (select jsonb_agg(jsonb_build_object('name', i.name, 'qty', l.qty, 'value', l.value, 'batch', l.batch, 'expiry', l.expiry) order by l.id) from public.mo_issue_lines l join public.items i on i.id = l.item_id where l.issue_id = x.id)) order by x.at)
       from public.mo_issues x where x.mo_id = o.id), '[]'),
    'receipts', coalesce((select jsonb_agg(to_jsonb(r) - 'company_id' - 'by_user' order by r.seq) from public.mo_receipts r where r.mo_id = o.id), '[]'),
    'floor', coalesce((select jsonb_build_object('good', sum(f.good), 'scrap', sum(f.scrap)) from public.floor_sessions f where f.mo_id = o.id and f.status = 'done'), '{}'),
    'outputs_items', coalesce((select jsonb_agg(jsonb_build_object('item', i.id, 'name', i.name, 'unit', i.unit, 'kind', x->>'kind', 'pu', x->'pu')) from jsonb_array_elements(o.outputs) x join public.items i on i.id = (x->>'item')::uuid), '[]'));
end $$;
-- every order with materials still in work in progress (branches of the caller), and the ledger's 1310 for a user who sees all branches
create or replace function public.wip_report(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare allb boolean := coalesce(cardinality(public.branch_scope(p_company)), 0) = 0;
begin
  if not (coalesce(public.fin_can(p_company, 'stock'), false) or coalesce(public.fin_can(p_company, 'reports'), false) or coalesce(public.fin_can(p_company, 'je'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('all_branches', allb,
    'ledger', case when allb then (select coalesce(sum(l.debit - l.credit), 0) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where e.company_id = p_company and l.account_code = '1310') end,
    'rows', coalesce((select jsonb_agg(r order by r->>'no') from (
      select jsonb_build_object('mo', o.id, 'no', o.no, 'status', o.status, 'item', i.name, 'qty', o.qty, 'done', o.qty_done, 'scrap', o.scrap_done, 'issued', sum(w.iv), 'used', sum(w.cv), 'wip', sum(w.iv) - sum(w.cv)) r
        from public.production_orders o join public.items i on i.id = o.item_id cross join lateral public.mo_wip(o.id) w
       where o.company_id = p_company and o.wip and (o.warehouse_id is null or coalesce(public.wh_ok(o.warehouse_id), false))
       group by o.id, o.no, o.status, i.name, o.qty, o.qty_done, o.scrap_done having abs(sum(w.iv) - sum(w.cv)) >= 0.01) x), '[]'));
end $$;
-- per material: the bill for what was made (good + scrap) against what was really used (issued less returned)
create or replace function public.mo_variance(p_mo uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o public.production_orders; made numeric;
begin
  select * into o from public.production_orders where id = p_mo;
  if not found or not (coalesce(public.fin_can(o.company_id, 'stock'), false) or coalesce(public.fin_can(o.company_id, 'purch'), false)) or not (o.warehouse_id is null or coalesce(public.wh_ok(o.warehouse_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  made := case when o.wip then o.qty_done + o.scrap_done else case when o.status in ('done','closed') then o.qty else 0 end end;
  return jsonb_build_object('made', made, 'good', case when o.wip then o.qty_done else made end, 'scrap', o.scrap_done, 'rework', o.rework_qty,
    'yield', case when made > 0 then round(100 * (case when o.wip then o.qty_done else made end) / made, 1) end,
    'rows', coalesce((
     with pl as (select m.item_id, sum(m.per_unit) pu from public.mo_materials m where m.mo_id = o.id group by 1),
     ac as (select l.item_id, sum(l.qty) q, sum(l.value) v from public.mo_issue_lines l where l.mo_id = o.id group by 1
            union all select sm.item_id, -sum(sm.qty), -sum(sm.value) from public.stock_moves sm where sm.source = 'production' and sm.source_id = o.id and not o.wip and sm.qty < 0 group by 1),
     ag as (select item_id, sum(q) q, sum(v) v from ac group by 1),
     k as (select item_id from pl union select item_id from ag)
     select jsonb_agg(jsonb_build_object('item', k.item_id, 'code', i.code, 'name', i.name, 'unit', i.unit, 'std', round(coalesce(pl.pu, 0) * made, 3), 'actual', round(coalesce(ag.q, 0), 3),
        'diff', round(coalesce(ag.q, 0) - coalesce(pl.pu, 0) * made, 3), 'pct', case when coalesce(pl.pu, 0) * made > 0 then round(100 * (coalesce(ag.q, 0) - pl.pu * made) / (pl.pu * made), 1) end,
        'value', case when coalesce(ag.q, 0) <> 0 then round(ag.v / ag.q * (coalesce(ag.q, 0) - coalesce(pl.pu, 0) * made), 2) else round(-coalesce(pl.pu, 0) * made * public.stock_unit_cost(k.item_id, coalesce(o.src_wh_id, o.warehouse_id)), 2) end) order by i.name)
       from k join public.items i on i.id = k.item_id left join pl on pl.item_id = k.item_id left join ag on ag.item_id = k.item_id), '[]'));
end $$;
-- finished orders of a period: material variance in value, scrap and yield (branches of the caller)
create or replace function public.mfg_variance(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not (coalesce(public.fin_can(p_company, 'stock'), false) or coalesce(public.fin_can(p_company, 'reports'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_to < p_from or p_to - p_from > 400 then raise exception 'الفترة حتى 400 يوم'; end if;
  return coalesce((select jsonb_agg(x order by x->>'done_on', x->>'no') from (
    select jsonb_build_object('mo', o.id, 'no', o.no, 'item', i.name, 'done_on', o.done_on, 'qty', o.qty, 'good', case when o.wip then o.qty_done else o.qty end, 'scrap', o.scrap_done, 'rework', o.rework_qty,
      'cost', o.total_cost, 'var', (select sum((r->>'value')::numeric) from jsonb_array_elements(public.mo_variance(o.id)->'rows') r),
      'yield', case when o.wip and o.qty_done + o.scrap_done > 0 then round(100 * o.qty_done / (o.qty_done + o.scrap_done), 1) else 100 end) x
      from public.production_orders o join public.items i on i.id = o.item_id
     where o.company_id = p_company and o.status in ('done','closed') and o.done_on between p_from and p_to and (o.warehouse_id is null or coalesce(public.wh_ok(o.warehouse_id), false))) y), '[]');
end $$;

-- ================= 8. sales order → production =================
-- the made items of a sales order: open quantity, what production orders already cover, and the orders
create or replace function public.so_mfg_list(p_order uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare so public.sales_orders;
begin
  select * into so from public.sales_orders where id = p_order and kind = 'order';
  if not found or not (coalesce(public.fin_can(so.company_id, 'stock'), false) or coalesce(public.fin_can(so.company_id, 'sales'), false)) or not (so.branch_id is null or coalesce(public.branch_ok(so.company_id, so.branch_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('lines', coalesce((select jsonb_agg(jsonb_build_object('line', l.id, 'item', i.id, 'name', i.name, 'unit', i.unit, 'open', l.qty - l.delivered,
        'covered', coalesce((select sum(case when p.status in ('done','closed') then greatest(p.qty_done, case when p.wip then 0 else p.qty end) else p.qty end) from public.production_orders p where p.so_line_id = l.id and p.status <> 'cancelled'), 0),
        'free', public.wh_qty(i.id, coalesce(so.warehouse_id, public.wh_default(so.company_id)))) order by l.id)
      from public.sales_order_lines l join public.items i on i.id = l.item_id where l.order_id = so.id and exists(select 1 from public.boms b where b.company_id = so.company_id and b.item_id = l.item_id)), '[]'),
    'orders', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'no', p.no, 'item', i.name, 'qty', p.qty, 'done', p.qty_done, 'status', p.status, 'date', p.planned_date) order by p.no)
      from public.production_orders p join public.items i on i.id = p.item_id where p.sales_order_id = so.id), '[]'));
end $$;
-- production orders for lines of a sales order: p_lines = [{line, qty, date}]
create or replace function public.so_make(p_order uuid, p_lines jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare so public.sales_orders; l jsonb; sl public.sales_order_lines; n int := 0;
begin
  select * into so from public.sales_orders where id = p_order and kind = 'order';
  if not found or not coalesce(public.fin_can(so.company_id, 'stock'), false) or not (so.branch_id is null or coalesce(public.branch_ok(so.company_id, so.branch_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if so.status <> 'open' then raise exception 'أمر البيع ليس مفتوحا'; end if;
  for l in select * from jsonb_array_elements(coalesce(p_lines, '[]')) loop
    continue when coalesce(nullif(l->>'qty', '')::numeric, 0) <= 0;
    select * into sl from public.sales_order_lines where id = (l->>'line')::bigint and order_id = so.id;
    if not found then raise exception 'بند غير موجود في أمر البيع'; end if;
    perform public.mo_save(so.company_id, jsonb_build_object('item', sl.item_id, 'qty', (l->>'qty')::numeric, 'date', coalesce(nullif(l->>'date', ''), public.riyadh_today()::text), 'so_line', sl.id,
      'note', 'لأمر البيع ' || so.no));
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'أدخل كمية لبند واحد على الأقل'; end if;
  return n;
end $$;

-- ================= 9. shop floor =================
alter table public.work_centers add column if not exists operators uuid[] not null default '{}';
create table public.floor_sessions (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  mo_id uuid not null references public.production_orders(id) on delete cascade,
  step_id uuid not null references public.routing_steps(id) on delete cascade,
  work_center_id uuid not null references public.work_centers(id) on delete cascade,
  employee_id uuid references public.employees(id) on delete set null,
  status text not null default 'running' check (status in ('running','paused','done')),
  started_at timestamptz not null default now(), paused_at timestamptz, paused_sec int not null default 0, ended_at timestamptz,
  good numeric(14,3) check (good is null or good >= 0), scrap numeric(14,3) check (scrap is null or scrap >= 0),
  note text check (note is null or length(note) <= 200), log_id bigint references public.mo_op_logs(id) on delete set null,
  by_user uuid default auth.uid()
);
create index floor_sessions_mo on public.floor_sessions(mo_id);
create index floor_sessions_co on public.floor_sessions(company_id, status);
create index floor_sessions_emp on public.floor_sessions(employee_id, status);
create index floor_sessions_step on public.floor_sessions(step_id);
create index floor_sessions_wc on public.floor_sessions(work_center_id);
create index floor_sessions_log on public.floor_sessions(log_id);

create or replace function public.wc_operators_set(p_wc uuid, p_emps uuid[]) returns void
language plpgsql security definer set search_path = public as $$
declare w public.work_centers;
begin
  select * into w from public.work_centers where id = p_wc;
  if not found or not coalesce(public.fin_can(w.company_id, 'stock'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if exists(select 1 from unnest(coalesce(p_emps, '{}')) u where not exists(select 1 from public.employees e where e.id = u and e.company_id = w.company_id and e.end_date is null)) then raise exception 'الموظف ليس على رأس العمل في المنشأة'; end if;
  update public.work_centers set operators = coalesce((select array_agg(distinct u) from unnest(p_emps) u), '{}') where id = p_wc;
end $$;
-- the stock team sees every centre; an employee only the centres he or she operates
create or replace function public.floor_can(p_wc uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select coalesce(public.fin_can(w.company_id, 'stock'), false) or coalesce(public.my_employee(w.company_id) = any(w.operators), false) from public.work_centers w where w.id = p_wc and w.active), false)
$$;
create or replace function public.floor_board(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); stk boolean := coalesce(public.fin_can(p_company, 'stock'), false);
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('me', me, 'stock', stk, 'centers', coalesce((select jsonb_agg(jsonb_build_object('id', w.id, 'code', w.code, 'name', w.name,
      'orders', coalesce((select jsonb_agg(jsonb_build_object('mo', o.id, 'no', o.no, 'status', o.status, 'item', i.name, 'unit', i.unit, 'qty', o.qty, 'done', o.qty_done, 'date', o.planned_date,
          'step', s.id, 'seq', s.seq, 'step_name', s.name, 'planned_min', round(s.minutes * o.qty / b.output_qty, 1),
          'actual_min', (select coalesce(sum(l.minutes), 0) from public.mo_op_logs l where l.mo_id = o.id and l.step_id = s.id and l.voided_at is null),
          'good', (select coalesce(sum(f.good), 0) from public.floor_sessions f where f.mo_id = o.id and f.step_id = s.id and f.status = 'done'),
          'scrap', (select coalesce(sum(f.scrap), 0) from public.floor_sessions f where f.mo_id = o.id and f.step_id = s.id and f.status = 'done'),
          'running', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'emp', e.full_name, 'mine', f.employee_id = me, 'status', f.status, 'since', f.started_at, 'paused_at', f.paused_at, 'paused_sec', f.paused_sec)), '[]')
                        from public.floor_sessions f left join public.employees e on e.id = f.employee_id where f.mo_id = o.id and f.step_id = s.id and f.status <> 'done')) order by o.planned_date, o.no, s.seq)
         from public.production_orders o join public.boms b on b.company_id = o.company_id and b.item_id = o.item_id join public.routing_steps s on s.bom_id = b.id and s.work_center_id = w.id join public.items i on i.id = o.item_id
        where o.company_id = p_company and o.status in ('open','in_progress') and coalesce(public.wh_ok(o.warehouse_id), false)), '[]')) order by w.code)
    from public.work_centers w where w.company_id = p_company and w.active and (stk or coalesce(me = any(w.operators), false))), '[]'));
end $$;
-- the time of a step written to its log (as mo_op_log, without its permission test: the worker of the centre may log)
create or replace function public.mo_op_add(p_mo uuid, p_step uuid, p_minutes numeric, p_emp uuid, p_date date, p_note text) returns bigint
language plpgsql security definer set search_path = public as $$
declare o public.production_orders; b public.boms; w public.work_centers; lid bigint; tot numeric; basis text;
begin
  select * into o from public.production_orders where id = p_mo;
  select * into b from public.boms where company_id = o.company_id and item_id = o.item_id;
  select w1.* into w from public.routing_steps s join public.work_centers w1 on w1.id = s.work_center_id where s.id = p_step and s.bom_id = b.id;
  if not found then raise exception 'المرحلة ليست من مسار هذا الصنف'; end if;
  basis := (public.supply_cfg(o.company_id)).labor_basis;
  if p_emp is not null then
    select coalesce(sum(minutes), 0) into tot from public.mo_op_logs where employee_id = p_emp and worked_on = p_date and voided_at is null;
    if tot + p_minutes > 1440 then raise exception 'مجموع دقائق الموظف في هذا اليوم يتجاوز 1440'; end if;
  end if;
  insert into public.mo_op_logs(company_id, mo_id, step_id, minutes, note, employee_id, worked_on, by_name) values (o.company_id, o.id, p_step, p_minutes, nullif(left(btrim(coalesce(p_note, '')), 200), ''), p_emp, p_date, public.signer_name(o.company_id)) returning id into lid;
  insert into public.mo_op_costs(log_id, company_id, center_rate, labor_rate) values (lid, o.company_id, w.cost_per_hour, case when basis = 'wage' and p_emp is not null then public.emp_hour_cost(p_emp, p_date) else 0 end);
  return lid;
end $$;
create or replace function public.floor_start(p_mo uuid, p_step uuid, p_emp uuid default null) returns bigint
language plpgsql security definer set search_path = public as $$
declare o public.production_orders; s public.routing_steps; emp uuid; sid bigint;
begin
  select * into o from public.production_orders where id = p_mo for update;
  if not found then raise exception 'أمر الإنتاج غير موجود'; end if;
  select s1.* into s from public.routing_steps s1 join public.boms b on b.id = s1.bom_id where s1.id = p_step and b.company_id = o.company_id and b.item_id = o.item_id;
  if s.id is null or not coalesce(public.floor_can(s.work_center_id), false) or not coalesce(public.wh_ok(o.warehouse_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.status not in ('open','in_progress') then raise exception 'الأمر ليس قيد التنفيذ'; end if;
  emp := case when p_emp is not null and coalesce(public.fin_can(o.company_id, 'stock'), false) then p_emp else public.my_employee(o.company_id) end;
  if emp is null then raise exception 'سجّل الوقت باسم موظف'; end if;
  if not exists(select 1 from public.employees where id = emp and company_id = o.company_id and end_date is null) then raise exception 'الموظف ليس على رأس العمل'; end if;
  if exists(select 1 from public.floor_sessions where employee_id = emp and status <> 'done') then raise exception 'للموظف عمل جارٍ: أوقفه أولا'; end if;
  insert into public.floor_sessions(company_id, mo_id, step_id, work_center_id, employee_id) values (o.company_id, o.id, s.id, s.work_center_id, emp) returning id into sid;
  if o.status = 'open' then update public.production_orders set status = 'in_progress', started_at = coalesce(started_at, now()) where id = o.id; end if;
  return sid;
end $$;
create or replace function public.floor_pause(p_id bigint, p_resume boolean default false) returns void
language plpgsql security definer set search_path = public as $$
declare f public.floor_sessions;
begin
  select * into f from public.floor_sessions where id = p_id for update;
  if not found or not coalesce(public.floor_can(f.work_center_id), false) or not (coalesce(f.employee_id = public.my_employee(f.company_id), false) or coalesce(public.fin_can(f.company_id, 'stock'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not p_resume then
    if f.status <> 'running' then raise exception 'العمل ليس جاريا'; end if;
    update public.floor_sessions set status = 'paused', paused_at = now() where id = f.id;
  else
    if f.status <> 'paused' then raise exception 'العمل ليس موقوفا مؤقتا'; end if;
    update public.floor_sessions set status = 'running', paused_sec = paused_sec + greatest(extract(epoch from now() - f.paused_at)::int, 0), paused_at = null where id = f.id;
  end if;
end $$;
create or replace function public.floor_stop(p_id bigint, p_good numeric, p_scrap numeric default 0, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare f public.floor_sessions; o public.production_orders; ps int; mins numeric; lid bigint; e timestamptz := now();
begin
  select * into f from public.floor_sessions where id = p_id for update;
  if not found or not coalesce(public.floor_can(f.work_center_id), false) or not (coalesce(f.employee_id = public.my_employee(f.company_id), false) or coalesce(public.fin_can(f.company_id, 'stock'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if f.status = 'done' then raise exception 'انتهى هذا العمل'; end if;
  if coalesce(p_good, 0) < 0 or coalesce(p_scrap, 0) < 0 then raise exception 'الكميات لا تكون سالبة'; end if;
  if coalesce(p_scrap, 0) > 0 and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الهالك'; end if;
  select * into o from public.production_orders where id = f.mo_id for update;
  ps := f.paused_sec + case when f.status = 'paused' then greatest(extract(epoch from e - f.paused_at)::int, 0) else 0 end;
  mins := round(greatest(extract(epoch from e - f.started_at) - ps, 0) / 60, 2);
  if mins > 1440 then mins := 1440; end if;
  if mins >= 0.01 and o.status in ('open','in_progress') then
    lid := public.mo_op_add(o.id, f.step_id, mins, f.employee_id, (e at time zone 'Asia/Riyadh')::date, coalesce(nullif(btrim(coalesce(p_note, '')), ''), 'من أرضية المصنع'));
  end if;
  update public.floor_sessions set status = 'done', ended_at = e, paused_sec = ps, paused_at = null, good = coalesce(p_good, 0), scrap = coalesce(p_scrap, 0), note = nullif(left(btrim(coalesce(p_note, '')), 200), ''), log_id = lid where id = f.id;
  return jsonb_build_object('minutes', mins, 'log', lid);
end $$;

-- the bell and the menu: is the caller a worker of a centre, engineering changes waiting for the caller, orders in work in progress
create or replace function public.mfg_alerts(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); appr boolean := coalesce(public.has_role(p_company, array['owner','admin']), false) or coalesce(public.fin_can(p_company, 'stockadj'), false);
begin
  if not coalesce(public.is_member(p_company), false) then return '{}'; end if;
  return jsonb_build_object(
    'floor', me is not null and exists(select 1 from public.work_centers w where w.company_id = p_company and w.active and me = any(w.operators)),
    'running', (select count(*) from public.floor_sessions f where f.company_id = p_company and f.employee_id = me and f.status <> 'done'),
    'eco', case when appr then (select count(*) from public.eng_changes e where e.company_id = p_company and e.status = 'submitted' and (e.req_by is distinct from (select auth.uid()) or coalesce(public.sole_owner_ok(p_company, array['owner','admin']), false))) else 0 end);
end $$;

-- ================= 10. rules, change log, the read-only guard, grants =================
-- production orders follow the branch of their warehouse, as bins and pick lists (0258). Set-style (0219): a caller who sees every
-- branch passes on the company; a caller limited to branches passes on the warehouses of those branches. The warehouses table's own
-- read rule (finance roles) is not used, so a purchasing user keeps the orders he read before.
create or replace function public.scoped_wh_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select w.id from public.warehouses w where w.branch_id in (select public.scoped_branch_ids())
$$;
revoke all on function public.scoped_wh_ids() from public, anon;
grant execute on function public.scoped_wh_ids() to authenticated;
drop policy if exists branch_scope on public.production_orders;
create policy branch_scope on public.production_orders as restrictive for all
  using (warehouse_id is null or company_id in (select public.unscoped_cos()) or warehouse_id in (select public.scoped_wh_ids()))
  with check (warehouse_id is null or company_id in (select public.unscoped_cos()) or warehouse_id in (select public.scoped_wh_ids()));
do $$
declare t text; r text;
begin
  for t, r in values
    ('mfg_settings','company_id in (select public.my_cos())'),
    ('putaway_rules','company_id in (select public.perm_cos(''stock'')) and (company_id in (select public.unscoped_cos()) or warehouse_id in (select public.scoped_wh_ids()))'),
    ('pick_waves','company_id in (select public.perm_cos(''stock'')) and (company_id in (select public.unscoped_cos()) or warehouse_id in (select public.scoped_wh_ids()))'),
    ('bom_versions','company_id in (select public.perm_cos(''stock'')) or company_id in (select public.perm_cos(''purch''))'),
    ('eng_changes','company_id in (select public.perm_cos(''stock'')) or company_id in (select public.perm_cos(''purch'')) or company_id in (select public.role_cos(array[''owner'',''admin'']))'),
    ('mo_materials','mo_id in (select p.id from public.production_orders p)'),
    ('mo_issues','mo_id in (select p.id from public.production_orders p)'),
    ('mo_issue_lines','mo_id in (select p.id from public.production_orders p)'),
    ('mo_receipts','mo_id in (select p.id from public.production_orders p)'),
    ('mo_receipt_lines','mo_id in (select p.id from public.production_orders p)'),
    ('floor_sessions','(company_id in (select public.perm_cos(''stock'')) and mo_id in (select p.id from public.production_orders p)) or employee_id in (select public.my_emp_ids())') loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('create policy %I on public.%I for select using (%s)', t || '_r', t, r);
    execute format('grant select on public.%I to authenticated', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
    if t not in ('mo_issue_lines','mo_receipt_lines','floor_sessions') then
      execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t); end if;
  end loop;
end $$;
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('mfg_settings_get','mfg_settings_set','cycle_count_due','cycle_count_open','bin_attr_set','putaway_rule_save',
      'putaway_suggest','putaway_do','wave_candidates','wave_create','wave_sheet','wave_confirm','wave_cancel','bom_save','bom_alt_save','bom_alt_off','eco_save','eco_act','mo_needs','mo_substitute','mo_issue',
      'mo_receive','mo_exec_view','wip_report','mo_variance','mfg_variance','so_mfg_list','so_make','wc_operators_set','floor_board','floor_start','floor_pause','floor_stop','mfg_alerts') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('mfg_cfg','mfg_accounts','bom_norm','bom_ver_add','bom_write','eco_apply','mfg_daily',
      'mo_mat_build','mo_after_save','mo_wip','mo_take','mo_put_back','mo_issue_post','mo_op_add','floor_can') loop
    execute format('revoke all on function %s from public, anon, authenticated', f); end loop;
end $$;
drop function public.c10_patch(regprocedure, text[]);
notify pgrst, 'reload schema';
