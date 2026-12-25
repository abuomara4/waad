-- 0361: direct link with the company's own online store on Salla or Zid (owner 2026-12-26). A company that links ITS store is the approved
-- exception to «no outside services»: its orders come in, and the quantities and prices of the items it chooses go out only after it turns
-- that on. The Edge Function «stores» talks to the platforms (supabase/functions/_shared/stores*.ts); while the platform's app keys are not
-- set there, nothing is linked and nothing is called.
--   1. store_links + store_link_state (what people see), store_link_secrets (sealed by the function before they reach the database, readable
--      by no one signed in), store_link_starts / store_installs (one-time states, stores waiting for their company)
--   2. store_orders: one row per order of the store. It becomes a «طلب المتجر» (shop_orders, 0191/0329) when every line has its item and the
--      figures give the store's total to the halala; otherwise it waits for a person with the reason
--   3. acceptance makes the sales order with the store's own net amounts and VAT. An invoice only when the company chose that Waad issues them
--   4. store_items: the store's products, matched by code or by hand and remembered; quantity and price out per item
-- Facts about the platforms and their pages: docs/STORE_LINKS.md. No legal rule is stated here.

create table if not exists public.store_links (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  platform text not null check (platform in ('salla','zid')),
  merchant_id text not null check (merchant_id ~ '^[A-Za-z0-9-]{1,64}$'),
  store_name text not null default '' check (length(store_name) <= 120),
  channel_id uuid not null references public.sales_channels(id),   -- its warehouse, price list, markup and «prices include VAT»
  status text not null default 'on' check (status in ('on','paused','reconnect','off')),
  since timestamptz not null default now(),                        -- orders placed before the link are never brought in
  invoice_by text check (invoice_by in ('platform','waad')),       -- empty = not chosen yet: no invoice from Waad
  auto_invoice boolean not null default false,                     -- with 'waad' only: the invoice is posted when a person accepts the order
  only_paid boolean not null default true,                         -- an order waiting for its online payment is not offered until it is paid
  push_stock boolean not null default false,
  push_price boolean not null default false,
  safety_qty numeric(12,3) not null default 0 check (safety_qty between 0 and 100000),
  created_by uuid, created_at timestamptz not null default now(), off_at timestamptz
);
create unique index if not exists store_links_one on public.store_links(platform, merchant_id) where status <> 'off';
create index if not exists store_links_co on public.store_links(company_id);
create index if not exists store_links_ch on public.store_links(channel_id);

create table if not exists public.store_link_state (
  link_id uuid primary key references public.store_links(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  last_event_at timestamptz, last_sync_at timestamptz,
  watermark timestamptz not null default now(),
  next_sync_at timestamptz not null default now(),
  err text check (err in ('auth','rate','down','scope','hooks','other')), err_at timestamptz,
  items_at timestamptz,
  resume text check (length(resume) <= 4000), resume_mark timestamptz   -- a catch-up that one run did not finish: its place, and when it began
);
create index if not exists store_link_state_co on public.store_link_state(company_id);

create table if not exists public.store_link_secrets (
  link_id uuid primary key references public.store_links(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  access_token text not null check (access_token ~ '^v1\.'),        -- every value here is already sealed (AES-GCM) by the function
  refresh_token text check (refresh_token ~ '^v1\.'),
  bearer_token text check (bearer_token ~ '^v1\.'),
  hook_token text check (hook_token ~ '^v1\.'),
  expires_at timestamptz, issued_at timestamptz not null default now(),
  ver int not null default 1, lease uuid, lease_until timestamptz
);
create index if not exists store_link_secrets_co on public.store_link_secrets(company_id);

-- a link being made: the one-time state (or the code typed in the store), kept as a hash, for one user and one company
create table if not exists public.store_link_starts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null,
  platform text not null check (platform in ('salla','zid')),
  kind text not null check (kind in ('oauth','code')),
  hash text not null unique check (hash ~ '^[0-9a-f]{64}$'),
  expires_at timestamptz not null, used_at timestamptz,
  claim_hash text unique, merchant_id text, store_name text, sealed jsonb,   -- after the callback: waits for the same user to confirm
  created_at timestamptz not null default now()
);
create index if not exists store_link_starts_co on public.store_link_starts(company_id);

-- a store that installed the app and has not said which company it belongs to (no company yet, so no company_id)
create table if not exists public.store_installs (
  platform text not null check (platform in ('salla','zid')),
  merchant_id text not null check (merchant_id ~ '^[A-Za-z0-9-]{1,64}$'),
  store_name text, sealed jsonb not null, at timestamptz not null default now(),
  primary key (platform, merchant_id)
);

-- what the platforms told us, without its content: the order is read again from the store itself
create table if not exists public.store_events (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  link_id uuid not null references public.store_links(id) on delete cascade,
  hash text not null check (hash ~ '^[0-9a-f]{64}$'),
  event text not null check (length(event) <= 80), ext_id text not null check (length(ext_id) between 1 and 60),
  status text not null default 'new' check (status in ('new','done','failed')),
  tries int not null default 0, next_at timestamptz not null default now(), at timestamptz not null default now(),
  unique (link_id, hash)
);
create index if not exists store_events_due on public.store_events(next_at) where status = 'new';
create index if not exists store_events_co on public.store_events(company_id);

create table if not exists public.store_orders (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  link_id uuid not null references public.store_links(id) on delete cascade,
  ext_id text not null check (length(ext_id) between 1 and 60),
  ext_no text not null check (length(ext_no) between 1 and 60),
  n jsonb not null check (jsonb_typeof(n) = 'object'),             -- the order in Waad's own shape (stores.ts)
  fix jsonb not null default '{}',                                 -- a name or phone completed by a person
  state text not null default 'open' check (state in ('open','cancelled','refunded','partial')),
  pay text not null default 'check' check (pay in ('paid','unpaid','cod','check')),
  total numeric(14,2) not null default 0,
  ext_at timestamptz, ext_updated timestamptz,
  status text not null default 'held' check (status in ('held','unpaid','ready','accepted','cancelled','dismissed')),
  reasons text[] not null default '{}',
  attention text check (attention in ('cancelled','refund','changed')),   -- something happened in the store after acceptance
  seen jsonb not null default '{}',
  shop_order_id uuid references public.shop_orders(id) on delete set null,
  invoice_note text check (length(invoice_note) <= 300),
  closed_by uuid, close_note text check (length(close_note) <= 300),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (link_id, ext_id)
);
create index if not exists store_orders_co on public.store_orders(company_id, status);
create unique index if not exists store_orders_shop on public.store_orders(shop_order_id) where shop_order_id is not null;

create table if not exists public.store_items (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  link_id uuid not null references public.store_links(id) on delete cascade,
  skey text not null check (length(skey) between 1 and 140),       -- 'sku:…', else 'id:…', else 'name:…'
  sku text check (length(sku) <= 120), barcode text check (length(barcode) <= 60), name text not null default '' check (length(name) <= 200),
  ext_product text check (length(ext_product) <= 60), ext_variant text check (length(ext_variant) <= 60),
  item_id uuid references public.items(id) on delete set null,
  by_user uuid,                                                    -- set when a person chose the item (never overwritten by matching)
  send_stock boolean not null default false, send_price boolean not null default false,
  last_qty numeric(14,3), last_price numeric(14,2), pushed_at timestamptz,
  tries int not null default 0, next_at timestamptz not null default now(), checked_at timestamptz,
  err text check (length(err) <= 200),
  created_at timestamptz not null default now(),
  unique (link_id, skey)
);
create index if not exists store_items_co on public.store_items(company_id);
create index if not exists store_items_item on public.store_items(item_id);

do $$
declare t text; r text;
begin
  for t, r in values ('store_links', 's'), ('store_link_state', 's'), ('store_orders', 's'), ('store_items', 's'),
                     ('store_link_secrets', ''), ('store_link_starts', ''), ('store_installs', ''), ('store_events', '') loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    if r = 's' then
      execute format('drop policy if exists %I on public.%I', t || '_r', t);
      execute format('create policy %I on public.%I for select to authenticated using (company_id in (select public.perm_cos(''sales'')))', t || '_r', t);
      execute format('grant select on public.%I to authenticated', t); end if;
    if t <> 'store_installs' then
      execute format('drop trigger if exists a0_ro_guard on public.%I', t);
      execute format('create trigger a0_ro_guard before insert or update or delete on public.%I for each row execute function public.ro_guard()', t); end if;
  end loop;
end $$;
drop trigger if exists audit_store_links on public.store_links;
create trigger audit_store_links after insert or update or delete on public.store_links for each row execute function public.audit_trigger();

create or replace function public.c61_patch(p_fn text, p_from text, p_to text) returns void language plpgsql set search_path = public as $$
declare d text; o oid; n int;
begin
  select p.oid into strict o from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_to in d) > 0 then return; end if;
  n := (length(d) - length(replace(d, p_from, ''))) / length(p_from);
  if n <> 1 then raise exception 'c61_patch: % has the text % times', p_fn, n; end if;
  execute replace(d, p_from, p_to);
