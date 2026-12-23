-- 0320 — finance capabilities from the «غير موجودة» list (owner, 2026-12-23), first part:
--  1. renaming an account (Arabic and English) after it was created
--  2. company credit cards: import the card statement, each line to its employee, the employee explains it, finance posts and settles
--  3. leases for the lessor (IFRS 16 ¶81, ¶90, ¶97): tenant contracts, rent invoices per period, the tenant's deposit, maturity analysis
--  4. operating segments (IFRS 8): segments by branch, cost centre or analytic value, their results, assets and liabilities, major customers
--  5. earnings per share (IAS 33): a share register, the weighted average of ordinary shares, basic and diluted EPS
--  6. a group accountant who reads the group's consolidated reports only (no role needed in each company, no change allowed)
-- The intercompany counterpart document already exists (0310 ic_docs / ic_bill_make); the bank statement formats MT940 and
-- CAMT.053 are read in the browser (app/src/finnewpure.js) into the existing bank_lines_import.

/* ===================== 1. rename an account ===================== */
-- the code, type and parent stay; the name changes everywhere it is shown (reports read the name at print time), the audit log keeps the old one
create or replace function public.account_rename(p_company uuid, p_code text, p_name text, p_name_en text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'coa');
  if length(btrim(coalesce(p_name, ''))) not between 2 and 120 then raise exception 'اكتب اسم الحساب (من 2 إلى 120 حرفا)'; end if;
  if length(coalesce(p_name_en, '')) > 120 then raise exception 'الاسم الإنجليزي حتى 120 حرفا'; end if;
  update public.accounts set name = btrim(p_name), name_en = nullif(btrim(coalesce(p_name_en, '')), '') where company_id = p_company and code = p_code;
  if not found then raise exception 'الحساب غير موجود'; end if;
end $$;
revoke all on function public.account_rename(uuid, text, text, text) from public, anon;
grant execute on function public.account_rename(uuid, text, text, text) to authenticated;

