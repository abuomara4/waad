-- 0240: the law firms' portal (owner's decision 2026-12-10). A partner firm signs in like company staff: on Waad's sign-in page it
-- enters its FIRM CODE (L + 6 characters) and each lawyer signs in with a username and password; the portal opens instead of a
-- company. Accounts are internal addresses <username>.<firm code>@firm.waad.app (never mailed), made with the same one-time
-- prepare / claim proof as staff logins (0186), so nobody can take an address over early. When the Waad team approves a firm it
-- gets its code and a set-up link by e-mail; the firm's manager makes the first account there and adds the lawyers.
-- Once a firm has an account, the e-mailed request link (0239) only points to the portal: the request opens after signing in
-- (a forwarded e-mail no longer opens it). Every opening of a request by a lawyer is logged (Advocacy regulation art. 19/1-b).

alter table public.law_firms add column if not exists code text;
update public.law_firms set code = 'L' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6)) where code is null;
alter table public.law_firms alter column code set default 'L' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6));
alter table public.law_firms alter column code set not null;
do $$ begin
  alter table public.law_firms add constraint law_firms_code_key unique (code);
exception when duplicate_table or duplicate_object then null; end $$;
alter table public.law_firms drop constraint if exists law_firms_code_check;
alter table public.law_firms add constraint law_firms_code_check check (code ~ '^L[A-Z0-9]{6}$');

