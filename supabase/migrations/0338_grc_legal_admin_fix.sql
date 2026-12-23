-- 0338 (chunk f2, «المجانية المتبقية», 23 Dec 2026): governance, risk, audit, legal and administrative services — fixes and the missing parts.
--  1. change log: the authority matrix (doa_rules) belongs to the board's area; the GRC log also lists losses, self-assessment and quality
--  2. board decisions: a decision with a recorded outcome or vote counts is never deleted (cancelled instead)
--  3. board evaluation: free-text comments come back in an order that does not follow who answered
--  4. the external member's private link: a one-time code by e-mail before voting, signing, opening documents, evaluating or disclosing
--     (company setting grc_settings.gov_otp, on by default); a verified device gets a 12-hour session key; the code goes through mail_outbox
--  5. whistleblowing: excluding another handler is approved by the owner or the independent board member, never by handlers; every
--     exclusion (self-recusal included) stays in wb_exclusions with who decided and when
--  6. whistleblowing channel: a limit per device (hashed address with a daily random salt, dates only, purged after two days) replaces
--     the company-wide 30 a day that let one sender close the channel; a high company ceiling stays against floods
--  7. audit plan: an approved plan and its items are locked; changing them opens the plan with a written reason (audit_plan_revise,
--     logged with a copy of the items) and asks for a new approval; status / approval are set by their functions only
--  8. quality: its own team (quality_team, named by the owner/admin) reaches inspections, CAPA, calibration and management reviews
--     without stock or purchasing rights; team_access tells the app
--  9. phone alerts: «send me a test alert» (push_test_me) so a person checks on a real phone that alerts arrive (hearing reminders included)
-- Nothing is deleted.

create or replace function public.f2_patch(p_fn regprocedure, p_pairs text[]) returns void language plpgsql set search_path = public as $$
declare src text := pg_get_functiondef(p_fn); i int := 1;
begin
  while i < array_length(p_pairs, 1) loop
    if position(p_pairs[i] in src) = 0 then raise exception '0338: text not found in %: %', p_fn, left(p_pairs[i], 80); end if;
    src := replace(src, p_pairs[i], p_pairs[i + 1]); i := i + 2;
  end loop;
  execute src;
end $$;
revoke all on function public.f2_patch(regprocedure, text[]) from public, anon, authenticated;

/* ================= 1. change log areas ================= */
create or replace function public.audit_area(p_entity text) returns text
language sql immutable set search_path = public as $$
  select case when p_entity in ('gov_member_links','gov_eval_answers','gov_link_otps','gov_link_sessions') or p_entity like 'wb\_%' then 'never'
              when p_entity in ('gov_team','legal_team') then null
              when p_entity like 'gov\_%' or p_entity like 'strat\_%' or p_entity in ('share_holders','share_moves','doa_rules') then 'gov'
              when p_entity like 'legal\_%' or p_entity like 'law\_firm%' then 'legal' end
$$;
select public.f2_patch('public.area_changes(uuid, text, date, date, text)', array[
  'or l.entity like ''capa%'' or l.entity like ''calib%''',
  'or l.entity like ''capa%'' or l.entity like ''calib%'' or l.entity in (''loss_events'',''qms_reviews'',''quality_costs'',''quality_team'') or l.entity like ''csa\_%'''
]);

/* ================= 2. a decided board resolution is never deleted ================= */
select public.f2_patch('public.gov_res_lock()', array[
  'if old.vote_status is not null then raise exception ''جرى على القرار تصويت: لا يُحذف''; end if;',
  'if old.vote_status is not null then raise exception ''جرى على القرار تصويت: لا يُحذف''; end if;
    if old.outcome is not null or coalesce(old.votes_for, 0) + coalesce(old.votes_against, 0) + coalesce(old.votes_abstain, 0) > 0 then
      raise exception ''سُجّلت نتيجة القرار أو أعداد أصواته: لا يُحذف، ألغه بتغيير حالته''; end if;'
]);

/* ================= 3. evaluation comments in no telling order ================= */
select public.f2_patch('public.gov_eval_results(uuid)', array['jsonb_agg(a.comment)', 'jsonb_agg(a.comment order by md5(a.comment))']);

/* ================= 4. one-time code on the external member's link ================= */
alter table public.grc_settings add column if not exists gov_otp boolean not null default true;

