-- 0241: a company and its partner law firm talk inside Waad (owner's decision 2026-12-10): a live chat (new messages appear by
-- themselves, unread counts on both sides), documents sent both ways in the chat (Waad's own file store, the same rules as every
-- file: moved to storage, counted in the company's allowance, opened only by the request's two sides, each opening by the firm
-- logged), and voice / video calls straight between the two devices (WebRTC, encrypted end to end). Free only (owner): the calls
-- use public STUN to find each other and no relay server, so a network that blocks direct calls shows a clear message and the
-- phone / WhatsApp buttons instead. The database only carries the call set-up (offer / answer), never sound or picture.

/* ---------- who is calling: the request's company side or firm side ---------- */
create or replace function public.my_firm_request_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select r.id from public.law_firm_requests r join public.law_firm_users u on u.firm_id = r.firm_id join public.law_firms f on f.id = u.firm_id
   where u.user_id = (select auth.uid()) and u.active and f.active and (u.role = 'manager' or r.assigned_to is null or r.assigned_to = u.user_id)
$$;
create or replace function public.law_side(p_request uuid) returns text
language sql stable security definer set search_path = public as $$
  select case when exists(select 1 from public.law_firm_requests r where r.id = p_request and r.company_id in (select public.legal_cos())) then 'company'
              when p_request in (select public.my_firm_request_ids()) then 'firm' end
$$;
create or replace function public.law_my_name(p_request uuid) returns text
language sql stable security definer set search_path = public as $$
  select coalesce((select u.name from public.law_firm_users u join public.law_firm_requests r on r.firm_id = u.firm_id where u.user_id = (select auth.uid()) and r.id = p_request),
                  (select e.full_name from public.employees e join public.law_firm_requests r on r.id = p_request where e.id = public.my_employee(r.company_id)),
                  (select a.email::text from auth.users a where a.id = (select auth.uid())))
$$;
revoke all on function public.my_firm_request_ids(), public.law_side(uuid), public.law_my_name(uuid) from public, anon;
grant execute on function public.my_firm_request_ids() to authenticated;   -- used inside policies
revoke all on function public.law_side(uuid), public.law_my_name(uuid) from authenticated;

-- the firm may read its requests' messages (the portal already reads them through functions; this keeps one rule for the chat)
create policy law_firm_messages_firm on public.law_firm_messages for select using (request_id in (select public.my_firm_request_ids()));

