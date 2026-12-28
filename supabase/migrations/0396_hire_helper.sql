-- 0396: the recruitment helper (owner's request, 28 December 2026: «مساعد ينفذ المهام» with no outside service). Rules and arithmetic only:
-- it prepares the whole job and a person approves it; nobody is rejected, moved or written to by itself.
-- 1. hire_sheet: an opening's candidates with what their CV analysis found, in one request (500 candidates = one call). Name, age, gender,
--    nationality and photo are not in the answer beyond the name and the contact HR needs: the groups are made from the requirements only.
-- 2. hire_stage_set: the ticked candidates move to the next stage in one go. Never to «مرفوض» or «تم التعيين», never backwards.
-- 3. interview_busy: when the chosen interviewers are free: approved leave and trips, public holidays, their own shift and weekly rest, their
--    other interviews, rooms they booked or were invited to, and the meetings of the boards and committees they sit on.
-- 4. interview_plan: the approved list becomes slots (slot_add), booked for a candidate (slot_book) or opened to them by link (slot_link),
--    all or nothing. A meeting room chosen for it is booked with each interview and released when the interview is cancelled.

alter table public.interview_slots add column if not exists room_booking_id uuid references public.room_bookings(id) on delete set null;
create index if not exists interview_slots_room_booking_fk on public.interview_slots(room_booking_id);

create or replace function public.interview_room_free() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if old.room_booking_id is not null and old.starts_at > now() then
    update public.room_bookings set status = 'cancelled' where id = old.room_booking_id and company_id = old.company_id and status in ('booked','pending'); end if;
  return null;
end $$;
revoke all on function public.interview_room_free() from public, anon, authenticated;
drop trigger if exists interview_room_free_u on public.interview_slots;
create trigger interview_room_free_u after update of status on public.interview_slots for each row when (new.status = 'cancelled' and old.status <> 'cancelled') execute function public.interview_room_free();
drop trigger if exists interview_room_free_d on public.interview_slots;
create trigger interview_room_free_d after delete on public.interview_slots for each row when (old.status = 'open') execute function public.interview_room_free();

-- who may use the helper on this opening (and the opening itself)
create or replace function public.hire_need(p_opening uuid) returns public.job_openings language plpgsql stable security definer set search_path = public as $$
declare o public.job_openings;
begin
  select * into o from public.job_openings where id = p_opening;
  if o.id is null or not coalesce(public.hr4_can(o.company_id, 'hr_recruit'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.doc_scope_need('job_openings', p_opening);
  return o;
end $$;
revoke all on function public.hire_need(uuid) from public, anon, authenticated;

create or replace function public.hire_sheet(p_opening uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare o public.job_openings := public.hire_need(p_opening); lim boolean := public.branch_scope(o.company_id) is not null;
begin
  return jsonb_build_object(
    'opening', jsonb_build_object('id', o.id, 'title', o.title, 'title_en', o.title_en, 'status', o.status, 'jd_id', o.jd_id, 'requirements', o.requirements, 'cv_reqs', o.cv_reqs),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'full_name', c.full_name, 'full_name_en', c.full_name_en, 'phone', c.phone, 'email', c.email, 'stage', c.stage, 'interview_at', c.interview_at,
          'score', c.cv_score, 'cv', f.at is not null,
          'fresh', coalesce(c.cv_match->'req' = o.cv_reqs and c.cv_at >= coalesce(f.at, c.cv_at), false),
          'm', case when c.cv_match is not null then jsonb_build_object('matched', c.cv_match->'matched', 'missing', c.cv_match->'missing', 'nice_matched', c.cv_match->'nice_matched', 'years', c.cv_match->'years', 'edu', c.cv_match->'edu',
                 'langs', c.cv_match->'langs', 'certs', c.cv_match->'certs', 'file', c.cv_match->'file') end) order by c.cv_score desc nulls last, c.created_at, c.id)
        from public.candidates c left join lateral (select max(x.created_at) at from public.candidate_files x where x.candidate_id = c.id) f on true
       where c.opening_id = o.id and c.company_id = o.company_id and c.stage not in ('hired', 'rejected')
         and (not lim or c.id in (select public.scoped_rows('candidates')))), '[]'::jsonb));
end $$;

