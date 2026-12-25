-- 0357 — operations, four free features (owner 2026-12-25):
--   1. weighed barcodes printed by shop scales (scale_formats, items.plu): a weight becomes the quantity; a price keeps the printed total to the halala
--   2. overall equipment effectiveness (oee_reasons, oee_shifts, oee_stops): availability × performance × quality per work centre
--   3. the company's public websites watched from outside (web_monitors, web_checks, web_events), by .github/scripts/web_monitor.py
--   4. parties screened against sanctions lists the company imports (sanction_*): possible matches for a person to decide, never «clear»

-- replaces a piece of a function's text; stops the migration when the piece is not there exactly p_n times (dropped at the end)
create or replace function public.c57_patch(p_fn text, p_from text, p_to text, p_n int default 1) returns void language plpgsql set search_path = public as $$
declare d text; o oid; n int;
begin
  select p.oid into strict o from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_to in d) > 0 then return; end if;   -- already patched
  n := (length(d) - length(replace(d, p_from, ''))) / length(p_from);
  if n <> p_n then raise exception 'c57_patch: % has the text % times (expected %)', p_fn, n, p_n; end if;
  execute replace(d, p_from, p_to);
end $$;
revoke all on function public.c57_patch(text, text, text, int) from public, anon, authenticated;

-- ======================================================================================================================
-- 1. weighed barcodes
-- ======================================================================================================================
-- prefix: digits, x = any digit («2x» = 20 to 29, the range GS1 leaves to each shop); then the item's PLU, optional ignored digits, the value, the check digit
create table if not exists public.scale_formats (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 60),
  prefix text not null check (prefix ~ '^[0-9][0-9x]{0,3}$'),
  code_len int not null default 5 check (code_len between 2 and 8), gap int not null default 0 check (gap between 0 and 2),
  value_len int not null default 5 check (value_len between 3 and 7),
  kind text not null default 'weight' check (kind in ('weight', 'price')), decimals int not null default 3 check (decimals between 0 and 3),
  check_digit boolean not null default true, vat_incl boolean not null default true, active boolean not null default true,
  created_at timestamptz not null default now(),
  check (kind = 'weight' or decimals <= 2), unique (company_id, prefix, code_len, gap, value_len, check_digit));
alter table public.scale_formats enable row level security;
revoke all on public.scale_formats from public, anon, authenticated;
grant select, insert, update, delete on public.scale_formats to authenticated;
drop policy if exists scale_formats_r on public.scale_formats; create policy scale_formats_r on public.scale_formats for select using (company_id in (select public.my_cos()));
drop policy if exists scale_formats_i on public.scale_formats; create policy scale_formats_i on public.scale_formats for insert with check (company_id in (select public.perm_cos('items')));
drop policy if exists scale_formats_u on public.scale_formats; create policy scale_formats_u on public.scale_formats for update using (company_id in (select public.perm_cos('items'))) with check (company_id in (select public.perm_cos('items')));
drop policy if exists scale_formats_d on public.scale_formats; create policy scale_formats_d on public.scale_formats for delete using (company_id in (select public.perm_cos('items')));
create or replace function public.scale_formats_limit() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from public.scale_formats where company_id = new.company_id) >= 6 then raise exception 'ستة أشكال لباركود الميزان على الأكثر'; end if;
  return new;
end $$;
revoke all on function public.scale_formats_limit() from public, anon, authenticated;
drop trigger if exists scale_formats_limit on public.scale_formats;
create trigger scale_formats_limit before insert on public.scale_formats for each row execute function public.scale_formats_limit();

-- the number typed on the scale for the item, without leading zeros
alter table public.items add column if not exists plu text;
alter table public.items drop constraint if exists items_plu_check;
alter table public.items add constraint items_plu_check check (plu is null or plu ~ '^[1-9][0-9]{0,7}$');
create unique index if not exists items_plu_uq on public.items(company_id, plu) where plu is not null;
-- what the label printed, on the invoice line it became
alter table public.sales_invoice_lines add column if not exists label_total numeric(14,2);
alter table public.sales_invoice_lines add column if not exists label_incl boolean;

-- EAN / GS1 check digit: from the right, weights 3 and 1
create or replace function public.gs1_check(p text) returns int language sql immutable set search_path = public as $$
  select ((10 - sum(substr(p, i, 1)::int * case when (length(p) - i) % 2 = 0 then 3 else 1 end) % 10) % 10)::int from generate_series(1, length(p)) i $$;
create or replace function public.scale_parse(p_company uuid, p_code text) returns table(item uuid, kind text, value numeric, vat_incl boolean)
language sql stable security definer set search_path = public as $$
  with f as (
    select s.*, length(s.prefix) pl, length(s.prefix) + s.code_len + s.gap + s.value_len + s.check_digit::int total from public.scale_formats s where s.company_id = p_company and s.active)
  select i.id, f.kind, substr(p_code, f.pl + f.code_len + f.gap + 1, f.value_len)::numeric / (10 ^ f.decimals)::numeric, f.vat_incl
    from f join public.items i on i.company_id = p_company and i.active and i.plu = ltrim(substr(p_code, f.pl + 1, f.code_len), '0')
   where p_code ~ '^[0-9]{6,24}$' and length(p_code) = f.total and p_code ~ ('^' || replace(f.prefix, 'x', '[0-9]'))
     and (not f.check_digit or public.gs1_check(left(p_code, f.total - 1)) = right(p_code, 1)::int)
     and substr(p_code, f.pl + f.code_len + f.gap + 1, f.value_len)::numeric > 0
   order by length(replace(f.prefix, 'x', '')) desc, f.prefix, f.id limit 1 $$;
-- the quantity (3 decimals) and the unit price (4 decimals) whose product is exactly the net amount: the item's own price when it gives it
create or replace function public.scale_fit(p_net numeric, p_price numeric, out qty numeric, out price numeric) language plpgsql immutable set search_path = public as $$
declare q0 numeric := greatest(round(p_net / p_price, 3), 0.001); k int; sg int;
begin
  for k in 0 .. 200 loop
    foreach sg in array array[1, -1] loop
      qty := q0 + sg * k * 0.001; continue when qty <= 0;
      price := round(p_price, 4); if round(qty * price, 2) = p_net then return; end if;
      price := round(p_net / qty, 4); if round(qty * price, 2) = p_net then return; end if;
    end loop;
  end loop;
  raise exception 'تعذر حساب كمية هذا الباركود، أدخل الصنف يدويا';
end $$;
-- the lines carrying a price label (bc = the scanned barcode) are worked out here again: the client's figures for them do not count.
-- The VAT inside the printed totals of one rate is rounded once, cumulatively (0268), so it never drifts from net × rate by more than a halala.
create or replace function public.scale_doc(p_company uuid, p_doc jsonb) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare l jsonb; ls jsonb := '[]'; s record; f record; it public.items; r numeric; net numeric; v numeric; cum jsonb := '{}'; c0 numeric; x numeric;
begin
  if not exists(select 1 from jsonb_array_elements(coalesce(p_doc->'lines', '[]')) e where e ? 'bc' or e ? '_lt') then return p_doc; end if;
  for l in select e from jsonb_array_elements(p_doc->'lines') e loop
    l := l - '_lt' - '_li';
    if nullif(btrim(coalesce(l->>'bc', '')), '') is not null then
      if coalesce(nullif(upper(btrim(p_doc->>'currency')), ''), 'SAR') <> 'SAR' then raise exception 'ملصقات الميزان بالريال فقط'; end if;
      select * into s from public.scale_parse(p_company, btrim(l->>'bc'));
      if not found or s.item is distinct from nullif(l->>'item', '')::uuid or s.kind <> 'price' then
        raise exception 'باركود الميزان % لا يطابق إعداد المنشأة أو صنفه، راجع «باركود الميزان»', left(l->>'bc', 24); end if;
      select * into it from public.items where id = s.item;
      if coalesce(it.sale_price, 0) <= 0 then raise exception 'حدد سعر البيع للصنف «%» أولا', it.name; end if;
      r := coalesce((l->>'vat')::numeric, 15); net := s.value;
      if s.vat_incl and r > 0 then
        c0 := coalesce((cum->>(r::text))::numeric, 0); x := s.value * r / (100 + r);
        v := round(c0 + x, 2) - round(c0, 2); net := s.value - v; cum := cum || jsonb_build_object(r::text, c0 + x);
      end if;
      select * into f from public.scale_fit(net, it.sale_price);
      l := l || jsonb_build_object('qty', f.qty, 'price', f.price, '_lt', s.value, '_li', s.vat_incl);
    end if;
    ls := ls || jsonb_build_array(l);
  end loop;
  return p_doc || jsonb_build_object('lines', ls);
end $$;
revoke all on function public.gs1_check(text), public.scale_parse(uuid, text), public.scale_fit(numeric, numeric), public.scale_doc(uuid, jsonb) from public, anon, authenticated;