create table if not exists public.gov_link_otps (
  member_id uuid primary key references public.gov_members(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  code_hash text not null, expires_at timestamptz not null, tries int not null default 0,
  sent_at timestamptz not null default now(), sends int not null default 1, sends_from timestamptz not null default now());
create table if not exists public.gov_link_sessions (
  sess_hash text primary key, member_id uuid not null references public.gov_members(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade, expires_at timestamptz not null, created_at timestamptz not null default now());
create index if not exists gov_link_sessions_member on public.gov_link_sessions(member_id);
create index if not exists gov_link_otps_co on public.gov_link_otps(company_id);
create index if not exists gov_link_sessions_co on public.gov_link_sessions(company_id);
alter table public.gov_link_otps enable row level security;
alter table public.gov_link_sessions enable row level security;
revoke all on public.gov_link_otps, public.gov_link_sessions from public, anon, authenticated;   -- written and read by the link functions only
drop trigger if exists a0_ro_guard on public.gov_link_otps;
create trigger a0_ro_guard before insert or update or delete on public.gov_link_otps for each row execute function public.ro_guard();
drop trigger if exists a0_ro_guard on public.gov_link_sessions;
create trigger a0_ro_guard before insert or update or delete on public.gov_link_sessions for each row execute function public.ro_guard();

-- the outbox takes the code e-mail (the constraint keeps every kind other migrations added)
do $$ declare d text; k text[];
begin
  select pg_get_constraintdef(c.oid) into d from pg_constraint c where c.conrelid = 'public.mail_outbox'::regclass and c.conname = 'mail_outbox_kind_check';
  -- the stored form is either kind = ANY ('{a,b}'::text[]) or ARRAY['a'::text, …]
  k := coalesce(case when d ~ '\{[a-z_,]+\}' then string_to_array(substring(d from '\{([a-z_,]+)\}'), ',')
                     else array(select (regexp_matches(d, '''([a-z_]+)''', 'g'))[1]) end, '{}');
  if cardinality(k) < 5 then raise exception '0338: mail_outbox kinds not read (%)', d; end if;
  k := array(select distinct x from unnest(k || array['govotp']) x order by 1);
  alter table public.mail_outbox drop constraint if exists mail_outbox_kind_check;
  execute format('alter table public.mail_outbox add constraint mail_outbox_kind_check check (kind = any (%L::text[]))', k);
end $$;

-- the link may carry a session key after a dot: <64 hex>.<32 hex>; the member is read from the first part
select public.f2_patch('public.gov_member_by_token(text)', array[
  'if p_token is null or p_token !~ ''^[0-9a-f]{64}$'' then raise exception ''رابط غير صحيح''; end if;',
  'if p_token is null or p_token !~ ''^[0-9a-f]{64}(\.[0-9a-f]{32})?$'' then raise exception ''رابط غير صحيح''; end if;',
  'where l.token = p_token and', 'where l.token = left(p_token, 64) and'
]);

-- is the code needed for this member (company setting on, member without an account of his own)
create or replace function public.gov_otp_needed(m public.gov_members) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select s.gov_otp from public.grc_settings s where s.company_id = m.company_id), true)
$$;
revoke all on function public.gov_otp_needed(public.gov_members) from public, anon, authenticated;

-- the member behind a link for an action: the session key must be valid when the code is needed
create or replace function public.gov_member_act(p_token text) returns public.gov_members
language plpgsql stable security definer set search_path = public as $$
declare m public.gov_members := public.gov_member_by_token(p_token); s text := nullif(split_part(coalesce(p_token, ''), '.', 2), '');
begin
  if not coalesce(public.gov_otp_needed(m), true) then return m; end if;
  if s is null or not exists(select 1 from public.gov_link_sessions x where x.member_id = m.id and x.sess_hash = encode(sha256(convert_to(s, 'UTF8')), 'hex') and x.expires_at > now()) then
    raise exception 'otp: أدخل رمز التحقق المرسل إلى بريدك قبل التصويت أو التوقيع أو فتح المستندات' using errcode = '28000'; end if;
  return m;
end $$;
revoke all on function public.gov_member_act(text) from public, anon, authenticated;

