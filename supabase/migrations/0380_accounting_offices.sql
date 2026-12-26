-- 0380: accounting and audit offices (owner's decision 2026-12-26: «نعم، ابنها»). Modelled on the partner law firms (0239 to 0243, 0273) and
-- on the external auditor (0208, 0286); it uses their pieces instead of a second copy:
--   * the directory, the sign-in code, the accounts, the set-up link, the application and its checks are the law firms' own tables with
--     a kind ('law' | 'acct'); an accounting office's code starts with A. Every function of the legal side asks for kind 'law'.
--   * the reports an auditor reads come from one body (audit_rows) behind two doors: auditor_read (by e-mail, 0208) and acct_read.
--   * entries an office proposes are audit_adjustments, posted or refused by the company with audit_adj_decide.
-- Two jobs, apart: 'books' (keeps the books) and 'audit' (audits, read-only). One office never does both for the same company and the same
-- financial year: Companies Law art. 20/3 (laws.boe.gov.sa, a8376aea-1bc3-49d4-9027-aed900b555af). Waad's rule is simple and strict on purpose.
-- The office gets NO membership in the company: members read the directory, chats, announcements and many company tables, and every one of the
-- system's functions trusts them. So an office only reads through acct_read and only proposes; the company approves (no posting in this version).
-- One rule opens a company's books, my_acct_eng_ids(), asked on every call: the person active with his own password, the office active and
-- approved for that job, the engagement accepted by both sides and not past its end, the client given to him (or he is the manager), the
-- company's subscription open, the finance section on, his second factor, and the company's own demand for one.
-- Pay leaves only as totals of whole months per account, whatever dates are asked (a month with one payment still shows that payment, and the
-- consent says so); a text in which an employee's name, an identity number or an IBAN is recognised is hidden (acct_clean). A text filter is
-- never complete: no text of Waad promises that no name can appear.

create or replace function public.zz_p380(p_fn text, p_old text, p_new text) returns void language plpgsql set search_path = public as $$
declare f record; d text; n int := 0;
begin
  for f in select p.oid from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.proname = p_fn loop
    d := pg_get_functiondef(f.oid);
    if position(p_old in p_new) > 0 and position(p_new in d) > 0 then n := n + 1;   -- already done
    elsif position(p_old in d) > 0 then execute replace(d, p_old, p_new); n := n + 1;
    elsif position(p_new in d) > 0 then n := n + 1; end if;
  end loop;
  if n = 0 then raise exception '0380: % has no %', p_fn, left(p_old, 90); end if;
end $$;

/* ================= 1. the directory: one list of offices, two kinds ================= */
alter table public.law_firms add column if not exists kind text not null default 'law';
alter table public.law_firms add column if not exists offers text[] not null default '{}';
alter table public.law_firms add column if not exists license_scope text;
alter table public.law_firm_applications add column if not exists kind text not null default 'law';
alter table public.law_firm_applications add column if not exists offers text[] not null default '{}';
alter table public.law_firm_applications add column if not exists license_scope text;
do $$ declare t text;
begin
  alter table public.law_firms drop constraint if exists law_firms_code_check;
  alter table public.law_firms add constraint law_firms_code_check check (code ~ (case kind when 'acct' then '^A' else '^L' end || '[A-Z0-9]{6}$'));
  foreach t in array array['law_firms', 'law_firm_applications'] loop
    execute format('alter table public.%I drop constraint if exists %I', t, t || '_kind_check');
    execute format('alter table public.%I add constraint %I check (kind in (''law'', ''acct''))', t, t || '_kind_check');
    execute format('alter table public.%I drop constraint if exists %I', t, t || '_offers_check');
    execute format('alter table public.%I add constraint %I check (offers <@ array[''books'', ''audit''] and (kind <> ''acct'' or cardinality(offers) > 0) and length(license_scope) <= 400)', t, t || '_offers_check');
  end loop;
  alter table public.law_firm_applications drop constraint if exists law_firm_applications_applicant_role_check;
  alter table public.law_firm_applications add constraint law_firm_applications_applicant_role_check check (applicant_role in ('owner', 'partner', 'manager', 'lawyer', 'accountant'));
end $$;

-- the legal side sees law firms only; what is about the account itself (team, password, profile) serves both kinds
create or replace function public.my_office_user() returns public.law_firm_users
language sql stable security definer set search_path = public as $$
  select u.* from public.law_firm_users u join public.law_firms f on f.id = u.firm_id where u.user_id = (select auth.uid()) and u.active and f.active and public.aal_ok()
$$;
create or replace function public.my_acct_user() returns public.law_firm_users
language sql stable security definer set search_path = public as $$
  select u.* from public.law_firm_users u join public.law_firms f on f.id = u.firm_id
   where u.user_id = (select auth.uid()) and u.active and not u.must_change_password and f.active and f.kind = 'acct' and public.aal_ok()
$$;
revoke all on function public.my_office_user(), public.my_acct_user() from public, anon, authenticated;
select public.zz_p380('my_firm_user', 'and u.active and f.active and public.aal_ok()', 'and u.active and f.active and f.kind = ''law'' and public.aal_ok()');
alter table public.law_firm_requests add column if not exists held_at timestamptz;   -- the firm sees nothing of it until the company agrees again
select public.zz_p380('my_firm_request_ids', 'and u.active and f.active and (', 'and u.active and f.active and f.kind = ''law'' and r.held_at is null and (');
select public.zz_p380('law_firm_inbox', 'where r.firm_id = me.firm_id and (', 'where r.firm_id = me.firm_id and r.held_at is null and (');
select public.zz_p380(f, 'or r.firm_id <> me.firm_id or (', 'or r.firm_id <> me.firm_id or r.held_at is not null or (') from unnest(array['law_firm_request_open', 'law_firm_reply']) f;
select public.zz_p380('law_portal_view', 'if not found or length(coalesce(p_token, '''')) <> 64 then', 'if not found or r.held_at is not null or length(coalesce(p_token, '''')) <> 64 then');
select public.zz_p380('law_portal_reply', 'if not found then raise', 'if not found or r.held_at is not null then raise');
select public.zz_p380('law_request_message', 'if r.status in (''closed'',''declined'') then', 'if r.held_at is not null then raise exception ''توقف اطلاع المكتب، وافق من جديد قبل المراسلة''; end if;
  if r.status in (''closed'',''declined'') then');
select public.zz_p380('law_chat', 'jsonb_build_object(''side'', s,', 'jsonb_build_object(''held'', r.held_at is not null, ''side'', s,');
-- the company agrees again. The private link sent before is dead for good: a new one goes to the firm's address of today
create or replace function public.law_request_resume(p_request uuid, p_consent boolean) returns void language plpgsql security definer set search_path = public as $$
declare r public.law_firm_requests; f public.law_firms; tk text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');   -- 64 characters; nothing of pgcrypto, which is not on this path on the live database
begin
  select * into r from public.law_firm_requests where id = p_request for update;
  if not found or not coalesce(r.company_id in (select public.legal_cos()), false) or r.id in (select public.legal_hidden_ids()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not coalesce(p_consent, false) then raise exception 'وافق على مشاركة بيانات الطلب مع المكتب أولا'; end if;
  if r.held_at is null then return; end if;
  select * into f from public.law_firms where id = r.firm_id;
  update public.law_firm_requests set held_at = null, consent_at = now() where id = r.id;
  update public.law_firm_links set token = tk where request_id = r.id;
  delete from public.mail_outbox where ref_id = r.id and kind = 'lawfirm' and status = 'queued';
  if f.active and r.status in ('sent', 'accepted') then
    insert into public.mail_outbox(company_id, kind, to_email, ref_id, payload) values (r.company_id, 'lawfirm', f.email, r.id,
      jsonb_build_object('token', tk, 'firm', f.name, 'company', (select name from public.companies where id = r.company_id), 'subject', r.subject, 'new', true)); end if;
end $$;
-- what waits because of a hold, for the firm: only to who knew it before the hold, and only what he saw then. Somebody who came later learns
-- nothing here, not even a number
create or replace function public.law_firm_held() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me public.law_firm_users := public.my_firm_user();
begin
  if me.user_id is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('company', c.name, 'subject', r.subject) order by r.created_at desc) from public.law_firm_requests r join public.companies c on c.id = r.company_id
    where r.firm_id = me.firm_id and r.held_at is not null and me.created_at < r.held_at and r.status in ('sent', 'accepted') and (me.role = 'manager' or r.assigned_to is null or r.assigned_to = me.user_id)), '[]');
end $$;
-- the office's address changed: requests and set-up links go there, so another address is another reader. What was agreed before waits for the companies
create or replace function public.law_firm_moved() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if lower(btrim(new.email)) is distinct from lower(btrim(old.email)) then perform public.office_hold(new.id); end if;
  return new;
