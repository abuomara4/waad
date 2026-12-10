-- 0236: group ownership, second stage (owner's request 2026-12-10: no manual consolidation entries). Builds on 0235:
-- * a subsidiary is consolidated only while controlled: its profit counts from the acquisition date and up to the loss of control
--   (IFRS 10 ¶20, ¶B88), and its balances leave the balance sheet once control is lost; inter-company transactions outside the
--   control period are not eliminated (they were with an outside party then);
-- * goodwill impairment by date (IAS 36 ¶124: never reversed) reduces goodwill and is an expense of its period;
-- * step acquisition (IFRS 3 ¶42): the interest held before control is remeasured at fair value, the gain is profit of the
--   acquisition period, and goodwill = consideration + fair value of the previous interest − share × net assets;
-- * changes in ownership while control stays (IFRS 10 ¶23): an equity transaction — the parent's own gain or loss on such a sale
--   is taken out of the consolidated profit, and the non-controlling interest follows the new percentage;
-- * loss of control (IFRS 10 ¶25, ¶B98): the consolidated gain = proceeds + fair value of the interest kept + non-controlling interest
--   − (net assets + goodwill); the parent's books already hold their own gain (proceeds − cost sold), so the difference is booked as
--   a consolidation adjustment, and the interest kept is remeasured to fair value. (Later equity accounting of an associate, IAS 28,
--   is not done here.)
-- All amounts are in the presentation currency (0229).

alter table public.group_ownership add column if not exists prior_fv numeric(16,2) check (prior_fv is null or prior_fv >= 0);
alter table public.group_ownership add column if not exists prior_carrying numeric(16,2) check (prior_carrying is null or prior_carrying >= 0);
alter table public.group_ownership add column if not exists lost_on date;
alter table public.group_ownership add column if not exists proceeds numeric(16,2) check (proceeds is null or proceeds >= 0);
alter table public.group_ownership add column if not exists retained_fv numeric(16,2) check (retained_fv is null or retained_fv >= 0);
alter table public.group_ownership add column if not exists retained_cost numeric(16,2) check (retained_cost is null or retained_cost >= 0);
alter table public.group_ownership drop constraint if exists group_ownership_lost_check;
alter table public.group_ownership add constraint group_ownership_lost_check check (lost_on is null or acquired_on is null or lost_on >= acquired_on);

create table if not exists public.group_ownership_changes (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.company_groups(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  date date not null,
  pct_after numeric(7,4) not null check (pct_after > 0 and pct_after <= 100),
  consideration numeric(16,2) not null default 0,   -- paid (+) when buying more, received (−) when selling
  cost_change numeric(16,2) not null default 0,     -- change of the investment in the parent's books (+ paid, − cost sold)
  note text check (length(note) <= 500),
  created_at timestamptz not null default now()
);
create table if not exists public.group_gw_impairments (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.company_groups(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  date date not null,
  amount numeric(16,2) not null check (amount > 0),
  note text check (length(note) <= 500),
  created_at timestamptz not null default now()
);
create index if not exists group_ownership_changes_g on public.group_ownership_changes(group_id, company_id, date);
create index if not exists group_ownership_changes_co on public.group_ownership_changes(company_id);
create index if not exists group_gw_impairments_g on public.group_gw_impairments(group_id, company_id, date);
create index if not exists group_gw_impairments_co on public.group_gw_impairments(company_id);
alter table public.group_ownership_changes enable row level security;
alter table public.group_gw_impairments enable row level security;
create policy group_ownership_changes_all on public.group_ownership_changes for all using (group_id in (select public.my_group_ids())) with check (group_id in (select public.my_group_ids()));
create policy group_gw_impairments_all on public.group_gw_impairments for all using (group_id in (select public.my_group_ids())) with check (group_id in (select public.my_group_ids()));
grant select, insert, update, delete on public.group_ownership_changes, public.group_gw_impairments to authenticated;
create or replace function public.group_events_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.group_ownership o where o.group_id = new.group_id and o.company_id = new.company_id) then raise exception 'سجّل الشركة شركة تابعة أولا'; end if;
  return new;
end $$;
drop trigger if exists group_events_guard on public.group_ownership_changes;
create trigger group_events_guard before insert or update on public.group_ownership_changes for each row execute function public.group_events_guard();
drop trigger if exists group_events_guard on public.group_gw_impairments;
create trigger group_events_guard before insert or update on public.group_gw_impairments for each row execute function public.group_events_guard();
revoke all on function public.group_events_guard() from public, anon, authenticated;

-- the parent's percentage in a subsidiary on a date (0 before acquisition and from the loss of control)
create or replace function public.group_pct_at(p_group uuid, p_company uuid, p_date date) returns numeric
language sql stable security definer set search_path = public as $$
  select case when o.id is null then null
              when (o.acquired_on is not null and p_date < o.acquired_on) or (o.lost_on is not null and p_date >= o.lost_on) then 0
              else coalesce((select c.pct_after from public.group_ownership_changes c where c.group_id = p_group and c.company_id = p_company and c.date <= p_date order by c.date desc, c.created_at desc limit 1), o.pct) / 100 end
    from (select 1) z left join public.group_ownership o on o.group_id = p_group and o.company_id = p_company
$$;

-- inter-company lines only while both companies are in the group's control (outside it they were an outside party)
create or replace function public.group_ic_lines(p_group uuid, p_from date, p_to date)
returns table(company_id uuid, other uuid, src text, code text, type text, dr numeric)
language sql stable security definer set search_path = public as $$
  with en as (
    select e.id, e.company_id, e.date, coalesce(o.source, e.source) src, coalesce(o.source_id, e.source_id) sid
      from public.journal_entries e join public.companies c on c.id = e.company_id and c.group_id = p_group
      left join public.journal_entries o on o.id = e.reverses
     where e.date <= p_to and (p_from is null or e.date >= p_from)),
  ic as (
    select en.id, en.company_id, en.src, en.date, p.group_company_id other from en
      join public.parties p on p.id = case
        when en.src = 'sales' then (select s.party_id from public.sales_invoices s where s.id = en.sid)
        when en.src = 'purchase' then (select b.party_id from public.purchase_bills b where b.id = en.sid)
        when en.src in ('receipt','payment') then (select y.party_id from public.payments y where y.id = en.sid)
        when en.src in ('sales_return','purchase_return') then (select n.party_id from public.credit_notes n where n.id = en.sid) end
      join public.companies oc on oc.id = p.group_company_id and oc.group_id = p_group and oc.id <> en.company_id)
  select ic.company_id, ic.other, ic.src, l.account_code, a.type, l.debit - l.credit
    from ic join public.journal_lines l on l.entry_id = ic.id
    join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
   where coalesce(public.group_pct_at(p_group, ic.company_id, ic.date), 1) > 0 and coalesce(public.group_pct_at(p_group, ic.other, ic.date), 1) > 0
     and (p_from is not null or (coalesce(public.group_pct_at(p_group, ic.company_id, p_to), 1) > 0 and coalesce(public.group_pct_at(p_group, ic.other, p_to), 1) > 0))
$$;
revoke all on function public.group_pct_at(uuid, uuid, date), public.group_ic_lines(uuid, date, date) from public, anon, authenticated;

-- each subsidiary's figures at a date
drop function if exists public.group_nci_calc(uuid, date);
create function public.group_nci_calc(p_group uuid, p_as_of date)
returns table(company_id uuid, pct_acq numeric, pct numeric, cost_total numeric, gw numeric, imp numeric, e_now numeric, bpg numeric, stepg numeric, in_ctrl boolean,
              retained_adj numeric)
language sql stable security definer set search_path = public as $$
  with base as (select * from public.group_bs_fx(p_group, p_as_of)),
  eq as (select k::uuid cid, sum(v::numeric) e from base b cross join lateral jsonb_each_text(b.by_company) as x(k, v) where b.section = 'equity' group by k)
  select o.company_id, o.pct / 100,
         coalesce(public.group_pct_at(p_group, o.company_id, p_as_of), 0),
         o.cost + coalesce(o.prior_carrying, 0) + coalesce((select sum(c.cost_change) from public.group_ownership_changes c where c.group_id = p_group and c.company_id = o.company_id and c.date <= p_as_of), 0),
         greatest(o.cost + coalesce(o.prior_fv, 0) - o.pct / 100 * o.net_assets, 0),
         coalesce((select sum(i.amount) from public.group_gw_impairments i where i.group_id = p_group and i.company_id = o.company_id and i.date <= p_as_of), 0),
         coalesce(eq.e, 0),
         greatest(o.pct / 100 * o.net_assets - o.cost - coalesce(o.prior_fv, 0), 0),
         coalesce(o.prior_fv, 0) - coalesce(o.prior_carrying, 0),
         (o.acquired_on is null or o.acquired_on <= p_as_of) and (o.lost_on is null or o.lost_on > p_as_of),
         case when o.lost_on is not null and o.lost_on <= p_as_of then coalesce(o.retained_fv, 0) - coalesce(o.retained_cost, 0) else 0 end
    from public.group_ownership o left join eq on eq.cid = o.company_id
   where o.group_id = p_group and (o.acquired_on is null or o.acquired_on <= p_as_of)
$$;
revoke all on function public.group_nci_calc(uuid, date) from public, anon, authenticated;

-- take companies out of a set of statement rows (by_company) — used for companies not controlled on the date
create or replace function public.group_strip(p_byc jsonb, p_out uuid[]) returns jsonb language sql immutable set search_path = public as $$
  select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) from jsonb_each(coalesce(p_byc, '{}')) as e(k, v) where not (k::uuid = any(coalesce(p_out, '{}')))
$$;
create or replace function public.group_out_at(p_group uuid, p_as_of date) returns uuid[] language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(o.company_id), '{}') from public.group_ownership o
   where o.group_id = p_group and ((o.acquired_on is not null and o.acquired_on > p_as_of) or (o.lost_on is not null and o.lost_on <= p_as_of))
