-- 0200 — a fixed asset sold by one group company to its sister (IFRS 10 ¶B86(c)), was manual in 0142/0199.
-- The seller's gain (or loss) on the sale is not earned by the group: in the consolidated statements the asset stays at the seller's
-- carrying amount. The buyer then depreciates the higher price, so the gain is earned little by little as the asset is used:
--   G = the seller's gain = disposal amount − (cost − its accumulated depreciation), from the seller's disposed asset;
--   realised by a date = G × the buyer's accumulated depreciation ÷ (its cost − salvage), up to G;
--   balance sheet at a date: asset account − G, accumulated depreciation + realised, the profit lower by G − realised;
--   income statement of a period: the gain out in the period of the sale (4900, or 5900 for a loss), depreciation lower by what
--   was realised in the period.
-- The group owner links the seller's disposed asset to the buyer's asset; nothing in either company's books changes.
create table if not exists public.group_asset_ic (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.company_groups(id) on delete cascade,
  seller_asset uuid not null references public.fixed_assets(id) on delete cascade,
  buyer_asset uuid not null references public.fixed_assets(id) on delete cascade,
  note text check (note is null or length(note) <= 300),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (seller_asset), unique (buyer_asset)
);
create index if not exists group_asset_ic_group_id_fk on public.group_asset_ic(group_id);
alter table public.group_asset_ic enable row level security;
drop policy if exists group_asset_ic_read on public.group_asset_ic;
create policy group_asset_ic_read on public.group_asset_ic for select using (public.group_can(group_id));
revoke all on public.group_asset_ic from anon;
revoke insert, update, delete on public.group_asset_ic from authenticated;
grant select on public.group_asset_ic to authenticated;

-- each link's figures at a date (internal): gain, sale date, realised by p_at and by p_before, and the buyer's accounts
create or replace function public.group_fa_rows(p_group uuid, p_at date, p_before date)
returns table(id uuid, sold_on date, gain numeric, real_at numeric, real_before numeric, asset_account text, accum_account text, expense_account text)
language sql stable security definer set search_path = public as $$
  select g.id, s.disposed_on,
         s.disposal_amount - (s.cost - coalesce((select sum(d.amount) from public.asset_depreciation d where d.asset_id = s.id), 0)),
         r.ra, r.rb, b.asset_account, b.accum_account, b.expense_account
    from public.group_asset_ic g join public.fixed_assets s on s.id = g.seller_asset join public.fixed_assets b on b.id = g.buyer_asset
    cross join lateral (select
        case when p_at is null or p_at < s.disposed_on then 0 else round((s.disposal_amount - (s.cost - coalesce((select sum(d.amount) from public.asset_depreciation d where d.asset_id = s.id), 0)))
          * least(coalesce((select sum(d.amount) from public.asset_depreciation d where d.asset_id = b.id and d.period <= p_at), 0) / nullif(b.cost - b.salvage, 0), 1), 2) end ra,
        case when p_before is null or p_before < s.disposed_on then 0 else round((s.disposal_amount - (s.cost - coalesce((select sum(d.amount) from public.asset_depreciation d where d.asset_id = s.id), 0)))
          * least(coalesce((select sum(d.amount) from public.asset_depreciation d where d.asset_id = b.id and d.period <= p_before), 0) / nullif(b.cost - b.salvage, 0), 1), 2) end rb) r
   where g.group_id = p_group and s.status = 'disposed' and s.disposed_on is not null
$$;

create or replace function public.group_fa_link(p_group uuid, p_seller_asset uuid, p_buyer_asset uuid, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.fixed_assets; b public.fixed_assets; v uuid;
begin
  perform public.group_need(p_group);
  select * into s from public.fixed_assets where id = p_seller_asset;
  select * into b from public.fixed_assets where id = p_buyer_asset;
  if s.id is null or b.id is null or s.company_id = b.company_id
     or not exists(select 1 from public.companies where id = s.company_id and group_id = p_group) or not exists(select 1 from public.companies where id = b.company_id and group_id = p_group)
  then raise exception 'اختر أصلا باعته شركة وأصلا اشترته أختها في المجموعة'; end if;
  if s.status <> 'disposed' or s.disposal_amount is null then raise exception 'أصل البائع لم يُستبعد (يُباع) في دفاتره بعد'; end if;
  if b.acquire_date < s.disposed_on - 31 then raise exception 'تاريخ شراء أصل المشتري أقدم من تاريخ البيع'; end if;
  insert into public.group_asset_ic(group_id, seller_asset, buyer_asset, note) values (p_group, p_seller_asset, p_buyer_asset, nullif(btrim(coalesce(p_note, '')), ''))
  returning id into v;
  return v;
end $$;
create or replace function public.group_fa_unlink(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare g uuid;
begin
  select group_id into g from public.group_asset_ic where id = p_id;
  if g is null then raise exception 'السجل غير موجود'; end if;
  perform public.group_need(g);
  delete from public.group_asset_ic where id = p_id;
end $$;
create or replace function public.group_fa_list(p_group uuid, p_at date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.group_need(p_group);
  return coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'sold_on', s.disposed_on, 'seller_name', sc.name, 'buyer_name', bc.name, 'seller_asset', s.name, 'buyer_asset', b.name,
      'price', s.disposal_amount, 'gain', r.gain, 'realised', r.real_at, 'unrealised', r.gain - r.real_at, 'note', g.note) order by s.disposed_on desc)
    from public.group_asset_ic g join public.fixed_assets s on s.id = g.seller_asset join public.fixed_assets b on b.id = g.buyer_asset
    join public.companies sc on sc.id = s.company_id join public.companies bc on bc.id = b.company_id
    join public.group_fa_rows(p_group, p_at, null) r on r.id = g.id where g.group_id = p_group), '[]');
end $$;

-- the eliminations of 0199 plus the assets sold between sisters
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
  fa as (select f.* from public.group_fa_rows(p_group, p_to, (p_from - 1)) f where f.sold_on <= p_to),
  fax as (select case when f.gain >= 0 then '4900' else '5900' end code, f.gain adj from fa f where p_from is null or f.sold_on >= p_from
          union all select f.expense_account, -(f.real_at - f.real_before) from fa f
          union all select f.asset_account, -f.gain from fa f
          union all select f.accum_account, f.real_at from fa f),
  tot as (select x.code, x.adj from allx x union all select u.code, u.adj from upi u union all select y.code, y.adj from fax y)
  select t.code, sum(t.adj) from tot t group by t.code having sum(t.adj) <> 0
  union all
  select 'IC', -sum(x.adj) from allx x having abs(sum(x.adj)) >= 0.005
$$;

revoke all on function public.group_fa_rows(uuid, date, date), public.group_elims(uuid, date, date) from public, anon, authenticated;
revoke all on function public.group_fa_link(uuid, uuid, uuid, text), public.group_fa_unlink(uuid), public.group_fa_list(uuid, date) from public, anon;
grant execute on function public.group_fa_link(uuid, uuid, uuid, text), public.group_fa_unlink(uuid), public.group_fa_list(uuid, date) to authenticated;
notify pgrst, 'reload schema';
