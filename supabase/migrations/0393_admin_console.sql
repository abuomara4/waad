-- Waad ERP — 0393 the admin site as large vendors run theirs (owner, 2026-12-28): a log of what the Waad team does, a sales path for
-- the website's requests, and what one client page needs. Subscription metadata and the visitor's own request only, never company records.
--   * platform_log: who on the team changed what and when (subscriptions, payments, plans, contracts, team, settings, website texts,
--     requests). Written by a trigger only when the signed-in person is on the Waad team; nobody edits or deletes a line, the owner included.
--   * site_requests: the demo's appointment, the price sent, who follows it, the next step and its day, why it was lost, and the company it became.
--   * platform_client(company): support requests, calls, health, where it came from and the team's actions, for one page.

/* ================= 1. the team's log ================= */
-- "co", not company_id: the line belongs to Waad and stays after a company is deleted, like company_deletions
create table if not exists public.platform_log (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  by_user uuid,
  by_name text,
  area text not null,
  act text not null check (act in ('add','edit','delete')),
  ref text,
  co uuid,
  co_name text,
  ch jsonb not null default '{}'::jsonb);
create index if not exists platform_log_co on public.platform_log(co, id desc);
create index if not exists platform_log_ref on public.platform_log(area, ref, id desc);
create index if not exists platform_log_at on public.platform_log(at desc);
alter table public.platform_log enable row level security;   -- no policy: read through the functions below only
revoke all on public.platform_log from public, anon, authenticated;
drop trigger if exists a0_view_guard on public.platform_log;
create trigger a0_view_guard before insert or update or delete on public.platform_log for each row when (coalesce(current_setting('waad.vw', true), '') <> '') execute function public.view_guard('-');
create or replace function public.platform_log_keep() returns trigger language plpgsql set search_path = public as $$
begin raise exception 'سجل فريق وعد لا يُعدَّل ولا يُحذف منه'; end $$;
drop trigger if exists platform_log_keep on public.platform_log;
create trigger platform_log_keep before update or delete on public.platform_log for each row execute function public.platform_log_keep();
drop trigger if exists platform_log_keep_all on public.platform_log;
create trigger platform_log_keep_all before truncate on public.platform_log for each statement execute function public.platform_log_keep();

create or replace function public.platform_act() returns trigger language plpgsql security definer set search_path = public as $$
declare who text; o jsonb; n jsonb; r jsonb; d jsonb := '{}'; k text; v_co uuid; nm text;
  -- the system's own marks, and anything that looks like a key or a password, never reach the log
  skip constant text := '^(updated_at|updated_by|created_at|created_by|notified_at|notified|reminded_end|welcomed_at|nurture|purge_warn[12]|alerted_end|handled_at|handled_by|key_hash)$|(_pk|_key|secret|token|hash|password)';
begin
  if auth.uid() is null then return null; end if;                                              -- the jobs and the website's visitors
  select coalesce(a.username, (select u.email::text from auth.users u where u.id = a.user_id)) into who from public.platform_admins a where a.user_id = auth.uid();
  if not found then return null; end if;                                                       -- a company's own people: their log is audit_log
  if tg_op <> 'INSERT' then o := to_jsonb(old); end if;
  if tg_op <> 'DELETE' then n := to_jsonb(new); end if;
  r := coalesce(n, o);
  for k in select jsonb_object_keys(r) loop
    if k ~ skip or k = 'id' or (o->k) is not distinct from (n->k) then continue; end if;
    -- a customer's words stay with the request itself (they go when the company is deleted): the log only says that they changed
    if tg_table_name = 'support_tickets' and k in ('subject','body','reply') then d := d || jsonb_build_object(k, true); continue; end if;
    if tg_op <> 'UPDATE' and coalesce(r->k, 'null') in ('null', '[]', '{}', '""', 'false') then continue; end if;
    d := d || jsonb_build_object(k, case when tg_op = 'UPDATE' then jsonb_build_array(public.platform_log_cut(o->k), public.platform_log_cut(n->k)) else public.platform_log_cut(r->k) end);
  end loop;
  if tg_op = 'UPDATE' and d = '{}' then return null; end if;
  v_co := nullif(coalesce(r->>'company_id', r->>'for_company', r->>'company_ref', r->>'became_company'), '')::uuid;
  nm := coalesce((select c.name from public.companies c where c.id = v_co), r->>'company_name', r->>'company');
  insert into public.platform_log(by_user, by_name, area, act, ref, co, co_name, ch)
  values (auth.uid(), who, tg_table_name, case tg_op when 'INSERT' then 'add' when 'UPDATE' then 'edit' else 'delete' end,
          coalesce(r->>'id', r->>'user_id', r->>'company_id', r->>'key'), v_co, nm, d);
  return null;
