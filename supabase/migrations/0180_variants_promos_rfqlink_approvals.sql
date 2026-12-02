-- 0180 — sales, stock and purchasing gaps (all-in-one roadmap, batch 2). Units of measure already exist (0053 item_units).
--  1. Item variants: an item template (e.g. a shirt) with attributes (size, colour); each combination is an ordinary item with its
--     own code, barcode, price and stock (items.template_id / attrs), so invoices, POS, stock and reports work unchanged.
--  2. POS promotions: automatic % off by item or category for a period, and coupons (code, %, minimum, number of uses).
--     pos_sale checks the cashier's discount limit ON TOP of the promotion, and records each coupon use.
--  3. Supplier answers a request for quotation by a private link (rfq_invites → anon rfq_portal_view / rfq_portal_answer),
--     the quote lands in the existing comparison (rfq_quotes) exactly as if purchasing had typed it.
--  4. Approval by amount: purchase orders above companies.po_approve_above and supplier bills above bill_approve_above wait for
--     owner/admin/finance (never the person who made them, unless the owner); a waiting or rejected order cannot be received or
--     billed, and a waiting or rejected bill cannot be paid.

-- ================= 1. variants =================
create table if not exists public.item_templates (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  code text not null check (code ~ '^[0-9A-Za-z_.-]{1,20}$'),
  name text not null check (length(btrim(name)) between 2 and 120),
  name_en text,
  attrs jsonb not null default '[]',   -- [{name, name_en, values: [..]}] at most 3 attributes, 30 values each
  created_at timestamptz not null default now(),
  unique (company_id, code)
);
create index if not exists item_templates_company_id_fk on public.item_templates(company_id);
alter table public.items add column if not exists template_id uuid references public.item_templates(id) on delete set null;
alter table public.items add column if not exists attrs jsonb;
create index if not exists items_template_id_fk on public.items(template_id);
alter table public.item_templates enable row level security;
drop policy if exists it_read on public.item_templates;
create policy it_read on public.item_templates for select using (public.fin_can(company_id, 'stock') or public.fin_can(company_id, 'sales') or public.fin_can(company_id, 'purch') or public.fin_can(company_id, 'items'));
grant select on public.item_templates to authenticated;

