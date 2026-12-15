-- 0263: the medium findings of the full review (2026-12-15) in projects, purchasing and stock.

-- 1. The final claim recovered the down payment only up to its own work (claim_calc: rec := least(rec, this)), and no claim is saved
--    after an approved final one, so an unrecovered down payment stayed in 2170 for ever (revenue short by the same amount). A final
--    claim now covers the whole open down payment; when its work is below it, the user first issues a credit note on the down payment's
--    invoice for the difference (claim_credit, 0125: Dr 2170 / Cr 4200 with the VAT reversed by the note), then approves the final claim
--    (credit notes go by quantity, so the note may be a little below the difference; the final claim recovers what is left).
create or replace function public.claim_calc(p jsonb) returns jsonb language plpgsql immutable as $$
declare k text := p->>'kind'; g numeric := coalesce((p->>'gross_to_date')::numeric, 0); pg numeric := coalesce((p->>'previous_gross')::numeric, 0);
  vr numeric := coalesce((p->>'vat_rate')::numeric, 15); this numeric; rec numeric := 0; net numeric; vat numeric; ret numeric;
  ao numeric := greatest(coalesce((p->>'adv_open')::numeric, 0), 0);
begin
  if k = 'advance' then
    this := round(coalesce((p->>'advance')::numeric, 0), 2);
    if this <= 0 then raise exception 'أدخل مبلغ الدفعة المقدمة'; end if;
    net := this; vat := round(net * vr / 100, 2);
    return jsonb_build_object('this_gross', this, 'advance_recovery', 0, 'net', net, 'vat', vat, 'retention', 0, 'payable', net + vat);
  end if;
  this := round(g - pg, 2);
  if this < 0 then raise exception 'الأعمال المنفذة حتى تاريخه أقل من المستخلصات السابقة'; end if;
  if k = 'final' and ao > this + 0.004 then
    raise exception 'الدفعة المقدمة غير المستردة (%) أكبر من أعمال المستخلص الختامي (%): أصدر إشعارا دائنا على فاتورة الدفعة المقدمة بما لا يقل عن % ثم اعتمد الختامي',
      ao, this, ao - this;
  end if;
  rec := case when k = 'final' then ao else least(ao, round(this * coalesce((p->>'recovery_pct')::numeric, 0) / 100, 2)) end;
  rec := least(rec, this);
  net := this - rec;                                   -- invoiced = work this period − the down payment already invoiced (Example 3)
  vat := round(net * vr / 100, 2);
  ret := round((case when p->>'retention_base' = 'incl' then net + vat else net end) * coalesce((p->>'retention_pct')::numeric, 0) / 100, 2);
  return jsonb_build_object('this_gross', this, 'advance_recovery', rec, 'net', net, 'vat', vat, 'retention', ret, 'payable', net + vat - ret);
end $$;