create or replace function public.hire_stage_set(p_opening uuid, p_ids uuid[], p_stage text) returns int language plpgsql security definer set search_path = public as $$
declare o public.job_openings := public.hire_need(p_opening); n int; lim boolean := public.branch_scope(o.company_id) is not null;
begin
  if coalesce(p_stage, '') not in ('screening', 'interview') then raise exception 'اختر الفرز الأولي أو المقابلة'; end if;
  if cardinality(coalesce(p_ids, '{}')) not between 1 and 2000 then raise exception 'اختر المرشحين أولا'; end if;
  update public.candidates c set stage = p_stage
   where c.id = any(p_ids) and c.opening_id = o.id and c.company_id = o.company_id and (c.stage = 'applied' or (c.stage = 'screening' and p_stage = 'interview'))
     and (not lim or c.id in (select public.scoped_rows('candidates')));
  get diagnostics n = row_count;
  return n;
end $$;

-- one person's day in minutes from midnight in Riyadh: {off} when he is away, else his shift {f, t} when he has one, and what already fills it.
-- Only the kind of what fills it is told, never the subject of a meeting. In Ramadan the shorter hours count for everybody, so that nobody's
-- religion can be read from his free time.
create or replace function public.interview_day(p_company uuid, p_emp uuid, p_day date) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare s public.shifts; ex boolean; k text; c public.companies; f int; t int; b jsonb; d0 timestamp := p_day::timestamp; d1 timestamp := p_day::timestamp + interval '1 day';
begin
  if exists(select 1 from public.holidays h where h.company_id = p_company and h.day = p_day) then return jsonb_build_object('off', 'holiday'); end if;
  select q.kind into k from public.requests q where q.company_id = p_company and q.employee_id = p_emp and q.kind in ('leave', 'trip') and q.status = 'approved' and p_day between q.from_date and coalesce(q.to_date, q.from_date) limit 1;
  if k is not null then return jsonb_build_object('off', k); end if;
  s := public.employee_shift(p_emp);
  if s.id is not null or exists(select 1 from public.shift_roster r where r.employee_id = p_emp and r.day = p_day) then
    if not public.is_workday(p_emp, p_day) then return jsonb_build_object('off', 'rest'); end if;
    s := public.employee_shift_on(p_emp, p_day);
    select e.att_exempt into ex from public.employees e where e.id = p_emp;
    if s.id is not null and not coalesce(ex, false) then   -- who is exempt from attendance has rest days but no fixed hours
      select * into c from public.companies where id = p_company;
      f := extract(epoch from s.start_time)::int / 60; t := f + public.span_min(s.start_time, s.end_time);
      if coalesce(p_day between c.ramadan_from and c.ramadan_to, false) then
        if s.ramadan_start is not null then f := extract(epoch from s.ramadan_start)::int / 60; t := f + public.span_min(s.ramadan_start, s.ramadan_end);
        elsif c.ramadan_hours is not null then f := extract(epoch from coalesce(c.ramadan_start, s.start_time))::int / 60; t := f + least(t - (extract(epoch from s.start_time)::int / 60), round(c.ramadan_hours * 60)::int + s.break_min); end if;
      end if;
    end if;
  end if;
  select coalesce(jsonb_agg(jsonb_build_array(greatest(0, floor(extract(epoch from x.a - d0) / 60)::int), least(1440, ceil(extract(epoch from x.z - d0) / 60)::int), x.k) order by x.a), '[]') into b from (
    select i.starts_at at time zone 'Asia/Riyadh' a, (i.starts_at + make_interval(mins => i.minutes)) at time zone 'Asia/Riyadh' z, 'interview' k from public.interview_slots i
     where i.company_id = p_company and i.status = 'open' and i.interviewers && array[p_emp] and i.starts_at > (d0 at time zone 'Asia/Riyadh') - interval '4 hours' and i.starts_at < d1 at time zone 'Asia/Riyadh'
    union all
    select r.starts_at, r.ends_at, 'meeting' from public.room_bookings r where r.company_id = p_company and r.status in ('booked', 'pending') and r.starts_at < d1 and r.ends_at > d0 and (r.employee_id = p_emp or p_emp = any(r.people))
       and not exists(select 1 from public.interview_slots i where i.room_booking_id = r.id)
    union all   -- a planned board or committee meeting has no end time yet: two hours are kept for it
    select g.at at time zone 'Asia/Riyadh', coalesce(g.ended_at, g.at + interval '2 hours') at time zone 'Asia/Riyadh', 'meeting' from public.gov_meetings g
     where g.company_id = p_company and g.status = 'planned' and g.at < d1 at time zone 'Asia/Riyadh' and g.at > (d0 at time zone 'Asia/Riyadh') - interval '12 hours'
       and exists(select 1 from public.gov_members m where m.body_id = g.body_id and m.employee_id = p_emp and (m.until is null or m.until >= p_day))) x where x.a < d1 and x.z > d0;
  return jsonb_strip_nulls(jsonb_build_object('f', f, 't', t)) || jsonb_build_object('busy', b);
