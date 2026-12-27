-- 0384: a group's owner lets one or more people LOOK INTO a subsidiary (owner's request, 27 December 2026: «المالك يقدر يفوض المدير المالي أو مدير
-- الموارد أو أي شخص، سواء واحد أو أكثر، للاطلاع على المنشأة الفرعية»).
-- The delegate has NO row in members: 360 functions list members (approvers, assignees, recipients, limits), and he must be in none of them. His right
-- to read is added in the few functions every permission goes through (has_role, role_cos, fin_can, perm_cos, dept_can, is_member, my_cos and the sets
-- beside them), for the caller alone. So whoever the company lists stays as it was, and a function that looks at members by itself is closed to him.
-- View only, held by the database:
--   * each of those functions notes in the transaction that the right came from a delegation («waad.vw»);
--   * the guard every company table already carries (a0_ro_guard, 0294) refuses a write in that company when the note is there, or when the write is a
--     direct one. What he may do without the delegation (his own company's invoice that reaches the sister company's inbox) goes on as before;
--   * the tables ro_exempt() leaves out, and those without a company, have the guard of this file (a0_view_guard).
-- A new table needs nothing more than a0_ro_guard, as today.
create or replace function public.zz_p384(p_fn text, p_old text, p_new text, p_all boolean default false) returns void language plpgsql set search_path = public as $$
declare o oid; d text; n int;
begin
  select p.oid into strict o from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = p_fn;
  d := pg_get_functiondef(o);
  if position(p_new in d) > 0 then return; end if;   -- already patched
  n := (length(d) - length(replace(d, p_old, ''))) / length(p_old);
  if n < 1 or (n > 1 and not p_all) then raise exception '0384: % found % times', p_fn, n; end if;
  execute replace(d, p_old, p_new);
end $$;
revoke all on function public.zz_p384(text, text, text, boolean) from public, anon, authenticated;

/* ================= the two tables: who may look, and each day he did ================= */
create table if not exists public.group_delegates (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.company_groups(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null,
  scopes text[] not null check (cardinality(scopes) between 1 and 6 and scopes <@ array['all','finance','hr','sales','purch','stock','proj']),
  until date, reason text not null check (length(reason) between 3 and 300),
  created_by uuid, created_at timestamptz not null default now(),
  ended_at timestamptz, ended_by uuid, end_reason text check (end_reason in ('owner','date','left','company','member','grantor','replaced','account')),
  check ((ended_at is null) = (end_reason is null)));
create unique index if not exists group_delegates_live on public.group_delegates(company_id, user_id) where ended_at is null;
create index if not exists group_delegates_user on public.group_delegates(user_id) where ended_at is null;
create index if not exists group_delegates_group on public.group_delegates(group_id);
create table if not exists public.group_view_opens (
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null, day date not null,
  first_at timestamptz not null default now(), last_at timestamptz not null default now(), n int not null default 1,
  primary key (company_id, user_id, day));
alter table public.group_delegates enable row level security;
alter table public.group_view_opens enable row level security;
revoke all on public.group_delegates, public.group_view_opens from public, anon, authenticated;   -- read and written through the functions below
drop policy if exists group_delegates_r on public.group_delegates;
create policy group_delegates_r on public.group_delegates for select using (group_id in (select public.my_group_ids()));
drop policy if exists group_view_opens_r on public.group_view_opens;
create policy group_view_opens_r on public.group_view_opens for select using (company_id in (select public.role_cos(array['owner','admin'])));
drop trigger if exists audit_group_delegates on public.group_delegates;
create trigger audit_group_delegates after insert or update or delete on public.group_delegates for each row execute function public.audit_trigger();
do $$   -- ending a delegation and noting a visit are kept for a read-only company too
declare r text[] := public.ro_exempt(); x text;
begin
  foreach x in array array['group_delegates', 'group_view_opens'] loop if not x = any(r) then r := r || x; end if; end loop;
  if r is distinct from public.ro_exempt() then
    execute format('create or replace function public.ro_exempt() returns text[] language sql immutable set search_path = public as %L', 'select ' || quote_literal(r::text) || '::text[]'); end if;
end $$;

/* ================= is a delegation in force ================= */
-- null = in force; else why not: it is over for good (ended_at), or its condition no longer holds
create or replace function public.view_state(d public.group_delegates) returns text language sql stable security definer set search_path = public as $$
  select case when d.ended_at is not null then d.end_reason
    when d.until < public.riyadh_today() then 'date'
    when not exists(select 1 from public.companies c where c.id = d.company_id and c.group_id = d.group_id) then 'company'
    when exists(select 1 from public.members m where m.company_id = d.company_id and m.user_id = d.user_id and public.member_live(m.employee_id, m.role)) then 'member'
    when not exists(select 1 from public.members m join public.companies c on c.id = m.company_id
                     where m.user_id = d.user_id and c.group_id = d.group_id and m.company_id <> d.company_id and public.member_live(m.employee_id, m.role)) then 'left'
    when not exists(select 1 from public.company_groups g join public.members m on m.company_id = d.company_id and m.user_id = g.owner
                     where g.id = d.group_id and (m.role in ('owner','admin') or m.extra_roles && array['admin']) and public.member_live(m.employee_id, m.role)) then 'grantor'
    when not exists(select 1 from public.companies c where c.group_id = d.group_id and public.tier_ok(c.id, 'enterprise')) then 'tier' end $$;

-- the rules the subsidiary set for its managers' sign-in hold for the delegate too, for that company alone (they never close his own company to him)
create or replace function public.view_sec(p_company uuid) returns text language plpgsql stable security definer set search_path = public as $$
declare c public.companies; u uuid := auth.uid(); j jsonb := auth.jwt(); em text; ip text := public.req_ip(); a2 boolean; amr jsonb; started timestamptz;
begin
  if not coalesce(public.aal_ok(), false) then return 'account'; end if;
  if exists(select 1 from public.lock_mine()) then return 'lock'; end if;   -- locked at home by wrong passwords: no subsidiary opens either
  a2 := coalesce(j->>'aal', 'aal1') = 'aal2'; amr := j->'amr';
  select * into c from public.companies where id = p_company;
  if c.id is null then return 'company'; end if;
  if c.mfa_required and not a2 then return 'mfa'; end if;
  if cardinality(c.allowed_domains) > 0 then
    select lower(x.email) into em from auth.users x where x.id = u;
    if coalesce(em, '') not like '%@staff.waad.app' and not coalesce(split_part(em, '@', 2) = any(c.allowed_domains), false) then return 'domain'; end if;
  end if;
  if cardinality(c.allowed_ips) > 0 and ip is not null and not coalesce(public.ip_in(c.allowed_ips, ip), false) then return 'ip'; end if;
  if c.lock_after is not null and not a2 and exists(select 1 from public.login_events l where l.user_id = u and not l.ok and l.at > now() - interval '1 day')
     and not (jsonb_typeof(amr) is not distinct from 'array' and jsonb_array_length(amr) > 0 and not exists(select 1 from jsonb_array_elements(amr) e where coalesce(e->>'method', e #>> '{}') = 'password')) then
    if j->>'session_id' ~ '^[0-9a-f-]{36}$' then select s.created_at into started from auth.sessions s where s.id = (j->>'session_id')::uuid and s.user_id = u; end if;
    if public.lock_from(u, p_company, public.ip_net(ip), coalesce(started, now())) > now() then return 'lock'; end if;
  end if;
  return null;
end $$;

-- the companies the caller looks into now, with what he sees in each. It opens only after group_view_open noted a visit of today,
-- made since this delegation began, so no look is left out of the log and a changed scope asks for its own visit. Computed once per statement; an account without a delegation leaves at the first line
create or replace function public.view_rows() returns table(company_id uuid, scopes text[]) language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare u uuid := auth.uid(); k text; c text;
begin
  if u is null or not exists(select 1 from public.group_delegates d where d.user_id = u and d.ended_at is null) then return; end if;
  k := u::text || '|' || statement_timestamp()::text || '=';
  c := current_setting('waad.vw_rows', true);
  if c is null or left(c, length(k)) <> k then
    c := k || coalesce((select string_agg(d.company_id::text || ':' || array_to_string(d.scopes, '+'), ',') from public.group_delegates d
      where d.user_id = u and d.ended_at is null and exists(select 1 from public.group_view_opens o where o.company_id = d.company_id and o.user_id = u and o.day = public.riyadh_today() and o.last_at >= d.created_at)
        and public.view_state(d) is null and public.view_sec(d.company_id) is null), '');
    perform set_config('waad.vw_rows', c, true);
  end if;
  return query select split_part(x, ':', 1)::uuid, string_to_array(split_part(x, ':', 2), '+') from unnest(string_to_array(nullif(substr(c, length(k) + 1), ''), ',')) x;
end $$;
-- the companies alone: used inside policies
create or replace function public.view_cos() returns setof uuid language sql stable security definer set search_path = public as $$ select v.company_id from public.view_rows() v $$;
create or replace function public.view_on(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.view_rows() v where v.company_id = p_company) $$;

/* ================= what each scope reads ================= */
-- HR and finance as those roles today, the other scopes by their permissions alone; the owner's and admins' own pages (users, permissions, settings, keys, logs) are in no scope
create or replace function public.view_roles(p_scopes text[]) returns text[] language sql immutable set search_path = public as $$
  select array(select r from (values ('hr', 'hr'), ('finance', 'finance')) v(s, r) where s = any(p_scopes) or 'all' = any(p_scopes)) $$;
-- penalties and their investigations, and work injuries, are in no scope
create or replace function public.view_perm(p_scopes text[], p_perm text) returns boolean language sql immutable set search_path = public as $$
  select coalesce(p_perm not in ('hr_disc', 'hr_safety') and (p_perm not in ('mkt', 'price', 'stockadj') or p_scopes && array['all', 'sales', 'stock']) and ('all' = any(p_scopes) or public.perm_module(p_perm) = any(p_scopes)
    or ('finance' = any(p_scopes) and public.dept_perm('finance', p_perm)) or ('hr' = any(p_scopes) and public.dept_perm('hr', p_perm))), false) $$;

-- the note the guard reads: this right came from a delegation in that company (c: asked of that company; s: one of a set)
create or replace function public.view_mark(p_kind text, p_company uuid) returns boolean language plpgsql stable security definer set search_path = public as $$
declare f text := coalesce(current_setting('waad.vw', true), ''); x text := p_kind || ':' || p_company::text || ',';
begin
  if position(x in f) = 0 then perform set_config('waad.vw', f || x, true); end if;
  return true;
end $$;
create or replace function public.view_has(p_company uuid, p_roles text[]) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select public.view_mark('c', v.company_id) from public.view_rows() v where v.company_id = p_company and public.view_roles(v.scopes) && p_roles), false) $$;
create or replace function public.view_can(p_company uuid, p_perm text) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select public.view_mark('c', v.company_id) from public.view_rows() v where v.company_id = p_company and public.view_perm(v.scopes, p_perm)
                      and public.module_on(p_company, public.perm_module(p_perm))), false) $$;
