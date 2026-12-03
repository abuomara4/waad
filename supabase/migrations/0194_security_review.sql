-- 0194 — security review of 0187–0193 (2026-12-03):
--  1. Support mail: a reply adds to a ticket only from the ticket's own sender or the e-mail on its customer's file (ticket numbers
--     are sequential, so anyone could otherwise write into a staff ticket by naming it), at most 50 customer notes a day per ticket.
--  2. Website chat: at most 3,000 visitor messages a day per company (each chat was limited, the company was not).
--  3. Kiosk: besides 5 wrong PINs per employee number, the kiosk itself pauses after 30 wrong tries in 15 minutes.
--  4. Working without a connection: the kiosk keeps a punch on the tablet and sends it later with its time (kiosk_punch_at,
--     when the company allows offline punches, within 48 hours, never before a later punch); field jobs queue their moves.

create or replace function public.support_mail_add(p_company uuid, p_key text, p_from_name text, p_from_email text, p_subject text, p_body text) returns text
language plpgsql security definer set search_path = public as $$
declare tk public.service_tickets; tno text := (regexp_match(coalesce(p_subject, ''), '(TK-\d{4,})', 'i'))[1]; v text; em text := lower(btrim(coalesce(p_from_email, '')));
  body text := left(btrim(coalesce(nullif(btrim(p_body), ''), p_subject, '')), 5000);
begin
  if exists(select 1 from public.support_mail_seen where company_id = p_company and k = left(p_key, 400)) then return 'seen'; end if;
  insert into public.support_mail_seen(company_id, k) values (p_company, left(p_key, 400));
  if (select count(*) from public.service_tickets where company_id = p_company and source = 'email' and created_at > now() - interval '1 day') >= 300 then return 'seen'; end if;
  if tno is not null then
    select * into tk from public.service_tickets where company_id = p_company and upper(no) = upper(tno);
    -- only the ticket's own sender (or the e-mail on its customer's file) adds to it: ticket numbers are easy to guess
    if found and em <> '' and (tk.from_email = em or exists(select 1 from public.parties p where p.id = tk.party_id and lower(p.email) = em))
       and (select count(*) from public.ticket_notes n where n.ticket_id = tk.id and n.side = 'customer' and n.created_at > now() - interval '1 day') < 50 then
      insert into public.ticket_notes(ticket_id, company_id, side, body, by_user) values (tk.id, p_company, 'customer', coalesce(nullif(body, ''), '…'), null);
      update public.service_tickets set status = case when status in ('resolved','closed','waiting') then 'open' else status end, updated_at = now() where id = tk.id;
      return 'note';
    end if;
  end if;
  v := public.next_doc_no(p_company, 'TK');
  insert into public.service_tickets(company_id, no, contact, subject, description, source, from_email, party_id, created_by)
  values (p_company, v, left(nullif(btrim(coalesce(p_from_name, '') || ' <' || em || '>'), '<>'), 200), left(coalesce(nullif(btrim(p_subject), ''), '(بدون عنوان)'), 200),
          nullif(body, ''), 'email', nullif(em, ''), (select p.id from public.parties p where p.company_id = p_company and lower(p.email) = em and em <> '' limit 1), null);
  return 'new';
end $$;

create or replace function public.chat_send(p_token text, p_body text) returns void
language plpgsql security definer set search_path = public as $$
declare ch public.visitor_chats;
begin
  if coalesce(p_token, '') !~ '^[0-9a-f]{64}$' then raise exception 'المحادثة غير متاحة'; end if;
  select * into ch from public.visitor_chats where token = p_token;
  if not found or ch.status <> 'open' then raise exception 'انتهت المحادثة'; end if;
  if (select count(*) from public.visitor_chat_msgs where chat_id = ch.id and side = 'visitor' and at > now() - interval '1 hour') >= 30 then raise exception 'رسائل كثيرة، انتظر قليلا'; end if;
  if length(btrim(coalesce(p_body, ''))) < 1 then return; end if;
  if (select count(*) from public.visitor_chat_msgs where company_id = ch.company_id and side = 'visitor' and at > now() - interval '1 day') >= 3000 then raise exception 'حاول لاحقا'; end if;
  insert into public.visitor_chat_msgs(chat_id, company_id, side, body) values (ch.id, ch.company_id, 'visitor', left(btrim(p_body), 2000));
  update public.visitor_chats set last_at = now() where id = ch.id;
end $$;