create table if not exists public.law_firm_users (
  user_id uuid primary key references auth.users(id) on delete cascade,
  firm_id uuid not null references public.law_firms(id) on delete cascade,
  username text not null check (username ~ '^[a-z0-9_-]{2,30}$'),
  name text not null check (length(btrim(name)) between 2 and 150),
  role text not null default 'lawyer' check (role in ('manager','lawyer')),
  active boolean not null default true,
  must_change_password boolean not null default false,
  created_at timestamptz not null default now(),
  unique (firm_id, username)
);
create table if not exists public.law_firm_intents (   -- the one-time proof between preparing an account and linking it (10 minutes)
  email text primary key,
  firm_id uuid not null references public.law_firms(id) on delete cascade,
  username text not null, name text not null, role text not null, must_change boolean not null default true,
  invite_token text,
  nonce text not null,
  expires_at timestamptz not null default now() + interval '10 minutes'
);
create table if not exists public.law_firm_invites (   -- the set-up link e-mailed when a firm is approved (14 days, once)
  token text primary key,
  firm_id uuid not null references public.law_firms(id) on delete cascade,
  expires_at timestamptz not null default now() + interval '14 days',
  used_at timestamptz
);
create table if not exists public.law_firm_views (   -- which lawyer opened which request, when
  id bigint generated always as identity primary key,
  request_id uuid not null references public.law_firm_requests(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  at timestamptz not null default now()
);
alter table public.law_firm_requests add column if not exists assigned_to uuid references auth.users(id) on delete set null;
create index if not exists law_firm_users_firm on public.law_firm_users(firm_id);
create index if not exists law_firm_intents_firm on public.law_firm_intents(firm_id);
create index if not exists law_firm_invites_firm on public.law_firm_invites(firm_id);
create index if not exists law_firm_views_r on public.law_firm_views(request_id, at);
create index if not exists law_firm_views_u on public.law_firm_views(user_id);
create index if not exists law_firm_requests_assigned on public.law_firm_requests(assigned_to);
alter table public.law_firm_users enable row level security;
alter table public.law_firm_intents enable row level security;
alter table public.law_firm_invites enable row level security;
alter table public.law_firm_views enable row level security;
revoke all on public.law_firm_users, public.law_firm_intents, public.law_firm_invites, public.law_firm_views from public, anon, authenticated;

-- an invitation e-mail has no company
alter table public.mail_outbox alter column company_id drop not null;
alter table public.mail_outbox drop constraint if exists mail_outbox_kind_check;
alter table public.mail_outbox add constraint mail_outbox_kind_check check (kind in ('csign','board','lawfirm','lawco','lawinvite'));

create or replace function public.firm_email(p_username text, p_code text) returns text
language sql immutable set search_path = public as $$ select lower(btrim(p_username)) || '.' || lower(btrim(p_code)) || '@firm.waad.app' $$;
-- the signed-in lawyer (active), or nothing
create or replace function public.my_firm_user() returns public.law_firm_users
language sql stable security definer set search_path = public as $$
  select u.* from public.law_firm_users u join public.law_firms f on f.id = u.firm_id where u.user_id = (select auth.uid()) and u.active and f.active
$$;
revoke all on function public.firm_email(text, text), public.my_firm_user() from public, anon, authenticated;

/* ---------- sign-in ---------- */
create or replace function public.law_firm_by_code(p_code text) returns text
language sql stable security definer set search_path = public as $$
  select name from public.law_firms where active and code = upper(btrim(coalesce(p_code, '')))
$$;

/* ---------- accounts: the set-up link (anon) and the manager adding lawyers ---------- */
create or replace function public.law_firm_setup_view(p_token text) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('firm', f.name, 'code', f.code, 'done', exists(select 1 from public.law_firm_users u where u.firm_id = f.id))
    from public.law_firm_invites i join public.law_firms f on f.id = i.firm_id
   where i.token = p_token and i.used_at is null and i.expires_at > now() and f.active
$$;
create or replace function public.law_firm_intent(p_firm uuid, p_username text, p_name text, p_role text, p_must_change boolean, p_invite text) returns text
language plpgsql security definer set search_path = public as $$
declare f public.law_firms; em text; old uuid; n text := encode(gen_random_bytes(16), 'hex'); un text := lower(btrim(coalesce(p_username, '')));
begin
  select * into f from public.law_firms where id = p_firm;
  if un !~ '^[a-z0-9_-]{2,30}$' then raise exception 'اسم المستخدم بحروف إنجليزية صغيرة وأرقام (2 إلى 30)'; end if;
  if length(btrim(coalesce(p_name, ''))) < 2 then raise exception 'اكتب الاسم'; end if;
  if exists(select 1 from public.law_firm_users where firm_id = p_firm and username = un) then raise exception 'اسم المستخدم مستخدم في مكتبكم'; end if;
  em := public.firm_email(un, f.code);
  select id into old from auth.users where lower(email) = em;
  if old is not null then   -- an address nobody linked (made outside this screen, or an interrupted attempt): it goes, with its sessions
    if exists(select 1 from public.law_firm_users where user_id = old) or exists(select 1 from public.members where user_id = old) then raise exception 'الحساب مرتبط مسبقا'; end if;
    delete from auth.users where id = old;
  end if;
  delete from public.law_firm_intents where expires_at < now();
  insert into public.law_firm_intents(email, firm_id, username, name, role, must_change, invite_token, nonce) values (em, p_firm, un, btrim(p_name), p_role, p_must_change, p_invite, n)
  on conflict (email) do update set firm_id = excluded.firm_id, username = excluded.username, name = excluded.name, role = excluded.role, must_change = excluded.must_change,
    invite_token = excluded.invite_token, nonce = excluded.nonce, expires_at = now() + interval '10 minutes';
  return n;
end $$;
revoke all on function public.law_firm_intent(uuid, text, text, text, boolean, text) from public, anon, authenticated;

-- the firm's manager makes the first account from the set-up link
create or replace function public.law_firm_setup_prepare(p_token text, p_username text, p_name text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare i public.law_firm_invites; f public.law_firms;
begin
  select * into i from public.law_firm_invites where token = p_token and used_at is null and expires_at > now();
  if not found then raise exception 'رابط الإعداد غير صالح أو انتهى، اطلب رابطا جديدا من وعد'; end if;
  select * into f from public.law_firms where id = i.firm_id and active;
  if not found then raise exception 'المكتب غير متاح'; end if;
  return jsonb_build_object('nonce', public.law_firm_intent(f.id, p_username, p_name, 'manager', false, p_token), 'email', public.firm_email(p_username, f.code), 'code', f.code);
end $$;
-- the manager adds a lawyer (a temporary password the lawyer changes at first sign-in)
create or replace function public.law_firm_user_prepare(p_username text, p_name text, p_role text default 'lawyer') returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.law_firm_users := public.my_firm_user(); f public.law_firms;
begin
  if me.user_id is null or me.role <> 'manager' then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_role not in ('manager','lawyer') then raise exception 'دور غير معروف'; end if;
  if (select count(*) from public.law_firm_users where firm_id = me.firm_id) >= 50 then raise exception 'الحد 50 حسابا للمكتب'; end if;
  select * into f from public.law_firms where id = me.firm_id;
  return jsonb_build_object('nonce', public.law_firm_intent(f.id, p_username, p_name, p_role, true, null), 'email', public.firm_email(p_username, f.code));
end $$;
-- the new account proves itself with the one-time code, using its own token; only then is it linked to the firm
create or replace function public.law_firm_user_claim(p_nonce text) returns void
language plpgsql security definer set search_path = public as $$
declare x public.law_firm_intents; em text := (select lower(email) from auth.users where id = auth.uid());
begin
  if auth.uid() is null or coalesce(p_nonce, '') !~ '^[0-9a-f]{32}$' then raise exception 'غير مصرح' using errcode = '42501'; end if;
  delete from public.law_firm_intents where email = em and nonce = p_nonce and expires_at > now() returning * into x;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if x.invite_token is not null then
    update public.law_firm_invites set used_at = now() where token = x.invite_token and used_at is null and expires_at > now();
    if not found then raise exception 'رابط الإعداد غير صالح أو انتهى'; end if;
  end if;
  insert into public.law_firm_users(user_id, firm_id, username, name, role, must_change_password) values (auth.uid(), x.firm_id, x.username, x.name, x.role, x.must_change);
end $$;

/* ---------- the portal ---------- */
create or replace function public.law_firm_me() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me public.law_firm_users := public.my_firm_user(); f public.law_firms;
begin
  if me.user_id is null then return null; end if;
  select * into f from public.law_firms where id = me.firm_id;
  return jsonb_build_object('firm_id', f.id, 'firm', f.name, 'code', f.code, 'license_no', f.license_no, 'city', f.city, 'about', f.about, 'specialties', f.specialties,
    'phone', f.phone, 'website', f.website, 'name', me.name, 'username', me.username, 'role', me.role, 'must_change', me.must_change_password);
end $$;
create or replace function public.law_firm_inbox() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me public.law_firm_users := public.my_firm_user();
begin
  if me.user_id is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'company', c.name, 'subject', r.subject, 'status', r.status, 'created_at', r.created_at,
      'assigned_to', r.assigned_to, 'assignee', (select u.name from public.law_firm_users u where u.user_id = r.assigned_to),
      'last', (select max(m.created_at) from public.law_firm_messages m where m.request_id = r.id),
      'waiting', coalesce((select m.side = 'company' from public.law_firm_messages m where m.request_id = r.id order by m.created_at desc limit 1), r.status = 'sent'))
      order by r.created_at desc)
    from public.law_firm_requests r join public.companies c on c.id = r.company_id
   where r.firm_id = me.firm_id and (me.role = 'manager' or r.assigned_to is null or r.assigned_to = me.user_id)), '[]');
