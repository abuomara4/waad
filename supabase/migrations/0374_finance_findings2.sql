-- 0374: second round of the 500-person trial company: finance, sales, purchasing and stock (F4 to F25, 2026-12-26). F1 to F3 are 0372 and 0373.
-- Functions are patched on their live bodies, so what a parallel migration changed in them stays; a patch that finds nothing stops the migration.
-- Official texts (opened 26 Dec 2026, zatca.gov.sa):
--   VAT IR = «Implementing Regulations of the Value Added Tax Law» (EN PDF). Guides: «Imports and Exports under VAT Provisions» 2nd ed.,
--   «Capital Assets under VAT Provisions» v2, «Guideline for Amendments to the Implementing Regulation of VAT» (April 2025).
--   VAT IR 40(4), 40(5), 40(6): a credit or debit note belongs to the return of the period of the event or of the note, never to a return already filed.
--   VAT IR 49(8): input VAT may be deducted in a later period, up to five calendar years after the year of the supply.
--   VAT IR 63(1): tax understated in a filed return is corrected with the Authority within 20 days of knowing; 63(3): below SAR 5,000 in the next return;
--   63(2), 63(4): tax overstated in any later return, within five years.
--   VAT IR 32: export of goods at zero rate needs customs, commercial and transport documents within 90 days of the supply; without them the sale is domestic.
--   VAT IR 33: services to a customer who is not resident, unless they benefit somebody here or are done on goods here. Until the GCC electronic services
--   system works the other GCC states count as abroad (Exports guide 9.2, 9.4).
--   VAT IR 50(2), 50(3): a restricted vehicle (not only for work, its VAT never deducted) is sold outside the scope; every other business asset is a
--   taxable sale, also when it was bought without VAT (Capital Assets guide 4.3, 4.3.1). VAT IR 30: real estate is exempt.

create or replace function public.zz_p374(p_fn text, p_old text, p_new text) returns void language plpgsql set search_path = public as $$
declare f record; d text; n int := 0;
begin
  for f in select p.oid from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.proname = p_fn loop
    d := pg_get_functiondef(f.oid);
    if position(p_old in p_new) > 0 and position(p_new in d) > 0 then n := n + 1;   -- already done
    elsif position(p_old in d) > 0 then execute replace(d, p_old, p_new); n := n + 1;
    elsif position(p_new in d) > 0 then n := n + 1; end if;
  end loop;
  if n = 0 then raise exception '0374: % has no %', p_fn, left(p_old, 90); end if;
end $$;

/* ================= 1. a filed VAT return closes its period (F4) ================= */
-- every document the return adds up (vat_return_rows). A rejected e-invoice must still be cancelled in the books (0306): what it takes out of the filed
-- return is entered in the present period as a correction, so return and ledger agree
create or replace function public.vat_filed_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare o jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end; n jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
  cid uuid := coalesce(n->>'company_id', o->>'company_id')::uuid; dt text := case tg_table_name when 'customs_vat' then 'decl_date' else 'date' end; od date; nd date; r public.vat_returns; amt numeric; v numeric;
begin
  if public.purging() or not exists(select 1 from public.vat_returns where company_id = cid) then return case when tg_op = 'DELETE' then old else new end; end if;
  od := (o->>dt)::date; nd := (n->>dt)::date;
  if tg_table_name = 'petty_claims' then od := case when o->>'status' = 'approved' then coalesce((o->>'vat_on')::date, od) end; nd := case when n->>'status' = 'approved' then coalesce((n->>'vat_on')::date, nd) end; end if;   -- the day its VAT enters the return
  if coalesce((coalesce(n, o)->>'is_opening')::boolean, false) then return case when tg_op = 'DELETE' then old else new end; end if;
  if tg_table_name = 'petty_claims' then   -- counted once approved, and only with VAT
    if not exists(select 1 from jsonb_array_elements(coalesce(n, o)->'lines') x where coalesce(nullif(x->>'vat', '')::numeric, 0) > 0) then return case when tg_op = 'DELETE' then old else new end; end if;
    if tg_op = 'UPDATE' and (o->>'status' = 'approved') = (n->>'status' = 'approved') and od is not distinct from nd then return new; end if;
    if coalesce(n->>'status', '') <> 'approved' and coalesce(o->>'status', '') <> 'approved' then return case when tg_op = 'DELETE' then old else new end; end if;
  elsif tg_op = 'UPDATE' and tg_table_name in ('sales_invoices', 'purchase_bills') then
    if o->>'status' is not distinct from n->>'status' and od is not distinct from nd and o->>'vat_treat' is not distinct from n->>'vat_treat' and o->>'rc_vat' is not distinct from n->>'rc_vat' then return new; end if;
  elsif tg_op = 'UPDATE' and od is not distinct from nd then return new; end if;
  select * into r from public.vat_returns where company_id = cid and (od between period_from and period_to or nd between period_from and period_to) order by period_from limit 1;
  if not found then return case when tg_op = 'DELETE' then old else new end; end if;
  if tg_op = 'UPDATE' and n->>'status' = 'void' and o->>'status' = 'posted' then
    if tg_table_name = 'sales_invoices' and exists(select 1 from public.zatca_docs z where z.doc_id = (n->>'id')::uuid and z.inv_type = 'standard' and z.status in ('rejected', 'failed')) then
      amt := (o->>'subtotal')::numeric; v := (o->>'vat')::numeric;
      if v <> 0 then
        insert into public.vat_adjustments(company_id, date, box, amount, vat, kind, orig_from, orig_to, reason)
        values (cid, public.riyadh_today(), 'corr', -amt, -v, 'correction', r.period_from, r.period_to, 'إلغاء الفاتورة ' || (n->>'no') || ' التي رفضتها زاتكا بعد تقديم إقرار فترتها'); end if;
      return new;
    end if;
    raise exception 'قُدِّم إقرار ضريبة القيمة المضافة لفترة هذا المستند (% إلى %)، فلا يُلغى: أصدر إشعارا بتاريخ اليوم ليدخل الفرق في الإقرار الحالي', r.period_from, r.period_to;
  end if;
  raise exception '%', format(case tg_table_name
      when 'purchase_bills' then 'قُدِّم إقرار ضريبة القيمة المضافة للفترة %s إلى %s. سجّل فاتورة المورد بتاريخ في الفترة الحالية ورقمها كما هو: ضريبتها تُخصم في إقرار لاحق (اللائحة التنفيذية، م49/8)'
      when 'credit_notes' then 'قُدِّم إقرار ضريبة القيمة المضافة للفترة %s إلى %s. اجعل تاريخ الإشعار في الفترة الحالية: يدخل في إقرار الفترة التي يصدر فيها (اللائحة التنفيذية، م40)'
      when 'sales_invoices' then 'قُدِّم إقرار ضريبة القيمة المضافة للفترة %s إلى %s، فلا تدخلها فاتورة جديدة. أصدرها بتاريخ اليوم إن كان الفرق أقل من 5,000 ريال، وإلا صحّح الإقرار لدى الهيئة خلال 20 يوما من العلم بالخطأ وافتحه هنا من مركز الضرائب (اللائحة التنفيذية، م63)'
      else 'قُدِّم إقرار ضريبة القيمة المضافة للفترة %s إلى %s. اختر تاريخا في الفترة الحالية، أو افتح الإقرار من مركز الضرائب' end, r.period_from, r.period_to);
end $$;
revoke all on function public.vat_filed_guard() from public, anon, authenticated;
do $$ declare t text; begin
  foreach t in array array['sales_invoices', 'purchase_bills', 'credit_notes', 'customs_vat', 'petty_claims', 'prepay_applications', 'vat_bad_debts', 'vat_adjustments'] loop
    execute format('drop trigger if exists vat_filed_guard on public.%I', t);
    execute format('create trigger vat_filed_guard before insert or update or delete on public.%I for each row execute function public.vat_filed_guard()', t); end loop; end $$;

