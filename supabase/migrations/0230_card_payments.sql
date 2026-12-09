-- 0230: paying the Waad subscription by card through Moyasar (owner's decision 2026-12-09). The owner/admin of a company picks a plan
-- (monthly, or a year = 10 months) and pays in Moyasar's form inside Waad. Waad never sees the card: the form sends it to Moyasar
-- with the publishable key. The payment counts only after the server function «pay» fetches it from Moyasar with the secret key
-- (kept as a server secret, never in the page) and finds it paid, in SAR, with the exact amount and this request's id; then
-- card_pay_confirm (service role only) records the platform payment and extends the subscription, once. The amount is computed here
-- from the plan and the active employees, never taken from the page.

alter table public.platform_settings add column if not exists card_pay_on boolean not null default false;
alter table public.platform_settings add column if not exists moyasar_pk text check (moyasar_pk is null or moyasar_pk ~ '^pk_(test|live)_[A-Za-z0-9]{10,80}$');

create table if not exists public.card_payments (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  plan_id uuid not null references public.platform_plans(id),
  yearly boolean not null default false,
  employees int not null,
  amount numeric(12,2) not null check (amount > 0),
  days int not null check (days > 0),
  status text not null default 'created' check (status in ('created','paid','failed')),
  moyasar_id text unique,
  message text,
  payment_id uuid references public.platform_payments(id) on delete set null,
  created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now(),
  paid_at timestamptz
);
create index if not exists card_payments_co on public.card_payments(company_id, created_at desc);
create index if not exists card_payments_plan on public.card_payments(plan_id);
create index if not exists card_payments_pay on public.card_payments(payment_id);
alter table public.card_payments enable row level security;
create policy card_payments_read on public.card_payments for select using (company_id in (select public.role_cos(array['owner','admin'])));
grant select on public.card_payments to authenticated;

-- the plans a company can pay by card, priced for its active employees
create or replace function public.card_plans(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare n int; st public.platform_settings;
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into st from public.platform_settings limit 1;
  select count(*) into n from public.employees where company_id = p_company and (end_date is null or end_date >= public.riyadh_today());
  return jsonb_build_object('on', coalesce(st.card_pay_on, false) and st.moyasar_pk is not null, 'test', coalesce(st.moyasar_pk like 'pk_test_%', false), 'employees', n,
    'plans', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'tier', p.tier, 'max', p.max_employees,
        'monthly', public.plan_quote(p.price, p.included_employees, p.extra_price, n), 'yearly', public.plan_quote(p.price, p.included_employees, p.extra_price, n, true),
        'fits', p.max_employees is null or n <= p.max_employees) order by p.price)
      from public.platform_plans p where p.active and coalesce(p.tier, '') <> 'enterprise' and p.price > 0), '[]'));
end $$;