$$;
revoke all on function public.group_strip(jsonb, uuid[]), public.group_out_at(uuid, date) from public, anon, authenticated;

create or replace function public.group_balance_sheet(p_group uuid, p_as_of date)
returns table(section text, code text, name text, amount numeric, by_company jsonb, elim numeric)
language plpgsql stable security definer set search_path = public as $$
declare out_ uuid[];
begin
  perform public.group_need(p_group);
  out_ := public.group_out_at(p_group, p_as_of);   -- not yet acquired, or control lost: not in the balance sheet
  return query
  with base as (select b.section, b.code, b.name, b.amount, public.group_strip(b.by_company, out_) byc, b.elim from public.group_bs_fx(p_group, p_as_of) b),
  c as (select * from public.group_nci_calc(p_group, p_as_of) x where x.in_ctrl),
  r as (select * from public.group_nci_calc(p_group, p_as_of) x where not x.in_ctrl and x.retained_adj <> 0),
  rows_ as (
    select 'asset'::text s, 'GW'::text cd, 'الشهرة (بعد هبوط القيمة)'::text nm, coalesce(sum(c.gw - c.imp), 0) v from c
    union all select 'asset', 'INV', 'استبعاد الاستثمار في الشركات التابعة', -coalesce(sum(c.cost_total), 0) from c
    union all select 'equity', 'NCI', 'حقوق الأقلية (الحصص غير المسيطرة)', coalesce(sum((1 - c.pct) * c.e_now), 0) from c
    union all select 'equity', 'BPG', 'ربح الشراء بسعر مخفض', coalesce(sum(c.bpg), 0) from c
    union all select 'equity', 'STEPG', 'ربح إعادة قياس الحصة السابقة عند الاقتناء', coalesce(sum(c.stepg), 0) from c
    union all select 'equity', 'GWI', 'هبوط قيمة الشهرة', -coalesce(sum(c.imp), 0) from c
    union all select 'asset', 'RETFV', 'إعادة قياس الحصة المتبقية بالقيمة العادلة', coalesce(sum(r.retained_adj), 0) from r
    union all select 'equity', 'RETFV', 'ربح إعادة قياس الحصة المتبقية بعد فقد السيطرة', coalesce(sum(r.retained_adj), 0) from r),
  -- the balancing figure: the subsidiaries' equity at acquisition and the effect of ownership changes leave the group's equity
  -- (assets added − equity rows added, so the balance sheet stays balanced by construction)
  subeq as (select coalesce(sum(x.v) filter (where x.s = 'asset' and x.cd <> 'RETFV'), 0) - coalesce(sum(x.v) filter (where x.s = 'equity' and x.cd <> 'RETFV'), 0) v from rows_ x)
  select b.section, b.code, b.name, case when b.code = 'IC' then b.amount else public.group_fx_sum(b.byc) + coalesce(b.elim, 0) end, b.byc, b.elim
    from base b where b.code = 'IC' or b.byc <> '{}'::jsonb or coalesce(b.elim, 0) <> 0
  union all
  select x.s, x.cd, x.nm, round(x.v, 2), '{}'::jsonb, round(x.v, 2) from rows_ x where abs(x.v) >= 0.005
  union all
  select 'equity', 'SUBEQ', 'استبعاد حقوق ملكية الشركات التابعة عند الاقتناء وأثر تغيّر الملكية', round(s.v, 2), '{}'::jsonb, round(s.v, 2) from subeq s where abs(s.v) >= 0.005
  order by 1, 2 nulls last;