create or replace function public.kiosk_punch_at(p_token text, p_emp_no text, p_pin text, p_photo text, p_at timestamptz) returns jsonb
language plpgsql security definer set search_path = public as $$
declare k public.att_kiosks; c public.companies; e public.employees; a public.attendance; s public.shifts; t timestamptz := coalesce(p_at, now()); d date := (coalesce(p_at, now()) at time zone 'Asia/Riyadh')::date; rid uuid; no text := btrim(coalesce(p_emp_no, ''));
begin
  if coalesce(p_token, '') !~ '^[0-9a-f]{64}$' then raise exception 'الكشك غير متاح'; end if;
  select * into k from public.att_kiosks where token = p_token and active;
  if not found then raise exception 'الكشك غير متاح'; end if;
  select * into c from public.companies where id = k.company_id;
  if not c.att_enabled then raise exception 'تسجيل الحضور غير مفعّل في المنشأة'; end if;
  if p_at is not null then   -- a punch kept on the tablet while it had no connection (0194), same rules as «حضوري» offline (0173)
    if not c.att_offline then raise exception 'التسجيل دون اتصال غير مفعّل في المنشأة'; end if;
    if p_at > now() + interval '2 minutes' then raise exception 'وقت التسجيل غير صحيح'; end if;
    if p_at < now() - interval '48 hours' then raise exception 'مضى على التسجيل دون اتصال أكثر من 48 ساعة'; end if;
  end if;
  -- the whole kiosk pauses after 30 wrong tries in 15 minutes (someone walking through employee numbers)
  if (select count(*) from public.kiosk_fails where kiosk_id = k.id and at > now() - interval '15 minutes') >= 30 then raise exception 'محاولات خاطئة كثيرة، حاول بعد ربع ساعة'; end if;
  if (select count(*) from public.kiosk_fails where kiosk_id = k.id and emp_no = no and at > now() - interval '15 minutes') >= 5 then
    raise exception 'محاولات كثيرة لهذا الرقم — حاول بعد ربع ساعة'; end if;
  select * into e from public.employees where company_id = k.company_id and lower(emp_no::text) = lower(no) and (end_date is null or end_date >= d) limit 1;
  if not found or not exists(select 1 from public.kiosk_pins kp where kp.employee_id = e.id and kp.hash = encode(sha256(convert_to(e.id::text || ':' || coalesce(p_pin, ''), 'UTF8')), 'hex')) then
    delete from public.kiosk_fails where at < now() - interval '1 day';
    insert into public.kiosk_fails(kiosk_id, emp_no) values (k.id, no);
    return jsonb_build_object('ok', false, 'msg', 'الرقم أو الرمز غير صحيح');   -- the same answer whether the number exists or not
  end if;
  if e.att_exempt then raise exception 'معفى من تسجيل الحضور'; end if;
  if e.att_selfie and (p_photo is null or length(p_photo) < 200) then raise exception 'التقط صورتك أولا'; end if;
  if p_photo is not null and length(p_photo) > 200000 then raise exception 'الصورة كبيرة'; end if;
  select * into a from public.attendance where employee_id = e.id and check_out is null and check_in > t - interval '20 hours' and check_in <= t order by check_in desc limit 1;
  if found then
    if t < a.check_in + interval '1 minute' then raise exception 'سجّلت حضورك قبل لحظات'; end if;
    update public.attendance set check_out = t, out_site = k.site_id, out_photo = case when e.att_selfie then p_photo end, updated_at = now() where id = a.id;
    perform public.att_recalc(a.id);
    select * into a from public.attendance where id = a.id;
    return jsonb_build_object('ok', true, 'action', 'out', 'name', e.full_name, 'at', a.check_out, 'worked_min', a.worked_min);
  end if;
  if exists(select 1 from public.attendance where employee_id = e.id and (check_in > t or check_out > t)) then raise exception 'يوجد تسجيل أحدث من هذا الوقت'; end if;
  if exists(select 1 from public.attendance where employee_id = e.id and day = d) then raise exception 'سجّلت الحضور والانصراف لهذا اليوم'; end if;
  s := public.employee_shift_on(e.id, d);
  insert into public.attendance(company_id, employee_id, day, shift_id, check_in, in_site, in_photo)
  values (k.company_id, e.id, d, s.id, t, k.site_id, case when e.att_selfie then p_photo end) returning id into rid;
  perform public.att_recalc(rid);
  select * into a from public.attendance where id = rid;
  return jsonb_build_object('ok', true, 'action', 'in', 'name', e.full_name, 'at', a.check_in, 'late_min', a.late_min);
end $$;
create or replace function public.kiosk_punch(p_token text, p_emp_no text, p_pin text, p_photo text default null) returns jsonb
language sql security definer set search_path = public as $$ select public.kiosk_punch_at(p_token, p_emp_no, p_pin, p_photo, null) $$;
revoke all on function public.kiosk_punch_at(text, text, text, text, timestamptz) from public;
grant execute on function public.kiosk_punch_at(text, text, text, text, timestamptz) to anon, authenticated;
notify pgrst, 'reload schema';
