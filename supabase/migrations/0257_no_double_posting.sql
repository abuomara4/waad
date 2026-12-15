-- 0257: two clicks or two people at once must not post twice (security review, 2026-12-15). Each function now locks what it is
-- about to change before it reads it, so the second call waits for the first and then finds the work done. Unchanged otherwise.


-- 1. WAD-03: commissions into a draft payroll
create or replace function public.commission_to_payroll(p_run uuid) returns int
language plpgsql security definer set search_path = public as $$
declare r public.payroll_runs; c record; n int := 0;
begin
  select * into r from public.payroll_runs where id = p_run for update;   -- one transfer per run at a time
  if not found then raise exception 'المسير غير موجود'; end if;
  perform public.require_role(r.company_id, array['hr','admin','owner']);
  if r.status <> 'draft' then raise exception 'المسير معتمد ولا يمكن تعديله'; end if;
  for c in select * from public.commissions where company_id = r.company_id and status = 'approved' and payroll_run_id is null and (year * 12 + month) <= (r.year * 12 + r.month) loop
    continue when not exists(select 1 from public.payroll_lines where run_id = p_run and employee_id = c.employee_id);
    -- claimed first: a commission another run (or a second click) already took is skipped, never added twice
    update public.commissions set status = 'payroll', payroll_run_id = p_run where id = c.id and status = 'approved' and payroll_run_id is null;
    continue when not found;
    update public.payroll_lines set bonus = bonus + c.amount where run_id = p_run and employee_id = c.employee_id;
    perform public.payroll_line_recalc(p_run, c.employee_id);
    n := n + 1;
  end loop;
  return n;
end $$;

-- 2. WAD-05: a payment batch is paid once
create or replace function public.payment_batch_post(p_batch uuid) returns void
language plpgsql security definer set search_path = public as $$
declare pb public.payment_batches; x jsonb; b public.purchase_bills; cnt int := 0; pid uuid;
begin
  select * into pb from public.payment_batches where id = p_batch for update;
  if pb.status <> 'pending' then raise exception 'سبق صرف هذه الدفعة أو البت فيها'; end if;   -- checked under the lock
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

