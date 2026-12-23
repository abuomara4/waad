-- 0341: sales, customer service and supply chain «غير مناسبة / ناقصة» (free batch, 23 Dec 2026)
--  1. Customers found on the server: party_find (the reader's own rules apply), for pickers that must not load every customer.
--  2. The discount limit outside the till: with no price rules saved, the till's limit (companies.pos_max_disc) applies to
--     quotes, orders and direct invoices too; an item's minimum price (items.min_price) needs approval below it, at the till too.
--  3. The warehouse of the branch and of the cashier: a till shift has its warehouse (chosen at opening); a sale on the shift takes
--     its stock from it. With the company's switch «كل فرع يبيع من مستودعه» (companies.branch_stock, off: every branch gets a warehouse
--     of its own when created, often empty, so turning it on is the owner's step), a shift and a document with no warehouse chosen
--     take the branch's warehouse; else the default one as before.
--  4. Intercompany credit notes: a credit note on an invoice to a sister company reaches the sister's inbox; one click makes the
--     purchase return (debit note) on the supplier bill made from that invoice.
--  5. The shop's payment methods (cash on delivery, bank transfer to the company's own IBAN), chosen by the buyer; the transfer is
--     confirmed by the company. No card payment (a paid provider per company: owner's decision).
--  6. Components tracked by serial number in production: issued by chosen serials or the oldest in the warehouse, returned to
--     stock with their numbers, kept per order (mo_serials) and traced (sn_mo_trace).
--  7. Standard cost variances: a period's variance report kept as a closed record (std_var_snaps); posting them to the ledger
--     changes how stock is valued (owner's decision), so nothing is posted.

create or replace function public.f5_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i] in src) = 0 then raise exception '0341: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    src := replace(src, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.f5_patch(regprocedure, text[]) from public, anon, authenticated;

