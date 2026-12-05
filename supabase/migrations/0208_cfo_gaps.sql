-- 0208 — eight gaps from the CFO review (owner's go-ahead 2026-12-06: «ابدأ بالثمانية»):
--  1. contract revenue over time (IFRS 15, cost-to-cost): at a month end, each fixed-price / claims project's revenue is brought to
--     contract × cost to date ÷ estimated total cost; the difference with what was billed goes to contract assets (1260) or contract
--     liabilities (2380), and an expected loss on an onerous contract is provided (IAS 37, 5964 / 2385). Reversed the next day and
--     recalculated each month, like the FX revaluation (0155).
--  2. expected credit losses (IFRS 9, simplified approach): a provision on customer balances by age bucket at rates the company sets
--     (its own policy), adjusted to the required amount at each run (5961 / 1290); a bad debt is written off against the provision.
--     The VAT adjustment for a bad debt (Article 40(7) of the VAT Implementing Regulations, with its conditions) is left to the
--     accountant: Waad does not post it.
--  3. a second approval for supplier payment batches over an amount the owner sets: the person who prepares the batch cannot
--     approve it; the owner's own batch needs no second person.
--  4. reserved stock: what open sales orders still need, so «available» = on hand − reserved − delivered but not invoiced.
--  5. sales commissions: plans per rep (or one for all), on invoiced or collected sales (net of VAT), tiers where the rate of the
--     tier reached applies to the whole month; calculated, approved by management, then added to the rep's draft payroll line
--     (bonus), so the expense is in payroll once.
--  6. inventory write-down to net realisable value (IAS 2): per item, against an allowance (1390) with the loss in 5962; a later
--     reversal is limited to what was written down for that item.
--  7. the external auditor: read-only access by e-mail for a period the owner chooses, until an expiry date; read through
--     auditor_read only (trial balance, journal, invoices, bills, receipts and payments, fixed assets), every read logged. The
--     auditor is not a member and can change nothing.
--  8. supplier scorecard: on time, quantity delivered, quality (inspections) and returns, from data already in Waad.

alter table public.journal_entries drop constraint if exists journal_entries_source_check;
alter table public.journal_entries add constraint journal_entries_source_check check (source in ('manual','reversal','sales','purchase','receipt','payment',
  'stock','payroll','payroll_pay','advance','expense','opening','sales_return','purchase_return','asset','depreciation','cheque','closing','petty','trip','vehicle',
  'prepaid','bank','loan','guarantee','zakat','project','pos','production','landed','deferred','wht','fx','allocation','loyalty','leave_prov','lease','giftcard',
  'contract','ecl','inv_wd'));

create or replace function public.ensure_cfo_accounts(p_company uuid) returns void language sql security definer set search_path = public as $$
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header) values
    (p_company, '1260', 'أصول العقود (أعمال منفذة لم تُفوتر)', 'Contract assets (work done, not yet billed)', 'asset', '1000', false),
    (p_company, '1290', 'مخصص خسائر الائتمان المتوقعة', 'Allowance for expected credit losses', 'asset', '1000', false),
    (p_company, '1390', 'مخصص هبوط قيمة المخزون', 'Inventory write-down allowance', 'asset', '1000', false),
    (p_company, '2380', 'التزامات العقود (فواتير تزيد على المنفذ)', 'Contract liabilities (billed ahead of work)', 'liab', '2000', false),
    (p_company, '2385', 'مخصص خسائر العقود المتوقعة', 'Provision for onerous contracts', 'liab', '2000', false),
    (p_company, '4150', 'تسوية إيرادات العقود حسب نسبة الإنجاز', 'Contract revenue adjustment (percentage of completion)', 'rev', '4000', false),
    (p_company, '5961', 'مصروف خسائر الائتمان المتوقعة', 'Expected credit loss expense', 'exp', '5000', false),
    (p_company, '5962', 'خسائر هبوط قيمة المخزون', 'Inventory write-down loss', 'exp', '5000', false),
    (p_company, '5964', 'خسائر العقود المتوقعة', 'Onerous contract losses', 'exp', '5000', false)
  on conflict do nothing $$;
revoke all on function public.ensure_cfo_accounts(uuid) from public, anon, authenticated;

-- a balance of one account up to a date, excluding some journal sources (internal)
create or replace function public.acct_bal_ex(p_company uuid, p_code text, p_date date, p_cc uuid default null, p_skip text[] default '{}') returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(l.debit - l.credit), 0) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
   where l.company_id = p_company and l.account_code = p_code and e.date <= p_date and (p_cc is null or l.cost_center_id = p_cc) and not (e.source = any(p_skip)) $$;
revoke all on function public.acct_bal_ex(uuid, text, date, uuid, text[]) from public, anon, authenticated;

-- ================= 1. contract revenue over time =================
create table if not exists public.contract_rev_runs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  date date not null,
  details jsonb not null default '[]',
  entry_id uuid references public.journal_entries(id) on delete set null,
  reversal_id uuid references public.journal_entries(id) on delete set null,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, date));
create index if not exists contract_rev_runs_company_id_fk on public.contract_rev_runs(company_id);
create index if not exists contract_rev_runs_entry_id_fk on public.contract_rev_runs(entry_id);
create index if not exists contract_rev_runs_reversal_id_fk on public.contract_rev_runs(reversal_id);
alter table public.contract_rev_runs enable row level security;
revoke all on public.contract_rev_runs from anon, authenticated;
grant select on public.contract_rev_runs to authenticated;
drop policy if exists crr_read on public.contract_rev_runs;
create policy crr_read on public.contract_rev_runs for select using (public.fin_can(company_id, 'reports'));

