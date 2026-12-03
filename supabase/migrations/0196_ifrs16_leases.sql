-- 0196 — leases under IFRS 16 for the lessee (owner's request 2026-12-04; adopted in the Kingdom through SOCPA's endorsement of IFRS).
-- What the standard asks, by paragraph:
--  · ¶5–8: a short-term lease (12 months or less) or a lease of a low-value asset may be kept off the balance sheet: its payments are
--    an expense (here: exempt = true, each payment Dr 5300 «الإيجار» / Cr bank).
--  · ¶22: at commencement recognise a right-of-use asset and a lease liability.
--  · ¶26: the liability = the present value of the lease payments not paid at that date, discounted at the rate implicit in the lease or,
--    if it cannot be readily determined, the lessee's incremental borrowing rate (rate_pct, the company's figure).
--  · ¶24: the asset's cost = the liability + payments made at or before commencement + initial direct costs.
--  · ¶31–32: the asset is depreciated (straight line here) over the lease term (assumed shorter than its useful life; no transfer of ownership).
--  · ¶36–38: the liability grows by interest (effective rate on the opening balance) and falls by the payments; interest goes to profit or loss.
-- Monthly: Dr 5650 depreciation / Cr 1759; Dr 5810 interest / Cr 2650. A payment: Dr 2650 / Cr bank. Journal source 'lease'.
-- Remeasurement after a change of payments or term (¶39–46) is not automated: end the lease and record the new one.
-- The figures are the company's own (payment, term, rate); Waad computes and posts them, and the accountant reviews them.

insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header)
select c.id, x.code, x.name, x.name_en, x.type, x.parent, false from public.companies c
cross join (values ('1750', 'أصول حق الاستخدام', 'Right-of-use assets', 'asset', '1000'), ('1759', 'مجمع إهلاك أصول حق الاستخدام', 'Accumulated depreciation of right-of-use assets', 'asset', '1000'),
                   ('2650', 'التزامات عقود الإيجار', 'Lease liabilities', 'liab', '2000'), ('5650', 'إهلاك أصول حق الاستخدام', 'Depreciation of right-of-use assets', 'exp', '5000'),
                   ('5810', 'مصروف فائدة التزامات الإيجار', 'Interest on lease liabilities', 'exp', '5000')) as x(code, name, name_en, type, parent)
where exists(select 1 from public.accounts a where a.company_id = c.id and a.code = x.parent)
on conflict do nothing;
create or replace function public.ensure_lease_accounts(p_company uuid) returns void language sql security definer set search_path = public as $$
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header) values
    (p_company, '1750', 'أصول حق الاستخدام', 'Right-of-use assets', 'asset', '1000', false),
    (p_company, '1759', 'مجمع إهلاك أصول حق الاستخدام', 'Accumulated depreciation of right-of-use assets', 'asset', '1000', false),
    (p_company, '2650', 'التزامات عقود الإيجار', 'Lease liabilities', 'liab', '2000', false),
    (p_company, '5650', 'إهلاك أصول حق الاستخدام', 'Depreciation of right-of-use assets', 'exp', '5000', false),
    (p_company, '5810', 'مصروف فائدة التزامات الإيجار', 'Interest on lease liabilities', 'exp', '5000', false)
  on conflict do nothing;
$$;

alter table public.journal_entries drop constraint if exists journal_entries_source_check;
alter table public.journal_entries add constraint journal_entries_source_check check (source in ('manual','reversal','sales','purchase','receipt','payment',
  'stock','payroll','payroll_pay','advance','expense','opening','sales_return','purchase_return','asset','depreciation','cheque','closing','petty','trip','vehicle',
  'prepaid','bank','loan','guarantee','zakat','project','pos','production','landed','deferred','wht','fx','allocation','loyalty','leave_prov','lease'));

