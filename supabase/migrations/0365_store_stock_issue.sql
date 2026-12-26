-- 0365: goods of a store order whose invoice the platform issues leave Waad's stock with their cost (owner 2026-12-26). Only a Waad invoice
-- took goods out of the books until now, so a store invoiced by Salla or Zid kept its stock for ever. Off by default, chosen per store.
--   1. store_issues: with the option on, each delivery note of an accepted store order posts its pieces out of 1300 into 5100, at the item's own
--      cost (stock_cost_out, 0308: average, per warehouse, first in first out, standard). Closed periods and locked modules refuse it like any
--      other posting, and the delivery with it. Cancelling the delivery, a return, or a part the driver brought back
--      returns the pieces at the cost they left with
--   2. once per delivery note, and never beside a Waad invoice of the same order: each one refuses the other
--   3. the revenue is still the company's own entry, from the platform's report: store_books_view lists the handed over orders no such entry
--      covers yet, and the entry is named on them
-- Nothing here states an accounting or tax rule; the accountant decides (docs/STORE_LINKS.md).

alter table public.store_links add column if not exists issue_stock boolean not null default false;
alter table public.sales_order_lines add column if not exists issued numeric(14,3) not null default 0;   -- delivered and already out of the books (store_issues)
alter table public.store_orders add column if not exists rev_entry_id uuid references public.journal_entries(id) on delete set null,
  add column if not exists rev_by uuid, add column if not exists rev_at timestamptz;
create index if not exists store_orders_rev on public.store_orders(rev_entry_id) where rev_entry_id is not null;

