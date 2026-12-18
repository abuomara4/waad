-- 0287: «الحوكمة والمخاطر والالتزام والتدقيق الداخلي» — the department review's free gaps (owner's request 2026-12-18, build every free gap).
--  1. GRC teams and settings: grc_team (audit / risk / compliance / cases) and grc_cos(area) — the sets every rule checks once per query.
--     Independence: once the company names an internal audit team, only that team writes audit records (owner/admin still read);
--     whistleblowing cases are seen only by the case handlers (the owner only while no handler is named). The Waad team never sees them.
--  2. Whistleblowing (speak-up): a public link per company (#/speakup/<token>), anonymous by default, a case number and a secret key to
--     follow up and talk with the handlers; no account, no IP, no time of day is kept (dates only) and no audit-log row is written, so a
--     report cannot be matched with sign-ins. Handlers can recuse / exclude a handler. Internal response targets are company settings
--     (no legal deadline is stated by Waad). Counts only for the audit committee (wb_stats).
--  3. Regulatory obligations register (each with its official source and article — Waad ships no list), checks with evidence,
--     regulatory changes.
--  4. Controls library + links to risks / obligations / policies (RACM), design and operating-effectiveness tests with samples.
--  5. Risks: inherent and residual scores, control effectiveness, owner (a user), assessment history, risk appetite per category
--     approved by the owner or the board secretariat, breaches of appetite in the alerts. KRIs computed from Waad's own data.
--  6. Internal audit: audit universe, annual risk-based plan approved by the owner / audit committee, working papers with preparer and
--     reviewer sign-off (not the same person), evidence files, samples drawn from Waad data, document requests to staff, findings with an
--     owner who is a user (bell, «مهامي في الحوكمة والالتزام»), action plan, evidence, auditor verification before closing, due-date
--     extension on approval, aging; a finding is locked once its engagement report is issued.
--  7. Continuous controls monitoring: exceptions collected from Waad's records (void documents, reversals, large manual entries,
--     the same person recording and paying a bill, deleted records) for the auditor to review.
--  8. PDPL: records of processing (with DPIA and transfers outside the Kingdom), data-subject requests, breach register. The response
--     period and the breach-notification window are company settings marked «to verify» against the PDPL implementing regulation.
--  9. Business continuity (BIA, plans, call tree, exercises), third-party / vendor risk (tiering, questionnaire, due diligence,
--     certificates), gifts and hospitality, conflict-of-interest disclosures for sensitive positions, policy exceptions.
-- 10. Policies: every published version is kept (policy_versions) and every acknowledgement keeps the version it was given for
--     (policy_ack_log); editing a policy never deletes an acknowledgement. policy_acks becomes a view of the acknowledgements of the
--     current version, so every existing reader keeps its meaning. Drafts with several approvers, targeting by department, a yearly
--     acknowledgement option, a short comprehension quiz (answer key kept apart).
-- 11. Board minutes: circulate the draft, members comment / approve / sign (internal portal and external link), then final approval
--     locks the text; annual board calendar, committee charters with version and review date, membership-ending alerts.
-- 12. A unified GRC dashboard / audit-committee report (grc_dashboard) and the caller's own counts for the bell (grc_bell).

-- ================= 1. teams, settings, the sets =================
create table if not exists public.grc_team (
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null,
  area text not null check (area in ('audit','risk','compliance','cases')),
  added_by uuid, added_at timestamptz not null default now(),
  primary key (company_id, user_id, area)
);
create table if not exists public.grc_settings (
  company_id uuid primary key references public.companies(id) on delete cascade,
  wb_enabled boolean not null default false,
  wb_token text unique check (wb_token is null or wb_token ~ '^[0-9a-f]{32}$'),
  wb_intro text check (length(wb_intro) <= 2000),
  wb_ack_days int not null default 7 check (wb_ack_days between 1 and 90),
  wb_resolve_days int not null default 90 check (wb_resolve_days between 7 and 365),
  dsr_days int not null default 30 check (dsr_days between 1 and 180),
  breach_hours int not null default 72 check (breach_hours between 1 and 720),
  gift_limit numeric(12,2) check (gift_limit is null or gift_limit >= 0),
  je_limit numeric(14,2) not null default 100000 check (je_limit > 0),
  updated_at timestamptz not null default now()
);

create or replace function public.grc_cos(p_area text) returns setof uuid
language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m
   where m.user_id = (select auth.uid()) and public.is_member(m.company_id)
     and case p_area
       when 'audit' then exists(select 1 from public.grc_team t where t.company_id = m.company_id and t.user_id = m.user_id and t.area = 'audit')
                      or (public.has_role(m.company_id, array['owner','admin']) and not exists(select 1 from public.grc_team t where t.company_id = m.company_id and t.area = 'audit'))
       when 'cases' then exists(select 1 from public.grc_team t where t.company_id = m.company_id and t.user_id = m.user_id and t.area = 'cases')
                      or (public.has_role(m.company_id, array['owner']) and not exists(select 1 from public.grc_team t where t.company_id = m.company_id and t.area = 'cases'))
       when 'risk' then public.has_role(m.company_id, array['owner','admin'])
                      or exists(select 1 from public.grc_team t where t.company_id = m.company_id and t.user_id = m.user_id and t.area = 'risk')
       when 'compliance' then public.has_role(m.company_id, array['owner','admin'])
                      or exists(select 1 from public.grc_team t where t.company_id = m.company_id and t.user_id = m.user_id and t.area = 'compliance')
       when 'controls' then public.has_role(m.company_id, array['owner','admin'])
                      or exists(select 1 from public.grc_team t where t.company_id = m.company_id and t.user_id = m.user_id and t.area in ('risk','audit','compliance'))
       when 'read' then public.has_role(m.company_id, array['owner','admin'])
                      or exists(select 1 from public.grc_team t where t.company_id = m.company_id and t.user_id = m.user_id and t.area in ('risk','audit','compliance'))
       else false end
$$;
revoke all on function public.grc_cos(text) from public, anon;
grant execute on function public.grc_cos(text) to authenticated;

alter table public.grc_team enable row level security;
alter table public.grc_settings enable row level security;
create policy grc_team_read on public.grc_team for select using (company_id in (select public.my_cos()));
create policy grc_settings_read on public.grc_settings for select using (company_id in (select public.my_cos()));
revoke all on public.grc_team, public.grc_settings from anon, authenticated;
grant select on public.grc_team, public.grc_settings to authenticated;