/* ---------- documents in the chat ---------- */
create table if not exists public.law_firm_files (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.law_firm_requests(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  side text not null check (side in ('company','firm')),
  author text check (length(author) <= 150),
  file_name text not null check (length(file_name) between 1 and 200),
  mime text check (length(mime) <= 120),
  data text check (data is null or length(data) <= 21000000),
  size int, path text,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists law_firm_files_r on public.law_firm_files(request_id, created_at);
create index if not exists law_firm_files_co on public.law_firm_files(company_id);
create unique index if not exists law_firm_files_path on public.law_firm_files(path) where path is not null;
create index if not exists law_firm_files_to_move on public.law_firm_files(id) where data is not null;
alter table public.law_firm_files enable row level security;
create policy law_firm_files_read on public.law_firm_files for select
  using (company_id in (select public.legal_cos()) or request_id in (select public.my_firm_request_ids()));
create policy law_firm_files_add on public.law_firm_files for insert
  with check (company_id in (select public.legal_cos()) or request_id in (select public.my_firm_request_ids()));
grant select, insert on public.law_firm_files to authenticated;
-- the side, the company, the author and the size come from the server, never from the browser; a closed request takes no file
create or replace function public.law_firm_files_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare r public.law_firm_requests; s text := public.law_side(new.request_id);
begin
  select * into r from public.law_firm_requests where id = new.request_id;
  if s is null or not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status in ('closed','declined') then raise exception 'الطلب مغلق'; end if;
  new.company_id := r.company_id; new.side := s; new.author := public.law_my_name(r.id); new.created_by := auth.uid(); new.created_at := now(); new.path := null;
  if new.data is not null then new.size := floor(length(new.data) * 3 / 4); end if;
  if (select count(*) from public.law_firm_files where request_id = r.id and created_at > now() - interval '1 hour') >= 40 then raise exception 'ملفات كثيرة، حاول لاحقا'; end if;
  return new;
end $$;
drop trigger if exists aa_law_firm_files_guard on public.law_firm_files;   -- before the allowance check (name order)
create trigger aa_law_firm_files_guard before insert on public.law_firm_files for each row execute function public.law_firm_files_guard();
drop trigger if exists files_quota on public.law_firm_files;
create trigger files_quota before insert on public.law_firm_files for each row execute function public.files_quota_guard();
drop trigger if exists file_trash on public.law_firm_files;
create trigger file_trash after delete on public.law_firm_files for each row when (old.path is not null) execute function public.file_trash_add();
revoke all on function public.law_firm_files_guard() from public, anon, authenticated;
create or replace function public.file_tables() returns text[] language sql immutable as $$
  select array['agreement_files','archive_docs','candidate_files','company_document_files','contract_files','custody_files','document_files',
               'project_docs','purchase_bill_files','request_attachments','supplier_inbox_files','travel_files','vehicle_files','mail_applications','gov_docs','law_firm_files']
$$;
create or replace function public.company_files_bytes(p_company uuid) returns bigint language sql stable security definer set search_path = public as $$
  select coalesce(sum(size), 0)::bigint from (select company_id, size from public.request_attachments union all select company_id, size from public.travel_files union all select company_id, size from public.candidate_files union all select company_id, size from public.contract_files union all select company_id, size from public.document_files union all select company_id, size from public.custody_files union all select company_id, size from public.company_document_files union all select company_id, size from public.vehicle_files union all select company_id, size from public.purchase_bill_files union all select company_id, size from public.supplier_inbox_files union all select company_id, size from public.agreement_files union all select company_id, size from public.archive_docs union all select company_id, size from public.project_docs
    union all select company_id, size from public.gov_docs
    union all select company_id, size from public.law_firm_files
    union all select company_id, size from public.mail_applications where data is not null or path is not null) f where f.company_id = p_company
$$;

/* ---------- voice and video calls ---------- */
create table if not exists public.law_firm_calls (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.law_firm_requests(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  from_side text not null check (from_side in ('company','firm')),
  from_user uuid references auth.users(id) on delete set null,
  from_name text,
  kind text not null check (kind in ('audio','video')),
  status text not null default 'ringing' check (status in ('ringing','answered','ended','missed','declined','failed')),
  offer text check (length(offer) <= 30000),
  answer text check (length(answer) <= 30000),
  answered_by text,
  created_at timestamptz not null default now(), answered_at timestamptz, ended_at timestamptz
);
create index if not exists law_firm_calls_r on public.law_firm_calls(request_id, created_at desc);
create index if not exists law_firm_calls_co on public.law_firm_calls(company_id);
create index if not exists law_firm_calls_ringing on public.law_firm_calls(created_at) where status = 'ringing';
create index if not exists law_firm_calls_user on public.law_firm_calls(from_user);
alter table public.law_firm_calls enable row level security;
revoke all on public.law_firm_calls from public, anon, authenticated;   -- only through the functions below

-- a ringing call nobody answered in 45 seconds is missed
create or replace function public.law_calls_expire() returns void language sql security definer set search_path = public as $$
  update public.law_firm_calls set status = 'missed', ended_at = now() where status = 'ringing' and created_at < now() - interval '45 seconds'
$$;
revoke all on function public.law_calls_expire() from public, anon, authenticated;

create or replace function public.law_call_start(p_request uuid, p_kind text, p_offer text) returns uuid
language plpgsql security definer set search_path = public as $$
declare s text := public.law_side(p_request); r public.law_firm_requests; v uuid;
begin
  if s is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into r from public.law_firm_requests where id = p_request;
  if r.status not in ('sent','accepted') then raise exception 'الطلب مغلق'; end if;
  if p_kind not in ('audio','video') or length(coalesce(p_offer, '')) < 20 then raise exception 'بيانات المكالمة ناقصة'; end if;
  perform public.law_calls_expire();
  if exists(select 1 from public.law_firm_calls where request_id = p_request and status in ('ringing','answered') and created_at > now() - interval '3 hours') then
    update public.law_firm_calls set status = 'ended', ended_at = now() where request_id = p_request and status = 'answered' and created_at < now() - interval '3 hours';
    if exists(select 1 from public.law_firm_calls where request_id = p_request and status in ('ringing','answered')) then raise exception 'توجد مكالمة جارية على هذا الطلب'; end if;
  end if;
  insert into public.law_firm_calls(request_id, company_id, from_side, from_user, from_name, kind, offer)
  values (r.id, r.company_id, s, auth.uid(), public.law_my_name(r.id), p_kind, p_offer) returning id into v;
  return v;
end $$;
-- calls ringing for me now (the other side called)
create or replace function public.law_call_incoming() returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform public.law_calls_expire();
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'request_id', c.request_id, 'kind', c.kind, 'from_name', c.from_name, 'subject', r.subject,
      'who', case when c.from_side = 'firm' then (select name from public.law_firms where id = r.firm_id) else (select name from public.companies where id = r.company_id) end))
    from public.law_firm_calls c join public.law_firm_requests r on r.id = c.request_id
   where c.status = 'ringing' and c.from_user is distinct from auth.uid()
     and ((c.from_side = 'firm' and r.company_id in (select public.legal_cos())) or (c.from_side = 'company' and r.id in (select public.my_firm_request_ids())))), '[]');
