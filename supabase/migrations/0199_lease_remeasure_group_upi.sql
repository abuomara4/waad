-- 0199 — (1) IFRS 16 lease remeasurement after a change of payments, term or rate (¶39–46), was manual in 0196;
--        (2) unrealised profit in a group company's inventory bought from a sister company (IFRS 10 ¶B86(c)), was manual in 0142.

-- ===== (1) lease remeasurement =====
-- A change is recorded from the first month not yet posted (k = months posted). The old lease is closed and a continuation lease
-- (cont = true, prev_id) carries on with the new payment, remaining term and rate:
--  · ¶45(c): the liability is remeasured = present value of the revised payments at a revised discount rate (the company's figure).
--  · ¶46(a): a modification that decreases the scope (a shorter remaining term) first reduces the right-of-use asset and the liability
--    in proportion (new remaining months ÷ old remaining months), the difference being a gain or a loss (4900 / 5900).
--  · ¶39 / ¶46(b): the rest of the change in the liability adjusts the right-of-use asset; if that would take the asset below zero,
--    the excess goes to profit or loss (¶39).
-- One entry on the change date: the old lease out (Dr 2650, Dr 1759, Cr 1750), the new one in (Dr 1750, Cr 2650) and the gain/loss.
-- In a continuation lease paid in advance, the payment at its first month is part of the liability (it is paid after the change).
alter table public.leases add column if not exists cont boolean not null default false;
alter table public.leases add column if not exists prev_id uuid references public.leases(id) on delete set null;
create index if not exists leases_prev_id_fk on public.leases(prev_id);

drop function if exists public.lease_schedule(numeric, int, int, numeric, boolean);
create or replace function public.lease_schedule(p_payment numeric, p_every int, p_months int, p_annual_pct numeric, p_advance boolean, p_include0 boolean default false)
returns table(m int, opening numeric, interest numeric, payment numeric, closing numeric) language plpgsql immutable set search_path = public as $$
declare r numeric := power(1 + coalesce(p_annual_pct, 0) / 100.0, 1.0 / 12) - 1; l0 numeric := 0; t int; bal numeric; i numeric; p numeric; k int; first numeric;
begin
  if p_payment <= 0 or p_every not in (1, 3, 6, 12) or p_months < 1 or p_months % p_every <> 0 then raise exception 'بيانات العقد غير صحيحة: المدة من مضاعفات دورية السداد'; end if;
  -- present value of the payments not paid at commencement (¶26); a continuation in advance counts its first payment too (paid later)
  for k in 0 .. p_months / p_every - 1 loop
    t := case when p_advance then k * p_every else (k + 1) * p_every end;
    if t > 0 or coalesce(p_include0, false) then l0 := l0 + p_payment / power(1 + r, t); end if;
  end loop;
  l0 := round(l0, 2); first := case when p_advance then p_payment else 0 end;
  bal := case when coalesce(p_include0, false) then l0 - first else l0 end;
  -- row 0: closing = the liability left after the payment at commencement; for a continuation, liability0 = closing + payment
  m := 0; opening := case when coalesce(p_include0, false) then l0 else 0 end; interest := 0; payment := first; closing := bal; return next;
  for k in 1 .. p_months loop
    i := round(bal * r, 2);
    p := case when (p_advance and k % p_every = 0 and k < p_months) or (not p_advance and k % p_every = 0) then p_payment else 0 end;
    if k = p_months then i := p - bal; end if;   -- the last month absorbs the rounding so the liability ends at zero
    m := k; opening := bal; interest := i; payment := p; closing := bal + i - p; bal := closing; return next;
  end loop;
end $$;

-- the same posting functions as 0196, reading the schedule of a continuation with its first payment inside the liability
create or replace function public.lease_run(p_company uuid, p_through date) returns int
language plpgsql security definer set search_path = public as $$
declare l public.leases; s record; per date; dep numeric; done numeric; jid uuid; n int := 0; lines jsonb;
begin
  perform public.require_fin(p_company, 'jepost');
  for l in select * from public.leases where company_id = p_company and status = 'active' and not exempt order by start_date loop
    for s in select * from public.lease_schedule(l.payment, l.every_months, l.months, l.rate_pct, l.advance, l.cont) where m > 0 order by m loop
      per := (l.start_date + make_interval(months => s.m) - interval '1 day')::date;
      exit when per > p_through;
      continue when exists(select 1 from public.lease_postings where lease_id = l.id and m = s.m and kind = 'month');
      select coalesce(sum(amount), 0) into done from public.lease_postings where lease_id = l.id and kind = 'month';
      dep := case when s.m = l.months then l.rou0 - done else round(l.rou0 / l.months, 2) end;
      lines := jsonb_build_array(jsonb_build_object('a', '5650', 'd', dep, 'cc', l.cost_center_id), jsonb_build_object('a', '1759', 'c', dep));
      if s.interest > 0 then lines := lines || jsonb_build_array(jsonb_build_object('a', '5810', 'd', s.interest, 'cc', l.cost_center_id), jsonb_build_object('a', '2650', 'c', s.interest)); end if;
      jid := public.post_journal(p_company, per, 'عقد إيجار ' || l.no || ' — الشهر ' || s.m, 'lease', l.id, lines);
      insert into public.lease_postings(lease_id, company_id, m, kind, amount, entry_id) values (l.id, p_company, s.m, 'month', dep, jid);
      n := n + 1;
    end loop;
  end loop;
  return n;
end $$;
create or replace function public.lease_pay(p_id uuid, p_m int, p_date date default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare l public.leases; amt numeric; jid uuid;
begin
  select * into l from public.leases where id = p_id;
  if not found then raise exception 'العقد غير موجود'; end if;
  perform public.require_fin(l.company_id, 'jepost');
  if l.status <> 'active' then raise exception 'العقد غير قائم'; end if;
  if exists(select 1 from public.lease_postings where lease_id = p_id and m = p_m and kind = 'pay') then raise exception 'سُجّلت هذه الدفعة من قبل'; end if;
  if l.exempt then
    if p_m < 0 or p_m >= l.months or p_m % l.every_months <> 0 then raise exception 'لا دفعة في هذا الشهر'; end if;
    amt := l.payment;
    jid := public.post_journal(l.company_id, coalesce(p_date, current_date), 'إيجار ' || l.no || ' — ' || l.name, 'lease', l.id,
      jsonb_build_array(jsonb_build_object('a', '5300', 'd', amt, 'cc', l.cost_center_id), jsonb_build_object('a', l.paid_from, 'c', amt)));
  else
    select s.payment into amt from public.lease_schedule(l.payment, l.every_months, l.months, l.rate_pct, l.advance, l.cont) s where s.m = p_m and (s.m > 0 or l.cont);
    if coalesce(amt, 0) <= 0 then raise exception 'لا دفعة في هذا الشهر'; end if;
    jid := public.post_journal(l.company_id, coalesce(p_date, current_date), 'سداد إيجار ' || l.no || ' — الشهر ' || p_m, 'lease', l.id,
      jsonb_build_array(jsonb_build_object('a', '2650', 'd', amt), jsonb_build_object('a', l.paid_from, 'c', amt)));
  end if;
  insert into public.lease_postings(lease_id, company_id, m, kind, amount, entry_id) values (p_id, l.company_id, p_m, 'pay', amt, jid);
  return jid;
end $$;
create or replace function public.lease_balances(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'je');
  return coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'liability', case when l.exempt or l.status = 'ended' then 0 else
      l.liability0 + coalesce((select sum(s.interest) from public.lease_schedule(l.payment, l.every_months, l.months, l.rate_pct, l.advance, l.cont) s where s.m > 0 and exists(select 1 from public.lease_postings x where x.lease_id = l.id and x.kind = 'month' and x.m = s.m)), 0)
      - coalesce((select sum(x.amount) from public.lease_postings x where x.lease_id = l.id and x.kind = 'pay'), 0) end,
    'carrying', case when l.exempt or l.status = 'ended' then 0 else l.rou0 - coalesce((select sum(x.amount) from public.lease_postings x where x.lease_id = l.id and x.kind = 'month'), 0) end,
    'months_done', (select count(*) from public.lease_postings x where x.lease_id = l.id and x.kind = 'month'),
    'paid', (select coalesce(jsonb_agg(x.m order by x.m), '[]') from public.lease_postings x where x.lease_id = l.id and x.kind = 'pay')))
    from public.leases l where l.company_id = p_company and l.status <> 'draft'), '[]');