select public.f2_patch('public.gov_portal_vote(text, uuid, text, text)', array['public.gov_member_by_token(p_token)', 'public.gov_member_act(p_token)']);
select public.f2_patch('public.gov_portal_minutes(text, uuid, text, text, text, text)', array['public.gov_member_by_token(p_token)', 'public.gov_member_act(p_token)']);
select public.f2_patch('public.gov_portal_eval(text, uuid, jsonb, text)', array['public.gov_member_by_token(p_token)', 'public.gov_member_act(p_token)']);
select public.f2_patch('public.gov_portal_disclose(text, boolean, text, text)', array['public.gov_member_by_token(p_token)', 'public.gov_member_act(p_token)']);
select public.f2_patch('public.gov_portal_note(text, uuid, text, boolean)', array['public.gov_member_by_token(p_token)', 'public.gov_member_act(p_token)']);
select public.f2_patch('public.gov_portal_doc_ok(text, uuid)', array['public.gov_member_by_token(p_token)', 'public.gov_member_act(p_token)']);

-- what the portal shows: code needed? verified? where it goes (masked)
create or replace function public.gov_link_otp_state(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m public.gov_members := public.gov_member_by_token(p_token); s text := nullif(split_part(coalesce(p_token, ''), '.', 2), ''); e text;
begin
  e := nullif(btrim(coalesce(m.email, '')), '');
  return jsonb_build_object('need', public.gov_otp_needed(m), 'email', e is not null,
    'hint', case when e is null then null else left(split_part(e, '@', 1), 2) || '***@' || split_part(e, '@', 2) end,
    'ok', s is not null and exists(select 1 from public.gov_link_sessions x where x.member_id = m.id and x.sess_hash = encode(sha256(convert_to(s, 'UTF8')), 'hex') and x.expires_at > now()));
end $$;

-- send a six-digit code to the member's e-mail on file (5 a member and hour; valid 30 minutes; the e-mail leaves with the notify job)
create or replace function public.gov_link_otp_send(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare m public.gov_members := public.gov_member_by_token(p_token); o public.gov_link_otps; code text; e text;
begin
  e := lower(nullif(btrim(coalesce(m.email, '')), ''));
  if e is null then raise exception 'لا يوجد بريد لهذا العضو: تضيفه أمانة المجلس ثم يُرسل الرمز'; end if;
  select * into o from public.gov_link_otps where member_id = m.id for update;
  if found and o.sends_from > now() - interval '1 hour' and o.sends >= 5 then raise exception 'أُرسلت رموز كثيرة خلال ساعة، حاول لاحقا'; end if;
  if found and o.sent_at > now() - interval '60 seconds' then raise exception 'انتظر دقيقة قبل طلب رمز جديد'; end if;
  code := lpad((('x' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 8))::bit(32)::bigint % 1000000)::text, 6, '0');
  insert into public.gov_link_otps(member_id, company_id, code_hash, expires_at)
  values (m.id, m.company_id, encode(sha256(convert_to(m.id::text || ':' || code, 'UTF8')), 'hex'), now() + interval '30 minutes')
  on conflict (member_id) do update set code_hash = excluded.code_hash, expires_at = excluded.expires_at, tries = 0, sent_at = now(),
     sends = case when gov_link_otps.sends_from > now() - interval '1 hour' then gov_link_otps.sends + 1 else 1 end,
     sends_from = case when gov_link_otps.sends_from > now() - interval '1 hour' then gov_link_otps.sends_from else now() end;
  insert into public.mail_outbox(company_id, kind, to_email, ref_id, payload)
  values (m.company_id, 'govotp', e, m.id, jsonb_build_object('code', code, 'name', m.name, 'company', (select name from public.companies where id = m.company_id),
          'body', (select name from public.gov_bodies where id = m.body_id)));
  return jsonb_build_object('hint', left(split_part(e, '@', 1), 2) || '***@' || split_part(e, '@', 2), 'minutes', 30);
end $$;

-- check the code; returns the session key (shown once, kept on the device for 12 hours)
create or replace function public.gov_link_otp_verify(p_token text, p_code text) returns text
language plpgsql security definer set search_path = public as $$
declare m public.gov_members := public.gov_member_by_token(p_token); o public.gov_link_otps; s text;
begin
  select * into o from public.gov_link_otps where member_id = m.id for update;
  if not found or o.expires_at < now() then raise exception 'انتهت صلاحية الرمز، اطلب رمزا جديدا'; end if;
  if o.tries >= 5 then raise exception 'محاولات خاطئة كثيرة، اطلب رمزا جديدا'; end if;
  if o.code_hash <> encode(sha256(convert_to(m.id::text || ':' || btrim(coalesce(p_code, '')), 'UTF8')), 'hex') then
    update public.gov_link_otps set tries = tries + 1 where member_id = m.id;
    return null;   -- a wrong code (the counter above is kept: no exception, so it is not rolled back)
  end if;
  delete from public.gov_link_otps where member_id = m.id;
  delete from public.gov_link_sessions where member_id = m.id and expires_at < now();
  s := replace(gen_random_uuid()::text, '-', '');
  insert into public.gov_link_sessions(sess_hash, member_id, company_id, expires_at) values (encode(sha256(convert_to(s, 'UTF8')), 'hex'), m.id, m.company_id, now() + interval '12 hours');
  return s;
end $$;
revoke all on function public.gov_link_otp_state(text), public.gov_link_otp_send(text), public.gov_link_otp_verify(text, text) from public;
grant execute on function public.gov_link_otp_state(text), public.gov_link_otp_send(text), public.gov_link_otp_verify(text, text) to anon, authenticated;

-- the board secretariat (or the owner) switches the code on or off for the company's links
create or replace function public.gov_otp_set(p_company uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not (p_company in (select public.gov_cos()) or coalesce(public.has_role(p_company, array['owner']), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.grc_settings(company_id, gov_otp) values (p_company, coalesce(p_on, true)) on conflict (company_id) do update set gov_otp = coalesce(p_on, true), updated_at = now();
  if not coalesce(p_on, true) then delete from public.gov_link_sessions where company_id = p_company; end if;
end $$;
revoke all on function public.gov_otp_set(uuid, boolean) from public, anon;

/* ================= 5. excluding a whistleblowing handler ================= */
alter table public.wb_exclusions add column if not exists decided_by uuid;
alter table public.wb_exclusions add column if not exists decided_at timestamptz;
alter table public.wb_exclusions add column if not exists asked_at timestamptz not null default now();
alter table public.wb_exclusions drop constraint if exists wb_exclusions_status_check;
alter table public.wb_exclusions add constraint wb_exclusions_status_check check (status in ('pending','approved','rejected','self'));

create or replace function public.wb_exclude(p_id uuid, p_user uuid default null, p_reason text default null) returns text
language plpgsql security definer set search_path = public as $$
declare c public.wb_cases := public.wb_guard(p_id); me uuid := (select auth.uid()); ex uuid[];
begin
  if c.route = 'independent' then raise exception 'البلاغ عند العضو المستقل مباشرة'; end if;
  ex := array(select distinct x from unnest(c.excluded || coalesce(p_user, me)) x);
  if not exists(select 1 from public.grc_team t where t.company_id = c.company_id and t.area = 'cases' and not (t.user_id = any(ex))) then raise exception 'لا يبقى من يعالج البلاغ: أضف معالجا آخر أولا'; end if;
  if coalesce(p_user, me) = me then   -- stepping aside: at once, and kept in the log
    update public.wb_cases set excluded = ex, handler_user = nullif(handler_user, me), handler_name = case when handler_user = me then null else handler_name end where id = c.id;
    insert into public.wb_exclusions(company_id, case_id, user_id, user_name, asked_by, asked_by_name, reason, status, decided_by, decided_at)
    values (c.company_id, c.id, me, public.signer_name(c.company_id), me, public.signer_name(c.company_id), coalesce(nullif(btrim(coalesce(p_reason, '')), ''), 'تنحٍّ'), 'self', me, now());
    return 'done';
  end if;
  if not exists(select 1 from public.grc_team where company_id = c.company_id and area = 'cases' and user_id = p_user) then raise exception 'المعالج ليس من فريق البلاغات'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'اكتب سبب الاستبعاد'; end if;
  insert into public.wb_exclusions(company_id, case_id, user_id, user_name, asked_by, asked_by_name, reason)
  select c.company_id, c.id, p_user, (select name from public.member_names(c.company_id) where user_id = p_user), me, public.signer_name(c.company_id), btrim(p_reason)
   where not exists(select 1 from public.wb_exclusions where case_id = c.id and user_id = p_user and status = 'pending');
  return 'pending';
end $$;

-- who decides: the owner or the independent board member — never a handler (they may be the ones concerned)
create or replace function public.wb_exclusion_judge(p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(p_company, array['owner']), false) or p_company in (select public.wb_indep_cos())
$$;
revoke all on function public.wb_exclusion_judge(uuid) from public, anon, authenticated;

create or replace function public.wb_exclude_decide(p_id uuid, p_ok boolean) returns void
language plpgsql security definer set search_path = public as $$
declare x public.wb_exclusions; c public.wb_cases; me uuid := (select auth.uid());
begin
  select * into x from public.wb_exclusions where id = p_id for update;
  if not found or x.status <> 'pending' then raise exception 'غير موجود'; end if;
  if not public.wb_exclusion_judge(x.company_id) then raise exception 'يوافق على الاستبعاد المالك أو العضو المستقل في المجلس' using errcode = '42501'; end if;
  if me in (x.asked_by, x.user_id) then raise exception 'لا يقرر من طلب الاستبعاد ولا المطلوب استبعاده' using errcode = '42501'; end if;
  select * into c from public.wb_cases where id = x.case_id;
  if p_ok and not exists(select 1 from public.grc_team t where t.company_id = c.company_id and t.area = 'cases' and not (t.user_id = any(c.excluded || x.user_id))) then
    raise exception 'لا يبقى من يعالج البلاغ: أضف معالجا آخر أولا'; end if;
  update public.wb_exclusions set status = case when p_ok then 'approved' else 'rejected' end, decided_by_name = public.signer_name(x.company_id), decided_by = me, decided_at = now() where id = x.id;
  if p_ok then update public.wb_cases set excluded = array(select distinct z from unnest(c.excluded || x.user_id) z), handler_user = nullif(handler_user, x.user_id),
     handler_name = case when handler_user = x.user_id then null else handler_name end where id = c.id; end if;
end $$;

-- the decider's list: the case number, who, why, when — never the report itself
create or replace function public.wb_exclusions_list(p_company uuid, p_all boolean default false) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.wb_exclusion_judge(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'case_no', c.no, 'name', x.user_name, 'by', x.asked_by_name, 'reason', x.reason, 'status', x.status,
      'asked_at', x.asked_at, 'decided_by', x.decided_by_name, 'decided_at', x.decided_at, 'mine', (select auth.uid()) in (x.asked_by, x.user_id)) order by x.asked_at desc)
    from public.wb_exclusions x join public.wb_cases c on c.id = x.case_id
   where x.company_id = p_company and (p_all or x.status = 'pending')), '[]');
end $$;
revoke all on function public.wb_exclusions_list(uuid, boolean) from public, anon;

-- the exclusion log is never changed by hand
create or replace function public.wb_exclusions_keep() returns trigger language plpgsql set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    if public.purging() or not exists(select 1 from public.companies where id = old.company_id) then return old; end if;
    raise exception 'سجل الاستبعاد لا يُحذف'; end if;
  if old.status <> 'pending' and to_jsonb(new) is distinct from to_jsonb(old) then raise exception 'قُرر الاستبعاد: لا يُعدّل'; end if;
  return new;
end $$;
drop trigger if exists wb_exclusions_keep on public.wb_exclusions;
create trigger wb_exclusions_keep before update or delete on public.wb_exclusions for each row execute function public.wb_exclusions_keep();

/* ================= 6. the whistleblowing channel: a limit per device, not a switch for the whole company ================= */
create table if not exists public.wb_submit_hits (k text not null, on_date date not null default public.riyadh_today());
create index if not exists wb_submit_hits_k on public.wb_submit_hits(k, on_date);
create table if not exists public.wb_submit_salt (on_date date primary key, salt text not null);
alter table public.wb_submit_hits enable row level security;
alter table public.wb_submit_salt enable row level security;
revoke all on public.wb_submit_hits, public.wb_submit_salt from public, anon, authenticated;

-- 5 reports a device (hashed address + today's random salt) and day; the company ceiling (200 a day) only stops a flood
create or replace function public.wb_submit_gate(p_company uuid) returns void
language plpgsql security definer set search_path = public as $$
declare ip text := public.req_ip(); d date := public.riyadh_today(); s text; v_k text;
begin
  delete from public.wb_submit_hits where on_date < d - 1;
  delete from public.wb_submit_salt where on_date < d - 1;
  if (select count(*) from public.wb_cases where company_id = p_company and created_on = d) >= 200 then
    raise exception 'استقبال البلاغات متوقف مؤقتا لكثرتها اليوم، حاول غدا'; end if;
  if ip is null then return; end if;   -- no web request (Waad's own jobs, tests)
  insert into public.wb_submit_salt(on_date, salt) values (d, replace(gen_random_uuid()::text, '-', '')) on conflict (on_date) do nothing;
  select salt into s from public.wb_submit_salt where on_date = d;
  v_k := encode(sha256(convert_to(p_company::text || '|' || ip || '|' || s, 'UTF8')), 'hex');
  if (select count(*) from public.wb_submit_hits h where h.k = v_k and h.on_date = d) >= 5 then
    raise exception 'أرسلت بلاغات كثيرة اليوم من هذا الجهاز، حاول غدا. لمتابعة بلاغ سابق استخدم رمزه السري'; end if;
  insert into public.wb_submit_hits(k, on_date) values (v_k, d);
end $$;
revoke all on function public.wb_submit_gate(uuid) from public, anon, authenticated;
select public.f2_patch('public.wb_submit(text, jsonb)', array[
  'if (select count(*) from public.wb_cases where company_id = s.company_id and created_on = public.riyadh_today()) >= 30 then
    raise exception ''استقبال البلاغات متوقف مؤقتا لكثرتها اليوم، حاول غدا''; end if;',
  'perform public.wb_submit_gate(s.company_id);'
]);

/* ================= 7. the approved audit plan is locked ================= */
alter table public.audit_plans add column if not exists revisions jsonb not null default '[]';

create or replace function public.audit_plan_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare g text := coalesce(current_setting('waad.audit_plan', true), '');
begin
  if tg_op = 'INSERT' then
    new.status := 'draft'; new.approved_by_name := null; new.approved_on := null; new.resolution_id := null; new.revisions := '[]';
    return new;
  end if;
  if tg_op = 'DELETE' then
    if public.purging() or not exists(select 1 from public.companies where id = old.company_id) then return old; end if;
    if old.status = 'approved' or old.approved_on is not null or jsonb_array_length(old.revisions) > 0 then raise exception 'اعتُمدت الخطة: لا تُحذف'; end if;
    return old;
  end if;
  if g = '' and ((new.status, new.approved_by_name, new.approved_on, new.resolution_id, new.approved_body, new.revisions) is distinct from
                 (old.status, old.approved_by_name, old.approved_on, old.resolution_id, old.approved_body, old.revisions)) then
    raise exception 'حالة الخطة واعتمادها تتغير من أزرارها فقط' using errcode = '42501'; end if;
  if g = '' and old.status = 'approved' and (new.year, new.title, new.available_hours, new.notes) is distinct from (old.year, old.title, old.available_hours, old.notes) then
    raise exception 'اعتُمدت الخطة: افتحها للتعديل بسبب مكتوب ثم تُعتمد من جديد' using errcode = '42501'; end if;
  return new;
end $$;
drop trigger if exists audit_plan_guard on public.audit_plans;
create trigger audit_plan_guard before insert or update or delete on public.audit_plans for each row execute function public.audit_plan_guard();

create or replace function public.audit_plan_item_lock() returns trigger
language plpgsql security definer set search_path = public as $$
declare p uuid := case when tg_op = 'DELETE' then old.plan_id else new.plan_id end; st text;
begin
  if tg_op = 'DELETE' and (public.purging() or not exists(select 1 from public.companies where id = old.company_id)) then return old; end if;
  select status into st from public.audit_plans where id = p;
  if st = 'approved' or (tg_op = 'UPDATE' and old.plan_id <> new.plan_id and (select status from public.audit_plans where id = old.plan_id) = 'approved') then
    raise exception 'اعتُمدت الخطة: افتحها للتعديل بسبب مكتوب ثم تُعتمد من جديد' using errcode = '42501'; end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
drop trigger if exists audit_plan_item_lock on public.audit_plan_items;
create trigger audit_plan_item_lock before insert or update or delete on public.audit_plan_items for each row execute function public.audit_plan_item_lock();

select public.f2_patch('public.audit_plan_approve(uuid, text, uuid)', array[
  'update public.audit_plans set status = ''approved''', 'perform set_config(''waad.audit_plan'', ''approve'', true);
  update public.audit_plans set status = ''approved'''
]);
select public.f2_patch('public.audit_plan_touch()', array[
  'update public.audit_plans a set status', 'perform set_config(''waad.audit_plan'', ''touch'', true);
  update public.audit_plans a set status'
]);

-- open an approved plan for changes: the audit team or the owner, with a reason; the items as approved are kept in the log
create or replace function public.audit_plan_revise(p_plan uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare p public.audit_plans;
begin
  select * into p from public.audit_plans where id = p_plan for update;
  if not found or not (p.company_id in (select public.grc_cos('audit')) or coalesce(public.has_role(p.company_id, array['owner']), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p.status <> 'approved' then raise exception 'الخطة غير معتمدة: تُعدّل مباشرة'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 10 then raise exception 'اكتب سبب تعديل الخطة المعتمدة'; end if;
  perform set_config('waad.audit_plan', 'revise', true);
  update public.audit_plans set status = 'draft', revisions = revisions || jsonb_build_array(jsonb_build_object('at', now(), 'by', public.signer_name(p.company_id), 'reason', btrim(p_reason),
      'approved_by', p.approved_by_name, 'approved_on', p.approved_on, 'resolution_id', p.resolution_id,
      'items', coalesce((select jsonb_agg(jsonb_build_object('title', i.title, 'quarter', i.quarter, 'hours', i.planned_hours, 'auditor', i.auditor_name) order by i.quarter nulls last, i.title)
                         from public.audit_plan_items i where i.plan_id = p.id), '[]'))),
      approved_by_name = null, approved_on = null, resolution_id = null where id = p.id;
  perform set_config('waad.audit_plan', '', true);
end $$;
revoke all on function public.audit_plan_revise(uuid, text) from public, anon;

/* ================= 8. the quality team ================= */
create table if not exists public.quality_team (
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null, added_by_name text, created_at timestamptz not null default now(),
  primary key (company_id, user_id));
alter table public.quality_team enable row level security;
revoke all on public.quality_team from public, anon, authenticated;
grant select on public.quality_team to authenticated;
drop policy if exists quality_team_read on public.quality_team;
create policy quality_team_read on public.quality_team for select to authenticated
  using (company_id in (select public.role_cos(array['owner','admin'])) or user_id = (select auth.uid()));

create or replace function public.quality_team_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select t.company_id from public.quality_team t join public.members m on m.company_id = t.company_id and m.user_id = t.user_id
   where t.user_id = (select auth.uid()) and public.is_member(t.company_id) and public.aal_ok()
$$;
revoke all on function public.quality_team_cos() from public, anon;
grant execute on function public.quality_team_cos() to authenticated;

create or replace function public.quality_cos() returns setof uuid
language sql stable security definer set search_path = public as $$
  select x from public.perm_cos('stock') x union select x from public.grc_cos('audit') x union select x from public.role_cos(array['owner','admin']) x
  union select x from public.quality_team_cos() x
$$;

create or replace function public.quality_team_set(p_company uuid, p_user uuid, p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'يعيّن فريق الجودة المالك أو مدير النظام' using errcode = '42501'; end if;
  if not exists(select 1 from public.members where company_id = p_company and user_id = p_user) then raise exception 'المستخدم ليس في منشأتك'; end if;
  if coalesce(p_on, false) then
    insert into public.quality_team(company_id, user_id, added_by_name) values (p_company, p_user, public.signer_name(p_company)) on conflict do nothing;
  else delete from public.quality_team where company_id = p_company and user_id = p_user; end if;
end $$;
revoke all on function public.quality_team_set(uuid, uuid, boolean) from public, anon;

create or replace function public.quality_team_list(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('team', coalesce((select jsonb_agg(t.user_id) from public.quality_team t where t.company_id = p_company), '[]'),
    'people', coalesce((select jsonb_agg(jsonb_build_object('user_id', n.user_id, 'name', n.name) order by n.name) from public.member_names(p_company) n), '[]'));
end $$;
revoke all on function public.quality_team_list(uuid) from public, anon;

do $$ declare r record; begin
  for r in select * from (values ('quality_team')) v(t) loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', r.t);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', r.t);
    execute format('drop trigger if exists %I on public.%I', 'audit_' || r.t, r.t);
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_trigger()', 'audit_' || r.t, r.t);
  end loop;
end $$;

-- inspections and their templates: the quality team reads and records them
drop policy if exists qct_quality on public.qc_templates;
create policy qct_quality on public.qc_templates for select to authenticated using (company_id in (select public.quality_team_cos()));
drop policy if exists qci_quality on public.qc_inspections;
create policy qci_quality on public.qc_inspections for select to authenticated using (company_id in (select public.quality_team_cos()));
select public.f2_patch('public.qc_save(uuid, jsonb)', array['if not (public.fin_can(p_company, ''stock'') or public.fin_can(p_company, ''purch''))',
  'if not (coalesce(public.fin_can(p_company, ''stock''), false) or coalesce(public.fin_can(p_company, ''purch''), false) or p_company in (select public.quality_team_cos()))']);
select public.f2_patch('public.qc_template_save(uuid, uuid, text, jsonb, boolean)', array['if not (public.fin_can(p_company, ''stock'') or public.fin_can(p_company, ''purch''))',
  'if not (coalesce(public.fin_can(p_company, ''stock''), false) or coalesce(public.fin_can(p_company, ''purch''), false) or p_company in (select public.quality_team_cos()))']);
select public.f2_patch('public.qc_supplier_stats(uuid, date, date)', array['if not (public.fin_can(p_company, ''stock'') or public.fin_can(p_company, ''purch''))',
  'if not (coalesce(public.fin_can(p_company, ''stock''), false) or coalesce(public.fin_can(p_company, ''purch''), false) or p_company in (select public.quality_team_cos()))']);

-- the app reads its teams in one call: the quality team and pending handler exclusions for the decider
create or replace function public.team_access(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('gov_w', p_company in (select public.gov_cos()), 'gov_r', p_company in (select public.gov_read_cos()),
    'legal_w', p_company in (select public.legal_cos()), 'legal_r', p_company in (select public.legal_read_cos()), 'direct', p_company in (select public.wb_indep_cos()),
    'cases_named', exists(select 1 from public.grc_team t join public.members m on m.company_id = t.company_id and m.user_id = t.user_id where t.company_id = p_company and t.area = 'cases'),
    'quality', p_company in (select public.quality_team_cos()),
    'wbx', case when public.wb_exclusion_judge(p_company) then (select count(*) from public.wb_exclusions x where x.company_id = p_company and x.status = 'pending'
                  and (select auth.uid()) not in (x.asked_by, x.user_id)) else 0 end);
end $$;

/* ================= 9. a test phone alert ================= */
create table if not exists public.push_tests (id uuid primary key default gen_random_uuid(), user_id uuid not null, at timestamptz not null default now());
create index if not exists push_tests_user on public.push_tests(user_id, at);
alter table public.push_tests enable row level security;
revoke all on public.push_tests from public, anon, authenticated;

create or replace function public.push_test_me() returns jsonb
language plpgsql security definer set search_path = public as $$
declare me uuid := (select auth.uid());
begin
  if me is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if (select count(*) from public.push_tests where user_id = me and at > now() - interval '1 hour') >= 3 then raise exception 'ثلاثة تنبيهات تجريبية في الساعة على الأكثر'; end if;
  delete from public.push_tests where at < now() - interval '2 days';
  insert into public.push_tests(user_id) values (me);
  return jsonb_build_object('devices', (select count(*) from public.push_subscriptions where user_id = me) + coalesce((select count(*) from public.push_devices where user_id = me), 0));
end $$;
revoke all on function public.push_test_me() from public, anon;

-- read by the notify job with the other *_push_due lists
create or replace function public.f2_push_due() returns table(user_id uuid, key text, title text, body text, url text)
language sql stable security definer set search_path = public as $$
  select t.user_id, 'ptest:' || t.id, 'تنبيه تجريبي من وعد', 'وصل التنبيه إلى هذا الجهاز. تصلك بالطريقة نفسها تذكيرات الجلسات والاعتمادات.', '#/profile'
    from public.push_tests t where t.at > now() - interval '1 day' and not exists(select 1 from public.push_sent p where p.user_id = t.user_id and p.key = 'ptest:' || t.id)
$$;
revoke all on function public.f2_push_due() from public, anon, authenticated;
grant execute on function public.f2_push_due() to service_role;

revoke all on function public.wb_exclusions_keep(), public.audit_plan_item_lock(), public.audit_plan_guard() from public, anon, authenticated;   -- trigger functions

drop function public.f2_patch(regprocedure, text[]);
