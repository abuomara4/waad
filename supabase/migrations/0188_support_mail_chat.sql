-- 0188 — free gaps against Odoo / Zoho (batch 2 of 5, 2026-12-03): customer service and talking inside the company.
--  1. Support by e-mail: the company connects ITS OWN support mailbox (support@…) the same way as the recruitment mailbox (0178):
--     read-only IMAP every 10 minutes (.github/scripts/support_mail.py). A new message → a service ticket (source 'email'); a reply
--     whose subject carries the ticket number (TK-0001) → a customer note on that ticket. Response time: companies.support_sla_hours
--     (24 by default) and service_tickets.first_reply_at (set by the first staff note); late tickets are flagged on the screen.
--     Waad sends nothing from the company's address: staff answer from their own mailbox (mailto with the ticket number).
--  2. Chat on the company's own website: a small script (site/chat.js) or a link opens site/chat.html with the company's chat key;
--     the visitor writes his name and question (anon chat_open / chat_send / chat_poll by a private token, limited per device and per
--     chat), staff answer in «محادثات الزوار» (chat_reply, chat_close, chat_to_ticket).
--  3. Internal chat: public channels for the whole company and one-to-one conversations (chat_channels, chat_posts, chat_reads);
--     the page polls every few seconds (no realtime service needed). Members only; a one-to-one is seen only by its two people.

alter table public.service_tickets drop constraint if exists service_tickets_source_check;
alter table public.service_tickets add constraint service_tickets_source_check check (source in ('staff','portal','email','chat'));
alter table public.service_tickets add column if not exists first_reply_at timestamptz;
alter table public.service_tickets add column if not exists from_email text;
alter table public.companies add column if not exists support_sla_hours int not null default 24 check (support_sla_hours between 1 and 720);

