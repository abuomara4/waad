-- 0331: supply chain — the «غير موجودة» list, group C (subcontracted production, finite scheduling, overhead rates, standard
-- costing, batch certificates, drivers' location and cash on delivery, and the supply-chain indicators on one board).
-- Nothing here states a law or a rate: every figure is a company setting or comes from the company's own records.
--   1. Production at a subcontractor: the materials go to a warehouse that stands for the supplier (stock stays the company's,
--      account 1300), the finished goods come back at the materials' cost + the agreed service price (Dr 1300 / Cr 5191), the
--      supplier's bill debits 5191, so the service ends in the stock; unused materials come back; nothing is closed with stock left there.
--   2. Finite scheduling: every open order, step after step, on each centre's machine hours and workers a day (shared by all orders,
--      by priority then due date), with a Gantt chart; a schedule can be kept as a dated version.
--   3. Overheads at a machine-hour and a labour-hour rate per work centre: each logged time carries its machine and labour hours,
--      the order is charged at those rates (planned or actual minutes), and a report sets what was absorbed against the ledger.
--   4. Standard cost cards per made item (materials, conversion, extra), kept by date; variances per order: material price and
--      usage, conversion efficiency and spending, and the total against the card. A report: nothing is posted.
--   5. Batch quality certificate (certificate of analysis) from a production order: parameters, specification, result, approved
--      by someone other than the preparer; printable.
--   6. Drivers share their location only while they have deliveries out and the company has turned it on; managers see the last
--      position and the day's track.
--   7. Cash on delivery: the amount to collect on the delivery note, what the driver collected, settled by someone else into the
--      cash box or bank with a receipt per note; a shortage or surplus is booked to the company's account (no deduction from pay).
--   8. Indicators: on time and in full, fill rate and stock-outs, count accuracy, unit cost of production and delivery cost per
--      order, and a board with all of them.

-- ================= 0. the settings of this group =================
create table public.scmc_settings (
  company_id uuid primary key references public.companies(id) on delete cascade,
  promise_days int not null default 7 check (promise_days between 0 and 365),      -- an order without a promised date: order date + these days
  otif_grace int not null default 0 check (otif_grace between 0 and 30),
  acc_tol_pct numeric(5,2) not null default 0 check (acc_tol_pct between 0 and 50),
  oh_accounts text[] not null default '{}', deliv_accounts text[] not null default '{}',
  track_on boolean not null default false, track_secs int not null default 120 check (track_secs between 30 and 3600),
  track_keep_days int not null default 30 check (track_keep_days between 1 and 365),   -- drivers' positions older than this are removed by the notify job
  cod_short_acct text not null default '5970',
  updated_by uuid, updated_at timestamptz not null default now(),
  check (cardinality(oh_accounts) <= 30 and cardinality(deliv_accounts) <= 30)
);
create or replace function public.scmc_cfg(p_company uuid) returns public.scmc_settings
language plpgsql stable security definer set search_path = public as $$
declare s public.scmc_settings;
begin
  select * into s from public.scmc_settings where company_id = p_company;
  if not found then
    s.company_id := p_company; s.promise_days := 7; s.otif_grace := 0; s.acc_tol_pct := 0; s.oh_accounts := '{}'; s.deliv_accounts := '{}';
    s.track_on := false; s.track_secs := 120; s.track_keep_days := 30; s.cod_short_acct := '5970'; end if;
  return s;
end $$;
create or replace function public.scmc_accounts(p_company uuid) returns void
language sql security definer set search_path = public as $$
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header) values
    (p_company, '5191', 'تكاليف تصنيع لدى الغير محمّلة', 'Subcontracted manufacturing absorbed', 'exp', '5000', false),
    (p_company, '5970', 'عجز وزيادة الصندوق', 'Cash over and short', 'exp', '5000', false)
  on conflict do nothing