create table if not exists public.store_issues (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  order_id uuid not null references public.sales_orders(id) on delete cascade,
  note_id uuid not null unique references public.delivery_notes(id) on delete cascade,
  date date not null, cost numeric(14,2) not null default 0,
  entry_id uuid references public.journal_entries(id) on delete set null,
  voided_at timestamptz, by_user uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists store_issues_co on public.store_issues(company_id, date);
create index if not exists store_issues_order on public.store_issues(order_id);
create index if not exists store_issues_entry on public.store_issues(entry_id);
create table if not exists public.store_issue_lines (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  issue_id uuid not null references public.store_issues(id) on delete cascade,
  order_line bigint not null references public.sales_order_lines(id) on delete cascade,
  item_id uuid not null references public.items(id), warehouse_id uuid not null references public.warehouses(id),
  qty numeric(14,3) not null check (qty > 0), cost numeric(14,2) not null check (cost >= 0),
  back_qty numeric(14,3) not null default 0, back_cost numeric(14,2) not null default 0,
  undone numeric(14,3) not null default 0,   -- of back_qty: never handed over (a partial delivery), so still to deliver
  check (undone between 0 and back_qty),
  check (back_qty between 0 and qty), check (back_cost between 0 and cost),
  unique (issue_id, order_line)
);
create index if not exists store_issue_lines_co on public.store_issue_lines(company_id);
create index if not exists store_issue_lines_ol on public.store_issue_lines(order_line);
create index if not exists store_issue_lines_item on public.store_issue_lines(item_id);
create index if not exists store_issue_lines_wh on public.store_issue_lines(warehouse_id);
create table if not exists public.store_issue_backs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  issue_id uuid not null references public.store_issues(id) on delete cascade,
  kind text not null check (kind in ('return','void')), date date not null, qty numeric(14,3) not null, cost numeric(14,2) not null,
  reason text not null check (length(reason) <= 300), entry_id uuid references public.journal_entries(id) on delete set null,
  by_user uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists store_issue_backs_co on public.store_issue_backs(company_id);
create index if not exists store_issue_backs_issue on public.store_issue_backs(issue_id);
create index if not exists store_issue_backs_entry on public.store_issue_backs(entry_id);
do $$
declare t text;
begin
  foreach t in array array['store_issues','store_issue_lines','store_issue_backs'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('drop policy if exists %I on public.%I', t || '_r', t);
    -- they hold costs: whoever writes the journal reads them; sales sees the pieces through store_order_issues
    execute format('create policy %I on public.%I for select to authenticated using (company_id in (select public.perm_cos(''je'')) and company_id in (select public.unscoped_cos()))', t || '_r', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
  end loop;
end $$;

create or replace function public.c63_patch(p_fn text, p_from text, p_to text) returns void language plpgsql set search_path = public as $$
declare d text; o oid; n int;
begin
  select p.oid into strict o from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_to in d) > 0 then return; end if;   -- already in place
  n := (length(d) - length(replace(d, p_from, ''))) / length(p_from);
  if n <> 1 then raise exception 'c63_patch: % has the text % times', p_fn, n; end if;
  execute replace(d, p_from, p_to);
end $$;
revoke all on function public.c63_patch(text, text, text) from public, anon, authenticated;

-- ================= out =================
-- the pieces of one delivery note leave the books. Nothing when the order is not such a store's, when the option is off, when Waad invoiced
-- any of it, or when the note's pieces left already. The caller holds the note's order
create or replace function public.sl_issue(p_note uuid, p_date date default null) returns uuid language plpgsql security definer set search_path = public as $$
declare n public.delivery_notes; o public.sales_orders; l public.store_links; x record; iid uuid; c numeric; tot numeric := 0; d date; w uuid; jid uuid;
begin
  select * into n from public.delivery_notes where id = p_note;
  if n.id is null or n.status = 'void' then return null; end if;
  select * into o from public.sales_orders where id = n.order_id for update;
  select k.* into l from public.store_orders z join public.shop_orders s on s.id = z.shop_order_id join public.store_links k on k.id = z.link_id where s.order_id = o.id limit 1;
  if l.id is null or l.invoice_by is distinct from 'platform' or not l.issue_stock then return null; end if;
  if exists(select 1 from public.store_issues where note_id = p_note) or exists(select 1 from public.sales_order_lines where order_id = o.id and invoiced > 0) then return null; end if;
  if not exists(select 1 from public.delivery_note_lines dl join public.items i on i.id = dl.item_id where dl.note_id = p_note and i.type = 'stock') then return null; end if;
  d := coalesce(p_date, n.date); w := coalesce(n.warehouse_id, o.warehouse_id, public.wh_default(o.company_id));
  perform public.stock_lock(o.company_id);
  insert into public.store_issues(company_id, order_id, note_id, date) values (o.company_id, o.id, p_note, d) returning id into iid;
  for x in select dl.order_line, dl.item_id, sum(dl.qty) q from public.delivery_note_lines dl join public.items i on i.id = dl.item_id where dl.note_id = p_note and i.type = 'stock' group by 1, 2 order by 1 loop
    c := public.stock_cost_out(x.item_id, w, x.q);
    insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note) values (o.company_id, x.item_id, w, d, -x.q, -c, 'sale', iid, 'طلب متجر ' || o.no || ' · ' || n.no);
    insert into public.store_issue_lines(company_id, issue_id, order_line, item_id, warehouse_id, qty, cost) values (o.company_id, iid, x.order_line, x.item_id, w, x.q, c);
    update public.sales_order_lines set issued = issued + x.q where id = x.order_line;
    tot := tot + c;
  end loop;
  if tot > 0 then jid := public.post_journal(o.company_id, d, 'تكلفة بضاعة طلب متجر ' || o.no || ' · ' || n.no, 'stock', iid, jsonb_build_array(jsonb_build_object('a', '5100', 'd', tot), jsonb_build_object('a', '1300', 'c', tot))); end if;
  update public.store_issues set cost = tot, entry_id = jid where id = iid;
  -- all its goods handed over and out of the books: the order is finished, as one Waad invoiced in full is
  update public.sales_orders s set status = 'closed', updated_at = now() where s.id = o.id and s.status = 'open'
     and not exists(select 1 from public.sales_order_lines sl join public.items i on i.id = sl.item_id where sl.order_id = o.id and i.type = 'stock' and sl.issued < sl.qty);
  return iid;
end $$;

-- ================= back =================
-- pieces come back at the cost they left with; the last of a line takes what is left of it, so a line never brings back a halala more or less
create or replace function public.sl_issue_back(p_issue uuid, p_kind text, p_lines jsonb, p_reason text, p_date date) returns void language plpgsql security definer set search_path = public as $$
declare i public.store_issues; x record; q numeric; c numeric; tot numeric := 0; tq numeric := 0; jid uuid; o public.sales_orders;
begin
  select * into i from public.store_issues where id = p_issue for update;
  select * into o from public.sales_orders where id = i.order_id;
  perform public.stock_lock(i.company_id);
  for x in select l.* from public.store_issue_lines l where l.issue_id = p_issue order by l.id for update loop
    q := case when p_lines is null then x.qty - x.back_qty else (select sum((e->>'qty')::numeric) from jsonb_array_elements(p_lines) e where (e->>'line')::bigint = x.order_line) end;
    continue when coalesce(q, 0) = 0;
    if q > x.qty - x.back_qty then raise exception 'الكمية المرتجعة أكبر مما خرج: المتبقي %', x.qty - x.back_qty; end if;
    c := case when q = x.qty - x.back_qty then x.cost - x.back_cost else least(round(x.cost * q / x.qty, 2), x.cost - x.back_cost) end;
    insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note) values (i.company_id, x.item_id, x.warehouse_id, p_date, q, c, p_kind, i.id, left(p_reason, 200));
    update public.store_issue_lines set back_qty = back_qty + q, back_cost = back_cost + c where id = x.id;
    tot := tot + c; tq := tq + q;
  end loop;
  if tq = 0 then return; end if;
  if tot > 0 then jid := public.post_journal(i.company_id, p_date, case p_kind when 'void' then 'إلغاء تسليم طلب متجر ' else 'مرتجع طلب متجر ' end || o.no, 'stock', i.id, jsonb_build_array(jsonb_build_object('a', '1300', 'd', tot), jsonb_build_object('a', '5100', 'c', tot))); end if;
  insert into public.store_issue_backs(company_id, issue_id, kind, date, qty, cost, reason, entry_id) values (i.company_id, i.id, p_kind, p_date, tq, tot, left(btrim(p_reason), 300), jid);
