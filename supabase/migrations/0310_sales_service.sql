-- 0310: sales and customer service — the «ناقصة» list (2026-12-21, batch b5) and the consultant's corrections.
-- Nothing here states a law: return and delivery periods, the VAT treatment of an early-payment discount and the shop's legal texts are
-- company settings the company fills in and checks («للتحقق»). Waad claims no link with any authority or payment gateway.
-- What it does:
--   1. Sales settings per company (sales_settings / sales_cfg). No row = the behaviour before 0310.
--   2. Unit prices with 2 (default), 3 or 4 decimals; line amounts and VAT stay in halalas, as ZATCA's tests expect.
--   3. Quotes and orders in a foreign currency (the books stay in riyals); the invoice of such an order keeps the currency.
--   4. Credit checked when the order is saved and before goods leave (company setting), with every override written down: who, why,
--      up to what exposure. The invoice's old role bypass is now recorded too. Optional stop after N days overdue.
--   5. Blanket sales orders: a yearly quantity and price per item, release orders drawn from it, never above what is left.
--   6. Pipelines with the company's own stages; leads imported from Excel with duplicates found; the opportunity, order, quote and
--      ticket lists paged and searched on the server.
--   7. Price lists with dates and seasonal lists; early-payment discount by a credit note when the company chooses it.
--   8. Targets per item, category, quarter or year; per invoice / customer / item / rep margins.
--   9. Till returns and exchanges, a supervisor code for returns, cancelling sent orders and opening the drawer; branch comparison by hour.
--  10. The shop shows the company's legal details and its own terms; delivery and return dates are followed.
--  11. Lead forms to embed in the company's site; the installed base per customer; field visits with coordinates and a route order.
--  12. Print templates for commercial documents; intercompany invoices become the sister's draft supplier bill on its approval;
--      a salesperson may be limited to his own customers.

-- replace exact texts inside a function's current definition (dropped at the end of this file)
create or replace function public.b5_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i] in src) = 0 then raise exception '0310: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    src := replace(src, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.b5_patch(regprocedure, text[]) from public, anon, authenticated;

-- ================= 0. settings =================
create table public.sales_settings (
  company_id uuid primary key references public.companies(id) on delete cascade,
  price_dec int not null default 2 check (price_dec between 2 and 4),
  credit_at text not null default 'invoice' check (credit_at in ('invoice','order')),
  credit_strict boolean not null default false,          -- the role bypass at invoice needs a written approval too
  credit_hold_days int check (credit_hold_days is null or credit_hold_days between 1 and 365),
  rep_own boolean not null default false,                 -- a salesperson sees only his own customers and documents
  rep_managers uuid[] not null default '{}',              -- users who still see everything
  early_disc_vat text not null default 'none' check (early_disc_vat in ('none','note')),
  sup_actions text[] not null default '{}' check (sup_actions <@ array['return','cancel','drawer']),
  ic_inbox boolean not null default true,                 -- invoices to a sister company wait in its inbox
  shop_return_days int check (shop_return_days is null or shop_return_days between 1 and 90),
  shop_delivery_days int check (shop_delivery_days is null or shop_delivery_days between 1 and 90),
  shop_terms text check (length(shop_terms) <= 4000), shop_returns text check (length(shop_returns) <= 4000),
  shop_delivery text check (length(shop_delivery) <= 2000), shop_payment text check (length(shop_payment) <= 2000), shop_warranty text check (length(shop_warranty) <= 2000),
  shop_contact_phone text check (length(shop_contact_phone) <= 30), shop_contact_email text check (length(shop_contact_email) <= 120),
  doc_tpl jsonb not null default '{}'::jsonb,
  updated_by uuid, updated_at timestamptz not null default now()
);
alter table public.sales_settings enable row level security;
create policy sales_settings_read on public.sales_settings for select using (company_id in (select public.perm_cos('sales')) or company_id in (select public.role_cos(array['owner','admin','finance'])));
grant select on public.sales_settings to authenticated;

create or replace function public.sales_cfg(p_company uuid) returns public.sales_settings
language plpgsql stable security definer set search_path = public as $$
declare s public.sales_settings;
begin
  select * into s from public.sales_settings where company_id = p_company;
  if not found then
    s.company_id := p_company; s.price_dec := 2; s.credit_at := 'invoice'; s.credit_strict := false; s.rep_own := false; s.rep_managers := '{}';
    s.early_disc_vat := 'none'; s.sup_actions := '{}'; s.ic_inbox := true; s.doc_tpl := '{}'; end if;
  return s;
end $$;
revoke all on function public.sales_cfg(uuid) from public, anon, authenticated;
create or replace function public.price_dec(p_company uuid) returns int language sql stable security definer set search_path = public as $$
  select coalesce((select price_dec from public.sales_settings where company_id = p_company), 2) $$;
revoke all on function public.price_dec(uuid) from public, anon, authenticated;

-- owner / admin / finance change the settings; the shop texts and templates also by whoever manages sales settings
create or replace function public.sales_settings_set(p_company uuid, p jsonb) returns public.sales_settings
language plpgsql security definer set search_path = public as $$
declare s public.sales_settings := public.sales_cfg(p_company); x jsonb := coalesce(p, '{}');
  tx text[] := array['shop_terms','shop_returns','shop_delivery','shop_payment','shop_warranty','shop_contact_phone','shop_contact_email']; k text;
begin
  if not public.has_role(p_company, array['owner','admin','finance']) then raise exception 'للمالك ومدير النظام والمالية' using errcode = '42501'; end if;
  if x ? 'price_dec' then s.price_dec := (x->>'price_dec')::int; end if;
  if x ? 'credit_at' then s.credit_at := x->>'credit_at'; end if;
  if x ? 'credit_strict' then s.credit_strict := (x->>'credit_strict')::boolean; end if;
  if x ? 'credit_hold_days' then s.credit_hold_days := nullif(x->>'credit_hold_days', '')::int; end if;
  if x ? 'rep_own' then s.rep_own := (x->>'rep_own')::boolean; end if;
  if x ? 'rep_managers' then s.rep_managers := array(select (v)::uuid from jsonb_array_elements_text(x->'rep_managers') v
       where exists(select 1 from public.members m where m.company_id = p_company and m.user_id = v::uuid)); end if;
  if x ? 'early_disc_vat' then s.early_disc_vat := x->>'early_disc_vat'; end if;
  if x ? 'sup_actions' then s.sup_actions := array(select jsonb_array_elements_text(x->'sup_actions')); end if;
  if x ? 'ic_inbox' then s.ic_inbox := (x->>'ic_inbox')::boolean; end if;
  if x ? 'shop_return_days' then s.shop_return_days := nullif(x->>'shop_return_days', '')::int; end if;
  if x ? 'shop_delivery_days' then s.shop_delivery_days := nullif(x->>'shop_delivery_days', '')::int; end if;
  foreach k in array tx loop
    if x ? k then s := jsonb_populate_record(s, jsonb_build_object(k, nullif(btrim(coalesce(x->>k, '')), ''))); end if;
  end loop;
  if s.shop_contact_email is not null and s.shop_contact_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'البريد الإلكتروني غير صحيح'; end if;
  s.updated_by := (select auth.uid()); s.updated_at := now();
  insert into public.sales_settings select s.* on conflict (company_id) do update set price_dec = excluded.price_dec, credit_at = excluded.credit_at, credit_strict = excluded.credit_strict,
    credit_hold_days = excluded.credit_hold_days, rep_own = excluded.rep_own, rep_managers = excluded.rep_managers, early_disc_vat = excluded.early_disc_vat,
    sup_actions = excluded.sup_actions, ic_inbox = excluded.ic_inbox, shop_return_days = excluded.shop_return_days, shop_delivery_days = excluded.shop_delivery_days,
    shop_terms = excluded.shop_terms, shop_returns = excluded.shop_returns, shop_delivery = excluded.shop_delivery, shop_payment = excluded.shop_payment,
    shop_warranty = excluded.shop_warranty, shop_contact_phone = excluded.shop_contact_phone, shop_contact_email = excluded.shop_contact_email,
    updated_by = excluded.updated_by, updated_at = excluded.updated_at;
  return public.sales_cfg(p_company);
end $$;

-- ================= 1. unit price precision =================
-- the columns hold four decimals; each company rounds to its own (2 unless it chooses 3 or 4), so nothing changes until it does
alter table public.sales_order_lines alter column unit_price type numeric(14,4), alter column net_price type numeric(14,4);
alter table public.sales_invoice_lines alter column unit_price type numeric(14,4);
alter table public.credit_note_lines alter column unit_price type numeric(14,4);
alter table public.items alter column sale_price type numeric(14,4);
alter table public.price_list_rules alter column price type numeric(14,4);

select public.b5_patch('public.post_sales_invoice(uuid, jsonb)', array[
  'pr := round((l->>''price'')::numeric, 2);', 'pr := round((l->>''price'')::numeric, public.price_dec(p_company));']);
-- the invoice in a foreign currency: the price abroad and its riyal value both at the company's decimals
select public.b5_patch('public.fx_convert(uuid, jsonb)', array[
  'a := round(coalesce((l->>''qty'')::numeric, 1) * round((l->>''price'')::numeric, 2), 2);', 'a := round(coalesce((l->>''qty'')::numeric, 1) * round((l->>''price'')::numeric, public.price_dec(p_company)), 2);',
  'round((l->>''price'')::numeric * rate, 2)', 'round((l->>''price'')::numeric * rate, public.price_dec(p_company))']);

-- ================= 2. quotes and orders in a foreign currency =================
alter table public.sales_orders add column if not exists currency text, add column if not exists fx_rate numeric(14,6), add column if not exists fx_total numeric(14,2),
  add column if not exists blanket_id uuid, add column if not exists credit_ok_id uuid;
alter table public.sales_order_lines add column if not exists fx_price numeric(14,4), add column if not exists blanket_line bigint;

