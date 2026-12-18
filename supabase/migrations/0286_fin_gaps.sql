-- 0286: the finance and accounting gaps of the department review (owner's request 2026-12-18: «build every free gap, fully tested»).
-- One migration for the whole list; each part says which gap it closes. Sources for the IFRS figures are the standards themselves
-- (IAS 1, 7, 16, 19, 21, 36, 38; IFRS 9, 16) as endorsed in the Kingdom by SOCPA; no legal rate is invented: actuarial assumptions,
-- the retirement age, tax depreciation rates and the Qawaim (XBRL) taxonomy are company settings the accountant enters ("to verify").
-- Every function checks its own permission (fin_can / has_role, aal_ok inside both), every table has RLS with set-style policies,
-- writes go only through the functions below; a member limited to some branches is refused company-wide runs (need_all_branches).

-- ---------- 0. settings and the new accounts (created on first use, never in the seed: the seed stays 34 accounts) ----------
create table if not exists public.fin_settings (
  company_id uuid primary key references public.companies(id) on delete cascade,
  dep_first text not null default 'full' check (dep_first in ('full','half','days','next')),     -- depreciation in the month of acquisition
  asset_model text not null default 'cost' check (asset_model in ('cost','revaluation')),       -- IAS 16 ¶29: one model per class; owner's choice
  budget_encumbrance boolean not null default false,                                             -- open approved POs count as consumed budget
  eos_basis text not null default 'statutory' check (eos_basis in ('statutory','puc','actuary')),
  eos_reason text not null default 'employer' check (eos_reason in ('employer','resign')),
  eos_discount_pct numeric(6,3) check (eos_discount_pct is null or eos_discount_pct between 0 and 30),
  eos_growth_pct numeric(6,3) check (eos_growth_pct is null or eos_growth_pct between 0 and 30),
  eos_turnover_pct numeric(6,3) check (eos_turnover_pct is null or eos_turnover_pct between 0 and 100),
  eos_retire_age int not null default 60 check (eos_retire_age between 50 and 75),
  eos_actuary_dbo numeric(16,2) check (eos_actuary_dbo is null or eos_actuary_dbo >= 0),
  eos_actuary_date date,
  fs_notes jsonb not null default '{}'::jsonb check (pg_column_size(fs_notes) < 60000),
  xbrl_ns text check (xbrl_ns is null or length(xbrl_ns) <= 300),
  xbrl_prefix text check (xbrl_prefix is null or xbrl_prefix ~ '^[A-Za-z][A-Za-z0-9_-]{0,20}$'),
  xbrl_schema text check (xbrl_schema is null or length(xbrl_schema) <= 300),
  updated_by uuid default auth.uid(), updated_at timestamptz not null default now()
);
alter table public.fin_settings enable row level security;
drop policy if exists fin_settings_read on public.fin_settings;
create policy fin_settings_read on public.fin_settings for select using (company_id in (select public.perm_cos('reports')) or company_id in (select public.perm_cos('je')));
revoke all on public.fin_settings from public, anon, authenticated;
grant select on public.fin_settings to authenticated;

create or replace function public.fin_set(p_company uuid) returns public.fin_settings
language plpgsql security definer set search_path = public as $$
declare s public.fin_settings;
begin
  select * into s from public.fin_settings where company_id = p_company;
  if not found then insert into public.fin_settings(company_id) values (p_company) on conflict do nothing returning * into s;
    if s.company_id is null then select * into s from public.fin_settings where company_id = p_company; end if; end if;
  return s;
end $$;
revoke all on function public.fin_set(uuid) from public, anon, authenticated;

-- p_doc: any of the settings above; owner/admin/finance only (policy choices)
create or replace function public.fin_settings_save(p_company uuid, p_doc jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fin_set(p_company);
  update public.fin_settings set
    dep_first = coalesce(p_doc->>'dep_first', dep_first), asset_model = coalesce(p_doc->>'asset_model', asset_model),
    budget_encumbrance = coalesce((p_doc->>'budget_encumbrance')::boolean, budget_encumbrance),
    eos_basis = coalesce(p_doc->>'eos_basis', eos_basis), eos_reason = coalesce(p_doc->>'eos_reason', eos_reason),
    eos_discount_pct = case when p_doc ? 'eos_discount_pct' then nullif(p_doc->>'eos_discount_pct', '')::numeric else eos_discount_pct end,
    eos_growth_pct = case when p_doc ? 'eos_growth_pct' then nullif(p_doc->>'eos_growth_pct', '')::numeric else eos_growth_pct end,
    eos_turnover_pct = case when p_doc ? 'eos_turnover_pct' then nullif(p_doc->>'eos_turnover_pct', '')::numeric else eos_turnover_pct end,
    eos_retire_age = coalesce(nullif(p_doc->>'eos_retire_age', '')::int, eos_retire_age),
    eos_actuary_dbo = case when p_doc ? 'eos_actuary_dbo' then nullif(p_doc->>'eos_actuary_dbo', '')::numeric else eos_actuary_dbo end,
    eos_actuary_date = case when p_doc ? 'eos_actuary_date' then nullif(p_doc->>'eos_actuary_date', '')::date else eos_actuary_date end,
    fs_notes = coalesce(p_doc->'fs_notes', fs_notes),
    xbrl_ns = case when p_doc ? 'xbrl_ns' then nullif(btrim(p_doc->>'xbrl_ns'), '') else xbrl_ns end,
    xbrl_prefix = case when p_doc ? 'xbrl_prefix' then nullif(btrim(p_doc->>'xbrl_prefix'), '') else xbrl_prefix end,
    xbrl_schema = case when p_doc ? 'xbrl_schema' then nullif(btrim(p_doc->>'xbrl_schema'), '') else xbrl_schema end,
    updated_by = (select auth.uid()), updated_at = now()
  where company_id = p_company;
end $$;
revoke all on function public.fin_settings_save(uuid, jsonb) from public, anon;
grant execute on function public.fin_settings_save(uuid, jsonb) to authenticated;

create or replace function public.ensure_fingap_accounts(p_company uuid) returns void language sql security definer set search_path = public as $$
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header) values
   (p_company, '1160', 'ودائع ومرابحات قصيرة الأجل', 'Short-term deposits and murabaha', 'asset', '1000', false),
   (p_company, '1165', 'عوائد ودائع مستحقة', 'Accrued deposit income', 'asset', '1000', false),
   (p_company, '1780', 'مشروعات رأسمالية تحت التنفيذ', 'Capital work in progress', 'asset', '1000', false),
   (p_company, '1790', 'مجمع إهلاك الأصول الثابتة', 'Accumulated depreciation', 'asset', '1000', false),
   (p_company, '1795', 'مجمع خسائر هبوط قيمة الأصول', 'Accumulated impairment losses', 'asset', '1000', false),
   (p_company, '1815', 'هوامش الاعتمادات المستندية', 'Letters of credit margins', 'asset', '1000', false),
   (p_company, '1995', 'مقاصة الذمم', 'Receivables and payables netting', 'asset', '1000', false),
   (p_company, '3400', 'فائض إعادة تقييم الأصول', 'Asset revaluation surplus', 'equity', '3000', false),
   (p_company, '3410', 'إعادة قياس التزامات المنافع المحددة', 'Remeasurement of defined benefit obligations', 'equity', '3000', false),
   (p_company, '4810', 'عوائد الودائع والمرابحات', 'Deposit and murabaha income', 'rev', '4000', false),
   (p_company, '4950', 'أرباح فروقات العملة', 'Foreign exchange gains', 'rev', '4000', false),
   (p_company, '4960', 'خصم مكتسب', 'Discounts received', 'rev', '4000', false),
   (p_company, '5216', 'مصروف مكافأة نهاية الخدمة', 'End-of-service benefit expense', 'exp', '5000', false),
   (p_company, '5700', 'مصروف الإهلاك', 'Depreciation expense', 'exp', '5000', false),
   (p_company, '5800', 'تكلفة التمويل (أرباح القروض والعمولات البنكية)', 'Finance costs', 'exp', '5000', false),
   (p_company, '5950', 'خسائر فروقات العملة', 'Foreign exchange losses', 'exp', '5000', false),
   (p_company, '5965', 'خصم مسموح به', 'Discounts allowed', 'exp', '5000', false),
   (p_company, '5967', 'خسائر هبوط قيمة الأصول', 'Asset impairment losses', 'exp', '5000', false)
  on conflict do nothing
$$;
revoke all on function public.ensure_fingap_accounts(uuid) from public, anon, authenticated;

-- new journal sources: end-of-service provision, treasury (letters of credit, deposits), netting of receivables and payables
-- (added to whatever list exists, as 0283 does, so other migrations' sources such as «tax» stay)
do $$
declare def text; vals text[]; add text[] := array['eos_prov','treasury','netting'];
begin
  select pg_get_constraintdef(oid) into def from pg_constraint where conrelid = 'public.journal_entries'::regclass and conname = 'journal_entries_source_check';
  -- both spellings: ANY (ARRAY['a'::text, …]) and ANY ('{a,b}'::text[]) (how 0283 leaves it)
  vals := array(select distinct m[1] from regexp_matches(coalesce(substring(def from 'ANY(.*)$'), ''), '([a-z_0-9]+)', 'g') m where m[1] <> 'text');
  if exists (select 1 from unnest(add) a where not (a = any(vals))) then
    vals := vals || array(select a from unnest(add) a where not (a = any(vals)));
    execute 'alter table public.journal_entries drop constraint if exists journal_entries_source_check';
    execute format('alter table public.journal_entries add constraint journal_entries_source_check check (source = any (%L::text[]))', vals);
  end if;
end $$;

-- small helpers: a line of an entry on the side its sign says; is the account a cash or bank account
create or replace function public.jl_signed(p_acc text, p_dr numeric, p_br uuid default null, p_memo text default null) returns jsonb
language sql immutable set search_path = public as $$
  select case when p_dr >= 0 then jsonb_build_object('a', p_acc, 'd', round(p_dr, 2)) else jsonb_build_object('a', p_acc, 'c', round(-p_dr, 2)) end
         || jsonb_build_object('br', p_br) || case when p_memo is null then '{}'::jsonb else jsonb_build_object('m', p_memo) end
$$;
revoke all on function public.jl_signed(text, numeric, uuid, text) from public, anon, authenticated;
create or replace function public.is_cash_acc(p_company uuid, p_code text) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.accounts where company_id = p_company and code = p_code and parent_code = '1100' and not is_header)
$$;
revoke all on function public.is_cash_acc(uuid, text) from public, anon, authenticated;

-- ---------- 1. gap «chart of accounts with enterprise flexibility»: longer codes, inactive, no manual posting, control, currency ----------
alter table public.accounts drop constraint if exists accounts_code_check;
alter table public.accounts add constraint accounts_code_check check (code ~ '^[0-9]{4,10}$');
alter table public.accounts add column if not exists inactive boolean not null default false;
alter table public.accounts add column if not exists no_manual boolean not null default false;
alter table public.accounts add column if not exists control boolean not null default false;     -- gap «control accounts»
alter table public.accounts add column if not exists currency text check (currency is null or currency ~ '^[A-Z]{3}$');
alter table public.accounts add column if not exists fs_line text;                               -- gap «statement line mapping»

-- an inactive account takes no new line (reversals and the year close excepted); a control account or one closed to manual posting takes
-- none from a manual entry, a journal draft or a quick bank posting: its balance comes from the sub-ledger documents (invoices, bills,
-- receipts, payments, stock), so the general ledger and the sub-ledger never drift apart
create or replace function public.jl_account_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare a record; src text;
begin
  select inactive, no_manual, control into a from public.accounts where company_id = new.company_id and code = new.account_code;
  if not found or not (a.inactive or a.no_manual or a.control) then return new; end if;
  select source into src from public.journal_entries where id = new.entry_id;
  if a.inactive and src not in ('reversal','closing') then raise exception 'الحساب % موقوف ولا يقبل قيودا', new.account_code using errcode = '22023'; end if;
  if (a.no_manual or a.control) and src in ('manual','bank') then
    raise exception 'الحساب % حساب رقابة أو مغلق للقيد اليدوي: يُسجَّل من مستنداته (الفواتير والسندات والمخزون)', new.account_code using errcode = '22023'; end if;
  return new;
end $$;
revoke all on function public.jl_account_guard() from public, anon, authenticated;
drop trigger if exists jl_account_guard on public.journal_lines;
create trigger jl_account_guard before insert on public.journal_lines for each row execute function public.jl_account_guard();

-- p_meta: inactive, no_manual, control, currency (null = the book currency), fs_line (null = the default line)
create or replace function public.account_meta_set(p_company uuid, p_code text, p_meta jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare a public.accounts; bal numeric; cur text;
begin
  perform public.require_fin(p_company, 'coa');
  select * into a from public.accounts where company_id = p_company and code = p_code for update;
  if not found then raise exception 'الحساب غير موجود'; end if;
  if coalesce((p_meta->>'inactive')::boolean, false) and not a.inactive then
    if a.is_header and exists(select 1 from public.accounts where company_id = p_company and parent_code = p_code and not inactive) then
      raise exception 'أوقف الحسابات الفرعية أولا'; end if;
    select coalesce(sum(debit - credit), 0) into bal from public.journal_lines where company_id = p_company and account_code = p_code;
    if abs(bal) >= 0.005 then raise exception 'رصيد الحساب ليس صفرا: انقل رصيده قبل إيقافه'; end if;
  end if;
  cur := case when p_meta ? 'currency' then upper(nullif(btrim(p_meta->>'currency'), '')) else a.currency end;
  if cur = coalesce((select book_currency from public.companies where id = p_company), 'SAR') then cur := null; end if;
  if cur is not null and a.type not in ('asset','liab') then raise exception 'العملة للحسابات النقدية والأرصدة فقط (الأصول والخصوم)'; end if;
  if p_meta ? 'fs_line' and nullif(p_meta->>'fs_line', '') is not null then
    perform public.fs_seed(p_company);
    if not exists(select 1 from public.fs_lines where company_id = p_company and code = p_meta->>'fs_line') then raise exception 'بند القوائم غير موجود'; end if;
    if (select stmt from public.fs_lines where company_id = p_company and code = p_meta->>'fs_line') <> (case when a.type in ('rev','exp') then 'is' else 'bs' end) then
      raise exception 'البند من قائمة لا تناسب نوع الحساب'; end if;
  end if;
  update public.accounts set
    inactive = coalesce((p_meta->>'inactive')::boolean, inactive), no_manual = coalesce((p_meta->>'no_manual')::boolean, no_manual),
    control = coalesce((p_meta->>'control')::boolean, control), currency = cur,
    fs_line = case when p_meta ? 'fs_line' then nullif(p_meta->>'fs_line', '') else fs_line end
  where company_id = p_company and code = p_code;
end $$;
revoke all on function public.account_meta_set(uuid, text, jsonb) from public, anon;
grant execute on function public.account_meta_set(uuid, text, jsonb) to authenticated;

-- a sub-account at any depth (4 to 10 digits, first digit of its class); p_doc: code, name, name_en, parent, header, currency
create or replace function public.account_add2(p_company uuid, p_doc jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare pa public.accounts; c text := btrim(p_doc->>'code');
begin
  perform public.require_fin(p_company, 'coa');
  select * into pa from public.accounts where company_id = p_company and code = p_doc->>'parent' and is_header;
  if not found then raise exception 'الحساب الرئيسي غير موجود'; end if;
  if c !~ '^[0-9]{4,10}$' then raise exception 'رمز الحساب من 4 إلى 10 أرقام'; end if;
  if left(c, 1) <> left(pa.code, 1) then raise exception 'رقم الحساب يبدأ بالرقم %', left(pa.code, 1); end if;
  if length(btrim(coalesce(p_doc->>'name', ''))) < 2 then raise exception 'اكتب اسم الحساب'; end if;
  if exists(select 1 from public.accounts where company_id = p_company and code = c) then raise exception 'رمز الحساب مستخدم'; end if;
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header)
  values (p_company, c, btrim(p_doc->>'name'), nullif(btrim(p_doc->>'name_en'), ''), pa.type, pa.code, coalesce((p_doc->>'header')::boolean, false));
  if nullif(p_doc->>'currency', '') is not null then perform public.account_meta_set(p_company, c, jsonb_build_object('currency', p_doc->>'currency')); end if;
end $$;
revoke all on function public.account_add2(uuid, jsonb) from public, anon;
grant execute on function public.account_add2(uuid, jsonb) to authenticated;

-- ---------- 2. gap «account → financial statement line mapping» (SAP Financial Statement Version) ----------
create table if not exists public.fs_lines (
  company_id uuid not null references public.companies(id) on delete cascade,
  code text not null check (code ~ '^[A-Z][A-Z0-9_]{1,23}$'),
  stmt text not null check (stmt in ('bs','is')),
  section text not null check (section in ('ca','nca','cl','ncl','eq','rev','cogs','opex','oth','fin','tax')),
  name text not null check (length(btrim(name)) between 2 and 120),
  name_en text check (name_en is null or length(name_en) <= 120),
  sort int not null default 0,
  cf text not null default 'op' check (cf in ('cash','op','inv','fin','noncash')),     -- class in the indirect cash flow
  oci boolean not null default false,                                                  -- an equity reserve fed by other comprehensive income
  xbrl text check (xbrl is null or xbrl ~ '^[A-Za-z_][A-Za-z0-9_.:-]{0,150}$'),        -- the element of the Qawaim taxonomy («to verify»)
  is_default boolean not null default false,
  primary key (company_id, code),
  check ((stmt = 'bs') = (section in ('ca','nca','cl','ncl','eq')))
);
alter table public.fs_lines enable row level security;
drop policy if exists fs_lines_read on public.fs_lines;
create policy fs_lines_read on public.fs_lines for select using (company_id in (select public.perm_cos('reports')) or company_id in (select public.perm_cos('coa')));
revoke all on public.fs_lines from public, anon, authenticated;
grant select on public.fs_lines to authenticated;

create or replace function public.fs_default_lines() returns table(code text, stmt text, section text, sort int, name text, name_en text, cf text, oci boolean)
language sql immutable as $$
  values ('CASH','bs','ca',10,'النقد وما في حكمه','Cash and cash equivalents','cash',false),
         ('DEPOSITS','bs','ca',15,'ودائع قصيرة الأجل','Short-term deposits','inv',false),
         ('AR','bs','ca',20,'الذمم المدينة التجارية','Trade receivables','op',false),
         ('CONTRACT_AST','bs','ca',25,'أصول العقود','Contract assets','op',false),
         ('INVENTORY','bs','ca',30,'المخزون','Inventories','op',false),
         ('PREPAID','bs','ca',40,'مصروفات مدفوعة مقدما وأرصدة مدينة أخرى','Prepayments and other receivables','op',false),
         ('PPE','bs','nca',50,'الممتلكات والآلات والمعدات','Property, plant and equipment','inv',false),
         ('CWIP','bs','nca',55,'مشروعات رأسمالية تحت التنفيذ','Capital work in progress','inv',false),
         ('ROU','bs','nca',60,'أصول حق الاستخدام','Right-of-use assets','inv',false),
         ('NCA_OTHER','bs','nca',70,'أصول غير متداولة أخرى','Other non-current assets','inv',false),
         ('AP','bs','cl',110,'الذمم الدائنة التجارية','Trade payables','op',false),
         ('ACCRUALS','bs','cl',120,'مصروفات مستحقة وأرصدة دائنة أخرى','Accruals and other payables','op',false),
         ('CONTRACT_LIAB','bs','cl',125,'التزامات العقود والإيرادات المؤجلة','Contract liabilities and deferred revenue','op',false),
         ('TAX_PAY','bs','cl',130,'الزكاة والضرائب المستحقة','Zakat and taxes payable','op',false),
         ('LOANS','bs','ncl',150,'القروض','Borrowings','fin',false),
         ('LEASE_LIAB','bs','ncl',160,'التزامات عقود الإيجار','Lease liabilities','fin',false),
         ('EOS','bs','ncl',170,'التزامات منافع الموظفين','Employee benefit obligations','noncash',false),
         ('NCL_OTHER','bs','ncl',180,'خصوم غير متداولة أخرى','Other non-current liabilities','fin',false),
         ('CAPITAL','bs','eq',200,'رأس المال','Share capital','fin',false),
         ('RESERVES','bs','eq',210,'الاحتياطيات','Reserves','fin',false),
         ('RETAINED','bs','eq',220,'الأرباح المبقاة','Retained earnings','fin',false),
         ('OCI_RES','bs','eq',230,'احتياطيات الدخل الشامل الآخر','Other comprehensive income reserves','noncash',true),
         ('EQ_OTHER','bs','eq',240,'حقوق ملكية أخرى','Other equity','fin',false),
         ('REVENUE','is','rev',300,'الإيرادات','Revenue','op',false),
         ('COGS','is','cogs',310,'تكلفة الإيرادات','Cost of revenue','op',false),
         ('SELLING','is','opex',320,'مصروفات بيع وتوزيع','Selling and distribution expenses','op',false),
         ('ADMIN','is','opex',330,'مصروفات عمومية وإدارية','General and administrative expenses','op',false),
         ('DEPREC','is','opex',335,'الإهلاك والإطفاء','Depreciation and amortisation','op',false),
         ('OTHER_INC','is','oth',340,'إيرادات أخرى','Other income','op',false),
         ('OTHER_EXP','is','oth',345,'مصروفات أخرى','Other expenses','op',false),
         ('IMPAIR','is','oth',350,'خسائر هبوط القيمة والائتمان','Impairment and credit losses','op',false),
         ('FIN_INC','is','fin',360,'إيرادات التمويل','Finance income','op',false),
         ('FIN_COST','is','fin',370,'تكاليف التمويل','Finance costs','op',false),
         ('ZAKAT','is','tax',390,'الزكاة وضريبة الدخل','Zakat and income tax','op',false)
$$;

-- the line an account falls in when the company has not mapped it: by the first four digits of its code (a 6-digit 110101 under 1100
-- is cash like 1100), then by its type
create or replace function public.fs_line_default(p_code text, p_type text) returns text language sql immutable as $$
  select case
    when p_type = 'asset' then case
      when left(p_code, 4) between '1100' and '1149' then 'CASH'
      when left(p_code, 4) between '1160' and '1169' then 'DEPOSITS'
      when left(p_code, 4) between '1200' and '1259' or left(p_code, 4) between '1290' and '1299' then 'AR'
      when left(p_code, 4) between '1260' and '1289' then 'CONTRACT_AST'
      when left(p_code, 2) = '13' then 'INVENTORY'
      when left(p_code, 4) between '1700' and '1749' or left(p_code, 4) between '1790' and '1799' then 'PPE'
      when left(p_code, 4) between '1750' and '1759' then 'ROU'
      when left(p_code, 4) between '1780' and '1789' then 'CWIP'
      when left(p_code, 4) < '1700' or left(p_code, 4) between '1800' and '1829' or left(p_code, 4) = '1995' then 'PREPAID'
      else 'NCA_OTHER' end
    when p_type = 'liab' then case
      when left(p_code, 4) between '2100' and '2169' then 'AP'
      when left(p_code, 4) between '2170' and '2199' or left(p_code, 4) between '2380' and '2384' then 'CONTRACT_LIAB'
      when left(p_code, 4) between '2360' and '2369' then 'NCL_OTHER'   -- 2365 deferred tax liability (0283)
      when left(p_code, 4) between '2200' and '2299' or left(p_code, 4) between '2350' and '2359' then 'TAX_PAY'
      when left(p_code, 4) between '2500' and '2509' then 'EOS'
      when left(p_code, 4) between '2600' and '2649' then 'LOANS'
      when left(p_code, 4) between '2650' and '2659' then 'LEASE_LIAB'
      when left(p_code, 4) < '2600' or left(p_code, 4) between '2660' and '2699' then 'ACCRUALS'
      else 'NCL_OTHER' end
    when p_type = 'equity' then case
      when left(p_code, 2) = '31' then 'CAPITAL' when left(p_code, 2) = '32' then 'RETAINED' when left(p_code, 2) = '33' then 'RESERVES'
      when left(p_code, 2) = '34' then 'OCI_RES' else 'EQ_OTHER' end
    when p_type = 'rev' then case
      when left(p_code, 2) in ('41','42') then 'REVENUE' when left(p_code, 4) between '4800' and '4849' then 'FIN_INC' else 'OTHER_INC' end
    else case
      when left(p_code, 2) = '51' or left(p_code, 4) between '5600' and '5649' then 'COGS'
      when left(p_code, 4) between '5650' and '5659' or left(p_code, 2) = '57' then 'DEPREC'
      when left(p_code, 4) between '5800' and '5849' then 'FIN_COST'
      when left(p_code, 4) in ('5960','5966') then 'ZAKAT'   -- 5966 income tax expense (0283)
      when left(p_code, 4) in ('5961','5962','5967') then 'IMPAIR'
      when left(p_code, 2) = '59' then 'OTHER_EXP'
      else 'ADMIN' end end
$$;

create or replace function public.fs_seed(p_company uuid) returns void language sql security definer set search_path = public as $$
  insert into public.fs_lines(company_id, code, stmt, section, sort, name, name_en, cf, oci, is_default)
  select p_company, d.code, d.stmt, d.section, d.sort, d.name, d.name_en, d.cf, d.oci, true from public.fs_default_lines() d
  on conflict do nothing
$$;
revoke all on function public.fs_seed(uuid) from public, anon, authenticated;

-- every posting account of the company with its statement line (its own mapping when it names an existing line, else the default)
create or replace function public.fs_accounts(p_company uuid)
returns table(code text, name text, name_en text, type text, line text, stmt text, section text, cf text, oci boolean)
language sql stable security definer set search_path = public as $$
  select a.code, a.name, a.name_en, a.type, f.code, f.stmt, f.section, f.cf, f.oci
    from public.accounts a
    join public.fs_lines f on f.company_id = a.company_id
     and f.code = coalesce((select x.code from public.fs_lines x where x.company_id = a.company_id and x.code = a.fs_line), public.fs_line_default(a.code, a.type))
   where a.company_id = p_company and not a.is_header
$$;
revoke all on function public.fs_accounts(uuid) from public, anon, authenticated;

-- p_doc: code, name, name_en, section, sort, cf, oci, xbrl (a new line or a change of one; a default line keeps its code and section)
create or replace function public.fs_line_save(p_company uuid, p_doc jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare c text := upper(btrim(coalesce(p_doc->>'code', ''))); sec text := p_doc->>'section'; old public.fs_lines;
begin
  perform public.require_fin(p_company, 'coa');
  perform public.fs_seed(p_company);
  select * into old from public.fs_lines where company_id = p_company and code = c;
  if found then
    if old.is_default and sec is distinct from old.section then raise exception 'بند أساسي: لا يتغير قسمه'; end if;
    if exists(select 1 from public.accounts where company_id = p_company and fs_line = c) and sec is distinct from old.section
       and (old.stmt = 'bs') <> (sec in ('ca','nca','cl','ncl','eq')) then raise exception 'البند مربوط بحسابات من قائمة أخرى'; end if;
    update public.fs_lines set name = btrim(p_doc->>'name'), name_en = nullif(btrim(p_doc->>'name_en'), ''), section = coalesce(sec, section),
      stmt = case when coalesce(sec, section) in ('ca','nca','cl','ncl','eq') then 'bs' else 'is' end,
      sort = coalesce((p_doc->>'sort')::int, sort), cf = coalesce(p_doc->>'cf', cf), oci = coalesce((p_doc->>'oci')::boolean, oci),
      xbrl = case when p_doc ? 'xbrl' then nullif(btrim(p_doc->>'xbrl'), '') else xbrl end
    where company_id = p_company and code = c;
  else
    if (select count(*) from public.fs_lines where company_id = p_company) >= 200 then raise exception 'الحد 200 بند'; end if;
    insert into public.fs_lines(company_id, code, stmt, section, sort, name, name_en, cf, oci, xbrl)
    values (p_company, c, case when sec in ('ca','nca','cl','ncl','eq') then 'bs' else 'is' end, sec, coalesce((p_doc->>'sort')::int, 500), btrim(p_doc->>'name'),
            nullif(btrim(p_doc->>'name_en'), ''), coalesce(p_doc->>'cf', 'op'), coalesce((p_doc->>'oci')::boolean, false), nullif(btrim(p_doc->>'xbrl'), ''));
  end if;
end $$;
revoke all on function public.fs_line_save(uuid, jsonb) from public, anon;
grant execute on function public.fs_line_save(uuid, jsonb) to authenticated;

create or replace function public.fs_line_delete(p_company uuid, p_code text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'coa');
  if exists(select 1 from public.fs_lines where company_id = p_company and code = p_code and is_default) then raise exception 'بند أساسي لا يُحذف'; end if;
  update public.accounts set fs_line = null where company_id = p_company and fs_line = p_code;
  delete from public.fs_lines where company_id = p_company and code = p_code;
end $$;
revoke all on function public.fs_line_delete(uuid, text) from public, anon;
grant execute on function public.fs_line_delete(uuid, text) to authenticated;

-- the statement lines and every account with the line it falls in (for the mapping screen)
create or replace function public.fs_map(p_company uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not (public.fin_can(p_company, 'reports') or public.fin_can(p_company, 'coa')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fs_seed(p_company);
  return jsonb_build_object(
    'lines', (select coalesce(jsonb_agg(to_jsonb(f) - 'company_id' order by f.stmt, f.sort, f.code), '[]') from public.fs_lines f where f.company_id = p_company),
    'accounts', (select coalesce(jsonb_agg(jsonb_build_object('code', x.code, 'name', x.name, 'type', x.type, 'line', x.line,
        'own', (select a.fs_line from public.accounts a where a.company_id = p_company and a.code = x.code)) order by x.code), '[]') from public.fs_accounts(p_company) x));
end $$;
revoke all on function public.fs_map(uuid) from public, anon;
grant execute on function public.fs_map(uuid) to authenticated;

-- ---------- 3. gap «complete IFRS / SOCPA financial statements» ----------
-- Balance sheet classified current / non-current (IAS 1 ¶60), profit or loss and other comprehensive income (¶81A), statement of
-- changes in equity (¶106), comparative figures (¶38), and per line the accounts behind it (the notes). Profit or loss excludes the
-- year-close entries (they only move the year's result into retained earnings); retained earnings include the unclosed result.
-- Amounts: assets debit-positive, liabilities and equity credit-positive, income statement lines credit − debit (expenses negative).
create or replace function public.fin_statements(p_company uuid, p_from date, p_to date, p_cmp_from date default null, p_cmp_to date default null, p_branch uuid default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_cf date := coalesce(p_cmp_from, (p_from - interval '1 year')::date); v_ct date := coalesce(p_cmp_to, (p_to - interval '1 year')::date);
  res jsonb; lines jsonb; soc jsonb; socp jsonb; prof numeric; profp numeric;
begin
  perform public.require_fin(p_company, 'reports');
  if p_from is null or p_to is null or p_to < p_from or v_ct < v_cf then raise exception 'الفترة غير صحيحة'; end if;
  perform public.fs_seed(p_company);
  create temp table if not exists _fs_bal(code text, line text, stmt text, section text, oci boolean, type text, name text,
    b_to numeric, b_ct numeric, b_from numeric, b_cf numeric, m_cur numeric, m_cmp numeric) on commit drop;
  truncate _fs_bal;
  insert into _fs_bal
  select x.code, x.line, x.stmt, x.section, x.oci, x.type, x.name,
         coalesce(sum(l.debit - l.credit) filter (where e.date <= p_to), 0),
         coalesce(sum(l.debit - l.credit) filter (where e.date <= v_ct), 0),
         coalesce(sum(l.debit - l.credit) filter (where e.date < p_from), 0),
         coalesce(sum(l.debit - l.credit) filter (where e.date < v_cf), 0),
         coalesce(sum(l.credit - l.debit) filter (where e.date between p_from and p_to and e.source <> 'closing'), 0),
         coalesce(sum(l.credit - l.debit) filter (where e.date between v_cf and v_ct and e.source <> 'closing'), 0)
    from public.fs_accounts(p_company) x
    left join public.jl_rows(p_company, p_branch) l on l.account_code = x.code
    left join public.journal_entries e on e.id = l.entry_id
   group by x.code, x.line, x.stmt, x.section, x.oci, x.type, x.name;
  select coalesce(sum(m_cur), 0), coalesce(sum(m_cmp), 0) into prof, profp from _fs_bal where stmt = 'is';
  -- unclosed results to date sit in retained earnings
  select coalesce(jsonb_agg(z order by z->>'stmt', (z->>'sort')::int, z->>'code'), '[]') into lines from (
    select jsonb_build_object('code', f.code, 'stmt', f.stmt, 'section', f.section, 'name', f.name, 'name_en', f.name_en, 'sort', f.sort, 'oci', f.oci, 'xbrl', f.xbrl,
      'cur', case when f.stmt = 'is' then coalesce(sum(b.m_cur), 0) when f.section in ('ca','nca') then coalesce(sum(b.b_to), 0)
                  else -coalesce(sum(b.b_to), 0) - case when f.code = 'RETAINED' then (select coalesce(sum(b_to), 0) from _fs_bal where stmt = 'is') else 0 end end,
      'prev', case when f.stmt = 'is' then coalesce(sum(b.m_cmp), 0) when f.section in ('ca','nca') then coalesce(sum(b.b_ct), 0)
                  else -coalesce(sum(b.b_ct), 0) - case when f.code = 'RETAINED' then (select coalesce(sum(b_ct), 0) from _fs_bal where stmt = 'is') else 0 end end,
      'accounts', coalesce(jsonb_agg(jsonb_build_object('code', b.code, 'name', b.name,
          'cur', case when f.stmt = 'is' then b.m_cur when f.section in ('ca','nca') then b.b_to else -b.b_to end,
          'prev', case when f.stmt = 'is' then b.m_cmp when f.section in ('ca','nca') then b.b_ct else -b.b_ct end) order by b.code)
        filter (where b.code is not null and (b.b_to <> 0 or b.b_ct <> 0 or b.m_cur <> 0 or b.m_cmp <> 0)), '[]')) z
      from public.fs_lines f left join _fs_bal b on b.line = f.code
     where f.company_id = p_company group by f.code, f.stmt, f.section, f.name, f.name_en, f.sort, f.oci, f.xbrl) q(z);
  -- statement of changes in equity: per equity line, opening, profit, other comprehensive income, other movements, closing
  select jsonb_object_agg(q.code, jsonb_build_object('open', -q.bf - case when q.code = 'RETAINED' then u.bf else 0 end, 'profit', case when q.code = 'RETAINED' then prof else 0 end,
           'oci', case when q.oci then q.mc else 0 end, 'close', -q.bt - case when q.code = 'RETAINED' then u.bt else 0 end)),
         jsonb_object_agg(q.code, jsonb_build_object('open', -q.bcf - case when q.code = 'RETAINED' then u.bcf else 0 end, 'profit', case when q.code = 'RETAINED' then profp else 0 end,
           'oci', case when q.oci then q.mp else 0 end, 'close', -q.bct - case when q.code = 'RETAINED' then u.bct else 0 end))
    into soc, socp
    from (select f.code, f.oci, coalesce(sum(b.b_from), 0) bf, coalesce(sum(b.b_to), 0) bt, coalesce(sum(b.b_cf), 0) bcf, coalesce(sum(b.b_ct), 0) bct,
                 coalesce(sum(b.m_cur), 0) mc, coalesce(sum(b.m_cmp), 0) mp
            from public.fs_lines f left join _fs_bal b on b.line = f.code where f.company_id = p_company and f.section = 'eq' group by f.code, f.oci) q
   cross join (select coalesce(sum(b_from), 0) bf, coalesce(sum(b_to), 0) bt, coalesce(sum(b_cf), 0) bcf, coalesce(sum(b_ct), 0) bct from _fs_bal where stmt = 'is') u;
  res := jsonb_build_object('from', p_from, 'to', p_to, 'cmp_from', v_cf, 'cmp_to', v_ct, 'lines', lines, 'profit', prof, 'profit_prev', profp,
    'oci', (select coalesce(sum(m_cur), 0) from _fs_bal where oci), 'oci_prev', (select coalesce(sum(m_cmp), 0) from _fs_bal where oci),
    'socie', soc, 'socie_prev', socp,
    'balanced', abs((select coalesce(sum(b_to), 0) from _fs_bal)) < 0.01 and abs((select coalesce(sum(b_ct), 0) from _fs_bal)) < 0.01,
    'settings', (select jsonb_build_object('notes', s.fs_notes, 'xbrl_ns', s.xbrl_ns, 'xbrl_prefix', s.xbrl_prefix, 'xbrl_schema', s.xbrl_schema) from public.fin_set(p_company) s),
    'company', (select jsonb_build_object('name', c.name, 'name_en', c.name_en, 'cr', c.cr_no, 'vat', c.vat_no, 'currency', coalesce(c.book_currency, 'SAR')) from public.companies c where c.id = p_company));
  drop table if exists _fs_bal;
  return res;
end $$;
revoke all on function public.fin_statements(uuid, date, date, date, date, uuid) from public, anon;
grant execute on function public.fin_statements(uuid, date, date, date, date, uuid) to authenticated;

-- ---------- 4. gap «indirect cash flow statement» (IAS 7 ¶18(b), ¶20) ----------
-- Built from the same lines: profit; non-cash movements of investing and financing lines (entries with no cash line: depreciation,
-- impairment, right-of-use recognition…); employee provisions; the change in each working-capital line; then the cash paid or received
-- on investing and financing lines (entries that touch cash). It always reconciles to the change in cash (the entries balance).
-- Year-close entries are left out. Company-wide only (a branch's entries do not balance on their own).
create or replace function public.cash_flow_indirect(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r jsonb;
begin
  perform public.require_fin(p_company, 'reports');
  perform public.need_all_branches(p_company);
  perform public.fs_seed(p_company);
  with acc as (select * from public.fs_accounts(p_company)),
  mv as (select l.entry_id, l.account_code, l.credit - l.debit cr from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id
          where e.date between p_from and p_to and e.source <> 'closing'),
  ce as (select distinct mv.entry_id from mv join acc on acc.code = mv.account_code where acc.cf = 'cash'),
  cl as (select acc.line, acc.stmt, acc.cf, mv.cr, (mv.entry_id in (select entry_id from ce)) cash_entry from mv join acc on acc.code = mv.account_code where acc.cf <> 'cash'),
  nm as (select code, name, name_en, sort from public.fs_lines where company_id = p_company)
  select jsonb_build_object(
    'profit', coalesce((select sum(cr) from cl where stmt = 'is'), 0),
    'noncash', coalesce((select sum(cr) from cl where stmt = 'bs' and cf in ('inv','fin') and not cash_entry), 0),
    'provisions', coalesce((select jsonb_agg(jsonb_build_object('line', x.line, 'name', nm.name, 'name_en', nm.name_en, 'amount', x.s) order by nm.sort)
        from (select line, sum(cr) s from cl where stmt = 'bs' and cf = 'noncash' group by line having round(sum(cr), 2) <> 0) x join nm on nm.code = x.line), '[]'),
    'wc', coalesce((select jsonb_agg(jsonb_build_object('line', x.line, 'name', nm.name, 'name_en', nm.name_en, 'amount', x.s) order by nm.sort)
        from (select line, sum(cr) s from cl where stmt = 'bs' and cf = 'op' group by line having round(sum(cr), 2) <> 0) x join nm on nm.code = x.line), '[]'),
    'investing', coalesce((select jsonb_agg(jsonb_build_object('line', x.line, 'name', nm.name, 'name_en', nm.name_en, 'amount', x.s) order by nm.sort)
        from (select line, sum(cr) s from cl where stmt = 'bs' and cf = 'inv' and cash_entry group by line having round(sum(cr), 2) <> 0) x join nm on nm.code = x.line), '[]'),
    'financing', coalesce((select jsonb_agg(jsonb_build_object('line', x.line, 'name', nm.name, 'name_en', nm.name_en, 'amount', x.s) order by nm.sort)
        from (select line, sum(cr) s from cl where stmt = 'bs' and cf = 'fin' and cash_entry group by line having round(sum(cr), 2) <> 0) x join nm on nm.code = x.line), '[]'),
    'cash_open', coalesce((select sum(l.debit - l.credit) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join acc on acc.code = l.account_code
                            where acc.cf = 'cash' and e.date < p_from), 0),
    'cash_close', coalesce((select sum(l.debit - l.credit) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id join acc on acc.code = l.account_code
                            where acc.cf = 'cash' and e.date <= p_to), 0)) into r;
  return r;
end $$;
revoke all on function public.cash_flow_indirect(uuid, date, date) from public, anon;
grant execute on function public.cash_flow_indirect(uuid, date, date) to authenticated;

-- ---------- lead schedules (auditor pack): per statement line and account, opening, debits, credits, closing ----------
create or replace function public.lead_rows(p_company uuid, p_from date, p_to date) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('line', x.line, 'line_name', f.name, 'stmt', f.stmt, 'code', x.code, 'name', x.name, 'open', x.op, 'debit', x.dr, 'credit', x.cr, 'close', x.op + x.dr - x.cr)
         order by f.stmt, f.sort, x.code), '[]')
    from (select a.line, a.code, a.name,
                 coalesce(sum(l.debit - l.credit) filter (where e.date < p_from), 0) op,
                 coalesce(sum(l.debit) filter (where e.date between p_from and p_to), 0) dr, coalesce(sum(l.credit) filter (where e.date between p_from and p_to), 0) cr
            from public.fs_accounts(p_company) a left join public.journal_lines l on l.company_id = p_company and l.account_code = a.code
            left join public.journal_entries e on e.id = l.entry_id and e.date <= p_to
           group by a.line, a.code, a.name) x
    join public.fs_lines f on f.company_id = p_company and f.code = x.line
   where x.op <> 0 or x.dr <> 0 or x.cr <> 0
$$;
revoke all on function public.lead_rows(uuid, date, date) from public, anon, authenticated;
create or replace function public.lead_schedule(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'reports');
  perform public.need_all_branches(p_company);
  perform public.fs_seed(p_company);
  return public.lead_rows(p_company, p_from, p_to);
end $$;
revoke all on function public.lead_schedule(uuid, date, date) from public, anon;
grant execute on function public.lead_schedule(uuid, date, date) to authenticated;

-- ---------- 5. gap «group chart of accounts mapping»: each company's account → the group's code before consolidation ----------
create table if not exists public.group_coa_map (
  group_id uuid not null references public.company_groups(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  account_code text not null,
  group_code text not null check (group_code ~ '^[0-9]{4,10}$'),
  primary key (group_id, company_id, account_code)
);
alter table public.group_coa_map enable row level security;
drop policy if exists group_coa_map_read on public.group_coa_map;
create policy group_coa_map_read on public.group_coa_map for select using (group_id in (select public.my_group_ids()));
revoke all on public.group_coa_map from public, anon, authenticated;
grant select on public.group_coa_map to authenticated;

-- p_rows = [{"company": id, "code": "110101", "group_code": "1120"}]; group_code null/empty removes a mapping
create or replace function public.group_map_set(p_group uuid, p_rows jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare r jsonb; n int := 0;
begin
  perform public.group_need(p_group);
  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]')) loop
    if not exists(select 1 from public.companies where id = (r->>'company')::uuid and group_id = p_group) then raise exception 'المنشأة ليست في المجموعة'; end if;
    if not exists(select 1 from public.accounts where company_id = (r->>'company')::uuid and code = r->>'code') then raise exception 'الحساب % غير موجود', r->>'code'; end if;
    if nullif(r->>'group_code', '') is null then
      delete from public.group_coa_map where group_id = p_group and company_id = (r->>'company')::uuid and account_code = r->>'code';
    else
      insert into public.group_coa_map values (p_group, (r->>'company')::uuid, r->>'code', r->>'group_code')
      on conflict (group_id, company_id, account_code) do update set group_code = excluded.group_code;
    end if;
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public.group_map_set(uuid, jsonb) from public, anon;
grant execute on function public.group_map_set(uuid, jsonb) to authenticated;

-- the consolidated trial balance on the group's chart: each company's column is re-keyed by its mapping (unmapped = same code), then
-- summed; eliminations and the consolidation rows (goodwill, minority…) are kept on their own codes
create or replace function public.group_tb_mapped(p_group uuid, p_as_of date)
returns table(code text, name text, debit numeric, credit numeric, by_company jsonb)
language plpgsql security definer set search_path = public as $$
begin
  perform public.group_need(p_group);
  return query
  with t as (select * from public.group_trial_balance(p_group, p_as_of)),
  per as (select coalesce(m.group_code, t.code) gc, e.key co, e.value::numeric v from t cross join lateral jsonb_each_text(coalesce(t.by_company, '{}')) e
            left join public.group_coa_map m on m.group_id = p_group and m.company_id = e.key::uuid and m.account_code = t.code
           where t.by_company <> '{}'::jsonb and t.code <> 'IC'),
  ag as (select per.gc, sum(per.v) s, jsonb_object_agg(per.co, per.v) byc from (select gc, co, sum(v) v from per group by gc, co) per group by per.gc),
  el as (select t.code gc, sum(case when t.by_company = '{}'::jsonb or t.code = 'IC' then t.debit - t.credit else coalesce(t.elim, 0) end) s from t group by t.code)
  select k.gc, coalesce((select t.name from t where t.code = k.gc limit 1),
                        (select a.name from public.accounts a join public.companies c on c.id = a.company_id where c.group_id = p_group and a.code = k.gc order by c.created_at limit 1), k.gc),
         greatest(coalesce(ag.s, 0) + coalesce(el.s, 0), 0), greatest(-(coalesce(ag.s, 0) + coalesce(el.s, 0)), 0), coalesce(ag.byc, '{}'::jsonb)
    from (select gc from ag union select gc from el) k left join ag on ag.gc = k.gc left join el on el.gc = k.gc
   where round(coalesce(ag.s, 0) + coalesce(el.s, 0), 2) <> 0
   order by 1;
end $$;
revoke all on function public.group_tb_mapped(uuid, date) from public, anon;
grant execute on function public.group_tb_mapped(uuid, date) to authenticated;

-- ---------- 6. gap «monthly end-of-service provision (IAS 19)» ----------
-- The award itself is computed by the HR engine (eos_calc: Labor Law Art. 84 / 85 with calendar service years, Art. 10; unpaid leave beyond
-- 20 days shortens service, Art. 116 via unpaid_leave_excluded) on the last wage (gross_wage). Bases (company setting):
--  statutory: the award each active employee would get at the reporting date (termination by the employer = full award, or resignation);
--  puc: a simplified projected unit credit (IAS 19 ¶67–¶69): the award at the expected exit (retirement age or 1 ÷ turnover, the earlier)
--       on the wage grown at the salary rate, attributed to service to date and discounted at the discount rate. The assumptions are
--       the company's (an actuary's for a large company) — the screen says so;
--  actuary: the obligation of the actuary's report, entered as one figure.
-- Posting brings 2500 to the obligation per branch. Under puc / actuary the service cost and interest cost (¶120) go to 5216 and the
-- rest of the change is remeasurement in other comprehensive income (3410, ¶120(c), ¶127).
create table if not exists public.eos_runs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  as_of date not null,
  basis text not null,
  required numeric(16,2) not null, booked numeric(16,2) not null, pnl numeric(16,2) not null, oci numeric(16,2) not null default 0,
  entry_id uuid references public.journal_entries(id),
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists eos_runs_co on public.eos_runs(company_id, as_of);
alter table public.eos_runs enable row level security;
drop policy if exists eos_runs_read on public.eos_runs;
create policy eos_runs_read on public.eos_runs for select using (company_id in (select public.perm_cos('je')) or company_id in (select public.role_cos(array['owner','admin','finance'])));
revoke all on public.eos_runs from public, anon, authenticated;
grant select on public.eos_runs to authenticated;

-- the obligation per employee (internal; the callers check the permission and the branch scope)
create or replace function public.eos_obligation_rows(p_company uuid, p_as_of date, p_sc uuid[])
returns table(emp uuid, name text, branch uuid, hire date, years numeric, wage numeric, vested numeric, dbo numeric, sc numeric)
language plpgsql stable security definer set search_path = public as $$
declare s public.fin_settings; e public.employees; cal text; ex int; y numeric; w numeric; v numeric; t numeric; ye numeric; we numeric; be numeric; d numeric;
  r numeric; g numeric; q numeric; age numeric;
begin
  select * into s from public.fin_settings where company_id = p_company;
  if not found then s.eos_basis := 'statutory'; s.eos_reason := 'employer'; s.eos_retire_age := 60; end if;
  select contract_calendar into cal from public.companies where id = p_company;
  r := coalesce(s.eos_discount_pct, 0) / 100; g := coalesce(s.eos_growth_pct, 0) / 100; q := coalesce(s.eos_turnover_pct, 0) / 100;
  for e in select * from public.employees x where x.company_id = p_company and x.hire_date <= p_as_of and (x.end_date is null or x.end_date >= p_as_of)
             and (p_sc is null or coalesce(x.branch_id = any(p_sc), false)) order by x.full_name loop
    ex := coalesce(public.unpaid_leave_excluded(e.id, p_as_of), 0);
    w := public.gross_wage(e);
    select c.years, c.award into y, v from public.eos_calc(w, e.hire_date, greatest(p_as_of - ex, e.hire_date), s.eos_reason, 0, coalesce(cal, 'g')) c;
    d := v;
    if s.eos_basis in ('puc','actuary') and y > 0 then
      age := case when e.birth_date is not null then (p_as_of - e.birth_date) / 365.25 end;
      t := least(coalesce(greatest(s.eos_retire_age - age, 0), 1e6), case when q > 0 then 1 / q else 1e6 end);
      if t >= 1e6 then t := 0; end if;
      ye := y + t; we := w * power(1 + g, t);
      be := case when ye <= 5 then we / 2 * ye else we / 2 * 5 + we * (ye - 5) end * coalesce(public.eos_fraction(case when s.eos_reason = 'resign' then 'resign' else 'ret' end, ye), 1);
      d := round(be * y / ye / power(1 + r, t), 2);
    end if;
    emp := e.id; name := e.full_name; branch := e.branch_id; hire := e.hire_date; years := round(y, 4); wage := w; vested := v; dbo := d;
    sc := case when y > 0 then round(d / y / 12, 2) else 0 end;            -- one month of service cost (the obligation earned per month)
    return next;
  end loop;
end $$;
revoke all on function public.eos_obligation_rows(uuid, date, uuid[]) from public, anon, authenticated;

create or replace function public.eos_prov_calc(p_company uuid, p_as_of date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.fin_settings; sc uuid[]; rows jsonb; req numeric; vest numeric; booked numeric; last date; months numeric; svc numeric; intc numeric; pnl numeric;
  byb jsonb;
begin
  if not (public.has_role(p_company, array['owner','admin','finance']) or public.fin_can(p_company, 'je')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  s := public.fin_set(p_company);
  sc := public.jl_scope(p_company);
  select coalesce(jsonb_agg(to_jsonb(x) order by x.name), '[]'), coalesce(sum(x.dbo), 0), coalesce(sum(x.vested), 0), coalesce(sum(x.sc), 0)
    into rows, req, vest, svc from public.eos_obligation_rows(p_company, p_as_of, sc) x;
  if s.eos_basis = 'actuary' then
    if s.eos_actuary_dbo is null then raise exception 'أدخل التزام المنافع من تقرير الخبير الاكتواري في الإعدادات'; end if;
    if sc is not null then raise exception 'هذه العملية على مستوى المنشأة كلها وتحتاج مستخدما يرى كل الفروع' using errcode = '42501'; end if;
    req := s.eos_actuary_dbo;
  end if;
  select coalesce(-sum(l.debit - l.credit), 0) into booked from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id
   where l.account_code = '2500' and e.date <= p_as_of;
  select max(as_of) into last from public.eos_runs where company_id = p_company and as_of < p_as_of;
  months := greatest(1, round((p_as_of - coalesce(last, (p_as_of - interval '1 month')::date)) / 30.4375));
  if s.eos_basis = 'statutory' then pnl := round(req - booked, 2); intc := 0; svc := pnl;
  else
    intc := round(greatest(booked, 0) * coalesce(s.eos_discount_pct, 0) / 100 * months / 12, 2);
    svc := round(svc * months, 2);
    pnl := svc + intc;
  end if;
  -- the obligation per branch (actuary: in proportion to the statutory figures)
  select coalesce(jsonb_object_agg(coalesce(b::text, ''), v), '{}') into byb from (
    select x->>'branch' b, sum((x->>(case when s.eos_basis = 'actuary' then 'vested' else 'dbo' end))::numeric) v from jsonb_array_elements(rows) x group by 1) z;
  return jsonb_build_object('basis', s.eos_basis, 'rows', rows, 'required', round(req, 2), 'vested', round(vest, 2), 'booked', round(booked, 2),
    'adjust', round(req - booked, 2), 'service_cost', svc, 'interest_cost', intc, 'pnl', pnl,
    'oci', case when s.eos_basis = 'statutory' then 0 else round(req - booked - pnl, 2) end, 'months', months, 'by_branch', byb,
    'assumptions', jsonb_build_object('discount', s.eos_discount_pct, 'growth', s.eos_growth_pct, 'turnover', s.eos_turnover_pct, 'retire_age', s.eos_retire_age,
      'reason', s.eos_reason, 'actuary_dbo', s.eos_actuary_dbo, 'actuary_date', s.eos_actuary_date));
end $$;
revoke all on function public.eos_prov_calc(uuid, date) from public, anon, authenticated;

create or replace function public.eos_provision_preview(p_company uuid, p_as_of date) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  return public.eos_prov_calc(p_company, p_as_of);
end $$;
revoke all on function public.eos_provision_preview(uuid, date) from public, anon;
grant execute on function public.eos_provision_preview(uuid, date) to authenticated;

create or replace function public.eos_provision_post(p_company uuid, p_as_of date) returns uuid
language plpgsql security definer set search_path = public as $$
declare c jsonb; sc uuid[]; ls jsonb := '[]'; r record; tot_req numeric; tot_adj numeric; pnl numeric; oci numeric; pb numeric; done numeric := 0; k int := 0; n int; jid uuid;
begin
  if not (public.has_role(p_company, array['owner','admin','finance']) or public.fin_can(p_company, 'jepost')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_as_of > public.riyadh_today() then raise exception 'لا يُرحّل المخصص لتاريخ مستقبلي'; end if;
  perform public.ensure_fingap_accounts(p_company);
  c := public.eos_prov_calc(p_company, p_as_of);
  sc := public.jl_scope(p_company);
  pnl := (c->>'pnl')::numeric; oci := (c->>'oci')::numeric;
  if abs((c->>'adjust')::numeric) < 0.01 then raise exception 'المخصص مطابق ولا يحتاج قيدا' using errcode = '22023'; end if;
  -- per branch: required (the branch's share) − booked on 2500; the profit-or-loss part in proportion to the required amount
  create temp table if not exists _eos_b(b uuid, req numeric, bal numeric) on commit drop; truncate _eos_b;
  insert into _eos_b
  select q.b, sum(q.req), sum(q.bal) from (
      select nullif(k.key, '')::uuid b, k.value::numeric req, 0::numeric bal from jsonb_each_text(c->'by_branch') k
      union all
      select l.branch_id, 0, l.credit - l.debit from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id where l.account_code = '2500' and e.date <= p_as_of) q
   where sc is null or coalesce(q.b = any(sc), false) group by q.b;
  select sum(req) into tot_req from _eos_b;
  if c->>'basis' = 'actuary' and tot_req > 0 then update _eos_b set req = round(req * (c->>'required')::numeric / tot_req, 2) where true; end if;
  update _eos_b set req = req + ((c->>'required')::numeric - (select sum(req) from _eos_b))
   where b is not distinct from (select b from _eos_b order by req desc nulls last limit 1);        -- rounding on the largest branch
  select count(*), sum(req) into n, tot_req from _eos_b;
  tot_adj := (select sum(req - bal) from _eos_b);
  for r in select * from _eos_b order by req desc loop
    k := k + 1;
    pb := case when k = n then pnl - done when tot_req > 0 then round(pnl * r.req / tot_req, 2) else 0 end; done := done + pb;
    if abs(r.req - r.bal) >= 0.01 then ls := ls || jsonb_build_array(public.jl_signed('2500', -(r.req - r.bal), r.b)); end if;
    if abs(pb) >= 0.01 then ls := ls || jsonb_build_array(public.jl_signed('5216', pb, r.b)); end if;
  end loop;
  if abs(tot_adj - pnl) >= 0.01 then ls := ls || jsonb_build_array(public.jl_signed('3410', tot_adj - pnl, null)); end if;
  drop table if exists _eos_b;
  jid := public.post_journal(p_company, p_as_of, 'مخصص مكافأة نهاية الخدمة حتى ' || p_as_of, 'eos_prov', null, ls);
  insert into public.eos_runs(company_id, as_of, basis, required, booked, pnl, oci, entry_id)
  values (p_company, p_as_of, c->>'basis', (c->>'required')::numeric, (c->>'booked')::numeric, pnl, round(tot_adj - pnl, 2), jid);
  return jid;
end $$;
revoke all on function public.eos_provision_post(uuid, date) from public, anon;
grant execute on function public.eos_provision_post(uuid, date) to authenticated;

-- ---------- 7. gap «control accounts and sub-ledger reconciliation» ----------
-- General ledger 1200 vs the customers' open balances, 2100 vs the suppliers', 1300 vs the stock valuation (moves to the date); the
-- count of hand-made entries on each; whether the account is protected (control flag)
create or replace function public.subledger_recon(p_company uuid, p_as_of date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare ar numeric; ap numeric; inv numeric; g_ar numeric; g_ap numeric; g_inv numeric;
begin
  perform public.require_fin(p_company, 'reports');
  perform public.need_all_branches(p_company);
  select coalesce(sum(net), 0) into ar from public.aging(p_company, 'sales', p_as_of);
  select coalesce(sum(net), 0) into ap from public.aging(p_company, 'purchase', p_as_of);
  select coalesce(sum(m.value), 0) into inv from public.stock_moves m join public.items i on i.id = m.item_id where m.company_id = p_company and m.date <= p_as_of;
  select coalesce(sum(l.debit - l.credit) filter (where l.account_code = '1200'), 0), coalesce(sum(l.credit - l.debit) filter (where l.account_code = '2100'), 0),
         coalesce(sum(l.debit - l.credit) filter (where l.account_code = '1300'), 0)
    into g_ar, g_ap, g_inv from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
   where l.company_id = p_company and l.account_code in ('1200','2100','1300') and e.date <= p_as_of;
  return jsonb_build_object('as_of', p_as_of, 'rows', jsonb_build_array(
    jsonb_build_object('k', 'ar', 'account', '1200', 'gl', round(g_ar, 2), 'sub', round(ar, 2), 'diff', round(g_ar - ar, 2)),
    jsonb_build_object('k', 'ap', 'account', '2100', 'gl', round(g_ap, 2), 'sub', round(ap, 2), 'diff', round(g_ap - ap, 2)),
    jsonb_build_object('k', 'inv', 'account', '1300', 'gl', round(g_inv, 2), 'sub', round(inv, 2), 'diff', round(g_inv - inv, 2))),
    'manual', (select coalesce(jsonb_object_agg(x.account_code, x.n), '{}') from (select l.account_code, count(distinct e.id) n from public.journal_lines l
        join public.journal_entries e on e.id = l.entry_id where l.company_id = p_company and l.account_code in ('1200','2100','1300') and e.source in ('manual','bank')
         and e.date <= p_as_of group by 1) x),
    'protected', (select coalesce(jsonb_object_agg(code, control or no_manual), '{}') from public.accounts where company_id = p_company and code in ('1200','2100','1300')));
end $$;
revoke all on function public.subledger_recon(uuid, date) from public, anon;
grant execute on function public.subledger_recon(uuid, date) to authenticated;

-- one click: the standard control accounts (customers, suppliers, inventory) closed to manual posting
create or replace function public.control_accounts_protect(p_company uuid, p_on boolean) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  perform public.require_fin(p_company, 'coa');
  update public.accounts set control = p_on where company_id = p_company and code in ('1200','2100','1300');
  get diagnostics n = row_count; return n;
end $$;
revoke all on function public.control_accounts_protect(uuid, boolean) from public, anon;
grant execute on function public.control_accounts_protect(uuid, boolean) to authenticated;

-- ---------- 8. gaps «fixed assets: additions, capitalisation, construction in progress», «other depreciation methods and the first
--            month», «impairment (IAS 36) and revaluation (IAS 16)», «asset tagging and counts» ----------
create table if not exists public.asset_categories (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 80), name_en text,
  life_months int not null check (life_months between 1 and 600),
  method text not null default 'sl' check (method in ('sl','db','units')),
  db_factor numeric(4,2) not null default 2 check (db_factor between 1 and 3),
  salvage_pct numeric(5,2) not null default 0 check (salvage_pct between 0 and 90),
  asset_account text not null default '1700', accum_account text not null default '1790', expense_account text not null default '5700',
  tax_group int check (tax_group between 1 and 9),
  unique (company_id, name)
);
alter table public.asset_categories enable row level security;
drop policy if exists asset_categories_read on public.asset_categories;
create policy asset_categories_read on public.asset_categories for select using (company_id in (select public.perm_cos('je')) or company_id in (select public.perm_cos('reports')));
revoke all on public.asset_categories from public, anon, authenticated;
grant select on public.asset_categories to authenticated;

alter table public.fixed_assets add column if not exists category_id uuid references public.asset_categories(id) on delete set null;
alter table public.fixed_assets add column if not exists method text not null default 'sl';
alter table public.fixed_assets add column if not exists db_factor numeric(4,2) not null default 2;
alter table public.fixed_assets add column if not exists units_total numeric(16,2);
alter table public.fixed_assets add column if not exists acc_adj numeric(14,2) not null default 0;      -- accumulated depreciation eliminated (revaluation, partial disposal)
alter table public.fixed_assets add column if not exists impaired numeric(14,2) not null default 0;     -- accumulated impairment (1795)
alter table public.fixed_assets add column if not exists reval_surplus numeric(14,2) not null default 0;
alter table public.fixed_assets add column if not exists reval_pl numeric(14,2) not null default 0;     -- revaluation decreases taken to profit or loss
alter table public.fixed_assets add column if not exists first_frac numeric(5,4);                       -- share of the first month depreciated
alter table public.fixed_assets add column if not exists bill_line bigint unique;                       -- created from this purchase bill line
alter table public.fixed_assets drop constraint if exists fixed_assets_method_check;
alter table public.fixed_assets add constraint fixed_assets_method_check check (method in ('sl','db','units') and db_factor between 1 and 3 and (units_total is null or units_total > 0));

create table if not exists public.asset_units (
  asset_id uuid not null references public.fixed_assets(id) on delete cascade,
  company_id uuid not null,
  month date not null check (month = date_trunc('month', month)::date),
  units numeric(16,2) not null check (units >= 0),
  primary key (asset_id, month)
);
create table if not exists public.asset_events (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  asset_id uuid references public.fixed_assets(id) on delete cascade,
  kind text not null check (kind in ('addition','partial','impair','reversal','revalue','life','method','transfer','capitalise','from_bill')),
  date date not null, amount numeric(14,2), detail jsonb not null default '{}'::jsonb, reason text check (reason is null or length(reason) <= 300),
  entry_id uuid references public.journal_entries(id),
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists asset_events_asset on public.asset_events(asset_id, date);
create index if not exists asset_events_co on public.asset_events(company_id);
do $$ declare t text; begin
  foreach t in array array['asset_units','asset_events'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t || '_read', t);
    execute format('create policy %I on public.%I for select using (company_id in (select public.perm_cos(''je'')) or company_id in (select public.perm_cos(''reports'')))', t || '_read', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $$;

-- an asset's figures (cost now, accumulated depreciation, accumulated impairment, carrying amount, months depreciated)
create or replace function public.asset_fig(p_asset uuid, out cost numeric, out acc numeric, out imp numeric, out nbv numeric, out months int, out used numeric)
language sql stable security definer set search_path = public as $$
  select f.cost, coalesce(d.s, 0) - f.acc_adj, f.impaired, f.cost - (coalesce(d.s, 0) - f.acc_adj) - f.impaired, coalesce(d.n, 0)::int,
         case when coalesce(d.n, 0) = 0 then 0 else d.n - 1 + coalesce(f.first_frac, 1) end
    from public.fixed_assets f left join lateral (select sum(x.amount) s, count(*) n from public.asset_depreciation x where x.asset_id = f.id) d on true
   where f.id = p_asset
$$;
revoke all on function public.asset_fig(uuid) from public, anon, authenticated;

-- the register for the screens: every asset with its figures and category
create or replace function public.asset_register(p_company uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not (public.fin_can(p_company, 'je') or public.fin_can(p_company, 'reports')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'cost', g.cost, 'acc', g.acc, 'imp', g.imp, 'nbv', g.nbv, 'months', g.months, 'branch', public.asset_branch(f.id),
      'category', c.name, 'method', f.method, 'reval', f.reval_surplus) order by f.code), '[]')
    from public.fixed_assets f cross join lateral public.asset_fig(f.id) g left join public.asset_categories c on c.id = f.category_id where f.company_id = p_company);
end $$;
revoke all on function public.asset_register(uuid) from public, anon;
grant execute on function public.asset_register(uuid) to authenticated;

-- p_doc: id?, name, name_en, life_months, method, db_factor, salvage_pct, asset_account, accum_account, expense_account, tax_group
create or replace function public.asset_category_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare cid uuid := nullif(p_doc->>'id', '')::uuid; aa text := coalesce(nullif(p_doc->>'asset_account', ''), '1700');
  ac text := coalesce(nullif(p_doc->>'accum_account', ''), '1790'); ea text := coalesce(nullif(p_doc->>'expense_account', ''), '5700');
begin
  perform public.require_fin(p_company, 'je');
  perform public.ensure_fa_accounts(p_company);
  if not exists(select 1 from public.accounts where company_id = p_company and code = aa and type = 'asset' and not is_header and (code = '1700' or parent_code = '1700')) then
    raise exception 'حساب الأصل يكون 1700 أو حساباً فرعياً تحته'; end if;
  if not exists(select 1 from public.accounts where company_id = p_company and code = ac and type = 'asset' and not is_header) then raise exception 'حساب مجمع الإهلاك غير صحيح'; end if;
  if not exists(select 1 from public.accounts where company_id = p_company and code = ea and type = 'exp' and not is_header) then raise exception 'حساب مصروف الإهلاك غير صحيح'; end if;
  if cid is null then
    insert into public.asset_categories(company_id, name, name_en, life_months, method, db_factor, salvage_pct, asset_account, accum_account, expense_account, tax_group)
    values (p_company, btrim(p_doc->>'name'), nullif(btrim(p_doc->>'name_en'), ''), (p_doc->>'life_months')::int, coalesce(p_doc->>'method', 'sl'),
            coalesce((p_doc->>'db_factor')::numeric, 2), coalesce((p_doc->>'salvage_pct')::numeric, 0), aa, ac, ea, nullif(p_doc->>'tax_group', '')::int) returning id into cid;
  else
    update public.asset_categories set name = btrim(p_doc->>'name'), name_en = nullif(btrim(p_doc->>'name_en'), ''), life_months = (p_doc->>'life_months')::int,
      method = coalesce(p_doc->>'method', 'sl'), db_factor = coalesce((p_doc->>'db_factor')::numeric, 2), salvage_pct = coalesce((p_doc->>'salvage_pct')::numeric, 0),
      asset_account = aa, accum_account = ac, expense_account = ea, tax_group = nullif(p_doc->>'tax_group', '')::int
    where id = cid and company_id = p_company;
    if not found then raise exception 'الفئة غير موجودة'; end if;
  end if;
  return cid;
exception when unique_violation then raise exception 'اسم الفئة مستخدم';
end $$;
revoke all on function public.asset_category_save(uuid, jsonb) from public, anon;
grant execute on function public.asset_category_save(uuid, jsonb) to authenticated;

-- an asset's category, method (IAS 16 ¶60–¶62; a change is a change in estimate, IAS 8 ¶36, applied from the next run) and units
create or replace function public.asset_set_method(p_asset uuid, p_doc jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare a public.fixed_assets; c public.asset_categories; m text; fct numeric; u numeric;
begin
  select * into a from public.fixed_assets where id = p_asset for update;
  if not found then raise exception 'الأصل غير موجود'; end if;
  perform public.require_fin(a.company_id, 'je');
  if nullif(p_doc->>'category', '') is not null then
    select * into c from public.asset_categories where id = (p_doc->>'category')::uuid and company_id = a.company_id;
    if not found then raise exception 'الفئة غير موجودة'; end if;
  end if;
  m := coalesce(nullif(p_doc->>'method', ''), c.method, a.method); fct := coalesce(nullif(p_doc->>'db_factor', '')::numeric, c.db_factor, a.db_factor);
  u := case when p_doc ? 'units_total' then nullif(p_doc->>'units_total', '')::numeric else a.units_total end;
  if m = 'units' and coalesce(u, 0) <= 0 then raise exception 'أدخل إجمالي الوحدات المتوقعة طوال عمر الأصل'; end if;
  update public.fixed_assets set category_id = coalesce(c.id, category_id), method = m, db_factor = fct, units_total = u,
    category = coalesce(c.name, category) where id = p_asset;
  if m <> a.method or fct <> a.db_factor then
    insert into public.asset_events(company_id, asset_id, kind, date, detail, reason) values (a.company_id, p_asset, 'method', public.riyadh_today(),
      jsonb_build_object('from', a.method, 'to', m, 'factor', fct), nullif(btrim(p_doc->>'reason'), ''));
  end if;
end $$;
revoke all on function public.asset_set_method(uuid, jsonb) from public, anon;
grant execute on function public.asset_set_method(uuid, jsonb) to authenticated;

create or replace function public.asset_units_set(p_asset uuid, p_month date, p_units numeric) returns void
language plpgsql security definer set search_path = public as $$
declare a public.fixed_assets; m date := date_trunc('month', p_month)::date;
begin
  select * into a from public.fixed_assets where id = p_asset;
  if not found then raise exception 'الأصل غير موجود'; end if;
  perform public.require_fin(a.company_id, 'je');
  if exists(select 1 from public.asset_depreciation where asset_id = p_asset and period = m) then raise exception 'أُهلك هذا الشهر: ألغِ الإهلاك أولا'; end if;
  if coalesce(p_units, -1) < 0 then raise exception 'الوحدات لا تكون سالبة'; end if;
  insert into public.asset_units values (p_asset, a.company_id, m, p_units) on conflict (asset_id, month) do update set units = excluded.units;
end $$;
revoke all on function public.asset_units_set(uuid, date, numeric) from public, anon;
grant execute on function public.asset_units_set(uuid, date, numeric) to authenticated;

-- the month's depreciation of one asset (pure on its figures): straight line on what is left over the months left (so a revaluation,
-- impairment, addition or a new useful life apply from now on, IAS 16 ¶51, IAS 36 ¶63, IAS 8 ¶36); declining balance at factor ÷ life,
-- never below straight line on what is left; units of production by the month's units; the first month by the company's rule
create or replace function public.asset_month_dep(p_asset uuid, p_month date, p_first text) returns table(amount numeric, frac numeric)
language plpgsql stable security definer set search_path = public as $$
declare a public.fixed_assets; g record; me date := (p_month + interval '1 month' - interval '1 day')::date; base numeric; rem numeric; amt numeric; f numeric := 1; u numeric; ul numeric;
begin
  select * into a from public.fixed_assets where id = p_asset;
  select * into g from public.asset_fig(p_asset);
  base := g.cost - a.salvage - g.acc - g.imp;
  if base <= 0.004 then amount := 0; frac := 1; return next; return; end if;
  if g.months = 0 and date_trunc('month', a.acquire_date)::date = p_month then
    f := case p_first when 'half' then 0.5 when 'days' then (me - a.acquire_date + 1)::numeric / extract(day from me) when 'next' then 0 else 1 end;
  end if;
  rem := greatest(ceil(a.life_months - g.used), 1);
  if a.method = 'units' then
    select units into u from public.asset_units where asset_id = p_asset and month = p_month;
    ul := coalesce(a.units_total, 0) - coalesce((select sum(units) from public.asset_units where asset_id = p_asset and month < p_month), 0);
    amt := case when coalesce(u, 0) <= 0 then 0 when ul <= u then base else round(base * u / ul, 2) end;
    f := 1;
  elsif a.method = 'db' then
    amt := greatest(round(g.nbv * a.db_factor / a.life_months, 2), round(base / rem, 2));
  else
    amt := round(base / rem, 2);
  end if;
  amount := least(round(amt * f, 2), base); frac := f;
  return next;
end $$;
revoke all on function public.asset_month_dep(uuid, date, text) from public, anon, authenticated;

create or replace function public.depreciation_run(p_company uuid, p_month date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare m date := date_trunc('month', p_month)::date; me date; last date; a record; amt numeric; fr numeric; tot numeric := 0; n int := 0;
  dep jsonb := '[]'; jl jsonb := '[]'; k record; eid uuid; fst text;
begin
  perform public.require_fin(p_company, 'je');
  perform public.need_all_branches(p_company);
  me := (m + interval '1 month' - interval '1 day')::date;
  if m > date_trunc('month', current_date)::date then raise exception 'لا يُشغّل الإهلاك لشهر مستقبلي'; end if;
  select max(period) into last from public.asset_depreciation where company_id = p_company;
  if last is not null and m <> (last + interval '1 month')::date then raise exception 'شغّل الإهلاك بالترتيب — الشهر التالي %', to_char(last + interval '1 month', 'YYYY-MM'); end if;
  select coalesce((select dep_first from public.fin_settings where company_id = p_company), 'full') into fst;
  for a in select * from public.fixed_assets where company_id = p_company and status = 'active' and acquire_date <= me loop
    select x.amount, x.frac into amt, fr from public.asset_month_dep(a.id, m, fst) x;
    if amt > 0 then
      dep := dep || jsonb_build_object('id', a.id, 'amt', amt, 'exp', a.expense_account, 'acc', a.accum_account, 'br', public.asset_branch(a.id), 'fr', fr);
      tot := tot + amt; n := n + 1;
    end if;
  end loop;
  if n = 0 then raise exception 'لا يوجد ما يُهلك في هذا الشهر'; end if;
  for k in select x->>'exp' e, x->>'acc' c, x->>'br' b, sum((x->>'amt')::numeric) s from jsonb_array_elements(dep) x group by 1, 2, 3 loop
    jl := jl || jsonb_build_array(jsonb_build_object('a', k.e, 'd', k.s, 'br', k.b), jsonb_build_object('a', k.c, 'c', k.s, 'br', k.b));
  end loop;
  eid := public.post_journal(p_company, me, 'إهلاك الأصول الثابتة — ' || to_char(m, 'YYYY-MM'), 'depreciation', null, jl);
  update public.fixed_assets f set first_frac = (x->>'fr')::numeric from jsonb_array_elements(dep) x
   where f.id = (x->>'id')::uuid and f.first_frac is null and not exists(select 1 from public.asset_depreciation d where d.asset_id = f.id);
  insert into public.asset_depreciation(asset_id, company_id, period, amount, entry_id)
  select (x->>'id')::uuid, p_company, m, (x->>'amt')::numeric, eid from jsonb_array_elements(dep) x;
  return jsonb_build_object('assets', n, 'total', tot, 'month', to_char(m, 'YYYY-MM'));
end $$;

-- undoing the last run also forgets the first-month share of an asset whose first month it was
create or replace function public.depreciation_undo(p_company uuid) returns text
language plpgsql security definer set search_path = public as $$
declare last date; eid uuid;
begin
  perform public.require_fin(p_company, 'je');
  perform public.need_all_branches(p_company);
  select max(period) into last from public.asset_depreciation where company_id = p_company;
  if last is null then raise exception 'لا يوجد إهلاك'; end if;
  select entry_id into eid from public.asset_depreciation where company_id = p_company and period = last limit 1;
  if exists(select 1 from public.fixed_assets f join public.asset_depreciation d on d.asset_id = f.id where d.company_id = p_company and d.period = last and f.status = 'disposed') then
    raise exception 'استُبعد أصل بعد هذا الإهلاك — لا يُلغى'; end if;
  if exists(select 1 from public.asset_events v join public.asset_depreciation d on d.asset_id = v.asset_id where d.company_id = p_company and d.period = last
             and v.kind in ('partial','impair','reversal','revalue') and v.date >= last) then
    raise exception 'سُجّلت عملية على أصل بعد هذا الإهلاك — لا يُلغى'; end if;
  perform public.post_journal(p_company, current_date, 'إلغاء إهلاك ' || to_char(last, 'YYYY-MM'), 'reversal', null,
    (select jsonb_agg(jsonb_build_object('a', account_code, 'd', credit, 'c', debit, 'br', branch_id)) from public.journal_lines where entry_id = eid), eid);
  update public.fixed_assets f set first_frac = null where f.company_id = p_company
     and f.id in (select asset_id from public.asset_depreciation where company_id = p_company and period = last)
     and not exists(select 1 from public.asset_depreciation x where x.asset_id = f.id and x.period < last);
  delete from public.asset_depreciation where company_id = p_company and period = last;
  return to_char(last, 'YYYY-MM');
end $$;

-- the report's note (0275) now reads the carrying amount
create or replace function public.dep_month_open(p_company uuid, p_to date) returns boolean
language sql stable security definer set search_path = public as $$
  with m as (select date_trunc('month', public.riyadh_today())::date m0)
  select public.is_member(p_company) and p_to >= m.m0
     and not exists(select 1 from public.asset_depreciation d where d.company_id = p_company and d.period = m.m0)
     and exists(select 1 from public.fixed_assets a cross join lateral public.asset_fig(a.id) g where a.company_id = p_company and a.status = 'active'
                   and a.acquire_date <= (m.m0 + interval '1 month' - interval '1 day')::date and g.nbv - a.salvage > 0.005)
  from m
$$;

create or replace function public.asset_guard(p_asset uuid, p_date date) returns public.fixed_assets
language plpgsql security definer set search_path = public as $$
declare a public.fixed_assets;
begin
  select * into a from public.fixed_assets where id = p_asset for update;
  if not found then raise exception 'الأصل غير موجود'; end if;
  perform public.require_fin(a.company_id, 'je');
  if a.status <> 'active' then raise exception 'الأصل مستبعد'; end if;
  if p_date is null or p_date > public.riyadh_today() or p_date < a.acquire_date then raise exception 'التاريخ غير صحيح'; end if;
  perform public.ensure_fingap_accounts(a.company_id);
  return a;
end $$;
revoke all on function public.asset_guard(uuid, date) from public, anon, authenticated;

-- an addition or improvement (IAS 16 ¶7, ¶13): cost up, credited to cash/bank, construction in progress or another posting account
-- (never a control account); p_extra_months extends the useful life
create or replace function public.asset_addition(p_asset uuid, p_date date, p_amount numeric, p_account text, p_extra_months int default 0, p_reason text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare a public.fixed_assets; amt numeric := round(coalesce(p_amount, 0), 2); jid uuid; br uuid;
begin
  a := public.asset_guard(p_asset, p_date);
  if amt <= 0 then raise exception 'أدخل مبلغاً أكبر من صفر'; end if;
  if not exists(select 1 from public.accounts where company_id = a.company_id and code = p_account and not is_header and code <> a.asset_account) then raise exception 'اختر الحساب الدائن'; end if;
  br := public.asset_branch(a.id);
  jid := public.post_journal(a.company_id, p_date, 'إضافة على أصل ثابت — ' || a.name, 'asset', a.id,
    jsonb_build_array(jsonb_build_object('a', a.asset_account, 'd', amt, 'br', br), jsonb_build_object('a', p_account, 'c', amt, 'br', br)));
  update public.fixed_assets set cost = cost + amt, life_months = least(600, life_months + greatest(coalesce(p_extra_months, 0), 0)) where id = a.id;
  insert into public.asset_events(company_id, asset_id, kind, date, amount, detail, reason, entry_id)
  values (a.company_id, a.id, 'addition', p_date, amt, jsonb_build_object('account', p_account, 'extra_months', coalesce(p_extra_months, 0)), nullif(btrim(p_reason), ''), jid);
  return jid;
end $$;
revoke all on function public.asset_addition(uuid, date, numeric, text, int, text) from public, anon;
grant execute on function public.asset_addition(uuid, date, numeric, text, int, text) to authenticated;

-- a new remaining useful life (IAS 16 ¶51, a change in estimate applied prospectively, IAS 8 ¶36)
create or replace function public.asset_change_life(p_asset uuid, p_months_left int, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare a public.fixed_assets; g record; nl int;
begin
  a := public.asset_guard(p_asset, public.riyadh_today());
  if coalesce(p_months_left, 0) < 1 then raise exception 'العمر المتبقي شهر على الأقل'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب التغيير'; end if;
  select * into g from public.asset_fig(p_asset);
  nl := ceil(g.used)::int + p_months_left;
  if nl > 600 then raise exception 'العمر الإنتاجي أكثر من 600 شهر'; end if;
  update public.fixed_assets set life_months = nl where id = a.id;
  insert into public.asset_events(company_id, asset_id, kind, date, amount, detail, reason)
  values (a.company_id, a.id, 'life', public.riyadh_today(), null, jsonb_build_object('from', a.life_months, 'to', nl, 'left', p_months_left), btrim(p_reason));
end $$;
revoke all on function public.asset_change_life(uuid, int, text) from public, anon;
grant execute on function public.asset_change_life(uuid, int, text) to authenticated;

-- impairment (p_amount > 0, IAS 36 ¶59–¶61: first against the asset's revaluation surplus) or its reversal (p_amount < 0, ¶117–¶120: at
-- most what was impaired; back to the surplus once the earlier loss is reversed)
create or replace function public.asset_impair(p_asset uuid, p_date date, p_amount numeric, p_reason text) returns uuid
language plpgsql security definer set search_path = public as $$
declare a public.fixed_assets; g record; amt numeric := round(coalesce(p_amount, 0), 2); oci numeric := 0; jid uuid; br uuid; ls jsonb;
begin
  a := public.asset_guard(p_asset, p_date);
  if amt = 0 then raise exception 'أدخل المبلغ'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب الهبوط والقيمة القابلة للاسترداد'; end if;
  select * into g from public.asset_fig(p_asset);
  br := public.asset_branch(a.id);
  if amt > 0 then
    if amt > g.nbv - a.salvage + 0.001 and amt > g.nbv + 0.001 then raise exception 'الهبوط أكبر من القيمة الدفترية (%)', g.nbv; end if;
    oci := least(amt, a.reval_surplus);
    ls := jsonb_build_array(jsonb_build_object('a', '1795', 'c', amt, 'br', br));
    if oci > 0 then ls := ls || jsonb_build_array(jsonb_build_object('a', '3400', 'd', oci, 'br', br)); end if;
    if amt - oci > 0 then ls := ls || jsonb_build_array(jsonb_build_object('a', '5967', 'd', amt - oci, 'br', br)); end if;
    jid := public.post_journal(a.company_id, p_date, 'هبوط قيمة أصل ثابت — ' || a.name, 'asset', a.id, ls);
    update public.fixed_assets set impaired = impaired + amt, reval_surplus = reval_surplus - oci where id = a.id;
  else
    amt := -amt;
    if amt > a.impaired + 0.001 then raise exception 'الرد أكبر من الهبوط المسجل (%)', a.impaired; end if;
    jid := public.post_journal(a.company_id, p_date, 'رد هبوط قيمة أصل ثابت — ' || a.name, 'asset', a.id,
      jsonb_build_array(jsonb_build_object('a', '1795', 'd', amt, 'br', br), jsonb_build_object('a', '5967', 'c', amt, 'br', br)));
    update public.fixed_assets set impaired = impaired - amt where id = a.id;
  end if;
  insert into public.asset_events(company_id, asset_id, kind, date, amount, detail, reason, entry_id)
  values (a.company_id, a.id, case when p_amount > 0 then 'impair' else 'reversal' end, p_date, amt, jsonb_build_object('oci', oci, 'nbv_before', g.nbv), btrim(p_reason), jid);
  return jid;
end $$;
revoke all on function public.asset_impair(uuid, date, numeric, text) from public, anon;
grant execute on function public.asset_impair(uuid, date, numeric, text) to authenticated;

-- revaluation to fair value (IAS 16 ¶31, ¶35(b) accumulated depreciation eliminated, ¶39 increase to the surplus unless it reverses a
-- decrease taken to profit or loss, ¶40 decrease against the surplus first); only when the company chose the revaluation model
create or replace function public.asset_revalue(p_asset uuid, p_date date, p_fair_value numeric, p_reason text) returns uuid
language plpgsql security definer set search_path = public as $$
declare a public.fixed_assets; g record; fv numeric := round(coalesce(p_fair_value, -1), 2); d numeric; pl numeric := 0; oci numeric := 0; ls jsonb; jid uuid; br uuid;
begin
  a := public.asset_guard(p_asset, p_date);
  if coalesce((select asset_model from public.fin_settings where company_id = a.company_id), 'cost') <> 'revaluation' then
    raise exception 'نموذج إعادة التقييم غير مفعّل في إعدادات المنشأة (قرار المالك)'; end if;
  if fv < 0 then raise exception 'أدخل القيمة العادلة'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب مصدر القيمة العادلة (المقيّم المعتمد)'; end if;
  select * into g from public.asset_fig(p_asset);
  br := public.asset_branch(a.id);
  d := fv - g.nbv;
  if d > 0 then pl := least(d, a.reval_pl); oci := d - pl; else oci := -least(-d, a.reval_surplus); pl := d - oci; end if;
  ls := jsonb_build_array(jsonb_build_object('a', a.accum_account, 'd', g.acc, 'br', br), jsonb_build_object('a', '1795', 'd', g.imp, 'br', br),
                          jsonb_build_object('a', a.asset_account, 'c', g.acc + g.imp, 'br', br), public.jl_signed(a.asset_account, d, br));
  if oci <> 0 then ls := ls || jsonb_build_array(public.jl_signed('3400', -oci, br)); end if;
  if pl <> 0 then ls := ls || jsonb_build_array(public.jl_signed('5967', -pl, br)); end if;
  jid := public.post_journal(a.company_id, p_date, 'إعادة تقييم أصل ثابت — ' || a.name, 'asset', a.id, ls);
  update public.fixed_assets set cost = fv, acc_adj = acc_adj + g.acc, impaired = 0, reval_surplus = reval_surplus + oci, reval_pl = greatest(reval_pl - greatest(pl, 0), 0) + greatest(-pl, 0)
   where id = a.id;
  insert into public.asset_events(company_id, asset_id, kind, date, amount, detail, reason, entry_id)
  values (a.company_id, a.id, 'revalue', p_date, d, jsonb_build_object('fair_value', fv, 'nbv_before', g.nbv, 'oci', oci, 'pl', pl), btrim(p_reason), jid);
  return jid;
end $$;
revoke all on function public.asset_revalue(uuid, date, numeric, text) from public, anon;
grant execute on function public.asset_revalue(uuid, date, numeric, text) to authenticated;

-- sale or scrapping of the whole asset (0043) now on the carrying amount net of impairment, the surplus moved to retained earnings
-- (IAS 16 ¶41); a part of it (p_pct of 100) by asset_partial_dispose (IAS 16 ¶67–¶71)
create or replace function public.asset_dispose_part(p_id uuid, p_date date, p_pct numeric, p_amount numeric, p_account text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.fixed_assets; g record; p numeric := coalesce(p_pct, 0) / 100; amt numeric := round(coalesce(p_amount, 0), 2);
  cst numeric; acc numeric; imp numeric; sur numeric; bv numeric; gl numeric; br uuid; ls jsonb;
begin
  a := public.asset_guard(p_id, p_date);
  if p <= 0 or p > 1 then raise exception 'النسبة بين 0 و100'; end if;
  if amt < 0 then raise exception 'مبلغ البيع لا يكون سالباً'; end if;
  if amt > 0 and not public.is_cash_acc(a.company_id, p_account) then raise exception 'اختر الصندوق أو البنك المستلم'; end if;
  select * into g from public.asset_fig(p_id);
  cst := case when p = 1 then g.cost else round(g.cost * p, 2) end; acc := case when p = 1 then g.acc else round(g.acc * p, 2) end;
  imp := case when p = 1 then g.imp else round(g.imp * p, 2) end; sur := case when p = 1 then a.reval_surplus else round(a.reval_surplus * p, 2) end;
  bv := cst - acc - imp; gl := amt - bv; br := public.asset_branch(a.id);
  ls := jsonb_build_array(jsonb_build_object('a', a.accum_account, 'd', acc, 'br', br), jsonb_build_object('a', '1795', 'd', imp, 'br', br),
    jsonb_build_object('a', p_account, 'd', amt, 'br', br), jsonb_build_object('a', a.asset_account, 'c', cst, 'br', br),
    jsonb_build_object('a', '4900', 'c', greatest(gl, 0), 'br', br), jsonb_build_object('a', '5900', 'd', greatest(-gl, 0), 'br', br),
    jsonb_build_object('a', '3400', 'd', sur, 'br', br), jsonb_build_object('a', '3200', 'c', sur, 'br', br));
  perform public.post_journal(a.company_id, p_date, case when p = 1 then 'استبعاد أصل ثابت — ' else 'استبعاد جزئي لأصل ثابت — ' end || a.name, 'asset', a.id, ls);
  if p = 1 then
    update public.fixed_assets set status = 'disposed', disposed_on = p_date, disposal_amount = amt where id = p_id;
  else
    update public.fixed_assets set cost = cost - cst, acc_adj = acc_adj + acc, impaired = impaired - imp, reval_surplus = reval_surplus - sur,
      salvage = round(salvage * (1 - p), 2) where id = p_id;
    insert into public.asset_events(company_id, asset_id, kind, date, amount, detail)
    values (a.company_id, a.id, 'partial', p_date, cst, jsonb_build_object('pct', p_pct, 'proceeds', amt, 'book_value', bv, 'gain', gl));
  end if;
  return jsonb_build_object('book_value', bv, 'gain', gl);
end $$;
revoke all on function public.asset_dispose_part(uuid, date, numeric, numeric, text) from public, anon, authenticated;

create or replace function public.asset_dispose(p_id uuid, p_date date, p_amount numeric, p_account text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if exists(select 1 from public.fixed_assets where id = p_id and status <> 'active') then raise exception 'الأصل مستبعد مسبقاً'; end if;
  return public.asset_dispose_part(p_id, p_date, 100, p_amount, p_account);
end $$;
create or replace function public.asset_partial_dispose(p_id uuid, p_date date, p_pct numeric, p_amount numeric, p_account text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(p_pct, 0) >= 100 then raise exception 'للاستبعاد الكامل استخدم «بيع أو استبعاد»'; end if;
  return public.asset_dispose_part(p_id, p_date, p_pct, p_amount, p_account);
end $$;
revoke all on function public.asset_partial_dispose(uuid, date, numeric, numeric, text) from public, anon;
grant execute on function public.asset_partial_dispose(uuid, date, numeric, numeric, text) to authenticated;

-- an asset from a posted purchase bill line: the line's amount becomes its cost; a line booked to another account is moved to the asset
-- account (one reclassification entry); a line can become one asset only
create or replace function public.asset_from_bill_line(p_company uuid, p_line bigint, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare l public.purchase_bill_lines; b public.purchase_bills; aid uuid; acc text; c public.asset_categories; br uuid;
begin
  perform public.require_fin(p_company, 'je');
  select * into l from public.purchase_bill_lines where id = p_line;
  select * into b from public.purchase_bills where id = l.bill_id and company_id = p_company and status = 'posted';
  if b.id is null then raise exception 'سطر الفاتورة غير موجود'; end if;
  if exists(select 1 from public.fixed_assets where bill_line = p_line) then raise exception 'سُجّل أصل من هذا السطر مسبقا'; end if;
  if nullif(p_doc->>'category', '') is not null then select * into c from public.asset_categories where id = (p_doc->>'category')::uuid and company_id = p_company; end if;
  acc := coalesce(nullif(p_doc->>'asset_account', ''), c.asset_account, '1700');
  aid := public.asset_save(p_company, jsonb_build_object('name', coalesce(nullif(btrim(p_doc->>'name'), ''), 'أصل من الفاتورة ' || b.no), 'name_en', p_doc->>'name_en',
    'category', coalesce(c.name, p_doc->>'category_name'), 'acquire_date', b.date, 'cost', l.amount, 'salvage', coalesce((p_doc->>'salvage')::numeric, round(l.amount * coalesce(c.salvage_pct, 0) / 100, 2)),
    'life_months', coalesce((p_doc->>'life_months')::int, c.life_months, 60), 'asset_account', acc, 'note', 'الفاتورة ' || b.no));
  update public.fixed_assets set bill_line = p_line, category_id = c.id, method = coalesce(c.method, 'sl'), db_factor = coalesce(c.db_factor, 2),
    accum_account = coalesce(c.accum_account, accum_account), expense_account = coalesce(c.expense_account, expense_account),
    cost_center_id = coalesce(b.cost_center_id, cost_center_id) where id = aid;
  if l.account_code is not null and l.account_code <> acc then
    br := coalesce(public.asset_branch(aid), b.branch_id);
    perform public.post_journal(p_company, b.date, 'رسملة سطر فاتورة المورد ' || b.no || ' أصلا ثابتا', 'asset', aid,
      jsonb_build_array(jsonb_build_object('a', acc, 'd', l.amount, 'br', br), jsonb_build_object('a', l.account_code, 'c', l.amount, 'br', b.branch_id)));
  end if;
  insert into public.asset_events(company_id, asset_id, kind, date, amount, detail) values (p_company, aid, 'from_bill', b.date, l.amount, jsonb_build_object('bill', b.no, 'line', p_line));
  return aid;
end $$;
revoke all on function public.asset_from_bill_line(uuid, bigint, jsonb) from public, anon;
grant execute on function public.asset_from_bill_line(uuid, bigint, jsonb) to authenticated;

-- capital work in progress: costs gathered on 1780 against a capital budget, then capitalised into one asset (IAS 16 ¶16, ¶20)
create table if not exists public.cwip_projects (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null, name text not null check (length(btrim(name)) between 2 and 120),
  cost_center_id uuid references public.cost_centers(id) on delete set null,
  budget numeric(16,2) check (budget is null or budget >= 0),
  status text not null default 'open' check (status in ('open','capitalised','cancelled')),
  asset_id uuid references public.fixed_assets(id) on delete set null,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, no)
);
create table if not exists public.cwip_costs (
  id bigint generated always as identity primary key,
  project_id uuid not null references public.cwip_projects(id) on delete cascade,
  company_id uuid not null,
  date date not null, amount numeric(16,2) not null, memo text, bill_line bigint unique,
  entry_id uuid references public.journal_entries(id),
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists cwip_costs_p on public.cwip_costs(project_id);
do $$ declare t text; begin
  foreach t in array array['cwip_projects','cwip_costs'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t || '_read', t);
    execute format('create policy %I on public.%I for select using (company_id in (select public.perm_cos(''je'')) or company_id in (select public.perm_cos(''reports'')))', t || '_read', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $$;

create or replace function public.cwip_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare pid uuid := nullif(p_doc->>'id', '')::uuid;
begin
  perform public.require_fin(p_company, 'je');
  perform public.ensure_fingap_accounts(p_company);
  if nullif(p_doc->>'cc', '') is not null and not exists(select 1 from public.cost_centers where id = (p_doc->>'cc')::uuid and company_id = p_company) then raise exception 'مركز التكلفة غير موجود'; end if;
  if pid is null then
    insert into public.cwip_projects(company_id, no, name, cost_center_id, budget) values (p_company, public.next_doc_no(p_company, 'CW'), btrim(p_doc->>'name'),
      nullif(p_doc->>'cc', '')::uuid, nullif(p_doc->>'budget', '')::numeric) returning id into pid;
  else
    update public.cwip_projects set name = btrim(p_doc->>'name'), cost_center_id = nullif(p_doc->>'cc', '')::uuid, budget = nullif(p_doc->>'budget', '')::numeric
     where id = pid and company_id = p_company and status = 'open';
    if not found then raise exception 'المشروع غير موجود أو مغلق'; end if;
  end if;
  return pid;
end $$;
revoke all on function public.cwip_save(uuid, jsonb) from public, anon;
grant execute on function public.cwip_save(uuid, jsonb) to authenticated;

-- a cost on the project: p_doc = {date, amount, account (credited: cash/bank or another non-control account), memo} or {bill_line} to move
-- a posted purchase bill line onto the project
create or replace function public.cwip_add_cost(p_project uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare p public.cwip_projects; amt numeric; d date; acc text; jid uuid; l public.purchase_bill_lines; b public.purchase_bills; br uuid;
begin
  select * into p from public.cwip_projects where id = p_project for update;
  if not found or p.status <> 'open' then raise exception 'المشروع غير موجود أو مغلق'; end if;
  perform public.require_fin(p.company_id, 'je');
  perform public.ensure_fingap_accounts(p.company_id);
  br := (select branch_id from public.cost_centers where id = p.cost_center_id);
  if nullif(p_doc->>'bill_line', '') is not null then
    select * into l from public.purchase_bill_lines where id = (p_doc->>'bill_line')::bigint;
    select * into b from public.purchase_bills where id = l.bill_id and company_id = p.company_id and status = 'posted';
    if b.id is null then raise exception 'سطر الفاتورة غير موجود'; end if;
    if exists(select 1 from public.cwip_costs where bill_line = l.id) or exists(select 1 from public.fixed_assets where bill_line = l.id) then raise exception 'استُخدم هذا السطر مسبقا'; end if;
    amt := l.amount; d := b.date; acc := l.account_code;
  else
    amt := round((p_doc->>'amount')::numeric, 2); d := coalesce((p_doc->>'date')::date, public.riyadh_today()); acc := p_doc->>'account';
    if d > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  end if;
  if coalesce(amt, 0) <= 0 then raise exception 'أدخل مبلغاً أكبر من صفر'; end if;
  if acc = '1780' or not exists(select 1 from public.accounts where company_id = p.company_id and code = acc and not is_header) then raise exception 'اختر الحساب الدائن'; end if;
  jid := public.post_journal(p.company_id, d, 'مشروع تحت التنفيذ ' || p.no || ' — ' || coalesce(nullif(btrim(p_doc->>'memo'), ''), p.name), 'asset', null,
    jsonb_build_array(jsonb_build_object('a', '1780', 'd', amt, 'br', br), jsonb_build_object('a', acc, 'c', amt, 'br', coalesce(b.branch_id, br))));
  insert into public.cwip_costs(project_id, company_id, date, amount, memo, bill_line, entry_id)
  values (p.id, p.company_id, d, amt, coalesce(nullif(btrim(p_doc->>'memo'), ''), case when b.id is not null then 'الفاتورة ' || b.no end), l.id, jid);
  return jid;
end $$;
revoke all on function public.cwip_add_cost(uuid, jsonb) from public, anon;
grant execute on function public.cwip_add_cost(uuid, jsonb) to authenticated;

-- capitalise: one asset at the project's total cost (p_doc as asset_save + category), Dr asset / Cr 1780
create or replace function public.cwip_capitalise(p_project uuid, p_date date, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare p public.cwip_projects; tot numeric; aid uuid; c public.asset_categories; acc text; br uuid; jid uuid;
begin
  select * into p from public.cwip_projects where id = p_project for update;
  if not found or p.status <> 'open' then raise exception 'المشروع غير موجود أو مغلق'; end if;
  perform public.require_fin(p.company_id, 'je');
  select coalesce(sum(amount), 0) into tot from public.cwip_costs where project_id = p.id;
  if tot <= 0 then raise exception 'لا توجد تكاليف على المشروع'; end if;
  if p_date is null or p_date > public.riyadh_today() or p_date < (select max(date) from public.cwip_costs where project_id = p.id) then raise exception 'تاريخ الرسملة بعد آخر تكلفة ولا يكون في المستقبل'; end if;
  if nullif(p_doc->>'category', '') is not null then select * into c from public.asset_categories where id = (p_doc->>'category')::uuid and company_id = p.company_id; end if;
  acc := coalesce(nullif(p_doc->>'asset_account', ''), c.asset_account, '1700');
  aid := public.asset_save(p.company_id, jsonb_build_object('name', coalesce(nullif(btrim(p_doc->>'name'), ''), p.name), 'name_en', p_doc->>'name_en', 'category', c.name,
    'acquire_date', p_date, 'cost', tot, 'salvage', coalesce((p_doc->>'salvage')::numeric, round(tot * coalesce(c.salvage_pct, 0) / 100, 2)),
    'life_months', coalesce((p_doc->>'life_months')::int, c.life_months, 60), 'asset_account', acc, 'note', 'رسملة المشروع ' || p.no));
  update public.fixed_assets set category_id = c.id, method = coalesce(c.method, 'sl'), db_factor = coalesce(c.db_factor, 2),
    accum_account = coalesce(c.accum_account, accum_account), expense_account = coalesce(c.expense_account, expense_account), cost_center_id = p.cost_center_id where id = aid;
  br := public.asset_branch(aid);
  jid := public.post_journal(p.company_id, p_date, 'رسملة المشروع ' || p.no || ' — ' || p.name, 'asset', aid,
    jsonb_build_array(jsonb_build_object('a', acc, 'd', tot, 'br', br), jsonb_build_object('a', '1780', 'c', tot, 'br', (select branch_id from public.cost_centers where id = p.cost_center_id))));
  update public.cwip_projects set status = 'capitalised', asset_id = aid where id = p.id;
  insert into public.asset_events(company_id, asset_id, kind, date, amount, detail, entry_id) values (p.company_id, aid, 'capitalise', p_date, tot, jsonb_build_object('project', p.no), jid);
  return aid;
end $$;
revoke all on function public.cwip_capitalise(uuid, date, jsonb) from public, anon;
grant execute on function public.cwip_capitalise(uuid, date, jsonb) to authenticated;

-- the capital budget per project: spent, budget, left
create or replace function public.cwip_list(p_company uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not (public.fin_can(p_company, 'je') or public.fin_can(p_company, 'reports')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'no', p.no, 'name', p.name, 'cc', p.cost_center_id, 'budget', p.budget, 'status', p.status, 'asset', p.asset_id,
      'spent', coalesce((select sum(amount) from public.cwip_costs c where c.project_id = p.id), 0),
      'costs', coalesce((select jsonb_agg(jsonb_build_object('date', c.date, 'amount', c.amount, 'memo', c.memo) order by c.date, c.id) from public.cwip_costs c where c.project_id = p.id), '[]'))
      order by p.created_at desc), '[]') from public.cwip_projects p where p.company_id = p_company);
end $$;
revoke all on function public.cwip_list(uuid) from public, anon;
grant execute on function public.cwip_list(uuid) to authenticated;

-- transfer between branches / cost centres / custodians / locations with a log; a change of branch moves the asset's cost, depreciation and
-- impairment to the new branch in the books (one entry)
create or replace function public.asset_transfer(p_asset uuid, p_date date, p_doc jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare a public.fixed_assets; g record; b0 uuid; b1 uuid; ls jsonb;
begin
  a := public.asset_guard(p_asset, p_date);
  if nullif(p_doc->>'cc', '') is not null and not exists(select 1 from public.cost_centers where id = (p_doc->>'cc')::uuid and company_id = a.company_id) then raise exception 'مركز التكلفة غير موجود'; end if;
  if nullif(p_doc->>'custodian', '') is not null and not exists(select 1 from public.employees where id = (p_doc->>'custodian')::uuid and company_id = a.company_id) then raise exception 'الموظف غير موجود'; end if;
  b0 := public.asset_branch(a.id);
  update public.fixed_assets set cost_center_id = nullif(p_doc->>'cc', '')::uuid, custodian_id = nullif(p_doc->>'custodian', '')::uuid,
    location = nullif(btrim(p_doc->>'location'), '') where id = a.id;
  b1 := public.asset_branch(a.id);
  select * into g from public.asset_fig(p_asset);
  if b0 is distinct from b1 then
    ls := jsonb_build_array(jsonb_build_object('a', a.asset_account, 'd', g.cost, 'br', b1), jsonb_build_object('a', a.asset_account, 'c', g.cost, 'br', b0),
      jsonb_build_object('a', a.accum_account, 'd', g.acc, 'br', b0), jsonb_build_object('a', a.accum_account, 'c', g.acc, 'br', b1),
      jsonb_build_object('a', '1795', 'd', g.imp, 'br', b0), jsonb_build_object('a', '1795', 'c', g.imp, 'br', b1));
    perform public.post_journal(a.company_id, p_date, 'نقل أصل ثابت بين الفروع — ' || a.name, 'asset', a.id, ls);
  end if;
  insert into public.asset_events(company_id, asset_id, kind, date, detail, reason) values (a.company_id, a.id, 'transfer', p_date,
    jsonb_build_object('from', jsonb_build_object('cc', a.cost_center_id, 'custodian', a.custodian_id, 'location', a.location, 'branch', b0),
                       'to', jsonb_build_object('cc', nullif(p_doc->>'cc', ''), 'custodian', nullif(p_doc->>'custodian', ''), 'location', nullif(btrim(p_doc->>'location'), ''), 'branch', b1)),
    nullif(btrim(p_doc->>'reason'), ''));
end $$;
revoke all on function public.asset_transfer(uuid, date, jsonb) from public, anon;
grant execute on function public.asset_transfer(uuid, date, jsonb) to authenticated;

-- physical counts: scan each asset's label (its code) on a phone; the result lists found, missing, elsewhere and unknown labels
create table if not exists public.asset_counts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null, date date not null, title text check (title is null or length(title) <= 120),
  cost_center_id uuid references public.cost_centers(id) on delete set null,
  status text not null default 'open' check (status in ('open','closed')),
  unknown text[] not null default '{}',
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), closed_at timestamptz,
  unique (company_id, no)
);
create table if not exists public.asset_count_lines (
  count_id uuid not null references public.asset_counts(id) on delete cascade,
  asset_id uuid not null references public.fixed_assets(id) on delete cascade,
  company_id uuid not null,
  condition text not null default 'good' check (condition in ('good','damaged','idle')),
  location text check (location is null or length(location) <= 120),
  scanned_by uuid default auth.uid(), scanned_at timestamptz not null default now(),
  primary key (count_id, asset_id)
);
do $$ declare t text; begin
  foreach t in array array['asset_counts','asset_count_lines'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t || '_read', t);
    execute format('create policy %I on public.%I for select using (company_id in (select public.perm_cos(''je'')) or company_id in (select public.perm_cos(''reports'')))', t || '_read', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $$;

create or replace function public.asset_count_open(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  perform public.require_fin(p_company, 'je');
  insert into public.asset_counts(company_id, no, date, title, cost_center_id) values (p_company, public.next_doc_no(p_company, 'AC'), coalesce((p_doc->>'date')::date, public.riyadh_today()),
    nullif(btrim(p_doc->>'title'), ''), nullif(p_doc->>'cc', '')::uuid) returning id into cid;
  return cid;
end $$;
revoke all on function public.asset_count_open(uuid, jsonb) from public, anon;
grant execute on function public.asset_count_open(uuid, jsonb) to authenticated;

-- p_code: the asset's code from its label (or its id); returns the asset's name, or null for an unknown label (kept on the count)
create or replace function public.asset_count_scan(p_count uuid, p_code text, p_condition text default 'good', p_location text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.asset_counts; a public.fixed_assets; k text := btrim(coalesce(p_code, ''));
begin
  select * into c from public.asset_counts where id = p_count;
  if not found then raise exception 'الجرد غير موجود'; end if;
  perform public.require_fin(c.company_id, 'je');
  if c.status <> 'open' then raise exception 'الجرد مغلق'; end if;
  if k = '' then raise exception 'امسح الملصق أو اكتب رمز الأصل'; end if;
  k := regexp_replace(k, '^.*[#/]', '');                        -- a label may carry a link: the code is its last part
  select * into a from public.fixed_assets where company_id = c.company_id and (code = k or id::text = k) and status = 'active';
  if not found then
    update public.asset_counts set unknown = case when k = any(unknown) then unknown else unknown || k end where id = c.id;
    return jsonb_build_object('found', false, 'code', k);
  end if;
  insert into public.asset_count_lines(count_id, asset_id, company_id, condition, location) values (c.id, a.id, c.company_id, coalesce(p_condition, 'good'), nullif(btrim(p_location), ''))
  on conflict (count_id, asset_id) do update set condition = excluded.condition, location = excluded.location, scanned_at = now(), scanned_by = (select auth.uid());
  return jsonb_build_object('found', true, 'code', a.code, 'name', a.name, 'expected_location', a.location);
end $$;
revoke all on function public.asset_count_scan(uuid, text, text, text) from public, anon;
grant execute on function public.asset_count_scan(uuid, text, text, text) to authenticated;

create or replace function public.asset_count_result(p_count uuid, p_close boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.asset_counts; r jsonb;
begin
  select * into c from public.asset_counts where id = p_count;
  if not found then raise exception 'الجرد غير موجود'; end if;
  if not (public.fin_can(c.company_id, 'je') or public.fin_can(c.company_id, 'reports')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select jsonb_build_object('no', c.no, 'date', c.date, 'status', c.status, 'unknown', to_jsonb(c.unknown),
    'rows', coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'code', f.code, 'name', f.name, 'location', f.location, 'found_at', l.location, 'condition', l.condition,
      'state', case when l.asset_id is null then 'missing' when l.location is not null and f.location is not null and lower(l.location) <> lower(f.location) then 'moved' else 'found' end)
      order by f.code), '[]')) into r
    from public.fixed_assets f left join public.asset_count_lines l on l.count_id = c.id and l.asset_id = f.id
   where f.company_id = c.company_id and f.status = 'active' and (c.cost_center_id is null or f.cost_center_id = c.cost_center_id or l.asset_id is not null);
  if p_close then
    perform public.require_fin(c.company_id, 'je');
    update public.asset_counts set status = 'closed', closed_at = now() where id = c.id and status = 'open';
  end if;
  return r;
end $$;
revoke all on function public.asset_count_result(uuid, boolean) from public, anon;
grant execute on function public.asset_count_result(uuid, boolean) to authenticated;

-- right-of-use assets: impairment of a lease's asset (IAS 36 applies to them, IFRS 16 ¶33); later months depreciate what is left
alter table public.leases add column if not exists impaired numeric(14,2) not null default 0;
create or replace function public.lease_impair(p_lease uuid, p_date date, p_amount numeric, p_reason text) returns uuid
language plpgsql security definer set search_path = public as $$
declare l public.leases; done numeric; amt numeric := round(coalesce(p_amount, 0), 2); jid uuid;
begin
  select * into l from public.leases where id = p_lease for update;
  if not found then raise exception 'العقد غير موجود'; end if;
  perform public.require_fin(l.company_id, 'jepost');
  if l.status <> 'active' or l.exempt then raise exception 'العقد غير قائم أو معفى'; end if;
  if p_date is null or p_date > public.riyadh_today() or p_date < l.start_date then raise exception 'التاريخ غير صحيح'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب الهبوط والقيمة القابلة للاسترداد'; end if;
  perform public.ensure_fingap_accounts(l.company_id);
  select coalesce(sum(amount), 0) into done from public.lease_postings where lease_id = l.id and kind = 'month';
  if amt <= 0 or amt > l.rou0 - done - l.impaired + 0.001 then raise exception 'الهبوط بين صفر والقيمة الدفترية (%)', l.rou0 - done - l.impaired; end if;
  jid := public.post_journal(l.company_id, p_date, 'هبوط قيمة أصل حق الاستخدام — ' || l.no, 'lease', l.id,
    jsonb_build_array(jsonb_build_object('a', '5967', 'd', amt, 'cc', l.cost_center_id), jsonb_build_object('a', '1759', 'c', amt)));
  update public.leases set impaired = impaired + amt where id = l.id;
  return jid;
end $$;
revoke all on function public.lease_impair(uuid, date, numeric, text) from public, anon;
grant execute on function public.lease_impair(uuid, date, numeric, text) to authenticated;

create or replace function public.lease_run(p_company uuid, p_through date) returns integer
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
      dep := case when s.m = l.months then l.rou0 - l.impaired - done
                  when l.impaired = 0 then round(l.rou0 / l.months, 2)
                  else round((l.rou0 - l.impaired - done) / (l.months - s.m + 1), 2) end;     -- 0286: after an impairment, what is left over the months left
      lines := jsonb_build_array(jsonb_build_object('a', '5650', 'd', dep, 'cc', l.cost_center_id), jsonb_build_object('a', '1759', 'c', dep));
      if s.interest > 0 then lines := lines || jsonb_build_array(jsonb_build_object('a', '5810', 'd', s.interest, 'cc', l.cost_center_id), jsonb_build_object('a', '2650', 'c', s.interest)); end if;
      jid := public.post_journal(p_company, per, 'عقد إيجار ' || l.no || ' — الشهر ' || s.m, 'lease', l.id, lines);
      insert into public.lease_postings(lease_id, company_id, m, kind, amount, entry_id) values (l.id, p_company, s.m, 'month', dep, jid);
      n := n + 1;
    end loop;
  end loop;
  return n;
end $$;

-- the carrying amount of a right-of-use asset is net of its impairment (lease_end and lease_remeasure read it here)
create or replace function public.lease_balances(p_company uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform public.require_fin(p_company, 'je');
  return coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'liability', case when l.exempt or l.status = 'ended' then 0 else
      l.liability0 + coalesce((select sum(s.interest) from public.lease_schedule(l.payment, l.every_months, l.months, l.rate_pct, l.advance, l.cont) s where s.m > 0 and exists(select 1 from public.lease_postings x where x.lease_id = l.id and x.kind = 'month' and x.m = s.m)), 0)
      - coalesce((select sum(x.amount) from public.lease_postings x where x.lease_id = l.id and x.kind = 'pay'), 0) end,
    'carrying', case when l.exempt or l.status = 'ended' then 0 else l.rou0 - l.impaired - coalesce((select sum(x.amount) from public.lease_postings x where x.lease_id = l.id and x.kind = 'month'), 0) end,
    'months_done', (select count(*) from public.lease_postings x where x.lease_id = l.id and x.kind = 'month'),
    'paid', (select coalesce(jsonb_agg(x.m order by x.m), '[]') from public.lease_postings x where x.lease_id = l.id and x.kind = 'pay')))
    from public.leases l where l.company_id = p_company and l.status <> 'draft'), '[]');
end $function$;


-- ---------- 9. gap «budget on the company's fiscal year, commitments, revisions, branch and dimension budgets» ----------
-- Budgets stay monthly per calendar month (0043); the check now sums the 12 months of the FISCAL year that holds the date (fy_end_month,
-- 0211) and the actual spend of the same dates. Open approved purchase orders not yet billed are the commitment (encumbrance, as in
-- Oracle / SAP): always reported, and counted as consumed when the company turns «budget_encumbrance» on.
create or replace function public.fy_bounds(p_company uuid, p_date date, out fy_from date, out fy_to date)
language plpgsql stable security definer set search_path = public as $$
declare e int := coalesce((select fy_end_month from public.companies where id = p_company), 12); ye int;
begin
  if e not between 1 and 12 then e := 12; end if;
  ye := extract(year from p_date)::int + case when extract(month from p_date) > e then 1 else 0 end;
  fy_to := (make_date(ye, e, 1) + interval '1 month - 1 day')::date;
  fy_from := (fy_to - interval '1 year' + interval '1 day')::date;
  if extract(day from fy_from) <> 1 then fy_from := date_trunc('month', fy_from + 1)::date; end if;
end $$;
revoke all on function public.fy_bounds(uuid, date) from public, anon, authenticated;

create or replace function public.budget_committed(p_company uuid, p_cc uuid, p_account text, p_from date, p_to date) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(round(l.amount * (1 - least(coalesce(l.billed, 0) / nullif(l.qty, 0), 1)), 2)), 0)
    from public.purchase_orders o join public.purchase_order_lines l on l.order_id = o.id
    join public.accounts ac on ac.company_id = o.company_id and ac.code = l.account_code and ac.type = 'exp'
   where o.company_id = p_company and o.status = 'open' and coalesce(o.appr, 'approved') = 'approved' and o.date between p_from and p_to
     and (p_account is null or l.account_code = p_account) and (p_cc is null or o.cost_center_id = p_cc)
$$;
revoke all on function public.budget_committed(uuid, uuid, text, date, date) from public, anon, authenticated;

create or replace function public.budget_position(p_company uuid, p_cc uuid, p_account text, p_amount numeric, p_date date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d date := coalesce(p_date, current_date); f record; v_cc uuid; b numeric; a numeric; cm numeric; enc boolean;
begin
  select * into f from public.fy_bounds(p_company, d);
  -- a cost center with its own budget in the fiscal year, else the company-wide budget
  v_cc := case when p_cc is not null and exists(select 1 from public.budgets where company_id = p_company and year in (extract(year from f.fy_from), extract(year from f.fy_to)) and cost_center_id = p_cc) then p_cc end;
  select sum(m.v) into b from public.budgets bu join public.accounts ac on ac.company_id = bu.company_id and ac.code = bu.account_code
    cross join lateral unnest(bu.months) with ordinality m(v, i)
   where bu.company_id = p_company and bu.year in (extract(year from f.fy_from), extract(year from f.fy_to)) and bu.cost_center_id is not distinct from v_cc and ac.type = 'exp'
     and (p_account is null or bu.account_code = p_account) and make_date(bu.year, m.i::int, 1) between f.fy_from and f.fy_to;
  if coalesce(b, 0) = 0 then return jsonb_build_object('has', false); end if;
  select coalesce(sum(l.debit - l.credit), 0) into a from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
    join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
   where l.company_id = p_company and ac.type = 'exp' and (p_account is null or l.account_code = p_account)
     and (v_cc is null or l.cost_center_id = v_cc) and e.date between f.fy_from and f.fy_to;
  cm := public.budget_committed(p_company, v_cc, p_account, f.fy_from, f.fy_to);
  enc := coalesce((select budget_encumbrance from public.fin_settings where company_id = p_company), false);
  return jsonb_build_object('has', true, 'year', extract(year from f.fy_to), 'fy_from', f.fy_from, 'fy_to', f.fy_to, 'budget', b, 'actual', a, 'committed', cm, 'encumbrance', enc,
    'amount', coalesce(p_amount, 0), 'after', a + case when enc then cm else 0 end + coalesce(p_amount, 0),
    'remaining', b - a - case when enc then cm else 0 end, 'over', a + case when enc then cm else 0 end + coalesce(p_amount, 0) > b,
    'scope', case when p_account is null then 'all' else p_account end, 'cc', (select name from public.cost_centers where id = v_cc));
end $$;

-- the budget against actual and commitments of a fiscal year, per account and cost centre (the control screen)
create or replace function public.budget_control(p_company uuid, p_date date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare f record;
begin
  if not (public.fin_can(p_company, 'reports') or public.fin_can(p_company, 'coa')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.need_all_branches(p_company);
  select * into f from public.fy_bounds(p_company, coalesce(p_date, public.riyadh_today()));
  return jsonb_build_object('fy_from', f.fy_from, 'fy_to', f.fy_to, 'rows', coalesce((select jsonb_agg(z order by z->>'account', z->>'cc') from (
    select jsonb_build_object('account', k.account_code, 'name', ac.name, 'cc', k.cost_center_id, 'budget', k.b,
      'actual', coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
                           where l.company_id = p_company and l.account_code = k.account_code and (k.cost_center_id is null or l.cost_center_id = k.cost_center_id)
                             and e.date between f.fy_from and f.fy_to), 0),
      'committed', public.budget_committed(p_company, k.cost_center_id, k.account_code, f.fy_from, f.fy_to)) z
    from (select bu.account_code, bu.cost_center_id, sum(m.v) b from public.budgets bu cross join lateral unnest(bu.months) with ordinality m(v, i)
           where bu.company_id = p_company and bu.year in (extract(year from f.fy_from), extract(year from f.fy_to)) and make_date(bu.year, m.i::int, 1) between f.fy_from and f.fy_to
           group by 1, 2) k join public.accounts ac on ac.company_id = p_company and ac.code = k.account_code) q), '[]'),
    'encumbrance', coalesce((select budget_encumbrance from public.fin_settings where company_id = p_company), false));
end $$;
revoke all on function public.budget_control(uuid, date) from public, anon;
grant execute on function public.budget_control(uuid, date) to authenticated;

-- revisions and transfers between budget lines, each approved by someone other than its requester (the owner may approve his own)
create table if not exists public.budget_revisions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  year int not null check (year between 2000 and 2100), month int not null check (month between 1 and 12),
  kind text not null check (kind in ('transfer','increase','decrease')),
  from_account text, from_cc uuid references public.cost_centers(id) on delete set null,
  to_account text, to_cc uuid references public.cost_centers(id) on delete set null,
  amount numeric(14,2) not null check (amount > 0),
  reason text not null check (length(btrim(reason)) between 3 and 300),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  requested_by uuid default auth.uid(), requested_at timestamptz not null default now(),
  decided_by uuid, decided_at timestamptz, note text,
  check ((kind = 'increase' or from_account is not null) and (kind = 'decrease' or to_account is not null))
);
alter table public.budget_revisions enable row level security;
drop policy if exists budget_revisions_read on public.budget_revisions;
create policy budget_revisions_read on public.budget_revisions for select using (company_id in (select public.perm_cos('coa')) or company_id in (select public.perm_cos('reports')));
revoke all on public.budget_revisions from public, anon, authenticated;
grant select on public.budget_revisions to authenticated;

create or replace function public.budget_revise(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare id_ uuid; k text := p_doc->>'kind';
begin
  perform public.require_fin(p_company, 'coa');
  if k in ('transfer','decrease') and not exists(select 1 from public.accounts where company_id = p_company and code = p_doc->>'from_account' and type = 'exp') then raise exception 'اختر حساب المصروف المنقول منه'; end if;
  if k in ('transfer','increase') and not exists(select 1 from public.accounts where company_id = p_company and code = p_doc->>'to_account' and type = 'exp' and not is_header) then raise exception 'اختر حساب المصروف المنقول إليه'; end if;
  if nullif(p_doc->>'from_cc', '') is not null and not exists(select 1 from public.cost_centers where id = (p_doc->>'from_cc')::uuid and company_id = p_company)
     or nullif(p_doc->>'to_cc', '') is not null and not exists(select 1 from public.cost_centers where id = (p_doc->>'to_cc')::uuid and company_id = p_company) then raise exception 'مركز التكلفة غير موجود'; end if;
  insert into public.budget_revisions(company_id, year, month, kind, from_account, from_cc, to_account, to_cc, amount, reason)
  values (p_company, (p_doc->>'year')::int, (p_doc->>'month')::int, k, case when k <> 'increase' then p_doc->>'from_account' end, case when k <> 'increase' then nullif(p_doc->>'from_cc', '')::uuid end,
          case when k <> 'decrease' then p_doc->>'to_account' end, case when k <> 'decrease' then nullif(p_doc->>'to_cc', '')::uuid end, round((p_doc->>'amount')::numeric, 2), btrim(p_doc->>'reason'))
  returning id into id_;
  return id_;
end $$;
revoke all on function public.budget_revise(uuid, jsonb) from public, anon;
grant execute on function public.budget_revise(uuid, jsonb) to authenticated;

create or replace function public.budget_revision_decide(p_id uuid, p_ok boolean, p_note text default null) returns text
language plpgsql security definer set search_path = public as $$
declare r public.budget_revisions; cur numeric;
begin
  select * into r from public.budget_revisions where id = p_id for update;
  if not found then raise exception 'الطلب غير موجود'; end if;
  if not public.has_role(r.company_id, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'pending' then raise exception 'بُتّ في الطلب مسبقا'; end if;
  if r.requested_by = (select auth.uid()) and not public.has_role(r.company_id, array['owner']) then raise exception 'لا تعتمد طلبا قدمته بنفسك'; end if;
  if not p_ok and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  if p_ok then
    if r.kind in ('transfer','decrease') then
      select months[r.month] into cur from public.budgets where company_id = r.company_id and year = r.year and account_code = r.from_account and cost_center_id is not distinct from r.from_cc for update;
      if coalesce(cur, 0) < r.amount then raise exception 'موازنة الشهر في البند المنقول منه أقل من المبلغ (%)', coalesce(cur, 0); end if;
      update public.budgets set months[r.month] = months[r.month] - r.amount
       where company_id = r.company_id and year = r.year and account_code = r.from_account and cost_center_id is not distinct from r.from_cc;
    end if;
    if r.kind in ('transfer','increase') then
      insert into public.budgets(company_id, year, account_code, cost_center_id, months) values (r.company_id, r.year, r.to_account, r.to_cc, array_fill(0::numeric, array[12]))
      on conflict do nothing;
      update public.budgets set months[r.month] = months[r.month] + r.amount
       where company_id = r.company_id and year = r.year and account_code = r.to_account and cost_center_id is not distinct from r.to_cc;
    end if;
  end if;
  update public.budget_revisions set status = case when p_ok then 'approved' else 'rejected' end, decided_by = (select auth.uid()), decided_at = now(),
    note = nullif(btrim(p_note), '') where id = p_id;
  return case when p_ok then 'approved' else 'rejected' end;
end $$;
revoke all on function public.budget_revision_decide(uuid, boolean, text) from public, anon;
grant execute on function public.budget_revision_decide(uuid, boolean, text) to authenticated;

-- a branch's budget = the budgets of its branch's cost centres; its actual = expense lines of the branch (0272)
create or replace function public.budget_by_branch(p_company uuid, p_year int) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'reports');
  return (select coalesce(jsonb_agg(jsonb_build_object('branch', b.id, 'code', b.code, 'name', b.name,
      'budget', coalesce((select sum((select sum(v) from unnest(bu.months) v)) from public.budgets bu join public.cost_centers c on c.id = bu.cost_center_id
                           join public.accounts ac on ac.company_id = bu.company_id and ac.code = bu.account_code where bu.company_id = p_company and bu.year = p_year and c.branch_id = b.id and ac.type = 'exp'), 0),
      'actual', coalesce((select sum(l.debit - l.credit) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id
                           join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
                          where l.branch_id = b.id and ac.type = 'exp' and e.date between make_date(p_year, 1, 1) and make_date(p_year, 12, 31)), 0)) order by b.code), '[]')
    from public.branches b where b.company_id = p_company and (public.jl_scope(p_company) is null or b.id = any(public.jl_scope(p_company))));
end $$;
revoke all on function public.budget_by_branch(uuid, int) from public, anon;
grant execute on function public.budget_by_branch(uuid, int) to authenticated;

-- budgets per value of an analytic dimension (0197): a project, a product line, a region…
create table if not exists public.dim_budgets (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  year int not null check (year between 2000 and 2100), slot int not null check (slot between 1 and 10),
  value_id uuid not null references public.analytic_values(id) on delete cascade,
  account_code text, months numeric(14,2)[] not null check (array_length(months, 1) = 12),
  unique (company_id, year, slot, value_id, account_code)
);
alter table public.dim_budgets enable row level security;
drop policy if exists dim_budgets_read on public.dim_budgets;
create policy dim_budgets_read on public.dim_budgets for select using (company_id in (select public.perm_cos('coa')) or company_id in (select public.perm_cos('reports')));
revoke all on public.dim_budgets from public, anon, authenticated;
grant select on public.dim_budgets to authenticated;

-- p_rows = [{"value": id, "a": code or null (all expenses), "m": [12]}] replaces the year's budget of that dimension
create or replace function public.dim_budget_save(p_company uuid, p_year int, p_slot int, p_rows jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare r jsonb; n int := 0;
begin
  perform public.require_fin(p_company, 'coa');
  delete from public.dim_budgets where company_id = p_company and year = p_year and slot = p_slot;
  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]')) loop
    if not exists(select 1 from public.analytic_values where id = (r->>'value')::uuid and company_id = p_company and slot = p_slot) then raise exception 'القيمة لا تخص هذا البعد'; end if;
    if nullif(r->>'a', '') is not null and not exists(select 1 from public.accounts where company_id = p_company and code = r->>'a' and type = 'exp') then raise exception 'الحساب % ليس مصروفا', r->>'a'; end if;
    if jsonb_array_length(r->'m') <> 12 then raise exception 'اثنا عشر شهرا لكل سطر'; end if;
    insert into public.dim_budgets(company_id, year, slot, value_id, account_code, months)
    values (p_company, p_year, p_slot, (r->>'value')::uuid, nullif(r->>'a', ''), array(select round(coalesce(nullif(x, '')::numeric, 0), 2) from jsonb_array_elements_text(r->'m') x));
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public.dim_budget_save(uuid, int, int, jsonb) from public, anon;
grant execute on function public.dim_budget_save(uuid, int, int, jsonb) to authenticated;

create or replace function public.dim_budget_report(p_company uuid, p_year int, p_slot int, p_to_month int default 12) returns jsonb
language plpgsql security definer set search_path = public as $$
declare tm int := least(greatest(coalesce(p_to_month, 12), 1), 12);
begin
  perform public.require_fin(p_company, 'reports');
  perform public.need_all_branches(p_company);
  return (select coalesce(jsonb_agg(jsonb_build_object('value', v.id, 'code', v.code, 'name', v.name, 'account', b.account_code,
      'budget', (select sum(x) from unnest(b.months[1:tm]) x),
      'actual', coalesce((select sum(l.debit - l.credit) from public.journal_line_dims d join public.journal_lines l on l.id = d.line_id
                            join public.journal_entries e on e.id = l.entry_id join public.accounts ac on ac.company_id = l.company_id and ac.code = l.account_code
                           where d.company_id = p_company and ac.type = 'exp' and (b.account_code is null or l.account_code = b.account_code)
                             and (case p_slot when 1 then d.d1 when 2 then d.d2 when 3 then d.d3 when 4 then d.d4 when 5 then d.d5 when 6 then d.d6 when 7 then d.d7
                                  when 8 then d.d8 when 9 then d.d9 else d.d10 end) = v.id
                             and e.date between make_date(p_year, 1, 1) and (make_date(p_year, tm, 1) + interval '1 month - 1 day')::date), 0)) order by v.code, b.account_code nulls first), '[]')
    from public.dim_budgets b join public.analytic_values v on v.id = b.value_id where b.company_id = p_company and b.year = p_year and b.slot = p_slot);
end $$;
revoke all on function public.dim_budget_report(uuid, int, int, int) from public, anon;
grant execute on function public.dim_budget_report(uuid, int, int, int) to authenticated;

-- ---------- 10. gap «period close per module» (soft close: sales, purchases, inventory, payroll, bank before the general ledger) ----------
create table if not exists public.module_locks (
  company_id uuid not null references public.companies(id) on delete cascade,
  module text not null check (module in ('sales','purch','stock','payroll','bank')),
  through date not null,
  by_user uuid default auth.uid(), at timestamptz not null default now(),
  primary key (company_id, module)
);
alter table public.module_locks enable row level security;
drop policy if exists module_locks_read on public.module_locks;
create policy module_locks_read on public.module_locks for select using (company_id in (select public.perm_cos('reports')) or company_id in (select public.perm_cos('je'))
  or company_id in (select public.role_cos(array['owner','admin','finance'])));
revoke all on public.module_locks from public, anon, authenticated;
grant select on public.module_locks to authenticated;
alter table public.period_locks add column if not exists module text;

create or replace function public.je_module(p_source text) returns text[] language sql immutable as $$
  select case
    when p_source in ('sales','sales_return','receipt','pos','loyalty','giftcard','deferred') then array['sales']
    when p_source in ('purchase','purchase_return','payment','landed','wht') then array['purch']
    when p_source = 'netting' then array['sales','purch']
    when p_source in ('stock','production','inv_wd') then array['stock']
    when p_source in ('payroll','payroll_pay','advance','expense','trip','leave_prov','eos_prov') then array['payroll']
    when p_source in ('bank','cheque') then array['bank']
    else '{}'::text[] end
$$;

-- an entry of a closed module (its documents) is refused; the general ledger's own adjustments (manual, reversals, provisions) still pass
create or replace function public.je_module_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare m record;
begin
  for m in select k.module, k.through from public.module_locks k where k.company_id = new.company_id and k.module = any(public.je_module(new.source)) and new.date <= k.through loop
    raise exception 'وحدة % مقفلة حتى %: لا يُسجّل فيها مستند بتاريخ قبل ذلك', m.module, m.through using errcode = '22023';
  end loop;
  return new;
end $$;
revoke all on function public.je_module_guard() from public, anon, authenticated;
drop trigger if exists je_module_guard on public.journal_entries;
create trigger je_module_guard before insert on public.journal_entries for each row execute function public.je_module_guard();

-- close (later date) by owner/admin/finance; reopen (earlier date or none) by the owner with a reason; both logged in period_locks
create or replace function public.module_lock_set(p_company uuid, p_module text, p_through date, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare cur date;
begin
  if not public.has_role(p_company, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_module not in ('sales','purch','stock','payroll','bank') then raise exception 'وحدة غير معروفة'; end if;
  select through into cur from public.module_locks where company_id = p_company and module = p_module;
  if p_through is not null and p_through >= public.riyadh_today() then raise exception 'الإقفال لتاريخ مضى'; end if;
  if p_through is null or p_through < coalesce(cur, '0001-01-01') then
    if not public.has_role(p_company, array['owner']) then raise exception 'إعادة الفتح للمالك فقط' using errcode = '42501'; end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب إعادة الفتح'; end if;
  end if;
  if p_through is null then delete from public.module_locks where company_id = p_company and module = p_module;
  else insert into public.module_locks(company_id, module, through) values (p_company, p_module, p_through)
       on conflict (company_id, module) do update set through = excluded.through, by_user = (select auth.uid()), at = now(); end if;
  insert into public.period_locks(company_id, action, through, previous, reason, module)
  values (p_company, case when p_through is null or p_through < coalesce(cur, '0001-01-01') then 'reopen' else 'close' end, p_through, cur, nullif(btrim(p_reason), ''), p_module);
end $$;
revoke all on function public.module_lock_set(uuid, text, date, text) from public, anon;
grant execute on function public.module_lock_set(uuid, text, date, text) to authenticated;

-- ---------- 11. gap «a configurable close checklist with owners, and balance-sheet account reconciliations» ----------
create table if not exists public.close_tasks (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(btrim(title)) between 2 and 150),
  owner_id uuid, due_day int not null default 5 check (due_day between 1 and 28),       -- day of the following month
  needs_review boolean not null default true, active boolean not null default true, sort int not null default 0,
  created_at timestamptz not null default now()
);
create table if not exists public.close_task_marks (
  task_id uuid not null references public.close_tasks(id) on delete cascade,
  company_id uuid not null, month date not null check (month = date_trunc('month', month)::date),
  done_by uuid, done_at timestamptz, note text check (note is null or length(note) <= 500),
  reviewed_by uuid, reviewed_at timestamptz,
  primary key (task_id, month)
);
create table if not exists public.acct_recons (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  month date not null check (month = date_trunc('month', month)::date),
  account_code text not null,
  gl_balance numeric(16,2) not null, sub_balance numeric(16,2) not null,
  note text check (note is null or length(note) <= 1000),
  prepared_by uuid default auth.uid(), prepared_at timestamptz not null default now(),
  reviewed_by uuid, reviewed_at timestamptz,
  unique (company_id, month, account_code)
);
do $$ declare t text; begin
  foreach t in array array['close_tasks','close_task_marks','acct_recons'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t || '_read', t);
    execute format('create policy %I on public.%I for select using (company_id in (select public.perm_cos(''je'')) or company_id in (select public.perm_cos(''reports'')))', t || '_read', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $$;

create or replace function public.close_task_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare tid uuid := nullif(p_doc->>'id', '')::uuid; ow uuid := nullif(p_doc->>'owner', '')::uuid;
begin
  if not public.has_role(p_company, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if ow is not null and not exists(select 1 from public.members where company_id = p_company and user_id = ow) then raise exception 'المسؤول ليس من مستخدمي المنشأة'; end if;
  if tid is null then
    insert into public.close_tasks(company_id, title, owner_id, due_day, needs_review, sort) values (p_company, btrim(p_doc->>'title'), ow, coalesce((p_doc->>'due_day')::int, 5),
      coalesce((p_doc->>'needs_review')::boolean, true), coalesce((p_doc->>'sort')::int, 0)) returning id into tid;
  else
    update public.close_tasks set title = btrim(p_doc->>'title'), owner_id = ow, due_day = coalesce((p_doc->>'due_day')::int, due_day),
      needs_review = coalesce((p_doc->>'needs_review')::boolean, needs_review), active = coalesce((p_doc->>'active')::boolean, active), sort = coalesce((p_doc->>'sort')::int, sort)
     where id = tid and company_id = p_company;
    if not found then raise exception 'المهمة غير موجودة'; end if;
  end if;
  return tid;
end $$;
revoke all on function public.close_task_save(uuid, jsonb) from public, anon;
grant execute on function public.close_task_save(uuid, jsonb) to authenticated;

-- p_action: done (its owner or a finance manager), undo (the one who did it or a manager, before review), review (a manager, not the doer)
create or replace function public.close_task_mark(p_task uuid, p_month date, p_action text, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare t public.close_tasks; m date := date_trunc('month', p_month)::date; k public.close_task_marks; mgr boolean; me uuid := (select auth.uid());
begin
  select * into t from public.close_tasks where id = p_task;
  if not found then raise exception 'المهمة غير موجودة'; end if;
  mgr := public.has_role(t.company_id, array['owner','admin','finance']);
  if not (mgr or (t.owner_id = me and public.fin_can(t.company_id, 'je'))) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into k from public.close_task_marks where task_id = p_task and month = m for update;
  if p_action = 'done' then
    insert into public.close_task_marks(task_id, company_id, month, done_by, done_at, note) values (p_task, t.company_id, m, me, now(), nullif(btrim(p_note), ''))
    on conflict (task_id, month) do update set done_by = me, done_at = now(), note = coalesce(nullif(btrim(p_note), ''), close_task_marks.note), reviewed_by = null, reviewed_at = null;
  elsif p_action = 'undo' then
    if k.done_by is null then raise exception 'المهمة لم تُنجز'; end if;
    if k.reviewed_by is not null and not mgr then raise exception 'رُوجعت المهمة'; end if;
    if k.done_by <> me and not mgr then raise exception 'غير مصرح' using errcode = '42501'; end if;
    delete from public.close_task_marks where task_id = p_task and month = m;
  elsif p_action = 'review' then
    if not mgr then raise exception 'المراجعة للمدير المالي أو المالك' using errcode = '42501'; end if;
    if k.done_by is null then raise exception 'المهمة لم تُنجز'; end if;
    if k.done_by = me and not public.has_role(t.company_id, array['owner']) then raise exception 'لا تراجع ما أنجزته بنفسك'; end if;
    update public.close_task_marks set reviewed_by = me, reviewed_at = now() where task_id = p_task and month = m;
  else raise exception 'إجراء غير معروف'; end if;
end $$;
revoke all on function public.close_task_mark(uuid, date, text, text) from public, anon;
grant execute on function public.close_task_mark(uuid, date, text, text) to authenticated;

-- a balance-sheet account reconciled at a month end: the ledger balance is read, the supporting balance (statement, schedule) entered,
-- the difference explained; a second person reviews it
create or replace function public.acct_recon_prepare(p_company uuid, p_month date, p_account text, p_sub numeric, p_note text) returns uuid
language plpgsql security definer set search_path = public as $$
declare m date := date_trunc('month', p_month)::date; gl numeric; id_ uuid; tp text;
begin
  perform public.require_fin(p_company, 'je');
  perform public.need_all_branches(p_company);
  select type into tp from public.accounts where company_id = p_company and code = p_account and not is_header;
  if tp is null or tp not in ('asset','liab','equity') then raise exception 'اختر حساب ميزانية'; end if;
  if m >= date_trunc('month', public.riyadh_today())::date then raise exception 'الشهر لم ينته بعد'; end if;
  select coalesce(sum(l.debit - l.credit), 0) * case when tp = 'asset' then 1 else -1 end into gl from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
   where l.company_id = p_company and l.account_code = p_account and e.date <= (m + interval '1 month - 1 day')::date;
  if abs(gl - coalesce(p_sub, 0)) >= 0.01 and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اشرح الفرق بين الرصيدين'; end if;
  insert into public.acct_recons(company_id, month, account_code, gl_balance, sub_balance, note) values (p_company, m, p_account, gl, round(coalesce(p_sub, 0), 2), nullif(btrim(p_note), ''))
  on conflict (company_id, month, account_code) do update set gl_balance = excluded.gl_balance, sub_balance = excluded.sub_balance, note = excluded.note,
    prepared_by = (select auth.uid()), prepared_at = now(), reviewed_by = null, reviewed_at = null
  returning id into id_;
  return id_;
end $$;
revoke all on function public.acct_recon_prepare(uuid, date, text, numeric, text) from public, anon;
grant execute on function public.acct_recon_prepare(uuid, date, text, numeric, text) to authenticated;

create or replace function public.acct_recon_review(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r public.acct_recons;
begin
  select * into r from public.acct_recons where id = p_id for update;
  if not found then raise exception 'التسوية غير موجودة'; end if;
  if not public.has_role(r.company_id, array['owner','admin','finance']) then raise exception 'المراجعة للمدير المالي أو المالك' using errcode = '42501'; end if;
  if r.prepared_by = (select auth.uid()) and not public.has_role(r.company_id, array['owner']) then raise exception 'لا تراجع ما أعددته بنفسك'; end if;
  update public.acct_recons set reviewed_by = (select auth.uid()), reviewed_at = now() where id = p_id;
end $$;
revoke all on function public.acct_recon_review(uuid) from public, anon;
grant execute on function public.acct_recon_review(uuid) to authenticated;

-- ---------- 12. gap «attachments on journal entries, vouchers and assets» (and close tasks, reconciliations, auditor requests…) ----------
-- Files stay in the company's archive (archive_docs, already in the file store with its quota, signed links and trash, 0198/0258), now
-- linked to the document they support. Section «finance» for the books; a voucher's file goes with its sales or purchases side.
alter table public.archive_docs add column if not exists doc_kind text;
alter table public.archive_docs add column if not exists doc_id uuid;
alter table public.archive_docs drop constraint if exists archive_docs_doc_kind_check;
alter table public.archive_docs add constraint archive_docs_doc_kind_check check (doc_kind is null or (doc_kind in ('journal','payment','asset','close_task','recon','audit_req','vendor_stmt','lc','deposit','cwip') and doc_id is not null));
create index if not exists archive_docs_doc on public.archive_docs(company_id, doc_kind, doc_id) where doc_kind is not null;

create or replace function public.archive_doc_link_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare ok boolean;
begin
  if new.doc_kind is null then return new; end if;
  ok := case new.doc_kind
    when 'journal' then exists(select 1 from public.journal_entries where id = new.doc_id and company_id = new.company_id) and new.section = 'finance'
    when 'payment' then exists(select 1 from public.payments where id = new.doc_id and company_id = new.company_id) and new.section in ('finance','sales','purch')
    when 'asset' then exists(select 1 from public.fixed_assets where id = new.doc_id and company_id = new.company_id) and new.section = 'finance'
    when 'close_task' then exists(select 1 from public.close_tasks where id = new.doc_id and company_id = new.company_id) and new.section = 'finance'
    when 'recon' then exists(select 1 from public.acct_recons where id = new.doc_id and company_id = new.company_id) and new.section = 'finance'
    when 'audit_req' then exists(select 1 from public.audit_requests where id = new.doc_id and company_id = new.company_id) and new.section = 'finance'
    when 'vendor_stmt' then exists(select 1 from public.vendor_stmts where id = new.doc_id and company_id = new.company_id) and new.section in ('finance','purch')
    when 'lc' then exists(select 1 from public.letters_of_credit where id = new.doc_id and company_id = new.company_id) and new.section = 'finance'
    when 'deposit' then exists(select 1 from public.treasury_deposits where id = new.doc_id and company_id = new.company_id) and new.section = 'finance'
    when 'cwip' then exists(select 1 from public.cwip_projects where id = new.doc_id and company_id = new.company_id) and new.section = 'finance'
    else false end;
  if not coalesce(ok, false) then raise exception 'المستند المرفق به لا يخص المنشأة' using errcode = '42501'; end if;
  return new;
end $$;
revoke all on function public.archive_doc_link_guard() from public, anon, authenticated;

-- ---------- 13. gap «revaluation of bank accounts and balances in a foreign currency» (IAS 21 ¶23(a)) ----------
-- An account with a currency (accounts.currency) is revalued from its foreign-currency balance (the bank statement) at the closing rate:
-- the ledger is brought to balance × rate, the difference to 4950 / 5950; no reversal (the balance itself is monetary).
create table if not exists public.fx_acct_revals (
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  date date not null, account_code text not null, currency text not null,
  fx_balance numeric(18,2) not null, rate numeric(14,6) not null, gl_before numeric(16,2) not null, diff numeric(16,2) not null,
  entry_id uuid references public.journal_entries(id),
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
alter table public.fx_acct_revals enable row level security;
drop policy if exists fx_acct_revals_read on public.fx_acct_revals;
create policy fx_acct_revals_read on public.fx_acct_revals for select using (company_id in (select public.perm_cos('je')) or company_id in (select public.perm_cos('reports')));
revoke all on public.fx_acct_revals from public, anon, authenticated;
grant select on public.fx_acct_revals to authenticated;

-- p_rows = [{"a": code, "fx": foreign balance in the account's natural sign, "rate": SAR per unit}]
create or replace function public.fx_acct_preview(p_company uuid, p_date date, p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'je');
  perform public.need_all_branches(p_company);
  return (select coalesce(jsonb_agg(jsonb_build_object('a', a.code, 'name', a.name, 'currency', a.currency, 'type', a.type, 'fx', (r->>'fx')::numeric, 'rate', (r->>'rate')::numeric,
      'gl', g.b, 'target', round((r->>'fx')::numeric * (r->>'rate')::numeric, 2),
      'diff', round((r->>'fx')::numeric * (r->>'rate')::numeric, 2) - g.b,
      'last', (select jsonb_build_object('date', x.date, 'fx', x.fx_balance, 'rate', x.rate) from public.fx_acct_revals x where x.company_id = p_company and x.account_code = a.code order by x.date desc, x.id desc limit 1))
      order by a.code), '[]')
    from jsonb_array_elements(coalesce(p_rows, '[]')) r join public.accounts a on a.company_id = p_company and a.code = r->>'a' and a.currency is not null and not a.is_header
    cross join lateral (select coalesce(sum(l.debit - l.credit), 0) * case when a.type = 'asset' then 1 else -1 end b from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
                         where l.company_id = p_company and l.account_code = a.code and e.date <= p_date) g);
end $$;
revoke all on function public.fx_acct_preview(uuid, date, jsonb) from public, anon;
grant execute on function public.fx_acct_preview(uuid, date, jsonb) to authenticated;

create or replace function public.fx_acct_post(p_company uuid, p_date date, p_rows jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare pv jsonb; x jsonb; ls jsonb := '[]'; dr numeric; jid uuid;
begin
  perform public.require_fin(p_company, 'jepost');
  if p_date is null or p_date > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if exists(select 1 from jsonb_array_elements(coalesce(p_rows, '[]')) r where coalesce((r->>'rate')::numeric, 0) <= 0) then raise exception 'أدخل سعر صرف موجبا'; end if;
  perform public.ensure_fingap_accounts(p_company);
  pv := public.fx_acct_preview(p_company, p_date, p_rows);
  for x in select * from jsonb_array_elements(pv) loop
    if abs((x->>'diff')::numeric) < 0.01 then continue; end if;
    dr := (x->>'diff')::numeric * case when x->>'type' = 'asset' then 1 else -1 end;      -- the debit to the account
    ls := ls || jsonb_build_array(public.jl_signed(x->>'a', dr, null), public.jl_signed(case when (x->>'diff')::numeric * case when x->>'type' = 'asset' then 1 else -1 end > 0 then '4950' else '5950' end, -dr, null));
  end loop;
  if jsonb_array_length(ls) = 0 then raise exception 'لا فروق تحتاج قيدا' using errcode = '22023'; end if;
  jid := public.post_journal(p_company, p_date, 'إعادة تقييم الحسابات بالعملات الأجنبية ' || p_date, 'fx', null, ls);
  insert into public.fx_acct_revals(company_id, date, account_code, currency, fx_balance, rate, gl_before, diff, entry_id)
  select p_company, p_date, y->>'a', y->>'currency', (y->>'fx')::numeric, (y->>'rate')::numeric, (y->>'gl')::numeric, (y->>'diff')::numeric, jid
    from jsonb_array_elements(pv) y where abs((y->>'diff')::numeric) >= 0.01;
  return jid;
end $$;
revoke all on function public.fx_acct_post(uuid, date, jsonb) from public, anon;
grant execute on function public.fx_acct_post(uuid, date, jsonb) to authenticated;

-- ---------- 14. gap «treasury: letters of credit, deposits and murabaha, daily liquidity» ----------
create table if not exists public.letters_of_credit (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null, bank_account text not null, party_id uuid references public.parties(id) on delete set null,
  order_id uuid references public.purchase_orders(id) on delete set null, ref text check (ref is null or length(ref) <= 60),
  currency text not null default 'SAR' check (currency ~ '^[A-Z]{3}$'), amount numeric(16,2) not null check (amount > 0),
  margin numeric(16,2) not null default 0 check (margin >= 0), fees numeric(16,2) not null default 0 check (fees >= 0), fee_account text not null default '5800',
  opened_on date not null, expiry date not null,
  status text not null default 'open' check (status in ('open','settled','cancelled')),
  note text check (note is null or length(note) <= 500), open_entry uuid, close_entry uuid, closed_on date,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, no), check (expiry >= opened_on)
);
create table if not exists public.treasury_deposits (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null, kind text not null default 'deposit' check (kind in ('deposit','murabaha')),
  bank_account text not null, bank_ref text check (bank_ref is null or length(bank_ref) <= 60),
  principal numeric(16,2) not null check (principal > 0), rate_pct numeric(7,4) not null check (rate_pct between 0 and 50),
  day_basis int not null default 365 check (day_basis in (360, 365)),
  start_date date not null, maturity date not null,
  accrued numeric(16,2) not null default 0, received numeric(16,2),
  status text not null default 'active' check (status in ('active','matured')),
  open_entry uuid, close_entry uuid, closed_on date,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, no), check (maturity > start_date)
);
do $$ declare t text; begin
  foreach t in array array['letters_of_credit','treasury_deposits'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t || '_read', t);
    execute format('create policy %I on public.%I for select using (company_id in (select public.perm_cos(''je'')) or company_id in (select public.perm_cos(''reports'')))', t || '_read', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $$;

-- open a letter of credit: the margin moves from the bank to 1815, the bank's commission to the fee account (5800 or an import-cost account)
create or replace function public.lc_open(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare id_ uuid; bank text := p_doc->>'bank_account'; mg numeric := round(coalesce((p_doc->>'margin')::numeric, 0), 2); fe numeric := round(coalesce((p_doc->>'fees')::numeric, 0), 2);
  fa text := coalesce(nullif(p_doc->>'fee_account', ''), '5800'); d date := coalesce((p_doc->>'opened_on')::date, public.riyadh_today()); po public.purchase_orders; pty uuid := nullif(p_doc->>'party', '')::uuid; jid uuid; ls jsonb := '[]';
begin
  perform public.require_fin(p_company, 'jepost');
  perform public.need_all_branches(p_company);
  perform public.ensure_fingap_accounts(p_company);
  if not public.is_cash_acc(p_company, bank) then raise exception 'اختر حساب البنك'; end if;
  if d > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if nullif(p_doc->>'order', '') is not null then
    select * into po from public.purchase_orders where id = (p_doc->>'order')::uuid and company_id = p_company;
    if not found then raise exception 'أمر الشراء غير موجود'; end if;
    pty := coalesce(pty, po.party_id);
  end if;
  if pty is not null and not exists(select 1 from public.parties where id = pty and company_id = p_company and kind = 'supplier') then raise exception 'المورد غير صالح'; end if;
  if fe > 0 and not exists(select 1 from public.accounts where company_id = p_company and code = fa and type in ('exp','asset') and not is_header) then raise exception 'اختر حساب العمولة'; end if;
  if mg + fe > public.account_balance(p_company, bank, d) then raise exception 'الرصيد المتاح %', public.account_balance(p_company, bank, d); end if;
  insert into public.letters_of_credit(company_id, no, bank_account, party_id, order_id, ref, currency, amount, margin, fees, fee_account, opened_on, expiry, note)
  values (p_company, public.next_doc_no(p_company, 'LC'), bank, pty, po.id, nullif(btrim(p_doc->>'ref'), ''), coalesce(nullif(p_doc->>'currency', ''), 'SAR'),
          round((p_doc->>'amount')::numeric, 2), mg, fe, fa, d, (p_doc->>'expiry')::date, nullif(btrim(p_doc->>'note'), '')) returning id into id_;
  if mg > 0 then ls := ls || jsonb_build_array(jsonb_build_object('a', '1815', 'd', mg), jsonb_build_object('a', bank, 'c', mg)); end if;
  if fe > 0 then ls := ls || jsonb_build_array(jsonb_build_object('a', fa, 'd', fe), jsonb_build_object('a', bank, 'c', fe)); end if;
  if jsonb_array_length(ls) > 0 then
    jid := public.post_journal(p_company, d, 'فتح اعتماد مستندي ' || (select no from public.letters_of_credit where id = id_), 'treasury', id_, ls);
    update public.letters_of_credit set open_entry = jid where id = id_;
  end if;
  return id_;
end $$;
revoke all on function public.lc_open(uuid, jsonb) from public, anon;
grant execute on function public.lc_open(uuid, jsonb) to authenticated;

-- settle (documents paid) or cancel: the margin goes back to the bank; on settlement the supplier's bill is then paid from the bank by an
-- ordinary payment voucher (so the payables ledger stays whole): p_bill + p_amount
create or replace function public.lc_close(p_lc uuid, p_date date, p_cancel boolean, p_bill uuid default null, p_amount numeric default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare l public.letters_of_credit; jid uuid; pid uuid;
begin
  select * into l from public.letters_of_credit where id = p_lc for update;
  if not found then raise exception 'الاعتماد غير موجود'; end if;
  perform public.require_fin(l.company_id, 'jepost');
  perform public.need_all_branches(l.company_id);
  if l.status <> 'open' then raise exception 'الاعتماد مغلق'; end if;
  if p_date is null or p_date > public.riyadh_today() or p_date < l.opened_on then raise exception 'التاريخ غير صحيح'; end if;
  if l.margin > 0 then
    jid := public.post_journal(l.company_id, p_date, case when p_cancel then 'إلغاء الاعتماد المستندي ' else 'تسوية الاعتماد المستندي ' end || l.no, 'treasury', l.id,
      jsonb_build_array(jsonb_build_object('a', l.bank_account, 'd', l.margin), jsonb_build_object('a', '1815', 'c', l.margin)));
  end if;
  if not p_cancel and p_bill is not null then
    pid := public.record_payment(l.company_id, jsonb_build_object('direction', 'out', 'party', (select party_id from public.purchase_bills where id = p_bill and company_id = l.company_id),
      'amount', p_amount, 'date', p_date, 'account', l.bank_account, 'bill', p_bill, 'note', 'سداد بالاعتماد المستندي ' || l.no));
  end if;
  update public.letters_of_credit set status = case when p_cancel then 'cancelled' else 'settled' end, close_entry = jid, closed_on = p_date where id = l.id;
  return coalesce(pid, jid);
end $$;
revoke all on function public.lc_close(uuid, date, boolean, uuid, numeric) from public, anon;
grant execute on function public.lc_close(uuid, date, boolean, uuid, numeric) to authenticated;

create or replace function public.dep_place(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare id_ uuid; bank text := p_doc->>'bank_account'; amt numeric := round((p_doc->>'principal')::numeric, 2); d date := coalesce((p_doc->>'start_date')::date, public.riyadh_today()); jid uuid;
begin
  perform public.require_fin(p_company, 'jepost');
  perform public.need_all_branches(p_company);
  perform public.ensure_fingap_accounts(p_company);
  if not public.is_cash_acc(p_company, bank) then raise exception 'اختر حساب البنك'; end if;
  if d > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if coalesce(amt, 0) <= 0 then raise exception 'أدخل مبلغاً أكبر من صفر'; end if;
  if amt > public.account_balance(p_company, bank, d) then raise exception 'الرصيد المتاح %', public.account_balance(p_company, bank, d); end if;
  insert into public.treasury_deposits(company_id, no, kind, bank_account, bank_ref, principal, rate_pct, day_basis, start_date, maturity)
  values (p_company, public.next_doc_no(p_company, 'TD'), coalesce(nullif(p_doc->>'kind', ''), 'deposit'), bank, nullif(btrim(p_doc->>'bank_ref'), ''), amt,
          coalesce((p_doc->>'rate_pct')::numeric, 0), coalesce((p_doc->>'day_basis')::int, 365), d, (p_doc->>'maturity')::date) returning id into id_;
  jid := public.post_journal(p_company, d, 'ربط وديعة ' || (select no from public.treasury_deposits where id = id_), 'treasury', id_,
    jsonb_build_array(jsonb_build_object('a', '1160', 'd', amt), jsonb_build_object('a', bank, 'c', amt)));
  update public.treasury_deposits set open_entry = jid where id = id_;
  return id_;
end $$;
revoke all on function public.dep_place(uuid, jsonb) from public, anon;
grant execute on function public.dep_place(uuid, jsonb) to authenticated;

-- income accrued day by day to the date (principal × rate × days ÷ 360 or 365), one entry for all deposits: Dr 1165 / Cr 4810
create or replace function public.dep_accrue(p_company uuid, p_through date) returns numeric
language plpgsql security definer set search_path = public as $$
declare r record; due numeric; tot numeric := 0; ls jsonb := '[]';
begin
  perform public.require_fin(p_company, 'jepost');
  perform public.need_all_branches(p_company);
  if p_through is null or p_through > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  for r in select * from public.treasury_deposits where company_id = p_company and status = 'active' and start_date < p_through for update loop
    due := round(r.principal * r.rate_pct / 100 * (least(p_through, r.maturity) - r.start_date) / r.day_basis, 2) - r.accrued;
    if due >= 0.01 then
      update public.treasury_deposits set accrued = accrued + due where id = r.id;
      tot := tot + due;
    end if;
  end loop;
  if tot = 0 then raise exception 'لا عوائد جديدة حتى هذا التاريخ' using errcode = '22023'; end if;
  perform public.post_journal(p_company, p_through, 'عوائد الودائع المستحقة حتى ' || p_through, 'treasury', null,
    jsonb_build_array(jsonb_build_object('a', '1165', 'd', tot), jsonb_build_object('a', '4810', 'c', tot)));
  return tot;
end $$;
revoke all on function public.dep_accrue(uuid, date) from public, anon;
grant execute on function public.dep_accrue(uuid, date) to authenticated;

-- maturity: what the bank paid closes the deposit and its accrued income; the difference is income (or less income)
create or replace function public.dep_mature(p_id uuid, p_date date, p_received numeric) returns uuid
language plpgsql security definer set search_path = public as $$
declare d public.treasury_deposits; rc numeric := round(coalesce(p_received, 0), 2); diff numeric; ls jsonb; jid uuid;
begin
  select * into d from public.treasury_deposits where id = p_id for update;
  if not found then raise exception 'الوديعة غير موجودة'; end if;
  perform public.require_fin(d.company_id, 'jepost');
  perform public.need_all_branches(d.company_id);
  if d.status <> 'active' then raise exception 'الوديعة مسيّلة'; end if;
  if p_date is null or p_date > public.riyadh_today() or p_date < d.start_date then raise exception 'التاريخ غير صحيح'; end if;
  if rc <= 0 then raise exception 'أدخل المبلغ المستلم'; end if;
  diff := rc - d.principal - d.accrued;
  ls := jsonb_build_array(jsonb_build_object('a', d.bank_account, 'd', rc), jsonb_build_object('a', '1160', 'c', d.principal), jsonb_build_object('a', '1165', 'c', d.accrued),
                          public.jl_signed('4810', -diff, null));
  jid := public.post_journal(d.company_id, p_date, 'تسييل الوديعة ' || d.no, 'treasury', d.id, ls);
  update public.treasury_deposits set status = 'matured', received = rc, close_entry = jid, closed_on = p_date where id = d.id;
  return jid;
end $$;
revoke all on function public.dep_mature(uuid, date, numeric) from public, anon;
grant execute on function public.dep_mature(uuid, date, numeric) to authenticated;

-- the day's liquidity: every cash and bank account, deposits, margins, and what falls due in the next 30 days
create or replace function public.liquidity_position(p_company uuid, p_as_of date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare d date := coalesce(p_as_of, public.riyadh_today()); e date := d + 30;
begin
  perform public.require_fin(p_company, 'reports');
  perform public.need_all_branches(p_company);
  return jsonb_build_object('as_of', d,
    'banks', (select coalesce(jsonb_agg(jsonb_build_object('code', a.code, 'name', a.name, 'currency', a.currency,
        'balance', coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.journal_entries j on j.id = l.entry_id where l.company_id = p_company and l.account_code = a.code and j.date <= d), 0))
        order by a.code), '[]') from public.accounts a where a.company_id = p_company and a.parent_code = '1100' and not a.is_header and not a.inactive),
    'deposits', (select coalesce(sum(principal + accrued), 0) from public.treasury_deposits where company_id = p_company and status = 'active'),
    'deposits_due', (select coalesce(sum(principal), 0) from public.treasury_deposits where company_id = p_company and status = 'active' and maturity <= e),
    'lc_margins', (select coalesce(sum(margin), 0) from public.letters_of_credit where company_id = p_company and status = 'open'),
    'lc_open', (select coalesce(sum(amount), 0) from public.letters_of_credit where company_id = p_company and status = 'open'),
    'lg_margins', coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.journal_entries j on j.id = l.entry_id where l.company_id = p_company and l.account_code = '1810' and j.date <= d), 0),
    'ar_due', (select coalesce(sum(i.total - public.paid_on(i.id)), 0) from public.sales_invoices i where i.company_id = p_company and i.status = 'posted' and coalesce(i.due_date, i.date) <= e and i.total - public.paid_on(i.id) > 0.005),
    'ap_due', (select coalesce(sum(b.total - public.paid_on(b.id)), 0) from public.purchase_bills b where b.company_id = p_company and b.status = 'posted' and coalesce(b.due_date, b.date) <= e and b.total - public.paid_on(b.id) > 0.005),
    'loans_due', (select coalesce(sum(i.principal + i.profit), 0) from public.facility_instalments i where i.company_id = p_company and i.paid_on is null and i.due <= e));
end $$;
revoke all on function public.liquidity_position(uuid, date) from public, anon;
grant execute on function public.liquidity_position(uuid, date) to authenticated;

-- ---------- 15. gap «automatic bank matching rules» ----------
create table if not exists public.bank_rules (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  account_code text,                                                   -- the bank account (null = every bank account)
  contains text not null check (length(btrim(contains)) between 2 and 80),
  direction text not null default 'any' check (direction in ('in','out','any')),
  min_amount numeric(14,2), max_amount numeric(14,2),
  target_account text not null, memo text check (memo is null or length(memo) <= 200),
  sort int not null default 0, active boolean not null default true, hits int not null default 0,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
alter table public.bank_rules enable row level security;
drop policy if exists bank_rules_read on public.bank_rules;
create policy bank_rules_read on public.bank_rules for select using (company_id in (select public.perm_cos('jepost')) or company_id in (select public.perm_cos('je')));
revoke all on public.bank_rules from public, anon, authenticated;
grant select on public.bank_rules to authenticated;

create or replace function public.bank_rule_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare rid uuid := nullif(p_doc->>'id', '')::uuid;
begin
  perform public.require_fin(p_company, 'jepost');
  if nullif(p_doc->>'account', '') is not null and not public.is_cash_acc(p_company, p_doc->>'account') then raise exception 'اختر حساب البنك'; end if;
  if not exists(select 1 from public.accounts where company_id = p_company and code = p_doc->>'target' and not is_header and not control and not no_manual and parent_code is distinct from '1100') then
    raise exception 'اختر الحساب المقابل (ليس حساب رقابة ولا بنكا)'; end if;
  if rid is null then
    insert into public.bank_rules(company_id, account_code, contains, direction, min_amount, max_amount, target_account, memo, sort)
    values (p_company, nullif(p_doc->>'account', ''), btrim(p_doc->>'contains'), coalesce(nullif(p_doc->>'direction', ''), 'any'), nullif(p_doc->>'min', '')::numeric,
            nullif(p_doc->>'max', '')::numeric, p_doc->>'target', nullif(btrim(p_doc->>'memo'), ''), coalesce((p_doc->>'sort')::int, 0)) returning id into rid;
  else
    update public.bank_rules set account_code = nullif(p_doc->>'account', ''), contains = btrim(p_doc->>'contains'), direction = coalesce(nullif(p_doc->>'direction', ''), 'any'),
      min_amount = nullif(p_doc->>'min', '')::numeric, max_amount = nullif(p_doc->>'max', '')::numeric, target_account = p_doc->>'target', memo = nullif(btrim(p_doc->>'memo'), ''),
      sort = coalesce((p_doc->>'sort')::int, sort), active = coalesce((p_doc->>'active')::boolean, active) where id = rid and company_id = p_company;
    if not found then raise exception 'القاعدة غير موجودة'; end if;
  end if;
  return rid;
end $$;
revoke all on function public.bank_rule_save(uuid, jsonb) from public, anon;
grant execute on function public.bank_rule_save(uuid, jsonb) to authenticated;

create or replace function public.bank_rule_delete(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.bank_rules where id = p_id;
  if c is null then raise exception 'القاعدة غير موجودة'; end if;
  perform public.require_fin(c, 'jepost');
  delete from public.bank_rules where id = p_id;
end $$;
revoke all on function public.bank_rule_delete(uuid) from public, anon;
grant execute on function public.bank_rule_delete(uuid) to authenticated;

-- the first active rule (by order) that matches each open statement line: description or reference contains the text (any case),
-- direction and amount range; p_post = false previews, true posts each match with the quick posting (0121)
create or replace function public.bank_rules_apply(p_company uuid, p_account text, p_post boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r record; res jsonb := '[]'; n int := 0;
begin
  perform public.require_fin(p_company, 'jepost');
  perform public.need_all_branches(p_company);
  for r in select b.id, b.day, b.amount, b.description, b.ref, k.id rule, k.target_account, k.memo, k.contains from public.bank_lines b
             cross join lateral (select * from public.bank_rules k where k.company_id = p_company and k.active and (k.account_code is null or k.account_code = b.account_code)
                                   and (coalesce(b.description, '') || ' ' || coalesce(b.ref, '')) ilike '%' || replace(replace(k.contains, '%', '\%'), '_', '\_') || '%'
                                   and (k.direction = 'any' or (k.direction = 'in') = (b.amount > 0))
                                   and (k.min_amount is null or abs(b.amount) >= k.min_amount) and (k.max_amount is null or abs(b.amount) <= k.max_amount)
                                 order by k.sort, k.created_at limit 1) k
            where b.company_id = p_company and b.account_code = p_account and b.status = 'open' order by b.day loop
    if p_post then
      perform public.bank_quick_post(r.id, r.target_account, coalesce(r.memo, r.description));
      update public.bank_rules set hits = hits + 1 where id = r.rule;
    end if;
    res := res || jsonb_build_array(jsonb_build_object('line', r.id, 'day', r.day, 'amount', r.amount, 'description', r.description, 'rule', r.rule, 'target', r.target_account, 'contains', r.contains));
    n := n + 1;
  end loop;
  return jsonb_build_object('n', n, 'posted', p_post, 'rows', res);
end $$;
revoke all on function public.bank_rules_apply(uuid, text, boolean) from public, anon;
grant execute on function public.bank_rules_apply(uuid, text, boolean) to authenticated;

-- ---------- 16. gap «netting a party's receivable and payable, early-payment discount» ----------
-- Early-payment terms on the party (e.g. 2 % within 10 days); a payment inside the window settles the document with the discount:
-- supplier → Dr 2100 / Cr 4960 «discount received», customer → Dr 5965 «discount allowed» / Cr 1200. The VAT effect of a discount
-- after supply needs a credit / debit note (VAT Implementing Regulations, adjustments to the taxable amount): the screen says so, the
-- accountant issues it when the discount changes the agreed consideration.
alter table public.parties add column if not exists disc_pct numeric(5,2) check (disc_pct is null or disc_pct between 0 and 50);
alter table public.parties add column if not exists disc_days int check (disc_days is null or disc_days between 1 and 365);

create or replace function public.party_terms_set(p_party uuid, p_pct numeric, p_days int) returns void
language plpgsql security definer set search_path = public as $$
declare p public.parties;
begin
  select * into p from public.parties where id = p_party;
  if not found then raise exception 'الطرف غير موجود'; end if;
  perform public.require_fin(p.company_id, case p.kind when 'customer' then 'sales' else 'purch' end);
  if (coalesce(p_pct, 0) > 0) <> (coalesce(p_days, 0) > 0) then raise exception 'أدخل النسبة والمدة معا'; end if;
  update public.parties set disc_pct = nullif(p_pct, 0), disc_days = nullif(p_days, 0) where id = p_party;
end $$;
revoke all on function public.party_terms_set(uuid, numeric, int) from public, anon;
grant execute on function public.party_terms_set(uuid, numeric, int) to authenticated;

create or replace function public.early_disc_info(p_company uuid, p_doc uuid, p_date date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare k text; tot numeric; dd date; pid uuid; p public.parties; rem numeric; until date; ok boolean;
begin
  select 'invoice', total, date, party_id into k, tot, dd, pid from public.sales_invoices where id = p_doc and company_id = p_company and status = 'posted';
  if not found then select 'bill', total, date, party_id into k, tot, dd, pid from public.purchase_bills where id = p_doc and company_id = p_company and status = 'posted'; end if;
  if k is null then raise exception 'المستند غير موجود'; end if;
  perform public.require_fin(p_company, case k when 'invoice' then 'sales' else 'purch' end);
  select * into p from public.parties where id = pid;
  rem := round(tot - public.paid_on(p_doc), 2);
  until := dd + coalesce(p.disc_days, 0);
  ok := coalesce(p.disc_pct, 0) > 0 and coalesce(p_date, public.riyadh_today()) <= until and rem > 0 and public.paid_on(p_doc) = 0;
  return jsonb_build_object('kind', k, 'remaining', rem, 'pct', p.disc_pct, 'days', p.disc_days, 'until', until, 'eligible', ok,
    'discount', case when ok then round(rem * p.disc_pct / 100, 2) else 0 end, 'net', case when ok then rem - round(rem * p.disc_pct / 100, 2) else rem end);
end $$;
revoke all on function public.early_disc_info(uuid, uuid, date) from public, anon;
grant execute on function public.early_disc_info(uuid, uuid, date) to authenticated;

-- pay (or collect) the net amount in full within the window: the voucher for the net, then the discount settles the rest
create or replace function public.pay_with_discount(p_company uuid, p_doc uuid, p_date date, p_account text) returns uuid
language plpgsql security definer set search_path = public as $$
declare x jsonb; pid uuid; did uuid; v_no text; dsc numeric; party uuid; br uuid;
begin
  x := public.early_disc_info(p_company, p_doc, p_date);
  if not (x->>'eligible')::boolean then raise exception 'انتهت مدة خصم السداد المبكر أو لا يوجد خصم لهذا الطرف'; end if;
  perform public.ensure_fingap_accounts(p_company);
  dsc := (x->>'discount')::numeric;
  if x->>'kind' = 'invoice' then
    select party_id, branch_id into party, br from public.sales_invoices where id = p_doc;
    pid := public.record_payment(p_company, jsonb_build_object('direction', 'in', 'party', party, 'amount', x->>'net', 'date', p_date, 'account', p_account, 'invoice', p_doc, 'note', 'سداد مبكر بخصم'));
    v_no := public.next_doc_no(p_company, 'RV');
    insert into public.payments(company_id, no, direction, party_id, invoice_id, date, amount, account_code, note)
    values (p_company, v_no, 'in', party, p_doc, p_date, dsc, '5965', 'خصم سداد مبكر ' || (x->>'pct') || '%') returning id into did;
    perform public.post_journal(p_company, p_date, 'خصم سداد مبكر مسموح به ' || v_no, 'receipt', did,
      jsonb_build_array(jsonb_build_object('a', '5965', 'd', dsc), jsonb_build_object('a', '1200', 'c', dsc)));
  else
    select party_id, branch_id into party, br from public.purchase_bills where id = p_doc;
    pid := public.record_payment(p_company, jsonb_build_object('direction', 'out', 'party', party, 'amount', x->>'net', 'date', p_date, 'account', p_account, 'bill', p_doc, 'note', 'سداد مبكر بخصم'));
    v_no := public.next_doc_no(p_company, 'PV');
    insert into public.payments(company_id, no, direction, party_id, bill_id, date, amount, account_code, note)
    values (p_company, v_no, 'out', party, p_doc, p_date, dsc, '4960', 'خصم سداد مبكر ' || (x->>'pct') || '%') returning id into did;
    perform public.post_journal(p_company, p_date, 'خصم سداد مبكر مكتسب ' || v_no, 'payment', did,
      jsonb_build_array(jsonb_build_object('a', '2100', 'd', dsc), jsonb_build_object('a', '4960', 'c', dsc)));
  end if;
  return pid;
end $$;
revoke all on function public.pay_with_discount(uuid, uuid, date, text) from public, anon;
grant execute on function public.pay_with_discount(uuid, uuid, date, text) to authenticated;

-- netting: a customer and a supplier that are the same entity (same VAT or CR number) settle each other's open documents oldest first,
-- up to the amount; vouchers on the clearing account 1995 close the invoices and bills, one entry Dr 2100 / Cr 1200 (by branch)
create or replace function public.party_netting(p_company uuid, p_customer uuid, p_supplier uuid, p_amount numeric, p_date date, p_note text) returns uuid
language plpgsql security definer set search_path = public as $$
declare c public.parties; s public.parties; amt numeric := round(coalesce(p_amount, 0), 2); left_ numeric; part numeric; r record; ls jsonb := '[]'; pid uuid; first uuid; v_no text;
  ar numeric; ap numeric;
begin
  if not (public.has_role(p_company, array['owner','admin','finance']) or (public.fin_can(p_company, 'sales') and public.fin_can(p_company, 'purch') and public.fin_can(p_company, 'jepost'))) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into c from public.parties where id = p_customer and company_id = p_company and kind = 'customer';
  select * into s from public.parties where id = p_supplier and company_id = p_company and kind = 'supplier';
  if c.id is null or s.id is null then raise exception 'اختر العميل والمورد'; end if;
  if not coalesce(nullif(btrim(c.vat_no), '') = nullif(btrim(s.vat_no), '') or nullif(btrim(c.cr_no), '') = nullif(btrim(s.cr_no), ''), false) then
    raise exception 'المقاصة لطرف واحد: يلزم أن يجمع العميل والمورد رقم ضريبي أو سجل تجاري واحد'; end if;
  if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب مرجع اتفاق المقاصة'; end if;
  if p_date is null or p_date > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  select coalesce(sum(total - public.paid_on(id)), 0) into ar from public.sales_invoices where company_id = p_company and party_id = c.id and status = 'posted' and date <= p_date;
  select coalesce(sum(total - public.paid_on(id)), 0) into ap from public.purchase_bills where company_id = p_company and party_id = s.id and status = 'posted' and date <= p_date;
  if amt <= 0 or amt > least(ar, ap) + 0.001 then raise exception 'المبلغ بين صفر وأقل الرصيدين المفتوحين (%)', least(ar, ap); end if;
  perform public.ensure_fingap_accounts(p_company);
  left_ := amt;
  for r in select id, branch_id, round(total - public.paid_on(id), 2) rem from public.sales_invoices where company_id = p_company and party_id = c.id and status = 'posted'
             and date <= p_date and total - public.paid_on(id) > 0.005 order by date, no for update loop
    exit when left_ <= 0; part := least(r.rem, left_); left_ := left_ - part;
    v_no := public.next_doc_no(p_company, 'RV');
    insert into public.payments(company_id, no, direction, party_id, invoice_id, date, amount, account_code, note) values (p_company, v_no, 'in', c.id, r.id, p_date, part, '1995', left('مقاصة: ' || btrim(p_note), 300))
      returning id into pid;
    first := coalesce(first, pid);
    ls := ls || jsonb_build_array(jsonb_build_object('a', '1200', 'c', part, 'br', r.branch_id));
  end loop;
  left_ := amt;
  for r in select id, branch_id, round(total - public.paid_on(id), 2) rem from public.purchase_bills where company_id = p_company and party_id = s.id and status = 'posted'
             and date <= p_date and total - public.paid_on(id) > 0.005 order by date, no for update loop
    exit when left_ <= 0; part := least(r.rem, left_); left_ := left_ - part;
    v_no := public.next_doc_no(p_company, 'PV');
    insert into public.payments(company_id, no, direction, party_id, bill_id, date, amount, account_code, note) values (p_company, v_no, 'out', s.id, r.id, p_date, part, '1995', left('مقاصة: ' || btrim(p_note), 300));
    ls := ls || jsonb_build_array(jsonb_build_object('a', '2100', 'd', part, 'br', r.branch_id));
  end loop;
  perform public.post_journal(p_company, p_date, 'مقاصة ذمم ' || c.name || ' — ' || btrim(p_note), 'netting', first, ls);
  return first;
end $$;
revoke all on function public.party_netting(uuid, uuid, uuid, numeric, date, text) from public, anon;
grant execute on function public.party_netting(uuid, uuid, uuid, numeric, date, text) to authenticated;

-- pairs that can be netted: a customer and a supplier with the same VAT / CR number and open balances on both sides
create or replace function public.netting_pairs(p_company uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not (public.fin_can(p_company, 'sales') or public.fin_can(p_company, 'purch')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('customer', c.id, 'supplier', s.id, 'name', c.name, 'supplier_name', s.name, 'ar', x.ar, 'ap', y.ap)), '[]')
    from public.parties c join public.parties s on s.company_id = c.company_id and s.kind = 'supplier'
     and (nullif(btrim(c.vat_no), '') = nullif(btrim(s.vat_no), '') or nullif(btrim(c.cr_no), '') = nullif(btrim(s.cr_no), ''))
    cross join lateral (select coalesce(sum(i.total - public.paid_on(i.id)), 0) ar from public.sales_invoices i where i.party_id = c.id and i.status = 'posted') x
    cross join lateral (select coalesce(sum(b.total - public.paid_on(b.id)), 0) ap from public.purchase_bills b where b.party_id = s.id and b.status = 'posted') y
   where c.company_id = p_company and c.kind = 'customer' and x.ar > 0.005 and y.ap > 0.005);
end $$;
revoke all on function public.netting_pairs(uuid) from public, anon;
grant execute on function public.netting_pairs(uuid) to authenticated;

-- ---------- 17. gap «supplier statement reconciliation» ----------
create table if not exists public.vendor_stmts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  party_id uuid not null references public.parties(id) on delete cascade,
  as_of date not null, their_balance numeric(16,2) not null, our_balance numeric(16,2),
  note text check (note is null or length(note) <= 500),
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create table if not exists public.vendor_stmt_lines (
  id bigint generated always as identity primary key,
  stmt_id uuid not null references public.vendor_stmts(id) on delete cascade,
  company_id uuid not null,
  date date not null, ref text check (ref is null or length(ref) <= 80),
  debit numeric(16,2) not null default 0 check (debit >= 0), credit numeric(16,2) not null default 0 check (credit >= 0),
  status text, match_kind text, match_id uuid, match_no text, diff numeric(16,2)
);
create index if not exists vendor_stmt_lines_s on public.vendor_stmt_lines(stmt_id);
do $$ declare t text; begin
  foreach t in array array['vendor_stmts','vendor_stmt_lines'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t || '_read', t);
    execute format('create policy %I on public.%I for select using (company_id in (select public.perm_cos(''purch'')) or company_id in (select public.perm_cos(''reports'')))', t || '_read', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $$;

create or replace function public.ref_norm(p text) returns text language sql immutable as $$ select lower(regexp_replace(coalesce(p, ''), '[^A-Za-z0-9٠-٩]', '', 'g')) $$;

-- p_lines = [{date, ref, debit, credit}] as on the supplier's statement (credit = his invoice to us, debit = our payment / his credit note)
create or replace function public.vendor_stmt_create(p_company uuid, p_party uuid, p_as_of date, p_their numeric, p_lines jsonb, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare sid uuid; l record; m record; d0 date; ours numeric;
begin
  perform public.require_fin(p_company, 'purch');
  if not exists(select 1 from public.parties where id = p_party and company_id = p_company and kind = 'supplier') then raise exception 'المورد غير صالح'; end if;
  if jsonb_array_length(coalesce(p_lines, '[]')) = 0 or jsonb_array_length(p_lines) > 2000 then raise exception 'أدخل سطور الكشف (حتى 2000)'; end if;
  select coalesce(sum(total), 0) - coalesce((select sum(amount) from public.payments where company_id = p_company and party_id = p_party and direction = 'out' and date <= p_as_of), 0)
         - coalesce((select sum(c.total) from public.credit_notes c join public.purchase_bills b on b.id = c.doc_id where b.party_id = p_party and c.company_id = p_company and c.date <= p_as_of), 0)
    into ours from public.purchase_bills where company_id = p_company and party_id = p_party and status = 'posted' and date <= p_as_of;
  insert into public.vendor_stmts(company_id, party_id, as_of, their_balance, our_balance, note) values (p_company, p_party, p_as_of, round(coalesce(p_their, 0), 2), round(ours, 2), nullif(btrim(p_note), ''))
    returning id into sid;
  insert into public.vendor_stmt_lines(stmt_id, company_id, date, ref, debit, credit)
  select sid, p_company, (x->>'date')::date, nullif(btrim(x->>'ref'), ''), round(coalesce(nullif(x->>'debit', '')::numeric, 0), 2), round(coalesce(nullif(x->>'credit', '')::numeric, 0), 2)
    from jsonb_array_elements(p_lines) x where coalesce(nullif(x->>'debit', '')::numeric, 0) <> 0 or coalesce(nullif(x->>'credit', '')::numeric, 0) <> 0;
  -- their invoices ↔ our bills (by the supplier's number, else the same amount within 5 days); their debits ↔ our payments / debit notes
  for l in select * from public.vendor_stmt_lines where stmt_id = sid order by date, id loop
    if l.credit > 0 then
      select b.id, b.no, b.total into m from public.purchase_bills b where b.company_id = p_company and b.party_id = p_party and b.status = 'posted'
         and not exists(select 1 from public.vendor_stmt_lines x where x.stmt_id = sid and x.match_id = b.id)
         and ((l.ref is not null and public.ref_norm(b.supplier_ref) = public.ref_norm(l.ref) and public.ref_norm(l.ref) <> '') or (abs(b.total - l.credit) < 0.01 and abs(b.date - l.date) <= 5))
       order by (public.ref_norm(b.supplier_ref) = public.ref_norm(l.ref)) desc, abs(b.date - l.date) limit 1;
      update public.vendor_stmt_lines set match_kind = case when m.id is not null then 'bill' end, match_id = m.id, match_no = m.no, diff = case when m.id is not null then round(m.total - l.credit, 2) end,
        status = case when m.id is null then 'missing_ours' when abs(m.total - l.credit) < 0.01 then 'matched' else 'amount' end where id = l.id;
    else
      select y.id, y.no, y.amount total into m from public.payments y where y.company_id = p_company and y.party_id = p_party and y.direction = 'out'
         and not exists(select 1 from public.vendor_stmt_lines x where x.stmt_id = sid and x.match_id = y.id) and abs(y.amount - l.debit) < 0.01 and abs(y.date - l.date) <= 7
       order by abs(y.date - l.date) limit 1;
      if m.id is null then
        select c.id, c.no, c.total into m from public.credit_notes c join public.purchase_bills b on b.id = c.doc_id where c.company_id = p_company and b.party_id = p_party
           and not exists(select 1 from public.vendor_stmt_lines x where x.stmt_id = sid and x.match_id = c.id) and abs(c.total - l.debit) < 0.01 limit 1;
      end if;
      update public.vendor_stmt_lines set match_kind = case when m.id is not null then 'payment' end, match_id = m.id, match_no = m.no, diff = case when m.id is not null then 0 end,
        status = case when m.id is null then 'missing_ours' else 'matched' end where id = l.id;
    end if;
  end loop;
  return sid;
end $$;
revoke all on function public.vendor_stmt_create(uuid, uuid, date, numeric, jsonb, text) from public, anon;
grant execute on function public.vendor_stmt_create(uuid, uuid, date, numeric, jsonb, text) to authenticated;

-- the result: each line with its match, and our documents of the statement's period that the supplier has not recorded
create or replace function public.vendor_stmt_result(p_stmt uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.vendor_stmts; d0 date;
begin
  select * into s from public.vendor_stmts where id = p_stmt;
  if not found then raise exception 'الكشف غير موجود'; end if;
  if not (public.fin_can(s.company_id, 'purch') or public.fin_can(s.company_id, 'reports')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select min(date) into d0 from public.vendor_stmt_lines where stmt_id = s.id;
  return jsonb_build_object('as_of', s.as_of, 'their', s.their_balance, 'ours', s.our_balance, 'diff', s.our_balance - s.their_balance,
    'lines', (select coalesce(jsonb_agg(to_jsonb(l) - 'company_id' - 'stmt_id' order by l.date, l.id), '[]') from public.vendor_stmt_lines l where l.stmt_id = s.id),
    'missing_theirs', (select coalesce(jsonb_agg(z order by z->>'date'), '[]') from (
        select jsonb_build_object('kind', 'bill', 'id', b.id, 'no', b.no, 'ref', b.supplier_ref, 'date', b.date, 'amount', b.total) z from public.purchase_bills b
         where b.company_id = s.company_id and b.party_id = s.party_id and b.status = 'posted' and b.date between d0 and s.as_of
           and not exists(select 1 from public.vendor_stmt_lines x where x.stmt_id = s.id and x.match_id = b.id)
        union all
        select jsonb_build_object('kind', 'payment', 'id', y.id, 'no', y.no, 'ref', null, 'date', y.date, 'amount', y.amount) from public.payments y
         where y.company_id = s.company_id and y.party_id = s.party_id and y.direction = 'out' and y.date between d0 and s.as_of
           and not exists(select 1 from public.vendor_stmt_lines x where x.stmt_id = s.id and x.match_id = y.id)) q));
end $$;
revoke all on function public.vendor_stmt_result(uuid) from public, anon;
grant execute on function public.vendor_stmt_result(uuid) to authenticated;

-- ---------- 18. gap «segregation of duties report» (conflicting permissions held by one person, as in SAP GRC) ----------
create table if not exists public.sod_accepts (
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null, rule text not null,
  note text not null check (length(btrim(note)) between 3 and 300),
  by_user uuid default auth.uid(), at timestamptz not null default now(),
  primary key (company_id, user_id, rule)
);
alter table public.sod_accepts enable row level security;
drop policy if exists sod_accepts_read on public.sod_accepts;
create policy sod_accepts_read on public.sod_accepts for select using (company_id in (select public.role_cos(array['owner','admin'])));
revoke all on public.sod_accepts from public, anon, authenticated;
grant select on public.sod_accepts to authenticated;

create or replace function public.sod_rules() returns table(rule text, a text, b text, label text) language sql immutable as $$
  values ('je_post', 'je', 'jepost', 'إعداد القيود اليدوية وترحيلها'),
         ('sales_void', 'sales', 'void', 'البيع وإلغاء الفواتير والمرتجعات'),
         ('purch_stock', 'purch', 'stockadj', 'الشراء وتسوية كميات المخزون'),
         ('stock_adj', 'stock', 'stockadj', 'استلام المخزون وتسوية الجرد'),
         ('coa_post', 'coa', 'jepost', 'تعديل دليل الحسابات والترحيل'),
         ('payroll_post', 'payroll', 'jepost', 'إعداد الرواتب وترحيل القيود'),
         ('sales_post', 'sales', 'jepost', 'البيع والقيود اليدوية والبنكية'),
         ('purch_post', 'purch', 'jepost', 'إنشاء الموردين وفواتيرهم والقيود اليدوية والبنكية')
$$;

-- every member (owners and admins hold everything by design: listed apart) with the rules he breaks; an accepted risk keeps its note
create or replace function public.sod_conflicts(p_company uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'rules', (select jsonb_agg(jsonb_build_object('rule', r.rule, 'a', r.a, 'b', r.b, 'label', r.label)) from public.sod_rules() r),
    'full', (select coalesce(jsonb_agg(jsonb_build_object('user', m.user_id, 'role', m.role, 'email', u.email)), '[]') from public.members m left join auth.users u on u.id = m.user_id
              where m.company_id = p_company and (m.role in ('owner','admin') or m.extra_roles && array['admin']) and public.member_live(m.employee_id, m.role)),
    'rows', (select coalesce(jsonb_agg(jsonb_build_object('user', m.user_id, 'role', m.role, 'email', u.email, 'name', e.full_name, 'rule', r.rule, 'label', r.label,
        'accepted', s.note, 'accepted_at', s.at) order by u.email, r.rule), '[]')
      from public.members m left join auth.users u on u.id = m.user_id left join public.employees e on e.id = m.employee_id
      cross join public.sod_rules() r left join public.sod_accepts s on s.company_id = p_company and s.user_id = m.user_id and s.rule = r.rule
     where m.company_id = p_company and not (m.role in ('owner','admin') or m.extra_roles && array['admin']) and public.member_live(m.employee_id, m.role)
       and public.perm_direct(p_company, m.user_id, r.a) and public.perm_direct(p_company, m.user_id, r.b)));
end $$;
revoke all on function public.sod_conflicts(uuid) from public, anon;
grant execute on function public.sod_conflicts(uuid) to authenticated;

create or replace function public.sod_accept(p_company uuid, p_user uuid, p_rule text, p_note text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.sod_rules() where rule = p_rule) then raise exception 'قاعدة غير معروفة'; end if;
  if not exists(select 1 from public.members where company_id = p_company and user_id = p_user) then raise exception 'المستخدم ليس في المنشأة'; end if;
  if nullif(btrim(p_note), '') is null then delete from public.sod_accepts where company_id = p_company and user_id = p_user and rule = p_rule; return; end if;
  insert into public.sod_accepts(company_id, user_id, rule, note) values (p_company, p_user, p_rule, btrim(p_note))
  on conflict (company_id, user_id, rule) do update set note = excluded.note, by_user = (select auth.uid()), at = now();
end $$;
revoke all on function public.sod_accept(uuid, uuid, text, text) from public, anon;
grant execute on function public.sod_accept(uuid, uuid, text, text) to authenticated;

-- ---------- 19. gap «parallel books (accounting / zakat / tax)» ----------
-- The IFRS book stays the ledger; the zakat and tax books are the ledger plus a register of differences per fiscal year (permanent or
-- temporary: tax depreciation instead of book depreciation, provisions not accepted…). The rates of the tax depreciation groups are the
-- company's entries (Income Tax Law Art. 17 and its regulations: to verify), never preset.
create table if not exists public.book_adjustments (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  book text not null check (book in ('zakat','tax')),
  year_end date not null, label text not null check (length(btrim(label)) between 2 and 150),
  amount numeric(16,2) not null,                       -- + adds to the book profit, − deducts
  kind text not null default 'temporary' check (kind in ('permanent','temporary')),
  account_code text, tax_group int check (tax_group between 1 and 9), note text check (note is null or length(note) <= 500),
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create table if not exists public.tax_dep_groups (
  company_id uuid not null references public.companies(id) on delete cascade,
  grp int not null check (grp between 1 and 9), name text not null check (length(btrim(name)) between 2 and 120),
  rate_pct numeric(5,2) check (rate_pct is null or rate_pct between 0 and 100),
  primary key (company_id, grp)
);
do $$ declare t text; begin
  foreach t in array array['book_adjustments','tax_dep_groups'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t || '_read', t);
    execute format('create policy %I on public.%I for select using (company_id in (select public.perm_cos(''reports'')))', t || '_read', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $$;

create or replace function public.book_adj_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare id_ uuid := nullif(p_doc->>'id', '')::uuid;
begin
  perform public.require_fin(p_company, 'je');
  if nullif(p_doc->>'account', '') is not null and not exists(select 1 from public.accounts where company_id = p_company and code = p_doc->>'account') then raise exception 'الحساب غير موجود'; end if;
  if id_ is null then
    insert into public.book_adjustments(company_id, book, year_end, label, amount, kind, account_code, tax_group, note)
    values (p_company, p_doc->>'book', (p_doc->>'year_end')::date, btrim(p_doc->>'label'), round((p_doc->>'amount')::numeric, 2), coalesce(p_doc->>'kind', 'temporary'),
            nullif(p_doc->>'account', ''), nullif(p_doc->>'tax_group', '')::int, nullif(btrim(p_doc->>'note'), '')) returning id into id_;
  else
    update public.book_adjustments set label = btrim(p_doc->>'label'), amount = round((p_doc->>'amount')::numeric, 2), kind = coalesce(p_doc->>'kind', kind),
      account_code = nullif(p_doc->>'account', ''), tax_group = nullif(p_doc->>'tax_group', '')::int, note = nullif(btrim(p_doc->>'note'), '') where id = id_ and company_id = p_company;
    if not found then raise exception 'التسوية غير موجودة'; end if;
  end if;
  return id_;
end $$;
revoke all on function public.book_adj_save(uuid, jsonb) from public, anon;
grant execute on function public.book_adj_save(uuid, jsonb) to authenticated;

create or replace function public.book_adj_delete(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.book_adjustments where id = p_id;
  if c is null then raise exception 'التسوية غير موجودة'; end if;
  perform public.require_fin(c, 'je');
  delete from public.book_adjustments where id = p_id;
end $$;
revoke all on function public.book_adj_delete(uuid) from public, anon;
grant execute on function public.book_adj_delete(uuid) to authenticated;

create or replace function public.tax_group_set(p_company uuid, p_grp int, p_name text, p_rate numeric) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'je');
  if nullif(btrim(p_name), '') is null then delete from public.tax_dep_groups where company_id = p_company and grp = p_grp; return; end if;
  insert into public.tax_dep_groups values (p_company, p_grp, btrim(p_name), p_rate) on conflict (company_id, grp) do update set name = excluded.name, rate_pct = excluded.rate_pct;
end $$;
revoke all on function public.tax_group_set(uuid, int, text, numeric) from public, anon;
grant execute on function public.tax_group_set(uuid, int, text, numeric) to authenticated;

-- a book for a fiscal year: the ledger's profit, the book depreciation and provisions charged (for reference), the register's
-- differences, the adjusted profit; the tax groups with the cost of the assets in each (categories → group) at the year end
create or replace function public.book_view(p_company uuid, p_book text, p_year_end date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare f date := (p_year_end - interval '1 year' + interval '1 day')::date; prof numeric; dep numeric; prov numeric; adj numeric;
begin
  perform public.require_fin(p_company, 'reports');
  perform public.need_all_branches(p_company);
  select coalesce(sum(l.credit - l.debit), 0) into prof from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
   where l.company_id = p_company and a.type in ('rev','exp') and e.date between f and p_year_end and e.source <> 'closing';
  select coalesce(sum(l.debit - l.credit) filter (where l.account_code in ('5700','5650')), 0), coalesce(sum(l.debit - l.credit) filter (where l.account_code in ('5216','5215','5961','5962','5964','5967')), 0)
    into dep, prov from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where l.company_id = p_company and e.date between f and p_year_end and e.source <> 'closing';
  select coalesce(sum(amount), 0) into adj from public.book_adjustments where company_id = p_company and book = p_book and year_end = p_year_end;
  return jsonb_build_object('from', f, 'to', p_year_end, 'book_profit', prof, 'book_depreciation', dep, 'provisions', prov, 'adjustments', adj, 'adjusted_profit', prof + adj,
    'rows', (select coalesce(jsonb_agg(to_jsonb(b) - 'company_id' order by b.created_at), '[]') from public.book_adjustments b where b.company_id = p_company and b.book = p_book and b.year_end = p_year_end),
    'groups', (select coalesce(jsonb_agg(jsonb_build_object('grp', g.grp, 'name', g.name, 'rate', g.rate_pct,
        'cost', coalesce((select sum(fa.cost) from public.fixed_assets fa join public.asset_categories c on c.id = fa.category_id where fa.company_id = p_company and c.tax_group = g.grp
                           and fa.acquire_date <= p_year_end and (fa.status = 'active' or fa.disposed_on > p_year_end)), 0),
        'additions', coalesce((select sum(fa.cost) from public.fixed_assets fa join public.asset_categories c on c.id = fa.category_id where fa.company_id = p_company and c.tax_group = g.grp
                           and fa.acquire_date between f and p_year_end), 0)) order by g.grp), '[]') from public.tax_dep_groups g where g.company_id = p_company));
end $$;
revoke all on function public.book_view(uuid, text, date) from public, anon;
grant execute on function public.book_view(uuid, text, date) to authenticated;

-- ---------- 20. gap «auditor pack: requests (PBC), proposed entries, lead schedules, confirmations» ----------
create table if not exists public.audit_requests (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  access_id uuid references public.audit_access(id) on delete set null,
  title text not null check (length(btrim(title)) between 2 and 200), detail text check (detail is null or length(detail) <= 2000),
  due date, assignee uuid,
  status text not null default 'open' check (status in ('open','ready','accepted')),
  by_auditor boolean not null default false,
  auditor_note text check (auditor_note is null or length(auditor_note) <= 1000), company_note text check (company_note is null or length(company_note) <= 1000),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), ready_at timestamptz, accepted_at timestamptz
);
create table if not exists public.audit_adjustments (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  access_id uuid references public.audit_access(id) on delete set null,
  date date not null, memo text not null check (length(btrim(memo)) between 3 and 300), lines jsonb not null,
  status text not null default 'proposed' check (status in ('proposed','accepted','rejected')),
  entry_id uuid references public.journal_entries(id), decided_by uuid, decided_at timestamptz, reason text,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
do $$ declare t text; begin
  foreach t in array array['audit_requests','audit_adjustments'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t || '_read', t);
    execute format('create policy %I on public.%I for select using (company_id in (select public.perm_cos(''reports'')) or company_id in (select public.role_cos(array[''owner'',''admin'',''finance''])))', t || '_read', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $$;

-- the companies whose live access names the signed-in auditor (a set, for policies)
create or replace function public.audit_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select a.company_id from public.audit_access a
   where a.active and a.expires_on >= public.riyadh_today() and lower(a.email) = lower(coalesce((select auth.jwt()->>'email'), '')) and coalesce((select auth.jwt()->>'email'), '') <> ''
     and exists(select 1 from auth.users u where u.id = (select auth.uid()) and u.email_confirmed_at is not null) and public.aal_ok()
$$;
revoke all on function public.audit_cos() from public, anon;
grant execute on function public.audit_cos() to authenticated;
create or replace function public.audit_acc(p_access uuid) returns public.audit_access language plpgsql stable security definer set search_path = public as $$
declare a public.audit_access;
begin
  select * into a from public.audit_access where id = p_access and active and expires_on >= public.riyadh_today()
     and lower(email) = lower(coalesce((select auth.jwt()->>'email'), '')) and coalesce((select auth.jwt()->>'email'), '') <> ''
     and exists(select 1 from auth.users u where u.id = (select auth.uid()) and u.email_confirmed_at is not null) and public.aal_ok();
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return a;
end $$;
revoke all on function public.audit_acc(uuid) from public, anon, authenticated;

-- the auditor sees the files the company attached to his requests (the archive rows linked to a request)
drop policy if exists archive_docs_auditor on public.archive_docs;
create policy archive_docs_auditor on public.archive_docs for select using (doc_kind = 'audit_req' and company_id in (select public.audit_cos()));
drop trigger if exists archive_doc_link_guard on public.archive_docs;
create trigger archive_doc_link_guard before insert or update of doc_kind, doc_id on public.archive_docs for each row execute function public.archive_doc_link_guard();

-- the company side: a request (title, detail, due, assignee), its status and note
create or replace function public.audit_req_save(p_company uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare id_ uuid := nullif(p_doc->>'id', '')::uuid; st text := p_doc->>'status';
begin
  if not (public.has_role(p_company, array['owner','admin','finance']) or public.fin_can(p_company, 'reports')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if nullif(p_doc->>'assignee', '') is not null and not exists(select 1 from public.members where company_id = p_company and user_id = (p_doc->>'assignee')::uuid) then raise exception 'المسؤول ليس من مستخدمي المنشأة'; end if;
  if nullif(p_doc->>'access', '') is not null and not exists(select 1 from public.audit_access where id = (p_doc->>'access')::uuid and company_id = p_company) then raise exception 'صلاحية المدقق غير موجودة'; end if;
  if st is not null and st not in ('open','ready') then raise exception 'القبول للمدقق'; end if;
  if id_ is null then
    insert into public.audit_requests(company_id, access_id, title, detail, due, assignee) values (p_company, nullif(p_doc->>'access', '')::uuid, btrim(p_doc->>'title'),
      nullif(btrim(p_doc->>'detail'), ''), nullif(p_doc->>'due', '')::date, nullif(p_doc->>'assignee', '')::uuid) returning id into id_;
  else
    update public.audit_requests set title = coalesce(nullif(btrim(p_doc->>'title'), ''), title), detail = case when p_doc ? 'detail' then nullif(btrim(p_doc->>'detail'), '') else detail end,
      due = case when p_doc ? 'due' then nullif(p_doc->>'due', '')::date else due end, assignee = case when p_doc ? 'assignee' then nullif(p_doc->>'assignee', '')::uuid else assignee end,
      company_note = case when p_doc ? 'note' then nullif(btrim(p_doc->>'note'), '') else company_note end,
      status = case when st is null or status = 'accepted' then status else st end, ready_at = case when st = 'ready' and status <> 'accepted' then now() else ready_at end
     where id = id_ and company_id = p_company;
    if not found then raise exception 'الطلب غير موجود'; end if;
  end if;
  return id_;
end $$;
revoke all on function public.audit_req_save(uuid, jsonb) from public, anon;
grant execute on function public.audit_req_save(uuid, jsonb) to authenticated;

-- the auditor's side (every call logged like auditor_read): his requests and their files, a new request, accept / comment
create or replace function public.auditor_requests(p_access uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.audit_access;
begin
  a := public.audit_acc(p_access);
  insert into public.audit_access_log(company_id, access_id, what) values (a.company_id, a.id, 'requests');
  return (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'title', r.title, 'detail', r.detail, 'due', r.due, 'status', r.status, 'by_auditor', r.by_auditor,
      'auditor_note', r.auditor_note, 'company_note', r.company_note, 'ready_at', r.ready_at,
      'files', (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'name', d.file_name, 'size', d.size) order by d.created_at), '[]') from public.archive_docs d
                 where d.company_id = a.company_id and d.doc_kind = 'audit_req' and d.doc_id = r.id)) order by r.created_at), '[]')
    from public.audit_requests r where r.company_id = a.company_id and (r.access_id is null or r.access_id = a.id));
end $$;
revoke all on function public.auditor_requests(uuid) from public, anon;
grant execute on function public.auditor_requests(uuid) to authenticated;

create or replace function public.auditor_req_add(p_access uuid, p_title text, p_detail text, p_due date) returns uuid
language plpgsql security definer set search_path = public as $$
declare a public.audit_access; id_ uuid;
begin
  a := public.audit_acc(p_access);
  if (select count(*) from public.audit_requests where access_id = a.id) >= 500 then raise exception 'الحد 500 طلب'; end if;
  insert into public.audit_requests(company_id, access_id, title, detail, due, by_auditor, created_by) values (a.company_id, a.id, btrim(p_title), nullif(btrim(p_detail), ''), p_due, true, (select auth.uid()))
    returning id into id_;
  insert into public.audit_access_log(company_id, access_id, what) values (a.company_id, a.id, 'request+');
  return id_;
end $$;
revoke all on function public.auditor_req_add(uuid, text, text, date) from public, anon;
grant execute on function public.auditor_req_add(uuid, text, text, date) to authenticated;

create or replace function public.auditor_req_note(p_access uuid, p_req uuid, p_accept boolean, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare a public.audit_access;
begin
  a := public.audit_acc(p_access);
  update public.audit_requests set auditor_note = coalesce(nullif(btrim(p_note), ''), auditor_note),
    status = case when p_accept then 'accepted' when p_accept is false and status = 'ready' then 'open' else status end,
    accepted_at = case when p_accept then now() else accepted_at end
   where id = p_req and company_id = a.company_id and (access_id is null or access_id = a.id);
  if not found then raise exception 'الطلب غير موجود'; end if;
  insert into public.audit_access_log(company_id, access_id, what) values (a.company_id, a.id, 'request~');
end $$;
revoke all on function public.auditor_req_note(uuid, uuid, boolean, text) from public, anon;
grant execute on function public.auditor_req_note(uuid, uuid, boolean, text) to authenticated;

-- a proposed adjusting entry (balanced, posting accounts, dated inside the access period); the company accepts (posts) or rejects it
create or replace function public.auditor_propose(p_access uuid, p_date date, p_memo text, p_lines jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare a public.audit_access; d numeric := 0; c numeric := 0; x jsonb; id_ uuid;
begin
  a := public.audit_acc(p_access);
  if p_date is null or p_date < a.from_date or p_date > a.to_date then raise exception 'التاريخ خارج فترة التدقيق'; end if;
  if length(btrim(coalesce(p_memo, ''))) < 3 then raise exception 'اكتب بيان القيد'; end if;
  if jsonb_array_length(coalesce(p_lines, '[]')) not between 2 and 100 then raise exception 'القيد من سطرين إلى 100 سطر'; end if;
  for x in select * from jsonb_array_elements(p_lines) loop
    if not exists(select 1 from public.accounts where company_id = a.company_id and code = x->>'a' and not is_header) then raise exception 'الحساب % غير موجود أو رئيسي', x->>'a'; end if;
    d := d + round(coalesce((x->>'d')::numeric, 0), 2); c := c + round(coalesce((x->>'c')::numeric, 0), 2);
  end loop;
  if d <> c or d = 0 then raise exception 'قيد غير متوازن (مدين % / دائن %)', d, c; end if;
  insert into public.audit_adjustments(company_id, access_id, date, memo, lines, created_by) values (a.company_id, a.id, p_date, btrim(p_memo),
    (select jsonb_agg(jsonb_build_object('a', z->>'a', 'd', round(coalesce((z->>'d')::numeric, 0), 2), 'c', round(coalesce((z->>'c')::numeric, 0), 2), 'm', left(nullif(btrim(z->>'m'), ''), 200))) from jsonb_array_elements(p_lines) z),
    (select auth.uid())) returning id into id_;
  insert into public.audit_access_log(company_id, access_id, what) values (a.company_id, a.id, 'propose');
  return id_;
end $$;
revoke all on function public.auditor_propose(uuid, date, text, jsonb) from public, anon;
grant execute on function public.auditor_propose(uuid, date, text, jsonb) to authenticated;

create or replace function public.auditor_proposals(p_access uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.audit_access;
begin
  a := public.audit_acc(p_access);
  return (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'date', x.date, 'memo', x.memo, 'lines', x.lines, 'status', x.status, 'reason', x.reason,
      'entry', (select no from public.journal_entries where id = x.entry_id)) order by x.created_at), '[]') from public.audit_adjustments x where x.access_id = a.id);
end $$;
revoke all on function public.auditor_proposals(uuid) from public, anon;
grant execute on function public.auditor_proposals(uuid) to authenticated;

create or replace function public.audit_adj_decide(p_id uuid, p_accept boolean, p_reason text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare x public.audit_adjustments; jid uuid;
begin
  select * into x from public.audit_adjustments where id = p_id for update;
  if not found then raise exception 'القيد المقترح غير موجود'; end if;
  if not (public.has_role(x.company_id, array['owner','admin','finance']) and public.fin_can(x.company_id, 'jepost')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if x.status <> 'proposed' then raise exception 'بُتّ فيه مسبقا'; end if;
  if not p_accept and length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  if p_accept then
    jid := public.post_journal(x.company_id, x.date, 'تسوية مقترحة من المدقق — ' || x.memo, 'manual', null, x.lines);
  end if;
  update public.audit_adjustments set status = case when p_accept then 'accepted' else 'rejected' end, entry_id = jid, decided_by = (select auth.uid()), decided_at = now(),
    reason = nullif(btrim(p_reason), '') where id = p_id;
  return jid;
end $$;
revoke all on function public.audit_adj_decide(uuid, boolean, text) from public, anon;
grant execute on function public.audit_adj_decide(uuid, boolean, text) to authenticated;

-- lead schedules for the auditor's period (read-only, logged)
create or replace function public.auditor_lead(p_access uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.audit_access;
begin
  a := public.audit_acc(p_access);
  insert into public.audit_access_log(company_id, access_id, what) values (a.company_id, a.id, 'lead');
  perform public.fs_seed(a.company_id);
  return jsonb_build_object('company', (select name from public.companies where id = a.company_id), 'from', a.from_date, 'to', a.to_date, 'rows', public.lead_rows(a.company_id, a.from_date, a.to_date));
end $$;
revoke all on function public.auditor_lead(uuid) from public, anon;
grant execute on function public.auditor_lead(uuid) to authenticated;

-- balance confirmations: customers or suppliers with a balance at the date (from the aging), or the bank accounts
create or replace function public.confirm_balances(p_company uuid, p_as_of date, p_kind text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'reports');
  perform public.need_all_branches(p_company);
  if p_kind = 'bank' then
    return (select coalesce(jsonb_agg(jsonb_build_object('code', a.code, 'name', a.name, 'balance',
      coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where l.company_id = p_company and l.account_code = a.code and e.date <= p_as_of), 0))
      order by a.code), '[]') from public.accounts a where a.company_id = p_company and a.parent_code = '1100' and not a.is_header);
  elsif p_kind in ('customer','supplier') then
    return (select coalesce(jsonb_agg(jsonb_build_object('party', x.party_id, 'name', x.party, 'balance', x.net, 'email', p.email, 'address', concat_ws('، ', p.street, p.district, p.city)) order by x.party), '[]')
      from public.aging(p_company, case p_kind when 'customer' then 'sales' else 'purchase' end, p_as_of) x left join public.parties p on p.id = x.party_id where abs(x.net) >= 0.01);
  end if;
  raise exception 'نوع غير معروف';
end $$;
revoke all on function public.confirm_balances(uuid, date, text) from public, anon;
grant execute on function public.confirm_balances(uuid, date, text) to authenticated;

-- ---------- grants of the pure helpers (internal) ----------
revoke all on function public.fs_default_lines() from public, anon, authenticated;
revoke all on function public.fs_line_default(text, text) from public, anon, authenticated;
revoke all on function public.je_module(text) from public, anon, authenticated;
revoke all on function public.ref_norm(text) from public, anon, authenticated;
revoke all on function public.sod_rules() from public, anon, authenticated;

-- every company link has an index (0127)
create index if not exists group_coa_map_co on public.group_coa_map(company_id);
create index if not exists budget_revisions_co on public.budget_revisions(company_id, status);
create index if not exists close_tasks_co on public.close_tasks(company_id);
create index if not exists fx_acct_revals_co on public.fx_acct_revals(company_id, account_code, date);
create index if not exists bank_rules_co on public.bank_rules(company_id);
create index if not exists vendor_stmts_co on public.vendor_stmts(company_id, party_id);
create index if not exists book_adjustments_co on public.book_adjustments(company_id, book, year_end);
create index if not exists audit_requests_co on public.audit_requests(company_id);
create index if not exists audit_adjustments_co on public.audit_adjustments(company_id);
create index if not exists audit_adjustments_acc on public.audit_adjustments(access_id);
create index if not exists audit_requests_acc on public.audit_requests(access_id);