/* ===================== journal source «card» ===================== */
do $$ declare d text; begin
  select pg_get_constraintdef(oid) into d from pg_constraint where conrelid = 'public.journal_entries'::regclass and conname = 'journal_entries_source_check';
  if position('''card''' in d) = 0 then
    alter table public.journal_entries drop constraint journal_entries_source_check;
    execute 'alter table public.journal_entries add constraint journal_entries_source_check ' || replace(d, '''{', '''{card,'); end if; end $$;

/* ===================== 2. company credit cards ===================== */
-- 2185 the cards' balance owed to the bank (a liability); 1520 what an employee owes back for a personal purchase on a company card
create or replace function public.ensure_card_accounts(p_company uuid) returns void language sql security definer set search_path = public as $$
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header)
  select p_company, x.code, x.name, x.name_en, x.type, x.parent, false
    from (values ('2185', 'بطاقات الشركة الائتمانية', 'Company credit cards', 'liab', '2000'),
                 ('1520', 'مستحقات على الموظفين — مشتريات شخصية ببطاقات الشركة', 'Due from employees — personal purchases on company cards', 'asset', '1000')) x(code, name, name_en, type, parent)
   where exists(select 1 from public.accounts a where a.company_id = p_company and a.code = x.parent)
  on conflict do nothing;
$$;
revoke all on function public.ensure_card_accounts(uuid) from public, anon, authenticated;

create table if not exists public.corp_cards (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 80),
  last4 text not null check (last4 ~ '^[0-9]{4}$'),
  holder_emp uuid references public.employees(id) on delete set null,
  account_code text not null default '2185',
  card_limit numeric(14,2) check (card_limit is null or card_limit > 0),
  active boolean not null default true,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (company_id, name, last4)
);
create index if not exists corp_cards_holder on public.corp_cards(holder_emp);
create table if not exists public.corp_card_txns (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  card_id uuid not null references public.corp_cards(id) on delete cascade,
  day date not null,
  merchant text check (merchant is null or length(merchant) <= 200), ref text check (ref is null or length(ref) <= 80),
  amount numeric(14,2) not null check (amount <> 0),                  -- a charge is positive, a refund negative
  hash text not null,
  employee_id uuid references public.employees(id) on delete set null,
  status text not null default 'new' check (status in ('new','explained','posted','excluded')),
  personal boolean not null default false,
  purpose text check (purpose is null or length(purpose) <= 300),
  exp_account text, vat numeric(14,2) not null default 0 check (vat >= 0), vat_no text check (vat_no is null or vat_no ~ '^3[0-9]{13}3$'),
  cost_center_id uuid references public.cost_centers(id) on delete set null,
  explained_by uuid, explained_at timestamptz, decided_by uuid, decided_at timestamptz, note text check (note is null or length(note) <= 300),
  journal_id uuid references public.journal_entries(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (company_id, hash)
);
create index if not exists corp_card_txns_card on public.corp_card_txns(card_id, day);
create index if not exists corp_card_txns_emp on public.corp_card_txns(employee_id, status);
create index if not exists corp_card_txns_co on public.corp_card_txns(company_id, status);
create index if not exists corp_card_txns_cc on public.corp_card_txns(cost_center_id);
create index if not exists corp_card_txns_je on public.corp_card_txns(journal_id);
create table if not exists public.corp_card_receipts (
  txn_id uuid primary key references public.corp_card_txns(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  file_name text not null check (length(file_name) between 1 and 200), mime text not null check (mime ~ '^(image/(jpeg|png|webp)|application/pdf)$'),
  data text not null check (length(data) <= 7000000),
  added_by uuid default auth.uid(), added_at timestamptz not null default now()
);
create index if not exists corp_card_receipts_co on public.corp_card_receipts(company_id);
create table if not exists public.corp_card_settlements (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  card_id uuid not null references public.corp_cards(id) on delete cascade,
  date date not null, amount numeric(14,2) not null check (amount > 0), bank_account text not null,
  journal_id uuid references public.journal_entries(id) on delete set null,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists corp_card_settlements_card on public.corp_card_settlements(card_id);
create index if not exists corp_card_settlements_co on public.corp_card_settlements(company_id);
create index if not exists corp_card_settlements_je on public.corp_card_settlements(journal_id);

alter table public.corp_cards enable row level security;
alter table public.corp_card_txns enable row level security;
alter table public.corp_card_receipts enable row level security;
alter table public.corp_card_settlements enable row level security;
revoke all on public.corp_cards, public.corp_card_txns, public.corp_card_receipts, public.corp_card_settlements from public, anon, authenticated;
grant select on public.corp_cards, public.corp_card_txns, public.corp_card_receipts, public.corp_card_settlements to authenticated;
-- finance (journal drafts) reads every card; an employee reads his own card and the lines given to him
-- the employees of the caller's limited branches, as a set computed once per query (0219, like scoped_branch_ids 0272)
create or replace function public.scoped_emp_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select e.id from public.employees e where e.branch_id in (select public.scoped_branch_ids())
$$;
revoke all on function public.scoped_emp_ids() from public, anon;
grant execute on function public.scoped_emp_ids() to authenticated;
drop policy if exists corp_cards_read on public.corp_cards;
create policy corp_cards_read on public.corp_cards for select using ((company_id in (select public.perm_cos('je')) and (company_id in (select public.unscoped_cos()) or holder_emp in (select public.scoped_emp_ids())))
  or holder_emp in (select public.my_emp_ids()));
drop policy if exists corp_card_txns_read on public.corp_card_txns;
create policy corp_card_txns_read on public.corp_card_txns for select using ((company_id in (select public.perm_cos('je')) and (company_id in (select public.unscoped_cos()) or employee_id in (select public.scoped_emp_ids())))
  or employee_id in (select public.my_emp_ids()));
drop policy if exists corp_card_receipts_read on public.corp_card_receipts;
create policy corp_card_receipts_read on public.corp_card_receipts for select using (txn_id in (select t.id from public.corp_card_txns t));   -- the line's own rule (above)
drop policy if exists corp_card_settlements_read on public.corp_card_settlements;
create policy corp_card_settlements_read on public.corp_card_settlements for select using (company_id in (select public.perm_cos('je')) and company_id in (select public.unscoped_cos()));
do $$ declare t text; begin
  foreach t in array array['corp_cards','corp_card_txns','corp_card_receipts','corp_card_settlements'] loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
    execute format('drop trigger if exists audit_%s on public.%I', t, t);
    execute format('create trigger audit_%s after insert or update or delete on public.%I for each row execute function public.audit_trigger()', t, t);
  end loop; end $$;

create or replace function public.corp_card_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; h uuid := nullif(p->>'holder', '')::uuid;
begin
  perform public.require_fin(p_company, 'je');
  perform public.need_all_branches(p_company);   -- cards, their statements and their payment are company level
  if h is not null and not exists(select 1 from public.employees where id = h and company_id = p_company) then raise exception 'الموظف غير موجود في المنشأة'; end if;
  perform public.ensure_card_accounts(p_company);
  if v is null then
    insert into public.corp_cards(company_id, name, last4, holder_emp, card_limit)
    values (p_company, btrim(p->>'name'), btrim(p->>'last4'), h, nullif(p->>'limit', '')::numeric) returning id into v;
  else
    update public.corp_cards set name = btrim(p->>'name'), last4 = btrim(p->>'last4'), holder_emp = h, card_limit = nullif(p->>'limit', '')::numeric,
           active = coalesce((p->>'active')::boolean, active)
     where id = v and company_id = p_company;
    if not found then raise exception 'البطاقة غير موجودة'; end if;
  end if;
  return v;
end $$;

-- the statement's lines (read in the browser from Excel / CSV): day, merchant, ref, amount (+ charge, − refund), seq; each to the card holder
create or replace function public.corp_card_import(p_card uuid, p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.corp_cards; r jsonb; n int := 0; dup int := 0; amt numeric; h text;
begin
  select * into c from public.corp_cards where id = p_card;
  if not found then raise exception 'البطاقة غير موجودة'; end if;
  perform public.require_fin(c.company_id, 'je');
  perform public.need_all_branches(c.company_id);
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 5000 then raise exception 'الكشف كبير أو غير صحيح (حتى 5,000 حركة في المرة)'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    amt := round(nullif(r->>'amount', '')::numeric, 2);
    if amt is null or amt = 0 or nullif(r->>'day', '') is null then continue; end if;
    h := md5(p_card::text || '|' || (r->>'day') || '|' || amt::text || '|' || coalesce(r->>'merchant', '') || '|' || coalesce(r->>'ref', '') || '|' || coalesce(r->>'seq', ''));
    insert into public.corp_card_txns(company_id, card_id, day, merchant, ref, amount, hash, employee_id)
    values (c.company_id, p_card, (r->>'day')::date, left(nullif(btrim(r->>'merchant'), ''), 200), left(nullif(btrim(r->>'ref'), ''), 80), amt, h, c.holder_emp)
    on conflict (company_id, hash) do nothing;
    if found then n := n + 1; else dup := dup + 1; end if;
  end loop;
  return jsonb_build_object('added', n, 'duplicates', dup);
end $$;

create or replace function public.corp_card_assign(p_txn uuid, p_emp uuid) returns void
language plpgsql security definer set search_path = public as $$
declare t public.corp_card_txns;
begin
  select * into t from public.corp_card_txns where id = p_txn for update;
  if not found then raise exception 'الحركة غير موجودة'; end if;
  perform public.require_fin(t.company_id, 'je');
  if not coalesce(public.emp_branch_ok(t.company_id, t.employee_id), false) or not coalesce(public.emp_branch_ok(t.company_id, p_emp), false) then raise exception 'حركة خارج فروعك' using errcode = '42501'; end if;
  if t.status not in ('new','explained') then raise exception 'رُحّلت هذه الحركة أو استُبعدت'; end if;
  if p_emp is not null and not exists(select 1 from public.employees where id = p_emp and company_id = t.company_id) then raise exception 'الموظف غير موجود في المنشأة'; end if;
  update public.corp_card_txns set employee_id = p_emp, status = 'new', explained_by = null, explained_at = null where id = p_txn;
end $$;

-- the employee the line is given to (or finance) says what it was: business (account, VAT with the seller's number, cost centre) or personal
create or replace function public.corp_card_explain(p_txn uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare t public.corp_card_txns; fin boolean; per boolean := coalesce((p->>'personal')::boolean, false); acc text := nullif(p->>'account', '');
  v numeric := round(coalesce(nullif(p->>'vat', '')::numeric, 0), 2); vn text := nullif(btrim(coalesce(p->>'vat_no', '')), ''); cc uuid := nullif(p->>'cc', '')::uuid;
begin
  select * into t from public.corp_card_txns where id = p_txn for update;
  if not found then raise exception 'الحركة غير موجودة'; end if;
  fin := coalesce(public.fin_can(t.company_id, 'je'), false) and coalesce(public.emp_branch_ok(t.company_id, t.employee_id), false);
  if not fin and not coalesce(t.employee_id is not null and t.employee_id = public.my_employee(t.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t.status not in ('new','explained') then raise exception 'رُحّلت هذه الحركة أو استُبعدت'; end if;
  if length(btrim(coalesce(p->>'purpose', ''))) < 3 then raise exception 'اكتب الغرض من المصروف'; end if;
  if per then acc := null; v := 0; vn := null; cc := null;
  else
    if acc is null or not exists(select 1 from public.accounts where company_id = t.company_id and code = acc and type = 'exp' and not is_header and not coalesce(inactive, false)) then
      raise exception 'اختر حساب مصروف'; end if;
    if v < 0 or v > round(abs(t.amount) * 15 / 115, 2) + 0.01 then raise exception 'الضريبة أكبر من ضريبة المبلغ'; end if;
    if v > 0 and vn is null then raise exception 'ضريبة المدخلات تحتاج الرقم الضريبي للبائع من الفاتورة'; end if;
    if vn is not null and vn !~ '^3[0-9]{13}3$' then raise exception 'الرقم الضريبي 15 رقما يبدأ وينتهي بـ 3'; end if;
    if cc is not null and not exists(select 1 from public.cost_centers where id = cc and company_id = t.company_id) then raise exception 'مركز التكلفة غير موجود'; end if;
  end if;
  update public.corp_card_txns set status = 'explained', personal = per, purpose = left(btrim(p->>'purpose'), 300), exp_account = acc, vat = v, vat_no = vn, cost_center_id = cc,
         explained_by = (select auth.uid()), explained_at = now() where id = p_txn;
end $$;

create or replace function public.corp_card_receipt_set(p_txn uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare t public.corp_card_txns;
begin
  select * into t from public.corp_card_txns where id = p_txn;
  if not found then raise exception 'الحركة غير موجودة'; end if;
  if not (coalesce(public.fin_can(t.company_id, 'je'), false) and coalesce(public.emp_branch_ok(t.company_id, t.employee_id), false))
     and not coalesce(t.employee_id is not null and t.employee_id = public.my_employee(t.company_id), false) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if t.status = 'posted' then raise exception 'رُحّلت هذه الحركة'; end if;
  insert into public.corp_card_receipts(txn_id, company_id, file_name, mime, data) values (p_txn, t.company_id, left(p->>'name', 200), p->>'mime', p->>'data')
  on conflict (txn_id) do update set file_name = excluded.file_name, mime = excluded.mime, data = excluded.data, added_by = (select auth.uid()), added_at = now();
end $$;

-- finance posts the explained lines: Dr expense (net) + Dr 1400 input VAT / Cr 2185; personal: Dr 1520 / Cr 2185; a refund the other way
create or replace function public.corp_card_post(p_txns uuid[]) returns int
language plpgsql security definer set search_path = public as $$
declare t public.corp_card_txns; c public.corp_cards; n int := 0; jid uuid; a numeric; s int; ls jsonb;
begin
  for t in select * from public.corp_card_txns where id = any(p_txns) order by day, created_at for update loop
    perform public.require_fin(t.company_id, 'jepost');
    if t.status <> 'explained' then continue; end if;
    select * into c from public.corp_cards where id = t.card_id;
    -- a branch-limited poster posts only the lines of his branches' employees (the line's, else the card holder's)
    if not coalesce(public.emp_branch_ok(t.company_id, coalesce(t.employee_id, c.holder_emp)), false) then raise exception 'حركة خارج فروعك' using errcode = '42501'; end if;
    -- four eyes: not the card holder, the employee the line is given to, or the one who explained it (the owner alone only in a one-manager company)
    if (t.explained_by is not distinct from (select auth.uid()) or coalesce(public.my_employee(t.company_id) in (t.employee_id, c.holder_emp), false))
       and not public.sole_owner_ok(t.company_id, array['owner','admin','finance']) then
      raise exception 'لا ترحّل حركة بطاقتك أو حركة شرحتها بنفسك؛ يرحّلها شخص ثانٍ'; end if;
    perform public.ensure_card_accounts(t.company_id);
    a := abs(t.amount); s := case when t.amount > 0 then 1 else -1 end;
    ls := case when t.personal then jsonb_build_array(jsonb_build_object('a', '1520', case when s > 0 then 'd' else 'c' end, a))
          else jsonb_build_array(jsonb_build_object('a', t.exp_account, case when s > 0 then 'd' else 'c' end, a - t.vat, 'cc', t.cost_center_id),
                                 jsonb_build_object('a', '1400', case when s > 0 then 'd' else 'c' end, t.vat)) end
       || jsonb_build_array(jsonb_build_object('a', c.account_code, case when s > 0 then 'c' else 'd' end, a));
    jid := public.post_journal(t.company_id, t.day, 'بطاقة ' || c.name || ' ••' || c.last4 || ' — ' || coalesce(t.merchant, '') || ' — ' || coalesce(t.purpose, ''), 'card', t.id, ls);
    update public.corp_card_txns set status = 'posted', journal_id = jid, decided_by = (select auth.uid()), decided_at = now() where id = t.id;
    n := n + 1;
  end loop;
  return n;
end $$;

-- a line that is not a purchase (the payment to the card, a duplicate) leaves the list with its reason
create or replace function public.corp_card_exclude(p_txn uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare t public.corp_card_txns;
begin
  select * into t from public.corp_card_txns where id = p_txn for update;
  if not found then raise exception 'الحركة غير موجودة'; end if;
  perform public.require_fin(t.company_id, 'je');
  if not coalesce(public.emp_branch_ok(t.company_id, t.employee_id), false) then raise exception 'حركة خارج فروعك' using errcode = '42501'; end if;
  if t.status not in ('new','explained') then raise exception 'رُحّلت هذه الحركة أو استُبعدت'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  update public.corp_card_txns set status = 'excluded', note = left(btrim(p_reason), 300), decided_by = (select auth.uid()), decided_at = now() where id = p_txn;
end $$;

-- paying the card's statement from the bank: Dr 2185 / Cr bank
create or replace function public.corp_card_settle(p_card uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare c public.corp_cards; a numeric := round(nullif(p->>'amount', '')::numeric, 2); d date := coalesce(nullif(p->>'date', '')::date, public.riyadh_today()); jid uuid; v uuid;
begin
  select * into c from public.corp_cards where id = p_card;
  if not found then raise exception 'البطاقة غير موجودة'; end if;
  perform public.require_fin(c.company_id, 'jepost');
  perform public.need_all_branches(c.company_id);
  if a is null or a <= 0 then raise exception 'أدخل المبلغ'; end if;
  if d > public.riyadh_today() then raise exception 'التاريخ في المستقبل'; end if;
  if not exists(select 1 from public.accounts where company_id = c.company_id and code = p->>'bank' and parent_code = '1100' and not is_header) then raise exception 'اختر حساب البنك'; end if;
  perform public.ensure_card_accounts(c.company_id);
  jid := public.post_journal(c.company_id, d, 'سداد بطاقة ' || c.name || ' ••' || c.last4, 'card', c.id,
           jsonb_build_array(jsonb_build_object('a', c.account_code, 'd', a), jsonb_build_object('a', p->>'bank', 'c', a)));
  insert into public.corp_card_settlements(company_id, card_id, date, amount, bank_account, journal_id) values (c.company_id, p_card, d, a, p->>'bank', jid) returning id into v;
  return v;
end $$;

-- each card: lines waiting for the employee, waiting for finance, posted, paid and what is still owed to the bank (all cards: every branch)
create or replace function public.corp_card_summary(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'je');
  perform public.need_all_branches(p_company);
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'last4', c.last4, 'holder', c.holder_emp, 'holder_name', e.full_name, 'limit', c.card_limit, 'active', c.active,
      'new', (select count(*) from public.corp_card_txns t where t.card_id = c.id and t.status = 'new'),
      'explained', (select count(*) from public.corp_card_txns t where t.card_id = c.id and t.status = 'explained'),
      'posted', (select coalesce(sum(t.amount), 0) from public.corp_card_txns t where t.card_id = c.id and t.status = 'posted'),
      'paid', (select coalesce(sum(s.amount), 0) from public.corp_card_settlements s where s.card_id = c.id),
      'last_day', (select max(t.day) from public.corp_card_txns t where t.card_id = c.id)) order by c.active desc, c.name)
    from public.corp_cards c left join public.employees e on e.id = c.holder_emp where c.company_id = p_company), '[]'::jsonb);
end $$;

revoke all on function public.corp_card_save(uuid, jsonb), public.corp_card_import(uuid, jsonb), public.corp_card_assign(uuid, uuid), public.corp_card_explain(uuid, jsonb),
  public.corp_card_receipt_set(uuid, jsonb), public.corp_card_post(uuid[]), public.corp_card_exclude(uuid, text), public.corp_card_settle(uuid, jsonb), public.corp_card_summary(uuid) from public, anon;
grant execute on function public.corp_card_save(uuid, jsonb), public.corp_card_import(uuid, jsonb), public.corp_card_assign(uuid, uuid), public.corp_card_explain(uuid, jsonb),
  public.corp_card_receipt_set(uuid, jsonb), public.corp_card_post(uuid[]), public.corp_card_exclude(uuid, text), public.corp_card_settle(uuid, jsonb), public.corp_card_summary(uuid) to authenticated;

/* ===================== 3. leases for the lessor (IFRS 16) ===================== */
-- ¶81: an operating lease's payments are income on a straight-line basis (here: one rent invoice per period, the same rent each
-- period; a contract with free or stepped months is entered as separate contracts or adjusted by the accountant). A lease that
-- transfers substantially all the risks and rewards (finance lease, ¶61–66) is the accountant's call and is not booked here.
-- ¶90: lease income of the period; ¶97: maturity analysis of the undiscounted payments to be received (each of the next five years, then the rest).
create or replace function public.ensure_lessor_accounts(p_company uuid) returns void language sql security definer set search_path = public as $$
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header)
  select p_company, '2195', 'تأمينات المستأجرين المستردة', 'Tenant security deposits', 'liab', '2000', false
   where exists(select 1 from public.accounts a where a.company_id = p_company and a.code = '2000')
  on conflict do nothing;
$$;
revoke all on function public.ensure_lessor_accounts(uuid) from public, anon, authenticated;

create table if not exists public.lessor_leases (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  party_id uuid not null references public.parties(id),
  subject text not null check (length(btrim(subject)) between 2 and 200),
  start_date date not null, end_date date not null,
  rent numeric(14,2) not null check (rent > 0),                         -- each billing period, before VAT
  every int not null default 1 check (every in (1,3,6,12)),
  advance boolean not null default true,                                -- billed at the start of each period (else at its end)
  vat_rate numeric(5,2) not null default 15 check (vat_rate between 0 and 100),
  deposit numeric(14,2) not null default 0 check (deposit >= 0),
  deposit_status text not null default 'none' check (deposit_status in ('none','held','returned')),
  status text not null default 'draft' check (status in ('draft','active','ended','cancelled')),
  ended_on date, end_reason text check (end_reason is null or length(end_reason) <= 300),
  note text check (note is null or length(note) <= 500),
  branch_id uuid references public.branches(id) on delete set null,     -- the rent invoices go to this branch (null = company level)
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  check (end_date >= start_date), unique (company_id, no)
);
create index if not exists lessor_leases_co on public.lessor_leases(company_id, status);
create index if not exists lessor_leases_branch on public.lessor_leases(branch_id);
create index if not exists lessor_leases_party on public.lessor_leases(party_id);
create table if not exists public.lessor_lease_bills (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  lease_id uuid not null references public.lessor_leases(id) on delete cascade,
  period_start date not null, period_end date not null, amount numeric(14,2) not null,
  invoice_id uuid references public.sales_invoices(id) on delete set null,
  credited numeric(14,2) not null default 0 check (credited >= 0),        -- given back by a credit note when the lease ended inside the period
  credit_note_id uuid references public.credit_notes(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (lease_id, period_start)
);
create index if not exists lessor_lease_bills_co on public.lessor_lease_bills(company_id);
create index if not exists lessor_lease_bills_inv on public.lessor_lease_bills(invoice_id);
create index if not exists lessor_lease_bills_cn on public.lessor_lease_bills(credit_note_id);
create table if not exists public.lessor_lease_deposits (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  lease_id uuid not null references public.lessor_leases(id) on delete cascade,
  kind text not null check (kind in ('receive','return')), date date not null, amount numeric(14,2) not null check (amount >= 0), kept numeric(14,2) not null default 0 check (kept >= 0),
  account text not null, journal_id uuid references public.journal_entries(id) on delete set null,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists lessor_lease_deposits_lease on public.lessor_lease_deposits(lease_id);
create index if not exists lessor_lease_deposits_co on public.lessor_lease_deposits(company_id);
create index if not exists lessor_lease_deposits_je on public.lessor_lease_deposits(journal_id);
alter table public.lessor_leases enable row level security;
alter table public.lessor_lease_bills enable row level security;
alter table public.lessor_lease_deposits enable row level security;
revoke all on public.lessor_leases, public.lessor_lease_bills, public.lessor_lease_deposits from public, anon, authenticated;
grant select on public.lessor_leases, public.lessor_lease_bills, public.lessor_lease_deposits to authenticated;
drop policy if exists lessor_leases_read on public.lessor_leases;
-- a member limited to some branches reads the leases of those branches (a company-level lease: who sees every branch)
create policy lessor_leases_read on public.lessor_leases for select using ((company_id in (select public.perm_cos('sales')) or company_id in (select public.perm_cos('je')))
  and (company_id in (select public.unscoped_cos()) or branch_id in (select public.scoped_branch_ids())));
drop policy if exists lessor_lease_bills_read on public.lessor_lease_bills;
create policy lessor_lease_bills_read on public.lessor_lease_bills for select using (lease_id in (select l.id from public.lessor_leases l));
drop policy if exists lessor_lease_deposits_read on public.lessor_lease_deposits;
create policy lessor_lease_deposits_read on public.lessor_lease_deposits for select using (lease_id in (select l.id from public.lessor_leases l));
do $$ declare t text; begin
  foreach t in array array['lessor_leases','lessor_lease_bills','lessor_lease_deposits'] loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
    execute format('drop trigger if exists audit_%s on public.%I', t, t);
    execute format('create trigger audit_%s after insert or update or delete on public.%I for each row execute function public.audit_trigger()', t, t);
  end loop; end $$;

-- the billing periods of a contract (pure): every e months from the start; the last one ends with the contract and is charged by its days
create or replace function public.lessor_periods(p_start date, p_end date, p_every int, p_rent numeric)
returns table(k int, ps date, pe date, amount numeric) language plpgsql immutable set search_path = public as $$
declare s date; full_end date;
begin
  k := 0;
  loop
    s := (p_start + make_interval(months => k * p_every))::date;
    exit when s > p_end or k > 1200;
    full_end := (p_start + make_interval(months => (k + 1) * p_every))::date - 1;
    ps := s; pe := least(full_end, p_end);
    amount := case when pe = full_end then p_rent else round(p_rent * (pe - ps + 1) / (full_end - ps + 1), 2) end;
    return next; k := k + 1;
  end loop;
end $$;

create or replace function public.lessor_lease_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; pid uuid := nullif(p->>'party', '')::uuid; l public.lessor_leases;
  br uuid := case when p ? 'branch' then nullif(p->>'branch', '')::uuid else (select m.branch_id from public.members m where m.company_id = p_company and m.user_id = (select auth.uid())) end;
begin
  perform public.require_fin(p_company, 'sales');
  if br is not null and not exists(select 1 from public.branches where id = br and company_id = p_company) then raise exception 'الفرع لا يخص هذه المنشأة'; end if;
  if not coalesce(public.branch_ok(p_company, br), false) then raise exception 'اختر فرعا من فروعك' using errcode = '42501'; end if;
  if pid is null or not exists(select 1 from public.parties where id = pid and company_id = p_company and kind = 'customer') then raise exception 'اختر المستأجر (عميل)'; end if;
  if nullif(p->>'start', '') is null or nullif(p->>'end', '') is null or (p->>'end')::date < (p->>'start')::date then raise exception 'تحقق من تاريخي العقد'; end if;
  if (p->>'end')::date > (p->>'start')::date + interval '50 years' then raise exception 'مدة العقد حتى 50 سنة'; end if;
  if v is null then
    insert into public.lessor_leases(company_id, no, party_id, subject, start_date, end_date, rent, every, advance, vat_rate, deposit, note, branch_id)
    values (p_company, public.next_doc_no(p_company, 'LSR'), pid, btrim(p->>'subject'), (p->>'start')::date, (p->>'end')::date, (p->>'rent')::numeric,
            coalesce(nullif(p->>'every', '')::int, 1), coalesce((p->>'advance')::boolean, true), coalesce(nullif(p->>'vat', '')::numeric, 15),
            coalesce(nullif(p->>'deposit', '')::numeric, 0), nullif(btrim(coalesce(p->>'note', '')), ''), br) returning id into v;
  else
    select * into l from public.lessor_leases where id = v and company_id = p_company for update;
    if not found or not coalesce(public.branch_ok(p_company, l.branch_id), false) then raise exception 'العقد غير موجود'; end if;
    if l.status <> 'draft' then raise exception 'العقد المفعّل لا يُعدّل: أنهِه وسجّل عقدا جديدا'; end if;
    update public.lessor_leases set party_id = pid, subject = btrim(p->>'subject'), start_date = (p->>'start')::date, end_date = (p->>'end')::date, rent = (p->>'rent')::numeric,
           every = coalesce(nullif(p->>'every', '')::int, 1), advance = coalesce((p->>'advance')::boolean, true), vat_rate = coalesce(nullif(p->>'vat', '')::numeric, 15),
           deposit = coalesce(nullif(p->>'deposit', '')::numeric, 0), note = nullif(btrim(coalesce(p->>'note', '')), ''), branch_id = br where id = v;
  end if;
  return v;
end $$;

-- draft → active; active → ended (no period after the end date is billed); draft → cancelled.
-- Ending a lease inside a period already billed in advance gives back the unused part (¶81: income only for the days of the lease) by
-- a credit note on that period's invoice, through the usual credit-note path (post_credit_note_cc: «void», VAT, ZATCA, approval rules);
-- a period starting after the end is credited in full. The days are counted to the 3 decimals of a credit-note quantity.
create or replace function public.lessor_lease_status(p_id uuid, p_status text, p_date date, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare l public.lessor_leases; b public.lessor_lease_bills; inv public.sales_invoices; sl bigint; q numeric; cn uuid; e date;
begin
  select * into l from public.lessor_leases where id = p_id for update;
  if not found or not coalesce(public.branch_ok(l.company_id, l.branch_id), false) then raise exception 'العقد غير موجود'; end if;
  perform public.require_fin(l.company_id, 'sales');
  if p_status = 'active' and l.status = 'draft' then update public.lessor_leases set status = 'active' where id = p_id;
  elsif p_status = 'cancelled' and l.status = 'draft' then update public.lessor_leases set status = 'cancelled', end_reason = left(nullif(btrim(coalesce(p_reason, '')), ''), 300) where id = p_id;
  elsif p_status = 'ended' and l.status = 'active' then
    if p_date is null or p_date < l.start_date then raise exception 'تاريخ الإنهاء قبل بداية العقد'; end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب السبب'; end if;
    e := least(p_date, l.end_date);
    update public.lessor_leases set status = 'ended', ended_on = e, end_reason = left(btrim(p_reason), 300) where id = p_id;
    for b in select * from public.lessor_lease_bills where lease_id = p_id and period_end > e and credit_note_id is null and invoice_id is not null order by period_start for update loop
      select * into inv from public.sales_invoices where id = b.invoice_id;
      continue when inv.status is distinct from 'posted';
      if not coalesce(public.fin_can(l.company_id, 'void'), false) then
        raise exception 'فُوترت فترة بعد تاريخ الإنهاء (%): يصدر لها إشعار دائن، ويحتاج ذلك صلاحية الإشعارات الدائنة', b.period_start using errcode = '42501'; end if;
      select id into sl from public.sales_invoice_lines where invoice_id = inv.id order by id limit 1;
      q := case when b.period_start > e then 1 else round((b.period_end - e)::numeric / (b.period_end - b.period_start + 1), 3) end;
      continue when q <= 0;
      cn := public.post_credit_note_cc(l.company_id, jsonb_build_object('kind', 'sales', 'doc', inv.id, 'date', greatest(inv.date, least(current_date, public.riyadh_today())),
              'reason', 'إنهاء عقد التأجير ' || l.no || ' في ' || e || ' — الأيام غير المستخدمة من الفترة ' || b.period_start || ' إلى ' || b.period_end,
              'lines', jsonb_build_array(jsonb_build_object('line', sl, 'qty', q))));
      update public.lessor_lease_bills set credit_note_id = cn, credited = coalesce((select subtotal from public.credit_notes where id = cn), 0) where id = b.id;
    end loop;
  else raise exception 'لا يمكن هذا التغيير على العقد في حالته'; end if;
end $$;

-- branch_guard (last 0272) unchanged except: a sales invoice made by a server path for a known branch (a lease's rent, 0320) takes
-- that branch instead of the caller's default one. The path marks this transaction only (waad.doc_branch = «txid:branch», empty
-- branch = company level), so a call from the app can never choose it.
create or replace function public.branch_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare b public.branches; d uuid; db text := coalesce(current_setting('waad.doc_branch', true), '');
begin
  if tg_table_name = 'payments' and new.branch_id is null and tg_op = 'INSERT' then
    if new.invoice_id is not null then select s.branch_id into new.branch_id from public.sales_invoices s where s.id = new.invoice_id and s.company_id = new.company_id;
    elsif new.bill_id is not null then select x.branch_id into new.branch_id from public.purchase_bills x where x.id = new.bill_id and x.company_id = new.company_id; end if;
  end if;
  if tg_table_name in ('sales_invoices','purchase_bills','payments','sales_orders','purchase_orders') and new.branch_id is null and tg_op = 'INSERT' then
    if tg_table_name = 'sales_invoices' and db <> '' and split_part(db, ':', 1) = txid_current()::text then
      new.branch_id := nullif(split_part(db, ':', 2), '')::uuid;
    else
      select m.branch_id into d from public.members m where m.company_id = new.company_id and m.user_id = auth.uid();
      new.branch_id := d;
    end if;
  end if;
  if new.branch_id is null then return new; end if;
  select * into b from public.branches where id = new.branch_id;
  if not found or b.company_id <> new.company_id then raise exception 'الفرع لا يخص هذه المنشأة'; end if;
  -- documents: the branch's cost centre when none was chosen (a project or another centre stays as chosen)
  if tg_table_name in ('sales_invoices','purchase_bills','purchase_orders') then   -- nested: other tables have no cost_center_id
    if new.cost_center_id is null and b.cost_center_id is not null then new.cost_center_id := b.cost_center_id; end if;
  end if;
  return new;
end $$;

-- every period due by p_through (its start if billed in advance, else its end) and not billed yet becomes a sales invoice to the tenant
create or replace function public.lessor_bill_due(p_company uuid, p_through date) returns int
language plpgsql security definer set search_path = public as $$
declare l public.lessor_leases; r record; itm uuid; iid uuid; vr numeric; reg boolean; n int := 0; thr date := least(coalesce(p_through, public.riyadh_today()), public.riyadh_today()); due date;
begin
  perform public.require_fin(p_company, 'sales');
  select nullif(btrim(coalesce(vat_no, '')), '') is not null into reg from public.companies where id = p_company;
  insert into public.items(company_id, code, name, type, unit) values (p_company, 'LEASE', 'إيجار', 'service', 'فترة') on conflict (company_id, code) do nothing;
  select id into itm from public.items where company_id = p_company and code = 'LEASE';
  -- only the leases of the caller's branches (a company-level lease: who sees every branch); each invoice under its lease's branch
  for l in select * from public.lessor_leases x where x.company_id = p_company and x.status in ('active','ended') and coalesce(public.branch_ok(p_company, x.branch_id), false)
            order by x.no for update loop
    for r in select * from public.lessor_periods(l.start_date, coalesce(l.ended_on, l.end_date), l.every, l.rent) x
              where not exists(select 1 from public.lessor_lease_bills b where b.lease_id = l.id and b.period_start = x.ps) order by x.k loop
      due := case when l.advance then r.ps else r.pe end;
      exit when due > thr;
      vr := case when reg then l.vat_rate else 0 end;
      perform set_config('waad.doc_branch', txid_current()::text || ':' || coalesce(l.branch_id::text, ''), true);
      iid := public.post_sales_invoice_wh(p_company, jsonb_build_object('party', l.party_id, 'date', due, 'due', due,
               'lines', jsonb_build_array(jsonb_build_object('item', itm, 'qty', 1, 'price', r.amount, 'vat', vr)),
               'note', 'عقد تأجير ' || l.no || ' — ' || l.subject || ' — من ' || r.ps || ' إلى ' || r.pe));
      perform set_config('waad.doc_branch', '', true);
      insert into public.lessor_lease_bills(company_id, lease_id, period_start, period_end, amount, invoice_id) values (p_company, l.id, r.ps, r.pe, r.amount, iid);
      n := n + 1;
    end loop;
  end loop;
  return n;
end $$;

-- the tenant's deposit: received Dr bank / Cr 2195; returned Dr 2195 / Cr bank, the part kept (damage, unpaid rent) Cr 4900
create or replace function public.lessor_deposit(p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare l public.lessor_leases; k text := p->>'kind'; d date := coalesce(nullif(p->>'date', '')::date, public.riyadh_today()); kept numeric := round(coalesce(nullif(p->>'kept', '')::numeric, 0), 2);
  jid uuid; v uuid;
begin
  select * into l from public.lessor_leases where id = p_id for update;
  if not found or not coalesce(public.branch_ok(l.company_id, l.branch_id), false) then raise exception 'العقد غير موجود'; end if;
  perform public.require_fin(l.company_id, 'jepost');
  if l.deposit <= 0 then raise exception 'لا تأمين في هذا العقد'; end if;
  if d > public.riyadh_today() then raise exception 'التاريخ في المستقبل'; end if;
  if not exists(select 1 from public.accounts where company_id = l.company_id and code = p->>'account' and parent_code = '1100' and not is_header) then raise exception 'اختر الصندوق أو البنك'; end if;
  perform public.ensure_lessor_accounts(l.company_id);
  if k = 'receive' then
    if l.deposit_status <> 'none' then raise exception 'سُجّل استلام التأمين من قبل'; end if;
    jid := public.post_journal(l.company_id, d, 'تأمين المستأجر — ' || l.no, 'lease', l.id,
             jsonb_build_array(jsonb_build_object('a', p->>'account', 'd', l.deposit), jsonb_build_object('a', '2195', 'c', l.deposit)));
    update public.lessor_leases set deposit_status = 'held' where id = p_id;
  elsif k = 'return' then
    if l.deposit_status <> 'held' then raise exception 'التأمين غير مستلم أو رُدّ من قبل'; end if;
    if kept < 0 or kept > l.deposit then raise exception 'المحتجز أكبر من التأمين'; end if;
    if kept > 0 and length(btrim(coalesce(p->>'reason', ''))) < 3 then raise exception 'اكتب سبب الاحتجاز'; end if;
    jid := public.post_journal(l.company_id, d, 'رد تأمين المستأجر — ' || l.no || coalesce(' — ' || nullif(btrim(coalesce(p->>'reason', '')), ''), ''), 'lease', l.id,
             jsonb_build_array(jsonb_build_object('a', '2195', 'd', l.deposit), jsonb_build_object('a', p->>'account', 'c', l.deposit - kept), jsonb_build_object('a', '4900', 'c', kept)));
    update public.lessor_leases set deposit_status = 'returned' where id = p_id;
  else raise exception 'نوع العملية غير معروف'; end if;
  insert into public.lessor_lease_deposits(company_id, lease_id, kind, date, amount, kept, account, journal_id)
  values (l.company_id, p_id, k, d, case when k = 'receive' then l.deposit else l.deposit - kept end, case when k = 'return' then kept else 0 end, p->>'account', jid) returning id into v;
  return v;
end $$;

-- ¶90 and ¶97: the year's lease income (billed periods starting in the year to p_as_of) and the payments still to be received by year
create or replace function public.lessor_report(p_company uuid, p_as_of date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a date := coalesce(p_as_of, public.riyadh_today());
begin
  if not (coalesce(public.fin_can(p_company, 'sales'), false) or coalesce(public.fin_can(p_company, 'reports'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.need_all_branches(p_company);
  return jsonb_build_object('as_of', a,
    'income', (select coalesce(sum(b.amount - b.credited), 0) from public.lessor_lease_bills b where b.company_id = p_company and b.period_start > (a - interval '1 year')::date and b.period_start <= a),
    'maturity', (select coalesce(jsonb_agg(jsonb_build_object('year', y, 'amount', s) order by y), '[]'::jsonb) from (
        select least(ceil(greatest(x.ps - a, 1) / 365.25)::int, 6) y, sum(x.amount) s
          from public.lessor_leases l cross join lateral public.lessor_periods(l.start_date, coalesce(l.ended_on, l.end_date), l.every, l.rent) x
         where l.company_id = p_company and l.status = 'active' and x.ps > a
           and not exists(select 1 from public.lessor_lease_bills b where b.lease_id = l.id and b.period_start = x.ps)
         group by 1) q),
    'deposits_held', (select coalesce(sum(deposit), 0) from public.lessor_leases where company_id = p_company and deposit_status = 'held'),
    'active', (select count(*) from public.lessor_leases where company_id = p_company and status = 'active'));
end $$;
revoke all on function public.lessor_periods(date, date, int, numeric) from public, anon, authenticated;
revoke all on function public.lessor_lease_save(uuid, jsonb), public.lessor_lease_status(uuid, text, date, text), public.lessor_bill_due(uuid, date), public.lessor_deposit(uuid, jsonb),
  public.lessor_report(uuid, date) from public, anon;
grant execute on function public.lessor_lease_save(uuid, jsonb), public.lessor_lease_status(uuid, text, date, text), public.lessor_bill_due(uuid, date), public.lessor_deposit(uuid, jsonb),
  public.lessor_report(uuid, date) to authenticated;

/* ===================== 4. operating segments (IFRS 8) ===================== */
-- ¶5: a segment is a part of the business whose results management reviews separately; here the company names its segments by one
-- basis (branches, cost centres or the values of one analytic dimension), each branch/centre/value in one segment at most.
-- ¶23: profit or loss, ¶23–24 assets and liabilities per segment; ¶28: reconciliation to the company's totals (the «unallocated» row);
-- ¶34: a customer giving 10% or more of revenue.
create table if not exists public.fin_segments (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  code text not null check (length(btrim(code)) between 1 and 20),
  name text not null check (length(btrim(name)) between 2 and 80), name_en text check (name_en is null or length(name_en) <= 80),
  basis text not null check (basis in ('branch','cc','dim')),
  members uuid[] not null default '{}',
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (company_id, code)
);
alter table public.fin_segments enable row level security;
revoke all on public.fin_segments from public, anon, authenticated;
grant select on public.fin_segments to authenticated;
drop policy if exists fin_segments_read on public.fin_segments;
create policy fin_segments_read on public.fin_segments for select using (company_id in (select public.perm_cos('reports')) or company_id in (select public.perm_cos('coa')));
drop trigger if exists a0_ro_guard on public.fin_segments;
create trigger a0_ro_guard before insert or update or delete on public.fin_segments for each row execute function public.ro_guard();
drop trigger if exists audit_fin_segments on public.fin_segments;
create trigger audit_fin_segments after insert or update or delete on public.fin_segments for each row execute function public.audit_trigger();

create or replace function public.segment_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; b text := p->>'basis'; ms uuid[]; act boolean := coalesce((p->>'active')::boolean, true);
begin
  perform public.require_fin(p_company, 'coa');
  if b not in ('branch','cc','dim') then raise exception 'اختر أساس القطاعات'; end if;
  select coalesce(array_agg(distinct x::uuid), '{}') into ms from jsonb_array_elements_text(coalesce(p->'members', '[]')) x;
  if act and cardinality(ms) = 0 then raise exception 'اختر ما يدخل في القطاع'; end if;
  if b = 'branch' and exists(select 1 from unnest(ms) m where not exists(select 1 from public.branches where id = m and company_id = p_company)) then raise exception 'فرع لا يخص المنشأة'; end if;
  if b = 'cc' and exists(select 1 from unnest(ms) m where not exists(select 1 from public.cost_centers where id = m and company_id = p_company)) then raise exception 'مركز تكلفة لا يخص المنشأة'; end if;
  if b = 'dim' and (exists(select 1 from unnest(ms) m where not exists(select 1 from public.analytic_values where id = m and company_id = p_company))
                    or (select count(distinct slot) from public.analytic_values where id = any(ms)) > 1) then raise exception 'القيم من بُعد تحليلي واحد في المنشأة'; end if;
  if act and exists(select 1 from public.fin_segments where company_id = p_company and active and id is distinct from v and basis <> b) then
    raise exception 'كل القطاعات على أساس واحد (المعيار الدولي 8): أوقف القطاعات الأخرى أو اختر أساسها'; end if;
  if act and exists(select 1 from public.fin_segments where company_id = p_company and active and id is distinct from v and members && ms) then
    raise exception 'عنصر داخل في قطاع آخر: كل عنصر في قطاع واحد'; end if;
  if v is null then
    insert into public.fin_segments(company_id, code, name, name_en, basis, members, active)
    values (p_company, btrim(p->>'code'), btrim(p->>'name'), nullif(btrim(coalesce(p->>'name_en', '')), ''), b, ms, act) returning id into v;
  else
    update public.fin_segments set code = btrim(p->>'code'), name = btrim(p->>'name'), name_en = nullif(btrim(coalesce(p->>'name_en', '')), ''), basis = b, members = ms, active = act
     where id = v and company_id = p_company;
    if not found then raise exception 'القطاع غير موجود'; end if;
  end if;
  return v;
end $$;

create or replace function public.segment_report(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o jsonb;
begin
  perform public.require_fin(p_company, 'reports');
  perform public.need_all_branches(p_company);   -- every journal line of the company, by segment (0306 reports alike)
  if p_from is null or p_to is null or p_to < p_from then raise exception 'تحقق من التواريخ'; end if;
  with segs as (select id, code, name, name_en, basis, members from public.fin_segments where company_id = p_company and active),
  x as (
    select (select s.id from segs s where (s.basis = 'branch' and l.branch_id = any(s.members)) or (s.basis = 'cc' and l.cost_center_id = any(s.members))
              or (s.basis = 'dim' and exists(select 1 from public.journal_line_dims d where d.line_id = l.id
                    and (d.d1 = any(s.members) or d.d2 = any(s.members) or d.d3 = any(s.members) or d.d4 = any(s.members) or d.d5 = any(s.members)
                      or d.d6 = any(s.members) or d.d7 = any(s.members) or d.d8 = any(s.members) or d.d9 = any(s.members) or d.d10 = any(s.members))))
             order by s.code limit 1) seg,
           a.type typ, l.debit - l.credit amt
      from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
      join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
     where l.company_id = p_company and e.date <= p_to and a.type in ('rev','exp','asset','liab')
       and (a.type in ('asset','liab') or (e.date >= p_from and e.source <> 'closing'
            and not (e.source = 'reversal' and exists(select 1 from public.journal_entries c where c.id = e.reverses and c.source = 'closing'))))),
  tot as (select coalesce(-sum(amt) filter (where typ = 'rev'), 0) rev, coalesce(sum(amt) filter (where typ = 'exp'), 0) exp,
                 coalesce(-sum(amt) filter (where typ in ('rev','exp')), 0) prof, coalesce(sum(amt) filter (where typ = 'asset'), 0) ast,
                 coalesce(-sum(amt) filter (where typ = 'liab'), 0) lia from x),
  rows as (select s.id, s.code, s.name, s.name_en, coalesce(-sum(x.amt) filter (where x.typ = 'rev'), 0) rev, coalesce(sum(x.amt) filter (where x.typ = 'exp'), 0) exp,
                  coalesce(-sum(x.amt) filter (where x.typ in ('rev','exp')), 0) prof, coalesce(sum(x.amt) filter (where x.typ = 'asset'), 0) ast,
                  coalesce(-sum(x.amt) filter (where x.typ = 'liab'), 0) lia
             from (select id, code, name, name_en from segs union all select null, null, null, null) s left join x on x.seg is not distinct from s.id
            group by s.id, s.code, s.name, s.name_en),
  cust as (select i.party_id, sum(i.subtotal) - coalesce((select sum(c.subtotal) from public.credit_notes c where c.company_id = p_company and c.kind = 'sales'
                    and c.party_id = i.party_id and c.date between p_from and p_to), 0) s
             from public.sales_invoices i where i.company_id = p_company and i.status = 'posted' and not coalesce(i.is_opening, false) and i.date between p_from and p_to
            group by i.party_id)
  select jsonb_build_object('from', p_from, 'to', p_to, 'basis', (select basis from segs limit 1),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'code', coalesce(r.code, ''), 'name', coalesce(r.name, 'غير موزع'), 'name_en', r.name_en, 'unallocated', r.id is null,
              'revenue', r.rev, 'expense', r.exp, 'profit', r.prof, 'assets', r.ast, 'liabilities', r.lia) order by r.id is null, r.code) from rows r), '[]'::jsonb),
    'total', (select jsonb_build_object('revenue', rev, 'expense', exp, 'profit', prof, 'assets', ast, 'liabilities', lia) from tot),
    'major_customers', coalesce((select jsonb_agg(jsonb_build_object('party', q.party_id, 'name', p.name, 'revenue', q.s, 'pct', round(q.s * 100 / t.rev, 1)) order by q.s desc)
       from cust q join public.parties p on p.id = q.party_id cross join tot t where t.rev > 0 and q.s >= t.rev * 0.10), '[]'::jsonb))
    into o;
  return o;
end $$;
revoke all on function public.segment_save(uuid, jsonb), public.segment_report(uuid, date, date) from public, anon;
grant execute on function public.segment_save(uuid, jsonb), public.segment_report(uuid, date, date) to authenticated;

/* ===================== 5. earnings per share (IAS 33) ===================== */
-- ¶10 basic EPS = profit attributable to ordinary shareholders ÷ weighted average ordinary shares outstanding; ¶12 preference
-- dividends come off the profit; ¶19–20 shares weighted by the days they were outstanding; ¶26, ¶64 a bonus issue or split changes
-- the shares without resources, so every period before it is adjusted as if it had always been; ¶31–33 diluted EPS adds the potential
-- ordinary shares and the profit effect (given by the accountant: options, convertibles); ¶41 a potential share that would raise EPS
-- (antidilutive) is left out, so diluted EPS is never above basic for a profit.
create table if not exists public.share_events (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  date date not null,
  kind text not null check (kind in ('opening','issue','buyback','split')),
  shares numeric(20,6) not null check (shares > 0),                    -- a count, or the factor of a split / bonus issue (2 = two for one, 1.1 = one bonus for ten)
  note text check (note is null or length(note) <= 300),
  status text not null default 'active' check (status in ('active','void')),
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index if not exists share_events_co on public.share_events(company_id, date);
alter table public.share_events enable row level security;
revoke all on public.share_events from public, anon, authenticated;
grant select on public.share_events to authenticated;
drop policy if exists share_events_read on public.share_events;
create policy share_events_read on public.share_events for select using (company_id in (select public.perm_cos('reports')) or company_id in (select public.perm_cos('coa')));
drop trigger if exists a0_ro_guard on public.share_events;
create trigger a0_ro_guard before insert or update or delete on public.share_events for each row execute function public.ro_guard();
drop trigger if exists audit_share_events on public.share_events;
create trigger audit_share_events after insert or update or delete on public.share_events for each row execute function public.audit_trigger();

create or replace function public.share_event_save(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid; k text := p->>'kind'; n numeric := nullif(p->>'shares', '')::numeric;
begin
  perform public.require_fin(p_company, 'coa');
  if k not in ('opening','issue','buyback','split') then raise exception 'اختر نوع الحركة'; end if;
  if n is null or n <= 0 then raise exception 'أدخل عدد الأسهم أو معامل التجزئة'; end if;
  if k = 'split' and n = 1 then raise exception 'معامل التجزئة لا يساوي 1'; end if;
  if k <> 'split' and n <> trunc(n) then raise exception 'عدد الأسهم رقم صحيح'; end if;
  if k = 'opening' and exists(select 1 from public.share_events where company_id = p_company and kind = 'opening' and status = 'active') then raise exception 'الرصيد الافتتاحي للأسهم مسجل: ألغه أولا'; end if;
  insert into public.share_events(company_id, date, kind, shares, note) values (p_company, (p->>'date')::date, k, n, nullif(btrim(coalesce(p->>'note', '')), '')) returning id into v;
  return v;
end $$;
create or replace function public.share_event_void(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.share_events where id = p_id;
  if c is null then raise exception 'الحركة غير موجودة'; end if;
  perform public.require_fin(c, 'coa');
  update public.share_events set status = 'void' where id = p_id and status = 'active';
end $$;

-- the weighted average of ordinary shares in [from, to], every count expressed after all splits up to «to» (pure over the events)
create or replace function public.eps_wavg(p_company uuid, p_from date, p_to date) returns numeric
language sql stable security definer set search_path = public as $$
  with ev as (select e.date, e.kind, e.shares,
                     coalesce((select exp(sum(ln(s.shares))) from public.share_events s where s.company_id = p_company and s.status = 'active' and s.kind = 'split'
                                and s.date > e.date and s.date <= p_to), 1) f
                from public.share_events e where e.company_id = p_company and e.status = 'active' and e.kind <> 'split' and e.date <= p_to),
       dd as (select generate_series(p_from, p_to, interval '1 day')::date d)
  select round(coalesce(sum((select coalesce(sum(case when ev.kind = 'buyback' then -ev.shares else ev.shares end * ev.f), 0) from ev where ev.date <= dd.d)), 0) / (p_to - p_from + 1), 4)
    from dd
$$;
revoke all on function public.eps_wavg(uuid, date, date) from public, anon, authenticated;

create or replace function public.eps_calc(p_company uuid, p_from date, p_to date, p jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare prof numeric; pref numeric := coalesce(nullif(p->>'pref', '')::numeric, 0); dsh numeric := coalesce(nullif(p->>'dil_shares', '')::numeric, 0);
  dpr numeric := coalesce(nullif(p->>'dil_profit', '')::numeric, 0); w numeric; basic numeric; dil numeric; earn numeric; endsh numeric;
begin
  perform public.require_fin(p_company, 'reports');
  perform public.need_all_branches(p_company);   -- the company's whole profit
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 3660 then raise exception 'تحقق من التواريخ'; end if;
  if dsh < 0 or pref < 0 then raise exception 'الأرقام لا تكون سالبة'; end if;
  select coalesce(sum(l.credit - l.debit), 0) into prof from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
    join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
   where l.company_id = p_company and a.type in ('rev','exp') and e.date between p_from and p_to and e.source <> 'closing'
     and not (e.source = 'reversal' and exists(select 1 from public.journal_entries o where o.id = e.reverses and o.source = 'closing'));
  w := public.eps_wavg(p_company, p_from, p_to);
  endsh := public.eps_wavg(p_company, p_to, p_to);
  earn := prof - pref;
  basic := case when w > 0 then round(earn / w, 4) end;
  dil := case when w + dsh > 0 then round((earn + dpr) / (w + dsh), 4) end;
  return jsonb_build_object('profit', prof, 'pref', pref, 'earnings', earn, 'wavg', w, 'shares_end', endsh, 'basic', basic,
    'dil_shares', dsh, 'dil_profit', dpr, 'diluted_raw', dil,
    'antidilutive', basic is not null and dil is not null and dil > basic,
    'diluted', case when basic is null then null when dil is null or dil > basic then basic else dil end);
end $$;
revoke all on function public.share_event_save(uuid, jsonb), public.share_event_void(uuid), public.eps_calc(uuid, date, date, jsonb) from public, anon;
grant execute on function public.share_event_save(uuid, jsonb), public.share_event_void(uuid), public.eps_calc(uuid, date, date, jsonb) to authenticated;

/* ===================== 6. the group accountant: reads the consolidation, changes nothing ===================== */
-- the group's owner names a user who already works in one of the group's companies (any role); that user then reads every group
-- report (group_need) without a role in each company. Every function that changes the group's settings asks for the owner (group_need_w).
create table if not exists public.group_readers (
  group_id uuid not null references public.company_groups(id) on delete cascade,
  user_id uuid not null,
  active boolean not null default true,
  added_by uuid default auth.uid(), added_at timestamptz not null default now(), removed_at timestamptz,
  primary key (group_id, user_id)
);
create index if not exists group_readers_user on public.group_readers(user_id);
alter table public.group_readers enable row level security;
revoke all on public.group_readers from public, anon, authenticated;
grant select on public.group_readers to authenticated;
drop policy if exists group_readers_read on public.group_readers;
create policy group_readers_read on public.group_readers for select using (group_id in (select public.my_group_ids()) or user_id = (select auth.uid()));
-- the audit trail: the table has no company, so each grant or removal is written to the change log of every company of the group
-- (the owner of each sees who opened the group's figures to whom), in the shape of audit_trigger
create or replace function public.group_readers_audit() returns trigger language plpgsql security definer set search_path = public as $$
declare r jsonb := to_jsonb(coalesce(new, old)); h json; v_ip text; v_via text;
begin
  if public.purging() then return coalesce(new, old); end if;
  begin h := nullif(current_setting('request.headers', true), '')::json; exception when others then h := null; end;
  v_ip := left(nullif(btrim(coalesce(h->>'cf-connecting-ip', split_part(coalesce(h->>'x-forwarded-for', ''), ',', 1), h->>'x-real-ip', '')), ''), 64);
  v_via := case when h is null and auth.uid() is null then 'server' else 'app' end;
  insert into public.audit_log(company_id, actor, action, entity, entity_id, data, ip, via)
  select c.id, auth.uid(), lower(tg_op), tg_table_name, r->>'user_id',
         case when tg_op = 'UPDATE' then jsonb_build_object('old', to_jsonb(old), 'new', to_jsonb(new)) else r end, v_ip, v_via
    from public.companies c where c.group_id = (r->>'group_id')::uuid;
  return coalesce(new, old);
end $$;
revoke all on function public.group_readers_audit() from public, anon, authenticated;
drop trigger if exists audit_group_readers on public.group_readers;
create trigger audit_group_readers after insert or update or delete on public.group_readers for each row execute function public.group_readers_audit();

create or replace function public.group_reader_can(p_group uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.aal_ok(), false)
     and exists(select 1 from public.group_readers r where r.group_id = p_group and r.user_id = (select auth.uid()) and r.active
                  and exists(select 1 from public.members m join public.companies c on c.id = m.company_id
                              where c.group_id = p_group and m.user_id = r.user_id and public.member_live(m.employee_id, m.role)))
     -- the owner still holds owner / admin / finance in every company of the group (as group_can asks of him)
     and exists(select 1 from public.company_groups g where g.id = p_group
                  and not exists(select 1 from public.companies c where c.group_id = p_group
                                   and not exists(select 1 from public.members m where m.company_id = c.id and m.user_id = g.owner
                                                    and (m.role in ('owner','admin','finance') or m.extra_roles && array['admin','finance']))))
$$;
revoke all on function public.group_reader_can(uuid) from public, anon, authenticated;

create or replace function public.group_need(p_group uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not (coalesce(public.group_can(p_group), false) or coalesce(public.group_reader_can(p_group), false)) then
    raise exception 'تقارير المجموعة لمالك المجموعة ومحاسب المجموعة فقط' using errcode = '42501'; end if;
  if not exists(select 1 from public.companies c where c.group_id = p_group and public.tier_ok(c.id, 'enterprise')) then raise exception 'مجموعات الشركات في باقة «مؤسسات»'; end if;
end $$;
create or replace function public.group_need_w(p_group uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.group_can(p_group), false) then raise exception 'إعدادات المجموعة لمالك المجموعة فقط' using errcode = '42501'; end if;
  if not exists(select 1 from public.companies c where c.group_id = p_group and public.tier_ok(c.id, 'enterprise')) then raise exception 'مجموعات الشركات في باقة «مؤسسات»'; end if;
end $$;
revoke all on function public.group_need_w(uuid) from public, anon, authenticated;

create or replace function public.group_reader_add(p_group uuid, p_email text) returns uuid
language plpgsql security definer set search_path = public as $$
declare u uuid;
begin
  perform public.group_need_w(p_group);
  select id into u from auth.users where lower(email) = lower(btrim(coalesce(p_email, '')));
  if u is null or not exists(select 1 from public.members m join public.companies c on c.id = m.company_id where c.group_id = p_group and m.user_id = u) then
    raise exception 'لا يوجد مستخدم بهذا البريد في شركات المجموعة: أضفه مستخدما في إحداها أولا'; end if;
  if u = (select owner from public.company_groups where id = p_group) then raise exception 'مالك المجموعة يقرأ تقاريرها أصلا'; end if;
  insert into public.group_readers(group_id, user_id) values (p_group, u)
  on conflict (group_id, user_id) do update set active = true, removed_at = null, added_by = (select auth.uid()), added_at = now();
  return u;
end $$;
create or replace function public.group_reader_remove(p_group uuid, p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.group_need_w(p_group);
  update public.group_readers set active = false, removed_at = now() where group_id = p_group and user_id = p_user and active;
  if not found then raise exception 'غير موجود'; end if;
end $$;
create or replace function public.group_readers_list(p_group uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.group_need_w(p_group);
  return coalesce((select jsonb_agg(jsonb_build_object('user_id', r.user_id, 'email', u.email, 'active', r.active, 'added_at', r.added_at, 'removed_at', r.removed_at) order by r.active desc, r.added_at desc)
    from public.group_readers r left join auth.users u on u.id = r.user_id where r.group_id = p_group), '[]'::jsonb);
end $$;
-- the group of this company, for its accountant: the companies' names only (no subscription details), marked «reader»
create or replace function public.my_group_read(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', g.id, 'name', g.name, 'reader', true, 'companies', coalesce((
    select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'vat_no', c.vat_no, 'cr_no', c.cr_no, 'member', exists(select 1 from public.members m where m.company_id = c.id and m.user_id = (select auth.uid())))
           order by c.created_at) from public.companies c where c.group_id = g.id), '[]'))
    from public.companies co join public.company_groups g on g.id = co.group_id
   where co.id = p_company and exists(select 1 from public.members m where m.company_id = p_company and m.user_id = (select auth.uid()))
     and g.owner is distinct from (select auth.uid()) and public.group_reader_can(g.id)
$$;
revoke all on function public.group_reader_add(uuid, text), public.group_reader_remove(uuid, uuid), public.group_readers_list(uuid), public.my_group_read(uuid) from public, anon;
grant execute on function public.group_reader_add(uuid, text), public.group_reader_remove(uuid, uuid), public.group_readers_list(uuid), public.my_group_read(uuid) to authenticated;

-- the functions that change the group's settings: the owner only. Their live bodies (with every later patch) are kept and only
-- group_need → group_need_w is swapped; a function already swapped (the block run again) is left as it is.
do $$ declare f text; d text; begin
  foreach f in array array['public.group_currency_set(uuid, text, numeric)', 'public.group_fa_link(uuid, uuid, uuid, text)', 'public.group_fa_unlink(uuid)',
    'public.group_ic_settings(uuid, numeric)', 'public.group_link_parties(uuid)', 'public.group_map_set(uuid, jsonb)', 'public.group_pres_set(uuid, text)',
    'public.group_upi_delete(uuid)', 'public.group_upi_set(uuid, date, uuid, uuid, numeric, numeric, text)', 'public.group_zakat_file(uuid, date, date, text)',
    'public.group_zakat_save(uuid, jsonb)'] loop
    d := pg_get_functiondef(f::regprocedure);
    continue when position('public.group_need(' in d) = 0 and position('public.group_need_w(' in d) > 0;
    if position('public.group_need(' in d) = 0 then raise exception '0320: % no longer calls group_need', f; end if;
    execute replace(d, 'public.group_need(', 'public.group_need_w(');
  end loop; end $$;
