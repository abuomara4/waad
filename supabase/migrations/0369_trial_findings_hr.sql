-- 0369: what the trial company of 500 people found in HR (findings A). Functions other migrations also change are patched in place
-- (pg_temp.fix69), so whatever they hold by then stays; a line that is no longer there stops the migration.
create or replace function pg_temp.fix69(p_fn text, p_old text, p_new text) returns void language plpgsql as $$
declare d text; o oid := p_fn::regprocedure;
begin
  d := pg_get_functiondef(o);
  if strpos(d, p_new) > 0 then return; end if;                                -- applied before
  if strpos(d, p_old) = 0 then raise exception '0369: % no longer holds: %', p_fn, left(p_old, 120); end if;
  execute replace(d, p_old, p_new);
end $$;

/* ================= 1. the shift a punch belongs to =================
   A shift may cross midnight (23:00 to 07:00) or start right after it (00:00): the calendar day of a punch is then not the day of the shift.
   One rule for the phone, the kiosk, the device, the imported file, offline punches and HR's own entry. */
-- the start and end of a person's shift on a day (roster, own, department or company shift; Ramadan times as att_recalc); no row on a day off
create or replace function public.shift_span(p_emp uuid, p_day date) returns table(sid uuid, ss timestamptz, se timestamptz)
language plpgsql stable security definer set search_path = public as $$
declare e public.employees; c public.companies; s public.shifts; a timestamptz; b timestamptz; n interval;
begin
  select * into e from public.employees where id = p_emp;
  if e.id is null or p_day < e.hire_date or p_day > coalesce(e.end_date, p_day) or not coalesce(public.is_workday(p_emp, p_day), false) then return; end if;
  s := public.employee_shift_on(p_emp, p_day);
  if s.id is null then return; end if;
  a := public.riyadh_ts(p_day, s.start_time); b := public.riyadh_ts(p_day + case when s.end_time <= s.start_time then 1 else 0 end, s.end_time);
  select * into c from public.companies where id = e.company_id;
  if coalesce(p_day between c.ramadan_from and c.ramadan_to and e.is_muslim, false) then
    if s.ramadan_start is not null then
      a := public.riyadh_ts(p_day, s.ramadan_start); b := public.riyadh_ts(p_day + case when s.ramadan_end <= s.ramadan_start then 1 else 0 end, s.ramadan_end);
    else n := b - a; a := public.riyadh_ts(p_day, coalesce(c.ramadan_start, s.start_time)); b := a + least(n, make_interval(mins => round(c.ramadan_hours * 60)::int + s.break_min)); end if;
  end if;
  sid := s.id; ss := a; se := b; return next;
end $$;

-- the moment a person's day begins for his punches: midnight, unless the shift before runs past it or his own starts soon after it. Then the
-- rest between the two is shared, four hours at most to each; with less than four hours between them (night, then morning) his next shift
-- opens two hours before it starts
create or replace function public.att_bound(p_emp uuid, p_day date) returns timestamptz
language plpgsql stable security definer set search_path = public as $$
declare m timestamptz := public.riyadh_ts(p_day, '00:00'); y record; t record; gap interval; h4 interval := interval '4 hours';
begin
  select * into y from public.shift_span(p_emp, p_day - 1);
  select * into t from public.shift_span(p_emp, p_day);
  if not coalesce(y.se > m, false) and not coalesce(t.ss < m + h4, false) then return m; end if;
  if t.ss is null then return y.se + h4; end if;
  if y.se is null then return t.ss - h4; end if;
  gap := t.ss - y.se;
  if gap < h4 then return t.ss - interval '2 hours'; end if;
  return case when y.se > m then y.se + least(gap / 2, h4) else t.ss - least(gap / 2, h4) end;
end $$;

create or replace function public.punch_day(p_emp uuid, p_at timestamptz) returns date
language plpgsql stable security definer set search_path = public as $$
declare d date := (p_at at time zone 'Asia/Riyadh')::date;
begin
  if p_at >= public.att_bound(p_emp, d + 1) then return d + 1; end if;
  return case when p_at >= public.att_bound(p_emp, d) then d else d - 1 end;
end $$;

-- the check-in a punch closes: open for less than 20 hours, unless its shift is long over and the next one is starting (he forgot to check out)
create or replace function public.att_open(p_emp uuid, p_at timestamptz) returns public.attendance
language plpgsql stable security definer set search_path = public as $$
declare a public.attendance; d date; s record;
begin
  select * into a from public.attendance where employee_id = p_emp and check_out is null and check_in > p_at - interval '20 hours' and check_in <= p_at order by check_in desc limit 1;
  if a.id is null then return null; end if;
  d := public.punch_day(p_emp, p_at);
  if d > a.day then
    select * into s from public.shift_span(p_emp, d);
    if s.ss is not null and p_at >= s.ss - interval '2 hours' and p_at > coalesce(a.sched_end, a.check_in + interval '8 hours') + interval '2 hours' then return null; end if;
  end if;
  return a;
end $$;

-- an hour written for a shift day (HR, a forgotten punch, a file of days): 05:59 of the shift that began at 23:00 is the next morning
create or replace function public.day_time(p_emp uuid, p_day date, p_t time) returns timestamptz
language plpgsql stable security definer set search_path = public as $$
declare s record;
begin
  select * into s from public.shift_span(p_emp, p_day);
  if s.ss is not null then
    if s.se > public.riyadh_ts(p_day + 1, '00:00') and public.riyadh_ts(p_day + 1, p_t) < s.se and public.riyadh_ts(p_day, p_t) < s.ss - interval '4 hours' then return public.riyadh_ts(p_day + 1, p_t); end if;
    if public.riyadh_ts(p_day - 1, p_t) >= greatest(s.ss - interval '4 hours', public.att_bound(p_emp, p_day)) and public.riyadh_ts(p_day - 1, p_t) < s.ss then return public.riyadh_ts(p_day - 1, p_t); end if;
  end if;
  return public.riyadh_ts(p_day, p_t);
end $$;

