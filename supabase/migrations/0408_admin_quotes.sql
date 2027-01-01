-- 0408: the admin site: the quotation is sent from Waad (notes 10 and 21), and the smaller notes of the same review (18, 19, 20, 22, 23).
-- ================= 1. quotations =================
create table if not exists public.platform_quotes (
  id uuid primary key default gen_random_uuid(), no text not null unique, request_id uuid references public.site_requests(id) on delete set null, for_company uuid, company_name text not null check (length(company_name) between 1 and 200),
  to_name text check (length(to_name) <= 120), to_email text not null check (to_email ~* '^[^@\s]+@[^@\s]+\.[a-z]{2,}$' and length(to_email) <= 200), lang text not null default 'ar' check (lang in ('ar', 'en')),
  plan_id uuid references public.platform_plans(id) on delete set null, plan_name text not null, employees int not null check (employees between 1 and 100000), bill text not null check (bill in ('y', 'm')),
  month numeric not null, year numeric not null, discount numeric not null default 0 check (discount >= 0), reason text check (length(reason) <= 300), total numeric not null check (total > 0),
  seller jsonb not null, rate numeric not null default 0, expires_on date not null, status text not null default 'queued' check (status in ('queued', 'sent', 'failed')), tries int not null default 0,
  sent_at timestamptz, created_by uuid default auth.uid(), created_at timestamptz not null default now());
alter table public.platform_quotes enable row level security;
revoke all on public.platform_quotes from anon, authenticated;
create index if not exists platform_quotes_req on public.platform_quotes(request_id); create index if not exists platform_quotes_co on public.platform_quotes(for_company); create index if not exists platform_quotes_plan on public.platform_quotes(plan_id);
drop trigger if exists a0_view_guard on public.platform_quotes; create trigger a0_view_guard before insert or update or delete on public.platform_quotes for each row execute function public.view_guard();
drop trigger if exists z9_platform_act on public.platform_quotes; create trigger z9_platform_act after insert or update or delete on public.platform_quotes for each row execute function public.platform_act();

create or replace function public.platform_quote_need() returns void language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_guard();
  if not (public.platform_has('support') or public.platform_has('billing')) then raise exception 'ليست لديك هذه الصلاحية في لوحة الإدارة — اطلبها من مالك المنصة' using errcode = '42501'; end if;
end $$;
revoke all on function public.platform_quote_need() from public, anon, authenticated;
-- the price of a plan for so many people: a year paid once (ten months) or twelve instalments; shown before sending and worked out again when sent
create or replace function public.platform_quote_price(p_plan uuid, p_employees integer, p_bill text, p_discount numeric default 0) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare pl public.platform_plans; m numeric; y numeric; s jsonb;
begin
  perform public.platform_quote_need();
  select * into pl from public.platform_plans where id = p_plan and active and not coalesce(legacy, false);
  if pl.id is null then raise exception 'اختر الباقة'; end if;
  if coalesce(p_employees, 0) < 1 or p_employees > 100000 then raise exception 'اكتب عدد الموظفين'; end if;
  if pl.max_employees is not null and p_employees > pl.max_employees then raise exception 'عدد الموظفين (%) أكثر من حد الباقة (%)', p_employees, pl.max_employees; end if;
  if p_bill is null or p_bill not in ('y', 'm') then raise exception 'اختر طريقة الدفع'; end if;
  pl := public.plan_month(pl); m := round(public.plan_quote(pl.price, pl.included_employees, pl.extra_price, p_employees), 2);
  if m <= 0 then raise exception 'سعر هذه الباقة غير محدد'; end if;
  y := round(m * case when p_bill = 'y' then 10 else 12 end, 2);
  if coalesce(p_discount, 0) < 0 or coalesce(p_discount, 0) >= y then raise exception 'الخصم أقل من السعر'; end if;
  s := public.inv_snapshot(null, null);
  return jsonb_build_object('plan', pl.name, 'month', m, 'year', y, 'discount', coalesce(p_discount, 0), 'total', y - coalesce(p_discount, 0), 'rate', (s->>'rate')::numeric, 'seller', s->'seller', 'included', pl.included_employees, 'extra', pl.extra_price);
