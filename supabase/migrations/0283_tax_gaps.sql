-- 0283 Tax and zakat department review (2026-12-18, owner's request: build every free gap of «الضرائب والزكاة»).
-- What is new (app: app/src/tax.js «مركز الضرائب» #/tax, hooks in finance.js):
--   1. VAT return by ZATCA's return rows (sales: standard / private health-education to citizens / zero-rated domestic / exports /
--      exempt; purchases: standard / imports paid at customs / imports by reverse charge / zero-rated / exempt; corrections of
--      previous periods; credit carried forward), each row with amount, adjustment and VAT. Row order and wording follow ZATCA's
--      e-services return form as the published guides describe it; the box NUMBERS are not shown (to verify on the portal, 0211).
--      Petty-cash purchases without VAT stay OUT of the return (owner's decision); petty claims with VAT stay in standard purchases.
--   2. Import VAT paid at customs (customs_vat, by customs declaration number) as deductible input VAT; bills of imported goods
--      are kept out of the purchase rows (vat_treat = 'import').
--   3. Reverse charge on imported services (vat_treat = 'rc'): output and input VAT at the company's rate, one entry Dr 1400 / Cr 2200.
--   4. Advance payments with a tax invoice (doc_type 'prepay', ZATCA type 386) and their deduction from the final invoice (a
--      prepayment line + PrepaidAmount in the XML; in the books Dr 2175 + 2200 / Cr 1200 as a «payment» row on the invoice).
--   5. Bad-debt VAT relief (VAT Implementing Regulations Art. 40(7)): only on a written-off invoice; minimum age a setting.
--   6. Input VAT apportionment for a company with exempt supplies (per period + annual adjustment). Article: to verify.
--   7. Reconciliation of the VAT accounts (1400 / 2200) with the return, manual entries listed.
--   8. Fatoora certificate (CSID) expiry read from the certificate, alerts 30 days before.
--   9. Special invoice flags (third party, nominal, export, summary, self-billed) in the InvoiceTypeCode name.
--  10. Mixed-ownership zakat + income tax on the foreign share (rate a setting, default 20%, Income Tax Law Art. 7: to verify), deferred tax.
--  11. Zakat return schedules (provisions, depreciation difference, investments) with status, assessment and certificate.
--  12. Transfer-pricing disclosure of controlled transactions with thresholds as settings (to verify).
--  13. Withholding tax: treaty rate with a tax residency certificate and its expiry, annual statement per beneficiary.
--  14. Tax assessments and objections (deadline days a setting, default 60: to verify).
--  15. Real estate transaction tax on property sales (rate a setting, default 5%: to verify).
--  16. Excise tax (off by default; categories and rates per item are the company's figures: to verify).
--  17. VAT group return for a company group (intra-group supplies left out).

-- ---------------------------------------------------------------- 0. journal source «tax» (added to whatever list exists)
do $$
declare def text; vals text[];
begin
  select pg_get_constraintdef(oid) into def from pg_constraint where conrelid = 'public.journal_entries'::regclass and conname = 'journal_entries_source_check';
  vals := array(select m[1] from regexp_matches(coalesce(def, ''), '''([a-z_0-9]+)''', 'g') m);
  if not ('tax' = any(vals)) then
    vals := vals || array['tax'];
    execute 'alter table public.journal_entries drop constraint if exists journal_entries_source_check';
    execute format('alter table public.journal_entries add constraint journal_entries_source_check check (source = any (%L::text[]))', vals);
  end if;
end $$;

-- ---------------------------------------------------------------- accounts
create or replace function public.ensure_tax_accounts(p_company uuid) returns void
language sql security definer set search_path = public as $$
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header) values
    (p_company, '1830', 'أصل ضريبي مؤجل', 'Deferred tax asset', 'asset', '1000', false),
    (p_company, '2175', 'دفعات مقدمة من العملاء بفواتير ضريبية', 'Customer advance payments (tax-invoiced)', 'liab', '2000', false),
    (p_company, '2355', 'ضريبة الدخل المستحقة', 'Income tax payable', 'liab', '2000', false),
    (p_company, '2357', 'ضريبة التصرفات العقارية المستحقة', 'Real estate transaction tax payable', 'liab', '2000', false),
    (p_company, '2358', 'الضريبة الانتقائية المستحقة', 'Excise tax payable', 'liab', '2000', false),
    (p_company, '2365', 'التزام ضريبي مؤجل', 'Deferred tax liability', 'liab', '2000', false),
    (p_company, '5966', 'مصروف ضريبة الدخل', 'Income tax expense', 'exp', '5000', false),
    (p_company, '5968', 'ضريبة مدخلات غير قابلة للخصم', 'Non-recoverable input VAT', 'exp', '5000', false),
    (p_company, '5969', 'ضريبة التصرفات العقارية', 'Real estate transaction tax', 'exp', '5000', false),
    (p_company, '5971', 'الضريبة الانتقائية', 'Excise tax', 'exp', '5000', false),
    (p_company, '5977', 'غرامات وفروقات الربوط الضريبية', 'Tax assessment differences and penalties', 'exp', '5000', false)
  on conflict do nothing $$;

-- ---------------------------------------------------------------- settings
alter table public.companies add column if not exists vat_rc_rate numeric(5,2) not null default 15 check (vat_rc_rate between 0 and 100);
alter table public.companies add column if not exists vat_apport boolean not null default false;
alter table public.companies add column if not exists vat_apport_pct numeric(5,2) check (vat_apport_pct is null or vat_apport_pct between 0 and 100);
alter table public.companies add column if not exists vat_bd_months int not null default 12 check (vat_bd_months between 0 and 60);
alter table public.companies add column if not exists saudi_share_pct numeric(6,3) not null default 100 check (saudi_share_pct between 0 and 100);
alter table public.companies add column if not exists income_tax_rate numeric(5,2) not null default 20 check (income_tax_rate between 0 and 100);
alter table public.companies add column if not exists tp_disclosure_limit numeric(16,2) not null default 6000000 check (tp_disclosure_limit >= 0);
alter table public.companies add column if not exists tp_file_limit numeric(16,2) not null default 48000000 check (tp_file_limit >= 0);
alter table public.companies add column if not exists rett_rate numeric(5,2) not null default 5 check (rett_rate between 0 and 100);
alter table public.companies add column if not exists excise_on boolean not null default false;
alter table public.companies add column if not exists objection_days int not null default 60 check (objection_days between 1 and 365);

-- p: {vat_rc_rate, vat_apport, vat_apport_pct (null = the period's own ratio), vat_bd_months, saudi_share_pct, income_tax_rate,
--     tp_disclosure_limit, tp_file_limit, rett_rate, excise_on, objection_days} — only the keys given change
create or replace function public.tax_settings_set(p_company uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.companies set
    vat_rc_rate = coalesce((p->>'vat_rc_rate')::numeric, vat_rc_rate),
    vat_apport = coalesce((p->>'vat_apport')::boolean, vat_apport),
    vat_apport_pct = case when p ? 'vat_apport_pct' then nullif(p->>'vat_apport_pct', '')::numeric else vat_apport_pct end,
    vat_bd_months = coalesce((p->>'vat_bd_months')::int, vat_bd_months),
    saudi_share_pct = coalesce((p->>'saudi_share_pct')::numeric, saudi_share_pct),
    income_tax_rate = coalesce((p->>'income_tax_rate')::numeric, income_tax_rate),
    tp_disclosure_limit = coalesce((p->>'tp_disclosure_limit')::numeric, tp_disclosure_limit),
    tp_file_limit = coalesce((p->>'tp_file_limit')::numeric, tp_file_limit),
    rett_rate = coalesce((p->>'rett_rate')::numeric, rett_rate),
    excise_on = coalesce((p->>'excise_on')::boolean, excise_on),
    objection_days = coalesce((p->>'objection_days')::int, objection_days)
  where id = p_company;
end $$;

create or replace function public.tax_settings(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when public.fin_can(p_company, 'vat') or public.fin_can(p_company, 'reports') or public.has_role(p_company, array['owner','admin','finance']) then
    (select jsonb_build_object('vat_rc_rate', vat_rc_rate, 'vat_apport', vat_apport, 'vat_apport_pct', vat_apport_pct, 'vat_bd_months', vat_bd_months,
       'saudi_share_pct', saudi_share_pct, 'income_tax_rate', income_tax_rate, 'tp_disclosure_limit', tp_disclosure_limit, 'tp_file_limit', tp_file_limit,
       'rett_rate', rett_rate, 'excise_on', excise_on, 'objection_days', objection_days, 'vat_no', vat_no, 'vat_period', vat_period,
       'group_id', group_id) from public.companies where id = p_company) end $$;

-- may the caller work on the VAT return of this company (the «vat» finance permission)
create or replace function public.tax_can(p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$ select public.fin_can(p_company, 'vat') $$;

-- ---------------------------------------------------------------- filed returns lock their period
create table if not exists public.vat_returns (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  period_from date not null, period_to date not null check (period_to >= period_from),
  snapshot jsonb not null,
  net numeric(16,2) not null,
  credit_bf numeric(16,2) not null default 0 check (credit_bf >= 0),
  ref text check (ref is null or length(ref) <= 80),
  filed_at timestamptz not null default now(),
  filed_by uuid default auth.uid(),
  unique (company_id, period_from, period_to)
);
alter table public.vat_returns enable row level security;
drop policy if exists vat_returns_read on public.vat_returns;
create policy vat_returns_read on public.vat_returns for select using (company_id in (select public.perm_cos('vat')));
revoke all on public.vat_returns from anon, authenticated;
grant select on public.vat_returns to authenticated;

create or replace function public.vat_filed(p_company uuid, p_date date) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.vat_returns r where r.company_id = p_company and p_date between r.period_from and r.period_to) $$;
create or replace function public.vat_open_check(p_company uuid, p_date date) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if public.vat_filed(p_company, p_date) then raise exception 'إقرار ضريبة القيمة المضافة لهذه الفترة مقدَّم، فلا يتغير؛ سجّل التصحيح في فترة لاحقة'; end if;
  if p_date <= coalesce((select books_closed_through from public.companies where id = p_company), '-infinity') then
    raise exception 'التاريخ في فترة مقفلة'; end if;
end $$;

-- ---------------------------------------------------------------- 3. purchases: treatment per bill, category and use per line
alter table public.purchase_bills add column if not exists vat_treat text not null default 'domestic' check (vat_treat in ('domestic','import','rc'));
alter table public.purchase_bills add column if not exists rc_vat numeric(14,2) not null default 0;
alter table public.purchase_bills add column if not exists rc_entry uuid references public.journal_entries(id) on delete set null;
alter table public.purchase_bill_lines add column if not exists vat_cat text check (vat_cat is null or vat_cat in ('S','Z','E','O'));
alter table public.purchase_bill_lines add column if not exists input_use text not null default 't' check (input_use in ('t','x','c'));

-- a purchase line's category for the return: the one set on it, else standard when it carries VAT, else zero-rated
create or replace function public.vat_pcat(p_cat text, p_rate numeric) returns text
language sql immutable as $$ select coalesce(p_cat, case when coalesce(p_rate, 0) > 0 then 'S' else 'Z' end) $$;

-- p: {treat: domestic|import|rc, lines: [{id, cat: S|Z|E|O|null, use: t|x|c}]}
create or replace function public.bill_tax_set(p_company uuid, p_bill uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare b public.purchase_bills; tr text := coalesce(nullif(p->>'treat', ''), 'domestic'); l jsonb; base numeric; v numeric; jid uuid; c public.companies;
begin
  if not (public.fin_can(p_company, 'vat') or public.fin_can(p_company, 'purch')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into b from public.purchase_bills where id = p_bill and company_id = p_company for update;
  if not found then raise exception 'فاتورة الشراء غير موجودة'; end if;
  if not public.branch_ok(p_company, b.branch_id) then raise exception 'الفاتورة في فرع خارج فروعك' using errcode = '42501'; end if;
  if b.status <> 'posted' or b.is_opening then raise exception 'الفاتورة ملغاة أو رصيد افتتاحي'; end if;
  if tr not in ('domestic','import','rc') then raise exception 'المعالجة الضريبية غير معروفة'; end if;
  perform public.vat_open_check(p_company, b.date);
  for l in select * from jsonb_array_elements(coalesce(p->'lines', '[]')) loop
    if nullif(l->>'cat', '') is not null and l->>'cat' not in ('S','Z','E','O') then raise exception 'فئة الضريبة غير معروفة'; end if;
    if coalesce(nullif(l->>'use', ''), 't') not in ('t','x','c') then raise exception 'استخدام المدخلات غير معروف'; end if;
    update public.purchase_bill_lines set vat_cat = nullif(l->>'cat', ''), input_use = coalesce(nullif(l->>'use', ''), 't')
     where id = (l->>'id')::bigint and bill_id = p_bill;
  end loop;
  if exists(select 1 from public.purchase_bill_lines where bill_id = p_bill and vat_cat = 'S' and coalesce(vat_rate, 0) = 0) and tr = 'domestic' then
    raise exception 'بند «خاضع للنسبة الأساسية» بلا ضريبة: اختر «صفري» أو «معفى» أو الاحتساب العكسي'; end if;
  -- the reverse-charge entry follows the treatment: posted once, reversed when the treatment changes
  if b.rc_entry is not null then
    perform public.post_journal(p_company, b.date, 'عكس الاحتساب العكسي — فاتورة ' || b.no, 'tax', p_bill,
      (select jsonb_agg(jsonb_build_object('a', x.account_code, 'd', x.credit, 'c', x.debit, 'br', x.branch_id)) from public.journal_lines x where x.entry_id = b.rc_entry), b.rc_entry);
    update public.purchase_bills set rc_entry = null, rc_vat = 0 where id = p_bill;
  end if;
  if tr = 'rc' then
    if exists(select 1 from public.purchase_bill_lines where bill_id = p_bill and coalesce(vat, 0) <> 0) then
      raise exception 'المورد غير المقيم لا يحتسب ضريبة في فاتورته: الاحتساب العكسي لا يجتمع مع ضريبة على البنود'; end if;
    select * into c from public.companies where id = p_company;
    select coalesce(sum(amount), 0) into base from public.purchase_bill_lines where bill_id = p_bill and coalesce(vat_cat, 'S') = 'S';
    v := round(base * c.vat_rc_rate / 100, 2);
    if v > 0 then
      jid := public.post_journal(p_company, b.date, 'احتساب عكسي على خدمات مستوردة — فاتورة ' || b.no, 'tax', p_bill,
        jsonb_build_array(jsonb_build_object('a', '1400', 'd', v, 'br', b.branch_id), jsonb_build_object('a', '2200', 'c', v, 'br', b.branch_id)));
    end if;
    update public.purchase_bills set vat_treat = tr, rc_vat = v, rc_entry = jid where id = p_bill;
  else
    update public.purchase_bills set vat_treat = tr where id = p_bill and vat_treat is distinct from tr;
  end if;
  return jsonb_build_object('treat', tr, 'rc_vat', coalesce(v, 0));
end $$;

-- ---------------------------------------------------------------- 2. import VAT paid at customs
create table if not exists public.customs_vat (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  decl_no text not null check (length(btrim(decl_no)) between 3 and 40),
  decl_date date not null,
  bill_id uuid references public.purchase_bills(id) on delete set null,
  party_id uuid references public.parties(id) on delete set null,
  customs_value numeric(16,2) not null check (customs_value >= 0),
  duty numeric(16,2) not null default 0 check (duty >= 0),
  vat numeric(16,2) not null check (vat > 0),
  account_code text not null,
  branch_id uuid references public.branches(id) on delete set null,
  entry_id uuid references public.journal_entries(id) on delete set null,
  note text check (note is null or length(note) <= 300),
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  unique (company_id, decl_no),
  unique (company_id, no)
);
create index if not exists customs_vat_co_date on public.customs_vat(company_id, decl_date);
alter table public.customs_vat enable row level security;
drop policy if exists customs_vat_read on public.customs_vat;
create policy customs_vat_read on public.customs_vat for select using (company_id in (select public.perm_cos('vat')) or company_id in (select public.perm_cos('purch')));
drop policy if exists customs_vat_branch on public.customs_vat;
create policy customs_vat_branch on public.customs_vat as restrictive for all using (company_id in (select public.unscoped_cos()) or public.branch_ok(company_id, branch_id));
revoke all on public.customs_vat from anon, authenticated;
grant select on public.customs_vat to authenticated;

-- p: {decl_no, date, bill?, party?, value, duty?, vat, account (cash/bank or 2100 when the broker is paid later), note?}
create or replace function public.customs_vat_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare d date := coalesce(nullif(p->>'date', '')::date, public.riyadh_today()); acc text := coalesce(nullif(p->>'account', ''), '1120');
  bid uuid := nullif(p->>'bill', '')::uuid; b public.purchase_bills; br uuid; v numeric := round((p->>'vat')::numeric, 2); id_ uuid := gen_random_uuid(); jid uuid; no_ text; pid uuid := nullif(p->>'party', '')::uuid;
begin
  if not (public.fin_can(p_company, 'vat') or public.fin_can(p_company, 'purch')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(btrim(coalesce(p->>'decl_no', ''))) < 3 then raise exception 'اكتب رقم البيان الجمركي'; end if;
  if coalesce(v, 0) <= 0 then raise exception 'أدخل الضريبة المدفوعة في الجمارك'; end if;
  if coalesce((p->>'value')::numeric, -1) < 0 then raise exception 'أدخل القيمة الجمركية'; end if;
  if d > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if acc <> '2100' and acc not in (select code from public.accounts where company_id = p_company and parent_code = '1100' and not is_header) then raise exception 'اختر الصندوق أو البنك'; end if;
  if exists(select 1 from public.customs_vat where company_id = p_company and lower(btrim(decl_no)) = lower(btrim(p->>'decl_no'))) then raise exception 'البيان الجمركي مسجل مسبقا'; end if;
  perform public.vat_open_check(p_company, d);
  if bid is not null then
    select * into b from public.purchase_bills where id = bid and company_id = p_company and status = 'posted';
    if not found then raise exception 'فاتورة الشراء غير موجودة'; end if;
    br := b.branch_id; pid := coalesce(pid, b.party_id);
    update public.purchase_bills set vat_treat = 'import' where id = bid and vat_treat = 'domestic';
  else
    select m.branch_id into br from public.members m where m.company_id = p_company and m.user_id = (select auth.uid());
  end if;
  if not public.branch_ok(p_company, br) then raise exception 'الفرع خارج فروعك' using errcode = '42501'; end if;
  if pid is not null and not exists(select 1 from public.parties where id = pid and company_id = p_company) then raise exception 'الطرف غير صالح'; end if;
  if acc <> '2100' then
    perform pg_advisory_xact_lock(hashtext('cash:' || p_company::text || ':' || acc));
    if v > public.account_balance(p_company, acc, d) then raise exception 'الرصيد المتاح %', public.account_balance(p_company, acc, d); end if;
  end if;
  no_ := public.next_doc_no(p_company, 'CV');
  jid := public.post_journal(p_company, d, 'ضريبة استيراد مدفوعة في الجمارك — بيان ' || btrim(p->>'decl_no'), 'tax', id_,
    jsonb_build_array(jsonb_build_object('a', '1400', 'd', v, 'br', br), jsonb_build_object('a', acc, 'c', v, 'br', br)));
  insert into public.customs_vat(id, company_id, no, decl_no, decl_date, bill_id, party_id, customs_value, duty, vat, account_code, branch_id, entry_id, note)
  values (id_, p_company, no_, btrim(p->>'decl_no'), d, bid, pid, round((p->>'value')::numeric, 2), round(coalesce((p->>'duty')::numeric, 0), 2), v, acc, br, jid, nullif(btrim(p->>'note'), ''));
  return id_;
end $$;

create or replace function public.customs_vat_delete(p_company uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare x public.customs_vat;
begin
  if not (public.fin_can(p_company, 'vat') or public.fin_can(p_company, 'purch')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into x from public.customs_vat where id = p_id and company_id = p_company for update;
  if not found then raise exception 'السجل غير موجود'; end if;
  if not public.branch_ok(p_company, x.branch_id) then raise exception 'الفرع خارج فروعك' using errcode = '42501'; end if;
  perform public.vat_open_check(p_company, x.decl_date);
  perform public.reverse_source(p_company, p_id, public.riyadh_today(), 'حذف ضريبة استيراد ' || x.no);
  delete from public.customs_vat where id = p_id and company_id = p_company;
end $$;

-- ---------------------------------------------------------------- manual adjustments and corrections of earlier periods
create table if not exists public.vat_adjustments (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  date date not null,
  box text not null check (box in ('s_std','s_citizen','s_zero','s_export','s_exempt','p_std','p_import','p_rc','p_zero','p_exempt','corr')),
  amount numeric(16,2) not null default 0,
  vat numeric(16,2) not null default 0,
  kind text not null default 'other' check (kind in ('correction','apport_annual','other')),
  orig_from date, orig_to date,
  reason text not null check (length(btrim(reason)) between 5 and 300),
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists vat_adj_co_date on public.vat_adjustments(company_id, date);
alter table public.vat_adjustments enable row level security;
drop policy if exists vat_adj_read on public.vat_adjustments;
create policy vat_adj_read on public.vat_adjustments for select using (company_id in (select public.perm_cos('vat')));
revoke all on public.vat_adjustments from anon, authenticated;
grant select on public.vat_adjustments to authenticated;

create or replace function public.vat_adj_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare i uuid; d date := coalesce(nullif(p->>'date', '')::date, public.riyadh_today()); k text := coalesce(nullif(p->>'kind', ''), 'other');
begin
  perform public.require_fin(p_company, 'vat');
  perform public.need_all_branches(p_company);
  if k not in ('correction','other') then raise exception 'نوع التسوية غير معروف'; end if;
  if coalesce((p->>'amount')::numeric, 0) = 0 and coalesce((p->>'vat')::numeric, 0) = 0 then raise exception 'أدخل المبلغ أو الضريبة'; end if;
  if k = 'correction' and (nullif(p->>'orig_from', '') is null or nullif(p->>'orig_to', '')::date >= d) then raise exception 'حدّد الفترة السابقة التي يُصحَّح خطؤها'; end if;
  perform public.vat_open_check(p_company, d);
  insert into public.vat_adjustments(company_id, date, box, amount, vat, kind, orig_from, orig_to, reason)
  values (p_company, d, case when k = 'correction' then 'corr' else p->>'box' end, round(coalesce((p->>'amount')::numeric, 0), 2), round(coalesce((p->>'vat')::numeric, 0), 2), k,
    nullif(p->>'orig_from', '')::date, nullif(p->>'orig_to', '')::date, btrim(coalesce(p->>'reason', ''))) returning id into i;
  return i;
end $$;

create or replace function public.vat_adj_delete(p_company uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a public.vat_adjustments;
begin
  perform public.require_fin(p_company, 'vat');
  select * into a from public.vat_adjustments where id = p_id and company_id = p_company;
  if not found then raise exception 'التسوية غير موجودة'; end if;
  if a.kind = 'apport_annual' then raise exception 'تسوية التوزيع السنوي تُحذف بعكس قيدها من شاشة التوزيع النسبي'; end if;
  perform public.vat_open_check(p_company, a.date);
  delete from public.vat_adjustments where id = p_id and company_id = p_company;
end $$;

-- ---------------------------------------------------------------- 1. the return
-- a sales line's row of the return from its rate and its item's ZATCA exemption code (VATEX, ZATCA XML Implementation Standard):
-- std = standard rate; citizen = private education / healthcare to citizens (EDU, HEA); export = goods / services exported (32, 33);
-- exempt = financial services, life insurance, real estate (29, 29-7, 30); oos = out of scope (OOS, not in the return); zero = any other 0%
create or replace function public.vat_scat(p_rate numeric, p_code text) returns text
language sql immutable as $$
  select case when coalesce(p_rate, 0) > 0 then 'std'
              when p_code in ('VATEX-SA-EDU','VATEX-SA-HEA') then 'citizen'
              when p_code in ('VATEX-SA-32','VATEX-SA-33') then 'export'
              when p_code in ('VATEX-SA-29','VATEX-SA-29-7','VATEX-SA-30') then 'exempt'
              when p_code = 'VATEX-SA-OOS' then 'oos'
              else 'zero' end $$;

-- prepayment invoices and the deduction of an advance from the final invoice (tables first: the return reads them)
create table if not exists public.prepay_applications (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  prepay_id uuid not null references public.sales_invoices(id),
  invoice_id uuid not null references public.sales_invoices(id),
  payment_id uuid references public.payments(id) on delete set null,
  date date not null,
  amount numeric(14,2) not null check (amount > 0),
  net numeric(14,2) not null,
  vat numeric(14,2) not null,
  rate numeric(5,2) not null,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists prepay_app_inv on public.prepay_applications(invoice_id);
create index if not exists prepay_app_pre on public.prepay_applications(prepay_id);
create index if not exists prepay_app_co on public.prepay_applications(company_id, date);
alter table public.prepay_applications enable row level security;
drop policy if exists prepay_app_read on public.prepay_applications;
create policy prepay_app_read on public.prepay_applications for select using (company_id in (select public.perm_cos('sales')) or company_id in (select public.perm_cos('vat')));
revoke all on public.prepay_applications from anon, authenticated;
grant select on public.prepay_applications to authenticated;

create table if not exists public.vat_bad_debts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  invoice_id uuid not null unique references public.sales_invoices(id),
  date date not null,
  base numeric(14,2) not null,
  vat numeric(14,2) not null check (vat > 0),
  checks jsonb not null default '{}',
  note text check (note is null or length(note) <= 300),
  entry_id uuid references public.journal_entries(id) on delete set null,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists vat_bd_co on public.vat_bad_debts(company_id, date);
alter table public.vat_bad_debts enable row level security;
drop policy if exists vat_bd_read on public.vat_bad_debts;
create policy vat_bd_read on public.vat_bad_debts for select using (company_id in (select public.perm_cos('vat')));
revoke all on public.vat_bad_debts from anon, authenticated;
grant select on public.vat_bad_debts to authenticated;

-- every document's part in the return, per row: amount (the period's supplies), adj (returns, bad debts, advances deducted,
-- manual adjustments) and VAT. Internal: the callers check the permission and pass the branch scope (null = all branches).
-- p_excl: leave out supplies to and from sister companies (VAT group).
create or replace function public.vat_return_rows(p_company uuid, p_from date, p_to date, p_sc uuid[], p_excl boolean default false)
returns table(box text, kind text, id uuid, doc_id uuid, no text, date date, party_id uuid, who text, amount numeric, adj numeric, vat numeric)
language sql stable security definer set search_path = public as $$
  -- sales invoices, debit notes and prepayment invoices
  select 's_' || public.vat_scat(l.vat_rate, it.vat_exempt_code), case i.doc_type when 'debit' then 'debit' when 'prepay' then 'prepay' else 'invoice' end, i.id, i.id, i.no, i.date, i.party_id, null::text,
         sum(l.amount), 0::numeric, sum(l.vat)
    from public.sales_invoices i join public.sales_invoice_lines l on l.invoice_id = i.id left join public.items it on it.id = l.item_id
   where i.company_id = p_company and i.status = 'posted' and not coalesce(i.is_opening, false) and i.date between p_from and p_to
     and (p_sc is null or coalesce(i.branch_id = any(p_sc), false))
     and not (p_excl and exists(select 1 from public.parties pp where pp.id = i.party_id and pp.group_company_id is not null))
   group by 1, 2, i.id
  union all   -- sales credit notes
  select 's_' || public.vat_scat(l.vat_rate, it.vat_exempt_code), 'credit', n.id, n.doc_id, n.no, n.date, n.party_id, null, 0, -sum(l.amount), -sum(l.vat)
    from public.credit_notes n join public.credit_note_lines l on l.note_id = n.id left join public.items it on it.id = l.item_id left join public.sales_invoices si on si.id = n.doc_id
   where n.company_id = p_company and n.kind = 'sales' and n.date between p_from and p_to and (p_sc is null or coalesce(si.branch_id = any(p_sc), false))
     and not (p_excl and exists(select 1 from public.parties pp where pp.id = n.party_id and pp.group_company_id is not null))
   group by 1, n.id
  union all   -- bad-debt relief (VAT IR Art. 40(7))
  select 's_std', 'baddebt', b.id, b.invoice_id, si.no, b.date, si.party_id, null, 0, -b.base, -b.vat
    from public.vat_bad_debts b join public.sales_invoices si on si.id = b.invoice_id
   where b.company_id = p_company and b.date between p_from and p_to and (p_sc is null or coalesce(si.branch_id = any(p_sc), false))
  union all   -- advances deducted from final invoices: their VAT was declared with the prepayment invoice
  select 's_std', 'prepay_use', a.id, a.invoice_id, si.no, a.date, si.party_id, null, 0, -a.net, -a.vat
    from public.prepay_applications a join public.sales_invoices si on si.id = a.invoice_id
   where a.company_id = p_company and a.date between p_from and p_to and (p_sc is null or coalesce(si.branch_id = any(p_sc), false))
     and not (p_excl and exists(select 1 from public.parties pp where pp.id = si.party_id and pp.group_company_id is not null))
  union all   -- purchase bills: domestic and the non-standard lines of reverse-charge bills (imported goods come through customs)
  select case public.vat_pcat(l.vat_cat, l.vat_rate) when 'S' then 'p_std' when 'Z' then 'p_zero' when 'E' then 'p_exempt' else 'p_oos' end,
         'bill', b.id, b.id, coalesce(b.supplier_ref, b.no), b.date, b.party_id, null, sum(l.amount), 0, sum(l.vat)
    from public.purchase_bills b join public.purchase_bill_lines l on l.bill_id = b.id
   where b.company_id = p_company and b.status = 'posted' and not coalesce(b.is_opening, false) and b.date between p_from and p_to
     and (b.vat_treat = 'domestic' or (b.vat_treat = 'rc' and public.vat_pcat(l.vat_cat, 1) <> 'S'))
     and (p_sc is null or coalesce(b.branch_id = any(p_sc), false))
     and not (p_excl and exists(select 1 from public.parties pp where pp.id = b.party_id and pp.group_company_id is not null))
   group by 1, b.id
  union all   -- reverse charge: the standard-rated part of the bill and the VAT the company accounted for
  select 'p_rc', 'bill', b.id, b.id, coalesce(b.supplier_ref, b.no), b.date, b.party_id, null,
         coalesce((select sum(l.amount) from public.purchase_bill_lines l where l.bill_id = b.id and coalesce(l.vat_cat, 'S') = 'S'), 0), 0, b.rc_vat
    from public.purchase_bills b
   where b.company_id = p_company and b.status = 'posted' and b.vat_treat = 'rc' and b.date between p_from and p_to
     and (p_sc is null or coalesce(b.branch_id = any(p_sc), false))
  union all   -- imports: VAT paid at customs on the customs value
  select 'p_import', 'customs', c.id, coalesce(c.bill_id, c.id), c.decl_no, c.decl_date, c.party_id, null, c.customs_value, 0, c.vat
    from public.customs_vat c
   where c.company_id = p_company and c.decl_date between p_from and p_to and (p_sc is null or coalesce(c.branch_id = any(p_sc), false))
  union all   -- petty-cash purchases WITH VAT (those without VAT stay out of the return: owner's decision)
  select 'p_std', 'petty', c.id, c.id, c.no, c.date, null::uuid,
         (select e.full_name from public.petty_funds f join public.employees e on e.id = f.employee_id where f.id = c.fund_id),
         sum((x->>'amount')::numeric), 0, sum((x->>'vat')::numeric)
    from public.petty_claims c cross join lateral jsonb_array_elements(c.lines) x
   where c.company_id = p_company and c.status = 'approved' and c.date between p_from and p_to and coalesce((x->>'vat')::numeric, 0) > 0
     and (p_sc is null or coalesce((select e.branch_id from public.petty_funds f join public.employees e on e.id = f.employee_id where f.id = c.fund_id) = any(p_sc), false))
   group by c.id
  union all   -- purchase returns (debit notes to suppliers), in the row of the line they return
  select case when b.vat_treat = 'rc' and coalesce(sl.vat_cat, 'S') = 'S' then 'p_rc'
              else case public.vat_pcat(sl.vat_cat, l.vat_rate) when 'S' then 'p_std' when 'Z' then 'p_zero' when 'E' then 'p_exempt' else 'p_oos' end end,
         'credit', n.id, n.doc_id, n.no, n.date, n.party_id, null, 0, -sum(l.amount), -sum(l.vat)
    from public.credit_notes n join public.credit_note_lines l on l.note_id = n.id left join public.purchase_bill_lines sl on sl.id = l.src_line
    join public.purchase_bills b on b.id = n.doc_id
   where n.company_id = p_company and n.kind = 'purchase' and n.date between p_from and p_to and b.vat_treat <> 'import'
     and (p_sc is null or coalesce(b.branch_id = any(p_sc), false))
     and not (p_excl and exists(select 1 from public.parties pp where pp.id = n.party_id and pp.group_company_id is not null))
   group by 1, n.id, b.id
  union all   -- manual adjustments and corrections of earlier periods (company level: only for a member who sees every branch)
  select a.box, a.kind, a.id, a.id, null, a.date, null, a.reason, 0, a.amount, a.vat
    from public.vat_adjustments a
   where a.company_id = p_company and a.date between p_from and p_to and p_sc is null
$$;

-- input VAT apportionment (company with exempt supplies). Directly-exempt use: none deductible; common use: deductible by the ratio of
-- taxable supplies (standard, zero, exports, citizens) to all supplies in the period, unless the company fixed a provisional ratio.
-- The article and the rounding of the ratio: VAT Implementing Regulations (to verify) — the ratio is shown and can be fixed.
create or replace function public.vat_apport_core(p_company uuid, p_from date, p_to date, p_sc uuid[]) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare tx numeric; ex numeric; ratio numeric; pct numeric; xv numeric; cv numeric; rcr numeric; fixed numeric;
begin
  select vat_rc_rate, vat_apport_pct into rcr, fixed from public.companies where id = p_company;
  select coalesce(sum(r.amount + r.adj) filter (where r.box in ('s_std','s_citizen','s_zero','s_export')), 0), coalesce(sum(r.amount + r.adj) filter (where r.box = 's_exempt'), 0)
    into tx, ex from public.vat_return_rows(p_company, p_from, p_to, p_sc) r where r.box like 's\_%' and r.kind not in ('baddebt','prepay_use');
  ratio := case when tx + ex <= 0 then 100 else round(100 * greatest(tx, 0) / (greatest(tx, 0) + greatest(ex, 0)), 2) end;
  pct := coalesce(fixed, ratio);
  select coalesce(sum(case when b.vat_treat = 'rc' then round(l.amount * rcr / 100, 2) else l.vat end) filter (where l.input_use = 'x'), 0),
         coalesce(sum(case when b.vat_treat = 'rc' then round(l.amount * rcr / 100, 2) else l.vat end) filter (where l.input_use = 'c'), 0)
    into xv, cv
    from public.purchase_bills b join public.purchase_bill_lines l on l.bill_id = b.id
   where b.company_id = p_company and b.status = 'posted' and not coalesce(b.is_opening, false) and b.date between p_from and p_to and b.vat_treat in ('domestic','rc')
     and public.vat_pcat(l.vat_cat, case when b.vat_treat = 'rc' then 1 else l.vat_rate end) = 'S'
     and (p_sc is null or coalesce(b.branch_id = any(p_sc), false));
  return jsonb_build_object('ratio', ratio, 'pct', pct, 'fixed', fixed is not null, 'taxable', tx, 'exempt', ex, 'exempt_vat', xv, 'common_vat', cv,
    'nonrec', round(xv + cv * (1 - pct / 100), 2));
end $$;

-- the return as rows + totals. p_excl: VAT group (intra-group supplies left out)
create or replace function public.vat_return_core(p_company uuid, p_from date, p_to date, p_sc uuid[], p_excl boolean default false) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare rows_ jsonb; ap jsonb := null; c public.companies; nonrec numeric := 0; s jsonb; p jsonb; rc numeric; corr numeric; due numeric; w text[] := '{}';
begin
  select * into c from public.companies where id = p_company;
  if c.vat_apport then ap := public.vat_apport_core(p_company, p_from, p_to, p_sc); nonrec := (ap->>'nonrec')::numeric; end if;
  with r as (select * from public.vat_return_rows(p_company, p_from, p_to, p_sc, p_excl)),
       b as (select k.box, k.o from unnest(array['s_std','s_citizen','s_zero','s_export','s_exempt','p_std','p_import','p_rc','p_zero','p_exempt']) with ordinality k(box, o))
  select jsonb_agg(jsonb_build_object('box', b.box, 'amount', coalesce(x.amount, 0), 'adj', coalesce(x.adj, 0),
           'vat', coalesce(x.vat, 0) - case when b.box = 'p_std' then nonrec else 0 end, 'n', coalesce(x.n, 0)) order by b.o)
    into rows_
    from b left join (select r.box, round(sum(r.amount), 2) amount, round(sum(r.adj), 2) adj, round(sum(r.vat), 2) vat, count(distinct r.id) n from r group by r.box) x on x.box = b.box;
  select jsonb_build_object('amount', sum((e->>'amount')::numeric), 'adj', sum((e->>'adj')::numeric), 'vat', sum((e->>'vat')::numeric)) into s from jsonb_array_elements(rows_) e where e->>'box' like 's\_%';
  select jsonb_build_object('amount', sum((e->>'amount')::numeric), 'adj', sum((e->>'adj')::numeric), 'vat', sum((e->>'vat')::numeric)) into p from jsonb_array_elements(rows_) e where e->>'box' like 'p\_%';
  select coalesce((e->>'vat')::numeric, 0) into rc from jsonb_array_elements(rows_) e where e->>'box' = 'p_rc';
  select coalesce(round(sum(r.vat), 2), 0) into corr from public.vat_return_rows(p_company, p_from, p_to, p_sc, p_excl) r where r.box = 'corr';
  due := (s->>'vat')::numeric + rc - (p->>'vat')::numeric;
  if abs(corr) > 5000 then w := w || 'corr_limit'::text; end if;
  if coalesce(c.vat_no, '') = '' then w := w || 'no_vat_no'::text; end if;
  if exists(select 1 from jsonb_array_elements(rows_) e where e->>'box' = 's_citizen' and (e->>'n')::int > 0) then w := w || 'citizen'::text; end if;
  return jsonb_build_object('from', p_from, 'to', p_to, 'rows', rows_, 'sales', s, 'purchases', p, 'rc_output', rc, 'nonrec', nonrec, 'apport', ap,
    'due', round(due, 2), 'corr', corr, 'net', round(due + corr, 2), 'warnings', to_jsonb(w),
    'oos_sales', coalesce((select round(sum(r.amount + r.adj), 2) from public.vat_return_rows(p_company, p_from, p_to, p_sc, p_excl) r where r.box = 's_oos'), 0),
    'oos_purch', coalesce((select round(sum(r.amount + r.adj), 2) from public.vat_return_rows(p_company, p_from, p_to, p_sc, p_excl) r where r.box = 'p_oos'), 0));
end $$;

create or replace function public.vat_return(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc uuid[]; r jsonb; prev public.vat_returns; f public.vat_returns;
begin
  perform public.require_fin(p_company, 'vat');
  if p_to < p_from then raise exception 'نهاية الفترة قبل بدايتها'; end if;
  sc := public.jl_scope(p_company);
  r := public.vat_return_core(p_company, p_from, p_to, sc, false);
  select * into f from public.vat_returns where company_id = p_company and period_from = p_from and period_to = p_to;
  select * into prev from public.vat_returns where company_id = p_company and period_to < p_from order by period_to desc limit 1;
  return r || jsonb_build_object('scoped', sc is not null,
    'credit_bf_suggest', case when prev.id is not null and prev.net - prev.credit_bf < 0 then round(prev.credit_bf - prev.net, 2) else 0 end,
    'filed', case when f.id is null then null else jsonb_build_object('id', f.id, 'at', f.filed_at, 'ref', f.ref, 'net', f.net, 'credit_bf', f.credit_bf, 'snapshot', f.snapshot) end);
end $$;

-- the documents behind one row (drill-down)
create or replace function public.vat_return_docs(p_company uuid, p_from date, p_to date, p_box text) returns table(kind text, id uuid, doc_id uuid, no text, date date, party text, amount numeric, adj numeric, vat numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'vat');
  if p_box not in ('s_std','s_citizen','s_zero','s_export','s_exempt','s_oos','p_std','p_import','p_rc','p_zero','p_exempt','p_oos','corr') then raise exception 'خانة غير معروفة'; end if;
  return query select r.kind, r.id, r.doc_id, r.no, r.date, coalesce(p.name, r.who), round(r.amount, 2), round(r.adj, 2), round(r.vat, 2)
    from public.vat_return_rows(p_company, p_from, p_to, public.jl_scope(p_company), false) r left join public.parties p on p.id = r.party_id
   where r.box = p_box order by r.date, r.no;
end $$;

-- filing: the figures of the period are kept as they were submitted; documents and adjustments of the period are then locked
create or replace function public.vat_return_file(p_company uuid, p_from date, p_to date, p_ref text, p_credit_bf numeric default 0) returns uuid
language plpgsql security definer set search_path = public as $$
declare r jsonb; i uuid;
begin
  perform public.require_fin(p_company, 'vat');
  perform public.need_all_branches(p_company);
  if not public.has_role(p_company, array['owner','admin','finance','accountant']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_to >= public.riyadh_today() then raise exception 'الفترة لم تنته بعد'; end if;
  if exists(select 1 from public.vat_returns where company_id = p_company and period_from <= p_to and period_to >= p_from) then raise exception 'فترة متداخلة مع إقرار مقدَّم'; end if;
  if coalesce(p_credit_bf, 0) < 0 then raise exception 'الرصيد المرحّل لا يكون سالبا'; end if;
  r := public.vat_return_core(p_company, p_from, p_to, null, false);
  insert into public.vat_returns(company_id, period_from, period_to, snapshot, net, credit_bf, ref)
  values (p_company, p_from, p_to, r, (r->>'net')::numeric, round(coalesce(p_credit_bf, 0), 2), nullif(btrim(p_ref), '')) returning id into i;
  return i;
end $$;

create or replace function public.vat_return_unfile(p_company uuid, p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'فتح الإقرار المقدَّم للمالك أو مدير النظام' using errcode = '42501'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'اكتب السبب'; end if;
  delete from public.vat_returns where id = p_id and company_id = p_company;
  if not found then raise exception 'الإقرار غير موجود'; end if;
  insert into public.audit_log(company_id, actor, action, entity, entity_id, data)
  values (p_company, (select auth.uid()), 'vat_return_unfile', 'vat_returns', p_id::text, jsonb_build_object('reason', btrim(p_reason)));
end $$;

-- ---------------------------------------------------------------- 5. bad-debt VAT relief
-- VAT Implementing Regulations Art. 40(7) (amended): output VAT on a debt written off may be reduced when the conditions are met.
-- Waad checks what it can see (the invoice is posted, its VAT declared in an earlier period, the debt written off in the books
-- (0208 bad_debt_writeoff), and the minimum age the company set, default 12 months: to verify against the current text); the
-- accountant confirms the rest (efforts to collect, the customer notified) before posting.
create or replace function public.vat_bd_check(p_company uuid, p_invoice uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare i public.sales_invoices; wo numeric; mo int; mn int; why text[] := '{}'; v numeric; b numeric;
begin
  perform public.require_fin(p_company, 'vat');
  select * into i from public.sales_invoices where id = p_invoice and company_id = p_company;
  if not found then raise exception 'الفاتورة غير موجودة'; end if;
  if not public.branch_ok(p_company, i.branch_id) then raise exception 'الفرع خارج فروعك' using errcode = '42501'; end if;
  select vat_bd_months into mn from public.companies where id = p_company;
  select coalesce(sum(amount), 0) into wo from public.payments where invoice_id = i.id and account_code = '1290';
  mo := (extract(year from age(public.riyadh_today(), i.date)) * 12 + extract(month from age(public.riyadh_today(), i.date)))::int;
  if i.status <> 'posted' then why := why || 'الفاتورة ملغاة'::text; end if;
  if coalesce(i.vat, 0) <= 0 then why := why || 'الفاتورة بلا ضريبة'::text; end if;
  if wo <= 0 then why := why || 'لم يُشطب الدين في الدفاتر (شطب دين معدوم أولا)'::text; end if;
  if mo < mn then why := why || ('عمر الدين ' || mo || ' شهرا وأقل من ' || mn)::text; end if;
  if exists(select 1 from public.vat_bad_debts where invoice_id = i.id) then why := why || 'سُجلت تسوية هذه الفاتورة مسبقا'::text; end if;
  v := case when coalesce(i.total, 0) > 0 then round(i.vat * least(wo, i.total) / i.total, 2) else 0 end;
  b := case when coalesce(i.total, 0) > 0 then round(i.subtotal * least(wo, i.total) / i.total, 2) else 0 end;
  return jsonb_build_object('invoice', i.no, 'date', i.date, 'total', i.total, 'vat', i.vat, 'written_off', wo, 'months', mo, 'min_months', mn,
    'base', b, 'relief', v, 'ok', cardinality(why) = 0, 'why', to_jsonb(why));
end $$;

create or replace function public.vat_bd_post(p_company uuid, p_invoice uuid, p_date date, p_note text) returns uuid
language plpgsql security definer set search_path = public as $$
declare k jsonb := public.vat_bd_check(p_company, p_invoice); id_ uuid := gen_random_uuid(); jid uuid; br uuid; d date := coalesce(p_date, public.riyadh_today());
begin
  if not (k->>'ok')::boolean then raise exception 'لا تنطبق شروط التسوية: %', (select string_agg(x, '، ') from jsonb_array_elements_text(k->'why') x); end if;
  if d > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  perform public.vat_open_check(p_company, d);
  perform public.ensure_cfo_accounts(p_company);
  select branch_id into br from public.sales_invoices where id = p_invoice;
  jid := public.post_journal(p_company, d, 'تسوية ضريبة دين معدوم — فاتورة ' || (k->>'invoice'), 'tax', id_,
    jsonb_build_array(jsonb_build_object('a', '2200', 'd', (k->>'relief')::numeric, 'br', br), jsonb_build_object('a', '5961', 'c', (k->>'relief')::numeric, 'br', br)));
  insert into public.vat_bad_debts(id, company_id, invoice_id, date, base, vat, checks, note, entry_id)
  values (id_, p_company, p_invoice, d, (k->>'base')::numeric, (k->>'relief')::numeric, k, nullif(btrim(p_note), ''), jid);
  return id_;
end $$;

create or replace function public.vat_bd_delete(p_company uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare x public.vat_bad_debts;
begin
  perform public.require_fin(p_company, 'vat');
  select * into x from public.vat_bad_debts where id = p_id and company_id = p_company for update;
  if not found then raise exception 'التسوية غير موجودة'; end if;
  if not public.branch_ok(p_company, (select branch_id from public.sales_invoices where id = x.invoice_id)) then raise exception 'الفرع خارج فروعك' using errcode = '42501'; end if;
  perform public.vat_open_check(p_company, x.date);
  perform public.reverse_source(p_company, p_id, x.date, 'إلغاء تسوية ضريبة دين معدوم');
  delete from public.vat_bad_debts where id = p_id and company_id = p_company;
end $$;

-- ---------------------------------------------------------------- 6. apportionment: posting per period, annual adjustment
create table if not exists public.vat_apport_runs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('period','annual')),
  period_from date not null, period_to date not null,
  pct numeric(5,2) not null,
  amount numeric(14,2) not null,
  calc jsonb not null,
  entry_id uuid references public.journal_entries(id) on delete set null,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  unique (company_id, kind, period_from, period_to)
);
alter table public.vat_apport_runs enable row level security;
drop policy if exists vat_apport_read on public.vat_apport_runs;
create policy vat_apport_read on public.vat_apport_runs for select using (company_id in (select public.perm_cos('vat')));
revoke all on public.vat_apport_runs from anon, authenticated;
grant select on public.vat_apport_runs to authenticated;

create or replace function public.vat_apport(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'vat');
  perform public.need_all_branches(p_company);
  return public.vat_apport_core(p_company, p_from, p_to, null) || jsonb_build_object('posted',
    (select jsonb_build_object('amount', amount, 'pct', pct, 'at', created_at) from public.vat_apport_runs where company_id = p_company and kind = 'period' and period_from = p_from and period_to = p_to));
end $$;

-- the period's non-deductible input VAT: Dr 5968 / Cr 1400 (once per period)
create or replace function public.vat_apport_post(p_company uuid, p_from date, p_to date) returns uuid
language plpgsql security definer set search_path = public as $$
declare ap jsonb; id_ uuid := gen_random_uuid(); jid uuid; v numeric;
begin
  perform public.require_fin(p_company, 'vat');
  perform public.need_all_branches(p_company);
  if not coalesce((select vat_apport from public.companies where id = p_company), false) then raise exception 'فعّل التوزيع النسبي في إعدادات الضرائب أولا'; end if;
  perform public.vat_open_check(p_company, p_to);
  if exists(select 1 from public.vat_apport_runs where company_id = p_company and kind = 'period' and period_from = p_from and period_to = p_to) then raise exception 'رُحّل توزيع هذه الفترة مسبقا'; end if;
  ap := public.vat_apport_core(p_company, p_from, p_to, null); v := (ap->>'nonrec')::numeric;
  if v <= 0 then raise exception 'لا توجد ضريبة غير قابلة للخصم في هذه الفترة'; end if;
  perform public.ensure_tax_accounts(p_company);
  jid := public.post_journal(p_company, p_to, 'ضريبة مدخلات غير قابلة للخصم (التوزيع النسبي ' || (ap->>'pct') || '%) ' || p_from || ' — ' || p_to, 'tax', id_,
    jsonb_build_array(jsonb_build_object('a', '5968', 'd', v, 'br', null), jsonb_build_object('a', '1400', 'c', v, 'br', null)));
  insert into public.vat_apport_runs(id, company_id, kind, period_from, period_to, pct, amount, calc, entry_id) values (id_, p_company, 'period', p_from, p_to, (ap->>'pct')::numeric, v, ap, jid);
  return id_;
end $$;

-- annual adjustment: the year's own ratio against what the periods deducted; the difference goes into the return of p_date's period
create or replace function public.vat_apport_year(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ap jsonb; req numeric; posted numeric; ratio numeric;
begin
  perform public.require_fin(p_company, 'vat');
  perform public.need_all_branches(p_company);
  ap := public.vat_apport_core(p_company, p_from, p_to, null);
  ratio := (ap->>'ratio')::numeric;
  req := round((ap->>'exempt_vat')::numeric + (ap->>'common_vat')::numeric * (1 - ratio / 100), 2);
  select coalesce(sum(amount), 0) into posted from public.vat_apport_runs where company_id = p_company and kind = 'period' and period_from >= p_from and period_to <= p_to;
  return ap || jsonb_build_object('year_ratio', ratio, 'required', req, 'deducted_periods', posted, 'diff', round(req - posted, 2),
    'done', (select jsonb_build_object('amount', amount, 'at', created_at) from public.vat_apport_runs where company_id = p_company and kind = 'annual' and period_from = p_from and period_to = p_to));
end $$;

create or replace function public.vat_apport_year_post(p_company uuid, p_from date, p_to date, p_date date) returns uuid
language plpgsql security definer set search_path = public as $$
declare y jsonb := public.vat_apport_year(p_company, p_from, p_to); dif numeric := (y->>'diff')::numeric; id_ uuid := gen_random_uuid(); jid uuid; d date := coalesce(p_date, public.riyadh_today());
begin
  if y->'done' is not null and y->'done' <> 'null'::jsonb then raise exception 'رُحّلت التسوية السنوية مسبقا'; end if;
  if dif = 0 then raise exception 'لا فرق في التسوية السنوية'; end if;
  if d < p_to then raise exception 'التسوية السنوية تُسجل بعد نهاية السنة'; end if;
  perform public.vat_open_check(p_company, d);
  perform public.ensure_tax_accounts(p_company);
  jid := public.post_journal(p_company, d, 'التسوية السنوية لتوزيع ضريبة المدخلات ' || p_from || ' — ' || p_to, 'tax', id_,
    case when dif > 0 then jsonb_build_array(jsonb_build_object('a', '5968', 'd', dif, 'br', null), jsonb_build_object('a', '1400', 'c', dif, 'br', null))
         else jsonb_build_array(jsonb_build_object('a', '1400', 'd', -dif, 'br', null), jsonb_build_object('a', '5968', 'c', -dif, 'br', null)) end);
  insert into public.vat_apport_runs(id, company_id, kind, period_from, period_to, pct, amount, calc, entry_id) values (id_, p_company, 'annual', p_from, p_to, (y->>'year_ratio')::numeric, dif, y, jid);
  insert into public.vat_adjustments(company_id, date, box, amount, vat, kind, orig_from, orig_to, reason)
  values (p_company, d, 'p_std', 0, -dif, 'apport_annual', p_from, p_to, 'التسوية السنوية لتوزيع ضريبة المدخلات بنسبة السنة ' || (y->>'year_ratio') || '%');
  return id_;
end $$;

-- ---------------------------------------------------------------- 7. VAT accounts against the return
create or replace function public.vat_gl_recon(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; go numeric; gi numeric; ro numeric; ri numeric;
begin
  perform public.require_fin(p_company, 'vat');
  perform public.need_all_branches(p_company);
  r := public.vat_return_core(p_company, p_from, p_to, null, false);
  select coalesce(sum(l.credit - l.debit) filter (where l.account_code = '2200'), 0), coalesce(sum(l.debit - l.credit) filter (where l.account_code = '1400'), 0) into go, gi
    from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
   where e.company_id = p_company and e.date between p_from and p_to and l.account_code in ('1400','2200') and e.source not in ('opening','closing');
  ro := (r->'sales'->>'vat')::numeric + (r->>'rc_output')::numeric; ri := (r->'purchases'->>'vat')::numeric;
  return jsonb_build_object('gl_out', go, 'ret_out', ro, 'diff_out', round(go - ro, 2), 'gl_in', gi, 'ret_in', ri, 'diff_in', round(gi - ri, 2), 'corr', r->'corr',
    'by_source', coalesce((select jsonb_agg(jsonb_build_object('source', x.source, 'out', x.o, 'in', x.i) order by x.source) from (
        select e.source, round(sum(l.credit - l.debit) filter (where l.account_code = '2200'), 2) o, round(sum(l.debit - l.credit) filter (where l.account_code = '1400'), 2) i
          from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
         where e.company_id = p_company and e.date between p_from and p_to and l.account_code in ('1400','2200') and e.source not in ('opening','closing') group by e.source) x), '[]'),
    'manual', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'no', e.no, 'date', e.date, 'memo', e.memo, 'account', l.account_code, 'debit', l.debit, 'credit', l.credit) order by e.date, e.no)
        from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
       where e.company_id = p_company and e.date between p_from and p_to and l.account_code in ('1400','2200') and e.source in ('manual','reversal')), '[]'));
end $$;

-- ---------------------------------------------------------------- 4. advance payments with a tax invoice
-- ZATCA: VAT is due on an advance when it is received (tax point; VAT Implementing Regulations, tax point of advance payments:
-- to verify the article), so the advance gets a tax invoice of type 386 (prepayment, ZATCA XML Implementation Standard), and the
-- final invoice deducts it (prepayment line + PrepaidAmount). Books: the prepayment invoice Dr 1200 / Cr 2175 + 2200; the
-- deduction Dr 2175 + 2200 / Cr 1200 as a «payment» row on the final invoice (account 2175), so balances, statements and aging
-- need no change; the final invoice declares its full VAT and the return takes the advance's VAT out in the same period.
alter table public.sales_invoices drop constraint if exists sales_invoices_doc_type_check;
alter table public.sales_invoices add constraint sales_invoices_doc_type_check check (doc_type in ('invoice','debit','prepay'));
alter table public.zatca_docs drop constraint if exists zatca_docs_kind_check;
alter table public.zatca_docs add constraint zatca_docs_kind_check check (kind in ('invoice','credit','debit','prepay'));

create or replace function public.zatca_docs_guard() returns trigger
language plpgsql as $$
begin
  if tg_op = 'DELETE' and public.purging() then return old; end if;
  if tg_op = 'DELETE' then raise exception 'سجل زاتكا لا يُحذف' using errcode = '42501'; end if;
  if (new.company_id, new.unit, new.icv, new.doc_id, new.inv_type) is distinct from (old.company_id, old.unit, old.icv, old.doc_id, old.inv_type)
     or (new.kind is distinct from old.kind and not (old.kind = 'invoice' and new.kind in ('debit','prepay') and old.hash is null))
     or (old.pih is not null and new.pih is distinct from old.pih) or (old.hash is not null and new.hash is distinct from old.hash) then
    raise exception 'سجل زاتكا لا يتغيّر' using errcode = '42501';
  end if;
  return new;
end $$;

-- the service item a prepayment invoice line carries (one per company, created when first needed)
create or replace function public.prepay_item(p_company uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare i uuid;
begin
  select id into i from public.items where company_id = p_company and code = 'ADV-PREPAY';
  if i is null then
    insert into public.items(company_id, code, name, name_en, type, unit, sale_price, vat_rate)
    values (p_company, 'ADV-PREPAY', 'دفعة مقدمة', 'Advance payment', 'service', 'دفعة', 0, 15) returning id into i;
  end if;
  update public.items set active = true where id = i and not coalesce(active, true);
  return i;
end $$;

-- p: {party, date, amount (before VAT), rate (default 15, 0 for a company without a VAT number), note, account (optional: received now into it)}
create or replace function public.prepay_invoice_post(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare pid uuid := nullif(p->>'party', '')::uuid; d date := coalesce(nullif(p->>'date', '')::date, public.riyadh_today()); amt numeric := round((p->>'amount')::numeric, 2);
  r numeric; v numeric; iid uuid; no_ text; reg boolean;
begin
  perform public.require_fin(p_company, 'sales');
  if not exists(select 1 from public.parties where id = pid and company_id = p_company and kind = 'customer') then raise exception 'اختر العميل'; end if;
  if coalesce(amt, 0) <= 0 then raise exception 'أدخل مبلغ الدفعة المقدمة'; end if;
  if d > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  select coalesce(btrim(vat_no), '') <> '' into reg from public.companies where id = p_company;
  r := coalesce(nullif(p->>'rate', '')::numeric, case when reg then 15 else 0 end);
  if r not in (0, 5, 15) then raise exception 'نسبة الضريبة غير صحيحة'; end if;
  v := round(amt * r / 100, 2);
  perform public.ensure_tax_accounts(p_company);
  no_ := public.next_doc_no(p_company, 'INV');
  insert into public.sales_invoices(company_id, no, date, due_date, party_id, subtotal, vat, total, note)
  values (p_company, no_, d, d, pid, amt, v, amt + v, coalesce(nullif(btrim(p->>'note'), ''), 'فاتورة دفعة مقدمة')) returning id into iid;
  insert into public.sales_invoice_lines(invoice_id, item_id, qty, unit_price, vat_rate, amount, vat, cost) values (iid, public.prepay_item(p_company), 1, amt, r, amt, v, 0);
  update public.sales_invoices set doc_type = 'prepay' where id = iid;
  update public.zatca_docs set kind = 'prepay' where doc_id = iid and status = 'pending' and hash is null;
  perform public.post_journal(p_company, d, 'فاتورة دفعة مقدمة ' || no_, 'sales', iid, jsonb_build_array(
    jsonb_build_object('a', '1200', 'd', amt + v), jsonb_build_object('a', '2175', 'c', amt), jsonb_build_object('a', '2200', 'c', v)));
  if nullif(p->>'account', '') is not null then
    perform public.record_payment(p_company, jsonb_build_object('direction', 'in', 'party', pid, 'invoice', iid, 'amount', amt + v, 'date', d, 'account', p->>'account', 'note', 'دفعة مقدمة ' || no_));
  end if;
  return iid;
end $$;

-- a customer's prepayment invoices with what is left to deduct
create or replace function public.prepay_open(p_company uuid, p_party uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'sales');
  return coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'no', i.no, 'date', i.date, 'total', i.total, 'vat', i.vat, 'paid', x.paid, 'used', x.used,
      'left', round(i.total - x.used - x.cn, 2)) order by i.date, i.no)
    from public.sales_invoices i
    cross join lateral (select coalesce((select sum(a.amount) from public.prepay_applications a where a.prepay_id = i.id), 0) used,
                               coalesce((select sum(n.total) from public.credit_notes n where n.doc_id = i.id), 0) cn,
                               coalesce((select sum(y.amount) from public.payments y where y.invoice_id = i.id), 0) paid) x
   where i.company_id = p_company and i.party_id = p_party and i.doc_type = 'prepay' and i.status = 'posted' and public.branch_ok(p_company, i.branch_id)
     and i.total - x.used - x.cn > 0.004), '[]');
end $$;

create or replace function public.prepay_apply_core(p_company uuid, p_invoice uuid, p_prepay uuid, p_amount numeric, p_date date) returns uuid
language plpgsql security definer set search_path = public as $$
declare f public.sales_invoices; a public.sales_invoices; amt numeric := round(p_amount, 2); lft numeric; v numeric; r numeric; pid uuid; no_ text;
begin
  select * into f from public.sales_invoices where id = p_invoice and company_id = p_company and status = 'posted' for update;
  if not found or f.doc_type <> 'invoice' or f.is_opening then raise exception 'الخصم يكون على فاتورة مبيعات نهائية قائمة'; end if;
  select * into a from public.sales_invoices where id = p_prepay and company_id = p_company and status = 'posted' and doc_type = 'prepay' for update;
  if not found then raise exception 'فاتورة الدفعة المقدمة غير موجودة'; end if;
  if a.party_id <> f.party_id then raise exception 'الدفعة المقدمة لعميل آخر'; end if;
  if not public.branch_ok(p_company, a.branch_id) or not public.branch_ok(p_company, f.branch_id) then raise exception 'الفرع خارج فروعك' using errcode = '42501'; end if;
  if coalesce(amt, 0) <= 0 then raise exception 'أدخل المبلغ المخصوم'; end if;
  lft := a.total - coalesce((select sum(x.amount) from public.prepay_applications x where x.prepay_id = a.id), 0) - coalesce((select sum(n.total) from public.credit_notes n where n.doc_id = a.id), 0);
  if amt > round(lft, 2) + 0.001 then raise exception 'المتبقي من الدفعة المقدمة %', round(lft, 2); end if;
  if amt > round(f.total - public.paid_on(f.id), 2) + 0.001 then raise exception 'المبلغ أكبر من المتبقي على الفاتورة (%)', round(f.total - public.paid_on(f.id), 2); end if;
  if p_date < a.date or p_date < f.date then raise exception 'التاريخ قبل تاريخ الفاتورة'; end if;
  v := case when a.total > 0 then round(a.vat * amt / a.total, 2) else 0 end;
  select max(vat_rate) into r from public.sales_invoice_lines where invoice_id = a.id;
  perform public.ensure_tax_accounts(p_company);
  no_ := public.next_doc_no(p_company, 'RV');
  insert into public.payments(company_id, no, direction, party_id, invoice_id, date, amount, account_code, note)
  values (p_company, no_, 'in', f.party_id, f.id, p_date, amt, '2175', 'خصم الدفعة المقدمة ' || a.no) returning id into pid;
  perform public.post_journal(p_company, p_date, 'خصم الدفعة المقدمة ' || a.no || ' من الفاتورة ' || f.no, 'receipt', pid,
    jsonb_build_array(jsonb_build_object('a', '2175', 'd', amt - v), jsonb_build_object('a', '2200', 'd', v), jsonb_build_object('a', '1200', 'c', amt)));
  insert into public.prepay_applications(company_id, prepay_id, invoice_id, payment_id, date, amount, net, vat, rate)
  values (p_company, a.id, f.id, pid, p_date, amt, amt - v, v, coalesce(r, 0));
  return pid;
end $$;

-- a final invoice of an invoice not sent to ZATCA (a linked company deducts the advance when it issues the invoice: post_sales_invoice_tax)
create or replace function public.prepay_apply(p_company uuid, p_invoice uuid, p_prepay uuid, p_amount numeric) returns uuid
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'sales');
  if exists(select 1 from public.zatca_docs where doc_id = p_invoice) then
    raise exception 'الفاتورة في سلسلة الفوترة الإلكترونية: تُخصم الدفعة المقدمة عند إصدار الفاتورة النهائية'; end if;
  return public.prepay_apply_core(p_company, p_invoice, p_prepay, p_amount, greatest(public.riyadh_today(), (select date from public.sales_invoices where id = p_invoice)));
end $$;

-- ---------------------------------------------------------------- 9. special invoice flags (ZATCA InvoiceTypeCode name «NNPNESB»)
-- P third-party billing, N nominal supply, E export, S summary, B self-billing. A customer may carry them (an export customer: E);
-- an invoice adds its own (P, N, S, B) when issued. Export invoices are tax (standard) invoices.
alter table public.parties add column if not exists zatca_flags text check (zatca_flags is null or zatca_flags ~ '^[PNESB]{0,5}$');
alter table public.sales_invoices add column if not exists zatca_flags text check (zatca_flags is null or zatca_flags ~ '^[PNSB]{0,4}$');

create or replace function public.party_zatca_flags_set(p_company uuid, p_party uuid, p_flags text) returns void
language plpgsql security definer set search_path = public as $$
declare f text := upper(coalesce(p_flags, ''));
begin
  perform public.require_fin(p_company, 'sales');
  if f !~ '^[PNESB]*$' then raise exception 'رموز غير معروفة'; end if;
  f := (select string_agg(distinct c, '' order by c) from regexp_split_to_table(f, '') c where c <> '');
  if position('E' in coalesce(f, '')) > 0 and position('B' in coalesce(f, '')) > 0 then raise exception 'الفوترة الذاتية لا تجتمع مع التصدير'; end if;
  update public.parties set zatca_flags = nullif(f, '') where id = p_party and company_id = p_company and kind = 'customer';
  if not found then raise exception 'العميل غير موجود'; end if;
end $$;

-- the sales form when the invoice deducts advances or carries flags: one transaction, so the document goes to ZATCA complete
-- p_tax: {flags: 'PNSB' subset, prepays: [{id, amount}]}
create or replace function public.post_sales_invoice_tax(p_company uuid, p_doc jsonb, p_tax jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare iid uuid; f text := upper(coalesce(p_tax->>'flags', '')); x jsonb; d date;
begin
  perform public.require_fin(p_company, 'sales');
  if f !~ '^[PNSB]*$' then raise exception 'رموز الفاتورة غير معروفة'; end if;
  iid := public.post_sales_invoice_sn(p_company, p_doc);
  if f <> '' then update public.sales_invoices set zatca_flags = (select string_agg(distinct c, '' order by c) from regexp_split_to_table(f, '') c where c <> '') where id = iid; end if;
  select date into d from public.sales_invoices where id = iid;
  for x in select * from jsonb_array_elements(coalesce(p_tax->'prepays', '[]')) loop
    perform public.prepay_apply_core(p_company, iid, (x->>'id')::uuid, (x->>'amount')::numeric, d);
  end loop;
  return iid;
end $$;

-- a new sales document joins the chain (0139) — an export customer's invoices are tax (standard) invoices
create or replace function public.zatca_enqueue() returns trigger
language plpgsql security definer set search_path = public as $$
declare k text; pty uuid; t text; n bigint; br uuid; u uuid; inchain boolean := false;
begin
  if tg_table_name = 'sales_invoices' then
    if new.is_opening then return new; end if;
    k := 'invoice'; pty := new.party_id; br := new.branch_id;
  else
    if new.kind <> 'sales' then return new; end if;
    k := 'credit'; pty := new.party_id;
    select z.inv_type, z.unit, true into t, br, inchain from public.zatca_docs z where z.doc_id = new.doc_id;
    if not coalesce(inchain, false) then select s.branch_id into br from public.sales_invoices s where s.id = new.doc_id; end if;
  end if;
  if br is not null then
    update public.zatca_units set icv = icv + 1, updated_at = now() where branch_id = br and company_id = new.company_id and enabled returning icv into n;
    if n is not null then u := br; end if;
  end if;
  if n is null then
    update public.zatca_settings set icv = icv + 1, updated_at = now() where company_id = new.company_id and enabled returning icv into n;
    if n is null then return new; end if;
  end if;
  if t is null then
    select case when nullif(trim(vat_no), '') is not null or coalesce(zatca_flags, '') like '%E%' then 'standard' else 'simplified' end into t from public.parties where id = pty;
  end if;
  insert into public.zatca_docs(company_id, unit, icv, kind, doc_id, inv_type) values (new.company_id, u, n, k, new.id, coalesce(t, 'simplified'));
  return new;
end $$;

-- the document for the XML: + flags, the buyer's country (export), the advances deducted (prepayment lines)
create or replace function public.zatca_doc_data(p_doc uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare z public.zatca_docs; c public.companies; p public.parties; no text; d date; t timestamptz; ref text; rsn text; lines jsonb; idate date; fl text; src uuid; pre jsonb := '[]';
begin
  select * into z from public.zatca_docs where doc_id = p_doc;
  if not found then return null; end if;
  select * into c from public.companies where id = z.company_id;
  if z.kind = 'credit' then
    select n.no, n.date, n.created_at, n.reason, (select s.no from public.sales_invoices s where s.id = n.doc_id), n.party_id, n.doc_id into no, d, t, rsn, ref, p.id, src
      from public.credit_notes n where n.id = p_doc;
    select coalesce(jsonb_agg(jsonb_build_object('name', coalesce(i.name, 'بند'), 'qty', l.qty, 'price', l.unit_price, 'rate', l.vat_rate,
      'amount', l.amount, 'vat', l.vat, 'exemptCode', i.vat_exempt_code, 'exemptReason', i.vat_exempt_reason) order by l.id), '[]') into lines
      from public.credit_note_lines l left join public.items i on i.id = l.item_id where l.note_id = p_doc;
  else
    select s.no, s.date, s.created_at, s.reason, (select r.no from public.sales_invoices r where r.id = s.ref_id), s.party_id, s.id into no, d, t, rsn, ref, p.id, src
      from public.sales_invoices s where s.id = p_doc;
    select coalesce(jsonb_agg(jsonb_build_object('name', coalesce(i.name, 'بند'), 'qty', l.qty, 'price', l.unit_price, 'rate', l.vat_rate,
      'amount', l.amount, 'vat', l.vat, 'exemptCode', i.vat_exempt_code, 'exemptReason', i.vat_exempt_reason) order by l.id), '[]') into lines
      from public.sales_invoice_lines l left join public.items i on i.id = l.item_id where l.invoice_id = p_doc;
    select coalesce(jsonb_agg(jsonb_build_object('no', a.no, 'uuid', a.id, 'issueDate', (a.created_at at time zone 'Asia/Riyadh')::date,
      'issueTime', to_char(a.created_at at time zone 'Asia/Riyadh', 'HH24:MI:SS'), 'amount', x.net, 'vat', x.vat, 'rate', x.rate) order by x.created_at), '[]') into pre
      from public.prepay_applications x join public.sales_invoices a on a.id = x.prepay_id where x.invoice_id = p_doc;
  end if;
  select * into p from public.parties where id = p.id;
  -- flags: the customer's, then the invoice's own (a credit note follows its invoice)
  select (select string_agg(distinct ch, '' order by ch) from regexp_split_to_table(coalesce(p.zatca_flags, '') || coalesce(s.zatca_flags, ''), '') ch where ch <> '')
    into fl from public.sales_invoices s where s.id = src;
  if fl is null then fl := nullif(coalesce(p.zatca_flags, ''), ''); end if;
  idate := (t at time zone 'Asia/Riyadh')::date;
  return jsonb_build_object('kind', z.kind, 'type', z.inv_type, 'no', no, 'uuid', z.doc_id, 'icv', z.icv,
    'issueDate', idate, 'issueTime', to_char(t at time zone 'Asia/Riyadh', 'HH24:MI:SS'),
    'supplyDate', case when z.kind <> 'credit' and d is distinct from idate then d end, 'refNo', ref, 'reason', rsn,
    'flags', fl, 'prepaid', case when jsonb_array_length(pre) > 0 then pre end,
    'seller', jsonb_build_object('name', c.name, 'vat', c.vat_no, 'cr', coalesce((select nullif(b.cr_sub, '') from public.branches b where b.id = z.unit), c.cr_no), 'street', c.street, 'building', c.bld_no, 'district', c.district,
      'city', c.city, 'postal', c.postal_code, 'addNo', c.add_no),
    'buyer', case when z.inv_type = 'standard' or nullif(trim(p.vat_no), '') is not null then jsonb_strip_nulls(jsonb_build_object('name', p.name, 'vat', nullif(trim(p.vat_no), ''),
      'cr', p.cr_no, 'street', p.street, 'building', p.bld_no, 'district', p.district, 'city', p.city, 'postal', p.postal_code, 'addNo', p.add_no,
      'country', case when upper(btrim(coalesce(p.country, ''))) ~ '^[A-Z]{2}$' and upper(btrim(p.country)) <> 'SA' then upper(btrim(p.country)) end))
      || jsonb_build_object('name', p.name) end,
    'lines', lines);
end $$;

-- ---------------------------------------------------------------- 8. Fatoora certificate expiry (read from the certificate itself)
-- the validity is the first two times of the X.509 certificate (UTCTime or GeneralizedTime); the second is notAfter
create or replace function public.zatca_cert_expiry(p_cert text) returns timestamptz
language plpgsql immutable as $$
declare b bytea; i int; n int := 0; tag int; len int; t text;
begin
  if coalesce(btrim(p_cert), '') = '' then return null; end if;
  begin b := decode(regexp_replace(p_cert, '\s', '', 'g'), 'base64'); exception when others then return null; end;
  for i in 0 .. least(length(b), 600) - 16 loop
    tag := get_byte(b, i); len := get_byte(b, i + 1);
    if (tag = 23 and len = 13) or (tag = 24 and len = 15) then
      t := convert_from(substring(b from i + 3 for len), 'SQL_ASCII');
      if t ~ '^[0-9]{12,14}Z$' then
        n := n + 1;
        if n = 2 then
          if tag = 23 then t := (case when left(t, 2)::int >= 50 then '19' else '20' end) || t; end if;
          return to_timestamp(left(t, 14), 'YYYYMMDDHH24MISS')::timestamp at time zone 'UTC';
        end if;
      end if;
    end if;
  end loop;
  return null;
end $$;

create or replace function public.zatca_certs(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.fin_can(p_company, 'sales') or public.fin_can(p_company, 'vat') or public.has_role(p_company, array['owner','admin'])) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(x order by x->>'expires') from (
    select jsonb_build_object('unit', null, 'name', c.name, 'env', s.env, 'enabled', s.enabled, 'onboarded_at', s.onboarded_at, 'expires', public.zatca_cert_expiry(s.csid_cert),
      'days', (public.zatca_cert_expiry(s.csid_cert) at time zone 'Asia/Riyadh')::date - public.riyadh_today()) x
      from public.zatca_settings s join public.companies c on c.id = s.company_id where s.company_id = p_company and s.csid_cert is not null
    union all
    select jsonb_build_object('unit', u.branch_id, 'name', b.name, 'env', u.env, 'enabled', u.enabled, 'onboarded_at', u.onboarded_at, 'expires', public.zatca_cert_expiry(u.csid_cert),
      'days', (public.zatca_cert_expiry(u.csid_cert) at time zone 'Asia/Riyadh')::date - public.riyadh_today())
      from public.zatca_units u join public.branches b on b.id = u.branch_id where u.company_id = p_company and u.csid_cert is not null and public.branch_ok(p_company, u.branch_id)) t(x)), '[]');
end $$;

-- ---------------------------------------------------------------- 10. mixed ownership: zakat on the Saudi/GCC share, income tax on the foreign share
-- pure: p {zakat (on the whole base, zakat_calc), saudi_pct, profit_tax (the year's taxable profit, adjusted), tax_rate,
--          temp_diff (taxable temporary differences at year end, + = deferred liability), deferred_prior (deferred balance brought forward, + = liability)}
-- Income Tax Law Art. 2 (foreign share) and Art. 7 (20% rate) — to verify; IAS 12 for the deferred tax.
create or replace function public.zakat_mixed_calc(p jsonb) returns jsonb
language plpgsql immutable as $$
declare sp numeric := least(greatest(coalesce((p->>'saudi_pct')::numeric, 100), 0), 100); fp numeric; z numeric := coalesce((p->>'zakat')::numeric, 0);
  pr numeric := coalesce((p->>'profit_tax')::numeric, 0); r numeric := coalesce((p->>'tax_rate')::numeric, 20); td numeric := coalesce((p->>'temp_diff')::numeric, 0);
  dp numeric := coalesce((p->>'deferred_prior')::numeric, 0); base numeric; it numeric; dc numeric;
begin
  if r < 0 or r > 100 then raise exception 'نسبة ضريبة الدخل غير صحيحة'; end if;
  fp := 100 - sp;
  base := round(pr * fp / 100, 2);
  it := case when base > 0 then round(base * r / 100, 2) else 0 end;
  dc := round(td * fp / 100 * r / 100, 2);
  return jsonb_build_object('saudi_pct', sp, 'foreign_pct', fp, 'zakat', round(z * sp / 100, 2), 'tax_base', base, 'income_tax', it,
    'deferred_close', dc, 'deferred_move', round(dc - dp, 2), 'total', round(z * sp / 100, 2) + it);
end $$;

create or replace function public.income_tax_post(p_company uuid, p_date date, p_current numeric, p_deferred numeric, p_memo text) returns uuid
language plpgsql security definer set search_path = public as $$
declare cur numeric := round(coalesce(p_current, 0), 2); dm numeric := round(coalesce(p_deferred, 0), 2); l jsonb := '[]';
begin
  perform public.require_fin(p_company, 'jepost');
  perform public.need_all_branches(p_company);
  if cur < 0 then raise exception 'الضريبة الجارية لا تكون سالبة'; end if;
  if cur = 0 and dm = 0 then raise exception 'لا مبلغ للترحيل'; end if;
  perform public.ensure_tax_accounts(p_company);
  if cur > 0 then l := l || jsonb_build_array(jsonb_build_object('a', '5966', 'd', cur), jsonb_build_object('a', '2355', 'c', cur)); end if;
  if dm > 0 then l := l || jsonb_build_array(jsonb_build_object('a', '5966', 'd', dm), jsonb_build_object('a', '2365', 'c', dm)); end if;
  if dm < 0 then l := l || jsonb_build_array(jsonb_build_object('a', '1830', 'd', -dm), jsonb_build_object('a', '5966', 'c', -dm)); end if;
  return public.post_journal(p_company, coalesce(p_date, public.riyadh_today()), coalesce(nullif(btrim(p_memo), ''), 'ضريبة الدخل على حصة الشريك الأجنبي'), 'tax', null, l);
end $$;

-- ---------------------------------------------------------------- 11. zakat return schedules, filing, assessment, certificate
create table if not exists public.zakat_returns (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  year_end date not null,
  period_from date not null,
  schedules jsonb not null default '{}',
  inputs jsonb not null default '{}',
  result jsonb not null default '{}',
  mixed jsonb,
  status text not null default 'draft' check (status in ('draft','filed','assessed','objected','final')),
  filed_on date, filed_ref text check (filed_ref is null or length(filed_ref) <= 80),
  cert_no text check (cert_no is null or length(cert_no) <= 80), cert_expiry date,
  note text check (note is null or length(note) <= 1000),
  updated_by uuid default auth.uid(),
  updated_at timestamptz not null default now(),
  unique (company_id, year_end)
);
alter table public.zakat_returns enable row level security;
drop policy if exists zakat_returns_read on public.zakat_returns;
create policy zakat_returns_read on public.zakat_returns for select using (company_id in (select public.perm_cos('reports')));
revoke all on public.zakat_returns from anon, authenticated;
grant select on public.zakat_returns to authenticated;

-- pure: the schedules into zakat_calc's inputs. s {provisions: [{name, opening, additions, used}], dep: [{name, book, zakat}],
-- investments: [{name, amount, deduct}], other: [{name, amount}]}; i = zakat_calc inputs (equity, liabilities, deducted, assets, profit_book, days).
-- Adjusted profit = book profit + provisions charged in the year − provisions used + (book − zakat depreciation) + other adjustments;
-- deducted assets + investments that are deducted (Art. 26). The treatment of each provision: to verify per the Implementing Regulation.
create or replace function public.zakat_sched_apply(s jsonb, i jsonb) returns jsonb
language plpgsql immutable as $$
declare prov numeric; dep numeric; inv numeric; oth numeric; pb numeric := coalesce((i->>'profit_book')::numeric, 0);
begin
  select coalesce(sum(coalesce((x->>'additions')::numeric, 0) - coalesce((x->>'used')::numeric, 0)), 0) into prov from jsonb_array_elements(coalesce(s->'provisions', '[]')) x;
  select coalesce(sum(coalesce((x->>'book')::numeric, 0) - coalesce((x->>'zakat')::numeric, 0)), 0) into dep from jsonb_array_elements(coalesce(s->'dep', '[]')) x;
  select coalesce(sum(coalesce((x->>'amount')::numeric, 0)) filter (where coalesce((x->>'deduct')::boolean, true)), 0) into inv from jsonb_array_elements(coalesce(s->'investments', '[]')) x;
  select coalesce(sum(coalesce((x->>'amount')::numeric, 0)), 0) into oth from jsonb_array_elements(coalesce(s->'other', '[]')) x;
  return i || jsonb_build_object('profit_adj', round(pb + prov + dep + oth, 2), 'deducted', round(coalesce((i->>'deducted')::numeric, 0) + inv, 2),
    'adj_provisions', round(prov, 2), 'adj_dep', round(dep, 2), 'adj_other', round(oth, 2), 'inv_deducted', round(inv, 2));
end $$;

-- p {year_end, from, schedules, inputs (zakat_calc inputs as read from the books or edited), mixed: {profit_tax, temp_diff, deferred_prior}, note}
create or replace function public.zakat_return_save(p_company uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare ye date := (p->>'year_end')::date; i jsonb; r jsonb; m jsonb := null; c public.companies; id_ uuid;
begin
  perform public.require_fin(p_company, 'reports');
  perform public.need_all_branches(p_company);
  if not public.has_role(p_company, array['owner','admin','finance','accountant']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if ye is null or nullif(p->>'from', '') is null or (p->>'from')::date > ye then raise exception 'حدّد السنة المالية'; end if;
  if exists(select 1 from public.zakat_returns where company_id = p_company and year_end = ye and status <> 'draft') then raise exception 'الإقرار مقدَّم ولا تتغير أرقامه'; end if;
  select * into c from public.companies where id = p_company;
  i := public.zakat_sched_apply(coalesce(p->'schedules', '{}'), coalesce(p->'inputs', '{}'));
  r := public.zakat_calc(i);
  if c.saudi_share_pct < 100 then
    m := public.zakat_mixed_calc(jsonb_build_object('zakat', r->'zakat', 'saudi_pct', c.saudi_share_pct, 'tax_rate', c.income_tax_rate,
      'profit_tax', coalesce(p->'mixed'->'profit_tax', i->'profit_adj'), 'temp_diff', p->'mixed'->'temp_diff', 'deferred_prior', p->'mixed'->'deferred_prior'));
  end if;
  insert into public.zakat_returns(company_id, year_end, period_from, schedules, inputs, result, mixed, note, updated_by, updated_at)
  values (p_company, ye, (p->>'from')::date, coalesce(p->'schedules', '{}'), i, r, m, nullif(btrim(p->>'note'), ''), (select auth.uid()), now())
  on conflict (company_id, year_end) do update set period_from = excluded.period_from, schedules = excluded.schedules, inputs = excluded.inputs, result = excluded.result,
    mixed = excluded.mixed, note = excluded.note, updated_by = excluded.updated_by, updated_at = now()
  returning id into id_;
  return jsonb_build_object('id', id_, 'inputs', i, 'result', r, 'mixed', m);
end $$;

-- p {status, filed_on, filed_ref, cert_no, cert_expiry, note}
create or replace function public.zakat_return_status(p_company uuid, p_id uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare st text := coalesce(nullif(p->>'status', ''), 'filed');
begin
  perform public.require_fin(p_company, 'reports');
  if not public.has_role(p_company, array['owner','admin','finance','accountant']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if st not in ('draft','filed','assessed','objected','final') then raise exception 'الحالة غير معروفة'; end if;
  if st = 'draft' and not public.has_role(p_company, array['owner','admin']) then raise exception 'إعادة الإقرار مسودة للمالك أو مدير النظام' using errcode = '42501'; end if;
  update public.zakat_returns set status = st, filed_on = coalesce(nullif(p->>'filed_on', '')::date, filed_on, case when st <> 'draft' then public.riyadh_today() end),
    filed_ref = coalesce(nullif(btrim(p->>'filed_ref'), ''), filed_ref), cert_no = coalesce(nullif(btrim(p->>'cert_no'), ''), cert_no),
    cert_expiry = coalesce(nullif(p->>'cert_expiry', '')::date, cert_expiry), note = coalesce(nullif(btrim(p->>'note'), ''), note), updated_by = (select auth.uid()), updated_at = now()
   where id = p_id and company_id = p_company;
  if not found then raise exception 'الإقرار غير موجود'; end if;
end $$;

-- ---------------------------------------------------------------- 12. transfer pricing: controlled transactions disclosure
-- Transfer Pricing Bylaws (ZATCA): a disclosure form with the return when controlled transactions exceed a threshold, master and
-- local files above a higher one. Defaults 6 and 48 million riyals are settings (to verify against the current Bylaws).
create table if not exists public.tp_transactions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  year int not null check (year between 2000 and 2100),
  party_id uuid not null references public.parties(id) on delete cascade,
  kind text not null check (kind in ('loan','service','royalty','guarantee','asset','cost_share','other')),
  amount numeric(16,2) not null check (amount >= 0),
  method text check (method is null or method in ('CUP','RPM','CPM','TNMM','PSM','other')),
  note text check (note is null or length(note) <= 300),
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists tp_co_year on public.tp_transactions(company_id, year);
alter table public.tp_transactions enable row level security;
drop policy if exists tp_read on public.tp_transactions;
create policy tp_read on public.tp_transactions for select using (company_id in (select public.perm_cos('reports')) or company_id in (select public.perm_cos('vat')));
revoke all on public.tp_transactions from anon, authenticated;
grant select on public.tp_transactions to authenticated;

create or replace function public.tp_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare i uuid;
begin
  if not (public.fin_can(p_company, 'vat') or public.fin_can(p_company, 'jepost')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.parties where id = nullif(p->>'party', '')::uuid and company_id = p_company and related_party) then raise exception 'اختر طرفا ذا علاقة (من سجل الأطراف ذات العلاقة)'; end if;
  insert into public.tp_transactions(company_id, year, party_id, kind, amount, method, note)
  values (p_company, (p->>'year')::int, (p->>'party')::uuid, p->>'kind', round((p->>'amount')::numeric, 2), nullif(p->>'method', ''), nullif(btrim(p->>'note'), '')) returning id into i;
  return i;
end $$;
create or replace function public.tp_delete(p_company uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not (public.fin_can(p_company, 'vat') or public.fin_can(p_company, 'jepost')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  delete from public.tp_transactions where id = p_id and company_id = p_company;
end $$;

create or replace function public.tp_disclosure(p_company uuid, p_year int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare f date := make_date(p_year, 1, 1); t date := make_date(p_year, 12, 31); c public.companies; rows_ jsonb; tot numeric;
begin
  if not (public.fin_can(p_company, 'reports') or public.fin_can(p_company, 'vat')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.need_all_branches(p_company);
  select * into c from public.companies where id = p_company;
  if c.fy_end_month is not null and c.fy_end_month <> 12 then
    t := (make_date(p_year, c.fy_end_month, 1) + interval '1 month - 1 day')::date; f := (t - interval '1 year' + interval '1 day')::date;
  end if;
  select coalesce(jsonb_agg(x order by x->>'name'), '[]') into rows_ from (
    select jsonb_build_object('party_id', p.id, 'name', p.name, 'relation', p.related_relation, 'country', p.country,
      'sales', coalesce((select sum(s.subtotal) from public.sales_invoices s where s.company_id = p_company and s.party_id = p.id and s.status = 'posted' and s.date between f and t), 0),
      'purchases', coalesce((select sum(b.subtotal) from public.purchase_bills b where b.company_id = p_company and b.party_id = p.id and b.status = 'posted' and b.date between f and t), 0),
      'other', coalesce((select jsonb_object_agg(k.kind, k.s) from (select x.kind, sum(x.amount) s from public.tp_transactions x where x.company_id = p_company and x.party_id = p.id and x.year = p_year group by x.kind) k), '{}'),
      'other_total', coalesce((select sum(x.amount) from public.tp_transactions x where x.company_id = p_company and x.party_id = p.id and x.year = p_year), 0)) x
      from public.parties p where p.company_id = p_company and p.related_party) q;
  select coalesce(sum((x->>'sales')::numeric + (x->>'purchases')::numeric + (x->>'other_total')::numeric), 0) into tot from jsonb_array_elements(rows_) x;
  return jsonb_build_object('year', p_year, 'from', f, 'to', t, 'rows', rows_, 'total', tot, 'disclosure_limit', c.tp_disclosure_limit, 'file_limit', c.tp_file_limit,
    'disclosure_required', tot > c.tp_disclosure_limit, 'files_required', tot > c.tp_file_limit);
end $$;

-- ---------------------------------------------------------------- 13. withholding tax: tax treaties, annual statement
alter table public.parties add column if not exists wht_treaty_rate numeric(5,2) check (wht_treaty_rate is null or wht_treaty_rate between 0 and 100);
alter table public.parties add column if not exists wht_treaty_country text check (wht_treaty_country is null or wht_treaty_country ~ '^[A-Z]{2}$');
alter table public.parties add column if not exists wht_cert_no text check (wht_cert_no is null or length(wht_cert_no) <= 60);
alter table public.parties add column if not exists wht_cert_expiry date;
alter table public.wht_records add column if not exists treaty boolean not null default false;

-- p {country, rate, cert_no, cert_expiry}; an empty rate removes the treaty
create or replace function public.party_wht_set(p_company uuid, p_party uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare r numeric := nullif(p->>'rate', '')::numeric;
begin
  if not (public.fin_can(p_company, 'purch') or public.fin_can(p_company, 'vat')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r is not null and (nullif(btrim(p->>'cert_no'), '') is null or nullif(p->>'cert_expiry', '') is null) then
    raise exception 'النسبة المخفضة تحتاج شهادة الإقامة الضريبية برقمها وتاريخ انتهائها'; end if;
  if r is not null and upper(coalesce(p->>'country', '')) !~ '^[A-Z]{2}$' then raise exception 'رمز الدولة حرفان (مثل AE)'; end if;
  update public.parties set wht_treaty_rate = r, wht_treaty_country = case when r is null then null else upper(p->>'country') end,
    wht_cert_no = case when r is null then null else btrim(p->>'cert_no') end, wht_cert_expiry = case when r is null then null else (p->>'cert_expiry')::date end
   where id = p_party and company_id = p_company and kind = 'supplier';
  if not found then raise exception 'المورد غير موجود'; end if;
end $$;

-- 0155 wht_pay + the treaty rate when the supplier's tax residency certificate is valid on the payment date
create or replace function public.wht_pay(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare b public.purchase_bills; tp text := p_doc->>'type'; r numeric := public.wht_rate(p_doc->>'type'); g numeric := round((p_doc->>'gross')::numeric, 2);
  d date := coalesce(nullif(p_doc->>'date', '')::date, current_date); acc text := coalesce(p_doc->>'account', '1120'); tax numeric; net numeric; pid uuid; tid uuid; no text; wid uuid;
  pt public.parties; tre boolean := false;
begin
  perform public.require_fin(p_company, 'purch');
  perform public.ensure_fin3_accounts(p_company);
  if r is null then raise exception 'اختر نوع الدفعة'; end if;
  select * into b from public.purchase_bills where id = (p_doc->>'bill')::uuid and company_id = p_company and status = 'posted';
  if not found then raise exception 'فاتورة الشراء غير موجودة أو ملغاة'; end if;
  if coalesce(g, 0) <= 0 then raise exception 'أدخل المبلغ'; end if;
  if g > b.total - public.paid_on(b.id) + 0.001 then raise exception 'المبلغ أكبر من المتبقي (%)', b.total - public.paid_on(b.id); end if;
  select * into pt from public.parties where id = b.party_id;
  if pt.wht_treaty_rate is not null and pt.wht_cert_expiry >= d and pt.wht_treaty_rate < r then r := pt.wht_treaty_rate; tre := true; end if;
  tax := round(g * r / 100, 2); net := g - tax;
  pid := public.record_payment(p_company, jsonb_build_object('direction', 'out', 'party', b.party_id, 'bill', b.id, 'amount', net, 'date', d, 'account', acc,
           'note', 'بعد ضريبة الاستقطاع ' || r || '%' || case when tre then ' (اتفاقية منع الازدواج)' else '' end));
  if tax > 0 then
    no := public.next_doc_no(p_company, 'PV');
    insert into public.payments(company_id, no, direction, party_id, bill_id, date, amount, account_code, note)
    values (p_company, no, 'out', b.party_id, b.id, d, tax, '2360', 'ضريبة استقطاع ' || r || '% محجوزة لهيئة الزكاة والضريبة والجمارك') returning id into tid;
    perform public.post_journal(p_company, d, 'ضريبة استقطاع ' || no, 'wht', tid,
      jsonb_build_array(jsonb_build_object('a', '2100', 'd', tax), jsonb_build_object('a', '2360', 'c', tax)));
  end if;
  insert into public.wht_records(company_id, party_id, bill_id, payment_id, tax_payment_id, date, wht_type, rate, gross, tax, treaty)
  values (p_company, b.party_id, b.id, pid, tid, d, tp, r, g, tax, tre) returning id into wid;
  if nullif(p_doc->>'remember', '') is not null and (p_doc->>'remember')::boolean then update public.parties set wht_type = tp where id = b.party_id; end if;
  return wid;
end $$;

-- the year's statement per beneficiary (for the annual return and the beneficiaries' certificates; the form itself: to verify with ZATCA)
create or replace function public.wht_annual(p_company uuid, p_year int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.fin_can(p_company, 'purch') or public.fin_can(p_company, 'je') or public.fin_can(p_company, 'vat')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('party_id', p.id, 'party', p.name, 'country', p.country, 'treaty_country', p.wht_treaty_country, 'cert_no', p.wht_cert_no,
      'gross', x.gross, 'tax', x.tax, 'remitted', x.remitted, 'n', x.n, 'by_type', x.by_type) order by p.name)
    from (select w.party_id, sum(w.gross) gross, sum(w.tax) tax, sum(w.rem) remitted, sum(w.n) n, jsonb_object_agg(w.wht_type || ':' || w.rate, w.tax) by_type
            from (select party_id, wht_type, rate, sum(gross) gross, sum(tax) tax, coalesce(sum(tax) filter (where remitted_at is not null), 0) rem, count(*) n
                    from public.wht_records where company_id = p_company and extract(year from date) = p_year group by party_id, wht_type, rate) w group by w.party_id) x
    join public.parties p on p.id = x.party_id), '[]');
end $$;

-- ---------------------------------------------------------------- 14. tax assessments and objections
-- the objection period is a setting (default 60 days from the notice: Tax Procedures / Zakat regulation — to verify)
create table if not exists public.tax_assessments (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  tax text not null check (tax in ('vat','zakat','income','wht','rett','excise')),
  period_label text not null check (length(btrim(period_label)) between 2 and 60),
  notice_date date not null,
  notice_ref text check (notice_ref is null or length(notice_ref) <= 80),
  amount numeric(16,2) not null default 0 check (amount >= 0),
  penalties numeric(16,2) not null default 0 check (penalties >= 0),
  deadline date not null,
  status text not null default 'received' check (status in ('received','objected','committee','appeal','accepted','closed')),
  objection_date date,
  committee text check (committee is null or length(committee) <= 120),
  decision text check (decision is null or length(decision) <= 1000),
  legal_case_id uuid references public.legal_cases(id) on delete set null,
  note text check (note is null or length(note) <= 1000),
  entry_id uuid references public.journal_entries(id) on delete set null,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (company_id, no)
);
alter table public.tax_assessments enable row level security;
drop policy if exists tax_assess_read on public.tax_assessments;
create policy tax_assess_read on public.tax_assessments for select using (company_id in (select public.perm_cos('vat')) or company_id in (select public.perm_cos('reports')));
revoke all on public.tax_assessments from anon, authenticated;
grant select on public.tax_assessments to authenticated;

-- p {id?, tax, period_label, notice_date, notice_ref, amount, penalties, deadline?, status, objection_date, committee, decision, legal_case, note}
create or replace function public.tax_assess_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare i uuid := nullif(p->>'id', '')::uuid; nd date := (p->>'notice_date')::date; dl date; o public.tax_assessments; lc uuid := nullif(p->>'legal_case', '')::uuid;
begin
  if not public.fin_can(p_company, 'vat') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if nd is null then raise exception 'أدخل تاريخ الإشعار'; end if;
  if lc is not null and not exists(select 1 from public.legal_cases where id = lc and company_id = p_company) then raise exception 'القضية غير موجودة'; end if;
  dl := coalesce(nullif(p->>'deadline', '')::date, nd + (select objection_days from public.companies where id = p_company));
  if i is null then
    insert into public.tax_assessments(company_id, no, tax, period_label, notice_date, notice_ref, amount, penalties, deadline, status, objection_date, committee, decision, legal_case_id, note)
    values (p_company, public.next_doc_no(p_company, 'TA'), p->>'tax', btrim(p->>'period_label'), nd, nullif(btrim(p->>'notice_ref'), ''), round(coalesce((p->>'amount')::numeric, 0), 2),
      round(coalesce((p->>'penalties')::numeric, 0), 2), dl, coalesce(nullif(p->>'status', ''), 'received'), nullif(p->>'objection_date', '')::date, nullif(btrim(p->>'committee'), ''),
      nullif(btrim(p->>'decision'), ''), lc, nullif(btrim(p->>'note'), '')) returning id into i;
  else
    select * into o from public.tax_assessments where id = i and company_id = p_company for update;
    if not found then raise exception 'الربط غير موجود'; end if;
    if o.entry_id is not null and (round(coalesce((p->>'amount')::numeric, 0), 2) <> o.amount or round(coalesce((p->>'penalties')::numeric, 0), 2) <> o.penalties or p->>'tax' <> o.tax) then
      raise exception 'رُحّل قيد الربط: لا تتغير مبالغه'; end if;
    update public.tax_assessments set tax = p->>'tax', period_label = btrim(p->>'period_label'), notice_date = nd, notice_ref = nullif(btrim(p->>'notice_ref'), ''),
      amount = round(coalesce((p->>'amount')::numeric, 0), 2), penalties = round(coalesce((p->>'penalties')::numeric, 0), 2), deadline = dl,
      status = coalesce(nullif(p->>'status', ''), status), objection_date = nullif(p->>'objection_date', '')::date, committee = nullif(btrim(p->>'committee'), ''),
      decision = nullif(btrim(p->>'decision'), ''), legal_case_id = lc, note = nullif(btrim(p->>'note'), ''), updated_at = now()
     where id = i and company_id = p_company;
  end if;
  return i;
end $$;

-- an accepted (or final) assessment in the books: the difference and the penalties as expenses, the tax payable credited
create or replace function public.tax_assess_post(p_company uuid, p_id uuid, p_date date) returns uuid
language plpgsql security definer set search_path = public as $$
declare a public.tax_assessments; ex text; py text; jid uuid; l jsonb := '[]';
begin
  perform public.require_fin(p_company, 'jepost');
  perform public.need_all_branches(p_company);
  select * into a from public.tax_assessments where id = p_id and company_id = p_company for update;
  if not found then raise exception 'الربط غير موجود'; end if;
  if a.entry_id is not null then raise exception 'رُحّل الربط مسبقا'; end if;
  if a.status not in ('accepted','closed') then raise exception 'يُرحَّل الربط بعد قبوله أو صدور القرار النهائي'; end if;
  if a.amount + a.penalties <= 0 then raise exception 'لا مبلغ للترحيل'; end if;
  perform public.ensure_tax_accounts(p_company); perform public.fin2_accounts(p_company); perform public.ensure_fin3_accounts(p_company);
  ex := case a.tax when 'zakat' then '5960' when 'income' then '5966' else '5977' end;
  py := case a.tax when 'zakat' then '2350' when 'income' then '2355' when 'vat' then '2200' when 'wht' then '2360' when 'rett' then '2357' else '2358' end;
  if a.amount > 0 then l := l || jsonb_build_array(jsonb_build_object('a', ex, 'd', a.amount)); end if;
  if a.penalties > 0 then l := l || jsonb_build_array(jsonb_build_object('a', '5977', 'd', a.penalties)); end if;
  l := l || jsonb_build_array(jsonb_build_object('a', py, 'c', a.amount + a.penalties));
  jid := public.post_journal(p_company, coalesce(p_date, public.riyadh_today()), 'ربط ' || a.no || ' — ' || a.period_label, 'tax', a.id, l);
  update public.tax_assessments set entry_id = jid, updated_at = now() where id = p_id and company_id = p_company;
  return jid;
end $$;

-- ---------------------------------------------------------------- 15. real estate transaction tax
-- the sale of land or a building bears RETT instead of VAT (Real Estate Transaction Tax Implementing Regulations; rate a
-- setting, default 5%; exemptions entered with their reason — to verify per case)
create table if not exists public.rett_records (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  date date not null,
  asset_id uuid references public.fixed_assets(id) on delete set null,
  property text not null check (length(btrim(property)) between 2 and 200),
  deed_no text check (deed_no is null or length(deed_no) <= 60),
  buyer text check (buyer is null or length(buyer) <= 200),
  value numeric(16,2) not null check (value > 0),
  rate numeric(5,2) not null,
  tax numeric(16,2) not null,
  exempt_reason text check (exempt_reason is null or length(exempt_reason) <= 300),
  entry_id uuid references public.journal_entries(id) on delete set null,
  paid_on date,
  pay_entry uuid references public.journal_entries(id) on delete set null,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
alter table public.rett_records enable row level security;
drop policy if exists rett_read on public.rett_records;
create policy rett_read on public.rett_records for select using (company_id in (select public.perm_cos('vat')) or company_id in (select public.perm_cos('je')));
revoke all on public.rett_records from anon, authenticated;
grant select on public.rett_records to authenticated;

create or replace function public.rett_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare id_ uuid := gen_random_uuid(); v numeric := round((p->>'value')::numeric, 2); r numeric; tx numeric; ex text := nullif(btrim(p->>'exempt_reason'), ''); jid uuid;
  d date := coalesce(nullif(p->>'date', '')::date, public.riyadh_today()); fa uuid := nullif(p->>'asset', '')::uuid;
begin
  if not (public.fin_can(p_company, 'vat') or public.fin_can(p_company, 'jepost')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.need_all_branches(p_company);
  if coalesce(v, 0) <= 0 then raise exception 'أدخل قيمة التصرف'; end if;
  if length(btrim(coalesce(p->>'property', ''))) < 2 then raise exception 'اكتب وصف العقار'; end if;
  if fa is not null and not exists(select 1 from public.fixed_assets where id = fa and company_id = p_company) then raise exception 'الأصل غير موجود'; end if;
  if d > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  r := coalesce(nullif(p->>'rate', '')::numeric, (select rett_rate from public.companies where id = p_company));
  if r < 0 or r > 100 then raise exception 'النسبة غير صحيحة'; end if;
  tx := case when ex is not null then 0 else round(v * r / 100, 2) end;
  if tx > 0 then
    perform public.ensure_tax_accounts(p_company);
    jid := public.post_journal(p_company, d, 'ضريبة التصرفات العقارية — ' || btrim(p->>'property'), 'tax', id_,
      jsonb_build_array(jsonb_build_object('a', '5969', 'd', tx), jsonb_build_object('a', '2357', 'c', tx)));
  end if;
  insert into public.rett_records(id, company_id, no, date, asset_id, property, deed_no, buyer, value, rate, tax, exempt_reason, entry_id)
  values (id_, p_company, public.next_doc_no(p_company, 'RT'), d, fa, btrim(p->>'property'), nullif(btrim(p->>'deed_no'), ''), nullif(btrim(p->>'buyer'), ''), v, r, tx, ex, jid);
  return id_;
end $$;

create or replace function public.rett_pay(p_company uuid, p_id uuid, p_account text, p_date date) returns uuid
language plpgsql security definer set search_path = public as $$
declare x public.rett_records; d date := coalesce(p_date, public.riyadh_today()); jid uuid;
begin
  if not (public.fin_can(p_company, 'vat') or public.fin_can(p_company, 'jepost')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.need_all_branches(p_company);
  select * into x from public.rett_records where id = p_id and company_id = p_company for update;
  if not found then raise exception 'السجل غير موجود'; end if;
  if x.paid_on is not null or x.tax = 0 then raise exception 'لا مبلغ مستحق'; end if;
  if p_account not in (select code from public.accounts where company_id = p_company and parent_code = '1100' and not is_header) then raise exception 'اختر الصندوق أو البنك'; end if;
  perform pg_advisory_xact_lock(hashtext('cash:' || p_company::text || ':' || p_account));
  if x.tax > public.account_balance(p_company, p_account, d) then raise exception 'الرصيد المتاح %', public.account_balance(p_company, p_account, d); end if;
  jid := public.post_journal(p_company, d, 'سداد ضريبة التصرفات العقارية ' || x.no, 'tax', null,
    jsonb_build_array(jsonb_build_object('a', '2357', 'd', x.tax), jsonb_build_object('a', p_account, 'c', x.tax)));
  update public.rett_records set paid_on = d, pay_entry = jid where id = p_id and company_id = p_company;
  return jid;
end $$;

create or replace function public.rett_delete(p_company uuid, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare x public.rett_records;
begin
  if not (public.fin_can(p_company, 'vat') or public.fin_can(p_company, 'jepost')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into x from public.rett_records where id = p_id and company_id = p_company for update;
  if not found then raise exception 'السجل غير موجود'; end if;
  if x.paid_on is not null then raise exception 'سُددت الضريبة: لا يُحذف السجل'; end if;
  perform public.reverse_source(p_company, p_id, public.riyadh_today(), 'حذف ضريبة التصرفات العقارية ' || x.no);
  delete from public.rett_records where id = p_id and company_id = p_company;
end $$;

-- ---------------------------------------------------------------- 16. excise tax (off unless the company turns it on)
-- per item: the category, the rate and the reference price per unit are the company's figures (Excise Tax Law and its
-- Implementing Regulations: to verify); quantities released = sold in the period less returned
create table if not exists public.excise_items (
  item_id uuid primary key references public.items(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  category text not null check (category in ('tobacco','energy','soft','sweetened','ecig','other')),
  rate numeric(6,2) not null check (rate between 0 and 300),
  ref_price numeric(14,4) not null check (ref_price >= 0),
  updated_at timestamptz not null default now()
);
create index if not exists excise_items_co on public.excise_items(company_id);
alter table public.excise_items enable row level security;
drop policy if exists excise_items_read on public.excise_items;
create policy excise_items_read on public.excise_items for select using (company_id in (select public.perm_cos('vat')));
revoke all on public.excise_items from anon, authenticated;
grant select on public.excise_items to authenticated;

create table if not exists public.excise_runs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  period_from date not null, period_to date not null,
  total numeric(16,2) not null,
  calc jsonb not null,
  entry_id uuid references public.journal_entries(id) on delete set null,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  unique (company_id, period_from, period_to)
);
alter table public.excise_runs enable row level security;
drop policy if exists excise_runs_read on public.excise_runs;
create policy excise_runs_read on public.excise_runs for select using (company_id in (select public.perm_cos('vat')));
revoke all on public.excise_runs from anon, authenticated;
grant select on public.excise_runs to authenticated;

create or replace function public.excise_item_set(p_company uuid, p_item uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'vat');
  if not exists(select 1 from public.items where id = p_item and company_id = p_company) then raise exception 'الصنف غير موجود'; end if;
  if nullif(p->>'category', '') is null then delete from public.excise_items where item_id = p_item and company_id = p_company; return; end if;
  insert into public.excise_items(item_id, company_id, category, rate, ref_price) values (p_item, p_company, p->>'category', (p->>'rate')::numeric, (p->>'ref_price')::numeric)
  on conflict (item_id) do update set category = excluded.category, rate = excluded.rate, ref_price = excluded.ref_price, updated_at = now();
end $$;

create or replace function public.excise_return(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare rows_ jsonb;
begin
  perform public.require_fin(p_company, 'vat');
  perform public.need_all_branches(p_company);
  select coalesce(jsonb_agg(jsonb_build_object('item_id', x.item_id, 'code', it.code, 'name', it.name, 'category', x.category, 'rate', x.rate, 'ref_price', x.ref_price,
      'qty', q.qty, 'due', round(q.qty * x.ref_price * x.rate / 100, 2)) order by it.code), '[]') into rows_
    from public.excise_items x join public.items it on it.id = x.item_id
    cross join lateral (select coalesce((select sum(l.qty) from public.sales_invoice_lines l join public.sales_invoices i on i.id = l.invoice_id
                                          where l.item_id = x.item_id and i.company_id = p_company and i.status = 'posted' and i.date between p_from and p_to), 0)
                             - coalesce((select sum(l.qty) from public.credit_note_lines l join public.credit_notes n on n.id = l.note_id
                                          where l.item_id = x.item_id and n.company_id = p_company and n.kind = 'sales' and n.date between p_from and p_to), 0) qty) q
   where x.company_id = p_company;
  return jsonb_build_object('rows', rows_, 'total', (select coalesce(sum((r->>'due')::numeric), 0) from jsonb_array_elements(rows_) r),
    'posted', (select jsonb_build_object('total', total, 'at', created_at) from public.excise_runs where company_id = p_company and period_from = p_from and period_to = p_to));
end $$;

create or replace function public.excise_post(p_company uuid, p_from date, p_to date) returns uuid
language plpgsql security definer set search_path = public as $$
declare r jsonb; t numeric; id_ uuid := gen_random_uuid(); jid uuid;
begin
  if not coalesce((select excise_on from public.companies where id = p_company), false) then raise exception 'الضريبة الانتقائية غير مفعلة في إعدادات الضرائب'; end if;
  r := public.excise_return(p_company, p_from, p_to); t := (r->>'total')::numeric;
  if r->'posted' is not null and r->'posted' <> 'null'::jsonb then raise exception 'رُحّلت هذه الفترة مسبقا'; end if;
  if t <= 0 then raise exception 'لا ضريبة مستحقة'; end if;
  perform public.ensure_tax_accounts(p_company);
  jid := public.post_journal(p_company, p_to, 'الضريبة الانتقائية ' || p_from || ' — ' || p_to, 'tax', id_,
    jsonb_build_array(jsonb_build_object('a', '5971', 'd', t), jsonb_build_object('a', '2358', 'c', t)));
  insert into public.excise_runs(id, company_id, period_from, period_to, total, calc, entry_id) values (id_, p_company, p_from, p_to, t, r, jid);
  return id_;
end $$;

-- ---------------------------------------------------------------- 17. VAT group (companies of one group registered as one VAT group)
alter table public.company_groups add column if not exists vat_group boolean not null default false;
alter table public.company_groups add column if not exists vat_rep uuid references public.companies(id) on delete set null;

create or replace function public.group_vat_set(p_group uuid, p_on boolean, p_rep uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.group_can(p_group) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_on and not exists(select 1 from public.companies where id = p_rep and group_id = p_group) then raise exception 'اختر العضو الممثل من شركات المجموعة'; end if;
  update public.company_groups set vat_group = coalesce(p_on, false), vat_rep = case when p_on then p_rep end where id = p_group;
end $$;

create or replace function public.group_vat_return(p_group uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare g public.company_groups; per jsonb := '[]'; c record; r jsonb; tot jsonb;
begin
  if not public.group_can(p_group) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into g from public.company_groups where id = p_group;
  for c in select id, name from public.companies where group_id = p_group order by name loop
    r := public.vat_return_core(c.id, p_from, p_to, null, true);
    per := per || jsonb_build_array(jsonb_build_object('company', c.id, 'name', c.name, 'return', r));
  end loop;
  select jsonb_agg(jsonb_build_object('box', b.box, 'amount', s.amount, 'adj', s.adj, 'vat', s.vat) order by b.o) into tot
    from unnest(array['s_std','s_citizen','s_zero','s_export','s_exempt','p_std','p_import','p_rc','p_zero','p_exempt']) with ordinality b(box, o)
    cross join lateral (select coalesce(sum((e->>'amount')::numeric), 0) amount, coalesce(sum((e->>'adj')::numeric), 0) adj, coalesce(sum((e->>'vat')::numeric), 0) vat
                          from jsonb_array_elements(per) x cross join jsonb_array_elements(x->'return'->'rows') e where e->>'box' = b.box) s;
  return jsonb_build_object('vat_group', g.vat_group, 'rep', g.vat_rep, 'companies', per, 'rows', tot,
    'net', (select coalesce(sum((x->'return'->>'net')::numeric), 0) from jsonb_array_elements(per) x),
    'due', (select coalesce(sum((x->'return'->>'due')::numeric), 0) from jsonb_array_elements(per) x),
    'corr', (select coalesce(sum((x->'return'->>'corr')::numeric), 0) from jsonb_array_elements(per) x),
    'rc_output', (select coalesce(sum((x->'return'->>'rc_output')::numeric), 0) from jsonb_array_elements(per) x));
end $$;

-- ---------------------------------------------------------------- alerts for the bell and the tax centre
create or replace function public.tax_alerts(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare out jsonb := '[]'; td date := public.riyadh_today();
begin
  if not (public.fin_can(p_company, 'vat') or public.fin_can(p_company, 'reports')) then return '[]'; end if;
  select out || coalesce(jsonb_agg(jsonb_build_object('kind', 'csid', 'name', x->>'name', 'due', (x->>'expires')::date, 'days', (x->>'days')::int)), '[]') into out
    from jsonb_array_elements(case when public.fin_can(p_company, 'sales') or public.fin_can(p_company, 'vat') then public.zatca_certs(p_company) else '[]' end) x
   where (x->>'days')::int <= 30 and coalesce((x->>'enabled')::boolean, true);
  select out || coalesce(jsonb_agg(jsonb_build_object('kind', 'assess', 'name', a.no || ' · ' || a.period_label, 'due', a.deadline, 'days', a.deadline - td)), '[]') into out
    from public.tax_assessments a where a.company_id = p_company and a.status = 'received' and a.deadline - td <= 14;
  select out || coalesce(jsonb_agg(jsonb_build_object('kind', 'whtcert', 'name', p.name, 'due', p.wht_cert_expiry, 'days', p.wht_cert_expiry - td)), '[]') into out
    from public.parties p where p.company_id = p_company and p.wht_treaty_rate is not null and p.wht_cert_expiry - td <= 30;
  select out || coalesce(jsonb_agg(jsonb_build_object('kind', 'zakatcert', 'name', z.cert_no, 'due', z.cert_expiry, 'days', z.cert_expiry - td)), '[]') into out
    from public.zakat_returns z where z.company_id = p_company and z.cert_expiry is not null and z.cert_expiry - td <= 30
     and z.year_end = (select max(year_end) from public.zakat_returns where company_id = p_company and cert_expiry is not null);
  return coalesce((select jsonb_agg(x order by (x->>'due')::date) from jsonb_array_elements(out) x), '[]');
end $$;

-- ---------------------------------------------------------------- privileges
do $$
declare f record;
begin
  for f in select p.oid::regprocedure sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in (
      'ensure_tax_accounts','vat_filed','vat_open_check','vat_return_rows','vat_apport_core','vat_return_core','prepay_item','prepay_apply_core','tax_can') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
  end loop;
  for f in select p.oid::regprocedure sig from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in (
      'tax_settings_set','tax_settings','bill_tax_set','customs_vat_save','customs_vat_delete','vat_adj_save','vat_adj_delete','vat_return','vat_return_docs',
      'vat_return_file','vat_return_unfile','vat_bd_check','vat_bd_post','vat_bd_delete','vat_apport','vat_apport_post','vat_apport_year','vat_apport_year_post',
      'vat_gl_recon','prepay_invoice_post','prepay_open','prepay_apply','party_zatca_flags_set','post_sales_invoice_tax','zatca_certs','zakat_mixed_calc',
      'income_tax_post','zakat_sched_apply','zakat_return_save','zakat_return_status','tp_save','tp_delete','tp_disclosure','party_wht_set','wht_pay','wht_annual',
      'tax_assess_save','tax_assess_post','rett_save','rett_pay','rett_delete','excise_item_set','excise_return','excise_post','group_vat_set','group_vat_return',
      'tax_alerts','vat_scat','vat_pcat','zatca_cert_expiry') loop
    execute format('revoke all on function %s from public, anon', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;
