-- 0238: the last three limits (owner's request 2026-12-10):
-- 1. associates by the equity method (IAS 28): an investment with significant influence (also the interest kept after losing
--    control of a subsidiary) is carried at cost + the group's share of its profit and other comprehensive income − dividends
--    received (¶10); losses stop at zero and later profits first make up the unrecognised losses (¶38–39). For an associate that is
--    a Waad company of the group (a former subsidiary) its profit comes from its own books automatically; for an outside one the
--    group enters its results. The parent's books keep the investment at cost and the dividends as income: consolidation adds the
--    difference and takes the dividends out of profit;
-- 2. on losing control of a foreign subsidiary, the parent's share of its translation reserve is reclassified to profit (IAS 21 ¶48);
-- 3. Waad e-mails the signing link and the board-member link itself (the notify job, every 10 minutes, from Waad's mailbox).

/* ---------- 1. associates ---------- */
create table if not exists public.group_associates (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.company_groups(id) on delete cascade,
  investor_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 200),
  company_id uuid references public.companies(id) on delete set null,   -- when the associate is a Waad company of the group
  pct numeric(7,4) not null check (pct > 0 and pct < 100),
  from_date date not null,
  initial_carrying numeric(16,2) not null check (initial_carrying >= 0),   -- cost, or fair value of the interest kept
  book_cost numeric(16,2) not null default 0 check (book_cost >= 0),       -- the investment in the investor's own books
  note text check (length(note) <= 500),
  created_at timestamptz not null default now()
);
create table if not exists public.group_associate_results (
  id uuid primary key default gen_random_uuid(),
  associate_id uuid not null references public.group_associates(id) on delete cascade,
  group_id uuid not null references public.company_groups(id) on delete cascade,
  period_to date not null,
  profit numeric(16,2),          -- the associate's own profit for the period (empty for a Waad company: read from its books)
  oci numeric(16,2) not null default 0,
  dividends numeric(16,2) not null default 0 check (dividends >= 0),   -- received by the investor
  note text check (length(note) <= 500),
  created_at timestamptz not null default now(),
  unique (associate_id, period_to)
);
create index if not exists group_associates_g on public.group_associates(group_id);
create index if not exists group_associates_inv on public.group_associates(investor_id);
create index if not exists group_associates_co on public.group_associates(company_id);
create index if not exists group_associate_results_a on public.group_associate_results(associate_id, period_to);
create index if not exists group_associate_results_g on public.group_associate_results(group_id);
alter table public.group_associates enable row level security;
alter table public.group_associate_results enable row level security;
create policy group_associates_all on public.group_associates for all using (group_id in (select public.my_group_ids())) with check (group_id in (select public.my_group_ids()));
create policy group_associate_results_all on public.group_associate_results for all using (group_id in (select public.my_group_ids())) with check (group_id in (select public.my_group_ids()));
grant select, insert, update, delete on public.group_associates, public.group_associate_results to authenticated;
create or replace function public.group_assoc_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'group_associates' then
    if not exists(select 1 from public.companies c where c.id = new.investor_id and c.group_id = new.group_id) then raise exception 'المستثمر ليس من شركات المجموعة'; end if;
    if new.company_id is not null and not exists(select 1 from public.companies c where c.id = new.company_id and c.group_id = new.group_id) then raise exception 'الشركة الزميلة ليست في المجموعة'; end if;
  elsif not exists(select 1 from public.group_associates s where s.id = new.associate_id and s.group_id = new.group_id) then raise exception 'الشركة الزميلة ليست في المجموعة';
  end if;
  return new;
end $$;
drop trigger if exists group_assoc_guard on public.group_associates;
create trigger group_assoc_guard before insert or update on public.group_associates for each row execute function public.group_assoc_guard();
drop trigger if exists group_assoc_guard on public.group_associate_results;
create trigger group_assoc_guard before insert or update on public.group_associate_results for each row execute function public.group_assoc_guard();
revoke all on function public.group_assoc_guard() from public, anon, authenticated;

-- each associate's carrying amount at a date and the consolidation adjustment over the investor's books
create or replace function public.group_assoc_at(p_group uuid, p_as_of date)
returns table(associate_id uuid, carrying numeric, adj numeric)
language plpgsql stable security definer set search_path = public as $$
declare s record; prof numeric; oci numeric; div numeric; car numeric; np numeric;
begin
  for s in select * from public.group_associates a where a.group_id = p_group and a.from_date <= p_as_of loop
    select coalesce(sum(r.oci), 0), coalesce(sum(r.dividends), 0), coalesce(sum(r.profit), 0) into oci, div, prof
      from public.group_associate_results r where r.associate_id = s.id and r.period_to <= p_as_of;
    if s.company_id is not null then   -- a Waad company: its profit since the start, from its own books (translated)
      select coalesce((x.by_company->>s.company_id::text)::numeric, 0) into np from public.group_is_fx(p_group, s.from_date, p_as_of) x where x.section = 'net_profit';
      prof := coalesce(np, 0);
    end if;
    -- losses stop at zero; later profits first make up what was not recognised (IAS 28 ¶38–39)
    car := greatest(0, s.initial_carrying + s.pct / 100 * (prof + oci) - div);
    associate_id := s.id; carrying := round(car, 2);
    -- the investor's books hold the investment at cost; a former subsidiary's fair value step is already in RETFV (0236)
    adj := round(car - case when s.company_id is not null and exists(select 1 from public.group_ownership o where o.group_id = p_group and o.company_id = s.company_id and o.lost_on is not null)
                            then s.initial_carrying else s.book_cost end, 2);
    return next;
  end loop;
end $$;
revoke all on function public.group_assoc_at(uuid, date) from public, anon, authenticated;
create or replace function public.group_assoc_list(p_group uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.group_need(p_group);
  return jsonb_build_object(
    'associates', coalesce((select jsonb_agg(to_jsonb(a) || jsonb_build_object('carrying', (select x.carrying from public.group_assoc_at(p_group, public.riyadh_today()) x where x.associate_id = a.id)) order by a.name)
       from public.group_associates a where a.group_id = p_group), '[]'),
    'results', coalesce((select jsonb_agg(to_jsonb(r) order by r.period_to desc) from public.group_associate_results r where r.group_id = p_group), '[]'));
end $$;
revoke all on function public.group_assoc_list(uuid) from public, anon;
grant execute on function public.group_assoc_list(uuid) to authenticated;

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
    union all select 'equity', 'RETFV', 'ربح إعادة قياس الحصة المتبقية بعد فقد السيطرة', coalesce(sum(r.retained_adj), 0) from r
    union all select 'asset', 'ASSOC', 'تسوية الاستثمار في الشركات الزميلة بطريقة حقوق الملكية', coalesce(sum(x.adj), 0) from public.group_assoc_at(p_group, p_as_of) x
    union all select 'equity', 'ASSOC', 'حصة المجموعة في نتائج الشركات الزميلة منذ اقتنائها', coalesce(sum(x.adj), 0) from public.group_assoc_at(p_group, p_as_of) x),
  -- the balancing figure: the subsidiaries' equity at acquisition and the effect of ownership changes leave the group's equity
  -- (assets added − equity rows added, so the balance sheet stays balanced by construction)
  subeq as (select coalesce(sum(x.v) filter (where x.s = 'asset' and x.cd not in ('RETFV','ASSOC')), 0) - coalesce(sum(x.v) filter (where x.s = 'equity' and x.cd not in ('RETFV','ASSOC')), 0) v from rows_ x)
  select b.section, b.code, b.name, case when b.code = 'IC' then b.amount else public.group_fx_sum(b.byc) + coalesce(b.elim, 0) end, b.byc, b.elim
    from base b where b.code = 'IC' or b.byc <> '{}'::jsonb or coalesce(b.elim, 0) <> 0
  union all
  select x.s, x.cd, x.nm, round(x.v, 2), '{}'::jsonb, round(x.v, 2) from rows_ x where abs(x.v) >= 0.005
  union all
  select 'equity', 'SUBEQ', 'استبعاد حقوق ملكية الشركات التابعة عند الاقتناء وأثر تغيّر الملكية', round(s.v, 2), '{}'::jsonb, round(s.v, 2) from subeq s where abs(s.v) >= 0.005
  order by 1, 2 nulls last;
end $$;

create or replace function public.group_income_statement(p_group uuid, p_from date, p_to date)
returns table(section text, code text, name text, amount numeric, by_company jsonb, elim numeric)
language plpgsql stable security definer set search_path = public as $$
declare o record; rm jsonb := '{}'; nci numeric := 0; adj numeric; imp numeric := 0; stepg numeric := 0; ownpl numeric := 0; dec numeric := 0; ctar numeric := 0; cta_c numeric; asp numeric := 0; asd numeric := 0;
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
        -- the parent's share of the subsidiary's translation reserve moves from equity to profit (IAS 21 ¶48)
        select coalesce((c.by_company->>cid)::numeric, 0) into cta_c from public.group_bs_fx(p_group, o.lost_on - 1) c where c.code = 'CTA';
        ctar := ctar + lst.pct * coalesce(cta_c, 0);
      end if;
    end if;
  end loop;
  -- associates (IAS 28): the share of their profit recognised in the period, and their dividends out of the parent's income
  select coalesce(sum(e.adj), 0) into asp from public.group_assoc_at(p_group, p_to) e;
  asp := asp - coalesce((select sum(e.adj) from public.group_assoc_at(p_group, p_from - 1) e), 0);
  select coalesce(sum(r.dividends), 0) into asd from public.group_associate_results r join public.group_associates s on s.id = r.associate_id
   where s.group_id = p_group and r.period_to between p_from and p_to;
  asp := asp + asd - coalesce((select sum(s.pct / 100 * r.oci) from public.group_associate_results r join public.group_associates s on s.id = r.associate_id
                                where s.group_id = p_group and r.period_to between p_from and p_to), 0)
            - coalesce((select sum(case when s.company_id is null then s.initial_carrying - s.book_cost else 0 end) from public.group_associates s
                         where s.group_id = p_group and s.from_date between p_from and p_to), 0);
  adj := -imp + stepg + ownpl + dec + ctar + asp - asd;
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
  union all select 'adjust', 'CTAR', 'إعادة تصنيف فروق الترجمة إلى الربح عند فقد السيطرة', round(ctar, 2), '{}'::jsonb, 0::numeric where round(ctar, 2) <> 0
  union all select 'adjust', 'ASSOCP', 'حصة المجموعة في أرباح الشركات الزميلة', round(asp, 2), '{}'::jsonb, 0::numeric where round(asp, 2) <> 0
  union all select 'adjust', 'ASSOCD', 'استبعاد توزيعات الشركات الزميلة من إيراد الشركة الأم', round(-asd, 2), '{}'::jsonb, 0::numeric where round(asd, 2) <> 0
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
            from public.group_balance_sheet(p_group, p_as_of) b where b.code in ('GW','INV','SUBEQ','NCI','BPG','STEPG','GWI','RETFV','ASSOC'))
  select t.code, t.name,
         case when t.code = 'IC' then t.debit else greatest(public.group_fx_sum(t.byc) + coalesce(t.elim, 0), 0) end,
         case when t.code = 'IC' then t.credit else greatest(-(public.group_fx_sum(t.byc) + coalesce(t.elim, 0)), 0) end, t.byc, t.elim
    from t where t.code = 'IC' or t.byc <> '{}'::jsonb or coalesce(t.elim, 0) <> 0
  union all select a.code, a.name, greatest(sum(a.dr), 0), greatest(-sum(a.dr), 0), '{}'::jsonb, sum(a.dr) from adj a group by a.code, a.name
  order by 1;
