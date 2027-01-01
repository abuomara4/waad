-- 0416: the ready quotation (the owner, 2 January 2027): a written letter whose company, plan, price and text are edited, with Waad's stamp
-- and signature, sent by e-mail or handed over as a file for WhatsApp. The sheet itself is drawn in one place: app/src/quote_doc.js.
alter table public.platform_quotes alter column to_email drop not null;
alter table public.platform_quotes add column if not exists to_phone text check (to_phone is null or to_phone ~ '^\+?[0-9]{8,15}$'),
  add column if not exists body jsonb not null default '{}'::jsonb check (jsonb_typeof(body) = 'object' and length(body::text) <= 12000), add column if not exists sign jsonb;
alter table public.platform_quotes drop constraint if exists platform_quotes_status_check;
alter table public.platform_quotes add constraint platform_quotes_status_check check (status in ('queued', 'sent', 'failed', 'shared'));
-- the signature, the stamp and the owner's usual wording: one row, read through the two functions below only
create table if not exists public.platform_offer (id boolean primary key default true check (id), sign_img text, stamp_img text, sign_name text check (length(sign_name) <= 120), sign_title text check (length(sign_title) <= 120),
  txt jsonb not null default '{}'::jsonb check (jsonb_typeof(txt) = 'object' and length(txt::text) <= 24000), updated_at timestamptz not null default now());