end $$;
create or replace function public.platform_log_cut(j jsonb) returns jsonb language sql immutable set search_path = public as $$
  select case when jsonb_typeof(j) = 'string' and length(j #>> '{}') > 300 then to_jsonb(left(j #>> '{}', 300) || '…')
              when jsonb_typeof(j) in ('object','array') and length(j::text) > 600 then to_jsonb(left(j::text, 300) || '…') else j end $$;
revoke all on function public.platform_act(), public.platform_log_keep(), public.platform_log_cut(jsonb) from public, anon, authenticated;

do $$ declare t text;
begin
  foreach t in array array['company_subscriptions','platform_payments','platform_refunds','platform_plans','platform_contracts','platform_admins','platform_settings','platform_sla',
      'platform_announcements','platform_status_notes','site_content','law_firms','law_firm_applications','company_deletions','company_exports_log','waad_ideas','support_tickets','site_requests'] loop
    execute format('drop trigger if exists z9_platform_act on public.%I', t);
    -- a company's deletion takes its subscription and support requests with it: that is one line in company_deletions
    execute format('create trigger z9_platform_act after insert or update%s on public.%I for each row execute function public.platform_act()',
      case when t in ('company_subscriptions','support_tickets') then '' else ' or delete' end, t);
  end loop;
end $$;

create or replace function public.platform_log_list(p jsonb default '{}') returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_from date := nullif(p->>'from', '')::date; v_to date := nullif(p->>'to', '')::date; v_q text := nullif(btrim(coalesce(p->>'q', '')), '');
begin
  perform public.platform_need('team');
  return coalesce((select jsonb_agg(to_jsonb(x) - 'by_user' order by x.id desc) from (
    select l.* from public.platform_log l
     where (v_from is null or l.at >= v_from::timestamp at time zone 'Asia/Riyadh') and (v_to is null or l.at < (v_to + 1)::timestamp at time zone 'Asia/Riyadh')
       and (nullif(p->>'by', '') is null or l.by_name = p->>'by') and (nullif(p->>'area', '') is null or l.area = any(string_to_array(p->>'area', ',')))
       and (v_q is null or position(lower(v_q) in lower(concat_ws(' ', l.co_name, l.by_name, l.ch::text))) > 0)
       and (nullif(p->>'before', '') is null or l.id < (p->>'before')::bigint)
     order by l.id desc limit 200) x), '[]');
end $$;
revoke all on function public.platform_log_list(jsonb) from public, anon;
grant execute on function public.platform_log_list(jsonb) to authenticated;

/* ================= 2. the sales path of a website request ================= */
alter table public.site_requests add column if not exists assigned_to uuid;
alter table public.site_requests add column if not exists demo_at timestamptz;
alter table public.site_requests add column if not exists quote_amount numeric(12,2) check (quote_amount > 0);
alter table public.site_requests add column if not exists quote_on date;
alter table public.site_requests add column if not exists next_step text check (length(next_step) <= 300);
alter table public.site_requests add column if not exists next_on date;
alter table public.site_requests add column if not exists lost_why text check (lost_why in ('price','missing','competitor','timing','no_reply','not_fit','other'));
alter table public.site_requests add column if not exists became_company uuid references public.companies(id) on delete set null;
create index if not exists site_requests_became on public.site_requests(became_company) where became_company is not null;
alter table public.site_requests drop constraint if exists site_requests_status_check;
alter table public.site_requests add constraint site_requests_status_check check (status in ('new','contacted','demo','quoted','won','lost'));

drop function if exists public.platform_site_requests(text);
create function public.platform_site_requests(p_status text default null)
returns table(id uuid, kind text, name text, job text, phone text, email text, company text, size text, city text, needs text[], note text, lang text,
              status text, staff_note text, handled_by text, handled_at timestamptz, created_at timestamptz,
              assigned text, demo_at timestamptz, quote_amount numeric, quote_on date, next_step text, next_on date, lost_why text, became_company uuid, became_name text)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_need('support');
  return query select r.id, r.kind, r.name, r.job, r.phone, r.email, r.company, r.size, r.city, r.needs, r.note, r.lang, r.status, r.staff_note,
      (select a.username from public.platform_admins a where a.user_id = r.handled_by), r.handled_at, r.created_at,
      (select a.username from public.platform_admins a where a.user_id = r.assigned_to), r.demo_at, r.quote_amount, r.quote_on, r.next_step, r.next_on, r.lost_why,
      r.became_company, (select c.name from public.companies c where c.id = r.became_company)
    from public.site_requests r where p_status is null or r.status = p_status order by (r.status = 'new') desc, r.created_at desc limit 500;
end $$;
revoke all on function public.platform_site_requests(text) from public, anon;
grant execute on function public.platform_site_requests(text) to authenticated;

create or replace function public.platform_site_request_save(p_id uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare st text := coalesce(p->>'status', ''); u uuid; dm timestamptz; am numeric; nx date := nullif(p->>'next_on', '')::date; co uuid := nullif(p->>'became', '')::uuid; r public.site_requests;
begin
  perform public.platform_need('support');
  select * into r from public.site_requests where id = p_id for update;
  if r.id is null then raise exception 'الطلب غير موجود'; end if;
  if st not in ('new','contacted','demo','quoted','won','lost') then raise exception 'حالة غير معروفة'; end if;
  if nullif(p->>'assigned', '') is not null then
    select a.user_id into u from public.platform_admins a where a.username = p->>'assigned';
    if u is null then raise exception 'المسؤول ليس في فريق وعد'; end if; end if;
  dm := (nullif(p->>'demo_at', '')::timestamp) at time zone 'Asia/Riyadh';   -- written in the team's own time
  am := nullif(p->>'quote_amount', '')::numeric;
  if am is not null and (am <= 0 or am > 99999999) then raise exception 'اكتب قيمة عرض صحيحة'; end if;
  if st = 'demo' and dm is null then raise exception 'حدد موعد العرض'; end if;
  if st = 'quoted' and am is null then raise exception 'اكتب قيمة عرض السعر'; end if;
  if st = 'lost' and nullif(p->>'lost_why', '') is null then raise exception 'اختر سبب عدم الاتفاق'; end if;
  if co is not null and not exists(select 1 from public.companies c where c.id = co) then raise exception 'المنشأة غير موجودة'; end if;
  update public.site_requests set status = st, staff_note = nullif(btrim(left(coalesce(p->>'note', ''), 1000)), ''), assigned_to = u, demo_at = dm, quote_amount = am,
      quote_on = case when am is null then null else coalesce(nullif(p->>'quote_on', '')::date, case when am is not distinct from r.quote_amount then r.quote_on end, public.riyadh_today()) end,
      next_step = case when st in ('won','lost') then null else nullif(btrim(left(coalesce(p->>'next_step', ''), 300)), '') end, next_on = case when st in ('won','lost') then null else nx end,
      lost_why = case when st = 'lost' then p->>'lost_why' end, became_company = case when st = 'won' then co end, handled_by = auth.uid(), handled_at = now()
    where id = p_id;
end $$;
-- the steps of one request, from the team's log
create or replace function public.platform_site_request_steps(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.platform_need('support');
  return coalesce((select jsonb_agg(jsonb_build_object('at', l.at, 'by', l.by_name, 'ch', l.ch) order by l.id desc) from public.platform_log l where l.area = 'site_requests' and l.ref = p_id::text), '[]');
end $$;
revoke all on function public.platform_site_request_save(uuid, jsonb), public.platform_site_request_steps(uuid) from public, anon;
grant execute on function public.platform_site_request_save(uuid, jsonb), public.platform_site_request_steps(uuid) to authenticated;

/* ================= 3. one page for a client ================= */
create or replace function public.platform_client(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare em text; sup boolean := public.platform_has('support');
begin
  perform public.platform_guard();
  if not exists(select 1 from public.companies c where c.id = p_company) then raise exception 'المنشأة غير موجودة'; end if;
  select lower(u.email) into em from public.members m join auth.users u on u.id = m.user_id where m.company_id = p_company and m.role = 'owner' limit 1;
  return jsonb_build_object(
    'health', (select r from public.health_rows() r where r->>'id' = p_company::text limit 1),
    'tickets', case when sup then coalesce((select jsonb_agg(to_jsonb(x)) from (select t.id, t.kind, t.subject, t.status, t.created_at, t.replied_at from public.support_tickets t
        where t.company_id = p_company order by (t.status = 'open') desc, t.created_at desc limit 50) x), '[]') end,
    'touches', coalesce((select jsonb_agg(to_jsonb(x)) from (select t.kind, t.done_on, t.note, t.next_step, t.next_on, (select a.username from public.platform_admins a where a.user_id = t.by_user) as who
        from public.platform_touches t where t.company_id = p_company order by t.done_on desc, t.created_at desc limit 50) x), '[]'),
    'request', case when sup then (select jsonb_build_object('id', r.id, 'kind', r.kind, 'at', r.created_at, 'name', r.name, 'size', r.size, 'quote', r.quote_amount, 'linked', r.became_company is not null)
        from public.site_requests r where r.became_company = p_company or (r.became_company is null and lower(r.email) = em) order by (r.became_company is not null) desc, r.created_at desc limit 1) end,
    'log', case when public.platform_has('team') then coalesce((select jsonb_agg(to_jsonb(x) - 'by_user' order by x.id desc) from (select l.* from public.platform_log l where l.co = p_company order by l.id desc limit 100) x), '[]') end);
end $$;
revoke all on function public.platform_client(uuid) from public, anon;
grant execute on function public.platform_client(uuid) to authenticated;
