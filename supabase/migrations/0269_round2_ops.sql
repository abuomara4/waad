-- 0269: review round 2 (2026-12-15), operations: projects and contracting, purchasing, RFQs, rentals, the online shop, stock by branch.

-- 1. Contract items (project_boq) were written straight through the API by every proj_can role (HR included), and after an approved
--    claim only deleting, cutting or repricing a claimed item was refused: raising a claimed quantity or adding a new item at any price
--    went into the next claim's tax invoice without a change order. Now a direct write needs the sales/finance permission, and once the
--    project has an approved progress claim (an advance payment certifies no items) the items change only through an approved change
--    order (co_apply runs as definer, so it is not "authenticated" here). Claims never certify more work than the contract value.
create or replace function public.project_boq_api_guard() returns trigger
language plpgsql set search_path = public as $$   -- invoker: current_user tells the API from definer functions
declare r public.project_boq := coalesce(new, old);
begin
  if current_user not in ('authenticated', 'anon') then return coalesce(new, old); end if;
  if not public.fin_can(r.company_id, 'sales') or (tg_op = 'UPDATE' and not public.fin_can(old.company_id, 'sales')) then
    raise exception 'بنود العقد وأسعارها للمبيعات والمالية' using errcode = '42501'; end if;
  if exists(select 1 from public.project_claims c where c.status = 'approved' and c.kind <> 'advance'
             and c.project_id in (r.project_id, case when tg_op = 'UPDATE' then old.project_id end)) then
    raise exception 'للمشروع مستخلص معتمد؛ تتغير بنود العقد بعده بأمر تغيير يوافق عليه العميل'; end if;
  return coalesce(new, old);
end $$;
drop trigger if exists project_boq_api_guard on public.project_boq;
create trigger project_boq_api_guard before insert or update or delete on public.project_boq for each row execute function public.project_boq_api_guard();
revoke all on function public.project_boq_api_guard() from public, anon, authenticated;

create or replace function public.project_claims_cap() returns trigger
language plpgsql security definer set search_path = public as $$
declare cv numeric;
begin
  if new.kind = 'advance' or new.status not in ('draft', 'approved') then return new; end if;
  if tg_op = 'UPDATE' and new.gross_to_date is not distinct from old.gross_to_date and new.status is not distinct from old.status then return new; end if;
  select contract_value into cv from public.projects where id = new.project_id;
  if coalesce(cv, 0) > 0 and coalesce(new.gross_to_date, 0) > cv + 0.004 then
    raise exception 'الأعمال المنفذة حتى تاريخه (%) تتجاوز قيمة العقد (%)؛ زِد قيمة العقد بأمر تغيير أولا', new.gross_to_date, cv; end if;
  return new;
end $$;
drop trigger if exists project_claims_cap on public.project_claims;
create trigger project_claims_cap before insert or update on public.project_claims for each row execute function public.project_claims_cap();
revoke all on function public.project_claims_cap() from public, anon, authenticated;

-- 2. An approver rewrote a pending purchase order someone else made (supplier, items, prices) and then approved it: only created_by was
--    refused. The order now records its last content editor (header through po_save / po_save_wh, items through po_fill_lines), and
--    purchase_decide refuses the creator and the last editor alike (the owner excepted, as before).
alter table public.purchase_orders add column if not exists updated_by uuid;
create or replace function public.po_editor_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or current_setting('waad.appr', true) = '1' then return new; end if;
  if (new.date, new.expected_date, new.party_id, new.request_id, new.note, new.terms, new.total, new.warehouse_id, new.cost_center_id, new.milestone_id, new.branch_id)
     is distinct from (old.date, old.expected_date, old.party_id, old.request_id, old.note, old.terms, old.total, old.warehouse_id, old.cost_center_id, old.milestone_id, old.branch_id) then
    new.updated_by := auth.uid(); end if;
  return new;
end $$;
drop trigger if exists po_editor on public.purchase_orders;
create trigger po_editor before update on public.purchase_orders for each row execute function public.po_editor_trg();
create or replace function public.po_lines_editor() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null then
    update public.purchase_orders set updated_by = auth.uid() where id = coalesce(new.order_id, old.order_id) and updated_by is distinct from auth.uid();
  end if;
  return null;
end $$;
drop trigger if exists po_lines_editor on public.purchase_order_lines;
create trigger po_lines_editor after insert or delete or update of item_id, account_code, qty, unit_price, vat_rate on public.purchase_order_lines
  for each row execute function public.po_lines_editor();
revoke all on function public.po_editor_trg(), public.po_lines_editor() from public, anon, authenticated;