-- start a card payment: the amount is fixed here; the form gets it with the publishable key and this request's id
create or replace function public.card_pay_start(p_company uuid, p_plan uuid, p_yearly boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
declare st public.platform_settings; pl public.platform_plans; n int; amt numeric; d int; v_id uuid;
begin
  if not public.has_role(p_company, array['owner','admin']) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  select * into st from public.platform_settings limit 1;
  if not coalesce(st.card_pay_on, false) or st.moyasar_pk is null then raise exception 'الدفع بالبطاقة غير متاح حاليا، تواصل مع إدارة وعد'; end if;
  select * into pl from public.platform_plans where id = p_plan and active and coalesce(tier, '') <> 'enterprise' and price > 0;
  if not found then raise exception 'الباقة غير متاحة للدفع بالبطاقة'; end if;
  select count(*) into n from public.employees where company_id = p_company and (end_date is null or end_date >= public.riyadh_today());
  if pl.max_employees is not null and n > pl.max_employees then raise exception 'عدد موظفيك (%) أكثر من حد الباقة (%)، اختر باقة أكبر', n, pl.max_employees; end if;
  -- at most 10 unfinished attempts a day per company
  if (select count(*) from public.card_payments where company_id = p_company and status = 'created' and created_at > now() - interval '1 day') >= 10 then
    raise exception 'محاولات كثيرة اليوم، حاول غدا أو تواصل مع إدارة وعد'; end if;
  amt := public.plan_quote(pl.price, pl.included_employees, pl.extra_price, n, coalesce(p_yearly, false));
  d := case when p_yearly then 365 else coalesce(pl.period_days, 30) end;
  insert into public.card_payments(company_id, plan_id, yearly, employees, amount, days) values (p_company, pl.id, coalesce(p_yearly, false), n, amt, d)
  returning card_payments.id into v_id;
  return jsonb_build_object('id', v_id, 'amount', amt, 'halalas', (amt * 100)::bigint, 'pk', st.moyasar_pk,
    'description', 'اشتراك وعد · ' || pl.name || case when p_yearly then ' · سنة' else ' · شهر' end || ' · ' || (select name from public.companies where id = p_company));
end $$;

-- record a paid card payment (called only by the server function after it fetched the payment from Moyasar)
create or replace function public.card_pay_confirm(p_id uuid, p_moyasar_id text, p_status text, p_halalas bigint, p_currency text, p_message text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.card_payments; s public.company_subscriptions; pl public.platform_plans; v_from date; pay uuid;
begin
  select * into c from public.card_payments where id = p_id for update;
  if not found then raise exception 'غير موجود'; end if;
  if c.status = 'paid' then return jsonb_build_object('status', 'paid', 'again', true, 'sub_ends', (select sub_ends from public.company_subscriptions where company_id = c.company_id)); end if;
  if p_status is distinct from 'paid' then
    update public.card_payments set status = 'failed', moyasar_id = coalesce(moyasar_id, p_moyasar_id), message = left(p_message, 300) where id = c.id;
    return jsonb_build_object('status', 'failed', 'message', p_message);
  end if;
  if p_currency is distinct from 'SAR' or p_halalas is distinct from (c.amount * 100)::bigint then raise exception 'المبلغ أو العملة لا يطابقان الطلب'; end if;
  select * into pl from public.platform_plans where id = c.plan_id;
  insert into public.platform_payments(company_id, amount, paid_on, method, plan_id, days, note, created_by)
  values (c.company_id, c.amount, public.riyadh_today(), 'card', c.plan_id, c.days, 'ميسّر ' || p_moyasar_id || case when c.yearly then ' · سنوي' else ' · شهري' end, c.created_by)
  returning platform_payments.id into pay;
  select * into s from public.company_subscriptions where company_id = c.company_id for update;
  v_from := greatest(public.riyadh_today() - 1, case when s.status = 'active' then coalesce(s.sub_ends, public.riyadh_today() - 1) else public.riyadh_today() - 1 end);
  update public.company_subscriptions set status = 'active', sub_ends = v_from + c.days, trial_ends = null, plan_id = pl.id, plan = pl.name,
    modules = coalesce(pl.modules, modules), max_users = coalesce(pl.max_users, max_users), max_employees = coalesce(pl.max_employees, max_employees), updated_at = now()
   where company_id = c.company_id;
  update public.card_payments set status = 'paid', moyasar_id = p_moyasar_id, paid_at = now(), payment_id = pay, message = null where id = c.id;
  return jsonb_build_object('status', 'paid', 'sub_ends', v_from + c.days);
end $$;

-- the admin site: switch card payment on and set the publishable key (the secret key is a server secret, never stored here)
create or replace function public.platform_card_settings_set(p_on boolean, p_pk text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.platform_need('billing');
  if nullif(btrim(coalesce(p_pk, '')), '') is not null and btrim(p_pk) !~ '^pk_(test|live)_[A-Za-z0-9]{10,80}$' then raise exception 'المفتاح العام يبدأ بـ pk_test_ أو pk_live_ (لا تضع المفتاح السري هنا)'; end if;
  if coalesce(p_on, false) and nullif(btrim(coalesce(p_pk, '')), '') is null then raise exception 'أدخل المفتاح العام أولا'; end if;
  update public.platform_settings set card_pay_on = coalesce(p_on, false), moyasar_pk = nullif(btrim(coalesce(p_pk, '')), ''), updated_at = now() where id;
end $$;
create or replace function public.platform_card_settings() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_need('billing');
  return (select jsonb_build_object('on', card_pay_on, 'pk', moyasar_pk,
    'recent', coalesce((select jsonb_agg(x order by x->>'at' desc) from (select jsonb_build_object('company', co.name, 'amount', c.amount, 'status', c.status, 'yearly', c.yearly, 'at', c.created_at, 'moyasar', c.moyasar_id) x
       from public.card_payments c join public.companies co on co.id = c.company_id order by c.created_at desc limit 30) z), '[]')) from public.platform_settings limit 1);
end $$;

revoke all on function public.card_plans(uuid), public.card_pay_start(uuid, uuid, boolean), public.platform_card_settings_set(boolean, text), public.platform_card_settings() from public, anon;
grant execute on function public.card_plans(uuid), public.card_pay_start(uuid, uuid, boolean), public.platform_card_settings_set(boolean, text), public.platform_card_settings() to authenticated;
revoke all on function public.card_pay_confirm(uuid, text, text, bigint, text, text) from public, anon, authenticated;
grant execute on function public.card_pay_confirm(uuid, text, text, bigint, text, text) to service_role;
notify pgrst, 'reload schema';
