-- 0370: what the trial company of 500 people found in HR with real, saved records (findings D1 to D32, 2026-12-26).
-- Functions that other migrations also change are patched in place (pg_temp.p70), so whatever they hold by then stays; a line that is no longer
-- there stops the migration. Sources: the Labor Law (site/kb/labor_law.json) and its Implementing Regulation with the model work regulation
-- (hrsd.gov.sa, «اللائحة التنفيذية لنظام العمل وملحقاتها», April 2025); each rule names its article next to the code.
create or replace function pg_temp.p70(p_fn text, p_old text, p_new text) returns void language plpgsql as $$
declare d text; o oid;
begin
  select oid into strict o from pg_proc where pronamespace = 'public'::regnamespace and proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_new in d) > 0 then return; end if;                              -- applied before
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> 1 then raise exception '0370: % does not hold once: %', p_fn, left(p_old, 140); end if;
  execute replace(d, p_old, p_new);
end $$;
-- one more parameter at the end of a function's list, with its patches: the old signature goes, so a call by name never finds two
create or replace function pg_temp.p70sig(p_fn text, p_add text, p_pairs text[]) returns void language plpgsql as $$
declare d text; f text; o oid; i int; sig text;
begin
  select oid into strict o from pg_proc where pronamespace = 'public'::regnamespace and proname = p_fn;
  d := pg_get_functiondef(o); sig := o::regprocedure::text;
  if position(p_add in d) > 0 then return; end if;
  f := regexp_replace(d, '\)\n RETURNS ', ', ' || p_add || E')\n RETURNS ');
  if f = d then raise exception '0370: % has another head', p_fn; end if;
  for i in 1 .. coalesce(array_length(p_pairs, 1), 0) by 2 loop
    if (length(f) - length(replace(f, p_pairs[i], ''))) / length(p_pairs[i]) <> 1 then raise exception '0370: % does not hold once: %', p_fn, left(p_pairs[i], 140); end if;
    f := replace(f, p_pairs[i], p_pairs[i + 1]);
  end loop;
  execute 'drop function ' || sig; execute f;
  select oid::regprocedure::text into strict sig from pg_proc where pronamespace = 'public'::regnamespace and proname = p_fn;
  execute 'revoke all on function ' || sig || ' from public, anon'; execute 'grant execute on function ' || sig || ' to authenticated';
end $$;