select public.c57_patch('post_sales_invoice', E'  perform public.require_fin(p_company, ''sales'');\n', E'  perform public.require_fin(p_company, ''sales'');\n  p_doc := public.scale_doc(p_company, p_doc);   -- 0357\n');
select public.c57_patch('post_sales_invoice', 'pr := round((l->>''price'')::numeric, public.price_dec(p_company));', 'pr := round((l->>''price'')::numeric, case when l ? ''_lt'' then 4 else public.price_dec(p_company) end);');
select public.c57_patch('post_sales_invoice', 'insert into public.sales_invoice_lines(invoice_id, item_id, qty, unit_price, vat_rate, amount, vat, cost) values (iid, it.id, q, pr, vr, amt, vt, cst);',
  'if (l->>''_li'')::boolean then vt := (l->>''_lt'')::numeric - amt; end if;   -- 0357: the printed total stays as printed
    insert into public.sales_invoice_lines(invoice_id, item_id, qty, unit_price, vat_rate, amount, vat, cost, label_total, label_incl) values (iid, it.id, q, pr, vr, amt, vt, cst, (l->>''_lt'')::numeric, (l->>''_li'')::boolean);');
select public.c57_patch('post_sales_invoice', 'where invoice_id = iid and vat_rate > 0 group by vat_rate loop', 'where invoice_id = iid and vat_rate > 0 and label_incl is not true group by vat_rate loop');
-- the till: the label's price is not a cashier's discount; the kit and serial steps read the same quantities
select public.c57_patch('pos_sale', E'  perform public.require_fin(p_company, ''sales'');\n', E'  perform public.require_fin(p_company, ''sales'');\n  p_doc := public.scale_doc(p_company, p_doc);   -- 0357\n');
select public.c57_patch('pos_sale', 'if it.sale_price > 0 and pr < it.sale_price then', 'if it.sale_price > 0 and pr < it.sale_price and not (l ? ''_lt'') then');
select public.c57_patch('post_sales_invoice_sn', E'begin\n  -- kits sold', E'begin\n  p_doc := public.scale_doc(p_company, p_doc);   -- 0357\n  -- kits sold');
-- a parked sale keeps its price labels (read again at the till that recalls it)
select public.c57_patch('pos_park', '''disc'', coalesce((l->>''disc'')::numeric, 0)));', '''disc'', coalesce((l->>''disc'')::numeric, 0)) || case when l->>''bc'' ~ ''^[0-9]{6,24}$'' then jsonb_build_object(''bc'', l->>''bc'') else ''{}''::jsonb end);');
-- the price rules: a label's unit price differs from the list by the rounding of its weight only
select public.c57_patch('price_inv_check', '''net'', case when', '''net'', case when l.label_total is not null then greatest(round(l.amount / l.qty, 4), (select i.sale_price from public.items i where i.id = l.item_id)) when');
-- the counter's sheet: the scale number, so a weighed label is counted by its weight
select public.c57_patch('count_sheet', '''barcode'', i.barcode, ''expiry_tracked''', '''barcode'', i.barcode, ''plu'', i.plu, ''sale_price'', i.sale_price, ''vat_rate'', i.vat_rate, ''expiry_tracked''');

-- ======================================================================================================================
-- 2. overall equipment effectiveness
-- ======================================================================================================================
create table if not exists public.oee_reasons (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 80), planned boolean not null default false, active boolean not null default true, unique (company_id, name));
create table if not exists public.oee_shifts (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade,
  work_center_id uuid not null references public.work_centers(id) on delete restrict, day date not null, shift text not null default '' check (length(shift) <= 40),
  mo_id uuid references public.production_orders(id) on delete set null,
  planned_min numeric(7,1) not null check (planned_min > 0 and planned_min <= 1440), ideal_sec numeric(12,3) not null check (ideal_sec > 0),
  produced numeric(14,3) not null check (produced >= 0), rejected numeric(14,3) not null default 0 check (rejected >= 0),
  note text check (length(note) <= 500), by_user uuid default auth.uid(), by_name text, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  check (rejected <= produced));
create unique index if not exists oee_shifts_uq on public.oee_shifts(work_center_id, day, shift, coalesce(mo_id, '00000000-0000-0000-0000-000000000000'::uuid));
create index if not exists oee_shifts_co on public.oee_shifts(company_id, day);
create index if not exists oee_shifts_mo on public.oee_shifts(mo_id);
create table if not exists public.oee_stops (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade,
  shift_id uuid not null references public.oee_shifts(id) on delete cascade, reason_id uuid not null references public.oee_reasons(id) on delete restrict,
  minutes numeric(7,1) not null check (minutes > 0 and minutes <= 1440), note text check (length(note) <= 300),
  maint_id uuid references public.maint_orders(id) on delete set null);
create index if not exists oee_stops_shift on public.oee_stops(shift_id);
create index if not exists oee_stops_co on public.oee_stops(company_id);
create index if not exists oee_stops_reason on public.oee_stops(reason_id);
create index if not exists oee_stops_maint on public.oee_stops(maint_id);
do $$ declare t text; begin
  foreach t in array array['oee_reasons', 'oee_shifts', 'oee_stops'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t); execute format('grant select on public.%I to authenticated', t);
    execute format('drop policy if exists %I on public.%I', t || '_r', t);
    execute format('create policy %I on public.%I for select using (company_id in (select public.perm_cos(''stock'')))', t || '_r', t);
  end loop; end $$;

create or replace function public.oee_need(p_company uuid) returns void language plpgsql stable security definer set search_path = public as $$
begin if not coalesce(public.fin_can(p_company, 'stock'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if; end $$;
-- the company's own stop reasons; a few ordinary ones the first time
create or replace function public.oee_reasons_get(p_company uuid) returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public.oee_need(p_company);
  if not exists(select 1 from public.oee_reasons where company_id = p_company) and not public.co_readonly(p_company) then
    insert into public.oee_reasons(company_id, name, planned) values (p_company, 'عطل الآلة', false), (p_company, 'تغيير المنتج أو ضبط الآلة', false), (p_company, 'نقص المواد', false),
      (p_company, 'انتظار العامل', false), (p_company, 'انقطاع الكهرباء', false), (p_company, 'استراحة', true), (p_company, 'صيانة مخططة', true) on conflict do nothing;
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'planned', planned, 'active', active) order by planned, name) from public.oee_reasons where company_id = p_company), '[]');
end $$;
create or replace function public.oee_reason_save(p_company uuid, p_id uuid, p_name text, p_planned boolean, p_active boolean) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.oee_need(p_company);
  if length(btrim(coalesce(p_name, ''))) not between 2 and 80 then raise exception 'اكتب سبب التوقف'; end if;
  if p_id is null then insert into public.oee_reasons(company_id, name, planned, active) values (p_company, btrim(p_name), coalesce(p_planned, false), coalesce(p_active, true));
  else update public.oee_reasons set name = btrim(p_name), planned = coalesce(p_planned, planned), active = coalesce(p_active, active) where id = p_id and company_id = p_company;
    if not found then raise exception 'السبب غير موجود'; end if; end if;