-- the schedule, month by month (pure): payments of p every e months, in advance (first at commencement) or in arrears, over n months,
-- discounted at the monthly rate equivalent to an annual rate a (%). Row 0 = commencement.
create or replace function public.lease_schedule(p_payment numeric, p_every int, p_months int, p_annual_pct numeric, p_advance boolean)
returns table(m int, opening numeric, interest numeric, payment numeric, closing numeric) language plpgsql immutable set search_path = public as $$
declare r numeric := power(1 + coalesce(p_annual_pct, 0) / 100.0, 1.0 / 12) - 1; l0 numeric := 0; t int; bal numeric; i numeric; p numeric; k int;
begin
  if p_payment <= 0 or p_every not in (1, 3, 6, 12) or p_months < 1 or p_months % p_every <> 0 then raise exception 'بيانات العقد غير صحيحة: المدة من مضاعفات دورية السداد'; end if;
  -- present value of the payments not paid at commencement (¶26)
  for k in 0 .. p_months / p_every - 1 loop
    t := case when p_advance then k * p_every else (k + 1) * p_every end;
    if t > 0 then l0 := l0 + p_payment / power(1 + r, t); end if;
  end loop;
  l0 := round(l0, 2); bal := l0;
  m := 0; opening := 0; interest := 0; payment := case when p_advance then p_payment else 0 end; closing := l0; return next;
  for k in 1 .. p_months loop
    i := round(bal * r, 2);
    p := case when (p_advance and k % p_every = 0 and k < p_months) or (not p_advance and k % p_every = 0) then p_payment else 0 end;
    if k = p_months then i := p - bal; end if;   -- the last month absorbs the rounding so the liability ends at zero
    m := k; opening := bal; interest := i; payment := p; closing := bal + i - p; bal := closing; return next;
  end loop;
end $$;