end $$;
revoke all on function public.c61_patch(text, text, text) from public, anon, authenticated;
-- the sealed keys and the half-made links leave in no export, even sealed
select public.c61_patch('company_export_data', '''export_file_grants'', ''mail_outbox'',', '''store_link_secrets'', ''store_link_starts'', ''export_file_grants'', ''mail_outbox'',');

-- ================= helpers (server only) =================
create or replace function public.sl_hash(p text) returns text language sql immutable set search_path = public as $$
  select encode(sha256(convert_to(p, 'utf8')), 'hex') $$;
-- may this company's link work now: linked, subscription live with sales, not read-only
create or replace function public.sl_live(p_link uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select l.status = 'on' and public.module_on(l.company_id, 'sales') and not coalesce(public.co_readonly(l.company_id), false) from public.store_links l where l.id = p_link), false) $$;
create or replace function public.sl_admin_of(p_company uuid) returns void language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) or not coalesce(public.module_on(p_company, 'sales'), false) then
    raise exception 'ربط المتجر لمالك المنشأة أو مدير النظام' using errcode = '42501'; end if;
  perform public.need_all_branches(p_company);
end $$;
create or replace function public.sl_link_for_admin(p_link uuid) returns public.store_links language plpgsql stable security definer set search_path = public as $$
declare l public.store_links;
begin
  select * into l from public.store_links where id = p_link;
  if l.id is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.sl_admin_of(l.company_id);
  return l;