create or replace function public.view_in(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select public.view_mark('c', v.company_id) from public.view_rows() v where v.company_id = p_company), false) $$;
-- sales, purchasing, stock or projects only: the staff list is not part of them
create or replace function public.view_no_staff(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.view_rows() v where v.company_id = p_company and not v.scopes && array['all','hr','finance']) $$;
-- finance alone: the invoices and customers the books are built on, not the salespeople's leads
create or replace function public.view_nolead_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select v.company_id from public.view_rows() v where not v.scopes && array['all','sales'] $$;
-- a seat as the field privacy of the company reads it (0358): the same limits as its own HR and finance
create or replace function public.view_seat(p_company uuid) returns public.members language plpgsql stable security definer set search_path = public as $$
declare m public.members; r text[];
begin
  select public.view_roles(v.scopes) into r from public.view_rows() v where v.company_id = p_company;
  if r is null then return null; end if;
  m.company_id := p_company; m.user_id := auth.uid(); m.role := coalesce(r[1], 'employee'); m.extra_roles := coalesce(r[2:], '{}'); m.branch_strict := false;
  return m;
end $$;

/* ================= the functions every permission goes through ================= */
create or replace function public.has_role(p_company uuid, p_roles text[]) returns boolean language sql stable security definer set search_path = public as $$
  select (exists(select 1 from public.members m where company_id = p_company and user_id = auth.uid() and (role = any(p_roles) or extra_roles && p_roles)
                and public.member_live(m.employee_id, m.role))
     and public.aal_ok_in(p_company)) or public.view_has(p_company, p_roles)