end $$;
-- lease_end read the balances of an active lease only; kept as is (an ended lease now shows zero balances)

-- the figures of a change, without posting (the screen shows them before «ترحيل»)
create or replace function public.lease_remeasure_preview(p_id uuid, p_payment numeric, p_months_left int, p_rate numeric) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare l public.leases; b jsonb; k int; old_left int; liab numeric; carry numeric; ratio numeric := 1; dec_rou numeric := 0; dec_liab numeric := 0;
  l1 numeric; adj numeric; new_rou numeric; pl numeric; eff date; s record;
begin
  select * into l from public.leases where id = p_id;
  if not found then raise exception 'العقد غير موجود'; end if;
  perform public.require_fin(l.company_id, 'je');
  if l.status <> 'active' or l.exempt then raise exception 'إعادة القياس لعقد قائم غير معفى'; end if;
  if coalesce(p_payment, 0) <= 0 or coalesce(p_months_left, 0) < 1 or p_months_left > 600 or coalesce(p_rate, -1) < 0 or p_rate > 50 then raise exception 'أدخل الدفعة والمدة المتبقية والمعدل'; end if;
  if p_months_left % l.every_months <> 0 then raise exception 'المدة المتبقية من مضاعفات دورية السداد'; end if;
  select x into b from jsonb_array_elements(public.lease_balances(l.company_id)) x where x->>'id' = p_id::text;
  k := (b->>'months_done')::int; old_left := l.months - k;
  if old_left < 1 then raise exception 'انتهت مدة العقد'; end if;
  if k % l.every_months <> 0 then raise exception 'يبدأ التغيير من أول فترة سداد: رحّل الأشهر حتى نهاية الفترة الحالية'; end if;
  if exists(select 1 from public.lease_postings x where x.lease_id = l.id and x.kind = 'month' and x.m > k) then raise exception 'ترحيلات العقد غير متتابعة'; end if;
  -- every payment due before the change must be recorded (in advance: months < k; in arrears: months ≤ k)
  for s in select * from public.lease_schedule(l.payment, l.every_months, l.months, l.rate_pct, l.advance, l.cont) loop
    if s.payment > 0 and (s.m > 0 or l.cont) and ((l.advance and s.m < k) or (not l.advance and s.m <= k))
       and not exists(select 1 from public.lease_postings x where x.lease_id = l.id and x.kind = 'pay' and x.m = s.m) then
      raise exception 'سجّل الدفعات المستحقة قبل تاريخ التغيير أولا'; end if;
    if l.advance and s.m = k and k > 0 and exists(select 1 from public.lease_postings x where x.lease_id = l.id and x.kind = 'pay' and x.m = k) then
      raise exception 'سُددت دفعة هذه الفترة بالشروط القديمة: ابدأ التغيير من الفترة التالية'; end if;
  end loop;
  liab := (b->>'liability')::numeric; carry := (b->>'carrying')::numeric;
  eff := (l.start_date + make_interval(months => k))::date;
  if p_months_left < old_left then   -- ¶46(a): less scope → partial termination in proportion
    ratio := p_months_left::numeric / old_left;
    dec_rou := round(carry * (1 - ratio), 2); dec_liab := round(liab * (1 - ratio), 2);
  end if;
  select case when l.advance then s0.closing + s0.payment else s0.closing end into l1
    from public.lease_schedule(p_payment, l.every_months, p_months_left, p_rate, l.advance, true) s0 where s0.m = 0;
  adj := l1 - (liab - dec_liab);
  new_rou := carry - dec_rou + adj; pl := dec_liab - dec_rou;   -- pl > 0 = gain
  if new_rou < 0 then pl := pl - new_rou; new_rou := 0; end if;   -- ¶39: the asset stops at zero, the rest to profit or loss
  return jsonb_build_object('date', eff, 'months_done', k, 'old_left', old_left, 'liability', liab, 'carrying', carry, 'ratio', ratio,
    'dec_rou', dec_rou, 'dec_liab', dec_liab, 'new_liability', l1, 'adjust', adj, 'new_rou', new_rou, 'gain', pl);