end $$;
create or replace function public.platform_quote_send(p jsonb) returns text language plpgsql security definer set search_path = public as $$
declare r public.site_requests; c public.companies; q jsonb; v_no text; n int; yr text := to_char(public.riyadh_today(), 'YYYY'); d numeric := coalesce(nullif(p->>'discount', '')::numeric, 0); ex date := coalesce(nullif(p->>'expires', '')::date, public.riyadh_today() + 30);
  em text := lower(btrim(coalesce(p->>'email', ''))); why text := nullif(btrim(p->>'reason'), '');
begin
  perform public.platform_quote_need();
  if nullif(p->>'request', '') is not null then select * into r from public.site_requests where id = (p->>'request')::uuid; if r.id is null then raise exception 'الطلب غير موجود'; end if; end if;
  if nullif(p->>'company', '') is not null then select * into c from public.companies where id = (p->>'company')::uuid; if c.id is null then raise exception 'المنشأة غير موجودة'; end if; end if;
  if r.id is null and c.id is null then raise exception 'اختر الطلب أو المنشأة'; end if;
  if em !~ '^[^@\s]+@[^@\s]+\.[a-z]{2,}$' then raise exception 'اكتب بريدا صحيحا للعميل'; end if;
  if ex <= public.riyadh_today() or ex > public.riyadh_today() + 180 then raise exception 'انتهاء العرض من الغد إلى 180 يوما'; end if;
  q := public.platform_quote_price(nullif(p->>'plan', '')::uuid, nullif(p->>'employees', '')::int, p->>'bill', d);
  if d > 0 then
    if why is null then raise exception 'اكتب سبب الخصم'; end if;
    if not public.platform_is_super() then raise exception 'الخصم يعتمده مالك منصة وعد' using errcode = '42501'; end if;
  end if;
  perform pg_advisory_xact_lock(hashtext('waad_quote'));
  if (select count(*) from public.platform_quotes where to_email = em and created_at > now() - interval '1 day') >= 5 then raise exception 'أُرسلت خمسة عروض لهذا البريد اليوم'; end if;
  select coalesce(max(substr(no, 8)::int), 0) + 1 into n from public.platform_quotes where no like 'Q-' || yr || '-%';
  v_no := 'Q-' || yr || '-' || public.pad_no(n, 4);
  insert into public.platform_quotes(no, request_id, for_company, company_name, to_name, to_email, lang, plan_id, plan_name, employees, bill, month, year, discount, reason, total, seller, rate, expires_on)
  values (v_no, r.id, c.id, coalesce(c.name, r.company), coalesce(nullif(btrim(p->>'name'), ''), r.name), em, case when coalesce(p->>'lang', r.lang) in ('ar') or coalesce(p->>'lang', r.lang) is null then 'ar' else 'en' end, (p->>'plan')::uuid, q->>'plan',
    (p->>'employees')::int, p->>'bill', (q->>'month')::numeric, (q->>'year')::numeric, d, why, (q->>'total')::numeric, q->'seller', (q->>'rate')::numeric, ex);
  return v_no;
end $$;
create or replace function public.platform_quotes_of(p_request uuid default null, p_company uuid default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_quote_need();
  return coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'no', q.no, 'plan', q.plan_name, 'employees', q.employees, 'bill', q.bill, 'total', q.total, 'discount', q.discount, 'email', q.to_email, 'expires', q.expires_on, 'status', q.status, 'at', q.created_at, 'sent', q.sent_at,
      'by', (select a.username from public.platform_admins a where a.user_id = q.created_by)) order by q.created_at desc)
    from public.platform_quotes q where (p_request is not null and q.request_id = p_request) or (p_company is not null and q.for_company = p_company)), '[]'::jsonb);
end $$;
create or replace function public.platform_quote_retry(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.platform_quote_need();
  update public.platform_quotes set status = 'queued', tries = 0 where id = p_id and status = 'failed' and expires_on >= public.riyadh_today();
  if not found then raise exception 'العرض غير موجود أو انتهت مدته'; end if;
end $$;
-- for the mail job only: what waits, and what happened to it. The request says «quotation sent» when the message has left, not before
create or replace function public.quotes_due() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(to_jsonb(x)), '[]'::jsonb) from (select id, no, company_name, to_name, to_email, lang, plan_name, employees, bill, month, year, discount, total, seller, rate, expires_on, public.riyadh_today() as today
    from public.platform_quotes where status = 'queued' and expires_on >= public.riyadh_today() order by created_at limit 20) x
