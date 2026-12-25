-- 0352: the everyday user's side (review of 2026-12-25): the same deductions on «ملفي» as on the payslip, the yearly leave entitlement by the
-- company's policy, a returned request whose dates or amount can change, and two clearer refusals (distance in metres, no supervisor code yet).

create or replace function public.g52_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i] in src) = 0 then raise exception '0352: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    src := replace(src, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.g52_patch(regprocedure, text[]) from public, anon, authenticated;

do $b$ declare f regprocedure; begin
  perform public.g52_patch('public.employee_360(uuid, uuid)'::regprocedure, array[
    $q$l.gross, l.deductions, l.net$q$,
    $q$l.gross + coalesce(l.arrears, 0) gross, coalesce(l.gosi, 0) + coalesce(l.absence, 0) + coalesce(l.att_absence, 0) + coalesce(l.late_deduction, 0) + coalesce(l.sick_deduction, 0) + coalesce(l.deductions, 0) + coalesce(l.penalty_fine, 0) + coalesce(l.damages, 0) + coalesce(l.advance, 0) + coalesce(l.leave_paid, 0) + coalesce(l.carry_in, 0) deductions, l.net$q$]);   -- the payslip's own sum
  for f in select oid::regprocedure from pg_proc where pronamespace = 'public'::regnamespace and proname = 'clock' loop
    perform public.g52_patch(f, array[$q$على بعد % م'$q$, $q$على بعد % متر'$q$]);
  end loop;
  perform public.g52_patch('public.submit_request(uuid, text, text, date, date, numeric, jsonb, text)'::regprocedure, array[
    $q$if lt.doc_label is not null and (v_files$q$, $q$if lt.doc_label is not null and coalesce(current_setting('waad.resub', true), '') <> '1' and (v_files$q$]);   -- the returned request's own document moves with it
  -- no supervisor of the company has a code yet: say so, and do not count it as a wrong try
  perform public.g52_patch('public.pos_sup_check(uuid, text, text, uuid, uuid, text)'::regprocedure, array[
    $q$  if (select count(*) from public.pos_sup_log$q$, $q$  if not exists(select 1 from public.pos_sup_pins p where p.company_id = p_company and public.pos_is_sup(p_company, p.user_id)) then
    raise exception 'لم يُعيَّن رمز مشرف بعد. يعيّنه المالك أو المدير لنفسه من «إعدادات نقطة البيع»'; end if;
  if (select count(*) from public.pos_sup_log$q$]);
end $b$;

-- my annual leave per year: the company's policy, else Art. 109 (21 days, 30 after five years)
create or replace function public.my_leave_days(p_company uuid) returns int language plpgsql stable security definer set search_path = public as $$
declare e public.employees; p public.leave_policies; five boolean;
begin
  select * into e from public.employees where id = public.my_employee(p_company);
  if not found then return null; end if;
  five := public.cal_add_years(e.hire_date, 5, coalesce((select contract_calendar from public.companies where id = p_company), 'g')) <= public.riyadh_today();
  p := public.emp_leave_policy(e);
  if p.id is null or p.effective_from > public.riyadh_today() then return case when five then 30 else 21 end; end if;
  return case when five then greatest(p.annual_days_5y, 30) else greatest(p.annual_days, 21) end;
end $$;

-- a returned leave or expense sent again with other dates or another amount: it is filed anew (every check and the route run again), the
-- returned one is closed, and its attachments move with it
create or replace function public.request_resubmit_as(p_id uuid, p_from date, p_to date, p_amount numeric, p_note text default null) returns uuid language plpgsql security definer set search_path = public as $$
declare r public.requests; nid uuid; nt text := nullif(left(btrim(coalesce(p_note, '')), 1000), '');
begin
  select * into r from public.requests where id = p_id for update;
  if not found or not coalesce(public.req_owner_ok(r), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'returned' then raise exception 'الطلب ليس معادا للتعديل'; end if;
  if r.kind not in ('leave', 'expense') then raise exception 'تُعدَّل تواريخ الإجازة ومبلغ المطالبة فقط: ألغِ هذا الطلب وقدّم طلبا جديدا'; end if;
  perform public.request_withdraw(p_id);
  if exists(select 1 from public.request_attachments a where a.request_id = p_id) then perform set_config('waad.resub', '1', true); end if;
  nid := public.submit_request(r.company_id, r.kind, case when r.payload->>'exam' = 'true' then 'exam' else coalesce(r.payload->>'ctype', r.sub) end, case when r.kind = 'leave' then p_from else r.from_date end, case when r.kind = 'leave' then p_to else r.to_date end,
    case when r.kind = 'expense' then p_amount else r.amount end,
    coalesce(r.payload, '{}'::jsonb) - 'cal_warn' - 'ctype' - 'seha' - 'files', coalesce(nt, r.note));
  perform set_config('waad.resub', '', true);
  update public.request_attachments set request_id = nid where request_id = p_id;
  insert into public.request_actions(request_id, actor, action, note) values (nid, (select auth.uid()), 'resubmitted', nt);
  return nid;
end $$;
revoke all on function public.my_leave_days(uuid), public.request_resubmit_as(uuid, date, date, numeric, text) from public, anon, authenticated;
grant execute on function public.my_leave_days(uuid), public.request_resubmit_as(uuid, date, date, numeric, text) to authenticated;
drop function public.g52_patch(regprocedure, text[]);
