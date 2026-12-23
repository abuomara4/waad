-- 0327: governance «غير موجودة» (c16): the board's register of members with a yearly independence review, every member's attendance
-- rate, invitations that reach each member (WhatsApp / the company's own mail client, sent by the secretary and recorded), members'
-- remuneration and attendance allowances with their journal entry, the call to a general assembly for each shareholder, the board's
-- annual report and governance report compiled from the records, the insiders' list and blackout periods, the strategic plan
-- (vision, mission, pillars, objectives) approved by a board resolution, and strategic initiatives with owner, budget and projects.
-- Sources and limits:
--   * Waad states no legal rule here. Remuneration amounts, caps, what counts as attendance, independence questions, blackout dates are
--     the company's own (its articles, the general assembly's resolution, the CMA Corporate Governance Regulations for listed companies,
--     cma.gov.sa) and are marked «للتحقق» on the screens. The independence questions are a starting list the company edits.
--   * Separation (owner decision 0307): board records are written by the secretariat (gov_cos) and read by it and the owner (gov_read_cos);
--     the system administrator does not read them. Finance sees only approved remuneration runs, to post and pay them.
--   * Four eyes: the remuneration is approved by an owner who did not prepare it (a single owner only with a board resolution linked),
--     posted by finance who neither prepared nor approved it (sole_owner_ok, 0319); a strategic plan is approved by someone other than
--     who submitted it, against an approved board resolution.