alter table public.platform_offer enable row level security;
revoke all on public.platform_offer from anon, authenticated;
drop trigger if exists a0_view_guard on public.platform_offer; create trigger a0_view_guard before insert or update or delete on public.platform_offer for each row execute function public.view_guard();
drop trigger if exists z9_platform_act on public.platform_offer; create trigger z9_platform_act after insert or update or delete on public.platform_offer for each row execute function public.platform_act();
insert into public.platform_offer(id) values (true) on conflict do nothing;
-- the pictures do not enter the log of the team's work
do $$ declare d text := pg_get_functiondef('public.platform_act()'::regprocedure); a text := '|sub_before|inv_data)$'; b text := '|sub_before|inv_data|sign|sign_img|stamp_img)$'; begin
  if position(b in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception '0416: platform_act is not as expected'; end if;
  execute replace(d, a, b); end $$;

create or replace function public.platform_offer_get() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare o public.platform_offer;
begin
  perform public.platform_quote_need();
  select * into o from public.platform_offer where id;
  return jsonb_build_object('txt', coalesce(o.txt, '{}'::jsonb), 'sign', case when public.platform_is_super() then jsonb_build_object('sign_img', o.sign_img, 'stamp_img', o.stamp_img, 'name', o.sign_name, 'title', o.sign_title) end);
end $$;
-- the keys given are changed, the others stay as they are; an empty value takes the picture out
create or replace function public.platform_offer_set(p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare k text; v text;
begin
  perform public.platform_guard();
  if not public.platform_is_super() then raise exception 'الختم والتوقيع ونص العرض الأساسي يحفظها مالك منصة وعد' using errcode = '42501'; end if;
  foreach k in array array['sign_img', 'stamp_img'] loop v := nullif(p->>k, '');
    if v is not null and (length(v) > 400000 or v !~ '^data:image/(png|webp|jpeg);base64,[A-Za-z0-9+/=]+$') then raise exception 'الصورة غير صالحة أو كبيرة: ارفع صورة PNG أو JPG'; end if; end loop;
  insert into public.platform_offer(id) values (true) on conflict do nothing;
  update public.platform_offer set sign_img = case when p ? 'sign_img' then nullif(p->>'sign_img', '') else sign_img end, stamp_img = case when p ? 'stamp_img' then nullif(p->>'stamp_img', '') else stamp_img end,
    sign_name = case when p ? 'name' then nullif(btrim(p->>'name'), '') else sign_name end, sign_title = case when p ? 'title' then nullif(btrim(p->>'title'), '') else sign_title end,
    txt = case when jsonb_typeof(p->'txt') = 'object' then txt || (p->'txt') else txt end, updated_at = now() where id;
end $$;

-- an agreed price (the owner's) takes the place of the list price: the whole year, as the customer pays it
drop function if exists public.platform_quote_price(uuid, integer, text, numeric);
create or replace function public.platform_quote_price(p_plan uuid, p_employees integer, p_bill text, p_discount numeric default 0, p_year numeric default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare pl public.platform_plans; m numeric; y numeric; s jsonb;
begin
  perform public.platform_quote_need();
  select * into pl from public.platform_plans where id = p_plan and active and not coalesce(legacy, false);
  if pl.id is null then raise exception 'اختر الباقة'; end if;
  if coalesce(p_employees, 0) < 1 or p_employees > 100000 then raise exception 'اكتب عدد الموظفين'; end if;
  if pl.max_employees is not null and p_employees > pl.max_employees then raise exception 'عدد الموظفين (%) أكثر من حد الباقة (%)', p_employees, pl.max_employees; end if;
  if p_bill is null or p_bill not in ('y', 'm') then raise exception 'اختر طريقة الدفع'; end if;
  pl := public.plan_month(pl); m := round(public.plan_quote(pl.price, pl.included_employees, pl.extra_price, p_employees), 2);
  if p_year is not null then
    if not public.platform_is_super() then raise exception 'السعر الخاص يعتمده مالك منصة وعد' using errcode = '42501'; end if;
    if p_year <= 0 or p_year > 100000000 then raise exception 'اكتب سعر السنة'; end if;
    y := round(p_year, 2); m := round(y / 12, 2);
  else
    if coalesce(m, 0) <= 0 then raise exception 'هذه الباقة بعرض سعر: اكتب سعر السنة المتفق عليه'; end if;
    y := round(m * case when p_bill = 'y' then 10 else 12 end, 2);
  end if;
  if coalesce(p_discount, 0) < 0 or coalesce(p_discount, 0) >= y then raise exception 'الخصم أقل من السعر'; end if;
  s := public.inv_snapshot(null, null);
  return jsonb_build_object('plan', pl.name, 'month', m, 'year', y, 'discount', coalesce(p_discount, 0), 'total', y - coalesce(p_discount, 0), 'rate', (s->>'rate')::numeric, 'seller', s->'seller', 'included', pl.included_employees, 'extra', pl.extra_price, 'modules', to_jsonb(pl.modules));
end $$;
create or replace function public.platform_quote_send(p jsonb) returns text language plpgsql security definer set search_path = public as $$
declare r public.site_requests; c public.companies; q jsonb; v_no text; n int; yr text := to_char(public.riyadh_today(), 'YYYY'); d numeric := coalesce(nullif(p->>'discount', '')::numeric, 0); ex date := coalesce(nullif(p->>'expires', '')::date, public.riyadh_today() + 30);
  em text := nullif(lower(btrim(coalesce(p->>'email', ''))), ''); why text := nullif(btrim(p->>'reason'), ''); ph text := nullif(regexp_replace(coalesce(p->>'phone', ''), '[^0-9+]', '', 'g'), ''); share boolean := coalesce(p->>'via', 'mail') = 'share'; nm text := nullif(btrim(p->>'company_name'), ''); sg jsonb; o public.platform_offer;
begin
  perform public.platform_quote_need();
  if nullif(p->>'request', '') is not null then select * into r from public.site_requests where id = (p->>'request')::uuid; if r.id is null then raise exception 'الطلب غير موجود'; end if; end if;
  if nullif(p->>'company', '') is not null then select * into c from public.companies where id = (p->>'company')::uuid; if c.id is null then raise exception 'المنشأة غير موجودة'; end if; end if;
  nm := coalesce(nm, c.name, r.company);
  if nm is null then raise exception 'اكتب اسم المنشأة'; end if;
  if length(nm) > 200 then raise exception 'اسم المنشأة طويل'; end if;
  if (not share and em is null) or em !~ '^[^@\s]+@[^@\s]+\.[a-z]{2,}$' then raise exception 'اكتب بريدا صحيحا للعميل'; end if;
  if ph !~ '^\+?[0-9]{8,15}$' then raise exception 'رقم الجوال غير صحيح'; end if;
  if ex <= public.riyadh_today() or ex > public.riyadh_today() + 180 then raise exception 'انتهاء العرض من الغد إلى 180 يوما'; end if;
  if p ? 'body' and (jsonb_typeof(p->'body') <> 'object' or length((p->'body')::text) > 12000) then raise exception 'نص العرض طويل'; end if;
  q := public.platform_quote_price(nullif(p->>'plan', '')::uuid, nullif(p->>'employees', '')::int, p->>'bill', d, nullif(p->>'year', '')::numeric);
  if d > 0 then
    if why is null then raise exception 'اكتب سبب الخصم'; end if;
    if not public.platform_is_super() then raise exception 'الخصم يعتمده مالك منصة وعد' using errcode = '42501'; end if;
  end if;
  if coalesce((p->>'signed')::boolean, false) then
    if not public.platform_is_super() then raise exception 'الختم والتوقيع يضعهما مالك منصة وعد' using errcode = '42501'; end if;
    select * into o from public.platform_offer where id;
    if o.sign_img is null and o.stamp_img is null then raise exception 'ارفع صورة التوقيع أو الختم أولا'; end if;
    sg := jsonb_build_object('sign_img', o.sign_img, 'stamp_img', o.stamp_img, 'name', o.sign_name, 'title', o.sign_title);
  end if;
  perform pg_advisory_xact_lock(hashtext('waad_quote'));
  if not share and (select count(*) from public.platform_quotes where to_email = em and status <> 'shared' and created_at > now() - interval '1 day') >= 5 then raise exception 'أُرسلت خمسة عروض لهذا البريد اليوم'; end if;
  select coalesce(max(substr(no, 8)::int), 0) + 1 into n from public.platform_quotes where no like 'Q-' || yr || '-%';
  v_no := 'Q-' || yr || '-' || public.pad_no(n, 4);
  insert into public.platform_quotes(no, request_id, for_company, company_name, to_name, to_email, to_phone, lang, plan_id, plan_name, employees, bill, month, year, discount, reason, total, seller, rate, expires_on, body, sign, status, sent_at)
  values (v_no, r.id, c.id, nm, coalesce(nullif(btrim(p->>'name'), ''), r.name), em, ph, case when coalesce(p->>'lang', r.lang) in ('ar') or coalesce(p->>'lang', r.lang) is null then 'ar' else 'en' end, (p->>'plan')::uuid, q->>'plan',
    (p->>'employees')::int, p->>'bill', (q->>'month')::numeric, (q->>'year')::numeric, d, why, (q->>'total')::numeric, q->'seller', (q->>'rate')::numeric, ex, coalesce(p->'body', '{}'::jsonb), sg, case when share then 'shared' else 'queued' end, case when share then now() end);
  if share then update public.site_requests set status = 'quoted', quote_amount = (q->>'total')::numeric, quote_on = public.riyadh_today() where id = r.id and status not in ('won', 'lost'); end if;
  return v_no;
end $$;
-- what the sheet is drawn from, for the mail job and for the admin site alike
create or replace function public.quote_sheet(q public.platform_quotes) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', q.id, 'no', q.no, 'company_name', q.company_name, 'to_name', q.to_name, 'to_email', q.to_email, 'to_phone', q.to_phone, 'lang', q.lang, 'plan_name', q.plan_name, 'employees', q.employees, 'bill', q.bill, 'month', q.month, 'year', q.year,
    'discount', q.discount, 'total', q.total, 'seller', q.seller, 'rate', q.rate, 'expires_on', q.expires_on, 'today', (q.created_at at time zone 'Asia/Riyadh')::date, 'body', q.body, 'sign', q.sign)
$$;
create or replace function public.quotes_due() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(public.quote_sheet(x) order by x.created_at), '[]'::jsonb) from (select * from public.platform_quotes where status = 'queued' and expires_on >= public.riyadh_today() order by created_at limit 20) x
$$;
create or replace function public.platform_quote_doc(p_no text) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare q public.platform_quotes;
begin
  perform public.platform_quote_need();
  select * into q from public.platform_quotes where no = p_no;
  if q.id is null then raise exception 'العرض غير موجود أو انتهت مدته'; end if;
  return public.quote_sheet(q);
end $$;
-- of one request, of one company, or the last hundred of all
create or replace function public.platform_quotes_of(p_request uuid default null, p_company uuid default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_quote_need();
  return coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'no', q.no, 'company', q.company_name, 'plan', q.plan_name, 'employees', q.employees, 'bill', q.bill, 'total', q.total, 'discount', q.discount, 'email', q.to_email, 'phone', q.to_phone, 'expires', q.expires_on, 'status', q.status, 'at', q.created_at, 'sent', q.sent_at,
      'by', (select a.username from public.platform_admins a where a.user_id = q.created_by)) order by q.created_at desc)
    from (select * from public.platform_quotes x where (p_request is null and p_company is null) or x.request_id = p_request or x.for_company = p_company order by x.created_at desc limit 100) q), '[]'::jsonb);
end $$;
do $$ declare f regprocedure; begin
  for f in select oid::regprocedure from pg_proc where pronamespace = 'public'::regnamespace and proname in ('platform_quote_price', 'platform_quote_send', 'platform_quotes_of', 'platform_quote_doc', 'platform_offer_get', 'platform_offer_set') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop; end $$;
revoke all on function public.quotes_due(), public.quote_sheet(public.platform_quotes) from public, anon, authenticated;
notify pgrst, 'reload schema';