end $$;
create or replace function public.law_firm_request_open(p_request uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.law_firm_users := public.my_firm_user(); r public.law_firm_requests; c record;
begin
  select * into r from public.law_firm_requests where id = p_request;
  if me.user_id is null or not found or r.firm_id <> me.firm_id or (me.role <> 'manager' and r.assigned_to is not null and r.assigned_to <> me.user_id) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.law_firm_views(request_id, user_id) values (r.id, me.user_id);
  if r.share_case and r.case_id is not null then
    select k.no, k.title, k.kind, k.our_role, k.opponent, k.court, k.case_no, k.claim_amount, k.status into c from public.legal_cases k where k.id = r.case_id;
  end if;
  return jsonb_build_object('id', r.id, 'company', (select name from public.companies where id = r.company_id), 'subject', r.subject, 'details', r.details,
    'contact_name', r.contact_name, 'contact_phone', r.contact_phone, 'contact_email', r.contact_email, 'status', r.status, 'created_at', r.created_at,
    'assigned_to', r.assigned_to, 'case', case when c is not null then to_jsonb(c) end,
    'messages', coalesce((select jsonb_agg(jsonb_build_object('side', m.side, 'author', m.author, 'body', m.body, 'at', m.created_at) order by m.created_at)
                            from public.law_firm_messages m where m.request_id = r.id), '[]'),
    'views', case when me.role = 'manager' then coalesce((select jsonb_agg(jsonb_build_object('name', u.name, 'at', v.at) order by v.at desc)
                            from (select * from public.law_firm_views v where v.request_id = r.id order by v.at desc limit 30) v join public.law_firm_users u on u.user_id = v.user_id), '[]') end);
end $$;

-- a reply from the firm (link or portal): one body for both
create or replace function public.law_firm_reply_do(r public.law_firm_requests, p_body text, p_decision text, p_author text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if r.status in ('closed','declined') then raise exception 'الطلب مغلق'; end if;
  if p_decision is not null then
    if p_decision not in ('accepted','declined') then raise exception 'قرار غير معروف'; end if;
    update public.law_firm_requests set status = p_decision, answered_at = now() where id = r.id;
  end if;
  if nullif(btrim(coalesce(p_body, '')), '') is not null then
    if (select count(*) from public.law_firm_messages where request_id = r.id and side = 'firm' and created_at > now() - interval '1 hour') >= 30 then raise exception 'رسائل كثيرة، حاول لاحقا'; end if;
    insert into public.law_firm_messages(request_id, company_id, side, author, body)
    values (r.id, r.company_id, 'firm', coalesce(nullif(btrim(coalesce(p_author, '')), ''), (select name from public.law_firms where id = r.firm_id)), btrim(p_body));
  elsif p_decision is null then raise exception 'اكتب الرد';
  end if;
  if r.contact_email is not null and not exists(select 1 from public.mail_outbox where ref_id = r.id and kind = 'lawco' and status = 'queued') then
    insert into public.mail_outbox(company_id, kind, to_email, ref_id, payload)
    values (r.company_id, 'lawco', r.contact_email, r.id, jsonb_build_object('firm', (select name from public.law_firms where id = r.firm_id), 'subject', r.subject,
            'name', r.contact_name, 'decision', p_decision));
  end if;
end $$;
revoke all on function public.law_firm_reply_do(public.law_firm_requests, text, text, text) from public, anon, authenticated;

create or replace function public.law_firm_reply(p_request uuid, p_body text default null, p_decision text default null) returns void
language plpgsql security definer set search_path = public as $$
declare me public.law_firm_users := public.my_firm_user(); r public.law_firm_requests;
begin
  select * into r from public.law_firm_requests where id = p_request for update;
  if me.user_id is null or not found or r.firm_id <> me.firm_id or (me.role <> 'manager' and r.assigned_to is not null and r.assigned_to <> me.user_id) then
    raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_decision is not null and me.role <> 'manager' and r.assigned_to is distinct from me.user_id then raise exception 'قبول الطلب أو الاعتذار عنه لمدير المكتب أو المحامي المكلف'; end if;
  perform public.law_firm_reply_do(r, p_body, p_decision, me.name);
  if p_decision = 'accepted' and r.assigned_to is null and me.role = 'lawyer' then update public.law_firm_requests set assigned_to = me.user_id where id = r.id; end if;
end $$;
create or replace function public.law_firm_assign(p_request uuid, p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
declare me public.law_firm_users := public.my_firm_user();
begin
  if me.user_id is null or me.role <> 'manager' then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_user is not null and not exists(select 1 from public.law_firm_users where user_id = p_user and firm_id = me.firm_id and active) then raise exception 'المحامي ليس في مكتبكم'; end if;
  update public.law_firm_requests set assigned_to = p_user where id = p_request and firm_id = me.firm_id;
  if not found then raise exception 'الطلب غير موجود'; end if;
end $$;
create or replace function public.law_firm_team() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me public.law_firm_users := public.my_firm_user();
begin
  if me.user_id is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('user_id', u.user_id, 'name', u.name, 'username', u.username, 'role', u.role, 'active', u.active,
      'mfa', exists(select 1 from auth.mfa_factors m where m.user_id = u.user_id and m.status = 'verified'),
      'last_in', (select a.last_sign_in_at from auth.users a where a.id = u.user_id)) order by u.created_at) from public.law_firm_users u where u.firm_id = me.firm_id), '[]');