-- ================= 1. customers and suppliers found on the server =================
-- SECURITY INVOKER: the reader's own row rules apply (a salesperson limited to his customers finds only them)
create or replace function public.party_find(p_company uuid, p_kind text, p_q text, p_limit int default 30)
returns table(id uuid, name text, name_en text, phone text, vat_no text, active boolean)
language sql stable security invoker set search_path = public as $$
  with q as (select btrim(coalesce(p_q, '')) s),
       e as (select replace(replace(replace(q.s, '\', '\\'), '%', '\%'), '_', '\_') x, q.s from q),
       k as (select '%' || e.x || '%' pat, e.x || '%' pre, e.s from e)
  select p.id, p.name, p.name_en, p.phone, p.vat_no, p.active from public.parties p, k
   where p.company_id = p_company and (p_kind is null or p.kind = p_kind)
     and (k.s = '' or p.name ilike k.pat or p.name_en ilike k.pat or p.phone like k.pat or p.vat_no like k.pat or p.cr_no like k.pat)
   order by (p.active is false), (k.s <> '' and p.name ilike k.pre) desc, p.name
   limit least(greatest(coalesce(p_limit, 30), 1), 100)
$$;
revoke all on function public.party_find(uuid, text, text, int) from public, anon;
grant execute on function public.party_find(uuid, text, text, int) to authenticated;

-- ================= 2. the discount limit and the minimum price everywhere =================
alter table public.items add column if not exists min_price numeric(14,2) check (min_price is null or min_price >= 0);
create or replace function public.item_min_price_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (select auth.uid()) is not null and new.min_price is distinct from (case when tg_op = 'UPDATE' then old.min_price end) and not coalesce(public.has_role(new.company_id, array['owner','admin','finance']), false) then
    raise exception 'السعر الأدنى للصنف يضعه المالك أو المدير أو المدير المالي' using errcode = '42501'; end if;
  return new;
end $$;
revoke all on function public.item_min_price_guard() from public, anon, authenticated;
create trigger items_min_price_guard before insert or update of min_price on public.items for each row execute function public.item_min_price_guard();
create or replace function public.item_min_price_set(p_item uuid, p_price numeric) returns void
language plpgsql security definer set search_path = public as $$
declare it public.items;
begin
  select * into it from public.items where id = p_item;
  if not found or not coalesce(public.has_role(it.company_id, array['owner','admin','finance']), false) then raise exception 'السعر الأدنى للصنف يضعه المالك أو المدير أو المدير المالي' using errcode = '42501'; end if;
  if p_price is not null and p_price < 0 then raise exception 'السعر الأدنى لا يكون سالبا'; end if;
  if p_price is not null and it.sale_price is not null and p_price > it.sale_price then raise exception 'السعر الأدنى أعلى من سعر البيع'; end if;
  update public.items set min_price = round(p_price, 2) where id = p_item;
end $$;
revoke all on function public.item_min_price_set(uuid, numeric) from public, anon;
grant execute on function public.item_min_price_set(uuid, numeric) to authenticated;

-- the rules: with none saved, the till's limit; and a line under the item's minimum price waits for approval
select public.f5_patch('public.price_issues_for(uuid, uuid, jsonb)', array[
  $q$  select * into r from public.sales_price_rules where company_id = p_company;
  if not found then return '[]'::jsonb; end if;$q$,
  $q$  select * into r from public.sales_price_rules where company_id = p_company;
  if not found then   -- 0341: no rules saved: the till's discount limit holds on quotes, orders and invoices too
    r.company_id := p_company; r.disc_limit := (select pos_max_disc from public.companies where id = p_company); r.below_cost := 'off'; r.margin_act := 'warn';
  end if;$q$,
  $q$      net := coalesce((l->>'net')::numeric, 0);$q$,
  $q$      net := coalesce((l->>'net')::numeric, 0);
      if it.min_price is not null and net < it.min_price - 0.005 then   -- 0341
        outj := outj || jsonb_build_object('i', i, 'item', it.id, 'code', it.code, 'name', it.name, 'kind', 'floor', 'act', 'approve', 'lim', it.min_price); end if;$q$]);
select public.f5_patch('public.price_inv_check()', array[
  $q$if (select auth.uid()) is null or not exists(select 1 from public.sales_price_rules where company_id = new.company_id) then return null; end if;$q$,
  $q$if (select auth.uid()) is null then return null; end if;   -- 0341: the till's limit holds when no rules are saved$q$]);
-- with no rules saved, an approver's own document passes (written down), as a direct invoice does
select public.f5_patch('public.so_price_mark(uuid)', array[
  $q$  h := md5($q$,
  $q$  if not exists(select 1 from public.sales_price_rules where company_id = o.company_id) and coalesce(public.price_can_approve(o.company_id), false) then   -- 0341
    update public.sales_orders set price_appr = null, price_issues = iss, price_hash = null, price_by = (select auth.uid()) where id = p_id;
    insert into public.price_overrides(company_id, doc_kind, doc_id, doc_no, party_id, kind, issues, note) values (o.company_id, o.kind, o.id, o.no, o.party_id, 'role', iss, 'بصلاحية المعتمد (حد خصم الكاشير)');
    return;
  end if;
  h := md5($q$]);
-- the till: under the item's minimum price only the owner, an admin or finance
select public.f5_patch('public.pos_sale(uuid, uuid, jsonb, numeric, numeric, jsonb)', array[
  $q$if pr is null or q is null or q <= 0 or pr < 0 then raise exception 'تحقق من الكمية والسعر'; end if;$q$,
  $q$if pr is null or q is null or q <= 0 or pr < 0 then raise exception 'تحقق من الكمية والسعر'; end if;
    if it.min_price is not null and pr < it.min_price - 0.005 and not mgr then raise exception 'سعر «%» أقل من السعر الأدنى للصنف (%)', it.name, it.min_price; end if;   -- 0341$q$]);

-- ================= 3. the warehouse of the branch and of the cashier =================
alter table public.pos_shifts add column if not exists warehouse_id uuid references public.warehouses(id) on delete set null;
alter table public.companies add column if not exists branch_stock boolean not null default false;
create index if not exists pos_shifts_wh on public.pos_shifts(warehouse_id);
-- internal: the caller's warehouse in this transaction: the till shift being sold on, else his branch's active warehouse (when the
-- company sells from each branch's warehouse)
create or replace function public.wh_pick(p_company uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select s.warehouse_id from public.pos_shifts s join public.warehouses w on w.id = s.warehouse_id and w.active
      where s.id = nullif(current_setting('waad.pos_shift', true), '')::uuid and s.company_id = p_company),
    (select b.warehouse_id from public.members m join public.branches b on b.id = m.branch_id join public.warehouses w on w.id = b.warehouse_id and w.active and w.company_id = p_company
      where m.company_id = p_company and m.user_id = (select auth.uid()) and (select c.branch_stock from public.companies c where c.id = p_company)))
$$;
revoke all on function public.wh_pick(uuid) from public, anon, authenticated;
-- the screens' default warehouse: the caller's branch warehouse (null for others)
create or replace function public.my_wh(p_company uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select case when coalesce(public.is_member(p_company), false) then public.wh_pick(p_company) end
$$;
revoke all on function public.my_wh(uuid) from public, anon;
grant execute on function public.my_wh(uuid) to authenticated;

create or replace function public.doc_wh() returns trigger
language plpgsql security definer set search_path = public as $$
declare cfg uuid := nullif(current_setting('waad.wh', true), '')::uuid; w uuid;
begin
  if cfg is not null and exists(select 1 from public.warehouses where id = cfg and company_id = new.company_id) then new.warehouse_id := cfg;
  elsif new.warehouse_id is null then
    if tg_table_name = 'sales_orders' then
      if new.quote_id is not null then select warehouse_id into new.warehouse_id from public.sales_orders where id = new.quote_id; end if;
    end if;
    -- 0341: the till shift's warehouse, else the document's branch warehouse (companies.branch_stock), else the default
    if new.warehouse_id is null and tg_table_name = 'sales_invoices' then
      select s.warehouse_id into w from public.pos_shifts s join public.warehouses x on x.id = s.warehouse_id and x.active
       where s.id = nullif(current_setting('waad.pos_shift', true), '')::uuid and s.company_id = new.company_id;
      new.warehouse_id := w;
    end if;
    if new.warehouse_id is null and new.branch_id is not null and (select c.branch_stock from public.companies c where c.id = new.company_id) then
      select b.warehouse_id into w from public.branches b join public.warehouses x on x.id = b.warehouse_id and x.active and x.company_id = new.company_id where b.id = new.branch_id;
      new.warehouse_id := w;
    end if;
    new.warehouse_id := coalesce(new.warehouse_id, public.wh_default(new.company_id));
  end if;
  return new;
end $$;
revoke all on function public.doc_wh() from public, anon, authenticated;
-- kits sold beyond their stock are assembled in the same warehouse the sale takes
select public.f5_patch('public.post_sales_invoice_sn(uuid, jsonb)', array[
  $q$w := coalesce(nullif(p_doc->>'warehouse', '')::uuid, public.wh_cfg(p_company), public.wh_default(p_company));$q$,
  $q$w := coalesce(nullif(p_doc->>'warehouse', '')::uuid, (select x.id from public.warehouses x where x.id = nullif(current_setting('waad.wh', true), '')::uuid and x.company_id = p_company), public.wh_pick(p_company), public.wh_default(p_company));   -- 0341$q$]);

drop function if exists public.pos_shift_open(uuid, numeric);
create or replace function public.pos_shift_open(p_company uuid, p_float numeric, p_wh uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare sid uuid; w uuid;
begin
  perform public.require_fin(p_company, 'sales');
  if coalesce(p_float, 0) < 0 then raise exception 'رصيد الصندوق لا يكون سالبا'; end if;
  if exists(select 1 from public.pos_shifts where company_id = p_company and opened_by = auth.uid() and status = 'open') then raise exception 'لديك وردية مفتوحة'; end if;
  -- 0341: the shift sells from the chosen warehouse (within the cashier's branches), else his branch's (companies.branch_stock), else the default
  if p_wh is not null then
    if not exists(select 1 from public.warehouses where id = p_wh and company_id = p_company and active) then raise exception 'المستودع غير موجود أو موقوف'; end if;
    if not coalesce(public.wh_ok(p_wh), false) then raise exception 'المستودع خارج فروعك' using errcode = '42501'; end if;
  end if;
  w := coalesce(p_wh, public.wh_pick(p_company));
  insert into public.pos_shifts(company_id, no, opening_float, warehouse_id) values (p_company, public.next_doc_no(p_company, 'SHF'), round(coalesce(p_float, 0), 2), w) returning id into sid;
  return sid;
end $$;
revoke all on function public.pos_shift_open(uuid, numeric, uuid) from public, anon;
grant execute on function public.pos_shift_open(uuid, numeric, uuid) to authenticated;

-- ================= 4. intercompany credit notes =================
create table public.ic_cn_docs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,        -- the receiver
  src_company uuid not null references public.companies(id) on delete cascade,
  src_cn uuid not null unique references public.credit_notes(id) on delete cascade,
  ic_doc_id uuid not null references public.ic_docs(id) on delete cascade,
  src_no text not null, src_date date not null, reason text,
  subtotal numeric(14,2) not null default 0, vat numeric(14,2) not null default 0, total numeric(14,2) not null default 0,
  status text not null default 'pending' check (status in ('pending','posted','rejected')),
  cn_id uuid references public.credit_notes(id) on delete set null, note text check (length(note) <= 300),
  decided_by uuid, decided_at timestamptz, created_at timestamptz not null default now()
);
create index ic_cn_docs_co on public.ic_cn_docs(company_id, status);
create index ic_cn_docs_src on public.ic_cn_docs(src_company);
create index ic_cn_docs_ic on public.ic_cn_docs(ic_doc_id);
create index ic_cn_docs_cn on public.ic_cn_docs(cn_id);
create or replace function public.ic_cn_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare d public.ic_docs;
begin
  if new.kind <> 'sales' then return null; end if;
  select * into d from public.ic_docs where src_invoice = new.doc_id and src_company = new.company_id;
  if not found then return null; end if;
  insert into public.ic_cn_docs(company_id, src_company, src_cn, ic_doc_id, src_no, src_date, reason, subtotal, vat, total)
  values (d.company_id, new.company_id, new.id, d.id, new.no, new.date, left(new.reason, 300), new.subtotal, new.vat, new.total)
  on conflict (src_cn) do update set subtotal = excluded.subtotal, vat = excluded.vat, total = excluded.total where ic_cn_docs.status = 'pending';   -- the totals are written after the lines
  return null;
end $$;
revoke all on function public.ic_cn_trg() from public, anon, authenticated;
create trigger credit_notes_ic after insert or update of subtotal, vat, total on public.credit_notes for each row execute function public.ic_cn_trg();
-- the note's lines matched to the receiver's bill: the bill was made line by line from the invoice, in the same order
create or replace function public.ic_cn_lines(p_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with x as (select c.*, d.src_invoice, d.bill_id from public.ic_cn_docs c join public.ic_docs d on d.id = c.ic_doc_id where c.id = p_id),
       il as (select sl.id, row_number() over (order by sl.id) n from public.sales_invoice_lines sl, x where sl.invoice_id = x.src_invoice),
       bl as (select pl.id, row_number() over (order by pl.id) n from public.purchase_bill_lines pl, x where pl.bill_id = x.bill_id)
  select coalesce(jsonb_agg(jsonb_build_object('src_line', l.src_line, 'bill_line', bl.id, 'code', i.code, 'name', i.name, 'qty', l.qty, 'price', l.unit_price, 'rate', l.vat_rate, 'amount', l.amount, 'vat', l.vat) order by l.id), '[]')
    from x join public.credit_note_lines l on l.note_id = x.src_cn left join il on il.id = l.src_line left join bl on bl.n = il.n left join public.items i on i.id = l.item_id
$$;
revoke all on function public.ic_cn_lines(uuid) from public, anon, authenticated;
create or replace function public.ic_cn_view(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c public.ic_cn_docs; d public.ic_docs;
begin
  select * into c from public.ic_cn_docs where id = p_id;
  if not found or not coalesce(public.fin_can(c.company_id, 'purch'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into d from public.ic_docs where id = c.ic_doc_id;
  return to_jsonb(c) || jsonb_build_object('seller', (select name from public.companies where id = c.src_company), 'inv_no', d.src_no, 'ic_status', d.status, 'bill_id', d.bill_id,
    'bill_no', (select no from public.purchase_bills where id = d.bill_id), 'lines', public.ic_cn_lines(p_id));
end $$;
create or replace function public.ic_cn_post(p_id uuid, p_date date default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare c public.ic_cn_docs; d public.ic_docs; b public.purchase_bills; ls jsonb := '[]'; l jsonb; nid uuid;
begin
  select * into c from public.ic_cn_docs where id = p_id for update;
  if not found then raise exception 'المستند غير موجود'; end if;
  perform public.require_fin(c.company_id, 'purch');
  if c.status <> 'pending' then raise exception 'قُرر هذا المستند من قبل'; end if;
  select * into d from public.ic_docs where id = c.ic_doc_id;
  if d.status <> 'billed' or d.bill_id is null then raise exception 'أنشئ فاتورة المورد من فاتورة الشقيقة أولا، ثم سجّل إشعارها'; end if;
  select * into b from public.purchase_bills where id = d.bill_id;
  if b.status <> 'posted' then raise exception 'فاتورة المورد ملغاة: سجّل الإشعار يدويا'; end if;
  for l in select * from jsonb_array_elements(public.ic_cn_lines(p_id)) loop
    if nullif(l->>'bill_line', '') is null then raise exception 'في الإشعار بند لا يقابله بند في فاتورة المورد: سجّله يدويا'; end if;
    ls := ls || jsonb_build_array(jsonb_build_object('line', (l->>'bill_line')::bigint, 'qty', (l->>'qty')::numeric));
  end loop;
  if jsonb_array_length(ls) = 0 then raise exception 'الإشعار بلا بنود'; end if;
  nid := public.post_credit_note(c.company_id, jsonb_build_object('kind', 'purchase', 'doc', b.id, 'date', least(greatest(coalesce(p_date, c.src_date), b.date), current_date),
           'reason', left('إشعار دائن من شركة المجموعة ' || c.src_no || coalesce(' — ' || c.reason, ''), 300), 'lines', ls));
  update public.ic_cn_docs set status = 'posted', cn_id = nid, decided_by = (select auth.uid()), decided_at = now() where id = p_id;
  return nid;
end $$;
create or replace function public.ic_cn_reject(p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.ic_cn_docs;
begin
  select * into c from public.ic_cn_docs where id = p_id for update;
  if not found then raise exception 'المستند غير موجود'; end if;
  perform public.require_fin(c.company_id, 'purch');
  if c.status <> 'pending' then raise exception 'قُرر هذا المستند من قبل'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  update public.ic_cn_docs set status = 'rejected', note = left(btrim(p_reason), 300), decided_by = (select auth.uid()), decided_at = now() where id = p_id;
end $$;

-- ================= 5. the shop's payment methods =================
create table public.shop_pay_settings (
  company_id uuid primary key references public.companies(id) on delete cascade,
  methods text[] not null default '{}' check (methods <@ array['cod','transfer']),
  iban text check (iban is null or iban ~ '^SA[0-9]{22}$'), bank text check (length(bank) <= 80), holder text check (length(holder) <= 120),
  updated_by uuid, updated_at timestamptz not null default now()
);
alter table public.shop_orders add column if not exists pay_method text check (pay_method in ('cod','transfer')), add column if not exists pay_ref text check (length(pay_ref) <= 80),
  add column if not exists paid_at timestamptz, add column if not exists paid_by uuid;
grant select (pay_method, pay_ref, paid_at, paid_by) on public.shop_orders to authenticated;
create or replace function public.shop_pay_set(p_company uuid, p_methods text[], p_iban text, p_bank text, p_holder text) returns void
language plpgsql security definer set search_path = public as $$
declare ib text := nullif(upper(regexp_replace(coalesce(p_iban, ''), '\s', '', 'g')), '');
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','finance']), false) then raise exception 'للمالك ومدير النظام والمالية' using errcode = '42501'; end if;
  if not coalesce(p_methods, '{}') <@ array['cod','transfer'] then raise exception 'طريقة دفع غير معروفة'; end if;
  if 'transfer' = any(coalesce(p_methods, '{}')) and ib is null then raise exception 'أدخل آيبان حساب المنشأة للتحويل'; end if;
  if ib is not null and ib !~ '^SA[0-9]{22}$' then raise exception 'الآيبان السعودي يبدأ بـ SA ويتبعه 22 رقما'; end if;
  insert into public.shop_pay_settings(company_id, methods, iban, bank, holder, updated_by, updated_at)
  values (p_company, coalesce(p_methods, '{}'), ib, nullif(left(btrim(coalesce(p_bank, '')), 80), ''), nullif(left(btrim(coalesce(p_holder, '')), 120), ''), (select auth.uid()), now())
  on conflict (company_id) do update set methods = excluded.methods, iban = excluded.iban, bank = excluded.bank, holder = excluded.holder, updated_by = excluded.updated_by, updated_at = now();
end $$;
revoke all on function public.shop_pay_set(uuid, text[], text, text, text) from public, anon;
grant execute on function public.shop_pay_set(uuid, text[], text, text, text) to authenticated;
-- the visitor sees the methods and, for a transfer, the company's account
select public.f5_patch('public.shop_view(text)', array[
  $q$'return_days', s.shop_return_days, 'delivery_days', s.shop_delivery_days)),$q$,
  $q$'return_days', s.shop_return_days, 'delivery_days', s.shop_delivery_days)),
    'pay', (select jsonb_strip_nulls(jsonb_build_object('methods', to_jsonb(ps.methods), 'iban', case when 'transfer' = any(ps.methods) then ps.iban end,
       'bank', case when 'transfer' = any(ps.methods) then ps.bank end, 'holder', case when 'transfer' = any(ps.methods) then coalesce(ps.holder, c.name) end))
       from public.shop_pay_settings ps where ps.company_id = c.id and cardinality(ps.methods) > 0),$q$]);
drop function if exists public.shop_order(text, text, text, text, text, text, text, jsonb, boolean);
create or replace function public.shop_order(p_key text, p_name text, p_phone text, p_email text, p_city text, p_address text, p_note text, p_lines jsonb, p_terms_ok boolean default false, p_pay text default null) returns text
language plpgsql security definer set search_path = public as $$
declare c public.companies; v_ip text := public.chat_ip(); l jsonb; it public.items; ls jsonb := '[]'; tot numeric := 0; q numeric; v text; s public.sales_settings; pm text[];
begin
  if coalesce(p_key, '') !~ '^[0-9a-f]{32}$' then raise exception 'المتجر غير متاح'; end if;
  select * into c from public.companies where shop_key = p_key;
  if not found or not public.module_on(c.id, 'sales') then raise exception 'المتجر غير متاح'; end if;
  s := public.sales_cfg(c.id);
  -- when the company has written its terms, the buyer confirms he read them before ordering
  if coalesce(s.shop_terms, s.shop_returns) is not null and not coalesce(p_terms_ok, false) then raise exception 'اطّلع على الشروط وسياسة الإرجاع ووافق عليها أولا'; end if;
  -- 0341: when the company offers payment methods, the buyer picks one of them
  select methods into pm from public.shop_pay_settings where company_id = c.id;
  if cardinality(coalesce(pm, '{}')) > 0 and not (coalesce(p_pay, '') = any(pm)) then raise exception 'اختر طريقة الدفع'; end if;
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
  insert into public.shop_orders(company_id, no, name, phone, email, city, address, note, lines, est_total, ip, terms_ok_at, deliver_by, pay_method)
  values (c.id, v, left(btrim(coalesce(p_name, '')), 80), btrim(coalesce(p_phone, '')), nullif(lower(btrim(coalesce(p_email, ''))), ''), nullif(left(btrim(coalesce(p_city, '')), 60), ''),
          nullif(left(btrim(coalesce(p_address, '')), 300), ''), nullif(left(btrim(coalesce(p_note, '')), 1000), ''), ls, round(tot, 2), v_ip,
          case when p_terms_ok then now() end, case when s.shop_delivery_days is not null then public.riyadh_today() + s.shop_delivery_days end,
          case when cardinality(coalesce(pm, '{}')) > 0 then p_pay end);
  return v;
end $$;
revoke all on function public.shop_order(text, text, text, text, text, text, text, jsonb, boolean, text) from public;
grant execute on function public.shop_order(text, text, text, text, text, text, text, jsonb, boolean, text) to anon, authenticated;
-- the company confirms the transfer reached its account (its own bank statement); written down with who and when
create or replace function public.shop_pay_confirm(p_id uuid, p_ref text) returns void
language plpgsql security definer set search_path = public as $$
declare o public.shop_orders;
begin
  select * into o from public.shop_orders where id = p_id for update;
  if not found then raise exception 'الطلب غير موجود'; end if;
  perform public.require_fin(o.company_id, 'sales');
  if o.pay_method is distinct from 'transfer' then raise exception 'الطلب ليس بالتحويل البنكي'; end if;
  if o.paid_at is not null then raise exception 'أُكّد التحويل من قبل'; end if;
  if length(btrim(coalesce(p_ref, ''))) < 3 then raise exception 'اكتب رقم الحوالة أو مرجعها في كشف الحساب'; end if;
  update public.shop_orders set pay_ref = left(btrim(p_ref), 80), paid_at = now(), paid_by = (select auth.uid()) where id = p_id;
end $$;
revoke all on function public.shop_pay_confirm(uuid, text) from public, anon;
grant execute on function public.shop_pay_confirm(uuid, text) to authenticated;

-- ================= 6. serial-numbered components in production =================
create table public.mo_serials (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  mo_id uuid not null references public.production_orders(id) on delete cascade,
  issue_id uuid references public.mo_issues(id) on delete cascade,
  item_id uuid not null references public.items(id), serial text not null,
  dir smallint not null check (dir in (1, -1)),        -- 1 into the order, -1 back to stock
  at timestamptz not null default now()
);
create index mo_serials_mo on public.mo_serials(mo_id);
create index mo_serials_co on public.mo_serials(company_id, serial);
create index mo_serials_iss on public.mo_serials(issue_id);
create index mo_serials_item on public.mo_serials(item_id);
-- internal: take serial-numbered units into an order: the serials chosen (waad.mo_sn = {item: [serials]}) or the oldest in the warehouse
create or replace function public.mo_take_sn(p_issue uuid, p_wh uuid, p_item uuid, p_qty numeric, p_date date) returns numeric
language plpgsql security definer set search_path = public as $$
declare i public.mo_issues; o public.production_orders; it public.items; want text[]; got text[]; v numeric; bad text;
begin
  select * into i from public.mo_issues where id = p_issue;
  select * into o from public.production_orders where id = i.mo_id;
  select * into it from public.items where id = p_item;
  if p_qty <> trunc(p_qty) then raise exception 'كمية «%» عدد صحيح: كل وحدة برقم تسلسلي', it.name; end if;
  want := public.sn_list(nullif(current_setting('waad.mo_sn', true), '')::jsonb -> p_item::text);
  if cardinality(want) > 0 then
    if cardinality(want) <> p_qty then raise exception 'الصنف «%» يحتاج % رقماً تسلسلياً (أُدخل %)', it.name, p_qty, cardinality(want); end if;
    select string_agg(x, '، ') into bad from unnest(want) x
     where not exists(select 1 from public.item_serials s where s.company_id = o.company_id and s.item_id = p_item and s.serial = x and s.status = 'in_stock' and (s.warehouse_id is null or s.warehouse_id = p_wh));
    if bad is not null then raise exception 'أرقام تسلسلية غير متوفرة في المستودع للصنف «%»: %', it.name, bad; end if;
    got := want;
  else
    select array_agg(serial order by in_date nulls first, created_at, serial) into got from (
      select s.serial, s.in_date, s.created_at from public.item_serials s where s.company_id = o.company_id and s.item_id = p_item and s.status = 'in_stock' and (s.warehouse_id is null or s.warehouse_id = p_wh)
       order by s.in_date nulls first, s.created_at, s.serial limit p_qty::int for update) z;
    if cardinality(coalesce(got, '{}')) < p_qty then raise exception 'لا تكفي الأرقام التسلسلية المتوفرة من «%» في المستودع (المتوفر %)', it.name, cardinality(coalesce(got, '{}')); end if;
  end if;
  v := public.stock_cost_out(p_item, p_wh, p_qty);
  insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note) values (o.company_id, p_item, p_wh, p_date, -p_qty, -v, 'production', o.id, 'صرف لأمر الإنتاج ' || o.no);
  insert into public.mo_issue_lines(issue_id, company_id, mo_id, item_id, qty, value) values (p_issue, o.company_id, o.id, p_item, p_qty, v);
  update public.item_serials set status = 'sold', out_kind = 'mo', out_id = o.id, out_date = p_date where company_id = o.company_id and item_id = p_item and serial = any(got);
  insert into public.mo_serials(company_id, mo_id, issue_id, item_id, serial, dir) select o.company_id, o.id, p_issue, p_item, x, 1 from unnest(got) x;
  return v;
end $$;
revoke all on function public.mo_take_sn(uuid, uuid, uuid, numeric, date) from public, anon, authenticated;
-- internal: serial-numbered units back from an order: the serials chosen, else the last ones issued to it
create or replace function public.mo_back_sn(p_issue uuid, p_wh uuid, p_item uuid, p_qty numeric) returns void
language plpgsql security definer set search_path = public as $$
declare i public.mo_issues; o public.production_orders; it public.items; want text[]; got text[]; bad text;
begin
  select * into i from public.mo_issues where id = p_issue;
  select * into o from public.production_orders where id = i.mo_id;
  select * into it from public.items where id = p_item;
  if p_qty <> trunc(p_qty) then raise exception 'كمية «%» عدد صحيح: كل وحدة برقم تسلسلي', it.name; end if;
  want := public.sn_list(nullif(current_setting('waad.mo_sn', true), '')::jsonb -> p_item::text);
  if cardinality(want) > 0 then
    if cardinality(want) <> p_qty then raise exception 'الصنف «%» يحتاج % رقماً تسلسلياً (أُدخل %)', it.name, p_qty, cardinality(want); end if;
    select string_agg(x, '، ') into bad from unnest(want) x
     where not exists(select 1 from public.item_serials s where s.item_id = p_item and s.serial = x and s.status = 'sold' and s.out_kind = 'mo' and s.out_id = o.id);
    if bad is not null then raise exception 'أرقام لم تُصرف لهذا الأمر: %', bad; end if;
    got := want;
  else
    select array_agg(z.serial) into got from (select s.serial from public.item_serials s join public.mo_serials m on m.mo_id = o.id and m.item_id = s.item_id and m.serial = s.serial and m.dir = 1
      where s.item_id = p_item and s.status = 'sold' and s.out_kind = 'mo' and s.out_id = o.id group by s.serial order by max(m.id) desc limit p_qty::int) z;
    if cardinality(coalesce(got, '{}')) < p_qty then raise exception 'لم يُصرف لهذا الأمر من «%» إلا % برقم تسلسلي', it.name, cardinality(coalesce(got, '{}')); end if;
  end if;
  update public.item_serials set status = 'in_stock', out_kind = null, out_id = null, out_date = null, warehouse_id = p_wh where item_id = p_item and serial = any(got);
  insert into public.mo_serials(company_id, mo_id, issue_id, item_id, serial, dir) select o.company_id, o.id, p_issue, p_item, x, -1 from unnest(got) x;
end $$;
revoke all on function public.mo_back_sn(uuid, uuid, uuid, numeric) from public, anon, authenticated;
select public.f5_patch('public.bom_norm(uuid, uuid, jsonb)', array[
  $q$    if ci.track_serial then raise exception 'المكوّن «%» يتتبع أرقاما تسلسلية، ولا يُستهلك في التصنيع هنا بعد', ci.name; end if;
$q$, '']);
select public.f5_patch('public.mo_take(uuid, uuid, uuid, numeric, date)', array[
  $q$if it.track_serial then raise exception 'الصنف «%» يتتبع أرقاما تسلسلية، ولا يُصرف للإنتاج هنا', it.name; end if;$q$,
  $q$if it.track_serial then return public.mo_take_sn(p_issue, p_wh, p_item, p_qty, p_date); end if;   -- 0341$q$]);
select public.f5_patch('public.mo_put_back(uuid, uuid, uuid, numeric, date)', array[
  $q$  if lft > 0.0005 then raise exception 'تعذّر إرجاع كامل الكمية إلى دفعاتها'; end if;$q$,
  $q$  if lft > 0.0005 then raise exception 'تعذّر إرجاع كامل الكمية إلى دفعاتها'; end if;
  if it.track_serial then perform public.mo_back_sn(p_issue, p_wh, p_item, p_qty); end if;   -- 0341$q$]);
-- the one-step finish does not pick serials: such an order is finished from «تنفيذ الإنتاج»
select public.f5_patch('public.mo_complete(uuid, date, text, date, jsonb)', array[
  $q$     or exists(select 1 from public.mo_materials m where m.mo_id = o.id and m.sub_of is not null) then$q$,
  $q$     or exists(select 1 from public.mo_materials m where m.mo_id = o.id and m.sub_of is not null)
     or exists(select 1 from public.boms b0 join public.bom_lines bl0 on bl0.bom_id = b0.id join public.items i0 on i0.id = bl0.item_id where b0.company_id = o.company_id and b0.item_id = o.item_id and i0.track_serial) then$q$]);
-- the screen's issue / return with chosen serials: p_serials = {item: [serials]}
create or replace function public.mo_issue_sn(p_mo uuid, p_kind text, p_lines jsonb, p_date date, p_reason text, p_serials jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r jsonb;
begin
  if p_serials is not null and jsonb_typeof(p_serials) <> 'object' then raise exception 'الأرقام التسلسلية غير صحيحة'; end if;
  perform set_config('waad.mo_sn', coalesce(p_serials, '{}')::text, true);
  r := public.mo_issue(p_mo, p_kind, p_lines, p_date, p_reason);
  perform set_config('waad.mo_sn', '', true);
  return r;
end $$;
revoke all on function public.mo_issue_sn(uuid, text, jsonb, date, text, jsonb) from public, anon;
grant execute on function public.mo_issue_sn(uuid, text, jsonb, date, text, jsonb) to authenticated;
-- where a serial number went: the orders it was issued to (or came back from) and what they made
create or replace function public.sn_mo_trace(p_company uuid, p_serial text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.fin_can(p_company, 'stock'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(btrim(coalesce(p_serial, ''))) < 1 then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('serial', m.serial, 'item', i.code || ' · ' || i.name, 'dir', m.dir, 'at', m.at, 'mo', o.id, 'mo_no', o.no, 'status', o.status,
      'product', p.code || ' · ' || p.name, 'batch', o.batch, 'done_on', o.done_on) order by m.at, m.id)
    from public.mo_serials m join public.production_orders o on o.id = m.mo_id join public.items i on i.id = m.item_id join public.items p on p.id = o.item_id
   where m.company_id = p_company and m.serial = btrim(p_serial) and (o.warehouse_id is null or coalesce(public.wh_ok(o.warehouse_id), false))), '[]'::jsonb);
end $$;
revoke all on function public.sn_mo_trace(uuid, text) from public, anon;
grant execute on function public.sn_mo_trace(uuid, text) to authenticated;

-- ================= 7. standard cost variances kept per period =================
create table public.std_var_snaps (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  date_from date not null, date_to date not null check (date_to >= date_from),
  data jsonb not null, totals jsonb not null default '{}',
  note text check (length(note) <= 300), by_name text, created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index std_var_snaps_co on public.std_var_snaps(company_id, date_to desc);
create or replace function public.std_var_close(p_company uuid, p_from date, p_to date, p_note text) returns uuid
language plpgsql security definer set search_path = public as $$
declare r jsonb; sid uuid;
begin
  if not (coalesce(public.has_role(p_company, array['owner','admin','finance']), false) or coalesce(public.fin_can(p_company, 'je'), false)) then raise exception 'إقفال الانحرافات للمالية' using errcode = '42501'; end if;
  if p_to > public.riyadh_today() then raise exception 'الفترة تنتهي اليوم أو قبله'; end if;
  if exists(select 1 from public.std_var_snaps where company_id = p_company and daterange(date_from, date_to, '[]') && daterange(p_from, p_to, '[]')) then
    raise exception 'فترة متداخلة مع إقفال سابق'; end if;
  r := public.std_variance(p_company, p_from, p_to);
  insert into public.std_var_snaps(company_id, date_from, date_to, data, totals, note, by_name)
  values (p_company, p_from, p_to, r, coalesce(r->'totals', '{}'), nullif(left(btrim(coalesce(p_note, '')), 300), ''), public.signer_name(p_company)) returning id into sid;
  return sid;
end $$;
revoke all on function public.std_var_close(uuid, date, date, text) from public, anon;
grant execute on function public.std_var_close(uuid, date, date, text) to authenticated;

-- ================= rules, change log, the read-only guard, grants =================
do $$
declare t text; r text;
begin
  for t, r in values
    ('ic_cn_docs','company_id in (select public.perm_cos(''purch'')) or src_company in (select public.perm_cos(''sales''))'),
    ('shop_pay_settings','company_id in (select public.perm_cos(''sales'')) or company_id in (select public.role_cos(array[''owner'',''admin'',''finance'']))'),
    ('mo_serials','mo_id in (select p.id from public.production_orders p)'),
    ('std_var_snaps','company_id in (select public.role_cos(array[''owner'',''admin'',''finance''])) or company_id in (select public.perm_cos(''je'')) or company_id in (select public.perm_cos(''reports''))') loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('create policy %I on public.%I for select using (%s)', t || '_r', t, r);
    execute format('grant select on public.%I to authenticated', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
    if t <> 'mo_serials' then
      execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t); end if;
  end loop;
end $$;
revoke all on function public.ic_cn_view(uuid), public.ic_cn_post(uuid, date), public.ic_cn_reject(uuid, text) from public, anon;
grant execute on function public.ic_cn_view(uuid), public.ic_cn_post(uuid, date), public.ic_cn_reject(uuid, text) to authenticated;
drop function public.f5_patch(regprocedure, text[]);
notify pgrst, 'reload schema';