-- ================= 0. journal source «board» =================
do $$ declare d text; begin
  select pg_get_constraintdef(oid) into d from pg_constraint where conrelid = 'public.journal_entries'::regclass and conname = 'journal_entries_source_check';
  if position('''board''' in d) = 0 then
    alter table public.journal_entries drop constraint journal_entries_source_check;
    execute 'alter table public.journal_entries add constraint journal_entries_source_check ' || replace(d, '''{', '''{board,'); end if; end $$;

-- ================= 1. the register of members: independence reviewed every year =================
alter table public.gov_member_files add column if not exists remun_exempt boolean not null default false;   -- e.g. an executive paid by salary
create table public.gov_indep_reviews (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  member_id uuid not null references public.gov_members(id) on delete cascade,
  year int not null check (year between 2000 and 2100),
  answers jsonb not null default '[]' check (jsonb_typeof(answers) = 'array'),
  independent boolean not null,
  notes text check (length(notes) <= 2000),
  resolution_id uuid references public.gov_resolutions(id) on delete set null,
  assessed_on date not null, by_name text, by_user uuid,
  created_at timestamptz not null default now(),
  unique (member_id, year)
);
create index gov_indep_reviews_co on public.gov_indep_reviews(company_id, year);
create index gov_indep_reviews_res on public.gov_indep_reviews(resolution_id);

create or replace function public.gov_indep_save(p_member uuid, p_year int, p_answers jsonb, p_notes text default null, p_resolution uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare g public.gov_members; ind boolean; cat text; a jsonb := '[]'; x jsonb;
begin
  select * into g from public.gov_members where id = p_member;
  if not found or g.company_id not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(g.user_id = (select auth.uid()), false) then raise exception 'لا يقيّم العضو استقلاليته بنفسه' using errcode = '42501'; end if;
  if p_year is null or p_year < 2000 or p_year > extract(year from public.riyadh_today())::int + 1 then raise exception 'السنة غير صحيحة'; end if;
  if jsonb_typeof(coalesce(p_answers, 'null')) <> 'array' or jsonb_array_length(p_answers) not between 1 and 30 then raise exception 'أجب عن أسئلة الاستقلالية'; end if;
  for x in select * from jsonb_array_elements(p_answers) loop
    if length(btrim(coalesce(x->>'q', ''))) not between 3 and 400 or coalesce(jsonb_typeof(x->'yes'), '') <> 'boolean' then raise exception 'كل سؤال يحتاج نصا وإجابة بنعم أو لا'; end if;
    a := a || jsonb_build_array(jsonb_build_object('q', btrim(x->>'q'), 'yes', (x->>'yes')::boolean, 'note', left(nullif(btrim(coalesce(x->>'note', '')), ''), 500)));
  end loop;
  if p_resolution is not null and not exists(select 1 from public.gov_resolutions r where r.id = p_resolution and r.company_id = g.company_id) then raise exception 'القرار ليس في منشأتك'; end if;
  ind := not exists(select 1 from jsonb_array_elements(a) y where (y->>'yes')::boolean);
  insert into public.gov_indep_reviews(company_id, member_id, year, answers, independent, notes, resolution_id, assessed_on, by_name, by_user)
  values (g.company_id, g.id, p_year, a, ind, left(nullif(btrim(coalesce(p_notes, '')), ''), 2000), p_resolution, public.riyadh_today(), public.signer_name(g.company_id), (select auth.uid()))
  on conflict (member_id, year) do update set answers = excluded.answers, independent = excluded.independent, notes = excluded.notes, resolution_id = excluded.resolution_id,
    assessed_on = excluded.assessed_on, by_name = excluded.by_name, by_user = excluded.by_user;
  select category into cat from public.gov_member_files where member_id = g.id;
  return jsonb_build_object('independent', ind, 'mismatch', coalesce(cat = 'independent', false) and not ind);
end $$;

-- attendance of every member over a period: held meetings of his body while he was a member; proxy counted apart
create or replace function public.gov_att_rows(p_company uuid, p_from date, p_to date) returns table(member_id uuid, body_id uuid, meetings int, present int, remote int, proxy int, excused int, absent int, unrecorded int)
language sql stable security definer set search_path = public as $$
  select g.id, g.body_id, count(m.id)::int,
         count(*) filter (where a.status = 'present')::int, count(*) filter (where a.status = 'remote')::int, count(*) filter (where a.status = 'proxy')::int,
         count(*) filter (where a.status = 'excused')::int, count(*) filter (where a.status = 'absent')::int, count(m.id) filter (where a.status is null)::int
    from public.gov_members g
    left join public.gov_meetings m on m.body_id = g.body_id and m.status = 'held' and (m.at at time zone 'Asia/Riyadh')::date between p_from and p_to
         and (g.since is null or g.since <= (m.at at time zone 'Asia/Riyadh')::date) and (g.until is null or g.until >= (m.at at time zone 'Asia/Riyadh')::date)
    left join public.gov_attendance a on a.meeting_id = m.id and a.member_id = g.id
   where g.company_id = p_company and (g.since is null or g.since <= p_to) and (g.until is null or g.until >= p_from)
   group by g.id, g.body_id
$$;
create or replace function public.gov_attendance_stats(p_company uuid, p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if p_company not in (select public.gov_read_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 1830 then raise exception 'الفترة غير صحيحة'; end if;
  return jsonb_build_object('from', p_from, 'to', p_to, 'rows', coalesce((select jsonb_agg(jsonb_build_object('member_id', r.member_id, 'name', g.name, 'role', g.role, 'body', b.name, 'body_id', b.id,
      'meetings', r.meetings, 'present', r.present, 'remote', r.remote, 'proxy', r.proxy, 'excused', r.excused, 'absent', r.absent, 'unrecorded', r.unrecorded,
      'rate', case when r.meetings > 0 then round(100.0 * (r.present + r.remote) / r.meetings, 1) end,
      'rep_rate', case when r.meetings > 0 then round(100.0 * (r.present + r.remote + r.proxy) / r.meetings, 1) end) order by b.kind, b.name, g.role, g.name)
    from public.gov_att_rows(p_company, p_from, p_to) r join public.gov_members g on g.id = r.member_id join public.gov_bodies b on b.id = r.body_id), '[]'));
end $$;

-- the register: each member with his body, category, qualifications, appointment, the last independence review and this year's attendance
create or replace function public.gov_member_register(p_company uuid, p_at date default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d date := coalesce(p_at, public.riyadh_today()); y int := extract(year from coalesce(p_at, public.riyadh_today()))::int;
begin
  if p_company not in (select public.gov_read_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('at', d, 'year', y, 'rows', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'role', g.role, 'body', b.name, 'body_kind', b.kind, 'since', g.since, 'until', g.until,
      'category', f.category, 'qualifications', f.qualifications, 'experience', f.experience, 'other_boards', f.other_boards, 'appointed_by', f.appointed_by, 'appointed_on', f.appointed_on,
      'appointment_no', (select r.no from public.gov_resolutions r where r.id = f.resolution_id), 'shares', f.shares_owned, 'remun_exempt', coalesce(f.remun_exempt, false),
      'review', (select jsonb_build_object('year', v.year, 'independent', v.independent, 'on', v.assessed_on, 'by', v.by_name, 'res', (select r.no from public.gov_resolutions r where r.id = v.resolution_id))
                   from public.gov_indep_reviews v where v.member_id = g.id order by v.year desc limit 1),
      'reviewed_this_year', exists(select 1 from public.gov_indep_reviews v where v.member_id = g.id and v.year = y),
      'att', (select jsonb_build_object('meetings', a.meetings, 'attended', a.present + a.remote, 'proxy', a.proxy) from public.gov_att_rows(p_company, make_date(y, 1, 1), make_date(y, 12, 31)) a where a.member_id = g.id))
      order by b.kind, b.name, g.role, g.name)
    from public.gov_members g join public.gov_bodies b on b.id = g.body_id left join public.gov_member_files f on f.member_id = g.id
   where g.company_id = p_company and (g.since is null or g.since <= d) and (g.until is null or g.until >= d)), '[]'));
end $$;

-- ================= 2. invitations that reach each member =================
alter table public.gov_invites add column if not exists notified_at timestamptz;
alter table public.gov_invites add column if not exists notified_via text check (notified_via in ('whatsapp','email','print','other'));
alter table public.gov_invites add column if not exists notified_by_name text;
-- the secretariat's list: who was invited, how to reach him (phone from his file, e-mail), his private link if one was issued, and whether
-- he was told already. Messages are sent by the secretary himself (wa.me / mailto from the company's own mail program): Waad sends nothing.
create or replace function public.gov_invite_notices(p_meeting uuid, p_res uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c uuid;
begin
  if num_nonnulls(p_meeting, p_res) <> 1 then raise exception 'اختر اجتماعا أو قرارا'; end if;
  select company_id into c from public.gov_meetings where id = p_meeting;
  if c is null then select company_id into c from public.gov_resolutions where id = p_res; end if;
  if c is null or c not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'kind', i.kind, 'member_id', g.id, 'name', g.name, 'role', g.role, 'phone', f.phone, 'email', g.email, 'account', g.user_id is not null,
      'link', (select '#/gp/' || l.token from public.gov_member_links l where l.member_id = g.id), 'sent_at', i.sent_at, 'seen_at', i.seen_at, 'rsvp', i.rsvp,
      'notified_at', i.notified_at, 'notified_via', i.notified_via, 'notified_by', i.notified_by_name) order by g.name)
    from public.gov_invites i join public.gov_members g on g.id = i.member_id left join public.gov_member_files f on f.member_id = g.id
   where i.company_id = c and (i.meeting_id = p_meeting or i.resolution_id = p_res)), '[]');
end $$;
create or replace function public.gov_invite_notified(p_invites uuid[], p_via text) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if p_via is null or p_via not in ('whatsapp','email','print','other') then raise exception 'اختر طريقة الإشعار'; end if;
  if coalesce(cardinality(p_invites), 0) = 0 or cardinality(p_invites) > 200 then raise exception 'اختر الأعضاء'; end if;
  if exists(select 1 from public.gov_invites i where i.id = any(p_invites) and i.company_id not in (select public.gov_cos())) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.gov_invites i set notified_at = now(), notified_via = p_via, notified_by_name = public.signer_name(i.company_id)
   where i.id = any(p_invites) and i.company_id in (select public.gov_cos());
  get diagnostics n = row_count; return n;
end $$;

-- ================= 3. remuneration and attendance allowances =================
create table public.gov_remun_rules (
  body_id uuid primary key references public.gov_bodies(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  annual_fee numeric(14,2) not null default 0 check (annual_fee >= 0),
  meeting_fee numeric(14,2) not null default 0 check (meeting_fee >= 0),
  count_remote boolean not null default true,
  count_proxy boolean not null default false,
  member_cap numeric(14,2) check (member_cap is null or member_cap > 0),
  basis text check (length(basis) <= 500),            -- the company's source: articles, assembly resolution… («للتحقق»)
  updated_at timestamptz not null default now(), updated_by_name text
);
create index gov_remun_rules_co on public.gov_remun_rules(company_id);
create table public.gov_remun_runs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  period_from date not null, period_to date not null check (period_to >= period_from),
  status text not null default 'draft' check (status in ('draft','approved','posted','cancelled')),
  total numeric(14,2) not null default 0,
  note text check (length(note) <= 1000),
  prepared_by uuid, prepared_name text, prepared_at timestamptz not null default now(),
  approved_by uuid, approved_name text, approved_at timestamptz, resolution_id uuid references public.gov_resolutions(id) on delete set null,
  posted_by uuid, posted_name text, posted_at timestamptz, posted_on date, journal_id uuid references public.journal_entries(id),
  exp_account text, pay_account text,
  cancel_reason text check (length(cancel_reason) <= 500),
  unique (company_id, no)
);
create index gov_remun_runs_co on public.gov_remun_runs(company_id, period_to);
create index gov_remun_runs_res on public.gov_remun_runs(resolution_id);
create index gov_remun_runs_je on public.gov_remun_runs(journal_id);
create table public.gov_remun_lines (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  run_id uuid not null references public.gov_remun_runs(id) on delete cascade,
  member_id uuid not null references public.gov_members(id),
  body_id uuid not null references public.gov_bodies(id),
  meetings int not null default 0, meeting_amt numeric(14,2) not null default 0, days int not null default 0, fixed_amt numeric(14,2) not null default 0,
  capped numeric(14,2) not null default 0, adjust numeric(14,2) not null default 0, total numeric(14,2) not null default 0,
  note text check (length(note) <= 500),
  unique (run_id, member_id)
);
create index gov_remun_lines_co on public.gov_remun_lines(company_id);
create index gov_remun_lines_mem on public.gov_remun_lines(member_id);
create index gov_remun_lines_body on public.gov_remun_lines(body_id);

create or replace function public.gov_remun_rule_set(p_body uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare b public.gov_bodies;
begin
  select * into b from public.gov_bodies where id = p_body;
  if not found or b.company_id not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce(nullif(p->>'annual_fee', '')::numeric, 0) < 0 or coalesce(nullif(p->>'meeting_fee', '')::numeric, 0) < 0 or coalesce(nullif(p->>'member_cap', '')::numeric, 1) <= 0 then raise exception 'المبالغ غير صحيحة'; end if;
  insert into public.gov_remun_rules(body_id, company_id, annual_fee, meeting_fee, count_remote, count_proxy, member_cap, basis, updated_at, updated_by_name)
  values (b.id, b.company_id, round(coalesce(nullif(p->>'annual_fee', '')::numeric, 0), 2), round(coalesce(nullif(p->>'meeting_fee', '')::numeric, 0), 2), coalesce((p->>'count_remote')::boolean, true),
          coalesce((p->>'count_proxy')::boolean, false), round(nullif(p->>'member_cap', '')::numeric, 2), left(nullif(btrim(coalesce(p->>'basis', '')), ''), 500), now(), public.signer_name(b.company_id))
  on conflict (body_id) do update set annual_fee = excluded.annual_fee, meeting_fee = excluded.meeting_fee, count_remote = excluded.count_remote, count_proxy = excluded.count_proxy,
    member_cap = excluded.member_cap, basis = excluded.basis, updated_at = now(), updated_by_name = excluded.updated_by_name;
end $$;

-- pure: one member's amount — allowance per counted meeting + the yearly fee for the days he was a member, capped, plus the secretary's adjustment
create or replace function public.gov_remun_calc(p_meetings int, p_meeting_fee numeric, p_days int, p_year_days int, p_annual numeric, p_cap numeric, p_adjust numeric) returns jsonb
language sql immutable set search_path = public as $$
  select jsonb_build_object('meeting_amt', m, 'fixed_amt', f, 'capped', greatest(m + f - coalesce(p_cap, m + f), 0),
                            'total', greatest(least(m + f, coalesce(p_cap, m + f)) + coalesce(p_adjust, 0), 0))
    from (select round(greatest(coalesce(p_meetings, 0), 0) * coalesce(p_meeting_fee, 0), 2) m,
                 round(case when coalesce(p_year_days, 0) > 0 then coalesce(p_annual, 0) * least(greatest(coalesce(p_days, 0), 0), p_year_days) / p_year_days else 0 end, 2) f) x
$$;
create or replace function public.gov_remun_total(p_run uuid) returns void language sql security definer set search_path = public as $$
  update public.gov_remun_runs r set total = coalesce((select sum(l.total) from public.gov_remun_lines l where l.run_id = r.id), 0) where r.id = p_run;
$$;

-- the secretariat prepares the period: no two live runs cover the same day
create or replace function public.gov_remun_prepare(p_company uuid, p_from date, p_to date, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare rid uuid; yd int; r record; c jsonb; d int;
begin
  if p_company not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 365 then raise exception 'الفترة غير صحيحة (سنة على الأكثر)'; end if;
  if p_to > public.riyadh_today() + 31 then raise exception 'الفترة في المستقبل'; end if;
  perform pg_advisory_xact_lock(hashtext('gremun:' || p_company::text));
  if exists(select 1 from public.gov_remun_runs where company_id = p_company and status <> 'cancelled' and period_from <= p_to and period_to >= p_from) then raise exception 'يوجد مسير مكافآت يغطي جزءا من هذه الفترة'; end if;
  if not exists(select 1 from public.gov_remun_rules where company_id = p_company and (annual_fee > 0 or meeting_fee > 0)) then raise exception 'حدد المكافآت والبدلات لكل مجلس أو لجنة أولا'; end if;
  yd := (p_from + interval '1 year')::date - p_from;
  insert into public.gov_remun_runs(company_id, no, period_from, period_to, note, prepared_by, prepared_name)
  values (p_company, public.next_doc_no(p_company, 'BRM'), p_from, p_to, left(nullif(btrim(coalesce(p_note, '')), ''), 1000), (select auth.uid()), public.signer_name(p_company)) returning id into rid;
  for r in select g.id, g.body_id, g.since, g.until, u.annual_fee, u.meeting_fee, u.member_cap,
                  (select count(*) from public.gov_attendance a join public.gov_meetings m on m.id = a.meeting_id
                    where a.member_id = g.id and m.status = 'held' and (m.at at time zone 'Asia/Riyadh')::date between greatest(p_from, coalesce(g.since, p_from)) and least(p_to, coalesce(g.until, p_to))
                      and (a.status = 'present' or (a.status = 'remote' and u.count_remote) or (a.status = 'proxy' and u.count_proxy)))::int mt
             from public.gov_members g join public.gov_remun_rules u on u.body_id = g.body_id left join public.gov_member_files f on f.member_id = g.id
            where g.company_id = p_company and g.role not in ('secretary','observer') and not coalesce(f.remun_exempt, false)
              and (g.since is null or g.since <= p_to) and (g.until is null or g.until >= p_from) loop
    d := least(p_to, coalesce(r.until, p_to)) - greatest(p_from, coalesce(r.since, p_from)) + 1;
    c := public.gov_remun_calc(r.mt, r.meeting_fee, d, yd, r.annual_fee, r.member_cap, 0);
    continue when (c->>'total')::numeric <= 0;
    insert into public.gov_remun_lines(company_id, run_id, member_id, body_id, meetings, meeting_amt, days, fixed_amt, capped, total)
    values (p_company, rid, r.id, r.body_id, r.mt, (c->>'meeting_amt')::numeric, d, (c->>'fixed_amt')::numeric, (c->>'capped')::numeric, (c->>'total')::numeric);
  end loop;
  perform public.gov_remun_total(rid);
  return rid;
end $$;
create or replace function public.gov_remun_line_set(p_line uuid, p_adjust numeric, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare l public.gov_remun_lines; st text; u public.gov_remun_rules; c jsonb; yd int;
begin
  select * into l from public.gov_remun_lines where id = p_line;
  if not found or l.company_id not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select status, (period_from + interval '1 year')::date - period_from into st, yd from public.gov_remun_runs where id = l.run_id;
  if st <> 'draft' then raise exception 'المسير معتمد: لا يُعدّل'; end if;
  if coalesce(p_adjust, 0) <> 0 and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب التعديل'; end if;
  select * into u from public.gov_remun_rules where body_id = l.body_id;
  c := public.gov_remun_calc(l.meetings, coalesce(u.meeting_fee, 0), l.days, yd, coalesce(u.annual_fee, 0), u.member_cap, round(coalesce(p_adjust, 0), 2));
  update public.gov_remun_lines set adjust = round(coalesce(p_adjust, 0), 2), total = (c->>'total')::numeric, note = left(nullif(btrim(coalesce(p_note, '')), ''), 500) where id = p_line;
  perform public.gov_remun_total(l.run_id);
end $$;
-- an owner approves (not the one who prepared it; a single owner who prepared it only with the board's or assembly's resolution linked)
create or replace function public.gov_remun_approve(p_run uuid, p_resolution uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare r public.gov_remun_runs;
begin
  select * into r from public.gov_remun_runs where id = p_run for update;
  if not found or r.company_id not in (select public.role_cos(array['owner'])) or not coalesce(public.aal_ok(), false) then raise exception 'يعتمد المسير مالك المنشأة' using errcode = '42501'; end if;
  if r.status <> 'draft' then raise exception 'المسير ليس مسودة'; end if;
  if not exists(select 1 from public.gov_remun_lines where run_id = r.id) then raise exception 'المسير فارغ'; end if;
  if p_resolution is not null and not exists(select 1 from public.gov_resolutions x where x.id = p_resolution and x.company_id = r.company_id and coalesce(x.outcome, 'approved') = 'approved') then raise exception 'اختر قرارا مقرّا من منشأتك'; end if;
  if r.prepared_by is not distinct from (select auth.uid()) and not (coalesce(public.sole_owner_ok(r.company_id, array['owner']), false) and p_resolution is not null) then
    raise exception 'لا تعتمد مسيرا أعددته بنفسك؛ يعتمده مالك آخر، أو اربطه بقرار المجلس أو الجمعية'; end if;
  update public.gov_remun_runs set status = 'approved', approved_by = (select auth.uid()), approved_name = public.signer_name(r.company_id), approved_at = now(), resolution_id = p_resolution where id = r.id;
end $$;
create or replace function public.ensure_board_accounts(p_company uuid) returns void language sql security definer set search_path = public as $$
  insert into public.accounts(company_id, code, name, name_en, type, parent_code, is_header)
  select p_company, x.code, x.name, x.name_en, x.type, x.parent, false
    from (values ('5580', 'مكافآت وبدلات أعضاء المجالس واللجان', 'Board and committee remuneration and allowances', 'exp', '5000'),
                 ('2340', 'مكافآت أعضاء المجالس واللجان المستحقة', 'Board and committee remuneration payable', 'liab', '2000')) x(code, name, name_en, type, parent)
   where exists(select 1 from public.accounts a where a.company_id = p_company and a.code = x.parent)
  on conflict do nothing;
$$;
-- finance posts the approved run: Dr expense / Cr payable (paid later by an ordinary payment voucher)
create or replace function public.gov_remun_post(p_run uuid, p jsonb default '{}') returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.gov_remun_runs; d date := coalesce(nullif(p->>'date', '')::date, public.riyadh_today()); ex text := coalesce(nullif(p->>'exp', ''), '5580'); py text := coalesce(nullif(p->>'pay', ''), '2340'); jid uuid;
begin
  select * into r from public.gov_remun_runs where id = p_run for update;
  if not found then raise exception 'المسير غير موجود'; end if;
  perform public.require_fin(r.company_id, 'jepost');
  perform public.need_all_branches(r.company_id);
  if r.status <> 'approved' then raise exception 'يُرحّل المسير بعد اعتماده'; end if;
  if (select auth.uid()) in (r.prepared_by, r.approved_by) and not coalesce(public.sole_owner_ok(r.company_id, array['owner','admin','finance']), false) then
    raise exception 'يرحّل المسير شخص غير من أعده أو اعتمده'; end if;
  if d > public.riyadh_today() then raise exception 'التاريخ في المستقبل'; end if;
  perform public.ensure_board_accounts(r.company_id);
  if not exists(select 1 from public.accounts where company_id = r.company_id and code = ex and type = 'exp' and not is_header) then raise exception 'اختر حساب مصروف'; end if;
  if not exists(select 1 from public.accounts where company_id = r.company_id and code = py and type = 'liab' and not is_header) then raise exception 'اختر حساب التزام'; end if;
  jid := public.post_journal(r.company_id, d, 'مكافآت وبدلات أعضاء المجالس واللجان — ' || r.no || ' (' || r.period_from || ' – ' || r.period_to || ')', 'board', r.id,
           jsonb_build_array(jsonb_build_object('a', ex, 'd', r.total), jsonb_build_object('a', py, 'c', r.total)));
  update public.gov_remun_runs set status = 'posted', posted_by = (select auth.uid()), posted_name = public.signer_name(r.company_id), posted_at = now(), posted_on = d, journal_id = jid, exp_account = ex, pay_account = py where id = r.id;
  return jid;
end $$;
create or replace function public.gov_remun_cancel(p_run uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.gov_remun_runs;
begin
  select * into r from public.gov_remun_runs where id = p_run for update;
  if not found then raise exception 'المسير غير موجود'; end if;
  if not ((r.status = 'draft' and r.company_id in (select public.gov_cos())) or (r.status = 'approved' and r.company_id in (select public.role_cos(array['owner'])))) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  update public.gov_remun_runs set status = 'cancelled', cancel_reason = left(btrim(p_reason), 500) where id = r.id;
end $$;
-- the runs: the secretariat and the owner see all; finance (who posts) sees the approved and posted ones only
create or replace function public.gov_remun_list(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare gv boolean := p_company in (select public.gov_read_cos()); fin boolean := coalesce(public.fin_can(p_company, 'je'), false);
begin
  if not (gv or fin) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'no', r.no, 'from', r.period_from, 'to', r.period_to, 'status', r.status, 'total', r.total, 'note', r.note,
      'prepared', r.prepared_name, 'approved', r.approved_name, 'approved_at', r.approved_at, 'res', (select x.no from public.gov_resolutions x where x.id = r.resolution_id),
      'posted', r.posted_name, 'posted_on', r.posted_on, 'journal_id', r.journal_id, 'cancel_reason', r.cancel_reason, 'mine', r.prepared_by is not distinct from (select auth.uid()),
      'lines', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'member', g.name, 'role', g.role, 'body', b.name, 'meetings', l.meetings, 'meeting_amt', l.meeting_amt, 'days', l.days,
          'fixed_amt', l.fixed_amt, 'capped', l.capped, 'adjust', l.adjust, 'total', l.total, 'note', l.note) order by b.name, g.name), '[]')
        from public.gov_remun_lines l join public.gov_members g on g.id = l.member_id join public.gov_bodies b on b.id = l.body_id where l.run_id = r.id)) order by r.period_to desc, r.no desc)
    from public.gov_remun_runs r where r.company_id = p_company and (gv or r.status in ('approved','posted'))), '[]');