-- creates (or reuses) the template and an item per new combination. p_doc: {code, name, name_en, type, unit, sale_price, purchase_price,
-- vat_rate, category, attrs:[{name,name_en,values}], combos:[{values:[..], barcode, sale_price}]} (combos default = every combination)
create or replace function public.variants_generate(p_company uuid, p_doc jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare tid uuid; a jsonb; n int := 0; made int := 0; combos jsonb; c jsonb; vals jsonb; nm text; nm_en text; v_code text; k int; i int; att jsonb := '{}'; ex uuid;
begin
  perform public.require_fin(p_company, 'items');
  a := coalesce(p_doc->'attrs', '[]');
  if jsonb_array_length(a) = 0 or jsonb_array_length(a) > 3 then raise exception 'اختر من خاصية إلى ثلاث (مثل المقاس واللون)'; end if;
  for i in 0 .. jsonb_array_length(a) - 1 loop
    if length(btrim(coalesce(a->i->>'name', ''))) < 1 or jsonb_array_length(coalesce(a->i->'values', '[]')) = 0 or jsonb_array_length(a->i->'values') > 30 then
      raise exception 'لكل خاصية اسم وقيم (حتى 30 قيمة)'; end if;
  end loop;
  insert into public.item_templates(company_id, code, name, name_en, attrs)
  values (p_company, upper(btrim(p_doc->>'code')), btrim(p_doc->>'name'), nullif(btrim(coalesce(p_doc->>'name_en', '')), ''), a)
  on conflict (company_id, code) do update set name = excluded.name, name_en = excluded.name_en, attrs = excluded.attrs
  returning id into tid;
  -- every combination when none is given
  combos := p_doc->'combos';
  if combos is null or jsonb_array_length(combos) = 0 then
    combos := '[{"values": []}]';
    for i in 0 .. jsonb_array_length(a) - 1 loop
      select coalesce(jsonb_agg(jsonb_build_object('values', (cb->'values') || jsonb_build_array(v))), '[]') into combos
        from jsonb_array_elements(combos) cb cross join jsonb_array_elements(a->i->'values') v;
    end loop;
  end if;
  if jsonb_array_length(combos) > 300 then raise exception 'المتغيرات أكثر من 300 — قلّل القيم'; end if;
  k := coalesce((select count(*) from public.items where template_id = tid), 0);
  for c in select * from jsonb_array_elements(combos) loop
    vals := c->'values';
    if jsonb_array_length(vals) <> jsonb_array_length(a) then raise exception 'كل متغير يأخذ قيمة لكل خاصية'; end if;
    att := '{}';
    for i in 0 .. jsonb_array_length(a) - 1 loop att := att || jsonb_build_object(a->i->>'name', vals->>i); end loop;
    select id into ex from public.items where template_id = tid and attrs = att;
    n := n + 1;
    if ex is not null then continue; end if;
    k := k + 1;
    v_code := left(upper(btrim(p_doc->>'code')), 16) || '-' || lpad(k::text, 3, '0');
    while exists(select 1 from public.items where company_id = p_company and items.code = v_code) loop k := k + 1; v_code := left(upper(btrim(p_doc->>'code')), 16) || '-' || lpad(k::text, 3, '0'); end loop;
    select btrim(p_doc->>'name') || ' — ' || string_agg(v, ' / ' order by o) into nm from jsonb_array_elements_text(vals) with ordinality t(v, o);
    nm_en := case when nullif(btrim(coalesce(p_doc->>'name_en', '')), '') is null then null else btrim(p_doc->>'name_en') || ' — ' || (select string_agg(v, ' / ' order by o) from jsonb_array_elements_text(vals) with ordinality t(v, o)) end;
    insert into public.items(company_id, code, name, name_en, type, unit, sale_price, purchase_price, vat_rate, category, barcode, template_id, attrs)
    values (p_company, v_code, left(nm, 200), nm_en, coalesce(nullif(p_doc->>'type', ''), 'stock'), nullif(btrim(coalesce(p_doc->>'unit', '')), ''),
      coalesce(nullif(c->>'sale_price', '')::numeric, nullif(p_doc->>'sale_price', '')::numeric, 0), nullif(p_doc->>'purchase_price', '')::numeric,
      coalesce(nullif(p_doc->>'vat_rate', '')::numeric, 15), nullif(btrim(coalesce(p_doc->>'category', '')), ''), nullif(btrim(coalesce(c->>'barcode', '')), ''), tid, att);
    made := made + 1;
  end loop;
  return jsonb_build_object('template', tid, 'variants', n, 'created', made);
end $$;

-- ================= 2. POS promotions and coupons =================
create table if not exists public.pos_promos (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 80),
  kind text not null check (kind in ('auto','coupon')),
  code text,
  pct numeric(5,2) not null check (pct > 0 and pct <= 100),
  item_ids uuid[],              -- null = every item
  category text,                -- null = every category
  starts date, ends date,
  min_total numeric(12,2) not null default 0 check (min_total >= 0),
  max_uses int check (max_uses is null or max_uses > 0),
  active boolean not null default true,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  check (kind = 'auto' or code ~ '^[0-9A-Z_-]{3,20}$'),
  check (ends is null or starts is null or ends >= starts)
);
create unique index if not exists pos_promos_code_uq on public.pos_promos(company_id, code) where kind = 'coupon';
create index if not exists pos_promos_company_id_fk on public.pos_promos(company_id);
create table if not exists public.pos_promo_uses (
  promo_id uuid not null references public.pos_promos(id) on delete cascade,
  invoice_id uuid not null references public.sales_invoices(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (promo_id, invoice_id)
);
create index if not exists pos_promo_uses_invoice_id_fk on public.pos_promo_uses(invoice_id);
create index if not exists pos_promo_uses_company_id_fk on public.pos_promo_uses(company_id);
alter table public.pos_promos enable row level security;
alter table public.pos_promo_uses enable row level security;
drop policy if exists pp_read on public.pos_promos;
create policy pp_read on public.pos_promos for select using (public.has_role(company_id, array['owner','admin','finance']));
drop policy if exists pp_write on public.pos_promos;
create policy pp_write on public.pos_promos for all using (public.has_role(company_id, array['owner','admin','finance'])) with check (public.has_role(company_id, array['owner','admin','finance']));
drop policy if exists ppu_read on public.pos_promo_uses;
create policy ppu_read on public.pos_promo_uses for select using (public.has_role(company_id, array['owner','admin','finance']));
grant select, insert, update, delete on public.pos_promos to authenticated;
grant select on public.pos_promo_uses to authenticated;

create or replace function public.pos_promo_live(p public.pos_promos) returns boolean language sql stable set search_path = public as $$
  select p.active and (p.starts is null or p.starts <= public.riyadh_today()) and (p.ends is null or p.ends >= public.riyadh_today())
    and (p.max_uses is null or (select count(*) from public.pos_promo_uses u where u.promo_id = p.id) < p.max_uses)
$$;
create or replace function public.pos_promo_fits(p public.pos_promos, p_item uuid, p_cat text) returns boolean language sql immutable as $$
  select (p.item_ids is null or p_item = any(p.item_ids)) and (p.category is null or p.category = p_cat)
$$;
-- the cashier's screen: running automatic promotions (no coupon codes)
create or replace function public.pos_promos_active(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'sales');
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'pct', pct, 'items', item_ids, 'category', category, 'ends', ends))
    from public.pos_promos p where company_id = p_company and kind = 'auto' and public.pos_promo_live(p)), '[]');
