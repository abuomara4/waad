-- 0259 — server hardening from the security review (2026-12-15):
--   WAD-08 webhook destinations: an address must name a public host (no IP literal, no localhost / .local / .internal …) at save
--          time; the notify job also resolves the host and refuses any private address before sending (.github/scripts/webhook_send.py).
--   WAD-35 card payment checks: the «pay» function asks card_pay_check first, so Moyasar is called only for a request that exists,
--          is not paid yet, is at most 7 days old, was not checked in the last 5 seconds and has had fewer than 40 checks.
--   WAD-36 translations follow their message: msg_tr rows carry the company, are filled only for a message that still exists, and
--          are deleted with the message (and with the company); the company's memory of that text goes too.
--   WAD-37 translation budget: characters are reserved BEFORE the outside service is called, against a platform cap and a
--          per-company cap for the month, and released when the call fails.

-- =============== WAD-08: webhook addresses ===============
-- true for https://<public host name>[:port][/path…]: the host is a dotted name ending in a letter TLD (so no IPv4/IPv6 literal, no
-- decimal/hex IP forms, no single-label host), no user:password@, and not a name reserved for local networks
create or replace function public.webhook_url_ok(p_url text) returns boolean
language plpgsql immutable set search_path = public as $$
declare u text := btrim(coalesce(p_url, '')); auth text; host text; port text;
begin
  if u !~ '^https://[^\s]{4,}$' or length(u) > 500 then return false; end if;
  auth := lower(substring(u from '^https://([^/?#]*)'));
  if auth is null or auth = '' or position('@' in auth) > 0 then return false; end if;
  host := regexp_replace(auth, ':[0-9]*$', '');
  port := substring(auth from ':([0-9]*)$');
  if port is not null and (port !~ '^[0-9]{1,5}$' or port::int not between 1 and 65535) then return false; end if;
  host := rtrim(host, '.');
  if host !~ '^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+([a-z]{2,63}|xn--[a-z0-9-]{1,59})$' then return false; end if;
  if host ~ '(^|\.)(localhost|local|localdomain|internal|intranet|lan|home|corp|private|home\.arpa|in-addr\.arpa|ip6\.arpa|test|invalid|example)$' then return false; end if;
  return true;
end $$;

-- the same rule for new and changed rows (existing rows are left; the notify job refuses a private destination anyway)
alter table public.webhook_endpoints drop constraint if exists webhook_endpoints_url_public;
alter table public.webhook_endpoints add constraint webhook_endpoints_url_public check (public.webhook_url_ok(url)) not valid;