end $$;

-- ================= 4. the call to a general assembly: each shareholder, recorded =================
create table public.gov_share_notices (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  meeting_id uuid not null references public.gov_meetings(id) on delete cascade,
  holder_id uuid not null references public.share_holders(id),
  via text not null check (via in ('whatsapp','email','print','registered','other')),
  sent_at timestamptz not null default now(), by_name text
);
create index gov_share_notices_m on public.gov_share_notices(meeting_id);
create index gov_share_notices_h on public.gov_share_notices(holder_id);
create index gov_share_notices_co on public.gov_share_notices(company_id);
create or replace function public.gov_share_notice_list(p_meeting uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m public.gov_meetings; d date; tot numeric;
begin
  select * into m from public.gov_meetings where id = p_meeting;
  if not found or m.company_id not in (select public.gov_read_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.gov_bodies b where b.id = m.body_id and b.kind = 'assembly') then raise exception 'الدعوة للمساهمين لاجتماع جمعية عامة'; end if;
  d := least((m.at at time zone 'Asia/Riyadh')::date, public.riyadh_today());
  select coalesce(sum(public.share_balance(h.id, d)), 0) into tot from public.share_holders h where h.company_id = m.company_id;
  return jsonb_build_object('at', d, 'capital', tot, 'rows', coalesce((select jsonb_agg(jsonb_build_object('id', h.id, 'no', h.no, 'name', h.name, 'phone', h.phone, 'email', h.email, 'address', h.address, 'shares', x.b,
      'pct', case when tot > 0 then round(100 * x.b / tot, 4) else 0 end,
      'notices', (select coalesce(jsonb_agg(jsonb_build_object('via', n.via, 'at', n.sent_at, 'by', n.by_name) order by n.sent_at), '[]') from public.gov_share_notices n where n.meeting_id = m.id and n.holder_id = h.id)) order by x.b desc, h.name)
    from public.share_holders h cross join lateral (select public.share_balance(h.id, d) b) x where h.company_id = m.company_id and x.b > 0), '[]'));
end $$;
create or replace function public.gov_share_notice(p_meeting uuid, p_holders uuid[], p_via text) returns int
language plpgsql security definer set search_path = public as $$
declare m public.gov_meetings; n int;
begin
  select * into m from public.gov_meetings where id = p_meeting;
  if not found or m.company_id not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.gov_bodies b where b.id = m.body_id and b.kind = 'assembly') then raise exception 'الدعوة للمساهمين لاجتماع جمعية عامة'; end if;
  if m.status <> 'planned' then raise exception 'الدعوة لاجتماع مجدول'; end if;
  if p_via is null or p_via not in ('whatsapp','email','print','registered','other') then raise exception 'اختر طريقة الإشعار'; end if;
  if coalesce(cardinality(p_holders), 0) = 0 or cardinality(p_holders) > 2000 then raise exception 'اختر المساهمين'; end if;
  insert into public.gov_share_notices(company_id, meeting_id, holder_id, via, by_name)
  select m.company_id, m.id, h.id, p_via, public.signer_name(m.company_id) from public.share_holders h where h.id = any(p_holders) and h.company_id = m.company_id;
  get diagnostics n = row_count; return n;