end $$;
drop trigger if exists law_firm_moved on public.law_firms;
create trigger law_firm_moved after update of email on public.law_firms for each row execute function public.law_firm_moved();
-- the read-only guard runs before this one knows the company (the firm's browser sends no true id): asked again with the real one
select public.zz_p380('law_firm_files_guard', 'new.company_id := r.company_id;', 'if not public.ro_server() then perform public.ro_check(r.company_id); end if;
  new.company_id := r.company_id;');
select public.zz_p380('law_firms_list', 'where f.active and exists(', 'where f.active and f.kind = ''law'' and exists(');
select public.zz_p380('law_request_open', 'where id = p_firm and active;', 'where id = p_firm and active and kind = ''law'';');
select public.zz_p380(f, 'public.my_firm_user()', 'public.my_office_user()') from unnest(array['law_firm_me', 'law_firm_team', 'law_firm_user_prepare', 'law_firm_user_set', 'law_firm_profile_set']) f;
select public.zz_p380('law_firm_me', 'jsonb_build_object(''firm_id'', f.id,', 'jsonb_build_object(''relinked'', (select count(*) > 1 from public.law_firm_invites i where i.firm_id = f.id and i.used_at is not null), ''kind'', f.kind, ''offers'', f.offers, ''license_scope'', f.license_scope, ''firm_id'', f.id,');

-- the set-up link of an accounting office is kept as its hash only (it opens other companies' books): once, 14 days, as for law firms
select public.zz_p380('law_firm_setup_view', 'jsonb_build_object(''firm'', f.name,', 'jsonb_build_object(''kind'', f.kind, ''firm'', f.name,');
select public.zz_p380('law_firm_setup_view', 'where i.token = p_token and', 'where i.token = case f.kind when ''acct'' then encode(sha256(convert_to(p_token, ''UTF8'')), ''hex'') else p_token end and');
select public.zz_p380('law_firm_setup_prepare', 'select * into i from public.law_firm_invites where token = p_token and used_at is null and expires_at > now();',
  'select i0.* into i from public.law_firm_invites i0 join public.law_firms f0 on f0.id = i0.firm_id where i0.token = case f0.kind when ''acct'' then encode(sha256(convert_to(p_token, ''UTF8'')), ''hex'') else p_token end and i0.used_at is null and i0.expires_at > now();');
select public.zz_p380('law_firm_setup_prepare', '''manager'', false, p_token)', '''manager'', false, i.token)');
select public.zz_p380('platform_law_firm_invite', 'values (t, f.id);', 'values (case f.kind when ''acct'' then encode(sha256(convert_to(t, ''UTF8'')), ''hex'') else t end, f.id);');
select public.zz_p380('platform_law_firm_invite', 'jsonb_build_object(''token'', t,', 'jsonb_build_object(''kind'', f.kind, ''token'', t,');

/* ---------- the website: one application, two kinds (the server function that checks for robots stays as it is) ---------- */
select public.zz_p380('law_firm_apply_do', 'tok text; aid uuid;', 'tok text; aid uuid; kd text := case p->>''kind'' when ''acct'' then ''acct'' else ''law'' end; ofr text[] := ''{}'';');
select public.zz_p380('law_firm_apply_do', 'if btrim(coalesce(p->>''applicant_license'', '''')) !~', 'if kd = ''law'' and btrim(coalesce(p->>''applicant_license'', '''')) !~');
select public.zz_p380('law_firm_apply_do', 'not in (''owner'',''partner'',''manager'',''lawyer'')', 'not in (''owner'',''partner'',''manager'',case kd when ''acct'' then ''accountant'' else ''lawyer'' end)');
select public.zz_p380('law_firm_apply_do', 'if coalesce((p->>''lawyers_count'')::int, 0) < 1 then', $p$if kd = 'acct' then
    ofr := array(select distinct x from jsonb_array_elements_text(case jsonb_typeof(p->'offers') when 'array' then p->'offers' else '[]'::jsonb end) x where x in ('books', 'audit') order by 1);
    if cardinality(ofr) = 0 then raise exception 'اختر ما يقدمه المكتب: مسك الدفاتر أو مراجعة الحسابات أو كلاهما'; end if;
    if length(btrim(coalesce(p->>'license_scope', ''))) not between 3 and 400 then raise exception 'اكتب ما يشمله الترخيص كما هو مكتوب فيه'; end if;
  end if;
  if kd = 'law' and coalesce((p->>'lawyers_count')::int, 0) < 1 then$p$);
select public.zz_p380('law_firm_apply_do', 'if coalesce(array_length(arr, 1), 0) = 0 then', 'if kd = ''law'' and coalesce(array_length(arr, 1), 0) = 0 then');
select public.zz_p380('law_firm_apply_do', 'status, confirm_hash, confirm_until)', 'status, confirm_hash, confirm_until, kind, offers, license_scope)');
select public.zz_p380('law_firm_apply_do', '''hex''), now() + interval ''24 hours'')', '''hex''), now() + interval ''24 hours'', kd, ofr, case kd when ''acct'' then btrim(p->>''license_scope'') end)');
select public.zz_p380('law_firm_apply_do', '(p->>''lawyers_count'')::int,
    langs', 'nullif(p->>''lawyers_count'', '''')::int,
    langs');
select public.zz_p380('law_firm_apply_do', 'jsonb_build_object(''token'', tok,', 'jsonb_build_object(''kind'', kd, ''token'', tok,');

/* ---------- the Waad team: checks by hand, approves, sees counts ---------- */
create or replace function public.law_app_checks_needed(a public.law_firm_applications) returns text[] language sql immutable set search_path = public as $$
  select case a.kind when 'acct' then array['firm_license', 'scope', 'call'] else array['applicant_license','firm_license','call'] end
      || case when a.firm_type = 'professional_company' then array['cr'] else '{}'::text[] end
$$;
revoke all on function public.law_app_checks_needed(public.law_firm_applications) from public, anon, authenticated;
select public.zz_p380('platform_law_app_check', '(''applicant_license'',''firm_license'',''cr'',''call'')', '(''applicant_license'',''firm_license'',''cr'',''call'',''scope'')');
select public.zz_p380('platform_law_firm_save', 'isnew boolean := v is null;', 'isnew boolean := v is null; kd text; ofr text[]; a0 public.law_firm_applications;');
select public.zz_p380('platform_law_firm_save', 'perform public.platform_need(''subs'');', $p$perform public.platform_need('subs');
  if nullif(p->>'application_id', '') is not null then
    select * into a0 from public.law_firm_applications where id = (p->>'application_id')::uuid and status = 'new';
    if not found then raise exception 'الطلب غير موجود أو تمت معالجته'; end if;
  end if;
  kd := coalesce((select f.kind from public.law_firms f where f.id = v), a0.kind, case p->>'kind' when 'acct' then 'acct' else 'law' end);
  if a0.id is not null and a0.kind <> kd then raise exception 'نوع الطلب لا يطابق نوع المكتب'; end if;
  ofr := case when kd = 'acct' then coalesce(array(select distinct x from jsonb_array_elements_text(case jsonb_typeof(p->'offers') when 'array' then p->'offers' else '[]'::jsonb end) x where x in ('books', 'audit') order by 1), '{}') else '{}' end;
  if kd = 'acct' and cardinality(ofr) = 0 then raise exception 'اختر ما يقدمه المكتب: مسك الدفاتر أو مراجعة الحسابات أو كلاهما'; end if;$p$);
select public.zz_p380('platform_law_firm_save', 'about, email, phone, website, active)', 'about, email, phone, website, active, kind, offers, license_scope, code)');
select public.zz_p380('platform_law_firm_save', 'coalesce((p->>''active'')::boolean, true))
    returning', 'coalesce((p->>''active'')::boolean, true), kd, ofr, case kd when ''acct'' then nullif(btrim(coalesce(p->>''license_scope'', a0.license_scope, '''')), '''') end,
            case kd when ''acct'' then ''A'' else ''L'' end || upper(substr(replace(gen_random_uuid()::text, ''-'', ''''), 1, 6)))
    returning');
select public.zz_p380('platform_law_firm_save', 'active = coalesce((p->>''active'')::boolean, active)', 'active = coalesce((p->>''active'')::boolean, active), offers = ofr,
      license_scope = case kd when ''acct'' then nullif(btrim(coalesce(p->>''license_scope'', '''')), '''') end');

/* ================= 2. engagements ================= */
create table if not exists public.acct_engagements (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  firm_id uuid not null references public.law_firms(id),
  role text not null check (role in ('books', 'audit')),
  fy_from int not null check (fy_from between 2000 and 2100),
  fy_to int not null check (fy_to between 2000 and 2100),
  scope text check (length(scope) <= 1500),
  ends_on date not null,
  appointed_by text check (appointed_by in ('partners', 'assembly', 'shareholders')),
  appointed_on date,
  prior_years int not null default 0 check (prior_years between 0 and 40),   -- years in a row with this office before the first year here (art. 6 of the executive regulation)
  partner_name text check (length(partner_name) <= 150),
  partner_prior int not null default 0 check (partner_prior between 0 and 40),
  contact_name text not null check (length(btrim(contact_name)) between 2 and 150),
  contact_phone text check (length(contact_phone) <= 30),
  status text not null default 'sent' check (status in ('owner_wait', 'sent', 'active', 'declined', 'ended')),
  consent_at timestamptz, consent_by uuid, consent_v int,
  accepted_at timestamptz, accepted_by text, declared jsonb,
  ended_at timestamptz, ended_by text check (ended_by in ('company', 'firm')), end_reason text check (length(end_reason) <= 1000),
  hold_note text check (length(hold_note) <= 300), held_at timestamptz,   -- why and since when the owner is asked to agree again
  company_seen_at timestamptz, firm_seen_at timestamptz,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  check (fy_to >= fy_from and fy_to - fy_from <= 9),
  check (role <> 'audit' or (appointed_by is not null and appointed_on is not null)),
  check (status not in ('sent', 'active') or consent_at is not null),
  check (status <> 'active' or accepted_at is not null)
);
create table if not exists public.acct_client_users (   -- the clients given to each member of the office's staff; no grants
  engagement_id uuid not null references public.acct_engagements(id) on delete cascade,
  user_id uuid not null references public.law_firm_users(user_id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (engagement_id, user_id)
);
create table if not exists public.acct_requests (   -- documents and questions the office asks for
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  engagement_id uuid not null references public.acct_engagements(id) on delete cascade,
  kind text not null default 'doc' check (kind in ('doc', 'question')),
  title text not null check (length(btrim(title)) between 2 and 200),
  detail text check (length(detail) <= 2000),
  due date,
  status text not null default 'open' check (status in ('open', 'sent', 'accepted', 'returned')),
  answer text check (length(answer) <= 3000), firm_note text check (length(firm_note) <= 1000),
  by_name text, created_at timestamptz not null default now(), sent_at timestamptz, decided_at timestamptz
);
create table if not exists public.acct_messages (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  engagement_id uuid not null references public.acct_engagements(id) on delete cascade,
  side text not null check (side in ('company', 'firm')),
  kind text not null default 'msg' check (kind in ('msg', 'difficulty')),   -- a difficulty the auditor met (art. 20/4)
  author text check (length(author) <= 150),
  body text not null check (length(btrim(body)) between 1 and 5000),
  created_at timestamptz not null default now()
);
create table if not exists public.acct_files (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  engagement_id uuid not null references public.acct_engagements(id) on delete cascade,
  request_id uuid references public.acct_requests(id) on delete cascade,
  adj_id uuid references public.audit_adjustments(id) on delete set null,
  kind text not null default 'doc' check (kind in ('doc', 'report')),   -- the auditor's signed report
  side text not null check (side in ('company', 'firm')),
  author text check (length(author) <= 150),
  file_name text not null check (length(file_name) between 1 and 200),
  mime text check (length(mime) <= 120),
  data text check (data is null or length(data) <= 21000000),
  size int, path text,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()   -- the company's own person is never here (acct_file_by)
);
create table if not exists public.acct_file_by (   -- who in the company sent a file: the office can read acct_files itself, so the name stands apart; no grants
  file_id uuid primary key references public.acct_files(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid, who text
);
create table if not exists public.acct_log (   -- who of the office opened what, for the company; the name stays when the account goes
  id bigint generated always as identity primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  engagement_id uuid not null references public.acct_engagements(id) on delete cascade,
  user_id uuid, who text not null, what text not null, ref uuid, detail text check (length(detail) <= 200),
  at timestamptz not null default now()
);
alter table public.audit_adjustments add column if not exists engagement_id uuid references public.acct_engagements(id) on delete cascade;
alter table public.audit_adjustments add column if not exists by_name text;
alter table public.companies add column if not exists fs_deposit boolean;   -- true = a company under the Companies Law that deposits its statements: Waad reminds it
create index if not exists acct_engagements_co on public.acct_engagements(company_id, created_at desc);
create index if not exists acct_engagements_firm on public.acct_engagements(firm_id, status);
create index if not exists acct_client_users_u on public.acct_client_users(user_id);
create index if not exists acct_client_users_co on public.acct_client_users(company_id);
create index if not exists acct_requests_e on public.acct_requests(engagement_id, created_at);
create index if not exists acct_requests_co on public.acct_requests(company_id);
create index if not exists acct_messages_e on public.acct_messages(engagement_id, created_at);
create index if not exists acct_messages_co on public.acct_messages(company_id);
create index if not exists acct_files_e on public.acct_files(engagement_id, created_at);
create index if not exists acct_files_co on public.acct_files(company_id);
create index if not exists acct_files_rq on public.acct_files(request_id);
create index if not exists acct_files_adj on public.acct_files(adj_id);
create unique index if not exists acct_files_path on public.acct_files(path) where path is not null;
create index if not exists acct_files_to_move on public.acct_files(id) where data is not null;
create index if not exists acct_file_by_co on public.acct_file_by(company_id);
create index if not exists acct_log_e on public.acct_log(engagement_id, at desc);
create index if not exists acct_log_co on public.acct_log(company_id);
create index if not exists acct_log_u on public.acct_log(user_id, at desc);
create index if not exists audit_adjustments_eng on public.audit_adjustments(engagement_id);

-- a licence number as it is compared: no spaces, dashes or slashes, digits in one form
create or replace function public.acct_lic(p text) returns text language sql immutable set search_path = public as $$
  select regexp_replace(lower(public.lat_digits(coalesce(p, ''))), U&'[[:space:][:punct:]–—\0640]+', '', 'g')
$$;
-- one office, one job, for one company and one financial year (art. 20/3). What it kept or audited before still counts after it ended.
-- The same licence under a second registration is the same office. Two requests at once wait for each other.
create or replace function public.acct_eng_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare lic text := (select public.acct_lic(f.license_no) from public.law_firms f where f.id = new.firm_id);
begin
  if tg_op = 'UPDATE' and (new.company_id, new.firm_id, new.role) is distinct from (old.company_id, old.firm_id, old.role) then raise exception 'لا يتغير طرفا الارتباط ولا نوعه: أنه هذا الارتباط وأنشئ غيره'; end if;
  if new.status not in ('owner_wait', 'sent', 'active') then return new; end if;
  if tg_op = 'UPDATE' and (new.status, new.fy_from, new.fy_to, new.ends_on) is not distinct from (old.status, old.fy_from, old.fy_to, old.ends_on) then return new; end if;   -- opening the room of a past one changes nothing
  if tg_op = 'UPDATE' and new.status = 'owner_wait' then return new; end if;   -- a step back is never refused; it is asked again on the way forward
  perform pg_advisory_xact_lock(hashtext('acct_eng:' || new.company_id));
  if exists(select 1 from public.acct_engagements x join public.law_firms f on f.id = x.firm_id
             where x.company_id = new.company_id and x.id <> new.id and x.role <> new.role and (x.firm_id = new.firm_id or public.acct_lic(f.license_no) = lic)
               and (x.status in ('owner_wait', 'sent', 'active') or x.accepted_at is not null) and x.fy_from <= new.fy_to and new.fy_from <= x.fy_to) then
    raise exception 'لا يجمع مكتب واحد بين مسك الدفاتر ومراجعة الحسابات للمنشأة نفسها في السنة المالية نفسها: المادة 20 فقرة 3 من نظام الشركات تمنع مراجع الحسابات من العمل الفني أو الإداري أو الاستشاري في الشركة التي يراجع حساباتها. اختر مكتبا آخر لأحد العملين'; end if;
  if exists(select 1 from public.acct_engagements x where x.company_id = new.company_id and x.id <> new.id and x.role = new.role and x.firm_id = new.firm_id
               and x.status in ('owner_wait', 'sent', 'active') and x.ends_on >= public.riyadh_today() and x.fy_from <= new.fy_to and new.fy_from <= x.fy_to) then
    raise exception 'يوجد ارتباط قائم مع هذا المكتب للعمل نفسه والسنة نفسها'; end if;
  return new;
end $$;
drop trigger if exists acct_eng_guard on public.acct_engagements;
create trigger acct_eng_guard before insert or update on public.acct_engagements for each row execute function public.acct_eng_guard();

/* ================= 3. who may open what ================= */
-- the company's side: the owner, an administrator or the finance manager, who sees every branch (the books are the whole company's)
create or replace function public.acct_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select c from public.role_cos(array['owner', 'admin', 'finance']) c where c in (select public.unscoped_cos())
$$;
-- the office's side: the ONE rule (see the head of this file), for one engagement or for all of his (null); every function and policy below asks it
create or replace function public.acct_open_ids(p_eng uuid) returns setof uuid language sql stable security definer set search_path = public as $$
  select e.id from public.law_firm_users u join public.law_firms f on f.id = u.firm_id join public.acct_engagements e on e.firm_id = f.id join public.companies c on c.id = e.company_id
   where u.user_id = (select auth.uid()) and (p_eng is null or e.id = p_eng) and u.active and not u.must_change_password and f.active and f.kind = 'acct' and e.role = any(f.offers)
     and e.status = 'active' and e.consent_at is not null and e.accepted_at is not null and e.ends_on >= public.riyadh_today()
     and (u.role = 'manager' or exists(select 1 from public.acct_client_users a where a.engagement_id = e.id and a.user_id = u.user_id))
     and exists(select 1 from public.company_subscriptions s where s.company_id = e.company_id) and public.module_on(e.company_id, 'finance')
     and (not coalesce(c.mfa_required, false) or coalesce((select auth.jwt()->>'aal'), 'aal1') = 'aal2')
     and (coalesce(cardinality(c.allowed_ips), 0) = 0 or (select public.req_ip()) is null or public.ip_in(c.allowed_ips, (select public.req_ip()))) and (select public.aal_ok()) and not public.lock_on(e.company_id)   -- = aal_ok_in, the person's half asked once
$$;
create or replace function public.my_acct_eng_ids() returns setof uuid language sql stable security definer set search_path = public as $$ select public.acct_open_ids(null) $$;
-- a file is read only within ten minutes of being opened through acct_file_open, which writes the log: no reading without a trace
create or replace function public.my_acct_file_ids() returns setof uuid language sql stable security definer set search_path = public as $$
  select l.ref from public.acct_log l where l.user_id = (select auth.uid()) and l.what = 'file' and l.at > now() - interval '10 minutes' and l.engagement_id in (select public.my_acct_eng_ids())
$$;
create or replace function public.acct_side(p_eng uuid) returns text language sql stable security definer set search_path = public as $$
  select case when exists(select 1 from public.acct_engagements e where e.id = p_eng and e.company_id in (select public.acct_cos())) then 'company'
              when p_eng in (select public.acct_open_ids(p_eng)) then 'firm' end
$$;
create or replace function public.acct_firm_need(p_eng uuid) returns public.acct_engagements language plpgsql stable security definer set search_path = public as $$
declare e public.acct_engagements;
begin
  select * into e from public.acct_engagements where id = p_eng and id in (select public.acct_open_ids(p_eng));
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return e;
end $$;
create or replace function public.acct_co_need(p_eng uuid) returns public.acct_engagements language plpgsql stable security definer set search_path = public as $$
declare e public.acct_engagements;
begin
  select * into e from public.acct_engagements where id = p_eng and company_id in (select public.acct_cos());
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return e;
end $$;
create or replace function public.acct_name(p_company uuid) returns text language sql stable security definer set search_path = public as $$
  select left(coalesce((select u.name from public.law_firm_users u where u.user_id = (select auth.uid())), (select e.full_name from public.employees e where e.id = public.my_employee(p_company)),
                       (select a.email::text from auth.users a where a.id = (select auth.uid())), '—'), 150)   -- acct_room shows the office «the company», never who wrote
$$;
create or replace function public.acct_note(e public.acct_engagements, p_what text, p_ref uuid, p_detail text) returns void language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from public.acct_log where user_id = (select auth.uid()) and at > now() - interval '1 hour') >= 600 then raise exception 'طلبات كثيرة خلال ساعة، حاول لاحقا'; end if;
  insert into public.acct_log(company_id, engagement_id, user_id, who, what, ref, detail) values (e.company_id, e.id, (select auth.uid()), public.acct_name(e.company_id), p_what, p_ref, left(p_detail, 200));
end $$;
-- a notice to the office's own address: the company's name and that something waits, never what it is; one while an earlier one is unsent
create or replace function public.acct_mail(e public.acct_engagements, p_new boolean) returns void language sql security definer set search_path = public as $$
  insert into public.mail_outbox(company_id, kind, to_email, ref_id, payload)
  select e.company_id, 'acctreq', f.email, e.id, jsonb_build_object('firm', f.name, 'code', f.code, 'company', (select c.name from public.companies c where c.id = e.company_id), 'role', e.role, 'new', p_new)
    from public.law_firms f where f.id = e.firm_id and not exists(select 1 from public.mail_outbox o where o.ref_id = e.id and o.kind = 'acctreq' and o.status = 'queued')
$$;

/* ================= 4. the company's page ================= */
create or replace function public.acct_offices(p_company uuid, p_code text default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(p_company in (select public.acct_cos()), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'name_en', f.name_en, 'license_no', f.license_no, 'license_scope', f.license_scope, 'offers', f.offers, 'city', f.city,
      'address', f.address, 'map_url', f.map_url, 'about', f.about, 'website', f.website, 'phone', f.phone) order by f.name)
    from public.law_firms f where f.kind = 'acct' and f.active and (p_code is null or f.code = upper(btrim(p_code)))), '[]');
end $$;

create or replace function public.acct_engage(p_company uuid, p jsonb, p_consent boolean) returns uuid language plpgsql security definer set search_path = public as $$
declare f public.law_firms; e public.acct_engagements; td date := public.riyadh_today(); boss boolean := coalesce(public.has_role(p_company, array['owner', 'admin']), false);
begin
  if not coalesce(p_company in (select public.acct_cos()), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.need_all_branches(p_company); perform public.ro_check(p_company);
  if not public.module_on(p_company, 'finance') then raise exception 'قسم المالية غير مشمول في باقة منشأتك' using errcode = '42501'; end if;
  if not coalesce(p_consent, false) then raise exception 'اقرأ ما سيطلع عليه المكتب ووافق عليه أولا'; end if;
  select * into f from public.law_firms where kind = 'acct' and active and id = nullif(p->>'firm', '')::uuid;
  if not found then raise exception 'المكتب غير متاح'; end if;
  if not coalesce(p->>'role' = any(f.offers), false) then raise exception 'هذا المكتب غير معتمد في وعد لهذا العمل'; end if;
  if coalesce((p->>'fy_from')::int, 0) not between extract(year from td)::int - 10 and extract(year from td)::int + 2 or coalesce((p->>'fy_to')::int, 0) not between (p->>'fy_from')::int and extract(year from td)::int + 5 then
    raise exception 'اختر السنة المالية'; end if;
  if nullif(p->>'ends_on', '')::date is null or (p->>'ends_on')::date <= td or (p->>'ends_on')::date > (td + interval '3 years')::date then raise exception 'تاريخ انتهاء الاطلاع بعد اليوم وخلال ثلاث سنوات'; end if;
  if p->>'role' = 'audit' then
    if coalesce(p->>'appointed_by', '') not in ('partners', 'assembly', 'shareholders') then raise exception 'اختر من عيّن مراجع الحسابات'; end if;
    if nullif(p->>'appointed_on', '')::date is null or (p->>'appointed_on')::date > td then raise exception 'اكتب تاريخ التعيين'; end if;
  end if;
  if length(btrim(coalesce(p->>'contact_name', ''))) < 2 then raise exception 'اكتب اسم من يتواصل معه المكتب'; end if;
  if (select count(*) from public.acct_engagements where company_id = p_company and created_at > now() - interval '1 day') >= 20 then raise exception 'تجاوزت عدد الطلبات اليومي'; end if;
  insert into public.acct_engagements(company_id, firm_id, role, fy_from, fy_to, scope, ends_on, appointed_by, appointed_on, prior_years, partner_name, partner_prior, contact_name, contact_phone, status, consent_at, consent_by, consent_v)
  values (p_company, f.id, p->>'role', (p->>'fy_from')::int, (p->>'fy_to')::int, nullif(btrim(coalesce(p->>'scope', '')), ''), (p->>'ends_on')::date,
          case p->>'role' when 'audit' then p->>'appointed_by' end, case p->>'role' when 'audit' then (p->>'appointed_on')::date end, coalesce(nullif(p->>'prior_years', '')::int, 0),
          nullif(btrim(coalesce(p->>'partner_name', '')), ''), coalesce(nullif(p->>'partner_prior', '')::int, 0), btrim(p->>'contact_name'), nullif(btrim(coalesce(p->>'contact_phone', '')), ''),
          case when boss then 'sent' else 'owner_wait' end, case when boss then now() end, case when boss then auth.uid() end, case when boss then 1 end)
  returning * into e;
  if boss then perform public.acct_mail(e, true); end if;
  return e.id;
end $$;
-- the finance manager prepared it: the owner or an administrator consents, or it goes no further
create or replace function public.acct_approve(p_eng uuid, p_ok boolean, p_consent boolean) returns void language plpgsql security definer set search_path = public as $$
declare e public.acct_engagements;
begin
  e := public.acct_co_need(p_eng);
  if not coalesce(public.has_role(e.company_id, array['owner', 'admin']), false) then raise exception 'يوافق عليه المالك أو مدير النظام' using errcode = '42501'; end if;
  select * into e from public.acct_engagements where id = p_eng for update;
  if e.status <> 'owner_wait' then raise exception 'بُتّ في هذا الطلب مسبقا'; end if;
  if not coalesce(p_ok, false) then
    update public.acct_engagements set status = 'ended', ended_at = now(), ended_by = 'company', end_reason = 'لم يوافق المالك' where id = e.id; return; end if;
  perform public.ro_check(e.company_id);
  if e.ends_on < public.riyadh_today() then raise exception 'انتهت مدة هذا الارتباط، أنهه وأرسل طلبا جديدا'; end if;
  if not coalesce(p_consent, false) then raise exception 'اقرأ ما سيطلع عليه المكتب ووافق عليه أولا'; end if;
  update public.acct_engagements set status = 'sent', consent_at = now(), consent_by = auth.uid(), consent_v = 1, hold_note = null, held_at = null where id = e.id returning * into e;
  perform public.acct_mail(e, true);
end $$;
-- either side ends it, at any time, also when the company's subscription has ended: access stops with this line, the record stays
create or replace function public.acct_end(p_eng uuid, p_reason text) returns void language plpgsql security definer set search_path = public as $$
declare me public.law_firm_users := public.my_acct_user(); e public.acct_engagements; s text;
begin
  select * into e from public.acct_engagements where id = p_eng for update;
  s := case when not found then null when e.company_id in (select public.acct_cos()) then 'company' when me.role = 'manager' and me.firm_id = e.firm_id and e.status <> 'owner_wait' then 'firm' end;
  if s is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if e.status in ('ended', 'declined') then raise exception 'انتهى هذا الارتباط مسبقا'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  update public.acct_engagements set status = 'ended', ended_at = now(), ended_by = s, end_reason = left(btrim(p_reason), 1000) where id = e.id;
end $$;
create or replace function public.acct_extend(p_eng uuid, p_ends date) returns void language plpgsql security definer set search_path = public as $$
declare e public.acct_engagements;
begin
  e := public.acct_co_need(p_eng);
  if not coalesce(public.has_role(e.company_id, array['owner', 'admin']), false) then raise exception 'يمدده المالك أو مدير النظام' using errcode = '42501'; end if;
  perform public.ro_check(e.company_id);
  if p_ends is null or p_ends <= public.riyadh_today() or p_ends > (public.riyadh_today() + interval '3 years')::date then raise exception 'تاريخ انتهاء الاطلاع بعد اليوم وخلال ثلاث سنوات'; end if;
  update public.acct_engagements set ends_on = p_ends where id = e.id and status = 'active';
  if not found then raise exception 'هذا الارتباط غير نشط'; end if;
end $$;
create or replace function public.acct_company(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare td date := public.riyadh_today(); fe date;
begin
  if not coalesce(p_company in (select public.acct_cos()), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select x.fy_from - 1 into fe from public.fy_bounds(p_company, td) x;   -- the last financial year that ended
  return jsonb_build_object('boss', coalesce(public.has_role(p_company, array['owner', 'admin']), false),
    'deposit', (select jsonb_build_object('on', c.fs_deposit, 'year_end', fe, 'due', (fe + interval '6 months')::date) from public.companies c where c.id = p_company),
    'list', coalesce((select jsonb_agg(to_jsonb(e) - 'consent_by' - 'created_by' || jsonb_build_object('firm', f.name, 'firm_license', f.license_no, 'firm_type', (select a.firm_type from public.law_firm_applications a where a.firm_id = f.id and a.status = 'approved' order by a.decided_at desc limit 1),
        'firm_phone', f.phone, 'firm_city', f.city, 'office_off', not f.active or not (e.role = any(f.offers)), 'over', e.status = 'active' and e.ends_on < td,
        'waiting', (select count(*) from public.acct_requests r where r.engagement_id = e.id and r.status in ('open', 'returned')),
        'proposed', (select count(*) from public.audit_adjustments j where j.engagement_id = e.id and j.status = 'proposed'),
        'unread', (select count(*) from public.acct_messages m where m.engagement_id = e.id and m.side = 'firm' and m.created_at > coalesce(e.company_seen_at, '-infinity')) + (select count(*) from public.acct_files d where d.engagement_id = e.id and d.side = 'firm' and d.created_at > coalesce(e.company_seen_at, '-infinity')),
        'opens', (select count(*) from public.acct_log l where l.engagement_id = e.id and l.what <> all(array['delete', 'request', 'propose'])), 'last_open', (select max(l.at) from public.acct_log l where l.engagement_id = e.id and l.what <> all(array['delete', 'request', 'propose']))) order by e.created_at desc)
      from public.acct_engagements e join public.law_firms f on f.id = e.firm_id where e.company_id = p_company), '[]'));
end $$;
-- what waits in the company, for the alerts
create or replace function public.acct_waiting(p_company uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select case when p_company in (select public.acct_cos()) then jsonb_build_object(
    'approve', (select count(*) from public.acct_engagements e where e.company_id = p_company and e.status = 'owner_wait' and public.has_role(p_company, array['owner', 'admin'])),
    'requests', (select count(*) from public.acct_requests r join public.acct_engagements e on e.id = r.engagement_id where r.company_id = p_company and e.status = 'active' and r.status in ('open', 'returned')),
    'entries', (select count(*) from public.audit_adjustments j join public.acct_engagements e on e.id = j.engagement_id where j.company_id = p_company and j.status = 'proposed'),
    'messages', (select count(*) from public.acct_messages m join public.acct_engagements e on e.id = m.engagement_id where m.company_id = p_company and m.side = 'firm' and m.created_at > coalesce(e.company_seen_at, '-infinity'))) else '{}' end
$$;
create or replace function public.acct_deposit_set(p_company uuid, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
begin
  if not coalesce(p_company in (select public.acct_cos()), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.need_all_branches(p_company);
  update public.companies set fs_deposit = p_on where id = p_company;
end $$;
-- the three figures of art. 7/1 of the executive regulation as the books have them; the page lets the user correct them
create or replace function public.acct_size(p_company uuid, p_year int) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare b record; d date;
begin
  if not coalesce(p_company in (select public.acct_cos()), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_year is null or p_year not between 2000 and 2100 then raise exception 'اختر السنة المالية'; end if;
  select * into b from public.fy_bounds(p_company, make_date(p_year, coalesce((select fy_end_month from public.companies where id = p_company), 12), 1));
  d := least(b.fy_to, public.riyadh_today());
  return jsonb_build_object('from', b.fy_from, 'to', b.fy_to, 'partial', b.fy_to > public.riyadh_today(),
    'revenue', (select coalesce(sum(l.credit - l.debit), 0) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                 where l.company_id = p_company and a.type = 'rev' and e.source <> 'closing' and e.date between b.fy_from and b.fy_to),
    'assets', (select coalesce(sum(l.debit - l.credit), 0) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id join public.accounts a on a.company_id = l.company_id and a.code = l.account_code
                 where l.company_id = p_company and a.type = 'asset' and e.date <= b.fy_to),
    'staff', (select count(*) from public.employees x where x.company_id = p_company and x.hire_date <= d and (x.end_date is null or x.end_date >= d)),
    'entries', (select count(*) from public.journal_entries e where e.company_id = p_company and e.date between b.fy_from and b.fy_to));
end $$;

/* ================= 5. what an office reads ================= */
-- one body for the auditor by e-mail (0208) and for the offices
create or replace function public.audit_rows(p_company uuid, p_from date, p_to date, p_what text) returns jsonb
language plpgsql stable security definer set search_path = public set timezone = 'Asia/Riyadh' as $$
declare r jsonb;
begin
  if p_what = 'tb' then
    select coalesce(jsonb_agg(jsonb_build_object('code', x.code, 'name', x.name, 'opening', x.op, 'debit', x.dr, 'credit', x.cr, 'closing', x.op + x.dr - x.cr) order by x.code), '[]') into r from (
      select ac.code, ac.name, coalesce(sum(l.debit - l.credit) filter (where e.date < p_from), 0) op,
             coalesce(sum(l.debit) filter (where e.date between p_from and p_to), 0) dr, coalesce(sum(l.credit) filter (where e.date between p_from and p_to), 0) cr
        from public.accounts ac left join public.journal_lines l on l.company_id = ac.company_id and l.account_code = ac.code
        left join public.journal_entries e on e.id = l.entry_id and e.date <= p_to
       where ac.company_id = p_company and not ac.is_header group by ac.code, ac.name) x where x.op <> 0 or x.dr <> 0 or x.cr <> 0;
  elsif p_what = 'sales' then
    select coalesce(jsonb_agg(jsonb_build_object('no', i.no, 'date', i.date, 'customer', p.name, 'subtotal', i.subtotal, 'vat', i.vat, 'total', i.total, 'status', i.status) order by i.date, i.no), '[]') into r
      from public.sales_invoices i join public.parties p on p.id = i.party_id where i.company_id = p_company and i.date between p_from and p_to;
  elsif p_what = 'purchases' then
    select coalesce(jsonb_agg(jsonb_build_object('no', b.no, 'ref', b.supplier_ref, 'date', b.date, 'supplier', p.name, 'subtotal', b.subtotal, 'vat', b.vat, 'total', b.total, 'status', b.status) order by b.date, b.no), '[]') into r
      from public.purchase_bills b join public.parties p on p.id = b.party_id where b.company_id = p_company and b.date between p_from and p_to;
  elsif p_what = 'payments' then
    select coalesce(jsonb_agg(jsonb_build_object('no', y.no, 'date', y.date, 'direction', y.direction, 'party', p.name, 'amount', y.amount, 'account', y.account_code, 'note', y.note) order by y.date, y.no), '[]') into r
      from public.payments y left join public.parties p on p.id = y.party_id where y.company_id = p_company and y.date between p_from and p_to;
  elsif p_what = 'assets' then
    select coalesce(jsonb_agg(jsonb_build_object('code', f.code, 'name', f.name, 'category', f.category, 'acquired', f.acquire_date, 'cost', f.cost, 'salvage', f.salvage, 'life_months', f.life_months,
      'status', f.status, 'disposed_on', f.disposed_on, 'disposal_amount', f.disposal_amount) order by f.code), '[]') into r
      from public.fixed_assets f where f.company_id = p_company and f.acquire_date <= p_to;
  end if;
  return r;
end $$;
-- the auditor by e-mail keeps his door and his texts; five of its reports now come from the shared body
do $$
declare d text := pg_get_functiondef('public.auditor_read(uuid, text)'::regprocedure); a int; b int;
begin
  if position('public.audit_rows(' in d) = 0 then
    a := position('if p_what = ''tb'' then' in d); b := position('elsif p_what = ''changes'' then' in d);
    if a = 0 or b < a then raise exception '0380: auditor_read'; end if;
    d := left(d, a - 1) || 'if p_what in (''tb'', ''sales'', ''purchases'', ''payments'', ''assets'') then
    r := public.audit_rows(a.company_id, a.from_date, a.to_date, p_what);
  ' || substr(d, b);
    a := position('elsif p_what = ''sales'' then' in d); b := position('return jsonb_build_object(''company''' in d);
    if a = 0 or b < a then raise exception '0380: auditor_read end'; end if;
    d := left(d, a - 1) || 'end if;
  ' || substr(d, b);
    execute d;
  end if;
end $$;

-- the entries about people: pay, its payment, advances, claims, trips, petty cash held by a person, end of service, leave, government fees of an
-- employee and board members' fees. Not 'loan' (the company's own borrowing) nor 'project' (customers' advances, equipment): hours of staff on a
-- project post on 5200, which acct_people_acc catches. A new source about people joins this list.
create or replace function public.acct_people_src() returns text[] language sql immutable set search_path = public as $$
  select array['payroll', 'payroll_pay', 'advance', 'expense', 'trip', 'petty', 'eos_prov', 'leave_prov', 'gov_fee', 'board']
$$;
-- the accounts of staff in Waad's chart: an entry typed by hand on one of them is about people too
create or replace function public.acct_people_acc() returns text[] language sql immutable set search_path = public as $$
  select array['1500', '2300', '2400', '2450', '2500', '2510', '2520', '5200', '5210', '5215', '5216', '5220']
$$;
-- hides a text in which an employee may be named: his first name with his second or last name near it (at most two words between, or turned
-- round), Arabic or English, and not when the name belongs to a business, a street or a customer (the word before it says so), unless the text speaks of pay; an identity number
-- or an IBAN. A customer or a supplier is hidden only when the whole name is an employee's. A nickname, a first name alone or a misspelt name
-- passes: it lowers what is seen and guarantees nothing. The rows are joined to the hidden texts, never looked up one by one in a list of them.
-- the words before a name that say it is not a person of the staff (as ar_key writes them): establishment, company, factory, group, street, road, prince, king, school, hospital, mosque, customer, supplier
create or replace function public.acct_business() returns text[] language sql immutable set search_path = public as $$
  select array[U&'\0645\0648\0633\0633\0647', U&'\0634\0631\0643\0647', U&'\0645\0635\0646\0639', U&'\0645\062C\0645\0648\0639\0647', U&'\0634\0627\0631\0639', U&'\0637\0631\064A\0642',
    U&'\0627\0644\0627\0645\064A\0631', U&'\0627\0644\0645\0644\0643', U&'\0645\062F\0631\0633\0647', U&'\0645\0633\062A\0634\0641\064A', U&'\0645\0633\062C\062F', U&'\0627\0644\0639\0645\064A\0644', U&'\0639\0645\064A\0644', U&'\0627\0644\0645\0648\0631\062F', U&'\0645\0648\0631\062F',
    'company', 'est', 'establishment', 'factory', 'group', 'street', 'road', 'prince', 'king', 'customer', 'supplier']
$$;
-- the words that say a text is about pay (as ar_key writes them, without the article): then no such exception holds, and the two names may stand
-- anywhere in the text: salary, advance, reward, allowance, custody, settlement, employee, commission, wage, dues, incentive
create or replace function public.acct_pay_words() returns text[] language sql immutable set search_path = public as $$
  select array[U&'\0631\0627\062A\0628', U&'\0631\0648\0627\062A\0628', U&'\0645\0631\062A\0628', U&'\0633\0644\0641\0647', U&'\0633\0644\0641', U&'\0645\0643\0627\0641\0627\0647', U&'\0645\0643\0627\0641\0627\062A', U&'\0628\062F\0644', U&'\0628\062F\0644\0627\062A', U&'\0639\0647\062F\0647', U&'\0645\062E\0627\0644\0635\0647', U&'\0645\0648\0638\0641', U&'\0645\0648\0638\0641\0647', U&'\0645\0648\0638\0641\064A\0646', U&'\0639\0645\0648\0644\0647', U&'\0639\0645\0648\0644\0627\062A', U&'\0627\062C\0631', U&'\0627\062C\0631\0647', U&'\0627\062C\0648\0631', U&'\0645\0633\062A\062D\0642\0627\062A', U&'\062D\0627\0641\0632', U&'\062D\0648\0627\0641\0632',
    'salary', 'salaries', 'payroll', 'wage', 'wages', 'advance', 'allowance', 'bonus', 'commission', 'employee', 'staff', 'settlement']
$$;
create or replace function public.acct_words(p text) returns text[] language sql immutable set search_path = public as $$
  select coalesce(array_agg(w order by o) filter (where w <> '' and w !~ '^[0-9]+$' and w <> all(array[U&'\0628\0646', U&'\0627\0628\0646', U&'\0628\0646\062A', 'bin', 'ibn', 'bint'])), '{}')
    from regexp_split_to_table(btrim(regexp_replace(public.ar_key(p), '[[:space:][:punct:]،؛؟–—]+', ' ', 'g')), ' ') with ordinality t(w, o)
$$;
create or replace function public.acct_clean(p_company uuid, p_rows jsonb, p_text text[], p_party text[]) returns jsonb language sql stable security definer set search_path = public set enable_nestloop = off as $$
  with q as materialized (select unnest(p_text) key, false p union all select unnest(p_party), true),
  r as materialized (select x, o from jsonb_array_elements(p_rows) with ordinality t(x, o)),
  c as materialized (select r.o, q.key, q.p, r.x->>q.key t from r cross join q where coalesce(r.x->>q.key, '') <> ''),
  k as materialized (select distinct t, p from c),
  n as materialized (select t, p, w from k cross join lateral public.acct_words(k.t) w),
  -- each wording once (numbers are left out): v = the word without a letter joined before it: لخالد، وخالد، للعتيبي
  d as materialized (select w, exists(select 1 from unnest(w) y where regexp_replace(y, U&'^[\0648\0644\0628\0641\0643]?\0627?\0644', '') = any(public.acct_pay_words()) or y = any(public.acct_pay_words()) or substr(y, 2) = any(public.acct_pay_words())) pay, array(select case when length(y) > 3 and y like U&'\0644\0644%' then U&'\0627\0644' || substr(y, 3) when length(y) > 3 and y ~ U&'^[\0644\0648\0628\0641\0643]' then substr(y, 2) else y end from unnest(w) with ordinality z(y, o) order by o) v
         from (select distinct w from n where not p) u),
  e as materialized (select distinct w from public.employees m cross join lateral (values (m.full_name), (m.full_name_en)) v(x) cross join lateral public.acct_words(v.x) w where m.company_id = p_company and cardinality(w) > 0),
  m1 as materialized (select coalesce((select jsonb_object_agg(array_to_string(w, ' '), 1) from e), '{}') full_, coalesce((select jsonb_object_agg(w[1], 1) from e), '{}') first_,
      coalesce((select jsonb_object_agg(z.q, 1) from (select w[1] || ' ' || w[2] q from e where cardinality(w) > 1 union select w[1] || ' ' || w[cardinality(w)] from e where cardinality(w) > 1 union select w[1] from e where cardinality(w) = 1) z), '{}') two),
  bad as materialized (
    select t, p from n cross join m1 where p and m1.full_ ? array_to_string(n.w, ' ')
    union select t, p from n where not p and (public.lat_digits(t) ~ '(^|[^0-9])[12][0-9]{9}([^0-9]|$)')
    union select t, p from n where upper(public.lat_digits(t)) ~ 'SA[ -]*[0-9]{2}([ -]*[0-9A-Z]){20}'
    union select n.t, n.p from n join (select d.w from d cross join m1 where exists(select 1 from generate_subscripts(d.w, 1) i cross join lateral (values (d.w[i]), (d.v[i])) f(a)
        where m1.first_ ? f.a
          and (d.pay or not coalesce(d.v[i - 1] = any(public.acct_business()) or d.w[i - 1] = any(public.acct_business()), false))
          and (m1.two ? f.a or exists(select 1 from unnest(case when d.pay then d.w || d.v else array[d.w[i + 1], d.v[i + 1], d.w[i + 2], d.v[i + 2], d.w[i + 3], d.v[i + 3], d.w[i - 1], d.v[i - 1]] end) b where m1.two ? (f.a || ' ' || b))))) y on y.w = n.w where not n.p),
  h as materialized (select c.o, jsonb_object_agg(c.key, 'مخفي: قد يكون فيه بيانات موظف') j from c join bad on bad.t = c.t and bad.p = c.p group by c.o)
  select coalesce(jsonb_agg(r.x || coalesce(h.j, '{}'::jsonb) order by r.o), '[]') from r left join h on h.o = r.o
$$;
-- the journal an office sees: the entries about people as one line for each month and account, always whole months (p_m0 to p_m1), the others as they are
create or replace function public.acct_journal(p_company uuid, p_from date, p_to date, p_people boolean, p_m0 date, p_m1 date) returns jsonb language sql stable security definer set search_path = public as $$
  with e as materialized (select e.id, e.no, e.date, e.memo, e.source, (coalesce(o2.source, o.source, e.source) = any(public.acct_people_src()) or e.source = any(public.acct_people_src())
              or (e.source not in ('opening', 'closing', 'allocation') and exists(select 1 from public.journal_lines s where s.entry_id = e.id and s.account_code = any(public.acct_people_acc())))) p
         from public.journal_entries e left join public.journal_entries o on o.id = e.reverses left join public.journal_entries o2 on o2.id = o.reverses
        where e.company_id = p_company and e.date between least(p_from, p_m0) and greatest(p_to, p_m1)),
  z as (select e.date d, e.no, l.id i, jsonb_build_object('no', e.no, 'date', e.date, 'memo', case when e.source = 'reversal' then 'قيد عكسي' else e.memo end, 'source', e.source, 'account', l.account_code, 'debit', l.debit, 'credit', l.credit) x
          from e join public.journal_lines l on l.entry_id = e.id where not e.p and not p_people and e.date between p_from and p_to
        union all
        select (date_trunc('month', e.date) + interval '1 month - 1 day')::date, '~', 0, jsonb_build_object('no', '', 'date', (date_trunc('month', e.date) + interval '1 month - 1 day')::date, 'memo', 'إجمالي الرواتب ومستحقات الموظفين للشهر', 'source', 'payroll',
                 'account', l.account_code, 'debit', sum(l.debit), 'credit', sum(l.credit))
          from e join public.journal_lines l on l.entry_id = e.id where e.p and e.date between p_m0 and p_m1 group by date_trunc('month', e.date), l.account_code)
  select coalesce(jsonb_agg(x order by d, no, i, x->>'account'), '[]') from (select * from z order by d, no, i limit 50001) q
$$;
create or replace function public.acct_read(p_eng uuid, p_year int, p_what text, p_from date default null, p_to date default null) returns jsonb
language plpgsql security definer set search_path = public set timezone = 'Asia/Riyadh' as $$
declare e public.acct_engagements; b record; f date; t date; m0 date; m1 date; r jsonb; cut boolean := false;
begin
  e := public.acct_firm_need(p_eng);
  if p_year is null or p_year not between e.fy_from and e.fy_to then raise exception 'السنة المالية خارج ما وافقت عليه المنشأة' using errcode = '42501'; end if;
  if p_what is null or p_what not in ('tb', 'journal', 'sales', 'purchases', 'payments', 'assets', 'lead', 'payroll', 'coa') then raise exception 'تقرير غير معروف'; end if;
  select * into b from public.fy_bounds(e.company_id, make_date(p_year, coalesce((select fy_end_month from public.companies where id = e.company_id), 12), 1));
  f := greatest(b.fy_from, coalesce(p_from, b.fy_from)); t := least(b.fy_to, coalesce(p_to, b.fy_to));
  if t < f then raise exception 'تاريخ النهاية قبل البداية'; end if;
  -- pay is inside these reports: a shorter window than a month would show one payment to one person
  m0 := greatest(b.fy_from, date_trunc('month', f)::date); m1 := least(b.fy_to, (date_trunc('month', t) + interval '1 month - 1 day')::date);
  if p_what in ('tb', 'lead', 'payroll') then f := m0; t := m1; end if;
  perform public.acct_note(e, p_what, null, f || ' → ' || t);
  if p_what in ('journal', 'payroll') then
    r := public.acct_journal(e.company_id, f, t, p_what = 'payroll', m0, m1);
    if jsonb_array_length(r) > 50000 then r := r - 50000; cut := true; end if;
    r := public.acct_clean(e.company_id, r, array['memo'], '{}');
  elsif p_what = 'lead' then
    if not exists(select 1 from public.fs_lines where company_id = e.company_id) and not public.co_readonly(e.company_id) then perform public.fs_seed(e.company_id); end if;
    r := public.acct_clean(e.company_id, public.lead_rows(e.company_id, f, t), array['name'], '{}');
  elsif p_what = 'coa' then
    select coalesce(jsonb_agg(jsonb_build_object('code', a.code, 'name', a.name, 'type', a.type) order by a.code), '[]') into r from public.accounts a where a.company_id = e.company_id and not a.is_header;
    r := public.acct_clean(e.company_id, r, array['name'], '{}');
  else
    r := public.acct_clean(e.company_id, public.audit_rows(e.company_id, f, t, p_what), array['name', 'note'], array['customer', 'supplier', 'party']);
  end if;
  return jsonb_build_object('company', (select name from public.companies where id = e.company_id), 'from', f, 'to', t, 'rows', r, 'cut', cut);
end $$;

/* ================= 6. the office's portal ================= */
create or replace function public.acct_clients() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me public.law_firm_users := public.my_acct_user(); td date := public.riyadh_today();
begin
  if me.user_id is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(z.x order by z.k, z.c desc) from (
    -- held until the company agrees again: only who knew the client before sees that it waits, and only what he knew
    select 0 k, e.created_at c, jsonb_build_object('id', e.id, 'company', c.name, 'role', e.role, 'fy_from', e.fy_from, 'fy_to', e.fy_to, 'status', 'held', 'open', false) x
      from public.acct_engagements e join public.companies c on c.id = e.company_id where e.firm_id = me.firm_id and e.status = 'owner_wait' and e.held_at is not null and me.created_at < e.held_at
       and (me.role = 'manager' or exists(select 1 from public.acct_client_users a where a.engagement_id = e.id and a.user_id = me.user_id))
    union all
    select case e.status when 'sent' then 0 when 'active' then 1 else 2 end k, e.created_at c, jsonb_build_object('id', e.id, 'company', c.name, 'role', e.role, 'fy_from', e.fy_from, 'fy_to', e.fy_to, 'status', e.status, 'ends_on', e.ends_on,
      'over', e.status = 'active' and e.ends_on < td, 'open', o.ok, 'need_mfa', e.status = 'active' and coalesce(c.mfa_required, false) and coalesce((select auth.jwt()->>'aal'), 'aal1') <> 'aal2',
      'need_ip', e.status = 'active' and coalesce(cardinality(c.allowed_ips), 0) > 0 and public.req_ip() is not null and not public.ip_in(c.allowed_ips, public.req_ip()),
      'scope', e.scope, 'appointed_by', e.appointed_by, 'appointed_on', e.appointed_on, 'contact_name', case when e.status in ('sent', 'active') then e.contact_name end, 'contact_phone', case when e.status in ('sent', 'active') then e.contact_phone end,
      'ended_at', e.ended_at, 'ended_by', e.ended_by, 'end_reason', e.end_reason, 'prior_years', e.prior_years,
      'users', case when me.role = 'manager' then (select coalesce(jsonb_agg(a.user_id), '[]') from public.acct_client_users a where a.engagement_id = e.id) end) || case when not o.ok then '{}'::jsonb else jsonb_build_object(
      'waiting', (select count(*) from public.acct_requests r where r.engagement_id = e.id and r.status = 'sent'), 'asked', (select count(*) from public.acct_requests r where r.engagement_id = e.id and r.status in ('open', 'returned')),
      'late', (select count(*) from public.acct_requests r where r.engagement_id = e.id and r.status in ('open', 'returned') and r.due < td),
      'unread', (select count(*) from public.acct_messages m where m.engagement_id = e.id and m.side = 'company' and m.created_at > coalesce(e.firm_seen_at, '-infinity')) + (select count(*) from public.acct_files d where d.engagement_id = e.id and d.side = 'company' and d.created_at > coalesce(e.firm_seen_at, '-infinity')),
      'dates', (select coalesce(jsonb_agg(jsonb_build_object('kind', q->>'kind', 'due', q->>'due', 'days', q->'days') order by q->>'due'), '[]') from jsonb_array_elements(public.filing_calendar_core(e.company_id)) q where q->>'kind' in ('vat', 'zakat')),
      'deposit', case when c.fs_deposit is distinct from false then (select (b.fy_from - 1 + interval '6 months')::date from public.fy_bounds(e.company_id, td) b) end) end x
      from public.acct_engagements e join public.companies c on c.id = e.company_id cross join lateral (select e.id in (select public.my_acct_eng_ids()) ok) o
     where e.firm_id = me.firm_id and e.status <> 'owner_wait' and (e.consent_at is not null)
       and (e.status in ('sent', 'active') or e.ended_at >= me.created_at)   -- who came later does not learn whom the office worked for
       and (me.role = 'manager' or exists(select 1 from public.acct_client_users a where a.engagement_id = e.id and a.user_id = me.user_id))) z), '[]');
end $$;
create or replace function public.acct_decide(p_eng uuid, p_ok boolean, p_declare jsonb, p_reason text default null) returns void language plpgsql security definer set search_path = public as $$
declare me public.law_firm_users := public.my_acct_user(); f public.law_firms; e public.acct_engagements; k text; need text[];
begin
  select * into e from public.acct_engagements where id = p_eng for update;
  if me.user_id is null or me.role <> 'manager' or e.id is null or e.firm_id <> me.firm_id or e.status = 'owner_wait' then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if e.status <> 'sent' then raise exception 'بُتّ في هذا الطلب مسبقا'; end if;
  if not coalesce(p_ok, false) then
    update public.acct_engagements set status = 'declined', end_reason = left(nullif(btrim(coalesce(p_reason, '')), ''), 1000), ended_at = now(), ended_by = 'firm' where id = e.id; return; end if;
  select * into f from public.law_firms where id = me.firm_id;
  if not e.role = any(f.offers) then raise exception 'مكتبكم غير معتمد في وعد لهذا العمل'; end if;
  if e.ends_on < public.riyadh_today() then raise exception 'انتهت مدة هذا الطلب، اطلبوا من المنشأة إرساله من جديد'; end if;
  need := case e.role when 'audit' then array['independent', 'no_role', 'no_shares', 'no_work', 'secrecy'] else array['secrecy'] end;
  foreach k in array need loop if p_declare->k is distinct from 'true'::jsonb then raise exception 'وافق على الإقرارات كلها قبل القبول'; end if; end loop;
  update public.acct_engagements set status = 'active', accepted_at = now(), accepted_by = me.name, declared = (select jsonb_object_agg(x, true) from unnest(need) x) || jsonb_build_object('at', now(), 'by', me.name) where id = e.id;
end $$;
create or replace function public.acct_assign(p_eng uuid, p_users uuid[]) returns void language plpgsql security definer set search_path = public as $$
declare me public.law_firm_users := public.my_acct_user(); e public.acct_engagements;
begin
  select * into e from public.acct_engagements where id = p_eng;
  if me.user_id is null or me.role <> 'manager' or e.id is null or e.firm_id <> me.firm_id or e.status = 'owner_wait' then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if exists(select 1 from unnest(coalesce(p_users, '{}')) x where not exists(select 1 from public.law_firm_users u where u.user_id = x and u.firm_id = me.firm_id and u.active)) then raise exception 'الموظف ليس في مكتبكم'; end if;
  delete from public.acct_client_users where engagement_id = e.id and not user_id = any(coalesce(p_users, '{}'));
  insert into public.acct_client_users(engagement_id, user_id, company_id) select distinct e.id, x, e.company_id from unnest(coalesce(p_users, '{}')) x on conflict do nothing;
end $$;
-- a stopped account loses its clients: switched on again, it starts with none
create or replace function public.acct_user_off() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if old.active and not new.active then delete from public.acct_client_users where user_id = new.user_id; end if;
  return new;
end $$;
drop trigger if exists acct_user_off on public.law_firm_users;
create trigger acct_user_off after update of active on public.law_firm_users for each row execute function public.acct_user_off();

/* ================= 7. the room both sides share ================= */
create or replace function public.acct_room(p_eng uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare s text := public.acct_side(p_eng); e public.acct_engagements;
begin
  if s is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into e from public.acct_engagements where id = p_eng;
  if s = 'firm' then
    if not exists(select 1 from public.acct_log where engagement_id = e.id and user_id = (select auth.uid()) and what = 'room' and at > now() - interval '10 minutes') then perform public.acct_note(e, 'room', null, null); end if;
    update public.acct_engagements set firm_seen_at = now() where id = e.id;
  else update public.acct_engagements set company_seen_at = now() where id = e.id; end if;
  return jsonb_build_object('side', s, 'id', e.id, 'role', e.role, 'status', e.status, 'over', e.status = 'active' and e.ends_on < public.riyadh_today(), 'fy_from', e.fy_from, 'fy_to', e.fy_to, 'ends_on', e.ends_on, 'scope', e.scope,
    'company', (select name from public.companies where id = e.company_id), 'fy_end_month', (select fy_end_month from public.companies where id = e.company_id), 'firm', (select name from public.law_firms where id = e.firm_id),
    'accepted_at', e.accepted_at, 'accepted_by', e.accepted_by, 'declared', e.declared,
    'requests', coalesce((select jsonb_agg(to_jsonb(r) - 'company_id' - 'engagement_id' order by r.created_at) from public.acct_requests r where r.engagement_id = e.id), '[]'),
    'entries', coalesce((select jsonb_agg(jsonb_build_object('id', j.id, 'date', j.date, 'memo', j.memo, 'lines', j.lines, 'status', j.status, 'reason', j.reason, 'by', j.by_name, 'at', j.created_at,
                 'entry', (select no from public.journal_entries where id = j.entry_id)) order by j.created_at) from public.audit_adjustments j where j.engagement_id = e.id), '[]'),
    'messages', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'side', m.side, 'kind', m.kind, 'author', case when s = 'firm' and m.side = 'company' then 'المنشأة' else m.author end, 'body', m.body, 'at', m.created_at) order by m.created_at) from public.acct_messages m where m.engagement_id = e.id), '[]'),
    'files', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'request', d.request_id, 'entry', d.adj_id, 'kind', d.kind, 'side', d.side, 'author', case when s = 'company' and d.side = 'company' then coalesce((select w.who from public.acct_file_by w where w.file_id = d.id), d.author) else d.author end, 'name', d.file_name, 'size', d.size, 'at', d.created_at) order by d.created_at) from public.acct_files d where d.engagement_id = e.id), '[]'),
    'log', case when s = 'company' then coalesce((select jsonb_agg(jsonb_build_object('who', l.who, 'what', l.what, 'detail', l.detail, 'at', l.at) order by l.at desc) from (select * from public.acct_log l0 where l0.engagement_id = e.id order by l0.at desc limit 200) l), '[]') end);
end $$;
create or replace function public.acct_say(p_eng uuid, p_body text, p_kind text default 'msg') returns void language plpgsql security definer set search_path = public as $$
declare s text := public.acct_side(p_eng); e public.acct_engagements;
begin
  if s is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into e from public.acct_engagements where id = p_eng;
  if e.status <> 'active' then raise exception 'انتهى هذا الارتباط'; end if;
  if p_kind = 'difficulty' and not (s = 'firm' and e.role = 'audit') then raise exception 'تقرير الصعوبات لمراجع الحسابات'; end if;
  if nullif(btrim(coalesce(p_body, '')), '') is null then raise exception 'اكتب الرسالة'; end if;
  if (select count(*) from public.acct_messages where engagement_id = e.id and side = s and created_at > now() - interval '1 hour') >= 30 then raise exception 'رسائل كثيرة، حاول لاحقا'; end if;
  insert into public.acct_messages(company_id, engagement_id, side, kind, author, body) values (e.company_id, e.id, s, coalesce(p_kind, 'msg'), public.acct_name(e.company_id), btrim(p_body));
  if s = 'company' then perform public.acct_mail(e, false); end if;
end $$;
create or replace function public.acct_req_add(p_eng uuid, p_kind text, p_title text, p_detail text, p_due date) returns uuid language plpgsql security definer set search_path = public as $$
declare e public.acct_engagements; v uuid;
begin
  e := public.acct_firm_need(p_eng);
  if length(btrim(coalesce(p_title, ''))) < 2 then raise exception 'اكتب المطلوب'; end if;
  if (select count(*) from public.acct_requests where engagement_id = e.id) >= 500 then raise exception 'الحد 500 طلب'; end if;
  insert into public.acct_requests(company_id, engagement_id, kind, title, detail, due, by_name) values (e.company_id, e.id, case p_kind when 'question' then 'question' else 'doc' end, btrim(p_title), nullif(btrim(coalesce(p_detail, '')), ''), p_due, public.acct_name(e.company_id))
    returning id into v;
  perform public.acct_note(e, 'request', v, p_title);
  return v;
end $$;
create or replace function public.acct_req_send(p_req uuid, p_answer text) returns void language plpgsql security definer set search_path = public as $$
declare r public.acct_requests; e public.acct_engagements;
begin
  select * into r from public.acct_requests where id = p_req for update;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  e := public.acct_co_need(r.engagement_id);
  if e.status <> 'active' then raise exception 'انتهى هذا الارتباط'; end if;
  if r.status not in ('open', 'returned') then raise exception 'أُرسل هذا الطلب مسبقا'; end if;
  if nullif(btrim(coalesce(p_answer, '')), '') is null and not exists(select 1 from public.acct_files where request_id = r.id and side = 'company') then raise exception 'أرفق المستند أو اكتب الجواب'; end if;
  update public.acct_requests set status = 'sent', sent_at = now(), answer = coalesce(nullif(btrim(coalesce(p_answer, '')), ''), answer) where id = r.id;
  perform public.acct_mail(e, false);
end $$;
create or replace function public.acct_req_decide(p_req uuid, p_ok boolean, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare r public.acct_requests; e public.acct_engagements;
begin
  select * into r from public.acct_requests where id = p_req for update;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  e := public.acct_firm_need(r.engagement_id);
  if r.status <> 'sent' then raise exception 'لم ترسله المنشأة بعد أو بُتّ فيه'; end if;
  if not coalesce(p_ok, false) and length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب سبب الإعادة'; end if;
  update public.acct_requests set status = case when p_ok then 'accepted' else 'returned' end, decided_at = now(), firm_note = nullif(btrim(coalesce(p_note, '')), '') where id = r.id;
end $$;
-- an entry the office proposes (an auditor's adjustment or a bookkeeper's draft): the company posts or refuses it (audit_adj_decide)
create or replace function public.acct_propose(p_eng uuid, p_date date, p_memo text, p_lines jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare e public.acct_engagements; b0 date; b1 date; d numeric := 0; c numeric := 0; x jsonb; v uuid; em int;
begin
  e := public.acct_firm_need(p_eng);
  em := coalesce((select fy_end_month from public.companies where id = e.company_id), 12);
  select fy_from into b0 from public.fy_bounds(e.company_id, make_date(e.fy_from, em, 1)); select fy_to into b1 from public.fy_bounds(e.company_id, make_date(e.fy_to, em, 1));
  if p_date is null or p_date < b0 or p_date > b1 then raise exception 'التاريخ خارج السنة المالية المتفق عليها'; end if;
  if length(btrim(coalesce(p_memo, ''))) not between 3 and 300 then raise exception 'اكتب بيان القيد'; end if;
  if jsonb_typeof(p_lines) is distinct from 'array' or jsonb_array_length(p_lines) not between 2 and 100 then raise exception 'القيد من سطرين إلى 100 سطر'; end if;
  for x in select * from jsonb_array_elements(p_lines) loop
    if not exists(select 1 from public.accounts where company_id = e.company_id and code = x->>'a' and not is_header) then raise exception 'الحساب % غير موجود أو رئيسي', left(coalesce(x->>'a', ''), 20); end if;
    if coalesce((x->>'d')::numeric, 0) < 0 or coalesce((x->>'c')::numeric, 0) < 0 or (coalesce((x->>'d')::numeric, 0) > 0) = (coalesce((x->>'c')::numeric, 0) > 0) then raise exception 'لكل سطر مبلغ واحد: مدين أو دائن'; end if;
    d := d + round(coalesce((x->>'d')::numeric, 0), 2); c := c + round(coalesce((x->>'c')::numeric, 0), 2);
  end loop;
  if d <> c or d = 0 then raise exception 'قيد غير متوازن (مدين % / دائن %)', d, c; end if;
  if (select count(*) from public.audit_adjustments where engagement_id = e.id and status = 'proposed') >= 300 then raise exception 'قيود كثيرة تنتظر المنشأة، انتظر حتى تبت فيها'; end if;
  insert into public.audit_adjustments(company_id, engagement_id, date, memo, lines, created_by, by_name) values (e.company_id, e.id, p_date, btrim(p_memo),
    (select jsonb_agg(jsonb_build_object('a', z->>'a', 'd', round(coalesce((z->>'d')::numeric, 0), 2), 'c', round(coalesce((z->>'c')::numeric, 0), 2), 'm', left(nullif(btrim(coalesce(z->>'m', '')), ''), 200))) from jsonb_array_elements(p_lines) z),
    (select auth.uid()), public.acct_name(e.company_id)) returning id into v;
  perform public.acct_note(e, 'propose', v, p_memo);
  return v;
end $$;
select public.zz_p380('audit_adj_decide', '''تسوية مقترحة من المدقق — '' || x.memo', 'case when exists(select 1 from public.acct_engagements g where g.id = x.engagement_id and g.role = ''books'') then ''قيد مقترح من مكتب المحاسبة — '' else ''تسوية مقترحة من المدقق — '' end || x.memo');

-- a manager's account made from a set-up link opens no company's data by itself: every engagement and request of the office, past its end or not,
-- and with or without an account left in it, waits until that company agrees again. So whoever sends the links, Waad's team included, gains
-- nothing. Only the first link an office ever uses is spared: it went to the address the companies' requests went to (another address: law_firm_moved).
create or replace function public.office_hold(p_firm uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  update public.acct_engagements set status = 'owner_wait', consent_at = null, consent_by = null, held_at = now(), hold_note = 'تغيّر بريد المكتب أو أُنشئ له مدير جديد برابط إعداد جديد، فتوقف اطلاعه حتى توافقوا من جديد. تأكدوا من المكتب أولا.' where firm_id = p_firm and status in ('sent', 'active');
  update public.law_firm_requests set held_at = now() where firm_id = p_firm and held_at is null;
end $$;
select public.zz_p380('law_firm_user_claim', 'insert into public.law_firm_users(user_id, firm_id,', 'if x.invite_token is not null and exists(select 1 from public.law_firm_invites where firm_id = x.firm_id and used_at is not null and token <> x.invite_token) then perform public.office_hold(x.firm_id); end if;
  insert into public.law_firm_users(user_id, firm_id,');

/* ---------- files: Waad's file store, its checks and the company's space ---------- */
create or replace function public.acct_files_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare s text := public.acct_side(new.engagement_id); e public.acct_engagements;
begin
  select * into e from public.acct_engagements where id = new.engagement_id;
  if s is null or e.id is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if e.status <> 'active' then raise exception 'انتهى هذا الارتباط'; end if;
  if new.kind = 'report' and not (s = 'firm' and e.role = 'audit') then raise exception 'تقرير المراجعة يرفعه مراجع الحسابات'; end if;
  if new.request_id is not null and not exists(select 1 from public.acct_requests r where r.id = new.request_id and r.engagement_id = e.id) then raise exception 'الطلب غير موجود'; end if;
  if new.adj_id is not null and not exists(select 1 from public.audit_adjustments j where j.id = new.adj_id and j.engagement_id = e.id) then raise exception 'القيد المقترح غير موجود'; end if;
  if not public.ro_server() then perform public.ro_check(e.company_id); end if;   -- a0_ro_guard ran before the company was known (the office's browser sends no true id)
  new.company_id := e.company_id; new.side := s; new.created_at := now(); new.path := null;
  if s = 'firm' then new.author := public.acct_name(e.company_id); new.created_by := auth.uid(); else new.author := 'المنشأة'; new.created_by := null; end if;
  if (select count(*) from public.acct_files where engagement_id = e.id and side = s and created_at > now() - interval '1 hour') >= 40 then raise exception 'ملفات كثيرة، حاول لاحقا'; end if;
  return new;
end $$;
create or replace function public.acct_files_by() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.side = 'company' then insert into public.acct_file_by(file_id, company_id, user_id, who) values (new.id, new.company_id, auth.uid(), public.acct_name(new.company_id)); end if;
  return new;
end $$;
-- the company takes back room in its file space. What the office sent stays while the engagement goes on (also while it is held or past its date);
-- the auditor's signed report always stays, and every deletion leaves its line in the log
create or replace function public.acct_file_delete(p_file uuid) returns void language plpgsql security definer set search_path = public as $$
declare d public.acct_files; e public.acct_engagements;
begin
  select * into d from public.acct_files where id = p_file for update;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  e := public.acct_co_need(d.engagement_id);
  if not coalesce(public.has_role(e.company_id, array['owner', 'admin']), false) then raise exception 'يحذفه المالك أو مدير النظام' using errcode = '42501'; end if;
  if d.kind = 'report' then raise exception 'تقرير مراجع الحسابات لا يُحذف'; end if;
  if d.side = 'firm' and e.status <> 'ended' then raise exception 'أوراق المكتب لا تُحذف قبل إنهاء الارتباط'; end if;
  perform public.acct_note(e, 'delete', d.id, d.file_name);
  delete from public.acct_files where id = d.id;
end $$;
create or replace function public.acct_file_open(p_file uuid) returns void language plpgsql security definer set search_path = public as $$
declare d public.acct_files; e public.acct_engagements;
begin
  select * into d from public.acct_files where id = p_file;
  if not found or public.acct_side(d.engagement_id) is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if public.acct_side(d.engagement_id) = 'firm' then e := public.acct_firm_need(d.engagement_id); perform public.acct_note(e, 'file', d.id, d.file_name); end if;
end $$;
do $$
declare a text[] := public.file_tables(); r text[] := public.ro_exempt(); x text; t text := 'acct_files';
begin
  if not 'acct_files' = any(a) then
    execute format('create or replace function public.file_tables() returns text[] language sql immutable as %L', 'select ' || quote_literal((a || 'acct_files'::text)::text) || '::text[]'); end if;
  -- the engagement (it must be ended whatever the subscription), the office's own staff list and the log are written for a read-only company too
  foreach x in array array['acct_engagements', 'acct_client_users', 'acct_log', 'acct_file_by'] loop if not x = any(r) then r := r || x; end if; end loop;
  if r is distinct from public.ro_exempt() then
    execute format('create or replace function public.ro_exempt() returns text[] language sql immutable set search_path = public as %L', 'select ' || quote_literal(r::text) || '::text[]'); end if;
  execute format('drop trigger if exists aa_acct_files_guard on public.%I', t); execute format('create trigger aa_acct_files_guard before insert on public.%I for each row execute function public.acct_files_guard()', t);
  execute format('drop trigger if exists acct_files_by on public.%I', t); execute format('create trigger acct_files_by after insert on public.%I for each row execute function public.acct_files_by()', t);
  execute format('drop trigger if exists aa_file_size on public.%I', t); execute format('create trigger aa_file_size before insert or update of data, size, path on public.%I for each row execute function public.file_size_guard()', t);
  execute format('drop trigger if exists ab_file_type on public.%I', t); execute format('create trigger ab_file_type before insert or update of file_name, mime, data on public.%I for each row execute function public.file_type_guard(''file_name'', ''mime'', ''data'')', t);
  execute format('drop trigger if exists files_quota on public.%I', t); execute format('create trigger files_quota before insert or update of data on public.%I for each row execute function public.files_quota_guard()', t);
  execute format('drop trigger if exists zz_file_path_guard on public.%I', t); execute format('create trigger zz_file_path_guard before insert or update of path on public.%I for each row execute function public.file_path_guard()', t);
  execute format('drop trigger if exists file_trash on public.%I', t); execute format('create trigger file_trash after delete on public.%I for each row when (old.path is not null) execute function public.file_trash_add()', t);
  foreach x in array array['acct_requests', 'acct_messages', 'acct_files'] loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', x); execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', x); end loop;
  foreach x in array array['acct_engagements', 'acct_requests'] loop
    execute format('drop trigger if exists %I on public.%I', 'audit_' || x, x); execute format('create trigger %I after insert or delete or update on public.%I for each row execute function public.audit_trigger()', 'audit_' || x, x); end loop;
  foreach x in array array['acct_engagements', 'acct_client_users', 'acct_requests', 'acct_messages', 'acct_files', 'acct_log', 'acct_file_by'] loop
    execute format('alter table public.%I enable row level security', x); execute format('revoke all on public.%I from public, anon, authenticated', x);
    execute format('drop policy if exists %I on public.%I', x || '_co', x);
    if x not in ('acct_client_users', 'acct_file_by') then   -- the company reads its own; the office reads through the functions, files aside
      execute format('create policy %I on public.%I for select to authenticated using (company_id in (select public.acct_cos()))', x || '_co', x); execute format('grant select on public.%I to authenticated', x); end if;
  end loop;
end $$;
drop policy if exists acct_files_firm on public.acct_files; drop policy if exists acct_files_add on public.acct_files; drop policy if exists person_open on public.acct_files;
create policy acct_files_firm on public.acct_files for select to authenticated using (id in (select public.my_acct_file_ids()) or (created_by = (select auth.uid()) and engagement_id in (select public.my_acct_eng_ids())));
create policy acct_files_add on public.acct_files for insert to authenticated with check (company_id in (select public.acct_cos()) or engagement_id in (select public.my_acct_eng_ids()));
create policy person_open on public.acct_files as restrictive for all to authenticated using ((select public.aal_ok()) and company_id not in (select public.shut_cos())) with check ((select public.aal_ok()) and company_id not in (select public.shut_cos()));
grant insert on public.acct_files to authenticated;
select public.zz_p380('company_files_bytes', 'union all select company_id, size from public.law_firm_files', 'union all select company_id, size from public.law_firm_files union all select company_id, size from public.acct_files');
select public.zz_p380('file_max_bytes', 'when ''law_firm_files'' then 15728640', 'when ''law_firm_files'' then 15728640 when ''acct_files'' then 15728640');

/* ================= 8. the deposit date among the filing dates; the Waad team's counts; the mail kind ================= */
-- art. 17/2: the statements are deposited within six months of the end of the financial year; only for who said it is such a company
select public.zz_p380('filing_calendar_core', 'if exists(select 1 from public.wht_records w where', 'if c.fs_deposit and (fy_end + interval ''6 months'')::date >= td then
    out := out || jsonb_build_array(jsonb_build_object(''kind'', ''deposit'', ''year_end'', fy_end, ''due'', (fy_end + interval ''6 months'')::date, ''days'', (fy_end + interval ''6 months'')::date - td));
  end if;
  if exists(select 1 from public.wht_records w where');
alter table public.filing_reminders drop constraint if exists filing_reminders_kind_check;
alter table public.filing_reminders add constraint filing_reminders_kind_check check (kind in ('vat', 'zakat', 'wht', 'deposit'));
do $$
declare d text := (select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.mail_outbox'::regclass and conname = 'mail_outbox_kind_check'); k text[];
begin
  if d not like '%acctreq%' then
    k := array(select distinct m[1] from regexp_matches(substring(d from '\{([^}]*)\}'), '([a-z_]+)', 'g') m) || 'acctreq'::text;
    if cardinality(k) < 10 then raise exception '0380: mail kinds'; end if;
    alter table public.mail_outbox drop constraint mail_outbox_kind_check;
    execute format('alter table public.mail_outbox add constraint mail_outbox_kind_check check (kind = any (%L::text[]))', k);
  end if;
end $$;
select public.zz_p380('platform_law_firms', '''users'', (select count(*) from public.law_firm_users u', '''linked'', exists(select 1 from public.law_firm_invites i where i.firm_id = f.id and i.used_at is not null), ''clients'', (select count(*) from public.acct_engagements g where g.firm_id = f.id and g.status = ''active'' and g.ends_on >= public.riyadh_today()),
        ''asked'', (select count(*) from public.acct_engagements g where g.firm_id = f.id and g.status = ''sent''), ''books_n'', (select count(*) from public.acct_engagements g where g.firm_id = f.id and g.accepted_at is not null and g.role = ''books''),
        ''audit_n'', (select count(*) from public.acct_engagements g where g.firm_id = f.id and g.accepted_at is not null and g.role = ''audit''), ''users'', (select count(*) from public.law_firm_users u');

/* ================= 9. grants ================= */
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('acct_open_ids', 'acct_lic', 'acct_words', 'acct_business', 'acct_pay_words', 'acct_people_acc', 'acct_files_by', 'office_hold', 'law_firm_moved', 'acct_eng_guard', 'acct_side', 'acct_firm_need', 'acct_co_need', 'acct_name', 'acct_note', 'acct_mail', 'audit_rows',
      'acct_people_src', 'acct_clean', 'acct_journal', 'acct_user_off', 'acct_files_guard') loop
    execute format('revoke all on function %s from public, anon, authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('acct_cos', 'my_acct_eng_ids', 'my_acct_file_ids', 'acct_offices', 'acct_engage', 'acct_approve', 'acct_end', 'acct_extend',
      'acct_company', 'acct_waiting', 'acct_deposit_set', 'acct_size', 'acct_read', 'acct_clients', 'acct_decide', 'acct_assign', 'acct_room', 'acct_say', 'acct_req_add', 'acct_req_send', 'acct_req_decide', 'acct_propose', 'acct_file_open', 'acct_file_delete', 'law_request_resume', 'law_firm_held') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop;
end $$;
drop function public.zz_p380(text, text, text);
notify pgrst, 'reload schema';
