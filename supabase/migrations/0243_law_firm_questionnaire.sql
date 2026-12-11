-- 0243: joining as a partner law firm is a questionnaire on the website (owner's decision 2026-12-11): the firm's details, the
-- applicant's details and four declarations; the Waad team then verifies the applicant and the firm before the firm can be
-- approved (the applicant's lawyer licence, the firm's licence, its registration when it is a professional company, a call to
-- the firm). Nothing is checked against a government system automatically: the team checks by hand and records it.
-- No national ID is asked for: the licence numbers are enough to verify a lawyer and a firm (data kept to what is needed).

alter table public.law_firm_applications add column if not exists firm_type text check (firm_type in ('individual','professional_company','foreign'));
alter table public.law_firm_applications add column if not exists cr_no text check (length(cr_no) <= 40);
alter table public.law_firm_applications add column if not exists address text check (length(address) <= 300);
alter table public.law_firm_applications add column if not exists founded_year int check (founded_year between 1950 and 2100);
alter table public.law_firm_applications add column if not exists lawyers_count int check (lawyers_count between 1 and 5000);
alter table public.law_firm_applications add column if not exists languages text[] not null default '{}';
alter table public.law_firm_applications add column if not exists website text check (length(website) <= 200);
alter table public.law_firm_applications add column if not exists short_address text check (short_address ~ '^[A-Z]{4}[0-9]{4}$');   -- the Saudi national short address
alter table public.law_firm_applications add column if not exists map_url text check (length(map_url) <= 300);
alter table public.law_firms add column if not exists address text check (length(address) <= 300);
alter table public.law_firms add column if not exists short_address text check (short_address ~ '^[A-Z]{4}[0-9]{4}$');
alter table public.law_firms add column if not exists map_url text check (length(map_url) <= 300);
alter table public.law_firm_applications add column if not exists applicant_role text check (applicant_role in ('owner','partner','manager','lawyer'));
alter table public.law_firm_applications add column if not exists applicant_license text check (length(applicant_license) <= 60);
alter table public.law_firm_applications add column if not exists consents jsonb not null default '{}';
alter table public.law_firm_applications add column if not exists checks jsonb not null default '{}';   -- the team's verification
alter table public.law_firm_applications add column if not exists check_note text check (length(check_note) <= 1000);
alter table public.law_firm_applications add column if not exists verified_at timestamptz;

-- the questionnaire (anon, from the website)
drop function if exists public.law_firm_apply(text, text, text, text, text, text, text[], text);
create or replace function public.law_firm_apply(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare t text := btrim(coalesce(p->>'firm_type', '')); arr text[]; langs text[]; ph text := regexp_replace(coalesce(p->>'phone', ''), '[\s-]', '', 'g');
        sa text := upper(replace(btrim(coalesce(p->>'short_address', '')), ' ', '')); mu text := nullif(btrim(coalesce(p->>'map_url', '')), ''); wb text := nullif(btrim(coalesce(p->>'website', '')), '');
begin
  if coalesce((p->'consents'->>'licence')::boolean, false) is not true or coalesce((p->'consents'->>'confidential')::boolean, false) is not true
     or coalesce((p->'consents'->>'accurate')::boolean, false) is not true or coalesce((p->'consents'->>'verify')::boolean, false) is not true then
    raise exception 'وافق على الإقرارات الأربعة لإرسال الطلب'; end if;
  if t not in ('individual','professional_company','foreign') then raise exception 'اختر نوع المكتب'; end if;
  if t = 'professional_company' and length(btrim(coalesce(p->>'cr_no', ''))) < 5 then raise exception 'اكتب رقم سجل الشركة المهنية'; end if;
  if length(btrim(coalesce(p->>'name', ''))) < 3 then raise exception 'اكتب اسم المكتب'; end if;
  if btrim(coalesce(p->>'license_no', '')) !~ '^[0-9A-Za-z/ -]{3,40}$' then raise exception 'رقم ترخيص المكتب غير صحيح'; end if;
  if btrim(coalesce(p->>'applicant_license', '')) !~ '^[0-9A-Za-z/ -]{3,40}$' then raise exception 'رقم رخصة المحاماة غير صحيح'; end if;
  if coalesce(p->>'applicant_role', '') not in ('owner','partner','manager','lawyer') then raise exception 'اختر صفتك في المكتب'; end if;
  if length(btrim(coalesce(p->>'contact', ''))) < 5 then raise exception 'اكتب اسمك الكامل'; end if;
  if coalesce(p->>'email', '') !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'البريد الإلكتروني غير صحيح'; end if;
  if ph !~ '^(05[0-9]{8}|\+?9665[0-9]{8})$' then raise exception 'رقم الجوال بصيغة 05XXXXXXXX'; end if;
  if length(btrim(coalesce(p->>'city', ''))) < 2 then raise exception 'اختر المدينة'; end if;
  if length(btrim(coalesce(p->>'address', ''))) < 5 then raise exception 'اكتب عنوان المكتب (الحي والشارع)'; end if;
  if sa <> '' and sa !~ '^[A-Z]{4}[0-9]{4}$' then raise exception 'العنوان الوطني المختصر 4 حروف ثم 4 أرقام، مثل RRRD2929'; end if;
  if mu is not null and mu !~* '^https://[^\s]{6,290}$' then raise exception 'رابط الخرائط يبدأ بـ https://'; end if;
  if wb is not null and wb !~* '^(https?://)?[a-z0-9-]+(\.[a-z0-9-]+)+(/[^\s]*)?$' then raise exception 'الموقع الإلكتروني غير صحيح'; end if;
  if coalesce((p->>'lawyers_count')::int, 0) < 1 then raise exception 'اكتب عدد المحامين المرخصين في المكتب'; end if;
  arr := array(select left(btrim(x), 60) from jsonb_array_elements_text(coalesce(p->'specialties', '[]')) x where btrim(x) <> '' limit 15);
  if coalesce(array_length(arr, 1), 0) = 0 then raise exception 'اختر تخصصا واحدا على الأقل'; end if;
  langs := array(select left(btrim(x), 30) from jsonb_array_elements_text(coalesce(p->'languages', '[]')) x where btrim(x) <> '' limit 8);
  if (select count(*) from public.law_firm_applications where status = 'new') >= 200 then raise exception 'استقبال الطلبات متوقف مؤقتا، تواصل معنا'; end if;
  if exists(select 1 from public.law_firm_applications where status = 'new' and lower(btrim(license_no)) = lower(btrim(p->>'license_no'))) then raise exception 'وصلنا طلب بهذا الترخيص، سنتواصل معكم'; end if;
  insert into public.law_firm_applications(name, license_no, city, specialties, contact_name, email, phone, note, firm_type, cr_no, address, founded_year, lawyers_count,
    languages, website, applicant_role, applicant_license, consents, short_address, map_url)
  values (btrim(p->>'name'), btrim(p->>'license_no'), btrim(p->>'city'), arr, btrim(p->>'contact'), btrim(p->>'email'), ph, nullif(btrim(coalesce(p->>'note', '')), ''),
    t, nullif(btrim(coalesce(p->>'cr_no', '')), ''), btrim(p->>'address'), nullif(p->>'founded_year', '')::int, (p->>'lawyers_count')::int,
    langs, wb, p->>'applicant_role', btrim(p->>'applicant_license'),
    jsonb_build_object('licence', true, 'confidential', true, 'accurate', true, 'verify', true, 'at', now()), nullif(sa, ''), mu);
end $$;
revoke all on function public.law_firm_apply(jsonb) from public;
grant execute on function public.law_firm_apply(jsonb) to anon, authenticated;

-- the team records each verification step; a firm is approved only when every step is done
create or replace function public.law_app_checks_needed(a public.law_firm_applications) returns text[] language sql immutable set search_path = public as $$
  select array['applicant_license','firm_license','call'] || case when a.firm_type = 'professional_company' then array['cr'] else '{}'::text[] end
$$;
revoke all on function public.law_app_checks_needed(public.law_firm_applications) from public, anon, authenticated;
create or replace function public.platform_law_app_check(p_id uuid, p_key text, p_ok boolean, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare a public.law_firm_applications;
begin
  perform public.platform_need('subs');
  if p_key not in ('applicant_license','firm_license','cr','call') then raise exception 'بند تحقق غير معروف'; end if;
  update public.law_firm_applications set checks = case when p_ok then checks || jsonb_build_object(p_key, jsonb_build_object('at', now(), 'by', (select username from public.platform_admins where user_id = auth.uid())))
                                                          else checks - p_key end,
         check_note = coalesce(nullif(btrim(coalesce(p_note, '')), ''), check_note)
   where id = p_id and status = 'new' returning * into a;
  if not found then raise exception 'الطلب غير موجود أو تمت معالجته'; end if;
  update public.law_firm_applications set verified_at = case when (select bool_and(checks ? k) from unnest(public.law_app_checks_needed(a)) k) then now() end where id = p_id;
end $$;
revoke all on function public.platform_law_app_check(uuid, text, boolean, text) from public, anon;
grant execute on function public.platform_law_app_check(uuid, text, boolean, text) to authenticated;

-- approving an application needs every verification step
create or replace function public.law_app_verified_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'approved' and old.status <> 'approved' and new.verified_at is null then
    raise exception 'أكمل التحقق من بيانات المتقدم والمكتب قبل القبول'; end if;
  return new;
end $$;
drop trigger if exists law_app_verified_guard on public.law_firm_applications;
create trigger law_app_verified_guard before update of status on public.law_firm_applications for each row execute function public.law_app_verified_guard();
revoke all on function public.law_app_verified_guard() from public, anon, authenticated;
-- the firm's place reaches its card: the approval copies it, and companies see the address and the map link
create or replace function public.law_app_place_copy() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'approved' and old.status <> 'approved' and new.firm_id is not null then
    update public.law_firms set address = coalesce(address, new.address), short_address = coalesce(short_address, new.short_address), map_url = coalesce(map_url, new.map_url),
           website = coalesce(website, new.website), city = coalesce(city, new.city) where id = new.firm_id;
  end if;
  return new;
end $$;
drop trigger if exists law_app_place_copy on public.law_firm_applications;
create trigger law_app_place_copy after update of status on public.law_firm_applications for each row execute function public.law_app_place_copy();
revoke all on function public.law_app_place_copy() from public, anon, authenticated;
create or replace function public.law_firms_list() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'name_en', f.name_en, 'license_no', f.license_no, 'city', f.city,
           'specialties', f.specialties, 'about', f.about, 'website', f.website, 'phone', f.phone, 'address', f.address, 'map_url', f.map_url,
           'rating', (select round(avg(r.rating)::numeric, 1) from public.law_firm_requests r where r.firm_id = f.id and r.rating is not null),
           'ratings', (select count(*) from public.law_firm_requests r where r.firm_id = f.id and r.rating is not null)) order by f.name), '[]')
    from public.law_firms f where f.active and exists(select 1 from public.legal_cos())
$$;
notify pgrst, 'reload schema';