end $$;

create or replace function public.lease_remeasure(p_id uuid, p_payment numeric, p_months_left int, p_rate numeric, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare l public.leases; x jsonb; acc numeric; lines jsonb; jid uuid; nid uuid; n int; pl numeric;
begin
  select * into l from public.leases where id = p_id for update;
  if not found then raise exception 'العقد غير موجود'; end if;
  perform public.require_fin(l.company_id, 'jepost');
  x := public.lease_remeasure_preview(p_id, p_payment, p_months_left, p_rate);
  acc := l.rou0 - (x->>'carrying')::numeric; pl := (x->>'gain')::numeric;
  lines := jsonb_build_array(jsonb_build_object('a', '1759', 'd', acc), jsonb_build_object('a', '1750', 'c', l.rou0));
  if (x->>'liability')::numeric <> 0 then lines := lines || jsonb_build_array(jsonb_build_object('a', '2650', 'd', (x->>'liability')::numeric)); end if;
  if (x->>'new_rou')::numeric > 0 then lines := lines || jsonb_build_array(jsonb_build_object('a', '1750', 'd', (x->>'new_rou')::numeric, 'cc', l.cost_center_id)); end if;
  lines := lines || jsonb_build_array(jsonb_build_object('a', '2650', 'c', (x->>'new_liability')::numeric));
  if pl > 0 then lines := lines || jsonb_build_array(jsonb_build_object('a', '4900', 'c', pl));
  elsif pl < 0 then lines := lines || jsonb_build_array(jsonb_build_object('a', '5900', 'd', -pl)); end if;
  jid := public.post_journal(l.company_id, (x->>'date')::date, 'إعادة قياس عقد إيجار ' || l.no || ' — ' || l.name, 'lease', l.id, lines);
  update public.leases set status = 'ended', ended_on = (x->>'date')::date, end_entry = jid where id = p_id;
  select count(*) + 1 into n from public.leases where company_id = l.company_id and no like split_part(l.no, '/', 1) || '/%';
  insert into public.leases(company_id, no, name, party_id, start_date, months, payment, every_months, advance, rate_pct, idc, exempt, cost_center_id, paid_from,
                            liability0, rou0, status, start_entry, note, cont, prev_id)
  values (l.company_id, split_part(l.no, '/', 1) || '/' || n, l.name, l.party_id, (x->>'date')::date, p_months_left, p_payment, l.every_months, l.advance, p_rate, 0, false,
          l.cost_center_id, l.paid_from, (x->>'new_liability')::numeric, (x->>'new_rou')::numeric, 'active', jid, nullif(btrim(coalesce(p_note, '')), ''), true, l.id)
  returning id into nid;
  return nid;
end $$;

revoke all on function public.lease_schedule(numeric, int, int, numeric, boolean, boolean), public.lease_run(uuid, date), public.lease_pay(uuid, int, date),
  public.lease_balances(uuid), public.lease_remeasure_preview(uuid, numeric, int, numeric), public.lease_remeasure(uuid, numeric, int, numeric, text) from public, anon;
grant execute on function public.lease_schedule(numeric, int, int, numeric, boolean, boolean), public.lease_run(uuid, date), public.lease_pay(uuid, int, date),
  public.lease_balances(uuid), public.lease_remeasure_preview(uuid, numeric, int, numeric), public.lease_remeasure(uuid, numeric, int, numeric, text) to authenticated;

-- ===== (2) unrealised profit in inventory bought from a sister company (IFRS 10 ¶B86(c)) =====
-- The group owner records, at a date, how much of the inventory a company still holds was bought from a sister (at the buyer's cost).
-- The profit in it = held × the seller's gross margin on its sales to that sister (Waad proposes it from the seller's books over the
-- last 12 months; the owner may change it). At a date the latest figure of each pair counts:
--   balance sheet: Dr 5100 cost of sales (through the period profit) / Cr 1300 inventory = the profit still unsold;
--   income statement of a period: cost of sales + (profit unsold at the end − profit unsold at the start), so profit eliminated last
--   period is recognised when the goods are sold.
create table if not exists public.group_upi (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.company_groups(id) on delete cascade,
  as_of date not null,
  seller uuid not null references public.companies(id) on delete cascade,
  buyer uuid not null references public.companies(id) on delete cascade,
  held numeric(14,2) not null check (held >= 0),
  margin_pct numeric(6,3) not null check (margin_pct between 0 and 100),
  note text check (note is null or length(note) <= 300),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (group_id, as_of, seller, buyer), check (seller <> buyer)
);
create index if not exists group_upi_seller_fk on public.group_upi(seller);
create index if not exists group_upi_buyer_fk on public.group_upi(buyer);
alter table public.group_upi enable row level security;
drop policy if exists group_upi_read on public.group_upi;
create policy group_upi_read on public.group_upi for select using (public.group_can(group_id));
revoke all on public.group_upi from anon;
revoke insert, update, delete on public.group_upi from authenticated;
grant select on public.group_upi to authenticated;

-- the seller's gross margin (%) on its sales to the buyer over the 12 months to p_to (null when it sold nothing)
create or replace function public.group_upi_margin(p_group uuid, p_seller uuid, p_buyer uuid, p_to date) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare rev numeric; cogs numeric;
begin
  perform public.group_need(p_group);
  select -sum(l.dr) filter (where l.type = 'rev'), sum(l.dr) filter (where l.code = '5100') into rev, cogs
    from public.group_ic_lines(p_group, (p_to - interval '12 months')::date, p_to) l
   where l.company_id = p_seller and l.other = p_buyer and l.src in ('sales', 'sales_return');
  if coalesce(rev, 0) <= 0 then return null; end if;
  return greatest(round((rev - coalesce(cogs, 0)) / rev * 100, 3), 0);
end $$;

create or replace function public.group_upi_set(p_group uuid, p_as_of date, p_seller uuid, p_buyer uuid, p_held numeric, p_margin numeric, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  perform public.group_need(p_group);
  if not exists(select 1 from public.companies where id = p_seller and group_id = p_group) or not exists(select 1 from public.companies where id = p_buyer and group_id = p_group)
     or p_seller = p_buyer then raise exception 'اختر شركتين مختلفتين من المجموعة'; end if;
  if p_as_of is null or coalesce(p_held, -1) < 0 or coalesce(p_margin, -1) < 0 or p_margin > 100 then raise exception 'أدخل التاريخ والمخزون المتبقي ونسبة الربح'; end if;
  insert into public.group_upi(group_id, as_of, seller, buyer, held, margin_pct, note) values (p_group, p_as_of, p_seller, p_buyer, round(p_held, 2), p_margin, nullif(btrim(coalesce(p_note, '')), ''))
  on conflict (group_id, as_of, seller, buyer) do update set held = excluded.held, margin_pct = excluded.margin_pct, note = excluded.note
  returning id into v;
  return v;
end $$;
create or replace function public.group_upi_delete(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare g uuid;
begin
  select group_id into g from public.group_upi where id = p_id;
  if g is null then raise exception 'السجل غير موجود'; end if;
  perform public.group_need(g);
  delete from public.group_upi where id = p_id;
end $$;
-- the profit still unsold at a date: the latest figure of each pair on or before it (internal)
create or replace function public.group_upi_at(p_group uuid, p_at date) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(round(u.held * u.margin_pct / 100, 2)), 0) from (
    select distinct on (seller, buyer) held, margin_pct from public.group_upi
     where group_id = p_group and p_at is not null and as_of <= p_at order by seller, buyer, as_of desc) u
$$;

create or replace function public.group_elims(p_group uuid, p_from date, p_to date) returns table(code text, adj numeric)
language sql stable security definer set search_path = public as $$
  with l as (select * from public.group_ic_lines(p_group, p_from, p_to)),
  el as (select l.code, -sum(l.dr) adj from l
          where (l.type = 'rev' and l.src in ('sales','sales_return')) or (l.type = 'exp' and l.src in ('purchase','purchase_return')) or l.code in ('1200','2100')
          group by l.code),
  r as (select coalesce(-sum(l.dr) filter (where l.type = 'rev' and l.src in ('sales','sales_return')), 0)
             - coalesce(sum(l.dr) filter (where l.type = 'exp' and l.src in ('purchase','purchase_return')), 0) rest from l),
  allx as (select el.code, el.adj from el union all select '5100', -r.rest from r where r.rest <> 0),
  upi as (select '5100'::text code, public.group_upi_at(p_group, p_to) - public.group_upi_at(p_group, (p_from - 1)) adj
          union all select '1300', -public.group_upi_at(p_group, p_to)),
  tot as (select x.code, x.adj from allx x union all select u.code, u.adj from upi u)
  select t.code, sum(t.adj) from tot t group by t.code having sum(t.adj) <> 0
  union all
  select 'IC', -sum(x.adj) from allx x having abs(sum(x.adj)) >= 0.005
$$;

-- the figures for the screen: each pair's latest record at the date, the margin Waad proposes and the profit eliminated
create or replace function public.group_upi_list(p_group uuid, p_at date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.group_need(p_group);
  return jsonb_build_object('total', public.group_upi_at(p_group, p_at), 'rows', coalesce((select jsonb_agg(jsonb_build_object('id', u.id, 'as_of', u.as_of, 'seller', u.seller, 'buyer', u.buyer,
      'seller_name', s.name, 'buyer_name', b.name, 'held', u.held, 'margin_pct', u.margin_pct, 'profit', round(u.held * u.margin_pct / 100, 2), 'note', u.note,
      'current', u.id = (select x.id from public.group_upi x where x.group_id = p_group and x.seller = u.seller and x.buyer = u.buyer and x.as_of <= p_at order by x.as_of desc limit 1))
      order by u.as_of desc, s.name, b.name)
    from public.group_upi u join public.companies s on s.id = u.seller join public.companies b on b.id = u.buyer where u.group_id = p_group and u.as_of <= p_at), '[]'));
end $$;

revoke all on function public.group_upi_at(uuid, date), public.group_elims(uuid, date, date) from public, anon, authenticated;
revoke all on function public.group_upi_margin(uuid, uuid, uuid, date), public.group_upi_set(uuid, date, uuid, uuid, numeric, numeric, text), public.group_upi_delete(uuid),
  public.group_upi_list(uuid, date) from public, anon;
grant execute on function public.group_upi_margin(uuid, uuid, uuid, date), public.group_upi_set(uuid, date, uuid, uuid, numeric, numeric, text), public.group_upi_delete(uuid),
  public.group_upi_list(uuid, date) to authenticated;

notify pgrst, 'reload schema';
