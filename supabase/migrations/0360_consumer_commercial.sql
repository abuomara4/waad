-- 0360 — the Consumer Protection Law and the Commercial Transactions Law, for the companies that use Waad (owner's decision 2026-12-26)
--   CPL = نظام حماية المستهلك, Umm al-Qura, published 27 November 2026: https://www.uqn.gov.sa/decisions-and-regulations/4002491
--   CTL = نظام المعاملات التجارية, Umm al-Qura, published 13 November 2026: https://www.uqn.gov.sa/decisions-and-regulations/4002380
-- Entry into force: both say «after 180 days have passed from the date of publication» (CPL art. 76/2, CTL art. 271). The day of publication is not
-- counted, so day 180 is 26 May 2027 (CPL) and 12 May 2027 (CTL), and each law applies from the next day. Each date lives in ONE function below
-- (the app's copy is CP6.CPL / CP6.CTL in consumer60pure.js; its test compares the two).
-- Until then the E-Commerce Law (M/126) applies to online sales: rescission within 7 days of receipt (art. 13), the consumer may rescind when delivery is
-- more than 15 days late, and must be told of a delay (art. 14). CPL art. 76/1 repeals it from the same day.
-- What the laws leave to their regulations (not issued yet) is never given a figure here.

create or replace function public.c60_patch(p_fn text, p_from text, p_to text, p_n int default 1) returns void language plpgsql set search_path = public as $$
declare d text; o oid; n int;
begin
  select p.oid into strict o from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_to in d) > 0 then return; end if;   -- already patched
  n := (length(d) - length(replace(d, p_from, ''))) / length(p_from);
  if n <> p_n then raise exception 'c60_patch: % has the text % times (expected %)', p_fn, n, p_n; end if;
  execute replace(d, p_from, p_to);
end $$;
revoke all on function public.c60_patch(text, text, text, int) from public, anon, authenticated;

-- ======================================================================================================================
-- 1. the dates, the company's settings, consumer or trader
-- ======================================================================================================================
create or replace function public.cpl_from() returns date language sql immutable set search_path = public as $$ select date '2027-05-27' $$;
create or replace function public.ctl_from() returns date language sql immutable set search_path = public as $$ select date '2027-05-13' $$;

create table if not exists public.consumer_settings (
  company_id uuid primary key references public.companies(id) on delete cascade,
  cpl_early date, ctl_early date,                                   -- the company applies the rules to itself from this day, before the law does
  complaints text check (length(complaints) <= 4000), complaints_email text check (length(complaints_email) <= 200),
  rescind_how text check (length(rescind_how) <= 2000),             -- how to give notice (art. 40/1-c); the regulation may add a procedure (art. 37/4)
  warranty_text text check (length(warranty_text) <= 2000),         -- the regulation will say what must be told and how (art. 45/2)
  extra_warranty text check (length(extra_warranty) <= 4000),       -- the terms of the additional warranty (art. 50/2)
  parts_text text check (length(parts_text) <= 1000),               -- the time spare parts and maintenance are provided (arts. 51, 52)
  updated_by uuid, updated_at timestamptz not null default now(),
  check (cpl_early is null or cpl_early < date '2100-01-01'), check (ctl_early is null or ctl_early < date '2100-01-01'));
alter table public.consumer_settings enable row level security;
revoke all on public.consumer_settings from public, anon, authenticated;
grant select on public.consumer_settings to authenticated;
drop policy if exists consumer_settings_r on public.consumer_settings;
create policy consumer_settings_r on public.consumer_settings for select using (company_id in (select public.my_cos()));

-- a duty applies to a sale made on p_day
create or replace function public.cpl_on(p_company uuid, p_day date) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(p_day >= least(public.cpl_from(), (select cpl_early from public.consumer_settings where company_id = p_company)), false) $$;
create or replace function public.ctl_on(p_company uuid, p_day date) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(p_day >= least(public.ctl_from(), (select ctl_early from public.consumer_settings where company_id = p_company)), false) $$;

create or replace function public.consumer_settings_set(p_company uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare s public.consumer_settings; x jsonb := coalesce(p, '{}'); k text; d date; f date;
begin
  if not coalesce(public.has_role(p_company, array['owner','admin','finance']), false) then raise exception 'للمالك ومدير النظام والمالية' using errcode = '42501'; end if;
  select * into s from public.consumer_settings where company_id = p_company; s.company_id := p_company;
  foreach k in array array['cpl_early','ctl_early'] loop
    if x ? k then
      d := nullif(x->>k, '')::date; f := case k when 'cpl_early' then public.cpl_from() else public.ctl_from() end;
      if d is not null and d is distinct from (case k when 'cpl_early' then s.cpl_early else s.ctl_early end) then
        if d < public.riyadh_today() then raise exception 'التطبيق المبكر يبدأ من اليوم أو بعده'; end if;
        if d >= f then raise exception 'النظام يسري تلقائيا من %، والتطبيق المبكر قبل هذا التاريخ', f; end if;
      end if;
      if k = 'cpl_early' then s.cpl_early := d; else s.ctl_early := d; end if;
    end if;
  end loop;
  foreach k in array array['complaints','complaints_email','rescind_how','warranty_text','extra_warranty','parts_text'] loop
    if x ? k then s := jsonb_populate_record(s, jsonb_build_object(k, nullif(btrim(coalesce(x->>k, '')), ''))); end if;
  end loop;
  if s.complaints_email is not null and s.complaints_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'البريد الإلكتروني غير صحيح'; end if;
  s.updated_by := (select auth.uid()); s.updated_at := now();
  insert into public.consumer_settings select s.* on conflict (company_id) do update set cpl_early = excluded.cpl_early, ctl_early = excluded.ctl_early, complaints = excluded.complaints,
    complaints_email = excluded.complaints_email, rescind_how = excluded.rescind_how, warranty_text = excluded.warranty_text, extra_warranty = excluded.extra_warranty,
    parts_text = excluded.parts_text, updated_by = excluded.updated_by, updated_at = excluded.updated_at;
end $$;

-- a consumer buys outside his own business (CPL art. 1); a company may be one, so a VAT number is only a hint. The company's own choice wins
alter table public.parties add column if not exists buyer_type text check (buyer_type is null or buyer_type in ('consumer', 'business'));
-- not set: a VAT number = trader, otherwise treated as a consumer (the safe side)
create or replace function public.cp_consumer(p_party uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select case when buyer_type is not null then buyer_type = 'consumer' else nullif(btrim(coalesce(vat_no, '')), '') is null end from public.parties where id = p_party), false) $$;

-- what the consumer must know about an item, and why it falls outside a rule
create table if not exists public.item_consumer (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null unique references public.items(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade,
  origin text check (length(origin) <= 60), brand text check (length(brand) <= 80),
  used_year boolean not null default false,                         -- a used product whose warranty was agreed at one year (art. 47/1)
  no_rescind text check (no_rescind in ('done_service','custom','press','digital','opened_media','dated_service', 'perishable','health','mixed','ecl_travel','auction','volatile')),
  no_warranty text check (no_warranty in ('court_sale','used_auction','live_animal')),   -- art. 44
  updated_at timestamptz not null default now());
create index if not exists item_consumer_co on public.item_consumer(company_id);
alter table public.item_consumer enable row level security;
revoke all on public.item_consumer from public, anon, authenticated;
grant select on public.item_consumer to authenticated;
drop policy if exists item_consumer_r on public.item_consumer;
create policy item_consumer_r on public.item_consumer for select using (company_id in (select public.my_cos()));
create or replace function public.item_consumer_set(p_item uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select company_id into c from public.items where id = p_item;
  if c is null or not coalesce(public.fin_can(c, 'items'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  insert into public.item_consumer(item_id, company_id, origin, brand, used_year, no_rescind, no_warranty)
  values (p_item, c, nullif(btrim(coalesce(p->>'origin', '')), ''), nullif(btrim(coalesce(p->>'brand', '')), ''), coalesce((p->>'used_year')::boolean, false), nullif(p->>'no_rescind', ''), nullif(p->>'no_warranty', ''))
  on conflict (item_id) do update set origin = excluded.origin, brand = excluded.brand, used_year = excluded.used_year, no_rescind = excluded.no_rescind, no_warranty = excluded.no_warranty, updated_at = now();
end $$;
-- the exceptions of art. 38 (from its day); the other six are in the E-Commerce Law's art. 13/2 and its regulation's art. 11, repealed on that day
create or replace function public.cp_exempt(p_reason text, p_cpl boolean) returns boolean language sql immutable set search_path = public as $$
  select coalesce(case when p_cpl then p_reason in ('done_service','custom','press','digital','opened_media','dated_service')
    else p_reason in ('custom','press','digital','opened_media','dated_service','perishable','health','mixed','ecl_travel','auction','volatile') end, false) $$;

-- ======================================================================================================================
-- 2. statutory warranty (CPL arts. 45 to 49)
-- ======================================================================================================================
-- the last day: two years from delivery for goods, one for a used product when agreed, one for a service (art. 47)
create or replace function public.stat_warranty_end(p_from date, p_service boolean, p_used_year boolean) returns date language sql immutable set search_path = public as $$
  select (p_from + case when coalesce(p_service, false) or coalesce(p_used_year, false) then interval '1 year' else interval '2 years' end)::date $$;
-- the day the customer received what an invoice sold: its shop order's delivery, else its last delivery note, else the invoice date
create or replace function public.sale_delivered_on(p_invoice uuid) returns date language sql stable security definer set search_path = public as $$
  select coalesce((select max((o.delivered_at at time zone 'Asia/Riyadh')::date) from public.shop_orders o where o.order_id = i.order_id),
                  (select max(d.date) from public.delivery_notes d where d.order_id = i.order_id and d.status = 'posted'), i.date) from public.sales_invoices i where i.id = p_invoice $$;
-- what the shop's buyer said he is (section 4 asks him)
alter table public.shop_orders add column if not exists buyer text not null default 'consumer' check (buyer in ('consumer', 'business')), add column if not exists cpl_ok_at timestamptz;
-- the day of the sale: the order's, the delivery's or the invoice's, whichever came first (goods often leave before their invoice)
create or replace function public.sale_day(p_invoice uuid) returns date language sql stable security definer set search_path = public as $$
  select least(i.date, public.sale_delivered_on(i.id), (select o.date from public.sales_orders o where o.id = i.order_id)) from public.sales_invoices i where i.id = p_invoice $$;
-- whom the sale was made to: in the company's own shop the buyer said it himself and was shown his rights; anywhere else, the customer's file
create or replace function public.sale_consumer(p_order uuid, p_party uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select o.buyer = 'consumer' from public.shop_orders o where o.order_id = p_order and o.channel_id is null order by o.created_at limit 1), public.cp_consumer(p_party)) $$;
create or replace function public.stat_warranty(p_company uuid, p_consumer boolean, p_item uuid, p_sold date, p_delivered date) returns date
language sql stable security definer set search_path = public as $$
  select case when p_delivered is not null and public.cpl_on(p_company, coalesce(p_sold, p_delivered)) and coalesce(p_consumer, false) and x.no_warranty is null
    then public.stat_warranty_end(p_delivered, i.type = 'service', x.used_year) end
    from public.items i left join public.item_consumer x on x.item_id = i.id where i.id = p_item and i.company_id = p_company $$;
-- the ticket's warranty: the later of the two; the company's own longer period is «ضمان إضافي» (art. 50)
select public.c60_patch('warranty_lookup', 'return jsonb_build_object(''sold'', i.date, ''months'', m, ''until'', public.warranty_end(i.date, m), ''valid'', coalesce(public.warranty_end(i.date, m) >= current_date, false));',
  'return (select jsonb_build_object(''sold'', i.date, ''months'', m, ''until'', greatest(w.own, w.st), ''valid'', coalesce(greatest(w.own, w.st) >= public.riyadh_today(), false), ''statutory'', w.st, ''own'', w.own,
      ''delivered'', public.sale_delivered_on(i.id))   -- 0360
    from (select public.warranty_end(i.date, m) own, public.stat_warranty(p_company, public.sale_consumer(i.order_id, i.party_id), p_item, public.sale_day(i.id), public.sale_delivered_on(i.id)) st) w);');

-- the repair order knows the sale it came from. A repair without a customer (the company's own stock) needs nobody's approval; its customer can be set later
select public.c60_patch('cs_rma_save', 'update public.cs_rma set serial =', 'update public.cs_rma set party_id = coalesce(party_id, par), serial =');
alter table public.cs_rma add column if not exists sale_invoice_id uuid references public.sales_invoices(id) on delete set null, add column if not exists sold_on date, add column if not exists delivered_on date,
  add column if not exists known_on date, add column if not exists statutory_until date, add column if not exists misuse text check (length(misuse) <= 1000);
create index if not exists cs_rma_sale_inv on public.cs_rma(sale_invoice_id);

create or replace function public.cs_rma_day(r public.cs_rma) returns date language sql immutable set search_path = public as $$ select (r.created_at at time zone 'Asia/Riyadh')::date $$;
-- inside the statutory warranty on the day it was brought in, reported in time (art. 49/1), and not shown to be the customer's misuse (art. 48)
create or replace function public.cs_rma_free(r public.cs_rma) returns boolean language sql immutable set search_path = public as $$
  select coalesce(r.statutory_until >= public.cs_rma_day(r) and r.misuse is null and (r.known_on is null or public.cs_rma_day(r) - r.known_on <= 60), false) $$;
-- the company's own warranty on the day it was brought in
create or replace function public.cs_rma_own(r public.cs_rma) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.warranty_end(coalesce((select date from public.sales_invoices where id = r.sale_invoice_id), r.sold_on), (select warranty_months from public.items where id = r.item_id)) >= public.cs_rma_day(r), false) $$;
create or replace function public.cs_rma_cp_trg() returns trigger language plpgsql security definer set search_path = public as $$
declare tk public.service_tickets; si public.sales_invoices;
begin
  if tg_op = 'INSERT' and new.ticket_id is not null then
    select * into tk from public.service_tickets where id = new.ticket_id;
    if new.sale_invoice_id is null and tk.item_id is not distinct from new.item_id then new.sale_invoice_id := tk.invoice_id; end if;
    new.known_on := coalesce(new.known_on, (tk.created_at at time zone 'Asia/Riyadh')::date);
  end if;
  if new.sale_invoice_id is not null then
    select * into si from public.sales_invoices where id = new.sale_invoice_id and company_id = new.company_id;
    new.sold_on := public.sale_day(si.id); if tg_op = 'INSERT' then new.delivered_on := public.sale_delivered_on(si.id); end if;
  end if;
  new.statutory_until := public.stat_warranty(new.company_id, new.party_id is not null and public.sale_consumer(si.order_id, new.party_id), new.item_id, new.sold_on, new.delivered_on);
  -- free by law: marked so; no longer free (misuse, told too late, other dates): the mark stays only where the company's own warranty covers it
  if public.cs_rma_free(new) then new.in_warranty := true;
  elsif tg_op = 'UPDATE' and public.cs_rma_free(old) then new.in_warranty := public.cs_rma_own(new); end if;
  if tg_op = 'UPDATE' and new.status in ('in_repair', 'repaired') and old.status not in ('in_repair', 'repaired') and new.kind <> 'inspect' and not new.in_warranty then
    if public.cs_rma_needs_ok(new) and not exists(select 1 from public.cs_rma_quotes q where q.rma_id = new.id and q.status = 'approved') then
      raise exception 'أبلغ العميل بأعمال الإصلاح ومدتها وتكلفتها وسجّل موافقته الصريحة قبل البدء (المادة 10 من نظام حماية المستهلك)'; end if;
  end if;
  return new;
end $$;

-- ======================================================================================================================
-- 3. the repair estimate and the customer's explicit approval (CPL art. 10/4)
-- ======================================================================================================================
create table if not exists public.cs_rma_quotes (
  id uuid primary key default gen_random_uuid(),
  rma_id uuid not null references public.cs_rma(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade,
  work text not null check (length(btrim(work)) between 3 and 2000), days int not null check (days between 0 and 365), amount numeric(14,2) not null check (amount >= 0),   -- VAT included (art. 11)
  status text not null default 'sent' check (status in ('sent','approved','declined','replaced')),
  sent_at timestamptz not null default now(), sent_by uuid default auth.uid(), sent_name text,
  decided_at timestamptz, how text check (how in ('portal','person','phone','whatsapp','email','signed')), person text check (length(person) <= 120), note text check (length(note) <= 500), recorded_by uuid);
create index if not exists cs_rma_quotes_rma on public.cs_rma_quotes(rma_id, sent_at);
create index if not exists cs_rma_quotes_co on public.cs_rma_quotes(company_id);
create unique index if not exists cs_rma_quotes_live on public.cs_rma_quotes(rma_id) where status in ('sent', 'approved');
alter table public.cs_rma_quotes enable row level security;
revoke all on public.cs_rma_quotes from public, anon, authenticated;
grant select on public.cs_rma_quotes to authenticated;
drop policy if exists cs_rma_quotes_r on public.cs_rma_quotes;
create policy cs_rma_quotes_r on public.cs_rma_quotes for select using (rma_id in (select id from public.cs_rma));

create or replace function public.cs_rma_needs_ok(r public.cs_rma) returns boolean language sql stable security definer set search_path = public as $$
  select public.cpl_on(r.company_id, public.cs_rma_day(r)) and r.party_id is not null and public.cp_consumer(r.party_id) $$;
drop trigger if exists cs_rma_cp on public.cs_rma;
create trigger cs_rma_cp before insert or update of status, party_id, sale_invoice_id, sold_on, delivered_on, known_on, misuse on public.cs_rma for each row execute function public.cs_rma_cp_trg();

create or replace function public.cs_rma_mine(p_rma uuid) returns public.cs_rma language plpgsql stable security definer set search_path = public as $$
declare r public.cs_rma;
begin
  select * into r from public.cs_rma where id = p_rma;
  if not found or not coalesce(public.cs_agent(r.company_id), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if r.branch_id is not null and not coalesce(public.branch_ok(r.company_id, r.branch_id), false) then raise exception 'غير مصرح بهذا الفرع' using errcode = '42501'; end if;
  return r;
end $$;
create or replace function public.cs_rma_quote_send(p_rma uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.cs_rma := public.cs_rma_mine(p_rma); v uuid;
begin
  perform 1 from public.cs_rma where id = p_rma for update;
  -- the work itself waits for the approval (cs_rma_cp_trg); a finished repair may still turn out billable, or dearer than approved, and then needs a new one
  if r.invoice_id is not null then raise exception 'يُرسل تقدير الإصلاح قبل فوترته'; end if;
  if length(btrim(coalesce(p->>'work', ''))) < 3 then raise exception 'اكتب أعمال الإصلاح اللازمة'; end if;
  if nullif(p->>'days', '') is null or nullif(p->>'amount', '') is null then raise exception 'اكتب مدة الإصلاح وتكلفته شاملة الضريبة'; end if;
  if (p->>'days')::int not between 0 and 365 or (p->>'amount')::numeric < 0 then raise exception 'المدة أو التكلفة غير صحيحة'; end if;
  if r.party_id is null then raise exception 'اختر العميل أولا'; end if;
  update public.cs_rma_quotes set status = 'replaced' where rma_id = p_rma and status in ('sent','approved');
  insert into public.cs_rma_quotes(rma_id, company_id, work, days, amount, sent_name) values (p_rma, r.company_id, btrim(p->>'work'), (p->>'days')::int, round((p->>'amount')::numeric, 2), public.signer_name(r.company_id)) returning id into v;
  return v;
end $$;
-- approval given to a member of staff: who, when and how
create or replace function public.cs_rma_quote_decide(p_quote uuid, p_ok boolean, p_how text, p_person text, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare q public.cs_rma_quotes;
begin
  select * into q from public.cs_rma_quotes where id = p_quote for update;
  if not found then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.cs_rma_mine(q.rma_id);
  if q.status <> 'sent' then raise exception 'هذا التقدير ليس بانتظار الموافقة'; end if;
  if p_ok is null then raise exception 'اختر الموافقة أو الرفض'; end if;
  if coalesce(p_how, '') not in ('person','phone','whatsapp','email','signed') then raise exception 'اختر كيف وصلت الموافقة'; end if;
  if length(btrim(coalesce(p_person, ''))) < 3 then raise exception 'اكتب اسم من وافق'; end if;
  update public.cs_rma_quotes set status = case when p_ok then 'approved' else 'declined' end, decided_at = now(), how = p_how, person = left(btrim(p_person), 120), note = nullif(left(btrim(coalesce(p_note, '')), 500), ''),
    recorded_by = (select auth.uid()) where id = p_quote;
end $$;
-- the customer's private link: his repair orders with their estimates, and his answer
create or replace function public.portal_repairs(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare l public.portal_links;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then return null; end if;
  select * into l from public.portal_links where token = p_token and revoked_at is null;
  if not found then return null; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('no', r.no, 'item', i.name, 'serial', r.serial, 'status', r.status, 'fault', r.fault, 'quote', q.id, 'work', q.work, 'days', q.days, 'amount', q.amount, 'state', q.status, 'at', q.sent_at, 'decided_at', q.decided_at) order by q.sent_at desc)
    from public.cs_rma r join public.cs_rma_quotes q on q.rma_id = r.id and q.status <> 'replaced' left join public.items i on i.id = r.item_id
   where r.company_id = l.company_id and r.party_id = l.party_id), '[]');
end $$;
create or replace function public.portal_repair_decide(p_token text, p_quote uuid, p_ok boolean, p_name text) returns void
language plpgsql security definer set search_path = public as $$
declare l public.portal_links; q public.cs_rma_quotes;
begin
  select * into l from public.portal_links where token = p_token and revoked_at is null and coalesce(p_token, '') ~ '^[0-9a-f]{64}$';
  if not found then raise exception 'الرابط غير صالح'; end if;
  select x.* into q from public.cs_rma_quotes x join public.cs_rma r on r.id = x.rma_id where x.id = p_quote and r.company_id = l.company_id and r.party_id = l.party_id for update of x;
  if not found or q.status <> 'sent' then raise exception 'هذا التقدير ليس بانتظار الموافقة'; end if;
  if p_ok is null then raise exception 'اختر الموافقة أو الرفض'; end if;
  if length(btrim(coalesce(p_name, ''))) < 3 then raise exception 'اكتب اسمك'; end if;
  update public.cs_rma_quotes set status = case when p_ok then 'approved' else 'declined' end, decided_at = now(), how = 'portal', person = left(btrim(p_name), 120) where id = p_quote;
end $$;
-- the sale behind the repair: delivery date, when he noticed, misuse the company can prove
create or replace function public.cs_rma_sale_set(p_rma uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.cs_rma := public.cs_rma_mine(p_rma); si public.sales_invoices; dl date := nullif(p->>'delivered_on', '')::date; kn date := nullif(p->>'known_on', '')::date; sd date; iv uuid := nullif(p->>'invoice', '')::uuid;
begin
  if r.invoice_id is not null then raise exception 'فُوتر أمر الإرجاع من قبل'; end if;
  if iv is not null then
    select * into si from public.sales_invoices where id = iv and company_id = r.company_id and status = 'posted' and party_id = r.party_id;
    if not found or not exists(select 1 from public.sales_invoice_lines where invoice_id = iv and item_id = r.item_id) then raise exception 'اختر فاتورة لهذا العميل فيها هذا الصنف'; end if;
    sd := public.sale_day(iv); dl := coalesce(dl, public.sale_delivered_on(iv));
  end if;
  if dl > public.riyadh_today() or kn > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if sd is not null and dl < sd then raise exception 'تاريخ التسليم بعد تاريخ البيع'; end if;
  if kn is not null and dl is not null and kn < dl then raise exception 'تاريخ العلم بالعيب بعد التسليم'; end if;
  if nullif(btrim(coalesce(p->>'misuse', '')), '') is not null and length(btrim(p->>'misuse')) < 10 then raise exception 'اكتب ما يثبت سوء الاستخدام'; end if;
  update public.cs_rma set sale_invoice_id = iv, sold_on = coalesce(sd, dl), delivered_on = dl, known_on = kn, misuse = nullif(btrim(coalesce(p->>'misuse', '')), ''), updated_at = now() where id = p_rma returning * into r;   -- the trigger works out the warranty
  return jsonb_build_object('statutory_until', r.statutory_until, 'free', public.cs_rma_free(r));
end $$;
-- what the repair screen shows
create or replace function public.cs_rma_consumer(p_rma uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r public.cs_rma := public.cs_rma_mine(p_rma);
begin
  return jsonb_build_object('consumer', r.party_id is not null and public.cp_consumer(r.party_id), 'needs_ok', public.cs_rma_needs_ok(r), 'free', public.cs_rma_free(r), 'statutory_until', r.statutory_until);
end $$;

-- the repair invoice: never for a repair the law makes free, never without the approval, never above it; it lists the work done (art. 15/2)
create or replace function public.cs_rma_bill_check(p_rma uuid, p_invoice uuid) returns void
language plpgsql stable security definer set search_path = public as $$
declare r public.cs_rma; a numeric; t numeric;
begin
  select * into r from public.cs_rma where id = p_rma;
  if public.cs_rma_free(r) then raise exception 'الإصلاح ضمن الضمان النظامي حتى % ولا يُفوتر على المستهلك (المادة 49 من نظام حماية المستهلك)', r.statutory_until; end if;
  if not public.cs_rma_needs_ok(r) then return; end if;
  select amount into a from public.cs_rma_quotes where rma_id = p_rma and status = 'approved';
  if a is null then raise exception 'لا تصدر فاتورة الإصلاح قبل موافقة العميل الصريحة على الأعمال والمدة والتكلفة (المادة 10 من نظام حماية المستهلك)'; end if;
  if p_invoice is not null then
    select total into t from public.sales_invoices where id = p_invoice;
    if t > a + 0.01 then raise exception 'الفاتورة % أعلى مما وافق عليه العميل (%)، أرسل تقديرا جديدا', t, a; end if;
  end if;
end $$;
select public.c60_patch('cs_rma_invoice', 'if r.party_id is null then raise exception ''اختر العميل أولا''; end if;', 'if r.party_id is null then raise exception ''اختر العميل أولا''; end if;
  perform public.cs_rma_bill_check(p_rma, null);   -- 0360');
select public.c60_patch('cs_rma_invoice', '''note'', ''أمر إرجاع وإصلاح '' || r.no)', '''note'', left(''أمر إرجاع وإصلاح '' || r.no || coalesce('' · أعمال الصيانة: '' || coalesce((select q.work from public.cs_rma_quotes q where q.rma_id = r.id and q.status = ''approved''), nullif(r.resolution, ''''), nullif(r.diagnosis, '''')), ''''), 900))');
select public.c60_patch('cs_rma_invoice', 'update public.cs_rma set invoice_id = iid', 'perform public.cs_rma_bill_check(p_rma, iid);
  update public.cs_rma set invoice_id = iid');

-- ======================================================================================================================
-- 4. the shop (CPL arts. 6, 28, 32, 35 to 41)
-- ======================================================================================================================
grant select (buyer, cpl_ok_at) on public.shop_orders to authenticated;
select public.c60_patch('shop_view', '''return_days'', s.shop_return_days, ''delivery_days'', s.shop_delivery_days))', '''return_days'', s.shop_return_days, ''delivery_days'', s.shop_delivery_days)),
    ''consumer'', (select jsonb_strip_nulls(jsonb_build_object(''on'', public.cpl_on(c.id, public.riyadh_today()), ''complaints'', x.complaints, ''complaints_email'', x.complaints_email, ''rescind_how'', x.rescind_how,
        ''warranty_text'', x.warranty_text, ''extra_warranty'', x.extra_warranty, ''parts_text'', x.parts_text)) from (select 1) o left join public.consumer_settings x on x.company_id = c.id)');
select public.c60_patch('shop_view', '''desc'', i.shop_desc, ''unit'', i.unit,', '''desc'', i.shop_desc, ''unit'', i.unit, ''type'', i.type, ''warranty_months'', i.warranty_months,
        ''about'', (select jsonb_strip_nulls(jsonb_build_object(''origin'', x.origin, ''brand'', x.brand, ''used_year'', nullif(x.used_year, false), ''no_warranty'', x.no_warranty,
            ''no_rescind'', case when public.cp_exempt(x.no_rescind, public.cpl_on(c.id, public.riyadh_today())) then x.no_rescind end)) from public.item_consumer x where x.item_id = i.id),');

-- the order keeps who bought and that the statements of art. 40 were shown to him and accepted (the seller carries the proof: 28/4, 40/3)
do $do$ declare d text; o oid; begin
  select p.oid into strict o from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'shop_order';
  d := pg_get_functiondef(o);
  if position('p_cpl' in d) = 0 then
    d := replace(d, 'p_pay text DEFAULT NULL::text)', 'p_pay text DEFAULT NULL::text, p_cpl jsonb DEFAULT NULL::jsonb)');
    d := replace(d, '  if (select count(*) from public.shop_hits where ip = v_ip', '  -- 0360
  if coalesce(p_cpl->>''buyer'', ''consumer'') not in (''consumer'', ''business'') then raise exception ''اختر صفة الشراء''; end if;
  if coalesce(p_cpl->>''buyer'', ''consumer'') = ''consumer'' and public.cpl_on(c.id, public.riyadh_today()) and not coalesce((p_cpl->>''ok'')::boolean, false) then
    raise exception ''اطّلع على حقك في الفسخ وعلى أن الطلب يلزمك بالدفع ثم أكّد، وإن لم يظهر لك البيان فحدّث الصفحة''; end if;
  if (select count(*) from public.shop_hits where ip = v_ip');
    d := replace(d, 'est_total, ip, terms_ok_at, deliver_by, pay_method)', 'est_total, ip, terms_ok_at, deliver_by, pay_method, buyer, cpl_ok_at)');
    d := replace(d, 'case when s.shop_delivery_days is not null then public.riyadh_today() + s.shop_delivery_days end,', 'case when s.shop_delivery_days is not null then public.riyadh_today() + s.shop_delivery_days
            when coalesce(p_cpl->>''buyer'', ''consumer'') = ''consumer'' then public.riyadh_today() + 15 end,   -- nothing agreed: 15 days (CPL art. 32/1; until then the E-Commerce Law art. 14/1)');
    d := replace(d, 'case when cardinality(coalesce(pm, ''{}'')) > 0 then p_pay end);', 'case when cardinality(coalesce(pm, ''{}'')) > 0 then p_pay end, coalesce(p_cpl->>''buyer'', ''consumer''), case when (p_cpl->>''ok'')::boolean then now() end);');
    if (length(d) - length(replace(d, 'p_cpl', ''))) / 5 <> 7 or position('buyer, cpl_ok_at)' in d) = 0 then raise exception '0360: shop_order was not patched as expected'; end if;
    drop function public.shop_order(text, text, text, text, text, text, text, jsonb, boolean, text);
    execute d;
  end if;
end $do$;
revoke all on function public.shop_order(text, text, text, text, text, text, text, jsonb, boolean, text, jsonb) from public;
grant execute on function public.shop_order(text, text, text, text, text, text, text, jsonb, boolean, text, jsonb) to anon, authenticated;
-- the period shown never ends before the statutory seven days (CPL art. 37/1; until then the E-Commerce Law art. 13/1)
select public.c60_patch('shop_order_delivered', 'return_until = case when s.shop_return_days is not null then d + s.shop_return_days end', 'return_until = case when o.buyer = ''consumer'' then d + greatest(coalesce(s.shop_return_days, 0), 7) when s.shop_return_days is not null then d + s.shop_return_days end');
-- a customer made from an order made for a business is a trader; a consumer's own order says nothing about a customer already on file
select public.c60_patch('shop_order_accept', 'insert into public.parties(company_id, kind, name, phone, email, city) values (o.company_id, ''customer'', o.name, replace(o.phone, '' '', ''''), o.email, o.city)',
  'insert into public.parties(company_id, kind, name, phone, email, city, buyer_type) values (o.company_id, ''customer'', o.name, replace(o.phone, '' '', ''''), o.email, o.city, case when o.channel_id is null then o.buyer end)');

-- the customer was told of a delay and the new date (art. 32/2)
create table if not exists public.delivery_delays (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade,
  shop_order_id uuid references public.shop_orders(id) on delete cascade, order_id uuid references public.sales_orders(id) on delete cascade,
  new_date date not null, reason text not null check (length(btrim(reason)) between 3 and 500), how text not null check (how in ('person','phone','whatsapp','email','letter')),
  told_on date not null, by_user uuid default auth.uid(), created_at timestamptz not null default now(), check (num_nonnulls(shop_order_id, order_id) = 1));
create index if not exists delivery_delays_co on public.delivery_delays(company_id);
create index if not exists delivery_delays_shop on public.delivery_delays(shop_order_id);
create index if not exists delivery_delays_order on public.delivery_delays(order_id);
alter table public.delivery_delays enable row level security;
revoke all on public.delivery_delays from public, anon, authenticated;
grant select on public.delivery_delays to authenticated;
drop policy if exists delivery_delays_r on public.delivery_delays;
create policy delivery_delays_r on public.delivery_delays for select using (company_id in (select public.perm_cos('sales')) and (order_id is null or order_id in (select id from public.sales_orders)));
create or replace function public.delivery_delay_add(p_kind text, p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare c uuid; b uuid; st boolean; v uuid; d date := nullif(p->>'new_date', '')::date; t date := coalesce(nullif(p->>'told_on', '')::date, public.riyadh_today());
begin
  if p_kind = 'shop' then select company_id, status <> 'rejected' and delivered_at is null into c, st from public.shop_orders where id = p_id;
  else select company_id, branch_id, kind = 'order' and status = 'open' into c, b, st from public.sales_orders where id = p_id; end if;
  if c is null or not coalesce(public.fin_can(c, 'sales'), false) or (b is not null and not coalesce(public.branch_ok(c, b), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not st then raise exception 'سُلّم هذا الطلب أو أُلغي'; end if;
  if d is null or d < t then raise exception 'اكتب التاريخ المتوقع للتسليم بعد تاريخ الإبلاغ'; end if;
  if t > public.riyadh_today() then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if length(btrim(coalesce(p->>'reason', ''))) < 3 then raise exception 'اكتب سبب التأخر'; end if;
  if coalesce(p->>'how', '') not in ('person','phone','whatsapp','email','letter') then raise exception 'اختر كيف أُبلغ العميل'; end if;
  insert into public.delivery_delays(company_id, shop_order_id, order_id, new_date, reason, how, told_on)
  values (c, case when p_kind = 'shop' then p_id end, case when p_kind <> 'shop' then p_id end, d, btrim(p->>'reason'), p->>'how', t) returning id into v;
  return v;
end $$;

-- ======================================================================================================================
-- 5. rescission (CPL arts. 32/3-4, 37 to 39)
-- ======================================================================================================================
create table if not exists public.rescissions (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade, no text not null,
  party_id uuid not null references public.parties(id), shop_order_id uuid references public.shop_orders(id) on delete set null, invoice_id uuid references public.sales_invoices(id), branch_id uuid references public.branches(id) on delete set null,
  basis text not null check (basis in ('remote','offsite','late')), kind text not null check (kind in ('goods','service')), items text check (length(items) <= 1000),
  contract_on date not null, received_on date, due_on date, notice_on date not null, notice_how text not null check (notice_how in ('email','whatsapp','letter','portal','form')),
  goodwill boolean not null default false,                          -- outside the statutory right, accepted by the company
  cpl boolean not null, goods_due date, refund_due date,
  goods_back_on date, goods_proof_on date, paid_method text not null check (paid_method in ('cash','card','transfer','cheque','other')),
  status text not null default 'open' check (status in ('open','refunded','refused','withdrawn')), refund_on date, refund_amount numeric(14,2) check (refund_amount >= 0), refund_method text check (refund_method in ('cash','card','transfer','cheque','other')),
  alt_reason text check (alt_reason in ('agreed','impossible')), alt_note text check (length(alt_note) <= 500), credit_note_id uuid references public.credit_notes(id) on delete set null, end_reason text check (length(end_reason) <= 1000),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), closed_by uuid, closed_at timestamptz, unique (company_id, no));
create index if not exists rescissions_co on public.rescissions(company_id, status);
create index if not exists rescissions_party on public.rescissions(party_id);
create index if not exists rescissions_shop on public.rescissions(shop_order_id);
create index if not exists rescissions_inv on public.rescissions(invoice_id);
create index if not exists rescissions_branch on public.rescissions(branch_id);
create index if not exists rescissions_cn on public.rescissions(credit_note_id);
alter table public.rescissions enable row level security;
revoke all on public.rescissions from public, anon, authenticated;
grant select on public.rescissions to authenticated;
drop policy if exists rescissions_r on public.rescissions;
create policy rescissions_r on public.rescissions for select using (company_id in (select public.perm_cos('sales')) and party_id in (select id from public.parties));
drop policy if exists rescissions_b on public.rescissions;
create policy rescissions_b on public.rescissions as restrictive for select using (branch_id is null or company_id in (select public.unscoped_cos()) or public.branch_ok(company_id, branch_id));

create or replace function public.rescission_mine(p_id uuid) returns public.rescissions language plpgsql security definer set search_path = public as $$
declare r public.rescissions;
begin
  select * into r from public.rescissions where id = p_id for update;
  if not found or not coalesce(public.fin_can(r.company_id, 'sales'), false) or (r.branch_id is not null and not coalesce(public.branch_ok(r.company_id, r.branch_id), false)) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return r;
end $$;
create or replace function public.rescission_open(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare r public.rescissions; o public.shop_orders; si public.sales_invoices; ex text; n int; nx int; td date := public.riyadh_today();
begin
  if not coalesce(public.fin_can(p_company, 'sales'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  r.company_id := p_company; r.basis := coalesce(nullif(p->>'basis', ''), 'remote'); r.kind := coalesce(nullif(p->>'kind', ''), 'goods'); r.goodwill := coalesce((p->>'goodwill')::boolean, false);
  r.party_id := nullif(p->>'party', '')::uuid; r.contract_on := nullif(p->>'contract_on', '')::date; r.received_on := nullif(p->>'received_on', '')::date; r.due_on := nullif(p->>'due_on', '')::date;
  r.notice_on := coalesce(nullif(p->>'notice_on', '')::date, td); r.notice_how := p->>'notice_how'; r.paid_method := p->>'paid_method'; r.items := nullif(left(btrim(coalesce(p->>'items', '')), 1000), '');
  if nullif(p->>'shop_order', '') is not null then
    select * into o from public.shop_orders where id = (p->>'shop_order')::uuid and company_id = p_company and status = 'accepted';
    if not found then raise exception 'طلب المتجر غير موجود أو لم يُقبل'; end if;
    if o.buyer = 'business' then raise exception 'هذا الطلب لنشاط تجاري، وحق الفسخ دون سبب للمستهلك فقط'; end if;
    r.shop_order_id := o.id; r.contract_on := (o.created_at at time zone 'Asia/Riyadh')::date; r.received_on := (o.delivered_at at time zone 'Asia/Riyadh')::date; r.due_on := coalesce(o.deliver_by, r.contract_on + 15);
    select party_id into r.party_id from public.sales_orders where id = o.order_id;
  end if;
  if nullif(p->>'invoice', '') is not null then
    select * into si from public.sales_invoices where id = (p->>'invoice')::uuid and company_id = p_company and status = 'posted';
    if not found or (r.party_id is not null and si.party_id <> r.party_id) then raise exception 'اختر فاتورة لهذا العميل'; end if;
    if not coalesce(public.branch_ok(p_company, si.branch_id), false) then raise exception 'غير مصرح بهذا الفرع' using errcode = '42501'; end if;
    r.invoice_id := si.id; r.branch_id := si.branch_id; r.party_id := si.party_id; r.contract_on := coalesce(r.contract_on, si.date);
  end if;
  -- one contract, one rescission, whether opened from its shop order or its invoice; the rest of its items only by choice
  if (o.id is not null or si.id is not null) and not coalesce((p->>'again')::boolean, false) then
    perform pg_advisory_xact_lock(hashtextextended('rsc:' || coalesce(o.order_id, si.order_id, si.id)::text, 0));
    if exists(select 1 from public.rescissions x left join public.shop_orders xo on xo.id = x.shop_order_id left join public.sales_invoices xi on xi.id = x.invoice_id where x.company_id = p_company and x.status in ('open','refunded')
       and (x.shop_order_id = o.id or x.invoice_id = si.id or coalesce(xo.order_id, xi.order_id) = coalesce(o.order_id, si.order_id))) then raise exception 'سُجّل فسخ لهذا الطلب من قبل'; end if;
  end if;
  if r.party_id is null or not exists(select 1 from public.parties where id = r.party_id and company_id = p_company and kind = 'customer') then raise exception 'اختر العميل'; end if;
  if not r.goodwill and not public.sale_consumer(coalesce(o.order_id, si.order_id), r.party_id) then raise exception 'هذا العميل تاجر، وحق الفسخ دون سبب للمستهلك فقط'; end if;
  if r.contract_on is null then raise exception 'اكتب تاريخ العقد'; end if;
  if r.contract_on > td or r.received_on > td or r.notice_on > td then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if r.received_on < r.contract_on or r.notice_on < r.contract_on then raise exception 'تاريخ العقد قبل الاستلام والإشعار'; end if;
  if coalesce(r.notice_how, '') not in ('email','whatsapp','letter','portal','form') then raise exception 'إشعار الفسخ يكون كتابة، اختر وسيلته'; end if;
  if coalesce(r.paid_method, '') not in ('cash','card','transfer','cheque','other') then raise exception 'اختر الطريقة التي دفع بها العميل'; end if;
  r.cpl := public.cpl_on(p_company, r.contract_on);
  if not r.goodwill then
    if r.basis = 'late' then
      r.due_on := coalesce(r.due_on, r.contract_on + 15);
      if r.received_on is not null then raise exception 'سُلّم الطلب، فالفسخ للتأخر لا ينطبق'; end if;
      if r.notice_on <= r.due_on then raise exception 'لم يفت موعد التسليم %', r.due_on; end if;
    else
      if r.basis = 'offsite' and not r.cpl then raise exception 'حق فسخ العقد خارج المحل يبدأ من تطبيق نظام حماية المستهلك'; end if;
      if r.kind = 'goods' and r.notice_on > r.received_on + 7 then raise exception 'انتهت مهلة الفسخ (7 أيام من الاستلام) في %', r.received_on + 7; end if;
      if r.kind = 'service' and r.notice_on > r.contract_on + 7 then raise exception 'انتهت مهلة الفسخ (7 أيام من العقد) في %', r.contract_on + 7; end if;
      ex := nullif(p->>'exception', '');
      if ex is null and o.id is not null then
        select count(*), count(*) filter (where public.cp_exempt(x.no_rescind, r.cpl)), max(x.no_rescind) into n, nx, ex from jsonb_array_elements(o.lines) l left join public.item_consumer x on x.item_id = (l->>'item')::uuid;
        if nx < n then ex := null; end if;
      end if;
      if public.cp_exempt(ex, r.cpl) then raise exception 'هذا العقد من العقود التي لا يشملها حق الفسخ، ويمكنك قبوله اختيارا من المنشأة'; end if;
    end if;
  end if;
  -- a late order still to come has nothing to give back; the periods belong to the new law
  if r.cpl then r.refund_due := r.notice_on + 14; if r.kind = 'goods' and r.basis <> 'late' then r.goods_due := r.notice_on + 7; end if; end if;
  r.no := public.next_doc_no(p_company, 'RSC');
  insert into public.rescissions(company_id, no, party_id, shop_order_id, invoice_id, branch_id, basis, kind, items, contract_on, received_on, due_on, notice_on, notice_how, goodwill, cpl, goods_due, refund_due, paid_method)
  values (p_company, r.no, r.party_id, r.shop_order_id, r.invoice_id, r.branch_id, r.basis, r.kind, r.items, r.contract_on, r.received_on, r.due_on, r.notice_on, r.notice_how, r.goodwill, r.cpl, r.goods_due, r.refund_due, r.paid_method) returning id into r.id;
  return r.id;
end $$;
create or replace function public.rescission_goods(p_id uuid, p_back date, p_proof date) returns void
language plpgsql security definer set search_path = public as $$
declare r public.rescissions := public.rescission_mine(p_id);
begin
  if r.status <> 'open' then raise exception 'أُغلق هذا الفسخ'; end if;
  if p_back is null and p_proof is null then raise exception 'اكتب تاريخ الاستلام أو تاريخ إثبات الإرسال'; end if;
  if coalesce(p_back, p_proof) > public.riyadh_today() or p_proof > public.riyadh_today() or least(p_back, p_proof) < r.contract_on then raise exception 'التاريخ غير صحيح'; end if;
  update public.rescissions set goods_back_on = coalesce(p_back, goods_back_on), goods_proof_on = coalesce(p_proof, goods_proof_on) where id = p_id;
end $$;
-- the money went back: same method as he paid, unless he agreed in clear words or it was impossible (art. 39/3). The entry itself is the credit note and the payment voucher
create or replace function public.rescission_refund(p_id uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare r public.rescissions := public.rescission_mine(p_id); d date := coalesce(nullif(p->>'on', '')::date, public.riyadh_today()); a numeric := nullif(p->>'amount', '')::numeric; cn uuid := nullif(p->>'credit_note', '')::uuid;
begin
  if r.status <> 'open' then raise exception 'أُغلق هذا الفسخ'; end if;
  if d < r.notice_on or d > public.riyadh_today() then raise exception 'تاريخ الرد بين الإشعار واليوم'; end if;
  if a is null or a < 0 then raise exception 'اكتب المبلغ المردود'; end if;
  if coalesce(p->>'method', '') not in ('cash','card','transfer','cheque','other') then raise exception 'اختر طريقة الرد'; end if;
  if p->>'method' <> r.paid_method and (coalesce(p->>'alt', '') not in ('agreed','impossible') or length(btrim(coalesce(p->>'alt_note', ''))) < 3) then
    raise exception 'الرد بالطريقة التي دفع بها العميل، إلا إن وافق صراحة أو تعذرت، واكتب ما يثبت ذلك'; end if;
  if cn is not null and not exists(select 1 from public.credit_notes where id = cn and company_id = r.company_id and kind = 'sales' and party_id = r.party_id and (r.invoice_id is null or doc_id = r.invoice_id)) then raise exception 'الإشعار الدائن ليس لهذه الفاتورة'; end if;
  if cn is null and r.invoice_id is not null then raise exception 'أصدر الإشعار الدائن من الفاتورة أولا ثم اختره هنا'; end if;
  update public.rescissions set status = 'refunded', refund_on = d, refund_amount = round(a, 2), refund_method = p->>'method', alt_reason = case when p->>'method' <> paid_method then p->>'alt' end,
    alt_note = nullif(left(btrim(coalesce(p->>'alt_note', '')), 500), ''), credit_note_id = cn, closed_by = (select auth.uid()), closed_at = now() where id = p_id;
end $$;
create or replace function public.rescission_end(p_id uuid, p_status text, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.rescissions := public.rescission_mine(p_id);
begin
  if r.status <> 'open' then raise exception 'أُغلق هذا الفسخ'; end if;
  if coalesce(p_status, '') not in ('refused','withdrawn') then raise exception 'الحالة غير صحيحة'; end if;
  if length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'اكتب السبب'; end if;
  update public.rescissions set status = p_status, end_reason = left(btrim(p_reason), 1000), closed_by = (select auth.uid()), closed_at = now() where id = p_id;
end $$;

-- ======================================================================================================================
-- 6. recall: telling the authority within seven days of finding out (CPL art. 43). The company tells it itself; Waad keeps the dates
-- ======================================================================================================================
alter table public.stock_recalls add column if not exists found_on date, add column if not exists needs_notice boolean not null default true, add column if not exists no_notice_why text check (length(no_notice_why) <= 500),
  add column if not exists authority text check (length(authority) <= 120), add column if not exists authority_on date, add column if not exists authority_ref text check (length(authority_ref) <= 100), add column if not exists measures text check (length(measures) <= 2000);
create or replace function public.recall_authority_set(p_recall uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare r public.stock_recalls; f date; n date := nullif(p->>'authority_on', '')::date; need boolean := coalesce((p->>'needs_notice')::boolean, true); td date := public.riyadh_today();
begin
  select * into r from public.stock_recalls where id = p_recall for update;
  if not found or not coalesce(public.fin_can(r.company_id, 'stockadj'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.need_all_branches(r.company_id);
  f := coalesce(nullif(p->>'found_on', '')::date, r.found_on, (r.created_at at time zone 'Asia/Riyadh')::date);
  if f > td or n > td then raise exception 'التاريخ لا يكون في المستقبل'; end if;
  if not need and length(btrim(coalesce(p->>'no_notice_why', ''))) < 10 then raise exception 'اكتب لماذا لا يلزم إبلاغ الجهة المختصة'; end if;
  if need and n is not null then
    if n < f then raise exception 'تاريخ الإبلاغ بعد تاريخ الاكتشاف'; end if;
    if length(btrim(coalesce(p->>'authority', ''))) < 3 then raise exception 'اكتب اسم الجهة التي أُبلغت'; end if;
    if length(btrim(coalesce(p->>'measures', ''))) < 5 then raise exception 'اكتب التدابير التصحيحية المتخذة أو المزمعة'; end if;
  end if;
  update public.stock_recalls set found_on = f, needs_notice = need, no_notice_why = case when not need then btrim(p->>'no_notice_why') end, authority = case when need then nullif(btrim(coalesce(p->>'authority', '')), '') end,
    authority_on = case when need then n end, authority_ref = case when need then nullif(btrim(coalesce(p->>'authority_ref', '')), '') end, measures = nullif(btrim(coalesce(p->>'measures', '')), '') where id = p_recall;
end $$;

-- ======================================================================================================================
-- 7. purchases and sales between traders (CTL arts. 48, 58, 59)
-- ======================================================================================================================
-- «agreed otherwise» with one supplier or customer (58/3, 59/3); null = the law's period
create table if not exists public.trade_terms (
  id uuid primary key default gen_random_uuid(), party_id uuid not null unique references public.parties(id) on delete cascade, company_id uuid not null references public.companies(id) on delete cascade,
  waived boolean not null default false, notice_days int check (notice_days between 1 and 3650), suit_days int check (suit_days between 1 and 3650), hidden_days int check (hidden_days between 1 and 3650),
  note text not null check (length(btrim(note)) between 3 and 500), updated_at timestamptz not null default now());
create index if not exists trade_terms_co on public.trade_terms(company_id);
create table if not exists public.trade_claims (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies(id) on delete cascade, no text not null,
  kind text not null check (kind in ('short','defect','mismatch','hidden','excess')), party_id uuid not null references public.parties(id),
  receipt_id uuid references public.goods_receipts(id) on delete cascade, delivery_id uuid references public.delivery_notes(id) on delete cascade,
  delivered_on date not null, found_on date not null, detail text not null check (length(btrim(detail)) between 5 and 2000), amount numeric(14,2) check (amount >= 0),
  notify_by date, suit_by date, notified_on date, how text check (how in ('letter','email','whatsapp','hand')), ref text check (length(ref) <= 100),
  status text not null default 'open' check (status in ('open','settled','claimed','dropped')), result text check (length(result) <= 1000), closed_at timestamptz,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(), unique (company_id, no), check (num_nonnulls(receipt_id, delivery_id) = 1), check ((kind = 'excess') = (delivery_id is not null)));
create index if not exists trade_claims_co on public.trade_claims(company_id, status);
create index if not exists trade_claims_party on public.trade_claims(party_id);
create index if not exists trade_claims_gr on public.trade_claims(receipt_id);
create index if not exists trade_claims_dn on public.trade_claims(delivery_id);
alter table public.trade_terms enable row level security; alter table public.trade_claims enable row level security;
revoke all on public.trade_terms, public.trade_claims from public, anon, authenticated;
grant select on public.trade_terms, public.trade_claims to authenticated;
drop policy if exists trade_terms_r on public.trade_terms;
create policy trade_terms_r on public.trade_terms for select using (party_id in (select id from public.parties));
drop policy if exists trade_claims_r on public.trade_claims;
create policy trade_claims_r on public.trade_claims for select using ((company_id in (select public.perm_cos('purch')) and receipt_id in (select id from public.goods_receipts))
  or (company_id in (select public.perm_cos('sales')) and delivery_id in (select id from public.delivery_notes)));

create or replace function public.trade_terms_set(p_party uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare q public.parties;
begin
  select * into q from public.parties where id = p_party;
  if not found or not coalesce(public.fin_can(q.company_id, case q.kind when 'customer' then 'sales' else 'purch' end), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if coalesce((p->>'clear')::boolean, false) then delete from public.trade_terms where party_id = p_party; return; end if;
  if length(btrim(coalesce(p->>'note', ''))) < 3 then raise exception 'اكتب مرجع الاتفاق (العقد أو البند)'; end if;
  insert into public.trade_terms(party_id, company_id, waived, notice_days, suit_days, hidden_days, note)
  values (p_party, q.company_id, coalesce((p->>'waived')::boolean, false), nullif(p->>'notice_days', '')::int, nullif(p->>'suit_days', '')::int, nullif(p->>'hidden_days', '')::int, btrim(p->>'note'))
  on conflict (party_id) do update set waived = excluded.waived, notice_days = excluded.notice_days, suit_days = excluded.suit_days, hidden_days = excluded.hidden_days, note = excluded.note, updated_at = now();
end $$;
-- the last day to notify and the last day a claim is heard. Shortage, defect: 15 and 90 days (58/1). One that ordinary inspection does not show: one year (58/2).
-- Excess delivered by us: 15 days to notify the buyer, else 60 to claim it back (59)
create or replace function public.trade_dates(p_kind text, p_delivered date, t public.trade_terms, out notify_by date, out suit_by date) language sql immutable set search_path = public as $$
  select case when coalesce((t).waived, false) or p_kind = 'hidden' then null else p_delivered + coalesce((t).notice_days, 15) end,
         case when coalesce((t).waived, false) then null when p_kind = 'hidden' then coalesce(p_delivered + (t).hidden_days, (p_delivered + interval '1 year')::date)
              else p_delivered + coalesce((t).suit_days, case p_kind when 'excess' then 60 else 90 end) end $$;
create or replace function public.trade_claim_open(p_company uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare k text := coalesce(p->>'kind', ''); g public.goods_receipts; n public.delivery_notes; pt uuid; dl date; fo date := coalesce(nullif(p->>'found_on', '')::date, public.riyadh_today()); t public.trade_terms; a date; b date; v uuid; wh uuid;
begin
  if k not in ('short','defect','mismatch','hidden','excess') then raise exception 'اختر نوع الملاحظة'; end if;
  if not coalesce(public.fin_can(p_company, case k when 'excess' then 'sales' else 'purch' end), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if k = 'excess' then select * into n from public.delivery_notes where id = nullif(p->>'delivery', '')::uuid and company_id = p_company and status = 'posted'; pt := n.party_id; dl := n.date; wh := n.warehouse_id;
  else select * into g from public.goods_receipts where id = nullif(p->>'receipt', '')::uuid and company_id = p_company and status = 'posted'; pt := g.party_id; dl := g.date; wh := g.warehouse_id; end if;
  if pt is null then raise exception 'اختر سند الاستلام أو التسليم'; end if;
  if wh is not null and not coalesce(public.wh_ok(wh), false) then raise exception 'غير مصرح بهذا المستودع' using errcode = '42501'; end if;
  if k = 'excess' and public.cp_consumer(pt) then raise exception 'هذه المدد للبيع بين التجار'; end if;
  if fo > public.riyadh_today() or fo < dl then raise exception 'تاريخ الاكتشاف بين التسليم واليوم'; end if;
  if length(btrim(coalesce(p->>'detail', ''))) < 5 then raise exception 'اكتب وصف النقص أو العيب والكمية'; end if;
  if public.ctl_on(p_company, dl) then select * into t from public.trade_terms where party_id = pt; select * into a, b from public.trade_dates(k, dl, t); end if;
  insert into public.trade_claims(company_id, no, kind, party_id, receipt_id, delivery_id, delivered_on, found_on, detail, amount, notify_by, suit_by)
  values (p_company, public.next_doc_no(p_company, 'TCL'), k, pt, g.id, n.id, dl, fo, btrim(p->>'detail'), nullif(p->>'amount', '')::numeric, a, b) returning id into v;
  return v;
end $$;
create or replace function public.trade_claim_step(p_id uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare c public.trade_claims; d date := coalesce(nullif(p->>'on', '')::date, public.riyadh_today()); s text := p->>'status';
begin
  select * into c from public.trade_claims where id = p_id for update;
  if not found or not coalesce(public.fin_can(c.company_id, case c.kind when 'excess' then 'sales' else 'purch' end), false)
     or not coalesce(public.wh_ok(coalesce((select warehouse_id from public.goods_receipts where id = c.receipt_id), (select warehouse_id from public.delivery_notes where id = c.delivery_id))), true) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if c.status <> 'open' then raise exception 'أُغلقت هذه الملاحظة'; end if;
  if s is null then
    if c.notified_on is not null then raise exception 'سُجّل الإخطار من قبل'; end if;
    if d > public.riyadh_today() or d < c.delivered_on then raise exception 'تاريخ الإخطار بين التسليم واليوم'; end if;
    if coalesce(p->>'how', '') not in ('letter','email','whatsapp','hand') then raise exception 'اختر وسيلة الإخطار'; end if;
    update public.trade_claims set notified_on = d, how = p->>'how', ref = nullif(left(btrim(coalesce(p->>'ref', '')), 100), '') where id = p_id;
  else
    if s not in ('settled','claimed','dropped') then raise exception 'الحالة غير صحيحة'; end if;
    if length(btrim(coalesce(p->>'result', ''))) < 3 then raise exception 'اكتب النتيجة'; end if;
    update public.trade_claims set status = s, result = left(btrim(p->>'result'), 1000), closed_at = now() where id = p_id;
  end if;
end $$;

-- ======================================================================================================================
-- 8. the bell and the readiness list: run as the reader, so his departments and branches decide what is counted
-- ======================================================================================================================
create or replace function public.consumer_alerts(p_company uuid) returns jsonb language sql stable security invoker set search_path = public as $$
  with d as (select public.riyadh_today() t)
  select jsonb_build_object(
    'refund_late', (select count(*) from public.rescissions r where r.company_id = p_company and r.status = 'open' and r.refund_due < d.t and (r.goods_due is null or r.goods_back_on is not null or r.goods_proof_on is not null)),
    'refund_soon', (select count(*) from public.rescissions r where r.company_id = p_company and r.status = 'open' and r.refund_due between d.t and d.t + 5 and (r.goods_due is null or r.goods_back_on is not null or r.goods_proof_on is not null)),
    'recall', (select count(*) from public.stock_recalls r where r.company_id = p_company and r.needs_notice and r.authority_on is null and r.status = 'open'
                and coalesce(r.found_on, (r.created_at at time zone 'Asia/Riyadh')::date) >= least(public.cpl_from(), (select cpl_early from public.consumer_settings s where s.company_id = p_company))),
    'notify', (select count(*) from public.trade_claims c where c.company_id = p_company and c.status = 'open' and c.notified_on is null and c.notify_by <= d.t + 7),
    'suit', (select count(*) from public.trade_claims c where c.company_id = p_company and c.status = 'open' and c.suit_by between d.t and d.t + 30),
    'cheques', (select count(*) from public.cheques q where q.company_id = p_company and q.direction = 'in' and q.status = 'open' and q.due_date >= least(public.ctl_from(), (select ctl_early from public.consumer_settings s where s.company_id = p_company))
                and q.due_date + 180 <= d.t + 30)) from d where p_company in (select public.my_cos()) $$;
create or replace function public.consumer_ready(p_company uuid) returns jsonb language sql stable security invoker set search_path = public as $$
  select jsonb_build_object(
    'parties', (select count(*) from public.parties where company_id = p_company and kind = 'customer' and active is not false),
    'unset', (select count(*) from public.parties where company_id = p_company and kind = 'customer' and active is not false and buyer_type is null),
    'shop_items', (select count(*) from public.items where company_id = p_company and shop and active is not false),
    'no_about', (select count(*) from public.items i where i.company_id = p_company and i.shop and i.active is not false and i.type = 'stock' and not exists(select 1 from public.item_consumer x where x.item_id = i.id and x.origin is not null)),
    'own_warranty', (select count(*) from public.items where company_id = p_company and active is not false and warranty_months is not null),
    'suppliers_terms', (select count(*) from public.trade_terms where company_id = p_company)) where p_company in (select public.my_cos()) $$;

revoke all on function public.cpl_on(uuid, date), public.ctl_on(uuid, date), public.cp_consumer(uuid), public.cp_exempt(text, boolean), public.stat_warranty_end(date, boolean, boolean), public.sale_delivered_on(uuid),
  public.sale_day(uuid), public.sale_consumer(uuid, uuid), public.stat_warranty(uuid, boolean, uuid, date, date), public.cs_rma_day(public.cs_rma), public.cs_rma_free(public.cs_rma), public.cs_rma_own(public.cs_rma), public.cs_rma_cp_trg(), public.cs_rma_needs_ok(public.cs_rma), public.cs_rma_mine(uuid),
  public.cs_rma_bill_check(uuid, uuid), public.rescission_mine(uuid), public.trade_dates(text, date, public.trade_terms) from public, anon, authenticated;
do $do$ declare f text; begin
  foreach f in array array['cpl_from()', 'ctl_from()', 'consumer_settings_set(uuid, jsonb)', 'item_consumer_set(uuid, jsonb)', 'cs_rma_quote_send(uuid, jsonb)', 'cs_rma_quote_decide(uuid, boolean, text, text, text)',
    'cs_rma_sale_set(uuid, jsonb)', 'cs_rma_consumer(uuid)', 'delivery_delay_add(text, uuid, jsonb)', 'rescission_open(uuid, jsonb)', 'rescission_goods(uuid, date, date)', 'rescission_refund(uuid, jsonb)', 'rescission_end(uuid, text, text)',
    'recall_authority_set(uuid, jsonb)', 'trade_terms_set(uuid, jsonb)', 'trade_claim_open(uuid, jsonb)', 'trade_claim_step(uuid, jsonb)', 'consumer_alerts(uuid)', 'consumer_ready(uuid)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon'; execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
  foreach f in array array['portal_repairs(text)', 'portal_repair_decide(text, uuid, boolean, text)'] loop
    execute 'revoke all on function public.' || f || ' from public'; execute 'grant execute on function public.' || f || ' to anon, authenticated';
  end loop;
  foreach f in array array['consumer_settings', 'item_consumer', 'cs_rma_quotes', 'delivery_delays', 'rescissions', 'trade_terms', 'trade_claims'] loop
    execute format('drop trigger if exists a0_ro_guard on public.%I', f);
    execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', f);
    execute format('drop trigger if exists audit_%1$s on public.%1$I', f);
    execute format('create trigger audit_%1$s after insert or update or delete on public.%1$I for each row execute function public.audit_trigger()', f);
  end loop; end $do$;
drop function public.c60_patch(text, text, text, int);
notify pgrst, 'reload schema';