end $$;
-- the link itself: its channel (made when there is none), its state and its sealed keys
create or replace function public.sl_create(p_company uuid, p_user uuid, p_platform text, p_merchant text, p_name text, p_sealed jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare lid uuid; ch uuid; nm text; o public.store_links; k int := 1;
begin
  perform pg_advisory_xact_lock(hashtext('store:' || p_platform || p_merchant));
  select * into o from public.store_links where platform = p_platform and merchant_id = p_merchant and status <> 'off';
  if o.id is not null and o.company_id <> p_company then raise exception 'هذا المتجر مربوط بمنشأة أخرى: افصله منها أولا'; end if;
  if o.id is null then
    if (select count(*) from public.store_links where company_id = p_company and status <> 'off') >= 10 then raise exception 'عشرة متاجر مربوطة على الأكثر'; end if;
    -- linked before and disconnected: the same channel, so an order brought in then is not brought in twice
    select channel_id into ch from public.store_links where company_id = p_company and platform = p_platform and merchant_id = p_merchant order by created_at desc limit 1;
    if ch is null then
      nm := left(coalesce(nullif(btrim(p_name), ''), case p_platform when 'salla' then 'متجر سلة' else 'متجر زد' end), 50);
      if length(nm) < 2 then nm := case p_platform when 'salla' then 'متجر سلة' else 'متجر زد' end; end if;
      while exists(select 1 from public.sales_channels where company_id = p_company and name = nm || case when k = 1 then '' else ' ' || k end) loop k := k + 1; end loop;
      insert into public.sales_channels(company_id, kind, name) values (p_company, p_platform, nm || case when k = 1 then '' else ' ' || k end) returning id into ch;
    end if;
    insert into public.store_links(company_id, platform, merchant_id, store_name, channel_id, created_by)
    values (p_company, p_platform, p_merchant, left(coalesce(p_name, ''), 120), ch, p_user) returning id into lid;
    -- the same store linked again: its orders and the items matched for it come along (a later cancellation still finds its order, and who invoices is
    -- asked on this link), and what changed while it was apart is read; nothing is sent until it is chosen again
    insert into public.store_link_state(link_id, company_id, watermark) values (lid, p_company,
      coalesce((select max(off_at) from public.store_links where company_id = p_company and platform = p_platform and merchant_id = p_merchant and status = 'off'), now()));
    update public.store_orders set link_id = lid where company_id = p_company and link_id in (select id from public.store_links where company_id = p_company and platform = p_platform and merchant_id = p_merchant and status = 'off');
    update public.store_items set link_id = lid, send_stock = false, send_price = false, last_qty = null, last_price = null, err = null, tries = 0, next_at = now()
     where company_id = p_company and link_id in (select id from public.store_links where company_id = p_company and platform = p_platform and merchant_id = p_merchant and status = 'off');
  else
    lid := o.id;
    update public.store_links set status = case when status = 'reconnect' then 'on' else status end, store_name = case when coalesce(btrim(p_name), '') <> '' then left(p_name, 120) else store_name end where id = lid;
    update public.store_link_state set err = null, err_at = null, next_sync_at = now() where link_id = lid;
  end if;
  insert into public.store_link_secrets(link_id, company_id, access_token, refresh_token, bearer_token, hook_token, expires_at)
  values (lid, p_company, p_sealed->>'access', p_sealed->>'refresh', p_sealed->>'bearer', p_sealed->>'hook', (p_sealed->>'expires')::timestamptz)
  on conflict (link_id) do update set access_token = excluded.access_token, refresh_token = excluded.refresh_token, bearer_token = excluded.bearer_token,
    hook_token = coalesce(excluded.hook_token, public.store_link_secrets.hook_token), expires_at = excluded.expires_at, issued_at = now(), ver = public.store_link_secrets.ver + 1, lease = null, lease_until = null;
  return lid;
end $$;

-- ================= linking =================
-- a person starts: a one-time state for the platform's sign-in (10 minutes), or a code he types in the app's settings inside his store (30 minutes)
create or replace function public.store_link_start(p_company uuid, p_platform text, p_kind text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare raw text; u uuid := (select auth.uid());
begin
  perform public.sl_admin_of(p_company);
  if p_platform not in ('salla','zid') or p_kind not in ('oauth','code') then raise exception 'طلب غير صحيح'; end if;
  if (select count(*) from public.store_link_starts where user_id = u and created_at > now() - interval '1 hour') >= 20 then raise exception 'محاولات كثيرة، حاول بعد ساعة'; end if;
  raw := case p_kind when 'oauth' then public.tok64() else upper(left(replace(gen_random_uuid()::text, '-', ''), 12)) end;
  insert into public.store_link_starts(company_id, user_id, platform, kind, hash, expires_at)
  values (p_company, u, p_platform, p_kind, public.sl_hash(raw), now() + case p_kind when 'oauth' then interval '10 minutes' else interval '30 minutes' end);
  return jsonb_build_object('raw', raw);
end $$;
-- the platform came back: the state counts once
create or replace function public.sl_state_take(p_platform text, p_state text) returns uuid language plpgsql security definer set search_path = public as $$
declare r uuid;
begin
  update public.store_link_starts set used_at = now() where platform = p_platform and kind = 'oauth' and hash = public.sl_hash(coalesce(p_state, '')) and used_at is null and expires_at > now() returning id into r;
  return r;
end $$;
-- the keys wait, sealed, for the user who started (15 minutes): a link opened in someone else's browser never completes
create or replace function public.sl_pending_put(p_start uuid, p_merchant text, p_name text, p_sealed jsonb) returns text language plpgsql security definer set search_path = public as $$
declare c text := public.tok64();
begin
  update public.store_link_starts set claim_hash = public.sl_hash(c), merchant_id = p_merchant, store_name = left(p_name, 120), sealed = p_sealed, expires_at = now() + interval '15 minutes'
   where id = p_start and used_at is not null and claim_hash is null;
  if not found then raise exception 'start'; end if;
  return c;
end $$;
create or replace function public.store_link_confirm(p_company uuid, p_claim text) returns uuid language plpgsql security definer set search_path = public as $$
declare s public.store_link_starts; lid uuid;
begin
  perform public.sl_admin_of(p_company);
  select * into s from public.store_link_starts where claim_hash = public.sl_hash(coalesce(p_claim, '')) and company_id = p_company and user_id = (select auth.uid()) and expires_at > now() and sealed is not null for update;
  if s.id is null then raise exception 'انتهت مهلة الربط أو بدأه مستخدم آخر: ابدأ الربط من جديد'; end if;
  lid := public.sl_create(p_company, s.user_id, s.platform, s.merchant_id, s.store_name, s.sealed);
  delete from public.store_link_starts where id = s.id;
  return lid;
end $$;
-- keys sent by the platform itself (Salla): a known store gets its new ones, an unknown store waits a week for its company
create or replace function public.sl_install_put(p_platform text, p_merchant text, p_name text, p_sealed jsonb) returns text language plpgsql security definer set search_path = public as $$
declare l public.store_links;
begin
  select * into l from public.store_links where platform = p_platform and merchant_id = p_merchant and status <> 'off';
  if l.id is not null then
    perform public.sl_create(l.company_id, l.created_by, p_platform, p_merchant, coalesce(p_name, ''), p_sealed); return 'renewed';
  end if;
  insert into public.store_installs(platform, merchant_id, store_name, sealed) values (p_platform, p_merchant, left(p_name, 120), p_sealed)
  on conflict (platform, merchant_id) do update set store_name = excluded.store_name, sealed = excluded.sealed, at = now();
  return 'waiting';
end $$;
-- the code typed in the store's own settings page: proves that whoever manages the store wants this company
create or replace function public.sl_install_claim(p_platform text, p_merchant text, p_code text) returns text language plpgsql security definer set search_path = public as $$
declare s public.store_link_starts; i public.store_installs;
begin
  select * into s from public.store_link_starts where platform = p_platform and kind = 'code' and used_at is null and expires_at > now()
     and hash = public.sl_hash(upper(regexp_replace(coalesce(p_code, ''), '[^0-9A-Za-z]', '', 'g'))) for update;
  if s.id is null then return 'bad_code'; end if;
  if not exists(select 1 from public.members m where m.company_id = s.company_id and m.user_id = s.user_id and (m.role in ('owner','admin') or m.extra_roles && array['owner','admin']) and public.member_live(m.employee_id, m.role)) then return 'bad_code'; end if;
  if exists(select 1 from public.store_links where platform = p_platform and merchant_id = p_merchant and status <> 'off' and company_id <> s.company_id) then return 'other_company'; end if;
  select * into i from public.store_installs where platform = p_platform and merchant_id = p_merchant for update;
  if i.merchant_id is null then return 'no_install'; end if;
  perform public.sl_create(s.company_id, s.user_id, p_platform, p_merchant, coalesce(i.store_name, ''), i.sealed);
  delete from public.store_installs where platform = p_platform and merchant_id = p_merchant;
  delete from public.store_link_starts where id = s.id;
  return 'linked';
end $$;

-- ================= keys: read, renew one at a time =================
create or replace function public.sl_keys(p_link uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('link', l.id, 'company', l.company_id, 'platform', l.platform, 'merchant', l.merchant_id, 'live', public.sl_live(l.id), 'status', l.status,
      'access', s.access_token, 'refresh', s.refresh_token, 'bearer', s.bearer_token, 'hook', s.hook_token, 'expires', s.expires_at, 'issued', s.issued_at, 'ver', s.ver,
      'watermark', t.watermark, 'since', l.since, 'err', t.err, 'resume', t.resume, 'resume_mark', t.resume_mark)
    from public.store_links l join public.store_link_secrets s on s.link_id = l.id join public.store_link_state t on t.link_id = l.id where l.id = p_link $$;
-- a refresh token counts once (a second use closes the store's whole access): one holder at a time, and only for the version he read
create or replace function public.sl_refresh_begin(p_link uuid, p_ver int) returns uuid language plpgsql security definer set search_path = public as $$
declare k uuid := gen_random_uuid();
begin
  update public.store_link_secrets set lease = k, lease_until = now() + interval '2 minutes' where link_id = p_link and ver = p_ver and (lease_until is null or lease_until < now());
  return case when found then k end;
end $$;
create or replace function public.sl_refresh_done(p_link uuid, p_lease uuid, p_sealed jsonb) returns boolean language plpgsql security definer set search_path = public as $$
begin
  update public.store_link_secrets set access_token = p_sealed->>'access', refresh_token = coalesce(p_sealed->>'refresh', refresh_token), bearer_token = coalesce(p_sealed->>'bearer', bearer_token),
    expires_at = (p_sealed->>'expires')::timestamptz, issued_at = now(), ver = ver + 1, lease = null, lease_until = null where link_id = p_link and lease = p_lease;
  return found;
end $$;
create or replace function public.sl_problem(p_link uuid, p_err text) returns void language plpgsql security definer set search_path = public as $$
begin
  update public.store_link_state set err = p_err, err_at = case when p_err is null then null else now() end where link_id = p_link and err is distinct from p_err;
  if p_err = 'auth' then update public.store_links set status = 'reconnect' where id = p_link and status = 'on'; end if;
end $$;

-- ================= events =================
-- a delivery whose signature was checked: kept once per body, for a linked store only
create or replace function public.sl_event(p_platform text, p_merchant text, p_hash text, p_event text, p_ext text) returns uuid language plpgsql security definer set search_path = public as $$
declare l public.store_links; r uuid;
begin
  select * into l from public.store_links where platform = p_platform and merchant_id = p_merchant and status <> 'off';
  if l.id is null or not public.sl_live(l.id) then return null; end if;
  insert into public.store_events(company_id, link_id, hash, event, ext_id, next_at) values (l.company_id, l.id, p_hash, left(p_event, 80), p_ext, now() + interval '2 minutes')
  on conflict (link_id, hash) do nothing returning id into r;
  if r is not null then update public.store_link_state set last_event_at = now() where link_id = l.id; end if;
  return r;
end $$;
create or replace function public.sl_event_get(p_id uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', id, 'link', link_id, 'event', event, 'ext_id', ext_id, 'status', status) from public.store_events where id = p_id $$;
create or replace function public.sl_event_done(p_id uuid, p_ok boolean) returns void language sql security definer set search_path = public as $$
  update public.store_events set status = case when p_ok then 'done' when tries >= 8 then 'failed' else 'new' end, tries = tries + 1,
         next_at = now() + make_interval(mins => least(360, 5 * (2 ^ tries)::int)) where id = p_id $$;
-- the job's work list: events not handled yet, links whose turn came (each taken once)
create or replace function public.sl_due(p_limit int default 20) returns jsonb language plpgsql security definer set search_path = public as $$
declare ev jsonb; lk jsonb;
begin
  delete from public.store_events where at < now() - interval '30 days';
  delete from public.store_link_starts where expires_at < now() - interval '1 hour';
  delete from public.store_installs where at < now() - interval '7 days';
  -- an order that came to nothing keeps no customer details after 90 days
  update public.store_orders set n = n || '{"customer": {}}', fix = '{}' where status in ('cancelled','dismissed') and updated_at < now() - interval '90 days' and (n->'customer' <> '{}' or fix <> '{}');
  with d as (select e.id from public.store_events e where e.status = 'new' and e.next_at <= now() and public.sl_live(e.link_id) order by e.next_at limit p_limit * 5 for update skip locked),
       u as (update public.store_events e set next_at = now() + interval '5 minutes' from d where e.id = d.id returning e.id)
  select coalesce(jsonb_agg(id), '[]') into ev from u;
  with d as (select s.link_id from public.store_link_state s where s.next_sync_at <= now() and public.sl_live(s.link_id) order by s.next_sync_at limit p_limit for update skip locked),
       u as (update public.store_link_state s set next_sync_at = now() + interval '20 minutes' from d where s.link_id = d.link_id returning s.link_id)
  select coalesce(jsonb_agg(link_id), '[]') into lk from u;
  return jsonb_build_object('events', ev, 'links', lk);
end $$;
create or replace function public.sl_synced(p_link uuid, p_mark timestamptz) returns void language sql security definer set search_path = public as $$
  update public.store_link_state set last_sync_at = now(), watermark = greatest(watermark, p_mark), err = null, err_at = null, resume = null, resume_mark = null where link_id = p_link $$;
-- a catch-up that is not finished: where it has reached, the moment it began (kept from its first run), and the next run at once
create or replace function public.sl_progress(p_link uuid, p_resume text, p_mark timestamptz) returns void language sql security definer set search_path = public as $$
  update public.store_link_state set resume = p_resume, resume_mark = case when p_resume is null then null when resume is null then p_mark else least(resume_mark, p_mark) end,
         next_sync_at = case when p_resume is null then next_sync_at else least(next_sync_at, now() + interval '1 minute') end where link_id = p_link $$;
-- what Waad already knows of these orders, so the catch-up reads only what is new or changed
create or replace function public.sl_known(p_link uuid, p_ids text[]) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_object_agg(ext_id, jsonb_build_object('raw', seen->>'raw', 'total', seen->>'total')), '{}') from public.store_orders where link_id = p_link and ext_id = any(p_ids) $$;

-- ================= orders =================
create or replace function public.sl_item(p_link uuid, p_company uuid, p_key text, p_sku text, p_barcode text) returns uuid language sql stable security definer set search_path = public as $$
  select coalesce(
    (select s.item_id from public.store_items s join public.items i on i.id = s.item_id where s.link_id = p_link and s.skey = p_key and i.active is not false and s.by_user is not null),
    (select i.id from public.items i where i.company_id = p_company and i.active is not false and nullif(btrim(p_sku), '') is not null and (i.code = btrim(p_sku) or i.barcode = btrim(p_sku)) order by (i.code = btrim(p_sku)) desc, i.id limit 1),
    (select i.id from public.items i where i.company_id = p_company and i.active is not false and nullif(btrim(p_barcode), '') is not null and i.barcode = btrim(p_barcode) order by i.id limit 1)) $$;

-- one order's place now: ready (a «طلب المتجر» people accept), waiting for payment, held with its reasons, or cancelled
create or replace function public.sl_place(p_id uuid) returns text language plpgsql security definer set search_path = public as $$
declare o public.store_orders; l public.store_links; so public.shop_orders; x jsonb; ls jsonb := '[]'; bad text[] := '{}'; it uuid; b15 numeric := 0; b0 numeric := 0; v numeric; ph text; nm text; em text;
        reg boolean; st text; r text; q numeric; net numeric;
begin
  select * into o from public.store_orders where id = p_id for update;
  select * into l from public.store_links where id = o.link_id;
  if o.status in ('accepted','dismissed') then return o.status; end if;
  -- the same order already brought in from a file (0329) is this order, not a second one
  if o.shop_order_id is null then
    select s.* into so from public.shop_orders s where s.channel_id = l.channel_id and s.ext_no in (o.ext_no, o.ext_id) and not exists(select 1 from public.store_orders z where z.shop_order_id = s.id) limit 1;
    if so.id is not null then
      update public.store_orders set shop_order_id = so.id where id = o.id; o.shop_order_id := so.id;
      if so.status = 'accepted' then update public.store_orders set status = 'accepted', reasons = '{}', updated_at = now() where id = o.id; return 'accepted'; end if;
    end if;
  else select * into so from public.shop_orders where id = o.shop_order_id for update; end if;
  -- a person refused it on the orders screen: it stays refused
  if so.id is not null and so.status = 'rejected' and so.decided_by is not null then
    update public.store_orders set status = 'dismissed', closed_by = so.decided_by, close_note = left(so.reason, 300), updated_at = now() where id = o.id; return 'dismissed'; end if;
  select nullif(btrim(coalesce(vat_no, '')), '') is not null into reg from public.companies where id = o.company_id;
  bad := array(select distinct e from jsonb_array_elements_text(coalesce(o.n->'problems', '[]')) e where e in ('total','lines','tax','currency','qty','fields'));
  for x in select e from jsonb_array_elements(coalesce(o.n->'lines', '[]')) e loop
    q := (x->>'qty')::numeric; net := (x->>'net')::numeric; it := null;
    if q is null or q <= 0 or q <> trunc(q) or q > 100000 or net is null or net < 0 or net <> round(net, 2) then bad := bad || 'qty'::text; continue; end if;
    if (x->>'rate')::numeric = 15 then b15 := b15 + net; elsif (x->>'rate')::numeric = 0 then b0 := b0 + net; else bad := bad || 'tax'::text; end if;
    if x->>'kind' = 'item' then
      it := public.sl_item(l.id, o.company_id, x->>'key', x->>'sku', x->>'barcode');
      if it is null then
        bad := bad || 'items'::text;
        insert into public.store_items(company_id, link_id, skey, sku, barcode, name) values (o.company_id, l.id, left(x->>'key', 140), left(x->>'sku', 120), left(x->>'barcode', 60), left(coalesce(x->>'name', ''), 200)) on conflict (link_id, skey) do nothing;
      end if;
    end if;
    ls := ls || jsonb_build_array(jsonb_build_object('item', it, 'name', coalesce(x->>'name', ''), 'qty', q, 'price', round(net / q, 2), 'net', net, 'rate', (x->>'rate')::numeric, 'kind', x->>'kind'));
  end loop;
  v := coalesce((o.n->>'vat')::numeric, 0);
  if jsonb_array_length(ls) = 0 then bad := bad || 'lines'::text;
  elsif b15 + b0 + v <> o.total then bad := bad || 'total'::text;                         -- the store's total, to the halala
  elsif abs(v - round(b15 * 0.15, 2)) > 0.01 then bad := bad || 'tax'::text; end if;       -- more than rounding: a rate Waad does not know
  if v > 0 and not reg then bad := bad || 'tax'::text; end if;
  ph := regexp_replace(coalesce(nullif(o.fix->>'phone', ''), o.n#>>'{customer,phone}', ''), '[^0-9+]', '', 'g');
  nm := left(btrim(coalesce(nullif(o.fix->>'name', ''), o.n#>>'{customer,name}', '')), 80);
  em := lower(btrim(coalesce(o.n#>>'{customer,email}', ''))); if em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then em := null; end if;
  if ph !~ '^\+?[0-9]{8,15}$' then bad := bad || 'phone'::text; end if;
  if length(nm) < 2 then bad := bad || 'name'::text; end if;
  if o.state = 'partial' then bad := bad || 'refund'::text; end if;
  bad := array(select distinct b from unnest(bad) b order by b);
  st := case when o.state in ('cancelled','refunded') then 'cancelled' when bad <> '{}' then 'held' when o.pay = 'unpaid' and l.only_paid then 'unpaid' else 'ready' end;
  if st = 'ready' then
    if so.id is null then
      insert into public.shop_orders(company_id, no, name, phone, email, city, address, note, lines, est_total, channel_id, ext_no, pay_method)
      values (o.company_id, public.next_doc_no(o.company_id, 'WEB'), nm, ph, em, nullif(left(btrim(coalesce(o.n#>>'{customer,city}', '')), 60), ''), nullif(left(btrim(coalesce(o.n#>>'{customer,address}', '')), 300), ''),
              left((select name from public.sales_channels where id = l.channel_id) || ' ' || o.ext_no || coalesce(' · ' || nullif(o.n->>'coupons', ''), ''), 1000), ls, o.total, l.channel_id,
              -- Zid gives a reopened order's copy the same number: the second one carries its id too
              case when exists(select 1 from public.shop_orders z where z.channel_id = l.channel_id and z.ext_no = o.ext_no) then left(o.ext_no || '/' || o.ext_id, 60) else o.ext_no end, case when o.pay = 'cod' then 'cod' end) returning * into so;
      update public.store_orders set shop_order_id = so.id where id = o.id;
    else
      update public.shop_orders set name = nm, phone = ph, email = em, lines = ls, est_total = o.total, city = nullif(left(btrim(coalesce(o.n#>>'{customer,city}', '')), 60), ''), address = nullif(left(btrim(coalesce(o.n#>>'{customer,address}', '')), 300), ''),
        status = 'new', reason = null, decided_at = null where id = so.id;
    end if;
  elsif so.id is not null and so.status = 'new' then
    r := case when st = 'cancelled' then 'أُلغي في المتجر' else 'تغيّر في المتجر وينتظر المراجعة' end;
    update public.shop_orders set status = 'rejected', reason = r, decided_by = null, decided_at = now() where id = so.id;
  end if;
  update public.store_orders set status = st, reasons = case when st = 'cancelled' then '{}' else bad end, updated_at = now() where id = o.id;
  return st;
end $$;

-- an order as the store shows it now. Never a second order for the same number; an older picture never replaces a newer one
create or replace function public.sl_order_put(p_link uuid, p_n jsonb) returns text language plpgsql security definer set search_path = public as $$
declare l public.store_links; o public.store_orders; sn jsonb; tot numeric := (p_n->>'total')::numeric; up timestamptz := (p_n->>'updated')::timestamptz; crt timestamptz := (p_n->>'created')::timestamptz; at_ text;
begin
  if not public.sl_live(p_link) then return 'off'; end if;
  select * into l from public.store_links where id = p_link;
  if coalesce(p_n->>'ext_id', '') = '' or tot is null or tot < 0 then return 'bad'; end if;
  perform pg_advisory_xact_lock(hashtext('sorder:' || p_link || (p_n->>'ext_id')));
  sn := jsonb_build_object('state', p_n->>'state', 'total', to_char(tot, 'FM999999999990.00'), 'raw', p_n->>'raw', 'pay', p_n->>'pay', 'refunded', p_n->>'refunded');
  select * into o from public.store_orders where link_id = p_link and ext_id = p_n->>'ext_id' for update;
  if o.id is null then
    if crt is not null and crt < l.since - interval '1 minute' then return 'old'; end if;
    insert into public.store_orders(company_id, link_id, ext_id, ext_no, n, state, pay, total, ext_at, ext_updated, seen)
    values (l.company_id, l.id, p_n->>'ext_id', left(coalesce(nullif(p_n->>'ext_no', ''), p_n->>'ext_id'), 60), p_n, p_n->>'state', p_n->>'pay', round(tot, 2), crt, up, sn) returning * into o;
    return public.sl_place(o.id);
  end if;
  if up is not null and o.ext_updated is not null and up < o.ext_updated then return 'stale'; end if;
  if o.status in ('accepted','dismissed') then
    at_ := case when o.status = 'dismissed' then null
                when p_n->>'state' = 'cancelled' and o.seen->>'state' is distinct from 'cancelled' then 'cancelled'
                when p_n->>'state' in ('refunded','partial') and (o.seen->>'state' is distinct from p_n->>'state' or o.seen->>'refunded' is distinct from sn->>'refunded') then 'refund'
                when o.seen->>'total' is distinct from sn->>'total' then 'changed' end;
    update public.store_orders set state = p_n->>'state', pay = p_n->>'pay', ext_updated = coalesce(up, ext_updated), seen = sn, attention = coalesce(at_, attention), updated_at = now() where id = o.id;
    return o.status;
  end if;
  update public.store_orders set n = p_n, state = p_n->>'state', pay = p_n->>'pay', total = round(tot, 2), ext_updated = coalesce(up, ext_updated), seen = sn, updated_at = now() where id = o.id;
  return public.sl_place(o.id);
end $$;
-- the store deleted the order
create or replace function public.sl_order_gone(p_link uuid, p_ext text) returns void language plpgsql security definer set search_path = public as $$
declare o public.store_orders;
begin
  select * into o from public.store_orders where link_id = p_link and ext_id = p_ext for update;
  if o.id is null or o.state = 'cancelled' then return; end if;
  update public.store_orders set state = 'cancelled', seen = seen || '{"state":"cancelled"}', attention = case when status = 'accepted' then 'cancelled' else attention end, updated_at = now() where id = o.id;
  perform public.sl_place(o.id);
end $$;

-- the delivery and cash-on-delivery fees are two service items of the company (made on first use, renamed freely)
create or replace function public.sl_fee_item(p_company uuid, p_kind text) returns uuid language plpgsql security definer set search_path = public as $$
declare c text := case p_kind when 'cod' then 'STORE-COD' else 'STORE-SHIP' end; r uuid;
begin
  select id into r from public.items where company_id = p_company and code = c;
  if r is null then insert into public.items(company_id, code, name, type, unit, sale_price) values (p_company, c, case p_kind when 'cod' then 'رسوم الدفع عند الاستلام (المتجر)' else 'توصيل (المتجر)' end, 'service', 'خدمة', 0) returning id into r; end if;
  return r;
end $$;
-- VAT per line that adds up to the store's own VAT (a halala from the rate at most)
create or replace function public.sl_vat_spread(p_amt numeric[], p_vat numeric) returns numeric[] language plpgsql immutable set search_path = public as $$
declare v numeric[] := public.vat_alloc(p_amt, 15); d numeric; b int; i int;
begin
  d := p_vat - (select coalesce(sum(x), 0) from unnest(v) x);
  if d = 0 then return v; end if;
  for i in 1 .. array_length(p_amt, 1) loop if b is null or p_amt[i] > p_amt[b] then b := i; end if; end loop;
  v[b] := v[b] + d; return v;
end $$;

-- acceptance by a person: the customer by phone, the sales order with the store's own amounts, and the invoice only when the company chose so
create or replace function public.store_order_accept(p_shop uuid) returns uuid language plpgsql security definer set search_path = public as $$
declare s public.shop_orders; o public.store_orders; l public.store_links; ch public.sales_channels; pid uuid; sid uuid; ls jsonb := '[]'; x jsonb; h bigint; q bigint; r bigint; p bigint; it uuid; vt numeric; g record; va numeric[]; note text; pd text;
begin
  select * into s from public.shop_orders where id = p_shop for update;
  if s.id is null or not coalesce(public.fin_can(s.company_id, 'sales'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.require_fin(s.company_id, 'sales');
  if s.status <> 'new' then raise exception 'قُرر هذا الطلب من قبل'; end if;
  select * into o from public.store_orders where shop_order_id = s.id for update;
  if o.id is null or o.status <> 'ready' then raise exception 'الطلب ينتظر المراجعة في «ربط المتاجر»'; end if;
  select * into l from public.store_links where id = o.link_id; select * into ch from public.sales_channels where id = l.channel_id;
  for x in select e from jsonb_array_elements(s.lines) e loop
    it := case when x->>'kind' = 'item' then (x->>'item')::uuid else public.sl_fee_item(s.company_id, x->>'kind') end;
    if not exists(select 1 from public.items where id = it and company_id = s.company_id) then raise exception 'أصناف الطلب لم تعد موجودة'; end if;
    -- a net amount that the quantity does not divide: some pieces cost one halala more, so quantity × price is the exact amount
    h := round((x->>'net')::numeric * 100); q := (x->>'qty')::numeric; p := h / q; r := h % q;
    if q - r > 0 then ls := ls || jsonb_build_array(jsonb_build_object('item', it, 'qty', q - r, 'price', p / 100.0, 'vat', (x->>'rate')::numeric)); end if;
    if r > 0 then ls := ls || jsonb_build_array(jsonb_build_object('item', it, 'qty', r, 'price', (p + 1) / 100.0, 'vat', (x->>'rate')::numeric)); end if;
  end loop;
  select id into pid from public.parties where company_id = s.company_id and kind = 'customer' and active is not false and public.crm_phone_key(phone) = public.crm_phone_key(s.phone) order by created_at limit 1;
  if pid is null then
    insert into public.parties(company_id, kind, name, phone, email, city, vat_no) values (s.company_id, 'customer', s.name, s.phone, s.email, s.city, case when o.n#>>'{customer,vat_no}' ~ '^3[0-9]{13}3$' then o.n#>>'{customer,vat_no}' end) returning id into pid;
  end if;
  pd := case o.pay when 'paid' then 'مدفوع في المتجر' when 'cod' then 'الدفع عند الاستلام' when 'unpaid' then 'غير مدفوع' else 'تحقق من الدفع' end;
  sid := public.sales_doc_save_wh(s.company_id, jsonb_build_object('kind', 'order', 'party', pid, 'date', public.riyadh_today(), 'warehouse', ch.warehouse_id, 'lines', ls,
           'note', left('طلب المتجر ' || s.no || ' · ' || ch.name || ' ' || o.ext_no || ' · ' || pd || coalesce(' · ' || s.address, ''), 1000)));
  vt := coalesce((o.n->>'vat')::numeric, 0);
  for g in select array_agg(id order by id) ids, array_agg(amount order by id) amts from public.sales_order_lines where order_id = sid and vat_rate = 15 having count(*) > 0 loop
    va := public.sl_vat_spread(g.amts, vt);
    update public.sales_order_lines z set vat = y.v from unnest(g.ids, va) y(id, v) where z.id = y.id and z.vat is distinct from y.v;
  end loop;
  update public.sales_orders so set vat = z.v, total = z.a + z.v from (select sum(amount) a, sum(vat) v from public.sales_order_lines where order_id = sid) z where so.id = sid and (so.vat is distinct from z.v or so.total is distinct from z.a + z.v);
  if (select total from public.sales_orders where id = sid) is distinct from o.total then raise exception 'مجموع الأمر لا يساوي مجموع المتجر، راجع الطلب في «ربط المتاجر»'; end if;
  update public.shop_orders set status = 'accepted', order_id = sid, decided_by = (select auth.uid()), decided_at = now() where id = s.id;
  update public.store_orders set status = 'accepted', reasons = '{}', invoice_note = null, updated_at = now() where id = o.id;
  if l.invoice_by = 'waad' and l.auto_invoice then
    begin perform public.order_invoice(sid, '{}');
    exception when others then note := left(sqlerrm, 300); update public.store_orders set invoice_note = note where id = o.id; end;
  end if;
  return sid;
end $$;
select public.c61_patch('shop_order_accept', 'if o.status <> ''new'' then raise exception ''قُرر هذا الطلب من قبل''; end if;', 'if o.status <> ''new'' then raise exception ''قُرر هذا الطلب من قبل''; end if;
  if exists(select 1 from public.store_orders z where z.shop_order_id = p_id) then return public.store_order_accept(p_id); end if;   -- 0361: from a linked store');

-- refused by a person on the orders screen: closed here too
create or replace function public.sl_shop_refused() returns trigger language plpgsql security definer set search_path = public as $$
begin
  update public.store_orders set status = 'dismissed', closed_by = new.decided_by, close_note = left(new.reason, 300), updated_at = now() where shop_order_id = new.id and status = 'ready';
  return null;
end $$;
drop trigger if exists sl_shop_refused on public.shop_orders;
create trigger sl_shop_refused after update of status on public.shop_orders for each row when (new.status = 'rejected' and new.decided_by is not null) execute function public.sl_shop_refused();

-- the invoice of a whole store order carries the order's own VAT (it may be a halala off the rate, like a printed price label in 0357)
create or replace function public.sl_invoice_vat(p_inv uuid) returns void language plpgsql security definer set search_path = public as $$
declare oid_ uuid := nullif(current_setting('waad.credit_order', true), '')::uuid; vt numeric; a numeric[]; ids bigint[]; va numeric[];
begin
  if oid_ is null or not exists(select 1 from public.store_orders z join public.shop_orders s on s.id = z.shop_order_id where s.order_id = oid_) then return; end if;
  if exists(select 1 from public.sales_order_lines where order_id = oid_ and invoiced > 0)
     or (select sum(amount) from public.sales_invoice_lines where invoice_id = p_inv) is distinct from (select sum(amount) from public.sales_order_lines where order_id = oid_) then return; end if;
  select sum(vat) into vt from public.sales_order_lines where order_id = oid_ and vat_rate = 15;
  select array_agg(amount order by id), array_agg(id order by id) into a, ids from public.sales_invoice_lines where invoice_id = p_inv and vat_rate = 15;
  if a is null or vt is null then return; end if;
  va := public.sl_vat_spread(a, vt);
  update public.sales_invoice_lines l set vat = y.v from unnest(ids, va) y(id, v) where l.id = y.id and l.vat is distinct from y.v;
end $$;
select public.c61_patch('post_sales_invoice', 'select coalesce(sum(vat), 0) into v_vat from public.sales_invoice_lines where invoice_id = iid;', 'perform public.sl_invoice_vat(iid);   -- 0361
  select coalesce(sum(vat), 0) into v_vat from public.sales_invoice_lines where invoice_id = iid;');
-- no Waad invoice for a store's order until the company says Waad issues them: the platform may already issue one
create or replace function public.sl_invoice_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare b text; f boolean;
begin
  if new.order_id is null then return new; end if;
  select true, l.invoice_by into f, b from public.store_orders z join public.shop_orders s on s.id = z.shop_order_id join public.store_links l on l.id = z.link_id where s.order_id = new.order_id limit 1;
  if coalesce(f, false) and b is distinct from 'waad' then
    raise exception '%', case when b = 'platform' then 'فواتير هذا المتجر تصدرها منصته حسب إعدادكم، ففاتورة أخرى من وعد تكرّر البيع. غيّر الإعداد في «ربط المتاجر» إن كان وعد هو من يصدرها'
                           else 'حدد أولا في «ربط المتاجر» من يصدر فواتير هذا المتجر: المنصة أو وعد' end; end if;
  return new;
end $$;
drop trigger if exists sl_invoice_guard on public.sales_invoices;
create trigger sl_invoice_guard before insert or update of order_id on public.sales_invoices for each row execute function public.sl_invoice_guard();

-- ================= items: the store's products, quantity and price out =================
create or replace function public.sl_items_put(p_link uuid, p_rows jsonb) returns int language plpgsql security definer set search_path = public as $$
declare l public.store_links; n int;
begin
  select * into l from public.store_links where id = p_link;
  if l.id is null or not public.sl_live(p_link) then return 0; end if;
  if (select count(*) from public.store_items where link_id = p_link) > 20000 then return 0; end if;
  insert into public.store_items as t (company_id, link_id, skey, sku, barcode, name, ext_product, ext_variant)
  select distinct on (left(x->>'key', 140)) l.company_id, l.id, left(x->>'key', 140), left(x->>'sku', 120), left(x->>'barcode', 60), left(coalesce(x->>'name', ''), 200), left(x->>'product', 60), left(x->>'variant', 60)
    from jsonb_array_elements(p_rows) x where coalesce(x->>'key', '') <> ''
  on conflict (link_id, skey) do update set sku = excluded.sku, barcode = coalesce(excluded.barcode, t.barcode), name = excluded.name, ext_product = excluded.ext_product, ext_variant = excluded.ext_variant;
  get diagnostics n = row_count;
  update public.store_items s set item_id = public.sl_item(l.id, l.company_id, s.skey, s.sku, s.barcode) where s.link_id = p_link and s.by_user is null and s.item_id is null;
  update public.store_link_state set items_at = now() where link_id = p_link;
  return n;
end $$;
-- pieces already sold in the company's linked stores and still counted in this warehouse: orders waiting here, and accepted ones not handed over
create or replace function public.sl_sold(p_company uuid, p_wh uuid) returns table(item uuid, qty numeric) language sql stable security definer set search_path = public as $$
  select z.item, sum(z.q) from (
    select public.sl_item(o.link_id, o.company_id, x->>'key', x->>'sku', x->>'barcode') item, (x->>'qty')::numeric q
      from public.store_orders o join public.store_links l on l.id = o.link_id join public.sales_channels c on c.id = l.channel_id, jsonb_array_elements(o.n->'lines') x
     where o.company_id = p_company and o.status in ('held','unpaid','ready') and x->>'kind' = 'item' and coalesce(c.warehouse_id, public.wh_default(p_company)) = p_wh
    union all
    select sl.item_id, sl.qty - greatest(sl.delivered, sl.invoiced)
      from public.store_orders o join public.shop_orders s on s.id = o.shop_order_id join public.sales_orders so on so.id = s.order_id join public.sales_order_lines sl on sl.order_id = so.id
     where o.company_id = p_company and o.status = 'accepted' and so.status = 'open' and so.warehouse_id = p_wh) z
   where z.item is not null and z.q > 0 group by z.item $$;
-- free to sell in the channel's warehouse, less what left it without a Waad invoice, what the stores already sold, and the safety quantity; the channel's price (list, markup, VAT) as in its file (0329)
create or replace function public.sl_offer(p_link uuid, p_item uuid, p_sold numeric default null, out qty numeric, out price numeric) language plpgsql security definer set search_path = public as $$
declare ch public.sales_channels; l public.store_links; it public.items; reg boolean;
begin
  select * into l from public.store_links where id = p_link; select * into ch from public.sales_channels where id = l.channel_id; select * into it from public.items where id = p_item and company_id = l.company_id;
  if it.id is null then return; end if;
  select nullif(btrim(coalesce(vat_no, '')), '') is not null into reg from public.companies where id = l.company_id;
  if ch.warehouse_id is not null and it.type = 'stock' then qty := case when it.active is false then 0 else greatest(floor(coalesce(public.wh_free(it.id, ch.warehouse_id), 0) - public.delivered_uninvoiced_wh(it.id, ch.warehouse_id)
      - coalesce(p_sold, (select s.qty from public.sl_sold(l.company_id, ch.warehouse_id) s where s.item = it.id), 0) - l.safety_qty), 0) end; end if;
  price := coalesce((select coalesce(r.price, round(it.sale_price * (1 - r.discount_pct / 100), 2)) from public.price_list_rules r where ch.price_list_id is not null and r.list_id = ch.price_list_id and r.item_id = it.id and r.min_qty <= 1 order by r.min_qty desc limit 1),
                    case when ch.price_list_id is not null then (select round(it.sale_price * (1 - z.discount_pct / 100), 2) from public.price_lists z where z.id = ch.price_list_id) end, it.sale_price);
  price := round(price * (1 + ch.markup_pct / 100) * case when ch.price_incl_vat and reg then 1 + coalesce(it.vat_rate, 15) / 100.0 else 1 end, 2);
end $$;
create or replace function public.sl_push_rows(p_link uuid, p_limit int default 100) returns jsonb language plpgsql security definer set search_path = public as $$
declare l public.store_links; r record; f record; out_ jsonb := '[]'; ds boolean; dp boolean; k int := 0; sold jsonb;
begin
  select * into l from public.store_links where id = p_link;
  if l.id is null or not public.sl_live(p_link) or not (l.push_stock or l.push_price) then return '[]'; end if;
  sold := coalesce((select jsonb_object_agg(s.item, s.qty) from public.sales_channels c, public.sl_sold(l.company_id, c.warehouse_id) s where c.id = l.channel_id), '{}');
  for r in select * from public.store_items s where s.link_id = p_link and s.item_id is not null and s.ext_product is not null and s.next_at <= now() and ((s.send_stock and l.push_stock) or (s.send_price and l.push_price))
            order by s.checked_at nulls first, s.id limit 1000 loop
    select * into f from public.sl_offer(p_link, r.item_id, coalesce((sold->>r.item_id::text)::numeric, 0));
    update public.store_items set checked_at = now() where id = r.id;
    ds := r.send_stock and l.push_stock and f.qty is not null and f.qty is distinct from r.last_qty;
    dp := r.send_price and l.push_price and coalesce(f.price, 0) > 0 and f.price is distinct from r.last_price;
    continue when not (ds or dp);
    out_ := out_ || jsonb_build_array(jsonb_build_object('id', r.id, 'product', r.ext_product, 'variant', r.ext_variant, 'sku', r.sku, 'qty', case when ds then f.qty end, 'price', case when dp then f.price end));
    k := k + 1; exit when k >= p_limit;
  end loop;
  return out_;
end $$;
create or replace function public.sl_push_done(p_link uuid, p_rows jsonb) returns void language sql security definer set search_path = public as $$
  update public.store_items s set last_qty = case when (x->>'qty_ok')::boolean then (x->>'qty')::numeric else s.last_qty end, last_price = case when (x->>'price_ok')::boolean then (x->>'price')::numeric else s.last_price end,
         pushed_at = case when coalesce((x->>'qty_ok')::boolean, false) or coalesce((x->>'price_ok')::boolean, false) then now() else s.pushed_at end,
         err = left(x->>'err', 200), tries = case when x->>'err' is null then 0 else s.tries + 1 end,
         next_at = case when x->>'err' is null then now() else now() + make_interval(mins => least(360, 5 * (2 ^ least(s.tries, 8))::int)) end
    from jsonb_array_elements(p_rows) x where s.link_id = p_link and s.id = (x->>'id')::uuid $$;

-- ================= what people do on the screen =================
create or replace function public.store_link_set(p_link uuid, p jsonb) returns void language plpgsql security definer set search_path = public as $$
declare l public.store_links; wh uuid := nullif(p->>'warehouse', '')::uuid; pl uuid := nullif(p->>'price_list', '')::uuid; ps boolean := coalesce((p->>'push_stock')::boolean, false);
begin
  l := public.sl_link_for_admin(p_link);
  if l.status = 'off' then raise exception 'المتجر مفصول'; end if;
  if coalesce(p->>'invoice_by', '') not in ('', 'platform', 'waad') then raise exception 'اختر من يصدر الفاتورة'; end if;
  if wh is not null and not exists(select 1 from public.warehouses where id = wh and company_id = l.company_id) then raise exception 'المستودع غير موجود'; end if;
  if pl is not null and not exists(select 1 from public.price_lists where id = pl and company_id = l.company_id) then raise exception 'قائمة الأسعار غير موجودة'; end if;
  if ps and wh is null then raise exception 'اختر المستودع الذي تُرسل كمياته'; end if;
  update public.store_links set invoice_by = nullif(p->>'invoice_by', ''), auto_invoice = coalesce((p->>'auto_invoice')::boolean, false) and p->>'invoice_by' = 'waad', only_paid = coalesce((p->>'only_paid')::boolean, true),
    push_stock = ps, push_price = coalesce((p->>'push_price')::boolean, false), safety_qty = coalesce(nullif(p->>'safety', '')::numeric, 0) where id = l.id;
  update public.sales_channels set warehouse_id = wh, price_list_id = pl, markup_pct = coalesce(nullif(p->>'markup', '')::numeric, 0), price_incl_vat = coalesce((p->>'incl')::boolean, true) where id = l.channel_id and company_id = l.company_id;
  -- waiting for payment or not may have changed
  perform public.sl_place(o.id) from public.store_orders o where o.link_id = l.id and o.status in ('unpaid','ready');
exception when check_violation then raise exception 'راجع كمية الأمان ونسبة الزيادة (من −50 إلى 300)';
end $$;
-- who invoices the orders already here: also for a disconnected store, whose accepted orders may still wait for their invoice
create or replace function public.store_link_invoicer(p_link uuid, p_by text) returns void language plpgsql security definer set search_path = public as $$
declare l public.store_links;
begin
  l := public.sl_link_for_admin(p_link);
  if p_by is null or p_by not in ('platform','waad') then raise exception 'اختر من يصدر الفاتورة'; end if;
  update public.store_links set invoice_by = p_by, auto_invoice = auto_invoice and p_by = 'waad' where id = l.id;
end $$;
create or replace function public.store_link_pause(p_link uuid, p_on boolean) returns void language plpgsql security definer set search_path = public as $$
declare l public.store_links;
begin
  l := public.sl_link_for_admin(p_link);
  if p_on and l.status <> 'paused' or not p_on and l.status <> 'on' then raise exception 'حالة المتجر تغيّرت، حدّث الصفحة'; end if;
  update public.store_links set status = case when p_on then 'on' else 'paused' end where id = l.id;
  if p_on then update public.store_link_state set next_sync_at = now() where link_id = l.id; end if;
end $$;
-- disconnect: the keys are deleted at once; the orders already here stay
create or replace function public.store_link_off(p_link uuid) returns void language plpgsql security definer set search_path = public as $$
declare l public.store_links;
begin
  l := public.sl_link_for_admin(p_link);
  perform public.sl_off(l.id);
end $$;
create or replace function public.sl_off(p_link uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  delete from public.store_link_secrets where link_id = p_link;
  delete from public.store_events where link_id = p_link;
  update public.store_links set status = 'off', off_at = now(), push_stock = false, push_price = false where id = p_link and status <> 'off';
  update public.store_link_state set err = null, err_at = null where link_id = p_link;
end $$;
-- the app was removed inside the store
create or replace function public.sl_uninstalled(p_platform text, p_merchant text) returns void language plpgsql security definer set search_path = public as $$
begin
  delete from public.store_installs where platform = p_platform and merchant_id = p_merchant;
  perform public.sl_off(l.id) from public.store_links l where l.platform = p_platform and l.merchant_id = p_merchant and l.status <> 'off';
end $$;
create or replace function public.store_sync_ask(p_link uuid, p_items boolean default false) returns void language plpgsql security definer set search_path = public as $$
declare l public.store_links;
begin
  select * into l from public.store_links where id = p_link;
  if l.id is null or not coalesce(public.fin_can(l.company_id, 'sales'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  if not public.sl_live(l.id) then raise exception 'المتجر غير مربوط الآن'; end if;
  if exists(select 1 from public.store_link_state where link_id = l.id and case when p_items then items_at else last_sync_at end > now() - interval '1 minute') then raise exception 'تمت المزامنة قبل لحظات، انتظر دقيقة'; end if;
end $$;

create or replace function public.store_links_view(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_fin(p_company, 'sales');
  return jsonb_build_object('admin', coalesce(public.has_role(p_company, array['owner','admin']), false) and public.branch_scope(p_company) is null,
    'links', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'platform', l.platform, 'merchant', l.merchant_id, 'name', coalesce(nullif(l.store_name, ''), c.name), 'channel', c.name, 'status', l.status, 'since', l.since, 'off_at', l.off_at,
        'invoice_by', l.invoice_by, 'auto_invoice', l.auto_invoice, 'only_paid', l.only_paid, 'push_stock', l.push_stock, 'push_price', l.push_price, 'safety', l.safety_qty,
        'warehouse', c.warehouse_id, 'price_list', c.price_list_id, 'markup', c.markup_pct, 'incl', c.price_incl_vat,
        'last_event_at', s.last_event_at, 'last_sync_at', s.last_sync_at, 'err', s.err, 'err_at', s.err_at, 'items_at', s.items_at,
        'n', (select jsonb_build_object('ready', count(*) filter (where o.status = 'ready'), 'held', count(*) filter (where o.status = 'held'), 'unpaid', count(*) filter (where o.status = 'unpaid'), 'attention', count(*) filter (where o.attention is not null), 'accepted', count(*) filter (where o.status = 'accepted')) from public.store_orders o where o.link_id = l.id),
        'unmatched', (select count(*) from public.store_items i where i.link_id = l.id and i.item_id is null), 'push_err', (select count(*) from public.store_items i where i.link_id = l.id and i.err is not null)) order by l.status = 'off', l.created_at)
      from public.store_links l join public.sales_channels c on c.id = l.channel_id join public.store_link_state s on s.link_id = l.id where l.company_id = p_company), '[]'));
end $$;
create or replace function public.sl_order_for(p_id uuid) returns public.store_orders language plpgsql security definer set search_path = public as $$
declare o public.store_orders;
begin
  select * into o from public.store_orders where id = p_id for update;
  if o.id is null or not coalesce(public.fin_can(o.company_id, 'sales'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.require_fin(o.company_id, 'sales');
  return o;
end $$;
-- one order for the person who reviews it: each line with the item found for it now
create or replace function public.store_order_view(p_id uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare o public.store_orders := public.sl_order_for(p_id);
begin
  return to_jsonb(o) - 'n' - 'company_id' || jsonb_build_object('customer', o.n->'customer', 'vat', o.n->'vat', 'discount', o.n->'discount', 'coupons', o.n->'coupons', 'pay_method', o.n->'pay_method', 'raw', o.seen->'raw', 'refunded', o.seen->'refunded',
    'order_id', (select s.order_id from public.shop_orders s where s.id = o.shop_order_id), 'shop_no', (select s.no from public.shop_orders s where s.id = o.shop_order_id),
    'lines', coalesce((select jsonb_agg(x.e - 'key' || jsonb_build_object('item', i.id, 'item_code', i.code, 'item_name', i.name, 'sid', (select t.id from public.store_items t where t.link_id = o.link_id and t.skey = left(x.e->>'key', 140))) order by x.k)
      from jsonb_array_elements(o.n->'lines') with ordinality x(e, k) left join public.items i on x.e->>'kind' = 'item' and i.id = public.sl_item(o.link_id, o.company_id, x.e->>'key', x.e->>'sku', x.e->>'barcode')), '[]'));
end $$;
create or replace function public.store_item_match(p_id uuid, p_item uuid) returns int language plpgsql security definer set search_path = public as $$
declare s public.store_items; n int := 0; o record;
begin
  select * into s from public.store_items where id = p_id for update;
  if s.id is null or not coalesce(public.fin_can(s.company_id, 'sales'), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  perform public.require_fin(s.company_id, 'sales');
  if p_item is not null and not exists(select 1 from public.items where id = p_item and company_id = s.company_id and active is not false) then raise exception 'الصنف غير موجود'; end if;
  update public.store_items set item_id = p_item, by_user = case when p_item is not null then (select auth.uid()) end, last_qty = null, last_price = null, err = null, next_at = now(), tries = 0,
    send_stock = send_stock and p_item is not null, send_price = send_price and p_item is not null where id = s.id;
  for o in select z.id from public.store_orders z where z.link_id = s.link_id and z.status in ('held','ready','unpaid') and z.n->'lines' @> jsonb_build_array(jsonb_build_object('key', s.skey)) loop
    if public.sl_place(o.id) in ('ready','unpaid') then n := n + 1; end if; end loop;
  return n;
end $$;
create or replace function public.store_item_send(p_ids uuid[], p_stock boolean, p_price boolean) returns int language plpgsql security definer set search_path = public as $$
declare c uuid; n int;
begin
  if coalesce(cardinality(p_ids), 0) = 0 or cardinality(p_ids) > 1000 then raise exception 'اختر الأصناف (حتى 1000)'; end if;
  for c in select distinct company_id from public.store_items where id = any(p_ids) loop perform public.sl_admin_of(c); end loop;
  update public.store_items set send_stock = coalesce(p_stock, send_stock) and item_id is not null, send_price = coalesce(p_price, send_price) and item_id is not null, last_qty = null, last_price = null, err = null, tries = 0, next_at = now() where id = any(p_ids);
  get diagnostics n = row_count; return n;
end $$;
create or replace function public.store_order_fix(p_id uuid, p_name text, p_phone text) returns text language plpgsql security definer set search_path = public as $$
declare o public.store_orders := public.sl_order_for(p_id);
begin
  if o.status not in ('held','unpaid','ready') then raise exception 'قُرر هذا الطلب من قبل'; end if;
  update public.store_orders set fix = jsonb_strip_nulls(jsonb_build_object('name', nullif(left(btrim(coalesce(p_name, '')), 80), ''), 'phone', nullif(left(btrim(coalesce(p_phone, '')), 20), ''))) where id = o.id;
  return public.sl_place(o.id);
end $$;
-- a person closes an order that will not come in from here (entered by hand, a test order), or marks a change in the store as handled
create or replace function public.store_order_close(p_id uuid, p_note text) returns void language plpgsql security definer set search_path = public as $$
declare o public.store_orders := public.sl_order_for(p_id);
begin
  if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'اكتب السبب'; end if;
  if o.attention is not null then
    update public.store_orders set attention = null, closed_by = (select auth.uid()), close_note = left(btrim(p_note), 300), updated_at = now() where id = o.id; return; end if;
  if o.status not in ('held','unpaid','ready') then raise exception 'قُرر هذا الطلب من قبل'; end if;
  update public.shop_orders set status = 'rejected', reason = left(btrim(p_note), 300), decided_by = (select auth.uid()), decided_at = now() where id = o.shop_order_id and status = 'new';
  update public.store_orders set status = 'dismissed', closed_by = (select auth.uid()), close_note = left(btrim(p_note), 300), updated_at = now() where id = o.id;
end $$;

do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'sl\_%' or p.proname like 'store\_link%' or p.proname in ('store_order_accept','store_order_view','store_item_match','store_item_send','store_order_fix','store_order_close','store_sync_ask')) loop
    execute format('revoke all on function %s from public, anon, authenticated', f); end loop;
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('store_link_start','store_link_confirm','store_link_set','store_link_invoicer','store_link_pause','store_link_off','store_links_view','store_sync_ask','store_order_view','store_item_match','store_item_send','store_order_fix','store_order_close') loop
    execute format('grant execute on function %s to authenticated', f); end loop;
  if exists(select 1 from pg_roles where rolname = 'service_role') then
    for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('sl_state_take','sl_pending_put','sl_install_put','sl_install_claim','sl_keys','sl_refresh_begin','sl_refresh_done','sl_problem',
        'sl_event','sl_event_get','sl_event_done','sl_due','sl_synced','sl_progress','sl_known','sl_order_put','sl_order_gone','sl_items_put','sl_push_rows','sl_push_done','sl_uninstalled') loop
      execute format('grant execute on function %s to service_role', f); end loop;
  end if;
end $$;
drop function public.c61_patch(text, text, text);
notify pgrst, 'reload schema';