$$;
create or replace function public.quote_done(p_id uuid, p_ok boolean) returns void language plpgsql security definer set search_path = public as $$
declare q public.platform_quotes;
begin
  select * into q from public.platform_quotes where id = p_id and status = 'queued' for update;
  if q.id is null then return; end if;
  if not coalesce(p_ok, false) then update public.platform_quotes set tries = tries + 1, status = case when tries >= 2 then 'failed' else 'queued' end where id = p_id; return; end if;
  update public.platform_quotes set status = 'sent', sent_at = now(), tries = tries + 1 where id = p_id;
  update public.site_requests set status = 'quoted', quote_amount = q.total, quote_on = public.riyadh_today() where id = q.request_id and status not in ('won', 'lost');
end $$;
do $$ declare f regprocedure; begin
  for f in select oid::regprocedure from pg_proc where pronamespace = 'public'::regnamespace and proname in ('platform_quote_price','platform_quote_send','platform_quotes_of','platform_quote_retry') loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f); end loop; end $$;
revoke all on function public.quotes_due(), public.quote_done(uuid, boolean) from public, anon, authenticated;

-- ================= 2. the smaller notes =================
do $$
declare x text[]; d text;
begin
  foreach x slice 1 in array array[
    -- who changed a company's subscription is shown to whoever may change it; amounts only to the finance right
    ['public.platform_client(uuid)', 'case when public.platform_has(''team'') then coalesce(', 'case when public.platform_has(''team'') or public.platform_has(''subs'') then coalesce('],
    ['public.platform_client(uuid)', 'where l.co = p_company order by l.id desc limit 100', 'where l.co = p_company and (public.platform_has(''team'') or public.platform_has(''billing'') or l.area not in (''platform_payments'', ''platform_refunds'', ''platform_quotes'')) order by l.id desc limit 100'],
    -- a company is not given more space than the store holds
    ['public.platform_file_quota_set(uuid, integer)', 'if not found then raise exception ''المنشأة بلا اشتراك''; end if;', 'if not found then raise exception ''المنشأة بلا اشتراك''; end if; if p_mb > (select storage_limit_mb from public.platform_settings where id) then raise exception ''المساحة أكبر من مخزن الملفات كله (% جيجابايت)'', round((select storage_limit_mb from public.platform_settings where id) / 1024.0, 1); end if;'],
    ['public.platform_reset_admin_password(text, text)', 'if length(coalesce(p_password, '''')) < 8 then raise exception ''كلمة المرور 8 أحرف على الأقل''; end if;', 'perform public.platform_pw_ok(p_password);'],
    -- a contract number belongs to one company
    ['public.platform_contract_save(uuid, uuid, text, text, date, date, date, integer, text)', 'if p_start is null then', 'if exists(select 1 from public.platform_contracts k where lower(k.contract_no) = lower(trim(p_no)) and k.company_id is distinct from p_company) then raise exception ''رقم العقد مسجل لمنشأة أخرى''; end if; if p_start is null then'],
    -- «last activity» is what people did: the jobs write in the log with nobody's name
    ['public.company_usage(uuid)', 'and entity <> ''company_subscriptions'')', 'and entity <> ''company_subscriptions'' and actor is not null)']] loop
    d := pg_get_functiondef(x[1]::regprocedure);
    if position(x[3] in d) > 0 then continue; end if;
    if (length(d) - length(replace(d, x[2], ''))) / length(x[2]) <> 1 then raise exception '0408: % is not as expected: %', x[1], left(x[2], 60); end if;
    execute replace(d, x[2], x[3]);
  end loop;
end $$;
create or replace function public.platform_pw_ok(p text) returns void language plpgsql immutable set search_path = public as $$
begin
  if length(coalesce(p, '')) < 12 then raise exception 'كلمة مرور فريق وعد 12 حرفا على الأقل'; end if;
  if p ~ '^\d+$' or p ~ '(.)\1{4}' or lower(p) ~ '(12345|23456|34567|45678|56789|abcdef|qwerty|password|waad|admin)' then raise exception 'كلمة المرور سهلة التخمين: تجنب الأرقام المتسلسلة والكلمات الشائعة'; end if;
end $$;
revoke all on function public.platform_pw_ok(text) from public, anon, authenticated;
notify pgrst, 'reload schema';
