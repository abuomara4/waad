-- 0273: the law-firm application behind an «I am not a robot» check (Cloudflare Turnstile, owner's decision 2026-12-16: a flood of fake
-- applications is fully stopped). The website's form sends the application and the Turnstile token to the Edge Function «lawfirm»,
-- which verifies the token with Cloudflare (secret TURNSTILE_SECRET) and only then calls law_firm_apply_verified with the service key.
-- Safe roll-out: platform_settings.lawfirm_captcha (off by default) keeps today's direct anon path (law_firm_apply) open, so nothing
-- breaks before the owner sets Turnstile up; the admin site turns it on (platform_lawfirm_captcha_set) once the website carries the site
-- key and the function has its secret, and from then on the direct anon path refuses. Both paths keep the e-mail confirmation and the
-- daily limits per device and per address (0270): the checks moved unchanged into law_firm_apply_do, which nobody can call directly.

alter table public.platform_settings add column if not exists lawfirm_captcha boolean not null default false;

create or replace function public.law_firm_apply_do(p jsonb, p_ip text) returns void
language plpgsql security definer set search_path = public as $$
declare t text := btrim(coalesce(p->>'firm_type', '')); arr text[]; langs text[]; ph text := regexp_replace(coalesce(p->>'phone', ''), '[\s-]', '', 'g');
        sa text := upper(replace(btrim(coalesce(p->>'short_address', '')), ' ', '')); mu text := nullif(btrim(coalesce(p->>'map_url', '')), ''); wb text := nullif(btrim(coalesce(p->>'website', '')), '');
        em text := lower(btrim(coalesce(p->>'email', ''))); v_ip text := nullif(btrim(coalesce(p_ip, '')), ''); k_ip text; k_em text; tok text; aid uuid;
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
  if em !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(em) > 200 then raise exception 'البريد الإلكتروني غير صحيح'; end if;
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
  k_ip := 'ip:' || md5('law_firm_apply:' || coalesce(v_ip, 'unknown')); k_em := 'em:' || md5('law_firm_apply:' || em);
  perform pg_advisory_xact_lock(hashtext('law_firm_apply'));
  -- unconfirmed applications past their day are gone (with their unsent e-mail): they count toward nothing
  delete from public.mail_outbox o where o.kind = 'lawapply' and o.status = 'queued'
     and o.ref_id in (select a.id from public.law_firm_applications a where a.status = 'unconfirmed' and a.confirm_until < now());
  delete from public.law_firm_applications where status = 'unconfirmed' and confirm_until < now();
  delete from public.law_firm_apply_hits where at < now() - interval '1 day';
  -- one device: 5 a day; one address: 3 confirmation e-mails a day (nobody's inbox is flooded through Waad)
  if (select count(*) from public.law_firm_apply_hits where k = k_ip) >= 5 then raise exception 'طلبات كثيرة من هذا الجهاز اليوم، حاول غدا أو تواصل معنا'; end if;
  if (select count(*) from public.law_firm_apply_hits where k = k_em) >= 3 then raise exception 'أرسلنا رسائل تأكيد كثيرة لهذا البريد اليوم، افتح أحدثها أو حاول غدا'; end if;
  -- a storage ceiling on waiting confirmations only (each lasts a day); confirmed applications are never limited by them
  if (select count(*) from public.law_firm_applications where status = 'unconfirmed') >= 3000 then raise exception 'استقبال الطلبات متوقف مؤقتا، حاول بعد ساعات أو تواصل معنا'; end if;
  -- a confirmed application from this same address is already with the team (the address was proven by its owner)
  if exists(select 1 from public.law_firm_applications where status = 'new' and lower(email) = em) then raise exception 'وصلنا طلب مؤكد بهذا البريد، سنتواصل معكم'; end if;
  insert into public.law_firm_apply_hits(k) values (k_ip), (k_em);
  tok := encode(gen_random_bytes(32), 'hex');
  insert into public.law_firm_applications(name, license_no, city, specialties, contact_name, email, phone, note, firm_type, cr_no, address, founded_year, lawyers_count,
    languages, website, applicant_role, applicant_license, consents, short_address, map_url, status, confirm_hash, confirm_until)
  values (btrim(p->>'name'), btrim(p->>'license_no'), btrim(p->>'city'), arr, btrim(p->>'contact'), em, ph, nullif(btrim(coalesce(p->>'note', '')), ''),
    t, nullif(btrim(coalesce(p->>'cr_no', '')), ''), btrim(p->>'address'), nullif(p->>'founded_year', '')::int, (p->>'lawyers_count')::int,
    langs, wb, p->>'applicant_role', btrim(p->>'applicant_license'),
    jsonb_build_object('licence', true, 'confidential', true, 'accurate', true, 'verify', true, 'at', now()), nullif(sa, ''), mu,
    'unconfirmed', encode(sha256(convert_to(tok, 'UTF8')), 'hex'), now() + interval '24 hours')
  returning id into aid;
  insert into public.mail_outbox(company_id, kind, to_email, ref_id, payload)
  values (null, 'lawapply', em, aid, jsonb_build_object('token', tok, 'firm', btrim(p->>'name'), 'name', btrim(p->>'contact')));
end $$;
revoke all on function public.law_firm_apply_do(jsonb, text) from public, anon, authenticated, service_role;

-- the direct path (the page before Turnstile is set up): refused once the switch is on
create or replace function public.law_firm_apply(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare hdr text := nullif(current_setting('request.headers', true), ''); v_ip text;
begin
  if coalesce((select lawfirm_captcha from public.platform_settings limit 1), false) then
    raise exception 'أرسل الطلب من صفحة الموقع بعد التحقق من أنك لست روبوتا، حدث الصفحة وحاول مرة أخرى' using errcode = '42501'; end if;
  begin v_ip := nullif(trim(coalesce(hdr::json ->> 'cf-connecting-ip', hdr::json ->> 'x-real-ip', split_part(hdr::json ->> 'x-forwarded-for', ',', 1))), ''); exception when others then v_ip := null; end;
  perform public.law_firm_apply_do(p, v_ip);
end $$;
revoke all on function public.law_firm_apply(jsonb) from public;
grant execute on function public.law_firm_apply(jsonb) to anon, authenticated;

-- the Edge Function's path: only the service key (the function verified the Turnstile token and passes the visitor's address)
create or replace function public.law_firm_apply_verified(p jsonb, p_ip text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_ip is not null and (length(p_ip) > 45 or p_ip !~ '^[0-9a-fA-F:.]+$') then raise exception 'bad address' using errcode = '22023'; end if;
  perform public.law_firm_apply_do(p, p_ip);
end $$;
revoke all on function public.law_firm_apply_verified(jsonb, text) from public, anon, authenticated;
grant execute on function public.law_firm_apply_verified(jsonb, text) to service_role;

-- the admin site's switch (the «subs» permission, like the applications themselves)
create or replace function public.platform_lawfirm_captcha() returns boolean
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_need('subs');
  return coalesce((select lawfirm_captcha from public.platform_settings limit 1), false);
end $$;
revoke all on function public.platform_lawfirm_captcha() from public, anon;
grant execute on function public.platform_lawfirm_captcha() to authenticated;

create or replace function public.platform_lawfirm_captcha_set(p_on boolean) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  perform public.platform_need('subs');
  if p_on is null then raise exception 'p_on' using errcode = '22023'; end if;
  update public.platform_settings set lawfirm_captcha = p_on, updated_at = now();
  return p_on;
end $$;
revoke all on function public.platform_lawfirm_captcha_set(boolean) from public, anon;
grant execute on function public.platform_lawfirm_captcha_set(boolean) to authenticated;