end $$;

-- ================= 5. insiders and blackout periods (listed companies) =================
create table public.gov_insiders (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 150),
  kind text not null default 'employee' check (kind in ('board','executive','employee','advisor','other')),
  employee_id uuid references public.employees(id) on delete set null,
  member_id uuid references public.gov_members(id) on delete set null,
  id_no text check (length(id_no) <= 40), phone text check (length(phone) <= 40),
  reason text check (length(reason) <= 500),
  added_on date not null default current_date, removed_on date, informed_on date,
  ack_at timestamptz,
  created_at timestamptz not null default now(),
  check (removed_on is null or removed_on >= added_on)
);
create index gov_insiders_co on public.gov_insiders(company_id);
create index gov_insiders_emp on public.gov_insiders(employee_id);
create index gov_insiders_mem on public.gov_insiders(member_id);
create table public.gov_blackouts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(btrim(title)) between 3 and 200),
  from_on date not null, to_on date not null check (to_on >= from_on),
  note text check (length(note) <= 1000),
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create index gov_blackouts_co on public.gov_blackouts(company_id, from_on);
create or replace function public.gov_insider_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if (new.employee_id is not null and not exists(select 1 from public.employees e where e.id = new.employee_id and e.company_id = new.company_id))
     or (new.member_id is not null and not exists(select 1 from public.gov_members g where g.id = new.member_id and g.company_id = new.company_id)) then raise exception 'الموظف أو العضو ليس في منشأتك'; end if;
  -- the acknowledgement is the insider's own (gov_insider_ack)
  if coalesce(current_setting('waad.ins_ack', true), '') <> '1' then
    if tg_op = 'INSERT' then new.ack_at := null;
    elsif (new.employee_id, new.member_id) is distinct from (old.employee_id, old.member_id) then new.ack_at := null;   -- another person: not acknowledged yet
    else new.ack_at := old.ack_at; end if;
  end if;
  return new;
end $$;
create trigger gov_insider_guard before insert or update on public.gov_insiders for each row execute function public.gov_insider_guard();
-- my own entries (as employee or board member) and the blackout periods now or within 60 days
create or replace function public.gov_insider_mine(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare emp uuid; td date := public.riyadh_today(); ins jsonb;
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  emp := public.my_employee(p_company);
  select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'kind', i.kind, 'reason', i.reason, 'added_on', i.added_on, 'ack_at', i.ack_at) order by i.added_on), '[]') into ins
    from public.gov_insiders i where i.company_id = p_company and (i.removed_on is null or i.removed_on >= td)
     and ((emp is not null and i.employee_id = emp) or i.member_id in (select g.id from public.gov_members g where g.user_id = (select auth.uid())));
  return jsonb_build_object('entries', ins, 'blackouts', case when jsonb_array_length(ins) = 0 then '[]'::jsonb else coalesce((select jsonb_agg(jsonb_build_object('title', b.title, 'from', b.from_on, 'to', b.to_on, 'now', td between b.from_on and b.to_on) order by b.from_on)
      from public.gov_blackouts b where b.company_id = p_company and b.active and b.to_on >= td and b.from_on <= td + 60), '[]') end);