end $$;
create or replace function public.law_firm_user_set(p_user uuid, p_active boolean default null, p_password text default null) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare me public.law_firm_users := public.my_firm_user(); u public.law_firm_users;
begin
  select * into u from public.law_firm_users where user_id = p_user;
  if me.user_id is null or me.role <> 'manager' or not found or u.firm_id <> me.firm_id then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if u.user_id = me.user_id then raise exception 'غيّر بياناتك من حسابك'; end if;
  if p_active is not null then
    update public.law_firm_users set active = p_active where user_id = u.user_id;
    if not p_active then update public.law_firm_requests set assigned_to = null where assigned_to = u.user_id and status in ('sent','accepted'); end if;
  end if;
  if p_password is not null then
    if length(p_password) < 8 then raise exception 'كلمة المرور 8 أحرف على الأقل'; end if;
    update auth.users set encrypted_password = crypt(p_password, gen_salt('bf')) where id = u.user_id;
    update public.law_firm_users set must_change_password = true where user_id = u.user_id;
  end if;
end $$;
create or replace function public.law_firm_profile_set(p_about text, p_specialties text[], p_phone text, p_website text) returns void
language plpgsql security definer set search_path = public as $$
declare me public.law_firm_users := public.my_firm_user();
begin
  if me.user_id is null or me.role <> 'manager' then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.law_firms set about = nullif(btrim(coalesce(p_about, '')), ''),
    specialties = array(select left(btrim(x), 60) from unnest(coalesce(p_specialties, '{}')) x where btrim(x) <> '' limit 12),
    phone = nullif(btrim(coalesce(p_phone, '')), ''), website = nullif(btrim(coalesce(p_website, '')), '') where id = me.firm_id;