-- a petty cash claim still waiting when its month is filed (or closed in the books) is approved like a late supplier invoice: the entry and its VAT are of
-- today, in the present return (VAT IR 49(8)); the claim keeps the date of its receipts
alter table public.petty_claims add column if not exists vat_on date;   -- the day it entered the books and the return, when that is not its own date
select public.zz_p374('petty_claim_decide', 'jl jsonb; eid uuid; emp text;', 'jl jsonb; eid uuid; emp text; pd date;');
select public.zz_p374('petty_claim_decide', 'eid := public.post_journal(c.company_id, c.date, ''تسوية عهدة '' || c.no || '' — '' || emp,', 'pd := case when (c.vat > 0 and exists(select 1 from public.vat_returns vr where vr.company_id = c.company_id and c.date between vr.period_from and vr.period_to))
      or c.date <= (select x.books_closed_through from public.companies x where x.id = c.company_id) then public.riyadh_today() else c.date end;
  eid := public.post_journal(c.company_id, pd, ''تسوية عهدة '' || c.no || '' — '' || emp || case when pd <> c.date then '' (مستنداتها بتاريخ '' || c.date || '')'' else '''' end,');
select public.zz_p374('petty_claim_decide', 'set status = ''approved'', entry_id = eid,', 'set status = ''approved'', entry_id = eid, vat_on = nullif(pd, c.date),');
select public.zz_p374('vat_return_rows', '''petty'', c.id, c.id, c.no, c.date,', '''petty'', c.id, c.id, c.no, coalesce(c.vat_on, c.date),');
select public.zz_p374('vat_docs', '''petty'', c.id, c.id, c.no, c.date,', '''petty'', c.id, c.id, c.no, coalesce(c.vat_on, c.date),');
select public.zz_p374(f, 'c.status = ''approved'' and c.date between', 'c.status = ''approved'' and coalesce(c.vat_on, c.date) between') from unnest(array['vat_return_rows', 'vat_docs', 'vat_summary']) f;

-- a return whose figures no longer equal its documents (changed before this rule, or filed again elsewhere) says so
select public.zz_p374('vat_return', '''net'', f.net,', '''net'', f.net, ''now_net'', (public.vat_return_core(p_company, p_from, p_to, null, false)->>''net'')::numeric,');

/* ================= 2. the reason of a zero rate is written on the line (F5) ================= */
alter table public.sales_invoice_lines add column if not exists vat_code text;
alter table public.credit_note_lines add column if not exists vat_code text;
alter table public.sales_order_lines add column if not exists vat_code text;
alter table public.sales_invoices add column if not exists export_doc jsonb;   -- {to, decl_no, decl_on, ship_no, ship_on, place, by, at}
alter table public.sales_invoices add column if not exists asset_id uuid references public.fixed_assets(id);
alter table public.sales_invoices add column if not exists no_rev boolean not null default false;   -- a tax invoice that is no sale: advances, the sale of a fixed asset
alter table public.sales_invoices add column if not exists adv_net numeric(14,2) not null default 0;   -- an earlier advance that this claim invoice was reduced by
alter table public.sales_invoices add column if not exists adv_vat numeric(14,2) not null default 0;
create index if not exists sales_invoices_asset on public.sales_invoices(asset_id) where asset_id is not null;

-- the countries of the world by their two letters (ISO 3166-1 alpha-2, as in iso3166.tab of the IANA time zone database); «XX» is none
create or replace function public.country_ok(p text) returns boolean language sql immutable set search_path = public as $$
  select coalesce(upper(btrim(p)) = any(string_to_array('AD AE AF AG AI AL AM AO AQ AR AS AT AU AW AX AZ BA BB BD BE BF BG BH BI BJ BL BM BN BO BQ BR BS BT BV BW BY BZ CA CC CD CF CG CH CI CK CL CM CN CO CR CU CV CW CX CY CZ DE DJ DK DM DO DZ EC EE EG EH ER ES ET FI FJ FK FM FO FR GA GB GD GE GF GG GH GI GL GM GN GP GQ GR GS GT GU GW GY HK HM HN HR HT HU ID IE IL IM IN IO IQ IR IS IT JE JM JO JP KE KG KH KI KM KN KP KR KW KY KZ LA LB LC LI LK LR LS LT LU LV LY MA MC MD ME MF MG MH MK ML MM MN MO MP MQ MR MS MT MU MV MW MX MY MZ NA NC NE NF NG NI NL NO NP NR NU NZ OM PA PE PF PG PH PK PL PM PN PR PS PT PW PY QA RE RO RS RU RW SA SB SC SD SE SG SH SI SJ SK SL SM SN SO SR SS ST SV SX SY SZ TC TD TF TG TH TJ TK TL TM TN TO TR TT TV TW TZ UA UG UM US UY UZ VA VC VE VG VI VN VU WF WS YE YT ZA ZM ZW', ' ')), false) $$;
revoke all on function public.country_ok(text) from public, anon, authenticated;
-- where the goods go: written on the invoice, else the customer's country (none = the Kingdom)
create or replace function public.export_country(p_party uuid) returns text language sql stable security definer set search_path = public as $$
  select case when public.country_ok(p.country) and upper(btrim(p.country)) <> 'SA' then upper(btrim(p.country)) end from public.parties p where p.id = p_party $$;
revoke all on function public.export_country(uuid) from public, anon, authenticated;

-- one answer for quotes, orders and invoices: the code of a line at 0%, or a clear refusal
create or replace function public.vat_line_code(p_company uuid, p_party uuid, p_item uuid, p_code text, p_to text) returns text
language plpgsql stable security definer set search_path = public as $$
declare it public.items; c text := nullif(btrim(coalesce(p_code, '')), ''); ctry text := public.export_country(p_party); dest text := coalesce(nullif(upper(btrim(coalesce(p_to, ''))), ''), ctry);
begin
  select * into it from public.items where id = p_item;
  if it.id is null or not exists(select 1 from public.companies x where x.id = p_company and nullif(btrim(coalesce(x.vat_no, '')), '') is not null) then return null; end if;
  if c is null then c := case when coalesce(it.vat_rate, 15) = 0 then it.vat_exempt_code end; end if;
  if c is null and ctry is not null then c := case when it.type = 'service' then 'VATEX-SA-33' else 'VATEX-SA-32' end; end if;
  if c is null and it.type <> 'service' and dest is not null and dest <> 'SA' then c := 'VATEX-SA-32'; end if;
  if c is null then return null; end if;
  if c not in ('VATEX-SA-32', 'VATEX-SA-33') and c is distinct from it.vat_exempt_code then raise exception 'سبب الصفر على البند «%» يُختار من بطاقة الصنف؛ في الفاتورة التصدير فقط', it.name; end if;
  if c = 'VATEX-SA-32' and dest is not null and not public.country_ok(dest) then raise exception 'بلد وصول التصدير «%» غير معروف: اكتب رمز الدولة بحرفين مثل AE', dest; end if;
  if c = 'VATEX-SA-32' and (dest is null or dest = 'SA') then
    raise exception 'البند «%» بنسبة 0%% لأنه تصدير، والعميل داخل المملكة: حدّد البلد الذي تُشحن إليه البضاعة، أو اجعل الضريبة 15%%', it.name; end if;
  if c = 'VATEX-SA-33' and ctry is null then
    raise exception 'البند «%» بنسبة 0%% لأنه خدمة لغير مقيم، والعميل داخل المملكة: اكتب دولته في بطاقته إن كان خارجها، أو اجعل الضريبة 15%%', it.name; end if;
  return c;
end $$;
revoke all on function public.vat_line_code(uuid, uuid, uuid, text, text) from public, anon, authenticated;

create or replace function public.sil_zero_rate_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare nm text; s public.sales_invoices;
begin
  if coalesce(new.vat_rate, 15) <> 0 or new.item_id is null then new.vat_code := null; return new; end if;
  select * into s from public.sales_invoices where id = new.invoice_id;
  if s.asset_id is not null and new.vat_code in ('VATEX-SA-30', 'VATEX-SA-32') then null;   -- asset_sell asked
  elsif coalesce(s.is_opening, false) or coalesce(s.doc_type, 'invoice') <> 'invoice' then
    if new.vat_code is null then select i.vat_exempt_code into new.vat_code from public.items i where i.id = new.item_id; end if;
  else
    new.vat_code := public.vat_line_code(s.company_id, s.party_id, new.item_id, new.vat_code, s.export_doc->>'to');
    if new.vat_code is null then
      select i.name into nm from public.items i join public.companies c on c.id = s.company_id where i.id = new.item_id and nullif(btrim(coalesce(c.vat_no, '')), '') is not null;
      if found then raise exception 'الصنف «%» خاضع للضريبة: البيع بنسبة 0%% لعميل خارج المملكة (تصدير)، أو برمز إعفاء في بطاقة الصنف (مثل الأدوية)', nm; end if;
    end if;
  end if;
  -- an export is a standard invoice for the Authority, never a simplified one
  if new.vat_code in ('VATEX-SA-32', 'VATEX-SA-33') then
    update public.zatca_docs set inv_type = 'standard' where doc_id = new.invoice_id and status = 'pending' and hash is null and inv_type <> 'standard'; end if;
  return new;
end $$;
create or replace function public.cnl_vat_code() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if coalesce(new.vat_rate, 15) = 0 and new.vat_code is null and exists(select 1 from public.credit_notes n where n.id = new.note_id and n.kind = 'sales') then
    select l.vat_code into new.vat_code from public.sales_invoice_lines l where l.id = new.src_line;
    if new.vat_code is null and new.src_line is null then select i.vat_exempt_code into new.vat_code from public.items i where i.id = new.item_id; end if;
  end if;
  return new;
end $$;
revoke all on function public.sil_zero_rate_guard(), public.cnl_vat_code() from public, anon, authenticated;
drop trigger if exists cnl_vat_code on public.credit_note_lines;
create trigger cnl_vat_code before insert on public.credit_note_lines for each row execute function public.cnl_vat_code();
-- what is posted keeps the code its item has today (the only one known); from now on a change of the card changes no invoice
update public.sales_invoice_lines l set vat_code = i.vat_exempt_code from public.items i where i.id = l.item_id and l.vat_rate = 0 and l.vat_code is null and i.vat_exempt_code is not null;
-- the lines of the notes are append-only (cnl_immutable), so an older note is left as it is and its reason is read from the invoice line it returns
create or replace function public.cnl_code(p public.credit_note_lines) returns text language sql stable set search_path = public as $$
  select case when coalesce(p.vat_rate, 15) <> 0 then null when p.vat_code is not null then p.vat_code
    when p.src_line is not null then (select z.vat_code from public.sales_invoice_lines z where z.id = p.src_line)
    else coalesce((select min(z.vat_code) from public.credit_notes n join public.sales_invoice_lines z on z.invoice_id = n.doc_id where n.id = p.note_id and n.kind = 'sales' and z.item_id = p.item_id and z.vat_rate = 0),
                  (select i.vat_exempt_code from public.items i where i.id = p.item_id)) end $$;
revoke all on function public.cnl_code(public.credit_note_lines) from public, anon, authenticated;

select public.zz_p374('vat_return_rows', 'public.vat_scat(l.vat_rate, it.vat_exempt_code)', 'public.vat_scat(l.vat_rate, l.vat_code)');
select public.zz_p374('vat_return_rows', 'public.vat_scat(l.vat_rate, l.vat_code), ''credit''', 'public.vat_scat(l.vat_rate, public.cnl_code(l)), ''credit''');
select public.zz_p374('zatca_doc_data', '''exemptCode'', i.vat_exempt_code, ''exemptReason'', i.vat_exempt_reason', '''exemptCode'', l.vat_code, ''exemptReason'', public.vatex_text(l.vat_code, i.vat_exempt_code, i.vat_exempt_reason)');
select public.zz_p374('zatca_doc_data', '''exemptCode'', l.vat_code, ''exemptReason'', public.vatex_text(l.vat_code, i.vat_exempt_code, i.vat_exempt_reason)) order by l.id), ''[]'') into lines
      from public.credit_note_lines l', '''exemptCode'', public.cnl_code(l), ''exemptReason'', public.vatex_text(public.cnl_code(l), i.vat_exempt_code, i.vat_exempt_reason)) order by l.id), ''[]'') into lines
      from public.credit_note_lines l');
select public.zz_p374('zatca_doc_data', 'if fl is null then fl := nullif(coalesce(p.zatca_flags, ''''), ''''); end if;',
  'if fl is null then fl := nullif(coalesce(p.zatca_flags, ''''), ''''); end if;
  if z.inv_type = ''standard'' and coalesce(fl, '''') !~ ''E'' and exists(select 1 from jsonb_array_elements(lines) x where x->>''exemptCode'' in (''VATEX-SA-32'', ''VATEX-SA-33'')) then fl := coalesce(fl, '''') || ''E''; end if;   -- 0374');
-- the Authority's wording of the two export reasons (the same as the item card, inventory.js)
create or replace function public.vatex_text(p_code text, p_item_code text, p_item_text text) returns text language sql immutable set search_path = public as $$
  select case when p_code is null then null when p_code = p_item_code and p_item_text is not null then p_item_text when p_code = 'VATEX-SA-32' then 'Export of goods' when p_code = 'VATEX-SA-33' then 'Export of services'
    when p_code = 'VATEX-SA-30' then 'Real estate transactions mentioned in Article 30 of the VAT Regulations' else p_item_text end $$;
revoke all on function public.vatex_text(text, text, text) from public, anon, authenticated;

-- the destination and the code travel with the document
select public.zz_p374('post_sales_invoice', 'insert into public.sales_invoices(company_id, no, date, due_date, party_id, subtotal, vat, total, note)
  values (p_company, no, d, coalesce((p_doc->>''due'')::date, d), pid, 0, 0, 0, p_doc->>''note'') returning id, warehouse_id into iid, wid;',
  'if nullif(btrim(coalesce(p_doc->>''export_to'', '''')), '''') is not null and (not public.country_ok(p_doc->>''export_to'') or upper(btrim(p_doc->>''export_to'')) = ''SA'') then
    raise exception ''بلد وصول التصدير دولة خارج المملكة برمزها من حرفين مثل AE، لا عنوان داخل المملكة''; end if;
  insert into public.sales_invoices(company_id, no, date, due_date, party_id, subtotal, vat, total, note, export_doc, asset_id, no_rev)
  values (p_company, no, d, coalesce((p_doc->>''due'')::date, d), pid, 0, 0, 0, p_doc->>''note'', case when nullif(btrim(coalesce(p_doc->>''export_to'', '''')), '''') is not null then jsonb_build_object(''to'', upper(btrim(p_doc->>''export_to''))) end,
          case when coalesce(current_setting(''waad.asset_sale'', true), '''') = txid_current()::text then (p_doc->>''asset'')::uuid end, coalesce(current_setting(''waad.asset_sale'', true), '''') = txid_current()::text) returning id, warehouse_id into iid, wid;');
select public.zz_p374('post_sales_invoice', 'amount, vat, cost, label_total, label_incl, fx_price) values (iid,', 'amount, vat, cost, label_total, label_incl, vat_code, fx_price) values (iid,');
select public.zz_p374('post_sales_invoice', '(l->>''_li'')::boolean, case when public.fx_amt(l)', '(l->>''_li'')::boolean, nullif(btrim(coalesce(l->>''vx'', '''')), ''''), case when public.fx_amt(l)');
select public.zz_p374('so_fill_lines', 'fx_price, section, opt, alt, picked, config, cfg_add)
    values (', 'fx_price, vat_code, section, opt, alt, picked, config, cfg_add)
    values (');
select public.zz_p374('so_fill_lines', 'vr, amt, vt, fxp, left(', 'vr, amt, vt, fxp, case when vr = 0 then public.vat_line_code(p_company, o.party_id, it.id, l->>''vx'', case when o.address->>''country'' ~* ''^[a-z]{2}$'' then o.address->>''country'' end) end, left(');
select public.zz_p374('quote_to_order', 'amount, vat, fx_price, section, config, cfg_add)
  select nid, item_id, description, qty, unit_price, disc_pct, net_price, vat_rate, amount, vat, fx_price, section', 'amount, vat, fx_price, vat_code, section, config, cfg_add)
  select nid, item_id, description, qty, unit_price, disc_pct, net_price, vat_rate, amount, vat, fx_price, vat_code, section');
select public.zz_p374('quote_convert', 'amount, vat, fx_price, section, config, cfg_add)
  select nid, item_id, description, qty, unit_price, disc_pct, net_price, vat_rate, amount, vat, fx_price, section', 'amount, vat, fx_price, vat_code, section, config, cfg_add)
  select nid, item_id, description, qty, unit_price, disc_pct, net_price, vat_rate, amount, vat, fx_price, vat_code, section');
select public.zz_p374('order_invoice', '''price'', ol.net_price, ''vat'', ol.vat_rate)', '''price'', ol.net_price, ''vat'', ol.vat_rate, ''vx'', ol.vat_code)');
select public.zz_p374('order_invoice', '''note'', ''أمر بيع '' || o.no, ''lines'', inv)', '''note'', ''أمر بيع '' || o.no, ''export_to'', coalesce(p_doc->>''export_to'', case when public.country_ok(o.address->>''country'') and upper(btrim(o.address->>''country'')) <> ''SA'' then o.address->>''country'' end), ''lines'', inv)');

-- the evidence of an export: customs declaration, transport document, place of delivery (VAT IR 32(3)); the files hang on the invoice as before
create or replace function public.export_proof_save(p_invoice uuid, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare s public.sales_invoices; dt date; st date; dest text := upper(btrim(coalesce(p->>'to', '')));
begin
  select * into s from public.sales_invoices where id = p_invoice for update;
  if not found or not coalesce(public.branch_ok(s.company_id, s.branch_id), false) then raise exception 'الفاتورة غير موجودة'; end if;
  if not (public.fin_can(s.company_id, 'sales') or public.fin_can(s.company_id, 'vat')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.sales_invoice_lines where invoice_id = s.id and vat_code = 'VATEX-SA-32') then raise exception 'ليست فاتورة تصدير سلع'; end if;
  if not public.country_ok(dest) or dest = 'SA' then raise exception 'اكتب بلد الوصول خارج المملكة، حرفان مثل AE'; end if;
  begin dt := nullif(p->>'decl_on', '')::date; st := nullif(p->>'ship_on', '')::date; exception when others then raise exception 'التاريخ غير صحيح'; end;
  if dt > public.riyadh_today() or st > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  update public.sales_invoices set export_doc = jsonb_strip_nulls(jsonb_build_object('to', dest, 'decl_no', left(nullif(btrim(coalesce(p->>'decl_no', '')), ''), 80), 'decl_on', dt, 'ship_no', left(nullif(btrim(coalesce(p->>'ship_no', '')), ''), 80),
    'ship_on', st, 'place', left(nullif(btrim(coalesce(p->>'place', '')), ''), 200), 'by', public.signer_name(s.company_id), 'at', now())) where id = s.id;
end $$;
create or replace function public.export_proof_ok(p jsonb) returns boolean language sql immutable as $$
  select coalesce(p ? 'decl_no' and p ? 'decl_on' and p ? 'ship_no' and p ? 'ship_on' and p ? 'place', false) $$;
create or replace function public.exports_open(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.fin_can(p_company, 'sales') or public.fin_can(p_company, 'vat')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'no', s.no, 'date', s.date, 'party', p.name, 'total', x.a, 'due', s.date + 90, 'days', s.date + 90 - public.riyadh_today()) order by s.date, s.no)
    from public.sales_invoices s join public.parties p on p.id = s.party_id
    join lateral (select sum(l.amount) a from public.sales_invoice_lines l where l.invoice_id = s.id and l.vat_code = 'VATEX-SA-32') x on x.a is not null
   where s.company_id = p_company and s.status = 'posted' and not s.is_opening and not public.export_proof_ok(s.export_doc)
     and (p_company in (select public.unscoped_cos()) or public.branch_ok(p_company, s.branch_id)) and (p_company not in (select public.rep_own_cos()) or s.sales_rep_id in (select public.my_emp_ids()))
     and x.a > coalesce((select sum(cl.amount) from public.credit_note_lines cl join public.credit_notes n on n.id = cl.note_id where n.doc_id = s.id and public.cnl_code(cl) = 'VATEX-SA-32'), 0)), '[]');
end $$;
revoke all on function public.export_proof_save(uuid, jsonb), public.export_proof_ok(jsonb), public.exports_open(uuid) from public, anon, authenticated;
grant execute on function public.export_proof_save(uuid, jsonb), public.export_proof_ok(jsonb), public.exports_open(uuid) to authenticated;
select public.zz_p374('tax_alerts', 'return coalesce((select jsonb_agg(x order by', 'select out || coalesce(jsonb_agg(jsonb_build_object(''kind'', ''export'', ''name'', x->>''no'', ''id'', x->>''id'', ''due'', (x->>''due'')::date, ''days'', (x->>''days'')::int)), ''[]'') into out
    from jsonb_array_elements(case when public.fin_can(p_company, ''vat'') then public.exports_open(p_company) else ''[]'' end) x where (x->>''days'')::int <= 30;   -- 0374
  return coalesce((select jsonb_agg(x order by');
select public.zz_p374('zatca_docs_guard', '(new.company_id, new.unit, new.icv, new.doc_id, new.inv_type) is distinct from (old.company_id, old.unit, old.icv, old.doc_id, old.inv_type)',
  '(new.company_id, new.unit, new.icv, new.doc_id) is distinct from (old.company_id, old.unit, old.icv, old.doc_id)
     or (new.inv_type is distinct from old.inv_type and not (old.inv_type = ''simplified'' and new.inv_type = ''standard'' and old.hash is null and old.status = ''pending''))');
select public.zz_p374('post_debit_note', '''warehouse'', p_doc->>''warehouse'', ''note''', '''warehouse'', p_doc->>''warehouse'', ''export_to'', r.export_doc->>''to'', ''note''');

/* ================= 3. money paid back to a customer (F6) ================= */
-- a payment voucher to a customer: out of the cash box or the bank, against the credit on one invoice (a credit note on a paid invoice, a payment too
-- many) or against money received on account. Dr 1200 / Cr cash. It is the ordinary voucher: number, print, cancellation, approval, branch
alter table public.rescissions add column if not exists payment_id uuid references public.payments(id);
create unique index if not exists rescissions_payment_one on public.rescissions(payment_id) where payment_id is not null;

create or replace function public.party_loose(p_party uuid) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sum(case when (y.direction = 'in') = (p.kind = 'customer') then y.amount else -y.amount end), 0)
    from public.payments y join public.parties p on p.id = y.party_id where y.party_id = p_party and y.invoice_id is null and y.bill_id is null $$;
-- what may be paid back on an invoice: its credit; on an advance never what invoices have used of the money received
create or replace function public.doc_credit(p_invoice uuid) returns numeric language sql stable security definer set search_path = public as $$
  select case when s.doc_type = 'prepay' then least(public.paid_on(s.id) - s.total, coalesce((select sum(public.pay_signed(y.direction, y.invoice_id, y.bill_id, y.amount)) from public.payments y where y.invoice_id = s.id), 0)
      - coalesce((select sum(a.amount) from public.prepay_applications a where a.prepay_id = s.id), 0)) else public.paid_on(s.id) - s.total end from public.sales_invoices s where s.id = p_invoice $$;
revoke all on function public.doc_credit(uuid) from public, anon, authenticated;
create or replace function public.customer_refund(p_company uuid, p_doc jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare pid uuid := (p_doc->>'party')::uuid; inv uuid := nullif(p_doc->>'invoice', '')::uuid; amt numeric := round((p_doc->>'amount')::numeric, 2); d date := coalesce(nullif(p_doc->>'date', '')::date, public.riyadh_today());
  acc text := coalesce(p_doc->>'account', '1120'); s public.sales_invoices; av numeric; no text; id_ uuid; ls date;
begin
  perform public.require_fin(p_company, 'sales');
  if not (public.fin_can(p_company, 'void') or public.fin_can(p_company, 'purch')) then raise exception 'رد المبلغ لمن يملك صلاحية الإلغاء أو صرف المدفوعات' using errcode = '42501'; end if;
  if nullif(p_doc->>'bill', '') is not null then raise exception 'المستند لا يطابق نوع السند'; end if;
  if amt is null or amt <= 0 then raise exception 'أدخل مبلغاً أكبر من صفر'; end if;
  if d > public.riyadh_today() then raise exception 'تاريخ السند لا يكون في المستقبل'; end if;
  if not public.is_cash_acc(p_company, acc) then raise exception 'اختر الصندوق أو البنك'; end if;
  perform 1 from public.parties where id = pid and company_id = p_company and kind = 'customer' for update;   -- two refunds of one credit wait for each other
  if not found then raise exception 'الطرف غير صالح'; end if;
  if inv is not null then
    select * into s from public.sales_invoices where id = inv and company_id = p_company and status = 'posted' for update;
    if not found then raise exception 'المستند غير موجود أو ملغى'; end if;
    if s.party_id <> pid then raise exception 'المستند لا يخص هذا الطرف'; end if;
    if not coalesce(public.branch_ok(p_company, s.branch_id), false) then raise exception 'الفرع خارج فروعك' using errcode = '42501'; end if;
    if s.pos_shift_id is not null and exists(select 1 from public.pos_shifts x where x.id = s.pos_shift_id and x.status = 'open') then raise exception 'فاتورة وردية مفتوحة: رُد المبلغ من نقطة البيع حتى يبقى حساب الوردية صحيحا'; end if;
    av := public.doc_credit(inv);
    select greatest(max(x), s.date) into ls from (select date x from public.credit_notes where doc_id = inv union all select date from public.payments where invoice_id = inv and direction = 'in') z;
    if av <= 0.004 and s.doc_type = 'prepay' and exists(select 1 from public.prepay_applications a where a.prepay_id = inv) then
      raise exception 'لا يُرد من الدفعة المقدمة % ما استُعمل في %', s.no, (select string_agg(distinct i.no, '، ') from public.prepay_applications a join public.sales_invoices i on i.id = a.invoice_id where a.prepay_id = inv); end if;
    if av <= 0.004 then raise exception 'لا رصيد للعميل على الفاتورة %: أصدر الإشعار الدائن أولا', s.no; end if;
  else
    if public.branch_scope(p_company) is not null then raise exception 'رد دفعة على الحساب لمن يرى كل الفروع: اختر الفاتورة' using errcode = '42501'; end if;
    av := public.party_loose(pid);   -- what he paid on account and no invoice took; what he owes elsewhere is not set off against it without him
    select max(date) into ls from public.payments where party_id = pid and invoice_id is null and direction = 'in';
    if av <= 0.004 then raise exception 'لا رصيد على الحساب لهذا العميل: اختر الفاتورة التي عليها الإشعار الدائن'; end if;
  end if;
  if amt > av + 0.001 then raise exception 'المبلغ أكبر من رصيد العميل (%)', round(av, 2); end if;
  if d < ls then raise exception 'تاريخ الرد قبل نشوء الرصيد في %', ls; end if;
  perform pg_advisory_xact_lock(hashtext('cash:' || p_company::text || ':' || acc));
  if amt > public.account_balance(p_company, acc, d) then raise exception 'الرصيد المتاح %', public.account_balance(p_company, acc, d); end if;
  no := public.next_doc_no(p_company, 'PV');
  insert into public.payments(company_id, no, direction, party_id, invoice_id, date, amount, account_code, note)
  values (p_company, no, 'out', pid, inv, d, amt, acc, p_doc->>'note') returning id into id_;
  perform public.post_journal(p_company, d, 'رد مبلغ لعميل ' || no || case when inv is not null then ' — الفاتورة ' || s.no else '' end, 'payment', id_,
    jsonb_build_array(jsonb_build_object('a', '1200', 'd', amt), jsonb_build_object('a', acc, 'c', amt)));
  return id_;
end $$;
revoke all on function public.party_loose(uuid), public.customer_refund(uuid, jsonb) from public, anon, authenticated;
select public.zz_p374('record_payment', 'perform public.require_fin(p_company, case dir when ''in'' then ''sales'' else ''purch'' end);', 'if dir = ''out'' and exists(select 1 from public.parties where id = pid and company_id = p_company and kind = ''customer'') then return public.customer_refund(p_company, p_doc); end if;   -- 0374
  perform public.require_fin(p_company, case dir when ''in'' then ''sales'' else ''purch'' end);');
select public.zz_p374('party_balance', '- coalesce((select sum(y.amount) from public.payments y where y.party_id = p_party and y.invoice_id is null and y.bill_id is null), 0)', '- public.party_loose(p_party)');
select public.zz_p374(f, 'where y.company_id = p_company and y.invoice_id is null and y.bill_id is null and y.date <= p_as_of', 'where y.company_id = p_company and y.invoice_id is null and y.bill_id is null and (p_kind = ''sales'') = (select q.kind = ''customer'' from public.parties q where q.id = y.party_id) and y.date <= p_as_of')
  from unnest(array['aging', 'aging_more']) f;
select public.zz_p374(f, 'and y.direction = case p_kind when ''sales'' then ''in'' else ''out'' end and (sc is null', 'and (sc is null') from unnest(array['aging', 'aging_more']) f;
select public.zz_p374('aging', 'sum(y.amount) amt', 'sum(case when (y.direction = ''in'') = (p_kind = ''sales'') then y.amount else -y.amount end) amt');
select public.zz_p374('aging_more', '0, 0, y.amount from', '0, 0, case when (y.direction = ''in'') = (p_kind = ''sales'') then y.amount else -y.amount end from');
select public.zz_p374('company_analytics', 'or direction = ''out'' and invoice_id is null)', 'or direction = ''out'' and invoice_id is null and not exists(select 1 from public.parties q where q.id = payments.party_id and q.kind = ''customer''))');
select public.zz_p374('ias24_note', 'coalesce((select sum(y.amount) from public.payments y where y.company_id = p_company and y.party_id = p.id and y.direction = ''in'' and y.invoice_id is null', 'coalesce((select sum(case when y.direction = ''in'' then y.amount else -y.amount end) from public.payments y where y.company_id = p_company and y.party_id = p.id and p.kind = ''customer'' and y.invoice_id is null');

-- the credit note of an advance invoice takes the advance back from where it lies (2175), not from the income of the services (4200)
-- never more than its unused part: what an invoice has used is earned, its VAT stays declared. The invoice row is locked before (as prepay_apply_core does), so
-- two notes, or a note and a use, wait for each other. A quantity has three decimals only: the last step takes exactly what is left
select public.zz_p374('post_credit_note', 'hi numeric[]; x jsonb;', 'hi numeric[]; x jsonb; pa public.sales_invoices; lf numeric; lv numeric; ud text;');
select public.zz_p374('post_credit_note', 'no := public.next_doc_no(p_company, case k when ''sales'' then ''CN'' else ''DN'' end);', 'if k = ''sales'' then   -- 0374
    select * into pa from public.sales_invoices where id = did and doc_type = ''prepay'';
    if found and exists(select 1 from public.prepay_applications where prepay_id = did) then
      select pa.total - sum(z.amount), pa.vat - sum(z.vat) into lf, lv from public.prepay_applications z where z.prepay_id = did;
      select lf - coalesce(sum(n.total), 0), lv - coalesce(sum(n.vat), 0) into lf, lv from public.credit_notes n where n.doc_id = did;
      select sum((e->>''amt'')::numeric + (e->>''vt'')::numeric) into r from jsonb_array_elements(prep) e;
      if r > lf + 0.001 and lf > 0 and lv >= 0 and jsonb_array_length(prep) = 1 and r - lf <= round(pa.total * 0.001, 2) + 0.01 then
        prep := jsonb_build_array(prep->0 || jsonb_build_object(''amt'', lf - lv, ''vt'', lv));
      elsif r > lf + 0.001 then
        select string_agg(distinct s.no, ''، '') into ud from public.prepay_applications z join public.sales_invoices s on s.id = z.invoice_id where z.prepay_id = did;
        if lf <= 0 then raise exception ''لم يبق من الدفعة المقدمة % ما يُلغى أو يُرد: استُعمل باقيها في %'', pa.no, ud; end if;
        raise exception ''بقي من الدفعة المقدمة % مبلغ % شاملا الضريبة، والباقي استُعمل في %. اجعل الكمية % على الأكثر'', pa.no, round(lf, 2), ud, trim_scale(ceil(lf / pa.total * 1000) / 1000);
      end if; end if; end if;
  no := public.next_doc_no(p_company, case k when ''sales'' then ''CN'' else ''DN'' end);');
select public.zz_p374('post_credit_note', 'a := case when it.type = ''service'' then ''4200'' else ''4100'' end;', 'a := case when exists(select 1 from public.sales_invoices zp where zp.id = did and zp.doc_type = ''prepay'') then ''2175'' when it.type = ''service'' then ''4200'' else ''4100'' end;');

-- what may be paid back to a customer, for the voucher and the cancellation screens
create or replace function public.customer_credits(p_company uuid, p_party uuid default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'sales');
  return jsonb_build_object('invoices', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'no', x.no, 'date', x.date, 'party', x.party_id, 'credit', x.cr) order by x.date, x.no) from (
      select s.id, s.no, s.date, s.party_id, round(public.doc_credit(s.id), 2) cr from public.sales_invoices s
       where s.company_id = p_company and s.status = 'posted' and (p_party is null or s.party_id = p_party)
         and s.id in (select n.doc_id from public.credit_notes n where n.company_id = p_company and n.kind = 'sales' and (p_party is null or n.party_id = p_party))
         and (p_company in (select public.unscoped_cos()) or public.branch_ok(p_company, s.branch_id)) and (p_company not in (select public.rep_own_cos()) or s.sales_rep_id in (select public.my_emp_ids()))) x where x.cr > 0.004), '[]'),
    'account', case when p_company in (select public.unscoped_cos()) then coalesce((select jsonb_object_agg(z.id, z.v) from (
      select p.id, round(public.party_loose(p.id), 2) v from public.parties p
       where p.company_id = p_company and p.kind = 'customer' and (p_party is null or p.id = p_party) and (p_company not in (select public.rep_own_cos()) or p.sales_rep_id in (select public.my_emp_ids())) and exists(select 1 from public.payments y where y.party_id = p.id and y.invoice_id is null and y.direction = 'in')) z where z.v > 0.004), '{}') else '{}' end,
    -- what those with money on account still owe on their invoices: said on the voucher before the money goes back
    'owes', case when p_company in (select public.unscoped_cos()) then coalesce((select jsonb_object_agg(z.id, z.v) from (
      select p.id, (select round(sum(greatest(s.total - public.paid_on(s.id), 0)), 2) from public.sales_invoices s where s.party_id = p.id and s.status = 'posted') v from public.parties p
       where p.company_id = p_company and p.kind = 'customer' and (p_party is null or p.id = p_party) and (p_company not in (select public.rep_own_cos()) or p.sales_rep_id in (select public.my_emp_ids())) and exists(select 1 from public.payments y where y.party_id = p.id and y.invoice_id is null and y.direction = 'in')) z where z.v > 0.004), '{}') else '{}' end,
    'refunds', coalesce((select jsonb_agg(jsonb_build_object('id', y.id, 'no', y.no, 'date', y.date, 'amount', y.amount, 'party', y.party_id, 'invoice', y.invoice_id, 'account', y.account_code) order by y.date desc, y.no desc)
      from public.payments y join public.parties p on p.id = y.party_id and p.kind = 'customer'
     where y.company_id = p_company and p_party is not null and y.party_id = p_party and y.direction = 'out' and y.void_of is null and public.pay_money(y.account_code) and not exists(select 1 from public.payments v where v.void_of = y.id)
       and not exists(select 1 from public.rescissions r where r.payment_id = y.id)
       and (p_company in (select public.unscoped_cos()) or public.branch_ok(p_company, y.branch_id)) and (p_company not in (select public.rep_own_cos()) or p.sales_rep_id in (select public.my_emp_ids()))), '[]'));
end $$;
revoke all on function public.customer_credits(uuid, uuid) from public, anon, authenticated;
grant execute on function public.customer_credits(uuid, uuid) to authenticated;

-- the 14-day list closes with the voucher that paid the money, never with a typed amount
select public.zz_p374('rescission_refund', 'cn uuid := nullif(p->>''credit_note'', '''')::uuid;', 'cn uuid := nullif(p->>''credit_note'', '''')::uuid; y public.payments; lft numeric;');
select public.zz_p374('rescission_refund', 'if d < r.notice_on or d >', 'if nullif(p->>''payment'', '''') is not null then   -- 0374: closed by the voucher that paid the money
    select * into y from public.payments where id = (p->>''payment'')::uuid and company_id = r.company_id and direction = ''out'' and void_of is null and public.pay_money(account_code) for update;
    if y.id is null or y.party_id is distinct from coalesce(r.party_id, y.party_id) or not exists(select 1 from public.parties q where q.id = y.party_id and q.kind = ''customer'')
       or (r.invoice_id is not null and y.invoice_id is distinct from r.invoice_id) then raise exception ''سند الصرف ليس لهذا العميل وفاتورته''; end if;
    if exists(select 1 from public.payments v where v.void_of = y.id) then raise exception ''السند ملغى مسبقا''; end if;
    if exists(select 1 from public.rescissions o where o.payment_id = y.id) then raise exception ''السند مسجل على فسخ آخر''; end if;
    d := y.date; a := y.amount;
    if r.invoice_id is not null then
      select public.paid_on(s.id) - s.total into lft from public.sales_invoices s where s.id = r.invoice_id;
      if lft > 0.01 then raise exception ''بقي للعميل % على الفاتورة: أكمل الرد بسند صرف قبل الإغلاق'', round(lft, 2); end if;
      select sum(z.amount) into a from public.payments z where z.invoice_id = r.invoice_id and z.direction = ''out'' and z.date >= r.notice_on;
    end if;
  elsif (cn is not null or r.invoice_id is null) and (coalesce(a, 0) <> 0 or exists(select 1 from public.sales_invoices s where s.id = r.invoice_id and public.paid_on(s.id) - s.total > 0.004)) then
    raise exception ''يُغلق الرد بسند صرف للعميل: سجّل السند أولا ثم اختره هنا (أو صفر إن لم يكن العميل قد دفع شيئا)'';
  elsif r.invoice_id is null and r.party_id is not null and public.party_loose(r.party_id) > 0.004 and length(btrim(coalesce(p->>''alt_note'', ''''))) < 5 then
    raise exception ''للعميل على الحساب %: رُدّها بسند صرف، أو اكتب في «ما يثبت ذلك» لماذا ليست لهذا العقد'', round(public.party_loose(r.party_id), 2); end if;
  if d < r.notice_on or d >');
select public.zz_p374('rescission_refund', 'credit_note_id = cn, closed_by', 'credit_note_id = cn, payment_id = y.id, closed_by');
-- a voucher cancelled later: the money did not go back after all, so the refund is due again
create or replace function public.rescission_pay_void() returns trigger language plpgsql security definer set search_path = public as $$
begin
  update public.rescissions set status = 'open', payment_id = null, refund_on = null, refund_amount = null, refund_method = null, alt_reason = null, alt_note = null, closed_by = null, closed_at = null where payment_id = new.void_of;
  return null;
end $$;
revoke all on function public.rescission_pay_void() from public, anon, authenticated;
drop trigger if exists rescission_pay_void on public.payments;
create trigger rescission_pay_void after insert on public.payments for each row when (new.void_of is not null) execute function public.rescission_pay_void();

/* ================= 4. one engine for both cash flow statements (F7) ================= */
-- withholding tax to be remitted (2360) is a tax payable, not a long-term liability: its payment is operating
select public.zz_p374('fs_line_default', 'between ''2360'' and ''2369'' then ''NCL_OTHER''', 'between ''2365'' and ''2369'' then ''NCL_OTHER''');
select public.zz_p374('fs_line_default', 'between ''2350'' and ''2359'' then ''TAX_PAY''', 'between ''2350'' and ''2364'' then ''TAX_PAY''');
-- what an account is for the cash flow: the company's own mapping of its accounts to statement lines (0286), the ordinary one until it is made
create or replace function public.cf_accounts(p_company uuid) returns table(code text, type text, line text, cf text) language sql stable security definer set search_path = public as $$
  select a.code, a.type, coalesce(f.code, d.code), case when a.parent_code = '1100' and (f.code is null or a.fs_line is distinct from f.code) then 'cash' else coalesce(f.cf, d.cf) end
    from public.accounts a
    left join public.fs_lines f on f.company_id = a.company_id and f.code = coalesce((select x.code from public.fs_lines x where x.company_id = a.company_id and x.code = a.fs_line), public.fs_line_default(a.code, a.type))
    left join public.fs_default_lines() d on d.code = public.fs_line_default(a.code, a.type)
   where a.company_id = p_company and not a.is_header $$;

-- every journal line of the period with the activity it belongs to. The entries of one asset sale (its invoice, the money, the disposal) are one event, so
-- the sale shows as the money received. The part of a bill or invoice that is a fixed asset is investing also when it is paid later (IAS 7 paragraph 16).
-- What is paid on a lease before and after it starts is financing (IFRS 16 paragraph 50), its VAT and interest operating as before
create or replace function public.cf_lines(p_company uuid, p_from date, p_to date) returns table(gid uuid, src text, code text, type text, line text, cf text, act text, amt numeric)
language sql stable security definer set search_path = public set enable_nestloop = on as $$
  with ac as materialized (select * from public.cf_accounts(p_company)),
  ent as (
    select e.id, coalesce(o.source, e.source) src, coalesce(o.source_id, e.source_id) sid from public.journal_entries e left join public.journal_entries o on o.id = e.reverses
     where e.company_id = p_company and e.date between p_from and p_to and coalesce(o.source, e.source) not in ('closing', 'opening')),
  ev as (
    select t.id, t.src, coalesce(si.id, pi.id, ai.id, t.id) gid,
           case when pi.asset_id is not null then pi.subtotal / nullif(pi.total, 0) when si.asset_id is not null then si.subtotal / nullif(si.total, 0)
                when y.bill_id is not null then (select sum(bl.amount) from public.purchase_bill_lines bl join ac on ac.code = bl.account_code where bl.bill_id = y.bill_id and ac.cf = 'inv')
                  / nullif((select b.total from public.purchase_bills b where b.id = y.bill_id), 0) end shr
      from ent t
      left join public.payments y on y.id = t.sid and t.src in ('receipt', 'payment')
      left join public.sales_invoices pi on pi.id = y.invoice_id and pi.asset_id is not null
      left join public.sales_invoices si on si.id = t.sid and t.src = 'sales' and si.asset_id is not null
      left join lateral (select x.id from public.sales_invoices x where t.src = 'asset' and x.asset_id = t.sid and x.status = 'posted'
                           and exists(select 1 from public.journal_lines q where q.entry_id = t.id and q.account_code = '4200') order by x.created_at desc limit 1) ai on true),
  ln as (
    select v.gid, v.src, l.account_code code, ac.type, ac.line, ac.cf, l.credit - l.debit amt, coalesce(v.shr, 0) shr, l.account_code in ('1200', '2100') split
      from public.jl_rows(p_company) l join ev v on v.id = l.entry_id join ac on ac.code = l.account_code)
  select n.gid, n.src, n.code, n.type, n.line, n.cf, x.act, x.amt
    from ln n cross join lateral (
      select 'inv'::text act, round(n.amt * n.shr, 2) amt where n.split and n.shr > 0
      union all select case when n.cf = 'cash' then 'cash' when n.code in ('1400', '2200') then 'op'
                            when n.src = 'asset' then 'inv' when n.src = 'lease' and n.code not like '581%' then 'fin'
                            when n.src = 'sales' and n.shr > 0 and n.type = 'rev' then 'inv'
                            when n.cf in ('inv', 'fin') then n.cf else 'op' end, case when n.split and n.shr > 0 then n.amt - round(n.amt * n.shr, 2) else n.amt end) x
   where x.amt <> 0 $$;

-- (cf_engine and cf_indirect join only what cf_lines gave, and the planner cannot know how much that is: without nested loops 100,000 entries take seconds)
-- the money itself: each event's cash, given to its activities. When an activity moves the other way (goods got on a lease or on credit) it is set against
-- the others, so only money that really moved is shown, and the sum is always the change of the cash accounts
-- p_lines adds the lines behind it, summed by event (act '#'), for the indirect statement: the entries are read once, not twice
create or replace function public.cf_engine(p_company uuid, p_from date, p_to date, p_lines boolean) returns table(gid uuid, act text, line text, code text, amount numeric, src text, cf text, pl boolean)
language sql stable security definer set search_path = public set enable_nestloop = off as $$
  with l as materialized (select * from public.cf_lines(p_company, p_from, p_to)),
  c as (select l.gid, -sum(l.amt) c from l where l.act = 'cash' group by 1 having sum(l.amt) <> 0),
  a0 as materialized (select l.gid, l.act, sum(l.amt) n from l join c on c.gid = l.gid where l.act <> 'cash' group by 1, 2),
  a as (select * from a0 union all select c.gid, 'op', c.c - coalesce(z.n, 0) from c left join (select a0.gid, sum(a0.n) n from a0 group by 1) z on z.gid = c.gid),   -- lines of another branch that the reader does not see
  a1 as (select a.gid, a.act, sum(a.n) n from a group by 1, 2 having sum(a.n) <> 0),
  a2 as (select a1.gid, a1.act, a1.n, c.c, sum(a1.n) over (partition by a1.gid order by a1.act) run, sum(a1.n) over (partition by a1.gid) tot from a1 join c on c.gid = a1.gid where sign(a1.n) = sign(c.c)),
  a3 as materialized (select a2.gid, a2.act, round(a2.c * a2.run / a2.tot, 2) - round(a2.c * (a2.run - a2.n) / a2.tot, 2) v from a2),
  k0 as (select l.gid, l.act, case when l.act = 'fin' and l.src = 'lease' then 'LEASE_LIAB' when l.act = 'inv' and l.cf <> 'inv' then 'PPE' else l.line end line,
                case when l.act = 'op' then l.code end code, a3.v, sum(l.amt) n from l join a3 on a3.gid = l.gid and a3.act = l.act group by 1, 2, 3, 4, 5 having sum(l.amt) <> 0),
  k1 as materialized (select * from k0 where sign(k0.n) = sign(k0.v)),
  k2 as (select k1.*, sum(k1.n) over (partition by k1.gid, k1.act order by k1.line, k1.code nulls first) run, sum(k1.n) over (partition by k1.gid, k1.act) tot from k1)
  select k2.gid, k2.act, k2.line, k2.code, round(k2.v * k2.run / k2.tot, 2) - round(k2.v * (k2.run - k2.n) / k2.tot, 2), null::text, null::text, null::boolean from k2
  union all select a3.gid, a3.act, 'OTHER', null, a3.v, null, null, null from a3 left join (select distinct k1.gid, k1.act from k1) y on y.gid = a3.gid and y.act = a3.act where y.gid is null
  union all select l.gid, '#', l.line, null, sum(l.amt), l.src, l.cf, l.type in ('rev', 'exp') from l where p_lines and l.act <> 'cash' group by l.gid, l.line, l.src, l.cf, l.type in ('rev', 'exp') $$;
create or replace function public.cf_cash(p_company uuid, p_from date, p_to date) returns table(gid uuid, act text, line text, code text, amount numeric)
language sql stable security definer set search_path = public as $$ select e.gid, e.act, e.line, e.code, e.amount from public.cf_engine(p_company, p_from, p_to, false) e $$;
revoke all on function public.cf_accounts(uuid), public.cf_lines(uuid, date, date), public.cf_engine(uuid, date, date, boolean), public.cf_cash(uuid, date, date) from public, anon, authenticated;

create or replace function public.cash_flow(p_company uuid, p_from date, p_to date) returns table(section text, line text, amount numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'reports');
  return query
  with cash as (select a.code from public.cf_accounts(p_company) a where a.cf = 'cash'),
       cls as (select k.act, case
                 when k.act = 'inv' and k.line in ('PPE', 'CWIP', 'ROU') then 'شراء وبيع الأصول الثابتة' when k.act = 'inv' then 'استثمارات وأصول أخرى طويلة الأجل'
                 when k.act = 'fin' and k.line = 'LEASE_LIAB' then 'سداد التزامات عقود الإيجار'
                 when k.act = 'fin' and k.line in (select f.code from public.fs_default_lines() f where f.section = 'eq') then 'رأس المال والمسحوبات' when k.act = 'fin' then 'القروض والتمويل'
                 when k.code in ('1200', '1150') then 'تحصيلات من العملاء'
                 when k.code in ('2100', '2160') then 'مدفوعات للموردين'
                 when k.code in ('2300', '2400', '2500', '5200', '5210', '1500') then 'الرواتب والمزايا والسلف'
                 when k.code in ('2200', '1400') then 'ضريبة القيمة المضافة'
                 when a.type = 'rev' then 'إيرادات نقدية أخرى'
                 when a.type = 'exp' then 'مصروفات تشغيلية'
                 else 'تشغيلية أخرى' end ln, k.amount amt
                 from public.cf_cash(p_company, p_from, p_to) k left join public.accounts a on a.company_id = p_company and a.code = k.code)
  select '0open'::text, 'النقدية أول الفترة'::text, coalesce((select sum(l.debit - l.credit) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id
           where l.company_id = p_company and (e.date < p_from or (e.date <= p_to and public.je_is_opening(e.source, e.reverses))) and l.account_code in (select cash.code from cash)), 0)::numeric
  union all
  select case cls.act when 'op' then '1operating' when 'inv' then '2investing' else '3financing' end, cls.ln, sum(cls.amt)::numeric from cls group by cls.act, cls.ln having sum(cls.amt) <> 0
  union all
  select '9close', 'النقدية آخر الفترة', coalesce((select sum(l.debit - l.credit) from public.jl_rows(p_company) l join public.journal_entries e on e.id = l.entry_id
           where l.company_id = p_company and e.date <= p_to and l.account_code in (select cash.code from cash)), 0)::numeric
  order by 1, 3 desc;
end $$;

-- the indirect statement starts from the profit and ends in the same operating figure. What moved in investing and financing accounts without money
-- is named by its cause (depreciation, sale of assets, interest added to a debt), and what was bought on credit leaves the change of the payables
create or replace function public.cf_indirect(p_company uuid, p_from date, p_to date) returns jsonb
language sql stable security definer set search_path = public set enable_nestloop = off as $$
  with g as materialized (select * from public.cf_engine(p_company, p_from, p_to, true)), k as materialized (select * from g where g.act <> '#'),
  isb as materialized (select g.gid, g.src, g.line, g.cf, g.pl, g.amount amt from g where g.act = '#'),
  res as materialized (select g.gid, sum(g.v) r from (select i.gid, i.amt v from isb i where not i.pl and i.cf in ('inv', 'fin') union all select k.gid, -k.amount from k where k.act <> 'op') g group by 1 having round(sum(g.v), 2) <> 0),
  -- first the causes in the results of the same event, then its working capital accounts
  w0 as (select i.gid, 1 lvl, case when i.src in ('asset', 'sales') then 'disposal' when i.line = 'DEPREC' or i.src = 'depreciation' then 'dep' when i.line = 'FIN_COST' then 'interest' when i.line = 'IMPAIR' then 'impair' else 'other' end k, sum(i.amt) n
           from isb i join res on res.gid = i.gid where i.pl group by 1, 2, 3
         union all select i.gid, 2, i.line, sum(i.amt) from isb i join res on res.gid = i.gid where not i.pl and i.cf not in ('inv', 'fin') group by 1, 2, 3),
  w1 as (select w0.*, res.r, sum(abs(w0.n)) over (partition by w0.gid order by w0.lvl, w0.k) run from w0 join res on res.gid = w0.gid where sign(w0.n) = -sign(res.r)),
  w2 as materialized (select w1.lvl, w1.k, sum(sign(w1.r) * greatest(least(abs(w1.n), abs(w1.r) - (w1.run - abs(w1.n))), 0)) v from w1 group by 1, 2),
  adj as (select z.k, sum(z.v) v from (select w2.k, w2.v from w2 where w2.lvl = 1 union all select 'other', coalesce((select sum(res.r) from res), 0) - coalesce((select sum(w2.v) from w2), 0)) z group by 1 having round(sum(z.v), 2) <> 0),
  nm as (select f.code, f.name, f.name_en, f.sort, f.cf from public.fs_lines f where f.company_id = p_company),
  bs as (select z.line, sum(z.v) v from (select i.line, i.amt v from isb i where not i.pl and i.cf not in ('inv', 'fin') union all select w2.k, w2.v from w2 where w2.lvl = 2) z group by 1 having round(sum(z.v), 2) <> 0)
  select jsonb_build_object(
    'profit', coalesce((select sum(i.amt) from isb i where i.pl), 0),
    'noncash', coalesce((select sum(adj.v) from adj), 0),
    'adj', coalesce((select jsonb_agg(jsonb_build_object('k', adj.k, 'amount', adj.v) order by adj.k) from adj), '[]'),
    'provisions', coalesce((select jsonb_agg(jsonb_build_object('line', x.line, 'name', nm.name, 'name_en', nm.name_en, 'amount', x.v) order by nm.sort) from bs x join nm on nm.code = x.line where nm.cf = 'noncash'), '[]'),
    'wc', coalesce((select jsonb_agg(jsonb_build_object('line', x.line, 'name', nm.name, 'name_en', nm.name_en, 'amount', x.v) order by nm.sort) from bs x join nm on nm.code = x.line where nm.cf <> 'noncash'), '[]'),
    'investing', coalesce((select jsonb_agg(jsonb_build_object('line', x.line, 'name', coalesce(nm.name, 'أخرى'), 'name_en', coalesce(nm.name_en, 'Other'), 'amount', x.s) order by nm.sort)
        from (select k.line, sum(k.amount) s from k where k.act = 'inv' group by 1 having round(sum(k.amount), 2) <> 0) x left join nm on nm.code = x.line), '[]'),
    'financing', coalesce((select jsonb_agg(jsonb_build_object('line', x.line, 'name', coalesce(nm.name, 'أخرى'), 'name_en', coalesce(nm.name_en, 'Other'), 'amount', x.s) order by nm.sort)
        from (select k.line, sum(k.amount) s from k where k.act = 'fin' group by 1 having round(sum(k.amount), 2) <> 0) x left join nm on nm.code = x.line), '[]')) $$;
revoke all on function public.cf_indirect(uuid, date, date) from public, anon, authenticated;
create or replace function public.cash_flow_indirect(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'reports');
  perform public.need_all_branches(p_company);
  perform public.fs_seed(p_company);
  return public.cf_indirect(p_company, p_from, p_to) || (select jsonb_build_object(
      'cash_open', coalesce(sum(j.debit - j.credit) filter (where e.date < p_from or public.je_is_opening(e.source, e.reverses)), 0), 'cash_close', coalesce(sum(j.debit - j.credit), 0))
    from public.jl_rows(p_company) j join public.journal_entries e on e.id = j.entry_id
   where j.company_id = p_company and e.date <= p_to and j.account_code in (select a.code from public.cf_accounts(p_company) a where a.cf = 'cash'));
end $$;

/* ================= 5. expired goods are not sold without a word (F8) ================= */
-- 0308 had a switch that stops them. Now a sale takes the valid batches, earliest expiry first; an expired one leaves only when somebody who may adjust
-- stock says why (the reason stays on the stock movement), and with the switch on not even then
-- a sale made at the till without a connection is already done: the customer has left with the goods. It is recorded, whatever the rules say today,
-- and marked for review (pos_offline_sales.review)
create or replace function public.pos_off() returns boolean language sql stable set search_path = public as $$ select coalesce(current_setting('waad.pos_off', true), '') = txid_current()::text $$;
create or replace function public.expired_ok(p_company uuid) returns text language sql stable security definer set search_path = public as $$
  select case when public.pos_off() then 'بيع تم دون اتصال، بانتظار المراجعة' else
    (select nullif(split_part(current_setting('waad.expired_ok', true), '|', 2), '') where split_part(coalesce(current_setting('waad.expired_ok', true), ''), '|', 1) = txid_current()::text and not (public.supply_cfg(p_company)).block_expired) end $$;
revoke all on function public.pos_off(), public.expired_ok(uuid) from public, anon, authenticated;
select public.zz_p374('sm_before', 'if new.source in (''sale'',''production'') and (public.supply_cfg(new.company_id)).block_expired and exists(', 'if (new.source = ''sale'' or (new.source = ''production'' and (public.supply_cfg(new.company_id)).block_expired)) and exists(');
select public.zz_p374('sm_before', 'if free - held - old_ + new.qty < -0.0005 then', 'if new.source = ''sale'' and old_ > 0 and free - held - old_ + new.qty < -0.0005 and free - held + new.qty >= -0.0005 then   -- 0374
      select name into nm from public.items where id = new.item_id;
      if public.expired_ok(new.company_id) is not null then
        old_ := 0; new.note := left(coalesce(new.note || '' · '', '''') || ''بيع منتهي الصلاحية'' || case when public.pos_off() then '''' else '' باعتماد '' || coalesce(public.signer_name(new.company_id), '''') end || '': '' || public.expired_ok(new.company_id), 500);
      elsif (public.supply_cfg(new.company_id)).block_expired then raise exception ''الصالح من «%» % فقط والباقي منتهي الصلاحية، وبيعه ممنوع في إعدادات المخزون'', nm, trim_scale(greatest(free - held - old_, 0));
      else raise exception ''الصالح من «%» % فقط والباقي منتهي الصلاحية: لا يُباع إلا باعتماد من يملك تسوية المخزون وبسبب مكتوب'', nm, trim_scale(greatest(free - held - old_, 0)); end if;
    end if;
    if free - held - old_ + new.qty < -0.0005 then');
select public.zz_p374('sm_batches', 'expiry is not distinct from coalesce(new.expiry, expiry)) desc, expiry nulls last', 'expiry is not distinct from coalesce(new.expiry, expiry)) desc, (new.source = ''sale'' and expiry is not null and expiry < new.date), expiry nulls last');
select public.zz_p374('sm_batches', 'blk := new.source in (''sale'',''production'') and (public.supply_cfg(new.company_id)).block_expired;', 'blk := new.source in (''sale'',''production'') and (public.supply_cfg(new.company_id)).block_expired and not public.pos_off();');
select public.zz_p374('post_sales_invoice', 'perform public.stock_lock(p_company);
  for l in', 'perform set_config(''waad.expired_ok'', '''', true);
  if length(btrim(coalesce(p_doc->>''expired_reason'', ''''))) > 0 then   -- 0374
    if not coalesce(public.fin_can(p_company, ''stockadj''), false) then raise exception ''بيع المنتهي يعتمده من يملك صلاحية تسوية المخزون'' using errcode = ''42501''; end if;
    if length(btrim(p_doc->>''expired_reason'')) < 5 then raise exception ''اكتب سبب بيع المنتهي''; end if;
    perform set_config(''waad.expired_ok'', txid_current()::text || ''|'' || left(replace(btrim(p_doc->>''expired_reason''), ''|'', '' ''), 300), true); end if;
  perform public.stock_lock(p_company);
  for l in');

-- the same for a day whose VAT return is filed: the sale is dated today and enters the present return, as F4 says for an invoice; whether that is enough or
-- the filed return is corrected with the Authority is decided by the amount of the tax (VAT IR 63), so finance is told the day, the period and the total
alter table public.pos_offline_sales add column if not exists review jsonb;          -- {vat: {from, to}, books: day, expired: names}
alter table public.pos_offline_sales add column if not exists reviewed_by uuid;
alter table public.pos_offline_sales add column if not exists reviewed_at timestamptz;
alter table public.pos_offline_sales add column if not exists review_note text;
create index if not exists pos_offline_sales_review on public.pos_offline_sales(company_id) where review is not null and reviewed_at is null;
select public.zz_p374('pos_sale_offline', 'inv uuid; r jsonb; sd date;', 'inv uuid; r jsonb; sd date; rv jsonb := ''{}''; fr public.vat_returns; ex text;');
select public.zz_p374('pos_sale_offline', 'if c.books_closed_through is null or sd > c.books_closed_through then perform set_config(''waad.pos_date'', sd::text, true); end if;',
  'select * into fr from public.vat_returns where company_id = p_company and sd between period_from and period_to limit 1;   -- 0374
  if fr.id is not null then rv := jsonb_build_object(''vat'', jsonb_build_object(''from'', fr.period_from, ''to'', fr.period_to));
  elsif sd <= c.books_closed_through then rv := jsonb_build_object(''books'', c.books_closed_through);
  else perform set_config(''waad.pos_date'', sd::text, true); end if;
  perform set_config(''waad.pos_off'', txid_current()::text, true);');
select public.zz_p374('pos_sale_offline', 'perform set_config(''waad.pos_date'', '''', true);', 'perform set_config(''waad.pos_date'', '''', true); perform set_config(''waad.pos_off'', '''', true);');
select public.zz_p374('pos_sale_offline', 'insert into public.pos_offline_sales(company_id, client_id, invoice_id, sold_at) values (p_company, p_client, (r->>''invoice'')::uuid, p_at);',
  'select string_agg(distinct i.name, ''، '') into ex from public.stock_batch_moves b join public.items i on i.id = b.item_id where b.source_id = (r->>''invoice'')::uuid and b.source = ''sale'' and b.qty < 0 and b.expiry < b.date;
  if ex is not null then rv := rv || jsonb_build_object(''expired'', ex); end if;
  insert into public.pos_offline_sales(company_id, client_id, invoice_id, sold_at, review) values (p_company, p_client, (r->>''invoice'')::uuid, p_at, nullif(rv, ''{}''));');

-- what waits for a look (or one invoice, looked at or not): finance sees the days, the stock manager the expired goods
create or replace function public.pos_offline_review(p_company uuid, p_invoice uuid default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v boolean := coalesce(public.fin_can(p_company, 'vat'), false); k boolean := coalesce(public.fin_can(p_company, 'stockadj'), false);
begin
  if not (v or k) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('client', o.client_id, 'invoice', s.id, 'no', s.no, 'sold', (o.sold_at at time zone 'Asia/Riyadh')::date, 'date', s.date, 'total', s.total, 'vat', s.vat, 'review', o.review,
      'by', coalesce((select e.full_name from public.members m join public.employees e on e.id = m.employee_id where m.company_id = p_company and m.user_id = o.synced_by), (select u.email from auth.users u where u.id = o.synced_by)),
      'late', case when o.review ? 'vat' then (select sum(y.vat) from public.pos_offline_sales z join public.sales_invoices y on y.id = z.invoice_id and y.status = 'posted' where z.company_id = p_company and z.review->'vat' = o.review->'vat') end,
      'done', o.reviewed_at, 'note', o.review_note, 'mine', (v or not (o.review ?| array['vat', 'books'])) and (k or not o.review ? 'expired')) order by o.sold_at, o.client_id)
    from public.pos_offline_sales o join public.sales_invoices s on s.id = o.invoice_id
   where o.company_id = p_company and o.review is not null and case when p_invoice is null then o.reviewed_at is null else s.id = p_invoice end
     and ((v and o.review ?| array['vat', 'books']) or (k and o.review ? 'expired'))
     and (p_company in (select public.unscoped_cos()) or public.branch_ok(p_company, s.branch_id))), '[]');
end $$;
create or replace function public.pos_offline_done(p_company uuid, p_client text, p_note text default null) returns void language plpgsql security definer set search_path = public as $$
declare o public.pos_offline_sales; br uuid;
begin
  if not (coalesce(public.fin_can(p_company, 'vat'), false) or coalesce(public.fin_can(p_company, 'stockadj'), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into o from public.pos_offline_sales where company_id = p_company and client_id = p_client and review is not null for update;
  if not found then raise exception 'البيع غير موجود'; end if;
  select s.branch_id into br from public.sales_invoices s where s.id = o.invoice_id;
  if not (p_company in (select public.unscoped_cos()) or coalesce(public.branch_ok(p_company, br), false)) then raise exception 'الفرع خارج فروعك' using errcode = '42501'; end if;
  if (o.review ?| array['vat', 'books'] and not coalesce(public.fin_can(p_company, 'vat'), false)) or (o.review ? 'expired' and not coalesce(public.fin_can(p_company, 'stockadj'), false)) then
    raise exception 'يراجعه من يملك صلاحية سببه: الضريبة للمالية، والمنتهي لمن يملك تسوية المخزون' using errcode = '42501'; end if;
  if o.reviewed_at is not null then raise exception 'روجع هذا البيع من قبل'; end if;
  if o.synced_by = (select auth.uid()) and not coalesce(public.has_role(p_company, array['owner', 'admin', 'finance']), false) then raise exception 'يراجع البيع شخص غير من باعه'; end if;
  update public.pos_offline_sales set reviewed_by = (select auth.uid()), reviewed_at = now(), review_note = left(nullif(btrim(coalesce(p_note, '')), ''), 300) where company_id = p_company and client_id = p_client;
end $$;
revoke all on function public.pos_offline_review(uuid, uuid), public.pos_offline_done(uuid, text, text) from public, anon, authenticated;
grant execute on function public.pos_offline_review(uuid, uuid), public.pos_offline_done(uuid, text, text) to authenticated;

/* ================= 6. the representative follows the sale (F9) ================= */
select public.zz_p374('sales_rep_guard', 'if tg_op = ''INSERT'' and new.sales_rep_id is null and tg_table_name <> ''parties'' then', 'if tg_op = ''INSERT'' and new.sales_rep_id is null and tg_table_name = ''sales_orders'' then   -- 0374: whoever converts the quote
    if new.quote_id is not null then select q.sales_rep_id into new.sales_rep_id from public.sales_orders q where q.id = new.quote_id and q.company_id = new.company_id; end if;
  end if;
  if tg_op = ''INSERT'' and new.sales_rep_id is null and tg_table_name <> ''parties'' then');
-- the sale of a fixed asset is no representative's sale: no commission on it, whoever looks after the buyer
select public.zz_p374('sales_rep_guard', 'if new.sales_rep_id is not null and not exists(', 'if tg_table_name = ''sales_invoices'' then
    if new.asset_id is not null then new.sales_rep_id := null; end if;   -- 0374
  end if;
  if new.sales_rep_id is not null and not exists(');
select public.zz_p374('commission_calc', 'y.date between f and t and i.sales_rep_id = e.emp and', 'y.date between f and t and i.sales_rep_id = e.emp and i.asset_id is null and');
create or replace function public.si_rep_follow() returns trigger language plpgsql security definer set search_path = public as $$
declare r uuid;
begin
  if new.order_id is not null and new.order_id is distinct from old.order_id then select o.sales_rep_id into r from public.sales_orders o where o.id = new.order_id and o.company_id = new.company_id;
  elsif new.ref_id is not null and new.ref_id is distinct from old.ref_id then select o.sales_rep_id into r from public.sales_invoices o where o.id = new.ref_id and o.company_id = new.company_id;
    if exists(select 1 from public.sales_invoices o where o.id = new.ref_id and o.asset_id is not null) then new.sales_rep_id := null; return new; end if; end if;
  new.sales_rep_id := coalesce(r, new.sales_rep_id);
  return new;
end $$;
revoke all on function public.si_rep_follow() from public, anon, authenticated;
drop trigger if exists si_rep_follow on public.sales_invoices;
create trigger si_rep_follow before update of order_id, ref_id on public.sales_invoices for each row execute function public.si_rep_follow();
-- what was lost before: an order without a representative takes its quote's, an invoice its order's; nobody who has one is changed
do $$ begin
  perform set_config('waad.rep_fill', '1', true);
  update public.sales_orders o set sales_rep_id = q.sales_rep_id from public.sales_orders q where q.id = o.quote_id and o.sales_rep_id is null and q.sales_rep_id is not null;
  update public.sales_invoices i set sales_rep_id = o.sales_rep_id from public.sales_orders o where o.id = i.order_id and i.sales_rep_id is null and o.sales_rep_id is not null;
end $$;

/* ================= 7. goods go back to the supplier from where they are (F10) ================= */
-- the bill of an order stands in the warehouse that received; a return leaves the named warehouse, else the one that received this line and still holds it
create or replace function public.cn_out_wh(p_doc jsonb, p_src bigint, p_item uuid, p_qty numeric) returns uuid language plpgsql security definer set search_path = public as $$
declare w uuid := nullif(p_doc->>'warehouse', '')::uuid; b public.purchase_bills; r record; first_ uuid;
begin
  select pb.* into b from public.purchase_bill_lines l join public.purchase_bills pb on pb.id = l.bill_id where l.id = p_src;
  if w is not null then
    if not exists(select 1 from public.warehouses x where x.id = w and x.company_id = b.company_id) or not public.wh_ok(w) then raise exception 'المستودع غير موجود أو موقوف'; end if;
    return w; end if;
  for r in select z.w from (select g.warehouse_id w, max(g.created_at) t from public.goods_receipt_lines gl join public.goods_receipts g on g.id = gl.receipt_id
                              where g.status = 'posted' and gl.order_line = (select l.order_line from public.purchase_bill_lines l where l.id = p_src) group by 1
                            union all select b.warehouse_id, '-infinity') z where z.w is not null order by z.t desc loop
    first_ := coalesce(first_, r.w);
    if public.wh_free(p_item, r.w) >= p_qty then return r.w; end if;
  end loop;
  return first_;
end $$;
revoke all on function public.cn_out_wh(jsonb, bigint, uuid, numeric) from public, anon, authenticated;
select public.zz_p374('post_credit_note', 'insert into public.stock_moves(company_id, item_id, date, qty, value, source, source_id, note) values (p_company, it.id, d, -q, -amt, ''return'', nid, rsn);',
  'insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note) values (p_company, it.id, public.cn_out_wh(p_doc, (x->>''src'')::bigint, it.id, q), d, -q, -amt, ''return'', nid, rsn);');
select public.zz_p374('rts_ship', '''reason'', ''مرتجع للمورد '' || r.no', '''warehouse'', r.warehouse_id, ''reason'', ''مرتجع للمورد '' || r.no');
select public.zz_p374('po_bill', 'insert into public.purchase_bills(company_id, no, supplier_ref, date, due_date, party_id, subtotal, vat, total, note, order_id, cost_center_id)
  values (', 'perform set_config(''waad.wh'', '''', true);   -- 0374: not a warehouse left by another call
  insert into public.purchase_bills(company_id, warehouse_id, no, supplier_ref, date, due_date, party_id, subtotal, vat, total, note, order_id, cost_center_id)
  values (');
select public.zz_p374('po_bill', 'values (o.company_id, no, ref, d,', 'values (o.company_id, coalesce((select g.warehouse_id from public.goods_receipts g where g.order_id = o.id and g.status = ''posted'' order by g.created_at desc limit 1), o.warehouse_id), no, ref, d,');
-- a currency order billed: the riyals of the lines add up to round(total x rate) (F20, the rule of 0368)
select public.zz_p374('po_bill', 'ol.billed / ol.qty, 2); expd := round(fxa * rt, 2); end if;', 'ol.billed / ol.qty, 2); expd := round((fxt + fxa) * rt, 2) - round(fxt * rt, 2); end if;');
select public.zz_p374('po_bill', 'fxa := round(amt, 2); amt := round(fxa * rt, 2);', 'fxa := round(amt, 2); amt := round((fxt + fxa) * rt, 2) - round(fxt * rt, 2);');

/* ================= 8. an advance paid counts in the credit limit (F11) ================= */
-- the paid part of advance invoices that no invoice has used yet: it is the customer's money (2175), so his exposure is less by it
create or replace function public.party_advance(p_party uuid) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sum(greatest(least(coalesce((select sum(public.pay_signed(y.direction, y.invoice_id, y.bill_id, y.amount)) from public.payments y where y.invoice_id = i.id), 0), i.total - x.cn) - x.used, 0)), 0)
    from public.sales_invoices i cross join lateral (select coalesce((select sum(a.amount) from public.prepay_applications a where a.prepay_id = i.id), 0) used, coalesce((select sum(n.total) from public.credit_notes n where n.doc_id = i.id), 0) cn) x
   where i.party_id = p_party and i.status = 'posted' and i.doc_type = 'prepay' $$;
revoke all on function public.party_advance(uuid) from public, anon, authenticated;
select public.zz_p374('credit_limit_guard', 'bal := public.party_balance(new.party_id);', 'bal := public.party_balance(new.party_id) - public.party_advance(new.party_id);');
select public.zz_p374('credit_gate', 'bal := public.party_balance(p_party);', 'bal := public.party_balance(p_party) - public.party_advance(p_party);');
select public.zz_p374('credit_status', 'bal := public.party_balance(p.id);', 'bal := public.party_balance(p.id) - public.party_advance(p.id);');
select public.zz_p374('credit_eff_limit', 'public.party_balance(x.id) + public.party_open_orders(x.id)', 'public.party_balance(x.id) - public.party_advance(x.id) + public.party_open_orders(x.id)');
select public.zz_p374('party_credit', 'round(public.party_balance(p.id), 2)', 'round(public.party_balance(p.id) - public.party_advance(p.id), 2)');

/* ================= 9. the first year's statement of changes in equity (F12) ================= */
-- the opening entry is the balance brought in, not a transaction of the year with the owners, nor other comprehensive income
select public.zz_p374('fin_statements', 'filter (where e.date < p_from)', 'filter (where e.date < p_from or (x.stmt = ''bs'' and e.date <= p_to and public.je_is_opening(e.source, e.reverses)))');
select public.zz_p374('fin_statements', 'filter (where e.date < v_cf)', 'filter (where e.date < v_cf or (x.stmt = ''bs'' and e.date <= v_ct and public.je_is_opening(e.source, e.reverses)))');
select public.zz_p374('fin_statements', 'between p_from and p_to and e.source <> ''closing'')', 'between p_from and p_to and e.source <> ''closing'' and not (x.stmt = ''bs'' and public.je_is_opening(e.source, e.reverses)))');
select public.zz_p374('fin_statements', 'between v_cf and v_ct and e.source <> ''closing'')', 'between v_cf and v_ct and e.source <> ''closing'' and not (x.stmt = ''bs'' and public.je_is_opening(e.source, e.reverses)))');

/* ================= 10. VAT on the sale of a fixed asset (F13) ================= */
-- the sale of a business asset is a taxable supply with a tax invoice (Capital Assets guide 4.3), whatever was paid when it was bought. Not a restricted
-- vehicle whose VAT was never deducted (VAT IR 50(3)); real estate is exempt (VAT IR 30); sold and shipped abroad it is an export (VAT IR 32). The answer is
-- a fact only the company knows, so a registered company must give it. The invoice goes through 4200, which the disposal clears: the gain or loss is unchanged
create or replace function public.asset_sell(p_id uuid, p_date date, p_pct numeric, p jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
declare a public.fixed_assets; k text := coalesce(p->>'vat', ''); amt numeric := round((p->>'amount')::numeric, 2); reg boolean; itm uuid; iid uuid; res jsonb; acc text := nullif(p->>'account', ''); br uuid; pay uuid; pid uuid := nullif(p->>'party', '')::uuid;
begin
  a := public.asset_guard(p_id, p_date);
  if not coalesce(public.branch_ok(a.company_id, public.asset_branch(a.id)), false) then raise exception 'الفرع خارج فروعك' using errcode = '42501'; end if;
  select nullif(btrim(coalesce(vat_no, '')), '') is not null into reg from public.companies where id = a.company_id;
  if coalesce(amt, 0) <= 0 then raise exception 'أدخل مبلغ البيع'; end if;
  if not reg then k := 'none'; elsif k not in ('std', 'restricted', 'estate', 'export') then raise exception 'حدّد هل بيع هذا الأصل خاضع لضريبة القيمة المضافة'; end if;
  if k in ('none', 'restricted') then
    if k = 'restricted' and length(btrim(coalesce(p->>'reason', ''))) < 5 then raise exception 'اكتب ما يثبت أن السيارة متاحة للاستخدام الشخصي ولم تُخصم ضريبة شرائها'; end if;
    perform set_config('waad.asset_vat', txid_current()::text, true);
    res := public.asset_dispose_part(p_id, p_date, p_pct, amt, acc); perform set_config('waad.asset_vat', '', true);
    if k = 'restricted' then
      insert into public.audit_log(company_id, actor, action, entity, entity_id, data) values (a.company_id, (select auth.uid()), 'asset_sale_no_vat', 'fixed_assets', a.id::text, jsonb_build_object('amount', amt, 'reason', left(btrim(p->>'reason'), 300))); end if;
    return res;
  end if;
  perform public.require_fin(a.company_id, 'sales');
  if not exists(select 1 from public.parties where id = pid and company_id = a.company_id and kind = 'customer') then raise exception 'اختر المشتري من العملاء: للبيع فاتورة باسمه'; end if;
  if acc is not null and not public.is_cash_acc(a.company_id, acc) then raise exception 'اختر الصندوق أو البنك المستلم'; end if;
  insert into public.items(company_id, code, name, name_en, type, unit, vat_rate) values (a.company_id, 'ASSET-SALE', 'بيع أصل ثابت', 'Sale of a fixed asset', 'service', 'أصل', 15) on conflict (company_id, code) do nothing;
  select id into itm from public.items where company_id = a.company_id and code = 'ASSET-SALE';
  br := public.asset_branch(a.id);
  perform set_config('waad.asset_sale', txid_current()::text, true); perform set_config('waad.doc_branch', txid_current()::text || ':' || coalesce(br::text, ''), true);
  iid := public.post_sales_invoice_wh(a.company_id, jsonb_build_object('party', pid, 'date', p_date, 'asset', a.id, 'export_to', case when k = 'export' then coalesce(nullif(p->>'export_to', ''), public.export_country(pid)) end,
    'note', left('بيع أصل ثابت: ' || a.code || ' ' || a.name || case when coalesce(p_pct, 100) < 100 then ' (' || p_pct || '%)' else '' end, 500),
    'lines', jsonb_build_array(jsonb_build_object('item', itm, 'qty', 1, 'price', amt, 'vat', case k when 'std' then 15 else 0 end, 'vx', case k when 'estate' then 'VATEX-SA-30' when 'export' then 'VATEX-SA-32' end))));
  if k = 'export' and coalesce(nullif(p->>'export_to', ''), public.export_country(pid)) is null then raise exception 'حدّد البلد الذي يُشحن إليه الأصل'; end if;
  perform set_config('waad.asset_sale', '', true); perform set_config('waad.doc_branch', '', true);
  perform set_config('waad.asset_vat', txid_current()::text, true);
  res := public.asset_dispose_part(p_id, p_date, p_pct, amt, '4200');
  perform set_config('waad.asset_vat', '', true);
  if acc is not null then
    pay := public.record_payment(a.company_id, jsonb_build_object('direction', 'in', 'party', pid, 'invoice', iid, 'amount', (select total from public.sales_invoices where id = iid), 'date', p_date, 'account', acc, 'note', 'ثمن أصل ' || a.code)); end if;
  return res || jsonb_build_object('invoice', iid, 'invoice_no', (select no from public.sales_invoices where id = iid), 'vat', (select vat from public.sales_invoices where id = iid), 'payment', pay);
end $$;
revoke all on function public.asset_sell(uuid, date, numeric, jsonb) from public, anon, authenticated;
grant execute on function public.asset_sell(uuid, date, numeric, jsonb) to authenticated;
select public.zz_p374('asset_dispose_part', 'if amt > 0 and not public.is_cash_acc(a.company_id, p_account) then', 'if amt > 0 and coalesce(current_setting(''waad.asset_vat'', true), '''') <> txid_current()::text and exists(select 1 from public.companies c where c.id = a.company_id and nullif(btrim(coalesce(c.vat_no, '''')), '''') is not null) then
    raise exception ''حدّد هل بيع هذا الأصل خاضع لضريبة القيمة المضافة: حدّث الصفحة ثم سجّل البيع''; end if;   -- 0374
  if amt > 0 and p_account is distinct from ''4200'' and not public.is_cash_acc(a.company_id, p_account) then');
-- a note on such an invoice changes the result of the sale, not the income from services
create or replace function public.asset_sale_note() returns trigger language plpgsql security definer set search_path = public as $$
declare s public.sales_invoices;
begin
  if new.kind = 'sales' and new.subtotal > 0 and old.subtotal = 0 then
    select * into s from public.sales_invoices where id = new.doc_id;
    if s.asset_id is not null then
      perform public.post_journal(new.company_id, new.date, 'إشعار على بيع أصل ' || new.no, 'asset', s.asset_id, jsonb_build_array(jsonb_build_object('a', '5900', 'd', new.subtotal, 'br', s.branch_id), jsonb_build_object('a', '4200', 'c', new.subtotal, 'br', s.branch_id))); end if;
  end if;
  return null;
end $$;
create or replace function public.asset_sale_void() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'void' and old.status <> 'void' and new.asset_id is not null then raise exception 'فاتورة بيع أصل خرج من السجل: صحّحها بإشعار دائن'; end if;
  return new;
end $$;
revoke all on function public.asset_sale_note(), public.asset_sale_void() from public, anon, authenticated;
drop trigger if exists asset_sale_note on public.credit_notes;
create trigger asset_sale_note after update of subtotal on public.credit_notes for each row execute function public.asset_sale_note();
drop trigger if exists asset_sale_void on public.sales_invoices;
create trigger asset_sale_void before update of status on public.sales_invoices for each row execute function public.asset_sale_void();

/* ================= 11. who ships does not write his shipment off (F14) ================= */
select public.zz_p374('transfer_settle', 'if t.status <> ''transit'' then raise exception ''التحويل ليس في الطريق''; end if;', 'if t.status <> ''transit'' then raise exception ''التحويل ليس في الطريق''; end if;
  if p_action = ''lost'' and t.shipped_by = (select auth.uid()) and not public.has_role(t.company_id, array[''owner'',''admin'',''finance'']) then raise exception ''يسجّل النقص شخص غير من شحن التحويل''; end if;   -- 0374');

/* ================= 12. bank matching (F15, F16, F17) ================= */
-- one bank line may stand for several entries (a transfer and its fee): the first is journal_line_id, the others here
alter table public.bank_lines add column if not exists jl_more bigint[];
create index if not exists bank_lines_jl_more on public.bank_lines using gin (jl_more) where jl_more is not null;
-- an entry that was cancelled, or its cancellation, is offered only when the bank shows both movements, and never before a live one
-- (inside the query and after the amount, and the lines inside split matches read once: asked of every entry of those days, 300 bank lines took 11 seconds)
select public.zz_p374('bank_suggest', 'begin
  perform public.require_fin(p_company, ''je'');', 'declare sp bigint[];   -- 0374: the book lines inside split matches
begin
  perform public.require_fin(p_company, ''je'');');
select public.zz_p374('bank_suggest', 'return query
  select b.id,', 'sp := array(select unnest(x.jl_more) from public.bank_lines x where x.company_id = p_company and x.jl_more is not null);
  return query
  select b.id,');
select public.zz_p374('bank_suggest', 'not exists(select 1 from public.bank_lines x where x.journal_line_id = l.id)', 'not exists(select 1 from public.bank_lines x where x.journal_line_id = l.id) and l.id <> all(sp)
                              and (not (e.reverses is not null or exists(select 1 from public.journal_entries r where r.reverses = e.id))
                                or exists(select 1 from public.bank_lines x where x.company_id = p_company and x.account_code = p_account and x.amount = -b.amount and x.day between b.day - 35 and b.day + 35))');
select public.zz_p374('bank_suggest', 'where y.entry_id = l.entry_id and y.account_code = p_account)))', 'where y.entry_id = l.entry_id and y.account_code = p_account)
                                and not exists(select 1 from public.journal_lines y where y.entry_id = l.entry_id and y.account_code = p_account and y.id = any(sp))
                                and (not (e.reverses is not null or exists(select 1 from public.journal_entries r where r.reverses = e.id))
                                or exists(select 1 from public.bank_lines x where x.company_id = p_company and x.account_code = p_account and x.amount = -b.amount and x.day between b.day - 35 and b.day + 35))))');
select public.zz_p374('bank_suggest', 'order by abs(e.date - b.day), l.id limit 1', 'order by (e.reverses is not null or exists(select 1 from public.journal_entries r where r.reverses = e.id)), abs(e.date - b.day), l.id limit 1');
-- one book line, one bank line: also the lines inside a split match. An entry matched by its sum holds all its lines of the account
select public.zz_p374('bank_match', 'n int := 0;', 'n int := 0; ids bigint[];');
select public.zz_p374('bank_match', 'for r in select * from jsonb_array_elements(p_lines) loop', 'perform pg_advisory_xact_lock(z.k) from (select distinct hashtext(''bankm:'' || x.company_id::text) k from public.bank_lines x
     where x.id in (select (q->>''line'')::uuid from jsonb_array_elements(p_lines) q) and public.fin_can(x.company_id, ''je'') order by 1) z;   -- 0374
  for r in select * from jsonb_array_elements(p_lines) loop');
select public.zz_p374('bank_match', 'update public.bank_lines set status = ''matched'', journal_line_id = l.id where id = b.id;', 'ids := case when round(l.debit - l.credit, 2) = b.amount then array[l.id] else array(select y.id from public.journal_lines y where y.entry_id = l.entry_id and y.account_code = l.account_code order by y.id <> l.id, y.id) end;
    if exists(select 1 from public.bank_lines x where x.company_id = b.company_id and (x.journal_line_id = any(ids) or x.jl_more && ids)) then raise exception ''أحد القيود ليس لهذا الحساب أو طوبق من قبل''; end if;
    update public.bank_lines set status = ''matched'', journal_line_id = l.id, jl_more = nullif(ids[2:], ''{}'') where id = b.id;');
-- a split match that is undone takes back the fee it booked, once: undone by hand, or because one of its entries or vouchers was cancelled
create or replace function public.bank_fee_undo(p_company uuid, p_line uuid, p_entries uuid[], p_date date) returns int language plpgsql security definer set search_path = public as $$
declare f record; k date; n int := 0; js bigint[] := array(select l.id from public.journal_lines l where l.entry_id = any(p_entries));
begin
  for f in select e.id, e.no, e.memo, e.date from public.bank_lines b join public.journal_entries e on e.source_id = b.id and e.source = 'bank' and e.company_id = b.company_id and e.reverses is null
            where b.company_id = p_company and b.status = 'matched' and (b.id = p_line or b.journal_line_id = any(js) or b.jl_more && js)
              and exists(select 1 from public.journal_lines l where l.entry_id = e.id and (l.id = b.journal_line_id or l.id = any(b.jl_more)))
              and not (e.id = any(coalesce(p_entries, '{}'))) and not exists(select 1 from public.journal_entries r where r.reverses = e.id) loop
    -- a reversal has no module of its own: the bank's lock holds for it as in reverse_journal
    select max(l.through) into k from public.module_locks l where l.company_id = p_company and l.module = any(public.je_module('bank')) and greatest(p_date, f.date) <= l.through;
    if k is not null then raise exception 'وحدة البنك مقفلة حتى %: لا يُعكس قيد الفرق % قبل فتحها أو بتاريخ بعدها', k, f.no using errcode = '22023'; end if;
    perform public.post_journal(p_company, greatest(p_date, f.date), 'عكس ' || f.no || ' — ' || f.memo, 'reversal', null,
      (select jsonb_agg(jsonb_build_object('a', l.account_code, 'd', l.credit, 'c', l.debit, 'cc', l.cost_center_id, 'br', l.branch_id) order by l.id) from public.journal_lines l where l.entry_id = f.id), f.id);
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public.bank_fee_undo(uuid, uuid, uuid[], date) from public, anon, authenticated;
select public.zz_p374('bank_unmatch', 'select * into b from public.bank_lines where id = p_line;', 'select * into b from public.bank_lines where id = p_line for update;');
select public.zz_p374('bank_unmatch', 'update public.bank_lines set status = ''open'', journal_line_id = null where id = p_line;', 'if exists(select 1 from public.bank_cleared bc join public.bank_recons rc on rc.id = bc.recon_id where rc.status = ''done'' and bc.line_id = any(array_append(b.jl_more, b.journal_line_id))) then   -- 0374: the bank''s balance was agreed with it
    raise exception ''هذه الحركة داخل تسوية بنكية مكتملة. إن كان القيد نفسه خطأ فاعكسه من القيود اليومية، ويظهر القيد وعكسه في التسوية التالية.''; end if;
  if exists(select 1 from public.journal_entries e join public.journal_lines l on l.entry_id = e.id where e.source = ''bank'' and e.source_id = b.id and l.id = any(array_append(b.jl_more, b.journal_line_id))) then   -- 0374: its fee goes back too
    perform public.require_fin(b.company_id, ''jepost'');
    perform public.bank_fee_undo(b.company_id, b.id, null, case when b.day <= (select x.books_closed_through from public.companies x where x.id = b.company_id)
      or exists(select 1 from public.module_locks k where k.company_id = b.company_id and k.module = any(public.je_module(''bank'')) and b.day <= k.through) then public.riyadh_today() else b.day end);
  end if;
  update public.bank_lines set status = ''open'', journal_line_id = null, jl_more = null where id = p_line;');
select public.zz_p374('payment_void', 'status = ''open'', journal_line_id = null
     where company_id = x.company_id and journal_line_id in (select l.id from public.journal_lines l where l.entry_id = any(j));',
  'status = ''open'', journal_line_id = null, jl_more = null
     where company_id = x.company_id and (journal_line_id in (select l.id from public.journal_lines l where l.entry_id = any(j)) or jl_more && array(select l.id from public.journal_lines l where l.entry_id = any(j)));');
select public.zz_p374('reverse_journal', 'status = ''open'', journal_line_id = null where company_id = j.company_id and journal_line_id in (select l.id from public.journal_lines l where l.entry_id = p_entry);',
  'status = ''open'', journal_line_id = null, jl_more = null where company_id = j.company_id and (journal_line_id in (select l.id from public.journal_lines l where l.entry_id = p_entry) or jl_more && array(select l.id from public.journal_lines l where l.entry_id = p_entry));');
select public.zz_p374('reverse_journal', 'update public.bank_lines set status = ''open''', 'perform public.bank_fee_undo(j.company_id, null, array[p_entry], p_date);
  update public.bank_lines set status = ''open''');
select public.zz_p374('payment_void', 'update public.bank_lines set status = ''open''', 'perform public.bank_fee_undo(x.company_id, null, j, p_date);
    update public.bank_lines set status = ''open''');
select public.zz_p374('jl_replace', 'where b.journal_line_id = l.id)', 'where b.journal_line_id = l.id or b.jl_more @> array[l.id])');

-- book lines of the account not matched yet, for choosing by hand
create or replace function public.bank_open_book(p_line uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare b public.bank_lines;
begin
  select * into b from public.bank_lines where id = p_line;
  if not found then raise exception 'الحركة غير موجودة'; end if;
  perform public.require_fin(b.company_id, 'je'); perform public.need_all_branches(b.company_id);
  return coalesce((select jsonb_agg(z order by abs((z->>'date')::date - b.day), z->>'no') from (
    select jsonb_build_object('jl', l.id, 'no', e.no, 'date', e.date, 'memo', e.memo, 'amount', l.debit - l.credit) z from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
     where l.company_id = b.company_id and l.account_code = b.account_code and e.date between b.day - 30 and b.day + 30 and e.source <> 'opening'
       and e.reverses is null and not exists(select 1 from public.journal_entries r where r.reverses = e.id)
       and not exists(select 1 from public.bank_lines x where x.company_id = b.company_id and (x.journal_line_id = l.id or x.jl_more @> array[l.id]))
     order by abs(e.date - b.day), e.no limit 200) q), '[]');
end $$;
create or replace function public.bank_match_many(p_line uuid, p_jls bigint[], p_rest text, p_memo text) returns numeric language plpgsql security definer set search_path = public as $$
declare b public.bank_lines; ids bigint[] := array(select distinct unnest(coalesce(p_jls, '{}')) order by 1); s numeric; n int; d numeric; jid uuid; lid bigint;
begin
  select * into b from public.bank_lines where id = p_line;
  if not found then raise exception 'الحركة غير موجودة'; end if;
  perform public.require_fin(b.company_id, 'je'); perform public.need_all_branches(b.company_id);
  perform pg_advisory_xact_lock(hashtext('bankm:' || b.company_id::text));   -- before the row, as bank_match does
  select * into b from public.bank_lines where id = p_line for update;
  if b.status <> 'open' then raise exception 'الحركة مطابقة مسبقا'; end if;
  if cardinality(ids) = 0 then raise exception 'اختر قيدا واحدا على الأقل'; end if;
  select count(*), coalesce(sum(l.debit - l.credit), 0) into n, s from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
   where l.id = any(ids) and l.company_id = b.company_id and l.account_code = b.account_code and e.reverses is null and not exists(select 1 from public.journal_entries r where r.reverses = e.id)
     and not exists(select 1 from public.bank_lines x where x.company_id = b.company_id and (x.journal_line_id = l.id or x.jl_more @> array[l.id]));
  if n <> cardinality(ids) then raise exception 'أحد القيود ليس لهذا الحساب أو طوبق من قبل'; end if;
  d := round(b.amount - s, 2);
  if d <> 0 then   -- the bank's fee or a small difference, booked to an income or expense account
    if nullif(p_rest, '') is null then raise exception 'مجموع القيود يختلف عن حركة البنك بمقدار %: اختر حسابا للفرق', d; end if;
    perform public.require_fin(b.company_id, 'jepost');
    if not exists(select 1 from public.accounts where company_id = b.company_id and code = p_rest and not is_header and type in ('exp', 'rev')) then raise exception 'حساب الفرق مصروف أو إيراد (مثل عمولة البنك)'; end if;
    jid := public.post_journal(b.company_id, b.day, coalesce(nullif(btrim(p_memo), ''), 'فرق مطابقة البنك: ' || coalesce(b.description, b.ref, '')), 'bank', b.id,
      case when d < 0 then jsonb_build_array(jsonb_build_object('a', p_rest, 'd', -d), jsonb_build_object('a', b.account_code, 'c', -d)) else jsonb_build_array(jsonb_build_object('a', b.account_code, 'd', d), jsonb_build_object('a', p_rest, 'c', d)) end);
    select id into lid from public.journal_lines where entry_id = jid and account_code = b.account_code limit 1; ids := ids || lid;
  end if;
  update public.bank_lines set status = 'matched', journal_line_id = ids[1], jl_more = nullif(ids[2:], '{}') where id = b.id;
  return d;
end $$;
revoke all on function public.bank_open_book(uuid), public.bank_match_many(uuid, bigint[], text, text) from public, anon, authenticated;
grant execute on function public.bank_open_book(uuid), public.bank_match_many(uuid, bigint[], text, text) to authenticated;

-- customers and suppliers are not a quick entry's other side: nobody would know whose money it was
select public.zz_p374('bank_quick_post', 'jid := public.post_journal(', 'if p_account in (''1200'', ''2100'') then raise exception ''حساب العملاء والموردين لا يقبل قيدا سريعا: سجّل سند قبض أو صرف باسم الطرف ثم طابقه بالحركة''; end if;   -- 0374
  jid := public.post_journal(');
select public.zz_p374('bank_rule_save', 'and not control and not no_manual', 'and not control and not no_manual and code not in (''1200'', ''2100'')');
select public.zz_p374('bank_rules_apply', 'where k.company_id = p_company and k.active', 'where k.company_id = p_company and k.active and k.target_account not in (''1200'', ''2100'')');
-- protected from the first day; a company at work is protected where nothing was ever typed on them by hand, the others keep the button (0286)
create or replace function public.accounts_control_seed() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.code in ('1200', '2100') and not new.is_header then new.control := true; end if;
  return new;
end $$;
revoke all on function public.accounts_control_seed() from public, anon, authenticated;
drop trigger if exists accounts_control_seed on public.accounts;
create trigger accounts_control_seed before insert on public.accounts for each row execute function public.accounts_control_seed();
update public.accounts a set control = true where a.code in ('1200', '2100') and not a.is_header and not a.control
   and not exists(select 1 from public.journal_lines l join public.journal_entries e on e.id = l.entry_id where l.company_id = a.company_id and l.account_code = a.code and e.source in ('manual', 'bank'));

/* ================= 13. the down payment of a project is no sale (F18) ================= */
-- one mark for every tax invoice that is no revenue: advances (0283), the down payment of a claim (held in 2170), the sale of an asset. A claim that
-- recovers a part of the down payment is a sale of the whole work: its invoice plus what was recovered, as the ledger has it
create or replace function public.si_no_rev() returns trigger language plpgsql set search_path = public as $$
begin
  if new.doc_type = 'prepay' then new.no_rev := true; end if;
  return new;
end $$;
drop trigger if exists si_no_rev on public.sales_invoices;
create trigger si_no_rev before insert or update of doc_type on public.sales_invoices for each row execute function public.si_no_rev();
create or replace function public.claim_rev_mark() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.invoice_id is not null and new.status = 'approved' and new.invoice_id is distinct from old.invoice_id then
    update public.sales_invoices s set no_rev = (new.kind = 'advance'), adv_net = case when new.kind = 'advance' then 0 else new.advance_recovery end,
      adv_vat = case when new.kind = 'advance' or s.subtotal = 0 then 0 else round(new.advance_recovery * s.vat / s.subtotal, 2) end where s.id = new.invoice_id; end if;
  return null;
end $$;
revoke all on function public.si_no_rev(), public.claim_rev_mark() from public, anon, authenticated;
drop trigger if exists claim_rev_mark on public.project_claims;
create trigger claim_rev_mark after update on public.project_claims for each row execute function public.claim_rev_mark();
update public.sales_invoices set no_rev = true where doc_type = 'prepay' and not no_rev;
update public.sales_invoices s set no_rev = (c.kind = 'advance'), adv_net = case when c.kind = 'advance' then 0 else c.advance_recovery end,
  adv_vat = case when c.kind = 'advance' or s.subtotal = 0 then 0 else round(c.advance_recovery * s.vat / s.subtotal, 2) end from public.project_claims c where c.invoice_id = s.id and c.status = 'approved';

do $$ declare f record; d text; e text; o text[]; n int := 0; i int; k int; begin
  for f in select p.oid, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.prosrc ~ 'doc_type <> ''prepay''' loop
    d := pg_get_functiondef(f.oid); o := string_to_array(d, E'\n');
    for i in 1 .. array_length(o, 1) loop
      continue when o[i] !~ 'doc_type <> ''prepay''';
      o[i] := regexp_replace(o[i], '(\w+\.)?doc_type <> ''prepay''', 'not \1no_rev', 'g');
      -- the sums of this statement: on its own line and, when it began above, on the lines before it
      for k in 0 .. 3 loop
        exit when i - k < 1 or o[i - k] ~ 'purchase_(bills|orders)' or (k > 0 and o[i - k] ~ ';\s*$');
        if k > 0 or o[i] ~ 'sales_invoices' then
          o[i - k] := regexp_replace(o[i - k], 'sum\((\w+\.)?subtotal\)', 'sum(\1subtotal + \1adv_net)', 'g');
          o[i - k] := regexp_replace(o[i - k], 'sum\((\w+\.)?total\)', 'sum(\1total + \1adv_net + \1adv_vat)', 'g'); end if;
        exit when o[i - k] ~ 'sales_invoices' and o[i - k] ~ 'sum\(';
      end loop;
    end loop;
    e := array_to_string(o, E'\n'); if e <> d then execute e; n := n + 1; end if;
  end loop;
  if n = 0 and not exists(select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosrc ~ 'no_rev' and p.proname = 'home_month') then raise exception '0374: no function filters advances'; end if;
end $$;
select public.zz_p374('customer_360', 'sum(subtotal) from inv where not is_opening', 'sum(subtotal + adv_net) from inv where not is_opening');
select public.zz_p374('owner_report_d', 'where s.company_id = p_company and s.status = ''posted'' and s.date >= p_a and s.date < p_b group by e.full_name', 'where s.company_id = p_company and s.status = ''posted'' and not s.is_opening and not s.no_rev and s.date >= p_a and s.date < p_b group by e.full_name');
select public.zz_p374('cn_net', 'where a.id = p_doc and a.doc_type = ''prepay'') then 0 else p_amount end', 'where a.id = p_doc and a.no_rev) then 0 else round(p_amount * coalesce((select 1 + a.adv_net / nullif(a.subtotal, 0) from public.sales_invoices a where a.id = p_doc and a.adv_net > 0), 1), 2) end');
select public.zz_p374('cn_rev', 'where a.id = p_doc and a.doc_type = ''prepay'') then 0', 'where a.id = p_doc and a.no_rev) then 0');
select public.zz_p374('cn_rev', 'else p_amount - coalesce(', 'else round(p_amount * coalesce((select 1 + a.adv_net / nullif(a.subtotal, 0) from public.sales_invoices a where a.id = p_doc and a.adv_net > 0), 1), 2) - coalesce(');

/* ================= 14. smaller ones (F19, F23, F24, F25) ================= */
-- the margin left in unsold stock is the margin of the goods, without the services invoiced to the sister (F19)
select public.zz_p374('group_upi_margin', 'filter (where l.type = ''rev'')', 'filter (where l.code = ''4100'')');
-- the lines of a request for quotations in the order they were typed (F23): the id is random
alter table public.rfq_lines add column if not exists ord bigint generated by default as identity;
select public.zz_p374('rfq_portal_view', 'order by l.id)', 'order by l.ord)');
select public.zz_p374('rfq_award', 'order by l.id)', 'order by l.ord)');
select public.zz_p374('rfq_award_split', 'order by rl.id)', 'order by rl.ord)');
-- whoever may save a claim may write the contract's lines (F24); the project manager's way stays the change order (0125)
drop policy if exists project_boq_sales on public.project_boq;
create policy project_boq_sales on public.project_boq for all to authenticated using (company_id in (select public.perm_cos('sales'))) with check (company_id in (select public.perm_cos('sales')));
-- a repair waits for the customer's answer once an estimate went out, trader or consumer (the rule 0371 set for the invoice), and what he agreed to pay
-- is invoiced before the repair is closed, or the reason not to is written (F25)
select public.zz_p374('cs_rma_move', 'if p_status = ''replaced'' and r.replacement_ref is null', 'if p_status = ''in_repair'' and r.kind <> ''inspect'' and not r.in_warranty and exists(select 1 from public.cs_rma_quotes q where q.rma_id = r.id)
     and not exists(select 1 from public.cs_rma_quotes q where q.rma_id = r.id and (q.status = ''approved'' or (q.status = ''replaced'' and q.decided_at is not null))) then
    raise exception ''أُرسل للعميل تقدير ولم يوافق عليه بعد. يبدأ الإصلاح بعد موافقته''; end if;   -- 0374
  if p_status = ''closed'' and r.invoice_id is null and not r.in_warranty and r.status = ''returned'' and exists(select 1 from public.cs_rma_quotes q where q.rma_id = r.id and q.status = ''approved'' and q.amount > 0) and length(btrim(coalesce(p_note, ''''))) < 5 then
    raise exception ''وافق العميل على تكلفة ولم تصدر فاتورة: أصدرها أولا أو اكتب سبب الإغلاق دونها''; end if;
  if p_status = ''replaced'' and r.replacement_ref is null');

-- who may approve an exceptional price is the company's own setting: the refusal names those people, not a sales manager who may not (F22)
create or replace function public.price_approver_names(p_company uuid) returns text language sql stable security definer set search_path = public as $$
  select (select string_agg(case r when 'owner' then 'المالك' when 'admin' then 'مدير النظام' when 'finance' then 'المدير المالي' when 'manager' then 'المدير' else r end, ' أو ' order by o)
            from unnest(coalesce((select x.approvers from public.sales_price_rules x where x.company_id = p_company), array['owner', 'admin', 'finance'])) with ordinality u(r, o))
      || case when coalesce(cardinality((public.sales_cfg(p_company)).rep_managers), 0) > 0 then ' أو مدير المبيعات المسمى في إعدادات المبيعات' else '' end $$;
revoke all on function public.price_approver_names(uuid) from public, anon, authenticated;
select public.zz_p374('so_price_decide', 'raise exception ''يعتمد الخصم الاستثنائي المالك أو المدير أو المدير المالي أو مدير المبيعات'' using errcode = ''42501'';',
  'raise exception ''يعتمد الخصم الاستثنائي في منشأتك: %'', coalesce(public.price_approver_names(o.company_id), ''المالك'') using errcode = ''42501'';');

drop function public.zz_p374(text, text, text);