end $$;
-- the delivery note is cancelled: what is still out comes back, and the order can be delivered (or invoiced) again
create or replace function public.sl_issue_void(p_note uuid, p_reason text) returns void language plpgsql security definer set search_path = public as $$
declare i public.store_issues;
begin
  select * into i from public.store_issues where note_id = p_note and voided_at is null for update;
  if i.id is null then return; end if;
  perform public.sl_issue_back(i.id, 'void', null, p_reason, public.riyadh_today());
  update public.sales_order_lines s set issued = s.issued - (l.qty - l.undone) from public.store_issue_lines l where l.issue_id = i.id and s.id = l.order_line;
  update public.store_issues set voided_at = now() where id = i.id;
  update public.sales_orders set status = 'open', updated_at = now() where id = i.order_id and status = 'closed' and reason is null;
end $$;
-- the driver handed over a part (0356 dn_partial): the kept part has a new note. The issue follows it, and what came back on the vehicle returns
-- at the cost it left with and is still to deliver. Pieces already returned at the office before the vehicle left do not come back twice
create or replace function public.sl_issue_partial(p_old uuid, p_new uuid, p_reason text) returns void language plpgsql security definer set search_path = public as $$
declare i public.store_issues; ls jsonb; mx numeric;
begin
  select * into i from public.store_issues where note_id = p_old and voided_at is null for update;
  if i.id is null then return; end if;
  select min(l.qty - l.back_qty) into mx from public.store_issue_lines l join (select order_line, sum(qty) q from public.delivery_note_lines where note_id = p_new group by 1) k on k.order_line = l.order_line
   where l.issue_id = i.id and k.q > l.qty - l.back_qty;
  if mx is not null then raise exception 'رجع بعض هذه البضاعة إلى المخزون قبل خروجها: أكثر ما سُلّم منها %', trim_scale(mx); end if;
  select jsonb_agg(jsonb_build_object('line', l.order_line, 'undo', l.qty - l.undone - coalesce(k.q, 0), 'qty', l.qty - l.back_qty - coalesce(k.q, 0))) into ls from public.store_issue_lines l
    left join (select order_line, sum(qty) q from public.delivery_note_lines where note_id = p_new group by 1) k on k.order_line = l.order_line
   where l.issue_id = i.id and l.qty - l.undone > coalesce(k.q, 0);
  update public.store_issues set note_id = p_new where id = i.id;
  if ls is null then return; end if;
  perform public.sl_issue_back(i.id, 'return', ls, 'تسليم جزئي: ' || p_reason, public.riyadh_today());
  update public.store_issue_lines l set undone = l.undone + (x->>'undo')::numeric from jsonb_array_elements(ls) x where l.issue_id = i.id and l.order_line = (x->>'line')::bigint;
  update public.sales_order_lines s set issued = s.issued - (x->>'undo')::numeric from jsonb_array_elements(ls) x where s.id = (x->>'line')::bigint;
  update public.sales_orders set status = 'open', updated_at = now() where id = i.order_id and status = 'closed' and reason is null;
