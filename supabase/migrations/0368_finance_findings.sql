-- 0368: finance, sales and stock findings of the 500-person trial company (B1 to B28, 2026-12-26).
--  1. A voucher is cancelled by a dated counter voucher (same direction, negative amount) and the reversal of its entry; nothing is deleted.
--  2. What is paid on a document is worked out in one place (paid_on / pay_signed): a refund is taken away, never added.
--  3. Foreign currency: quantity x price is rounded once, in the currency; riyals come from the document's total, not from a rounded unit price.
--  4. The list price a discount is measured against is changed by a permission of its own («تعديل أسعار البيع»), which people who only sell do not start with.
--  5. Opening balances and advance invoices are not sales, and only money is «collected»; opening balances are no purchases, VAT of the period or cash movements.
-- Functions are patched on their live bodies (as in 0366), so what a parallel migration changed in them stays.

create or replace function public.zz_p368(p_fn text, p_old text, p_new text) returns void language plpgsql set search_path = public as $$
declare f record; d text; n int := 0;
begin
  for f in select p.oid from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.proname = p_fn loop
    d := pg_get_functiondef(f.oid);
    if position(p_old in p_new) > 0 and position(p_new in d) > 0 then n := n + 1;   -- already done
    elsif position(p_old in d) > 0 then execute replace(d, p_old, p_new); n := n + 1;
    elsif position(p_new in d) > 0 then n := n + 1; end if;
  end loop;
  if n = 0 then raise exception '0368: % has no %', p_fn, left(p_old, 90); end if;
end $$;

-- the same by regular expression, every place in the function
create or replace function public.zz_r368(p_fn text, p_re text, p_new text, p_done text) returns void language plpgsql set search_path = public as $$
declare f record; d text; e text; n int := 0;
begin
  for f in select p.oid from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.proname = p_fn loop
    d := pg_get_functiondef(f.oid);
    if position(p_done in d) > 0 then n := n + 1; continue; end if;
    e := regexp_replace(d, p_re, p_new, 'g');
    if e <> d then execute e; n := n + 1; end if;
  end loop;
  if n = 0 then raise exception '0368: % does not match %', p_fn, left(p_re, 90); end if;
end $$;

/* ================= 1. cancelling a voucher ================= */
alter table public.payments add column if not exists void_of uuid references public.payments(id);
alter table public.payments add column if not exists void_reason text;
alter table public.payments drop constraint if exists payments_amount_check;
alter table public.payments add constraint payments_amount_check check ((void_of is null and amount > 0) or (void_of is not null and amount < 0));
create unique index if not exists payments_void_of_one on public.payments(void_of) where void_of is not null;
alter table public.wht_records add column if not exists void_on date;
alter table public.legal_collections add column if not exists void_on date;
create or replace view public.legal_collections_vis with (security_invoker = false) as
  select id, execution_id, company_id, kind, received_on, amount, ref, payment_id, invoice_id, note, created_by, created_at from public.legal_collections
   where void_on is null and (execution_id is null or not (execution_id in (select public.legal_hidden_ids())));

-- what a voucher takes off its document: a refund to the customer (or from the supplier) puts it back
create or replace function public.pay_signed(p_dir text, p_inv uuid, p_bill uuid, p_amount numeric) returns numeric
language sql immutable as $$   -- no settings of its own, so the planner folds it into the query
  select case when (p_dir = 'out' and p_inv is not null) or (p_dir = 'in' and p_bill is not null) then -p_amount else p_amount end $$;
create or replace function public.paid_on(p_doc uuid) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce((select sum(public.pay_signed(direction, invoice_id, bill_id, amount)) from public.payments where invoice_id = p_doc or bill_id = p_doc), 0)
       + coalesce((select sum(total) from public.credit_notes where doc_id = p_doc), 0) $$;
revoke all on function public.pay_signed(text, uuid, uuid, numeric) from public, anon, authenticated;
revoke all on function public.paid_on(uuid) from public, anon, authenticated;

-- the counter voucher of one voucher (internal: the callers check the permission and post the entry)
create or replace function public.pay_mirror(p_id uuid, p_date date, p_reason text) returns text
language plpgsql security definer set search_path = public as $$
declare y public.payments; v_no text; nid uuid;
begin
  select * into y from public.payments where id = p_id for update;
  if y.void_of is not null then raise exception 'هذا سند إلغاء ولا يُلغى'; end if;
  if exists(select 1 from public.payments where void_of = p_id) then raise exception 'السند ملغى مسبقا'; end if;
  v_no := public.next_doc_no(y.company_id, case y.direction when 'in' then 'RV' else 'PV' end);
  insert into public.payments(company_id, no, direction, party_id, invoice_id, bill_id, date, amount, account_code, note, currency, fx_amount, fx_rate, branch_id, void_of, void_reason)
  values (y.company_id, v_no, y.direction, y.party_id, y.invoice_id, y.bill_id, p_date, -y.amount, y.account_code, left('إلغاء السند ' || y.no || ': ' || p_reason, 500),
          y.currency, -y.fx_amount, y.fx_rate, y.branch_id, y.id, left(p_reason, 300)) returning id into nid;
  if y.branch_id is null then update public.payments set branch_id = null where id = nid and branch_id is not null; end if;   -- the branch of the original, even none
  return v_no;
end $$;
revoke all on function public.pay_mirror(uuid, date, text) from public, anon, authenticated;

-- what the cancellation does not undo, in words: the screen says it before and after (internal, and for who may cancel)
create or replace function public.payment_void_stays(p_id uuid) returns text[] language sql stable security definer set search_path = public as $$
  with y as (select * from public.payments where id = p_id)
  select coalesce(array_agg(t order by o), '{}') from (
    select 1 o, format('يبقى إشعار خصم السداد المبكر %s بقيمة %s على الفاتورة، والضريبة مخفضة به: إن سقط حق العميل في الخصم فأصدر عليها إشعارا مدينا بقيمته', n.no, n.total) t
      from public.credit_notes n, y where n.doc_id = y.invoice_id and n.created_at = y.created_at and n.reason like 'خصم سداد مبكر%'
    union all select 2, format('تبقى تسوية التحصيل %s وأذونات التسليم فيها مسوّاة: سجّل القبض الصحيح بسند جديد', c.no) from public.cod_settlements c, y where c.company_id = y.company_id and y.id = any(c.payments)
    union all select 3, format('يبقى الاعتماد المستندي %s مسوّى: سجّل السداد الصحيح بسند جديد', l.no) from public.letters_of_credit l, y where l.company_id = y.company_id and l.status = 'settled' and l.closed_on = y.date and y.note = 'سداد بالاعتماد المستندي ' || l.no
    union all select 4, format('السند ضمن دفعة الموردين %s: إن لم ترسل ملفها للبنك فنزّله من جديد، فلن يظهر فيه', b.no) from public.payment_batches b, y where b.id = y.batch_id) z $$;
revoke all on function public.payment_void_stays(uuid) from public, anon, authenticated;
create or replace function public.payment_void_info(p_id uuid) returns text[] language plpgsql stable security definer set search_path = public as $$
declare y public.payments;
begin
  select * into y from public.payments where id = p_id;
  if not found then raise exception 'السند غير موجود'; end if;
  perform public.require_fin(y.company_id, 'void');
  if not coalesce(public.branch_ok(y.company_id, y.branch_id), false) then raise exception 'الفرع خارج فروعك' using errcode = '42501'; end if;
  return public.payment_void_stays(p_id);