end $$;
create or replace function public.gov_insider_ack(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare i public.gov_insiders;
begin
  select * into i from public.gov_insiders where id = p_id;
  if not found or not coalesce(public.is_member(i.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not coalesce(i.employee_id = public.my_employee(i.company_id), false)
     and not coalesce(i.member_id in (select g.id from public.gov_members g where g.user_id = (select auth.uid())), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform set_config('waad.ins_ack', '1', true);
  update public.gov_insiders set ack_at = coalesce(ack_at, now()) where id = p_id;
  perform set_config('waad.ins_ack', '', true);
end $$;

-- ================= 6. the strategic plan and its initiatives =================
create or replace function public.strat_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select public.gov_cos() union select public.role_cos(array['owner'])
$$;
create table public.strat_plans (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text,
  title text not null check (length(btrim(title)) between 3 and 200),
  period_from date not null, period_to date not null check (period_to > period_from),
  vision text check (length(vision) <= 2000), mission text check (length(mission) <= 2000), values_text text check (length(values_text) <= 3000),
  status text not null default 'draft' check (status in ('draft','submitted','approved','archived')),
  version int not null default 1, prev_id uuid references public.strat_plans(id),
  submitted_by uuid, submitted_name text, submitted_at timestamptz,
  approved_by uuid, approved_name text, approved_at timestamptz, resolution_id uuid references public.gov_resolutions(id) on delete set null,
  return_note text check (length(return_note) <= 1000),
  created_at timestamptz not null default now()
);
create index strat_plans_co on public.strat_plans(company_id);
create index strat_plans_prev on public.strat_plans(prev_id);
create index strat_plans_res on public.strat_plans(resolution_id);
create table public.strat_pillars (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  plan_id uuid not null references public.strat_plans(id) on delete cascade,
  seq int not null default 1 check (seq between 1 and 50),
  title text not null check (length(btrim(title)) between 2 and 200),
  description text check (length(description) <= 2000),
  src_id uuid
);
create index strat_pillars_plan on public.strat_pillars(plan_id);
create index strat_pillars_co on public.strat_pillars(company_id);
create table public.strat_objectives (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  plan_id uuid not null references public.strat_plans(id) on delete cascade,
  pillar_id uuid not null references public.strat_pillars(id) on delete cascade,
  seq int not null default 1 check (seq between 1 and 100),
  title text not null check (length(btrim(title)) between 3 and 300),
  description text check (length(description) <= 2000),
  kpi_id uuid references public.kpi_lib(id) on delete set null,
  okr_id uuid references public.okr_objectives(id) on delete set null,
  target text check (length(target) <= 200),
  owner_emp uuid references public.employees(id) on delete set null,
  due date,
  src_id uuid
);
create index strat_objectives_plan on public.strat_objectives(plan_id);
create index strat_objectives_pillar on public.strat_objectives(pillar_id);
create index strat_objectives_co on public.strat_objectives(company_id);
create index strat_objectives_kpi on public.strat_objectives(kpi_id);
create index strat_objectives_okr on public.strat_objectives(okr_id);
create index strat_objectives_emp on public.strat_objectives(owner_emp);
create table public.strat_initiatives (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text,
  plan_id uuid not null references public.strat_plans(id),
  objective_id uuid references public.strat_objectives(id) on delete set null,
  title text not null check (length(btrim(title)) between 3 and 300),
  description text check (length(description) <= 3000),
  owner_emp uuid references public.employees(id) on delete set null,
  budget numeric(16,2) check (budget is null or budget >= 0),
  start_on date, end_on date check (end_on is null or start_on is null or end_on >= start_on),
  status text not null default 'planned' check (status in ('planned','active','on_hold','done','cancelled')),
  progress int not null default 0 check (progress between 0 and 100),
  progress_note text check (length(progress_note) <= 1000), progress_at timestamptz, progress_by text,
  created_at timestamptz not null default now()
);
create index strat_initiatives_co on public.strat_initiatives(company_id);
create index strat_initiatives_plan on public.strat_initiatives(plan_id);
create index strat_initiatives_obj on public.strat_initiatives(objective_id);
create index strat_initiatives_emp on public.strat_initiatives(owner_emp);
create table public.strat_init_projects (
  initiative_id uuid not null references public.strat_initiatives(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  primary key (initiative_id, project_id),
  unique (project_id)
);
create index strat_init_projects_co on public.strat_init_projects(company_id);

-- the plan is edited only while a draft; it moves by its functions (submit, return, approve, revise)
create or replace function public.strat_plan_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    new.status := 'draft'; new.version := coalesce(nullif(current_setting('waad.strat_v', true), '')::int, 1); new.prev_id := nullif(current_setting('waad.strat_prev', true), '')::uuid;
    new.submitted_by := null; new.submitted_name := null; new.submitted_at := null; new.approved_by := null; new.approved_name := null; new.approved_at := null; new.resolution_id := null;
    if new.no is null or btrim(new.no) = '' then new.no := public.next_doc_no(new.company_id, 'SP'); end if;
    return new;
  end if;
  if coalesce(current_setting('waad.strat', true), '') = '1' then return case when tg_op = 'DELETE' then old else new end; end if;
  if tg_op = 'DELETE' then
    if public.purging() or not exists(select 1 from public.companies where id = old.company_id) then return old; end if;
    raise exception 'الخطة لا تُحذف: أرشفها أو اتركها مسودة' using errcode = '42501';
  end if;
  if old.status <> 'draft' then raise exception 'الخطة معروضة للاعتماد أو معتمدة: لا تُعدّل. أعدها مسودة أو افتح إصدارا جديدا' using errcode = '42501'; end if;
  new.status := old.status; new.version := old.version; new.prev_id := old.prev_id; new.no := old.no; new.company_id := old.company_id;
  new.submitted_by := old.submitted_by; new.submitted_name := old.submitted_name; new.submitted_at := old.submitted_at;
  new.approved_by := old.approved_by; new.approved_name := old.approved_name; new.approved_at := old.approved_at; new.resolution_id := old.resolution_id;
  return new;
end $$;
create trigger strat_plan_guard before insert or update or delete on public.strat_plans for each row execute function public.strat_plan_guard();
create or replace function public.strat_part_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare n jsonb := to_jsonb(case when tg_op = 'DELETE' then old else new end); st text;
begin
  if coalesce(current_setting('waad.strat', true), '') = '1' then return case when tg_op = 'DELETE' then old else new end; end if;
  if tg_op = 'DELETE' and (public.purging() or not exists(select 1 from public.companies where id = old.company_id)) then return old; end if;
  select status into st from public.strat_plans where id = (n->>'plan_id')::uuid and company_id = (n->>'company_id')::uuid;
  if st is null then raise exception 'الخطة ليست في منشأتك'; end if;
  if st <> 'draft' then raise exception 'الخطة معروضة للاعتماد أو معتمدة: لا تُعدّل' using errcode = '42501'; end if;
  if tg_op = 'UPDATE' then
    if (n->>'plan_id')::uuid <> old.plan_id then raise exception 'لا يُنقل جزء من خطة إلى أخرى'; end if;
  end if;
  if tg_table_name = 'strat_objectives' then
    if not exists(select 1 from public.strat_pillars p where p.id = (n->>'pillar_id')::uuid and p.plan_id = (n->>'plan_id')::uuid) then raise exception 'المحور ليس في هذه الخطة'; end if;
    if (n->>'kpi_id') is not null and not exists(select 1 from public.kpi_lib k where k.id = (n->>'kpi_id')::uuid and k.company_id = (n->>'company_id')::uuid) then raise exception 'المؤشر ليس في منشأتك'; end if;
    if (n->>'okr_id') is not null and not exists(select 1 from public.okr_objectives o where o.id = (n->>'okr_id')::uuid and o.company_id = (n->>'company_id')::uuid) then raise exception 'الهدف ليس في منشأتك'; end if;
    if (n->>'owner_emp') is not null and not exists(select 1 from public.employees e where e.id = (n->>'owner_emp')::uuid and e.company_id = (n->>'company_id')::uuid) then raise exception 'الموظف ليس في منشأتك'; end if;
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
create trigger strat_part_guard before insert or update or delete on public.strat_pillars for each row execute function public.strat_part_guard();
create trigger strat_part_guard before insert or update or delete on public.strat_objectives for each row execute function public.strat_part_guard();
create or replace function public.strat_init_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    if public.purging() or not exists(select 1 from public.companies where id = old.company_id) then return old; end if;
    raise exception 'المبادرة لا تُحذف: ألغها' using errcode = '42501';
  end if;
  if not exists(select 1 from public.strat_plans p where p.id = new.plan_id and p.company_id = new.company_id) then raise exception 'الخطة ليست في منشأتك'; end if;
  if new.objective_id is not null and not exists(select 1 from public.strat_objectives o where o.id = new.objective_id and o.plan_id = new.plan_id) then raise exception 'الهدف ليس في هذه الخطة'; end if;
  if new.owner_emp is not null and not exists(select 1 from public.employees e where e.id = new.owner_emp and e.company_id = new.company_id) then raise exception 'الموظف ليس في منشأتك'; end if;
  if tg_op = 'INSERT' then
    new.no := public.next_doc_no(new.company_id, 'INI'); new.created_at := now();
    if exists(select 1 from public.strat_plans p where p.id = new.plan_id and p.status = 'archived') then raise exception 'الخطة مؤرشفة'; end if;
  else
    new.no := old.no; new.company_id := old.company_id;
    -- progress is the owner's report (strat_init_progress) unless the planners change it here
    if (new.progress, new.progress_note) is distinct from (old.progress, old.progress_note) then new.progress_at := now(); new.progress_by := public.signer_name(new.company_id); end if;
  end if;
  return new;
end $$;
create trigger strat_init_guard before insert or update or delete on public.strat_initiatives for each row execute function public.strat_init_guard();
create or replace function public.strat_link_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.strat_initiatives i where i.id = new.initiative_id and i.company_id = new.company_id)
     or not exists(select 1 from public.projects p where p.id = new.project_id and p.company_id = new.company_id) then raise exception 'المبادرة أو المشروع ليس في منشأتك'; end if;
  return new;
end $$;
create trigger strat_link_guard before insert or update on public.strat_init_projects for each row execute function public.strat_link_guard();

create or replace function public.strat_submit(p_plan uuid) returns void
language plpgsql security definer set search_path = public as $$
declare p public.strat_plans;
begin
  select * into p from public.strat_plans where id = p_plan for update;
  if not found or p.company_id not in (select public.strat_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p.status <> 'draft' then raise exception 'الخطة ليست مسودة'; end if;
  if length(btrim(coalesce(p.vision, ''))) < 3 or length(btrim(coalesce(p.mission, ''))) < 3 then raise exception 'اكتب الرؤية والرسالة'; end if;
  if not exists(select 1 from public.strat_objectives where plan_id = p.id) then raise exception 'أضف محورا وهدفا استراتيجيا واحدا على الأقل'; end if;
  perform set_config('waad.strat', '1', true);
  update public.strat_plans set status = 'submitted', submitted_by = (select auth.uid()), submitted_name = public.signer_name(p.company_id), submitted_at = now(), return_note = null where id = p.id;
  perform set_config('waad.strat', '', true);
end $$;
create or replace function public.strat_return(p_plan uuid, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare p public.strat_plans;
begin
  select * into p from public.strat_plans where id = p_plan for update;
  if not found or p.company_id not in (select public.strat_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p.status <> 'submitted' then raise exception 'الخطة ليست معروضة للاعتماد'; end if;
  perform set_config('waad.strat', '1', true);
  update public.strat_plans set status = 'draft', return_note = left(nullif(btrim(coalesce(p_note, '')), ''), 1000) where id = p.id;
  perform set_config('waad.strat', '', true);
end $$;
-- approval: the board's (or assembly's) resolution, recorded by someone other than who submitted the plan
create or replace function public.strat_approve(p_plan uuid, p_resolution uuid) returns void
language plpgsql security definer set search_path = public as $$
declare p public.strat_plans; k text;
begin
  select * into p from public.strat_plans where id = p_plan for update;
  if not found or p.company_id not in (select public.strat_cos()) or not coalesce(public.aal_ok(), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p.status <> 'submitted' then raise exception 'اعرض الخطة للاعتماد أولا'; end if;
  if p.submitted_by is not distinct from (select auth.uid()) and not coalesce(public.sole_owner_ok(p.company_id, array['owner','admin']), false) then raise exception 'لا تسجّل اعتماد خطة عرضتها بنفسك'; end if;
  select b.kind into k from public.gov_resolutions r left join public.gov_meetings m on m.id = r.meeting_id join public.gov_bodies b on b.id = coalesce(r.body_id, m.body_id)
   where r.id = p_resolution and r.company_id = p.company_id and coalesce(r.outcome, 'approved') = 'approved' and r.status <> 'cancelled';
  if k is null or k not in ('board','assembly') then raise exception 'اختر قرار مجلس الإدارة أو الجمعية الذي أقر الخطة'; end if;
  perform set_config('waad.strat', '1', true);
  update public.strat_plans set status = 'approved', approved_by = (select auth.uid()), approved_name = public.signer_name(p.company_id), approved_at = now(), resolution_id = p_resolution where id = p.id;
  if p.prev_id is not null then
    update public.strat_plans set status = 'archived' where id = p.prev_id and status = 'approved';
    -- the initiatives follow the new version of their objective
    update public.strat_initiatives i set plan_id = p.id, objective_id = (select o.id from public.strat_objectives o where o.plan_id = p.id and o.src_id = i.objective_id)
     where i.plan_id = p.prev_id;
  end if;
  perform set_config('waad.strat', '', true);
end $$;
-- a change to an approved plan: a new draft version (copied pillars and objectives); the approved one stays until the new one is approved
create or replace function public.strat_revise(p_plan uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare p public.strat_plans; nid uuid; x record; np uuid;
begin
  select * into p from public.strat_plans where id = p_plan for update;
  if not found or p.company_id not in (select public.strat_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p.status <> 'approved' then raise exception 'الإصدار الجديد من خطة معتمدة'; end if;
  if exists(select 1 from public.strat_plans where prev_id = p.id and status in ('draft','submitted')) then raise exception 'يوجد إصدار جديد قيد الإعداد'; end if;
  perform set_config('waad.strat_v', (p.version + 1)::text, true); perform set_config('waad.strat_prev', p.id::text, true);
  insert into public.strat_plans(company_id, no, title, period_from, period_to, vision, mission, values_text) values (p.company_id, p.no, p.title, p.period_from, p.period_to, p.vision, p.mission, p.values_text) returning id into nid;
  perform set_config('waad.strat_v', '', true); perform set_config('waad.strat_prev', '', true);
  for x in select * from public.strat_pillars where plan_id = p.id order by seq loop
    insert into public.strat_pillars(company_id, plan_id, seq, title, description, src_id) values (p.company_id, nid, x.seq, x.title, x.description, x.id) returning id into np;
    insert into public.strat_objectives(company_id, plan_id, pillar_id, seq, title, description, kpi_id, okr_id, target, owner_emp, due, src_id)
    select p.company_id, nid, np, o.seq, o.title, o.description, o.kpi_id, o.okr_id, o.target, o.owner_emp, o.due, o.id from public.strat_objectives o where o.pillar_id = x.id;
  end loop;
  return nid;
end $$;
-- the plan with its pillars, objectives (KPI, OKR), initiatives, budgets, linked projects and what they cost so far (journal lines on the projects'
-- cost centres; a member limited to some branches sees no cost figure)
create or replace function public.strat_view(p_plan uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p public.strat_plans; cost_ok boolean;
begin
  select * into p from public.strat_plans where id = p_plan;
  if not found or p.company_id not in (select public.strat_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  cost_ok := public.branch_scope(p.company_id) is null;
  return jsonb_build_object('plan', to_jsonb(p) - 'submitted_by' - 'approved_by' || jsonb_build_object('res', (select r.no from public.gov_resolutions r where r.id = p.resolution_id), 'mine', p.submitted_by is not distinct from (select auth.uid())),
    'cost_ok', cost_ok,
    'pillars', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'seq', x.seq, 'title', x.title, 'description', x.description) order by x.seq) from public.strat_pillars x where x.plan_id = p.id), '[]'),
    'objectives', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'pillar_id', o.pillar_id, 'seq', o.seq, 'title', o.title, 'description', o.description, 'target', o.target, 'due', o.due, 'owner_emp', o.owner_emp,
        'owner', (select e.full_name from public.employees e where e.id = o.owner_emp), 'kpi_id', o.kpi_id, 'okr_id', o.okr_id,
        'kpi', (select jsonb_build_object('name', k.name, 'value', k.last_value, 'target', k.target, 'direction', k.direction, 'unit', k.unit, 'met', case when k.last_value is null then null when k.direction = 'above' then k.last_value >= k.target else k.last_value <= k.target end) from public.kpi_lib k where k.id = o.kpi_id),
        'okr', (select jsonb_build_object('title', q.title, 'period', q.period, 'progress', (select round(avg(least(greatest((r.current - r.start_value) / nullif(r.target - r.start_value, 0), 0), 1)) * 100) from public.okr_key_results r where r.objective_id = q.id)) from public.okr_objectives q where q.id = o.okr_id))
        order by o.seq) from public.strat_objectives o where o.plan_id = p.id), '[]'),
    'initiatives', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'no', i.no, 'title', i.title, 'description', i.description, 'objective_id', i.objective_id, 'owner_emp', i.owner_emp,
        'owner', (select e.full_name from public.employees e where e.id = i.owner_emp), 'budget', i.budget, 'start_on', i.start_on, 'end_on', i.end_on, 'status', i.status, 'progress', i.progress,
        'progress_note', i.progress_note, 'progress_at', i.progress_at, 'progress_by', i.progress_by,
        'late', i.end_on < public.riyadh_today() and i.status not in ('done','cancelled'),
        'projects', (select coalesce(jsonb_agg(jsonb_build_object('id', pr.id, 'no', pr.no, 'name', pr.name, 'status', pr.status, 'progress', (public.project_progress(pr.id)->>'actual')::numeric,
            'cost', case when cost_ok then (select round(coalesce(sum(l.debit - l.credit), 0), 2) from public.journal_lines l join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                                            where l.company_id = p.company_id and pr.cost_center_id is not null and l.cost_center_id = pr.cost_center_id and a.type = 'exp') end) order by pr.no), '[]')
          from public.strat_init_projects sp join public.projects pr on pr.id = sp.project_id where sp.initiative_id = i.id)) order by i.no)
      from public.strat_initiatives i where i.plan_id = p.id), '[]'));