end $$;

/* ---------- 3. e-mailing the private links ---------- */
create table if not exists public.mail_outbox (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('csign','board')),
  to_email text not null check (to_email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' and length(to_email) <= 200),
  ref_id uuid,
  payload jsonb not null,
  status text not null default 'queued' check (status in ('queued','sent','failed')),
  attempts int not null default 0,
  created_at timestamptz not null default now(), sent_at timestamptz
);
create index if not exists mail_outbox_due on public.mail_outbox(created_at) where status = 'queued';
create index if not exists mail_outbox_co on public.mail_outbox(company_id);
create index if not exists mail_outbox_ref on public.mail_outbox(ref_id);
alter table public.mail_outbox enable row level security;
revoke all on public.mail_outbox from public, anon, authenticated;   -- it holds the links: only the notify job reads it
alter table public.agreement_signatures add column if not exists mailed_at timestamptz;
alter table public.gov_members add column if not exists email text check (email is null or (email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' and length(email) <= 200));
alter table public.gov_members add column if not exists link_mailed_at timestamptz;

-- send for signature: as before, and Waad e-mails the link when an address is given
create or replace function public.agreement_sign_send(p_agreement uuid, p_name text, p_email text default null) returns text
language plpgsql security definer set search_path = public as $$
declare a public.agreements; t text := encode(gen_random_bytes(32), 'hex'); sid uuid; em text := nullif(btrim(coalesce(p_email, '')), '');
begin
  select * into a from public.agreements where id = p_agreement;
  if not found or not public.fin_can(a.company_id, case when a.direction = 'sale' then 'sales' else 'purch' end) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if a.lifecycle <> 'approved' then raise exception 'يُرسل العقد للتوقيع بعد اعتماده قانونيا'; end if;
  if em is not null and em !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'البريد الإلكتروني غير صحيح'; end if;
  update public.agreement_signatures set status = 'cancelled' where agreement_id = a.id and side = 'them' and status = 'pending';
  insert into public.agreement_signatures(agreement_id, company_id, side, token, signer_name, signer_email, text_hash, expires_at)
  values (a.id, a.company_id, 'them', t, nullif(btrim(coalesce(p_name, '')), ''), em, public.agreement_hash(a.id), now() + interval '30 days')
  returning id into sid;
  if em is not null then
    insert into public.mail_outbox(company_id, kind, to_email, ref_id, payload)
    values (a.company_id, 'csign', em, sid, jsonb_build_object('token', t, 'company', (select name from public.companies where id = a.company_id), 'title', a.title, 'no', a.no,
            'name', nullif(btrim(coalesce(p_name, '')), ''), 'from', public.signer_name(a.company_id)));
  end if;
  return t;
end $$;
-- e-mail a board member his private link (the address kept on the member)
create or replace function public.gov_member_link_mail(p_member uuid) returns void
language plpgsql security definer set search_path = public as $$
declare m public.gov_members; t text;
begin
  select * into m from public.gov_members where id = p_member;
  if not found or m.company_id not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if m.email is null then raise exception 'أضف بريد العضو أولا'; end if;
  t := public.gov_member_link(p_member, true);
  insert into public.mail_outbox(company_id, kind, to_email, ref_id, payload)
  values (m.company_id, 'board', m.email, m.id, jsonb_build_object('token', t, 'company', (select name from public.companies where id = m.company_id),
          'body', (select name from public.gov_bodies where id = m.body_id), 'name', m.name));
end $$;
-- the notify job: what is waiting, and the result of each attempt (5 attempts, then failed)
create or replace function public.mail_outbox_due() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'to', to_email, 'payload', payload) order by created_at), '[]')
    from (select * from public.mail_outbox where status = 'queued' order by created_at limit 100) x
$$;
create or replace function public.mail_outbox_mark(p_id uuid, p_ok boolean) returns void
language plpgsql security definer set search_path = public as $$
declare o public.mail_outbox;
begin
  update public.mail_outbox set attempts = attempts + 1, status = case when p_ok then 'sent' when attempts + 1 >= 5 then 'failed' else 'queued' end,
         sent_at = case when p_ok then now() end where id = p_id returning * into o;
  if p_ok and o.kind = 'csign' then update public.agreement_signatures set mailed_at = now() where id = o.ref_id; end if;
  if p_ok and o.kind = 'board' then update public.gov_members set link_mailed_at = now() where id = o.ref_id; end if;
end $$;

revoke all on function public.gov_member_link_mail(uuid) from public, anon;
grant execute on function public.gov_member_link_mail(uuid) to authenticated;
revoke all on function public.mail_outbox_due(), public.mail_outbox_mark(uuid, boolean) from public, anon, authenticated;
grant execute on function public.mail_outbox_due(), public.mail_outbox_mark(uuid, boolean) to service_role;
notify pgrst, 'reload schema';
