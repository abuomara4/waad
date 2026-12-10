-- 0239: partner law firms (owner's decision 2026-12-10). Waad is an electronic intermediary platform (Advocacy Law executive
-- regulation 1446H, art. 19): it gives no legal advice itself (art. 88/5); licensed firms do, under their own contract with the
-- company (Advocacy Law art. 26, conduct rule 12). Inside Legal Affairs the owner or the legal team picks a partner firm, writes a
-- request with explicit consent to share it (art. 19/1-b), and talks with the firm; the firm answers through a private link Waad
-- e-mails it. On the website a firm applies to join; the Waad team approves it. The team sees firms and request COUNTS only,
-- never a request's content (the platform admin never sees company data).

/* ---------- firms and applications (platform level) ---------- */
create table if not exists public.law_firms (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 2 and 200),
  name_en text check (length(name_en) <= 200),
  license_no text not null check (length(btrim(license_no)) between 2 and 60),
  city text check (length(city) <= 80),
  specialties text[] not null default '{}',
  about text check (length(about) <= 1500),
  email text not null check (email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' and length(email) <= 200),
  phone text check (length(phone) <= 30),
  website text check (length(website) <= 200),
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists public.law_firm_applications (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 2 and 200),
  license_no text not null check (length(btrim(license_no)) between 2 and 60),
  city text check (length(city) <= 80),
  specialties text[] not null default '{}',
  contact_name text not null check (length(btrim(contact_name)) between 2 and 150),
  email text not null check (email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' and length(email) <= 200),
  phone text not null check (length(btrim(phone)) between 7 and 30),
  note text check (length(note) <= 1500),
  status text not null default 'new' check (status in ('new','approved','rejected')),
  firm_id uuid references public.law_firms(id) on delete set null,
  created_at timestamptz not null default now(), decided_at timestamptz
);
alter table public.law_firms enable row level security;
alter table public.law_firm_applications enable row level security;
revoke all on public.law_firms, public.law_firm_applications from public, anon, authenticated;   -- read through the functions below

/* ---------- a company's requests to a firm ---------- */
create table if not exists public.law_firm_requests (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  firm_id uuid not null references public.law_firms(id) on delete restrict,
  case_id uuid references public.legal_cases(id) on delete set null,
  share_case boolean not null default false,
  subject text not null check (length(btrim(subject)) between 3 and 200),
  details text not null check (length(btrim(details)) between 10 and 5000),
  contact_name text not null check (length(btrim(contact_name)) between 2 and 150),
  contact_phone text check (length(contact_phone) <= 30),
  contact_email text check (contact_email is null or (contact_email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' and length(contact_email) <= 200)),
  status text not null default 'sent' check (status in ('sent','accepted','declined','closed')),
  rating int check (rating between 1 and 5),
  consent_at timestamptz not null,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(), answered_at timestamptz, closed_at timestamptz
);
create table if not exists public.law_firm_messages (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.law_firm_requests(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  side text not null check (side in ('company','firm')),
  author text check (length(author) <= 150),
  body text not null check (length(btrim(body)) between 1 and 5000),
  created_at timestamptz not null default now()
);
create table if not exists public.law_firm_links (   -- the firm's private link per request; no grants: only the functions read it
  request_id uuid primary key references public.law_firm_requests(id) on delete cascade,
  token text not null unique
);
create index if not exists law_firm_requests_co on public.law_firm_requests(company_id, created_at desc);
create index if not exists law_firm_requests_firm on public.law_firm_requests(firm_id);
create index if not exists law_firm_requests_case on public.law_firm_requests(case_id);
create index if not exists law_firm_messages_r on public.law_firm_messages(request_id, created_at);
create index if not exists law_firm_messages_co on public.law_firm_messages(company_id);
create index if not exists law_firm_applications_firm on public.law_firm_applications(firm_id);
alter table public.law_firm_requests enable row level security;
alter table public.law_firm_messages enable row level security;
alter table public.law_firm_links enable row level security;
create policy law_firm_requests_read on public.law_firm_requests for select using (company_id in (select public.legal_cos()));
create policy law_firm_messages_read on public.law_firm_messages for select using (company_id in (select public.legal_cos()));
revoke all on public.law_firm_requests, public.law_firm_messages, public.law_firm_links from public, anon, authenticated;
grant select on public.law_firm_requests, public.law_firm_messages to authenticated;   -- written only by the functions below

-- the outbox carries the firm's e-mails and the company's notice of a firm reply
alter table public.mail_outbox drop constraint if exists mail_outbox_kind_check;
alter table public.mail_outbox add constraint mail_outbox_kind_check check (kind in ('csign','board','lawfirm','lawco'));

/* ---------- for companies ---------- */
create or replace function public.law_firms_list() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'name_en', f.name_en, 'license_no', f.license_no, 'city', f.city,
           'specialties', f.specialties, 'about', f.about, 'website', f.website,
           'rating', (select round(avg(r.rating)::numeric, 1) from public.law_firm_requests r where r.firm_id = f.id and r.rating is not null),
           'ratings', (select count(*) from public.law_firm_requests r where r.firm_id = f.id and r.rating is not null)) order by f.name), '[]')
    from public.law_firms f where f.active and exists(select 1 from public.legal_cos())
$$;

create or replace function public.law_request_open(p_company uuid, p_firm uuid, p_subject text, p_details text, p_contact_name text,
  p_contact_phone text default null, p_contact_email text default null, p_case uuid default null, p_share_case boolean default false, p_consent boolean default false)
returns uuid language plpgsql security definer set search_path = public as $$
declare rid uuid; t text := encode(gen_random_bytes(32), 'hex'); f public.law_firms; c record;
begin
  if p_company not in (select public.legal_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not coalesce(p_consent, false) then raise exception 'وافق على مشاركة بيانات الطلب مع المكتب أولا'; end if;
  select * into f from public.law_firms where id = p_firm and active;
  if not found then raise exception 'المكتب غير متاح'; end if;
  if p_case is not null and not exists(select 1 from public.legal_cases where id = p_case and company_id = p_company) then raise exception 'القضية ليست في منشأتك'; end if;
  if (select count(*) from public.law_firm_requests where company_id = p_company and created_at > now() - interval '1 day') >= 20 then raise exception 'تجاوزت عدد الطلبات اليومي'; end if;
  insert into public.law_firm_requests(company_id, firm_id, case_id, share_case, subject, details, contact_name, contact_phone, contact_email, consent_at)
  values (p_company, p_firm, p_case, coalesce(p_share_case, false) and p_case is not null, btrim(p_subject), btrim(p_details), btrim(p_contact_name),
          nullif(btrim(coalesce(p_contact_phone, '')), ''), nullif(btrim(coalesce(p_contact_email, '')), ''), now())
  returning id into rid;
  insert into public.law_firm_links values (rid, t);
  insert into public.mail_outbox(company_id, kind, to_email, ref_id, payload)
  values (p_company, 'lawfirm', f.email, rid, jsonb_build_object('token', t, 'firm', f.name, 'company', (select name from public.companies where id = p_company),
          'subject', btrim(p_subject), 'new', true));
  return rid;
end $$;

create or replace function public.law_request_message(p_request uuid, p_body text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.law_firm_requests; f public.law_firms;
begin
  select * into r from public.law_firm_requests where id = p_request;
  if not found or r.company_id not in (select public.legal_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.status in ('closed','declined') then raise exception 'الطلب مغلق'; end if;
  insert into public.law_firm_messages(request_id, company_id, side, author, body)
  values (r.id, r.company_id, 'company', coalesce((select e.full_name from public.employees e where e.id = public.my_employee(r.company_id)), (select u.email::text from auth.users u where u.id = (select auth.uid()))), btrim(p_body));
  select * into f from public.law_firms where id = r.firm_id;
  -- one notice per quiet spell: no new e-mail while the firm still has one unsent
  if not exists(select 1 from public.mail_outbox where ref_id = r.id and kind = 'lawfirm' and status = 'queued') then
    insert into public.mail_outbox(company_id, kind, to_email, ref_id, payload)
    values (r.company_id, 'lawfirm', f.email, r.id, jsonb_build_object('token', (select token from public.law_firm_links where request_id = r.id), 'firm', f.name,
            'company', (select name from public.companies where id = r.company_id), 'subject', r.subject, 'new', false));
  end if;
end $$;

create or replace function public.law_request_close(p_request uuid, p_rating int default null) returns void
language plpgsql security definer set search_path = public as $$
declare r public.law_firm_requests;
begin
  select * into r from public.law_firm_requests where id = p_request;
  if not found or r.company_id not in (select public.legal_cos()) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if p_rating is not null and (p_rating < 1 or p_rating > 5) then raise exception 'التقييم من 1 إلى 5'; end if;
  update public.law_firm_requests set status = 'closed', closed_at = coalesce(closed_at, now()), rating = coalesce(p_rating, rating) where id = r.id;
end $$;

/* ---------- the firm's private link (anon) ---------- */
create or replace function public.law_portal_view(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r public.law_firm_requests; c record;
begin
  select q.* into r from public.law_firm_links l join public.law_firm_requests q on q.id = l.request_id where l.token = p_token;
  if not found or length(coalesce(p_token, '')) <> 64 then return null; end if;
  if r.share_case and r.case_id is not null then
    select k.no, k.title, k.kind, k.our_role, k.opponent, k.court, k.case_no, k.claim_amount, k.status into c from public.legal_cases k where k.id = r.case_id;
  end if;
  return jsonb_build_object('company', (select name from public.companies where id = r.company_id), 'firm', (select name from public.law_firms where id = r.firm_id),
    'subject', r.subject, 'details', r.details, 'contact_name', r.contact_name, 'contact_phone', r.contact_phone, 'contact_email', r.contact_email,
    'status', r.status, 'created_at', r.created_at,
    'case', case when c is not null then to_jsonb(c) end,
    'messages', coalesce((select jsonb_agg(jsonb_build_object('side', m.side, 'author', m.author, 'body', m.body, 'at', m.created_at) order by m.created_at)
                            from public.law_firm_messages m where m.request_id = r.id), '[]'));
end $$;

-- the firm accepts or declines the request, and replies
create or replace function public.law_portal_reply(p_token text, p_body text default null, p_decision text default null, p_author text default null) returns void
language plpgsql security definer set search_path = public as $$
declare r public.law_firm_requests;
begin
  select q.* into r from public.law_firm_links l join public.law_firm_requests q on q.id = l.request_id where l.token = p_token for update of q;
  if not found then raise exception 'الرابط غير صالح'; end if;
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

/* ---------- the website: a firm applies to join (anon) ---------- */
create or replace function public.law_firm_apply(p_name text, p_license text, p_contact text, p_email text, p_phone text,
  p_city text default null, p_specialties text[] default '{}', p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from public.law_firm_applications where status = 'new') >= 200 then raise exception 'استقبال الطلبات متوقف مؤقتا، تواصل معنا'; end if;
  if exists(select 1 from public.law_firm_applications where status = 'new' and lower(btrim(license_no)) = lower(btrim(p_license))) then raise exception 'وصلنا طلب بهذا الترخيص، سنتواصل معكم'; end if;
  insert into public.law_firm_applications(name, license_no, city, specialties, contact_name, email, phone, note)
  values (btrim(p_name), btrim(p_license), nullif(btrim(coalesce(p_city, '')), ''),
          array(select left(btrim(x), 60) from unnest(coalesce(p_specialties, '{}')) x where btrim(x) <> '' limit 12),
          btrim(p_contact), btrim(p_email), btrim(p_phone), nullif(btrim(coalesce(p_note, '')), ''));
end $$;

/* ---------- the Waad team (admin site): firms, applications and counts only ---------- */
create or replace function public.platform_law_firms() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_platform_admin() then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return jsonb_build_object(
    'firms', coalesce((select jsonb_agg(to_jsonb(f) || jsonb_build_object(
        'requests', (select count(*) from public.law_firm_requests r where r.firm_id = f.id),
        'accepted', (select count(*) from public.law_firm_requests r where r.firm_id = f.id and (r.status = 'accepted' or (r.status = 'closed' and r.answered_at is not null))),
        'month', (select count(*) from public.law_firm_requests r where r.firm_id = f.id and r.created_at >= date_trunc('month', now())),
        'rating', (select round(avg(r.rating)::numeric, 1) from public.law_firm_requests r where r.firm_id = f.id and r.rating is not null)) order by f.name) from public.law_firms f), '[]'),
    'applications', coalesce((select jsonb_agg(to_jsonb(a) order by a.created_at desc) from public.law_firm_applications a), '[]'));
end $$;

create or replace function public.platform_law_firm_save(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := nullif(p->>'id', '')::uuid;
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
  return v;
end $$;

create or replace function public.platform_law_app_reject(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.platform_need('subs');
  update public.law_firm_applications set status = 'rejected', decided_at = now() where id = p_id and status = 'new';
end $$;

-- the notify job: the mail body for a firm or a company is built from the payload; mail_outbox_mark (0238) handles both kinds

revoke all on function public.law_firms_list(), public.law_request_open(uuid, uuid, text, text, text, text, text, uuid, boolean, boolean),
  public.law_request_message(uuid, text), public.law_request_close(uuid, int), public.platform_law_firms(), public.platform_law_firm_save(jsonb),
  public.platform_law_app_reject(uuid) from public, anon;
grant execute on function public.law_firms_list(), public.law_request_open(uuid, uuid, text, text, text, text, text, uuid, boolean, boolean),
  public.law_request_message(uuid, text), public.law_request_close(uuid, int), public.platform_law_firms(), public.platform_law_firm_save(jsonb),
  public.platform_law_app_reject(uuid) to authenticated;
revoke all on function public.law_portal_view(text), public.law_portal_reply(text, text, text, text), public.law_firm_apply(text, text, text, text, text, text, text[], text) from public;
grant execute on function public.law_portal_view(text), public.law_portal_reply(text, text, text, text), public.law_firm_apply(text, text, text, text, text, text, text[], text) to anon, authenticated;
notify pgrst, 'reload schema';