create table if not exists public.leases (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  name text not null check (length(btrim(name)) between 2 and 120),
  party_id uuid references public.parties(id) on delete set null,
  start_date date not null,
  months int not null check (months between 1 and 600),
  payment numeric(14,2) not null check (payment > 0),
  every_months int not null default 1 check (every_months in (1, 3, 6, 12)),
  advance boolean not null default true,
  rate_pct numeric(6,3) not null default 0 check (rate_pct between 0 and 50),
  idc numeric(14,2) not null default 0 check (idc >= 0),
  exempt boolean not null default false,
  cost_center_id uuid references public.cost_centers(id) on delete set null,
  paid_from text not null default '1120' check (paid_from in ('1110', '1120')),
  liability0 numeric(14,2), rou0 numeric(14,2),
  status text not null default 'draft' check (status in ('draft', 'active', 'ended')),
  start_entry uuid references public.journal_entries(id), end_entry uuid references public.journal_entries(id), ended_on date,
  note text check (note is null or length(note) <= 500),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, no), check (months % every_months = 0)
);
create index if not exists leases_company_id_fk on public.leases(company_id, status);
create index if not exists leases_party_id_fk on public.leases(party_id);
create index if not exists leases_cost_center_id_fk on public.leases(cost_center_id);
create index if not exists leases_start_entry_fk on public.leases(start_entry);
create index if not exists leases_end_entry_fk on public.leases(end_entry);
create table if not exists public.lease_postings (
  lease_id uuid not null references public.leases(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  m int not null, kind text not null check (kind in ('month', 'pay')),
  amount numeric(14,2) not null, entry_id uuid references public.journal_entries(id),
  at timestamptz not null default now(), primary key (lease_id, m, kind)
);
create index if not exists lease_postings_company_id_fk on public.lease_postings(company_id);
create index if not exists lease_postings_entry_id_fk on public.lease_postings(entry_id);
alter table public.leases enable row level security;
alter table public.lease_postings enable row level security;
drop policy if exists leases_read on public.leases;
create policy leases_read on public.leases for select using (public.fin_can(company_id, 'je'));
drop policy if exists lease_postings_read on public.lease_postings;
create policy lease_postings_read on public.lease_postings for select using (public.fin_can(company_id, 'je'));
revoke all on public.leases, public.lease_postings from anon;
revoke insert, update, delete on public.leases, public.lease_postings from authenticated;
grant select on public.leases, public.lease_postings to authenticated;

create or replace function public.lease_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare lid uuid := nullif(p->>'id', '')::uuid; l public.leases; pid uuid := nullif(p->>'party', '')::uuid; cc uuid := nullif(p->>'cc', '')::uuid;
begin
  perform public.require_fin(p_company, 'je');
  if pid is not null and not exists(select 1 from public.parties where id = pid and company_id = p_company) then raise exception 'الطرف غير موجود'; end if;
  if cc is not null and not exists(select 1 from public.cost_centers where id = cc and company_id = p_company) then raise exception 'مركز التكلفة غير موجود'; end if;
  if lid is not null then
    select * into l from public.leases where id = lid and company_id = p_company;
    if not found then raise exception 'العقد غير موجود'; end if;
    if l.status <> 'draft' then raise exception 'بدأ العقد، لا يعدل؛ أنهه وسجّل عقدا جديدا'; end if;
    delete from public.leases where id = lid;
  end if;
  insert into public.leases(id, company_id, no, name, party_id, start_date, months, payment, every_months, advance, rate_pct, idc, exempt, cost_center_id, paid_from, note)
  values (coalesce(lid, gen_random_uuid()), p_company, coalesce(l.no, public.next_doc_no(p_company, 'LS')), btrim(p->>'name'), pid, (p->>'start')::date, (p->>'months')::int, (p->>'payment')::numeric,
          coalesce((p->>'every')::int, 1), coalesce((p->>'advance')::boolean, true), coalesce((p->>'rate')::numeric, 0), coalesce((p->>'idc')::numeric, 0),
          coalesce((p->>'exempt')::boolean, false), cc, coalesce(nullif(p->>'paid_from', ''), '1120'), nullif(btrim(coalesce(p->>'note', '')), ''))
  returning id into lid;
  select * into l from public.leases where id = lid;
  if l.exempt and l.months > 12 and coalesce((p->>'low_value')::boolean, false) is not true then raise exception 'الإعفاء للعقد قصير الأجل (12 شهرا أو أقل) أو لأصل منخفض القيمة'; end if;
  perform 1 from public.lease_schedule(l.payment, l.every_months, l.months, l.rate_pct, l.advance) limit 1;   -- checks the terms
  return lid;
end $$;
-- commencement (¶22–24): Dr 1750 ROU / Cr 2650 liability, Cr bank for the first payment in advance and the initial direct costs
create or replace function public.lease_start(p_id uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare l public.leases; l0 numeric; first numeric; rou numeric; jid uuid; lines jsonb;
begin
  select * into l from public.leases where id = p_id for update;
  if not found then raise exception 'العقد غير موجود'; end if;
  perform public.require_fin(l.company_id, 'jepost');
  if l.status <> 'draft' then raise exception 'بدأ العقد من قبل'; end if;
  if l.exempt then update public.leases set status = 'active' where id = p_id; return null; end if;   -- ¶6: payments are an expense
  perform public.ensure_lease_accounts(l.company_id);
  select closing, payment into l0, first from public.lease_schedule(l.payment, l.every_months, l.months, l.rate_pct, l.advance) where m = 0;
  rou := l0 + first + l.idc;
  lines := jsonb_build_array(jsonb_build_object('a', '1750', 'd', rou, 'cc', l.cost_center_id), jsonb_build_object('a', '2650', 'c', l0));
  if first + l.idc > 0 then lines := lines || jsonb_build_array(jsonb_build_object('a', l.paid_from, 'c', first + l.idc)); end if;
  jid := public.post_journal(l.company_id, l.start_date, 'بدء عقد إيجار ' || l.no || ' — ' || l.name, 'lease', l.id, lines);
  update public.leases set status = 'active', liability0 = l0, rou0 = rou, start_entry = jid where id = p_id;
  return jid;
end $$;
-- each month through a date: depreciation (¶31) and interest (¶36–38)
create or replace function public.lease_run(p_company uuid, p_through date) returns int
language plpgsql security definer set search_path = public as $$
declare l public.leases; s record; per date; dep numeric; done numeric; jid uuid; n int := 0; lines jsonb;
begin
  perform public.require_fin(p_company, 'jepost');
  for l in select * from public.leases where company_id = p_company and status = 'active' and not exempt order by start_date loop
    for s in select * from public.lease_schedule(l.payment, l.every_months, l.months, l.rate_pct, l.advance) where m > 0 order by m loop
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
-- a payment as it falls due: Dr 2650 (exempt: Dr 5300) / Cr bank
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
    select payment into amt from public.lease_schedule(l.payment, l.every_months, l.months, l.rate_pct, l.advance) where m = p_m and m > 0;
    if coalesce(amt, 0) <= 0 then raise exception 'لا دفعة في هذا الشهر'; end if;
    jid := public.post_journal(l.company_id, coalesce(p_date, current_date), 'سداد إيجار ' || l.no || ' — الشهر ' || p_m, 'lease', l.id,
      jsonb_build_array(jsonb_build_object('a', '2650', 'd', amt), jsonb_build_object('a', l.paid_from, 'c', amt)));
  end if;
  insert into public.lease_postings(lease_id, company_id, m, kind, amount, entry_id) values (p_id, l.company_id, p_m, 'pay', amt, jid);
  return jid;
end $$;
-- the lease's balances from its postings: liability and the asset's carrying amount
create or replace function public.lease_balances(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'je');
  return coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'liability', case when l.exempt then 0 else
      l.liability0 + coalesce((select sum(s.interest) from public.lease_schedule(l.payment, l.every_months, l.months, l.rate_pct, l.advance) s where s.m > 0 and exists(select 1 from public.lease_postings x where x.lease_id = l.id and x.kind = 'month' and x.m = s.m)), 0)
      - coalesce((select sum(x.amount) from public.lease_postings x where x.lease_id = l.id and x.kind = 'pay'), 0) end,
    'carrying', case when l.exempt then 0 else l.rou0 - coalesce((select sum(x.amount) from public.lease_postings x where x.lease_id = l.id and x.kind = 'month'), 0) end,
    'months_done', (select count(*) from public.lease_postings x where x.lease_id = l.id and x.kind = 'month'),
    'paid', (select coalesce(jsonb_agg(x.m order by x.m), '[]') from public.lease_postings x where x.lease_id = l.id and x.kind = 'pay')))
    from public.leases l where l.company_id = p_company and l.status <> 'draft'), '[]');