end $$;

-- profit: each subsidiary only while controlled; the minority's share segment by segment; consolidation adjustments of the period
create or replace function public.group_income_statement(p_group uuid, p_from date, p_to date)
returns table(section text, code text, name text, amount numeric, by_company jsonb, elim numeric)
language plpgsql stable security definer set search_path = public as $$
declare o record; rm jsonb := '{}'; nci numeric := 0; adj numeric; imp numeric := 0; stepg numeric := 0; ownpl numeric := 0; dec numeric := 0;
        pts date[]; i int; s date; e date; p numeric; x record; lst record; npc numeric; k text; cid text;
begin
  perform public.group_need(p_group);
  for o in select * from public.group_ownership g where g.group_id = p_group loop
    cid := o.company_id::text;
    -- the period cut at acquisition, ownership changes and the loss of control
    select array_agg(d order by d) into pts from (select distinct d from unnest(array[p_from, o.acquired_on, o.lost_on]
       || coalesce((select array_agg(c.date) from public.group_ownership_changes c where c.group_id = p_group and c.company_id = o.company_id), '{}'::date[])) d
       where d is not null and d >= p_from and d <= p_to) z;
    for i in 1 .. coalesce(array_length(pts, 1), 0) loop
      s := pts[i]; e := coalesce(pts[i + 1] - 1, p_to);
      if e < s then continue; end if;
      p := coalesce(public.group_pct_at(p_group, o.company_id, s), 0);
      if p = 0 then   -- not controlled in this segment: its lines leave the consolidated profit (rm[line][company])
        for x in select * from public.group_is_fx(p_group, s, e) loop
          npc := coalesce((x.by_company->>cid)::numeric, 0);
          if npc <> 0 then
            k := coalesce(x.code, x.section);
            rm := jsonb_set(rm, array[k], coalesce(rm->k, '{}'::jsonb) || jsonb_build_object(cid, coalesce((rm->k->>cid)::numeric, 0) + npc));
          end if;
        end loop;
      else
        select coalesce((x2.by_company->>cid)::numeric, 0) into npc from public.group_is_fx(p_group, s, e) x2 where x2.section = 'net_profit';
        nci := nci + (1 - p) * coalesce(npc, 0);
      end if;
    end loop;
    imp := imp + coalesce((select sum(m.amount) from public.group_gw_impairments m where m.group_id = p_group and m.company_id = o.company_id and m.date between p_from and p_to), 0);
    if o.acquired_on between p_from and p_to then stepg := stepg + coalesce(o.prior_fv, 0) - coalesce(o.prior_carrying, 0); end if;
    -- a sale while control stays is an equity transaction: the parent's own gain (received − cost sold) leaves the profit
    ownpl := ownpl - coalesce((select sum(c.cost_change - c.consideration) from public.group_ownership_changes c
                                where c.group_id = p_group and c.company_id = o.company_id and c.date between p_from and p_to), 0);
    -- loss of control: consolidated gain − the parent's own gain = (kept interest at fair value − its cost) − share × equity
    --   − goodwill + impairments already expensed + the investment's cost (IFRS 10 ¶B98)
    if o.lost_on between p_from and p_to then
      select * into lst from public.group_nci_calc(p_group, o.lost_on - 1) l where l.company_id = o.company_id;
      if found then
        dec := dec + coalesce(o.retained_fv, 0) - coalesce(o.retained_cost, 0) - lst.pct * lst.e_now - lst.gw + lst.imp + lst.cost_total;
      end if;
    end if;
  end loop;
  adj := -imp + stepg + ownpl + dec;
  return query
  with b as (select * from public.group_is_fx(p_group, p_from, p_to)),
  b2 as (select b.section, b.code, b.name, b.elim,
                b.amount - coalesce((select sum(v::numeric) from jsonb_each_text(coalesce(rm->coalesce(b.code, b.section), '{}')) as y(kk, v)), 0) amt,
                coalesce((select jsonb_object_agg(z.kk, z.v::numeric - coalesce((rm->coalesce(b.code, b.section)->>z.kk)::numeric, 0)) from jsonb_each_text(b.by_company) as z(kk, v)), '{}'::jsonb) byc
           from b)
  select b2.section, b2.code, b2.name, case when b2.section = 'net_profit' then b2.amt + adj else b2.amt end, b2.byc, b2.elim from b2
   where b2.section = 'net_profit' or abs(b2.amt) >= 0.005 or coalesce(b2.elim, 0) <> 0
  union all select 'adjust', 'GWI', 'هبوط قيمة الشهرة', round(-imp, 2), '{}'::jsonb, 0::numeric where imp <> 0
  union all select 'adjust', 'STEPG', 'ربح إعادة قياس الحصة السابقة عند الاقتناء', round(stepg, 2), '{}'::jsonb, 0::numeric where stepg <> 0
  union all select 'adjust', 'OWNPL', 'استبعاد ربح بيع حصة دون فقد السيطرة (معاملة حقوق ملكية)', round(ownpl, 2), '{}'::jsonb, 0::numeric where ownpl <> 0
  union all select 'adjust', 'DEC', 'تسوية ربح فقد السيطرة على شركة تابعة', round(dec, 2), '{}'::jsonb, 0::numeric where dec <> 0
  union all select 'nci', 'NCI', 'حصة الحصص غير المسيطرة من صافي الربح', round(nci, 2), '{}'::jsonb, 0::numeric where round(nci, 2) <> 0
  union all select 'parent', 'PAR', 'صافي الربح العائد لملاك الشركة الأم', round((select x2.amt from b2 x2 where x2.section = 'net_profit') + adj - nci, 2), '{}'::jsonb, 0::numeric
   where round(nci, 2) <> 0 or adj <> 0
  order by 1 desc, 2;