end $$;
create or replace function public.strat_project_pick(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if p_company not in (select public.strat_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'no', p.no, 'name', p.name, 'status', p.status, 'taken', exists(select 1 from public.strat_init_projects s where s.project_id = p.id)) order by p.no)
    from public.projects p where p.company_id = p_company and p.status <> 'cancelled'), '[]');
end $$;
create or replace function public.strat_link_project(p_init uuid, p_project uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.strat_initiatives where id = p_init;
  if c is null or c not in (select public.strat_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if exists(select 1 from public.strat_initiatives i join public.strat_plans p on p.id = i.plan_id where i.id = p_init and (i.status = 'cancelled' or p.status = 'archived')) then
    raise exception 'المبادرة ملغاة أو خطتها مؤرشفة'; end if;
  if coalesce(p_on, false) then
    if exists(select 1 from public.strat_init_projects where project_id = p_project and initiative_id <> p_init) then raise exception 'المشروع مرتبط بمبادرة أخرى'; end if;
    insert into public.strat_init_projects(initiative_id, project_id, company_id) values (p_init, p_project, c) on conflict do nothing;
  else
    delete from public.strat_init_projects where initiative_id = p_init and project_id = p_project;
  end if;
end $$;
-- the initiatives I own, and my progress report
create or replace function public.strat_my_initiatives(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare emp uuid;
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  emp := public.my_employee(p_company);
  if emp is null then return '[]'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'no', i.no, 'title', i.title, 'objective', o.title, 'plan', p.title, 'budget', i.budget, 'start_on', i.start_on, 'end_on', i.end_on,
      'status', i.status, 'progress', i.progress, 'progress_note', i.progress_note, 'late', i.end_on < public.riyadh_today() and i.status not in ('done','cancelled')) order by i.end_on nulls last, i.no)
    from public.strat_initiatives i join public.strat_plans p on p.id = i.plan_id left join public.strat_objectives o on o.id = i.objective_id
   where i.company_id = p_company and i.owner_emp = emp and i.status not in ('cancelled') and p.status <> 'archived'), '[]');
