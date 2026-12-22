-- 0316 — «جزئيا» items completed (verification of 2026-12-22, builder B):
--   1. Attachments on the accounting documents: the journal entry, the sales invoice, the purchase (supplier) invoice and the
--      receipt / payment vouchers carry supporting files (archive_docs linked by doc_kind / doc_id, 0286: same file store, quota,
--      5 MB limit, read by whoever reads the document's section). A posted document keeps its files: they are added any time
--      but never removed (the audit trigger of archive_docs already records each file added). A file on one of these documents
--      is read and added only by whoever sees the document itself (its department, its direction for a voucher, the member's
--      branches, the sales rep limit): a restrictive policy on archive_docs checks the document under the reader's own policies.
--   2. Input VAT on an ordinary purchase invoice only with the supplier's VAT number (VAT Implementing Regulations art. 49:
--      deduction needs a tax invoice; art. 53: a tax invoice carries the supplier's VAT number) — the same 15-digit rule and
--      message as petty cash and expense claims (0045, 0160). A foreign supplier is exempt here: its bill is an import or a
--      reverse charge (0283) and carries no Saudi VAT; a group sister counts with its own company's VAT number.
--   4. The sales order keeps its delivery address as it was (address jsonb), like the delivery note (0308): editing the customer's
--      address no longer changes old orders. Existing orders take the address they show today.

-- ---------- 1. attachments on journal entries, sales and purchase invoices, vouchers ----------
alter table public.archive_docs drop constraint if exists archive_docs_doc_kind_check;
alter table public.archive_docs add constraint archive_docs_doc_kind_check check (doc_kind is null or (doc_kind in ('journal','payment','asset','close_task','recon','audit_req','vendor_stmt','lc','deposit','cwip','sales_inv','purch_bill') and doc_id is not null));

create or replace function public.archive_doc_link_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare ok boolean;
begin
  if new.doc_kind is null then return new; end if;
  ok := case new.doc_kind
    when 'journal' then exists(select 1 from public.journal_entries where id = new.doc_id and company_id = new.company_id) and new.section = 'finance'
    -- a receipt voucher goes with sales (or finance), a payment voucher with purchases (or finance), as the vouchers themselves are read
    when 'payment' then exists(select 1 from public.payments x where x.id = new.doc_id and x.company_id = new.company_id
                                 and new.section in ('finance', case x.direction when 'in' then 'sales' else 'purch' end)
                                 and ((select auth.uid()) is null or public.branch_ok(x.company_id, x.branch_id)))
    when 'sales_inv' then exists(select 1 from public.sales_invoices x where x.id = new.doc_id and x.company_id = new.company_id
                                 and ((select auth.uid()) is null or public.branch_ok(x.company_id, x.branch_id))) and new.section in ('finance','sales')
    when 'purch_bill' then exists(select 1 from public.purchase_bills x where x.id = new.doc_id and x.company_id = new.company_id
                                 and ((select auth.uid()) is null or public.branch_ok(x.company_id, x.branch_id))) and new.section in ('finance','purch')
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

-- the file of a journal entry, voucher or invoice follows the document: the subquery runs under the reader's own policies on the
-- document (department, voucher direction, branch scope 0138/0272, sales rep 0310), one indexed lookup per attached file
drop policy if exists archive_docs_doc_scope on public.archive_docs;
create policy archive_docs_doc_scope on public.archive_docs as restrictive for all
  using (doc_kind is null or case doc_kind
    when 'journal' then exists(select 1 from public.journal_entries x where x.id = archive_docs.doc_id)
    when 'payment' then exists(select 1 from public.payments x where x.id = archive_docs.doc_id)
    when 'sales_inv' then exists(select 1 from public.sales_invoices x where x.id = archive_docs.doc_id)
    when 'purch_bill' then exists(select 1 from public.purchase_bills x where x.id = archive_docs.doc_id)
    else true end)
  with check (doc_kind is null or case doc_kind
    when 'journal' then exists(select 1 from public.journal_entries x where x.id = archive_docs.doc_id)
    when 'payment' then exists(select 1 from public.payments x where x.id = archive_docs.doc_id)
    when 'sales_inv' then exists(select 1 from public.sales_invoices x where x.id = archive_docs.doc_id)
    when 'purch_bill' then exists(select 1 from public.purchase_bills x where x.id = archive_docs.doc_id)
    else true end);

-- a posted books document keeps its supporting files (journal entries, invoices and vouchers are posted when saved; a void one
-- stays as evidence). The whole company's deletion, or the document's own removal by cascade, passes. Kept by design (audit trail):
-- the app shows no delete button on these files (finance.js fileBox keep, recarchive.js).
create or replace function public.posted_doc_files_keep() returns trigger language plpgsql security definer set search_path = public as $$
declare k text; d uuid; live boolean;
begin
  if public.purging() then return old; end if;
  if not exists(select 1 from public.companies where id = old.company_id) then return old; end if;
  if tg_table_name = 'purchase_bill_files' then k := 'purch_bill'; d := (to_jsonb(old)->>'bill_id')::uuid;
  else k := to_jsonb(old)->>'doc_kind'; d := nullif(to_jsonb(old)->>'doc_id', '')::uuid; end if;
  live := case k
    when 'journal' then exists(select 1 from public.journal_entries where id = d)
    when 'payment' then exists(select 1 from public.payments where id = d)
    when 'sales_inv' then exists(select 1 from public.sales_invoices where id = d)
    when 'purch_bill' then exists(select 1 from public.purchase_bills where id = d)
    else false end;
  if live then raise exception 'مرفقات المستند المرحّل تبقى معه ولا تُحذف، أضف مرفقا مصححا بدلا منها' using errcode = 'P0001'; end if;
  return old;
end $$;
revoke all on function public.posted_doc_files_keep() from public, anon, authenticated;
drop trigger if exists posted_doc_files_keep on public.archive_docs;
create trigger posted_doc_files_keep before delete on public.archive_docs for each row when (old.doc_kind in ('journal','payment','sales_inv','purch_bill')) execute function public.posted_doc_files_keep();
drop trigger if exists posted_doc_files_keep on public.purchase_bill_files;
create trigger posted_doc_files_keep before delete on public.purchase_bill_files for each row execute function public.posted_doc_files_keep();

-- ---------- 2. input VAT on a purchase invoice needs the supplier's VAT number ----------
create or replace function public.supplier_vat_ok(p_party uuid) returns boolean
language sql stable security definer set search_path = public as $$
  -- foreign only for a real two-letter code other than SA; 'SA', 'KSA', 'السعودية', blank or null = Saudi (the VAT number is needed)
  select coalesce((select coalesce(p.vat_no, '') ~ '^3[0-9]{13}3$'
      or (upper(btrim(coalesce(p.country, ''))) ~ '^[A-Z]{2}$' and upper(btrim(p.country)) <> 'SA')
      or (p.group_company_id is not null and exists(select 1 from public.companies c where c.id = p.group_company_id and coalesce(c.vat_no, '') ~ '^3[0-9]{13}3$'))
    from public.parties p where p.id = p_party), false)
$$;
revoke all on function public.supplier_vat_ok(uuid) from public, anon, authenticated;

-- every path that books a purchase invoice checks it: post_purchase_bill (the form through post_purchase_bill_wh, a foreign-currency
-- bill, a subcontractor's claim, a sister company's invoice) and po_bill (the bill of a purchase order). The check runs once the bill
-- is complete (its VAT is summed after the insert), just before the function returns.
create or replace function public.bill_vat_check(p_bill uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if exists(select 1 from public.purchase_bills b where b.id = p_bill and b.vat > 0 and not public.supplier_vat_ok(b.party_id)) then
    raise exception 'لاسترداد الضريبة أدخل الرقم الضريبي للمورد (15 رقماً)'; end if;
end $$;
revoke all on function public.bill_vat_check(uuid) from public, anon, authenticated;

do $p$
declare fn regprocedure; src text;
begin
  foreach fn in array array['public.post_purchase_bill(uuid, jsonb)'::regprocedure, 'public.po_bill(uuid, jsonb)'::regprocedure] loop
    src := pg_get_functiondef(fn);
    if (length(src) - length(replace(src, 'return bid;', ''))) / length('return bid;') <> 1 then raise exception '0316: expected one «return bid;» in %', fn; end if;
    execute replace(src, 'return bid;', 'perform public.bill_vat_check(bid);   -- 0316: input VAT needs the supplier''s VAT number
  return bid;');
  end loop;
end $p$;

-- ---------- 4. the sales order keeps its delivery address as it was ----------
alter table public.sales_orders add column if not exists address jsonb;
create or replace function public.so_address_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and new.address_id is not distinct from old.address_id and new.party_id is not distinct from old.party_id then return new; end if;
  new.address := public.address_snap(coalesce(new.address_id,
    (select a.id from public.party_addresses a where a.party_id = new.party_id and a.active and a.is_default and a.use in ('ship','both') limit 1)));
  return new;
end $$;
revoke all on function public.so_address_trg() from public, anon, authenticated;
drop trigger if exists so_address_trg on public.sales_orders;
create trigger so_address_trg before insert or update of address_id, party_id on public.sales_orders for each row execute function public.so_address_trg();

-- the addresses of a document: «snap» is the address the document keeps
create or replace function public.doc_addresses(p_kind text, p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c uuid; pty uuid; br uuid; cur uuid; sn jsonb;
begin
  if p_kind = 'order' then select company_id, party_id, branch_id, address_id, address into c, pty, br, cur, sn from public.sales_orders where id = p_id;
  else select n.company_id, n.party_id, o.branch_id, n.address_id, n.address into c, pty, br, cur, sn from public.delivery_notes n join public.sales_orders o on o.id = n.order_id where n.id = p_id; end if;
  if c is null or not (public.fin_can(c, 'sales') or (p_kind = 'delivery' and public.fin_can(c, 'stock'))) or not public.branch_ok(c, br) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('current', cur, 'snap', sn, 'list', coalesce((select jsonb_agg(public.address_snap(a.id) || jsonb_build_object('id', a.id) order by a.is_default desc, a.label) from public.party_addresses a where a.party_id = pty and a.active), '[]'));
end $$;

-- existing orders keep the address they show today
update public.sales_orders o set address = public.address_snap(coalesce(o.address_id,
    (select a.id from public.party_addresses a where a.party_id = o.party_id and a.active and a.is_default and a.use in ('ship','both') limit 1)))
 where o.address is null and (o.address_id is not null or exists(select 1 from public.party_addresses a where a.party_id = o.party_id and a.active and a.is_default and a.use in ('ship','both')));
