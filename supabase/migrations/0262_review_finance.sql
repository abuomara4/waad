-- 0262: the medium findings of the full review (2026-12-15) in finance and sales.

-- 1. ZATCA e-invoice totals = the invoice Waad posted. post_sales_invoice / post_credit_note round each line's VAT and add them up
--    (0003); the XML built the category VAT from round(taxable × rate), so a ten-line invoice of 1.03 posted 1.50 VAT and reported
--    1.55. zatca_doc_data now sends each line's stored amount and VAT, and the builder (supabase/functions/_shared/zatca.ts totals)
--    uses them as they are: the category VAT is the sum of its lines, within EN 16931 BR-S-09 / BR-CO-17's tolerance of 1.
create or replace function public.zatca_doc_data(p_doc uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare z public.zatca_docs; c public.companies; p public.parties; no text; d date; t timestamptz; ref text; rsn text; lines jsonb;
begin
  select * into z from public.zatca_docs where doc_id = p_doc;
  if not found then return null; end if;
  select * into c from public.companies where id = z.company_id;
  if z.kind = 'credit' then
    select n.no, n.date, n.created_at, n.reason, (select s.no from public.sales_invoices s where s.id = n.doc_id), n.party_id into no, d, t, rsn, ref, p.id
      from public.credit_notes n where n.id = p_doc;
    select coalesce(jsonb_agg(jsonb_build_object('name', coalesce(i.name, 'بند'), 'qty', l.qty, 'price', l.unit_price, 'rate', l.vat_rate,
      'amount', l.amount, 'vat', l.vat, 'exemptCode', i.vat_exempt_code, 'exemptReason', i.vat_exempt_reason) order by l.id), '[]') into lines
      from public.credit_note_lines l left join public.items i on i.id = l.item_id where l.note_id = p_doc;
  else
    select s.no, s.date, s.created_at, s.reason, (select r.no from public.sales_invoices r where r.id = s.ref_id), s.party_id into no, d, t, rsn, ref, p.id
      from public.sales_invoices s where s.id = p_doc;
    select coalesce(jsonb_agg(jsonb_build_object('name', coalesce(i.name, 'بند'), 'qty', l.qty, 'price', l.unit_price, 'rate', l.vat_rate,
      'amount', l.amount, 'vat', l.vat, 'exemptCode', i.vat_exempt_code, 'exemptReason', i.vat_exempt_reason) order by l.id), '[]') into lines
      from public.sales_invoice_lines l left join public.items i on i.id = l.item_id where l.invoice_id = p_doc;
  end if;
  select * into p from public.parties where id = p.id;
  return jsonb_build_object('kind', z.kind, 'type', z.inv_type, 'no', no, 'uuid', z.doc_id, 'icv', z.icv,
    'issueDate', d, 'issueTime', to_char(t at time zone 'Asia/Riyadh', 'HH24:MI:SS'), 'refNo', ref, 'reason', rsn,
    'seller', jsonb_build_object('name', c.name, 'vat', c.vat_no, 'cr', coalesce((select nullif(b.cr_sub, '') from public.branches b where b.id = z.unit), c.cr_no), 'street', c.street, 'building', c.bld_no, 'district', c.district,
      'city', c.city, 'postal', c.postal_code, 'addNo', c.add_no),
    'buyer', case when z.inv_type = 'standard' or nullif(trim(p.vat_no), '') is not null then jsonb_build_object('name', p.name, 'vat', nullif(trim(p.vat_no), ''),
      'cr', p.cr_no, 'street', p.street, 'building', p.bld_no, 'district', p.district, 'city', p.city, 'postal', p.postal_code, 'addNo', p.add_no) end,
    'lines', lines);
end $$;
revoke all on function public.zatca_doc_data(uuid) from public, anon, authenticated;
grant execute on function public.zatca_doc_data(uuid) to service_role;

-- 2. A credit sale at the till skipped the approval rules: appr_doc_of left out every invoice with a pos_shift_id (0231), so a cashier
--    issued a large unpaid invoice that the sales-invoice screen would have sent for approval. A till sale paid in full at the counter
--    (cash, card, cheque, gift card, points) still needs none; the part left unpaid is now checked against the sales-invoice rules. The
--    gate runs at commit (deferred), after pos_sale has recorded the payments.
create or replace function public.appr_doc_of(p_table text, p_id uuid, out doc_type text, out amount numeric, out company_id uuid, out branch_id uuid)
language plpgsql stable security definer set search_path = public as $$
begin
  if p_table = 'sales_invoices' then
    select case when s.doc_type = 'invoice' then 'sales_invoice' end,
           case when s.pos_shift_id is null then s.total else s.total - public.paid_on(s.id) end, s.company_id, s.branch_id
      into doc_type, amount, company_id, branch_id
      from public.sales_invoices s where s.id = p_id and not coalesce(s.is_opening, false)
       and (s.pos_shift_id is null or s.total - public.paid_on(s.id) > 0.005);
  elsif p_table = 'sales_orders' then
    select case s.kind when 'order' then 'sales_order' else 'quote' end, s.total, s.company_id, s.branch_id into doc_type, amount, company_id, branch_id from public.sales_orders s where s.id = p_id;
  elsif p_table = 'credit_notes' then
    select 'credit_note', c.total, c.company_id, null::uuid into doc_type, amount, company_id, branch_id from public.credit_notes c where c.id = p_id;
  elsif p_table = 'payments' then
    select 'payment_out', p.amount, p.company_id, p.branch_id into doc_type, amount, company_id, branch_id from public.payments p where p.id = p_id and p.direction = 'out' and p.batch_id is null;
  elsif p_table = 'journal_entries' then
    select 'journal', (select coalesce(sum(l.debit), 0) from public.journal_lines l where l.entry_id = j.id), j.company_id, null::uuid into doc_type, amount, company_id, branch_id
      from public.journal_entries j where j.id = p_id and j.source = 'manual';
  elsif p_table = 'purchase_orders' then
    select 'purchase_order', o.total, o.company_id, o.branch_id into doc_type, amount, company_id, branch_id from public.purchase_orders o where o.id = p_id;
  elsif p_table = 'purchase_bills' then
    select 'purchase_bill', b.total, b.company_id, b.branch_id into doc_type, amount, company_id, branch_id from public.purchase_bills b where b.id = p_id and not coalesce(b.is_opening, false);
  end if;
end $$;
revoke all on function public.appr_doc_of(text, uuid) from public, anon, authenticated;

-- 3. A manual entry could be reversed twice by two clicks or two users: reverse_journal checked «already reversed» without a lock (0197).
--    The entry is now locked first, and a unique index keeps one reversal per entry (built only when the data has no duplicate yet).
create or replace function public.reverse_journal(p_entry uuid, p_date date default current_date) returns uuid
language plpgsql security definer set search_path = public as $$
declare j public.journal_entries;
begin
  select * into j from public.journal_entries where id = p_entry for update;
  if not found then raise exception 'القيد غير موجود'; end if;
  perform public.require_fin(j.company_id, 'jepost');
  if j.source <> 'manual' then raise exception 'القيود الآلية تُعكس بإلغاء مستندها'; end if;
  if exists(select 1 from public.journal_entries where reverses = p_entry) then raise exception 'القيد معكوس مسبقاً'; end if;
  return public.post_journal(j.company_id, p_date, 'عكس ' || j.no || ' — ' || j.memo, 'reversal', null,
    (select jsonb_agg(jsonb_build_object('a', l.account_code, 'd', l.credit, 'c', l.debit, 'cc', l.cost_center_id)
        || case when x.line_id is null then '{}'::jsonb else jsonb_build_object('dims', jsonb_strip_nulls(jsonb_build_object('1', x.d1, '2', x.d2, '3', x.d3, '4', x.d4, '5', x.d5,
             '6', x.d6, '7', x.d7, '8', x.d8, '9', x.d9, '10', x.d10))) end order by l.id)
     from public.journal_lines l left join public.journal_line_dims x on x.line_id = l.id where l.entry_id = p_entry), p_entry);
end $$;
do $$
declare n int;
begin
  select count(*) into n from (select reverses from public.journal_entries where reverses is not null group by reverses having count(*) > 1) x;
  if n = 0 then
    create unique index if not exists journal_entries_one_reversal on public.journal_entries(reverses) where reverses is not null;
  else
    raise notice 'journal_entries: % entries already reversed more than once — the unique index waits until they are corrected', n;
  end if;
end $$;

-- 4. A sales user lifted a customer's credit limit by editing the card (PATCH parties.credit_limit = null), then posted past it: the
--    limit binds everyone but owner/admin/finance (credit_limit_guard, 0048), so only they change the limit or the payment terms.
create or replace function public.party_credit_terms_guard() returns trigger
language plpgsql set search_path = public as $$
begin
  if (select auth.uid()) is null then return new; end if;   -- server jobs and migrations
  if (new.credit_limit is distinct from old.credit_limit or new.terms_days is distinct from old.terms_days)
     and not coalesce(public.has_role(new.company_id, array['owner','admin','finance']), false) then
    raise exception 'حد الائتمان ومدة السداد يغيّرهما المالك أو المدير أو المدير المالي' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function public.party_credit_terms_guard() from public, anon, authenticated;
drop trigger if exists parties_credit_terms_guard on public.parties;
create trigger parties_credit_terms_guard before update of credit_limit, terms_days on public.parties
  for each row execute function public.party_credit_terms_guard();

-- 5. A till sale sent twice: when the answer was lost after the server saved the sale, the device retried (or queued it offline with a
--    new id) and a second invoice, stock move and cash were recorded. The screen now sends its own key with the sale (p_doc.client), the
--    same key on a retry of the same cart and in the offline queue; a key already used returns the first invoice.
create table if not exists public.pos_sale_keys (
  company_id uuid not null references public.companies(id) on delete cascade,
  client_id text not null check (client_id ~ '^[A-Za-z0-9-]{8,64}$'),
  invoice_id uuid references public.sales_invoices(id) on delete cascade,
  at timestamptz not null default now(),
  primary key (company_id, client_id)
);
create index if not exists pos_sale_keys_inv on public.pos_sale_keys(invoice_id);
alter table public.pos_sale_keys enable row level security;
revoke all on public.pos_sale_keys from public, anon, authenticated;

create or replace function public.pos_sale_pts(p_company uuid, p_shift uuid, p_doc jsonb, p_cash numeric, p_card numeric, p_cheque jsonb default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare iid uuid; c public.companies; pts int := coalesce(nullif(p_doc->>'points', '')::int, 0); val numeric; tot numeric; r jsonb;
  k text := nullif(btrim(coalesce(p_doc->>'client', '')), '');
begin
  perform public.require_fin(p_company, 'sales');
  if k is not null then
    if k !~ '^[A-Za-z0-9-]{8,64}$' then raise exception 'معرّف البيع غير صحيح' using errcode = '22023'; end if;
    perform pg_advisory_xact_lock(hashtext('pos_sale:' || p_company::text || ':' || k));
    select invoice_id into iid from public.pos_sale_keys where company_id = p_company and client_id = k;
    if found then return jsonb_build_object('invoice', iid, 'duplicate', true); end if;
  end if;
  select * into c from public.companies where id = p_company;
  val := round(pts * coalesce(c.loyalty_value, 0), 2);
  if pts > 0 and pts > coalesce((select sum(points) from public.loyalty_ledger where party_id = nullif(p_doc->>'party', '')::uuid), 0) then
    raise exception 'رصيد النقاط %', coalesce((select sum(points) from public.loyalty_ledger where party_id = nullif(p_doc->>'party', '')::uuid), 0); end if;
  iid := public.pos_sale(p_company, p_shift, p_doc - 'points' - 'client', p_cash, p_card, p_cheque);
  select total into tot from public.sales_invoices where id = iid;
  if round(coalesce(p_cash, 0), 2) + round(coalesce(p_card, 0), 2) + round(coalesce((p_cheque->>'amount')::numeric, 0), 2) + val > tot + 0.005 then raise exception 'المدفوع مع النقاط أكبر من الإجمالي'; end if;
  r := public.loyalty_apply(p_company, iid, pts);
  if k is not null then insert into public.pos_sale_keys(company_id, client_id, invoice_id) values (p_company, k, iid); end if;
  return jsonb_build_object('invoice', iid, 'loyalty', r);
end $$;
revoke all on function public.pos_sale_pts(uuid, uuid, jsonb, numeric, numeric, jsonb) from public, anon;
grant execute on function public.pos_sale_pts(uuid, uuid, jsonb, numeric, numeric, jsonb) to authenticated;

-- a repeated sale does not take the gift card again
create or replace function public.pos_sale_gift(p_company uuid, p_shift uuid, p_doc jsonb, p_cash numeric, p_card numeric, p_cheque jsonb, p_gift_code text, p_gift numeric)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r jsonb; iid uuid; left_ numeric;
begin
  if not coalesce(public.fin_can(p_company, 'sales'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  r := public.pos_sale_pts(p_company, p_shift, p_doc, p_cash, p_card, p_cheque);
  iid := (r->>'invoice')::uuid;
  if coalesce((r->>'duplicate')::boolean, false) then
    return r || jsonb_build_object('gift_left', (select public.gift_card_left(g.id) from public.gift_cards g where g.company_id = p_company and g.code = upper(btrim(coalesce(p_gift_code, ''))))); end if;
  left_ := public.gift_card_redeem(p_company, iid, p_gift_code, p_gift);
  return r || jsonb_build_object('gift_left', left_);
end $$;
revoke all on function public.pos_sale_gift(uuid, uuid, jsonb, numeric, numeric, jsonb, text, numeric) from public, anon;
grant execute on function public.pos_sale_gift(uuid, uuid, jsonb, numeric, numeric, jsonb, text, numeric) to authenticated;

-- the offline queue: the sale's own key when the screen gave one (so a sale the server already saved online is not made again),
-- else the queue's id; a sale found under its key is not marked as made offline
create or replace function public.pos_sale_offline(p_company uuid, p_shift uuid, p_doc jsonb, p_cash numeric, p_card numeric, p_client text, p_at timestamptz) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.companies; inv uuid; r jsonb;
begin
  select * into c from public.companies where id = p_company;
  if not found or not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not c.pos_offline then raise exception 'البيع دون اتصال غير مفعّل في منشأتك'; end if;
  if p_client is null or p_client !~ '^[A-Za-z0-9-]{8,64}$' then raise exception 'معرّف البيع غير صحيح' using errcode = '22023'; end if;
  select invoice_id into inv from public.pos_offline_sales where company_id = p_company and client_id = p_client;
  if found then return jsonb_build_object('invoice', inv, 'duplicate', true); end if;   -- already sent: a retry does nothing
  if p_at is null or p_at > now() + interval '2 minutes' or p_at < now() - interval '72 hours' then raise exception 'وقت البيع دون اتصال غير صحيح' using errcode = '22023'; end if;
  if coalesce((p_doc->>'points')::int, 0) <> 0 then raise exception 'لا تُستخدم النقاط دون اتصال' using errcode = '22023'; end if;
  r := public.pos_sale_pts(p_company, p_shift, p_doc || jsonb_build_object('client', coalesce(nullif(btrim(coalesce(p_doc->>'client', '')), ''), p_client)),
                           coalesce(p_cash, 0), coalesce(p_card, 0), null);
  if coalesce((r->>'duplicate')::boolean, false) then return r; end if;
  insert into public.pos_offline_sales(company_id, client_id, invoice_id, sold_at) values (p_company, p_client, (r->>'invoice')::uuid, p_at);
  return r || jsonb_build_object('offline', true);
end $$;
revoke all on function public.pos_sale_offline(uuid, uuid, jsonb, numeric, numeric, text, timestamptz) from public, anon;
grant execute on function public.pos_sale_offline(uuid, uuid, jsonb, numeric, numeric, text, timestamptz) to authenticated;

notify pgrst, 'reload schema';
