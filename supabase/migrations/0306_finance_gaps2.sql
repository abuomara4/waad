-- 0306 — finance gaps, second round (consultant review 2026-12-21, batch b3: items rated «ناقصة», free, no owner decision needed).
-- No posted entry is changed by this migration. Official sources used (opened December 2026):
--   E-invoicing: ZATCA «Detailed Guidelines for E-Invoicing» v2 §6.4 (a tax invoice is cleared before it is shared with the buyer) and
--     «E-invoicing Detailed Technical Guidelines» v2, questions (EN): a standard invoice whose clearing fails is replaced by another
--     invoice with its own counter and hash, without any link to the rejected one.
--   VAT Implementing Regulations Art. 63/3 (a net difference below SAR 5,000 is corrected in the next return); the VAT return's field
--     numbers: ZATCA «Guideline for the Retail Sector under VAT Provisions», issue 3, table «VAT Return Form Fields».
--   Income Tax Law Art. 7 (20%), Art. 15 (provisions are not deducted) and Art. 17 (depreciation groups and the declining pool).
--   Transfer pricing: ZATCA «الدليل الإرشادي الخاص بتسعير المعاملات», 3rd edition 2024, definitions and annex 7.
--   Objection: rules of the zakat, tax and customs committees (GSTC «QA», question 17): 60 days from the day after the notice.
--   Consolidated zakat return: Zakat Implementing Regulation 1445H Art. 16 (uqn.gov.sa/details?p=24722).
-- Sections:
--   1. e-invoices: held until cleared, a rejected standard invoice is cancelled inside the books
--   2. journal search, six-column trial balance by level, general ledger
--   3. aging in the company's own buckets, by party, sales rep or branch
--   4. exchange rates by day, imported from a file
--   5. one currency revaluation run, no balance valued twice
--   6. group chart mapping inside the consolidated statements; up to 100 companies
--   7. cost centres in levels
--   8. department budgets: rounds, submissions, versions
--   9. capital budget and capital purchase requests
--  10. depreciation of past months for one asset
--  11. tax depreciation (Art. 17) and deferred tax (IAS 12)
--  12. related parties note (IAS 24)
--  13. transfer pricing rules
--  14. consolidated zakat return of a group
--  15. liquidity by currency and by due date
--  16. supplier batches in foreign currency, bank file templates
--  17. change log of finance master data

create or replace function public.b3_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i] in src) = 0 then raise exception '0306: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    src := replace(src, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.b3_patch(regprocedure, text[]) from public, anon, authenticated;