-- the figures per project at a date (p_est: {project id: estimated total cost} overrides the project's cost budget)
create or replace function public.contract_rev_preview(p_company uuid, p_date date, p_est jsonb default '{}') returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb := '[]'; p record; cost numeric; billed numeric; est numeric; pct numeric; rec numeric; loss numeric;
begin
  perform public.require_fin(p_company, 'reports');
  for p in select pr.id, pr.no, pr.name, pr.cost_center_id cc, pr.contract_value cv, pr.cost_budget cb from public.projects pr
            where pr.company_id = p_company and pr.billing in ('fixed', 'claims') and pr.status <> 'cancelled' and coalesce(pr.contract_value, 0) > 0 and pr.cost_center_id is not null
            order by pr.no loop
    select coalesce(sum(l.debit - l.credit) filter (where a.type = 'exp'), 0), coalesce(sum(l.credit - l.debit) filter (where a.type = 'rev'), 0) into cost, billed
      from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
     where l.company_id = p_company and l.cost_center_id = p.cc and e.date <= p_date and e.source <> 'contract';
    est := coalesce(nullif(p_est->>(p.id::text), '')::numeric, p.cb);
    if est is null or est <= 0 then
      r := r || jsonb_build_object('project', p.id, 'no', p.no, 'name', p.name, 'contract', p.cv, 'cost', round(cost, 2), 'billed', round(billed, 2), 'est', null, 'skip', 'no_estimate');
      continue; end if;
    est := greatest(est, cost);                                   -- the estimate is never below what was already spent
    pct := case when est > 0 then least(1, cost / est) else 0 end;
    rec := round(p.cv * pct, 2);
    loss := case when est > p.cv then round((est - p.cv) * (1 - pct), 2) else 0 end;   -- the rest of an expected loss, provided now
    r := r || jsonb_build_object('project', p.id, 'no', p.no, 'name', p.name, 'contract', p.cv, 'est', round(est, 2), 'cost', round(cost, 2), 'pct', round(pct * 100, 2),
      'recognised', rec, 'billed', round(billed, 2), 'adj', round(rec - billed, 2), 'loss', loss, 'cc', p.cc);
  end loop;
  return r;
end $$;

create or replace function public.contract_rev_post(p_company uuid, p_date date, p_est jsonb default '{}') returns uuid
language plpgsql security definer set search_path = public as $$
declare det jsonb; d jsonb; lines jsonb := '[]'; rev jsonb := '[]'; a numeric; jid uuid; rid uuid; vid uuid := gen_random_uuid();
begin
  perform public.require_fin(p_company, 'jepost');
  if p_date is null or p_date > current_date then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if exists(select 1 from public.contract_rev_runs where company_id = p_company and date = p_date) then raise exception 'سُجّلت تسوية العقود في هذا التاريخ'; end if;
  perform public.ensure_cfo_accounts(p_company);
  det := public.contract_rev_preview(p_company, p_date, p_est);
  for d in select * from jsonb_array_elements(det) loop
    continue when d ? 'skip';
    a := (d->>'adj')::numeric;
    if a > 0 then lines := lines || jsonb_build_array(jsonb_build_object('a', '1260', 'd', a, 'm', d->>'no'), jsonb_build_object('a', '4150', 'c', a, 'cc', d->>'cc', 'm', d->>'no'));
    elsif a < 0 then lines := lines || jsonb_build_array(jsonb_build_object('a', '4150', 'd', -a, 'cc', d->>'cc', 'm', d->>'no'), jsonb_build_object('a', '2380', 'c', -a, 'm', d->>'no')); end if;
    if (d->>'loss')::numeric > 0 then lines := lines || jsonb_build_array(jsonb_build_object('a', '5964', 'd', (d->>'loss')::numeric, 'cc', d->>'cc', 'm', d->>'no'), jsonb_build_object('a', '2385', 'c', (d->>'loss')::numeric, 'm', d->>'no')); end if;
  end loop;
  if jsonb_array_length(lines) = 0 then raise exception 'لا توجد فروق تُسجّل'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('a', x->>'a', 'd', x->'c', 'c', x->'d', 'cc', x->'cc', 'm', x->'m')), '[]') into rev from jsonb_array_elements(lines) x;
  jid := public.post_journal(p_company, p_date, 'إيرادات العقود حسب نسبة الإنجاز ' || p_date, 'contract', vid, lines);
  rid := public.post_journal(p_company, p_date + 1, 'عكس تسوية إيرادات العقود ' || p_date, 'contract', vid, rev, jid);
  insert into public.contract_rev_runs(id, company_id, date, details, entry_id, reversal_id) values (vid, p_company, p_date, det, jid, rid);
  return vid;
end $$;

-- ================= 2. expected credit losses =================
alter table public.companies add column if not exists ecl_rates jsonb not null default '{"nd":1,"a1":3,"a2":10,"a3":25,"a4":50}'::jsonb;
create table if not exists public.ecl_runs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  date date not null,
  rates jsonb not null, buckets jsonb not null,
  required numeric(14,2) not null, before numeric(14,2) not null, adj numeric(14,2) not null,
  entry_id uuid references public.journal_entries(id) on delete set null,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, date));