end $$;
-- a coupon typed at the till: its % and scope, or the reason it does not apply
create or replace function public.pos_coupon_check(p_company uuid, p_code text, p_total numeric) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p public.pos_promos;
begin
  perform public.require_fin(p_company, 'sales');
  select * into p from public.pos_promos where company_id = p_company and kind = 'coupon' and code = upper(btrim(coalesce(p_code, '')));
  if not found or not public.pos_promo_live(p) then raise exception 'الكوبون غير صالح أو منتهي'; end if;
  if coalesce(p_total, 0) < p.min_total then raise exception 'الكوبون لمشتريات من % فأكثر', p.min_total; end if;
  return jsonb_build_object('id', p.id, 'name', p.name, 'pct', p.pct, 'items', p.item_ids, 'category', p.category);
end $$;

-- pos_sale (0144) with promotions: the cashier's limit applies to the discount beyond the promotion; a coupon is recorded once used
create or replace function public.pos_sale(p_company uuid, p_shift uuid, p_doc jsonb, p_cash numeric, p_card numeric, p_cheque jsonb default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.pos_shifts; l jsonb; it public.items; lim numeric; disc numeric := 0; pr numeric; q numeric; iid uuid; tot numeric;
  ca numeric := round(coalesce(p_cash, 0), 2); cd numeric := round(coalesce(p_card, 0), 2); pty uuid := nullif(p_doc->>'party', '')::uuid;
  cq numeric := round(coalesce((p_cheque->>'amount')::numeric, 0), 2); cp public.pos_promos; has_cp boolean := false; listed numeric := 0; pp numeric; mgr boolean;
begin
  perform public.require_fin(p_company, 'sales');
  select * into s from public.pos_shifts where id = p_shift and company_id = p_company;
  if not found or s.status <> 'open' or s.opened_by <> auth.uid() then raise exception 'افتح ورديتك أولا'; end if;
  if ca < 0 or cd < 0 or cq < 0 then raise exception 'المبلغ لا يكون سالبا'; end if;
  if cq > 0 and exists(select 1 from public.parties where id = pty and name = 'عميل نقدي') then raise exception 'الدفع بشيك لعميل مسجّل — اختر العميل'; end if;
  select pos_max_disc into lim from public.companies where id = p_company;
  mgr := public.has_role(p_company, array['owner','admin','finance']);
  if nullif(btrim(coalesce(p_doc->>'coupon', '')), '') is not null then
    select * into cp from public.pos_promos where company_id = p_company and kind = 'coupon' and code = upper(btrim(p_doc->>'coupon')) for update;
    if not found or not public.pos_promo_live(cp) then raise exception 'الكوبون غير صالح أو منتهي'; end if;
    has_cp := true;
  end if;
  for l in select x from jsonb_array_elements(coalesce(p_doc->'lines', '[]')) x loop
    select * into it from public.items where id = nullif(l->>'item', '')::uuid and company_id = p_company;
    if found then listed := listed + round(coalesce((l->>'qty')::numeric, 0) * it.sale_price, 2); end if;
  end loop;
  if has_cp and listed < cp.min_total then raise exception 'الكوبون لمشتريات من % فأكثر', cp.min_total; end if;
  for l in select x from jsonb_array_elements(coalesce(p_doc->'lines', '[]')) x loop
    select * into it from public.items where id = nullif(l->>'item', '')::uuid and company_id = p_company;
    if not found then raise exception 'صنف غير موجود'; end if;
    pr := round((l->>'price')::numeric, 2); q := (l->>'qty')::numeric;
    if pr is null or q is null or q <= 0 or pr < 0 then raise exception 'تحقق من الكمية والسعر'; end if;
    if it.sale_price > 0 and pr < it.sale_price then
      select coalesce(max(p.pct), 0) into pp from public.pos_promos p where p.company_id = p_company and p.kind = 'auto' and public.pos_promo_live(p) and public.pos_promo_fits(p, it.id, it.category);
      if has_cp and public.pos_promo_fits(cp, it.id, it.category) then pp := greatest(pp, cp.pct); end if;
      if (1 - pr / it.sale_price) * 100 > pp + lim + 0.005 and not mgr then
        raise exception 'الخصم على «%» أكبر من الحد المسموح (%)', it.name, (pp + lim) || '%'; end if;
      disc := disc + round(q * (it.sale_price - pr), 2);
    end if;
  end loop;
  perform set_config('waad.pos_shift', p_shift::text, true); perform set_config('waad.pos_disc', disc::text, true);
  iid := public.post_sales_invoice_sn(p_company, jsonb_build_object('party', pty, 'date', current_date, 'due', current_date, 'lines', p_doc->'lines'));
  perform set_config('waad.pos_shift', '', true); perform set_config('waad.pos_disc', '', true);
  if has_cp then insert into public.pos_promo_uses(promo_id, invoice_id, company_id) values (cp.id, iid, p_company); end if;
  select total into tot from public.sales_invoices where id = iid;
  if ca + cd + cq > tot + 0.005 then raise exception 'المدفوع أكبر من الإجمالي'; end if;
  if cq > 0 then perform public.cheque_save(p_company, jsonb_build_object('direction', 'in', 'party', pty, 'invoice', iid, 'amount', cq, 'issue_date', current_date,
    'due_date', coalesce(nullif(p_cheque->>'due_date', ''), current_date::text), 'cheque_no', p_cheque->>'cheque_no', 'bank', p_cheque->>'bank', 'note', 'نقطة البيع')); end if;
  if cd > 0 then perform public.record_payment(p_company, jsonb_build_object('direction', 'in', 'party', pty, 'invoice', iid, 'amount', cd, 'date', current_date, 'account', '1120')); end if;
  if ca > 0 then perform public.record_payment(p_company, jsonb_build_object('direction', 'in', 'party', pty, 'invoice', iid, 'amount', ca, 'date', current_date, 'account', '1110')); end if;
  return iid;
end $$;

-- ================= 3. RFQ answered by the supplier through a private link =================
create table if not exists public.rfq_invites (
  id uuid primary key default gen_random_uuid(),
  rfq_id uuid not null references public.rfqs(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  party_id uuid not null references public.parties(id) on delete cascade,
  token text not null unique default encode(gen_random_bytes(32), 'hex'),
  created_at timestamptz not null default now(),
  viewed_at timestamptz, answered_at timestamptz,
  unique (rfq_id, party_id)
);
create index if not exists rfq_invites_company_id_fk on public.rfq_invites(company_id);
create index if not exists rfq_invites_party_id_fk on public.rfq_invites(party_id);
alter table public.rfq_invites enable row level security;
drop policy if exists ri_read on public.rfq_invites;
create policy ri_read on public.rfq_invites for select using (public.fin_can(company_id, 'purch'));
revoke all on public.rfq_invites from anon, authenticated;
grant select (id, rfq_id, company_id, party_id, created_at, viewed_at, answered_at) on public.rfq_invites to authenticated;   -- never the token

create or replace function public.rfq_invite(p_rfq uuid, p_party uuid) returns text
language plpgsql security definer set search_path = public as $$
declare r public.rfqs; t text;
begin
  select * into r from public.rfqs where id = p_rfq;
  if not found then raise exception 'الطلب غير موجود'; end if;
  perform public.require_fin(r.company_id, 'purch');
  if r.status <> 'open' then raise exception 'الطلب ليس مفتوحاً'; end if;
  if not exists(select 1 from public.parties where id = p_party and company_id = r.company_id and kind = 'supplier' and active) then raise exception 'اختر المورد'; end if;
  insert into public.rfq_invites(rfq_id, company_id, party_id) values (p_rfq, r.company_id, p_party) on conflict (rfq_id, party_id) do nothing;
  select token into t from public.rfq_invites where rfq_id = p_rfq and party_id = p_party;
  return t;
end $$;

-- what the supplier sees (no other supplier's name or price, no company data beyond its name)
create or replace function public.rfq_portal_view(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v public.rfq_invites; r public.rfqs; c public.companies; q public.rfq_quotes;
begin
  if p_token !~ '^[0-9a-f]{64}$' then raise exception 'الرابط غير صالح'; end if;
  select * into v from public.rfq_invites where token = p_token;
  if not found then raise exception 'الرابط غير صالح'; end if;
  select * into r from public.rfqs where id = v.rfq_id;
  select * into c from public.companies where id = v.company_id;
  update public.rfq_invites set viewed_at = coalesce(viewed_at, now()) where id = v.id;
  select * into q from public.rfq_quotes where rfq_id = r.id and party_id = v.party_id;
  return jsonb_build_object('company', c.name, 'company_en', c.name_en, 'logo', c.logo, 'no', r.no, 'title', r.title, 'date', r.date, 'reply_by', r.reply_by, 'note', r.note,
    'open', r.status = 'open' and (r.reply_by is null or r.reply_by >= public.riyadh_today()), 'status', r.status,
    'supplier', (select name from public.parties where id = v.party_id), 'answered_at', v.answered_at,
    'lines', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'desc', coalesce(i.name, l.description, ''), 'code', i.code, 'unit', i.unit, 'qty', l.qty,
        'price', ql.unit_price, 'vat', ql.vat_rate) order by l.id), '[]')
      from public.rfq_lines l left join public.items i on i.id = l.item_id left join public.rfq_quote_lines ql on ql.line_id = l.id and ql.quote_id = q.id where l.rfq_id = r.id),
    'quote', case when q.id is null then null else jsonb_build_object('delivery_days', q.delivery_days, 'valid_until', q.valid_until, 'terms', q.terms, 'note', q.note, 'total', q.total) end);