/* ================= 1. the final settlement: one sum, and the notice only when it is owed (D1, D2, D3, D8, D16) ================= */
alter table public.final_settlements add column if not exists waived_by text, add column if not exists reopened jsonb not null default '[]',
  add column if not exists open_steps jsonb, add column if not exists open_note text, add column if not exists entry_id uuid,
  add column if not exists marked_on date;                                      -- said to be paid (#/dues) before its entry was posted
alter table public.pay_retro_items add column if not exists settled_fs uuid references public.final_settlements(id) on delete set null;   -- paid inside a settlement
create index if not exists pay_retro_items_fs on public.pay_retro_items(settled_fs) where settled_fs is not null;
alter table public.pay_oc_runs add column if not exists paid_note text;
-- approved refunds and differences nobody has paid: those that wait, and those on a draft his line leaves (his last month) or that comes after it. One on the
-- draft of an earlier month is paid there
create or replace function public.settle_refunds(p_emp uuid, p_end date, p_wage boolean) returns table(id uuid, amount numeric, gosi numeric, gosi_er numeric)
language sql stable security definer set search_path = public as $$
  select i.id, i.amount, i.gosi, i.gosi_er from public.pay_retro_items i left join public.payroll_runs r on r.id = i.settled_run
   where i.employee_id = p_emp and i.status = 'approved' and i.settled_oc is null and i.settled_fs is null
     and (i.settled_run is null or (r.status = 'draft' and (make_date(r.year, r.month, 1) > p_end or (p_wage and make_date(r.year, r.month, 1) = date_trunc('month', p_end)::date)))) $$;
revoke all on function public.settle_refunds(uuid, date, boolean) from public, anon, authenticated;

-- D1. The kind of contract decides. Art. 2 (added by M/44) calls «resignation» the written wish of the worker to end a contract WITH a term, accepted by the
-- employer: Art. 79 bis governs it and it has no notice (notice_days gives 0). A contract WITHOUT a term is ended under Arts. 75 and 76 with 30 days of notice,
-- unless both sides agree on another last day (Art. 74/1, the worker's consent in writing: his own request). Whether they agreed is asked when the request is
-- approved and kept with who decided (payload.notice_deal, resign_notice_set); the settlement follows it and is not saved while the answer is missing and days
-- are owed. The company may also let go of what is owed to it; what is owed to the worker is not waived here (Art. 8).
-- D8. The end of a contract with a term is read from his contract; what HR writes by hand goes first.
select pg_temp.p70sig('settlement_calc', 'p_waived text DEFAULT NULL::text', array[
  'v_non date;', 'v_non date; v_rf jsonb; v_rq public.requests; v_acc jsonb; v_ask boolean := false; v_cea boolean := false;',
  $o$  -- the last month: the days worked up to the end$o$, $n$  -- 0370: how his request ended
  if p_reason = 'resign' then
    select * into v_rq from public.requests q where q.employee_id = p_emp and q.kind = 'resign' and q.status in ('approved','pending') order by q.created_at desc limit 1;
    if v_rq.status = 'approved' and p_end >= coalesce(v_rq.to_date, (v_rq.decided_at at time zone 'Asia/Riyadh')::date, p_end) then
      v_acc := jsonb_build_object('asked', (v_rq.created_at at time zone 'Asia/Riyadh')::date, 'on', coalesce(v_rq.to_date, (v_rq.decided_at at time zone 'Asia/Riyadh')::date),
        'by', (select coalesce(ae.full_name, a.note) from public.request_actions a left join public.members am on am.company_id = e.company_id and am.user_id = a.actor left join public.employees ae on ae.id = am.employee_id
                where a.request_id = v_rq.id and a.action = 'approved' order by a.at desc, a.id desc limit 1), 'deal', v_rq.payload->'notice_deal', 'request', v_rq.id); end if;
  end if;
  p_waived := nullif(left(btrim(coalesce(p_waived, '')), 150), '');
  if p_waived is not null and p_reason <> 'resign' then raise exception 'الإعفاء من مهلة الإشعار لما على العامل فقط: ما يستحقه العامل لا تسقطه المنشأة (م8، م76)'; end if;
  -- the last month: the days worked up to the end$n$,
  $o$  nd := public.notice_days(p_reason, ct.contract_type, ct.monthly_paid);$o$, $n$  nd := public.notice_days(p_reason, ct.contract_type, ct.monthly_paid);$n$,
  $o$  namt := round(x.wage / 30 * short, 2);$o$, $n$  -- agreed at the approval: no notice; refused: Arts. 75 and 76; not answered while days are owed: asked first
  v_ask := v_acc is not null and nd > 0 and short > 0 and p_waived is null and v_acc->'deal'->>'agreed' is null;
  if p_waived is not null or coalesce((v_acc->'deal'->>'agreed')::boolean, false) then short := 0; end if;
  namt := round(x.wage / 30 * short, 2);$n$,
  $o$  tot := x.total + (v_last->>'net')::numeric +$o$, $n$  select jsonb_build_object('amount', coalesce(sum(i.amount), 0), 'gosi', coalesce(sum(i.gosi), 0), 'gosi_er', coalesce(sum(i.gosi_er), 0), 'ids', coalesce(jsonb_agg(i.id order by i.id), '[]')) into v_rf
    from public.settle_refunds(p_emp, p_end, (v_last->>'days')::numeric > 0) i;
  tot := x.total + (v_rf->>'amount')::numeric - (v_rf->>'gosi')::numeric + (v_last->>'net')::numeric +$n$,
  $o$'notice', jsonb_build_object('on', v_non,$o$, $n$'refunds', v_rf, 'end', p_end, 'reason', p_reason, 'contract_end', p_contract_end, 'contract_end_auto', v_cea,
    'notice', jsonb_build_object('accepted', v_acc, 'ask', v_ask, 'basis', case when p_reason <> 'resign' or ct.contract_type is null then null when ct.contract_type = 'fixed' then '79b' when coalesce((v_acc->'deal'->>'agreed')::boolean, false) then '74' else '75' end, 'waived', p_waived, 'on', v_non,$n$,
  $o$'unknown', nd > 0 and v_non is null,$o$, $n$'unknown', nd > 0 and v_non is null and p_waived is null,$n$,
  $o$raise exception 'الموظف خارج فروعك' using errcode = '42501'; end if;$o$, $n$raise exception 'الموظف خارج فروعك' using errcode = '42501'; end if;
  if p_reason = 'noreason' and p_contract_end is null then                     -- 0370: Art. 77, the time left of a contract with a term
    select c.end_date into p_contract_end from public.contracts c where c.employee_id = p_emp and c.start_date <= p_end and c.contract_type = 'fixed' and c.end_date > p_end
      and c.id = (select c2.id from public.contracts c2 where c2.employee_id = p_emp and c2.start_date <= p_end order by (c2.status = 'active') desc, c2.start_date desc limit 1);
    v_cea := p_contract_end is not null;
  end if;$n$]);
do $$ declare d text := (select prosrc from pg_proc where pronamespace = 'public'::regnamespace and proname = 'settlement_save'); a text;
begin
  a := substring(d from 'public\.settlement_calc\(([^)]*)\)');
  if a is null then raise exception '0370: settlement_save does not work the sum out'; end if;
  -- the waiver goes by name: between the last argument of today and it there may be others (0369)
  perform pg_temp.p70sig('settlement_save', 'p_waived text DEFAULT NULL::text', array[
    'public.settlement_calc(' || a || ')', 'public.settlement_calc(' || a || ', p_waived => p_waived)',
    'total = (d->>''grand'')::numeric,', 'total = (d->>''grand'')::numeric, waived_by = nullif(d->''notice''->>''waived'', ''''),',
    'returning id into v;', 'returning id into v;
  update public.final_settlements set waived_by = nullif(d->''notice''->>''waived'', '''') where id = v;',
    '  p_notice_on := coalesce(p_notice_on,', '  if coalesce((d->''notice''->>''ask'')::boolean, false) then raise exception ''حدد أولا: هل اتُّفق مع الموظف على آخر يوم عمل بلا مهلة إشعار؟''; end if;
  p_contract_end := coalesce(p_contract_end, nullif(d->>''contract_end'', '''')::date);
  p_notice_on := coalesce(p_notice_on,']);
end $$;

-- Whoever approves the request answers. Once it is approved the answer is fixed: one not given may still be given; to change one, the owner or an admin reopens it
-- with a reason, and it stays on record. After his last day nothing that lowers what he gets is written without his consent (a «no» makes him owe the notice).
drop function if exists public.resign_notice_set(uuid, boolean);
create or replace function public.resign_notice_set(p_request uuid, p_agreed boolean, p_reason text default null, p_consent boolean default false) returns void
language plpgsql security definer set search_path = public as $$
declare q public.requests; was boolean; v_gone boolean;
begin
  select * into q from public.requests where id = p_request for update;
  if q.id is null or q.kind <> 'resign' or not coalesce((q.status = 'pending' and public.can_act(q, q.route[q.step + 1])) or (public.has_role(q.company_id, array['owner','admin','hr']) and public.hr4_emp_ok(q.company_id, q.employee_id)), false)
     or coalesce(q.employee_id = public.my_employee(q.company_id) and not public.has_role(q.company_id, array['owner']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if q.status not in ('pending', 'approved') then raise exception 'الطلب مغلق'; end if;
  if p_agreed is null then raise exception 'اختر: نعم أو لا'; end if;
  if exists(select 1 from public.final_settlements f where f.employee_id = q.employee_id and f.status in ('approved','paid')) then raise exception 'المخالصة معتمدة: أعد فتحها بسبب أولا'; end if;
  was := (q.payload->'notice_deal'->>'agreed')::boolean; p_reason := nullif(left(btrim(coalesce(p_reason, '')), 500), '');
  if q.status = 'approved' then
    if was = p_agreed then return; end if;
    if was is not null then
      if not coalesce(public.has_role(q.company_id, array['owner','admin']), false) then raise exception 'سُجل الجواب واعتُمد الطلب: يعيد فتحه المالك أو المدير بسبب' using errcode = '42501'; end if;
      if length(coalesce(p_reason, '')) < 5 then raise exception 'اكتب سبب تغيير الجواب'; end if;
    end if;
    v_gone := coalesce((select end_date <= public.riyadh_today() from public.employees where id = q.employee_id), false);
    if not p_agreed and v_gone and (not coalesce(p_consent, false) or length(coalesce(p_reason, '')) < 5) then
      raise exception 'انتهت خدمته: لا يُسجل عليه مقابل المهلة إلا بموافقته الكتابية. أكّد وجودها واكتب مرجعها'; end if;
  end if;
  update public.requests set payload = coalesce(payload, '{}') || jsonb_build_object('notice_deal', jsonb_strip_nulls(jsonb_build_object('agreed', p_agreed, 'by', public.signer_name(q.company_id), 'user', (select auth.uid()), 'at', now(), 'reason', p_reason,
      'consent', case when v_gone and not p_agreed then true end, 'was', case when q.status = 'approved' then q.payload->'notice_deal' end))) where id = p_request;
  insert into public.request_actions(request_id, actor, action, note) values (p_request, (select auth.uid()), 'note', case when p_agreed then 'تم الاتفاق على آخر يوم عمل بلا مهلة إشعار (م74/1)' else 'لم يُتفق على إنهاء بلا مهلة: يُعمل بمهلة الإشعار (م75، م76)' end
    || case when was is not null and q.status = 'approved' then '. غُيّر الجواب بعد الاعتماد' else '' end || case when v_gone and not p_agreed then '. بموافقة الموظف الكتابية' else '' end || coalesce(': ' || p_reason, ''));
end $$;
-- without an agreement the contract without a term runs through the 30 days of Art. 75: his last day is their end, not the day of the approval
select pg_temp.p70('on_request_approved', $o$end_reason = 'resign' where id = r.employee_id;$o$, $n$end_reason = 'resign' where id = r.employee_id;
    if r.payload->'notice_deal'->>'agreed' = 'false' and (select c.contract_type from public.contracts c where c.employee_id = r.employee_id order by (c.status = 'active') desc, c.start_date desc limit 1) = 'indefinite' then   -- 0370
      update public.requests set to_date = greatest(to_date, (r.created_at at time zone 'Asia/Riyadh')::date + 30) where id = p_id;
      update public.employees set end_date = greatest(end_date, (r.created_at at time zone 'Asia/Riyadh')::date + 30) where id = r.employee_id; end if;$n$);

-- D16. Whoever prepared the settlement does not approve it (the owner may), and with an open clearance the approval says why. D3: an approved one is
-- changed only by reopening it, never silently cancelled.
select pg_temp.p70sig('settlement_act', 'p_note text DEFAULT NULL::text', array[
  'declare f public.final_settlements;', 'declare f public.final_settlements; v_open jsonb; v_runs uuid[]; v_run uuid;',
  $o$    if coalesce(p_on, public.riyadh_today()) > public.riyadh_today() then$o$, $n$    if exists(select 1 from public.pay_oc_lines l join public.pay_oc_runs x on x.id = l.run_id where l.employee_id = f.employee_id and x.kind = 'settlement' and x.status <> 'paid') then
      raise exception 'المخالصة في مسير لم يُصرف: سجّل الصرف من المسير فتُسجل مصروفة معه'; end if;
    if coalesce(p_on, public.riyadh_today()) > public.riyadh_today() then$n$,
  $o$    if coalesce((f.data->'notice'->>'required')::int, 0) > 0 and f.data->'notice'->>'given' is null then$o$, $n$    if f.created_by = (select auth.uid()) and not coalesce(public.has_role(f.company_id, array['owner']), false) then
      raise exception 'أنت من أعدّ المخالصة: يعتمدها المالك أو زميل آخر في الموارد البشرية' using errcode = '42501'; end if;
    select jsonb_agg(s.step) into v_open from public.clearance_status(f.employee_id) s where not s.ok and s.step <> 'advance';
    if v_open is not null and length(btrim(coalesce(p_note, ''))) < 5 then raise exception 'إخلاء الطرف غير مكتمل: أكمله أو اكتب سبب الاعتماد قبله'; end if;
    update public.final_settlements set open_steps = v_open, open_note = case when v_open is not null then left(btrim(p_note), 500) end where id = p_id;
    if coalesce((f.data->'notice'->>'required')::int, 0) > 0 and f.data->'notice'->>'given' is null and f.data->'notice'->>'waived' is null then$n$,
  $o$    -- the last month's wage is paid here$o$, $n$    -- 0370: the refunds and differences of the settlement are those still open, and they are paid here only
    perform 1 from public.pay_retro_items where employee_id = f.employee_id and status = 'approved' for update;
    if coalesce(f.data->'refunds'->'ids', '[]') <> (select coalesce(jsonb_agg(i.id order by i.id), '[]') from public.settle_refunds(f.employee_id, f.end_date, f.wage_in) i) then
      raise exception 'تغيّرت المبالغ المستردة للموظف بعد حساب المخالصة: أعد حسابها واحفظها ثم اعتمدها'; end if;
    select array_agg(distinct settled_run) into v_runs from public.pay_retro_items where settled_run is not null and id in (select jsonb_array_elements_text(coalesce(f.data->'refunds'->'ids', '[]'))::uuid);
    update public.pay_retro_items set settled_fs = p_id, settled_run = null where id in (select jsonb_array_elements_text(coalesce(f.data->'refunds'->'ids', '[]'))::uuid);
    -- the last month's wage is paid here$n$,
  $o$approved_at = now() where id = p_id;$o$, $n$approved_at = now() where id = p_id;
    foreach v_run in array coalesce(v_runs, '{}') loop perform public.payroll_line_recalc(v_run, f.employee_id); end loop;$n$,
  $o$    if f.status = 'paid' then raise exception 'المخالصة مصروفة'; end if;$o$, $n$    if f.status = 'paid' then raise exception 'المخالصة مصروفة'; end if;
    if f.status = 'approved' then raise exception 'المخالصة معتمدة: أعد فتحها بسبب أولا'; end if;$n$]);

create or replace function public.settlement_reopen(p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare f public.final_settlements; t text;
begin
  select * into f from public.final_settlements where id = p_id for update;
  if not found or not coalesce(public.has_role(f.company_id, array['owner','admin','hr']), false) or not coalesce(public.hr4_emp_ok(f.company_id, f.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(f.company_id, array['pay'], f.employee_id);
  perform public.not_own_pay(f.company_id, f.employee_id);
  if f.status = 'paid' then raise exception 'المخالصة مصروفة ولا يُعاد فتحها: سوِّ الفرق بمسير خارج الدورة'; end if;
  if f.status <> 'approved' then raise exception 'المخالصة ليست معتمدة'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'اكتب سبب إعادة الفتح'; end if;
  select x.title into t from public.pay_oc_lines l join public.pay_oc_runs x on x.id = l.run_id where l.employee_id = f.employee_id and x.kind = 'settlement' limit 1;
  if t is not null then raise exception 'المخالصة في المسير «%»: احذف بندها منه أولا', t; end if;
  if exists(select 1 from public.signature_requests s where s.employee_id = f.employee_id and s.kind = 'clearance' and s.ref_id = f.id and s.status = 'signed') then
    raise exception 'وقّع الموظف هذه المخالصة: لا يُعاد فتحها. سوِّ الفرق بمسير خارج الدورة'; end if;
  update public.signature_requests set status = 'cancelled' where employee_id = f.employee_id and kind = 'clearance' and ref_id = f.id and status = 'pending';
  delete from public.settle_links where settlement_id = f.id;
  update public.pay_retro_items set settled_fs = null where settled_fs = p_id;
  update public.final_settlements set status = 'draft', approved_by = null, approved_name = null, approved_at = null, open_steps = null, open_note = null,
    reopened = reopened || jsonb_build_array(jsonb_build_object('at', now(), 'by', public.signer_name(f.company_id), 'reason', left(btrim(p_reason), 500), 'total', f.total, 'approved_by', f.approved_name)) where id = p_id;
end $$;

-- the entry of an approved settlement paid without a run: its own total, once, and it is paid with it
create or replace function public.settlement_post(p_id uuid, p_date date, p_dr text, p_cr text, p_again boolean default false) returns uuid
language plpgsql security definer set search_path = public as $$
declare f public.final_settlements; e public.employees; j uuid; o text;
begin
  select * into f from public.final_settlements where id = p_id for update;
  if not found or not coalesce(public.hr4_emp_ok(f.company_id, f.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not coalesce(public.has_role(f.company_id, array['owner','admin','finance']), false) and not coalesce(public.fin_can(f.company_id, 'jepost'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(f.company_id, array['pay'], f.employee_id); perform public.not_own_pay(f.company_id, f.employee_id);
  if f.status = 'draft' then raise exception 'اعتمد المخالصة أولا'; end if;
  -- paid by a mark only (#/dues): its entry may still be posted, once
  if f.entry_id is not null or f.status not in ('approved', 'paid') then raise exception 'المخالصة مصروفة، وقيدها مرحّل'; end if;
  if p_date is null or p_date > public.riyadh_today() then raise exception 'تاريخ الصرف في المستقبل'; end if;
  if exists(select 1 from public.pay_oc_lines l join public.pay_oc_runs x on x.id = l.run_id where l.employee_id = f.employee_id and x.kind = 'settlement') then raise exception 'المخالصة في مسير خارج الدورة، وقيدها يُرحّل منه'; end if;
  if f.total <= 0 then raise exception 'لا يوجد مبلغ يُصرف في المخالصة'; end if;
  select * into e from public.employees where id = f.employee_id;
  select string_agg(x.no, '، ') into o from public.journal_entries x where x.company_id = f.company_id and x.source = 'manual' and x.memo like 'مخالصة نهائية · %(' || e.emp_no || ')' and not exists(select 1 from public.journal_entries y where y.reverses = x.id);
  if o is not null and not coalesce(p_again, false) then raise exception 'يوجد قيد مرحّل بمخالصة هذا الموظف: %. تأكد أنه لغير هذا المبلغ ثم أكد الترحيل', o; end if;   -- posted by hand before 0370
  j := public.post_manual_journal(f.company_id, p_date, 'مخالصة نهائية · ' || e.full_name || ' (' || e.emp_no || ')',
    jsonb_build_array(jsonb_build_object('a', p_dr, 'd', f.total, 'c', 0, 'br', e.branch_id), jsonb_build_object('a', p_cr, 'd', 0, 'c', f.total, 'br', e.branch_id)));
  update public.final_settlements set status = 'paid', paid_on = coalesce(paid_on, p_date), entry_id = j, marked_on = case when f.status = 'paid' then f.paid_on end where id = p_id;
  return j;
end $$;
-- its entry reversed: the settlement is approved and not paid again (unless it had been said to be paid before the entry: the money left), and the record says so
create or replace function public.settlement_unpost() returns trigger language plpgsql security definer set search_path = public as $$
begin
  update public.final_settlements set status = case when marked_on is null then 'approved' else 'paid' end, paid_on = marked_on, entry_id = null,
    reopened = reopened || jsonb_build_array(jsonb_build_object('at', now(), 'by', public.signer_name(company_id), 'reason', 'عُكس قيد صرفها ' || new.no, 'total', total)) where entry_id = new.reverses;
  return null;
end $$;
revoke all on function public.settlement_unpost() from public, anon, authenticated;
create index if not exists final_settlements_entry on public.final_settlements(entry_id) where entry_id is not null;
drop trigger if exists zz_settlement_unpost on public.journal_entries;
create trigger zz_settlement_unpost after insert on public.journal_entries for each row when (new.reverses is not null) execute function public.settlement_unpost();

-- every line of a run of settlements is an approved settlement to the riyal, when it is signed and when it is approved (also runs prepared before 0370)
create or replace function public.pay_oc_settled(p_run uuid) returns void language plpgsql security definer set search_path = public as $$
declare n text;
begin
  if (select kind from public.pay_oc_runs where id = p_run) <> 'settlement' then return; end if;
  perform 1 from public.final_settlements f where f.employee_id in (select employee_id from public.pay_oc_lines where run_id = p_run) and f.status <> 'cancelled' order by f.id for update;
  select string_agg(e.full_name, '، ') into n from public.pay_oc_lines l join public.employees e on e.id = l.employee_id
   where l.run_id = p_run and not exists(select 1 from public.final_settlements f where f.employee_id = l.employee_id and f.status = 'approved' and f.total = l.net);
  if n is not null then raise exception 'بنود لا تساوي مخالصة معتمدة: %. %', n, case when (select status from public.pay_oc_runs where id = p_run) = 'draft' then 'احذفها من المسير وأضف المخالصة المعتمدة' else 'راجع المبلغ، وإن كان صحيحا فاكتب السبب' end; end if;
end $$;
revoke all on function public.pay_oc_settled(uuid) from public, anon, authenticated;
-- a run approved before 0370 was never compared: compared when it is marked paid, and paid as it is only with a written reason
select pg_temp.p70sig('pay_oc_mark_paid', 'p_why text DEFAULT NULL::text', array[
  $o$  if p_account not in$o$, $n$  if length(btrim(coalesce(p_why, ''))) < 5 then perform public.pay_oc_settled(p_run); end if;
  if p_account not in$n$,
  $o$pay_entry_id = je where$o$, $n$pay_entry_id = je, paid_note = left(nullif(btrim(coalesce(p_why, '')), ''), 500) where$n$]);

-- D2. The run pays the approved settlement and nothing else: no reason, no date and no amount of its own.
select pg_temp.p70('pay_oc_set_line', $o$  if r.kind = 'settlement' then
    ps :=$o$, $n$  if r.kind = 'settlement' and coalesce(current_setting('waad.fs_line', true), '') <> p_emp::text then   -- 0370
    raise exception 'مبلغ المخالصة من المخالصة المعتمدة: لتغييره احذف البند وأعد فتح المخالصة بسبب'; end if;
  if r.kind = 'settlement' then
    ps :=$n$),
  pg_temp.p70('pay_oc_fill_final', $o$  v_net := public.pay_oc_set_line(p_run, f.employee_id, 0, 0, 0, ded, 'مخالصة نهائية ' || f.end_date, ps);$o$,
  $n$  perform set_config('waad.fs_line', f.employee_id::text, true);
  v_net := public.pay_oc_set_line(p_run, f.employee_id, 0, 0, 0, ded, 'مخالصة نهائية ' || f.end_date, ps);
  perform set_config('waad.fs_line', '', true);$n$),
  pg_temp.p70('pay_oc_fill_final', $o$where id = p_settlement and company_id = r.company_id;$o$, $n$where id = p_settlement and company_id = r.company_id for update;   -- 0370: one payment, by a run or by an entry$n$),
  pg_temp.p70('pay_oc_fill_final', $o$  if jsonb_array_length(ps) = 0 then$o$, $n$  if coalesce((d->'refunds'->>'amount')::numeric, 0) > 0 then ps := ps || jsonb_build_array(jsonb_build_object('a', '5200', 'amt', (d->'refunds'->>'amount')::numeric, 't', 'مبالغ مستردة وفروقات سابقة')); end if;   -- 0370
  ded := ded + greatest(0, -coalesce((d->'refunds'->>'amount')::numeric, 0)); ge := ge + coalesce((d->'refunds'->>'gosi')::numeric, 0); gr := gr + coalesce((d->'refunds'->>'gosi_er')::numeric, 0);
  if jsonb_array_length(ps) = 0 then$n$),
  pg_temp.p70('pay_retro_take', $o$status = 'approved' and settled_oc is null$o$, $n$status = 'approved' and settled_oc is null and settled_fs is null$n$),
  pg_temp.p70('pay_oc_fill_retro', $o$i.status = 'approved' and i.settled_oc is null$o$, $n$i.status = 'approved' and i.settled_oc is null and i.settled_fs is null$n$),
  -- a refund has no parts of the wage: what the parts do not explain is paid as «other» (its line was zero)
  pg_temp.p70('pay_oc_fill_retro', $o$sum(i.d_other + i.d_overtime) o$o$, $n$sum(i.amount - i.d_basic - i.d_housing) o$n$),
  pg_temp.p70('retro_list', $o$when i.settled_oc is not null then$o$, $n$when i.settled_fs is not null then jsonb_build_object('fs', true) when i.settled_oc is not null then$n$),
  pg_temp.p70('pay_oc_sign', $o$  update public.pay_oc_runs set hr_ok_by$o$, $n$  perform public.pay_oc_settled(p_run);   -- 0370
  update public.pay_oc_runs set hr_ok_by$n$),
  pg_temp.p70('pay_oc_approve', $o$  d := least(coalesce(r.pay_date$o$, $n$  perform public.pay_oc_settled(p_run);   -- 0370
  d := least(coalesce(r.pay_date$n$),
  pg_temp.p70('pay_oc_fill_final', $o$returning pay_oc_lines.net into v_net; end if;$o$, $n$returning pay_oc_lines.net into v_net; end if;
  if v_net <> f.total then raise exception 'صافي البند % لا يساوي المخالصة المعتمدة %: راجع حساباتها قبل الصرف', v_net, f.total; end if;   -- 0370: one sum$n$);
do $$ declare s text;
begin
  for s in select oid::regprocedure::text from pg_proc where pronamespace = 'public'::regnamespace and proname = 'pay_oc_fill_settlement' loop execute 'drop function ' || s; end loop;
end $$;
-- kept under its name for whoever calls it: it now finds the approved settlement; the date, the reason and other deductions are the settlement's own
create function public.pay_oc_fill_settlement(p_run uuid, p_emp uuid, p_end date default null, p_reason text default null, p_deductions numeric default 0, p_event text default null, p_event_on date default null)
returns numeric language plpgsql security definer set search_path = public as $$
declare r public.pay_oc_runs; f public.final_settlements;
begin
  select * into r from public.pay_oc_runs where id = p_run;
  if not found or not coalesce(public.pay_prep_ok(r.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  -- the branch question of 0366 (this function is written whole here): a person of another branch is refused before anything else is said
  if to_regprocedure('public.emps_scope_need(uuid[], boolean)') is not null then perform public.emps_scope_need(array[p_emp]);
  elsif not coalesce(public.emp_branch_ok(r.company_id, p_emp), false) then raise exception 'الموظف خارج فروعك' using errcode = '42501'; end if;
  perform public.fp_need(r.company_id, array['pay'], p_emp);
  if r.kind <> 'settlement' then raise exception 'هذا الإجراء لمسير المخالصات'; end if;
  if not exists(select 1 from public.employees where id = p_emp and company_id = r.company_id) then raise exception 'الموظف غير موجود في المنشأة'; end if;
  select * into f from public.final_settlements where employee_id = p_emp and company_id = r.company_id and status <> 'cancelled';
  if f.id is null or f.status = 'draft' then raise exception 'لا توجد مخالصة معتمدة لهذا الموظف: احسبها واعتمدها من «مكافأة نهاية الخدمة» أولا'; end if;
  if (p_end is not null and p_end <> f.end_date) or (p_reason is not null and p_reason <> f.reason) or coalesce(p_deductions, 0) <> 0 then
    raise exception 'يُصرف المبلغ المعتمد في المخالصة كما هو (% حتى %)', f.total, f.end_date; end if;
  return public.pay_oc_fill_final(p_run, f.id);
end $$;
-- the settlements a run may take
create or replace function public.settlements_to_pay(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.pay_prep_ok(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(p_company, array['pay']);
  return coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'emp', e.id, 'name', e.full_name, 'emp_no', e.emp_no, 'end', f.end_date, 'reason', f.reason, 'total', f.total, 'due_on', f.due_on) order by f.due_on, e.emp_no)
    from public.final_settlements f join public.employees e on e.id = f.employee_id
   where f.company_id = p_company and f.status = 'approved' and (p_company in (select public.unscoped_cos()) or (p_company, e.id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_))
     and not exists(select 1 from public.pay_oc_lines l join public.pay_oc_runs x on x.id = l.run_id where l.employee_id = e.id and x.kind = 'settlement')), '[]'::jsonb);
end $$;

/* D15. Whoever has left cannot sign in: the settlement goes to him by a private link, as an offer to a candidate */
create table if not exists public.settle_links (
  token_hash text primary key check (token_hash ~ '^[0-9a-f]{64}$'), company_id uuid not null references public.companies(id) on delete cascade,
  settlement_id uuid not null references public.final_settlements(id) on delete cascade, employee_id uuid not null references public.employees(id) on delete cascade,
  expires_at timestamptz not null, signed_at timestamptz, created_by uuid default auth.uid(), created_at timestamptz not null default now());
create index if not exists settle_links_fs on public.settle_links(settlement_id);
create index if not exists settle_links_co on public.settle_links(company_id);
create index if not exists settle_links_emp on public.settle_links(employee_id);
alter table public.settle_links enable row level security;
revoke all on public.settle_links from public, anon, authenticated;
drop trigger if exists a0_ro_guard on public.settle_links;
create trigger a0_ro_guard before insert or update or delete on public.settle_links for each row execute function public.ro_guard();

create or replace function public.settlement_link(p_id uuid) returns text
language plpgsql security definer set search_path = public as $$
declare f public.final_settlements; e public.employees; tok text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin
  select * into f from public.final_settlements where id = p_id;
  if not found or not coalesce(public.has_role(f.company_id, array['owner','admin','hr']), false) or not coalesce(public.hr4_emp_ok(f.company_id, f.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(f.company_id, array['pay'], f.employee_id); perform public.not_own_pay(f.company_id, f.employee_id);
  if f.status not in ('approved', 'paid') then raise exception 'اعتمد المخالصة أولا'; end if;
  select * into e from public.employees where id = f.employee_id;
  if exists(select 1 from public.signature_requests where employee_id = e.id and kind = 'clearance' and ref_id = f.id and status = 'signed') then raise exception 'وقّع الموظف هذه المخالصة'; end if;
  delete from public.settle_links where settlement_id = f.id;                     -- one live link: the new one closes the old
  if not exists(select 1 from public.signature_requests where employee_id = e.id and kind = 'clearance' and ref_id = f.id and status = 'pending') then
    insert into public.signature_requests(company_id, employee_id, kind, ref_id, title, body)
    values (f.company_id, e.id, 'clearance', f.id, left('مخالصة نهائية · ' || e.full_name, 200), 'أقر باستلامي جميع مستحقاتي، وإجماليها ' || f.total || ' ريال، وأنه لا توجد لي أي مطالبات أخرى لدى المنشأة. آخر يوم عمل: ' || f.end_date); end if;
  insert into public.settle_links(token_hash, company_id, settlement_id, employee_id, expires_at) values (encode(sha256(convert_to(tok, 'UTF8')), 'hex'), f.company_id, f.id, e.id, now() + interval '30 days');
  return tok;
end $$;
create or replace function public.settle_link_get(p_token text) returns public.settle_links language sql stable security definer set search_path = public as $$
  select * from public.settle_links where p_token ~ '^[0-9a-f]{64}$' and token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex') $$;
-- anon: his settlement and his last payslip, nothing about anybody else
create or replace function public.settle_link_view(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare l public.settle_links; f public.final_settlements; e public.employees; c public.companies; s public.signature_requests;
begin
  l := public.settle_link_get(p_token);
  if l.token_hash is null then return null; end if;
  select * into f from public.final_settlements where id = l.settlement_id;
  if f.status not in ('approved', 'paid') then return null; end if;
  select * into c from public.companies where id = l.company_id; select * into e from public.employees where id = l.employee_id;
  if l.expires_at < now() then return jsonb_build_object('company', c.name, 'company_en', c.name_en, 'expired', true); end if;
  select * into s from public.signature_requests where employee_id = e.id and kind = 'clearance' and ref_id = f.id and status <> 'cancelled' order by created_at desc limit 1;
  return jsonb_build_object('company', c.name, 'company_en', c.name_en, 'logo', c.logo, 'expired', false, 'name', e.full_name, 'name_en', e.full_name_en, 'emp_no', e.emp_no, 'end', f.end_date, 'reason', f.reason,
    'data', (select jsonb_object_agg(k, f.data->k) from unnest(array['wage','years','full_award','fraction','award','leave_days','leave_pay','compensation','comp_hours','comp_pay','advance']) k)
      || jsonb_build_object('last', (f.data->'last') - 'gosi_er' - 'covered', 'notice', jsonb_build_object('side', f.data->'notice'->'side', 'amount', f.data->'notice'->'amount', 'short', f.data->'notice'->'short'), 'tickets', jsonb_build_object('pay', f.data->'tickets'->'pay'), 'refunds', jsonb_build_object('amount', f.data->'refunds'->'amount', 'gosi', f.data->'refunds'->'gosi')), 'total', f.total, 'due_on', f.due_on, 'status', f.status, 'paid_on', f.paid_on, 'text', s.body, 'signed_at', s.signed_at,
    'slip', (select jsonb_build_object('year', r.year, 'month', r.month, 'gross', p.gross, 'arrears', p.arrears, 'overtime', p.overtime, 'bonus', p.bonus, 'gosi', p.gosi, 'net', p.net,
               'ded', round(p.gross + p.arrears + p.overtime + p.bonus - p.gosi - p.net, 2))
               from public.payroll_lines p join public.payroll_runs r on r.id = p.run_id where p.employee_id = e.id and r.status <> 'draft' order by r.year desc, r.month desc limit 1));
end $$;
create or replace function public.settle_link_sign(p_token text, p_name text, p_signature text) returns void
language plpgsql security definer set search_path = public as $$
declare l public.settle_links; f public.final_settlements; n int;
begin
  l := public.settle_link_get(p_token);
  if l.token_hash is null then raise exception 'الرابط غير صالح'; end if;
  if l.expires_at < now() then raise exception 'انتهت صلاحية الرابط'; end if;
  select * into f from public.final_settlements where id = l.settlement_id for update;
  if f.status not in ('approved', 'paid') then raise exception 'المخالصة أُعيد فتحها، انتظر رابطا جديدا من المنشأة'; end if;
  if length(btrim(coalesce(p_name, ''))) < 3 then raise exception 'اكتب اسمك الكامل'; end if;
  if coalesce(p_signature, '') !~ '^data:image/png;base64,[A-Za-z0-9+/=]+$' or length(p_signature) not between 200 and 300000 then raise exception 'وقّع في المربع أولا'; end if;
  update public.signature_requests set status = 'signed', signature = p_signature, signed_at = now(), body = left(coalesce(body, '') || E'\n' || 'وقّعه بالرابط الخاص: ' || left(btrim(p_name), 150), 4000)
   where employee_id = l.employee_id and kind = 'clearance' and ref_id = f.id and status = 'pending';
  get diagnostics n = row_count;
  if n = 0 then raise exception 'سبق توقيع المخالصة'; end if;
  update public.settle_links set signed_at = now() where token_hash = l.token_hash;
end $$;
-- a request to sign inside the system reaches only somebody who can still sign in
select pg_temp.p70('sign_request_create', $o$raise exception 'الموظف غير موجود'; end if;$o$, $n$raise exception 'الموظف غير موجود'; end if;
  if exists(select 1 from public.employees where id = p_emp and end_date < public.riyadh_today()) then raise exception 'انتهت خدمته ولا يستطيع الدخول: أرسل له المخالصة برابط خاص من «مكافأة نهاية الخدمة»'; end if;   -- 0370$n$);

/* ================= 2. an approved business trip is work (D4) =================
   The model work regulation, Art. 24: the assignment runs from leaving the work place to coming back. No punch is asked and none is refused. */
create or replace function public.trip_on(p_emp uuid, p_day date) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.requests where employee_id = p_emp and kind = 'trip' and status = 'approved' and p_day between from_date and to_date) $$;
revoke all on function public.trip_on(uuid, date), public.settle_link_get(text) from public, anon, authenticated;
select pg_temp.p70('att_month', $o$q.kind = 'leave' and q.status = 'approved'$o$, $n$q.kind in ('leave','trip') and q.status = 'approved'$n$),
  pg_temp.p70('absent_dates', $o$q.kind in ('leave','remote')$o$, $n$q.kind in ('leave','remote','trip')$n$),
  pg_temp.p70('absence_count', $o$q.kind = 'leave' and q.status = 'approved'$o$, $n$q.kind in ('leave','trip') and q.status = 'approved'$n$),
  pg_temp.p70('clock', $o$not public.remote_on(me, d)$o$, $n$not public.remote_on(me, d) and not public.trip_on(me, d)$n$),
  pg_temp.p70('clock_offline', $o$not public.remote_on(me, d)$o$, $n$not public.remote_on(me, d) and not public.trip_on(me, d)$n$),
  pg_temp.p70('my_remote_today', 'return public.remote_on(me, public.riyadh_today());', 'return public.remote_on(me, public.riyadh_today()) or public.trip_on(me, public.riyadh_today());'),   -- the phone does not ask where he is
  pg_temp.p70('att_sheet', $o$      when not c.att_enabled or c.att_start is null or dd.d < c.att_start then 'na'$o$, $n$      when exists(select 1 from public.requests tq where tq.employee_id = e.id and tq.kind = 'trip' and tq.status = 'approved' and dd.d between tq.from_date and tq.to_date) then 'trip'   -- 0370
      when not c.att_enabled or c.att_start is null or dd.d < c.att_start then 'na'$n$),
  pg_temp.p70('team_today', $o$then 'off'
                 else 'none' end$o$, $n$then 'off'
                 when exists(select 1 from public.requests tq where tq.employee_id = e.id and tq.kind = 'trip' and tq.status = 'approved' and d between tq.from_date and tq.to_date) then 'trip'   -- 0370
                 else 'none' end$n$),
  pg_temp.p70('flex_week', $o$q.kind = 'leave' and q.status = 'approved'$o$, $n$q.kind in ('leave','trip') and q.status = 'approved'$n$),
  pg_temp.p70('day_att', $o$q.kind in ('leave','remote')$o$, $n$q.kind in ('leave','remote','trip')$n$),
  pg_temp.p70('absence_watch', $o$q.kind in ('leave','remote')$o$, $n$q.kind in ('leave','remote','trip')$n$),
  pg_temp.p70('hr_dashboard', $o$s.status <> 'leave' and s.status <> 'na'$o$, $n$s.status <> 'leave' and s.status <> 'trip' and s.status <> 'na'$n$);
select pg_temp.p70('owner_report_x', $o$q.kind in ('leave','remote') and q.from_date <= t$o$, $n$q.kind in ('leave','remote','trip') and q.from_date <= t$n$);

/* ================= 3. the weekly rest inside a roster (D5) =================
   Art. 104: one rest day a week of at least 24 hours in a row, on full pay, never bought with money. A shift says which days it works; the rotation wrote it on
   every day. Now the other days are rest unless whoever writes the roster asks otherwise (Arts. 105 and 106 have their cases). */
alter table public.shift_roster add column if not exists rest_work boolean not null default false;   -- somebody chose work on the shift's rest day (Arts. 105, 106)
do $$ declare v text; fn text;
begin
  foreach fn in array array['roster_assign', 'team_roster_set'] loop
    v := case fn when 'roster_assign' then 'd' else 'dd' end;
    perform pg_temp.p70sig(fn, 'p_rest boolean DEFAULT true', array[
      'sh := p_shifts[k];', 'sh := p_shifts[k];
      if coalesce(p_rest, true) and sh is not null and not exists(select 1 from public.shifts s where s.id = sh and extract(dow from ' || v || ')::int = any(s.work_days)) then sh := null; end if;   -- 0370',
      'shift_roster(company_id, employee_id, day, shift_id, off) values (p_company, e, ' || v || ', sh, sh is null)', 'shift_roster(company_id, employee_id, day, shift_id, off, rest_work) values (p_company, e, ' || v || ', sh, sh is null, sh is not null and not coalesce(p_rest, true))',
      'off = excluded.off,', 'off = excluded.off, rest_work = excluded.rest_work,']);
  end loop;
end $$;

-- rosters already written: the days outside the shift's own days, in a stretch of seven planned working days or more (a roster made from the
-- department's needs keeps a rest every week and is left alone, and so is a swap both sides agreed)
drop function if exists public.roster_rest_days(uuid);
create or replace function public.roster_rest_days(p_company uuid, p_emps uuid[] default null) returns table(emp uuid, day date, att uuid)
language sql stable security definer set search_path = public as $$
  with w as (select r.employee_id, r.day, r.shift_id, r.rest_work, r.day - (row_number() over (partition by r.employee_id order by r.day))::int g
               from public.shift_roster r where r.company_id = p_company and (p_emps is null or r.employee_id in (select unnest(p_emps))) and not r.off and r.shift_id is not null and r.day >= public.riyadh_today() - 62),
       i as (select employee_id, g from w group by 1, 2 having count(*) >= 7),
       c as materialized (select w.employee_id, w.day from w join i using (employee_id, g) join public.shifts s on s.id = w.shift_id join public.employees e on e.id = w.employee_id
              where not w.rest_work and not (extract(dow from w.day)::int = any(s.work_days)) and (e.end_date is null or e.end_date >= w.day)),
       lk as materialized (select l.employee_id, coalesce(r.att_from, make_date(r.year, r.month, 1)) f, least(coalesce(r.att_to, (make_date(r.year, r.month, 1) + interval '1 month - 1 day')::date),
                coalesce(l.att_through, (r.approved_at at time zone 'Asia/Riyadh')::date, 'infinity'::date)) t      -- as att_day_locked
              from public.payroll_runs r join public.payroll_lines l on l.run_id = r.id where r.company_id = p_company and r.status <> 'draft' and make_date(r.year, r.month, 1) >= public.riyadh_today() - 125)
  select c.employee_id, c.day, a.id from c left join public.attendance a on a.employee_id = c.employee_id and a.day = c.day
   where not exists(select 1 from public.shift_swaps x where x.company_id = p_company and x.day = c.day and x.status = 'approved' and c.employee_id in (x.from_emp, x.to_emp))
     and (c.day >= public.riyadh_today() or not exists(select 1 from lk where lk.employee_id = c.employee_id and c.day between lk.f and lk.t)) $$;
revoke all on function public.roster_rest_days(uuid, uuid[]) from public, anon, authenticated;
-- recorded days that turned out to be rest or a holiday: no lateness, no early leaving, the time without the break is extra for HR to approve (what att_recalc writes
-- for such a day, many at once)
create or replace function public.att_off_days(p_ids uuid[]) returns void language sql security definer set search_path = public as $$
  update public.attendance a set sched_start = null, sched_end = null, late_min = 0, early_min = 0, permit_min = 0, worked_min = m.w, extra_min = m.w, ot_min = least(a.ot_min, m.w)
    from (select x.id, case when x.raw > 300 then x.raw - x.br else x.raw end w from (select b.id, case when b.check_out is null then 0 else floor(extract(epoch from b.check_out - b.check_in) / 60)::int end raw,
             coalesce(s.break_min, (public.employee_shift(b.employee_id)).break_min, 0) br from public.attendance b left join public.shifts s on s.id = b.shift_id where b.id = any(p_ids)) x) m where a.id = m.id $$;
revoke all on function public.att_off_days(uuid[]) from public, anon, authenticated;
create or replace function public.roster_rest_check(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(z order by z->>'emp_no') from (
    select jsonb_build_object('emp', e.id, 'name', e.full_name, 'name_en', e.full_name_en, 'emp_no', e.emp_no, 'days', count(*), 'past', count(*) filter (where d.day < public.riyadh_today() and d.att is null),
             'worked', count(d.att), 'from', min(d.day), 'to', max(d.day)) z
      from public.roster_rest_days(p_company) d join public.employees e on e.id = d.emp
     where (p_company in (select public.unscoped_cos()) or (p_company, e.id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_)) and e.id is distinct from (select public.my_employee(p_company))
     group by e.id, e.full_name, e.full_name_en, e.emp_no) q), '[]'::jsonb);
end $$;
drop trigger if exists audit_roster on public.shift_roster;
create trigger audit_roster after insert or delete or update on public.shift_roster for each row when (coalesce(current_setting('waad.rest_fix', true), '') <> '1') execute function public.audit_trigger();
create or replace function public.roster_rest_fix(p_company uuid, p_emps uuid[]) returns integer
language plpgsql security definer set search_path = public as $$
declare n int; ids uuid[];
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(cardinality(p_emps), 0) = 0 then raise exception 'اختر موظفا واحدا على الأقل'; end if;
  if exists(select 1 from unnest(p_emps) x where not exists(select 1 from public.employees e where e.id = x and e.company_id = p_company
       and (p_company in (select public.unscoped_cos()) or (p_company, e.id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_)))) then raise exception 'الموظف خارج فروعك' using errcode = '42501'; end if;
  if public.my_employee(p_company) = any(p_emps) then perform public.not_own_pay(p_company, public.my_employee(p_company)); end if;
  perform set_config('waad.rest_fix', '1', true);                               -- one line of the change log per person with his days, not one per day
  with d as materialized (select * from public.roster_rest_days(p_company, p_emps)),
       u as (update public.shift_roster r set off = true, shift_id = null, created_by = (select auth.uid()) from d where r.employee_id = d.emp and r.day = d.day returning 1),
       g as (insert into public.audit_log(company_id, actor, action, entity, entity_id, data, via) select p_company, (select auth.uid()), 'update', 'shift_roster', d.emp::text, jsonb_build_object('employee_id', d.emp, 'rest_days', jsonb_agg(d.day order by d.day)), 'app' from d group by d.emp returning 1)
  select (select count(*) from u), array_agg(d.att) filter (where d.att is not null) into n, ids from d;
  perform set_config('waad.rest_fix', '', true);
  if ids is not null then perform public.att_off_days(ids); end if;   -- worked on a rest day (Art. 107/3)
  return n;
end $$;

/* ================= 3b. which day each payroll line took money for, and how much =================
   Money comes back exactly as it was taken: from this record, never worked out again from today's wage or settings, and once (refunded). It is written from the line
   itself each time the draft is worked out (the parts of a line always add up to the line), and stays with the approved payroll. No one reads it directly. */
create table if not exists public.payroll_takes (
  run_id uuid not null references public.payroll_runs(id) on delete cascade, employee_id uuid not null references public.employees(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('unpaid','sick','absent')), day date not null, part numeric(6,4) not null default 1, weight numeric(9,6) not null default 1, amount numeric(12,2) not null,
  refunded numeric(12,2) not null default 0, refunded_part numeric(6,4) not null default 0, primary key (run_id, employee_id, kind, day), check (refunded between 0 and amount and refunded_part between 0 and part));
create index if not exists payroll_takes_emp on public.payroll_takes(employee_id, kind, day);
create index if not exists payroll_takes_co on public.payroll_takes(company_id, kind, day);
alter table public.payroll_takes enable row level security;
revoke all on public.payroll_takes from public, anon, authenticated;
drop trigger if exists a0_ro_guard on public.payroll_takes;
create trigger a0_ro_guard before insert or update or delete on public.payroll_takes for each row execute function public.ro_guard();

-- a line whose days cannot be told exactly gets no record: it is listed for HR (#/retro), never guessed. done_* = HR looked at it; touched = a day in it changed since
create table if not exists public.payroll_takes_gaps (
  run_id uuid not null references public.payroll_runs(id) on delete cascade, employee_id uuid not null references public.employees(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null check (kind in ('unpaid','sick','absent')), days numeric(8,2) not null, amount numeric(12,2) not null, touched timestamptz, done_at timestamptz, done_by text, done_note text, primary key (run_id, employee_id, kind));
create index if not exists payroll_takes_gaps_emp on public.payroll_takes_gaps(employee_id, kind);
create index if not exists payroll_takes_gaps_co on public.payroll_takes_gaps(company_id);
alter table public.payroll_takes_gaps enable row level security;
revoke all on public.payroll_takes_gaps from public, anon, authenticated;
drop trigger if exists a0_ro_guard on public.payroll_takes_gaps;
create trigger a0_ro_guard before insert or update or delete on public.payroll_takes_gaps for each row execute function public.ro_guard();

-- the days of att_month one by one (the same conditions; a test holds the two together). p_asof: as the payrolls before 0370 counted them at that time: a trip was
-- absence, and so was a leave approved later
drop function if exists public.att_month_days(uuid, date, date);
create or replace function public.att_month_days(p_emp uuid, p_ms date, p_me date, p_asof timestamptz default null) returns setof date
language plpgsql stable security definer set search_path = public set plan_cache_mode = force_generic_plan as $$
declare e public.employees; c public.companies; s public.shifts;
begin
  select * into e from public.employees x where x.id = p_emp; select * into c from public.companies x where x.id = e.company_id;
  if not c.att_enabled or e.att_exempt then return; end if;
  s := public.employee_shift(p_emp);
  return query select g::date from generate_series(greatest(p_ms, e.hire_date, coalesce(c.att_start, p_me + 1)), least(p_me, coalesce(e.end_date, p_me), public.riyadh_today() - 1), interval '1 day') g
    left join public.shift_roster r on r.employee_id = p_emp and r.day = g::date
   where case when r.employee_id is not null then not r.off and r.shift_id is not null else s.id is not null and extract(dow from g::date)::int = any(s.work_days) end
     and not exists(select 1 from public.holidays h where h.company_id = e.company_id and h.day = g::date and (h.branch_ids is null or e.branch_id = any(h.branch_ids)))
     and not exists(select 1 from public.attendance a where a.employee_id = p_emp and a.day = g::date)
     and not exists(select 1 from public.requests q where q.employee_id = p_emp and q.kind in ('leave','trip') and q.status = 'approved' and g::date between q.from_date and q.to_date
          and (p_asof is null or (q.kind = 'leave' and (q.decided_at is null or q.decided_at <= p_asof))));
end $$;
-- the sick days that cost something (Art. 117: from the 31st three quarters of the wage, from the 91st none), as sick_deduction
create or replace function public.sick_days_w(p_emp uuid) returns table(day date, w numeric)
language plpgsql stable security definer set search_path = public as $$
declare r record; d date; ws date; idx int := 0;
begin
  for r in select from_date, to_date from public.requests where employee_id = p_emp and kind = 'leave' and sub = 'sick' and status = 'approved' order by from_date loop
    d := r.from_date;
    while d <= r.to_date loop
      if ws is null or d >= (ws + interval '1 year')::date then ws := d; idx := 0; end if;
      idx := idx + 1;
      if idx > 30 and not public.hol_emp(p_emp, d) then day := d; w := case when idx <= 90 then 0.25 else 1 end; return next; end if;
      d := d + 1;
    end loop;
  end loop;
end $$;

-- one kind of one line: its days, their value (what each is worth) and the amount the line really took, shared over them; the parts add up to the line. No day
-- carries more than it is worth. False = the days are not those of the line, and nothing is written. p_capped: the line took less because the wage had run out, so
-- it took it for the first days (the whole wage of a month of 31 days: the 31st cost nothing)
drop function if exists public.payroll_takes_put(uuid, uuid, text, date[], numeric[], numeric[], numeric[], numeric);
create or replace function public.payroll_takes_put(p_run uuid, p_emp uuid, p_kind text, p_days date[], p_parts numeric[], p_values numeric[], p_weights numeric[], p_amount numeric, p_capped boolean) returns boolean
language plpgsql security definer set search_path = public as $$
declare tot numeric := (select sum(x) from unnest(p_values) x); eps numeric := 0.06 + 0.001 * coalesce(cardinality(p_days), 0);
begin
  if tot is null or p_amount > tot + eps or (p_amount < tot - eps and not coalesce(p_capped, false)) then return false; end if;
  insert into public.payroll_takes(run_id, employee_id, company_id, kind, day, part, weight, amount)
  select p_run, p_emp, (select company_id from public.payroll_runs where id = p_run), p_kind, z.d, z.p, z.w, z.nw - lag(z.nw, 1, 0::numeric) over (order by z.i) from (
    select y.*, case when y.i = y.n then p_amount when tot > p_amount + eps then least(p_amount, round(y.cum, 2)) else round(p_amount * y.cum / nullif(tot, 0), 2) end nw
      from (select u.i, u.d, u.p, u.w, sum(u.v) over (order by u.i) cum, count(*) over () n from unnest(p_days, p_parts, p_values, p_weights) with ordinality u(d, p, v, w, i)) y) z
  on conflict (run_id, employee_id, kind, day) do update set part = least(1, public.payroll_takes.part + excluded.part), amount = public.payroll_takes.amount + excluded.amount;
  return true;
end $$;
-- unpaid and sick leave of one line (few people), then the days without a punch of all of them in one statement. p_old: a line worked out before 0370
create or replace function public.payroll_takes_leave(p_run uuid, p_emp uuid) returns void
language plpgsql security definer set search_path = public set plan_cache_mode = force_generic_plan as $$
declare l public.payroll_lines; r public.payroll_runs; e public.employees; ms date; me date; f date; t date; rate numeric; rates numeric[]; ds date[]; ps numeric[]; vs numeric[]; ws numeric[]; own numeric; avail numeric; ok boolean; full_ boolean; v_open numeric;
begin
  select * into l from public.payroll_lines where run_id = p_run and employee_id = p_emp; select * into r from public.payroll_runs where id = p_run; select * into e from public.employees where id = p_emp;
  ms := make_date(r.year, r.month, 1); me := (ms + interval '1 month - 1 day')::date;
  f := greatest(coalesce(r.att_from, ms), e.hire_date); t := least(case when e.end_date between ms and me then me else coalesce(r.att_to, me) end, coalesce(e.end_date, me));
  -- the day of that payroll, from the line itself; a wage changed inside the month: its last wage, as payroll_line_recalc
  rates := array[coalesce(l.gross / nullif(l.paid_days, 0), 0), (select w.rate_gross / 30 from public.wage_month(p_emp, ms, me) w)];
  avail := l.gross + l.arrears - l.retro;
  if l.absence_days + l.absence_prev_days > 0 then
    ok := false;
    -- the days of its own period, then days of closed periods nobody had taken (absence_prev_days, the last one may be a part)
    select array_agg(d order by k, d), array_agg(p order by k, d) into ds, ps from (
      select k, d, least(1, tot - (row_number() over (partition by k order by d) - 1)) p from (
        select 1 k, g::date d, l.absence_days tot from public.requests q cross join lateral generate_series(greatest(q.from_date, f), least(q.to_date, t), interval '1 day') g
         where q.employee_id = p_emp and q.kind = 'leave' and q.sub = 'unpaid' and q.status = 'approved' and q.from_date <= t and q.to_date >= f
        union all
        select 2, x.d, l.absence_prev_days from public.unpaid_open_days(p_emp, case when l.absence_prev_days > 0 then ms end) x(d, w)) z) y where p > 0;
    own := (select count(distinct g::date) from public.requests q cross join lateral generate_series(greatest(q.from_date, f), least(q.to_date, t), interval '1 day') g
             where q.employee_id = p_emp and q.kind = 'leave' and q.sub = 'unpaid' and q.status = 'approved' and q.from_date <= t and q.to_date >= f);
    if l.absence_prev_days > 0 then v_open := (select coalesce(sum(w), 0) from public.unpaid_open_days(p_emp, ms) x(d, w)); end if;
    full_ := l.absence_days > 0 and l.absence_days >= t - f + 1;                  -- the whole month: its whole wage, whatever its length
    if own = l.absence_days and (l.absence_prev_days = 0 or ((l.absence_prev_days = v_open or (l.absence_prev_days < v_open and l.absence >= avail - 0.05))
         and not exists(select 1 from public.payroll_takes_gaps g where g.employee_id = p_emp and g.kind = 'unpaid' and g.run_id <> p_run))) then
      foreach rate in array rates loop
        if full_ then rate := greatest(rate, l.gross / l.absence_days); end if;
        vs := array(select rate * x from unnest(ps) with ordinality u(x, o) order by o); ws := array(select 1::numeric from unnest(ps));
        -- the last part of a day is written with two decimals: its value is what is left of the amount
        own := l.absence - (select sum(x) from unnest(vs) x); if ps[cardinality(ps)] < 1 and abs(own) <= rate * 0.0051 then vs[cardinality(vs)] := vs[cardinality(vs)] + own; end if;
        ok := public.payroll_takes_put(p_run, p_emp, 'unpaid', ds, ps, vs, ws, l.absence, l.absence >= avail - 0.05); exit when ok;
      end loop; end if;
    if not ok and l.absence > 0 then insert into public.payroll_takes_gaps(run_id, employee_id, company_id, kind, days, amount) values (p_run, p_emp, r.company_id, 'unpaid', l.absence_days + l.absence_prev_days, l.absence) on conflict do nothing; end if;
  end if;
  if l.sick_deduction > 0 then
    if l.sick_prev <= 0.05 then l.sick_prev := 0; end if;                         -- halalas left by rounding are no day: they stay with the days of the month
    own := l.sick_deduction - l.sick_prev; ok := own <= 0.05;
    if own > 0.05 then
      foreach rate in array rates loop
        select array_agg(s.day order by s.day), array_agg(1::numeric), array_agg(s.w * rate order by s.day), array_agg(s.w order by s.day) into ds, ps, vs, ws from public.sick_days_w(p_emp) s where s.day between f and t;
        exit when coalesce(cardinality(ds), 0) <> l.sick_days;
        ok := public.payroll_takes_put(p_run, p_emp, 'sick', ds, ps, vs, ws, own, false); exit when ok;
      end loop; end if;
    if ok and l.sick_prev > 0 then
      -- what the days of closed payrolls cost and nobody had taken; the wage may have run out in the middle of a day (its weight is then the part taken)
      select array_agg(z.day order by z.day), array_agg(1::numeric), array_agg(z.w * z.rt order by z.day), array_agg(z.w * least(1, greatest(0, l.sick_prev - z.bef) / nullif(z.w * z.rt, 0)) order by z.day) into ds, ps, vs, ws from (
        select y.*, coalesce(sum(y.w * y.rt) over (order by y.day rows between unbounded preceding and 1 preceding), 0) bef from (
        select distinct on (s.day) s.day, s.w - coalesce(tk.w, 0) w, wm.rate_gross / 30 rt from public.sick_days_w(p_emp) s
          join public.payroll_lines cl on cl.employee_id = p_emp join public.payroll_runs c on c.id = cl.run_id and c.status <> 'draft' and make_date(c.year, c.month, 1) < ms
            and s.day between coalesce(c.att_from, make_date(c.year, c.month, 1)) and coalesce(c.att_to, (make_date(c.year, c.month, 1) + interval '1 month - 1 day')::date)
          cross join lateral public.wage_month(p_emp, make_date(c.year, c.month, 1), (make_date(c.year, c.month, 1) + interval '1 month - 1 day')::date) wm
          left join lateral (select sum(k.weight) w from public.payroll_takes k join public.payroll_runs kr on kr.id = k.run_id and kr.status <> 'draft' where k.employee_id = p_emp and k.kind = 'sick' and k.day = s.day and k.refunded_part < k.part) tk on true
         where s.w > coalesce(tk.w, 0) + 0.0001 order by s.day, c.year, c.month) y) z;
      select array_agg(d order by i), array_agg(p order by i), array_agg(v order by i), array_agg(w order by i) into ds, ps, vs, ws from unnest(ds, ps, vs, ws) with ordinality u(d, p, v, w, i) where w > 0;
      ok := not exists(select 1 from public.payroll_takes_gaps g where g.employee_id = p_emp and g.kind = 'sick' and g.run_id <> p_run)
        and public.payroll_takes_put(p_run, p_emp, 'sick', ds, ps, vs, ws, l.sick_prev, l.absence + l.att_absence + l.sick_deduction >= avail - 0.05); end if;
    if not ok then
      delete from public.payroll_takes where run_id = p_run and employee_id = p_emp and kind = 'sick';
      insert into public.payroll_takes_gaps(run_id, employee_id, company_id, kind, days, amount) values (p_run, p_emp, r.company_id, 'sick', l.sick_days + l.sick_prev_days, l.sick_deduction) on conflict do nothing; end if;
  end if;
end $$;
-- the unpaid days of closed payrolls no closed payroll has taken yet, and how much of each
create or replace function public.unpaid_open_days(p_emp uuid, p_before date) returns table(d date, w numeric)
language sql stable strict security definer set search_path = public as $$
  select x.d, 1 - coalesce(tk.w, 0) from (select distinct g::date d from public.payroll_lines cl join public.payroll_runs c on c.id = cl.run_id join public.employees e on e.id = p_emp
      join public.requests q on q.employee_id = p_emp and q.kind = 'leave' and q.sub = 'unpaid' and q.status = 'approved'
      cross join lateral generate_series(greatest(q.from_date, coalesce(c.att_from, make_date(c.year, c.month, 1)), e.hire_date), least(q.to_date, coalesce(c.att_to, (make_date(c.year, c.month, 1) + interval '1 month - 1 day')::date), coalesce(e.end_date, q.to_date)), interval '1 day') g
     where cl.employee_id = p_emp and c.status <> 'draft' and make_date(c.year, c.month, 1) < p_before) x
    left join lateral (select sum(k.part - k.refunded_part) w from public.payroll_takes k join public.payroll_runs kr on kr.id = k.run_id and kr.status <> 'draft' where k.employee_id = p_emp and k.kind = 'unpaid' and k.day = x.d) tk on true
   where coalesce(tk.w, 0) < 1 $$;
drop function if exists public.payroll_takes_fill(uuid, uuid);
create or replace function public.payroll_takes_fill(p_run uuid, p_emps uuid[], p_old boolean default false) returns void
language plpgsql security definer set search_path = public set plan_cache_mode = force_generic_plan as $$   -- one plan for thousands of calls
declare r public.payroll_runs; x record; ms date; me date; ids uuid[];
begin
  select * into r from public.payroll_runs where id = p_run;
  if r.id is null then return; end if;
  if r.status = 'draft' then                                                   -- a closed payroll's record is written once and stays
    delete from public.payroll_takes where run_id = p_run and employee_id = any(p_emps); delete from public.payroll_takes_gaps where run_id = p_run and employee_id = any(p_emps);
  end if;
  select array_agg(l.employee_id) into ids from public.payroll_lines l where l.run_id = p_run and l.employee_id = any(p_emps) and l.absence_days + l.absence_prev_days + l.sick_days + l.sick_prev_days + l.att_absent_days > 0
     and (r.status = 'draft' or not (exists(select 1 from public.payroll_takes k where k.run_id = p_run and k.employee_id = l.employee_id) or exists(select 1 from public.payroll_takes_gaps k where k.run_id = p_run and k.employee_id = l.employee_id)));
  if ids is null then return; end if;
  for x in select l.employee_id from public.payroll_lines l where l.run_id = p_run and l.employee_id = any(ids) and l.absence_days + l.absence_prev_days + l.sick_days + l.sick_prev_days > 0 loop perform public.payroll_takes_leave(p_run, x.employee_id); end loop;
  -- days without a punch, from the day after the last one an earlier closed payroll counted for him, as payroll_line_recalc
  ms := make_date(r.year, r.month, 1); me := (ms + interval '1 month - 1 day')::date;
  with l as materialized (
    select l.employee_id emp, l.att_absent_days n, l.att_absence amt, coalesce(l.gross / nullif(l.paid_days, 0), 0) rate, l.absence + l.att_absence >= l.gross + l.arrears - l.retro - 0.05 capped,
           least(coalesce(r.att_from, ms), coalesce(pv.thr + 1, coalesce(r.att_from, ms))) lo, coalesce(l.att_through, least(case when e.end_date between ms and me then me else coalesce(r.att_to, me) end, coalesce(e.end_date, me), (r.approved_at at time zone 'Asia/Riyadh')::date - 1)) hi
      from public.payroll_lines l join public.employees e on e.id = l.employee_id
      left join lateral (select max(coalesce(p.att_through, least(coalesce(pr.att_to, (make_date(pr.year, pr.month, 1) + interval '1 month - 1 day')::date), (pr.approved_at at time zone 'Asia/Riyadh')::date))) thr
        from public.payroll_lines p join public.payroll_runs pr on pr.id = p.run_id where p.employee_id = l.employee_id and pr.status <> 'draft' and make_date(pr.year, pr.month, 1) < ms) pv on true
     where l.run_id = p_run and l.employee_id = any(ids) and l.att_absent_days > 0),
  d as materialized (select l.emp, dd as day, row_number() over (partition by l.emp order by dd) i, count(*) over (partition by l.emp) c from l cross join lateral public.att_month_days(l.emp, l.lo, l.hi, case when p_old then coalesce(r.approved_at, now()) end) dd),
  -- the wage of the day: the line's own, or the last wage of a month in which it changed
  m as materialized (select z.*, abs(z.amt - z.n * z.rt) <= 0.02 + 0.001 * z.n even from (
      select l.*, case when abs(l.amt - l.n * l.rate) <= 0.02 + 0.001 * l.n then l.rate else (select w.rate_gross / 30 from public.wage_month(l.emp, ms, me) w) end rt from l) z),
  ok as materialized (select * from m where exists(select 1 from d where d.emp = m.emp and d.c = m.n) and (m.even or (m.capped and m.amt < m.n * m.rt))),
  w as (insert into public.payroll_takes(run_id, employee_id, company_id, kind, day, part, weight, amount)
    select p_run, z.emp, r.company_id, 'absent', z.day, 1, 1, z.nw - lag(z.nw, 1, 0::numeric) over (partition by z.emp order by z.i) from (
      select d.*, case when d.i = d.c then ok.amt when ok.even then round(ok.amt * d.i / d.c, 2) else least(ok.amt, round(ok.rt * d.i, 2)) end nw from d join ok on ok.emp = d.emp) z)
  insert into public.payroll_takes_gaps(run_id, employee_id, company_id, kind, days, amount) select p_run, m.emp, r.company_id, 'absent', m.n, m.amt from m where m.amt > 0 and not exists(select 1 from ok where ok.emp = m.emp) on conflict do nothing;
end $$;
-- written once for the lines each call works out, in one statement (waad.takes_off), and for a line worked out alone
select pg_temp.p70('payroll_line_recalc', $o$  gp := gp + arr + pxr.amount;$o$, $n$  if coalesce(current_setting('waad.takes_off', true), '') <> p_run::text then perform public.payroll_takes_fill(p_run, array[p_emp]); end if;   -- 0370: the record of what is taken, day by day
  gp := gp + arr + pxr.amount;$n$),
  pg_temp.p70('payroll_prepare', 'declare rid uuid;', $n$declare v_done uuid[] := '{}'; rid uuid;$n$),
  pg_temp.p70('payroll_prepare', $o$  for e in select employee_id from public.payroll_lines where run_id = rid order by employee_id limit 400 loop$o$, $n$  perform set_config('waad.takes_off', rid::text, true);   -- 0370: the record of the 400 is written after them
  for e in select employee_id from public.payroll_lines where run_id = rid order by employee_id limit 400 loop$n$),
  pg_temp.p70('payroll_prepare', $o$    update public.payroll_lines set calc_pending = false where run_id = rid and employee_id = e.employee_id;
$o$, $n$    v_done := v_done || e.employee_id;
$n$),
  pg_temp.p70('payroll_prepare', $o$  end loop;
  update public.payroll_runs set prepared_by$o$, $n$  end loop;
  perform set_config('waad.takes_off', '', true);
  update public.payroll_lines set calc_pending = false where run_id = rid and employee_id = any(v_done);
  perform public.payroll_takes_fill(rid, v_done);
  update public.payroll_runs set prepared_by$n$),
  pg_temp.p70('payroll_prepare_continue', $o$declare r public.payroll_runs; e record; n integer;$o$, $n$declare r public.payroll_runs; e record; n integer; v_done uuid[] := '{}';$n$),
  pg_temp.p70('payroll_prepare_continue', $o$  for e in select employee_id from public.payroll_lines where run_id = p_run and calc_pending$o$, $n$  perform set_config('waad.takes_off', p_run::text, true);   -- 0370
  for e in select employee_id from public.payroll_lines where run_id = p_run and calc_pending$n$),
  pg_temp.p70('payroll_prepare_continue', $o$    perform public.payroll_line_recalc(p_run, e.employee_id);
    update public.payroll_lines set calc_pending = false where run_id = p_run and employee_id = e.employee_id;$o$, $n$    perform public.payroll_line_recalc(p_run, e.employee_id); v_done := v_done || e.employee_id;$n$),
  pg_temp.p70('payroll_prepare_continue', $o$  end loop;
  select count(*) into n$o$, $n$  end loop;
  perform set_config('waad.takes_off', '', true); update public.payroll_lines set calc_pending = false where run_id = p_run and employee_id = any(v_done);
  perform public.payroll_takes_fill(p_run, v_done);
  select count(*) into n$n$);

-- the payrolls already closed: their record is written from the lines as they stand, oldest first, with the days as those payrolls counted them
do $$ declare x record; begin
  for x in select r.id, array_agg(l.employee_id) ids from public.payroll_lines l join public.payroll_runs r on r.id = l.run_id
            where l.absence_days + l.absence_prev_days + l.sick_days + l.sick_prev_days + l.att_absent_days > 0 and not exists(select 1 from public.payroll_takes k where k.run_id = l.run_id and k.employee_id = l.employee_id)
              and not exists(select 1 from public.payroll_takes_gaps k where k.run_id = l.run_id and k.employee_id = l.employee_id)
            group by r.id order by r.year, r.month, (r.status = 'draft') loop
    perform public.payroll_takes_fill(x.id, x.ids, true); end loop;
end $$;

-- a line that leaves a draft gives up what was waiting on it: refunds and differences wait again for whoever pays them, and its record goes
create or replace function public.payroll_line_left() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if exists(select 1 from public.payroll_runs where id = old.run_id and status = 'draft') then
    update public.pay_retro_items set settled_run = null where settled_run = old.run_id and employee_id = old.employee_id;
    delete from public.payroll_takes where run_id = old.run_id and employee_id = old.employee_id; delete from public.payroll_takes_gaps where run_id = old.run_id and employee_id = old.employee_id;
  end if;
  return null;
end $$;
drop trigger if exists zz_line_left on public.payroll_lines;
create trigger zz_line_left after delete on public.payroll_lines for each row execute function public.payroll_line_left();
-- those already waiting on a draft that has no line of his
update public.pay_retro_items i set settled_run = null where i.settled_run in (select id from public.payroll_runs where status = 'draft') and not exists(select 1 from public.payroll_lines l where l.run_id = i.settled_run and l.employee_id = i.employee_id);

-- gives back what closed payrolls took for these days, once: an approved item per payroll, paid with the next one. Returns the number of days
create or replace function public.payroll_give_back(p_kind text, p_emps uuid[], p_from date, p_to date, p_note text) returns numeric
language plpgsql security definer set search_path = public as $$
declare n numeric;
begin
  with t as materialized (select k.* from public.payroll_takes k join public.payroll_runs r on r.id = k.run_id and r.status <> 'draft'
               where k.employee_id = any(p_emps) and k.kind = p_kind and k.day between p_from and p_to and k.refunded_part < k.part for update of k),
       u as (update public.payroll_takes k set refunded = k.amount, refunded_part = k.part from t where k.run_id = t.run_id and k.employee_id = t.employee_id and k.kind = t.kind and k.day = t.day returning 1),
       i as (insert into public.pay_retro_items(company_id, employee_id, source_run, year, month, d_basic, d_housing, d_other, d_overtime, amount, gosi, gosi_er, status, note, decided_by, decided_at)   -- its parts stay 0: no change of the wage of that month
             select t.company_id, t.employee_id, t.run_id, r.year, r.month, 0, 0, 0, 0, sum(t.amount - t.refunded), 0, 0, 'approved', p_note, (select auth.uid()), now() from t join public.payroll_runs r on r.id = t.run_id
              group by t.company_id, t.employee_id, t.run_id, r.year, r.month having sum(t.amount - t.refunded) > 0 returning 1)
  select coalesce(sum(t.part - t.refunded_part), 0) into n from t;
  update public.payroll_takes_gaps g set touched = now(), done_at = null from public.payroll_runs r where r.id = g.run_id and g.employee_id = any(p_emps) and g.kind = p_kind and r.status <> 'draft'   -- HR looks at it again
     and coalesce(r.att_from, make_date(r.year, r.month, 1)) - case when p_kind = 'unpaid' then 62 else 0 end <= p_to and coalesce(r.att_to, (make_date(r.year, r.month, 1) + interval '1 month - 1 day')::date) >= p_from;
  return n;
end $$;
-- sick days: one leave less may also bring later days back under the thirty or the ninety, so each day taken is compared with what it costs now
create or replace function public.sick_give_back(p_emp uuid, p_note text) returns numeric
language plpgsql security definer set search_path = public as $$
declare x record; back numeric; n numeric := 0; m jsonb := '{}';
begin
  perform 1 from public.payroll_takes where employee_id = p_emp and kind = 'sick' for update;
  update public.payroll_takes_gaps g set touched = now(), done_at = null from public.payroll_runs r where r.id = g.run_id and g.employee_id = p_emp and g.kind = 'sick' and r.status <> 'draft';
  -- a day taken in two parts keeps what it costs now from the first one on
  for x in select * from (select k.*, greatest(0, coalesce(s.w, 0) - coalesce(sum(k.weight) over (partition by k.day order by r.year, r.month rows between unbounded preceding and 1 preceding), 0)) w1
              from public.payroll_takes k join public.payroll_runs r on r.id = k.run_id and r.status <> 'draft' left join public.sick_days_w(p_emp) s on s.day = k.day
             where k.employee_id = p_emp and k.kind = 'sick' and k.refunded_part < k.part) z where z.weight > z.w1 + 0.0001 order by z.day loop
    back := round((x.amount - x.refunded) * (x.weight - x.w1) / x.weight, 2); if x.w1 = 0 then n := n + x.part; end if;
    update public.payroll_takes set refunded = refunded + back, weight = greatest(x.w1, 0), refunded_part = case when x.w1 = 0 then part else refunded_part end where run_id = x.run_id and employee_id = p_emp and kind = 'sick' and day = x.day;
    m := m || jsonb_build_object(x.run_id::text, coalesce((m->>x.run_id::text)::numeric, 0) + back);
  end loop;
  insert into public.pay_retro_items(company_id, employee_id, source_run, year, month, d_basic, d_housing, d_other, d_overtime, amount, gosi, gosi_er, status, note, decided_by, decided_at)
    select r.company_id, p_emp, r.id, r.year, r.month, 0, 0, 0, 0, v.value::numeric, 0, 0, 'approved', p_note, (select auth.uid()), now() from jsonb_each_text(m) v join public.payroll_runs r on r.id = v.key::uuid where v.value::numeric > 0;
  return n;
end $$;
-- what was given back is not counted as taken any more
select pg_temp.p70('sick_undeducted', $o$  return query select greatest(0, od - dd), greatest(0, oa - da);$o$, $n$  select dd - coalesce(sum(k.refunded_part), 0), da - coalesce(sum(k.refunded), 0) into dd, da from public.payroll_takes k join public.payroll_runs r on r.id = k.run_id   -- 0370
   where k.employee_id = p_emp and k.kind = 'sick' and r.status <> 'draft' and make_date(r.year, r.month, 1) < p_before;
  return query select greatest(0, od - dd), greatest(0, oa - da);$n$),
  pg_temp.p70('unpaid_leave_undeducted', $o$select sum(done) from closed), 0))$o$, $n$select sum(done) from closed), 0)
    + coalesce((select sum(k.refunded_part) from public.payroll_takes k join public.payroll_runs r on r.id = k.run_id where k.employee_id = p_emp and k.kind = 'unpaid' and r.status <> 'draft' and make_date(r.year, r.month, 1) < p_before), 0))$n$);

-- M5. A trip or a leave approved after the payroll had taken its days as absence: the absence comes back (an unpaid leave is then taken as leave, once)
create or replace function public.absent_excused() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and old.status = 'approved' then return null; end if;
  if new.from_date is not null and new.to_date is not null then perform public.payroll_give_back('absent', array[new.employee_id], new.from_date, new.to_date, 'رد حسم غياب عن أيام ' || case new.kind when 'trip' then 'رحلة عمل معتمدة' else 'إجازة معتمدة' end); end if;
  return null;
end $$;
drop trigger if exists zz_absent_excused on public.requests;
create trigger zz_absent_excused after insert or update of status on public.requests for each row when (new.kind in ('trip','leave') and new.status = 'approved') execute function public.absent_excused();
-- those approved before this migration wait for HR's word: how many days and how much, then one press
create or replace function public.trips_taken(p_company uuid, p_apply boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x record; r jsonb := '[]';
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(p_company, array['pay']);
  for x in select e.id, e.full_name, e.emp_no, sum(k.part - k.refunded_part) n, sum(k.amount - k.refunded) a, min(k.day) f, max(k.day) t, array_agg(k.day) ds from public.payroll_takes k join public.payroll_runs pr on pr.id = k.run_id and pr.status <> 'draft' join public.employees e on e.id = k.employee_id
            where k.company_id = p_company and k.kind = 'absent' and k.refunded_part < k.part and exists(select 1 from public.requests q where q.employee_id = e.id and q.kind in ('trip','leave') and q.status = 'approved' and k.day between q.from_date and q.to_date)
              and (p_company in (select public.unscoped_cos()) or (p_company, e.id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_)) and e.id is distinct from (select case when public.has_role(p_company, array['owner']) then null else public.my_employee(p_company) end)
            group by e.id, e.full_name, e.emp_no order by e.emp_no loop
    r := r || jsonb_build_object('emp', x.id, 'name', x.full_name, 'emp_no', x.emp_no, 'days', x.n, 'amount', x.a, 'from', x.f, 'to', x.t);
    if p_apply then perform public.payroll_give_back('absent', array[x.id], d, d, 'رد حسم غياب عن أيام رحلة أو إجازة معتمدة') from unnest(x.ds) d; end if;
  end loop;
  return r;
end $$;
-- the lines whose days could not be told exactly: HR settles them by hand and says so (p_emp with a note)
create or replace function public.payroll_gaps(p_company uuid, p_emp uuid default null, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(p_company, array['pay'], p_emp);
  if p_emp is not null then
    if not coalesce(public.hr4_emp_ok(p_company, p_emp), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
    perform public.not_own_pay(p_company, p_emp);
    if length(btrim(coalesce(p_note, ''))) < 5 then raise exception 'اكتب نتيجة المراجعة'; end if;
    update public.payroll_takes_gaps g set done_at = now(), done_by = public.signer_name(p_company), done_note = left(btrim(p_note), 500) from public.payroll_runs r where r.id = g.run_id and r.status <> 'draft' and g.company_id = p_company and g.employee_id = p_emp and g.done_at is null;
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('emp', z.id, 'name', z.full_name, 'emp_no', z.emp_no, 'touched', z.t, 'lines', z.ls) order by z.t desc, z.emp_no) from (
    select e.id, e.full_name, e.emp_no, bool_or(g.touched is not null) t, jsonb_agg(jsonb_build_object('year', r.year, 'month', r.month, 'kind', g.kind, 'days', g.days, 'amount', g.amount) order by r.year, r.month, g.kind) ls
      from public.payroll_takes_gaps g join public.payroll_runs r on r.id = g.run_id and r.status <> 'draft' join public.employees e on e.id = g.employee_id
     where g.company_id = p_company and g.done_at is null and (p_company in (select public.unscoped_cos()) or (p_company, e.id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_))
       and e.id is distinct from (select case when public.has_role(p_company, array['owner']) then null else public.my_employee(p_company) end)
     group by e.id, e.full_name, e.emp_no) z), '[]'::jsonb);
end $$;
revoke all on function public.payroll_gaps(uuid, uuid, text) from public, anon; grant execute on function public.payroll_gaps(uuid, uuid, text) to authenticated;
revoke all on function public.trips_taken(uuid, boolean) from public, anon; grant execute on function public.trips_taken(uuid, boolean) to authenticated;
revoke all on function public.att_month_days(uuid, date, date, timestamptz), public.sick_days_w(uuid), public.payroll_takes_put(uuid, uuid, text, date[], numeric[], numeric[], numeric[], numeric, boolean), public.payroll_takes_leave(uuid, uuid), public.unpaid_open_days(uuid, date), public.payroll_line_left(), public.payroll_takes_fill(uuid, uuid[], boolean),
  public.payroll_give_back(text, uuid[], date, date, text), public.sick_give_back(uuid, text), public.absent_excused() from public, anon, authenticated;

/* ================= 4. the minutes of a day (D11, D12, D13, D29) ================= */
-- D13. The nursing hour, Art. 154 and Art. 31 of the Implementing Regulation: one paid hour a day for 24 months from the birth, on top of the ordinary breaks,
-- counted as work. Without a nursery at work she chooses the start or the end of the day; with one, a break inside it. She tells the employer in writing.
create table if not exists public.nursing_hours (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade, employee_id uuid not null references public.employees(id) on delete cascade,
  birth_on date not null, from_date date not null, to_date date not null, at text not null check (at in ('start','end','inside')), note text check (length(note) <= 300),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), check (to_date >= from_date and to_date <= birth_on + 732));
create index if not exists nursing_hours_emp on public.nursing_hours(employee_id, from_date);
create index if not exists nursing_hours_co on public.nursing_hours(company_id);
alter table public.nursing_hours enable row level security;
revoke all on public.nursing_hours from public, anon, authenticated;
grant select on public.nursing_hours to authenticated;
drop policy if exists nursing_read on public.nursing_hours;
create policy nursing_read on public.nursing_hours for select to authenticated using (employee_id in (select public.my_emp_ids())
  or (company_id in (select public.role_cos(array['owner','admin','hr'])) and (company_id in (select public.unscoped_cos()) or (company_id, employee_id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_))));
drop trigger if exists a0_ro_guard on public.nursing_hours;
create trigger a0_ro_guard before insert or update or delete on public.nursing_hours for each row execute function public.ro_guard();
drop trigger if exists audit_nursing_hours on public.nursing_hours;
create trigger audit_nursing_hours after insert or update or delete on public.nursing_hours for each row execute function public.audit_trigger();

create or replace function public.nursing_at(p_emp uuid, p_day date) returns text
language sql stable security definer set search_path = public as $$
  select at from public.nursing_hours where employee_id = p_emp and p_day between from_date and to_date order by created_at desc limit 1 $$;
revoke all on function public.nursing_at(uuid, date) from public, anon, authenticated;

select pg_temp.p70('att_recalc', 'rmd boolean; nlen interval;', 'rmd boolean; nlen interval; ne interval := interval ''0'';');
select pg_temp.p70('att_recalc', $o$  if workday then
    if a.check_in > ss$o$, $n$  if workday and s.id is not null then                                              -- 0370: the nursing hour is work: she may come one hour later or leave one hour earlier
    case public.nursing_at(a.employee_id, a.day) when 'start' then ss := least(ss + interval '1 hour', se); when 'end' then ne := interval '1 hour'; else null; end case;
  end if;
  if workday then
    if a.check_in > ss$n$),
  pg_temp.p70('att_recalc', $o$if a.check_out is not null and a.check_out < se then early := ceil(extract(epoch from se - a.check_out) / 60); end if;$o$,
    -- D29: never earlier than the whole shift
    $n$if a.check_out is not null and a.check_out < se - ne then early := least(ceil(extract(epoch from se - ne - a.check_out) / 60), ceil(extract(epoch from se - ne - ss) / 60))::int; end if;$n$),
  -- D12: the break of Art. 101 is not work on a rest day or a holiday either
  pg_temp.p70('att_recalc', $o$  else
    extra := worked;$o$, $n$  else
    if worked > 300 then worked := worked - coalesce(s.break_min, (public.employee_shift(a.employee_id)).break_min, 0); end if;   -- 0370
    extra := worked;$n$);

-- M7: flexible hours: an hour less is asked of her, and the fixed part of the day opens later or closes earlier. Extra time is still counted from the full day
select pg_temp.p70('attendance_flex', 'pm int := 0; cl int; ce int;', 'pm int := 0; nh text; full_req int; cl int; ce int;'),
  pg_temp.p70('attendance_flex', '  if s.core_start is not null and new.check_in >', '  full_req := req; nh := public.nursing_at(new.employee_id, new.day);                 -- 0370
  if nh in (''start'', ''end'') then req := greatest(0, req - 60); end if;
  if nh = ''start'' and s.core_start is not null then s.core_start := s.core_start + interval ''1 hour''; end if;
  if nh = ''end'' and s.core_end is not null then s.core_end := s.core_end - interval ''1 hour''; end if;
  if s.core_start is not null and new.check_in >'),
  pg_temp.p70('attendance_flex', 'extra := greatest(0, new.worked_min - req);', 'extra := greatest(0, new.worked_min - full_req);');

-- she sets it herself (a right she tells the employer about); HR may set it for her. The days already recorded follow.
create or replace function public.nursing_set(p_company uuid, p_emp uuid, p_birth date, p_from date, p_at text, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); hr boolean := coalesce(public.has_role(p_company, array['owner','admin','hr']), false); e public.employees; v uuid; t date; r record;
begin
  p_emp := coalesce(p_emp, me);
  select * into e from public.employees where id = p_emp and company_id = p_company;
  if e.id is null or not (coalesce(p_emp = me, false) or (hr and coalesce(public.hr4_emp_ok(p_company, p_emp), false))) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if e.gender is distinct from 'f' then raise exception 'ساعة الرضاعة للعاملة بعد الوضع (م154)'; end if;
  if e.end_date < public.riyadh_today() then raise exception 'انتهت الخدمة'; end if;
  if p_at is null or p_at not in ('start','end','inside') then raise exception 'اختر وقت الساعة: أول الدوام أو آخره أو خلاله'; end if;
  if p_birth is null or p_birth > public.riyadh_today() then raise exception 'اكتب تاريخ الوضع'; end if;
  t := (p_birth + interval '24 months')::date - 1;
  if t < public.riyadh_today() then raise exception 'ساعة الرضاعة لمدة 24 شهرا من تاريخ الوضع، وانتهت في %', t; end if;
  p_from := coalesce(p_from, public.riyadh_today());
  if p_from < p_birth or p_from > t then raise exception 'تاريخ البداية بين الوضع و%', t; end if;
  if p_from < public.riyadh_today() - 31 or (p_from < public.riyadh_today() and not hr) then raise exception 'تبدأ من اليوم، وتسجل الموارد البشرية ما قبله حتى 31 يوما'; end if;
  delete from public.nursing_hours where employee_id = p_emp and from_date >= p_from;
  update public.nursing_hours set to_date = p_from - 1 where employee_id = p_emp and to_date >= p_from;
  insert into public.nursing_hours(company_id, employee_id, birth_on, from_date, to_date, at, note) values (p_company, p_emp, p_birth, p_from, t, p_at, nullif(left(btrim(p_note), 300), '')) returning id into v;
  for r in select a.id, a.day from public.attendance a where a.employee_id = p_emp and a.day >= p_from loop if not public.att_day_locked(p_emp, r.day) then perform public.att_recalc(r.id); end if; end loop;
  return v;
end $$;
create or replace function public.nursing_end(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare n public.nursing_hours;
begin
  select * into n from public.nursing_hours where id = p_id for update;
  if n.id is null or not (coalesce(n.employee_id = public.my_employee(n.company_id), false) or (coalesce(public.has_role(n.company_id, array['owner','admin','hr']), false) and coalesce(public.hr4_emp_ok(n.company_id, n.employee_id), false))) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if n.from_date >= public.riyadh_today() then delete from public.nursing_hours where id = p_id;
  else update public.nursing_hours set to_date = least(to_date, public.riyadh_today() - 1) where id = p_id; end if;
end $$;

-- D11. A holiday announced late, moved or taken back: the days already recorded follow (except those an approved payroll closed), and each annual leave over it
-- changes by that one day, only when the leave had counted it (Implementing Regulation, Art. 24: the annual leave is extended by the days of the holiday).
-- Whether it had is read from the leave's own number, not from today's setting: a leave counted in calendar days equals its length less its holidays.
-- p_ignore: days in the table the leave has not counted yet; p_extra: days gone from the table it still counts (the other days of the same statement)
create or replace function public.holiday_step(p_company uuid, p_day date, p_branches uuid[], p_add boolean, p_ignore date[], p_extra date[]) returns void
language plpgsql security definer set search_path = public as $$
declare ids uuid[]; a uuid;
begin
  select array_agg(x.id) into ids from public.attendance x join public.employees e on e.id = x.employee_id
   where x.company_id = p_company and x.day = p_day and (p_branches is null or e.branch_id = any(p_branches)) and not public.att_day_locked(x.employee_id, p_day);
  if p_add then
    if ids is not null then perform public.att_off_days(ids); end if;
    perform public.payroll_give_back('absent', (select array_agg(distinct k.employee_id) from public.payroll_takes k join public.employees e on e.id = k.employee_id
       where k.company_id = p_company and k.kind = 'absent' and k.day = p_day and (p_branches is null or e.branch_id = any(p_branches))), p_day, p_day, 'رد حسم غياب يوم صار عطلة رسمية');
  elsif ids is not null then foreach a in array ids loop perform public.att_recalc(a); end loop; end if;
  update public.requests q set days = greatest(0, q.days + case when p_add then -1 else 1 end) from (
    select z.id, z.days, z.employee_id, z.to_date - z.from_date + 1 - (select count(*) from public.holidays h where h.company_id = p_company and h.day between z.from_date and z.to_date and h.day <> p_day
               and (h.branch_ids is null or z.branch_id = any(h.branch_ids)) and not h.day = any(p_ignore)) - (not p_add)::int - (select count(*) from unnest(p_extra) d where d between z.from_date and z.to_date) cal
      from (select r.id, r.days, r.employee_id, r.from_date, r.to_date, e.branch_id from public.requests r join public.employees e on e.id = r.employee_id where r.company_id = p_company and r.kind = 'leave' and r.sub = 'annual' and r.status in ('pending','approved')
              and p_day between r.from_date and r.to_date and (p_branches is null or e.branch_id = any(p_branches))) z) c
   where q.id = c.id and (c.days = c.cal or case when (public.employee_shift(c.employee_id)).id is not null then public.is_workday(c.employee_id, p_day) else extract(dow from p_day)::int <> 5 end);
end $$;
create or replace function public.holidays_ins() returns trigger language plpgsql security definer set search_path = public as $$
declare h record;
begin
  if public.purging() then return null; end if;
  for h in select n.company_id, n.day, n.branch_ids, array(select m.day from new_h m where m.company_id = n.company_id and m.day > n.day) later from new_h n order by 1, 2 loop
    perform public.holiday_step(h.company_id, h.day, h.branch_ids, true, h.later, '{}'); end loop;
  return null;
end $$;
create or replace function public.holidays_del() returns trigger language plpgsql security definer set search_path = public as $$
declare h record;
begin
  if public.purging() then return null; end if;                                -- the company is going, its leaves with it
  for h in select o.company_id, o.day, o.branch_ids, array(select m.day from old_h m where m.company_id = o.company_id and m.day > o.day) later from old_h o order by 1, 2 loop
    perform public.holiday_step(h.company_id, h.day, h.branch_ids, false, '{}', h.later); end loop;
  return null;
end $$;
create or replace function public.holidays_upd() returns trigger language plpgsql security definer set search_path = public as $$
declare h record;
begin
  if public.purging() then return null; end if;
  -- moved or given to other branches: the old day goes, then the new one comes; a new name changes nothing
  for h in with o as (select x.* from old_h x where not exists(select 1 from new_h n where n.company_id = x.company_id and n.day = x.day and n.branch_ids is not distinct from x.branch_ids))
           select o.company_id, o.day, o.branch_ids, array(select m.day from o m where m.company_id = o.company_id and m.day > o.day) later,
             array(select n.day from new_h n where n.company_id = o.company_id and not exists(select 1 from old_h x where n.company_id = x.company_id and n.day = x.day and n.branch_ids is not distinct from x.branch_ids)) fresh from o order by 1, 2 loop
    perform public.holiday_step(h.company_id, h.day, h.branch_ids, false, h.fresh, h.later); end loop;
  for h in with o as (select n.* from new_h n where not exists(select 1 from old_h x where n.company_id = x.company_id and n.day = x.day and n.branch_ids is not distinct from x.branch_ids))
           select o.company_id, o.day, o.branch_ids, array(select m.day from o m where m.company_id = o.company_id and m.day > o.day) later from o order by 1, 2 loop
    perform public.holiday_step(h.company_id, h.day, h.branch_ids, true, h.later, '{}'); end loop;
  return null;
end $$;
revoke all on function public.holidays_ins(), public.holidays_del(), public.holidays_upd(), public.holiday_step(uuid, date, uuid[], boolean, date[], date[]) from public, anon, authenticated;
drop trigger if exists zz_holidays_ins on public.holidays; drop trigger if exists zz_holidays_del on public.holidays; drop trigger if exists zz_holidays_upd on public.holidays;
create trigger zz_holidays_ins after insert on public.holidays referencing new table as new_h for each statement execute function public.holidays_ins();
create trigger zz_holidays_del after delete on public.holidays referencing old table as old_h for each statement execute function public.holidays_del();
create trigger zz_holidays_upd after update on public.holidays referencing old table as old_h new table as new_h for each statement execute function public.holidays_upd();

-- D20. The kiosk keeps the rule of the phone: who works at one site punches there
select pg_temp.p70('kiosk_punch_at', $o$  if e.att_selfie and (p_photo is null$o$, $n$  if e.work_site_id is not null and k.site_id is not null and e.work_site_id <> k.site_id and c.att_geofence and not e.att_any_place and not public.trip_on(e.id, d) then   -- 0370
    raise exception 'مكان عملك «%»: سجّل حضورك هناك', (select name from public.work_sites where id = e.work_site_id); end if;
  if e.att_selfie and (p_photo is null$n$);

/* ================= 5. an approved leave can be cancelled, shortened or stopped by sickness (D9) =================
   The employee asks and HR decides, or HR writes it with the employee's consent: the law sets how leave is given (Arts. 109, 110) and is silent on taking an approved
   one back, so neither side does it alone. Sickness during annual leave stops it, and the days left go on when the sick leave ends (model work regulation, Art. 41). */
create table if not exists public.leave_changes (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade,
  request_id uuid not null references public.requests(id) on delete cascade, employee_id uuid not null references public.employees(id) on delete cascade,
  act text not null check (act in ('cancel','shorten','sick')), old_from date, old_to date, new_to date, old_days int, new_days int, reason text not null check (length(reason) between 3 and 500),
  by_hr boolean not null default false, status text not null default 'pending' check (status in ('pending','applied','rejected','withdrawn')), effect jsonb not null default '{}',
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), decided_by uuid, decided_name text, decided_at timestamptz, decide_note text);
create index if not exists leave_changes_req on public.leave_changes(request_id);
create index if not exists leave_changes_co on public.leave_changes(company_id, status, created_at desc);
create index if not exists leave_changes_emp on public.leave_changes(employee_id);
create unique index if not exists leave_changes_one on public.leave_changes(request_id) where status = 'pending';
alter table public.leave_changes enable row level security;
revoke all on public.leave_changes from public, anon, authenticated;
grant select on public.leave_changes to authenticated;
drop policy if exists leave_changes_read on public.leave_changes;
create policy leave_changes_read on public.leave_changes for select to authenticated using (employee_id in (select public.my_emp_ids())
  or (company_id in (select public.role_cos(array['owner','admin','hr'])) and (company_id in (select public.unscoped_cos()) or (company_id, employee_id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_))));
drop trigger if exists a0_ro_guard on public.leave_changes;
create trigger a0_ro_guard before insert or update or delete on public.leave_changes for each row execute function public.ro_guard();

create or replace function public.leave_days_of(p_emp uuid, p_sub text, p_from date, p_to date) returns int
language sql stable security definer set search_path = public as $$ select case when p_to < p_from then 0 when p_sub = 'annual' then public.annual_days_count(p_emp, p_from, p_to) else p_to - p_from + 1 end $$;

-- what the change does, or why it cannot be done. p_hr: written by HR; otherwise asked by the employee
create or replace function public.leave_change_plan(p_id uuid, p_act text, p_to date, p_hr boolean) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare q public.requests; lt public.leave_types; td date := public.riyadh_today(); g0 date; ev date; locked int; gap int; wk int; nd int; ad public.leave_advances; warn text[] := '{}';
begin
  select * into q from public.requests where id = p_id;
  if q.kind is distinct from 'leave' then raise exception 'هذا الإجراء للإجازات'; end if;
  if q.status <> 'approved' then raise exception 'الإجازة ليست معتمدة'; end if;
  select * into lt from public.leave_types where code = q.sub;
  begin ev := nullif(q.payload->>'event_date', '')::date; exception when others then ev := null; end;
  if p_act = 'cancel' then
    if q.from_date <= td and not p_hr then raise exception 'بدأت الإجازة: اطلب إنهاءها مبكرا، أو تلغيها الموارد البشرية إن سُجلت بالخطأ'; end if;
    if q.sub = 'maternity' and q.from_date <= td and coalesce(ev, q.from_date) <= td and not exists(select 1 from public.requests o where o.employee_id = q.employee_id and o.id <> q.id and o.kind = 'leave' and o.sub = 'maternity' and o.status = 'approved' and o.from_date <= q.from_date and o.to_date >= least(q.to_date, coalesce(ev, q.from_date) + 41)) then
      raise exception 'إجازة الوضع بدأت: الأسابيع الستة التالية للوضع إلزامية ولا تُلغى (م151)'; end if;
    g0 := q.from_date; p_to := null; nd := 0;
  elsif p_act = 'shorten' then
    if p_to is null or p_to < q.from_date then raise exception 'اختر آخر يوم في الإجازة بعد التعديل، أو ألغها كلها'; end if;
    if p_to >= q.to_date then raise exception 'اليوم الجديد يكون قبل نهاية الإجازة الحالية (%)', q.to_date; end if;
    if not p_hr and p_to < td - 1 then raise exception 'تطلب إنهاء الإجازة من اليوم أو بعده: ما مضى تصححه الموارد البشرية'; end if;
    if q.sub = 'maternity' and p_to < coalesce(ev, q.from_date) + 41 then raise exception 'الأسابيع الستة التالية للوضع إلزامية: لا تنتهي الإجازة قبل % (م151)', coalesce(ev, q.from_date) + 41; end if;
    if q.sub = 'sick' and not p_hr then raise exception 'تُنهي الموارد البشرية الإجازة المرضية بعد تقرير طبي يسمح بالعودة'; end if;
    if q.sub in ('iddah','iddahn') and not p_hr then raise exception 'تُنهي الموارد البشرية هذه الإجازة بعد الوضع (م160)'; end if;
    if lt.min_days is not null and q.sub not in ('iddah') and p_to - q.from_date + 1 < lt.min_days then raise exception 'أقل مدة لهذه الإجازة % أيام: ألغها كلها إن لم تؤخذ', lt.min_days; end if;
    g0 := p_to + 1; nd := public.leave_days_of(q.employee_id, q.sub, q.from_date, p_to);
  else raise exception 'إجراء غير معروف'; end if;
  -- the days given back: in an approved payroll only when he was at work on them (nothing could be deducted there any more)
  select count(*) filter (where public.att_day_locked(q.employee_id, g::date)),
         count(*) filter (where g::date < td and public.is_workday(q.employee_id, g::date) and not public.hol_emp(q.employee_id, g::date) and not exists(select 1 from public.attendance a where a.employee_id = q.employee_id and a.day = g::date)),
         count(*) filter (where public.att_day_locked(q.employee_id, g::date) and public.is_workday(q.employee_id, g::date) and not public.hol_emp(q.employee_id, g::date) and not exists(select 1 from public.attendance a where a.employee_id = q.employee_id and a.day = g::date))
    into locked, gap, wk from generate_series(g0, least(q.to_date, td), interval '1 day') g;
  if wk > 0 and exists(select 1 from public.companies c join public.employees e on e.company_id = c.id where e.id = q.employee_id and c.att_enabled and not e.att_exempt) then
    raise exception 'من أيامها % في مسير معتمد ولا حضور مسجلا فيها: لا تعود أيام عمل. سجّل حضورها أولا إن كان على رأس عمله', wk; end if;
  if gap > 0 then warn := warn || format('%s من الأيام الماضية يصبح غيابا لأنه بلا حضور مسجل', gap); end if;
  select * into ad from public.leave_advances where request_id = p_id and status in ('pending','paid');
  if ad.status = 'paid' and p_act = 'cancel' then raise exception 'صُرف أجر هذه الإجازة مقدما: تسترده المالية من «أجر الإجازة المقدم» أولا'; end if;
  if ad.status = 'paid' then warn := warn || 'صُرف أجرها مقدما: يسترده المسير من راتبه كما هو، وتُدفع أيام عمله في الراتب'::text; end if;
  if ad.status = 'pending' then warn := warn || 'طلب صرف أجرها مقدما يُعدّل على الأيام الجديدة'::text; end if;
  if exists(select 1 from public.travel_tickets t where t.request_id = p_id and (t.status = 'issued' or t.entry_id is not null)) then warn := warn || 'صدرت لها تذكرة سفر: راجع إلغاءها أو تغيير موعدها'::text; end if;
  if exists(select 1 from public.exit_visas v where v.request_id = p_id and v.status = 'issued') then warn := warn || 'صدرت لها تأشيرة خروج وعودة: راجعها في منصة مقيم'::text; end if;
  return jsonb_build_object('act', p_act, 'from', q.from_date, 'to', q.to_date, 'new_to', p_to, 'days', q.days, 'new_days', nd, 'back', coalesce(q.days, 0) - nd, 'sub', q.sub, 'balance', q.sub in ('annual','comp'),
    'gap', gap, 'locked', locked, 'warn', to_jsonb(warn));
end $$;
revoke all on function public.leave_days_of(uuid, text, date, date), public.leave_change_plan(uuid, text, date, boolean) from public, anon, authenticated;

-- 'emp' the employee himself, 'hr' somebody who writes the leave of others; null = nobody
create or replace function public.leave_change_who(p_company uuid, p_emp uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company);
begin
  if coalesce(p_emp = me, false) and not coalesce(public.has_role(p_company, array['owner']), false) then return 'emp'; end if;
  if coalesce(public.has_role(p_company, array['owner','admin','hr']), false) and coalesce(public.hr4_emp_ok(p_company, p_emp), false) then return 'hr'; end if;
  return null;
end $$;
revoke all on function public.leave_change_who(uuid, uuid) from public, anon, authenticated;

create or replace function public.leave_change_preview(p_id uuid, p_act text, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare q public.requests; w text;
begin
  select * into q from public.requests where id = p_id; w := case when q.id is not null then public.leave_change_who(q.company_id, q.employee_id) end;
  if w is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return public.leave_change_plan(p_id, p_act, p_to, w = 'hr');
end $$;

-- everything that hangs on the leave follows it
create or replace function public.leave_change_run(p_change uuid) returns void
language plpgsql security definer set search_path = public as $$
declare k public.leave_changes; q public.requests; g0 date; refund_days numeric := 0; who uuid;
begin
  select * into k from public.leave_changes where id = p_change; select * into q from public.requests where id = k.request_id for update;
  g0 := case when k.act = 'cancel' then q.from_date else k.new_to + 1 end;
  if k.act = 'cancel' then update public.requests set status = 'cancelled', decided_at = now() where id = q.id;
  else update public.requests set to_date = k.new_to, days = k.new_days, payload = coalesce(payload, '{}') || jsonb_build_object('was_to', coalesce(payload->>'was_to', q.to_date::text)) where id = q.id; end if;
  insert into public.request_actions(request_id, actor, action, note) values (q.id, (select auth.uid()), case when k.act = 'cancel' then 'cancelled' else 'note' end,
    left(case when k.act = 'cancel' then 'أُلغيت الإجازة بعد اعتمادها: ' else 'انتهت الإجازة في ' || k.new_to || ' بدل ' || q.to_date || ': ' end || k.reason, 1000));
  -- approved payrolls that took money for the days given back (the unpaid ones, or the sick ones and those after them): from their own record
  if q.sub = 'unpaid' then refund_days := public.payroll_give_back('unpaid', array[q.employee_id], g0, q.to_date, 'رد حسم أيام إجازة عُدّلت بعد اعتماد المسير');
  elsif q.sub = 'sick' then refund_days := public.sick_give_back(q.employee_id, 'رد حسم أيام إجازة عُدّلت بعد اعتماد المسير'); end if;
  update public.leave_changes set effect = effect || jsonb_build_object('refund_days', refund_days, 'sub', q.sub) where id = k.id;
  -- the wage asked for in advance and not paid yet
  if k.act <> 'cancel' then update public.leave_advances set to_date = k.new_to, days = k.new_to - from_date + 1, amount = round(daily * (k.new_to - from_date + 1), 2) where request_id = q.id and status = 'pending' and k.new_to >= from_date; end if;
  -- his stand-in for approvals, his ticket and visa not issued yet, his plan
  select m.user_id into who from public.members m where m.company_id = q.company_id and m.employee_id = q.employee_id limit 1;
  if who is not null and nullif(q.payload->>'delegate_to', '') is not null then
    if k.act = 'cancel' or k.new_to < q.from_date then delete from public.approval_delegations where company_id = q.company_id and from_user = who and to_user = (q.payload->>'delegate_to')::uuid and from_date = q.from_date and from_date >= public.riyadh_today(); end if;
    update public.approval_delegations set to_date = greatest(from_date, least(to_date, case when k.act = 'cancel' then public.riyadh_today() - 1 else k.new_to end))
     where company_id = q.company_id and from_user = who and to_user = (q.payload->>'delegate_to')::uuid and from_date = q.from_date; end if;
  if k.act = 'cancel' then
    update public.travel_tickets set status = 'cancelled' where request_id = q.id and status = 'approved' and entry_id is null;
    update public.exit_visas set status = 'cancelled' where request_id = q.id and status = 'requested';
    update public.leave_plans set status = 'planned', request_id = null where request_id = q.id and status = 'requested';
  else update public.exit_visas set return_on = k.new_to where request_id = q.id and status = 'requested'; end if;
  perform public.payroll_line_recalc(l.run_id, l.employee_id) from public.payroll_lines l join public.payroll_runs pr on pr.id = l.run_id where l.employee_id = q.employee_id and pr.status = 'draft';
end $$;
revoke all on function public.leave_change_run(uuid) from public, anon, authenticated;

-- the employee asks (pending), HR writes it with his consent (done at once)
create or replace function public.leave_change(p_id uuid, p_act text, p_to date, p_reason text, p_agreed boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare q public.requests; w text; pl jsonb; v uuid;
begin
  select * into q from public.requests where id = p_id for update; w := case when q.id is not null then public.leave_change_who(q.company_id, q.employee_id) end;
  if w is null or (w = 'hr' and not coalesce(public.hr4_emp_ok(q.company_id, q.employee_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  pl := public.leave_change_plan(p_id, p_act, p_to, w = 'hr');
  if w = 'hr' and not coalesce(p_agreed, false) and q.employee_id is distinct from public.my_employee(q.company_id) then raise exception 'أكد أن التعديل بطلب الموظف أو بموافقته'; end if;
  if exists(select 1 from public.leave_changes where request_id = p_id and status = 'pending') then
    if w = 'emp' then raise exception 'لديك طلب تعديل قائم لهذه الإجازة'; end if;
    update public.leave_changes set status = 'withdrawn', decided_at = now(), decided_by = (select auth.uid()), decided_name = public.signer_name(q.company_id), decide_note = 'سجلت الموارد البشرية تعديلا آخر' where request_id = p_id and status = 'pending'; end if;
  insert into public.leave_changes(company_id, request_id, employee_id, act, old_from, old_to, new_to, old_days, new_days, reason, by_hr, status, decided_by, decided_name, decided_at)
  values (q.company_id, q.id, q.employee_id, p_act, q.from_date, q.to_date, (pl->>'new_to')::date, q.days, (pl->>'new_days')::int, left(btrim(p_reason), 500), w = 'hr', case when w = 'hr' then 'applied' else 'pending' end,
    case when w = 'hr' then (select auth.uid()) end, case when w = 'hr' then public.signer_name(q.company_id) end, case when w = 'hr' then now() end) returning id into v;
  if w = 'hr' then perform public.leave_change_run(v); end if;
  return pl || jsonb_build_object('id', v, 'status', case when w = 'hr' then 'applied' else 'pending' end);
end $$;
-- a request answered after the leave began: the days taken stay taken. «Cancel» ends it the day before he came back (or yesterday); before its first day it is a cancellation
create or replace function public.leave_change_now(k public.leave_changes, out act text, out new_to date) language plpgsql stable security definer set search_path = public as $$
declare q public.requests; p date;
begin
  act := k.act; new_to := k.new_to; select * into q from public.requests where id = k.request_id;
  if k.act <> 'cancel' or k.by_hr or q.from_date >= public.riyadh_today() then return; end if;
  select min(x.day) into p from public.attendance x where x.employee_id = q.employee_id and x.day between q.from_date and q.to_date;
  p := least(p, public.riyadh_today()) - 1;
  if p < q.from_date then return; end if;
  if p >= q.to_date then raise exception 'انتهت الإجازة وأُخذت كلها: لا يبقى ما يُلغى'; end if;
  act := 'shorten'; new_to := p;
end $$;
create or replace function public.leave_change_view(p_change uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare k public.leave_changes; n record;
begin
  select * into k from public.leave_changes where id = p_change;
  if k.id is null or public.leave_change_who(k.company_id, k.employee_id) is distinct from 'hr' or not coalesce(public.hr4_emp_ok(k.company_id, k.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into n from public.leave_change_now(k);
  return public.leave_change_plan(k.request_id, n.act, n.new_to, true) || jsonb_build_object('asked', k.act);
end $$;
revoke all on function public.leave_change_now(public.leave_changes), public.leave_change_view(uuid) from public, anon, authenticated; grant execute on function public.leave_change_view(uuid) to authenticated;
create or replace function public.leave_change_decide(p_change uuid, p_ok boolean, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare k public.leave_changes; pl jsonb; n record;
begin
  select * into k from public.leave_changes where id = p_change for update;
  if k.id is null or public.leave_change_who(k.company_id, k.employee_id) is distinct from 'hr' or not coalesce(public.hr4_emp_ok(k.company_id, k.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if k.status <> 'pending' then raise exception 'سبق البت في طلب التعديل'; end if;
  if not coalesce(p_ok, false) then
    if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  else select * into n from public.leave_change_now(k); k.act := n.act; k.new_to := n.new_to; pl := public.leave_change_plan(k.request_id, k.act, k.new_to, true); end if;            -- as things stand today
  update public.leave_changes set act = k.act, new_to = k.new_to, status = case when p_ok then 'applied' else 'rejected' end, new_days = coalesce((pl->>'new_days')::int, new_days), decided_by = (select auth.uid()), decided_name = public.signer_name(k.company_id), decided_at = now(),
    decide_note = nullif(left(btrim(p_note), 500), '') where id = p_change;
  if p_ok then perform public.leave_change_run(p_change); end if;
end $$;
create or replace function public.leave_change_withdraw(p_change uuid) returns void
language plpgsql security definer set search_path = public as $$
declare k public.leave_changes;
begin
  select * into k from public.leave_changes where id = p_change for update;
  if k.id is null or not coalesce(k.employee_id = public.my_employee(k.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if k.status <> 'pending' then raise exception 'سبق البت في طلب التعديل'; end if;
  update public.leave_changes set status = 'withdrawn', decided_at = now() where id = p_change;
end $$;

-- sickness inside an approved annual leave
select pg_temp.p70('submit_request', $o$              and p_from <= to_date and p_to >= from_date) then
      raise exception 'الفترة تتداخل مع إجازة سابقة'; end if;$o$, $n$              and p_from <= to_date and p_to >= from_date and not (p_sub = 'sick' and sub = 'annual' and status = 'approved')) then
      raise exception 'الفترة تتداخل مع إجازة سابقة. لتغيير إجازة معتمدة افتحها واطلب إلغاءها أو إنهاءها قبل موعدها'; end if;$n$);
create or replace function public.sick_stops_annual() returns trigger language plpgsql security definer set search_path = public as $$
declare a public.requests; d1 int; rest int; f date; t date; cap date; nid uuid; nd int; o_to date; td date := public.riyadh_today();
begin
  if tg_op = 'UPDATE' and old.status = 'approved' then return null; end if;
  for a in select * from public.requests q where q.employee_id = new.employee_id and q.kind = 'leave' and q.sub = 'annual' and q.status = 'approved' and q.from_date <= new.to_date and q.to_date >= new.from_date order by q.from_date for update loop
    o_to := a.to_date;
    d1 := public.leave_days_of(a.employee_id, 'annual', a.from_date, new.from_date - 1); rest := greatest(0, coalesce(a.days, 0) - d1); f := new.to_date + 1;
    -- the days left, counted as annual leave is counted, up to the next leave he already has
    select min(q.from_date) - 1 into cap from public.requests q where q.employee_id = a.employee_id and q.kind = 'leave' and q.status in ('pending','approved') and q.id not in (a.id, new.id) and q.from_date >= f;
    -- the report often comes after the sickness: the days up to the leave's own end were leave and stay so; days beyond it are written only while the leave is
    -- still running or ahead. Once he is back (its end has passed, or he punched) the rest is not made for him in the past: it returns to the balance
    if o_to < td then cap := least(cap, greatest(o_to, f - 1)); end if;
    cap := least(cap, (select min(x.day) - 1 from public.attendance x where x.employee_id = a.employee_id and x.day >= f));
    cap := least(cap, (select min(g::date) - 1 from generate_series(greatest(f, o_to + 1), greatest(f, o_to + 1) + 62, interval '1 day') g where public.att_day_locked(a.employee_id, g::date)));
    t := f - 1;
    while rest > 0 and public.leave_days_of(a.employee_id, 'annual', f, t) < rest and t < f + 400 and (cap is null or t < cap) loop t := t + 1; end loop;
    nd := public.leave_days_of(a.employee_id, 'annual', f, t);
    perform set_config('waad.leave_split', '1', true);
    if new.from_date > a.from_date then
      update public.requests set to_date = new.from_date - 1, days = d1, payload = coalesce(payload, '{}') || jsonb_build_object('was_to', o_to, 'stopped_by', new.id) where id = a.id;
      update public.leave_advances set to_date = new.from_date - 1, days = new.from_date - from_date, amount = round(daily * (new.from_date - from_date), 2) where request_id = a.id and status = 'pending' and new.from_date > from_date;
      if nd > 0 then
        insert into public.requests(company_id, employee_id, kind, sub, from_date, to_date, days, payload, note, route, step, status, created_by, decided_at)
        values (a.company_id, a.employee_id, 'leave', 'annual', f, t, nd, (coalesce(a.payload, '{}') - 'delegate_to' - 'ticket' - 'visa' - 'adv' - 'cal_warn' - 'plan') || jsonb_build_object('cont_of', a.id), a.note, a.route, cardinality(a.route), 'approved', a.created_by, now()) returning id into nid;
        insert into public.request_actions(request_id, actor, action, note) values (nid, (select auth.uid()), 'note', 'بقية الإجازة السنوية بعد انتهاء الإجازة المرضية'); end if;
    elsif nd > 0 then update public.leave_advances set from_date = f, to_date = t, days = t - f + 1, amount = round(daily * (t - f + 1), 2) where request_id = a.id and status = 'pending';
      update public.requests set from_date = f, to_date = t, days = nd, payload = coalesce(payload, '{}') || jsonb_build_object('was_to', o_to, 'stopped_by', new.id) where id = a.id;
    else update public.requests set status = 'cancelled', decided_at = now() where id = a.id; end if;
    perform set_config('waad.leave_split', '', true);
    insert into public.leave_changes(company_id, request_id, employee_id, act, old_from, old_to, new_to, old_days, new_days, reason, by_hr, status, decided_at, effect)
    values (a.company_id, a.id, a.employee_id, 'sick', a.from_date, o_to, t, a.days, d1 * (new.from_date > a.from_date)::int + nd, 'إجازة مرضية من ' || new.from_date || ' إلى ' || new.to_date, true, 'applied', now(),
      jsonb_build_object('sick', new.id, 'rest_from', case when nd > 0 then f end, 'rest_to', case when nd > 0 then t end, 'rest', nd, 'back', rest - nd));
  end loop;
  return null;
end $$;
revoke all on function public.sick_stops_annual() from public, anon, authenticated;
drop trigger if exists zz_sick_stops_annual on public.requests;
create trigger zz_sick_stops_annual after insert or update of status on public.requests for each row when (new.kind = 'leave' and new.sub = 'sick' and new.status = 'approved') execute function public.sick_stops_annual();
select pg_temp.p70('requests_leave_policy', $o$  if new.kind <> 'leave' then return new; end if;$o$, $n$  if new.kind <> 'leave' or coalesce(current_setting('waad.leave_split', true), '') = '1' then return new; end if;   -- 0370: the rest of a leave already approved$n$);

/* ================= 6. paid leaves within what the law gives (D10) ================= */
select pg_temp.p70('submit_request', $o$      if lt.code in ('iddah','iddahn') and p_from <> ev then$o$, $n$      -- 0370, Art. 160: full pay for four months and ten days; longer, until the birth, only while she is pregnant and without pay
      if lt.code = 'iddah' and p_to > (ev + interval '4 months')::date + 9 then
        raise exception 'إجازة العدة بأجر كامل أربعة أشهر وعشرة أيام، فتنتهي في %. والتمديد للحامل حتى الوضع إجازة بدون أجر تطلب بعدها (م160)', (ev + interval '4 months')::date + 9; end if;
      if lt.code in ('iddah','iddahn') and p_from <> ev then$n$),
  pg_temp.p70('submit_request', $o$    if lt.code = 'sick' then
      used :=$o$, $n$    if lt.code = 'maternity' then                          -- 0370, Art. 151: 12 weeks for a birth, the six after it are compulsory, the start up to four weeks before the expected date
      -- the leaves of one birth: those that start within 180 days of each other (two births are never that close)
      select coalesce(sum(x.days), 0) into used from public.requests x where x.employee_id = me and x.kind = 'leave' and x.sub = 'maternity' and x.status in ('pending','approved') and abs(x.from_date - p_from) <= 180;
      if used + d > 84 then raise exception 'إجازة الوضع 12 أسبوعا (84 يوما) للولادة الواحدة، والمسجل منها % يوما. ولك بعدها التمديد شهرا بدون أجر، وما نقص عن ستة أسابيع بعد الوضع لتأخره يُطلب إجازة بدون أجر (م151)', used; end if;
      ev := nullif(p_payload->>'event_date', '')::date;
      if ev is not null then
        if p_from < ev - 28 then raise exception 'تبدأ إجازة الوضع من أربعة أسابيع قبل التاريخ المرجح للوضع (%) (م151)', ev - 28; end if;
        -- a birth later than expected may leave less than six weeks of the twelve: then she takes all that is left, and the missing days are leave without pay
        if p_to >= ev and p_from <= ev + 41 and p_to < ev + 41 and used + d < 84 then raise exception 'الأسابيع الستة التالية للوضع إلزامية: لا تنتهي الإجازة قبل % (م151)', ev + 41; end if;
      end if;
    end if;
    if lt.code = 'sick' then
      used :=$n$);
-- what the file says against the leave asked for: told to whoever approves, not decided for him (the file may be the wrong one)
create or replace function public.requests_leave_warn() returns trigger language plpgsql security definer set search_path = public as $$
declare e public.employees; w text[] := '{}';
begin
  if coalesce(current_setting('waad.leave_split', true), '') = '1' then return new; end if;
  select * into e from public.employees where id = new.employee_id;
  if (new.sub in ('hajj','iddah') and not e.is_muslim) or (new.sub = 'iddahn' and e.is_muslim) or (new.sub in ('iddah','iddahn') and e.marital_status in ('single','divorced')) then
    w := w || 'شروط هذه الإجازة لا توافق المسجل في ملف الموظف: راجعه قبل الاعتماد (م114، م160)'::text; end if;
  if new.sub = 'maternity' and coalesce(new.days, 0) < 42 and (nullif(new.payload->>'event_date', '') is null or (new.payload->>'event_date')::date <= new.to_date) then w := w || 'أقل من ستة أسابيع: الأسابيع الستة التالية للوضع إلزامية (م151)'::text; end if;
  if new.sub = 'maternity' and nullif(new.payload->>'event_date', '') is not null and (new.payload->>'event_date')::date between new.from_date - 41 and new.to_date and new.to_date < (new.payload->>'event_date')::date + 41 then
    w := w || ('انتهت الأسابيع الاثنا عشر قبل ستة أسابيع من الوضع لتأخره: ما بعدها حتى ' || ((new.payload->>'event_date')::date + 41) || ' إجازة بدون أجر تطلب مع هذه (م151)'); end if;
  if new.sub = 'maternity' and nullif(new.payload->>'event_date', '') is null then w := w || 'لم يُذكر تاريخ الوضع أو تاريخه المرجح: طابقه مع التقرير الطبي (م151)'::text; end if;
  if cardinality(w) > 0 then new.payload := coalesce(new.payload, '{}') || jsonb_build_object('cal_warn', coalesce(new.payload->'cal_warn', '[]'::jsonb) || to_jsonb(w)); end if;
  return new;
end $$;
revoke all on function public.requests_leave_warn() from public, anon, authenticated;
drop trigger if exists requests_leave_warn on public.requests;
create trigger requests_leave_warn before insert on public.requests for each row when (new.kind = 'leave') execute function public.requests_leave_warn();

/* ================= 7. the smaller ones ================= */
-- D17. A renewal is finished with the new expiry date, and the date goes to the employee's file
create or replace function public.ga_doc_of(p_kind text) returns text language sql immutable set search_path = public as $$
  select case when p_kind !~ '(تجديد|renew|Renew)' then null when p_kind ~* '(إقامة|اقامة|مقيم|iqama|residence)' then 'iqama' when p_kind ~* '(رخصة العمل|رخصة عمل|رخص العمل|work permit)' then 'work_permit'
              when p_kind ~* '(جواز|passport)' then 'passport' when p_kind ~* '(رخصة القيادة|رخصة قيادة|driving)' then 'driving' when p_kind ~* '(الهوية|هوية|national id)' then 'national_id' end $$;
revoke all on function public.ga_doc_of(text) from public, anon; grant execute on function public.ga_doc_of(text) to authenticated;
select pg_temp.p70sig('ga_step', 'p_expiry date DEFAULT NULL::date', array[
  $o$  update public.ga_txns set status = p_status, updated_at = now(),$o$, $n$  if p_status = 'done' and t.employee_id is not null and public.ga_doc_of(t.kind) is not null then
    if p_expiry is null then raise exception 'اكتب تاريخ الانتهاء الجديد: يُحدَّث به ملف الموظف وتقف التنبيهات'; end if;
    if p_expiry <= public.riyadh_today() then raise exception 'تاريخ الانتهاء الجديد بعد اليوم'; end if;
    update public.employee_documents set expiry_date = p_expiry where id = (select d.id from public.employee_documents d where d.employee_id = t.employee_id and d.doc_type = public.ga_doc_of(t.kind) order by d.expiry_date desc nulls last, d.created_at desc limit 1);
    if not found then insert into public.employee_documents(company_id, employee_id, doc_type, expiry_date) values (t.company_id, t.employee_id, public.ga_doc_of(t.kind), p_expiry); end if;
    p_note := left(p_note || ' · ينتهي ' || p_expiry, 2000);
  end if;
  update public.ga_txns set status = p_status, updated_at = now(),$n$]);

-- D18. A visa that ends before the day he said he returns is a trap for him: recorded only when HR says it knows. A return is a day that has come.
select pg_temp.p70sig('visa_record', 'p_short_ok boolean DEFAULT false', array[
  $o$  n := public.travel_store_files($o$, $n$  if v.return_on is not null and p_expires < v.return_on and not coalesce(p_short_ok, false) then raise exception 'التأشيرة تنتهي في % قبل عودته المسجلة في %: مددها أو أكد أن موعد عودته تغيّر', p_expires, v.return_on; end if;
  n := public.travel_store_files($n$]);
select pg_temp.p70('visa_close', $o$then raise exception 'حدد تاريخ العودة'; end if;$o$, $n$then raise exception 'حدد تاريخ العودة'; end if;
  if p_status = 'returned' and p_on > public.riyadh_today() then raise exception 'تاريخ العودة لم يأت بعد'; end if;   -- 0370$n$);

-- D19. What the offer agreed goes with the hire: the contract with its term, the branch and the manager (from the position when nobody writes them)
select pg_temp.p70('offer_hire', $o$    'department_id', coalesce(nullif(p_emp->>'department_id', ''),$o$, $n$    'branch_id', coalesce(nullif(p_emp->>'branch_id', ''), (select branch_id::text from public.positions where id = o.position_id)),
    'manager_id', coalesce(nullif(p_emp->>'manager_id', ''), (select m.id::text from public.positions x join public.employees m on m.position_id = x.reports_to where x.id = o.position_id and m.company_id = o.company_id and (m.end_date is null or m.end_date >= public.riyadh_today()) order by m.hire_date limit 1)),
    'department_id', coalesce(nullif(p_emp->>'department_id', ''),$n$),
  pg_temp.p70('offer_hire', $o$  update public.job_offers set employee_id = eid where id = p_offer;$o$, $n$  if nullif(p_emp->>'branch_id', '') is not null and not exists(select 1 from public.branches where id = (p_emp->>'branch_id')::uuid and company_id = o.company_id) then raise exception 'الفرع غير موجود'; end if;
  perform set_config('waad.job_source', 'hire', true);
  update public.employees e set branch_id = coalesce(e.branch_id, nullif(p_emp->>'branch_id', '')::uuid, (select branch_id from public.positions where id = o.position_id)) where e.id = eid;
  perform set_config('waad.job_source', '', true);
  if o.contract_type = 'indefinite' or o.contract_months > 0 then              -- the term agreed, from the day he starts
    perform public.contract_add(o.company_id, eid, coalesce(o.contract_type, 'fixed'), h.hire_date, case when o.contract_type <> 'indefinite' then (h.hire_date + make_interval(months => o.contract_months))::date - 1 end, true, false, 'من العرض الوظيفي')
      from public.employees h where h.id = eid; end if;
  update public.job_offers set employee_id = eid where id = p_offer;$n$);

-- D26. An offer without a wage or with a start that has passed is a slip of the hand; «within the limits» is said only when there are limits
select pg_temp.p70('offer_save', $o$if coalesce(nullif(p->>'basic', '')::numeric, -1) < 0 then$o$, $n$if coalesce(nullif(p->>'basic', '')::numeric, 0) <= 0 then$n$),
  pg_temp.p70('offer_save', $o$  if nullif(p->>'probation_days', '') is not null and$o$, $n$  if nullif(p->>'start_on', '') is not null and (p->>'start_on')::date < public.riyadh_today() then raise exception 'تاريخ المباشرة مضى'; end if;   -- 0370
  if nullif(p->>'probation_days', '') is not null and$n$),
  pg_temp.p70('offer_submit', $o$'reasons', to_jsonb(rs));$o$, $n$'reasons', to_jsonb(rs), 'checked', g.id is not null or lim is not null or bud is not null);$n$);

-- D27. The leavers by reason are the same people as the leavers beside them
select pg_temp.p70('company_analytics', $o$          where company_id = p_company and end_date between p_from and p_to group by 1) q), '{}'),$o$, $n$          where company_id = p_company and (es is null or id = any(es)) and end_date between p_from and p_to group by 1) q), '{}'),$n$);

-- D30. The tasks of the companion find him when he is named
create or replace function public.onboard_buddy() returns trigger language plpgsql security definer set search_path = public as $$
begin
  update public.onboard_tasks set assignee_emp = new.buddy_id where employee_id = new.id and role = 'buddy' and status = 'open' and assignee_emp is not distinct from old.buddy_id;
  return null;
end $$;
revoke all on function public.onboard_buddy() from public, anon, authenticated;
drop trigger if exists zz_onboard_buddy on public.employees;
create trigger zz_onboard_buddy after update of buddy_id on public.employees for each row when (new.buddy_id is distinct from old.buddy_id) execute function public.onboard_buddy();

-- D32. Citizens of the Gulf states need no sponsor: known from the nationality. And one state for many people at once.
create or replace function public.employees_gcc() returns trigger language plpgsql set search_path = public as $$
begin
  if new.sponsorship is null and not new.is_saudi and new.nationality in ('AE','KW','QA','BH','OM') then new.sponsorship := 'gcc'; end if;
  return new;
end $$;
revoke all on function public.employees_gcc() from public, anon, authenticated;
drop trigger if exists employees_gcc on public.employees;
create trigger employees_gcc before insert or update of nationality, is_saudi on public.employees for each row execute function public.employees_gcc();
update public.employees set sponsorship = 'gcc' where sponsorship is null and not is_saudi and nationality in ('AE','KW','QA','BH','OM');
create or replace function public.expat_set_many(p_company uuid, p_emps uuid[], p_sponsorship text) returns integer
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_sponsorship is null or p_sponsorship not in ('company','transfer','ajeer') then raise exception 'اختر الحالة. كفيل آخر أو ذوي مواطن يُكتب لكل موظف مع اسم الكفيل'; end if;
  if coalesce(cardinality(p_emps), 0) = 0 then raise exception 'اختر موظفا واحدا على الأقل'; end if;
  if exists(select 1 from unnest(p_emps) x where not coalesce(public.hr4_emp_ok(p_company, x), false)) then raise exception 'الموظف خارج فروعك' using errcode = '42501'; end if;
  update public.employees set sponsorship = p_sponsorship where company_id = p_company and id = any(p_emps) and not is_saudi;
  get diagnostics n = row_count; return n;
end $$;
select pg_temp.p70('position_save', $o$  if coalesce(p->>'status', 'active') not in$o$, $n$  if cd !~ '^[A-Z0-9._-]{1,20}$' then raise exception 'رقم المنصب بحروف إنجليزية وأرقام وبلا مسافات، حتى 20 خانة، مثل HR-01. اتركه فارغا ليُرقَّم تلقائيا'; end if;   -- 0370
  if coalesce(p->>'status', 'active') not in$n$);

-- D9, D14, D30: the phone tells HR a leave change waits, and the worker what became of it, of his grievance, and of a task given to him
create or replace function public.b75_push_due() returns table(user_id uuid, key text, title text, body text, url text)
language sql stable security definer set search_path = public as $$
  select z.* from (
    select m.user_id, 'lvc:' || k.id, 'طلب تعديل إجازة بانتظارك', e.full_name || ' · ' || case k.act when 'cancel' then 'إلغاء إجازة' else 'إنهاء الإجازة في ' || k.new_to end, '#/leavecal'
      from public.leave_changes k join public.employees e on e.id = k.employee_id join public.members m on m.company_id = k.company_id and (m.role in ('owner','admin','hr') or 'hr' = any(m.extra_roles) or 'admin' = any(m.extra_roles))
     where k.status = 'pending' and k.created_at > now() - interval '2 days' and public.member_live(m.employee_id, m.role) and m.employee_id is distinct from k.employee_id
       and (not coalesce(m.branch_strict, false) or m.role in ('owner','admin') or cardinality(coalesce(m.branches, '{}')) = 0 or e.branch_id = any(m.branches))
    union all
    select m.user_id, 'lvd:' || k.id, case when k.act = 'sick' then 'توقفت إجازتك السنوية لمرضك' when k.status = 'rejected' then 'رُفض تعديل إجازتك' when k.act = 'cancel' then 'أُلغيت إجازتك' else 'عُدّلت إجازتك' end,
           case when k.act = 'sick' then coalesce('تستأنف بقيتها من ' || (k.effect->>'rest_from') || ' إلى ' || (k.effect->>'rest_to'), 'عادت الأيام الباقية إلى رصيدك') when k.status = 'rejected' then coalesce(k.decide_note, '') when k.act = 'cancel' then coalesce(k.decide_note, k.reason) else 'آخر يوم فيها ' || k.new_to end, '#/requests'
      from public.leave_changes k join public.members m on m.company_id = k.company_id and m.employee_id = k.employee_id
     where k.status in ('applied','rejected') and k.decided_at > now() - interval '2 days' and public.member_live(m.employee_id, m.role)
    union all
    select m.user_id, 'grv:' || p.id, 'صدر الرد على تظلمك', case p.griev_result when 'overturned' then 'قُبل التظلم وأُلغي الجزاء' else 'رُفض التظلم، افتحه لتقرأ السبب وموعد الاعتراض' end, '#/profile'
      from public.penalties p join public.members m on m.company_id = p.company_id and m.employee_id = p.employee_id
     where p.griev_result is not null and p.griev_on_decided >= public.riyadh_today() - 2 and public.member_live(m.employee_id, m.role)
    union all
    select m.user_id, 'obt:' || t.id, 'مهمة تهيئة لزميل جديد', t.title || ' · ' || e.full_name, '#/mytasks'
      from public.onboard_tasks t join public.employees e on e.id = t.employee_id join public.members m on m.company_id = t.company_id and m.employee_id = t.assignee_emp
     where t.status = 'open' and t.assignee_emp <> t.employee_id and t.created_at > now() - interval '2 days' and public.member_live(m.employee_id, m.role)
  ) z(user_id, key, title, body, url) where not exists(select 1 from public.push_sent s where s.user_id = z.user_id and s.key = z.key) $$;
revoke all on function public.b75_push_due() from public, anon, authenticated;
grant execute on function public.b75_push_due() to service_role;

/* ================= 8. who may call what ================= */
revoke all on function public.settlement_reopen(uuid, text), public.settlement_post(uuid, date, text, text, boolean), public.resign_notice_set(uuid, boolean, text, boolean), public.pay_oc_fill_settlement(uuid, uuid, date, text, numeric, text, date), public.settlements_to_pay(uuid), public.settlement_link(uuid),
  public.roster_rest_check(uuid), public.roster_rest_fix(uuid, uuid[]), public.nursing_set(uuid, uuid, date, date, text, text), public.nursing_end(uuid), public.leave_change_preview(uuid, text, date),
  public.leave_change(uuid, text, date, text, boolean), public.leave_change_decide(uuid, boolean, text), public.leave_change_withdraw(uuid), public.expat_set_many(uuid, uuid[], text) from public, anon;
grant execute on function public.settlement_reopen(uuid, text), public.settlement_post(uuid, date, text, text, boolean), public.resign_notice_set(uuid, boolean, text, boolean), public.pay_oc_fill_settlement(uuid, uuid, date, text, numeric, text, date), public.settlements_to_pay(uuid), public.settlement_link(uuid),
  public.roster_rest_check(uuid), public.roster_rest_fix(uuid, uuid[]), public.nursing_set(uuid, uuid, date, date, text, text), public.nursing_end(uuid), public.leave_change_preview(uuid, text, date),
  public.leave_change(uuid, text, date, text, boolean), public.leave_change_decide(uuid, boolean, text), public.leave_change_withdraw(uuid), public.expat_set_many(uuid, uuid[], text) to authenticated;
revoke all on function public.settle_link_view(text), public.settle_link_sign(text, text, text) from public;
grant execute on function public.settle_link_view(text), public.settle_link_sign(text, text, text) to anon, authenticated;
select public.fp_rebuild();