create or replace function public.grc_team_set(p_company uuid, p_user uuid, p_area text, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_area not in ('audit','risk','compliance','cases') then raise exception 'نطاق غير صحيح'; end if;
  -- the auditors and the case handlers are named by the owner (independence from the administration); risk and compliance by owner/admin
  if not public.has_role(p_company, case when p_area in ('audit','cases') then array['owner'] else array['owner','admin'] end) then
    raise exception 'غير مصرح: %', case when p_area in ('audit','cases') then 'يعيّن المالك فريق التدقيق ومعالجي البلاغات' else 'للمالك ومدير النظام' end using errcode = '42501'; end if;
  if not exists(select 1 from public.members where company_id = p_company and user_id = p_user) then raise exception 'المستخدم ليس في منشأتك'; end if;
  if p_on then insert into public.grc_team(company_id, user_id, area, added_by) values (p_company, p_user, p_area, (select auth.uid())) on conflict do nothing;
  else delete from public.grc_team where company_id = p_company and user_id = p_user and area = p_area; end if;
end $$;

-- settings: owner/admin; the whistleblowing part also by the case handlers
create or replace function public.grc_settings_set(p_company uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare adm boolean := public.has_role(p_company, array['owner','admin']); hnd boolean := p_company in (select public.grc_cos('cases'));
begin
  if not (adm or hnd) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not adm and exists(select 1 from jsonb_object_keys(coalesce(p, '{}')) k where k not like 'wb\_%') then raise exception 'معالجو البلاغات يعدّلون إعدادات البلاغات فقط' using errcode = '42501'; end if;
  insert into public.grc_settings(company_id) values (p_company) on conflict do nothing;
  update public.grc_settings set
    wb_intro = case when p ? 'wb_intro' then nullif(btrim(coalesce(p->>'wb_intro', '')), '') else wb_intro end,
    wb_ack_days = coalesce((p->>'wb_ack_days')::int, wb_ack_days), wb_resolve_days = coalesce((p->>'wb_resolve_days')::int, wb_resolve_days),
    dsr_days = coalesce((p->>'dsr_days')::int, dsr_days), breach_hours = coalesce((p->>'breach_hours')::int, breach_hours),
    gift_limit = case when p ? 'gift_limit' then nullif(p->>'gift_limit', '')::numeric else gift_limit end,
    je_limit = coalesce((p->>'je_limit')::numeric, je_limit), updated_at = now()
   where company_id = p_company;
end $$;

create or replace function public.wb_enable(p_company uuid, p_on boolean, p_new_link boolean default false) returns text
language plpgsql security definer set search_path = public as $$
declare t text;
begin
  if not (public.has_role(p_company, array['owner','admin']) or p_company in (select public.grc_cos('cases'))) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.grc_settings(company_id) values (p_company) on conflict do nothing;
  select wb_token into t from public.grc_settings where company_id = p_company;
  if t is null or coalesce(p_new_link, false) then t := replace(gen_random_uuid()::text, '-', ''); end if;
  update public.grc_settings set wb_enabled = coalesce(p_on, false), wb_token = t, updated_at = now() where company_id = p_company;
  return t;
end $$;

-- ================= 2. whistleblowing =================
create table if not exists public.wb_cases (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text not null,
  key_hash text not null unique,
  category text not null check (category in ('fraud','corruption','harassment','safety','discrimination','data','conflict','financial','retaliation','other')),
  subject text not null check (length(btrim(subject)) between 3 and 200),
  body text not null check (length(btrim(body)) between 10 and 8000),
  occurred text check (length(occurred) <= 200),
  place text check (length(place) <= 200),
  people text check (length(people) <= 1000),
  reporter_type text not null default 'unknown' check (reporter_type in ('employee','former','supplier','customer','other','unknown')),
  anonymous boolean not null default true,
  contact_name text check (length(contact_name) <= 150),
  contact text check (length(contact) <= 200),
  status text not null default 'new' check (status in ('new','acknowledged','investigating','substantiated','unsubstantiated','closed')),
  severity text check (severity in ('low','medium','high')),
  handler_user uuid, handler_name text,
  excluded uuid[] not null default '{}',
  retaliation boolean not null default false,
  created_on date not null default public.riyadh_today(),     -- the day only: a report is never matched with a sign-in time
  due_ack date not null, due_resolve date not null,
  acked_on date, closed_on date,
  outcome text check (length(outcome) <= 4000),
  unique (company_id, no)
);
create table if not exists public.wb_messages (
  id bigint generated always as identity primary key,
  case_id uuid not null references public.wb_cases(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  side text not null check (side in ('reporter','handler')),
  body text not null check (length(btrim(body)) between 1 and 4000),
  on_date date not null default public.riyadh_today()
);
create table if not exists public.wb_notes (
  id bigint generated always as identity primary key,
  case_id uuid not null references public.wb_cases(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  by_name text, body text not null check (length(btrim(body)) between 1 and 4000),
  at timestamptz not null default now()
);
create index if not exists wb_cases_co on public.wb_cases(company_id, status);
create index if not exists wb_messages_case on public.wb_messages(case_id);
create index if not exists wb_messages_co on public.wb_messages(company_id);
create index if not exists wb_notes_case on public.wb_notes(case_id);
create index if not exists wb_notes_co on public.wb_notes(company_id);
-- no direct access at all: only the functions below (like grievances, 0154)
alter table public.wb_cases enable row level security;
alter table public.wb_messages enable row level security;
alter table public.wb_notes enable row level security;
revoke all on public.wb_cases, public.wb_messages, public.wb_notes from anon, authenticated;

create or replace function public.wb_channel_of(p_token text) returns public.grc_settings
language plpgsql stable security definer set search_path = public as $$
declare s public.grc_settings;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{32}$' then raise exception 'رابط غير صحيح'; end if;
  select * into s from public.grc_settings where wb_token = p_token and wb_enabled;
  if not found then raise exception 'قناة البلاغات غير مفعلة أو الرابط غير صحيح'; end if;
  return s;
end $$;
create or replace function public.wb_by_key(p_key text) returns public.wb_cases
language plpgsql stable security definer set search_path = public as $$
declare c public.wb_cases; k text := lower(replace(btrim(coalesce(p_key, '')), '-', ''));
begin
  if k !~ '^[0-9a-f]{32}$' then raise exception 'الرمز السري غير صحيح'; end if;
  select * into c from public.wb_cases where key_hash = encode(sha256(convert_to(k, 'UTF8')), 'hex');
  if not found then raise exception 'لا يوجد بلاغ بهذا الرمز'; end if;
  return c;
end $$;
revoke all on function public.wb_channel_of(text), public.wb_by_key(text) from public, anon, authenticated;

create or replace function public.wb_channel(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.grc_settings := public.wb_channel_of(p_token);
begin
  return jsonb_build_object('company', (select name from public.companies where id = s.company_id), 'company_en', (select name_en from public.companies where id = s.company_id),
    'intro', s.wb_intro, 'ack_days', s.wb_ack_days, 'resolve_days', s.wb_resolve_days);
end $$;

create or replace function public.wb_submit(p_token text, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.grc_settings := public.wb_channel_of(p_token); k text; n text; anon_ boolean := coalesce((p->>'anonymous')::boolean, true);
        cat text := coalesce(p->>'category', ''); rt text := coalesce(nullif(p->>'reporter_type', ''), 'unknown');
begin
  if cat not in ('fraud','corruption','harassment','safety','discrimination','data','conflict','financial','retaliation','other') then raise exception 'اختر نوع المخالفة'; end if;
  if rt not in ('employee','former','supplier','customer','other','unknown') then raise exception 'اختر صفتك'; end if;
  if length(btrim(coalesce(p->>'subject', ''))) < 3 then raise exception 'اكتب عنوانا مختصرا للبلاغ'; end if;
  if length(btrim(coalesce(p->>'body', ''))) < 10 then raise exception 'اكتب تفاصيل ما حدث'; end if;
  if not anon_ and length(btrim(coalesce(p->>'contact_name', '') || coalesce(p->>'contact', ''))) < 3 then raise exception 'اكتب اسمك أو وسيلة التواصل، أو اختر الإبلاغ دون ذكر اسمك'; end if;
  -- a ceiling per company and day keeps a flood out (no address of the sender is kept, so the limit is not per device)
  perform pg_advisory_xact_lock(hashtext('wb_submit:' || s.company_id::text));
  if (select count(*) from public.wb_cases where company_id = s.company_id and created_on = public.riyadh_today()) >= 30 then
    raise exception 'استقبال البلاغات متوقف مؤقتا لكثرتها اليوم، حاول غدا'; end if;
  k := replace(gen_random_uuid()::text, '-', '');
  n := public.next_doc_no(s.company_id, 'WB');
  insert into public.wb_cases(company_id, no, key_hash, category, subject, body, occurred, place, people, reporter_type, anonymous, contact_name, contact, due_ack, due_resolve)
  values (s.company_id, n, encode(sha256(convert_to(k, 'UTF8')), 'hex'), cat, btrim(p->>'subject'), btrim(p->>'body'),
    nullif(btrim(coalesce(p->>'occurred', '')), ''), nullif(btrim(coalesce(p->>'place', '')), ''), nullif(btrim(coalesce(p->>'people', '')), ''), rt, anon_,
    case when anon_ then null else nullif(btrim(coalesce(p->>'contact_name', '')), '') end, case when anon_ then null else nullif(btrim(coalesce(p->>'contact', '')), '') end,
    public.riyadh_today() + s.wb_ack_days, public.riyadh_today() + s.wb_resolve_days);
  return jsonb_build_object('no', n, 'key', k);
end $$;

create or replace function public.wb_follow(p_key text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c public.wb_cases := public.wb_by_key(p_key);
begin
  return jsonb_build_object('no', c.no, 'status', c.status, 'subject', c.subject, 'created_on', c.created_on, 'closed_on', c.closed_on,
    'company', (select name from public.companies where id = c.company_id),
    'messages', coalesce((select jsonb_agg(jsonb_build_object('side', m.side, 'body', m.body, 'on', m.on_date) order by m.id) from public.wb_messages m where m.case_id = c.id), '[]'));
end $$;

create or replace function public.wb_reply(p_key text, p_body text, p_retaliation boolean default false) returns void
language plpgsql security definer set search_path = public as $$
declare c public.wb_cases := public.wb_by_key(p_key);
begin
  if length(btrim(coalesce(p_body, ''))) < 1 then raise exception 'اكتب رسالتك'; end if;
  if (select count(*) from public.wb_messages where case_id = c.id and side = 'reporter' and on_date = public.riyadh_today()) >= 20 then raise exception 'حد 20 رسالة في اليوم'; end if;
  insert into public.wb_messages(case_id, company_id, side, body) values (c.id, c.company_id, 'reporter', left(btrim(p_body), 4000));
  if coalesce(p_retaliation, false) then update public.wb_cases set retaliation = true where id = c.id; end if;
end $$;

-- the case handlers
create or replace function public.wb_guard(p_id uuid) returns public.wb_cases
language plpgsql stable security definer set search_path = public as $$
declare c public.wb_cases;
begin
  select * into c from public.wb_cases where id = p_id;
  if not found or c.company_id not in (select public.grc_cos('cases')) or (select auth.uid()) = any(c.excluded) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return c;
end $$;
revoke all on function public.wb_guard(uuid) from public, anon, authenticated;

create or replace function public.wb_inbox(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if p_company not in (select public.grc_cos('cases')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'no', c.no, 'category', c.category, 'subject', c.subject, 'status', c.status, 'severity', c.severity,
      'created_on', c.created_on, 'due_ack', c.due_ack, 'due_resolve', c.due_resolve, 'acked_on', c.acked_on, 'closed_on', c.closed_on, 'handler', c.handler_name,
      'retaliation', c.retaliation, 'anonymous', c.anonymous, 'reporter_type', c.reporter_type,
      'waiting', coalesce((select m.side = 'reporter' from public.wb_messages m where m.case_id = c.id order by m.id desc limit 1), false)) order by c.created_on desc, c.no desc)
    from public.wb_cases c where c.company_id = p_company and not ((select auth.uid()) = any(c.excluded))), '[]');
end $$;

create or replace function public.wb_case(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c public.wb_cases := public.wb_guard(p_id);
begin
  return (to_jsonb(c) - 'key_hash' - 'excluded') || jsonb_build_object(
    'excluded_n', cardinality(c.excluded),
    'messages', coalesce((select jsonb_agg(jsonb_build_object('side', m.side, 'body', m.body, 'on', m.on_date) order by m.id) from public.wb_messages m where m.case_id = c.id), '[]'),
    'notes', coalesce((select jsonb_agg(jsonb_build_object('by', n.by_name, 'body', n.body, 'at', n.at) order by n.id) from public.wb_notes n where n.case_id = c.id), '[]'),
    'handlers', coalesce((select jsonb_agg(jsonb_build_object('user_id', t.user_id, 'name', mn.name)) from public.grc_team t left join public.member_names(c.company_id) mn on mn.user_id = t.user_id
        where t.company_id = c.company_id and t.area = 'cases' and not (t.user_id = any(c.excluded))), '[]'));
end $$;

create or replace function public.wb_answer(p_id uuid, p_body text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.wb_cases := public.wb_guard(p_id);
begin
  if length(btrim(coalesce(p_body, ''))) < 1 then raise exception 'اكتب الرد'; end if;
  insert into public.wb_messages(case_id, company_id, side, body) values (c.id, c.company_id, 'handler', left(btrim(p_body), 4000));
  update public.wb_cases set status = case when status = 'new' then 'acknowledged' else status end, acked_on = coalesce(acked_on, public.riyadh_today()) where id = c.id;
end $$;

create or replace function public.wb_note(p_id uuid, p_body text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.wb_cases := public.wb_guard(p_id);
begin
  if length(btrim(coalesce(p_body, ''))) < 1 then raise exception 'اكتب الملاحظة'; end if;
  insert into public.wb_notes(case_id, company_id, by_name, body) values (c.id, c.company_id, public.signer_name(c.company_id), left(btrim(p_body), 4000));
end $$;

create or replace function public.wb_update(p_id uuid, p_status text, p_severity text, p_outcome text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.wb_cases := public.wb_guard(p_id);
begin
  if p_status not in ('new','acknowledged','investigating','substantiated','unsubstantiated','closed') then raise exception 'حالة غير صحيحة'; end if;
  if p_severity is not null and p_severity not in ('low','medium','high') then raise exception 'درجة غير صحيحة'; end if;
  if p_status in ('substantiated','unsubstantiated','closed') and length(btrim(coalesce(p_outcome, c.outcome, ''))) < 5 then raise exception 'اكتب نتيجة المعالجة قبل الإغلاق'; end if;
  update public.wb_cases set status = p_status, severity = coalesce(p_severity, severity), outcome = coalesce(nullif(btrim(coalesce(p_outcome, '')), ''), outcome),
         acked_on = case when p_status <> 'new' then coalesce(acked_on, public.riyadh_today()) else acked_on end,
         closed_on = case when p_status in ('substantiated','unsubstantiated','closed') then coalesce(closed_on, public.riyadh_today()) else null end,
         handler_user = coalesce(handler_user, (select auth.uid())), handler_name = coalesce(handler_name, public.signer_name(c.company_id))
   where id = c.id;
end $$;

create or replace function public.wb_assign(p_id uuid, p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c public.wb_cases := public.wb_guard(p_id);
begin
  if p_user = any(c.excluded) or not (exists(select 1 from public.grc_team where company_id = c.company_id and user_id = p_user and area = 'cases')
     or (not exists(select 1 from public.grc_team where company_id = c.company_id and area = 'cases') and exists(select 1 from public.members where company_id = c.company_id and user_id = p_user and role = 'owner'))) then
    raise exception 'المعالج ليس من فريق البلاغات'; end if;
  update public.wb_cases set handler_user = p_user, handler_name = (select name from public.member_names(c.company_id) where user_id = p_user) where id = c.id;
end $$;

-- a handler steps aside (or sets aside another handler who is concerned by the report); someone must remain
create or replace function public.wb_exclude(p_id uuid, p_user uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare c public.wb_cases := public.wb_guard(p_id); u uuid := coalesce(p_user, (select auth.uid())); ex uuid[];
begin
  ex := array(select distinct x from unnest(c.excluded || u) x);
  if not exists(select 1 from public.grc_team t where t.company_id = c.company_id and t.area = 'cases' and not (t.user_id = any(ex))) then
    raise exception 'لا يبقى من يعالج البلاغ: أضف معالجا آخر أولا'; end if;
  update public.wb_cases set excluded = ex, handler_user = case when handler_user = any(ex) then null else handler_user end,
         handler_name = case when handler_user = any(ex) then null else handler_name end where id = c.id;
end $$;

-- counts only, for the owner, the audit committee and the GRC teams (no subject, no text, no reporter)
create or replace function public.wb_stats(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today();
begin
  if not (p_company in (select public.grc_cos('read')) or p_company in (select public.grc_cos('cases')) or p_company in (select public.gov_cos())) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'total', (select count(*) from public.wb_cases where company_id = p_company),
    'open', (select count(*) from public.wb_cases where company_id = p_company and closed_on is null),
    'this_year', (select count(*) from public.wb_cases where company_id = p_company and created_on >= date_trunc('year', td)),
    'ack_late', (select count(*) from public.wb_cases where company_id = p_company and acked_on is null and due_ack < td),
    'resolve_late', (select count(*) from public.wb_cases where company_id = p_company and closed_on is null and due_resolve < td),
    'retaliation', (select count(*) from public.wb_cases where company_id = p_company and retaliation),
    'substantiated', (select count(*) from public.wb_cases where company_id = p_company and status = 'substantiated'),
    'avg_days', (select round(avg(closed_on - created_on)) from public.wb_cases where company_id = p_company and closed_on is not null),
    'by_category', coalesce((select jsonb_object_agg(category, n) from (select category, count(*) n from public.wb_cases where company_id = p_company group by category) x), '{}'),
    'by_status', coalesce((select jsonb_object_agg(status, n) from (select status, count(*) n from public.wb_cases where company_id = p_company group by status) x), '{}'));
end $$;

-- ================= 3. regulatory obligations =================
create table if not exists public.grc_obligations (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  code text,
  title text not null check (length(btrim(title)) between 3 and 200),
  requirement text check (length(requirement) <= 4000),
  source text not null check (length(btrim(source)) between 2 and 200),        -- the law / regulation, as officially named
  article text check (length(article) <= 100),
  source_url text check (source_url is null or source_url ~* '^https://[^\s]{4,500}$'),
  regulator text check (length(regulator) <= 150),
  category text not null default 'other' check (category in ('labor','companies','tax','zakat','pdpl','cyber','sector','health_safety','environment','other')),
  owner_user uuid, owner_name text check (length(owner_name) <= 150),
  frequency text not null default 'annual' check (frequency in ('once','ongoing','monthly','quarterly','semiannual','annual')),
  next_due date,
  evidence_required text check (length(evidence_required) <= 2000),
  status text not null default 'not_assessed' check (status in ('not_assessed','compliant','partial','non_compliant','na')),
  last_assessed date,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (company_id, code)
);
create table if not exists public.grc_obligation_checks (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  obligation_id uuid not null references public.grc_obligations(id) on delete cascade,
  checked_on date not null default public.riyadh_today(),
  status text not null check (status in ('compliant','partial','non_compliant','na')),
  evidence text check (length(evidence) <= 4000),
  note text check (length(note) <= 2000),
  by_name text,
  created_at timestamptz not null default now()
);
create table if not exists public.grc_reg_changes (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(btrim(title)) between 3 and 200),
  source text not null check (length(btrim(source)) between 2 and 200),
  source_url text check (source_url is null or source_url ~* '^https://[^\s]{4,500}$'),
  published_on date, effective_on date,
  summary text check (length(summary) <= 4000),
  impact text not null default 'medium' check (impact in ('low','medium','high')),
  obligation_id uuid references public.grc_obligations(id) on delete set null,
  status text not null default 'new' check (status in ('new','assessing','implemented','not_applicable')),
  owner_name text check (length(owner_name) <= 150),
  created_at timestamptz not null default now()
);
create index if not exists grc_obligations_co on public.grc_obligations(company_id);
create index if not exists grc_obligation_checks_co on public.grc_obligation_checks(company_id);
create index if not exists grc_obligation_checks_ob on public.grc_obligation_checks(obligation_id);
create index if not exists grc_reg_changes_co on public.grc_reg_changes(company_id);
create index if not exists grc_reg_changes_ob on public.grc_reg_changes(obligation_id);

-- the next date from a frequency
create or replace function public.grc_next(p_from date, p_freq text) returns date language sql immutable set search_path = public as $$
  select case p_freq when 'monthly' then (p_from + interval '1 month')::date when 'quarterly' then (p_from + interval '3 months')::date
    when 'semiannual' then (p_from + interval '6 months')::date when 'annual' then (p_from + interval '1 year')::date
    when 'weekly' then p_from + 7 when 'daily' then p_from + 1 else null end
$$;

create or replace function public.grc_obligations_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' and (new.code is null or btrim(new.code) = '') then new.code := public.next_doc_no(new.company_id, 'OB'); end if;
  if new.owner_user is not null and not exists(select 1 from public.members where company_id = new.company_id and user_id = new.owner_user) then raise exception 'المسؤول ليس في منشأتك'; end if;
  return new;
end $$;
drop trigger if exists grc_obligations_guard on public.grc_obligations;
create trigger grc_obligations_guard before insert or update on public.grc_obligations for each row execute function public.grc_obligations_guard();
create or replace function public.grc_obligation_check_apply() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.grc_obligations o where o.id = new.obligation_id and o.company_id = new.company_id) then raise exception 'المتطلب ليس في منشأتك'; end if;
  new.by_name := coalesce(new.by_name, public.signer_name(new.company_id));
  update public.grc_obligations set status = new.status, last_assessed = new.checked_on,
         next_due = coalesce(public.grc_next(new.checked_on, frequency), next_due) where id = new.obligation_id;
  return new;
end $$;
drop trigger if exists grc_obligation_check_apply on public.grc_obligation_checks;
create trigger grc_obligation_check_apply before insert on public.grc_obligation_checks for each row execute function public.grc_obligation_check_apply();
create or replace function public.grc_reg_changes_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.obligation_id is not null and not exists(select 1 from public.grc_obligations o where o.id = new.obligation_id and o.company_id = new.company_id) then raise exception 'المتطلب ليس في منشأتك'; end if;
  return new;
end $$;
drop trigger if exists grc_reg_changes_guard on public.grc_reg_changes;
create trigger grc_reg_changes_guard before insert or update on public.grc_reg_changes for each row execute function public.grc_reg_changes_guard();

-- ================= 4. risks: inherent / residual, appetite, history =================
alter table public.risks add column if not exists res_likelihood int check (res_likelihood between 1 and 5);
alter table public.risks add column if not exists res_impact int check (res_impact between 1 and 5);
alter table public.risks add column if not exists control_eff text check (control_eff in ('none','weak','adequate','strong'));
alter table public.risks add column if not exists owner_user uuid;
create table if not exists public.risk_assessments (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  risk_id uuid not null references public.risks(id) on delete cascade,
  at timestamptz not null default now(),
  likelihood int not null, impact int not null, res_likelihood int, res_impact int, control_eff text,
  by_name text, note text check (length(note) <= 1000)
);
create table if not exists public.risk_appetite (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  category text not null check (category in ('all','strategic','financial','operational','compliance','it','people','safety','reputation')),
  max_score int not null check (max_score between 1 and 25),
  statement text check (length(statement) <= 2000),
  approved_by_name text, approved_on date,
  created_at timestamptz not null default now(),
  unique (company_id, category)
);
create index if not exists risk_assessments_co on public.risk_assessments(company_id);
create index if not exists risk_assessments_risk on public.risk_assessments(risk_id, at);
create index if not exists risk_appetite_co on public.risk_appetite(company_id);

create or replace function public.risk_history() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.owner_user is not null and not exists(select 1 from public.members where company_id = new.company_id and user_id = new.owner_user) then raise exception 'المسؤول ليس في منشأتك'; end if;
  if tg_op = 'INSERT' or (new.likelihood, new.impact, new.res_likelihood, new.res_impact, new.control_eff) is distinct from (old.likelihood, old.impact, old.res_likelihood, old.res_impact, old.control_eff) then
    insert into public.risk_assessments(company_id, risk_id, likelihood, impact, res_likelihood, res_impact, control_eff, by_name)
    values (new.company_id, new.id, new.likelihood, new.impact, new.res_likelihood, new.res_impact, new.control_eff, public.signer_name(new.company_id));
  end if;
  return null;
end $$;
drop trigger if exists risk_history on public.risks;
create trigger risk_history after insert or update on public.risks for each row execute function public.risk_history();
-- the history starts today for the risks already registered
insert into public.risk_assessments(company_id, risk_id, at, likelihood, impact, note)
select r.company_id, r.id, r.created_at, r.likelihood, r.impact, 'بداية السجل' from public.risks r
 where not exists(select 1 from public.risk_assessments a where a.risk_id = r.id);

-- a changed appetite needs a new approval
create or replace function public.risk_appetite_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' or ((new.max_score, new.statement) is distinct from (old.max_score, old.statement) and new.approved_on is not distinct from old.approved_on) then
    new.approved_by_name := null; new.approved_on := null; end if;
  return new;
end $$;
drop trigger if exists risk_appetite_guard on public.risk_appetite;
create trigger risk_appetite_guard before insert or update on public.risk_appetite for each row execute function public.risk_appetite_guard();
-- approved by the owner or the board secretariat (the board sets the appetite)
create or replace function public.risk_appetite_approve(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a public.risk_appetite;
begin
  select * into a from public.risk_appetite where id = p_id;
  if not found or not (public.has_role(a.company_id, array['owner']) or a.company_id in (select public.gov_cos())) then raise exception 'يعتمد المالك أو أمانة المجلس شهية المخاطر' using errcode = '42501'; end if;
  update public.risk_appetite set approved_by_name = public.signer_name(a.company_id), approved_on = public.riyadh_today() where id = p_id;
end $$;

-- the residual score (the inherent one when no residual is assessed) and the appetite that applies (the category's, else «all»)
create or replace function public.risk_over_appetite(p_company uuid) returns table(risk_id uuid, title text, category text, score int, appetite int)
language plpgsql stable security definer set search_path = public as $$
begin
  if p_company not in (select public.grc_cos('read')) and p_company not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query
  select r.id, r.title, r.category, coalesce(r.res_likelihood * r.res_impact, r.likelihood * r.impact),
         coalesce((select a.max_score from public.risk_appetite a where a.company_id = p_company and a.category = r.category),
                  (select a.max_score from public.risk_appetite a where a.company_id = p_company and a.category = 'all'))
    from public.risks r
   where r.company_id = p_company and r.status = 'open'
     and coalesce(r.res_likelihood * r.res_impact, r.likelihood * r.impact) > coalesce((select a.max_score from public.risk_appetite a where a.company_id = p_company and a.category = r.category),
                  (select a.max_score from public.risk_appetite a where a.company_id = p_company and a.category = 'all'), 25)
   order by 4 desc;
end $$;

-- ================= 5. controls library, links (RACM), tests =================
create table if not exists public.grc_controls (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  code text,
  title text not null check (length(btrim(title)) between 3 and 200),
  description text check (length(description) <= 4000),
  process text check (length(process) <= 150),
  kind text not null default 'preventive' check (kind in ('preventive','detective','corrective')),
  nature text not null default 'manual' check (nature in ('manual','automated','it_dependent')),
  frequency text not null default 'monthly' check (frequency in ('event','daily','weekly','monthly','quarterly','semiannual','annual')),
  key_control boolean not null default false,
  owner_user uuid, owner_name text check (length(owner_name) <= 150),
  design text not null default 'not_tested' check (design in ('not_tested','effective','partial','ineffective')),
  operating text not null default 'not_tested' check (operating in ('not_tested','effective','partial','ineffective')),
  last_tested date, next_test date,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (company_id, code)
);
create table if not exists public.grc_links (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  control_id uuid not null references public.grc_controls(id) on delete cascade,
  risk_id uuid references public.risks(id) on delete cascade,
  obligation_id uuid references public.grc_obligations(id) on delete cascade,
  policy_id uuid references public.policies(id) on delete cascade,
  check (num_nonnulls(risk_id, obligation_id, policy_id) = 1)
);
create unique index if not exists grc_links_one on public.grc_links(control_id, coalesce(risk_id, obligation_id, policy_id));
create table if not exists public.grc_control_tests (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  control_id uuid not null references public.grc_controls(id) on delete cascade,
  kind text not null default 'operating' check (kind in ('design','operating')),
  period_from date, period_to date,
  population int check (population >= 0), sample_size int check (sample_size >= 0), exceptions int not null default 0 check (exceptions >= 0),
  method text check (length(method) <= 2000),
  evidence text check (length(evidence) <= 4000),
  result text not null check (result in ('effective','partial','ineffective')),
  tested_on date not null default public.riyadh_today(),
  tested_by_name text,
  created_at timestamptz not null default now(),
  check (sample_size is null or exceptions <= sample_size)
);
create index if not exists grc_controls_co on public.grc_controls(company_id);
create index if not exists grc_links_co on public.grc_links(company_id);
create index if not exists grc_links_risk on public.grc_links(risk_id);
create index if not exists grc_links_ob on public.grc_links(obligation_id);
create index if not exists grc_links_pol on public.grc_links(policy_id);
create index if not exists grc_control_tests_co on public.grc_control_tests(company_id);
create index if not exists grc_control_tests_ctl on public.grc_control_tests(control_id);

create or replace function public.grc_controls_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' and (new.code is null or btrim(new.code) = '') then new.code := public.next_doc_no(new.company_id, 'CT'); end if;
  if new.owner_user is not null and not exists(select 1 from public.members where company_id = new.company_id and user_id = new.owner_user) then raise exception 'المسؤول ليس في منشأتك'; end if;
  return new;
end $$;
drop trigger if exists grc_controls_guard on public.grc_controls;
create trigger grc_controls_guard before insert or update on public.grc_controls for each row execute function public.grc_controls_guard();
create or replace function public.grc_links_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.grc_controls c where c.id = new.control_id and c.company_id = new.company_id)
     or (new.risk_id is not null and not exists(select 1 from public.risks r where r.id = new.risk_id and r.company_id = new.company_id))
     or (new.obligation_id is not null and not exists(select 1 from public.grc_obligations o where o.id = new.obligation_id and o.company_id = new.company_id))
     or (new.policy_id is not null and not exists(select 1 from public.policies p where p.id = new.policy_id and p.company_id = new.company_id)) then
    raise exception 'الربط بسجل ليس في منشأتك'; end if;
  return new;
end $$;
drop trigger if exists grc_links_guard on public.grc_links;
create trigger grc_links_guard before insert or update on public.grc_links for each row execute function public.grc_links_guard();
-- a test sets the control's design or operating effectiveness and the next test date
create or replace function public.grc_control_test_apply() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from public.grc_controls c where c.id = new.control_id and c.company_id = new.company_id) then raise exception 'الضابط ليس في منشأتك'; end if;
  new.tested_by_name := coalesce(new.tested_by_name, public.signer_name(new.company_id));
  update public.grc_controls set design = case when new.kind = 'design' then new.result else design end,
         operating = case when new.kind = 'operating' then new.result else operating end,
         last_tested = greatest(coalesce(last_tested, new.tested_on), new.tested_on),
         next_test = case when frequency in ('event','daily','weekly','monthly') then (new.tested_on + interval '3 months')::date
                          else coalesce(public.grc_next(new.tested_on, frequency), (new.tested_on + interval '1 year')::date) end
   where id = new.control_id;
  return new;
end $$;
drop trigger if exists grc_control_test_apply on public.grc_control_tests;
create trigger grc_control_test_apply before insert on public.grc_control_tests for each row execute function public.grc_control_test_apply();

-- ================= 6. KRIs from Waad's data =================
create table if not exists public.grc_kris (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  risk_id uuid references public.risks(id) on delete set null,
  name text not null check (length(btrim(name)) between 3 and 150),
  metric text not null check (metric in ('turnover','saudization','overdue_ar','top_customer','it_overdue','findings_overdue','slow_stock','manual')),
  direction text not null default 'above' check (direction in ('above','below')),
  warn numeric(16,2), limit_val numeric(16,2) not null,
  last_value numeric(16,2), last_level text check (last_level in ('ok','warn','breach')), last_at timestamptz,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists public.grc_kri_values (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kri_id uuid not null references public.grc_kris(id) on delete cascade,
  at timestamptz not null default now(),
  value numeric(16,2) not null, level text not null check (level in ('ok','warn','breach'))
);
create index if not exists grc_kris_co on public.grc_kris(company_id);
create index if not exists grc_kris_risk on public.grc_kris(risk_id);
create index if not exists grc_kri_values_co on public.grc_kri_values(company_id);
create index if not exists grc_kri_values_kri on public.grc_kri_values(kri_id, at);
create or replace function public.grc_kris_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.risk_id is not null and not exists(select 1 from public.risks r where r.id = new.risk_id and r.company_id = new.company_id) then raise exception 'الخطر ليس في منشأتك'; end if;
  return new;
end $$;
drop trigger if exists grc_kris_guard on public.grc_kris;
create trigger grc_kris_guard before insert or update on public.grc_kris for each row execute function public.grc_kris_guard();

-- company-wide figures only (no list of people or documents). turnover = leavers in the last 12 months ÷ staff now × 100;
-- saudization = Saudi staff ÷ staff × 100 (a plain ratio, not the Nitaqat weighting); overdue_ar = receivables past due (SAR);
-- top_customer = the largest customer's share of the last 12 months' sales (%); it_overdue / findings_overdue = counts;
-- slow_stock = stock items with a balance and no movement out in 180 days.
create or replace function public.kri_metric(p_company uuid, p_metric text) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today(); a numeric; b numeric;
begin
  if p_metric = 'turnover' then
    select count(*) filter (where end_date between td - 365 and td), count(*) filter (where hire_date <= td and (end_date is null or end_date > td)) into a, b
      from public.employees where company_id = p_company;
    return case when coalesce(b, 0) = 0 then 0 else round(100.0 * a / b, 2) end;
  elsif p_metric = 'saudization' then
    select count(*) filter (where is_saudi), count(*) into a, b from public.employees where company_id = p_company and hire_date <= td and (end_date is null or end_date > td);
    return case when coalesce(b, 0) = 0 then 0 else round(100.0 * a / b, 2) end;
  elsif p_metric = 'overdue_ar' then
    return coalesce((select sum(greatest(i.total - public.paid_on(i.id), 0)) from public.sales_invoices i where i.company_id = p_company and i.status = 'posted' and i.due_date < td), 0);
  elsif p_metric = 'top_customer' then
    select max(s), sum(s) into a, b from (select sum(subtotal) s from public.sales_invoices where company_id = p_company and status = 'posted' and date > td - 365 group by party_id) x;
    return case when coalesce(b, 0) = 0 then 0 else round(100.0 * a / b, 2) end;
  elsif p_metric = 'it_overdue' then
    return (select count(*) from public.it_tickets where company_id = p_company and status in ('open','in_progress','waiting') and due_at < now());
  elsif p_metric = 'findings_overdue' then
    return (select count(*) from public.audit_findings where company_id = p_company and status <> 'closed' and due < td);
  elsif p_metric = 'slow_stock' then
    return (select count(*) from (select m.item_id from public.stock_moves m join public.items i on i.id = m.item_id and i.type = 'stock'
       where m.company_id = p_company group by m.item_id having sum(m.qty) > 0 and coalesce(max(m.date) filter (where m.qty < 0), '1900-01-01') < td - 180) x);
  end if;
  return null;
end $$;
revoke all on function public.kri_metric(uuid, text) from public, anon, authenticated;

create or replace function public.kri_level(p_value numeric, p_dir text, p_warn numeric, p_limit numeric) returns text language sql immutable set search_path = public as $$
  select case when p_value is null then null
    when p_dir = 'below' then case when p_value < p_limit then 'breach' when p_warn is not null and p_value < p_warn then 'warn' else 'ok' end
    else case when p_value > p_limit then 'breach' when p_warn is not null and p_value > p_warn then 'warn' else 'ok' end end
$$;

-- recompute every live KRI; a breach brings its risk's review date to today (the risk «moves» into the review list)
create or replace function public.kri_refresh(p_company uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare k public.grc_kris; v numeric; lv text; n int := 0; br int := 0;
begin
  if p_company not in (select public.grc_cos('risk')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  for k in select * from public.grc_kris where company_id = p_company and active and metric <> 'manual' loop
    v := public.kri_metric(p_company, k.metric); lv := public.kri_level(v, k.direction, k.warn, k.limit_val);
    insert into public.grc_kri_values(company_id, kri_id, value, level) values (p_company, k.id, v, lv);
    update public.grc_kris set last_value = v, last_level = lv, last_at = now() where id = k.id;
    n := n + 1;
    if lv = 'breach' then br := br + 1;
      if k.risk_id is not null then update public.risks set review_on = least(coalesce(review_on, public.riyadh_today()), public.riyadh_today()) where id = k.risk_id and status = 'open'; end if;
    end if;
  end loop;
  return jsonb_build_object('updated', n, 'breach', br);
end $$;
create or replace function public.kri_record(p_kri uuid, p_value numeric) returns text
language plpgsql security definer set search_path = public as $$
declare k public.grc_kris; lv text;
begin
  select * into k from public.grc_kris where id = p_kri;
  if not found or k.company_id not in (select public.grc_cos('risk')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_value is null then raise exception 'اكتب القيمة'; end if;
  lv := public.kri_level(p_value, k.direction, k.warn, k.limit_val);
  insert into public.grc_kri_values(company_id, kri_id, value, level) values (k.company_id, k.id, p_value, lv);
  update public.grc_kris set last_value = p_value, last_level = lv, last_at = now() where id = k.id;
  if lv = 'breach' and k.risk_id is not null then update public.risks set review_on = least(coalesce(review_on, public.riyadh_today()), public.riyadh_today()) where id = k.risk_id and status = 'open'; end if;
  return lv;
end $$;

-- ================= 7. internal audit: universe, plan, independence, follow-up, working papers =================
create table if not exists public.audit_universe (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 150),
  kind text not null default 'process' check (kind in ('unit','process','system','project','branch','other')),
  owner_name text check (length(owner_name) <= 150),
  risk_rating text not null default 'medium' check (risk_rating in ('high','medium','low')),
  cycle_months int not null default 12 check (cycle_months between 1 and 60),
  last_audited date,
  notes text check (length(notes) <= 2000),
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists public.audit_plans (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  year int not null check (year between 2000 and 2100),
  title text check (length(title) <= 200),
  available_hours numeric(10,1) check (available_hours >= 0),
  status text not null default 'draft' check (status in ('draft','submitted','approved')),
  approved_by_name text, approved_on date, approved_body text check (length(approved_body) <= 150),
  notes text check (length(notes) <= 4000),
  created_at timestamptz not null default now(),
  unique (company_id, year)
);
create table if not exists public.audit_plan_items (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  plan_id uuid not null references public.audit_plans(id) on delete cascade,
  universe_id uuid references public.audit_universe(id) on delete set null,
  title text not null check (length(btrim(title)) between 2 and 200),
  quarter int check (quarter between 1 and 4),
  planned_hours numeric(10,1) check (planned_hours >= 0),
  auditor_name text check (length(auditor_name) <= 150),
  created_at timestamptz not null default now()
);
alter table public.audit_engagements add column if not exists plan_item_id uuid references public.audit_plan_items(id) on delete set null;
alter table public.audit_engagements add column if not exists budget_hours numeric(10,1) check (budget_hours >= 0);
alter table public.audit_engagements add column if not exists actual_hours numeric(10,1) check (actual_hours >= 0);
alter table public.audit_engagements add column if not exists report_on date;
alter table public.audit_findings drop constraint if exists audit_findings_status_check;
alter table public.audit_findings add constraint audit_findings_status_check check (status in ('open','in_progress','verifying','closed'));
alter table public.audit_findings add column if not exists owner_user uuid;
alter table public.audit_findings add column if not exists action_plan text check (length(action_plan) <= 4000);
alter table public.audit_findings add column if not exists evidence text check (length(evidence) <= 4000);
alter table public.audit_findings add column if not exists responded_at timestamptz;
alter table public.audit_findings add column if not exists verify_note text check (length(verify_note) <= 2000);
alter table public.audit_findings add column if not exists verified_by_name text;
alter table public.audit_findings add column if not exists verified_at timestamptz;
alter table public.audit_findings add column if not exists orig_due date;
alter table public.audit_findings add column if not exists ext_due date;
alter table public.audit_findings add column if not exists ext_reason text check (length(ext_reason) <= 1000);
alter table public.audit_findings add column if not exists ext_status text not null default 'none' check (ext_status in ('none','requested','approved','rejected'));
create table if not exists public.audit_steps (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  engagement_id uuid not null references public.audit_engagements(id) on delete cascade,
  seq int not null default 1,
  ref text check (length(ref) <= 30),
  procedure text not null check (length(btrim(procedure)) between 3 and 4000),
  result text check (length(result) <= 8000),
  conclusion text not null default 'pending' check (conclusion in ('pending','satisfactory','exception','na')),
  prepared_by uuid, prepared_by_name text, prepared_at timestamptz,
  reviewed_by uuid, reviewed_by_name text, reviewed_at timestamptz, review_note text check (length(review_note) <= 2000),
  created_at timestamptz not null default now()
);
create table if not exists public.audit_evidence (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  engagement_id uuid references public.audit_engagements(id) on delete cascade,
  step_id uuid references public.audit_steps(id) on delete set null,
  finding_id uuid references public.audit_findings(id) on delete cascade,
  title text not null check (length(btrim(title)) between 1 and 200),
  file_name text check (length(file_name) <= 200), mime text check (length(mime) <= 100),
  data text check (length(data) <= 7000000),
  by_name text,
  created_at timestamptz not null default now(),
  check (engagement_id is not null or finding_id is not null)
);
create table if not exists public.audit_samples (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  engagement_id uuid not null references public.audit_engagements(id) on delete cascade,
  step_id uuid references public.audit_steps(id) on delete set null,
  source text not null check (source in ('sales_invoices','purchase_bills','payments','journal_entries')),
  ref_id uuid not null, ref_no text, ref_date date, amount numeric(16,2),
  result text not null default 'pending' check (result in ('pending','ok','exception')),
  note text check (length(note) <= 1000),
  created_at timestamptz not null default now(),
  unique (engagement_id, source, ref_id)
);
create table if not exists public.audit_doc_requests (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  engagement_id uuid not null references public.audit_engagements(id) on delete cascade,
  to_user uuid not null, to_name text,
  text text not null check (length(btrim(text)) between 3 and 2000),
  due date,
  status text not null default 'open' check (status in ('open','provided','closed')),
  reply text check (length(reply) <= 4000), replied_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists audit_universe_co on public.audit_universe(company_id);
create index if not exists audit_plans_co on public.audit_plans(company_id);
create index if not exists audit_plan_items_co on public.audit_plan_items(company_id);
create index if not exists audit_plan_items_plan on public.audit_plan_items(plan_id);
create index if not exists audit_plan_items_uni on public.audit_plan_items(universe_id);
create index if not exists audit_engagements_item on public.audit_engagements(plan_item_id);
create index if not exists audit_findings_owner on public.audit_findings(owner_user) where owner_user is not null;
create index if not exists audit_steps_co on public.audit_steps(company_id);
create index if not exists audit_steps_eng on public.audit_steps(engagement_id, seq);
create index if not exists audit_evidence_co on public.audit_evidence(company_id);
create index if not exists audit_evidence_eng on public.audit_evidence(engagement_id);
create index if not exists audit_evidence_step on public.audit_evidence(step_id);
create index if not exists audit_evidence_find on public.audit_evidence(finding_id);
create index if not exists audit_samples_co on public.audit_samples(company_id);
create index if not exists audit_samples_step on public.audit_samples(step_id);
create index if not exists audit_doc_requests_co on public.audit_doc_requests(company_id);
create index if not exists audit_doc_requests_eng on public.audit_doc_requests(engagement_id);
create index if not exists audit_doc_requests_to on public.audit_doc_requests(to_user) where status = 'open';

-- guards: same company everywhere; a report once issued freezes its findings; closing records who verified
create or replace function public.audit_engagement_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    if old.status in ('reported','closed') then raise exception 'صدر تقرير المهمة: لا تُحذف'; end if;
    return old;
  end if;
  if new.plan_item_id is not null and not exists(select 1 from public.audit_plan_items i where i.id = new.plan_item_id and i.company_id = new.company_id) then raise exception 'بند الخطة ليس في منشأتك'; end if;
  if new.status in ('reported','closed') and (tg_op = 'INSERT' or old.status not in ('reported','closed')) then new.report_on := coalesce(new.report_on, public.riyadh_today()); end if;
  return new;
end $$;
drop trigger if exists audit_engagement_guard on public.audit_engagements;
create trigger audit_engagement_guard before insert or update or delete on public.audit_engagements for each row execute function public.audit_engagement_guard();
create or replace function public.audit_finding_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare rep boolean;
begin
  select a.status in ('reported','closed') into rep from public.audit_engagements a where a.id = case when tg_op = 'INSERT' then new.engagement_id else old.engagement_id end;
  if tg_op = 'DELETE' then
    if coalesce(rep, false) then raise exception 'صدر تقرير المهمة: لا تُحذف ملاحظاته'; end if;
    return old;
  end if;
  if tg_op = 'INSERT' and coalesce(rep, false) then raise exception 'صدر تقرير المهمة: أعد فتحها لإضافة ملاحظة'; end if;
  if tg_op = 'UPDATE' and coalesce(rep, false) and (new.title, new.detail, new.rating, new.recommendation, new.engagement_id) is distinct from (old.title, old.detail, old.rating, old.recommendation, old.engagement_id) then
    raise exception 'صدر تقرير المهمة: لا تُعدّل الملاحظة ولا توصيتها بعد الإصدار'; end if;
  if new.owner_user is not null and not exists(select 1 from public.members where company_id = new.company_id and user_id = new.owner_user) then raise exception 'المسؤول ليس في منشأتك'; end if;
  if new.status = 'closed' and (tg_op = 'INSERT' or old.status <> 'closed') then
    new.closed_on := coalesce(new.closed_on, public.riyadh_today()); new.verified_at := coalesce(new.verified_at, now()); new.verified_by_name := coalesce(new.verified_by_name, public.signer_name(new.company_id));
  elsif new.status <> 'closed' then new.closed_on := null; end if;
  return new;
end $$;
drop trigger if exists audit_finding_guard on public.audit_findings;
create trigger audit_finding_guard before insert or update or delete on public.audit_findings for each row execute function public.audit_finding_guard();
create or replace function public.audit_child_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare e uuid; f uuid; s uuid;
begin
  e := case tg_table_name when 'audit_plan_items' then null else (to_jsonb(new)->>'engagement_id')::uuid end;
  if tg_table_name = 'audit_plan_items' then
    if not exists(select 1 from public.audit_plans p where p.id = new.plan_id and p.company_id = new.company_id)
       or (new.universe_id is not null and not exists(select 1 from public.audit_universe u where u.id = new.universe_id and u.company_id = new.company_id)) then raise exception 'السجل ليس في منشأتك'; end if;
    return new;
  end if;
  if e is not null and not exists(select 1 from public.audit_engagements a where a.id = e and a.company_id = new.company_id) then raise exception 'المهمة ليست في منشأتك'; end if;
  if tg_table_name in ('audit_evidence','audit_samples') then
    s := (to_jsonb(new)->>'step_id')::uuid;
    if s is not null and not exists(select 1 from public.audit_steps x where x.id = s and x.company_id = new.company_id) then raise exception 'ورقة العمل ليست في منشأتك'; end if;
  end if;
  if tg_table_name = 'audit_evidence' then
    f := (to_jsonb(new)->>'finding_id')::uuid;
    if f is not null and not exists(select 1 from public.audit_findings x where x.id = f and x.company_id = new.company_id) then raise exception 'الملاحظة ليست في منشأتك'; end if;
  end if;
  if tg_table_name = 'audit_doc_requests' then
    if not exists(select 1 from public.members where company_id = new.company_id and user_id = (to_jsonb(new)->>'to_user')::uuid) then raise exception 'المستخدم ليس في منشأتك'; end if;
  end if;
  if tg_table_name = 'audit_steps' and tg_op = 'UPDATE' then
    -- a reviewed working paper that changes needs a new review
    if (to_jsonb(old)->>'reviewed_at') is not null and (to_jsonb(new)->>'reviewed_at') is not distinct from (to_jsonb(old)->>'reviewed_at')
       and (to_jsonb(new)->>'procedure', to_jsonb(new)->>'result', to_jsonb(new)->>'conclusion') is distinct from (to_jsonb(old)->>'procedure', to_jsonb(old)->>'result', to_jsonb(old)->>'conclusion') then
      new := jsonb_populate_record(new, jsonb_build_object('reviewed_by', null, 'reviewed_by_name', null, 'reviewed_at', null));
    end if;
  end if;
  return new;
end $$;
drop trigger if exists audit_child_guard on public.audit_plan_items;
create trigger audit_child_guard before insert or update on public.audit_plan_items for each row execute function public.audit_child_guard();
drop trigger if exists audit_child_guard on public.audit_steps;
create trigger audit_child_guard before insert or update on public.audit_steps for each row execute function public.audit_child_guard();
drop trigger if exists audit_child_guard on public.audit_evidence;
create trigger audit_child_guard before insert or update on public.audit_evidence for each row execute function public.audit_child_guard();
drop trigger if exists audit_child_guard on public.audit_samples;
create trigger audit_child_guard before insert or update on public.audit_samples for each row execute function public.audit_child_guard();
drop trigger if exists audit_child_guard on public.audit_doc_requests;
create trigger audit_child_guard before insert or update on public.audit_doc_requests for each row execute function public.audit_child_guard();

-- a plan starts as a draft (approval only through audit_plan_approve)
create or replace function public.audit_plan_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.status := 'draft'; new.approved_by_name := null; new.approved_on := null;
  return new;
end $$;
drop trigger if exists audit_plan_guard on public.audit_plans;
create trigger audit_plan_guard before insert on public.audit_plans for each row execute function public.audit_plan_guard();
-- the plan is approved by the owner or by the board secretariat on the audit committee's decision (the auditors do not approve their own plan)
create or replace function public.audit_plan_approve(p_plan uuid, p_body text default null) returns void
language plpgsql security definer set search_path = public as $$
declare p public.audit_plans;
begin
  select * into p from public.audit_plans where id = p_plan;
  if not found or not (public.has_role(p.company_id, array['owner']) or p.company_id in (select public.gov_cos())) then raise exception 'يعتمد الخطة المالك أو لجنة المراجعة عبر أمانة المجلس' using errcode = '42501'; end if;
  if not exists(select 1 from public.audit_plan_items where plan_id = p_plan) then raise exception 'أضف بنود الخطة أولا'; end if;
  update public.audit_plans set status = 'approved', approved_by_name = public.signer_name(p.company_id), approved_on = public.riyadh_today(),
         approved_body = coalesce(nullif(btrim(coalesce(p_body, '')), ''), approved_body) where id = p_plan;
end $$;

-- working papers: the preparer signs, then a reviewer who is someone else
create or replace function public.audit_step_sign(p_step uuid, p_kind text, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare s public.audit_steps;
begin
  select * into s from public.audit_steps where id = p_step;
  if not found or s.company_id not in (select public.grc_cos('audit')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_kind = 'prepare' then
    update public.audit_steps set prepared_by = (select auth.uid()), prepared_by_name = public.signer_name(s.company_id), prepared_at = now(),
           reviewed_by = null, reviewed_by_name = null, reviewed_at = null where id = p_step;
  elsif p_kind = 'review' then
    if s.prepared_at is null then raise exception 'يوقّع المُعِدّ ورقة العمل أولا'; end if;
    if s.prepared_by = (select auth.uid()) then raise exception 'يراجع ورقة العمل شخص غير من أعدّها'; end if;
    update public.audit_steps set reviewed_by = (select auth.uid()), reviewed_by_name = public.signer_name(s.company_id), reviewed_at = now(),
           review_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_step;
  else raise exception 'نوع التوقيع غير صحيح'; end if;
end $$;

-- a random sample from Waad's own records (the auditor needs every branch)
create or replace function public.audit_sample_draw(p_eng uuid, p_source text, p_from date, p_to date, p_n int, p_min numeric default 0, p_step uuid default null) returns int
language plpgsql security definer set search_path = public as $$
declare e public.audit_engagements; k int;
begin
  select * into e from public.audit_engagements where id = p_eng;
  if not found or e.company_id not in (select public.grc_cos('audit')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if e.company_id not in (select public.unscoped_cos()) then raise exception 'سحب العينات يحتاج صلاحية على كل الفروع' using errcode = '42501'; end if;
  if e.status in ('reported','closed') then raise exception 'صدر تقرير المهمة'; end if;
  if p_n is null or p_n not between 1 and 200 then raise exception 'حجم العينة من 1 إلى 200'; end if;
  if p_from is null or p_to is null or p_to < p_from then raise exception 'حدد الفترة'; end if;
  if p_step is not null and not exists(select 1 from public.audit_steps where id = p_step and engagement_id = p_eng) then raise exception 'ورقة العمل ليست في هذه المهمة'; end if;
  if p_source = 'sales_invoices' then
    insert into public.audit_samples(company_id, engagement_id, step_id, source, ref_id, ref_no, ref_date, amount)
    select e.company_id, p_eng, p_step, p_source, x.id, x.no, x.date, x.total from (select i.id, i.no, i.date, i.total from public.sales_invoices i
      where i.company_id = e.company_id and i.status = 'posted' and i.date between p_from and p_to and i.total >= coalesce(p_min, 0)
        and not exists(select 1 from public.audit_samples s where s.engagement_id = p_eng and s.source = p_source and s.ref_id = i.id) order by random() limit p_n) x;
  elsif p_source = 'purchase_bills' then
    insert into public.audit_samples(company_id, engagement_id, step_id, source, ref_id, ref_no, ref_date, amount)
    select e.company_id, p_eng, p_step, p_source, x.id, x.no, x.date, x.total from (select b.id, b.no, b.date, b.total from public.purchase_bills b
      where b.company_id = e.company_id and b.status = 'posted' and b.date between p_from and p_to and b.total >= coalesce(p_min, 0)
        and not exists(select 1 from public.audit_samples s where s.engagement_id = p_eng and s.source = p_source and s.ref_id = b.id) order by random() limit p_n) x;
  elsif p_source = 'payments' then
    insert into public.audit_samples(company_id, engagement_id, step_id, source, ref_id, ref_no, ref_date, amount)
    select e.company_id, p_eng, p_step, p_source, x.id, x.no, x.date, x.amount from (select y.id, y.no, y.date, y.amount from public.payments y
      where y.company_id = e.company_id and y.date between p_from and p_to and y.amount >= coalesce(p_min, 0)
        and not exists(select 1 from public.audit_samples s where s.engagement_id = p_eng and s.source = p_source and s.ref_id = y.id) order by random() limit p_n) x;
  elsif p_source = 'journal_entries' then
    insert into public.audit_samples(company_id, engagement_id, step_id, source, ref_id, ref_no, ref_date, amount)
    select e.company_id, p_eng, p_step, p_source, x.id, x.no, x.date, x.amt from (select j.id, j.no, j.date, (select sum(l.debit) from public.journal_lines l where l.entry_id = j.id) amt from public.journal_entries j
      where j.company_id = e.company_id and j.date between p_from and p_to
        and not exists(select 1 from public.audit_samples s where s.engagement_id = p_eng and s.source = p_source and s.ref_id = j.id)) x
     where coalesce(x.amt, 0) >= coalesce(p_min, 0) order by random() limit p_n;
  else raise exception 'مصدر غير صحيح'; end if;
  get diagnostics k = row_count;
  return k;
end $$;

-- the person a finding or a document request is assigned to
create or replace function public.my_findings(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'findings', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'title', f.title, 'detail', f.detail, 'rating', f.rating, 'recommendation', f.recommendation,
        'due', f.due, 'status', f.status, 'response', f.response, 'action_plan', f.action_plan, 'evidence', f.evidence, 'verify_note', f.verify_note,
        'ext_status', f.ext_status, 'ext_due', f.ext_due, 'engagement', a.title,
        'files', (select count(*) from public.audit_evidence v where v.finding_id = f.id)) order by f.due nulls last)
      from public.audit_findings f join public.audit_engagements a on a.id = f.engagement_id
     where f.company_id = p_company and f.owner_user = (select auth.uid()) and f.status <> 'closed'), '[]'),
    'requests', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'text', r.text, 'due', r.due, 'status', r.status, 'reply', r.reply, 'engagement', a.title) order by r.due nulls last)
      from public.audit_doc_requests r join public.audit_engagements a on a.id = r.engagement_id
     where r.company_id = p_company and r.to_user = (select auth.uid()) and r.status = 'open'), '[]'));
end $$;

create or replace function public.finding_respond(p_id uuid, p_plan text, p_response text, p_evidence text, p_submit boolean) returns void
language plpgsql security definer set search_path = public as $$
declare f public.audit_findings;
begin
  select * into f from public.audit_findings where id = p_id;
  if not found or f.owner_user is distinct from (select auth.uid()) or not public.is_member(f.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if f.status = 'closed' then raise exception 'الملاحظة مغلقة'; end if;
  if coalesce(p_submit, false) and length(btrim(coalesce(p_evidence, f.evidence, ''))) < 3 and not exists(select 1 from public.audit_evidence where finding_id = p_id) then
    raise exception 'أرفق دليل المعالجة أو صفه قبل طلب الإغلاق'; end if;
  update public.audit_findings set action_plan = coalesce(nullif(btrim(coalesce(p_plan, '')), ''), action_plan), response = coalesce(nullif(btrim(coalesce(p_response, '')), ''), response),
         evidence = coalesce(nullif(btrim(coalesce(p_evidence, '')), ''), evidence), responded_at = now(),
         status = case when coalesce(p_submit, false) then 'verifying' else 'in_progress' end
   where id = p_id;
end $$;

create or replace function public.finding_extend(p_id uuid, p_due date, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare f public.audit_findings;
begin
  select * into f from public.audit_findings where id = p_id;
  if not found or f.owner_user is distinct from (select auth.uid()) or not public.is_member(f.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if f.status = 'closed' then raise exception 'الملاحظة مغلقة'; end if;
  if p_due is null or p_due <= coalesce(f.due, public.riyadh_today()) then raise exception 'اختر موعدا بعد الموعد الحالي'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'اذكر سبب التمديد'; end if;
  update public.audit_findings set ext_due = p_due, ext_reason = btrim(p_reason), ext_status = 'requested' where id = p_id;
end $$;

create or replace function public.finding_extend_decide(p_id uuid, p_ok boolean, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare f public.audit_findings;
begin
  select * into f from public.audit_findings where id = p_id;
  if not found or f.company_id not in (select public.grc_cos('audit')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if f.ext_status <> 'requested' then raise exception 'لا يوجد طلب تمديد'; end if;
  update public.audit_findings set ext_status = case when p_ok then 'approved' else 'rejected' end,
         orig_due = case when p_ok then coalesce(orig_due, due) else orig_due end, due = case when p_ok then ext_due else due end,
         verify_note = coalesce(nullif(btrim(coalesce(p_note, '')), ''), verify_note) where id = p_id;
end $$;

create or replace function public.finding_verify(p_id uuid, p_ok boolean, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare f public.audit_findings;
begin
  select * into f from public.audit_findings where id = p_id;
  if not found or f.company_id not in (select public.grc_cos('audit')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if f.status = 'closed' then raise exception 'الملاحظة مغلقة'; end if;
  if not p_ok and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب إعادة الملاحظة للمسؤول'; end if;
  update public.audit_findings set status = case when p_ok then 'closed' else 'in_progress' end,
         verify_note = coalesce(nullif(btrim(coalesce(p_note, '')), ''), verify_note),
         verified_by_name = case when p_ok then public.signer_name(f.company_id) else verified_by_name end, verified_at = case when p_ok then now() else verified_at end
   where id = p_id;
end $$;

-- a file of evidence: the finding's owner (closure evidence) or the auditors
create or replace function public.finding_evidence_add(p_id uuid, p_title text, p_name text, p_mime text, p_data text) returns uuid
language plpgsql security definer set search_path = public as $$
declare f public.audit_findings; rid uuid;
begin
  select * into f from public.audit_findings where id = p_id;
  if not found or not ((f.owner_user = (select auth.uid()) and public.is_member(f.company_id)) or f.company_id in (select public.grc_cos('audit'))) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if f.status = 'closed' then raise exception 'الملاحظة مغلقة'; end if;
  if p_data is null or length(p_data) < 10 then raise exception 'اختر ملفا'; end if;
  if length(p_data) > 7000000 then raise exception 'الملف أكبر من 5 ميجابايت'; end if;
  insert into public.audit_evidence(company_id, engagement_id, finding_id, title, file_name, mime, data, by_name)
  values (f.company_id, f.engagement_id, p_id, coalesce(nullif(btrim(coalesce(p_title, '')), ''), p_name, 'دليل'), left(p_name, 200), left(p_mime, 100), p_data, public.signer_name(f.company_id))
  returning id into rid;
  return rid;
end $$;

create or replace function public.doc_request_reply(p_id uuid, p_reply text, p_name text default null, p_mime text default null, p_data text default null) returns void
language plpgsql security definer set search_path = public as $$
declare r public.audit_doc_requests;
begin
  select * into r from public.audit_doc_requests where id = p_id;
  if not found or r.to_user is distinct from (select auth.uid()) or not public.is_member(r.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status <> 'open' then raise exception 'الطلب مغلق'; end if;
  if length(btrim(coalesce(p_reply, ''))) < 2 and p_data is null then raise exception 'اكتب الرد أو أرفق المستند'; end if;
  if p_data is not null then
    if length(p_data) > 7000000 then raise exception 'الملف أكبر من 5 ميجابايت'; end if;
    insert into public.audit_evidence(company_id, engagement_id, title, file_name, mime, data, by_name)
    values (r.company_id, r.engagement_id, left(coalesce(p_name, 'مستند'), 200), left(p_name, 200), left(p_mime, 100), p_data, public.signer_name(r.company_id));
  end if;
  update public.audit_doc_requests set reply = nullif(btrim(coalesce(p_reply, '')), ''), replied_at = now(), status = 'provided' where id = p_id;
end $$;

-- findings by age (open ones): not due yet, 1–30, 31–90, 91–180, over 180 days late — by rating
create or replace function public.finding_aging(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today();
begin
  if p_company not in (select public.grc_cos('read')) and p_company not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_object_agg(rating, b) from (
    select rating, jsonb_build_object('not_due', count(*) filter (where due is null or due >= td), 'd30', count(*) filter (where td - due between 1 and 30),
      'd90', count(*) filter (where td - due between 31 and 90), 'd180', count(*) filter (where td - due between 91 and 180), 'over', count(*) filter (where td - due > 180),
      'extended', count(*) filter (where ext_status = 'approved')) b
      from public.audit_findings where company_id = p_company and status <> 'closed' group by rating) x), '{}');
end $$;

-- ================= 8. continuous controls monitoring =================
create table if not exists public.grc_exceptions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  rule text not null check (rule in ('void_sales','void_bill','je_reversal','manual_je_large','sod_bill_pay','deleted_record')),
  ref_table text, ref_id text not null, ref_no text,
  detail text check (length(detail) <= 1000),
  amount numeric(16,2),
  occurred_on date,
  status text not null default 'open' check (status in ('open','justified','issue')),
  reviewed_by_name text, reviewed_at timestamptz, note text check (length(note) <= 2000),
  created_at timestamptz not null default now(),
  unique (company_id, rule, ref_id)
);
create index if not exists grc_exceptions_co on public.grc_exceptions(company_id, status);
create or replace function public.ccm_scan(p_company uuid, p_from date default null) returns int
language plpgsql security definer set search_path = public as $$
declare f date := coalesce(p_from, public.riyadh_today() - 90); lim numeric; n int := 0; k int;
begin
  if p_company not in (select public.grc_cos('controls')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_company not in (select public.unscoped_cos()) then raise exception 'المراقبة المستمرة تحتاج صلاحية على كل الفروع' using errcode = '42501'; end if;
  select coalesce((select je_limit from public.grc_settings where company_id = p_company), 100000) into lim;
  insert into public.grc_exceptions(company_id, rule, ref_table, ref_id, ref_no, detail, amount, occurred_on)
  select p_company, 'void_sales', 'sales_invoices', i.id::text, i.no, left(coalesce(i.reason, i.note, ''), 1000), i.total, i.date from public.sales_invoices i
   where i.company_id = p_company and i.status = 'void' and i.date >= f on conflict do nothing;
  get diagnostics k = row_count; n := n + k;
  insert into public.grc_exceptions(company_id, rule, ref_table, ref_id, ref_no, detail, amount, occurred_on)
  select p_company, 'void_bill', 'purchase_bills', b.id::text, b.no, left(coalesce(b.note, ''), 1000), b.total, b.date from public.purchase_bills b
   where b.company_id = p_company and b.status = 'void' and b.date >= f on conflict do nothing;
  get diagnostics k = row_count; n := n + k;
  insert into public.grc_exceptions(company_id, rule, ref_table, ref_id, ref_no, detail, amount, occurred_on)
  select p_company, 'je_reversal', 'journal_entries', j.id::text, j.no, left(j.memo, 1000), (select sum(l.debit) from public.journal_lines l where l.entry_id = j.id), j.date from public.journal_entries j
   where j.company_id = p_company and j.source = 'reversal' and j.date >= f on conflict do nothing;
  get diagnostics k = row_count; n := n + k;
  insert into public.grc_exceptions(company_id, rule, ref_table, ref_id, ref_no, detail, amount, occurred_on)
  select p_company, 'manual_je_large', 'journal_entries', x.id::text, x.no, left(x.memo, 1000), x.amt, x.date from (select j.id, j.no, j.memo, j.date, (select sum(l.debit) from public.journal_lines l where l.entry_id = j.id) amt
      from public.journal_entries j where j.company_id = p_company and j.source = 'manual' and j.date >= f) x where x.amt >= lim on conflict do nothing;
  get diagnostics k = row_count; n := n + k;
  insert into public.grc_exceptions(company_id, rule, ref_table, ref_id, ref_no, detail, amount, occurred_on)
  select p_company, 'sod_bill_pay', 'payments', y.id::text, y.no, b.no, y.amount, y.date from public.payments y join public.purchase_bills b on b.id = y.bill_id
   where y.company_id = p_company and y.direction = 'out' and y.date >= f and y.created_by is not null and y.created_by = b.created_by on conflict do nothing;
  get diagnostics k = row_count; n := n + k;
  insert into public.grc_exceptions(company_id, rule, ref_table, ref_id, ref_no, detail, occurred_on)
  select p_company, 'deleted_record', l.entity, l.id::text, l.entity_id, left(coalesce(l.data->>'no', l.data->>'name', l.data->>'full_name', ''), 1000), (l.at at time zone 'Asia/Riyadh')::date from public.audit_log l
   where l.company_id = p_company and upper(l.action) = 'DELETE' and l.at >= f
     and l.entity in ('sales_invoices','purchase_bills','payments','journal_entries','employees','parties','items','fixed_assets','payroll_runs') on conflict do nothing;
  get diagnostics k = row_count; n := n + k;
  return n;
end $$;
create or replace function public.ccm_review(p_id uuid, p_status text, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare x public.grc_exceptions;
begin
  select * into x from public.grc_exceptions where id = p_id;
  if not found or x.company_id not in (select public.grc_cos('controls')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_status not in ('open','justified','issue') then raise exception 'حالة غير صحيحة'; end if;
  if p_status <> 'open' and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب ملاحظة المراجعة'; end if;
  update public.grc_exceptions set status = p_status, note = nullif(btrim(coalesce(p_note, '')), ''), reviewed_by_name = public.signer_name(x.company_id), reviewed_at = now() where id = p_id;
end $$;

-- ================= 9. PDPL =================
create table if not exists public.pdpl_ropa (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  activity text not null check (length(btrim(activity)) between 3 and 200),
  purpose text check (length(purpose) <= 2000),
  legal_basis text check (length(legal_basis) <= 300),
  data_categories text check (length(data_categories) <= 1000),
  sensitive boolean not null default false,
  subjects text check (length(subjects) <= 500),
  recipients text check (length(recipients) <= 1000),
  retention text check (length(retention) <= 300),
  systems text check (length(systems) <= 500),
  security_measures text check (length(security_measures) <= 2000),
  transfer_outside boolean not null default false,
  transfer_countries text check (length(transfer_countries) <= 300),
  transfer_basis text check (length(transfer_basis) <= 1000),
  dpia_required boolean not null default false,
  dpia_on date, dpia_result text check (length(dpia_result) <= 4000),
  owner_name text check (length(owner_name) <= 150),
  review_on date,
  created_at timestamptz not null default now()
);
create table if not exists public.pdpl_requests (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text,
  subject_name text not null check (length(btrim(subject_name)) between 2 and 150),
  contact text check (length(contact) <= 200),
  kind text not null check (kind in ('access','copy','correction','deletion','objection','withdraw_consent','other')),
  detail text check (length(detail) <= 4000),
  received_on date not null default public.riyadh_today(),
  due_on date,
  identity_checked boolean not null default false,
  status text not null default 'open' check (status in ('open','in_progress','extended','done','rejected')),
  response text check (length(response) <= 4000),
  closed_on date,
  handled_by_name text,
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
create table if not exists public.pdpl_breaches (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text,
  discovered_at timestamptz not null default now(),
  description text not null check (length(btrim(description)) between 5 and 4000),
  data_categories text check (length(data_categories) <= 1000),
  subjects_count int check (subjects_count >= 0),
  risk_level text not null default 'medium' check (risk_level in ('low','medium','high')),
  notify_by timestamptz,
  contained_at timestamptz,
  authority_notified_at timestamptz, authority_ref text check (length(authority_ref) <= 100),
  subjects_notified_at timestamptz,
  actions text check (length(actions) <= 4000),
  status text not null default 'open' check (status in ('open','contained','closed')),
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
create index if not exists pdpl_ropa_co on public.pdpl_ropa(company_id);
create index if not exists pdpl_requests_co on public.pdpl_requests(company_id, status);
create index if not exists pdpl_breaches_co on public.pdpl_breaches(company_id, status);
-- the response period and the notification window come from the company's settings (marked «to verify» in the screen)
create or replace function public.pdpl_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare s public.grc_settings;
begin
  select * into s from public.grc_settings where company_id = new.company_id;
  if tg_table_name = 'pdpl_requests' then
    if tg_op = 'INSERT' then new.no := coalesce(nullif(btrim(coalesce(new.no, '')), ''), public.next_doc_no(new.company_id, 'DSR')); end if;
    if new.due_on is null or (tg_op = 'UPDATE' and new.received_on is distinct from old.received_on) then new.due_on := new.received_on + coalesce(s.dsr_days, 30); end if;
    if new.status in ('done','rejected') then new.closed_on := coalesce(new.closed_on, public.riyadh_today()); new.handled_by_name := coalesce(new.handled_by_name, public.signer_name(new.company_id)); else new.closed_on := null; end if;
  else
    if tg_op = 'INSERT' then new.no := coalesce(nullif(btrim(coalesce(new.no, '')), ''), public.next_doc_no(new.company_id, 'BR')); end if;
    if new.notify_by is null or (tg_op = 'UPDATE' and new.discovered_at is distinct from old.discovered_at) then new.notify_by := new.discovered_at + make_interval(hours => coalesce(s.breach_hours, 72)); end if;
  end if;
  return new;
end $$;
drop trigger if exists pdpl_guard on public.pdpl_requests;
create trigger pdpl_guard before insert or update on public.pdpl_requests for each row execute function public.pdpl_guard();
drop trigger if exists pdpl_guard on public.pdpl_breaches;
create trigger pdpl_guard before insert or update on public.pdpl_breaches for each row execute function public.pdpl_guard();

-- ================= 10. business continuity =================
create table if not exists public.bcm_processes (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  name text not null check (length(btrim(name)) between 2 and 150),
  dept text check (length(dept) <= 150),
  owner_name text check (length(owner_name) <= 150),
  rto_hours int check (rto_hours >= 0), rpo_hours int check (rpo_hours >= 0), mtpd_hours int check (mtpd_hours >= 0),
  impact_fin int check (impact_fin between 1 and 5), impact_ops int check (impact_ops between 1 and 5),
  impact_legal int check (impact_legal between 1 and 5), impact_rep int check (impact_rep between 1 and 5),
  dependencies text check (length(dependencies) <= 2000),
  critical boolean not null default false,
  created_at timestamptz not null default now()
);
create table if not exists public.bcm_plans (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  title text not null check (length(btrim(title)) between 3 and 200),
  scope text check (length(scope) <= 2000),
  strategy text check (length(strategy) <= 4000),
  steps text check (length(steps) <= 8000),
  owner_name text check (length(owner_name) <= 150),
  version int not null default 1,
  approved_on date, review_on date,
  created_at timestamptz not null default now()
);
create table if not exists public.bcm_contacts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  plan_id uuid not null references public.bcm_plans(id) on delete cascade,
  seq int not null default 1,
  level int not null default 1 check (level between 1 and 5),
  name text not null check (length(btrim(name)) between 2 and 150),
  role text check (length(role) <= 150),
  phone text check (length(phone) <= 40),
  backup_name text check (length(backup_name) <= 150), backup_phone text check (length(backup_phone) <= 40)
);
create table if not exists public.bcm_exercises (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  plan_id uuid not null references public.bcm_plans(id) on delete cascade,
  kind text not null default 'tabletop' check (kind in ('tabletop','walkthrough','simulation','full')),
  held_on date not null,
  participants text check (length(participants) <= 1000),
  result text not null default 'passed' check (result in ('passed','partial','failed')),
  findings text check (length(findings) <= 4000),
  actions text check (length(actions) <= 4000),
  next_on date,
  created_at timestamptz not null default now()
);
create index if not exists bcm_processes_co on public.bcm_processes(company_id);
create index if not exists bcm_plans_co on public.bcm_plans(company_id);
create index if not exists bcm_contacts_co on public.bcm_contacts(company_id);
create index if not exists bcm_contacts_plan on public.bcm_contacts(plan_id, level, seq);
create index if not exists bcm_exercises_co on public.bcm_exercises(company_id);
create index if not exists bcm_exercises_plan on public.bcm_exercises(plan_id);
create or replace function public.bcm_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'bcm_plans' then
    if tg_op = 'UPDATE' and (new.strategy, new.steps, new.scope) is distinct from (old.strategy, old.steps, old.scope) then new.version := old.version + 1; new.approved_on := null; end if;
    return new;
  end if;
  if not exists(select 1 from public.bcm_plans p where p.id = (to_jsonb(new)->>'plan_id')::uuid and p.company_id = new.company_id) then raise exception 'الخطة ليست في منشأتك'; end if;
  return new;
end $$;
drop trigger if exists bcm_guard on public.bcm_plans;
create trigger bcm_guard before update on public.bcm_plans for each row execute function public.bcm_guard();
drop trigger if exists bcm_guard on public.bcm_contacts;
create trigger bcm_guard before insert or update on public.bcm_contacts for each row execute function public.bcm_guard();
drop trigger if exists bcm_guard on public.bcm_exercises;
create trigger bcm_guard before insert or update on public.bcm_exercises for each row execute function public.bcm_guard();

-- ================= 11. third parties / vendors =================
create table if not exists public.vendor_risk (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  party_id uuid not null references public.parties(id) on delete cascade,
  services text check (length(services) <= 1000),
  tier text not null default 'medium' check (tier in ('critical','high','medium','low')),
  data_access boolean not null default false,
  status text not null default 'pending' check (status in ('pending','approved','conditional','rejected')),
  dd_done boolean not null default false, dd_notes text check (length(dd_notes) <= 4000),
  score int check (score between 0 and 100),
  assessed_on date, review_months int not null default 12 check (review_months between 1 and 60), next_review date,
  notes text check (length(notes) <= 2000),
  created_at timestamptz not null default now(),
  unique (company_id, party_id)
);
create table if not exists public.vendor_assessments (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  vendor_id uuid not null references public.vendor_risk(id) on delete cascade,
  at date not null default public.riyadh_today(),
  answers jsonb not null default '{}',
  score int not null check (score between 0 and 100),
  result text not null check (result in ('pass','conditional','fail')),
  note text check (length(note) <= 2000),
  by_name text,
  created_at timestamptz not null default now()
);
create table if not exists public.vendor_certs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  party_id uuid not null references public.parties(id) on delete cascade,
  kind text not null check (kind in ('iso27001','iso9001','insurance','cr','zakat','gosi','saudization','license','other')),
  ref text check (length(ref) <= 100),
  issued_on date, expires_on date,
  note text check (length(note) <= 1000),
  created_at timestamptz not null default now()
);
create index if not exists vendor_risk_co on public.vendor_risk(company_id);
create index if not exists vendor_risk_party on public.vendor_risk(party_id);
create index if not exists vendor_assessments_co on public.vendor_assessments(company_id);
create index if not exists vendor_assessments_v on public.vendor_assessments(vendor_id);
create index if not exists vendor_certs_co on public.vendor_certs(company_id);
create index if not exists vendor_certs_party on public.vendor_certs(party_id);
create or replace function public.vendor_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'vendor_assessments' then
    if not exists(select 1 from public.vendor_risk v where v.id = new.vendor_id and v.company_id = new.company_id) then raise exception 'المورد ليس في منشأتك'; end if;
    new.by_name := coalesce(new.by_name, public.signer_name(new.company_id));
    update public.vendor_risk set score = new.score, assessed_on = new.at, next_review = (new.at + make_interval(months => review_months))::date,
           status = case when status = 'pending' then case new.result when 'pass' then 'approved' when 'conditional' then 'conditional' else 'rejected' end else status end
     where id = new.vendor_id;
    return new;
  end if;
  if not exists(select 1 from public.parties p where p.id = new.party_id and p.company_id = new.company_id and p.kind = 'supplier') then raise exception 'اختر موردا من منشأتك'; end if;
  return new;
end $$;
drop trigger if exists vendor_guard on public.vendor_risk;
create trigger vendor_guard before insert or update on public.vendor_risk for each row execute function public.vendor_guard();
drop trigger if exists vendor_guard on public.vendor_certs;
create trigger vendor_guard before insert or update on public.vendor_certs for each row execute function public.vendor_guard();
drop trigger if exists vendor_guard on public.vendor_assessments;
create trigger vendor_guard before insert on public.vendor_assessments for each row execute function public.vendor_guard();

-- ================= 12. gifts, conflicts of interest, sensitive positions =================
create table if not exists public.grc_gifts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  no text,
  employee_id uuid not null references public.employees(id) on delete cascade,
  direction text not null check (direction in ('received','given','offered_declined')),
  counterparty text not null check (length(btrim(counterparty)) between 2 and 200),
  description text not null check (length(btrim(description)) between 2 and 1000),
  value numeric(12,2) not null default 0 check (value >= 0),
  occurred_on date not null,
  needs_approval boolean not null default true,
  status text not null default 'declared' check (status in ('declared','approved','rejected','returned')),
  decided_by_name text, decided_at timestamptz, decision_note text check (length(decision_note) <= 1000),
  created_at timestamptz not null default now(),
  unique (company_id, no)
);
create table if not exists public.grc_sensitive (
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  reason text check (length(reason) <= 300),
  added_at timestamptz not null default now(),
  primary key (company_id, employee_id)
);
create table if not exists public.grc_coi (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  employee_id uuid not null references public.employees(id) on delete cascade,
  year int not null,
  has_conflict boolean not null,
  details text check (length(details) <= 4000),
  related text check (length(related) <= 2000),
  signed_name text,
  signed_at timestamptz not null default now(),
  review_note text check (length(review_note) <= 2000),
  unique (employee_id, year)
);
create index if not exists grc_gifts_co on public.grc_gifts(company_id, status);
create index if not exists grc_gifts_emp on public.grc_gifts(employee_id);
create index if not exists grc_sensitive_emp on public.grc_sensitive(employee_id);
create index if not exists grc_coi_co on public.grc_coi(company_id);

create or replace function public.gift_declare(p_company uuid, p jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); lim numeric; v numeric := coalesce(nullif(p->>'value', '')::numeric, 0); n text;
begin
  if me is null then raise exception 'حسابك غير مربوط بسجل موظف' using errcode = '42501'; end if;
  if coalesce(p->>'direction', '') not in ('received','given','offered_declined') then raise exception 'اختر نوع الإفصاح'; end if;
  if v < 0 then raise exception 'القيمة غير صحيحة'; end if;
  select gift_limit into lim from public.grc_settings where company_id = p_company;
  if (select count(*) from public.grc_gifts where employee_id = me and created_at > now() - interval '1 day') >= 20 then raise exception 'حد 20 إفصاحا في اليوم'; end if;
  n := public.next_doc_no(p_company, 'GF');
  insert into public.grc_gifts(company_id, no, employee_id, direction, counterparty, description, value, occurred_on, needs_approval)
  values (p_company, n, me, p->>'direction', btrim(coalesce(p->>'counterparty', '')), btrim(coalesce(p->>'description', '')), v,
          coalesce(nullif(p->>'occurred_on', '')::date, public.riyadh_today()), p->>'direction' <> 'offered_declined' and (lim is null or v > lim));
  return n;
end $$;
create or replace function public.gift_decide(p_id uuid, p_status text, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare g public.grc_gifts;
begin
  select * into g from public.grc_gifts where id = p_id;
  if not found or g.company_id not in (select public.grc_cos('compliance')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if g.employee_id in (select public.my_emp_ids()) then raise exception 'لا تبت في إفصاحك أنت'; end if;
  if p_status not in ('approved','rejected','returned') then raise exception 'حالة غير صحيحة'; end if;
  update public.grc_gifts set status = p_status, decided_by_name = public.signer_name(g.company_id), decided_at = now(), decision_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id;
end $$;
create or replace function public.coi_declare(p_company uuid, p_conflict boolean, p_details text, p_related text) returns void
language plpgsql security definer set search_path = public as $$
declare me uuid := public.my_employee(p_company); y int := extract(year from public.riyadh_today())::int;
begin
  if me is null then raise exception 'حسابك غير مربوط بسجل موظف' using errcode = '42501'; end if;
  if p_conflict is null then raise exception 'اختر: يوجد تعارض أو لا يوجد'; end if;
  if p_conflict and length(btrim(coalesce(p_details, ''))) < 5 then raise exception 'اذكر تفاصيل التعارض'; end if;
  insert into public.grc_coi(company_id, employee_id, year, has_conflict, details, related, signed_name)
  values (p_company, me, y, p_conflict, nullif(btrim(coalesce(p_details, '')), ''), nullif(btrim(coalesce(p_related, '')), ''), (select full_name from public.employees where id = me))
  on conflict (employee_id, year) do update set has_conflict = excluded.has_conflict, details = excluded.details, related = excluded.related, signed_at = now();
end $$;
create or replace function public.grc_sensitive_set(p_company uuid, p_emp uuid, p_on boolean, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_company not in (select public.grc_cos('compliance')) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not exists(select 1 from public.employees where id = p_emp and company_id = p_company) then raise exception 'الموظف ليس في منشأتك'; end if;
  if p_on then insert into public.grc_sensitive(company_id, employee_id, reason) values (p_company, p_emp, nullif(btrim(coalesce(p_reason, '')), ''))
    on conflict (company_id, employee_id) do update set reason = excluded.reason;
  else delete from public.grc_sensitive where company_id = p_company and employee_id = p_emp; end if;
end $$;

-- ================= 13. policies: versions, acknowledgements per version, drafts, targeting, quiz, exceptions =================
alter table public.policies add column if not exists ack_yearly boolean not null default false;
alter table public.policies add column if not exists target_depts uuid[];
alter table public.policies add column if not exists quiz jsonb;     -- questions and options only; the answers are in policy_quiz_keys

create table if not exists public.policy_versions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  policy_id uuid not null references public.policies(id) on delete cascade,
  version int not null,
  title text not null, title_en text, body text not null, body_en text,
  status text not null default 'current' check (status in ('current','superseded')),
  published_at timestamptz not null default now(), published_by_name text,
  approved_by_name text, approved_at timestamptz,
  change_note text check (length(change_note) <= 2000),
  superseded_at timestamptz,
  unique (policy_id, version)
);
create index if not exists policy_versions_co on public.policy_versions(company_id);

-- drill-rename: policy_acks policy_ack_log
-- the acknowledgements table keeps every version's acknowledgement (never deleted by an edit)
do $$ begin
  if to_regclass('public.policy_ack_log') is null then
    alter table public.policy_acks rename to policy_ack_log;
    alter table public.policy_ack_log add column version int;
    alter table public.policy_ack_log add column ack_year int not null default 0;
    alter table public.policy_ack_log add column quiz_score int check (quiz_score between 0 and 100);
    update public.policy_ack_log a set version = p.version from public.policies p where p.id = a.policy_id and a.version is null;
    alter table public.policy_ack_log alter column version set not null;
    alter table public.policy_ack_log drop constraint policy_acks_pkey;
    alter table public.policy_ack_log add constraint policy_ack_log_pkey primary key (policy_id, employee_id, version, ack_year);
  end if;
end $$;
create or replace function public.policy_ack_fill() returns trigger language plpgsql security definer set search_path = public as $$
declare p public.policies;
begin
  select * into p from public.policies where id = new.policy_id;
  if not found or p.company_id <> new.company_id then raise exception 'السياسة ليست في منشأتك'; end if;
  new.version := coalesce(new.version, p.version);
  if p.ack_yearly and new.ack_year = 0 then new.ack_year := extract(year from public.riyadh_today())::int; end if;
  return new;
end $$;
drop trigger if exists policy_ack_fill on public.policy_ack_log;
create trigger policy_ack_fill before insert on public.policy_ack_log for each row execute function public.policy_ack_fill();
-- «policy_acks» = the acknowledgements of each policy's current version (this year's, for a policy acknowledged yearly)
create or replace view public.policy_acks with (security_invoker = true) as
  select a.policy_id, a.company_id, a.employee_id, a.acked_at, a.version, a.quiz_score from public.policy_ack_log a
   where exists(select 1 from public.policies p where p.id = a.policy_id and p.version = a.version
                  and (not p.ack_yearly or a.ack_year = extract(year from public.riyadh_today())::int));
revoke all on public.policy_acks, public.policy_ack_log from anon;
revoke insert, update, delete on public.policy_acks, public.policy_ack_log from authenticated;
grant select on public.policy_acks, public.policy_ack_log to authenticated;

-- every published text is kept: a snapshot when a policy is created or its version rises; translations / approval update the current one
create or replace function public.policy_snapshot() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' or new.version <> old.version then
    update public.policy_versions set status = 'superseded', superseded_at = now() where policy_id = new.id and status = 'current' and version <> new.version;
    insert into public.policy_versions(company_id, policy_id, version, title, title_en, body, body_en, published_by_name, approved_by_name, approved_at)
    values (new.company_id, new.id, new.version, new.title, new.title_en, new.body, new.body_en, public.signer_name(new.company_id), new.approved_by_name, new.approved_at)
    on conflict (policy_id, version) do update set title = excluded.title, title_en = excluded.title_en, body = excluded.body, body_en = excluded.body_en, status = 'current', superseded_at = null;
  elsif (new.title, new.title_en, new.body_en, new.approved_by_name, new.approved_at) is distinct from (old.title, old.title_en, old.body_en, old.approved_by_name, old.approved_at) then
    update public.policy_versions set title = new.title, title_en = new.title_en, body_en = new.body_en, approved_by_name = new.approved_by_name, approved_at = new.approved_at
     where policy_id = new.id and version = new.version;
  end if;
  return null;
end $$;
drop trigger if exists policy_snapshot on public.policies;
create trigger policy_snapshot after insert or update on public.policies for each row execute function public.policy_snapshot();
insert into public.policy_versions(company_id, policy_id, version, title, title_en, body, body_en, published_at, approved_by_name, approved_at)
select p.company_id, p.id, p.version, p.title, p.title_en, p.body, p.body_en, p.created_at, p.approved_by_name, p.approved_at from public.policies p
on conflict (policy_id, version) do nothing;

create table if not exists public.policy_quiz_keys (
  policy_id uuid primary key references public.policies(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  answers int[] not null,
  pass_pct int not null default 80 check (pass_pct between 1 and 100)
);
create index if not exists policy_quiz_keys_co on public.policy_quiz_keys(company_id);
create table if not exists public.policy_drafts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  policy_id uuid references public.policies(id) on delete cascade,
  title text not null check (length(btrim(title)) >= 3), title_en text, body text not null check (length(btrim(body)) >= 10), body_en text,
  change_note text check (length(change_note) <= 2000),
  status text not null default 'draft' check (status in ('draft','in_review','approved','rejected','published')),
  approvers uuid[] not null default '{}',
  created_by uuid default auth.uid(), created_by_name text,
  submitted_at timestamptz, published_at timestamptz, published_version int,
  created_at timestamptz not null default now()
);
create table if not exists public.policy_draft_votes (
  draft_id uuid not null references public.policy_drafts(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null, name text,
  decision text not null check (decision in ('approve','reject')),
  note text check (length(note) <= 2000),
  at timestamptz not null default now(),
  primary key (draft_id, user_id)
);
create table if not exists public.policy_exceptions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  policy_id uuid not null references public.policies(id) on delete cascade,
  employee_id uuid references public.employees(id) on delete cascade,
  scope text check (length(scope) <= 300),
  reason text not null check (length(btrim(reason)) between 5 and 2000),
  valid_from date not null default public.riyadh_today(), valid_to date not null,
  status text not null default 'requested' check (status in ('requested','approved','rejected')),
  requested_by uuid default auth.uid(), requested_by_name text,
  decided_by_name text, decided_at timestamptz, note text check (length(note) <= 1000),
  created_at timestamptz not null default now(),
  check (valid_to >= valid_from)
);
create index if not exists policy_drafts_co on public.policy_drafts(company_id);
create index if not exists policy_drafts_pol on public.policy_drafts(policy_id);
create index if not exists policy_draft_votes_co on public.policy_draft_votes(company_id);
create index if not exists policy_exceptions_co on public.policy_exceptions(company_id);
create index if not exists policy_exceptions_pol on public.policy_exceptions(policy_id);
create index if not exists policy_exceptions_emp on public.policy_exceptions(employee_id);

-- who writes policies: owner/admin/HR, the compliance team
create or replace function public.pol_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select x from public.role_cos(array['owner','admin','hr']) x union select x from public.grc_cos('compliance') x
$$;
revoke all on function public.pol_cos() from public, anon;
grant execute on function public.pol_cos() to authenticated;

-- policy_save (0035) no longer deletes acknowledgements: a new text is a new version and the old acknowledgements stay with the old one
create or replace function public.policy_save(p_company uuid, p_id uuid, p_title text, p_title_en text, p_body text, p_body_en text, p_active boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare rid uuid := p_id;
begin
  if p_company not in (select public.pol_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(trim(coalesce(p_title, ''))) < 3 then raise exception 'اكتب عنوان السياسة'; end if;
  if length(trim(coalesce(p_body, ''))) < 10 then raise exception 'اكتب نص السياسة'; end if;
  if p_id is null then
    insert into public.policies(company_id, title, title_en, body, body_en, active) values (p_company, trim(p_title), nullif(trim(p_title_en), ''), trim(p_body), nullif(trim(p_body_en), ''), coalesce(p_active, true)) returning id into rid;
  else
    update public.policies set title = trim(p_title), title_en = nullif(trim(p_title_en), ''), body = trim(p_body), body_en = nullif(trim(p_body_en), ''), active = coalesce(p_active, true)
     where id = p_id and company_id = p_company;
    if not found then raise exception 'السياسة غير موجودة'; end if;
  end if;
  return rid;
end $$;

drop function if exists public.policy_ack(uuid);
create or replace function public.policy_ack(p_policy uuid, p_answers jsonb default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare p public.policies; me uuid; k public.policy_quiz_keys; sc int; ok int := 0; i int; v text;
begin
  select * into p from public.policies where id = p_policy and active;
  if not found then raise exception 'السياسة غير موجودة'; end if;
  me := public.my_employee(p.company_id);
  if me is null then raise exception 'حسابك غير مربوط بسجل موظف' using errcode = '42501'; end if;
  if coalesce(cardinality(p.target_depts), 0) > 0 and not exists(select 1 from public.employees e where e.id = me and e.department_id = any(p.target_depts)) then
    raise exception 'هذه السياسة لا تخص إدارتك'; end if;
  select * into k from public.policy_quiz_keys where policy_id = p.id;
  if found and coalesce(cardinality(k.answers), 0) > 0 then
    if p_answers is null or jsonb_typeof(p_answers) <> 'array' then raise exception 'أجب عن أسئلة اختبار الفهم أولا'; end if;
    for i in 1..cardinality(k.answers) loop
      v := p_answers->>(i - 1);
      if v ~ '^[0-9]{1,2}$' and v::int = k.answers[i] then ok := ok + 1; end if;
    end loop;
    sc := round(100.0 * ok / cardinality(k.answers));
    if sc < k.pass_pct then raise exception 'لم تجتز اختبار الفهم (% من 100)، راجع السياسة وحاول مرة أخرى', sc; end if;
  end if;
  insert into public.policy_ack_log(policy_id, company_id, employee_id, version, ack_year, quiz_score)
  values (p.id, p.company_id, me, p.version, case when p.ack_yearly then extract(year from public.riyadh_today())::int else 0 end, sc) on conflict do nothing;
  return jsonb_build_object('version', p.version, 'score', sc);
end $$;

create or replace function public.policy_settings_set(p_policy uuid, p_depts uuid[], p_yearly boolean, p_quiz jsonb default null) returns void
language plpgsql security definer set search_path = public as $$
declare p public.policies; q jsonb := '[]'; a int[] := '{}'; x jsonb; ans int;
begin
  select * into p from public.policies where id = p_policy;
  if not found or p.company_id not in (select public.pol_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if exists(select 1 from unnest(coalesce(p_depts, '{}')) d where not exists(select 1 from public.departments where id = d and company_id = p.company_id)) then raise exception 'الإدارة ليست في منشأتك'; end if;
  update public.policies set target_depts = nullif(p_depts, '{}'), ack_yearly = coalesce(p_yearly, false) where id = p_policy;
  if p_quiz is not null then
    if jsonb_typeof(p_quiz) <> 'array' or jsonb_array_length(p_quiz) > 10 then raise exception 'الاختبار من 10 أسئلة على الأكثر'; end if;
    for x in select * from jsonb_array_elements(p_quiz) loop
      if length(btrim(coalesce(x->>'q', ''))) < 3 or jsonb_typeof(x->'options') <> 'array' or jsonb_array_length(x->'options') not between 2 and 5 then raise exception 'لكل سؤال نص ومن 2 إلى 5 خيارات'; end if;
      ans := (x->>'answer')::int;
      if ans is null or ans < 0 or ans >= jsonb_array_length(x->'options') then raise exception 'حدد الإجابة الصحيحة لكل سؤال'; end if;
      q := q || jsonb_build_array(jsonb_build_object('q', btrim(x->>'q'), 'options', x->'options')); a := a || ans;
    end loop;
    update public.policies set quiz = case when jsonb_array_length(q) = 0 then null else q end where id = p_policy;
    if cardinality(a) = 0 then delete from public.policy_quiz_keys where policy_id = p_policy;
    else insert into public.policy_quiz_keys(policy_id, company_id, answers) values (p_policy, p.company_id, a) on conflict (policy_id) do update set answers = excluded.answers; end if;
  end if;
end $$;

-- drafts with several approvers (they must all approve), then publication as a new version
create or replace function public.policy_draft_save(p_company uuid, p_draft uuid, p_policy uuid, p_title text, p_title_en text, p_body text, p_body_en text, p_note text) returns uuid
language plpgsql security definer set search_path = public as $$
declare rid uuid := p_draft;
begin
  if p_company not in (select public.pol_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_policy is not null and not exists(select 1 from public.policies where id = p_policy and company_id = p_company) then raise exception 'السياسة غير موجودة'; end if;
  if length(btrim(coalesce(p_title, ''))) < 3 then raise exception 'اكتب عنوان السياسة'; end if;
  if length(btrim(coalesce(p_body, ''))) < 10 then raise exception 'اكتب نص السياسة'; end if;
  if p_draft is null then
    insert into public.policy_drafts(company_id, policy_id, title, title_en, body, body_en, change_note, created_by_name)
    values (p_company, p_policy, btrim(p_title), nullif(btrim(coalesce(p_title_en, '')), ''), btrim(p_body), nullif(btrim(coalesce(p_body_en, '')), ''), nullif(btrim(coalesce(p_note, '')), ''), public.signer_name(p_company))
    returning id into rid;
  else
    update public.policy_drafts set title = btrim(p_title), title_en = nullif(btrim(coalesce(p_title_en, '')), ''), body = btrim(p_body), body_en = nullif(btrim(coalesce(p_body_en, '')), ''),
           change_note = nullif(btrim(coalesce(p_note, '')), ''), status = 'draft', submitted_at = null
     where id = p_draft and company_id = p_company and status in ('draft','rejected','in_review','approved');
    if not found then raise exception 'المسودة غير موجودة أو نُشرت'; end if;
    delete from public.policy_draft_votes where draft_id = p_draft;    -- a changed text is voted on again
  end if;
  return rid;
end $$;
create or replace function public.policy_draft_submit(p_draft uuid, p_approvers uuid[]) returns void
language plpgsql security definer set search_path = public as $$
declare d public.policy_drafts; ap uuid[] := array(select distinct x from unnest(coalesce(p_approvers, '{}')) x);
begin
  select * into d from public.policy_drafts where id = p_draft;
  if not found or d.company_id not in (select public.pol_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if d.status not in ('draft','rejected') then raise exception 'المسودة ليست في مرحلة الصياغة'; end if;
  if cardinality(ap) = 0 then raise exception 'اختر معتمدا واحدا على الأقل'; end if;
  if exists(select 1 from unnest(ap) u where not exists(select 1 from public.members m where m.company_id = d.company_id and m.user_id = u)) then raise exception 'المعتمد ليس في منشأتك'; end if;
  delete from public.policy_draft_votes where draft_id = p_draft;
  update public.policy_drafts set approvers = ap, status = 'in_review', submitted_at = now() where id = p_draft;
end $$;
create or replace function public.policy_draft_vote(p_draft uuid, p_ok boolean, p_note text default null) returns text
language plpgsql security definer set search_path = public as $$
declare d public.policy_drafts; st text;
begin
  select * into d from public.policy_drafts where id = p_draft;
  if not found or not ((select auth.uid()) = any(d.approvers)) or not public.is_member(d.company_id) then raise exception 'لست من معتمدي هذه المسودة' using errcode = '42501'; end if;
  if d.status <> 'in_review' then raise exception 'المسودة ليست بانتظار الاعتماد'; end if;
  if not p_ok and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  insert into public.policy_draft_votes(draft_id, company_id, user_id, name, decision, note)
  values (p_draft, d.company_id, (select auth.uid()), public.signer_name(d.company_id), case when p_ok then 'approve' else 'reject' end, nullif(btrim(coalesce(p_note, '')), ''))
  on conflict (draft_id, user_id) do update set decision = excluded.decision, note = excluded.note, at = now();
  st := case when not p_ok then 'rejected'
             when (select count(*) from public.policy_draft_votes v where v.draft_id = p_draft and v.decision = 'approve' and v.user_id = any(d.approvers)) >= cardinality(d.approvers) then 'approved'
             else 'in_review' end;
  update public.policy_drafts set status = st where id = p_draft;
  return st;
end $$;
create or replace function public.policy_draft_publish(p_draft uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare d public.policy_drafts; pid uuid; names text;
begin
  select * into d from public.policy_drafts where id = p_draft for update;
  if not found or d.company_id not in (select public.pol_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if d.status <> 'approved' then raise exception 'تُنشر المسودة بعد اعتماد كل المعتمدين'; end if;
  pid := public.policy_save(d.company_id, d.policy_id, d.title, d.title_en, d.body, d.body_en, true);
  select string_agg(v.name, '، ' order by v.at) into names from public.policy_draft_votes v where v.draft_id = p_draft and v.decision = 'approve';
  update public.policies set approved_by_name = left(names, 500), approved_at = now() where id = pid;
  update public.policy_versions set change_note = d.change_note where policy_id = pid and status = 'current';
  update public.policy_drafts set status = 'published', published_at = now(), policy_id = pid, published_version = (select version from public.policies where id = pid) where id = p_draft;
  return pid;
end $$;

create or replace function public.policy_exception_request(p_policy uuid, p_emp uuid, p_scope text, p_reason text, p_from date, p_to date) returns uuid
language plpgsql security definer set search_path = public as $$
declare p public.policies; rid uuid;
begin
  select * into p from public.policies where id = p_policy;
  if not found or not public.is_member(p.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_emp is not null and not exists(select 1 from public.employees where id = p_emp and company_id = p.company_id) then raise exception 'الموظف ليس في منشأتك'; end if;
  if p_to is null or p_to < coalesce(p_from, public.riyadh_today()) then raise exception 'حدد مدة الاستثناء'; end if;
  if (select count(*) from public.policy_exceptions where requested_by = (select auth.uid()) and created_at > now() - interval '1 day') >= 10 then raise exception 'حد 10 طلبات في اليوم'; end if;
  insert into public.policy_exceptions(company_id, policy_id, employee_id, scope, reason, valid_from, valid_to, requested_by_name)
  values (p.company_id, p_policy, p_emp, nullif(btrim(coalesce(p_scope, '')), ''), btrim(coalesce(p_reason, '')), coalesce(p_from, public.riyadh_today()), p_to, public.signer_name(p.company_id))
  returning id into rid;
  return rid;
end $$;
create or replace function public.policy_exception_decide(p_id uuid, p_ok boolean, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare x public.policy_exceptions;
begin
  select * into x from public.policy_exceptions where id = p_id;
  if not found or x.company_id not in (select public.pol_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if x.requested_by = (select auth.uid()) then raise exception 'لا تبت في طلبك أنت'; end if;
  if x.status <> 'requested' then raise exception 'بُتّ في الطلب'; end if;
  update public.policy_exceptions set status = case when p_ok then 'approved' else 'rejected' end, decided_by_name = public.signer_name(x.company_id), decided_at = now(),
         note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id;
end $$;

-- acknowledgement rates (0234) now count the current version and the targeted staff only
create or replace function public.policy_ack_stats(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today(); y int := extract(year from public.riyadh_today())::int;
begin
  if not (p_company in (select public.pol_cos()) or p_company in (select public.gov_cos())) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'title', p.title, 'version', p.version, 'owner', p.owner_name, 'review_due', p.review_due, 'active', p.active,
      'approved_by', p.approved_by_name, 'yearly', p.ack_yearly, 'targeted', coalesce(cardinality(p.target_depts), 0) > 0, 'quiz', p.quiz is not null,
      'versions', (select count(*) from public.policy_versions v where v.policy_id = p.id),
      'employees', (select count(*) from public.employees e where e.company_id = p_company and (e.end_date is null or e.end_date >= td)
                      and (coalesce(cardinality(p.target_depts), 0) = 0 or e.department_id = any(p.target_depts))),
      'acked', (select count(*) from public.policy_ack_log a join public.employees e on e.id = a.employee_id
                 where a.policy_id = p.id and a.version = p.version and (not p.ack_yearly or a.ack_year = y) and (e.end_date is null or e.end_date >= td)
                   and (coalesce(cardinality(p.target_depts), 0) = 0 or e.department_id = any(p.target_depts)))) order by p.title)
    from public.policies p where p.company_id = p_company), '[]');
end $$;
-- one policy's versions, and who acknowledged which version
create or replace function public.policy_history(p_policy uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p public.policies;
begin
  select * into p from public.policies where id = p_policy;
  if not found or not (p.company_id in (select public.pol_cos()) or p.company_id in (select public.gov_cos())) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('current', p.version,
    'versions', coalesce((select jsonb_agg(jsonb_build_object('version', v.version, 'title', v.title, 'body', v.body, 'status', v.status, 'published_at', v.published_at,
        'published_by', v.published_by_name, 'approved_by', v.approved_by_name, 'note', v.change_note,
        'acks', (select count(*) from public.policy_ack_log a where a.policy_id = p.id and a.version = v.version)) order by v.version desc)
      from public.policy_versions v where v.policy_id = p.id), '[]'),
    'acks', coalesce((select jsonb_agg(jsonb_build_object('emp', e.full_name, 'emp_no', e.emp_no, 'version', a.version, 'year', nullif(a.ack_year, 0), 'at', a.acked_at, 'score', a.quiz_score) order by a.acked_at desc)
      from public.policy_ack_log a join public.employees e on e.id = a.employee_id where a.policy_id = p.id), '[]'));
end $$;

-- ================= 14. board minutes, calendar, charters =================
alter table public.gov_meetings add column if not exists minutes_status text not null default 'draft' check (minutes_status in ('draft','circulated','approved'));
alter table public.gov_meetings add column if not exists minutes_round int not null default 0;
alter table public.gov_meetings add column if not exists minutes_approved_at timestamptz;
alter table public.gov_bodies add column if not exists charter text check (length(charter) <= 20000);
alter table public.gov_bodies add column if not exists charter_version int not null default 0;
alter table public.gov_bodies add column if not exists charter_approved_on date;
alter table public.gov_bodies add column if not exists charter_review_on date;
create table if not exists public.gov_minute_acts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  meeting_id uuid not null references public.gov_meetings(id) on delete cascade,
  member_id uuid not null references public.gov_members(id) on delete cascade,
  round int not null,
  action text not null check (action in ('comment','approve','sign')),
  note text check (length(note) <= 4000),
  at timestamptz not null default now(),
  unique (meeting_id, member_id, round, action)
);
create table if not exists public.gov_calendar (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  body_id uuid references public.gov_bodies(id) on delete cascade,
  title text not null check (length(btrim(title)) between 3 and 200),
  kind text not null default 'meeting' check (kind in ('meeting','report','disclosure','evaluation','assembly','other')),
  month int not null check (month between 1 and 12), day int check (day between 1 and 31),
  owner_name text check (length(owner_name) <= 150),
  notes text check (length(notes) <= 1000),
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists public.gov_calendar_done (
  calendar_id uuid not null references public.gov_calendar(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  year int not null, done_on date not null default public.riyadh_today(), note text check (length(note) <= 1000),
  primary key (calendar_id, year)
);
create index if not exists gov_minute_acts_co on public.gov_minute_acts(company_id);
create index if not exists gov_minute_acts_member on public.gov_minute_acts(member_id);
create index if not exists gov_calendar_co on public.gov_calendar(company_id);
create index if not exists gov_calendar_body on public.gov_calendar(body_id);
create index if not exists gov_calendar_done_co on public.gov_calendar_done(company_id);

-- the minutes: changed while circulating → back to draft; approved → locked
create or replace function public.gov_minutes_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.minutes is distinct from old.minutes then
    if old.minutes_status = 'approved' then raise exception 'اعتُمد المحضر: لا يُعدّل نصه'; end if;
    if old.minutes_status = 'circulated' then new.minutes_status := 'draft'; end if;
  end if;
  return new;
end $$;
drop trigger if exists gov_minutes_guard on public.gov_meetings;
create trigger gov_minutes_guard before update on public.gov_meetings for each row execute function public.gov_minutes_guard();
create or replace function public.gov_charter_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.charter is distinct from old.charter then new.charter_version := old.charter_version + 1; new.charter_approved_on := null; end if;
  return new;
end $$;
drop trigger if exists gov_charter_guard on public.gov_bodies;
create trigger gov_charter_guard before update on public.gov_bodies for each row execute function public.gov_charter_guard();
create or replace function public.gov_calendar_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'gov_calendar' then
    if new.body_id is not null and not exists(select 1 from public.gov_bodies b where b.id = new.body_id and b.company_id = new.company_id) then raise exception 'المجلس أو اللجنة ليس في منشأتك'; end if;
  elsif not exists(select 1 from public.gov_calendar c where c.id = new.calendar_id and c.company_id = new.company_id) then raise exception 'البند ليس في منشأتك'; end if;
  return new;
end $$;
drop trigger if exists gov_calendar_guard on public.gov_calendar;
create trigger gov_calendar_guard before insert or update on public.gov_calendar for each row execute function public.gov_calendar_guard();
drop trigger if exists gov_calendar_guard on public.gov_calendar_done;
create trigger gov_calendar_guard before insert or update on public.gov_calendar_done for each row execute function public.gov_calendar_guard();

create or replace function public.gov_minutes_circulate(p_meeting uuid) returns void
language plpgsql security definer set search_path = public as $$
declare m public.gov_meetings;
begin
  select * into m from public.gov_meetings where id = p_meeting;
  if not found or m.company_id not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(btrim(coalesce(m.minutes, ''))) < 10 then raise exception 'اكتب المحضر أولا'; end if;
  if m.minutes_status = 'approved' then raise exception 'اعتُمد المحضر'; end if;
  update public.gov_meetings set minutes_status = 'circulated', minutes_round = minutes_round + 1 where id = p_meeting;
end $$;
create or replace function public.gov_minutes_do(p_member uuid, p_meeting uuid, p_action text, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare m public.gov_meetings; g public.gov_members;
begin
  select * into g from public.gov_members where id = p_member;
  select * into m from public.gov_meetings where id = p_meeting;
  if g.id is null or m.id is null or m.body_id <> g.body_id then raise exception 'لست عضوا في هذا المجلس أو اللجنة' using errcode = '42501'; end if;
  if g.until is not null and g.until < public.riyadh_today() then raise exception 'انتهت عضويتك' using errcode = '42501'; end if;
  if m.minutes_status <> 'circulated' then raise exception 'المحضر ليس معروضا للاعتماد'; end if;
  if p_action not in ('comment','approve','sign') then raise exception 'إجراء غير صحيح'; end if;
  if p_action = 'comment' and length(btrim(coalesce(p_note, ''))) < 2 then raise exception 'اكتب ملاحظتك'; end if;
  if p_action = 'sign' and not exists(select 1 from public.gov_minute_acts where meeting_id = p_meeting and member_id = p_member and round = m.minutes_round and action = 'approve') then
    insert into public.gov_minute_acts(company_id, meeting_id, member_id, round, action) values (m.company_id, p_meeting, p_member, m.minutes_round, 'approve') on conflict do nothing; end if;
  insert into public.gov_minute_acts(company_id, meeting_id, member_id, round, action, note) values (m.company_id, p_meeting, p_member, m.minutes_round, p_action, nullif(btrim(coalesce(p_note, '')), ''))
  on conflict (meeting_id, member_id, round, action) do update set note = excluded.note, at = now();
end $$;
revoke all on function public.gov_minutes_do(uuid, uuid, text, text) from public, anon, authenticated;
create or replace function public.gov_minutes_act(p_meeting uuid, p_action text, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare mid uuid;
begin
  select g.id into mid from public.gov_members g join public.gov_meetings m on m.body_id = g.body_id
   where m.id = p_meeting and g.user_id = (select auth.uid()) and public.is_member(g.company_id) limit 1;
  if mid is null then raise exception 'لست عضوا في هذا المجلس أو اللجنة' using errcode = '42501'; end if;
  perform public.gov_minutes_do(mid, p_meeting, p_action, p_note);
end $$;
create or replace function public.gov_portal_minutes(p_token text, p_meeting uuid, p_action text, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
begin perform public.gov_minutes_do((public.gov_member_by_token(p_token)).id, p_meeting, p_action, p_note); end $$;
create or replace function public.gov_minutes_finalize(p_meeting uuid) returns void
language plpgsql security definer set search_path = public as $$
declare m public.gov_meetings;
begin
  select * into m from public.gov_meetings where id = p_meeting;
  if not found or m.company_id not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if m.minutes_status <> 'circulated' then raise exception 'اعرض المحضر على الأعضاء أولا'; end if;
  update public.gov_meetings set minutes_status = 'approved', minutes_approved_at = now() where id = p_meeting;
end $$;
create or replace function public.gov_minutes_state(p_meeting uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m public.gov_meetings;
begin
  select * into m from public.gov_meetings where id = p_meeting;
  if not found or m.company_id not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('status', m.minutes_status, 'round', m.minutes_round, 'approved_at', m.minutes_approved_at,
    'members', coalesce((select jsonb_agg(jsonb_build_object('name', g.name, 'role', g.role,
        'approved', exists(select 1 from public.gov_minute_acts a where a.meeting_id = m.id and a.member_id = g.id and a.round = m.minutes_round and a.action = 'approve'),
        'signed', (select a.at from public.gov_minute_acts a where a.meeting_id = m.id and a.member_id = g.id and a.round = m.minutes_round and a.action = 'sign'),
        'comments', coalesce((select jsonb_agg(jsonb_build_object('note', a.note, 'round', a.round, 'at', a.at) order by a.at) from public.gov_minute_acts a where a.meeting_id = m.id and a.member_id = g.id and a.action = 'comment'), '[]')) order by g.name)
      from public.gov_members g where g.body_id = m.body_id and (g.until is null or g.until >= public.riyadh_today())), '[]'));
end $$;
create or replace function public.gov_charter_approve(p_body uuid) returns void
language plpgsql security definer set search_path = public as $$
declare b public.gov_bodies;
begin
  select * into b from public.gov_bodies where id = p_body;
  if not found or b.company_id not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if length(btrim(coalesce(b.charter, ''))) < 10 then raise exception 'اكتب الميثاق أولا'; end if;
  update public.gov_bodies set charter_approved_on = public.riyadh_today() where id = p_body;
end $$;
-- the governance extras: members whose membership ends within 60 days, calendar items of this month / overdue, minutes waiting, charters due
create or replace function public.gov_extra_alerts(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today(); y int := extract(year from public.riyadh_today())::int; mo int := extract(month from public.riyadh_today())::int;
begin
  if p_company not in (select public.gov_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'members_ending', coalesce((select jsonb_agg(jsonb_build_object('name', g.name, 'body', b.name, 'until', g.until) order by g.until)
       from public.gov_members g join public.gov_bodies b on b.id = g.body_id where g.company_id = p_company and g.until between td and td + 60), '[]'),
    'calendar_due', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'title', c.title, 'month', c.month, 'day', c.day, 'late', c.month < mo) order by c.month, c.day)
       from public.gov_calendar c where c.company_id = p_company and c.active and c.month <= mo
        and not exists(select 1 from public.gov_calendar_done d where d.calendar_id = c.id and d.year = y)), '[]'),
    'minutes_circulating', (select count(*) from public.gov_meetings where company_id = p_company and minutes_status = 'circulated'),
    'charters_review', (select count(*) from public.gov_bodies where company_id = p_company and active and charter_review_on <= td + 30));
end $$;

-- the external board member's link (0237) now carries the minutes' review state
create or replace function public.gov_portal_view(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m public.gov_members; y int := extract(year from public.riyadh_today())::int;
begin
  m := public.gov_member_by_token(p_token);
  return jsonb_build_object('member', m.name, 'role', m.role, 'id', m.id,
    'company', (select name from public.companies where id = m.company_id), 'body', (select name from public.gov_bodies where id = m.body_id),
    'meetings', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'at', g.at, 'status', g.status, 'place', g.place, 'agenda', g.agenda, 'minutes', g.minutes,
        'minutes_status', g.minutes_status,
        'my_approved', exists(select 1 from public.gov_minute_acts a where a.meeting_id = g.id and a.member_id = m.id and a.round = g.minutes_round and a.action = 'approve'),
        'my_signed', exists(select 1 from public.gov_minute_acts a where a.meeting_id = g.id and a.member_id = m.id and a.round = g.minutes_round and a.action = 'sign'),
        'docs', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'title', d.title)) from public.gov_docs d where d.meeting_id = g.id), '[]')) order by g.at desc)
      from (select * from public.gov_meetings where body_id = m.body_id order by at desc limit 20) g), '[]'),
    'votes', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'no', r.no, 'text', r.text, 'ends', r.vote_ends,
        'mine', (select v.vote from public.gov_votes v where v.resolution_id = r.id and v.member_id = m.id)) order by r.vote_ends)
      from public.gov_resolutions r where r.body_id = m.body_id and r.vote_status = 'open' and r.vote_ends > now()), '[]'),
    'disclosed', exists(select 1 from public.gov_disclosures d where d.member_id = m.id and d.year = y), 'year', y,
    'evaluations', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'year', e.year, 'questions', e.questions,
        'done', exists(select 1 from public.gov_eval_answers a where a.evaluation_id = e.id and a.member_id = m.id)))
      from public.gov_evaluations e where e.body_id = m.body_id and e.status = 'open'), '[]'));
end $$;
-- the internal board portal: my members' minutes waiting for me
create or replace function public.my_minutes(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'no', m.no, 'at', m.at, 'body', b.name, 'minutes', m.minutes, 'round', m.minutes_round,
      'approved', exists(select 1 from public.gov_minute_acts a where a.meeting_id = m.id and a.member_id = g.id and a.round = m.minutes_round and a.action = 'approve'),
      'signed', exists(select 1 from public.gov_minute_acts a where a.meeting_id = m.id and a.member_id = g.id and a.round = m.minutes_round and a.action = 'sign')) order by m.at desc)
    from public.gov_members g join public.gov_meetings m on m.body_id = g.body_id join public.gov_bodies b on b.id = m.body_id
   where g.company_id = p_company and g.user_id = (select auth.uid()) and (g.until is null or g.until >= public.riyadh_today()) and m.minutes_status = 'circulated'), '[]');
end $$;

-- ================= 15. the dashboard and the bell =================
create or replace function public.grc_dashboard(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today(); y int := extract(year from public.riyadh_today())::int; pl public.audit_plans;
begin
  if not (p_company in (select public.grc_cos('read')) or p_company in (select public.gov_cos())) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into pl from public.audit_plans where company_id = p_company and year = y;
  return jsonb_build_object('as_of', td,
    'risks', coalesce((select jsonb_agg(x order by (x->>'score')::int desc) from (
        select jsonb_build_object('id', r.id, 'title', r.title, 'category', r.category, 'inherent', r.likelihood * r.impact,
          'score', coalesce(r.res_likelihood * r.res_impact, r.likelihood * r.impact),
          'prev', (select coalesce(a.res_likelihood * a.res_impact, a.likelihood * a.impact) from public.risk_assessments a where a.risk_id = r.id order by a.at desc offset 1 limit 1)) x
          from public.risks r where r.company_id = p_company and r.status = 'open' order by coalesce(r.res_likelihood * r.res_impact, r.likelihood * r.impact) desc limit 10) t), '[]'),
    'risks_open', (select count(*) from public.risks where company_id = p_company and status = 'open'),
    'over_appetite', (select count(*) from public.risk_over_appetite(p_company)),
    'kri_breach', (select count(*) from public.grc_kris where company_id = p_company and active and last_level = 'breach'),
    'plan', case when pl.id is null then null else jsonb_build_object('year', pl.year, 'status', pl.status, 'approved_on', pl.approved_on,
        'items', (select count(*) from public.audit_plan_items where plan_id = pl.id),
        'done', (select count(*) from public.audit_plan_items i where i.plan_id = pl.id and exists(select 1 from public.audit_engagements e where e.plan_item_id = i.id and e.status in ('reported','closed'))),
        'started', (select count(*) from public.audit_plan_items i where i.plan_id = pl.id and exists(select 1 from public.audit_engagements e where e.plan_item_id = i.id)),
        'planned_hours', (select coalesce(sum(planned_hours), 0) from public.audit_plan_items where plan_id = pl.id),
        'actual_hours', (select coalesce(sum(e.actual_hours), 0) from public.audit_engagements e join public.audit_plan_items i on i.id = e.plan_item_id where i.plan_id = pl.id)) end,
    'findings', jsonb_build_object('open', (select count(*) from public.audit_findings where company_id = p_company and status <> 'closed'),
        'overdue', (select count(*) from public.audit_findings where company_id = p_company and status <> 'closed' and due < td),
        'high', (select count(*) from public.audit_findings where company_id = p_company and status <> 'closed' and rating = 'high'),
        'verifying', (select count(*) from public.audit_findings where company_id = p_company and status = 'verifying'),
        'aging', public.finding_aging(p_company)),
    'whistle', public.wb_stats(p_company),
    'compliance', jsonb_build_object(
        'by_status', coalesce((select jsonb_object_agg(status, n) from (select status, count(*) n from public.grc_obligations where company_id = p_company and active group by status) x), '{}'),
        'due', (select count(*) from public.grc_obligations where company_id = p_company and active and next_due <= td + 14),
        'reg_changes', (select count(*) from public.grc_reg_changes where company_id = p_company and status in ('new','assessing')),
        'controls_ineffective', (select count(*) from public.grc_controls where company_id = p_company and active and (design = 'ineffective' or operating = 'ineffective')),
        'controls_untested', (select count(*) from public.grc_controls where company_id = p_company and active and key_control and operating = 'not_tested'),
        'exceptions_open', (select count(*) from public.grc_exceptions where company_id = p_company and status = 'open')),
    'privacy', jsonb_build_object('dsr_open', (select count(*) from public.pdpl_requests where company_id = p_company and status in ('open','in_progress','extended')),
        'dsr_late', (select count(*) from public.pdpl_requests where company_id = p_company and status in ('open','in_progress','extended') and due_on < td),
        'breaches_open', (select count(*) from public.pdpl_breaches where company_id = p_company and status <> 'closed'),
        'breach_notify_late', (select count(*) from public.pdpl_breaches where company_id = p_company and authority_notified_at is null and notify_by < now()),
        'transfers', (select count(*) from public.pdpl_ropa where company_id = p_company and transfer_outside)),
    'legal', jsonb_build_object('open', (select count(*) from public.legal_cases where company_id = p_company and status not in ('settled','closed')),
        'claims', (select coalesce(sum(claim_amount), 0) from public.legal_cases where company_id = p_company and status not in ('settled','closed') and our_role = 'defendant')),
    'vendors', jsonb_build_object('review_due', (select count(*) from public.vendor_risk where company_id = p_company and next_review <= td + 30),
        'critical', (select count(*) from public.vendor_risk where company_id = p_company and tier = 'critical'),
        'certs_expiring', (select count(*) from public.vendor_certs where company_id = p_company and expires_on <= td + 30)),
    'bcm', jsonb_build_object('critical', (select count(*) from public.bcm_processes where company_id = p_company and critical),
        'plans', (select count(*) from public.bcm_plans where company_id = p_company),
        'exercises_due', (select count(*) from public.bcm_plans p where p.company_id = p_company
           and coalesce((select max(e.next_on) from public.bcm_exercises e where e.plan_id = p.id), p.created_at::date + 365) <= td)),
    'ethics', jsonb_build_object('gifts_pending', (select count(*) from public.grc_gifts where company_id = p_company and status = 'declared' and needs_approval),
        'coi_missing', (select count(*) from public.grc_sensitive s where s.company_id = p_company and not exists(select 1 from public.grc_coi c where c.employee_id = s.employee_id and c.year = y)),
        'coi_conflicts', (select count(*) from public.grc_coi where company_id = p_company and year = y and has_conflict),
        'policy_exceptions', (select count(*) from public.policy_exceptions where company_id = p_company and status = 'requested'),
        'policies_review', (select count(*) from public.policies where company_id = p_company and active and review_due <= td + 30)));
end $$;

-- the caller's own counts for the bell (each part only for those who may see it)
create or replace function public.grc_bell(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today(); y int := extract(year from public.riyadh_today())::int; me uuid; r jsonb;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  me := public.my_employee(p_company);
  r := jsonb_build_object(
    'findings', (select count(*) from public.audit_findings where company_id = p_company and owner_user = (select auth.uid()) and status in ('open','in_progress')),
    'findings_late', (select count(*) from public.audit_findings where company_id = p_company and owner_user = (select auth.uid()) and status in ('open','in_progress') and due < td),
    'doc_requests', (select count(*) from public.audit_doc_requests where company_id = p_company and to_user = (select auth.uid()) and status = 'open'),
    'draft_votes', (select count(*) from public.policy_drafts d where d.company_id = p_company and d.status = 'in_review' and (select auth.uid()) = any(d.approvers)
                     and not exists(select 1 from public.policy_draft_votes v where v.draft_id = d.id and v.user_id = (select auth.uid()))),
    'minutes', jsonb_array_length(public.my_minutes(p_company)) - (select count(*) from jsonb_array_elements(public.my_minutes(p_company)) x where (x->>'signed')::boolean),
    'coi_due', case when me is not null and exists(select 1 from public.grc_sensitive where employee_id = me) and not exists(select 1 from public.grc_coi where employee_id = me and year = y) then 1 else 0 end);
  if p_company in (select public.grc_cos('cases')) then
    r := r || jsonb_build_object('wb_new', (select count(*) from public.wb_cases where company_id = p_company and status = 'new' and not ((select auth.uid()) = any(excluded))),
      'wb_late', (select count(*) from public.wb_cases where company_id = p_company and not ((select auth.uid()) = any(excluded)) and closed_on is null and (due_resolve < td or (acked_on is null and due_ack < td))),
      'wb_waiting', (select count(*) from public.wb_cases c where c.company_id = p_company and c.closed_on is null and not ((select auth.uid()) = any(c.excluded))
                      and coalesce((select m.side = 'reporter' from public.wb_messages m where m.case_id = c.id order by m.id desc limit 1), false)));
  end if;
  if p_company in (select public.grc_cos('audit')) then
    r := r || jsonb_build_object('verify', (select count(*) from public.audit_findings where company_id = p_company and status = 'verifying'),
      'extensions', (select count(*) from public.audit_findings where company_id = p_company and ext_status = 'requested'),
      'requests_answered', (select count(*) from public.audit_doc_requests where company_id = p_company and status = 'provided'));
  end if;
  if p_company in (select public.grc_cos('compliance')) then
    r := r || jsonb_build_object('dsr_due', (select count(*) from public.pdpl_requests where company_id = p_company and status in ('open','in_progress','extended') and due_on <= td + 5),
      'breach_notify', (select count(*) from public.pdpl_breaches where company_id = p_company and authority_notified_at is null and status <> 'closed'),
      'gifts', (select count(*) from public.grc_gifts where company_id = p_company and status = 'declared' and needs_approval),
      'obligations_due', (select count(*) from public.grc_obligations where company_id = p_company and active and next_due <= td + 14));
  end if;
  if p_company in (select public.pol_cos()) then
    r := r || jsonb_build_object('exceptions', (select count(*) from public.policy_exceptions where company_id = p_company and status = 'requested' and requested_by is distinct from (select auth.uid())));
  end if;
  if p_company in (select public.grc_cos('risk')) then
    r := r || jsonb_build_object('kri', (select count(*) from public.grc_kris where company_id = p_company and active and last_level = 'breach'),
      'appetite', (select count(*) from public.risk_over_appetite(p_company)),
      'vendors', (select count(*) from public.vendor_risk where company_id = p_company and next_review <= td),
      'certs', (select count(*) from public.vendor_certs where company_id = p_company and expires_on <= td + 30));
  end if;
  return r;
end $$;

-- ================= 16. rules (sets, once per query) =================
alter table public.grc_obligations enable row level security;
alter table public.grc_obligation_checks enable row level security;
alter table public.grc_reg_changes enable row level security;
alter table public.risk_assessments enable row level security;
alter table public.risk_appetite enable row level security;
alter table public.grc_controls enable row level security;
alter table public.grc_links enable row level security;
alter table public.grc_control_tests enable row level security;
alter table public.grc_kris enable row level security;
alter table public.grc_kri_values enable row level security;
alter table public.audit_universe enable row level security;
alter table public.audit_plans enable row level security;
alter table public.audit_plan_items enable row level security;
alter table public.audit_steps enable row level security;
alter table public.audit_evidence enable row level security;
alter table public.audit_samples enable row level security;
alter table public.audit_doc_requests enable row level security;
alter table public.grc_exceptions enable row level security;
alter table public.pdpl_ropa enable row level security;
alter table public.pdpl_requests enable row level security;
alter table public.pdpl_breaches enable row level security;
alter table public.bcm_processes enable row level security;
alter table public.bcm_plans enable row level security;
alter table public.bcm_contacts enable row level security;
alter table public.bcm_exercises enable row level security;
alter table public.vendor_risk enable row level security;
alter table public.vendor_assessments enable row level security;
alter table public.vendor_certs enable row level security;
alter table public.grc_gifts enable row level security;
alter table public.grc_sensitive enable row level security;
alter table public.grc_coi enable row level security;
alter table public.policy_versions enable row level security;
alter table public.policy_quiz_keys enable row level security;
alter table public.policy_drafts enable row level security;
alter table public.policy_draft_votes enable row level security;
alter table public.policy_exceptions enable row level security;
alter table public.gov_minute_acts enable row level security;
alter table public.gov_calendar enable row level security;
alter table public.gov_calendar_done enable row level security;

-- risks and audit: the existing owner/admin rules (0207) become the GRC sets
drop policy if exists risk_rw on public.risks;
drop policy if exists aue_rw on public.audit_engagements;
drop policy if exists auf_rw on public.audit_findings;
create policy risk_w on public.risks for all using (company_id in (select public.grc_cos('risk'))) with check (company_id in (select public.grc_cos('risk')));
create policy risk_r on public.risks for select using (company_id in (select public.grc_cos('read')));
create policy aue_w on public.audit_engagements for all using (company_id in (select public.grc_cos('audit'))) with check (company_id in (select public.grc_cos('audit')));
create policy aue_r on public.audit_engagements for select using (company_id in (select public.grc_cos('read')));
create policy auf_w on public.audit_findings for all using (company_id in (select public.grc_cos('audit')))
  with check (company_id in (select public.grc_cos('audit'))
    and exists(select 1 from public.audit_engagements a where a.id = engagement_id and a.company_id = audit_findings.company_id)
    and (risk_id is null or exists(select 1 from public.risks r where r.id = risk_id and r.company_id = audit_findings.company_id)));
create policy auf_r on public.audit_findings for select using (company_id in (select public.grc_cos('read')));
create policy auf_mine on public.audit_findings for select using (owner_user = (select auth.uid()));

do $$
declare t text; w text; r text;
begin
  for t, w, r in values
    ('grc_obligations','compliance','read'), ('grc_obligation_checks','compliance','read'), ('grc_reg_changes','compliance','read'),
    ('risk_appetite','risk','read'), ('grc_controls','controls','read'), ('grc_links','controls','read'), ('grc_control_tests','controls','read'),
    ('grc_kris','risk','read'), ('audit_universe','audit','read'), ('audit_plans','audit','read'), ('audit_plan_items','audit','read'),
    ('audit_steps','audit','read'), ('audit_evidence','audit','read'), ('audit_samples','audit','read'), ('audit_doc_requests','audit','read'),
    ('pdpl_ropa','compliance','read'), ('pdpl_requests','compliance','read'), ('pdpl_breaches','compliance','read'),
    ('bcm_processes','risk','read'), ('bcm_plans','risk','read'), ('bcm_contacts','risk','read'), ('bcm_exercises','risk','read'),
    ('vendor_risk','risk','read'), ('vendor_assessments','risk','read'), ('vendor_certs','risk','read')
  loop
    execute format('drop policy if exists %I on public.%I', t || '_w', t);
    execute format('drop policy if exists %I on public.%I', t || '_r', t);
    execute format('create policy %I on public.%I for all using (company_id in (select public.grc_cos(%L))) with check (company_id in (select public.grc_cos(%L)))', t || '_w', t, w, w);
    execute format('create policy %I on public.%I for select using (company_id in (select public.grc_cos(%L)))', t || '_r', t, r);
  end loop;
end $$;
-- written by functions / triggers only
create policy risk_assessments_r on public.risk_assessments for select using (company_id in (select public.grc_cos('read')));
create policy grc_kri_values_r on public.grc_kri_values for select using (company_id in (select public.grc_cos('read')));
create policy grc_exceptions_r on public.grc_exceptions for select using (company_id in (select public.grc_cos('read')));
create policy risk_appetite_gov on public.risk_appetite for select using (company_id in (select public.gov_cos()));
create policy audit_plans_gov on public.audit_plans for select using (company_id in (select public.gov_cos()));
create policy audit_plan_items_gov on public.audit_plan_items for select using (company_id in (select public.gov_cos()));
create policy audit_doc_requests_mine on public.audit_doc_requests for select using (to_user = (select auth.uid()));
-- gifts / disclosures: the employee reads his own, compliance reads and decides (by function)
create policy grc_gifts_r on public.grc_gifts for select using (company_id in (select public.grc_cos('compliance')) or employee_id in (select public.my_emp_ids()));
create policy grc_coi_r on public.grc_coi for select using (company_id in (select public.grc_cos('compliance')) or employee_id in (select public.my_emp_ids()));
create policy grc_coi_w on public.grc_coi for update using (company_id in (select public.grc_cos('compliance'))) with check (company_id in (select public.grc_cos('compliance')));
create policy grc_sensitive_r on public.grc_sensitive for select using (company_id in (select public.grc_cos('compliance')) or employee_id in (select public.my_emp_ids()));
-- policies' lifecycle
create policy pa_compliance on public.policy_ack_log for select using (company_id in (select public.grc_cos('compliance')));
create policy policy_versions_r on public.policy_versions for select using (company_id in (select public.pol_cos()) or company_id in (select public.gov_cos()));
create policy policy_quiz_keys_r on public.policy_quiz_keys for select using (company_id in (select public.pol_cos()));
create policy policy_drafts_r on public.policy_drafts for select using (company_id in (select public.pol_cos()) or (select auth.uid()) = any(approvers));
create policy policy_draft_votes_r on public.policy_draft_votes for select using (company_id in (select public.pol_cos()) or user_id = (select auth.uid()));
create policy policy_exceptions_r on public.policy_exceptions for select using (company_id in (select public.pol_cos()) or company_id in (select public.grc_cos('compliance')) or requested_by = (select auth.uid()));
-- governance extras: the board secretariat
create policy gov_minute_acts_r on public.gov_minute_acts for select using (company_id in (select public.gov_cos()));
create policy gov_calendar_w on public.gov_calendar for all using (company_id in (select public.gov_cos())) with check (company_id in (select public.gov_cos()));
create policy gov_calendar_done_w on public.gov_calendar_done for all using (company_id in (select public.gov_cos())) with check (company_id in (select public.gov_cos()));

revoke all on public.grc_obligations, public.grc_obligation_checks, public.grc_reg_changes, public.risk_assessments, public.risk_appetite, public.grc_controls,
  public.grc_links, public.grc_control_tests, public.grc_kris, public.grc_kri_values, public.audit_universe, public.audit_plans, public.audit_plan_items,
  public.audit_steps, public.audit_evidence, public.audit_samples, public.audit_doc_requests, public.grc_exceptions, public.pdpl_ropa, public.pdpl_requests,
  public.pdpl_breaches, public.bcm_processes, public.bcm_plans, public.bcm_contacts, public.bcm_exercises, public.vendor_risk, public.vendor_assessments,
  public.vendor_certs, public.grc_gifts, public.grc_sensitive, public.grc_coi, public.policy_versions, public.policy_quiz_keys, public.policy_drafts,
  public.policy_draft_votes, public.policy_exceptions, public.gov_minute_acts, public.gov_calendar, public.gov_calendar_done from anon, authenticated;
grant select, insert, update, delete on public.grc_obligations, public.grc_obligation_checks, public.grc_reg_changes, public.risk_appetite, public.grc_controls,
  public.grc_links, public.grc_control_tests, public.grc_kris, public.audit_universe, public.audit_plans, public.audit_plan_items, public.audit_steps,
  public.audit_evidence, public.audit_samples, public.audit_doc_requests, public.pdpl_ropa, public.pdpl_requests, public.pdpl_breaches, public.bcm_processes,
  public.bcm_plans, public.bcm_contacts, public.bcm_exercises, public.vendor_risk, public.vendor_assessments, public.vendor_certs, public.gov_calendar, public.gov_calendar_done to authenticated;
grant select on public.risk_assessments, public.grc_kri_values, public.grc_exceptions, public.grc_gifts, public.grc_sensitive, public.grc_coi, public.policy_versions,
  public.policy_quiz_keys, public.policy_drafts, public.policy_draft_votes, public.policy_exceptions, public.gov_minute_acts to authenticated;
grant update (review_note) on public.grc_coi to authenticated;
-- approvals of appetite and plans go through their functions only
revoke update on public.risk_appetite, public.audit_plans from authenticated;
grant update (category, max_score, statement) on public.risk_appetite to authenticated;
grant update (title, available_hours, notes) on public.audit_plans to authenticated;
-- control tests and obligation checks are evidence: added, never rewritten
revoke update on public.grc_control_tests, public.grc_obligation_checks from authenticated;

-- the change history (0101 audit_log) for the GRC registers (never for whistleblowing: no trace of a reporter)
do $$
declare t text;
begin
  foreach t in array array['grc_obligations','grc_controls','grc_control_tests','risk_appetite','audit_plans','audit_steps','pdpl_requests','pdpl_breaches',
    'vendor_risk','grc_gifts','policy_exceptions','grc_team','grc_settings'] loop
    execute format('drop trigger if exists %I on public.%I', 'audit_' || t, t);
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || t, t);
  end loop;
end $$;

-- ================= 17. grants on functions =================
revoke all on function public.grc_next(date, text), public.kri_level(numeric, text, numeric, numeric) from public, anon;
grant execute on function public.grc_next(date, text), public.kri_level(numeric, text, numeric, numeric) to authenticated;
revoke all on function public.grc_obligations_guard(), public.grc_obligation_check_apply(), public.grc_reg_changes_guard(), public.risk_history(), public.risk_appetite_guard(),
  public.grc_controls_guard(), public.grc_links_guard(), public.grc_control_test_apply(), public.grc_kris_guard(), public.audit_engagement_guard(), public.audit_finding_guard(),
  public.audit_child_guard(), public.audit_plan_guard(), public.pdpl_guard(), public.bcm_guard(), public.vendor_guard(), public.policy_ack_fill(), public.policy_snapshot(),
  public.gov_minutes_guard(), public.gov_charter_guard(), public.gov_calendar_guard() from public, anon, authenticated;
revoke all on function public.grc_team_set(uuid, uuid, text, boolean), public.grc_settings_set(uuid, jsonb), public.wb_enable(uuid, boolean, boolean),
  public.wb_inbox(uuid), public.wb_case(uuid), public.wb_answer(uuid, text), public.wb_note(uuid, text), public.wb_update(uuid, text, text, text), public.wb_assign(uuid, uuid),
  public.wb_exclude(uuid, uuid), public.wb_stats(uuid), public.risk_appetite_approve(uuid), public.risk_over_appetite(uuid), public.kri_refresh(uuid), public.kri_record(uuid, numeric),
  public.audit_plan_approve(uuid, text), public.audit_step_sign(uuid, text, text), public.audit_sample_draw(uuid, text, date, date, int, numeric, uuid), public.my_findings(uuid),
  public.finding_respond(uuid, text, text, text, boolean), public.finding_extend(uuid, date, text), public.finding_extend_decide(uuid, boolean, text), public.finding_verify(uuid, boolean, text),
  public.finding_evidence_add(uuid, text, text, text, text), public.doc_request_reply(uuid, text, text, text, text), public.finding_aging(uuid), public.ccm_scan(uuid, date),
  public.ccm_review(uuid, text, text), public.gift_declare(uuid, jsonb), public.gift_decide(uuid, text, text), public.coi_declare(uuid, boolean, text, text),
  public.grc_sensitive_set(uuid, uuid, boolean, text), public.policy_save(uuid, uuid, text, text, text, text, boolean), public.policy_ack(uuid, jsonb),
  public.policy_settings_set(uuid, uuid[], boolean, jsonb), public.policy_draft_save(uuid, uuid, uuid, text, text, text, text, text), public.policy_draft_submit(uuid, uuid[]),
  public.policy_draft_vote(uuid, boolean, text), public.policy_draft_publish(uuid), public.policy_exception_request(uuid, uuid, text, text, date, date),
  public.policy_exception_decide(uuid, boolean, text), public.policy_ack_stats(uuid), public.policy_history(uuid), public.gov_minutes_circulate(uuid),
  public.gov_minutes_act(uuid, text, text), public.gov_minutes_finalize(uuid), public.gov_minutes_state(uuid), public.gov_charter_approve(uuid), public.gov_extra_alerts(uuid),
  public.my_minutes(uuid), public.grc_dashboard(uuid), public.grc_bell(uuid) from public, anon;
grant execute on function public.grc_team_set(uuid, uuid, text, boolean), public.grc_settings_set(uuid, jsonb), public.wb_enable(uuid, boolean, boolean),
  public.wb_inbox(uuid), public.wb_case(uuid), public.wb_answer(uuid, text), public.wb_note(uuid, text), public.wb_update(uuid, text, text, text), public.wb_assign(uuid, uuid),
  public.wb_exclude(uuid, uuid), public.wb_stats(uuid), public.risk_appetite_approve(uuid), public.risk_over_appetite(uuid), public.kri_refresh(uuid), public.kri_record(uuid, numeric),
  public.audit_plan_approve(uuid, text), public.audit_step_sign(uuid, text, text), public.audit_sample_draw(uuid, text, date, date, int, numeric, uuid), public.my_findings(uuid),
  public.finding_respond(uuid, text, text, text, boolean), public.finding_extend(uuid, date, text), public.finding_extend_decide(uuid, boolean, text), public.finding_verify(uuid, boolean, text),
  public.finding_evidence_add(uuid, text, text, text, text), public.doc_request_reply(uuid, text, text, text, text), public.finding_aging(uuid), public.ccm_scan(uuid, date),
  public.ccm_review(uuid, text, text), public.gift_declare(uuid, jsonb), public.gift_decide(uuid, text, text), public.coi_declare(uuid, boolean, text, text),
  public.grc_sensitive_set(uuid, uuid, boolean, text), public.policy_save(uuid, uuid, text, text, text, text, boolean), public.policy_ack(uuid, jsonb),
  public.policy_settings_set(uuid, uuid[], boolean, jsonb), public.policy_draft_save(uuid, uuid, uuid, text, text, text, text, text), public.policy_draft_submit(uuid, uuid[]),
  public.policy_draft_vote(uuid, boolean, text), public.policy_draft_publish(uuid), public.policy_exception_request(uuid, uuid, text, text, date, date),
  public.policy_exception_decide(uuid, boolean, text), public.policy_ack_stats(uuid), public.policy_history(uuid), public.gov_minutes_circulate(uuid),
  public.gov_minutes_act(uuid, text, text), public.gov_minutes_finalize(uuid), public.gov_minutes_state(uuid), public.gov_charter_approve(uuid), public.gov_extra_alerts(uuid),
  public.my_minutes(uuid), public.grc_dashboard(uuid), public.grc_bell(uuid) to authenticated;
-- the public links: whistleblowing and the external board member's minutes
revoke all on function public.wb_channel(text), public.wb_submit(text, jsonb), public.wb_follow(text), public.wb_reply(text, text, boolean), public.gov_portal_minutes(text, uuid, text, text),
  public.gov_portal_view(text) from public;
grant execute on function public.wb_channel(text), public.wb_submit(text, jsonb), public.wb_follow(text), public.wb_reply(text, text, boolean), public.gov_portal_minutes(text, uuid, text, text),
  public.gov_portal_view(text) to anon, authenticated;

notify pgrst, 'reload schema';
