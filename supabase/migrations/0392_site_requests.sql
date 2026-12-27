-- Waad ERP — 0392 requests from the website: a demo, a trial or a price quote.
-- The website's «اطلب عرضا» and «اطلب تجربة» open a form (request.html): who asks, their mobile, work e-mail, company, size and what
-- they need. Before, the trial button went straight to a new account (an e-mail and a password), so the team never knew whom to call.
--   * site_request(p): the website's visitors send one; per device 5 a day, per address 3 a day (the counters of 0270, their own prefix).
--   * the admin site («طلبات العروض») lists them, and whoever has the support permission marks who was contacted and how it ended.
--   * the notify job e-mails the team once per request (server only).
-- Contact details only, for answering the request; no company data.

create table if not exists public.site_requests (
  id uuid primary key default gen_random_uuid(),
  kind text not null default 'demo' check (kind in ('demo','trial','quote')),
  name text not null check (length(name) between 3 and 120),
  job text check (length(job) <= 120),
  phone text not null check (phone ~ '^05[0-9]{8}$'),
  email text not null check (length(email) <= 200),
  company text not null check (length(company) between 2 and 200),
  size text not null check (size in ('1-20','21-50','51-150','151-500','501-1000','1000+')),
  city text check (length(city) <= 80),
  needs text[] not null default '{}',
  note text check (length(note) <= 1000),
  lang text not null default 'ar' check (lang in ('ar','en','ur','hi','tl','bn','zh')),
  status text not null default 'new' check (status in ('new','contacted','won','lost')),
  staff_note text check (length(staff_note) <= 1000),
  handled_by uuid,
  handled_at timestamptz,
  notified_at timestamptz,
  created_at timestamptz not null default now());
create index if not exists site_requests_st on public.site_requests(status, created_at desc);
alter table public.site_requests enable row level security;   -- no policy: read and written through the functions below only
revoke all on public.site_requests from public, anon, authenticated;
drop trigger if exists a0_view_guard on public.site_requests;
create trigger a0_view_guard before insert or update or delete on public.site_requests for each row when (coalesce(current_setting('waad.vw', true), '') <> '') execute function public.view_guard('-');