$$;
create or replace function public.scmc_settings_get(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return to_jsonb(public.scmc_cfg(p_company)) - 'updated_by';
end $$;
create or replace function public.scmc_settings_set(p_company uuid, p_doc jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare s public.scmc_settings; oh text[]; dv text[]; sa text;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','finance']), false) then raise exception 'هذا الإعداد للمالك أو الإدارة أو المالية' using errcode = '42501'; end if;
  perform public.scmc_accounts(p_company);
  insert into public.scmc_settings(company_id) values (p_company) on conflict do nothing;
  select * into s from public.scmc_settings where company_id = p_company for update;
  oh := case when p_doc ? 'oh_accounts' then array(select distinct btrim(x) from jsonb_array_elements_text(p_doc->'oh_accounts') x where btrim(x) <> '') else s.oh_accounts end;
  dv := case when p_doc ? 'deliv_accounts' then array(select distinct btrim(x) from jsonb_array_elements_text(p_doc->'deliv_accounts') x where btrim(x) <> '') else s.deliv_accounts end;
  sa := coalesce(nullif(btrim(coalesce(p_doc->>'cod_short_acct', '')), ''), s.cod_short_acct);
  if exists(select 1 from unnest(oh || dv) a where not exists(select 1 from public.accounts c where c.company_id = p_company and c.code = a and not c.is_header and c.type = 'exp')) then
    raise exception 'اختر حسابات مصروفات (غير رئيسية) من دليل الحسابات'; end if;
  if not exists(select 1 from public.accounts c where c.company_id = p_company and c.code = sa and not c.is_header and c.type = 'exp') then raise exception 'حساب العجز والزيادة يكون حساب مصروفات'; end if;
  update public.scmc_settings set
    promise_days = coalesce(nullif(p_doc->>'promise_days', '')::int, s.promise_days), otif_grace = coalesce(nullif(p_doc->>'otif_grace', '')::int, s.otif_grace),
    acc_tol_pct = coalesce(nullif(p_doc->>'acc_tol_pct', '')::numeric, s.acc_tol_pct), oh_accounts = oh, deliv_accounts = dv,
    track_on = coalesce((p_doc->>'track_on')::boolean, s.track_on), track_secs = coalesce(nullif(p_doc->>'track_secs', '')::int, s.track_secs), cod_short_acct = sa,
    track_keep_days = coalesce(nullif(p_doc->>'track_keep_days', '')::int, s.track_keep_days),
    updated_by = (select auth.uid()), updated_at = now()
   where company_id = p_company;
exception when check_violation then raise exception 'قيمة غير صحيحة في الإعدادات: راجع الأيام والنسب';
end $$;
-- cost figures of the ledger: owner, admin, finance, or the journal / reports permission
create or replace function public.scmc_ledger_ok(p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, array['owner','admin','finance']), false) or coalesce(public.fin_can(p_company, 'je'), false) or coalesce(public.fin_can(p_company, 'reports'), false)
$$;

-- ================= 1. production at a subcontractor =================
alter table public.warehouses add column if not exists subcon_party_id uuid references public.parties(id) on delete restrict;
create index if not exists warehouses_subcon on public.warehouses(subcon_party_id);
create table public.subcon_orders (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  party_id uuid not null references public.parties(id),
  item_id uuid not null references public.items(id),
  qty numeric(14,3) not null check (qty > 0),
  price numeric(14,4) not null default 0 check (price >= 0),          -- the agreed service price per unit made
  vat_rate numeric(5,2) not null default 15 check (vat_rate in (0,15)),
  from_wh uuid not null references public.warehouses(id), sub_wh uuid references public.warehouses(id), to_wh uuid not null references public.warehouses(id),
  branch_id uuid references public.branches(id),
  due_on date,
  status text not null default 'draft' check (status in ('draft','sent','partial','received','closed','cancelled')),
  received numeric(14,3) not null default 0 check (received >= 0), rejected numeric(14,3) not null default 0 check (rejected >= 0), billed numeric(14,3) not null default 0 check (billed >= 0),
  note text check (length(note) <= 500), close_reason text check (length(close_reason) <= 300),
  created_by uuid default auth.uid(), by_name text, created_at timestamptz not null default now(),
  unique (company_id, no)
);
create index subcon_orders_co on public.subcon_orders(company_id, status);
create index subcon_orders_party on public.subcon_orders(party_id);
create index subcon_orders_item on public.subcon_orders(item_id);
create index subcon_orders_from on public.subcon_orders(from_wh);
create index subcon_orders_sub on public.subcon_orders(sub_wh);
create index subcon_orders_to on public.subcon_orders(to_wh);
create index subcon_orders_branch on public.subcon_orders(branch_id);
create table public.subcon_lines (
  id bigint generated always as identity primary key,
  sco_id uuid not null references public.subcon_orders(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  item_id uuid not null references public.items(id),
  per_unit numeric(14,6) not null check (per_unit > 0),
  sent numeric(14,3) not null default 0, used numeric(14,3) not null default 0, back numeric(14,3) not null default 0,
  unique (sco_id, item_id), check (used + back <= sent)
);
create index subcon_lines_co on public.subcon_lines(company_id);
create index subcon_lines_item on public.subcon_lines(item_id);
create table public.subcon_events (
  id bigint generated always as identity primary key,
  sco_id uuid not null references public.subcon_orders(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('send','receive','return','bill','close','cancel')),
  date date not null, qty numeric(14,3), value numeric(14,2), detail jsonb, ref_id uuid, entry_id uuid,
  by_name text, by_user uuid default auth.uid(), at timestamptz not null default now()
);
create index subcon_events_sco on public.subcon_events(sco_id);
create index subcon_events_co on public.subcon_events(company_id);

create or replace function public.subcon_reader(p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.fin_can(p_company, 'stock'), false) or coalesce(public.fin_can(p_company, 'purch'), false)
$$;
-- the warehouse that stands for the supplier (one per supplier and branch); inactive warehouses are not reused
create or replace function public.subcon_wh(p_company uuid, p_party uuid, p_branch uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare w uuid; pn text;
begin
  select id into w from public.warehouses where company_id = p_company and subcon_party_id = p_party and branch_id is not distinct from p_branch and active limit 1;
  if w is not null then return w; end if;
  select name into pn from public.parties where id = p_party;
  insert into public.warehouses(company_id, code, name, branch_id, subcon_party_id)
  values (p_company, 'SC' || public.pad_no((select count(*)::int + 1 from public.warehouses where company_id = p_company and subcon_party_id is not null), 3), left('لدى المصنّع: ' || pn, 120), p_branch, p_party)
  returning id into w;
  return w;
end $$;
create or replace function public.subcon_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare sid uuid := nullif(p_doc->>'id', '')::uuid; s public.subcon_orders; it public.items; pid uuid := nullif(p_doc->>'party', '')::uuid; iid uuid := nullif(p_doc->>'item', '')::uuid;
  q numeric := nullif(p_doc->>'qty', '')::numeric; fw uuid := nullif(p_doc->>'from', '')::uuid; tw uuid := nullif(p_doc->>'to', '')::uuid; br uuid; l jsonb; b public.boms; ci public.items; n int := 0;
begin
  if not coalesce(public.subcon_reader(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if sid is not null then
    select * into s from public.subcon_orders where id = sid and company_id = p_company for update;
    if not found or not coalesce(public.wh_ok(s.from_wh), false) then raise exception 'أمر التصنيع لدى الغير غير موجود'; end if;
    if s.status <> 'draft' then raise exception 'يُعدَّل الأمر قبل إرسال المواد'; end if;
  end if;
  if not exists(select 1 from public.parties where id = pid and company_id = p_company and kind = 'supplier') then raise exception 'اختر المورد (المصنّع)'; end if;
  select * into it from public.items where id = iid and company_id = p_company and type = 'stock';
  if not found then raise exception 'اختر الصنف المصنوع (صنف مخزني)'; end if;
  if it.track_serial then raise exception 'الصنف يتتبع أرقاما تسلسلية، ولا يُصنع لدى الغير هنا بعد'; end if;
  if q is null or q <= 0 then raise exception 'أدخل الكمية'; end if;
  if coalesce(nullif(p_doc->>'price', '')::numeric, 0) < 0 then raise exception 'السعر لا يكون سالبا'; end if;
  if (select count(*) from public.warehouses w where w.id in (fw, tw) and w.company_id = p_company and w.active and not w.is_transit and w.subcon_party_id is null) <> (array[2, 1])[(fw is not distinct from tw)::int + 1]
     or not coalesce(public.wh_ok(fw), false) or not coalesce(public.wh_ok(tw), false) then raise exception 'اختر مستودع الصرف ومستودع الاستلام'; end if;
  select branch_id into br from public.warehouses where id = fw;
  if sid is null then
    insert into public.subcon_orders(company_id, no, party_id, item_id, qty, price, vat_rate, from_wh, to_wh, branch_id, due_on, note, by_name)
    values (p_company, public.next_doc_no(p_company, 'SCO'), pid, iid, q, coalesce(nullif(p_doc->>'price', '')::numeric, 0), coalesce(nullif(p_doc->>'vat', '')::numeric, 15), fw, tw, br,
            nullif(p_doc->>'due', '')::date, nullif(left(btrim(coalesce(p_doc->>'note', '')), 500), ''), public.signer_name(p_company)) returning id into sid;
  else
    update public.subcon_orders set party_id = pid, item_id = iid, qty = q, price = coalesce(nullif(p_doc->>'price', '')::numeric, 0), vat_rate = coalesce(nullif(p_doc->>'vat', '')::numeric, 15),
      from_wh = fw, to_wh = tw, branch_id = br, due_on = nullif(p_doc->>'due', '')::date, note = nullif(left(btrim(coalesce(p_doc->>'note', '')), 500), '') where id = sid;
  end if;
  if jsonb_array_length(coalesce(p_doc->'lines', '[]')) = 0 and exists(select 1 from public.subcon_lines where sco_id = sid) then null;   -- an edit without a list keeps the materials
  elsif jsonb_array_length(coalesce(p_doc->'lines', '[]')) = 0 then
    -- from the bill of materials: quantity per unit made, with its scrap
    select * into b from public.boms where company_id = p_company and item_id = iid;
    if not found then raise exception 'أضف المواد المرسلة أو عرّف مكوّنات الصنف'; end if;
    insert into public.subcon_lines(sco_id, company_id, item_id, per_unit)
    select sid, p_company, bl.item_id, round(sum(bl.qty * (1 + bl.scrap_pct / 100) / b.output_qty), 6) from public.bom_lines bl where bl.bom_id = b.id group by bl.item_id;
  else
    for l in select * from jsonb_array_elements(p_doc->'lines') loop
      select * into ci from public.items where id = nullif(l->>'item', '')::uuid and company_id = p_company and type = 'stock';
      if not found then raise exception 'المادة غير موجودة أو ليست مخزنية'; end if;
      if ci.id = iid then raise exception 'الصنف المصنوع لا يكون من مواده'; end if;
      if coalesce(nullif(l->>'per_unit', '')::numeric, 0) <= 0 then raise exception 'أدخل كمية المادة لكل وحدة'; end if;
      -- a draft's quantity is set again; a material once listed stays (cancel the order to drop it)
      insert into public.subcon_lines(sco_id, company_id, item_id, per_unit) values (sid, p_company, ci.id, round((l->>'per_unit')::numeric, 6))
        on conflict (sco_id, item_id) do update set per_unit = excluded.per_unit;
    end loop;
  end if;
  select count(*) into n from public.subcon_lines where sco_id = sid;
  if n = 0 then raise exception 'أضف مادة واحدة على الأقل'; end if;
  if exists(select 1 from public.subcon_lines l join public.items i on i.id = l.item_id where l.sco_id = sid and (i.track_serial or i.id = iid)) then raise exception 'مادة تتبع أرقاما تسلسلية لا تُرسل للتصنيع لدى الغير هنا بعد'; end if;
  return sid;
end $$;
-- send materials: a normal transfer to the supplier's warehouse (the stock stays the company's)
create or replace function public.subcon_send(p_id uuid, p_lines jsonb, p_date date default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.subcon_orders; l jsonb; tid uuid; d date := coalesce(p_date, public.riyadh_today()); ln public.subcon_lines; tl jsonb := '[]';
begin
  select * into s from public.subcon_orders where id = p_id;
  if not found or not coalesce(public.fin_can(s.company_id, 'stock'), false) or not coalesce(public.wh_ok(s.from_wh), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.stock_lock(s.company_id);
  select * into s from public.subcon_orders where id = p_id for update;
  if s.status not in ('draft','sent','partial') then raise exception 'الأمر لا يقبل إرسال مواد'; end if;
  for l in select * from jsonb_array_elements(coalesce(p_lines, '[]')) loop
    continue when coalesce(nullif(l->>'qty', '')::numeric, 0) = 0;
    if (l->>'qty')::numeric < 0 then raise exception 'الكمية أكبر من صفر'; end if;
    select * into ln from public.subcon_lines where sco_id = s.id and item_id = nullif(l->>'item', '')::uuid;
    if not found then raise exception 'المادة ليست من مواد هذا الأمر'; end if;
    tl := tl || jsonb_build_array(jsonb_build_object('item', ln.item_id, 'qty', (l->>'qty')::numeric, 'batch', l->>'batch', 'expiry', l->>'expiry'));
  end loop;
  if jsonb_array_length(tl) = 0 then raise exception 'أدخل الكميات المرسلة'; end if;
  if s.sub_wh is null then
    s.sub_wh := public.subcon_wh(s.company_id, s.party_id, s.branch_id);
    update public.subcon_orders set sub_wh = s.sub_wh where id = s.id;
  end if;
  perform set_config('waad.trq', s.id::text, true);   -- not a branch transfer: the transfer-request rule (0321) does not apply
  tid := public.stock_transfer(s.company_id, jsonb_build_object('from', s.from_wh, 'to', s.sub_wh, 'date', d, 'two_step', false, 'note', 'مواد للتصنيع لدى الغير ' || s.no, 'lines', tl));
  perform set_config('waad.trq', '', true);
  update public.subcon_lines x set sent = x.sent + (t->>'qty')::numeric from jsonb_array_elements(tl) t where x.sco_id = s.id and x.item_id = (t->>'item')::uuid;
  update public.subcon_orders set status = case when status = 'draft' then 'sent' else status end where id = s.id;
  insert into public.subcon_events(sco_id, company_id, kind, date, detail, ref_id, by_name) values (s.id, s.company_id, 'send', d, tl, tid, public.signer_name(s.company_id));
  return tid;
end $$;
-- one item out of a warehouse at its cost, batch by batch for dated items (nearest expiry first, never an expired or held batch)
create or replace function public.scmc_out(p_company uuid, p_item uuid, p_wh uuid, p_qty numeric, p_date date, p_src uuid, p_note text) returns numeric
language plpgsql security definer set search_path = public as $$
declare it public.items; lft numeric := p_qty; t numeric; v numeric; tot numeric := 0; r record;
begin
  select * into it from public.items where id = p_item;
  if it.track_expiry then
    for r in select sb.batch, sb.expiry, sb.qty - coalesce((select sum(h.qty_left) from public.stock_holds h where h.item_id = sb.item_id and h.warehouse_id = sb.warehouse_id and h.status = 'open' and h.batch is not distinct from sb.batch and h.expiry is not distinct from sb.expiry), 0) fr
               from public.stock_batches sb where sb.item_id = p_item and sb.warehouse_id = p_wh and sb.qty > 0 and (sb.expiry is null or sb.expiry >= p_date) order by sb.expiry nulls last, sb.id loop
      exit when lft <= 0;
      t := least(r.fr, lft); continue when t <= 0;
      v := public.stock_cost_out(p_item, p_wh, t);
      insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, batch, expiry, note) values (p_company, p_item, p_wh, p_date, -t, -v, 'production', p_src, r.batch, r.expiry, p_note);
      tot := tot + v; lft := lft - t;
    end loop;
    if lft > 0 then raise exception 'لا توجد دفعة صالحة كافية من «%» لدى المصنّع', it.name; end if;
    return tot;
  end if;
  v := public.stock_cost_out(p_item, p_wh, p_qty);
  insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note) values (p_company, p_item, p_wh, p_date, -p_qty, -v, 'production', p_src, p_note);
  return v;
end $$;
-- receive made goods: the materials they used leave the supplier's warehouse, the goods enter at materials + service
create or replace function public.subcon_receive(p_id uuid, p_doc jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.subcon_orders; it public.items; g numeric := coalesce(nullif(p_doc->>'good', '')::numeric, 0); rj numeric := coalesce(nullif(p_doc->>'rejected', '')::numeric, 0);
  d date := coalesce(nullif(p_doc->>'date', '')::date, public.riyadh_today()); ln record; need numeric; mat numeric := 0; svc numeric; eid uuid; bt text; bx date;
begin
  select * into s from public.subcon_orders where id = p_id;
  if not found or not coalesce(public.fin_can(s.company_id, 'stock'), false) or not coalesce(public.wh_ok(s.from_wh), false) or not coalesce(public.wh_ok(s.to_wh), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.stock_lock(s.company_id);
  select * into s from public.subcon_orders where id = p_id for update;
  if s.status not in ('sent','partial') then raise exception 'أرسل المواد قبل الاستلام'; end if;
  if g < 0 or rj < 0 or g + rj <= 0 then raise exception 'أدخل الكمية السليمة أو المرفوضة'; end if;
  if s.received + s.rejected + g + rj > s.qty * 1.1 then raise exception 'الكمية أكثر من المطلوب (%)', s.qty; end if;
  if d > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  select * into it from public.items where id = s.item_id;
  bt := left(nullif(btrim(coalesce(p_doc->>'batch', '')), ''), 60); bx := nullif(p_doc->>'expiry', '')::date;
  if it.track_expiry then
    bt := coalesce(bt, s.no); bx := coalesce(bx, case when it.shelf_days is not null then d + it.shelf_days end);
    if g > 0 and (bx is null or bx <= d) then raise exception 'أدخل تاريخ صلاحية بعد تاريخ الاستلام'; end if;
  else bx := null; end if;
  for ln in select l.*, i.name iname from public.subcon_lines l join public.items i on i.id = l.item_id where l.sco_id = s.id order by l.id loop
    need := round(ln.per_unit * (g + rj), 3);
    continue when need <= 0;
    if need > ln.sent - ln.used - ln.back + 0.0005 then raise exception 'المرسل من «%» لا يكفي: المتبقي لدى المصنّع % والمطلوب %', ln.iname, ln.sent - ln.used - ln.back, need; end if;
    mat := mat + public.scmc_out(s.company_id, ln.item_id, s.sub_wh, need, d, s.id, 'استهلاك التصنيع لدى الغير ' || s.no);
    update public.subcon_lines set used = used + need where id = ln.id;
  end loop;
  svc := round(s.price * g, 2);
  perform public.scmc_accounts(s.company_id);
  if g > 0 then
    insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, batch, expiry, note)
    values (s.company_id, s.item_id, s.to_wh, d, g, mat + svc, 'production', s.id, bt, bx, 'استلام من التصنيع لدى الغير ' || s.no);
    if svc > 0 then eid := public.post_journal(s.company_id, d, 'خدمة تصنيع لدى الغير — ' || s.no, 'production', s.id,
      jsonb_build_array(jsonb_build_object('a', '1300', 'd', svc), jsonb_build_object('a', '5191', 'c', svc))); end if;
  elsif mat > 0 then
    -- everything came back rejected: the materials are a loss
    perform public.supply_accounts(s.company_id);
    eid := public.post_journal(s.company_id, d, 'مواد تالفة في التصنيع لدى الغير — ' || s.no, 'production', s.id,
      jsonb_build_array(jsonb_build_object('a', '5140', 'd', mat), jsonb_build_object('a', '1300', 'c', mat)));
  end if;
  update public.subcon_orders set received = received + g, rejected = rejected + rj,
    status = case when received + rejected + g + rj >= qty then 'received' else 'partial' end where id = s.id;
  insert into public.subcon_events(sco_id, company_id, kind, date, qty, value, detail, entry_id, by_name)
  values (s.id, s.company_id, 'receive', d, g, mat + svc, jsonb_build_object('rejected', rj, 'material', mat, 'service', svc, 'batch', bt, 'expiry', bx), eid, public.signer_name(s.company_id));
  return jsonb_build_object('material', mat, 'service', svc, 'unit_cost', case when g > 0 then round((mat + svc) / g, 4) end);
end $$;
-- unused materials back from the supplier
create or replace function public.subcon_return(p_id uuid, p_lines jsonb, p_date date default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.subcon_orders; l jsonb; ln public.subcon_lines; tl jsonb := '[]'; tid uuid; d date := coalesce(p_date, public.riyadh_today());
begin
  select * into s from public.subcon_orders where id = p_id;
  if not found or not coalesce(public.fin_can(s.company_id, 'stock'), false) or not coalesce(public.wh_ok(s.from_wh), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.stock_lock(s.company_id);
  select * into s from public.subcon_orders where id = p_id for update;
  if s.sub_wh is null or s.status in ('draft','closed','cancelled') then raise exception 'لا توجد مواد لدى المصنّع'; end if;
  for l in select * from jsonb_array_elements(coalesce(p_lines, '[]')) loop
    continue when coalesce(nullif(l->>'qty', '')::numeric, 0) = 0;
    select * into ln from public.subcon_lines where sco_id = s.id and item_id = nullif(l->>'item', '')::uuid;
    if not found then raise exception 'المادة ليست من مواد هذا الأمر'; end if;
    if (l->>'qty')::numeric < 0 or (l->>'qty')::numeric > ln.sent - ln.used - ln.back + 0.0005 then raise exception 'المتبقي لدى المصنّع %', ln.sent - ln.used - ln.back; end if;
    tl := tl || jsonb_build_array(jsonb_build_object('item', ln.item_id, 'qty', (l->>'qty')::numeric));
  end loop;
  if jsonb_array_length(tl) = 0 then raise exception 'أدخل الكميات المرتجعة'; end if;
  perform set_config('waad.trq', s.id::text, true);
  tid := public.stock_transfer(s.company_id, jsonb_build_object('from', s.sub_wh, 'to', s.from_wh, 'date', d, 'two_step', false, 'note', 'مرتجع مواد من التصنيع لدى الغير ' || s.no, 'lines', tl));
  perform set_config('waad.trq', '', true);
  update public.subcon_lines x set back = x.back + (t->>'qty')::numeric from jsonb_array_elements(tl) t where x.sco_id = s.id and x.item_id = (t->>'item')::uuid;
  insert into public.subcon_events(sco_id, company_id, kind, date, detail, ref_id, by_name) values (s.id, s.company_id, 'return', d, tl, tid, public.signer_name(s.company_id));
  return tid;
end $$;
-- the supplier's bill for what was received and not billed yet (account 5191, so the service ends in the stock)
create or replace function public.subcon_bill(p_id uuid, p_ref text, p_date date default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.subcon_orders; q numeric; bid uuid; d date := coalesce(p_date, public.riyadh_today());
begin
  select * into s from public.subcon_orders where id = p_id;
  if not found or not coalesce(public.fin_can(s.company_id, 'purch'), false) or not (s.branch_id is null or coalesce(public.branch_ok(s.company_id, s.branch_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into s from public.subcon_orders where id = p_id for update;
  q := s.received - s.billed;
  if q <= 0 then raise exception 'لا توجد كمية مستلمة غير مفوترة'; end if;
  if s.price <= 0 then raise exception 'الأمر بلا سعر خدمة'; end if;
  perform public.scmc_accounts(s.company_id);
  bid := public.post_purchase_bill_wh(s.company_id, jsonb_build_object('party', s.party_id, 'ref', nullif(btrim(coalesce(p_ref, '')), ''), 'date', d, 'warehouse', s.to_wh,
    'note', 'تصنيع لدى الغير ' || s.no, 'lines', jsonb_build_array(jsonb_build_object('account', '5191', 'qty', 1, 'price', round(q * s.price, 2), 'vat', s.vat_rate,
      'desc', 'خدمة تصنيع ' || s.no || ' — ' || q || ' × ' || s.price))));
  update public.subcon_orders set billed = billed + q where id = s.id;
  insert into public.subcon_events(sco_id, company_id, kind, date, qty, value, ref_id, by_name) values (s.id, s.company_id, 'bill', d, q, round(q * s.price, 2), bid, public.signer_name(s.company_id));
  return bid;
end $$;
-- close (nothing left at the supplier) or cancel (nothing sent)
create or replace function public.subcon_close(p_id uuid, p_cancel boolean, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare s public.subcon_orders;
begin
  select * into s from public.subcon_orders where id = p_id;
  if not found or not coalesce(public.fin_can(s.company_id, 'stock'), false) or not coalesce(public.wh_ok(s.from_wh), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into s from public.subcon_orders where id = p_id for update;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  if s.status in ('closed','cancelled') then raise exception 'الأمر مقفل'; end if;
  if p_cancel then
    if exists(select 1 from public.subcon_lines where sco_id = s.id and sent > 0) then raise exception 'أُرسلت مواد: أعدها ثم أقفل الأمر'; end if;
  else
    if exists(select 1 from public.subcon_lines where sco_id = s.id and sent - used - back > 0.0005) then raise exception 'مواد ما زالت لدى المصنّع: أعدها أو استلم ما صُنع منها'; end if;
    if s.received > s.billed and s.price > 0 then raise exception 'سجّل فاتورة المورد عن الكمية المستلمة أولا'; end if;
  end if;
  update public.subcon_orders set status = case when p_cancel then 'cancelled' else 'closed' end, close_reason = left(btrim(p_reason), 300) where id = s.id;
  insert into public.subcon_events(sco_id, company_id, kind, date, detail, by_name) values (s.id, s.company_id, case when p_cancel then 'cancel' else 'close' end, public.riyadh_today(), jsonb_build_object('reason', left(btrim(p_reason), 300)), public.signer_name(s.company_id));
end $$;
create or replace function public.subcon_view(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.subcon_orders; pv boolean;
begin
  select * into s from public.subcon_orders where id = p_id;
  if not found or not coalesce(public.subcon_reader(s.company_id), false) or not (s.branch_id is null or coalesce(public.branch_ok(s.company_id, s.branch_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  pv := coalesce(public.fin_can(s.company_id, 'purch'), false) or coalesce(public.fin_can(s.company_id, 'stock'), false);
  return to_jsonb(s) || jsonb_build_object('supplier', (select name from public.parties where id = s.party_id), 'item', (select jsonb_build_object('code', code, 'name', name, 'unit', unit, 'track_expiry', track_expiry) from public.items where id = s.item_id),
    'from_name', (select name from public.warehouses where id = s.from_wh), 'to_name', (select name from public.warehouses where id = s.to_wh), 'sub_name', (select name from public.warehouses where id = s.sub_wh),
    'lines', coalesce((select jsonb_agg(jsonb_build_object('item', l.item_id, 'code', i.code, 'name', i.name, 'unit', i.unit, 'per_unit', l.per_unit, 'plan', round(l.per_unit * s.qty, 3), 'sent', l.sent, 'used', l.used, 'back', l.back,
        'there', l.sent - l.used - l.back, 'avail', case when pv then public.wh_free(l.item_id, s.from_wh) end) order by i.code) from public.subcon_lines l join public.items i on i.id = l.item_id where l.sco_id = s.id), '[]'),
    'events', coalesce((select jsonb_agg(to_jsonb(e) - 'by_user' - 'company_id' order by e.at) from public.subcon_events e where e.sco_id = s.id), '[]'));
end $$;

-- ================= 2. finite scheduling and 3. overhead rates (work centres and routings) =================
alter table public.work_centers add column if not exists crew_avail numeric(6,2) check (crew_avail is null or crew_avail > 0),   -- workers at the centre on a day (null = not limited)
  add column if not exists oh_mach numeric(12,4) not null default 0 check (oh_mach >= 0),   -- overhead per machine hour
  add column if not exists oh_lab numeric(12,4) not null default 0 check (oh_lab >= 0);     -- overhead per labour hour
alter table public.routing_steps add column if not exists crew numeric(6,2) not null default 1 check (crew > 0),
  add column if not exists machines numeric(6,2) not null default 1 check (machines >= 0);
alter table public.production_orders add column if not exists due_on date, add column if not exists sched_prio int not null default 0 check (sched_prio between 0 and 9);
alter table public.mo_op_costs add column if not exists oh_rate numeric(12,4) not null default 0, add column if not exists mach_h numeric(12,4) not null default 0, add column if not exists lab_h numeric(12,4) not null default 0;
-- every logged time carries its machine and labour hours and the overhead per logged hour, at the rates of that day
create or replace function public.mo_op_oh() returns trigger language plpgsql security definer set search_path = public as $$
declare l public.mo_op_logs; s public.routing_steps; w public.work_centers; h numeric;
begin
  select * into l from public.mo_op_logs where id = new.log_id;
  select * into s from public.routing_steps where id = l.step_id;
  if s.id is null or coalesce(l.minutes, 0) <= 0 then return new; end if;
  select * into w from public.work_centers where id = s.work_center_id;
  h := l.minutes / 60.0;
  if l.employee_id is not null then new.lab_h := round(h, 4); new.mach_h := round(h * s.machines / s.crew, 4);   -- one person's time
  else new.lab_h := round(h * s.crew, 4); new.mach_h := round(h * s.machines, 4); end if;
  new.oh_rate := round((new.mach_h * w.oh_mach + new.lab_h * w.oh_lab) / h, 4);
  return new;
end $$;
create trigger mo_op_oh before insert on public.mo_op_costs for each row execute function public.mo_op_oh();
-- the operations' cost of an order now includes the overheads (rates 0 = as before)
create or replace function public.mo_routing_cost(p_mo uuid, p_src text) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare o public.production_orders; b public.boms;
begin
  select * into o from public.production_orders where id = p_mo; select * into b from public.boms where company_id = o.company_id and item_id = o.item_id;
  if p_src = 'planned' then return coalesce((select round(sum(s.minutes * o.qty / b.output_qty / 60 * (w.cost_per_hour + s.machines * w.oh_mach + s.crew * w.oh_lab)), 2)
      from public.routing_steps s join public.work_centers w on w.id = s.work_center_id where s.bom_id = b.id), 0); end if;
  return coalesce((select round(sum(l.minutes / 60 * (c.center_rate + c.labor_rate + c.oh_rate)), 2) from public.mo_op_logs l join public.mo_op_costs c on c.log_id = l.id where l.mo_id = p_mo and l.voided_at is null), 0);
end $$;
create table public.mfg_sched_runs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  days int not null, note text check (length(note) <= 300), data jsonb not null, late int not null default 0,
  by_name text, created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index mfg_sched_runs_co on public.mfg_sched_runs(company_id, created_at desc);
-- finite capacity: orders by priority, then due date, then planned date; each step on its centre's free machine hours and
-- workers that day (shared by every order); a step starts on or after the day the step before it ended
create or replace function public.mfg_finite(p_company uuid, p_days int default 30) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare st public.supply_settings := public.supply_cfg(p_company); td date := public.riyadh_today(); nd int := least(greatest(coalesce(p_days, 30), 7), 180);
  o record; s record; d date; h numeric; t numeric; um numeric; ul numeric; lc numeric; k text; mm jsonb := '{}'; ll jsonb := '{}'; ops jsonb := '[]'; ords jsonb := '[]'; fst date; lst date; n int; vis boolean; late int := 0; beyond boolean;
begin
  if not coalesce(public.fin_can(p_company, 'stock'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  for o in select m.*, b.id bom, b.output_qty oq, i.name iname from public.production_orders m join public.boms b on b.company_id = m.company_id and b.item_id = m.item_id join public.items i on i.id = m.item_id
            where m.company_id = p_company and m.status in ('planned','open','in_progress') order by m.sched_prio desc, coalesce(m.due_on, m.planned_date), m.planned_date, m.no loop
    vis := o.warehouse_id is null or coalesce(public.wh_ok(o.warehouse_id), false);
    d := greatest(o.planned_date, td); fst := null; lst := null; beyond := false;
    for s in select x.*, w.hours_per_day hd, w.crew_avail ca, greatest(x.minutes * o.qty / o.oq - coalesce((select sum(l.minutes) from public.mo_op_logs l where l.mo_id = o.id and l.step_id = x.id and l.voided_at is null), 0), 0) / 60 hrs
               from public.routing_steps x join public.work_centers w on w.id = x.work_center_id where x.bom_id = o.bom order by x.seq loop
      h := s.hrs; n := 0;
      while h > 0.004 and n < 2000 loop
        n := n + 1;
        if d > td + nd then beyond := true; exit; end if;
        if not (extract(dow from d)::int = any(st.mfg_days)) or exists(select 1 from public.holidays x where x.company_id = p_company and x.day = d and x.branch_ids is null) or coalesce(s.hd, 0) <= 0 then d := d + 1; continue; end if;
        k := s.work_center_id || '|' || d; um := coalesce((mm->>k)::numeric, 0); ul := coalesce((ll->>k)::numeric, 0);
        lc := case when s.ca is null then null else s.ca * s.hd end;   -- labour hours of the centre that day
        t := least(h, s.hd - um, case when lc is null then h else (lc - ul) / s.crew end);
        if t <= 0.004 then d := d + 1; continue; end if;
        mm := jsonb_set(mm, array[k], to_jsonb(um + t)); ll := jsonb_set(ll, array[k], to_jsonb(ul + t * s.crew));
        if vis then ops := ops || jsonb_build_array(jsonb_build_object('mo', o.id, 'no', o.no, 'item', o.iname, 'step', s.name, 'center', s.work_center_id, 'day', d, 'h', round(t, 2))); end if;
        fst := coalesce(fst, d); lst := d; h := h - t;
      end loop;
      exit when beyond;
    end loop;
    if vis then
      if (o.due_on is not null and (beyond or lst > o.due_on)) then late := late + 1; end if;
      ords := ords || jsonb_build_array(jsonb_build_object('id', o.id, 'no', o.no, 'item', o.iname, 'qty', o.qty, 'status', o.status, 'planned', o.planned_date, 'due', o.due_on, 'prio', o.sched_prio,
        'start', fst, 'end', lst, 'beyond', beyond, 'late', o.due_on is not null and (beyond or lst > o.due_on)));
    end if;
  end loop;
  return jsonb_build_object('from', td, 'days', nd, 'late', late,
    'centers', coalesce((select jsonb_agg(jsonb_build_object('id', w.id, 'code', w.code, 'name', w.name, 'hd', w.hours_per_day, 'crew', w.crew_avail) order by w.code) from public.work_centers w where w.company_id = p_company and w.active), '[]'),
    'load', coalesce((select jsonb_agg(jsonb_build_object('center', split_part(e.key, '|', 1), 'day', split_part(e.key, '|', 2), 'h', round(e.value::text::numeric, 2))) from jsonb_each(mm) e), '[]'),
    'ops', ops, 'orders', ords);
end $$;
create or replace function public.mfg_sched_save(p_company uuid, p_days int, p_note text) returns uuid
language plpgsql security definer set search_path = public as $$
declare r jsonb; i uuid;
begin
  if not coalesce(public.fin_can(p_company, 'stock'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.need_all_branches(p_company);   -- a kept schedule is the whole factory's
  r := public.mfg_finite(p_company, p_days);
  insert into public.mfg_sched_runs(company_id, days, note, data, late, by_name) values (p_company, (r->>'days')::int, nullif(left(btrim(coalesce(p_note, '')), 300), ''), r, (r->>'late')::int, public.signer_name(p_company)) returning id into i;
  return i;
end $$;
create or replace function public.mo_sched_set(p_mo uuid, p_due date, p_prio int) returns void
language plpgsql security definer set search_path = public as $$
declare o public.production_orders;
begin
  select * into o from public.production_orders where id = p_mo;
  if not found or not coalesce(public.fin_can(o.company_id, 'stock'), false) or not (o.warehouse_id is null or coalesce(public.wh_ok(o.warehouse_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.status not in ('planned','open','in_progress') then raise exception 'الأمر ليس مفتوحا'; end if;
  if coalesce(p_prio, 0) not between 0 and 9 then raise exception 'الأولوية من 0 إلى 9'; end if;
  if p_due is not null and p_due < o.planned_date then raise exception 'موعد التسليم بعد تاريخ الأمر'; end if;
  update public.production_orders set due_on = p_due, sched_prio = coalesce(p_prio, 0) where id = p_mo;
end $$;
-- overheads absorbed by the logged hours against what the ledger's overhead accounts really took
create or replace function public.mfg_oh_report(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare cfg public.scmc_settings := public.scmc_cfg(p_company); act numeric; ab numeric; rows jsonb;
begin
  if not coalesce(public.scmc_ledger_ok(p_company), false) then raise exception 'تقرير التكاليف للمالية' using errcode = '42501'; end if;
  perform public.need_all_branches(p_company);
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 400 then raise exception 'اختر فترة لا تزيد على 400 يوم'; end if;
  select coalesce(jsonb_agg(x order by x->>'code'), '[]') into rows from (
    select jsonb_build_object('center', w.id, 'code', w.code, 'name', w.name, 'oh_mach', w.oh_mach, 'oh_lab', w.oh_lab,
      'mach_h', round(coalesce(sum(c.mach_h), 0), 2), 'lab_h', round(coalesce(sum(c.lab_h), 0), 2),
      'absorbed', round(coalesce(sum(l.minutes / 60 * c.oh_rate), 0), 2)) x
      from public.work_centers w left join public.routing_steps s on s.work_center_id = w.id
      left join public.mo_op_logs l on l.step_id = s.id and l.voided_at is null and l.worked_on between p_from and p_to
      left join public.mo_op_costs c on c.log_id = l.id
     where w.company_id = p_company group by w.id, w.code, w.name, w.oh_mach, w.oh_lab) q;
  select coalesce(sum((r->>'absorbed')::numeric), 0) into ab from jsonb_array_elements(rows) r;
  select coalesce(sum(jl.debit - jl.credit), 0) into act from public.journal_lines jl join public.journal_entries e on e.id = jl.entry_id
   where e.company_id = p_company and e.date between p_from and p_to and jl.account_code = any(cfg.oh_accounts);
  return jsonb_build_object('rows', rows, 'absorbed', ab, 'actual', case when cardinality(cfg.oh_accounts) > 0 then act end, 'accounts', to_jsonb(cfg.oh_accounts),
    'under', case when cardinality(cfg.oh_accounts) > 0 then act - ab end,
    'mach_h', (select coalesce(sum((r->>'mach_h')::numeric), 0) from jsonb_array_elements(rows) r), 'lab_h', (select coalesce(sum((r->>'lab_h')::numeric), 0) from jsonb_array_elements(rows) r));
end $$;

-- ================= 4. standard cost cards and variances =================
create table public.std_cost_cards (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  item_id uuid not null references public.items(id),
  valid_from date not null, valid_to date,
  material numeric(14,4) not null default 0, conversion numeric(14,4) not null default 0, extra numeric(14,4) not null default 0, total numeric(14,4) not null default 0,
  detail jsonb not null default '{}',   -- {lines: [{item, qty per unit, price, src}], steps: [{step, center, min per unit, rate}]}
  status text not null default 'active' check (status in ('active','replaced')),
  note text check (length(note) <= 300), by_name text, created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index std_cost_cards_item on public.std_cost_cards(item_id, valid_from desc);
create index std_cost_cards_co on public.std_cost_cards(company_id);
-- the standard of one unit of a made item: materials at their own card, else the item's standard cost, else its purchase price
create or replace function public.std_rollup(p_company uuid, p_item uuid, p_on date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare b public.boms; lines jsonb; steps jsonb; mat numeric; conv numeric; ext numeric;
begin
  select * into b from public.boms where company_id = p_company and item_id = p_item;
  if not found then return null; end if;
  select coalesce(jsonb_agg(jsonb_build_object('item', x.item_id, 'code', x.code, 'name', x.name, 'qty', x.q, 'price', x.pr, 'src', x.src) order by x.code), '[]'), coalesce(sum(round(x.q * x.pr, 4)), 0) into lines, mat
    from (select bl.item_id, i.code, i.name, round(sum(bl.qty * (1 + bl.scrap_pct / 100)) / b.output_qty, 6) q,
                 coalesce((select c.total from public.std_cost_cards c where c.item_id = bl.item_id and c.valid_from <= p_on order by c.valid_from desc, c.created_at desc limit 1), i.std_cost, i.purchase_price, 0) pr,
                 case when exists(select 1 from public.std_cost_cards c where c.item_id = bl.item_id and c.valid_from <= p_on) then 'card' when i.std_cost is not null then 'std' when i.purchase_price is not null then 'purchase' else 'none' end src
            from public.bom_lines bl join public.items i on i.id = bl.item_id where bl.bom_id = b.id group by bl.item_id, i.code, i.name, i.std_cost, i.purchase_price) x;
  select coalesce(jsonb_agg(jsonb_build_object('step', s.id, 'name', s.name, 'center', w.name, 'min', round(s.minutes / b.output_qty, 4), 'rate', w.cost_per_hour + s.machines * w.oh_mach + s.crew * w.oh_lab) order by s.seq), '[]'),
         case when b.cost_src = 'fixed' then 0 else coalesce(sum(round(s.minutes / b.output_qty / 60 * (w.cost_per_hour + s.machines * w.oh_mach + s.crew * w.oh_lab), 4)), 0) end into steps, conv
    from public.routing_steps s join public.work_centers w on w.id = s.work_center_id where s.bom_id = b.id;
  ext := round(b.extra_cost / b.output_qty, 4);
  return jsonb_build_object('lines', lines, 'steps', steps, 'cost_src', b.cost_src, 'material', mat, 'conversion', conv, 'extra', ext, 'total', mat + conv + ext);
end $$;
create or replace function public.std_card_set(p_company uuid, p_items uuid[], p_from date, p_note text) returns int
language plpgsql security definer set search_path = public as $$
declare i uuid; r jsonb; n int := 0; d date := coalesce(p_from, public.riyadh_today());
begin
  if not coalesce(public.scmc_ledger_ok(p_company), false) then raise exception 'التكلفة المعيارية للمالية' using errcode = '42501'; end if;
  if d < public.riyadh_today() - 366 then raise exception 'تاريخ السريان خلال سنة'; end if;
  foreach i in array coalesce(p_items, '{}') loop
    r := public.std_rollup(p_company, i, d);
    continue when r is null;
    update public.std_cost_cards set status = 'replaced', valid_to = d - 1 where company_id = p_company and item_id = i and status = 'active' and valid_from < d;
    update public.std_cost_cards set status = 'replaced', valid_to = valid_from where company_id = p_company and item_id = i and status = 'active' and valid_from >= d;
    insert into public.std_cost_cards(company_id, item_id, valid_from, material, conversion, extra, total, detail, note, by_name)
    values (p_company, i, d, (r->>'material')::numeric, (r->>'conversion')::numeric, (r->>'extra')::numeric, (r->>'total')::numeric, r, nullif(left(btrim(coalesce(p_note, '')), 300), ''), public.signer_name(p_company));
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'اختر أصنافا مصنّعة لها قائمة مواد'; end if;
  return n;
end $$;
-- variances of the orders finished in the period against the card in force on their finishing day (a report; nothing is posted)
create or replace function public.std_variance(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o record; c public.std_cost_cards; good numeric; ls jsonb; pv numeric; uv numeric; ev numeric; sv numeric; ac numeric; actconv numeric; stdconv numeric; rows jsonb := '[]'; nocard int := 0;
begin
  if not coalesce(public.scmc_ledger_ok(p_company), false) then raise exception 'التكلفة المعيارية للمالية' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 400 then raise exception 'اختر فترة لا تزيد على 400 يوم'; end if;
  for o in select m.*, i.code, i.name iname, b.cost_src from public.production_orders m join public.items i on i.id = m.item_id left join public.boms b on b.company_id = m.company_id and b.item_id = m.item_id
            where m.company_id = p_company and m.status in ('done','closed') and m.done_on between p_from and p_to and (m.warehouse_id is null or coalesce(public.wh_ok(m.warehouse_id), false)) order by m.done_on, m.no loop
    select * into c from public.std_cost_cards where item_id = o.item_id and valid_from <= o.done_on order by valid_from desc, created_at desc limit 1;
    if not found then nocard := nocard + 1; continue; end if;
    select coalesce(sum(qty), 0) into good from public.stock_moves where source = 'production' and source_id = o.id and item_id = o.item_id and qty > 0;
    continue when good <= 0;
    -- materials: actual quantity and value out of stock for the order, against the card
    select coalesce(jsonb_agg(jsonb_build_object('item', x.item, 'code', x.code, 'name', x.name, 'std_qty', x.sq, 'act_qty', x.aq, 'std_price', x.sp, 'act_value', x.av,
             'price_var', round(x.av - x.aq * x.sp, 2), 'usage_var', round((x.aq - x.sq) * x.sp, 2)) order by x.code), '[]'),
           coalesce(sum(round(x.av - x.aq * x.sp, 2)), 0), coalesce(sum(round((x.aq - x.sq) * x.sp, 2)), 0) into ls, pv, uv
      from (select coalesce(cl.item, mv.item) item, i.code, i.name, round(coalesce(cl.q, 0) * good, 3) sq, coalesce(mv.q, 0) aq, coalesce(cl.pr, i.std_cost, i.purchase_price, 0) sp, coalesce(mv.v, 0) av
              from (select (e->>'item')::uuid item, (e->>'qty')::numeric q, (e->>'price')::numeric pr from jsonb_array_elements(c.detail->'lines') e) cl
              full join (select m.item_id item, -sum(m.qty) q, -sum(m.value) v from public.stock_moves m where m.source = 'production' and m.source_id = o.id and m.item_id <> o.item_id and m.qty < 0 group by m.item_id) mv on mv.item = cl.item
              join public.items i on i.id = coalesce(cl.item, mv.item)) x;
    -- conversion: hours worked against the card's minutes, at the card's rate
    if o.cost_src = 'fixed' then
      actconv := coalesce(o.extra_cost, 0); stdconv := round((c.conversion + c.extra) * good, 2); ev := 0; sv := round(actconv - stdconv, 2);
    else
      select coalesce(sum(round((coalesce(a.h, 0) - (e->>'min')::numeric * good / 60) * (e->>'rate')::numeric, 2)), 0), coalesce(sum(round(coalesce(a.h, 0) * (e->>'rate')::numeric, 2)), 0) into ev, stdconv
        from jsonb_array_elements(c.detail->'steps') e left join (select l.step_id, sum(l.minutes) / 60 h from public.mo_op_logs l where l.mo_id = o.id and l.voided_at is null group by l.step_id) a on a.step_id = (e->>'step')::uuid;
      actconv := coalesce(o.extra_cost, 0) - round(c.extra * good, 2);   -- what was charged for the operations (the extra amount apart)
      sv := round(actconv - stdconv, 2);
    end if;
    ac := coalesce(o.total_cost, 0);
    rows := rows || jsonb_build_array(jsonb_build_object('mo', o.id, 'no', o.no, 'item', o.item_id, 'code', o.code, 'name', o.iname, 'done_on', o.done_on, 'good', good, 'card', c.id, 'card_from', c.valid_from, 'std_unit', c.total,
      'std_total', round(c.total * good, 2), 'actual', ac, 'total_var', round(ac - c.total * good, 2), 'price_var', pv, 'usage_var', uv, 'eff_var', ev, 'spend_var', sv, 'cost_src', o.cost_src, 'lines', ls));
  end loop;
  return jsonb_build_object('rows', rows, 'no_card', nocard,
    'totals', jsonb_build_object('std', (select coalesce(sum((r->>'std_total')::numeric), 0) from jsonb_array_elements(rows) r), 'actual', (select coalesce(sum((r->>'actual')::numeric), 0) from jsonb_array_elements(rows) r),
      'price', (select coalesce(sum((r->>'price_var')::numeric), 0) from jsonb_array_elements(rows) r), 'usage', (select coalesce(sum((r->>'usage_var')::numeric), 0) from jsonb_array_elements(rows) r),
      'eff', (select coalesce(sum((r->>'eff_var')::numeric), 0) from jsonb_array_elements(rows) r), 'spend', (select coalesce(sum((r->>'spend_var')::numeric), 0) from jsonb_array_elements(rows) r),
      'total', (select coalesce(sum((r->>'total_var')::numeric), 0) from jsonb_array_elements(rows) r)));
end $$;
create or replace function public.std_cards(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.scmc_ledger_ok(p_company), false) then raise exception 'التكلفة المعيارية للمالية' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('item', i.id, 'code', i.code, 'name', i.name, 'unit', i.unit,
      'card', (select to_jsonb(c) - 'company_id' - 'created_by' from public.std_cost_cards c where c.item_id = i.id and c.status = 'active' order by c.valid_from desc limit 1),
      'now', public.std_rollup(p_company, i.id, public.riyadh_today()) - 'lines' - 'steps') order by i.code)
    from public.items i where i.company_id = p_company and exists(select 1 from public.boms b where b.company_id = p_company and b.item_id = i.id)), '[]');
end $$;

-- ================= 5. batch quality certificates =================
create table public.batch_certs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  mo_id uuid references public.production_orders(id), item_id uuid not null references public.items(id), wh_id uuid references public.warehouses(id),
  batch text check (length(batch) <= 60), made_on date, expiry date, qty numeric(14,3),
  party_id uuid references public.parties(id),
  lines jsonb not null default '[]' check (jsonb_typeof(lines) = 'array' and jsonb_array_length(lines) <= 60),   -- [{p parameter, spec, method, result, ok}]
  conclusion text check (length(conclusion) <= 500),
  status text not null default 'draft' check (status in ('draft','approved','void')),
  prepared_by uuid default auth.uid(), prepared_name text, approved_by uuid, approved_name text, approved_at timestamptz, void_reason text check (length(void_reason) <= 300),
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
create index batch_certs_co on public.batch_certs(company_id, created_at desc);
create index batch_certs_mo on public.batch_certs(mo_id);
create index batch_certs_item on public.batch_certs(item_id);
create index batch_certs_wh on public.batch_certs(wh_id);
create index batch_certs_party on public.batch_certs(party_id);
-- a draft from a finished production order: its batch and dates, and every check of its quality inspections
create or replace function public.coa_from_mo(p_mo uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o public.production_orders;
begin
  select * into o from public.production_orders where id = p_mo;
  if not found or not coalesce(public.fin_can(o.company_id, 'stock'), false) or not (o.warehouse_id is null or coalesce(public.wh_ok(o.warehouse_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('mo', o.id, 'no', o.no, 'item', o.item_id, 'batch', o.batch, 'made_on', o.done_on, 'expiry', o.expiry, 'qty', o.qty, 'status', o.status,
    'fails', (select count(*) from public.qc_inspections q where q.ref_id = o.id and q.status = 'fail'),
    'lines', coalesce((select jsonb_agg(jsonb_build_object('p', x.v->>'check', 'spec', '', 'method', coalesce(t.name, ''), 'result', case when (x.v->>'ok')::boolean then 'مطابق' else 'غير مطابق' end, 'ok', coalesce((x.v->>'ok')::boolean, false)) order by q.created_at, x.ord)
      from public.qc_inspections q left join public.qc_templates t on t.id = q.template_id cross join lateral jsonb_array_elements(case when jsonb_typeof(q.results) = 'array' then q.results else '[]' end) with ordinality x(v, ord)
     where q.ref_id = o.id and q.company_id = o.company_id), '[]'));
end $$;
create or replace function public.coa_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare cid uuid := nullif(p_doc->>'id', '')::uuid; c public.batch_certs; o public.production_orders; it uuid := nullif(p_doc->>'item', '')::uuid; mo uuid := nullif(p_doc->>'mo', '')::uuid; ls jsonb := coalesce(p_doc->'lines', '[]'); l jsonb; wh uuid;
begin
  if not coalesce(public.fin_can(p_company, 'stock'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if cid is not null then
    select * into c from public.batch_certs where id = cid and company_id = p_company for update;
    if not found or not (c.wh_id is null or coalesce(public.wh_ok(c.wh_id), false)) then raise exception 'الشهادة غير موجودة'; end if;
    if c.status <> 'draft' then raise exception 'الشهادة معتمدة: لا تُعدّل'; end if;
  end if;
  if mo is not null then
    select * into o from public.production_orders where id = mo and company_id = p_company;
    if not found or not (o.warehouse_id is null or coalesce(public.wh_ok(o.warehouse_id), false)) then raise exception 'أمر الإنتاج غير موجود'; end if;
    if o.status not in ('done','closed') then raise exception 'الشهادة لدفعة أُنتجت: أنهِ أمر الإنتاج أولا'; end if;
    it := o.item_id; wh := o.warehouse_id;
  end if;
  if not exists(select 1 from public.items where id = it and company_id = p_company) then raise exception 'اختر الصنف'; end if;
  if jsonb_typeof(ls) <> 'array' or jsonb_array_length(ls) > 60 then raise exception 'البنود 60 على الأكثر'; end if;
  for l in select * from jsonb_array_elements(ls) loop
    if length(btrim(coalesce(l->>'p', ''))) < 2 or length(l->>'p') > 200 or length(coalesce(l->>'spec', '')) > 200 or length(coalesce(l->>'method', '')) > 200 or length(coalesce(l->>'result', '')) > 200 then raise exception 'راجع البنود: اسم الخاصية مطلوب، وكل حقل 200 حرف على الأكثر'; end if;
  end loop;
  ls := (select coalesce(jsonb_agg(jsonb_build_object('p', btrim(e->>'p'), 'spec', btrim(coalesce(e->>'spec', '')), 'method', btrim(coalesce(e->>'method', '')), 'result', btrim(coalesce(e->>'result', '')), 'ok', coalesce((e->>'ok')::boolean, false)) order by k), '[]') from jsonb_array_elements(ls) with ordinality x(e, k));
  if nullif(p_doc->>'party', '') is not null and not exists(select 1 from public.parties where id = (p_doc->>'party')::uuid and company_id = p_company and kind = 'customer') then raise exception 'العميل غير موجود'; end if;
  if cid is null then
    insert into public.batch_certs(company_id, no, mo_id, item_id, wh_id, batch, made_on, expiry, qty, party_id, lines, conclusion, prepared_name)
    values (p_company, public.next_doc_no(p_company, 'COA'), mo, it, wh, left(nullif(btrim(coalesce(p_doc->>'batch', o.batch, '')), ''), 60), coalesce(nullif(p_doc->>'made_on', '')::date, o.done_on), coalesce(nullif(p_doc->>'expiry', '')::date, o.expiry),
            coalesce(nullif(p_doc->>'qty', '')::numeric, o.qty), nullif(p_doc->>'party', '')::uuid, ls, nullif(left(btrim(coalesce(p_doc->>'conclusion', '')), 500), ''), public.signer_name(p_company)) returning id into cid;
  else
    update public.batch_certs set batch = left(nullif(btrim(coalesce(p_doc->>'batch', '')), ''), 60), made_on = nullif(p_doc->>'made_on', '')::date, expiry = nullif(p_doc->>'expiry', '')::date, qty = nullif(p_doc->>'qty', '')::numeric,
      party_id = nullif(p_doc->>'party', '')::uuid, lines = ls, conclusion = nullif(left(btrim(coalesce(p_doc->>'conclusion', '')), 500), ''), prepared_by = (select auth.uid()), prepared_name = public.signer_name(p_company) where id = cid;
  end if;
  return cid;
end $$;
-- approval by a second person (owner, admin, or the stock-adjustment holder), never the preparer; every parameter must conform
create or replace function public.coa_approve(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c public.batch_certs;
begin
  select * into c from public.batch_certs where id = p_id for update;
  if not found or not (coalesce(public.has_role(c.company_id, array['owner','admin']), false) or coalesce(public.fin_can(c.company_id, 'stockadj'), false)) or not (c.wh_id is null or coalesce(public.wh_ok(c.wh_id), false)) then raise exception 'الاعتماد للمالك أو الإدارة أو مسؤول تسويات المخزون' using errcode = '42501'; end if;
  if c.status <> 'draft' then raise exception 'الشهادة ليست مسودة'; end if;
  if c.prepared_by is not distinct from (select auth.uid()) and not coalesce(public.sole_owner_ok(c.company_id, array['owner','admin']), false) then raise exception 'لا يعتمد الشهادة من أعدّها' using errcode = '42501'; end if;
  if jsonb_array_length(c.lines) = 0 then raise exception 'أضف خصائص الفحص'; end if;
  if exists(select 1 from jsonb_array_elements(c.lines) l where not coalesce((l->>'ok')::boolean, false)) then raise exception 'خاصية غير مطابقة: لا تُعتمد الشهادة'; end if;
  if c.mo_id is not null and exists(select 1 from public.qc_inspections q where q.ref_id = c.mo_id and q.status = 'fail') and not exists(select 1 from public.qc_inspections q where q.ref_id = c.mo_id and q.status = 'pass') then
    raise exception 'فحص الدفعة لم يُجتز'; end if;
  update public.batch_certs set status = 'approved', approved_by = (select auth.uid()), approved_name = public.signer_name(c.company_id), approved_at = now() where id = p_id;
end $$;
create or replace function public.coa_void(p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.batch_certs;
begin
  select * into c from public.batch_certs where id = p_id for update;
  if not found or not (coalesce(public.has_role(c.company_id, array['owner','admin']), false) or coalesce(public.fin_can(c.company_id, 'stockadj'), false)) or not (c.wh_id is null or coalesce(public.wh_ok(c.wh_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if c.status = 'void' then raise exception 'الشهادة ملغاة'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  update public.batch_certs set status = 'void', void_reason = left(btrim(p_reason), 300) where id = p_id;
end $$;

-- ================= 6. drivers' location and 7. cash on delivery =================
create table public.driver_pings (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  at timestamptz not null default now(),
  lat numeric(9,6) not null check (lat between -90 and 90), lng numeric(9,6) not null check (lng between -180 and 180), acc numeric(8,1) check (acc is null or acc >= 0)
);
create index driver_pings_emp on public.driver_pings(employee_id, at desc);
create index driver_pings_co on public.driver_pings(company_id, at desc);
-- the driver's phone sends its position: only when the company turned it on and while the driver has a delivery out
create or replace function public.driver_ping(p_company uuid, p_lat numeric, p_lng numeric, p_acc numeric) returns boolean
language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); cfg public.scmc_settings := public.scmc_cfg(p_company); lst timestamptz;
begin
  if me is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not cfg.track_on then raise exception 'مشاركة موقع المندوبين غير مفعّلة في المنشأة'; end if;
  if not exists(select 1 from public.delivery_notes n where n.company_id = p_company and n.driver_id = me and n.dstatus = 'out' and n.status <> 'void') then return false; end if;
  if p_lat is null or p_lng is null or p_lat not between -90 and 90 or p_lng not between -180 and 180 then raise exception 'الموقع غير صحيح'; end if;
  select max(at) into lst from public.driver_pings where employee_id = me;
  if lst is not null and lst > now() - make_interval(secs => greatest(cfg.track_secs - 5, 25)) then return false; end if;
  insert into public.driver_pings(company_id, employee_id, lat, lng, acc) values (p_company, me, round(p_lat, 6), round(p_lng, 6), case when p_acc is null or p_acc < 0 then null else least(round(p_acc, 1), 9999999) end);
  return true;
end $$;
create or replace function public.dlv_mgr(p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.fin_can(p_company, 'sales'), false) or coalesce(public.fin_can(p_company, 'stock'), false)
$$;
-- who dispatches the deliveries and so may see the drivers' positions: the owner, admins and the stock (dispatch) permission.
-- Sales people (often drivers themselves) do not see their colleagues' positions; a driver sees only his own (driver_track).
create or replace function public.dlv_dispatch(p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, array['owner','admin']), false) or coalesce(public.fin_can(p_company, 'stock'), false)
$$;
-- the company's retention: positions older than its days are removed (the notify job; counts only)
create or replace function public.driver_pings_purge() returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  delete from public.driver_pings p using public.companies c left join public.scmc_settings s on s.company_id = c.id
   where p.company_id = c.id and p.at < now() - make_interval(days => coalesce(s.track_keep_days, 30));
  get diagnostics n = row_count; return n;
end $$;
-- drivers now: deliveries out, last position today, cash collected and not settled
create or replace function public.driver_where(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today();
begin
  if not coalesce(public.dlv_dispatch(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(x order by x->>'name') from (
    select jsonb_build_object('emp', e.id, 'name', e.full_name, 'phone', e.phone,
      'out', (select count(*) from public.delivery_notes n where n.driver_id = e.id and n.dstatus = 'out' and n.status <> 'void' and (n.warehouse_id is null or coalesce(public.wh_ok(n.warehouse_id), false))),
      'done_today', (select count(*) from public.delivery_notes n where n.driver_id = e.id and n.dstatus = 'delivered' and (n.delivered_at at time zone 'Asia/Riyadh')::date = td and (n.warehouse_id is null or coalesce(public.wh_ok(n.warehouse_id), false))),
      'failed_today', (select count(*) from public.delivery_notes n where n.driver_id = e.id and n.dstatus = 'failed' and n.date = td and (n.warehouse_id is null or coalesce(public.wh_ok(n.warehouse_id), false))),
      'cod_held', (select coalesce(sum(n.cod_collected), 0) from public.delivery_notes n where n.driver_id = e.id and n.cod_collected is not null and n.cod_settle_id is null and (n.warehouse_id is null or coalesce(public.wh_ok(n.warehouse_id), false))),
      'last', (select jsonb_build_object('at', p.at, 'lat', p.lat, 'lng', p.lng, 'acc', p.acc) from public.driver_pings p where p.employee_id = e.id and p.at > now() - interval '18 hours' order by p.at desc limit 1)) x
      from public.employees e where e.company_id = p_company and coalesce(public.emp_branch_ok(p_company, e.id), false)
       and exists(select 1 from public.delivery_notes n where n.company_id = p_company and n.driver_id = e.id and n.status <> 'void'
        and (n.dstatus = 'out' or n.date >= td - 1 or (n.cod_collected is not null and n.cod_settle_id is null)))) q), '[]');
end $$;
create or replace function public.driver_track(p_company uuid, p_emp uuid, p_day date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  -- the dispatchers (their branches) or the driver himself
  if not (coalesce(public.dlv_dispatch(p_company), false) and coalesce(public.emp_branch_ok(p_company, p_emp), false))
     and not coalesce(p_emp = public.my_employee(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.employees where id = p_emp and company_id = p_company) then raise exception 'الموظف غير موجود'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('at', p.at, 'lat', p.lat, 'lng', p.lng, 'acc', p.acc) order by p.at) from (select * from public.driver_pings p where p.employee_id = p_emp and p.company_id = p_company
    and (p.at at time zone 'Asia/Riyadh')::date = coalesce(p_day, public.riyadh_today()) order by p.at limit 2000) p), '[]');
end $$;

alter table public.delivery_notes add column if not exists cod_amount numeric(14,2) check (cod_amount is null or cod_amount >= 0),
  add column if not exists cod_collected numeric(14,2) check (cod_collected is null or cod_collected >= 0),
  add column if not exists cod_method text check (cod_method is null or cod_method in ('cash','card','transfer')),
  add column if not exists cod_at timestamptz, add column if not exists cod_by_name text, add column if not exists cod_settle_id uuid;
create table public.cod_settlements (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null, driver_id uuid not null references public.employees(id), date date not null,
  cash_expected numeric(14,2) not null default 0, cash_counted numeric(14,2) not null default 0, card_total numeric(14,2) not null default 0, diff numeric(14,2) not null default 0,
  cash_acct text, card_acct text, notes uuid[] not null, payments uuid[] not null default '{}', entry_id uuid,
  note text check (length(note) <= 300), by_name text, created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, no)
);
create index cod_settlements_co on public.cod_settlements(company_id, date desc);
create index cod_settlements_driver on public.cod_settlements(driver_id);
create index delivery_notes_cod on public.delivery_notes(company_id) where cod_collected is not null and cod_settle_id is null;
-- the amount to collect at the door (sales), before it is delivered
create or replace function public.cod_set(p_note uuid, p_amount numeric) returns void
language plpgsql security definer set search_path = public as $$
declare n public.delivery_notes; tot numeric;
begin
  select * into n from public.delivery_notes where id = p_note for update;
  if not found or not coalesce(public.fin_can(n.company_id, 'sales'), false) or not (n.warehouse_id is null or coalesce(public.wh_ok(n.warehouse_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if n.status = 'void' then raise exception 'إذن التسليم ملغى'; end if;
  if n.cod_collected is not null then raise exception 'سُجّل التحصيل: لا يتغير المبلغ'; end if;
  select total into tot from public.sales_orders where id = n.order_id;
  if p_amount is not null and (p_amount < 0 or p_amount > coalesce(tot, 0) + 0.005) then raise exception 'المبلغ بين صفر وقيمة أمر البيع (%)', tot; end if;
  update public.delivery_notes set cod_amount = case when coalesce(p_amount, 0) = 0 then null else round(p_amount, 2) end where id = p_note;
end $$;
-- what was collected at the door: the driver of the note, or sales / stock
create or replace function public.cod_collect(p_note uuid, p_amount numeric, p_method text) returns void
language plpgsql security definer set search_path = public as $$
declare n public.delivery_notes;
begin
  select * into n from public.delivery_notes where id = p_note for update;
  if not found or not (coalesce(public.dlv_mgr(n.company_id), false) or coalesce(n.driver_id = public.my_employee(n.company_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if n.cod_amount is null then raise exception 'لا يوجد مبلغ للتحصيل على هذا الإذن'; end if;
  if n.dstatus <> 'delivered' then raise exception 'سجّل التسليم أولا'; end if;
  if n.cod_settle_id is not null then raise exception 'سُوّي التحصيل: لا يتغير'; end if;
  if coalesce(p_method, '') not in ('cash','card','transfer') then raise exception 'اختر طريقة الدفع'; end if;
  if p_amount is null or p_amount < 0 or p_amount > n.cod_amount + 0.005 then raise exception 'المبلغ المحصّل بين صفر و%', n.cod_amount; end if;
  update public.delivery_notes set cod_collected = round(p_amount, 2), cod_method = p_method, cod_at = now(), cod_by_name = public.signer_name(n.company_id) where id = p_note;
end $$;
-- the driver's own notes with an amount to collect
create or replace function public.my_cod(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company);
begin
  if me is null then return '[]'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'cod_amount', n.cod_amount, 'cod_collected', n.cod_collected, 'cod_method', n.cod_method, 'cod_settle_id', n.cod_settle_id, 'dstatus', n.dstatus))
    from public.delivery_notes n where n.company_id = p_company and n.driver_id = me and n.status <> 'void' and n.cod_amount is not null and (n.dstatus <> 'delivered' or n.delivered_at > now() - interval '7 days')), '[]');
end $$;
create or replace function public.cod_open(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not (coalesce(public.fin_can(p_company, 'sales'), false) or coalesce(public.has_role(p_company, array['owner','admin','finance']), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'no', n.no, 'date', n.date, 'driver', n.driver_id, 'driver_name', e.full_name, 'customer', p.name, 'amount', n.cod_amount, 'collected', n.cod_collected,
      'method', n.cod_method, 'at', n.cod_at, 'status', n.dstatus) order by e.full_name, n.date, n.no)
    from public.delivery_notes n join public.parties p on p.id = n.party_id left join public.employees e on e.id = n.driver_id
   where n.company_id = p_company and n.status <> 'void' and n.cod_amount is not null and n.cod_settle_id is null and (n.cod_collected is not null or n.dstatus in ('out','delivered','failed'))
     and (n.warehouse_id is null or coalesce(public.wh_ok(n.warehouse_id), false))), '[]');
end $$;
-- the driver hands over the cash: a receipt per note on the customer (its order's invoice when one is open), the cash counted
-- against the cash collected; a difference is booked to the company's over/short account. Never by the driver himself.
create or replace function public.cod_settle(p_company uuid, p_driver uuid, p_notes uuid[], p_counted numeric, p_cash text, p_card text, p_date date, p_note text) returns uuid
language plpgsql security definer set search_path = public as $$
declare n record; cfg public.scmc_settings := public.scmc_cfg(p_company); d date := coalesce(p_date, public.riyadh_today()); cash numeric := 0; card numeric := 0; inv uuid; pays uuid[] := '{}'; pid uuid; df numeric; eid uuid; sid uuid := gen_random_uuid(); acc text;
begin
  if not coalesce(public.fin_can(p_company, 'sales'), false) then raise exception 'التسوية لمن يملك صلاحية المبيعات' using errcode = '42501'; end if;
  if coalesce(public.my_employee(p_company) = p_driver, false) then raise exception 'لا يسوّي المندوب تحصيله بنفسه' using errcode = '42501'; end if;
  if coalesce(cardinality(p_notes), 0) = 0 then raise exception 'اختر أذونات التسليم'; end if;
  if p_counted is null or p_counted < 0 then raise exception 'أدخل النقد المستلم من المندوب'; end if;
  if (select count(*) from public.delivery_notes where id = any(p_notes) and company_id = p_company and driver_id = p_driver and cod_collected is not null and cod_settle_id is null and status <> 'void'
        and (warehouse_id is null or coalesce(public.wh_ok(warehouse_id), false))) <> cardinality(p_notes) then raise exception 'أذونات غير صالحة للتسوية (مسوّاة أو ليست لهذا المندوب)'; end if;
  perform 1 from public.delivery_notes where id = any(p_notes) for update;
  for n in select * from public.delivery_notes where id = any(p_notes) order by date, no loop
    continue when n.cod_collected <= 0;
    acc := case when n.cod_method = 'cash' then p_cash else p_card end;
    if acc is null or acc not in (select code from public.accounts where company_id = p_company and parent_code = '1100' and not is_header) then
      raise exception '%', case when n.cod_method = 'cash' then 'اختر الصندوق الذي يستلم النقد' else 'اختر البنك الذي يستلم مبالغ البطاقات والتحويلات' end; end if;
    if n.cod_method = 'cash' then cash := cash + n.cod_collected; else card := card + n.cod_collected; end if;
    select i.id into inv from public.sales_invoices i where i.order_id = n.order_id and i.company_id = p_company and i.status = 'posted' and i.total - public.paid_on(i.id) >= n.cod_collected - 0.001 order by i.date, i.no limit 1;
    pid := public.record_payment(p_company, jsonb_build_object('direction', 'in', 'party', n.party_id, 'invoice', inv, 'amount', n.cod_collected, 'account', acc, 'date', greatest(d, (select coalesce(max(date), d) from public.sales_invoices where id = inv)),
      'note', 'تحصيل عند التسليم ' || n.no));
    pays := pays || pid;
  end loop;
  df := round(p_counted - cash, 2);
  if df <> 0 then
    if p_cash is null then raise exception 'اختر الصندوق'; end if;
    perform public.scmc_accounts(p_company);
    eid := public.post_journal(p_company, d, case when df < 0 then 'عجز تحصيل عند التسليم' else 'زيادة تحصيل عند التسليم' end, 'receipt', sid,
      case when df < 0 then jsonb_build_array(jsonb_build_object('a', cfg.cod_short_acct, 'd', -df), jsonb_build_object('a', p_cash, 'c', -df))
           else jsonb_build_array(jsonb_build_object('a', p_cash, 'd', df), jsonb_build_object('a', cfg.cod_short_acct, 'c', df)) end);
  end if;
  insert into public.cod_settlements(id, company_id, no, driver_id, date, cash_expected, cash_counted, card_total, diff, cash_acct, card_acct, notes, payments, entry_id, note, by_name)
  values (sid, p_company, public.next_doc_no(p_company, 'CODS'), p_driver, d, cash, p_counted, card, df, p_cash, p_card, p_notes, pays, eid, nullif(left(btrim(coalesce(p_note, '')), 300), ''), public.signer_name(p_company));
  update public.delivery_notes set cod_settle_id = sid where id = any(p_notes) and cod_settle_id is null;
  return sid;
end $$;

-- ================= 8. indicators =================
alter table public.sales_orders add column if not exists promised_on date;
create or replace function public.so_promise_set(p_order uuid, p_date date) returns void
language plpgsql security definer set search_path = public as $$
declare o public.sales_orders;
begin
  select * into o from public.sales_orders where id = p_order;
  if not found or not coalesce(public.fin_can(o.company_id, 'sales'), false) or not (o.branch_id is null or coalesce(public.branch_ok(o.company_id, o.branch_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.kind <> 'order' then raise exception 'الموعد لأمر البيع'; end if;
  if p_date is not null and p_date < o.date then raise exception 'موعد التسليم بعد تاريخ الأمر'; end if;
  update public.sales_orders set promised_on = p_date where id = p_order;
end $$;
create or replace function public.scm_kpi_reader(p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.fin_can(p_company, 'stock'), false) or coalesce(public.fin_can(p_company, 'sales'), false) or coalesce(public.fin_can(p_company, 'purch'), false) or coalesce(public.scmc_ledger_ok(p_company), false)
$$;
-- on time and in full: orders whose promised date (or order date + the company's days) falls in the period and has passed
create or replace function public.scm_otif(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare cfg public.scmc_settings := public.scmc_cfg(p_company); td date := public.riyadh_today(); r jsonb;
begin
  if not coalesce(public.scm_kpi_reader(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 400 then raise exception 'اختر فترة لا تزيد على 400 يوم'; end if;
  with o as (select s.id, s.no, s.date, s.party_id, coalesce(s.promised_on, s.date + cfg.promise_days) due, coalesce(s.promised_on, s.date + cfg.promise_days) + cfg.otif_grace dl
               from public.sales_orders s where s.company_id = p_company and s.kind = 'order' and s.status <> 'cancelled' and coalesce(s.promised_on, s.date + cfg.promise_days) between p_from and least(p_to, td - 1 - cfg.otif_grace)
                and (s.branch_id is null or coalesce(public.branch_ok(p_company, s.branch_id), false))),
  ln as (select o.id, l.id lid, l.qty, coalesce((select sum(x.qty) from public.delivery_note_lines x join public.delivery_notes n on n.id = x.note_id where x.order_line = l.id and n.status <> 'void' and n.date <= o.dl), 0) by_dl,
                coalesce((select sum(x.qty) from public.delivery_note_lines x join public.delivery_notes n on n.id = x.note_id where x.order_line = l.id and n.status <> 'void'), 0) all_q
           from o join public.sales_order_lines l on l.order_id = o.id join public.items i on i.id = l.item_id where i.type = 'stock'),
  ag as (select o.*, (select min(n.date) from public.delivery_notes n where n.order_id = o.id and n.status <> 'void') first_d,
                bool_and(ln.all_q >= ln.qty) in_full, bool_and(ln.by_dl >= ln.qty) otif, sum(ln.qty) q, sum(least(ln.by_dl, ln.qty)) q_dl
           from o join ln on ln.id = o.id group by o.id, o.no, o.date, o.party_id, o.due, o.dl)
  select jsonb_build_object('orders', count(*), 'on_time', count(*) filter (where first_d <= dl), 'in_full', count(*) filter (where in_full), 'otif', count(*) filter (where otif),
    'otif_pct', case when count(*) > 0 then round(100.0 * count(*) filter (where otif) / count(*), 1) end,
    'on_time_pct', case when count(*) > 0 then round(100.0 * count(*) filter (where first_d <= dl) / count(*), 1) end,
    'in_full_pct', case when count(*) > 0 then round(100.0 * count(*) filter (where in_full) / count(*), 1) end,
    'misses', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'no', m.no, 'date', m.date, 'due', m.due, 'first', m.first_d, 'customer', (select name from public.parties where id = m.party_id),
        'late', m.first_d is null or m.first_d > m.dl, 'short', not m.in_full, 'pct', case when m.q > 0 then round(100.0 * m.q_dl / m.q, 1) end) order by m.due desc, m.no)
      from (select * from ag where not otif order by due desc limit 200) m), '[]')) into r from ag;
  return r || jsonb_build_object('promise_days', cfg.promise_days, 'grace', cfg.otif_grace);
end $$;
-- fill rate (what the first delivery of each order line covered) and stock-outs (days an item with demand had nothing)
create or replace function public.scm_fill(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today(); t date := least(p_to, td); whs uuid[]; f jsonb; so jsonb;
begin
  if not coalesce(public.scm_kpi_reader(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 400 then raise exception 'اختر فترة لا تزيد على 400 يوم'; end if;
  whs := array(select w.id from public.warehouses w where w.company_id = p_company and not w.is_transit and w.subcon_party_id is null and coalesce(public.wh_ok(w.id), false));
  with l as (select l.id, l.qty, (select x.qty from public.delivery_note_lines x join public.delivery_notes n on n.id = x.note_id where x.order_line = l.id and n.status <> 'void' order by n.date, n.created_at limit 1) first_q,
                    exists(select 1 from public.delivery_note_lines x join public.delivery_notes n on n.id = x.note_id where x.order_line = l.id and n.status <> 'void') shipped
               from public.sales_orders s join public.sales_order_lines l on l.order_id = s.id join public.items i on i.id = l.item_id
              where s.company_id = p_company and s.kind = 'order' and s.status <> 'cancelled' and s.date between p_from and t and i.type = 'stock'
                and (s.branch_id is null or coalesce(public.branch_ok(p_company, s.branch_id), false)))
  select jsonb_build_object('lines', count(*) filter (where shipped), 'lines_full', count(*) filter (where shipped and first_q >= qty), 'waiting', count(*) filter (where not shipped),
    'line_pct', case when count(*) filter (where shipped) > 0 then round(100.0 * count(*) filter (where shipped and first_q >= qty) / count(*) filter (where shipped), 1) end,
    'qty_pct', case when sum(qty) filter (where shipped) > 0 then round(100.0 * sum(least(first_q, qty)) filter (where shipped) / sum(qty) filter (where shipped), 1) end) into f from l;
  -- stock-outs over the visible warehouses: item-days at or below zero among the items sold in the period
  with it as (select distinct m.item_id from public.stock_moves m where m.company_id = p_company and m.source = 'sale' and m.date between p_from and t and m.warehouse_id = any(whs)),
  op as (select it.item_id, coalesce((select sum(m.qty) from public.stock_moves m where m.item_id = it.item_id and m.warehouse_id = any(whs) and m.date < p_from), 0) q0 from it),
  dd as (select m.item_id, m.date, sum(m.qty) q from public.stock_moves m join it on it.item_id = m.item_id where m.warehouse_id = any(whs) and m.date between p_from and t group by 1, 2),
  dy as (select op.item_id, g::date d, op.q0 + coalesce(sum(dd.q) over (partition by op.item_id order by g rows between unbounded preceding and current row), 0) oh
           from op cross join generate_series(p_from, t, interval '1 day') g left join dd on dd.item_id = op.item_id and dd.date = g::date),
  pi as (select item_id, count(*) days, count(*) filter (where oh <= 0) out_days, (array_agg(oh order by d desc))[1] now_q from dy group by item_id)
  select jsonb_build_object('items', count(*), 'item_days', coalesce(sum(days), 0), 'out_days', coalesce(sum(out_days), 0),
    'out_pct', case when sum(days) > 0 then round(100.0 * sum(out_days) / sum(days), 1) end, 'out_now', count(*) filter (where now_q <= 0),
    'list', coalesce((select jsonb_agg(jsonb_build_object('item', x.item_id, 'code', i.code, 'name', i.name, 'out_days', x.out_days, 'days', x.days, 'now', x.now_q,
        'daily', round((select coalesce(-sum(m.qty), 0) from public.stock_moves m where m.item_id = x.item_id and m.source = 'sale' and m.warehouse_id = any(whs) and m.date between p_from and t) / greatest(x.days, 1), 2)) order by x.out_days desc, i.code)
      from (select * from pi where out_days > 0 order by out_days desc limit 100) x join public.items i on i.id = x.item_id), '[]')) into so from pi;
  return jsonb_build_object('fill', f, 'stockout', so);
end $$;
-- count accuracy: lines of posted counts in the period, exact and within the company's tolerance, by month and warehouse
create or replace function public.scm_accuracy(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare tol numeric := (public.scmc_cfg(p_company)).acc_tol_pct;
begin
  if not coalesce(public.fin_can(p_company, 'stock'), false) and not coalesce(public.scmc_ledger_ok(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 800 then raise exception 'اختر فترة لا تزيد على سنتين'; end if;
  return (with l as (select c.id cid, c.warehouse_id wh, to_char(coalesce(c.posted_at at time zone 'Asia/Riyadh', c.date::timestamp), 'YYYY-MM') mon, cl.system_qty sq, cl.counted, coalesce(cl.diff, cl.counted - cl.system_qty) df, coalesce(cl.value, 0) v
                      from public.stock_counts c join public.stock_count_lines cl on cl.count_id = c.id
                     where c.company_id = p_company and c.status = 'posted' and coalesce((c.posted_at at time zone 'Asia/Riyadh')::date, c.date) between p_from and p_to and cl.counted is not null and cl.system_qty is not null
                       and coalesce(public.wh_ok(c.warehouse_id), false)),
    s as (select l.*, df = 0 is_exact, abs(df) <= abs(sq) * tol / 100 in_tol from l)
    select jsonb_build_object('tol', tol, 'counts', count(distinct cid), 'lines', count(*), 'exact', count(*) filter (where is_exact), 'within', count(*) filter (where in_tol),
      'exact_pct', case when count(*) > 0 then round(100.0 * count(*) filter (where is_exact) / count(*), 1) end, 'within_pct', case when count(*) > 0 then round(100.0 * count(*) filter (where in_tol) / count(*), 1) end,
      'gross', coalesce(sum(abs(v)), 0), 'net', coalesce(sum(v), 0),
      'months', coalesce((select jsonb_agg(jsonb_build_object('month', m.mon, 'lines', m.n, 'exact_pct', round(100.0 * m.e / m.n, 1), 'within_pct', round(100.0 * m.w / m.n, 1), 'gross', m.g, 'net', m.nt) order by m.mon)
        from (select mon, count(*) n, count(*) filter (where is_exact) e, count(*) filter (where in_tol) w, sum(abs(v)) g, sum(v) nt from s group by mon) m), '[]'),
      'warehouses', coalesce((select jsonb_agg(jsonb_build_object('wh', m.wh, 'name', (select name from public.warehouses where id = m.wh), 'lines', m.n, 'exact_pct', round(100.0 * m.e / m.n, 1), 'within_pct', round(100.0 * m.w / m.n, 1), 'gross', m.g) order by m.n desc)
        from (select wh, count(*) n, count(*) filter (where is_exact) e, count(*) filter (where in_tol) w, sum(abs(v)) g from s group by wh) m), '[]')) from s);
end $$;
-- unit cost of what was made (in-house and at subcontractors) and delivery cost per order from the company's delivery accounts
create or replace function public.scm_costs(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare cfg public.scmc_settings := public.scmc_cfg(p_company); lg boolean := coalesce(public.scmc_ledger_ok(p_company), false); u jsonb; dv jsonb; notes int; ords int; cost numeric;
begin
  if not (coalesce(public.fin_can(p_company, 'stock'), false) or lg) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 400 then raise exception 'اختر فترة لا تزيد على 400 يوم'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('item', x.item_id, 'code', i.code, 'name', i.name, 'unit', i.unit, 'qty', x.q, 'value', x.v, 'unit_cost', round(x.v / nullif(x.q, 0), 4), 'orders', x.n, 'sub', x.sub,
           'min', x.mn, 'max', x.mx) order by x.v desc), '[]') into u
    from (select m.item_id, sum(m.qty) q, sum(m.value) v, count(distinct m.source_id) n, bool_or(sc.id is not null) sub, min(m.value / m.qty) mn, max(m.value / m.qty) mx
            from public.stock_moves m left join public.production_orders o on o.id = m.source_id and o.item_id = m.item_id left join public.subcon_orders sc on sc.id = m.source_id and sc.item_id = m.item_id
           where m.company_id = p_company and m.source = 'production' and m.qty > 0 and m.date between p_from and p_to and (o.id is not null or sc.id is not null)
             and (m.warehouse_id is null or coalesce(public.wh_ok(m.warehouse_id), false)) group by m.item_id) x join public.items i on i.id = x.item_id;
  select count(*), count(distinct order_id) into notes, ords from public.delivery_notes where company_id = p_company and status <> 'void' and date between p_from and p_to and (warehouse_id is null or coalesce(public.wh_ok(warehouse_id), false));
  if lg and cardinality(cfg.deliv_accounts) > 0 and public.branch_scope(p_company) is null then
    select coalesce(sum(jl.debit - jl.credit), 0) into cost from public.journal_lines jl join public.journal_entries e on e.id = jl.entry_id
     where e.company_id = p_company and e.date between p_from and p_to and jl.account_code = any(cfg.deliv_accounts);
  end if;
  dv := jsonb_build_object('notes', notes, 'orders', ords, 'cost', cost, 'per_note', round(cost / nullif(notes, 0), 2), 'per_order', round(cost / nullif(ords, 0), 2), 'accounts', to_jsonb(cfg.deliv_accounts), 'ledger', lg);
  return jsonb_build_object('units', u, 'delivery', dv);
end $$;
-- the board: every indicator in one answer; a part the caller may not read comes back empty
create or replace function public.scm_dashboard(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb := '{}'; x jsonb; td date := public.riyadh_today(); whs uuid[]; v0 numeric; v1 numeric; cogs numeric;
begin
  if not coalesce(public.scm_kpi_reader(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 400 then raise exception 'اختر فترة لا تزيد على 400 يوم'; end if;
  begin r := r || jsonb_build_object('otif', public.scm_otif(p_company, p_from, p_to)); exception when others then null; end;
  begin x := public.scm_fill(p_company, p_from, p_to); r := r || jsonb_build_object('fill', x->'fill', 'stockout', (x->'stockout') - 'list'); exception when others then null; end;
  begin r := r || jsonb_build_object('accuracy', public.scm_accuracy(p_company, p_from, p_to) - 'months' - 'warehouses'); exception when others then null; end;
  begin x := public.scm_costs(p_company, p_from, p_to); r := r || jsonb_build_object('delivery', x->'delivery', 'made', jsonb_build_object('items', jsonb_array_length(x->'units'),
      'qty', (select coalesce(sum((u->>'qty')::numeric), 0) from jsonb_array_elements(x->'units') u), 'value', (select coalesce(sum((u->>'value')::numeric), 0) from jsonb_array_elements(x->'units') u))); exception when others then null; end;
  if coalesce(public.fin_can(p_company, 'stock'), false) or coalesce(public.scmc_ledger_ok(p_company), false) then
    whs := array(select w.id from public.warehouses w where w.company_id = p_company and coalesce(public.wh_ok(w.id), false));
    select coalesce(sum(value) filter (where date < p_from), 0), coalesce(sum(value) filter (where date <= p_to), 0), coalesce(-sum(value) filter (where source = 'sale' and date between p_from and p_to), 0) into v0, v1, cogs
      from public.stock_moves where company_id = p_company and warehouse_id = any(whs);
    r := r || jsonb_build_object('stock', jsonb_build_object('value', v1, 'cogs', cogs, 'turns', case when v0 + v1 > 0 then round(cogs / ((v0 + v1) / 2) * 365.0 / (p_to - p_from + 1), 2) end,
      'days', case when cogs > 0 then round(v1 / (cogs / (p_to - p_from + 1)), 0) end));
    r := r || jsonb_build_object('mfg', (select jsonb_build_object('done', count(*), 'on_time', count(*) filter (where done_on <= coalesce(due_on, planned_date)),
        'pct', case when count(*) > 0 then round(100.0 * count(*) filter (where done_on <= coalesce(due_on, planned_date)) / count(*), 1) end,
        'open_late', (select count(*) from public.production_orders q where q.company_id = p_company and q.status in ('planned','open','in_progress') and coalesce(q.due_on, q.planned_date) < td and (q.warehouse_id is null or coalesce(public.wh_ok(q.warehouse_id), false))))
      from public.production_orders o where o.company_id = p_company and o.status in ('done','closed') and o.done_on between p_from and p_to and (o.warehouse_id is null or coalesce(public.wh_ok(o.warehouse_id), false))),
      'subcon', (select jsonb_build_object('open', count(*), 'late', count(*) filter (where due_on < td)) from public.subcon_orders s where s.company_id = p_company and s.status in ('sent','partial') and (s.branch_id is null or coalesce(public.branch_ok(p_company, s.branch_id), false))));
  end if;
  if coalesce(public.fin_can(p_company, 'purch'), false) then
    r := r || jsonb_build_object('purch', (select jsonb_build_object('late', count(*) filter (where o.expected_date < td), 'open', count(*)) from public.purchase_orders o where o.company_id = p_company and o.status = 'open'
      and (o.branch_id is null or coalesce(public.branch_ok(p_company, o.branch_id), false))));
    begin r := r || jsonb_build_object('suppliers', (select jsonb_build_object('n', count(*), 'on_time', round(avg((s->>'on_time')::numeric), 1)) from jsonb_array_elements(public.supplier_scores(p_company, p_from, p_to)) s where s->>'on_time' is not null)); exception when others then null; end;
  end if;
  if coalesce(public.dlv_mgr(p_company), false) then
    r := r || jsonb_build_object('drivers', (select jsonb_build_object('out', count(*) filter (where n.dstatus = 'out'), 'failed', count(*) filter (where n.dstatus = 'failed' and n.date between p_from and p_to),
      'cod_held', coalesce(sum(n.cod_collected) filter (where n.cod_collected is not null and n.cod_settle_id is null), 0)) from public.delivery_notes n where n.company_id = p_company and n.status <> 'void' and (n.warehouse_id is null or coalesce(public.wh_ok(n.warehouse_id), false))));
  end if;
  return r || jsonb_build_object('from', p_from, 'to', p_to);
end $$;

-- ================= 9. rules, change log, the read-only guard, grants =================
do $$
declare t text; r text;
begin
  for t, r in values
    ('scmc_settings','company_id in (select public.my_cos())'),
    ('subcon_orders','(company_id in (select public.perm_cos(''stock'')) or company_id in (select public.perm_cos(''purch''))) and (company_id in (select public.unscoped_cos()) or branch_id is null or branch_id in (select public.scoped_branch_ids()))'),
    ('subcon_lines','sco_id in (select s.id from public.subcon_orders s)'), ('subcon_events','sco_id in (select s.id from public.subcon_orders s)'),
    ('mfg_sched_runs','company_id in (select public.perm_cos(''stock''))'),
    ('std_cost_cards','company_id in (select public.role_cos(array[''owner'',''admin'',''finance''])) or company_id in (select public.perm_cos(''je'')) or company_id in (select public.perm_cos(''reports''))'),
    ('batch_certs','(company_id in (select public.perm_cos(''stock'')) or company_id in (select public.perm_cos(''sales''))) and (wh_id is null or wh_id in (select w.id from public.warehouses w))'),
    ('driver_pings','employee_id in (select public.my_emp_ids()) or ((company_id in (select public.role_cos(array[''owner'',''admin''])) or company_id in (select public.perm_cos(''stock'')))
       and (company_id in (select public.unscoped_cos()) or public.emp_branch_ok(company_id, employee_id)))'),
    ('cod_settlements','company_id in (select public.perm_cos(''sales'')) or company_id in (select public.role_cos(array[''owner'',''admin'',''finance'']))') loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('create policy %I on public.%I for select using (%s)', t || '_r', t, r);
    execute format('grant select on public.%I to authenticated', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
    if t not in ('subcon_events','driver_pings','mfg_sched_runs') then
      execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t); end if;
  end loop;
end $$;
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('scmc_settings_get','scmc_settings_set','subcon_save','subcon_send','subcon_receive','subcon_return','subcon_bill','subcon_close','subcon_view',
      'mfg_finite','mfg_sched_save','mo_sched_set','mfg_oh_report','std_card_set','std_variance','std_cards','coa_from_mo','coa_save','coa_approve','coa_void',
      'driver_ping','driver_where','driver_track','my_cod','cod_set','cod_collect','cod_open','cod_settle','so_promise_set','scm_otif','scm_fill','scm_accuracy','scm_costs','scm_dashboard') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('scmc_cfg','scmc_accounts','scmc_ledger_ok','subcon_reader','subcon_wh','scmc_out','mo_op_oh','std_rollup','dlv_mgr','dlv_dispatch','driver_pings_purge','scm_kpi_reader') loop
    execute format('revoke all on function %s from public, anon, authenticated', f); end loop;
end $$;
notify pgrst, 'reload schema';
