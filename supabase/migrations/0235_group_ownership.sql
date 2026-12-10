-- 0235: group ownership, goodwill and non-controlling interest (owner's request 2026-12-10, after comparing with SAP Group Reporting).
-- The group owner records, for each subsidiary: the parent's ownership percentage, the acquisition date, the cost of the investment
-- (as held in the parent's books) and the subsidiary's net assets (fair value) at acquisition, in the presentation currency.
-- On consolidation (IFRS 10 ¶B86, IFRS 3 ¶32): the investment is eliminated against the parent's share of the subsidiary's equity at
-- acquisition; goodwill = cost − share × net assets at acquisition (a negative difference is a bargain purchase gain, IFRS 3 ¶34,
-- shown in equity here); non-controlling interest = the minority's share of the subsidiary's equity now (the proportionate-share
-- method, IFRS 3 ¶19), and its share of the period's profit is shown below the net profit (IFRS 10 ¶B94).
-- Limits stated on the screen: the subsidiary's profit is taken for the whole period even if it was acquired during it, goodwill is
-- not tested for impairment here, and a step acquisition or loss of control is booked by hand.

create table if not exists public.group_ownership (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.company_groups(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  pct numeric(7,4) not null check (pct > 0 and pct <= 100),
  acquired_on date,
  cost numeric(16,2) not null default 0 check (cost >= 0),
  net_assets numeric(16,2) not null default 0,
  note text check (length(note) <= 500),
  created_at timestamptz not null default now(),
  unique (group_id, company_id)
);
create index if not exists group_ownership_co on public.group_ownership(company_id);
alter table public.group_ownership enable row level security;
create policy group_ownership_all on public.group_ownership for all using (group_id in (select public.my_group_ids())) with check (group_id in (select public.my_group_ids()));
grant select, insert, update, delete on public.group_ownership to authenticated;
create or replace function public.group_ownership_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.companies c where c.id = new.company_id and c.group_id = new.group_id) then raise exception 'الشركة ليست في المجموعة'; end if;
  return new;
end $$;
drop trigger if exists group_ownership_guard on public.group_ownership;
create trigger group_ownership_guard before insert or update on public.group_ownership for each row execute function public.group_ownership_guard();
revoke all on function public.group_ownership_guard() from public, anon, authenticated;

alter function public.group_balance_sheet(uuid, date) rename to group_bs_fx;
alter function public.group_income_statement(uuid, date, date) rename to group_is_fx;
alter function public.group_trial_balance(uuid, date) rename to group_tb_fx;
revoke all on function public.group_bs_fx(uuid, date), public.group_is_fx(uuid, date, date), public.group_tb_fx(uuid, date) from public, anon, authenticated;

-- the ownership figures at a date, with each subsidiary's equity now (translated, from the consolidated balance sheet)
create or replace function public.group_nci_calc(p_group uuid, p_as_of date)
returns table(company_id uuid, pct numeric, cost numeric, net_assets numeric, e_now numeric)
language sql stable security definer set search_path = public as $$
  with base as (select * from public.group_bs_fx(p_group, p_as_of)),
  eq as (select k::uuid cid, sum(v::numeric) e from base b cross join lateral jsonb_each_text(b.by_company) as x(k, v) where b.section = 'equity' group by k)
  select o.company_id, o.pct / 100, o.cost, o.net_assets, coalesce(eq.e, 0)
    from public.group_ownership o left join eq on eq.cid = o.company_id
   where o.group_id = p_group and (o.acquired_on is null or o.acquired_on <= p_as_of)
$$;
revoke all on function public.group_nci_calc(uuid, date) from public, anon, authenticated;

create function public.group_balance_sheet(p_group uuid, p_as_of date)
returns table(section text, code text, name text, amount numeric, by_company jsonb, elim numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.group_need(p_group);
  return query
  with base as (select * from public.group_bs_fx(p_group, p_as_of)),
  c as (select * from public.group_nci_calc(p_group, p_as_of)),
  adj as (
    select 'asset'::text s, 'GW'::text cd, 'الشهرة'::text nm, c.company_id cid, greatest(c.cost - c.pct * c.net_assets, 0) v from c
    union all select 'asset', 'INV', 'استبعاد الاستثمار في الشركات التابعة', c.company_id, -c.cost from c
    union all select 'equity', 'SUBEQ', 'استبعاد حقوق ملكية الشركات التابعة (عند الاقتناء وحصة الأقلية)', c.company_id, -c.e_now + c.pct * (c.e_now - c.net_assets) from c
    union all select 'equity', 'NCI', 'حقوق الأقلية (الحصص غير المسيطرة)', c.company_id, (1 - c.pct) * c.e_now from c
    union all select 'equity', 'BPG', 'ربح الشراء بسعر مخفض', c.company_id, greatest(c.pct * c.net_assets - c.cost, 0) from c)
  select b.section, b.code, b.name, b.amount, b.by_company, b.elim from base b
  union all
  select a.s, a.cd, a.nm, round(sum(a.v), 2), '{}'::jsonb, round(sum(a.v), 2) from adj a group by a.s, a.cd, a.nm having abs(sum(a.v)) >= 0.005
  order by 1, 2 nulls last;
end $$;

create function public.group_income_statement(p_group uuid, p_from date, p_to date)
returns table(section text, code text, name text, amount numeric, by_company jsonb, elim numeric)
language plpgsql stable security definer set search_path = public as $$
declare nci numeric; np numeric;
begin
  perform public.group_need(p_group);
  select b.amount, (select coalesce(sum((1 - o.pct / 100) * coalesce((b.by_company->>o.company_id::text)::numeric, 0)), 0)
                      from public.group_ownership o where o.group_id = p_group and (o.acquired_on is null or o.acquired_on <= p_to))
    into np, nci from public.group_is_fx(p_group, p_from, p_to) b where b.section = 'net_profit';
  return query
  select * from public.group_is_fx(p_group, p_from, p_to)
  union all select 'nci', 'NCI', 'حصة الحصص غير المسيطرة من صافي الربح', round(nci, 2), '{}'::jsonb, 0::numeric where round(coalesce(nci, 0), 2) <> 0
  union all select 'parent', 'PAR', 'صافي الربح العائد لملاك الشركة الأم', round(coalesce(np, 0) - nci, 2), '{}'::jsonb, 0::numeric where round(coalesce(nci, 0), 2) <> 0
  order by 1 desc, 2;
end $$;

create function public.group_trial_balance(p_group uuid, p_as_of date)
returns table(code text, name text, debit numeric, credit numeric, by_company jsonb, elim numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.group_need(p_group);
  return query
  with adj as (select b.code, b.name, case when b.section = 'asset' then b.amount else -b.amount end dr
                 from public.group_balance_sheet(p_group, p_as_of) b where b.code in ('GW','INV','SUBEQ','NCI','BPG'))
  select * from public.group_tb_fx(p_group, p_as_of)
  union all select a.code, a.name, greatest(a.dr, 0), greatest(-a.dr, 0), '{}'::jsonb, a.dr from adj a
  order by 1;
end $$;

-- the ownership screen: each company of the group with its figures
create or replace function public.group_ownership_list(p_group uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.group_need(p_group);
  return coalesce((select jsonb_agg(jsonb_build_object('company_id', c.id, 'name', c.name, 'id', o.id, 'pct', o.pct, 'acquired_on', o.acquired_on, 'cost', o.cost, 'net_assets', o.net_assets, 'note', o.note) order by c.created_at)
    from public.companies c left join public.group_ownership o on o.company_id = c.id and o.group_id = p_group where c.group_id = p_group), '[]');
end $$;

revoke all on function public.group_balance_sheet(uuid, date), public.group_income_statement(uuid, date, date), public.group_trial_balance(uuid, date), public.group_ownership_list(uuid) from public, anon;
grant execute on function public.group_balance_sheet(uuid, date), public.group_income_statement(uuid, date, date), public.group_trial_balance(uuid, date), public.group_ownership_list(uuid) to authenticated;
notify pgrst, 'reload schema';