end $$;

create or replace function public.group_trial_balance(p_group uuid, p_as_of date)
returns table(code text, name text, debit numeric, credit numeric, by_company jsonb, elim numeric)
language plpgsql stable security definer set search_path = public as $$
declare out_ uuid[];
begin
  perform public.group_need(p_group);
  out_ := public.group_out_at(p_group, p_as_of);
  return query
  with t as (select x.code, x.name, public.group_strip(x.by_company, out_) byc, x.elim, x.debit, x.credit from public.group_tb_fx(p_group, p_as_of) x),
  adj as (select b.code, b.name, case when b.section = 'asset' then b.amount else -b.amount end dr
            from public.group_balance_sheet(p_group, p_as_of) b where b.code in ('GW','INV','SUBEQ','NCI','BPG','STEPG','GWI','RETFV'))
  select t.code, t.name,
         case when t.code = 'IC' then t.debit else greatest(public.group_fx_sum(t.byc) + coalesce(t.elim, 0), 0) end,
         case when t.code = 'IC' then t.credit else greatest(-(public.group_fx_sum(t.byc) + coalesce(t.elim, 0)), 0) end, t.byc, t.elim
    from t where t.code = 'IC' or t.byc <> '{}'::jsonb or coalesce(t.elim, 0) <> 0
  union all select a.code, a.name, greatest(sum(a.dr), 0), greatest(-sum(a.dr), 0), '{}'::jsonb, sum(a.dr) from adj a group by a.code, a.name
  order by 1;