end $$;
revoke all on function public.payment_void_info(uuid) from public, anon;
grant execute on function public.payment_void_info(uuid) to authenticated;
-- the bank file of a supplier batch: what is still to be paid, never a cancelled voucher; and how many were cancelled (the caller's own row rules)
create or replace function public.payment_batch_lines(p_batch uuid) returns table(party_id uuid, amount numeric, bill_id uuid, no text, date date, account_code text, currency text, fx_amount numeric)
language sql stable security invoker set search_path = public as $$
  select y.party_id, y.amount, y.bill_id, y.no, y.date, y.account_code, y.currency, y.fx_amount from public.payments y
   where y.batch_id = p_batch and y.void_of is null and not exists(select 1 from public.payments v where v.void_of = y.id) order by y.no $$;
create or replace function public.payment_batch_voids(p_company uuid) returns table(batch_id uuid, n bigint, amount numeric)
language sql stable security invoker set search_path = public as $$
  select y.batch_id, count(*), sum(y.amount) from public.payments v join public.payments y on y.id = v.void_of where v.company_id = p_company and y.batch_id is not null group by 1 $$;
revoke all on function public.payment_batch_lines(uuid) from public, anon;
revoke all on function public.payment_batch_voids(uuid) from public, anon;
grant execute on function public.payment_batch_lines(uuid) to authenticated;
grant execute on function public.payment_batch_voids(uuid) to authenticated;

create or replace function public.payment_void(p_id uuid, p_date date, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare y public.payments; x public.payments; w public.wht_records; ids uuid[]; i uuid; rsn text := btrim(coalesce(p_reason, '')); nos text[] := '{}'; olds text[] := '{}'; n int := 0; b int := 0; k int; m record; j uuid[]; ex uuid;
begin
  select * into y from public.payments where id = p_id;
  if not found then raise exception 'السند غير موجود'; end if;
  perform public.require_fin(y.company_id, 'void');
  perform public.require_fin(y.company_id, case when (select kind from public.parties where id = y.party_id) = 'supplier' then 'purch' else 'sales' end);
  if y.account_code = '1995' then perform public.require_fin(y.company_id, 'sales'); perform public.require_fin(y.company_id, 'purch'); end if;   -- a netting is on both sides
  if not coalesce(public.branch_ok(y.company_id, y.branch_id), false) then raise exception 'الفرع خارج فروعك' using errcode = '42501'; end if;
  if length(rsn) < 3 then raise exception 'اكتب سبب الإلغاء'; end if;
  if p_date is null or p_date > public.riyadh_today() then raise exception 'تاريخ الإلغاء لا يكون في المستقبل'; end if;
  if p_date < y.date then raise exception 'تاريخ الإلغاء قبل تاريخ السند'; end if;
  if y.void_of is not null then raise exception 'هذا سند إلغاء ولا يُلغى'; end if;
  -- a voucher made by another screen is undone there
  if exists(select 1 from public.cheques where payment_id = y.id) then raise exception 'هذا سند شيك: سجّل الشيك مرتجعا أو ملغى من «الشيكات»'; end if;
  if exists(select 1 from public.pos_returns where payment_id = y.id) then raise exception 'هذا رد مبلغ لمرتجع نقطة البيع ولا يُلغى'; end if;
  if exists(select 1 from public.prepay_applications where payment_id = y.id) or y.account_code = '2175' then raise exception 'هذا خصم دفعة مقدمة داخل الفاتورة: يُصحح بإشعار دائن على الفاتورة'; end if;
  if y.account_code in ('2190', '5975') then raise exception 'دفع ببطاقة هدية أو نقاط ولاء: يُصحح بمرتجع على الفاتورة'; end if;
  if exists(select 1 from public.sales_invoices s where s.id = y.invoice_id and s.pos_shift_id is not null and s.created_at = y.created_at) then
    raise exception 'قبض من بيع نقطة البيع: يُرد بمرتجع من نقطة البيع حتى يبقى حساب الوردية صحيحا'; end if;
  if y.account_code = '1290' and exists(select 1 from public.vat_bad_debts where invoice_id = y.invoice_id) then
    raise exception 'سُجلت تسوية ضريبة لهذا الدين المعدوم: ألغِ التسوية من مركز الضرائب أولا'; end if;
  -- vouchers recorded together are cancelled together: net + withheld tax, payment + early discount, both sides of a netting
  select * into w from public.wht_records where (payment_id = y.id or tax_payment_id = y.id) and void_on is null for update;
  if found then
    if w.remitted_at is not null then raise exception 'ضريبة الاستقطاع على هذه الدفعة سُددت للهيئة: صحّحها مع محاسبك بقيد يدوي'; end if;
    ids := array_remove(array[w.payment_id, w.tax_payment_id], null);
  elsif y.account_code = '1995' then
    ids := array(select z.id from public.payments z where z.company_id = y.company_id and z.account_code = '1995' and z.created_at = y.created_at order by z.no);
  else
    ids := array(select z.id from public.payments z where z.company_id = y.company_id and z.void_of is null and z.created_at = y.created_at and z.direction = y.direction
                    and coalesce(z.invoice_id, z.bill_id) = coalesce(y.invoice_id, y.bill_id) and (z.account_code in ('5965', '4960') or y.account_code in ('5965', '4960')) order by z.no);
    if not (y.id = any(ids)) then ids := array[y.id] || ids; end if;
  end if;
  -- documents first (as record_payment does), then the vouchers
  perform 1 from public.sales_invoices where id in (select invoice_id from public.payments where id = any(ids)) order by id for update;
  perform 1 from public.purchase_bills where id in (select bill_id from public.payments where id = any(ids)) order by id for update;
  if exists(select 1 from public.sales_invoices s join public.payments z on z.invoice_id = s.id where z.id = any(ids) and s.status <> 'posted')
     or exists(select 1 from public.purchase_bills s join public.payments z on z.bill_id = s.id where z.id = any(ids) and s.status <> 'posted') then raise exception 'المستند غير موجود أو ملغى'; end if;
  foreach i in array ids loop
    select * into x from public.payments where id = i;
    if not coalesce(public.branch_ok(x.company_id, x.branch_id), false) then raise exception 'الفرع خارج فروعك' using errcode = '42501'; end if;
    j := array(select e.id from public.journal_entries e where e.company_id = x.company_id and e.source_id = i and e.reverses is null and not exists(select 1 from public.journal_entries r where r.reverses = e.id));
    -- a module closed on its own (0286) stays closed for the cancellation too
    for m in select l.module, l.through from public.module_locks l join public.journal_entries e on e.id = any(j)
              where l.company_id = x.company_id and l.module = any(public.je_module(e.source)) and p_date <= l.through loop
      raise exception 'وحدة % مقفلة حتى %: لا يُسجّل فيها مستند بتاريخ قبل ذلك', m.module, m.through using errcode = '22023'; end loop;
    n := n + cardinality(j);
    -- the bank line it was matched with is open again (for the right voucher); a reconciliation still open drops it, a finished one keeps it:
    -- the original and its reversal both show in the next one and come to nothing
    update public.bank_lines set status = 'open', journal_line_id = null
     where company_id = x.company_id and journal_line_id in (select l.id from public.journal_lines l where l.entry_id = any(j));
    get diagnostics k = row_count; b := b + k;
    delete from public.bank_cleared c using public.bank_recons r where r.id = c.recon_id and r.status = 'open' and c.line_id in (select l.id from public.journal_lines l where l.entry_id = any(j));
    nos := nos || public.pay_mirror(i, p_date, rsn); olds := olds || x.no;
    perform public.reverse_source(x.company_id, i, p_date, 'إلغاء السند ' || x.no || ': ' || left(rsn, 200));
  end loop;
  if n = 0 then raise exception 'لا يوجد قيد قائم لهذا السند'; end if;
  if w.id is not null then update public.wht_records set void_on = p_date where id = w.id; end if;
  for ex in update public.legal_collections set void_on = p_date where payment_id = any(ids) and void_on is null returning execution_id loop
    update public.legal_executions e set status = case when exists(select 1 from public.legal_collections c where c.execution_id = e.id and c.kind = 'collection' and c.void_on is null) then 'partially_collected' else 'in_progress' end
     where e.id = ex and e.status in ('collected', 'partially_collected');
  end loop;
  return jsonb_build_object('voided', to_jsonb(olds), 'by', to_jsonb(nos), 'bank_reopened', b, 'stays', to_jsonb(public.payment_void_stays(y.id)));
end $$;
revoke all on function public.payment_void(uuid, date, text) from public, anon;
grant execute on function public.payment_void(uuid, date, text) to authenticated;

-- a returned or cancelled cheque keeps its voucher and gets a counter voucher: both show in the party's statement (B28)
select public.zz_p368('cheque_return', 'delete from public.payments where id = c.payment_id;', 'if c.payment_id is not null then perform public.pay_mirror(c.payment_id, p_date, trim(p_reason)); end if;');
select public.zz_p368('cheque_return', ', payment_id = null where id = p_id', ' where id = p_id');

-- the counter voucher is not a new payment: no hold on the supplier's account or on the bill stops it
select public.zz_p368('purchase_appr_guard', 'if new.bill_id is null then return new; end if;', 'if new.bill_id is null or new.void_of is not null then return new; end if;');
select public.zz_p368('payments_iban_hold', 'if new.direction <> ''out'' or new.party_id is null then return new; end if;', 'if new.direction <> ''out'' or new.party_id is null or new.void_of is not null then return new; end if;');
select public.zz_p368('webhook_trg', '''amount'', new.amount,', '''amount'', new.amount, ''void_of'', new.void_of,');

-- withholding of a cancelled payment leaves the monthly and yearly figures
select public.zz_p368('wht_month', 'date_trunc(''month'', date) = ms', 'void_on is null and date_trunc(''month'', date) = ms');
select public.zz_p368('wht_month', 'date_trunc(''month'', w.date) = ms', 'w.void_on is null and date_trunc(''month'', w.date) = ms');
select public.zz_p368('wht_remit', 'and w.remitted_at is null for update', 'and w.remitted_at is null and w.void_on is null for update');
select public.zz_p368('wht_annual', 'from public.wht_records where company_id = p_company', 'from public.wht_records where void_on is null and company_id = p_company');
select public.zz_p368('filing_calendar_core', 'and w.remitted_at is null', 'and w.void_on is null and w.remitted_at is null');
select public.zz_p368('legal_collection_add', 'where execution_id = x.id and kind = ''collection''', 'where execution_id = x.id and void_on is null and kind = ''collection''');

-- the last payment date of an invoice (how late a customer pays) ignores cancelled vouchers; a check of «one person billed and paid» too
do $$ declare f text; begin
  foreach f in array array['pr_accuracy', 'pr_cash_risk', 'pr_customers_pay'] loop
    perform public.zz_p368(f, 'from public.payments p where p.invoice_id = i.id)', 'from public.payments p where p.invoice_id = i.id and p.void_of is null and not exists(select 1 from public.payments vo where vo.void_of = p.id))');
  end loop; end $$;

select public.zz_p368('customer_360', 'where y.company_id = p_company and y.party_id = p_party and y.direction = ''in'' and (p_company IN (SELECT public.unscoped_cos()) OR ((p_company, y.branch_id) IN (SELECT s_.company_id, s_.branch_id FROM public.scoped_branches() s_)))),
      ''returns''', 'where y.company_id = p_company and y.party_id = p_party and y.direction = ''in'' and y.void_of is null and not exists(select 1 from public.payments vo where vo.void_of = y.id) and (p_company IN (SELECT public.unscoped_cos()) OR ((p_company, y.branch_id) IN (SELECT s_.company_id, s_.branch_id FROM public.scoped_branches() s_)))),
      ''returns''');
select public.zz_p368('ccm_scan', 'from public.payments y join public.purchase_bills b on b.id = y.bill_id', 'from public.payments y join public.purchase_bills b on b.id = y.bill_id and y.void_of is null');
select public.zz_p368('api_get_core', 'y.amount, y.account_code, y.created_at', 'y.amount, y.account_code, y.void_of, y.created_at');
-- reverse_journal: an entry made from a bank statement line had no way back («اعكسه من القيود اليومية» was refused); the bank line opens again
select public.zz_p368('reverse_journal', 'if j.source <> ''manual'' then', 'if j.source not in (''manual'', ''bank'') then');
select public.zz_p368('reverse_journal', 'return public.post_journal(j.company_id, p_date,', 'if exists(select 1 from public.module_locks k where k.company_id = j.company_id and k.module = any(public.je_module(j.source)) and p_date <= k.through) then
    raise exception ''وحدة البنك مقفلة في هذا التاريخ: اختر تاريخا بعد إقفالها'' using errcode = ''22023''; end if;
  update public.bank_lines set status = ''open'', journal_line_id = null where company_id = j.company_id and journal_line_id in (select l.id from public.journal_lines l where l.entry_id = p_entry);   -- 0368
  return public.post_journal(j.company_id, p_date,');

/* ================= 2. paid and refunded, everywhere they are added up ================= */
select public.zz_p368('company_analytics', 'select sum(pp.amount) from public.payments pp', 'select sum(public.pay_signed(pp.direction, pp.invoice_id, pp.bill_id, pp.amount)) from public.payments pp');
select public.zz_p368('company_analytics', '''collected'', (select coalesce(sum(amount), 0) from public.payments where company_id = p_company and direction = ''in'' and date',
                                           '''collected'', (select coalesce(sum(public.pay_signed(direction, invoice_id, bill_id, amount)), 0) from public.payments where company_id = p_company and (invoice_id is not null or direction = ''in'' and bill_id is null) and date');
select public.zz_p368('company_analytics', '''paid'', (select coalesce(sum(amount), 0) from public.payments where company_id = p_company and direction = ''out'' and date',
                                           '''paid'', (select coalesce(sum(public.pay_signed(direction, invoice_id, bill_id, amount)), 0) from public.payments where company_id = p_company and (bill_id is not null or direction = ''out'' and invoice_id is null) and date');
do $$ declare f text; begin
  foreach f in array array['dash_metric', 'dash_metric_sys'] loop
    perform public.zz_p368(f, 's.total > coalesce((select sum(y.amount) from public.payments y where y.invoice_id = s.id), 0)', 's.total > public.paid_on(s.id) + 0.005'); end loop; end $$;
select public.zz_p368('kri_metric', 'x.total - coalesce((select sum(y.amount) from public.payments y where y.bill_id = x.id), 0)', 'x.total - public.paid_on(x.id)');
select public.zz_p368('prepay_open', 'select sum(y.amount) from public.payments y where y.invoice_id = i.id', 'select sum(public.pay_signed(y.direction, y.invoice_id, y.bill_id, y.amount)) from public.payments y where y.invoice_id = i.id');
select public.zz_p368('rep_360', 'select sum(y.amount) from public.payments y where y.invoice_id = s.id', 'select sum(public.pay_signed(y.direction, y.invoice_id, y.bill_id, y.amount)) from public.payments y where y.invoice_id = s.id');
do $$ declare f text; begin
  foreach f in array array['rep_360', 'rep_list'] loop
    perform public.zz_p368(f, 'select sum(y.amount) from public.payments y left join', 'select sum(public.pay_signed(y.direction, y.invoice_id, y.bill_id, y.amount)) from public.payments y left join');
    perform public.zz_p368(f, 'y.company_id = p_company and y.direction = ''in'' and y.date', 'y.company_id = p_company and (y.direction = ''in'' or y.invoice_id is not null) and y.date'); end loop; end $$;
-- commission on what was collected: money given back in the month is taken off
select public.zz_p368('commission_calc', 'select sum(y.amount * i.subtotal / nullif(i.total, 0))', 'select sum(public.pay_signed(y.direction, y.invoice_id, y.bill_id, y.amount) * i.subtotal / nullif(i.total, 0))');
select public.zz_p368('commission_calc', 'where y.company_id = p_company and y.direction = ''in'' and y.date between f and t and i.sales_rep_id', 'where y.company_id = p_company and y.date between f and t and i.sales_rep_id');

/* ================= 3. foreign currency: one rounding ================= */
alter table public.purchase_bill_lines alter column unit_price type numeric(14,4);
alter table public.sales_invoice_lines add column if not exists fx_price numeric(14,4);

-- the riyals of each line: round(running total x rate) less the one before, so the lines always add up to round(total x rate)
create or replace function public.fx_sar(p_fx numeric[], p_rate numeric) returns numeric[] language sql immutable set search_path = public as $$
  select coalesce(array_agg(round(c * p_rate, 2) - round((c - a) * p_rate, 2) order by o), '{}') from (select a, o, sum(a) over (order by o) c from unnest(p_fx) with ordinality u(a, o)) z $$;
-- the total in the currency: VAT per rate on the document (sales, as ZATCA asks) or per line (a supplier's bill, as in riyals)
create or replace function public.fx_total_of(p_lines jsonb, p_by_rate boolean) returns numeric language sql immutable set search_path = public as $$
  with l as (select (x->>'_fa')::numeric a, coalesce((x->>'vat')::numeric, 15) r from jsonb_array_elements(p_lines) x)
  select coalesce((select sum(a) from l), 0) + coalesce(case when p_by_rate then (select sum(v) from (select round(sum(a) * r / 100, 2) v from l group by r) z) else (select sum(round(a * r / 100, 2)) from l) end, 0) $$;
-- lines that carry their amount in the currency (_fa) get their riyals (_sa) and a riyal unit price for display
create or replace function public.fx_apply(p_lines jsonb, p_rate numeric) returns jsonb language sql immutable set search_path = public as $$
  with s as (select public.fx_sar(array(select (x->>'_fa')::numeric from jsonb_array_elements(p_lines) with ordinality t(x, o) order by o), p_rate) v)
  select coalesce(jsonb_agg(x || jsonb_build_object('_sa', s.v[o], 'price', case when (x->>'qty')::numeric > 0 then round(s.v[o] / (x->>'qty')::numeric, 4) else 0 end) order by o), '[]')
    from jsonb_array_elements(p_lines) with ordinality t(x, o), s $$;
create or replace function public.fx_convert(p_company uuid, p_doc jsonb, out doc jsonb, out cur text, out rate numeric, out fxt numeric) returns record
language plpgsql stable security definer set search_path = public as $$
declare l jsonb; ls jsonb := '[]'; p numeric;
begin
  doc := p_doc; cur := upper(nullif(trim(p_doc->>'currency'), '')); rate := null; fxt := null;
  if cur is null or cur = 'SAR' then cur := null; return; end if;
  if not exists(select 1 from public.currencies where company_id = p_company and code = cur) then raise exception 'العملة % غير معرّفة', cur; end if;
  rate := coalesce(nullif(p_doc->>'fx_rate','')::numeric, public.fx_rate_on(p_company, cur, nullif(p_doc->>'date', '')::date));
  if rate is null or rate <= 0 then raise exception 'أدخل سعر صرف أكبر من صفر'; end if;
  for l in select * from jsonb_array_elements(coalesce(p_doc->'lines', '[]')) loop
    p := round((l->>'price')::numeric, 4);
    if p is null or p < 0 then raise exception 'أدخل السعر'; end if;
    if coalesce((l->>'qty')::numeric, 0) <= 0 then raise exception 'الكمية أكبر من صفر'; end if;
    ls := ls || jsonb_build_array(l || jsonb_build_object('_fp', p, '_fa', round((l->>'qty')::numeric * p, 2)));
  end loop;
  ls := public.fx_apply(ls, rate); fxt := public.fx_total_of(ls, true);
  doc := p_doc || jsonb_build_object('lines', ls);
end $$;
revoke all on function public.fx_sar(numeric[], numeric) from public, anon, authenticated;
revoke all on function public.fx_total_of(jsonb, boolean) from public, anon, authenticated;
revoke all on function public.fx_apply(jsonb, numeric) from public, anon, authenticated;
revoke all on function public.fx_convert(uuid, jsonb) from public, anon, authenticated;
-- an amount worked out by the server is trusted only inside the call that worked it out (the posting functions are open to the screens)
create or replace function public.fx_amt(p_line jsonb) returns numeric language sql stable set search_path = public as $$
  select case when coalesce(current_setting('waad.fx_doc', true), '') = txid_current()::text then (p_line->>'_sa')::numeric end $$;
revoke all on function public.fx_amt(jsonb) from public, anon, authenticated;

select public.zz_p368('post_sales_invoice', 'case when l ? ''_lt'' then 4 else public.price_dec(p_company) end)', 'case when l ? ''_lt'' or public.fx_amt(l) is not null then 4 else public.price_dec(p_company) end)');
select public.zz_p368('post_sales_invoice', 'amt := round(q * pr, 2); vt := round(amt * vr / 100, 2); cst := 0;', 'amt := coalesce(public.fx_amt(l), round(q * pr, 2)); vt := round(amt * vr / 100, 2); cst := 0;');
select public.zz_p368('post_sales_invoice', 'label_total, label_incl) values (iid, it.id, q, pr, vr, amt, vt, cst, (l->>''_lt'')::numeric, (l->>''_li'')::boolean)',
  'label_total, label_incl, fx_price) values (iid, it.id, q, pr, vr, amt, vt, cst, (l->>''_lt'')::numeric, (l->>''_li'')::boolean, case when public.fx_amt(l) is not null then (l->>''_fp'')::numeric end)');
select public.zz_p368('post_sales_invoice_wh', 'iid := public.post_sales_invoice(p_company, f.doc);', 'perform set_config(''waad.fx_doc'', case when f.cur is not null then txid_current()::text else '''' end, true);   -- 0368
  iid := public.post_sales_invoice(p_company, f.doc);
  perform set_config(''waad.fx_doc'', '''', true);');
select public.zz_p368('post_sales_invoice_wh', 'fx_total = f.fxt', 'fx_total = case when f.cur is not null then public.fx_total_of(f.doc->''lines'', true) end');
select public.zz_p368('post_purchase_bill', 'pr := round((l->>''price'')::numeric, 2);', 'pr := round((l->>''price'')::numeric, case when public.fx_amt(l) is not null then 4 else 2 end);');
select public.zz_p368('post_purchase_bill', 'amt := round(q * pr, 2);', 'amt := coalesce(public.fx_amt(l), round(q * pr, 2));');
select public.zz_p368('post_purchase_bill', 'amount, vat) values (bid, it.id, q, pr, vr, amt, vt)', 'amount, vat, fx_price) values (bid, it.id, q, pr, vr, amt, vt, case when public.fx_amt(l) is not null then (l->>''_fp'')::numeric end)');
select public.zz_p368('post_purchase_bill', 'amount, vat) values (bid, acc, q, pr, vr, amt, vt)', 'amount, vat, fx_price) values (bid, acc, q, pr, vr, amt, vt, case when public.fx_amt(l) is not null then (l->>''_fp'')::numeric end)');
select public.zz_p368('post_purchase_bill_wh', 'bid := public.post_purchase_bill(p_company, f.doc);', 'perform set_config(''waad.fx_doc'', case when f.cur is not null then txid_current()::text else current_setting(''waad.fx_doc'', true) end, true);   -- 0368
  bid := public.post_purchase_bill(p_company, case when f.cur is not null and nullif(f.doc->>''vat_total'', '''') is not null then f.doc || jsonb_build_object(''vat_total'', round((f.doc->>''vat_total'')::numeric * f.rate, 2)) else f.doc end);
  perform set_config(''waad.fx_doc'', '''', true);');
select public.zz_p368('post_purchase_bill_wh', 'fx_total = f.fxt', 'fx_total = case when f.cur is not null and nullif(p_doc->>''vat_total'', '''') is not null
    then (select sum((x->>''_fa'')::numeric) from jsonb_array_elements(f.doc->''lines'') x) + round((p_doc->>''vat_total'')::numeric, 2) else f.fxt end');
-- the VAT of a supplier's bill as his invoice has it: once per rate on the document (ZATCA), or the figure printed on it when it is typed
-- (within the company's tolerance, supply_settings.vat_tol; the difference sits on the largest taxed line). p_trust: worked out by the server
create or replace function public.bill_vat_doc(p_bill uuid, p_printed numeric, p_trust boolean default false) returns numeric language plpgsql security definer set search_path = public as $$
declare g record; va numeric[]; v numeric; big bigint; tol numeric;
begin
  for g in select vat_rate, array_agg(id order by id) ids, array_agg(amount order by id) amts from public.purchase_bill_lines where bill_id = p_bill and vat_rate > 0 group by vat_rate loop
    va := public.vat_alloc(g.amts, g.vat_rate);
    update public.purchase_bill_lines l set vat = x.v from unnest(g.ids, va) x(id, v) where l.id = x.id and l.vat is distinct from x.v;
  end loop;
  select coalesce(sum(vat), 0) into v from public.purchase_bill_lines where bill_id = p_bill;
  if p_printed is null or round(p_printed, 2) = v then return v; end if;
  select id into big from public.purchase_bill_lines where bill_id = p_bill and vat_rate > 0 order by amount desc, id limit 1;
  select (public.supply_cfg(b.company_id)).vat_tol into tol from public.purchase_bills b where b.id = p_bill;
  if big is null or p_printed < 0 or (not p_trust and abs(p_printed - v) > tol) then
    raise exception 'ضريبة الفاتورة % والمحسوبة %: الفرق أكبر من المسموح (%)، راجع نسبة الضريبة في البنود', p_printed, v, tol; end if;
  update public.purchase_bill_lines set vat = vat + round(p_printed, 2) - v where id = big;
  return round(p_printed, 2);
end $$;
revoke all on function public.bill_vat_doc(uuid, numeric, boolean) from public, anon, authenticated;
select public.zz_p368('post_purchase_bill', 'update public.purchase_bills set subtotal = sub, vat = v_vat, total = sub + v_vat where id = bid;',
  'v_vat := case when coalesce(current_setting(''waad.fx_doc'', true), '''') = txid_current()::text and p_doc ? ''_vt'' then public.bill_vat_doc(bid, (p_doc->>''_vt'')::numeric, true)
    else public.bill_vat_doc(bid, nullif(p_doc->>''vat_total'', '''')::numeric) end;   -- 0368
  update public.purchase_bills set subtotal = sub, vat = v_vat, total = sub + v_vat where id = bid;');
select public.zz_p368('po_bill', '-- the VAT printed on the supplier''s invoice (rounding', 'v_vat := public.bill_vat_doc(bid, null);   -- 0368: once per rate
  -- the VAT printed on the supplier''s invoice (rounding');
create or replace function public.po_fx_total(p_order uuid) returns numeric language sql stable security definer set search_path = public as $$
  select public.fx_total_of(jsonb_agg(jsonb_build_object('_fa', fx_amount, 'vat', vat_rate)), true) from public.purchase_order_lines where order_id = p_order $$;
revoke all on function public.po_fx_total(uuid) from public, anon, authenticated;
create or replace function public.po_vat_doc(p_order uuid) returns numeric language plpgsql security definer set search_path = public as $$
declare g record; va numeric[];
begin
  for g in select vat_rate, array_agg(id order by id) ids, array_agg(amount order by id) amts from public.purchase_order_lines where order_id = p_order and vat_rate > 0 group by vat_rate loop
    va := public.vat_alloc(g.amts, g.vat_rate);
    update public.purchase_order_lines l set vat = x.v from unnest(g.ids, va) x(id, v) where l.id = x.id and l.vat is distinct from x.v;
  end loop;
  return (select coalesce(sum(vat), 0) from public.purchase_order_lines where order_id = p_order);
end $$;
revoke all on function public.po_vat_doc(uuid) from public, anon, authenticated;
select public.zz_p368('po_fill_lines', 'update public.purchase_orders set subtotal = sub, vat = v_vat,', 'v_vat := public.po_vat_doc(p_id);   -- 0368
  update public.purchase_orders set subtotal = sub, vat = v_vat,');
-- M1: the sister company's bill takes the seller's amounts and VAT as they are, whatever currency he sold in
select public.zz_p368('ic_bill_make', 'for l in select sl.id, sl.qty, sl.unit_price,', 'for l in select sl.id, sl.amount, sl.qty, sl.unit_price,');
select public.zz_p368('ic_bill_make', '''price'', l.unit_price, ''vat'', l.vat_rate', '''price'', l.unit_price, ''_sa'', l.amount, ''vat'', l.vat_rate');
select public.zz_p368('ic_bill_make', 'bid := public.post_purchase_bill_wh(d.company_id, jsonb_build_object(''party'', sup,', 'perform set_config(''waad.fx_doc'', txid_current()::text, true);   -- 0368: these amounts are the server''s own
  bid := public.post_purchase_bill_wh(d.company_id, jsonb_build_object(''_vt'', (select vat from public.sales_invoices where id = d.src_invoice), ''party'', sup,');

-- quotes and orders in a currency
select public.zz_p368('so_fill_lines', 'fxp := null; pr := round((l->>''price'')::numeric, pd);', 'fxp := null; pr := round((l->>''price'')::numeric, case when o.currency is not null then 4 else pd end);');
select public.zz_p368('so_fill_lines', 'pr := round(fxp * o.fx_rate, pd); end if;', 'pr := round(fxp * o.fx_rate, 4); end if;');
select public.zz_p368('so_fill_lines', 'np := round(pr * (1 - dc / 100), pd); amt := round(q * np, 2); vt := round(amt * vr / 100, 2);',
  'np := round(pr * (1 - dc / 100), pd); amt := round(q * np, 2);
    if fxp is not null then   -- 0368: rounded once in the currency; the chosen lines add up to round(total x rate)
      fa := round(q * round(fxp * (1 - dc / 100), 4), 2);
      if pk then amt := round((fxs + fa) * o.fx_rate, 2) - round(fxs * o.fx_rate, 2); fxs := fxs + fa; else amt := round(fa * o.fx_rate, 2); end if;
      np := round(amt / q, 4);
    end if;
    vt := round(amt * vr / 100, 2);');
select public.zz_p368('so_fill_lines', 'if fxp is not null then fa := round(q * round(fxp * (1 - dc / 100), pd), 2); fxs := fxs + fa + round(fa * vr / 100, 2); end if;', '-- 0368: the total in the currency is made with the amount above');
-- 0368: the VAT of a quote or order is worked out per rate on the document, as on the invoice it becomes (0268): the two totals agree
create or replace function public.so_totals(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare o public.sales_orders; sub numeric; disc numeric; v numeric; fxs numeric; g record; va numeric[];
begin
  select * into o from public.sales_orders where id = p_id;
  for g in select vat_rate, array_agg(id order by id) ids, array_agg(amount order by id) amts from public.sales_order_lines where order_id = p_id and picked and vat_rate > 0 group by vat_rate loop
    va := public.vat_alloc(g.amts, g.vat_rate);
    update public.sales_order_lines l set vat = x.v from unnest(g.ids, va) x(id, v) where l.id = x.id and l.vat is distinct from x.v;
  end loop;
  select coalesce(sum(amount), 0), coalesce(sum(case when disc_pct = 0 then 0 when fx_price is not null then round(round(qty * fx_price, 2) * o.fx_rate, 2) - amount else round(qty * unit_price, 2) - amount end), 0), coalesce(sum(vat), 0)
    into sub, disc, v from public.sales_order_lines where order_id = p_id and picked;
  if o.currency is not null then
    select public.fx_total_of(coalesce(jsonb_agg(jsonb_build_object('_fa', round(qty * round(fx_price * (1 - disc_pct / 100), 4), 2), 'vat', vat_rate)), '[]'), true) into fxs from public.sales_order_lines where order_id = p_id and picked and fx_price is not null;
  end if;
  update public.sales_orders set subtotal = sub, discount = disc, vat = v, total = sub + v, fx_total = fxs, updated_at = now() where id = p_id;
end $$;
revoke all on function public.so_totals(uuid) from public, anon, authenticated;
select public.zz_p368('order_invoice', 'inv := inv || jsonb_build_object(''item'', ol.item_id, ''qty'', q, ''price'', ol.net_price, ''vat'', ol.vat_rate);',
  'inv := inv || (jsonb_build_object(''item'', ol.item_id, ''qty'', q, ''price'', ol.net_price, ''vat'', ol.vat_rate)
      || case when o.currency is null or ol.fx_price is null then ''{}''::jsonb else (select jsonb_build_object(''_fp'', z.p, ''_fa'', round(z.a * (ol.invoiced + q) / ol.qty, 2) - round(z.a * ol.invoiced / ol.qty, 2))   -- 0368: the last part takes what is left
           from (select round(ol.fx_price * (1 - ol.disc_pct / 100), 4) p, round(ol.qty * round(ol.fx_price * (1 - ol.disc_pct / 100), 4), 2) a) z) end);');
select public.zz_p368('order_invoice', 'iid := public.post_sales_invoice(o.company_id,', 'if o.currency is not null and not exists(select 1 from jsonb_array_elements(inv) x where not x ? ''_fa'') then
    inv := public.fx_apply(inv, o.fx_rate); perform set_config(''waad.fx_doc'', txid_current()::text, true); end if;   -- 0368
  iid := public.post_sales_invoice(o.company_id,');
-- (found by its code, never by a comment: on the live database the first migrations were pasted without their comments)
select public.zz_p368('order_invoice', 'update public.sales_invoice_lines il set order_line = m.line', 'perform set_config(''waad.fx_doc'', '''', true);
  update public.sales_invoice_lines il set order_line = m.line');
select public.zz_p368('order_invoice', '(select sum(z.a + round(z.a * z.vr / 100, 2)) from (
      select round((x->>''qty'')::numeric * round(coalesce(s.fx_price, s.unit_price / o.fx_rate) * (1 - s.disc_pct / 100), public.price_dec(o.company_id)), 2) a, s.vat_rate vr
        from jsonb_array_elements(map) x join public.sales_order_lines s on s.id = (x->>''line'')::bigint) z)',
  '(select public.fx_total_of(jsonb_agg(case when x ? ''_fa'' then x else x || jsonb_build_object(''_fa'', round((x->>''qty'')::numeric * (x->>''price'')::numeric / o.fx_rate, 2)) end), true) from jsonb_array_elements(inv) x)');
-- the e-invoice: quantity x price must give the line's amount; a unit price that does not is sent with the decimals it needs
select public.zz_p368('zatca_doc_data', '''price'', l.unit_price,', '''price'', case when l.qty > 0 and round(l.qty * l.unit_price, 2) <> l.amount then round(l.amount / l.qty, 10) else l.unit_price end,');

/* ================= 4. the list price ================= */
-- A discount is measured against the item's price and the customer's list: who sells and does not approve discounts could move that measure,
-- sell at any price and put it back. Changing them is an ordinary permission, «تعديل أسعار البيع» (price): whoever could before has it, but
-- for people who only sell (the sales and cashier templates). The company gives it or takes it in the permissions screen.
do $$ declare c record; begin
  for c in select conrelid::regclass t, conname n, pg_get_constraintdef(oid) d from pg_constraint where contype = 'c' and conrelid in ('public.member_perms'::regclass, 'public.finance_permissions'::regclass, 'public.dept_delegations'::regclass)
             and pg_get_constraintdef(oid) like '%''stockadj''::text%' and pg_get_constraintdef(oid) not like '%''price''::text%' loop
    execute format('alter table %s drop constraint %I', c.t, c.n);
    execute format('alter table %s add constraint %I %s', c.t, c.n, replace(c.d, '''items''::text', '''items''::text, ''price''::text'));
  end loop; end $$;
select public.zz_p368('perm_module', 'p_perm in (''sales'',''mkt'')', 'p_perm in (''sales'',''mkt'',''price'')');
select public.zz_p368('cr_perm_list', '''items'',''void''', '''items'',''price'',''void''');
select public.zz_p368('delegable_perms', '''items'', ''void''', '''items'', ''price'', ''void''');
select public.zz_p368('seed_company', '(''accountant'',''items'')', '(''accountant'',''items''),(''accountant'',''price'')');
select public.zz_p368('seed_company', '(''storekeeper'',''items'')', '(''storekeeper'',''items''),(''storekeeper'',''price'')');
-- once, when the permission is born: p_perms of a job, a person or a job of the company's own
create or replace function public.price_perm_born(p_perms text[]) returns boolean language sql immutable set search_path = public as $$
  select not 'price' = any(p_perms) and p_perms && array['items', 'sales'] and (not 'sales' = any(p_perms) or p_perms && array['je', 'jepost', 'ledger', 'purch', 'stock', 'stockadj']) $$;
do $$ begin
  if not exists(select 1 from public.finance_permissions where perm = 'price') and not exists(select 1 from public.member_perms where perm = 'price') then
    insert into public.finance_permissions(company_id, role, perm) select company_id, role, 'price' from public.finance_permissions group by company_id, role having public.price_perm_born(array_agg(perm)) on conflict do nothing;
    insert into public.member_perms(company_id, user_id, perm) select company_id, user_id, 'price' from public.member_perms group by company_id, user_id having public.price_perm_born(array_agg(perm)) on conflict do nothing;
    update public.custom_roles set perms = perms || 'price'::text where public.price_perm_born(perms);
  end if; end $$;
drop function public.price_perm_born(text[]);
create or replace function public.price_can_set(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, array['owner', 'admin']), false) or coalesce(public.price_can_approve(p_company), false) or coalesce(public.fin_can(p_company, 'price'), false)
      or not public.module_on(p_company, 'sales') $$;
-- what the screens ask: an outsider learns nothing
create or replace function public.my_price_can(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select case when coalesce(public.is_member(p_company), false) then public.price_can_set(p_company) end $$;
revoke all on function public.price_can_set(uuid) from public, anon, authenticated;
revoke all on function public.my_price_can(uuid) from public, anon;
grant execute on function public.my_price_can(uuid) to authenticated;
create or replace function public.item_price_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if (select auth.uid()) is null then return new; end if;
  -- a first price is not a change: an item without one has nothing to measure a discount against
  if (coalesce(old.sale_price, 0) <> 0 and new.sale_price is distinct from old.sale_price or new.vat_rate is distinct from old.vat_rate and coalesce(old.sale_price, 0) <> 0) and not public.price_can_set(new.company_id) then
    raise exception 'سعر البيع ونسبة الضريبة يغيّرهما من لديه صلاحية «تعديل أسعار البيع»، لأن الخصم يُحسب منهما' using errcode = '42501'; end if;
  return new;
end $$;
revoke all on function public.item_price_guard() from public, anon, authenticated;
drop trigger if exists items_price_guard on public.items;
create trigger items_price_guard before update of sale_price, vat_rate on public.items for each row execute function public.item_price_guard();
create or replace function public.price_list_need(p_company uuid) returns void language plpgsql stable security definer set search_path = public as $$
begin
  if (select auth.uid()) is not null and not public.price_can_set(p_company) then
    raise exception 'قوائم الأسعار يضعها ويربطها بالعملاء من لديه صلاحية «تعديل أسعار البيع»' using errcode = '42501'; end if;
end $$;
revoke all on function public.price_list_need(uuid) from public, anon, authenticated;
-- L4: an item file with a price he may not change is refused with its line
select public.zz_p368('import_items', 'when raise_exception then raise exception ''%'', ln || sqlerrm;', 'when raise_exception then raise exception ''%'', ln || sqlerrm;
      when insufficient_privilege then raise exception ''%'', ln || sqlerrm || ''. احذف عمودي السعر والضريبة من الملف لتستورد الباقي'';');
select public.zz_p368('price_list_save', 'if coalesce(p_discount, 0) < 0 or', 'perform public.price_list_need(p_company);   -- 0368
  if coalesce(p_discount, 0) < 0 or');
select public.zz_p368('price_list_delete', 'perform public.require_fin(c, ''sales'');', 'perform public.require_fin(c, ''sales''); perform public.price_list_need(c);   -- 0368');
select public.zz_p368('parties_price_list_guard', 'raise exception ''قائمة الأسعار ليست من المنشأة''; end if;', 'raise exception ''قائمة الأسعار ليست من المنشأة''; end if;
  if new.price_list_id is distinct from (case when tg_op = ''UPDATE'' then old.price_list_id end) then perform public.price_list_need(new.company_id); end if;   -- 0368');

/* ================= 5. opening balances ================= */
-- not sales or purchases of the period: every function below added them up
do $$ declare f text; o oid; d text; e text; begin
  foreach f in array array['company_analytics', 'dash_metric', 'dash_metric_sys', 'home_month', 'ask_money_sum', 'gov_rpt_activity', 'kri_metric', 'supplier_risk', 'supplier_scores',
                           'spend_summary', 'swot_suggest', 'tp_disclosure', 'audit_pop', 'commission_calc', 'ias24_note', 'quality_dashboard'] loop
    for o in select p.oid from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = f loop
      d := pg_get_functiondef(o);
      e := regexp_replace(d, '((?:\m[a-z]+\.)?)status (=|<>) ''(posted|void)'' and ((?:\m[a-z]+\.)?date (?:between|>))', '\1status \2 ''\3'' and not \1is_opening and \4', 'g');
      if e <> d then execute e; elsif position('is_opening' in d) = 0 then raise exception '0368: opening balances not left out of %', f; end if;
    end loop;
  end loop; end $$;
select public.zz_p368('it_spend', 'b.date between y0 and y1 and b.status <> ''void''', 'b.date between y0 and y1 and not b.is_opening and b.status <> ''void''');
select public.zz_p368('home_figures', 's.status = ''posted'')', 's.status = ''posted'' and not s.is_opening)');
select public.zz_p368('home_figures', 'b.status = ''posted'')', 'b.status = ''posted'' and not b.is_opening)');
select public.zz_p368('owner_report_x', 'x.status = ''posted'' and x.date >= p_a', 'x.status = ''posted'' and not x.is_opening and x.date >= p_a');
select public.zz_p368('year_review_core', 'i.status = ''posted'' and i.created_at', 'i.status = ''posted'' and not i.is_opening and i.created_at');
select public.zz_p368('year_review_core', 'b.status = ''posted'' and b.created_at', 'b.status = ''posted'' and not b.is_opening and b.created_at');
select public.zz_p368('group_ic_match', 's.doc_type = ''invoice'' and s.date between', 's.doc_type = ''invoice'' and not s.is_opening and s.date between');
select public.zz_p368('group_ic_match', 'where b.status = ''posted'' and b.date between', 'where b.status = ''posted'' and not b.is_opening and b.date between');

-- an advance invoice (0283) is not a sale: its amount is in the final invoice, which counts in full. Its credit notes are no return of a sale,
-- and a discount given by note (early payment, rebate: account 5965) is an expense in the income statement, not less revenue
create or replace function public.cn_net(p_doc uuid, p_amount numeric) returns numeric language sql stable as $$
  select case when exists(select 1 from public.sales_invoices a where a.id = p_doc and a.doc_type = 'prepay') then 0 else p_amount end $$;
create or replace function public.cn_rev(p_note uuid, p_doc uuid, p_amount numeric, p_gross boolean default false) returns numeric language sql stable as $$
  select case when exists(select 1 from public.sales_invoices a where a.id = p_doc and a.doc_type = 'prepay') then 0
    else p_amount - coalesce((select sum(l.amount + case when p_gross then l.vat else 0 end) from public.credit_note_lines l where l.note_id = p_note and l.account_code = '5965'), 0) end $$;
revoke all on function public.cn_net(uuid, numeric) from public, anon, authenticated;
revoke all on function public.cn_rev(uuid, uuid, numeric, boolean) from public, anon, authenticated;
do $$ declare f text; o oid; d text; e text; m text[]; pos int; head text; al text; begin
  foreach f in array array['ask_money_sum', 'branch_sales_compare', 'branch_summary', 'commission_calc', 'company_analytics', 'customer_360', 'dash_metric', 'dash_metric_sys', 'day_brief', 'day_trend', 'gov_rpt_activity',
                           'group_summary_local', 'home_figures', 'home_month', 'ias24_note', 'kpi_actual', 'kpi_actual_sys', 'kri_metric', 'monthly_report', 'owner_report', 'owner_report_d', 'period_stats', 'pr_buying',
                           'quality_dashboard', 'rep_360', 'rep_list', 'rep_net_sales', 'report_why', 'sales_forecast', 'sales_goals_progress', 'sales_margin', 'segment_report', 'swot_suggest', 'tp_disclosure', 'weekly_report'] loop
    for o in select p.oid from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = f loop
      d := pg_get_functiondef(o); e := '';
      if d like '%doc_type <> ''prepay''%' then continue; end if;
      loop   -- one «not opening» after another: it is a sales one when the last table named before it is sales_invoices
        m := regexp_match(d, '(not (?:coalesce\()?((?:\m[a-z]+\.)?)is_opening(?:, false\))?)');
        exit when m is null;
        pos := position(m[1] in d); head := e || left(d, pos + length(m[1]) - 1);
        if length(head) - coalesce(nullif(position(reverse('sales_invoices') in reverse(head)), 0), length(head)) > length(head) - coalesce(nullif(position(reverse('purchase_bills') in reverse(head)), 0), length(head)) then
          head := head || ' and ' || m[2] || 'doc_type <> ''prepay'''; end if;
        e := head; d := substr(d, pos + length(m[1]));
      end loop;
      if (e || d) not like '%doc_type <> ''prepay''%' then raise exception '0368: advances not left out of %', f; end if;
      execute e || d;
    end loop;
  end loop; end $$;
select public.zz_p368('ask_money_sum', 'coalesce(sum(c.subtotal), 0) into cn from public.credit_notes c join public.sales_invoices', 'coalesce(sum(public.cn_rev(c.id, c.doc_id, c.subtotal)), 0) into cn from public.credit_notes c join public.sales_invoices');
select public.zz_p368('branch_sales_compare', 'sum(n.total) v from public.credit_notes', 'sum(public.cn_rev(n.id, n.doc_id, n.total, true)) v from public.credit_notes');
select public.zz_p368('commission_calc', 'sum(cn.subtotal) from public.credit_notes', 'sum(public.cn_net(cn.doc_id, cn.subtotal)) from public.credit_notes');
select public.zz_p368('company_analytics', 'coalesce(sum(subtotal), 0) from public.credit_notes', 'coalesce(sum(public.cn_rev(credit_notes.id, credit_notes.doc_id, subtotal)), 0) from public.credit_notes');
select public.zz_p368('customer_360', '''returns'', coalesce((select sum(n.total) from', '''returns'', coalesce((select sum(public.cn_rev(n.id, n.doc_id, n.total, true)) from');
select public.zz_p368('dash_metric', 'sum(c.subtotal) from public.credit_notes', 'sum(public.cn_rev(c.id, c.doc_id, c.subtotal)) from public.credit_notes');
select public.zz_p368('dash_metric_sys', 'sum(c.subtotal) from public.credit_notes', 'sum(public.cn_rev(c.id, c.doc_id, c.subtotal)) from public.credit_notes');
select public.zz_p368('owner_report_x', 'coalesce(sum(n.total), 0) from public.credit_notes', 'coalesce(sum(public.cn_rev(n.id, n.doc_id, n.total, true)), 0) from public.credit_notes');
select public.zz_p368('rep_360', 'sum(n.subtotal) from public.credit_notes', 'sum(public.cn_net(n.doc_id, n.subtotal)) from public.credit_notes');
select public.zz_p368('rep_net_sales', 'sum(n.subtotal) from public.credit_notes', 'sum(public.cn_net(n.doc_id, n.subtotal)) from public.credit_notes');
select public.zz_p368('sales_forecast', 'sum(n.subtotal) from public.credit_notes', 'sum(public.cn_rev(n.id, n.doc_id, n.subtotal)) from public.credit_notes');
select public.zz_p368('segment_report', 'sum(c.subtotal) from public.credit_notes', 'sum(public.cn_rev(c.id, c.doc_id, c.subtotal)) from public.credit_notes');
select public.zz_p368('territory_report', 'sum(n.subtotal) v from public.credit_notes', 'sum(public.cn_net(n.doc_id, n.subtotal)) v from public.credit_notes');   -- 0329: less the rebate note
select public.zz_p368('sales_margin', 'and cl.src_line is not null', 'and cl.src_line is not null and i.doc_type <> ''prepay''');

-- «collected» and «paid» are money (cash, bank, a cheque). What closed an invoice without money is not: bad debt written off (1290), netting (1995),
-- early discount (5965, 4960), gift card (2190) and points (5975), an advance taken off (2175, collected with its own invoice), tax withheld (2360)
create or replace function public.pay_money(p_account text) returns boolean language sql immutable as $$ select p_account not in ('1290', '1995', '5965', '4960', '2190', '5975', '2175', '2360') $$;
revoke all on function public.pay_money(text) from public, anon, authenticated;
do $$ declare f text; begin
  foreach f in array array['ask_money_sum', 'branch_summary', 'dash_metric', 'dash_metric_sys', 'day_brief', 'day_trend', 'group_summary_local', 'kri_metric', 'monthly_report', 'owner_report', 'period_stats', 'weekly_report'] loop
    perform public.zz_r368(f, '((?:\m[a-z]+\.)?)direction = ''(in|out)'' and ((?:\m[a-z]+\.)?date (?:between|>))', '\1direction = ''\2'' and public.pay_money(\1account_code) and \3', 'public.pay_money('); end loop;
  foreach f in array array['rep_360', 'rep_list'] loop
    perform public.zz_p368(f, '(y.direction = ''in'' or y.invoice_id is not null) and y.date', '(y.direction = ''in'' or y.invoice_id is not null) and public.pay_money(y.account_code) and y.date'); end loop; end $$;
select public.zz_p368('company_analytics', 'direction = ''in'' and bill_id is null) and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))),', 'direction = ''in'' and bill_id is null) and public.pay_money(account_code) and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))),
      ''settled'', (select coalesce(sum(public.pay_signed(direction, invoice_id, bill_id, amount)), 0) from public.payments where company_id = p_company and (invoice_id is not null or direction = ''in'' and bill_id is null) and not public.pay_money(account_code) and account_code <> ''2175'' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))),');
select public.zz_p368('company_analytics', 'direction = ''out'' and invoice_id is null) and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))),', 'direction = ''out'' and invoice_id is null) and public.pay_money(account_code) and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))),
      ''settled'', (select coalesce(sum(public.pay_signed(direction, invoice_id, bill_id, amount)), 0) from public.payments where company_id = p_company and (bill_id is not null or direction = ''out'' and invoice_id is null) and not public.pay_money(account_code) and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))),');
-- commission on what was collected: an advance was counted when it was paid, a discount was never paid
select public.zz_p368('commission_calc', 'y.account_code not in (''1290'', ''5975'')', 'y.account_code not in (''1290'', ''5975'', ''2175'', ''5965'')');

-- the opening entry (and its undoing) is no VAT, no cash movement of the period
create or replace function public.je_is_opening(p_source text, p_reverses uuid) returns boolean language sql stable as $$
  select p_source = 'opening' or (p_reverses is not null and exists(select 1 from public.journal_entries o where o.id = p_reverses and o.source = 'opening')) $$;
revoke all on function public.je_is_opening(text, uuid) from public, anon, authenticated;
select public.zz_p368('company_analytics', 'l.account_code in (''2200'',''1400'') and j.date between', 'l.account_code in (''2200'',''1400'') and not public.je_is_opening(j.source, j.reverses) and j.date between');
select public.zz_p368('company_analytics', 'l.account_code in (''1110'',''1120'') and j.date between', 'l.account_code in (''1110'',''1120'') and not public.je_is_opening(j.source, j.reverses) and j.date between');
select public.zz_p368('company_analytics', 'where l.company_id = p_company and j.date between p_from and p_to)', 'where l.company_id = p_company and not public.je_is_opening(j.source, j.reverses) and j.date between p_from and p_to)');
select public.zz_p368('pr_year_end', 'l.account_code = ''2200'' and e.date', 'l.account_code = ''2200'' and not public.je_is_opening(e.source, e.reverses) and e.date');
select public.zz_p368('pr_year_end', 'l.account_code = ''1400'' and e.date', 'l.account_code = ''1400'' and not public.je_is_opening(e.source, e.reverses) and e.date');
-- cash flow, direct: opening cash = the cash before the period and the cash of the opening entry; cheques belong to customers and suppliers
select public.zz_p368('cash_flow', 'l.account_code in (select code from cash) group by l.entry_id', 'l.account_code in (select code from cash) and not public.je_is_opening(e.source, e.reverses) group by l.entry_id');
select public.zz_p368('cash_flow', 'e.date < p_from and l.account_code', '(e.date < p_from or (e.date <= p_to and public.je_is_opening(e.source, e.reverses))) and l.account_code');
select public.zz_p368('cash_flow', 'when o.account_code = ''1200'' then', 'when o.account_code in (''1200'', ''1150'') then');
select public.zz_p368('cash_flow', 'when o.account_code = ''2100'' then', 'when o.account_code in (''2100'', ''2160'') then');
-- cash flow, indirect: the same; a year close undone in the period is left out as the close is
select public.zz_p368('cash_flow_indirect', 'and e.source <> ''closing''),', 'and e.source not in (''closing'', ''opening'')
            and coalesce((select o.source from public.journal_entries o where o.id = e.reverses), '''') not in (''closing'', ''opening'')),');
select public.zz_p368('cash_flow_indirect', 'acc.cf = ''cash'' and e.date < p_from', 'acc.cf = ''cash'' and (e.date < p_from or (e.date <= p_to and public.je_is_opening(e.source, e.reverses)))');

-- the customer's private link: opening invoices, every invoice still open (not only the last 60), money on account; the sum is the statement's
select public.zz_p368('portal_view', 'select sum(amount) from public.payments where invoice_id = i.id', 'select sum(public.pay_signed(direction, invoice_id, bill_id, amount)) from public.payments where invoice_id = i.id');
select public.zz_p368('portal_view', 'jsonb_build_object(''id'', i.id, ''no'', i.no,', 'jsonb_build_object(''id'', i.id, ''no'', i.no, ''opening'', i.is_opening,');
select public.zz_p368('portal_view', 'and not coalesce(i.is_opening, false) and not exists', 'and not exists');
select public.zz_p368('portal_view', 'order by i.date desc limit 60) q), ''[]''));', 'order by (i.total - public.paid_on(i.id) > 0.005) desc, i.date desc limit 500) q), ''[]''),
    ''on_account'', coalesce((select sum(case when y.direction = ''in'' then y.amount else -y.amount end) from public.payments y where y.company_id = c.id and y.party_id = p.id and y.invoice_id is null and y.bill_id is null), 0));');

/* ================= 6. dates ================= */
-- nothing is posted before the opening balances (it is in them already); a manual entry is not dated years ahead
create or replace function public.je_opening_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare d date;
begin
  if new.source in ('opening', 'closing', 'reversal') then return new; end if;
  select max(date) into d from public.opening_batches where company_id = new.company_id and status = 'posted';
  if d is not null and new.date < d and not exists(select 1 from public.opening_batches where id = new.source_id) then
    raise exception 'الأرصدة الافتتاحية بتاريخ %، وكل ما قبلها داخل فيها: اختر تاريخا من ذلك اليوم فما بعده', d; end if;
  if new.source = 'manual' and new.date > (date_trunc('month', public.riyadh_today()) + interval '2 months - 1 day')::date then
    raise exception 'تاريخ القيد % بعيد في المستقبل: القيد اليدوي إلى نهاية الشهر القادم، وما بعده احفظه مسودة', new.date; end if;
  return new;
end $$;
revoke all on function public.je_opening_guard() from public, anon, authenticated;
drop trigger if exists je_opening_guard on public.journal_entries;
create trigger je_opening_guard before insert on public.journal_entries for each row execute function public.je_opening_guard();

create or replace function public.opening_date(p_company uuid) returns date language sql stable security definer set search_path = public as $$
  select max(date) from public.opening_batches where company_id = p_company and status = 'posted' $$;
revoke all on function public.opening_date(uuid) from public, anon, authenticated;
-- M2: a prepaid expense, a deferred income or a lease that was running before the opening balances is entered with what is left of it from that day
create or replace function public.sched_opening(p_company uuid, p_day date, p_lease boolean) returns void language plpgsql stable security definer set search_path = public as $$
declare d date := public.opening_date(p_company);
begin
  if d is null or p_day >= d then return; end if;
  if p_lease then raise exception 'الأرصدة الافتتاحية بتاريخ %: لعقد إيجار سارٍ قبلها أدخل ما بقي منه من ذلك اليوم (تاريخ البداية بعد الأرصدة، والأشهر الباقية، والدفعة)، ولا تُدخل أصله والتزامه في الأرصدة الافتتاحية', d; end if;
  raise exception 'الأرصدة الافتتاحية بتاريخ %: أدخل ما بقي من المبلغ وما بقي من الأشهر ابتداء من شهرها، فما قبلها داخل فيها', d;
end $$;
revoke all on function public.sched_opening(uuid, date, boolean) from public, anon, authenticated;
select public.zz_p368('prepaid_create', 'insert into public.prepaid_schedules(', 'perform public.sched_opening(p_company, (date_trunc(''month'', (p_doc->>''start'')::date) + interval ''1 month - 1 day'')::date, false);   -- 0368
  insert into public.prepaid_schedules(');
select public.zz_p368('deferred_create', 'insert into public.deferred_schedules(', 'perform public.sched_opening(p_company, (st + interval ''1 month - 1 day'')::date, false);   -- 0368
  insert into public.deferred_schedules(');
select public.zz_p368('deferred_create', 'greatest(coalesce(inv.date, st), st)', 'greatest(coalesce(inv.date, st), st, public.opening_date(p_company))');
select public.zz_p368('lease_save', 'if lid is not null then', 'if not coalesce((p->>''exempt'')::boolean, false) then perform public.sched_opening(p_company, (p->>''start'')::date, true); end if;   -- 0368
  if lid is not null then');
select public.zz_p368('lease_start', 'perform public.ensure_lease_accounts(l.company_id);', 'perform public.sched_opening(l.company_id, l.start_date, true);   -- 0368
  perform public.ensure_lease_accounts(l.company_id);');
-- one entered earlier that still has a month before the opening balances: the run leaves it out and goes on; the screens name it
create or replace function public.sched_blocked(p_company uuid) returns table(kind text, id uuid, name text, start_on date) language sql stable security definer set search_path = public as $$
  with d as (select public.opening_date(p_company) d)
  select 'prepaid', s.id, s.name, s.start_month from public.prepaid_schedules s, d where s.company_id = p_company and s.status = 'active' and exists(select 1 from generate_series(0, s.months - 1) i
     where (s.start_month + make_interval(months => i + 1) - interval '1 day')::date < d.d and not exists(select 1 from public.prepaid_postings p where p.schedule_id = s.id and p.period = (s.start_month + make_interval(months => i))::date))
  union all select 'deferred', s.id, s.name, s.start_month from public.deferred_schedules s, d where s.company_id = p_company and s.status = 'active' and exists(select 1 from generate_series(0, s.months - 1) i
     where (s.start_month + make_interval(months => i + 1) - interval '1 day')::date < d.d and not exists(select 1 from public.deferred_postings p where p.schedule_id = s.id and p.period = (s.start_month + make_interval(months => i))::date))
  union all select 'lease', l.id, l.no || ' ' || l.name, l.start_date from public.leases l, d where l.company_id = p_company and l.status = 'active' and not l.exempt and exists(select 1 from generate_series(1, l.months) i
     where (l.start_date + make_interval(months => i) - interval '1 day')::date < d.d and not exists(select 1 from public.lease_postings p where p.lease_id = l.id and p.m = i and p.kind = 'month'))
  union all select 'draft', j.id, j.memo, j.next_run from public.journal_drafts j, d where j.company_id = p_company and j.status = 'recurring' and j.next_run < d.d $$;
revoke all on function public.sched_blocked(uuid) from public, anon, authenticated;
create or replace function public.schedules_blocked(p_company uuid) returns table(kind text, name text, start_on date) language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'je');
  return query select b.kind, b.name, b.start_on from public.sched_blocked(p_company) b order by 1, 3;
end $$;
revoke all on function public.schedules_blocked(uuid) from public, anon;
grant execute on function public.schedules_blocked(uuid) to authenticated;
select public.zz_p368('prepaid_run', 'where company_id = p_company and status = ''active'' order by', 'where company_id = p_company and status = ''active'' and id not in (select b.id from public.sched_blocked(p_company) b) order by');
select public.zz_p368('deferred_run', 'where company_id = p_company and status = ''active'' order by', 'where company_id = p_company and status = ''active'' and id not in (select b.id from public.sched_blocked(p_company) b) order by');
select public.zz_p368('lease_run', 'status = ''active'' and not exempt order by', 'status = ''active'' and not exempt and id not in (select b.id from public.sched_blocked(p_company) b) order by');
select public.zz_p368('jd_run_due', 'd.status = ''recurring'' and d.next_run is not null', 'd.status = ''recurring'' and d.id not in (select b.id from public.sched_blocked(p_company) b) and d.next_run is not null');

/* ================= 7. smaller ones ================= */
-- B13: a sale by somebody with the sales template (accountant role + sales, marketing and no books) is his; a cashier's is not
select public.zz_p368('sales_rep_guard', '(m.role = ''sales'' or ''sales'' = any(m.extra_roles)) then', '(m.role = ''sales'' or ''sales'' = any(m.extra_roles)
          or (m.role not in (''owner'', ''admin'', ''finance'') and exists(select 1 from public.member_perms x where x.company_id = m.company_id and x.user_id = m.user_id and x.perm = ''sales'')
              and exists(select 1 from public.member_perms x where x.company_id = m.company_id and x.user_id = m.user_id and x.perm = ''mkt'')
              and not exists(select 1 from public.member_perms x where x.company_id = m.company_id and x.user_id = m.user_id and x.perm = ''je''))) then');
-- B12: the account that comes with a new supplier is his first one, not a change, in the import as in the form
select public.zz_p368('parties_iban_guard', 'if coalesce(current_setting(''waad.iban_ok'', true), '''') = new.id::text then new.iban := v; return new; end if;',
  'if coalesce(current_setting(''waad.iban_ok'', true), '''') = new.id::text then new.iban := v; return new; end if;
  if o is null and old.created_at = now() and not exists(select 1 from public.party_iban_changes where party_id = new.id) then   -- 0368: added in this same call
    insert into public.party_iban_changes(company_id, party_id, old_iban, new_iban, bank_name, source, status, requested_by, decided_by, decided_at)
    values (new.company_id, new.id, null, v, new.bank_name, ''initial'', ''initial'', auth.uid(), auth.uid(), now());
    new.iban := v; return new; end if;');
-- B10: the storekeeper receives and delivers: the names and addresses on his own papers (no balance, no bank account, no limit)
create or replace function public.doc_parties(p_company uuid) returns table(id uuid, kind text, name text, name_en text, vat_no text, bld_no text, street text, district text, city text, postal_code text, add_no text, country text)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'stock');
  return query select p.id, p.kind, p.name, p.name_en, p.vat_no, p.bld_no, p.street, p.district, p.city, p.postal_code, p.add_no, p.country from public.parties p
   where p.company_id = p_company and p.id in (select o.party_id from public.purchase_orders o where o.company_id = p_company and (p_company in (select public.unscoped_cos()) or coalesce((p_company, o.branch_id) in (select s.company_id, s.branch_id from public.scoped_branches() s), false))
                                               union select o.party_id from public.sales_orders o where o.company_id = p_company and o.kind = 'order' and (p_company in (select public.unscoped_cos()) or coalesce((p_company, o.branch_id) in (select s.company_id, s.branch_id from public.scoped_branches() s), false)));
end $$;
revoke all on function public.doc_parties(uuid) from public, anon;
grant execute on function public.doc_parties(uuid) to authenticated;
-- B18: the asset register against its accounts
select public.zz_p368('subledger_recon', '''diff'', round(g_inv - inv, 2))),', '''diff'', round(g_inv - inv, 2)),
    (select jsonb_build_object(''k'', ''fa'', ''account'', ''1700'', ''gl'', g, ''sub'', r, ''diff'', g - r) from (select
       round(coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
          where l.company_id = p_company and e.date <= p_as_of and (a.code = ''1700'' or a.code in (select f.asset_account from public.fixed_assets f where f.company_id = p_company))), 0), 2) g,
       round(coalesce((select sum(x.cost) from public.fixed_assets f cross join lateral public.asset_fig(f.id) x where f.company_id = p_company and f.acquire_date <= p_as_of and (f.status <> ''disposed'' or f.disposed_on > p_as_of)), 0), 2) r) z)),');

-- N1: keys that begin with «_» are the server's own words between its functions (_sa, _fa, _fp, _vt, _lt, _li). They are taken out of every document
-- that comes from outside, in its head and its lines, before anything reads it; they stay only inside the call that made them (waad.fx_doc)
create or replace function public.doc_clean(p_doc jsonb) returns jsonb language sql stable set search_path = public as $$
  select case when jsonb_typeof(p_doc) <> 'object' or coalesce(current_setting('waad.fx_doc', true), '') = txid_current()::text then p_doc else
    (select coalesce(jsonb_object_agg(k, case when k = 'lines' and jsonb_typeof(v) = 'array' then (select coalesce(jsonb_agg(case when jsonb_typeof(l) = 'object'
         then (select coalesce(jsonb_object_agg(x.key, x.value), '{}') from jsonb_each(l) x where left(x.key, 1) <> '_') else l end order by o), '[]') from jsonb_array_elements(v) with ordinality t(l, o)) else v end), '{}')
       from jsonb_each(p_doc) e(k, v) where left(k, 1) <> '_') end $$;
revoke all on function public.doc_clean(jsonb) from public, anon, authenticated;
do $$ declare f text; o oid; d text; begin
  foreach f in array array['post_purchase_bill', 'post_purchase_bill_wh', 'post_sales_invoice', 'post_sales_invoice_wh', 'post_sales_invoice_sn', 'post_sales_invoice_tax', 'post_debit_note', 'pos_sale', 'order_invoice',
                           'sales_doc_save', 'sales_doc_save_wh', 'po_save', 'po_save_wh', 'po_bill'] loop
    for o in select p.oid from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = f loop
      d := pg_get_functiondef(o); if position('public.doc_clean(p_doc)' in d) > 0 then continue; end if;
      if d !~ '\nbegin\s' or d !~ 'p_doc jsonb' then raise exception '0368: % has no document to clean', f; end if;
      execute regexp_replace(d, '\nbegin\s', E'\nbegin\n  p_doc := public.doc_clean(p_doc);   -- 0368\n  ');
    end loop;
  end loop; end $$;

drop function public.zz_p368(text, text, text);
drop function public.zz_r368(text, text, text, text);