create or replace function public.webhook_save(p_company uuid, p_url text, p_events text[], p_note text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v uuid; s text := encode(gen_random_bytes(24), 'hex');
begin
  perform public.require_role(p_company, array['owner','admin']);
  if btrim(coalesce(p_url, '')) !~ '^https://[^\s]{4,}$' or length(p_url) > 500 then raise exception 'الرابط يبدأ بـ https://'; end if;
  if not public.webhook_url_ok(p_url) then raise exception 'الرابط يجب أن يكون اسم موقع عام (لا عنوان IP ولا localhost ولا شبكة داخلية)'; end if;
  if coalesce(cardinality(p_events), 0) = 0 or not (p_events <@ public.webhook_events()) then raise exception 'اختر الأحداث'; end if;
  if (select count(*) from public.webhook_endpoints where company_id = p_company and active) >= 5 then raise exception 'الحد 5 روابط مفعّلة'; end if;
  insert into public.webhook_endpoints(company_id, url, secret, events, note) values (p_company, btrim(p_url), s, p_events, nullif(btrim(p_note), '')) returning id into v;
  return jsonb_build_object('id', v, 'secret', s);
end $$;

-- =============== WAD-35: card payment checks ===============
alter table public.card_payments add column if not exists checks int not null default 0;
alter table public.card_payments add column if not exists last_check_at timestamptz;

-- called by the «pay» function (service key) before it fetches the payment from Moyasar.
-- {go:true} → fetch it; otherwise {go:false, reply:{…}, http:<status>} is answered as is, without calling Moyasar.
-- p_trusted: Moyasar's webhook carrying the shared secret_token — never held back by the pause or the count (a real payment
-- confirmation must not be lost); the request must still exist and be unpaid.
create or replace function public.card_pay_check(p_id uuid, p_moyasar_id text, p_trusted boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.card_payments;
begin
  select * into c from public.card_payments where id = p_id for update;
  if not found then return jsonb_build_object('go', false, 'http', 404, 'reply', jsonb_build_object('error', 'not found')); end if;
  if c.status = 'paid' then
    return jsonb_build_object('go', false, 'http', 200, 'reply', jsonb_build_object('status', 'paid', 'again', true,
      'sub_ends', (select sub_ends from public.company_subscriptions where company_id = c.company_id)));
  end if;
  -- the same Moyasar payment already came back failed: a failed payment never turns paid
  if c.status = 'failed' and c.moyasar_id is not distinct from p_moyasar_id then
    return jsonb_build_object('go', false, 'http', 200, 'reply', jsonb_build_object('status', 'failed', 'message', c.message));
  end if;
  if c.created_at < now() - interval '7 days' then return jsonb_build_object('go', false, 'http', 410, 'reply', jsonb_build_object('error', 'expired')); end if;
  if not coalesce(p_trusted, false) then
    if c.last_check_at > now() - interval '5 seconds' then return jsonb_build_object('go', false, 'http', 429, 'wait', true, 'reply', jsonb_build_object('status', 'pending')); end if;
    if c.checks >= 40 then return jsonb_build_object('go', false, 'http', 429, 'reply', jsonb_build_object('error', 'too many checks')); end if;
  end if;
  update public.card_payments set checks = checks + 1, last_check_at = now() where id = c.id;
  return jsonb_build_object('go', true);
end $$;
revoke all on function public.card_pay_check(uuid, text, boolean) from public, anon, authenticated;
grant execute on function public.card_pay_check(uuid, text, boolean) to service_role;

-- =============== WAD-36: translations follow their message ===============
alter table public.msg_tr add column if not exists company_id uuid references public.companies(id) on delete cascade;

-- the message a translation belongs to: its company, or null when it no longer exists
create or replace function public.msg_tr_source_company(p_src text, p_ref text) returns uuid
language plpgsql stable security definer set search_path = public as $$
declare c uuid; uuid_re constant text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
begin
  if p_src in ('chat', 'visitor') then
    if p_ref !~ '^[0-9]{1,18}$' then return null; end if;
    if p_src = 'chat' then select company_id into c from public.chat_posts where id = p_ref::bigint;
    else select company_id into c from public.visitor_chat_msgs where id = p_ref::bigint; end if;
    return c;
  end if;
  if lower(p_ref) !~ uuid_re then return null; end if;
  case p_src
    when 'grievance' then
      select company_id into c from public.grievance_messages where id = p_ref::uuid;
      if c is null then select company_id into c from public.grievances where id = p_ref::uuid; end if;
    when 'note' then select company_id into c from public.record_notes where id = p_ref::uuid;
    when 'ticket' then select company_id into c from public.ticket_notes where id = p_ref::uuid;
    when 'it' then select company_id into c from public.it_ticket_notes where id = p_ref::uuid;
    else c := null;
  end case;
  return c;
end $$;
revoke all on function public.msg_tr_source_company(text, text) from public, anon, authenticated;

-- every row written: the company is taken from the message itself; a translation of a message that is gone is not kept
create or replace function public.msg_tr_bind() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.company_id := public.msg_tr_source_company(new.src, new.ref);
  if new.company_id is null then return null; end if;
  return new;
end $$;
revoke all on function public.msg_tr_bind() from public, anon, authenticated;
drop trigger if exists msg_tr_bind on public.msg_tr;
create trigger msg_tr_bind before insert or update of src, ref, company_id on public.msg_tr for each row execute function public.msg_tr_bind();

-- existing rows: tied to their message; rows whose message is already gone are deleted
update public.msg_tr t set company_id = public.msg_tr_source_company(t.src, t.ref) where t.company_id is null;
delete from public.msg_tr where company_id is null;
alter table public.msg_tr alter column company_id set not null;
create index if not exists msg_tr_company on public.msg_tr(company_id);

-- a deleted message (by its writer, by retention, or with its conversation / company) takes its translations with it, and the
-- company's memory of the same text (tr_memo, keyed by the sha-256 of the trimmed text, as the translate function computes it)
create or replace function public.msg_tr_gone() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  delete from public.msg_tr t using gone g where t.src = tg_argv[0] and t.ref = g.id::text;
  delete from public.tr_memo m using gone g
   where m.company_id = g.company_id and m.h = encode(sha256(convert_to(regexp_replace(coalesce(g.body, ''), '^\s+|\s+$', '', 'g'), 'UTF8')), 'hex');
  return null;
end $$;
revoke all on function public.msg_tr_gone() from public, anon, authenticated;
drop trigger if exists msg_tr_gone on public.chat_posts;
create trigger msg_tr_gone after delete on public.chat_posts referencing old table as gone for each statement execute function public.msg_tr_gone('chat');
drop trigger if exists msg_tr_gone on public.grievance_messages;
create trigger msg_tr_gone after delete on public.grievance_messages referencing old table as gone for each statement execute function public.msg_tr_gone('grievance');
drop trigger if exists msg_tr_gone on public.grievances;
create trigger msg_tr_gone after delete on public.grievances referencing old table as gone for each statement execute function public.msg_tr_gone('grievance');
drop trigger if exists msg_tr_gone on public.record_notes;
create trigger msg_tr_gone after delete on public.record_notes referencing old table as gone for each statement execute function public.msg_tr_gone('note');
drop trigger if exists msg_tr_gone on public.ticket_notes;
create trigger msg_tr_gone after delete on public.ticket_notes referencing old table as gone for each statement execute function public.msg_tr_gone('ticket');
drop trigger if exists msg_tr_gone on public.it_ticket_notes;
create trigger msg_tr_gone after delete on public.it_ticket_notes referencing old table as gone for each statement execute function public.msg_tr_gone('it');
drop trigger if exists msg_tr_gone on public.visitor_chat_msgs;
create trigger msg_tr_gone after delete on public.visitor_chat_msgs referencing old table as gone for each statement execute function public.msg_tr_gone('visitor');

-- =============== WAD-37: translation budget ===============
-- The platform cap: 90% of the monthly allowance the platform admin sets on the admin site («حد الترجمة الشهري»,
-- platform_settings.tr_monthly_chars, 0249). With the free F0 allowance of 2,000,000 characters that is 1,800,000 a month: the last
-- 10% stays free for what is already on its way, so Azure never answers 403 (quota) for every company. TR_GLOBAL_CAP_DEFAULT
-- (1,800,000) applies when no allowance is set.
-- The company cap: tr_company_pct percent of the allowance (default 10% = 200,000 characters a month on F0), so one company
-- cannot use up the platform's month. Counts only: no text, no message.
alter table public.platform_settings add column if not exists tr_company_pct int not null default 10 check (tr_company_pct between 1 and 100);

create table if not exists public.tr_usage_co (
  company_id uuid not null references public.companies(id) on delete cascade,
  month date not null,
  chars bigint not null default 0 check (chars >= 0),
  updated_at timestamptz not null default now(),
  primary key (company_id, month)
);
alter table public.tr_usage_co enable row level security;
revoke all on public.tr_usage_co from public, anon, authenticated;

create or replace function public.tr_caps() returns table(global_cap bigint, company_cap bigint)
language sql stable security definer set search_path = public as $$
  with s as (select (select tr_monthly_chars from public.platform_settings limit 1) lim, (select tr_company_pct from public.platform_settings limit 1) pct)
  select coalesce(floor(s.lim * 0.9)::bigint, 1800000::bigint),                                  -- TR_GLOBAL_CAP_DEFAULT = 1,800,000
         coalesce(floor(coalesce(s.lim, 2000000) * coalesce(s.pct, 10) / 100.0)::bigint, 200000::bigint)
    from s
$$;
revoke all on function public.tr_caps() from public, anon, authenticated;

-- reserve the characters about to be sent: p_need = {"<company id>": characters, …}. All or nothing, under the month's row lock
-- (one reservation at a time). {ok:true} or {ok:false, code:'quota', scope:'platform'|'company'}. The month's calls count here.
create or replace function public.tr_budget_take(p_need jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare m date := date_trunc('month', now() at time zone 'utc')::date; g bigint; cc bigint; total bigint := 0; u bigint; r record;
begin
  if jsonb_typeof(p_need) is distinct from 'object' then raise exception 'bad request' using errcode = '22023'; end if;
  for r in select key, value from jsonb_each(p_need) loop
    if jsonb_typeof(r.value) <> 'number' or (r.value)::text !~ '^[0-9]{1,9}$' or r.key !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'bad request' using errcode = '22023'; end if;
    total := total + (r.value)::text::bigint;
  end loop;
  if total = 0 then return jsonb_build_object('ok', true); end if;
  select global_cap, company_cap into g, cc from public.tr_caps();
  insert into public.tr_usage(month) values (m) on conflict (month) do nothing;
  select chars into u from public.tr_usage where month = m for update;
  if u + total > g then return jsonb_build_object('ok', false, 'code', 'quota', 'scope', 'platform'); end if;
  for r in select key::uuid c, (value)::text::bigint n from jsonb_each(p_need) order by key loop
    insert into public.tr_usage_co(company_id, month) values (r.c, m) on conflict (company_id, month) do nothing;
    select chars into u from public.tr_usage_co where company_id = r.c and month = m for update;
    if u + r.n > cc then
      return jsonb_build_object('ok', false, 'code', 'quota', 'scope', 'company');
    end if;
  end loop;
  update public.tr_usage set chars = chars + total, calls = calls + 1, updated_at = now() where month = m;
  update public.tr_usage_co t set chars = t.chars + x.n, updated_at = now()
    from (select key::uuid c, (value)::text::bigint n from jsonb_each(p_need)) x where t.company_id = x.c and t.month = m;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.tr_budget_take(jsonb) from public, anon, authenticated;
grant execute on function public.tr_budget_take(jsonb) to service_role;

-- give back what was reserved but not sent (the outside service failed): same shape as tr_budget_take
create or replace function public.tr_budget_release(p_need jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare m date := date_trunc('month', now() at time zone 'utc')::date; total bigint := 0; r record;
begin
  if jsonb_typeof(p_need) is distinct from 'object' then return; end if;
  for r in select key, value from jsonb_each(p_need) loop
    continue when jsonb_typeof(r.value) <> 'number' or (r.value)::text !~ '^[0-9]{1,9}$' or r.key !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
    update public.tr_usage_co set chars = greatest(chars - (r.value)::text::bigint, 0), updated_at = now() where company_id = r.key::uuid and month = m;
    total := total + (r.value)::text::bigint;
  end loop;
  update public.tr_usage set chars = greatest(chars - total, 0), updated_at = now() where month = m;
end $$;
revoke all on function public.tr_budget_release(jsonb) from public, anon, authenticated;
grant execute on function public.tr_budget_release(jsonb) to service_role;

revoke all on function public.webhook_url_ok(text) from public, anon;
grant execute on function public.webhook_url_ok(text) to authenticated, service_role;
notify pgrst, 'reload schema';