create index if not exists ecl_runs_company_id_fk on public.ecl_runs(company_id);
create index if not exists ecl_runs_entry_id_fk on public.ecl_runs(entry_id);
alter table public.ecl_runs enable row level security;
revoke all on public.ecl_runs from anon, authenticated;
grant select on public.ecl_runs to authenticated;
drop policy if exists ecl_read on public.ecl_runs;
create policy ecl_read on public.ecl_runs for select using (public.fin_can(company_id, 'reports'));

create or replace function public.ecl_preview(p_company uuid, p_date date, p_rates jsonb default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare rt jsonb; b record; req numeric; bef numeric;
begin
  perform public.require_fin(p_company, 'reports');
  rt := coalesce(p_rates, (select ecl_rates from public.companies where id = p_company));
  if exists(select 1 from jsonb_each_text(rt) x where x.key not in ('nd','a1','a2','a3','a4') or x.value::numeric < 0 or x.value::numeric > 100) then raise exception 'النسب بين 0 و 100'; end if;
  with d as (select p_date - i.due_date age, i.total - public.paid_on(i.id) rem from public.sales_invoices i
              where i.company_id = p_company and i.status = 'posted' and i.date <= p_date)
  select coalesce(sum(rem) filter (where rem > 0 and age <= 0), 0) nd, coalesce(sum(rem) filter (where rem > 0 and age between 1 and 30), 0) a1,
         coalesce(sum(rem) filter (where rem > 0 and age between 31 and 60), 0) a2, coalesce(sum(rem) filter (where rem > 0 and age between 61 and 90), 0) a3,
         coalesce(sum(rem) filter (where rem > 0 and age > 90), 0) a4 into b from d;
  req := round(b.nd * coalesce((rt->>'nd')::numeric, 0) / 100 + b.a1 * coalesce((rt->>'a1')::numeric, 0) / 100 + b.a2 * coalesce((rt->>'a2')::numeric, 0) / 100
             + b.a3 * coalesce((rt->>'a3')::numeric, 0) / 100 + b.a4 * coalesce((rt->>'a4')::numeric, 0) / 100, 2);
  bef := -public.acct_bal_ex(p_company, '1290', p_date);           -- the allowance has a credit balance
  return jsonb_build_object('rates', rt, 'buckets', jsonb_build_object('nd', b.nd, 'a1', b.a1, 'a2', b.a2, 'a3', b.a3, 'a4', b.a4), 'required', req, 'before', round(bef, 2), 'adj', round(req - bef, 2));
end $$;

create or replace function public.ecl_post(p_company uuid, p_date date, p_rates jsonb default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare x jsonb; a numeric; jid uuid; vid uuid := gen_random_uuid();
begin
  perform public.require_fin(p_company, 'jepost');
  if p_date is null or p_date > current_date then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if exists(select 1 from public.ecl_runs where company_id = p_company and date = p_date) then raise exception 'سُجّل المخصص في هذا التاريخ'; end if;
  perform public.ensure_cfo_accounts(p_company);
  x := public.ecl_preview(p_company, p_date, p_rates); a := (x->>'adj')::numeric;
  if a = 0 then raise exception 'المخصص مطابق للمطلوب، لا فرق يُسجّل'; end if;
  if p_rates is not null then update public.companies set ecl_rates = p_rates where id = p_company; end if;
  jid := public.post_journal(p_company, p_date, 'مخصص خسائر الائتمان المتوقعة ' || p_date, 'ecl', vid,
    case when a > 0 then jsonb_build_array(jsonb_build_object('a', '5961', 'd', a), jsonb_build_object('a', '1290', 'c', a))
         else jsonb_build_array(jsonb_build_object('a', '1290', 'd', -a), jsonb_build_object('a', '5961', 'c', -a)) end);
  insert into public.ecl_runs(id, company_id, date, rates, buckets, required, before, adj, entry_id) values (vid, p_company, p_date, x->'rates', x->'buckets', (x->>'required')::numeric, (x->>'before')::numeric, a, jid);
  return vid;
end $$;

-- write a bad debt off against the allowance: the invoice is closed by a receipt from 1290
create or replace function public.bad_debt_writeoff(p_company uuid, p_invoice uuid, p_reason text) returns uuid
language plpgsql security definer set search_path = public as $$
declare i public.sales_invoices; rem numeric; no text; pid uuid;
begin
  perform public.require_fin(p_company, 'jepost');
  if length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'اكتب سبب الشطب'; end if;
  select * into i from public.sales_invoices where id = p_invoice and company_id = p_company and status = 'posted';
  if not found then raise exception 'الفاتورة غير موجودة'; end if;
  rem := round(i.total - public.paid_on(i.id), 2);
  if rem <= 0 then raise exception 'الفاتورة مسددة'; end if;
  perform public.ensure_cfo_accounts(p_company);
  no := public.next_doc_no(p_company, 'RV');
  insert into public.payments(company_id, no, direction, party_id, invoice_id, date, amount, account_code, note)
    values (p_company, no, 'in', i.party_id, i.id, current_date, rem, '1290', left('شطب دين معدوم: ' || btrim(p_reason), 300)) returning id into pid;
  perform public.post_journal(p_company, current_date, 'شطب دين معدوم ' || i.no, 'ecl', pid,
    jsonb_build_array(jsonb_build_object('a', '1290', 'd', rem), jsonb_build_object('a', '1200', 'c', rem)));
  return pid;
end $$;

-- ================= 3. a second approval for supplier payment batches =================
alter table public.companies add column if not exists pay_approve_over numeric(14,2) check (pay_approve_over is null or pay_approve_over > 0);
alter table public.payment_batches add column if not exists status text not null default 'paid' check (status in ('pending', 'paid', 'rejected')),
  add column if not exists items jsonb, add column if not exists decided_by uuid, add column if not exists decided_at timestamptz,
  add column if not exists reject_note text check (length(reject_note) <= 300);

-- the payments of a batch (internal): checks the balance at the date, then one payment per bill
create or replace function public.payment_batch_post(p_batch uuid) returns void
language plpgsql security definer set search_path = public as $$
declare pb public.payment_batches; x jsonb; b public.purchase_bills; cnt int := 0; pid uuid;
begin
  select * into pb from public.payment_batches where id = p_batch for update;
  if pb.total > public.account_balance(pb.company_id, pb.account_code, pb.date) then raise exception 'الرصيد المتاح %', public.account_balance(pb.company_id, pb.account_code, pb.date); end if;
  for x in select * from jsonb_array_elements(pb.items) loop
    select * into b from public.purchase_bills where id = (x->>'bill')::uuid and company_id = pb.company_id;
    if not found then raise exception 'فاتورة الشراء غير موجودة'; end if;
    pid := public.record_payment(pb.company_id, jsonb_build_object('direction', 'out', 'party', b.party_id, 'bill', b.id, 'amount', x->>'amount', 'date', pb.date, 'account', pb.account_code,
             'note', coalesce(pb.note, 'دفعة سداد جماعية')));
    update public.payments set batch_id = pb.id where id = pid;
    cnt := cnt + 1;
  end loop;
  update public.payment_batches set n = cnt, status = 'paid' where id = pb.id;
end $$;
revoke all on function public.payment_batch_post(uuid) from public, anon, authenticated;

create or replace function public.payment_batch(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare d date := coalesce(nullif(p_doc->>'date', '')::date, current_date); acc text := coalesce(p_doc->>'account', '1120'); tot numeric := 0; bid uuid; lim numeric; x jsonb;
begin
  perform public.require_fin(p_company, 'purch');
  if jsonb_array_length(coalesce(p_doc->'items', '[]')) = 0 then raise exception 'اختر فاتورة واحدة على الأقل'; end if;
  for x in select * from jsonb_array_elements(p_doc->'items') loop
    if coalesce((x->>'amount')::numeric, 0) <= 0 then raise exception 'المبلغ يجب أن يكون أكبر من صفر'; end if;
    if not exists(select 1 from public.purchase_bills where id = (x->>'bill')::uuid and company_id = p_company and status = 'posted') then raise exception 'فاتورة الشراء غير موجودة'; end if;
  end loop;
  select coalesce(sum((i->>'amount')::numeric), 0) into tot from jsonb_array_elements(p_doc->'items') i;
  select pay_approve_over into lim from public.companies where id = p_company;
  insert into public.payment_batches(company_id, no, date, account_code, total, n, note, status, items)
    values (p_company, public.next_doc_no(p_company, 'PB'), d, acc, round(tot, 2), jsonb_array_length(p_doc->'items'), nullif(btrim(p_doc->>'note'), ''), 'pending', p_doc->'items') returning id into bid;
  -- over the company's limit, a second person approves (the owner's own batch excepted)
  if lim is not null and tot > lim and not public.has_role(p_company, array['owner']) then return bid; end if;
  perform public.payment_batch_post(bid);
  return bid;
end $$;

create or replace function public.payment_batch_decide(p_batch uuid, p_ok boolean, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare pb public.payment_batches;
begin
  select * into pb from public.payment_batches where id = p_batch;
  if not found or not public.has_role(pb.company_id, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if pb.status <> 'pending' then raise exception 'الدفعة ليست بانتظار الاعتماد'; end if;
  if pb.created_by = (select auth.uid()) then raise exception 'لا يعتمد الدفعة من أعدّها'; end if;
  if p_ok then perform public.payment_batch_post(p_batch);
  else
    if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
    update public.payment_batches set status = 'rejected', reject_note = left(btrim(p_note), 300) where id = p_batch; end if;
  update public.payment_batches set decided_by = (select auth.uid()), decided_at = now() where id = p_batch;
end $$;

create or replace function public.pay_approve_set(p_company uuid, p_over numeric) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'للمالك ومدير النظام فقط' using errcode = '42501'; end if;
  if p_over is not null and p_over <= 0 then raise exception 'المبلغ يجب أن يكون أكبر من صفر'; end if;
  update public.companies set pay_approve_over = p_over where id = p_company;
end $$;

-- ================= 4. reserved stock =================
create or replace function public.stock_reserved(p_company uuid) returns table(item_id uuid, warehouse_id uuid, reserved numeric, out_uninvoiced numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  if not (coalesce(public.fin_can(p_company, 'stock'), false) or coalesce(public.fin_can(p_company, 'sales'), false) or coalesce(public.fin_can(p_company, 'items'), false)
          or coalesce(public.fin_can(p_company, 'purch'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  select l.item_id, o.warehouse_id, sum(greatest(l.qty - greatest(l.delivered, l.invoiced), 0)), sum(greatest(l.delivered - l.invoiced, 0))
    from public.sales_order_lines l join public.sales_orders o on o.id = l.order_id join public.items it on it.id = l.item_id
   where o.company_id = p_company and o.kind = 'order' and o.status = 'open' and it.type = 'stock'
   group by l.item_id, o.warehouse_id
  having sum(greatest(l.qty - greatest(l.delivered, l.invoiced), 0)) > 0 or sum(greatest(l.delivered - l.invoiced, 0)) > 0;
end $$;

-- ================= 5. sales commissions =================
create table if not exists public.commission_plans (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid references public.employees(id) on delete cascade,               -- empty = every rep without his own plan
  basis text not null default 'invoiced' check (basis in ('invoiced', 'collected')),
  tiers jsonb not null check (jsonb_typeof(tiers) = 'array' and jsonb_array_length(tiers) between 1 and 10),
  active boolean not null default true,
  created_at timestamptz not null default now());
create unique index if not exists commission_plans_one on public.commission_plans(company_id, coalesce(employee_id, '00000000-0000-0000-0000-000000000000'::uuid));
create index if not exists commission_plans_employee_id_fk on public.commission_plans(employee_id);
create table if not exists public.commissions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  year int not null, month int not null check (month between 1 and 12),
  basis text not null, base numeric(14,2) not null, pct numeric(6,3) not null, amount numeric(14,2) not null,
  status text not null default 'calculated' check (status in ('calculated', 'approved', 'payroll')),
  approved_by uuid, approved_at timestamptz,
  payroll_run_id uuid references public.payroll_runs(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (company_id, employee_id, year, month));
create index if not exists commissions_employee_id_fk on public.commissions(employee_id);
create index if not exists commissions_payroll_run_id_fk on public.commissions(payroll_run_id);
alter table public.commission_plans enable row level security;
alter table public.commissions enable row level security;
drop policy if exists cp_rw on public.commission_plans;
create policy cp_rw on public.commission_plans for all using (public.has_role(company_id, array['owner','admin','finance']))
  with check (public.has_role(company_id, array['owner','admin','finance']) and (employee_id is null or exists(select 1 from public.employees e where e.id = employee_id and e.company_id = commission_plans.company_id)));
drop policy if exists cp_read on public.commission_plans;
create policy cp_read on public.commission_plans for select using (public.fin_can(company_id, 'sales'));
revoke all on public.commissions from anon, authenticated;
grant select on public.commissions to authenticated;
drop policy if exists cm_read on public.commissions;
create policy cm_read on public.commissions for select using (public.has_role(company_id, array['owner','admin','finance','hr']) or public.fin_can(company_id, 'sales')
  or employee_id = (select public.my_employee(company_id)));
revoke all on public.commission_plans from anon;
grant select, insert, update, delete on public.commission_plans to authenticated;

-- the rate of the tier reached (pure)
create or replace function public.commission_rate(p_tiers jsonb, p_base numeric) returns numeric language sql immutable set search_path = public as $$
  select coalesce((select (t->>'pct')::numeric from jsonb_array_elements(p_tiers) t where coalesce((t->>'from')::numeric, 0) <= p_base
                    order by coalesce((t->>'from')::numeric, 0) desc limit 1), 0) $$;

create or replace function public.commission_calc(p_company uuid, p_year int, p_month int) returns int
language plpgsql security definer set search_path = public as $$
declare f date := make_date(p_year, p_month, 1); t date := (make_date(p_year, p_month, 1) + interval '1 month - 1 day')::date; e record; pl public.commission_plans; base numeric; pc numeric; n int := 0;
begin
  if not (public.has_role(p_company, array['owner','admin','finance']) or coalesce(public.fin_can(p_company, 'sales'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  for e in select distinct x.emp from (
             select i.sales_rep_id emp from public.sales_invoices i where i.company_id = p_company and i.sales_rep_id is not null and i.status = 'posted' and i.date between f and t
             union select y_i.sales_rep_id from public.payments y join public.sales_invoices y_i on y_i.id = y.invoice_id where y.company_id = p_company and y.direction = 'in' and y.date between f and t and y_i.sales_rep_id is not null) x loop
    select * into pl from public.commission_plans where company_id = p_company and active and employee_id = e.emp;
    if not found then select * into pl from public.commission_plans where company_id = p_company and active and employee_id is null; end if;
    continue when pl.id is null;
    if pl.basis = 'invoiced' then
      base := coalesce((select sum(i.subtotal) from public.sales_invoices i where i.company_id = p_company and i.sales_rep_id = e.emp and i.status = 'posted' and i.date between f and t), 0)
            - coalesce((select sum(cn.subtotal) from public.credit_notes cn join public.sales_invoices i on i.id = cn.doc_id where cn.company_id = p_company and cn.kind = 'sales' and i.sales_rep_id = e.emp and cn.date between f and t), 0);
    else   -- collected: what the customers paid in the month, without its VAT (a write-off, loyalty points are not collections)
      base := coalesce((select sum(y.amount * i.subtotal / nullif(i.total, 0)) from public.payments y join public.sales_invoices i on i.id = y.invoice_id
                        where y.company_id = p_company and y.direction = 'in' and y.date between f and t and i.sales_rep_id = e.emp and y.account_code not in ('1290', '5975')), 0);
    end if;
    base := round(greatest(base, 0), 2); pc := public.commission_rate(pl.tiers, base);
    insert into public.commissions(company_id, employee_id, year, month, basis, base, pct, amount) values (p_company, e.emp, p_year, p_month, pl.basis, base, pc, round(base * pc / 100, 2))
      on conflict (company_id, employee_id, year, month) do update set basis = excluded.basis, base = excluded.base, pct = excluded.pct, amount = excluded.amount
      where commissions.status = 'calculated';
    n := n + 1; pl := null;
  end loop;
  return n;
end $$;

create or replace function public.commission_approve(p_company uuid, p_year int, p_month int) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not public.has_role(p_company, array['owner','admin','finance']) then raise exception 'للمالك والإدارة المالية' using errcode = '42501'; end if;
  update public.commissions set status = 'approved', approved_by = (select auth.uid()), approved_at = now()
   where company_id = p_company and year = p_year and month = p_month and status = 'calculated' and amount > 0;
  get diagnostics n = row_count; return n;
end $$;

-- approved commissions up to the payroll's month go into the draft payroll as part of each rep's bonus
create or replace function public.commission_to_payroll(p_run uuid) returns int
language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; c record; n int := 0;
begin
  select * into r from public.payroll_runs where id = p_run;
  if not found then raise exception 'المسير غير موجود'; end if;
  perform public.require_role(r.company_id, array['hr','admin','owner']);
  if r.status <> 'draft' then raise exception 'المسير معتمد ولا يمكن تعديله'; end if;
  for c in select * from public.commissions where company_id = r.company_id and status = 'approved' and payroll_run_id is null and (year * 12 + month) <= (r.year * 12 + r.month) loop
    continue when not exists(select 1 from public.payroll_lines where run_id = p_run and employee_id = c.employee_id);
    update public.payroll_lines set bonus = bonus + c.amount where run_id = p_run and employee_id = c.employee_id;
    perform public.payroll_line_recalc(p_run, c.employee_id);
    update public.commissions set status = 'payroll', payroll_run_id = p_run where id = c.id;
    n := n + 1;
  end loop;
  return n;
end $$;

-- ================= 6. inventory write-down =================
create table if not exists public.inv_writedowns (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  item_id uuid not null references public.items(id) on delete cascade,
  date date not null,
  amount numeric(14,2) not null check (amount <> 0),                               -- + written down, − reversed
  reason text check (length(reason) <= 300),
  entry_id uuid references public.journal_entries(id) on delete set null,
  created_by uuid default auth.uid(), created_at timestamptz not null default now());
create index if not exists inv_writedowns_company_id_fk on public.inv_writedowns(company_id);
create index if not exists inv_writedowns_item_id_fk on public.inv_writedowns(item_id);
create index if not exists inv_writedowns_entry_id_fk on public.inv_writedowns(entry_id);
alter table public.inv_writedowns enable row level security;
revoke all on public.inv_writedowns from anon, authenticated;
grant select on public.inv_writedowns to authenticated;
drop policy if exists iwd_read on public.inv_writedowns;
create policy iwd_read on public.inv_writedowns for select using (public.fin_can(company_id, 'reports') or public.fin_can(company_id, 'stock'));

create or replace function public.inv_writedown_post(p_company uuid, p_date date, p_lines jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare l jsonb; a numeric; tot numeric := 0; had numeric; vid uuid := gen_random_uuid(); jid uuid; ids uuid[] := '{}'; nid uuid;
begin
  perform public.require_fin(p_company, 'jepost');
  if p_date is null or p_date > current_date then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if jsonb_array_length(coalesce(p_lines, '[]')) = 0 then raise exception 'اختر صنفا واحدا على الأقل'; end if;
  perform public.ensure_cfo_accounts(p_company);
  for l in select * from jsonb_array_elements(p_lines) loop
    a := round(coalesce((l->>'amount')::numeric, 0), 2); continue when a = 0;
    if not exists(select 1 from public.items where id = (l->>'item')::uuid and company_id = p_company) then raise exception 'صنف غير موجود'; end if;
    had := coalesce((select sum(amount) from public.inv_writedowns where item_id = (l->>'item')::uuid), 0);
    if a < 0 and -a > had then raise exception 'لا يُرد أكثر مما خُفّض للصنف (%)', had; end if;
    insert into public.inv_writedowns(company_id, item_id, date, amount, reason) values (p_company, (l->>'item')::uuid, p_date, a, nullif(left(btrim(coalesce(l->>'reason', '')), 300), '')) returning id into nid;
    ids := ids || nid; tot := tot + a;
  end loop;
  if tot = 0 then raise exception 'لا مبالغ تُسجّل'; end if;
  jid := public.post_journal(p_company, p_date, 'هبوط قيمة المخزون إلى صافي القيمة القابلة للتحقق ' || p_date, 'inv_wd', vid,
    case when tot > 0 then jsonb_build_array(jsonb_build_object('a', '5962', 'd', tot), jsonb_build_object('a', '1390', 'c', tot))
         else jsonb_build_array(jsonb_build_object('a', '1390', 'd', -tot), jsonb_build_object('a', '5962', 'c', -tot)) end);
  update public.inv_writedowns set entry_id = jid where id = any(ids);
  return jid;
end $$;

-- ================= 7. the external auditor =================
create table if not exists public.audit_access (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  email text not null check (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  auditor text not null check (length(auditor) between 2 and 120),
  from_date date not null, to_date date not null,
  expires_on date not null,
  active boolean not null default true,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  check (to_date >= from_date));
create table if not exists public.audit_access_log (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  access_id uuid not null references public.audit_access(id) on delete cascade,
  what text not null, at timestamptz not null default now());
create index if not exists audit_access_company_id_fk on public.audit_access(company_id);
create index if not exists audit_access_email on public.audit_access(lower(email));
create index if not exists audit_access_log_company_id_fk on public.audit_access_log(company_id);
create index if not exists audit_access_log_access_id_fk on public.audit_access_log(access_id);
alter table public.audit_access enable row level security;
alter table public.audit_access_log enable row level security;
drop policy if exists aa_rw on public.audit_access;
create policy aa_rw on public.audit_access for all using (public.has_role(company_id, array['owner','admin'])) with check (public.has_role(company_id, array['owner','admin']));
revoke all on public.audit_access from anon;
grant select, insert, update, delete on public.audit_access to authenticated;
revoke all on public.audit_access_log from anon, authenticated;
grant select on public.audit_access_log to authenticated;
drop policy if exists aal_read on public.audit_access_log;
create policy aal_read on public.audit_access_log for select using (public.has_role(company_id, array['owner','admin']));

-- the companies whose books this signed-in person may read as auditor (by the e-mail of his sign-in)
create or replace function public.my_audit_access() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'company', c.name, 'auditor', a.auditor, 'from', a.from_date, 'to', a.to_date, 'expires', a.expires_on) order by c.name), '[]')
    from public.audit_access a join public.companies c on c.id = a.company_id
   where a.active and a.expires_on >= public.riyadh_today() and lower(a.email) = lower(coalesce((select auth.jwt()->>'email'), '')) and coalesce((select auth.jwt()->>'email'), '') <> '' $$;

create or replace function public.auditor_read(p_access uuid, p_what text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.audit_access; r jsonb;
begin
  select * into a from public.audit_access where id = p_access and active and expires_on >= public.riyadh_today()
     and lower(email) = lower(coalesce((select auth.jwt()->>'email'), '')) and coalesce((select auth.jwt()->>'email'), '') <> '';
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_what not in ('tb', 'journal', 'sales', 'purchases', 'payments', 'assets') then raise exception 'تقرير غير معروف'; end if;
  insert into public.audit_access_log(company_id, access_id, what) values (a.company_id, a.id, p_what);
  if p_what = 'tb' then
    select coalesce(jsonb_agg(jsonb_build_object('code', x.code, 'name', x.name, 'opening', x.op, 'debit', x.dr, 'credit', x.cr, 'closing', x.op + x.dr - x.cr) order by x.code), '[]') into r from (
      select ac.code, ac.name, coalesce(sum(l.debit - l.credit) filter (where e.date < a.from_date), 0) op,
             coalesce(sum(l.debit) filter (where e.date between a.from_date and a.to_date), 0) dr, coalesce(sum(l.credit) filter (where e.date between a.from_date and a.to_date), 0) cr
        from public.accounts ac left join public.journal_lines l on l.company_id = ac.company_id and l.account_code = ac.code
        left join public.journal_entries e on e.id = l.entry_id and e.date <= a.to_date
       where ac.company_id = a.company_id and not ac.is_header group by ac.code, ac.name) x where x.op <> 0 or x.dr <> 0 or x.cr <> 0;
  elsif p_what = 'journal' then
    select coalesce(jsonb_agg(jsonb_build_object('no', e.no, 'date', e.date, 'memo', e.memo, 'source', e.source, 'account', l.account_code, 'debit', l.debit, 'credit', l.credit) order by e.date, e.no, l.id), '[]') into r
      from (select * from public.journal_lines l0 where l0.company_id = a.company_id and exists(select 1 from public.journal_entries e0 where e0.id = l0.entry_id and e0.date between a.from_date and a.to_date) limit 50000) l
      join public.journal_entries e on e.id = l.entry_id;
  elsif p_what = 'sales' then
    select coalesce(jsonb_agg(jsonb_build_object('no', i.no, 'date', i.date, 'customer', p.name, 'subtotal', i.subtotal, 'vat', i.vat, 'total', i.total, 'status', i.status) order by i.date, i.no), '[]') into r
      from public.sales_invoices i join public.parties p on p.id = i.party_id where i.company_id = a.company_id and i.date between a.from_date and a.to_date;
  elsif p_what = 'purchases' then
    select coalesce(jsonb_agg(jsonb_build_object('no', b.no, 'ref', b.supplier_ref, 'date', b.date, 'supplier', p.name, 'subtotal', b.subtotal, 'vat', b.vat, 'total', b.total, 'status', b.status) order by b.date, b.no), '[]') into r
      from public.purchase_bills b join public.parties p on p.id = b.party_id where b.company_id = a.company_id and b.date between a.from_date and a.to_date;
  elsif p_what = 'payments' then
    select coalesce(jsonb_agg(jsonb_build_object('no', y.no, 'date', y.date, 'direction', y.direction, 'party', p.name, 'amount', y.amount, 'account', y.account_code, 'note', y.note) order by y.date, y.no), '[]') into r
      from public.payments y left join public.parties p on p.id = y.party_id where y.company_id = a.company_id and y.date between a.from_date and a.to_date;
  else
    select coalesce(jsonb_agg(jsonb_build_object('code', f.code, 'name', f.name, 'category', f.category, 'acquired', f.acquire_date, 'cost', f.cost, 'salvage', f.salvage, 'life_months', f.life_months,
      'status', f.status, 'disposed_on', f.disposed_on, 'disposal_amount', f.disposal_amount) order by f.code), '[]') into r
      from public.fixed_assets f where f.company_id = a.company_id and f.acquire_date <= a.to_date;
  end if;
  return jsonb_build_object('company', (select name from public.companies where id = a.company_id), 'from', a.from_date, 'to', a.to_date, 'rows', r);
end $$;

-- ================= 8. supplier scorecard =================
create or replace function public.supplier_scores(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  perform public.require_fin(p_company, 'purch');
  with po as (select o.id, o.party_id, o.expected_date, o.total from public.purchase_orders o where o.company_id = p_company and o.status <> 'cancelled' and o.date between p_from and p_to),
  rc as (select g.order_id, min(g.date) first_rc from public.goods_receipts g where g.company_id = p_company and g.status = 'posted' group by g.order_id),
  ln as (select o.party_id, sum(l.qty) q, sum(l.received) rq from po o join public.purchase_order_lines l on l.order_id = o.id where l.item_id is not null group by o.party_id),
  pv as (select o.party_id, sum(bl.qty * bl.unit_price) billed, sum(bl.qty * ol.unit_price) at_po from po o join public.purchase_order_lines ol on ol.order_id = o.id
          join public.purchase_bill_lines bl on bl.order_line = ol.id join public.purchase_bills b on b.id = bl.bill_id and b.status = 'posted' group by o.party_id),
  qc as (select q.party_id, sum(q.qty_checked) ck, sum(q.qty_rejected) rj from public.qc_inspections q where q.company_id = p_company and q.ref_kind = 'receipt' and q.created_at::date between p_from and p_to group by q.party_id),
  bl as (select b.party_id, sum(b.subtotal) v from public.purchase_bills b where b.company_id = p_company and b.status = 'posted' and b.date between p_from and p_to group by b.party_id),
  cn as (select c.party_id, sum(c.subtotal) v from public.credit_notes c where c.company_id = p_company and c.kind = 'purchase' and c.date between p_from and p_to group by c.party_id),
  ot as (select o.party_id, count(*) filter (where o.expected_date is not null and rc.first_rc is not null) n, count(*) filter (where rc.first_rc <= o.expected_date) ok
           from po o left join rc on rc.order_id = o.id group by o.party_id),
  s as (select p.id, p.name, (select count(*) from po where po.party_id = p.id) pos, (select coalesce(sum(total), 0) from po where po.party_id = p.id) val,
          case when ot.n > 0 then round(100.0 * ot.ok / ot.n, 1) end on_time,
          case when ln.q > 0 then round(100.0 * ln.rq / ln.q, 1) end fill,
          case when qc.ck > 0 then round(100.0 * (qc.ck - qc.rj) / qc.ck, 1) end quality,
          case when bl.v > 0 then round(100.0 * (1 - coalesce(cn.v, 0) / bl.v), 1) end kept,
          case when pv.at_po > 0 then round(100.0 * (pv.billed - pv.at_po) / pv.at_po, 2) end price_var
        from public.parties p left join ot on ot.party_id = p.id left join ln on ln.party_id = p.id left join qc on qc.party_id = p.id
        left join bl on bl.party_id = p.id left join cn on cn.party_id = p.id left join pv on pv.party_id = p.id
       where p.company_id = p_company and p.kind = 'supplier' and (exists(select 1 from po where po.party_id = p.id) or bl.v is not null or qc.ck is not null))
  select coalesce(jsonb_agg(jsonb_build_object('party', s.id, 'name', s.name, 'pos', s.pos, 'value', s.val, 'on_time', s.on_time, 'fill', s.fill, 'quality', s.quality, 'kept', s.kept, 'price_var', s.price_var,
    -- weights: on time 40, quantity 30, quality 20, kept (not returned) 10; a missing part does not count
    'score', case when coalesce(s.on_time, s.fill, s.quality, s.kept) is null then null else round(
      (coalesce(s.on_time * 0.4, 0) + coalesce(s.fill * 0.3, 0) + coalesce(s.quality * 0.2, 0) + coalesce(s.kept * 0.1, 0))
      / ((case when s.on_time is null then 0 else 0.4 end) + (case when s.fill is null then 0 else 0.3 end) + (case when s.quality is null then 0 else 0.2 end) + (case when s.kept is null then 0 else 0.1 end)), 0) end)
    order by s.val desc), '[]') into r from s;
  return r;
end $$;

revoke all on function public.contract_rev_preview(uuid, date, jsonb), public.contract_rev_post(uuid, date, jsonb), public.ecl_preview(uuid, date, jsonb), public.ecl_post(uuid, date, jsonb),
  public.bad_debt_writeoff(uuid, uuid, text), public.payment_batch(uuid, jsonb), public.payment_batch_decide(uuid, boolean, text), public.pay_approve_set(uuid, numeric),
  public.stock_reserved(uuid), public.commission_calc(uuid, int, int), public.commission_approve(uuid, int, int), public.commission_to_payroll(uuid),
  public.inv_writedown_post(uuid, date, jsonb), public.my_audit_access(), public.auditor_read(uuid, text), public.supplier_scores(uuid, date, date), public.commission_rate(jsonb, numeric) from public, anon;
grant execute on function public.contract_rev_preview(uuid, date, jsonb), public.contract_rev_post(uuid, date, jsonb), public.ecl_preview(uuid, date, jsonb), public.ecl_post(uuid, date, jsonb),
  public.bad_debt_writeoff(uuid, uuid, text), public.payment_batch(uuid, jsonb), public.payment_batch_decide(uuid, boolean, text), public.pay_approve_set(uuid, numeric),
  public.stock_reserved(uuid), public.commission_calc(uuid, int, int), public.commission_approve(uuid, int, int), public.commission_to_payroll(uuid),
  public.inv_writedown_post(uuid, date, jsonb), public.my_audit_access(), public.auditor_read(uuid, text), public.supplier_scores(uuid, date, date), public.commission_rate(jsonb, numeric) to authenticated;
notify pgrst, 'reload schema';