end $$;

create or replace function public.password_changed() returns void
language sql security definer set search_path = public as $$
  update public.members set must_change_password = false where user_id = auth.uid();
  update public.platform_admins set must_change_password = false where user_id = auth.uid();
  update public.law_firm_users set must_change_password = false where user_id = auth.uid();
$$;

/* ---------- the e-mailed link once the firm has accounts: it only points to the portal ---------- */
create or replace function public.law_portal_view(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r public.law_firm_requests; c record; f public.law_firms;
begin
  select q.* into r from public.law_firm_links l join public.law_firm_requests q on q.id = l.request_id where l.token = p_token;
  if not found or length(coalesce(p_token, '')) <> 64 then return null; end if;
  select * into f from public.law_firms where id = r.firm_id;
  if exists(select 1 from public.law_firm_users u where u.firm_id = f.id and u.active) then
    return jsonb_build_object('login', true, 'firm', f.name, 'code', f.code, 'request', r.id);
  end if;
  if r.share_case and r.case_id is not null then
    select k.no, k.title, k.kind, k.our_role, k.opponent, k.court, k.case_no, k.claim_amount, k.status into c from public.legal_cases k where k.id = r.case_id;
  end if;
  return jsonb_build_object('company', (select name from public.companies where id = r.company_id), 'firm', f.name,
    'subject', r.subject, 'details', r.details, 'contact_name', r.contact_name, 'contact_phone', r.contact_phone, 'contact_email', r.contact_email,
    'status', r.status, 'created_at', r.created_at, 'case', case when c is not null then to_jsonb(c) end,
    'messages', coalesce((select jsonb_agg(jsonb_build_object('side', m.side, 'author', m.author, 'body', m.body, 'at', m.created_at) order by m.created_at)
                            from public.law_firm_messages m where m.request_id = r.id), '[]'));
end $$;
create or replace function public.law_portal_reply(p_token text, p_body text default null, p_decision text default null, p_author text default null) returns void
language plpgsql security definer set search_path = public as $$
declare r public.law_firm_requests;
begin
  select q.* into r from public.law_firm_links l join public.law_firm_requests q on q.id = l.request_id where l.token = p_token for update of q;
  if not found then raise exception 'الرابط غير صالح'; end if;
  if exists(select 1 from public.law_firm_users u where u.firm_id = r.firm_id and u.active) then raise exception 'ادخل بوابة المكاتب برمز مكتبكم للرد'; end if;
  perform public.law_firm_reply_do(r, p_body, p_decision, p_author);
end $$;

/* ---------- the Waad team: the firm's code and its set-up link ---------- */
create or replace function public.platform_law_firm_invite(p_firm uuid) returns void
language plpgsql security definer set search_path = public as $$
declare f public.law_firms; t text := encode(gen_random_bytes(32), 'hex');
begin
  perform public.platform_need('subs');
  select * into f from public.law_firms where id = p_firm and active;
  if not found then raise exception 'المكتب غير موجود أو موقوف'; end if;
  update public.law_firm_invites set expires_at = least(expires_at, now()) where firm_id = f.id and used_at is null;
  insert into public.law_firm_invites(token, firm_id) values (t, f.id);
  insert into public.mail_outbox(company_id, kind, to_email, ref_id, payload)
  values (null, 'lawinvite', f.email, f.id, jsonb_build_object('token', t, 'firm', f.name, 'code', f.code,
          'again', exists(select 1 from public.law_firm_users u where u.firm_id = f.id)));
end $$;
-- a new firm is invited at once
create or replace function public.platform_law_firm_save(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid; isnew boolean := v is null;
begin
  perform public.platform_need('subs');
  if v is null then
    insert into public.law_firms(name, name_en, license_no, city, specialties, about, email, phone, website, active)
    values (btrim(p->>'name'), nullif(btrim(coalesce(p->>'name_en', '')), ''), btrim(p->>'license_no'), nullif(btrim(coalesce(p->>'city', '')), ''),
            coalesce(array(select jsonb_array_elements_text(p->'specialties')), '{}'), nullif(btrim(coalesce(p->>'about', '')), ''), btrim(p->>'email'),
            nullif(btrim(coalesce(p->>'phone', '')), ''), nullif(btrim(coalesce(p->>'website', '')), ''), coalesce((p->>'active')::boolean, true))
    returning id into v;
  else
    update public.law_firms set name = btrim(p->>'name'), name_en = nullif(btrim(coalesce(p->>'name_en', '')), ''), license_no = btrim(p->>'license_no'),
      city = nullif(btrim(coalesce(p->>'city', '')), ''), specialties = coalesce(array(select jsonb_array_elements_text(p->'specialties')), '{}'),
      about = nullif(btrim(coalesce(p->>'about', '')), ''), email = btrim(p->>'email'), phone = nullif(btrim(coalesce(p->>'phone', '')), ''),
      website = nullif(btrim(coalesce(p->>'website', '')), ''), active = coalesce((p->>'active')::boolean, active)
     where id = v;
    if not found then raise exception 'المكتب غير موجود'; end if;
  end if;
  if nullif(p->>'application_id', '') is not null then
    update public.law_firm_applications set status = 'approved', firm_id = v, decided_at = now() where id = (p->>'application_id')::uuid;
  end if;
  if isnew and coalesce((p->>'active')::boolean, true) then perform public.platform_law_firm_invite(v); end if;
  return v;
end $$;
create or replace function public.platform_law_firms() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_platform_admin() then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'firms', coalesce((select jsonb_agg(to_jsonb(f) || jsonb_build_object(
        'requests', (select count(*) from public.law_firm_requests r where r.firm_id = f.id),
        'accepted', (select count(*) from public.law_firm_requests r where r.firm_id = f.id and (r.status = 'accepted' or (r.status = 'closed' and r.answered_at is not null))),
        'month', (select count(*) from public.law_firm_requests r where r.firm_id = f.id and r.created_at >= date_trunc('month', now())),
        'rating', (select round(avg(r.rating)::numeric, 1) from public.law_firm_requests r where r.firm_id = f.id and r.rating is not null),
        'users', (select count(*) from public.law_firm_users u where u.firm_id = f.id and u.active),
        'invited', (select max(i.expires_at) - interval '14 days' from public.law_firm_invites i where i.firm_id = f.id)) order by f.name) from public.law_firms f), '[]'),
    'applications', coalesce((select jsonb_agg(to_jsonb(a) order by a.created_at desc) from public.law_firm_applications a), '[]'));
end $$;

revoke all on function public.law_firm_by_code(text), public.law_firm_setup_view(text), public.law_firm_setup_prepare(text, text, text) from public;
grant execute on function public.law_firm_by_code(text), public.law_firm_setup_view(text), public.law_firm_setup_prepare(text, text, text) to anon, authenticated;
revoke all on function public.law_firm_user_prepare(text, text, text), public.law_firm_user_claim(text), public.law_firm_me(), public.law_firm_inbox(),
  public.law_firm_request_open(uuid), public.law_firm_reply(uuid, text, text), public.law_firm_assign(uuid, uuid), public.law_firm_team(),
  public.law_firm_user_set(uuid, boolean, text), public.law_firm_profile_set(text, text[], text, text), public.platform_law_firm_invite(uuid) from public, anon;
grant execute on function public.law_firm_user_prepare(text, text, text), public.law_firm_user_claim(text), public.law_firm_me(), public.law_firm_inbox(),
  public.law_firm_request_open(uuid), public.law_firm_reply(uuid, text, text), public.law_firm_assign(uuid, uuid), public.law_firm_team(),
  public.law_firm_user_set(uuid, boolean, text), public.law_firm_profile_set(text, text[], text, text), public.platform_law_firm_invite(uuid) to authenticated;
notify pgrst, 'reload schema';