-- 2. Claims took VAT at 15% always (claim_figures 'vat_rate' 15, claim_approve line 'vat' 15), while 0245 refuses a VAT line for a
--    company without a VAT number: a contractor not registered for VAT could approve no claim. The rate is 0 without a VAT number.
--    (claim_figures and claim_approve as in 0260, only the rate changes.)
CREATE OR REPLACE FUNCTION public.claim_figures(p_project uuid, p_kind text, p_lines jsonb, p_advance numeric, p_except uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p public.projects; g numeric := 0; pg numeric; ao numeric; bad text; vr numeric;
begin
  select * into p from public.projects where id = p_project;
  select case when nullif(btrim(coalesce(vat_no, '')), '') is null then 0 else 15 end into vr from public.companies where id = p.company_id;
  if p_kind <> 'advance' then
    if exists(select 1 from jsonb_array_elements(coalesce(p_lines, '[]')) l group by l->>'boq' having count(*) > 1) then raise exception 'البند مكرر في المستخلص؛ اذكر كل بند مرة واحدة بكميته المنفذة حتى تاريخه'; end if;
    if exists(select 1 from jsonb_array_elements(coalesce(p_lines, '[]')) l where coalesce((l->>'qty')::numeric, -1) < 0) then raise exception 'الكمية المنفذة لا تكون سالبة'; end if;
    if exists(select 1 from jsonb_array_elements(coalesce(p_lines, '[]')) l where not exists(select 1 from public.project_boq b where b.id = (l->>'boq')::uuid and b.project_id = p_project)) then
      raise exception 'بند ليس من بنود عقد هذا المشروع'; end if;
    select b.description into bad from jsonb_array_elements(coalesce(p_lines, '[]')) l join public.project_boq b on b.id = (l->>'boq')::uuid and b.project_id = p_project
     where (l->>'qty')::numeric > b.qty + 0.0005 limit 1;
    if bad is not null then raise exception 'الكمية المنفذة أكبر من كمية العقد في البند: %', bad; end if;
    select coalesce(sum(round((l->>'qty')::numeric * b.rate, 2)), 0) into g from jsonb_array_elements(coalesce(p_lines, '[]')) l
      join public.project_boq b on b.id = (l->>'boq')::uuid and b.project_id = p_project;
  end if;
  select coalesce(sum(this_gross - credited_gross) filter (where kind <> 'advance'), 0),
         coalesce(sum(this_gross - credited_gross) filter (where kind = 'advance'), 0) - coalesce(sum(advance_recovery - credited_recovery), 0)
    into pg, ao from public.project_claims where project_id = p_project and status = 'approved' and id is distinct from p_except;
  return public.claim_calc(jsonb_build_object('kind', p_kind, 'gross_to_date', g, 'previous_gross', pg, 'advance', p_advance, 'adv_open', ao,
           'recovery_pct', p.advance_recovery_pct, 'retention_pct', p.retention_pct, 'retention_base', p.retention_base, 'vat_rate', coalesce(vr, 15)))
         || jsonb_build_object('gross_to_date', g, 'previous_gross', pg, 'adv_open', ao);
end $function$;

create or replace function public.claim_approve(p_id uuid) returns uuid language plpgsql security definer set search_path = public as $$
declare c public.project_claims; p public.projects; f jsonb; itm uuid; iid uuid; cc uuid; vr numeric;
begin
  select * into c from public.project_claims where id = p_id for update;
  if not found then raise exception 'المستخلص غير موجود'; end if;
  select * into p from public.projects where id = c.project_id for update;   -- one approval per project at a time
  perform public.require_fin(c.company_id, 'sales');
  if c.status <> 'draft' then raise exception 'المستخلص معتمد مسبقاً'; end if;
  if c.date > current_date then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  -- figures again, in case an earlier claim was approved meanwhile
  f := public.claim_figures(c.project_id, c.kind, c.lines, c.this_gross, c.id);
  update public.project_claims set gross_to_date = (f->>'gross_to_date')::numeric, previous_gross = (f->>'previous_gross')::numeric, this_gross = (f->>'this_gross')::numeric,
    advance_recovery = (f->>'advance_recovery')::numeric, net = (f->>'net')::numeric, vat = (f->>'vat')::numeric, retention = (f->>'retention')::numeric,
    payable = (f->>'payable')::numeric where id = p_id returning * into c;
  if c.this_gross <= 0 then raise exception 'لا أعمال جديدة في هذا المستخلص'; end if;
  perform public.fin3_accounts(c.company_id);
  cc := public.project_cc(p.id);
  select case when nullif(btrim(coalesce(vat_no, '')), '') is null then 0 else 15 end into vr from public.companies where id = c.company_id;
  if c.net > 0 then
    insert into public.items(company_id, code, name, type, unit) values (c.company_id, 'PRJ-CLM', 'أعمال منفذة — مستخلص مشروع', 'service', 'مستخلص') on conflict (company_id, code) do nothing;
    select id into itm from public.items where company_id = c.company_id and code = 'PRJ-CLM';
    iid := public.post_sales_invoice_wh(c.company_id, jsonb_build_object('party', p.party_id, 'date', c.date, 'cost_center', cc,
      'lines', jsonb_build_array(jsonb_build_object('item', itm, 'qty', 1, 'price', c.net, 'vat', vr)),
      'note', case c.kind when 'advance' then 'دفعة مقدمة' when 'final' then 'المستخلص الختامي' else 'مستخلص جاري' end || ' ' || c.no || ' — ' || p.no || ' ' || p.name
        || case when c.retention > 0 then ' — محتجز ضمان حسن التنفيذ ' || c.retention || ' — المطلوب سداده ' || c.payable else '' end));
  end if;
  -- the down payment is a liability until recovered; recovery recognises it as revenue
  if c.kind = 'advance' then
    perform public.post_journal(c.company_id, c.date, 'دفعة مقدمة ' || c.no || ' — ' || p.no, 'project', p.id,
      jsonb_build_array(jsonb_build_object('a', '4200', 'd', c.net, 'cc', cc), jsonb_build_object('a', '2170', 'c', c.net)));
  elsif c.advance_recovery > 0 then
    perform public.post_journal(c.company_id, c.date, 'استرداد دفعة مقدمة ' || c.no || ' — ' || p.no, 'project', p.id,
      jsonb_build_array(jsonb_build_object('a', '2170', 'd', c.advance_recovery), jsonb_build_object('a', '4200', 'c', c.advance_recovery, 'cc', cc)));
  end if;
  update public.project_claims set status = 'approved', invoice_id = iid, approved_by = auth.uid(), approved_at = now() where id = p_id;
  return iid;
end $$;

-- 3. purchase_decide (0180) read the document's status without a lock and updated by id only: an approval and a rejection at the same
--    moment both succeeded and the last one silently won. The document row is locked before its status is read, so the second decision
--    waits and then sees «not pending».
create or replace function public.purchase_decide(p_kind text, p_id uuid, p_ok boolean, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare cid uuid; mk uuid; st text;
begin
  if p_kind = 'po' then select company_id, created_by, appr into cid, mk, st from public.purchase_orders where id = p_id for update;
  elsif p_kind = 'bill' then select company_id, created_by, appr into cid, mk, st from public.purchase_bills where id = p_id for update;
  else raise exception 'نوع غير معروف'; end if;
  if cid is null or not public.has_role(cid, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if mk = auth.uid() and not public.has_role(cid, array['owner']) then raise exception 'لا تعتمد مستندا أنشأته بنفسك'; end if;
  if st is distinct from 'pending' then raise exception 'المستند ليس بانتظار الاعتماد'; end if;
  if not p_ok and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  perform set_config('waad.appr', '1', true);
  if p_kind = 'po' then update public.purchase_orders set appr = case when p_ok then 'approved' else 'rejected' end, appr_by = auth.uid(), appr_at = now(), appr_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id;
  else update public.purchase_bills set appr = case when p_ok then 'approved' else 'rejected' end, appr_by = auth.uid(), appr_at = now(), appr_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id; end if;
  perform set_config('waad.appr', '', true);
end $$;

-- 4. The warehouse balance check in sm_before (0042) read sum(stock_moves.qty) without a lock: two issues at the same moment each saw
--    the other's move uncommitted and drove the warehouse negative (project issues, adjustments, transfers; 0257 locked only mo_complete).
--    Every move OUT of a warehouse now takes the same per-warehouse lock as mo_complete before checking, so outgoing moves of one
--    warehouse follow one another (moves in, and other warehouses, do not wait). Sales already queue on their invoice number.
create or replace function public.sm_before() returns trigger
language plpgsql security definer set search_path = public as $$
declare w uuid; b text; x date; nm text; whn text;
begin
  if new.warehouse_id is null then
    if new.source = 'sale' then select warehouse_id into w from public.sales_invoices where id = new.source_id;
    elsif new.source = 'purchase' then select warehouse_id into w from public.purchase_bills where id = new.source_id;
    elsif new.source = 'return' then
      select coalesce(si.warehouse_id, pb.warehouse_id) into w from public.credit_notes cn
        left join public.sales_invoices si on si.id = cn.doc_id left join public.purchase_bills pb on pb.id = cn.doc_id where cn.id = new.source_id;
    elsif new.source = 'void' then
      select m.warehouse_id, m.batch, m.expiry into w, b, x from public.stock_moves m
       where m.source_id = new.source_id and m.item_id = new.item_id and m.source <> 'void' and sign(m.qty) = -sign(new.qty) order by m.id desc limit 1;
      new.batch := coalesce(new.batch, b); new.expiry := coalesce(new.expiry, x);
    end if;
    new.warehouse_id := coalesce(w, public.wh_cfg(new.company_id), public.wh_default(new.company_id));
  end if;
  if new.qty < 0 then
    perform pg_advisory_xact_lock(hashtext('stock:' || new.warehouse_id::text));   -- the same key as mo_complete (0257)
    if public.wh_qty(new.item_id, new.warehouse_id) + new.qty < -0.0005 then
      select name into nm from public.items where id = new.item_id; select name into whn from public.warehouses where id = new.warehouse_id;
      raise exception 'الكمية المتوفرة من «%» في «%» % فقط', nm, whn, public.wh_qty(new.item_id, new.warehouse_id);
    end if;
  end if;
  return new;
end $$;

-- 5. project_equipment_post (0181) picked the unposted logs without a lock: two runs at the same moment posted the same logs twice (the
--    second entry_id overwrote the first, leaving an orphan entry). The project is locked first and each log is posted only while unposted.
create or replace function public.project_equipment_post(p_project uuid, p_through date) returns int
language plpgsql security definer set search_path = public as $$
declare c uuid; r record; n int := 0; je uuid;
begin
  select company_id into c from public.projects where id = p_project;
  if c is null then raise exception 'المشروع غير موجود'; end if;
  perform public.require_fin(c, 'je');
  perform 1 from public.projects where id = p_project for update;   -- one run per project at a time
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header)
  values (c, '5250', 'تكلفة المعدات', 'Equipment cost', 'exp', '5000', false) on conflict do nothing;
  perform set_config('waad.eq', '1', true);
  for r in select * from public.project_equipment_logs where project_id = p_project and entry_id is null and date <= p_through and amount > 0 order by date for update loop
    je := public.post_journal(c, r.date, 'تكلفة معدات على المشروع — ' || r.equipment || ' (' || r.hours || ' س)', 'project', r.id,
      jsonb_build_array(jsonb_build_object('a', '5250', 'd', r.amount, 'cc', public.project_cc(p_project)), jsonb_build_object('a', '5250', 'c', r.amount)));
    update public.project_equipment_logs set entry_id = je where id = r.id and entry_id is null; n := n + 1;
  end loop;
  perform set_config('waad.eq', '', true);
  return n;
end $$;

-- 6. project_invoice_hours (0123) summed the unbilled hours without a lock: two calls at the same moment issued two tax invoices for the
--    same hours. The project is locked before the hours are read, so the second call finds them billed.
create or replace function public.project_invoice_hours(p_project uuid, p_through date) returns uuid language plpgsql security definer set search_path = public as $$
declare p public.projects; itm uuid; ls jsonb; iid uuid;
begin
  select * into p from public.projects where id = p_project;
  if not found then raise exception 'المشروع غير موجود'; end if;
  perform public.require_fin(p.company_id, 'sales');
  select * into p from public.projects where id = p_project for update;   -- one invoice run per project at a time
  if p.billing <> 'hourly' then raise exception 'الفوترة بالساعات للمشاريع بالساعة فقط'; end if;
  if p.party_id is null then raise exception 'حدّد عميل المشروع أولاً'; end if;
  insert into public.items(company_id, code, name, type, unit) values (p.company_id, 'PRJ-HRS', 'ساعات عمل على المشاريع', 'service', 'ساعة') on conflict (company_id, code) do nothing;
  select id into itm from public.items where company_id = p.company_id and code = 'PRJ-HRS';
  select jsonb_agg(jsonb_build_object('item', itm, 'qty', x.h, 'price', x.r)) into ls from (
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

-- 7. count_post (0042) booked counted − the balance at posting time, so a sale or issue made after the count was entered was reversed as a
--    count gain (stock that is not there). Which balance the count meant cannot be known once the warehouse moved, so posting now stops
--    when a counted item's balance changed since the sheet was opened, and names it: cancel the count and open a new one with the
--    warehouse's moves paused. (Waiting on the owner: whether to book against the opening balance instead.)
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
    if abs(cur - l.system_qty) > 0.0005 then
      raise exception 'تغيّر رصيد «%» منذ فتح الجرد (من % إلى %)؛ ألغِ الجرد وافتح جردا جديدا بعد إيقاف حركة المستودع حتى لا يُحسب البيع أو الصرف زيادة جرد',
        l.name, l.system_qty, cur;
    end if;
    df := l.counted - cur;
    if l.track_expiry and df > 0 and l.expiry is null then raise exception 'أدخل تاريخ الصلاحية للزيادة في «%»', l.name; end if;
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