create or replace function public.purchase_decide(p_kind text, p_id uuid, p_ok boolean, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare cid uuid; mk uuid; ed uuid; st text; br uuid;
begin
  if p_kind = 'po' then select company_id, created_by, updated_by, appr, branch_id into cid, mk, ed, st, br from public.purchase_orders where id = p_id for update;
  elsif p_kind = 'bill' then select company_id, created_by, appr, branch_id into cid, mk, st, br from public.purchase_bills where id = p_id for update;
  else raise exception 'نوع غير معروف'; end if;
  if cid is null or not public.has_role(cid, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not public.branch_ok(cid, br) then raise exception 'المستند غير موجود'; end if;
  if mk = auth.uid() and not public.has_role(cid, array['owner']) then raise exception 'لا تعتمد مستندا أنشأته بنفسك'; end if;
  if ed = auth.uid() and not public.has_role(cid, array['owner']) then raise exception 'لا تعتمد مستندا عدّلته بنفسك'; end if;
  if st is distinct from 'pending' then raise exception 'المستند ليس بانتظار الاعتماد'; end if;
  if not p_ok and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  perform set_config('waad.appr', '1', true);
  if p_kind = 'po' then update public.purchase_orders set appr = case when p_ok then 'approved' else 'rejected' end, appr_by = auth.uid(), appr_at = now(), appr_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id;
  else update public.purchase_bills set appr = case when p_ok then 'approved' else 'rejected' end, appr_by = auth.uid(), appr_at = now(), appr_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id; end if;
  perform set_config('waad.appr', '', true);
end $$;
revoke all on function public.purchase_decide(text, uuid, boolean, text) from public, anon;
grant execute on function public.purchase_decide(text, uuid, boolean, text) to authenticated;

-- 2b. Split orders (WAD-82, the optional window): the window was measured on the order date the user types, so orders dated 30 and 20
--     days back slipped through a 7-day window. It is now measured on when the orders were entered (created_at). Whether the window is
--     on by default, its length and counting by requester wait for the owner (pending decision 9).
create or replace function public.purchase_appr_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare lim numeric; po public.purchase_orders; sd int; others numeric := 0;
begin
  if tg_op = 'UPDATE' and current_setting('waad.appr', true) = '1' then return new; end if;   -- the decision itself
  if tg_table_name = 'purchase_orders' then
    select po_approve_above, po_split_days into lim, sd from public.companies where id = new.company_id;
    if lim is not null and new.total <= lim and sd is not null and new.status <> 'cancelled' then
      select coalesce(sum(o.total), 0) into others from public.purchase_orders o
       where o.company_id = new.company_id and o.party_id = new.party_id and o.id <> new.id and o.status <> 'cancelled' and o.appr is null
         and abs(extract(epoch from o.created_at - coalesce(new.created_at, now()))) < sd * 86400;
    end if;
  else
    select bill_approve_above into lim from public.companies where id = new.company_id;
    if coalesce(new.is_opening, false) then lim := null; end if;
    if new.order_id is not null then select * into po from public.purchase_orders where id = new.order_id;
      if po.appr = 'approved' and new.total <= po.total + 0.01 then lim := null; end if; end if;   -- billed within an approved order
  end if;
  if lim is null or new.total + others <= lim then new.appr := null; new.appr_by := null; new.appr_at := null;
  elsif tg_op = 'INSERT' or new.total > old.total or new.party_id is distinct from old.party_id or old.appr is null or old.appr = 'rejected' then
    new.appr := 'pending'; new.appr_by := null; new.appr_at := null;
  end if;
  return new;
end $$;
revoke all on function public.purchase_appr_trg() from public, anon, authenticated;

-- 3. Subcontractor claims: the approver rewrote the draft someone else prepared, then approved it. The draft now records its last editor
--    and sc_claim_approve refuses the preparer and the last editor alike (the owner excepted).
alter table public.subcontract_claims add column if not exists updated_by uuid;
create or replace function public.sc_claim_save(p_sub uuid, p_period_to date, p_work_to_date numeric, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.subcontracts; pv numeric; dr public.subcontract_claims; g numeric; nid uuid;
begin
  select * into s from public.subcontracts where id = p_sub for update;
  if not found then raise exception 'العقد غير موجود'; end if;
  perform public.require_proj_of(s.project_id);
  if s.status <> 'active' then raise exception 'العقد مغلق'; end if;
  if p_work_to_date is null or p_work_to_date < 0 then raise exception 'أدخل قيمة الأعمال المنجزة حتى تاريخه'; end if;
  if p_work_to_date > s.value then raise exception 'الأعمال المنجزة أكبر من قيمة العقد (%)', s.value; end if;
  select coalesce(max(work_to_date), 0) into pv from public.subcontract_claims where subcontract_id = p_sub and status = 'approved';
  if p_work_to_date <= pv then raise exception 'الأعمال حتى تاريخه يجب أن تزيد على آخر مستخلص معتمد (%)', pv; end if;
  g := round(p_work_to_date - pv, 2);
  select * into dr from public.subcontract_claims where subcontract_id = p_sub and status = 'draft' for update;
  if found then
    update public.subcontract_claims set period_to = p_period_to, work_to_date = round(p_work_to_date, 2), prev = pv, this_gross = g, retention = round(g * s.retention_pct / 100, 2),
      note = nullif(btrim(coalesce(p_note, '')), ''), updated_by = auth.uid()
     where id = dr.id returning id into nid;
  else
    insert into public.subcontract_claims(company_id, subcontract_id, seq, period_to, work_to_date, prev, this_gross, retention, note, updated_by)
    values (s.company_id, p_sub, coalesce((select max(seq) from public.subcontract_claims where subcontract_id = p_sub), 0) + 1, p_period_to, round(p_work_to_date, 2), pv, g,
            round(g * s.retention_pct / 100, 2), nullif(btrim(coalesce(p_note, '')), ''), auth.uid()) returning id into nid;
  end if;
  return nid;
end $$;

create or replace function public.sc_claim_approve(p_claim uuid, p_ref text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare cl public.subcontract_claims; s public.subcontracts; p public.projects; bid uuid;
begin
  select * into cl from public.subcontract_claims where id = p_claim for update;
  if not found then raise exception 'المستخلص غير موجود'; end if;
  select * into s from public.subcontracts where id = cl.subcontract_id;
  select * into p from public.projects where id = s.project_id;
  perform public.require_fin(cl.company_id, 'purch');
  if cl.status <> 'draft' then raise exception 'المستخلص معتمد'; end if;
  if cl.created_by = auth.uid() and not public.has_role(cl.company_id, array['owner']) then raise exception 'لا تعتمد مستخلصا أعددته بنفسك'; end if;
  if cl.updated_by = auth.uid() and not public.has_role(cl.company_id, array['owner']) then raise exception 'لا تعتمد مستخلصا عدّلته بنفسك'; end if;
  bid := public.post_purchase_bill_wh(cl.company_id, jsonb_build_object('party', s.party_id, 'ref', coalesce(nullif(btrim(coalesce(p_ref, '')), ''), s.no || '-' || cl.seq),
    'date', least(public.riyadh_today(), greatest(cl.period_to, public.riyadh_today() - 30)), 'cost_center', public.project_cc(p.id),
    'note', 'مستخلص مقاول باطن ' || s.no || ' رقم ' || cl.seq || ' — ' || p.name || case when cl.retention > 0 then ' (محتجز ضمان ' || cl.retention || ')' else '' end,
    'lines', jsonb_build_array(jsonb_build_object('account', '5400', 'qty', 1, 'price', cl.this_gross, 'vat', s.vat_rate, 'desc', left(s.scope, 150) || ' — ' || cl.seq))));
  update public.subcontract_claims set status = 'approved', bill_id = bid, approved_by = auth.uid(), approved_at = now() where id = p_claim;
  return bid;
end $$;

-- 4. RFQs: a purchasing user overwrote, without a trace, the quote a supplier sent through his RFQ link, and the award went to whoever then
--    looked cheapest. A quote now records where it came from (portal = the supplier's own link, manual = typed in by staff) and who typed
--    it; a portal quote is not changed by staff (the supplier sends a new one through his link), and quote headers are in the audit log.
alter table public.rfq_quotes add column if not exists company_id uuid references public.companies(id) on delete cascade;
alter table public.rfq_quotes add column if not exists source text not null default 'manual';
alter table public.rfq_quotes add column if not exists entered_by uuid;
update public.rfq_quotes q set company_id = r.company_id from public.rfqs r where r.id = q.rfq_id and q.company_id is null;
update public.rfq_quotes q set source = 'portal'
 where exists(select 1 from public.rfq_invites v where v.rfq_id = q.rfq_id and v.party_id = q.party_id and v.answered_at is not null);
alter table public.rfq_quotes alter column company_id set not null;
do $$ begin
  if not exists(select 1 from pg_constraint where conname = 'rfq_quotes_source_chk') then
    alter table public.rfq_quotes add constraint rfq_quotes_source_chk check (source in ('portal', 'manual')); end if;
end $$;
create index if not exists rfq_quotes_company_id_fk on public.rfq_quotes(company_id);
create or replace function public.rfq_quotes_co() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  select company_id into new.company_id from public.rfqs where id = new.rfq_id;
  return new;
end $$;
drop trigger if exists rfq_quotes_co on public.rfq_quotes;
create trigger rfq_quotes_co before insert or update of rfq_id on public.rfq_quotes for each row execute function public.rfq_quotes_co();
revoke all on function public.rfq_quotes_co() from public, anon, authenticated;
drop trigger if exists audit_rfq_quotes on public.rfq_quotes;
create trigger audit_rfq_quotes after insert or update or delete on public.rfq_quotes for each row execute function public.audit_trigger();

create or replace function public.rfq_quote_save(p_rfq uuid, p_doc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.rfqs; qid uuid; pid uuid := (p_doc->>'party')::uuid; l public.rfq_lines; pr jsonb; sub numeric := 0; v numeric := 0; a numeric; vr numeric;
begin
  select * into r from public.rfqs where id = p_rfq for update;
  if not found then raise exception 'الطلب غير موجود'; end if;
  perform public.require_fin(r.company_id, 'purch');
  if r.status <> 'open' then raise exception 'الطلب ليس مفتوحاً'; end if;
  if not exists(select 1 from public.parties where id = pid and company_id = r.company_id and kind = 'supplier' and active) then raise exception 'اختر المورد'; end if;
  if exists(select 1 from public.rfq_quotes where rfq_id = p_rfq and party_id = pid and source = 'portal') then
    raise exception 'هذا العرض أرسله المورد عبر رابطه فلا يُعدَّل؛ يرسل المورد عرضا جديدا من الرابط نفسه'; end if;
  insert into public.rfq_quotes(rfq_id, party_id, received_on, valid_until, delivery_days, terms, note, source, entered_by)
  values (p_rfq, pid, coalesce((p_doc->>'received_on')::date, current_date), nullif(p_doc->>'valid_until', '')::date, nullif(p_doc->>'delivery_days', '')::int,
          nullif(trim(p_doc->>'terms'), ''), nullif(trim(p_doc->>'note'), ''), 'manual', auth.uid())
  on conflict (rfq_id, party_id) do update set received_on = excluded.received_on, valid_until = excluded.valid_until, delivery_days = excluded.delivery_days,
    terms = excluded.terms, note = excluded.note, entered_by = excluded.entered_by
  returning id into qid;
  delete from public.rfq_quote_lines where quote_id = qid;
  for l in select * from public.rfq_lines where rfq_id = p_rfq loop
    select x into pr from jsonb_array_elements(coalesce(p_doc->'prices', '[]')) x where x->>'line' = l.id::text;
    if pr is null or nullif(pr->>'price', '') is null then raise exception 'أدخل سعر كل بند في عرض المورد'; end if;
    vr := coalesce((pr->>'vat')::numeric, 15);
    insert into public.rfq_quote_lines(quote_id, line_id, unit_price, vat_rate) values (qid, l.id, round((pr->>'price')::numeric, 2), vr);
    a := round(l.qty * round((pr->>'price')::numeric, 2), 2); sub := sub + a; v := v + round(a * vr / 100, 2);
  end loop;
  update public.rfq_quotes set subtotal = sub, vat = v, total = sub + v where id = qid;
  return qid;
end $$;

create or replace function public.rfq_portal_answer(p_token text, p_doc jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v public.rfq_invites; r public.rfqs; qid uuid; l public.rfq_lines; pr jsonb; sub numeric := 0; vt numeric := 0; a numeric; vr numeric; p numeric;
begin
  if p_token !~ '^[0-9a-f]{64}$' then raise exception 'الرابط غير صالح'; end if;
  select * into v from public.rfq_invites where token = p_token for update;
  if not found then raise exception 'الرابط غير صالح'; end if;
  select * into r from public.rfqs where id = v.rfq_id for update;
  if r.status <> 'open' or (r.reply_by is not null and r.reply_by < public.riyadh_today()) then raise exception 'انتهى موعد الرد على هذا الطلب'; end if;
  if nullif(p_doc->>'delivery_days', '') is not null and (p_doc->>'delivery_days')::int not between 0 and 365 then raise exception 'مدة التوريد بالأيام من 0 إلى 365'; end if;
  insert into public.rfq_quotes(rfq_id, party_id, received_on, valid_until, delivery_days, terms, note, source, entered_by)
  values (r.id, v.party_id, public.riyadh_today(), nullif(p_doc->>'valid_until', '')::date, nullif(p_doc->>'delivery_days', '')::int,
          left(nullif(btrim(p_doc->>'terms'), ''), 1000), left(nullif(btrim(p_doc->>'note'), ''), 1000), 'portal', null)
  on conflict (rfq_id, party_id) do update set received_on = excluded.received_on, valid_until = excluded.valid_until, delivery_days = excluded.delivery_days,
    terms = excluded.terms, note = excluded.note, source = 'portal', entered_by = null
  returning id into qid;
  delete from public.rfq_quote_lines where quote_id = qid;
  for l in select * from public.rfq_lines where rfq_id = r.id loop
    select x into pr from jsonb_array_elements(coalesce(p_doc->'prices', '[]')) x where x->>'line' = l.id::text;
    if pr is null or nullif(pr->>'price', '') is null then raise exception 'أدخل سعر كل بند'; end if;
    p := round((pr->>'price')::numeric, 2); vr := coalesce(nullif(pr->>'vat', '')::numeric, 15);
    if p < 0 or p > 100000000 or vr not in (0, 15) then raise exception 'تحقق من الأسعار'; end if;
    insert into public.rfq_quote_lines(quote_id, line_id, unit_price, vat_rate) values (qid, l.id, p, vr);
    a := round(l.qty * p, 2); sub := sub + a; vt := vt + round(a * vr / 100, 2);
  end loop;
  update public.rfq_quotes set subtotal = sub, vat = vt, total = sub + vt where id = qid;
  update public.rfq_invites set answered_at = now() where id = v.id;
  return jsonb_build_object('total', sub + vt);
end $$;

-- 5. VAT on sales lines the server builds itself: project_invoice_hours, rental_invoice and the online shop (shop_order_accept, and the
--    shop's displayed price) left the rate at 15%, which sil_vat_registered (0245) refuses for a company without a VAT number (VAT
--    Implementing Regulations / e-invoicing guideline 4.1.3, VAT Law art. 44, as cited there). The rate now follows the company's VAT
--    registration, as claim_figures does since 0263: 0 without companies.vat_no, otherwise 15 (or the item's own rate in the shop).
create or replace function public.project_invoice_hours(p_project uuid, p_through date) returns uuid
language plpgsql security definer set search_path = public as $$
declare p public.projects; itm uuid; ls jsonb; iid uuid; vr numeric;
begin
  select * into p from public.projects where id = p_project;
  if not found then raise exception 'المشروع غير موجود'; end if;
  perform public.require_fin(p.company_id, 'sales');
  select * into p from public.projects where id = p_project for update;   -- one invoice run per project at a time
  if p.billing <> 'hourly' then raise exception 'الفوترة بالساعات للمشاريع بالساعة فقط'; end if;
  if p.party_id is null then raise exception 'حدّد عميل المشروع أولاً'; end if;
  select case when nullif(btrim(coalesce(vat_no, '')), '') is null then 0 else 15 end into vr from public.companies where id = p.company_id;
  insert into public.items(company_id, code, name, type, unit) values (p.company_id, 'PRJ-HRS', 'ساعات عمل على المشاريع', 'service', 'ساعة') on conflict (company_id, code) do nothing;
  select id into itm from public.items where company_id = p.company_id and code = 'PRJ-HRS';
  select jsonb_agg(jsonb_build_object('item', itm, 'qty', x.h, 'price', x.r, 'vat', vr)) into ls from (
    select coalesce(m.rate, p.hourly_rate) r, sum(t.hours) h from public.timesheets t left join public.project_members m on m.project_id = t.project_id and m.employee_id = t.employee_id
     where t.project_id = p.id and t.status = 'approved' and t.billable and t.invoice_id is null and t.work_date <= p_through
     group by 1 having coalesce(m.rate, p.hourly_rate) > 0) x;
  if ls is null then raise exception 'لا توجد ساعات معتمدة غير مفوترة'; end if;
  iid := public.post_sales_invoice_wh(p.company_id, jsonb_build_object('party', p.party_id, 'date', least(p_through, current_date), 'lines', ls,
           'cost_center', public.project_cc(p.id), 'note', 'ساعات عمل — ' || p.no || ' ' || p.name || ' حتى ' || p_through));
  update public.timesheets t set invoice_id = iid where t.project_id = p.id and t.status = 'approved' and t.billable and t.invoice_id is null and t.work_date <= p_through
    and coalesce((select m.rate from public.project_members m where m.project_id = t.project_id and m.employee_id = t.employee_id), p.hourly_rate) > 0;
  return iid;
end $$;

create or replace function public.rental_invoice(p_id uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.rentals; a public.rental_assets; itm uuid; iid uuid; vr numeric;
begin
  select * into r from public.rentals where id = p_id for update;
  if not found or not public.fin_can(r.company_id, 'sales') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'returned' then raise exception 'سجّل الإرجاع أولا'; end if;
  if r.invoice_id is not null then raise exception 'فُوتر هذا العقد من قبل'; end if;
  if coalesce(r.amount, 0) <= 0 then raise exception 'لا مبلغ للفوترة'; end if;
  select case when nullif(btrim(coalesce(vat_no, '')), '') is null then 0 else 15 end into vr from public.companies where id = r.company_id;
  select * into a from public.rental_assets where id = r.asset_id;
  insert into public.items(company_id, code, name, type, unit) values (r.company_id, 'RENTAL', 'تأجير معدات', 'service', 'يوم') on conflict (company_id, code) do nothing;
  select id into itm from public.items where company_id = r.company_id and code = 'RENTAL';
  iid := public.post_sales_invoice_wh(r.company_id, jsonb_build_object('party', r.party_id, 'date', least(r.returned_on, current_date),
           'lines', jsonb_build_array(jsonb_build_object('item', itm, 'qty', r.days, 'price', r.daily_rate, 'vat', vr, 'desc', a.code || ' ' || a.name || ' — ' || r.no)),
           'note', 'عقد تأجير ' || r.no || ' من ' || r.start_date || ' إلى ' || r.returned_on));
  update public.rentals set invoice_id = iid where id = p_id;
  return iid;
end $$;

create or replace function public.shop_price(i public.items) returns numeric
language sql stable set search_path = public as $$
  select round(coalesce(i.sale_price, 0) * (1 + (case when nullif(btrim(coalesce(c.vat_no, '')), '') is null then 0 else coalesce(i.vat_rate, 15) end) / 100.0), 2)
    from public.companies c where c.id = i.company_id
$$;
revoke all on function public.shop_price(public.items) from public, anon, authenticated;

create or replace function public.shop_order_accept(p_id uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare o public.shop_orders; pid uuid; sid uuid; ls jsonb; reg boolean;
begin
  select * into o from public.shop_orders where id = p_id for update;
  if not found or not public.fin_can(o.company_id, 'sales') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.status <> 'new' then raise exception 'قُرر هذا الطلب من قبل'; end if;
  select nullif(btrim(coalesce(vat_no, '')), '') is not null into reg from public.companies where id = o.company_id;
  select id into pid from public.parties where company_id = o.company_id and kind = 'customer' and (replace(phone, ' ', '') = replace(o.phone, ' ', '') or (o.email is not null and lower(email) = o.email)) limit 1;
  if pid is null then
    insert into public.parties(company_id, kind, name, phone, email, city) values (o.company_id, 'customer', o.name, replace(o.phone, ' ', ''), o.email, o.city) returning id into pid;
  end if;
  select jsonb_agg(jsonb_build_object('item', i.id, 'qty', (x->>'qty')::numeric, 'price', coalesce(i.sale_price, 0), 'vat', case when reg then coalesce(i.vat_rate, 15) else 0 end)) into ls
    from jsonb_array_elements(o.lines) x join public.items i on i.id = (x->>'item')::uuid and i.company_id = o.company_id;
  if ls is null then raise exception 'أصناف الطلب لم تعد موجودة'; end if;
  sid := public.sales_doc_save(o.company_id, jsonb_build_object('kind', 'order', 'party', pid, 'date', current_date, 'lines', ls,
           'note', 'طلب المتجر ' || o.no || coalesce(' — ' || o.address, '') || coalesce(' — ' || o.note, '')));
  update public.shop_orders set status = 'accepted', order_id = sid, decided_by = auth.uid(), decided_at = now() where id = p_id;
  return sid;
end $$;

-- 6. Deleting a project (allowed while it had no approved customer claim) cascaded away approved subcontractor claims while their
--    purchase bills stayed posted, and project_eq_unpost silently reversed charged equipment cost. Deleting a project through the API is
--    now for the owner/admin only, and refused while anything about it is in the books: approved customer or subcontractor claims,
--    charged equipment, invoiced or costed hours, or journal lines on its cost center (close the project instead).
--    The project's hourly rate (billed to the customer) joins the contract terms that only sales/finance set.
create or replace function public.projects_terms_guard() returns trigger
language plpgsql set search_path = public as $$
declare terms boolean;
begin
  if current_user not in ('authenticated', 'anon') then return coalesce(new, old); end if;
  if tg_op = 'DELETE' then
    if exists(select 1 from public.project_claims c where c.project_id = old.id and c.status = 'approved') then
      raise exception 'للمشروع مستخلصات معتمدة فلا يُحذف؛ أغلقه بدلا من حذفه'; end if;
    if not public.has_role(old.company_id, array['owner','admin']) then
      raise exception 'حذف المشروع للمالك أو الإدارة؛ أغلقه بدلا من حذفه' using errcode = '42501'; end if;
    if exists(select 1 from public.subcontract_claims sc join public.subcontracts s on s.id = sc.subcontract_id where s.project_id = old.id and sc.status = 'approved')
       or exists(select 1 from public.project_equipment_logs e where e.project_id = old.id and e.entry_id is not null)
       or exists(select 1 from public.timesheets t where t.project_id = old.id and (t.invoice_id is not null or t.cost_entry is not null))
       or (old.cost_center_id is not null and exists(select 1 from public.journal_lines j where j.cost_center_id = old.cost_center_id)) then
      raise exception 'للمشروع قيود أو فواتير أو مستخلصات مقاولي باطن معتمدة فلا يُحذف؛ أغلقه بدلا من حذفه'; end if;
    return old;
  end if;
  if tg_op = 'INSERT' then new.portal_token := null; return new; end if;
  new.portal_token := old.portal_token;
  terms := (new.party_id, new.contract_value, new.retention_pct, new.retention_base, new.advance_recovery_pct, new.billing, new.hourly_rate)
           is distinct from (old.party_id, old.contract_value, old.retention_pct, old.retention_base, old.advance_recovery_pct, old.billing, old.hourly_rate);
  if terms and not public.fin_can(new.company_id, 'sales') then raise exception 'شروط عقد المشروع (العميل والقيمة والمحتجز والدفعة المقدمة وسعر الساعة) للمبيعات والمالية' using errcode = '42501'; end if;
  if terms and exists(select 1 from public.project_claims c where c.project_id = new.id and c.status = 'approved') then
    raise exception 'للمشروع مستخلصات معتمدة؛ تتغير شروط عقده بأمر تغيير'; end if;
  return new;
end $$;
revoke all on function public.projects_terms_guard() from public, anon, authenticated;

-- 7. The project manager (any employee set as manager_id, no sales permission) set project_members.rate, the hourly price billed to the
--    customer by project_invoice_hours. The PM still manages the team (role, allocation); the customer rate is for sales/finance.
create or replace function public.project_members_rate_guard() returns trigger
language plpgsql set search_path = public as $$   -- invoker: current_user tells the API from definer functions
begin
  if current_user not in ('authenticated', 'anon') then return new; end if;
  if ((tg_op = 'INSERT' and new.rate is not null) or (tg_op = 'UPDATE' and new.rate is distinct from old.rate))
     and not public.fin_can(new.company_id, 'sales') then
    raise exception 'سعر الساعة الذي يُفوتر به العميل تحدده المبيعات أو المالية' using errcode = '42501'; end if;
  return new;
end $$;
drop trigger if exists project_members_rate_guard on public.project_members;
create trigger project_members_rate_guard before insert or update on public.project_members for each row execute function public.project_members_rate_guard();
revoke all on function public.project_members_rate_guard() from public, anon, authenticated;

-- 8. Retention was released (subcontractor) or marked received (customer) at any time, even before handover, ignoring the project's
--    handover_date and defects_months. Before handover + the defects-liability period a release now needs a written reason (the contract
--    may say otherwise, so it is not refused outright), the reason and the user are kept on the claim, the rows are locked and a release
--    is recorded once.
alter table public.project_claims add column if not exists retention_note text;
alter table public.project_claims add column if not exists retention_released_by uuid;
alter table public.subcontract_claims add column if not exists retention_released_on date;
alter table public.subcontract_claims add column if not exists retention_released_by uuid;
alter table public.subcontract_claims add column if not exists retention_note text;

create or replace function public.retention_due(p_project uuid) returns date
language sql stable security definer set search_path = public as $$
  select (p.handover_date + make_interval(months => coalesce(p.defects_months, 0)))::date from public.projects p where p.id = p_project
$$;
revoke all on function public.retention_due(uuid) from public, anon, authenticated;

drop function if exists public.claim_retention_released(uuid, date);
create or replace function public.claim_retention_released(p_id uuid, p_date date, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare c public.project_claims; due date; d date := coalesce(p_date, public.riyadh_today()); rs text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  select * into c from public.project_claims where id = p_id;
  if not found then raise exception 'المستخلص غير موجود'; end if;
  perform public.require_fin(c.company_id, 'sales');
  select * into c from public.project_claims where id = p_id for update;
  if c.status <> 'approved' or c.retention <= 0 then raise exception 'لا يوجد محتجز في هذا المستخلص'; end if;
  if c.retention_released_on is not null then raise exception 'سُجّل استلام هذا المحتجز من قبل'; end if;
  if d > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  due := public.retention_due(c.project_id);
  if (due is null or d < due) and length(coalesce(rs, '')) < 3 then
    if due is null then raise exception 'لم يُسجَّل تاريخ تسليم المشروع؛ لتسجيل المحتجز قبل التسليم اكتب السبب (مثل نص العقد)';
    else raise exception 'فترة ضمان العيوب تنتهي في %؛ لتسجيل المحتجز قبلها اكتب السبب (مثل نص العقد)', due; end if;
  end if;
  update public.project_claims set retention_released_on = d, retention_released_by = auth.uid(), retention_note = left(rs, 300) where id = p_id;
end $$;
revoke all on function public.claim_retention_released(uuid, date, text) from public, anon;
grant execute on function public.claim_retention_released(uuid, date, text) to authenticated;

drop function if exists public.sc_retention_release(uuid);
create or replace function public.sc_retention_release(p_sub uuid, p_reason text default null) returns numeric
language plpgsql security definer set search_path = public as $$
declare s public.subcontracts; n numeric; due date; rs text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  select * into s from public.subcontracts where id = p_sub;
  if not found then raise exception 'العقد غير موجود'; end if;
  perform public.require_fin(s.company_id, 'purch');
  select * into s from public.subcontracts where id = p_sub for update;
  perform 1 from public.subcontract_claims where subcontract_id = p_sub for update;
  select coalesce(sum(retention), 0) into n from public.subcontract_claims where subcontract_id = p_sub and status = 'approved' and not retention_released;
  if n <= 0 then raise exception 'لا يوجد محتجز لم يُفرج عنه'; end if;
  due := public.retention_due(s.project_id);
  if (due is null or public.riyadh_today() < due) and length(coalesce(rs, '')) < 3 then
    if due is null then raise exception 'لم يُسجَّل تاريخ تسليم المشروع؛ للإفراج عن المحتجز قبل التسليم اكتب السبب (مثل نص العقد)';
    else raise exception 'فترة ضمان العيوب تنتهي في %؛ للإفراج عن المحتجز قبلها اكتب السبب (مثل نص العقد)', due; end if;
  end if;
  update public.subcontract_claims set retention_released = true, retention_released_on = public.riyadh_today(), retention_released_by = auth.uid(), retention_note = left(rs, 300)
   where subcontract_id = p_sub and status = 'approved' and not retention_released;
  return n;
end $$;
revoke all on function public.sc_retention_release(uuid, text) from public, anon;
grant execute on function public.sc_retention_release(uuid, text) to authenticated;

-- 9. Stock by branch (external review): a member limited to some branches read, through stock_moves and stock_levels(), the quantities,
--    values and movements of warehouses in other branches (warehouses themselves were already branch-limited). A restrictive policy keeps
--    stock_moves to the warehouses the member can see (one set, 0219), rows without a warehouse to members without a branch limit, and
--    stock_levels() filters the same way as dash_metric 'stock_value' (0258).
drop policy if exists branch_scope on public.stock_moves;
create policy branch_scope on public.stock_moves as restrictive for all
  using (company_id in (select public.unscoped_cos()) or warehouse_id in (select w.id from public.warehouses w));

create or replace function public.stock_levels(p_company uuid) returns table(item_id uuid, warehouse_id uuid, qty numeric, value numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'sales') or public.fin_can(p_company, 'purch')) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  select m.item_id, m.warehouse_id, sum(m.qty)::numeric, round(sum(m.qty) * (select s.avg_cost from public.stock_state(m.item_id) s), 2)
  from public.stock_moves m where m.company_id = p_company
    and (m.warehouse_id is null and public.branch_scope(p_company) is null
         or m.warehouse_id in (select w.id from public.warehouses w where w.company_id = p_company and public.branch_ok(w.company_id, w.branch_id)))   -- one set, not a call per row
  group by m.item_id, m.warehouse_id having abs(sum(m.qty)) > 0.0005;
end $$;
revoke all on function public.stock_levels(uuid) from public, anon;
grant execute on function public.stock_levels(uuid) to authenticated;

-- 10. Stock count while the warehouse keeps working (WAD-70, owner's decision 2026-12-15): count_post refused when a counted item had
--     moved since the count was opened and asked to "stop the warehouse", which nothing can do. Now each line keeps a snapshot of the
--     item's balance in the warehouse (system_qty, snap_at), taken when the count is opened or, for an item added to the sheet later,
--     when it is added; posting adjusts by counted − snapshot, and every movement after the snapshot (sales, issues, receipts) stays as it
--     is, so the final balance = counted + movements since the snapshot. Snapshots and posting take the warehouse's stock lock (the key
--     sm_before uses), so a sale is wholly before or after a snapshot. Cancelling a count leaves no trace; a new count takes new snapshots.
alter table public.stock_count_lines add column if not exists snap_at timestamptz;
update public.stock_count_lines l set snap_at = c.created_at from public.stock_counts c where c.id = l.count_id and l.snap_at is null;
alter table public.stock_count_lines alter column snap_at set default now();

create or replace function public.count_open(p_company uuid, p_wh uuid, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  perform public.require_fin(p_company, 'stockadj');
  if not exists(select 1 from public.warehouses where id = p_wh and company_id = p_company and active) or not public.wh_ok(p_wh) then raise exception 'المستودع غير موجود أو موقوف'; end if;
  perform pg_advisory_xact_lock(hashtext('stock:' || p_wh::text));   -- the snapshot sits wholly before or after any sale (sm_before)
  if exists(select 1 from public.stock_counts where warehouse_id = p_wh and status = 'draft') then raise exception 'يوجد جرد مفتوح لهذا المستودع'; end if;
  insert into public.stock_counts(company_id, no, warehouse_id, date, note) values (p_company, public.next_doc_no(p_company, 'STC'), p_wh, current_date, nullif(trim(p_note), ''))
  returning id into cid;
  insert into public.stock_count_lines(count_id, item_id, system_qty, snap_at)
  select cid, i.id, public.wh_qty(i.id, p_wh), now() from public.items i where i.company_id = p_company and i.type = 'stock' order by i.code;
  return cid;
end $$;
revoke all on function public.count_open(uuid, uuid, text) from public, anon;
grant execute on function public.count_open(uuid, uuid, text) to authenticated;

-- a line is {id, counted, batch, expiry}; an item not yet on the sheet (made after the count was opened) is {item, counted, …} and gets
-- its snapshot now
create or replace function public.count_save(p_id uuid, p_lines jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare c public.stock_counts; l jsonb; it uuid; locked boolean := false;
begin
  select * into c from public.stock_counts where id = p_id for update;
  if not found then raise exception 'الجرد غير موجود'; end if;
  perform public.require_fin(c.company_id, 'stockadj');
  if c.status <> 'draft' then raise exception 'الجرد مرحّل أو ملغى'; end if;
  for l in select * from jsonb_array_elements(coalesce(p_lines, '[]')) loop
    if nullif(l->>'counted', '') is not null and (l->>'counted')::numeric < 0 then raise exception 'الكمية لا تكون سالبة'; end if;
    if nullif(l->>'id', '') is null and nullif(l->>'item', '') is not null then
      it := (l->>'item')::uuid;
      if not exists(select 1 from public.items where id = it and company_id = c.company_id and type = 'stock') then raise exception 'الصنف غير موجود'; end if;
      if not exists(select 1 from public.stock_count_lines where count_id = p_id and item_id = it) then
        if not locked then perform pg_advisory_xact_lock(hashtext('stock:' || c.warehouse_id::text)); locked := true; end if;
        insert into public.stock_count_lines(count_id, item_id, system_qty, snap_at) values (p_id, it, public.wh_qty(it, c.warehouse_id), now());
      end if;
      update public.stock_count_lines set counted = nullif(l->>'counted', '')::numeric, batch = nullif(trim(l->>'batch'), ''), expiry = nullif(l->>'expiry', '')::date
      where count_id = p_id and item_id = it;
    else
      update public.stock_count_lines set counted = nullif(l->>'counted', '')::numeric, batch = nullif(trim(l->>'batch'), ''), expiry = nullif(l->>'expiry', '')::date
      where id = (l->>'id')::bigint and count_id = p_id;
    end if;
  end loop;
end $$;
revoke all on function public.count_save(uuid, jsonb) from public, anon;
grant execute on function public.count_save(uuid, jsonb) to authenticated;

create or replace function public.count_post(p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.stock_counts; l record; cur numeric; df numeric; st record; v numeric; g numeric := 0; lo numeric := 0; n int := 0; wn text;
begin
  select * into c from public.stock_counts where id = p_id for update;
  if not found then raise exception 'الجرد غير موجود'; end if;
  perform public.require_fin(c.company_id, 'stockadj');
  if c.status <> 'draft' then raise exception 'الجرد مرحّل أو ملغى'; end if;
  if not exists(select 1 from public.stock_count_lines where count_id = p_id and counted is not null) then raise exception 'أدخل الكمية المعدودة لصنف واحد على الأقل'; end if;
  perform pg_advisory_xact_lock(hashtext('stock:' || c.warehouse_id::text));   -- no move out of the warehouse while posting (sm_before)
  select name into wn from public.warehouses where id = c.warehouse_id;
  for l in select cl.*, i.name, i.track_expiry from public.stock_count_lines cl join public.items i on i.id = cl.item_id where cl.count_id = p_id and cl.counted is not null loop
    cur := public.wh_qty(l.item_id, c.warehouse_id);
    df := l.counted - l.system_qty;   -- against the snapshot: what moved after it stays as it is
    if l.track_expiry and df > 0 and l.expiry is null then raise exception 'أدخل تاريخ الصلاحية للزيادة في «%»', l.name; end if;
    if cur + df < -0.0005 then
      raise exception 'صُرف من «%» بعد العد أكثر من المعدود (المعدود %، الرصيد الآن %)؛ راجع العد أو حركات الصرف', l.name, l.counted, cur; end if;
    v := 0;
    if df <> 0 then
      select * into st from public.stock_state(l.item_id);
      v := case when st.qty + df = 0 then -st.value else round(df * st.avg_cost, 2) end;
      insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, batch, expiry, note)
      values (c.company_id, l.item_id, c.warehouse_id, current_date, df, v, 'count', p_id, case when df > 0 then l.batch end, case when df > 0 then l.expiry end, 'جرد ' || c.no);
      if v > 0 then g := g + v; else lo := lo - v; end if; n := n + 1;
    end if;
    update public.stock_count_lines set posted_qty = cur, diff = df, value = v where id = l.id;
  end loop;
  if g + lo > 0 then
    perform public.post_journal(c.company_id, current_date, 'جرد ' || c.no || ' — ' || wn, 'stock', p_id, jsonb_build_array(
      jsonb_build_object('a','1300','d',g), jsonb_build_object('a','5600','c',g), jsonb_build_object('a','5600','d',lo), jsonb_build_object('a','1300','c',lo)));
  end if;
  update public.stock_counts set status = 'posted', gain = g, loss = lo, posted_at = now() where id = p_id;
  return jsonb_build_object('lines', n, 'gain', g, 'loss', lo);
end $$;
revoke all on function public.count_post(uuid) from public, anon;
grant execute on function public.count_post(uuid) to authenticated;

-- 11. Split purchase orders (WAD-82, owner's decision 2026-12-15: "the company decides"): grouping a supplier's orders stays off until the
--     company chooses a window (or chooses off) in the purchase-limits screen; companies.po_split_set records that the choice was made,
--     so the screen reminds a company that has an approval limit but never chose. The window counts orders by when they were entered
--     (created_at, purchase_appr_trg above), so back-dating no longer escapes it.
alter table public.companies add column if not exists po_split_set boolean not null default false;
update public.companies set po_split_set = true where po_split_days is not null;

create or replace function public.purchase_limits_set(p_company uuid, p_po numeric, p_bill numeric, p_split_days int default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(p_po, 0) < 0 or coalesce(p_bill, 0) < 0 then raise exception 'قيمة غير صحيحة'; end if;
  if p_split_days is not null and p_split_days not between 0 and 31 then raise exception 'مدة تجميع أوامر المورد من 1 إلى 31 يوما (0 = بلا تجميع)'; end if;
  update public.companies set po_approve_above = p_po, bill_approve_above = p_bill,
    po_split_days = case when p_split_days is null then po_split_days else nullif(p_split_days, 0) end,
    po_split_set = po_split_set or p_split_days is not null where id = p_company;
end $$;
revoke all on function public.purchase_limits_set(uuid, numeric, numeric, int) from public, anon;
grant execute on function public.purchase_limits_set(uuid, numeric, numeric, int) to authenticated;

-- 12. Stock planning and figures follow branch limits too (coordinator, 2026-12-15): a member limited to some branches got company-wide
--     quantities, values and sales pace from reorder_list, stock_demand, mrp_plan, expiry_list and the stock, sales and purchasing figures of company_analytics (by the document's branch),
--     and mo_needs showed the stock of a production order's warehouse in another branch. Each call now takes the caller's scope once
--     (stock_wh_scope: the warehouses of his branches, null = no limit, also for server jobs with no login) and filters by that set;
--     open sales/purchase orders and last purchase prices follow the order's/bill's branch. Unlimited roles see exactly what they saw.
--     (pr_stock / pr_expiry are branch-limited in 0270; shop_view and api_get serve the whole company by design.)
create or replace function public.stock_wh_scope(p_company uuid) returns uuid[]
language sql stable security definer set search_path = public as $$
  select case when auth.uid() is null or public.branch_scope(p_company) is null then null
              else array(select w.id from public.warehouses w where w.company_id = p_company and coalesce(w.branch_id = any(public.branch_scope(p_company)), false)) end
$$;
revoke all on function public.stock_wh_scope(uuid) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.reorder_list(p_company uuid)
 RETURNS TABLE(item_id uuid, on_hand numeric, on_order numeric, reorder_level numeric, suggested numeric, last_supplier uuid, last_price numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare wh uuid[] := public.stock_wh_scope(p_company); sc uuid[] := case when auth.uid() is null then null else public.branch_scope(p_company) end;
begin
  if not (public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'purch')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  with oh as (select m.item_id, sum(m.qty) q from public.stock_moves m where m.company_id = p_company and (wh is null or coalesce(m.warehouse_id = any(wh), false)) group by m.item_id),
       oo as (select l.item_id, sum(l.qty - l.received) q from public.purchase_order_lines l join public.purchase_orders o on o.id = l.order_id
              where o.company_id = p_company and o.status = 'open' and l.item_id is not null and (sc is null or coalesce(o.branch_id = any(sc), false)) group by l.item_id),
       lp as (select distinct on (bl.item_id) bl.item_id, b.party_id, bl.unit_price from public.purchase_bill_lines bl join public.purchase_bills b on b.id = bl.bill_id
              where b.company_id = p_company and b.status = 'posted' and bl.item_id is not null and (sc is null or coalesce(b.branch_id = any(sc), false)) order by bl.item_id, b.date desc, b.created_at desc)
  select i.id, coalesce(oh.q, 0)::numeric, coalesce(oo.q, 0)::numeric, i.reorder_level,
         greatest(i.reorder_qty, i.reorder_level * 2 - coalesce(oh.q, 0) - coalesce(oo.q, 0), 1)::numeric, lp.party_id, lp.unit_price
  from public.items i left join oh on oh.item_id = i.id left join oo on oo.item_id = i.id left join lp on lp.item_id = i.id
  where i.company_id = p_company and i.type = 'stock' and i.reorder_level > 0 and coalesce(oh.q, 0) + coalesce(oo.q, 0) <= i.reorder_level
  order by i.code;
end $function$;

CREATE OR REPLACE FUNCTION public.stock_demand(p_company uuid, p_months integer, p_cover numeric)
 RETURNS TABLE(item_id uuid, code text, name text, unit text, monthly numeric[], avg_month numeric, next_month numeric, on_hand numeric, cover_months numeric, suggest numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
declare m0 date := date_trunc('month', public.riyadh_today())::date; k int := least(greatest(coalesce(p_months, 6), 3), 24); cv numeric := greatest(coalesce(p_cover, 1), 0.25); wh uuid[] := public.stock_wh_scope(p_company);
begin
  if not (public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'purch')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  with s as (select i.id, i.code, i.name, i.unit, i.reorder_level,
               array(select coalesce((select -sum(m.qty) from public.stock_moves m where m.item_id = i.id and (wh is null or coalesce(m.warehouse_id = any(wh), false)) and m.source in ('sale','return') and m.date >= g and m.date < g + interval '1 month'), 0)
                       from generate_series(m0 - make_interval(months => k), m0 - interval '1 month', interval '1 month') g order by g) mo,
               (select coalesce(sum(m.qty), 0) from public.stock_moves m where m.item_id = i.id and (wh is null or coalesce(m.warehouse_id = any(wh), false))) oh
               from public.items i where i.company_id = p_company and i.type = 'stock' and i.active)
  select s.id, s.code, s.name, s.unit, s.mo, round((select avg(x) from unnest(s.mo) x), 2), (public.forecast_linear(s.mo, 1))[1], s.oh,
         case when (select avg(x) from unnest(s.mo) x) > 0 then round(s.oh / (select avg(x) from unnest(s.mo) x), 1) end,
         greatest(ceil((public.forecast_linear(s.mo, 1))[1] * cv + coalesce(s.reorder_level, 0) - s.oh), 0)
    from s where (select sum(x) from unnest(s.mo) x) > 0 or s.oh > 0
   order by 10 desc, 2;
end $function$;

CREATE OR REPLACE FUNCTION public.mrp_plan(p_company uuid)
 RETURNS TABLE(item_id uuid, code text, name text, unit text, make boolean, on_hand numeric, demand numeric, dependent numeric, reorder_level numeric, incoming numeric, net numeric, suggest numeric, reorder_qty numeric, supplier_hint uuid)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
declare st jsonb; pl jsonb := '{}'; dp jsonb := '{}'; pass int; wh uuid[] := public.stock_wh_scope(p_company); sc uuid[] := case when auth.uid() is null then null else public.branch_scope(p_company) end;
begin
  if not (public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'purch')) then raise exception 'خطة المواد لصلاحية المخزون أو المشتريات' using errcode = '42501'; end if;
  select coalesce(jsonb_object_agg(i.id::text, jsonb_build_object(
    'onh', coalesce((select sum(m.qty) from public.stock_moves m where m.item_id = i.id and (wh is null or coalesce(m.warehouse_id = any(wh), false))), 0),
    'dem', coalesce((select sum(l.qty - greatest(l.delivered, l.invoiced)) from public.sales_order_lines l join public.sales_orders o on o.id = l.order_id
                      where o.company_id = p_company and o.kind = 'order' and o.status = 'open' and l.item_id = i.id and (sc is null or coalesce(o.branch_id = any(sc), false))), 0),
    -- components open production orders will consume
    'mon', coalesce((select sum(bl.qty * p.qty / b.output_qty * (1 + bl.scrap_pct / 100)) from public.production_orders p join public.boms b on b.company_id = p.company_id and b.item_id = p.item_id
                      join public.bom_lines bl on bl.bom_id = b.id where p.company_id = p_company and p.status = 'open' and bl.item_id = i.id and (wh is null or coalesce(p.warehouse_id = any(wh), false))), 0),
    'rl', coalesce(i.reorder_level, 0),
    'inc', coalesce((select sum(l.qty - l.received) from public.purchase_order_lines l join public.purchase_orders o on o.id = l.order_id
                      where o.company_id = p_company and o.status = 'open' and l.item_id = i.id and (sc is null or coalesce(o.branch_id = any(sc), false))), 0)
         + coalesce((select sum(p.qty) from public.production_orders p where p.company_id = p_company and p.item_id = i.id and p.status = 'open' and (wh is null or coalesce(p.warehouse_id = any(wh), false))), 0),
    'mk', exists(select 1 from public.boms b where b.company_id = p_company and b.item_id = i.id))), '{}')
    into st from public.items i where i.company_id = p_company and i.type = 'stock' and coalesce(i.active, true);
  -- planned production of made items creates demand for their components, level by level (BOMs have no loops)
  for pass in 1..12 loop
    select coalesce(jsonb_object_agg(e.k, greatest(0, (e.v->>'dem')::numeric + (e.v->>'mon')::numeric + coalesce((dp->>e.k)::numeric, 0) + (e.v->>'rl')::numeric - (e.v->>'onh')::numeric - (e.v->>'inc')::numeric)), '{}')
      into pl from jsonb_each(st) e(k, v) where (e.v->>'mk')::boolean;
    select coalesce(jsonb_object_agg(x.cid, x.s), '{}') into dp from (
      select bl.item_id::text cid, sum((pl->>b.item_id::text)::numeric * bl.qty / b.output_qty * (1 + bl.scrap_pct / 100)) s
        from public.bom_lines bl join public.boms b on b.id = bl.bom_id where b.company_id = p_company and pl ? b.item_id::text group by bl.item_id) x;
  end loop;
  return query
  with t as (select e.k::uuid id, (e.v->>'mk')::boolean mk, (e.v->>'onh')::numeric onh, (e.v->>'dem')::numeric dem, coalesce((dp->>e.k)::numeric, 0) + (e.v->>'mon')::numeric dep,
                    (e.v->>'rl')::numeric rl, (e.v->>'inc')::numeric inc from jsonb_each(st) e(k, v))
  select i.id, i.code, i.name, i.unit, t.mk, t.onh, t.dem, round(t.dep, 3), t.rl, t.inc,
         round(greatest(0, t.dem + t.dep + t.rl - t.onh - t.inc), 3),
         case when t.mk then round(greatest(0, t.dem + t.dep + t.rl - t.onh - t.inc), 3)
              else greatest(round(greatest(0, t.dem + t.dep + t.rl - t.onh - t.inc), 3), coalesce(i.reorder_qty, 0)) end,
         i.reorder_qty,
         (select o.party_id from public.purchase_order_lines l join public.purchase_orders o on o.id = l.order_id
           where o.company_id = p_company and l.item_id = i.id and o.status <> 'cancelled' and (sc is null or coalesce(o.branch_id = any(sc), false)) order by o.date desc limit 1)
    from t join public.items i on i.id = t.id
   where t.dem + t.dep + t.rl - t.onh - t.inc > 0.0005
   order by t.mk desc, i.name;
end $function$;

CREATE OR REPLACE FUNCTION public.expiry_list(p_company uuid, p_days integer DEFAULT 60)
 RETURNS TABLE(item_id uuid, warehouse_id uuid, batch text, expiry date, qty numeric, days_left integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare wh uuid[] := public.stock_wh_scope(p_company);
begin
  if not (public.fin_can(p_company, 'stock') or public.fin_can(p_company, 'sales')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query select b.item_id, b.warehouse_id, b.batch, b.expiry, b.qty, (b.expiry - current_date)::int
  from public.stock_batches b where b.company_id = p_company and b.qty > 0.0005 and b.expiry is not null and b.expiry <= current_date + coalesce(p_days, 60) and (wh is null or coalesce(b.warehouse_id = any(wh), false))
  order by b.expiry, b.item_id;
end $function$;

CREATE OR REPLACE FUNCTION public.mo_needs(p_id uuid)
 RETURNS TABLE(item_id uuid, code text, name text, unit text, need numeric, available numeric, avg_cost numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
declare o public.production_orders; b public.boms;
begin
  select * into o from public.production_orders where id = p_id;
  if not found or not (public.fin_can(o.company_id, 'stock') or public.fin_can(o.company_id, 'purch')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if o.warehouse_id is not null and not public.wh_ok(o.warehouse_id) then raise exception 'المستودع غير موجود'; end if;
  select * into b from public.boms where company_id = o.company_id and item_id = o.item_id;
  return query select i.id, i.code, i.name, i.unit, round(l.qty * o.qty / b.output_qty * (1 + l.scrap_pct / 100), 3),
    public.wh_qty(i.id, o.warehouse_id), round((public.stock_state(i.id)).avg_cost, 4)
    from public.bom_lines l join public.items i on i.id = l.item_id where l.bom_id = b.id order by i.name;
end $function$;

CREATE OR REPLACE FUNCTION public.company_analytics(p_company uuid, p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  r jsonb := jsonb_build_object('from', p_from, 'to', p_to);
  len int; pf date; pt date; cur record; prv record; me uuid := public.my_employee(p_company);
  exec boolean; fin boolean; hr boolean; ms date; hc_now int; hc_prev int; wh uuid[] := public.stock_wh_scope(p_company); sc uuid[] := case when auth.uid() is null then null else public.branch_scope(p_company) end;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from then raise exception 'حدد الفترة'; end if;
  if p_to - p_from > 731 then raise exception 'الفترة لا تزيد على سنتين'; end if;
  len := p_to - p_from + 1; pt := p_from - 1; pf := pt - len + 1;
  -- whole calendar months (this month, a quarter, a year…) compare with the same number of whole months before:
  -- November 1–30 compares with October 1–31, not with October 2–31
  if extract(day from p_from) = 1 and p_to = (date_trunc('month', p_to) + interval '1 month - 1 day')::date then
    pf := (p_from - make_interval(months => ((extract(year from p_to) * 12 + extract(month from p_to)) - (extract(year from p_from) * 12 + extract(month from p_from)) + 1)::int))::date;
  end if;
  r := r || jsonb_build_object('prev_from', pf, 'prev_to', pt);
  exec := public.has_role(p_company, array['owner','admin']);
  fin := public.fin_can(p_company, 'reports');
  hr := public.has_role(p_company, array['owner','admin','hr']);

  -- ---------- executive ----------
  if exec or fin then
    select * into cur from public.an_pl(p_company, p_from, p_to);
    select * into prv from public.an_pl(p_company, pf, pt);
    select count(*) into hc_now from public.employees where company_id = p_company and hire_date <= p_to and (end_date is null or end_date >= p_to);
    r := r || jsonb_build_object('exec', jsonb_build_object(
      'revenue', cur.revenue, 'revenue_prev', prv.revenue, 'expenses', cur.expenses, 'expenses_prev', prv.expenses,
      'profit', cur.revenue - cur.expenses, 'profit_prev', prv.revenue - prv.expenses,
      'margin', case when cur.revenue > 0 then round((cur.revenue - cur.expenses) / cur.revenue * 100, 1) end,
      'gross_margin', case when cur.revenue > 0 then round((cur.revenue - cur.cogs) / cur.revenue * 100, 1) end,
      'payroll', cur.payroll, 'payroll_prev', prv.payroll,
      'payroll_ratio', case when cur.revenue > 0 then round(cur.payroll / cur.revenue * 100, 1) end,
      'cash', public.an_balance(p_company, array['1110','1120'], p_to), 'cash_prev', public.an_balance(p_company, array['1110','1120'], pt),
      'ar', public.an_balance(p_company, array['1200'], p_to), 'ap', -public.an_balance(p_company, array['2100'], p_to),
      'inventory', public.an_balance(p_company, array['1300'], p_to),
      'headcount', hc_now, 'rev_per_emp', case when hc_now > 0 then round(cur.revenue / hc_now, 2) end,
      'months', coalesce((select jsonb_agg(jsonb_build_object('m', to_char(m, 'YYYY-MM'), 'revenue', p.revenue, 'expenses', p.expenses, 'profit', p.revenue - p.expenses) order by m)
          from generate_series(date_trunc('month', p_from), date_trunc('month', p_to), interval '1 month') m
          cross join lateral public.an_pl(p_company, greatest(m::date, p_from), least((m + interval '1 month - 1 day')::date, p_to)) p), '[]')));
  end if;

  -- ---------- finance ----------
  if fin then
    r := r || jsonb_build_object('finance', jsonb_build_object(
      'expense_accounts', coalesce((select jsonb_agg(jsonb_build_object('code', code, 'name', name, 'name_en', name_en, 'amount', amt) order by amt desc) from (
          select a.code, a.name, a.name_en, sum(l.debit - l.credit) amt from public.journal_lines l join public.journal_entries j on j.id = l.entry_id
            join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
           where l.company_id = p_company and a.type = 'exp' and j.date between p_from and p_to and not (j.source = 'closing' or (j.source = 'reversal' and exists(select 1 from public.journal_entries o_cl where o_cl.id = j.reverses and o_cl.source = 'closing'))) group by 1, 2, 3 having sum(l.debit - l.credit) <> 0) q), '[]'),
      'cash_flow', coalesce((select jsonb_agg(jsonb_build_object('m', m, 'in', i, 'out', o) order by m) from (
          select to_char(j.date, 'YYYY-MM') m, sum(l.debit) i, sum(l.credit) o from public.journal_lines l join public.journal_entries j on j.id = l.entry_id
           where l.company_id = p_company and l.account_code in ('1110','1120') and j.date between p_from and p_to group by 1) q), '[]'),
      'ar_aging', (select jsonb_build_object('d30', coalesce(sum(o) filter (where age <= 30), 0), 'd60', coalesce(sum(o) filter (where age between 31 and 60), 0),
                    'd90', coalesce(sum(o) filter (where age between 61 and 90), 0), 'over', coalesce(sum(o) filter (where age > 90), 0))
          from (select greatest(0, s.total - coalesce((select sum(pp.amount) from public.payments pp where pp.invoice_id = s.id), 0) - coalesce((select sum(cn.total) from public.credit_notes cn where cn.doc_id = s.id), 0)) o, p_to - s.due_date age from public.sales_invoices s where s.company_id = p_company and s.status = 'posted' and s.date <= p_to) q where o > 0),
      'ap_aging', (select jsonb_build_object('d30', coalesce(sum(o) filter (where age <= 30), 0), 'd60', coalesce(sum(o) filter (where age between 31 and 60), 0),
                    'd90', coalesce(sum(o) filter (where age between 61 and 90), 0), 'over', coalesce(sum(o) filter (where age > 90), 0))
          from (select greatest(0, b.total - coalesce((select sum(pp.amount) from public.payments pp where pp.bill_id = b.id), 0) - coalesce((select sum(cn.total) from public.credit_notes cn where cn.doc_id = b.id), 0)) o, p_to - b.due_date age from public.purchase_bills b where b.company_id = p_company and b.status = 'posted' and b.date <= p_to) q where o > 0),
      'vat', (select jsonb_build_object('output', coalesce(sum(l.credit - l.debit) filter (where l.account_code = '2200'), 0), 'input', coalesce(sum(l.debit - l.credit) filter (where l.account_code = '1400'), 0))
          from public.journal_lines l join public.journal_entries j on j.id = l.entry_id where l.company_id = p_company and j.date between p_from and p_to)));
  end if;

  -- ---------- sales ----------
  if public.dept_can(p_company, 'sales') then
    r := r || jsonb_build_object('sales', jsonb_build_object(
      'total', (select coalesce(sum(subtotal), 0) from public.sales_invoices where company_id = p_company and status = 'posted' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))),
      'total_prev', (select coalesce(sum(subtotal), 0) from public.sales_invoices where company_id = p_company and status = 'posted' and date between pf and pt and (sc is null or coalesce(branch_id = any(sc), false))),
      'count', (select count(*) from public.sales_invoices where company_id = p_company and status = 'posted' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))),
      'returns', (select coalesce(sum(subtotal), 0) from public.credit_notes where company_id = p_company and kind = 'sales' and date between p_from and p_to
                   and (sc is null or doc_id in (select x.id from public.sales_invoices x where x.company_id = p_company and coalesce(x.branch_id = any(sc), false)))),
      'collected', (select coalesce(sum(amount), 0) from public.payments where company_id = p_company and direction = 'in' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))),
      'months', coalesce((select jsonb_agg(jsonb_build_object('m', m, 'total', t, 'n', n) order by m) from (select to_char(date, 'YYYY-MM') m, sum(subtotal) t, count(*) n
          from public.sales_invoices where company_id = p_company and status = 'posted' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false)) group by 1) q), '[]'),
      'customers', coalesce((select jsonb_agg(jsonb_build_object('name', p.name, 'name_en', p.name_en, 'total', q.t, 'n', q.n) order by q.t desc) from (
          select party_id, sum(subtotal) t, count(*) n from public.sales_invoices where company_id = p_company and status = 'posted' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))
           group by 1 order by 2 desc limit 10) q join public.parties p on p.id = q.party_id), '[]'),
      'items', coalesce((select jsonb_agg(jsonb_build_object('name', i.name, 'name_en', i.name_en, 'qty', q.qty, 'total', q.t) order by q.t desc) from (
          select l.item_id, sum(l.qty) qty, sum(l.qty * l.unit_price) t from public.sales_invoice_lines l join public.sales_invoices s on s.id = l.invoice_id
           where s.company_id = p_company and s.status = 'posted' and s.date between p_from and p_to and (sc is null or coalesce(s.branch_id = any(sc), false)) group by 1 order by 3 desc limit 10) q join public.items i on i.id = q.item_id), '[]')));
  end if;

  -- ---------- purchasing and stock ----------
  if public.dept_can(p_company, 'purch') or public.dept_can(p_company, 'stock') then
    r := r || jsonb_build_object('supply', jsonb_build_object(
      'purchases', (select coalesce(sum(subtotal), 0) from public.purchase_bills where company_id = p_company and status = 'posted' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))),
      'purchases_prev', (select coalesce(sum(subtotal), 0) from public.purchase_bills where company_id = p_company and status = 'posted' and date between pf and pt and (sc is null or coalesce(branch_id = any(sc), false))),
      'paid', (select coalesce(sum(amount), 0) from public.payments where company_id = p_company and direction = 'out' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))),
      'months', coalesce((select jsonb_agg(jsonb_build_object('m', m, 'total', t) order by m) from (select to_char(date, 'YYYY-MM') m, sum(subtotal) t
          from public.purchase_bills where company_id = p_company and status = 'posted' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false)) group by 1) q), '[]'),
      'suppliers', coalesce((select jsonb_agg(jsonb_build_object('name', p.name, 'name_en', p.name_en, 'total', q.t, 'n', q.n) order by q.t desc) from (
          select party_id, sum(subtotal) t, count(*) n from public.purchase_bills where company_id = p_company and status = 'posted' and date between p_from and p_to and (sc is null or coalesce(branch_id = any(sc), false))
           group by 1 order by 2 desc limit 10) q join public.parties p on p.id = q.party_id), '[]'),
      'stock_value', (select coalesce(sum(m.value), 0) from public.stock_moves m where m.company_id = p_company and m.date <= p_to and (wh is null or coalesce(m.warehouse_id = any(wh), false))),
      'low_stock', coalesce((select jsonb_agg(jsonb_build_object('code', i.code, 'name', i.name, 'name_en', i.name_en, 'qty', q.qty, 'reorder', i.reorder_level) order by q.qty) from public.items i
          cross join lateral (select coalesce(sum(m.qty), 0) qty from public.stock_moves m where m.item_id = i.id and (wh is null or coalesce(m.warehouse_id = any(wh), false))) q
         where i.company_id = p_company and i.type = 'stock' and i.reorder_level > 0 and q.qty <= i.reorder_level), '[]'),
      'slow', coalesce((select jsonb_agg(jsonb_build_object('code', i.code, 'name', i.name, 'name_en', i.name_en, 'qty', q.qty, 'value', q.v) order by q.v desc) from public.items i
          cross join lateral (select coalesce(sum(m.qty), 0) qty, coalesce(sum(m.value), 0) v from public.stock_moves m where m.item_id = i.id and (wh is null or coalesce(m.warehouse_id = any(wh), false))) q
         where i.company_id = p_company and i.type = 'stock' and q.qty > 0
           and not exists(select 1 from public.stock_moves m where m.item_id = i.id and (wh is null or coalesce(m.warehouse_id = any(wh), false)) and m.source = 'sale' and m.date between p_from and p_to)), '[]')));
  end if;

  -- ---------- HR ----------
  if hr or exec then
    select count(*) into hc_prev from public.employees where company_id = p_company and hire_date <= pt and (end_date is null or end_date >= pt);
    select count(*) into hc_now from public.employees where company_id = p_company and hire_date <= p_to and (end_date is null or end_date >= p_to);
    r := r || jsonb_build_object('hr', jsonb_build_object(
      'headcount', hc_now, 'headcount_start', hc_prev,
      'joiners', (select count(*) from public.employees where company_id = p_company and hire_date between p_from and p_to),
      'leavers', (select count(*) from public.employees where company_id = p_company and end_date between p_from and p_to),
      'leavers_by_reason', coalesce((select jsonb_object_agg(coalesce(end_reason, 'other'), n) from (select end_reason, count(*) n from public.employees
          where company_id = p_company and end_date between p_from and p_to group by 1) q), '{}'),
      'turnover', case when hc_now + hc_prev > 0 then round((select count(*) from public.employees where company_id = p_company and end_date between p_from and p_to)::numeric
          / ((hc_now + hc_prev) / 2.0) * 100, 1) else 0 end,
      'saudi', (select count(*) from public.employees where company_id = p_company and is_saudi and hire_date <= p_to and (end_date is null or end_date >= p_to)),
      'female', (select count(*) from public.employees where company_id = p_company and gender = 'f' and hire_date <= p_to and (end_date is null or end_date >= p_to)),
      'tenure', (select round(avg((p_to - hire_date) / 365.0), 1) from public.employees where company_id = p_company and hire_date <= p_to and (end_date is null or end_date >= p_to)),
      'leave_days', coalesce((select jsonb_object_agg(sub, d) from (select q.sub, sum(greatest(0, least(q.to_date, p_to) - greatest(q.from_date, p_from) + 1)) d from public.requests q
          where q.company_id = p_company and q.kind = 'leave' and q.status = 'approved' and q.from_date <= p_to and q.to_date >= p_from group by 1) q), '{}'),
      'absent_days', (select coalesce(sum(l.att_absent_days + l.absence_days), 0) from public.payroll_lines l join public.payroll_runs pr on pr.id = l.run_id
          where pr.company_id = p_company and make_date(pr.year, pr.month, 1) between date_trunc('month', p_from) and p_to),
      'late_hours', (select round(coalesce(sum(late_min), 0) / 60.0, 1) from public.attendance where company_id = p_company and day between p_from and p_to),
      'ot_hours', (select round(coalesce(sum(ot_min), 0) / 60.0, 1) from public.attendance where company_id = p_company and day between p_from and p_to)
          + (select coalesce(sum(l.overtime_hours), 0) from public.payroll_lines l join public.payroll_runs pr on pr.id = l.run_id
              where pr.company_id = p_company and make_date(pr.year, pr.month, 1) between date_trunc('month', p_from) and p_to),
      'payroll', (select jsonb_build_object('gross', coalesce(sum(l.gross + l.arrears + l.overtime + l.bonus), 0), 'net', coalesce(sum(l.net), 0),
                    'employer_gosi', coalesce(sum(l.employer_gosi), 0), 'overtime', coalesce(sum(l.overtime), 0), 'deductions', coalesce(sum(l.gross + l.arrears + l.overtime + l.bonus - l.net), 0))
          from public.payroll_lines l join public.payroll_runs pr on pr.id = l.run_id
         where pr.company_id = p_company and make_date(pr.year, pr.month, 1) between date_trunc('month', p_from) and p_to)));
    -- departments
    r := r || jsonb_build_object('departments', coalesce((select jsonb_agg(x order by x->>'name') from (
      select jsonb_build_object('name', coalesce(d.name, '—'), 'name_en', d.name_en,
        'headcount', count(*) filter (where e.hire_date <= p_to and (e.end_date is null or e.end_date >= p_to)),
        'saudi', count(*) filter (where e.is_saudi and e.hire_date <= p_to and (e.end_date is null or e.end_date >= p_to)),
        'leavers', count(*) filter (where e.end_date between p_from and p_to),
        'avg_wage', round(avg(e.basic + e.housing + e.transport) filter (where e.hire_date <= p_to and (e.end_date is null or e.end_date >= p_to)), 2),
        'cost', coalesce(sum((select sum(l.gross + l.arrears + l.overtime + l.bonus + l.employer_gosi) from public.payroll_lines l join public.payroll_runs pr on pr.id = l.run_id
              where l.employee_id = e.id and make_date(pr.year, pr.month, 1) between date_trunc('month', p_from) and p_to)), 0),
        'absent_days', coalesce(sum((select sum(l.att_absent_days + l.absence_days) from public.payroll_lines l join public.payroll_runs pr on pr.id = l.run_id
              where l.employee_id = e.id and make_date(pr.year, pr.month, 1) between date_trunc('month', p_from) and p_to)), 0),
        'late_hours', round(coalesce(sum((select sum(a.late_min) from public.attendance a where a.employee_id = e.id and a.day between p_from and p_to)), 0) / 60.0, 1),
        'ot_hours', round(coalesce(sum((select sum(a.ot_min) from public.attendance a where a.employee_id = e.id and a.day between p_from and p_to)), 0) / 60.0, 1),
        'leave_days', coalesce(sum((select sum(greatest(0, least(q.to_date, p_to) - greatest(q.from_date, p_from) + 1)) from public.requests q
              where q.employee_id = e.id and q.kind = 'leave' and q.status = 'approved' and q.from_date <= p_to and q.to_date >= p_from)), 0)) x
      from public.employees e left join public.departments d on d.id = e.department_id
     where e.company_id = p_company and e.hire_date <= p_to and (e.end_date is null or e.end_date >= p_from)
     group by d.id, d.name, d.name_en) q), '[]'));
  end if;

  -- ---------- a manager's own team ----------
  if me is not null and exists(select 1 from public.employees where company_id = p_company and manager_id = me) then
    r := r || jsonb_build_object('team', coalesce((select jsonb_agg(jsonb_build_object('name', e.full_name, 'name_en', e.full_name_en,
        'present', (select count(*) from public.attendance a where a.employee_id = e.id and a.day between p_from and p_to),
        'late_hours', (select round(coalesce(sum(a.late_min), 0) / 60.0, 1) from public.attendance a where a.employee_id = e.id and a.day between p_from and p_to),
        'ot_hours', (select round(coalesce(sum(a.ot_min), 0) / 60.0, 1) from public.attendance a where a.employee_id = e.id and a.day between p_from and p_to),
        'leave_days', (select coalesce(sum(greatest(0, least(q.to_date, p_to) - greatest(q.from_date, p_from) + 1)), 0) from public.requests q
            where q.employee_id = e.id and q.kind = 'leave' and q.status = 'approved' and q.from_date <= p_to and q.to_date >= p_from),
        'pending', (select count(*) from public.requests q where q.employee_id = e.id and q.status = 'pending')) order by e.full_name)
      from public.employees e where e.company_id = p_company and e.manager_id = me and (e.end_date is null or e.end_date >= p_from)), '[]'));
  end if;
  return r;
end $function$;