create or replace function public.payment_batch_decide(p_batch uuid, p_ok boolean, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare pb public.payment_batches;
begin
  select * into pb from public.payment_batches where id = p_batch for update;   -- two approvers at once: the second waits, then sees it decided
  if not found or not public.has_role(pb.company_id, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if pb.status <> 'pending' then raise exception 'الدفعة ليست بانتظار الاعتماد'; end if;
  if pb.created_by = (select auth.uid()) then raise exception 'لا يعتمد الدفعة من أعدّها'; end if;
  if p_ok then perform public.payment_batch_post(p_batch);
  else
    if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
    update public.payment_batches set status = 'rejected', reject_note = left(btrim(p_note), 300) where id = p_batch; end if;
  update public.payment_batches set decided_by = (select auth.uid()), decided_at = now() where id = p_batch;
end $$;

-- 3. WAD-06: withholding tax for a month is remitted once
create or replace function public.wht_remit(p_company uuid, p_month date, p_account text, p_date date) returns numeric
language plpgsql security definer set search_path = public as $$
declare ms date := date_trunc('month', p_month)::date; amt numeric; jid uuid; d date := coalesce(p_date, current_date);
begin
  perform public.require_fin(p_company, 'purch');
  if p_account not in (select code from public.accounts where company_id = p_company and parent_code = '1100' and not is_header) then raise exception 'اختر الصندوق أو البنك'; end if;
  -- the month's open rows are locked before they are added up: a second remittance waits, then finds nothing left to pay
  perform 1 from public.wht_records where company_id = p_company and date_trunc('month', date) = ms and remitted_at is null for update;
  select coalesce(sum(tax), 0) into amt from public.wht_records where company_id = p_company and date_trunc('month', date) = ms and remitted_at is null;
  if amt <= 0 then raise exception 'لا توجد ضريبة استقطاع غير مسددة لهذا الشهر'; end if;
  if amt > public.account_balance(p_company, p_account, d) then raise exception 'الرصيد المتاح %', public.account_balance(p_company, p_account, d); end if;
  jid := public.post_journal(p_company, d, 'سداد ضريبة الاستقطاع لشهر ' || to_char(ms, 'YYYY-MM'), 'wht', null,
    jsonb_build_array(jsonb_build_object('a', '2360', 'd', amt), jsonb_build_object('a', p_account, 'c', amt)));
  update public.wht_records set remitted_at = d, remit_entry = jid where company_id = p_company and date_trunc('month', date) = ms and remitted_at is null;
  return amt;
end $$;

-- 4. WAD-21: a pick list deducts its bins once
create or replace function public.pick_confirm(p_pick uuid, p_lines jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare p public.pick_lists; l jsonb; ln public.pick_lines; q numeric; b uuid;
begin
  select * into p from public.pick_lists where id = p_pick for update;   -- one confirmation per list
  if not found or not public.fin_can(p.company_id, 'stock') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p.status <> 'open' then raise exception 'القائمة ليست مفتوحة'; end if;
  -- lists of the same warehouse confirm one after another, so two of them cannot both take the last units of a bin
  perform pg_advisory_xact_lock(hashtext('bins:' || p.warehouse_id::text));
  for l in select * from jsonb_array_elements(coalesce(p_lines, '[]')) loop
    select * into ln from public.pick_lines where id = (l->>'line')::bigint and pick_id = p_pick;
    if not found then raise exception 'سطر غير موجود'; end if;
    q := coalesce((l->>'picked')::numeric, 0); b := coalesce(nullif(l->>'bin', '')::uuid, ln.bin_id);
    if q < 0 or q > ln.qty then raise exception 'الكمية المجهّزة بين صفر والمطلوب'; end if;
    if b is not null and not exists(select 1 from public.stock_bins where id = b and warehouse_id = p.warehouse_id) then raise exception 'الموقع ليس في هذا المستودع'; end if;
    if q > 0 and b is not null then
      if public.bin_qty(b, ln.item_id) < q then raise exception 'الكمية في الموقع % لا تكفي', (select code from public.stock_bins where id = b); end if;
      insert into public.bin_moves(company_id, warehouse_id, item_id, from_bin, to_bin, qty, kind, pick_id) values (p.company_id, p.warehouse_id, ln.item_id, b, null, q, 'pick', p_pick);
    end if;
    update public.pick_lines set picked = q, bin_id = b where id = ln.id;
  end loop;
  if not exists(select 1 from public.pick_lines where pick_id = p_pick and picked > 0) then raise exception 'لم يُجهّز شيء'; end if;
  update public.pick_lists set status = 'picked', picked_at = now() where id = p_pick;
end $$;

-- 5. WAD-04: production orders do not share the same components
create or replace function public.mo_complete(p_id uuid, p_date date default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare o public.production_orders; b public.boms; r record; st record; v numeric; mat numeric := 0; ext numeric; d date := coalesce(p_date, current_date); eid uuid; it public.items;
begin
  select * into o from public.production_orders where id = p_id for update;
  if not found then raise exception 'أمر الإنتاج غير موجود'; end if;
  perform public.require_fin(o.company_id, 'stock');
  if o.status <> 'open' then raise exception 'أمر الإنتاج ليس مفتوحا'; end if;
  -- orders of the same warehouse complete one after another: two cannot both use the same components (the second sees the first's moves)
  perform pg_advisory_xact_lock(hashtext('stock:' || o.warehouse_id::text));
  if d > current_date then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  select * into b from public.boms where company_id = o.company_id and item_id = o.item_id;
  if not found then raise exception 'عرّف مكوّنات الصنف أولا'; end if;
  select * into it from public.items where id = o.item_id;
  for r in select * from public.mo_needs(p_id) loop
    if r.available < r.need then raise exception 'الكمية المتوفرة من «%» في المستودع % والمطلوب %', r.name, r.available, r.need; end if;
    select * into st from public.stock_state(r.item_id);
    v := case when st.qty = r.need then st.value else round(r.need * st.avg_cost, 2) end;
    insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note)
    values (o.company_id, r.item_id, o.warehouse_id, d, -r.need, -v, 'production', o.id, 'صرف لأمر الإنتاج ' || o.no);
    mat := mat + v;
  end loop;
  ext := round(b.extra_cost * o.qty / b.output_qty, 2);
  insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note)
  values (o.company_id, o.item_id, o.warehouse_id, d, o.qty, mat + ext, 'production', o.id, 'إنتاج — أمر ' || o.no);
  if ext > 0 then
    insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header)
    select o.company_id, '5190', 'تكاليف تصنيع محمّلة', 'Manufacturing costs absorbed', 'exp', '5000', false
     where not exists(select 1 from public.accounts where company_id = o.company_id and code = '5190');
    eid := public.post_journal(o.company_id, d, 'تكاليف تصنيع محمّلة — أمر ' || o.no || ' — ' || it.name, 'production', o.id,
      jsonb_build_array(jsonb_build_object('a', '1300', 'd', ext), jsonb_build_object('a', '5190', 'c', ext)));
  end if;
  update public.production_orders set status = 'done', done_on = d, material_cost = mat, extra_cost = ext, total_cost = mat + ext, entry_id = eid where id = p_id;
  return jsonb_build_object('material', mat, 'extra', ext, 'total', mat + ext, 'unit_cost', round((mat + ext) / o.qty, 4));
end $$;

notify pgrst, 'reload schema';