end $$;
revoke all on function public.interview_day(uuid, uuid, date) from public, anon, authenticated;

create or replace function public.interview_people_need(p_company uuid, p_emps uuid[], p_room uuid) returns void language plpgsql stable security definer set search_path = public as $$
begin
  if cardinality(coalesce(p_emps, '{}')) not between 1 and 10 then raise exception 'اختر من مقابِل إلى 10 مقابِلين'; end if;
  if exists(select 1 from unnest(p_emps) x where x is null or not exists(select 1 from public.employees e where e.id = x and e.company_id = p_company and (e.end_date is null or e.end_date >= public.riyadh_today()))
        or not coalesce(public.emp_branch_ok(p_company, x), false)) then raise exception 'المقابِل غير موجود'; end if;
  if p_room is not null and not exists(select 1 from public.rooms r where r.id = p_room and r.company_id = p_company and r.active) then raise exception 'القاعة غير موجودة'; end if;
end $$;
revoke all on function public.interview_people_need(uuid, uuid[], uuid) from public, anon, authenticated;

create or replace function public.interview_busy(p_opening uuid, p_emps uuid[], p_from date, p_to date, p_room uuid default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare o public.job_openings := public.hire_need(p_opening);
begin
  perform public.interview_people_need(o.company_id, p_emps, p_room);
  if p_from is null or p_to is null or p_from < public.riyadh_today() or p_to < p_from or p_to - p_from > 30 then raise exception 'اختر مدة من اليوم فصاعدا لا تزيد على 31 يوما'; end if;
  return (select jsonb_agg(jsonb_build_object('d', d::date, 'dow', extract(dow from d)::int,
      'emps', (select jsonb_agg(jsonb_build_object('id', e) || public.interview_day(o.company_id, e, d::date)) from (select distinct unnest(p_emps) e) z),
      'room', case when p_room is not null then coalesce((select jsonb_agg(jsonb_build_array(greatest(0, floor(extract(epoch from r.starts_at - d) / 60)::int), least(1440, ceil(extract(epoch from r.ends_at - d) / 60)::int), 'room') order by r.starts_at)
          from public.room_bookings r where r.room_id = p_room and r.status in ('booked', 'pending') and r.starts_at < d + interval '1 day' and r.ends_at > d), '[]'::jsonb) else '[]'::jsonb end) order by d)
    from generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') d);
end $$;

-- p: {mode, place, link, minutes, people: [employee], room, days, how: 'link'|'each', slots: [{at, cand, own}], cands: [candidate]}
-- «own»: a time HR wrote by hand knowing it is outside a shift or over a meeting; another interview at the same time is refused whatever it says
create or replace function public.interview_plan(p_opening uuid, p jsonb) returns jsonb language plpgsql security definer set search_path = public set timezone = 'Asia/Riyadh' as $$
declare o public.job_openings := public.hire_need(p_opening); ppl uuid[]; rm uuid := nullif(p->>'room', '')::uuid; mins int := coalesce(nullif(p->>'minutes', '')::int, 45); how text := p->>'how'; x jsonb; at_ timestamptz; loc timestamp;
  e uuid; dy jsonb; a int; sid uuid; cd uuid; bk jsonb; n int := 0; pend int := 0; links jsonb := '[]'; plc text := p->>'place'; cands uuid[]; lim boolean := public.branch_scope(o.company_id) is not null;
begin
  ppl := array(select distinct v::uuid from jsonb_array_elements_text(case when jsonb_typeof(p->'people') = 'array' then p->'people' else '[]' end) v);
  perform public.interview_people_need(o.company_id, ppl, rm);
  if coalesce(how, '') not in ('link', 'each') then raise exception 'اختر طريقة الحجز'; end if;
  if mins not between 10 and 240 then raise exception 'مدة المقابلة من 10 إلى 240 دقيقة'; end if;
  if jsonb_typeof(p->'slots') is distinct from 'array' or jsonb_array_length(p->'slots') not between 1 and 60 then raise exception 'أضف من موعد إلى 60 موعدا'; end if;
  cands := case when how = 'link' then array(select distinct v::uuid from jsonb_array_elements_text(case when jsonb_typeof(p->'cands') = 'array' then p->'cands' else '[]' end) v)
    else array(select (v->>'cand')::uuid from jsonb_array_elements(p->'slots') v) end;
  if cardinality(cands) not between 1 and 500 or array_position(cands, null) is not null then raise exception 'اختر المرشحين أولا'; end if;
  if (select count(distinct v) from unnest(cands) v) <> cardinality(cands) then raise exception 'للمرشح الواحد موعد واحد'; end if;
  if exists(select 1 from unnest(cands) v where not exists(select 1 from public.candidates c where c.id = v and c.opening_id = o.id and c.stage not in ('hired', 'rejected') and (not lim or c.id in (select public.scoped_rows('candidates'))))) then
    raise exception 'مرشح غير موجود في هذه الوظيفة أو انتهت مرحلته'; end if;
  if rm is not null then select r.name into plc from public.rooms r where r.id = rm; end if;
  for x in select v from jsonb_array_elements(p->'slots') v order by v->>'at' loop
    at_ := (x->>'at')::timestamptz; if at_ is null then raise exception 'حدد وقت كل موعد'; end if;
    loc := at_ at time zone 'Asia/Riyadh'; a := extract(hour from loc)::int * 60 + extract(minute from loc)::int;
    if not coalesce((x->>'own')::boolean, false) then
      foreach e in array ppl loop   -- a leave may have been approved since the list was made
        dy := public.interview_day(o.company_id, e, loc::date);
        if dy ? 'off' or (dy ? 'f' and (a < (dy->>'f')::int or a + mins > (dy->>'t')::int)) or exists(select 1 from jsonb_array_elements(dy->'busy') b where (b->>0)::int < a + mins and (b->>1)::int > a) then
          raise exception 'أحد المقابِلين لم يعد متاحا في %، أعد اقتراح المواعيد', to_char(loc, 'YYYY-MM-DD HH24:MI'); end if;
      end loop;
    end if;
    perform public.slot_add(o.id, array[at_], mins, p->>'mode', plc, nullif(btrim(coalesce(p->>'link', '')), ''), ppl);
    select i.id into strict sid from public.interview_slots i where i.opening_id = o.id and i.starts_at = at_ and i.status = 'open' and i.candidate_id is null and i.interviewers = ppl;
    if rm is not null then
      bk := public.room_book_x(rm, jsonb_build_object('title', left('مقابلة: ' || o.title, 120), 'from', loc, 'to', loc + make_interval(mins => mins), 'people', to_jsonb(ppl), 'attendees', cardinality(ppl) + 1));
      update public.interview_slots set room_booking_id = (bk->'ids'->>0)::uuid where id = sid;
      if bk->>'status' = 'pending' then pend := pend + 1; end if;
    end if;
    if how = 'each' then perform public.slot_book(sid, (x->>'cand')::uuid); end if;
    n := n + 1;
  end loop;
  if how = 'link' then
    foreach cd in array cands loop links := links || jsonb_build_object('c', cd, 'token', public.slot_link(cd, coalesce(nullif(p->>'days', '')::int, 5))); end loop;
  end if;
  return jsonb_build_object('slots', n, 'pending_rooms', pend, 'links', links);
end $$;

revoke all on function public.hire_sheet(uuid), public.hire_stage_set(uuid, uuid[], text), public.interview_busy(uuid, uuid[], date, date, uuid), public.interview_plan(uuid, jsonb) from public, anon;
grant execute on function public.hire_sheet(uuid), public.hire_stage_set(uuid, uuid[], text), public.interview_busy(uuid, uuid[], date, date, uuid), public.interview_plan(uuid, jsonb) to authenticated;
notify pgrst, 'reload schema';