end $$;

create or replace function public.group_ownership_list(p_group uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.group_need(p_group);
  return jsonb_build_object(
    'companies', coalesce((select jsonb_agg(jsonb_build_object('company_id', c.id, 'name', c.name, 'id', o.id, 'pct', o.pct, 'acquired_on', o.acquired_on, 'cost', o.cost, 'net_assets', o.net_assets,
        'note', o.note, 'prior_fv', o.prior_fv, 'prior_carrying', o.prior_carrying, 'lost_on', o.lost_on, 'proceeds', o.proceeds, 'retained_fv', o.retained_fv, 'retained_cost', o.retained_cost,
        'pct_now', case when o.id is not null then round(100 * public.group_pct_at(p_group, c.id, public.riyadh_today()), 4) end) order by c.created_at)
      from public.companies c left join public.group_ownership o on o.company_id = c.id and o.group_id = p_group where c.group_id = p_group), '[]'),
    'changes', coalesce((select jsonb_agg(to_jsonb(x) order by x.date) from public.group_ownership_changes x where x.group_id = p_group), '[]'),
    'impairments', coalesce((select jsonb_agg(to_jsonb(x) order by x.date) from public.group_gw_impairments x where x.group_id = p_group), '[]'));
end $$;
revoke all on function public.group_ownership_list(uuid) from public, anon;
grant execute on function public.group_ownership_list(uuid) to authenticated;
notify pgrst, 'reload schema';
