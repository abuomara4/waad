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
  add column if not exists open_steps jsonb, add column if not exists open_note text, add column if not exists entry_id uuid;

-- D1. Art. 75 and 76 bind the side that ENDS a contract without a term by itself. A resignation is another way out (Art. 74, 3 bis): it ends the
-- contract when the employer accepts it, when 30 days pass without an answer, or at the end of a deferral (Art. 79 bis, 2), and nothing is owed for a
-- notice. Leaving before that is ending it alone, and the notice counts from the day the resignation was written. The company may let go of what is
-- owed to it; what is owed to the worker is not waived here (Art. 8).
-- D8. The end of a contract with a term is read from his contract; what HR writes by hand goes first.
select pg_temp.p70sig('settlement_calc', 'p_waived text DEFAULT NULL::text', array[
  'v_non date;', 'v_non date; v_rq public.requests; v_acc jsonb; v_cea boolean := false;',
  $o$  -- the last month: the days worked up to the end$o$, $n$  -- 0370: an accepted resignation needs no notice (Art. 79 bis, 2)
  if p_reason = 'resign' then
    select * into v_rq from public.requests q where q.employee_id = p_emp and q.kind = 'resign' and q.status in ('approved','pending') order by q.created_at desc limit 1;
    if v_rq.status = 'approved' and p_end >= coalesce(v_rq.to_date, (v_rq.decided_at at time zone 'Asia/Riyadh')::date, p_end) then
      v_acc := jsonb_build_object('asked', (v_rq.created_at at time zone 'Asia/Riyadh')::date, 'on', coalesce(v_rq.to_date, (v_rq.decided_at at time zone 'Asia/Riyadh')::date),
        'by', (select coalesce(ae.full_name, a.note) from public.request_actions a left join public.members am on am.company_id = e.company_id and am.user_id = a.actor left join public.employees ae on ae.id = am.employee_id
                where a.request_id = v_rq.id and a.action = 'approved' order by a.at desc, a.id desc limit 1)); end if;
  end if;
  p_waived := nullif(left(btrim(coalesce(p_waived, '')), 150), '');
  if p_waived is not null and p_reason <> 'resign' then raise exception 'الإعفاء من مهلة الإشعار لما على العامل فقط: ما يستحقه العامل لا تسقطه المنشأة (م8، م76)'; end if;
  -- the last month: the days worked up to the end$n$,
  $o$  nd := public.notice_days(p_reason, ct.contract_type, ct.monthly_paid);$o$, $n$  nd := case when v_acc is null then public.notice_days(p_reason, ct.contract_type, ct.monthly_paid) else 0 end;$n$,
  $o$  namt := round(x.wage / 30 * short, 2);$o$, $n$  if p_waived is not null then short := 0; end if;
  namt := round(x.wage / 30 * short, 2);$n$,
  $o$'notice', jsonb_build_object('on', v_non,$o$, $n$'end', p_end, 'reason', p_reason, 'contract_end', p_contract_end, 'contract_end_auto', v_cea,
    'notice', jsonb_build_object('accepted', v_acc, 'waived', p_waived, 'on', v_non,$n$,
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
    '  p_notice_on := coalesce(p_notice_on,', '  p_contract_end := coalesce(p_contract_end, nullif(d->>''contract_end'', '''')::date);
  p_notice_on := coalesce(p_notice_on,']);
end $$;

-- D16. Whoever prepared the settlement does not approve it (the owner may), and with an open clearance the approval says why. D3: an approved one is
-- changed only by reopening it, never silently cancelled.
select pg_temp.p70sig('settlement_act', 'p_note text DEFAULT NULL::text', array[
  'declare f public.final_settlements;', 'declare f public.final_settlements; v_open jsonb;',
  $o$    if coalesce(p_on, public.riyadh_today()) > public.riyadh_today() then$o$, $n$    if exists(select 1 from public.pay_oc_lines l join public.pay_oc_runs x on x.id = l.run_id where l.employee_id = f.employee_id and x.kind = 'settlement' and x.status <> 'paid') then
      raise exception 'المخالصة في مسير لم يُصرف: سجّل الصرف من المسير فتُسجل مصروفة معه'; end if;
    if coalesce(p_on, public.riyadh_today()) > public.riyadh_today() then$n$,
  $o$    if coalesce((f.data->'notice'->>'required')::int, 0) > 0 and f.data->'notice'->>'given' is null then$o$, $n$    if f.created_by = (select auth.uid()) and not coalesce(public.has_role(f.company_id, array['owner']), false) then
      raise exception 'أنت من أعدّ المخالصة: يعتمدها المالك أو زميل آخر في الموارد البشرية' using errcode = '42501'; end if;
    select jsonb_agg(s.step) into v_open from public.clearance_status(f.employee_id) s where not s.ok and s.step <> 'advance';
    if v_open is not null and length(btrim(coalesce(p_note, ''))) < 5 then raise exception 'إخلاء الطرف غير مكتمل: أكمله أو اكتب سبب الاعتماد قبله'; end if;
    update public.final_settlements set open_steps = v_open, open_note = case when v_open is not null then left(btrim(p_note), 500) end where id = p_id;
    if coalesce((f.data->'notice'->>'required')::int, 0) > 0 and f.data->'notice'->>'given' is null and f.data->'notice'->>'waived' is null then$n$,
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
  update public.final_settlements set status = 'draft', approved_by = null, approved_name = null, approved_at = null, open_steps = null, open_note = null,
    reopened = reopened || jsonb_build_array(jsonb_build_object('at', now(), 'by', public.signer_name(f.company_id), 'reason', left(btrim(p_reason), 500), 'total', f.total, 'approved_by', f.approved_name)) where id = p_id;
end $$;

-- the entry of an approved settlement paid without a run: its own total, once, and it is paid with it
create or replace function public.settlement_post(p_id uuid, p_date date, p_dr text, p_cr text) returns uuid
language plpgsql security definer set search_path = public as $$
declare f public.final_settlements; e public.employees; j uuid;
begin
  select * into f from public.final_settlements where id = p_id for update;
  if not found or not coalesce(public.hr4_emp_ok(f.company_id, f.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not coalesce(public.has_role(f.company_id, array['owner','admin','finance']), false) and not coalesce(public.fin_can(f.company_id, 'jepost'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.fp_need(f.company_id, array['pay'], f.employee_id); perform public.not_own_pay(f.company_id, f.employee_id);
  if f.status = 'draft' then raise exception 'اعتمد المخالصة أولا'; end if;
  if f.status <> 'approved' then raise exception 'المخالصة مصروفة'; end if;
  if p_date is null or p_date > public.riyadh_today() then raise exception 'تاريخ الصرف في المستقبل'; end if;
  if exists(select 1 from public.pay_oc_lines l join public.pay_oc_runs x on x.id = l.run_id where l.employee_id = f.employee_id and x.kind = 'settlement') then raise exception 'المخالصة في مسير خارج الدورة، وقيدها يُرحّل منه'; end if;
  if f.total <= 0 then raise exception 'لا يوجد مبلغ يُصرف في المخالصة'; end if;
  select * into e from public.employees where id = f.employee_id;
  j := public.post_manual_journal(f.company_id, p_date, 'مخالصة نهائية · ' || e.full_name || ' (' || e.emp_no || ')',
    jsonb_build_array(jsonb_build_object('a', p_dr, 'd', f.total, 'c', 0, 'br', e.branch_id), jsonb_build_object('a', p_cr, 'd', 0, 'c', f.total, 'br', e.branch_id)));
  update public.final_settlements set status = 'paid', paid_on = p_date, entry_id = j where id = p_id;
  return j;
end $$;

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
    'data', f.data - 'advance_ids', 'total', f.total, 'due_on', f.due_on, 'status', f.status, 'paid_on', f.paid_on, 'text', s.body, 'signed_at', s.signed_at,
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
  pg_temp.p70('hr_dashboard', $o$s.status <> 'leave' and s.status <> 'na'$o$, $n$s.status <> 'leave' and s.status <> 'trip' and s.status <> 'na'$n$);
select pg_temp.p70('owner_report_x', $o$q.kind in ('leave','remote') and q.from_date <= t$o$, $n$q.kind in ('leave','remote','trip') and q.from_date <= t$n$);

/* ================= 3. the weekly rest inside a roster (D5) =================
   Art. 104: one rest day a week of at least 24 hours in a row, on full pay, never bought with money. A shift says which days it works; the rotation wrote it on
   every day. Now the other days are rest unless whoever writes the roster asks otherwise (Arts. 105 and 106 have their cases). */
do $$ declare v text; fn text;
begin
  foreach fn in array array['roster_assign', 'team_roster_set'] loop
    v := case fn when 'roster_assign' then 'd' else 'dd' end;
    perform pg_temp.p70sig(fn, 'p_rest boolean DEFAULT true', array[
      'sh := p_shifts[k];', 'sh := p_shifts[k];
      if coalesce(p_rest, true) and sh is not null and not exists(select 1 from public.shifts s where s.id = sh and extract(dow from ' || v || ')::int = any(s.work_days)) then sh := null; end if;   -- 0370']);
  end loop;
end $$;

-- rosters already written: the days outside the shift's own days, in a stretch of seven planned working days or more (a roster made from the
-- department's needs keeps a rest every week and is left alone, and so is a swap both sides agreed)
create or replace function public.roster_rest_days(p_company uuid) returns table(emp uuid, day date, worked boolean)
language sql stable security definer set search_path = public as $$
  with w as (select r.employee_id, r.day, r.shift_id, r.day - (row_number() over (partition by r.employee_id order by r.day))::int g
               from public.shift_roster r where r.company_id = p_company and not r.off and r.shift_id is not null and r.day >= public.riyadh_today() - 62),
       i as (select employee_id, g from w group by 1, 2 having count(*) >= 7)
  select w.employee_id, w.day, exists(select 1 from public.attendance a where a.employee_id = w.employee_id and a.day = w.day)
    from w join i using (employee_id, g) join public.shifts s on s.id = w.shift_id join public.employees e on e.id = w.employee_id
   where not (extract(dow from w.day)::int = any(s.work_days)) and (e.end_date is null or e.end_date >= w.day)
     and not exists(select 1 from public.shift_swaps x where x.company_id = p_company and x.day = w.day and x.status = 'approved' and w.employee_id in (x.from_emp, x.to_emp))
     and (w.day >= public.riyadh_today() or not public.att_day_locked(w.employee_id, w.day)) $$;
revoke all on function public.roster_rest_days(uuid) from public, anon, authenticated;
create or replace function public.roster_rest_check(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(z order by z->>'emp_no') from (
    select jsonb_build_object('emp', e.id, 'name', e.full_name, 'name_en', e.full_name_en, 'emp_no', e.emp_no, 'days', count(*), 'past', count(*) filter (where d.day < public.riyadh_today() and not d.worked),
             'worked', count(*) filter (where d.worked), 'from', min(d.day), 'to', max(d.day)) z
      from public.roster_rest_days(p_company) d join public.employees e on e.id = d.emp
     where (p_company in (select public.unscoped_cos()) or (p_company, e.id) in (select s_.company_id, s_.employee_id from public.scoped_emps() s_)) and e.id is distinct from public.my_employee(p_company)
     group by e.id, e.full_name, e.full_name_en, e.emp_no) q), '[]'::jsonb);
end $$;
create or replace function public.roster_rest_fix(p_company uuid, p_emps uuid[]) returns integer
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0; a uuid;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','hr']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(cardinality(p_emps), 0) = 0 then raise exception 'اختر موظفا واحدا على الأقل'; end if;
  if exists(select 1 from unnest(p_emps) x where not coalesce(public.hr4_emp_ok(p_company, x), false)) then raise exception 'الموظف خارج فروعك' using errcode = '42501'; end if;
  perform public.not_own_pay(p_company, x) from unnest(p_emps) x;
  for r in select * from public.roster_rest_days(p_company) d where d.emp = any(p_emps) loop
    update public.shift_roster set off = true, shift_id = null, created_by = (select auth.uid()) where employee_id = r.emp and day = r.day; n := n + 1;
    if r.worked then select id into a from public.attendance where employee_id = r.emp and day = r.day; perform public.att_recalc(a); end if;   -- worked on a rest day: extra hours for HR to approve (Art. 107/3)
  end loop;
  return n;
end $$;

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

-- D11. A holiday announced late: the days already recorded are worked out again (except those an approved payroll closed), and annual leave gives the day
-- back (Implementing Regulation, Art. 24: the annual leave is extended by the days of the holiday)
create or replace function public.holidays_follow() returns trigger language plpgsql security definer set search_path = public as $$
declare r record; co uuid := coalesce(new.company_id, old.company_id); ds date[] := array_remove(array[case when tg_op <> 'INSERT' then old.day end, case when tg_op <> 'DELETE' then new.day end], null); n int;
begin
  for r in select a.id, a.employee_id, a.day from public.attendance a where a.company_id = co and a.day = any(ds) loop
    if not public.att_day_locked(r.employee_id, r.day) then perform public.att_recalc(r.id); end if;
  end loop;
  if tg_op <> 'DELETE' then
    for r in select q.id, q.employee_id, q.from_date, q.to_date, q.days from public.requests q where q.company_id = co and q.kind = 'leave' and q.sub = 'annual' and q.status in ('pending','approved') and new.day between q.from_date and q.to_date loop
      n := public.annual_days_count(r.employee_id, r.from_date, r.to_date);
      if n < r.days then update public.requests set days = n where id = r.id; end if;
    end loop;
  end if;
  return null;
end $$;
revoke all on function public.holidays_follow() from public, anon, authenticated;
drop trigger if exists zz_holidays_follow on public.holidays;
create trigger zz_holidays_follow after insert or delete or update of day, branch_ids on public.holidays for each row execute function public.holidays_follow();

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
declare k public.leave_changes; q public.requests; r record; w record; s0 record; s1 record; g0 date; gb int; amt numeric; refund_days numeric := 0; who uuid;
begin
  select * into k from public.leave_changes where id = p_change; select * into q from public.requests where id = k.request_id for update;
  g0 := case when k.act = 'cancel' then q.from_date else k.new_to + 1 end;
  create temp table if not exists lc_sick(run uuid, days numeric, amount numeric) on commit drop; delete from lc_sick where true;
  if q.sub in ('unpaid','sick') then                                             -- approved payrolls that took money for the days given back
    for r in select x.run_id, coalesce(pr.att_from, make_date(pr.year, pr.month, 1)) f, coalesce(pr.att_to, (make_date(pr.year, pr.month, 1) + interval '1 month - 1 day')::date) t, make_date(pr.year, pr.month, 1) ms
               from public.payroll_lines x join public.payroll_runs pr on pr.id = x.run_id where x.employee_id = q.employee_id and pr.status <> 'draft' loop
      continue when r.t < g0 or r.f > q.to_date;
      select * into w from public.wage_month(q.employee_id, r.ms, (r.ms + interval '1 month - 1 day')::date);
      if q.sub = 'sick' then select * into s0 from public.sick_deduction(q.employee_id, r.f, r.t, w.rate_gross / 30); insert into lc_sick values (r.run_id, s0.days, s0.amount);
      else insert into lc_sick select r.run_id, least(q.to_date, r.t) - greatest(g0, r.f) + 1, least(round((least(q.to_date, r.t) - greatest(g0, r.f) + 1) * w.rate_gross / 30, 2), x.absence) from public.payroll_lines x where x.run_id = r.run_id and x.employee_id = q.employee_id; end if;
    end loop;
  end if;
  if k.act = 'cancel' then update public.requests set status = 'cancelled', decided_at = now() where id = q.id;
  else update public.requests set to_date = k.new_to, days = k.new_days, payload = coalesce(payload, '{}') || jsonb_build_object('was_to', coalesce(payload->>'was_to', q.to_date::text)) where id = q.id; end if;
  insert into public.request_actions(request_id, actor, action, note) values (q.id, (select auth.uid()), case when k.act = 'cancel' then 'cancelled' else 'note' end,
    left(case when k.act = 'cancel' then 'أُلغيت الإجازة بعد اعتمادها: ' else 'انتهت الإجازة في ' || k.new_to || ' بدل ' || q.to_date || ': ' end || k.reason, 1000));
  for r in select l.*, pr.year, pr.month, coalesce(pr.att_from, make_date(pr.year, pr.month, 1)) f, coalesce(pr.att_to, (make_date(pr.year, pr.month, 1) + interval '1 month - 1 day')::date) t from lc_sick l join public.payroll_runs pr on pr.id = l.run loop
    gb := 0; amt := 0;
    if q.sub = 'sick' then select * into w from public.wage_month(q.employee_id, make_date(r.year, r.month, 1), (make_date(r.year, r.month, 1) + interval '1 month - 1 day')::date);
      select * into s1 from public.sick_deduction(q.employee_id, r.f, r.t, w.rate_gross / 30); gb := r.days - s1.days; amt := r.amount - s1.amount;
    else gb := r.days; amt := r.amount; end if;
    if gb > 0 and amt > 0 then refund_days := refund_days + gb;                   -- paid back in the next payroll (its parts stay 0: this is no change of the wage of that month)
      insert into public.pay_retro_items(company_id, employee_id, source_run, year, month, d_basic, d_housing, d_other, d_overtime, amount, gosi, gosi_er, status, note, decided_by, decided_at)
      values (q.company_id, q.employee_id, r.run, r.year, r.month, 0, 0, 0, 0, amt, 0, 0, 'approved', 'رد حسم أيام إجازة عُدّلت بعد اعتماد المسير', (select auth.uid()), now()); end if;
  end loop;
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
create or replace function public.leave_change_decide(p_change uuid, p_ok boolean, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare k public.leave_changes; pl jsonb;
begin
  select * into k from public.leave_changes where id = p_change for update;
  if k.id is null or public.leave_change_who(k.company_id, k.employee_id) is distinct from 'hr' or not coalesce(public.hr4_emp_ok(k.company_id, k.employee_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if k.status <> 'pending' then raise exception 'سبق البت في طلب التعديل'; end if;
  if not coalesce(p_ok, false) then
    if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  else pl := public.leave_change_plan(k.request_id, k.act, k.new_to, true); end if;            -- as things stand today
  update public.leave_changes set status = case when p_ok then 'applied' else 'rejected' end, new_days = coalesce((pl->>'new_days')::int, new_days), decided_by = (select auth.uid()), decided_name = public.signer_name(k.company_id), decided_at = now(),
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
-- a deduction paid back once is not counted again as already taken
select pg_temp.p70('unpaid_leave_undeducted', $o$select sum(done) from closed), 0))$o$, $n$select sum(done) from closed), 0)
    + coalesce((select sum((k.effect->>'refund_days')::numeric) from public.leave_changes k where k.employee_id = p_emp and k.status = 'applied' and k.effect->>'sub' = 'unpaid'), 0))$n$);

-- sickness inside an approved annual leave
select pg_temp.p70('submit_request', $o$              and p_from <= to_date and p_to >= from_date) then
      raise exception 'الفترة تتداخل مع إجازة سابقة'; end if;$o$, $n$              and p_from <= to_date and p_to >= from_date and not (p_sub = 'sick' and sub = 'annual' and status = 'approved')) then
      raise exception 'الفترة تتداخل مع إجازة سابقة. لتغيير إجازة معتمدة افتحها واطلب إلغاءها أو إنهاءها قبل موعدها'; end if;$n$);
create or replace function public.sick_stops_annual() returns trigger language plpgsql security definer set search_path = public as $$
declare a public.requests; d1 int; rest int; f date; t date; cap date; nid uuid; nd int; o_to date;
begin
  if tg_op = 'UPDATE' and old.status = 'approved' then return null; end if;
  for a in select * from public.requests q where q.employee_id = new.employee_id and q.kind = 'leave' and q.sub = 'annual' and q.status = 'approved' and q.from_date <= new.to_date and q.to_date >= new.from_date order by q.from_date for update loop
    o_to := a.to_date;
    d1 := public.leave_days_of(a.employee_id, 'annual', a.from_date, new.from_date - 1); rest := greatest(0, coalesce(a.days, 0) - d1); f := new.to_date + 1;
    -- the days left, counted as annual leave is counted, up to the next leave he already has
    select min(q.from_date) - 1 into cap from public.requests q where q.employee_id = a.employee_id and q.kind = 'leave' and q.status in ('pending','approved') and q.id not in (a.id, new.id) and q.from_date >= f;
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
    elsif nd > 0 then update public.requests set from_date = f, to_date = t, days = nd, payload = coalesce(payload, '{}') || jsonb_build_object('was_to', o_to, 'stopped_by', new.id) where id = a.id;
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
      if used + d > 84 then raise exception 'إجازة الوضع 12 أسبوعا (84 يوما) للولادة الواحدة، والمسجل منها % يوما. ولك بعدها التمديد شهرا بدون أجر (م151)', used; end if;
      ev := nullif(p_payload->>'event_date', '')::date;
      if ev is not null then
        if p_from < ev - 28 then raise exception 'تبدأ إجازة الوضع من أربعة أسابيع قبل التاريخ المرجح للوضع (%) (م151)', ev - 28; end if;
        if p_from <= ev and p_to >= ev and p_to < ev + 41 or p_from between ev + 1 and ev + 41 and p_to < ev + 41 then raise exception 'الأسابيع الستة التالية للوضع إلزامية: لا تنتهي الإجازة قبل % (م151)', ev + 41; end if;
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
  if new.sub = 'maternity' and coalesce(new.days, 0) < 42 then w := w || 'أقل من ستة أسابيع: الأسابيع الستة التالية للوضع إلزامية (م151)'::text; end if;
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
  select case when p_kind !~ '(تجديد|renew|Renew)' then null when p_kind ~* '(إقامة|اقامة|iqama|residence)' then 'iqama' when p_kind ~* '(رخصة العمل|رخصة عمل|رخص العمل|work permit)' then 'work_permit'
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
revoke all on function public.settlement_reopen(uuid, text), public.settlement_post(uuid, date, text, text), public.pay_oc_fill_settlement(uuid, uuid, date, text, numeric, text, date), public.settlements_to_pay(uuid), public.settlement_link(uuid),
  public.roster_rest_check(uuid), public.roster_rest_fix(uuid, uuid[]), public.nursing_set(uuid, uuid, date, date, text, text), public.nursing_end(uuid), public.leave_change_preview(uuid, text, date),
  public.leave_change(uuid, text, date, text, boolean), public.leave_change_decide(uuid, boolean, text), public.leave_change_withdraw(uuid), public.expat_set_many(uuid, uuid[], text) from public, anon;
grant execute on function public.settlement_reopen(uuid, text), public.settlement_post(uuid, date, text, text), public.pay_oc_fill_settlement(uuid, uuid, date, text, numeric, text, date), public.settlements_to_pay(uuid), public.settlement_link(uuid),
  public.roster_rest_check(uuid), public.roster_rest_fix(uuid, uuid[]), public.nursing_set(uuid, uuid, date, date, text, text), public.nursing_end(uuid), public.leave_change_preview(uuid, text, date),
  public.leave_change(uuid, text, date, text, boolean), public.leave_change_decide(uuid, boolean, text), public.leave_change_withdraw(uuid), public.expat_set_many(uuid, uuid[], text) to authenticated;
revoke all on function public.settle_link_view(text), public.settle_link_sign(text, text, text) from public;
grant execute on function public.settle_link_view(text), public.settle_link_sign(text, text, text) to anon, authenticated;
select public.fp_rebuild();
