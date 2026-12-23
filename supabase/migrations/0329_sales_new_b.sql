-- 0329: sales and customer service — the «غير موجودة» list, group B (owner's list 2026-12-21, chunk c08).
-- Nothing here states a law, a tax rule or a rate. The VAT of a rebate follows the rates of the sales it rewards, the way the
-- early-payment note does (0310, «للتحقق» with the company's accountant). Personal-data duties (marketing consent) are the company's:
-- Waad keeps the record and honours a withdrawal; it cites no article. Waad claims no link with Salla, Zid or Shopify: it reads the
-- order files the company downloads from its store and writes the product / stock / price files the company uploads there.
--   1. Cumulative volume discounts (a price cut on later invoices once a customer's purchases in the period pass a tier) and yearly
--      distributor rebates (after the period, a credit note for the tier reached; proposed by sales, approved by someone else).
--   2. Sales territories: cities, a branch, a manager and reps; customers assigned by hand or by their city; sales per territory.
--   3. The till: parking a sale and recalling it (from any till of the cashier, or by a manager), quick buttons by category with a
--      picture, and a customer display in a second browser window (client only, settings here).
--   4. Recipes: a dish is a kit (0187) whose ingredients leave the stock on every sale; its cost, food-cost % and margin, and the
--      ingredients' theoretical use against the counts.
--   5. Online channels (Salla, Zid, Shopify, other): the store's order file becomes «طلبات المتجر الإلكتروني» (accepted into a sales
--      order as before, with the channel's price), and the stock and price file to upload, all rows or only what changed.
--   6. Audience segments by city, territory, purchases, value, recency, item and consent; marketing consent per channel with its
--      history and a private unsubscribe link; events and exhibitions with registration (staff or a public link), check-in by code,
--      and follow-up opportunities.

create or replace function public.c08_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i] in src) = 0 then raise exception '0329: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    src := replace(src, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.c08_patch(regprocedure, text[]) from public, anon, authenticated;

-- ================= 0. settings and shared helpers =================
create table public.salesx_settings (
  company_id uuid primary key references public.companies(id) on delete cascade,
  food_cost_target numeric(5,2) check (food_cost_target is null or food_cost_target between 1 and 95),   -- the restaurant's own target, %
  cd_message text check (length(cd_message) <= 200),                                                       -- the customer display's idle line
  park_hours int not null default 24 check (park_hours between 1 and 168),                                 -- a parked sale older than this is not listed
  updated_by uuid, updated_at timestamptz not null default now()
);
create or replace function public.salesx_cfg(p_company uuid) returns public.salesx_settings
language plpgsql stable security definer set search_path = public as $$
declare s public.salesx_settings;
begin
  select * into s from public.salesx_settings where company_id = p_company;
  if not found then s.company_id := p_company; s.park_hours := 24; end if;
  return s;
end $$;
create or replace function public.salesx_get(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return to_jsonb(public.salesx_cfg(p_company)) - 'updated_by';
end $$;
create or replace function public.salesx_set(p_company uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','finance']), false) then raise exception 'هذا الإعداد للمالك أو الإدارة أو المالية' using errcode = '42501'; end if;
  insert into public.salesx_settings(company_id) values (p_company) on conflict do nothing;
  update public.salesx_settings set
    food_cost_target = case when p ? 'food_cost_target' then nullif(p->>'food_cost_target', '')::numeric else food_cost_target end,
    cd_message = case when p ? 'cd_message' then nullif(btrim(p->>'cd_message'), '') else cd_message end,
    park_hours = coalesce(nullif(p->>'park_hours', '')::int, park_hours), updated_by = (select auth.uid()), updated_at = now()
   where company_id = p_company;
exception when check_violation then raise exception 'قيمة غير صحيحة: نسبة تكلفة الطعام من 1 إلى 95، ورسالة الشاشة حتى 200 حرف، والتعليق حتى 168 ساعة';
end $$;

-- the customers the caller may see (a salesperson limited to his own customers, 0310)
create or replace function public.sx_cust_ids(p_company uuid) returns setof uuid
language sql stable security definer set search_path = public as $$
  select p.id from public.parties p where p.company_id = p_company and p.kind = 'customer'
     and (p_company not in (select public.rep_own_cos()) or coalesce(p.sales_rep_id in (select public.my_emp_ids()), false))
$$;
-- sales or marketing permission
create or replace function public.sx_mkt(p_company uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not (coalesce(public.fin_can(p_company, 'sales'), false) or coalesce(public.fin_can(p_company, 'mkt'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
end $$;
-- a pricing decision: owner, admin or finance
create or replace function public.sx_pricer(p_company uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'sales');
  if not coalesce(public.has_role(p_company, array['owner','admin','finance']), false) then raise exception 'برامج الخصم للمالك أو الإدارة أو المالية' using errcode = '42501'; end if;
end $$;

-- ================= 1. cumulative volume discounts and yearly rebates =================
create table public.rebate_programs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  name text not null check (length(btrim(name)) between 2 and 120),
  kind text not null check (kind in ('volume','rebate')),           -- volume: a lower price on later invoices; rebate: a credit after the period
  basis text not null default 'value' check (basis in ('value','qty')),
  parties uuid[] not null default '{}',                              -- empty = every customer
  items uuid[] not null default '{}', category text check (length(category) <= 80),   -- empty = every item
  starts date not null, ends date not null, check (ends >= starts and ends - starts <= 731),
  tiers jsonb not null,                                              -- [{from, pct}] ascending
  retro boolean not null default true,                               -- the tier reached applies to the whole base (false: each band its own rate)
  status text not null default 'active' check (status in ('active','closed')),
  note text check (length(note) <= 500),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, no)
);
create index rebate_programs_co on public.rebate_programs(company_id, status);
create table public.rebate_settlements (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  program_id uuid not null references public.rebate_programs(id) on delete cascade,
  party_id uuid not null references public.parties(id),
  base numeric(16,3) not null, pct numeric(7,3) not null, amount numeric(14,2) not null check (amount > 0),
  status text not null default 'proposed' check (status in ('proposed','approved','rejected')),
  proposed_by uuid not null default auth.uid(), proposed_at timestamptz not null default now(),
  decided_by uuid, decided_at timestamptz, decision_note text check (length(decision_note) <= 500),
  note_id uuid references public.credit_notes(id)
);
create unique index rebate_settlements_one on public.rebate_settlements(program_id, party_id) where status <> 'rejected';
create index rebate_settlements_co on public.rebate_settlements(company_id, status);
create index rebate_settlements_party on public.rebate_settlements(party_id);
create index rebate_settlements_note on public.rebate_settlements(note_id);

-- pure: the rate and amount of a base on the tiers. retro: the tier reached on the whole base; stepped: each band at its own rate.
create or replace function public.rebate_rate(p_tiers jsonb, p_base numeric, p_retro boolean) returns jsonb
language plpgsql immutable set search_path = public as $$
declare t jsonb; arr jsonb; n int; i int; f numeric; nf numeric; pc numeric; amt numeric := 0; cur numeric := 0; nx jsonb := null; b numeric := greatest(coalesce(p_base, 0), 0);
begin
  select coalesce(jsonb_agg(x order by (x->>'from')::numeric), '[]') into arr from jsonb_array_elements(coalesce(p_tiers, '[]')) x;
  n := jsonb_array_length(arr);
  for i in 0 .. n - 1 loop
    t := arr->i; f := (t->>'from')::numeric; pc := (t->>'pct')::numeric;
    nf := case when i < n - 1 then (arr->(i + 1)->>'from')::numeric end;
    if b >= f then
      cur := pc;
      if not p_retro then amt := amt + (least(b, coalesce(nf, b)) - f) * pc / 100; end if;
    elsif nx is null then nx := jsonb_build_object('from', f, 'pct', pc, 'gap', round(f - b, 3));
    end if;
  end loop;
  if p_retro then amt := b * cur / 100; end if;
  return jsonb_build_object('pct', case when b > 0 then round(case when p_retro then cur else amt / b * 100 end, 3) else 0 end, 'tier_pct', cur, 'amount', round(amt, 2), 'next', nx);
end $$;

create or replace function public.rebate_tiers_ok(p_tiers jsonb) returns jsonb
language plpgsql immutable set search_path = public as $$
declare t jsonb; prev numeric := -1; res jsonb := '[]';
begin
  if jsonb_typeof(p_tiers) <> 'array' or jsonb_array_length(p_tiers) not between 1 and 10 then raise exception 'أضف شريحة واحدة على الأقل وعشرا على الأكثر'; end if;
  for t in select x from jsonb_array_elements(p_tiers) x order by (x->>'from')::numeric loop
    if (t->>'from')::numeric is null or (t->>'from')::numeric < 0 or (t->>'from')::numeric <= prev then raise exception 'بدايات الشرائح أرقام متزايدة لا تتكرر'; end if;
    if coalesce((t->>'pct')::numeric, 0) <= 0 or (t->>'pct')::numeric > 100 then raise exception 'نسبة الشريحة بين 0 و100'; end if;
    prev := (t->>'from')::numeric;
    res := res || jsonb_build_array(jsonb_build_object('from', round((t->>'from')::numeric, 3), 'pct', round((t->>'pct')::numeric, 3)));
  end loop;
  return res;
end $$;

create or replace function public.rebate_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare rid uuid := nullif(p->>'id', '')::uuid; ti jsonb; ps uuid[] := array(select jsonb_array_elements_text(coalesce(p->'parties', '[]'))::uuid);
  its uuid[] := array(select jsonb_array_elements_text(coalesce(p->'items', '[]'))::uuid); o public.rebate_programs;
begin
  perform public.sx_pricer(p_company);
  ti := public.rebate_tiers_ok(p->'tiers');
  if exists(select 1 from unnest(ps) x where not exists(select 1 from public.parties where id = x and company_id = p_company and kind = 'customer')) then raise exception 'عميل غير موجود'; end if;
  if exists(select 1 from unnest(its) x where not exists(select 1 from public.items where id = x and company_id = p_company)) then raise exception 'صنف غير موجود'; end if;
  if coalesce(p->>'basis', 'value') = 'qty' and cardinality(its) = 0 and nullif(btrim(coalesce(p->>'category', '')), '') is null then raise exception 'الأساس بالكمية يحتاج أصنافا أو فئة محددة'; end if;
  if rid is null then
    insert into public.rebate_programs(company_id, no, name, kind, basis, parties, items, category, starts, ends, tiers, retro, note)
    values (p_company, public.next_doc_no(p_company, 'RB'), btrim(p->>'name'), p->>'kind', coalesce(p->>'basis', 'value'), ps, its, nullif(btrim(coalesce(p->>'category', '')), ''),
            (p->>'starts')::date, (p->>'ends')::date, ti, coalesce((p->>'retro')::boolean, true), nullif(btrim(coalesce(p->>'note', '')), '')) returning id into rid;
  else
    select * into o from public.rebate_programs where id = rid and company_id = p_company for update;
    if not found then raise exception 'البرنامج غير موجود'; end if;
    if exists(select 1 from public.rebate_settlements where program_id = rid and status <> 'rejected') then
      -- once a rebate is proposed or paid the rules stay; only the name, the note and the status change
      update public.rebate_programs set name = btrim(coalesce(p->>'name', name)), note = nullif(btrim(coalesce(p->>'note', '')), ''), status = coalesce(p->>'status', status) where id = rid and company_id = p_company;
    else
      update public.rebate_programs set name = btrim(p->>'name'), kind = p->>'kind', basis = coalesce(p->>'basis', 'value'), parties = ps, items = its, category = nullif(btrim(coalesce(p->>'category', '')), ''),
        starts = (p->>'starts')::date, ends = (p->>'ends')::date, tiers = ti, retro = coalesce((p->>'retro')::boolean, true), note = nullif(btrim(coalesce(p->>'note', '')), ''), status = coalesce(p->>'status', status)
       where id = rid and company_id = p_company;
    end if;
  end if;
  return rid;
exception when check_violation or not_null_violation or invalid_text_representation then raise exception 'راجع الاسم والنوع والتاريخين (سنتان على الأكثر)';
end $$;

-- a customer's base in a program: posted invoices (not opening, not advance) less the sales credit notes in the period, on the program's
-- items; the program's own rebate notes are not counted back. Value = before VAT; quantity = in the item's base unit.
create or replace function public.rebate_base(p_prog uuid, p_party uuid, p_upto date default null) returns jsonb
language sql stable security definer set search_path = public as $$
  with g as (select * from public.rebate_programs where id = p_prog),
  inv as (select l.vat_rate, l.amount, l.qty from g, public.sales_invoices s join public.sales_invoice_lines l on l.invoice_id = s.id left join public.items i on i.id = l.item_id
           where s.company_id = g.company_id and s.party_id = p_party and s.status = 'posted' and not s.is_opening and s.doc_type in ('invoice','debit')
             and s.date between g.starts and least(g.ends, coalesce(p_upto, g.ends))
             and (cardinality(g.items) = 0 or l.item_id = any(g.items)) and (g.category is null or i.category = g.category)
             and (g.basis = 'value' or l.item_id is not null)),
  cn as (select l.vat_rate, -l.amount amount, -l.qty qty from g, public.credit_notes n join public.credit_note_lines l on l.note_id = n.id join public.sales_invoices s on s.id = n.doc_id
           left join public.items i on i.id = l.item_id
          where n.company_id = g.company_id and n.kind = 'sales' and s.party_id = p_party and n.date between g.starts and least(g.ends, coalesce(p_upto, g.ends))
            and not exists(select 1 from public.rebate_settlements r where r.note_id = n.id)
            and (cardinality(g.items) = 0 or l.item_id = any(g.items)) and (g.category is null or i.category = g.category)
            and (g.basis = 'value' or l.item_id is not null)),
  a as (select * from inv union all select * from cn)
  select jsonb_build_object('base', round(coalesce(sum(case (select basis from g) when 'qty' then qty else amount end), 0), 3),
    'rates', coalesce((select jsonb_agg(jsonb_build_object('rate', vat_rate, 'net', net) order by vat_rate desc) from (select vat_rate, sum(amount) net from a group by 1 having sum(amount) <> 0) z), '[]'))
    from a
$$;

-- the customers of a program with their base, tier and rebate (company-wide figures: every branch)
create or replace function public.rebate_progress(p_prog uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare g public.rebate_programs; res jsonb := '[]'; c record; b jsonb; r jsonb;
begin
  select * into g from public.rebate_programs where id = p_prog;
  if not found then raise exception 'البرنامج غير موجود'; end if;
  perform public.require_fin(g.company_id, 'sales');
  perform public.need_all_branches(g.company_id);
  for c in select p.id, p.name from public.parties p where p.id in (select public.sx_cust_ids(g.company_id))
              and (cardinality(g.parties) = 0 or p.id = any(g.parties))
              and (cardinality(g.parties) > 0 or exists(select 1 from public.sales_invoices s where s.company_id = g.company_id and s.party_id = p.id and s.status = 'posted' and s.date between g.starts and g.ends))
            order by p.name limit 2000 loop
    b := public.rebate_base(p_prog, c.id, public.riyadh_today());
    r := public.rebate_rate(g.tiers, (b->>'base')::numeric, g.retro);
    res := res || jsonb_build_array(jsonb_build_object('party', c.id, 'name', c.name, 'base', b->'base', 'pct', r->'pct', 'tier_pct', r->'tier_pct', 'amount', case when g.kind = 'rebate' and g.basis = 'value' then r->'amount' end,
      'next', r->'next', 'settled', (select jsonb_build_object('id', s.id, 'status', s.status, 'amount', s.amount, 'note', s.note_id) from public.rebate_settlements s where s.program_id = p_prog and s.party_id = c.id and s.status <> 'rejected')));
  end loop;
  return jsonb_build_object('program', to_jsonb(g), 'ended', g.ends < public.riyadh_today(), 'rows', res);
end $$;

-- the volume tier a customer has reached today on an item (the largest of the programs in force)
create or replace function public.vol_pct(p_company uuid, p_party uuid, p_item uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(max((public.rebate_rate(g.tiers, (public.rebate_base(g.id, p_party, public.riyadh_today())->>'base')::numeric, true)->>'tier_pct')::numeric), 0)
    from public.rebate_programs g left join public.items i on i.id = p_item
   where g.company_id = p_company and g.kind = 'volume' and g.status = 'active' and public.riyadh_today() between g.starts and g.ends
     and (cardinality(g.parties) = 0 or p_party = any(g.parties)) and (cardinality(g.items) = 0 or p_item = any(g.items)) and (g.category is null or i.category = g.category)
$$;
-- the list price (0310) less the cumulative volume discount reached: what the invoice, quote and order forms suggest
create or replace function public.vol_price(p_party uuid, p_item uuid, p_qty numeric) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare it public.items; pr numeric; v numeric;
begin
  select * into it from public.items where id = p_item;
  if not found then return null; end if;
  pr := public.list_price(p_party, p_item, p_qty);   -- checks the sales permission
  if not exists(select 1 from public.parties where id = p_party and company_id = it.company_id) then return pr; end if;
  v := public.vol_pct(it.company_id, p_party, p_item);
  if coalesce(v, 0) <= 0 or pr is null then return pr; end if;
  return round(pr * (1 - v / 100), public.price_dec(it.company_id));
end $$;
-- the programs of a customer (his invoice / card hint): base so far, rate reached, the next tier
create or replace function public.rebate_customer(p_company uuid, p_party uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare res jsonb := '[]'; g public.rebate_programs; r jsonb; b numeric;
begin
  perform public.require_fin(p_company, 'sales');
  if not exists(select 1 from public.sx_cust_ids(p_company) x where x = p_party) then return '[]'; end if;
  for g in select * from public.rebate_programs where company_id = p_company and status = 'active' and public.riyadh_today() between starts and ends and (cardinality(parties) = 0 or p_party = any(parties)) order by kind, ends loop
    b := (public.rebate_base(g.id, p_party, public.riyadh_today())->>'base')::numeric;
    r := public.rebate_rate(g.tiers, b, g.retro);
    -- a member limited to some branches sees the rate reached and the next tier, not the customer's company-wide figure
    res := res || jsonb_build_array(jsonb_build_object('id', g.id, 'no', g.no, 'name', g.name, 'kind', g.kind, 'basis', g.basis, 'ends', g.ends, 'pct', r->'tier_pct',
      'base', case when public.branch_scope(p_company) is null then b end, 'next', case when public.branch_scope(p_company) is null then r->'next' else nullif(r->'next', 'null'::jsonb) - 'gap' end));
  end loop;
  return res;
end $$;

create or replace function public.rebate_propose(p_prog uuid, p_party uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare g public.rebate_programs; b jsonb; r jsonb; sid uuid;
begin
  select * into g from public.rebate_programs where id = p_prog for update;
  if not found then raise exception 'البرنامج غير موجود'; end if;
  perform public.require_fin(g.company_id, 'sales');
  perform public.need_all_branches(g.company_id);
  if g.kind <> 'rebate' then raise exception 'خصم الكمية التراكمي يُطبق على الفواتير ولا يُسوّى بإشعار'; end if;
  if g.basis <> 'value' then raise exception 'التسوية بإشعار دائن للبرامج المحسوبة بالقيمة'; end if;
  if g.ends >= public.riyadh_today() then raise exception 'تُقترح التسوية بعد انتهاء فترة البرنامج'; end if;
  if not exists(select 1 from public.sx_cust_ids(g.company_id) x where x = p_party) or not (cardinality(g.parties) = 0 or p_party = any(g.parties)) then raise exception 'العميل ليس في البرنامج'; end if;
  if exists(select 1 from public.rebate_settlements where program_id = p_prog and party_id = p_party and status <> 'rejected') then raise exception 'سُوّي هذا العميل أو اقتُرحت تسويته'; end if;
  b := public.rebate_base(p_prog, p_party);
  r := public.rebate_rate(g.tiers, (b->>'base')::numeric, g.retro);
  if (r->>'amount')::numeric <= 0 then raise exception 'لم يبلغ العميل أي شريحة'; end if;
  insert into public.rebate_settlements(company_id, program_id, party_id, base, pct, amount) values (g.company_id, p_prog, p_party, (b->>'base')::numeric, (r->>'pct')::numeric, (r->>'amount')::numeric)
  returning id into sid;
  return sid;
end $$;

-- approval by owner/admin/finance who did not propose (alone only in a one-manager company): a credit note for the rebate, before VAT,
-- its VAT shared over the rates of the rewarded sales (zero-rated share without VAT), on the customer's last invoice of the period
create or replace function public.rebate_decide(p_id uuid, p_ok boolean, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.rebate_settlements; g public.rebate_programs; b jsonb; r jsonb; inv uuid; nid uuid; no text; x jsonb; tot numeric; nt numeric := 0; vt numeric := 0; left_ numeric; sh numeric; i int := 0; n int;
begin
  select * into s from public.rebate_settlements where id = p_id for update;
  if not found then raise exception 'التسوية غير موجودة'; end if;
  if not coalesce(public.has_role(s.company_id, array['owner','admin','finance']), false) or not coalesce(public.aal_ok(), false) then raise exception 'الاعتماد للمالك أو الإدارة أو المالية' using errcode = '42501'; end if;
  perform public.need_all_branches(s.company_id);
  if s.status <> 'proposed' then raise exception 'قُررت هذه التسوية من قبل'; end if;
  if s.proposed_by = (select auth.uid()) and not coalesce(public.sole_owner_ok(s.company_id, array['owner','admin','finance']), false) then raise exception 'لا يعتمد التسوية من اقترحها' using errcode = '42501'; end if;
  if not coalesce(p_ok, false) then
    update public.rebate_settlements set status = 'rejected', decided_by = (select auth.uid()), decided_at = now(), decision_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id;
    return null;
  end if;
  select * into g from public.rebate_programs where id = s.program_id;
  b := public.rebate_base(g.id, s.party_id);
  r := public.rebate_rate(g.tiers, (b->>'base')::numeric, g.retro);
  if abs((r->>'amount')::numeric - s.amount) > 0.01 then raise exception 'تغيّر أساس العميل منذ الاقتراح (%)، ارفضه واقترحه من جديد', r->>'amount'; end if;
  select id into inv from public.sales_invoices where company_id = s.company_id and party_id = s.party_id and status = 'posted' and not is_opening and doc_type in ('invoice','debit') and date between g.starts and g.ends order by date desc, created_at desc limit 1;
  if inv is null then raise exception 'لا توجد فاتورة للعميل في فترة البرنامج'; end if;
  select coalesce(sum((e->>'net')::numeric), 0), count(*) into tot, n from jsonb_array_elements(b->'rates') e where (e->>'net')::numeric > 0;
  if tot <= 0 then raise exception 'لا مبيعات تُحسب عليها التسوية'; end if;
  no := public.next_doc_no(s.company_id, 'CN'); left_ := s.amount;
  insert into public.credit_notes(company_id, no, kind, doc_id, party_id, date, reason, subtotal, vat, total)
  values (s.company_id, no, 'sales', inv, s.party_id, public.riyadh_today(), left('حافز سنوي ' || g.no || ' — ' || g.name || ' ' || s.pct || '%', 500), 0, 0, 0) returning id into nid;
  for x in select e from jsonb_array_elements(b->'rates') e where (e->>'net')::numeric > 0 order by (e->>'rate')::numeric desc loop
    i := i + 1;
    sh := case when i = n then left_ else round(s.amount * (x->>'net')::numeric / tot, 2) end; left_ := left_ - sh;
    insert into public.credit_note_lines(note_id, src_line, item_id, account_code, qty, unit_price, vat_rate, amount, vat, cost)
    values (nid, null, null, '5965', 1, sh, (x->>'rate')::numeric, sh, round(sh * (x->>'rate')::numeric / 100, 2), 0);
    nt := nt + sh; vt := vt + round(sh * (x->>'rate')::numeric / 100, 2);
  end loop;
  update public.credit_notes set subtotal = nt, vat = vt, total = nt + vt where id = nid;
  perform public.ensure_fingap_accounts(s.company_id);   -- 5965 «خصم مسموح به»
  perform public.post_journal(s.company_id, public.riyadh_today(), 'إشعار دائن ' || no || ' — حافز سنوي ' || g.no, 'sales_return', nid, jsonb_build_array(
    jsonb_build_object('a', '5965', 'd', nt), jsonb_build_object('a', '2200', 'd', vt), jsonb_build_object('a', '1200', 'c', nt + vt)));
  update public.rebate_settlements set status = 'approved', decided_by = (select auth.uid()), decided_at = now(), decision_note = nullif(btrim(coalesce(p_note, '')), ''), note_id = nid where id = p_id;
  return nid;
end $$;

-- ================= 2. sales territories =================
create table public.sales_territories (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  code text not null check (length(btrim(code)) between 1 and 20),
  name text not null check (length(btrim(name)) between 2 and 80),
  cities text[] not null default '{}',
  branch_id uuid references public.branches(id),
  manager_id uuid references public.employees(id),
  reps uuid[] not null default '{}',
  active boolean not null default true,
  note text check (length(note) <= 500),
  created_at timestamptz not null default now(),
  unique (company_id, code)
);
create index sales_territories_branch on public.sales_territories(branch_id);
create index sales_territories_mgr on public.sales_territories(manager_id);
alter table public.parties add column if not exists territory_id uuid references public.sales_territories(id);
create index if not exists parties_territory on public.parties(territory_id) where territory_id is not null;
create or replace function public.party_territory_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.territory_id is not null and (tg_op = 'INSERT' or new.territory_id is distinct from old.territory_id) then
    if new.kind <> 'customer' or not exists(select 1 from public.sales_territories t where t.id = new.territory_id and t.company_id = new.company_id) then raise exception 'المنطقة البيعية غير موجودة'; end if;
  end if;
  return new;
end $$;
create trigger party_territory_guard before insert or update of territory_id on public.parties for each row execute function public.party_territory_guard();

-- managing territories: the sales permission, not a salesperson limited to his own customers
create or replace function public.terr_admin(p_company uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'sales');
  if p_company in (select public.rep_own_cos()) then raise exception 'إدارة المناطق لمدير المبيعات' using errcode = '42501'; end if;
end $$;
create or replace function public.territory_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare tid uuid := nullif(p->>'id', '')::uuid; br uuid := nullif(p->>'branch', '')::uuid; mg uuid := nullif(p->>'manager', '')::uuid;
  rp uuid[] := array(select jsonb_array_elements_text(coalesce(p->'reps', '[]'))::uuid);
  ct text[] := array(select distinct btrim(x) from jsonb_array_elements_text(coalesce(p->'cities', '[]')) x where btrim(x) <> '');
begin
  perform public.terr_admin(p_company);
  if br is not null and not exists(select 1 from public.branches where id = br and company_id = p_company) then raise exception 'الفرع غير موجود'; end if;
  if br is not null and not coalesce(public.branch_ok(p_company, br), false) then raise exception 'ليس من فروعك' using errcode = '42501'; end if;
  if exists(select 1 from unnest(rp || mg) x where x is not null and not exists(select 1 from public.employees e where e.id = x and e.company_id = p_company)) then raise exception 'الموظف غير موجود'; end if;
  if cardinality(ct) > 60 then raise exception 'ستون مدينة على الأكثر في المنطقة'; end if;
  if exists(select 1 from public.sales_territories t, unnest(t.cities) c where t.company_id = p_company and t.active and t.id is distinct from tid and lower(c) = any(array(select lower(x) from unnest(ct) x))) then
    raise exception 'مدينة في منطقة أخرى: كل مدينة في منطقة واحدة'; end if;
  if tid is null then
    insert into public.sales_territories(company_id, code, name, cities, branch_id, manager_id, reps, note)
    values (p_company, upper(btrim(p->>'code')), btrim(p->>'name'), ct, br, mg, rp, nullif(btrim(coalesce(p->>'note', '')), '')) returning id into tid;
  else
    if not exists(select 1 from public.sales_territories where id = tid and company_id = p_company and (branch_id is null or coalesce(public.branch_ok(p_company, branch_id), false))) then raise exception 'المنطقة غير موجودة'; end if;
    update public.sales_territories set code = upper(btrim(p->>'code')), name = btrim(p->>'name'), cities = ct, branch_id = br, manager_id = mg, reps = rp,
      note = nullif(btrim(coalesce(p->>'note', '')), ''), active = coalesce((p->>'active')::boolean, active) where id = tid and company_id = p_company;
  end if;
  return tid;
exception when unique_violation then raise exception 'رمز المنطقة مستخدم';
  when check_violation or not_null_violation then raise exception 'أدخل رمز المنطقة واسمها';
end $$;
create or replace function public.territory_assign(p_company uuid, p_territory uuid, p_parties uuid[]) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  perform public.terr_admin(p_company);
  if p_territory is not null and not exists(select 1 from public.sales_territories where id = p_territory and company_id = p_company and active) then raise exception 'المنطقة غير موجودة'; end if;
  if cardinality(coalesce(p_parties, '{}')) > 5000 then raise exception '5000 عميل على الأكثر في المرة'; end if;
  update public.parties set territory_id = p_territory where company_id = p_company and kind = 'customer' and id = any(p_parties) and id in (select public.sx_cust_ids(p_company));
  get diagnostics n = row_count;
  return n;
end $$;
-- customers without a territory go to the territory of their city; with p_rep, a customer without a salesperson gets the territory's only rep
create or replace function public.territory_auto(p_company uuid, p_rep boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare n int; m int := 0;
begin
  perform public.terr_admin(p_company);
  update public.parties p set territory_id = t.id from public.sales_territories t
   where p.company_id = p_company and p.kind = 'customer' and p.territory_id is null and t.company_id = p_company and t.active
     and lower(btrim(coalesce(p.city, ''))) <> '' and lower(btrim(p.city)) = any(array(select lower(x) from unnest(t.cities) x));
  get diagnostics n = row_count;
  if coalesce(p_rep, false) then
    update public.parties p set sales_rep_id = t.reps[1] from public.sales_territories t
     where p.company_id = p_company and p.kind = 'customer' and p.sales_rep_id is null and p.territory_id = t.id and cardinality(t.reps) = 1;
    get diagnostics m = row_count;
  end if;
  return jsonb_build_object('assigned', n, 'reps', m, 'left', (select count(*) from public.parties where company_id = p_company and kind = 'customer' and territory_id is null and coalesce(active, true)));
end $$;
-- net sales per territory in a period (the caller's branches and customers), with the customers who bought
create or replace function public.territory_report(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare lim uuid[];
begin
  perform public.require_fin(p_company, 'sales');
  if p_to < p_from or p_to - p_from > 1100 then raise exception 'فترة غير صحيحة (ثلاث سنوات على الأكثر)'; end if;
  lim := public.branch_scope(p_company);
  return coalesce((with cu as (select p.id, p.territory_id from public.parties p where p.id in (select public.sx_cust_ids(p_company))),
    s as (select x.party_id, sum(x.subtotal) v, count(*) n from public.sales_invoices x where x.company_id = p_company and x.status = 'posted' and not x.is_opening and x.doc_type in ('invoice','debit')
            and x.date between p_from and p_to and (lim is null or coalesce(x.branch_id = any(lim), false)) group by 1),
    r as (select s2.party_id, sum(n.subtotal) v from public.credit_notes n join public.sales_invoices s2 on s2.id = n.doc_id where n.company_id = p_company and n.kind = 'sales' and n.date between p_from and p_to
            and (lim is null or coalesce(s2.branch_id = any(lim), false)) group by 1),
    a as (select cu.territory_id t, count(*) custs, count(s.party_id) buyers, coalesce(sum(s.n), 0) invs, round(coalesce(sum(s.v), 0) - coalesce(sum(r.v), 0), 2) net
            from cu left join s on s.party_id = cu.id left join r on r.party_id = cu.id
           where lim is null or s.party_id is not null or r.party_id is not null group by 1)
    select jsonb_agg(jsonb_build_object('territory', a.t, 'code', t.code, 'name', t.name, 'customers', a.custs, 'buyers', a.buyers, 'invoices', a.invs, 'net', a.net,
      'avg', case when a.buyers > 0 then round(a.net / a.buyers, 2) end) order by a.net desc)
      from a left join public.sales_territories t on t.id = a.t), '[]');
end $$;

-- ================= 3. the till: parked sales and quick buttons =================
create table public.pos_parked (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  shift_id uuid references public.pos_shifts(id),
  user_id uuid not null default auth.uid(),
  label text check (length(label) <= 60),
  party_id uuid references public.parties(id),
  cart jsonb not null check (jsonb_typeof(cart) = 'array' and jsonb_array_length(cart) between 1 and 200),
  total numeric(14,2) not null default 0 check (total >= 0),
  status text not null default 'parked' check (status in ('parked','recalled','dropped')),
  created_at timestamptz not null default now(), done_at timestamptz, done_by uuid, reason text check (length(reason) <= 200),
  unique (company_id, no)
);
create index pos_parked_open on public.pos_parked(company_id, status, created_at);
create index pos_parked_shift on public.pos_parked(shift_id);
create index pos_parked_party on public.pos_parked(party_id);

create or replace function public.pos_park(p_company uuid, p_shift uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare sh public.pos_shifts; l jsonb; c jsonb := '[]'; pid uuid := nullif(p->>'party', '')::uuid; k text; nid uuid;
begin
  perform public.require_fin(p_company, 'sales');
  select * into sh from public.pos_shifts where id = p_shift and company_id = p_company;
  if not found or sh.status <> 'open' or sh.opened_by <> (select auth.uid()) then raise exception 'افتح ورديتك أولا'; end if;
  if (select count(*) from public.pos_parked where company_id = p_company and user_id = (select auth.uid()) and status = 'parked') >= 20 then raise exception 'عشرون بيعا معلّقا على الأكثر: استدع أحدها أو ألغه'; end if;
  if pid is not null and not exists(select 1 from public.parties where id = pid and company_id = p_company and kind = 'customer') then raise exception 'العميل غير موجود'; end if;
  if jsonb_typeof(p->'cart') <> 'array' or jsonb_array_length(p->'cart') = 0 then raise exception 'السلة فارغة'; end if;
  for l in select x from jsonb_array_elements(p->'cart') x loop
    if not exists(select 1 from public.items where id = nullif(l->>'item', '')::uuid and company_id = p_company) then raise exception 'صنف غير موجود في السلة'; end if;
    if coalesce((l->>'qty')::numeric, 0) <= 0 or (l->>'qty')::numeric > 100000 then raise exception 'كمية غير صحيحة في السلة'; end if;
    if coalesce((l->>'disc')::numeric, 0) not between 0 and 100 then raise exception 'نسبة خصم غير صحيحة في السلة'; end if;
    c := c || jsonb_build_array(jsonb_build_object('item', l->>'item', 'qty', (l->>'qty')::numeric, 'disc', coalesce((l->>'disc')::numeric, 0)));
  end loop;
  k := public.next_doc_no(p_company, 'PK');
  insert into public.pos_parked(company_id, no, shift_id, label, party_id, cart, total) values (p_company, k, p_shift, nullif(left(btrim(coalesce(p->>'label', '')), 60), ''), pid, c, greatest(coalesce((p->>'total')::numeric, 0), 0))
  returning id into nid;
  return jsonb_build_object('id', nid, 'no', k);
end $$;
-- the cashier who parked it, or a manager (owner, admin, finance), takes it back to a till; prices are the till's at that moment
create or replace function public.pos_park_take(p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.pos_parked;
begin
  select * into r from public.pos_parked where id = p_id for update;
  if not found or not coalesce(public.fin_can(r.company_id, 'sales'), false) or not (r.user_id = (select auth.uid()) or coalesce(public.has_role(r.company_id, array['owner','admin','finance']), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'parked' then raise exception 'استُدعي هذا البيع أو أُلغي من قبل'; end if;
  update public.pos_parked set status = 'recalled', done_at = now(), done_by = (select auth.uid()) where id = p_id;
  return jsonb_build_object('no', r.no, 'label', r.label, 'party', r.party_id, 'cart', r.cart);
end $$;
create or replace function public.pos_park_drop(p_id uuid, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare r public.pos_parked;
begin
  select * into r from public.pos_parked where id = p_id for update;
  if not found or not coalesce(public.fin_can(r.company_id, 'sales'), false) or not (r.user_id = (select auth.uid()) or coalesce(public.has_role(r.company_id, array['owner','admin','finance']), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'parked' then raise exception 'استُدعي هذا البيع أو أُلغي من قبل'; end if;
  update public.pos_parked set status = 'dropped', done_at = now(), done_by = (select auth.uid()), reason = nullif(left(btrim(coalesce(p_reason, '')), 200), '') where id = p_id;
end $$;
-- the open parked sales the caller may recall: his own, or every cashier's for a manager, younger than the company's limit
create or replace function public.pos_parked_list(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare mgr boolean;
begin
  perform public.require_fin(p_company, 'sales');
  mgr := coalesce(public.has_role(p_company, array['owner','admin','finance']), false);
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'no', r.no, 'label', r.label, 'party', r.party_id, 'total', r.total, 'lines', jsonb_array_length(r.cart), 'at', r.created_at, 'mine', r.user_id = (select auth.uid())) order by r.created_at desc)
    from public.pos_parked r where r.company_id = p_company and r.status = 'parked' and (r.user_id = (select auth.uid()) or mgr)
      and r.created_at > now() - make_interval(hours => (public.salesx_cfg(p_company)).park_hours)), '[]');
end $$;

create table public.pos_buttons (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  item_id uuid not null references public.items(id) on delete cascade,
  label text check (length(label) <= 40),
  color text check (color is null or color ~ '^#[0-9a-fA-F]{6}$'),
  img text check (img is null or (img ~ '^data:image/(png|jpeg|webp);base64,[A-Za-z0-9+/=]+$' and length(img) <= 60000)),
  sort int not null default 0 check (sort between 0 and 9999),
  active boolean not null default true,
  updated_at timestamptz not null default now(),
  unique (company_id, item_id)
);
create index pos_buttons_item on public.pos_buttons(item_id);
create or replace function public.pos_button_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare bid uuid; it uuid := nullif(p->>'item', '')::uuid;
begin
  perform public.require_fin(p_company, 'sales');
  if not coalesce(public.has_role(p_company, array['owner','admin','finance']), false) then raise exception 'أزرار نقطة البيع للمالك أو الإدارة أو المالية' using errcode = '42501'; end if;
  if not exists(select 1 from public.items where id = it and company_id = p_company) then raise exception 'الصنف غير موجود'; end if;
  insert into public.pos_buttons(company_id, item_id, label, color, img, sort, active)
  values (p_company, it, nullif(left(btrim(coalesce(p->>'label', '')), 40), ''), nullif(p->>'color', ''), case when p ? 'img' then nullif(p->>'img', '') end, coalesce(nullif(p->>'sort', '')::int, 0), coalesce((p->>'active')::boolean, true))
  on conflict (company_id, item_id) do update set label = excluded.label, color = excluded.color,
    img = case when p ? 'img' then excluded.img else public.pos_buttons.img end, sort = excluded.sort, active = excluded.active, updated_at = now()
  returning id into bid;
  return bid;
exception when check_violation then raise exception 'الصورة PNG أو JPEG أو WebP حتى 45 كيلوبايت تقريبا، واللون بصيغة #RRGGBB';
end $$;

-- ================= 4. recipes: the dish's ingredients leave the stock on each sale (kits, 0187) =================
create or replace function public.recipe_flag(p_company uuid, p_item uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
declare it public.items;
begin
  perform public.require_fin(p_company, 'stock');
  select * into it from public.items where id = p_item and company_id = p_company for update;
  if not found then raise exception 'الصنف غير موجود'; end if;
  if coalesce(p_on, false) and (it.type <> 'stock' or not exists(select 1 from public.boms where company_id = p_company and item_id = p_item)) then raise exception 'الوصفة لصنف مخزني له مكونات'; end if;
  update public.items set kit_auto = coalesce(p_on, false) where id = p_item and company_id = p_company;
end $$;
-- every item with a recipe: price before VAT, ingredients' cost (average cost, else last purchase, else the item's purchase price),
-- food-cost % and margin against the company's target
create or replace function public.recipe_costing(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare tg numeric := (public.salesx_cfg(p_company)).food_cost_target;
begin
  if not (coalesce(public.fin_can(p_company, 'sales'), false) or coalesce(public.fin_can(p_company, 'stock'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('target', tg, 'rows', coalesce((select jsonb_agg(r order by (r->>'food_pct')::numeric desc nulls last) from (
    select jsonb_build_object('item', i.id, 'code', i.code, 'name', i.name, 'category', i.category, 'price', i.sale_price, 'auto', i.kit_auto, 'lines', (select count(*) from public.bom_lines l where l.bom_id = b.id),
      'cost', round((c->>'unit_cost')::numeric, 2), 'missing', (c->>'missing')::boolean,
      'food_pct', case when i.sale_price > 0 then round((c->>'unit_cost')::numeric / i.sale_price * 100, 1) end,
      'margin', round(i.sale_price - (c->>'unit_cost')::numeric, 2),
      'over', tg is not null and i.sale_price > 0 and (c->>'unit_cost')::numeric / i.sale_price * 100 > tg) r
      from public.boms b join public.items i on i.id = b.item_id, lateral public.bom_cost_x(p_company, i.id, 1, 'avg', 1) c
     where b.company_id = p_company and i.active is not false limit 2000) z), '[]'));
end $$;
-- the ingredients in a period: theoretical use (what the sold dishes took through their recipes) against the count differences and
-- adjustments, valued at the average cost. The caller's warehouses only.
create or replace function public.recipe_usage(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare lim uuid[];
begin
  if not (coalesce(public.fin_can(p_company, 'sales'), false) or coalesce(public.fin_can(p_company, 'stock'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_to < p_from or p_to - p_from > 370 then raise exception 'فترة غير صحيحة (سنة على الأكثر)'; end if;
  lim := public.branch_scope(p_company);
  return coalesce((select jsonb_agg(jsonb_build_object('item', z.item_id, 'code', i.code, 'name', i.name, 'unit', i.unit, 'theory', z.theory, 'counted', z.counted, 'adjusted', z.adjusted,
      'avg', round((public.stock_state(z.item_id)).avg_cost, 4), 'var_value', round((z.counted + z.adjusted) * (public.stock_state(z.item_id)).avg_cost, 2),
      'var_pct', case when z.theory > 0 then round((z.counted + z.adjusted) / z.theory * 100, 1) end) order by i.name)
    from (select m.item_id,
            round(coalesce(-sum(m.qty) filter (where m.source = 'production' and m.qty < 0 and m.note = 'تجميع منتج عند البيع'), 0), 3) theory,
            round(coalesce(sum(m.qty) filter (where m.source = 'count'), 0), 3) counted,
            round(coalesce(sum(m.qty) filter (where m.source = 'adjust'), 0), 3) adjusted
            from public.stock_moves m left join public.warehouses w on w.id = m.warehouse_id
           where m.company_id = p_company and m.date between p_from and p_to
             and m.item_id in (select l.item_id from public.bom_lines l join public.boms b on b.id = l.bom_id join public.items k on k.id = b.item_id where b.company_id = p_company and k.kit_auto)
             and (lim is null or coalesce(w.branch_id = any(lim), false))
           group by 1) z join public.items i on i.id = z.item_id), '[]');
end $$;

-- ================= 5. online channels: order files in, stock and price files out =================
create table public.sales_channels (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('salla','zid','shopify','other')),
  name text not null check (length(btrim(name)) between 2 and 60),
  warehouse_id uuid references public.warehouses(id),              -- the stock the store shows (empty = every warehouse)
  price_list_id uuid references public.price_lists(id),            -- empty = the item's sale price
  markup_pct numeric(6,2) not null default 0 check (markup_pct between -50 and 300),
  price_incl_vat boolean not null default true,                    -- the store's prices include VAT (both ways: the file out and the orders in)
  map jsonb not null default '{}' check (jsonb_typeof(map) = 'object'),   -- the store's column names for each field
  active boolean not null default true,
  last_export_at timestamptz,
  created_at timestamptz not null default now(),
  unique (company_id, name)
);
create index sales_channels_wh on public.sales_channels(warehouse_id);
create index sales_channels_pl on public.sales_channels(price_list_id);
create table public.chan_exports (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  channel_id uuid not null references public.sales_channels(id) on delete cascade,
  at timestamptz not null default now(), by_user uuid default auth.uid(),
  rows int not null, changed_only boolean not null, snap jsonb not null
);
create index chan_exports_ch on public.chan_exports(channel_id, at desc);
create index chan_exports_co on public.chan_exports(company_id);
alter table public.shop_orders add column if not exists channel_id uuid references public.sales_channels(id);
alter table public.shop_orders add column if not exists ext_no text check (ext_no is null or length(ext_no) <= 60);
create unique index if not exists shop_orders_ext on public.shop_orders(channel_id, ext_no) where ext_no is not null;
grant select (channel_id, ext_no) on public.shop_orders to authenticated;   -- the table's columns are granted one by one (not ip)

create or replace function public.chan_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare cid uuid := nullif(p->>'id', '')::uuid; wh uuid := nullif(p->>'warehouse', '')::uuid; pl uuid := nullif(p->>'price_list', '')::uuid;
begin
  perform public.sx_pricer(p_company);
  if wh is not null and not exists(select 1 from public.warehouses where id = wh and company_id = p_company) then raise exception 'المستودع غير موجود'; end if;
  if pl is not null and not exists(select 1 from public.price_lists where id = pl and company_id = p_company) then raise exception 'قائمة الأسعار غير موجودة'; end if;
  if cid is null then
    insert into public.sales_channels(company_id, kind, name, warehouse_id, price_list_id, markup_pct, price_incl_vat, map)
    values (p_company, p->>'kind', btrim(p->>'name'), wh, pl, coalesce(nullif(p->>'markup', '')::numeric, 0), coalesce((p->>'incl')::boolean, true), coalesce(p->'map', '{}')) returning id into cid;
  else
    update public.sales_channels set kind = p->>'kind', name = btrim(p->>'name'), warehouse_id = wh, price_list_id = pl, markup_pct = coalesce(nullif(p->>'markup', '')::numeric, 0),
      price_incl_vat = coalesce((p->>'incl')::boolean, true), map = coalesce(p->'map', '{}'), active = coalesce((p->>'active')::boolean, active) where id = cid and company_id = p_company;
    if not found then raise exception 'القناة غير موجودة'; end if;
  end if;
  return cid;
exception when unique_violation then raise exception 'اسم القناة مستخدم';
  when check_violation or not_null_violation then raise exception 'راجع نوع القناة واسمها ونسبة الزيادة (من −50 إلى 300)';
end $$;

-- the rows of the stock and price file: every active stock item with a code; the quantity free to sell in the channel's warehouse (or
-- every warehouse), the price from the list or the item, the channel's markup, with VAT when the store's prices include it.
-- changed_only: only what differs from the last file marked as uploaded. p_mark keeps this file as the uploaded one.
create or replace function public.chan_stock_file(p_channel uuid, p_changed_only boolean default false, p_mark boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare ch public.sales_channels; reg boolean; last_ jsonb; rows_ jsonb := '[]'; snap jsonb := '{}'; it record; q numeric; pr numeric; n int := 0;
begin
  select * into ch from public.sales_channels where id = p_channel;
  if not found then raise exception 'القناة غير موجودة'; end if;
  perform public.require_fin(ch.company_id, 'sales');
  if ch.warehouse_id is null then perform public.need_all_branches(ch.company_id);
  elsif not coalesce(public.branch_ok(ch.company_id, (select branch_id from public.warehouses where id = ch.warehouse_id)), false) then raise exception 'مستودع القناة ليس من فروعك' using errcode = '42501'; end if;
  select nullif(btrim(coalesce(vat_no, '')), '') is not null into reg from public.companies where id = ch.company_id;
  select e.snap into last_ from public.chan_exports e where e.channel_id = p_channel order by e.at desc limit 1;
  for it in select i.id, i.code, i.barcode, i.name, i.name_en, i.sale_price, coalesce(i.vat_rate, 15) vr from public.items i
             where i.company_id = ch.company_id and i.active is not false and i.type = 'stock' and coalesce(i.track_serial, false) = false order by i.code limit 20000 loop
    q := case when ch.warehouse_id is not null then public.wh_free(it.id, ch.warehouse_id)
              else coalesce((select sum(public.wh_free(it.id, w.id)) from public.warehouses w where w.company_id = ch.company_id and coalesce(w.active, true) and not coalesce(w.is_transit, false)), 0) end;
    q := greatest(floor(coalesce(q, 0)), 0);
    pr := coalesce((select coalesce(r.price, round(it.sale_price * (1 - r.discount_pct / 100), 2)) from public.price_list_rules r where ch.price_list_id is not null and r.list_id = ch.price_list_id and r.item_id = it.id and r.min_qty <= 1 order by r.min_qty desc limit 1),
                   case when ch.price_list_id is not null then (select round(it.sale_price * (1 - l.discount_pct / 100), 2) from public.price_lists l where l.id = ch.price_list_id) end, it.sale_price);
    pr := round(pr * (1 + ch.markup_pct / 100) * case when ch.price_incl_vat and reg then 1 + it.vr / 100 else 1 end, 2);
    snap := snap || jsonb_build_object(it.code, jsonb_build_array(q, pr));
    continue when coalesce(p_changed_only, false) and last_ is not null and last_->it.code = jsonb_build_array(q, pr);
    rows_ := rows_ || jsonb_build_array(jsonb_build_object('sku', it.code, 'barcode', it.barcode, 'name', it.name, 'name_en', it.name_en, 'qty', q, 'price', pr));
    n := n + 1;
  end loop;
  if coalesce(p_mark, false) then
    insert into public.chan_exports(company_id, channel_id, rows, changed_only, snap) values (ch.company_id, p_channel, n, coalesce(p_changed_only, false), snap);
    update public.sales_channels set last_export_at = now() where id = p_channel;
  end if;
  return jsonb_build_object('rows', rows_, 'count', n, 'since', (select max(at) from public.chan_exports where channel_id = p_channel and not (coalesce(p_mark, false) and at = now())));
end $$;

-- the store's order file: one row per line [{ext_no, name, phone, email, city, address, note, sku, qty, price}]; lines of one order share
-- ext_no. Each order becomes a new «طلب المتجر» (accepted into a sales order as the shop's are). An order already imported is skipped.
create or replace function public.chan_import(p_channel uuid, p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare ch public.sales_channels; reg boolean; o record; l jsonb; it public.items; ls jsonb; tot numeric; ph text; added int := 0; skipped int := 0; errs jsonb := '[]'; bad text; pr numeric; q numeric;
begin
  select * into ch from public.sales_channels where id = p_channel;
  if not found then raise exception 'القناة غير موجودة'; end if;
  perform public.require_fin(ch.company_id, 'sales');
  if not ch.active then raise exception 'القناة موقوفة'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 5000 then raise exception 'الملف حتى 5000 سطر'; end if;
  select nullif(btrim(coalesce(vat_no, '')), '') is not null into reg from public.companies where id = ch.company_id;
  for o in select btrim(x->>'ext_no') ext, jsonb_agg(x) ls from jsonb_array_elements(p_rows) x where btrim(coalesce(x->>'ext_no', '')) <> '' group by 1 order by 1 limit 1000 loop
    if exists(select 1 from public.shop_orders where channel_id = p_channel and ext_no = left(o.ext, 60)) then skipped := skipped + 1; continue; end if;
    ls := '[]'; tot := 0; bad := null;
    for l in select * from jsonb_array_elements(o.ls) loop
      select * into it from public.items where company_id = ch.company_id and (code = btrim(l->>'sku') or (barcode is not null and barcode = btrim(l->>'sku'))) and active is not false order by (code = btrim(l->>'sku')) desc limit 1;
      if it.id is null then bad := 'رمز غير معروف: ' || left(coalesce(l->>'sku', ''), 40); exit; end if;
      q := nullif(l->>'qty', '')::numeric; pr := nullif(l->>'price', '')::numeric;
      if q is null or q <= 0 or q > 100000 then bad := 'كمية غير صحيحة'; exit; end if;
      if pr is null or pr < 0 then pr := null; end if;
      ls := ls || jsonb_build_array(jsonb_build_object('item', it.id, 'name', it.name, 'qty', q, 'price', coalesce(pr, it.sale_price),
        'net', case when pr is null then null when ch.price_incl_vat and reg then round(pr / (1 + coalesce(it.vat_rate, 15) / 100), 4) else pr end));
      tot := tot + q * coalesce(pr, it.sale_price);
    end loop;
    ph := regexp_replace(coalesce(o.ls->0->>'phone', ''), '[^0-9+]', '', 'g');
    if bad is null and ph !~ '^\+?[0-9]{8,16}$' then bad := 'الجوال غير صحيح'; end if;
    if bad is null and length(btrim(coalesce(o.ls->0->>'name', ''))) < 2 then bad := 'اسم العميل ناقص'; end if;
    if bad is not null then errs := errs || jsonb_build_array(jsonb_build_object('ext', o.ext, 'why', bad)); continue; end if;
    begin
      insert into public.shop_orders(company_id, no, name, phone, email, city, address, note, lines, est_total, channel_id, ext_no)
      values (ch.company_id, public.next_doc_no(ch.company_id, 'WEB'), left(btrim(o.ls->0->>'name'), 80), ph,
              case when lower(btrim(coalesce(o.ls->0->>'email', ''))) ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then lower(btrim(o.ls->0->>'email')) end,
              nullif(left(btrim(coalesce(o.ls->0->>'city', '')), 60), ''), nullif(left(btrim(coalesce(o.ls->0->>'address', '')), 300), ''),
              left(concat_ws(' — ', ch.name || ' ' || o.ext, nullif(btrim(coalesce(o.ls->0->>'note', '')), '')), 1000), ls, round(tot, 2), p_channel, left(o.ext, 60));
      added := added + 1;
    exception when check_violation then errs := errs || jsonb_build_array(jsonb_build_object('ext', o.ext, 'why', 'بيانات غير صحيحة'));
    end;
  end loop;
  return jsonb_build_object('added', added, 'skipped', skipped, 'errors', errs);
end $$;
-- a channel's order keeps the price the customer paid in the store (before VAT); the shop's own orders still take the item's price
select public.c08_patch('public.shop_order_accept(uuid)', array[
  '''price'', coalesce(i.sale_price, 0)', '''price'', coalesce((x->>''net'')::numeric, i.sale_price, 0)']);

-- ================= 6. marketing: consent, segments, events =================
create table public.mkt_events (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  name text not null check (length(btrim(name)) between 2 and 120),
  kind text not null default 'exhibition' check (kind in ('exhibition','conference','workshop','webinar','launch','other')),
  starts date not null, ends date not null, at_time text check (at_time is null or at_time ~ '^[0-2][0-9]:[0-5][0-9]$'), check (ends >= starts and ends - starts <= 60),
  venue text check (length(venue) <= 200), city text check (length(city) <= 60),
  budget numeric(14,2) check (budget is null or budget >= 0), spent numeric(14,2) not null default 0 check (spent >= 0),
  capacity int check (capacity is null or capacity between 1 and 100000),
  campaign_id uuid references public.marketing_campaigns(id),
  status text not null default 'planned' check (status in ('planned','open','done','cancelled')),
  key text not null unique default replace(gen_random_uuid()::text, '-', ''),   -- 122 random bits (uuid v4)
  reg_public boolean not null default false,
  intro text check (length(intro) <= 1000), consent_text text check (length(consent_text) <= 1000),
  owner_id uuid, created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, no)
);
create index mkt_events_co on public.mkt_events(company_id, starts);
create index mkt_events_camp on public.mkt_events(campaign_id);
create table public.mkt_event_regs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  event_id uuid not null references public.mkt_events(id) on delete cascade,
  code text not null check (code ~ '^[A-Z0-9]{6}$'),
  name text not null check (length(btrim(name)) between 2 and 120),
  phone text check (phone is null or phone ~ '^\+?[0-9]{8,16}$'), email text check (email is null or email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  org text check (length(org) <= 120), job_title text check (length(job_title) <= 80), city text check (length(city) <= 60),
  party_id uuid references public.parties(id), lead_id uuid references public.crm_leads(id),
  status text not null default 'registered' check (status in ('registered','attended','no_show','cancelled')),
  source text not null default 'staff' check (source in ('staff','public','import')),
  checked_in_at timestamptz, checked_in_by uuid, interest text check (length(interest) <= 500), consent_at timestamptz,
  created_at timestamptz not null default now(),
  unique (event_id, code)
);
create index mkt_event_regs_ev on public.mkt_event_regs(event_id, status);
create index mkt_event_regs_co on public.mkt_event_regs(company_id);
create index mkt_event_regs_party on public.mkt_event_regs(party_id);
create index mkt_event_regs_lead on public.mkt_event_regs(lead_id);

-- consent: an append-only record per person and channel; the latest row is in force
create table public.mkt_consents (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  party_id uuid references public.parties(id), lead_id uuid references public.crm_leads(id), reg_id uuid references public.mkt_event_regs(id),
  check (num_nonnulls(party_id, lead_id, reg_id) = 1),
  channel text not null check (channel in ('email','sms','whatsapp','call')),
  granted boolean not null,
  source text not null check (source in ('staff','form','link','event','import')),
  evidence text check (length(evidence) <= 500),
  ip text, by_user uuid default auth.uid(), at timestamptz not null default now()
);
create index mkt_consents_party on public.mkt_consents(party_id, channel, at desc) where party_id is not null;
create index mkt_consents_lead on public.mkt_consents(lead_id) where lead_id is not null;
create index mkt_consents_reg on public.mkt_consents(reg_id) where reg_id is not null;
create index mkt_consents_co on public.mkt_consents(company_id, at desc);
create table public.mkt_unsub_keys (
  key text primary key default replace(gen_random_uuid()::text, '-', '') check (key ~ '^[0-9a-f]{32}$'),   -- 122 random bits (uuid v4)
  company_id uuid not null references public.companies(id) on delete cascade,
  party_id uuid not null references public.parties(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (company_id, party_id)
);
create index mkt_unsub_keys_party on public.mkt_unsub_keys(party_id);
create table public.mkt_hits (ip text not null, kind text not null, ref uuid, at timestamptz not null default now());
create index mkt_hits_ip on public.mkt_hits(ip, kind, at);
create index mkt_hits_ref on public.mkt_hits(ref, at);

create table public.mkt_segments (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 80),
  rules jsonb not null default '{}' check (jsonb_typeof(rules) = 'object'),
  campaign_id uuid references public.marketing_campaigns(id),
  note text check (length(note) <= 500), active boolean not null default true,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (company_id, name)
);
create index mkt_segments_camp on public.mkt_segments(campaign_id);

-- the consent in force for each of a company's customers and channels (latest row)
create or replace function public.consent_now(p_company uuid) returns table(party_id uuid, channel text, granted boolean, at timestamptz)
language sql stable security definer set search_path = public as $$
  select distinct on (c.party_id, c.channel) c.party_id, c.channel, c.granted, c.at from public.mkt_consents c
   where c.company_id = p_company and c.party_id is not null order by c.party_id, c.channel, c.at desc, c.id desc
$$;
create or replace function public.consent_set(p_company uuid, p jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare pid uuid := nullif(p->>'party', '')::uuid; lid uuid := nullif(p->>'lead', '')::uuid; rid uuid := nullif(p->>'reg', '')::uuid; ch text; n int := 0;
  src text := coalesce(nullif(p->>'source', ''), 'staff'); ev text := nullif(left(btrim(coalesce(p->>'evidence', '')), 500), '');
begin
  perform public.sx_mkt(p_company);
  perform public.ro_check(p_company);   -- the record is exempt from the read-only guard for the customer's own withdrawal only
  if num_nonnulls(pid, lid, rid) <> 1 then raise exception 'اختر العميل أو الفرصة أو المسجل'; end if;
  if pid is not null and not exists(select 1 from public.sx_cust_ids(p_company) x where x = pid) then raise exception 'العميل غير موجود'; end if;
  if lid is not null and not exists(select 1 from public.crm_leads where id = lid and company_id = p_company) then raise exception 'الفرصة غير موجودة'; end if;
  if rid is not null and not exists(select 1 from public.mkt_event_regs where id = rid and company_id = p_company) then raise exception 'المسجل غير موجود'; end if;
  if src not in ('staff','import') then raise exception 'مصدر غير صحيح'; end if;
  if coalesce((p->>'granted')::boolean, false) and ev is null then raise exception 'اكتب كيف وافق (مثلا: نموذج موقّع، رسالة منه بتاريخ…)'; end if;
  for ch in select distinct x from jsonb_array_elements_text(coalesce(p->'channels', '[]')) x loop
    if ch not in ('email','sms','whatsapp','call') then raise exception 'قناة غير صحيحة'; end if;
    insert into public.mkt_consents(company_id, party_id, lead_id, reg_id, channel, granted, source, evidence) values (p_company, pid, lid, rid, ch, coalesce((p->>'granted')::boolean, false), src, ev);
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'اختر قناة واحدة على الأقل'; end if;
  return n;
end $$;
create or replace function public.consent_view(p_company uuid, p_party uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.sx_mkt(p_company);
  if not exists(select 1 from public.sx_cust_ids(p_company) x where x = p_party) then raise exception 'العميل غير موجود'; end if;
  return jsonb_build_object('now', coalesce((select jsonb_object_agg(c.channel, c.granted) from public.consent_now(p_company) c where c.party_id = p_party), '{}'),
    'log', coalesce((select jsonb_agg(jsonb_build_object('channel', c.channel, 'granted', c.granted, 'source', c.source, 'evidence', c.evidence, 'at', c.at) order by c.at desc, c.id desc)
      from public.mkt_consents c where c.company_id = p_company and c.party_id = p_party), '[]'),
    'link', (select k.key from public.mkt_unsub_keys k where k.company_id = p_company and k.party_id = p_party));
end $$;
-- the customer's private link to withdraw (made once, kept)
create or replace function public.unsub_link(p_company uuid, p_party uuid) returns text
language plpgsql security definer set search_path = public as $$
declare k text;
begin
  perform public.sx_mkt(p_company);
  if not exists(select 1 from public.sx_cust_ids(p_company) x where x = p_party) then raise exception 'العميل غير موجود'; end if;
  select key into k from public.mkt_unsub_keys where company_id = p_company and party_id = p_party;
  if k is null then
    insert into public.mkt_unsub_keys(company_id, party_id) values (p_company, p_party) on conflict (company_id, party_id) do nothing;
    select key into k from public.mkt_unsub_keys where company_id = p_company and party_id = p_party;
  end if;
  return k;
end $$;
-- no sign-in: what the link's customer has agreed to, and his withdrawal (twenty an hour from one device)
create or replace function public.unsub_view(p_key text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare k public.mkt_unsub_keys; c public.companies;
begin
  if coalesce(p_key, '') !~ '^[0-9a-f]{32}$' then return null; end if;
  select * into k from public.mkt_unsub_keys where key = p_key;
  if not found then return null; end if;
  select * into c from public.companies where id = k.company_id;
  return jsonb_build_object('company', c.name, 'company_en', c.name_en, 'logo', c.logo,
    'now', coalesce((select jsonb_object_agg(x.channel, x.granted) from public.consent_now(k.company_id) x where x.party_id = k.party_id), '{}'));
end $$;
create or replace function public.unsub_set(p_key text, p_channels text[]) returns int
language plpgsql security definer set search_path = public as $$
declare k public.mkt_unsub_keys; v_ip text := public.chat_ip(); ch text; n int := 0;
begin
  if coalesce(p_key, '') !~ '^[0-9a-f]{32}$' then raise exception 'الرابط غير صالح'; end if;
  select * into k from public.mkt_unsub_keys where key = p_key;
  if not found then raise exception 'الرابط غير صالح'; end if;
  if (select count(*) from public.mkt_hits where ip = v_ip and kind = 'unsub' and at > now() - interval '1 hour') >= 20 then raise exception 'طلبات كثيرة من هذا الجهاز، حاول لاحقا'; end if;
  delete from public.mkt_hits where at < now() - interval '1 day';
  insert into public.mkt_hits(ip, kind, ref) values (v_ip, 'unsub', k.company_id);
  foreach ch in array coalesce(p_channels, '{}') loop
    continue when ch not in ('email','sms','whatsapp','call');
    insert into public.mkt_consents(company_id, party_id, channel, granted, source, evidence, ip, by_user) values (k.company_id, k.party_id, ch, false, 'link', 'سحب الموافقة من الرابط الخاص', v_ip, null);
    n := n + 1;
  end loop;
  return n;
end $$;

-- audience: the caller's customers (and only the sales of his branches when limited) that match every rule given.
-- rules: cities[], territories[], days (window, default 365), min_orders, max_orders, min_value, max_value, active_within, lapsed_over,
-- item, category, consent (a channel: only who agreed on it), rfm[] (champions, loyal, promising, new, at_risk, lost)
create or replace function public.seg_members(p_company uuid, p_rules jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb := coalesce(p_rules, '{}'); lim uuid[]; d int := coalesce(nullif(r->>'days', '')::int, 365); t date := public.riyadh_today(); res jsonb;
  cities text[] := array(select lower(btrim(x)) from jsonb_array_elements_text(coalesce(r->'cities', '[]')) x where btrim(x) <> '');
  terrs uuid[] := array(select x::uuid from jsonb_array_elements_text(coalesce(r->'territories', '[]')) x);
  rfm text[] := array(select x from jsonb_array_elements_text(coalesce(r->'rfm', '[]')) x);
  itm uuid := nullif(r->>'item', '')::uuid; cat text := nullif(btrim(coalesce(r->>'category', '')), ''); con text := nullif(r->>'consent', '');
begin
  perform public.sx_mkt(p_company);
  if d not between 1 and 3660 then raise exception 'المدة من يوم إلى عشر سنوات'; end if;
  if con is not null and con not in ('email','sms','whatsapp','call') then raise exception 'قناة غير صحيحة'; end if;
  lim := public.branch_scope(p_company);
  with inv as (select s.party_id, s.date, s.subtotal, s.id from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and not s.is_opening and s.doc_type in ('invoice','debit')
                 and (lim is null or coalesce(s.branch_id = any(lim), false))),
    st as (select party_id, count(*) filter (where date > t - d) n, coalesce(sum(subtotal) filter (where date > t - d), 0) v, max(date) last_, min(date) first_, count(*) n_all, sum(subtotal) v_all from inv group by 1),
    sc as (select st.*, ntile(5) over (order by last_) rs, ntile(5) over (order by n_all) fs, ntile(5) over (order by v_all) ms from st),
    lb as (select sc.*, case when rs >= 4 and fs >= 4 then 'champions' when first_ > t - 30 then 'new' when rs <= 1 then 'lost' when rs <= 2 and fs >= 3 then 'at_risk'
                             when fs >= 4 then 'loyal' else 'promising' end lbl from sc),
    cn as (select c.party_id, c.channel, c.granted from public.consent_now(p_company) c),
    m as (select p.id, p.name, p.phone, p.email, p.city, p.territory_id, coalesce(lb.n, 0) n, coalesce(lb.v, 0) v, lb.last_, lb.lbl,
             (select jsonb_object_agg(cn.channel, cn.granted) from cn where cn.party_id = p.id) cons
            from public.parties p left join lb on lb.party_id = p.id
           where p.id in (select public.sx_cust_ids(p_company)) and coalesce(p.active, true) and p.name <> 'عميل نقدي'
             and (lim is null or lb.party_id is not null)
             and (cardinality(cities) = 0 or lower(btrim(coalesce(p.city, ''))) = any(cities))
             and (cardinality(terrs) = 0 or p.territory_id = any(terrs))
             and (nullif(r->>'min_orders', '') is null or coalesce(lb.n, 0) >= (r->>'min_orders')::int)
             and (nullif(r->>'max_orders', '') is null or coalesce(lb.n, 0) <= (r->>'max_orders')::int)
             and (nullif(r->>'min_value', '') is null or coalesce(lb.v, 0) >= (r->>'min_value')::numeric)
             and (nullif(r->>'max_value', '') is null or coalesce(lb.v, 0) <= (r->>'max_value')::numeric)
             and (nullif(r->>'active_within', '') is null or lb.last_ > t - (r->>'active_within')::int)
             and (nullif(r->>'lapsed_over', '') is null or (lb.last_ is not null and lb.last_ <= t - (r->>'lapsed_over')::int))
             and (cardinality(rfm) = 0 or lb.lbl = any(rfm))
             and (itm is null and cat is null or exists(select 1 from inv join public.sales_invoice_lines l on l.invoice_id = inv.id left join public.items i on i.id = l.item_id
                    where inv.party_id = p.id and inv.date > t - d and (itm is null or l.item_id = itm) and (cat is null or i.category = cat)))
             and (con is null or exists(select 1 from cn where cn.party_id = p.id and cn.channel = con and cn.granted)))
  select jsonb_build_object('count', (select count(*) from m), 'value', (select round(coalesce(sum(v), 0), 2) from m),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'phone', phone, 'email', email, 'city', city, 'territory', territory_id, 'orders', n, 'value', round(v, 2), 'last', last_, 'rfm', lbl, 'consent', coalesce(cons, '{}')) order by v desc, name)
      from (select * from m order by v desc, name limit 5000) z), '[]')) into res;
  return res;
end $$;
create or replace function public.seg_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare sid uuid := nullif(p->>'id', '')::uuid; cp uuid := nullif(p->>'campaign', '')::uuid;
begin
  perform public.sx_mkt(p_company);
  perform public.seg_members(p_company, p->'rules');   -- the rules must run
  if cp is not null and not exists(select 1 from public.marketing_campaigns where id = cp and company_id = p_company) then raise exception 'الحملة غير موجودة'; end if;
  if sid is null then
    insert into public.mkt_segments(company_id, name, rules, campaign_id, note) values (p_company, btrim(p->>'name'), coalesce(p->'rules', '{}'), cp, nullif(btrim(coalesce(p->>'note', '')), '')) returning id into sid;
  else
    update public.mkt_segments set name = btrim(p->>'name'), rules = coalesce(p->'rules', '{}'), campaign_id = cp, note = nullif(btrim(coalesce(p->>'note', '')), ''),
      active = coalesce((p->>'active')::boolean, active), updated_at = now() where id = sid and company_id = p_company;
    if not found then raise exception 'الشريحة غير موجودة'; end if;
  end if;
  return sid;
exception when unique_violation then raise exception 'اسم الشريحة مستخدم';
  when check_violation or not_null_violation then raise exception 'أدخل اسم الشريحة';
end $$;

-- events
create or replace function public.ev_code() returns text language sql volatile set search_path = public as $$
  select upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6))
$$;
create or replace function public.event_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare eid uuid := nullif(p->>'id', '')::uuid; cp uuid := nullif(p->>'campaign', '')::uuid; ow uuid := nullif(p->>'owner', '')::uuid;
begin
  perform public.sx_mkt(p_company);
  if cp is not null and not exists(select 1 from public.marketing_campaigns where id = cp and company_id = p_company) then raise exception 'الحملة غير موجودة'; end if;
  if ow is not null and not exists(select 1 from public.members where company_id = p_company and user_id = ow) then raise exception 'المسؤول ليس من مستخدمي المنشأة'; end if;
  if eid is null then
    insert into public.mkt_events(company_id, no, name, kind, starts, ends, at_time, venue, city, budget, spent, capacity, campaign_id, status, reg_public, intro, consent_text, owner_id)
    values (p_company, public.next_doc_no(p_company, 'EV'), btrim(p->>'name'), coalesce(p->>'kind', 'exhibition'), (p->>'starts')::date, coalesce(nullif(p->>'ends', '')::date, (p->>'starts')::date),
            nullif(p->>'at_time', ''), nullif(btrim(coalesce(p->>'venue', '')), ''), nullif(btrim(coalesce(p->>'city', '')), ''), nullif(p->>'budget', '')::numeric, coalesce(nullif(p->>'spent', '')::numeric, 0),
            nullif(p->>'capacity', '')::int, cp, coalesce(p->>'status', 'planned'), coalesce((p->>'reg_public')::boolean, false), nullif(btrim(coalesce(p->>'intro', '')), ''), nullif(btrim(coalesce(p->>'consent', '')), ''), ow)
    returning id into eid;
  else
    update public.mkt_events set name = btrim(p->>'name'), kind = coalesce(p->>'kind', kind), starts = (p->>'starts')::date, ends = coalesce(nullif(p->>'ends', '')::date, (p->>'starts')::date),
      at_time = nullif(p->>'at_time', ''), venue = nullif(btrim(coalesce(p->>'venue', '')), ''), city = nullif(btrim(coalesce(p->>'city', '')), ''), budget = nullif(p->>'budget', '')::numeric,
      spent = coalesce(nullif(p->>'spent', '')::numeric, 0), capacity = nullif(p->>'capacity', '')::int, campaign_id = cp, status = coalesce(p->>'status', status),
      reg_public = coalesce((p->>'reg_public')::boolean, reg_public), intro = nullif(btrim(coalesce(p->>'intro', '')), ''), consent_text = nullif(btrim(coalesce(p->>'consent', '')), ''), owner_id = ow
     where id = eid and company_id = p_company;
    if not found then raise exception 'الفعالية غير موجودة'; end if;
  end if;
  return eid;
exception when check_violation or not_null_violation or invalid_text_representation then raise exception 'راجع اسم الفعالية وتاريخيها (60 يوما على الأكثر) والوقت بصيغة 09:30 والسعة';
end $$;
-- one registration (staff or the public link): the same phone or e-mail in the event returns the first registration
create or replace function public.ev_reg_put(e public.mkt_events, p jsonb, p_src text) returns public.mkt_event_regs
language plpgsql security definer set search_path = public as $$
declare r public.mkt_event_regs; ph text := nullif(regexp_replace(coalesce(p->>'phone', ''), '[^0-9+]', '', 'g'), ''); em text := nullif(lower(btrim(coalesce(p->>'email', ''))), ''); i int := 0;
begin
  if length(btrim(coalesce(p->>'name', ''))) < 2 then raise exception 'اكتب الاسم'; end if;
  if ph is null and em is null then raise exception 'اكتب الجوال أو البريد'; end if;
  if ph is not null and ph !~ '^\+?[0-9]{8,16}$' then raise exception 'رقم الجوال غير صحيح'; end if;
  if em is not null and em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'البريد الإلكتروني غير صحيح'; end if;
  select * into r from public.mkt_event_regs x where x.event_id = e.id and x.status <> 'cancelled' and ((ph is not null and x.phone = ph) or (em is not null and x.email = em)) limit 1;
  if found then return r; end if;
  if e.capacity is not null and (select count(*) from public.mkt_event_regs x where x.event_id = e.id and x.status <> 'cancelled') >= e.capacity then raise exception 'اكتمل العدد'; end if;
  loop
    begin
      insert into public.mkt_event_regs(company_id, event_id, code, name, phone, email, org, job_title, city, party_id, source, interest, consent_at)
      values (e.company_id, e.id, public.ev_code(), left(btrim(p->>'name'), 120), ph, em, nullif(left(btrim(coalesce(p->>'org', '')), 120), ''), nullif(left(btrim(coalesce(p->>'job_title', '')), 80), ''),
              nullif(left(btrim(coalesce(p->>'city', '')), 60), ''), nullif(p->>'party', '')::uuid, p_src, nullif(left(btrim(coalesce(p->>'interest', '')), 500), ''),
              case when e.consent_text is not null and coalesce((p->>'consent')::boolean, false) then now() end) returning * into r;
      exit;
    exception when unique_violation then i := i + 1; if i > 5 then raise; end if;
    end;
  end loop;
  if r.consent_at is not null then
    insert into public.mkt_consents(company_id, reg_id, channel, granted, source, evidence, ip, by_user)
    select e.company_id, r.id, ch, true, 'event', left(e.consent_text, 500), case when p_src = 'public' then public.chat_ip() end, (select auth.uid()) from unnest(array['email','sms','whatsapp','call']) ch;
  end if;
  return r;
end $$;
create or replace function public.event_reg_add(p_event uuid, p jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare e public.mkt_events;
begin
  select * into e from public.mkt_events where id = p_event;
  if not found then raise exception 'الفعالية غير موجودة'; end if;
  perform public.sx_mkt(e.company_id);
  if e.status in ('done','cancelled') then raise exception 'الفعالية منتهية أو ملغاة'; end if;
  if nullif(p->>'party', '') is not null and not exists(select 1 from public.sx_cust_ids(e.company_id) x where x = (p->>'party')::uuid) then raise exception 'العميل غير موجود'; end if;
  return (public.ev_reg_put(e, p, case when p->>'source' = 'import' then 'import' else 'staff' end)).code;
end $$;
-- check-in at the door by the registration code (or the phone)
create or replace function public.event_checkin(p_event uuid, p_code text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare e public.mkt_events; r public.mkt_event_regs; c text := upper(btrim(coalesce(p_code, ''))); ph text := regexp_replace(coalesce(p_code, ''), '[^0-9+]', '', 'g');
begin
  select * into e from public.mkt_events where id = p_event;
  if not found then raise exception 'الفعالية غير موجودة'; end if;
  perform public.sx_mkt(e.company_id);
  select * into r from public.mkt_event_regs where event_id = p_event and status <> 'cancelled' and (code = c or (length(ph) >= 8 and phone = ph)) for update;
  if not found then raise exception 'لا يوجد تسجيل بهذا الرمز'; end if;
  if r.status = 'attended' then return jsonb_build_object('name', r.name, 'org', r.org, 'code', r.code, 'again', true, 'at', r.checked_in_at); end if;
  update public.mkt_event_regs set status = 'attended', checked_in_at = now(), checked_in_by = (select auth.uid()) where id = r.id;
  return jsonb_build_object('name', r.name, 'org', r.org, 'code', r.code, 'again', false);
end $$;
create or replace function public.event_reg_set(p_reg uuid, p_status text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.mkt_event_regs;
begin
  select * into r from public.mkt_event_regs where id = p_reg for update;
  if not found then raise exception 'التسجيل غير موجود'; end if;
  perform public.sx_mkt(r.company_id);
  if p_status not in ('registered','attended','no_show','cancelled') then raise exception 'حالة غير صحيحة'; end if;
  update public.mkt_event_regs set status = p_status, checked_in_at = case when p_status = 'attended' then coalesce(checked_in_at, now()) end,
    checked_in_by = case when p_status = 'attended' then coalesce(checked_in_by, (select auth.uid())) end where id = p_reg;
end $$;
-- follow-up: an opportunity per attendee (or per chosen registration) not yet followed, linked to the event's campaign
create or replace function public.event_followup(p_event uuid, p_regs uuid[] default null, p_owner uuid default null) returns int
language plpgsql security definer set search_path = public as $$
declare e public.mkt_events; r public.mkt_event_regs; lid uuid; n int := 0;
begin
  select * into e from public.mkt_events where id = p_event;
  if not found then raise exception 'الفعالية غير موجودة'; end if;
  perform public.sx_mkt(e.company_id);
  if p_owner is not null and not exists(select 1 from public.members where company_id = e.company_id and user_id = p_owner) then raise exception 'المسؤول ليس من مستخدمي المنشأة'; end if;
  for r in select * from public.mkt_event_regs where event_id = p_event and lead_id is null and status <> 'cancelled'
             and (case when p_regs is null then status = 'attended' else id = any(p_regs) end) order by created_at limit 1000 for update loop
    insert into public.crm_leads(company_id, title, party_id, prospect, contact_name, phone, email, source, stage, note, owner_id, campaign_id, consent_at, consent_text)
    values (e.company_id, left('متابعة ' || e.name || ': ' || coalesce(r.org, r.name), 200), r.party_id, coalesce(r.org, r.name), r.name, r.phone, r.email, 'exhibition', 'new',
            nullif(concat_ws(E'\n', r.interest, case when r.job_title is not null then 'المسمى: ' || r.job_title end, case when r.city is not null then 'المدينة: ' || r.city end), ''),
            coalesce(p_owner, e.owner_id, (select auth.uid())), e.campaign_id, r.consent_at, case when r.consent_at is not null then e.consent_text end)
    returning id into lid;
    update public.mkt_event_regs set lead_id = lid where id = r.id;
    n := n + 1;
  end loop;
  return n;
end $$;
create or replace function public.event_summary(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.sx_mkt(p_company);
  return coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'no', e.no, 'name', e.name, 'kind', e.kind, 'starts', e.starts, 'ends', e.ends, 'city', e.city, 'status', e.status, 'budget', e.budget, 'spent', e.spent,
      'capacity', e.capacity, 'reg', coalesce(x.reg, 0), 'att', coalesce(x.att, 0), 'leads', coalesce(x.leads, 0), 'won', coalesce(x.won, 0), 'revenue', coalesce(x.revenue, 0),
      'per_att', case when coalesce(x.att, 0) > 0 and e.spent > 0 then round(e.spent / x.att, 2) end) order by e.starts desc)
    from public.mkt_events e left join lateral (select count(*) filter (where r.status <> 'cancelled') reg, count(*) filter (where r.status = 'attended') att, count(r.lead_id) leads,
        count(*) filter (where l.stage = 'won') won, coalesce(sum(l.value) filter (where l.stage = 'won'), 0) revenue
      from public.mkt_event_regs r left join public.crm_leads l on l.id = r.lead_id where r.event_id = e.id) x on true
   where e.company_id = p_company), '[]');
end $$;
-- no sign-in: the event's public registration page
create or replace function public.event_reg_view(p_key text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare e public.mkt_events; c public.companies;
begin
  if coalesce(p_key, '') !~ '^[0-9a-f]{32}$' then return null; end if;
  select * into e from public.mkt_events where key = p_key and reg_public and status in ('planned','open') and ends >= public.riyadh_today();
  if not found or not public.module_on(e.company_id, 'sales') then return null; end if;
  select * into c from public.companies where id = e.company_id;
  return jsonb_build_object('company', c.name, 'company_en', c.name_en, 'logo', c.logo, 'name', e.name, 'kind', e.kind, 'starts', e.starts, 'ends', e.ends, 'at_time', e.at_time, 'venue', e.venue, 'city', e.city,
    'intro', e.intro, 'consent', e.consent_text, 'full', e.capacity is not null and (select count(*) from public.mkt_event_regs r where r.event_id = e.id and r.status <> 'cancelled') >= e.capacity);
end $$;
create or replace function public.event_reg_submit(p_key text, p jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare e public.mkt_events; v_ip text := public.chat_ip();
begin
  if coalesce(p_key, '') !~ '^[0-9a-f]{32}$' then raise exception 'التسجيل غير متاح'; end if;
  select * into e from public.mkt_events where key = p_key and reg_public and status in ('planned','open') and ends >= public.riyadh_today();
  if not found or not public.module_on(e.company_id, 'sales') then raise exception 'التسجيل غير متاح'; end if;
  if (select count(*) from public.mkt_hits where ip = v_ip and kind = 'event' and at > now() - interval '1 hour') >= 5 then raise exception 'طلبات كثيرة من هذا الجهاز، حاول لاحقا'; end if;
  if (select count(*) from public.mkt_hits where ref = e.id and kind = 'event' and at > now() - interval '1 day') >= 1000 then raise exception 'حاول لاحقا'; end if;
  if e.consent_text is not null and p ? 'consent' and jsonb_typeof(p->'consent') <> 'boolean' then raise exception 'قيمة غير صحيحة'; end if;
  delete from public.mkt_hits where at < now() - interval '1 day';
  insert into public.mkt_hits(ip, kind, ref) values (v_ip, 'event', e.id);
  -- a visitor never gets back someone else's code: the same phone or e-mail is told it is registered (the door also finds it by phone)
  if exists(select 1 from public.mkt_event_regs x where x.event_id = e.id and x.status <> 'cancelled'
             and ((nullif(regexp_replace(coalesce(p->>'phone', ''), '[^0-9+]', '', 'g'), '') is not null and x.phone = regexp_replace(coalesce(p->>'phone', ''), '[^0-9+]', '', 'g'))
               or (nullif(lower(btrim(coalesce(p->>'email', ''))), '') is not null and x.email = lower(btrim(coalesce(p->>'email', '')))))) then
    raise exception 'هذا الجوال أو البريد مسجل في الفعالية من قبل: عند الدخول يكفي رقم الجوال أو اسأل المنظّم'; end if;
  return (public.ev_reg_put(e, p - 'party', 'public')).code;
end $$;

-- ================= 7. rules, change log, the read-only guard, grants =================
do $$
declare t text; r text;
begin
  for t, r in values
    ('salesx_settings', 'company_id in (select public.my_cos())'),
    ('rebate_programs', 'company_id in (select public.perm_cos(''sales''))'),
    ('rebate_settlements', 'company_id in (select public.perm_cos(''sales'')) and party_id in (select p.id from public.parties p)'),
    ('sales_territories', 'company_id in (select public.perm_cos(''sales'')) and (company_id in (select public.unscoped_cos()) or branch_id is null or branch_id in (select public.scoped_branch_ids()))'),
    ('pos_parked', 'company_id in (select public.role_cos(array[''owner'',''admin'',''finance''])) or (user_id = (select auth.uid()) and company_id in (select public.perm_cos(''sales'')))'),
    ('pos_buttons', 'company_id in (select public.perm_cos(''sales''))'),
    ('sales_channels', 'company_id in (select public.perm_cos(''sales''))'),
    ('chan_exports', 'company_id in (select public.perm_cos(''sales''))'),
    ('mkt_events', 'company_id in (select public.perm_cos(''sales'')) or company_id in (select public.perm_cos(''mkt''))'),
    ('mkt_event_regs', 'event_id in (select e.id from public.mkt_events e)'),
    ('mkt_consents', '(company_id in (select public.perm_cos(''sales'')) or company_id in (select public.perm_cos(''mkt''))) and (party_id is null or party_id in (select p.id from public.parties p))'),
    ('mkt_segments', 'company_id in (select public.perm_cos(''sales'')) or company_id in (select public.perm_cos(''mkt''))'),
    ('mkt_unsub_keys', ''), ('mkt_hits', '') loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    if r <> '' then
      execute format('create policy %I on public.%I for select using (%s)', t || '_r', t, r);
      execute format('grant select on public.%I to authenticated', t); end if;
    if t not in ('mkt_hits','mkt_consents') then
      execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t); end if;
    if t in ('salesx_settings','rebate_programs','rebate_settlements','sales_territories','sales_channels','mkt_events','mkt_event_regs','mkt_segments') then
      execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t); end if;
  end loop;
end $$;
-- a customer's withdrawal is honoured even when the company is read-only after its subscription ended (0294): the consent record
-- is on the short list of what a read-only company still writes (added to whatever the list holds)
select public.c08_patch('public.ro_exempt()', array['}''::text[]', ',mkt_consents}''::text[]']);
-- the consent record is never changed or removed (a withdrawal is a new row)
create or replace function public.mkt_consents_keep() returns trigger language plpgsql set search_path = public as $$
begin
  if public.purging() then return old; end if;
  raise exception 'سجل الموافقات لا يُعدّل ولا يُحذف: أضف سطرا جديدا';
end $$;
create trigger mkt_consents_keep before update or delete on public.mkt_consents for each row execute function public.mkt_consents_keep();
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('salesx_get','salesx_set','rebate_save','rebate_progress','vol_price','rebate_customer','rebate_propose','rebate_decide',
      'territory_save','territory_assign','territory_auto','territory_report','pos_park','pos_park_take','pos_park_drop','pos_parked_list','pos_button_save','recipe_flag','recipe_costing','recipe_usage',
      'chan_save','chan_stock_file','chan_import','consent_set','consent_view','unsub_link','seg_members','seg_save','event_save','event_reg_add','event_checkin','event_reg_set','event_followup','event_summary',
      'rebate_rate','rebate_tiers_ok') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('unsub_view','unsub_set','event_reg_view','event_reg_submit') loop
    execute format('revoke all on function %s from public', f); execute format('grant execute on function %s to anon, authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('salesx_cfg','sx_cust_ids','sx_mkt','sx_pricer','rebate_base','vol_pct','party_territory_guard','terr_admin',
      'consent_now','ev_code','ev_reg_put','mkt_consents_keep') loop
    execute format('revoke all on function %s from public, anon, authenticated', f); end loop;
end $$;
drop function public.c08_patch(regprocedure, text[]);
notify pgrst, 'reload schema';