end $$;
create or replace function public.strat_init_progress(p_id uuid, p_progress int, p_note text, p_status text default null) returns void
language plpgsql security definer set search_path = public as $$
declare i public.strat_initiatives;
begin
  select * into i from public.strat_initiatives where id = p_id for update;
  if not found or not coalesce(public.is_member(i.company_id), false) or not (coalesce(i.owner_emp = public.my_employee(i.company_id), false) or i.company_id in (select public.strat_cos())) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if i.status in ('done','cancelled') then raise exception 'المبادرة مغلقة'; end if;
  if p_progress is null or p_progress not between 0 and 100 then raise exception 'نسبة الإنجاز من 0 إلى 100'; end if;
  if p_status is not null and p_status not in ('planned','active','on_hold','done') then raise exception 'الحالة غير صحيحة'; end if;
  if p_status = 'done' and p_progress < 100 then raise exception 'المبادرة المنجزة نسبتها 100'; end if;
  update public.strat_initiatives set progress = p_progress, progress_note = left(nullif(btrim(coalesce(p_note, '')), ''), 1000), status = coalesce(p_status, case when status = 'planned' and p_progress > 0 then 'active' else status end) where id = p_id;
end $$;

-- ================= 7. the board's annual report and governance report, compiled =================
create or replace function public.gov_annual_report(p_company uuid, p_year int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare f date; t date; ls boolean;
begin
  if p_company not in (select public.gov_read_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_year is null or p_year < 2000 or p_year > 2100 then raise exception 'السنة غير صحيحة'; end if;
  f := make_date(p_year, 1, 1); t := make_date(p_year, 12, 31);
  select listed into ls from public.grc_settings where company_id = p_company;
  return jsonb_build_object('year', p_year, 'company', (select name from public.companies where id = p_company), 'listed', coalesce(ls, false),
    'bodies', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'kind', b.kind, 'term_from', b.term_from, 'term_to', b.term_to, 'mandate', b.mandate, 'charter_on', b.charter_approved_on,
        'meetings', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'no', m.no, 'at', m.at) order by m.at) from public.gov_meetings m where m.body_id = b.id and m.status = 'held' and (m.at at time zone 'Asia/Riyadh')::date between f and t), '[]'),
        'members', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'role', g.role, 'category', mf.category, 'since', g.since, 'until', g.until, 'other_boards', mf.other_boards, 'qualifications', mf.qualifications,
            'independent', (select v.independent from public.gov_indep_reviews v where v.member_id = g.id and v.year = p_year),
            'meetings', a.meetings, 'attended', a.present + a.remote, 'proxy', a.proxy, 'rate', case when a.meetings > 0 then round(100.0 * (a.present + a.remote) / a.meetings, 1) end,
            'cells', (select coalesce(jsonb_object_agg(x.meeting_id, x.status), '{}') from public.gov_attendance x join public.gov_meetings m on m.id = x.meeting_id
                       where x.member_id = g.id and m.status = 'held' and (m.at at time zone 'Asia/Riyadh')::date between f and t),
            'remun', (select coalesce(sum(l.total), 0) from public.gov_remun_lines l join public.gov_remun_runs r on r.id = l.run_id where l.member_id = g.id and r.status in ('approved','posted') and r.period_to between f and t))
            order by g.role, g.name) from public.gov_members g join public.gov_att_rows(p_company, f, t) a on a.member_id = g.id left join public.gov_member_files mf on mf.member_id = g.id where g.body_id = b.id), '[]'))
        order by b.kind, b.name) from public.gov_bodies b where b.company_id = p_company and (b.active or exists(select 1 from public.gov_meetings m where m.body_id = b.id and (m.at at time zone 'Asia/Riyadh')::date between f and t))), '[]'),
    'resolutions', (select jsonb_build_object('total', count(*), 'approved', count(*) filter (where coalesce(r.outcome, 'approved') = 'approved'), 'rejected', count(*) filter (where r.outcome = 'rejected'),
        'postponed', count(*) filter (where r.outcome = 'postponed'), 'circular', count(*) filter (where r.meeting_id is null), 'done', count(*) filter (where r.status = 'done'),
        'open', count(*) filter (where r.status in ('open','in_progress') and coalesce(r.outcome, 'approved') = 'approved'), 'late', count(*) filter (where r.status in ('open','in_progress') and coalesce(r.outcome, 'approved') = 'approved' and r.due < public.riyadh_today()))
      from public.gov_resolutions r where r.company_id = p_company and (r.created_at at time zone 'Asia/Riyadh')::date between f and t),
    'remuneration', (select jsonb_build_object('runs', count(distinct r.id), 'total', coalesce(sum(l.total), 0), 'meetings_amt', coalesce(sum(least(l.meeting_amt, l.total)), 0))
      from public.gov_remun_runs r join public.gov_remun_lines l on l.run_id = r.id where r.company_id = p_company and r.status in ('approved','posted') and r.period_to between f and t),
    'disclosures', (select jsonb_build_object('members', (select count(distinct g.id) from public.gov_members g where g.company_id = p_company and g.role not in ('observer') and (g.since is null or g.since <= t) and (g.until is null or g.until >= f)),
        'filed', count(*), 'conflicts', count(*) filter (where d.has_conflict)) from public.gov_disclosures d where d.company_id = p_company and d.year = p_year),
    'rpt', (select jsonb_build_object('count', count(*), 'amount', coalesce(sum(x.amount), 0), 'pending', count(*) filter (where x.approval = 'pending')) from public.gov_rpt x where x.company_id = p_company and x.date between f and t),
    'evaluations', coalesce((select jsonb_agg(jsonb_build_object('body', b.name, 'status', e.status)) from public.gov_evaluations e join public.gov_bodies b on b.id = e.body_id where e.company_id = p_company and e.year = p_year), '[]'),
    'independence', (select jsonb_build_object('reviewed', count(*), 'independent', count(*) filter (where v.independent)) from public.gov_indep_reviews v where v.company_id = p_company and v.year = p_year),
    'insiders', case when coalesce(ls, false) then (select jsonb_build_object('count', count(*), 'acknowledged', count(*) filter (where i.ack_at is not null)) from public.gov_insiders i where i.company_id = p_company and i.added_on <= t and (i.removed_on is null or i.removed_on >= f)) end,
    'blackouts', case when coalesce(ls, false) then coalesce((select jsonb_agg(jsonb_build_object('title', b.title, 'from', b.from_on, 'to', b.to_on) order by b.from_on) from public.gov_blackouts b where b.company_id = p_company and b.active and b.from_on <= t and b.to_on >= f), '[]') end,
    'strategy', coalesce((select jsonb_agg(jsonb_build_object('no', p.no, 'title', p.title, 'from', p.period_from, 'to', p.period_to, 'status', p.status, 'res', (select r.no from public.gov_resolutions r where r.id = p.resolution_id),
        'initiatives', (select count(*) from public.strat_initiatives i where i.plan_id = p.id and i.status <> 'cancelled'), 'done', (select count(*) from public.strat_initiatives i where i.plan_id = p.id and i.status = 'done'),
        'late', (select count(*) from public.strat_initiatives i where i.plan_id = p.id and i.status not in ('done','cancelled') and i.end_on < public.riyadh_today()),
        'budget', (select coalesce(sum(i.budget), 0) from public.strat_initiatives i where i.plan_id = p.id and i.status <> 'cancelled')) order by p.period_from)
      from public.strat_plans p where p.company_id = p_company and p.status = 'approved' and p.period_from <= t and p.period_to >= f), '[]'));