end $$;

select public.c63_patch('dn_partial', '  return nid;', '  perform public.sl_issue_partial(p_note, nid, p_reason);   -- 0365
  return nid;');
-- pieces a customer returned go back to the batches they left with (0308 knew credit notes only)
select public.c63_patch('sm_batches', '(select doc_id from public.credit_notes where id = new.source_id)', 'coalesce((select doc_id from public.credit_notes where id = new.source_id), (select id from public.store_issues where id = new.source_id))');
select public.c63_patch('delivery_post', '  return nid;', '  perform public.sl_issue(nid);   -- 0365: a store order the platform invoices
  return nid;');
select public.c63_patch('delivery_void', '  update public.delivery_notes set status = ''void''', '  perform public.sl_issue_void(p_id, p_reason);   -- 0365
  update public.delivery_notes set status = ''void''');
-- both take the order before its lines, as delivery_post does: two people on one order wait for each other instead of one being cut off
select public.c63_patch('delivery_void', '  update public.sales_order_lines ol set delivered = ol.delivered - x.qty', '  perform 1 from public.sales_orders where id = n.order_id for update;   -- 0365
  update public.sales_order_lines ol set delivered = ol.delivered - x.qty');
select public.c63_patch('dn_partial', '  select * into n from public.delivery_notes where id = p_note for update;', '  select * into n from public.delivery_notes where id = p_note for update;
  perform 1 from public.sales_orders where id = n.order_id for update;   -- 0365');
-- delivered but still in the books: less what left them here
select public.c63_patch('delivered_uninvoiced_wh', 'greatest(l.delivered - l.invoiced, 0)', 'greatest(l.delivered - l.invoiced - l.issued, 0)');
select public.c63_patch('delivered_uninvoiced', 'greatest(l.delivered - l.invoiced, 0)', 'greatest(l.delivered - l.invoiced - l.issued, 0)');
select public.c63_patch('stock_reserved', 'sum(greatest(l.qty - greatest(l.delivered, l.invoiced), 0)), sum(greatest(l.delivered - l.invoiced, 0))', 'sum(greatest(l.qty - greatest(l.delivered, l.invoiced), 0)), sum(greatest(l.delivered - l.invoiced - l.issued, 0))');
select public.c63_patch('stock_reserved', 'or sum(greatest(l.delivered - l.invoiced, 0)) > 0', 'or sum(greatest(l.delivered - l.invoiced - l.issued, 0)) > 0');
-- a recall finds the customers of these deliveries too (0308 looked for their invoice only); src = the movement's document, to correct its batch
select public.c63_patch('batch_trace_x', 'join public.sales_invoices s on s.id = y.doc join', 'join (select v.id, v.no, v.date, v.party_id, null::uuid note from public.sales_invoices v where v.company_id = p_company
          union all select i.id, dn.no, i.date, dn.party_id, dn.id from public.store_issues i join public.delivery_notes dn on dn.id = i.note_id where i.company_id = p_company) s on s.id = y.doc join');
select public.c63_patch('batch_trace_x', 'jsonb_build_object(''invoice'', s.id,', 'jsonb_build_object(''invoice'', case when s.note is null then s.id end, ''note'', s.note, ''src'', s.id,');
-- a Waad invoice would take the same pieces out again
select public.c63_patch('sl_invoice_guard', '  if new.order_id is null then return new; end if;', '  if new.order_id is null then return new; end if;
  if exists(select 1 from public.store_issues where order_id = new.order_id and voided_at is null) then   -- 0365
    raise exception ''هذا الطلب خرجت بضاعته من المخزون بقيد عند التسليم، وفاتورة من وعد تخرجها مرة ثانية. ألغ سند التسليم أولا إن كان وعد هو من يصدرها''; end if;');
-- the setting: only where the platform invoices; a page opened before this release does not switch it off
select public.c63_patch('store_link_set', '  if ps and wh is null then', '  if coalesce((p->>''issue_stock'')::boolean, false) and p->>''invoice_by'' is distinct from ''platform'' then raise exception ''إخراج البضاعة بقيد عند التسليم حين تصدر الفواتير منصة المتجر فقط''; end if;   -- 0365
  if ps and wh is null then');
select public.c63_patch('store_link_set', 'set invoice_by = nullif(p->>''invoice_by'', ''''),', 'set invoice_by = nullif(p->>''invoice_by'', ''''), issue_stock = coalesce((p->>''issue_stock'')::boolean, issue_stock) and p->>''invoice_by'' is not distinct from ''platform'',');
select public.c63_patch('store_link_invoicer', 'set invoice_by = p_by,', 'set invoice_by = p_by, issue_stock = issue_stock and p_by = ''platform'',');
select public.c63_patch('store_links_view', '''auto_invoice'', l.auto_invoice,', '''auto_invoice'', l.auto_invoice, ''issue_stock'', l.issue_stock,');

-- the same store linked again keeps the choice; it works once the company says again that the platform invoices
select public.c63_patch('sl_create', '    -- the same store linked again: its orders', '    update public.store_links set issue_stock = coalesce((select x.issue_stock from public.store_links x where x.company_id = p_company and x.platform = p_platform and x.merchant_id = p_merchant and x.status = ''off'' order by x.created_at desc limit 1), false) where id = lid;   -- 0365
    -- the same store linked again: its orders');

-- ================= what people do =================
create or replace function public.sl_note_for(p_note uuid) returns public.delivery_notes language plpgsql security definer set search_path = public as $$
declare n public.delivery_notes;
begin
  select * into n from public.delivery_notes where id = p_note for update;
  if n.id is null or not (coalesce(public.fin_can(n.company_id, 'sales'), false) or coalesce(public.fin_can(n.company_id, 'stock'), false))
     or not coalesce(public.branch_ok(n.company_id, (select branch_id from public.sales_orders where id = n.order_id)), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return n;
end $$;
-- the customer brought pieces back after the hand over: [{line: the order's line, qty, serials}]
create or replace function public.store_issue_return(p_note uuid, p_lines jsonb, p_reason text) returns void language plpgsql security definer set search_path = public as $$
declare n public.delivery_notes := public.sl_note_for(p_note); i public.store_issues; e jsonb; q numeric; it public.items; s text[]; k int;
begin
  select * into i from public.store_issues where note_id = p_note for update;
  if n.status = 'void' or i.id is null or i.voided_at is not null then raise exception 'بضاعة هذا السند لم تخرج من المخزون بقيد، فلا مرتجع لها هنا'; end if;
  if n.dstatus = 'out' then raise exception 'بضاعة هذا السند مع السائق الآن: سجّل ما رجع منها عند إنهاء التوصيل'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  if jsonb_typeof(p_lines) is distinct from 'array' or jsonb_array_length(p_lines) = 0 then raise exception 'اختر ما رجع'; end if;
  for e in select x from jsonb_array_elements(p_lines) x loop
    q := (e->>'qty')::numeric;
    if q is null or q <= 0 then raise exception 'الكمية أكبر من صفر'; end if;
    select t.* into it from public.store_issue_lines l join public.items t on t.id = l.item_id where l.issue_id = i.id and l.order_line = (e->>'line')::bigint;
    if it.id is null then raise exception 'بند غير موجود في السند'; end if;
    if it.track_serial then
      s := public.sn_list(e->'serials');
      if cardinality(s) <> q then raise exception 'الصنف «%» يحتاج % رقما تسلسليا (أُدخل %)', it.name, q, cardinality(s); end if;
      update public.item_serials set status = 'in_stock', out_kind = null, out_id = null, out_date = null where company_id = n.company_id and item_id = it.id and serial = any(s) and out_kind = 'delivery' and out_id = p_note;
      get diagnostics k = row_count; if k <> q then raise exception 'أحد الأرقام التسلسلية لم يخرج بهذا السند'; end if;
    end if;
  end loop;
  perform public.sl_issue_back(i.id, 'return', p_lines, p_reason, public.riyadh_today());
end $$;
-- the first day a delivery's goods can still be issued on: its own date, or the day after what is closed
create or replace function public.sl_late_from(p_company uuid, p_date date) returns date language sql stable security definer set search_path = public as $$
  select greatest(p_date, (select books_closed_through + 1 from public.companies where id = p_company), (select max(through) + 1 from public.module_locks where company_id = p_company and module = 'stock')) $$;
-- a delivery made before the option was on
create or replace function public.store_issue_late(p_note uuid, p_date date) returns uuid language plpgsql security definer set search_path = public as $$
declare n public.delivery_notes := public.sl_note_for(p_note); r uuid;
begin
  if n.status = 'void' then raise exception 'الإشعار ملغى'; end if;
  if exists(select 1 from public.store_issues where note_id = p_note) then raise exception 'خرجت بضاعة هذا السند من قبل'; end if;
  if p_date is not null and (p_date < n.date or p_date > public.riyadh_today()) then raise exception 'التاريخ بين تاريخ التسليم واليوم'; end if;
  r := public.sl_issue(p_note, p_date);
  if r is null then raise exception 'لا تخرج بضاعته بقيد: الخيار متوقف لمتجره، أو صدرت له فاتورة من وعد، أو ليس فيه صنف مخزني'; end if;
  return r;
end $$;
-- one store order's deliveries and what came back: pieces only, no cost
create or replace function public.store_order_issues(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare o public.store_orders;
begin
  select * into o from public.store_orders where id = p_id;
  if o.id is null or not (coalesce(public.fin_can(o.company_id, 'sales'), false) or coalesce(public.fin_can(o.company_id, 'je'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('note', n.id, 'no', n.no, 'date', n.date, 'void', n.status = 'void', 'out', i.id is not null, 'can', l.issue_stock and i.id is null and n.status <> 'void', 'from', public.sl_late_from(n.company_id, n.date), 'way', n.dstatus = 'out',
      'lines', coalesce((select jsonb_agg(jsonb_build_object('line', x.order_line, 'name', t.name, 'code', t.code, 'serial', t.track_serial, 'qty', x.qty - x.undone, 'back', x.back_qty - x.undone) order by x.id) from public.store_issue_lines x join public.items t on t.id = x.item_id where x.issue_id = i.id), '[]')) order by n.date, n.no)
    from public.shop_orders s join public.delivery_notes n on n.order_id = s.order_id join public.store_links l on l.id = o.link_id left join public.store_issues i on i.note_id = n.id where s.id = o.shop_order_id), '[]');
end $$;

-- ================= the revenue: the company's own entry =================
create or replace function public.sl_entry_live(p_entry uuid) returns boolean language sql stable security definer set search_path = public as $$
  select p_entry is not null and not exists(select 1 from public.journal_entries r where r.reverses = p_entry) $$;
create or replace function public.sl_books_can(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.fin_can(p_company, 'je'), false) and public.branch_scope(p_company) is null $$;
-- handed over orders of the stores the platform invoices: their figures, whether their goods left the stock, and the entry that records them.
-- 'open' = no live entry yet
create or replace function public.store_books_view(p_company uuid, p_show text default 'open') returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.sl_books_can(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (with r as (
    select z.id, z.ext_no, coalesce(nullif(l.store_name, ''), c.name) store, l.platform, so.id order_id, so.no, z.total, coalesce((z.n->>'vat')::numeric, 0) vat, z.state, z.attention, z.seen->>'refunded' refunded,
           (select min(n.date) from public.delivery_notes n where n.order_id = so.id and n.status <> 'void') as day, l.issue_stock,
           (select sum(sl.delivered) from public.sales_order_lines sl join public.items i on i.id = sl.item_id where sl.order_id = so.id and i.type = 'stock') dq, (select sum(sl.issued) from public.sales_order_lines sl where sl.order_id = so.id) iq,
           (select sum(x.cost - x.back_cost) from public.store_issues i join public.store_issue_lines x on x.issue_id = i.id where i.order_id = so.id) cost,
           (select jsonb_agg(jsonb_build_object('note', n.id, 'no', n.no, 'date', n.date, 'from', public.sl_late_from(n.company_id, n.date)) order by n.date, n.no) from public.delivery_notes n where n.order_id = so.id and n.status <> 'void' and not exists(select 1 from public.store_issues i where i.note_id = n.id)) late,
           case when public.sl_entry_live(z.rev_entry_id) then z.rev_entry_id end entry
      from public.store_orders z join public.store_links l on l.id = z.link_id join public.sales_channels c on c.id = l.channel_id join public.shop_orders s on s.id = z.shop_order_id join public.sales_orders so on so.id = s.order_id
     where z.company_id = p_company and z.status = 'accepted' and l.invoice_by = 'platform' and not exists(select 1 from public.sales_order_lines sl where sl.order_id = so.id and sl.invoiced > 0)
       and exists(select 1 from public.sales_order_lines sl where sl.order_id = so.id and sl.delivered > 0)),
    w as (select * from r where p_show = 'all' or entry is null), f as (select * from w order by day, no limit 500)   -- the sums are of all of them
    select jsonb_build_object('rows', coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'ext_no', f.ext_no, 'store', f.store, 'platform', f.platform, 'order', f.order_id, 'no', f.no, 'day', f.day, 'net', f.total - f.vat, 'vat', f.vat, 'total', f.total,
        'state', f.state, 'attention', f.attention, 'refunded', f.refunded, 'stock', case when coalesce(f.dq, 0) = 0 then 'service' when f.iq >= f.dq then 'full' when f.iq > 0 then 'part' else 'none' end, 'can', f.issue_stock, 'late', f.late,
        'cost', f.cost, 'entry', f.entry, 'entry_no', (select e.no from public.journal_entries e where e.id = f.entry)) order by f.day, f.no), '[]'),
      'n', (select count(*) from w), 'net', (select coalesce(sum(w.total - w.vat), 0) from w), 'vat', (select coalesce(sum(w.vat), 0) from w), 'total', (select coalesce(sum(w.total), 0) from w)) from f);
end $$;
-- for the bell and the menu: empty for who may not, or a company whose stores Waad invoices
create or replace function public.store_books_count(p_company uuid) returns int language plpgsql stable security definer set search_path = public as $$
begin
  if not public.sl_books_can(p_company) or not exists(select 1 from public.store_links where company_id = p_company and invoice_by = 'platform') then return null; end if;
  return (select count(*) from public.store_orders z join public.store_links l on l.id = z.link_id join public.shop_orders s on s.id = z.shop_order_id
     where z.company_id = p_company and z.status = 'accepted' and l.invoice_by = 'platform' and not public.sl_entry_live(z.rev_entry_id)
       and exists(select 1 from public.sales_order_lines sl where sl.order_id = s.order_id and sl.delivered > 0) and not exists(select 1 from public.sales_order_lines sl where sl.order_id = s.order_id and sl.invoiced > 0));
end $$;
-- names the company's entry on the orders it records (p_entry empty = takes it off). The difference between the two is said, not refused: the
-- platform's report may hold fees or other orders
create or replace function public.store_books_cover(p_company uuid, p_ids uuid[], p_entry uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare e public.journal_entries; k int; net numeric; rev numeric;
begin
  if not public.sl_books_can(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(cardinality(p_ids), 0) = 0 or cardinality(p_ids) > 500 then raise exception 'اختر الطلبات (حتى 500)'; end if;
  perform 1 from public.store_orders where id = any(p_ids) and company_id = p_company order by id for update;
  if (select count(*) from public.store_orders where id = any(p_ids) and company_id = p_company and status = 'accepted') <> (select count(distinct i) from unnest(p_ids) i) then raise exception 'أحد الطلبات غير موجود'; end if;
  if p_entry is null then
    update public.store_orders set rev_entry_id = null, rev_by = (select auth.uid()), rev_at = now() where id = any(p_ids) and company_id = p_company;
    get diagnostics k = row_count; return jsonb_build_object('n', k); end if;
  select * into e from public.journal_entries where id = p_entry and company_id = p_company;
  if e.id is null or e.source <> 'manual' then raise exception 'اختر قيدا يوميا سجّلته المنشأة لمبيعات المتجر'; end if;
  if not public.sl_entry_live(p_entry) then raise exception 'هذا القيد معكوس'; end if;
  select coalesce(sum(l.credit - l.debit), 0) into rev from public.journal_lines l join public.accounts a on a.company_id = l.company_id and a.code = l.account_code where l.entry_id = p_entry and a.type = 'rev';
  if rev <= 0 then raise exception 'لا إيراد في هذا القيد'; end if;
  if exists(select 1 from public.store_orders z where z.id = any(p_ids) and public.sl_entry_live(z.rev_entry_id)) then raise exception 'أحد الطلبات سُجّل إيراده من قبل'; end if;
  if exists(select 1 from public.store_orders z join public.store_links l on l.id = z.link_id join public.shop_orders s on s.id = z.shop_order_id where z.id = any(p_ids)
       and (l.invoice_by is distinct from 'platform' or exists(select 1 from public.sales_order_lines sl where sl.order_id = s.order_id and sl.invoiced > 0))) then raise exception 'أحد الطلبات تصدر فاتورته من وعد، وإيراده منها'; end if;
  if exists(select 1 from public.store_orders z join public.shop_orders s on s.id = z.shop_order_id where z.id = any(p_ids) and not exists(select 1 from public.sales_order_lines sl where sl.order_id = s.order_id and sl.delivered > 0)) then
    raise exception 'أحد الطلبات لم يُسلَّم بعد'; end if;
  update public.store_orders set rev_entry_id = p_entry, rev_by = (select auth.uid()), rev_at = now() where id = any(p_ids) and company_id = p_company;
  select count(*), coalesce(sum(total - coalesce((n->>'vat')::numeric, 0)), 0) into k, net from public.store_orders where company_id = p_company and rev_entry_id = p_entry;
  return jsonb_build_object('n', k, 'orders_net', net, 'entry_net', rev, 'diff', rev - net);
end $$;

revoke all on function public.sl_issue(uuid, date), public.sl_issue_back(uuid, text, jsonb, text, date), public.sl_issue_void(uuid, text), public.sl_issue_partial(uuid, uuid, text), public.sl_note_for(uuid), public.sl_late_from(uuid, date), public.sl_entry_live(uuid), public.sl_books_can(uuid) from public, anon, authenticated;
revoke all on function public.store_issue_return(uuid, jsonb, text), public.store_issue_late(uuid, date), public.store_order_issues(uuid), public.store_books_view(uuid, text), public.store_books_count(uuid), public.store_books_cover(uuid, uuid[], uuid) from public, anon;
grant execute on function public.store_issue_return(uuid, jsonb, text), public.store_issue_late(uuid, date), public.store_order_issues(uuid), public.store_books_view(uuid, text), public.store_books_count(uuid), public.store_books_cover(uuid, uuid[], uuid) to authenticated;
drop function public.c63_patch(text, text, text);
notify pgrst, 'reload schema';