-- the punches of a device or a file put together shift by shift: the first is the check-in, the last the check-out. A punch goes with the group
-- before it while that shift is still running or just over, or when it is work after hours, more than four hours before the next shift
create or replace function public.punch_groups(p_emp uuid, p_at timestamptz[]) returns table(day date, ti timestamptz, tout timestamptz)
language plpgsql stable security definer set search_path = public as $$
declare t timestamptz; d date; c0 date; c date; b0 timestamptz; b1 timestamptz; g date; f timestamptz; l timestamptz; se1 timestamptz; ss2 timestamptz;
begin
  for t in select distinct x from unnest(p_at) x where x is not null order by x loop
    c := (t at time zone 'Asia/Riyadh')::date;                                 -- punch_day, its two bounds worked out once a day
    if c is distinct from c0 then b0 := public.att_bound(p_emp, c); b1 := public.att_bound(p_emp, c + 1); c0 := c; end if;
    d := case when t >= b1 then c + 1 when t >= b0 then c else c - 1 end;
    if g is not null and d = g + 1 and t < f + interval '20 hours'
       and (t <= se1 + interval '1 hour' or t < coalesce(ss2 - interval '4 hours', public.riyadh_ts(d, '05:00'))) then d := g; end if;
    if g is distinct from d then
      if g is not null and d > g then day := g; ti := f; tout := case when l > f + interval '1 minute' then l end; return next; end if;
      g := d; f := t; se1 := (select x.se from public.shift_span(p_emp, d) x); ss2 := (select x.ss from public.shift_span(p_emp, d + 1) x);
    end if;
    l := t;
  end loop;
  if g is not null then day := g; ti := f; tout := case when l > f + interval '1 minute' then l end; return next; end if;
end $$;
revoke all on function public.shift_span(uuid, date), public.att_bound(uuid, date), public.punch_day(uuid, timestamptz), public.att_open(uuid, timestamptz),
  public.day_time(uuid, date, time), public.punch_groups(uuid, timestamptz[]) from public, anon, authenticated;