$$;
create or replace function public.is_member(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select (exists(select 1 from public.members m where company_id = p_company and user_id = auth.uid() and public.member_live(m.employee_id, m.role)) and public.aal_ok_in(p_company))
      or public.view_in(p_company)
$$;
create or replace function public.role_cos(p_roles text[]) returns setof uuid language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m where m.user_id = (select auth.uid()) and public.has_role(m.company_id, p_roles)
  union all select v.company_id from public.view_rows() v where public.view_roles(v.scopes) && p_roles and public.view_mark('s', v.company_id)
$$;
create or replace function public.perm_cos(p_perm text) returns setof uuid language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m where m.user_id = (select auth.uid()) and public.fin_can(m.company_id, p_perm)
  union all select v.company_id from public.view_rows() v where public.view_perm(v.scopes, p_perm) and public.module_on(v.company_id, public.perm_module(p_perm)) and public.view_mark('s', v.company_id)
$$;
-- the caller's own companies, without the ones he only looks into: chat
create or replace function public.seat_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m where m.user_id = (select auth.uid()) and public.is_member(m.company_id) and not public.view_on(m.company_id)
$$;
create or replace function public.my_cos() returns setof uuid language sql stable security definer set search_path = public as $$
  select m.company_id from public.members m where m.user_id = (select auth.uid()) and public.is_member(m.company_id)
  union select v.company_id from public.view_rows() v where public.view_mark('s', v.company_id)
$$;
do $$
begin
  perform public.zz_p384('fin_can', 'and public.member_live(m.employee_id, m.role))))', 'and public.member_live(m.employee_id, m.role)))) or public.view_can(p_company, p_perm)');
  perform public.zz_p384('dept_can', 'and (f.role = m.role or f.role = any(m.extra_roles))) end)))', 'and (f.role = m.role or f.role = any(m.extra_roles))) end))) or public.view_can(p_company, p_perm)');
  -- the lists every document is read with: account names, cost centres, warehouses, currencies
  perform public.zz_p384('fin', 'array[''owner'',''admin'',''finance'',''accountant'',''storekeeper''])', 'array[''owner'',''admin'',''finance'',''accountant'',''storekeeper'']) or exists(select 1 from public.view_rows() v where v.company_id = p_company and v.scopes <> array[''hr''] and public.view_mark(''c'', v.company_id))');
  perform public.zz_p384('mod_cos', 'and public.module_on(m.company_id, p_mod)', 'and public.module_on(m.company_id, p_mod)
  union select v from public.view_cos() v where public.module_on(v, p_mod)');
  perform public.zz_p384('module_cos', 'and public.module_on(m.company_id, p_module)', 'and public.module_on(m.company_id, p_module)
  union select v from public.view_cos() v where public.module_on(v, p_module)');
  perform public.zz_p384('tier_cos', 'and public.tier_ok(m.company_id, p_need)', 'and public.tier_ok(m.company_id, p_need)
  union select v from public.view_cos() v where public.tier_ok(v, p_need)');
  perform public.zz_p384('unscoped_cos', 'and public.branch_scope(m.company_id) is null', 'and public.branch_scope(m.company_id) is null
  union select public.view_cos()');
  perform public.zz_p384('proj_cos', 'and coalesce(public.proj_can(m.company_id), false)', 'and coalesce(public.proj_can(m.company_id), false)
  union select public.perm_cos(''proj'')');
  perform public.zz_p384('pl_cos', 'and coalesce(public.proj_can(m.company_id), false)', 'and coalesce(public.proj_can(m.company_id), false)
  union select public.perm_cos(''proj'')');
  -- field privacy (0358): what the company hides from its HR or finance is hidden from the delegate
  perform public.zz_p384('fp_level', 'if not found then return ''mask''; end if;', 'if not found or public.view_on(p_company) then m := public.view_seat(p_company); if m.user_id is null then return ''mask''; end if; end if;');
  perform public.zz_p384('fp_my_hidden', 'if not exists(select 1 from public.members m join', 'if not exists(select 1 from public.view_cos()) and not exists(select 1 from public.members m join');
  perform public.zz_p384('fp_my_hidden', 'where m.user_id = (select auth.uid())) z where', 'where m.user_id = (select auth.uid()) and not public.view_on(m.company_id)
    union all select f.company_id, array(select x from unnest(array[''id'',''iban'',''pay'']) x where public.fp_level(f.company_id, x) <> ''full'') from public.field_privacy f where f.company_id in (select public.view_cos())) z where');
  perform public.zz_p384('fp_hidden_cos', 'if not exists(select 1 from public.members m join', 'if not exists(select 1 from public.view_cos()) and not exists(select 1 from public.members m join');
  -- chat, approvals, invitations and what runs outside the database are never the delegate's
  perform public.zz_p384('my_chat_ids', 'public.my_cos()', 'public.seat_cos()');
  perform public.zz_p384('can_act_self', 'if me is not null and me = r.employee_id then', 'if public.view_on(r.company_id) then return false; end if;
  if me is not null and me = r.employee_id then');
  perform public.zz_p384('can_invite', 'select case', 'select case when public.view_on(p_company) then false');
  perform public.zz_p384('zatca_can_send', 'select public.fin_can(p_company, ''sales'') and', 'select not public.view_on(p_company) and public.fin_can(p_company, ''sales'') and');
  perform public.zz_p384('recruit_mailbox_ms_can', 'select coalesce(public.recruit_can(p_company), false)', 'select coalesce(public.recruit_can(p_company) and not public.view_on(p_company), false)');
  perform public.zz_p384('staff_directory', 'if not public.is_member(p_company) then', 'if not public.is_member(p_company) or public.view_no_staff(p_company) then');
  perform public.zz_p384('employee_360', '''penalties'', case when hr or self then', '''penalties'', case when (hr or self) and not public.view_on(p_company) then');
end $$;

/* ================= the files closed to every delegate ================= */
-- penalties and investigations, improvement plans, injuries, exit interviews, the papers staff attach to requests (medical reports among them),
-- notes on a record, faces (biometric), chat, requests for a password; and the rows that hold a customer's, signer's or invited person's own link or card
-- code, with which somebody could act in his name. Grievances and reports of violations have no table to read and their functions are below
do $$
declare t text;
begin
  foreach t in array array['penalties','pip_plans','pip_checkins','safety_incidents','exit_interviews','request_attachments','record_notes','att_face_checks','att_face_auto','chat_channels','absence_warnings','fleet_accidents','nursing_hours',
    'staff_password_requests','owner_password_requests','members','member_perms','member_grants','invites','portal_links','csat_requests','agreement_signatures','gift_cards',
    -- keys of a public page or a gate pass: with one of them anybody can write to the company from outside
    'booking_pages','lead_forms','mkt_events','mkt_event_regs','cs_settings','grc_settings','doc_shares','report_copies','material_passes','visitors','phish_targets','kudos'] loop
    execute format('drop policy if exists view_closed on public.%I', t);
    execute format('create policy view_closed on public.%I as restrictive for all using (company_id not in (select public.view_cos()))', t);
  end loop;
  -- a record of a kind that names a violation, an illness or a medical check, inside a table he may read
  drop policy if exists view_closed on public.signature_requests;
  create policy view_closed on public.signature_requests as restrictive for all using (kind <> 'penalty' or company_id not in (select public.view_cos()));
  drop policy if exists view_closed on public.candidate_checks;
  create policy view_closed on public.candidate_checks as restrictive for all using (kind <> 'medical' or company_id not in (select public.view_cos()));
  drop policy if exists view_closed on public.employee_documents;
  create policy view_closed on public.employee_documents as restrictive for all using (doc_type <> 'health' or company_id not in (select public.view_cos()));
  drop policy if exists view_closed on public.requests;
  create policy view_closed on public.requests as restrictive for all using (kind <> 'leave' or coalesce(sub, '') <> 'sick' or company_id not in (select public.view_cos()));
  foreach t in array array['crm_leads','crm_activities'] loop
    execute format('drop policy if exists view_nolead on public.%I', t);
    execute format('create policy view_nolead on public.%I as restrictive for all using (company_id not in (select public.view_nolead_cos()))', t);
  end loop;
  -- the company's own row: read without its public keys, code and network lists (companies_vw, below)
  drop policy if exists view_closed on public.companies;
  create policy view_closed on public.companies as restrictive for all using (id not in (select public.view_cos()));
end $$;
do $$
declare cols text;
begin
  select string_agg(case when a.attname in ('careers_token','careers_slug','chat_key','shop_key','code','ref_code','allowed_ips','allowed_domains') then format('null::%s as %I', format_type(a.atttypid, a.atttypmod), a.attname) else format('c.%I', a.attname) end, ', ' order by a.attnum)
    into cols from pg_attribute a where a.attrelid = 'public.companies'::regclass and a.attnum > 0 and not a.attisdropped;
  execute 'create or replace view public.companies_vw with (security_barrier = true, security_invoker = false) as select ' || cols || ' from public.companies c where c.id in (select public.view_cos())';
end $$;
revoke all on public.companies_vw from public, anon, authenticated;
grant select on public.companies_vw to authenticated;

/* ================= a customer's link is no longer kept in the row it opens ================= */
-- a quote, a project page and a change order kept the key of the customer's page in a column anybody who reads the record could read, and with it
-- answer in the customer's name from outside. The key now lives in link_keys, which nobody reads: the functions that hand out a link (quote_link_get,
-- project_portal_link, co_send, co_link) give it to those who may send it, never to a delegate; the public pages look it up. Links already sent keep working
create table if not exists public.link_keys (
  company_id uuid not null references public.companies(id) on delete cascade, tbl text not null check (tbl in ('sales_orders','projects','project_change_orders')),
  row_id uuid not null, secret text not null unique, created_at timestamptz not null default now(), primary key (tbl, row_id));
create index if not exists link_keys_company on public.link_keys(company_id);
alter table public.link_keys enable row level security;
revoke all on public.link_keys from public, anon, authenticated;
drop trigger if exists a0_ro_guard on public.link_keys;
create trigger a0_ro_guard before insert or update or delete on public.link_keys for each row execute function public.ro_guard();
create or replace function public.link_row(p_tbl text, p_secret text) returns uuid language sql stable security definer set search_path = public as $$
  select k.row_id from public.link_keys k where k.tbl = p_tbl and k.secret = p_secret $$;
create or replace function public.link_key(p_tbl text, p_id uuid) returns text language sql stable security definer set search_path = public as $$
  select k.secret from public.link_keys k where k.tbl = p_tbl and k.row_id = p_id and not public.view_on(k.company_id) $$;
create or replace function public.link_put(p_company uuid, p_tbl text, p_id uuid, p_secret text) returns void language plpgsql security definer set search_path = public as $$
begin
  if public.view_on(p_company) then raise exception 'صلاحيتك في هذه المنشأة للاطلاع فقط: لا إضافة ولا تعديل ولا حذف' using errcode = '42501'; end if;
  if p_secret is null then delete from public.link_keys where tbl = p_tbl and row_id = p_id;
  else insert into public.link_keys(company_id, tbl, row_id, secret) values (p_company, p_tbl, p_id, p_secret) on conflict (tbl, row_id) do update set secret = excluded.secret, created_at = now(); end if;
end $$;
do $$
declare t record;
begin
  for t in select * from (values ('sales_orders', 'accept_token'), ('projects', 'portal_token'), ('project_change_orders', 'token')) v(tb, c) loop
    execute format('alter table public.%I disable trigger user', t.tb);
    execute format('insert into public.link_keys(company_id, tbl, row_id, secret) select company_id, %L, id, %I from public.%I where %I is not null on conflict do nothing', t.tb, t.c, t.tb, t.c);
    execute format('update public.%I set %I = null where %I is not null', t.tb, t.c, t.c);
    execute format('alter table public.%I enable trigger user', t.tb);
    execute format('comment on column public.%I.%I is %L', t.tb, t.c, 'always empty since 0384: the key is in link_keys');
  end loop;
  perform public.zz_p384('quote_link_get', 'if o.accept_token is not null then return o.accept_token; end if;', 't := public.link_key(''sales_orders'', p_id); if t is not null then return t; end if;');
  perform public.zz_p384('quote_link_get', 'update public.sales_orders set accept_token = t where id = p_id;', 'perform public.link_put(o.company_id, ''sales_orders'', p_id, t);');
  perform public.zz_p384('quote_view', 'where accept_token = p_token and', 'where id = public.link_row(''sales_orders'', p_token) and');
  perform public.zz_p384('quote_respond', 'where accept_token = p_token and', 'where id = public.link_row(''sales_orders'', p_token) and');
  perform public.zz_p384('quote_pick_public', 'where accept_token = p_token and', 'where id = public.link_row(''sales_orders'', p_token) and');
  perform public.zz_p384('project_portal_link', 'select portal_token into t from public.projects where id = p_project;', 't := public.link_key(''projects'', p_project);');
  perform public.zz_p384('project_portal_link', 'update public.projects set portal_token = t where id = p_project;', 'perform public.link_put(c, ''projects'', p_project, t);');
  perform public.zz_p384('project_portal_off', 'perform public.require_proj_of(p_project); update public.projects set portal_token = null where id = p_project;', 'perform public.link_put(public.require_proj_of(p_project), ''projects'', p_project, null);');
  perform public.zz_p384('project_portal_view', 'where portal_token = p_token;', 'where id = public.link_row(''projects'', p_token);');
  perform public.zz_p384('co_view', 'where token = p_token;', 'where id = public.link_row(''project_change_orders'', p_token);');
  perform public.zz_p384('co_decide', 'where token = p_token;', 'where id = public.link_row(''project_change_orders'', p_token);');
  perform public.zz_p384('co_save', 'status = ''draft'', token = null, decided_by_name', 'status = ''draft'', decided_by_name');
  perform public.zz_p384('co_save', '  return oid;', '  if o.id is not null then perform public.link_put(p.company_id, ''project_change_orders'', oid, null); end if;   -- the old link stops with the old terms
  return oid;');
  perform public.zz_p384('co_send', 'update public.project_change_orders set status = ''sent'', token = coalesce(token, t) where id = p_id returning token into t;', 't := coalesce(public.link_key(''project_change_orders'', p_id), t);
  perform public.link_put(o.company_id, ''project_change_orders'', p_id, t);
  update public.project_change_orders set status = ''sent'' where id = p_id;');
  perform public.zz_p384('waited_bell', 'o.token is not null', 'exists(select 1 from public.link_keys lk where lk.tbl = ''project_change_orders'' and lk.row_id = o.id)');
end $$;
-- a record deleted takes its key with it
create or replace function public.link_gone() returns trigger language plpgsql security definer set search_path = public as $$
begin delete from public.link_keys where tbl = tg_table_name and row_id = old.id; return null; end $$;
revoke all on function public.link_gone() from public, anon, authenticated;
do $$ declare t text; begin foreach t in array array['sales_orders','projects','project_change_orders'] loop
  execute format('drop trigger if exists link_gone on public.%I', t);
  execute format('create trigger link_gone after delete on public.%I for each row execute function public.link_gone()', t); end loop; end $$;
-- the link of a change order already sent, for whoever may send it
create or replace function public.co_link(p_id uuid) returns text language plpgsql stable security definer set search_path = public as $$
declare o public.project_change_orders;
begin
  perform public.doc_scope_need('project_change_orders', p_id);
  select * into o from public.project_change_orders where id = p_id;
  if not found then raise exception 'أمر التغيير غير موجود'; end if;
  perform public.require_proj_of(o.project_id);
  return public.link_key('project_change_orders', p_id);
end $$;
revoke all on function public.link_row(text, text), public.link_key(text, uuid), public.link_put(uuid, text, uuid, text) from public, anon, authenticated;
revoke all on function public.co_link(uuid) from public, anon;
grant execute on function public.co_link(uuid) to authenticated;
select public.fp_rebuild();   -- the masked views carry the policies of their tables
create or replace function public.view_refuse(p_company uuid) returns void language plpgsql stable security definer set search_path = public as $$
begin if public.view_on(p_company) then raise exception 'هذه الصفحة ليست ضمن تفويض الاطلاع' using errcode = '42501'; end if; end $$;
revoke all on function public.view_refuse(uuid) from public, anon, authenticated;
do $$   -- grievances, penalties, injuries, faces, and an employee's whole personal file (0287) through their functions
begin
  perform public.zz_p384('att_face_can', 'select coalesce(', 'select not public.view_on(p_company) and coalesce(');
  perform public.zz_p384('dsr_export', 'if not public.has_role(p_company, array[''owner'',''admin'',''hr'']) then', 'if public.view_on(p_company) or not public.has_role(p_company, array[''owner'',''admin'',''hr'']) then');
  perform public.zz_p384('project_links', '  return jsonb_build_object(', '  if public.view_on(p.company_id) then return jsonb_build_object(''safety'', ''[]''::jsonb, ''ip'', ''[]''::jsonb); end if;   -- injuries and the legal department
  return jsonb_build_object(');
  perform public.zz_p384('compliance_more', '''injury_gosi'', (public.safety_due(p_company)->>''gosi'')::int', '''injury_gosi'', case when public.view_on(p_company) then 0 else (public.safety_due(p_company)->>''gosi'')::int end');
  perform public.zz_p384('compliance_more', '''safety_open'', (public.safety_due(p_company)->>''late'')::int', '''safety_open'', case when public.view_on(p_company) then 0 else (public.safety_due(p_company)->>''late'')::int end');
  perform public.zz_p384('compliance_more', 'where p.griev_on is not null and p.griev_on_decided is null', 'where not public.view_on(p_company) and p.griev_on is not null and p.griev_on_decided is null');
  -- the staff list is not part of sales, purchasing, stock or projects: a name by its number (on a document he reads) stays, the list does not
  perform public.zz_p384('org_can_see', '= ''all'' and public.is_member(p_company)', '= ''all'' and public.is_member(p_company) and not public.view_no_staff(p_company)');
  perform public.zz_p384('chat_people', 'if not public.is_member(p_company) then', 'if not public.is_member(p_company) or public.view_on(p_company) then');
  perform public.zz_p384('staff_names', 'if not public.names_ok(p_company) then', 'if not public.names_ok(p_company) or (p_ids is null and public.view_no_staff(p_company)) then');
  perform public.zz_p384('provider_reviews_due', '(select provider_review_days from public.companies where id = p_company)', 'coalesce((select provider_review_days from public.companies where id = p_company), (select provider_review_days from public.companies_vw where id = p_company))');
  -- the keys of public pages, kiosks and patrol points
  perform public.zz_p384('careers_link_get', 'perform public.require_role(p_company, array[''owner'',''admin'',''hr'']);', 'perform public.require_role(p_company, array[''owner'',''admin'',''hr'']); perform public.view_refuse(p_company);');
  perform public.zz_p384('careers_page_get', 'perform public.require_role(p_company, array[''owner'',''admin'',''hr'']);', 'perform public.require_role(p_company, array[''owner'',''admin'',''hr'']); perform public.view_refuse(p_company);');
  perform public.zz_p384('job_share', 'if o.id is null or not coalesce(', 'if o.id is null or public.view_on(o.company_id) or not coalesce(');
  perform public.zz_p384('gpoint_qr', 'if not coalesce(public.adm_desk(p_company), false) then', 'if public.view_on(p_company) or not coalesce(public.adm_desk(p_company), false) then');
  perform public.zz_p384('kiosk_can', 'select public.has_role(p_company, array[''owner'',''admin'',''hr'']) or public.fin_can(p_company, ''hr_att'')', 'select not public.view_on(p_company) and (public.has_role(p_company, array[''owner'',''admin'',''hr'']) or public.fin_can(p_company, ''hr_att''))');
  perform public.zz_p384('staff_email', 'and public.is_member(p_company) and', 'and public.is_member(p_company) and not public.view_on(p_company) and');
  -- sick leave: the days stay in the payroll, whose sickness it was does not
  perform public.zz_p384('employee_360', 'from public.requests r where r.employee_id = e.id order by', 'from public.requests r where r.employee_id = e.id and not (r.sub is not distinct from ''sick'' and public.view_on(p_company)) order by');
  perform public.zz_p384('employee_360', 'from public.employee_documents d where d.employee_id = e.id)', 'from public.employee_documents d where d.employee_id = e.id and not (d.doc_type = ''health'' and public.view_on(p_company)))');
  perform public.zz_p384('att_sheet', '    lv.sub, a.id,', '    case when lv.sub = ''sick'' and public.view_on(p_company) then ''leave'' else lv.sub end, a.id,');
  perform public.zz_p384('request_timeline', 'if not found then raise exception ''الطلب غير موجود''; end if;', 'if not found then raise exception ''الطلب غير موجود''; end if;
  if r.kind = ''leave'' and r.sub = ''sick'' then perform public.view_refuse(r.company_id); end if;');
  perform public.zz_p384('sick_preview', 'me := public.my_employee(e.company_id);', 'me := public.my_employee(e.company_id); perform public.view_refuse(e.company_id);');
  perform public.zz_p384('pr_absence', 'declare d date := public.riyadh_today();
begin', 'declare d date := public.riyadh_today();
begin
  perform public.view_refuse(p_company);');
  -- people to choose from: without HR or finance only those a document names
  perform public.zz_p384('project_people', 'from public.employees e where e.company_id = p_company;', 'from public.employees e where e.company_id = p_company and (not public.view_no_staff(p_company)
    or e.id in (select x.manager_id from public.projects x where x.company_id = p_company union select x.employee_id from public.project_members x join public.projects y on y.id = x.project_id where y.company_id = p_company));');
  perform public.zz_p384('member_names', 'and public.is_member(p_company) and', 'and public.is_member(p_company) and not public.view_no_staff(p_company) and');
  perform public.zz_p384('delegation_people', 'where public.is_member(p_company) and', 'where public.is_member(p_company) and not public.view_no_staff(p_company) and');
  perform public.zz_p384('cs_people', 'from public.employees e where e.company_id = p_company and (', 'from public.employees e where e.company_id = p_company and (not public.view_no_staff(p_company) or exists(select 1 from public.cs_team_members t where t.company_id = e.company_id and t.employee_id = e.id)) and (');
  perform public.zz_p384('appt_managers', 'if not coalesce(public.is_member(p_company), false) then', 'if public.view_on(p_company) or not coalesce(public.is_member(p_company), false) then');
  perform public.zz_p384('kudos_wall', 'if not public.is_member(p_company) then', 'if public.view_on(p_company) or not public.is_member(p_company) then');
  -- «not (unknown)» let anybody decide an item of an access review that names no reviewer
  perform public.zz_p384('it_review_decide', 'if not ((i.reviewer_user = (select auth.uid()) and public.aal_ok_in(i.company_id)) or public.has_role(i.company_id, array[''owner''])) then', 'if not coalesce((i.reviewer_user = (select auth.uid()) and public.aal_ok_in(i.company_id)) or public.has_role(i.company_id, array[''owner'']), false) then');
  -- it made the default warehouse before asking who is calling
  perform public.zz_p384('wave_candidates', 'declare dw uuid := public.wh_default(p_company);', 'declare dw uuid;');
  perform public.zz_p384('wave_candidates', '  return coalesce((select jsonb_agg(', '  if not public.view_on(p_company) then dw := public.wh_default(p_company); end if;
  return coalesce((select jsonb_agg(');
  perform public.zz_p384('grievance_handler', 'select case', 'select case when public.view_on(p_company) then false');
  perform public.zz_p384('safety_can', 'select p_company is not null and', 'select p_company is not null and not public.view_on(p_company) and');
  perform public.zz_p384('pen_grievance_dates', 'if p.id is null or not (', 'if p.id is null or public.view_on(p.company_id) or not (');
end $$;

/* ================= view only: the guard ================= */
-- is this write made for the delegate as such? Either the right it used came from a delegation in that company (the note), or it is a direct write:
-- nothing but SECURITY INVOKER functions stands between him and the table (then the policies decide, and they have not all been asked yet)
create or replace function public.view_direct(p_ctx text) returns boolean language sql stable security definer set search_path = public as $$
  select not exists(select 1 from regexp_matches(coalesce(p_ctx, ''), '^(?:PL/pgSQL function ([^\n]+?\)) line |SQL function "([^"\n]+)")', 'gn') m
    join pg_proc p on p.pronamespace = 'public'::regnamespace and p.prosecdef and p.proname not in ('view_stop', 'ro_guard', 'ro_guard_co', 'view_guard')
     and case when m[1] is not null then p.oid = to_regprocedure(m[1]) else p.proname = m[2] end) $$;
create or replace function public.view_stop(p_company uuid) returns void language plpgsql security definer set search_path = public as $$
declare me text; k text; f text := coalesce(current_setting('waad.vw', true), ''); ctx text; hit boolean;
begin
  if p_company is null or coalesce(current_setting('waad.vw_seed', true), '') = 'on' then return; end if;   -- the system's own default rows, below
  hit := position(p_company::text in f) > 0;
  if not hit then
    -- the delegations of the caller, once per transaction: for everybody else this is one look at an index
    k := coalesce(auth.uid()::text, '-') || '='; me := current_setting('waad.vw_me', true);
    if me is null or left(me, length(k)) <> k then
      me := k || coalesce((select string_agg(d.company_id::text, ',') from public.group_delegates d where d.user_id = auth.uid() and d.ended_at is null
        and not exists(select 1 from public.members m where m.company_id = d.company_id and m.user_id = d.user_id and public.member_live(m.employee_id, m.role))), '');
      perform set_config('waad.vw_me', me, true);
    end if;
    if position(p_company::text in substr(me, length(k) + 1)) = 0 then return; end if;
    get diagnostics ctx = pg_context;
    hit := public.view_direct(ctx);
  end if;
  if hit then raise exception 'صلاحيتك في هذه المنشأة للاطلاع فقط: لا إضافة ولا تعديل ولا حذف' using errcode = '42501'; end if;
end $$;
create or replace function public.ro_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if public.ro_server() then
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  if tg_op = 'DELETE' then perform public.ro_check(old.company_id); perform public.view_stop(old.company_id); return old; end if;
  perform public.ro_check(new.company_id); perform public.view_stop(new.company_id);
  if tg_op = 'UPDATE' and new.company_id is distinct from old.company_id then perform public.ro_check(old.company_id); perform public.view_stop(old.company_id); end if;
  return new;
end $$;
create or replace function public.ro_guard_co() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if public.ro_server() or tg_op = 'INSERT' then
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  perform public.ro_check(old.id); perform public.view_stop(old.id);
  return case when tg_op = 'DELETE' then old else new end;
end $$;
-- the tables a0_ro_guard leaves out. Arguments: none = the row's own company_id; (table, column) = the company of that parent row;
-- ('-') = the row has no company: refused when the right used in this transaction was asked of a company he only looks into
create or replace function public.view_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare r jsonb; co uuid;
begin
  if public.ro_server() then return case when tg_op = 'DELETE' then old else new end; end if;
  r := to_jsonb(case when tg_op = 'DELETE' then old else new end);
  if tg_nargs = 0 then co := (r->>'company_id')::uuid;
  elsif tg_nargs = 2 then execute format('select company_id from public.%I where id = $1', tg_argv[0]) into co using (r->>tg_argv[1])::uuid; end if;
  if co is not null then perform public.view_stop(co);
  elsif coalesce(current_setting('waad.vw', true), '') ~ 'c:' then
    raise exception 'صلاحيتك في هذه المنشأة للاطلاع فقط: لا إضافة ولا تعديل ولا حذف' using errcode = '42501'; end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
-- technical logs, and what belongs to the person himself on every company: written as before
create or replace function public.view_open_tables() returns text[] language sql immutable set search_path = public as $$
  select array['group_delegates','group_view_opens','access_log','audit_log','audit_access_log','client_errors','server_errors','former_accounts','account_deletions',
    'login_events','password_history','mfa_recovery_codes','mfa_recovery_tries','push_devices','push_subscriptions','push_sent','push_tests','user_langs','notif_settings','terms_acceptance',
    'tr_usage','tr_usage_co','tr_shared','code_lookups','job_beats','job_kick','pw_common','site_stats','store_installs'] $$;
do $$
declare t record; a text;
begin
  for t in select c.oid, c.relname n, exists(select 1 from pg_attribute x where x.attrelid = c.oid and x.attname = 'company_id' and not x.attisdropped) co from pg_class c
            where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname <> 'companies' and c.relname <> all(public.view_open_tables())
              and not exists(select 1 from pg_trigger g where g.tgrelid = c.oid and g.tgname = 'a0_ro_guard') loop
    a := '';
    if not t.co then
      -- the document a line belongs to: its first foreign key to a table with a company (never the item on the line)
      select format('%L, %L', f.relname, k.attname) into a from pg_constraint z join pg_class f on f.oid = z.confrelid and f.relnamespace = 'public'::regnamespace
        join pg_attribute k on k.attrelid = z.conrelid and k.attnum = z.conkey[1]
        where z.contype = 'f' and z.conrelid = t.oid and cardinality(z.conkey) = 1 and f.relname <> 'items'
          and exists(select 1 from pg_attribute x where x.attrelid = f.oid and x.attname = 'company_id' and not x.attisdropped)
        order by k.attnotnull desc, k.attnum limit 1;
      a := coalesce(a, '''-''');
    end if;
    execute format('drop trigger if exists a0_view_guard on public.%I', t.n);
    -- a row with its own company may be written directly, so it is always looked at; the others are written by functions alone: only with the note
    execute format('create trigger a0_view_guard before insert or update or delete on public.%I for each row %s execute function public.view_guard(%s)', t.n,
      case when t.co then '' else 'when (coalesce(current_setting(''waad.vw'', true), '''') <> '''')' end, a);
  end loop;
end $$;

-- what a screen makes by itself when it opens: skipped for him as for a read-only company (0294); two sets of default rows without which the
-- statements cannot be read are still made (the lines of the financial statements, the row of finance settings): the system's values, not his
create or replace function public.co_sub_readonly(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select public.sub_phase(s) = 'readonly' from public.company_subscriptions s where s.company_id = p_company), false) $$;
create or replace function public.co_readonly(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select public.co_sub_readonly(p_company) or public.view_on(p_company) $$;
create or replace function public.fs_seed(p_company uuid) returns void language plpgsql security definer set search_path = public as $$
declare was text := coalesce(current_setting('waad.vw_seed', true), '');
begin
  if not exists(select 1 from public.fs_default_lines() d where not exists(select 1 from public.fs_lines f where f.company_id = p_company and f.code = d.code)) then return; end if;
  perform set_config('waad.vw_seed', 'on', true);
  insert into public.fs_lines(company_id, code, stmt, section, sort, name, name_en, cf, oci, is_default)
  select p_company, d.code, d.stmt, d.section, d.sort, d.name, d.name_en, d.cf, d.oci, true from public.fs_default_lines() d
   where not exists(select 1 from public.fs_lines f where f.company_id = p_company and f.code = d.code) on conflict do nothing;
  perform set_config('waad.vw_seed', was, true);
end $$;
do $$
begin
  perform public.zz_p384('ro_check', 'public.co_readonly(p_company)', 'public.co_sub_readonly(p_company)');
  perform public.zz_p384('fin_set', 'insert into public.fin_settings(company_id) values (p_company) on conflict do nothing returning * into s;', 'perform set_config(''waad.vw_seed'', ''on'', true);
    insert into public.fin_settings(company_id) values (p_company) on conflict do nothing returning * into s;
    perform set_config(''waad.vw_seed'', '''', true);');
  perform public.zz_p384('nitaqat_series', '  insert into public.nitaqat_weeks(company_id, week_start, saudi_w, total) values (p_company, wk, cur.saudi_w, cur.total)
    on conflict (company_id, week_start) do update set saudi_w = excluded.saudi_w, total = excluded.total, taken_at = now();', '  if not public.co_readonly(p_company) then
  insert into public.nitaqat_weeks(company_id, week_start, saudi_w, total) values (p_company, wk, cur.saudi_w, cur.total)
    on conflict (company_id, week_start) do update set saudi_w = excluded.saudi_w, total = excluded.total, taken_at = now();
  end if;');
end $$;
revoke all on function public.co_sub_readonly(uuid) from public, anon, authenticated;

/* ================= the delegate's side ================= */
-- opening the subsidiary: the visit is noted (day, times, how often), then its records answer him until the day ends
create or replace function public.group_view_open(p_company uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare d public.group_delegates; why text;
begin
  select * into d from public.group_delegates x where x.company_id = p_company and x.user_id = auth.uid() and x.ended_at is null;
  if d.id is null then raise exception 'غير مصرح' using errcode = '42501'; end if;
  why := public.view_state(d);
  if why is not null then raise exception 'انتهى تفويضك بالاطلاع على هذه المنشأة' using errcode = '42501'; end if;
  why := public.view_sec(p_company);
  if why = 'mfa' then raise exception 'هذه المنشأة تشترط التحقق بخطوتين: فعّله من قائمة «حسابي» ثم ادخل من جديد' using errcode = '42501';
  elsif why is not null then raise exception 'إعدادات الأمان في هذه المنشأة لا تسمح بالدخول من هذا الحساب أو الشبكة الآن' using errcode = '42501'; end if;
  insert into public.group_view_opens as o (company_id, user_id, day) values (p_company, auth.uid(), public.riyadh_today())
  on conflict (company_id, user_id, day) do update set last_at = now(), n = o.n + case when o.last_at < now() - interval '10 minutes' then 1 else 0 end;
  perform set_config('waad.vw_rows', '', true);
  return jsonb_build_object('company_id', d.company_id, 'scopes', to_jsonb(d.scopes), 'until', d.until);
end $$;

-- the company list of the account: the companies he looks into come last, with «viewer» among the roles (the app's sign for view only)
create or replace function public.my_companies() returns table(company_id uuid, name text, role text, employee_id uuid, code text, must_change_password boolean, roles text[], perms text[], group_id uuid, group_name text)
language sql stable security definer set search_path = public as $$
  select z.company_id, z.name, z.role, z.employee_id, z.code, z.must_change_password, z.roles, z.perms, z.group_id, (select g.name from public.company_groups g where g.id = z.group_id) from (
    select c.id company_id, c.name, m.role, m.employee_id, c.code, m.must_change_password, array[m.role] || m.extra_roles roles,
           array(select x.perm from public.member_perms x where x.company_id = m.company_id and x.user_id = m.user_id order by 1) perms, c.group_id, m.created_at at_, false v
      from public.members m join public.companies c on c.id = m.company_id
     where m.user_id = auth.uid() and public.member_live(m.employee_id, m.role)
    union all
    select c.id, c.name, x.r[1], null, null::text, false, x.r || 'viewer'::text,
           array(select p from unnest(array['sales','mkt','price','purch','stock','stockadj','items','proj']) p where public.view_perm(d.scopes, p)), c.group_id, d.created_at, true
      from public.group_delegates d join public.companies c on c.id = d.company_id
      cross join lateral (select case when d.scopes && array['all','finance','hr'] then array(select y from unnest(array['finance','hr']) y where y = any(d.scopes) or 'all' = any(d.scopes)) else array['accountant'] end r) x
     where d.user_id = auth.uid() and d.ended_at is null and public.view_state(d) is null) z
  order by z.v, z.at_
$$;
do $$
begin
  -- the start of the app: a company he looks into is opened (and noted) before its context is read; when its rules refuse him the app asks and says why
  perform public.zz_p384('app_start', '  cid := (c->>''company_id'')::uuid; emp :=', '  if c->''roles'' ? ''viewer'' then
    begin perform public.group_view_open((c->>''company_id'')::uuid); exception when others then return jsonb_build_object(''mfa'', mfa, ''plat'', plat, ''comps'', comps, ''c'', c, ''ctx'', null); end; end if;
  cid := (c->>''company_id'')::uuid; emp :=');
  perform public.zz_p384('app_start', 'select jsonb_agg(to_jsonb(t)) from public.companies t where t.id = cid)', 'select jsonb_agg(to_jsonb(t)) from public.companies t where t.id = cid), (select jsonb_agg(to_jsonb(t)) from public.companies_vw t where t.id = cid)');
  -- a deleted account keeps no look; an account with one in force is in use
  perform public.zz_p384('account_empty', 'update public.group_readers set active = false, removed_at = now() where user_id = p_user and active;', 'update public.group_readers set active = false, removed_at = now() where user_id = p_user and active;
  update public.group_delegates set ended_at = now(), end_reason = ''account'' where user_id = p_user and ended_at is null;');
  perform public.zz_p384('account_in_use', 'or exists(select 1 from public.group_readers where user_id = p_user and active)', 'or exists(select 1 from public.group_readers where user_id = p_user and active)
      or exists(select 1 from public.group_delegates d where d.user_id = p_user and d.ended_at is null and public.view_state(d) is null)');
end $$;

/* ================= the group owner's side ================= */
-- what is over stays over: a delegation whose person or company left does not come back with them
create or replace function public.group_delegates_settle() returns int language plpgsql security definer set search_path = public as $$
declare n int;
begin
  update public.group_delegates d set ended_at = now(), end_reason = x.why
    from (select g.id, public.view_state(g) why from public.group_delegates g where g.ended_at is null) x where x.id = d.id and x.why is not null and x.why <> 'tier';
  get diagnostics n = row_count; return n;
end $$;
create or replace function public.group_delegates_company() returns trigger language plpgsql security definer set search_path = public as $$
begin
  update public.group_delegates set ended_at = now(), ended_by = auth.uid(), end_reason = 'company' where company_id = new.id and ended_at is null and group_id is distinct from new.group_id;
  return null;
end $$;
drop trigger if exists group_delegates_company on public.companies;
create trigger group_delegates_company after update of group_id on public.companies for each row when (old.group_id is distinct from new.group_id) execute function public.group_delegates_company();
do $$
begin
  perform public.zz_p384('cron_tick', '  begin n := public.doc_shares_sweep();', '  begin n := public.group_delegates_settle(); out := out || jsonb_build_object(''delegates'', n);
  exception when others then out := out || ''{"delegates":"error"}''; perform public.srv_err_note(''cron'', ''group_delegates_settle'', sqlstate); end;
  begin n := public.doc_shares_sweep();');
end $$;

create or replace function public.group_delegate_need(p_group uuid) returns void language plpgsql stable security definer set search_path = public as $$
begin
  if p_group is null or not coalesce(public.aal_ok(), false) or not exists(select 1 from public.company_groups g where g.id = p_group and g.owner = auth.uid()) then
    raise exception 'التفويض بالاطلاع لمالك المجموعة فقط' using errcode = '42501'; end if;
end $$;
create or replace function public.view_name(p_user uuid, p_group uuid) returns text language sql stable security definer set search_path = public as $$
  select coalesce((select e.full_name from public.members m join public.companies c on c.id = m.company_id join public.employees e on e.id = m.employee_id where m.user_id = p_user and c.group_id = p_group order by m.created_at limit 1),
                  (select split_part(u.email, '@', 1) from auth.users u where u.id = p_user), '—') $$;
-- whoever has an account in a company of the group that this owner manages
create or replace function public.group_delegate_people(p_group uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.group_delegate_need(p_group);
  return coalesce((select jsonb_agg(jsonb_build_object('user_id', x.user_id, 'name', public.view_name(x.user_id, p_group), 'email', case when u.email like '%@staff.waad.app' then null else u.email end, 'job', x.job, 'in', x.ins, 'in_names', x.names) order by public.view_name(x.user_id, p_group))
    from (select m.user_id, max(e.job_title) job, jsonb_agg(c.id) ins, string_agg(c.name, '، ' order by c.created_at) names from public.members m join public.companies c on c.id = m.company_id left join public.employees e on e.id = m.employee_id
           where c.group_id = p_group and public.member_live(m.employee_id, m.role) and public.has_role(c.id, array['owner','admin']) group by m.user_id) x
    join auth.users u on u.id = x.user_id where x.user_id <> auth.uid()), '[]'::jsonb);
end $$;

create or replace function public.group_delegate_add(p_group uuid, p_user uuid, p_companies uuid[], p_scopes text[], p_until date default null, p_reason text default null) returns int
language plpgsql security definer set search_path = public as $$
declare sc text[]; cid uuid; n int := 0; nm text; rs text := btrim(coalesce(p_reason, ''));
begin
  perform public.group_delegate_need(p_group);
  if not exists(select 1 from public.companies c where c.group_id = p_group and public.tier_ok(c.id, 'enterprise')) then raise exception 'مجموعات الشركات في باقة «مؤسسات»'; end if;
  perform public.group_delegates_settle();
  if p_user is null then raise exception 'اختر الشخص'; end if;
  if p_user = auth.uid() then raise exception 'مالك المجموعة يطلع على منشآتها أصلا'; end if;
  if coalesce(cardinality(p_companies), 0) = 0 or array_position(p_companies, null) is not null then raise exception 'اختر منشأة واحدة على الأقل'; end if;
  sc := array(select distinct x from unnest(p_scopes) x where x is not null order by 1);
  if cardinality(sc) = 0 or not sc <@ array['all','finance','hr','sales','purch','stock','proj'] then raise exception 'اختر ما يطلع عليه'; end if;
  if 'all' = any(sc) then sc := array['all']; end if;
  if p_until is not null and (p_until < public.riyadh_today() or p_until > public.riyadh_today() + 1830) then raise exception 'تاريخ الانتهاء من اليوم إلى خمس سنوات'; end if;
  if length(rs) not between 3 and 300 then raise exception 'اكتب سبب التفويض (3 أحرف على الأقل)'; end if;
  foreach cid in array (select array_agg(distinct x) from unnest(p_companies) x) loop
    select c.name into nm from public.companies c where c.id = cid and c.group_id = p_group;
    if nm is null or not coalesce(public.has_role(cid, array['owner','admin']), false) then raise exception 'غير مصرح: المنشأة ليست في مجموعتك أو لا تديرها' using errcode = '42501'; end if;
    if exists(select 1 from public.members m where m.company_id = cid and m.user_id = p_user and public.member_live(m.employee_id, m.role)) then
      raise exception 'هذا الشخص مستخدم في «%»: عدّل صلاحيته من المستخدمين هناك', nm; end if;
    if not exists(select 1 from public.members m join public.companies c on c.id = m.company_id where m.user_id = p_user and c.group_id = p_group and c.id <> cid and public.member_live(m.employee_id, m.role)) then
      raise exception 'الشخص ليس مستخدما فعالا في إحدى منشآت المجموعة'; end if;
    update public.group_delegates set ended_at = now(), ended_by = auth.uid(), end_reason = 'replaced' where company_id = cid and user_id = p_user and ended_at is null;
    insert into public.group_delegates(group_id, company_id, user_id, scopes, until, reason, created_by) values (p_group, cid, p_user, sc, p_until, rs, auth.uid());
    n := n + 1;
  end loop;
  return n;
end $$;
create or replace function public.group_delegate_end(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare g uuid;
begin
  select group_id into g from public.group_delegates where id = p_id;
  perform public.group_delegate_need(g);
  update public.group_delegates set ended_at = now(), ended_by = auth.uid(), end_reason = 'owner' where id = p_id and ended_at is null;
  if not found then raise exception 'التفويض منتهٍ من قبل'; end if;
end $$;
create or replace function public.view_json(d public.group_delegates) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', d.id, 'company_id', d.company_id, 'company', (select c.name from public.companies c where c.id = d.company_id), 'user_id', d.user_id, 'name', public.view_name(d.user_id, d.group_id),
    'scopes', to_jsonb(d.scopes), 'since', d.created_at, 'until', d.until, 'reason', d.reason, 'state', public.view_state(d), 'ended_at', d.ended_at,
    'opens', coalesce((select jsonb_agg(jsonb_build_object('day', o.day, 'first', greatest(o.first_at, d.created_at), 'last', least(o.last_at, coalesce(d.ended_at, o.last_at)), 'n', o.n) order by o.day desc) from (select * from public.group_view_opens v where v.company_id = d.company_id and v.user_id = d.user_id
        and v.last_at >= d.created_at and v.first_at <= coalesce(d.ended_at, now()) order by v.day desc limit 60) o), '[]'::jsonb)) $$;
create or replace function public.group_delegates_list(p_group uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.group_delegate_need(p_group);
  return coalesce((select jsonb_agg(public.view_json(x) order by (public.view_state(x) is null) desc, x.created_at desc) from (select * from public.group_delegates d where d.group_id = p_group order by d.ended_at desc nulls first, d.created_at desc limit 200) x), '[]'::jsonb);
end $$;
-- the subsidiary's own owner and admins: who can look in, since when, and the days they did
create or replace function public.company_viewers(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.has_role(p_company, array['owner','admin']), false) then raise exception 'غير مصرح' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(public.view_json(x) order by (public.view_state(x) is null) desc, x.created_at desc) from (select * from public.group_delegates d where d.company_id = p_company order by d.ended_at desc nulls first, d.created_at desc limit 100) x), '[]'::jsonb);
end $$;

revoke all on function public.view_state(public.group_delegates), public.view_sec(uuid), public.view_rows(), public.view_on(uuid), public.view_roles(text[]), public.view_perm(text[], text), public.view_mark(text, uuid), 
  public.view_has(uuid, text[]), public.view_can(uuid, text), public.view_in(uuid), public.view_no_staff(uuid), public.view_seat(uuid), public.view_direct(text), public.view_stop(uuid), public.view_guard(), public.view_open_tables(),
  public.group_delegates_settle(), public.group_delegates_company(), public.group_delegate_need(uuid), public.view_name(uuid, uuid), public.view_json(public.group_delegates) from public, anon, authenticated;
revoke all on function public.view_cos(), public.view_nolead_cos(), public.seat_cos(), public.my_cos(), public.my_companies(), public.group_view_open(uuid), public.group_delegate_people(uuid), public.group_delegate_add(uuid, uuid, uuid[], text[], date, text), public.group_delegate_end(uuid),
  public.group_delegates_list(uuid), public.company_viewers(uuid) from public, anon;
grant execute on function public.view_cos(), public.view_nolead_cos(), public.seat_cos(), public.my_cos(), public.my_companies(), public.group_view_open(uuid), public.group_delegate_people(uuid), public.group_delegate_add(uuid, uuid, uuid[], text[], date, text), public.group_delegate_end(uuid),
  public.group_delegates_list(uuid), public.company_viewers(uuid) to authenticated;
drop function public.zz_p384(text, text, text, boolean);
notify pgrst, 'reload schema';