-- ================= 1. e-invoices =================
-- pure: a tax invoice that may not reach the buyer yet (not cleared, or cleared without ZATCA's stamped copy)
create or replace function public.zatca_held(p_type text, p_status text, p_error text) returns boolean language sql immutable as $$
  select p_type = 'standard' and (p_status not in ('cleared','warning') or (p_status = 'warning' and coalesce(p_error, '') like '%ولم تصل نسخته المعتمدة%'))
$$;
-- the customer's link shows an invoice only once it may be shared
select public.b3_patch('public.portal_view(text)', array[
  'i.status = ''posted'' and not coalesce(i.is_opening, false)',
  'i.status = ''posted'' and not coalesce(i.is_opening, false) and not exists(select 1 from public.zatca_docs z where z.doc_id = i.id and public.zatca_held(z.inv_type, z.status, z.last_error))']);
-- a standard invoice ZATCA refused was never a valid tax invoice and never reached the buyer: it is cancelled in the books (reversed,
-- never deleted) and a corrected one is issued. Its line in the chain stays as it is.
create or replace function public.zatca_void_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'void' and old.status <> 'void'
     and exists(select 1 from public.zatca_docs where doc_id = new.id and not (inv_type = 'standard' and status in ('rejected','failed'))) then
    raise exception 'الفاتورة مرسلة إلى زاتكا ولا تُلغى — صحّحها بإشعار دائن' using errcode = 'P0001';
  end if;
  return new;
end $$;
do $$
declare v text := ' and not exists(select 1 from public.sales_invoices v where v.id = z.doc_id and v.status = ''void'')';
begin
  perform public.b3_patch('public.month_close_status(uuid, date)', array['z.status in (''pending'',''error'',''rejected'')', 'z.status in (''pending'',''error'',''rejected'')' || v]);
  perform public.b3_patch(p.oid::regprocedure, array['z.status in (''rejected'',''error'')', 'z.status in (''rejected'',''error'')' || v])
     from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'monthly_report' and p.prosrc like '%z.status in (''rejected'',''error'')%';
end $$;

-- ================= 2. journal, trial balance, ledger =================
-- the caller's own row rules apply (no definer rights). p {from, to, src, acc, no, q, min, max, cc, br, by}
create or replace function public.journal_search(p_company uuid, p jsonb, p_offset int default 0, p_limit int default 100) returns jsonb
language plpgsql stable set search_path = public as $$
declare f date := nullif(p->>'from', '')::date; t date := nullif(p->>'to', '')::date; s text := nullif(p->>'src', ''); a text := nullif(btrim(p->>'acc'), ''); n text := nullif(btrim(p->>'no'), '');
  x text := nullif(btrim(p->>'q'), ''); mn numeric := nullif(p->>'min', '')::numeric; mx numeric := nullif(p->>'max', '')::numeric; cc uuid := nullif(p->>'cc', '')::uuid; br uuid := nullif(p->>'br', '')::uuid;
  lim int := least(greatest(coalesce(p_limit, 100), 1), 2000); ccs uuid[] := case when nullif(p->>'cc', '') is not null then public.cc_sub(p_company, nullif(p->>'cc', '')::uuid) end; r jsonb; tot bigint;
begin
  if not (public.fin_can(p_company, 'je') or public.fin_can(p_company, 'ledger')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  x := replace(replace(replace(x, '\', '\\'), '%', '\%'), '_', '\_'); n := replace(replace(replace(n, '\', '\\'), '%', '\%'), '_', '\_');
  with e as (
    select j.id, j.no, j.date, j.memo, j.source, j.created_at, j.reverses from public.journal_entries j
     where j.company_id = p_company and (f is null or j.date >= f) and (t is null or j.date <= t) and (s is null or j.source = s)
       and (n is null or j.no ilike '%' || n || '%')
       and (x is null or j.memo ilike '%' || x || '%' or exists(select 1 from public.journal_lines l where l.entry_id = j.id and l.memo ilike '%' || x || '%'))
       and ((a is null and mn is null and mx is null and cc is null and br is null) or exists(select 1 from public.journal_lines l where l.entry_id = j.id
             and (a is null or l.account_code = a or l.account_code in (select c.code from public.acc_sub(p_company, a) c(code)))
             and (mn is null or greatest(l.debit, l.credit) >= mn) and (mx is null or greatest(l.debit, l.credit) <= mx)
             and (cc is null or l.cost_center_id = any(ccs)) and (br is null or l.branch_id = br)))),
  pg as (select * from e order by e.date desc, e.created_at desc, e.id offset greatest(coalesce(p_offset, 0), 0) limit lim)
  select (select count(*) from e), coalesce((select jsonb_agg(jsonb_build_object('id', pg.id, 'no', pg.no, 'date', pg.date, 'memo', pg.memo, 'source', pg.source, 'reverses', pg.reverses,
           'amount', (select sum(l.debit) from public.journal_lines l where l.entry_id = pg.id), 'reversed', exists(select 1 from public.journal_entries y where y.reverses = pg.id))
           order by pg.date desc, pg.created_at desc, pg.id) from pg), '[]') into tot, r;
  return jsonb_build_object('total', tot, 'rows', r);
end $$;

-- an account and everything under it
create or replace function public.acc_sub(p_company uuid, p_code text) returns setof text language sql stable security definer set search_path = public as $$
  with recursive t as (select a.code from public.accounts a where a.company_id = p_company and a.code = p_code
                       union select a.code from public.accounts a join t on a.parent_code = t.code where a.company_id = p_company)
  select t.code from t where public.is_member(p_company) or (select auth.uid()) is null
$$;

-- opening, movement and closing between two dates; p_level null = every account, else balances added up at that depth of the chart
create or replace function public.trial_balance_full(p_company uuid, p_from date, p_to date, p_branch uuid default null, p_cc uuid default null, p_level int default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare ccs uuid[]; r jsonb; mx int;
begin
  perform public.require_fin(p_company, 'reports');
  if p_from is null or p_to is null or p_to < p_from then raise exception 'الفترة غير صحيحة'; end if;
  if p_cc is not null then ccs := public.cc_sub(p_company, p_cc); end if;
  with recursive t as (
    select a.code, a.name, a.name_en, a.type, array[a.code] path from public.accounts a where a.company_id = p_company
       and (a.parent_code is null or not exists(select 1 from public.accounts b where b.company_id = p_company and b.code = a.parent_code))
    union all select a.code, a.name, a.name_en, a.type, t.path || a.code from public.accounts a join t on a.parent_code = t.code where a.company_id = p_company and not a.code = any(t.path)),
  b as (select l.account_code code, coalesce(sum(l.debit - l.credit) filter (where e.date < p_from), 0) op,
               coalesce(sum(l.debit) filter (where e.date >= p_from), 0) dr, coalesce(sum(l.credit) filter (where e.date >= p_from), 0) cr
          from public.jl_rows(p_company, p_branch) l join public.journal_entries e on e.id = l.entry_id
         where e.date <= p_to and (ccs is null or l.cost_center_id = any(ccs)) group by l.account_code),
  g as (select case when p_level is null then t.code else t.path[least(greatest(p_level, 1), cardinality(t.path))] end k, sum(b.op) op, sum(b.dr) dr, sum(b.cr) cr
          from b join t on t.code = b.code group by 1)
  select (select max(cardinality(path)) from t), coalesce(jsonb_agg(jsonb_build_object('code', g.k, 'name', t.name, 'name_en', t.name_en, 'type', t.type, 'level', cardinality(t.path),
           'odr', greatest(g.op, 0), 'ocr', greatest(-g.op, 0), 'dr', g.dr, 'cr', g.cr, 'cdr', greatest(g.op + g.dr - g.cr, 0), 'ccr', greatest(-(g.op + g.dr - g.cr), 0)) order by g.k), '[]')
    into mx, r from g join t on t.code = g.k where g.op <> 0 or g.dr <> 0 or g.cr <> 0;
  return jsonb_build_object('rows', r, 'levels', mx);
end $$;

-- the general ledger: p {from, to, codes: [..] (a header brings its accounts), code_from, code_to, br, cc, slot, val}; the running
-- balance and the totals cover everything that matches, the rows come a page at a time
create or replace function public.general_ledger(p_company uuid, p jsonb, p_offset int default 0, p_limit int default 1000) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare f date := (p->>'from')::date; t date := (p->>'to')::date; cds text[]; ccs uuid[]; br uuid := nullif(p->>'br', '')::uuid; slot int := nullif(p->>'slot', '')::int; val uuid := nullif(p->>'val', '')::uuid;
  lim int := least(greatest(coalesce(p_limit, 1000), 1), 5000); res jsonb;
begin
  perform public.require_fin(p_company, 'ledger');
  if f is null or t is null or t < f then raise exception 'الفترة غير صحيحة'; end if;
  if nullif(p->>'cc', '') is not null then ccs := public.cc_sub(p_company, (p->>'cc')::uuid); end if;
  if slot is not null and slot not between 1 and 10 then raise exception 'البعد غير معروف'; end if;
  select array_agg(distinct a.code) into cds from public.accounts a where a.company_id = p_company and not a.is_header
     and (jsonb_array_length(coalesce(p->'codes', '[]')) = 0 or a.code in (select s.c from jsonb_array_elements_text(p->'codes') q(c0) cross join lateral public.acc_sub(p_company, q.c0) s(c)))
     and (nullif(p->>'code_from', '') is null or a.code >= p->>'code_from') and (nullif(p->>'code_to', '') is null or a.code <= p->>'code_to' or a.code like (p->>'code_to') || '%');
  with ln as (
    select l.id, l.account_code code, l.debit, l.credit, coalesce(nullif(l.memo, ''), e.memo) memo, e.id eid, e.no, e.date, e.source, e.created_at, l.branch_id, l.cost_center_id,
           case when a.type in ('asset','exp') then 1 else -1 end sg, a.name, a.name_en
      from public.jl_rows(p_company, br) l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = p_company and a.code = l.account_code
     where l.account_code = any(cds) and e.date <= t and (ccs is null or l.cost_center_id = any(ccs))
       and (slot is null or exists(select 1 from public.journal_line_dims d where d.line_id = l.id
              and case slot when 1 then d.d1 when 2 then d.d2 when 3 then d.d3 when 4 then d.d4 when 5 then d.d5 when 6 then d.d6 when 7 then d.d7 when 8 then d.d8 when 9 then d.d9 else d.d10 end is not distinct from val))),
  op as (select code, sum((debit - credit) * sg) v from ln where date < f group by code),
  mv as (select ln.*, coalesce(op.v, 0) + sum((ln.debit - ln.credit) * ln.sg) over (partition by ln.code order by ln.date, ln.created_at, ln.id) bal,
                row_number() over (order by ln.code, ln.date, ln.created_at, ln.id) rn
           from ln left join op on op.code = ln.code where ln.date >= f),
  ac as (select k.code, max(k.name) name, max(k.name_en) name_en, coalesce(max(op.v), 0) op, coalesce(sum(k.debit) filter (where k.date >= f), 0) dr, coalesce(sum(k.credit) filter (where k.date >= f), 0) cr, max(k.sg) sg
           from ln k left join op on op.code = k.code group by k.code)
  select jsonb_build_object('total', (select count(*) from mv),
    'accounts', coalesce((select jsonb_agg(jsonb_build_object('code', code, 'name', name, 'name_en', name_en, 'open', op, 'debit', dr, 'credit', cr, 'close', op + (dr - cr) * sg) order by code) from ac), '[]'),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('code', code, 'date', date, 'no', no, 'eid', eid, 'source', source, 'memo', memo, 'debit', debit, 'credit', credit, 'balance', bal, 'br', branch_id, 'cc', cost_center_id) order by rn)
                        from (select * from mv where rn > greatest(coalesce(p_offset, 0), 0) order by rn limit lim) z), '[]')) into res;
  return res;
end $$;

-- ================= 3. aging =================
alter table public.fin_settings add column if not exists aging_buckets int[] not null default '{30,60,90,180,365}';
create or replace function public.aging_buckets_set(p_company uuid, p_buckets int[]) returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(cardinality(p_buckets), 0) not between 1 and 8 or exists(select 1 from unnest(p_buckets) x where x is null or x not between 1 and 3650)
     or p_buckets <> (select array_agg(distinct x order by x) from unnest(p_buckets) x) then raise exception 'الشرائح من 1 إلى 8 أرقام تصاعدية بالأيام'; end if;
  perform public.fin_set(p_company);
  update public.fin_settings set aging_buckets = p_buckets, updated_by = (select auth.uid()), updated_at = now() where company_id = p_company;
end $$;
-- the same open documents as aging() (0272), in the company's buckets: amounts[1] = up to the first bucket … the last = older than all
create or replace function public.aging_more(p_company uuid, p_kind text, p_as_of date, p_group text default 'party', p_buckets int[] default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc uuid[]; bk int[]; r jsonb;
begin
  perform public.require_fin(p_company, case p_kind when 'sales' then 'sales' else 'purch' end);
  if p_group not in ('party','rep','branch') then raise exception 'التجميع غير معروف'; end if;
  sc := public.jl_scope(p_company);
  bk := coalesce(p_buckets, (select aging_buckets from public.fin_settings where company_id = p_company), '{30,60,90,180,365}');
  with docs as (
    select i.party_id pid, i.branch_id br, coalesce(i.sales_rep_id, p.sales_rep_id) rep, coalesce(i.due_date, i.date) due, i.total - public.paid_on(i.id) rem
      from public.sales_invoices i join public.parties p on p.id = i.party_id
     where p_kind = 'sales' and i.company_id = p_company and i.status = 'posted' and i.date <= p_as_of and (sc is null or coalesce(i.branch_id = any(sc), false))
    union all
    select b.party_id, b.branch_id, null, coalesce(b.due_date, b.date), b.total - public.paid_on(b.id) from public.purchase_bills b
     where p_kind = 'purchase' and b.company_id = p_company and b.status = 'posted' and b.date <= p_as_of and (sc is null or coalesce(b.branch_id = any(sc), false))),
  al as (
    select d.pid, d.br, d.rep, case when p_as_of - d.due <= 0 then 0 else 1 + (select count(*) from unnest(bk) x where p_as_of - d.due > x)::int end b, greatest(d.rem, 0) v, greatest(-d.rem, 0) un from docs d where d.rem <> 0
    union all
    select y.party_id, y.branch_id, (select p.sales_rep_id from public.parties p where p.id = y.party_id), 0, 0, y.amount from public.payments y
     where y.company_id = p_company and y.invoice_id is null and y.bill_id is null and y.date <= p_as_of and y.party_id is not null
       and y.direction = case p_kind when 'sales' then 'in' else 'out' end and (sc is null or coalesce(y.branch_id = any(sc), false))),
  g as (select case p_group when 'party' then al.pid when 'rep' then al.rep else al.br end k, al.b, sum(al.v) v, sum(al.un) un from al group by 1, 2),
  s as (select g.k, coalesce(sum(g.v) filter (where g.b = 0), 0) nd, sum(g.un) un, sum(g.v) tot,
               array(select coalesce((select sum(h.v) from g h where h.k is not distinct from g.k and h.b = i), 0) from generate_series(1, cardinality(bk) + 1) i) am from g group by g.k)
  select coalesce(jsonb_agg(jsonb_build_object('id', s.k, 'name', case p_group when 'party' then (select name from public.parties where id = s.k) when 'rep' then (select full_name from public.employees where id = s.k)
           else (select code || ' · ' || name from public.branches where id = s.k) end,
           'name_en', case p_group when 'party' then (select name_en from public.parties where id = s.k) when 'rep' then (select full_name_en from public.employees where id = s.k) else (select code || ' · ' || name_en from public.branches where id = s.k) end, 'not_due', s.nd, 'amounts', to_jsonb(s.am), 'unallocated', s.un, 'net', s.tot - s.un) order by s.tot - s.un desc), '[]') into r from s
   where s.tot <> 0 or s.un <> 0;
  return jsonb_build_object('buckets', to_jsonb(bk), 'rows', r);
end $$;

-- ================= 4. exchange rates by day =================
create table if not exists public.currency_rates (
  company_id uuid not null references public.companies(id) on delete cascade,
  code text not null check (code ~ '^[A-Z]{3}$'),
  day date not null,
  rate numeric(14,6) not null check (rate > 0),
  source text check (source is null or length(source) <= 120),
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  primary key (company_id, code, day)
);
alter table public.currency_rates enable row level security;
drop policy if exists currency_rates_read on public.currency_rates;
create policy currency_rates_read on public.currency_rates for select using (company_id in (select public.perm_cos('coa')) or company_id in (select public.perm_cos('je'))
  or company_id in (select public.perm_cos('sales')) or company_id in (select public.perm_cos('purch')) or company_id in (select public.perm_cos('reports')));
revoke all on public.currency_rates from anon, authenticated;
grant select on public.currency_rates to authenticated;
insert into public.currency_rates(company_id, code, day, rate, source, created_by, created_at)
  select c.company_id, c.code, (c.updated_at at time zone 'Asia/Riyadh')::date, c.rate, 'السعر المسجل في العملات', null, c.updated_at from public.currencies c on conflict do nothing;

create or replace function public.currency_rate_log() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if coalesce(current_setting('waad.rates', true), '') = '1' or (tg_op = 'UPDATE' and new.rate = old.rate) then return new; end if;
  insert into public.currency_rates(company_id, code, day, rate) values (new.company_id, new.code, public.riyadh_today(), new.rate)
  on conflict (company_id, code, day) do update set rate = excluded.rate, created_by = excluded.created_by, created_at = now();
  return new;
end $$;
drop trigger if exists currency_rate_log on public.currencies;
create trigger currency_rate_log after insert or update on public.currencies for each row execute function public.currency_rate_log();

-- the rate of a day: the last one entered up to it, else the currency's own rate
create or replace function public.fx_rate_on(p_company uuid, p_code text, p_day date) returns numeric language sql stable security definer set search_path = public as $$
  select case when (select auth.uid()) is null or public.is_member(p_company) then coalesce(
    (select r.rate from public.currency_rates r where r.company_id = p_company and r.code = upper(p_code) and r.day <= coalesce(p_day, public.riyadh_today()) order by r.day desc limit 1),
    (select c.rate from public.currencies c where c.company_id = p_company and c.code = upper(p_code))) end
$$;
-- p_rows [{code, day, rate, source}]: all or nothing; the currency's current rate follows its latest day
create or replace function public.currency_rates_import(p_company uuid, p_rows jsonb) returns int language plpgsql security definer set search_path = public as $$
declare bad text; n int;
begin
  perform public.require_fin(p_company, 'coa');
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) not between 1 and 5000 then raise exception 'الملف فارغ أو يزيد على 5000 سطر'; end if;
  select string_agg(distinct upper(btrim(x->>'code')), '، ') into bad from jsonb_array_elements(p_rows) x where not exists(select 1 from public.currencies c where c.company_id = p_company and c.code = upper(btrim(x->>'code')));
  if bad is not null then raise exception 'عملات غير معرّفة: %. أضفها من «العملات» أولا', bad; end if;
  if exists(select 1 from jsonb_array_elements(p_rows) x where coalesce((x->>'rate')::numeric, 0) <= 0 or (x->>'day')::date is null) then raise exception 'كل سطر يحتاج تاريخا وسعرا أكبر من صفر'; end if;
  if exists(select 1 from jsonb_array_elements(p_rows) x where (x->>'day')::date > public.riyadh_today()) then raise exception 'تاريخ السعر لا يكون في المستقبل'; end if;
  insert into public.currency_rates(company_id, code, day, rate, source)
  select distinct on (upper(btrim(x->>'code')), (x->>'day')::date) p_company, upper(btrim(x->>'code')), (x->>'day')::date, (x->>'rate')::numeric, left(nullif(btrim(x->>'source'), ''), 120)
    from jsonb_array_elements(p_rows) with ordinality q(x, o) order by upper(btrim(x->>'code')), (x->>'day')::date, o desc
  on conflict (company_id, code, day) do update set rate = excluded.rate, source = excluded.source, created_by = excluded.created_by, created_at = now();
  get diagnostics n = row_count;
  perform set_config('waad.rates', '1', true);
  update public.currencies c set rate = r.rate, updated_at = now()
    from (select distinct on (code) code, rate from public.currency_rates where company_id = p_company order by code, day desc) r
   where c.company_id = p_company and c.code = r.code and c.rate <> r.rate;
  perform set_config('waad.rates', '', true);
  return n;
end $$;
select public.b3_patch('public.fx_convert(uuid, jsonb)', array['(select c.rate from public.currencies c where c.company_id = p_company and c.code = cur)', 'public.fx_rate_on(p_company, cur, nullif(p_doc->>''date'', '''')::date)']);
select public.b3_patch('public.fx_reval_preview(uuid, date, jsonb)', array['(select c.rate from public.currencies c where c.company_id = p_company and c.code = x.currency)', 'public.fx_rate_on(p_company, x.currency, p_date)']);

-- ================= 5. one revaluation run =================
-- customers and suppliers are valued from their open invoices, never again from the control accounts' balance
select public.b3_patch('public.fx_acct_preview(uuid, date, jsonb)', array[
  'perform public.need_all_branches(p_company);',
  'perform public.need_all_branches(p_company);
  if exists(select 1 from jsonb_array_elements(coalesce(p_rows, ''[]'')) r where r->>''a'' in (''1200'',''2100'')) then
    raise exception ''أرصدة العملاء والموردين تُقيَّم من فواتيرها المفتوحة، فلا تُقيَّم مرة ثانية من رصيد الحساب''; end if;']);
select public.b3_patch('public.fx_acct_post(uuid, date, jsonb)', array[
  'perform public.ensure_fingap_accounts(p_company);',
  'perform public.ensure_fingap_accounts(p_company);
  if exists(select 1 from public.fx_acct_revals v join jsonb_array_elements(p_rows) r on r->>''a'' = v.account_code where v.company_id = p_company and v.date = p_date) then
    raise exception ''قُيّم حساب من هذه الحسابات في التاريخ نفسه''; end if;']);
create table if not exists public.fx_runs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  date date not null,
  reval_id uuid references public.fx_revaluations(id) on delete set null,
  acct_entry uuid references public.journal_entries(id) on delete set null,
  doc_diff numeric(16,2) not null default 0,
  acct_diff numeric(16,2) not null default 0,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  unique (company_id, date)
);
alter table public.fx_runs enable row level security;
drop policy if exists fx_runs_read on public.fx_runs;
create policy fx_runs_read on public.fx_runs for select using (company_id in (select public.perm_cos('je')) or company_id in (select public.perm_cos('reports')));
revoke all on public.fx_runs from anon, authenticated;
grant select on public.fx_runs to authenticated;
-- open invoices and foreign-currency accounts valued together at one date and one set of rates
create or replace function public.fx_run(p_company uuid, p_date date, p_rates jsonb, p_rows jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare rw jsonb; pv jsonb; dd numeric := 0; ad numeric := 0; vid uuid; jid uuid;
begin
  perform public.require_fin(p_company, 'jepost');
  perform public.need_all_branches(p_company);
  if p_date is null or p_date > public.riyadh_today() then raise exception 'تاريخ إعادة التقييم لا يكون في المستقبل'; end if;
  perform pg_advisory_xact_lock(hashtext('fxrun:' || p_company::text));
  if exists(select 1 from public.fx_runs where company_id = p_company and date = p_date) or exists(select 1 from public.fx_revaluations where company_id = p_company and date = p_date) then
    raise exception 'أُعيد التقييم في هذا التاريخ'; end if;
  -- an account takes the run's rate of its currency unless its own is given
  select coalesce(jsonb_agg(r || jsonb_build_object('rate', coalesce(nullif(r->>'rate', '')::numeric, nullif(p_rates->>a.currency, '')::numeric, public.fx_rate_on(p_company, a.currency, p_date)))), '[]') into rw
    from jsonb_array_elements(coalesce(p_rows, '[]')) r join public.accounts a on a.company_id = p_company and a.code = r->>'a' and a.currency is not null where nullif(r->>'fx', '') is not null;
  pv := public.fx_reval_preview(p_company, p_date, p_rates);
  select coalesce(sum((x->>'diff')::numeric), 0) into dd from jsonb_array_elements(pv) x;
  if jsonb_array_length(pv) > 0 then vid := public.fx_revalue(p_company, p_date, p_rates); end if;
  if jsonb_array_length(rw) > 0 then
    pv := public.fx_acct_preview(p_company, p_date, rw);
    if exists(select 1 from jsonb_array_elements(pv) x where abs((x->>'diff')::numeric) >= 0.01) then
      select coalesce(sum((x->>'diff')::numeric * case when x->>'type' = 'asset' then 1 else -1 end), 0) into ad from jsonb_array_elements(pv) x;
      jid := public.fx_acct_post(p_company, p_date, rw);
    end if;
  end if;
  if vid is null and jid is null then raise exception 'لا فروق صرف تحتاج قيدا في هذا التاريخ'; end if;
  insert into public.fx_runs(company_id, date, reval_id, acct_entry, doc_diff, acct_diff) values (p_company, p_date, vid, jid, dd, ad);
  return jsonb_build_object('docs', dd, 'accounts', ad);
end $$;

-- ================= 6. the group's chart =================
select public.b3_patch('public.group_map_set(uuid, jsonb)', array[
  'if nullif(r->>''group_code'', '''') is null then',
  'if nullif(r->>''group_code'', '''') is not null and coalesce((select a.type from public.accounts a join public.companies c on c.id = a.company_id where c.group_id = p_group and a.code = r->>''group_code'' limit 1),
        (select a.type from public.accounts a where a.company_id = (r->>''company'')::uuid and a.code = r->>''code'' and left(a.code, 1) = left(r->>''group_code'', 1)))
       is distinct from (select a.type from public.accounts a where a.company_id = (r->>''company'')::uuid and a.code = r->>''code'') then
      raise exception ''الحساب % ورمز المجموعة % من نوعين مختلفين (أصل، التزام، ملكية، إيراد، مصروف)'', r->>''code'', r->>''group_code''; end if;
    if nullif(r->>''group_code'', '''') is null then']);
select public.b3_patch('public.group_company_create(uuid, text, text, text, boolean)', array['>= 20 then raise exception ''الحد الأعلى 20 منشأة في المجموعة''', '>= 100 then raise exception ''الحد الأعلى 100 منشأة في المجموعة''']);
-- statement rows re-coded by the mapping: each company's amount goes to its group code, eliminations stay on their own code
create or replace function public.group_remap(p_group uuid, p_rows jsonb) returns table(section text, code text, name text, amount numeric, by_company jsonb, elim numeric)
language sql stable security definer set search_path = public as $$
  with r as (select x->>'section' s, x->>'code' c, x->>'name' n, (x->>'amount')::numeric a, coalesce(x->'by_company', '{}') b, coalesce((x->>'elim')::numeric, 0) e, o from jsonb_array_elements(p_rows) with ordinality q(x, o)),
  k as (select * from r where c is not null and b <> '{}'::jsonb and c <> 'IC'),
  v as (select coalesce(m.group_code, k.c) gc, z.key co, z.value::numeric v, k.s, k.n, k.c from k cross join lateral jsonb_each_text(k.b) z
          left join public.group_coa_map m on m.group_id = p_group and m.company_id = z.key::uuid and m.account_code = k.c),
  p as (select gc, co, sum(v) v from v group by gc, co), g as (select gc, sum(v) v, jsonb_object_agg(co, v) byc from p group by gc),
  el as (select c gc, sum(e) e from k group by c),
  u as (select coalesce(g.gc, el.gc) gc, coalesce(g.v, 0) + coalesce(el.e, 0) a, coalesce(g.byc, '{}'::jsonb) byc, coalesce(el.e, 0) e from g full join el on el.gc = g.gc)
  select coalesce((select k.s from k where k.c = u.gc limit 1), (select v.s from v where v.gc = u.gc limit 1)), u.gc,
         coalesce((select k.n from k where k.c = u.gc limit 1), (select a.name from public.accounts a join public.companies c on c.id = a.company_id where c.group_id = p_group and a.code = u.gc order by c.created_at limit 1), (select v.n from v where v.gc = u.gc limit 1)),
         round(u.a, 2), u.byc, u.e from u where abs(u.a) >= 0.005 or u.e <> 0
  union all select r.s, r.c, r.n, r.a, r.b, r.e from r where r.c is null or r.b = '{}'::jsonb or r.c = 'IC'
$$;
revoke all on function public.group_remap(uuid, jsonb) from public, anon, authenticated;
create or replace function public.group_income_statement_m(p_group uuid, p_from date, p_to date) returns table(section text, code text, name text, amount numeric, by_company jsonb, elim numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.group_need(p_group);
  return query select * from public.group_remap(p_group, (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.group_income_statement(p_group, p_from, p_to) x)) y order by 1 desc, 2;
end $$;
create or replace function public.group_balance_sheet_m(p_group uuid, p_as_of date) returns table(section text, code text, name text, amount numeric, by_company jsonb, elim numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.group_need(p_group);
  return query select * from public.group_remap(p_group, (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from public.group_balance_sheet(p_group, p_as_of) x)) y order by 1, 2 nulls last;
end $$;

-- ================= 7. cost centres in levels =================
alter table public.cost_centers add column if not exists parent_id uuid references public.cost_centers(id) on delete set null;
create index if not exists cost_centers_parent on public.cost_centers(parent_id) where parent_id is not null;
create or replace function public.cc_sub(p_company uuid, p_cc uuid) returns uuid[] language sql stable security definer set search_path = public as $$
  with recursive t as (select c.id, 1 d from public.cost_centers c where c.id = p_cc and c.company_id = p_company
                       union select c.id, t.d + 1 from public.cost_centers c join t on c.parent_id = t.id where c.company_id = p_company and t.d < 12)
  select case when (select auth.uid()) is null or public.is_member(p_company) then coalesce(array_agg(distinct t.id), array[p_cc]) end from t
$$;
create or replace function public.cc_save(p_company uuid, p_doc jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare cid uuid := nullif(p_doc->>'id', '')::uuid; par uuid := nullif(p_doc->>'parent', '')::uuid; up uuid; d int := 0;
begin
  perform public.require_fin(p_company, 'coa');
  if par is not null then
    if not exists(select 1 from public.cost_centers where id = par and company_id = p_company) then raise exception 'المركز الأم غير موجود'; end if;
    if cid is not null and par = any(public.cc_sub(p_company, cid)) then raise exception 'المركز لا يتبع نفسه ولا مركزا تحته'; end if;
    up := par; while up is not null and d < 12 loop d := d + 1; select parent_id into up from public.cost_centers where id = up; end loop;
    if d > 7 then raise exception 'أقصى عمق لمراكز التكلفة 8 مستويات'; end if;
  end if;
  if cid is null then
    insert into public.cost_centers(company_id, code, name, name_en, parent_id) values (p_company, upper(trim(p_doc->>'code')), trim(p_doc->>'name'), nullif(trim(p_doc->>'name_en'), ''), par) returning id into cid;
  else
    update public.cost_centers set code = upper(trim(p_doc->>'code')), name = trim(p_doc->>'name'), name_en = nullif(trim(p_doc->>'name_en'), ''),
      active = coalesce((p_doc->>'active')::boolean, true), parent_id = case when p_doc ? 'parent' then par else parent_id end where id = cid and company_id = p_company;
    if not found then raise exception 'مركز التكلفة غير موجود'; end if;
  end if;
  return cid;
exception when unique_violation then raise exception 'رمز مركز التكلفة مستخدم';
end $$;
-- a centre's budget: its own line for the account, else the lines of the centres under it (never both, so nothing is counted twice)
create or replace function public.cc_budget(p_company uuid, p_year int, p_cc uuid) returns table(account_code text, months numeric[]) language sql stable security definer set search_path = public as $$
  with recursive t as (select c.id, array[c.id] path from public.cost_centers c where c.id = p_cc and c.company_id = p_company
                       union all select c.id, t.path || c.id from public.cost_centers c join t on c.parent_id = t.id where c.company_id = p_company and not c.id = any(t.path) and cardinality(t.path) < 12),
  b as (select t.path, bu.account_code, bu.months from t join public.budgets bu on bu.company_id = p_company and bu.year = p_year and bu.cost_center_id = t.id),
  k as (select b.* from b where not exists(select 1 from b u where u.account_code = b.account_code and cardinality(u.path) < cardinality(b.path) and b.path[1:cardinality(u.path)] = u.path))
  select q.account_code, array_agg(q.v order by q.i) from (select k.account_code, m.i, sum(m.v) v from k cross join lateral unnest(k.months) with ordinality m(v, i) group by 1, 2) q group by 1
$$;
revoke all on function public.cc_budget(uuid, int, uuid) from public, anon, authenticated;
select public.b3_patch('public.budget_report(uuid, integer, uuid, integer)', array[
  '(select bu.account_code, (select sum(v) from unnest(bu.months[1:tm]) v) amt from public.budgets bu
             where bu.company_id = p_company and bu.year = p_year and bu.cost_center_id is not distinct from p_cc)',
  '(select bu.account_code, (select sum(v) from unnest(bu.months[1:tm]) v) amt from public.budgets bu
             where p_cc is null and bu.company_id = p_company and bu.year = p_year and bu.cost_center_id is null
            union all select cb.account_code, (select sum(v) from unnest(cb.months[1:tm]) v) from public.cc_budget(p_company, p_year, p_cc) cb where p_cc is not null)',
  'l.cost_center_id = p_cc', 'l.cost_center_id = any(public.cc_sub(p_company, p_cc))']);
-- the nearest centre going up that has its own budget; what is spent under it counts against it
create or replace function public.cc_budget_owner(p_company uuid, p_cc uuid, p_y1 int, p_y2 int) returns uuid language plpgsql stable security definer set search_path = public as $$
declare c uuid := p_cc; d int := 0;
begin
  while c is not null and d < 12 loop
    if exists(select 1 from public.budgets where company_id = p_company and year in (p_y1, p_y2) and cost_center_id = c) then return c; end if;
    select parent_id into c from public.cost_centers where id = c and company_id = p_company; d := d + 1;
  end loop;
  return null;
end $$;
revoke all on function public.cc_budget_owner(uuid, uuid, int, int) from public, anon, authenticated;
select public.b3_patch('public.budget_position(uuid, uuid, text, numeric, date)', array[
  'case when p_cc is not null and exists(select 1 from public.budgets where company_id = p_company and year in (extract(year from f.fy_from), extract(year from f.fy_to)) and cost_center_id = p_cc) then p_cc end',
  'public.cc_budget_owner(p_company, p_cc, extract(year from f.fy_from)::int, extract(year from f.fy_to)::int)',
  'l.cost_center_id = v_cc', 'l.cost_center_id = any(public.cc_sub(p_company, v_cc))']);
select public.b3_patch('public.budget_committed(uuid, uuid, text, date, date)', array['o.cost_center_id = p_cc', 'o.cost_center_id = any(public.cc_sub(p_company, p_cc))']);
select public.b3_patch('public.budget_control(uuid, date)', array['l.cost_center_id = k.cost_center_id', 'l.cost_center_id = any(public.cc_sub(p_company, k.cost_center_id))']);

-- ================= 8. department budgets =================
create table if not exists public.budget_rounds (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  year int not null check (year between 2000 and 2100),
  title text not null check (length(btrim(title)) between 2 and 120),
  due date,
  status text not null default 'open' check (status in ('open','closed')),
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists budget_rounds_co on public.budget_rounds(company_id, year);
create table if not exists public.budget_subs (
  id uuid primary key default gen_random_uuid(),
  round_id uuid not null references public.budget_rounds(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  cost_center_id uuid not null references public.cost_centers(id) on delete cascade,
  owner_user uuid references auth.users(id) on delete set null,
  status text not null default 'todo' check (status in ('todo','submitted','returned','approved')),
  version int not null default 0,
  rows jsonb not null default '[]',
  note text check (note is null or length(note) <= 1000),
  decide_note text check (decide_note is null or length(decide_note) <= 1000),
  submitted_by uuid, submitted_at timestamptz,
  decided_by uuid, decided_at timestamptz,
  updated_at timestamptz not null default now(),
  unique (round_id, cost_center_id)
);
create index if not exists budget_subs_co on public.budget_subs(company_id, status);
create index if not exists budget_subs_owner on public.budget_subs(owner_user) where owner_user is not null;
create table if not exists public.budget_sub_versions (
  id bigint generated always as identity primary key,
  sub_id uuid not null references public.budget_subs(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  version int not null,
  rows jsonb not null,
  total_rev numeric(16,2) not null default 0,
  total_exp numeric(16,2) not null default 0,
  by_user uuid default auth.uid(),
  at timestamptz not null default now(),
  unique (sub_id, version)
);
create index if not exists budget_sub_versions_co on public.budget_sub_versions(company_id);
alter table public.budget_rounds enable row level security; alter table public.budget_subs enable row level security; alter table public.budget_sub_versions enable row level security;
drop policy if exists budget_rounds_read on public.budget_rounds;
create policy budget_rounds_read on public.budget_rounds for select using (company_id in (select public.perm_cos('coa')) or company_id in (select public.perm_cos('reports')));
drop policy if exists budget_subs_read on public.budget_subs;
create policy budget_subs_read on public.budget_subs for select using (company_id in (select public.perm_cos('coa')) or company_id in (select public.perm_cos('reports')));
drop policy if exists budget_sub_versions_read on public.budget_sub_versions;
create policy budget_sub_versions_read on public.budget_sub_versions for select using (company_id in (select public.perm_cos('coa')) or company_id in (select public.perm_cos('reports')));
revoke all on public.budget_rounds, public.budget_subs, public.budget_sub_versions from anon, authenticated;
grant select on public.budget_rounds, public.budget_subs, public.budget_sub_versions to authenticated;
drop trigger if exists block_change on public.budget_sub_versions;
create trigger block_change before update or delete on public.budget_sub_versions for each row execute function public.block_change();

create or replace function public.budget_fin(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, array['owner','admin','finance']) and public.module_on(p_company, 'finance'), false) $$;
revoke all on function public.budget_fin(uuid) from public, anon, authenticated;
-- the manager of the cost centre (cost_centers.owner_user, 0288), still working in the company
create or replace function public.budget_sub_mine(p_sub public.budget_subs) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.aal_ok() and p_sub.owner_user = (select auth.uid()) and exists(select 1 from public.members m where m.company_id = p_sub.company_id and m.user_id = (select auth.uid()) and public.member_live(m.employee_id, m.role)), false) $$;
revoke all on function public.budget_sub_mine(public.budget_subs) from public, anon, authenticated;

create or replace function public.budget_round_open(p_company uuid, p jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare rid uuid;
begin
  if not public.budget_fin(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.cost_centers where company_id = p_company and active and owner_user is not null) then raise exception 'حدد مسؤولا لمركز تكلفة واحد على الأقل، فهو من يرفع موازنته'; end if;
  if exists(select 1 from public.budget_rounds where company_id = p_company and year = (p->>'year')::int and status = 'open') then raise exception 'توجد دورة موازنة مفتوحة لهذه السنة'; end if;
  insert into public.budget_rounds(company_id, year, title, due) values (p_company, (p->>'year')::int, coalesce(nullif(btrim(p->>'title'), ''), 'موازنة ' || (p->>'year')), nullif(p->>'due', '')::date) returning id into rid;
  insert into public.budget_subs(round_id, company_id, cost_center_id, owner_user) select rid, p_company, c.id, c.owner_user from public.cost_centers c where c.company_id = p_company and c.active and c.owner_user is not null;
  return rid;
end $$;
create or replace function public.budget_round_close(p_round uuid) returns void language plpgsql security definer set search_path = public as $$
declare r public.budget_rounds;
begin
  select * into r from public.budget_rounds where id = p_round for update;
  if not found or not public.budget_fin(r.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.budget_rounds set status = 'closed' where id = p_round;
end $$;
create or replace function public.budget_subs_list(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare fin boolean := public.budget_fin(p_company);
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'round', r.id, 'title', r.title, 'year', r.year, 'due', r.due, 'open', r.status = 'open', 'cc', c.id, 'cc_name', c.code || ' · ' || c.name, 'status', s.status, 'version', s.version,
      'mine', public.budget_sub_mine(s), 'owner', (select coalesce(e.full_name, u.email) from auth.users u left join public.members m on m.user_id = u.id and m.company_id = p_company left join public.employees e on e.id = m.employee_id where u.id = s.owner_user limit 1),
      'rev', v.total_rev, 'exp', v.total_exp, 'submitted_at', s.submitted_at, 'decide_note', s.decide_note) order by r.year desc, r.created_at desc, c.code), '[]')
    from public.budget_subs s join public.budget_rounds r on r.id = s.round_id join public.cost_centers c on c.id = s.cost_center_id left join public.budget_sub_versions v on v.sub_id = s.id and v.version = s.version
   where s.company_id = p_company and (fin or public.budget_sub_mine(s)));
end $$;
create or replace function public.budget_sub_get(p_sub uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare s public.budget_subs; r public.budget_rounds; sub uuid[]; fin boolean;
begin
  select * into s from public.budget_subs where id = p_sub;
  if found then fin := public.budget_fin(s.company_id); end if;
  if s.id is null or not (fin or public.budget_sub_mine(s)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into r from public.budget_rounds where id = s.round_id;
  sub := public.cc_sub(s.company_id, s.cost_center_id);
  return jsonb_build_object('id', s.id, 'status', s.status, 'version', s.version, 'note', s.note, 'decide_note', s.decide_note, 'title', r.title, 'year', r.year, 'due', r.due, 'open', r.status = 'open', 'rows', s.rows, 'fin', fin, 'mine', public.budget_sub_mine(s),
    'cc_name', (select c.code || ' · ' || c.name from public.cost_centers c where c.id = s.cost_center_id),
    -- the department's own centre only: last year's figures of its lines, nothing about the rest of the company
    'accounts', (select coalesce(jsonb_agg(jsonb_build_object('code', a.code, 'name', a.name, 'name_en', a.name_en, 'type', a.type,
        'last', coalesce((select sum(case when a.type = 'rev' then l.credit - l.debit else l.debit - l.credit end) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
                           where l.company_id = s.company_id and l.account_code = a.code and l.cost_center_id = any(sub) and e.source <> 'closing' and extract(year from e.date) = r.year - 1), 0)) order by a.type desc, a.code), '[]')
      from public.accounts a where a.company_id = s.company_id and not a.is_header and not a.inactive and a.type in ('rev','exp')),
    'versions', (select coalesce(jsonb_agg(jsonb_build_object('version', v.version, 'rev', v.total_rev, 'exp', v.total_exp, 'at', v.at, 'rows', v.rows) order by v.version desc), '[]') from public.budget_sub_versions v where v.sub_id = s.id));
end $$;
create or replace function public.budget_sub_save(p_sub uuid, p_rows jsonb, p_submit boolean, p_note text default null) returns int language plpgsql security definer set search_path = public as $$
declare s public.budget_subs; x jsonb; rw jsonb := '[]'; rv numeric := 0; ex numeric := 0; t text; m numeric[]; n int;
begin
  select * into s from public.budget_subs where id = p_sub for update;
  if s.id is null or not public.budget_sub_mine(s) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if (select status from public.budget_rounds where id = s.round_id) <> 'open' then raise exception 'دورة الموازنة مغلقة'; end if;
  if s.status not in ('todo','returned') then raise exception 'الموازنة مرفوعة؛ تعدّلها إذا أعادتها المالية'; end if;
  for x in select * from jsonb_array_elements(coalesce(p_rows, '[]')) loop
    select type into t from public.accounts where company_id = s.company_id and code = x->>'a' and not is_header and type in ('rev','exp');
    if t is null then raise exception 'الموازنة لحسابات الإيرادات والمصروفات فقط (%)', x->>'a'; end if;
    select array_agg(round(coalesce(nullif(q, 'null')::numeric, 0), 2) order by o) into m from jsonb_array_elements_text(x->'m') with ordinality z(q, o);
    if coalesce(cardinality(m), 0) <> 12 or exists(select 1 from unnest(m) v where v < 0) then raise exception 'الموازنة 12 شهرا بأرقام موجبة'; end if;
    if (select sum(v) from unnest(m) v) = 0 then continue; end if;
    if t = 'rev' then rv := rv + (select sum(v) from unnest(m) v); else ex := ex + (select sum(v) from unnest(m) v); end if;
    rw := rw || jsonb_build_array(jsonb_build_object('a', x->>'a', 'm', to_jsonb(m), 'n', left(nullif(btrim(x->>'n'), ''), 300)));
  end loop;
  if p_submit and jsonb_array_length(rw) = 0 then raise exception 'أدخل موازنة بند واحد على الأقل'; end if;
  n := s.version + case when p_submit then 1 else 0 end;
  update public.budget_subs set rows = rw, note = left(nullif(btrim(p_note), ''), 1000), version = n, status = case when p_submit then 'submitted' else status end,
    submitted_by = case when p_submit then (select auth.uid()) else submitted_by end, submitted_at = case when p_submit then now() else submitted_at end, updated_at = now() where id = p_sub;
  if p_submit then insert into public.budget_sub_versions(sub_id, company_id, version, rows, total_rev, total_exp) values (p_sub, s.company_id, n, rw, rv, ex); end if;
  return n;
end $$;
-- approval writes the approved version into the budget of that centre and year (0113 budgets); a return needs a reason
create or replace function public.budget_sub_decide(p_sub uuid, p_ok boolean, p_note text default null) returns void language plpgsql security definer set search_path = public as $$
declare s public.budget_subs;
begin
  select * into s from public.budget_subs where id = p_sub for update;
  if s.id is null or not public.budget_fin(s.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if s.status <> 'submitted' then raise exception 'الموازنة ليست بانتظار الاعتماد'; end if;
  if s.submitted_by = (select auth.uid()) and not public.has_role(s.company_id, array['owner']) then raise exception 'لا تعتمد موازنة رفعتها بنفسك'; end if;
  if not coalesce(p_ok, false) and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الإعادة'; end if;
  if p_ok then perform public.budget_save(s.company_id, (select year from public.budget_rounds where id = s.round_id), s.cost_center_id, s.rows); end if;
  update public.budget_subs set status = case when p_ok then 'approved' else 'returned' end, decide_note = left(nullif(btrim(p_note), ''), 1000), decided_by = (select auth.uid()), decided_at = now(), updated_at = now() where id = p_sub;
end $$;

-- ================= 9. capital budget =================
create table if not exists public.capex_budgets (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  fy_to date not null,
  cost_center_id uuid references public.cost_centers(id) on delete cascade,
  amount numeric(16,2) not null check (amount >= 0),
  note text check (note is null or length(note) <= 300),
  updated_by uuid default auth.uid(),
  updated_at timestamptz not null default now(),
  unique nulls not distinct (company_id, fy_to, cost_center_id)
);
alter table public.capex_budgets enable row level security;
drop policy if exists capex_budgets_read on public.capex_budgets;
create policy capex_budgets_read on public.capex_budgets for select using (company_id in (select public.perm_cos('coa')) or company_id in (select public.perm_cos('reports')));
revoke all on public.capex_budgets from anon, authenticated;
grant select on public.capex_budgets to authenticated;
create or replace function public.capex_budget_set(p_company uuid, p_day date, p_cc uuid, p_amount numeric, p_note text default null) returns void language plpgsql security definer set search_path = public as $$
declare f record;
begin
  perform public.require_fin(p_company, 'coa');
  if p_cc is not null and not exists(select 1 from public.cost_centers where id = p_cc and company_id = p_company) then raise exception 'مركز التكلفة غير موجود'; end if;
  if p_amount is not null and p_amount < 0 then raise exception 'المبلغ لا يكون سالبا'; end if;
  select * into f from public.fy_bounds(p_company, coalesce(p_day, public.riyadh_today()));
  insert into public.capex_budgets(company_id, fy_to, cost_center_id, amount, note) values (p_company, f.fy_to, p_cc, coalesce(p_amount, 0), left(nullif(btrim(p_note), ''), 300))
  on conflict (company_id, fy_to, cost_center_id) do update set amount = excluded.amount, note = excluded.note, updated_by = (select auth.uid()), updated_at = now();
end $$;
-- internal: spent = assets bought + costs of projects under construction in the fiscal year (an asset capitalised from a project is not
-- counted again); committed = open purchase orders in a capital spend category + approved capital requests without an order yet
create or replace function public.capex_position(p_company uuid, p_cc uuid, p_amount numeric, p_date date, p_skip_po uuid default null, p_skip_req uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare f record; v uuid := p_cc; d int := 0; ccs_ uuid[]; b numeric; sp numeric; cm numeric;
begin
  select * into f from public.fy_bounds(p_company, coalesce(p_date, public.riyadh_today()));
  while v is not null and d < 12 and not exists(select 1 from public.capex_budgets where company_id = p_company and fy_to = f.fy_to and cost_center_id = v and amount > 0) loop
    select parent_id into v from public.cost_centers where id = v and company_id = p_company; d := d + 1; end loop;
  select amount into b from public.capex_budgets where company_id = p_company and fy_to = f.fy_to and cost_center_id is not distinct from v;
  if coalesce(b, 0) = 0 then return jsonb_build_object('has', false); end if;
  if v is not null then ccs_ := public.cc_sub(p_company, v); end if;
  select coalesce((select sum(a.cost) from public.fixed_assets a where a.company_id = p_company and a.acquire_date between f.fy_from and f.fy_to and (ccs_ is null or a.cost_center_id = any(ccs_))
                     and not exists(select 1 from public.cwip_projects w where w.asset_id = a.id)), 0)
       + coalesce((select sum(c.amount) from public.cwip_costs c join public.cwip_projects w on w.id = c.project_id where w.company_id = p_company and c.date between f.fy_from and f.fy_to and (ccs_ is null or w.cost_center_id = any(ccs_))), 0) into sp;
  select coalesce((select sum(round(l.amount * (1 - least(coalesce(l.billed, 0) / nullif(l.qty, 0), 1)), 2)) from public.purchase_orders o join public.purchase_order_lines l on l.order_id = o.id join public.spend_categories s on s.id = o.spend_cat_id and s.capex
                    where o.company_id = p_company and o.status = 'open' and coalesce(o.appr, 'approved') = 'approved' and o.date between f.fy_from and f.fy_to and o.id is distinct from p_skip_po and (ccs_ is null or o.cost_center_id = any(ccs_))), 0)
       + coalesce((select sum((select coalesce(sum(coalesce((x->>'qty')::numeric, 0) * coalesce((x->>'price')::numeric, 0)), 0) from jsonb_array_elements(coalesce(r.payload->'lines', '[]')) x)) from public.requests r join public.employees e on e.id = r.employee_id
                    where r.company_id = p_company and r.kind = 'purchase' and r.status = 'approved' and r.payload->>'capex' = 'true' and coalesce(r.from_date, r.created_at::date) between f.fy_from and f.fy_to and r.id is distinct from p_skip_req
                      and (ccs_ is null or e.cost_center_id = any(ccs_)) and not exists(select 1 from public.purchase_orders o where o.request_id = r.id)), 0) into cm;
  return jsonb_build_object('has', true, 'capex', true, 'year', extract(year from f.fy_to), 'fy_from', f.fy_from, 'fy_to', f.fy_to, 'budget', b, 'actual', sp, 'committed', cm, 'amount', coalesce(p_amount, 0),
    'after', sp + cm + coalesce(p_amount, 0), 'remaining', b - sp - cm, 'over', sp + cm + coalesce(p_amount, 0) > b, 'cc', (select name from public.cost_centers where id = v), 'cc_id', v);
end $$;
revoke all on function public.capex_position(uuid, uuid, numeric, date, uuid, uuid) from public, anon, authenticated;
create or replace function public.capex_overview(p_company uuid, p_day date default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare f record;
begin
  if not (public.fin_can(p_company, 'reports') or public.fin_can(p_company, 'coa')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.need_all_branches(p_company);
  select * into f from public.fy_bounds(p_company, coalesce(p_day, public.riyadh_today()));
  return jsonb_build_object('fy_from', f.fy_from, 'fy_to', f.fy_to, 'rows', (select coalesce(jsonb_agg(public.capex_position(p_company, b.cost_center_id, 0, f.fy_to) || jsonb_build_object('note', b.note) order by b.cost_center_id nulls first), '[]')
    from public.capex_budgets b where b.company_id = p_company and b.fy_to = f.fy_to and b.amount > 0),
    'requests', (select coalesce(jsonb_agg(jsonb_build_object('no', r.id, 'date', r.created_at::date, 'emp', e.full_name, 'status', r.status, 'lines', r.payload->'lines') order by r.created_at desc), '[]')
      from public.requests r join public.employees e on e.id = r.employee_id where r.company_id = p_company and r.kind = 'purchase' and r.payload->>'capex' = 'true' and r.created_at::date between f.fy_from and f.fy_to));
end $$;
select public.b3_patch('public.requests_budget_guard()', array[
  'b := public.budget_position(', 'b := case when new.kind = ''purchase'' and new.payload->>''capex'' = ''true'' then public.capex_position(new.company_id, (select cost_center_id from public.employees where id = new.employee_id),
        coalesce(new.amount, (select sum(coalesce((x->>''qty'')::numeric, 0) * coalesce((x->>''price'')::numeric, 0)) from jsonb_array_elements(coalesce(new.payload->''lines'', ''[]'')) x), 0), coalesce(new.from_date, current_date), null, new.id)
      else public.budget_position(',
  'coalesce(new.from_date, current_date));', 'coalesce(new.from_date, current_date)) end;']);
select public.b3_patch('public.request_budget(uuid)', array[
  'return public.budget_position(', 'if r.kind = ''purchase'' and r.payload->>''capex'' = ''true'' then
    return public.capex_position(r.company_id, e.cost_center_id, amt, coalesce(r.from_date, current_date), null, r.id) || jsonb_build_object(''block'', (select budget_block from public.companies where id = r.company_id));
  end if;
  return public.budget_position(']);
-- the request's own check rebuilds its payload: the capital mark stays
select public.b3_patch('public.purchase_request_check()', array[
  'case when allcat then ''{"catalog":true}''::jsonb else ''{}''::jsonb end;', 'case when allcat then ''{"catalog":true}''::jsonb else ''{}''::jsonb end || case when new.payload->>''capex'' = ''true'' then ''{"capex":"true"}''::jsonb else ''{}''::jsonb end;']);
-- a capital order over the capital budget is refused where the company blocks spending over budget
create or replace function public.po_capex_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare b jsonb;
begin
  if new.status = 'open' and new.total > 0 and exists(select 1 from public.spend_categories where id = new.spend_cat_id and capex) and coalesce((select budget_block from public.companies where id = new.company_id), false) then
    b := public.capex_position(new.company_id, new.cost_center_id, new.total, new.date, new.id, new.request_id);
    if coalesce((b->>'over')::boolean, false) then raise exception 'أمر الشراء يتجاوز الموازنة الرأسمالية (المتبقي % ريال)', round((b->>'remaining')::numeric, 2); end if;
  end if;
  return new;
end $$;
drop trigger if exists po_capex_guard on public.purchase_orders;
create constraint trigger po_capex_guard after insert or update of total, spend_cat_id, cost_center_id on public.purchase_orders deferrable initially deferred for each row execute function public.po_capex_guard();

-- ================= 10. depreciation of past months for one asset =================
alter table public.asset_depreciation add column if not exists catchup boolean not null default false;
-- the months from the asset's purchase to the last month already run that it has no depreciation for, computed with the asset's own
-- method and posted in ONE entry dated today (closed months stay as they are). p_post false = the figures only.
create or replace function public.asset_dep_catchup(p_asset uuid, p_date date default null, p_post boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.fixed_assets; last date; m date; amt numeric; fr numeric; fst text; rw jsonb := '[]'; tot numeric := 0; ff numeric; eid uuid; br uuid; d date := coalesce(p_date, public.riyadh_today());
begin
  select * into a from public.fixed_assets where id = p_asset for update;
  if not found then raise exception 'الأصل غير موجود'; end if;
  perform public.require_fin(a.company_id, 'je');
  perform public.need_all_branches(a.company_id);
  if a.status <> 'active' then raise exception 'الأصل مستبعد'; end if;
  if d > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  select max(period) into last from public.asset_depreciation where company_id = a.company_id;
  if last is null then raise exception 'لم يُشغّل إهلاك شهري بعد: شغّله من شاشة الأصول وسيشمل هذا الأصل'; end if;
  select coalesce((select dep_first from public.fin_settings where company_id = a.company_id), 'full') into fst;
  begin   -- worked out month after month on the real tables, then undone: the figures are what the monthly run would have posted
    m := date_trunc('month', a.acquire_date)::date;
    while m <= last loop
      if not exists(select 1 from public.asset_depreciation where asset_id = p_asset and period = m) then
        select x.amount, x.frac into amt, fr from public.asset_month_dep(p_asset, m, fst) x;
        if amt > 0 then
          if not exists(select 1 from public.asset_depreciation where asset_id = p_asset) then update public.fixed_assets set first_frac = fr where id = p_asset and first_frac is null; ff := fr; end if;
          insert into public.asset_depreciation(asset_id, company_id, period, amount, catchup) values (p_asset, a.company_id, m, amt, true);
          rw := rw || jsonb_build_array(jsonb_build_object('month', to_char(m, 'YYYY-MM'), 'amount', amt)); tot := tot + amt;
        end if;
      end if;
      m := (m + interval '1 month')::date;
    end loop;
    raise exception using errcode = 'WB306';
  exception when sqlstate 'WB306' then null; end;
  if p_post then
    if tot <= 0 then raise exception 'لا أشهر سابقة بلا إهلاك لهذا الأصل'; end if;
    br := public.asset_branch(p_asset);
    eid := public.post_journal(a.company_id, d, 'إهلاك أشهر سابقة (' || (rw->0->>'month') || ' إلى ' || (rw->(jsonb_array_length(rw) - 1)->>'month') || ') — ' || a.name, 'asset', a.id,
      jsonb_build_array(jsonb_build_object('a', a.expense_account, 'd', tot, 'br', br), jsonb_build_object('a', a.accum_account, 'c', tot, 'br', br)));
    if ff is not null then update public.fixed_assets set first_frac = ff where id = p_asset and first_frac is null; end if;
    insert into public.asset_depreciation(asset_id, company_id, period, amount, entry_id, catchup) select p_asset, a.company_id, ((x->>'month') || '-01')::date, (x->>'amount')::numeric, eid, true from jsonb_array_elements(rw) x;
  end if;
  return jsonb_build_object('rows', rw, 'total', tot, 'entry', eid);
end $$;
create or replace function public.asset_dep_catchup_undo(p_asset uuid) returns void language plpgsql security definer set search_path = public as $$
declare a public.fixed_assets; eid uuid;
begin
  select * into a from public.fixed_assets where id = p_asset for update;
  if not found then raise exception 'الأصل غير موجود'; end if;
  perform public.require_fin(a.company_id, 'je');
  perform public.need_all_branches(a.company_id);
  select entry_id into eid from public.asset_depreciation where asset_id = p_asset and catchup order by id desc limit 1;
  if eid is null then raise exception 'لا إهلاك لأشهر سابقة على هذا الأصل'; end if;
  if a.status <> 'active' or exists(select 1 from public.asset_events v where v.asset_id = p_asset and v.kind in ('partial','impair','reversal','revalue') and v.date >= (select date from public.journal_entries where id = eid))
     or exists(select 1 from public.asset_depreciation x where x.asset_id = p_asset and not x.catchup and x.id > (select max(id) from public.asset_depreciation where entry_id = eid)) then
    raise exception 'سُجّلت عملية أو إهلاك على الأصل بعد هذا القيد — لا يُلغى'; end if;
  perform public.post_journal(a.company_id, public.riyadh_today(), 'إلغاء إهلاك أشهر سابقة — ' || a.name, 'reversal', null,
    (select jsonb_agg(jsonb_build_object('a', account_code, 'd', credit, 'c', debit, 'br', branch_id)) from public.journal_lines where entry_id = eid), eid);
  delete from public.asset_depreciation where asset_id = p_asset and entry_id = eid and catchup;
  if not exists(select 1 from public.asset_depreciation where asset_id = p_asset) then update public.fixed_assets set first_frac = null where id = p_asset; end if;
end $$;
select public.b3_patch('public.depreciation_undo(uuid)', array[
  'select entry_id into eid from public.asset_depreciation where company_id = p_company and period = last limit 1;',
  'if exists(select 1 from public.asset_depreciation where company_id = p_company and period = last and catchup) then
    raise exception ''ألغِ أولا إهلاك الأشهر السابقة للأصل «%»'', (select f.name from public.asset_depreciation d join public.fixed_assets f on f.id = d.asset_id where d.company_id = p_company and d.period = last and d.catchup limit 1); end if;
  select entry_id into eid from public.asset_depreciation where company_id = p_company and period = last limit 1;']);

-- ================= 11. tax depreciation and deferred tax =================
create table if not exists public.tax_dep_open (
  company_id uuid not null references public.companies(id) on delete cascade,
  grp int not null check (grp between 1 and 9),
  year_end date not null,
  value numeric(16,2) not null check (value >= 0),
  primary key (company_id, grp)
);
alter table public.tax_dep_open enable row level security;
drop policy if exists tax_dep_open_read on public.tax_dep_open;
create policy tax_dep_open_read on public.tax_dep_open for select using (company_id in (select public.perm_cos('reports')));
revoke all on public.tax_dep_open from anon, authenticated;
grant select on public.tax_dep_open to authenticated;
-- the remaining value of a group at the end of the last year filed outside Waad
create or replace function public.tax_dep_open_set(p_company uuid, p_grp int, p_year_end date, p_value numeric) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'je');
  if p_value is null then delete from public.tax_dep_open where company_id = p_company and grp = p_grp; return; end if;
  insert into public.tax_dep_open values (p_company, p_grp, (public.fy_bounds(p_company, p_year_end)).fy_to, round(p_value, 2)) on conflict (company_id, grp) do update set year_end = excluded.year_end, value = excluded.value;
end $$;
-- the five groups of Art. 17(b); a group the company already defined is left alone
create or replace function public.tax_groups_seed(p_company uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'je');
  insert into public.tax_dep_groups(company_id, grp, name, rate_pct) values
    (p_company, 1, 'المباني الثابتة', 5), (p_company, 2, 'المباني الصناعية والزراعية المتنقلة', 10),
    (p_company, 3, 'المصانع والآلات والمكائن والأجهزة والبرمجيات والمعدات وسيارات الركوب والشحن', 25),
    (p_company, 4, 'مصاريف المسح الجيولوجي والتنقيب والأعمال التمهيدية لاستخراج الموارد الطبيعية', 20),
    (p_company, 5, 'الأصول الأخرى الملموسة وغير الملموسة كالأثاث والشهرة', 10) on conflict (company_id, grp) do nothing;
end $$;
-- pure, Art. 17(d,e,g): one year of a group. Remaining value = last year's remainder after its depreciation + 50% of the cost put in use
-- this year and last − 50% of the proceeds of this year and last, never below zero (the excess is income); depreciation = rate × that value
create or replace function public.tax_pool_year(p_prev numeric, p_add numeric, p_add_prev numeric, p_disp numeric, p_disp_prev numeric, p_rate numeric) returns jsonb language sql immutable as $$
  select jsonb_build_object('base', greatest(v, 0), 'excess', greatest(-v, 0), 'dep', round(greatest(v, 0) * p_rate / 100, 2), 'close', greatest(v, 0) - round(greatest(v, 0) * p_rate / 100, 2))
    from (select round(p_prev + 0.5 * (p_add + p_add_prev) - 0.5 * (p_disp + p_disp_prev), 2) v) z $$;
create or replace function public.tax_dep_calc(p_company uuid, p_year_end date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare ye date; g record; f record; o record; y date; pv numeric; ad numeric; ap numeric; ds numeric; dp numeric; r jsonb; pr numeric; out_ jsonb := '[]'; tot numeric := 0; exc numeric := 0; bk numeric; y0 date;
begin
  perform public.require_fin(p_company, 'reports');
  perform public.need_all_branches(p_company);
  select * into f from public.fy_bounds(p_company, p_year_end); ye := f.fy_to;
  for g in select * from public.tax_dep_groups where company_id = p_company order by grp loop
    select * into o from public.tax_dep_open where company_id = p_company and grp = g.grp and year_end < ye;
    pv := 0; ap := 0; dp := 0; r := null; pr := 0;
    select min(fa.acquire_date) into y0 from public.fixed_assets fa join public.asset_categories c on c.id = fa.category_id where fa.company_id = p_company and c.tax_group = g.grp;
    y := case when o.year_end is not null then o.year_end else (public.fy_bounds(p_company, coalesce(y0, ye))).fy_to end;
    while y <= ye loop
      select coalesce(sum(fa.cost) filter (where fa.acquire_date between b.fy_from and b.fy_to), 0), coalesce(sum(coalesce(fa.disposal_amount, 0)) filter (where fa.disposed_on between b.fy_from and b.fy_to), 0) into ad, ds
        from public.fy_bounds(p_company, y) b left join public.fixed_assets fa on fa.company_id = p_company and fa.category_id in (select c.id from public.asset_categories c where c.company_id = p_company and c.tax_group = g.grp);
      if o.year_end is not null and y = o.year_end then pv := o.value;   -- the opening value already carries that year; its second halves come next year
      else pr := pv; r := public.tax_pool_year(pv, ad, ap, ds, dp, coalesce(g.rate_pct, 0)); pv := (r->>'close')::numeric; end if;
      if y = ye then exit; end if;
      ap := ad; dp := ds; y := (public.fy_bounds(p_company, y + 1)).fy_to;
    end loop;
    if r is null then r := public.tax_pool_year(0, 0, 0, 0, 0, 0); ad := 0; ds := 0; end if;
    out_ := out_ || jsonb_build_array(r || jsonb_build_object('grp', g.grp, 'name', g.name, 'rate', g.rate_pct, 'open', pr, 'add', ad, 'add_prev', ap, 'disp', ds, 'disp_prev', dp, 'opening', o.value, 'opening_on', o.year_end));
    tot := tot + (r->>'dep')::numeric; exc := exc + (r->>'excess')::numeric;
  end loop;
  select coalesce(sum(d.amount), 0) into bk from public.asset_depreciation d where d.company_id = p_company and d.period between f.fy_from and ye;
  return jsonb_build_object('from', f.fy_from, 'to', ye, 'groups', out_, 'tax_dep', tot, 'excess', exc, 'book_dep', bk, 'diff', bk - tot + exc,
    'ungrouped', (select count(*) from public.fixed_assets fa left join public.asset_categories c on c.id = fa.category_id where fa.company_id = p_company and fa.acquire_date <= ye and (fa.status = 'active' or fa.disposed_on > ye) and c.tax_group is null),
    'assets', (select coalesce(jsonb_agg(jsonb_build_object('code', fa.code, 'name', fa.name, 'grp', c.tax_group, 'acquired', fa.acquire_date, 'cost', fa.cost, 'in_year', case when fa.acquire_date >= f.fy_from then round(fa.cost / 2, 2) when fa.acquire_date >= (f.fy_from - interval '1 year')::date then fa.cost - round(fa.cost / 2, 2) else 0 end,
        'disposed', fa.disposed_on, 'proceeds', fa.disposal_amount, 'book_dep', coalesce((select sum(d.amount) from public.asset_depreciation d where d.asset_id = fa.id and d.period between f.fy_from and ye), 0),
        'nbv', case when fa.disposed_on <= ye then 0 else fa.cost + fa.acc_adj - fa.impaired - coalesce((select sum(d.amount) from public.asset_depreciation d where d.asset_id = fa.id and d.period <= ye), 0) end) order by c.tax_group nulls last, fa.code), '[]')
      from public.fixed_assets fa left join public.asset_categories c on c.id = fa.category_id where fa.company_id = p_company and fa.acquire_date <= ye and (fa.disposed_on is null or fa.disposed_on >= f.fy_from)));
end $$;
alter table public.book_adjustments add column if not exists auto_key text;
create unique index if not exists book_adjustments_auto on public.book_adjustments(company_id, book, year_end, auto_key) where auto_key is not null;
-- the difference between the two depreciations goes to the tax book as a temporary difference (one line a year, updated when run again)
create or replace function public.tax_dep_to_book(p_company uuid, p_year_end date) returns numeric language plpgsql security definer set search_path = public as $$
declare x jsonb;
begin
  perform public.require_fin(p_company, 'je');
  x := public.tax_dep_calc(p_company, p_year_end);
  insert into public.book_adjustments(company_id, book, year_end, label, amount, kind, note, auto_key)
  values (p_company, 'tax', (x->>'to')::date, 'فرق الإهلاك المحاسبي عن الضريبي (م17)', (x->>'diff')::numeric, 'temporary', 'محاسبي ' || (x->>'book_dep') || ' وضريبي ' || (x->>'tax_dep'), 'dep')
  on conflict (company_id, book, year_end, auto_key) where auto_key is not null do update set amount = excluded.amount, note = excluded.note, label = excluded.label;
  return (x->>'diff')::numeric;
end $$;
-- IAS 12: carrying amount against tax base at the year end, from the books. + = taxable difference (a liability), − = deductible.
create or replace function public.deferred_tax_calc(p_company uuid, p_year_end date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare t jsonb; ye date; f0 date; c public.companies; nb numeric; tb numeric; rw jsonb; td numeric; op numeric; fp numeric;
begin
  perform public.require_fin(p_company, 'reports');
  t := public.tax_dep_calc(p_company, p_year_end); ye := (t->>'to')::date; f0 := (t->>'from')::date;
  select * into c from public.companies where id = p_company;
  select coalesce(sum((x->>'nbv')::numeric) filter (where x->>'grp' is not null), 0) into nb from jsonb_array_elements(t->'assets') x;
  select coalesce(sum((x->>'close')::numeric), 0) into tb from jsonb_array_elements(t->'groups') x;
  -- the second half of this year's additions enters the pool next year, so it is still tax value at the year end; same for proceeds
  tb := tb + coalesce((select sum((x->>'add')::numeric - (x->>'disp')::numeric) / 2 from jsonb_array_elements(t->'groups') x), 0);
  with b as (select l.account_code code, sum(l.debit - l.credit) dr from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
              where l.company_id = p_company and e.date <= ye and l.account_code in ('2500','2510','2520','1290','1390','2385','1750','1759','2650') group by 1),
  z as (select 'assets' k, 'الأصول الثابتة: القيمة الدفترية مقابل المتبقي الضريبي (م17)' n, nb a, round(tb, 2) tx where nb <> 0 or tb <> 0
    union all select 'p' || b.code, a.name || ': لا يُحسم إلا عند الصرف (م15)', b.dr, 0 from b join public.accounts a on a.company_id = p_company and a.code = b.code where b.code in ('2500','2510','2520','1290','1390','2385') and round(b.dr, 2) <> 0
    union all select 'lease', 'عقود الإيجار: أصل حق الاستخدام والتزامه', sum(b.dr), 0 from b where b.code in ('1750','1759','2650') having round(coalesce(sum(b.dr), 0), 2) <> 0)
  select coalesce(jsonb_agg(jsonb_build_object('key', z.k, 'name', z.n, 'carrying', round(z.a, 2), 'base', z.tx, 'diff', round(z.a - z.tx, 2))), '[]'), coalesce(sum(round(z.a - z.tx, 2)), 0) into rw, td from z;
  select coalesce(sum(l.credit - l.debit), 0) into op from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where l.company_id = p_company and l.account_code in ('2365','1830') and e.date < f0;
  fp := 100 - c.saudi_share_pct;
  return jsonb_build_object('from', f0, 'to', ye, 'rows', rw, 'temp_diff', td, 'deferred_prior', op, 'foreign_pct', fp, 'rate', c.income_tax_rate, 'deferred_close', round(td * fp / 100 * c.income_tax_rate / 100, 2));
end $$;
comment on column public.companies.income_tax_rate is 'Income Tax Law Art. 7(a): 20% of the tax base (zatca.gov.sa, consolidated text)';
comment on column public.companies.objection_days is 'Committees'' rules: 60 days from the day after the notice (gstc.gov.sa QA, question 17)';

-- ================= 12. related parties note (IAS 24) =================
alter table public.fin_settings add column if not exists kmp uuid[] not null default '{}';
create or replace function public.kmp_set(p_company uuid, p_emps uuid[]) returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if exists(select 1 from unnest(coalesce(p_emps, '{}')) x where not exists(select 1 from public.employees e where e.id = x and e.company_id = p_company)) then raise exception 'الموظف غير موجود'; end if;
  perform public.fin_set(p_company);
  update public.fin_settings set kmp = coalesce(p_emps, '{}'), updated_by = (select auth.uid()), updated_at = now() where company_id = p_company;
end $$;
-- ¶18 transactions and balances per related party; ¶17 key management pay as one total (no name leaves the function)
create or replace function public.ias24_note(p_company uuid, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare k uuid[] := coalesce((select kmp from public.fin_settings where company_id = p_company), '{}'); pay boolean;
begin
  perform public.require_fin(p_company, 'reports');
  perform public.need_all_branches(p_company);
  if p_from is null or p_to < p_from then raise exception 'الفترة غير صحيحة'; end if;
  pay := public.has_role(p_company, array['owner','admin','finance']) or public.fin_can(p_company, 'payroll');
  return jsonb_build_object('parties', (select coalesce(jsonb_agg(z.x order by z.n), '[]') from (select p.name n, jsonb_build_object('name', p.name, 'name_en', p.name_en, 'relation', p.related_relation,
      'sales', coalesce((select sum(s.subtotal) from public.sales_invoices s where s.company_id = p_company and s.party_id = p.id and s.status = 'posted' and s.date between p_from and p_to), 0),
      'purchases', coalesce((select sum(b.subtotal) from public.purchase_bills b where b.company_id = p_company and b.party_id = p.id and b.status = 'posted' and b.date between p_from and p_to), 0),
      'other', coalesce((select sum(t.amount) from public.tp_transactions t where t.company_id = p_company and t.party_id = p.id and t.year = extract(year from p_to)), 0),
      'due_from', coalesce((select sum(s.total - public.paid_on(s.id)) from public.sales_invoices s where s.company_id = p_company and s.party_id = p.id and s.status = 'posted' and s.date <= p_to), 0)
        - coalesce((select sum(y.amount) from public.payments y where y.company_id = p_company and y.party_id = p.id and y.direction = 'in' and y.invoice_id is null and y.date <= p_to), 0),
      'due_to', coalesce((select sum(b.total - public.paid_on(b.id)) from public.purchase_bills b where b.company_id = p_company and b.party_id = p.id and b.status = 'posted' and b.date <= p_to), 0)
        - coalesce((select sum(y.amount) from public.payments y where y.company_id = p_company and y.party_id = p.id and y.direction = 'out' and y.bill_id is null and y.date <= p_to), 0)) x
      from public.parties p where p.company_id = p_company and p.related_party) z),
    'kmp_n', case when pay then cardinality(k) end, 'kmp', case when pay then to_jsonb(k) end,
    'kmp_short', case when pay then coalesce((select sum(l.gross) from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id where r.company_id = p_company and r.status in ('approved','paid')
        and make_date(r.year, r.month, 1) between date_trunc('month', p_from)::date and p_to and l.employee_id = any(k)), 0) end,
    'kmp_gosi', case when pay then coalesce((select sum(l.employer_gosi) from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id where r.company_id = p_company and r.status in ('approved','paid')
        and make_date(r.year, r.month, 1) between date_trunc('month', p_from)::date and p_to and l.employee_id = any(k)), 0) end);
end $$;

-- ================= 13. transfer pricing =================
-- pure. The disclosure form goes with the return whatever the amount (annex 7); the master and local files: income-tax and mixed payers
-- above SAR 6 million of related transactions in 12 months; zakat payers from 100 million, and between 48 and 100 million optional until
-- three years after 1 January 2024, required after them.
create or replace function public.tp_rules(p_total numeric, p_saudi_pct numeric, p_from date) returns jsonb language sql immutable as $$
  select jsonb_build_object('zakat_only', z, 'disclosure_required', p_total > 0, 'limit', case when z then 48000000 else 6000000 end,
    'files', case when not z then case when p_total > 6000000 then 'required' else 'no' end
                  when p_total >= 100000000 then 'required' when p_total > 48000000 then case when p_from >= date '2027-01-01' then 'required' else 'optional' end else 'no' end)
    from (select coalesce(p_saudi_pct, 100) >= 100 z) q $$;
select public.b3_patch('public.tp_disclosure(uuid, integer)', array[
  '''disclosure_limit'', c.tp_disclosure_limit, ''file_limit'', c.tp_file_limit,', '''rules'', public.tp_rules(tot, c.saudi_share_pct, f), ''file_limit'', (public.tp_rules(tot, c.saudi_share_pct, f)->>''limit'')::numeric,',
  '''disclosure_required'', tot > c.tp_disclosure_limit, ''files_required'', tot > c.tp_file_limit', '''disclosure_required'', tot > 0, ''files_required'', public.tp_rules(tot, c.saudi_share_pct, f)->>''files'' = ''required''']);

-- ================= 14. consolidated zakat return =================
create table if not exists public.group_zakat_returns (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.company_groups(id) on delete cascade,
  year_end date not null,
  period_from date not null,
  companies uuid[] not null check (cardinality(companies) >= 2),
  inputs jsonb not null default '{}',
  result jsonb not null default '{}',
  per_company jsonb not null default '[]',
  status text not null default 'draft' check (status in ('draft','filed')),
  filed_on date, filed_ref text check (filed_ref is null or length(filed_ref) <= 80),
  note text check (note is null or length(note) <= 1000),
  updated_by uuid default auth.uid(),
  updated_at timestamptz not null default now(),
  unique (group_id, year_end)
);
alter table public.group_zakat_returns enable row level security;
drop policy if exists group_zakat_read on public.group_zakat_returns;
create policy group_zakat_read on public.group_zakat_returns for select using (group_id in (select public.my_group_ids()));
revoke all on public.group_zakat_returns from anon, authenticated;
grant select on public.group_zakat_returns to authenticated;
-- each company's own zakat figures; wholly owned = Art. 16's condition (no ownership record = not a partly owned subsidiary)
create or replace function public.group_zakat_info(p_group uuid, p_from date, p_to date) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.group_need(p_group);
  if p_from is null or p_to is null or p_to < p_from then raise exception 'الفترة غير صحيحة'; end if;
  return jsonb_build_object('companies', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'pct', case when o.id is null then 100 else round(100 * public.group_pct_at(p_group, c.id, p_to), 4) end,
      'eligible', (o.id is null or public.group_pct_at(p_group, c.id, p_to) >= 1) and coalesce(c.book_currency, 'SAR') = 'SAR' and c.saudi_share_pct >= 100, 'currency', coalesce(c.book_currency, 'SAR'), 'saudi', c.saudi_share_pct,
      'invest', case when o.id is null then 0 else coalesce(o.cost, 0) + coalesce(o.prior_carrying, 0) + coalesce((select sum(x.cost_change) from public.group_ownership_changes x where x.group_id = p_group and x.company_id = c.id and x.date <= p_to), 0) end,
      'inputs', public.zakat_inputs(c.id, p_from, p_to)) order by c.created_at), '[]')
    from public.companies c left join public.group_ownership o on o.group_id = p_group and o.company_id = c.id where c.group_id = p_group and public.module_on(c.id, 'finance')),
    'saved', (select to_jsonb(z) from public.group_zakat_returns z where z.group_id = p_group and z.year_end = p_to));
end $$;
-- p {year_end, from, companies: [ids], adj: {equity, liabilities, deducted, profit_adj}, note}: the sums of the wholly owned companies,
-- less the parent's investment in them (it is inside their equity), then the accountant's own eliminations
create or replace function public.group_zakat_save(p_group uuid, p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare inf jsonb; ids uuid[]; i jsonb; r jsonb; ye date := (p->>'year_end')::date; f date := (p->>'from')::date; inv numeric; bad text; pc jsonb;
begin
  perform public.group_need(p_group);
  if exists(select 1 from public.group_zakat_returns where group_id = p_group and year_end = ye and status = 'filed') then raise exception 'الإقرار الموحد مقدَّم ولا تتغير أرقامه'; end if;
  select array_agg(x::uuid) into ids from jsonb_array_elements_text(coalesce(p->'companies', '[]')) x;
  if coalesce(cardinality(ids), 0) < 2 then raise exception 'الإقرار الموحد لشركتين فأكثر'; end if;
  inf := public.group_zakat_info(p_group, f, ye);
  select string_agg(x->>'name', '، ') into bad from jsonb_array_elements(inf->'companies') x where (x->>'id')::uuid = any(ids) and not (x->>'eligible')::boolean;
  if bad is not null then raise exception 'تقدّم إقرارا مستقلا لأنها غير مملوكة بالكامل أو فيها حصة أجنبية أو دفاترها بعملة أخرى (م16): %', bad; end if;
  if (select count(*) from jsonb_array_elements(inf->'companies') x where (x->>'id')::uuid = any(ids)) <> cardinality(ids) then raise exception 'الشركة ليست في المجموعة'; end if;
  select coalesce(sum((x->>'invest')::numeric), 0), jsonb_agg(jsonb_build_object('id', x->>'id', 'name', x->>'name', 'inputs', x->'inputs', 'invest', x->'invest')) into inv, pc from jsonb_array_elements(inf->'companies') x where (x->>'id')::uuid = any(ids);
  select jsonb_build_object('equity', sum((x->'inputs'->>'equity')::numeric) - inv + coalesce((p->'adj'->>'equity')::numeric, 0), 'liabilities', greatest(sum((x->'inputs'->>'liabilities')::numeric) + coalesce((p->'adj'->>'liabilities')::numeric, 0), 0),
      'deducted', greatest(sum((x->'inputs'->>'deducted')::numeric) + coalesce((p->'adj'->>'deducted')::numeric, 0), 0), 'assets', sum((x->'inputs'->>'assets')::numeric) - inv, 'profit_book', sum((x->'inputs'->>'profit_book')::numeric),
      'profit_adj', sum((x->'inputs'->>'profit_adj')::numeric) + coalesce((p->'adj'->>'profit_adj')::numeric, 0), 'days', ye - f + 1, 'invest', inv, 'adj', coalesce(p->'adj', '{}')) into i from jsonb_array_elements(pc) x;
  r := public.zakat_calc(i);
  insert into public.group_zakat_returns(group_id, year_end, period_from, companies, inputs, result, per_company, note) values (p_group, ye, f, ids, i, r, pc, left(nullif(btrim(p->>'note'), ''), 1000))
  on conflict (group_id, year_end) do update set period_from = excluded.period_from, companies = excluded.companies, inputs = excluded.inputs, result = excluded.result, per_company = excluded.per_company, note = excluded.note, updated_by = (select auth.uid()), updated_at = now();
  return jsonb_build_object('inputs', i, 'result', r, 'per_company', pc);
end $$;
create or replace function public.group_zakat_file(p_group uuid, p_year_end date, p_on date, p_ref text) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.group_need(p_group);
  update public.group_zakat_returns set status = 'filed', filed_on = coalesce(p_on, public.riyadh_today()), filed_ref = left(nullif(btrim(p_ref), ''), 80), updated_by = (select auth.uid()), updated_at = now() where group_id = p_group and year_end = p_year_end and status = 'draft';
  if not found then raise exception 'احسب الإقرار واحفظه أولا'; end if;
end $$;

-- ================= 15. liquidity =================
create or replace function public.liquidity_detail(p_company uuid, p_as_of date default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d date := coalesce(p_as_of, public.riyadh_today()); bc text := coalesce((select book_currency from public.companies where id = p_company), 'SAR');
begin
  perform public.require_fin(p_company, 'reports');
  perform public.need_all_branches(p_company);
  return jsonb_build_object('as_of', d, 'book', bc,
    -- each bank in the books' currency and, for a foreign account, its balance in its own currency: the last one valued from the bank's
    -- statement, else the books' balance at the day's rate (marked as an estimate)
    'banks', (select coalesce(jsonb_agg(jsonb_build_object('code', a.code, 'name', a.name, 'currency', coalesce(a.currency, bc), 'balance', b.v, 'rate', public.fx_rate_on(p_company, a.currency, d),
        'fx', case when a.currency is not null then coalesce(case when l.date is not null and b.v = l.gl_before + l.diff then l.fx_balance end, round(b.v / nullif(public.fx_rate_on(p_company, a.currency, d), 0), 2)) end,
        'fx_exact', a.currency is not null and l.date is not null and b.v = l.gl_before + l.diff, 'fx_on', l.date, 'flow7', b.f7) order by a.code), '[]')
      from public.accounts a
      cross join lateral (select coalesce(sum(j.debit - j.credit), 0) v, coalesce(sum(j.debit - j.credit) filter (where e.date > d - 7), 0) f7 from public.journal_lines j join public.journal_entries e on e.id = j.entry_id where j.company_id = p_company and j.account_code = a.code and e.date <= d) b
      left join lateral (select * from public.fx_acct_revals x where x.company_id = p_company and x.account_code = a.code and x.date <= d order by x.date desc, x.id desc limit 1) l on true
     where a.company_id = p_company and a.parent_code = '1100' and not a.is_header and not a.inactive),
    -- what falls due, by currency and week: opening is the cash of that currency
    'due', (select coalesce(jsonb_agg(jsonb_build_object('cur', q.cur, 'b', q.b, 'in', q.i, 'out', q.o) order by q.cur, q.b), '[]') from (
      select z.cur, case when z.due < d then 0 when z.due <= d + 7 then 1 when z.due <= d + 14 then 2 when z.due <= d + 30 then 3 when z.due <= d + 60 then 4 else 5 end b, sum(z.i) i, sum(z.o) o from (
        select coalesce(i.currency, bc) cur, coalesce(i.due_date, i.date) due, case when i.currency is null then i.total - public.paid_on(i.id) else round(i.fx_total * (i.total - public.paid_on(i.id)) / nullif(i.total, 0), 2) end i, 0::numeric o
          from public.sales_invoices i where i.company_id = p_company and i.status = 'posted' and i.date <= d and i.total - public.paid_on(i.id) > 0.005
        union all select coalesce(b.currency, bc), coalesce(b.due_date, b.date), 0, case when b.currency is null then b.total - public.paid_on(b.id) else round(b.fx_total * (b.total - public.paid_on(b.id)) / nullif(b.total, 0), 2) end
          from public.purchase_bills b where b.company_id = p_company and b.status = 'posted' and b.date <= d and b.total - public.paid_on(b.id) > 0.005
        union all select bc, f.due, 0, f.principal + f.profit from public.facility_instalments f where f.company_id = p_company and f.paid_on is null
        union all select bc, t.maturity, t.principal, 0 from public.treasury_deposits t where t.company_id = p_company and t.status = 'active'
        union all select coalesce(l.currency, bc), l.expiry, 0, l.amount from public.letters_of_credit l where l.company_id = p_company and l.status = 'open') z
       where z.due <= d + 90 group by 1, 2) q));
end $$;

-- ================= 16. supplier batches in foreign currency, bank templates =================
-- an item of a foreign bill gives fx_amount and fx_rate; its riyal amount is worked out here, and the payment goes through
-- record_payment_fx (0063) so the exchange difference is posted as on a single payment
select public.b3_patch('public.payment_batch(uuid, jsonb)', array[
  'if jsonb_array_length(coalesce(p_doc->''items'', ''[]'')) = 0 then raise exception ''اختر فاتورة واحدة على الأقل''; end if;',
  'if jsonb_array_length(coalesce(p_doc->''items'', ''[]'')) = 0 then raise exception ''اختر فاتورة واحدة على الأقل''; end if;
  p_doc := p_doc || jsonb_build_object(''items'', (select jsonb_agg(case when b.currency is null then i - ''fx_amount'' - ''fx_rate''
      else i || jsonb_build_object(''cur'', b.currency, ''amount'', round((i->>''fx_amount'')::numeric * (i->>''fx_rate'')::numeric, 2)) end order by o)
      from jsonb_array_elements(p_doc->''items'') with ordinality q(i, o) left join public.purchase_bills b on b.id = (i->>''bill'')::uuid and b.company_id = p_company));
  if exists(select 1 from jsonb_array_elements(p_doc->''items'') i where i ? ''cur'' and (coalesce((i->>''fx_amount'')::numeric, 0) <= 0 or coalesce((i->>''fx_rate'')::numeric, 0) <= 0)) then
    raise exception ''أدخل المبلغ بالعملة وسعر الصرف للفواتير الأجنبية''; end if;']);
select public.b3_patch('public.payment_batch_post(uuid)', array[
  'pid := public.record_payment(', 'if x ? ''cur'' then
      pid := public.record_payment_fx(pb.company_id, jsonb_build_object(''direction'', ''out'', ''bill'', b.id, ''fx_amount'', x->>''fx_amount'', ''fx_rate'', x->>''fx_rate'', ''date'', pb.date, ''account'', pb.account_code, ''note'', coalesce(pb.note, ''دفعة سداد جماعية'')));
    else
    pid := public.record_payment(',
  '''دفعة سداد جماعية'')));
    update public.payments', '''دفعة سداد جماعية'')));
    end if;
    update public.payments']);
select public.b3_patch('public.file_tpl_set(uuid, text, jsonb)', array['(''banks'',''wps'',''ins'')', '(''banks'',''wps'',''ins'',''supbanks'')', 'if p_key = ''banks'' then', 'if p_key in (''banks'',''supbanks'') then']);

-- ================= 17. change log of finance master data =================
do $$ declare t text; begin
  foreach t in array array['asset_categories','spend_categories','fs_lines','fin_settings','tax_dep_groups','tax_dep_open','group_coa_map','currency_rates','budgets','capex_budgets','payment_batches','analytic_dims','analytic_values','bank_facilities','alloc_rules',
                           'price_lists','establishments','book_adjustments','budget_subs','group_zakat_returns'] loop
    if to_regclass('public.' || t) is not null and not exists(select 1 from pg_trigger g join pg_proc p on p.oid = g.tgfoid where g.tgrelid = ('public.' || t)::regclass and p.proname = 'audit_trigger') then
      execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t); end if;
  end loop;
  foreach t in array array['currency_rates','fx_runs','budget_rounds','budget_subs','budget_sub_versions','capex_budgets','tax_dep_open'] loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
  end loop;
end $$;
-- what the finance manager and the outside auditor may read of the change log: finance records only
create or replace function public.fin_entities() returns text[] language sql immutable as $$
  select array['accounts','parties','items','currencies','currency_rates','cost_centers','fixed_assets','asset_categories','budgets','capex_budgets','payments','payment_batches','period_locks','fiscal_closings','bank_recons','cheques','fs_lines','fin_settings',
    'tax_dep_groups','tax_dep_open','group_coa_map','spend_categories','analytic_dims','analytic_values','bank_facilities','alloc_rules','price_lists','party_iban_changes','book_adjustments','appr_rules','sales_invoices','purchase_bills','credit_notes'] $$;
select public.b3_patch('public.field_changes_page(uuid, date, date, text, text, timestamptz, bigint, integer)', array[
  'perform public.require_role(p_company, array[''owner'',''admin'']);', 'perform public.require_role(p_company, array[''owner'',''admin'',''finance'']);
  fin := not public.has_role(p_company, array[''owner'',''admin'']);',
  'declare lim int', 'declare fin boolean; lim int',
  'and (p_entity is null or a.entity = p_entity)', 'and (p_entity is null or a.entity = p_entity) and (not fin or a.entity = any(public.fin_entities()))']);
select public.b3_patch('public.auditor_read(uuid, text)', array[
  '''payments'', ''assets'')', '''payments'', ''assets'', ''changes'')',
  'elsif p_what = ''journal'' then', 'elsif p_what = ''changes'' then
    select coalesce(jsonb_agg(z.x order by z.i desc), ''[]'') into r from (
      select l.id i, jsonb_build_object(''at'', l.at, ''by'', coalesce((select coalesce(e.full_name, u.email) from auth.users u left join public.members m on m.user_id = u.id and m.company_id = a.company_id left join public.employees e on e.id = m.employee_id where u.id = l.actor limit 1), ''—''),
               ''action'', l.action, ''entity'', l.entity, ''record'', case when l.action = ''update'' then coalesce(l.data->''new''->>''name'', l.data->''new''->>''no'', l.data->''new''->>''code'') else coalesce(l.data->>''name'', l.data->>''no'', l.data->>''code'') end,
               ''field'', k.key, ''old'', left(k.ov, 300), ''new'', left(k.nv, 300)) x
        from (select * from public.audit_log g where g.company_id = a.company_id and g.at >= a.from_date and g.at < a.to_date + 1 and g.entity = any(public.fin_entities()) order by g.id desc limit 20000) l
        left join lateral (select n.key, o.value #>> ''{}'' ov, n.value #>> ''{}'' nv from jsonb_each(coalesce(l.data->''new'', ''{}''::jsonb)) n left join jsonb_each(coalesce(l.data->''old'', ''{}''::jsonb)) o on o.key = n.key
                            where l.action = ''update'' and o.value is distinct from n.value and n.key not in (''updated_at'',''created_at'') and n.key !~ ''(token|hash|secret|password|signature)'') k on true
       where l.action <> ''update'' or k.key is not null) z;
  elsif p_what = ''journal'' then']);

-- grants
do $$ declare f regprocedure; begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('journal_search','acc_sub','trial_balance_full','general_ledger','aging_buckets_set','aging_more','fx_rate_on','currency_rates_import','fx_run',
      'group_income_statement_m','group_balance_sheet_m','cc_sub','cc_save','budget_round_open','budget_round_close','budget_subs_list','budget_sub_get','budget_sub_save','budget_sub_decide','capex_budget_set','capex_overview','asset_dep_catchup','asset_dep_catchup_undo',
      'tax_dep_open_set','tax_groups_seed','tax_dep_calc','tax_dep_to_book','deferred_tax_calc','kmp_set','ias24_note','group_zakat_info','group_zakat_save','group_zakat_file','liquidity_detail') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('currency_rate_log','po_capex_guard','zatca_void_guard','zatca_held','tax_pool_year','tp_rules','fin_entities') loop
    execute format('revoke all on function %s from public, anon, authenticated', f); end loop;
end $$;
drop function public.b3_patch(regprocedure, text[]);