-- ================= 1. support mailbox =================
create table if not exists public.support_mailboxes (
  company_id uuid primary key references public.companies(id) on delete cascade,
  email text not null check (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' and length(email) <= 200),
  host text not null check (host ~ '^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$' and length(host) <= 120),
  port int not null default 993 check (port = 993),
  username text not null check (length(username) between 3 and 200),
  enabled boolean not null default true,
  since date not null default current_date,
  last_check_at timestamptz, last_status text check (last_status in ('ok', 'auth', 'connect', 'error')),
  last_count int not null default 0, total int not null default 0,
  updated_by uuid default auth.uid(), updated_at timestamptz not null default now()
);
alter table public.support_mailboxes enable row level security;
drop policy if exists support_mailboxes_read on public.support_mailboxes;
create policy support_mailboxes_read on public.support_mailboxes for select to authenticated using (public.fin_can(company_id, 'sales'));
revoke insert, update, delete on public.support_mailboxes from anon, authenticated;
create table if not exists public.support_mailbox_secrets (company_id uuid primary key references public.companies(id) on delete cascade, secret text not null check (length(secret) between 4 and 200));
alter table public.support_mailbox_secrets enable row level security;
revoke all on public.support_mailbox_secrets from public, anon, authenticated;
create table if not exists public.support_mail_seen (company_id uuid not null references public.companies(id) on delete cascade, k text not null check (length(k) <= 400), at timestamptz not null default now(), primary key (company_id, k));
alter table public.support_mail_seen enable row level security;
revoke all on public.support_mail_seen from public, anon, authenticated;

create or replace function public.support_mailbox_set(p_company uuid, p_email text, p_host text, p_username text, p_password text) returns void
language plpgsql security definer set search_path = public as $$
declare had boolean;
begin
  if not public.fin_can(p_company, 'sales') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_email is null or btrim(p_email) !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'البريد الإلكتروني غير صحيح'; end if;
  if lower(btrim(coalesce(p_host, ''))) ~ '(outlook|office365|hotmail|live)\.com$' then raise exception 'بريد مايكروسوفت لا يقبل كلمات مرور التطبيقات للقراءة، ولا يمكن ربطه بهذه الطريقة'; end if;
  had := exists(select 1 from public.support_mailbox_secrets where company_id = p_company);
  if not had and length(coalesce(p_password, '')) < 4 then raise exception 'أدخل كلمة مرور التطبيق'; end if;
  insert into public.support_mailboxes(company_id, email, host, username, enabled, since, last_status, last_check_at, updated_by, updated_at)
  values (p_company, lower(btrim(p_email)), lower(btrim(p_host)), btrim(coalesce(nullif(btrim(p_username), ''), p_email)), true, public.riyadh_today() - 2, null, null, (select auth.uid()), now())
  on conflict (company_id) do update set email = excluded.email, host = excluded.host, username = excluded.username, enabled = true, last_status = null, last_check_at = null, updated_by = excluded.updated_by, updated_at = now();
  if length(coalesce(p_password, '')) >= 4 then
    insert into public.support_mailbox_secrets(company_id, secret) values (p_company, regexp_replace(p_password, '\s', '', 'g')) on conflict (company_id) do update set secret = excluded.secret;
  end if;
end $$;
create or replace function public.support_mailbox_off(p_company uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.fin_can(p_company, 'sales') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.support_mailboxes set enabled = false, updated_by = (select auth.uid()), updated_at = now() where company_id = p_company;
  delete from public.support_mailbox_secrets where company_id = p_company;
end $$;
-- for the job only
create or replace function public.support_mailboxes_due() returns table(company_id uuid, email text, host text, port int, username text, secret text, since date)
language sql stable security definer set search_path = public as $$
  select m.company_id, m.email, m.host, m.port, m.username, s.secret, greatest(m.since, public.riyadh_today() - 7)
    from public.support_mailboxes m join public.support_mailbox_secrets s on s.company_id = m.company_id
   where m.enabled and public.module_on(m.company_id, 'sales')
$$;
create or replace function public.support_mailbox_result(p_company uuid, p_status text, p_count int) returns void
language sql security definer set search_path = public as $$
  update public.support_mailboxes set last_check_at = now(), last_status = p_status, last_count = coalesce(p_count, 0), total = total + coalesce(p_count, 0) where company_id = p_company;
  delete from public.support_mail_seen where company_id = p_company and at < now() - interval '90 days';
$$;
create or replace function public.support_mail_skip(p_company uuid, p_key text) returns void
language sql security definer set search_path = public as $$
  insert into public.support_mail_seen(company_id, k) values (p_company, left(p_key, 400)) on conflict do nothing;
$$;
-- one message: 'new' ticket, 'note' on the ticket its subject names, or 'seen'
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
    if found and (tk.from_email is null or tk.from_email = em) then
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
-- the first staff answer stops the response clock
create or replace function public.ticket_first_reply() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.side = 'staff' then update public.service_tickets set first_reply_at = coalesce(first_reply_at, now()) where id = new.ticket_id; end if;
  return new;
end $$;
drop trigger if exists ticket_first_reply on public.ticket_notes;
create trigger ticket_first_reply after insert on public.ticket_notes for each row execute function public.ticket_first_reply();
create or replace function public.support_sla_set(p_company uuid, p_hours int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_role(p_company, array['owner','admin','finance']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.companies set support_sla_hours = p_hours where id = p_company;
end $$;

-- ================= 2. chat on the company's website =================
alter table public.companies add column if not exists chat_key text unique;
alter table public.companies add column if not exists chat_greeting text check (chat_greeting is null or length(chat_greeting) <= 300);
create table if not exists public.visitor_chats (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  token text not null unique default encode(gen_random_bytes(32), 'hex'),
  name text not null check (length(btrim(name)) between 2 and 80),
  contact text check (contact is null or length(contact) <= 120),
  status text not null default 'open' check (status in ('open','closed')),
  ip text, ticket_id uuid references public.service_tickets(id) on delete set null,
  created_at timestamptz not null default now(), last_at timestamptz not null default now(), staff_seen_at timestamptz
);
create table if not exists public.visitor_chat_msgs (
  id bigint generated always as identity primary key,
  chat_id uuid not null references public.visitor_chats(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  side text not null check (side in ('visitor','staff')),
  body text not null check (length(btrim(body)) between 1 and 2000),
  by_user uuid, at timestamptz not null default now()
);
create index if not exists visitor_chats_company_id_fk on public.visitor_chats(company_id, last_at desc);
create index if not exists visitor_chats_ticket_id_fk on public.visitor_chats(ticket_id);
create index if not exists visitor_chat_msgs_chat on public.visitor_chat_msgs(chat_id, id);
create index if not exists visitor_chat_msgs_company_id_fk on public.visitor_chat_msgs(company_id);
alter table public.visitor_chats enable row level security;
alter table public.visitor_chat_msgs enable row level security;
drop policy if exists vc_read on public.visitor_chats;
create policy vc_read on public.visitor_chats for select using (public.fin_can(company_id, 'sales'));
drop policy if exists vcm_read on public.visitor_chat_msgs;
create policy vcm_read on public.visitor_chat_msgs for select using (public.fin_can(company_id, 'sales'));
revoke all on public.visitor_chats, public.visitor_chat_msgs from anon, authenticated;
grant select (id, company_id, name, contact, status, ticket_id, created_at, last_at, staff_seen_at) on public.visitor_chats to authenticated;   -- never the visitor's token
grant select on public.visitor_chat_msgs to authenticated;
create table if not exists public.chat_hits (ip text not null, at timestamptz not null default now());
create index if not exists chat_hits_ip_at on public.chat_hits(ip, at);
alter table public.chat_hits enable row level security;
revoke all on public.chat_hits from anon, authenticated;

create or replace function public.chat_key_set(p_company uuid, p_on boolean, p_greeting text default null) returns text
language plpgsql security definer set search_path = public as $$
declare k text;
begin
  if not public.has_role(p_company, array['owner','admin']) and not public.fin_can(p_company, 'sales') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_on then
    update public.companies set chat_key = coalesce(chat_key, encode(gen_random_bytes(16), 'hex')), chat_greeting = nullif(btrim(coalesce(p_greeting, '')), '') where id = p_company returning chat_key into k;
  else update public.companies set chat_key = null where id = p_company; end if;
  return k;
end $$;
create or replace function public.chat_ip() returns text language plpgsql stable set search_path = public as $$
declare hdr text := nullif(current_setting('request.headers', true), ''); v text;
begin
  begin v := nullif(trim(coalesce(hdr::json ->> 'cf-connecting-ip', hdr::json ->> 'x-real-ip', split_part(hdr::json ->> 'x-forwarded-for', ',', 1))), ''); exception when others then v := null; end;
  return coalesce(v, 'unknown');
end $$;
create or replace function public.chat_widget_info(p_key text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c public.companies;
begin
  if coalesce(p_key, '') !~ '^[0-9a-f]{32}$' then return null; end if;
  select * into c from public.companies where chat_key = p_key;
  if not found then return null; end if;
  return jsonb_build_object('company', c.name, 'company_en', c.name_en, 'logo', c.logo, 'greeting', c.chat_greeting);
end $$;
create or replace function public.chat_open(p_key text, p_name text, p_contact text, p_body text) returns text
language plpgsql security definer set search_path = public as $$
declare c public.companies; v_ip text := public.chat_ip(); ch public.visitor_chats;
begin
  if coalesce(p_key, '') !~ '^[0-9a-f]{32}$' then raise exception 'المحادثة غير متاحة'; end if;
  select * into c from public.companies where chat_key = p_key;
  if not found then raise exception 'المحادثة غير متاحة'; end if;
  if (select count(*) from public.chat_hits where ip = v_ip and at > now() - interval '1 hour') >= 5 then raise exception 'محادثات كثيرة من هذا الجهاز، حاول لاحقا'; end if;
  if (select count(*) from public.visitor_chats where company_id = c.id and created_at > now() - interval '1 day') >= 300 then raise exception 'حاول لاحقا'; end if;
  if length(btrim(coalesce(p_body, ''))) < 2 then raise exception 'اكتب سؤالك'; end if;
  delete from public.chat_hits where at < now() - interval '1 day';
  insert into public.chat_hits(ip) values (v_ip);
  insert into public.visitor_chats(company_id, name, contact, ip) values (c.id, left(btrim(coalesce(p_name, '')), 80), nullif(left(btrim(coalesce(p_contact, '')), 120), ''), v_ip) returning * into ch;
  insert into public.visitor_chat_msgs(chat_id, company_id, side, body) values (ch.id, c.id, 'visitor', left(btrim(p_body), 2000));
  return ch.token;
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
  insert into public.visitor_chat_msgs(chat_id, company_id, side, body) values (ch.id, ch.company_id, 'visitor', left(btrim(p_body), 2000));
  update public.visitor_chats set last_at = now() where id = ch.id;
end $$;
create or replace function public.chat_poll(p_token text, p_after bigint default 0) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ch public.visitor_chats;
begin
  if coalesce(p_token, '') !~ '^[0-9a-f]{64}$' then return null; end if;
  select * into ch from public.visitor_chats where token = p_token;
  if not found then return null; end if;
  return jsonb_build_object('status', ch.status, 'msgs', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'side', m.side, 'body', m.body, 'at', m.at) order by m.id)
    from public.visitor_chat_msgs m where m.chat_id = ch.id and m.id > coalesce(p_after, 0)), '[]'));
end $$;
create or replace function public.chat_reply(p_chat uuid, p_body text) returns void
language plpgsql security definer set search_path = public as $$
declare ch public.visitor_chats;
begin
  select * into ch from public.visitor_chats where id = p_chat;
  if not found or not public.fin_can(ch.company_id, 'sales') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if ch.status <> 'open' then raise exception 'المحادثة مغلقة'; end if;
  if length(btrim(coalesce(p_body, ''))) < 1 then raise exception 'اكتب الرد'; end if;
  insert into public.visitor_chat_msgs(chat_id, company_id, side, body, by_user) values (ch.id, ch.company_id, 'staff', left(btrim(p_body), 2000), auth.uid());
  update public.visitor_chats set last_at = now(), staff_seen_at = now() where id = ch.id;
end $$;
create or replace function public.chat_close(p_chat uuid) returns void
language plpgsql security definer set search_path = public as $$
declare ch public.visitor_chats;
begin
  select * into ch from public.visitor_chats where id = p_chat;
  if not found or not public.fin_can(ch.company_id, 'sales') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.visitor_chats set status = 'closed', staff_seen_at = now() where id = ch.id;
end $$;
create or replace function public.chat_seen(p_chat uuid) returns void
language plpgsql security definer set search_path = public as $$
declare ch public.visitor_chats;
begin
  select * into ch from public.visitor_chats where id = p_chat;
  if not found or not public.fin_can(ch.company_id, 'sales') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  update public.visitor_chats set staff_seen_at = now() where id = ch.id;
end $$;
-- a chat that needs follow-up becomes a ticket (its messages copied as notes)
create or replace function public.chat_to_ticket(p_chat uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare ch public.visitor_chats; tid uuid; first text;
begin
  select * into ch from public.visitor_chats where id = p_chat;
  if not found or not public.fin_can(ch.company_id, 'sales') then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if ch.ticket_id is not null then return ch.ticket_id; end if;
  select body into first from public.visitor_chat_msgs where chat_id = ch.id order by id limit 1;
  insert into public.service_tickets(company_id, no, contact, subject, description, source)
  values (ch.company_id, public.next_doc_no(ch.company_id, 'TK'), left(ch.name || coalesce(' · ' || ch.contact, ''), 200), left(coalesce(first, 'محادثة'), 200), null, 'chat') returning id into tid;
  insert into public.ticket_notes(ticket_id, company_id, side, body, by_user)
  select tid, ch.company_id, case when m.side = 'visitor' then 'customer' else 'staff' end, m.body, m.by_user from public.visitor_chat_msgs m where m.chat_id = ch.id order by m.id;
  update public.visitor_chats set ticket_id = tid where id = ch.id;
  return tid;
end $$;

-- ================= 3. internal chat =================
create table if not exists public.chat_channels (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  kind text not null default 'channel' check (kind in ('channel','dm')),
  name text check (name is null or length(btrim(name)) between 2 and 60),
  members uuid[],                 -- the two people of a one-to-one; null for a channel open to the company
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), last_at timestamptz not null default now(),
  check (kind = 'dm' and members is not null and array_length(members, 1) = 2 or kind = 'channel' and name is not null)
);
create unique index if not exists chat_channels_dm on public.chat_channels(company_id, members) where kind = 'dm';
create index if not exists chat_channels_company_id_fk on public.chat_channels(company_id);
create table if not exists public.chat_posts (
  id bigint generated always as identity primary key,
  channel_id uuid not null references public.chat_channels(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null default auth.uid(),
  body text not null check (length(btrim(body)) between 1 and 4000),
  at timestamptz not null default now()
);
create index if not exists chat_posts_channel on public.chat_posts(channel_id, id);
create index if not exists chat_posts_company_id_fk on public.chat_posts(company_id);
create table if not exists public.chat_reads (channel_id uuid not null references public.chat_channels(id) on delete cascade, user_id uuid not null, last_id bigint not null default 0, primary key (channel_id, user_id));
alter table public.chat_channels enable row level security;
alter table public.chat_posts enable row level security;
alter table public.chat_reads enable row level security;
create or replace function public.chat_can_see(p_channel uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.chat_channels c where c.id = p_channel and public.is_member(c.company_id)
                and (c.kind = 'channel' or (select auth.uid()) = any(c.members)))
$$;
drop policy if exists cc_read on public.chat_channels;
create policy cc_read on public.chat_channels for select using (public.is_member(company_id) and (kind = 'channel' or (select auth.uid()) = any(members)));
drop policy if exists cc_ins on public.chat_channels;
create policy cc_ins on public.chat_channels for insert with check (public.is_member(company_id) and kind = 'channel' and members is null and created_by = (select auth.uid()));
drop policy if exists cc_upd on public.chat_channels;
create policy cc_upd on public.chat_channels for update using (kind = 'channel' and (created_by = (select auth.uid()) or public.has_role(company_id, array['owner','admin','hr'])))
  with check (kind = 'channel' and members is null);
drop policy if exists cc_del on public.chat_channels;
create policy cc_del on public.chat_channels for delete using (kind = 'channel' and (created_by = (select auth.uid()) or public.has_role(company_id, array['owner','admin','hr'])));
drop policy if exists cp_read on public.chat_posts;
create policy cp_read on public.chat_posts for select using (public.chat_can_see(channel_id));
drop policy if exists cp_ins on public.chat_posts;
create policy cp_ins on public.chat_posts for insert with check (user_id = (select auth.uid()) and public.chat_can_see(channel_id)
  and exists(select 1 from public.chat_channels c where c.id = channel_id and c.company_id = chat_posts.company_id));
drop policy if exists cp_del on public.chat_posts;
create policy cp_del on public.chat_posts for delete using (user_id = (select auth.uid()));
drop policy if exists cr_rw on public.chat_reads;
create policy cr_rw on public.chat_reads for all using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()) and public.chat_can_see(channel_id));
revoke all on public.chat_channels, public.chat_posts, public.chat_reads from anon;
grant select, insert, update, delete on public.chat_channels, public.chat_posts, public.chat_reads to authenticated;
create or replace function public.chat_post_touch() returns trigger language plpgsql security definer set search_path = public as $$
begin update public.chat_channels set last_at = new.at where id = new.channel_id; return new; end $$;
drop trigger if exists chat_post_touch on public.chat_posts;
create trigger chat_post_touch after insert on public.chat_posts for each row execute function public.chat_post_touch();
-- the people one can write to (members of the company still in service), and a one-to-one with one of them
create or replace function public.chat_people(p_company uuid) returns table(user_id uuid, name text)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return query select m.user_id, coalesce(e.full_name, split_part(u.email::text, '@', 1)) from public.members m join auth.users u on u.id = m.user_id
    left join public.employees e on e.id = m.employee_id where m.company_id = p_company and public.member_live(m.employee_id, m.role) order by 2;
end $$;
create or replace function public.chat_dm(p_company uuid, p_user uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); ms uuid[]; cid uuid;
begin
  if not public.is_member(p_company) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_user = me or not exists(select 1 from public.members where company_id = p_company and user_id = p_user) then raise exception 'اختر زميلا من المنشأة'; end if;
  ms := array(select x from unnest(array[me, p_user]) x order by x);
  select id into cid from public.chat_channels where company_id = p_company and kind = 'dm' and members = ms;
  if cid is null then insert into public.chat_channels(company_id, kind, members, created_by) values (p_company, 'dm', ms, me) returning id into cid; end if;
  return cid;
end $$;
-- the person has read the channel up to a message
create or replace function public.chat_read(p_channel uuid, p_last bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.chat_can_see(p_channel) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.chat_reads(channel_id, user_id, last_id) values (p_channel, (select auth.uid()), coalesce(p_last, 0))
  on conflict (channel_id, user_id) do update set last_id = greatest(public.chat_reads.last_id, excluded.last_id);
end $$;
-- unread per channel for the person
create or replace function public.chat_unread(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_object_agg(c.id, n), '{}') from public.chat_channels c
  cross join lateral (select count(*) n from public.chat_posts p where p.channel_id = c.id and p.user_id <> (select auth.uid())
                       and p.id > coalesce((select r.last_id from public.chat_reads r where r.channel_id = c.id and r.user_id = (select auth.uid())), 0)) x
  where c.company_id = p_company and public.is_member(p_company) and (c.kind = 'channel' or (select auth.uid()) = any(c.members)) and x.n > 0
$$;

revoke all on function public.chat_can_see(uuid), public.chat_ip(), public.ticket_first_reply(), public.chat_post_touch() from public, anon, authenticated;
grant execute on function public.chat_can_see(uuid) to authenticated;   -- used inside the policies (only says yes for the caller's own channels)
revoke all on function public.support_mailboxes_due(), public.support_mailbox_result(uuid, text, int), public.support_mail_skip(uuid, text),
  public.support_mail_add(uuid, text, text, text, text, text) from public, anon, authenticated;
revoke all on function public.support_mailbox_set(uuid, text, text, text, text), public.support_mailbox_off(uuid), public.support_sla_set(uuid, int), public.chat_key_set(uuid, boolean, text),
  public.chat_reply(uuid, text), public.chat_close(uuid), public.chat_seen(uuid), public.chat_to_ticket(uuid), public.chat_people(uuid), public.chat_dm(uuid, uuid), public.chat_unread(uuid), public.chat_read(uuid, bigint) from public, anon;
grant execute on function public.support_mailbox_set(uuid, text, text, text, text), public.support_mailbox_off(uuid), public.support_sla_set(uuid, int), public.chat_key_set(uuid, boolean, text),
  public.chat_reply(uuid, text), public.chat_close(uuid), public.chat_seen(uuid), public.chat_to_ticket(uuid), public.chat_people(uuid), public.chat_dm(uuid, uuid), public.chat_unread(uuid), public.chat_read(uuid, bigint) to authenticated;
revoke all on function public.chat_widget_info(text), public.chat_open(text, text, text, text), public.chat_send(text, text), public.chat_poll(text, bigint) from public;
grant execute on function public.chat_widget_info(text), public.chat_open(text, text, text, text), public.chat_send(text, text), public.chat_poll(text, bigint) to anon, authenticated;
notify pgrst, 'reload schema';