create or replace function public.site_request(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare hdr text := nullif(current_setting('request.headers', true), ''); v_ip text; k_ip text; k_em text; ph text; nd text[];
  em text := lower(btrim(coalesce(p->>'email', ''))); nm text := btrim(coalesce(p->>'name', '')); co text := btrim(coalesce(p->>'company', ''));
  kd text := coalesce(nullif(p->>'kind', ''), 'demo'); lg text := coalesce(nullif(p->>'lang', ''), 'ar'); sz text := coalesce(p->>'size', '');
begin
  begin v_ip := nullif(trim(coalesce(hdr::json ->> 'cf-connecting-ip', hdr::json ->> 'x-real-ip', split_part(hdr::json ->> 'x-forwarded-for', ',', 1))), ''); exception when others then v_ip := null; end;
  ph := regexp_replace(regexp_replace(coalesce(public.phone_clean(p->>'phone'), ''), '[^0-9]', '', 'g'), '^(00)?966', '');
  ph := '0' || regexp_replace(ph, '^0+', '');
  if kd not in ('demo','trial','quote') then raise exception 'نوع طلب غير معروف'; end if;
  if length(nm) < 3 or length(nm) > 120 then raise exception 'اكتب اسمك الكامل'; end if;
  if ph !~ '^05[0-9]{8}$' then raise exception 'رقم الجوال بصيغة 05XXXXXXXX'; end if;
  if em !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(em) > 200 then raise exception 'البريد الإلكتروني غير صحيح'; end if;
  if length(co) < 2 or length(co) > 200 then raise exception 'اكتب اسم المنشأة'; end if;
  if sz not in ('1-20','21-50','51-150','151-500','501-1000','1000+') then raise exception 'اختر عدد الموظفين'; end if;
  if length(coalesce(p->>'note', '')) > 1000 or length(coalesce(p->>'job', '')) > 120 or length(coalesce(p->>'city', '')) > 80 then raise exception 'النص أطول من المسموح'; end if;
  if lg not in ('ar','en','ur','hi','tl','bn','zh') then lg := 'ar'; end if;
  nd := array(select distinct x from jsonb_array_elements_text(case when jsonb_typeof(p->'needs') = 'array' then p->'needs' else '[]' end) x
               where x in ('hr','finance','sales','stock','projects','governance','group'));
  k_ip := 'ip:' || md5('site_request:' || coalesce(v_ip, 'unknown')); k_em := 'em:' || md5('site_request:' || em);
  perform pg_advisory_xact_lock(hashtext('site_request'));
  if (select count(*) from public.law_firm_apply_hits where k = k_ip and at > now() - interval '1 day') >= 5 then raise exception 'طلبات كثيرة من هذا الجهاز اليوم، حاول غدا أو تواصل معنا'; end if;
  if (select count(*) from public.law_firm_apply_hits where k = k_em and at > now() - interval '1 day') >= 3 then raise exception 'وصلنا طلبك، وسنتواصل معك'; end if;
  if (select count(*) from public.site_requests where status = 'new' and created_at > now() - interval '1 day') >= 1000 then raise exception 'استقبال الطلبات متوقف مؤقتا، حاول بعد ساعات أو تواصل معنا'; end if;
  insert into public.law_firm_apply_hits(k) values (k_ip), (k_em);
  insert into public.site_requests(kind, name, job, phone, email, company, size, city, needs, note, lang)
  values (kd, nm, nullif(btrim(coalesce(p->>'job', '')), ''), ph, em, co, sz, nullif(btrim(coalesce(p->>'city', '')), ''), nd, nullif(btrim(coalesce(p->>'note', '')), ''), lg);
end $$;
revoke all on function public.site_request(jsonb) from public;
grant execute on function public.site_request(jsonb) to anon, authenticated;

-- the admin site: every signed-in member of the Waad team with the support permission
create or replace function public.platform_site_requests(p_status text default null)
returns table(id uuid, kind text, name text, job text, phone text, email text, company text, size text, city text, needs text[], note text, lang text,
              status text, staff_note text, handled_by text, handled_at timestamptz, created_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_need('support');
  return query select r.id, r.kind, r.name, r.job, r.phone, r.email, r.company, r.size, r.city, r.needs, r.note, r.lang, r.status, r.staff_note,
      (select a.username from public.platform_admins a where a.user_id = r.handled_by), r.handled_at, r.created_at
    from public.site_requests r where p_status is null or r.status = p_status order by (r.status = 'new') desc, r.created_at desc limit 500;
end $$;
create or replace function public.platform_site_request_set(p_id uuid, p_status text, p_note text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.platform_need('support');
  if coalesce(p_status, '') not in ('new','contacted','won','lost') then raise exception 'حالة غير معروفة'; end if;
  update public.site_requests set status = p_status, staff_note = nullif(btrim(left(coalesce(p_note, ''), 1000)), ''), handled_by = auth.uid(), handled_at = now() where id = p_id;
  if not found then raise exception 'الطلب غير موجود'; end if;
end $$;
revoke all on function public.platform_site_requests(text), public.platform_site_request_set(uuid, text, text) from public, anon;
grant execute on function public.platform_site_requests(text), public.platform_site_request_set(uuid, text, text) to authenticated;

/* ---------- the notify job (server only): each new request, once ---------- */
create or replace function public.site_requests_due() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'kind', r.kind, 'company', r.company, 'size', r.size, 'name', r.name, 'phone', r.phone) order by r.created_at), '[]')
    from (select * from public.site_requests where notified_at is null and status = 'new' order by created_at limit 50) r
$$;
create or replace function public.site_request_sent(p_id uuid) returns void
language sql security definer set search_path = public as $$
  update public.site_requests set notified_at = now() where id = p_id and notified_at is null
$$;
revoke all on function public.site_requests_due(), public.site_request_sent(uuid) from public, anon, authenticated;
