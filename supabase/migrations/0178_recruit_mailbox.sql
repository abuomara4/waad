-- 0178: CVs straight from the company's recruitment e-mail (owner's request). The company connects ITS OWN mailbox once
-- (an address it uses for applications, e.g. jobs@company.com) with an app password; every 10 minutes the notify job
-- (.github/scripts/recruit_mail.py) reads it READ-ONLY over IMAP/TLS: only messages carrying a CV (PDF, Word, picture) are taken;
-- nothing is deleted, sent, moved or marked as read. A message whose subject names an open opening becomes a candidate of that opening
-- with the CV attached; any other goes to «تقديمات البريد» for HR to assign or dismiss.
-- The app password lives in recruit_mailbox_secrets: no grants and no policies, so no screen, API call or export can read it — only the
-- job (database owner). Switching the link off deletes it. Microsoft 365 / Outlook.com accept no app passwords for IMAP (Microsoft
-- turned basic authentication off), so they are not offered here.

create table if not exists public.recruit_mailboxes (
  company_id uuid primary key references public.companies(id) on delete cascade,
  email text not null check (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' and length(email) <= 200),
  host text not null check (host ~ '^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$' and length(host) <= 120),
  port int not null default 993 check (port = 993),   -- IMAP over TLS only
  username text not null check (length(username) between 3 and 200),
  enabled boolean not null default true,
  since date not null default current_date,           -- messages from this day on (the week before the link on the first run)
  last_check_at timestamptz, last_status text check (last_status in ('ok', 'auth', 'connect', 'error')),
  last_count int not null default 0, total int not null default 0,
  updated_by uuid default auth.uid(), updated_at timestamptz not null default now()
);
alter table public.recruit_mailboxes enable row level security;
create policy recruit_mailboxes_read on public.recruit_mailboxes for select to authenticated
  using (public.has_role(company_id, array['owner','admin','hr']) or public.fin_can(company_id, 'hr_recruit'));
revoke insert, update, delete on public.recruit_mailboxes from anon, authenticated;

create table if not exists public.recruit_mailbox_secrets (
  company_id uuid primary key references public.companies(id) on delete cascade,
  secret text not null check (length(secret) between 4 and 200)
);
alter table public.recruit_mailbox_secrets enable row level security;
revoke all on public.recruit_mailbox_secrets from public, anon, authenticated;

-- every message already looked at (so a CV is taken once); kept 90 days
create table if not exists public.recruit_mail_seen (
  company_id uuid not null references public.companies(id) on delete cascade,
  k text not null check (length(k) <= 400), at timestamptz not null default now(),
  primary key (company_id, k)
);
alter table public.recruit_mail_seen enable row level security;
revoke all on public.recruit_mail_seen from public, anon, authenticated;

-- applications that named no open opening, waiting for HR
create table if not exists public.mail_applications (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  from_name text, from_email text, phone text, subject text, received_at timestamptz,
  file_name text not null check (length(file_name) between 1 and 200),
  mime text not null check (mime in ('application/pdf','image/jpeg','image/png','image/webp','application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document')),
  size int not null check (size between 1 and 3145728),
  data text,                                           -- cleared once assigned (moved to candidate_files) or dismissed
  status text not null default 'new' check (status in ('new', 'assigned', 'dismissed')),
  candidate_id uuid references public.candidates(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists mail_applications_company on public.mail_applications(company_id, status);
create index if not exists mail_applications_candidate on public.mail_applications(candidate_id);
alter table public.mail_applications enable row level security;
create policy mail_applications_read on public.mail_applications for select to authenticated
  using (public.has_role(company_id, array['owner','admin','hr']) or public.fin_can(company_id, 'hr_recruit'));
revoke insert, update, delete on public.mail_applications from anon, authenticated;

create or replace function public.recruit_can(p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.has_role(p_company, array['owner','admin','hr']) or public.fin_can(p_company, 'hr_recruit')
$$;
revoke all on function public.recruit_can(uuid) from public, anon;

-- connect (or change) the mailbox; a blank password keeps the one already saved
create or replace function public.recruit_mailbox_set(p_company uuid, p_email text, p_host text, p_username text, p_password text) returns void
language plpgsql security definer set search_path = public as $$
declare had boolean;
begin
  if not public.recruit_can(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_email is null or btrim(p_email) !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'البريد الإلكتروني غير صحيح'; end if;
  if lower(btrim(coalesce(p_host, ''))) ~ '(outlook|office365|hotmail|live)\.com$' then raise exception 'بريد مايكروسوفت لا يقبل كلمات مرور التطبيقات للقراءة، ولا يمكن ربطه بهذه الطريقة'; end if;
  had := exists(select 1 from public.recruit_mailbox_secrets where company_id = p_company);
  if not had and length(coalesce(p_password, '')) < 4 then raise exception 'أدخل كلمة مرور التطبيق'; end if;
  insert into public.recruit_mailboxes(company_id, email, host, username, enabled, since, last_status, last_check_at, updated_by, updated_at)
  values (p_company, lower(btrim(p_email)), lower(btrim(p_host)), btrim(coalesce(nullif(btrim(p_username), ''), p_email)), true, public.riyadh_today() - 7, null, null, (select auth.uid()), now())
  on conflict (company_id) do update set email = excluded.email, host = excluded.host, username = excluded.username, enabled = true,
    last_status = null, last_check_at = null, updated_by = excluded.updated_by, updated_at = now();
  if length(coalesce(p_password, '')) >= 4 then
    insert into public.recruit_mailbox_secrets(company_id, secret) values (p_company, regexp_replace(p_password, '\s', '', 'g'))
    on conflict (company_id) do update set secret = excluded.secret;
  end if;
end $$;
revoke all on function public.recruit_mailbox_set(uuid, text, text, text, text) from public, anon;
grant execute on function public.recruit_mailbox_set(uuid, text, text, text, text) to authenticated;

-- switch the link off: the password is deleted at once
create or replace function public.recruit_mailbox_off(p_company uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.recruit_can(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.recruit_mailboxes set enabled = false, updated_by = (select auth.uid()), updated_at = now() where company_id = p_company;
  delete from public.recruit_mailbox_secrets where company_id = p_company;
end $$;
revoke all on function public.recruit_mailbox_off(uuid) from public, anon;
grant execute on function public.recruit_mailbox_off(uuid) to authenticated;

-- ---- for the job only (database owner; never granted) ----
create or replace function public.recruit_mailboxes_due() returns table(company_id uuid, email text, host text, port int, username text, secret text, since date)
language sql stable security definer set search_path = public as $$
  select m.company_id, m.email, m.host, m.port, m.username, s.secret, greatest(m.since, public.riyadh_today() - 14)
    from public.recruit_mailboxes m join public.recruit_mailbox_secrets s on s.company_id = m.company_id
   where m.enabled and public.module_on(m.company_id, 'hr')   -- a live subscription with HR (module_on checks the status and end date)
$$;
revoke all on function public.recruit_mailboxes_due() from public, anon, authenticated;

create or replace function public.recruit_mailbox_result(p_company uuid, p_status text, p_count int) returns void
language sql security definer set search_path = public as $$
  update public.recruit_mailboxes set last_check_at = now(), last_status = p_status, last_count = coalesce(p_count, 0), total = total + coalesce(p_count, 0)
   where company_id = p_company;
  delete from public.recruit_mail_seen where company_id = p_company and at < now() - interval '90 days';
$$;
revoke all on function public.recruit_mailbox_result(uuid, text, int) from public, anon, authenticated;

-- a message looked at without a CV in it: remembered so it is not fetched again
create or replace function public.recruit_mail_skip(p_company uuid, p_key text) returns void
language sql security definer set search_path = public as $$
  insert into public.recruit_mail_seen(company_id, k) values (p_company, left(p_key, 400)) on conflict do nothing;
$$;
revoke all on function public.recruit_mail_skip(uuid, text) from public, anon, authenticated;

-- one CV from one message. Returns 'candidate' (subject named an open opening), 'attached' (same e-mail already a candidate there:
-- the file is added), 'inbox' (no opening named) or 'seen' (this message and file were taken before)
create or replace function public.mail_application_add(p_company uuid, p_key text, p_from_name text, p_from_email text, p_subject text, p_body text,
  p_file_name text, p_mime text, p_data text, p_received timestamptz) returns text
language plpgsql security definer set search_path = public as $$
declare k text := left(coalesce(p_key, '') || '|' || coalesce(p_file_name, ''), 400); op uuid; cid uuid; nm text; em text; ph text; subj text;
        sz int := (length(coalesce(p_data, '')) * 3 / 4)::int;
begin
  if p_mime is null or p_mime not in ('application/pdf','image/jpeg','image/png','image/webp','application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document')
     or sz < 1 or sz > 3145728 then return 'skipped'; end if;
  insert into public.recruit_mail_seen(company_id, k) values (p_company, k) on conflict do nothing;
  if not found then return 'seen'; end if;
  em := nullif(lower(btrim(coalesce(p_from_email, ''))), ''); if em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then em := null; end if;
  nm := left(btrim(regexp_replace(coalesce(p_from_name, ''), '["<>]', '', 'g')), 120);
  if length(nm) < 3 then nm := coalesce(split_part(em, '@', 1), ''); end if;
  if length(nm) < 3 then nm := 'مرشح من البريد'; end if;
  ph := substring(regexp_replace(translate(coalesce(p_subject, '') || ' ' || left(coalesce(p_body, ''), 4000), '٠١٢٣٤٥٦٧٨٩', '0123456789'), '[\s-]', '', 'g') from '(?:\+?966|0)5[0-9]{8}');
  subj := lower(coalesce(p_subject, ''));
  -- the opening named in the subject: the longest open title contained in it (Arabic letters compared loosely)
  select o.id into op from public.job_openings o
   where o.company_id = p_company and o.status = 'open' and length(btrim(o.title)) >= 3
     and translate(subj, U&'\0623\0625\0622\0649\0629', U&'\0627\0627\0627\064A\0647') like '%' || translate(lower(btrim(o.title)), U&'\0623\0625\0622\0649\0629', U&'\0627\0627\0627\064A\0647') || '%'
   order by length(o.title) desc limit 1;
  if op is not null then
    select id into cid from public.candidates where opening_id = op and em is not null and lower(email) = em limit 1;
    if cid is not null then
      insert into public.candidate_files(company_id, candidate_id, file_name, mime, size, data) values (p_company, cid, left(p_file_name, 120), p_mime, sz, p_data);
      return 'attached';
    end if;
    insert into public.candidates(company_id, opening_id, full_name, email, phone, stage, notes, source)
    values (p_company, op, nm, em, ph, 'applied', nullif(left('من البريد: ' || coalesce(p_subject, ''), 300), 'من البريد: '), 'email') returning id into cid;
    insert into public.candidate_files(company_id, candidate_id, file_name, mime, size, data) values (p_company, cid, left(p_file_name, 120), p_mime, sz, p_data);
    insert into public.mail_applications(company_id, from_name, from_email, phone, subject, received_at, file_name, mime, size, data, status, candidate_id)
    values (p_company, nm, em, ph, left(p_subject, 300), p_received, left(p_file_name, 120), p_mime, sz, null, 'assigned', cid);
    return 'candidate';
  end if;
  insert into public.mail_applications(company_id, from_name, from_email, phone, subject, received_at, file_name, mime, size, data)
  values (p_company, nm, em, ph, left(p_subject, 300), p_received, left(p_file_name, 120), p_mime, sz, p_data);
  return 'inbox';
end $$;
revoke all on function public.mail_application_add(uuid, text, text, text, text, text, text, text, text, timestamptz) from public, anon, authenticated;

-- HR: an inbox application becomes a candidate of the chosen opening (its CV moves with it)
create or replace function public.mail_application_assign(p_id uuid, p_opening uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare a public.mail_applications; o public.job_openings; cid uuid;
begin
  select * into a from public.mail_applications where id = p_id;
  if a.id is null or not public.recruit_can(a.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if a.status <> 'new' then raise exception 'سبق التعامل مع هذا التقديم'; end if;
  select * into o from public.job_openings where id = p_opening and company_id = a.company_id;
  if o.id is null then raise exception 'الوظيفة غير موجودة'; end if;
  insert into public.candidates(company_id, opening_id, full_name, email, phone, stage, notes, source)
  values (a.company_id, o.id, coalesce(nullif(a.from_name, ''), 'مرشح من البريد'), a.from_email, a.phone, 'applied', nullif(left('من البريد: ' || coalesce(a.subject, ''), 300), 'من البريد: '), 'email')
  returning id into cid;
  insert into public.candidate_files(company_id, candidate_id, file_name, mime, size, data) values (a.company_id, cid, a.file_name, a.mime, a.size, a.data);
  update public.mail_applications set status = 'assigned', candidate_id = cid, data = null where id = p_id;
  return cid;
end $$;
revoke all on function public.mail_application_assign(uuid, uuid) from public, anon;
grant execute on function public.mail_application_assign(uuid, uuid) to authenticated;

-- HR: not an application (or not wanted): the file is deleted, the line kept as «dismissed»
create or replace function public.mail_application_dismiss(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a public.mail_applications;
begin
  select * into a from public.mail_applications where id = p_id;
  if a.id is null or not public.recruit_can(a.company_id) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.mail_applications set status = 'dismissed', data = null where id = p_id and status = 'new';
end $$;
revoke all on function public.mail_application_dismiss(uuid) from public, anon;
grant execute on function public.mail_application_dismiss(uuid) to authenticated;