-- the phone
select pg_temp.fix69('public.clock(uuid,numeric,numeric,numeric,text,text)', 'd date := public.riyadh_today(); rid uuid;', 'd date; rid uuid;'),
  pg_temp.fix69('public.clock(uuid,numeric,numeric,numeric,text,text)', '  select * into e from public.employees where id = me;', '  d := public.punch_day(me, now());                                              -- 0369: the day of the shift, not of the clock
  select * into e from public.employees where id = me;'),
  pg_temp.fix69('public.clock(uuid,numeric,numeric,numeric,text,text)', '  select * into a from public.attendance where employee_id = me and check_out is null and check_in > now() - interval ''20 hours'' order by check_in desc limit 1;
  if found then', '  a := public.att_open(me, now());
  if a.id is not null then'),
  -- 1,233,895 metres is 1,234 kilometres
  pg_temp.fix69('public.clock(uuid,numeric,numeric,numeric,text,text)', 'أقرب موقع «%» على بعد % متر'', near_name, near_d;', 'أقرب موقع «%» على بعد % %'', near_name, case when near_d >= 1000 then round(near_d / 1000, case when near_d < 10000 then 1 else 0 end) else near_d end, case when near_d >= 1000 then ''كيلومتر'' else ''متر'' end;'),
  -- offline on the phone
  pg_temp.fix69('public.clock_offline(uuid,timestamptz,numeric,numeric,numeric,text,text)', 'd := (p_at at time zone ''Asia/Riyadh'')::date;', 'd := public.punch_day(me, p_at);'),
  pg_temp.fix69('public.clock_offline(uuid,timestamptz,numeric,numeric,numeric,text,text)', '  select * into a from public.attendance where employee_id = me and check_out is null and check_in > p_at - interval ''20 hours'' and check_in < p_at order by check_in desc limit 1;
  if found then', '  a := public.att_open(me, p_at);
  if a.id is not null then'),
  -- the kiosk, with and without a connection
  pg_temp.fix69('public.kiosk_punch_at(text,text,text,text,timestamptz)', '(end_date is null or end_date >= d) limit 1;', '(end_date is null or end_date >= d - 1) limit 1;'),
  pg_temp.fix69('public.kiosk_punch_at(text,text,text,text,timestamptz)', '  if e.att_exempt then raise exception ''معفى من تسجيل الحضور''; end if;', '  d := public.punch_day(e.id, t);                                                -- 0369: the day of the shift, not of the clock
  if e.end_date < d then raise exception ''انتهت خدمتك''; end if;
  if e.att_exempt then raise exception ''معفى من تسجيل الحضور''; end if;'),
  pg_temp.fix69('public.kiosk_punch_at(text,text,text,text,timestamptz)', '  select * into a from public.attendance where employee_id = e.id and check_out is null and check_in > t - interval ''20 hours'' and check_in <= t order by check_in desc limit 1;
  if found then', '  a := public.att_open(e.id, t);
  if a.id is not null then'),
  -- HR's own entry and the file of days
  pg_temp.fix69('public.att_set(uuid,uuid,date,time without time zone,time without time zone,text)', '  ti := public.riyadh_ts(p_day, p_in);
  if p_out is not null then tout := public.riyadh_ts(p_day + case when p_out <= p_in then 1 else 0 end, p_out); end if;', '  ti := public.day_time(p_emp, p_day, p_in);                                    -- 0369
  if ti > now() + interval ''2 minutes'' then raise exception ''وقت الحضور لم يأت بعد''; end if;
  if p_out is not null then tout := public.riyadh_ts((ti at time zone ''Asia/Riyadh'')::date + case when p_out <= p_in then 1 else 0 end, p_out); end if;'),
  -- a forgotten punch: the same reading of the hour, and never one still to come (asked before it, or approved before it)
  pg_temp.fix69('public.punch_apply(uuid)', 'public.riyadh_ts(r.from_date, (r.payload->>''in'')::time)', 'public.day_time(r.employee_id, r.from_date, (r.payload->>''in'')::time)'),
  pg_temp.fix69('public.punch_apply(uuid)', '    tout := public.riyadh_ts(r.from_date, (r.payload->>''out'')::time);
    if tout <= ti then', '    tout := public.riyadh_ts((ti at time zone ''Asia/Riyadh'')::date, (r.payload->>''out'')::time);
    if tout <= ti then'),
  pg_temp.fix69('public.punch_apply(uuid)', '  why := ''نسيان بصمة — طلب معتمد'';', '  if ti > now() + interval ''2 minutes'' or tout > now() + interval ''2 minutes'' then raise exception ''وقت البصمة المطلوب لم يأت بعد''; end if;   -- 0369
  why := ''نسيان بصمة — طلب معتمد'';'),
  pg_temp.fix69('public.submit_request(uuid,text,text,date,date,numeric,jsonb,text)', '      raise exception ''لا يوجد تسجيل حضور في هذا اليوم — اكتب وقت الحضور''; end if;', '      raise exception ''لا يوجد تسجيل حضور في هذا اليوم — اكتب وقت الحضور''; end if;
    declare a0 timestamptz := (select check_in from public.attendance where employee_id = me and day = p_from); b0 timestamptz;                    -- 0369: a time that has passed
    begin
      if nullif(p_payload->>''in'', '''') is not null then a0 := public.day_time(me, p_from, (p_payload->>''in'')::time); end if;
      if nullif(p_payload->>''out'', '''') is not null then b0 := public.riyadh_ts((a0 at time zone ''Asia/Riyadh'')::date, (p_payload->>''out'')::time); if b0 <= a0 then b0 := b0 + interval ''1 day''; end if; end if;
      if a0 > now() + interval ''2 minutes'' or b0 > now() + interval ''2 minutes'' then raise exception ''وقت البصمة المطلوب لم يأت بعد''; end if;
    end;');

-- the device: every punch of the days around, shift by shift
do $$ declare d text := pg_get_functiondef('public.att_device_apply(uuid,date,text)'::regprocedure); o1 text; o2 text;
begin
  if d ~ 'punch_groups' then return; end if;
  perform pg_temp.fix69('public.att_device_apply(uuid,date,text)', '  select min(p.at), max(p.at) into ti, tout from public.att_device_punches p
   where p.employee_id = p_emp and (p.at at time zone ''Asia/Riyadh'')::date = p_day;
  if ti is null then return false; end if;', '  select g.ti, coalesce(g.tout, g.ti) into ti, tout from public.punch_groups(p_emp, array(select p.at from public.att_device_punches p
     where p.employee_id = p_emp and p.at >= public.riyadh_ts(p_day - 2, ''00:00'') and p.at < public.riyadh_ts(p_day + 3, ''00:00''))) g where g.day = p_day;   -- 0369
  if ti is null then   -- a day the device made from a punch that turned out to be the end of the shift before
    delete from public.attendance where employee_id = p_emp and day = p_day and source = ''hr'' and note like ''جهاز البصمة: %'';
    return false; end if;');
end $$;
select pg_temp.fix69('public.att_device_push(text,text,jsonb)', 'if found then n := n + 1; insert into att_push_days values (emp, (t at time zone ''Asia/Riyadh'')::date) on conflict do nothing; end if;',
  'if found then n := n + 1; insert into att_push_days select emp, (t at time zone ''Asia/Riyadh'')::date + z from generate_series(-1, 1) z on conflict do nothing; insert into att_push_at values (emp, date_trunc(''second'', t)); end if;'),
  pg_temp.fix69('public.att_device_push(text,text,jsonb)', '  for x in select * from jsonb_array_elements(p_rows) loop', '  create temp table if not exists att_push_at(emp uuid, at timestamptz) on commit drop;                                                            -- 0369
  for x in select * from jsonb_array_elements(p_rows) loop'),
  pg_temp.fix69('public.att_device_push(text,text,jsonb)', '  for k in select * from att_push_days loop
    if public.att_device_apply(k.emp, k.day, dv.name) then ap := ap + 1; end if;
  end loop;
  delete from att_push_days where true;', '  for k in select x.emp, x.day from att_push_days x order by 1, 2 loop
    continue when not public.att_device_apply(k.emp, k.day, dv.name);
    if exists(select 1 from public.attendance a, att_push_at y where a.employee_id = k.emp and a.day = k.day and y.emp = k.emp and y.at between a.check_in and coalesce(a.check_out, a.check_in)) then ap := ap + 1; end if;
  end loop;
  delete from att_push_days where true; delete from att_push_at where true;');

-- a device's file: the punches as they are, put together here where the shifts are known. p_rows: [{ no, at: ["2026-12-25 23:01", …] }], one row a person
create or replace function public.att_import_punches(p_company uuid, p_rows jsonb, p_check boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r jsonb; e uuid; n int := 0; bad int := 0; unknown text[] := '{}'; msg text; g record; ex public.attendance; rid uuid; s public.shifts;
begin
  perform public.require_role(p_company, array['owner','admin','hr']);
  if jsonb_typeof(p_rows) <> 'array' or (select coalesce(sum(jsonb_array_length(x->'at')), 0) from jsonb_array_elements(p_rows) x where jsonb_typeof(x->'at') = 'array') > 60000 then raise exception 'الملف كبير أو غير صحيح (حتى 20,000 يوم في المرة)'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    select id into e from public.employees where company_id = p_company and emp_no = btrim(r->>'no');
    if e is null then unknown := unknown || btrim(r->>'no'); continue; end if;
    begin
      for g in select * from public.punch_groups(e, array(select (z.value::timestamp) at time zone 'Asia/Riyadh' from jsonb_array_elements_text(r->'at') z)) loop
        if g.ti > now() + interval '5 minutes' then continue; end if;
        if p_check then n := n + 1; continue; end if;
        begin
          perform public.not_own_pay(p_company, e); perform public.att_lock_check(e, g.day);
          select * into ex from public.attendance where employee_id = e and day = g.day;
          if ex.id is null then s := public.employee_shift_on(e, g.day);
            insert into public.attendance(company_id, employee_id, day, shift_id, check_in, check_out, source, note) values (p_company, e, g.day, s.id, g.ti, g.tout, 'hr', 'استيراد من جهاز البصمة') returning id into rid;
          else rid := ex.id; update public.attendance set check_in = g.ti, check_out = g.tout, source = 'hr', note = 'استيراد من جهاز البصمة', updated_by = auth.uid(), updated_at = now() where id = rid; end if;
          perform public.att_recalc(rid); n := n + 1;
        exception when others then bad := bad + 1; msg := sqlerrm; end;
      end loop;
    exception when others then bad := bad + 1; msg := sqlerrm; end;
  end loop;
  return jsonb_build_object('days', n, 'failed', bad, 'last_error', msg, 'unknown', to_jsonb(unknown));
end $$;
revoke all on function public.att_import_punches(uuid, jsonb, boolean) from public, anon;
grant execute on function public.att_import_punches(uuid, jsonb, boolean) to authenticated;

-- «حضوري»: the shift the button now acts on, and what it does
create or replace function public.my_clock_state(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); a public.attendance; d date; s public.shifts;
begin
  if me is null then raise exception 'حسابك غير مربوط بسجل موظف' using errcode = '42501'; end if;
  a := public.att_open(me, now()); d := coalesce(a.day, public.punch_day(me, now()));
  if a.id is null then select * into a from public.attendance where employee_id = me and day = d; end if;
  s := public.employee_shift_on(me, d);
  return jsonb_build_object('day', d, 'check_in', a.check_in, 'check_out', a.check_out, 'late_min', a.late_min, 'work', coalesce(public.is_workday(me, d), false),
    'shift', s.name, 'start', left(s.start_time::text, 5), 'end', left(s.end_time::text, 5), 'over', (select now() > x.se from public.shift_span(me, d) x), 'cross', s.end_time <= s.start_time);
end $$;
revoke all on function public.my_clock_state(uuid) from public, anon;
grant execute on function public.my_clock_state(uuid) to authenticated;

/* ================= 2. a new record and its files, or neither =================
   The contract was saved (and the running one ended) before the file was looked at: a file that is refused left a contract nobody saw being made.
   As the caller: the row policies, the file rules and the functions' own checks decide, exactly as for the two calls this replaces. */
create or replace function public.save_with_files(p_kind text, p jsonb, p_files jsonb) returns uuid
language plpgsql security invoker set search_path = public as $$
declare k jsonb := jsonb_build_object('document', array['employee_documents','document_files','document_id'], 'agreement', array['agreements','agreement_files','agreement_id'],
    'company_doc', array['company_documents','company_document_files','company_document_id'], 'vehicle', array['vehicles','vehicle_files','vehicle_id'], 'inbox', array['supplier_inbox','supplier_inbox_files','inbox_id'],
    'announcement', array['company_announcements'], 'contract', array[null,'contract_files','contract_id'], 'custody', array[null,'custody_files','custody_id'], 'ticket', array[null,'it_files','ref_id'], 'corr', array[]::text[])->p_kind;
  v uuid; cols text; f jsonb; n int := coalesce(jsonb_array_length(nullif(p_files, 'null')), 0);
begin
  if k is null or jsonb_typeof(p) <> 'object' then raise exception 'بيانات غير مكتملة'; end if;
  if n > 5 then raise exception 'حتى 5 ملفات في المرة'; end if;
  if p_kind = 'contract' then
    v := public.contract_add((p->>'p_company')::uuid, (p->>'p_emp')::uuid, p->>'p_type', (p->>'p_start')::date, (p->>'p_end')::date, (p->>'p_monthly')::boolean, (p->>'p_clause')::boolean, p->>'p_notes');
  elsif p_kind = 'custody' then
    v := public.custody_save(null, (p->>'p_emp')::uuid, p->>'p_name', p->>'p_name_en', p->>'p_serial', (p->>'p_value')::numeric, (p->>'p_issued')::date, p->>'p_note');
  elsif p_kind = 'ticket' then
    v := public.it_ticket_new((p->>'p_company')::uuid, p->>'p_category', p->>'p_impact', p->>'p_urgency', p->>'p_subject', p->>'p_body', (p->>'p_asset')::uuid, (p->>'p_ci')::uuid, (p->>'p_kb')::uuid);
  elsif p_kind = 'corr' then v := public.corr_save((p->>'company_id')::uuid, p - 'company_id');
  else
    select string_agg(format('%I', a.attname), ', ' order by a.attnum) into cols from pg_attribute a
     where a.attrelid = format('public.%I', k->>0)::regclass and a.attnum > 0 and not a.attisdropped and p ? a.attname and a.attname <> 'id';
    execute format('insert into public.%1$I(%2$s) select %2$s from jsonb_populate_record(null::public.%1$I, $1) returning id', k->>0, cols) into v using p;
  end if;
  for f in select x.value from jsonb_array_elements(case when n > 0 then p_files else '[]'::jsonb end) with ordinality x order by x.ordinality loop
    if p_kind = 'announcement' then perform public.ann_file_add(v, f->>'file_name', f->>'mime', f->>'data');
    elsif p_kind = 'corr' then perform public.corr_file_add(v, f->>'file_name', f->>'mime', f->>'data');
    else execute format('insert into public.%I(company_id, file_name, mime, size, data, %I) values ($1, $2, $3, $4, $5, $6)', k->>1, k->>2)
      using coalesce(p->>'company_id', p->>'p_company')::uuid, f->>'file_name', f->>'mime', (f->>'size')::int, f->>'data', v; end if;
  end loop;
  return v;
end $$;
revoke all on function public.save_with_files(text, jsonb, jsonb) from public, anon;
grant execute on function public.save_with_files(text, jsonb, jsonb) to authenticated;

/* ================= 3. end of service: who may choose a reason, and what it asks =================
   Labor Law, the consolidated text (site/kb/labor_law.json): Art. 87 (a woman who ends the contract within six months of her marriage contract or three
   months of giving birth), Arts. 53 / 54 (inside the trial period only), Art. 74 (1 agreement, 2 the term ran out, 4 retirement age, 6 closing for good,
   7 the activity ended), Art. 75 (contracts without a term), Art. 77. A reason that cannot be true is refused; what only a person can judge is a note. */
create or replace function public.eos_fraction(p_reason text, p_years numeric) returns numeric language sql immutable as $$
  select case
    when p_reason in ('art80', 'probation') then 0
    when p_reason = 'resign' then case when p_years < 2 then 0 when p_years <= 5 then 1.0/3 when p_years < 10 then 2.0/3 else 1 end
    when p_reason in ('agree','expiry','employer','noreason','art81','resignw','resignfm','force','ret','disab','death','closure','activity') then 1
    else null end $$;

-- months counted in the calendar of the company's contracts (Art. 10), as cal_add_years
create or replace function public.cal_add_months(p_date date, p_months int, p_cal text) returns date
language plpgsql stable security definer set search_path = public as $$
declare h public.hijri_months; t public.hijri_months; n int;
begin
  if coalesce(p_cal, 'g') <> 'h' then return (p_date + make_interval(months => p_months))::date; end if;
  select * into h from public.hijri_months where g_start <= p_date order by g_start desc limit 1;
  n := h.hy * 12 + h.hm - 1 + p_months;
  select * into t from public.hijri_months where hy = n / 12 and hm = n % 12 + 1;
  if h.hy is null or t.hy is null then raise exception 'التاريخ خارج نطاق التقويم الهجري المتاح'; end if;
  return t.g_start + least(p_date - h.g_start + 1, t.days) - 1;
end $$;

-- f: gender, hire, trial_end, birth, contract (fixed | indefinite), contract_end, event (marriage | birth), event_on, notice_on, cal. → { err } or { notes: [] }
create or replace function public.eos_rule(p_reason text, p_end date, f jsonb) returns jsonb
language plpgsql stable set search_path = public as $$
declare notes text[] := '{}'; d date; lim date; ct text := f->>'contract'; ce date := (f->>'contract_end')::date; no date := (f->>'notice_on')::date; age int;
begin
  if public.eos_fraction(p_reason, 0) is null then return jsonb_build_object('err', 'اختر سبب انتهاء العلاقة'); end if;
  if p_reason = 'resignw' then
    if f->>'gender' = 'm' then return jsonb_build_object('err', 'المكافأة الكاملة عند الزواج أو الوضع للعاملة فقط (م87)'); end if;
    d := (f->>'event_on')::date;
    if coalesce(f->>'event', '') not in ('marriage', 'birth') or d is null then return jsonb_build_object('err', 'حدد هل السبب عقد الزواج أو الوضع، واكتب تاريخه (م87)', 'ask', 'event'); end if;
    lim := public.cal_add_months(d, case when f->>'event' = 'marriage' then 6 else 3 end, f->>'cal');
    if coalesce(least(no, p_end), p_end) < d then return jsonb_build_object('err', 'العقد أُنهي قبل تاريخ الزواج أو الوضع: المدة في المادة 87 تبدأ منه'); end if;
    if least(no, p_end) > lim then return jsonb_build_object('err', format('مضت المدة: تنتهي في %s (ستة أشهر من عقد الزواج أو ثلاثة أشهر من الوضع، م87)', lim)); end if;
    if p_end > lim then notes := notes || format('الإشعار داخل المدة وآخر يوم عمل بعد نهايتها في %s: راجع مختصا قبل الاعتماد (م87)', lim); end if;
  elsif p_reason = 'probation' then
    d := (f->>'trial_end')::date;
    if f ? 'hire' then
      if d is null then return jsonb_build_object('err', 'لا توجد فترة تجربة في ملف الموظف، فلا يُنهى العقد بسببها (م53)'); end if;
      if p_end > d then return jsonb_build_object('err', format('انتهت فترة التجربة في %s، فلا يُنهى العقد بسببها (م53 وم54)', d)); end if;
    else notes := notes || 'لا مكافأة إذا أُنهي العقد خلال فترة تجربة مكتوبة لا تزيد على 180 يوما (م53 وم54)'::text; end if;
  elsif p_reason = 'expiry' then
    if ct = 'indefinite' then return jsonb_build_object('err', 'عقد الموظف غير محدد المدة، فلا ينتهي بانتهاء مدته (م74/2)'); end if;
    if ce > p_end then return jsonb_build_object('err', format('مدة العقد تنتهي في %s: الإنهاء قبلها ليس انتهاء مدة (م74/2)', ce)); end if;
  elsif p_reason = 'employer' then
    if ct = 'fixed' and coalesce(ce > p_end, true) then notes := notes || 'المادة 75 للعقود غير محددة المدة، وعقده محدد المدة: إنهاؤه قبل مدته قد يستحق عنه تعويض المادة 77، راجع مختصا'::text; end if;
  elsif p_reason = 'ret' then
    d := (f->>'birth')::date; age := case when d is not null then extract(year from age(p_end, d))::int end;
    if age is null then notes := notes || 'تاريخ الميلاد غير مسجل: تأكد من بلوغ سن التقاعد (م74/4)'::text;
    elsif age < (case when f->>'gender' = 'f' then 55 else 60 end) then notes := notes || format('عمره %s سنة عند آخر يوم: سن التقاعد في المادة 74 ستون للعامل وخمس وخمسون للعاملة، ما لم تنص لائحة المنشأة على تقاعد مبكر', age); end if;
  elsif p_reason = 'agree' then notes := notes || 'يشترط أن تكون موافقة العامل كتابية (م74/1)'::text;
  elsif p_reason = 'art80' then notes := notes || 'الفسخ بلا مكافأة في حالات المادة 80 وحدها، وبعد إتاحة الفرصة للعامل ليبدي أسباب معارضته'::text;
  elsif p_reason = 'disab' then notes := notes || 'يثبت العجز بشهادة طبية معتمدة (م79)'::text;
  elsif p_reason = 'noreason' then notes := notes || 'إذا نص العقد على تعويض محدد فهو المستحق بدل المحسوب هنا (م77)'::text;
  end if;
  return jsonb_build_object('notes', to_jsonb(notes));
end $$;
revoke all on function public.eos_rule(text, date, jsonb), public.cal_add_months(date, int, text) from public, anon;
grant execute on function public.eos_rule(text, date, jsonb), public.cal_add_months(date, int, text) to authenticated;

-- the same from an employee's own file
create or replace function public.eos_check(p_emp uuid, p_end date, p_reason text, p_event text, p_on date, p_notice date, p_contract_end date) returns jsonb
language sql stable security definer set search_path = public as $$
  select public.eos_rule(p_reason, p_end, jsonb_build_object('gender', e.gender, 'hire', e.hire_date, 'trial_end', case when e.probation_end is not null then greatest(e.probation_end, public.probation_effective_end(e.id)) end, 'birth', e.birth_date,
           'contract', c.contract_type, 'contract_end', coalesce(p_contract_end, c.end_date), 'event', p_event, 'event_on', p_on, 'notice_on', p_notice, 'cal', co.contract_calendar))
    from public.employees e join public.companies co on co.id = e.company_id
    left join lateral (select * from public.contracts x where x.employee_id = e.id and x.start_date <= p_end order by (x.status = 'active') desc, x.start_date desc limit 1) c on true
   where e.id = p_emp $$;
revoke all on function public.eos_check(uuid, date, text, text, date, date, date) from public, anon, authenticated;

-- compensation of Art. 77 for a contract with a term: its remaining months, also where the screen does not name the end (off-cycle run, legal file)
select pg_temp.fix69('public.eos_for_employee(uuid,date,text,date)', '  if p_reason = ''noreason'' then                                  -- Art. 77', '  if p_reason = ''noreason'' then                                  -- Art. 77
    if p_contract_end is null then                                -- 0369: the end of his own contract when it has one
      select case when c.contract_type = ''fixed'' and c.end_date > p_end then c.end_date end into p_contract_end from public.contracts c where c.employee_id = p_emp and c.start_date <= p_end order by (c.status = ''active'') desc, c.start_date desc limit 1; end if;');

do $$ declare d text; f text;
begin
  -- the reason is checked where the sum is worked out, so no screen can show or save a sum the law does not give
  if to_regprocedure('public.settlement_calc(uuid,date,text,date,date)') is not null then
    d := pg_get_functiondef('public.settlement_calc(uuid,date,text,date,date)'::regprocedure);
    f := replace(d, 'p_notice_on date DEFAULT NULL::date)', 'p_notice_on date DEFAULT NULL::date, p_event text DEFAULT NULL::text, p_event_on date DEFAULT NULL::date)');
    f := replace(f, '  select * into x from public.eos_for_employee(p_emp, p_end, p_reason, p_contract_end);', '  v_chk := public.eos_check(p_emp, p_end, p_reason, p_event, p_event_on, p_notice_on, p_contract_end);   -- 0369
  if v_chk ? ''err'' then raise exception ''%'', v_chk->>''err''; end if;
  select * into x from public.eos_for_employee(p_emp, p_end, p_reason, p_contract_end);');
    f := replace(f, 'declare v_non date;', 'declare v_chk jsonb; v_non date;');
    f := replace(f, '''advance'', adv, ''due_on''', '''advance'', adv, ''notes'', v_chk->''notes'', ''event'', p_event, ''event_on'', p_event_on, ''due_on''');
    if strpos(f, 'v_chk->''notes''') = 0 or strpos(f, 'p_event_on date DEFAULT') = 0 or strpos(f, 'v_chk ? ''err''') = 0 then raise exception '0369: settlement_calc changed'; end if;
    drop function public.settlement_calc(uuid, date, text, date, date); execute f;
    d := pg_get_functiondef('public.settlement_save(uuid,date,text,date,date)'::regprocedure);
    f := replace(d, 'p_notice_on date DEFAULT NULL::date)', 'p_notice_on date DEFAULT NULL::date, p_event text DEFAULT NULL::text, p_event_on date DEFAULT NULL::date)');
    f := replace(f, 'public.settlement_calc(p_emp, p_end, p_reason, p_contract_end, p_notice_on)', 'public.settlement_calc(p_emp, p_end, p_reason, p_contract_end, p_notice_on, p_event, p_event_on)');
    if strpos(f, 'p_notice_on, p_event, p_event_on)') = 0 or strpos(f, 'p_event_on date DEFAULT') = 0 then raise exception '0369: settlement_save changed'; end if;
    drop function public.settlement_save(uuid, date, text, date, date); execute f;
    d := pg_get_functiondef('public.pay_oc_fill_settlement(uuid,uuid,date,text,numeric)'::regprocedure);
    f := replace(d, 'p_deductions numeric DEFAULT 0)', 'p_deductions numeric DEFAULT 0, p_event text DEFAULT NULL::text, p_event_on date DEFAULT NULL::date)');
    f := replace(f, '  select * into x from public.eos_for_employee(p_emp, p_end, p_reason, null);', '  if public.eos_check(p_emp, p_end, p_reason, p_event, p_event_on, null, null) ? ''err'' then raise exception ''%'', public.eos_check(p_emp, p_end, p_reason, p_event, p_event_on, null, null)->>''err''; end if;   -- 0369
  select * into x from public.eos_for_employee(p_emp, p_end, p_reason, null);');
    if strpos(f, 'eos_check') = 0 or strpos(f, 'p_event_on date DEFAULT') = 0 then raise exception '0369: pay_oc_fill_settlement changed'; end if;
    drop function public.pay_oc_fill_settlement(uuid, uuid, date, text, numeric); execute f;
  end if;
end $$;
revoke all on function public.settlement_calc(uuid, date, text, date, date, text, date), public.settlement_save(uuid, date, text, date, date, text, date), public.pay_oc_fill_settlement(uuid, uuid, date, text, numeric, text, date) from public, anon;
grant execute on function public.settlement_calc(uuid, date, text, date, date, text, date), public.settlement_save(uuid, date, text, date, date, text, date), public.pay_oc_fill_settlement(uuid, uuid, date, text, numeric, text, date) to authenticated;

-- the reason kept in the employee's file: the one only a woman can have
create or replace function public.employees_end_reason() returns trigger language plpgsql set search_path = public as $$
begin
  if new.end_reason = 'resignw' and new.gender = 'm' and (tg_op = 'INSERT' or new.end_reason is distinct from old.end_reason or new.gender is distinct from old.gender) then
    raise exception 'المكافأة الكاملة عند الزواج أو الوضع للعاملة فقط (م87)' using errcode = '23514'; end if;
  return new;
end $$;
revoke all on function public.employees_end_reason() from public, anon, authenticated;
drop trigger if exists employees_end_reason on public.employees;
create trigger employees_end_reason before insert or update of end_reason, gender on public.employees for each row execute function public.employees_end_reason();

/* ================= 4. a candidate's nationality and gender: unknown until somebody says ================= */
alter table public.candidates alter column is_saudi drop not null, alter column is_saudi drop default, alter column gender drop not null, alter column gender drop default;
-- those who came by the public page, e-mail or a referral never answered; without an ID number and not hired yet, the old default is taken back
update public.candidates set is_saudi = null, gender = case when source = 'careers' or source like 'mail%' then null else gender end
 where stage <> 'hired' and employee_id is null and nullif(national_id, '') is null and is_saudi and (source in ('careers', 'referral') or source like 'mail%');
select pg_temp.fix69('public.referral_submit(uuid,uuid,jsonb)', 'case when p->>''gender'' = ''f'' then ''f'' else ''m'' end', 'case when p->>''gender'' in (''f'', ''m'') then p->>''gender'' end'),
  pg_temp.fix69('public.hire_candidate(uuid,jsonb)', '  if coalesce((p_emp->>''basic'')::numeric, -1) < 0 then', '  -- 0369: what the hiring says goes first, then what the candidate''s record holds; never a guess
  if nullif(p_emp->>''nationality'', '''') is not null then c.is_saudi := p_emp->>''nationality'' = ''SA''; end if;
  if p_emp->>''gender'' in (''m'', ''f'') then c.gender := p_emp->>''gender''; end if;
  if c.is_saudi is null or c.gender is null then raise exception ''حدد جنسية المرشح وجنسه قبل التعيين: عليهما التأمينات والتوطين والإجازات''; end if;
  if coalesce((p_emp->>''basic'')::numeric, -1) < 0 then'),
  pg_temp.fix69('public.hire_candidate(uuid,jsonb)', '  perform set_config(''waad.hiring'', ''on'', true);', '  if nullif(p_emp->>''nationality'', '''') is not null or nullif(p_emp->>''gosi_new'', '''') is not null then
    update public.employees set nationality = coalesce(nullif(p_emp->>''nationality'', ''''), nationality), gosi_new = coalesce(nullif(p_emp->>''gosi_new'', '''')::boolean, gosi_new) where id = eid; end if;
  perform set_config(''waad.hiring'', ''on'', true);');

/* ================= 5. one way to search Arabic text (the twin of app/src/arkey.js) ================= */
-- plain Arabic and Latin text needs seven letters only; marks, tatweel, other digits and Persian or Urdu letters take the longer list (an eighth of the time)
create or replace function public.ar_key(t text) returns text language sql immutable parallel safe as $$
  select case when t ~ U&'[^ -~\0621-\063A\0641-\064A]' then replace(translate(lower(coalesce(t, '')),
    U&'\0623\0625\0622\0671\0649\06CC\06D0\0626\0624\0629\06C3\06C1\06BE\06D5\06A9\0660\0661\0662\0663\0664\0665\0666\0667\0668\0669\06F0\06F1\06F2\06F3\06F4\06F5\06F6\06F7\06F8\06F9\064B\064C\064D\064E\064F\0650\0651\0652\0653\0654\0655\0656\0657\0658\0659\065A\065B\065C\065D\065E\065F\0670\0640\200B\200C\200D\200E\200F\202A\202B\202C\202D\202E\2066\2067\2068\2069',
    U&'\0627\0627\0627\0627\064A\064A\064A\064A\0648\0647\0647\0647\0647\0647\0643' || '01234567890123456789'), U&'\0639\0628\062F \0627\0644', U&'\0639\0628\062F\0627\0644')
    else replace(translate(lower(coalesce(t, '')), U&'\0623\0625\0622\0649\0626\0624\0629', U&'\0627\0627\0627\064A\064A\0648\0647'), U&'\0639\0628\062F \0627\0644', U&'\0639\0628\062F\0627\0644') end $$;
-- the words of a search as patterns: `ar_key(…) like all ((select ar_words(q))::text[])`; nothing typed = everything
create or replace function public.ar_words(q text) returns text[] language sql immutable parallel safe set search_path = public as $$
  select coalesce(array_agg('%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%'), '{}') from regexp_split_to_table(btrim(public.ar_key(q)), '\s+') w where w <> '' $$;
grant execute on function public.ar_key(text), public.ar_words(text) to authenticated, service_role;
revoke all on function public.ar_key(text), public.ar_words(text) from public, anon;
grant execute on function public.ar_key(text), public.ar_words(text) to authenticated;

select pg_temp.fix69('public.batch_list(uuid,uuid,text,uuid)', '(coalesce(btrim(p_q), '''') = '''' or b.batch ilike k or b.item_id in (select z.id from public.items z where z.company_id = p_company and (z.code ilike k or z.name ilike k)))',
    '(coalesce(btrim(p_q), '''') = '''' or b.batch ilike k or b.item_id in (select z.id from public.items z where z.company_id = p_company and public.ar_key(concat_ws('' '', z.code, z.name, z.name_en)) like all ((select public.ar_words(p_q))::text[])))'),
  pg_temp.fix69('public.corr_page(uuid,text,text,boolean,integer)', '(nullif(btrim(coalesce(p_q, '''')), '''') is null or x.no ilike ''%'' || btrim(p_q) || ''%'' or x.party ilike ''%'' || btrim(p_q) || ''%'' or x.subject ilike ''%'' || btrim(p_q) || ''%'' or x.their_no ilike ''%'' || btrim(p_q) || ''%'')',
    'public.ar_key(concat_ws('' '', x.no, x.party, x.subject, x.their_no)) like all ((select public.ar_words(p_q))::text[])'),
  pg_temp.fix69('public.crm_page(uuid,uuid,text,text,integer,integer)', '(coalesce(btrim(p_q), '''') = '''' or x.no ilike k or x.title ilike k or x.prospect ilike k or x.contact_name ilike k or x.email ilike k or p.name ilike k or (pk is not null and x.phone_key = pk))',
    '(public.ar_key(concat_ws('' '', x.no, x.title, x.prospect, x.contact_name, x.email, p.name, p.name_en)) like all ((select public.ar_words(p_q))::text[]) or (pk is not null and x.phone_key = pk))'),
  pg_temp.fix69('public.items_page(uuid,text,text,integer,integer)', '(coalesce(btrim(p_q), '''') = '''' or i.code ilike k or i.name ilike k or i.name_en ilike k or i.barcode ilike k or i.category ilike k)',
    'public.ar_key(concat_ws('' '', i.code, i.name, i.name_en, i.barcode, i.category)) like all ((select public.ar_words(p_q))::text[])'),
  pg_temp.fix69('public.journal_search(uuid,jsonb,integer,integer)', '(x is null or j.memo ilike ''%'' || x || ''%'' or exists(select 1 from public.journal_lines l where l.entry_id = j.id and l.memo ilike ''%'' || x || ''%''))',
    '(x is null or public.ar_key(j.memo) like all ((select public.ar_words(p->>''q''))::text[]) or exists(select 1 from public.journal_lines l where l.entry_id = j.id and public.ar_key(l.memo) like all ((select public.ar_words(p->>''q''))::text[])))'),
  pg_temp.fix69('public.lessons_search(uuid,text,text)', '(nullif(btrim(coalesce(p_q, '''')), '''') is null or x.what ilike ''%'' || btrim(p_q) || ''%'' or x.lesson ilike ''%'' || btrim(p_q) || ''%'' or x.tags ilike ''%'' || btrim(p_q) || ''%'')',
    'public.ar_key(concat_ws('' '', x.what, x.lesson, x.tags)) like all ((select public.ar_words(p_q))::text[])'),
  pg_temp.fix69('public.party_find(uuid,text,text,integer)', '(k.s = '''' or p.name ilike k.pat or p.name_en ilike k.pat or p.phone like k.pat or p.vat_no like k.pat or p.cr_no like k.pat)',
    'public.ar_key(concat_ws('' '', p.name, p.name_en, p.phone, p.vat_no, p.cr_no)) like all ((select public.ar_words(p_q))::text[])'),
  pg_temp.fix69('public.party_find(uuid,text,text,integer)', '(k.s <> '''' and p.name ilike k.pre) desc', '(k.s <> '''' and public.ar_key(p.name) like public.ar_key(k.pre)) desc'),
  pg_temp.fix69('public.po_page(uuid,text,text,integer,integer)', '(coalesce(btrim(p_q), '''') = '''' or o.no ilike k or p.name ilike k or p.name_en ilike k or o.note ilike k)',
    'public.ar_key(concat_ws('' '', o.no, p.name, p.name_en, o.note)) like all ((select public.ar_words(p_q))::text[])'),
  pg_temp.fix69('public.pr_items(uuid,text)', '(name ilike k or code ilike k or name_en ilike k or barcode ilike k)', 'public.ar_key(concat_ws('' '', name, code, name_en, barcode)) like all ((select public.ar_words(p_q))::text[])'),
  pg_temp.fix69('public.resource_find(uuid,jsonb)', '(q = '''' or e.full_name ilike ''%'' || q || ''%'' or coalesce(e.job_title, '''') ilike ''%'' || q || ''%'')', 'public.ar_key(concat_ws('' '', e.full_name, e.full_name_en, e.emp_no, e.job_title)) like all ((select public.ar_words(q))::text[])'),
  pg_temp.fix69('public.sanction_parties(uuid,text,integer)', 'and (name ilike q or name_en ilike q))', 'and public.ar_key(concat_ws('' '', name, name_en)) like all ((select public.ar_words(p_q))::text[]))'),
  pg_temp.fix69('public.sanction_parties(uuid,text,integer)', 'and (p.name ilike q or p.name_en ilike q)', 'and public.ar_key(concat_ws('' '', p.name, p.name_en)) like all ((select public.ar_words(p_q))::text[])'),
  pg_temp.fix69('public.so_page(uuid,text,text,text,integer,integer)', '(coalesce(btrim(p_q), '''') = '''' or x.no ilike k or p.name ilike k or p.name_en ilike k or x.note ilike k)', 'public.ar_key(concat_ws('' '', x.no, p.name, p.name_en, x.note)) like all ((select public.ar_words(p_q))::text[])'),
  pg_temp.fix69('public.tickets_page(uuid,text,uuid,text,integer,integer)', '(coalesce(btrim(p_q), '''') = '''' or t.no ilike k or t.subject ilike k or t.contact ilike k or t.serial ilike k or p.name ilike k)', 'public.ar_key(concat_ws('' '', t.no, t.subject, t.contact, t.serial, p.name, p.name_en)) like all ((select public.ar_words(p_q))::text[])'),
  pg_temp.fix69('public.visitor_page(uuid,date,date,text,integer)', '(nullif(btrim(coalesce(p_q, '''')), '''') is null or v.name ilike ''%'' || btrim(p_q) || ''%'' or v.from_org ilike ''%'' || btrim(p_q) || ''%'' or v.badge ilike ''%'' || btrim(p_q) || ''%'')',
    'public.ar_key(concat_ws('' '', v.name, v.from_org, v.badge)) like all ((select public.ar_words(p_q))::text[])');
do $$ declare d text := pg_get_functiondef('public.pool_search(uuid,text,text[])'::regprocedure); a int; b int;
begin
  if d ~ 'ar_words' then return; end if;
  a := strpos(d, '(q is null or c.full_name ilike'); b := strpos(d, 'or coalesce(c.cv_match::text, '''') ilike ''%'' || q || ''%'')');
  if a = 0 or b < a then raise exception '0369: pool_search changed'; end if;
  execute substr(d, 1, a - 1) || '(public.ar_key(concat_ws('' '', c.full_name, c.full_name_en, c.notes, o.title, array_to_string(c.skills, '' ''))) like all ((select public.ar_words(q))::text[]) ' || substr(d, b);
end $$;

-- the search of Ctrl+K: one question instead of six, as the person himself (his row policies decide what he finds)
create or replace function public.quick_find(p_company uuid, p_q text) returns jsonb
language plpgsql stable security invoker set search_path = public as $$
declare w text[] := public.ar_words(p_q); one text := '%' || replace(replace(replace(btrim(coalesce(p_q, '')), '\', '\\'), '%', '\%'), '_', '\_') || '%';
begin
  if length(btrim(coalesce(p_q, ''))) < 2 or cardinality(w) = 0 then return '{}'; end if;
  return jsonb_build_object(
    'emp', case when public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_emp') then coalesce((select jsonb_agg(to_jsonb(x)) from (select e.id, e.full_name, e.emp_no from public.employees e where e.company_id = p_company
              and public.ar_key(concat_ws(' ', e.full_name, e.full_name_en, e.emp_no, e.national_id, e.phone)) like all (w) order by (e.end_date is not null and e.end_date < public.riyadh_today()), e.emp_no limit 6) x), '[]') end,
    'party', coalesce((select jsonb_agg(to_jsonb(x)) from (select p.id, p.name, p.kind from public.parties p where p.company_id = p_company and public.ar_key(concat_ws(' ', p.name, p.name_en, p.vat_no, p.phone)) like all (w) order by (p.active is false), p.name limit 6) x), '[]'),
    'inv', coalesce((select jsonb_agg(to_jsonb(x)) from (select i.id, i.no, i.date, i.total from public.sales_invoices i where i.company_id = p_company and i.no ilike one order by i.date desc limit 5) x), '[]'),
    'bill', coalesce((select jsonb_agg(to_jsonb(x)) from (select i.id, i.no, i.date, i.total from public.purchase_bills i where i.company_id = p_company and (i.no ilike one or i.supplier_ref ilike one) order by i.date desc limit 5) x), '[]'),
    'item', coalesce((select jsonb_agg(to_jsonb(x)) from (select i.id, i.code, i.name from public.items i where i.company_id = p_company and public.ar_key(concat_ws(' ', i.name, i.name_en, i.code, i.barcode)) like all (w) order by i.code limit 5) x), '[]'),
    'lead', coalesce((select jsonb_agg(to_jsonb(x)) from (select l.id, l.no, l.title from public.crm_leads l where l.company_id = p_company and public.ar_key(concat_ws(' ', l.title, l.prospect, l.no)) like all (w) order by l.no desc limit 5) x), '[]'));
end $$;
revoke all on function public.quick_find(uuid, text) from public, anon;
grant execute on function public.quick_find(uuid, text) to authenticated;

/* ================= 6. deleting a department =================
   Its chat is made by the system, and a chat is never deleted: the department could not go either. Now the chat is archived under the department's
   name and stays in the company's records; without messages it has nothing to keep. */
alter table public.chat_channels drop constraint if exists chat_channels_kind_check;
alter table public.chat_channels add constraint chat_channels_kind_check check ((kind = 'dm' and members is not null and array_length(members, 1) = 2) or (kind = 'channel' and name is not null)
  or (kind = 'group' and name is not null and members is not null and cardinality(members) between 2 and 500) or (kind = 'dept' and (dept_id is not null or archived_at is not null)) or (kind = 'team' and lead_emp is not null) or kind in ('exec', 'managers'));
alter table public.chat_channels drop constraint if exists chat_channels_dept_id_fkey;
alter table public.chat_channels add constraint chat_channels_dept_id_fkey foreign key (dept_id) references public.departments(id) on delete set null;
create or replace function public.departments_chat_close() returns trigger language plpgsql security definer set search_path = public as $$
begin
  update public.chat_channels set archived_at = coalesce(archived_at, now()), archived_by = coalesce(archived_by, auth.uid()), name = coalesce(name, left(btrim(old.name) || case when length(btrim(old.name)) < 2 then ' .' else '' end, 60)) where dept_id = old.id and kind = 'dept';
  return old;
end $$;
revoke all on function public.departments_chat_close() from public, anon, authenticated;
drop trigger if exists departments_chat_close on public.departments;
create trigger departments_chat_close before delete on public.departments for each row execute function public.departments_chat_close();

/* ================= 7. one head count =================
   At work today = hired, and the last day not passed (hr_kpi_ref, the HR dashboard). The home card left out everybody with a last day still to come,
   and a period that ends after today (this month) already left out those who go before its end. */
select pg_temp.fix69('public.home_figures(uuid)', 'where e.company_id = p_company and e.end_date is null)', 'where e.company_id = p_company and e.hire_date <= public.riyadh_today() and (e.end_date is null or e.end_date >= public.riyadh_today()))');
do $$ declare d text := pg_get_functiondef('public.company_analytics(uuid,date,date,text)'::regprocedure); f text;
begin
  if d ~ 'least\(p_to, public\.riyadh_today\(\)\)' then return; end if;
  f := regexp_replace(d, '(e\.)?hire_date <= p_to and \((e\.)?end_date is null or (e\.)?end_date >= p_to\)', '\1hire_date <= least(p_to, public.riyadh_today()) and (\2end_date is null or \3end_date >= least(p_to, public.riyadh_today()))', 'g');
  if f = d then raise exception '0369: company_analytics changed'; end if;
  execute f;
end $$;