end $$;

create or replace function public.rfq_portal_answer(p_token text, p_doc jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v public.rfq_invites; r public.rfqs; qid uuid; l public.rfq_lines; pr jsonb; sub numeric := 0; vt numeric := 0; a numeric; vr numeric; p numeric;
begin
  if p_token !~ '^[0-9a-f]{64}$' then raise exception 'الرابط غير صالح'; end if;
  select * into v from public.rfq_invites where token = p_token for update;
  if not found then raise exception 'الرابط غير صالح'; end if;
  select * into r from public.rfqs where id = v.rfq_id for update;
  if r.status <> 'open' or (r.reply_by is not null and r.reply_by < public.riyadh_today()) then raise exception 'انتهى موعد الرد على هذا الطلب'; end if;
  if nullif(p_doc->>'delivery_days', '') is not null and (p_doc->>'delivery_days')::int not between 0 and 365 then raise exception 'مدة التوريد بالأيام من 0 إلى 365'; end if;
  insert into public.rfq_quotes(rfq_id, party_id, received_on, valid_until, delivery_days, terms, note)
  values (r.id, v.party_id, public.riyadh_today(), nullif(p_doc->>'valid_until', '')::date, nullif(p_doc->>'delivery_days', '')::int,
          left(nullif(btrim(p_doc->>'terms'), ''), 1000), left(nullif(btrim(p_doc->>'note'), ''), 1000))
  on conflict (rfq_id, party_id) do update set received_on = excluded.received_on, valid_until = excluded.valid_until, delivery_days = excluded.delivery_days,
    terms = excluded.terms, note = excluded.note
  returning id into qid;
  delete from public.rfq_quote_lines where quote_id = qid;
  for l in select * from public.rfq_lines where rfq_id = r.id loop
    select x into pr from jsonb_array_elements(coalesce(p_doc->'prices', '[]')) x where x->>'line' = l.id::text;
    if pr is null or nullif(pr->>'price', '') is null then raise exception 'أدخل سعر كل بند'; end if;
    p := round((pr->>'price')::numeric, 2); vr := coalesce(nullif(pr->>'vat', '')::numeric, 15);
    if p < 0 or p > 100000000 or vr not in (0, 15) then raise exception 'تحقق من الأسعار'; end if;
    insert into public.rfq_quote_lines(quote_id, line_id, unit_price, vat_rate) values (qid, l.id, p, vr);
    a := round(l.qty * p, 2); sub := sub + a; vt := vt + round(a * vr / 100, 2);
  end loop;
  update public.rfq_quotes set subtotal = sub, vat = vt, total = sub + vt where id = qid;
  update public.rfq_invites set answered_at = now() where id = v.id;
  return jsonb_build_object('total', sub + vt);
end $$;

-- ================= 4. approval of purchase orders and bills by amount =================
alter table public.companies add column if not exists po_approve_above numeric(14,2) check (po_approve_above is null or po_approve_above >= 0);
alter table public.companies add column if not exists bill_approve_above numeric(14,2) check (bill_approve_above is null or bill_approve_above >= 0);
alter table public.purchase_orders add column if not exists appr text check (appr in ('pending','approved','rejected')),
  add column if not exists appr_by uuid, add column if not exists appr_at timestamptz, add column if not exists appr_note text;
alter table public.purchase_bills add column if not exists appr text check (appr in ('pending','approved','rejected')),
  add column if not exists appr_by uuid, add column if not exists appr_at timestamptz, add column if not exists appr_note text;

create or replace function public.purchase_appr_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare lim numeric; po public.purchase_orders;
begin
  if tg_op = 'UPDATE' and current_setting('waad.appr', true) = '1' then return new; end if;   -- the decision itself
  if tg_table_name = 'purchase_orders' then select po_approve_above into lim from public.companies where id = new.company_id;
  else
    select bill_approve_above into lim from public.companies where id = new.company_id;
    if coalesce(new.is_opening, false) then lim := null; end if;
    if new.order_id is not null then select * into po from public.purchase_orders where id = new.order_id;
      if po.appr = 'approved' and new.total <= po.total + 0.01 then lim := null; end if; end if;   -- billed within an approved order
  end if;
  if lim is null or new.total <= lim then new.appr := null; new.appr_by := null; new.appr_at := null;
  elsif tg_op = 'INSERT' or new.total > old.total or old.appr is null or old.appr = 'rejected' then
    new.appr := 'pending'; new.appr_by := null; new.appr_at := null;
  end if;
  return new;
end $$;
revoke all on function public.purchase_appr_trg() from public, anon, authenticated;
drop trigger if exists purchase_orders_appr on public.purchase_orders;
create trigger purchase_orders_appr before insert or update of total on public.purchase_orders for each row execute function public.purchase_appr_trg();
drop trigger if exists purchase_bills_appr on public.purchase_bills;
create trigger purchase_bills_appr before insert or update of total on public.purchase_bills for each row execute function public.purchase_appr_trg();

create or replace function public.purchase_appr_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare a text;
begin
  if tg_table_name = 'payments' then
    if new.bill_id is null then return new; end if;
    select appr into a from public.purchase_bills where id = new.bill_id;
    if a = 'pending' then raise exception 'الفاتورة بانتظار الاعتماد — لا تُدفع قبل اعتمادها'; end if;
    if a = 'rejected' then raise exception 'الفاتورة مرفوضة — لا تُدفع'; end if;
  else
    if new.order_id is null then return new; end if;
    select appr into a from public.purchase_orders where id = new.order_id;
    if a = 'pending' then raise exception 'أمر الشراء بانتظار الاعتماد'; end if;
    if a = 'rejected' then raise exception 'أمر الشراء مرفوض'; end if;
  end if;
  return new;
end $$;
revoke all on function public.purchase_appr_guard() from public, anon, authenticated;
drop trigger if exists payments_appr_guard on public.payments;
create trigger payments_appr_guard before insert on public.payments for each row execute function public.purchase_appr_guard();
drop trigger if exists goods_receipts_appr_guard on public.goods_receipts;
create trigger goods_receipts_appr_guard before insert on public.goods_receipts for each row execute function public.purchase_appr_guard();
drop trigger if exists purchase_bills_appr_guard on public.purchase_bills;
create trigger purchase_bills_appr_guard before insert on public.purchase_bills for each row execute function public.purchase_appr_guard();

create or replace function public.purchase_decide(p_kind text, p_id uuid, p_ok boolean, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare cid uuid; mk uuid; st text;
begin
  if p_kind = 'po' then select company_id, created_by, appr into cid, mk, st from public.purchase_orders where id = p_id;
  elsif p_kind = 'bill' then select company_id, created_by, appr into cid, mk, st from public.purchase_bills where id = p_id;
  else raise exception 'نوع غير معروف'; end if;
  if cid is null or not public.has_role(cid, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if mk = auth.uid() and not public.has_role(cid, array['owner']) then raise exception 'لا تعتمد مستندا أنشأته بنفسك'; end if;
  if st is distinct from 'pending' then raise exception 'المستند ليس بانتظار الاعتماد'; end if;
  if not p_ok and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  perform set_config('waad.appr', '1', true);
  if p_kind = 'po' then update public.purchase_orders set appr = case when p_ok then 'approved' else 'rejected' end, appr_by = auth.uid(), appr_at = now(), appr_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id;
  else update public.purchase_bills set appr = case when p_ok then 'approved' else 'rejected' end, appr_by = auth.uid(), appr_at = now(), appr_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id; end if;
  perform set_config('waad.appr', '', true);
end $$;

create or replace function public.purchase_approvals(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin','finance']) then return '[]'; end if;
  return coalesce((select jsonb_agg(x order by x->>'date') from (
    select jsonb_build_object('kind', 'po', 'id', o.id, 'no', o.no, 'date', o.date, 'party', p.name, 'total', o.total, 'mine', o.created_by = auth.uid()) x
      from public.purchase_orders o join public.parties p on p.id = o.party_id where o.company_id = p_company and o.appr = 'pending' and o.status <> 'cancelled' and public.branch_ok(p_company, o.branch_id)
    union all
    select jsonb_build_object('kind', 'bill', 'id', b.id, 'no', b.no, 'date', b.date, 'party', p.name, 'total', b.total, 'mine', b.created_by = auth.uid())
      from public.purchase_bills b join public.parties p on p.id = b.party_id where b.company_id = p_company and b.appr = 'pending' and b.status = 'posted' and public.branch_ok(p_company, b.branch_id)) s), '[]');
end $$;

create or replace function public.purchase_limits_set(p_company uuid, p_po numeric, p_bill numeric) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(p_po, 0) < 0 or coalesce(p_bill, 0) < 0 then raise exception 'قيمة غير صحيحة'; end if;
  update public.companies set po_approve_above = p_po, bill_approve_above = p_bill where id = p_company;
end $$;

revoke all on function public.variants_generate(uuid, jsonb), public.pos_promos_active(uuid), public.pos_coupon_check(uuid, text, numeric),
  public.rfq_invite(uuid, uuid), public.purchase_decide(text, uuid, boolean, text), public.purchase_approvals(uuid), public.purchase_limits_set(uuid, numeric, numeric),
  public.pos_promo_live(public.pos_promos), public.pos_promo_fits(public.pos_promos, uuid, text) from public, anon;
grant execute on function public.variants_generate(uuid, jsonb), public.pos_promos_active(uuid), public.pos_coupon_check(uuid, text, numeric),
  public.rfq_invite(uuid, uuid), public.purchase_decide(text, uuid, boolean, text), public.purchase_approvals(uuid), public.purchase_limits_set(uuid, numeric, numeric) to authenticated;
revoke all on function public.pos_promo_live(public.pos_promos), public.pos_promo_fits(public.pos_promos, uuid, text) from authenticated;
revoke all on function public.rfq_portal_view(text), public.rfq_portal_answer(text, jsonb) from public;
grant execute on function public.rfq_portal_view(text), public.rfq_portal_answer(text, jsonb) to anon, authenticated;
notify pgrst, 'reload schema';