end $$;
create or replace function public.law_call_get(p_call uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.law_firm_calls;
begin
  perform public.law_calls_expire();
  select * into c from public.law_firm_calls where id = p_call;
  if not found or public.law_side(c.request_id) is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object('id', c.id, 'status', c.status, 'kind', c.kind, 'offer', c.offer, 'answer', c.answer, 'from_name', c.from_name, 'answered_by', c.answered_by);
end $$;
create or replace function public.law_call_answer(p_call uuid, p_answer text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.law_firm_calls; s text;
begin
  select * into c from public.law_firm_calls where id = p_call for update;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  s := public.law_side(c.request_id);
  if s is null or s = c.from_side then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if c.status <> 'ringing' or c.created_at < now() - interval '45 seconds' then raise exception 'انتهت المكالمة'; end if;
  update public.law_firm_calls set status = 'answered', answer = p_answer, answered_at = now(), answered_by = public.law_my_name(c.request_id) where id = c.id;
end $$;
create or replace function public.law_call_end(p_call uuid, p_status text default 'ended') returns void
language plpgsql security definer set search_path = public as $$
declare c public.law_firm_calls;
begin
  select * into c from public.law_firm_calls where id = p_call for update;
  if not found or public.law_side(c.request_id) is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_status not in ('ended','declined','failed') then raise exception 'حالة غير معروفة'; end if;
  if c.status in ('ringing','answered') then
    update public.law_firm_calls set status = case when c.status = 'ringing' and p_status = 'ended' then 'missed' else p_status end, ended_at = now() where id = c.id;
  end if;
end $$;

/* ---------- the chat: one timeline for both sides, unread counts ---------- */
alter table public.law_firm_requests add column if not exists company_seen_at timestamptz;
alter table public.law_firm_requests add column if not exists firm_seen_at timestamptz;

create or replace function public.law_chat(p_request uuid, p_after timestamptz default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s text := public.law_side(p_request); r public.law_firm_requests; f public.law_firms; t timestamptz := coalesce(p_after, '-infinity');
begin
  if s is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into r from public.law_firm_requests where id = p_request;
  select * into f from public.law_firms where id = r.firm_id;
  if s = 'company' then update public.law_firm_requests set company_seen_at = now() where id = r.id;
  else update public.law_firm_requests set firm_seen_at = now() where id = r.id;
  end if;
  return jsonb_build_object('side', s, 'status', r.status, 'now', now(),
    'firm', f.name, 'firm_phone', f.phone, 'company', (select name from public.companies where id = r.company_id), 'contact_phone', r.contact_phone,
    'items', coalesce((select jsonb_agg(x order by x->>'at') from (
        select jsonb_build_object('t', 'msg', 'side', m.side, 'author', m.author, 'body', m.body, 'at', m.created_at) x from public.law_firm_messages m where m.request_id = r.id and m.created_at > t
        union all select jsonb_build_object('t', 'file', 'id', d.id, 'side', d.side, 'author', d.author, 'name', d.file_name, 'size', d.size, 'at', d.created_at) from public.law_firm_files d where d.request_id = r.id and d.created_at > t
        union all select jsonb_build_object('t', 'call', 'side', c.from_side, 'author', c.from_name, 'kind', c.kind, 'status', c.status,
                   'secs', case when c.answered_at is not null and c.ended_at is not null then extract(epoch from c.ended_at - c.answered_at)::int end, 'at', c.created_at)
          from public.law_firm_calls c where c.request_id = r.id and c.status not in ('ringing','answered') and coalesce(c.ended_at, c.created_at) > t) q), '[]'));
end $$;
-- unread per request, for the company list and the firm inbox
create or replace function public.law_unread(p_company uuid default null) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_object_agg(r.id, n), '{}') from (
    select r.id, (select count(*) from public.law_firm_messages m where m.request_id = r.id and m.side = 'firm' and m.created_at > coalesce(r.company_seen_at, '-infinity'))
               + (select count(*) from public.law_firm_files d where d.request_id = r.id and d.side = 'firm' and d.created_at > coalesce(r.company_seen_at, '-infinity')) n
      from public.law_firm_requests r where p_company is not null and r.company_id = p_company and r.company_id in (select public.legal_cos())
    union all
    select r.id, (select count(*) from public.law_firm_messages m where m.request_id = r.id and m.side = 'company' and m.created_at > coalesce(r.firm_seen_at, '-infinity'))
               + (select count(*) from public.law_firm_files d where d.request_id = r.id and d.side = 'company' and d.created_at > coalesce(r.firm_seen_at, '-infinity'))
      from public.law_firm_requests r where p_company is null and r.id in (select public.my_firm_request_ids())) r where n > 0
$$;
-- the firm opening a document is logged like opening the request
create or replace function public.law_file_opened(p_file uuid) returns void
language plpgsql security definer set search_path = public as $$
declare d public.law_firm_files;
begin
  select * into d from public.law_firm_files where id = p_file;
  if not found or public.law_side(d.request_id) is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if public.law_side(d.request_id) = 'firm' then insert into public.law_firm_views(request_id, user_id) values (d.request_id, auth.uid()); end if;
end $$;

-- the company sees the firm's phone on the firm cards
create or replace function public.law_firms_list() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'name_en', f.name_en, 'license_no', f.license_no, 'city', f.city,
           'specialties', f.specialties, 'about', f.about, 'website', f.website, 'phone', f.phone,
           'rating', (select round(avg(r.rating)::numeric, 1) from public.law_firm_requests r where r.firm_id = f.id and r.rating is not null),
           'ratings', (select count(*) from public.law_firm_requests r where r.firm_id = f.id and r.rating is not null)) order by f.name), '[]')
    from public.law_firms f where f.active and exists(select 1 from public.legal_cos())
$$;

revoke all on function public.law_call_start(uuid, text, text), public.law_call_incoming(), public.law_call_get(uuid), public.law_call_answer(uuid, text),
  public.law_call_end(uuid, text), public.law_chat(uuid, timestamptz), public.law_unread(uuid), public.law_file_opened(uuid) from public, anon;
grant execute on function public.law_call_start(uuid, text, text), public.law_call_incoming(), public.law_call_get(uuid), public.law_call_answer(uuid, text),
  public.law_call_end(uuid, text), public.law_chat(uuid, timestamptz), public.law_unread(uuid), public.law_file_opened(uuid) to authenticated;
notify pgrst, 'reload schema';