-- the lines of a quote or an order: prices at the company's decimals; with a currency, the price typed is in that currency and the
-- riyal price = price × rate (the books stay in riyals, as for invoices since 0045)
create or replace function public.so_fill_lines(p_id uuid, p_company uuid, p_lines jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare l jsonb; it public.items; q numeric; pr numeric; fxp numeric; dc numeric; vr numeric; np numeric; amt numeric; vt numeric; o public.sales_orders;
  pd int := public.price_dec(p_company); sub numeric := 0; disc numeric := 0; v_vat numeric := 0; fxs numeric := 0; fa numeric;
begin
  select * into o from public.sales_orders where id = p_id;
  if jsonb_array_length(coalesce(p_lines, '[]')) = 0 then raise exception 'أضف بنداً واحداً على الأقل'; end if;
  delete from public.sales_order_lines where order_id = p_id;
  for l in select * from jsonb_array_elements(p_lines) loop
    select * into it from public.items where id = (l->>'item')::uuid and company_id = p_company;
    if not found then raise exception 'صنف غير موجود'; end if;
    q := (l->>'qty')::numeric; dc := coalesce((l->>'disc')::numeric, 0); vr := coalesce((l->>'vat')::numeric, 15);
    fxp := null; pr := round((l->>'price')::numeric, pd);
    if o.currency is not null then fxp := pr; pr := round(fxp * o.fx_rate, pd); end if;
    if q is null or q <= 0 then raise exception 'الكمية أكبر من صفر'; end if;
    if pr is null or pr < 0 then raise exception 'أدخل السعر'; end if;
    if dc < 0 or dc > 100 then raise exception 'نسبة الخصم بين 0 و 100'; end if;
    if vr not in (0, 15) then raise exception 'نسبة الضريبة 15%% أو 0%%'; end if;
    np := round(pr * (1 - dc / 100), pd); amt := round(q * np, 2); vt := round(amt * vr / 100, 2);
    insert into public.sales_order_lines(order_id, item_id, description, qty, unit_price, disc_pct, net_price, vat_rate, amount, vat, fx_price)
    values (p_id, it.id, nullif(trim(l->>'desc'), ''), q, pr, dc, np, vr, amt, vt, fxp);
    sub := sub + amt; disc := disc + round(q * pr, 2) - amt; v_vat := v_vat + vt;
    if fxp is not null then fa := round(q * round(fxp * (1 - dc / 100), pd), 2); fxs := fxs + fa + round(fa * vr / 100, 2); end if;
  end loop;
  update public.sales_orders set subtotal = sub, discount = disc, vat = v_vat, total = sub + v_vat, fx_total = case when currency is not null then fxs end, updated_at = now() where id = p_id;
end $$;
revoke all on function public.so_fill_lines(uuid, uuid, jsonb) from public, anon, authenticated;

-- ================= 3. credit at the order and before delivery, every override written down =================
create table public.credit_overrides (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  party_id uuid not null references public.parties(id) on delete cascade,
  kind text not null default 'approval' check (kind in ('approval','role')),   -- role = the invoice's bypass by role, recorded since 0310
  cap numeric(14,2) not null check (cap >= 0),           -- the exposure approved up to
  exposure numeric(14,2), credit_limit numeric(14,2), overdue_days int,
  reason text not null check (length(btrim(reason)) >= 3),
  approved_by uuid not null, created_at timestamptz not null default now(), valid_until date not null,
  doc_kind text check (doc_kind in ('order','invoice')), doc_id uuid, used_at timestamptz
);
create index credit_overrides_party on public.credit_overrides(party_id, valid_until);
create index credit_overrides_company on public.credit_overrides(company_id, created_at desc);
alter table public.credit_overrides enable row level security;
create policy credit_overrides_read on public.credit_overrides for select using (company_id in (select public.perm_cos('sales')) or company_id in (select public.role_cos(array['owner','admin','finance'])));
grant select on public.credit_overrides to authenticated;

-- what the customer owes and has committed: open invoices + what is left to invoice on open orders (delivered or not), with VAT
create or replace function public.credit_status(p_company uuid, p_party uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p public.parties; bal numeric; oo numeric; od int; s public.sales_settings := public.sales_cfg(p_company);
begin
  if not (public.fin_can(p_company, 'sales') or public.has_role(p_company, array['owner','admin','finance'])) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into p from public.parties where id = p_party and company_id = p_company and kind = 'customer';
  if not found then raise exception 'العميل غير موجود'; end if;
  bal := public.party_balance(p.id);
  select coalesce(sum(round(round((l.qty - l.invoiced) * l.net_price, 2) * (1 + l.vat_rate / 100), 2)), 0) into oo
    from public.sales_order_lines l join public.sales_orders o on o.id = l.order_id where o.party_id = p.id and o.kind = 'order' and o.status = 'open' and l.qty > l.invoiced;
  select coalesce(max(public.riyadh_today() - i.due_date), 0) into od from public.sales_invoices i
   where i.party_id = p.id and i.status = 'posted' and i.due_date < public.riyadh_today() and i.total - public.paid_on(i.id) > 0.005;
  return jsonb_build_object('limit', p.credit_limit, 'balance', round(bal, 2), 'open_orders', oo, 'exposure', round(bal + oo, 2), 'overdue_days', greatest(od, 0),
    'hold_days', s.credit_hold_days, 'held', s.credit_hold_days is not null and od > s.credit_hold_days, 'over', p.credit_limit is not null and bal + oo > p.credit_limit,
    'credit_at', s.credit_at, 'terms_days', p.terms_days);
end $$;

-- internal: stop an order or a delivery over the limit (or overdue beyond the company's days) unless an approval covers it
create or replace function public.credit_gate(p_company uuid, p_party uuid, p_doc uuid) returns void
language plpgsql security definer set search_path = public as $$
declare s public.sales_settings := public.sales_cfg(p_company); lim numeric; bal numeric; oo numeric; ex numeric; od int; ov boolean; hd boolean; o public.credit_overrides;
begin
  if s.credit_at <> 'order' and s.credit_hold_days is null then return; end if;
  select credit_limit into lim from public.parties where id = p_party for update;   -- two orders of one customer wait for each other
  bal := public.party_balance(p_party);
  select coalesce(sum(round(round((l.qty - l.invoiced) * l.net_price, 2) * (1 + l.vat_rate / 100), 2)), 0) into oo
    from public.sales_order_lines l join public.sales_orders x on x.id = l.order_id where x.party_id = p_party and x.kind = 'order' and x.status = 'open' and l.qty > l.invoiced;
  ex := round(bal + oo, 2);
  select coalesce(max(public.riyadh_today() - i.due_date), 0) into od from public.sales_invoices i
   where i.party_id = p_party and i.status = 'posted' and i.due_date < public.riyadh_today() and i.total - public.paid_on(i.id) > 0.005;
  ov := s.credit_at = 'order' and lim is not null and ex > lim;
  hd := s.credit_hold_days is not null and od > s.credit_hold_days;
  if not ov and not hd then return; end if;
  select * into o from public.credit_overrides c where c.company_id = p_company and c.party_id = p_party and c.kind = 'approval' and c.valid_until >= public.riyadh_today()
     and (c.doc_id = p_doc or c.used_at is null) and (not ov or c.cap >= ex) and (not hd or coalesce(c.overdue_days, 0) >= od)
   order by (c.doc_id = p_doc) desc nulls last, c.created_at limit 1 for update;
  if o.id is null then
    if hd then raise exception 'العميل متأخر في السداد % يوما (الحد % يوما) — يعتمد البيع له المالك أو المدير المالي بسبب مكتوب', od, s.credit_hold_days; end if;
    raise exception 'تجاوز حد الائتمان: الرصيد مع الأوامر المفتوحة % والحد % — يعتمد التجاوز المالك أو المدير المالي بسبب مكتوب', ex, lim;
  end if;
  if o.doc_id is null then update public.credit_overrides set doc_kind = 'order', doc_id = p_doc, used_at = now() where id = o.id; end if;
  update public.sales_orders set credit_ok_id = o.id where id = p_doc and credit_ok_id is distinct from o.id;
end $$;
revoke all on function public.credit_gate(uuid, uuid, uuid) from public, anon, authenticated;

-- an approval: owner, admin or finance, with a reason, up to an exposure, valid until a date (default today)
create or replace function public.credit_approve(p_company uuid, p_party uuid, p_cap numeric, p_reason text, p_until date default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare st jsonb; nid uuid;
begin
  if not public.has_role(p_company, array['owner','admin','finance']) then raise exception 'يعتمد التجاوز المالك أو مدير النظام أو المدير المالي' using errcode = '42501'; end if;
  st := public.credit_status(p_company, p_party);
  if p_cap is null or p_cap <= 0 then raise exception 'أدخل الحد المعتمد لهذا البيع'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'اكتب سبب الاعتماد'; end if;
  if p_until is not null and (p_until < public.riyadh_today() or p_until > public.riyadh_today() + 30) then raise exception 'مدة الاعتماد حتى 30 يوما'; end if;
  insert into public.credit_overrides(company_id, party_id, cap, exposure, credit_limit, overdue_days, reason, approved_by, valid_until)
  values (p_company, p_party, round(p_cap, 2), (st->>'exposure')::numeric, nullif(st->>'limit', '')::numeric, (st->>'overdue_days')::int, btrim(p_reason), (select auth.uid()), coalesce(p_until, public.riyadh_today()))
  returning id into nid;
  return nid;
end $$;

-- the invoice: as before (a manager's role passes the limit) but the pass is now written down; with «credit_strict» even a manager
-- records an approval first. An approval given to the invoice's order covers it.
create or replace function public.credit_limit_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare lim numeric; bal numeric; s public.sales_settings; od int; o public.credit_overrides; ord uuid;
begin
  if new.is_opening or new.status <> 'posted' or new.total <= coalesce(old.total, 0) then return new; end if;
  s := public.sales_cfg(new.company_id);
  select credit_limit into lim from public.parties where id = new.party_id;
  if s.credit_hold_days is not null then
    select coalesce(max(public.riyadh_today() - i.due_date), 0) into od from public.sales_invoices i
     where i.party_id = new.party_id and i.id <> new.id and i.status = 'posted' and i.due_date < public.riyadh_today() and i.total - public.paid_on(i.id) > 0.005;
  end if;
  if lim is null and coalesce(od, 0) <= coalesce(s.credit_hold_days, 1000000) then return new; end if;
  bal := public.party_balance(new.party_id);
  if bal <= coalesce(lim, bal) and coalesce(od, 0) <= coalesce(s.credit_hold_days, 1000000) then return new; end if;
  ord := coalesce(new.order_id, nullif(current_setting('waad.credit_order', true), '')::uuid);
  select * into o from public.credit_overrides c where c.company_id = new.company_id and c.party_id = new.party_id and c.kind = 'approval' and c.valid_until >= public.riyadh_today()
     and (c.doc_id = ord or c.doc_id = new.id or c.used_at is null) and c.cap >= bal and coalesce(c.overdue_days, 0) >= coalesce(od, 0)
   order by (c.doc_id = ord) desc nulls last, c.created_at limit 1;
  if o.id is not null then
    if o.doc_id is null then update public.credit_overrides set doc_kind = 'invoice', doc_id = new.id, used_at = now() where id = o.id; end if;
    return new;
  end if;
  if public.has_role(new.company_id, array['owner','admin','finance']) and not s.credit_strict then
    insert into public.credit_overrides(company_id, party_id, kind, cap, exposure, credit_limit, overdue_days, reason, approved_by, valid_until, doc_kind, doc_id, used_at)
    values (new.company_id, new.party_id, 'role', round(bal, 2), round(bal, 2), lim, od, 'تجاوز بصلاحية الدور عند ترحيل الفاتورة', (select auth.uid()), public.riyadh_today(), 'invoice', new.id, now());
    return new;
  end if;
  if coalesce(od, 0) > coalesce(s.credit_hold_days, 1000000) then
    raise exception 'العميل متأخر في السداد % يوما — يعتمد البيع له المالك أو المدير المالي بسبب مكتوب', od; end if;
  raise exception 'تجاوز حد الائتمان للعميل: الرصيد بعد الفاتورة % والحد % — يعتمدها المدير المالي أو المالك', round(bal, 2), round(lim, 2);
end $$;

-- ================= 4. blanket sales orders =================
create table public.sales_blankets (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null, party_id uuid not null references public.parties(id),
  date_from date not null, date_to date not null check (date_to >= date_from),
  status text not null default 'open' check (status in ('open','closed','cancelled')),
  note text check (length(note) <= 2000), close_reason text,
  branch_id uuid references public.branches(id) on delete set null,
  created_by uuid, created_at timestamptz not null default now(), unique (company_id, no)
);
create table public.sales_blanket_lines (
  id bigint generated always as identity primary key,
  blanket_id uuid not null references public.sales_blankets(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  item_id uuid not null references public.items(id),
  qty numeric(14,3) not null check (qty > 0), price numeric(14,4) not null check (price >= 0), vat_rate numeric(5,2) not null default 15 check (vat_rate in (0, 15))
);
create index sales_blankets_party on public.sales_blankets(party_id);
create index sales_blanket_lines_b on public.sales_blanket_lines(blanket_id);
create index sales_order_lines_blanket on public.sales_order_lines(blanket_line) where blanket_line is not null;
create index sales_orders_blanket on public.sales_orders(blanket_id) where blanket_id is not null;
alter table public.sales_orders add constraint sales_orders_blanket_fk foreign key (blanket_id) references public.sales_blankets(id);
alter table public.sales_order_lines add constraint sales_order_lines_blanket_fk foreign key (blanket_line) references public.sales_blanket_lines(id);
alter table public.sales_orders add constraint sales_orders_credit_ok_fk foreign key (credit_ok_id) references public.credit_overrides(id) on delete set null;
create index sales_orders_credit_ok on public.sales_orders(credit_ok_id) where credit_ok_id is not null;
alter table public.sales_blankets enable row level security;
alter table public.sales_blanket_lines enable row level security;
create policy sb_read on public.sales_blankets for select using (company_id in (select public.perm_cos('sales')));
create policy sb_branch on public.sales_blankets as restrictive for select using (branch_id is null or company_id in (select public.unscoped_cos()) or public.branch_ok(company_id, branch_id));
create policy sbl_read on public.sales_blanket_lines for select using (blanket_id in (select id from public.sales_blankets));
grant select on public.sales_blankets, public.sales_blanket_lines to authenticated;

-- what each line has left: ordered in releases that are not cancelled counts as taken
create or replace function public.blanket_left(p_blanket uuid) returns table(line bigint, item_id uuid, qty numeric, price numeric, vat_rate numeric, released numeric, left_qty numeric)
language plpgsql stable security definer set search_path = public as $$
declare b public.sales_blankets;
begin
  select * into b from public.sales_blankets where id = p_blanket;
  if not found or not public.fin_can(b.company_id, 'sales') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query select l.id, l.item_id, l.qty, l.price, l.vat_rate, coalesce(r.q, 0), l.qty - coalesce(r.q, 0) from public.sales_blanket_lines l
    left join (select ol.blanket_line, sum(ol.qty) q from public.sales_order_lines ol join public.sales_orders o on o.id = ol.order_id
               where o.blanket_id = p_blanket and o.status <> 'cancelled' group by 1) r on r.blanket_line = l.id
   where l.blanket_id = p_blanket order by l.id;
end $$;

create or replace function public.blanket_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare bid uuid := nullif(p_doc->>'id', '')::uuid; b public.sales_blankets; l jsonb; pd int := public.price_dec(p_company); lid bigint; keep bigint[] := '{}'; rel numeric;
begin
  perform public.require_fin(p_company, 'sales');
  if not exists(select 1 from public.parties where id = (p_doc->>'party')::uuid and company_id = p_company and kind = 'customer') then raise exception 'اختر العميل'; end if;
  if (p_doc->>'from') is null or (p_doc->>'to') is null or (p_doc->>'to')::date < (p_doc->>'from')::date then raise exception 'أدخل مدة الاتفاقية'; end if;
  if jsonb_array_length(coalesce(p_doc->'lines', '[]')) = 0 then raise exception 'أضف بندا واحدا على الأقل'; end if;
  if bid is null then
    insert into public.sales_blankets(company_id, no, party_id, date_from, date_to, note, branch_id, created_by)
    values (p_company, public.next_doc_no(p_company, 'BO'), (p_doc->>'party')::uuid, (p_doc->>'from')::date, (p_doc->>'to')::date, nullif(btrim(p_doc->>'note'), ''),
            nullif(p_doc->>'branch', '')::uuid, (select auth.uid())) returning id into bid;
  else
    select * into b from public.sales_blankets where id = bid and company_id = p_company for update;
    if not found then raise exception 'الاتفاقية غير موجودة'; end if;
    if b.status <> 'open' then raise exception 'الاتفاقية مقفلة'; end if;
    if b.party_id <> (p_doc->>'party')::uuid and exists(select 1 from public.sales_orders where blanket_id = bid) then raise exception 'لا يتغير العميل بعد أول سحب'; end if;
    update public.sales_blankets set party_id = (p_doc->>'party')::uuid, date_from = (p_doc->>'from')::date, date_to = (p_doc->>'to')::date, note = nullif(btrim(p_doc->>'note'), '') where id = bid;
  end if;
  for l in select * from jsonb_array_elements(p_doc->'lines') loop
    if not exists(select 1 from public.items where id = (l->>'item')::uuid and company_id = p_company) then raise exception 'صنف غير موجود'; end if;
    if coalesce((l->>'qty')::numeric, 0) <= 0 or coalesce((l->>'price')::numeric, -1) < 0 then raise exception 'أدخل الكمية والسعر'; end if;
    lid := nullif(l->>'line', '')::bigint;
    if lid is not null and exists(select 1 from public.sales_blanket_lines where id = lid and blanket_id = bid) then
      select released into rel from public.blanket_left(bid) where line = lid;
      if (l->>'qty')::numeric < rel then raise exception 'الكمية أقل مما سُحب (%)', rel; end if;
      if rel > 0 and exists(select 1 from public.sales_blanket_lines where id = lid and (item_id <> (l->>'item')::uuid or price <> round((l->>'price')::numeric, pd))) then
        raise exception 'لا يتغير صنف أو سعر بند سُحب منه'; end if;
      update public.sales_blanket_lines set item_id = (l->>'item')::uuid, qty = (l->>'qty')::numeric, price = round((l->>'price')::numeric, pd), vat_rate = coalesce((l->>'vat')::numeric, 15) where id = lid;
    else
      insert into public.sales_blanket_lines(blanket_id, company_id, item_id, qty, price, vat_rate) values (bid, p_company, (l->>'item')::uuid, (l->>'qty')::numeric, round((l->>'price')::numeric, pd), coalesce((l->>'vat')::numeric, 15))
      returning id into lid;
    end if;
    keep := keep || lid;
  end loop;
  if exists(select 1 from public.sales_order_lines ol join public.sales_blanket_lines bl on bl.id = ol.blanket_line where bl.blanket_id = bid and not bl.id = any(keep)) then
    raise exception 'لا يُحذف بند سُحب منه'; end if;
  delete from public.sales_blanket_lines where blanket_id = bid and not id = any(keep);
  return bid;
end $$;

-- a release order: the blanket's price, never above what is left; the blanket row is locked so two releases wait for each other
create or replace function public.blanket_release(p_blanket uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare b public.sales_blankets; l jsonb; r record; ls jsonb := '[]'; map bigint[] := '{}'; sid uuid; d date := coalesce((p_doc->>'date')::date, public.riyadh_today());
begin
  select * into b from public.sales_blankets where id = p_blanket for update;
  if not found then raise exception 'الاتفاقية غير موجودة'; end if;
  perform public.require_fin(b.company_id, 'sales');
  if b.status <> 'open' then raise exception 'الاتفاقية مقفلة'; end if;
  if d < b.date_from or d > b.date_to then raise exception 'تاريخ السحب خارج مدة الاتفاقية'; end if;
  for l in select * from jsonb_array_elements(coalesce(p_doc->'lines', '[]')) loop
    continue when coalesce((l->>'qty')::numeric, 0) = 0;
    select * into r from public.blanket_left(p_blanket) x where x.line = (l->>'line')::bigint;
    if r.line is null then raise exception 'بند غير موجود في الاتفاقية'; end if;
    if (l->>'qty')::numeric < 0 or (l->>'qty')::numeric > r.left_qty then raise exception 'المتبقي من البند % فقط', r.left_qty; end if;
    ls := ls || jsonb_build_object('item', r.item_id, 'qty', (l->>'qty')::numeric, 'price', r.price, 'vat', r.vat_rate, 'disc', 0);
    map := map || r.line;
  end loop;
  if jsonb_array_length(ls) = 0 then raise exception 'أدخل كمية لبند واحد على الأقل'; end if;
  perform set_config('waad.blanket', p_blanket::text, true);
  sid := public.sales_doc_save_wh(b.company_id, jsonb_build_object('kind', 'order', 'party', b.party_id, 'date', d, 'warehouse', p_doc->>'warehouse', 'lines', ls,
           'note', coalesce(nullif(btrim(p_doc->>'note'), ''), 'سحب من الاتفاقية ' || b.no)));
  perform set_config('waad.blanket', '', true);
  update public.sales_order_lines s set blanket_line = map[x.rn] from (select id, row_number() over (order by id) rn from public.sales_order_lines where order_id = sid) x where s.id = x.id;
  return sid;
end $$;

create or replace function public.blanket_close(p_blanket uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare b public.sales_blankets;
begin
  select * into b from public.sales_blankets where id = p_blanket for update;
  if not found then raise exception 'الاتفاقية غير موجودة'; end if;
  perform public.require_fin(b.company_id, 'sales');
  if b.status <> 'open' then raise exception 'الاتفاقية مقفلة'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  update public.sales_blankets set status = case when exists(select 1 from public.sales_orders where blanket_id = p_blanket) then 'closed' else 'cancelled' end, close_reason = btrim(p_reason) where id = p_blanket;
end $$;

-- ================= the quote / order save, with currency, blanket and credit =================
create or replace function public.sales_doc_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare k text := p_doc->>'kind'; sid uuid := nullif(p_doc->>'id', '')::uuid; o public.sales_orders;
  d date := coalesce((p_doc->>'date')::date, current_date); vu date := (p_doc->>'valid_until')::date; pid uuid := (p_doc->>'party')::uuid;
  cur text := upper(nullif(btrim(coalesce(p_doc->>'currency', '')), '')); rate numeric; bl uuid := nullif(current_setting('waad.blanket', true), '')::uuid;
begin
  perform public.require_fin(p_company, 'sales');
  if k not in ('quote','order') then raise exception 'نوع المستند غير صحيح'; end if;
  if not exists(select 1 from public.parties where id = pid and company_id = p_company and kind = 'customer') then raise exception 'اختر العميل'; end if;
  if d > current_date then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if k = 'quote' and (vu is null or vu < d) then raise exception 'تاريخ انتهاء العرض بعد تاريخه'; end if;
  if cur = 'SAR' then cur := null; end if;
  if cur is not null then
    if not exists(select 1 from public.currencies where company_id = p_company and code = cur) then raise exception 'العملة % غير معرّفة', cur; end if;
    rate := coalesce(nullif(p_doc->>'fx_rate', '')::numeric, public.fx_rate_on(p_company, cur, d));
    if rate is null or rate <= 0 then raise exception 'أدخل سعر صرف أكبر من صفر'; end if;
  end if;
  if sid is null then
    insert into public.sales_orders(company_id, kind, no, date, valid_until, party_id, note, terms, currency, fx_rate, blanket_id)
    values (p_company, k, public.next_doc_no(p_company, case k when 'quote' then 'QT' else 'SO' end), d, case k when 'quote' then vu end, pid,
            nullif(trim(p_doc->>'note'), ''), nullif(trim(p_doc->>'terms'), ''), cur, rate, case when k = 'order' then bl end) returning id into sid;
  else
    select * into o from public.sales_orders where id = sid and company_id = p_company for update;
    if not found or o.kind <> k then raise exception 'المستند غير موجود'; end if;
    if o.status <> 'open' then raise exception 'لا يُعدَّل إلا المستند المفتوح'; end if;
    if o.blanket_id is not null then raise exception 'أمر سحب من اتفاقية إطارية: ألغه واسحب من جديد'; end if;
    if exists(select 1 from public.sales_order_lines where order_id = sid and (delivered > 0 or invoiced > 0)) then raise exception 'لا يُعدَّل أمر بدأ تسليمه أو فوترته'; end if;
    update public.sales_orders set date = d, valid_until = case k when 'quote' then vu end, party_id = pid,
      note = nullif(trim(p_doc->>'note'), ''), terms = nullif(trim(p_doc->>'terms'), ''), currency = cur, fx_rate = rate where id = sid;
  end if;
  perform public.so_fill_lines(sid, p_company, p_doc->'lines');
  if k = 'order' then perform public.credit_gate(p_company, pid, sid); end if;
  return sid;
end $$;

-- the order from a quote keeps its currency and rate; the credit check runs on the new order
create or replace function public.quote_convert(p_id uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.sales_orders; nid uuid;
begin
  select * into o from public.sales_orders where id = p_id and kind = 'quote' for update;
  insert into public.sales_orders(company_id, kind, no, date, party_id, quote_id, subtotal, discount, vat, total, note, terms, currency, fx_rate, fx_total)
  values (o.company_id, 'order', public.next_doc_no(o.company_id, 'SO'), current_date, o.party_id, o.id, o.subtotal, o.discount, o.vat, o.total, o.note, o.terms, o.currency, o.fx_rate, o.fx_total)
  returning id into nid;
  insert into public.sales_order_lines(order_id, item_id, description, qty, unit_price, disc_pct, net_price, vat_rate, amount, vat, fx_price)
  select nid, item_id, description, qty, unit_price, disc_pct, net_price, vat_rate, amount, vat, fx_price from public.sales_order_lines where order_id = p_id order by id;
  update public.sales_orders set status = 'converted', updated_at = now() where id = p_id;
  perform public.credit_gate(o.company_id, o.party_id, nid);
  return nid;
end $$;
create or replace function public.quote_to_order(p_id uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.sales_orders; nid uuid;
begin
  select * into o from public.sales_orders where id = p_id and kind = 'quote' for update;
  if not found then raise exception 'العرض غير موجود'; end if;
  perform public.require_fin(o.company_id, 'sales');
  if o.status not in ('open','accepted') then raise exception 'لا يُحوَّل إلا عرض مفتوح أو مقبول'; end if;
  if o.valid_until < current_date then raise exception 'انتهت صلاحية العرض، عدّل تاريخ الانتهاء أولاً'; end if;
  insert into public.sales_orders(company_id, kind, no, date, party_id, quote_id, subtotal, discount, vat, total, note, terms, currency, fx_rate, fx_total)
  values (o.company_id, 'order', public.next_doc_no(o.company_id, 'SO'), current_date, o.party_id, o.id, o.subtotal, o.discount, o.vat, o.total, o.note, o.terms, o.currency, o.fx_rate, o.fx_total)
  returning id into nid;
  insert into public.sales_order_lines(order_id, item_id, description, qty, unit_price, disc_pct, net_price, vat_rate, amount, vat, fx_price)
  select nid, item_id, description, qty, unit_price, disc_pct, net_price, vat_rate, amount, vat, fx_price from public.sales_order_lines where order_id = p_id order by id;
  update public.sales_orders set status = 'converted', updated_at = now() where id = p_id;
  perform public.credit_gate(o.company_id, o.party_id, nid);
  return nid;
end $$;

-- delivery: the credit check before goods leave (when the company checks at the order)
select public.b5_patch('public.delivery_post(uuid, jsonb)', array[
  'if d > current_date or d < o.date then raise exception ''تاريخ التسليم بين تاريخ الأمر واليوم''; end if;',
  'if d > current_date or d < o.date then raise exception ''تاريخ التسليم بين تاريخ الأمر واليوم''; end if;
  perform public.credit_gate(o.company_id, o.party_id, o.id);']);
-- invoice of an order: its approval covers the invoice; an order in a currency gives the invoice its currency, rate and total abroad
select public.b5_patch('public.order_invoice(uuid, jsonb)', array[
  'perform public.wh_use(o.company_id, o.warehouse_id::text);', 'perform public.wh_use(o.company_id, o.warehouse_id::text);
  perform set_config(''waad.credit_order'', o.id::text, true);',
  'update public.sales_invoices set order_id = o.id where id = iid;', 'perform set_config(''waad.credit_order'', '''', true);
  update public.sales_invoices set order_id = o.id where id = iid;
  if o.currency is not null then
    update public.sales_invoices set currency = o.currency, fx_rate = o.fx_rate, fx_total = (select sum(z.a + round(z.a * z.vr / 100, 2)) from (
      select round((x->>''qty'')::numeric * round(coalesce(s.fx_price, s.unit_price / o.fx_rate) * (1 - s.disc_pct / 100), public.price_dec(o.company_id)), 2) a, s.vat_rate vr
        from jsonb_array_elements(map) x join public.sales_order_lines s on s.id = (x->>''line'')::bigint) z) where id = iid;
  end if;']);

-- ================= 5. pipelines with the company's own stages =================
-- the seven fixed stages stay the summary every report reads (crm_leads.stage); a lead in a pipeline also has its own stage, and the
-- fixed one follows it: won / lost by the stage's kind, an open stage by its probability (≤10 new, ≤20 contacted, ≤40 qualified,
-- ≤60 proposal, else negotiation). Leads without a pipeline work as before.
create table public.crm_pipelines (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 80), name_en text check (length(name_en) <= 80),
  is_default boolean not null default false, active boolean not null default true, created_at timestamptz not null default now()
);
create unique index crm_pipelines_default on public.crm_pipelines(company_id) where is_default;
create table public.crm_pipeline_stages (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  pipeline_id uuid not null references public.crm_pipelines(id) on delete cascade,
  name text not null check (length(btrim(name)) between 1 and 60), name_en text check (length(name_en) <= 60),
  pos int not null default 0, probability int not null default 10 check (probability between 0 and 100),
  kind text not null default 'open' check (kind in ('open','won','lost')), active boolean not null default true
);
create index crm_pipeline_stages_p on public.crm_pipeline_stages(pipeline_id, pos);
alter table public.crm_leads add column if not exists pipeline_id uuid references public.crm_pipelines(id), add column if not exists stage_id uuid references public.crm_pipeline_stages(id),
  add column if not exists consent_at timestamptz, add column if not exists consent_text text, add column if not exists form_id uuid, add column if not exists phone_key text;
create index if not exists crm_leads_pipeline on public.crm_leads(pipeline_id) where pipeline_id is not null;
create index if not exists crm_leads_stage_id on public.crm_leads(stage_id) where stage_id is not null;
create index if not exists crm_leads_phone_key on public.crm_leads(company_id, phone_key) where phone_key is not null;
create index if not exists crm_leads_email on public.crm_leads(company_id, email) where email is not null;
alter table public.crm_pipelines enable row level security;
alter table public.crm_pipeline_stages enable row level security;
create policy crm_pipelines_read on public.crm_pipelines for select using (company_id in (select public.perm_cos('sales')) or company_id in (select public.perm_cos('mkt')));
create policy crm_pipeline_stages_read on public.crm_pipeline_stages for select using (company_id in (select public.perm_cos('sales')) or company_id in (select public.perm_cos('mkt')));
grant select on public.crm_pipelines, public.crm_pipeline_stages to authenticated;

-- a phone number reduced to its last nine digits (0501234567, +966 50 123 4567 and 00966501234567 are one number)
create or replace function public.crm_phone_key(p text) returns text language sql immutable set search_path = public as $$
  select case when length(d) >= 9 then right(d, 9) end from (select regexp_replace(coalesce(p, ''), '\D', '', 'g') d) x $$;
revoke all on function public.crm_phone_key(text) from public, anon;
grant execute on function public.crm_phone_key(text) to authenticated;

create or replace function public.crm_lead_stage() returns trigger
language plpgsql security definer set search_path = public as $$
declare st public.crm_pipeline_stages;
begin
  new.phone_key := public.crm_phone_key(new.phone);
  if new.stage_id is null then
    if new.pipeline_id is not null and (tg_op = 'INSERT' or new.pipeline_id is distinct from old.pipeline_id) then
      select * into st from public.crm_pipeline_stages where pipeline_id = new.pipeline_id and active and kind = 'open' order by pos limit 1;
      new.stage_id := st.id;
    elsif tg_op = 'UPDATE' and new.pipeline_id is not null and new.stage is distinct from old.stage and new.stage in ('won','lost') then
      select * into st from public.crm_pipeline_stages where pipeline_id = new.pipeline_id and active and kind = new.stage order by pos limit 1;
      new.stage_id := st.id;
    end if;
    if new.stage_id is null then return new; end if;
  end if;
  select * into st from public.crm_pipeline_stages where id = new.stage_id;
  if not found or st.company_id <> new.company_id then raise exception 'المرحلة غير موجودة'; end if;
  new.pipeline_id := st.pipeline_id;
  if tg_op = 'UPDATE' and new.stage_id is not distinct from old.stage_id and new.stage is distinct from old.stage and new.stage in ('won','lost') then
    -- closed from the fixed buttons: move to the pipeline's won / lost stage
    select * into st from public.crm_pipeline_stages where pipeline_id = new.pipeline_id and active and kind = new.stage order by pos limit 1;
    if found then new.stage_id := st.id; end if;
  end if;
  new.stage := case st.kind when 'won' then 'won' when 'lost' then 'lost' else case when st.probability <= 10 then 'new' when st.probability <= 20 then 'contacted'
    when st.probability <= 40 then 'qualified' when st.probability <= 60 then 'proposal' else 'negotiation' end end;
  if tg_op = 'INSERT' or new.stage_id is distinct from old.stage_id then new.probability := st.probability; end if;
  return new;
end $$;
revoke all on function public.crm_lead_stage() from public, anon, authenticated;
create trigger crm_leads_a_stage before insert or update on public.crm_leads for each row execute function public.crm_lead_stage();
select public.b5_patch('public.crm_lead_guard()', array[
  '  if new.probability is null then', '  if new.stage_id is not null then null;
  elsif new.probability is null then']);
update public.crm_leads set phone_key = public.crm_phone_key(phone) where phone is not null and phone_key is null;

create or replace function public.crm_pipeline_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare pid uuid := nullif(p->>'id', '')::uuid; s jsonb; i int := 0; keep uuid[] := '{}'; sid uuid;
begin
  if not (public.has_role(p_company, array['owner','admin']) or (public.fin_can(p_company, 'sales') and public.fin_can(p_company, 'settings'))) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if (select count(*) from jsonb_array_elements(coalesce(p->'stages', '[]')) x where coalesce(x->>'kind', 'open') = 'open') < 1
     or (select count(*) from jsonb_array_elements(coalesce(p->'stages', '[]')) x where x->>'kind' = 'won') <> 1
     or (select count(*) from jsonb_array_elements(coalesce(p->'stages', '[]')) x where x->>'kind' = 'lost') <> 1 then
    raise exception 'خط البيع يحتاج مرحلة مفتوحة واحدة على الأقل، ومرحلة كسب واحدة، ومرحلة خسارة واحدة'; end if;
  if pid is null then
    insert into public.crm_pipelines(company_id, name, name_en) values (p_company, btrim(p->>'name'), nullif(btrim(p->>'name_en'), '')) returning id into pid;
  else
    update public.crm_pipelines set name = btrim(p->>'name'), name_en = nullif(btrim(p->>'name_en'), ''), active = coalesce((p->>'active')::boolean, true) where id = pid and company_id = p_company;
    if not found then raise exception 'خط البيع غير موجود'; end if;
  end if;
  if coalesce((p->>'is_default')::boolean, false) then
    update public.crm_pipelines set is_default = false where company_id = p_company and is_default and id <> pid;
    update public.crm_pipelines set is_default = true where id = pid;
  end if;
  for s in select * from jsonb_array_elements(p->'stages') loop
    i := i + 1; sid := nullif(s->>'id', '')::uuid;
    if sid is not null and exists(select 1 from public.crm_pipeline_stages where id = sid and pipeline_id = pid) then
      update public.crm_pipeline_stages set name = btrim(s->>'name'), name_en = nullif(btrim(s->>'name_en'), ''), pos = i, probability = coalesce((s->>'probability')::int, 10),
        kind = coalesce(s->>'kind', 'open'), active = true where id = sid;
    else
      insert into public.crm_pipeline_stages(company_id, pipeline_id, name, name_en, pos, probability, kind)
      values (p_company, pid, btrim(s->>'name'), nullif(btrim(s->>'name_en'), ''), i, case s->>'kind' when 'won' then 100 when 'lost' then 0 else coalesce((s->>'probability')::int, 10) end, coalesce(s->>'kind', 'open'))
      returning id into sid;
    end if;
    keep := keep || sid;
  end loop;
  -- a stage that leads stand in is kept (inactive) so their history reads; an unused one goes
  update public.crm_pipeline_stages set active = false where pipeline_id = pid and not id = any(keep);
  delete from public.crm_pipeline_stages x where x.pipeline_id = pid and not x.id = any(keep) and not exists(select 1 from public.crm_leads l where l.stage_id = x.id);
  return pid;
end $$;

-- the opportunities, paged and searched by the database, read through the reader's own rights (security invoker)
create or replace function public.crm_page(p_company uuid, p_pipeline uuid default null, p_q text default null, p_stage text default null, p_off int default 0, p_lim int default 50) returns jsonb
language plpgsql stable security invoker set search_path = public as $$
declare k text := '%' || replace(replace(btrim(coalesce(p_q, '')), '%', '\%'), '_', '\_') || '%'; l int := least(greatest(coalesce(p_lim, 50), 1), 200); o int := greatest(coalesce(p_off, 0), 0); n int; pk text := public.crm_phone_key(p_q); ids uuid[]; pg uuid[];
begin
  if not (public.fin_can(p_company, 'sales') or public.fin_can(p_company, 'mkt')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  ids := array(select x.id from public.crm_leads x left join public.parties p on p.id = x.party_id
   where x.company_id = p_company and (p_pipeline is null or x.pipeline_id = p_pipeline)
     and (coalesce(p_stage, '') = '' or x.stage = p_stage or x.stage_id::text = p_stage or (p_stage = 'open' and x.stage not in ('won','lost')) or (p_stage = 'mine' and x.owner_id = (select auth.uid()) and x.stage not in ('won','lost')))
     and (coalesce(btrim(p_q), '') = '' or x.no ilike k or x.title ilike k or x.prospect ilike k or x.contact_name ilike k or x.email ilike k or p.name ilike k or (pk is not null and x.phone_key = pk))
   order by x.updated_at desc, x.id);
  n := cardinality(ids); pg := ids[o + 1 : o + l];
  return jsonb_build_object('total', n, 'off', o, 'lim', l, 'rows', coalesce((select jsonb_agg(to_jsonb(x) || jsonb_build_object('party', p.name, 'stage_name', st.name, 'stage_name_en', st.name_en) order by x.updated_at desc, x.id)
    from public.crm_leads x left join public.parties p on p.id = x.party_id left join public.crm_pipeline_stages st on st.id = x.stage_id where x.id = any(pg)), '[]'));
end $$;

-- the board: every column's count and value, and its 60 most recent cards
create or replace function public.crm_board(p_company uuid, p_pipeline uuid default null) returns jsonb
language plpgsql stable security invoker set search_path = public as $$
begin
  if not (public.fin_can(p_company, 'sales') or public.fin_can(p_company, 'mkt')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_pipeline is null then
    return coalesce((select jsonb_agg(jsonb_build_object('key', s.k, 'n', (select count(*) from public.crm_leads x where x.company_id = p_company and x.pipeline_id is null and x.stage = s.k),
      'value', (select coalesce(sum(value), 0) from public.crm_leads x where x.company_id = p_company and x.pipeline_id is null and x.stage = s.k),
      'rows', coalesce((select jsonb_agg(to_jsonb(z) order by z.updated_at desc) from (select x.id, x.no, x.title, x.party_id, x.prospect, x.value, x.expected_close, x.stage, x.updated_at, p.name party
         from public.crm_leads x left join public.parties p on p.id = x.party_id where x.company_id = p_company and x.pipeline_id is null and x.stage = s.k order by x.updated_at desc limit 60) z), '[]')) order by s.o)
      from unnest(array['new','contacted','qualified','proposal','negotiation','won','lost']) with ordinality s(k, o)), '[]');
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('key', st.id, 'name', st.name, 'name_en', st.name_en, 'kind', st.kind, 'probability', st.probability,
      'n', (select count(*) from public.crm_leads x where x.stage_id = st.id), 'value', (select coalesce(sum(value), 0) from public.crm_leads x where x.stage_id = st.id),
      'rows', coalesce((select jsonb_agg(to_jsonb(z) order by z.updated_at desc) from (select x.id, x.no, x.title, x.party_id, x.prospect, x.value, x.expected_close, x.stage, x.updated_at, p.name party
         from public.crm_leads x left join public.parties p on p.id = x.party_id where x.stage_id = st.id order by x.updated_at desc limit 60) z), '[]')) order by st.pos)
    from public.crm_pipeline_stages st where st.pipeline_id = p_pipeline and st.company_id = p_company and st.active), '[]');
end $$;

-- ================= leads from Excel, with duplicates found =================
-- a row is a duplicate when its phone (last nine digits), e-mail or organisation name matches an open lead, a customer, or an earlier
-- row of the same file. «skip» leaves duplicates out and lists them; «add» adds them and lists them too.
create or replace function public.crm_import(p_company uuid, p_rows jsonb, p_mode text default 'skip', p_pipeline uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r jsonb; i int := 0; added int := 0; skipped int := 0; dups jsonb := '[]'; errs jsonb := '[]'; pk text; em text; nm text; m record; seen jsonb := '{}'; why text;
  src text; nid uuid;
begin
  if not (public.fin_can(p_company, 'sales') or public.fin_can(p_company, 'mkt')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'الملف فارغ'; end if;
  if jsonb_array_length(p_rows) > 5000 then raise exception 'حتى 5000 صف في المرة'; end if;
  if p_mode not in ('skip','add') then raise exception 'طريقة غير صحيحة'; end if;
  if p_pipeline is not null and not exists(select 1 from public.crm_pipelines where id = p_pipeline and company_id = p_company) then raise exception 'خط البيع غير موجود'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    i := i + 1; why := null; m := null;
    pk := public.crm_phone_key(r->>'phone'); em := nullif(lower(btrim(coalesce(r->>'email', ''))), ''); nm := nullif(lower(regexp_replace(btrim(coalesce(r->>'prospect', '')), '\s+', ' ', 'g')), '');
    select 'lead' k, x.no, x.title into m from public.crm_leads x where x.company_id = p_company and x.stage not in ('won','lost')
      and ((pk is not null and x.phone_key = pk) or (em is not null and x.email = em) or (nm is not null and lower(regexp_replace(btrim(coalesce(x.prospect, '')), '\s+', ' ', 'g')) = nm)) limit 1;
    if m is null then
      select 'customer' k, p.name no, p.name title into m from public.parties p where p.company_id = p_company and p.kind = 'customer'
        and ((pk is not null and public.crm_phone_key(p.phone) = pk) or (em is not null and lower(p.email) = em) or (nm is not null and lower(regexp_replace(btrim(p.name), '\s+', ' ', 'g')) = nm)) limit 1;
    end if;
    if m is not null then why := case m.k when 'lead' then 'فرصة مفتوحة ' || m.no else 'عميل حالي: ' || m.no end;
    elsif (pk is not null and seen ? ('p' || pk)) or (em is not null and seen ? ('e' || em)) or (nm is not null and seen ? ('n' || nm)) then why := 'مكرر في الملف نفسه'; end if;
    if why is not null then
      dups := dups || jsonb_build_object('row', i, 'why', why, 'name', coalesce(r->>'prospect', r->>'title'));
      if p_mode = 'skip' then skipped := skipped + 1; continue; end if;
    end if;
    src := coalesce(nullif(r->>'source', ''), 'other');
    if src not in ('website','referral','call','social','exhibition','campaign','other') then src := 'other'; end if;
    begin
      insert into public.crm_leads(company_id, title, prospect, contact_name, phone, email, source, value, expected_close, note, owner_id, pipeline_id, stage)
      values (p_company, coalesce(nullif(btrim(r->>'title'), ''), 'فرصة: ' || coalesce(nullif(btrim(r->>'prospect'), ''), '—')), nullif(btrim(r->>'prospect'), ''), nullif(btrim(r->>'contact_name'), ''),
              nullif(btrim(r->>'phone'), ''), em, src, nullif(r->>'value', '')::numeric, nullif(r->>'expected_close', '')::date, nullif(btrim(r->>'note'), ''), (select auth.uid()), p_pipeline, 'new')
      returning id into nid;
      added := added + 1;
      if pk is not null then seen := seen || jsonb_build_object('p' || pk, true); end if;
      if em is not null then seen := seen || jsonb_build_object('e' || em, true); end if;
      if nm is not null then seen := seen || jsonb_build_object('n' || nm, true); end if;
    exception when others then errs := errs || jsonb_build_object('row', i, 'msg', sqlerrm);
    end;
  end loop;
  return jsonb_build_object('added', added, 'skipped', skipped, 'dups', dups, 'errors', errs);
end $$;

-- groups of open leads that look like one: the same phone, e-mail or organisation name
create or replace function public.crm_dupes(p_company uuid) returns jsonb
language plpgsql stable security invoker set search_path = public as $$
begin
  if not (public.fin_can(p_company, 'sales') or public.fin_can(p_company, 'mkt')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('by', g.by, 'key', g.key, 'leads', g.leads) order by g.by, g.key) from (
    select k.by, k.key, jsonb_agg(jsonb_build_object('id', x.id, 'no', x.no, 'title', x.title, 'prospect', x.prospect, 'phone', x.phone, 'email', x.email, 'stage', x.stage, 'created_at', x.created_at) order by x.created_at) leads
      from public.crm_leads x cross join lateral (values ('phone', x.phone_key), ('email', x.email), ('name', nullif(lower(regexp_replace(btrim(coalesce(x.prospect, '')), '\s+', ' ', 'g')), ''))) k(by, key)
     where x.company_id = p_company and x.stage not in ('won','lost') and k.key is not null group by k.by, k.key having count(*) > 1) g), '[]');
end $$;

-- merge: the second lead is closed as a duplicate (never deleted) and its follow-ups move to the first
create or replace function public.crm_merge(p_keep uuid, p_dup uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a public.crm_leads; b public.crm_leads;
begin
  select * into a from public.crm_leads where id = p_keep for update;
  select * into b from public.crm_leads where id = p_dup for update;
  if a.id is null or b.id is null or a.company_id <> b.company_id or a.id = b.id then raise exception 'الفرصتان غير صالحتين'; end if;
  if not (public.fin_can(a.company_id, 'sales') or public.fin_can(a.company_id, 'mkt')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if b.stage in ('won','lost') then raise exception 'الفرصة المكررة مغلقة'; end if;
  update public.crm_activities set lead_id = a.id where lead_id = b.id;
  update public.crm_leads set phone = coalesce(phone, b.phone), email = coalesce(email, b.email), contact_name = coalesce(contact_name, b.contact_name),
    note = nullif(concat_ws(E'\n', note, case when b.note is not null then b.no || ': ' || b.note end), '') where id = a.id;
  update public.crm_leads set stage = 'lost', lost_cat = 'other', lost_reason = 'مكررة، دُمجت في ' || a.no, stage_id = null where id = b.id;
end $$;

-- ================= 6. orders, quotes and tickets paged by the database =================
create or replace function public.so_page(p_company uuid, p_kind text, p_q text default null, p_status text default null, p_off int default 0, p_lim int default 50) returns jsonb
language plpgsql stable security invoker set search_path = public as $$
declare k text := '%' || replace(replace(btrim(coalesce(p_q, '')), '%', '\%'), '_', '\_') || '%'; l int := least(greatest(coalesce(p_lim, 50), 1), 500); o int := greatest(coalesce(p_off, 0), 0); n int; ids uuid[]; pg uuid[];
begin
  if not (public.fin_can(p_company, 'sales') or (p_kind = 'order' and public.fin_can(p_company, 'stock'))) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  ids := array(select x.id from public.sales_orders x join public.parties p on p.id = x.party_id
   where x.company_id = p_company and x.kind = p_kind
     and (coalesce(p_status, '') = '' or x.status = p_status or (p_status = 'blanket' and x.blanket_id is not null)
          or (p_status = 'expired' and x.kind = 'quote' and x.status = 'open' and x.valid_until < public.riyadh_today())
          or (p_status = 'undelivered' and x.status = 'open' and exists(select 1 from public.sales_order_lines z where z.order_id = x.id and z.delivered < z.qty)))
     and (coalesce(btrim(p_q), '') = '' or x.no ilike k or p.name ilike k or p.name_en ilike k or x.note ilike k)
   order by x.date desc, x.no desc);
  n := cardinality(ids); pg := ids[o + 1 : o + l];
  return jsonb_build_object('total', n, 'off', o, 'lim', l, 'rows', coalesce((select jsonb_agg(to_jsonb(x) || jsonb_build_object('party', p.name, 'q', g.q, 'dq', g.dq, 'iq', g.iq) order by x.date desc, x.no desc)
    from public.sales_orders x join public.parties p on p.id = x.party_id
    left join lateral (select sum(qty) q, sum(delivered) dq, sum(invoiced) iq from public.sales_order_lines where order_id = x.id) g on true where x.id = any(pg)), '[]'));
end $$;

create or replace function public.tickets_page(p_company uuid, p_tab text default 'active', p_team uuid default null, p_q text default null, p_off int default 0, p_lim int default 50) returns jsonb
language plpgsql stable security invoker set search_path = public as $$
declare k text := '%' || replace(replace(btrim(coalesce(p_q, '')), '%', '\%'), '_', '\_') || '%'; l int := least(greatest(coalesce(p_lim, 50), 1), 500); o int := greatest(coalesce(p_off, 0), 0); n int; lt int; ids uuid[]; pg uuid[];
  me uuid[] := array(select public.my_emp_ids());
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select count(*) into lt from public.service_tickets t where t.company_id = p_company and t.merged_into is null and (p_team is null or t.team_id = p_team)
     and t.status not in ('resolved','closed','waiting') and ((t.first_reply_at is null and t.response_due < now()) or t.resolve_due < now());
  ids := array(select t.id from public.service_tickets t left join public.parties p on p.id = t.party_id
   where t.company_id = p_company and t.merged_into is null and (p_team is null or t.team_id = p_team)
     and (coalesce(btrim(p_q), '') = '' or t.no ilike k or t.subject ilike k or t.contact ilike k or t.serial ilike k or p.name ilike k)
     and case coalesce(p_tab, 'active') when 'all' then true when 'active' then t.status not in ('resolved','closed') when 'mine' then t.assigned_to = any(me) and t.status not in ('resolved','closed')
       when 'late' then t.status not in ('resolved','closed','waiting') and ((t.first_reply_at is null and t.response_due < now()) or t.resolve_due < now())
       when 'resolved' then t.status in ('resolved','closed') else t.status = p_tab end
   order by t.created_at desc, t.id);
  n := cardinality(ids); pg := ids[o + 1 : o + l];
  return jsonb_build_object('total', n, 'off', o, 'lim', l, 'late', lt, 'rows', coalesce((select jsonb_agg(to_jsonb(t) order by t.created_at desc, t.id) from public.service_tickets t where t.id = any(pg)), '[]'));
end $$;

-- ================= 7. price lists with dates; seasonal lists =================
alter table public.price_lists add column if not exists valid_from date, add column if not exists valid_to date, add column if not exists seasonal boolean not null default false,
  add column if not exists priority int not null default 0;
alter table public.price_lists add constraint price_lists_dates check (valid_to is null or valid_from is null or valid_to >= valid_from);
-- the customer's own list when it is in force, else a seasonal list in force (the highest priority), else the default list in force
create or replace function public.list_price(p_party uuid, p_item uuid, p_qty numeric) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare it public.items; l public.price_lists; ru public.price_list_rules; pl uuid; d date := public.riyadh_today();
begin
  select * into it from public.items where id = p_item;
  if not found then return null; end if;
  perform public.require_fin(it.company_id, 'sales');
  select price_list_id into pl from public.parties where id = p_party and company_id = it.company_id;
  select * into l from public.price_lists x where x.active and x.company_id = it.company_id and (x.valid_from is null or x.valid_from <= d) and (x.valid_to is null or x.valid_to >= d)
     and (x.id = pl or x.seasonal or x.is_default) order by (x.id = pl) desc, x.seasonal desc, x.priority desc limit 1;
  if l.id is null then return it.sale_price; end if;
  select * into ru from public.price_list_rules where list_id = l.id and item_id = p_item and min_qty <= coalesce(p_qty, 1) order by min_qty desc limit 1;
  if ru.id is not null then return coalesce(ru.price, round(coalesce(it.sale_price, 0) * (1 - ru.discount_pct / 100), public.price_dec(it.company_id))); end if;
  return round(coalesce(it.sale_price, 0) * (1 - l.discount_pct / 100), public.price_dec(it.company_id));
end $$;

-- ================= early-payment discount by a credit note =================
-- the company chooses (setting early_disc_vat, «للتحقق» with its accountant): 'none' = as 0286 (discount allowed 5965, the
-- accountant issues any VAT note himself); 'note' = a credit note on the invoice for the discount, its VAT taken from output VAT,
-- shared over the invoice's taxed rates in proportion (a zero-rated share stays on 5965).
create or replace function public.early_disc_split(p_disc numeric, p_groups jsonb) returns jsonb
language plpgsql immutable set search_path = public as $$
-- p_groups: [{rate, gross}] → [{rate, share, net, vat}], shares in proportion to gross, the last group takes the rounding
declare g jsonb; tot numeric := 0; left_ numeric := round(p_disc, 2); res jsonb := '[]'; n int := jsonb_array_length(p_groups); i int := 0; sh numeric; nt numeric;
begin
  select coalesce(sum((x->>'gross')::numeric), 0) into tot from jsonb_array_elements(p_groups) x;
  if tot <= 0 then return '[]'; end if;
  for g in select * from jsonb_array_elements(p_groups) loop
    i := i + 1;
    sh := case when i = n then left_ else round(p_disc * (g->>'gross')::numeric / tot, 2) end; left_ := left_ - sh;
    nt := round(sh / (1 + (g->>'rate')::numeric / 100), 2);
    res := res || jsonb_build_object('rate', (g->>'rate')::numeric, 'share', sh, 'net', nt, 'vat', sh - nt);
  end loop;
  return res;
end $$;
revoke all on function public.early_disc_split(numeric, jsonb) from public, anon;
grant execute on function public.early_disc_split(numeric, jsonb) to authenticated;

-- a note that adjusts the price of the whole invoice has no line of its own: src_line stays empty (returns always have one)
alter table public.credit_note_lines alter column src_line drop not null;
create or replace function public.early_disc_note(p_company uuid, p_inv uuid, p_disc numeric, p_pct numeric, p_date date) returns numeric
language plpgsql security definer set search_path = public as $$
-- internal: returns the part left for 5965 (the zero-rated share)
declare iv public.sales_invoices; sp jsonb; x jsonb; nid uuid; no text; nt numeric := 0; vt numeric := 0; rest numeric := 0;
begin
  select * into iv from public.sales_invoices where id = p_inv for update;
  sp := public.early_disc_split(p_disc, (select jsonb_agg(jsonb_build_object('rate', vat_rate, 'gross', g) order by vat_rate desc) from (select vat_rate, sum(amount + vat) g from public.sales_invoice_lines where invoice_id = p_inv group by 1) z));
  select coalesce(sum((e->>'share')::numeric), 0) into rest from jsonb_array_elements(sp) e where (e->>'rate')::numeric = 0;
  if not exists(select 1 from jsonb_array_elements(sp) e where (e->>'rate')::numeric > 0 and (e->>'share')::numeric > 0) then return rest; end if;
  no := public.next_doc_no(p_company, 'CN');
  insert into public.credit_notes(company_id, no, kind, doc_id, party_id, date, reason, subtotal, vat, total)
  values (p_company, no, 'sales', p_inv, iv.party_id, p_date, 'خصم سداد مبكر ' || p_pct || '%', 0, 0, 0) returning id into nid;
  for x in select * from jsonb_array_elements(sp) e where (e->>'rate')::numeric > 0 and (e->>'share')::numeric > 0 loop
    insert into public.credit_note_lines(note_id, src_line, item_id, account_code, qty, unit_price, vat_rate, amount, vat, cost)
    values (nid, null, null, '5965', 1, (x->>'net')::numeric, (x->>'rate')::numeric, (x->>'net')::numeric, (x->>'vat')::numeric, 0);
    nt := nt + (x->>'net')::numeric; vt := vt + (x->>'vat')::numeric;
  end loop;
  update public.credit_notes set subtotal = nt, vat = vt, total = nt + vt where id = nid;
  perform public.post_journal(p_company, p_date, 'إشعار دائن ' || no || ' — خصم سداد مبكر', 'sales_return', nid, jsonb_build_array(
    jsonb_build_object('a', '5965', 'd', nt), jsonb_build_object('a', '2200', 'd', vt), jsonb_build_object('a', '1200', 'c', nt + vt)));
  return rest;
end $$;
revoke all on function public.early_disc_note(uuid, uuid, numeric, numeric, date) from public, anon, authenticated;

select public.b5_patch('public.pay_with_discount(uuid, uuid, date, text)', array[
  '    select party_id, branch_id into party, br from public.sales_invoices where id = p_doc;
    pid := public.record_payment(', '    select party_id, branch_id into party, br from public.sales_invoices where id = p_doc;
    if (public.sales_cfg(p_company)).early_disc_vat = ''note'' then dsc := public.early_disc_note(p_company, p_doc, dsc, (x->>''pct'')::numeric, p_date); end if;
    pid := public.record_payment(',
  '    v_no := public.next_doc_no(p_company, ''RV'');
    insert into public.payments(company_id, no, direction, party_id, invoice_id, date, amount, account_code, note)
    values (p_company, v_no, ''in'', party, p_doc, p_date, dsc, ''5965'', ''خصم سداد مبكر '' || (x->>''pct'') || ''%'') returning id into did;
    perform public.post_journal(p_company, p_date, ''خصم سداد مبكر مسموح به '' || v_no, ''receipt'', did,
      jsonb_build_array(jsonb_build_object(''a'', ''5965'', ''d'', dsc), jsonb_build_object(''a'', ''1200'', ''c'', dsc)));',
  '    if dsc > 0 then
    v_no := public.next_doc_no(p_company, ''RV'');
    insert into public.payments(company_id, no, direction, party_id, invoice_id, date, amount, account_code, note)
    values (p_company, v_no, ''in'', party, p_doc, p_date, dsc, ''5965'', ''خصم سداد مبكر '' || (x->>''pct'') || ''%'') returning id into did;
    perform public.post_journal(p_company, p_date, ''خصم سداد مبكر مسموح به '' || v_no, ''receipt'', did,
      jsonb_build_array(jsonb_build_object(''a'', ''5965'', ''d'', dsc), jsonb_build_object(''a'', ''1200'', ''c'', dsc)));
    end if;']);

-- ================= 8. targets per item, category, quarter or year =================
create table public.sales_goals (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid references public.employees(id) on delete cascade,      -- null = the whole sales team
  period text not null check (period in ('month','quarter','year')), period_start date not null,
  dim text not null default 'all' check (dim in ('all','item','category')),
  item_id uuid references public.items(id) on delete cascade, category text check (length(category) <= 80),
  measure text not null default 'amount' check (measure in ('amount','qty')),
  target numeric(16,3) not null check (target > 0), active boolean not null default true,
  set_by uuid, updated_at timestamptz not null default now(),
  check ((dim = 'item') = (item_id is not null) and (dim = 'category') = (category is not null)),
  check (measure = 'amount' or dim = 'item'),
  unique nulls not distinct (company_id, employee_id, period, period_start, dim, item_id, category, measure)
);
create index sales_goals_emp on public.sales_goals(employee_id);
create index sales_goals_item on public.sales_goals(item_id);
alter table public.sales_goals enable row level security;
create policy sales_goals_read on public.sales_goals for select using (company_id in (select public.perm_cos('sales')) or coalesce(employee_id in (select public.my_emp_ids()), false));
create policy sales_goals_branch on public.sales_goals as restrictive for select using (employee_id is null or company_id in (select public.unscoped_cos()) or public.emp_branch_ok(company_id, employee_id));
grant select on public.sales_goals to authenticated;

create or replace function public.goal_period_start(p_period text, p_day date) returns date language sql immutable set search_path = public as $$
  select case p_period when 'month' then date_trunc('month', p_day) when 'quarter' then date_trunc('quarter', p_day) else date_trunc('year', p_day) end::date $$;
create or replace function public.goal_period_end(p_period text, p_start date) returns date language sql immutable set search_path = public as $$
  select (p_start + case p_period when 'month' then interval '1 month' when 'quarter' then interval '3 months' else interval '1 year' end)::date $$;
revoke all on function public.goal_period_start(text, date), public.goal_period_end(text, date) from public, anon;
grant execute on function public.goal_period_start(text, date), public.goal_period_end(text, date) to authenticated;

create or replace function public.sales_goal_set(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare e uuid := nullif(p->>'employee', '')::uuid; per text := coalesce(p->>'period', 'month'); st date; dm text := coalesce(p->>'dim', 'all'); gid uuid;
begin
  if not public.fin_can(p_company, 'sales') then raise exception 'تحديد الأهداف لإدارة المبيعات' using errcode = '42501'; end if;
  if e is not null then
    if coalesce(e = public.my_employee(p_company), false) and not public.has_role(p_company, array['owner']) then raise exception 'لا تحدد هدفك بنفسك' using errcode = '42501'; end if;
    if not exists(select 1 from public.employees where id = e and company_id = p_company) or not (p_company in (select public.unscoped_cos()) or public.emp_branch_ok(p_company, e)) then raise exception 'الموظف غير موجود'; end if;
  elsif not public.has_role(p_company, array['owner','admin','finance','manager']) then raise exception 'هدف الفريق كله لمدير المبيعات' using errcode = '42501'; end if;
  if per not in ('month','quarter','year') then raise exception 'الفترة شهر أو ربع أو سنة'; end if;
  st := public.goal_period_start(per, coalesce((p->>'start')::date, public.riyadh_today()));
  if dm = 'item' and not exists(select 1 from public.items where id = (p->>'item')::uuid and company_id = p_company) then raise exception 'اختر الصنف'; end if;
  if dm = 'category' and length(btrim(coalesce(p->>'category', ''))) = 0 then raise exception 'اختر الفئة'; end if;
  if coalesce((p->>'target')::numeric, 0) <= 0 then raise exception 'الهدف أكبر من صفر'; end if;
  insert into public.sales_goals(company_id, employee_id, period, period_start, dim, item_id, category, measure, target, set_by, active)
  values (p_company, e, per, st, dm, case when dm = 'item' then (p->>'item')::uuid end, case when dm = 'category' then btrim(p->>'category') end, coalesce(p->>'measure', 'amount'),
          (p->>'target')::numeric, (select auth.uid()), coalesce((p->>'active')::boolean, true))
  on conflict (company_id, employee_id, period, period_start, dim, item_id, category, measure) do update set target = excluded.target, active = excluded.active, set_by = excluded.set_by, updated_at = now()
  returning id into gid;
  return gid;
end $$;

-- each goal of a period with what was achieved: invoices of the period (net of VAT) less the returns dated in it, by the invoice's rep
create or replace function public.sales_goals_progress(p_company uuid, p_period text, p_start date) returns jsonb
language plpgsql stable security invoker set search_path = public as $$
declare st date := public.goal_period_start(p_period, p_start); en date := public.goal_period_end(p_period, public.goal_period_start(p_period, p_start));
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'employee_id', g.employee_id, 'name', e.full_name, 'dim', g.dim, 'item_id', g.item_id, 'item', it.name, 'category', g.category,
      'measure', g.measure, 'target', g.target, 'actual', a.v, 'pct', case when g.target > 0 then round(100 * a.v / g.target, 1) end) order by e.full_name nulls first, g.dim, it.name, g.category)
    from public.sales_goals g left join public.employees e on e.id = g.employee_id left join public.items it on it.id = g.item_id
    cross join lateral (select coalesce(sum(x.v), 0) v from (
        select case g.measure when 'qty' then l.qty else l.amount end v from public.sales_invoice_lines l join public.sales_invoices i on i.id = l.invoice_id left join public.items li on li.id = l.item_id
         where i.company_id = p_company and i.status = 'posted' and not i.is_opening and i.date >= st and i.date < en and (g.employee_id is null or i.sales_rep_id = g.employee_id)
           and (g.dim = 'all' or (g.dim = 'item' and l.item_id = g.item_id) or (g.dim = 'category' and li.category = g.category))
        union all
        select -case g.measure when 'qty' then cl.qty else cl.amount end from public.credit_note_lines cl join public.credit_notes n on n.id = cl.note_id join public.sales_invoices i on i.id = n.doc_id left join public.items li on li.id = cl.item_id
         where n.company_id = p_company and n.kind = 'sales' and cl.src_line is not null and n.date >= st and n.date < en and (g.employee_id is null or i.sales_rep_id = g.employee_id)
           and (g.dim = 'all' or (g.dim = 'item' and cl.item_id = g.item_id) or (g.dim = 'category' and li.category = g.category))) x) a
   where g.company_id = p_company and g.period = p_period and g.period_start = st and g.active), '[]');
end $$;

-- ================= 9. the till: supervisor code, returns and exchanges, the drawer =================
create table public.pos_sup_pins (company_id uuid not null references public.companies(id) on delete cascade, user_id uuid not null, pin_hash text not null, set_at timestamptz not null default now(), primary key (company_id, user_id));
alter table public.pos_sup_pins enable row level security;   -- no rule, no grant: checked by pos_sup_check only
revoke all on public.pos_sup_pins from public, anon, authenticated;
create table public.pos_sup_log (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  action text not null check (action in ('return','cancel','drawer','fail')), shift_id uuid references public.pos_shifts(id) on delete set null, ref_id uuid,
  cashier uuid not null, supervisor uuid, reason text, at timestamptz not null default now()
);
create index pos_sup_log_co on public.pos_sup_log(company_id, at desc);
create index pos_sup_log_cashier on public.pos_sup_log(cashier, at desc);
create index pos_sup_log_shift on public.pos_sup_log(shift_id);
alter table public.pos_sup_log enable row level security;
create policy pos_sup_log_read on public.pos_sup_log for select using (company_id in (select public.role_cos(array['owner','admin','finance'])) or company_id in (select public.perm_cos('void')));
grant select on public.pos_sup_log to authenticated;
create table public.pos_returns (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  shift_id uuid not null references public.pos_shifts(id), invoice_id uuid not null references public.sales_invoices(id), note_id uuid not null references public.credit_notes(id),
  payment_id uuid references public.payments(id), refund numeric(14,2) not null default 0, method text not null check (method in ('cash','card','none')),
  exchange boolean not null default false, supervisor uuid, created_by uuid not null, created_at timestamptz not null default now()
);
create index pos_returns_shift on public.pos_returns(shift_id);
create index pos_returns_invoice on public.pos_returns(invoice_id);
create index pos_returns_note on public.pos_returns(note_id);
create index pos_returns_payment on public.pos_returns(payment_id);
alter table public.pos_returns enable row level security;
create policy pos_returns_read on public.pos_returns for select using (company_id in (select public.perm_cos('sales')));
grant select on public.pos_returns to authenticated;

create or replace function public.pos_is_sup(p_company uuid, p_user uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.members m where m.company_id = p_company and m.user_id = p_user and public.member_live(m.employee_id, m.role)
     and (m.role in ('owner','admin','finance') or public.perm_direct(p_company, p_user, 'void'))) $$;
revoke all on function public.pos_is_sup(uuid, uuid) from public, anon, authenticated;

-- a supervisor sets his own code (4 to 8 digits); it is kept as a hash only
create or replace function public.pos_sup_pin_set(p_company uuid, p_pin text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.aal_ok() or not public.pos_is_sup(p_company, (select auth.uid())) then raise exception 'رمز المشرف لمن يملك صلاحية الإلغاء والمرتجعات' using errcode = '42501'; end if;
  if coalesce(p_pin, '') !~ '^[0-9]{4,8}$' then raise exception 'الرمز من 4 إلى 8 أرقام'; end if;
  if p_pin ~ '^(.)\1+$' or p_pin in ('1234','12345','123456','1234567','12345678','4321','0123') then raise exception 'اختر رمزا أصعب'; end if;
  insert into public.pos_sup_pins(company_id, user_id, pin_hash) values (p_company, (select auth.uid()), encode(sha256(convert_to(p_company::text || ':' || (select auth.uid())::text || ':' || p_pin, 'UTF8')), 'hex'))
  on conflict (company_id, user_id) do update set pin_hash = excluded.pin_hash, set_at = now();
end $$;

-- internal: the supervisor whose code this is (still a supervisor), the action written down; null for a wrong code (written as a failure);
-- five wrong codes in 15 minutes stop the cashier
create or replace function public.pos_sup_check(p_company uuid, p_pin text, p_action text, p_shift uuid, p_ref uuid, p_reason text) returns uuid
language plpgsql security definer set search_path = public as $$
declare u uuid;
begin
  if (select count(*) from public.pos_sup_log where company_id = p_company and cashier = (select auth.uid()) and action = 'fail' and at > now() - interval '15 minutes') >= 5 then
    raise exception 'محاولات خاطئة كثيرة لرمز المشرف، انتظر ربع ساعة'; end if;
  select p.user_id into u from public.pos_sup_pins p where p.company_id = p_company and p.pin_hash = encode(sha256(convert_to(p_company::text || ':' || p.user_id::text || ':' || coalesce(p_pin, ''), 'UTF8')), 'hex');
  if u is null or not public.pos_is_sup(p_company, u) then
    insert into public.pos_sup_log(company_id, action, shift_id, ref_id, cashier, reason) values (p_company, 'fail', p_shift, p_ref, (select auth.uid()), p_action);
    return null;   -- the caller answers «wrong code» without raising, so this failure stays written
  end if;
  if u = (select auth.uid()) and not public.has_role(p_company, array['owner']) then raise exception 'يُدخل الرمز مشرف غير الكاشير'; end if;
  insert into public.pos_sup_log(company_id, action, shift_id, ref_id, cashier, supervisor, reason) values (p_company, p_action, p_shift, p_ref, (select auth.uid()), u, nullif(btrim(coalesce(p_reason, '')), ''));
  return u;
end $$;
revoke all on function public.pos_sup_check(uuid, text, text, uuid, uuid, text) from public, anon, authenticated;

-- a refund paid to a customer on his invoice reduces what the invoice has received
create or replace function public.paid_on(p_doc uuid) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce((select sum(case when direction = 'out' and invoice_id is not null then -amount else amount end) from public.payments where invoice_id = p_doc or bill_id = p_doc), 0)
       + coalesce((select sum(total) from public.credit_notes where doc_id = p_doc), 0) $$;

select public.b5_patch('public.post_credit_note(uuid, jsonb)', array[
  'coalesce(current_setting(''waad.cn_rep'', true), '''') = txid_current()::text) then',
  '(coalesce(current_setting(''waad.cn_rep'', true), '''') = txid_current()::text or coalesce(current_setting(''waad.pos_ret'', true), '''') = txid_current()::text)) then']);
select public.b5_patch('public.pos_shift_summary(uuid)', array[
  '''expected_cash'', s.opening_float + coalesce((select sum(amount) from pay where account_code = ''1110''), 0),',
  '''refunds'', coalesce((select sum(r.refund) from public.pos_returns r where r.shift_id = p_shift), 0), ''refunds_cash'', coalesce((select sum(r.refund) from public.pos_returns r where r.shift_id = p_shift and r.method = ''cash''), 0),
    ''expected_cash'', s.opening_float + coalesce((select sum(amount) from pay where account_code = ''1110''), 0) - coalesce((select sum(r.refund) from public.pos_returns r where r.shift_id = p_shift and r.method = ''cash''), 0),']);

-- a return at the till: a credit note on the invoice (its lines, its VAT, its stock back to where it left) and the refund in cash or to
-- the card, inside the cashier's shift. A cashier without «void» (or always, when the company asks) needs a supervisor's code.
create or replace function public.pos_return(p_company uuid, p_shift uuid, p_invoice uuid, p_lines jsonb, p_refund text, p_reason text, p_pin text default null, p_exchange boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.pos_shifts; iv public.sales_invoices; sup uuid; nid uuid; amt numeric; pay uuid; no text; acc text; c public.sales_settings := public.sales_cfg(p_company); exp numeric;
begin
  perform public.require_fin(p_company, 'sales');
  select * into s from public.pos_shifts where id = p_shift and company_id = p_company for update;
  if not found or s.status <> 'open' then raise exception 'الوردية غير مفتوحة'; end if;
  if s.opened_by <> (select auth.uid()) and not public.has_role(p_company, array['owner','admin','finance']) then raise exception 'المرتجع من وردية الكاشير نفسه' using errcode = '42501'; end if;
  select * into iv from public.sales_invoices where id = p_invoice and company_id = p_company;
  if not found or iv.status <> 'posted' then raise exception 'الفاتورة غير موجودة أو ملغاة'; end if;
  if p_refund not in ('cash','card','none') then raise exception 'طريقة الرد نقدا أو للبطاقة أو بلا رد'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب المرتجع'; end if;
  if 'return' = any(c.sup_actions) or not public.fin_can(p_company, 'void') then
    sup := public.pos_sup_check(p_company, p_pin, 'return', p_shift, p_invoice, p_reason);
    if sup is null then return jsonb_build_object('error', 'رمز المشرف غير صحيح'); end if;
  end if;
  perform set_config('waad.pos_ret', txid_current()::text, true);
  nid := public.post_credit_note(p_company, jsonb_build_object('kind', 'sales', 'doc', p_invoice, 'date', public.riyadh_today(), 'reason', btrim(p_reason), 'lines', p_lines));
  perform set_config('waad.pos_ret', '', true);
  -- refund only what the invoice had received beyond what is still owed after the note
  amt := 0;
  if p_refund <> 'none' then
    select greatest(least(n.total, public.paid_on(p_invoice) - iv.total), 0) into amt from public.credit_notes n where n.id = nid;
  end if;
  if amt > 0 then
    acc := case p_refund when 'cash' then '1110' else '1120' end;
    if p_refund = 'cash' then
      exp := (public.pos_shift_summary(p_shift)->>'expected_cash')::numeric;
      if amt > exp then raise exception 'النقد في الدرج (%) لا يكفي للرد', exp; end if;
    end if;
    no := public.next_doc_no(p_company, 'PV');
    insert into public.payments(company_id, no, direction, party_id, invoice_id, date, amount, account_code, note)
    values (p_company, no, 'out', iv.party_id, p_invoice, public.riyadh_today(), amt, acc, 'رد مرتجع ' || iv.no) returning id into pay;
    perform public.post_journal(p_company, public.riyadh_today(), 'رد مرتجع نقطة البيع ' || no, 'payment', pay,
      jsonb_build_array(jsonb_build_object('a', '1200', 'd', amt), jsonb_build_object('a', acc, 'c', amt)));
  end if;
  insert into public.pos_returns(company_id, shift_id, invoice_id, note_id, payment_id, refund, method, exchange, supervisor, created_by)
  values (p_company, p_shift, p_invoice, nid, pay, amt, case when amt > 0 then p_refund else 'none' end, coalesce(p_exchange, false), sup, (select auth.uid()));
  return jsonb_build_object('note', nid, 'refund', amt, 'no', (select n.no from public.credit_notes n where n.id = nid));
end $$;

-- the receipt to return from: by its number, with what is still returnable per line
create or replace function public.pos_receipt_find(p_company uuid, p_no text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare iv public.sales_invoices;
begin
  perform public.require_fin(p_company, 'sales');
  select * into iv from public.sales_invoices where company_id = p_company and upper(no) = upper(btrim(coalesce(p_no, ''))) and status = 'posted';
  if not found then return null; end if;
  if not (p_company in (select public.unscoped_cos()) or public.branch_ok(p_company, iv.branch_id)) then return null; end if;
  return jsonb_build_object('id', iv.id, 'no', iv.no, 'date', iv.date, 'total', iv.total, 'paid', public.paid_on(iv.id), 'party', (select name from public.parties where id = iv.party_id),
    'lines', (select jsonb_agg(jsonb_build_object('line', l.id, 'item', i.name, 'code', i.code, 'qty', l.qty, 'price', l.unit_price, 'rate', l.vat_rate, 'amount', l.amount, 'vat', l.vat,
       'left', l.qty - coalesce((select sum(cl.qty) from public.credit_note_lines cl where cl.src_line = l.id), 0)) order by l.id)
      from public.sales_invoice_lines l left join public.items i on i.id = l.item_id where l.invoice_id = iv.id));
end $$;

-- the drawer opened without a sale: who, why, and the supervisor when the company asks for one (Waad does not drive the drawer)
create or replace function public.pos_drawer_open(p_company uuid, p_shift uuid, p_reason text, p_pin text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.pos_shifts; sup uuid; lid uuid;
begin
  perform public.require_fin(p_company, 'sales');
  select * into s from public.pos_shifts where id = p_shift and company_id = p_company;
  if not found or s.status <> 'open' then raise exception 'الوردية غير مفتوحة'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب فتح الدرج'; end if;
  if 'drawer' = any((public.sales_cfg(p_company)).sup_actions) then
    sup := public.pos_sup_check(p_company, p_pin, 'drawer', p_shift, null, p_reason);
    if sup is null then return jsonb_build_object('error', 'رمز المشرف غير صحيح'); end if;
    select id into lid from public.pos_sup_log where company_id = p_company and supervisor = sup and action = 'drawer' order by at desc limit 1;
  else
    insert into public.pos_sup_log(company_id, action, shift_id, cashier, reason) values (p_company, 'drawer', p_shift, (select auth.uid()), btrim(p_reason)) returning id into lid;
  end if;
  return jsonb_build_object('id', lid);
end $$;

-- a restaurant order already sent to the kitchen: a manager, or the cashier with a supervisor's code
select public.b5_patch('public.pos_order_cancel(uuid, text)', array[
  'and not public.has_role(o.company_id, array[''owner'',''admin'',''finance'']) then', 'and not public.has_role(o.company_id, array[''owner'',''admin'',''finance''])
     and coalesce(current_setting(''waad.pos_sup'', true), '''') <> txid_current()::text then']);
create or replace function public.pos_order_cancel_sup(p_order uuid, p_reason text, p_pin text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare o public.pos_orders;
begin
  select * into o from public.pos_orders where id = p_order;
  if not found then raise exception 'الطلب غير موجود'; end if;
  perform public.require_fin(o.company_id, 'sales');
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب الإلغاء'; end if;
  if public.pos_sup_check(o.company_id, p_pin, 'cancel', null, o.id, p_reason) is null then return jsonb_build_object('error', 'رمز المشرف غير صحيح'); end if;
  perform set_config('waad.pos_sup', txid_current()::text, true);
  perform public.pos_order_cancel(p_order, p_reason);
  perform set_config('waad.pos_sup', '', true);
  return jsonb_build_object('ok', true);
end $$;

-- ================= branch comparison with the busy hours =================
create or replace function public.branch_sales_compare(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc uuid[] := public.branch_scope(p_company);
begin
  if not (public.has_role(p_company, array['owner','admin','finance']) or public.fin_can(p_company, 'dash')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_to < p_from or p_to - p_from > 400 then raise exception 'المدة حتى 400 يوم'; end if;
  return jsonb_build_object('branches', coalesce((select jsonb_agg(jsonb_build_object('branch_id', z.b, 'name', coalesce(br.name, 'بلا فرع'), 'name_en', br.name_en, 'n', z.n, 'net', z.net, 'total', z.tot,
        'avg', case when z.n > 0 then round(z.tot / z.n, 2) end, 'pos', z.pos, 'returns', coalesce(r.v, 0)) order by z.tot desc)
      from (select i.branch_id b, count(*) n, sum(i.subtotal) net, sum(i.total) tot, count(*) filter (where i.pos_shift_id is not null) pos from public.sales_invoices i
             where i.company_id = p_company and i.status = 'posted' and not i.is_opening and i.date between p_from and p_to and (sc is null or i.branch_id = any(sc)) group by 1) z
      left join public.branches br on br.id = z.b
      left join (select i.branch_id b, sum(n.total) v from public.credit_notes n join public.sales_invoices i on i.id = n.doc_id where n.company_id = p_company and n.kind = 'sales' and n.date between p_from and p_to group by 1) r on r.b is not distinct from z.b), '[]'),
    'hours', coalesce((select jsonb_agg(jsonb_build_object('branch_id', h.b, 'dow', h.dow, 'hour', h.hr, 'n', h.n, 'total', h.t)) from (
        select i.branch_id b, extract(dow from i.created_at at time zone 'Asia/Riyadh')::int dow, extract(hour from i.created_at at time zone 'Asia/Riyadh')::int hr, count(*) n, sum(i.total) t
          from public.sales_invoices i where i.company_id = p_company and i.status = 'posted' and not i.is_opening and i.date between p_from and p_to and (sc is null or i.branch_id = any(sc)) group by 1, 2, 3) h), '[]'));
end $$;

-- ================= margins per invoice, customer, item, rep or branch =================
-- revenue and cost of the invoices dated in the period, less the returns dated in it (their own revenue and cost)
create or replace function public.sales_margin(p_company uuid, p_from date, p_to date, p_by text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc uuid[] := public.branch_scope(p_company);
begin
  if not (public.has_role(p_company, array['owner','admin','finance','accountant']) or public.fin_can(p_company, 'reports')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_by not in ('invoice','customer','item','rep','branch','category') then raise exception 'التجميع غير صحيح'; end if;
  if p_to < p_from or p_to - p_from > 800 then raise exception 'المدة حتى 800 يوم'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('key', g.k, 'name', g.nm, 'ref', g.ref, 'revenue', g.rv, 'cost', g.cs, 'margin', g.rv - g.cs, 'pct', case when g.rv <> 0 then round(100 * (g.rv - g.cs) / g.rv, 1) end, 'qty', g.q) order by g.rv - g.cs desc)
    from (select x.k, max(x.nm) nm, max(x.ref) ref, sum(x.rv) rv, sum(x.cs) cs, sum(x.q) q from (
      select case p_by when 'invoice' then i.id::text when 'customer' then i.party_id::text when 'item' then l.item_id::text when 'rep' then coalesce(i.sales_rep_id::text, '-') when 'branch' then coalesce(i.branch_id::text, '-') else coalesce(it.category, '-') end k,
             case p_by when 'invoice' then i.no when 'customer' then p.name when 'item' then coalesce(it.code || ' · ', '') || coalesce(it.name, '') when 'rep' then e.full_name when 'branch' then br.name else it.category end nm,
             case p_by when 'invoice' then p.name when 'item' then it.unit end ref, l.amount rv, l.cost cs, l.qty q
        from public.sales_invoice_lines l join public.sales_invoices i on i.id = l.invoice_id join public.parties p on p.id = i.party_id left join public.items it on it.id = l.item_id
        left join public.employees e on e.id = i.sales_rep_id left join public.branches br on br.id = i.branch_id
       where i.company_id = p_company and i.status = 'posted' and not i.is_opening and i.date between p_from and p_to and (sc is null or i.branch_id = any(sc))
      union all
      select case p_by when 'invoice' then i.id::text when 'customer' then i.party_id::text when 'item' then cl.item_id::text when 'rep' then coalesce(i.sales_rep_id::text, '-') when 'branch' then coalesce(i.branch_id::text, '-') else coalesce(it.category, '-') end,
             case p_by when 'invoice' then i.no when 'customer' then p.name when 'item' then coalesce(it.code || ' · ', '') || coalesce(it.name, '') when 'rep' then e.full_name when 'branch' then br.name else it.category end,
             case p_by when 'invoice' then p.name when 'item' then it.unit end, -cl.amount, -cl.cost, -cl.qty
        from public.credit_note_lines cl join public.credit_notes n on n.id = cl.note_id join public.sales_invoices i on i.id = n.doc_id join public.parties p on p.id = i.party_id left join public.items it on it.id = cl.item_id
        left join public.employees e on e.id = i.sales_rep_id left join public.branches br on br.id = i.branch_id
       where n.company_id = p_company and n.kind = 'sales' and cl.src_line is not null and n.date between p_from and p_to and (sc is null or i.branch_id = any(sc))) x group by x.k) g), '[]');
end $$;

-- ================= 10. the shop: the company's legal details and its own terms, delivery and return dates =================
alter table public.shop_orders add column if not exists terms_ok_at timestamptz, add column if not exists deliver_by date, add column if not exists delivered_at timestamptz,
  add column if not exists return_until date;
grant select (terms_ok_at, deliver_by, delivered_at, return_until) on public.shop_orders to authenticated;
-- the legal details are the company's own record (CR, VAT number, national address, contact); the texts are the company's, Waad writes none
create or replace function public.shop_view(p_key text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c public.companies; s public.sales_settings;
begin
  if coalesce(p_key, '') !~ '^[0-9a-f]{32}$' then return null; end if;
  select * into c from public.companies where shop_key = p_key;
  if not found or not public.module_on(c.id, 'sales') then return null; end if;
  s := public.sales_cfg(c.id);
  return jsonb_build_object('company', c.name, 'company_en', c.name_en, 'logo', c.logo, 'note', c.shop_note,
    'legal', jsonb_strip_nulls(jsonb_build_object('cr_no', nullif(btrim(c.cr_no), ''), 'vat_no', nullif(btrim(c.vat_no), ''), 'unified_no', nullif(btrim(c.unified_no), ''),
      'address', nullif(concat_ws('، ', nullif(concat_ws(' ', c.bld_no, c.street), ''), c.district, c.city, nullif(concat_ws('-', c.postal_code, c.add_no), ''), c.short_address), ''),
      'phone', coalesce(s.shop_contact_phone, nullif(btrim(c.phone), '')), 'email', coalesce(s.shop_contact_email, nullif(btrim(c.email), '')))),
    'terms', jsonb_strip_nulls(jsonb_build_object('terms', s.shop_terms, 'returns', s.shop_returns, 'delivery', s.shop_delivery, 'payment', s.shop_payment, 'warranty', s.shop_warranty,
      'return_days', s.shop_return_days, 'delivery_days', s.shop_delivery_days)),
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'code', i.code, 'name', i.name, 'name_en', i.name_en, 'desc', i.shop_desc, 'unit', i.unit,
        'price', public.shop_price(i), 'available', i.type <> 'stock' or (public.stock_state(i.id)).qty > 0) order by i.name)
      from public.items i where i.company_id = c.id and i.shop and i.active and coalesce(i.sale_price, 0) > 0), '[]'));
end $$;

drop function if exists public.shop_order(text, text, text, text, text, text, text, jsonb);
create or replace function public.shop_order(p_key text, p_name text, p_phone text, p_email text, p_city text, p_address text, p_note text, p_lines jsonb, p_terms_ok boolean default false) returns text
language plpgsql security definer set search_path = public as $$
declare c public.companies; v_ip text := public.chat_ip(); l jsonb; it public.items; ls jsonb := '[]'; tot numeric := 0; q numeric; v text; s public.sales_settings;
begin
  if coalesce(p_key, '') !~ '^[0-9a-f]{32}$' then raise exception 'المتجر غير متاح'; end if;
  select * into c from public.companies where shop_key = p_key;
  if not found or not public.module_on(c.id, 'sales') then raise exception 'المتجر غير متاح'; end if;
  s := public.sales_cfg(c.id);
  -- when the company has written its terms, the buyer confirms he read them before ordering
  if coalesce(s.shop_terms, s.shop_returns) is not null and not coalesce(p_terms_ok, false) then raise exception 'اطّلع على الشروط وسياسة الإرجاع ووافق عليها أولا'; end if;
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
  insert into public.shop_orders(company_id, no, name, phone, email, city, address, note, lines, est_total, ip, terms_ok_at, deliver_by)
  values (c.id, v, left(btrim(coalesce(p_name, '')), 80), btrim(coalesce(p_phone, '')), nullif(lower(btrim(coalesce(p_email, ''))), ''), nullif(left(btrim(coalesce(p_city, '')), 60), ''),
          nullif(left(btrim(coalesce(p_address, '')), 300), ''), nullif(left(btrim(coalesce(p_note, '')), 1000), ''), ls, round(tot, 2), v_ip,
          case when p_terms_ok then now() end, case when s.shop_delivery_days is not null then public.riyadh_today() + s.shop_delivery_days end);
  return v;
end $$;
revoke all on function public.shop_order(text, text, text, text, text, text, text, jsonb, boolean) from public;
grant execute on function public.shop_order(text, text, text, text, text, text, text, jsonb, boolean) to anon, authenticated;

-- handed over: the company's return period starts
create or replace function public.shop_order_delivered(p_id uuid, p_at date default null) returns void
language plpgsql security definer set search_path = public as $$
declare o public.shop_orders; d date := coalesce(p_at, public.riyadh_today()); s public.sales_settings;
begin
  select * into o from public.shop_orders where id = p_id for update;
  if not found or not public.fin_can(o.company_id, 'sales') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.status <> 'accepted' then raise exception 'يُسجَّل التسليم لطلب مقبول'; end if;
  if o.delivered_at is not null then raise exception 'سُجّل تسليمه من قبل'; end if;
  if d > public.riyadh_today() or d < o.created_at::date then raise exception 'تاريخ التسليم بين تاريخ الطلب واليوم'; end if;
  s := public.sales_cfg(o.company_id);
  update public.shop_orders set delivered_at = d::timestamptz, return_until = case when s.shop_return_days is not null then d + s.shop_return_days end where id = p_id;
end $$;

-- ================= lead forms for the company's own site =================
create table public.lead_forms (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  key text not null unique default replace(gen_random_uuid()::text, '-', ''),
  name text not null check (length(btrim(name)) between 2 and 80),
  title text check (length(title) <= 120), intro text check (length(intro) <= 1000), thanks text check (length(thanks) <= 500),
  fields text[] not null default '{name,phone,email,org,message}' check (fields <@ array['name','phone','email','org','city','message']),
  required text[] not null default '{name,phone}' check (required <@ array['name','phone','email','org','city','message']),
  consent_text text check (length(consent_text) <= 1000),   -- the company's own wording for marketing consent
  pipeline_id uuid references public.crm_pipelines(id) on delete set null, owner_id uuid,
  active boolean not null default true, created_at timestamptz not null default now()
);
create index lead_forms_pipeline on public.lead_forms(pipeline_id);
create index if not exists crm_leads_form on public.crm_leads(form_id) where form_id is not null;
alter table public.crm_leads add constraint crm_leads_form_fk foreign key (form_id) references public.lead_forms(id) on delete set null;
create table public.lead_form_hits (ip text not null, form_id uuid not null references public.lead_forms(id) on delete cascade, at timestamptz not null default now());
create index lead_form_hits_ip on public.lead_form_hits(ip, at);
create index lead_form_hits_form on public.lead_form_hits(form_id, at);
alter table public.lead_forms enable row level security;
alter table public.lead_form_hits enable row level security;   -- no rule: written by lead_form_submit only
revoke all on public.lead_form_hits from public, anon, authenticated;
create policy lead_forms_read on public.lead_forms for select using (company_id in (select public.perm_cos('sales')) or company_id in (select public.perm_cos('mkt')));
grant select on public.lead_forms to authenticated;

create or replace function public.lead_form_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare fid uuid := nullif(p->>'id', '')::uuid; fl text[] := array(select jsonb_array_elements_text(coalesce(p->'fields', '["name","phone","email","org","message"]')));
  rq text[] := array(select jsonb_array_elements_text(coalesce(p->'required', '["name","phone"]')));
begin
  if not (public.fin_can(p_company, 'sales') or public.fin_can(p_company, 'mkt')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not rq <@ fl then raise exception 'الحقل الإلزامي يكون من حقول النموذج'; end if;
  if not ('phone' = any(fl) or 'email' = any(fl)) then raise exception 'النموذج يحتاج الجوال أو البريد للتواصل'; end if;
  if nullif(p->>'pipeline', '') is not null and not exists(select 1 from public.crm_pipelines where id = (p->>'pipeline')::uuid and company_id = p_company) then raise exception 'خط البيع غير موجود'; end if;
  if nullif(p->>'owner', '') is not null and not exists(select 1 from public.members where company_id = p_company and user_id = (p->>'owner')::uuid) then raise exception 'المسؤول ليس من مستخدمي المنشأة'; end if;
  if fid is null then
    insert into public.lead_forms(company_id, name, title, intro, thanks, fields, required, consent_text, pipeline_id, owner_id)
    values (p_company, btrim(p->>'name'), nullif(btrim(p->>'title'), ''), nullif(btrim(p->>'intro'), ''), nullif(btrim(p->>'thanks'), ''), fl, rq, nullif(btrim(p->>'consent'), ''),
            nullif(p->>'pipeline', '')::uuid, nullif(p->>'owner', '')::uuid) returning id into fid;
  else
    update public.lead_forms set name = btrim(p->>'name'), title = nullif(btrim(p->>'title'), ''), intro = nullif(btrim(p->>'intro'), ''), thanks = nullif(btrim(p->>'thanks'), ''), fields = fl, required = rq,
      consent_text = nullif(btrim(p->>'consent'), ''), pipeline_id = nullif(p->>'pipeline', '')::uuid, owner_id = nullif(p->>'owner', '')::uuid, active = coalesce((p->>'active')::boolean, true)
     where id = fid and company_id = p_company;
    if not found then raise exception 'النموذج غير موجود'; end if;
  end if;
  return fid;
end $$;

create or replace function public.lead_form_view(p_key text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare f public.lead_forms; c public.companies;
begin
  if coalesce(p_key, '') !~ '^[0-9a-f]{32}$' then return null; end if;
  select * into f from public.lead_forms where key = p_key and active;
  if not found or not public.module_on(f.company_id, 'sales') then return null; end if;
  select * into c from public.companies where id = f.company_id;
  return jsonb_build_object('company', c.name, 'company_en', c.name_en, 'logo', c.logo, 'title', f.title, 'intro', f.intro, 'thanks', f.thanks, 'fields', to_jsonb(f.fields),
    'required', to_jsonb(f.required), 'consent', f.consent_text);
end $$;

-- a visitor's request: five per device an hour, 300 a form a day; the same phone or e-mail on an open lead adds a follow-up to it
create or replace function public.lead_form_submit(p_key text, p jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare f public.lead_forms; v_ip text := public.chat_ip(); nm text := left(btrim(coalesce(p->>'name', '')), 80); ph text := left(btrim(coalesce(p->>'phone', '')), 30);
  em text := nullif(lower(left(btrim(coalesce(p->>'email', '')), 120)), ''); org text := nullif(left(btrim(coalesce(p->>'org', '')), 120), ''); msg text := nullif(left(btrim(coalesce(p->>'message', '')), 2000), '');
  city text := nullif(left(btrim(coalesce(p->>'city', '')), 60), ''); pk text; ex public.crm_leads; k text;
begin
  if coalesce(p_key, '') !~ '^[0-9a-f]{32}$' then raise exception 'النموذج غير متاح'; end if;
  select * into f from public.lead_forms where key = p_key and active;
  if not found or not public.module_on(f.company_id, 'sales') then raise exception 'النموذج غير متاح'; end if;
  if (select count(*) from public.lead_form_hits where ip = v_ip and at > now() - interval '1 hour') >= 5 then raise exception 'طلبات كثيرة من هذا الجهاز، حاول لاحقا'; end if;
  if (select count(*) from public.lead_form_hits where form_id = f.id and at > now() - interval '1 day') >= 300 then raise exception 'حاول لاحقا'; end if;
  foreach k in array f.required loop
    if length(btrim(coalesce(p->>k, ''))) = 0 then raise exception 'أكمل الحقول المطلوبة'; end if;
  end loop;
  if em is not null and em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'البريد الإلكتروني غير صحيح'; end if;
  if ph <> '' and ph !~ '^[+0-9 ()-]{7,20}$' then raise exception 'رقم الجوال غير صحيح'; end if;
  if f.consent_text is not null and not coalesce((p->>'consent')::boolean, false) then raise exception 'وافق على شرط التواصل أولا'; end if;
  delete from public.lead_form_hits where at < now() - interval '1 day';
  insert into public.lead_form_hits(ip, form_id) values (v_ip, f.id);
  pk := public.crm_phone_key(ph);
  select * into ex from public.crm_leads where company_id = f.company_id and stage not in ('won','lost') and ((pk is not null and phone_key = pk) or (em is not null and email = em)) order by updated_at desc limit 1;
  if ex.id is not null then
    insert into public.crm_activities(company_id, lead_id, kind, due_at, note, user_id) values (f.company_id, ex.id, 'task', now(), left('طلب جديد من نموذج «' || f.name || '»: ' || coalesce(msg, ''), 1000), ex.owner_id);
    return ex.no;
  end if;
  insert into public.crm_leads(company_id, title, prospect, contact_name, phone, email, source, stage, note, owner_id, pipeline_id, form_id, consent_at, consent_text)
  values (f.company_id, left('طلب من الموقع: ' || coalesce(org, nm, ph), 200), coalesce(org, nullif(nm, ''), ph), nullif(nm, ''), nullif(ph, ''), em, 'website', 'new',
          nullif(concat_ws(E'\n', msg, case when city is not null then 'المدينة: ' || city end), ''), f.owner_id, f.pipeline_id, f.id,
          case when f.consent_text is not null then now() end, f.consent_text)
  returning no into k;
  return k;
end $$;

-- ================= the installed base: what each customer has, where, until when under warranty =================
create table public.customer_assets (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  party_id uuid not null references public.parties(id), address_id uuid references public.party_addresses(id) on delete set null,
  item_id uuid references public.items(id), serial text check (length(serial) <= 80), name text not null check (length(btrim(name)) between 1 and 160),
  installed_on date, warranty_until date, status text not null default 'active' check (status in ('active','removed','replaced')),
  note text check (length(note) <= 2000), source_kind text check (source_kind in ('invoice','delivery','manual')), source_id uuid,
  created_by uuid, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create unique index customer_assets_serial on public.customer_assets(company_id, item_id, serial) where serial is not null;
create index customer_assets_party on public.customer_assets(party_id);
create index customer_assets_address on public.customer_assets(address_id);
create index customer_assets_item on public.customer_assets(item_id);
alter table public.service_tickets add column if not exists asset_id uuid references public.customer_assets(id) on delete set null;
alter table public.field_jobs add column if not exists asset_id uuid references public.customer_assets(id) on delete set null, add column if not exists address_id uuid references public.party_addresses(id) on delete set null,
  add column if not exists checkin_lat numeric(9,6), add column if not exists checkin_lng numeric(9,6), add column if not exists checkin_at timestamptz, add column if not exists checkin_m int;
create index if not exists service_tickets_asset on public.service_tickets(asset_id) where asset_id is not null;
create index if not exists field_jobs_asset on public.field_jobs(asset_id) where asset_id is not null;
create index if not exists field_jobs_address on public.field_jobs(address_id) where address_id is not null;
alter table public.customer_assets enable row level security;
create policy customer_assets_read on public.customer_assets for select using (company_id in (select public.perm_cos('sales')));
grant select on public.customer_assets to authenticated;

create or replace function public.cust_asset_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare aid uuid := nullif(p->>'id', '')::uuid; pid uuid := (p->>'party')::uuid; it public.items;
begin
  perform public.require_fin(p_company, 'sales');
  if not exists(select 1 from public.parties where id = pid and company_id = p_company and kind = 'customer') then raise exception 'اختر العميل'; end if;
  if nullif(p->>'address', '') is not null and not exists(select 1 from public.party_addresses where id = (p->>'address')::uuid and party_id = pid) then raise exception 'العنوان ليس لهذا العميل'; end if;
  if nullif(p->>'item', '') is not null then select * into it from public.items where id = (p->>'item')::uuid and company_id = p_company; if not found then raise exception 'صنف غير موجود'; end if; end if;
  if aid is null then
    insert into public.customer_assets(company_id, party_id, address_id, item_id, serial, name, installed_on, warranty_until, note, source_kind, created_by)
    values (p_company, pid, nullif(p->>'address', '')::uuid, it.id, nullif(btrim(p->>'serial'), ''), coalesce(nullif(btrim(p->>'name'), ''), it.name), nullif(p->>'installed_on', '')::date,
            coalesce(nullif(p->>'warranty_until', '')::date, case when it.warranty_months > 0 and nullif(p->>'installed_on', '') is not null then ((p->>'installed_on')::date + make_interval(months => it.warranty_months))::date end),
            nullif(btrim(p->>'note'), ''), 'manual', (select auth.uid())) returning id into aid;
  else
    update public.customer_assets set party_id = pid, address_id = nullif(p->>'address', '')::uuid, item_id = it.id, serial = nullif(btrim(p->>'serial'), ''), name = coalesce(nullif(btrim(p->>'name'), ''), it.name, name),
      installed_on = nullif(p->>'installed_on', '')::date, warranty_until = nullif(p->>'warranty_until', '')::date, status = coalesce(p->>'status', status), note = nullif(btrim(p->>'note'), ''), updated_at = now()
     where id = aid and company_id = p_company;
    if not found then raise exception 'الجهاز غير موجود'; end if;
  end if;
  return aid;
exception when unique_violation then raise exception 'هذا الرقم التسلسلي مسجل لجهاز آخر';
end $$;

-- the serial numbers already sold to the customer (invoice or delivery) become his installed base, once each
create or replace function public.cust_asset_sync(p_company uuid, p_party uuid) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  perform public.require_fin(p_company, 'sales');
  insert into public.customer_assets(company_id, party_id, item_id, serial, name, installed_on, warranty_until, source_kind, source_id, created_by)
  select p_company, p_party, s.item_id, s.serial, i.name, s.out_date, case when i.warranty_months > 0 then (s.out_date + make_interval(months => i.warranty_months))::date end,
         s.out_kind, s.out_id, (select auth.uid())
    from public.item_serials s join public.items i on i.id = s.item_id
   where s.company_id = p_company and s.status = 'sold' and ((s.out_kind = 'invoice' and exists(select 1 from public.sales_invoices v where v.id = s.out_id and v.party_id = p_party))
      or (s.out_kind = 'delivery' and exists(select 1 from public.delivery_notes v where v.id = s.out_id and v.party_id = p_party)))
     and not exists(select 1 from public.customer_assets a where a.company_id = p_company and a.item_id = s.item_id and a.serial = s.serial);
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function public.ticket_asset_set(p_ticket uuid, p_asset uuid) returns void
language plpgsql security definer set search_path = public as $$
declare t public.service_tickets;
begin
  select * into t from public.service_tickets where id = p_ticket;
  if not found then raise exception 'التذكرة غير موجودة'; end if;
  perform public.require_fin(t.company_id, 'sales');
  if p_asset is not null and not exists(select 1 from public.customer_assets where id = p_asset and company_id = t.company_id and (t.party_id is null or party_id = t.party_id)) then raise exception 'الجهاز ليس لهذا العميل'; end if;
  update public.service_tickets set asset_id = p_asset, serial = coalesce((select serial from public.customer_assets where id = p_asset), serial),
    warranty_until = coalesce((select warranty_until from public.customer_assets where id = p_asset), warranty_until) where id = p_ticket;
end $$;

-- ================= field visits: arrival with coordinates, the day's map and route =================
create or replace function public.field_job_checkin(p_job uuid, p_lat numeric, p_lng numeric) returns int
language plpgsql security definer set search_path = public as $$
declare j public.field_jobs; m int; la numeric; lo numeric;
begin
  select * into j from public.field_jobs where id = p_job for update;
  if not found then raise exception 'الزيارة غير موجودة'; end if;
  if not (coalesce(j.assigned_to in (select public.my_emp_ids()), false) or public.fin_can(j.company_id, 'sales')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_lat is null or p_lng is null or abs(p_lat) > 90 or abs(p_lng) > 180 then raise exception 'الموقع غير صحيح'; end if;
  la := coalesce(j.lat, (select lat from public.party_addresses where id = j.address_id)); lo := coalesce(j.lng, (select lng from public.party_addresses where id = j.address_id));
  if la is not null and lo is not null then
    m := round(2 * 6371000 * asin(sqrt(power(sin(radians(p_lat - la) / 2), 2) + cos(radians(la)) * cos(radians(p_lat)) * power(sin(radians(p_lng - lo) / 2), 2))))::int;
  end if;
  update public.field_jobs set checkin_lat = round(p_lat, 6), checkin_lng = round(p_lng, 6), checkin_at = now(), checkin_m = m where id = p_job;
  return m;
end $$;

create or replace function public.field_job_place(p_job uuid, p_address uuid, p_asset uuid) returns void
language plpgsql security definer set search_path = public as $$
declare j public.field_jobs; a public.party_addresses;
begin
  select * into j from public.field_jobs where id = p_job for update;
  if not found then raise exception 'الزيارة غير موجودة'; end if;
  perform public.require_fin(j.company_id, 'sales');
  if p_address is not null then
    select * into a from public.party_addresses where id = p_address and company_id = j.company_id and (j.party_id is null or party_id = j.party_id);
    if not found then raise exception 'العنوان ليس لهذا العميل'; end if;
  end if;
  if p_asset is not null and not exists(select 1 from public.customer_assets where id = p_asset and company_id = j.company_id and (j.party_id is null or party_id = j.party_id)) then raise exception 'الجهاز ليس لهذا العميل'; end if;
  update public.field_jobs set address_id = p_address, asset_id = p_asset, lat = coalesce(a.lat, lat), lng = coalesce(a.lng, lng),
    address = coalesce(nullif(concat_ws('، ', nullif(concat_ws(' ', a.bld_no, a.street), ''), a.district, a.city, a.short_address), ''), address) where id = p_job;
end $$;

-- the jobs of a day with their coordinates (the job's own, else its address's), for the dispatcher's map and route
create or replace function public.field_map(p_company uuid, p_day date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'sales');
  return coalesce((select jsonb_agg(jsonb_build_object('id', j.id, 'no', j.no, 'title', j.title, 'status', j.status, 'at', j.scheduled_at, 'party', p.name, 'address', j.address,
      'lat', coalesce(j.lat, a.lat), 'lng', coalesce(j.lng, a.lng), 'tech_id', j.assigned_to, 'tech', e.full_name, 'checkin_at', j.checkin_at, 'checkin_m', j.checkin_m, 'asset', ca.name, 'serial', ca.serial) order by e.full_name nulls last, j.scheduled_at)
    from public.field_jobs j left join public.parties p on p.id = j.party_id left join public.party_addresses a on a.id = j.address_id left join public.employees e on e.id = j.assigned_to
    left join public.customer_assets ca on ca.id = j.asset_id
   where j.company_id = p_company and (j.scheduled_at at time zone 'Asia/Riyadh')::date = p_day), '[]');
end $$;

-- ================= print templates for commercial documents =================
-- per document: language (a tax invoice and its notes keep Arabic), optional columns, extra blocks, the company's own header and footer
create or replace function public.doc_tpl_set(p_company uuid, p_kind text, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.sales_settings := public.sales_cfg(p_company); t jsonb := coalesce(p, '{}'); o jsonb;
begin
  if not (public.has_role(p_company, array['owner','admin','finance']) or (public.fin_can(p_company, 'sales') and public.fin_can(p_company, 'settings'))) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_kind not in ('quote','order','dn','invoice','credit','receipt') then raise exception 'نوع المستند غير صحيح'; end if;
  if t->>'lang' is not null and t->>'lang' not in ('both','ar','en') then raise exception 'اللغة غير صحيحة'; end if;
  if p_kind in ('invoice','credit') and t->>'lang' = 'en' then raise exception 'الفاتورة الضريبية وإشعاراتها تبقى بالعربية (مع الإنجليزية أو دونها)'; end if;
  o := jsonb_strip_nulls(jsonb_build_object('lang', t->>'lang',
    'cols', (select jsonb_object_agg(k, (t->'cols'->>k)::boolean) from jsonb_object_keys(coalesce(t->'cols', '{}')) k where k in ('code','unit','disc','desc')),
    'show', (select jsonb_object_agg(k, (t->'show'->>k)::boolean) from jsonb_object_keys(coalesce(t->'show', '{}')) k where k in ('sign','stamp','bank','rep','terms','note','qrnote')),
    'title_ar', nullif(left(btrim(coalesce(t->>'title_ar', '')), 60), ''), 'title_en', nullif(left(btrim(coalesce(t->>'title_en', '')), 60), ''),
    'header', nullif(left(btrim(coalesce(t->>'header', '')), 600), ''), 'footer', nullif(left(btrim(coalesce(t->>'footer', '')), 600), ''),
    'color', case when t->>'color' ~ '^#[0-9A-Fa-f]{6}$' then t->>'color' end));
  s.doc_tpl := jsonb_set(coalesce(s.doc_tpl, '{}'), array[p_kind], o);
  s.updated_by := (select auth.uid()); s.updated_at := now();
  insert into public.sales_settings select s.* on conflict (company_id) do update set doc_tpl = excluded.doc_tpl, updated_by = excluded.updated_by, updated_at = excluded.updated_at;
  return o;
end $$;

-- ================= 11. intercompany: the sister receives the invoice and makes its supplier bill from it =================
-- two companies are two legal entities: the receiver's purchasing approves before its bill is posted (one click, its own items or
-- accounts, the seller's prices and VAT). A void of the source leaves the receiver a note to reverse by hand.
create table public.ic_docs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,        -- the receiver
  src_company uuid not null references public.companies(id) on delete cascade,
  src_invoice uuid not null unique references public.sales_invoices(id) on delete cascade,
  src_no text not null, src_date date not null, subtotal numeric(14,2) not null default 0, vat numeric(14,2) not null default 0, total numeric(14,2) not null default 0,
  status text not null default 'pending' check (status in ('pending','billed','rejected','void')), src_void boolean not null default false,
  bill_id uuid references public.purchase_bills(id) on delete set null, reason text, decided_by uuid, decided_at timestamptz, created_at timestamptz not null default now()
);
create index ic_docs_company on public.ic_docs(company_id, status);
create index ic_docs_src on public.ic_docs(src_company);
create index ic_docs_bill on public.ic_docs(bill_id);
alter table public.ic_docs enable row level security;
create policy ic_docs_read on public.ic_docs for select using (company_id in (select public.perm_cos('purch')) or src_company in (select public.perm_cos('sales')));
grant select on public.ic_docs to authenticated;

create or replace function public.ic_doc_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare sis uuid;
begin
  if new.status = 'void' and old.status = 'posted' then
    update public.ic_docs set status = case when status = 'pending' then 'void' else status end, src_void = true where src_invoice = new.id;
    return null;
  end if;
  if new.status <> 'posted' or new.is_opening or new.total <= 0 then return null; end if;
  select p.group_company_id into sis from public.parties p join public.companies a on a.id = new.company_id join public.companies b on b.id = p.group_company_id
   where p.id = new.party_id and a.group_id is not null and a.group_id = b.group_id and b.id <> a.id;
  if sis is null or not (public.sales_cfg(sis)).ic_inbox then return null; end if;
  insert into public.ic_docs(company_id, src_company, src_invoice, src_no, src_date, subtotal, vat, total)
  values (sis, new.company_id, new.id, new.no, new.date, new.subtotal, new.vat, new.total)
  on conflict (src_invoice) do update set subtotal = excluded.subtotal, vat = excluded.vat, total = excluded.total where ic_docs.status = 'pending';
  return null;
end $$;
revoke all on function public.ic_doc_trg() from public, anon, authenticated;
create trigger sales_invoices_ic after insert or update of status, total on public.sales_invoices for each row execute function public.ic_doc_trg();

-- what the receiver sees of the seller's invoice: its own invoice only, with each line and the receiver's item of the same code
create or replace function public.ic_view(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d public.ic_docs;
begin
  select * into d from public.ic_docs where id = p_id;
  if not found or not public.fin_can(d.company_id, 'purch') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return to_jsonb(d) || jsonb_build_object('seller', (select name from public.companies where id = d.src_company),
    'supplier', (select jsonb_build_object('id', id, 'name', name) from public.parties where company_id = d.company_id and kind = 'supplier' and group_company_id = d.src_company and active is not false order by created_at limit 1),
    'lines', (select jsonb_agg(jsonb_build_object('line', l.id, 'code', i.code, 'name', i.name, 'type', i.type, 'qty', l.qty, 'price', l.unit_price, 'rate', l.vat_rate, 'amount', l.amount, 'vat', l.vat,
       'match', (select mi.id from public.items mi where mi.company_id = d.company_id and mi.code = i.code and mi.active is not false limit 1)) order by l.id)
      from public.sales_invoice_lines l left join public.items i on i.id = l.item_id where l.invoice_id = d.src_invoice));
end $$;

create or replace function public.ic_bill_make(p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare d public.ic_docs; sup uuid; ls jsonb := '[]'; l record; m jsonb; bid uuid;
begin
  select * into d from public.ic_docs where id = p_id for update;
  if not found then raise exception 'المستند غير موجود'; end if;
  perform public.require_fin(d.company_id, 'purch');
  if d.status <> 'pending' then raise exception 'قُرر هذا المستند من قبل'; end if;
  select id into sup from public.parties where company_id = d.company_id and kind = 'supplier' and group_company_id = d.src_company and active is not false order by created_at limit 1;
  if sup is null then raise exception 'عرّف المنشأة البائعة موردا مرتبطا بها (شركات المجموعة) أولا'; end if;
  for l in select sl.id, sl.qty, sl.unit_price, sl.vat_rate, si.code from public.sales_invoice_lines sl left join public.items si on si.id = sl.item_id where sl.invoice_id = d.src_invoice order by sl.id loop
    m := coalesce(p->'map'->(l.id::text), '{}');
    if nullif(m->>'item', '') is not null then
      if not exists(select 1 from public.items where id = (m->>'item')::uuid and company_id = d.company_id) then raise exception 'صنف غير موجود'; end if;
      ls := ls || jsonb_build_object('item', m->>'item', 'qty', l.qty, 'price', l.unit_price, 'vat', l.vat_rate);
    elsif nullif(m->>'account', '') is not null then
      ls := ls || jsonb_build_object('account', m->>'account', 'qty', l.qty, 'price', l.unit_price, 'vat', l.vat_rate);
    else
      select jsonb_build_object('item', mi.id, 'qty', l.qty, 'price', l.unit_price, 'vat', l.vat_rate) into m from public.items mi where mi.company_id = d.company_id and mi.code = l.code and mi.active is not false limit 1;
      if m is null then raise exception 'اختر صنفا أو حساب مصروف لكل بند (البند %)', coalesce(l.code, l.id::text); end if;
      ls := ls || m;
    end if;
  end loop;
  bid := public.post_purchase_bill_wh(d.company_id, jsonb_build_object('party', sup, 'date', greatest(d.src_date, coalesce(nullif(p->>'date', '')::date, d.src_date)), 'ref', d.src_no,
           'note', 'فاتورة من شركة المجموعة ' || d.src_no, 'warehouse', p->>'warehouse', 'lines', ls));
  update public.ic_docs set status = 'billed', bill_id = bid, decided_by = (select auth.uid()), decided_at = now() where id = p_id;
  return bid;
end $$;

create or replace function public.ic_reject(p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare d public.ic_docs;
begin
  select * into d from public.ic_docs where id = p_id for update;
  if not found then raise exception 'المستند غير موجود'; end if;
  perform public.require_fin(d.company_id, 'purch');
  if d.status <> 'pending' then raise exception 'قُرر هذا المستند من قبل'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  update public.ic_docs set status = 'rejected', reason = btrim(p_reason), decided_by = (select auth.uid()), decided_at = now() where id = p_id;
end $$;

-- ================= 12. a salesperson limited to his own customers (company setting) =================
-- limited = an employee or department manager with the «sales» permission, not named among the sales managers who see everything
create or replace function public.rep_own_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select s.company_id from public.sales_settings s join public.members m on m.company_id = s.company_id and m.user_id = (select auth.uid())
   where s.rep_own and m.role in ('employee','manager') and not ((select auth.uid()) = any(s.rep_managers)) $$;
revoke all on function public.rep_own_cos() from public, anon;
grant execute on function public.rep_own_cos() to authenticated;
create policy rep_own on public.parties as restrictive for select using (kind <> 'customer' or company_id not in (select public.rep_own_cos()) or coalesce(sales_rep_id in (select public.my_emp_ids()), false));
create policy rep_own on public.sales_orders as restrictive for select using (company_id not in (select public.rep_own_cos()) or coalesce(sales_rep_id in (select public.my_emp_ids()), false));
create policy rep_own on public.sales_invoices as restrictive for select using (company_id not in (select public.rep_own_cos()) or coalesce(sales_rep_id in (select public.my_emp_ids()), false));
create policy rep_own on public.crm_leads as restrictive for select using (company_id not in (select public.rep_own_cos()) or owner_id = (select auth.uid())
  or party_id in (select p.id from public.parties p where p.sales_rep_id in (select public.my_emp_ids())));
create policy rep_own on public.customer_assets as restrictive for select using (company_id not in (select public.rep_own_cos()) or party_id in (select p.id from public.parties p where p.sales_rep_id in (select public.my_emp_ids())));
-- a customer a limited salesperson creates is his
create or replace function public.parties_rep_own() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.kind = 'customer' and new.sales_rep_id is null and new.company_id in (select public.rep_own_cos()) then new.sales_rep_id := public.my_employee(new.company_id); end if;
  return new;
end $$;
revoke all on function public.parties_rep_own() from public, anon, authenticated;
create trigger parties_rep_own before insert on public.parties for each row execute function public.parties_rep_own();

-- ================= guards, trails and grants =================
create index sales_blanket_lines_co on public.sales_blanket_lines(company_id);
create index sales_blanket_lines_item on public.sales_blanket_lines(item_id);
create index sales_blankets_branch on public.sales_blankets(branch_id);
create index crm_pipelines_co on public.crm_pipelines(company_id);
create index crm_pipeline_stages_co on public.crm_pipeline_stages(company_id);
create index pos_returns_co on public.pos_returns(company_id);
create index lead_forms_co on public.lead_forms(company_id);
create index customer_assets_co on public.customer_assets(company_id);

do $g$
declare t text;
begin
  foreach t in array array['sales_settings','credit_overrides','sales_blankets','sales_blanket_lines','crm_pipelines','crm_pipeline_stages','sales_goals','pos_returns','pos_sup_log','lead_forms','customer_assets','ic_docs'] loop
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
    execute format('create trigger audit_%s after insert or update or delete on public.%I for each row execute function public.audit_trigger()', t, t);
  end loop;
end $g$;

revoke all on public.sales_settings, public.credit_overrides, public.sales_blankets, public.sales_blanket_lines, public.crm_pipelines, public.crm_pipeline_stages, public.sales_goals,
  public.pos_sup_log, public.pos_returns, public.lead_forms, public.customer_assets, public.ic_docs from anon, authenticated;
grant select on public.sales_settings, public.credit_overrides, public.sales_blankets, public.sales_blanket_lines, public.crm_pipelines, public.crm_pipeline_stages, public.sales_goals,
  public.pos_sup_log, public.pos_returns, public.lead_forms, public.customer_assets, public.ic_docs to authenticated;
revoke all on public.pos_sup_pins, public.lead_form_hits from anon, authenticated;
create trigger a0_ro_guard before insert or update or delete on public.pos_sup_pins for each row execute function public.ro_guard();

do $g$
declare f text;
begin
  foreach f in array array['public.sales_settings_set(uuid, jsonb)', 'public.credit_status(uuid, uuid)', 'public.credit_approve(uuid, uuid, numeric, text, date)', 'public.blanket_left(uuid)',
    'public.blanket_save(uuid, jsonb)', 'public.blanket_release(uuid, jsonb)', 'public.blanket_close(uuid, text)', 'public.crm_pipeline_save(uuid, jsonb)', 'public.crm_page(uuid, uuid, text, text, int, int)',
    'public.crm_board(uuid, uuid)', 'public.crm_import(uuid, jsonb, text, uuid)', 'public.crm_dupes(uuid)', 'public.crm_merge(uuid, uuid)', 'public.so_page(uuid, text, text, text, int, int)',
    'public.tickets_page(uuid, text, uuid, text, int, int)', 'public.sales_goal_set(uuid, jsonb)', 'public.sales_goals_progress(uuid, text, date)', 'public.pos_sup_pin_set(uuid, text)',
    'public.pos_return(uuid, uuid, uuid, jsonb, text, text, text, boolean)', 'public.pos_receipt_find(uuid, text)', 'public.pos_drawer_open(uuid, uuid, text, text)', 'public.pos_order_cancel_sup(uuid, text, text)',
    'public.branch_sales_compare(uuid, date, date)', 'public.sales_margin(uuid, date, date, text)', 'public.shop_order_delivered(uuid, date)', 'public.lead_form_save(uuid, jsonb)',
    'public.cust_asset_save(uuid, jsonb)', 'public.cust_asset_sync(uuid, uuid)', 'public.ticket_asset_set(uuid, uuid)', 'public.field_job_checkin(uuid, numeric, numeric)',
    'public.field_job_place(uuid, uuid, uuid)', 'public.field_map(uuid, date)', 'public.doc_tpl_set(uuid, text, jsonb)', 'public.ic_view(uuid)', 'public.ic_bill_make(uuid, jsonb)', 'public.ic_reject(uuid, text)'] loop
    execute 'revoke all on function ' || f || ' from public, anon';
    execute 'grant execute on function ' || f || ' to authenticated';
  end loop;
end $g$;
revoke all on function public.lead_form_view(text), public.lead_form_submit(text, jsonb) from public;
grant execute on function public.lead_form_view(text), public.lead_form_submit(text, jsonb) to anon, authenticated;
revoke all on function public.credit_gate(uuid, uuid, uuid), public.early_disc_note(uuid, uuid, numeric, numeric, date), public.pos_sup_check(uuid, text, text, uuid, uuid, text),
  public.pos_is_sup(uuid, uuid), public.sales_cfg(uuid), public.price_dec(uuid), public.so_fill_lines(uuid, uuid, jsonb) from public, anon, authenticated;
drop function public.b5_patch(regprocedure, text[]);