end $$;

-- ================= 8. the bell =================
create or replace function public.gov27_bell(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := (select auth.uid()); emp uuid; td date := public.riyadh_today(); gv boolean; ow boolean; fin boolean; ins boolean;
begin
  if not coalesce(public.is_member(p_company), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  emp := public.my_employee(p_company);
  gv := p_company in (select public.gov_cos()); ow := p_company in (select public.role_cos(array['owner'])); fin := coalesce(public.fin_can(p_company, 'jepost'), false);
  ins := exists(select 1 from public.gov_insiders i where i.company_id = p_company and (i.removed_on is null or i.removed_on >= td)
                 and ((emp is not null and i.employee_id = emp) or i.member_id in (select g.id from public.gov_members g where g.user_id = me)));
  return jsonb_build_object(
    'my_inits', case when emp is null then 0 else (select count(*) from public.strat_initiatives i join public.strat_plans p on p.id = i.plan_id where i.company_id = p_company and i.owner_emp = emp and i.status in ('planned','active','on_hold') and p.status <> 'archived') end,
    'my_inits_late', case when emp is null then 0 else (select count(*) from public.strat_initiatives i where i.company_id = p_company and i.owner_emp = emp and i.status in ('planned','active','on_hold') and i.end_on < td) end,
    'insider_ack', case when ins then (select count(*) from public.gov_insiders i where i.company_id = p_company and i.ack_at is null and (i.removed_on is null or i.removed_on >= td)
                       and ((emp is not null and i.employee_id = emp) or i.member_id in (select g.id from public.gov_members g where g.user_id = me))) else 0 end,
    'blackout_now', ins and exists(select 1 from public.gov_blackouts b where b.company_id = p_company and b.active and td between b.from_on and b.to_on),
    'remun_approve', case when ow then (select count(*) from public.gov_remun_runs r where r.company_id = p_company and r.status = 'draft' and r.prepared_by is distinct from me and exists(select 1 from public.gov_remun_lines l where l.run_id = r.id)) else 0 end,
    'remun_post', case when fin then (select count(*) from public.gov_remun_runs r where r.company_id = p_company and r.status = 'approved') else 0 end,
    'indep_due', case when gv then (select count(*) from public.gov_members g join public.gov_member_files f on f.member_id = g.id where g.company_id = p_company and f.category = 'independent'
                     and (g.until is null or g.until >= td) and not exists(select 1 from public.gov_indep_reviews v where v.member_id = g.id and v.year = extract(year from td)::int)) else 0 end,
    'plans_submitted', case when p_company in (select public.strat_cos()) then (select count(*) from public.strat_plans p where p.company_id = p_company and p.status = 'submitted' and p.submitted_by is distinct from me) else 0 end);
end $$;

-- ================= 9. rules, change log, the read-only guard, grants =================
-- the strategy's change log is the board's area: read by the secretariat and the owner, never by the system admin (0307)
create or replace function public.audit_area(p_entity text) returns text language sql immutable set search_path = public as $$
  select case when p_entity in ('gov_member_links','gov_eval_answers') or p_entity like 'wb\_%' then 'never'
              when p_entity in ('gov_team','legal_team') then null
              when p_entity like 'gov\_%' or p_entity like 'strat\_%' or p_entity in ('share_holders','share_moves') then 'gov'
              when p_entity like 'legal\_%' or p_entity like 'law\_firm%' then 'legal' end
$$;
do $$
declare t text; w text; r text;
begin
  -- table, who writes, who reads ('' = written by functions only)
  for t, w, r in values
    ('gov_indep_reviews', '', 'public.gov_read_cos()'), ('gov_remun_rules', '', 'public.gov_read_cos()'), ('gov_remun_runs', '', 'public.gov_read_cos()'), ('gov_remun_lines', '', 'public.gov_read_cos()'),
    ('gov_share_notices', '', 'public.gov_read_cos()'), ('gov_insiders', 'public.gov_cos()', 'public.gov_read_cos()'), ('gov_blackouts', 'public.gov_cos()', 'public.gov_read_cos()'),
    ('strat_plans', 'public.strat_cos()', 'public.strat_cos()'), ('strat_pillars', 'public.strat_cos()', 'public.strat_cos()'), ('strat_objectives', 'public.strat_cos()', 'public.strat_cos()'),
    ('strat_initiatives', 'public.strat_cos()', 'public.strat_cos()'), ('strat_init_projects', '', 'public.strat_cos()') loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    if w <> '' then
      execute format('create policy %I on public.%I for all using (company_id in (select %s)) with check (company_id in (select %s))', t || '_w', t, w, w);
      execute format('grant select, insert, update, delete on public.%I to authenticated', t); end if;
    if r <> '' then
      execute format('create policy %I on public.%I for select using (company_id in (select %s))', t || '_r', t, r);
      execute format('grant select on public.%I to authenticated', t); end if;
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t);
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t);
  end loop;
end $$;
revoke delete on public.gov_insiders, public.gov_blackouts, public.strat_initiatives from authenticated;   -- an insider leaves with a date; a blackout is switched off; an initiative is cancelled
-- what the bell and the people of a body need about themselves is read through the functions above
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('gov_indep_save','gov_attendance_stats','gov_member_register','gov_invite_notices','gov_invite_notified',
      'gov_remun_rule_set','gov_remun_prepare','gov_remun_line_set','gov_remun_approve','gov_remun_post','gov_remun_cancel','gov_remun_list','gov_remun_calc','gov_share_notice_list','gov_share_notice',
      'gov_insider_mine','gov_insider_ack','strat_cos','strat_submit','strat_return','strat_approve','strat_revise','strat_view','strat_project_pick','strat_link_project','strat_my_initiatives','strat_init_progress',
      'gov_annual_report','gov27_bell') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('gov_att_rows','gov_remun_total','ensure_board_accounts','gov_insider_guard','strat_plan_guard','strat_part_guard',
      'strat_init_guard','strat_link_guard') loop
    execute format('revoke all on function %s from public, anon, authenticated', f); end loop;
end $$;
notify pgrst, 'reload schema';