exception when unique_violation then raise exception 'السبب موجود في القائمة';
end $$;
-- p: {center, day, shift, mo, planned_min, ideal_sec, produced, rejected, note, stops: [{reason, minutes, note, maint, open}]}; open = send a breakdown report
create or replace function public.oee_save(p_company uuid, p_id uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare wc public.work_centers; id_ uuid := p_id; mo uuid := nullif(p->>'mo', '')::uuid; d date := nullif(p->>'day', '')::date; s jsonb; rs public.oee_reasons; mt uuid; tot numeric := 0; sh text := left(btrim(coalesce(p->>'shift', '')), 40);
begin
  perform public.oee_need(p_company);
  select * into wc from public.work_centers where id = nullif(p->>'center', '')::uuid and company_id = p_company;
  if not found then raise exception 'اختر الآلة أو مركز العمل'; end if;
  if d is null or d > public.riyadh_today() then raise exception 'تاريخ الوردية غير صحيح'; end if;
  if mo is not null and not exists(select 1 from public.production_orders where id = mo and company_id = p_company and status <> 'cancelled') then raise exception 'أمر الإنتاج غير موجود'; end if;
  if coalesce((p->>'planned_min')::numeric, 0) <= 0 or (p->>'planned_min')::numeric > 1440 then raise exception 'الوقت المخطط بين دقيقة و1440 دقيقة'; end if;
  if coalesce((p->>'ideal_sec')::numeric, 0) <= 0 then raise exception 'اكتب الوقت المثالي لإنتاج الوحدة بالثواني'; end if;
  if coalesce((p->>'produced')::numeric, -1) < 0 or coalesce(nullif(p->>'rejected', '')::numeric, 0) < 0 then raise exception 'الكميات لا تكون سالبة'; end if;
  if coalesce(nullif(p->>'rejected', '')::numeric, 0) > (p->>'produced')::numeric then raise exception 'المرفوض أكبر من المنتج'; end if;
  if jsonb_array_length(coalesce(p->'stops', '[]')) > 30 then raise exception 'ثلاثون توقفا للوردية على الأكثر'; end if;
  select coalesce(sum((x->>'minutes')::numeric), 0) into tot from jsonb_array_elements(coalesce(p->'stops', '[]')) x;
  if tot > (p->>'planned_min')::numeric then raise exception 'مجموع التوقفات (% دقيقة) أكبر من الوقت المخطط', tot; end if;
  begin
    if p_id is null then
      insert into public.oee_shifts(company_id, work_center_id, day, shift, mo_id, planned_min, ideal_sec, produced, rejected, note, by_name)
      values (p_company, wc.id, d, sh, mo, (p->>'planned_min')::numeric, (p->>'ideal_sec')::numeric, (p->>'produced')::numeric, coalesce(nullif(p->>'rejected', '')::numeric, 0), left(nullif(btrim(coalesce(p->>'note', '')), ''), 500), public.signer_name(p_company)) returning id into id_;
    else
      update public.oee_shifts set work_center_id = wc.id, day = d, shift = sh, mo_id = mo, planned_min = (p->>'planned_min')::numeric, ideal_sec = (p->>'ideal_sec')::numeric, produced = (p->>'produced')::numeric,
        rejected = coalesce(nullif(p->>'rejected', '')::numeric, 0), note = left(nullif(btrim(coalesce(p->>'note', '')), ''), 500), updated_at = now() where id = p_id and company_id = p_company;
      if not found then raise exception 'سجل الوردية غير موجود'; end if;
      delete from public.oee_stops where shift_id = p_id;
    end if;
  exception when unique_violation then raise exception 'سُجلت هذه الوردية لهذه الآلة وأمر الإنتاج، عدّل السجل الموجود'; end;
  for s in select x from jsonb_array_elements(coalesce(p->'stops', '[]')) x loop
    select * into rs from public.oee_reasons where id = nullif(s->>'reason', '')::uuid and company_id = p_company;
    if not found then raise exception 'اختر سبب التوقف'; end if;
    if coalesce((s->>'minutes')::numeric, 0) <= 0 then raise exception 'اكتب دقائق التوقف'; end if;
    mt := nullif(s->>'maint', '')::uuid;
    if mt is not null and not exists(select 1 from public.maint_orders where id = mt and company_id = p_company) then raise exception 'أمر الصيانة غير موجود'; end if;
    if mt is null and coalesce((s->>'open')::boolean, false) then
      mt := public.maint_order_save(p_company, null, jsonb_build_object('center', wc.id, 'title', left(rs.name || ' · ' || wc.name, 200), 'kind', 'breakdown', 'priority', 'high',
        'description', 'من سجل كفاءة المعدات: ' || d || case when sh <> '' then ' · ' || sh else '' end || ' · ' || trim_scale((s->>'minutes')::numeric) || ' دقيقة' || coalesce(' · ' || nullif(btrim(coalesce(s->>'note', '')), ''), '')));
    end if;
    insert into public.oee_stops(company_id, shift_id, reason_id, minutes, note, maint_id) values (p_company, id_, rs.id, (s->>'minutes')::numeric, left(nullif(btrim(coalesce(s->>'note', '')), ''), 300), mt);
  end loop;
  return id_;
end $$;
create or replace function public.oee_delete(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.oee_shifts where id = p_id;
  if c is null or not coalesce(public.fin_can(c, 'stock'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  delete from public.oee_shifts where id = p_id;
end $$;
-- what the system already knows of the shift: the floor's quantities of the order that day, the routing's time per unit, the centre's hours, its repairs of the day
create or replace function public.oee_prefill(p_company uuid, p_center uuid, p_day date, p_mo uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare wc public.work_centers;
begin
  perform public.oee_need(p_company);
  select * into wc from public.work_centers where id = p_center and company_id = p_company;
  if not found then raise exception 'اختر الآلة أو مركز العمل'; end if;
  return jsonb_build_object('planned_min', round(wc.hours_per_day * 60, 1),
    'good', (select sum(f.good) from public.floor_sessions f where f.company_id = p_company and f.work_center_id = p_center and f.mo_id = p_mo and f.status = 'done' and (f.ended_at at time zone 'Asia/Riyadh')::date = p_day),
    'scrap', (select sum(f.scrap) from public.floor_sessions f where f.company_id = p_company and f.work_center_id = p_center and f.mo_id = p_mo and f.status = 'done' and (f.ended_at at time zone 'Asia/Riyadh')::date = p_day),
    'ideal_sec', (select round(sum(s.minutes) * 60 / b.output_qty, 3) from public.production_orders o join public.boms b on b.item_id = o.item_id and b.company_id = o.company_id
        join public.routing_steps s on s.bom_id = b.id and s.work_center_id = p_center where o.id = p_mo and o.company_id = p_company group by b.id, b.output_qty limit 1),
    'maint', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'no', m.no, 'title', m.title, 'minutes',
          case when m.down_from is not null then round(extract(epoch from least(coalesce(m.down_to, now()), (p_day + 1)::timestamp at time zone 'Asia/Riyadh') - greatest(m.down_from, p_day::timestamp at time zone 'Asia/Riyadh')) / 60) end) order by m.reported_at)
        from public.maint_orders m where m.company_id = p_company and m.work_center_id = p_center and m.status <> 'cancelled'
         and ((m.reported_at at time zone 'Asia/Riyadh')::date = p_day or (m.down_from < (p_day + 1)::timestamp at time zone 'Asia/Riyadh' and coalesce(m.down_to, now()) > p_day::timestamp at time zone 'Asia/Riyadh'))), '[]'));
end $$;
-- the four ratios from the sums (minutes): run = planned production − stops; performance and quality weighted by each product's ideal time
create or replace function public.oee_calc(p_planned numeric, p_pstop numeric, p_ustop numeric, p_ideal_all numeric, p_ideal_good numeric) returns jsonb language sql immutable set search_path = public as $$
  select jsonb_build_object('ppt', ppt, 'run', run, 'a', round(100 * run / nullif(ppt, 0), 1), 'p', round(100 * p_ideal_all / nullif(run, 0), 1), 'q', round(100 * p_ideal_good / nullif(p_ideal_all, 0), 1),
    'oee', round(100 * case when run > 0 then p_ideal_good else 0 end / nullif(ppt, 0), 1)) from (select p_planned - p_pstop ppt, p_planned - p_pstop - p_ustop run) x $$;
create or replace function public.oee_report(p_company uuid, p_from date, p_to date, p_center uuid default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare wk boolean := p_to - p_from > 45;
begin
  perform public.oee_need(p_company);
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 400 then raise exception 'الفترة غير صحيحة'; end if;
  return (with s as (
      select h.*, w.name wc, o.no mo_no, coalesce(x.p, 0) pst, coalesce(x.u, 0) ust, h.ideal_sec * h.produced / 60 ia, h.ideal_sec * (h.produced - h.rejected) / 60 ig,
             case when wk then date_trunc('week', h.day + 1)::date - 1 else h.day end bucket   -- weeks start on Sunday
        from public.oee_shifts h join public.work_centers w on w.id = h.work_center_id left join public.production_orders o on o.id = h.mo_id
        left join lateral (select sum(t.minutes) filter (where r.planned) p, sum(t.minutes) filter (where not r.planned) u from public.oee_stops t join public.oee_reasons r on r.id = t.reason_id where t.shift_id = h.id) x on true
       where h.company_id = p_company and h.day between p_from and p_to and (p_center is null or h.work_center_id = p_center))
    select jsonb_build_object('weekly', wk,
      'total', (select public.oee_calc(sum(planned_min), sum(pst), sum(ust), sum(ia), sum(ig)) || jsonb_build_object('n', count(*), 'produced', coalesce(sum(produced), 0), 'rejected', coalesce(sum(rejected), 0)) from s),
      'centers', coalesce((select jsonb_agg(c order by c->>'name') from (select public.oee_calc(sum(planned_min), sum(pst), sum(ust), sum(ia), sum(ig)) || jsonb_build_object('id', work_center_id, 'name', wc, 'n', count(*)) c from s group by work_center_id, wc) q), '[]'),
      'trend', coalesce((select jsonb_agg(c order by c->>'day') from (select public.oee_calc(sum(planned_min), sum(pst), sum(ust), sum(ia), sum(ig)) || jsonb_build_object('day', bucket) c from s group by bucket) q), '[]'),
      'reasons', coalesce((select jsonb_agg(jsonb_build_object('name', n, 'planned', pl, 'minutes', m, 'times', k) order by m desc) from (select r.name n, r.planned pl, sum(t.minutes) m, count(*) k
          from s join public.oee_stops t on t.shift_id = s.id join public.oee_reasons r on r.id = t.reason_id group by r.id, r.name, r.planned) q), '[]'),
      'rows', coalesce((select jsonb_agg(c order by c->>'day' desc, c->>'created' desc) from (select public.oee_calc(planned_min, pst, ust, ia, ig) || jsonb_build_object('id', id, 'center', work_center_id, 'name', wc, 'day', day, 'shift', shift, 'mo', mo_id, 'mo_no', mo_no,
          'planned_min', planned_min, 'ideal_sec', ideal_sec, 'produced', produced, 'rejected', rejected, 'note', note, 'by', by_name, 'created', created_at,
          'stops', coalesce((select jsonb_agg(jsonb_build_object('reason', t.reason_id, 'name', r.name, 'minutes', t.minutes, 'note', t.note, 'maint', t.maint_id, 'maint_no', m.no) order by t.minutes desc)
             from public.oee_stops t join public.oee_reasons r on r.id = t.reason_id left join public.maint_orders m on m.id = t.maint_id where t.shift_id = s.id), '[]')) c from s order by day desc limit 300) q), '[]')));
end $$;
revoke all on function public.oee_need(uuid), public.oee_calc(numeric, numeric, numeric, numeric, numeric) from public, anon, authenticated;
revoke all on function public.oee_reasons_get(uuid), public.oee_reason_save(uuid, uuid, text, boolean, boolean), public.oee_save(uuid, uuid, jsonb), public.oee_delete(uuid), public.oee_prefill(uuid, uuid, date, uuid), public.oee_report(uuid, date, date, uuid) from public, anon;
grant execute on function public.oee_reasons_get(uuid), public.oee_reason_save(uuid, uuid, text, boolean, boolean), public.oee_save(uuid, uuid, jsonb), public.oee_delete(uuid), public.oee_prefill(uuid, uuid, date, uuid), public.oee_report(uuid, date, date, uuid) to authenticated;

-- ======================================================================================================================
-- 3. the company's public websites, checked from outside by the scheduled job
-- ======================================================================================================================
-- the first gate: a public name over http/https on the usual ports, nothing personal in the address. The worker resolves the name and
-- refuses private, loopback, link-local and metadata addresses, on every redirect too (web_monitor.py).
create or replace function public.web_url_ok(p text) returns boolean language sql immutable set search_path = public as $$
  select coalesce(length(p) <= 300 and p ~ '^https?://([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+(xn--[a-z0-9-]{2,59}|[a-z]{2,63})(:(80|443))?(/[A-Za-z0-9._~%/+-]*)?$'
    and p !~ '^https?://([a-z0-9-]+\.)*(local|localhost|localdomain|internal|intranet|lan|home|corp|private|test|example|invalid|onion|arpa)(:[0-9]+)?(/|$)', false) $$;
create table if not exists public.web_monitors (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 80), url text not null check (public.web_url_ok(url)), active boolean not null default true,
  state text not null default 'new' check (state in ('new', 'up', 'down')), state_since timestamptz, last_at timestamptz, last_ms int, last_code int, last_err text,
  cert_until date, created_by uuid default auth.uid(), created_at timestamptz not null default now(), unique (company_id, url));
create table if not exists public.web_checks (   -- one row a day, not one per check
  monitor_id uuid not null references public.web_monitors(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade, day date not null,
  n int not null default 0, up int not null default 0, ms_sum bigint not null default 0, ms_max int not null default 0, primary key (monitor_id, day));
create index if not exists web_checks_co on public.web_checks(company_id);
create table if not exists public.web_events (
  id bigint generated always as identity primary key, company_id uuid not null references public.companies(id) on delete cascade, monitor_id uuid not null references public.web_monitors(id) on delete cascade,
  kind text not null check (kind in ('down', 'up', 'cert')), detail text, minutes int, at timestamptz not null default now());
create index if not exists web_events_m on public.web_events(monitor_id, at desc);
create index if not exists web_events_co on public.web_events(company_id, at desc);
do $$ declare t text; begin
  foreach t in array array['web_monitors', 'web_checks', 'web_events'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t); execute format('grant select on public.%I to authenticated', t);
    execute format('drop policy if exists %I on public.%I', t || '_r', t);
    execute format('create policy %I on public.%I for select using (company_id in (select public.it_cos()))', t || '_r', t);
  end loop; end $$;
create or replace function public.web_monitor_save(p_company uuid, p_id uuid, p_name text, p_url text, p_active boolean default true) returns uuid language plpgsql security definer set search_path = public as $$
declare id_ uuid; u text := regexp_replace(btrim(coalesce(p_url, '')), '#.*$', ''); h text;
begin
  if p_company not in (select public.it_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(btrim(coalesce(p_name, ''))) not between 2 and 80 then raise exception 'اكتب اسم الموقع'; end if;
  if u !~* '^https?://' then u := 'https://' || u; end if;
  h := substring(u from '^[A-Za-z]+://[^/?]*'); u := lower(h) || substr(u, length(h) + 1);
  if not public.web_url_ok(u) then raise exception 'اكتب عنوانا عاما يفتحه أي زائر، مثل https://www.example.com، بلا كلمة مرور أو معاملات أو عنوان داخلي' using errcode = '22023'; end if;
  if p_id is null then
    perform pg_advisory_xact_lock(hashtext('web_monitors:' || p_company::text));
    if (select count(*) from public.web_monitors where company_id = p_company) >= 5 then raise exception 'خمسة مواقع لكل منشأة على الأكثر'; end if;
    insert into public.web_monitors(company_id, name, url, active) values (p_company, btrim(p_name), u, coalesce(p_active, true)) returning id into id_;
  else
    update public.web_monitors set name = btrim(p_name), active = coalesce(p_active, active), url = u,
      state = case when url = u and coalesce(p_active, active) then state else 'new' end, state_since = case when url = u then state_since end, cert_until = case when url = u then cert_until end
     where id = p_id and company_id = p_company returning id into id_;
    if id_ is null then raise exception 'الموقع غير موجود'; end if;
  end if;
  return id_;
exception when unique_violation then raise exception 'هذا العنوان مضاف';
end $$;
create or replace function public.web_monitor_delete(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.web_monitors where id = p_id and company_id in (select public.it_cos())) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  delete from public.web_monitors where id = p_id;
end $$;
create or replace function public.web_report(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if p_company not in (select public.it_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('sites', coalesce((select jsonb_agg(to_jsonb(m) - 'created_by' - 'company_id' || jsonb_build_object('months', coalesce((select jsonb_agg(jsonb_build_object('month', mo, 'n', n, 'up', up, 'pct', trunc(100.0 * up / n, 2), 'ms', ms, 'ms_max', mx) order by mo desc)
        from (select to_char(c.day, 'YYYY-MM') mo, sum(c.n) n, sum(c.up) up, round(sum(c.ms_sum)::numeric / nullif(sum(c.up), 0)) ms, max(c.ms_max) mx from public.web_checks c where c.monitor_id = m.id group by 1 having sum(c.n) > 0) q), '[]')) order by m.name)
      from public.web_monitors m where m.company_id = p_company), '[]'),
    'events', coalesce((select jsonb_agg(x order by x->>'at' desc) from (select jsonb_build_object('site', m.name, 'kind', e.kind, 'detail', e.detail, 'minutes', e.minutes, 'at', e.at) x from public.web_events e join public.web_monitors m on m.id = e.monitor_id
      where e.company_id = p_company order by e.at desc limit 60) q), '[]'));
end $$;
-- the bell of the IT team: what is down, what came back within two days, certificates ending within 14 days
create or replace function public.web_alerts(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select case when p_company in (select public.it_cos()) then jsonb_build_object(
    'down', coalesce((select jsonb_agg(jsonb_build_object('name', m.name, 'at', m.state_since)) from public.web_monitors m where m.company_id = p_company and m.active and m.state = 'down'), '[]'),
    'back', coalesce((select jsonb_agg(jsonb_build_object('name', m.name, 'at', e.at, 'minutes', e.minutes)) from public.web_events e join public.web_monitors m on m.id = e.monitor_id where e.company_id = p_company and e.kind = 'up' and e.at > now() - interval '2 days' and m.state = 'up'), '[]'),
    'cert', coalesce((select jsonb_agg(jsonb_build_object('name', m.name, 'until', m.cert_until)) from public.web_monitors m where m.company_id = p_company and m.active and m.cert_until <= public.riyadh_today() + 14), '[]')) end $$;
-- for the worker only (the database's own connection): what to check, the longest unchecked first
create or replace function public.web_due(p_limit int default 200) returns table(id uuid, url text) language sql stable security definer set search_path = public as $$
  select m.id, m.url from public.web_monitors m join public.company_subscriptions s on s.company_id = m.company_id
   where m.active and public.sub_phase(s) in ('live', 'grace') and public.tier_ok(m.company_id, 'numow') and (m.last_at is null or m.last_at < now() - interval '8 minutes')
   order by m.last_at nulls first limit least(greatest(coalesce(p_limit, 200), 1), 500) $$;
-- p: [{id, url, ok, ms, code, err, cert}]; the address must still be the one checked. A change of state makes one event
create or replace function public.web_record(p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare x jsonb; m public.web_monitors; up_ boolean; c date; n int := 0; ch int := 0;
begin
  for x in select e from jsonb_array_elements(coalesce(p, '[]')) e loop
    select * into m from public.web_monitors where id = (x->>'id')::uuid and url = x->>'url' and active for update;
    continue when not found;
    up_ := coalesce((x->>'ok')::boolean, false); c := nullif(x->>'cert', '')::date; n := n + 1;
    insert into public.web_checks as w (monitor_id, company_id, day, n, up, ms_sum, ms_max) values (m.id, m.company_id, public.riyadh_today(), 1, up_::int, case when up_ then coalesce((x->>'ms')::int, 0) else 0 end, case when up_ then coalesce((x->>'ms')::int, 0) else 0 end)
      on conflict (monitor_id, day) do update set n = w.n + 1, up = w.up + excluded.up, ms_sum = w.ms_sum + excluded.ms_sum, ms_max = greatest(w.ms_max, excluded.ms_max);
    if m.state <> (case when up_ then 'up' else 'down' end) then
      if not up_ then insert into public.web_events(company_id, monitor_id, kind, detail) values (m.company_id, m.id, 'down', left(coalesce(x->>'err', ''), 20)); ch := ch + 1;
      elsif m.state = 'down' then insert into public.web_events(company_id, monitor_id, kind, minutes) values (m.company_id, m.id, 'up', round(extract(epoch from now() - m.state_since) / 60)); ch := ch + 1; end if;
    end if;
    if c <= public.riyadh_today() + 14 and not exists(select 1 from public.web_events e where e.monitor_id = m.id and e.kind = 'cert' and e.detail = c::text) then
      insert into public.web_events(company_id, monitor_id, kind, detail) values (m.company_id, m.id, 'cert', c::text); ch := ch + 1; end if;
    update public.web_monitors set last_at = now(), last_ms = (x->>'ms')::int, last_code = (x->>'code')::int, last_err = left(nullif(x->>'err', ''), 20), cert_until = coalesce(c, cert_until),
      state_since = case when state = (case when up_ then 'up' else 'down' end) then state_since else now() end, state = case when up_ then 'up' else 'down' end where id = m.id;
  end loop;
  delete from public.web_checks where day < public.riyadh_today() - 400;
  delete from public.web_events where at < now() - interval '400 days';
  return jsonb_build_object('checked', n, 'changed', ch);
end $$;
revoke all on function public.web_due(int), public.web_record(jsonb) from public, anon, authenticated;
revoke all on function public.web_monitor_save(uuid, uuid, text, text, boolean), public.web_monitor_delete(uuid), public.web_report(uuid), public.web_alerts(uuid), public.web_url_ok(text) from public, anon;
grant execute on function public.web_monitor_save(uuid, uuid, text, text, boolean), public.web_monitor_delete(uuid), public.web_report(uuid), public.web_alerts(uuid) to authenticated;

-- ======================================================================================================================
-- 4. sanctions lists: imported by the company, matched here, decided by a person
-- ======================================================================================================================
create or replace function public.sanc_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select public.role_cos(array['owner', 'admin', 'finance']) union select public.grc_cos('compliance') $$;
revoke all on function public.sanc_cos() from public, anon; grant execute on function public.sanc_cos() to authenticated;

create table if not exists public.sanction_settings (
  company_id uuid primary key references public.companies(id) on delete cascade, threshold numeric(4,2) not null default 0.80 check (threshold between 0.70 and 0.99),
  recheck_days int not null default 30 check (recheck_days between 1 and 365), stale_days int not null default 30 check (stale_days between 1 and 365), updated_at timestamptz not null default now());
create table if not exists public.sanction_lists (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade, code text not null check (code ~ '^[a-z0-9_-]{2,40}$'),
  name text not null check (length(btrim(name)) between 2 and 160), source_url text check (source_url is null or (length(source_url) <= 300 and source_url ~ '^https://')), file_name text check (length(file_name) <= 200),
  list_date date, status text not null default 'loading' check (status in ('loading', 'active', 'old')), n_entries int not null default 0, n_names int not null default 0,
  imported_at timestamptz not null default now(), imported_by uuid default auth.uid(), by_name text);
create index if not exists sanction_lists_co on public.sanction_lists(company_id, status);
create unique index if not exists sanction_lists_active on public.sanction_lists(company_id, code) where status = 'active';
create table if not exists public.sanction_entries (
  id bigint generated always as identity primary key, company_id uuid not null references public.companies(id) on delete cascade, list_id uuid not null references public.sanction_lists(id) on delete cascade,
  ref text, etype text not null check (etype in ('person', 'entity')), name text not null, birth text, years int[] not null default '{}', countries text, note text, sig text not null);
create index if not exists sanction_entries_l on public.sanction_entries(list_id);
create index if not exists sanction_entries_co on public.sanction_entries(company_id);
create table if not exists public.sanction_names (
  id bigint generated always as identity primary key, company_id uuid not null references public.companies(id) on delete cascade, entry_id bigint not null references public.sanction_entries(id) on delete cascade,
  name text not null, toks text[] not null, sks text[] not null, vars text[] not null);
create index if not exists sanction_names_e on public.sanction_names(entry_id);
create index if not exists sanction_names_co on public.sanction_names(company_id);
create index if not exists sanction_names_v on public.sanction_names using gin(vars);
create table if not exists public.party_owners (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade, party_id uuid not null references public.parties(id) on delete cascade,
  name text not null check (length(btrim(name)) between 3 and 160), name_en text check (length(name_en) <= 160), role text check (length(role) <= 80), birth date, country text check (length(country) <= 60),
  share_pct numeric(5,2) check (share_pct between 0 and 100), created_at timestamptz not null default now());
create index if not exists party_owners_p on public.party_owners(party_id);
create index if not exists party_owners_co on public.party_owners(company_id);
create table if not exists public.sanction_state (
  party_id uuid primary key references public.parties(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade,
  screened_at timestamptz, due boolean not null default false, lists text, unread boolean not null default false);
create index if not exists sanction_state_co on public.sanction_state(company_id);
create table if not exists public.sanction_hits (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade, party_id uuid references public.parties(id) on delete set null, owner_id uuid references public.party_owners(id) on delete set null,
  subject text not null, party_name text not null, subj_kind text not null check (subj_kind in ('party', 'owner')), skey text not null,
  list_code text not null, list_name text not null, list_date date, ref text, etype text not null, entry_name text not null, matched text not null, birth text, countries text, note text, score numeric(5,3) not null,
  birth_cmp text check (birth_cmp in ('same', 'near', 'diff')), country_same boolean not null default false,
  status text not null default 'open' check (status in ('open', 'false', 'true')), reason text, decided_by uuid, decided_name text, decided_at timestamptz,
  is_current boolean not null default true, first_at timestamptz not null default now(), last_at timestamptz not null default now(), unique (company_id, skey));
create index if not exists sanction_hits_st on public.sanction_hits(company_id, status);
create index if not exists sanction_hits_p on public.sanction_hits(party_id);
create index if not exists sanction_hits_o on public.sanction_hits(owner_id);
create table if not exists public.sanction_decisions (   -- every decision, never changed or removed
  id bigint generated always as identity primary key, company_id uuid not null references public.companies(id) on delete cascade, hit_id uuid not null references public.sanction_hits(id) on delete cascade,
  decision text not null check (decision in ('false', 'true', 'open')), reason text not null check (length(btrim(reason)) between 3 and 1000), by_user uuid not null default auth.uid(), by_name text, at timestamptz not null default now());
create index if not exists sanction_decisions_h on public.sanction_decisions(hit_id);
create index if not exists sanction_decisions_co on public.sanction_decisions(company_id);
create table if not exists public.sanction_runs (
  id bigint generated always as identity primary key, company_id uuid not null references public.companies(id) on delete cascade, kind text not null check (kind in ('add', 'manual', 'auto')),
  n int not null default 0, hits int not null default 0, lists text, by_name text, at timestamptz not null default now(), ended_at timestamptz not null default now());
create index if not exists sanction_runs_co on public.sanction_runs(company_id, at desc);
do $$ declare t text; begin
  foreach t in array array['sanction_settings', 'sanction_lists', 'sanction_entries', 'sanction_names', 'party_owners', 'sanction_state', 'sanction_hits', 'sanction_decisions', 'sanction_runs'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t); execute format('grant select on public.%I to authenticated', t);
    execute format('drop policy if exists %I on public.%I', t || '_r', t);
    execute format('create policy %I on public.%I for select using (company_id in (select public.sanc_cos()))', t || '_r', t);
  end loop; end $$;

-- a name's words: one spelling for hamza, ta marbuta and accents, «عبد» joined to its word, the article and company words left out
create or replace function public.sanc_tokens(p text) returns text[] language plpgsql immutable set search_path = public as $$
declare s text := lower(coalesce(p, '')); w text[]; o text[] := '{}'; i int := 1; t text; nx text;
  stop text[] := string_to_array(U&'al el \0627\0644 bin ibn ben bint \0628\0646 \0627\0628\0646 \0628\0646\062A co company ltd limited llc inc corp corporation est establishment the and for of \0634\0631\0643\0647 \0645\0624\0633\0633\0647 \0627\0644\0645\062D\062F\0648\062F\0647 \0645\062D\062F\0648\062F\0647 \0630\0627\062A \0645\0633\0624\0648\0644\064A\0647 \0645\0633\0648\0648\0644\064A\0647 \0627\0644\0645\0633\0648\0648\0644\064A\0647 \0648', ' ');   -- the article, «son of», company words
begin
  s := translate(s, 'àáâãäåāăąçćčďđèéêëēęěğģìíîïīįıķłľñńňòóôõöøōőřŕśšşșťţțùúûüūůűýÿžźż', 'aaaaaaaaacccddeeeeeeeggiiiiiiikllnnnoooooooorrsssstttuuuuuuuyyzzz');
  s := replace(replace(replace(s, 'ß', 'ss'), 'æ', 'ae'), 'œ', 'oe');
  s := regexp_replace(s, U&'[\064B-\065F\0670\0640''`\00B4\2018\2019\02BC\02BE\02BF]', '', 'g');
  s := translate(s, U&'\0623\0625\0622\0671\0649\0629\0624\0626\06CC\06A9\0660\0661\0662\0663\0664\0665\0666\0667\0668\0669', U&'\0627\0627\0627\0627\064A\0647\0648\064A\064A\0643' || '0123456789');
  s := regexp_replace(s, U&'[\0001-\002F\003A-\0060\007B-\00BF\00D7\00F7\060C\061B\061F\2010-\206F\3000]+', ' ', 'g');
  w := array_remove(string_to_array(btrim(s), ' '), '');
  while i <= coalesce(array_length(w, 1), 0) loop
    t := w[i]; nx := w[i + 1];
    if t in (U&'\0639\0628\062F', 'abd', 'abdul', 'abdel', 'abdal', 'abdur', 'abdu') and nx is not null then
      if nx in ('al', 'el', 'ul', U&'\0627\0644') and w[i + 2] is not null then t := t || nx || w[i + 2]; i := i + 2; else t := t || nx; i := i + 1; end if;
    elsif t ~ U&'^\0627\0644' and length(t) >= 5 and not t = any(stop) then t := substr(t, 3);
    elsif t ~ '^(al|el)[a-z]' and length(t) >= 6 then t := substr(t, 3); end if;
    if not t = any(stop) then o := o || t; end if;
    i := i + 1;
  end loop;
  return (case when cardinality(o) = 0 then w else o end)[1:12];
end $$;
-- a word's consonants, the same for Arabic and Latin letters: محمد = Mohammed = MHMD, عبدالرحمن = Abdulrahman
create or replace function public.sanc_sk(p text) returns text language plpgsql immutable set search_path = public as $$
declare s text := p; f text;
begin
  s := translate(s, U&'\0627\0628\062A\062B\062C\062D\062E\062F\0630\0631\0632\0633\0634\0635\0636\0637\0638\0639\063A\0641\0642\0643\0644\0645\0646\0647\0648\064A\067E\0686\06AF\0621', 'aBTTJHXDDRZSCSDTZaGFKKLMNHwyBCJ');
  s := replace(replace(replace(replace(replace(replace(replace(replace(replace(s, 'sch', 'C'), 'sh', 'C'), 'ch', 'C'), 'kh', 'X'), 'gh', 'G'), 'th', 'T'), 'dh', 'D'), 'ph', 'F'), 'x', 'KS');
  s := translate(s, 'bptdfvgjqkcszhrlmneiou', 'BBTDFFJJKKKSZHRLMNaaaa');
  f := left(s, 1); f := case f when 'a' then 'A' when 'w' then 'W' when 'y' then 'Y' else f end;
  s := f || regexp_replace(substr(s, 2), '[awy]', '', 'g');
  s := regexp_replace(s, '(.)\1+', '\1', 'g');
  if length(s) > 2 then s := regexp_replace(s, 'H$', ''); end if;
  return s;
end $$;
-- the consonants and every form of them with one letter missing: two words that differ by one letter share a form
create or replace function public.sanc_vars(p text[]) returns text[] language sql immutable set search_path = public as $$
  select coalesce(array_agg(distinct v), '{}') from (select k v from unnest(p) k union all select left(k, i - 1) || substr(k, i + 1) from unnest(p) k, generate_series(1, length(k)) i where length(k) >= 3) x where v <> '' $$;
create or replace function public.sanc_one_off(a text, b text) returns boolean language plpgsql immutable set search_path = public as $$
declare la int := length(a); lb int := length(b); i int := 1;
begin
  if abs(la - lb) > 1 or least(la, lb) < 3 then return false; end if;
  while i <= least(la, lb) and substr(a, i, 1) = substr(b, i, 1) loop i := i + 1; end loop;
  if la = lb then return substr(a, i + 1) = substr(b, i + 1); elsif la > lb then return substr(a, i + 1) = substr(b, i); else return substr(a, i) = substr(b, i + 1); end if;
end $$;
-- the names of the company's active lists close to p_name: words matched one to its best, weighted by length; a short name wholly inside a long one counts
create or replace function public.sanc_match(p_company uuid, p_name text, p_min numeric) returns table(entry_id bigint, name text, score numeric) language plpgsql stable security definer set search_path = public as $$
declare tk text[] := public.sanc_tokens(p_name); sk text[]; vr text[]; ar boolean := p_name ~ U&'[\0621-\064A]';
begin
  if cardinality(tk) = 0 then return; end if;
  sk := array(select public.sanc_sk(t) from unnest(tk) with ordinality u(t, o) order by o); vr := public.sanc_vars(sk);
  return query
  with cand as materialized (select n.entry_id eid, n.id nid, n.name nm, n.toks, n.sks from public.sanction_names n join public.sanction_entries e on e.id = n.entry_id join public.sanction_lists l on l.id = e.list_id and l.status = 'active'
      where n.company_id = p_company and n.vars && vr),
  pr as (select c.eid, c.nid, c.nm, a.o ao, b.o bo, least(length(a.k), 6) aw, least(length(b.k), 6) bw,
      case when a.t = b.t then 1.0 when a.k = b.k then case when ar <> (b.t ~ U&'[\0621-\064A]') then 0.95 else 0.9 end
           when abs(length(a.k) - length(b.k)) <= 1 and (left(a.k, 1) = left(b.k, 1) or right(a.k, 1) = right(b.k, 1)) and public.sanc_one_off(a.k, b.k) then case least(length(a.k), length(b.k)) when 3 then 0.7 when 4 then 0.8 else 0.85 end else 0 end s
      from cand c, unnest(tk, sk) with ordinality a(t, k, o), unnest(c.toks, c.sks) with ordinality b(t, k, o)),
  sa as (select eid, nid, nm, sum(aw) w, sum(aw * s) m from (select pr.eid, pr.nid, pr.nm, ao, max(aw) aw, max(s) s from pr group by 1, 2, 3, 4) x group by 1, 2, 3),
  sb as (select nid, sum(bw) w, sum(bw * s) m from (select pr.nid, bo, max(bw) bw, max(s) s from pr group by 1, 2) x group by 1),
  sc as (select sa.eid, sa.nm, 0.6 * case when sa.w <= sb.w then sa.m / sa.w else sb.m / sb.w end + 0.4 * (sa.m + sb.m) / (sa.w + sb.w) v from sa join sb using (nid))
  select distinct on (sc.eid) sc.eid, sc.nm, round(sc.v, 3) from sc where sc.v >= p_min order by sc.eid, sc.v desc;
end $$;

create or replace function public.sanc_lists_txt(p_company uuid) returns text language sql stable security definer set search_path = public as $$
  select string_agg(name || coalesce(' (' || list_date || ')', ''), '، ' order by name) from public.sanction_lists where company_id = p_company and status = 'active' $$;
-- one party with its owners; returns the new possible matches. A decided match stays decided until the name or the list's entry changes
create or replace function public.sanc_screen(p_company uuid, p_party uuid) returns int language plpgsql security definer set search_path = public as $$
declare pt public.parties; sb record; m record; nw int := 0; t0 timestamptz := clock_timestamp(); th numeric; bc text; k text; ins boolean; unread_ boolean := false;
begin
  select * into pt from public.parties where id = p_party and company_id = p_company; if not found then return 0; end if;
  th := coalesce((select threshold from public.sanction_settings where company_id = p_company), 0.80);
  for sb in select 'party' kd, pt.id id, null::uuid oid, pt.name nm, array_remove(array[pt.name, nullif(btrim(pt.name_en), '')], null) nms, null::date birth, null::text country
            union all select 'owner', o.id, o.id, o.name, array_remove(array[o.name, nullif(btrim(o.name_en), '')], null), o.birth, o.country from public.party_owners o where o.party_id = pt.id loop
    if cardinality(public.sanc_tokens(sb.nm)) = 0 then unread_ := true; end if;
    for m in select distinct on (x.entry_id) x.score, x.name matched, e.*, l.code lcode, l.name lname, l.list_date ldate
               from unnest(sb.nms) n cross join lateral public.sanc_match(p_company, n, th - 0.05) x join public.sanction_entries e on e.id = x.entry_id join public.sanction_lists l on l.id = e.list_id order by x.entry_id, x.score desc loop
      bc := case when sb.birth is null or cardinality(m.years) = 0 then null when extract(year from sb.birth)::int = any(m.years) then 'same'
                 when exists(select 1 from unnest(m.years) y where abs(y - extract(year from sb.birth)) <= 2) then 'near' else 'diff' end;
      continue when m.score < th and bc is distinct from 'same';   -- the same birth year lets a slightly weaker name through; nothing hides a match above the limit
      k := md5(sb.kd || sb.id || '|' || array_to_string(public.sanc_tokens(array_to_string(sb.nms, ' ')), ' ') || '|' || m.lcode || '|' || m.sig);
      insert into public.sanction_hits as h (company_id, party_id, owner_id, subject, party_name, subj_kind, skey, list_code, list_name, list_date, ref, etype, entry_name, matched, birth, countries, note, score, birth_cmp, country_same, last_at)
      values (p_company, pt.id, sb.oid, sb.nm, pt.name, sb.kd, k, m.lcode, m.lname, m.ldate, m.ref, m.etype, m.name, m.matched, m.birth, m.countries, m.note, m.score, bc,
              coalesce(length(btrim(sb.country)) > 2 and position(lower(btrim(sb.country)) in lower(m.countries)) > 0, false), clock_timestamp())
      on conflict (company_id, skey) do update set last_at = clock_timestamp(), is_current = true, score = excluded.score, list_name = excluded.list_name, list_date = excluded.list_date, birth_cmp = excluded.birth_cmp, country_same = excluded.country_same
      returning (xmax = 0) into ins;
      if ins then nw := nw + 1; end if;
    end loop;
  end loop;
  update public.sanction_hits set is_current = false where party_id = pt.id and last_at < t0 and is_current;
  insert into public.sanction_state(party_id, company_id, screened_at, due, lists, unread) values (pt.id, p_company, now(), false, public.sanc_lists_txt(p_company), unread_)
    on conflict (party_id) do update set screened_at = now(), due = false, lists = excluded.lists, unread = excluded.unread;
  return nw;
end $$;
create or replace function public.sanc_pending(p_company uuid, p_lim int) returns setof uuid language sql stable security definer set search_path = public as $$
  select p.id from public.parties p left join public.sanction_state s on s.party_id = p.id
   where p.company_id = p_company and p.active and p.name <> 'عميل نقدي'
     and (s.party_id is null or s.due or s.screened_at is null or s.screened_at < now() - make_interval(days => coalesce((select recheck_days from public.sanction_settings where company_id = p_company), 30)))
   order by s.screened_at nulls first, p.id limit p_lim $$;
create or replace function public.sanc_log(p_company uuid, p_kind text, p_n int, p_hits int) returns void language plpgsql security definer set search_path = public as $$
declare ls text := public.sanc_lists_txt(p_company); who text := case when auth.uid() is null then null else public.signer_name(p_company) end; r bigint;
begin
  if p_n = 0 then return; end if;
  update public.sanction_runs set n = n + p_n, hits = hits + p_hits, ended_at = now() where id = (select max(id) from public.sanction_runs where company_id = p_company and kind = p_kind and lists is not distinct from ls and by_name is not distinct from who and ended_at > now() - interval '30 minutes') returning id into r;
  if r is null then insert into public.sanction_runs(company_id, kind, n, hits, lists, by_name) values (p_company, p_kind, p_n, p_hits, ls, who); end if;
end $$;
create or replace function public.sanc_batch(p_company uuid, p_kind text, p_secs numeric) returns jsonb language plpgsql security definer set search_path = public as $$
declare t0 timestamptz := clock_timestamp(); u uuid; n int := 0; h int := 0;
begin
  if exists(select 1 from public.sanction_lists where company_id = p_company and status = 'active') then
    for u in select public.sanc_pending(p_company, 500) loop
      h := h + public.sanc_screen(p_company, u); n := n + 1;
      exit when clock_timestamp() - t0 > make_interval(secs => p_secs);
    end loop;
    perform public.sanc_log(p_company, p_kind, n, h);
  end if;
  return jsonb_build_object('done', n, 'hits', h, 'left', (select count(*) from public.sanc_pending(p_company, 1000000)));
end $$;
-- a party added or renamed is screened at once (a large import waits for the next run); saving the party never fails or waits for it
create or replace function public.sanc_party_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare c record; u uuid; h int; n int;
begin
  for c in select company_id, array_agg(id) ids from ch x where x.name <> 'عميل نقدي' and exists(select 1 from public.sanction_lists l where l.company_id = x.company_id and l.status = 'active') group by company_id loop
    begin
      if cardinality(c.ids) <= 10 then
        h := 0; n := 0; foreach u in array c.ids loop h := h + public.sanc_screen(c.company_id, u); n := n + 1; end loop;
        perform public.sanc_log(c.company_id, 'add', n, h);
      else update public.sanction_state set due = true where party_id = any(c.ids); end if;
    exception when others then
      begin insert into public.sanction_state(party_id, company_id, due) select x, c.company_id, true from unnest(c.ids) x on conflict (party_id) do update set due = true; exception when others then null; end;
    end;
  end loop;
  return null;
end $$;
create or replace function public.sanc_party_upd() returns trigger language plpgsql security definer set search_path = public as $$
declare c record; u uuid;
begin
  for c in select n.company_id, array_agg(n.id) ids from nw n join od o on o.id = n.id where (n.name, coalesce(n.name_en, ''), n.active) is distinct from (o.name, coalesce(o.name_en, ''), o.active) and n.active
      and exists(select 1 from public.sanction_lists l where l.company_id = n.company_id and l.status = 'active') group by n.company_id loop
    begin
      insert into public.sanction_state(party_id, company_id, due) select x, c.company_id, true from unnest(c.ids) x on conflict (party_id) do update set due = true;
      if cardinality(c.ids) <= 10 then foreach u in array c.ids loop perform public.sanc_screen(c.company_id, u); end loop; end if;
    exception when others then null; end;
  end loop;
  return null;
end $$;
drop trigger if exists zz_sanc_ins on public.parties;
create trigger zz_sanc_ins after insert on public.parties referencing new table as ch for each statement execute function public.sanc_party_trg();
drop trigger if exists zz_sanc_upd on public.parties;
create trigger zz_sanc_upd after update on public.parties referencing new table as nw old table as od for each statement execute function public.sanc_party_upd();

create or replace function public.sanc_need(p_company uuid) returns void language plpgsql stable security definer set search_path = public as $$
begin if p_company is null or p_company not in (select public.sanc_cos()) then raise exception 'غير مصرح: الفحص لمسؤول الالتزام والمالك والمدير المالي' using errcode = '42501'; end if; end $$;
-- the file is read in the browser and sent in parts; the list takes effect only when the last part arrived
create or replace function public.sanction_import_start(p_company uuid, p_code text, p_name text, p_url text, p_file text, p_date date) returns uuid language plpgsql security definer set search_path = public as $$
declare i uuid;
begin
  perform public.sanc_need(p_company);
  if coalesce(p_code, '') !~ '^[a-z0-9_-]{2,40}$' or length(btrim(coalesce(p_name, ''))) not between 2 and 160 then raise exception 'اكتب اسم القائمة'; end if;
  if nullif(btrim(p_url), '') is not null and (btrim(p_url) !~ '^https://' or length(p_url) > 300) then raise exception 'رابط المصدر يبدأ بـ https'; end if;
  if p_date > public.riyadh_today() + 1 then raise exception 'تاريخ القائمة في المستقبل'; end if;
  if (select count(*) from public.sanction_lists where company_id = p_company and status = 'active' and code <> p_code) >= 5 then raise exception 'خمس قوائم على الأكثر'; end if;
  delete from public.sanction_lists where company_id = p_company and status = 'loading';
  insert into public.sanction_lists(company_id, code, name, source_url, file_name, list_date, by_name) values (p_company, p_code, btrim(p_name), nullif(btrim(p_url), ''), left(p_file, 200), p_date, public.signer_name(p_company)) returning id into i;
  return i;
end $$;
-- p_rows: [{ref, type, name, names: [..], birth, years: [..], countries, note}]
create or replace function public.sanction_import_rows(p_list uuid, p_rows jsonb) returns int language plpgsql security definer set search_path = public as $$
declare l public.sanction_lists; x jsonb; e bigint; nm text; seen text[]; tk text[]; sk text[]; n int := 0; k int := 0; mx int;
begin
  select * into l from public.sanction_lists where id = p_list for update;
  perform public.sanc_need(l.company_id);
  if l.status <> 'loading' then raise exception 'انتهى استيراد هذه القائمة'; end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) > 500 then raise exception 'ملف غير مقروء' using errcode = '22023'; end if;
  select coalesce(sum(n_names), 0) into mx from public.sanction_lists where company_id = l.company_id and (id = l.id or (status = 'active' and code <> l.code));
  for x in select r from jsonb_array_elements(p_rows) r loop
    continue when length(btrim(coalesce(x->>'name', ''))) < 2;
    insert into public.sanction_entries(company_id, list_id, ref, etype, name, birth, years, countries, note, sig)
    values (l.company_id, l.id, left(nullif(btrim(coalesce(x->>'ref', '')), ''), 60), case when x->>'type' = 'entity' then 'entity' else 'person' end, left(btrim(x->>'name'), 300), left(nullif(btrim(coalesce(x->>'birth', '')), ''), 200),
      coalesce((select array_agg(distinct y::int) from (select y from jsonb_array_elements_text(case when jsonb_typeof(x->'years') = 'array' then x->'years' else '[]' end) y limit 40) q where y ~ '^(1[89]|20)[0-9]{2}$'), '{}'),
      left(nullif(btrim(coalesce(x->>'countries', '')), ''), 300), left(nullif(btrim(coalesce(x->>'note', '')), ''), 600),
      md5(coalesce(nullif(btrim(x->>'ref'), ''), '') || '|' || (x->>'name') || '|' || coalesce(x->>'names', '') || '|' || coalesce(x->>'birth', ''))) returning id into e;
    n := n + 1; seen := '{}';
    for nm in select btrim(v) from (select x->>'name' v, 0 o union all select a, i::int from jsonb_array_elements_text(case when jsonb_typeof(x->'names') = 'array' then x->'names' else '[]' end) with ordinality t(a, i) limit 60) q where length(btrim(v)) between 2 and 300 order by o loop
      tk := public.sanc_tokens(nm); continue when cardinality(tk) = 0 or array_to_string(tk, ' ') = any(seen);
      seen := seen || array_to_string(tk, ' '); sk := array(select public.sanc_sk(t) from unnest(tk) with ordinality u(t, o) order by o);
      insert into public.sanction_names(company_id, entry_id, name, toks, sks, vars) values (l.company_id, e, nm, tk, sk, public.sanc_vars(sk)); k := k + 1;
    end loop;
  end loop;
  if mx + k > 30000 then raise exception 'القوائم أكبر من الحد (30 ألف اسم للمنشأة)، استورد القائمة التي تلزمك فقط'; end if;
  update public.sanction_lists set n_entries = n_entries + n, n_names = n_names + k where id = l.id;
  return n;
end $$;
create or replace function public.sanction_import_done(p_list uuid, p_expected int) returns jsonb language plpgsql security definer set search_path = public as $$
declare l public.sanction_lists;
begin
  select * into l from public.sanction_lists where id = p_list for update;
  perform public.sanc_need(l.company_id);
  if l.status <> 'loading' then raise exception 'انتهى استيراد هذه القائمة'; end if;
  if l.n_entries = 0 then raise exception 'لا أسماء في الملف'; end if;
  if l.n_entries <> p_expected then raise exception 'لم يصل الملف كاملا (% من %)، أعد الاستيراد', l.n_entries, p_expected; end if;
  delete from public.sanction_entries where list_id in (select id from public.sanction_lists where company_id = l.company_id and code = l.code and status = 'active');
  update public.sanction_lists set status = 'old' where company_id = l.company_id and code = l.code and status = 'active';
  update public.sanction_lists set status = 'active', imported_at = now() where id = l.id;
  update public.sanction_state set due = true where company_id = l.company_id;
  return jsonb_build_object('entries', l.n_entries, 'names', l.n_names, 'left', (select count(*) from public.sanc_pending(l.company_id, 1000000)));
end $$;
create or replace function public.sanction_list_remove(p_list uuid) returns void language plpgsql security definer set search_path = public as $$
declare l public.sanction_lists;
begin
  select * into l from public.sanction_lists where id = p_list for update; perform public.sanc_need(l.company_id);
  if l.status = 'loading' then delete from public.sanction_lists where id = p_list; return; end if;
  delete from public.sanction_entries where list_id = p_list; update public.sanction_lists set status = 'old' where id = p_list;   -- its past use stays in the record
end $$;
create or replace function public.sanction_run(p_company uuid, p_all boolean default false) returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public.sanc_need(p_company);
  if not exists(select 1 from public.sanction_lists where company_id = p_company and status = 'active') then raise exception 'استورد قائمة أولا'; end if;
  if coalesce(p_all, false) then update public.sanction_state set due = true where company_id = p_company; end if;
  return public.sanc_batch(p_company, 'manual', 3);
end $$;
create or replace function public.sanction_decide(p_hit uuid, p_decision text, p_reason text) returns void language plpgsql security definer set search_path = public as $$
declare h public.sanction_hits;
begin
  select * into h from public.sanction_hits where id = p_hit for update; perform public.sanc_need(h.company_id);
  if coalesce(p_decision, '') not in ('false', 'true', 'open') then raise exception 'اختر القرار'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب القرار'; end if;
  insert into public.sanction_decisions(company_id, hit_id, decision, reason, by_name) values (h.company_id, h.id, p_decision, left(btrim(p_reason), 1000), public.signer_name(h.company_id));
  update public.sanction_hits set status = p_decision, reason = left(btrim(p_reason), 1000), decided_by = auth.uid(), decided_name = public.signer_name(h.company_id), decided_at = now() where id = h.id;
end $$;
create or replace function public.sanction_owner_save(p_party uuid, p_id uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare c uuid; i uuid;
begin
  select company_id into c from public.parties where id = p_party; perform public.sanc_need(c);
  if length(btrim(coalesce(p->>'name', ''))) not between 3 and 160 then raise exception 'اكتب اسم المالك'; end if;
  if nullif(p->>'birth', '')::date > public.riyadh_today() then raise exception 'تاريخ الميلاد غير صحيح'; end if;
  if p_id is null then
    if (select count(*) from public.party_owners where party_id = p_party) >= 30 then raise exception 'ثلاثون مالكا للطرف على الأكثر'; end if;
    insert into public.party_owners(company_id, party_id, name, name_en, role, birth, country, share_pct) values (c, p_party, btrim(p->>'name'), nullif(btrim(coalesce(p->>'name_en', '')), ''), nullif(btrim(coalesce(p->>'role', '')), ''), nullif(p->>'birth', '')::date, nullif(btrim(coalesce(p->>'country', '')), ''), nullif(p->>'share', '')::numeric) returning id into i;
  else
    update public.party_owners set name = btrim(p->>'name'), name_en = nullif(btrim(coalesce(p->>'name_en', '')), ''), role = nullif(btrim(coalesce(p->>'role', '')), ''), birth = nullif(p->>'birth', '')::date, country = nullif(btrim(coalesce(p->>'country', '')), ''), share_pct = nullif(p->>'share', '')::numeric where id = p_id and party_id = p_party returning id into i;
    if i is null then raise exception 'المالك غير موجود'; end if;
  end if;
  if exists(select 1 from public.sanction_lists where company_id = c and status = 'active') then perform public.sanc_log(c, 'add', 1, public.sanc_screen(c, p_party)); end if;
  return i;
end $$;
create or replace function public.sanction_owner_delete(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare c uuid;
begin select company_id into c from public.party_owners where id = p_id; perform public.sanc_need(c);
  update public.sanction_hits set is_current = false where owner_id = p_id; delete from public.party_owners where id = p_id; end $$;
create or replace function public.sanction_settings_set(p_company uuid, p_threshold numeric, p_recheck int, p_stale int) returns void language plpgsql security definer set search_path = public as $$
declare old numeric := coalesce((select threshold from public.sanction_settings where company_id = p_company), 0.80);
begin
  perform public.sanc_need(p_company);
  if coalesce(p_threshold, 0) not between 0.70 and 0.99 or coalesce(p_recheck, 0) not between 1 and 365 or coalesce(p_stale, 0) not between 1 and 365 then raise exception 'راجع الأرقام: التشابه من 70 إلى 99، والأيام من 1 إلى 365'; end if;
  insert into public.sanction_settings(company_id, threshold, recheck_days, stale_days) values (p_company, p_threshold, p_recheck, p_stale)
    on conflict (company_id) do update set threshold = excluded.threshold, recheck_days = excluded.recheck_days, stale_days = excluded.stale_days, updated_at = now();
  if old is distinct from p_threshold then update public.sanction_state set due = true where company_id = p_company; end if;
end $$;
create or replace function public.sanction_view(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.sanc_need(p_company);
  return jsonb_build_object(
    'settings', coalesce((select jsonb_build_object('threshold', threshold, 'recheck', recheck_days, 'stale', stale_days) from public.sanction_settings where company_id = p_company), '{"threshold":0.80,"recheck":30,"stale":30}'),
    'lists', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'code', code, 'name', name, 'url', source_url, 'file', file_name, 'date', list_date, 'entries', n_entries, 'names', n_names, 'at', imported_at, 'by', by_name, 'status', status) order by status, imported_at desc)
        from (select * from public.sanction_lists where company_id = p_company and status <> 'loading' order by status, imported_at desc limit 40) q), '[]'),
    'runs', coalesce((select jsonb_agg(jsonb_build_object('kind', kind, 'n', n, 'hits', hits, 'lists', lists, 'by', by_name, 'at', at) order by at desc) from (select * from public.sanction_runs where company_id = p_company order by at desc limit 50) q), '[]'),
    'total', (select count(*) from public.parties where company_id = p_company and active and name <> 'عميل نقدي'), 'left', (select count(*) from public.sanc_pending(p_company, 1000000)),
    'open', (select count(*) from public.sanction_hits where company_id = p_company and status = 'open'), 'confirmed', (select count(*) from public.sanction_hits where company_id = p_company and status = 'true'));
end $$;
create or replace function public.sanction_parties(p_company uuid, p_q text default null, p_off int default 0) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare q text := '%' || replace(replace(replace(btrim(coalesce(p_q, '')), '\', '\\'), '%', '\%'), '_', '\_') || '%';
begin
  perform public.sanc_need(p_company);
  return jsonb_build_object('total', (select count(*) from public.parties where company_id = p_company and active and name <> 'عميل نقدي' and (name ilike q or name_en ilike q)),
    'rows', coalesce((select jsonb_agg(x order by x->>'name') from (select jsonb_build_object('id', p.id, 'name', p.name, 'name_en', p.name_en, 'kind', p.kind, 'at', s.screened_at, 'due', coalesce(s.due, true), 'unread', coalesce(s.unread, false), 'lists', s.lists,
        'open', (select count(*) from public.sanction_hits h where h.party_id = p.id and h.status = 'open'), 'yes', (select count(*) from public.sanction_hits h where h.party_id = p.id and h.status = 'true'),
        'owners', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'name', o.name, 'name_en', o.name_en, 'role', o.role, 'birth', o.birth, 'country', o.country, 'share', o.share_pct) order by o.name) from public.party_owners o where o.party_id = p.id), '[]')) x
      from public.parties p left join public.sanction_state s on s.party_id = p.id where p.company_id = p_company and p.active and p.name <> 'عميل نقدي' and (p.name ilike q or p.name_en ilike q) order by p.name, p.id offset greatest(coalesce(p_off, 0), 0) limit 100) z), '[]'));
end $$;
create or replace function public.sanction_alerts(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select case when p_company in (select public.sanc_cos()) then jsonb_build_object('open', (select count(*) from public.sanction_hits where company_id = p_company and status = 'open'),
    'stale', (select min(l.imported_at)::date from public.sanction_lists l where l.company_id = p_company and l.status = 'active' and l.imported_at < now() - make_interval(days => coalesce((select stale_days from public.sanction_settings where company_id = p_company), 30)))) end $$;
-- the periodic re-check (the scheduled job, every company with a list, within a time limit)
create or replace function public.sanction_jobs_run(p_secs int default 40) returns jsonb language plpgsql security definer set search_path = public as $$
declare c uuid; t0 timestamptz := clock_timestamp(); r jsonb; n int := 0; h int := 0; bad int := 0; lf numeric;
begin
  for c in select distinct l.company_id from public.sanction_lists l join public.company_subscriptions s on s.company_id = l.company_id where l.status = 'active' and public.sub_phase(s) in ('live', 'grace') loop
    lf := p_secs - extract(epoch from clock_timestamp() - t0); exit when lf <= 0;
    begin r := public.sanc_batch(c, 'auto', least(lf, 10)); n := n + (r->>'done')::int; h := h + (r->>'hits')::int; exception when others then bad := bad + 1; end;
  end loop;
  return jsonb_build_object('screened', n, 'hits', h, 'failed', bad);
end $$;
revoke all on function public.sanc_tokens(text), public.sanc_sk(text), public.sanc_vars(text[]), public.sanc_one_off(text, text), public.sanc_match(uuid, text, numeric), public.sanc_lists_txt(uuid), public.sanc_screen(uuid, uuid), public.sanc_pending(uuid, int),
  public.sanc_log(uuid, text, int, int), public.sanc_batch(uuid, text, numeric), public.sanc_party_trg(), public.sanc_party_upd(), public.sanc_need(uuid), public.sanction_jobs_run(int) from public, anon, authenticated;
revoke all on function public.sanction_import_start(uuid, text, text, text, text, date), public.sanction_import_rows(uuid, jsonb), public.sanction_import_done(uuid, int), public.sanction_list_remove(uuid), public.sanction_run(uuid, boolean), public.sanction_decide(uuid, text, text),
  public.sanction_owner_save(uuid, uuid, jsonb), public.sanction_owner_delete(uuid), public.sanction_settings_set(uuid, numeric, int, int), public.sanction_view(uuid), public.sanction_parties(uuid, text, int), public.sanction_alerts(uuid) from public, anon;
grant execute on function public.sanction_import_start(uuid, text, text, text, text, date), public.sanction_import_rows(uuid, jsonb), public.sanction_import_done(uuid, int), public.sanction_list_remove(uuid), public.sanction_run(uuid, boolean), public.sanction_decide(uuid, text, text),
  public.sanction_owner_save(uuid, uuid, jsonb), public.sanction_owner_delete(uuid), public.sanction_settings_set(uuid, numeric, int, int), public.sanction_view(uuid), public.sanction_parties(uuid, text, int), public.sanction_alerts(uuid) to authenticated;

-- phone notifications (push_due runs as each receiver): a site's change for the IT team, possible matches once a day for those who decide (no names)
select public.c57_patch('push_due', E'      union all\n      select ''sig:'' || s.id,', E'      union all\n      select ''web:'' || w.id, case w.kind when ''down'' then ''موقع متوقف'' when ''up'' then ''عاد الموقع للعمل'' else ''شهادة موقع تقترب من نهايتها'' end, wm.name, ''#/webmon''
        from public.web_events w join public.web_monitors wm on wm.id = w.monitor_id join mine on mine.company_id = w.company_id
       where w.at > since and public.tier_ok(w.company_id, ''numow'') and public.it_is_team(w.company_id, u.user_id)
      union all
      select ''snc:'' || h.company_id || '':'' || (h.first_at at time zone ''Asia/Riyadh'')::date, ''تطابق محتمل في قوائم العقوبات'', ''بانتظار قرارك'', ''#/sanctions''
        from public.sanction_hits h join mine on mine.company_id = h.company_id
       where h.status = ''open'' and h.first_at > since and h.company_id in (select public.sanc_cos()) group by 1\n      union all\n      select ''sig:'' || s.id,');

do $$ declare t text; begin
  foreach t in array array['scale_formats', 'oee_reasons', 'oee_shifts', 'oee_stops', 'web_monitors', 'web_checks', 'web_events', 'sanction_settings', 'sanction_lists', 'sanction_entries', 'sanction_names', 'party_owners', 'sanction_state', 'sanction_hits', 'sanction_decisions', 'sanction_runs'] loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
  end loop; end $$;
drop function public.c57_patch(text, text, text, int);
notify pgrst, 'reload schema';