end $$;
-- early end: take out the asset and the liability; the difference is a gain or a loss (Dr/Cr 5900)
create or replace function public.lease_end(p_id uuid, p_date date) returns uuid
language plpgsql security definer set search_path = public as $$
declare l public.leases; b jsonb; liab numeric; acc numeric; diff numeric; jid uuid; lines jsonb;
begin
  select * into l from public.leases where id = p_id for update;
  if not found then raise exception 'العقد غير موجود'; end if;
  perform public.require_fin(l.company_id, 'jepost');
  if l.status <> 'active' then raise exception 'العقد غير قائم'; end if;
  if l.exempt then update public.leases set status = 'ended', ended_on = p_date where id = p_id; return null; end if;
  select x into b from jsonb_array_elements(public.lease_balances(l.company_id)) x where x->>'id' = p_id::text;
  liab := (b->>'liability')::numeric; acc := l.rou0 - (b->>'carrying')::numeric;
  diff := l.rou0 - acc - liab;   -- carrying amount left − liability left: a loss if positive
  lines := jsonb_build_array(jsonb_build_object('a', '2650', 'd', liab), jsonb_build_object('a', '1759', 'd', acc), jsonb_build_object('a', '1750', 'c', l.rou0));
  if diff > 0 then lines := lines || jsonb_build_array(jsonb_build_object('a', '5900', 'd', diff)); elsif diff < 0 then lines := lines || jsonb_build_array(jsonb_build_object('a', '4900', 'c', -diff)); end if;
  jid := public.post_journal(l.company_id, p_date, 'إنهاء عقد إيجار ' || l.no, 'lease', l.id, lines);
  update public.leases set status = 'ended', ended_on = p_date, end_entry = jid where id = p_id;
  return jid;
end $$;
create or replace function public.lease_delete(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare l public.leases;
begin
  select * into l from public.leases where id = p_id;
  if not found then raise exception 'العقد غير موجود'; end if;
  perform public.require_fin(l.company_id, 'je');
  if l.status <> 'draft' then raise exception 'بدأ العقد، لا يحذف'; end if;
  delete from public.leases where id = p_id;
end $$;

revoke all on function public.ensure_lease_accounts(uuid) from public, anon, authenticated;
revoke all on function public.lease_save(uuid, jsonb), public.lease_start(uuid), public.lease_run(uuid, date), public.lease_pay(uuid, int, date), public.lease_balances(uuid),
  public.lease_end(uuid, date), public.lease_delete(uuid), public.lease_schedule(numeric, int, int, numeric, boolean) from public, anon;
grant execute on function public.lease_save(uuid, jsonb), public.lease_start(uuid), public.lease_run(uuid, date), public.lease_pay(uuid, int, date), public.lease_balances(uuid),
  public.lease_end(uuid, date), public.lease_delete(uuid), public.lease_schedule(numeric, int, int, numeric, boolean) to authenticated;
notify pgrst, 'reload schema';
